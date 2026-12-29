import AppKit

extension ConverterApp {
    func applyStartupPresentation(launchedAtLogin: Bool, hasFiles: Bool, restoringUpdate: Bool) {
        minimizedStartup = StartupPolicy.startsInMenuBar(preferences: preferences, launchedAtLogin: launchedAtLogin, hasFiles: hasFiles, restoringUpdate: restoringUpdate, rulesKeepRunning: automation?.keepsRunning == true)
        updateAutomationPresentation()
        if minimizedStartup { window.orderOut(nil); NSApp.setActivationPolicy(.accessory) }
        else { NSApp.setActivationPolicy(.regular); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    }
    func startFolderAutomation() {
        do {
            let contents = Bundle.main.bundleURL.appendingPathComponent("Contents"), support = self.support
            let runtime = try FolderAutomation(support: support, engine: { NativeAutomationEngine(backend: try BackendPaths(contents: contents, support: support)) })
            runtime.manualBusy = { [weak self] in (self?.busy ?? false) || (self?.updater.isRelaunching ?? false) }
            runtime.onChange = { [weak self] in self?.updateAutomationPresentation() }
            automation = runtime; runtime.configure()
        } catch { automationError = error.localizedDescription }
    }
    @objc func showFolderRules() {
        guard let automation else {
            let alert = NSAlert(); alert.messageText = L("Folder rules need attention"); alert.informativeText = automationError ?? L("Could not load folder automation."); alert.runModal(); return
        }
        if rulesController == nil {
            rulesController = FolderRulesWindow(runtime: automation)
            rulesController?.onClose = { [weak self] in if let self, !self.window.isVisible && (self.automation?.keepsRunning == true || self.minimizedStartup) { NSApp.setActivationPolicy(.accessory) } }
            rulesController?.onPreviewFinished = { [weak self] in self?.updateAutomationPresentation() }
        }
        NSApp.setActivationPolicy(.regular)
        if let panel = rulesController?.window { InterfaceMotion.present(panel) }; NSApp.activate(ignoringOtherApps: true)
    }
    @objc func toggleFolderWatching() { guard let automation else { return }; automation.setPaused(!automation.paused) }
    @objc func showConverter() {
        minimizedStartup = false; updateAutomationPresentation()
        NSApp.setActivationPolicy(.regular); InterfaceMotion.present(window); NSApp.activate(ignoringOtherApps: true)
    }
    func updateAutomationPresentation() {
        updater.workDidFinish()
        if waitingForAutomationQuit && automation?.running != true && (rulesController?.previewWorkCount ?? 0) == 0 { waitingForAutomationQuit = false; NSApp.reply(toApplicationShouldTerminate: true); return }
        rulesController?.refreshStatus()
        refreshMenuBar()
    }

    func refreshMenuBar(progressOnly: Bool = false) {
        let queue = queuePresenter.menuProgress
        let watching = automation?.keepsRunning == true
        if queue != nil || StartupPolicy.needsMenuBarItem(rulesKeepRunning: watching, minimizedStartup: minimizedStartup) {
            if watcherStatusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                item.button?.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: "UltraConvert")
                item.button?.setAccessibilityLabel("UltraConvert")
                watcherStatusItem = item
            }
            let currentStatus = queue?.label ?? (watching ? (automation?.status ?? L("Ready")) : L("Ready · converter minimized"))
            let compact = queue?.compact ?? ""
            watcherStatusItem?.length = compact.isEmpty ? NSStatusItem.squareLength : NSStatusItem.variableLength
            let button = watcherStatusItem?.button
            button?.imagePosition = compact.isEmpty ? .imageOnly : .imageLeading
            button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button?.title = compact
            button?.toolTip = "UltraConvert · " + currentStatus
            button?.setAccessibilityValue(currentStatus)
            if progressOnly, let header = watcherStatusItem?.menu?.items.first {
                header.title = currentStatus
                return
            }
            let menu = NSMenu()
            let state = NSMenuItem(title: currentStatus, action: nil, keyEquivalent: ""); state.isEnabled = false; menu.addItem(state); menu.addItem(.separator())
            addMenuItem(menu, L("Open Converter"), #selector(showConverter), symbol: "arrow.triangle.2.circlepath")
            addMenuItem(menu, L("Folder Rules…"), #selector(showFolderRules), symbol: "square.stack.3d.up")
            if let automation, watching { addMenuItem(menu, automation.paused ? L("Resume Folder Rules") : L("Pause Folder Rules"), #selector(toggleFolderWatching), symbol: automation.paused ? "play" : "pause") }
            addMenuItem(menu, L("Settings…"), #selector(showSettings), symbol: "gearshape")
            addMenuItem(menu, L("Check for Updates…"), #selector(checkForUpdates), symbol: "arrow.down.circle")
            menu.addItem(.separator()); menu.addItem(withTitle: L("Quit UltraConvert"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            watcherStatusItem?.menu = menu
        } else if let item = watcherStatusItem { NSStatusBar.system.removeStatusItem(item); watcherStatusItem = nil }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showConverter(); return true }
}

final class FormatPicker: NSWindowController {
    let category = RulePopup()
    let format = RulePopup()
    let advice = uiLabel("", size: 13)
    let selection: NSTextField
    let cancel: RuleButton
    let review: RuleButton
    let choose: (String) -> Void
    private let suggestsPDF: Bool
    private var lastChoices: [String: String] = [:]

    /// A filename can suggest a starting category. The converter still checks
    /// the contents, and every output stays available for mislabeled files.
    static func suggestedGroup(_ paths: [String]) -> Int? {
        guard let first = paths.first else { return nil }
        func group(_ path: String) -> Int? {
            let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
            return FormatCatalog.groups.firstIndex { $0.formats.contains(ext) }
        }
        guard let index = group(first), paths.dropFirst().allSatisfy({ group($0) == index }) else { return nil }
        if FormatCatalog.groups[index].id == "pdf" {
            return FormatCatalog.groups.firstIndex { $0.id == "image" }
        }
        return index
    }

    init(count: Int, paths: [String] = [], choose: @escaping (String) -> Void) {
        self.choose = choose
        suggestsPDF = !paths.isEmpty && paths.allSatisfy { URL(fileURLWithPath: $0).pathExtension.lowercased() == "pdf" }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("Convert Here with UltraConvert"); window.isReleasedWhenClosed = false
        selection = uiLabel(count == 1 ? L("1 file selected · Save beside the original") : L("%ld files selected · Save beside the originals", count), size: 13)
        cancel = RuleButton(L("Cancel"), action: { [weak window] in window?.performClose(nil) })
        cancel.keyEquivalent = "\u{1b}"; cancel.keyEquivalentModifierMask = []
        review = RuleButton(L("Review Conversion"), action: {})
        review.keyEquivalent = "\r"; review.keyEquivalentModifierMask = []
        super.init(window: window)
        let stack = NSStackView()
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 14
        pin(stack, in: window.contentView!, inset: 22)
        func full(_ view: NSView) {
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        let title = uiLabel(L("Choose an output format"), size: 22, weight: .semibold)
        full(title); stack.setCustomSpacing(4, after: title); full(selection)
        for group in FormatCatalog.groups {
            category.addItem(withTitle: group.title)
            category.lastItem?.image = NSImage(systemSymbolName: group.symbol, accessibilityDescription: nil)
        }
        if let index = Self.suggestedGroup(paths) { category.selectItem(at: index) }
        category.setAccessibilityLabel(L("Output format category"))
        format.setAccessibilityLabel(L("Output file format"))
        category.changed { [weak self] in self?.refreshFormats() }
        format.changed { [weak self] in self?.showAdvice() }
        let row = NSStackView(views: [category, format]); row.spacing = 12
        full(row)
        format.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.42).isActive = true
        category.leadingAnchor.constraint(equalTo: row.leadingAnchor).isActive = true
        format.trailingAnchor.constraint(equalTo: row.trailingAnchor).isActive = true
        full(advice)
        advice.setContentCompressionResistancePriority(.required, for: .vertical)
        advice.heightAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .vertical)
        full(spacer)
        let hint = uiLabel(L("You’ll check compatibility next. Conversion starts when you click Convert in the app."), size: 13)
        full(hint)
        review.setAccessibilityHelp(hint.stringValue)
        review.invoke = { [weak self] in
            guard let self, let value = self.format.selectedItem?.representedObject as? String else { return }
            self.choose(value); self.close()
        }
        let footer = NSStackView(views: [NSView(), cancel, review]); footer.spacing = 8
        full(footer)
        refreshFormats(); window.initialFirstResponder = category; window.center()
    }
    required init?(coder: NSCoder) { fatalError() }
    func refreshFormats() {
        format.removeAllItems()
        let group = FormatCatalog.groups[max(0, category.indexOfSelectedItem)]
        for value in group.formats {
            format.addItem(withTitle: value == "alac" ? L("ALAC (lossless .m4a)") : value.uppercased())
            format.lastItem?.representedObject = value
        }
        if let value = lastChoices[group.id], let index = group.formats.firstIndex(of: value) { format.selectItem(at: index) }
        showAdvice()
    }
    private func showAdvice() {
        guard let value = format.selectedItem?.representedObject as? String else { return }
        lastChoices[FormatCatalog.groups[max(0, category.indexOfSelectedItem)].id] = value
        advice.stringValue = FormatCatalog.advice(value, fromPDF: suggestsPDF && ["png", "jpg", "jpeg", "txt"].contains(value))
        format.setAccessibilityHelp(advice.stringValue)
        InterfaceMotion.reveal(advice)
    }
}
