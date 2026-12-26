import ActivityKit
import Foundation

struct QuranRecordingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var timerStart: Date?
        var elapsed: TimeInterval
    }
}
