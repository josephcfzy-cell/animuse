
// Independent dense-frame oracle: tests do not rebuild the sparse algorithm.
func xsProject(_ fps: Int) throws -> (Project, [UUID]) {
    var p = Project(name: "曝光表检验")
    p.fps = fps
    p.duration = 12.0 / Double(fps)
    let roots = try ["主角", "前景", "对照"].map { try CelExposure.create(name: $0, in: &p) }
    for (i, root) in roots.enumerated() {
        for frame in [[0, 1, 3, 7], [0, 2, 4, 8, 9], [0, 5, 11]][i] {
            let time = Double(frame) / Double(fps)
            if frame == 3 {
                try CelExposure.stamp(rootID: root, at: time, mode: .reuse, in: &p)
            } else {
                try CelExposure.append(stroke, rootID: root, at: time, in: &p)
            }
        }
    }
    return (p, roots)
}

func numbers(_ id: UUID, in p: Project) -> [Int] {
    let track = p.layer(id)!.anim.switchIndex
    return (0..<CelExposure.sheetFrameCount(in: p)).map { Int(track.value(at: Double($0) / Double(p.fps))) }
}

func oracle(_ old: [Int], range r: Range<Int>, mode: CelExposure.SheetMode, next: Int) -> [Int] {
    let start = r.lowerBound
    switch mode {
    case .hold, .blank, .duplicate:
        let value = mode == .hold ? old[start] : next
        return old.indices.map { r.contains($0) ? value : old[$0] }
    case .twos, .threes:
        let every = mode == .twos ? 2 : 3
        return old.indices.map { r.contains($0) ? old[start + (($0 - start) / every) * every] : old[$0] }
    case .reverse:
        var reversed = old
        reversed.replaceSubrange(r, with: old[r].reversed())
        return reversed
    case .insert:
        var inserted = old
        inserted.insert(contentsOf: repeatElement(old[max(0, start-1)], count: r.count), at: start)
        return Array(inserted.prefix(old.count))
    case .delete:
        var trimmed = old
        trimmed.removeSubrange(r)
        return trimmed + Array(repeating: trimmed.last!, count: r.count)
    }
}

@MainActor func checkSheetModes() throws {
    let startCount = assertions
    for fps in [1, 24, 30, 60, 120, 240] {
        let (original, ids) = try xsProject(fps)
        let roots = Array(ids.prefix(2))
        for mode in CelExposure.SheetMode.allCases {
            for start in 0..<12 {
                for end in (start+1)...12 {
                    let r = start..<end
                    let shouldReject = ((mode == .insert || mode == .delete) && r.count == 12)
                        || (mode == .insert && start <= 9 && 9+r.count >= 12)
                    var p = original
                    if shouldReject {
                        failure { try CelExposure.editSheet(rootIDs: roots, startFrame: start, count: r.count, mode: mode, in: &p) }
                        expect(p == original, "failure must be atomic on both tracks")
                        continue
                    }
                    try CelExposure.editSheet(rootIDs: roots, startFrame: start, count: r.count, mode: mode, in: &p)
                    expect(p.layer(ids.last!) == original.layer(ids.last!), "unselected track unchanged")
                    for root in roots {
                        let oldRoot = original.layer(root)!, result = p.layer(root)!
                        let expected = oracle(numbers(root, in: original), range: r, mode: mode, next: oldRoot.childIDs.count)
                        let actual = numbers(root, in: p)
                        expect(actual == expected, "wrong \(mode) \(r) @\(fps): \(actual) vs \(expected)")
                        let cells = try CelExposure.sheetCells(rootID: root, startFrame: 0, count: 12, in: p)
                        expect(cells.map(\.drawingIndex) == expected, "grid is consistent with actual channel")
                        expect(result.anim.switchIndex.keys.first?.id == oldRoot.anim.switchIndex.keys.first?.id,
                               "anchor ID preserved")
                        let keys = result.anim.switchIndex.keys
                        expect(Set(keys.map(\.id)).count == keys.count, "all sparse keys have stable, unique IDs")
                        expect(oldRoot.childIDs.allSatisfy { p.layer($0) == original.layer($0) }, "never overwrite existing artwork")
                        if mode == .blank || mode == .duplicate {
                            let new = p.layer(result.childIDs.last!)!
                            expect(mode == .blank ? new.art == nil : new.art != nil, "independent blank or copy")
                            expect(!oldRoot.childIDs.contains(new.id), "independent child ID")
                        }
                    }
                }
            }
        }
    }
    print("PASS X-sheet dense oracle: all spans of two authored columns × 8 operations × 6 rates (1–240 Hz), \(assertions-startCount) assertions")
}

