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
        XCTAssertTrue(becomesSelected(auto), "自动 can be chosen")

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

    /// The preset buttons fill the address and pick the protocol.
    func testQuickButtonsRespond() {
        let app = openSettings(name: "buttons")
        let address = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "地址")).firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 10), "the address field did not appear")
        app.buttons["GLM"].tap()
        let filled = NSPredicate { _, _ in (address.value as? String ?? "").contains("bigmodel.cn") }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: filled, object: address)], timeout: 4), .completed,
                       "the GLM preset did not fill the address (\(address.value ?? ""))")
        let anthropic = app.buttons["cloud.protocol.anthropic"]
        XCTAssertFalse(anthropic.isSelected, "the GLM preset keeps the protocol on 自动")
        app.buttons["Anthropic 官方"].tap()
        XCTAssertTrue(settle(anthropic), "the Anthropic preset did not select its protocol (\(address.value ?? ""))")
        keep(app, "settings-after-presets")
        app.buttons["GLM"].tap()
        XCTAssertTrue(settle(app.buttons["cloud.protocol.auto"]), "the GLM preset brings the protocol back to 自动")
    }
}
