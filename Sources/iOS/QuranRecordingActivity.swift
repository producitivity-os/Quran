@preconcurrency import ActivityKit
import Foundation

@MainActor
final class QuranRecordingActivity {
    private var activity: Activity<QuranRecordingAttributes>?
    private var updateTask: Task<Void, Never>?

    func clearPreviousActivities() async {
        for activity in Activity<QuranRecordingAttributes>.activities where activity.id != self.activity?.id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    func update(phase: RecordingPhase, elapsed: TimeInterval) {
        let content = ActivityContent(
            state: QuranRecordingAttributes.ContentState(
                timerStart: phase == .recording ? .now.addingTimeInterval(-elapsed) : nil,
                elapsed: elapsed
            ),
            staleDate: nil
        )
        switch phase {
        case .recording, .paused:
            if let activity {
                let previous = updateTask
                updateTask = Task {
                    await previous?.value
                    await activity.update(content)
                }
            } else if phase == .recording, ActivityAuthorizationInfo().areActivitiesEnabled {
                activity = try? Activity.request(attributes: QuranRecordingAttributes(), content: content)
            }
        default:
            guard let activity else { return }
            self.activity = nil
            let previous = updateTask
            updateTask = Task {
                await previous?.value
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
