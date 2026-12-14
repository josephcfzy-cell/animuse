import XCTest

final class BrushShelfUITests: XCTestCase {
    func testShelfChangesTipAndReturnsToDrawing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open","advanced-ai","-ui-test-paused"]
        app.launch()
        func tap(_ name:String) {
            let button = app.buttons[name]
            XCTAssertTrue(button.waitForExistence(timeout:12))
            button.tap()
        }
        tap("tool.draw")
        tap("brush.shelf")
        XCTAssertTrue(app.navigationBars["画笔库"].waitForExistence(timeout:8))
        tap("brush.tip.chalk")
        tap("brush.use")
        XCTAssertTrue(app.buttons["brush.shelf"].waitForExistence(timeout:8))
        XCTAssertTrue(app.buttons["brush.shelf"].label.contains("粉彩"))
        tap("brush.shelf")
        tap("brush.tip.eraser")
        tap("brush.cancel")
        XCTAssertTrue(app.buttons["brush.shelf"].waitForExistence(timeout:8))
        XCTAssertTrue(app.buttons["brush.shelf"].label.contains("粉彩"))
        XCTAssertTrue(app.buttons["tool.draw"].isSelected)
    }
}
