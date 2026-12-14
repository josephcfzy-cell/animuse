import XCTest

/// Uses an isolated app test container. Each launch has a local saved sample.
final class BatchRenderUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-export"]
        app.launch()
        let open = app.buttons["export.batch"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        open.tap()
        XCTAssertTrue(app.buttons["batch.start"].waitForExistence(timeout: 10))
        return app
    }

    private func reveal(_ control: XCUIElement, app: XCUIApplication, up: Bool = true) {
        for _ in 0..<7 where !control.isHittable {
            if up { app.swipeUp() } else { app.swipeDown() }
        }
        XCTAssertTrue(control.isHittable)
    }

    private func appendTwoAndReel(_ app: XCUIApplication) {
        let source = app.buttons["batch.add.0"]
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        reveal(source, app: app)
        source.tap()
        reveal(source, app: app)
        source.tap()
        let reel = app.buttons["batch.reel"]
        reveal(reel, app: app)
        XCTAssertTrue(app.buttons["batch.up.1"].isEnabled)
        reel.tap()
        let locked = app.buttons["batch.remove.2"]
        reveal(locked, app: app)
        XCTAssertFalse(app.buttons["batch.up.1"].exists)
        XCTAssertFalse(source.exists)
    }

    func testSavedProjectQueueSurvivesReopeningAndUnlocksOnReelRemoval() {
        let app = launch()
        XCTAssertFalse(app.buttons["batch.start"].isEnabled)
        appendTwoAndReel(app)
        app.buttons["batch.close"].tap()
        let open = app.buttons["export.batch"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        let summary = app.staticTexts["batch.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("0/3"))
        let unlock = app.buttons["batch.remove.2"]
        reveal(unlock, app: app)
        unlock.tap()
        let up = app.buttons["batch.up.1"]
        reveal(up, app: app)
        up.tap()
        let clear = app.buttons["batch.clear"]
        reveal(clear, app: app)
        clear.tap()
        XCTAssertFalse(app.buttons["batch.start"].isEnabled)
    }

    /// Set ANIMUSE_BATCH_DEVICE=1 in the UI test scheme on a Metal device.
    /// Skipped by default rather than substituting the portable receipt worker.
    func testNativeHighQualityMP4AndPassthroughReel() throws {
        guard ProcessInfo.processInfo.environment["ANIMUSE_BATCH_DEVICE"] == "1" else {
            throw XCTSkip("Requires an isolated Metal-capable iOS test device")
        }
        let app = launch()
        app.switches["batch.half"].tap()
        appendTwoAndReel(app)
        let run = app.buttons["batch.start"]
        reveal(run, app: app, up: false)
        run.tap()
        let summary = app.staticTexts["batch.summary"]
        let complete = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '3/3'"), object: summary)
        XCTAssertEqual(XCTWaiter.wait(for: [complete], timeout: 240), .completed)
        let share = app.buttons["batch.share.2"]
        reveal(share, app: app)
        XCTAssertTrue(share.isEnabled)
        XCTAssertEqual(app.state, .runningForeground)
    }
}
