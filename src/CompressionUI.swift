import AppKit

enum CompressionQuality {
    static let images: Set<String> = ["jpg", "jpeg", "webp", "avif", "heic"]
    static let audio: [String: [Int]] = [
        "mp3": [64, 96, 128, 160, 192, 256, 320],
        "aac": [48, 64, 96, 128, 160, 192, 256, 320],
        "m4a": [48, 64, 96, 128, 160, 192, 256, 320],
        "wma": [48, 64, 96, 128, 160, 192, 256, 320],
        "opus": [24, 32, 48, 64, 96, 128, 160, 192, 256],
        "ogg": [64, 80, 96, 112, 128, 160, 192]
    ]
    static let video = Set(FormatCatalog.groups.first { $0.id == "video" }?.formats ?? []).subtracting(["gif", "mxf"])
    static func supports(_ format: String) -> Bool { images.contains(format) || audio[format] != nil || video.contains(format) }
    static func bitrate(_ format: String, quality: Int) -> Int? {
        guard let ladder = audio[format], (1...100).contains(quality) else { return nil }
        return ladder[((quality - 1) * (ladder.count - 1) + 49) / 99]
    }
    static func estimatedAudioBytes(duration: Double, format: String, quality: Int) -> Double? {
        guard duration.isFinite, duration > 0, let kbps = bitrate(format, quality: quality) else { return nil }
        let bytes = duration * Double(kbps) * 1000 / 8
        return bytes.isFinite && bytes > 0 ? bytes : nil
    }
    static func total(_ key: String, infos: [[String: Any]]) -> Double? {
        var sum = 0.0
        for info in infos {
            guard let number = info[key] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  number.doubleValue.isFinite, number.doubleValue > 0 else { return nil }
            sum += number.doubleValue
        }
        return sum.isFinite && sum > 0 ? sum : nil
    }
    static func sourceComparison(bytes: Double, infos: [[String: Any]]) -> String {
        sourceComparison(bytes: bytes, original: total("size_bytes", infos: infos), count: infos.count)
    }
    static func sourceComparison(bytes: Double, original: Double?, count: Int) -> String {
        guard let original, original.isFinite, original > 0, bytes.isFinite, bytes > 0 else { return "" }
        let size = ByteCountFormatter.string(fromByteCount: Int64(min(original, Double(Int64.max / 2))), countStyle: .file)
        let change = (bytes / original - 1) * 100
        guard change.isFinite else { return "" }
        // A nonempty file cannot be 100% smaller than its source.
        let percent = min(change < 0 ? 99 : .infinity, abs(change)).formatted(.number.precision(.fractionLength(0)))
        let relation = abs(change) < 1 ? L("about the same size")
            : (change < 0 ? L("about %@%% smaller", percent) : L("about %@%% larger", percent))
        return count == 1 ? L("Source: %@ · %@.", size, relation) : L("Sources: %@ · %@.", size, relation)
    }
}

/// Dispatch plain arrows through AppKit's movement commands even when the
/// standard slider ignores a key-down. This keeps native tick stepping and
/// leaves modified keys to system shortcuts and assistive technology.
final class QualitySlider: NSSlider {
    override func keyDown(with event: NSEvent) {
        guard isEnabled, (123...126).contains(event.keyCode),
              event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else {
            super.keyDown(with: event)
            return
        }
        interpretKeyEvents([event])
    }
}

