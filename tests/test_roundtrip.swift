import AppKit

/// Exercise the real Process pipes and the hidden converter together. The test
/// home and packaged engine come from the local native test runner.
@main
struct BatchRoundTrip {
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let domain = "local.ultraconvert.roundtrip." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let app = ConverterApp(preferences: defaults)
        let support = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).resolvingSymlinksInPath()
        precondition(app.support.resolvingSymlinksInPath().path == support.path)
        let root = support.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        app.buildInterface()
        app.startUpdater()
        app.saveReports.state = .off
        app.openAfter.state = .off
        app.skipSame.state = .off
        app.here = true
        app.refreshDestination()

        func settle(_ name: String) {
            let deadline = Date().addingTimeInterval(60)
            while app.busy && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.025))
            }
            precondition(!app.busy && app.process == nil && !app.window.isVisible, name)
            print(name, app.phase, app.status.stringValue)
        }

        let inputs = ["Cafe\u{0301}.json", "Second.json", "Next.json"].map { root.appendingPathComponent($0) }
        for (index, path) in inputs.enumerated() {
            try Data("{\"name\":\"item\(index)\"}".utf8).write(to: path)
        }
        app.presetFormat = "yaml"
        app.loadFiles(inputs.prefix(2).map(\.path))
        var restored = false
        let deferred = app.updater.prepareRelaunch {
            restored = true
            app.updater.beforeRelaunch()
        }
        settle("Inspect and defer relaunch")
        precondition(deferred && restored && app.canConvert)
        precondition(defaults.dictionary(forKey: "updateRestoreFormats") as? [String: String] == ["config": "yaml"])
        // On macOS the engine canonicalizes /var to /private/var, whereas
        // Foundation preserves the shorter spelling for the same temporary file.
        let second = app.files[1]
        precondition(URL(fileURLWithPath: second).lastPathComponent == inputs[1].lastPathComponent)
        app.updater.finishedCycle(error: CocoaError(.userCancelled))

        // The swap must fail only the affected row. A Finder open in flight
        // must not hide either the successful output or the retry action.
        try Data("{\"name\":\"changed\"}".utf8).write(to: inputs[1], options: .atomic)
        app.convertFiles()
        precondition(app.busy && !app.receiveOpenFiles([inputs[2].path]))
        settle("Reviewed conversion")
        precondition(app.failedPaths == [second] && app.publishedURLs.count == 1)
        precondition(app.phase == .attention && app.reveal.keyEquivalent == "\r" && app.start.keyEquivalent.isEmpty)
        precondition(app.publishedURLs[0].lastPathComponent == "Café.yaml")
        let first = try String(contentsOf: app.publishedURLs[0], encoding: .utf8)
        precondition(first.contains("item0") && app.reportURLs.isEmpty)
        app.retryFailed()
        settle("Review failed file")
        precondition(app.files == [second] && app.canConvert)
        app.convertFiles()
        settle("Retry with fresh review")
        precondition(app.failedPaths.isEmpty && app.publishedURLs.count == 1)
        let fresh = try String(contentsOf: app.publishedURLs[0], encoding: .utf8)
        precondition(fresh.contains("changed"))

        app.loadFiles([inputs[2].path])
        app.cancelConversion()
        settle("Cancel during launch")
        precondition(app.status.stringValue == L("Recognition cancelled. Add files to try again."))
        precondition(!app.canConvert)

        // Real image estimate and conversion must agree and leave no estimate
        // artifacts in the source directory.
        let picture = root.appendingPathComponent("Colour.png")
        try fm.copyItem(at: URL(fileURLWithPath: "examples/Colour.png"), to: picture)
        app.presetFormat = "webp"
        app.loadFiles([picture.path])
        settle("Inspect image")
        let image = app.qualityControls["image"]!
        image.custom.state = .on
        image.slider.doubleValue = 75
        image.changed(image.slider)
        let before = try fm.contentsOfDirectory(atPath: root.path).sorted()
        let estimateKey = image.estimateKey!
        image.requestEstimate()
        precondition(app.busy && !app.receiveOpenFiles([inputs[2].path]))
        settle("Measure image")
        let after = try fm.contentsOfDirectory(atPath: root.path).sorted()
        precondition(before == after && app.canConvert && !app.isEstimatingSize)
        let estimate = image.estimate.stringValue
        app.convertFiles()
        settle("Convert image")
        precondition(app.failedPaths.isEmpty && app.publishedURLs.count == 1)
        let bytes = try Data(contentsOf: app.publishedURLs[0]).count
        precondition(bytes > 0 && estimate == estimateKey.estimateText(["estimated_bytes": bytes, "output_count": 1]))
        precondition(app.reveal.keyEquivalent == "\r" && app.start.keyEquivalent.isEmpty)
        precondition(app.start.title == "Convert Again" && app.queuePresenter.current == nil)
        image.slider.doubleValue = 65; image.changed(image.slider)
        precondition(app.reveal.keyEquivalent.isEmpty && app.start.keyEquivalent == "\r")
        precondition(app.showingPlan && app.canConvert)

        // Export and re-inspect through the actual AppKit → CLI boundary.
        app.presetFormat = "pdf"; app.loadFiles([picture.path]); settle("Inspect PNG for PDF")
        app.convertFiles(); settle("Create PDF")
        precondition(app.failedPaths.isEmpty && app.publishedURLs.count == 1)
        let pdf = app.publishedURLs[0]
        precondition(pdf.pathExtension == "pdf")
        app.loadFiles([pdf.path]); settle("Inspect PDF")
        precondition(app.infos.first?["pages"] as? Int == 1 && app.reviewedFormats["pdf"] == "png")
        app.convertFiles(); settle("Render PDF page")
        precondition(app.failedPaths.isEmpty && app.publishedURLs.count == 1)
        precondition(app.publishedURLs[0] != picture && app.publishedURLs[0].pathExtension == "png")
        let originalBytes = try Data(contentsOf: URL(fileURLWithPath: "examples/Colour.png"))
        let keptBytes = try Data(contentsOf: picture)
        precondition(originalBytes == keptBytes)

        let clip = root.appendingPathComponent("Résumé.mp4")
        let clipData = try Data(contentsOf: URL(fileURLWithPath: "examples/Clip.mp4"))
        try clipData.write(to: clip)
        app.presetFormat = "mov"; app.loadFiles([clip.path]); settle("Inspect video")
        let draft = VideoOptions(codec: .hevc, size: .hd, rate: .film, speed: .veryfast, audio: .mute)
        app.qualityControls["video"]!.videoOptions = draft
        app.updater.beforeRelaunch()
        let resumedApp = ConverterApp(preferences: defaults)
        resumedApp.buildInterface()
        let resume = resumedApp.takeUpdateVideoOptions(restoring: "mov")
        precondition(resume == draft && resumedApp.takeUpdateVideoOptions(restoring: "mov") == nil)
        resumedApp.files = app.files; resumedApp.infos = app.infos
        resumedApp.buildSelectors(reviewing: ["video": "mov"], restoredVideo: resume)
        precondition(resumedApp.qualityControls["video"]?.activeVideoOptions == draft && resumedApp.qualityArguments.contains("mute"))
        app.updater.beforeRelaunch()
        precondition(resumedApp.takeUpdateVideoOptions(restoring: "mp4") == nil)
        precondition(defaults.object(forKey: "updateRestoreVideo") == nil)
        try clipData.write(to: clip, options: .atomic)
        app.convertFiles(); settle("Source changed after review")
        precondition(app.failedPaths.count == 1 && app.publishedURLs.isEmpty)
        app.retryFailed(); settle("Retain settings on Retry Failed")
        precondition(app.qualityControls["video"]!.activeVideoOptions == draft)
        app.convertFiles(); settle("Convert video with reviewed settings")
        precondition(app.failedPaths.isEmpty && app.publishedURLs.count == 1)
        let movie = app.publishedURLs[0]
        app.loadFiles([movie.path]); settle("Recheck muted movie")
        precondition(app.qualityControls["video"]!.activeVideoOptions == VideoOptions())
        precondition(!(app.infos[0]["targets"] as! [String]).contains("mp3"))
        // Projection and attributes can change without touching the geometry.
        let geometry = root.appendingPathComponent("Place.wkt")
        let projection = root.appendingPathComponent("Place.prj")
        let attributes = root.appendingPathComponent("Place.attributes.json")
        try Data("POINT(1 1)\n".utf8).write(to: geometry)
        try Data(#"[{"label":"Park"}]"#.utf8).write(to: attributes)
        app.presetFormat = "geojson"
        app.loadFiles([geometry.path])
        settle("Review geometry")
        let reviewedGeometry = app.files[0]
        app.crs.stringValue = "EPSG:4326"
        app.convertFiles()
        settle("Convert geometry")
        precondition(app.outputBySource[reviewedGeometry] != nil)
        app.clearFiles()
        app.undoClearFiles()
        settle("Undo with unchanged companions")
        precondition(app.crs.stringValue == "EPSG:4326" && app.outputBySource[reviewedGeometry] != nil)
        for operation in ["add", "remove", "replace"] {
            app.crs.stringValue = "EPSG:4326"
            app.clearFiles()
            switch operation {
            case "add": try Data("EPSG:3857".utf8).write(to: projection)
            case "remove": try fm.removeItem(at: projection)
            default: try Data(#"[{"label":"Lake"}]"#.utf8).write(to: attributes, options: .atomic)
            }
            app.undoClearFiles()
            settle("Undo after " + operation)
            precondition(app.phase == .ready && app.crs.stringValue.isEmpty)
            precondition(app.outputBySource[reviewedGeometry] == nil && app.outcomes[reviewedGeometry] == nil)
        }
        print("Native batch and engine round trip passed")
    }
}
