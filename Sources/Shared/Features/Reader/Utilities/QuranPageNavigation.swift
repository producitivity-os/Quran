import CoreGraphics

/// Shared RTL Mushaf page-navigation mapping used by swipes, curl turns and the page slider.
enum QuranPageNavigation {
    static let pageCount = 604

    /// The Mushaf reads right-to-left: dragging left-to-right advances to the next page (+1),
    /// dragging right-to-left returns to the previous page (-1).
    static func offset(forHorizontalTranslation translationX: CGFloat) -> Int {
        translationX > 0 ? 1 : -1
    }

    /// Slider progress follows the same RTL page order as swipes: earlier pages sit toward
    /// the leading/left end, and moving the thumb right advances to higher page numbers.
    static func sliderProgress(forPage page: Int) -> CGFloat {
        let clamped = min(max(page, 1), pageCount)
        return CGFloat(clamped - 1) / CGFloat(pageCount - 1)
    }

    /// Maps a physical horizontal touch location on a left-to-right coordinate track
    /// to a page number. Rightward movement increases the page number (next page).
    static func sliderPage(
        atX x: CGFloat,
        width: CGFloat,
        thumbWidth: CGFloat,
        inset: CGFloat
    ) -> Int {
        let usableWidth = max(width - thumbWidth - inset * 2, 1)
        let minCenter = inset + thumbWidth / 2
        let maxCenter = width - inset - thumbWidth / 2
        let center = min(max(x, minCenter), maxCenter)
        let progress = (center - minCenter) / usableWidth
        let value = 1 + Int((progress * CGFloat(pageCount - 1)).rounded())
        return min(max(value, 1), pageCount)
    }
}
