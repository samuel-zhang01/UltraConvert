import AppKit
#if canImport(ActivityKit) && compiler(>=6.4)
import ActivityKit
#endif

/// A bounded, filename-free summary. For a single encode use FFmpeg's
/// fractional progress, for batches count finished rows (including failures).
struct QueueProgress: Equatable {
    let total: Int
    let processed: Int
    let percent: Int

    init(total: Int, processed: Int = 0, fraction: Double = 0) {
        self.total = max(1, min(1000, total))
        self.processed = max(0, min(processed, self.total))
        if self.processed == self.total {
            percent = 100
        } else if self.total == 1 && fraction.isFinite {
            percent = Int(max(0, min(fraction, 0.99)) * 100)
        } else {
            percent = 100 * self.processed / self.total
        }
    }

    var compact: String {
        if total == 1 { return percent > 0 ? "\(percent)%" : "" }
        return total < 100 ? "\(processed)/\(total)" : "\(percent)%"
    }
    var label: String {
        if total > 1 { return L("%ld of %ld files processed", processed, total) }
        return percent == 0 ? L("Converting…") : L("Converting · %ld%%", percent)
    }
}

/// Keep short jobs quiet. Progress events drive updates, with one trailing
/// refresh per interval. There is no polling or background timer when idle.
final class QueuePresenter {
    private(set) var current: QueueProgress?
    private(set) var usesActivity = false
    private var refresh: DispatchWorkItem?
    private var push: ((QueueProgress) -> Void)?
    private var finish: (() -> Void)?
    private var notify: (() -> Void)?
    private var visible = false
    private var generation = 0

    func start(total: Int, notify: @escaping () -> Void) {
        stop()
        self.notify = notify
        current = QueueProgress(total: total)
        schedule(after: 1.2)
    }

    func advance(processed: Int = 0, fraction: Double = 0) {
        guard let current else { return }
        let next = QueueProgress(total: current.total, processed: processed, fraction: fraction)
        guard next != current, next.processed >= current.processed, next.percent >= current.percent else { return }
        self.current = next
        if refresh == nil { schedule(after: usesActivity ? 1.5 : 0.4) }
    }

    var menuProgress: QueueProgress? { visible && !usesActivity ? current : nil }

    func stop() {
        generation &+= 1
        refresh?.cancel()
        refresh = nil
        current = nil
        finish?()
        finish = nil
        push = nil
        let clearMenu = visible && !usesActivity
        visible = false
        usesActivity = false
        if clearMenu { notify?() }
        notify = nil
    }

    private func schedule(after delay: Double) {
        let token = generation
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.generation == token, let state = self.current else { return }
            self.refresh = nil
            if !self.visible {
                self.visible = true
                self.startActivity(state)
            } else if let push = self.push {
                // A dismissed activity should stay dismissed for this batch.
                push(state)
            }
            if !self.usesActivity { self.notify?() }
        }
        refresh = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func startActivity(_ state: QueueProgress) {
        #if canImport(ActivityKit) && compiler(>=6.4)
        guard #available(macOS 27.3, *),
              Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool == true,
              NSApp.isActive, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        typealias Live = Activity<QueueAttributes>
        func content(_ progress: QueueProgress) -> ActivityContent<QueueAttributes.ContentState> {
            ActivityContent(state: .init(processed: progress.processed, percent: progress.percent),
                            staleDate: Date().addingTimeInterval(300))
        }
        do {
            let activity = try Live.request(attributes: .init(total: state.total), content: content(state), pushType: nil)
            usesActivity = true
            var last: Task<Void, Never>?
            push = { next in
                guard activity.activityState == .active || activity.activityState == .stale else { return }
                let update = content(next)
                last?.cancel()
                last = Task {
                    guard !Task.isCancelled else { return }
                    await activity.update(update)
                }
            }
            finish = {
                let pending = last
                pending?.cancel()
                Task {
                    await pending?.value
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
        } catch {
            // Authorization, unavailable presentations and simultaneous
            // activities are system decisions. The menu item still works.
            usesActivity = false
        }
        #endif
    }
}
