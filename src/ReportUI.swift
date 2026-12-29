import AppKit
import CoreFoundation
import Darwin

/// Read reports as local data, never as markup or executable commands. A batch
/// can have one report per source folder; the combined read has one size limit.
struct ConversionReportDocument {
    static let maximumBytes = 16 * 1024 * 1024
    let text: String
    let converted: Int
    let skipped: Int
    let failed: Int
    let reportsRead: Int
    let problems: Int
    let availableReports: [URL]
    // UTF-16 ranges of actual failed entries and unreadable reports. Filenames
    // and diagnostics can themselves contain words like "failed" or "error".
    private(set) var issueRanges: [NSRange] = []
    var summary: String {
        guard reportsRead > 0 else { return L("Report unavailable") }
        return L("%ld converted · %ld skipped · %ld failed", converted, skipped, failed)
            + (problems > 0 ? (problems == 1 ? L(" · 1 report needs attention") : L(" · %ld reports need attention", problems)) : "")
    }

    static func load(_ urls: [URL], maximumBytes: Int = maximumBytes) -> ConversionReportDocument {
        var seen = Set<URL>()
        let reports = urls.map(\.standardizedFileURL).filter { seen.insert($0).inserted }
        var text = "", available: [URL] = [], issues: [NSRange] = []
        var offset = 0
        func append(_ value: String, issue: Bool = false) {
            if issue { issues.append(NSRange(location: offset, length: value.utf16.count)) }
            text += value
            offset += value.utf16.count
        }
        func startSection() {
            if !text.isEmpty { append("\n\n────────────────────\n\n") }
        }
        var converted = 0, skipped = 0, failed = 0, reportsRead = 0, problems = 0, consumed = 0, resultCount = 0
        if reports.isEmpty {
            append(L("No conversion report is available yet. Convert a batch first, then open Report to review its results."))
        }
        for url in reports.prefix(1_000) {
            startSection()
            do {
                let data = try boundedRead(url, limit: max(0, maximumBytes - consumed))
                consumed += data.count; available.append(url)
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let results = object["results"] as? [[String: Any]] else { throw ReportReadError.malformed }
                guard results.count <= 1_000 - resultCount else { throw ReportReadError.tooManyResults }
                var entries: [(title: String, details: String, failed: Bool)] = [], localConverted = 0, localSkipped = 0, localFailed = 0
                for (index, result) in results.enumerated() {
                    guard let path = result["path"] as? String, !path.isEmpty,
                          let success = boolean(result["success"]) else { throw ReportReadError.malformed }
                    let isSkipped = boolean(result["skipped"]) ?? false
                    let name = result["name"] as? String ?? URL(fileURLWithPath: path).lastPathComponent
                    let state: String
                    if !success { state = L("Failed"); localFailed += 1 }
                    else if isSkipped { state = L("Skipped"); localSkipped += 1 }
                    else { state = L("Converted"); localConverted += 1 }
                    let title = "\(index + 1). \(name) — \(state)"
                    var lines = [L("Original: %@", path)]
                    if let source = result["format"] as? String, let target = result["target"] as? String {
                        lines.append(L("Format: %@ → %@", source.uppercased(), target.uppercased()))
                    }
                    if let output = result["output"] as? String, !output.isEmpty { lines.append(L("Output: %@", output)) }
                    if let error = result["error"] as? String, !error.isEmpty { lines.append(L("Error: %@", ResultMessages.localized(error))) }
                    else if !success { lines.append(L("No further error details were recorded.")) }
                    if let notes = result["notes"] as? [String], !notes.isEmpty {
                        lines.append(L("Notes:\n") + notes.map { "• " + ResultMessages.localized($0) }.joined(separator: "\n"))
                    }
                    entries.append((title, lines.joined(separator: "\n"), !success))
                }
                var heading = L("%ld converted · %ld skipped · %ld failed", localConverted, localSkipped, localFailed)
                if let date = object["date"] as? String { heading += L("\nDate: %@", displayDate(date)) }
                if boolean(object["cancelled"]) == true { heading += L("\nThis batch was cancelled. Completed results are listed below.") }
                append(heading + L("\nReport: %@", url.path))
                if entries.isEmpty { append("\n\n" + L("No file results were recorded.")) }
                for entry in entries {
                    append("\n\n")
                    append(entry.title, issue: entry.failed)
                    append("\n" + entry.details)
                }
                converted += localConverted; skipped += localSkipped; failed += localFailed; reportsRead += 1; resultCount += results.count
            } catch {
                problems += 1
                let detail: String
                if let known = error as? ReportReadError {
                    detail = known.message
                    if case .tooLarge = known { available.append(url) }
                }
                else { detail = L("This file is not a readable UltraConvert report. It may be incomplete or damaged.") }
                append(L("Report needs attention\n%@\n%@\nYour files and completed conversions have not been changed by opening this report.", url.path, detail), issue: true)
            }
        }
        if reports.count > 1_000 {
            problems += 1; startSection()
            append(L("Only the first 1,000 report files were read. Reveal the reports in Finder to inspect the remaining files."), issue: true)
        }
        return ConversionReportDocument(text: text, converted: converted, skipped: skipped, failed: failed, reportsRead: reportsRead, problems: problems, availableReports: available, issueRanges: issues)
    }

