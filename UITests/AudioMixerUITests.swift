import XCTest

/// Local UI route only. No microphone, remote voice request or external picker.
final class AudioMixerUITests: XCTestCase {
    private func reveal(_ item: XCUIElement, in app: XCUIApplication, up: Bool = true) {
        for _ in 0..<8 where !item.isHittable {
            if up { app.swipeUp() } else { app.swipeDown() }
        }
        XCTAssertTrue(item.isHittable)
    }

    private func open() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-open", "advanced-export"]
        app.launch()
        XCTAssertTrue(app.buttons["export.batch"].waitForExistence(timeout: 15))
        let mixer = app.buttons["export.mixer"]
        reveal(mixer, in: app)
        mixer.tap()
        XCTAssertTrue(app.buttons["mixer.close"].waitForExistence(timeout: 5))
        return app
    }

    func testMixerOpensFromAdvancedExport() {
        let app = open()
        reveal(app.buttons["mixer.import"], in: app)
        app.buttons["mixer.close"].tap()
        XCTAssertTrue(app.buttons["export.mixer"].waitForExistence(timeout: 5))
    }

    /// Import AudioMixerTests' Mix.animuse-pack into an isolated test
    /// container first. The initial clip has an in-point at sample 3001.
    func testSourceAutomationDraftReopensWithoutPublishing() throws {
        guard ProcessInfo.processInfo.environment["ANIMUSE_MIXER_AUTOMATION_QA"] == "1" else {
            throw XCTSkip("Requires the isolated S04 automation QA package")
        }
        let app = open()
        func expand() {
            let panel = app.descendants(matching:.any).matching(identifier:"mixer.curve").firstMatch
            reveal(panel,in:app)
            panel.tap()
        }
        expand()
        let set = app.buttons["mixer.curve.set"]
        reveal(set,in:app)
        XCTAssertTrue(set.isEnabled)
        set.tap()
        let key = app.buttons["mixer.curve.key.3001"]
        reveal(key,in:app)
        app.buttons["mixer.close"].tap()
        app.buttons["export.mixer"].tap()
        let status = app.descendants(matching:.any).matching(identifier:"mixer.status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout:5))
        XCTAssertTrue(status.label.contains("尚未应用"))
        expand()
        reveal(key,in:app)
        key.tap()
        let remove = app.buttons["mixer.curve.remove"]
        reveal(remove,in:app,up:false)
        remove.tap()
        XCTAssertFalse(key.exists)
    }

    /// Only on an isolated test device: first import the supplied mixed QA pack
    /// as the current project, then opt into writing a new master in that copy.
    func testCopyMuteAndApplyOnImportedPack() throws {
        guard ProcessInfo.processInfo.environment["ANIMUSE_MIXER_QA"] == "1" else {
            throw XCTSkip("Requires an isolated test container with the three-clip mixer QA project")
        }
        let app = open()
        let copy = app.buttons["mixer.duplicate"]
        reveal(copy, in: app)
        copy.tap()
        let mute = app.switches["mixer.mute"]
        reveal(mute, in: app, up: false)
        mute.tap()
        let publish = app.buttons["mixer.publish"]
        reveal(publish, in: app, up: false)
        publish.tap()
        let status = app.descendants(matching: .any).matching(identifier: "mixer.status").firstMatch
        let printed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已应用到工程音轨'"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [printed], timeout: 30), .completed)
        app.buttons["mixer.close"].tap()
        app.buttons["export.mixer"].tap()
        reveal(app.buttons["mixer.clip.3"], in: app)
    }
}

extension AudioMixerUITests {
    /// Import Submix.animuse-pack first. The selected bus has three members,
    /// starts non-solo and already has nontrivial project-clock automation.
    func testSoloBusReopensAsDraft() throws {
        guard ProcessInfo.processInfo.environment["ANIMUSE_BUS_QA"] == "1" else {
            throw XCTSkip("Requires isolated Submix.animuse-pack")
        }
        let app = open()
        func element(_ id:String) -> XCUIElement {
            app.descendants(matching:.any).matching(identifier:id).firstMatch
        }
        let panel = element("mixer.buses")
        reveal(panel,in:app)
        panel.tap()
        let members = element("mixer.bus.members")
        reveal(members,in:app)
        XCTAssertTrue(members.label.contains("1、3、4"))
        let solo = app.switches["mixer.bus.solo"]
        reveal(solo,in:app)
        solo.tap()
        reveal(element("mixer.bus.warning"),in:app)
        app.buttons["mixer.close"].tap()
        app.buttons["export.mixer"].tap()
        let status = element("mixer.status")
        XCTAssertTrue(status.waitForExistence(timeout:5))
        XCTAssertTrue(status.label.contains("尚未应用"))
        reveal(element("mixer.bus.warning"),in:app)
    }
}

extension AudioMixerUITests {
    /// Import StretchLong.animuse-pack in a dedicated test container first.
    func testResetTimeScaleKeepsOriginalMasterPending() throws {
        guard ProcessInfo.processInfo.environment["ANIMUSE_STRETCH_QA"] == "1" else {
            throw XCTSkip("Requires isolated StretchLong.animuse-pack")
        }
        let app = open()
        let toggle = app.descendants(matching:.any).matching(identifier:"mixer.stretch").firstMatch
        reveal(toggle,in:app); toggle.tap()
        let button = app.buttons["mixer.stretch.reset"]
        reveal(button,in:app)
        XCTAssertTrue(button.isEnabled)
        button.tap()
        XCTAssertFalse(button.isEnabled)
        app.buttons["mixer.close"].tap()
        app.buttons["export.mixer"].tap()
        let status = app.descendants(matching:.any).matching(identifier:"mixer.status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout:5))
        XCTAssertTrue(status.label.contains("尚未应用"))
    }
}
