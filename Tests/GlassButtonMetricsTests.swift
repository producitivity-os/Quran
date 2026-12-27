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

    func testPressedBubbleMatchesNativeExpansionAndStaysUnderLimit() {
        let diameter = GlassButtonMetrics.diameter(for: 46)
        let pressedDiameter = diameter * GlassButtonMetrics.pressedScale

        XCTAssertEqual(GlassButtonMetrics.pressedScale, 4.0 / 3.0, accuracy: 0.0001)
        XCTAssertGreaterThan(pressedDiameter, diameter)
        XCTAssertLessThanOrEqual(pressedDiameter, diameter * 1.5)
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
