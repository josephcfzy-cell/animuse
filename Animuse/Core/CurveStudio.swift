import Foundation

/// Named combinations of authored tracks. The chart, touch edits and reviewed
/// planner requests all address the same TimelineChannel/TimelineKey identities.
/// No output is baked and no unselected key is deleted to make room.
enum CurveStudio {
    static let palette = [
        "#65D3FF","#FFA770","#68E2A8","#E5A1FF",
        "#FF7994","#F3DC62","#84A7FF","#ADEC6D",
        "#FF92D2","#58E7E0","#EABD87","#A7B2CC",
        "#CE96FF","#F7F1CA","#93F7CF","#CFCCFF"
    ]
    enum Problem: LocalizedError, Equatable {
        case name, missing, duplicate, stale, locked, drivenHold, selection, range, order, value, handle, terminal, unchanged, motion, sourceRange, stagger, rebound
        var errorDescription: String? {
            switch self {
            case .name: return "轨道组名称限 1–64 字，请勿使用控制字符或首尾空格。"
            case .missing: return "未找到唯一匹配的轨道组或已有关键帧的通道。"
            case .duplicate: return "同组请选 1–16 条不同的轨道。"
            case .stale: return "工程、轨道或选帧已有变化，请重新打开或重新选择。"
            case .drivenHold: return "留格范围内有动作覆盖或实时约束。请换轨、错开时间，或暂停对应的动作引用。"
            case .locked: return "换画轨和外部引用仅供对照。请先取消这些轨道的选帧。"
            case .selection: return "请在图中选择 1–20000 个有效关键帧。"
            case .range: return "时间范围、比例或偏移无效，或移动后超出片长。"
            case .order: return "本次移动会覆盖或越过其他关键帧，所有通道均未改动。"
            case .value: return "新值超出通道允许范围，所有通道均未改动。"
            case .handle: return "贝塞尔控制点 X 应为 0–1，Y 应为 −1–2。"
            case .motion: return "噪声需要有效幅度、频率和整数种子；不要超出通道范围。"
            case .rebound: return "弹跳须为 1–12 次、高度比 0.1–1；弹性幅度 0.01–1，不能越出通道范围。请选择未静音且没有修饰、留格或其他逐键运动的连续曲段。"
            case .stagger: return "阶梯错动须为 2–128 级，需选用未静音、无轨道修饰的连续曲段，不能覆盖留格或其他逐键运动。"
            case .sourceRange: return "回指区间须在本轨首键和出发键之间，且早于工程末尾。"
            case .terminal: return "末键之后没有曲段，请选择出发键。"
            case .unchanged: return "参数与当前曲线相同，没有修改。"
            }
        }
    }
    enum Edit {
        /// Seconds, not pixels or rounded frames. Time scaling is around anchor.
        case transform(anchor: Double, shift: Double, stretch: Double, gain: Double, offset: Double)
        case handles(Vec2, Vec2)
        case easing(Easing)
        case neighborSmooth
        /// 2...128 equal-time holds; 1 removes only this overlay.
        case stagger(steps:Int)
        /// Nil restores the untouched underlying ease on rebound keys only.
        case rebound(SegmentMotion?)
        case rangeCycle(from:Double,to:Double)
        case customNoise(amplitude:Double,frequency:Double,seed:Int)
        case setValue(Double)
        /// Move selected authored scalar keys onto the closest project frame.
        case snapFrames
    }
    struct Report {
        var keys = 0
        var tracks = 0
        var terminal = 0
        var summary: String {
            "已改 \(tracks) 条轨道的 \(keys) 个键" + (terminal == 0 ? "" : "，\(terminal) 个末键无后续曲段")
        }
    }
    struct Lane: Hashable, Identifiable {
        let row: TimelineChannel
        var color: Int
        var id: String { row.id }
        var ink: String { palette.indices.contains(color) ? palette[color] : palette[0] }
    }
    struct Restored {
        var lanes: [Lane] = []
        var selected = Set<TimelineKey>()
        var lostTracks = 0, lostKeys = 0
    }

    static func available(_ p: Project) -> [TimelineChannel] {
        TimelineEditing.channels(in: p)
    }

    static func external(_ row: TimelineChannel, in p: Project) -> String {
        switch row {
        case .bone(let id, let axis): return "bone:\(p.bone(id)?.name ?? "?"):\(axis.rawValue)"
        case .layer(let id, let axis): return "layer:\(p.layer(id)?.name ?? "?"):\(axis.rawValue)"
        case .switchLayer(let id): return "layer:\(p.layer(id)?.name ?? "?"):switch"
        case .camera(let axis): return "camera:\(axis.rawValue)"
        }
    }

    static func title(_ row: TimelineChannel, in p: Project) -> String {
        switch row {
        case .bone(let id, let axis): return (p.bone(id)?.name ?? "骨骼") + " · " + axis.title
        case .layer(let id, let axis): return (p.layer(id)?.name ?? "图层") + " · " + axis.title
        case .switchLayer(let id): return (p.layer(id)?.name ?? "换画") + " · 换画"
        case .camera(let axis): return "相机 · " + axis.title
        }
    }

    /// Match object names before checking their keys. Two duplicate names are
    /// ambiguous even if just one of them currently has motion.
    static func resolve(_ text: String, in p: Project) throws -> TimelineChannel {
        guard text.utf8.count <= 512, let split = text.lastIndex(of: ":") else { throw Problem.missing }
        let source = text[..<split]
        let axis = String(text[text.index(after: split)...])
        let row: TimelineChannel
        if source == "camera", let property = CameraProperty(rawValue: axis) {
            row = .camera(property)
        } else if source.hasPrefix("layer:") {
            let name = source.dropFirst(6)
            let matches = p.layers.filter { $0.name == name }
            guard !name.isEmpty, matches.count == 1 else { throw Problem.missing }
            if axis == "switch", matches[0].kind == .switchLayer {
                row = .switchLayer(matches[0].id)
            } else if let property = LayerProperty(rawValue: axis) {
                row = .layer(matches[0].id, property)
            } else { throw Problem.missing }
        } else if source.hasPrefix("bone:"), let property = BoneProperty(rawValue: axis) {
            let name = source.dropFirst(5)
            let matches = p.bones.filter { $0.name == name }
            guard !name.isEmpty, matches.count == 1 else { throw Problem.missing }
            row = .bone(matches[0].id, property)
        } else { throw Problem.missing }
        guard row.track(in: p)?.isEmpty == false else { throw Problem.missing }
        return row
    }

