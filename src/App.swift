import AppKit

final class ConverterApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    var window: NSWindow!
    let stack = NSStackView()
    let status = NSTextField(wrappingLabelWithString: L("Files are converted locally on this Mac."))
    let summary = NSTextField(wrappingLabelWithString: "")
    let progress = NSProgressIndicator()
    let choose = NSButton(title: L("Add Files…"), target: nil, action: nil)
    let destination = NSButton(title: L("Choose Folder…"), target: nil, action: nil)
    let start = NSButton(title: L("Convert"), target: nil, action: nil)
    let cancel = NSButton(title: L("Cancel"), target: nil, action: nil)
    let reveal = NSButton(title: L("Show Results"), target: nil, action: nil)
    let reportButton = NSButton(title: L("Show Report"), target: nil, action: nil)
    let helpButton = NSButton(title: L("Help"), target: nil, action: nil)
    let destinationPath = NSTextField(wrappingLabelWithString: "")
    let destinationParent = NSTextField(labelWithString: "")
    let destinationSummary = NSTextField(labelWithString: L("Save to: Beside source files"))
    let reviewDestination = NSButton(title: L("Review Location"), target: nil, action: nil)
    weak var destinationCard: NSView?
    weak var bodyScroll: NSScrollView?
    let formats = NSStackView()
    let location = NSPopUpButton()
    let saveDefault = NSButton(title: L("Save as Default Folder"), target: nil, action: nil)
    let skipSame = NSButton(checkboxWithTitle: L("Skip files already in target format"), target: nil, action: nil)
    let saveReports = NSButton(checkboxWithTitle: L("Save a conversion report"), target: nil, action: nil)
    let openAfter = NSButton(checkboxWithTitle: L("Open results when finished"), target: nil, action: nil)
    let jobs = NSPopUpButton()
    let crs = NSTextField(string: "")
    let crsLabel = uiLabel(L("Geospatial input CRS (optional)"), size: 13, weight: .medium)
    let queueCount = NSTextField(labelWithString: "0")
    let fileTable = QueueTable()
    let queueScroll = NSScrollView()
    let queueSurface = FileDropView()
    let queueActions = NSStackView()
    var queueEmpty: NSView = NSView()
    var formatEmpty = NSStackView()
    var formatPlaceholder: NSView = NSView()
    let formatsScroll = NSScrollView()
    let formatHint = NSTextField(wrappingLabelWithString: L("Available formats"))
    let removeFilesButton = NSButton(title: L("Remove Selected"), target: nil, action: nil)
    let clearFilesButton = NSButton(title: L("Clear Queue"), target: nil, action: nil)
    let retryButton = NSButton(title: L("Retry Failed"), target: nil, action: nil)
    let optionsDisclosure = NSButton()
    let optionsBody = NSStackView()
    let statusIcon = NSImageView()
    var draftTargets: [String: String] = [:]
    var fileIcons: [String: NSImage] = [:]
    var outcomes: [String: (text: String, failed: Bool)] = [:]
    var outputBySource: [String: URL] = [:]
    var failedPaths: [String] = []
    var queueRows: [[String: Any]] = []
    var rowByPath: [String: Int] = [:]
    var changedRows = IndexSet()
    var outcomeRefresh: DispatchWorkItem?
    var pendingProgress: (completed: Int, total: Int, name: String)?
    var queueReloadCount = 0
    var presetFormat: String?
    // Unavailable choices must be resolved per group, including after a
    // reinspection. A choice for Audio cannot approve an image conversion.
    var pendingFormats: [String: String] = [:]
    var reviewedFormats: [String: String] {
        selectors.compactMapValues { $0.selectedItem?.representedObject as? String }
    }
    var readyCount = 0
    var showingPlan = false
    var editingVideo: Bool { qualityControls["video"]?.videoSheet != nil }
    var canConvert: Bool { !busy && !editingVideo && readyCount > 0 && !selectors.isEmpty && pendingFormats.isEmpty && reviewedFormats.count == selectors.count }
    var phase = BatchPhase.empty { didSet { refreshPresentation() } }
    var selectors: [String: NSPopUpButton] = [:]
    var formatExplanations: [String: NSTextField] = [:]
    var qualityControls: [String: CompressionControl] = [:]
    var isEstimatingSize = false
    let formatReviewHint = NSPopUpButton(frame: .zero, pullsDown: true)
    var clearedQueue: QueueRecovery?
    var files: [String] = []
    var infos: [[String: Any]] = []
    var outputURL: URL?
    var resultURL: URL?
    var resultURLs: [URL] = []
    var reportURLs: [URL] = []
    var reportController: ConversionReportWindow?
    var publishedURLs: [URL] = []
    var resultsHere = false
    var process: Process?
    private(set) var cancellationPrompt: NSAlert?
    var busy = false
    #if ULTRACONVERT_INTERFACE_TESTS
    private var testMessages = EngineMessages()
    #endif
    var pendingFiles: [String] = []
    var here = true
    var lastSummary = ""
    let preferences: UserDefaults
    lazy var updater = AppUpdater(preferences: preferences)
    init(preferences: UserDefaults = .standard) { self.preferences = preferences; super.init() }
    var guideController: GettingStarted?
    var settingsController: IntegrationSettings?
    var automation: FolderAutomation?
    var automationError: String?
    var rulesController: FolderRulesWindow?
    let queuePresenter = QueuePresenter()
    let showQueue = NSButton(checkboxWithTitle: L("Show progress outside UltraConvert"), target: nil, action: nil)
    var watcherStatusItem: NSStatusItem?
    var minimizedStartup = false
    var formatPicker: FormatPicker?
    var waitingForAutomationQuit = false
#if ULTRACONVERT_UPDATE_TESTS
    let support = URL(fileURLWithPath: Bundle.main.object(forInfoDictionaryKey: "UCUpdateTestSupport") as! String)
#else
    let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/UltraConvert")
#endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        let launchedAtLogin = StartupPolicy.launchedAtLogin(event: NSAppleEventManager.shared().currentAppleEvent)
        preferences.register(defaults: ["autoRegisterFinderActions": true])
        var args = StartupPolicy.fileArguments(Array(CommandLine.arguments.dropFirst()))
        let initiallyQuiet = StartupPolicy.startsInMenuBar(preferences: preferences, launchedAtLogin: launchedAtLogin, hasFiles: !args.isEmpty || !files.isEmpty, restoringUpdate: preferences.object(forKey: "updateRestoreFiles") != nil, rulesKeepRunning: false)
        NSApp.setActivationPolicy(initiallyQuiet ? .accessory : .regular)
        let menu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L("About UltraConvert"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: L("Settings…"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        addMenuItem(appMenu, L("Folder Rules…"), #selector(showFolderRules), symbol: "square.stack.3d.up")
        addMenuItem(appMenu, L("Check for Updates…"), #selector(checkForUpdates), symbol: "arrow.down.circle")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("Hide UltraConvert"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: L("Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: L("Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let servicesItem = NSMenuItem(title: L("Services"), action: nil, keyEquivalent: "")
        servicesItem.submenu = NSMenu(title: L("Services"))
        appMenu.addItem(servicesItem)
        NSApp.servicesMenu = servicesItem.submenu
        NSApp.servicesProvider = self
        appMenu.addItem(withTitle: L("Quit UltraConvert"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        menu.addItem(appMenuItem)
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: L("File"))
        let openItem = NSMenuItem(title: L("Add Files…"), action: #selector(pickFiles), keyEquivalent: "o")
        openItem.target = self
        fileMenu.addItem(openItem)
        addMenuItem(fileMenu, L("Clear File Queue"), #selector(clearFiles), symbol: "clear")
        addMenuItem(fileMenu, L("Retry Failed Files"), #selector(retryFailed), symbol: "arrow.clockwise")
        let convertItem = NSMenuItem(title: L("Convert"), action: #selector(convertCurrentPlan), keyEquivalent: "\r")
        convertItem.keyEquivalentModifierMask = [.command]
        convertItem.target = self
        fileMenu.addItem(convertItem)
        addMenuItem(fileMenu, L("Convert Here"), #selector(convertHere), symbol: "arrow.down.doc")
        let destinationItem = NSMenuItem(title: L("Convert to Folder…"), action: #selector(convertToFolder), keyEquivalent: "\r")
        destinationItem.keyEquivalentModifierMask = [.command, .shift]
        destinationItem.target = self; fileMenu.addItem(destinationItem)
        fileMenu.addItem(.separator())
        addMenuItem(fileMenu, L("Open Default Destination"), #selector(openDefaultFolder), symbol: "folder")
        addMenuItem(fileMenu, L("Show Results"), #selector(showResults), symbol: "arrow.up.forward.square")
        addMenuItem(fileMenu, L("Show Conversion Report"), #selector(showReport), symbol: "doc.text")
        addMenuItem(fileMenu, L("Copy Result Summary"), #selector(copySummary), symbol: "doc.on.doc")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: L("Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        menu.addItem(fileMenuItem)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: L("Edit"))
        editMenu.addItem(withTitle: L("Undo"), action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: L("Redo"), action: NSSelectorFromString("redo:"), keyEquivalent: "z"); redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        for (title, action, key) in [(L("Cut"), "cut:", "x"), (L("Copy"), "copy:", "c"), (L("Paste"), "paste:", "v"), (L("Select All"), "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        editMenu.addItem(.separator())
        for (title, action, modifiers) in [(L("Find Next"), NSTextFinder.Action.nextMatch, NSEvent.ModifierFlags.command),
                                           (L("Find Previous"), .previousMatch, [.command, .shift])] {
            let item = editMenu.addItem(withTitle: title, action: #selector(NSResponder.performTextFinderAction(_:)), keyEquivalent: "g")
            item.tag = action.rawValue
            item.keyEquivalentModifierMask = modifiers
        }
        editMenuItem.submenu = editMenu
        menu.addItem(editMenuItem)
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: L("Window"))
        windowMenu.addItem(withTitle: L("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: L("Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: L("Bring All to Front"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu; menu.addItem(windowMenuItem); NSApp.windowsMenu = windowMenu
        let helpMenuItem = NSMenuItem()
        let helpMenu = NSMenu(title: L("Help"))
        addMenuItem(helpMenu, L("Getting Started…"), #selector(showQuickStart), symbol: "questionmark.circle")
        addMenuItem(helpMenu, L("Installation and User Guide"), #selector(openGuide), symbol: "book")
        addMenuItem(helpMenu, L("Check Setup…"), #selector(checkSetup), symbol: "checkmark.shield")
        addMenuItem(helpMenu, L("Install Finder Quick Actions…"), #selector(installFinderActions), symbol: "cursorarrow.click")
        addMenuItem(helpMenu, L("Third-Party Licences"), #selector(showLicences), symbol: "doc.text")
        addMenuItem(helpMenu, L("Finder Action Settings…"), #selector(openFinderSettings), symbol: "gearshape")
        helpMenuItem.submenu = helpMenu; menu.addItem(helpMenuItem)
        NSApp.helpMenu = helpMenu
        NSApp.mainMenu = menu
        buildInterface()
        cancel.isEnabled = false
        start.isEnabled = false
        reveal.isHidden = true
        reportButton.isHidden = true
        here = preferences.string(forKey: "outputMode") != "destination"
        if args.count >= 2 && args[0] == "--mode" {
            here = args[1] == "here"
            args.removeFirst(2)
        }
        if args.first == "--" { args.removeFirst() }
        let restoringUpdate = preferences.object(forKey: "updateRestoreFiles") != nil
        let restored = preferences.stringArray(forKey: "updateRestoreFiles") ?? []
        preferences.removeObject(forKey: "updateRestoreFiles")
        let resumeReview = args.isEmpty && restoringUpdate
        let restoredFormats = preferences.dictionary(forKey: "updateRestoreFormats") as? [String: String] ?? [:]
        preferences.removeObject(forKey: "updateRestoreFormats")
        let restoredVideo = takeUpdateVideoOptions(restoring: resumeReview ? restoredFormats["video"] : nil)
        if resumeReview { args = restored.filter { FileManager.default.fileExists(atPath: $0) } }
        outputURL = defaultFolder()
        if let path = preferences.string(forKey: "updateRestoreDestination"), FileManager.default.fileExists(atPath: path) { outputURL = URL(fileURLWithPath: path) }
        preferences.removeObject(forKey: "updateRestoreDestination")
        refreshDestination()
        if preferences.bool(forKey: "autoRegisterFinderActions"),
           FileManager.default.fileExists(atPath: Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/FinderActions").path),
           FinderActions.isInstalledLocation(app: Bundle.main.bundleURL, home: FileManager.default.homeDirectoryForCurrentUser) {
            do { try FinderActions.install(app: Bundle.main.bundleURL, home: FileManager.default.homeDirectoryForCurrentUser); try FormatServices.register(app: Bundle.main.bundleURL) }
            catch { status.stringValue = L("The app is ready. Finder actions need attention; use Help → Install Finder Quick Actions.") }
        }
        startFolderAutomation()
        applyStartupPresentation(launchedAtLogin: launchedAtLogin, hasFiles: !args.isEmpty || !files.isEmpty || !pendingFiles.isEmpty, restoringUpdate: restoringUpdate)
        if !args.isEmpty { loadFiles(args, reviewing: resumeReview ? restoredFormats : [:], restoredVideo: restoredVideo) }
        else if !files.isEmpty { loadFiles(files) }
        startUpdater()
        DispatchQueue.main.async { [weak self] in if let self, self.shouldOfferGettingStarted { self.showQuickStart() } }
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let accepted = receiveOpenFiles(filenames)
        if window != nil { showConverter() }
        sender.reply(toOpenOrPrint: accepted ? .success : .failure)
    }

    func receiveOpenFiles(_ filenames: [String]) -> Bool {
        guard !editingVideo else {
            status.stringValue = L("Finish editing video options before adding files.")
            return false
        }
        guard !filenames.isEmpty else { return false }
        if busy {
            // An incoming open must not dismiss the previous batch’s results or retry list.
            guard phase != .converting, !isEstimatingSize else {
                status.stringValue = L("UltraConvert is processing a batch. Wait for it to finish or cancel, then try again.")
                return false
            }
            return queuePendingFiles(filenames)
        }
        let selected = uniquePaths(filenames)
        guard selected.count <= 1000 else {
            status.stringValue = L("Select at most 1,000 files per batch.")
            return false
        }
        // Finder can send an open request before the window exists.
        if window == nil { files = selected }
        else { loadFiles(selected) }
        return true
    }

    @objc func pickFiles() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = []
        panel.allowsOtherFileTypes = true
        panel.allowsMultipleSelection = true
        panel.message = L("Add files to your conversion queue")
        if let path = preferences.string(forKey: "lastSourceFolder") { panel.directoryURL = URL(fileURLWithPath: path) }
        if panel.runModal() == .OK { acceptPickedFiles(panel.urls.map(\.path)) }
    }

    func acceptPickedFiles(_ paths: [String]) {
        guard !paths.isEmpty, !busy else { return }
        guideController?.close()
        showConverter()
        appendFiles(paths)
    }

    @objc func pickDestination() {
        _ = chooseFolder()
    }

    func chooseFolder() -> Bool {
        guard !busy else { return false }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = L("A new Converted folder will be created here for this batch.")
        panel.directoryURL = outputURL ?? defaultFolder()
        if panel.runModal() == .OK, let url = panel.url {
            outputURL = url
            here = false
            planEditedAfterConversion()
            refreshDestination()
            return true
        }
        return false
    }

    func defaultFolder() -> URL {
        if let path = preferences.string(forKey: "defaultFolder") { return URL(fileURLWithPath: path) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/UltraConvert")
    }

    func refreshDestination() {
        let saved = defaultFolder()
        let folder = outputURL ?? saved
        let custom = !here && folder.standardizedFileURL.path != saved.standardizedFileURL.path
        // A restored custom destination must also be selected in the menu.
        // The conversion plan reads this menu immediately before launching.
        location.item(at: 2)?.title = custom ? L("Selected folder") : L("Choose destination…")
        location.selectItem(at: here ? 0 : (custom ? 2 : 1))
        destinationParent.stringValue = here ? "" : L("New Converted folder in")
        destinationParent.isHidden = here
        destinationSummary.stringValue = here ? L("Save to: Beside source files") : folder.path
        let fullLocation = here ? destinationSummary.stringValue : destinationParent.stringValue + " " + folder.path
        destinationSummary.toolTip = fullLocation
        destinationSummary.setAccessibilityValue(fullLocation)
        destinationPath.stringValue = here
            ? L("Copies go next to the originals. If a name is taken, a number is added.")
            : L("A new Converted folder will be created in %@.", folder.path)
        if !here && saveReports.state == .on {
            destinationPath.stringValue += " " + L("The report includes source paths. Turn it off in Batch options before converting.")
        }
        location.toolTip = here ? L("Single-file outputs go directly beside their sources. Companion files stay together in one folder.") : folder.path
        saveDefault.isHidden = !custom
        saveDefault.isEnabled = !busy && custom
    }

    @objc func queueOptionChanged() { preferences.set(showQueue.state == .off, forKey: "hideQueueProgress") }
    @objc func reportOptionChanged() { planEditedAfterConversion(); refreshDestination() }

    @objc func locationChanged() {
        guard !busy else { return }
        switch location.indexOfSelectedItem {
        case 0: here = true
        case 1: here = false; outputURL = defaultFolder()
        default: pickDestination()
        }
        if location.indexOfSelectedItem < 2 { planEditedAfterConversion() }
        refreshDestination()
    }

    @objc func saveDefaultFolder() {
        guard !busy else { return }
        syncLocationSelection()
        if let url = outputURL, !here {
            preferences.set(url.path, forKey: "defaultFolder")
            refreshDestination()
            status.stringValue = L("Default destination saved: %@.", url.lastPathComponent)
        }
    }

    func syncLocationSelection() {
        if location.indexOfSelectedItem == 0 { here = true }
        else if location.indexOfSelectedItem == 1 { here = false; outputURL = defaultFolder() }
        refreshDestination()
    }

    var canUseConversionMenu: Bool {
        canConvert && window?.isKeyWindow == true && window?.attachedSheet == nil
    }

    @objc func convertCurrentPlan() { guard canUseConversionMenu else { return }; convertFiles() }
    @objc func convertHere() { guard canUseConversionMenu else { return }; here = true; refreshDestination(); convertFiles() }
    @objc func convertToFolder() { guard canUseConversionMenu else { return }; if chooseFolder() { convertFiles() } }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if editingVideo { return false }
        if menuItem.action == #selector(checkForUpdates) { return updater.canCheck }
        if menuItem.action == #selector(contextConvert(_:)) {
            guard !busy, !selectedQueuePaths.isEmpty, let target = menuItem.representedObject as? String, FormatCatalog.all.contains(target) else { return false }
            return selectedQueuePaths.allSatisfy { path in
                guard let row = rowByPath[path], queueRows.indices.contains(row), queueRows[row]["error"] is NSNull else { return false }
                return (queueRows[row]["targets"] as? [String])?.contains(target) == true
            }
        }
        if let enabled = contextActionEnabled(menuItem.action) { return enabled }
        if menuItem.action == #selector(pickFiles) || menuItem.action == #selector(checkSetup) { return !busy }
        if menuItem.action == #selector(clearFiles) { return !busy && !files.isEmpty }
        if menuItem.action == #selector(convertCurrentPlan) || menuItem.action == #selector(convertHere)
            || menuItem.action == #selector(convertToFolder) { return canUseConversionMenu }
        if menuItem.action == #selector(showResults) { return !publishedURLs.isEmpty }
        if menuItem.action == #selector(showReport) { return !reportURLs.isEmpty }
        if menuItem.action == #selector(retryFailed) { return !busy && !failedPaths.isEmpty }
        if menuItem.action == #selector(copySummary) { return !lastSummary.isEmpty }
        return true
    }

    func addMenuItem(_ menu: NSMenu, _ title: String, _ action: Selector, symbol: String) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        menu.addItem(item)
    }

    var guideURL: URL {
        let file = Bundle.main.preferredLocalizations.first == "fr" ? "FR.md" : "USAGE.md"
        return URL(string: "https://github.com/samuel-zhang01/UltraConvert/blob/main/docs/")!.appendingPathComponent(file)
    }
    @objc func openGuide() { NSWorkspace.shared.open(guideURL) }

    @objc func openFinderSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
    }

    @objc func openDefaultFolder() {
        let url = defaultFolder()
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            NSWorkspace.shared.open(url)
        } catch { status.stringValue = L("Could not open default destination: %@", error.localizedDescription) }
    }

    @objc func showReport() {
        presentConversionReport()
    }

    @objc func copySummary() {
        guard !lastSummary.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lastSummary, forType: .string)
        status.stringValue = L("Result summary copied.")
    }

    @objc func checkSetup() {
        guard !busy else { return }
        setBusy(true)
        phase = .checking
        progress.isIndeterminate = true; progress.startAnimation(nil)
        status.stringValue = L("Checking local engines and Finder action files…")
        launch([], script: "diagnostics.py") { _, output, error in
            self.setBusy(false)
            self.progress.stopAnimation(nil); self.progress.isIndeterminate = false
            defer { self.finishManualWork() }
            guard let report = output,
                  let checks = report["checks"] as? [[String: Any]] else {
                self.phase = .attention
                self.status.stringValue = L("Setup check could not run: %@", String(error.suffix(600)))
                return
            }
            let ready = report["ok"] as? Bool == true
            self.phase = ready ? (self.files.isEmpty ? .empty : .ready) : .attention
            self.status.stringValue = ready ? L("Setup checks passed. Finder switches are managed in System Settings.") : L("Setup needs attention. See the checks below.")
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let text = SetupSummary.render(version: version, environment: report["environment"] as? String ?? "", checks: checks)
            let alert = NSAlert()
            alert.messageText = ready ? L("Your local setup is ready") : L("Repair your setup")
            alert.informativeText = L("These checks run locally. Copying does not send anything.")
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 490, height: 270))
            scroll.hasVerticalScroller = true
            let view = NSTextView(frame: scroll.bounds)
            view.string = text; view.isEditable = false; view.isSelectable = true
            view.font = .systemFont(ofSize: 13)
            view.autoresizingMask = [.width]; view.isVerticallyResizable = true
            view.textContainer?.widthTracksTextView = true
            scroll.documentView = view; alert.accessoryView = scroll
            alert.addButton(withTitle: L("Done"))
            alert.addButton(withTitle: L("Copy Setup Report"))
            alert.addButton(withTitle: L("Finder Settings"))
            alert.beginSheetModal(for: self.window) { response in
                if response == .alertSecondButtonReturn {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                    self.status.stringValue = L("Setup report copied. Nothing was uploaded.")
                }
                if response == .alertThirdButtonReturn { self.openFinderSettings() }
            }
        }
    }

    func finishManualWork() {
        guard !busy else { return }
        if !pendingFiles.isEmpty {
            let next = pendingFiles
            pendingFiles = []
            loadFiles(next)
            return
        }
        // Deferred relaunch snapshots the final selectors. Only resume after all UI
        // state and recovery data are committed, including any pending inspection.
        automation?.manualBatchFinished()
        updater.workDidFinish()
    }

    func setBusy(_ value: Bool) {
        busy = value
        if !value, let alert = cancellationPrompt {
            cancellationPrompt = nil
            if window?.attachedSheet === alert.window { window.endSheet(alert.window) }
        }
        guideController?.setBusy(value)
        if !value { progress.stopAnimation(nil); progress.isIndeterminate = false }
        choose.isEnabled = !value
        destination.isEnabled = !value
        cancel.isEnabled = value
        for control in selectors.values { control.isEnabled = !value }
        for control in qualityControls.values { control.setEnabled(!value) }
        crs.isEnabled = !value
        location.isEnabled = !value
        jobs.isEnabled = !value
        skipSame.isEnabled = !value
        openAfter.isEnabled = !value
        showQueue.isEnabled = !value
        saveReports.isEnabled = !value
        saveDefault.isEnabled = !value && !saveDefault.isHidden
        refreshPresentation()
    }

    func launch(_ args: [String], script: String = "convert.py", completion: @escaping (Int32, [String: Any]?, String) -> Void) {
        let task = Process()
        let backend: BackendPaths
        do { backend = try backendPaths() }
        catch { completion(1, nil, error.localizedDescription); return }
        backend.configure(task, script: script, arguments: args)
        guard FileManager.default.isExecutableFile(atPath: task.executableURL!.path) else {
            completion(1, nil, backend.bundled ? L("The app's conversion runtime is incomplete. Download a complete replacement app.") : L("The conversion runtime is missing. Run python3 install.py from the UltraConvert repository."))
            return
        }
        let stdout = Pipe(), stderr = Pipe()
        task.standardOutput = stdout; task.standardError = stderr
        process = task
        do { try task.run() }
        catch { process = nil; completion(1, nil, error.localizedDescription); return }
        let stderrGroup = DispatchGroup()
        let stderrCapture = LockedCapture()
        stderrGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            while true {
                let chunk = stderr.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                stderrCapture.append(chunk)
            }
            stderrGroup.leave()
        }
        DispatchQueue.global(qos: .userInitiated).async {
            var messages = EngineMessages()
            var final: [String: Any]?
            while true {
                let chunk = stdout.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                messages.read(chunk) { event in
                    switch event["event"] as? String {
                    case "encoding", "estimating", "file":
                        DispatchQueue.main.async { self.handleProgress(event) }
                    case "complete", nil:
                        final = event
                    default: break
                    }
                }
            }
            task.waitUntilExit()
            stderrGroup.wait()
            let report = final
            let diagnostic = messages.overflow ? L("The conversion tool returned more data than the safety limit allows.") : stderrCapture.text()
            // FIFO delivery keeps the last file event ahead of completion.
            DispatchQueue.main.async {
                self.process = nil
                completion(task.terminationStatus, report, diagnostic)
            }
        }
    }

    func loadFiles(_ selected: [String], restoring recovery: QueueRecovery? = nil, reviewing review: [String: String] = [:], restoredVideo: VideoOptions? = nil) {
        guard !editingVideo else { return }
        guard !busy else { queuePendingFiles(selected); return }
        let selected = uniquePaths(selected)
        guard selected.count <= 1000 else { status.stringValue = L("Select at most 1,000 files per batch."); return }
        guard !selected.isEmpty else { clearFiles(); return }
        clearedQueue = nil
        let request = presetFormat
        presetFormat = nil
        pendingFormats = [:]
        for (key, popup) in selectors {
            if let value = popup.selectedItem?.representedObject as? String { draftTargets[key] = value }
        }
        files = selected
        resetOutcomes()
        let selectedPaths = Set(selected)
        fileIcons = fileIcons.filter { selectedPaths.contains($0.key) }
        infos = []; readyCount = 0; selectors.removeAll()
        formats.arrangedSubviews.forEach { formats.removeArrangedSubview($0); $0.removeFromSuperview() }
        resultURL = nil; resultURLs = []; lastSummary = ""
        reportURLs = []; publishedURLs = []; resultsHere = false
        reportButton.isHidden = true
        crs.stringValue = ""; crs.isHidden = true; crsLabel.isHidden = true
        if recovery == nil, let first = selected.first { preferences.set(URL(fileURLWithPath: first).deletingLastPathComponent().path, forKey: "lastSourceFolder") }
        summary.stringValue = ""
        setBusy(true)
        phase = .inspecting
        refreshQueue()
        status.stringValue = selected.count == 1 ? L("Recognising 1 file…") : L("Recognising %ld files…", selected.count)
        progress.isIndeterminate = true; progress.startAnimation(nil)
        reveal.isHidden = true
        launch(["--inspect", "--jobs", String(jobs.indexOfSelectedItem + 1), "--"] + files) { code, output, error in
            defer {
                if let recovery { self.restoreQueueDetails(recovery) }
                self.finishManualWork()
            }
            self.progress.stopAnimation(nil); self.progress.isIndeterminate = false
            self.setBusy(false)
            guard code == 0, let infos = output?["files"] as? [[String: Any]], !infos.isEmpty,
                  infos.allSatisfy({ $0["path"] is String }) else {
                self.phase = .attention
                if code == 130 || code == 15 {
                    self.status.stringValue = L("Recognition cancelled. Add files to try again.")
                } else {
                    self.status.stringValue = error.isEmpty
                        ? L("File recognition stopped. Add the files again to retry.")
                        : L("Could not inspect files: %@", String(error.suffix(1200)))
                }
                self.start.isEnabled = false
                self.refreshQueue()
                return
            }
            var seen = Set<String>()
            self.infos = infos.filter { info in
                guard let path = info["path"] as? String else { return false }
                return seen.insert(path).inserted
            }
            self.files = self.infos.compactMap { $0["path"] as? String }
            self.presetFormat = request
            self.buildSelectors(reviewing: recovery?.formatRequests ?? review, restoredVideo: restoredVideo)
        }
    }

    // Match the quick navigation menu to the vertical order of the cards.
    static let categoryOrder = ["image", "document", "video", "audio", "geo", "config", "pdf"]

    func buildSelectors(reviewing review: [String: String] = [:], restoredVideo: VideoOptions? = nil) {
        let previousVideo = qualityControls["video"]
        flushQualityPreferences()
        formats.arrangedSubviews.forEach { formats.removeArrangedSubview($0); $0.removeFromSuperview() }
        selectors.removeAll(); formatExplanations.removeAll(); qualityControls.removeAll()
        var groups: [String: [[String: Any]]] = [:]
        for info in infos where info["error"] is NSNull {
            groups[info["category"] as? String ?? "", default: []].append(info)
        }
        pendingFormats = [:]
        let remembered = preferences.dictionary(forKey: "formats") as? [String: String] ?? [:]
        let defaults = ["image": "png", "geo": "gpkg", "document": "docx", "audio": "flac", "video": "mp4", "config": "json", "pdf": "png"]
        for key in Self.categoryOrder {
            guard let items = groups[key], let initial = items.first?["targets"] as? [String] else { continue }
            var allowed = Set(initial)
            for item in items.dropFirst() {
                allowed.formIntersection(item["targets"] as? [String] ?? [])
            }
            let common = initial.filter(allowed.contains)
            guard let group = FormatCatalog.groups.first(where: { $0.id == key }) else { continue }
            let image = uiSymbol(group.symbol, size: 14)
            let label = uiLabel("\(group.title) · \(items.count)", size: 13, weight: .medium)
            let popup = NSPopUpButton()
            popup.addItems(withTitles: common.map { $0 == "alac" ? "ALAC (.m4a)" : $0.uppercased() })
            for (index, format) in common.enumerated() { popup.item(at: index)?.representedObject = format }
            let requested = presetFormat ?? review[key]
            let preferred = [requested, draftTargets[key], remembered[key], defaults[key]]
                .compactMap { $0 }.first { allowed.contains($0) }
            if let preferred, let index = common.firstIndex(of: preferred) { popup.selectItem(at: index) }
            popup.target = self; popup.action = #selector(formatChanged(_:))
            popup.setAccessibilityLabel(L("%@ output format", group.title))
            let heading = NSStackView(views: [image, label, NSView(), popup]); heading.spacing = 6
            let row = NSStackView(views: [heading])
            row.orientation = .vertical; row.alignment = .leading; row.spacing = 6
            heading.widthAnchor.constraint(equalTo: row.widthAnchor).isActive = true
            popup.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.42).isActive = true
            let advice = uiLabel(FormatCatalog.advice(popup.selectedItem?.representedObject as? String ?? "", surround: items.contains { ($0["channels"] as? Int ?? 0) > 2 }, fromPDF: key == "pdf"), size: 13, color: .labelColor)
            advice.isSelectable = true; advice.setAccessibilityLabel(L("Format advice for %@", group.title))
            row.addArrangedSubview(advice); advice.widthAnchor.constraint(equalTo: row.widthAnchor).isActive = true; formatExplanations[key] = advice
            if ["audio", "video", "image"].contains(key) {
                let quality = CompressionControl(category: key, target: popup.selectedItem?.representedObject as? String ?? "", infos: items, preferences: preferences)
                if key == "video", review[key] == quality.target, presetFormat == nil {
                    if let restoredVideo { quality.videoOptions = restoredVideo }
                    else if let previousVideo, previousVideo.target == quality.target { quality.videoOptions = previousVideo.activeVideoOptions }
                }
                quality.videoEditingFinished = { [weak self] in self?.updater.workDidFinish() }
                quality.formatAdvice = advice
                quality.onPlanEdited = { [weak self] in self?.planEditedAfterConversion() }
                quality.estimateAction = { [weak self] in self?.estimateSize($0) }
                quality.skipsMatchingFiles = skipSame.state == .on
                quality.refresh()
                row.addArrangedSubview(quality); quality.widthAnchor.constraint(equalTo: row.widthAnchor).isActive = true
                qualityControls[key] = quality
            }
            if key == "geo" {
                for field in [crsLabel, crs] {
                    row.addArrangedSubview(field)
                    field.widthAnchor.constraint(equalTo: row.widthAnchor).isActive = true
                }
            }
            if !selectors.isEmpty {
                let divider = NSBox(); divider.boxType = .separator
                formats.addArrangedSubview(divider)
                divider.widthAnchor.constraint(equalTo: formats.widthAnchor).isActive = true
            }
            formats.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: formats.widthAnchor).isActive = true
            selectors[key] = popup
            if let requested, !allowed.contains(requested) {
                requireFormatChoice(key, unavailable: requested)
            }
        }
        crs.isHidden = groups["geo"] == nil; crsLabel.isHidden = crs.isHidden
        updateFormatNavigation()
        refreshPlan()
        if let presetFormat, canConvert { status.stringValue += L(" %@ selected.", presetFormat.uppercased()) }
        presetFormat = nil
        summary.stringValue = ""
        refreshDestination()
        refreshQueue()
        InterfaceMotion.snapScroll(formatsScroll, to: .zero)
        InterfaceMotion.reveal(formats)
    }

    @objc func convertFiles() {
        guard canConvert else { return }
        let review: BatchReview
        do { review = try BatchReview(files: files, infos: infos, formats: reviewedFormats) }
        catch { status.stringValue = error.localizedDescription; return }
        resultURL = nil; resultURLs = []; lastSummary = ""
        reportURLs = []; publishedURLs = []; resultsHere = false
        reveal.isHidden = true; reportButton.isHidden = true
        syncLocationSelection()
        rememberConversionOptions()
        setBusy(true)
        resetOutcomes()
        showingPlan = false
        phase = .converting
        fileTable.reloadData()
        progress.doubleValue = 0
        progress.isIndeterminate = true; progress.startAnimation(nil)
        status.stringValue = L("Converting…")
        summary.stringValue = L("You can cancel. Completed outputs will be kept.")
        var args = ["--plan", review.planURL.path, "--review", review.reviewURL.path, "--compact-progress",
                    "--jobs", String(jobs.indexOfSelectedItem + 1), "--progress"]
        args += here ? ["--here"] : ["--output", (outputURL ?? defaultFolder()).path]
        if skipSame.state == .on { args += ["--skip-same"] }
        if saveReports.state == .off { args.append("--no-report") }
        args += qualityArguments
        args += sourceCRSArguments
        if showQueue.state == .on {
            queuePresenter.start(total: files.count) { [weak self] in self?.refreshMenuBar(progressOnly: true) }
        }
        launch(args + ["--"] + files) { code, output, error in
            defer { self.finishManualWork() }
            review.remove()
            self.queuePresenter.stop()
            self.setBusy(false)
            self.failedPaths = self.files.filter { self.outcomes[$0]?.failed == true }
            self.flushOutcomeChanges()
            var reportWarning: String?
            if let report = output, report["event"] as? String == "complete" {
                self.resultURL = (report["output"] as? String).flatMap { $0.isEmpty ? nil : URL(filePath: $0, directoryHint: .isDirectory) }
                self.resultURLs = (report["outputs"] as? [String] ?? []).map { URL(filePath: $0, directoryHint: .inferFromPath) }
                self.reportURLs = (report["reports"] as? [String] ?? []).map { URL(filePath: $0, directoryHint: .inferFromPath) }
                self.publishedURLs = (report["result_files"] as? [String] ?? []).map { URL(filePath: $0, directoryHint: .inferFromPath) }
                self.resultsHere = report["placement"] as? String == "here"
                let totals = L("%ld converted, %ld skipped, %ld failed.", report["success"] as? Int ?? 0,
                               report["skipped"] as? Int ?? 0, report["failed"] as? Int ?? 0)
                    + (code == 130 ? " " + L("Cancelled.") : "")
                self.status.stringValue = totals
                let failures = report["failed"] as? Int ?? 0
                self.phase = failures > 0 || code != 0 ? .attention : .complete
                if (report["report_failures"] as? Int ?? 0) > 0 {
                    self.phase = .attention
                    self.summary.stringValue = L("Some reports could not be saved. Check each file in the queue. Completed outputs are safe.")
                    reportWarning = self.summary.stringValue
                } else if self.outcomes.count != self.files.count || failures != self.failedPaths.count {
                    self.phase = .attention
                    self.summary.stringValue = L("Some file details are unavailable. Check completed outputs in Finder before trying again.")
                    reportWarning = self.summary.stringValue
                } else if self.reportURLs.isEmpty {
                    self.summary.stringValue = failures == 0 ? L("Originals retained. No conversion report saved.") : L("Review errors in the queue. Retry Failed selects only those files. No conversion report saved.")
                } else if failures > 0 {
                    self.summary.stringValue = (failures == 1 ? L("1 file needs attention.") : L("%ld files need attention.", failures))
                        + " " + L("Select a failed file and press Space for details, or open Report. Retry Failed loads those files for review.")
                } else if self.publishedURLs.isEmpty {
                    self.summary.stringValue = L("No new files were created. Matching files stayed at their original locations; see Report for details.")
                } else if self.resultsHere {
                    self.summary.stringValue = L("Saved beside the originals. Companion files use one folder. Reports are kept separately; click Report for details.")
                } else {
                    self.summary.stringValue = self.resultURLs.count == 1
                        ? L("Saved in one output folder. Originals retained. Click Report for format notes.")
                        : L("Saved in %ld output folders. Originals retained. Click Report for format notes.", self.resultURLs.count)
                }
                self.reveal.isHidden = self.publishedURLs.isEmpty
                self.reportButton.isHidden = self.reportURLs.isEmpty
                self.lastSummary = "UltraConvert: " + totals
                self.progress.doubleValue = 1
                if self.openAfter.state == .on && !self.publishedURLs.isEmpty { self.showResults() }
            } else {
                // Keep links from completed file events even when the engine
                // stops before the final summary. Never retry successful rows.
                self.phase = .attention
                self.publishedURLs = self.files.compactMap { self.outputBySource[$0] }
                self.resultsHere = true
                self.reveal.isHidden = self.publishedURLs.isEmpty
                self.status.stringValue = code == 130 || code == 15 ? L("Cancelled.") : L("Conversion stopped (exit %ld).", Int(code))
                self.summary.stringValue = error.isEmpty
                    ? L("The batch stopped before the final summary. Check the queue before trying again.")
                    : ResultMessages.localized(String(error.suffix(1200)))
            }
            self.refreshPresentation()
            self.ensureEstimateVisible()
            self.announceBatchOutcome(reportWarning: reportWarning)
        }
    }

    // Announce the final counts once. Progress ticks and raw paths stay silent.
    func batchAnnouncement(reportWarning: String?) -> String {
        [status.stringValue, reportWarning].compactMap { $0 }.joined(separator: " ")
    }

    func announceBatchOutcome(reportWarning: String?) {
        guard let window, window.isKeyWindow, phase == .complete || phase == .attention else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
            userInfo: [.announcement: batchAnnouncement(reportWarning: reportWarning), .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    #if ULTRACONVERT_INTERFACE_TESTS
    func handleEvents(_ chunk: Data) {
        testMessages.read(chunk) { handleProgress($0) }
    }
    #endif

    func handleProgress(_ event: [String: Any]) {
        if event["event"] as? String == "estimating", isEstimatingSize, cancel.isEnabled,
           let sample = event["sample"] as? Int, let total = event["total"] as? Int,
           (1...3).contains(total), (1...total).contains(sample) {
            status.stringValue = L("Estimating size · sampling scene %ld of %ld…", sample, total)
        }
        if event["event"] as? String == "encoding", phase == .converting, cancel.isEnabled,
           let fraction = event["fraction"] as? Double, fraction.isFinite, (0...0.99).contains(fraction) {
            progress.stopAnimation(nil); progress.isIndeterminate = false
            progress.doubleValue = max(progress.doubleValue, fraction)
            queuePresenter.advance(fraction: progress.doubleValue)
            status.stringValue = L("Encoding video/audio… %ld%%", Int(progress.doubleValue * 100))
        }
        if event["event"] as? String == "file", let completed = event["completed"] as? Int,
           let total = event["total"] as? Int, (1...1000).contains(total), (1...total).contains(completed) {
            let result = event["result"] as? [String: Any] ?? [:]
            updateOutcome(result)
            // Store every outcome, but draw only the newest counter and name
            // alongside the existing row refresh. Show the first event at once.
            pendingProgress = (completed, total, result["name"] as? String ?? L("file"))
            if completed == 1 || completed == total { displayPendingProgress() }
            scheduleOutcomeRefresh()
        }
    }

    func displayPendingProgress() {
        guard let event = pendingProgress else { return }
        pendingProgress = nil
        if progress.isIndeterminate { progress.stopAnimation(nil); progress.isIndeterminate = false }
        progress.doubleValue = Double(event.completed) / Double(event.total)
        if event.total == queuePresenter.current?.total { queuePresenter.advance(processed: event.completed) }
        if !busy || cancel.isEnabled {
            status.stringValue = L("%ld of %ld processed · %@", event.completed, event.total, event.name)
        }
    }

    func updateOutcome(_ item: [String: Any]) {
        guard let path = item["path"] as? String else { return }
        if let error = item["error"] as? String { outcomes[path] = (error, true) }
        else if item["skipped"] as? Bool == true { outcomes[path] = (L("Skipped · already in target format"), false) }
        else if item["success"] as? Bool == true { outcomes[path] = (L("Converted to %@", (item["target"] as? String ?? "").uppercased()), false) }
        if let output = item["output"] as? String, !output.isEmpty { outputBySource[path] = URL(filePath: output, directoryHint: .inferFromPath) }
        if let row = rowByPath[path] { changedRows.insert(row) }
    }

    @objc func cancelConversion() {
        guard busy, cancel.isEnabled else { return }
        if let process, process.isRunning { process.terminate() }
        status.stringValue = L("Cancelling…")
        cancel.isEnabled = false
    }
    @objc func showResults() {
        guard !publishedURLs.isEmpty else { status.stringValue = L("No new outputs in this batch. Check the queue for skipped or failed files."); return }
        if resultsHere { revealInFinder(publishedURLs) }
        else if resultURLs.count > 1 { revealInFinder(resultURLs) }
        else if let url = resultURL { NSWorkspace.shared.open(url) }
    }
    // Cancel, Escape, Close and Quit all use the same safe default. A late
    // reply cannot cancel another job after the original one has finished.
    @objc func confirmInterruption() {
        guard busy, cancel.isEnabled, window?.attachedSheet == nil else { return }
        guard phase == .converting else { cancelConversion(); return }
        guard let window, cancellationPrompt == nil else { return }
        let prompt = NSAlert()
        prompt.messageText = L("Cancel the current conversion?")
        prompt.informativeText = L("Completed files stay on disk. Cancelling discards work on unfinished files and leaves the converter open.")
        let keep = prompt.addButton(withTitle: L("Keep Converting"))
        keep.keyEquivalent = "\u{1b}"
        prompt.addButton(withTitle: L("Cancel Conversion")).hasDestructiveAction = true
        prompt.window.defaultButtonCell = keep.cell as? NSButtonCell
        cancellationPrompt = prompt
        window.makeKeyAndOrderFront(nil)
        prompt.beginSheetModal(for: window) { [weak self, weak prompt] response in
            guard let self, let prompt, self.cancellationPrompt === prompt else { return }
            self.cancellationPrompt = nil
            if response == .alertSecondButtonReturn && self.busy && self.phase == .converting {
                self.cancelConversion()
            }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if busy { confirmInterruption(); return false }
        if automation?.keepsRunning == true { sender.orderOut(nil); if rulesController?.window?.isVisible != true { NSApp.setActivationPolicy(.accessory) }; return false }
        NSApp.terminate(nil); return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // An update must never cancel a conversion to get the app out of its way.
        if updater.isRelaunching && busy { return .terminateCancel }
        if rulesController?.window?.isVisible == true && rulesController?.mayDiscard() == false { return .terminateCancel }
        if busy { confirmInterruption(); return .terminateCancel }
        rulesController?.cancelPreview()
        automation?.stop()
        if automation?.running == true || (rulesController?.previewWorkCount ?? 0) > 0 { waitingForAutomationQuit = true; return .terminateLater }
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) {
        queuePresenter.stop()
        flushQualityPreferences()
    }
    var sourceCRSArguments: [String] {
        let value = crs.stringValue.trimmingCharacters(in: .whitespaces)
        return !crs.isHidden && !value.isEmpty ? ["--source-crs", value] : []
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class LockedCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ chunk: Data) {
        lock.lock(); defer { lock.unlock() }
        data.append(chunk)
        if data.count > 64 * 1024 { data.removeFirst(data.count - 64 * 1024) }
    }
    func text() -> String {
        lock.lock(); defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}

#if !ULTRACONVERT_INTERFACE_TESTS
@main
struct UltraConvertMain {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "--version" {
            print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development")
            return
        }
        if CommandLine.arguments.dropFirst().first == "--check-setup" {
            do {
                let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/UltraConvert")
                let backend = try BackendPaths(contents: Bundle.main.bundleURL.appendingPathComponent("Contents"), support: support)
                let process = Process()
                backend.configure(process, script: "diagnostics.py", arguments: [])
                process.standardOutput = FileHandle.standardOutput; process.standardError = FileHandle.standardError
                try process.run(); process.waitUntilExit(); exit(process.terminationStatus)
            } catch {
                FileHandle.standardError.write(Data(("Setup check could not start: " + error.localizedDescription + "\n").utf8)); exit(1)
            }
        }
        let app = NSApplication.shared
        // Install file icons before the staged workflows are swapped into place. Finder
        // Settings uses their document icons, independently of the Quick Action image.
        if CommandLine.arguments.dropFirst().first == "--brand-workflows" {
            guard let iconURL = Bundle.main.url(forResource: "UltraConvert", withExtension: "icns"),
                  let icon = NSImage(contentsOf: iconURL), CommandLine.arguments.count > 2 else { exit(1) }
            for path in CommandLine.arguments.dropFirst(2) {
                let url = URL(fileURLWithPath: path)
                let marker = url.appendingPathComponent("Contents/ultraconvert-managed.json")
                guard url.pathExtension == "workflow",
                      let data = try? Data(contentsOf: marker),
                      let owner = try? JSONSerialization.jsonObject(with: data) as? [String: String],
                      owner["owner"] == "UltraConvert",
                      NSWorkspace.shared.setIcon(icon, forFile: path, options: []) else { exit(1) }
            }
            exit(0)
        }
        let delegate = ConverterApp()
        app.delegate = delegate
        // NSApplication's delegate is weak. Keep its controllers and action
        // closures alive for the entire event loop, including optimized builds.
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
