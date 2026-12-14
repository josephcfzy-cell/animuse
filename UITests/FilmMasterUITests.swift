import XCTest

final class FilmMasterUITests: XCTestCase {
    func testAppendSplitApplyAndUndoMaster() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open","advanced-timeline"]
        app.launch()
        let timeline = app.buttons["timeline.production"]
        XCTAssertTrue(timeline.waitForExistence(timeout:15))
        if !timeline.isHittable { app.scrollViews["timeline.transport"].firstMatch.swipeLeft() }
        timeline.tap()
        let master = app.buttons["production.master"]
        XCTAssertTrue(master.waitForExistence(timeout:5)); master.tap()
        let append = app.buttons["master.append"]
        XCTAssertTrue(append.waitForExistence(timeout:5)); append.tap()
        let save = app.buttons["master.cut.save"]
        XCTAssertTrue(save.waitForExistence(timeout:5)); save.tap()
        let first = app.buttons["master.cut.0"]
        XCTAssertTrue(first.waitForExistence(timeout:5))
        if !first.isHittable { app.swipeUp() }
        first.tap()
        let split = app.buttons["master.split"]
        XCTAssertTrue(split.waitForExistence(timeout:5))
        if !split.isHittable { app.swipeUp() }
        split.tap()
        XCTAssertTrue(app.buttons["master.cut.1"].waitForExistence(timeout:5))
        app.buttons["master.apply"].tap()
        let undo = app.buttons["撤销"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout:5))
        undo.tap()
        XCTAssertTrue(app.buttons["重做"].firstMatch.isEnabled)
    }
}
