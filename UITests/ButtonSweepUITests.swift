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
        sweepScreen(screen: "home", hostBars: 0, extraSkip: ["#chat.shortFilm", "#chat.mic", "#chat.attach", "#chat.agent.share", "#chat.send"])
    }

    func testSettingsButtons() {
        sweepScreen(screen: "settings", hostBars: 1, extraSkip: ["完成", "新手引导", "#mimo.settings"])
    }

    func testProjectsButtons() {
        sweepScreen(screen: "projects", hostBars: 1, extraSkip: ["关闭"], skip: { k in
            k.contains("模板") || ["Blob 演示", "Robot", "Cat", "空白"].contains(k)   // new documents close the sheet
        })
    }

    func testChatLogButtons() { sweepScreen(screen: "log", hostBars: 0, extraSkip: ["关闭", "清空", "#chat.expanded.menu", "#chat.send", "#chat.mic", "#chat.attach"]) }

    func testAdvancedAIButtons() { sweepAdvanced("ai") }
    func testAdvancedLayersButtons() { sweepAdvanced("layers") }
    func testAdvancedBonesButtons() { sweepAdvanced("bones") }
    func testAdvancedPropsButtons() { sweepAdvanced("props") }
    func testAdvancedTimelineButtons() { sweepAdvanced("timeline") }
    func testAdvancedExportButtons() { sweepAdvanced("export") }

    private func sweepAdvanced(_ panel: String) {
        sweepScreen(screen: "advanced-" + panel, hostBars: 0, extraSkip: ["#bubble.left.and.bubble.right"], skip: { k in
            ["#play.fill", "#pause.fill", "#editor.shortFilm"].contains(k) || k.hasPrefix("#chat.") || k.hasPrefix("#panel.") || k.contains("模板")
                || ["收起工具", "Blob 角色 (演示动画)", "Robot 角色", "Cat 角色", "空白画布"].contains(k)
        })
    }

    // MARK: Menus (a press opens them; each item is pressed on its own)

    func testAdvancedTopBarMenus() {
        let app = launch("-ui-test-open", "advanced-layers")
        walkMenu(app, screen: "advanced-folder-menu", open: "#chat.document")
        if let root = tree(app), let eye = candidates(root).first(where: { $0.key == "#eye" || $0.key == "#eye.slash" }) {
            tap(app, CGRect(x: eye.frame.minX - 150, y: eye.frame.midY - 12, width: 200, height: 24))   // select that layer
            usleep(900_000)
        }
        walkMenu(app, screen: "advanced-edit-menu", open: "更多")
    }

    func testLayersAddMenu() {
        let app = launch("-ui-test-open", "advanced-layers")
        walkMenu(app, screen: "layers-add-menu", open: "添加")
    }

    func testLayerAndBoneContextMenus() {
        for (screen, anchor) in [("advanced-layers", "eye"), ("advanced-bones", "根骨骼")] {
            let app = launch("-ui-test-open", screen)
            var f = CGRect.zero
            for _ in 0..<12 where f == .zero {
                if let root = tree(app) {
                    if let c = candidates(root).first(where: { $0.key == anchor || $0.key == "#" + anchor }) { f = c.frame }
                    else if let text = flatten(root).first(where: { $0.type == t(.staticText) && ["head", "hips", "body"].contains($0.key) }) { f = text.frame }
                }
                if f == .zero { usleep(700_000) }
            }
            let seen = tree(app).map { flatten($0).filter { $0.type == t(.staticText) }.map { $0.key } } ?? []
            XCTAssertNotEqual(f, .zero, "\(screen): found nothing to press and hold (texts: \(seen))")
            guard f != .zero else { continue }
            // A point inside a row: left of the eye button for layers, just under the add-bone button for bones.
            let point0 = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 150, dy: f.maxY + 22))
            guard let idle = tree(app) else { continue }
            let base = Set(candidates(idle).map { $0.key })
            var point = point0
            var items: [Candidate] = []
            for offset in [22.0, 44.0, 66.0, 88.0, 110.0] as [CGFloat] {
                point = app.coordinate(withNormalizedOffset: .zero).withOffset(screen.hasSuffix("layers")
                    ? CGVector(dx: f.minX - 150, dy: f.midY) : CGVector(dx: 150, dy: f.maxY + offset))
                point.press(forDuration: 1.3)   // open once to learn the items
                usleep(1_200_000)
                guard let root = tree(app) else { continue }
                items = candidates(root).filter { !base.contains($0.key) }
                if !items.isEmpty { break }
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.06)).tap()
                usleep(600_000)
            }
            print("SWEEP \(screen)-menu items: \(items.map { $0.key })")
            tidy(app, hostBars: count(idle, .navigationBar))
            usleep(800_000)
            var report = Report()
            for it in items where !alwaysSkip(it.key) && !it.key.hasPrefix("#panel.") {
                point.press(forDuration: 1.3)
                usleep(1_000_000)
                let ok = pressKey(app, it.key)
                usleep(1_200_000)
                report.pressed += 1
                answerSystemAlert()
                if !alive(app) { report.crashed.append(it.key); print("SWEEP \(screen)-menu CRASH after \(it.key)"); break }
                print("SWEEP \(screen)-menu #\(report.pressed) \(ok ? "" : "missed ")\(it.key)")
                tidy(app, hostBars: count(idle, .navigationBar))
                usleep(800_000)
            }
            finish(report, screen: screen + "-menu")
        }
    }

    // MARK: Explicit flows the sweep cannot judge

    func testOnboardingPagesAndSamples() {
        let app = launch("-ui-test-open", "onboarding")
        XCTAssertTrue(app.buttons["下一页"].waitForExistence(timeout:10))
        for page in 0..<3 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "tour-page-\(page)"
            shot.lifetime = .keepAlways
            add(shot)
            app.buttons[page < 2 ? "下一页" : "开始使用"].tap()
        }
        XCTAssertTrue(becomesTrue { !app.buttons["开始使用"].exists })
        let demo = launch("-ui-test-open", "onboarding")
        let sample = demo.buttons["把示例放进输入框"]
        XCTAssertTrue(sample.waitForExistence(timeout:10))
        sample.tap()
        let field = demo.descendants(matching: .any).matching(identifier:"chat.input").firstMatch
        XCTAssertTrue(becomesTrue { (field.value as? String)?.contains("武松打虎") == true })
        XCTAssertTrue(demo.buttons["chat.send"].isEnabled)
        XCTAssertFalse(demo.buttons["chat.agent.cancel"].exists, "A tour example must never spend credits.")
    }

    private func openShortcutMenu(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout:10))
        app.buttons["更多"].tap()
        let shortcuts = app.buttons["快捷指令"]
        XCTAssertTrue(shortcuts.waitForExistence(timeout:5))
        shortcuts.tap()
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
        openShortcutMenu(app)
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat.chip.'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        chip.tap()
        XCTAssertTrue(becomesTrue(timeout: 40) { undo.isEnabled }, "a chip runs its suggestion")
    }

    func testSplitTranscriptClearEmptiesOnlyTheConversation() {
        let app = launch("-ui-test-open", "log")
        XCTAssertTrue(app.staticTexts["挥挥手，然后跳两下"].waitForExistence(timeout: 10))
        app.buttons["chat.expanded.menu"].tap()
        app.buttons["清空"].tap()
        let clear = app.alerts.buttons["清空本任务"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        app.alerts.buttons["取消"].tap()
        XCTAssertTrue(app.staticTexts["挥挥手，然后跳两下"].exists)
        app.buttons["chat.expanded.menu"].tap()
        app.buttons["清空"].tap()
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        XCTAssertTrue(becomesTrue { !app.staticTexts["挥挥手，然后跳两下"].exists }, "清空 empties the conversation")
        XCTAssertTrue(element("chat.transcript", in: app).exists)
        XCTAssertTrue(element("chat.canvas", in: app).exists)
    }

    func testSettingsOpenTourAndToolsDoNotReplaceChat() {
        var app = launch("-ui-test-open", "settings")
        XCTAssertTrue(app.buttons["新手引导"].waitForExistence(timeout:10))
        app.buttons["新手引导"].tap()
        XCTAssertTrue(app.buttons["下一页"].waitForExistence(timeout: 5))
        for _ in 0..<2 { app.buttons["下一页"].tap() }
        app.buttons["开始使用"].tap()
        XCTAssertTrue(becomesTrue { !app.buttons["开始使用"].exists })

        app = launch()
        let more = app.buttons["更多"]
        XCTAssertTrue(more.waitForExistence(timeout:10))
        more.tap()
        let gear = app.buttons["chat.gearshape"]
        XCTAssertTrue(gear.waitForExistence(timeout:5))
        gear.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS '高级模式'")).firstMatch.exists)
        app.buttons["完成"].tap()
        XCTAssertTrue(becomesTrue { !app.navigationBars["设置"].exists })
        more.tap()
        let drawer = app.buttons["chat.drawer.ai"]
        XCTAssertTrue(drawer.waitForExistence(timeout:5))
        drawer.tap()
        XCTAssertTrue(app.buttons["panel.ai"].waitForExistence(timeout:10))
        XCTAssertTrue(app.buttons["chat.send"].exists)
        let field = app.descendants(matching: .any).matching(identifier:"chat.input")
        XCTAssertEqual(field.count,1,"The action panel must not replace or duplicate the composer.")
        let close = app.buttons["bubble.left.and.bubble.right"]
        XCTAssertTrue(close.waitForExistence(timeout:5))
        close.tap()
        XCTAssertTrue(becomesTrue { !app.buttons["panel.ai"].exists })
        XCTAssertEqual(field.count,1)
    }

    /// Everything the app did is written down where it can be read, copied and cleared.
    func testDiagnosticsLog() {
        let app = launch()
        openShortcutMenu(app)
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat.chip.'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        chip.tap()
        XCTAssertTrue(becomesTrue(timeout: 40) { app.buttons["chat.arrow.uturn.backward"].isEnabled })
        app.buttons["更多"].tap()
        XCTAssertTrue(app.buttons["chat.gearshape"].waitForExistence(timeout:5))
        app.buttons["chat.gearshape"].tap()
        let row = app.buttons["诊断日志"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Settings offers the log")
        row.tap()
        XCTAssertTrue(app.buttons["diag.clear"].waitForExistence(timeout: 10), "the log opens")
        func mentions(_ fragment: String) -> Bool {
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch.exists
        }
        XCTAssertTrue(becomesTrue(timeout: 15) { mentions("大脑=") && mentions("请求") && mentions("计划") }, "the request and the plan are in the log")
        app.buttons["diag.copy"].tap()
        XCTAssertTrue(becomesTrue { (UIPasteboard.general.string ?? "").contains("启动") }, "copy puts the log on the clipboard")
        app.buttons["diag.clear"].tap()
        XCTAssertTrue(app.buttons["diag.empty"].waitForExistence(timeout: 5), "清空 empties the log")
        app.buttons["关闭"].tap()
        XCTAssertTrue(becomesTrue { !app.buttons["diag.clear"].exists }, "关闭 leaves the log")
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

    private func sweepScreen(screen: String, hostBars: Int, extraSkip: [String], skip: @escaping (String) -> Bool = { _ in false }) {
        let behind = hostBars > 0
        let outer = skip
        let skipAll: (String) -> Bool = { k in behind && self.behindSheet(k) || outer(k) }
        let app = launch("-ui-test-open", screen.hasPrefix("advanced-") ? screen : String(screen.split(separator: "-").first ?? ""))
        var visited = Set<String>()
        var report = Report()
        sweep(app, screen: screen, depth: 0, visited: &visited, report: &report, extraSkip: extraSkip, skip: skipAll)
        finish(report, screen: screen)
    }

    private func finish(_ report: Report, screen: String) {
        print("SWEEP-RESULT \(screen): pressed \(report.pressed), crashed \(report.crashed), no-change \(report.silent.count) \(report.silent), slow \(report.slow)")
        XCTAssertTrue(report.crashed.isEmpty, "\(screen): the app went away after pressing \(report.crashed)")
    }

    private func alwaysSkip(_ k: String) -> Bool {
        ["删除", "Delete", "Trash", "清空", "分享", "发送", "覆盖", "重置", "导入 .animuse",
         "#chat.mic", "#chat.attach", "#chat.agent.share", "#chat.send"].contains { k.contains($0) }
    }

    /// On a sheet the chat is still in the tree, behind it.
    private func behindSheet(_ k: String) -> Bool { k.hasPrefix("#chat.") }

    /// Presses each visible button once; whatever a press opens is swept too and closed again.
    private func sweep(_ app: XCUIApplication, screen: String, depth: Int, visited: inout Set<String>,
                       report: inout Report, extraSkip: [String], skip: (String) -> Bool, limit: Int = 130) {
        guard let start = tree(app) else { XCTFail("\(screen): could not read the screen"); return }
        let barsHere = count(start, .navigationBar)
        for c in candidates(start) where !visited.contains(c.key) && report.pressed < limit {
            if !report.crashed.isEmpty { return }
            visited.insert(c.key)
            if alwaysSkip(c.key) || extraSkip.contains(c.key) || skip(c.key) { print("SWEEP \(screen) skip \(c.key)"); continue }
            // Where the button is now, after everything pressed before it.
            guard let fresh = tree(app), let now = candidates(fresh).first(where: { $0.key == c.key }) else {
                print("SWEEP \(screen) gone \(c.key)")
                continue
            }
            let before = signature(fresh)
            let t0 = Date()
            report.pressed += 1
            tap(app, now.frame)
            usleep(1_500_000)
            let dt = Date().timeIntervalSince(t0)
            answerSystemAlert()
            if !alive(app) { report.crashed.append(c.key); print("SWEEP \(screen) CRASH after \(c.key)"); return }
            let after = tree(app)
            let changed = after.map { signature($0) != before } ?? true
            if !changed { report.silent.append(c.key) }
            if dt > 8 { report.slow.append("\(c.key) \(String(format: "%.1f", dt))s") }
            print("SWEEP \(screen) #\(report.pressed) \(c.key)\(changed ? "" : " no-change")")
            if depth < 2 {
                sweep(app, screen: screen, depth: depth + 1, visited: &visited, report: &report, extraSkip: extraSkip, skip: skip, limit: limit)
            }
            tidy(app, hostBars: barsHere)
            usleep(700_000)
        }
    }

    /// Opens a menu, learns its items, then opens it once more for every item and presses it.
    /// An item that opens a submenu gets a second pass one level down.
    private func walkMenu(_ app: XCUIApplication, screen: String, opener: (String) -> Bool) {
        clearPickers(app)
        guard let idle = tree(app) else { XCTFail("\(screen): could not read the screen"); return }
        let base = Set(candidates(idle).map { $0.key })
        guard let open = candidates(idle).first(where: { opener($0.key) }) else {
            XCTFail("\(screen): could not find the button that opens the menu (visible: \(base.sorted()))")
            return
        }
        tap(app, open.frame)
        usleep(1_000_000)
        guard let opened = tree(app) else { return }
        let menu = candidates(opened).map { $0.key }.filter { !base.contains($0) }
        tidy(app, hostBars: count(opened, .navigationBar))
        print("SWEEP \(screen) items: \(menu)")

        var report = Report()
        var submenus: [(parent: String, items: [String])] = []
        func run(_ key: String, through chain: [String], label: String) {
            for k in chain {
                var opened = pressKey(app, k)
                for _ in 0..<4 where !opened { usleep(700_000); opened = pressKey(app, k) }
                guard opened else { print("SWEEP \(screen) could not open \(k) for \(label)"); return }
                usleep(900_000)
            }
            let ok = pressKey(app, key)
            usleep(1_500_000)
            report.pressed += 1
            answerSystemAlert()
            if !alive(app) { report.crashed.append(key); print("SWEEP \(screen) CRASH after \(key)"); return }
            if chain.count == 1, let now = tree(app) {
                let fresh = candidates(now).map { $0.key }.filter { !base.contains($0) && !menu.contains($0) }
                if !fresh.isEmpty { submenus.append((key, fresh)) }
            }
            print("SWEEP \(screen) #\(report.pressed) \(ok ? "" : "missed ")\(label)")
            tidy(app, hostBars: count(now0(app), .navigationBar))
        }
        for key in menu where !alwaysSkip(key) && report.crashed.isEmpty {
            run(key, through: [open.key], label: key)
        }
        for sub in submenus {
            for key in sub.items where !alwaysSkip(key) && report.crashed.isEmpty {
                run(key, through: [open.key, sub.parent], label: "\(sub.parent) → \(key)")
            }
        }
        finish(report, screen: screen)
    }

    private func walkMenu(_ app: XCUIApplication, screen: String, open key: String) {
        walkMenu(app, screen: screen) { $0 == key }
    }

    private func now0(_ app: XCUIApplication) -> Node { tree(app) ?? Node(type: 0, frame: .zero, key: "") }

    @discardableResult
    private func pressKey(_ app: XCUIApplication, _ key: String) -> Bool {
        guard let t = tree(app), let c = candidates(t).first(where: { $0.key == key }) else { return false }
        tap(app, c.frame)
        return true
    }

    // MARK: Reading the screen

    /// One element of a single accessibility snapshot.
    final class Node {
        let type: UInt
        let frame: CGRect
        let key: String
        var state = ""
        var children: [Node] = []
        init(type: UInt, frame: CGRect, key: String) { self.type = type; self.frame = frame; self.key = key }
    }

    private let frameRegex = try! NSRegularExpression(pattern: #"\{\{([\d.]+), ([\d.]+)\}, \{([\d.]+), ([\d.]+)\}\}"#)
    private let labelRegex = try! NSRegularExpression(pattern: #"label: '([^']*)'"#)
    private let idRegex = try! NSRegularExpression(pattern: #"identifier: '([^']*)'"#)
    private let kinds: [String: XCUIElement.ElementType] = ["Button": .button, "StaticText": .staticText, "NavigationBar": .navigationBar,
                                                            "Keyboard": .keyboard, "Alert": .alert, "Window": .window, "Other": .other, "Cell": .cell]

    /// The whole screen in one request: XCTest's textual description of the accessibility tree.
    /// Asking for one button at a time costs a request each, which made a sweep take close to an hour.
    /// Lines come top-most last, so everything behind the top sheet or under the keyboard can be cut by position.
    private func tree(_ app: XCUIApplication) -> Node? {
        let root = Node(type: t(.application), frame: .zero, key: "")
        for line in app.debugDescription.components(separatedBy: "\n") {
            let name = line.trimmingCharacters(in: .whitespaces).split(separator: ",").first.map(String.init) ?? ""
            guard let kind = kinds[name], let item = described(line, kind) else { continue }
            root.children.append(item)
        }
        return root.children.isEmpty ? nil : root
    }

    private func described(_ line: String, _ kind: XCUIElement.ElementType) -> Node? {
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
            key = ns.substring(with: l.range(at: 1))
        }
        let n = Node(type: kind.rawValue, frame: CGRect(x: x, y: y, width: w, height: h), key: key)
        // After the frame: traits and value (selected, dimmed…), without the quoted text and positions.
        let tail = ns.substring(from: m.range.location + m.range.length)
        let stripped = tail.replacingOccurrences(of: "'[^']*'", with: "", options: .regularExpression)
        n.state = stripped.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: ",")
        return n
    }

    private func t(_ kind: XCUIElement.ElementType) -> UInt { kind.rawValue }

    /// Everything on screen, top-most last, without the keyboard and with what lies behind the top sheet removed.
    private func flatten(_ root: Node) -> [Node] {
        var out: [Node] = []
        func walk(_ n: Node) {
            out.append(n)
            for c in n.children { walk(c) }
        }
        walk(root)
        if let i = out.lastIndex(where: { $0.type == t(.navigationBar) }) { out.removeSubrange(..<i) }
        if let k = out.firstIndex(where: { $0.type == t(.keyboard) }) {
            if let a = out.firstIndex(where: { $0.type == t(.alert) }), a > k {
                // An alert with a text field shows the keyboard above its own buttons: drop the keys, keep the alert.
                let keys = out[k].frame
                out.removeAll { $0.type == t(.button) && $0.frame.minY >= keys.minY - 1 && $0.frame.maxY <= keys.maxY + 1 }
            } else {
                out.removeSubrange(k...)
            }
        }
        return out
    }

    private func count(_ root: Node, _ kind: XCUIElement.ElementType) -> Int {
        flatten(root).filter { $0.type == t(kind) }.count
    }

    private func candidates(_ root: Node) -> [Candidate] {
        let all = flatten(root)
        let screen = all.first { $0.type == t(.window) }?.frame.size ?? CGSize(width: 402, height: 874)
        var out: [Candidate] = []
        var seen = Set<String>()
        for n in all where n.type == t(.button) {
            let f = n.frame
            guard !n.key.isEmpty, f.width > 1, f.height > 1, f.minX >= 0, f.minY >= 0, f.maxX <= screen.width + 1, f.maxY <= screen.height + 1 else { continue }
            if seen.contains(n.key) { continue }   // the first of same-named buttons stands for all
            seen.insert(n.key)
            out.append(Candidate(key: n.key, frame: f))
        }
        return out
    }

    /// Labels on screen, without frames or positions: the same before and after means a press changed nothing.
    private func signature(_ root: Node) -> String {
        var parts: [String] = []
        for n in flatten(root) where n.type == t(.button) || n.type == t(.staticText) {
            // Key plus what the description says about its state, so a changed selection counts as a change.
            if !n.key.isEmpty { parts.append(n.key + n.state) }
        }
        return String(parts.joined(separator: "|").prefix(6000))
    }

    private func tap(_ app: XCUIApplication, _ frame: CGRect) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
    }

    // MARK: Helpers

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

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

    private func becomesTrue(timeout: TimeInterval = 8, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            usleep(400_000)
        }
        return condition()
    }

    private let pickerKeys = Set(["Browse", "Recents", "浏览", "最近项目", "Shared", "共享", "More", "更多信息"])

    /// The system file picker and saver live in another process and have no navigation bar of ours.
    private func clearPickers(_ app: XCUIApplication) {
        for _ in 0..<4 {
            guard let root = tree(app) else { return }
            let all = flatten(root)
            guard all.contains(where: { pickerKeys.contains($0.key) }),
                  let b = all.first(where: { $0.type == t(.button) && ["取消", "Cancel", "Close", "关闭"].contains($0.key) }) else { return }
            tap(app, b.frame)
            sleep(2)
        }
    }

    /// Closes what a press left on top of this level, never the level itself.
    private func tidy(_ app: XCUIApplication, hostBars: Int) {
        answerSystemAlert()
        if app.state != .runningForeground { app.activate(); sleep(1) }
        guard let root = tree(app) else { return }
        let all = flatten(root)
        func button(_ titles: [String]) -> Node? { all.first { $0.type == t(.button) && titles.contains($0.key) } }
        if let alert = all.first(where: { $0.type == t(.alert) }) {
            var under: [Node] = []
            func collect(_ n: Node) { under.append(n); n.children.forEach(collect) }
            collect(alert)
            if let b = under.first(where: { $0.type == t(.button) && ["取消", "Cancel", "关闭", "确定", "OK"].contains($0.key) }) {
                tap(app, b.frame); sleep(1); return
            }
        }
        if all.filter({ $0.type == t(.navigationBar) }).count > hostBars {
            if let b = button(["关闭", "完成", "取消", "Cancel", "Done", "Close"]) { tap(app, b.frame); sleep(1); return }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.10)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            sleep(1)
            return
        }
        // the system file picker (another process: English on the build machine)
        if all.contains(where: { pickerKeys.contains($0.key) }), let b = button(["取消", "Cancel", "Close", "关闭"]) {
            tap(app, b.frame); sleep(1); return
        }
        // a menu that is still open, or a keyboard: tap where nothing of the screen is
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.06)).tap()
        usleep(700_000)
    }
}
