import XCTest

final class GeometryPresetUITests: XCTestCase {
    func testCancelAndInsertEditableVector() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-layers", "-ui-test-paused"]
        app.launch()
        let add = app.buttons["layers.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        func open() {
            add.tap()
            let item = app.buttons["geometry.open"]
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            item.tap()
            XCTAssertTrue(app.buttons["geometry.insert"].waitForExistence(timeout: 5))
        }
        open()
        app.buttons["取消"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        open()
        let name = app.textFields["geometry.name"]
        XCTAssertTrue(name.exists)
        name.tap()
        name.typeText("Shape Lab")
        app.buttons["geometry.insert"].tap()
        let shape = app.staticTexts["Shape Lab"]
        let layers = app.collectionViews.firstMatch
        for _ in 0..<6 where !shape.exists && layers.exists { layers.swipeUp() }
        XCTAssertTrue(shape.waitForExistence(timeout: 5))
    }
}
