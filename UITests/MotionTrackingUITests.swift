import XCTest

/// Does not open a file picker or change the currently open document. The pixel,
/// staging and undo acceptance is exercised by MotionTrackingTests/run.sh.
final class MotionTrackingUITests: XCTestCase {
    func testTrackingIsReachableAndDismisses() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-layers", "-ui-test-paused"]
        app.launch()
        func tap(_ identifier: String) {
            let e = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
            XCTAssertTrue(e.waitForExistence(timeout: 12), identifier)
            e.tap()
        }
        tap("添加")
        tap("tracking.open")
        XCTAssertTrue(app.navigationBars["运动跟踪与稳像"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tracking.apply"].exists)
        tap("tracking.close")
        XCTAssertTrue(app.buttons["添加"].waitForExistence(timeout: 5))
    }
}
