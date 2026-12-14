import Foundation

/// A native drawing exposure sheet built on the same discrete switch channel
/// evaluated by editing, PSD, Metal and HTML. Each artwork is a normal vector
/// layer, not an external raster file or transient preview image.
enum CelExposure {
    static let rootTag = "animuse:cel-exposures"
    static let drawingTag = "animuse:cel-drawing"
    private static let limit = 500
    private static let epsilon = 1e-8
    enum Mode: String, CaseIterable, Sendable { case blank, duplicate, reuse }
    enum Problem: LocalizedError {
        case name, invalidTrack, frame, occupied, first, full, invalidGeometry, animatedDrawing, actionDriven, muted
        var errorDescription: String? {
            switch self {
            case .name: return "请输入 1 到 48 字的画格轨名称。"
            case .invalidTrack: return "请选中本工程的画格轨。该轨若已由智能骨骼控制，不能再直接写画格。"
            case .frame: return "请选取工程范围内的实际画格，不含片尾点。"
            case .occupied: return "该帧已用作曝光切点，请选空帧或先移动原切点。"
            case .first: return "第 0 帧是这条轨的起始画格。"
            case .full: return "每条轨最多保留 500 张独立画稿和 4,000 个曝光切点。"
            case .invalidGeometry: return "画稿或图层变换无效；未写入。"
            case .animatedDrawing: return "这张画稿已有逐点动画。要改变拓扑，请先复制当前画稿或烘焙当前形状。"
            case .muted: return "换画通道已静音。请先恢复通道，再直接绘制或复制当前画稿。"
            case .actionDriven: return "这个时间的可见画格由动作引用驱动。请先暂停该引用，或移到不受它覆盖的时刻。"
            }
        }
    }
    struct Row: Identifiable {
        let id: UUID
        let time: Double
        let drawing: Layer
    }
    static func isTrack(_ layer: Layer) -> Bool {
        layer.kind == .switchLayer && layer.tags.contains(rootTag)
    }
    static func parent(for layerID: UUID?, in p: Project) -> UUID? {
        guard let layer = p.layer(layerID) else { return nil }
        if isTrack(layer) { return layer.id }
        guard let root = p.layer(layer.parentID), isTrack(root), root.childIDs.contains(layer.id)
        else { return nil }
        return root.id
    }

    static func frameTime(_ t: Double, in p: Project) throws -> Double {
        guard t.isFinite, t >= 0, p.duration.isFinite, p.duration > 0,
              (1...240).contains(p.fps), t < 86_400, t < p.duration else { throw Problem.frame }
        let fps = p.frameRate
        let frame = (t * fps).rounded()
        guard frame < ceil(p.duration * fps - 1e-8) else { throw Problem.frame }
        return p.frameClock.seconds(Int(frame))
    }

    static func create(name: String, in p: inout Project) throws -> UUID {
        let s = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count <= 48, s.utf8.count <= 192,
              s.rangeOfCharacter(from: .controlCharacters) == nil else { throw Problem.name }
        let last = p.maxOrder
        guard last <= Int.max - 10 else { throw Problem.full }
        var root = Layer(name: s, kind: .switchLayer, order: last + 10, tags: [rootTag])
        let first = drawing(parent: root.id, number: 1)
        root.childIDs = [first.id]
        root.anim.switchIndex.keys = [Keyframe(time: 0, value: 0, easing: .linear)]
        p.layers.append(contentsOf: [root, first])
        return root.id
    }

    private static func drawing(parent: UUID, number: Int, copy: Layer? = nil) -> Layer {
        let art = copy?.art
        return Layer(name: "画格 " + String(number), kind: .vector, parentID: parent, order: number,
                     art: art, pivot: copy?.pivot ?? .zero, bounds: art?.bounds ?? .zero,
                     bindingMode: .rigid, tags: [drawingTag], anim: copy?.anim ?? LayerAnimation(),
                     effects: copy?.effects)
    }

    private static func trackIndex(_ id: UUID, in p: Project) throws -> Int {
        guard let i = p.layerIndex(id), isTrack(p.layers[i]), !p.layers[i].childIDs.isEmpty,
              p.layers[i].anim.switchIndex.isDiscrete, p.layers[i].anim.switchIndex.modifier == nil,
              !p.smartBoneList.contains(where: { $0.enabled && $0.targets.contains { t in
                  t.kind == .layerSwitch && t.targetID == id
              } }),
              !p.layers[i].tags.contains(where: { $0.hasPrefix("animuse:linked:") }) else { throw Problem.invalidTrack }
        return i
    }

    private static func verifyAuthoring(_ rootID: UUID, at time: Double, in p: Project) throws {
        // The setup drawing shown during mute isn't necessarily the drawing
        // under the playhead. Never overwrite it through a hidden cut.
        if p.layer(rootID)?.anim.switchIndex.isMuted == true { throw Problem.muted }
        // Don't write hidden source artwork while a non-destructive action is
        // actually exposing another drawing on the same channel.
        guard !p.actionInstanceList.isEmpty || p.linkedSceneList.contains(where: { $0.actionPlayback != nil }) else { return }
        let plain = p.layer(rootID)?.anim.switchIndex.value(at: time)
        let visible = p.evaluatingActions(at: time).layer(rootID)?.anim.switchIndex.value(at: time)
        guard visible == plain else { throw Problem.actionDriven }
    }

