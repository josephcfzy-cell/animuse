import XCTest

/// Uses only the built-in director and native renderer. Run on a Metal-capable
/// simulator/device in the isolated acceptance app, not a personal container.
final class ConversationFilmUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-planner.kind", "builtin", "-ui-test-open", "home", "-ui-test-paused"]
        app.launch()
        XCTAssertTrue(app.buttons["chat.send"].waitForExistence(timeout: 20))
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testOneSentenceProducesPlayableMP4WithoutLeavingChat() {
        let app = launch()
        let canvas = element("chat.canvas", in: app)
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        let input = element("chat.input", in: app)
        input.tap()
        input.typeText("生成一段 6 秒的武松打虎动画短片")
        app.buttons["chat.send"].tap()
        XCTAssertTrue(element("chat.agent.status", in: app).waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["高级模式"].exists)
        XCTAssertTrue(app.buttons["chat.agent.play"].waitForExistence(timeout: 240),
                      "The player must not be linked to a plan or a file that is still rendering.")
        XCTAssertTrue(app.buttons["chat.agent.share"].exists)
        XCTAssertTrue(canvas.exists)
        XCTAssertTrue(input.exists)
        XCTAssertFalse(element("chat.agent.failure", in: app).exists)
        app.buttons["chat.agent.play"].tap()
        XCTAssertTrue(element("chat.agent.player", in: app).waitForExistence(timeout: 15))
    }

    func testManualToolCanOpenWithoutChangingMode() {
        let app = launch()
        let input = element("chat.input", in: app)
        let more = app.buttons["更多"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        XCTAssertFalse(app.buttons["高级模式"].exists)
        let timeline = app.buttons["chat.drawer.timeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 10))
        timeline.tap()
        XCTAssertTrue(element("chat.canvas.edit", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(input.exists, "Opening a tool must not replace the conversation.")
    }
}
