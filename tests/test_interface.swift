import AppKit

// Exercise the real AppKit hierarchy with content inspection from the public fixtures.
// In particular, activating constraints before attaching category views used to abort.
@main
struct InterfaceSmoke {
    static func main() throws {
        _ = NSApplication.shared
        checkFinderSelection()
        try checkBatchTransport()
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let report = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let catalog = Dictionary(uniqueKeysWithValues: FormatCatalog.groups.map { ($0.id, $0.formats) })
        precondition(report["formats"] as? [String: [String]] == catalog)
        let inspected = report["files"] as! [[String: Any]]
        precondition(inspected.count == 6 && inspected.allSatisfy { $0["error"] is NSNull })
        let domain = "ultraconvert-interface-tests-" + UUID().uuidString
        let preferences = UserDefaults(suiteName: domain)!
        defer { preferences.removePersistentDomain(forName: domain) }
        let app = ConverterApp(preferences: preferences)
        app.buildInterface()
        precondition(QueueProgress(total: 1, fraction: .infinity).percent == 0)
        precondition(QueueProgress(total: 1, fraction: 1.1).percent == 99)
        precondition(QueueProgress(total: 500, processed: 200).compact == "40%")
        precondition(QueueProgress(total: 7, processed: 6).compact == "6/7")
        precondition(QueueProgress(total: 0, processed: 3).percent == 100)
        precondition(app.showQueue.state == .on && app.queueActions.isHidden)
        app.showQueue.state = .off; app.queueOptionChanged()
        let queue = app.queuePresenter
        app.handleProgress(["event":"file","completed":1,"total":4])
        app.handleProgress(["event":"file","completed":2,"total":4])
        precondition(app.pendingProgress?.completed == 2 && app.progress.doubleValue == 0.25)
        app.flushOutcomeChanges()
        precondition(app.pendingProgress == nil && app.progress.doubleValue == 0.5)
        app.handleProgress(["event":"file","completed":3,"total":4])
        app.resetOutcomes()
        precondition(app.pendingProgress == nil)
        var changes = 0
        queue.start(total: 1) { preconditionFailure("A short conversion appeared outside the app") }
        queue.advance(fraction: 0.7); queue.advance(fraction: 0.2)
        precondition(queue.menuProgress == nil && queue.current?.percent == 70)
        queue.start(total: 3) { changes += 1 }
        queue.advance(processed: 2); queue.advance(processed: 1)
        RunLoop.current.run(until: Date().addingTimeInterval(1.45))
        precondition(queue.menuProgress?.compact == "2/3" && changes == 1)
        queue.stop(); queue.stop()
        precondition(changes == 2 && queue.menuProgress == nil && queue.current == nil)
        let pdf: [String: Any] = ["category":"pdf", "format":"pdf", "path":"/tmp/example.pdf",
                                  "error":NSNull(), "pages":2, "targets":["png", "jpg", "jpeg", "txt"]]
        let pages = ConverterApp(preferences: preferences)
        pages.buildInterface(); pages.files = ["/tmp/example.pdf"]; pages.infos = [pdf]; pages.buildSelectors()
        precondition(pages.showQueue.state == .off && !pages.queueActions.isHidden)
        precondition(pages.formatExplanations["pdf"]!.stringValue.contains("144 dpi"))
        let output = pages.selectors["pdf"]!
        output.selectItem(at: 3); pages.formatChanged(output)
        precondition(pages.reviewedFormats["pdf"] == "txt" && pages.formatExplanations["pdf"]!.stringValue.contains("selectable"))
        let running = ConverterApp(preferences: preferences)
        running.buildInterface()
        running.phase = .converting; running.setBusy(true)
        let beforeClose = running.status.stringValue
        func escape(_ modifiers: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: running.window.windowNumber, context: nil, characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        }
        _ = running.window.performKeyEquivalent(with: escape([.control]))
        precondition(running.cancellationPrompt == nil && running.status.stringValue == beforeClose)
        precondition(running.window.performKeyEquivalent(with: escape([])))
        precondition(running.cancellationPrompt != nil)
        precondition(!running.windowShouldClose(running.window))
        let first = running.cancellationPrompt!
        precondition(first.buttons.first?.title == "Keep Converting" && first.window.defaultButtonCell === first.buttons.first?.cell)
        precondition(first.buttons.last?.hasDestructiveAction == true)
        precondition(running.applicationShouldTerminate(NSApp) == .terminateCancel && first === running.cancellationPrompt)
        precondition(running.status.stringValue == beforeClose && running.cancel.isEnabled)
        // Completion while the sheet is up must not cancel the next task.
        running.setBusy(false)
        precondition(running.cancellationPrompt == nil && running.status.stringValue == beforeClose)
        running.window.orderOut(nil)
        let initialStatus = app.status.stringValue
        for invalid in ["1e100", "-1", "0", "1.25", "1001"] {
            app.handleEvents(Data("{\"event\":\"file\",\"completed\":\(invalid),\"total\":1000}\n".utf8))
        }
        precondition(app.status.stringValue == initialStatus && app.outcomes.isEmpty)
        precondition(app.window.contentMinSize == NSSize(width: 760, height: 570))
        precondition(app.fileTable.numberOfRows == 0)
        precondition(app.window.initialFirstResponder === app.choose)
        precondition(app.cancel.keyEquivalent == "\u{1b}" && app.start.keyEquivalent == "\r")
        precondition(app.clearFilesButton.title == "Clear Queue" && !app.clearFilesButton.isEnabled)
        precondition(app.clearFilesButton.accessibilityHelp()?.contains("keep all files") == true)
        precondition(app.destination.title == "Choose Folder…" && app.saveDefault.isHidden)
        precondition(app.formatReviewHint.isHidden && app.queueCount.isHidden)
        app.window.setContentSize(app.window.contentMinSize)
        app.window.contentView!.layoutSubtreeIfNeeded()
        let emptyQueue = app.queueEmpty.convert(app.queueEmpty.bounds, to: app.window.contentView)
        let emptyFormats = app.formatEmpty.convert(app.formatEmpty.bounds, to: app.window.contentView)
        precondition(abs(emptyQueue.midY - emptyFormats.midY) <= 1)
        precondition(app.saveReports.state == .on)
        app.saveReports.state = .off
        app.rememberConversionOptions()
        let restored = ConverterApp(preferences: preferences)
        restored.buildInterface()
        precondition(restored.saveReports.state == .off)
        restored.setBusy(true); precondition(!restored.saveReports.isEnabled)
        restored.setBusy(false); precondition(restored.saveReports.isEnabled)
        app.saveReports.state = .on
        app.rememberConversionOptions()
        for selection in [Array(inspected.prefix(1)), inspected, Array(inspected.suffix(2)), inspected] {
            app.infos = selection
            app.files = selection.compactMap { $0["path"] as? String }
            app.buildSelectors()
            app.window.contentView!.layoutSubtreeIfNeeded()
            let categories = Set(selection.compactMap { $0["category"] as? String })
            precondition(Set(app.selectors.keys) == categories)
            precondition(app.fileTable.numberOfRows == selection.count)
            precondition(app.start.isEnabled && app.queueEmpty.isHidden)
            precondition(app.selectors.values.allSatisfy { $0.numberOfItems > 0 })
        }
        // Real six-category advice remains legible and within the scrolling
        // format column at the exact minimum; the primary header has room for
        // complete Settings, Folder Rules and Getting Started labels.
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            app.window.appearance = NSAppearance(named: appearance)
            for size in [NSSize(width: 760, height: 570), NSSize(width: 880, height: 750)] {
                app.window.setContentSize(size); app.window.contentView!.layoutSubtreeIfNeeded()
                precondition(app.formatExplanations.count == 6)
                precondition(!app.formatReviewHint.isHidden && !app.queueCount.isHidden)
                precondition(app.window.contentView!.bounds.size == size)
                precondition(app.bodyScroll!.documentView!.bounds.height <= app.bodyScroll!.documentVisibleRect.height + 1)
                precondition(abs(app.queueSurface.bounds.width - app.formatsScroll.bounds.width) <= 1)
                precondition(app.crs.isDescendant(of: app.formats))
                for field in app.formatExplanations.values {
                    let frame = field.convert(field.alignmentRect(forFrame: field.bounds), to: app.formats)
                    precondition(field.font!.pointSize == 13 && field.textColor == .labelColor)
                    precondition(frame.minX >= -1 && frame.maxX <= app.formats.bounds.width + 1 && frame.height > 0)
                }
                for popup in app.selectors.values {
                    let frame = popup.convert(popup.bounds, to: app.formats)
                    precondition(frame.minX >= -1 && frame.maxX <= app.formats.bounds.width + 1 && frame.height > 0)
                }
                let help = app.helpButton.convert(app.helpButton.bounds, to: app.window.contentView)
                precondition(help.minX >= 0 && help.maxX <= size.width && help.width >= app.helpButton.intrinsicContentSize.width)
                precondition(app.destinationPath.font!.pointSize == 13 && app.destinationPath.textColor == .labelColor)
                app.here = true; app.refreshDestination()
                precondition(app.destinationSummary.stringValue == "Save to: Beside source files")
                let saveSummary = app.destinationSummary.convert(app.destinationSummary.bounds, to: app.window.contentView)
                let saveAction = app.reviewDestination.convert(app.reviewDestination.bounds, to: app.window.contentView)
                precondition(saveSummary.minY >= 0 && saveSummary.maxY <= size.height && saveAction.maxX <= size.width)
                precondition(NSIntersectionRect(saveSummary, saveAction).isEmpty)
                app.reviewSaveLocation(); app.window.contentView!.layoutSubtreeIfNeeded()
                precondition(app.window.firstResponder === app.location)
                let destinationRect = app.destinationCard!.convert(app.destinationCard!.bounds, to: app.bodyScroll!.documentView)
                precondition(app.bodyScroll!.documentVisibleRect.intersects(destinationRect))
                precondition(!app.crsLabel.isHidden && app.crsLabel.stringValue.contains("Geospatial"))
            }
        }
        precondition(app.formatReviewHint.numberOfItems == 7)
        precondition(app.formatReviewHint.itemArray.compactMap { $0.representedObject as? String } == ConverterApp.categoryOrder.filter({ app.selectors[$0] != nil }))
        precondition(app.batchAnnouncement(reportWarning: nil) == app.status.stringValue)
        precondition(app.batchAnnouncement(reportWarning: "Missing report").hasSuffix(" Missing report"))
        precondition(app.formatReviewHint.itemTitles.dropFirst().allSatisfy { $0.contains(" → ") })
        let configIndex = app.formatReviewHint.itemArray.firstIndex { $0.representedObject as? String == "config" }!
        app.formatReviewHint.selectItem(at: configIndex)
        app.jumpToFormat(app.formatReviewHint)
        let config = app.selectors["config"]!
        precondition(app.formatsScroll.documentVisibleRect.intersects(config.convert(config.bounds, to: app.formatsScroll.documentView)))
        precondition(app.window.firstResponder === config)
        let originalTitles = app.location.itemTitles
        app.location.removeAllItems()
        app.location.addItems(withTitles: ["À côté des fichiers d’origine", "Dossier de destination enregistré", "Choisir la destination…"])
        app.window.setContentSize(NSSize(width: 760, height: 570))
        app.window.contentView!.layoutSubtreeIfNeeded()
        precondition(app.location.intrinsicContentSize.width > 200)
        for control in [app.location, app.destination, app.saveDefault] {
            precondition(control.frame.width + 1 >= control.intrinsicContentSize.width)
        }
        app.location.removeAllItems()
        app.location.addItems(withTitles: originalTitles)
        app.refreshDestination()
        // Restore a one-off destination without opening a panel. The menu,
        // path, footer and conversion plan must agree before and after saving.
        let custom = URL(fileURLWithPath: "/tmp/Été 100% %@/Output")
        app.outputURL = custom; app.here = false
        app.refreshDestination()
        app.window.contentView!.layoutSubtreeIfNeeded()
        precondition(app.location.indexOfSelectedItem == 2 && app.location.title == "Selected folder")
        precondition(app.destinationSummary.stringValue.hasSuffix(custom.path))
        precondition(app.destinationPath.stringValue.contains(custom.path))
        precondition(app.destinationPath.stringValue.contains("source paths") && app.destinationParent.stringValue.contains("New Converted folder"))
        app.saveReports.performClick(nil)
        precondition(!app.destinationPath.stringValue.contains("source paths"))
        app.saveReports.performClick(nil)
        precondition(app.destinationPath.stringValue.contains("source paths"))
        precondition(!app.saveDefault.isHidden && app.saveDefault.isEnabled)
        for control in [app.location, app.destination, app.saveDefault] {
            precondition(control.alignmentRect(forFrame: control.frame).width + 1 >= control.intrinsicContentSize.width)
        }
        app.setBusy(true)
        precondition(!app.saveDefault.isEnabled)
        app.saveDefaultFolder()
        precondition(preferences.string(forKey: "defaultFolder") == nil)
        app.setBusy(false)
        app.syncLocationSelection()
        precondition(!app.here && app.outputURL == custom && app.saveDefault.isEnabled)
        app.saveDefaultFolder()
        precondition(app.defaultFolder() == custom && app.location.indexOfSelectedItem == 1)
        precondition(app.saveDefault.isHidden && !app.saveDefault.isEnabled)
        app.location.selectItem(at: 0); app.locationChanged()
        precondition(app.here && app.saveDefault.isHidden)
        precondition(app.optionsDisclosure.accessibilityRole() == .disclosureTriangle)
        precondition(app.optionsDisclosure.accessibilityLabel() == app.optionsDisclosure.title)
        precondition(app.optionsBody.isHidden && !app.optionsDisclosure.isAccessibilityExpanded())
        let batchKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: app.window.windowNumber, context: nil, characters: "b",
            charactersIgnoringModifiers: "b", isARepeat: false, keyCode: 11)!
        precondition(app.window.performKeyEquivalent(with: batchKey))
        precondition(app.optionsDisclosure.isAccessibilityExpanded() && !app.optionsBody.isHidden)
        precondition(app.optionsDisclosure.accessibilityLabel() == app.optionsDisclosure.title)
        precondition(app.window.performKeyEquivalent(with: batchKey))
        precondition(!app.optionsDisclosure.isAccessibilityExpanded() && app.optionsBody.isHidden)
        app.optionsDisclosure.performClick(nil)
        app.window.setFrame(NSRect(origin: app.window.frame.origin, size: app.window.minSize), display: false)
        app.window.contentView!.layoutSubtreeIfNeeded()
        precondition(app.window.contentView!.bounds.width >= 760 && app.window.contentView!.bounds.height >= 570)
        precondition(!app.optionsBody.isHidden && app.queueSurface.frame.width > 0)
        precondition(app.start.frame.width >= 155)
        app.failedPaths = ["/tmp/failed.png"]
        app.reportButton.isHidden = false; app.reveal.isHidden = false
        app.phase = .attention
        app.window.contentView!.layoutSubtreeIfNeeded()
        for button in [app.start, app.reportButton, app.reveal, app.retryButton] {
            let bounds = button.convert(button.bounds, to: app.window.contentView)
            precondition(bounds.minX >= 0 && bounds.maxX <= app.window.contentView!.bounds.width)
            precondition(bounds.minY >= 0 && bounds.maxY <= app.window.contentView!.bounds.height)
        }
        // Being inside a window is insufficient if controls overlap or their
        // labels are squeezed. Exercise the complete recovery toolbar together.
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            app.window.appearance = NSAppearance(named: appearance)
            app.status.stringValue = "Some files could not be converted. Read Report for details, retry the failed files, or show successful results."
            app.window.contentView!.layoutSubtreeIfNeeded()
            let actions = [app.reportButton, app.reveal, app.retryButton, app.start]
            for (index, button) in actions.enumerated() {
                precondition(button.bounds.width + 0.5 >= button.intrinsicContentSize.width)
                let frame = button.convert(button.bounds, to: app.window.contentView)
                for other in actions.dropFirst(index + 1) {
                    let otherFrame = other.convert(other.bounds, to: app.window.contentView)
                    precondition(NSIntersectionRect(frame, otherFrame).isEmpty)
                }
            }
        }
        // Presets choose compatible targets without starting a conversion and
        // surface an unavailable target rather than silently selecting it.
        let image = inspected.first { $0["category"] as? String == "image" }!
        app.infos = [image]; app.files = [image["path"] as! String]
        app.presetFormat = "webp"
        app.buildSelectors()
        precondition(app.selectors["image"]?.selectedItem?.representedObject as? String == "webp")
        precondition(app.presetFormat == nil && !app.busy)
        app.presetFormat = "mp3"
        app.buildSelectors()
        precondition(app.status.stringValue.contains("Images") && app.pendingFormats == ["image": "mp3"])
        precondition(app.selectors["image"]!.title == "Choose…" && app.selectors["image"]!.selectedItem?.representedObject == nil)
        precondition(app.qualityControls["image"]!.isHidden && !app.canConvert)

        // Context presets apply to every selected file. Real video and audio
        // inspection fixtures share MP3; reviewing them still starts no conversion.
        let audio = inspected.first { $0["category"] as? String == "audio" }!
        let video = inspected.first { $0["category"] as? String == "video" }!
        let mp3Item = app.fileTable.menu!.items[0].submenu!.items[0].submenu!.items.first {
            $0.representedObject as? String == "mp3"
        }!
        precondition(app.fileTable.menu!.items[0].title == "Review Only Selected Files Here as")
        precondition(app.fileTable.menu!.items[0].toolTip?.contains("only the selected files") == true)
        app.infos = [video, audio]; app.files = app.infos.compactMap { $0["path"] as? String }
        app.presetFormat = "mp3"
        app.buildSelectors()
        app.fileTable.selectRowIndexes(IndexSet(integersIn: 0..<2), byExtendingSelection: false)
        precondition(app.validateMenuItem(mp3Item))
        precondition(Set(app.selectors.keys) == ["video", "audio"])
        precondition(app.selectors.values.allSatisfy { $0.selectedItem?.representedObject as? String == "mp3" })
        precondition(app.start.isEnabled && !app.busy && app.process == nil && app.presetFormat == nil)

        // Open With must not silently replace an already reviewed queue on rejection.
        let reviewedFiles = app.files
        let oversized = (0...1000).map { "/tmp/large-selection-\($0).wav" }
        precondition(!app.receiveOpenFiles(oversized))
        precondition(app.files == reviewedFiles && app.canConvert && app.process == nil)
        app.busy = true
        precondition(app.receiveOpenFiles([reviewedFiles[0], reviewedFiles[0]]))
        precondition(!app.receiveOpenFiles(Array(oversized.prefix(1000))))
        precondition(app.pendingFiles == [reviewedFiles[0]] && app.files == reviewedFiles)
        app.busy = false; app.pendingFiles = []
        app.window.orderOut(nil); app.here = false
        let command = NSMenuItem(title: "Convert", action: #selector(app.convertCurrentPlan), keyEquivalent: "\r")
        precondition(!app.validateMenuItem(command))
        app.convertCurrentPlan(); app.convertHere(); app.convertToFolder()
        precondition(!app.here && app.process == nil && app.files == reviewedFiles)

        // Mixed categories and unsupported items cannot silently fall back to a
        // second target, even when the handler is invoked without menu validation.
        let unsupported: [String: Any] = ["path": "/tmp/unsupported.wav", "name": "unsupported.wav",
            "category": "audio", "targets": ["mp3"], "error": "Unsupported audio"]
        for selection in [[image, audio], [audio, unsupported]] {
            app.infos = selection; app.files = selection.compactMap { $0["path"] as? String }
            app.buildSelectors()
            app.fileTable.selectRowIndexes(IndexSet(integersIn: 0..<2), byExtendingSelection: false)
            app.here = false
            app.outputURL = URL(fileURLWithPath: "/tmp/UltraConvert-context-review")
            app.location.selectItem(at: 2); app.refreshDestination()
            let filesBefore = app.files, selectedBefore = app.selectedQueuePaths
            let queueBefore = try JSONSerialization.data(withJSONObject: app.queueRows, options: .sortedKeys)
            let targetsBefore = app.selectors.mapValues { $0.selectedItem?.representedObject as? String }
            let destinationBefore = app.outputURL, destinationText = app.destinationPath.stringValue
            precondition(!app.validateMenuItem(mp3Item))
            app.contextConvert(mp3Item)
            precondition(app.files == filesBefore && app.selectedQueuePaths == selectedBefore)
            let queueAfter = try JSONSerialization.data(withJSONObject: app.queueRows, options: .sortedKeys)
            precondition(queueAfter == queueBefore)
            precondition(app.selectors.mapValues { $0.selectedItem?.representedObject as? String } == targetsBefore)
            precondition(!app.here && app.outputURL == destinationBefore && app.destinationPath.stringValue == destinationText)
            precondition(app.presetFormat == nil && !app.busy && app.process == nil)
            precondition(app.status.stringValue.contains("every selected file"))
        }
        app.fileTable.deselectAll(nil)
        precondition(!app.validateMenuItem(mp3Item))
        // A Finder preset for a mixed selection must not silently choose other
        // category defaults. Every conversion entry point stays blocked until
        // the user explicitly chooses compatible per-category formats.
        let audioForPreset = inspected.first { $0["category"] as? String == "audio" }!
        app.infos = [image, audioForPreset]; app.files = app.infos.compactMap { $0["path"] as? String }
        app.presetFormat = "mp3"; app.buildSelectors()
        precondition(app.pendingFormats == ["image": "mp3"] && app.phase == .attention && !app.start.isEnabled && app.status.stringValue.contains("Images"))
        app.convertFiles(); precondition(!app.busy && app.process == nil)
        let blockedHere = NSMenuItem(title: "Convert Here", action: #selector(app.convertHere), keyEquivalent: "")
        precondition(!app.validateMenuItem(blockedHere))
        app.setBusy(true); app.setBusy(false); precondition(!app.start.isEnabled)
        let audioSelector = app.selectors["audio"]!; audioSelector.select(audioSelector.itemArray.first { $0.representedObject as? String == "mp3" }!); app.formatChanged(audioSelector)
        precondition(app.pendingFormats == ["image": "mp3"] && !app.canConvert && app.selectors["audio"]!.title == "MP3")
        precondition(app.formatReviewHint.itemTitles.first == "Review formats · 1 to choose")
        precondition(app.formatReviewHint.itemTitles.contains("Images → Choose…"))
        let pendingCell = app.tableView(app.fileTable, viewFor: nil, row: 0) as! QueueCell
        precondition(pendingCell.detail.stringValue.contains("Choose a format"))
        let imageSelector = app.selectors["image"]!
        imageSelector.selectItem(withTitle: "WEBP"); app.formatChanged(imageSelector)
        precondition(app.pendingFormats.isEmpty && app.phase == .ready && app.start.isEnabled)
        precondition(app.reviewedFormats == ["audio": "mp3", "image": "webp"])
        precondition(imageSelector.itemArray.allSatisfy { $0.representedObject != nil })
        precondition(!app.qualityControls["image"]!.isHidden && app.formatReviewHint.itemTitles.contains("Images → WEBP"))

        // Closing the first gap must not silently accept any remaining formats.
        app.infos = inspected; app.files = inspected.compactMap { $0["path"] as? String }
        app.presetFormat = "mp3"; app.buildSelectors()
        precondition(app.pendingFormats.count == 4 && app.reviewedFormats == ["audio": "mp3", "video": "mp3"])
        let reviewedBatch = app.formatRequests
        app.buildSelectors(reviewing: reviewedBatch)
        precondition(app.pendingFormats.count == 4)
        for (key, target) in [("config", "YAML"), ("document", "RTF"), ("geo", "GPKG"), ("image", "WEBP")] {
            app.convertCurrentPlan(); app.convertToFolder(); app.convertHere(); app.convertFiles()
            precondition(app.process == nil && !app.busy && !app.canConvert)
            let popup = app.selectors[key]!
            popup.selectItem(withTitle: target); app.formatChanged(popup)
            precondition(app.reviewedFormats[key] == target.lowercased())
        }
        precondition(app.pendingFormats.isEmpty && app.canConvert && app.reviewedFormats.count == 6)
        let photoPath = image["path"] as! String
        app.showingPlan = false; app.summary.stringValue = "Old summary"
        app.updateOutcome(["path": photoPath, "error": "Conversion cancelled"])
        app.formatChanged(app.selectors["image"]!)
        let planned = app.tableView(app.fileTable, viewFor: nil, row: app.rowByPath[photoPath]!) as! QueueCell
        precondition(planned.detail.stringValue.contains("WEBP") && planned.detail.stringValue.contains("Last attempt failed"))
        precondition(planned.accessibilityHelp() == "Conversion cancelled." && app.summary.stringValue.contains("last attempt"))
        app.resetOutcomes()

        // A fully skipped selection cannot start via the button, Return or menu.
        var jpeg = image
        jpeg["format"] = "jpg"
        app.infos = [jpeg]
        app.presetFormat = "jpeg"
        app.buildSelectors()
        app.showingPlan = false
        let jpegPath = jpeg["path"] as! String
        app.updateOutcome(["path": jpegPath, "target": "jpeg", "success": true, "output": "/tmp/result.jpeg"])
        let previous = app.tableView(app.fileTable, viewFor: nil, row: 0) as! QueueCell
        precondition(previous.detail.stringValue.contains("Converted"))
        app.skipSame.state = .on
        app.skipOptionChanged()
        precondition(!app.start.isEnabled && app.readyCount == 0 && !app.validateMenuItem(blockedHere))
        precondition(app.status.stringValue.contains("Batch options"))
        let cell = app.tableView(app.fileTable, viewFor: nil, row: 0) as! QueueCell
        precondition(cell.detail.stringValue.contains("Will skip"))
        precondition(app.outputBySource[jpegPath]?.lastPathComponent == "result.jpeg")
        app.resetOutcomes()
        app.convertFiles()
        precondition(!app.busy && app.process == nil)
        app.infos = [jpeg, audioForPreset]
        app.presetFormat = nil
        app.draftTargets = ["image": "jpeg", "audio": "mp3"]
        app.buildSelectors()
        precondition(app.start.isEnabled && app.start.title == "Convert 1 File")
        precondition(app.status.stringValue.contains("1 will be skipped"))
        app.skipSame.state = .off
        app.skipOptionChanged()
        precondition(app.start.isEnabled && app.start.title == "Convert 2 Files")
        app.draftTargets = [:]

        // Unsupported items must remain inspectable without enabling conversion.
        app.infos = [["path": "/tmp/unknown.bin", "name": "unknown.bin", "error": "Unsupported"]]
        app.files = ["/tmp/unknown.bin"]
        app.buildSelectors()
        precondition(app.selectors.isEmpty && !app.start.isEnabled && app.phase == .attention)
        app.fileTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        precondition(app.contextActionEnabled(#selector(app.copyErrors)) == true)
        precondition(app.contextActionEnabled(#selector(app.revealSelectedOutputs)) == false)

        let unsupportedCell = app.tableView(app.fileTable, viewFor: nil, row: 0) as! QueueCell
        precondition(unsupportedCell.isAccessibilityElement() && unsupportedCell.accessibilityRole() == .cell)
        precondition(unsupportedCell.detail.stringValue.contains("Space"))
        precondition(unsupportedCell.accessibilityHelp() == "Unsupported")
        let sourceError = "Source changed after recognition; select it again"
        app.updateOutcome(["path": app.files[0], "error": sourceError, "success": false])
        let failedCell = app.tableView(app.fileTable, viewFor: nil, row: 0) as! QueueCell
        precondition(failedCell.accessibilityHelp() == ResultMessages.localized(sourceError))
        precondition(failedCell.toolTip?.contains(ResultMessages.localized(sourceError)) == true)
        precondition(app.outcomes[app.files[0]]?.text == sourceError)
        let space = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: app.window.windowNumber, context: nil, characters: " ",
            charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
        app.fileTable.keyDown(with: space)
        let errorSheet = app.window.attachedSheet!
        let errorText = errorSheet.initialFirstResponder as! NSTextView
        precondition(errorText.isSelectable && !errorText.isEditable)
        precondition(errorText.string.contains(ResultMessages.localized(sourceError)) && errorText.string.contains(app.files[0]))
        app.window.endSheet(errorSheet)
        failedCell.configure(name: "fresh", detail: "Ready", icon: nil, color: .labelColor, path: "/tmp/fresh")
        precondition(failedCell.accessibilityHelp()?.contains(ResultMessages.localized(sourceError)) != true)
        app.resetOutcomes()

        // Same-frame incoming selections merge instead of silently losing files.
        app.pendingFiles = []
        app.queuePendingFiles(["/tmp/a.png", "/tmp/a.png"])
        app.queuePendingFiles(["/tmp/b.png"])
        precondition(app.pendingFiles == ["/tmp/a.png", "/tmp/b.png"])
        app.pendingFiles = []
        precondition(app.uniquePaths(["/tmp/a.png", "/tmp/./a.png"]) == ["/tmp/a.png"])

        // Services reject concurrent requests and unknown user data before
        // inspecting a file or altering the batch/destination.
        let board = NSPasteboard(name: .init("UltraConvert-interface-test-\(UUID())"))
        board.writeObjects([URL(fileURLWithPath: "/tmp/a.png") as NSURL])
        var serviceError: NSString?
        app.busy = true
        app.prepareConversion(board, userData: "png", error: &serviceError)
        precondition(serviceError != nil && app.files == ["/tmp/unknown.bin"])
        app.busy = false
        serviceError = nil
        app.prepareConversion(board, userData: "../../invalid", error: &serviceError)
        precondition(serviceError != nil)
        board.releaseGlobally()

        // A thousand completion events update the model immediately, then
        // reload changed rows once. Fragmentation must preserve UTF-8 and JSON.
        app.infos = (0..<1000).map { index in
            var item = inspected[0]
            item["path"] = "/tmp/queue-\(index).png"; item["name"] = "Photo \(index).png"
            return item
        }
        app.files = app.infos.compactMap { $0["path"] as? String }
        app.buildSelectors()
        app.showingPlan = false
        app.phase = .converting
        let reloads = app.queueReloadCount
        var events = Data()
        for index in 0..<1000 {
            let event: [String: Any] = ["event": "file", "completed": index + 1, "total": 1000,
                "result": ["path": "/tmp/queue-\(index).png", "name": "Photo 😀 \(index).png", "success": true, "target": "webp", "output": "/tmp/queue-\(index).webp"]]
            events.append(try JSONSerialization.data(withJSONObject: event)); events.append(10)
        }
        for offset in stride(from: 0, to: events.count, by: 997) {
            app.handleEvents(events.subdata(in: offset..<min(offset + 997, events.count)))
        }
        precondition(app.outcomes.count == 1000 && app.outputBySource.count == 1000)
        precondition(app.queueReloadCount == reloads)
        app.flushOutcomeChanges()
        precondition(app.queueReloadCount == reloads + 1 && app.changedRows.isEmpty)
        precondition(app.progress.doubleValue == 1)
        app.setBusy(true)
        app.cancelConversion()
        app.handleEvents(Data(#"{"event":"file","completed":1,"total":2,"result":{"path":"/tmp/late","success":true,"target":"png"}}"#.utf8) + Data([10]))
        precondition(app.status.stringValue == "Cancelling…" && app.outcomes["/tmp/late"]?.failed == false)
        app.setBusy(false)
        app.resultURL = URL(fileURLWithPath: "/tmp")
        app.publishedURLs = []
        let resultsItem = NSMenuItem(title: "Show Results", action: #selector(app.showResults), keyEquivalent: "")
        precondition(!app.validateMenuItem(resultsItem))
        app.showResults()
        precondition(app.status.stringValue.contains("No new outputs"))
        app.fileTable.selectAll(nil)
        let delete = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: app.window.windowNumber, context: nil, characters: "\u{7f}",
            charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51)!
        app.fileTable.keyDown(with: delete)
        precondition(app.fileTable.numberOfRows == 0 && !app.queueEmpty.isHidden)
        precondition(app.selectors.isEmpty && !app.start.isEnabled)
        precondition(app.formatReviewHint.isHidden && app.queueCount.isHidden)
        precondition(app.outputBySource.isEmpty && app.changedRows.isEmpty)
        precondition(app.clearFilesButton.isEnabled && app.clearFilesButton.title == "Undo Clear")
        precondition(app.clearedQueue?.files.count == 1000 && app.clearedQueue?.outcomes["/tmp/late"] == nil)

        // Clear retains just the last review. Use the inspection fixture as
        // the new inspection so this test needs no installed conversion tool.
        let recoveryApp = ConverterApp(preferences: preferences)
        recoveryApp.buildInterface()
        recoveryApp.files = [image["path"] as! String, audio["path"] as! String, "/tmp/unsupported.wav"]
        recoveryApp.infos = [image, audio, unsupported]
        recoveryApp.draftTargets = ["image": "webp"]
        recoveryApp.presetFormat = "mp3"
        recoveryApp.buildSelectors()
        let input = recoveryApp.files[0], failed = recoveryApp.files[1]
        let quality = recoveryApp.qualityControls["image"]!
        quality.slider.doubleValue = 68; quality.custom.state = .on
        recoveryApp.failedPaths = [failed]
        recoveryApp.updateOutcome(["path": failed, "error": "Conversion cancelled"])
        recoveryApp.updateOutcome(["path": recoveryApp.files[2], "error": String(repeating: "X", count: 9000)])
        let previousOutput = URL(fileURLWithPath: "/tmp/restored.png")
        recoveryApp.outputBySource[input] = previousOutput
        recoveryApp.publishedURLs = [previousOutput]
        recoveryApp.reportURLs = [URL(fileURLWithPath: "/tmp/restored-report.json")]
        recoveryApp.fileTable.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        let beforeClear = preferences.persistentDomain(forName: domain)! as NSDictionary
        recoveryApp.clearFilesButton.performClick(nil)
        let saved = recoveryApp.clearedQueue!
        precondition(saved.outcomes["/tmp/unsupported.wav"]?.text == String(repeating: "X", count: 4096) + "…")
        precondition(recoveryApp.files.isEmpty && recoveryApp.clearFilesButton.action == #selector(recoveryApp.undoClearFiles))
        precondition(recoveryApp.publishedURLs.isEmpty && recoveryApp.reportURLs.isEmpty)
        recoveryApp.setBusy(true); recoveryApp.undoClearFiles()
        precondition(!recoveryApp.clearFilesButton.isEnabled && recoveryApp.files.isEmpty && recoveryApp.process == nil)
        recoveryApp.setBusy(false)
        recoveryApp.clearedQueue = nil
        recoveryApp.files = saved.files; recoveryApp.draftTargets = saved.targets
        recoveryApp.infos = [image, audio, unsupported]
        recoveryApp.buildSelectors(reviewing: saved.formatRequests)
        recoveryApp.restoreQueueDetails(saved)
        precondition(recoveryApp.clearFilesButton.title == "Clear Queue" && recoveryApp.selectedQueuePaths == [failed])
        precondition(recoveryApp.pendingFormats == ["image": "mp3"] && !recoveryApp.canConvert)
        precondition(recoveryApp.qualityControls["image"]?.isHidden == true && recoveryApp.qualityControls["image"]?.slider.doubleValue == 68)
        precondition(recoveryApp.failedPaths == [failed] && recoveryApp.outcomes[failed]?.failed == true)
        precondition(recoveryApp.outputBySource[input] == previousOutput && !recoveryApp.reveal.isHidden && !recoveryApp.reportButton.isHidden)
        precondition(beforeClear.isEqual(preferences.persistentDomain(forName: domain)))

        // A replacement at the same path must use fresh diagnostics. A
        // previously reviewed format that disappeared must block conversion.
        recoveryApp.selectors["image"]!.selectItem(withTitle: "WEBP")
        recoveryApp.formatChanged(recoveryApp.selectors["image"]!)
        precondition(recoveryApp.qualityControls["image"]?.quality == 68 && !recoveryApp.qualityControls["image"]!.isHidden)
        recoveryApp.clearFiles()
        let reviewed = recoveryApp.clearedQueue!
        recoveryApp.clearedQueue = nil
        var replacement = image
        replacement["targets"] = ["png"]; replacement["fingerprint"] = [1, 2, 3, 4]
        recoveryApp.files = [input, failed]
        recoveryApp.infos = [replacement, ["path": failed, "error": "File unavailable"]]
        recoveryApp.buildSelectors()
        recoveryApp.restoreQueueDetails(reviewed)
        precondition(recoveryApp.pendingFormats == ["image": "webp"] && recoveryApp.outputBySource.isEmpty)
        precondition(recoveryApp.outcomes[failed] == nil && recoveryApp.failedPaths.isEmpty && !recoveryApp.canConvert)
        precondition(recoveryApp.publishedURLs == [previousOutput] && !recoveryApp.reportButton.isHidden)
        print("Native interface smoke passed: mixed/unsupported batches, compact layout, context actions, service guards, incoming selections, fragmented 1,000-file events, result guards and clear.")
    }
}

extension InterfaceSmoke {
    static func checkFinderSelection() {
        // No Finder windows or physical files. The checked paths below are synthetic.
        func file(_ path: String) -> URL {
            URL(filePath: "/Volumes/Studio/" + path, directoryHint: .inferFromPath)
        }
        let same = (0..<1_000).map { file("Album/été \($0).mp3") }
        var probes = 0
        let large = FinderSelection.plan(same + same + [file("Album/./été 0.mp3")]) { _ in
            probes += 1
            return true
        }
        precondition(large.urls == same && probes == same.count && large.feedback() == nil)
        let folders = (0..<9).map { file("Folder \($0)/clip.mp4") }
        let late = file("Folder 0/Tone.wav")
        let mixed = FinderSelection.plan(folders + [late]) { _ in true }
        precondition(mixed.urls == Array(folders.prefix(8)) + [late])
        precondition(mixed.omittedFolders && !mixed.hasUnavailableItems)
        precondition(mixed.feedback()?.contains("8 folders") == true && mixed.feedback()?.contains("queue") == true)
        precondition(mixed.feedback(reports: true)?.contains("report paths") == true)
        let originalMissing = FinderSelection.plan(folders) { $0 != folders[0].path }
        precondition(originalMissing.urls == Array(folders.dropFirst()) && !originalMissing.omittedFolders)
        precondition(originalMissing.hasUnavailableItems && originalMissing.feedback()?.contains("missing") == true)
        let none = FinderSelection.plan(folders) { _ in false }
        precondition(none.urls.isEmpty && !none.omittedFolders && none.feedback()?.contains("unavailable") == true)
        let invalid = [URL(string: "https://example.invalid/clip")!, URL(string: "file://example.invalid/clip")!,
                       URL(string: "file:///tmp/clip%00.mp4")!]
        let rejected = FinderSelection.plan(invalid) { _ in preconditionFailure("Unexpected lookup outside a local file") }
        precondition(rejected.urls.isEmpty && rejected.hasUnavailableItems)
        let percent = file("Album/100%00 done.png")
        let both = FinderSelection.plan(folders + [late, percent]) { $0 != late.path }
        precondition(both.omittedFolders && both.hasUnavailableItems && both.feedback()?.contains("8 folders") == true)
        precondition(FinderSelection.plan([percent]) { _ in true }.urls == [percent])
    }
}

extension InterfaceSmoke {
    static func checkBatchTransport() throws {
        var messages = EngineMessages(limit: 128)
        var names = [String]()
        let record = Data("{\"name\":\"100% 🌅 été\"}\n".utf8)
        for byte in record { messages.read(Data([byte])) { names.append($0["name"] as! String) } }
        precondition(names == ["100% 🌅 été"] && !messages.overflow)
        messages.read(Data(repeating: 65, count: 129)) { _ in preconditionFailure() }
        messages.read(record + record) { names.append($0["name"] as! String) }
        precondition(names.count == 2 && messages.overflow, "An oversized record cannot inject its suffix or hide the next record")
        var large = EngineMessages()
        let part = Data(repeating: 65, count: 8192)
        large.read(Data("{\"test\":\"".utf8)) { _ in preconditionFailure() }
        for _ in 0..<1024 { large.read(part) { _ in preconditionFailure() } }
        var length = 0
        large.read(Data("\"}\n".utf8)) { length = ($0["test"] as? String)?.utf8.count ?? 0 }
        precondition(length == 8 * 1024 * 1024 && !large.overflow)
        let paths = ["/tmp/Été.json", "/tmp/broken.json"]
        let bad = String(repeating: "⚑", count: 20)
        let version = [Int64(10), 9, 100, 1_791_296_268_028_034_173]
        let rows: [[String: Any]] = [
            ["path": paths[0], "fingerprint": version, "error": NSNull(), "targets": ["yaml"], "category": "config"],
            ["path": paths[1], "fingerprint": version, "error": bad]]
        let recordPlan = try BatchReview(files: paths, infos: rows, formats: ["config": "yaml"])
        defer { recordPlan.remove() }
        let attrs = try FileManager.default.attributesOfItem(atPath: recordPlan.folder.path)
        precondition(attrs[.posixPermissions] as? Int == 0o700)
        let reviewed = try JSONSerialization.jsonObject(with: Data(contentsOf: recordPlan.reviewURL)) as! [[String: Any]]
        precondition(reviewed[0]["fingerprint"] as? [Int64] == version)
        precondition(reviewed[1]["fingerprint"] is NSNull && reviewed[1]["error"] as? String == bad)
        for pathsToCheck in [paths, Array(paths.reversed())] {
            let target = pathsToCheck == paths ? "xml" : "yaml"
            do {
                let invalid = try BatchReview(files: pathsToCheck, infos: rows, formats: ["config": target])
                invalid.remove(); preconditionFailure("Refuse unreviewed formats and changed paths")
            } catch BatchReview.ReviewError.invalid {}
        }
        recordPlan.remove()
        precondition(!FileManager.default.fileExists(atPath: recordPlan.folder.path))
    }
}
