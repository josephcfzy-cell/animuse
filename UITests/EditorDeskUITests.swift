import XCTest

/// Run on a disposable simulator. Restore bindings before the next UI suite.
final class EditorDeskUITests: XCTestCase {
    func testWorkspacePreviewCancelAndRecall() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open","advanced-layers","-ui-test-paused"]
        app.launch()
        func open() {
            XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout:15))
            app.buttons["更多"].tap()
            XCTAssertTrue(app.buttons["desk.open"].waitForExistence(timeout:4))
            app.buttons["desk.open"].tap()
            XCTAssertTrue(app.buttons["desk.cancel"].waitForExistence(timeout:5))
        }
        func presets() {
            let item = app.segmentedControls.buttons["预设"]
            XCTAssertTrue(item.waitForExistence(timeout:4)); item.tap()
        }
        let buttons = app.buttons
        open()
        presets()
        let drawing = buttons["desk.preset.原画"]
        XCTAssertTrue(drawing.waitForExistence(timeout:4)); drawing.tap()
        buttons["desk.cancel"].tap()
        XCTAssertTrue(buttons["panel.layers"].waitForExistence(timeout:4))
        open()
        presets()
        drawing.tap()
        buttons["desk.apply"].tap()
        let draw = buttons["tool.draw"]
        XCTAssertTrue(draw.waitForExistence(timeout:5)); XCTAssertTrue(draw.isSelected)
        open()
        XCTAssertTrue(app.staticTexts["desk.summary"].label.contains("左侧"))
        presets()
        let undo = buttons["撤回上次设置"]
        for _ in 0..<5 where !undo.isHittable { app.swipeUp() }
        XCTAssertTrue(undo.isHittable); undo.tap()
        buttons["desk.apply"].tap()
        XCTAssertTrue(buttons["panel.layers"].waitForExistence(timeout:5))
    }
}
