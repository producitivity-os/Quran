import CoreGraphics

/// Shared RTL Mushaf page-navigation mapping used by swipes, curl turns and the page slider.
enum QuranPageNavigation {
    static let pageCount = 604

    /// The Mushaf reads right-to-left: dragging left-to-right advances to the next page (+1),
    /// dragging right-to-left returns to the previous page (-1).
    static func offset(forHorizontalTranslation translationX: CGFloat) -> Int {
        translationX > 0 ? 1 : -1
    }

    /// The slider is inverted to match the Mushaf's right-to-left reading order: page 1 sits
    /// at the rightmost end and the final page sits at the leftmost end.
    static func sliderProgress(forPage page: Int) -> CGFloat {
        let clamped = min(max(page, 1), pageCount)
        return CGFloat(pageCount - clamped) / CGFloat(pageCount - 1)
    }

    /// Maps a physical horizontal touch location on a left-to-right coordinate track
    /// to a page number. Leftward movement increases the page number (toward the final page),
    /// while rightward movement decreases it (toward page 1 at the right end).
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
        let value = pageCount - Int((progress * CGFloat(pageCount - 1)).rounded())
        return min(max(value, 1), pageCount)
    }
}
