import XCTest

/// Taps controls in Settings on a real simulator. A segmented picker that sits inside a list row
/// can look right and still not take taps, which no unit test can see.
final class SettingsTapsUITests: XCTestCase {

    func testProtocolSegmentsRespondToTaps() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open-settings"]
        app.launch()

        let segments = app.segmentedControls.firstMatch
        XCTAssertTrue(segments.waitForExistence(timeout: 20), "the protocol segments did not appear")
        let auto = segments.buttons["自动"]
        let openai = segments.buttons["OpenAI 兼容"]
        let anthropic = segments.buttons["Anthropic"]
        for b in [auto, openai, anthropic] { XCTAssertTrue(b.waitForExistence(timeout: 5), "missing segment \(b)") }
        XCTAssertTrue(auto.isSelected, "自动 should be selected first")

        anthropic.tap()
        XCTAssertTrue(becomesSelected(anthropic), "tapping Anthropic did not select it")
        openai.tap()
        XCTAssertTrue(becomesSelected(openai) && !anthropic.isSelected, "tapping OpenAI 兼容 did not select it")
        auto.tap()
        XCTAssertTrue(becomesSelected(auto) && !openai.isSelected, "tapping 自动 did not select it")
    }

    private func becomesSelected(_ element: XCUIElement) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: 4) == .completed
    }
}
