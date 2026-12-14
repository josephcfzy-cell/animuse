import XCTest

/// Isolated acceptance target, built-in planner only. These assertions require
/// the Apple simulator's real UIKit, accessibility hierarchy and Metal preview.
final class StudioSuiteUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-planner.kind", "builtin", "-ui-test-open", "home", "-ui-test-paused"]
        app.launch()
        XCTAssertTrue(app.buttons["chat.send"].waitForExistence(timeout:20))
        return app
    }

    private func send(_ text: String, in app: XCUIApplication) {
        let input = app.descendants(matching:.any).matching(identifier:"chat.input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:12))
        input.tap()
        input.typeText(text)
        app.buttons["chat.send"].tap()
    }

    private func tap(_ button: XCUIElement) {
        let ready = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND isEnabled == true AND isHittable == true"),object:button)
        XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:20),.completed)
        button.tap()
    }

    func testGuideWithPressureKeyIsAReviewedUndoableEdit() {
        let app = launch()
        let name = "QA" + String(UUID().uuidString.prefix(6))
        let prompt = "辅助线 \(name) 直线 100,180 到 560,340 #825AD9 宽6；基准笔触 \(name) 0:0 宽2 #5544FF；第1秒笔触键 \(name) 0:1 宽24 #EE8844"
        send(prompt,in:app)
        XCTAssertTrue(app.buttons["studioReview.apply"].waitForExistence(timeout:25))
        XCTAssertTrue(app.images["修改后画面"].waitForExistence(timeout:30))
        tap(app.buttons["studioReview.apply"])
        send("检查图层 \(name)",in:app)
        let info = app.descendants(matching:.any).matching(identifier:"studioInspect.text").firstMatch
        XCTAssertTrue(info.waitForExistence(timeout:12))
        let readback = info.label + " " + (info.value as? String ?? "")
        XCTAssertTrue(readback.contains("#5544FF") && readback.contains("#EE8844"))
        tap(app.buttons["studioInspect.done"])
        tap(app.buttons["chat.arrow.uturn.backward"])
        XCTAssertTrue(app.buttons["chat.arrow.uturn.forward"].isEnabled)
    }

    func testRangeThenSettingsDoesNotRenderOrShare() {
        let app = launch()
        send("导出 TIFF 序列 0 到 2 帧",in:app)
        let open = app.buttons["studioTool.open.frames"]
        XCTAssertTrue(open.waitForExistence(timeout:12))
        XCTAssertFalse(app.buttons["frames.confirm"].exists)
        tap(open)
        let first = app.textFields["frames.first"], last = app.textFields["frames.last"]
        XCTAssertTrue(first.waitForExistence(timeout:12))
        XCTAssertEqual(first.value as? String,"0")
        XCTAssertEqual(last.value as? String,"2")
        XCTAssertFalse(app.buttons["frames.share"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        // Deliberately do not tap the export button.
        tap(app.buttons["完成"])
    }

    func testNoDeviceAccessOrFileChooserOnOpen() {
        let app = launch()
        send("打开多人表演",in:app)
        tap(app.buttons["studioTool.open.cast"])
        XCTAssertTrue(app.buttons["cast.close"].waitForExistence(timeout:12))
        XCTAssertFalse(app.buttons["cast.stop"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tap(app.buttons["cast.close"])
        send("打开 OBJ 导入",in:app)
        tap(app.buttons["studioTool.open.mesh"])
        XCTAssertTrue(app.buttons["mesh.import"].waitForExistence(timeout:12))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
    func testShutterStereoReceiptRequiresCommit() {
        let app = launch()
        func inspection(_ prompt: String) -> String {
            send(prompt,in:app)
            let panel = app.descendants(matching:.any).matching(identifier:"studioInspect.text").firstMatch
            XCTAssertTrue(panel.waitForExistence(timeout:12))
            let text = panel.label + " " + (panel.value as? String ?? "")
            tap(app.buttons["studioInspect.done"])
            return text
        }
        XCTAssertTrue(inspection("检查AI回执").contains("no_current_commit"))
        send("摄影快门 180度 采样8 颗粒0.15 种子23 相位0；立体相机 基线64 会聚10 左右 交换",in:app)
        let button = app.buttons["studioReview.apply"]
        XCTAssertTrue(button.waitForExistence(timeout:25))
        tap(button)
        let receipt = inspection("检查AI回执")
        XCTAssertTrue(receipt.contains("committed_in_document") && receipt.contains("shutter_set") && receipt.contains("stereo_set"))
        let settings = inspection("检查摄影设置")
        XCTAssertTrue(settings.contains("180.0°") && settings.contains("交换眼序"))
        tap(app.buttons["chat.arrow.uturn.backward"])
        XCTAssertTrue(inspection("检查AI回执").contains("no_current_commit"))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