    private static func displayDate(_ raw: String) -> String {
        // Python's isoformat() omits the fraction when the microseconds are zero.
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: raw.contains("."))
        guard let date = raw.wholeMatch(of: format)?.output else { return raw }
        return date.formatted(date: .long, time: .standard)
    }

    private static func boolean(_ value: Any?) -> Bool? {
        guard let value = value as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
        return value.boolValue
    }
    private enum ReportReadError: Error {
        case unavailable, tooLarge, tooManyResults, malformed
        var message: String {
            switch self {
            case .unavailable: return L("The report was moved, removed or cannot be read. Use Show Results to find any completed outputs.")
            case .tooLarge: return L("The report exceeds the 16 MiB combined reading limit. Reveal it in Finder to inspect it with a text editor.")
            case .tooManyResults: return L("The reports exceed UltraConvert’s 1,000-file batch limit. Reveal the report files in Finder to inspect the remaining results.")
            case .malformed: return L("This file is not a readable UltraConvert report. It may be incomplete or damaged.")
            }
        }
    }
    private static func boundedRead(_ url: URL, limit: Int) throws -> Data {
        guard url.isFileURL, !url.path.utf8.contains(0) else { throw ReportReadError.unavailable }
        let descriptor = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw ReportReadError.unavailable }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        var information = stat()
        guard fstat(descriptor, &information) == 0, (information.st_mode & S_IFMT) == S_IFREG else { throw ReportReadError.unavailable }
        guard limit > 0, information.st_size >= 0, information.st_size <= limit else { throw ReportReadError.tooLarge }
        var data = Data()
        while let chunk = try file.read(upToCount: min(65_536, limit - data.count + 1)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= limit else { throw ReportReadError.tooLarge }
        }
        return data
    }
}

private final class ReportPanel: NSWindow {
    weak var reportText: NSTextView?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.keyCode == 53,
           event.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty,
           let text = reportText, text.enclosingScrollView?.isFindBarVisible == true {
            let action = NSMenuItem()
            action.tag = NSTextFinder.Action.hideFindInterface.rawValue
            text.performTextFinderAction(action)
            makeFirstResponder(text)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class ConversionReportWindow: NSWindowController, NSWindowDelegate {
    let summary = uiLabel(L("Reading local reports…"), size: 13, weight: .medium)
    let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 680, height: 360))
    let find = RuleButton(L("Find…"), symbol: "magnifyingglass", action: {})
    let nextIssue = RuleButton(L("Next Issue"), symbol: "exclamationmark.circle", action: {})
    let reveal = RuleButton(L("Reveal Report…"), action: {})
    let copy = RuleButton(L("Copy Report"), action: {})
    let done = RuleButton(L("Done"), action: {})
    private(set) var reportDocument: ConversionReportDocument?
    private var loadID = UUID()