    private static func matching(_ t: Double, keys: [Keyframe]) -> Int? {
        keys.firstIndex { abs($0.time - t) <= epsilon }
    }

    static func active(rootID: UUID, at t: Double, in p: Project) -> Layer? {
        guard t.isFinite, let i = try? trackIndex(rootID, in: p) else { return nil }
        let root = p.layers[i], value = root.anim.switchIndex.value(at: t)
        guard let idx = Int(exactly: value), root.childIDs.indices.contains(idx),
              let cel = p.layer(root.childIDs[idx]), cel.kind == .vector,
              cel.parentID == rootID, cel.tags.contains(drawingTag) else { return nil }
        return cel
    }

    static func rows(rootID: UUID, in p: Project) -> [Row] {
        guard let i = try? trackIndex(rootID, in: p) else { return [] }
        let root = p.layers[i]
        return root.anim.switchIndex.keys.compactMap { key in
            guard let idx = Int(exactly: key.value), root.childIDs.indices.contains(idx),
                  let cel = p.layer(root.childIDs[idx]), cel.parentID == rootID,
                  cel.tags.contains(drawingTag) else { return nil }
            return Row(id: key.id, time: key.time, drawing: cel)
        }
    }

    @discardableResult static func stamp(rootID: UUID, at: Double, mode: Mode, in p: inout Project) throws -> UUID {
        let t = try frameTime(at, in: p)
        let i = try trackIndex(rootID, in: p)
        let root = p.layers[i]
        try verifyAuthoring(rootID, at: t, in: p)
        guard let old = active(rootID: rootID, at: t, in: p) else { throw Problem.invalidTrack }
        if matching(t, keys: root.anim.switchIndex.keys) != nil {
            if mode == .reuse { return old.id }
            throw Problem.occupied
        }
        guard root.anim.switchIndex.keys.count < 4_000 else { throw Problem.full }
        let index: Int, id: UUID
        if mode == .reuse {
            guard let j = root.childIDs.firstIndex(of: old.id) else { throw Problem.invalidTrack }
            index = j; id = old.id
        } else {
            guard root.childIDs.count < limit else { throw Problem.full }
            var copy = old
            if mode == .duplicate, old.hasSmartShapes {
                guard let sample = VectorPointPose(layer: old, pose: Pose(project: p, time: t)) else { throw Problem.invalidGeometry }
                copy.art = sample.posed
                copy.bounds = sample.posed.bounds
            } else if mode == .duplicate, old.hasPointKeys {
                copy.art = old.vectorArt(at: t, samplingPaint: false)
                copy.bounds = copy.art?.bounds ?? .zero
            }
            let next = drawing(parent: root.id, number: root.childIDs.count + 1, copy: mode == .duplicate ? copy : nil)
            index = root.childIDs.count; id = next.id
            p.layers.append(next)
            p.layers[i].childIDs.append(id)
        }
        let key = Keyframe(time: t, value: Double(index), easing: .linear)
        let j = root.anim.switchIndex.keys.firstIndex { $0.time > t } ?? root.anim.switchIndex.keys.count
        p.layers[i].anim.switchIndex.keys.insert(key, at: j)
        return id
    }

    static func eraseKey(rootID: UUID, at: Double, in p: inout Project) throws {
        let t = try frameTime(at, in: p), i = try trackIndex(rootID, in: p)
        try verifyAuthoring(rootID, at: t, in: p)
        guard t > epsilon else { throw Problem.first }
        guard let k = matching(t, keys: p.layers[i].anim.switchIndex.keys) else { throw Problem.frame }
        // Do not delete the drawing. Other exposures, or Undo, can still use it.
        p.layers[i].anim.switchIndex.keys.remove(at: k)
    }

    static func moveKey(rootID: UUID, from: Double, to: Double, in p: inout Project) throws {
        let a = try frameTime(from, in: p), b = try frameTime(to, in: p)
        let i = try trackIndex(rootID, in: p)
        try verifyAuthoring(rootID, at: a, in: p)
        try verifyAuthoring(rootID, at: b, in: p)
        guard a > epsilon, b > epsilon else { throw Problem.first }
        var keys = p.layers[i].anim.switchIndex.keys
        guard let k = matching(a, keys: keys) else { throw Problem.frame }
        guard a != b else { return }
        guard matching(b, keys: keys) == nil else { throw Problem.occupied }
        keys[k].time = b
        keys.sort { $0.time < $1.time }
        p.layers[i].anim.switchIndex.keys = keys
    }

