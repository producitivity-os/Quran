import SwiftUI

/// Central tuning values for the app-owned ornamental surah banner.
enum SurahBannerStyle {
    /// Banner height as a fraction of the header row QvpKit reserves for the surah name.
    static let heightScale: CGFloat = 0.94
    static let cornerRadiusRatio: CGFloat = 0.28
    static let outerBorderWidthRatio: CGFloat = 0.045
    static let innerInsetRatio: CGFloat = 0.14
    static let innerBorderWidthRatio: CGFloat = 0.024
    static let calligraphySizeRatio: CGFloat = 0.50
    static let calligraphyWeight: Font.Weight = .bold
    static let rosetteSizeRatio: CGFloat = 0.62
    static let rosetteInsetRatio: CGFloat = 0.46
    static let darkFillOpacity: Double = 0.38
    static let darkBorderOpacity: Double = 0.62
    static let lightBorderOpacity: Double = 0.52
    static let darkTitleOpacity: Double = 0.95
    static let lightTitleOpacity: Double = 0.88

    static func formattedTitle(for surahName: String) -> String {
        let trimmed = surahName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.hasPrefix("سورة") ? trimmed : "سورة \(trimmed)"
    }
}
