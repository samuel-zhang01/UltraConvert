import AppKit

enum GuideDestination: Equatable { case addFiles, rules, settings, finderSettings, setup, fullGuide }

/// Keep these shortcuts local to the guide, including when text is selected.
final class GuideTopics: NSSegmentedControl {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard modifiers == .command || modifiers == [.command, .shift] else {
            return super.performKeyEquivalent(with: event)
        }
        // French AZERTY sends &, é, " and ’ on the number row without Shift.
        let typed = Int(event.charactersIgnoringModifiers ?? "")
        let physical = [UInt16(18), 19, 20, 21].firstIndex(of: event.keyCode).map { $0 + 1 }
        guard let number = typed ?? physical, (1...segmentCount).contains(number) else {
            return super.performKeyEquivalent(with: event)
        }
        selectedSegment = number - 1
        return sendAction(action, to: target)
    }
}

/// An optional, nonmodal task map. Reading help never alters a batch or a rule.
final class GettingStarted: NSWindowController {
    let topics = GuideTopics(labels: [L("Convert Files"), L("Finder"), L("Folder Rules"), L("Options & Startup")], trackingMode: .selectOne, target: nil, action: nil)
    let body = NSStackView()
    let actions = NSStackView()
    let scroll = NSScrollView()
    let disclosure = NSButton()
    let details = NSStackView()
    private let heading = uiLabel("", size: 24, weight: .semibold)
    private let subtitle = uiLabel("", size: 13)
    private let hint = uiLabel("", size: 13)
    private let route: (GuideDestination) -> Void
    private var idleAction: NSButton?
    private var busy = false

    init(route: @escaping (GuideDestination) -> Void) {
        self.route = route
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 560), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = L("Getting Started — UltraConvert"); panel.titlebarAppearsTransparent = true
        panel.contentMinSize = NSSize(width: 680, height: 520); panel.isReleasedWhenClosed = false
        super.init(window: panel)

