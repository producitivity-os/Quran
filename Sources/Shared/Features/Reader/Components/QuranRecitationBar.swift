import QvpKit
import SwiftUI

/// Reference-style full-width recitation bar: play/pause leading, reciter trailing.
/// Tapping the play button toggles reference audio; tapping the bar opens reciter selection.
struct QuranRecitationBar: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsReciterPicker = false
    @GestureState private var isBarPressed = false

    var body: some View {
        HStack(spacing: 8) {
            Button {
                Task { await model.toggleReferenceRecitation() }
            } label: {
                Image(systemName: model.audio.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(foreground)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.audio.isPlaying ? "Pause recitation" : "Play recitation")
            .disabled(model.isStartingRecording)

            Button {
                showsReciterPicker = true
            } label: {
                Text(model.referenceReciter.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(foreground)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose recitation, \(model.referenceReciter.name)")
            .accessibilityHint("Opens the reciter selection list")
        }
        .padding(.leading, 8)
        .padding(.trailing, 20)
        .frame(maxWidth: .infinity)
        .frame(height: 58)
        .quranGlassSurface(in: Capsule(), interactive: true)
        .quranGlassBubblePress(isBarPressed)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .updating($isBarPressed) { _, pressed, _ in
                    pressed = true
                }
        )
        .sheet(isPresented: $showsReciterPicker) {
            ReciterSelectionView()
        }
    }

    private var foreground: Color {
        colorScheme == .dark ? .white : .quranReaderInk(model)
    }
}
