import XCTest

/// Taps controls in Settings on a real simulator. A control can look right and still not take taps,
/// which no unit test can see.
final class SettingsTapsUITests: XCTestCase {

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func becomesSelected(_ element: XCUIElement, _ timeout: TimeInterval = 2) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    func testProtocolSegmentsRespondToTaps() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open-settings"]
        app.launch()

        let segments = app.segmentedControls.firstMatch
        XCTAssertTrue(segments.waitForExistence(timeout: 20), "the protocol segments did not appear")
        sleep(2)   // let the sheet finish presenting
        let auto = segments.buttons["自动"]
        let openai = segments.buttons["OpenAI 兼容"]
        let anthropic = segments.buttons["Anthropic"]
        for b in [auto, openai, anthropic] { XCTAssertTrue(b.exists, "missing segment \(b)") }
        print("UITEST segments frame \(segments.frame) | auto \(auto.frame) | openai \(openai.frame) | anthropic \(anthropic.frame) | selected at start: auto=\(auto.isSelected) openai=\(openai.isSelected) anthropic=\(anthropic.isSelected)")
        print("UITEST collection: \(app.collectionViews.firstMatch.exists) sheets: \(app.sheets.count) navbars: \(app.navigationBars.count)")
        attach(app, "1-before")

        var method = ""
        anthropic.tap()
        if becomesSelected(anthropic) { method = "element tap" }
        attach(app, "2-after-element-tap")
        print("UITEST after element tap: anthropic selected=\(anthropic.isSelected) auto=\(auto.isSelected)")

        if method.isEmpty {
            // A tap where the segment says it is.
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: anthropic.frame.midX, dy: anthropic.frame.midY)).tap()
            if becomesSelected(anthropic) { method = "screen coordinate" }
            attach(app, "3-after-coordinate-tap")
            print("UITEST after coordinate tap: anthropic selected=\(anthropic.isSelected)")
        }
        if method.isEmpty {
            segments.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
            if becomesSelected(anthropic) { method = "control offset" }
            attach(app, "4-after-offset-tap")
            print("UITEST after offset tap: anthropic selected=\(anthropic.isSelected)")
        }
        // Is the sheet interactive at all?
        let done = app.buttons["完成"]
        print("UITEST done button exists=\(done.exists) enabled=\(done.isEnabled)")
        XCTAssertFalse(method.isEmpty, "no tap method selected Anthropic (frames: segments \(segments.frame), anthropic \(anthropic.frame))")

        openai.tap()
        XCTAssertTrue(becomesSelected(openai) && !anthropic.isSelected, "tapping OpenAI 兼容 did not select it")
        auto.tap()
        XCTAssertTrue(becomesSelected(auto) && !openai.isSelected, "tapping 自动 did not select it")
    }

    /// The preset buttons fill the address and pick the protocol.
    func testQuickButtonsRespond() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open-settings"]
        app.launch()

        let address = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "地址")).firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 20), "the address field did not appear (text fields: \(app.textFields.count))")
        sleep(2)
        app.buttons["GLM"].tap()
        let filled = NSPredicate { _, _ in (address.value as? String ?? "").contains("bigmodel.cn") }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: filled, object: address)], timeout: 4), .completed,
                       "the GLM preset did not fill the address (\(address.value ?? ""))")

        let segments = app.segmentedControls.firstMatch
        let anthropic = segments.buttons["Anthropic"]
        XCTAssertTrue(anthropic.waitForExistence(timeout: 5))
        XCTAssertFalse(anthropic.isSelected, "the GLM preset keeps the protocol on 自动")
        app.buttons["Anthropic 官方"].tap()
        XCTAssertTrue(becomesSelected(anthropic), "the Anthropic preset did not select its protocol")
    }
}