    /// Capture a normal vector layer's artwork and style into the current frame;
    /// no file access or transform/rigger copy. Existing non-empty art is not
    /// overwritten unless the user chose that explicitly.
    @discardableResult static func capture(vectorID: UUID, rootID: UUID, at: Double,
                                           replace: Bool = false, in p: inout Project) throws -> UUID {
        let t = try frameTime(at, in: p)
        try verifyAuthoring(rootID, at: t, in: p)
        guard let source = p.layer(vectorID), source.kind == .vector, let art = source.vectorArt(at: t), !art.isEmpty,
              art.shapes.count <= 2_000 else { throw Problem.invalidGeometry }
        var draft = p
        let i = try trackIndex(rootID, in: draft)
        let id = matching(t, keys: draft.layers[i].anim.switchIndex.keys) == nil
            ? try stamp(rootID: rootID, at: t, mode: .blank, in: &draft)
            : active(rootID: rootID, at: t, in: draft)?.id
        guard let id, let j = draft.layerIndex(id), id != vectorID,
              replace || draft.layers[j].art?.isEmpty != false else { throw Problem.occupied }
        guard !draft.layers[j].hasPointKeys, !draft.layers[j].hasSmartShapes else { throw Problem.animatedDrawing }
        let pose = Pose(project: p, time: t)
        let from = pose.layerTransform[vectorID] ?? .identity
        let to = Pose(project: draft, time: t).layerTransform[id] ?? .identity
        guard abs(to.a * to.d - to.b * to.c) > 1e-10, source.boundBoneIDs.isEmpty else { throw Problem.invalidGeometry }
        let sample = source.hasSmartShapes ? VectorPointPose(layer: source, pose: pose)?.posed : art
        guard let sample else { throw Problem.invalidGeometry }
        var rebased = sample.transformed(by: to.inverted * from)
        // Capturing a drawing freezes its appearance, not a stale link to the
        // source gradient animation (which could replay after the exposure).
        for n in rebased.shapes.indices { rebased.shapes[n].paintStyle = nil }
        draft.layers[j].art = rebased
        draft.layers[j].bounds = rebased.bounds
        p = draft
        return id
    }

    /// A freehand stroke creates a blank cel when it lands inside a hold;
    /// further strokes on that frame amend the same drawing with one Undo each.
    @discardableResult static func append(_ shape: VectorShape, rootID: UUID, at: Double, in p: inout Project) throws -> UUID {
        let t = try frameTime(at, in: p)
        try verifyAuthoring(rootID, at: t, in: p)
        var draft = p
        let i = try trackIndex(rootID, in: draft)
        let id = matching(t, keys: draft.layers[i].anim.switchIndex.keys) != nil
            ? active(rootID: rootID, at: t, in: draft)?.id
            : try stamp(rootID: rootID, at: t, mode: .blank, in: &draft)
        guard let id, let j = draft.layerIndex(id), draft.layers[j].boundBoneIDs.isEmpty,
              shape.strokeWidth.isFinite else { throw Problem.invalidGeometry }
        guard !draft.layers[j].hasPointKeys, !draft.layers[j].hasSmartShapes else { throw Problem.animatedDrawing }
        let matrix = Pose(project: draft, time: t).layerTransform[id] ?? .identity
        let det = matrix.a * matrix.d - matrix.b * matrix.c
        guard det.isFinite, abs(det) > 1e-10 else { throw Problem.invalidGeometry }
        var local = shape
        local.commands = VectorArt.transformed(shape.commands, by: matrix.inverted)
        local.strokeWidth = local.strokeWidth / abs(det).squareRoot()
        var shapes = draft.layers[j].art?.shapes ?? []
        guard shapes.count < 2_000, !local.commands.isEmpty else { throw Problem.full }
        shapes.append(local)
        let art = VectorArt(shapes: shapes)
        guard [art.bounds.minX, art.bounds.minY, art.bounds.maxX, art.bounds.maxY].allSatisfy({ $0.isFinite }) else {
            throw Problem.invalidGeometry
        }
        draft.layers[j].art = art
        draft.layers[j].bounds = art.bounds
        p = draft
        return id
    }
}

// MARK: - Multi-track exposure sheet

extension CelExposure {
    /// Every edit addresses zero-based project *frames*, never arbitrary seconds.
    /// Only the chosen switch channels move. A shared cel still has its own
    /// absolute transform/point-animation clock; sound and camera do not ripple.
    enum SheetMode: String, CaseIterable, Sendable {
        case hold, blank, duplicate, twos, threes, reverse, insert, delete

        var title: String {
            switch self {
            case .hold: return "保持首格"
            case .blank: return "置空"
            case .duplicate: return "独立复制首格"
            case .twos: return "一拍二"
            case .threes: return "一拍三"
            case .reverse: return "倒放"
            case .insert: return "插入留格"
            case .delete: return "删除并前移"
            }
        }

        var detail: String {
            switch self {
            case .hold: return "选区全部使用首帧画稿，区间结束时恢复。"
            case .blank: return "每条轨新建一张空白画稿，原稿留在画稿库。"
            case .duplicate: return "把首帧的画稿复制为独立画格。逐点动画取首帧形状。"
            case .twos: return "从选区首帧起，每两帧采一张现有画稿。"
            case .threes: return "从选区首帧起，每三帧采一张现有画稿。"
            case .reverse: return "镜像选区内的曝光顺序，保留每段的停留帧数。"
            case .insert: return "向后推移切点，空出位置延续前一格。片长固定，挤出切点会拒绝。"
            case .delete: return "移除选区并把后续画格前移，片尾留格，原稿仍在画稿库。"
            }
        }
    }

