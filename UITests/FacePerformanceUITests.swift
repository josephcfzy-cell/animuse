import XCTest

/// Run against an empty test container / default sample character. Explicitly
/// do not grant camera or microphone access, even on a physical device.
final class FacePerformanceUITests: XCTestCase {
    func testLocalPromptToRehearsalToReviewUndoWithoutSensors() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-planner.kind", "builtin", "-ui-test-open", "home", "-ui-test-paused"]
        app.launch()
        func tap(_ identifier: String) {
            let button = app.buttons[identifier]
            XCTAssertTrue(button.waitForExistence(timeout: 15), identifier)
            XCTAssertTrue(button.isEnabled, identifier)
            button.tap()
        }
        let field = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("打开实时面捕")
        tap("chat.send")
        tap("studioTool.open.face")
        XCTAssertTrue(app.navigationBars["实时表演"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["performance.apply"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tap("performance.demo")
        XCTAssertTrue(app.images["performance.image"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["performance.stats"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tap("performance.discard")
        XCTAssertFalse(app.buttons["performance.apply"].exists)
        tap("performance.demo")
        XCTAssertTrue(app.images["performance.image"].waitForExistence(timeout: 30))
        tap("performance.apply")
        let undo = app.buttons["chat.arrow.uturn.backward"]
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND isEnabled == true AND isHittable == true"), object: undo)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 12), .completed)
        undo.tap()
        XCTAssertTrue(app.buttons["chat.arrow.uturn.forward"].isEnabled)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
