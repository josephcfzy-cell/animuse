import XCTest

/// Native-only smoke check. No API key, microphone, speech provider or project export.
final class FilmScoreAuditionUITests: XCTestCase {
    func testPreviewAndStopBeforeCreatingAProject() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "home", "-ui-test-paused"]
        app.launch()
        func reveal(_ control: XCUIElement) {
            for _ in 0..<10 where !control.isHittable {
                let sheet = app.scrollViews.containing(.button, identifier: "film.copyDraft").firstMatch
                let setup = app.scrollViews.containing(.button, identifier: "film.example").firstMatch
                if sheet.exists { sheet.swipeUp() }
                else if setup.exists { setup.swipeUp() }
                else { app.swipeUp() }
            }
            XCTAssertTrue(control.isHittable)
        }
        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 15))
        app.buttons["更多"].tap()
        let entry = app.buttons["chat.shortFilm"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        entry.tap()
        let example = app.buttons["film.example"]
        XCTAssertTrue(example.waitForExistence(timeout: 10))
        example.tap()
        let offline = app.buttons["离线模板"]
        reveal(offline)
        offline.tap()
        app.buttons["film.generate"].tap()
        let create = app.buttons["film.create"]
        XCTAssertTrue(create.waitForExistence(timeout: 15))
        let score = app.switches.matching(identifier: "film.score").firstMatch
        reveal(score)
        let play = app.buttons["film.scoreAudition"]
        XCTAssertFalse(play.exists)
        score.tap()
        let style = app.descendants(matching: .any).matching(identifier: "film.scoreStyle").firstMatch
        reveal(style)
        style.tap()
        let warm = app.buttons["温暖琴声"]
        XCTAssertTrue(warm.waitForExistence(timeout: 5))
        warm.tap()
        reveal(play)
        XCTAssertTrue(play.isEnabled)
        let initial = play.label
        play.tap()
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "停止试听"),
                                               object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 40), .completed)
        play.tap()
        let stopped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", initial), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [stopped], timeout: 5), .completed)
        XCTAssertEqual(app.switches.matching(identifier: "film.narrate").firstMatch.value as? String, "0")
        XCTAssertTrue(create.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
