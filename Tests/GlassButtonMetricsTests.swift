import CoreGraphics
import XCTest
#if os(iOS)
@testable import QuranIOS
#else
@testable import Quran
#endif

final class GlassButtonMetricsTests: XCTestCase {
    func testDiameterBumpsRequestedSizeOnlySlightly() {
        XCTAssertEqual(GlassButtonMetrics.diameter(for: 46), 49)
        XCTAssertEqual(GlassButtonMetrics.diameter(for: 44), 47)
        XCTAssertEqual(GlassButtonMetrics.diameter(for: 36), 38)
        XCTAssertEqual(GlassButtonMetrics.diameter(for: 34), 36)
    }

    func testGlyphSizeIncreasesWithDiameter() {
        let requested: CGFloat = 46
        let previousGlyph = requested * 0.38
        let updatedGlyph = GlassButtonMetrics.glyphSize(for: requested)

        XCTAssertGreaterThan(updatedGlyph, previousGlyph)
        XCTAssertLessThan(updatedGlyph, previousGlyph * 1.15)
    }

    func testBubbleExpansionIsCappedAtOneAndAHalfButtonDiameters() {
        let diameter = GlassButtonMetrics.diameter(for: 46)
        let pressedDiameter = diameter * 1.08
        let maxExpansion = diameter * GlassButtonMetrics.maxBubbleDiameterScale - pressedDiameter

        let capped = GlassButtonMetrics.cappedBubbleTranslation(
            CGSize(width: 500, height: 0),
            diameter: diameter,
            pressedDiameter: pressedDiameter
        )
        XCTAssertEqual(hypot(capped.width, capped.height), maxExpansion, accuracy: 0.001)
        XCTAssertLessThanOrEqual(pressedDiameter + hypot(capped.width, capped.height), diameter * 1.5 + 0.001)

        let diagonal = GlassButtonMetrics.cappedBubbleTranslation(
            CGSize(width: 500, height: 500),
            diameter: diameter,
            pressedDiameter: pressedDiameter
        )
        XCTAssertEqual(hypot(diagonal.width, diagonal.height), maxExpansion, accuracy: 0.001)
        XCTAssertEqual(diagonal.width, diagonal.height, accuracy: 0.001)

        let small = GlassButtonMetrics.cappedBubbleTranslation(
            CGSize(width: 3, height: 4),
            diameter: diameter,
            pressedDiameter: pressedDiameter
        )
        XCTAssertEqual(small, CGSize(width: 3, height: 4))
    }

    func testReleaseInsideBoundsUsesOriginalButtonCircle() {
        let diameter = GlassButtonMetrics.diameter(for: 46)

        XCTAssertTrue(
            GlassButtonMetrics.isInsideReleaseBounds(
                translation: CGSize(width: 4, height: -3),
                diameter: diameter
            )
        )
        XCTAssertFalse(
            GlassButtonMetrics.isInsideReleaseBounds(
                translation: CGSize(width: diameter, height: 0),
                diameter: diameter
            )
        )
    }
}