    enum SheetProblem: LocalizedError {
        case tracks, range, grid, missingDrawing, tail, allFrames, busy, clipped
        var errorDescription: String? {
            switch self {
            case .tracks: return "请选 1 至 32 条不重复的本工程画格轨。"
            case .range: return "起始帧从 0 算起，单次可编辑片长内的 1 至 4,000 帧。"
            case .grid: return "曝光切点不在当前帧率的有效网格上，或起始格已损坏。未改动任何轨。"
            case .missingDrawing: return "找不到这条轨所属的画稿；不能跨轨错用画稿。"
            case .tail: return "插入会把曝光切点推出片尾。请减少插入帧数或先延长工程。"
            case .allFrames: return "请保留至少一帧原始曝光。清空整轨可使用“置空”。"
            case .busy: return "动作引用正在驱动受影响的画格。请暂停引用或缩小选区。"
            case .clipped: return "复制的画格已失效，或粘贴会超出片尾。"
            }
        }
    }

    struct SheetCell: Identifiable, Equatable {
        var id: Int { frame }
        let frame: Int
        let drawingIndex: Int
        let isCut: Bool
        let blank: Bool
    }

    struct SheetDrawing: Identifiable {
        var id: UUID { layer.id }
        let layer: Layer
        let index: Int
        let uses: Int
    }

    /// UUIDs, not layer indices, make copied exposures safe across Undo, reorder
    /// and a document switch. Pasting never implicitly imports or clones art.
    struct SheetCopy {
        fileprivate struct Column {
            let rootID: UUID
            let drawings: [UUID]
            let cuts: Set<Int>
        }
        fileprivate let columns: [Column]
        let count: Int
        var rootIDs: [UUID] { columns.map(\.rootID) }
    }

    static func sheetFrameCount(in p: Project) -> Int {
        guard (1...240).contains(p.fps), p.duration.isFinite, p.duration > 0, p.duration <= 86_400 else { return 0 }
        return max(0, Int(ceil(p.duration * p.frameRate - 1e-8)))
    }

    private static func sheetRange(_ ids: [UUID], _ start: Int, _ count: Int, in p: Project) throws -> Range<Int> {
        guard (1...32).contains(ids.count), Set(ids).count == ids.count else { throw SheetProblem.tracks }
        let total = sheetFrameCount(in: p)
        // Subtract only after bounding count; hostile model inputs can be Int.max.
        guard (1...4_000).contains(count), start >= 0, start <= total - count else { throw SheetProblem.range }
        return start..<(start + count)
    }

    /// Read-only view of one authored column. Keep only cut points, not an
    /// expanded per-frame timeline, even in a multi-hour document.
    private struct SheetTrack {
        var index: Int
        var cuts: [Int: Keyframe]
        var drawings: [SheetDrawing]
        var frames: [Int]

        func value(at frame: Int) -> Int {
            var lo = 0, hi = frames.count
            while lo < hi {
                let m = (lo + hi) / 2
                if frames[m] <= frame { lo = m + 1 } else { hi = m }
            }
            // The initializer verifies an anchor at 0 and all drawing indices.
            return Int(cuts[frames[max(0, lo - 1)]]!.value)
        }
    }

    private static func sheetTrack(_ id: UUID, in p: Project) throws -> SheetTrack {
        let i = try trackIndex(id, in: p)
        let root = p.layers[i], track = root.anim.switchIndex
        let total = sheetFrameCount(in: p)
        guard total > 0, root.childIDs.count <= limit, track.keys.count <= 4_000,
              track.keys.first?.time == 0, track.keys.first?.value == track.defaultValue else { throw SheetProblem.grid }
        let childSet = Set(root.childIDs)
        guard childSet.count == root.childIDs.count else { throw SheetProblem.missingDrawing }
        var children = [UUID: Layer]()
        for layer in p.layers where childSet.contains(layer.id) {
            guard layer.kind == .vector, layer.parentID == id, layer.tags.contains(drawingTag),
                  children.updateValue(layer, forKey: layer.id) == nil else { throw SheetProblem.missingDrawing }
        }
        var uses = [Int](repeating: 0, count: root.childIDs.count)
        var cuts = [Int: Keyframe](), frames = [Int](), keyIDs = Set<UUID>()
        let fps = p.frameRate
        for key in track.keys {
            guard let n = Int(exactly: (key.time * fps).rounded()), (0..<total).contains(n),
                  n > (frames.last ?? -1), keyIDs.insert(key.id).inserted,
                  abs(key.time - p.frameClock.seconds(n)) <= epsilon,
                  let j = Int(exactly: key.value), uses.indices.contains(j) else { throw SheetProblem.grid }
            cuts[n] = key
            frames.append(n)
            uses[j] += 1
        }
        let entries: [SheetDrawing] = try root.childIDs.enumerated().map { j, child in
            guard let layer = children[child] else { throw SheetProblem.missingDrawing }
            return SheetDrawing(layer: layer, index: j, uses: uses[j])
        }
        return SheetTrack(index: i, cuts: cuts, drawings: entries, frames: frames)
    }

