import SwiftUI

struct RecordingDecisionControls: View {
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        VStack(spacing: 8) {
            Text("Save recording for Mac review?")
                .font(.subheadline.weight(.medium))
            HStack(spacing: 12) {
                GlassActionButton(title: "Discard", symbol: "trash") {
                    Task { await model.finishRecording(save: false) }
                }
                GlassActionButton(title: "Save", symbol: "checkmark", prominent: true) {
                    Task { await model.finishRecording(save: true) }
                }
            }
            .disabled(model.isResolvingRecording)
        }
    }
}

struct RecorderCard: View {
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label(model.recordingPhase == .paused ? "Paused" : "Recording",
                      systemImage: model.recordingPhase == .paused ? "pause.circle" : "record.circle.fill")
                    .foregroundStyle(model.recordingPhase == .paused ? Color.secondary : Color.red)
                Text(Duration.seconds(model.audio.recordingElapsed), format: .time(pattern: .minuteSecond))
                    .monospacedDigit()
                    .accessibilityLabel("Elapsed recording time")
            }
            .font(.headline)
            WaveformView(values: model.audio.waveform, frozen: model.recordingPhase == .paused)
                .frame(height: 42)
            HStack(spacing: 16) {
                GlassActionButton(
                    title: model.recordingPhase == .paused ? "Resume" : "Pause",
                    symbol: model.recordingPhase == .paused ? "play.fill" : "pause.fill"
                ) { model.toggleRecordingPause() }
                GlassActionButton(title: "Stop", symbol: "stop.fill", prominent: true, tint: .red) {
                    model.stopRecording()
                }
            }
        }
        .frame(maxWidth: 370)
    }
}

struct WaveformView: View {
    let values: [Double]
    let frozen: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                Capsule()
                    .fill(frozen ? Color.secondary : quranAccent)
                    .frame(width: 3, height: max(3, value * 38))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(frozen ? "Recording paused" : "Live one-second microphone waveform")
    }
}
