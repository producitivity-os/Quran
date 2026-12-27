import SwiftUI

/// Single place to tune the app-owned end-of-ayah marker.
enum QuranAyahMarkerStyle {
    /// Marker diameter as a fraction of the engine's ayah-mark footprint. Kept well below 1
    /// so the quiet app marker leaves breathing room before and after it on the line.
    static let radiusScale: CGFloat = 0.76
    static let minimumDiameter: CGFloat = 12
    static let ringLineWidthRatio: CGFloat = 0.085
    static let ringOpacity: CGFloat = 0.58
    static let fillOpacity: CGFloat = 0.05
    static let numeralSizeRatio: CGFloat = 0.38
    static let numeralOpacity: CGFloat = 0.84
    static let numeralWeight: Font.Weight = .semibold
    /// Extra invisible hit area around the marker so it stays easy to tap.
    static let tapPadding: CGFloat = 7

    static func diameter(engineRadius: CGFloat) -> CGFloat {
        max(minimumDiameter, engineRadius * 2 * radiusScale)
    }
}