@MainActor func checkSheetTransactions() throws {
    let (original, ids) = try xsProject(24)
    let roots = Array(ids.prefix(2))
    let model = AppModel()
    model.project = original
    model.selectLayer(ids[1])
    model.scrub(to: 5 / 24.0)
    expect(model.editCelSheet(roots: roots, startFrame: 1, count: 9, mode: .reverse), "user-facing bulk entry")
    let after = model.project
    expect(model.history.undoStack.count == 1 && model.selectedCelTrack == ids[1], "single history record, focus retained")
    expect(model.currentTime == 1 / 24.0, "scrub after commit")
    let undone = model.history.undo(current: after, time: model.currentTime)
    expect(undone?.0 == original && undone?.1 == 5 / 24.0, "undo both columns and time")
    let redone = model.history.redo(current: original, time: 5 / 24.0)
    expect(redone?.0 == after, "redo exact UUIDs")
    model.project = original
    let n = model.history.undoStack.count
    expect(!model.editCelSheet(roots: roots, startFrame: 4, count: 3, mode: .insert), "one track would overflow")
    expect(model.history.undoStack.count == n && model.project == original, "no partial write/history")
    let copy = try CelExposure.copySheet(rootIDs: roots, startFrame: 1, count: 5, in: original)
    expect(model.pasteCelSheet(copy, startFrame: 3), "overlapping clipboard span")
    for root in roots {
        var expected = numbers(root, in: original)
        expected.replaceSubrange(3..<8, with: Array(expected[1..<6]))
        expect(numbers(root, in: model.project) == expected, "copy snapshot is immune to self-overlap")
    }
    let copiedCells = try CelExposure.sheetCells(rootID: roots[0], startFrame: 3, count: 5, in: model.project)
    expect(copiedCells[2].isCut && copiedCells[2].drawingIndex == copiedCells[0].drawingIndex, "repeated same-cel boundary retained")
    let frozen = model.project
    expect(!model.pasteCelSheet(copy, startFrame: 8), "overflow paste refused")
    expect(model.project == frozen, "paste overflow retained original")
    let oldDrawing = original.layer(roots[0])!.childIDs[2]
    expect(model.editCelSheet(roots: roots, startFrame: 0, count: 12, mode: .blank), "clear entire sheet")
    let shelf = try CelExposure.drawingLibrary(rootID: roots[0], in: model.project)
    expect(shelf.first(where: { $0.id == oldDrawing })?.uses == 0, "unexposed art discoverable")
    expect(model.placeCelDrawing(root: roots[0], drawing: oldDrawing, startFrame: 0, count: 3), "recover unused drawing at frame zero")
    expect(CelExposure.active(rootID: roots[0], at: 0, in: model.project)?.id == oldDrawing, "zero uses actual user-selected drawing")
    expect(CelExposure.active(rootID: roots[0], at: 3 / 24, in: model.project)?.art == nil, "selection boundary restored")
    let placed = model.project
    expect(!model.placeCelDrawing(root: roots[1], drawing: oldDrawing, startFrame: 3, count: 1), "reject foreign drawing")
    expect(model.project == placed, "foreign drawing retained")
    var bad = original
    for (start, count) in [(Int.max, 2), (0, Int.max), (Int.min, 1), (0, 0), (12, 1), (11, 2)] {
        failure { try CelExposure.editSheet(rootIDs: roots, startFrame: start, count: count, mode: .hold, in: &bad) }
    }
    for list in [[], [roots[0], roots[0]], roots + [UUID()], (0..<33).map { _ in UUID() }] {
        failure { try CelExposure.editSheet(rootIDs: list, startFrame: 0, count: 3, mode: .blank, in: &bad) }
    }
    expect(bad == original, "unchecked model inputs never mutate")
    let idx = original.layerIndex(roots[1])!
    bad.layers[idx].anim.switchIndex.keys[1].time += 0.25 / 24.0
    let offGrid = bad
    failure { try CelExposure.editSheet(rootIDs: roots, startFrame: 0, count: 2, mode: .blank, in: &bad) }
    expect(bad == offGrid, "already off-grid data cannot silently snap")
    bad = original
    bad.layers[idx].tags.append("animuse:linked:test")
    let linked = bad
    failure { try CelExposure.editSheet(rootIDs: roots, startFrame: 0, count: 2, mode: .blank, in: &bad) }
    expect(bad == linked, "no mutation of linked source")
    bad = original
    var motion = LayerAnimation()
    motion.switchIndex.keys = [Keyframe(time: 0, value: 0)]
    let action = ActionClip(name: "覆盖后段", duration: 0.1, bones: [:], layers: [roots[1]: motion])
    try bad.storeAction(action)
    try bad.linkAction(clipID: action.id, name: "引用", start: 6 / 24, duration: 2 / 24)
    let withAction = bad
    failure { try CelExposure.editSheet(rootIDs: roots, startFrame: 0, count: 8, mode: .hold, in: &bad) }
    failure { try CelExposure.editSheet(rootIDs: roots, startFrame: 1, count: 1, mode: .insert, in: &bad) }
    failure { try CelExposure.pasteSheet(copy, startFrame: 5, in: &bad) }
    expect(bad == withAction, "crossing or shifting into action rejects entire batch")
    try CelExposure.editSheet(rootIDs: roots, startFrame: 0, count: 6, mode: .blank, in: &bad)
    expect(bad != withAction, "edits ending before action allowed")
    var stress = Project(name: "高帧率")
    stress.fps = 240
    stress.duration = 20
    let root = try CelExposure.create(name: "4000", in: &stress)
    let i = stress.layerIndex(root)!
    stress.layers[i].anim.switchIndex.keys = (0..<4_000).map { Keyframe(time: Double($0) / 240.0, value: 0) }
    let full = stress
    failure { try CelExposure.editSheet(rootIDs: [root], startFrame: 4020, count: 1, mode: .blank, in: &stress) }
    expect(stress == full, "new blank drawing rolled back at cut limit")
    let page = try CelExposure.sheetCells(rootID: root, startFrame: 3976, count: 24, in: stress)
    expect(page.count == 24 && page.allSatisfy(\.isCut), "page 24 rows without expanding timeline")
    print("PASS X-sheet AppModel undo/redo, clipboard, shelf recovery, limits, linked and action conflicts")
}

