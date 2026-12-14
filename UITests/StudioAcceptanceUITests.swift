import XCTest

/// Built-in commands only. The acceptance runner also uses an independent bundle
/// ID, an empty container and no iCloud entitlement. Never send a cloud request.
final class StudioAcceptanceUITests: XCTestCase {
    private func open() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-planner.kind", "builtin", "-ui-test-open", "home", "-ui-test-paused"]
        app.launch()
        XCTAssertTrue(app.buttons["chat.send"].waitForExistence(timeout: 20))
        return app
    }

    private func send(_ text: String, to app: XCUIApplication) {
        let field = app.descendants(matching: .any).matching(identifier: "chat.input").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText(text)
        let send = app.buttons["chat.send"]
        wait(send, enabled: true)
        send.tap()
    }

    private func wait(_ element: XCUIElement, enabled: Bool) {
        let check = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: enabled ? "exists == true AND isEnabled == true" :
                                                    "exists == true AND isEnabled == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: 12), .completed)
    }

    private func dismiss(_ button: XCUIElement) {
        XCTAssertTrue(button.waitForExistence(timeout: 12))
        button.tap()
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 8), .completed)
    }

    private func inspect(_ name: String, in app: XCUIApplication, present: Bool) {
        send("检查图层 " + name, to: app)
        let result = app.descendants(matching: .any).matching(identifier: "studioInspect.text").firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        let contents = result.label + " " + (result.value as? String ?? "")
        let expected = present ? [name, "2 稿", "3 切点", "0→0", "12→1", "20→0"] : ["未找到唯一匹配项"]
        for s in expected { XCTAssertTrue(contents.contains(s), "Expected inspector to include " + s) }
        if present {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "Local-XSheet-Readback"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        dismiss(app.buttons["studioInspect.done"])
    }

    func testReviewCancelApplyUndoRedoAndReopenExposure() {
        let app = open()
        let undo = app.buttons["chat.arrow.uturn.backward"]
        let redo = app.buttons["chat.arrow.uturn.forward"]
        let name = "QA" + String(UUID().uuidString.prefix(7))
        let prompt = "新建画格轨 " + name + "；曝光表 " + name + " 12 帧起 8 帧 空白"
        wait(undo, enabled: false)
        send(prompt, to: app)
        XCTAssertTrue(app.buttons["studioReview.apply"].waitForExistence(timeout: 20))
        dismiss(app.buttons["studioReview.cancel"])
        wait(undo, enabled: false)
        inspect(name, in: app, present: false)
        send(prompt, to: app)
        XCTAssertTrue(app.buttons["studioReview.apply"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.images["修改后画面"].waitForExistence(timeout: 25), "The real Metal preview must render.")
        app.buttons["原工程"].tap()
        XCTAssertTrue(app.images["原工程画面"].waitForExistence(timeout: 25))
        dismiss(app.buttons["studioReview.apply"])
        wait(undo, enabled: true)
        inspect(name, in: app, present: true)
        undo.tap()
        wait(undo, enabled: false)
        wait(redo, enabled: true)
        inspect(name, in: app, present: false)
        redo.tap()
        wait(undo, enabled: true)
        inspect(name, in: app, present: true)
        // Backgrounding invokes the ordinary save flush before relaunch.
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8) || app.state == .runningBackgroundSuspended)
        app.terminate()
        app.launch()
        inspect(name, in: app, present: true)
        wait(undo, enabled: false)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testEXRRequestMustWaitForConsentAndCanCancel() {
        let app = open()
        send("导出 EXR ACEScg", to: app)
        XCTAssertTrue(app.buttons["studioExport.confirm"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["分享导出结果"].exists)
        dismiss(app.buttons["studioExport.cancel"])
        XCTAssertFalse(app.buttons["分享导出结果"].exists)
        XCTAssertFalse(app.buttons["chat.xmark.circle"].exists)
        wait(app.buttons["chat.arrow.uturn.backward"], enabled: false)
    }
}
