import AppKit

/// Compiled into a separate test bundle with the production language tables.
/// Exercise real Foundation lookup and AppKit layout without writing user defaults.
@main struct LocalizationTests {
    static func main() throws {
        _ = NSApplication.shared
        let french = CommandLine.arguments[1] == "fr"
        let expected = french ? "fr" : "en"
        precondition(Bundle.main.preferredLocalizations.first == expected)
        let suite = "UltraConvert.LocaleTests.\(UUID())"
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let app = ConverterApp(preferences: prefs)
        app.buildInterface()
        app.refreshDestination()
        precondition(app.start.title == (french ? "Convertir" : "Convert"))
        precondition(app.guideURL.lastPathComponent == (french ? "FR.md" : "USAGE.md"))
        precondition(app.location.title == (french ? "À côté des originaux" : "Beside source files"))
        precondition(app.destination.accessibilityLabel() == app.destination.title)
        precondition(SettingsPane.general.title == (french ? "Général" : "General"))
        precondition(SettingsPane.general.identifier.rawValue == "general")
        precondition(MatchField.format.title == (french ? "Format détecté" : "Detected format is"))
        precondition(L("Missing key") == "Missing key")
        let finder = Bundle.main.localizedString(forKey: "Convert to MP3 with UltraConvert", value: nil, table: "ServicesMenu")
        precondition(finder == (french ? "Convertir en MP3 avec UltraConvert" : "Convert to MP3 with UltraConvert"))
        let guide = GettingStarted(route: { _ in })
        precondition(guide.topics.label(forSegment: 0) == (french ? "Conversion" : "Convert Files"))
        guide.window!.setContentSize(guide.window!.contentMinSize)
        for topic in 0..<guide.topics.segmentCount {
            guide.openTopic(topic)
            guide.window!.contentView!.layoutSubtreeIfNeeded()
            precondition(guide.body.bounds.height <= guide.scroll.contentView.bounds.height + 1, "Guide topic \(topic) needs \(guide.body.bounds.height) pt but only \(guide.scroll.contentView.bounds.height) pt are visible")
            for button in guide.actions.arrangedSubviews.compactMap({ $0 as? NSButton }) {
                precondition(button.alignmentRect(forFrame: button.frame).width + 1 >= button.intrinsicContentSize.width, button.title)
            }
        }
        let picker = FormatPicker(count: 1, paths: ["Été.MKV"]) { _ in fatalError("Review started without confirmation") }
        precondition(picker.format.title == "MP4")
        for (index, group) in FormatCatalog.groups.enumerated() {
            picker.category.selectItem(at: index)
            picker.refreshFormats()
            for (position, value) in group.formats.enumerated() {
                picker.format.selectItem(at: position)
                picker.format.invoke()
                let content = picker.window!.contentView!
                content.layoutSubtreeIfNeeded()
                precondition(picker.advice.stringValue == FormatCatalog.advice(value))
                precondition(picker.format.accessibilityHelp() == picker.advice.stringValue)
                let needed = picker.advice.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: picker.advice.bounds.width, height: 500)).height
                precondition(picker.advice.bounds.height + 1 >= needed, "Clipped picker advice: \(value)")
                precondition(content.bounds.contains(picker.review.convert(picker.review.bounds, to: content)))
            }
        }
        let setup = SetupSummary.render(version: "1", environment: "Mac", checks: [
            ["name": "FFmpeg", "ok": false, "status": "missing"],
            ["name": "Convert Here with UltraConvert", "ok": false, "status": "workflow_missing"],
            ["name": "Tool", "ok": true, "detail": "%@ été"]])
        precondition(setup.contains("Convert Here with UltraConvert") && setup.contains("%@ été"))
        precondition(setup.contains(french ? "Installer ou réparer" : "Install or Repair"))
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try checkResults(in: tmp, french: french)
        let cancelledReport = tmp.appendingPathComponent("annulé.json")
        for cancelled in [true, false] {
            try JSONSerialization.data(withJSONObject: ["cancelled": cancelled, "results": []] as [String: Any]).write(to: cancelledReport)
            let report = ConversionReportDocument.load([cancelledReport])
            precondition(report.reportsRead == 1 && report.problems == 0)
            precondition(report.text.contains(french ? "lot a été annulé" : "batch was cancelled") == cancelled)
        }
        var rule = WatchRule()
        rule.name = "Été 100% %@"
        rule.conditions = [.init(field: .category, value: "image")]
        let data = try JSONEncoder().encode(rule)
        let decoded = try JSONDecoder().decode(WatchRule.self, from: data)
        precondition(decoded.name == rule.name && decoded.conditions == rule.conditions)
        precondition(decoded.steps.first?.kind.rawValue == "convert" && decoded.originalPolicy.rawValue == "keep")
        let files = ["/tmp/01-%@-été.wav", "/tmp/02-文件.wav"]
        app.files = files
        app.infos = files.map { ["path": $0, "category": "audio", "format": "wav",
            "duration": 60.0, "size_bytes": 1000000, "targets": ["mp3", "wav"], "error": NSNull()] }
        app.buildSelectors()
        precondition(app.start.title == (french ? "Convertir 2 fichiers" : "Convert 2 Files"))
        precondition(app.selectors["audio"]?.selectedItem?.representedObject as? String == "mp3")
        for size in [NSSize(width: 760, height: 570), NSSize(width: 880, height: 750)] {
            app.window.setContentSize(size)
            for custom in [false, true] {
                app.here = !custom
                app.outputURL = URL(fileURLWithPath: "/Volumes/Studio/Exports")
                app.refreshDestination()
                app.window.contentView!.layoutSubtreeIfNeeded()
                let scroll = app.bodyScroll!
                precondition(scroll.documentView!.bounds.height <= scroll.documentVisibleRect.height + 1, "Collapsed options need extra scrolling")
                if custom {
                    for field in [app.destinationParent, app.destinationSummary] {
                        precondition(field.frame.width + 1 >= field.intrinsicContentSize.width, "Truncated footer: \(field.stringValue)")
                    }
                }
                precondition(app.saveDefault.isHidden == !custom)
                precondition(app.location.indexOfSelectedItem == (custom ? 2 : 0))
                for button in [app.start, app.location, app.destination, app.saveDefault, app.helpButton, app.reviewDestination, app.clearFilesButton] where !button.isHidden {
                    precondition(button.alignmentRect(forFrame: button.frame).width + 1 >= button.intrinsicContentSize.width, "Truncated \(button.title)")
                }
            }
        }
        let photo: [String: Any] = ["path": "/été/100% 📷.png", "category": "image", "format": "png",
                                     "targets": ["webp", "png"], "size_bytes": 1_000_000, "error": NSNull()]
        app.infos.append(photo)
        app.presetFormat = "mp3"; app.buildSelectors()
        precondition(app.pendingFormats == ["image": "mp3"] && !app.canConvert)
        precondition(app.formatReviewHint.itemTitles.contains(french ? "Images → Choisir…" : "Images → Choose…"))
        precondition(app.status.stringValue.contains("Images"))
        let choice = app.selectors["image"]!
        choice.selectItem(withTitle: "WEBP"); app.formatChanged(choice)
        let quality = app.qualityControls["image"]!
        quality.custom.state = .on; quality.refresh()
        let message = quality.estimateKey!.estimateText(["estimated_bytes": 200_000, "output_count": 2])!
        precondition(message.contains("2 images") && message.contains(french ? "Aucun fichier" : "No files"))
        precondition(quality.sampleButton.title == (french ? "Estimer la taille…" : "Estimate Size…"))
        precondition(ResultMessages.localized("Image size estimate timed out.").contains(french ? "trop de temps" : "too long"))
        quality.sampleResult = (quality.estimateKey!, message); quality.refresh()
        for size in [NSSize(width: 760, height: 570), NSSize(width: 880, height: 750)] {
            app.window.setContentSize(size); quality.revealEstimate()
            let canvas = app.formatsScroll.documentView!
            let estimate = quality.estimate.convert(quality.estimate.bounds, to: canvas)
            let viewport = app.formatsScroll.documentVisibleRect.insetBy(dx: -2, dy: -2)
            precondition(viewport.contains(estimate), "Estimate must fit in the visible scroll area")
            precondition(quality.sampleButton.frame.width + 1 >= quality.sampleButton.intrinsicContentSize.width)
            precondition(quality.estimate.stringValue == message)
        }
        let event = #"{"event":"file","completed":1,"total":2,"result":{"name":"01-%@-été.wav"}}"#
        app.handleEvents(Data((event + "\n").utf8))
        precondition(app.status.stringValue == (french ? "Fichiers traités : 1 sur 2 · 01-%@-été.wav" : "1 of 2 processed · 01-%@-été.wav"))
        print("Language \(expected) passed bundle, Finder menu, layout, format, saved rule and progress tests.")
    }

    private static func checkResults(in folder: URL, french: Bool) throws {
        let url = folder.appendingPathComponent("résultats.json")
        let media = "Media export uses the first video/audio stream; subtitles, attachments and extra tracks are not retained. Lossy formats re-encode."
        let quality = "Custom quality 75/100 uses a 192 kbps target audio bitrate at 48 kHz using the output format's channel layout. Actual size varies with content and container overhead. Higher quality cannot restore source detail."
        let diagnostic = "ffmpeg: %@ été 100%\nConversion cancelled"
        let results: [[String: Any]] = [
            ["path": "/été/100%.wav", "success": true, "notes": [media, quality, "MP3 uses a stereo mix of the 6-channel source."]],
            ["path": "/été/1.png", "success": true, "notes": ["Destination flattens transparency onto white."]],
            ["path": "/été/2.png", "success": true, "skipped": true, "notes": ["Already in the selected format; source retained without re-encoding."]],
            ["path": "/été/3.docx", "success": false, "error": "Missing or invalid DOCX file header"],
            ["path": "/été/4.mov", "success": false, "error": diagnostic]
        ]
        for date in ["2026-02-12T11:45:03.123456+01:00", "2026-02-12T10:45:03Z", "unknown date"] {
            let bytes = try JSONSerialization.data(withJSONObject: ["date": date, "results": results] as [String: Any])
            try bytes.write(to: url)
            let report = ConversionReportDocument.load([url])
            if date == "unknown date" {
                let panel = ConversionReportWindow(reports: [], document: report)
                panel.window!.setContentSize(NSSize(width: 600, height: 400))
                panel.nextIssue.invoke()
                panel.window!.contentView!.layoutSubtreeIfNeeded()
                precondition(panel.nextIssue.title == (french ? "Problème suivant" : "Next Issue"))
                precondition(panel.summary.stringValue.contains(french ? "Problème 1 sur 2" : "Issue 1 of 2"))
                for button in [panel.find, panel.nextIssue, panel.reveal, panel.copy, panel.done] {
                    precondition(button.alignmentRect(forFrame: button.frame).width + 1 >= button.intrinsicContentSize.width, "Truncated report button: " + button.title)
                }
                panel.close()
            }
            let unchanged = try Data(contentsOf: url)
            precondition(unchanged == bytes && report.converted == 2 && report.skipped == 1 && report.failed == 2)
            let text = report.text
            precondition(text.contains(date == "unknown date" ? date : (french ? "février" : "February")), text)
            precondition(text.contains(french ? "sous-titres" : "Subtitles") && !text.contains(media))
            precondition(text.contains(french ? "stéréo" : "stereo") && text.contains("MP3") && text.contains("6"))
            precondition(text.contains("75/100") && text.contains("192") && !text.contains(quality))
            precondition(text.contains(french ? "fond blanc" : "white background"))
            precondition(text.contains(french ? "sans réencodage" : "without re-encoding"))
            precondition(text.contains(french ? "en-tête du fichier DOCX" : "DOCX file header is missing"))
            precondition(text.contains(diagnostic) && text.contains("/été/100%.wav"))
        }
        let estimate = ResultMessages.localized("The video duration could not be read.")
        precondition(estimate == (french ? "Impossible de déterminer la durée de la vidéo." : "The video duration could not be read."))
        let changed = ResultMessages.localized("Source changed during conversion. Select the file again.")
        precondition(changed.contains(french ? "Sélectionnez-le à nouveau" : "Select it again"))
        let wrapper = "Cannot preserve configuration data in TOML: "
        let known = ["Text document exceeds the 64 MiB safety limit", "WKT file has no geometries",
                     wrapper + "TOML requires a table/dictionary at the root",
                     wrapper + "The destination changes data types; conversion was refused"]
        let snippets = french ? ["64 Mio", "géométrie", "dictionnaire", "types de données"] : ["64 MiB", "contains no geometries", "dictionary", "the data types"]
        for (message, snippet) in zip(known, snippets) {
            let rendered = ResultMessages.localized(message)
            precondition(rendered != message && rendered.contains(snippet), rendered)
        }
        for raw in ["Archive expansion exceeds the 512 MiB safety limit", "GPX export lost features; output refused",
                    "Feature count changed during export (11 → 10); output refused"] {
            let output = ResultMessages.localized(raw)
            precondition(output.contains(french ? (raw.hasPrefix("Archive") ? "512 Mio" : "géographiques") :
                (raw.hasPrefix("Archive") ? "Unpacking" : "geographic features")))
        }
        precondition(ResultMessages.localized(wrapper + diagnostic) == wrapper + diagnostic)
        let unknown = quality + " Further detail: %@"
        precondition(ResultMessages.localized(unknown) == unknown)
    }
}