@MainActor func exportXSheetFixture() throws {
    var p = Project(name: "两轨曝光 · 对拍")
    p.fps = 24; p.duration = 2; p.canvasWidth = 384; p.canvasHeight = 216
    let ids = try ["橘色", "蓝色"].map { try CelExposure.create(name: $0, in: &p) }
    for (column, root) in ids.enumerated() {
        for f in 0..<12 {
            let color = column == 0 ? "#FD7348" : "#488DFF"
            let center = Vec2(27.0 + 30 * Double(f), column == 0 ? 56 : 160)
            let dot = VectorShape(fillHex: color, commands: Shapes.circle(center: center, r: 16))
            try CelExposure.append(dot, rootID: root, at: Double(f) / 24, in: &p)
        }
    }
    try CelExposure.editSheet(rootIDs: [ids[0]], startFrame: 0, count: 12, mode: .twos, in: &p)
    try CelExposure.editSheet(rootIDs: [ids[1]], startFrame: 0, count: 12, mode: .threes, in: &p)
    try CelExposure.editSheet(rootIDs: [ids[1]], startFrame: 0, count: 12, mode: .reverse, in: &p)
    let copy = try CelExposure.copySheet(rootIDs: ids, startFrame: 0, count: 12, in: p)
    try CelExposure.pasteSheet(copy, startFrame: 12, in: &p)
    try CelExposure.editSheet(rootIDs: ids, startFrame: 12, count: 12, mode: .reverse, in: &p)
    let cycle = try CelExposure.copySheet(rootIDs: ids, startFrame: 0, count: 24, in: p)
    try CelExposure.pasteSheet(cycle, startFrame: 24, in: &p)
    let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let archive = out.appendingPathComponent("SheetStudy.animuse-pack")
    try ProjectPack.save(p, audioURL: nil, to: archive)
    let saved = try ProjectPack.load(Data(contentsOf: archive)).0
    expect(saved == p, "exact saved two-column exposure round trip")
    for f in 0..<48 {
        let phase = f % 24
        let folded = phase < 12 ? phase : 23-phase
        let expected = [(folded / 2) * 2, ((11-folded) / 3) * 3]
        let pose = Pose(project: saved, time: Double(f) / 24)
        for (j, root) in ids.enumerated() {
            let children = saved.layer(root)!.childIDs
            let active = children.filter { pose.isVisible(saved.layer($0)!) }
            expect(active == [children[expected[j]]], "independent in-memory Pose oracle at frame \(f)")
        }
    }
    let html = HTMExport.encode(project: saved, audio: nil, options: .init(fps: 24, loops: true))
    try html.write(to: out.appendingPathComponent("SheetStudy.html"), atomically: true, encoding: .utf8)
    print("PASS X-sheet round trip + 48 native Pose samples per track")
}

