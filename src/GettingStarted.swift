import AppKit

enum GuideDestination: Equatable { case addFiles, rules, settings, finderSettings, setup, fullGuide }

/// An optional, nonmodal task map. Reading help never alters a batch or a rule.
final class GettingStarted: NSWindowController {
    let topics = NSSegmentedControl(labels: [L("Convert Files"), L("Finder"), L("Folder Rules"), L("Options & Startup")], trackingMode: .selectOne, target: nil, action: nil)
    let body = NSStackView()
    let actions = NSStackView()
    let scroll = NSScrollView()
    let route: (GuideDestination) -> Void

    init(route: @escaping (GuideDestination) -> Void) {
        self.route = route
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 640), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = L("Getting Started — UltraConvert"); panel.titlebarAppearsTransparent = true
        panel.contentMinSize = NSSize(width: 680, height: 520); panel.isReleasedWhenClosed = false
        super.init(window: panel)
        let main = NSStackView(); main.orientation = .vertical; main.alignment = .leading; main.spacing = 16
        pin(main, in: panel.contentView!, inset: 24)
        func full(_ view: NSView) { main.addArrangedSubview(view); view.widthAnchor.constraint(equalTo: main.widthAnchor).isActive = true }
        full(uiLabel(L("Start with a task"), size: 25, weight: .semibold))
        full(uiLabel(L("Convert a batch now, use Finder shortcuts, or let folder rules handle new files. Everything runs on your Mac."), size: 13, color: .secondaryLabelColor))
        topics.segmentDistribution = .fillProportionally
        topics.selectedSegment = 0; topics.target = self; topics.action = #selector(changeTopic)
        topics.setAccessibilityLabel(L("Getting Started topics")); full(topics)
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.drawsBackground = false
        let canvas = FlippedView(); canvas.translatesAutoresizingMaskIntoConstraints = false; scroll.documentView = canvas
        body.orientation = .vertical; body.alignment = .leading; body.spacing = 12; body.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(body)
        NSLayoutConstraint.activate([canvas.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor), body.leadingAnchor.constraint(equalTo: canvas.leadingAnchor), body.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -8), body.topAnchor.constraint(equalTo: canvas.topAnchor), body.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -8)])
        full(scroll); scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        let note = uiLabel(L("Reopen this guide with Getting Started in the converter or the Help menu. Press Command–Comma to open Settings."), size: 13)
        full(note)
        actions.spacing = 8; full(actions)
        render(); panel.center()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func changeTopic() { render(); InterfaceMotion.reveal(body) }
    func openTopic(_ index: Int) { topics.selectedSegment = max(0, min(3, index)); render() }
    private func card(_ title: String, _ text: String) {
        let card = RoundedCard()
        for field in [uiLabel(title, size: 15, weight: .semibold), uiLabel(text, size: 13)] {
            field.isSelectable = true; card.contents.addArrangedSubview(field); field.widthAnchor.constraint(equalTo: card.contents.widthAnchor).isActive = true
        }
        body.addArrangedSubview(card); card.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
    }
    private func action(_ title: String, _ destination: GuideDestination) {
        actions.addArrangedSubview(RuleButton(title, action: { [weak self] in
            guard let self else { return }; self.close(); self.route(destination)
        }))
    }
    func render() {
        for stack in [body, actions] { for view in stack.arrangedSubviews { stack.removeArrangedSubview(view); view.removeFromSuperview() } }
        if topics.selectedSegment >= 0 { scroll.setAccessibilityLabel(topics.label(forSegment: topics.selectedSegment)) }
        switch topics.selectedSegment {
        case 1:
            card(L("Quick Actions · convert any supported batch"), L("In Finder, select one or more files, right-click → Quick Actions → Convert Here with UltraConvert. The app opens for review. ‘Here’ saves single-file results beside each original. Convert to Destination with UltraConvert uses your saved output folder."))
            card(L("Services · choose a format first"), L("Right-click files → Services → Convert Here with UltraConvert — Choose Format… Select a category and format, then Review Conversion. Convert to MP3 with UltraConvert is a preset shortcut. Click Convert in the app to start; choosing a shortcut starts no conversion."))
            card(L("If an action is missing"), L("Open Settings → Finder to install or repair Quick Actions. Enable them in System Settings → General → Login Items & Extensions → Finder (ⓘ). For format shortcuts, use System Settings → Keyboard → Keyboard Shortcuts → Services. macOS chooses which Services suit your selected file types; use the general Quick Action for a misnamed file."))
            action(L("Open Finder Setup…"), .finderSettings)
        case 2:
            card(L("1. Choose a template and two folders"), L("Open Folder Rules → New Rule → Audio → MP3, Images → WebP or Data → YAML. WHEN is the inbox to watch; SAVE is a separate output folder outside every watched inbox. Templates start off. Files already present are ignored when watching starts."))
            card(L("2. Match files and order the actions"), L("IF checks the detected file format, category or filename. ALL means every condition must match; ANY means at least one. DO actions run from top to bottom. Convert sets the current format; Rename changes the output name. After Convert to MP3, {name}-{format} makes Recording-mp3.mp3. Move Rename before Convert and {format} uses the input format instead. The wait time lets a file finish copying before inspection."))
            card(L("3. Preview, then enable and save"), L("Preview a File shows a plan without changing files. Check the output and AFTER SUCCESS policy. Keep the original is the default; Archive or Trash only applies after successful output and your acknowledgement. Enable this rule, then Save Rule. Unsaved edits do not change a running rule."))
            card(L("Pause, existing files and activity"), L("Pause All stops new work. Run Existing Files explicitly queues files already in the inbox using saved enabled rules. Activity shows results and errors. Closing the converter keeps enabled rules running; Quit UltraConvert stops watching. Launch at login is optional in Settings."))
            action(L("Open Folder Rules…"), .rules)
        case 3:
            card(L("Where results go"), L("Beside source files saves single-file outputs next to their originals. Saved destination uses the folder remembered with Set as Default. Choose destination selects a folder for this batch. Destination batches use a Converted folder; files that need companions stay together. Existing names receive a numbered suffix."))
            card(L("Batch options"), L("Skip files already in target format leaves matching files unchanged and records them as skipped. Open results when finished reveals successful outputs. Choose 2 files at a time for most batches or 1 to reduce memory use with large files. These settings do not affect folder-rule jobs."))
            card(L("Startup and recovery"), L("In Settings → General, Launch at login starts UltraConvert after you sign in. Start minimized at login keeps the converter window closed and provides a menu bar icon, even without folder rules. Use Open Converter in the menu bar whenever you need it. Both options are optional. Report explains failures, Retry Failed prepares those files for review, and Help → Check Setup checks the local engines."))
            card(L("Keep the app up to date"), L("Use UltraConvert → Check for Updates to download, install and relaunch. Settings controls daily checks, downloading in the background and optional preview releases. Updates wait for active conversions and rule previews; save rule edits first. Your queued files reopen after relaunch. Conversion engines are updated separately."))
            action(L("Open Settings…"), .settings); action(L("Check Setup…"), .setup)
        default:
            card(L("1. Add files"), L("Drop one or more files into the converter or use Add Files (⌘O). UltraConvert checks file contents where possible. Review the detected format beside each file. Add Files keeps the current queue. Remove Selected and Clear only remove queue entries."))
            card(L("2. Choose formats and a save location"), L("Pick an output format for each detected category. For smaller files, try Custom quality when available. Audio size updates as you drag. For a single video, click Estimate Size to sample it. Mixed batches can have different targets, such as images → PNG and audio → MP3. Review each file’s source → target preview and the Save to explanation. A queue’s right-click format shortcut loads only the selected files for review; click Convert to start."))
            card(L("3. Convert and find the results"), L("Click Convert. Show Results reveals the new files; Report explains failures or skipped files. You can cancel; completed outputs remain. Manual conversions always keep originals and never replace existing files. Folder rules have their own explicit original-file policy."))
            action(L("Add Files…"), .addFiles)
        }
        actions.insertArrangedSubview(RuleButton(L("Done"), action: { [weak self] in self?.close() }), at: 0)
        if let done = actions.arrangedSubviews.first as? NSButton { done.keyEquivalent = "\u{1b}"; done.keyEquivalentModifierMask = [] }
        actions.insertArrangedSubview(NSView(), at: 1)
        action(L("Full Guide"), .fullGuide)
        window?.contentView?.layoutSubtreeIfNeeded(); InterfaceMotion.snapScroll(scroll, to: .zero)
    }
}

extension ConverterApp {
    var shouldOfferGettingStarted: Bool { !busy && files.isEmpty && phase == .empty && !preferences.bool(forKey: "hasSeenGettingStarted") && window.isVisible }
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
        if let panel = guideController?.window { InterfaceMotion.present(panel) }; NSApp.activate(ignoringOtherApps: true)
    }
}
