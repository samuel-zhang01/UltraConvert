import AppKit
import QuartzCore

/// Short, one-shot native transitions. State changes happen immediately; no
/// completion callback can restore an older selection or keep idle work alive.
enum InterfaceMotion {
    static let standardDuration: TimeInterval = 0.18
    static func duration(reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, running: Bool = NSApp.isRunning) -> TimeInterval {
        !reduceMotion && running ? standardDuration : 0
    }
    static func layout(_ view: NSView, changes: () -> Void) {
        // Settle the stack in one pass. Only the newly disclosed content fades.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            changes()
            view.layoutSubtreeIfNeeded()
        }
    }
    // Core Animation stores every CATransition under this key.
    static let transitionKey = kCATransition
    /// Crossfade the outgoing pane into its replacement without interpolating
    /// text frames. Fast switches settle directly on the most recent selection.
    static func transition(_ host: NSView?, reduceMotion: Bool? = nil) {
        guard let host else { return }
        let seconds = duration(reduceMotion: reduceMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        guard seconds > 0, host.window?.isVisible == true, !host.isHiddenOrHasHiddenAncestor else {
            host.layer?.removeAnimation(forKey: transitionKey)
            return
        }
        host.wantsLayer = true
        guard let layer = host.layer else { return }
        if layer.animation(forKey: transitionKey) != nil {
            layer.removeAnimation(forKey: transitionKey)
            return
        }
        let animation = CATransition()
        animation.type = .fade
        animation.duration = seconds
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: transitionKey)
    }

    static let revealKey = "UltraConvert.reveal"
    static func reveal(_ view: NSView, reduceMotion: Bool? = nil) {
        if view.alphaValue != 1 { view.alphaValue = 1 }
        let seconds = duration(reduceMotion: reduceMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        guard seconds > 0, view.window?.isVisible == true, !view.isHiddenOrHasHiddenAncestor else {
            view.layer?.removeAnimation(forKey: revealKey)
            return
        }
        view.wantsLayer = true
        // Leave the model at its final opacity. Rapid clicks update content
        // immediately without replaying the fade or touching native animations.
        guard let layer = view.layer, layer.animation(forKey: revealKey) == nil else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.opacity * 0.84
        fade.toValue = layer.opacity
        fade.duration = seconds
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: revealKey)
    }
    static func present(_ window: NSWindow) {
        let wasVisible = window.isVisible
        window.makeKeyAndOrderFront(nil)
        if !wasVisible, let content = window.contentView { reveal(content) }
    }
    static func scroll(_ scroll: NSScrollView, to point: NSPoint, reduceMotion: Bool? = nil) {
        let clip = scroll.contentView
        let seconds = scroll.window?.isVisible == true && !scroll.isHiddenOrHasHiddenAncestor ? duration(reduceMotion: reduceMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) : 0
        guard seconds > 0 else { snapScroll(scroll, to: point); return }
        let point = clip.constrainBoundsRect(NSRect(origin: point, size: clip.bounds.size)).origin
        clip.wantsLayer = true
        let position = clip.layer?.presentation()?.bounds.origin
        if let position, clip.layer?.animationKeys()?.contains(where: { $0.lowercased().contains("bounds") }) == true {
            snapScroll(scroll, to: position)
        }
        cancelBoundsAnimation(clip)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = seconds; context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            clip.animator().setBoundsOrigin(point)
        }
        scroll.reflectScrolledClipView(clip)
    }
    static func cancelBoundsAnimation(_ clip: NSClipView) {
        for key in clip.layer?.animationKeys() ?? [] where key.lowercased().contains("bounds") { clip.layer?.removeAnimation(forKey: key) }
    }
    static func snapScroll(_ scroll: NSScrollView, to point: NSPoint) {
        let clip = scroll.contentView
        let point = clip.constrainBoundsRect(NSRect(origin: point, size: clip.bounds.size)).origin
        cancelBoundsAnimation(clip)
        // A zero-duration update of the same native animator property cancels
        // its preceding transition even before the layer transaction commits.
        NSAnimationContext.runAnimationGroup { context in context.duration = 0; clip.animator().setBoundsOrigin(point) }
        clip.scroll(to: point); scroll.reflectScrolledClipView(clip)
    }
}

