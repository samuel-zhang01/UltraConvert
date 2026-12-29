import ActivityKit
import SwiftUI
import WidgetKit

@main
struct QueueWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: QueueAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.largeTitle).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("UltraConvert").font(.headline)
                        Spacer()
                        progressLabel(context)
                    }
                    ProgressView(value: Double(context.state.percent), total: 100)
                }
            }.padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("UltraConvert", systemImage: "arrow.triangle.2.circlepath")
                }
                DynamicIslandExpandedRegion(.trailing) { progressLabel(context) }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(value: Double(context.state.percent), total: 100)
                }
            } compactLeading: {
                Image(systemName: "arrow.triangle.2.circlepath")
            } compactTrailing: {
                progressLabel(context)
            } minimal: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .accessibilityLabel("UltraConvert")
                    .accessibilityValue("\(context.state.percent)%")
            }
        }
    }

    private func progressLabel(_ context: ActivityViewContext<QueueAttributes>) -> some View {
        let text = context.attributes.total > 1 && context.attributes.total < 100
            ? "\(context.state.processed)/\(context.attributes.total)" : "\(context.state.percent)%"
        return Text(verbatim: text).monospacedDigit().lineLimit(1)
    }
}
