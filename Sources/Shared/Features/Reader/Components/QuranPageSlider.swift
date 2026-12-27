import QvpKit
import SwiftUI

/// Bottom glass page scrubber: collapsed shows the current page lozenge on a glass pill;
/// dragging updates the lozenge live and shows a destination surah/page chip before jumping.
struct QuranPageSlider: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var isDragging = false
    @State private var previewPage: Int?

    private var pageCount: Int { QuranPageNavigation.pageCount }
    private let rowHeight: CGFloat = 46
    /// Horizontal breathing room between the sliding grip and the glass track's border.
    private let thumbInset: CGFloat = 10

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let collapsedThumbWidth = min(92, max(64, width * 0.40))
            let expandedThumbWidth = min(108, max(72, width * 0.46))
            let thumbWidth = isDragging ? expandedThumbWidth : collapsedThumbWidth
            let thumbHeight: CGFloat = isDragging ? 36 : 32
            let trackHeight: CGFloat = isDragging ? 50 : 46
            let currentPage = displayedPage
            let progress = QuranPageNavigation.sliderProgress(forPage: currentPage)
            let usableWidth = max(width - thumbWidth - thumbInset * 2, 1)
            let thumbCenterX = thumbInset + thumbWidth / 2 + usableWidth * progress

            ZStack {
                ZStack {
                    Capsule()
                        .fill(Color.clear)
                        .frame(maxWidth: .infinity)
                        .frame(height: trackHeight)
                        .quranGlassSurface(in: Capsule(), interactive: true)

                    Capsule()
                        .fill(thumbBackground)
                        .frame(width: thumbWidth, height: thumbHeight)
                        .overlay {
                            Text("\(currentPage)")
                                .font(.system(size: 15, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(thumbForeground)
                        }
                        .position(x: thumbCenterX, y: rowHeight / 2)
                }
                .frame(width: width, height: rowHeight)
                .quranGlassBubblePress(isDragging)
            }
            .frame(width: width, height: rowHeight)
            .animation(.spring(response: 0.24, dampingFraction: 0.86), value: isDragging)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if !isDragging { isDragging = true }
                        guard width > 1 else { return }
                        let target = QuranPageNavigation.sliderPage(
                            atX: value.location.x,
                            width: width,
                            thumbWidth: expandedThumbWidth,
                            inset: thumbInset
                        )
                        if previewPage != target { previewPage = target }
                    }
                    .onEnded { value in
                        let landed = width > 1
                            ? QuranPageNavigation.sliderPage(
                                atX: value.location.x,
                                width: width,
                                thumbWidth: expandedThumbWidth,
                                inset: thumbInset
                            )
                            : model.pageNumber
                        isDragging = false
                        guard landed != model.pageNumber else {
                            previewPage = nil
                            return
                        }
                        previewPage = landed
                        Task {
                            await model.go(to: landed)
                            if previewPage == landed { previewPage = nil }
                        }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Page slider")
            .accessibilityValue(accessibilityValue)
            .accessibilityAdjustableAction { direction in
                let delta = direction == .increment ? 1 : -1
                let target = min(max(model.pageNumber + delta, 1), pageCount)
                Task { await model.go(to: target) }
            }
        }
        .frame(height: rowHeight)
        .environment(\.layoutDirection, .leftToRight)
        .overlay(alignment: .top) {
            if isDragging {
                Text(previewLabel)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(foreground)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .quranGlassSurface(in: Capsule(), interactive: true)
                    .fixedSize()
                    .offset(y: -112)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    .allowsHitTesting(false)
            }
        }
    }

    private var displayedPage: Int {
        previewPage ?? model.pageNumber
    }

    private var previewLabel: String {
        let page = displayedPage
        if let surah = model.surahs.last(where: { $0.page <= page }) {
            return "\(surah.latin) · Page \(page)"
        }
        return "Page \(page)"
    }

    private var accessibilityValue: String {
        "Page \(displayedPage) of \(pageCount)"
    }

    private var thumbBackground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.88)
            : Color(cgColor: QvpColor.cgColor(model.inkColor)).opacity(0.88)
    }

    private var thumbForeground: Color {
        colorScheme == .dark ? .black : .white
    }

    private var foreground: Color {
        colorScheme == .dark ? .white : .quranReaderInk(model)
    }
}