        let main = NSStackView(); main.orientation = .vertical; main.alignment = .leading; main.spacing = 12
        pin(main, in: panel.contentView!, inset: 20)
        func full(_ view: NSView) { main.addArrangedSubview(view); view.widthAnchor.constraint(equalTo: main.widthAnchor).isActive = true }
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown; icon.setAccessibilityElement(false)
        icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 48).isActive = true
        let titles = NSStackView(views: [heading, subtitle])
        titles.orientation = .vertical; titles.alignment = .leading; titles.spacing = 3
        let header = NSStackView(views: [icon, titles]); header.spacing = 12
        full(header)

        topics.segmentDistribution = .fillProportionally
        topics.selectedSegment = 0; topics.target = self; topics.action = #selector(changeTopic)
        topics.setAccessibilityLabel(L("Getting Started topics"))
        topics.setAccessibilityHelp(L("Press Command and a number from 1 to 4 to switch topics."))
        for index in 0..<topics.segmentCount {
            topics.setToolTip("\(topics.label(forSegment: index) ?? "") (⌘\(index + 1))", forSegment: index)
        }
        full(topics); panel.initialFirstResponder = topics

        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.drawsBackground = false
        let canvas = FlippedView(); canvas.translatesAutoresizingMaskIntoConstraints = false; scroll.documentView = canvas
        for stack in [body, details] {
            stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        }
        pin(body, in: canvas, inset: 0)
        canvas.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive = true
        full(scroll); scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        disclosure.setButtonType(.pushOnPushOff); disclosure.isBordered = false
        disclosure.font = .systemFont(ofSize: 13, weight: .medium); disclosure.imagePosition = .imageLeading
        disclosure.setAccessibilityRole(.disclosureTriangle)
        disclosure.target = self; disclosure.action = #selector(toggleDetails)
        disclosure.keyEquivalent = "i"; disclosure.keyEquivalentModifierMask = [.command]
        full(hint)
        actions.spacing = 8; full(actions)
        render(); panel.center()
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc func changeTopic() { render(); InterfaceMotion.reveal(body) }
    func openTopic(_ index: Int) { topics.selectedSegment = max(0, min(topics.segmentCount - 1, index)); render() }

    func setBusy(_ value: Bool) {
        busy = value
        idleAction?.isEnabled = !value
        if value, let idleAction {
            hint.stringValue = L("Wait for the current task to finish before using “%@”.", idleAction.title)
        } else {
            hint.stringValue = L("⌘1–4 switches topics. ⌘I shows tips. Reopen with Help → Getting Started.")
        }
    }

    private func card(_ symbol: String, _ title: String, _ text: String, in stack: NSStackView? = nil) {
        let parent = stack ?? body
        let card = RoundedCard(inset: 14)
        let image = uiSymbol(symbol, size: 20)
        image.contentTintColor = .controlAccentColor; image.setAccessibilityElement(false)
        let copy = NSStackView(); copy.orientation = .vertical; copy.alignment = .leading; copy.spacing = 4
        for field in [uiLabel(title, size: 15, weight: .semibold), uiLabel(text, size: 13)] {
            field.isSelectable = true; copy.addArrangedSubview(field)
            field.widthAnchor.constraint(equalTo: copy.widthAnchor).isActive = true
        }
        card.contents.orientation = .horizontal; card.contents.alignment = .centerY; card.contents.spacing = 14
        card.contents.addArrangedSubview(image); card.contents.addArrangedSubview(copy)
        parent.addArrangedSubview(card); card.widthAnchor.constraint(equalTo: parent.widthAnchor).isActive = true
    }

    private func action(_ title: String, _ destination: GuideDestination, symbol: String, primary: Bool = false) {
        let button = RuleButton(title, symbol: symbol) { [weak self] in
            guard let self else { return }
            self.close(); self.route(destination)
        }
        if destination == .addFiles || destination == .setup { idleAction = button }
        if destination == .fullGuide {
            button.imagePosition = .imageTrailing
            button.toolTip = L("Open the full guide in your browser.")
            button.setAccessibilityHelp(button.toolTip)
        }
        if primary { button.keyEquivalent = "\r"; button.keyEquivalentModifierMask = [] }
        actions.addArrangedSubview(button)
    }

    private func showDetails(_ expanded: Bool) {
        disclosure.state = expanded ? .on : .off
        disclosure.image = NSImage(systemSymbolName: expanded ? "chevron.down" : "chevron.forward", accessibilityDescription: nil)
        disclosure.setAccessibilityExpanded(expanded)
        details.isHidden = !expanded
    }

    @objc func toggleDetails() {
        let expanded = details.isHidden
        showDetails(expanded)
        window?.contentView?.layoutSubtreeIfNeeded()
        let y = expanded ? disclosure.convert(disclosure.bounds, to: scroll.documentView).minY : 0
        InterfaceMotion.scroll(scroll, to: NSPoint(x: 0, y: y))
        if expanded { InterfaceMotion.reveal(details) }
    }

    private func render() {
        for stack in [body, details, actions] {
            for view in stack.arrangedSubviews { stack.removeArrangedSubview(view); view.removeFromSuperview() }
        }
        idleAction = nil
        scroll.setAccessibilityLabel(topics.label(forSegment: topics.selectedSegment))
        action(L("Full Guide"), .fullGuide, symbol: "arrow.up.right")
        actions.addArrangedSubview(NSView())
        let done = RuleButton(L("Done")) { [weak self] in self?.close() }
        done.keyEquivalent = "\u{1b}"; done.keyEquivalentModifierMask = []
        actions.addArrangedSubview(done)
        switch topics.selectedSegment {
        case 1:
            heading.stringValue = L("Convert from Finder")
            subtitle.stringValue = L("Shortcuts open a batch for review. Conversion starts when you click Convert.")
            card("cursorarrow.click", L("Quick Actions"),
                 L("Right-click files → Quick Actions → Convert Here with UltraConvert to save beside each original. Convert to Destination with UltraConvert uses your saved folder."))
            card("list.bullet.rectangle", L("Choose a format in Services"),
                 L("Right-click files → Services → Convert Here with UltraConvert — Choose Format… Pick a category and format, then click Review Conversion."))
            card("wrench.and.screwdriver", L("If an action is missing"),
                 L("Open Finder Setup below. Use Install or Repair for Quick Actions or Refresh Shortcuts for Services. Then enable the shortcuts in System Settings."))
            disclosure.title = L("Enable shortcuts in macOS")
            card("switch.2", L("Quick Actions"),
                 L("In System Settings → General → Login Items & Extensions, open Finder and enable both UltraConvert actions. On older systems, look under Extensions → Finder."), in: details)
            card("keyboard", L("Services"),
                 L("Open System Settings → Keyboard → Keyboard Shortcuts → Services. Enable a preset such as Convert to MP3 with UltraConvert. If the selection hides a preset, use a Quick Action."), in: details)
            action(L("Open Finder Setup…"), .finderSettings, symbol: "cursorarrow.click", primary: true)
        case 2:
            heading.stringValue = L("Convert new files automatically")
            subtitle.stringValue = L("New rules are off by default. You can preview a file without changing it.")
            card("folder", L("1. Choose a template and two folders"),
                 L("Try New Rule → Audio → MP3. Choose an inbox for new recordings and a separate output folder outside all watched folders."))
            card("list.number", L("2. Check the actions and the original"),
                 L("Actions run from top to bottom. Rules keep originals by default. If you approve Archive or Trash, the rule moves originals only after saving the result."))
            card("doc.text.magnifyingglass", L("3. Preview, then enable and save"),
                 L("Use Preview a File, enable the rule and click Save Rule. Only new or changed files run automatically. Check Activity to see the results."))
            disclosure.title = L("Matching, existing files and recovery")
            card("arrow.triangle.branch", L("Match and rename files"),
                 L("ALL requires every condition. ANY needs one match. Rename uses the format at that step. After conversion to MP3, {name}-{format} gives Recording-mp3.mp3."), in: details)
            card("pause.circle", L("Pause or process existing files"),
                 L("Pause All stops new work. Closing the window keeps rules running. Quit to stop watching. Run Existing Files applies enabled rules, including Archive or Trash."), in: details)
            card("clock.arrow.circlepath", L("Find a missing original"),
                 L("Check Activity → Details. Look in the inbox, the rule’s archive folder or Trash. If you see a recovery path, paste it in Finder → Go → Go to Folder."), in: details)
            action(L("Open Folder Rules…"), .rules, symbol: "square.stack.3d.up", primary: true)
        case 3:
            heading.stringValue = L("Options & Startup")
            subtitle.stringValue = L("Use Batch options in the converter. Open Settings (⌘,) for startup and updates.")
            card("folder", L("Where results go"),
                 L("Use Choose Folder, then Save as Default Folder to reuse that location. Each batch gets a new Converted folder there. Existing names get a number."))
            card("slider.horizontal.3", L("Batch options"),
                 L("Skip matching formats or open results automatically. Reports include file paths. To skip saving one, turn off Save a conversion report before you convert."))
            card("menubar.rectangle", L("Start without a window at login"),
                 L("In Settings → General, enable Launch at login and Start without a window at login. Use Open Converter in the menu bar, even without folder rules."))
            disclosure.title = L("Updates and setup checks")
            card("arrow.down.circle", L("Keep the app up to date"),
                 L("Save rule edits, then choose UltraConvert → Check for Updates. Queued files reopen after relaunch. Settings → Updates controls automatic checks, downloads and preview releases."), in: details)
            card("checkmark.shield", L("Check conversion engines"),
                 L("App updates leave conversion engines in place. Check Setup tests the engines on your Mac without inspecting the files in your queue."), in: details)
            action(L("Check Setup…"), .setup, symbol: "checkmark.shield")
            action(L("Open Settings…"), .settings, symbol: "gearshape", primary: true)
        default:
            heading.stringValue = L("Your first conversion")
            subtitle.stringValue = L("Manual conversions run on your Mac and never overwrite originals or existing files.")
            card("doc.badge.plus", L("1. Add files"),
                 L("Click Add Files (⌘O), or click Done and drop files into the queue. Check the detected formats. Clear Queue keeps your files on disk."))
            card("arrow.triangle.2.circlepath", L("2. Choose formats"),
                 L("Pick one output format per category. You can convert a WAV recording to MP3 and a JPEG photo to PNG in the same batch."))
            card("folder", L("3. Destination"),
                 L("Save beside the originals or click Choose Folder. Check the destination, then click Convert. Show Results reveals the new files in Finder."))
            disclosure.title = L("Quality, skipped files and recovery")
            card("slider.horizontal.3", L("Adjust file size"),
                 L("Use Custom quality when available. Audio estimates update as you drag. For one video, click Estimate Size to sample it. Higher quality cannot restore lost detail."), in: details)
            card("arrow.triangle.2.circlepath", L("If Convert is unavailable"),
                 L("Check the format for each category. If all files already match, choose a different format or turn off Skip files already in target format in Batch options."), in: details)
            card("doc.text.magnifyingglass", L("Review a partial batch"),
                 L("Cancelling keeps completed files. Check the queue or a saved Report for errors. Retry Failed loads only failed files for review before you convert again."), in: details)
            action(L("Add Files…"), .addFiles, symbol: "plus", primary: true)
        }
        disclosure.setAccessibilityLabel(disclosure.title)
        disclosure.toolTip = "\(disclosure.title) (⌘I)"
        body.addArrangedSubview(disclosure)
        body.addArrangedSubview(details); details.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        showDetails(false); setBusy(busy)
        window?.contentView?.layoutSubtreeIfNeeded(); InterfaceMotion.snapScroll(scroll, to: .zero)
    }
}

extension ConverterApp {
    var shouldOfferGettingStarted: Bool {
        !busy && files.isEmpty && pendingFiles.isEmpty && phase == .empty
            && !preferences.bool(forKey: "hasSeenGettingStarted") && window.isVisible
            && formatPicker?.window?.isVisible != true
    }
    @objc func showQuickStart() {
        preferences.set(true, forKey: "hasSeenGettingStarted")
        if guideController == nil { guideController = GettingStarted(route: { [weak self] destination in
            guard let self else { return }
            switch destination {
            case .addFiles: self.showConverter(); self.pickFiles()
            case .rules: self.showFolderRules()
            case .settings: self.showSettings()
            case .finderSettings: self.showSettingsPane(.finder)
            case .setup: self.showConverter(); self.checkSetup()
            case .fullGuide: self.openGuide()
            }
        }) }
        guideController?.setBusy(busy)
        if let panel = guideController?.window { InterfaceMotion.present(panel) }; NSApp.activate(ignoringOtherApps: true)
    }
}