    static func drawingLibrary(rootID: UUID, in p: Project) throws -> [SheetDrawing] {
        try sheetTrack(rootID, in: p).drawings
    }

    static func sheetCells(rootID: UUID, startFrame: Int, count: Int, in p: Project) throws -> [SheetCell] {
        let range = try sheetRange([rootID], startFrame, count, in: p)
        let column = try sheetTrack(rootID, in: p)
        return range.map { f in
            let n = column.value(at: f)
            return SheetCell(frame: f, drawingIndex: n, isCut: column.cuts[f] != nil,
                             blank: column.drawings[n].layer.art?.isEmpty != false)
        }
    }

    /// Reject the entire affected interval, even when an action happens to
    /// select the same drawing at the start. A ripple also changes later cells.
    private static func checkSheetDrivers(_ ids: [UUID], range: Range<Int>, in p: Project) throws {
        let start = p.frameClock.seconds(range.lowerBound)
        let end = min(p.duration, p.frameClock.seconds(range.upperBound))
        func check(_ clips: [ActionClip], _ items: [ActionInstance]) throws {
            for item in items where !item.muted && item.weight >= 0.5 && item.start < end && item.end.nextUp >= start {
                if let clip = clips.first(where: { $0.id == item.clipID }),
                   ids.contains(where: { clip.layers[$0]?.switchIndex.isEmpty == false && clip.layers[$0]?.switchIndex.isMuted != true }) { throw SheetProblem.busy }
            }
        }
        try check(p.actionList, p.actionInstanceList)
        for link in p.linkedSceneList {
            if let playback = link.actionPlayback { try check(playback.clips, playback.instances) }
        }
    }

    static func copySheet(rootIDs: [UUID], startFrame: Int, count: Int, in p: Project) throws -> SheetCopy {
        let range = try sheetRange(rootIDs, startFrame, count, in: p)
        try checkSheetDrivers(rootIDs, range: range, in: p)
        let columns = try rootIDs.map { id -> SheetCopy.Column in
            let source = try sheetTrack(id, in: p)
            let art = range.map { source.drawings[source.value(at: $0)].id }
            let cuts = Set(range.filter { source.cuts[$0] != nil }.map { $0 - startFrame })
            return .init(rootID: id, drawings: art, cuts: cuts)
        }
        return SheetCopy(columns: columns, count: count)
    }

    static func pasteSheet(_ copy: SheetCopy, startFrame: Int, in p: inout Project) throws {
        let range = try sheetRange(copy.rootIDs, startFrame, copy.count, in: p)
        try checkSheetDrivers(copy.rootIDs, range: range, in: p)
        var draft = p
        for column in copy.columns {
            let source = try sheetTrack(column.rootID, in: draft)
            let slots = Dictionary(uniqueKeysWithValues: source.drawings.map { ($0.id, $0.index) })
            var entries = [Int: Int]()
            for (f, id) in column.drawings.enumerated() where f == 0 || column.cuts.contains(f) {
                guard let slot = slots[id] else { throw SheetProblem.clipped }
                entries[f + startFrame] = slot
            }
            try replaceSheet(source, range: range, entries: entries, in: &draft)
        }
        p = draft
    }

    /// The regular switch picker exposes through the next authored cut, unlike
    /// placing a drawing from the shelf, which restores the tail of the range.
    static func chooseDrawing(rootID: UUID, index: Int, at time: Double, in p: inout Project) throws {
        let t = try frameTime(time, in: p)
        let frame = Int((t * p.frameRate).rounded())
        let track = try sheetTrack(rootID, in: p)
        guard track.drawings.indices.contains(index) else { throw SheetProblem.missingDrawing }
        let end = track.frames.first(where: { $0 > frame }) ?? sheetFrameCount(in: p)
        try checkSheetDrivers([rootID], range: frame..<end, in: p)
        try replaceSheet(track, range: frame..<end, entries: [frame: index], in: &p)
    }

    static func exposeDrawing(rootID: UUID, drawingID: UUID, startFrame: Int, count: Int, in p: inout Project) throws {
        let range = try sheetRange([rootID], startFrame, count, in: p)
        try checkSheetDrivers([rootID], range: range, in: p)
        let source = try sheetTrack(rootID, in: p)
        guard let entry = source.drawings.first(where: { $0.id == drawingID }) else { throw SheetProblem.missingDrawing }
        try replaceSheet(source, range: range, entries: [startFrame: entry.index], in: &p)
    }

    /// Write a bounded interval and restore the pre-edit drawing at its trailing
    /// edge. A deliberately repeated same-drawing key is a drawing/edit boundary.
    private static func replaceSheet(_ source: SheetTrack, range: Range<Int>, entries: [Int: Int],
                                    in p: inout Project) throws {
        let end = range.upperBound
        var cuts = source.cuts.filter { !range.contains($0.key) }
        for (f, value) in entries {
            var key = source.cuts[f] ?? Keyframe(time: 0, value: 0, easing: .linear)
            key.value = Double(value)
            cuts[f] = key
        }
        if end < sheetFrameCount(in: p), cuts[end] == nil,
           let last = entries.keys.max(), entries[last] != source.value(at: end) {
            cuts[end] = Keyframe(time: 0, value: Double(source.value(at: end)), easing: .linear)
        }
        try commitSheet(cuts, index: source.index, in: &p)
    }

