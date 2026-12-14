import XCTest

/// Offline by design: this suite must never spend API credits or ask for a microphone.
final class ShortFilmUITests: XCTestCase {
    private func home() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "home"]
        app.launch()
        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 15))
        app.buttons["更多"].tap()
        XCTAssertTrue(app.buttons["chat.shortFilm"].waitForExistence(timeout: 8))
        return app
    }

    private func reveal(_ control: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !control.isHittable {
            let scroll = app.scrollViews.containing(.button, identifier: "film.example").firstMatch
            let review = app.scrollViews.containing(.button, identifier: "film.copyDraft").firstMatch
            if review.exists { review.swipeUp() }
            else if scroll.exists { scroll.swipeUp() }
            else { app.swipeUp() }
        }
        XCTAssertTrue(control.isHittable)
    }

    func testOfflineStoryboardCanCreateANewEditableProject() {
        let app = home()
        app.buttons["chat.shortFilm"].tap()
        let example = app.buttons["film.example"]
        XCTAssertTrue(example.waitForExistence(timeout: 10))
        example.tap()
        let offline = app.buttons["离线模板"]
        XCTAssertTrue(offline.waitForExistence(timeout: 5))
        reveal(offline, in: app)
        offline.tap()

        let generate = app.buttons["film.generate"]
        reveal(generate, in: app)
        generate.tap()

        let titleField = app.descendants(matching: .any).matching(identifier: "film.title").firstMatch
        XCTAssertTrue(titleField.waitForExistence(timeout: 12))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "film.shot.0.title").firstMatch.exists)
        guard let title = titleField.value as? String, !title.isEmpty else {
            XCTFail("Expected the generated short-film title")
            return
        }

        let create = app.buttons["film.create"]
        reveal(create, in: app)
        create.tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["film.cancel"])
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 15), .completed)
        let renamed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@",title),
                                                object: app.buttons["chat.document"])
        XCTAssertEqual(XCTWaiter.wait(for:[renamed],timeout:12),.completed)
    }

    func testCinemaCutAndScoreFromAdvancedAI() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-ai"]
        app.launch()
        let entry = app.buttons["editor.shortFilm"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        entry.tap()
        let example = app.buttons["film.example"]
        XCTAssertTrue(example.waitForExistence(timeout: 10))
        example.tap()
        let wide = app.buttons["宽银幕 16:9"]
        reveal(wide, in: app)
        wide.tap()
        let offline = app.buttons["离线模板"]
        reveal(offline, in: app)
        offline.tap()
        app.buttons["film.generate"].tap()
        let spec = app.staticTexts["film.reviewFormat.spec"]
        XCTAssertTrue(spec.waitForExistence(timeout: 10))
        XCTAssertTrue(spec.label.contains("1920") && spec.label.contains("24 fps"))
        let linked = app.descendants(matching: .any).matching(identifier: "film.reviewContinuity").firstMatch
        reveal(linked, in: app)
        reveal(app.buttons["film.motion"], in: app)
        let shorter = app.buttons["film.shot.0.shorter"]
        reveal(shorter, in: app)
        let length = app.staticTexts["film.shot.0.length"]
        let original = length.label
        shorter.tap()
        XCTAssertNotEqual(length.label, original)
        app.buttons["film.shot.0.longer"].tap()
        XCTAssertEqual(length.label, original)
        let characterView = app.descendants(matching: .any).matching(identifier: "film.shot.0.characterView").firstMatch
        reveal(characterView, in: app)
        let score = app.switches.matching(identifier: "film.score").firstMatch
        reveal(score, in: app)
        let voice = app.switches.matching(identifier: "film.narrate").firstMatch
        XCTAssertEqual(voice.value as? String, "0")
        XCTAssertEqual(score.value as? String, "0")
        score.tap()
        XCTAssertEqual(score.value as? String, "1")
        XCTAssertEqual(voice.value as? String, "0")
        app.buttons["film.create"].tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                                 object: app.buttons["film.cancel"])
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 25), .completed)
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Must run on a Metal-capable iOS device; a mock export is not evidence of a deliverable MP4.
    func testExplicitShortFilmMP4Delivery() {
        let app = home()
        app.buttons["chat.shortFilm"].tap()
        let example = app.buttons["film.example"]
        XCTAssertTrue(example.waitForExistence(timeout: 10))
        example.tap()
        let offline = app.buttons["离线模板"]
        reveal(offline, in: app)
        offline.tap()
        app.buttons["film.generate"].tap()
        XCTAssertTrue(app.buttons["film.create"].waitForExistence(timeout: 15))
        let score = app.switches["film.score"]
        reveal(score, in: app)
        score.tap()
        XCTAssertEqual(score.value as? String, "1")
        let direct = app.switches["film.directExport"]
        reveal(direct, in: app)
        XCTAssertEqual(direct.value as? String, "0")
        direct.tap()
        XCTAssertEqual(app.buttons["film.create"].label, "创建并导出")
        app.buttons["film.create"].tap()
        XCTAssertTrue(app.buttons["分享导出结果"].waitForExistence(timeout: 180))
    }

    func testMiMoSettingsHasAnEmptySecureEditorAndRejectsPlanKeys() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "settings"]
        app.launch()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 15))
        let entry = app.buttons["mimo.settings"]
        reveal(entry, in: app)
        entry.tap()
        let key = app.secureTextFields.matching(identifier: "mimo.key").firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 8))
        // Never read a saved key, change settings, or request a sample in this suite.
        XCTAssertFalse((key.value as? String ?? "").contains("•"))
        XCTAssertFalse(app.buttons["mimo.save"].isEnabled)
        key.tap()
        key.typeText("tp-dummy")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "mimo.planUnsupported")
            .firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["mimo.save"].isEnabled)
        app.buttons["mimo.close"].tap()
        let discard = app.alerts.buttons["放弃并返回"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
    }

    func testMiMoIsExplicitAndResetsWhenNarrationIsTurnedOff() {
        continueAfterFailure = false
        let app = home()
        app.buttons["chat.shortFilm"].tap()
        let example = app.buttons["film.example"]
        XCTAssertTrue(example.waitForExistence(timeout: 10))
        example.tap()
        let offline = app.buttons["离线模板"]
        reveal(offline, in: app)
        offline.tap()
        app.buttons["film.generate"].tap()
        XCTAssertTrue(app.buttons["film.create"].waitForExistence(timeout: 12))
        let voice = app.switches.matching(identifier: "film.narrate").firstMatch
        reveal(voice, in: app)
        XCTAssertEqual(voice.value as? String, "0")
        voice.tap()
        let provider = app.segmentedControls["film.provider"]
        let cloud = provider.buttons["小米 MiMo"]
        reveal(cloud, in: app)
        XCTAssertTrue(provider.buttons["系统语音"].isSelected)
        cloud.tap()
        let settings = app.buttons["film.mimoSettings"]
        reveal(settings, in: app)
        settings.tap()
        let back = app.buttons["mimo.close"]
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        back.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        voice.tap()
        voice.tap()
        XCTAssertTrue(provider.buttons["系统语音"].isSelected)
        XCTAssertFalse(settings.exists)
        // No create, confirmation or audition button is pressed.
    }

    func testCancelDoesNotCreateOrSwitchProjects() {
        let app = home()
        app.buttons["chat.shortFilm"].tap()
        let cancel = app.buttons["film.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        cancel.tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: cancel)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 8), .completed)
        XCTAssertTrue(app.buttons["chat.send"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["film.create"].exists)
        app.buttons["更多"].tap()
        XCTAssertTrue(app.buttons["chat.shortFilm"].waitForExistence(timeout: 8))
    }
}
