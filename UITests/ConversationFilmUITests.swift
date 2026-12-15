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

    func testExpandedConversationUsesTheSameComposer() {
        let app = launch()
        let expand = app.buttons["chat.expand"]
        XCTAssertTrue(expand.waitForExistence(timeout: 10))
        expand.tap()
        XCTAssertTrue(element("chat.expanded.title", in: app).waitForExistence(timeout: 5))
        let input = element("chat.input", in: app)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "chat.input").count, 1)
        input.tap()
        input.typeText("工具清单")
        app.buttons["chat.send"].tap()
        XCTAssertTrue(app.staticTexts["工具清单"].waitForExistence(timeout: 15))
        XCTAssertTrue(element("chat.expanded.title", in: app).exists)
        XCTAssertTrue(app.buttons["chat.send"].exists)
        app.buttons["关闭"].tap()
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        XCTAssertTrue(element("chat.canvas", in: app).exists)
    }

    func testTaskSwitchKeepsDraftAndHistory() {
        let app = launch()
        let new = app.buttons["chat.task.new"], tasks = app.buttons["chat.tasks"]
        let input = element("chat.input", in: app)
        let prompt = "挥挥手，然后跳两下", draft = "再向右走两步"
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        XCTAssertTrue(new.isHittable && new.isEnabled, "New task must not be buried in a menu.")
        new.tap()
        input.tap()
        input.typeText(prompt)
        app.buttons["chat.send"].tap()
        let undo = app.buttons["chat.arrow.uturn.backward"]
        let deadline = Date().addingTimeInterval(40)
        while Date() < deadline && (!undo.exists || !undo.isEnabled || !new.exists || !new.isEnabled) {
            usleep(200_000)
        }
        XCTAssertTrue(undo.isEnabled && new.isEnabled)
        input.tap()
        input.typeText(draft)
        // The compact picker remains reachable with the keyboard up.
        tasks.tap()
        XCTAssertTrue(app.navigationBars["任务会话"].waitForExistence(timeout: 5))
        let row = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'chat.task.select.' AND value CONTAINS '当前任务'"
        )).firstMatch
        let list = element("chat.tasks.list", in: app)
        if !row.waitForExistence(timeout: 2) { list.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let firstID = row.identifier
        let create = app.buttons["chat.task.create"]
        if !create.exists || !create.isHittable { list.swipeDown() }
        create.tap()
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        XCTAssertFalse((input.value as? String ?? "").contains(draft))
        XCTAssertTrue(undo.isEnabled, "Changing conversations must retain this document's undo stack.")
        XCTAssertTrue(element("chat.canvas", in: app).exists)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "chat.input").count, 1)
        app.buttons["更多"].tap()
        app.buttons["chat.history"].tap()
        XCTAssertTrue(element("chat.history.empty", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[prompt].exists)
        app.buttons["关闭"].tap()
        tasks.tap()
        let first = app.buttons[firstID]
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        if !first.exists || !first.isHittable { list.swipeUp() }
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        XCTAssertTrue((input.value as? String ?? "").contains(draft))
        app.buttons["更多"].tap()
        app.buttons["chat.history"].tap()
        XCTAssertTrue(app.staticTexts[prompt].waitForExistence(timeout: 5))
        app.buttons["关闭"].tap()
        // Leave an empty task for any subsequent test in the same installation.
        new.tap()
        XCTAssertFalse((input.value as? String ?? "").contains(draft))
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