final class CompressionControl: NSView {
    let category: String
    let preferences: UserDefaults
    let custom = NSButton(checkboxWithTitle: L("Custom quality"), target: nil, action: nil)
    let slider = QualitySlider(value: 75, minValue: 1, maxValue: 100, target: nil, action: nil)
    let valueLabel = uiLabel("", size: 13, weight: .medium)
    let estimate = uiLabel("", size: 13, color: .labelColor)
    let skipNotice = uiLabel("", size: 13, color: .secondaryLabelColor)
    let sampleButton = NSButton(title: L("Estimate Size…"), target: nil, action: nil)
    let adjustment = NSStackView()
    let videoButton = NSButton(title: L("Video Options…"), target: nil, action: nil)
    let videoSummary = uiLabel("", size: 13, weight: .medium)
    weak var formatAdvice: NSTextField?
    var onPlanEdited: (() -> Void)?
    var videoEditingFinished: (() -> Void)?
    private let actions = NSStackView()
    var videoOptions = VideoOptions()
    private(set) var videoSheet: VideoOptionsSheet?
    private var supportsVideoOptions: Bool { category == "video" && VideoOptions.targets.contains(target) }
    var activeVideoOptions: VideoOptions { supportsVideoOptions ? videoOptions : VideoOptions() }
    var target: String {
        didSet {
            if oldValue != target {
                activeCache = nil
                // Avoid a hidden audio omission after switching formats.
                if !supportsVideoOptions { videoOptions = VideoOptions() }
                describeQuality()
            }
        }
    }
    var infos: [[String: Any]] { didSet { activeCache = nil } }
    private var activeCache: [[String: Any]]? { didSet { audioTotals = nil } }
    private var audioTotals: (duration: Double?, bytes: Double?)?
    private var enabled = true
    var pendingSave: DispatchWorkItem?
    var estimateAction: ((CompressionControl) -> Void)?
    struct EstimateKey: Equatable {
        let path: String?
        let fingerprint: [Int64]?
        let duration: Double?
        let size: Int64?
        let target: String
        let quality: Int?
        var videoOptions = VideoOptions()
    }
    var sampleResult: (key: EstimateKey, text: String)?
    fileprivate var sampleDiagnostic: String?
    var skipsMatchingFiles = false { didSet { activeCache = nil } }
    var conversionInfos: [[String: Any]] {
        guard skipsMatchingFiles else { return infos }
        if let activeCache { return activeCache }
        let active = infos.filter { !FormatCatalog.sameFormat($0["format"] as? String ?? "", target) }
        activeCache = active
        return active
    }
    var estimateKey: EstimateKey? {
        guard conversionInfos.count == 1, let info = conversionInfos.first else { return nil }
        return EstimateKey(path: info["path"] as? String, fingerprint: info["fingerprint"] as? [Int64],
                           duration: info["duration"] as? Double, size: (info["size_bytes"] as? NSNumber)?.int64Value,
                           target: target, quality: quality, videoOptions: activeVideoOptions)
    }
    var canSample: Bool {
        guard estimateAction != nil, conversionInfos.count == 1 else { return false }
        if category == "image" { return CompressionQuality.images.contains(target) }
        return category == "video" && CompressionQuality.video.contains(target)
            && CompressionQuality.total("duration", infos: conversionInfos) != nil
    }
    var quality: Int? { !custom.isHidden && custom.state == .on ? Int(slider.doubleValue.rounded()) : nil }

