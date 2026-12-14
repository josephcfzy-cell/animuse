import XCTest

/// Run on a simulator with disposable app data. All commands are local.
final class TimelineStudioUITests: XCTestCase {
    func testCameraKeyAndNumericInspector() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-timeline"]
        app.launch()
        let tools = app.buttons["timeline.keys"]
        XCTAssertTrue(tools.waitForExistence(timeout: 15))
        tools.tap()
        let snapshot = app.buttons["timeline.freeze.camera"]
        XCTAssertTrue(snapshot.waitForExistence(timeout: 5))
        snapshot.tap()
        let selection = app.staticTexts["timeline.selection"]
        XCTAssertTrue(selection.waitForExistence(timeout: 7))
        XCTAssertTrue(selection.label.contains("3 个关键帧"))
        let strip = app.scrollViews["timeline.transport"]
        let graph = app.buttons["timeline.graph"]
        for _ in 0..<4 where !graph.isHittable { strip.swipeLeft() }
        XCTAssertTrue(graph.isHittable)
        graph.tap()
        let input = app.textFields["timeline.graph.value"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["timeline.graph.apply"].isEnabled)
        app.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(app.buttons["撤销"].waitForExistence(timeout: 5))
        app.buttons["撤销"].firstMatch.tap()
        XCTAssertTrue(app.buttons["重做"].firstMatch.isEnabled)
    }
}
