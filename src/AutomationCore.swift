import Foundation
import CryptoKit
import Darwin

struct AutomationIssue: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

enum MatchField: String, Codable, CaseIterable {
    case format, category, nameContains, namePrefix, nameSuffix
    var title: String {
        switch self {
        case .format: return L("Detected format is")
        case .category: return L("File category is")
        case .nameContains: return L("Name contains")
        case .namePrefix: return L("Name starts with")
        case .nameSuffix: return L("Name ends with")
        }
    }
}
struct RuleCondition: Codable, Equatable {
    var field: MatchField = .format
    var value = "mp3"
    func matches(_ file: RecognizedFile) -> Bool {
        let value = value.lowercased()
        let name = file.url.lastPathComponent.lowercased()
        switch field {
        case .format:
            return FormatCatalog.sameFormat(file.format.lowercased(), value)
        case .category: return file.category.lowercased() == value
        case .nameContains: return name.contains(value)
        case .namePrefix: return name.hasPrefix(value)
        case .nameSuffix: return name.hasSuffix(value)
        }
    }
}
enum StepKind: String, Codable, CaseIterable { case convert, rename }
struct RuleStep: Codable, Equatable {
    var kind: StepKind = .convert
    var value = "mp3"
}
enum OriginalPolicy: String, Codable, CaseIterable { case keep, archive, trash }
struct WatchRule: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = L("New folder rule")
    var enabled = false
    var inputFolder = ""
    var recursive = false
    var settleSeconds: Double = 3
    var matchAll = true
    var conditions = [RuleCondition()]
    var steps = [RuleStep()]
    var destination = ""
    var originalPolicy: OriginalPolicy = .keep
    var archiveFolder = ""
    var acknowledgedRemoval = false
    // A missing field decodes as nil on rules saved before PDF/TXT support.
    // Do not expand an existing watcher's scope on upgrade or unrelated edits.
    var includesPDFAndText: Bool? = true

    func matches(_ file: RecognizedFile) -> Bool {
        if includesPDFAndText != true, ["pdf", "txt"].contains(file.format.lowercased()) {
            guard conditions.contains(where: {
                ($0.field == .format || ($0.field == .category && file.category == "pdf")) && $0.matches(file)
            }) else { return false }
        }
        return matchAll ? conditions.allSatisfy { $0.matches(file) } : conditions.contains { $0.matches(file) }
    }
    func validate(roots: [String]) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 100 else { throw AutomationIssue(L("Give the rule a name of up to 100 characters.")) }
        guard inputFolder.hasPrefix("/"), destination.hasPrefix("/") else { throw AutomationIssue(L("Choose an input folder and an output folder.")) }
        guard settleSeconds.isFinite, (2...120).contains(settleSeconds) else { throw AutomationIssue(L("Wait time must be between 2 and 120 seconds.")) }
        guard (1...12).contains(conditions.count), (1...8).contains(steps.count) else { throw AutomationIssue(L("Use 1–12 conditions and 1–8 action blocks.")) }
        for condition in conditions {
            guard !condition.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, condition.value.count <= 200 else { throw AutomationIssue(L("Fill in every condition (up to 200 characters).")) }
            if condition.field == .format && !FormatCatalog.all.contains(condition.value.lowercased()) { throw AutomationIssue(L("Choose a supported input format.")) }
            if condition.field == .category && !FormatCatalog.groups.contains(where: { $0.id == condition.value.lowercased() }) { throw AutomationIssue(L("Choose a supported file category.")) }
        }
        // Once a conversion establishes a format, incompatible later blocks
        // can be rejected before enabling the watcher rather than on every file.
        var previousFormat = matchAll ? conditions.first(where: { $0.field == .format })?.value.lowercased() : nil
        var audioPossible = previousFormat != "gif"
        for step in steps {
            if step.kind == .convert {
                guard FormatCatalog.all.contains(step.value) else { throw AutomationIssue(L("Choose a supported conversion format.")) }
                if let previousFormat {
                    let targets = FormatCatalog.targets(after: previousFormat, hasAudio: audioPossible)
                    guard targets.contains(step.value) else { throw AutomationIssue(L("A Convert block cannot go from %@ to %@. Change or remove that block, then preview a file.", previousFormat.uppercased(), step.value.uppercased())) }
                }
                if step.value == "gif" { audioPossible = false }
                previousFormat = step.value
            } else { _ = try RuleNaming.render(step.value, name: "Example", format: "mp3", date: Date(timeIntervalSince1970: 0)) }
        }
        let outputs = [destination] + (originalPolicy == .archive ? [archiveFolder] : [])
        for output in outputs {
            guard output.hasPrefix("/") else { throw AutomationIssue(L("Choose an archive folder.")) }
            guard !roots.contains(where: { RulePaths.contains(root: $0, path: output) }) else { throw AutomationIssue(L("Output and archive folders must be outside every enabled watch folder to prevent conversion loops.")) }
            _ = try RulePaths.directory(output)
        }
        _ = try RulePaths.directory(inputFolder)
        if originalPolicy != .keep && !acknowledgedRemoval { throw AutomationIssue(L("Confirm that this rule can move originals after success.")) }
    }
}