    private static func commitSheet(_ cuts: [Int: Keyframe], index: Int, in p: inout Project) throws {
        guard cuts.count <= 4_000 else { throw Problem.full }
        guard let first = cuts[0] else { throw SheetProblem.grid }
        let keys = cuts.keys.sorted().map { frame -> Keyframe in
            var key = cuts[frame]!
            key.time = p.frameClock.seconds(frame)
            return key
        }
        // Frame zero is also the setup child used during channel mute.
        // Keep frame zero, time >0, editor, HTML and saved project in agreement.
        p.layers[index].anim.switchIndex.defaultValue = first.value
        p.layers[index].anim.switchIndex.keys = keys
    }

    static func editSheet(rootIDs: [UUID], startFrame: Int, count: Int, mode: SheetMode, in p: inout Project) throws {
        let range = try sheetRange(rootIDs, startFrame, count, in: p)
        let total = sheetFrameCount(in: p), end = range.upperBound
        let ripple = mode == .insert || mode == .delete
        if ripple && count == total { throw SheetProblem.allFrames }
        try checkSheetDrivers(rootIDs, range: startFrame..<(ripple ? total : end), in: p)
        var draft = p
        for id in rootIDs {
            let source = try sheetTrack(id, in: draft)
            var entries = [Int: Int]()
            switch mode {
            case .insert:
                var cuts = [Int: Keyframe]()
                for (f, key) in source.cuts {
                    let target = f < startFrame ? f : f + count
                    guard target < total else { throw SheetProblem.tail }
                    cuts[target] = key
                }
                if startFrame == 0 {
                    cuts[0] = source.cuts[0]
                    cuts[count]?.id = UUID()
                }
                try commitSheet(cuts, index: source.index, in: &draft)
                continue
            case .delete:
                var cuts = [Int: Keyframe]()
                for (f, key) in source.cuts where !range.contains(f) {
                    cuts[f < startFrame ? f : f - count] = key
                }
                if end < total, cuts[startFrame] == nil,
                   startFrame == 0 || source.value(at: startFrame - 1) != source.value(at: end) {
                    cuts[startFrame] = Keyframe(time: 0, value: Double(source.value(at: end)), easing: .linear)
                }
                if startFrame == 0 { cuts[0]?.id = source.cuts[0]!.id }
                try commitSheet(cuts, index: source.index, in: &draft)
                continue
            case .hold:
                entries[startFrame] = source.value(at: startFrame)
            case .blank, .duplicate:
                let next = source.drawings.count
                guard next < limit else { throw Problem.full }
                var existing = source.drawings[source.value(at: startFrame)].layer
                if mode == .duplicate, existing.hasSmartShapes {
                    let pose = Pose(project: p, time: p.frameClock.seconds(startFrame))
                    guard let sample = VectorPointPose(layer: existing, pose: pose) else { throw Problem.invalidGeometry }
                    existing.art = sample.posed
                    existing.bounds = sample.posed.bounds
                } else if mode == .duplicate, existing.hasPointKeys {
                    existing.art = existing.vectorArt(at: p.frameClock.seconds(startFrame), samplingPaint: false)
                    existing.bounds = existing.art?.bounds ?? .zero
                }
                let new = drawing(parent: id, number: next + 1, copy: mode == .duplicate ? existing : nil)
                draft.layers.append(new)
                draft.layers[source.index].childIDs.append(new.id)
                entries[startFrame] = next
            case .twos, .threes:
                for f in stride(from: startFrame, to: end, by: mode == .twos ? 2 : 3) {
                    entries[f] = source.value(at: f)
                }
            case .reverse:
                entries[startFrame] = source.value(at: end - 1)
                for f in source.frames where f > startFrame && f < end {
                    entries[startFrame + end - f] = source.value(at: f - 1)
                }
            }
            try replaceSheet(source, range: range, entries: entries, in: &draft)
        }
        p = draft
    }
}

// MARK: - Portable, editable cel libraries

extension CelExposure {
    /// Indices refer to the ordered track list in *two frozen snapshots*. No
    /// arbitrary filename, locator, command or user-provided UUID in this API.
    struct Transfer: Equatable {
        enum Content: String, CaseIterable {
            case drawing, strip, library
            var title: String {
                switch self {
                case .drawing: return "一张画稿"
                case .strip: return "连续曝光"
                case .library: return "整轨画稿库"
                }
            }
        }
        var source = 0
        var destination = -1 // explicit new track
        var content = Content.drawing
        var slot = 0 // drawing index or first source frame
        var start = 0
        var count = 1
        var insert = false
        var reuse = true
        var valid: Bool {
            guard (0...9999).contains(source), (-1...9999).contains(destination),
                  (0...20_736_000).contains(start), (1...4000).contains(count) else { return false }
            switch content {
            case .drawing: return (0..<500).contains(slot)
            case .strip: return (0...20_736_000).contains(slot)
            case .library: return slot == 0 && start == 0 && count == 1 && !insert
            }
        }
        var description: String {
            let dst = destination == -1 ? "新轨" : "目标轨\(destination)"
            let use = reuse ? "复用" : "独立"
            if content == .library { return "源轨\(source) 整库 \(dst) \(use)" }
            let from = (content == .drawing ? "画稿" : "曝光") + String(slot)
            return "源轨\(source) \(from) \(dst) 起帧\(start) 帧数\(count) \(insert ? "插入" : "覆盖") \(use)"
        }
    }