// Finder Services select a format and open a reviewable batch. The normal engine
// inspection, preservation rules and explicit Convert button remain in the path.
extension ConverterApp: NSMenuDelegate {
    @objc func prepareConversion(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard !editingVideo else {
            error.pointee = L("Finish editing video options before adding files.") as NSString; return
        }
        let allowed = FormatCatalog.all.union(["choose"])
        guard let format = userData, allowed.contains(format) else {
            error.pointee = L("This format shortcut is unavailable.") as NSString; return
        }
        guard !busy else {
            error.pointee = L("UltraConvert is processing a batch. Wait for it to finish or cancel, then try again.") as NSString; return
        }
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let paths = uniquePaths(urls.map(\.path))
        guard !paths.isEmpty && paths.count <= 1000 else {
            error.pointee = L("Select between 1 and 1,000 files in Finder.") as NSString; return
        }
        if format == "choose" {
            formatPicker = FormatPicker(count: paths.count, paths: paths, choose: { [weak self] target in
                guard let self else { return }
                guard !self.editingVideo else { self.status.stringValue = L("Finish editing video options before adding files."); return }
                guard !self.busy else { self.status.stringValue = L("A batch is running. Wait or cancel, then choose a format again."); return }; self.presetFormat = target; self.here = true; self.refreshDestination(); self.loadFiles(paths); self.showConverter()
            })
            formatPicker?.showWindow(nil); formatPicker?.window?.makeKeyAndOrderFront(nil); NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
            return
        }
        presetFormat = format
        here = true
        refreshDestination()
        loadFiles(paths)
        showConverter()
    }

    func uniquePaths(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        return paths.map { URL(fileURLWithPath: $0).standardizedFileURL.path }.filter { seen.insert($0).inserted }
    }

    @discardableResult
    func queuePendingFiles(_ paths: [String]) -> Bool {
        let combined = uniquePaths(pendingFiles + paths)
        guard combined.count <= 1000 else {
            status.stringValue = L("Incoming selection exceeds 1,000 files; the current batch continues."); return false
        }
        pendingFiles = combined
        return true
    }

    func resetOutcomes() {
        pendingProgress = nil
        outcomeRefresh?.cancel(); outcomeRefresh = nil
        changedRows = []
        outcomes = [:]; outputBySource = [:]; failedPaths = []
    }

    func scheduleOutcomeRefresh() {
        guard outcomeRefresh == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.flushOutcomeChanges() }
        outcomeRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    func flushOutcomeChanges() {
        displayPendingProgress()
        outcomeRefresh?.cancel(); outcomeRefresh = nil
        let valid = changedRows.filter { $0 < queueRows.count }
        changedRows = []
        guard !valid.isEmpty else { return }
        fileTable.reloadData(forRowIndexes: IndexSet(valid), columnIndexes: IndexSet(integer: 0))
        queueReloadCount += 1
        refreshPresentation()
    }

    @objc func retryFailed() {
        guard !busy && !failedPaths.isEmpty else { return }
        // Recognition runs again before the user starts a retry; changed files
        // never bypass source fingerprints or the normal destination review.
        loadFiles(failedPaths, reviewing: formatRequests)
    }

    var selectedQueuePaths: [String] {
        fileTable.selectedRowIndexes.compactMap { queueRows.indices.contains($0) ? queueRows[$0]["path"] as? String : nil }
    }

