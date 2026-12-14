import XCTest
final class CurveStudioUITests: XCTestCase {
    func testOpenMultiCurveEditor() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open","advanced-timeline"]
        app.launch()
        let tools = app.buttons["timeline.keys"]
        XCTAssertTrue(tools.waitForExistence(timeout:15))
        tools.tap()
        app.buttons["timeline.freeze.camera"].tap()
        XCTAssertTrue(app.staticTexts["timeline.selection"].waitForExistence(timeout:5))
        tools.tap()
        app.buttons["timeline.curves"].tap()
        let label = app.staticTexts["curves.count"]
        XCTAssertTrue(label.waitForExistence(timeout:5))
        XCTAssertTrue(label.label.contains("3"))
        app.buttons["curves.channels"].tap()
        XCTAssertTrue(app.buttons["curves.choose.camera-zoom"].waitForExistence(timeout:5))
        app.buttons["curves.choose.camera-zoom"].tap()
        app.buttons["curves.channels.done"].tap()
        XCTAssertTrue(label.waitForExistence(timeout:5))
        XCTAssertTrue(label.label.contains("2"))
        app.buttons["curves.apply"].tap()
        XCTAssertTrue(tools.waitForExistence(timeout:5))
    }
}
