import Foundation

/// An engine invocation may outlive the files displayed during review. Carry
/// the reviewed identities separately from the format plan, including failures.
/// The temporary folder is private even when the user's default umask is not.
struct BatchReview {
    let folder: URL
    var planURL: URL { folder.appendingPathComponent("plan.json") }
    var reviewURL: URL { folder.appendingPathComponent("review.json") }

    init(files: [String], infos: [[String: Any]], formats: [String: String]) throws {
        guard !files.isEmpty, files.count == infos.count, files.count <= 1000 else { throw ReviewError.invalid }
        let rows: [[String: Any]] = try zip(files, infos).map { path, info in
            guard info["path"] as? String == path, path.hasPrefix("/") else { throw ReviewError.invalid }
            if let error = info["error"] as? String {
                return ["path": path, "fingerprint": NSNull(), "error": error]
            }
            guard info["error"] is NSNull, let version = info["fingerprint"] as? [Int64], version.count == 4,
                  let category = info["category"] as? String, let target = formats[category],
                  (info["targets"] as? [String])?.contains(target) == true else { throw ReviewError.invalid }
            var row: [String: Any] = ["path": path, "fingerprint": version]
            if let companions = info["companions"] as? [String: Any] { row["companions"] = companions }
            return row
        }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ultraconvert-batch-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            try JSONSerialization.data(withJSONObject: formats).write(to: planURL, options: .withoutOverwriting)
            try JSONSerialization.data(withJSONObject: rows).write(to: reviewURL, options: .withoutOverwriting)
        } catch {
            remove()
            throw error
        }
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    enum ReviewError: LocalizedError {
        case invalid
        var errorDescription: String? { L("The reviewed file list does not match this selection. Add the files again.") }
    }
}

/// Each engine message is exactly one UTF-8 line. Scan only incoming bytes,
/// even when the inspection of a large batch takes thousands of pipe reads.
/// Discard an oversized line up to its newline, never parse a partial suffix.
struct EngineMessages {
    let limit: Int
    private var partial = Data()
    private var discarding = false
    private(set) var overflow = false

    init(limit: Int = 32 * 1024 * 1024) { self.limit = limit }

    mutating func read(_ chunk: Data, consume: ([String: Any]) -> Void) {
        var cursor = chunk.startIndex
        while cursor < chunk.endIndex {
            let newline = chunk[cursor...].firstIndex(of: 10)
            let end = newline ?? chunk.endIndex
            if !discarding {
                if end - cursor > limit - partial.count {
                    overflow = true
                    discarding = true
                    partial = Data()
                } else {
                    partial.append(chunk[cursor..<end])
                }
            }
            guard let newline else { break }
            if !discarding, !partial.isEmpty,
               let object = try? JSONSerialization.jsonObject(with: partial) as? [String: Any] {
                consume(object)
            }
            partial.removeAll(keepingCapacity: partial.count <= 65_536)
            discarding = false
            cursor = newline + 1
        }
    }
}
