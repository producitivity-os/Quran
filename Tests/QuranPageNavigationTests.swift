import CoreGraphics
import XCTest
#if os(iOS)
@testable import QuranIOS
#else
@testable import Quran
#endif

final class QuranPageNavigationTests: XCTestCase {
    func testSliderRightmostIsStartAndLeftmostIsFinalPage() {
        XCTAssertEqual(QuranPageNavigation.sliderProgress(forPage: 1), 1, accuracy: 0.0001)
        XCTAssertEqual(QuranPageNavigation.sliderProgress(forPage: 604), 0, accuracy: 0.0001)
        XCTAssertGreaterThan(
            QuranPageNavigation.sliderProgress(forPage: 100),
            QuranPageNavigation.sliderProgress(forPage: 500)
        )
    }

    func testSliderPageMappingRunsRightToLeft() {
        let width: CGFloat = 300
        let thumbWidth: CGFloat = 72
        let inset: CGFloat = 10

        XCTAssertEqual(
            QuranPageNavigation.sliderPage(atX: 0, width: width, thumbWidth: thumbWidth, inset: inset),
            604
        )
        XCTAssertEqual(
            QuranPageNavigation.sliderPage(atX: width, width: width, thumbWidth: thumbWidth, inset: inset),
            1
        )
        XCTAssertLessThan(
            QuranPageNavigation.sliderPage(atX: 80, width: width, thumbWidth: thumbWidth, inset: inset),
            QuranPageNavigation.sliderPage(atX: 220, width: width, thumbWidth: thumbWidth, inset: inset)
        )
    }
}
