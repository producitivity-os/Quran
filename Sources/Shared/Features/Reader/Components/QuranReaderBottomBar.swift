import SwiftUI

/// Bottom reader overlay content: recitation bar + search/slider/next row in idle,
/// or the existing recording/correction playback dock while a session is active.
struct QuranReaderBottomBar: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if model.recordingPhase == .idle {
                VStack(spacing: 14) {
                    QuranRecitationBar()
                    HStack(spacing: 12) {
                        searchButton
                        QuranPageSlider()
                        nextPageButton
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            } else {
                ReaderPlaybackDock()
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var searchButton: some View {
        GlassIconButton(
            symbol: "magnifyingglass",
            label: "Search the Quran",
            size: 46,
            foreground: foreground,
            action: { model.showsSearch = true }
        )
        .disabled(model.shouldMaskWords || model.isStartingRecording)
    }

    private var nextPageButton: some View {
        let nextPage = min(model.pageNumber + 1, 604)
        return GlassCircleButton(
            size: 46,
            foreground: foreground,
            action: { model.requestPageMove(by: 1) }
        ) {
            VStack(spacing: -1) {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 16, weight: .semibold))
                Text("\(nextPage)")
                    .font(.system(size: 9, weight: .semibold))
                    .monospacedDigit()
            }
        }
        .accessibilityLabel("Next page")
        .accessibilityValue("Page \(nextPage)")
        .disabled(model.pageNumber >= 604)
    }

    private var foreground: Color {
        colorScheme == .dark ? .white : .quranReaderInk(model)
    }
}
