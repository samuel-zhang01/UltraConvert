import AppKit

/// Manual video choices belong to a reviewed queue. No setting (especially mute)
/// becomes a silent preference for a future batch or a folder rule.
struct VideoOptions: Equatable, Codable {
    static let targets: Set<String> = ["mp4", "mov", "mkv", "m4v"]

    enum Codec: String, CaseIterable, Codable { case h264, hevc }
    enum Size: Int, CaseIterable, Codable { case source = 0, sd = 480, hd = 720, fullHD = 1080, quadHD = 1440, uhd = 2160 }
    enum Rate: Int, CaseIterable, Codable { case source = 0, film = 24, pal = 25, standard = 30, smooth = 50, high = 60 }
    enum Speed: String, CaseIterable, Codable {
        case veryfast, fast, medium, slow
        var title: String {
            switch self {
            case .veryfast: return L("Very fast")
            case .fast: return L("Fast")
            case .medium: return L("Medium")
            case .slow: return L("Slow")
            }
        }
    }
    enum Audio: String, CaseIterable, Codable { case aac, mute }

    var codec: Codec = .h264
    var size: Size = .source
    var rate: Rate = .source
    var speed: Speed = .fast
    var audio: Audio = .aac

    /// Omit defaults so a standard encode follows the unmodified engine profile.
    func arguments(for target: String) -> [String] {
        guard Self.targets.contains(target) else { return [] }
        var flags: [String] = []
        if codec != .h264 { flags += ["--video-codec", codec.rawValue] }
        if size != .source { flags += ["--video-size", String(size.rawValue)] }
        if speed != .fast { flags += ["--video-speed", speed.rawValue] }
        if rate != .source { flags += ["--video-fps", String(rate.rawValue)] }
        if audio != .aac { flags += ["--video-audio", audio.rawValue] }
        return flags
    }

    var summary: String {
        var parts: [String] = []
        if audio == .mute { parts.append(L("No audio")) }
        if codec == .hevc { parts.append("HEVC") }
        if size != .source { parts.append(L("≤ %ldp", size.rawValue)) }
        if rate != .source { parts.append(L("≤ %ld fps", rate.rawValue)) }
        if speed != .fast { parts.append(speed.title) }
        // Thin spaces keep all five choices together in the narrowest card.
        return parts.joined(separator: "\u{2009}·\u{2009}")
    }
}

/// A modal draft isolates Reset and Cancel from the active conversion plan.
/// The five typed selections are the only values sent to the engine.
final class VideoOptionsSheet: NSWindowController {
    let codec = NSPopUpButton()
    let size = NSPopUpButton()
    let rate = NSPopUpButton()
    let speed = NSPopUpButton()
    let audio = NSPopUpButton()
    let reset = NSButton(title: L("Restore Defaults"), target: nil, action: nil)
    let cancel = NSButton(title: L("Cancel"), target: nil, action: nil)
    let apply = NSButton(title: L("Apply"), target: nil, action: nil)
    let container = RoundedCard()
    private let audioHint = uiLabel("", size: 13)

