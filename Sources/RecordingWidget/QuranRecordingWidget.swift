import ActivityKit
import SwiftUI
import WidgetKit

@main
struct QuranRecordingWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: QuranRecordingAttributes.self) { context in
            HStack(spacing: 12) {
                indicator(context.state)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Quran").font(.headline)
                    Text(context.state.timerStart == nil ? "Recording paused" : "Recording recitation")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                elapsed(context.state).font(.title3.monospacedDigit())
            }
            .padding()
            .widgetURL(URL(string: "productivity-quran://recording"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { indicator(context.state) }
                DynamicIslandExpandedRegion(.trailing) { elapsed(context.state).monospacedDigit() }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.timerStart == nil ? "Quran recording paused" : "Recording Quran recitation")
                }
            } compactLeading: {
                indicator(context.state)
            } compactTrailing: {
                elapsed(context.state).font(.caption2.monospacedDigit())
            } minimal: {
                indicator(context.state)
            }
            .widgetURL(URL(string: "productivity-quran://recording"))
        }
    }

    private func indicator(_ state: QuranRecordingAttributes.ContentState) -> some View {
        Image(systemName: state.timerStart == nil ? "pause.circle.fill" : "mic.fill")
            .foregroundStyle(state.timerStart == nil ? Color.secondary : Color.red)
            .accessibilityLabel(state.timerStart == nil ? "Paused" : "Recording")
    }

    @ViewBuilder
    private func elapsed(_ state: QuranRecordingAttributes.ContentState) -> some View {
        if let start = state.timerStart {
            Text(start, style: .timer)
        } else {
            Text(Duration.seconds(state.elapsed), format: .time(pattern: .minuteSecond))
        }
    }
}
