import XCTest

final class RigGraphUITests: XCTestCase {
    func testSwitchReleaseAndJointLock() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-planner.kind", "builtin", "-ui-test-open", "advanced-bones", "-ui-test-paused"]
        app.launch()
        let open = app.buttons["boneSpace.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        if !open.isHittable { app.buttons["chainIK.open"].swipeUp() }
        open.tap()
        XCTAssertTrue(app.navigationBars["父级动画 · 跳过 IK"].waitForExistence(timeout: 6))
        let lock = app.switches["boneSpace.lock"].firstMatch
        if !lock.isHittable { app.swipeUp() }
        XCTAssertTrue(lock.waitForExistence(timeout: 5))
        let prior = lock.value as? String
        lock.tap()
        XCTAssertNotEqual(prior, lock.value as? String)
        let release = app.buttons["boneSpace.release"]
        if !release.isHittable { app.swipeUp() }
        XCTAssertTrue(release.waitForExistence(timeout: 4))
        release.tap()
        let key = app.buttons["boneSpace.remove"].firstMatch
        if !key.isHittable { app.swipeUp() }
        XCTAssertTrue(key.waitForExistence(timeout: 4))
        key.tap()
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: key)
        XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 5), .completed)
        app.buttons["boneSpace.undo"].tap()
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        let evidence = XCTAttachment(screenshot: app.screenshot())
        evidence.name = "Parent-release-and-FK-lock"
        evidence.lifetime = .keepAlways
        add(evidence)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.navigationBars["父级动画 · 跳过 IK"].buttons["完成"].tap()
    }
}