    init(category: String, target: String, infos: [[String: Any]], preferences: UserDefaults) {
        self.category = category; self.target = target; self.infos = infos; self.preferences = preferences
        super.init(frame: .zero)
        let saved = (preferences.dictionary(forKey: "compressionQuality")?[category] as? Int).flatMap { (1...100).contains($0) ? $0 : nil }
        slider.doubleValue = Double(saved ?? 75); custom.state = saved == nil ? .off : .on
        custom.target = self; custom.action = #selector(changed(_:)); custom.font = .systemFont(ofSize: 13)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        valueLabel.setAccessibilityElement(false)
        slider.target = self; slider.action = #selector(changed(_:)); slider.isContinuous = true
        let header = NSStackView(views: [custom, NSView(), valueLabel]); header.spacing = 8
        adjustment.orientation = .vertical; adjustment.alignment = .leading; adjustment.spacing = 3
        let ends = NSStackView(views: [uiLabel(L("Smaller file"), size: 12), NSView(), uiLabel(L("Higher quality"), size: 12)])
        ends.spacing = 8
        adjustment.addArrangedSubview(slider); adjustment.addArrangedSubview(ends)
        slider.widthAnchor.constraint(equalTo: adjustment.widthAnchor).isActive = true
        ends.widthAnchor.constraint(equalTo: adjustment.widthAnchor).isActive = true
        sampleButton.target = self; sampleButton.action = #selector(requestEstimate)
        sampleButton.toolTip = category == "image"
            ? L("Encode a temporary copy at this quality, measure it, then discard it.")
            : L("Encode short temporary samples to estimate the size at this quality.")
        sampleButton.setAccessibilityHelp(sampleButton.toolTip)
        videoButton.target = self
        videoButton.action = #selector(editVideoOptions)
        actions.spacing = 8
        actions.addArrangedSubview(videoButton)
        actions.addArrangedSubview(sampleButton)
        actions.addArrangedSubview(NSView())
        let stack = NSStackView(views: [skipNotice, header, adjustment, actions, videoSummary, estimate])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = category == "video" ? 4 : 5
        if category == "video" {
            stack.setCustomSpacing(3, after: header)
            adjustment.spacing = 2
        }
        pin(stack, in: self, inset: 0)
        for view in [skipNotice, header, adjustment, actions, videoSummary, estimate] { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        estimate.isSelectable = true
        describeQuality()
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    @objc func requestEstimate() { if canSample && sampleButton.isEnabled { estimateAction?(self) } }
    @objc func editVideoOptions() {
        guard supportsVideoOptions, !isHidden, videoButton.isEnabled, videoSheet == nil,
              let window, window.attachedSheet == nil else { return }
        let requestedTarget = target
        let sheet = VideoOptionsSheet(target: target, count: conversionInfos.count, options: videoOptions)
        guard let panel = sheet.window else { return }
        videoSheet = sheet
        // Keep the controller alive even if an incoming Finder request replaces
        // its row. A detached row must never apply a draft to the next queue.
        window.beginSheet(panel) { [weak self] response in
            guard let self, self.videoSheet === sheet else { return }
            self.videoSheet = nil
            defer { self.videoEditingFinished?() }
            guard self.window != nil, !self.isHidden, self.target == requestedTarget, self.videoButton.isEnabled else { return }
            if response == .OK, self.videoOptions != sheet.draft {
                self.videoOptions = sheet.draft
                self.onPlanEdited?()
                InterfaceMotion.layout(self.window?.contentView ?? self) { self.refresh() }
                InterfaceMotion.reveal(self.videoSummary)
                if !self.videoSummary.isHidden { self.videoSummary.scrollToVisible(self.videoSummary.bounds) }
            }
            self.window?.makeFirstResponder(self.videoButton)
        }
    }

    func persist() {
        pendingSave?.cancel(); pendingSave = nil
        var saved = preferences.dictionary(forKey: "compressionQuality") as? [String: Int] ?? [:]
        if custom.state == .on { saved[category] = Int(slider.doubleValue.rounded()) } else { saved.removeValue(forKey: category) }
        preferences.set(saved, forKey: "compressionQuality")
    }
    @objc func changed(_ sender: NSControl) {
        onPlanEdited?()
        if sender === custom {
            persist()
            // NSStackView visibility changes must settle before revealing the
            // controls. Animating its hidden constraints and clip bounds at
            // once made repeated toggles stretch and bounce the whole panel.
            InterfaceMotion.layout(window?.contentView ?? self) { refresh() }
            var ancestor = superview
            while let view = ancestor {
                if let scroll = view as? NSScrollView, let document = scroll.documentView {
                    let visible = scroll.documentVisibleRect, rect = convert(bounds, to: document)
                    var y = visible.minY
                    if custom.state == .on {
                        if rect.height > visible.height || rect.minY < visible.minY { y = rect.minY - 4 }
                        else if rect.maxY > visible.maxY { y = rect.maxY - visible.height + 4 }
                    }
                    // One immediate, minimal reveal keeps the checkbox and
                    // estimate coherent; no second scroll animation competes
                    // with the native checkmark or the content fade.
                    InterfaceMotion.snapScroll(scroll, to: NSPoint(x: visible.minX, y: max(0, min(y, max(0, document.bounds.height - visible.height)))))
                    break
                }
                ancestor = view.superview
            }
            if custom.state == .on {
                InterfaceMotion.reveal(adjustment); InterfaceMotion.reveal(estimate)
            }
        } else {
            refresh()
            pendingSave?.cancel()
            let save = DispatchWorkItem { [weak self] in self?.persist() }
            pendingSave = save; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: save)
        }
    }
    private func describeQuality() {
        // Video inputs can also be exported as audio. Name both the output
        // codec and source group so sliders for the same codec are distinct.
        let group = FormatCatalog.groups.first { $0.id == category }?.title ?? category
        custom.setAccessibilityLabel(L("Custom quality for %@ in %@", target.uppercased(), group))
        slider.setAccessibilityLabel(L("%@ quality in %@", target.uppercased(), group))
        slider.toolTip = CompressionQuality.audio[target] != nil
            ? L("Use the arrow keys to choose a bitrate. Higher bitrates usually make larger files.")
            : L("Use the arrow keys to adjust quality from 1 to 100. Even 100 can lose detail.")
        slider.setAccessibilityHelp(slider.toolTip)
    }
    private func showEstimate(_ text: String) {
        guard estimate.stringValue != text else { return }
        let lines = text.components(separatedBy: "\n")
        let result = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            let title = index == 0 && lines.count > 1
            let note = index > 0 && index == lines.count - 1
            let font = NSFont.systemFont(ofSize: note ? 12 : 13, weight: title ? .semibold : .regular)
            result.append(NSAttributedString(string: (index == 0 ? "" : "\n") + line, attributes: [
                .font: font, .foregroundColor: NSColor.labelColor
            ]))
        }
        estimate.attributedStringValue = result
    }
    func refresh() {
        let supported = CompressionQuality.supports(target)
        let active = conversionInfos, skipped = infos.count - active.count
        setEnabled(enabled)
        skipNotice.isHidden = skipped == 0
        skipNotice.stringValue = active.isEmpty
            ? L("All match. Turn off Skip in Batch options to convert again.")
            : L("%ld of %ld already match and will be skipped.", skipped, infos.count)
        custom.isHidden = !supported; adjustment.isHidden = !supported || custom.state == .off
        valueLabel.isHidden = adjustment.isHidden
        if let rates = CompressionQuality.audio[target] {
            slider.numberOfTickMarks = rates.count; slider.allowsTickMarkValuesOnly = true
            valueLabel.stringValue = L("%ld kb/s", CompressionQuality.bitrate(target, quality: Int(slider.doubleValue.rounded())) ?? 0)
        } else {
            slider.numberOfTickMarks = 0; slider.allowsTickMarkValuesOnly = false
            valueLabel.stringValue = "\(Int(slider.doubleValue.rounded())) / 100"
        }
        slider.setAccessibilityValueDescription(valueLabel.stringValue)
        let showSample = canSample
        let showDefaultResult = showSample && sampleResult != nil && quality == nil
        estimate.isHidden = !supported || (custom.state == .off && !showDefaultResult)
        sampleButton.isHidden = !showSample
        sampleButton.title = sampleResult == nil ? L("Estimate Size…") : L("Estimate Again…")
        if showSample {
            sampleButton.setAccessibilityLabel(L("%@ (%@)", sampleButton.title, target.uppercased()))
        }
        videoButton.isHidden = !supportsVideoOptions
        actions.isHidden = videoButton.isHidden && sampleButton.isHidden
        let options = activeVideoOptions.summary
        videoSummary.isHidden = options.isEmpty
        videoSummary.stringValue = options
        // Replace generic format guidance with the actual encoding choices
        // and result. Keep it available in Help, including for VoiceOver.
        let compact = supportsVideoOptions && (!options.isEmpty || (showSample && sampleResult != nil))
        formatAdvice?.isHidden = compact && !isHidden
        if supportsVideoOptions {
            let help = options.isEmpty ? L("Change the codec, resolution, frame rate, encoding speed or audio for this queue.") : options
            videoButton.toolTip = [help, compact ? formatAdvice?.stringValue : nil].compactMap { $0 }.joined(separator: "\n")
            videoButton.setAccessibilityHelp(videoButton.toolTip)
            videoButton.setAccessibilityLabel(L("Video options for %@", target.uppercased()))
        }
        estimate.toolTip = nil
        if showDefaultResult, let sampleResult {
            if sampleResult.key == estimateKey {
                showEstimate(sampleResult.text)
                estimate.toolTip = sampleDiagnostic
            } else {
                showEstimate(L("Settings or source changed. Estimate again for this selection."))
            }
            return
        }
        guard supported, let quality else { showEstimate(""); return }
        guard !active.isEmpty || infos.isEmpty else {
            showEstimate(L("No output will be created for this group."))
            return
        }
        if let bitrate = CompressionQuality.bitrate(target, quality: quality) {
            // Aggregate only when the selected inputs or skip policy change,
            // so a continuous slider drag stays constant-time for large batches.
            if audioTotals == nil {
                // Videos can have a much shorter audio stream. Unknown audio
                // timing must never silently fall back to the video duration.
                let timing = category == "video" ? "audio_duration" : "duration"
                audioTotals = (CompressionQuality.total(timing, infos: active),
                               CompressionQuality.total("size_bytes", infos: active))
            }
            if let duration = audioTotals?.duration,
               let bytes = CompressionQuality.estimatedAudioBytes(duration: duration, format: target, quality: quality) {
                let amount = ByteCountFormatter.string(fromByteCount: Int64(min(bytes, Double(Int64.max / 2))), countStyle: .file)
                let comparison = CompressionQuality.sourceComparison(bytes: bytes, original: audioTotals?.bytes, count: active.count)
                let headline = active.count > 1
                    ? L("Estimated audio size ≈ %@ total for %ld files", amount, active.count)
                    : L("Estimated audio size ≈ %@", amount)
                let detail = L("Short clips can vary more.")
                showEstimate([headline, comparison, detail].filter { !$0.isEmpty }.joined(separator: "\n"))
            } else {
                showEstimate(L("%ld kb/s target. Size estimate needs a known duration; actual size varies. Custom audio uses 48 kHz.", bitrate))
            }
        } else if showSample {
            if let sampleResult, sampleResult.key == estimateKey {
                showEstimate(sampleResult.text)
                estimate.toolTip = sampleDiagnostic
            } else {
                let hint = category == "image"
                    ? L("Estimate Size measures a temporary copy. Your original stays unchanged.")
                    : L("Estimate Size samples up to 12 seconds of video. Your original stays unchanged.")
                showEstimate(sampleResult == nil ? hint : L("Settings or source changed. Estimate again for this selection."))
            }
        } else if active.count > 1 && (category == "image" || category == "video") {
            showEstimate(category == "image"
                ? L("To estimate size, load one image at a time. Quality applies to all images in this group.")
                : L("To estimate size, load one video at a time. Quality applies to all videos in this group."))
        } else if CompressionQuality.video.contains(target), active.count == 1 {
            showEstimate(L("Size estimate unavailable: this video’s duration could not be read. You can still try converting it."))
        } else {
            showEstimate(CompressionQuality.images.contains(target)
                ? L("%@ quality %ld. Even 100 may be lossy. Size depends on image detail; no reliable estimate before encoding.", target.uppercased(), quality)
                : L("%@ quality %ld. Even 100 may be lossy. Size depends on picture detail and motion; no reliable estimate before encoding. Audio, if present, uses 48 kHz.", target.uppercased(), quality))
        }
    }
    func setEnabled(_ enabled: Bool) {
        self.enabled = enabled
        let available = enabled && (infos.isEmpty || !conversionInfos.isEmpty)
        custom.isEnabled = available
        slider.isEnabled = available
        sampleButton.isEnabled = available
        videoButton.isEnabled = available && supportsVideoOptions && !infos.isEmpty
    }

