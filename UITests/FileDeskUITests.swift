import XCTest

/// Disposable simulator container. There is deliberately no system share tap,
/// iCloud entitlement, live model, address, or permission prompt in this run.
final class FileDeskUITests:XCTestCase {
    func testPackReviewCancelThenGenerateLocalCopy() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-planner.kind","builtin","-ui-test-open","home","-ui-test-paused"]
        app.launch()
        let field = app.descendants(matching:.any).matching(identifier:"chat.input").firstMatch
        let confirm = app.buttons["fileDesk.confirm.pack"]
        let share = app.buttons["fileDesk.share"]
        let done = app.buttons["fileDesk.done"]
        let cancel = app.buttons["studioExport.cancel"]
        let undo = app.buttons["chat.arrow.uturn.backward"]
        func request() {
            XCTAssertTrue(field.waitForExistence(timeout:20))
            field.tap(); field.typeText("打包当前工程")
            let send = app.buttons["chat.send"]
            let ready = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND isEnabled == true"),object:send)
            XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:8),.completed)
            send.tap()
            XCTAssertTrue(confirm.waitForExistence(timeout:12))
            XCTAssertFalse(share.exists)
            XCTAssertFalse(done.exists)
        }
        func closed(_ element:XCUIElement) {
            let away = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:element)
            XCTAssertEqual(XCTWaiter.wait(for:[away],timeout:10),.completed)
        }
        request()
        cancel.tap(); closed(confirm)
        XCTAssertFalse(share.exists)
        XCTAssertFalse(app.buttons["分享导出结果"].exists)
        XCTAssertFalse(undo.isEnabled)
        request()
        for _ in 0..<4 where !confirm.isHittable { app.swipeUp() }
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        XCTAssertTrue(share.waitForExistence(timeout:30))
        XCTAssertTrue(done.waitForExistence(timeout:10))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        done.tap(); closed(share)
        XCTAssertFalse(undo.isEnabled)
        XCTAssertFalse(app.buttons["chat.xmark.circle"].exists)
    }
}
