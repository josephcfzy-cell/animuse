import XCTest

final class TraceGuideUITests: XCTestCase {
    func testTraceSheetChangesOnlyTheEditorControl() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-ai"]
        app.launch()
        let more = app.buttons["更多"]
        XCTAssertTrue(more.waitForExistence(timeout: 12))
        more.tap()
        let onion = app.buttons["洋葱皮…"]
        XCTAssertTrue(onion.waitForExistence(timeout: 4))
        onion.tap()
        let trace = app.buttons["trace.open"]
        XCTAssertTrue(trace.waitForExistence(timeout: 4))
        trace.tap()
        XCTAssertTrue(app.navigationBars["移位描摹"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.switches["显示洋葱皮"].value as? String, "1")
        XCTAssertTrue(app.buttons["trace.mode"].exists)
        app.buttons["完成"].tap()
        XCTAssertFalse(app.navigationBars["移位描摹"].exists)
    }
}
