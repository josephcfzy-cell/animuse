import XCTest

final class LayerProductionUITests: XCTestCase {
    func testFinderRejectsNoMatchAndShowsExistingLayers() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-layers", "-ui-test-paused"]
        app.launch()
        let menu = app.buttons["production.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout:15))
        menu.tap()
        app.buttons["production.find.open"].tap()
        let field = app.textFields["production.find.text"]
        XCTAssertTrue(field.waitForExistence(timeout:5))
        field.tap()
        field.typeText("zz_no_production_match")
        XCTAssertTrue(app.staticTexts["没有符合条件的图层"].waitForExistence(timeout:5))
        app.buttons["关闭"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout:5))
    }
}
