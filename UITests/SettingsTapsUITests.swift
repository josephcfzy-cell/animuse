import XCTest

/// Taps the protocol segments in Settings on a real simulator, in both layouts, at human speed.
final class SettingsTapsUITests: XCTestCase {

    private enum Layout { case rows, stack }

    private func open(_ layout: Layout, name: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open-settings"] + (layout == .stack ? ["-ui-test-old-layout"] : [])
        app.launch()
        let segments = app.segmentedControls.firstMatch
        XCTAssertTrue(segments.waitForExistence(timeout: 20), "[\(name)] the protocol segments did not appear")
        sleep(2)   // the sheet has finished presenting
        return app
    }

    private func settle(_ element: XCUIElement, _ timeout: TimeInterval = 2.5) -> Bool {
        let e = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: element)
        return XCTWaiter().wait(for: [e], timeout: timeout) == .completed
    }

    /// Three segments, one after another, about a second apart: what a person does when trying them out.
    private func tapThrough(_ layout: Layout, name: String, gap: UInt32) {
        let app = open(layout, name: name)
        let s = app.segmentedControls.firstMatch
        let auto = s.buttons["自动"], openai = s.buttons["OpenAI 兼容"], anthropic = s.buttons["Anthropic"]
        var log = "[\(name)] start auto=\(auto.isSelected)"
        let t0 = Date()
        anthropic.tap()
        let a = settle(anthropic)
        log += " | anthropic tapped+\(String(format: "%.2f", Date().timeIntervalSince(t0)))s selected=\(a)"
        sleep(gap)
        let t1 = Date()
        openai.tap()
        let o = settle(openai)
        log += " | openai tapped+\(String(format: "%.2f", Date().timeIntervalSince(t1)))s selected=\(o)"
        sleep(gap)
        let t2 = Date()
        auto.tap()
        let u = settle(auto)
        log += " | auto tapped+\(String(format: "%.2f", Date().timeIntervalSince(t2)))s selected=\(u)"
        print("UITEST " + log)
        XCTAssertTrue(a && o && u, "[\(name)] a tap was dropped: \(log)")
    }

    func testRowsLayoutSlowTaps() { tapThrough(.rows, name: "rows-slow", gap: 1) }
    func testRowsLayoutQuickTaps() { tapThrough(.rows, name: "rows-quick", gap: 0) }
    func testStackLayoutSlowTaps() { tapThrough(.stack, name: "stack-slow", gap: 1) }
    func testStackLayoutQuickTaps() { tapThrough(.stack, name: "stack-quick", gap: 0) }

    /// The preset buttons fill the address and pick the protocol.
    func testQuickButtonsRespond() {
        let app = open(.rows, name: "buttons")
        let address = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "地址")).firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 10), "the address field did not appear")
        app.buttons["GLM"].tap()
        let filled = NSPredicate { _, _ in (address.value as? String ?? "").contains("bigmodel.cn") }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: filled, object: address)], timeout: 4), .completed,
                       "the GLM preset did not fill the address (\(address.value ?? ""))")
        let anthropic = app.segmentedControls.firstMatch.buttons["Anthropic"]
        XCTAssertFalse(anthropic.isSelected, "the GLM preset keeps the protocol on 自动")
        app.buttons["Anthropic 官方"].tap()
        XCTAssertTrue(settle(anthropic), "the Anthropic preset did not select its protocol")
    }
}
