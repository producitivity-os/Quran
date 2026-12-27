import SwiftUI

/// Bottom playback/recording dock shown outside the idle reference-reading chrome.
struct ReaderPlaybackDock: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        QuranGlassPanel(isPill: model.recordingPhase == .idle) {
            Group {
                if model.recordingPhase == .recording || model.recordingPhase == .paused {
                    RecorderCard()
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                } else if model.recordingPhase == .awaitingSave {
                    RecordingDecisionControls()
                } else if model.recordingPhase == .correction || model.recordingPhase == .completed {
                    CorrectionControls()
                        .transition(.opacity)
                } else {
                    IdleControls()
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.84), value: model.recordingPhase)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }
}

private struct IdleControls: View {
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        #if os(iOS)
        GlassIconButton(symbol: "mic.fill", label: "Record from the selected ayah", prominent: true, size: 44) {
            Task { await model.startRecording() }
        }
        .disabled(model.selectedAyah == nil || model.isStartingRecording)
        #else
        GlassActionButton(title: "Review Recitations", symbol: "waveform") { model.showsHistory = true }
        #endif
    }
}
