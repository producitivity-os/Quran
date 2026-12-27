import CoreGraphics

/// Shared RTL Mushaf page-navigation mapping used by swipes, curl turns and the page slider.
enum QuranPageNavigation {
    static let pageCount = 604

    /// The Mushaf reads right-to-left: dragging left advances to the next page (+1),
    /// dragging right returns to the previous page (-1).
    static func offset(forHorizontalTranslation translationX: CGFloat) -> Int {
        translationX < 0 ? 1 : -1
    }

    /// RTL slider progress: page 1 sits at the trailing/right end, page 604 at the
    /// leading/left end, so moving the thumb left advances the page number.
    static func sliderProgress(forPage page: Int) -> CGFloat {
        let clamped = min(max(page, 1), pageCount)
        return CGFloat(clamped - 1) / CGFloat(pageCount - 1)
    }

    /// Maps a physical horizontal touch location on a left-to-right coordinate track
    /// to a page number. Leftward movement increases the page number (next page).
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
        let fractionFromLeft = (center - minCenter) / usableWidth
        let progress = 1 - fractionFromLeft
        let value = 1 + Int((progress * CGFloat(pageCount - 1)).rounded())
        return min(max(value, 1), pageCount)
    }
}