struct RecognizedFile {
    let url: URL
    let format: String
    let category: String
    let targets: [String]
    var pages: Int? = nil
}
struct FileStamp: Codable, Equatable {
    let device: UInt64
    let inode: UInt64
    let size: Int64
    let modifiedSeconds: Int64
    let modifiedNanos: Int64
    static func read(_ url: URL) throws -> FileStamp {
        var info = stat()
        guard lstat(url.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1 else { throw AutomationIssue(L("Only ordinary files with one link can be automated. Symlinks and hard links are skipped.")) }
        return from(info)
    }
    static func from(_ info: stat) -> FileStamp {
        // Darwin's signed dev_t can carry the high bit on mounted volumes.
        .init(device: UInt64(UInt32(bitPattern: info.st_dev)), inode: UInt64(info.st_ino), size: info.st_size, modifiedSeconds: Int64(info.st_mtimespec.tv_sec), modifiedNanos: Int64(info.st_mtimespec.tv_nsec))
    }
}
enum RulePaths {
    static func canonical(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path }
    static func contains(root: String, path: String) -> Bool {
        let root = canonical(root), path = canonical(path)
        if root == "/" || path == root || path.hasPrefix(root + "/") { return true }
        // On case-insensitive volumes or macOS firmlinks, different textual
        // paths can identify the same directory. Compare ancestor identities.
        var rootInfo = stat()
        guard stat(root, &rootInfo) == 0 else { return false }
        var candidate = URL(fileURLWithPath: path)
        for _ in 0..<128 {
            var info = stat()
            if stat(candidate.path, &info) == 0, info.st_dev == rootInfo.st_dev, info.st_ino == rootInfo.st_ino { return true }
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path { break }; candidate = parent
        }
        return false
    }
    static func directory(_ path: String) throws -> URL {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw AutomationIssue(L("Choose an existing ordinary folder: %@.", url.lastPathComponent)) }
        return url.resolvingSymlinksInPath()
    }
    static func eligibleStamp(_ url: URL) -> FileStamp? {
        guard !url.lastPathComponent.hasPrefix("."), !["part", "partial", "download", "crdownload", "tmp"].contains(url.pathExtension.lowercased()) else { return nil }
        return try? FileStamp.read(url)
    }
    static func eligible(_ url: URL) -> Bool { eligibleStamp(url) != nil }
    static func digest(_ url: URL, checkpoint: () throws -> Void = {}) throws -> Data {
        try checkpoint()
        let before = try FileStamp.read(url)
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw AutomationIssue(L("Could not read the original safely.")) }
        var opened = stat()
        guard fstat(fd, &opened) == 0, FileStamp.from(opened) == before else { close(fd); throw AutomationIssue(L("The file changed before it could be opened safely.")) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            hash.update(data: chunk)
            try checkpoint()
        }
        guard try FileStamp.read(url) == before else { throw AutomationIssue(L("The original changed while being checked. It was kept.")) }
        try checkpoint()
        return Data(hash.finalize())
    }
    static func publish(_ payload: URL, into folder: URL, name: String,
                        copy: (URL, URL) throws -> Void = FileManager.default.copyItem(at:to:),
                        beforeCommit: (URL) throws -> Void) throws -> URL {
        let fm = FileManager.default
        // Complete the copy before reserving a final visible name. renamex_np
        // with RENAME_EXCL guarantees an existing destination cannot be replaced.
        let temporary = folder.appendingPathComponent(".ultraconvert-" + UUID().uuidString)
        try copy(payload, temporary)
        defer { try? fm.removeItem(at: temporary) }
        try beforeCommit(temporary)
        let base = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
        let ext = URL(fileURLWithPath: name).pathExtension
        for suffix in 0..<10000 {
            let candidate = folder.appendingPathComponent(suffix == 0 ? name : base + " (\(suffix))" + (ext.isEmpty ? "" : "." + ext))
            if renamex_np(temporary.path, candidate.path, UInt32(RENAME_EXCL)) == 0 { return candidate }
            guard errno == EEXIST else { throw AutomationIssue(L("Could not publish the output: ") + String(cString: strerror(errno))) }
        }
        throw AutomationIssue(L("Too many output-name collisions. Choose another destination."))
    }
}
enum RuleNaming {
    static func render(_ template: String, name: String, format: String, date: Date = Date()) throws -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd"
        var result = template.replacingOccurrences(of: "{name}", with: name).replacingOccurrences(of: "{format}", with: format).replacingOccurrences(of: "{date}", with: formatter.string(from: date))
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty, result != ".", result != "..", !result.hasPrefix("."), result.utf8.count <= 180, !result.contains(where: { "/\\:\0\n\r{}".contains($0) }) else { throw AutomationIssue(L("Use a plain filename up to 180 bytes. Tokens: {name}, {format}, {date}. No folders or unknown tokens.")) }
        return result
    }
}
struct AutomationDocument: Codable {
    var schema = 1
    var rules: [WatchRule] = []
}
struct AutomationActivity: Codable {
    var date = Date()
    var rule: String
    var file: String
    var message: String
    var output: String?
}