    struct TransferResult {
        let project: Project
        let root: UUID
        let added: Int
        let reused: Int
        let cuts: Int
        let replaced: Int
        let mapped: [Int: UUID]
    }
    enum TransferProblem: LocalizedError {
        case missing, linked, invalid, identical
        var errorDescription: String? {
            switch self {
            case .missing: return "请核对源轨、目标轨、画稿编号和帧范围。"
            case .linked: return "请先解除画稿上的骨骼、蒙版、动作或变形器依赖，再打包导入。"
            case .invalid: return "所选画稿包含无效或过大的矢量、动画或特效，未写入任何画稿。"
            case .identical: return "这些画稿与曝光已经存在；没有重复写入。"
            }
        }
    }

    static func orderedTracks(in p: Project) -> [Layer] {
        p.layers.filter(isTrack).sorted {
            if $0.order == $1.order { return $0.id.uuidString < $1.id.uuidString }
            return $0.order < $1.order
        }
    }

    /// Local coordinates and animation clocks belong to the drawing. Transfer
    /// those records, not the source parent transform or any scene dependencies.
    /// When looking up a previous import, normalize only identity slots before
    /// comparing the entire editable layer. Modified art must never be replaced.
    private static func detached(_ original: Layer, to root: UUID, order: Int,
                                 tag: String, matching local: Layer? = nil) throws -> Layer {
        guard original.boundBoneIDs.isEmpty, original.childIDs.isEmpty, original.maskLayerID == nil,
              original.maskStencils.isEmpty, original.memberMask == nil, original.jointPatch == nil,
              original.pathFollow == nil, !original.hasCurvers, !original.hasSmartShapes,
              original.smartChannels == nil, original.warpCage == nil, original.stageLane == nil,
              original.assetID == nil, original.timelineBlock == nil,
              !original.tags.contains(where: { $0.hasPrefix("animuse:linked:") })
        else { throw TransferProblem.linked }
        func renewed(_ source: Track, _ old: Track?) throws -> Track {
            guard abs(source.defaultValue) <= 1_000_000, source.keys.count <= 40_000 else { throw TransferProblem.invalid }
            var result = source, previous = -Double.infinity
            for i in result.keys.indices {
                let k = result.keys[i]
                guard (0...1_000_000).contains(k.time), k.time > previous,
                      abs(k.value) <= 1_000_000 else { throw TransferProblem.invalid }
                previous = k.time
                result.keys[i].id = old.flatMap { $0.keys.indices.contains(i) ? $0.keys[i].id : nil } ?? UUID()
            }
            return result
        }
        var art = original.art
        guard VectorPointAnimation.valid(original.pivot), (art?.shapes.count ?? 0) <= 2000,
              (0...4096).contains(original.effectSettings.padding),
              original.name.utf8.count <= 512 else { throw TransferProblem.invalid }
        if var drawing = art {
            // Check before bounding/rasterization. In particular do not trust
            // serialized bounds on untrusted local files or embedded UUID links.
            var budget = 250_000
            for i in drawing.shapes.indices {
                var shape = drawing.shapes[i]
                budget -= shape.commands.count
                guard budget >= 0, (0...4096).contains(shape.strokeWidth),
                      (0...1).contains(shape.opacity) else { throw TransferProblem.invalid }
                for c in shape.commands {
                    let valid: Bool
                    switch c {
                    case .move(let p), .line(let p): valid = VectorPointAnimation.valid(p)
                    case .quad(let c,let p): valid = VectorPointAnimation.valid(c) && VectorPointAnimation.valid(p)
                    case .cubic(let c,let d,let p):
                        valid = VectorPointAnimation.valid(c) && VectorPointAnimation.valid(d) && VectorPointAnimation.valid(p)
                    case .close: valid = true
                    }
                    if !valid { throw TransferProblem.invalid }
                }
                shape.styleLinks = nil
                shape.paintStyle?.name = ""
                let old = local?.art.flatMap { $0.shapes.indices.contains(i) ? $0.shapes[i] : nil }
                if let r = shape.liquidRadiusTrack { shape.liquidRadiusTrack = try renewed(r,old?.liquidRadiusTrack) }
                if let r = shape.paintOrderTrack { shape.paintOrderTrack = try renewed(r,old?.paintOrderTrack) }
                drawing.shapes[i] = shape
            }
            drawing.bounds = drawing.isEmpty ? .zero : VectorArt.computeBounds(drawing.shapes)
            art = drawing
        }
        var anim = original.anim
        for path: WritableKeyPath<LayerAnimation, Track> in [\.x, \.y, \.scaleX, \.scaleY, \.rotation, \.opacity, \.switchIndex] {
            anim[keyPath:path] = try renewed(anim[keyPath:path], local?.anim[keyPath:path])
        }
        var result = Layer(id: local?.id ?? UUID(), name: original.name, kind: .vector,
                           parentID: root, order: order, visible: original.visible,
                           art: art, pivot: original.pivot, bounds: art?.bounds ?? .zero,
                           bindingMode: .rigid, tags: [drawingTag,tag], anim: anim, effects: original.effects)
        result.blendMode = original.blendMode
        result.planeDistance = original.planeDistance
        if var point = original.pointAnimation {
            for i in point.keys.indices {
                let k = point.keys[i]
                let id = local?.pointAnimation.flatMap { $0.keys.indices.contains(i) ? $0.keys[i].id : nil } ?? UUID()
                var copy = VectorPointKey(id:id,time:k.time,positions:k.positions,easing:k.easing,hold:k.hold)
                copy.curveWindow = k.curveWindow
                point.keys[i] = copy
            }
            result.pointAnimation = point
        }
        return result
    }

