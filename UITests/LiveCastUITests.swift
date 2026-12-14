import XCTest

/// Requires a clean test container, system keyboard, and Metal-capable device.
/// No camera or microphone permissions are required for this path.
final class LiveCastUITests: XCTestCase {
    func testReviewedCastHandoffAndIndependentRehearsal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-planner.kind", "builtin", "-ui-test-open", "home", "-ui-test-paused"]
        app.launch()
        func tap(_ id: String) {
            let b = app.buttons[id]
            XCTAssertTrue(b.waitForExistence(timeout: 20), id)
            if !b.isHittable { app.swipeUp() }
            XCTAssertTrue(b.isEnabled, id)
            b.tap()
        }
        let field = app.descendants(matching: .any).matching(identifier:"chat.input").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("打开多人表演")
        tap("chat.send")
        tap("studioTool.open.cast")
        XCTAssertTrue(app.navigationBars["多人合演"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tap("cast.example")
        XCTAssertTrue(app.staticTexts["cast.stats"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.images["cast.image"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["cast.commit"].exists)
        tap("cast.play")
        let toggle = app.switches["cast.audition.0"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.tap()
        tap("cast.toProject")
        XCTAssertTrue(app.buttons["cast.rebind"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["cast.commit"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tap("cast.close")
    }
}
