#if canImport(ActivityKit) && compiler(>=6.4)
import ActivityKit

/// Shared with the widget extension. File names, paths and diagnostics never
/// cross the process boundary.
@available(macOS 27.3, *)
struct QueueAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let processed: Int
        let percent: Int
    }
    let total: Int
}
#endif
