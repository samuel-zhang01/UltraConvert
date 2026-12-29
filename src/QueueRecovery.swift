import AppKit

/// One in-memory undo. Keep choices and result links, never the inspected
/// formats, available targets, views, or a conversion plan.
struct QueueRecovery {
    let files: [String]
    let selection: [String]
    let targets: [String: String]
    let videoOptions: VideoOptions
    let quality: [String: (custom: NSControl.StateValue, value: Double)]
    let formatRequests: [String: String]
    let crs: String
    let fingerprints: [String: [Int64]]
    // Each entry includes nulls for missing companions. Adding a projection
    // file changes the meaning of coordinates even if the main file is stable.
    let companions: [String: NSDictionary]
    let outcomes: [String: (text: String, failed: Bool)]
    let outputBySource: [String: URL]
    let failedPaths: [String]
    let resultURL: URL?
    let resultURLs, reportURLs, publishedURLs: [URL]
    let resultsHere: Bool
    let lastSummary, summary: String
    let resultStatus: (phase: BatchPhase, text: String)?

    init(_ app: ConverterApp) {
        files = app.files
        selection = app.selectedQueuePaths
        targets = app.selectors.compactMapValues { $0.selectedItem?.representedObject as? String }
        videoOptions = app.qualityControls["video"]?.videoOptions ?? VideoOptions()
        quality = app.qualityControls.mapValues { ($0.custom.state, $0.slider.doubleValue) }
        formatRequests = app.formatRequests
        crs = app.crs.stringValue
        var versions: [String: [Int64]] = [:]
        var associated: [String: NSDictionary] = [:]
        for item in app.infos {
            guard let path = item["path"] as? String else { continue }
            versions[path] = item["fingerprint"] as? [Int64]
            associated[path] = item["companions"] as? NSDictionary
        }
        fingerprints = versions
        companions = associated
        // Ignore out-of-queue events. A long external diagnostic should not
        // keep an entire process log alive after Clear.
        let paths = Set(files)
        outcomes = app.outcomes.filter { paths.contains($0.key) }.mapValues { outcome in
            guard outcome.text.utf8.count > 4096 else { return outcome }
            return (String(decoding: outcome.text.utf8.prefix(4096), as: UTF8.self) + "…", outcome.failed)
        }
        outputBySource = app.outputBySource.filter { paths.contains($0.key) }
        failedPaths = app.failedPaths.filter(paths.contains)
        resultURL = app.resultURL; resultURLs = app.resultURLs
        reportURLs = app.reportURLs; publishedURLs = app.publishedURLs
        resultsHere = app.resultsHere
        lastSummary = app.lastSummary; summary = app.summary.stringValue
        resultStatus = !app.showingPlan && (app.phase == .complete || app.phase == .attention)
            ? (app.phase, app.status.stringValue) : nil
    }
}

extension ConverterApp {
    func refreshClearButton() {
        let undo = files.isEmpty && clearedQueue != nil
        let action = undo ? #selector(undoClearFiles) : #selector(clearFiles)
        if clearFilesButton.action != action {
            clearFilesButton.title = undo ? L("Undo Clear") : L("Clear Queue")
            styleButton(clearFilesButton, symbol: undo ? "arrow.uturn.backward" : "clear", action: action)
            clearFilesButton.toolTip = undo ? L("Restore the last queue and check its files again.") : L("Empty the queue and keep all files on disk.")
            clearFilesButton.setAccessibilityHelp(clearFilesButton.toolTip)
        }
        clearFilesButton.isEnabled = !busy && (undo || !files.isEmpty)
    }

    @objc func undoClearFiles() {
        guard !busy, files.isEmpty, let recovery = clearedQueue else { return }
        draftTargets.merge(recovery.targets) { _, saved in saved }
        loadFiles(recovery.files, restoring: recovery)
    }

    func restoreQueueDetails(_ recovery: QueueRecovery) {
        // Links describe the previous conversion even if inspection now fails.
        resultURL = recovery.resultURL; resultURLs = recovery.resultURLs
        reportURLs = recovery.reportURLs; publishedURLs = recovery.publishedURLs
        resultsHere = recovery.resultsHere; lastSummary = recovery.lastSummary
        reveal.isHidden = publishedURLs.isEmpty; reportButton.isHidden = reportURLs.isEmpty
        guard !infos.isEmpty else { return }

        var unchanged = Set<String>()
        var changedGeo = false
        for item in infos {
            guard let path = item["path"] as? String else { continue }
            if let version = item["fingerprint"] as? [Int64], version == recovery.fingerprints[path],
               item["companions"] as? NSDictionary == recovery.companions[path] {
                unchanged.insert(path)
                if item["error"] is NSNull { outcomes[path] = recovery.outcomes[path] }
            } else if item["category"] as? String == "geo" { changedGeo = true }
        }
        // An input CRS is an assertion about these particular source files.
        if !crs.isHidden && !changedGeo { crs.stringValue = recovery.crs }
        for (key, control) in qualityControls {
            guard let saved = recovery.quality[key], recovery.targets[key] == control.target || pendingFormats[key] != nil else { continue }
            control.custom.state = saved.custom; control.slider.doubleValue = saved.value
            if key == "video", recovery.targets[key] == control.target { control.videoOptions = recovery.videoOptions }
            control.refresh()
        }
        outputBySource = recovery.outputBySource.filter { unchanged.contains($0.key) }
        failedPaths = recovery.failedPaths.filter(unchanged.contains)
        // Never silently accept a fallback if a previously reviewed target
        // is no longer offered for a category after reinspection.
        for (category, target) in recovery.formatRequests {
            guard let popup = selectors[category], popup.selectedItem?.representedObject as? String != target else { continue }
            requireFormatChoice(category, unavailable: target)
        }
        if !pendingFormats.isEmpty {
            updateFormatNavigation()
            refreshPlan()
        } else if let previous = recovery.resultStatus, unchanged.count == files.count,
                  infos.allSatisfy({ $0["error"] is NSNull }) {
            showingPlan = false
            phase = previous.phase
            status.stringValue = previous.text
            summary.stringValue = recovery.summary
        }
        fileTable.reloadData()
        fileTable.selectRowIndexes(IndexSet(recovery.selection.compactMap { rowByPath[$0] }), byExtendingSelection: false)
        refreshPresentation()
    }
}
