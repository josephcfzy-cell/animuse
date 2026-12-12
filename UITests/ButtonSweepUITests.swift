import XCTest

/// Presses every button a screen shows (and whatever a press opens: menus, sheets), looking for
/// crashes, hangs and presses that change nothing. Presses that would delete work are skipped.
final class ButtonSweepUITests: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private struct Report {
        var pressed = 0
        var crashed: [String] = []
        var silent: [String] = []
        var slow: [String] = []
    }

    // MARK: Screens

    func testHomeButtons() {
        sweepScreen(args: [], screen: "home", hostBars: 0) { k in
            k == "#chat.slider.horizontal.3"   // Advanced mode has its own sweeps
        }
    }

    func testSettingsButtons() {
        sweepScreen(args: ["-ui-test-open", "settings"], screen: "settings", hostBars: 1) { k in
            k.contains("高级模式") || k.contains("新手引导")   // both leave the sheet; covered separately
        }
    }

    func testProjectsButtons() {
        sweepScreen(args: ["-ui-test-open", "projects"], screen: "projects", hostBars: 1) { k in
            k.contains("模板") || ["Blob 演示", "Robot", "Cat", "空白"].contains(k)   // new documents close the sheet
        }
    }

    func testChatLogButtons() {
        sweepScreen(args: ["-ui-test-open", "log"], screen: "log", hostBars: 1, extraSkip: ["清空"]) { _ in false }
    }

    func testAdvancedAIButtons() { sweepAdvanced("ai") }
    func testAdvancedLayersButtons() { sweepAdvanced("layers") }
    func testAdvancedBonesButtons() { sweepAdvanced("bones") }
    func testAdvancedPropsButtons() { sweepAdvanced("props") }
    func testAdvancedTimelineButtons() { sweepAdvanced("timeline") }
    func testAdvancedExportButtons() { sweepAdvanced("export") }

    private func sweepAdvanced(_ panel: String) {
        sweepScreen(args: ["-ui-test-open", "advanced-" + panel], screen: "advanced-" + panel, hostBars: 0) { k in
            k.hasPrefix("#panel.") || k == "返回对话" || k.contains("模板")
                || ["Blob 角色 (演示动画)", "Robot 角色", "Cat 角色", "空白画布"].contains(k)
        }
    }

    // MARK: Explicit flows the sweep cannot judge

    /// First launch: four pages, each sample runs, the last button dismisses for good.
    func testOnboardingPagesAndSamples() {
        for page in 0..<4 {
            let app = launch(["-ui-test-open", "onboarding"])
            for _ in 0..<page { app.buttons["下一页"].tap() }
            let sample = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '试一试'")).firstMatch
            if sample.exists { sample.tap() } else { app.buttons[page < 3 ? "下一页" : "开始使用"].tap() }
            sleep(4)
            XCTAssertEqual(app.state, .runningForeground, "onboarding page \(page)")
            if sample.exists {
                XCTAssertTrue(becomesTrue { !app.buttons["下一页"].exists }, "the sample should close the tour (page \(page))")
            }
        }
        let app = launch(["-ui-test-open", "onboarding"])
        for _ in 0..<3 { app.buttons["下一页"].tap() }
        app.buttons["开始使用"].tap()
        XCTAssertTrue(becomesTrue { !app.buttons["开始使用"].exists }, "开始使用 should close the tour")
    }

    func testTypedMessageRunsAndCanBeUndone() {
        let app = launch([])
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'chat.input'")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("挥挥手，然后跳两下")
        let send = app.buttons["chat.send"]
        XCTAssertTrue(send.isEnabled, "send is enabled once there is text")
        send.tap()
        let undo = app.buttons["chat.arrow.uturn.backward"]
        XCTAssertTrue(becomesTrue(timeout: 40) { undo.isEnabled }, "running the request makes Undo available")
        XCTAssertTrue(becomesTrue { app.keyboards.count == 0 }, "the keyboard goes away after sending")
        undo.tap()
        XCTAssertTrue(becomesTrue { !undo.isEnabled }, "Undo takes the change back")
        // a suggestion chip does the same without typing
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat.chip.'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        chip.tap()
        XCTAssertTrue(becomesTrue(timeout: 40) { undo.isEnabled }, "a chip runs its suggestion")
    }

    func testReplyCardOpensTheLogAndClearEmptiesIt() {
        let app = launch(["-ui-test-open", "log"])
        XCTAssertTrue(app.staticTexts["挥挥手，然后跳两下"].waitForExistence(timeout: 10))
        app.buttons["清空"].tap()
        XCTAssertTrue(becomesTrue { !app.staticTexts["挥挥手，然后跳两下"].exists }, "清空 empties the conversation")
        app.buttons["关闭"].tap()
        XCTAssertTrue(becomesTrue { !app.navigationBars["对话记录"].exists }, "关闭 leaves the log")
    }

    func testSettingsOpenTheTourAndAdvancedMode() {
        var app = launch(["-ui-test-open", "settings"])
        app.buttons["新手引导"].tap()
        XCTAssertTrue(app.buttons["下一页"].waitForExistence(timeout: 5), "新手引导 opens the tour")
        app.buttons["下一页"].tap(); app.buttons["下一页"].tap(); app.buttons["下一页"].tap()
        app.buttons["开始使用"].tap()
        XCTAssertTrue(becomesTrue { !app.buttons["开始使用"].exists })

        app = launch(["-ui-test-open", "settings"])
        let advanced = app.buttons.matching(NSPredicate(format: "label CONTAINS '高级模式'")).firstMatch
        XCTAssertTrue(advanced.waitForExistence(timeout: 10))
        advanced.tap()
        XCTAssertTrue(becomesTrue(timeout: 15) { app.buttons["返回对话"].waitForExistence(timeout: 2) }, "高级模式 opens the editor")
        app.buttons["返回对话"].tap()
        XCTAssertTrue(becomesTrue { !app.buttons["返回对话"].exists }, "返回对话 comes back to the chat")
    }

    /// Menus that need a press-and-hold: a layer row and a bone row.
    func testLayerAndBoneContextMenus() {
        for (screen, row) in [("advanced-layers", "head"), ("advanced-bones", "head")] {
            let app = launch(["-ui-test-open", screen])
            let cell = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", row)).firstMatch
            XCTAssertTrue(cell.waitForExistence(timeout: 15), "\(screen): no row named \(row)")
            cell.press(forDuration: 1.3)
            var visited = Set<String>()
            var report = Report()
            sweep(app, screen: screen + "-menu", hostBars: app.navigationBars.count, depth: 1, visited: &visited, report: &report, extraSkip: ["删除"]) { k in
                k.hasPrefix("#panel.") || k == row
            }
            finish(report, screen: screen + "-menu")
        }
    }

    /// The canvas itself: tap, drag and a long press must not take the app down.
    func testCanvasGestures() {
        let app = launch(["-ui-test-open", "advanced-props"])
        let c = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        c.tap()
        sleep(1)
        c.press(forDuration: 1.0)
        sleep(1)
        c.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)))
        sleep(1)
        XCTAssertEqual(app.state, .runningForeground, "canvas gestures")
        app.buttons["#panel.bones"].tap()
        sleep(1)
        c.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
        sleep(1)
        XCTAssertEqual(app.state, .runningForeground, "dragging a bone")
    }

    // MARK: The sweep

    private func sweepScreen(args: [String], screen: String, hostBars: Int, extraSkip: [String] = [], skip: (String) -> Bool) {
        let app = launch(args)
        var visited = Set<String>()
        var report = Report()
        sweep(app, screen: screen, hostBars: hostBars, depth: 0, visited: &visited, report: &report, extraSkip: extraSkip, skip: skip)
        finish(report, screen: screen)
    }

    private func finish(_ report: Report, screen: String) {
        print("SWEEP-RESULT \(screen): pressed \(report.pressed), crashed \(report.crashed), no-change \(report.silent.count) \(report.silent), slow \(report.slow)")
        XCTAssertTrue(report.crashed.isEmpty, "\(screen): the app went away after pressing \(report.crashed)")
    }

    private func alwaysSkip(_ k: String) -> Bool {
        ["删除", "Delete", "Trash"].contains { k.contains($0) }
    }

    /// Presses each visible button once; whatever a press opens is swept too and closed again.
    private func sweep(_ app: XCUIApplication, screen: String, hostBars: Int, depth: Int, visited: inout Set<String>,
                       report: inout Report, extraSkip: [String], skip: (String) -> Bool, limit: Int = 120) {
        let barsHere = app.navigationBars.count
        for (k, element) in visible(app) where !visited.contains(k) && report.pressed < limit {
            if !report.crashed.isEmpty { return }
            visited.insert(k)
            guard element.exists, element.isHittable else { continue }
            if alwaysSkip(k) || extraSkip.contains(k) || skip(k) { print("SWEEP \(screen) skip \(k)"); continue }
            let before = signature(app)
            let t0 = Date()
            report.pressed += 1
            element.tap()
            usleep(1_100_000)
            let dt = Date().timeIntervalSince(t0)
            answerSystemAlert()
            if !alive(app) { report.crashed.append(k); print("SWEEP \(screen) CRASH after \(k)"); return }
            let changed = before != signature(app)
            if !changed { report.silent.append(k) }
            if dt > 8 { report.slow.append("\(k) \(String(format: "%.1f", dt))s") }
            print("SWEEP \(screen) #\(report.pressed) \(k)\(changed ? "" : " no-change")")
            if depth < 2 {
                sweep(app, screen: screen, hostBars: barsHere, depth: depth + 1, visited: &visited, report: &report, extraSkip: extraSkip, skip: skip, limit: limit)
            }
            tidy(app, hostBars: barsHere)
        }
    }

    // MARK: Helpers

    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    @discardableResult
    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        sleep(3)
        return app
    }

    private func key(_ e: XCUIElement) -> String {
        if !e.identifier.isEmpty { return "#" + e.identifier }
        let l = e.label.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return l.isEmpty ? "…" : String(l.prefix(30))
    }

    private func visible(_ app: XCUIApplication) -> [(String, XCUIElement)] {
        app.buttons.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }.map { (key($0), $0) }
    }

    /// What is on screen, as one string: button labels, the number of text labels, the number of sheets.
    private func signature(_ app: XCUIApplication) -> String {
        app.buttons.allElementsBoundByIndex.prefix(140).map { $0.identifier.isEmpty ? $0.label : $0.identifier }
            .joined(separator: "|") + "#" + String(app.staticTexts.count) + "/" + String(app.navigationBars.count)
    }

    private func answerSystemAlert() {
        let alert = springboard.alerts.firstMatch
        guard alert.exists else { return }
        for title in ["Allow", "OK", "允许", "好", "Allow While Using App", "使用App时允许", "While Using the App", "允许一次"] {
            let b = alert.buttons[title]
            if b.exists { b.tap(); sleep(1); return }
        }
        print("SWEEP unanswered system alert: \(alert.label) \(alert.buttons.allElementsBoundByIndex.map { $0.label })")
    }

    private func alive(_ app: XCUIApplication) -> Bool {
        let s = app.state
        return s == .runningForeground || s == .runningBackground || s == .runningBackgroundSuspended
    }

    private func becomesTrue(timeout: TimeInterval = 8, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            usleep(400_000)
        }
        return condition()
    }

    /// Closes what a press left on top of this level, never the level itself.
    private func tidy(_ app: XCUIApplication, hostBars: Int) {
        answerSystemAlert()
        if app.state != .runningForeground { app.activate(); sleep(1) }
        if app.alerts.firstMatch.exists {
            let alert = app.alerts.firstMatch
            for t in ["取消", "Cancel", "关闭", "确定", "OK"] where alert.buttons[t].exists {
                alert.buttons[t].tap(); sleep(1); return
            }
        }
        if app.navigationBars.count > hostBars {
            for t in ["关闭", "完成", "取消", "Cancel", "Done", "Close"] {
                let b = app.buttons[t]
                if b.exists && b.isHittable { b.tap(); sleep(1); return }
            }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.10)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            sleep(1)
            return
        }
        if app.keyboards.count > 0 {
            for t in ["return", "换行", "发送", "done", "Done", "完成"] where app.keyboards.buttons[t].exists {
                app.keyboards.buttons[t].tap(); sleep(1); break
            }
            if app.keyboards.count > 0 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.06)).tap(); usleep(500_000) }
        }
        // a menu that is still open
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.06)).tap()
        sleep(1)
    }
}
