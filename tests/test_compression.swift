import AppKit

@main struct CompressionTests {
    static func main() throws {
        _ = NSApplication.shared
        let domain = "UltraConvert.CompressionQA.\(UUID())"
        let isolated = UserDefaults(suiteName: domain)!
        defer { isolated.removePersistentDomain(forName: domain) }
        var count = 0
        func expect(_ value: @autoclosure () -> Bool, line: UInt = #line) {
            guard value() else {
                FileHandle.standardError.write(Data("Compression check failed at line \(line)\n".utf8))
                exit(1)
            }
            count += 1
        }
        expect(CompressionQuality.bitrate("mp3", quality: 1) == 64)
        expect(CompressionQuality.bitrate("mp3", quality: 100) == 320)
        expect(CompressionQuality.bitrate("opus", quality: 50) == 96)
        expect(CompressionQuality.bitrate("flac", quality: 50) == nil)
        expect(CompressionQuality.bitrate("mp3", quality: 0) == nil)
        expect(CompressionQuality.estimatedAudioBytes(duration: 60, format: "mp3", quality: 100) == 2_400_000)
        for duration in [Double.nan, Double.infinity, -1, 0] { expect(CompressionQuality.estimatedAudioBytes(duration: duration, format: "mp3", quality: 75) == nil) }
        for target in ["gif", "mxf", "png", "flac", "wav", "alac"] { expect(!CompressionQuality.supports(target)) }
        let control = CompressionControl(category: "audio", target: "mp3", infos: [["duration": 60.0]], preferences: isolated)
        expect(control.quality == nil && control.adjustment.isHidden)
        control.custom.state = .on; control.changed(control.custom)
        control.slider.doubleValue = 100; control.changed(control.slider)
        expect(control.quality == 100 && control.estimate.stringValue.contains("Estimated audio size"))
        expect(control.estimate.stringValue.contains("Short clips can vary more."))
        expect(control.slider.accessibilityLabel() == "MP3 quality in Audio")
        expect(control.slider.accessibilityHelp()?.contains("bitrate") == true)
        expect(control.slider.accessibilityValueDescription() == "320 kb/s")
        // The quality label, accessible value and estimate change together.
        // Deliver key events, since a slider can implement moveLeft yet fail
        // to dispatch the corresponding key when it has focus.
        func arrow(_ code: UInt16, _ character: Int) -> NSEvent {
            let text = String(UnicodeScalar(character)!)
            return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function],
                timestamp: 0, windowNumber: 0, context: nil, characters: text,
                charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
        }
        let atMaximum = control.estimate.stringValue
        control.slider.keyDown(with: arrow(123, NSLeftArrowFunctionKey))
        expect(control.valueLabel.stringValue == "256 kb/s")
        expect(control.slider.accessibilityValueDescription() == "256 kb/s")
        expect(control.estimate.stringValue != atMaximum)
        control.slider.keyDown(with: arrow(124, NSRightArrowFunctionKey))
        expect(control.quality == 100 && control.estimate.stringValue == atMaximum)
        let attributed = control.estimate.attributedStringValue
        let first = attributed.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        let last = attributed.attribute(.font, at: attributed.length - 1, effectiveRange: nil) as? NSFont
        expect(first!.pointSize > last!.pointSize)
        control.infos = [[:]]; control.refresh()
        expect(control.estimate.stringValue.contains("known duration") && control.estimate.stringValue.contains("48 kHz"))
        let app = ConverterApp(preferences: isolated)
        app.buildInterface()
        app.crs.stringValue = "EPSG:4326"; app.crs.isHidden = true
        expect(app.sourceCRSArguments.isEmpty)
        app.crs.isHidden = false; expect(app.sourceCRSArguments == ["--source-crs", "EPSG:4326"])
        app.crs.stringValue = " "; expect(app.sourceCRSArguments.isEmpty)
        app.qualityControls["audio"] = control
        expect(app.qualityArguments == ["--quality-audio", "100"])
        control.target = "flac"; control.refresh()
        expect(control.quality == nil && control.custom.isHidden && app.qualityArguments.isEmpty)
        control.target = "mp3"; control.refresh(); control.slider.doubleValue = 36; control.changed(control.slider)
        let chosenQuality = control.quality
        expect(control.slider.numberOfTickMarks == 7 && control.slider.allowsTickMarkValuesOnly)
        app.infos = [["path": "/nonexistent/test.wav", "format": "wav", "category": "audio", "error": NSNull(), "targets": ["mp3"], "duration": 60.0]]
        // Rebuilding immediately must flush a debounced edit before dropping its control.
        app.buildSelectors()
        expect(app.qualityControls["audio"]?.quality == chosenQuality)
        app.fileTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        let menu = app.fileTable.menu!
        app.refreshContextMenu(menu)
        let categories = menu.items.first!.submenu!.items.filter { !$0.isHidden }
        expect(categories.count == 1 && categories.first?.title == "Audio")
        expect(categories.first!.submenu!.items.filter { !$0.isHidden }.map(\.representedObject).compactMap { $0 as? String } == ["mp3"])
        expect(menu.items.first { $0.action == #selector(ConverterApp.copyErrors) }!.isHidden)
        for (category, target) in [("image", "jpeg"), ("video", "webm")] {
            let item = CompressionControl(category: category, target: target, infos: [], preferences: isolated)
            item.custom.state = .on; item.changed(item.custom)
            expect(item.estimate.stringValue.contains("no reliable estimate"))
        }
        let video = CompressionControl(category: "video", target: "mp4", infos: [["duration": 60.0]], preferences: isolated)
        expect(video.slider.accessibilityHelp()?.contains("1 to 100") == true)
        video.target = "mp3"; video.refresh()
        expect(video.slider.accessibilityLabel() == "MP3 quality in Video")
        expect(video.slider.accessibilityHelp()?.contains("bitrate") == true)
        video.custom.state = .on
        video.slider.doubleValue = 100
        video.infos = [["duration": 15.0, "audio_duration": 2.0]]; video.refresh()
        let extracted = video.estimate.stringValue
        expect(extracted.contains("80 KB"))
        video.infos[0]["duration"] = 300.0; video.refresh()
        expect(video.estimate.stringValue == extracted)
        video.infos.append(["duration": 20.0, "audio_duration": NSNull()]); video.refresh()
        expect(video.estimate.stringValue.contains("known duration"))
        video.infos = [["duration": 60.0]]; video.refresh()
        expect(video.estimate.stringValue.contains("known duration"))
        video.target = "mp4"; video.refresh()
        expect(video.slider.accessibilityLabel() == "MP4 quality in Video")
        var estimateRequests = 0
        video.estimateAction = { _ in estimateRequests += 1 }
        video.custom.state = .on; video.refresh()
        expect(!video.sampleButton.isHidden && video.estimate.stringValue.contains("Estimate Size"))
        video.requestEstimate()
        expect(estimateRequests == 1)
        let videoKey = video.estimateKey!
        expect(videoKey.estimateText(["estimated_bytes": 500, "sample_seconds": 1.5])?.contains("Sampled 1.5") == true)
        expect(videoKey.estimateText(["estimated_bytes": 500, "sample_seconds": true]) == nil)
        video.sampleResult = (video.estimateKey!, "Estimated MP4 size")
        video.refresh()
        expect(video.estimate.stringValue == "Estimated MP4 size")
        video.slider.doubleValue = 76; video.refresh()
        expect(video.estimate.stringValue != "Estimated MP4 size")
        video.infos.append(["duration": 60.0]); video.refresh()
        expect(video.sampleButton.isHidden)
        video.infos = [["duration": 60.0, "path": "/changed.mp4"]]; video.refresh()
        expect(video.estimate.stringValue.contains("changed") && video.sampleButton.title == "Estimate Again…")
        for duration in [Double.nan, Double.infinity, 0, -1] {
            video.infos = [["duration": duration]]; video.refresh(); video.requestEstimate()
            expect(video.sampleButton.isHidden && !video.canSample && estimateRequests == 1)
        }
        expect(FormatCatalog.sameFormat("jpeg", "jpg") && FormatCatalog.sameFormat("mpeg", "mpg"))
        expect(!FormatCatalog.sameFormat("m4a", "alac"))
        let comparisonInfos: [[String: Any]] = [["size_bytes": 1_000_000]]
        expect(CompressionQuality.sourceComparison(bytes: 500_000, infos: comparisonInfos).contains("50% smaller"))
        expect(CompressionQuality.sourceComparison(bytes: 2_000_000, infos: comparisonInfos).contains("100% larger"))
        expect(CompressionQuality.sourceComparison(bytes: 1_000_001, infos: comparisonInfos).contains("same size"))
        expect(CompressionQuality.sourceComparison(bytes: .nan, infos: comparisonInfos).isEmpty)
        expect(CompressionQuality.sourceComparison(bytes: 5, infos: [[:]]).isEmpty)
        expect(!CompressionQuality.sourceComparison(bytes: 5, infos: comparisonInfos).contains("100% smaller"))
        let photo: [String: Any] = ["path": "/tmp/100% été.tiff", "format": "tiff", "size_bytes": 1000,
            "fingerprint": [Int64(1), 2, 1000, 1_791_296_268_028_034_173]]
        let image = CompressionControl(category: "image", target: "webp", infos: [photo], preferences: isolated)
        var imageRequests = 0
        image.estimateAction = { _ in imageRequests += 1 }
        image.custom.state = .on; image.slider.doubleValue = 80; image.refresh()
        expect(!image.sampleButton.isHidden && image.estimate.stringValue.contains("temporary copy"))
        expect(image.sampleButton.accessibilityLabel()?.contains("WEBP") == true)
        image.requestEstimate()
        let key = image.estimateKey!
        expect(key.arguments == ["--estimate-image-size", "--progress", "--to", "webp", "--quality", "80",
                                 "--source-fingerprint=1:2:1000:1791296268028034173", "--", "/tmp/100% été.tiff"])
        let multi = key.estimateText(["estimated_bytes": 500, "output_count": 2])!
        expect(multi.contains("50% smaller") && multi.contains("2 images"))
        expect(key.estimateText(["estimated_bytes": 500, "output_count": 1])?.contains("No file saved") == true)
        for invalid in [0, -1, true, "5", NSNull(), Double.infinity] as [Any] {
            expect(key.estimateText(["estimated_bytes": invalid, "output_count": 1]) == nil)
            expect(key.estimateText(["estimated_bytes": 500, "output_count": invalid]) == nil)
        }
        image.sampleResult = (key, multi); image.refresh()
        expect(image.estimate.stringValue == multi && imageRequests == 1)
        image.infos[0]["fingerprint"] = [1, 2, 1000, 3]; image.refresh()
        expect(image.estimate.stringValue.contains("changed"))
        image.infos.append(["format": "webp"]); image.refresh(); image.requestEstimate()
        expect(image.sampleButton.isHidden && imageRequests == 1 && image.estimate.stringValue.contains("one image"))
        image.skipsMatchingFiles = true; image.refresh(); image.requestEstimate()
        expect(!image.sampleButton.isHidden && imageRequests == 2)
        image.setEnabled(false); image.requestEstimate()
        expect(imageRequests == 2)
        image.setEnabled(true); image.target = "png"; image.refresh(); image.requestEstimate()
        expect(image.sampleButton.isHidden && imageRequests == 2)
        let mixedAudio = CompressionControl(category: "audio", target: "mp3", infos: [
            ["format": "mp3", "duration": 600.0, "size_bytes": 10_000_000],
            ["format": "wav", "duration": 60.0, "size_bytes": 5_000_000]
        ], preferences: isolated)
        mixedAudio.custom.state = .on; mixedAudio.slider.doubleValue = 100
        app.qualityControls["audio"] = mixedAudio
        app.skipSame.state = .on; app.skipOptionChanged()
        expect(mixedAudio.conversionInfos.count == 1 && !mixedAudio.skipNotice.isHidden)
        expect(mixedAudio.estimate.stringValue.contains("2.4 MB") && !mixedAudio.estimate.stringValue.contains("2 files"))
        mixedAudio.infos.removeLast(); mixedAudio.refresh()
        expect(!mixedAudio.slider.isEnabled && !mixedAudio.custom.isEnabled)
        expect(mixedAudio.estimate.stringValue.contains("No output") && mixedAudio.sampleButton.isHidden)
        app.skipSame.state = .off; app.skipOptionChanged()
        expect(mixedAudio.custom.isEnabled && mixedAudio.slider.isEnabled)
        expect(mixedAudio.skipNotice.isHidden && mixedAudio.conversionInfos.count == 1)
        // Slider refreshes reuse batch totals. Mutating metadata, filtering a
        // different output format or replacing inputs must discard both totals.
        let source: [String: Any] = ["format": "mp3", "duration": 60.0, "size_bytes": 1_000_000]
        let cached = CompressionControl(category: "audio", target: "mp3", infos: [source], preferences: isolated)
        cached.custom.state = .on; cached.slider.doubleValue = 100; cached.refresh()
        let baseline = cached.estimate.stringValue
        expect(baseline.contains("2.4 MB") && baseline.contains("140% larger"))
        cached.infos[0]["duration"] = true; cached.refresh()
        expect(cached.estimate.stringValue.contains("known duration"))
        cached.infos = [source]; cached.refresh()
        expect(cached.estimate.stringValue == baseline)
        cached.infos[0]["size_bytes"] = 4_800_000; cached.refresh()
        expect(cached.estimate.stringValue.contains("50% smaller"))
        cached.infos = Array(repeating: source, count: 1_000)
        cached.skipsMatchingFiles = true; cached.refresh()
        expect(cached.estimate.stringValue.contains("No output"))
        cached.target = "m4a"; cached.refresh()
        expect(cached.estimate.stringValue.contains("1000 files"))
        cached.target = "mp3"; cached.infos[20]["format"] = "wav"; cached.refresh()
        expect(cached.estimate.stringValue == baseline)
        cached.skipsMatchingFiles = false; cached.refresh()
        expect(cached.estimate.stringValue.contains("1000 files"))
        app.isEstimatingSize = true; app.setBusy(true)
        app.handleEvents(Data("{\"event\":\"estimating\",\"sample\":2,\"total\":3}\n".utf8))
        expect(app.status.stringValue.contains("scene 2 of 3"))
        app.cancel.isEnabled = false; app.status.stringValue = "Cancelling…"
        app.handleEvents(Data("{\"event\":\"estimating\",\"sample\":3,\"total\":3}\n".utf8))
        expect(app.status.stringValue == "Cancelling…")
        app.isEstimatingSize = false; app.setBusy(false)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 280), styleMask: [.titled], backing: .buffered, defer: false)
        let content = NSView(); window.contentView = content; pin(control, in: content, inset: 16)
        window.contentView!.layoutSubtreeIfNeeded()
        expect(control.slider.frame.width > 100)
        expect(control.slider.accessibilityLabel()?.contains("quality") == true)
        control.setEnabled(false); expect(!control.slider.isEnabled && !control.custom.isEnabled)