    func buildQueueMenu() {
        let menu = NSMenu(title: L("File actions"))
        menu.delegate = self
        let conversion = NSMenuItem(title: L("Review Only Selected Files Here as"), action: nil, keyEquivalent: "")
        conversion.toolTip = L("Loads only the selected files into a new review. Click Convert to create outputs beside the originals.")
        conversion.submenu = FormatCatalog.menu(target: self, action: #selector(contextConvert(_:)))
        menu.addItem(conversion); menu.addItem(.separator())
        addMenuItem(menu, L("Reveal Original in Finder"), #selector(revealSources), symbol: "folder")
        addMenuItem(menu, L("Show Converted File"), #selector(revealSelectedOutputs), symbol: "folder.badge.checkmark")
        menu.addItem(.separator())
        addMenuItem(menu, L("Copy File Names"), #selector(copyFileNames), symbol: "doc.on.doc")
        addMenuItem(menu, L("Copy Error Details"), #selector(copyErrors), symbol: "exclamationmark.bubble")
        menu.addItem(.separator())
        addMenuItem(menu, L("Remove from Queue"), #selector(removeSelectedFiles), symbol: "minus.circle")
        fileTable.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let row = fileTable.clickedRow
        if queueRows.indices.contains(row) && !fileTable.selectedRowIndexes.contains(row) {
            fileTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        refreshContextMenu(menu)
    }
    func refreshContextMenu(_ menu: NSMenu) {
        let paths = selectedQueuePaths
        if let formats = menu.items.first?.submenu {
            for group in formats.items {
                guard let submenu = group.submenu else { continue }
                for item in submenu.items {
                    let target = item.representedObject as? String ?? ""
                    item.isHidden = paths.isEmpty || !paths.allSatisfy { path in
                        guard let row = rowByPath[path], queueRows.indices.contains(row), queueRows[row]["error"] is NSNull else { return false }
                        return (queueRows[row]["targets"] as? [String])?.contains(target) == true
                    }
                }
                group.isHidden = submenu.items.allSatisfy(\.isHidden)
            }
            menu.items.first?.isHidden = formats.items.allSatisfy(\.isHidden)
        }
        for item in menu.items where item.action == #selector(revealSelectedOutputs) || item.action == #selector(copyErrors) {
            item.isHidden = contextActionEnabled(item.action) != true
        }
        var previousSeparator = true
        for item in menu.items {
            if item.isSeparatorItem { item.isHidden = previousSeparator; previousSeparator = true }
            else if !item.isHidden { previousSeparator = false }
        }
        for item in menu.items.reversed() {
            if item.isHidden { continue }
            if item.isSeparatorItem { item.isHidden = true } else { break }
        }
    }

    @objc func contextConvert(_ sender: NSMenuItem) {
        guard !busy, let format = sender.representedObject as? String, !selectedQueuePaths.isEmpty else { return }
        let selected = selectedQueuePaths
        guard FormatCatalog.all.contains(format), selected.allSatisfy({ path in
            guard let row = rowByPath[path], queueRows.indices.contains(row), queueRows[row]["error"] is NSNull else { return false }
            return (queueRows[row]["targets"] as? [String])?.contains(format) == true
        }) else {
            status.stringValue = L("That format is not compatible with every selected file. Select compatible files, or choose an output format for each category.")
            return
        }
        presetFormat = format; here = true; refreshDestination(); loadFiles(selected)
    }

    func contextActionEnabled(_ action: Selector?) -> Bool? {
        let paths = selectedQueuePaths
        switch action {
        case #selector(revealSources), #selector(copyFileNames): return !paths.isEmpty
        case #selector(revealSelectedOutputs): return paths.contains { outputBySource[$0] != nil }
        case #selector(copyErrors): return paths.contains { path in
            outcomes[path]?.failed == true || rowByPath[path].map { queueRows[$0]["error"] is String } == true
        }
        case #selector(removeSelectedFiles): return !busy && !paths.isEmpty
        default: return nil
        }
    }

    @objc func revealSources() {
        revealInFinder(selectedQueuePaths.map { URL(filePath: $0, directoryHint: .inferFromPath) })
    }

    @objc func revealSelectedOutputs() {
        revealInFinder(selectedQueuePaths.compactMap { outputBySource[$0] })
    }

    func revealInFinder(_ urls: [URL]) {
        let previous = status.stringValue, queue = files
        FinderSelection.reveal(urls) { [weak self] message in
            // A slow volume must not overwrite a more recent batch update.
            guard let self, self.status.stringValue == previous, self.files == queue else { return }
            self.status.stringValue = message
        }
    }

    func copyQueueText(_ text: String) {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        status.stringValue = L("Copied. Nothing was uploaded.")
    }

    @objc func copyFileNames() {
        copyQueueText(selectedQueuePaths.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: "\n"))
    }

    @objc func copyErrors() {
        let text = selectedQueuePaths.compactMap { path -> String? in
            let error = outcomes[path].flatMap { $0.failed ? $0.text : nil } ?? rowByPath[path].flatMap { queueRows[$0]["error"] as? String }
            return error.map { URL(fileURLWithPath: path).lastPathComponent + ": " + $0 }
        }.joined(separator: "\n")
        copyQueueText(text)
    }
}
