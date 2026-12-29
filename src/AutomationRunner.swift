import Foundation
import Darwin

final class AutomationCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var task: Process?
    func check() throws { lock.lock(); defer { lock.unlock() }; if cancelled { throw AutomationIssue(L("Cancelled. The original was kept.")) } }
    func attach(_ process: Process) throws { lock.lock(); defer { lock.unlock() }; if cancelled { throw AutomationIssue(L("Cancelled. The original was kept.")) }; task = process }
    func detach() { lock.lock(); task = nil; lock.unlock() }
    func cancel() { lock.lock(); cancelled = true; let running = task; lock.unlock(); if running?.isRunning == true { running?.terminate() } }
}

protocol AutomationEngine {
    func inspect(_ url: URL, cancellation: AutomationCancellation) throws -> RecognizedFile
    func convert(_ file: RecognizedFile, to format: String, staging: URL, cancellation: AutomationCancellation) throws -> URL
}

final class NativeAutomationEngine: AutomationEngine {
    let backend: BackendPaths
    init(backend: BackendPaths) { self.backend = backend }
    func call(_ args: [String], cancellation: AutomationCancellation) throws -> String {
        try cancellation.check()
        let task = Process()
        backend.configure(task, script: "convert.py", arguments: args)
        let stdout = Pipe(), stderr = Pipe(); task.standardOutput = stdout; task.standardError = stderr
        try cancellation.attach(task)
        defer { cancellation.detach() }
        try task.run()
        // Cancellation can arrive between attach and run. Check again after
        // launch and terminate the child before draining its pipes.
        do { try cancellation.check() } catch { if task.isRunning { task.terminate() } }
        let errorCapture = LockedCapture(), group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            while true { let chunk = stderr.fileHandleForReading.availableData; if chunk.isEmpty { break }; errorCapture.append(chunk) }
            group.leave()
        }
        var data = Data()
        while true {
            let chunk = stdout.fileHandleForReading.availableData; if chunk.isEmpty { break }
            data.append(chunk); if data.count > 8 * 1024 * 1024 { data.removeFirst(data.count - 8 * 1024 * 1024) }
        }
        task.waitUntilExit(); group.wait(); try cancellation.check()
        guard task.terminationStatus == 0 else {
            let text = String(data: data, encoding: .utf8) ?? ""
            let events = text.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
            let diagnostic = (events.last?["results"] as? [[String: Any]])?.first?["error"] as? String
            let error = diagnostic.map(ResultMessages.localized) ?? errorCapture.text()
            throw AutomationIssue(error.isEmpty ? L("Conversion failed. The original was kept.") : String(error.suffix(2000)))
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
    func inspect(_ url: URL, cancellation: AutomationCancellation) throws -> RecognizedFile {
        let output = try call(["--inspect", "--", url.path], cancellation: cancellation)
        guard let object = try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any], let files = object["files"] as? [[String: Any]], let file = files.first else { throw AutomationIssue(L("The conversion engine returned an invalid inspection.")) }
        if let error = file["error"] as? String { throw AutomationIssue(ResultMessages.localized(error)) }
        guard let format = file["format"] as? String, let category = file["category"] as? String, let targets = file["targets"] as? [String] else { throw AutomationIssue(L("Could not recognise this file.")) }
        return .init(url: url, format: format, category: category, targets: targets, pages: file["pages"] as? Int)
    }
    func convert(_ file: RecognizedFile, to format: String, staging: URL, cancellation: AutomationCancellation) throws -> URL {
        guard file.targets.contains(format) else {
            let category = FormatCatalog.groups.first { $0.id == file.category }?.title ?? file.category
            throw AutomationIssue(L("Cannot convert %@ to %@. The original was kept.", category, format.uppercased()))
        }
        let text = try call(["--to", format, "--jobs", "1", "--output", staging.path, "--", file.url.path], cancellation: cancellation)
        let events = text.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        guard let event = events.last(where: { $0["event"] as? String == "complete" }), event["success"] as? Int == 1, let results = event["results"] as? [[String: Any]], let path = results.first?["output"] as? String else { throw AutomationIssue(L("The conversion engine did not produce a successful result.")) }
        let folder = URL(fileURLWithPath: path).standardizedFileURL
        guard RulePaths.contains(root: staging.path, path: folder.path) else { throw AutomationIssue(L("The conversion engine returned an output outside its staging folder.")) }
        let children = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        // Companion resources remain in a bundle. A single regular output is
        // published directly, matching manual Convert Here behaviour.
        if children.count == 1, let file = children.first, try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile == true, try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true { return file }
        return folder
    }
}

