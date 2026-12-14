import XCTest

/// Reachability only: no picker, microphone, TTS call or speech permission.
final class MouthCorrectionUITests: XCTestCase {
    func testMouthSheetReachableFromAdvancedExport() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-export"]
        app.launch()
        XCTAssertTrue(app.buttons["export.batch"].waitForExistence(timeout: 15))
        let mouth = app.buttons["export.mouthCorrection"]
        for _ in 0..<8 where !mouth.isHittable { app.swipeUp() }
        XCTAssertTrue(mouth.isHittable)
        mouth.tap()
        XCTAssertTrue(app.navigationBars["口型校正台"].waitForExistence(timeout: 5))
        app.navigationBars["口型校正台"].buttons["取消"].tap()
        XCTAssertTrue(mouth.waitForExistence(timeout: 5))
    }
}
