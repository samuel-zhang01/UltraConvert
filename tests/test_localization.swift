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
            app.window.contentView!.layoutSubtreeIfNeeded()
            for button in [app.start, app.location, app.destination, app.saveDefault, app.helpButton] {
                precondition(button.alignmentRect(forFrame: button.frame).width + 1 >= button.intrinsicContentSize.width, "Truncated \(button.title)")
            }
        }
        let event = #"{"event":"file","completed":1,"total":2,"result":{"name":"01-%@-été.wav"}}"#
        app.handleEvents(Data((event + "\n").utf8))
        precondition(app.status.stringValue == (french ? "1 sur 2 traités · 01-%@-été.wav" : "1 of 2 processed · 01-%@-été.wav"))
        print("Language \(expected) passed bundle, Finder menu, layout, format, saved rule and progress tests.")
    }
}
