import XCTest

final class CelExposureUITests: XCTestCase {
    func testCreateAndAddExposure() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-ai"]
        app.launch()
        let more = app.buttons["更多"]
        XCTAssertTrue(more.waitForExistence(timeout: 12))
        more.tap()
        let command = app.buttons["cels.open"]
        XCTAssertTrue(command.waitForExistence(timeout: 5))
        command.tap()
        XCTAssertTrue(app.navigationBars["逐帧画格"].waitForExistence(timeout: 5))
        app.buttons["cels.create"].tap()
        app.buttons["下一帧"].tap()
        app.buttons["在此放空白画格"].tap()
        XCTAssertTrue(app.buttons["第 1 帧"].exists)
        app.buttons["cels.draw"].tap()
        XCTAssertTrue(app.buttons["tool.draw"].isSelected)
    }
}

extension CelExposureUITests {
    func testXSheetRoundTrip() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-ai"]
        app.launch()
        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 12))
        app.buttons["更多"].tap()
        XCTAssertTrue(app.buttons["cels.open"].waitForExistence(timeout: 5))
        app.buttons["cels.open"].tap()
        XCTAssertTrue(app.buttons["cels.create"].waitForExistence(timeout: 5))
        app.buttons["cels.create"].tap()
        app.buttons["下一帧"].tap()
        app.buttons["在此放空白画格"].tap()
        app.buttons["cels.create"].tap()
        let sheet = app.descendants(matching: .any)["cels.sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        sheet.tap()
        XCTAssertTrue(app.navigationBars["多轨曝光表"].waitForExistence(timeout: 5))
        app.buttons["xsheet.all"].tap()
        app.buttons["xsheet.row.0"].tap()
        app.buttons["xsheet.extend"].tap()
        app.buttons["xsheet.row.1"].tap()
        app.buttons["xsheet.apply"].tap()
        XCTAssertTrue(app.buttons["xsheet.undo"].isEnabled)
        app.buttons["xsheet.undo"].tap()
        XCTAssertTrue(app.buttons["xsheet.redo"].isEnabled)
        app.buttons["xsheet.redo"].tap()
        app.buttons["xsheet.copy"].tap()
        app.buttons["xsheet.extend"].tap()
        app.buttons["xsheet.row.2"].tap()
        XCTAssertTrue(app.buttons["xsheet.paste"].isEnabled)
        app.buttons["xsheet.paste"].tap()
    }
}

extension CelExposureUITests {
    /// This test stops at the user-owned picker. It must be possible to open
    /// an empty document's shelf without a target track or a pre-granted URL.
    func testPortableShelfStartsWithNoConsent() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-ai"]
        app.launch()
        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout:12))
        app.buttons["更多"].tap()
        XCTAssertTrue(app.buttons["cels.open"].waitForExistence(timeout:5))
        app.buttons["cels.open"].tap()
        let shelf = app.descendants(matching:.any)["cels.portable"]
        XCTAssertTrue(shelf.waitForExistence(timeout:5))
        shelf.tap()
        let pick = app.buttons["celTransfer.choose"]
        XCTAssertTrue(pick.waitForExistence(timeout:5))
        XCTAssertTrue(pick.isEnabled)
        XCTAssertFalse(app.buttons["celTransfer.preview"].exists)
        XCTAssertFalse(app.buttons["celTransfer.commit"].exists)
    }
}