    init(target: String, count: Int, options: VideoOptions) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 490),
                            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        panel.title = L("Video Options")
        panel.isReleasedWhenClosed = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        super.init(window: panel)
        let body = NSStackView()
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 16
        pin(body, in: panel.contentView!, inset: 20)
        func add(_ view: NSView, to stack: NSStackView) {
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        let title = uiLabel(L("Video Options"), size: 20, weight: .semibold)
        let scope = count == 1 ? L("This queue only · 1 video → %@", target.uppercased())
            : L("This queue only · %ld videos → %@", count, target.uppercased())
        let titles = NSStackView(views: [title, uiLabel(scope, size: 13, color: .secondaryLabelColor)])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 3
        let symbol = uiSymbol("film", size: 26)
        symbol.contentTintColor = .controlAccentColor
        symbol.setAccessibilityElement(false)
        let heading = NSStackView(views: [symbol, titles, NSView()])
        heading.spacing = 12
        add(heading, to: body)
        add(container, to: body)
        let form = container.contents
        form.spacing = 10

        func row(_ label: String, _ popup: NSPopUpButton, _ items: [String], _ help: String) {
            if !form.arrangedSubviews.isEmpty {
                let line = NSBox()
                line.boxType = .separator
                add(line, to: form)
            }
            popup.addItems(withTitles: items)
            popup.setAccessibilityLabel(label)
            popup.setAccessibilityHelp(help)
            popup.toolTip = help
            popup.target = self
            popup.action = #selector(selectionChanged)
            let name = uiLabel(label, size: 13, weight: .medium)
            name.setAccessibilityElement(false)
            let controls = NSStackView(views: [name, NSView(), popup])
            add(controls, to: form)
            popup.widthAnchor.constraint(equalToConstant: 211).isActive = true
            let hint = popup === audio ? audioHint : uiLabel(help, size: 13, color: .secondaryLabelColor)
            form.setCustomSpacing(4, after: controls)
            add(hint, to: form)
        }
        row(L("Video codec"), codec, ["H.264", "HEVC (H.265)"],
            L("H.264 plays on more devices. HEVC can save space."))
        row(L("Maximum resolution"), size, VideoOptions.Size.allCases.map {
            $0 == .source ? L("Same as source") : L("%ldp", $0.rawValue)
        }, L("Fits landscape or portrait video without enlarging it."))
        row(L("Maximum frame rate"), rate, VideoOptions.Rate.allCases.map {
            $0 == .source ? L("Same as source") : L("%ld fps", $0.rawValue)
        }, L("Lower limits can reduce motion smoothness."))
        row(L("Encoding speed"), speed, VideoOptions.Speed.allCases.map(\.title),
            L("Slower encoding can reduce file size at the same quality."))
        row(L("Audio"), audio, [L("First track · AAC"), L("No audio")],
            L("Include the first audio track or export a silent video."))

        reset.target = self; reset.action = #selector(restoreDefaults)
        cancel.target = self; cancel.action = #selector(discard)
        apply.target = self; apply.action = #selector(accept)
        cancel.keyEquivalent = "\u{1b}"; cancel.keyEquivalentModifierMask = []
        apply.keyEquivalent = "\r"; apply.keyEquivalentModifierMask = []
        let actions = NSStackView(views: [reset, NSView(), cancel, apply])
        actions.spacing = 10
        add(actions, to: body)
        panel.initialFirstResponder = codec
        panel.defaultButtonCell = apply.cell as? NSButtonCell
        populate(options)
        panel.contentView!.layoutSubtreeIfNeeded()
        panel.setContentSize(NSSize(width: 520, height: ceil(body.fittingSize.height) + 40))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func populate(_ options: VideoOptions) {
        codec.selectItem(at: options.codec == .h264 ? 0 : 1)
        size.selectItem(at: VideoOptions.Size.allCases.firstIndex(of: options.size) ?? 0)
        rate.selectItem(at: VideoOptions.Rate.allCases.firstIndex(of: options.rate) ?? 0)
        speed.selectItem(at: VideoOptions.Speed.allCases.firstIndex(of: options.speed) ?? 1)
        audio.selectItem(at: options.audio == .aac ? 0 : 1)
        selectionChanged()
    }

    var draft: VideoOptions {
        func value<T>(_ popup: NSPopUpButton, _ choices: [T], fallback: T) -> T {
            let index = popup.indexOfSelectedItem
            return choices.indices.contains(index) ? choices[index] : fallback
        }
        return VideoOptions(codec: value(codec, VideoOptions.Codec.allCases, fallback: .h264),
                            size: value(size, VideoOptions.Size.allCases, fallback: .source),
                            rate: value(rate, VideoOptions.Rate.allCases, fallback: .source),
                            speed: value(speed, VideoOptions.Speed.allCases, fallback: .fast),
                            audio: value(audio, VideoOptions.Audio.allCases, fallback: .aac))
    }

    @objc private func selectionChanged() {
        let options = draft
        reset.isEnabled = options != VideoOptions()
        let help = options.audio == .mute ? L("The exported videos will have no sound.")
            : L("Uses the first track if present. Extra tracks are omitted.")
        audio.setAccessibilityHelp(help)
        audioHint.stringValue = help
        audioHint.textColor = options.audio == .mute ? .labelColor : .secondaryLabelColor
        audioHint.font = .systemFont(ofSize: 13, weight: options.audio == .mute ? .medium : .regular)
    }

    @objc private func restoreDefaults() {
        populate(VideoOptions())
        window?.makeFirstResponder(codec)
        InterfaceMotion.reveal(container)
    }

    @objc private func discard() { if let window { window.sheetParent?.endSheet(window, returnCode: .cancel) } }
    @objc private func accept() { if let window { window.sheetParent?.endSheet(window, returnCode: .OK) } }
}
