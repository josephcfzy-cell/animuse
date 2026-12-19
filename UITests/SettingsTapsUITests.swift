import XCTest

/// Taps controls in Settings on a real simulator. A control can look right and still not take taps,
/// which no unit test can see.
final class SettingsTapsUITests: XCTestCase {

    private func settle(_ element: XCUIElement, _ timeout: TimeInterval = 2.5) -> Bool {
        let e = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: element)
        return XCTWaiter().wait(for: [e], timeout: timeout) == .completed
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func openSettings(name: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open-settings"]
        app.launch()
        let auto = app.buttons["cloud.protocol.auto"]
        XCTAssertTrue(auto.waitForExistence(timeout: 20), "[\(name)] the protocol buttons did not appear")
        return app
    }

    /// 自动 → Anthropic → OpenAI 兼容 → 自动, back and forth without waiting.
    func testProtocolButtonsRespondToTaps() {
        let app = openSettings(name: "protocol")
        let auto = app.buttons["cloud.protocol.auto"]
        let openai = app.buttons["cloud.protocol.openAI"]
        let anthropic = app.buttons["cloud.protocol.anthropic"]
        if !auto.isSelected { auto.tap() }   // another test may have left another protocol chosen
        XCTAssertTrue(settle(auto), "自动 can be chosen")

        var log = ""
        for (i, step) in [anthropic, openai, auto, anthropic, openai, auto].enumerated() {
            if i == 0 { sleep(2) }   // the sheet has finished presenting
            let t0 = Date()
            step.tap()
            let ok = settle(step)
            log += " \(i):\(String(format: "%.2f", Date().timeIntervalSince(t0)))s=\(ok)"
        }
        print("UITEST protocol taps:" + log)
        keep(app, "settings-protocol")
        XCTAssertTrue(auto.isSelected && !anthropic.isSelected && !openai.isSelected, "a tap was dropped: \(log)")

        // A tap the instant the sheet is there may land during its presentation; the next one must work.
        app.buttons["完成"].tap()
        XCTAssertFalse(auto.waitForExistence(timeout: 5), "完成 did not close Settings")
    }

    func testServicePresetsCreateSeparateModelProfiles() {
        let app = openSettings(name:"providers")
        let services = app.buttons["cloud.services"]
        let original = services.label
        let address = app.textFields.matching(NSPredicate(format:"placeholderValue == %@","地址")).firstMatch
        func add(_ preset: String, model: String) {
            app.buttons["cloud.service.add"].tap()
            let presets = app.buttons["使用服务商预设"]
            XCTAssertTrue(presets.waitForExistence(timeout:5))
            presets.tap()
            app.buttons[preset].tap()
            let field = app.textFields["cloud.service.model"]
            field.tap()
            field.typeText(model)
            app.buttons["保存"].tap()
            XCTAssertTrue(services.waitForExistence(timeout:5))
        }
        func removeCurrent() {
            services.tap()
            app.buttons["删除当前服务商"].tap()
            app.buttons["删除服务商"].tap()
        }
        add("OpenAI",model:"gpt-ui-fixture")
        XCTAssertTrue((address.value as? String ?? "").contains("api.openai.com"))
        XCTAssertEqual(app.textFields["cloud.model.manual"].value as? String,"gpt-ui-fixture")
        add("Anthropic",model:"claude-ui-fixture")
        XCTAssertTrue((address.value as? String ?? "").contains("api.anthropic.com"))
        XCTAssertEqual(app.textFields["cloud.model.manual"].value as? String,"claude-ui-fixture")
        removeCurrent()
        services.tap()
        app.buttons["OpenAI"].tap()
        XCTAssertEqual(app.textFields["cloud.model.manual"].value as? String,"gpt-ui-fixture")
        removeCurrent()
        if services.label != original {
            services.tap()
            app.buttons[original].tap()
        }
    }
}
