import QvpKit
import SwiftUI

/// Floating top glass controls: settings gear, centred surah chip, navigation list button.
struct QuranReaderTopBar: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let isSettingsOpen: Bool
    let onSettingsTap: () -> Void
    @GestureState private var isTitlePressed = false

    var body: some View {
        ZStack {
            HStack {
                GlassIconButton(
                    symbol: "gearshape",
                    label: "Settings",
                    size: 46,
                    foreground: foreground,
                    action: onSettingsTap
                )
                .accessibilityValue(isSettingsOpen ? "Expanded" : "Collapsed")
                .disabled(model.shouldMaskWords || model.isStartingRecording)

                Spacer(minLength: 0)

                GlassIconButton(
                    symbol: "list.bullet",
                    label: "Open chapters, parts, bookmarks, notes, and recent reading",
                    size: 46,
                    foreground: foreground,
                    action: { model.showsLocator = true }
                )
                .disabled(model.shouldMaskWords || model.isStartingRecording)
            }

            Button {
                model.showsLocator = true
            } label: {
                Text(centerTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(foreground)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 20)
                    .frame(minWidth: 150, maxWidth: 230)
                    .frame(height: 46)
            }
            .buttonStyle(.plain)
            .quranGlassSurface(in: Capsule(), interactive: true)
            .quranGlassBubblePress(isTitlePressed)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTitlePressed) { _, pressed, _ in
                        pressed = true
                    }
            )
            .accessibilityLabel("Open chapters, parts, bookmarks, notes, and recent reading")
            .accessibilityValue(model.toolbarSubtitle)
            .disabled(model.shouldMaskWords || model.isStartingRecording)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .environment(\.layoutDirection, .leftToRight)
    }

    private var centerTitle: String {
        if let surah = model.currentSurah {
            return surah.arabic
        }
        return model.toolbarTitle
    }

    private var foreground: Color {
        colorScheme == .dark ? .white : .quranReaderInk(model)
    }
}
