import XCTest

/// Presses every button a screen shows (and whatever a press opens: menus, sheets), looking for
/// crashes, hangs and presses that change nothing. Presses that would delete work are skipped.
///
/// Screens are read from one accessibility snapshot per step (key + frame); each press re-finds its
/// button by key near that frame, so a screen that changed in between never produces a false failure.
final class ButtonSweepUITests: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private struct Candidate { let key: String; let frame: CGRect }
    private struct Report {
        var pressed = 0
        var crashed: [String] = []
        var silent: [String] = []
        var slow: [String] = []
    }

    // MARK: Screens

    func testHomeButtons() {
        sweepScreen(screen: "home", hostBars: 0, extraSkip: ["#chat.slider.horizontal.3"])
    }

    func testSettingsButtons() {
        sweepScreen(screen: "settings", hostBars: 1, extraSkip: ["完成", "高级模式（手动 K 帧、笔刷、时间轴）", "新手引导"])
    }

    func testProjectsButtons() {
        sweepScreen(screen: "projects", hostBars: 1, extraSkip: ["关闭"], skip: { k in
            k.contains("模板") || ["Blob 演示", "Robot", "Cat", "空白"].contains(k)   // new documents close the sheet
        })
    }

    func testChatLogButtons() { sweepScreen(screen: "log", hostBars: 1, extraSkip: ["关闭", "清空"]) }

    func testAdvancedAIButtons() { sweepAdvanced("ai") }
    func testAdvancedLayersButtons() { sweepAdvanced("layers") }
    func testAdvancedBonesButtons() { sweepAdvanced("bones") }
    func testAdvancedPropsButtons() { sweepAdvanced("props") }
    func testAdvancedTimelineButtons() { sweepAdvanced("timeline") }
    func testAdvancedExportButtons() { sweepAdvanced("export") }

    private func sweepAdvanced(_ panel: String) {
        sweepScreen(screen: "advanced-" + panel, hostBars: 0, extraSkip: ["#bubble.left.and.bubble.right"], skip: { k in
            k.hasPrefix("#panel.") || k.contains("模板") || ["返回对话", "Blob 角色 (演示动画)", "Robot 角色", "Cat 角色", "空白画布"].contains(k)
        })
    }

    // MARK: Menus (a press opens them; each item is pressed on its own)

    func testAdvancedTopBarMenus() {
        let app = launch("-ui-test-open", "advanced-layers")
        walkMenu(app, screen: "advanced-folder-menu", open: "#folder")
        walkMenu(app, screen: "advanced-edit-menu", open: "#ellipsis.circle")
    }

    func testLayersAddMenu() {
        let app = launch("-ui-test-open", "advanced-layers")
        walkMenu(app, screen: "layers-add-menu", open: "#plus")
    }

    func testLayerAndBoneContextMenus() {
        for (screen, row) in [("advanced-layers", "head"), ("advanced-bones", "head")] {
            let app = launch("-ui-test-open", screen)
            let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", row)).firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 15), "\(screen): no row mentioning \(row). Rows: \(app.staticTexts.allElementsBoundByIndex.prefix(40).map { $0.label })")
            let f = text.frame
            let point = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY))
            point.press(forDuration: 1.3)   // open once to learn the items
            usleep(900_000)
            let items = candidates(app)
            for it in items where !alwaysSkip(it.key) {
                point.press(forDuration: 1.3)
                usleep(700_000)
                let ok = press(app, it)
                usleep(1_100_000)
                XCTAssertEqual(app.state, .runningForeground, "\(screen) context menu: \(it.key) pressed=\(ok)")
                print("SWEEP \(screen)-menu \(ok ? "" : "missed ")#\(it.key)")
                tidy(app, hostBars: app.navigationBars.count)
            }
        }
    }

    // MARK: Explicit flows the sweep cannot judge

    func testOnboardingPagesAndSamples() {
        for page in 0..<4 {
            let app = launch("-ui-test-open", "onboarding")
            for _ in 0..<page { app.buttons["下一页"].tap() }
            let sample = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '试一试'")).firstMatch
            if sample.exists { sample.tap() } else { app.buttons[page < 3 ? "下一页" : "开始使用"].tap() }
            sleep(4)
            XCTAssertEqual(app.state, .runningForeground, "onboarding page \(page)")
            if sample.exists {
                XCTAssertTrue(becomesTrue { !app.buttons["下一页"].exists }, "the sample should close the tour (page \(page))")
            }
        }
        let app = launch("-ui-test-open", "onboarding")
        for _ in 0..<3 { app.buttons["下一页"].tap() }
        app.buttons["开始使用"].tap()
        XCTAssertTrue(becomesTrue { !app.buttons["开始使用"].exists }, "开始使用 should close the tour")
    }

    func testTypedMessageRunsAndCanBeUndone() {
        let app = launch()
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'chat.input'")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("挥挥手，然后跳两下")
        let send = app.buttons["chat.send"]
        XCTAssertTrue(send.isEnabled, "send is enabled once there is text")
        send.tap()
        XCTAssertTrue(becomesTrue { app.keyboards.count == 0 }, "the keyboard goes away after sending")
        let undo = app.buttons["chat.arrow.uturn.backward"]
        XCTAssertTrue(becomesTrue(timeout: 40) { undo.isEnabled }, "running the request makes Undo available")
        undo.tap()
        XCTAssertTrue(becomesTrue { !undo.isEnabled }, "Undo takes the change back")
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat.chip.'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        chip.tap()
        XCTAssertTrue(becomesTrue(timeout: 40) { undo.isEnabled }, "a chip runs its suggestion")
    }

    func testReplyCardOpensTheLogAndClearEmptiesIt() {
        let app = launch("-ui-test-open", "log")
        XCTAssertTrue(app.staticTexts["挥挥手，然后跳两下"].waitForExistence(timeout: 10))
        app.buttons["清空"].tap()
        XCTAssertTrue(becomesTrue { !app.staticTexts["挥挥手，然后跳两下"].exists }, "清空 empties the conversation")
        app.buttons["关闭"].tap()
        XCTAssertTrue(becomesTrue { !app.navigationBars["对话记录"].exists }, "关闭 leaves the log")
    }

    func testSettingsOpenTheTourAndAdvancedMode() {
        var app = launch("-ui-test-open", "settings")
        app.buttons["新手引导"].tap()
        XCTAssertTrue(app.buttons["下一页"].waitForExistence(timeout: 5), "新手引导 opens the tour")
        for _ in 0..<3 { app.buttons["下一页"].tap() }
        app.buttons["开始使用"].tap()
        XCTAssertTrue(becomesTrue { !app.buttons["开始使用"].exists })

        app = launch("-ui-test-open", "settings")
        let advanced = app.buttons.matching(NSPredicate(format: "label CONTAINS '高级模式'")).firstMatch
        XCTAssertTrue(advanced.waitForExistence(timeout: 10))
        advanced.tap()
        XCTAssertTrue(app.buttons["panel.ai"].waitForExistence(timeout: 15), "高级模式 opens the editor")
        sleep(2)
        app.buttons["panel.ai"].tap()
        let back = app.buttons.matching(NSPredicate(format: "identifier == 'bubble.left.and.bubble.right'")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "the top-left button returns to the chat")
        back.tap()
        XCTAssertTrue(becomesTrue { !app.buttons["panel.ai"].exists }, "返回对话 comes back to the chat")
    }

    /// The canvas itself: tap, drag and a long press must not take the app down.
    func testCanvasGestures() {
        let app = launch("-ui-test-open", "advanced-props")
        let c = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        c.tap()
        sleep(1)
        c.press(forDuration: 1.0)
        sleep(1)
        c.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)))
        sleep(1)
        XCTAssertEqual(app.state, .runningForeground, "canvas gestures")
        app.buttons["panel.bones"].tap()
        sleep(2)
        c.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
        sleep(1)
        XCTAssertEqual(app.state, .runningForeground, "dragging a bone")
    }

    // MARK: The sweep

    private func sweepScreen(screen: String, hostBars: Int, extraSkip: [String], skip: (String) -> Bool = { _ in false }) {
        let app = launch("-ui-test-open", screen.hasPrefix("advanced-") ? screen : String(screen.split(separator: "-").first ?? ""))
        var visited = Set<String>()
        var report = Report()
        sweep(app, screen: screen, depth: 0, visited: &visited, report: &report, extraSkip: extraSkip, skip: skip)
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
    private func sweep(_ app: XCUIApplication, screen: String, depth: Int, visited: inout Set<String>,
                       report: inout Report, extraSkip: [String], skip: (String) -> Bool, limit: Int = 130) {
        let barsHere = app.navigationBars.count
        for c in candidates(app) where !visited.contains(c.key) && report.pressed < limit {
            if !report.crashed.isEmpty { return }
            visited.insert(c.key)
            if alwaysSkip(c.key) || extraSkip.contains(c.key) || skip(c.key) { print("SWEEP \(screen) skip \(c.key)"); continue }
            let before = signature(app)
            let t0 = Date()
            report.pressed += 1
            let found = press(app, c)
            settle(app)
            let dt = Date().timeIntervalSince(t0)
            answerSystemAlert()
            if !alive(app) { report.crashed.append(c.key); print("SWEEP \(screen) CRASH after \(c.key)"); return }
            let changed = before != signature(app)
            if !changed { report.silent.append(c.key) }
            if dt > 8 { report.slow.append("\(c.key) \(String(format: "%.1f", dt))s") }
            print("SWEEP \(screen) #\(report.pressed) \(found ? "" : "missed ")\(c.key)\(changed ? "" : " no-change")")
            if depth < 2 {
                sweep(app, screen: screen, depth: depth + 1, visited: &visited, report: &report, extraSkip: extraSkip, skip: skip, limit: limit)
            }
            tidy(app, hostBars: barsHere)
        }
    }

    /// Opens a menu, learns its items, then opens it once more for every item and presses it.
    /// An item that opens a submenu gets a second pass one level down.
    private func walkMenu(_ app: XCUIApplication, screen: String, opener: (String) -> Bool) {
        let base = Set(candidates(app).map { $0.key })
        guard let open = candidates(app).first(where: { opener($0.key) }) else {
            XCTFail("\(screen): could not find the button that opens the menu (visible: \(base.sorted()))")
            return
        }
        guard openChain(app, [open.key]) else { XCTFail("\(screen): the menu did not open"); return }
        let menu = candidates(app).map { $0.key }.filter { !base.contains($0) }
        tidy(app, hostBars: app.navigationBars.count)
        print("SWEEP \(screen) items: \(menu)")

        var report = Report()
        var submenus: [(parent: String, items: [String])] = []
        for key in menu where !alwaysSkip(key) && report.crashed.isEmpty {
            guard openChain(app, [open.key]) else { break }
            let ok = pressKey(app, key)
            settle(app)
            report.pressed += 1
            answerSystemAlert()
            if !alive(app) { report.crashed.append(key); print("SWEEP \(screen) CRASH after \(key)"); break }
            let fresh = candidates(app).map { $0.key }.filter { !base.contains($0) && !menu.contains($0) }
            if !fresh.isEmpty { submenus.append((key, fresh)) }
            print("SWEEP \(screen) #\(report.pressed) \(ok ? "" : "missed ")\(key)")
            tidy(app, hostBars: app.navigationBars.count)
        }
        for sub in submenus {
            for key in sub.items where !alwaysSkip(key) && report.crashed.isEmpty {
                guard openChain(app, [open.key, sub.parent]) else { break }
                let ok = pressKey(app, key)
                settle(app)
                report.pressed += 1
                answerSystemAlert()
                if !alive(app) { report.crashed.append(key); print("SWEEP \(screen) CRASH after \(key)"); break }
                print("SWEEP \(screen) #\(report.pressed) \(ok ? "" : "missed ")\(sub.parent) → \(key)")
                tidy(app, hostBars: app.navigationBars.count)
            }
        }
        finish(report, screen: screen)
    }

    /// Opens a menu and, step by step, its submenus.
    private func openChain(_ app: XCUIApplication, _ keys: [String]) -> Bool {
        for key in keys {
            guard pressKey(app, key) else { return false }
            usleep(700_000)
        }
        return true
    }

    @discardableResult
    private func pressKey(_ app: XCUIApplication, _ key: String) -> Bool {
        guard let c = candidates(app).first(where: { $0.key == key }) else { return false }
        return press(app, c)
    }

    private func walkMenu(_ app: XCUIApplication, screen: String, open key: String) {
        walkMenu(app, screen: screen) { $0 == key }
    }

    // MARK: Reading the screen

    private let frameRegex = try! NSRegularExpression(pattern: #"\{\{([\d.]+), ([\d.]+)\}, \{([\d.]+), ([\d.]+)\}\}"#)
    private let labelRegex = try! NSRegularExpression(pattern: #"label: '([^']*)'"#)
    private let idRegex = try! NSRegularExpression(pattern: #"identifier: '([^']*)'"#)

    /// One accessibility snapshot, cut down to the top sheet (after the last navigation bar) and without the keyboard.
    private func lines(_ app: XCUIApplication) -> [String] {
        let all = app.debugDescription.components(separatedBy: "\n")
        var start = 0
        if let i = all.lastIndex(where: { $0.contains("NavigationBar,") }) { start = i }
        var end = all.count
        if let k = all[start...].firstIndex(where: { $0.contains("Keyboard,") }) { end = k }
        return Array(all[start..<end])
    }

    private func info(_ line: String) -> (frame: CGRect, key: String)? {
        let ns = line as NSString
        guard let m = frameRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let x = Double(ns.substring(with: m.range(at: 1))) ?? 0, y = Double(ns.substring(with: m.range(at: 2))) ?? 0
        let w = Double(ns.substring(with: m.range(at: 3))) ?? 0, h = Double(ns.substring(with: m.range(at: 4))) ?? 0
        var key = ""
        if let i = idRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
            let id = ns.substring(with: i.range(at: 1))
            if !id.isEmpty { key = "#" + id }
        }
        if key.isEmpty, let l = labelRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
            key = ns.substring(with: l.range(at: 1)).replacingOccurrences(of: "\n", with: " ")
        }
        return (CGRect(x: x, y: y, width: w, height: h), key)
    }

    private func candidates(_ app: XCUIApplication) -> [Candidate] {
        let lines = lines(app)
        var height = app.windows.firstMatch.exists ? app.windows.firstMatch.frame.height : 900
        if height <= 0 { height = 900 }
        var out: [Candidate] = []
        var seen = Set<String>()
        for l in lines where l.contains("Button,") {
            guard let item = info(l) else { continue }
            let f = item.frame, key = item.key
            guard !key.isEmpty, f.width > 1, f.height > 1, f.minY >= 0, f.maxY <= height + 1 else { continue }
            if seen.contains(key) { continue }   // the first of same-named buttons stands for all
            seen.insert(key)
            out.append(Candidate(key: key, frame: f))
        }
        return out
    }

    /// Labels on screen, without frames or positions: the same before and after means a press changed nothing.
    private func signature(_ app: XCUIApplication) -> String {
        var parts: [String] = []
        for l in lines(app) where l.contains("Button,") || l.contains("StaticText,") {
            guard let item = info(l) else { continue }
            if !item.key.isEmpty { parts.append(item.key) }
        }
        return String(parts.joined(separator: "|").prefix(6000))
    }

    /// Re-finds a button by its key near the recorded frame and presses it there.
    @discardableResult
    private func press(_ app: XCUIApplication, _ c: Candidate) -> Bool {
        let predicate = c.key.hasPrefix("#")
            ? NSPredicate(format: "identifier == %@", String(c.key.dropFirst()))
            : NSPredicate(format: "label == %@", c.key)
        var best: (XCUIElement, CGFloat)?
        for e in app.buttons.matching(predicate).allElementsBoundByIndex.prefix(8) {
            guard e.exists else { continue }
            let f = e.frame
            let d = hypot(f.midX - c.frame.midX, f.midY - c.frame.midY)
            if best == nil || d < best!.1 { best = (e, d) }
        }
        guard let (element, distance) = best, distance < 70 else { return false }
        element.tap()
        return true
    }

    // MARK: Helpers

    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    @discardableResult
    private func launch(_ args: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-paused"] + (args.isEmpty ? [String]() : ["-ui-test-open", args.last!])
        app.launch()
        sleep(3)
        return app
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

    /// Waits until what is on screen stops changing (a sheet finishing, a menu closing).
    private func settle(_ app: XCUIApplication) {
        var last = signature(app)
        for _ in 0..<10 {
            usleep(400_000)
            let now = signature(app)
            if now == last { return }
            last = now
        }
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
        }
        // a menu that is still open
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.06)).tap()
        sleep(1)
    }
}
