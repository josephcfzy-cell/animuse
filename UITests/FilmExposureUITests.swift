import XCTest

/// Requires disposable app data and a functioning Metal-backed simulator or device.
final class FilmExposureUITests: XCTestCase {
    func testShutterPreviewAndCommitFromProperties() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-props"]
        app.launch()
        let inspector = app.buttons["depth.inspector"]
        XCTAssertTrue(inspector.waitForExistence(timeout: 15))
        inspector.tap()
        let open = app.buttons["film.exposure.open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        let initial = open.label
        open.tap()
        let angle = app.sliders["film.exposure.angle"].firstMatch
        XCTAssertTrue(angle.waitForExistence(timeout: 10))
        for _ in 0..<2 where !angle.isHittable { app.swipeUp() }
        XCTAssertTrue(angle.isHittable)
        angle.adjust(toNormalizedSliderPosition: 0.5)
        let apply = app.buttons["film.exposure.apply"]
        XCTAssertTrue(app.images["film.exposure.frame"].waitForExistence(timeout: 30))
        XCTAssertTrue(apply.isEnabled)
        apply.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertNotEqual(open.label,initial)
    }
}