    /// A pure transaction. Returns a complete candidate, never mutates the
    /// source, the editor, other tracks, an audio clip or a file. Exposure edits
    /// preserve real cut boundaries even where adjacent drawings are identical.
    static func transfer(_ choice: Transfer, from source: Project, into target: Project) throws -> TransferResult {
        let src = orderedTracks(in:source), dst = orderedTracks(in:target)
        guard choice.valid, src.indices.contains(choice.source),
              choice.destination == -1 || dst.indices.contains(choice.destination) else { throw TransferProblem.missing }
        let sourceID = src[choice.source].id
        let track = try sheetTrack(sourceID,in:source)
        var slots: [Int], events = [Int:Int]()
        switch choice.content {
        case .drawing:
            guard track.drawings.indices.contains(choice.slot) else { throw SheetProblem.missingDrawing }
            slots = [choice.slot]; events[choice.start] = choice.slot
        case .strip:
            let span = try sheetRange([sourceID],choice.slot,choice.count,in:source)
            guard !src[choice.source].anim.switchIndex.isMuted else { throw Problem.muted }
            try checkSheetDrivers([sourceID],range:span,in:source)
            events[choice.start] = track.value(at:choice.slot)
            for f in track.frames where span.contains(f) { events[choice.start + f - choice.slot] = track.value(at:f) }
            slots = Set(events.values).sorted()
        case .library: slots = Array(track.drawings.indices)
        }
        let touched = Set(slots.map { track.drawings[$0].id })
        guard !source.actionList.contains(where: { !touched.isDisjoint(with:$0.layers.keys) }),
              !source.smartBoneList.contains(where: { $0.enabled && $0.targets.contains(where:{ touched.contains($0.targetID) }) })
        else { throw TransferProblem.linked }
        var draft = target
        let root: UUID
        if choice.destination == -1 {
            let name = "画稿 · " + String(src[choice.source].name.prefix(40))
            root = try create(name:name,in:&draft)
        } else { root = dst[choice.destination].id }
        var changed: Range<Int>?
        if choice.content != .library {
            if draft.layer(root)?.anim.switchIndex.isMuted == true { throw Problem.muted }
            changed = try sheetRange([root],choice.start,choice.count,in:draft)
            if choice.insert {
                try editSheet(rootIDs:[root],startFrame:choice.start,count:choice.count,mode:.insert,in:&draft)
            } else if let changed {
                try checkSheetDrivers([root], range:changed, in:draft)
            }
        }
        let column = try sheetTrack(root,in:draft)
        var added = 0, mapped = [Int:UUID](), indices = [Int:Int]()
        for n in slots {
            try Task.checkCancellation()
            let item = track.drawings[n].layer
            let tag = "animuse:cel-source:" + sourceID.uuidString + ":" + item.id.uuidString
            if choice.reuse, let hit = try column.drawings.first(where: { entry in
                guard entry.layer.tags.contains(tag) else { return false }
                return try detached(item,to:root,order:entry.layer.order,tag:tag,matching:entry.layer) == entry.layer
            }) {
                mapped[n] = hit.id; indices[n] = hit.index
                continue
            }
            let next = draft.layers[column.index].childIDs.count
            guard next < limit else { throw Problem.full }
            let copy = try detached(item,to:root,order:next+1,tag:tag)
            draft.layers.append(copy)
            draft.layers[column.index].childIDs.append(copy.id)
            mapped[n] = copy.id; indices[n] = next; added += 1
        }
        var replaced = 0
        if let changed {
            var writes = [Int:Int]()
            for (f,s) in events {
                guard let index = indices[s] else { throw TransferProblem.missing }
                writes[f] = index
            }
            if !choice.insert { replaced = column.frames.filter(changed.contains).count }
            try replaceSheet(column, range:changed, entries:writes, in:&draft)
        }
        guard draft != target else { throw TransferProblem.identical }
        _ = try sheetTrack(root,in:draft)
        try ProjectFile.validate(draft)
        return .init(project:draft,root:root,added:added,reused:slots.count-added,
                     cuts:events.count,replaced:replaced,mapped:mapped)
    }
}