try MainActor.assumeIsolated {
    try checkSheetModes()
    try checkSheetTransactions()
    try exportXSheetFixture()
}

@MainActor func checkSheetEditorEdges() throws {
    let (initial, ids) = try xsProject(240)
    let root = ids[0], child = initial.layer(root)!.childIDs[0]
    let model = AppModel()
    model.project = initial
    model.setSwitchIndex(root, 2)
    expect(numbers(root, in: model.project).prefix(2) == [2, 1], "properties picker changes zero default, preserves adjacent key")
    model.scrub(to: 2 / 240)
    model.setSwitchIndex(root, 0)
    expect(numbers(root, in: model.project).prefix(4) == [2, 1, 0, 1], "picker keeps all keys closer than 1/60th")
    let before = model.project
    model.setSwitchIndex(root, 499)
    model.selectLayer(child)
    model.deleteSelected()
    expect(model.project == before, "bad picker and direct child deletion cannot corrupt switch slots")
    var duplicate = initial
    let clip = Clipboard.copyLayer(root, from: initial, includeBones: false)
    let cloned = Clipboard.paste(clip, into: &duplicate, layerOffset: .zero)
    guard let id = cloned.first, let sheet = duplicate.layer(id) else { preconditionFailure("No cloned root") }
    expect(sheet.childIDs.count == 3 && sheet.childIDs.allSatisfy { duplicate.layer($0)?.parentID == id }, "entire cel tree remapped")
    expect(Set(sheet.childIDs).isDisjoint(with: initial.layer(root)!.childIDs), "copy independent of source")
    let content = try CelExposure.sheetCells(rootID: id, startFrame: 0, count: 12, in: duplicate)
    expect(content.map(\.drawingIndex) == numbers(root, in: initial), "duplicate preserves sheet exposure order")
    try CelExposure.editSheet(rootIDs: [id], startFrame: 0, count: 3, mode: .blank, in: &duplicate)
    expect(duplicate.layer(root) == initial.layer(root), "editing duplicate never changes source")
    let one = Clipboard.copyLayer(child, from: initial, includeBones: false)
    let independent = Clipboard.paste(one, into: &duplicate)
    let detached = duplicate.layer(independent.first)!
    expect(detached.parentID == nil && !detached.tags.contains(CelExposure.drawingTag), "single cel paste is a standalone vector")
    print("PASS X-sheet picker at 240 Hz, direct deletion guard and independent generic clipboard duplication")
}

try MainActor.assumeIsolated { try checkSheetEditorEdges() }
