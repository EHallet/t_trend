import XCTest

final class AppUITests: XCTestCase {
    func testMainScreenShowsSelectedSymbolWithoutAppTitleOrScrollView() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["selectedStockTitle"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["refreshButton"].exists)
        XCTAssertFalse(app.staticTexts["t_trend"].exists)
        XCTAssertEqual(app.scrollViews.count, 0)
    }

    func testStockSelectionSheetIsPresentAndOpens() {
        let app = XCUIApplication()
        app.launch()
        let picker = app.descendants(matching: .any).matching(identifier: "stockPicker").firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        XCTAssertTrue(app.navigationBars["종목 선택"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["stockOption_498400"].exists)
    }
}