    func revealEstimate() {
        (window?.contentView ?? self).layoutSubtreeIfNeeded()
        var ancestor = superview
        while let view = ancestor {
            if let scroll = view as? NSScrollView, let document = scroll.documentView {
                var rect = estimate.convert(estimate.bounds, to: document)
                if !sampleButton.isHidden { rect = rect.union(sampleButton.convert(sampleButton.bounds, to: document)) }
                let visible = scroll.documentVisibleRect
                let y = rect.height > visible.height || rect.minY < visible.minY
                    ? rect.minY - 8 : max(visible.minY, rect.maxY - visible.height + 8)
                InterfaceMotion.snapScroll(scroll, to: NSPoint(x: visible.minX, y: max(0, min(y, max(0, document.bounds.height - visible.height)))))
                return
            }
            ancestor = view.superview
        }
    }
}

extension CompressionControl.EstimateKey {
    var arguments: [String]? {
        guard let path, !path.isEmpty else { return nil }
        let mode: String
        if CompressionQuality.images.contains(target) { mode = "--estimate-image-size" }
        else if CompressionQuality.video.contains(target) { mode = "--estimate-video-size" }
        else { return nil }
        var args = [mode, "--progress", "--to", target]
        if let quality {
            guard (1...100).contains(quality) else { return nil }
            args += ["--quality", String(quality)]
        }
        args += videoOptions.arguments(for: target)
        if let fingerprint {
            guard fingerprint.count == 4 else { return nil }
            args.append("--source-fingerprint=" + fingerprint.map(String.init).joined(separator: ":"))
        }
        return args + ["--", path]
    }

