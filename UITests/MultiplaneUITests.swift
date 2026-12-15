import XCTest

/// Use a disposable app container. Exercises the same Properties panel a user opens.
final class MultiplaneUITests: XCTestCase {
    func testEnableAndKeyFocus() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-props"]
        app.launch()
        let inspector = app.buttons["depth.inspector"]
        XCTAssertTrue(inspector.waitForExistence(timeout: 15))
        inspector.tap()
        let toggle = app.switches["depth.enable"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        if toggle.value as? String != "1" { toggle.tap() }
        let key = app.buttons["depth.key"]
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        let panel = app.scrollViews.containing(.button, identifier: "depth.inspector").firstMatch
        for _ in 0..<3 where !key.isHittable { panel.swipeUp() }
        XCTAssertTrue(key.isHittable)
        let original = key.label
        key.tap()
        XCTAssertNotEqual(key.label, original)
        key.tap()
        XCTAssertEqual(key.label, original)
        XCTAssertTrue(app.sliders["depth.focus"].exists)
        XCTAssertTrue(app.sliders["depth.aperture"].exists)
        XCTAssertTrue(app.sliders["depth.perspective"].exists)
    }

    func testTrueDistanceIsRetainedWhileMultiplaneIsDisabled() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-props"]
        app.launch()
        let inspector = app.buttons["depth.inspector"]
        XCTAssertTrue(inspector.waitForExistence(timeout: 15))
        inspector.tap()
        let depth = app.switches["depth.enable"].firstMatch
        XCTAssertTrue(depth.waitForExistence(timeout: 5))
        if depth.value as? String != "1" { depth.tap() }
        let panel = app.scrollViews.containing(.button, identifier: "depth.inspector").firstMatch
        let order = app.switches["depth.trueDistanceSort"].firstMatch
        XCTAssertTrue(order.waitForExistence(timeout: 5))
        for _ in 0..<3 where !order.isHittable { panel.swipeUp() }
        let original = order.value as? String
        order.tap()
        XCTAssertNotEqual(order.value as? String, original)
        for _ in 0..<3 where !depth.isHittable { panel.swipeDown() }
        depth.tap()
        XCTAssertFalse(order.exists)
        depth.tap()
        XCTAssertTrue(order.waitForExistence(timeout: 5))
        XCTAssertNotEqual(order.value as? String, original)
        for _ in 0..<3 where !order.isHittable { panel.swipeUp() }
        order.tap()
        XCTAssertEqual(order.value as? String, original)
    }

    func testPerspectiveFrameSurvivesDisablingLens() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-props"]
        app.launch()
        let inspector = app.buttons["depth.inspector"]
        XCTAssertTrue(inspector.waitForExistence(timeout: 15))
        inspector.tap()
        let depth = app.switches["depth.enable"].firstMatch
        XCTAssertTrue(depth.waitForExistence(timeout: 5))
        if depth.value as? String != "1" { depth.tap() }
        let toggle = app.switches["camera3D.enable"].firstMatch
        let panel = app.scrollViews.containing(.button, identifier: "depth.inspector").firstMatch
        for _ in 0..<3 where !toggle.isHittable { panel.swipeUp() }
        XCTAssertTrue(toggle.isHittable)
        if toggle.value as? String != "1" { toggle.tap() }
        let key = app.buttons["camera3D.key"]
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        for _ in 0..<3 where !key.isHittable { panel.swipeUp() }
        let original = key.label
        key.tap()
        let edited = key.label
        XCTAssertNotEqual(edited, original)
        XCTAssertTrue(app.sliders["camera3D.value"].exists)
        XCTAssertFalse(app.sliders["depth.perspective"].exists)
        for _ in 0..<3 where !toggle.isHittable { panel.swipeDown() }
        toggle.tap()
        XCTAssertFalse(key.exists)
        XCTAssertTrue(app.sliders["depth.perspective"].exists)
        toggle.tap()
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        XCTAssertEqual(key.label, edited)
        key.tap()
        XCTAssertEqual(key.label, original)
    }
}
