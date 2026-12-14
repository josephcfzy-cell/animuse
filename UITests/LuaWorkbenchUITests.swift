import XCTest

final class LuaWorkbenchUITests: XCTestCase {
    func testLuaHandoffCannotAutoRun() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-planner.kind","builtin","-ui-test-open","home","-ui-test-paused"]
        app.launch()
        let send = app.buttons["chat.send"], undo = app.buttons["chat.arrow.uturn.backward"]
        XCTAssertTrue(send.waitForExistence(timeout:20))
        let input = app.descendants(matching:.any).matching(identifier:"chat.input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:8))
        XCTAssertTrue(undo.waitForExistence(timeout:8))
        let before = undo.isEnabled
        input.tap()
        input.typeText("open lua orbit")
        let ready = XCTNSPredicateExpectation(predicate:NSPredicate(format:"isEnabled == true"),object:send)
        XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:8),.completed)
        send.tap()
        let open = app.buttons["studioTool.open.luaOrbit"]
        XCTAssertTrue(open.waitForExistence(timeout:10))
        let preview = app.buttons["lua.preview"]
        XCTAssertFalse(preview.exists)
        open.tap()
        XCTAssertTrue(preview.waitForExistence(timeout:10))
        let source = app.descendants(matching:.any).matching(identifier:"lua.source").firstMatch
        XCTAssertTrue(source.waitForExistence(timeout:5))
        XCTAssertTrue((source.value as? String ?? "").contains("math.cos"))
        XCTAssertFalse(app.buttons["lua.apply"].exists)
        XCTAssertFalse(app.staticTexts["lua.status"].exists)
        XCTAssertFalse(app.staticTexts["lua.summary"].exists)
        let attachment = XCTAttachment(screenshot:app.screenshot())
        attachment.name = "Lua-Handoff-Local-Template"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["lua.done"].tap()
        let dismissed = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:preview)
        XCTAssertEqual(XCTWaiter.wait(for:[dismissed],timeout:10),.completed)
        XCTAssertTrue(undo.waitForExistence(timeout:8))
        XCTAssertEqual(undo.isEnabled,before)
    }
}
