import XCTest

/// Runs on iOS using a disposable local project. No provider, microphone or files.
final class TimelineFinderUITests: XCTestCase {
    func testFindZoomTrackAndReturnWithNoHiddenSelection() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open","advanced-timeline"]
        app.launch()
        XCTAssertTrue(app.buttons["timeline.keys"].waitForExistence(timeout:15))
        app.buttons["timeline.keys"].tap()
        let seed = app.buttons["timeline.freeze.camera"]
        XCTAssertTrue(seed.waitForExistence(timeout:5))
        seed.tap()
        XCTAssertTrue(app.staticTexts["timeline.selection"].waitForExistence(timeout:5))
        let menu = app.buttons["timeline.filter"]
        XCTAssertTrue(menu.waitForExistence(timeout:5))
        menu.tap()
        let finder = app.buttons["timeline.finder"]
        XCTAssertTrue(finder.waitForExistence(timeout:5))
        finder.tap()
        let field = app.textFields["timeline.finder.query"]
        XCTAssertTrue(field.waitForExistence(timeout:5))
        field.tap()
        field.typeText("zoom")
        app.buttons["timeline.finder.run"].tap()
        let rows = app.descendants(matching:.any)
        XCTAssertTrue(rows["timeline.finder.row.1"].waitForExistence(timeout:5))
        XCTAssertFalse(rows["timeline.finder.row.2"].exists)
        XCTAssertFalse(app.staticTexts["timeline.selection"].exists)
        let choose = app.buttons["timeline.finder.jump.1.current"]
        XCTAssertTrue(choose.waitForExistence(timeout:5))
        choose.tap()
        app.buttons["timeline.finder.close"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout:5))
        XCTAssertFalse(app.staticTexts["timeline.selection"].exists)
        XCTAssertTrue(app.buttons["撤销"].firstMatch.isEnabled)
    }
}
