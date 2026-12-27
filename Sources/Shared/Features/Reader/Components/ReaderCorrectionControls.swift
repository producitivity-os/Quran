import SwiftUI

struct CorrectionControls: View {
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                GlassIconButton(symbol: "arrow.counterclockwise", label: "Reset playback", size: 36) { model.audio.resetPlayback() }
                GlassIconButton(symbol: "gobackward.10", label: "Back 10 seconds", size: 36) { model.audio.skip(by: -10) }
                GlassIconButton(
                    symbol: model.audio.isPlaying ? "pause.fill" : "play.fill",
                    label: model.audio.isPlaying ? "Pause recording" : "Play recording",
                    prominent: true,
                    size: 44
                ) { model.togglePlayback() }
                GlassIconButton(symbol: "goforward.10", label: "Forward 10 seconds", size: 36) { model.audio.skip(by: 10) }
                if model.recordingPhase == .correction {
                    GlassIconButton(symbol: "checkmark", label: "Complete correction", prominent: true, size: 36) {
                        model.completeCorrection()
                    }
                        .disabled(!model.canCompleteCorrection)
                } else {
                    GlassIconButton(symbol: "xmark", label: "Close review", prominent: true, size: 36) {
                        model.resetRecitation()
                    }
                }
            }

            if model.recordingPhase == .correction {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 7) {
                        brushButtons
                        ayahPickerControls
                        addMarkerButton
                        removeMarkerButton
                    }
                    HStack(spacing: 6) {
                        brushButtons
                        ayahMenu
                        addMarkerButton
                        removeMarkerButton
                    }
                }
            }

            AyahAudioTrack()
        }
        .frame(maxWidth: 820)
    }

    @ViewBuilder
    private var brushButtons: some View {
        correctionToolButton(.mark, title: "Mistake", symbol: "highlighter")
        correctionToolButton(.erase, title: "Erase", symbol: "eraser.fill")
    }

    @ViewBuilder
    private var ayahPickerControls: some View {
        GlassIconButton(symbol: "chevron.left", label: "Previous ayah", size: 34) {
            model.moveCorrectionAyah(by: -1)
        }
        ayahMenu
        GlassIconButton(symbol: "chevron.right", label: "Next ayah", size: 34) {
            model.moveCorrectionAyah(by: 1)
        }
    }

    private var addMarkerButton: some View {
        GlassIconButton(symbol: "plus.circle.fill", label: model.nextReviewAyah.map { "Mark start of ayah \($0)" } ?? "Add ayah start marker", size: 34) {
            model.addAyahStartMarker()
        }
        .disabled(model.nextReviewAyah == nil)
    }

    private var removeMarkerButton: some View {
        GlassIconButton(symbol: "minus.circle", label: "Remove last ayah start marker", size: 34) {
            model.removeLastAyahStartMarker()
        }
        .disabled(model.ayahBoundaries.count < 2)
    }

    @ViewBuilder
    private func correctionToolButton(_ tool: CorrectionBrushTool, title: String, symbol: String) -> some View {
        if model.correctionBrushTool == tool {
            correctionToolButtonBase(tool, title: title, symbol: symbol)
                .buttonStyle(.borderedProminent)
        } else {
            correctionToolButtonBase(tool, title: title, symbol: symbol)
                .buttonStyle(.bordered)
        }
    }

    private func correctionToolButtonBase(_ tool: CorrectionBrushTool, title: String, symbol: String) -> some View {
        Button { model.toggleCorrectionBrush(tool) } label: {
            Label(title, systemImage: symbol).font(.caption.weight(.semibold))
        }
        .controlSize(.small)
        .tint(quranAccent)
        .help(model.correctionBrushTool == tool ? "Turn off \(title.lowercased()) brush to scroll or select" : "Turn on \(title.lowercased()) brush")
    }

    @ViewBuilder
    private var ayahMenu: some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            ayahMenuButton.buttonStyle(.glass)
        } else {
            ayahMenuButton.buttonStyle(.bordered)
        }
    }

    private var ayahMenuButton: some View {
        Menu {
            ForEach(model.correctionAyahs) { ayah in
                Button(ayah.description) { model.selectCorrectionAyah(ayah) }
            }
        } label: {
            HStack(spacing: 5) {
                Text("Ayah \(model.displayedCorrectionAyah?.description ?? "—")")
                    .monospacedDigit()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minWidth: 92)
        }
        .accessibilityLabel("Choose the ayah at the playhead")
    }
}
