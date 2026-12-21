import XCTest

final class PhoneDeveloperUITests: XCTestCase {
    func testAppearanceCanSwitchWithoutLeavingSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "settings", "-ui-test-paused"]
        app.launch()
        let picker = app.descendants(matching: .any).matching(identifier: "settings.appearance").firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 15))
        for title in ["浅色", "深色", "跟随系统"] {
            picker.tap()
            let choice = app.buttons[title]
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            choice.tap()
            XCTAssertTrue(picker.exists)
        }
    }

    func testDeveloperConsoleAndConfig() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open-settings", "-ui-test-paused"]
        app.launch()
        let entry = app.buttons["developer.open"]
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 30))
        for _ in 0..<6 {
            if entry.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(entry.exists)
        entry.tap()
        XCTAssertTrue(app.navigationBars["开发调试"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.textFields["developer.search"].exists || app.staticTexts["运行状态"].exists)
        let config = app.buttons["热配置"]
        XCTAssertTrue(config.waitForExistence(timeout: 10))
        config.tap()
        app.buttons["载入示例"].tap()
        let apply = app.buttons["developer.config.apply"]
        for _ in 0..<5 { if apply.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(apply.isHittable)
        apply.tap()
        XCTAssertTrue(app.staticTexts["配置已应用，无需重新安装。"].waitForExistence(timeout: 10))
        let clear = app.buttons["清除保存配置"]
        if clear.isHittable { clear.tap() }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "phone-developer-config"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