final class AutomationStore {
    let directory: URL
    init(support: URL) throws {
        directory = support.appendingPathComponent("Automation")
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw AutomationIssue(L("Automation storage must not be a symbolic link.")) }
    }
    func load() throws -> [WatchRule] {
        guard FileManager.default.fileExists(atPath: url("rules.json").path) else { return [] }
        let data = try read("rules.json", limit: 1024 * 1024)
        let document = try JSONDecoder().decode(AutomationDocument.self, from: data)
        guard document.schema == 1, document.rules.count <= 32, Set(document.rules.map(\.id)).count == document.rules.count, document.rules.allSatisfy({ $0.conditions.count <= 12 && $0.steps.count <= 8 }) else { throw AutomationIssue(L("The folder rules file is invalid. Restore it before enabling automation.")) }
        return document.rules
    }
    func save(_ rules: [WatchRule]) throws {
        guard rules.count <= 32, Set(rules.map(\.id)).count == rules.count, rules.allSatisfy({ $0.conditions.count <= 12 && $0.steps.count <= 8 }) else { throw AutomationIssue(L("Use up to 32 rules with unique identifiers, 12 conditions and 8 actions per rule, including drafts.")) }
        let data = try JSONEncoder().encode(AutomationDocument(rules: rules))
        guard data.count <= 1024 * 1024 else { throw AutomationIssue(L("The rules exceed the 1 MB storage limit. Shorten draft values before saving.")) }
        try write(data, "rules.json")
    }
    func url(_ name: String) -> URL { directory.appendingPathComponent(name) }
    func read(_ name: String, limit: Int) throws -> Data {
        let file = url(name)
        let stamp = try FileStamp.read(file)
        guard stamp.size <= limit else { throw AutomationIssue(L("The automation data file exceeds its size limit.")) }
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw AutomationIssue(L("Could not read automation storage safely.")) }
        var opened = stat()
        guard fstat(fd, &opened) == 0, FileStamp.from(opened) == stamp else { close(fd); throw AutomationIssue(L("Automation storage changed while opening.")) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true); defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount: min(65536, limit + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk); guard data.count <= limit else { throw AutomationIssue(L("Automation storage exceeded its size limit while reading.")) }
        }
        guard try FileStamp.read(file) == stamp else { throw AutomationIssue(L("Automation storage changed while reading.")) }
        return data
    }
    func write(_ data: Data, _ name: String) throws {
        let file = url(name)
        if FileManager.default.fileExists(atPath: file.path) { _ = try FileStamp.read(file) }
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