struct AutomationResult {
    var message: String
    var output: URL?
}

/// The engine validates the format. Track the files it actually handed over
/// through copying, publication and any subsequent original-file action.
private struct RuleOutput: Equatable {
    let root: FileStamp
    let isBundle: Bool
    private var files: [String: FileStamp] = [:]

    init(_ url: URL, expectedExtension: String? = nil, cancellation: AutomationCancellation) throws {
        let invalid = AutomationIssue(L("The conversion engine did not produce a successful result."))
        try cancellation.check()
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw invalid }
        root = FileStamp.from(info)
        isBundle = (info.st_mode & S_IFMT) == S_IFDIR
        if !isBundle {
            if (info.st_mode & S_IFMT) == S_IFLNK { throw AutomationIssue(L("Symbolic-link outputs cannot be published.")) }
            guard (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1, root.size > 0,
                  expectedExtension == nil || url.pathExtension.lowercased() == expectedExtension else { throw invalid }
            return
        }
        var failed = false
        guard let entries = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [],
            errorHandler: { _, _ in failed = true; return false }) else { throw invalid }
        var matched = false, count = 0
        for case let item as URL in entries {
            try cancellation.check()
            count += 1
            guard count <= 40000, lstat(item.path, &info) == 0 else { throw invalid }
            if (info.st_mode & S_IFMT) == S_IFDIR { continue }
            guard (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1 else { throw invalid }
            let key = item.pathComponents.suffix(entries.level).joined(separator: "/")
            guard files.updateValue(FileStamp.from(info), forKey: key) == nil else { throw invalid }
            if item.pathExtension.lowercased() == expectedExtension {
                guard info.st_size > 0 else { throw invalid }
                matched = true
            } else if expectedExtension == nil && info.st_size > 0 { matched = true }
        }
        guard !failed, matched else { throw invalid }
    }

    func isCopy(of source: RuleOutput) -> Bool {
        guard isBundle == source.isBundle else { return false }
        if !isBundle { return root.size == source.root.size }
        return files.count == source.files.count && files.allSatisfy { source.files[$0.key]?.size == $0.value.size }
    }
}