    init(reports: [URL], document: ConversionReportDocument? = nil) {
        let window = ReportPanel(contentRect: NSRect(x: 0, y: 0, width: 740, height: 560), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L("Conversion Report — UltraConvert"); window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 600, height: 400)
        super.init(window: window); window.delegate = self
        let heading = uiLabel(L("Conversion report"), size: 22, weight: .semibold)
        let note = uiLabel(L("Read-only results. Opening or copying this report changes no files and sends nothing."), size: 13, color: .labelColor)
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .bezelBorder
        text.string = L("Reading your local conversion reports…"); text.isEditable = false; text.isSelectable = true; text.isRichText = false
        window.reportText = text
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.font = .systemFont(ofSize: 13); text.textContainerInset = NSSize(width: 12, height: 12)
        text.isVerticallyResizable = true; text.isHorizontallyResizable = false; text.autoresizingMask = [.width]
        text.minSize = .zero; text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = true; text.textContainer?.containerSize = NSSize(width: 680, height: CGFloat.greatestFiniteMagnitude)
        text.setAccessibilityLabel(L("Complete conversion results, errors, notes and file locations")); scroll.documentView = text
        reveal.setAccessibilityLabel(L("Reveal report files in Finder")); reveal.isEnabled = false
        reveal.invoke = { [weak self] in
            guard let self, let urls = self.reportDocument?.availableReports, !urls.isEmpty else { return }
            FinderSelection.reveal(urls, reports: true) { [weak self] message in
                self?.summary.stringValue = message
            }
        }
        find.isEnabled = false; find.keyEquivalent = "f"; find.keyEquivalentModifierMask = .command
        find.tag = NSTextFinder.Action.showFindInterface.rawValue
        find.invoke = { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self.text)
            self.text.performTextFinderAction(self.find)
        }
        nextIssue.isHidden = true
        nextIssue.invoke = { [weak self] in self?.jumpToIssue() }
        nextIssue.toolTip = L("Jump to the next failed file or unreadable report.")
        nextIssue.setAccessibilityHelp(nextIssue.toolTip)
        copy.isEnabled = false
        copy.setAccessibilityLabel(L("Copy readable conversion report"))
        copy.invoke = { [weak self] in
            guard let self, let report = self.reportDocument else { return }
            NSPasteboard.general.clearContents()
            let copied = NSPasteboard.general.setString(report.text, forType: .string)
            self.summary.stringValue = report.summary + (copied ? L(" · copied to clipboard") : L(" · copy failed"))
        }
        done.invoke = { [weak window] in window?.performClose(nil) }; done.keyEquivalent = "\u{1b}"; done.keyEquivalentModifierMask = []
        let footer = NSStackView(views: [reveal, copy, NSView(), done]); footer.spacing = 8
        let header = NSStackView(views: [heading, NSView(), nextIssue, find])
        header.spacing = 8
        let content = window.contentView!
        content.widthAnchor.constraint(greaterThanOrEqualToConstant: 600).isActive = true
        content.heightAnchor.constraint(greaterThanOrEqualToConstant: 400).isActive = true
        for view in [header, summary, note, scroll, footer] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(view) }
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20), header.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20), header.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            summary.leadingAnchor.constraint(equalTo: header.leadingAnchor), summary.trailingAnchor.constraint(equalTo: header.trailingAnchor), summary.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            note.leadingAnchor.constraint(equalTo: header.leadingAnchor), note.trailingAnchor.constraint(equalTo: header.trailingAnchor), note.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: header.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: header.trailingAnchor), scroll.topAnchor.constraint(equalTo: note.bottomAnchor, constant: 16), scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -16),
            footer.leadingAnchor.constraint(equalTo: header.leadingAnchor), footer.trailingAnchor.constraint(equalTo: header.trailingAnchor), footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16)
        ])
        window.setContentSize(NSSize(width: 740, height: 560)); window.center()
        if let document { apply(document) }
        else {
            let id = loadID
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let document = ConversionReportDocument.load(reports)
                DispatchQueue.main.async { [weak self] in guard let self, self.loadID == id else { return }; self.apply(document) }
            }
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    private func apply(_ document: ConversionReportDocument) {
        reportDocument = document; summary.stringValue = document.summary; text.string = document.text
        text.scrollRangeToVisible(NSRange(location: 0, length: 0)); reveal.isEnabled = !document.availableReports.isEmpty; copy.isEnabled = true
        find.isEnabled = !document.text.isEmpty
        nextIssue.isHidden = document.issueRanges.isEmpty
        nextIssue.title = document.issueRanges.count == 1 ? L("Show Issue") : L("Next Issue")
        nextIssue.setAccessibilityLabel(nextIssue.title)
        window?.contentView?.layoutSubtreeIfNeeded()
    }
    private func jumpToIssue() {
        guard let document = reportDocument, !document.issueRanges.isEmpty else { return }
        let current = text.selectedRange()
        let index = document.issueRanges.firstIndex { $0.location >= NSMaxRange(current) } ?? 0
        let selection = document.issueRanges[index]
        window?.makeFirstResponder(text)
        text.setSelectedRange(selection)
        text.scrollRangeToVisible(selection)
        summary.stringValue = document.summary + L(" · Issue %ld of %ld", index + 1, document.issueRanges.count)
        NSAccessibility.post(element: text, notification: .selectedTextChanged)
    }
    func windowWillClose(_ notification: Notification) { loadID = UUID() }
}

extension ConverterApp {
    func presentConversionReport() {
        let urls = reportURLs.isEmpty ? (resultURLs.isEmpty ? [resultURL].compactMap { $0 } : resultURLs).map { $0.appendingPathComponent("conversion-report.json") } : reportURLs
        reportController?.close(); reportController = ConversionReportWindow(reports: urls)
        if let panel = reportController?.window { InterfaceMotion.present(panel) }
    }
}