    static func restore(_ deck: CurveDeck, in p: Project) -> Restored {
        let lookup = Dictionary(available(p).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var result = Restored()
        for item in deck.rows {
            guard let row = lookup[item.id], let track = row.track(in: p) else {
                result.lostTracks += 1
                result.lostKeys += item.keys.count
                continue
            }
            result.lanes.append(Lane(row: row, color: item.color))
            if !item.keys.isEmpty {
                let live = Set(track.keys.map(\.id))
                for id in item.keys {
                    if live.contains(id) { result.selected.insert(TimelineKey(row: row, keyID: id)) }
                    else { result.lostKeys += 1 }
                }
            }
        }
        return result
    }

    static func checkLanes(_ lanes: [Lane]) throws {
        guard (1...CurveDeck.trackLimit).contains(lanes.count),
              Set(lanes.map(\.id)).count == lanes.count else { throw Problem.duplicate }
    }

    @discardableResult
    static func save(_ name: String, lanes: [Lane], selected: Set<TimelineKey>,
                     scale: CurveDeck.Scale, in p: inout Project) throws -> CurveDeck {
        guard CurveDeck.validName(name) else { throw Problem.name }
        try checkLanes(lanes)
        guard selected.count <= CurveDeck.keyLimit else { throw Problem.selection }
        let groups = Dictionary(grouping: selected, by: \.row)
        var deck = CurveDeck(name: name, rows: [], scale: scale)
        var matched = 0
        for lane in lanes {
            guard let track = lane.row.track(in: p), !track.isEmpty else { throw Problem.stale }
            let wanted = Set((groups[lane.row] ?? []).map(\.keyID))
            let ids = wanted.isEmpty ? [] : track.keys.compactMap { wanted.contains($0.id) ? $0.id : nil }
            guard Set(ids) == wanted, ids.count == wanted.count else { throw Problem.stale }
            matched += ids.count
            deck.rows.append(.init(id: lane.id, color: lane.color, keys: ids))
        }
        guard matched == selected.count else { throw Problem.stale }
        var all = p.curveGroups ?? []
        if let i = all.firstIndex(where: { $0.name == name }) { all[i] = deck }
        else { all.append(deck) }
        try CurveDeck.validate(all)
        p.curveGroups = all
        return deck
    }

    @discardableResult
    static func group(_ name: String, channels: [String], in p: inout Project) throws -> String {
        guard (1...CurveDeck.trackLimit).contains(channels.count) else { throw Problem.duplicate }
        let old = p.curveGroups?.first { $0.name == name }
        let lanes = try channels.enumerated().map { i, token -> Lane in
            let row = try resolve(token, in: p)
            return Lane(row: row, color: old?.rows.first(where: { $0.id == row.id })?.color ?? i)
        }
        let retained = Set(lanes.map(\.row))
        let selected: Set<TimelineKey> = old.map { restore($0, in: p).selected.filter { retained.contains($0.row) } } ?? []
        var draft = p
        let updated = try save(name, lanes: lanes, selected: selected, scale: old?.scale ?? .normalized, in: &draft)
        guard old != updated else { throw Problem.unchanged }
        p = draft
        return (old == nil ? "建立" : "更新") + "曲线组「\(name)」· \(lanes.count) 轨"
    }

    @discardableResult
    static func remove(_ name: String, in p: inout Project) throws -> String {
        guard var all = p.curveGroups, let i = all.firstIndex(where: { $0.name == name }) else { throw Problem.missing }
        all.remove(at: i)
        p.curveGroups = all.isEmpty ? nil : all
        return "已移除曲线组「\(name)」，保留原动画"
    }

    static func editable(_ row: TimelineChannel, in p: Project) -> Bool {
        guard let track = row.track(in: p), !track.isDiscrete else { return false }
        switch row {
        case .camera: return true
        case .switchLayer: return false
        case .bone(let id, _): return !p.linkedSceneList.contains { $0.bones.values.contains(id) }
        case .layer(let id, _): return !p.linkedSceneList.contains { $0.layers.values.contains(id) || $0.groupID == id }
        }
    }

    static func interval(_ from: Double, _ to: Double, in p: Project) throws -> ClosedRange<Double> {
        guard (0...86_400).contains(p.duration), p.duration > 0, from >= 0,
              from <= to, to <= p.duration else { throw Problem.range }
        return from...to
    }

    static func selection(_ rows: [TimelineChannel], from: Double, to: Double, in p: Project) throws -> Set<TimelineKey> {
        let window = try interval(from, to, in: p)
        var selected = Set<TimelineKey>()
        for row in rows {
            guard let track = row.track(in: p) else { throw Problem.stale }
            for k in track.keys where window.contains(k.time) {
                guard selected.insert(TimelineKey(row: row, keyID: k.id)).inserted else { throw Problem.stale }
                guard selected.count <= CurveDeck.keyLimit else { throw Problem.selection }
            }
        }
        return selected
    }

    static func snappedTime(_ time: Double, in p: Project) throws -> Double {
        guard time.isFinite, time >= 0, (1...240).contains(p.fps),
              p.frameRate.isFinite,p.frameRate > 0 else { throw Problem.range }
        let frame = (time*p.frameRate).rounded(.toNearestOrAwayFromZero)
        guard let index = Int(exactly:frame),index >= 0 else { throw Problem.range }
        let stamp = p.frameClock.seconds(index)
        guard (0...p.duration).contains(stamp) else { throw Problem.range }
        return stamp
    }

    private static func validate(_ edit: Edit, in p: Project) throws {
        switch edit {
        case .transform(let anchor, let shift, let stretch, let gain, let offset):
            guard (0...p.duration).contains(anchor), (-86_400...86_400).contains(shift),
                  (0.01...100).contains(stretch), (-100...100).contains(gain),
                  (-1_000_000...1_000_000).contains(offset) else { throw Problem.range }
        case .handles(let a, let b):
            guard [a,b].allSatisfy({ (0...1).contains($0.x) && (-1...2).contains($0.y) }) else { throw Problem.handle }
        case .setValue(let value):
            guard value.isFinite else { throw Problem.value }
        case .easing,.neighborSmooth,.snapFrames: break
        case .stagger(let steps):
            guard steps == 1 || SegmentMotion.staggerSteps.contains(steps) else { throw Problem.stagger }
        case .rebound(let motion):
            if let motion, !motion.isRebound || !motion.valid { throw Problem.rebound }
        case .rangeCycle(let a,let b):
            guard a >= 0, b <= p.duration, b-a >= 0.000001 else { throw Problem.sourceRange }
        case .customNoise(let a,let f,let seed):
            guard SegmentMotion.noise(amplitude:a,frequency:f,seed:seed).valid else { throw Problem.motion }
        }
    }

    /// Two-phase transaction: preflight every scalar track then publish the
    /// validated document together. No fuzzy near-key replacement or sorting.
    @discardableResult
    static func edit(_ edit: Edit, selection: Set<TimelineKey>, in p: inout Project) throws -> Report {
        guard !selection.isEmpty, selection.count <= CurveDeck.keyLimit else { throw Problem.selection }
        _ = try interval(0, p.duration, in: p)
        let rows = Set(selection.map(\.row))
        return try edits(Dictionary(uniqueKeysWithValues: rows.map { ($0,edit) }), selection: selection, in: &p)
    }

    static func edits(_ edits: [TimelineChannel: Edit], selection: Set<TimelineKey>, in p: inout Project) throws -> Report {
        guard !selection.isEmpty, selection.count <= CurveDeck.keyLimit else { throw Problem.selection }
        _ = try interval(0, p.duration, in: p)
        let groups = Dictionary(grouping: selection, by: \.row)
        guard groups.count <= CurveDeck.trackLimit else { throw Problem.duplicate }
        var report = Report(), updates = [TimelineChannel: Track]()
        for (row, refs) in groups {
            guard let edit = edits[row] else { throw Problem.stale }
            try validate(edit, in: p)
            guard var track = row.track(in: p) else { throw Problem.stale }
            guard editable(row, in: p) else { throw Problem.locked }
            if case .stagger(let steps) = edit {
                guard TimelineEditing.canEdit(row,in:p) else { throw Problem.locked }
                if steps != 1 && (track.modifier != nil || track.isMuted) { throw Problem.stagger }
            }
            if case .rebound(let effect) = edit {
                guard TimelineEditing.canEdit(row,in:p) else { throw Problem.locked }
                if effect != nil && (track.modifier != nil || track.isMuted) { throw Problem.rebound }
            }
            if case .snapFrames = edit {
                guard TimelineEditing.canEdit(row,in:p), track.modifier == nil,
                      !track.keys.contains(where:{ $0.motion != nil }),
                      (1...240).contains(p.fps), p.frameRate.isFinite, p.frameRate > 0
                else { throw Problem.locked }
            }
            var remaining = Set(refs.map(\.keyID))
            let startCount = report.keys
            for i in track.keys.indices where remaining.contains(track.keys[i].id) {
                let original = track.keys[i]
                var k = original
                remaining.remove(k.id)
                switch edit {
                case .transform(let anchor, let shift, let stretch, let gain, let offset):
                    var time = stretch == 1 ? k.time + shift : anchor + (k.time - anchor) * stretch + shift
                    if time != k.time {
                        let frame = time * p.frameRate
                        // Canonicalize only a round-off sized difference; never
                        // quantize intentional fractional frames on group edits.
                        if abs(frame - frame.rounded()) < 1e-10, p.fps > 0,
                           let index = Int(exactly:frame.rounded()), index >= 0 {
                            time = p.frameClock.seconds(index)
                        }
                        if abs(time - p.duration) < 1e-12 { time = p.duration }
                    }
                    guard (0...p.duration).contains(time) else { throw Problem.range }
                    k.time = time
                    k.value = original.value * gain + offset
                case .snapFrames:
                    // Use the rational project clock for the actual timestamp.
                    // Round half a frame toward the later frame. Never clamp,
                    // merge or reorder a key that would cross a neighbor.
                    k.time = try snappedTime(k.time,in:p)
                case .setValue(let v): k.value = v
                case .stagger(let steps):
                    // Do not reset the underlying ease or its control points.
                    // A clear can also recover an orphan after next-key deletion.
                    if steps == 1 {
                        if k.motion?.mode == .stagger { k.motion = nil }
                    } else {
                        guard i+1 < track.keys.count else { throw Problem.terminal }
                        guard k.easing != .segmentStep, k.motion == nil || k.motion?.mode == .stagger
                        else { throw Problem.stagger }
                        k.motion = .stagger(steps:steps)
                    }
                case .rebound(let effect):
                    if let effect {
                        guard i+1 < track.keys.count else { throw Problem.terminal }
                        guard k.easing != .segmentStep, k.motion == nil || k.motion?.isRebound == true,
                              track.keys[i+1].motion?.mode != .rangeCycle else { throw Problem.rebound }
                        k.motion = effect
                    } else if k.motion?.isRebound == true {
                        k.motion = nil
                    }
                case .neighborSmooth:
                    guard i+1 < track.keys.count else { throw Problem.terminal }
                    k.easing = .linear; k.cp1 = nil; k.cp2 = nil; k.curveWindow = nil
                    k.motion = .smooth
                case .customNoise(let a,let f,let seed):
                    guard k.time < p.duration else { throw Problem.terminal }
                    k.easing = .linear; k.cp1 = nil; k.cp2 = nil; k.curveWindow = nil
                    k.motion = .noise(amplitude:a,frequency:f,seed:seed)
                case .rangeCycle(let from,let to):
                    guard i > 0, k.time < p.duration, from >= track.keys[0].time,
                          to <= k.time else { throw Problem.sourceRange }
                    k.easing = .linear; k.cp1 = nil; k.cp2 = nil; k.curveWindow = nil
                    k.motion = .cycle(back:k.time-from,gap:k.time-to)
                case .handles(let a, let b):
                    guard i + 1 < track.keys.count else { report.terminal += 1; continue }
                    k.easing = .bezier; k.cp1 = a; k.cp2 = b; k.curveWindow = nil; k.motion = nil
                case .easing(let easing):
                    guard i + 1 < track.keys.count || k.motion != nil else { report.terminal += 1; continue }
                    k.easing = easing; k.curveWindow = nil; k.motion = nil
                    if easing == .bezier {
                        k.cp1 = k.cp1 ?? CubicBezier.smooth.cp1
                        k.cp2 = k.cp2 ?? CubicBezier.smooth.cp2
                    } else {
                        k.cp1 = nil; k.cp2 = nil
                    }
                }
                guard row.valueRange.contains(k.value) else { throw Problem.value }
                if k != original { report.keys += 1; track.keys[i] = k }
            }
            guard remaining.isEmpty, Set(track.keys.map(\.id)).count == track.keys.count else { throw Problem.stale }
            for (left, right) in zip(track.keys, track.keys.dropFirst()) {
                guard right.time - left.time > TimelineEditing.epsilon else { throw Problem.order }
            }
            for i in track.keys.indices {
                let key = track.keys[i]
                guard let motion = key.motion else { continue }
                guard motion.valid else { throw Problem.motion }
                if motion.mode == .rangeCycle {
                    guard i > 0, key.time - motion.a + 1e-9 >= track.keys[0].time else { throw Problem.sourceRange }
                }
                // The normalized elastic path stays inside the two authored
                // values except for the first peak and smaller peaks on that
                // same side. Check that exact bound, even on later key edits.
                if motion.mode == .customElastic, i+1 < track.keys.count {
                    let next = track.keys[i+1].value
                    let shift = (next-key.value)*motion.a
                    let peak = motion.b == 1 ? key.value-shift : next+shift
                    guard row.valueRange.contains(next), row.valueRange.contains(peak) else { throw Problem.rebound }
                }
                if motion.mode == .customNoise {
                    let other = i+1 < track.keys.count ? track.keys[i+1].value : key.value
                    guard row.valueRange.contains(min(key.value,other) - motion.a),
                          row.valueRange.contains(max(key.value,other) + motion.a) else { throw Problem.motion }
                }
            }
            if report.keys > startCount { updates[row] = track; report.tracks += 1 }
        }
        guard report.keys > 0 else { throw report.terminal == selection.count ? Problem.terminal : Problem.unchanged }
        var draft = p
        for (row, track) in updates { row.edit(in: &draft) { $0 = track } }
        try ProjectFile.validate(draft)
        p = draft
        return report
    }

    /// Relax selected interior authored scalar keys toward their time-weighted
    /// neighbor chord. Compute all targets from the original track, not from
    /// previously relaxed keys. Endpoints and key identities are preserved.
    static func smoothValues(selection: Set<TimelineKey>, strength: Double, in p: inout Project) throws -> Report {
        guard strength.isFinite, strength > 0, strength <= 1 else { throw Problem.range }
        guard !selection.isEmpty, selection.count <= CurveDeck.keyLimit else { throw Problem.selection }
        _ = try interval(0,p.duration,in:p)
        let groups = Dictionary(grouping:selection,by: \.row)
        guard groups.count <= CurveDeck.trackLimit else { throw Problem.duplicate }
        var updates = [TimelineChannel:Track](), report = Report()
        for (row,refs) in groups {
            guard editable(row,in:p), TimelineEditing.canEdit(row,in:p) else { throw Problem.locked }
            guard var track = row.track(in:p) else { throw Problem.stale }
            guard track.modifier == nil, !track.keys.contains(where:{ $0.motion != nil }) else { throw Problem.locked }
            let original = track.keys
            var remaining = Set(refs.map(\.keyID))
            let before = report.keys
            for i in original.indices where remaining.contains(original[i].id) {
                remaining.remove(original[i].id)
                guard i > 0, i+1 < original.count else { report.terminal += 1; continue }
                let left = original[i-1], key = original[i], right = original[i+1]
                guard key.time-left.time > TimelineEditing.epsilon,
                      right.time-key.time > TimelineEditing.epsilon else { throw Problem.order }
                let fraction = (key.time-left.time)/(right.time-left.time)
                let chord = left.value*(1-fraction)+right.value*fraction
                let value = key.value*(1-strength)+chord*strength
                guard value.isFinite, row.valueRange.contains(value) else { throw Problem.value }
                if value != key.value { track.keys[i].value = value; report.keys += 1 }
            }
            guard remaining.isEmpty else { throw Problem.stale }
            if report.keys > before { updates[row] = track; report.tracks += 1 }
        }
        guard report.keys > 0 else { throw Problem.unchanged }
        var draft = p
        for (row,track) in updates { row.edit(in:&draft) { $0 = track } }
        try ProjectFile.validate(draft)
        p = draft
        return report
    }

    /// Exact plateau simplification. Only remove selected, unlabelled interior
    /// keys whose incoming and outgoing segments are ordinary linear and
    /// whose immediate neighbours carry the identical value. This retains
    /// the complete continuous authored curve, including subframe samples.
    /// Never simplify a procedural track, a held cut or a non-linear span.
    @discardableResult
    static func removeRedundantKeys(selection:Set<TimelineKey>,in p:inout Project) throws -> Report {
        guard !selection.isEmpty,selection.count <= CurveDeck.keyLimit else { throw Problem.selection }
        _ = try interval(0,p.duration,in:p)
        let groups = Dictionary(grouping:selection,by:\.row)
        guard groups.count <= CurveDeck.trackLimit else { throw Problem.duplicate }
        var updates = [TimelineChannel:Track](), removed = [String:Set<UUID>](), report = Report()
        for (row,refs) in groups {
            guard editable(row,in:p),TimelineEditing.canEdit(row,in:p),
                  let track = row.track(in:p),track.modifier == nil,
                  !track.keys.contains(where:{ $0.motion != nil }) else { throw Problem.locked }
            let keys = track.keys, wanted = Set(refs.map(\.keyID))
            guard wanted.isSubset(of:Set(keys.map(\.id))),
                  Set(keys.map(\.id)).count == keys.count else { throw Problem.stale }
            guard zip(keys,keys.dropFirst()).allSatisfy({ $0.1.time-$0.0.time > TimelineEditing.epsilon }) else {
                throw Problem.order
            }
            var deletions = Set<UUID>()
            if keys.count >= 3 {
                for i in 1..<(keys.count-1) {
                    let left = keys[i-1],key = keys[i],right = keys[i+1]
                    guard wanted.contains(key.id),key.editorialLabel == nil,
                          left.easing == .linear,key.easing == .linear,
                          left.curveWindow == nil,key.curveWindow == nil,
                          left.cp1 == nil,left.cp2 == nil,key.cp1 == nil,key.cp2 == nil,
                          key.value.isFinite,left.value == key.value,key.value == right.value else { continue }
                    deletions.insert(key.id)
                }
            }
            if !deletions.isEmpty {
                var next = track
                next.keys.removeAll { deletions.contains($0.id) }
                updates[row] = next; removed[row.id] = deletions
                report.keys += deletions.count; report.tracks += 1
            }
        }
        guard report.keys > 0 else { throw Problem.unchanged }
        var draft = p
        for (row,track) in updates { row.edit(in:&draft) { $0 = track } }
        // Remove only deleted addresses from all saved curve-group selections.
        // Do not discard unrelated stale references or reorder surviving keys.
        if var decks = draft.curveGroups {
            for i in decks.indices {
                for j in decks[i].rows.indices {
                    if let ids = removed[decks[i].rows[j].id] {
                        decks[i].rows[j].keys.removeAll { ids.contains($0) }
                    }
                }
            }
            draft.curveGroups = decks
        }
        try ProjectFile.validate(draft)
        p = draft
        return report
    }

    static func removeRedundantGroup(_ name:String,from:Double,to:Double,in p:inout Project) throws -> String {
        guard let deck = p.curveGroups?.first(where:{ $0.name == name }) else { throw Problem.missing }
        let restored = restore(deck,in:p)
        guard restored.lostTracks == 0 else { throw Problem.stale }
        let keys = try selection(restored.lanes.map(\.row),from:from,to:to,in:p)
        let report = try removeRedundantKeys(selection:keys,in:&p)
        return "「\(name)」· 已清理 \(report.tracks) 轨 \(report.keys) 个冗余静止键；连续标量曲线不变"
    }

    static func smoothGroup(_ name:String, from:Double, to:Double, strength:Double, in p:inout Project) throws -> String {
        guard let deck = p.curveGroups?.first(where:{ $0.name == name }) else { throw Problem.missing }
        let restored = restore(deck,in:p)
        guard restored.lostTracks == 0 else { throw Problem.stale }
        let keys = try selection(restored.lanes.map(\.row),from:from,to:to,in:p)
        var draft = p
        let report = try smoothValues(selection:keys,strength:strength,in:&draft)
        try save(name,lanes:restored.lanes,selected:keys,scale:deck.scale,in:&draft)
        p = draft
        return "「\(name)」· 已平滑 \(report.tracks) 轨 \(report.keys) 键；保留 \(report.terminal) 个首尾键"
    }

    static func apply(_ edit: Edit, _ name: String, from: Double, to: Double, in p: inout Project) throws -> String {
        guard let deck = p.curveGroups?.first(where: { $0.name == name }) else { throw Problem.missing }
        let restored = restore(deck, in: p)
        guard restored.lostTracks == 0 else { throw Problem.stale }
        let keys = try selection(restored.lanes.map(\.row), from: from, to: to, in: p)
        var result = p
        let report = try Self.edit(edit, selection: keys, in: &result)
        try save(name, lanes: restored.lanes, selected: keys, scale: deck.scale, in: &result)
        p = result
        return "「\(name)」" + report.summary
    }

    @discardableResult
    static func transform(_ name: String, from: Double, to: Double, shift: Double, stretch: Double,
                          gain: Double, offset: Double, in p: inout Project) throws -> String {
        try apply(.transform(anchor: from, shift: shift, stretch: stretch, gain: gain, offset: offset),
                  name, from: from, to: to, in: &p)
    }

    @discardableResult
    static func handles(_ name: String, from: Double, to: Double, cp1: Vec2, cp2: Vec2,
                        in p: inout Project) throws -> String {
        try apply(.handles(cp1,cp2), name, from: from, to: to, in: &p)
    }

    @discardableResult
    static func view(_ name: String, from: Double, to: Double, scale: CurveDeck.Scale,
                     colors: [Int], in p: inout Project) throws -> String {
        guard let deck = p.curveGroups?.first(where: { $0.name == name }) else { throw Problem.missing }
        let live = restore(deck, in: p)
        guard live.lostTracks == 0 else { throw Problem.stale }
        var lanes = live.lanes
        if !colors.isEmpty {
            guard colors.count == lanes.count, colors.allSatisfy(palette.indices.contains) else { throw CurveDeck.Invalid.data }
            for i in lanes.indices { lanes[i].color = colors[i] }
        }
        let keys = try selection(lanes.map(\.row), from: from, to: to, in: p)
        var draft = p
        let updated = try save(name, lanes: lanes, selected: keys, scale: scale, in: &draft)
        guard updated != deck else { throw Problem.unchanged }
        p = draft
        return "曲线组「\(name)」· \(scale.title) · \(keys.count) 个选帧"
    }

    /// Same authoring range as FrameClock.timecode. Limit the number of new
    /// keys rather than rejecting a long take or an uncommon cadence.
    static let holdFrameLimit = Int(Int32.max)

    /// Action playback replaces only nonempty, unmuted source tracks for
    /// the given destination. The in-point belongs to this operation, the
    /// out-point does not. The camera has no action-clip channel.
    private static func actionOwns(_ row: TimelineChannel, from a: Double, to b: Double,
                                   in p: Project) -> Bool {
        if case .camera = row { return false }
        func owns(_ clips: [ActionClip], _ items: [ActionInstance]) -> Bool {
            for item in items where !item.muted && item.weight > 0 && item.start < b && item.end.nextUp >= a {
                if item.timing?.openEnd == true && a >= item.end - 1e-10 { continue }
                guard let clip = clips.first(where: { $0.id == item.clipID }) else { return true }
                let source: Track?
                switch row {
                case .layer(let id, let axis): source = clip.layers[id]?[axis]
                case .bone(let id, let axis): source = clip.bones[id]?[axis]
                default: return true
                }
                if let source, !source.isEmpty && !source.isMuted { return true }
            }
            return false
        }
        if owns(p.actionList,p.actionInstanceList) { return true }
        return p.linkedSceneList.contains { link in
            guard let playback = link.actionPlayback else { return false }
            return owns(playback.clips,playback.instances)
        }
    }

    /// Explicitly resample an isolated mainline range and hold the values
    /// on the original project frame clock. The out-key is preserved
    /// byte-for-byte, including its own easing. Whole-track modifiers,
    /// managed time blocks and live constraints are not silently baked in.
    @discardableResult
    static func holdFrames(_ rows: [TimelineChannel], from first: Int, to last: Int,
                           step: Int, phase: Int, in p: inout Project) throws -> Set<TimelineKey> {
        let clock = p.frameClock
        guard first >= 0, last <= holdFrameLimit, last > first,
              (1...holdFrameLimit).contains(step), (0..<step).contains(phase),
              (1...CurveDeck.trackLimit).contains(rows.count), Set(rows).count == rows.count,
              clock.seconds(last) <= p.duration+TimelineEditing.epsilon else { throw Problem.range }
        let a = clock.seconds(first), b = clock.seconds(last)
        let offset = phase == 0 ? step : phase
        let span = last - first
        // A cadence longer than the take is one continuous exposure.
        // Compute the count *before* allocating, including a partial tail.
        let count = offset < span ? 2 + (span-1-offset)/step : 1
        guard count <= CurveDeck.keyLimit / rows.count else { throw Problem.selection }
        let stamps = [first] + (1..<count).map { first + offset + ($0-1)*step }
        var draft = p, edit = Set<TimelineKey>()
        for row in rows {
            guard editable(row,in:p), TimelineEditing.canEdit(row,in:p),
                  let original = row.track(in:p), !original.isMuted,
                  original.modifier == nil, !original.keys.contains(where:{ $0.motion != nil }),
                  original.keys.count >= 2 else { throw Problem.locked }
            guard !actionOwns(row,from:a,to:b,in:p) else { throw Problem.drivenHold }
            switch row {
            case .layer(let id,_):
                guard let l = p.layer(id), l.kind == .vector || l.kind == .image || l.kind == .text,
                      l.stageLane == nil, l.timelineBlock == nil, l.pathFollow == nil,
                      l.boundBoneIDs.isEmpty, l.smartChannels?.isEmpty != false,
                      !p.smartBoneList.contains(where:{ $0.enabled && $0.targets.contains { $0.targetID == id } })
                else { throw Problem.drivenHold }
            case .bone(let id,_):
                // Independent FK inputs can be stepped without converting
                // IK, parent switches, dynamics, limits or dial outputs.
                guard let bone = p.bone(id), !bone.isIKTarget,
                      bone.parentCuts?.isEmpty != false, bone.constraints == nil,
                      bone.dynamics == nil, bone.fkFollow == nil, bone.smartChannels?.isEmpty != false,
                      !p.smartBoneList.contains(where:{ $0.enabled && $0.targets.contains { $0.targetID == id } }),
                      !p.bones.contains(where: { tip in
                          guard tip.ikTargetID != nil else { return false }
                          return tip.ikTargetID == id || tip.id == id ||
                              p.ikJoints(for:tip,length:tip.ikChain?.count ?? 2).contains { $0.id == id }
                      }) else { throw Problem.drivenHold }
            case .camera:
                guard p.camera.subjectCues?.isEmpty != false, p.camera.smartChannels?.isEmpty != false else { throw Problem.drivenHold }
            case .switchLayer: throw Problem.locked
            }
            guard let left = original.keys.firstIndex(where: { $0.time == a }),
                  let right = original.keys.firstIndex(where: { $0.time == b }), left < right,
                  zip(original.keys,original.keys.dropFirst()).allSatisfy({ $1.time-$0.time > TimelineEditing.epsilon })
            else { throw Problem.range }

            var target = original
            let byTime = Dictionary(uniqueKeysWithValues: original.keys[left..<right].map { ($0.time,$0) })
            let inserted = try stamps.map { frame -> Keyframe in
                let t = clock.seconds(frame), value = original.value(at:t)
                guard row.valueRange.contains(value) else { throw Problem.value }
                var key = byTime[t] ?? Keyframe(time:t,value:value)
                key.value = value; key.easing = .segmentStep; key.cp1 = nil; key.cp2 = nil; key.curveWindow = nil
                edit.insert(.init(row:row,keyID:key.id))
                return key
            }
            target.keys.replaceSubrange(left..<right,with:inserted)
            guard zip(target.keys,target.keys.dropFirst()).allSatisfy({ $1.time-$0.time > TimelineEditing.epsilon })
            else { throw Problem.order }
            row.edit(in:&draft) { $0 = target }
        }
        guard draft != p else { throw Problem.unchanged }
        try ProjectFile.validate(draft)
        p = draft
        return edit
    }

    static func holdFrames(_ group: String, from: Int, to: Int, step: Int, phase: Int, in p: inout Project) throws -> String {
        guard let saved = p.curveGroups?.first(where:{ $0.name == group }) else { throw Problem.missing }
        let loaded = restore(saved,in:p)
        guard loaded.lostTracks == 0 else { throw Problem.stale }
        var draft = p
        let added = try holdFrames(loaded.lanes.map(\.row),from:from,to:to,step:step,phase:phase,in:&draft)
        _ = try save(group,lanes:loaded.lanes,selected:added,scale:saved.scale,in:&draft)
        p = draft
        return "第 \(from)–\(to) 帧 · 每 \(step) 帧 · 相位 \(phase) · \(added.count) 个可编辑的留格键；出点及区间外保持。"
    }

    /// A read-only comparison. Do not infer scalar values by decomposing
    /// world matrices (negative scale, parenting and shear are ambiguous).
    struct Evaluation {
        let authored:Double
        let evaluated:Double
        let scope:String
    }

    struct Evaluator {
        let source:Project
        let time:Double
        let mixed:Project?
        let pose:Pose?

        static func needsPose(_ row:TimelineChannel) -> Bool {
            switch row {
            case .bone,.layer,.camera(.x),.camera(.y),.camera(.zoom),.switchLayer: return true
            default: return false
            }
        }

        init(_ p:Project,time:Double,rows:[TimelineChannel]) {
            source = p; self.time = time
            var bones = Set<UUID>(),layers = Set<UUID>()
            for row in rows {
                switch row {
                case .bone(let id,_): bones.insert(id)
                case .layer(let id,_): layers.insert(id)
                default: break
                }
            }
            mixed = rows.contains(where:{ !Self.needsPose($0) }) ? p.evaluatingActions(at:time) : nil
            pose = rows.contains(where:Self.needsPose)
                ? Pose.curveEvaluation(project:p,time:time,bones:bones,layers:layers) : nil
        }

        func sample(_ row:TimelineChannel) -> Evaluation? {
            guard time.isFinite,(0...source.duration).contains(time),
                  var track = row.track(in:source) else { return nil }
            track.muted = nil; track.modifier = nil
            let authored = track.value(at:time)
            let value:Double
            let scope:String
            switch row {
            case .bone(let id,let property):
                guard let pose,!pose.inactiveBoneIDs.contains(id),
                      let scalar = pose.curveBoneValues[id]?[property] else { return nil }
                value = scalar
                scope = property == .rotation ? "resolved_bone_rotation" : "resolved_bone_input_before_parent_matrix"
            case .layer(let id,let property):
                guard let pose,!pose.inactiveRigLayers.contains(id),
                      let scalar = pose.curveLayerValues[id]?[property] else { return nil }
                value = scalar; scope = "resolved_layer_local_before_binding_parent_path_and_visibility"
            case .camera(.x):
                guard let pose else { return nil }
                value = pose.camera.center.x; scope = "resolved_camera_center"
            case .camera(.y):
                guard let pose else { return nil }
                value = pose.camera.center.y; scope = "resolved_camera_center"
            case .camera(.zoom):
                guard let pose else { return nil }
                value = pose.camera.zoom; scope = "resolved_camera_zoom"
            case .switchLayer(let id):
                guard let layer = source.layer(id),let chosen = pose?.activeChild[id],
                      let index = layer.childIDs.firstIndex(of:chosen) else { return nil }
                value = Double(index); scope = "resolved_switch_index"
            default:
                guard let mixed,let input = row.track(in:mixed) else { return nil }
                value = input.value(at:time); scope = "action_mixed_local_track_before_pose_constraints"
            }
            guard authored.isFinite,value.isFinite,abs(authored) <= 1e12,abs(value) <= 1e12 else { return nil }
            return Evaluation(authored:authored,evaluated:value,scope:scope)
        }
    }

    // Bounded, read-only world-space motion measurements. Use the native
    // unprojected pose, not scalar tracks or a decomposed affine matrix.
    enum MotionTarget {
        case layerPivot(UUID), boneHead(UUID), boneTail(UUID)
        case layerAnchor(UUID,offset:Vec2)
        case vectorPoint(UUID,shape:Int,point:Int)
        var scope:String {
            switch self {
            case .layerPivot: return "stage_affine_pivot_before_skinning"
            case .layerAnchor: return "stage_affine_local_anchor_before_skinning"
            case .boneHead,.boneTail: return "stage_bone_endpoint"
            case .vectorPoint: return "stage_deformed_vector_control_point"
            }
        }

        init?(row:TimelineChannel) {
            switch row {
            case .layer(let id,_),.switchLayer(let id): self = .layerPivot(id)
            case .bone(let id,_): self = .boneTail(id)
            default: return nil
            }
        }
    }

    struct MotionSample {
        let frame:Int
        let position:Vec2?
    }
    struct MotionReport {
        let samples:[MotionSample]
        let scope:String
        let distance:Double
        let peakSpeed:Double?
        let peakSpeedFrame:Int?
        let peakAcceleration:Double?
        let peakAccelerationFrame:Int?
        let intervals:Int
    }

    static func motionFrames(first:Int,last:Int,step:Int) throws -> [Int] {
        // Explicit frames include both boundaries; no silent decimation.
        guard first >= 0,last > first,last <= Int(Int32.max),step > 0,step <= Int(Int32.max),
              (last-first-1)/step+2 <= 12 else { throw Problem.range }
        var frames = [first]
        var next = first+step
        while next < last { frames.append(next); next += step }
        frames.append(last)
        return frames
    }

    private static func motionReader(_ target:MotionTarget,in p:Project) throws -> (Pose)->Vec2? {
        let position:(Pose)->Vec2?
        switch target {
        case .layerPivot(let id):
            guard let layer = p.layer(id) else { throw Problem.missing }
            position = { pose in
                guard !pose.inactiveRigLayers.contains(id),let matrix = pose.layerTransform[id] else { return nil }
                return matrix.apply(layer.pivot)
            }
        case .layerAnchor(let id,let offset):
            guard let layer = p.layer(id),offset.x.isFinite,offset.y.isFinite,
                  abs(offset.x) <= 1e6,abs(offset.y) <= 1e6 else { throw Problem.range }
            position = { pose in
                guard !pose.inactiveRigLayers.contains(id),let matrix = pose.layerTransform[id] else { return nil }
                return matrix.apply(layer.pivot+offset)
            }
        case .boneHead(let id),.boneTail(let id):
            guard let bone = p.bone(id) else { throw Problem.missing }
            position = { pose in
                guard !pose.inactiveBoneIDs.contains(id),pose.boneWorld[id] != nil else { return nil }
                if case .boneHead = target { return pose.boneHead(bone) }
                return pose.boneTail(bone)
            }
        case .vectorPoint(let id,let shape,let point):
            guard let layer = p.layer(id),layer.kind == .vector,layer.warpCage == nil,layer.jointPatch == nil,
                  let art = layer.art,art.shapes.indices.contains(shape),art.shapes[shape].commands.count <= 4096
            else { throw Problem.missing }
            let base = PointEditing.points(in:VectorArt(shapes:[art.shapes[shape]]))
            guard base.indices.contains(point) else { throw Problem.missing }
            position = { pose in
                guard !pose.inactiveRigLayers.contains(id),let evaluated = VectorPointPose(layer:layer,pose:pose),
                      evaluated.local.pointTopology == art.pointTopology,
                      evaluated.posed.pointTopology == art.pointTopology else { return nil }
                let stage = evaluated.canvas
                guard stage.pointTopology == art.pointTopology else { return nil }
                let points = PointEditing.points(in:VectorArt(shapes:[stage.shapes[shape]]))
                guard points.indices.contains(point),points[point].ref == base[point].ref else { return nil }
                return points[point].position
            }
        }
        return position
    }

    static func motion(_ target:MotionTarget,first:Int,last:Int,step:Int,in p:Project) throws -> MotionReport {
        let clock = p.frameClock
        let frames = try motionFrames(first:first,last:last,step:step)
        guard clock.rate.isFinite,clock.rate > 0,clock.seconds(last) <= p.duration else { throw Problem.range }
        let position = try motionReader(target,in:p)
        let samples = frames.map { frame -> MotionSample in
            let value = position(Pose.unprojected(project:p,time:clock.seconds(frame)))
            let valid = value.flatMap { pt in
                pt.x.isFinite && pt.y.isFinite && abs(pt.x) <= 1e8 && abs(pt.y) <= 1e8 ? pt : nil
            }
            return MotionSample(frame:frame,position:valid)
        }
        return summarizeMotion(samples,clock:clock,scope:target.scope)
    }

    /// A declared planted interval, not automatic foot or floor detection.
    /// Anchor at the first sampled endpoint; a missing first frame is an error.
    struct ContactReport {
        let first:Int
        let last:Int
        let anchor:Vec2
        let tolerance:Double
        let missingCount:Int
        let firstMissing:Int?
        let violationCount:Int
        let firstViolation:Int?
        let maxDrift:Double
        let maxDriftFrame:Int
        let maxHorizontal:Double
        let maxVertical:Double
        var status:String {
            if violationCount > 0 { return "outside_tolerance" }
            return missingCount > 0 ? "incomplete" : "within_tolerance"
        }
    }

    static func contact(_ target:MotionTarget,first:Int,last:Int,tolerance:Double,in p:Project) throws -> ContactReport {
        guard first >= 0,last > first,last <= Int(Int32.max),last-first <= 120,
              tolerance.isFinite,(0.001...10000).contains(tolerance),
              p.frameClock.rate.isFinite,p.frameClock.rate > 0,
              p.frameClock.seconds(last) <= p.duration else { throw Problem.range }
        // Only genuine evaluated bone endpoints qualify. No inferred contact
        // from the center of a layer or from a screen-space bounding box.
        let bone:Bone
        switch target {
        case .boneHead(let id),.boneTail(let id):
            guard let found = p.bone(id) else { throw Problem.missing }
            bone = found
        default: throw Problem.missing
        }
        let samples = (first...last).map { frame -> MotionSample in
            let pose = Pose.unprojected(project:p,time:p.frameClock.seconds(frame))
            guard !pose.inactiveBoneIDs.contains(bone.id),pose.boneWorld[bone.id] != nil else {
                return MotionSample(frame:frame,position:nil)
            }
            let pt:Vec2
            if case .boneHead = target { pt = pose.boneHead(bone) } else { pt = pose.boneTail(bone) }
            return MotionSample(frame:frame,position:pt.x.isFinite && pt.y.isFinite && abs(pt.x) <= 1e8 && abs(pt.y) <= 1e8 ? pt : nil)
        }
        return try summarizeContact(samples,tolerance:tolerance)
    }

    /// Repair only a dedicated, full-weight, single-handle IK chain.
    /// Keep the existing rig and all non-handle tracks; guard neighboring
    /// frame positions. Linear-only inputs permit exact exterior interpolation.
    struct PlantRepair {
        let before:ContactReport
        let after:ContactReport
        let handle:UUID
        var summary:String {
            String(format:"骨端接触最大误差 %.3f → %.3f px，已逐帧复检",before.maxDrift,after.maxDrift)
        }
    }

    static func repairPlant(tipID:UUID,referenceID:UUID? = nil,referenceOffset:Vec2 = .zero,
                            referenceBoneID:UUID? = nil,first:Int,last:Int,tolerance:Double,in p:inout Project) throws -> PlantRepair {
        guard referenceID == nil || referenceBoneID == nil else { throw Problem.selection }
        let moving:MotionTarget?
        if let referenceBoneID {
            guard referenceOffset == .zero,referenceBoneID != tipID,
                  let target = p.bone(referenceBoneID),!target.isIKTarget,
                  let tip = p.bone(tipID),let chain = tip.ikChain,
                  let handle = tip.ikTargetID else { throw Problem.drivenHold }
            let solved = Set(p.ikJoints(for:tip,length:chain.count).map(\.id)).union([handle])
            var lineage:Set<UUID> = [target.id],cursor = target.parentID
            while let id = cursor,lineage.insert(id).inserted { cursor = p.bone(id)?.parentID }
            guard solved.isDisjoint(with:lineage) else { throw Problem.drivenHold }
            moving = .boneTail(referenceBoneID)
        } else if let referenceID { moving = .layerAnchor(referenceID,offset:referenceOffset) }
        else { moving = nil }
        // A moving reference must be an independent root prop. Do not chase
        // a grip that is itself driven by the chain being edited.
        if let id = referenceID {
            guard let ref = p.layer(id),[.vector,.image].contains(ref.kind),ref.parentID == nil,
                  ref.boundBoneIDs.isEmpty,ref.pathFollow == nil,ref.warpCage == nil,ref.jointPatch == nil,
                  ref.smartChannels?.isEmpty != false,ref.mediaSamples == nil,ref.meshStage == nil
            else { throw Problem.drivenHold }
        }
        func measure(_ project:Project) throws -> ContactReport {
            if let moving {
                return try relativeContact(.boneTail(tipID),reference:moving,first:first,last:last,
                                           tolerance:tolerance,in:project).contact
            }
            return try contact(.boneTail(tipID),first:first,last:last,tolerance:tolerance,in:project)
        }
        let before = try measure(p)
        guard before.missingCount == 0 else { throw Problem.drivenHold }
        guard before.violationCount > 0 else { throw Problem.unchanged }
        guard let tip = p.bone(tipID),let chain = tip.ikChain,chain.cuts.isEmpty,
              let handleID = tip.ikTargetID,let i = p.boneIndex(handleID),
              p.linkedSceneList.isEmpty,p.rigSets?.isEmpty != false,
              p.smartBoneList.isEmpty,p.actionInstanceList.allSatisfy({ $0.muted || $0.weight == 0 }),
              !p.bones.contains(where:{ $0.fkFollow != nil || $0.smartChannels?.isEmpty == false || $0.parentCuts?.isEmpty == false }),
              !p.bones.contains(where:{ $0.id != tipID && ($0.ikHandles.contains(handleID) || $0.parentID == handleID) }),
              !p.layers.contains(where:{ $0.boundBoneIDs.contains(handleID) })
        else { throw Problem.drivenHold }
        let handle = p.bones[i],clock = p.frameClock
        guard handle.isIKTarget,handle.parentID == nil,handle.ikTargetID == nil,
              handle.dynamics == nil,handle.ikChain == nil else { throw Problem.drivenHold }
        let a = clock.seconds(first),b = clock.seconds(last)
        guard (first...last).allSatisfy({ abs(chain.influence.value(at:clock.seconds($0))-1) <= 1e-10 })
        else { throw Problem.drivenHold }
        let next = clock.seconds(last+1)
        let guards = (first > 0 ? [clock.seconds(first-1)] : []) + (b < p.duration ? [min(next,p.duration)] : [])
        let times = (first...last).map { clock.seconds($0) }
        let desired:[Vec2]
        if let moving {
            let read = try motionReader(moving,in:p)
            desired = try times.map { t in
                guard let value = read(Pose.unprojected(project:p,time:t)),
                      value.x.isFinite,value.y.isFinite else { throw Problem.drivenHold }
                return value
            }
        } else {
            desired = Array(repeating:before.anchor,count:times.count)
        }
        func locked(_ original:Track,_ values:[Double]) throws -> Track {
            guard !original.isMuted,!original.isDiscrete,original.modifier == nil,
                  original.keys.allSatisfy({ $0.easing == .linear && $0.motion == nil && $0.curveWindow == nil }),
                  values.count == times.count,values.allSatisfy({ $0.isFinite && abs($0) <= 1e6 })
            else { throw Problem.drivenHold }
            var track = original
            // Preserve all key identities, including subframe keys. Their
            // new values lie on the piecewise-linear sampled grip path.
            let knots = moving == nil ? [a,b] : times
            for stamp in guards+knots {
                if track.keys.contains(where:{ $0.time != stamp && abs($0.time-stamp) <= 1e-8 }) { throw Problem.order }
                IK.setChainKey(original.value(at:stamp),at:stamp,on:&track)
            }
            for j in track.keys.indices where (a...b).contains(track.keys[j].time) {
                let t = track.keys[j].time
                let right = times.firstIndex(where:{ $0 >= t }) ?? times.count-1
                if right == 0 || times[right] == t {
                    track.keys[j].value = values[right]
                } else {
                    let left = right-1
                    let u = (t-times[left])/(times[right]-times[left])
                    track.keys[j].value = values[left]+(values[right]-values[left])*u
                }
            }
            guard track.keys.count <= 65_536 else { throw Problem.selection }
            return track
        }
        var draft = p
        draft.bones[i].anim.x = try locked(handle.anim.x,desired.map { $0.x-handle.head.x })
        draft.bones[i].anim.y = try locked(handle.anim.y,desired.map { $0.y-handle.head.y })
        try ProjectFile.validate(draft)
        try draft.validateIKChains()
        let after = try measure(draft)
        guard after.status == "within_tolerance" else { throw Problem.drivenHold }
        if let moving {
            let read = try motionReader(moving,in:draft)
            for (t,expected) in zip(times,desired) {
                guard let actual = read(Pose.unprojected(project:draft,time:t)),
                      actual.distance(to:expected) <= 1e-6 else { throw Problem.drivenHold }
            }
        } else {
            guard after.anchor.distance(to:before.anchor) <= tolerance,
                  after.maxDrift+after.anchor.distance(to:before.anchor) <= tolerance else { throw Problem.drivenHold }
        }
        // The edited handle must produce the same endpoint at adjacent
        // original frames; no repair is published if the solver disagrees.
        for time in guards {
            let old = Pose.unprojected(project:p,time:time),new = Pose.unprojected(project:draft,time:time)
            guard !old.inactiveBoneIDs.contains(tipID),!new.inactiveBoneIDs.contains(tipID),
                  old.boneWorld[tipID] != nil,new.boneWorld[tipID] != nil,
                  old.boneTail(tip).distance(to:new.boneTail(tip)) <= 1e-6 else { throw Problem.drivenHold }
        }
        if let referenceBoneID {
            try verifyBoneContact(tipID:tipID,reference:referenceBoneID,first:first,last:last,
                                  tolerance:tolerance,before:p,after:draft)
        }
        p = draft
        return PlantRepair(before:before,after:after,handle:handleID)
    }

    /// Compare the selected bone endpoint with a moving reference in the
    /// SAME unprojected pose. A declared coincident contact must be close
    /// from the first frame, rather than hiding an initial separation.
    struct RelativeContactReport {
        let contact:ContactReport
        let referenceScope:String
        let firstSeparation:Double
    }

    static func relativeContact(_ endpoint:MotionTarget,reference:MotionTarget,first:Int,last:Int,
                                tolerance:Double,in p:Project) throws -> RelativeContactReport {
        guard first >= 0,last > first,last <= Int(Int32.max),last-first <= 120,
              tolerance.isFinite,(0.001...10000).contains(tolerance),
              p.frameClock.rate.isFinite,p.frameClock.rate > 0,p.frameClock.seconds(last) <= p.duration
        else { throw Problem.range }
        switch endpoint {
        case .boneHead,.boneTail: break
        default: throw Problem.missing
        }
        // Require an explicitly selected drawing point or layer pivot.
        // Do not silently substitute the pivot for a deformed point.
        switch reference {
        case .layerPivot,.layerAnchor,.vectorPoint,.boneHead,.boneTail: break
        }
        let readEndpoint = try motionReader(endpoint,in:p),readReference = try motionReader(reference,in:p)
        let samples = (first...last).map { frame -> MotionSample in
            let pose = Pose.unprojected(project:p,time:p.frameClock.seconds(frame))
            guard let a = readEndpoint(pose),let b = readReference(pose),
                  [a.x,a.y,b.x,b.y].allSatisfy({ $0.isFinite && abs($0) <= 1e8 })
            else { return MotionSample(frame:frame,position:nil) }
            let d = a-b
            return MotionSample(frame:frame,position:d)
        }
        guard let initial = samples.first?.position else { throw Problem.missing }
        let report = try summarizeContact(samples,tolerance:tolerance,referenceAnchor:.zero)
        return RelativeContactReport(contact:report,referenceScope:reference.scope,firstSeparation:initial.length)
    }

    /// Directional contact: the reference bone's actual tail is the fixed
    /// authority, not a midpoint or a retargeted IK goal.
    static func boneContact(tipID:UUID,reference:UUID,first:Int,last:Int,tolerance:Double,in p:Project) throws -> ContactReport {
        guard tipID != reference,p.bone(tipID)?.ikChain != nil,
              let source = p.bone(reference),!source.isIKTarget else { throw Problem.selection }
        return try relativeContact(.boneTail(tipID),reference:.boneTail(reference),first:first,last:last,
                                   tolerance:tolerance,in:p).contact
    }

    static func verifyBoneContact(tipID:UUID,reference:UUID,first:Int,last:Int,tolerance:Double,
                                  before p:Project,after draft:Project) throws {
        let before = try boneContact(tipID:tipID,reference:reference,first:first,last:last,tolerance:tolerance,in:p)
        let after = try boneContact(tipID:tipID,reference:reference,first:first,last:last,tolerance:tolerance,in:draft)
        guard before.missingCount == 0,after.status == "within_tolerance",after.missingCount == 0,
              let tip = p.bone(tipID),let source = p.bone(reference),
              p.duration == draft.duration,p.frameClock.numerator == draft.frameClock.numerator,
              p.frameClock.denominator == draft.frameClock.denominator else { throw Problem.drivenHold }
        let clock = p.frameClock,end = clock.seconds(last)
        let guards = (first > 0 ? [clock.seconds(first-1)] : []) +
            (end < p.duration ? [min(clock.seconds(last+1),p.duration)] : [])
        for time in (first...last).map({ clock.seconds($0) })+guards {
            if Task.isCancelled { throw Problem.drivenHold }
            let old = Pose.unprojected(project:p,time:time),new = Pose.unprojected(project:draft,time:time)
            for bone in [tip,source] {
                guard !old.inactiveBoneIDs.contains(bone.id),!new.inactiveBoneIDs.contains(bone.id),
                      old.boneWorld[bone.id] != nil,new.boneWorld[bone.id] != nil else { throw Problem.drivenHold }
            }
            guard old.boneTail(source).distance(to:new.boneTail(source)) <= 1e-6 else { throw Problem.drivenHold }
            if guards.contains(time) {
                guard old.boneTail(tip).distance(to:new.boneTail(tip)) <= 1e-6 else { throw Problem.drivenHold }
            } else {
                guard new.boneTail(tip).distance(to:old.boneTail(source)) <= tolerance else { throw Problem.drivenHold }
            }
        }
    }

    /// A bounded, symmetric repair of two independent IK chains. The
    /// meeting point is the midpoint of the ORIGINAL evaluated tails on
    /// each project frame, never the midpoint of already edited handles.
    static func repairMutualContact(_ firstTip:UUID,_ secondTip:UUID,first:Int,last:Int,
                                    tolerance:Double,maxShift:Double,in p:inout Project) throws -> String {
        let before = try boneContact(tipID:firstTip,reference:secondTip,first:first,last:last,tolerance:tolerance,in:p)
        guard before.missingCount == 0,before.status == "outside_tolerance",
              maxShift.isFinite,(0.001...10000).contains(maxShift),
              let a = p.bone(firstTip),let b = p.bone(secondTip),
              let ac = a.ikChain,let bc = b.ikChain,ac.cuts.isEmpty,bc.cuts.isEmpty,
              let ah = a.ikTargetID,let bh = b.ikTargetID,ah != bh,
              p.linkedSceneList.isEmpty,p.rigSets?.isEmpty != false,p.smartBoneList.isEmpty,
              p.actionInstanceList.allSatisfy({ $0.muted || $0.weight == 0 }),
              !p.bones.contains(where:{ $0.fkFollow != nil || $0.smartChannels?.isEmpty == false || $0.parentCuts?.isEmpty == false })
        else { throw Problem.drivenHold }
        func lineage(_ bone:Bone) -> Set<UUID> {
            var set:Set<UUID> = [bone.id],cursor = bone.parentID
            while let id = cursor,set.insert(id).inserted { cursor = p.bone(id)?.parentID }
            return set
        }
        let aj = Set(p.ikJoints(for:a,length:ac.count).map(\.id))
        let bj = Set(p.ikJoints(for:b,length:bc.count).map(\.id))
        guard aj.count == ac.count,bj.count == bc.count,
              aj.isDisjoint(with:lineage(b)),bj.isDisjoint(with:lineage(a)) else { throw Problem.drivenHold }
        let clock = p.frameClock,times = (first...last).map { clock.seconds($0) }
        let lo = clock.seconds(first),hi = clock.seconds(last)
        let guards = (first > 0 ? [clock.seconds(first-1)] : []) +
            (hi < p.duration ? [min(clock.seconds(last+1),p.duration)] : [])
        var desired:[Vec2] = []
        for time in times {
            if Task.isCancelled { throw Problem.drivenHold }
            let pose = Pose.unprojected(project:p,time:time)
            guard !pose.inactiveBoneIDs.contains(a.id),!pose.inactiveBoneIDs.contains(b.id),
                  pose.boneWorld[a.id] != nil,pose.boneWorld[b.id] != nil else { throw Problem.drivenHold }
            let x = pose.boneTail(a),y = pose.boneTail(b),mid = (x+y)*0.5
            guard mid.x.isFinite,mid.y.isFinite,x.distance(to:mid) <= maxShift,
                  y.distance(to:mid) <= maxShift else { throw Problem.drivenHold }
            desired.append(mid)
        }
        var draft = p
        for tip in [a,b] {
            guard let chain = tip.ikChain,let id = tip.ikTargetID,let i = p.boneIndex(id),
                  let handle = p.bone(id),handle.isIKTarget,handle.parentID == nil,
                  handle.ikTargetID == nil,handle.ikChain == nil,handle.dynamics == nil,
                  times.allSatisfy({ abs(chain.influence.value(at:$0)-1) <= 1e-10 }),
                  !p.bones.contains(where:{ $0.id != tip.id && ($0.ikHandles.contains(id) || $0.parentID == id) }),
                  !p.layers.contains(where:{ $0.boundBoneIDs.contains(id) }) else { throw Problem.drivenHold }
            func sampled(_ original:Track,_ values:[Double]) throws -> Track {
                guard !original.isMuted,!original.isDiscrete,original.modifier == nil,
                      original.keys.allSatisfy({ $0.easing == .linear && $0.motion == nil && $0.curveWindow == nil }),
                      values.count == times.count,values.allSatisfy({ $0.isFinite && abs($0) <= 1e6 }) else { throw Problem.drivenHold }
                var track = original
                for stamp in guards+times {
                    guard !track.keys.contains(where:{ $0.time != stamp && abs($0.time-stamp) <= 1e-8 }) else { throw Problem.order }
                    IK.setChainKey(original.value(at:stamp),at:stamp,on:&track)
                }
                for j in track.keys.indices where (lo...hi).contains(track.keys[j].time) {
                    let time = track.keys[j].time,right = times.firstIndex(where:{ $0 >= time }) ?? times.count-1
                    if right == 0 || times[right] == time { track.keys[j].value = values[right] }
                    else {
                        let left = right-1,u = (time-times[left])/(times[right]-times[left])
                        track.keys[j].value = values[left]+(values[right]-values[left])*u
                    }
                }
                guard track.keys.count <= 65_536 else { throw Problem.selection }
                return track
            }
            draft.bones[i].anim.x = try sampled(handle.anim.x,desired.map { $0.x-handle.head.x })
            draft.bones[i].anim.y = try sampled(handle.anim.y,desired.map { $0.y-handle.head.y })
        }
        try ProjectFile.validate(draft)
        try draft.validateIKChains()
        try verifyMutualContact(firstTip,secondTip,first:first,last:last,tolerance:tolerance,maxShift:maxShift,before:p,after:draft)
        let after = try boneContact(tipID:firstTip,reference:secondTip,first:first,last:last,tolerance:tolerance,in:draft)
        p = draft
        return String(format:"双向骨端接触 %.3f → %.3f px，原中点及最大位移复检",before.maxDrift,after.maxDrift)
    }

    /// Shared acceptance checks also reject a candidate that merely moves
    /// both hands somewhere else, or alters other authored properties.
    static func verifyMutualContact(_ firstTip:UUID,_ secondTip:UUID,first:Int,last:Int,tolerance:Double,
                                    maxShift:Double,before p:Project,after draft:Project) throws {
        let before = try boneContact(tipID:firstTip,reference:secondTip,first:first,last:last,tolerance:tolerance,in:p)
        let after = try boneContact(tipID:firstTip,reference:secondTip,first:first,last:last,tolerance:tolerance,in:draft)
        guard before.missingCount == 0,before.status == "outside_tolerance",
              after.missingCount == 0,after.status == "within_tolerance",
              maxShift.isFinite,(0.001...10000).contains(maxShift),
              let a = p.bone(firstTip),let b = p.bone(secondTip),
              let ah = a.ikTargetID,let bh = b.ikTargetID,ah != bh,
              p.duration == draft.duration,p.frameClock.numerator == draft.frameClock.numerator,
              p.frameClock.denominator == draft.frameClock.denominator else { throw Problem.drivenHold }
        var isolated = p
        for id in [ah,bh] {
            guard let i = isolated.boneIndex(id),let updated = draft.bone(id) else { throw Problem.drivenHold }
            isolated.bones[i].anim.x = updated.anim.x; isolated.bones[i].anim.y = updated.anim.y
        }
        guard isolated == draft else { throw Problem.drivenHold }
        let clock = p.frameClock,end = clock.seconds(last)
        let guards = (first > 0 ? [clock.seconds(first-1)] : []) +
            (end < p.duration ? [min(clock.seconds(last+1),p.duration)] : [])
        for time in (first...last).map({ clock.seconds($0) })+guards {
            if Task.isCancelled { throw Problem.drivenHold }
            let old = Pose.unprojected(project:p,time:time),new = Pose.unprojected(project:draft,time:time)
            for bone in [a,b] {
                guard !old.inactiveBoneIDs.contains(bone.id),!new.inactiveBoneIDs.contains(bone.id),
                      old.boneWorld[bone.id] != nil,new.boneWorld[bone.id] != nil else { throw Problem.drivenHold }
            }
            let x = old.boneTail(a),y = old.boneTail(b),nx = new.boneTail(a),ny = new.boneTail(b)
            if guards.contains(time) {
                guard nx.distance(to:x) <= 1e-6,ny.distance(to:y) <= 1e-6 else { throw Problem.drivenHold }
            } else {
                let mid = (x+y)*0.5
                guard nx.distance(to:mid) <= tolerance*0.5,ny.distance(to:mid) <= tolerance*0.5,
                      nx.distance(to:x) <= maxShift+1e-6,ny.distance(to:y) <= maxShift+1e-6 else { throw Problem.drivenHold }
            }
        }
    }

    /// A prop control bone's head is the declared grip point. Both hands
    /// must be near it at the exact cut frame. No pixel contact is inferred.
    struct HandoffWitness {
        let parent:UUID?
        let grip:Vec2
        let giverError:Double
        let receiverError:Double
        let matrix:AffineTransform
        let tolerance:Double
        var contactReady:Bool { giverError <= tolerance && receiverError <= tolerance }
    }

    static func handoffWitness(prop:UUID,giver:UUID,receiver:UUID,frame:Int,tolerance:Double,in p:Project) throws -> HandoffWitness {
        guard Set([prop,giver,receiver]).count == 3,frame >= 0,frame <= Int(Int32.max),
              tolerance.isFinite,(0.001...10000).contains(tolerance),
              p.frameClock.rate.isFinite,p.frameClock.rate > 0,
              p.frameClock.seconds(frame) <= p.duration else { throw Problem.range }
        guard let control = p.bone(prop),let a = p.bone(giver),let b = p.bone(receiver),
              !control.isIKTarget,!a.isIKTarget,!b.isIKTarget else { throw Problem.missing }
        let time = p.frameClock.seconds(frame),pose = Pose.unprojected(project:p,time:time)
        guard [prop,giver,receiver].allSatisfy({ !pose.inactiveBoneIDs.contains($0) && pose.boneWorld[$0] != nil }),
              let matrix = pose.boneWorld[prop],BoneParentCut.stable(matrix) else { throw Problem.drivenHold }
        let grip = pose.boneHead(control),from = pose.boneTail(a),to = pose.boneTail(b)
        guard [grip.x,grip.y,from.x,from.y,to.x,to.y].allSatisfy({ $0.isFinite && abs($0) <= 1e8 })
        else { throw Problem.drivenHold }
        return HandoffWitness(parent:control.activeParentID(at:time),grip:grip,giverError:grip.distance(to:from),
                              receiverError:grip.distance(to:to),matrix:matrix,tolerance:tolerance)
    }

    static func handoff(prop:UUID,giver:UUID,receiver:UUID,frame:Int,tolerance:Double,in p:inout Project) throws -> String {
        let before = try handoffWitness(prop:prop,giver:giver,receiver:receiver,frame:frame,tolerance:tolerance,in:p)
        let time = p.frameClock.seconds(frame)
        guard before.parent == giver,before.contactReady,
              let control = p.bone(prop),let index = p.boneIndex(prop),
              control.ikChain == nil,control.ikTargetID == nil,control.fkFollow == nil,
              control.smartChannels?.isEmpty != false,
              !(control.parentCuts ?? []).contains(where:{ $0.time >= time-1e-8 }),
              !p.bones.contains(where:{ $0.id != prop && ($0.parentID == prop || $0.switchedParentIDs.contains(prop) || $0.ikHandles.contains(prop)) }),
              p.linkedSceneList.isEmpty,p.rigSets?.isEmpty != false,
              p.smartBoneList.isEmpty,p.actionInstanceList.allSatisfy({ $0.muted || $0.weight == 0 }),
              !p.bones.contains(where:{ $0.fkFollow != nil || $0.smartChannels?.isEmpty == false })
        else { throw Problem.drivenHold }
        var draft = p
        try IK.parentCut(boneID:prop,parentID:receiver,at:time,in:&draft)
        try ProjectFile.validate(draft)
        let after = try handoffWitness(prop:prop,giver:giver,receiver:receiver,frame:frame,tolerance:tolerance,in:draft)
        guard after.parent == receiver,after.contactReady,
              after.grip.distance(to:before.grip) <= 1e-6,
              zip(before.matrix.array,after.matrix.array).allSatisfy({ abs($0.0-$0.1) <= 1e-6 })
        else { throw Problem.drivenHold }
        // Ensure only the declared controller's parent-cut list changed.
        var expected = p
        expected.bones[index].parentCuts = draft.bones[index].parentCuts
        guard expected == draft else { throw Problem.drivenHold }
        if frame > 0 {
            let previous = p.frameClock.seconds(frame-1)
            let old = Pose.unprojected(project:p,time:previous),new = Pose.unprojected(project:draft,time:previous)
            guard let a = old.boneWorld[prop],let b = new.boneWorld[prop],
                  zip(a.array,b.array).allSatisfy({ abs($0.0-$0.1) <= 1e-6 }) else { throw Problem.drivenHold }
        }
        p = draft
        return String(format:"道具交接 · 第%d帧 · 双方误差 %.3f / %.3f px · 世界矩阵保持",frame,before.giverError,before.receiverError)
    }

    /// User-declared support windows. This is a 2D geometric stability
    /// proxy, not physical center of mass, dynamic balance or contact inference.
    // Read-only gait phase candidates from explicitly named foot tails.
    // A stationary candidate needs consecutive near-floor samples and
    // actual frame-clock speed evidence. Never infer a floor or a force.
    enum FootState:String {
        case planted = "P", airborne = "A", moving = "M", penetrating = "B", uncertain = "U", missing = "?"
    }

    struct FootGait {
        let states:[FootState]
        let candidates:[ClosedRange<Int>]
        let driftFrames:Int
        let firstDrift:Int?
        let maxDrift:Double
        let fastEdges:Int
        let firstFastEdgeEnd:Int?
        /// Preserve distinct adjacent candidates: P alone cannot encode a
        /// fast jump between two otherwise stationary runs.
        func startMask(first:Int) -> String {
            let starts = Set(candidates.map(\.lowerBound))
            return states.indices.map { starts.contains(first+$0) ? "1" : "0" }.joined()
        }
    }

    struct GaitReport {
        let first:Int
        let last:Int
        let left:FootGait
        let right:FootGait
        let phases:[String]
        var leftOnly:Int { phases.filter { $0 == "L" }.count }
        var rightOnly:Int { phases.filter { $0 == "R" }.count }
        var doubleSupport:Int { phases.filter { $0 == "D" }.count }
        var flight:Int { phases.filter { $0 == "F" }.count }
        var uncertain:Int { phases.filter { $0 == "U" }.count }
        var missing:Int { phases.filter { $0 == "?" }.count }
    }

    static func gaitFoot(_ samples:[MotionSample],clock:FrameClock,floorY:Double,floorTolerance:Double,
                         maxSpeed:Double,minRun:Int,driftTolerance:Double) throws -> FootGait {
        guard (2...121).contains(samples.count),let first = samples.first?.frame,
              let last = samples.last?.frame,first >= 0,last <= Int(Int32.max),
              last >= first,last-first == samples.count-1,
              clock.rate.isFinite,clock.rate > 0,
              floorY.isFinite,abs(floorY) <= 1e8,(0.001...10000).contains(floorTolerance),
              (0...1e6).contains(maxSpeed),(2...30).contains(minRun),
              (0.001...10000).contains(driftTolerance) else { throw Problem.range }
        var positions = [Vec2?]()
        var states = [FootState]()
        for (i,sample) in samples.enumerated() {
            guard sample.frame == first+i else { throw Problem.range }
            guard let point = sample.position,point.x.isFinite,point.y.isFinite,
                  abs(point.x) <= 1e8,abs(point.y) <= 1e8 else {
                positions.append(nil); states.append(.missing); continue
            }
            positions.append(point)
            if point.y < floorY-floorTolerance { states.append(.airborne) }
            else if point.y > floorY+floorTolerance { states.append(.penetrating) }
            else { states.append(.uncertain) }
        }
        // Stable edges join two valid near-floor points with bounded speed.
        // Split at every missing sample, fast edge or off-floor observation.
        var edges = Array(repeating:false,count:samples.count-1)
        var fastEdges = 0,firstFastEdgeEnd:Int?
        for i in edges.indices {
            guard states[i] == .uncertain,states[i+1] == .uncertain,
                  let a = positions[i],let b = positions[i+1] else { continue }
            let dt = clock.seconds(first+i+1)-clock.seconds(first+i)
            guard dt.isFinite,dt > 0 else { throw Problem.range }
            let speed = a.distance(to:b)/dt
            guard speed.isFinite else { throw Problem.range }
            edges[i] = speed <= maxSpeed
            if !edges[i] {
                fastEdges += 1
                if firstFastEdgeEnd == nil { firstFastEdgeEnd = first+i+1 }
            }
        }
        var candidates = [ClosedRange<Int>](),driftFrames = 0
        var firstDrift:Int?,maxDrift = 0.0
        var i = 0
        while i < samples.count {
            guard states[i] == .uncertain else { i += 1; continue }
            var end = i
            while end < edges.count,edges[end] { end += 1 }
            if end-i+1 >= minRun,let anchor = positions[i] {
                candidates.append((first+i)...(first+end))
                for j in i...end {
                    states[j] = .planted
                    guard let pt = positions[j] else { throw Problem.range }
                    let drift = anchor.distance(to:pt)
                    maxDrift = max(maxDrift,drift)
                    if drift > driftTolerance {
                        driftFrames += 1
                        if firstDrift == nil { firstDrift = first+j }
                    }
                }
            } else if i == end {
                // A near-floor singleton with a fast, observed near-floor
                // neighbor is moving; missing/off-floor neighbors are not
                // evidence of a slide. Short stable runs stay uncertain.
                let fastBefore = i > 0 && positions[i-1] != nil &&
                    abs(positions[i-1]!.y-floorY) <= floorTolerance && !edges[i-1]
                let fastAfter = i < edges.count && positions[i+1] != nil &&
                    abs(positions[i+1]!.y-floorY) <= floorTolerance && !edges[i]
                if fastBefore || fastAfter { states[i] = .moving }
            }
            i = end+1
        }
        return FootGait(states:states,candidates:candidates,driftFrames:driftFrames,firstDrift:firstDrift,maxDrift:maxDrift,
                        fastEdges:fastEdges,firstFastEdgeEnd:firstFastEdgeEnd)
    }

    static func gaitAnalysis(left:UUID,right:UUID,first:Int,last:Int,floorY:Double,floorTolerance:Double,
                             maxSpeed:Double,minRun:Int,driftTolerance:Double,in p:Project) throws -> GaitReport {
        guard left != right,first >= 0,last > first,last <= Int(Int32.max),last-first <= 120,
              p.frameClock.rate.isFinite,p.frameClock.rate > 0,p.frameClock.seconds(last) <= p.duration,
              [left,right].allSatisfy({ p.bone($0)?.isIKTarget == false }) else { throw Problem.range }
        let readLeft = try motionReader(.boneTail(left),in:p),readRight = try motionReader(.boneTail(right),in:p)
        var ls = [MotionSample](),rs = [MotionSample]()
        for f in first...last {
            let pose = Pose.unprojected(project:p,time:p.frameClock.seconds(f))
            ls.append(.init(frame:f,position:readLeft(pose)))
            rs.append(.init(frame:f,position:readRight(pose)))
        }
        let l = try gaitFoot(ls,clock:p.frameClock,floorY:floorY,floorTolerance:floorTolerance,
                            maxSpeed:maxSpeed,minRun:minRun,driftTolerance:driftTolerance)
        let r = try gaitFoot(rs,clock:p.frameClock,floorY:floorY,floorTolerance:floorTolerance,
                            maxSpeed:maxSpeed,minRun:minRun,driftTolerance:driftTolerance)
        let phases = zip(l.states,r.states).map { a,b -> String in
            switch (a,b) {
            case (.missing,_),(_,.missing): return "?"
            case (.planted,.planted): return "D"
            case (.planted,.airborne): return "L"
            case (.airborne,.planted): return "R"
            case (.airborne,.airborne): return "F"
            default: return "U"
            }
        }
        return GaitReport(first:first,last:last,left:l,right:r,phases:phases)
    }

    /// Correct only original, explicitly authorized geometric gait candidates.
    /// The candidate boundaries are frozen before any handle is modified.
    static func repairGaitDrift(left:UUID,right:UUID,first:Int,last:Int,floorY:Double,floorTolerance:Double,
                                maxSpeed:Double,minRun:Int,driftTolerance:Double,maxShift:Double,in p:inout Project) throws -> String {
        let before = try gaitAnalysis(left:left,right:right,first:first,last:last,floorY:floorY,
            floorTolerance:floorTolerance,maxSpeed:maxSpeed,minRun:minRun,driftTolerance:driftTolerance,in:p)
        guard before.missing == 0,before.left.driftFrames+before.right.driftFrames > 0,
              (0.001...10000).contains(maxShift),
              let l = p.bone(left),let r = p.bone(right),let lc = l.ikChain,let rc = r.ikChain,
              let lh = l.ikTargetID,let rh = r.ikTargetID,lh != rh,lc.cuts.isEmpty,rc.cuts.isEmpty,
              p.linkedSceneList.isEmpty,p.rigSets?.isEmpty != false,p.smartBoneList.isEmpty,
              p.actionInstanceList.allSatisfy({ $0.muted || $0.weight == 0 }),
              !p.bones.contains(where:{ $0.fkFollow != nil || $0.smartChannels?.isEmpty == false || $0.parentCuts?.isEmpty == false })
        else { throw Problem.drivenHold }
        func lineage(_ bone:Bone) -> Set<UUID> {
            var result:Set<UUID> = [bone.id],cursor = bone.parentID
            while let id = cursor,result.insert(id).inserted { cursor = p.bone(id)?.parentID }
            return result
        }
        let lj = Set(p.ikJoints(for:l,length:lc.count).map(\.id))
        let rj = Set(p.ikJoints(for:r,length:rc.count).map(\.id))
        guard lj.count == lc.count,rj.count == rc.count,lj.isDisjoint(with:lineage(r)),rj.isDisjoint(with:lineage(l))
        else { throw Problem.drivenHold }
        var draft = p
        for (tip,gait) in [(l,before.left),(r,before.right)] {
            guard let chain = tip.ikChain,let id = tip.ikTargetID,let handle = p.bone(id),
                  handle.isIKTarget,handle.parentID == nil,handle.ikTargetID == nil,
                  handle.ikChain == nil,handle.dynamics == nil,
                  (first...last).allSatisfy({ abs(chain.influence.value(at:p.frameClock.seconds($0))-1) <= 1e-10 }),
                  !p.bones.contains(where:{ $0.id != tip.id && ($0.ikHandles.contains(id) || $0.parentID == id) }),
                  !p.layers.contains(where:{ $0.boundBoneIDs.contains(id) }) else { throw Problem.drivenHold }
            for span in gait.candidates {
                if Task.isCancelled { throw Problem.drivenHold }
                let original = try contact(.boneTail(tip.id),first:span.lowerBound,last:span.upperBound,
                                           tolerance:driftTolerance,in:p)
                guard original.missingCount == 0 else { throw Problem.drivenHold }
                if original.violationCount == 0 { continue }
                guard original.maxDrift <= maxShift else { throw Problem.drivenHold }
                // A previous repair must not have displaced this run's anchor.
                let current = try contact(.boneTail(tip.id),first:span.lowerBound,last:span.upperBound,
                                          tolerance:driftTolerance,in:draft)
                guard current.anchor.distance(to:original.anchor) <= 1e-6,
                      current.violationCount > 0 else { throw Problem.drivenHold }
                _ = try repairPlant(tipID:tip.id,first:span.lowerBound,last:span.upperBound,
                                    tolerance:driftTolerance,in:&draft)
            }
        }
        try verifyGaitDrift(left:left,right:right,first:first,last:last,floorY:floorY,floorTolerance:floorTolerance,
            maxSpeed:maxSpeed,minRun:minRun,driftTolerance:driftTolerance,maxShift:maxShift,before:p,after:draft)
        p = draft
        return String(format:"步态候选最大漂移 %.3f px 已修正；原候选区间、摆动帧与限移复检",
                      max(before.left.maxDrift,before.right.maxDrift))
    }

    static func verifyGaitDrift(left:UUID,right:UUID,first:Int,last:Int,floorY:Double,floorTolerance:Double,
                                maxSpeed:Double,minRun:Int,driftTolerance:Double,maxShift:Double,
                                before p:Project,after draft:Project) throws {
        let before = try gaitAnalysis(left:left,right:right,first:first,last:last,floorY:floorY,
            floorTolerance:floorTolerance,maxSpeed:maxSpeed,minRun:minRun,driftTolerance:driftTolerance,in:p)
        let after = try gaitAnalysis(left:left,right:right,first:first,last:last,floorY:floorY,
            floorTolerance:floorTolerance,maxSpeed:maxSpeed,minRun:minRun,driftTolerance:driftTolerance,in:draft)
        guard before.missing == 0,after.missing == 0,before.left.driftFrames+before.right.driftFrames > 0,
              after.left.driftFrames == 0,after.right.driftFrames == 0,
              before.left.candidates == after.left.candidates,before.right.candidates == after.right.candidates,
              before.left.states == after.left.states,before.right.states == after.right.states,
              (0.001...10000).contains(maxShift),let l = p.bone(left),let r = p.bone(right),
              let lh = l.ikTargetID,let rh = r.ikTargetID,lh != rh,
              p.duration == draft.duration,p.frameClock.numerator == draft.frameClock.numerator,
              p.frameClock.denominator == draft.frameClock.denominator else { throw Problem.drivenHold }
        var isolated = p
        for id in [lh,rh] {
            guard let i = isolated.boneIndex(id),let updated = draft.bone(id) else { throw Problem.drivenHold }
            isolated.bones[i].anim.x = updated.anim.x; isolated.bones[i].anim.y = updated.anim.y
        }
        guard isolated == draft else { throw Problem.drivenHold }
        let clock = p.frameClock,end = clock.seconds(last)
        let guards = (first > 0 ? [clock.seconds(first-1)] : []) +
            (end < p.duration ? [min(clock.seconds(last+1),p.duration)] : [])
        for (tip,gait) in [(l,before.left),(r,before.right)] {
            var anchors:[Int:Vec2] = [:]
            for span in gait.candidates {
                let report = try contact(.boneTail(tip.id),first:span.lowerBound,last:span.upperBound,tolerance:driftTolerance,in:p)
                guard report.missingCount == 0 else { throw Problem.drivenHold }
                if report.violationCount > 0 {
                    for frame in span { anchors[frame] = report.anchor }
                }
            }
            for frame in first...last {
                if Task.isCancelled { throw Problem.drivenHold }
                let time = clock.seconds(frame)
                let old = Pose.unprojected(project:p,time:time),new = Pose.unprojected(project:draft,time:time)
                guard !old.inactiveBoneIDs.contains(tip.id),!new.inactiveBoneIDs.contains(tip.id),
                      old.boneWorld[tip.id] != nil,new.boneWorld[tip.id] != nil else { throw Problem.drivenHold }
                let a = old.boneTail(tip),b = new.boneTail(tip)
                if let anchor = anchors[frame] {
                    guard b.distance(to:anchor) <= driftTolerance,b.distance(to:a) <= maxShift+1e-6 else { throw Problem.drivenHold }
                } else {
                    guard a.distance(to:b) <= 1e-6 else { throw Problem.drivenHold }
                }
            }
            for time in guards {
                let old = Pose.unprojected(project:p,time:time),new = Pose.unprojected(project:draft,time:time)
                guard !old.inactiveBoneIDs.contains(tip.id),!new.inactiveBoneIDs.contains(tip.id),
                      old.boneWorld[tip.id] != nil,new.boneWorld[tip.id] != nil,
                      old.boneTail(tip).distance(to:new.boneTail(tip)) <= 1e-6 else { throw Problem.drivenHold }
            }
        }
    }

    struct SupportSchedule {
        let left:ClosedRange<Int>
        let right:ClosedRange<Int>
        var first:Int { min(left.lowerBound,right.lowerBound) }
        var last:Int { max(left.upperBound,right.upperBound) }
        var valid:Bool {
            guard first >= 0,last <= Int(Int32.max),last > first,last-first <= 120 else { return false }
            return max(left.lowerBound,right.lowerBound) <= min(left.upperBound,right.upperBound)+1
        }
    }

    struct SupportSample {
        let frame:Int
        let center:Vec2?
        let left:Vec2?
        let right:Vec2?
    }

    struct SupportReport {
        let first:Int
        let last:Int
        var leftOnly = 0
        var rightOnly = 0
        var doubleSupport = 0
        var missing = 0
        var firstMissing:Int?
        var outside = 0
        var firstOutside:Int?
        var worstOutside = 0.0
        var worstOutsideFrame:Int?
        var sliding = 0
        var firstSliding:Int?
        var worstDrift = 0.0
        var worstDriftFrame:Int?
        var offFloor = 0
        var firstOffFloor:Int?
        var worstFloorError = 0.0
        var status:String {
            if outside > 0 || sliding > 0 || offFloor > 0 { return "outside_tolerance" }
            return missing > 0 ? "incomplete" : "within_tolerance"
        }
    }

    static func summarizeSupport(_ samples:[SupportSample],schedule:SupportSchedule,floorY:Double,
                                 tolerance:Double,halfWidth:Double) throws -> SupportReport {
        guard schedule.valid,samples.count == schedule.last-schedule.first+1,
              floorY.isFinite,abs(floorY) <= 1e8,tolerance.isFinite,(0.001...10000).contains(tolerance),
              halfWidth.isFinite,(0...10000).contains(halfWidth) else { throw Problem.range }
        func valid(_ p:Vec2?) -> Vec2? {
            guard let p,p.x.isFinite,p.y.isFinite,abs(p.x) <= 1e8,abs(p.y) <= 1e8 else { return nil }
            return p
        }
        var report = SupportReport(first:schedule.first,last:schedule.last)
        var leftAnchor:Vec2?,rightAnchor:Vec2?
        for (i,sample) in samples.enumerated() {
            let f = schedule.first+i
            guard sample.frame == f else { throw Problem.range }
            let onLeft = schedule.left.contains(f),onRight = schedule.right.contains(f)
            let left = valid(sample.left),right = valid(sample.right)
            if f == schedule.left.lowerBound { leftAnchor = left }
            if f == schedule.right.lowerBound { rightAnchor = right }
            if onLeft && onRight { report.doubleSupport += 1 }
            else if onLeft { report.leftOnly += 1 }
            else if onRight { report.rightOnly += 1 }
            else { throw Problem.range }
            // Never replace a missing initial stance anchor with a later pose.
            guard let center = valid(sample.center),
                  !onLeft || (left != nil && leftAnchor != nil),
                  !onRight || (right != nil && rightAnchor != nil) else {
                report.missing += 1
                if report.firstMissing == nil { report.firstMissing = f }
                continue
            }
            var feet = [Vec2](),drift = 0.0
            if onLeft,let foot = left,let anchor = leftAnchor {
                feet.append(foot); drift = max(drift,foot.distance(to:anchor))
            }
            if onRight,let foot = right,let anchor = rightAnchor {
                feet.append(foot); drift = max(drift,foot.distance(to:anchor))
            }
            guard let lo = feet.map(\.x).min(),let hi = feet.map(\.x).max() else { throw Problem.range }
            let distance = max(0,max(lo-halfWidth-center.x,center.x-hi-halfWidth))
            let floorError = feet.map { abs($0.y-floorY) }.max() ?? 0
            if distance > report.worstOutside { report.worstOutside = distance; report.worstOutsideFrame = f }
            if distance > tolerance {
                report.outside += 1
                if report.firstOutside == nil { report.firstOutside = f }
            }
            if drift > report.worstDrift { report.worstDrift = drift; report.worstDriftFrame = f }
            if drift > tolerance {
                report.sliding += 1
                if report.firstSliding == nil { report.firstSliding = f }
            }
            report.worstFloorError = max(report.worstFloorError,floorError)
            if floorError > tolerance {
                report.offFloor += 1
                if report.firstOffFloor == nil { report.firstOffFloor = f }
            }
        }
        return report
    }

    private static func supportSamples(center:UUID,left:UUID,right:UUID,schedule:SupportSchedule,in p:Project) throws -> [SupportSample] {
        guard Set([center,left,right]).count == 3,schedule.valid,
              p.frameClock.rate.isFinite,p.frameClock.rate > 0,
              p.frameClock.seconds(schedule.last) <= p.duration,
              [center,left,right].allSatisfy({ p.bone($0)?.isIKTarget == false })
        else { throw Problem.range }
        let readCenter = try motionReader(.boneHead(center),in:p)
        let readLeft = try motionReader(.boneTail(left),in:p)
        let readRight = try motionReader(.boneTail(right),in:p)
        return (schedule.first...schedule.last).map { frame -> SupportSample in
            let pose = Pose.unprojected(project:p,time:p.frameClock.seconds(frame))
            return SupportSample(frame:frame,center:readCenter(pose),left:readLeft(pose),right:readRight(pose))
        }
    }

    static func supportBalance(center:UUID,left:UUID,right:UUID,schedule:SupportSchedule,floorY:Double,
                               tolerance:Double,halfWidth:Double,in p:Project) throws -> SupportReport {
        let samples = try supportSamples(center:center,left:left,right:right,schedule:schedule,in:p)
        return try summarizeSupport(samples,schedule:schedule,floorY:floorY,tolerance:tolerance,halfWidth:halfWidth)
    }

    /// Clamp only out-of-tolerance reference samples to the support interval.
    /// This is not mass estimation or dynamic balancing. Never fix an
    /// existing foot contact failure by translating the body reference.
    static func supportCorrection(centerX:Double,feet:[Vec2],halfWidth:Double,tolerance:Double,maxShift:Double) throws -> Double {
        guard centerX.isFinite,abs(centerX) <= 1e8,(1...2).contains(feet.count),
              feet.allSatisfy({ $0.x.isFinite && abs($0.x) <= 1e8 }),
              (0...10000).contains(halfWidth),(0.001...10000).contains(tolerance),
              (0.001...10000).contains(maxShift),
              let lo = feet.map(\.x).min(),let hi = feet.map(\.x).max() else { throw Problem.range }
        let lower = lo-halfWidth,upper = hi+halfWidth
        let delta = min(upper,max(lower,centerX))-centerX
        if abs(delta) <= tolerance { return 0 }
        guard abs(delta) <= maxShift else { throw Problem.range }
        return delta
    }

    static func repairSupport(center:UUID,left:UUID,right:UUID,schedule:SupportSchedule,floorY:Double,
                              tolerance:Double,halfWidth:Double,maxShift:Double,in p:inout Project) throws -> String {
        let samples = try supportSamples(center:center,left:left,right:right,schedule:schedule,in:p)
        let before = try summarizeSupport(samples,schedule:schedule,floorY:floorY,tolerance:tolerance,halfWidth:halfWidth)
        guard before.missing == 0,before.sliding == 0,before.offFloor == 0,before.outside > 0,
              (0.001...10000).contains(maxShift),let bone = p.bone(center),let index = p.boneIndex(center),
              bone.parentID == nil,bone.parentCuts?.isEmpty != false,bone.ikTargetID == nil,bone.ikChain == nil,
              bone.dynamics == nil,bone.fkFollow == nil,bone.smartChannels?.isEmpty != false,
              TimelineEditing.canEdit(.bone(center,.x),in:p),
              p.linkedSceneList.isEmpty,p.rigSets?.isEmpty != false,p.smartBoneList.isEmpty,
              p.actionInstanceList.allSatisfy({ $0.muted || $0.weight == 0 }),
              !p.bones.contains(where:{ $0.fkFollow != nil || $0.smartChannels?.isEmpty == false || $0.parentCuts?.isEmpty == false }),
              !p.bones.contains(where:{ b in b.ikTargetID != nil && p.ikJoints(for:b,length:b.ikChain?.count ?? 2).contains(where:{ $0.id == center }) })
        else { throw Problem.drivenHold }
        let original = bone.anim.x
        guard !original.isMuted,!original.isDiscrete,original.modifier == nil,
              original.keys.allSatisfy({ $0.easing == .linear && $0.motion == nil && $0.curveWindow == nil })
        else { throw Problem.drivenHold }
        let clock = p.frameClock,times = samples.map { clock.seconds($0.frame) }
        let values = try zip(samples,times).map { sample,time -> Double in
            guard let body = sample.center,let l = sample.left,let r = sample.right,
                  [body.x,body.y,l.x,l.y,r.x,r.y].allSatisfy({ $0.isFinite && abs($0) <= 1e8 })
            else { throw Problem.drivenHold }
            var feet = [Vec2]()
            if schedule.left.contains(sample.frame) { feet.append(l) }
            if schedule.right.contains(sample.frame) { feet.append(r) }
            let delta = try supportCorrection(centerX:body.x,feet:feet,halfWidth:halfWidth,tolerance:tolerance,maxShift:maxShift)
            let value = original.value(at:time)+delta
            guard value.isFinite,abs(value) <= 1e6 else { throw Problem.range }
            return value
        }
        guard let start = times.first,let end = times.last else { throw Problem.range }
        let next = clock.seconds(schedule.last+1)
        let guards = (schedule.first > 0 ? [clock.seconds(schedule.first-1)] : []) + (end < p.duration ? [min(next,p.duration)] : [])
        var track = original
        for time in guards+times {
            if track.keys.contains(where:{ $0.time != time && abs($0.time-time) <= 1e-8 }) { throw Problem.order }
            IK.setChainKey(original.value(at:time),at:time,on:&track)
        }
        for i in track.keys.indices where (start...end).contains(track.keys[i].time) {
            let t = track.keys[i].time,right = times.firstIndex(where:{ $0 >= t }) ?? times.count-1
            if right == 0 || times[right] == t { track.keys[i].value = values[right] }
            else {
                let left = right-1,u = (t-times[left])/(times[right]-times[left])
                track.keys[i].value = values[left]+(values[right]-values[left])*u
            }
        }
        guard track.keys.count <= 65_536 else { throw Problem.selection }
        var draft = p
        draft.bones[index].anim.x = track
        try ProjectFile.validate(draft)
        let afterSamples = try supportSamples(center:center,left:left,right:right,schedule:schedule,in:draft)
        let after = try summarizeSupport(afterSamples,schedule:schedule,floorY:floorY,tolerance:tolerance,halfWidth:halfWidth)
        guard after.status == "within_tolerance" else { throw Problem.drivenHold }
        // Both feet, including the swing foot, must retain their sampled
        // original world endpoints. Keep the reference's vertical position.
        for (a,b) in zip(samples,afterSamples) {
            guard let ac = a.center,let bc = b.center,let al = a.left,let bl = b.left,let ar = a.right,let br = b.right,
                  abs(ac.y-bc.y) <= 1e-6,abs(ac.x-bc.x) <= maxShift+1e-6,
                  al.distance(to:bl) <= 1e-6,ar.distance(to:br) <= 1e-6 else { throw Problem.drivenHold }
        }
        for time in guards {
            let old = Pose.unprojected(project:p,time:time),new = Pose.unprojected(project:draft,time:time)
            for id in [center,left,right] {
                guard !old.inactiveBoneIDs.contains(id),!new.inactiveBoneIDs.contains(id),
                      let a = old.boneWorld[id],let b = new.boneWorld[id],
                      zip(a.array,b.array).allSatisfy({ abs($0.0-$0.1) <= 1e-6 }) else { throw Problem.drivenHold }
            }
        }
        p = draft
        return String(format:"支撑参照最大越界 %.3f → %.3f px；双脚位置及相邻帧已复检",before.worstOutside,after.worstOutside)
    }

    /// Repair explicitly declared stance drift first, then the horizontal
    /// body reference. Both stages are private until the original anchors,
    /// swing feet, center height and movement limits all pass.
    static func repairSupportContacts(center:UUID,left:UUID,right:UUID,schedule:SupportSchedule,
                                      floorY:Double,tolerance:Double,halfWidth:Double,maxShift:Double,
                                      maxFootShift:Double,in p:inout Project) throws -> String {
        let samples = try supportSamples(center:center,left:left,right:right,schedule:schedule,in:p)
        let before = try summarizeSupport(samples,schedule:schedule,floorY:floorY,tolerance:tolerance,halfWidth:halfWidth)
        guard before.missing == 0,before.status == "outside_tolerance",
              (0.001...10000).contains(maxShift),(0.001...10000).contains(maxFootShift),
              let body = p.bone(center),body.parentID == nil,body.ikTargetID == nil,body.ikChain == nil,
              let l = p.bone(left),let r = p.bone(right),let lc = l.ikChain,let rc = r.ikChain,
              let lh = l.ikTargetID,let rh = r.ikTargetID,lh != rh,lc.cuts.isEmpty,rc.cuts.isEmpty,
              p.linkedSceneList.isEmpty,p.rigSets?.isEmpty != false,p.smartBoneList.isEmpty,
              p.actionInstanceList.allSatisfy({ $0.muted || $0.weight == 0 }),
              !p.bones.contains(where:{ $0.fkFollow != nil || $0.smartChannels?.isEmpty == false || $0.parentCuts?.isEmpty == false })
        else { throw Problem.drivenHold }
        func lineage(_ bone:Bone) -> Set<UUID> {
            var ids:Set<UUID> = [bone.id],cursor = bone.parentID
            while let id = cursor,ids.insert(id).inserted { cursor = p.bone(id)?.parentID }
            return ids
        }
        let lj = Set(p.ikJoints(for:l,length:lc.count).map(\.id))
        let rj = Set(p.ikJoints(for:r,length:rc.count).map(\.id))
        guard lj.count == lc.count,rj.count == rc.count,
              lineage(l).contains(center),lineage(r).contains(center),
              !lj.contains(center),!rj.contains(center),
              lj.isDisjoint(with:lineage(r)),rj.isDisjoint(with:lineage(l)) else { throw Problem.drivenHold }
        var draft = p
        for (tip,span,isLeft) in [(l,schedule.left,true),(r,schedule.right,false)] {
            guard let chain = tip.ikChain,let id = tip.ikTargetID,let handle = p.bone(id),
                  handle.isIKTarget,handle.parentID == nil,handle.ikTargetID == nil,
                  handle.ikChain == nil,handle.dynamics == nil,
                  (schedule.first...schedule.last).allSatisfy({ abs(chain.influence.value(at:p.frameClock.seconds($0))-1) <= 1e-10 }),
                  !p.bones.contains(where:{ $0.id != tip.id && ($0.ikHandles.contains(id) || $0.parentID == id) }),
                  !p.layers.contains(where:{ $0.boundBoneIDs.contains(id) }) else { throw Problem.drivenHold }
            let points = try samples.filter { span.contains($0.frame) }.map { sample -> Vec2 in
                guard let point = isLeft ? sample.left : sample.right,point.x.isFinite,point.y.isFinite else { throw Problem.drivenHold }
                return point
            }
            guard let anchor = points.first,abs(anchor.y-floorY) <= tolerance,
                  points.allSatisfy({ $0.distance(to:anchor) <= maxFootShift }) else { throw Problem.drivenHold }
            if points.contains(where:{ $0.distance(to:anchor) > tolerance }) {
                _ = try repairPlant(tipID:tip.id,first:span.lowerBound,last:span.upperBound,
                                    tolerance:tolerance,in:&draft)
            }
        }
        let planted = try supportBalance(center:center,left:left,right:right,schedule:schedule,
                                         floorY:floorY,tolerance:tolerance,halfWidth:halfWidth,in:draft)
        guard planted.missing == 0,planted.sliding == 0,planted.offFloor == 0 else { throw Problem.drivenHold }
        if planted.outside > 0 {
            _ = try repairSupport(center:center,left:left,right:right,schedule:schedule,floorY:floorY,
                                  tolerance:tolerance,halfWidth:halfWidth,maxShift:maxShift,in:&draft)
        }
        try verifySupportContacts(center:center,left:left,right:right,schedule:schedule,floorY:floorY,
            tolerance:tolerance,halfWidth:halfWidth,maxShift:maxShift,maxFootShift:maxFootShift,before:p,after:draft)
        let after = try supportBalance(center:center,left:left,right:right,schedule:schedule,
                                       floorY:floorY,tolerance:tolerance,halfWidth:halfWidth,in:draft)
        p = draft
        return String(format:"支撑越界 %.3f → %.3f px，锁地漂移 %.3f → %.3f px；双脚及根骨复检",
                      before.worstOutside,after.worstOutside,before.worstDrift,after.worstDrift)
    }

    static func verifySupportContacts(center:UUID,left:UUID,right:UUID,schedule:SupportSchedule,
                                      floorY:Double,tolerance:Double,halfWidth:Double,maxShift:Double,
                                      maxFootShift:Double,before p:Project,after draft:Project) throws {
        let old = try supportSamples(center:center,left:left,right:right,schedule:schedule,in:p)
        let new = try supportSamples(center:center,left:left,right:right,schedule:schedule,in:draft)
        let before = try summarizeSupport(old,schedule:schedule,floorY:floorY,tolerance:tolerance,halfWidth:halfWidth)
        let after = try summarizeSupport(new,schedule:schedule,floorY:floorY,tolerance:tolerance,halfWidth:halfWidth)
        guard before.missing == 0,before.status == "outside_tolerance",after.status == "within_tolerance",
              (0.001...10000).contains(maxShift),(0.001...10000).contains(maxFootShift),
              let lh = p.bone(left)?.ikTargetID,let rh = p.bone(right)?.ikTargetID,
              Set([center,lh,rh]).count == 3,
              let la = old[schedule.left.lowerBound-schedule.first].left,
              let ra = old[schedule.right.lowerBound-schedule.first].right,
              abs(la.y-floorY) <= tolerance,abs(ra.y-floorY) <= tolerance,
              p.duration == draft.duration,p.frameClock.numerator == draft.frameClock.numerator,
              p.frameClock.denominator == draft.frameClock.denominator else { throw Problem.drivenHold }
        var isolated = p
        for id in [center,lh,rh] {
            guard let i = isolated.boneIndex(id),let b = draft.bone(id) else { throw Problem.drivenHold }
            isolated.bones[i].anim.x = b.anim.x
            if id != center { isolated.bones[i].anim.y = b.anim.y }
        }
        guard isolated == draft else { throw Problem.drivenHold }
        for (a,b) in zip(old,new) {
            if Task.isCancelled { throw Problem.drivenHold }
            guard let ac = a.center,let bc = b.center,let al = a.left,let bl = b.left,let ar = a.right,let br = b.right,
                  abs(ac.y-bc.y) <= 1e-6,abs(ac.x-bc.x) <= maxShift+1e-6 else { throw Problem.drivenHold }
            for (on,original,edited,anchor) in [(schedule.left.contains(a.frame),al,bl,la),(schedule.right.contains(a.frame),ar,br,ra)] {
                if on {
                    guard edited.distance(to:anchor) <= tolerance,edited.distance(to:original) <= maxFootShift+1e-6 else { throw Problem.drivenHold }
                } else {
                    guard original.distance(to:edited) <= 1e-6 else { throw Problem.drivenHold }
                }
            }
        }
        let clock = p.frameClock,end = clock.seconds(schedule.last)
        let guards = (schedule.first > 0 ? [clock.seconds(schedule.first-1)] : []) +
            (end < p.duration ? [min(clock.seconds(schedule.last+1),p.duration)] : [])
        for time in guards {
            let a = Pose.unprojected(project:p,time:time),b = Pose.unprojected(project:draft,time:time)
            for id in [center,left,right] {
                guard !a.inactiveBoneIDs.contains(id),!b.inactiveBoneIDs.contains(id),
                      let x = a.boneWorld[id],let y = b.boneWorld[id],
                      zip(x.array,y.array).allSatisfy({ abs($0.0-$0.1) <= 1e-6 }) else { throw Problem.drivenHold }
            }
        }
    }

    struct PlantGroupReport {
        let reports:[ContactReport]
        var missingCount:Int { reports.reduce(0) { $0+$1.missingCount } }
        var maximum:Double { reports.map(\.maxDrift).max() ?? 0 }
        var status:String {
            if reports.contains(where:{ $0.violationCount > 0 }) { return "outside_tolerance" }
            return missingCount > 0 ? "incomplete" : "within_tolerance"
        }
    }

    static func plantGroup(_ tips:[UUID],reference:UUID? = nil,offsets:[Vec2] = [],
                           first:Int,last:Int,tolerance:Double,in p:Project) throws -> PlantGroupReport {
        guard (2...4).contains(tips.count),Set(tips).count == tips.count,
              tips.allSatisfy({ p.bone($0)?.ikChain != nil }) else { throw Problem.selection }
        if let reference {
            guard offsets.count == tips.count,offsets.indices.allSatisfy({ i in
                offsets[i].x.isFinite && offsets[i].y.isFinite &&
                abs(offsets[i].x) <= 1e6 && abs(offsets[i].y) <= 1e6 &&
                !offsets[..<i].contains(offsets[i])
            }) else { throw Problem.selection }
            return PlantGroupReport(reports:try tips.indices.map { i in
                try relativeContact(.boneTail(tips[i]),reference:.layerAnchor(reference,offset:offsets[i]),
                                    first:first,last:last,tolerance:tolerance,in:p).contact
            })
        }
        guard offsets.isEmpty else { throw Problem.selection }
        return PlantGroupReport(reports:try tips.map {
            try contact(.boneTail($0),first:first,last:last,tolerance:tolerance,in:p)
        })
    }

    /// Keep each limb's ORIGINAL first-frame anchor, including limbs
    /// already within tolerance. Publish only if the whole group succeeds.
    static func repairPlantGroup(_ tips:[UUID],reference:UUID? = nil,offsets:[Vec2] = [],
                                 first:Int,last:Int,tolerance:Double,in p:inout Project) throws -> String {
        let before = try plantGroup(tips,reference:reference,offsets:offsets,first:first,last:last,tolerance:tolerance,in:p)
        guard before.missingCount == 0,before.status == "outside_tolerance" else { throw Problem.drivenHold }
        if let id = reference {
            guard let ref = p.layer(id),[.vector,.image].contains(ref.kind),ref.parentID == nil,
                  ref.boundBoneIDs.isEmpty,ref.pathFollow == nil,ref.warpCage == nil,ref.jointPatch == nil,
                  ref.smartChannels?.isEmpty != false,ref.mediaSamples == nil,ref.meshStage == nil
            else { throw Problem.drivenHold }
        }
        var handles = Set<UUID>(),joints = [Set<UUID>](),ancestors = [Set<UUID>]()
        let bones = tips.compactMap { p.bone($0) }
        for tip in bones {
            guard let chain = tip.ikChain,chain.cuts.isEmpty,let id = tip.ikTargetID,
                  handles.insert(id).inserted,let handle = p.bone(id),handle.isIKTarget,
                  handle.parentID == nil,handle.ikTargetID == nil,handle.ikChain == nil,
                  (first...last).allSatisfy({ abs(chain.influence.value(at:p.frameClock.seconds($0))-1) <= 1e-10 }),
                  !p.bones.contains(where:{ $0.id != tip.id && ($0.ikHandles.contains(id) || $0.parentID == id) }),
                  !p.layers.contains(where:{ $0.boundBoneIDs.contains(id) }) else { throw Problem.drivenHold }
            let set = Set(p.ikJoints(for:tip,length:chain.count).map(\.id))
            guard set.count == chain.count else { throw Problem.drivenHold }
            joints.append(set)
            var lineage:Set<UUID> = [tip.id],cursor = tip.parentID
            while let id = cursor,lineage.insert(id).inserted { cursor = p.bone(id)?.parentID }
            ancestors.append(lineage)
        }
        for i in tips.indices {
            for j in tips.indices where i != j {
                guard joints[i].isDisjoint(with:ancestors[j]) else { throw Problem.drivenHold }
            }
        }
        var draft = p
        for i in tips.indices where before.reports[i].violationCount > 0 {
            if Task.isCancelled { throw Problem.drivenHold }
            _ = try repairPlant(tipID:tips[i],referenceID:reference,referenceOffset:reference == nil ? .zero : offsets[i],
                                first:first,last:last,tolerance:tolerance,in:&draft)
        }
        let after = try plantGroup(tips,reference:reference,offsets:offsets,first:first,last:last,tolerance:tolerance,in:draft)
        guard after.status == "within_tolerance",after.missingCount == 0 else { throw Problem.drivenHold }
        try verifyGroupContact(tips,reference:reference,offsets:offsets,first:first,last:last,tolerance:tolerance,before:p,after:draft)
        // Verify isolation even when one or more chains needed no repair.
        var isolated = p
        for id in handles {
            guard let i = isolated.boneIndex(id),let updated = draft.bone(id) else { throw Problem.drivenHold }
            isolated.bones[i].anim.x = updated.anim.x; isolated.bones[i].anim.y = updated.anim.y
        }
        guard isolated == draft else { throw Problem.drivenHold }
        p = draft
        return String(format:"多末端最大接触误差 %.3f → %.3f px，原接触目标及相邻帧复检",before.maximum,after.maximum)
    }

    /// Shared native/Agent witness: compare to the original moving reference
    /// (not a new reference position or a newly sampled contact anchor).
    static func verifyGroupContact(_ tips:[UUID],reference:UUID? = nil,offsets:[Vec2] = [],
                                   first:Int,last:Int,tolerance:Double,before p:Project,after draft:Project) throws {
        let before = try plantGroup(tips,reference:reference,offsets:offsets,first:first,last:last,tolerance:tolerance,in:p)
        let after = try plantGroup(tips,reference:reference,offsets:offsets,first:first,last:last,tolerance:tolerance,in:draft)
        guard before.missingCount == 0,after.status == "within_tolerance",after.missingCount == 0,
              p.duration == draft.duration,p.frameClock.numerator == draft.frameClock.numerator,
              p.frameClock.denominator == draft.frameClock.denominator else { throw Problem.drivenHold }
        let bones = tips.compactMap { p.bone($0) }
        guard bones.count == tips.count else { throw Problem.drivenHold }
        let originalReaders:[(Pose)->Vec2?],newReaders:[(Pose)->Vec2?]
        if let reference {
            originalReaders = try offsets.map { try motionReader(.layerAnchor(reference,offset:$0),in:p) }
            newReaders = try offsets.map { try motionReader(.layerAnchor(reference,offset:$0),in:draft) }
        } else { originalReaders = []; newReaders = [] }
        let clock = p.frameClock,end = clock.seconds(last)
        let guards = (first > 0 ? [clock.seconds(first-1)] : []) +
            (end < p.duration ? [min(clock.seconds(last+1),p.duration)] : [])
        for frame in first...last {
            if Task.isCancelled { throw Problem.drivenHold }
            let time = clock.seconds(frame),pose = Pose.unprojected(project:draft,time:time)
            let old = reference == nil ? nil : Pose.unprojected(project:p,time:time)
            for i in bones.indices {
                let bone = bones[i],target:Vec2
                if let old {
                    guard let original = originalReaders[i](old),let current = newReaders[i](pose),
                          original.distance(to:current) <= 1e-6 else { throw Problem.drivenHold }
                    target = original
                } else { target = before.reports[i].anchor }
                guard !pose.inactiveBoneIDs.contains(bone.id),pose.boneWorld[bone.id] != nil,
                      pose.boneTail(bone).distance(to:target) <= tolerance else { throw Problem.drivenHold }
            }
        }
        for time in guards {
            let old = Pose.unprojected(project:p,time:time),new = Pose.unprojected(project:draft,time:time)
            for bone in bones {
                guard !old.inactiveBoneIDs.contains(bone.id),!new.inactiveBoneIDs.contains(bone.id),
                      old.boneWorld[bone.id] != nil,new.boneWorld[bone.id] != nil,
                      old.boneTail(bone).distance(to:new.boneTail(bone)) <= 1e-6 else { throw Problem.drivenHold }
            }
        }
    }

    struct DualGripReport {
        let left:ContactReport
        let right:ContactReport
        var missingCount:Int { left.missingCount+right.missingCount }
        var status:String {
            if left.violationCount+right.violationCount > 0 { return "outside_tolerance" }
            return missingCount > 0 ? "incomplete" : "within_tolerance"
        }
        var maximum:Double { max(left.maxDrift,right.maxDrift) }
    }

    static func dualGrip(_ firstTip:UUID,_ secondTip:UUID,reference:UUID,firstOffset:Vec2,secondOffset:Vec2,
                         first:Int,last:Int,tolerance:Double,in p:Project) throws -> DualGripReport {
        guard firstTip != secondTip,firstOffset != secondOffset else { throw Problem.duplicate }
        let left = try relativeContact(.boneTail(firstTip),reference:.layerAnchor(reference,offset:firstOffset),
                                       first:first,last:last,tolerance:tolerance,in:p).contact
        let right = try relativeContact(.boneTail(secondTip),reference:.layerAnchor(reference,offset:secondOffset),
                                        first:first,last:last,tolerance:tolerance,in:p).contact
        return DualGripReport(left:left,right:right)
    }

    /// Two disjoint IK chains may share an unedited torso ancestor, but
    /// neither solved joint may be an ancestor of the other tip. All edits
    /// occur on one draft; a failed second chain never publishes the first.
    static func repairDualGrip(_ firstTip:UUID,_ secondTip:UUID,reference:UUID,firstOffset:Vec2,secondOffset:Vec2,
                               first:Int,last:Int,tolerance:Double,in p:inout Project) throws -> String {
        let before = try dualGrip(firstTip,secondTip,reference:reference,firstOffset:firstOffset,secondOffset:secondOffset,
                                  first:first,last:last,tolerance:tolerance,in:p)
        guard before.missingCount == 0,before.status == "outside_tolerance",
              let a = p.bone(firstTip),let b = p.bone(secondTip),let ac = a.ikChain,let bc = b.ikChain,
              let ah = a.ikTargetID,let bh = b.ikTargetID,ah != bh,ac.cuts.isEmpty,bc.cuts.isEmpty,
              let ref = p.layer(reference),[.vector,.image].contains(ref.kind),ref.parentID == nil,
              ref.boundBoneIDs.isEmpty,ref.pathFollow == nil,ref.warpCage == nil,ref.jointPatch == nil,
              ref.smartChannels?.isEmpty != false,ref.mediaSamples == nil,ref.meshStage == nil
        else { throw Problem.drivenHold }
        let aj = Set(p.ikJoints(for:a,length:ac.count).map(\.id))
        let bj = Set(p.ikJoints(for:b,length:bc.count).map(\.id))
        func ancestors(_ bone:Bone) -> Set<UUID> {
            var result:Set<UUID> = [bone.id],cursor = bone.parentID
            while let id = cursor,result.insert(id).inserted { cursor = p.bone(id)?.parentID }
            return result
        }
        guard aj.count == ac.count,bj.count == bc.count,
              aj.isDisjoint(with:ancestors(b)),bj.isDisjoint(with:ancestors(a)) else { throw Problem.drivenHold }
        var draft = p
        if before.left.violationCount > 0 {
            _ = try repairPlant(tipID:firstTip,referenceID:reference,referenceOffset:firstOffset,
                                first:first,last:last,tolerance:tolerance,in:&draft)
        }
        if before.right.violationCount > 0 {
            _ = try repairPlant(tipID:secondTip,referenceID:reference,referenceOffset:secondOffset,
                                first:first,last:last,tolerance:tolerance,in:&draft)
        }
        let after = try dualGrip(firstTip,secondTip,reference:reference,firstOffset:firstOffset,secondOffset:secondOffset,
                                 first:first,last:last,tolerance:tolerance,in:draft)
        guard after.status == "within_tolerance",after.missingCount == 0 else { throw Problem.drivenHold }
        // Verify both endpoints against the original at the exterior guard
        // frames, including the chain that initially required no change.
        let end = p.frameClock.seconds(last),next = p.frameClock.seconds(last+1)
        let guards = (first > 0 ? [p.frameClock.seconds(first-1)] : []) + (end < p.duration ? [min(next,p.duration)] : [])
        for time in guards {
            let old = Pose.unprojected(project:p,time:time),new = Pose.unprojected(project:draft,time:time)
            for bone in [a,b] {
                guard !old.inactiveBoneIDs.contains(bone.id),!new.inactiveBoneIDs.contains(bone.id),
                      old.boneWorld[bone.id] != nil,new.boneWorld[bone.id] != nil,
                      old.boneTail(bone).distance(to:new.boneTail(bone)) <= 1e-6 else { throw Problem.drivenHold }
            }
        }
        p = draft
        return String(format:"双手最大接触误差 %.3f → %.3f px，双链逐帧复检",before.maximum,after.maximum)
    }

    static func summarizeContact(_ samples:[MotionSample],tolerance:Double,referenceAnchor:Vec2? = nil) throws -> ContactReport {
        // Two finite stage positions in ±1e8 may differ by up to 2e8.
        // Treat that as measured separation, not a missing observation.
        let limit = referenceAnchor == nil ? 1e8 : 2e8
        guard (2...121).contains(samples.count),tolerance.isFinite,(0.001...10000).contains(tolerance),
              let first = samples.first,let last = samples.last,let initial = first.position,
              initial.x.isFinite,initial.y.isFinite,abs(initial.x) <= limit,abs(initial.y) <= limit,
              first.frame >= 0,last.frame >= first.frame,last.frame <= Int(Int32.max),
              last.frame-first.frame == samples.count-1 else { throw Problem.range }
        let anchor = referenceAnchor ?? initial
        guard anchor.x.isFinite,anchor.y.isFinite,abs(anchor.x) <= limit,abs(anchor.y) <= limit
        else { throw Problem.range }
        var missing = 0,violations = 0
        var firstMissing:Int?,firstViolation:Int?
        var maxDrift = 0.0,maxFrame = first.frame,maxX = 0.0,maxY = 0.0
        for (i,sample) in samples.enumerated() {
            guard sample.frame == first.frame+i else { throw Problem.range }
            guard let point = sample.position,point.x.isFinite,point.y.isFinite,
                  abs(point.x) <= limit,abs(point.y) <= limit else {
                missing += 1
                if firstMissing == nil { firstMissing = sample.frame }
                continue
            }
            let delta = point-anchor,drift = delta.length
            maxX = max(maxX,abs(delta.x)); maxY = max(maxY,abs(delta.y))
            if drift > maxDrift { maxDrift = drift; maxFrame = sample.frame }
            if drift > tolerance {
                violations += 1
                if firstViolation == nil { firstViolation = sample.frame }
            }
        }
        return ContactReport(first:first.frame,last:last.frame,anchor:anchor,tolerance:tolerance,
                             missingCount:missing,firstMissing:firstMissing,violationCount:violations,
                             firstViolation:firstViolation,maxDrift:maxDrift,maxDriftFrame:maxFrame,
                             maxHorizontal:maxX,maxVertical:maxY)
    }

    /// A cut at F is the edge F-1 -> F. Compare this interval with
    /// F-2 -> F-1 and F -> F+1 on the actual project clock.
    struct TransitionReport {
        let frame:Int
        let missing:[Int]
        let crossing:Double?
        let beforeVelocity:Vec2?
        let crossingVelocity:Vec2?
        let afterVelocity:Vec2?
        let incomingDelta:Double?
        let outgoingDelta:Double?
        let maxCrossing:Double
        let maxVelocityDelta:Double
        var status:String {
            guard missing.isEmpty,let crossing,let incomingDelta,let outgoingDelta else { return "incomplete" }
            return crossing > maxCrossing || max(incomingDelta,outgoingDelta) > maxVelocityDelta
                ? "outside_tolerance" : "within_tolerance"
        }
    }

    static func summarizeTransition(_ samples:[MotionSample],frame:Int,clock:FrameClock,
                                    maxCrossing:Double,maxVelocityDelta:Double) throws -> TransitionReport {
        guard frame >= 2,frame < Int(Int32.max),samples.count == 4,
              samples.map(\.frame) == Array((frame-2)...(frame+1)),
              (0...1e8).contains(maxCrossing),(0...1e10).contains(maxVelocityDelta),
              clock.rate.isFinite,clock.rate > 0 else { throw Problem.range }
        let points = samples.map { sample -> Vec2? in
            guard let p = sample.position,p.x.isFinite,p.y.isFinite,
                  abs(p.x) <= 1e8,abs(p.y) <= 1e8 else { return nil }
            return p
        }
        let missing = zip(samples,points).compactMap { sample,point in point == nil ? sample.frame : nil }
        let dt = clock.seconds(1)
        guard dt.isFinite,dt > 0 else { throw Problem.range }
        func velocity(_ i:Int) -> Vec2? {
            guard let a = points[i],let b = points[i+1] else { return nil }
            let v = (b-a)/dt
            return v.x.isFinite && v.y.isFinite && v.length.isFinite ? v : nil
        }
        let before = velocity(0),cross = velocity(1),after = velocity(2)
        func difference(_ a:Vec2?,_ b:Vec2?) -> Double? {
            guard let a,let b else { return nil }
            let d = a.distance(to:b)
            return d.isFinite ? d : nil
        }
        let distance:Double?
        if let a = points[1],let b = points[2] { distance = a.distance(to:b) }
        else { distance = nil }
        return TransitionReport(frame:frame,missing:missing,crossing:distance,beforeVelocity:before,
            crossingVelocity:cross,afterVelocity:after,incomingDelta:difference(before,cross),
            outgoingDelta:difference(cross,after),maxCrossing:maxCrossing,maxVelocityDelta:maxVelocityDelta)
    }

    static func inspectTransition(_ target:MotionTarget,frame:Int,maxCrossing:Double,maxVelocityDelta:Double,
                                  in p:Project) throws -> TransitionReport {
        guard frame >= 2,frame < Int(Int32.max),p.frameClock.rate.isFinite,p.frameClock.rate > 0,
              p.frameClock.seconds(frame+1) <= p.duration,
              (0...1e8).contains(maxCrossing),(0...1e10).contains(maxVelocityDelta) else { throw Problem.range }
        let read = try motionReader(target,in:p)
        let samples = ((frame-2)...(frame+1)).map { f in
            MotionSample(frame:f,position:read(Pose.unprojected(project:p,time:p.frameClock.seconds(f))))
        }
        return try summarizeTransition(samples,frame:frame,clock:p.frameClock,
            maxCrossing:maxCrossing,maxVelocityDelta:maxVelocityDelta)
    }

    /// Cubic Hermite bridge with endpoint positions and incoming/outgoing
    /// finite-difference tangents expressed in pixels per project frame.
    /// The native repair separately enforces every sampled speed limit.
    static func transitionBridge(_ a:Vec2,_ b:Vec2,incoming:Vec2,outgoing:Vec2,span:Int) throws -> [Vec2] {
        guard (2...120).contains(span),
              [a,b,incoming,outgoing].allSatisfy({ $0.x.isFinite && $0.y.isFinite && abs($0.x) <= 2e8 && abs($0.y) <= 2e8 })
        else { throw Problem.range }
        return (0...span).map { i in
            if i == 0 { return a }
            if i == span { return b }
            let u = Double(i)/Double(span),u2 = u*u,u3 = u2*u
            let h00 = 2*u3-3*u2+1,h10 = u3-2*u2+u
            let h01 = -2*u3+3*u2,h11 = u3-u2
            return a*h00+incoming*(Double(span)*h10)+b*h01+outgoing*(Double(span)*h11)
        }
    }

    struct PlantedTransitionReport {
        let motion:TransitionReport
        let feet:[ContactReport]
        var status:String {
            if motion.status == "incomplete" || feet.contains(where:{ $0.missingCount > 0 }) { return "incomplete" }
            if feet.contains(where:{ $0.status != "within_tolerance" }) { return "contact_failed" }
            return motion.status
        }
    }

    static func inspectPlantedTransition(root:UUID,feet:[UUID],first:Int,last:Int,cut:Int,maxCrossing:Double,
                                        maxVelocityDelta:Double,contactTolerance:Double,in p:Project) throws -> PlantedTransitionReport {
        guard feet.count == 2,Set([root]+feet).count == 3,
              first >= 1,last <= Int(Int32.max)-1,last > first,(2...120).contains(last-first),
              cut > first,cut < last,p.bone(root)?.parentID == nil,
              feet.allSatisfy({ p.bone($0)?.isIKTarget == false }) else { throw Problem.range }
        let motion = try inspectTransition(.boneHead(root),frame:cut,maxCrossing:maxCrossing,maxVelocityDelta:maxVelocityDelta,in:p)
        let contacts = try feet.map { try contact(.boneTail($0),first:first,last:last,tolerance:contactTolerance,in:p) }
        return PlantedTransitionReport(motion:motion,feet:contacts)
    }

    // Allow only the two explicitly declared IK chains, with independent
    // world-space handles. The native solver, not a new FK approximation,
    // must maintain the original contacts throughout the bridge.
    private static func checkTransitionFeet(root:UUID,feet:[UUID],first:Int,last:Int,in p:Project) throws {
        guard feet.count == 2,Set([root]+feet).count == 3 else { throw Problem.range }
        let selected = Set(feet)
        var joints = Set<UUID>(),handles = Set<UUID>()
        var chains = [Set<UUID>](),ancestors = [Set<UUID>]()
        for id in feet {
            guard let tip = p.bone(id),let chain = tip.ikChain,chain.cuts.isEmpty,
                  let handleID = tip.ikTargetID,let handle = p.bone(handleID),
                  handle.isIKTarget,handle.parentID == nil,handle.ikChain == nil,
                  handles.insert(handleID).inserted,
                  (first...last).allSatisfy({ abs(chain.influence.value(at:p.frameClock.seconds($0))-1) <= 1e-10 })
            else { throw Problem.drivenHold }
            let chainIDs = Set(p.ikJoints(for:tip,length:chain.count).map(\.id))
            guard chainIDs.count == chain.count,!chainIDs.contains(root),joints.isDisjoint(with:chainIDs)
            else { throw Problem.drivenHold }
            joints.formUnion(chainIDs)
            var current = tip.parentID,seen:Set<UUID> = [tip.id]
            while let next = current,next != root,seen.insert(next).inserted { current = p.bone(next)?.parentID }
            guard current == root else { throw Problem.drivenHold }
            chains.append(chainIDs)
            ancestors.append(seen)
            guard !p.bones.contains(where:{ $0.id != id && ($0.ikHandles.contains(handleID) || $0.parentID == handleID) }),
                  !p.layers.contains(where:{ $0.boundBoneIDs.contains(handleID) }) else { throw Problem.drivenHold }
        }
        // Disjoint solved joints alone are insufficient: an IK leg
        // must not be parented below a joint controlled by the other leg.
        guard chains[0].isDisjoint(with:ancestors[1]),chains[1].isDisjoint(with:ancestors[0]),
              p.bones.allSatisfy({ selected.contains($0.id) || ($0.ikTargetID == nil && $0.ikChain == nil) })
        else { throw Problem.drivenHold }
        try p.validateIKChains()
    }

    static func repairTransition(root:UUID,first:Int,last:Int,cut:Int,maxCrossing:Double,
                                 maxVelocityDelta:Double,maxShift:Double,feet:[UUID] = [],contactTolerance:Double = 0,
                                 in p:inout Project) throws -> String {
        guard first >= 1,last <= Int(Int32.max)-1,last > first,last-first >= 2,last-first <= 120,
              cut > first,cut < last,p.frameClock.rate.isFinite,p.frameClock.rate > 0,
              p.frameClock.seconds(last+1) <= p.duration,
              (0.001...10000).contains(maxShift),let bone = p.bone(root),let index = p.boneIndex(root),
              bone.parentID == nil,!bone.isIKTarget,bone.ikLocked != true,
              TimelineEditing.canEdit(.bone(root,.x),in:p),TimelineEditing.canEdit(.bone(root,.y),in:p),
              p.linkedSceneList.isEmpty,p.rigSets?.isEmpty != false,p.smartBoneList.isEmpty,
              p.actionInstanceList.allSatisfy({ $0.muted || $0.weight == 0 }),
              !p.bones.contains(where:{ $0.dynamics != nil ||
                  $0.fkFollow != nil || $0.smartChannels?.isEmpty == false || $0.parentCuts?.isEmpty == false })
        else { throw Problem.drivenHold }
        let planted:PlantedTransitionReport?
        if feet.isEmpty {
            guard !p.bones.contains(where:{ $0.ikTargetID != nil || $0.ikChain != nil }) else { throw Problem.drivenHold }
            planted = nil
        } else {
            try checkTransitionFeet(root:root,feet:feet,first:first-1,last:last+1,in:p)
            let witness = try inspectPlantedTransition(root:root,feet:feet,first:first,last:last,cut:cut,
                maxCrossing:maxCrossing,maxVelocityDelta:maxVelocityDelta,contactTolerance:contactTolerance,in:p)
            guard witness.status == "outside_tolerance" else { throw Problem.drivenHold }
            planted = witness
        }
        let before = try inspectTransition(.boneHead(root),frame:cut,maxCrossing:maxCrossing,maxVelocityDelta:maxVelocityDelta,in:p)
        guard before.status == "outside_tolerance" else { throw Problem.unchanged }
        let clock = p.frameClock
        func read(_ project:Project,_ frame:Int) throws -> Vec2 {
            let pose = Pose.unprojected(project:project,time:clock.seconds(frame))
            guard !pose.inactiveBoneIDs.contains(root),pose.boneWorld[root] != nil else { throw Problem.drivenHold }
            let point = pose.boneHead(bone)
            guard point.x.isFinite,point.y.isFinite,abs(point.x) <= 1e8,abs(point.y) <= 1e8 else { throw Problem.range }
            return point
        }
        let original = try ((first-1)...(last+1)).map { try read(p,$0) }
        let span = last-first
        let goal = try transitionBridge(original[1],original[span+1],
            incoming:original[1]-original[0],outgoing:original[span+2]-original[span+1],span:span)
        let times = (first...last).map { clock.seconds($0) }
        let corrections = zip(goal,original.dropFirst().dropLast()).map { $0.0-$0.1 }
        guard corrections.allSatisfy({ $0.length.isFinite && $0.length <= maxShift }) else { throw Problem.range }
        func rewrite(_ track:Track,axis:KeyPath<Vec2,Double>) throws -> Track {
            guard !track.isMuted,!track.isDiscrete,track.modifier == nil,
                  track.keys.allSatisfy({ $0.easing == .linear && $0.motion == nil && $0.curveWindow == nil })
            else { throw Problem.drivenHold }
            let values = zip(times,corrections).map { track.value(at:$0.0)+$0.1[keyPath:axis] }
            guard values.allSatisfy({ $0.isFinite && abs($0) <= 1e6 }) else { throw Problem.range }
            var result = track
            for time in times {
                if result.keys.contains(where:{ $0.time != time && abs($0.time-time) <= 1e-8 }) { throw Problem.order }
                IK.setChainKey(track.value(at:time),at:time,on:&result)
            }
            for i in result.keys.indices where (times[0]...times[span]).contains(result.keys[i].time) {
                let t = result.keys[i].time,right = times.firstIndex(where:{ $0 >= t }) ?? span
                if right == 0 || times[right] == t { result.keys[i].value = values[right] }
                else {
                    let left = right-1,u = (t-times[left])/(times[right]-times[left])
                    result.keys[i].value = values[left]+(values[right]-values[left])*u
                }
            }
            guard result.keys.count <= 65_536 else { throw Problem.selection }
            return result
        }
        var draft = p
        draft.bones[index].anim.x = try rewrite(bone.anim.x,axis:\.x)
        draft.bones[index].anim.y = try rewrite(bone.anim.y,axis:\.y)
        // The norm of a linear difference is convex on each interval.
        // Check the union of old/new XY knots, not only integer frames:
        // a narrow authored subframe spike must not evade the shift cap.
        let newX = draft.bones[index].anim.x,newY = draft.bones[index].anim.y
        let knots = Set([bone.anim.x,bone.anim.y,newX,newY].flatMap { $0.keys.map(\.time) })
        for t in knots where (times[0]...times[span]).contains(t) {
            let delta = Vec2(newX.value(at:t)-bone.anim.x.value(at:t),newY.value(at:t)-bone.anim.y.value(at:t))
            guard delta.length.isFinite,delta.length <= maxShift+1e-6 else { throw Problem.range }
        }
        try ProjectFile.validate(draft)
        let actual = try ((first-1)...(last+1)).map { try read(draft,$0) }
        for i in 0...span {
            guard actual[i+1].distance(to:goal[i]) <= 1e-6,
                  actual[i+1].distance(to:original[i+1]) <= maxShift+1e-6 else { throw Problem.drivenHold }
        }
        guard actual[0].distance(to:original[0]) <= 1e-6,
              actual[span+2].distance(to:original[span+2]) <= 1e-6 else { throw Problem.drivenHold }
        // Check ALL affected intervals and interior velocity changes, not
        // merely the named cut. Four-frame witnesses also include both guards.
        let samples = actual.enumerated().map { MotionSample(frame:first-1+$0.offset,position:$0.element) }
        for f in (first+1)...last {
            let i = f-first-1
            let report = try summarizeTransition(Array(samples[i...i+3]),frame:f,clock:clock,
                maxCrossing:maxCrossing,maxVelocityDelta:maxVelocityDelta)
            guard report.status == "within_tolerance" else { throw Problem.drivenHold }
        }
        let after = try inspectTransition(.boneHead(root),frame:cut,maxCrossing:maxCrossing,maxVelocityDelta:maxVelocityDelta,in:draft)
        guard after.status == "within_tolerance" else { throw Problem.drivenHold }
        if let planted {
            try draft.validateIKChains()
            let checked = try inspectPlantedTransition(root:root,feet:feet,first:first,last:last,cut:cut,
                maxCrossing:maxCrossing,maxVelocityDelta:maxVelocityDelta,contactTolerance:contactTolerance,in:draft)
            guard checked.status == "within_tolerance" else { throw Problem.drivenHold }
            for (old,new) in zip(planted.feet,checked.feet) {
                guard new.maxDrift+new.anchor.distance(to:old.anchor) <= contactTolerance else { throw Problem.drivenHold }
            }
            // At both guards preserve actual foot endpoints, not just the
            // root pose. At every inner frame compare to the original pose.
            let readers = try feet.map { try motionReader(.boneTail($0),in:p) }
            for f in (first-1)...(last+1) {
                let time = clock.seconds(f)
                let old = Pose.unprojected(project:p,time:time),new = Pose.unprojected(project:draft,time:time)
                let limit = f == first-1 || f == last+1 ? 1e-6 : contactTolerance
                for read in readers {
                    guard let a = read(old),let b = read(new),a.distance(to:b) <= limit else { throw Problem.drivenHold }
                }
            }
        }
        p = draft
        return String(format:"根骨衔接跨帧位移 %.3f → %.3f px；全区间速度变化已复检",before.crossing ?? 0,after.crossing ?? 0)
            + (planted == nil ? "" : "；双脚原接触及相邻帧已复检")
    }

    // Evaluated local rotation deltas in degrees, not wrapped world yaw.
    // Never collapse a deliberate authored multi-turn rotation modulo 360.
    struct RotationTransitionReport {
        let reports:[TransitionReport]
        var status:String {
            if reports.contains(where:{ $0.status == "incomplete" }) { return "incomplete" }
            return reports.contains(where:{ $0.status == "outside_tolerance" }) ? "outside_tolerance" : "within_tolerance"
        }
        var maxStep:Double { reports.compactMap(\.crossing).max() ?? 0 }
        var maxDelta:Double { reports.flatMap { [$0.incomingDelta,$0.outgoingDelta].compactMap { $0 } }.max() ?? 0 }
    }

    private static func rotationSamples(_ ids:[UUID],first:Int,last:Int,in p:Project) throws -> [[MotionSample]] {
        guard (2...16).contains(ids.count),Set(ids).count == ids.count,
              ids.allSatisfy({ p.bone($0)?.isIKTarget == false }),
              first >= 0,last > first,last <= Int(Int32.max),last-first <= 122,
              p.frameClock.rate.isFinite,p.frameClock.rate > 0,p.frameClock.seconds(last) <= p.duration
        else { throw Problem.range }
        let selected = Set(ids)
        var result = Array(repeating:[MotionSample](),count:ids.count)
        for f in first...last {
            try Task.checkCancellation()
            let pose = Pose.curveEvaluation(project:p,time:p.frameClock.seconds(f),bones:selected,layers:[])
            for (i,id) in ids.enumerated() {
                let angle = pose.curveBoneValues[id]?[.rotation]
                let point:Vec2?
                if !pose.inactiveBoneIDs.contains(id),let angle,angle.isFinite,abs(angle) <= 1e7 {
                    point = Vec2(angle,0)
                } else { point = nil }
                result[i].append(.init(frame:f,position:point))
            }
        }
        return result
    }

    static func inspectRotationTransition(_ ids:[UUID],frame:Int,maxStep:Double,maxDelta:Double,
                                          in p:Project) throws -> RotationTransitionReport {
        guard frame >= 2,frame < Int(Int32.max),(0...3600).contains(maxStep),(0...1e6).contains(maxDelta)
        else { throw Problem.range }
        let samples = try rotationSamples(ids,first:frame-2,last:frame+1,in:p)
        return RotationTransitionReport(reports:try samples.map {
            try summarizeTransition($0,frame:frame,clock:p.frameClock,maxCrossing:maxStep,maxVelocityDelta:maxDelta)
        })
    }

    static func repairRotationTransition(_ ids:[UUID],first:Int,last:Int,cut:Int,maxStep:Double,
                                         maxDelta:Double,maxShift:Double,in p:inout Project) throws -> String {
        guard first >= 1,last <= Int(Int32.max)-1,last > first,(2...120).contains(last-first),
              cut > first,cut < last,(0.001...3600).contains(maxShift),
              p.linkedSceneList.isEmpty,p.rigSets?.isEmpty != false,p.smartBoneList.isEmpty,
              p.actionInstanceList.allSatisfy({ $0.muted || $0.weight == 0 }),
              !p.bones.contains(where:{ $0.ikTargetID != nil || $0.ikChain != nil || $0.dynamics != nil ||
                  $0.fkFollow != nil || $0.smartChannels?.isEmpty == false || $0.parentCuts?.isEmpty == false })
        else { throw Problem.drivenHold }
        let before = try inspectRotationTransition(ids,frame:cut,maxStep:maxStep,maxDelta:maxDelta,in:p)
        guard before.status == "outside_tolerance" else { throw Problem.unchanged }
        let samples = try rotationSamples(ids,first:first-1,last:last+1,in:p)
        let clock = p.frameClock,span = last-first,times = (first...last).map { clock.seconds($0) }
        var draft = p
        var goals = [[Vec2]]()
        for (i,id) in ids.enumerated() {
            guard let bone = p.bone(id),let index = p.boneIndex(id),bone.ikLocked != true,
                  TimelineEditing.canEdit(.bone(id,.rotation),in:p) else { throw Problem.drivenHold }
            let track = bone.anim.rotation
            guard !track.isMuted,!track.isDiscrete,track.modifier == nil,
                  track.keys.allSatisfy({ $0.easing == .linear && $0.motion == nil && $0.curveWindow == nil })
            else { throw Problem.drivenHold }
            let original = samples[i].compactMap(\.position)
            guard original.count == span+3 else { throw Problem.drivenHold }
            // Reject clamping or setup fallback: the rewrite must address
            // exactly the same evaluated scalar as the measurement.
            for j in original.indices {
                guard abs(track.value(at:clock.seconds(first-1+j))-original[j].x) <= 1e-6 else { throw Problem.drivenHold }
            }
            let goal = try transitionBridge(original[1],original[span+1],incoming:original[1]-original[0],
                outgoing:original[span+2]-original[span+1],span:span)
            goals.append(goal)
            guard goal.allSatisfy({ abs($0.x) <= 1e7 && abs((bone.constraints?.clamp($0.x) ?? $0.x)-$0.x) <= 1e-6 })
            else { throw Problem.drivenHold }
            var next = track
            // Leave a completely unchanged track untouched, including IDs.
            if zip(goal,original.dropFirst().dropLast()).allSatisfy({ abs($0.0.x-$0.1.x) <= 1e-9 }) &&
                !track.keys.contains(where:{ $0.time > times[0] && $0.time < times[span] }) { continue }
            for time in times {
                if next.keys.contains(where:{ $0.time != time && abs($0.time-time) <= 1e-8 }) { throw Problem.order }
                IK.setChainKey(track.value(at:time),at:time,on:&next)
            }
            for j in next.keys.indices where (times[0]...times[span]).contains(next.keys[j].time) {
                let t = next.keys[j].time,right = times.firstIndex(where:{ $0 >= t }) ?? span
                if right == 0 || times[right] == t { next.keys[j].value = goal[right].x }
                else {
                    let left = right-1,u = (t-times[left])/(times[right]-times[left])
                    next.keys[j].value = goal[left].x+(goal[right].x-goal[left].x)*u
                }
            }
            guard next.keys.count <= 65_536 else { throw Problem.selection }
            let knots = Set(track.keys.map(\.time)+next.keys.map(\.time))
            for t in knots where (times[0]...times[span]).contains(t) {
                guard abs(next.value(at:t)-track.value(at:t)) <= maxShift+1e-6 else { throw Problem.range }
            }
            draft.bones[index].anim.rotation = next
        }
        try ProjectFile.validate(draft)
        let after = try rotationSamples(ids,first:first-1,last:last+1,in:draft)
        for i in ids.indices {
            let old = samples[i].compactMap(\.position),actual = after[i].compactMap(\.position)
            guard actual.count == span+3,old.count == span+3,
                  actual[0].distance(to:old[0]) <= 1e-6,
                  actual[span+2].distance(to:old[span+2]) <= 1e-6 else { throw Problem.drivenHold }
            for j in 0...span {
                guard actual[j+1].distance(to:goals[i][j]) <= 1e-6,
                      actual[j+1].distance(to:old[j+1]) <= maxShift+1e-6 else { throw Problem.drivenHold }
            }
            for f in (first+1)...last {
                let j = f-first-1
                let report = try summarizeTransition(Array(after[i][j...j+3]),frame:f,clock:clock,
                    maxCrossing:maxStep,maxVelocityDelta:maxDelta)
                guard report.status == "within_tolerance" else { throw Problem.drivenHold }
            }
        }
        let checked = try inspectRotationTransition(ids,frame:cut,maxStep:maxStep,maxDelta:maxDelta,in:draft)
        guard checked.status == "within_tolerance",draft != p else { throw Problem.drivenHold }
        p = draft
        return String(format:"%d 条 FK 旋转轨 · 接缝最大角步 %.3f → %.3f°；全区间复检",ids.count,before.maxStep,checked.maxStep)
    }

    static func summarizeMotion(_ samples:[MotionSample],clock:FrameClock,scope:String) -> MotionReport {
        var distance = 0.0, intervals = 0
        var speed:Double?,speedFrame:Int?,acceleration:Double?,accelerationFrame:Int?
        var previous:(velocity:Vec2,midpoint:Double)?
        for (a,b) in zip(samples,samples.dropFirst()) {
            guard let x = a.position,let y = b.position,b.frame > a.frame else {
                previous = nil; continue // never bridge an inactive or unknown sample
            }
            let dt = clock.seconds(b.frame-a.frame)
            guard dt.isFinite,dt > 0 else { previous = nil; continue }
            let delta = y-x,velocity = delta * (1/dt)
            let magnitude = velocity.length
            guard magnitude.isFinite else { previous = nil; continue }
            intervals += 1; distance += delta.length
            if speed == nil || magnitude > speed! { speed = magnitude; speedFrame = b.frame }
            let midpoint = clock.seconds(a.frame)+dt*0.5
            if let prior = previous,midpoint > prior.midpoint {
                let change = (velocity-prior.velocity).length/(midpoint-prior.midpoint)
                if change.isFinite,acceleration == nil || change > acceleration! {
                    acceleration = change; accelerationFrame = b.frame
                }
            }
            previous = (velocity,midpoint)
        }
        return MotionReport(samples:samples,scope:scope,distance:distance,peakSpeed:speed,peakSpeedFrame:speedFrame,
                            peakAcceleration:acceleration,peakAccelerationFrame:accelerationFrame,intervals:intervals)
    }

    static func inspect(_ p: Project, at time: Double) -> String {
        guard time.isFinite, time >= 0, time <= p.duration else { return "" }
        func label(_ name: String) -> String {
            guard !name.contains("/"), !name.contains("\\"), name.rangeOfCharacter(from: .controlCharacters) == nil else { return "〈隐藏名称〉" }
            return String(name.prefix(80))
        }
        let channels = available(p)
        let lookup = Dictionary(channels.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let groups = p.curveGroups ?? []
        var lines = ["curve_group · \(groups.count) 组 · \(channels.count) 轨 · authored @ \(time)s"]
        var inspect = [TimelineChannel](), added = Set<TimelineChannel>()
        for group in groups.prefix(12) {
            let members = group.rows.map { item -> String in
                guard let row = lookup[item.id] else { return "missing" }
                if added.insert(row).inserted { inspect.append(row) }
                return label(external(row, in: p)) + "#\(item.color):\(item.keys.count)选帧"
            }
            lines.append("curve_group \(label(group.name)) \(group.scale.rawValue) = " + members.joined(separator: ","))
        }
        for row in channels where inspect.count < 24 {
            if added.insert(row).inserted { inspect.append(row) }
        }
        for row in inspect.prefix(24) {
            guard var track = row.track(in: p) else { continue }
            let modifiers = (track.isMuted ? " muted" : "") + (track.modifier != nil ? " modified" : "")
            track.modifier = nil; track.muted = nil
            let keys = track.keys.prefix(8).map { k -> String in
                let handles = k.easing == .bezier ? [k.cp1,k.cp2].compactMap { $0 }.map { "(\($0.x),\($0.y))" }.joined() : ""
                let base = k.motion?.mode == .stagger || k.motion?.isRebound == true ? " · " + k.easing.rawValue : ""
                return "\(k.time):\(k.value) " + (k.motion?.label(at:k.time) ?? k.easing.rawValue) + base + handles
            }
            let visibility = editable(row, in: p) ? "" : " read-only"
            lines.append("\(label(external(row, in: p)))\(modifiers)\(visibility) v=\(track.value(at: time)) keys=\(track.keys.count) [\(keys.joined(separator: ","))]")
        }
        return String(lines.joined(separator: "\n").prefix(8192))
    }
}