final class AutomationPipeline {
    let engine: any AutomationEngine
    let scratch: URL
    let trash: (URL) throws -> Void
    private let copyArchive: (URL, URL) throws -> Void
    init(engine: any AutomationEngine, scratch: URL,
         copyArchive: @escaping (URL, URL) throws -> Void = FileManager.default.copyItem(at:to:),
         trash: @escaping (URL) throws -> Void = { url in try FileManager.default.trashItem(at: url, resultingItemURL: nil) }) {
        self.engine = engine; self.scratch = scratch; self.copyArchive = copyArchive; self.trash = trash
    }
    func preview(_ url: URL, rule: WatchRule, cancellation: AutomationCancellation) throws -> String {
        try previewPlan(url, rule: rule, cancellation: cancellation).details
    }
    // A nil summary means the file does not match. Never interpret localized text or paths as control flow.
    func previewPlan(_ url: URL, rule: WatchRule, cancellation: AutomationCancellation) throws -> (details: String, matchSummary: String?) {
        try cancellation.check()
        guard RulePaths.contains(root: rule.inputFolder, path: url.path) else { throw AutomationIssue(L("Choose a test file inside this rule’s inbox.")) }
        guard rule.recursive || RulePaths.canonical(url.deletingLastPathComponent().path) == RulePaths.canonical(rule.inputFolder) else { throw AutomationIssue(L("This file is in a subfolder. Turn on Include subfolders in Arrival Options, or preview a file directly in the inbox.")) }
        guard RulePaths.eligible(url) else { throw AutomationIssue(L("Hidden, temporary and linked files are skipped by folder watching. Choose an ordinary inbox file to preview.")) }
        var ancestor = url.deletingLastPathComponent()
        for _ in 0..<128 {
            let properties = try ancestor.resourceValues(forKeys: [.isPackageKey, .isSymbolicLinkKey])
            guard properties.isSymbolicLink != true else { throw AutomationIssue(L("Files inside linked folders are skipped by watching. Choose an ordinary inbox file.")) }
            if RulePaths.canonical(ancestor.path) == RulePaths.canonical(rule.inputFolder) { break }
            guard !ancestor.lastPathComponent.hasPrefix("."), properties.isPackage != true else { throw AutomationIssue(L("Files inside hidden folders or packages are skipped by watching. Choose an ordinary inbox file.")) }
            let parent = ancestor.deletingLastPathComponent(); if parent == ancestor { break }; ancestor = parent
        }
        let stamp = try FileStamp.read(url)
        let file = try engine.inspect(url, cancellation: cancellation)
        try cancellation.check()
        guard try FileStamp.read(url) == stamp else { throw AutomationIssue(L("The test file changed during recognition. Test it again. No files changed.")) }
        let category = FormatCatalog.groups.first { $0.id == file.category }?.title ?? file.category
        let detected = L("Detected: %@ (%@)", file.format.uppercased(), category)
        let source = L("Source: %@", url.path)
        guard rule.matches(file) else {
            return ([L("No match for this rule."), detected, source, L("No files changed.")].joined(separator: "\n"), nil)
        }
        try validateOriginalActions(file, rule: rule)
        var name = url.deletingPathExtension().lastPathComponent, format = file.format
        var targets = Set(file.targets)
        var pageImages: Int?
        for step in rule.steps {
            if step.kind == .convert {
                if pageImages != nil {
                    throw AutomationIssue(L("A companion-file bundle cannot feed another conversion block. Keep one conversion block for this file."))
                }
                if format == "pdf", ["png", "jpg", "jpeg"].contains(step.value), let pages = file.pages, pages > 1 {
                    pageImages = pages
                }
                guard targets.contains(step.value) else { throw AutomationIssue(L("This file cannot convert from %@ to %@. No files changed.", format.uppercased(), step.value.uppercased())) }
                format = step.value
                targets = FormatCatalog.targets(after: format, hasAudio: !targets.isDisjoint(with: FormatCatalog.audioFormats))
            }
            else { name = try RuleNaming.render(step.value, name: name, format: format) }
        }
        let original: String
        switch rule.originalPolicy {
        case .keep: original = L("Keep the original in its inbox.")
        case .archive: original = L("Move the original to archive: %@", rule.archiveFolder)
        case .trash: original = L("Send the original to Trash (recoverable in Finder).")
        }
        let planned = pageImages.map { L("Planned folder: %@ · %ld page images", name + "-" + format, $0) }
            ?? L("Planned output: %@.%@", name, FormatCatalog.outputExtension(format))
        let lines = [
            L("Matches rule: %@", rule.name), detected, source, planned,
            L("Save in: %@", rule.destination), L("After success: %@", original), "",
            L("Existing names get a numbered suffix. Companion files may use one folder."),
            L("This preview recognises the file and checks the plan; it does not run a conversion."),
            L("No files changed.")
        ]
        return (lines.joined(separator: "\n"), detected + "\n" + planned)

    }
    func run(_ url: URL, rule: WatchRule, roots: [String], cancellation: AutomationCancellation, recognized: (RecognizedFile, FileStamp)? = nil) throws -> AutomationResult {
        try cancellation.check(); try rule.validate(roots: roots)
        let originalStamp = try FileStamp.read(url)
        guard RulePaths.contains(root: rule.inputFolder, path: url.path) else { throw AutomationIssue(L("The file is outside this rule's input folder.")) }
        if let recognized { guard recognized.1 == originalStamp, recognized.0.url == url else { throw AutomationIssue(L("The original changed after recognition. It was kept.")) } }
        let original = try recognized?.0 ?? engine.inspect(url, cancellation: cancellation)
        guard rule.matches(original) else { return .init(message: L("No matching conditions"), output: nil) }
        try validateOriginalActions(original, rule: rule)
        let digest = rule.originalPolicy == .keep ? nil : try RulePaths.digest(url, checkpoint: cancellation.check)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let stage = scratch.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: stage) }
        var payload = url, current = original, name = url.deletingPathExtension().lastPathComponent, format = original.format
        for (index, step) in rule.steps.enumerated() {
            try cancellation.check()
            switch step.kind {
            case .rename: name = try RuleNaming.render(step.value, name: name, format: format)
            case .convert:
                if payload != url {
                    guard (try? FileStamp.read(payload)) != nil else { throw AutomationIssue(L("A companion-file bundle cannot feed another conversion block. Keep one conversion block for this file.")) }
                    current = try engine.inspect(payload, cancellation: cancellation)
                }
                let work = stage.appendingPathComponent("step-\(index)")
                payload = try engine.convert(current, to: step.value, staging: work, cancellation: cancellation)
                guard RulePaths.contains(root: work.path, path: payload.path) else { throw AutomationIssue(L("The conversion engine returned an output outside its staging folder.")) }
                format = step.value
            }
        }
        _ = try RuleNaming.render(name, name: name, format: format)
        try cancellation.check()
        guard try FileStamp.read(url) == originalStamp else { throw AutomationIssue(L("The original changed during conversion. No result was published; the original was kept.")) }
        let destination = try RulePaths.directory(rule.destination)
        guard !roots.contains(where: { RulePaths.contains(root: $0, path: destination.path) }) else { throw AutomationIssue(L("The output folder moved inside a watched inbox. The original was kept.")) }
        let ext = FormatCatalog.outputExtension(format)
        let staged = try RuleOutput(payload, expectedExtension: payload == url ? nil : ext, cancellation: cancellation)
        let changed = AutomationIssue(L("The output changed while it was being saved. Check the destination folder."))
        var copied: RuleOutput?
        let result = try RulePaths.publish(payload, into: destination, name: name + (staged.isBundle ? "-" + format : "." + ext)) { temporary in
            try cancellation.check()
            let snapshot = try RuleOutput(temporary, cancellation: cancellation)
            guard snapshot.isCopy(of: staged), try RuleOutput(payload, cancellation: cancellation) == staged else { throw changed }
            if payload == url, let digest {
                // A rename-only rule may send the only other copy to Trash.
                guard try RulePaths.digest(temporary, checkpoint: cancellation.check) == digest else { throw changed }
            }
            copied = snapshot
            guard try FileStamp.read(url) == originalStamp else { throw AutomationIssue(L("The original changed during publication. It was kept.")) }
        }
        var intact = true
        func verifyPublishedOutput() throws {
            let snapshot = try? RuleOutput(result, cancellation: cancellation)
            try cancellation.check()
            guard let copied, snapshot == copied else { intact = false; throw changed }
        }
        do {
            try verifyPublishedOutput()
            if let digest {
                guard try FileStamp.read(url) == originalStamp, try RulePaths.digest(url, checkpoint: cancellation.check) == digest else { throw AutomationIssue(L("The original changed. The output is ready; the original was kept.")) }
                try finishOriginal(url, stamp: originalStamp, digest: digest, rule: rule, roots: roots, cancellation: cancellation, verifyOutput: verifyPublishedOutput)
            }
            let message = rule.originalPolicy == .keep ? L("Finished · original kept") : rule.originalPolicy == .archive ? L("Finished · original archived") : L("Finished · original sent to Trash")
            return .init(message: message, output: result)
        } catch {
            guard intact else { return .init(message: error.localizedDescription, output: nil) }
            return .init(message: L("Output ready · ") + error.localizedDescription, output: result)
        }
    }
    private func validateOriginalActions(_ file: RecognizedFile, rule: WatchRule) throws {
        if file.category == "pdf", rule.originalPolicy != .keep {
            throw AutomationIssue(L("Keep the original PDF so you can check every exported page."))
        }
        if rule.originalPolicy != .keep && ["geo", "document"].contains(file.category) { throw AutomationIssue(L("Geospatial and document originals may have companion files. Use Keep original for this category.")) }
        if ["geo", "document"].contains(file.category) && !rule.steps.contains(where: { $0.kind == .convert }) { throw AutomationIssue(L("Add a conversion block for documents and geospatial files so companion resources are preserved.")) }
    }
    private func finishOriginal(_ source: URL, stamp: FileStamp, digest: Data, rule: WatchRule, roots: [String], cancellation: AutomationCancellation, verifyOutput: () throws -> Void) throws {
        try cancellation.check()
        let fm = FileManager.default
        // Quarantine on the same filesystem gives the final identity check an
        // exclusive path. A replacement at the old source name cannot be
        // accidentally trashed or removed. Hidden staging is ignored by watches.
        let directory = source.deletingLastPathComponent().appendingPathComponent(".ultraconvert-original-" + UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let held = directory.appendingPathComponent(source.lastPathComponent)
        defer { if (try? fm.contentsOfDirectory(atPath: directory.path).isEmpty) == true { try? fm.removeItem(at: directory) } }
        guard renamex_np(source.path, held.path, UInt32(RENAME_EXCL)) == 0 else { throw AutomationIssue(L("Could not move the original safely. It was kept.")) }
        do {
            try cancellation.check()
            guard try FileStamp.read(held) == stamp, try RulePaths.digest(held, checkpoint: cancellation.check) == digest else { throw AutomationIssue(L("The original changed before its final action.")) }
            try cancellation.check()
            if rule.originalPolicy == .trash {
                try verifyOutput()
                try trash(held)
            }
            else {
                let archive = try RulePaths.directory(rule.archiveFolder)
                guard !roots.contains(where: { RulePaths.contains(root: $0, path: archive.path) }) else { throw AutomationIssue(L("The archive folder moved inside a watched inbox.")) }
                // Verify the destination bytes before making an archive visible.
                // A second read of the source cannot detect a corrupt copy.
                let verificationError = AutomationIssue(L("The archive copy could not be verified."))
                var verified: FileStamp?
                let archived = try RulePaths.publish(held, into: archive, name: source.lastPathComponent, copy: copyArchive) { temporary in
                    try cancellation.check()
                    guard let copied = try? FileStamp.read(temporary), copied.size == stamp.size else { throw verificationError }
                    let copiedDigest = try? RulePaths.digest(temporary, checkpoint: cancellation.check)
                    try cancellation.check()
                    guard copiedDigest == digest, (try? FileStamp.read(temporary)) == copied else { throw verificationError }
                    guard try FileStamp.read(held) == stamp else { throw AutomationIssue(L("The original changed during archive copying.")) }
                    try verifyOutput()
                    verified = copied
                }
                try cancellation.check()
                guard try FileStamp.read(held) == stamp, try RulePaths.digest(held, checkpoint: cancellation.check) == digest else { throw AutomationIssue(L("The original changed before archive removal.")) }
                guard let verified, (try? FileStamp.read(archived)) == verified else { throw verificationError }
                try cancellation.check()
                try verifyOutput()
                try fm.removeItem(at: held)
            }
        } catch {
            if fm.fileExists(atPath: held.path) {
                if renamex_np(held.path, source.path, UInt32(RENAME_EXCL)) != 0 {
                    throw AutomationIssue(L("%@ The original is preserved at %@; a file already occupies its former name.", error.localizedDescription, held.path))
                }
                throw AutomationIssue(L("%@ The original was restored to the inbox.", error.localizedDescription))
            }
            throw error
        }
    }

}
