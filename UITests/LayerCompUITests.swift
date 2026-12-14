import XCTest

/// Run on the isolated UI-test launch sample, not a personal project.
final class LayerCompUITests: XCTestCase {
    func testCaptureApplyAndRestore() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-layers", "-ui-test-paused"]
        app.launch()
        func tap(_ identifier: String) {
            let item = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 12), identifier)
            item.tap()
        }
        tap("layers.comps")
        tap("comps.new")
        let title = "Pass" + String(UUID().uuidString.prefix(6))
        let field = app.textFields["comps.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText(title)
        tap("comps.save")
        tap("comps.apply." + title)
        tap("comps.restore")
        tap("comps.done")
        XCTAssertTrue(app.buttons["layers.comps"].waitForExistence(timeout: 6))
    }
}
