import AppKit

// Exercise the real AppKit hierarchy with content inspection from the public fixtures.
// In particular, activating constraints before attaching category views used to abort.
@main
struct InterfaceSmoke {
    static func main() throws {
        _ = NSApplication.shared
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
        let initialStatus = app.status.stringValue
        for invalid in ["1e100", "-1", "0", "1.25", "1001"] {
            app.handleEvents(Data("{\"event\":\"file\",\"completed\":\(invalid),\"total\":1000}\n".utf8))
        }
        precondition(app.status.stringValue == initialStatus && app.outcomes.isEmpty)
        precondition(app.window.contentMinSize == NSSize(width: 760, height: 570))
        precondition(app.fileTable.numberOfRows == 0)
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
                let destinationRect = app.destinationCard!.convert(app.destinationCard!.bounds, to: app.bodyScroll!.documentView)
                precondition(app.bodyScroll!.documentVisibleRect.intersects(destinationRect))
                precondition(!app.crsLabel.isHidden && app.crsLabel.stringValue.contains("Geospatial"))
            }
        }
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
        app.optionsDisclosure.state = .on
        app.toggleOptions()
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
        precondition(app.status.stringValue.contains("does not suit"))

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
        precondition(app.rejectedPreset == "mp3" && app.phase == .attention && !app.start.isEnabled && app.status.stringValue.contains("every selected file"))
        app.convertFiles(); precondition(!app.busy && app.process == nil)
        let blockedHere = NSMenuItem(title: "Convert Here", action: #selector(app.convertHere), keyEquivalent: "")
        precondition(!app.validateMenuItem(blockedHere))
        app.setBusy(true); app.setBusy(false); precondition(!app.start.isEnabled)
        let audioSelector = app.selectors["audio"]!; audioSelector.select(audioSelector.itemArray.first { $0.representedObject as? String == "mp3" }!); app.formatChanged(audioSelector)
        precondition(app.rejectedPreset == nil && app.phase == .ready && app.start.isEnabled && app.formatExplanations["audio"]?.stringValue.contains("MP3") == true)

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
        app.busy = true
        app.cancelConversion()
        app.handleEvents(Data(#"{"event":"file","completed":1,"total":2,"result":{"path":"/tmp/late","success":true,"target":"png"}}"#.utf8) + Data([10]))
        precondition(app.status.stringValue == "Cancelling…" && app.outcomes["/tmp/late"]?.failed == false)
        app.busy = false
        app.resultURL = URL(fileURLWithPath: "/tmp")
        app.publishedURLs = []
        let resultsItem = NSMenuItem(title: "Show Results", action: #selector(app.showResults), keyEquivalent: "")
        precondition(!app.validateMenuItem(resultsItem))
        app.showResults()
        precondition(app.status.stringValue.contains("No new outputs"))
        app.clearFiles()
        precondition(app.fileTable.numberOfRows == 0 && !app.queueEmpty.isHidden)
        precondition(app.selectors.isEmpty && !app.start.isEnabled)
        precondition(app.outputBySource.isEmpty && app.changedRows.isEmpty)
        print("Native interface smoke passed: mixed/unsupported batches, compact layout, context actions, service guards, incoming selections, fragmented 1,000-file events, result guards and clear.")
    }
}