        let preview = ConverterApp(preferences: isolated)
        preview.buildInterface()
        preview.files = ["/nonexistent/preview.mkv"]
        preview.infos = [["path": "/nonexistent/preview.mkv", "format": "mkv", "category": "video", "error": NSNull(), "targets": ["mp4"], "duration": 60.0]]
        preview.buildSelectors()
        let previewQuality = preview.qualityControls["video"]!
        previewQuality.custom.state = .on; previewQuality.refresh()
        previewQuality.sampleResult = (previewQuality.estimateKey!, "Estimated MP4 size ≈ 12 MB\nSource: 10 MB · about 20% larger.\nBased on 12 seconds of sample encoding. Actual size may vary by scene.")
        previewQuality.refresh()
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            preview.window.appearance = NSAppearance(named: appearance)
            for size in [NSSize(width: 760, height: 570), NSSize(width: 880, height: 750)] {
                preview.window.setContentSize(size)
                previewQuality.revealEstimate()
                let document = preview.formatsScroll.documentView!
                let visible = preview.formatsScroll.documentVisibleRect
                for view in [previewQuality.videoButton, previewQuality.sampleButton, previewQuality.estimate] as [NSView] {
                    // AppKit buttons include invisible bezel outsets beyond
                    // their alignment rect; measure the visible control.
                    let rect = view.convert(view.alignmentRect(forFrame: view.bounds), to: document)
                    expect(rect.minY >= visible.minY - 1 && rect.maxY <= visible.maxY + 1)
                    expect(rect.minX >= 0 && rect.maxX <= visible.width + 1)
                }
                let position = visible.minY
                previewQuality.revealEstimate()
                expect(abs(preview.formatsScroll.documentVisibleRect.minY - position) < 0.5)
                expect(previewQuality.sampleButton.bounds.width >= previewQuality.sampleButton.intrinsicContentSize.width)
            }
        }

        // The same queue-only draft drives the preview and final encode.
        // Video settings also work independently of custom quality.
        let defaults = VideoOptions()
        let alternate = VideoOptions(codec: .hevc, size: .hd, rate: .standard, speed: .slow, audio: .mute)
        let flags = ["--video-codec", "hevc", "--video-size", "720", "--video-speed", "slow",
                     "--video-fps", "30", "--video-audio", "mute"]
        for target in ["mp4", "mov", "m4v", "mkv"] {
            expect(defaults.arguments(for: target).isEmpty && alternate.arguments(for: target) == flags)
            video.target = target; video.refresh()
            expect(!video.videoButton.isHidden && video.videoButton.isEnabled)
        }
        for target in ["webm", "mp3", "mxf", "gif", "jpeg"] {
            expect(alternate.arguments(for: target).isEmpty)
            video.videoOptions = alternate; video.target = target; video.refresh()
            expect(video.videoButton.isHidden && video.videoSummary.isHidden && video.videoOptions == defaults)
        }
        expect(control.videoButton.isHidden && image.videoButton.isHidden)
        expect(previewQuality.videoButton.accessibilityLabel() == "Video options for MP4")
        expect(previewQuality.videoSummary.isHidden)
        let previousKey = previewQuality.estimateKey!
        let previousMeasurement = previewQuality.sampleResult
        let previousEstimate = previewQuality.estimate.stringValue
        preview.window.setFrameOrigin(NSPoint(x: -12_000, y: -12_000))
        preview.window.orderFront(nil)
        func waitUntil(_ condition: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(3)
            while !condition(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
            return condition()
        }
        func openVideoSheet() -> VideoOptionsSheet {
            previewQuality.editVideoOptions()
            let sheet = previewQuality.videoSheet!
            previewQuality.editVideoOptions()
            expect(previewQuality.videoSheet === sheet)
            expect(waitUntil { sheet.window?.sheetParent === preview.window })
            return sheet
        }
        func press(_ button: NSButton) {
            expect(button.sendAction(button.action!, to: button.target))
            expect(waitUntil { previewQuality.videoSheet == nil && preview.window.attachedSheet == nil })
        }
        preview.startUpdater()
        let options = openVideoSheet()
        expect(preview.editingVideo && !preview.canConvert)
        expect(preview.updater.blockedReason()?.contains("Video Options") == true)
        expect(!preview.receiveOpenFiles(["/nonexistent/incoming.mkv"]))
        preview.appendFiles(["/nonexistent/incoming.mkv"])
        expect(preview.files == ["/nonexistent/preview.mkv"] && !preview.busy)
        expect(options.draft == defaults && !options.reset.isEnabled)
        expect(options.cancel.keyEquivalent == "\u{1b}" && options.window?.defaultButtonCell === options.apply.cell)
        for popup in [options.codec, options.size, options.rate, options.speed, options.audio] {
            expect(popup.accessibilityLabel()?.isEmpty == false && popup.accessibilityHelp()?.isEmpty == false)
        }
        options.codec.selectItem(at: 1); options.size.selectItem(at: 2)
        options.rate.selectItem(at: 3); options.speed.selectItem(at: 3)
        options.audio.selectItem(at: 1)
        expect(options.audio.sendAction(options.audio.action!, to: options.audio.target))
        expect(options.reset.isEnabled && options.audio.accessibilityHelp()?.contains("no sound") == true)
        expect(options.draft == alternate && previewQuality.videoOptions == defaults)
        press(options.apply)
        expect(!preview.editingVideo && preview.canConvert)
        expect(previewQuality.videoOptions == alternate && previewQuality.estimateKey != previousKey)
        expect(!previewQuality.videoSummary.isHidden && previewQuality.videoSummary.stringValue.hasPrefix("No audio"))
        expect(previewQuality.estimate.stringValue.contains("changed") && !previewQuality.estimate.stringValue.contains("12 MB"))
        expect(previewQuality.estimateKey?.arguments == ["--estimate-video-size", "--progress", "--to", "mp4",
                "--quality", String(previousKey.quality!)] + flags + ["--", "/nonexistent/preview.mkv"])
        expect(preview.qualityArguments == ["--quality-video", String(previousKey.quality!)] + flags)
        let reviewed = QueueRecovery(preview)
        previewQuality.videoOptions = defaults
        preview.restoreQueueDetails(reviewed)
        expect(previewQuality.videoOptions == alternate && previewQuality.estimateKey?.videoOptions == alternate)
        previewQuality.custom.state = .off; previewQuality.refresh()
        expect(preview.qualityArguments == flags && !previewQuality.sampleButton.isHidden)
        expect(previewQuality.estimateKey?.arguments == ["--estimate-video-size", "--progress", "--to", "mp4"] + flags + ["--", "/nonexistent/preview.mkv"])
        expect(previewQuality.estimate.stringValue.contains("changed"))
        previewQuality.sampleResult = (previewQuality.estimateKey!, "Default MP4 size")
        previewQuality.refresh()
        expect(!previewQuality.estimate.isHidden && previewQuality.estimate.stringValue == "Default MP4 size")
        previewQuality.sampleResult = previousMeasurement
        expect(!previewQuality.videoButton.isHidden && !previewQuality.videoSummary.isHidden)
        let fresh = CompressionControl(category: "video", target: "mp4", infos: preview.infos, preferences: isolated)
        expect(fresh.videoOptions == defaults && fresh.videoSummary.isHidden)
        let cancelled = openVideoSheet()
        expect(cancelled.draft == alternate)
        expect(cancelled.reset.sendAction(cancelled.reset.action!, to: cancelled.reset.target))
        expect(cancelled.draft == defaults && !cancelled.reset.isEnabled)
        press(cancelled.cancel)
        expect(previewQuality.videoOptions == alternate && preview.qualityArguments == flags)
        previewQuality.custom.state = .on; previewQuality.refresh()
        let reset = openVideoSheet()
        expect(reset.reset.sendAction(reset.reset.action!, to: reset.reset.target))
        press(reset.apply)
        expect(previewQuality.videoSummary.isHidden && previewQuality.estimateKey == previousKey)
        expect(previewQuality.estimate.stringValue == previousEstimate)
        previewQuality.videoOptions = alternate
        previewQuality.target = "mkv"; previewQuality.skipsMatchingFiles = true; previewQuality.refresh()
        previewQuality.editVideoOptions()
        expect(!previewQuality.videoButton.isEnabled && previewQuality.videoSheet == nil)
        expect(!preview.qualityArguments.contains("--video-audio"))
        previewQuality.skipsMatchingFiles = false; previewQuality.refresh()
        expect(previewQuality.videoButton.isEnabled && preview.qualityArguments.contains("--video-audio"))
        previewQuality.setEnabled(false)
        expect(!previewQuality.videoButton.isEnabled)

        // Reviewing the same queue preserves the options. A fresh open does
        // not. Verify a long summary, completed footer and compact viewport.
        previewQuality.target = "mp4"
        preview.buildSelectors(reviewing: preview.formatRequests)
        let retained = preview.qualityControls["video"]!
        expect(retained.videoOptions == alternate && !retained.videoSummary.isHidden)
        retained.videoOptions = VideoOptions(codec: .hevc, size: .uhd, rate: .high, speed: .veryfast, audio: .mute)
        retained.sampleResult = (retained.estimateKey!, "Estimated MP4 size ≈ 500 KB\nSource: 2 MB · about 74% smaller.\nSampled 1 s. Actual size may vary.")
        retained.refresh()
        preview.window.setContentSize(NSSize(width: 760, height: 570))
        preview.summary.stringValue = "Originals retained. No conversion report saved."
        preview.reveal.isHidden = false
        preview.refreshPresentation()
        preview.ensureEstimateVisible()
        let viewport = preview.formatsScroll.documentVisibleRect.insetBy(dx: -1, dy: -1)
        for view in [preview.selectors["video"]!, retained.videoSummary, retained.estimate] as [NSView] {
            let rect = view.convert(view.alignmentRect(forFrame: view.bounds), to: preview.formatsScroll.documentView)
            expect(viewport.contains(rect))
        }
        expect(retained.formatAdvice?.isHidden == true && retained.videoButton.accessibilityHelp()?.contains("MP4") == true)
        preview.buildSelectors()
        expect(preview.qualityControls["video"]?.videoOptions == defaults && preview.formatExplanations["video"]?.isHidden == false)
        preview.window.orderOut(nil)

        // A real event loop is essential here: static layout tests skip the
        // production animation path and cannot catch a late animated scroll
        // restoring an obsolete destination after rapid quality toggles.
        let motionDomain = domain + ".Motion"
        let motionPreferences = UserDefaults(suiteName: motionDomain)!
        defer { motionPreferences.removePersistentDomain(forName: motionDomain) }
        let motionApp = ConverterApp(preferences: motionPreferences)
        motionApp.buildInterface()
        motionApp.window.setContentSize(NSSize(width: 760, height: 570))
        motionApp.infos = [
            ["path": "/nonexistent/motion.png", "format": "png", "category": "image", "error": NSNull(), "targets": ["jpeg"]],
            ["path": "/nonexistent/motion.mp4", "format": "mp4", "category": "video", "error": NSNull(), "targets": ["mp4"]],
            ["path": "/nonexistent/motion.wav", "format": "wav", "category": "audio", "error": NSNull(), "targets": ["mp3", "flac"], "duration": 60.0]
        ]
        motionApp.draftTargets["audio"] = "mp3"
        motionApp.buildSelectors()
        motionApp.window.contentView!.layoutSubtreeIfNeeded()
        // Keep this disposable test window away from the owner's desktop.
        motionApp.window.setFrameOrigin(NSPoint(x: -12_000, y: -12_000))
        motionApp.window.orderFront(nil)
        defer { motionApp.window.orderOut(nil) }
        let scroll = motionApp.formatsScroll, document = scroll.documentView!
        let changes: [(String, NSControl.StateValue)] = [
            ("audio", .on), ("audio", .off), ("audio", .on),
            ("video", .on), ("video", .off), ("image", .on),
            ("image", .off), ("audio", .off), ("audio", .on)
        ]
        func validScrollBounds() -> Bool {
            let bounds = scroll.contentView.bounds
            let maximum = max(0, document.bounds.height - bounds.height)
            return bounds.minY.isFinite && bounds.height > 0 && bounds.minY >= -0.5 && bounds.minY <= maximum + 0.5
        }
        func geometry() -> [NSRect] {
            [document.bounds, scroll.contentView.bounds, motionApp.bodyScroll!.contentView.bounds] +
            ["image", "video", "audio"].flatMap { key -> [NSRect] in
                let item = motionApp.qualityControls[key]!
                return [item.convert(item.bounds, to: document), item.adjustment.frame, item.estimate.frame]
            }
        }
        func sameGeometry(_ left: [NSRect], _ right: [NSRect]) -> Bool {
            left.count == right.count && zip(left, right).allSatisfy { a, b in
                abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5 &&
                abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5
            }
        }
        func noGeometryAnimations() -> Bool {
            var views: [NSView] = [scroll.contentView, document]
            for item in motionApp.qualityControls.values {
                views += [item, item.adjustment, item.estimate]
                var parent = item.superview
                while let view = parent, view !== scroll { views.append(view); parent = view.superview }
            }
            return views.allSatisfy { view in
                !(view.layer?.animationKeys() ?? []).contains { key in
                    let key = key.lowercased()
                    return key.contains("bounds") || key.contains("position") || key.contains("frame")
                }
            }
        }
        func stopEventLoop() {
            NSApp.stop(nil)
            if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(event, atStart: false) }
        }
        func toggle(_ index: Int) {
            let (key, state) = changes[index], item = motionApp.qualityControls[key]!
            item.custom.state = state; item.changed(item.custom)
            expect(item.adjustment.isHidden == (state == .off) && item.estimate.isHidden == (state == .off))
            expect(validScrollBounds())
            let settled = geometry()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
                // Only a subtle content opacity transition is permitted. The
                // panel must already have its final geometry and scroll offset.
                expect(sameGeometry(settled, geometry()))
                expect(validScrollBounds() && noGeometryAnimations())
                if index + 1 < changes.count { toggle(index + 1); return }
                let audio = motionApp.qualityControls["audio"]!
                let visible = scroll.documentVisibleRect
                let checkbox = audio.custom.convert(audio.custom.bounds, to: document)
                let estimate = audio.estimate.convert(audio.estimate.bounds, to: document)
                expect(checkbox.minY >= visible.minY - 1 && estimate.maxY <= visible.maxY + 1)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    expect(sameGeometry(settled, geometry()) && validScrollBounds())
                    expect(noGeometryAnimations() && audio.adjustment.alphaValue == 1 && audio.estimate.alphaValue == 1)
                    // Exercise explicit Reduce Motion endpoints without changing
                    // the owner's system accessibility preference.
                    InterfaceMotion.reveal(audio.adjustment, reduceMotion: false)
                    InterfaceMotion.reveal(audio.estimate, reduceMotion: false)
                    InterfaceMotion.transition(scroll, reduceMotion: false)
                    expect(scroll.layer?.animation(forKey: InterfaceMotion.transitionKey) is CATransition)
                    InterfaceMotion.transition(scroll, reduceMotion: false)
                    expect(scroll.layer?.animation(forKey: InterfaceMotion.transitionKey) == nil)
                    InterfaceMotion.transition(scroll, reduceMotion: false)
                    InterfaceMotion.transition(scroll, reduceMotion: true)
                    expect(scroll.layer?.animation(forKey: InterfaceMotion.transitionKey) == nil)
                    let fade = audio.adjustment.layer?.animation(forKey: InterfaceMotion.revealKey)
                    expect(fade != nil)
                    InterfaceMotion.reveal(audio.adjustment, reduceMotion: false)
                    expect(audio.adjustment.layer?.animation(forKey: InterfaceMotion.revealKey) === fade)
                    InterfaceMotion.reveal(audio.adjustment, reduceMotion: true)
                    expect(audio.adjustment.layer?.animation(forKey: InterfaceMotion.revealKey) == nil)
                    InterfaceMotion.reveal(audio.estimate, reduceMotion: true)
                    InterfaceMotion.scroll(scroll, to: .zero, reduceMotion: false)
                    InterfaceMotion.scroll(scroll, to: settled[1].origin, reduceMotion: true)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
                        expect((audio.adjustment.layer?.presentation()?.opacity ?? 1) >= 0.999)
                        expect((audio.estimate.layer?.presentation()?.opacity ?? 1) >= 0.999)
                        expect(sameGeometry(settled, geometry()) && noGeometryAnimations())
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        expect(sameGeometry(settled, geometry()) && validScrollBounds() && noGeometryAnimations())
                        // A format that has no lossy-quality control can be
                        // selected while the preceding reveal is still active.
                        InterfaceMotion.reveal(audio.adjustment, reduceMotion: false)
                        InterfaceMotion.reveal(audio.estimate, reduceMotion: false)
                        let format = motionApp.selectors["audio"]!
                        format.selectItem(withTitle: "FLAC"); motionApp.formatChanged(format)
                        motionApp.window.contentView!.layoutSubtreeIfNeeded()
                        expect(audio.quality == nil && audio.custom.isHidden && audio.adjustment.isHidden && audio.estimate.isHidden)
                        expect(validScrollBounds() && motionApp.qualityArguments.isEmpty)
                        let unsupported = geometry()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
                            expect(sameGeometry(unsupported, geometry()) && noGeometryAnimations())
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            expect(sameGeometry(unsupported, geometry()) && validScrollBounds() && noGeometryAnimations())
                            expect(audio.custom.isHidden && audio.adjustment.isHidden && audio.estimate.isHidden)
                            stopEventLoop()
                        }
                    }
                }
            }
        }
        DispatchQueue.main.async {
            expect(NSApp.isRunning && motionApp.window.isVisible)
            expect(motionApp.qualityControls.count == 3 && document.bounds.height > scroll.contentView.bounds.height)
            let bottom = max(0, document.bounds.height - scroll.contentView.bounds.height)
            InterfaceMotion.snapScroll(scroll, to: NSPoint(x: 0, y: bottom))
            InterfaceMotion.scroll(scroll, to: .zero, reduceMotion: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { toggle(0) }
        }
        NSApp.run()
        print("Passed \(count) native compression, live animation, truthful estimate, persistence and accessibility checks")
    }
}
