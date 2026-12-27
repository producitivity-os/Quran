import XCTest

final class QuranReaderUITests: XCTestCase {
    @MainActor
    func testHorizontalSwipesTurnPagesInReadingOrder() throws {
        let app = XCUIApplication()
        app.launch()
        let locator = app.buttons["Open chapters, parts, bookmarks, notes, and recent reading"]
        XCTAssertTrue(locator.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES %@", "Quran page [0-9]+ of 604"))
            .firstMatch.waitForExistence(timeout: 10))

        let status = try XCTUnwrap(locator.value as? String)
        let initialPage = try XCTUnwrap(status.split(separator: " ").dropFirst().first.flatMap { Int($0) })
        let advancesFirst = initialPage < 604
        let nextPage = initialPage + (advancesFirst ? 1 : -1)

        // RTL Mushaf: left-to-right swipe advances to the next page.
        swipe(app, left: !advancesFirst)
        assertPage(nextPage, on: locator)
        swipe(app, left: advancesFirst)
        assertPage(initialPage, on: locator)
    }

    @MainActor
    private func swipe(_ app: XCUIApplication, left: Bool) {
        let leading = app.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.56))
        let trailing = app.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.56))
        (left ? trailing : leading).press(forDuration: 0.04, thenDragTo: left ? leading : trailing)
    }

    @MainActor
    private func assertPage(_ page: Int, on locator: XCUIElement) {
        let predicate = NSPredicate(
            format: "value == %@ OR value BEGINSWITH %@",
            "Page \(page) of 604", "Page \(page) ·"
        )
        let updated = XCTNSPredicateExpectation(predicate: predicate, object: locator)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 5), .completed)
    }
}
