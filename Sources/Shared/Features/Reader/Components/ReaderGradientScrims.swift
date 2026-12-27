import SwiftUI

/// Top and bottom readability scrims over the full-bleed reader page.
/// The page is live underneath; these gradients take no hit testing.
struct ReaderGradientScrims: View {
    let topHeight: CGFloat
    let bottomHeight: CGFloat
    let isDark: Bool

    var body: some View {
        let shadow = Color.black
        let topStrong = isDark ? 0.95 : 0.24
        let topMid = isDark ? 0.74 : 0.14
        let bottomMid = isDark ? 0.60 : 0.13
        let bottomStrong = isDark ? 0.95 : 0.24
        VStack(spacing: 0) {
            LinearGradient(
                stops: [
                    .init(color: shadow.opacity(topStrong), location: 0),
                    .init(color: shadow.opacity(topMid), location: 0.42),
                    .init(color: shadow.opacity(0), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: max(topHeight, 140))
            .frame(maxWidth: .infinity)

            Spacer(minLength: 0)

            LinearGradient(
                stops: [
                    .init(color: shadow.opacity(0), location: 0),
                    .init(color: shadow.opacity(bottomMid), location: 0.5),
                    .init(color: shadow.opacity(bottomStrong), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: max(bottomHeight, 180))
            .frame(maxWidth: .infinity)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
