import XCTest

final class TimelineRippleUITests: XCTestCase {
    func testPreviewCommitUndo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-timeline"]
        app.launch()
        let menu = app.buttons["timeline.keys"]
        XCTAssertTrue(menu.waitForExistence(timeout: 15)); menu.tap()
        let entry = app.buttons["timeline.ripple"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5)); entry.tap()
        let preview = app.buttons["ripple.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["ripple.commit"].isEnabled)
        preview.tap()
        XCTAssertTrue(app.staticTexts["ripple.summary"].waitForExistence(timeout: 5))
        app.buttons["ripple.commit"].tap()
        XCTAssertTrue(app.buttons["撤销"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["撤销"].firstMatch.tap()
        XCTAssertTrue(app.buttons["重做"].firstMatch.isEnabled)
    }
}
