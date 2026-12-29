import AppKit

@main
struct GuidanceSmoke {
    static func labels(_ view: NSView) -> [String] {
        if let label = view as? NSTextField { return [label.stringValue] }
        return view.subviews.flatMap(labels)
    }

    static func key(_ guide: GettingStarted, _ characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags = []) -> Bool {
        let panel = guide.window!
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        return panel.performKeyEquivalent(with: event)
    }

    static func buttons(_ guide: GettingStarted) -> [RuleButton] {
        guide.actions.arrangedSubviews.compactMap { $0 as? RuleButton }
    }

    static func checkLayout(_ guide: GettingStarted) {
        let window = guide.window!, content = window.contentView!
        let titles = [L("Add Files…"), L("Open Finder Setup…"), L("Open Folder Rules…"), L("Open Settings…")]
        for size in [window.contentMinSize, NSSize(width: 720, height: 560)] {
            window.setContentSize(size)
            for topic in titles.indices {
                guide.openTopic(topic); content.layoutSubtreeIfNeeded()
                precondition(content.bounds.size == size)
                precondition(guide.body.arrangedSubviews.compactMap { $0 as? RoundedCard }.count == 3)
                precondition(guide.scroll.accessibilityLabel() == guide.topics.label(forSegment: topic))
                precondition(guide.details.isHidden && !guide.disclosure.isAccessibilityExpanded())
                // All three essential instructions and the optional disclosure fit without scrolling.
                precondition(guide.body.bounds.height <= guide.scroll.contentView.bounds.height)
                precondition(buttons(guide).last?.title == titles[topic])
                precondition(buttons(guide).last?.keyEquivalent == "\r")
                for button in buttons(guide) {
                    let frame = button.convert(button.bounds, to: content)
                    precondition(content.bounds.contains(frame))
                    precondition(button.alignmentRect(forFrame: button.frame).width + 1 >= button.intrinsicContentSize.width)
                    precondition(button.accessibilityLabel() == button.title)
                }
            }
        }
        window.setContentSize(window.contentMinSize)
    }

