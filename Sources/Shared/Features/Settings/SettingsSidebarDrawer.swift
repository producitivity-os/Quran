#if os(iOS)
import SwiftUI

/// Leading slide-in settings drawer. It enters partially over the page with rounded trailing
/// corners, then settles to full width on iPhone; dismissing reverses the slide.
struct SettingsSidebarDrawer: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let isOpen: Bool
    let reduceMotion: Bool
    let onClose: () -> Void

    @State private var isVisible = false
    @State private var isSettled = false

    private var drawerBackground: Color {
        Color(uiColor: .systemGroupedBackground)
    }

    var body: some View {
        GeometryReader { geometry in
            let fullWidth = max(geometry.size.width, 1)
            let partialWidth = min(fullWidth, max(fullWidth * 0.84, min(fullWidth, 320)))
            let drawerWidth = isSettled ? fullWidth : partialWidth
            let cornerRadius: CGFloat = isSettled ? 0 : 28

            ZStack(alignment: .topLeading) {
                Color.black
                    .opacity(isVisible ? (isSettled ? 0.34 : 0.16) : 0)
                    .ignoresSafeArea()
                    .onTapGesture { onClose() }
                    .allowsHitTesting(isOpen)
                    .accessibilityHidden(true)

                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: cornerRadius,
                    topTrailingRadius: cornerRadius,
                    style: .continuous
                )
                .fill(drawerBackground)
                .frame(width: drawerWidth)
                .ignoresSafeArea(edges: .vertical)
                .shadow(color: .black.opacity(isVisible ? 0.24 : 0), radius: 18, x: 6)
                .offset(x: isVisible ? 0 : -fullWidth)
                .allowsHitTesting(false)

                drawerContent
                    .frame(width: drawerWidth, height: geometry.size.height, alignment: .topLeading)
                    .offset(x: isVisible ? 0 : -fullWidth)
                    .allowsHitTesting(isOpen)
                    .accessibilityHidden(!isOpen)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .allowsHitTesting(isOpen)
        .task(id: isOpen) {
            if isOpen {
                isSettled = false
                if reduceMotion {
                    isVisible = true
                    isSettled = true
                    return
                }
                withAnimation(.easeOut(duration: 0.24)) {
                    isVisible = true
                }
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled, isOpen else { return }
                withAnimation(.smooth(duration: 0.18)) {
                    isSettled = true
                }
            } else {
                withAnimation(reduceMotion ? nil : .easeIn(duration: 0.22)) {
                    isVisible = false
                    isSettled = false
                }
            }
        }
    }

    private var drawerContent: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Settings")
                    .font(.headline)
                HStack {
                    Spacer(minLength: 0)
                    GlassIconButton(
                        symbol: "chevron.right",
                        label: "Close Settings",
                        size: 36,
                        foreground: colorScheme == .dark ? .white : .quranReaderInk(model),
                        action: onClose
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 4)

            QuranSettingsView(isEmbedded: true)
        }
        .background(drawerBackground)
    }
}

#endif
