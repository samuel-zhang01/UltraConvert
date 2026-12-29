import AppKit

/// Finder opens one or more windows for a selection. Limit the number of
/// containing folders, keeping every available item in each chosen folder.
enum FinderSelection {
    static let folderLimit = 8

    struct Plan {
        let urls: [URL]
        let hasUnavailableItems: Bool
        let omittedFolders: Bool

        func feedback(reports: Bool = false) -> String? {
            guard !urls.isEmpty else {
                return L("These items are unavailable. Check their location and access permissions.")
            }
            var notes: [String] = []
            if hasUnavailableItems { notes.append(L("Some items are missing or inaccessible.")) }
            if omittedFolders {
                notes.append(reports
                    ? L("Showing up to %ld folders. Use the report paths to find the rest.", folderLimit)
                    : L("Showing up to %ld folders. Right-click a smaller selection in the queue to see the rest.", folderLimit))
            }
            return notes.isEmpty ? nil : notes.joined(separator: " ")
        }
    }

    static func plan(_ urls: [URL], exists: (String) -> Bool) -> Plan {
        var seen = Set<String>(), folders = Set<String>(), selected: [URL] = []
        var unavailable = false, limited = false
        for url in urls {
            guard url.isFileURL, (url.host ?? "").isEmpty || url.host == "localhost",
                  !url.path(percentEncoded: true).contains("%00") else {
                unavailable = true
                continue
            }
            let file = url.standardizedFileURL
            let path = file.path
            guard seen.insert(path).inserted else { continue }
            let folder = file.deletingLastPathComponent().path
            if folders.count == folderLimit && !folders.contains(folder) {
                // Later items can still belong to a folder already selected.
                limited = true
                continue
            }
            guard exists(path) else { unavailable = true; continue }
            folders.insert(folder)
            selected.append(file)
        }
        return Plan(urls: selected, hasUnavailableItems: unavailable, omittedFolders: limited)
    }

    static func reveal(_ urls: [URL], reports: Bool = false, feedback: @escaping @MainActor (String) -> Void) {
        // Even a single lookup on a disconnected volume can stall AppKit.
        DispatchQueue.global(qos: .userInitiated).async {
            let selection = plan(urls, exists: FileManager.default.fileExists(atPath:))
            DispatchQueue.main.async {
                if let message = selection.feedback(reports: reports) { feedback(message) }
                if !selection.urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(selection.urls) }
            }
        }
    }
}