    static func main() {
        _ = NSApplication.shared
        let suite = "UltraConvert-guidance-test-\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        let app = ConverterApp(preferences: preferences); app.buildInterface(); app.window.orderFront(nil)
        precondition(app.shouldOfferGettingStarted)
        app.pendingFiles = ["/tmp/incoming.wav"]
        precondition(!app.shouldOfferGettingStarted)
        app.pendingFiles = []
        app.formatPicker = FormatPicker(count: 1) { _ in preconditionFailure() }
        app.formatPicker?.window?.orderFront(nil)
        precondition(!app.shouldOfferGettingStarted)
        app.formatPicker?.close(); app.formatPicker = nil
        precondition(app.shouldOfferGettingStarted)
        app.files = ["/tmp/keep-my-queue.wav"]
        precondition(!app.shouldOfferGettingStarted)
        app.showQuickStart()
        precondition(app.files == ["/tmp/keep-my-queue.wav"] && !app.busy && app.process == nil)
        precondition(preferences.bool(forKey: "hasSeenGettingStarted"))
        precondition(preferences.object(forKey: "outputMode") == nil && preferences.object(forKey: "startInMenuBar") == nil)
        let guide = app.guideController!
        precondition(guide.window!.contentMinSize == NSSize(width: 680, height: 520))
        checkLayout(guide)
        for topic in [3, 1, 2, 0, 3, 0] {
            precondition(key(guide, String(topic + 1), code: UInt16(18 + topic), modifiers: .command))
            precondition(guide.topics.selectedSegment == topic && guide.body.alphaValue == 1)
            precondition(guide.details.isHidden && guide.scroll.contentView.bounds.origin == .zero)
            precondition(key(guide, "i", code: 34, modifiers: .command))
            precondition(!guide.details.isHidden && guide.disclosure.isAccessibilityExpanded())
            precondition(guide.scroll.contentView.bounds.origin.y > 0)
        }
        for (index, symbol) in ["&", "é", "\"", "'"].enumerated() {
            let code = UInt16(18 + index)
            precondition(key(guide, symbol, code: code, modifiers: .command))
            precondition(guide.topics.selectedSegment == index)
            precondition(key(guide, String(index + 1), code: code, modifiers: [.command, .shift]))
            precondition(guide.topics.selectedSegment == index)
        }
        precondition(key(guide, "&", code: 18, modifiers: .command))
        precondition(key(guide, "i", code: 34, modifiers: .command))
        precondition(!key(guide, "2", code: 19, modifiers: [.command, .option]))
        precondition(guide.topics.selectedSegment == 0)
        precondition(key(guide, "i", code: 34, modifiers: .command))
        precondition(guide.details.isHidden && guide.scroll.contentView.bounds.origin == .zero)
        let steps = guide.body.arrangedSubviews.compactMap { $0 as? RoundedCard }.compactMap { labels($0).first }
        precondition(steps == [L("1. Add files"), L("2. Choose formats"), L("3. Destination")])
        precondition(labels(guide.details).joined().contains(L("Retry Failed")))
        app.setBusy(true)
        precondition(buttons(guide).last?.isEnabled == false)
        guide.openTopic(3)
        let setup = buttons(guide).first { $0.title == L("Check Setup…") }!
        precondition(!setup.isEnabled && buttons(guide).last?.isEnabled == true)
        app.setBusy(false)
        precondition(setup.isEnabled)
        precondition(app.files == ["/tmp/keep-my-queue.wav"] && app.process == nil)
        app.acceptPickedFiles([])
        precondition(guide.window!.isVisible)
        app.acceptPickedFiles((0...1000).map { "/tmp/oversized-\($0).wav" })
        precondition(!guide.window!.isVisible && app.window.isVisible)
        precondition(app.files == ["/tmp/keep-my-queue.wav"] && app.process == nil)
        app.phase = .empty; app.files = []
        precondition(!app.shouldOfferGettingStarted)
        app.showQuickStart(); precondition(app.guideController === guide && guide.window!.isVisible)
        precondition(key(guide, "\u{1b}", code: 53) && !guide.window!.isVisible)
        preferences.set(false, forKey: "hasSeenGettingStarted")
        app.busy = true; precondition(!app.shouldOfferGettingStarted)
        app.busy = false; app.phase = .inspecting; precondition(!app.shouldOfferGettingStarted)
        app.phase = .empty; app.window.orderOut(nil); precondition(!app.shouldOfferGettingStarted)
        for group in FormatCatalog.groups {
            for format in group.formats { precondition(FormatCatalog.advice(format).contains(" · ")) }
        }
        // Merely browsing never opens a file picker, runs a check, or goes online.
        var destinations: [GuideDestination] = []
        let isolated = GettingStarted(route: { destinations.append($0) })
        for topic in 0..<4 { isolated.openTopic(topic); isolated.disclosure.performClick(nil) }
        precondition(destinations.isEmpty)
        let startup = labels(isolated.body).joined(separator: "\n")
        precondition(startup.contains(L("Start without a window at login")) && startup.contains(L("Open Converter")))
        if L("Open Converter") == "Open Converter" { precondition(startup.contains("even without folder rules")) }
        for (topic, route) in [GuideDestination.addFiles, .finderSettings, .rules, .settings].enumerated() {
            isolated.showWindow(nil); isolated.openTopic(topic)
            precondition(key(isolated, "\r", code: 36) && !isolated.window!.isVisible)
            precondition(destinations.count == topic + 1 && destinations.last == route)
        }
        isolated.openTopic(3)
        buttons(isolated).first { $0.title == L("Check Setup…") }!.performClick(nil)
        buttons(isolated).first { $0.title == L("Full Guide") }!.performClick(nil)
        precondition(destinations == [.addFiles, .finderSettings, .rules, .settings, .setup, .fullGuide])
        print("Guidance tests passed for first use, active tasks, layout, keyboard access, all six routes and format advice.")
    }
}
