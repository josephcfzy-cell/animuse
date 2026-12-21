import XCTest

final class WorkspaceInteractionUITests: XCTestCase {
    private func launch(_ appearance: String, playing: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "home", "-planner.kind", "cloud", "-animuse.appearance", appearance]
        if !playing { app.launchArguments += ["-ui-test-paused"] }
        app.launch()
        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 30))
        return app
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testClearBoardExecutesWithoutCloudOrClarification() {
        let app = launch("light")
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("清空画板")
        app.buttons["chat.send"].tap()
        let reply = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "已清空画布")).firstMatch
        let blank = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "画布已经是空白")).firstMatch
        let done = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in reply.exists || blank.exists }, object: app)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 15), .completed)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "请确认一下范围")).firstMatch.exists)
        if reply.exists { XCTAssertTrue(app.buttons["chat.arrow.uturn.backward"].isEnabled) }
        keep(app, "clear-board-result")
    }

    func testSecondTextCommandAfterClearWhilePlaying() {
        let app = launch("light", playing: true)
        let input = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("清空画板")
        app.buttons["chat.send"].tap()
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in input.isEnabled }, object: input)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: 15), .completed)
        input.tap()
        input.typeText("播放")
        app.buttons["chat.send"].tap()
        let command = app.staticTexts.matching(NSPredicate(format: "label == %@", "播放")).firstMatch
        XCTAssertTrue(command.waitForExistence(timeout: 15))
        let unlocked = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in input.isEnabled }, object: input)
        XCTAssertEqual(XCTWaiter().wait(for: [unlocked], timeout: 15), .completed)
        keep(app, "second-command-after-clear")
    }

    func testMoreMenuIsolatedDuringPlayback() {
        let app = launch("light", playing: true)
        for _ in 0..<3 {
            app.buttons["更多"].tap()
            let gear = app.buttons["chat.gearshape"]
            XCTAssertTrue(gear.waitForExistence(timeout: 8))
            XCTAssertTrue(gear.isHittable)
            gear.tap()
            XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 10))
            app.buttons["完成"].tap()
            XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 10))
        }
        app.buttons["更多"].tap()
        XCTAssertTrue(app.buttons["chat.more.close"].waitForExistence(timeout: 8))
        keep(app, "more-menu-light")
        app.buttons["chat.more.close"].tap()
        XCTAssertFalse(app.buttons["chat.gearshape"].exists)
    }

    func testSettingsLightAndDark() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance)
            app.buttons["更多"].tap()
            app.buttons["chat.gearshape"].tap()
            let glm = app.buttons["GLM"]
            XCTAssertTrue(glm.waitForExistence(timeout: 15))
            XCTAssertTrue(glm.isHittable)
            XCTAssertTrue(app.secureTextFields["cloud.key"].exists)
            keep(app, "settings-" + appearance)
            glm.tap()
            let protocolButton = app.buttons["cloud.protocol.openAI"]
            XCTAssertTrue(protocolButton.isHittable)
            protocolButton.tap()
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: protocolButton)
            XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: 5), .completed)
            app.terminate()
        }
    }
}