    func estimateText(_ result: [String: Any]) -> String? {
        guard let bytes = result["estimated_bytes"] as? NSNumber, CFGetTypeID(bytes) != CFBooleanGetTypeID(),
              bytes.doubleValue.isFinite, bytes.int64Value > 0, bytes.doubleValue < Double(Int64.max) else { return nil }
        let amount = ByteCountFormatter.string(fromByteCount: bytes.int64Value, countStyle: .file)
        let comparison = CompressionQuality.sourceComparison(bytes: bytes.doubleValue, original: size.map(Double.init), count: 1)
        let headline = L("Estimated %@ size ≈ %@", target.uppercased(), amount)
        let detail: String
        if CompressionQuality.images.contains(target) {
            guard let count = result["output_count"] as? NSNumber, CFGetTypeID(count) != CFBooleanGetTypeID(),
                  let files = count as? Int, files > 0 else { return nil }
            detail = files == 1 ? L("Measured a temporary copy. No file saved.")
                                : L("Total for %ld images. No files saved.", files)
        } else {
            guard let seconds = CompressionQuality.total("sample_seconds", infos: [result]) else { return nil }
            detail = L("Sampled %@ s. Actual size may vary.", seconds.formatted(.number.precision(.fractionLength(0...1))))
        }
        return [headline, comparison, detail].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

extension ConverterApp {
    /// A result footer can reduce the available height after conversion.
    /// Avoid stealing the user's scroll position in a multi-category batch.
    func ensureEstimateVisible() {
        guard selectors.count == 1, let control = qualityControls.values.first,
              !control.isHidden, !control.estimate.isHidden, control.sampleResult != nil else { return }
        control.revealEstimate()
    }

    func estimateSize(_ control: CompressionControl) {
        guard !busy, control.canSample, let key = control.estimateKey, let args = key.arguments else { return }
        let previousStatus = status.stringValue
        let previousProgress = progress.doubleValue
        isEstimatingSize = true
        setBusy(true)
        progress.doubleValue = 0
        progress.isIndeterminate = true; progress.startAnimation(nil)
        status.stringValue = control.category == "image" ? L("Measuring a temporary image…") : L("Estimating size from short video samples…")
        launch(args) { code, result, error in
            defer {
                self.status.stringValue = previousStatus
                self.progress.doubleValue = previousProgress
                self.isEstimatingSize = false
                self.setBusy(false)
                self.finishManualWork()
            }
            guard control.estimateKey == key else { return }
            let text: String
            var diagnostic: String?
            if code == 0, let result, let measured = key.estimateText(result) {
                text = measured
            } else if code == 130 || code == 15 || !self.cancel.isEnabled {
                text = L("Size estimate cancelled. You can try again.")
            } else {
                let detail = (result?["error"] as? String).map(ResultMessages.localized)
                    ?? (error.isEmpty ? L("The file could not be measured.") : error)
                let excerpt = String(detail.prefix(240))
                if detail != excerpt { diagnostic = detail }
                text = L("Size estimate unavailable. %@", excerpt + (diagnostic == nil ? "" : "…"))
            }
            control.sampleResult = (key, text)
            control.sampleDiagnostic = diagnostic
            control.refresh()
            control.revealEstimate()
            InterfaceMotion.reveal(control.estimate)
            if let window = self.window, window.isKeyWindow && self.pendingFiles.isEmpty {
                let message = text.components(separatedBy: "\n").first ?? text
                NSAccessibility.post(element: window, notification: .announcementRequested,
                    userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
            }
        }
    }

    func flushQualityPreferences() { for control in qualityControls.values { control.persist() } }
    var qualityArguments: [String] {
        flushQualityPreferences()
        var args = ["image", "audio", "video"].flatMap { category in
            qualityControls[category]?.quality.map { ["--quality-" + category, String($0)] } ?? []
        }
        if let video = qualityControls["video"], !video.isHidden, !video.conversionInfos.isEmpty {
            args += video.activeVideoOptions.arguments(for: video.target)
        }
        return args
    }
}
