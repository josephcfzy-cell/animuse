import Foundation

enum CameraProperty: String, CaseIterable {
    case x, y, zoom, focus
    case yaw, pitch, roll, orbitYaw, orbitPitch, dolly, fov

    var optical: Camera3DEdit.Channel? { Camera3DEdit.Channel(rawValue: rawValue) }
    var title: String {
        switch self {
        case .x: return "X"
        case .y: return "Y"
        case .zoom: return "变焦"
        case .focus: return "对焦 Z"
        default: return optical?.title ?? rawValue
        }
    }

    func track(in p: Project) -> Track? {
        switch self {
        case .x: return p.camera.x
        case .y: return p.camera.y
        case .zoom: return p.camera.zoom
        case .focus: return p.camera.multiplane?.enabled == true ? p.camera.multiplane?.focus : nil
        default:
            guard p.isPerspectiveCamera, let optical else { return nil }
            return p.camera.multiplane?.camera3D?.track(optical)
        }
    }

    /// Editing a selection left over from an undo must never re-enable a lens.
    func edit(in p: inout Project, _ body: (inout Track) -> Void) {
        switch self {
        case .x: body(&p.camera.x)
        case .y: body(&p.camera.y)
        case .zoom: body(&p.camera.zoom)
        case .focus:
            guard var lens = p.camera.multiplane, lens.enabled else { return }
            body(&lens.focus)
            p.camera.multiplane = lens
        default:
            guard p.isPerspectiveCamera, let optical, var rig = p.camera.multiplane?.camera3D else { return }
            body(&rig[keyPath: optical.path])
            p.camera.multiplane?.camera3D = rig
        }
    }
}

enum TimelineChannel: Hashable, Identifiable {
    case bone(UUID, BoneProperty), layer(UUID, LayerProperty), switchLayer(UUID), camera(CameraProperty)

    var id: String {
        switch self {
        case .bone(let id, let p): return "b-\(id)-\(p.rawValue)"
        case .layer(let id, let p): return "l-\(id)-\(p.rawValue)"
        case .switchLayer(let id): return "s-\(id)"
        case .camera(let p): return "camera-\(p.rawValue)"
        }
    }

    func track(in p: Project) -> Track? {
        switch self {
        case .bone(let id, let prop): return p.bone(id)?.anim[prop]
        case .layer(let id, let prop): return p.layer(id)?.anim[prop]
        case .switchLayer(let id): return p.layer(id)?.anim.switchIndex
        case .camera(let prop): return prop.track(in: p)
        }
    }

    func edit(in p: inout Project, _ body: (inout Track) -> Void) {
        switch self {
        case .bone(let id, let prop):
            if let i = p.boneIndex(id) { body(&p.bones[i].anim[prop]) }
        case .layer(let id, let prop):
            if let i = p.layerIndex(id) { body(&p.layers[i].anim[prop]) }
        case .switchLayer(let id):
            if let i = p.layerIndex(id) { body(&p.layers[i].anim.switchIndex) }
        case .camera(let prop): prop.edit(in: &p, body)
        }
    }
}

struct TimelineKey: Hashable {
    let row: TimelineChannel
    let keyID: UUID
}

enum TimelineEditing {
    enum FreezeScope: Hashable {
        case allBones, bone(UUID), layer(UUID), camera
    }
    struct Snapshot {
        var selection = Set<TimelineKey>()
        var inserted = 0
        var skipped = 0
    }

    /// Do not overwrite adjacent keys (in particular 60 Hz or sub-frame cut keys).
    static let epsilon = 1e-8

    /// Insert editable transform keys, not a bake of a pose after constraints.
    /// Protect live Smart Bone / IK outputs and procedural channels.
    @discardableResult
    static func freeze(_ scope: FreezeScope, at time: Double, in project: inout Project,
                       limitingBonesTo rows: Set<TimelineChannel>? = nil) -> Snapshot {
        var result = Snapshot()
        guard time.isFinite, time >= 0, time <= project.duration, time < 1_000_000 else { return result }
        var protected = Set<TimelineChannel>()
        for smart in project.smartBoneList where smart.enabled {
            for t in smart.targets {
                let id = t.targetID
                switch t.kind {
                case .boneRotation: protected.insert(.bone(id, .rotation))
                case .layerX: protected.insert(.layer(id, .x))
                case .layerY: protected.insert(.layer(id, .y))
                case .layerScale: protected.formUnion([.layer(id, .scaleX), .layer(id, .scaleY)])
                case .layerOpacity: protected.insert(.layer(id, .opacity))
                case .layerSwitch: break // switches are discrete, not part of the transform.
                }
            }
        }
        for b in project.bones where b.ikTargetID != nil {
            let joints = project.ikJoints(for: b, length: b.ikChain?.count ?? 2)
            for joint in joints where joint.ikLocked != true {
                protected.insert(.bone(joint.id, .rotation))
            }
            if joints.isEmpty && b.ikLocked != true { protected.insert(.bone(b.id, .rotation)) }
        }

        func capture(_ row: TimelineChannel, _ track: inout Track, fallback: Double? = nil) {
            if let rows, !rows.contains(row) { return }
            guard !track.isDiscrete, !track.isMuted, track.modifier == nil, !protected.contains(row) else {
                result.skipped += 1; return
            }
            if let existing = track.key(at: time, tolerance: epsilon) {
                result.selection.insert(TimelineKey(row: row, keyID: existing.id))
                return
            }
            // A pose key would change live neighbor tangents, truncate noise or
            // cut a historical source. Never promise a shape-preserving split.
            guard !track.keys.contains(where: { $0.motion != nil }) else { result.skipped += 1; return }
            let value = fallback ?? track.value(at: time)
            guard value.isFinite else { result.skipped += 1; return }
            var key = Keyframe(time: time, value: value, easing: .linear)
            let i = track.keys.firstIndex(where: { $0.time > time }) ?? track.keys.count
            if i > 0 && i < track.keys.count {
                let left = track.keys[i - 1], right = track.keys[i]
                if left.easing == .segmentStep && left.curveWindow == nil {
                    // At an interior point the value is unchanged. Both
                    // outgoing segments stay stepped without a curve slice.
                    key.easing = .segmentStep
                } else if left.easing != .linear {
                    let range = left.curveWindow ?? Vec2(0, 1)
                    let fraction = (time - left.time) / (right.time - left.time)
                    let split = range.x + fraction * (range.y - range.x)
                    let mid = left.baseCurve(split)
                    // A normalized segment whose end values coincide cannot
                    // represent an interior overshoot. Never silently flatten it.
                    guard range.x >= 0, range.y <= 1, range.x < split, split < range.y,
                          abs(mid - left.baseCurve(range.x)) > 1e-9,
                          abs(left.baseCurve(range.y) - mid) > 1e-9 else {
                        result.skipped += 1; return
                    }
                    key.easing = left.easing
                    key.cp1 = left.cp1; key.cp2 = left.cp2
                    key.curveWindow = Vec2(split, range.y)
                    track.keys[i - 1].curveWindow = Vec2(range.x, split)
                }
            }
            track.keys.insert(key, at: i)
            result.selection.insert(TimelineKey(row: row, keyID: key.id))
            result.inserted += 1
        }

        switch scope {
        case .allBones, .bone:
            for i in project.bones.indices {
                let id = project.bones[i].id
                if case .bone(let only) = scope, id != only { continue }
                if let rows, !BoneProperty.allCases.contains(where: { rows.contains(.bone(id,$0)) }) { continue }
                guard canEdit(.bone(id,.rotation),in:project) else {
                    result.skipped += BoneProperty.allCases.count; continue
                }
                for prop in BoneProperty.allCases {
                    if let rows, !rows.contains(.bone(id,prop)) { continue }
                    // The pose evaluator uses neutral rotation for unkeyed bones.
                    let rest: Double? = prop == .rotation && project.bones[i].anim.rotation.isEmpty ? 0 : nil
                    capture(.bone(id, prop), &project.bones[i].anim[prop], fallback: rest)
                }
            }
        case .layer(let id):
            guard let i = project.layerIndex(id) else { return result }
            guard canEdit(.layer(id,.x),in:project) else {
                result.skipped += LayerProperty.allCases.count; return result
            }
            for prop in LayerProperty.allCases {
                let fallback: Double?
                if !project.layers[i].anim[prop].isEmpty || prop == .rotation { fallback = nil }
                else { fallback = prop == .x || prop == .y ? 0 : 1 }
                capture(.layer(id, prop), &project.layers[i].anim[prop], fallback: fallback)
            }
        case .camera:
            // Pose uses the canvas centre (not track defaults) until X or Y is keyed.
            let centered = project.camera.x.isEmpty && project.camera.y.isEmpty
            let x = centered ? project.canvasWidth * 0.5 : nil
            let y = centered ? project.canvasHeight * 0.5 : nil
            if centered && (project.camera.x.modifier != nil || project.camera.y.modifier != nil ||
                            project.camera.x.isDiscrete || project.camera.y.isDiscrete) {
                result.skipped += 2 // never activate only one axis on a centered camera
            } else {
                // Removing only one of the new axis keys must not send the
                // camera to the canvas edge while the other axis is active.
                if let x, let y {
                    project.camera.x.defaultValue = x
                    project.camera.y.defaultValue = y
                }
                capture(.camera(.x), &project.camera.x, fallback: x)
                capture(.camera(.y), &project.camera.y, fallback: y)
            }
            capture(.camera(.zoom), &project.camera.zoom)
            if var lens = project.camera.multiplane, lens.enabled {
                capture(.camera(.focus), &lens.focus)
                if var rig = lens.camera3D, rig.enabled {
                    var budget = 32_768 - Camera3DEdit.Channel.allCases.reduce(0) { $0 + rig.track($1).keys.count }
                    for axis in Camera3DEdit.Channel.allCases {
                        guard let prop = CameraProperty(rawValue: axis.rawValue) else { continue }
                        let track = rig.track(axis)
                        // An overshooting ease may have an unrepresentable value.
                        // Don't change the shape or create an invalid document.
                        guard axis.range.contains(track.value(at: time)),
                              budget > 0 || track.key(at: time, tolerance: epsilon) != nil else {
                            result.skipped += 1; continue
                        }
                        let n = result.inserted
                        capture(.camera(prop), &rig[keyPath: axis.path])
                        budget -= result.inserted - n
                    }
                    lens.camera3D = rig
                }
                project.camera.multiplane = lens
            }
        }
        return result
    }

    static func validSelection(_ selected: Set<TimelineKey>, in project: Project) -> Set<TimelineKey> {
        var live = Set<TimelineKey>()
        for (row, refs) in Dictionary(grouping: selected, by: \.row) {
            guard let track = row.track(in: project) else { continue }
            let wanted = Set(refs.map(\.keyID))
            for key in track.keys where wanted.contains(key.id) {
                live.insert(TimelineKey(row: row, keyID: key.id))
            }
        }
        return live
    }
}

extension TimelineEditing {
    enum Filter: String, CaseIterable {
        case all = "全部", focused = "选中对象", bones = "骨骼", layers = "图层", camera = "相机"
    }

    static func channels(in project: Project, filter: Filter = .all,
                         boneID: UUID? = nil, layerID: UUID? = nil) -> [TimelineChannel] {
        var result: [TimelineChannel] = []
        if filter == .all || filter == .bones || filter == .focused {
            for b in project.orderedBones where filter != .focused || b.id == boneID {
                for prop in BoneProperty.allCases where !b.anim[prop].isEmpty || (b.id == boneID && prop == .rotation) {
                    result.append(.bone(b.id, prop))
                }
            }
        }
        if filter == .all || filter == .layers || filter == .focused {
            let placed = Set(project.actionInstanceList.map(\.clipID))
            let driven = Set(project.actionList.lazy.filter { placed.contains($0.id) }.flatMap {
                $0.layers.compactMap { $0.value.switchIndex.isEmpty ? nil : $0.key }
            })
            for l in project.layers where filter != .focused || l.id == layerID {
                for prop in LayerProperty.allCases where !l.anim[prop].isEmpty {
                    result.append(.layer(l.id, prop))
                }
                if l.kind == .switchLayer && (!l.anim.switchIndex.isEmpty || l.anim.switchIndex.isMuted || driven.contains(l.id)) {
                    result.append(.switchLayer(l.id))
                }
            }
        }
        if filter == .all || filter == .camera {
            for prop in CameraProperty.allCases {
                guard let track = prop.track(in: project), filter == .camera || !track.isEmpty else { continue }
                result.append(.camera(prop))
            }
        }
        return result
    }

    /// Navigate authored times rather than rounding to frames and missing closely
    /// spaced keys at cuts. Keys at the exact playhead never trap navigation.
    static func adjacentTime(in project: Project, rows: [TimelineChannel], at time: Double, forward: Bool) -> Double? {
        guard time.isFinite else { return nil }
        var target: Double?
        for row in rows {
            guard let track = row.track(in: project) else { continue }
            if forward {
                if let k = track.keys.first(where: { $0.time > time + epsilon && $0.time <= project.duration }) {
                    target = min(target ?? k.time, k.time)
                }
            } else if let k = track.keys.last(where: { $0.time < time - epsilon && $0.time >= 0 && $0.time <= project.duration }) {
                target = max(target ?? k.time, k.time)
            }
        }
        return target
    }

    /// A presentation index only. Retain the row identity even when copied
    /// channels share key UUIDs. Do not round to the nearest display frame.
    struct MergedColumn {
        let time:Double
        var keys:Set<TimelineKey>
    }
    static func mergedColumns(in project:Project, rows:[TimelineChannel]) -> [MergedColumn] {
        var events = [(Double,TimelineKey)]()
        for row in Set(rows) {
            guard let track = row.track(in:project) else { continue }
            for key in track.keys where key.time.isFinite {
                events.append((key.time,TimelineKey(row:row,keyID:key.id)))
            }
        }
        events.sort { $0.0 < $1.0 }
        var columns = [MergedColumn]()
        for (time,ref) in events {
            if let last = columns.last?.time, time - last <= epsilon {
                columns[columns.count-1].keys.insert(ref)
            } else {
                columns.append(.init(time:time,keys:[ref]))
            }
        }
        return columns
    }

    static func column(in project: Project, rows: [TimelineChannel], at time: Double) -> Set<TimelineKey> {
        var keys = Set<TimelineKey>()
        for row in rows {
            if let k = row.track(in: project)?.key(at: time, tolerance: epsilon) {
                keys.insert(TimelineKey(row: row, keyID: k.id))
            }
        }
        return keys
    }

    enum MoveResult: Equatable {
        case moved, unchanged, collision, outside, missing, protectedKey
    }

    static func celTrack(_ row: TimelineChannel, in project: Project) -> Bool {
        if case .switchLayer(let id) = row, let layer = project.layer(id) {
            return CelExposure.isTrack(layer)
        }
        return false
    }

    static func protectsFirstExposure(_ ref: TimelineKey, in project: Project) -> Bool {
        guard celTrack(ref.row, in: project), let key = ref.row.track(in: project)?.keys.first(where: { $0.id == ref.keyID }) else { return false }
        return abs(key.time) <= epsilon
    }

    /// Move every selected key by exactly the same delta. Validate every track
    /// before committing any change. It is legal to land on a vacated key, never
    /// to erase an unselected key or collapse a group against a boundary.
    static func move(_ selected: Set<TimelineKey>, by delta: Double, in project: inout Project) -> MoveResult {
        guard !selected.isEmpty, delta.isFinite, abs(delta) > epsilon else { return .unchanged }
        guard !selected.contains(where: { protectsFirstExposure($0, in: project) }) else { return .protectedKey }
        let groups = Dictionary(grouping: selected, by: \.row)
        var updates: [TimelineChannel: Track] = [:]
        for (row, refs) in groups {
            guard canEdit(row,in:project), var track = row.track(in: project) else { return .missing }
            let ids = Set(refs.map(\.keyID))
            var count = 0
            for i in track.keys.indices where ids.contains(track.keys[i].id) {
                let t = track.keys[i].time + delta
                guard t.isFinite, t >= -epsilon, t <= project.duration + epsilon else { return .outside }
                if celTrack(row, in: project) {
                    guard let frame = try? CelExposure.frameTime(t, in: project), abs(frame - t) <= epsilon,
                          frame > epsilon else { return .protectedKey }
                    // Exposure identity is an integer frame. Using t after
                    // checking it can leave a cut one floating-point ULP late.
                    track.keys[i].time = frame
                } else {
                    // Keep frame-accurate holds from slipping a frame if the
                    // sum was a single ULP past a 1001-denominator boundary.
                    if let frame = Int(exactly:(t * project.frameRate).rounded()),
                       abs(project.frameClock.seconds(frame)-t) <= max(t.ulp * 8,1e-13) {
                        track.keys[i].time = max(0,min(project.duration,project.frameClock.seconds(frame)))
                    } else { track.keys[i].time = max(0, min(project.duration, t)) }
                }
                count += 1
            }
            guard count == refs.count else { return .missing }
            track.keys.sort { $0.time < $1.time }
            for (previous, current) in zip(track.keys, track.keys.dropFirst())
                where abs(current.time - previous.time) <= epsilon &&
                    (ids.contains(previous.id) || ids.contains(current.id)) {
                return .collision
            }
            updates[row] = track
        }
        for (row, track) in updates { row.edit(in: &project) { $0 = track } }
        return .moved
    }
}

extension TimelineChannel {
    /// Numeric editor bounds are intentionally wider than the canvas sliders:
    /// camera keys use absolute pixels and scale can flip a character.
    var valueRange: ClosedRange<Double> {
        switch self {
        case .camera(.zoom): return 0.01...100
        case .camera(.focus): return MultiplaneCamera.range
        case .camera(let p): return p.optical?.range ?? -1_000_000...1_000_000
        case .layer(_, .opacity): return 0...1
        case .bone(_, .scaleX), .bone(_, .scaleY), .layer(_, .scaleX), .layer(_, .scaleY): return -100...100
        case .bone(_, .rotation), .layer(_, .rotation): return -36_000...36_000
        default: return -1_000_000...1_000_000
        }
    }
}

/// Local, bounded graph inspector. A long camera track does not have to be
/// resampled in full on every touch. Render the two adjoining segments only.
struct TimelineGraphDraft: Identifiable {
    let id = UUID()
    let ref: TimelineKey
    let original: Keyframe
    let title: String
    let track: Track
    // Draw only the adjoining dots but sample from the full authored source
    // if removing a neighbor or an earlier cycle would change the preview.
    private let motionSource: Track?
    let times: ClosedRange<Double>
    let values: ClosedRange<Double>

    init(ref: TimelineKey, original: Keyframe, track source: Track, title: String, fps: Int, frameRate: Double? = nil) {
        self.ref = ref; self.original = original; self.title = title
        let index = source.keys.firstIndex(where: { $0.id == original.id }) ?? 0
        var local = Track(defaultValue: source.defaultValue)
        local.keys = Array(source.keys.dropFirst(max(0, index - 1)).prefix(index > 0 ? 3 : 2))
        if local.keys.isEmpty { local.keys = [original] }
        self.track = local
        if source.keys.contains(where:{ $0.motion != nil }) {
            var live = source
            live.modifier = nil; live.muted = nil
            motionSource = live
        } else { motionSource = nil }
        let step = 1 / max(1,frameRate ?? Double(fps))
        let low = local.keys.first?.time ?? original.time
        let high = local.keys.last?.time ?? original.time
        let window = max(0, low - step)...max(low + step, high + step)
        times = window
        let points = Self.sample(motionSource ?? local, times: window).map(\.y) + local.keys.map(\.value)
        let minimum = points.min() ?? original.value, maximum = points.max() ?? original.value
        let padding = max(max(abs(original.value) * 0.1, 0.25), (maximum - minimum) * 0.16)
        values = (minimum - padding)...(maximum + padding)
    }

    static func sample(_ track: Track, times: ClosedRange<Double>) -> [Vec2] {
        (0...120).map { i in
            let t = times.lowerBound + Double(i) / 120 * (times.upperBound - times.lowerBound)
            return Vec2(t, track.value(at: t))
        }
    }

    func points(value: Double) -> [Vec2] {
        var copy = motionSource ?? track
        copy.update(id: ref.keyID, value: value)
        return Self.sample(copy, times: times)
    }

    func parse(_ raw: String) -> Double? {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(token), value.isFinite, ref.row.valueRange.contains(value) else { return nil }
        return value
    }
}


extension TimelineEditing {
    enum EditorialError: LocalizedError {
        case unavailable
        var errorDescription: String? { "目标不存在、是只读引用，或通道不能进行此操作。" }
    }

    static func canEdit(_ row: TimelineChannel, in p: Project) -> Bool {
        switch row {
        case .camera: return true
        case .bone(let id, _):
            return !p.linkedSceneList.contains { $0.bones.values.contains(id) }
                && p.bone(id)?.tags.contains(where:{ $0.hasPrefix("animuse:linked:") }) != true
        case .layer(let id, _), .switchLayer(let id):
            return !p.linkedSceneList.contains { $0.groupID == id || $0.layers.values.contains(id) }
                && p.layer(id)?.tags.contains(where:{ $0.hasPrefix("animuse:linked:") }) != true
        }
    }

    /// Categorical keys refer to actual child IDs. Do not treat a movie or a
    /// baked mesh's internal frame selector as a drawing track.
    static func drawingChannel(_ row: TimelineChannel, track: Track, in p: Project) -> Bool {
        guard case .switchLayer(let id) = row, let l = p.layer(id), l.kind == .switchLayer,
              l.stageLane == nil, l.mediaSamples == nil, l.meshStage == nil,
              track.isDiscrete, track.modifier == nil, let slot = Int(exactly: track.defaultValue),
              l.childIDs.indices.contains(slot), p.layer(l.childIDs[slot])?.parentID == id else { return false }
        return canEdit(row, in:p)
    }

    static func canMute(_ row: TimelineChannel, in p: Project) -> Bool {
        guard let track = row.track(in:p), canEdit(row, in:p) else { return false }
        // A previous edit might have removed the last key. Always allow the
        // surviving local mute flag to be turned off again.
        if track.isMuted { return true }
        if case .switchLayer(let id) = row {
            guard drawingChannel(row,track:track,in:p) else { return false }
            if !track.isEmpty { return true }
            let placements = Set(p.actionInstanceList.map(\.clipID))
            return p.actionList.contains { placements.contains($0.id) && $0.layers[id]?.switchIndex.isEmpty == false }
        }
        return !track.isDiscrete && !track.isEmpty
    }

    /// Mute destination animation, including action contributions. IK
    /// constraints on the resulting rig still evaluate.
    @discardableResult
    static func setMuted(_ muted: Bool, for row: TimelineChannel, in p: inout Project) throws -> Bool {
        guard let track = row.track(in: p), canMute(row, in:p) else {
            throw EditorialError.unavailable
        }
        guard track.isMuted != muted else { return false }
        row.edit(in: &p) { $0.muted = muted ? true : nil }
        return true
    }

    @discardableResult
    static func label(_ label: Keyframe.EditorialLabel?, keys: Set<TimelineKey>, in p: inout Project) throws -> Bool {
        guard keys.count <= 20_000 else { throw EditorialError.unavailable }
        let grouped = Dictionary(grouping: keys, by: \.row)
        for (row, refs) in grouped {
            guard canEdit(row, in: p), let track = row.track(in: p),
                  Set(refs.map(\.keyID)).isSubset(of: Set(track.keys.map(\.id))) else {
                throw EditorialError.unavailable
            }
        }
        var changed = false
        for (row, refs) in grouped {
            let ids = Set(refs.map(\.keyID))
            row.edit(in: &p) { track in
                for i in track.keys.indices where ids.contains(track.keys[i].id) && track.keys[i].editorialLabel != label {
                    track.keys[i].editorialLabel = label
                    changed = true
                }
            }
        }
        return changed
    }
}

extension TimelineEditing {
    /// Typed addresses shared by native transport controls and reviewed AI edits.
    /// There are no layer numbers, transient selection IDs, or implicit wildcards.
    enum ColumnScope {
        case all, camera, bones, layers, bone([UUID]), layer([UUID])
    }
    enum ColumnEdit: Equatable {
        case add, move(Int), copy(Int), delete
    }
    struct ColumnReport {
        var selection = Set<TimelineKey>()
        var changed = 0, skipped = 0, rows = 0
    }
    enum ColumnProblem: LocalizedError {
        case missing, unavailable, collision, frame, protectedKey, tooMany
        var errorDescription: String? {
            switch self {
            case .missing: return "此范围没有匹配的键，或目标已经改变。"
            case .unavailable: return "引用、媒体或受驱动的通道不可直接编辑，未修改任何轨道。"
            case .collision: return "同一轨道已有目标键，未合并或覆盖。"
            case .frame: return "请使用镜头内的完整帧号；不得超出片长。"
            case .protectedKey: return "画格轨的起点不能移除或替换。"
            case .tooMany: return "请缩小时间范围或分组处理。"
            }
        }
    }

    /// Column addresses are ZERO-based project frame numbers, not time offsets.
    /// Only keys exactly on those grid lines take part. A copy gets a new UUID
    /// but keeps easing, custom handles, editorial labels and split windows.
    @discardableResult
    static func editColumns(_ edit:ColumnEdit, scope:ColumnScope, first:Int, count:Int = 1,
                            in p:inout Project) throws -> ColumnReport {
        guard let total = p.frameClock.count(seconds:p.duration), (1...240).contains(p.fps),
              (1...864000).contains(total), (0..<total).contains(first),
              (1...12000).contains(count), first + count <= total else { throw ColumnProblem.frame }
        var destination:Int?
        switch edit {
        case .add: guard count == 1 else { throw ColumnProblem.frame }
        case .delete: break
        case .move(let to),.copy(let to):
            guard to >= 0, to <= total-count, to != first else { throw ColumnProblem.frame }
            destination = to
        }
        let clock = p.frameClock
        let begin = clock.seconds(first)
        var draft = p, result = ColumnReport()
        var bones = [UUID](), layers = [UUID](), camera = false
        switch scope {
        case .all: bones = p.bones.map(\.id); layers = p.layers.map(\.id); camera = true
        case .bones: bones = p.bones.map(\.id)
        case .layers: layers = p.layers.map(\.id)
        case .camera: camera = true
        case .bone(let ids): bones = ids
        case .layer(let ids): layers = ids
        }
        guard !bones.isEmpty || !layers.isEmpty || camera,
              Set(bones).count == bones.count, Set(layers).count == layers.count else { throw ColumnProblem.missing }
        guard bones.count+layers.count <= 4096 else { throw ColumnProblem.tooMany }
        var rows = [TimelineChannel](), stamps = [FreezeScope]()
        for id in bones {
            guard let b = p.bone(id) else { throw ColumnProblem.missing }
            if edit == .add {
                guard canEdit(.bone(id,.rotation),in:p) else { throw ColumnProblem.unavailable }
                stamps.append(.bone(id))
            } else {
                for prop in BoneProperty.allCases where !b.anim[prop].isEmpty { rows.append(.bone(id,prop)) }
            }
        }
        for id in layers {
            guard let l = p.layer(id) else { throw ColumnProblem.missing }
            if edit == .add {
                guard canEdit(.layer(id,.x),in:p), l.stageLane == nil else { throw ColumnProblem.unavailable }
                stamps.append(.layer(id))
            } else {
                for prop in LayerProperty.allCases where !l.anim[prop].isEmpty { rows.append(.layer(id,prop)) }
                if l.kind == .switchLayer && !l.anim.switchIndex.isEmpty { rows.append(.switchLayer(id)) }
            }
        }
        if camera {
            if edit == .add { stamps.append(.camera) }
            else { rows += channels(in:p,filter:.camera) }
        }
        if edit == .add {
            guard stamps.count <= 512 else { throw ColumnProblem.tooMany }
            for scope in stamps {
                let snapshot = freeze(scope,at:begin,in:&draft)
                result.changed += snapshot.inserted
                result.skipped += snapshot.skipped
                result.selection.formUnion(snapshot.selection)
            }
            result.rows = result.changed
        } else {
            let limit = clock.seconds(first+count-1)
            var visited = 0
            for row in rows {
                guard var track = row.track(in:p) else { throw ColumnProblem.missing }
                visited += track.keys.count
                guard visited <= 2_000_000 else { throw ColumnProblem.tooMany }
                var hits = [(Int,Int)](), occupied = Set<Int>()
                for (index,key) in track.keys.enumerated() where key.time >= begin-epsilon && key.time <= limit+epsilon {
                    guard let f = Int(exactly:(key.time * clock.rate).rounded()),
                          (first..<(first+count)).contains(f),
                          abs(key.time-clock.seconds(f)) <= epsilon else { continue }
                    guard occupied.insert(f).inserted else { throw ColumnProblem.collision }
                    hits.append((index,f))
                }
                if hits.isEmpty { continue }
                guard canEdit(row,in:p) else { throw ColumnProblem.unavailable }
                guard result.changed+hits.count <= 20_000 else { throw ColumnProblem.tooMany }
                guard Set(track.keys.map(\.id)).count == track.keys.count else { throw ColumnProblem.collision }
                let isCel = celTrack(row,in:p)
                if case .switchLayer(let id) = row {
                    guard let layer = p.layer(id), layer.stageLane == nil, layer.meshStage == nil,
                          layer.mediaSamples == nil, track.isDiscrete, track.modifier == nil,
                          !p.smartBoneList.contains(where: { $0.enabled && $0.targets.contains {
                              $0.kind == .layerSwitch && $0.targetID == id
                          }}) else { throw ColumnProblem.unavailable }
                    if isCel && hits.contains(where: { $0.1 == 0 }) && edit != .copy(destination ?? -1) {
                        throw ColumnProblem.protectedKey
                    }
                    if isCel && p.actionInstanceList.contains(where: { instance in
                        p.actionList.contains { $0.id == instance.clipID && $0.layers[id]?.switchIndex.isEmpty == false }
                    }) { throw ColumnProblem.unavailable }
                }
                if let to = destination {
                    let copying = edit == .copy(to)
                    if isCel && copying && track.keys.count + hits.count > 4000 { throw ColumnProblem.tooMany }
                    var affected = Set<UUID>()
                    for (index,frame) in hits {
                        var key = track.keys[index]
                        let target = to + (frame-first)
                        if isCel && target == 0 { throw ColumnProblem.protectedKey }
                        key.time = clock.seconds(target)
                        if copying { key.id = UUID(); track.keys.append(key) }
                        else { track.keys[index] = key }
                        affected.insert(key.id)
                        result.selection.insert(TimelineKey(row:row,keyID:key.id))
                    }
                    track.keys.sort { $0.time < $1.time }
                    for (a,b) in zip(track.keys,track.keys.dropFirst()) where
                        b.time-a.time <= epsilon && (affected.contains(a.id) || affected.contains(b.id)) {
                        throw ColumnProblem.collision
                    }
                } else {
                    // Rejoin untouched split curves just like Track.remove,
                    // without quadratic deletion on long continuous runs.
                    let removing = Set(hits.map { $0.0 })
                    var kept = [Keyframe]()
                    kept.reserveCapacity(track.keys.count-hits.count)
                    for (i,key) in track.keys.enumerated() {
                        if !removing.contains(i) { kept.append(key); continue }
                        if let prior = kept.last, let left = prior.curveWindow, let right = key.curveWindow,
                           left.y == right.x, prior.easing == key.easing,
                           prior.cp1 == key.cp1, prior.cp2 == key.cp2 {
                            kept[kept.count-1].curveWindow = left.x == 0 && right.y == 1 ? nil : Vec2(left.x,right.y)
                        }
                    }
                    track.keys = kept
                }
                result.rows += 1; result.changed += hits.count
                row.edit(in:&draft) { $0 = track }
            }
        }
        guard result.changed > 0 else { throw ColumnProblem.missing }
        try ProjectFile.validate(draft)
        p = draft
        return result
    }
}

// MARK: - Shared editable action tracks (native editor + reviewed planner)

struct SourceActionRow: Identifiable {
    let channel: TimelineChannel
    let title: String
    let track: Track
    var id: String { channel.id }
}

extension ActionClip {
    func editableRows(in p: Project) -> [SourceActionRow] {
        var rows: [SourceActionRow] = []
        for b in p.bones {
            guard let anim = bones[b.id] else { continue }
            for property in BoneProperty.allCases where !anim[property].isEmpty {
                rows.append(SourceActionRow(channel: .bone(b.id, property), title: "骨骼 · " + b.name + " / " + property.title,
                                            track: anim[property]))
            }
        }
        for layer in p.layers {
            guard let anim = layers[layer.id] else { continue }
            for property in LayerProperty.allCases where !anim[property].isEmpty {
                rows.append(SourceActionRow(channel: .layer(layer.id, property), title: "图层 · " + layer.name + " / " + property.title,
                                            track: anim[property]))
            }
            if !anim.switchIndex.isEmpty {
                rows.append(SourceActionRow(channel: .switchLayer(layer.id), title: "图层 · " + layer.name + " / 子图层编号",
                                            track: anim.switchIndex))
            }
        }
        return rows
    }

    mutating func editSourceKey(row: TimelineChannel, key: Keyframe, in project: Project) throws {
        try applySourceEdit(.change(key), row: row, in: project)
    }

    /// Source keys never point at mainline keys. The submitted ID selects an
    /// exact key; there is no nearest-frame heuristic or partial mutation.
    mutating func applySourceEdit(_ edit: SourceActionEdit, row: TimelineChannel, in project: Project) throws {
        guard var track = editableRows(in: project).first(where: { $0.channel == row })?.track
        else { throw ActionInstanceError.missing }
        func validValue(_ key: Keyframe) throws {
            guard (0...duration).contains(key.time), abs(key.value) <= 10_000_000
            else { throw ActionInstanceError.invalidKey }
            switch row {
            case .layer(_, .opacity):
                guard (0...1).contains(key.value) else { throw ActionInstanceError.invalidKey }
            case .switchLayer(let id):
                guard let l = project.layer(id), key.value.rounded() == key.value,
                      key.value >= 0, key.value < Double(l.childIDs.count)
                else { throw ActionInstanceError.invalidKey }
            case .camera: throw ActionInstanceError.invalidKey
            default: break
            }
            for cp in [key.cp1, key.cp2].compactMap({ $0 }) {
                guard (0...1).contains(cp.x), abs(cp.y) <= 16 else { throw ActionInstanceError.invalidKey }
            }
        }
        switch edit {
        case let .change(input):
            guard let i = track.keys.firstIndex(where: { $0.id == input.id }),
                  !track.keys.contains(where: { $0.id != input.id && abs($0.time - input.time) < 1e-8 })
            else { throw ActionInstanceError.invalidKey }
            let old = track.keys[i]
            var key = input
            // Only the owning editor may rebuild the range of a split curve.
            // Unchanged easing and handles retain the exact original slice.
            key.curveWindow = old.easing == key.easing && old.cp1 == key.cp1 && old.cp2 == key.cp2 ? old.curveWindow : nil
            try validValue(key)
            track.keys[i] = key
            track.keys.sort { $0.time < $1.time }
        case let .insert(input):
            guard track.keys.count < 20_000,
                  !track.keys.contains(where: { abs($0.time - input.time) < 1e-8 }) else { throw ActionInstanceError.invalidKey }
            var key = input
            key.id = UUID()
            key.curveWindow = nil
            try validValue(key)
            track.keys.insert(key, at: track.keys.firstIndex(where: { $0.time > key.time }) ?? track.keys.count)
        case let .remove(id):
            guard track.keys.count > 1, let i = track.keys.firstIndex(where: { $0.id == id })
            else { throw ActionInstanceError.invalidKey }
            track.keys.remove(at: i)
        case let .mute(mute):
            guard !track.isDiscrete || TimelineEditing.drawingChannel(row,track:track,in:project)
            else { throw ActionInstanceError.invalidKey }
            track.muted = mute ? true : nil
        case let .modifier(modifier):
            guard !track.isDiscrete, modifier == nil || track.keys.count >= 2,
                  modifier?.safeForAction != false else { throw ActionInstanceError.invalidKey }
            let offset = track.noiseClockOffset
            track.modifier = modifier
            if case .noise = modifier { track.noiseClockOffset = offset }
        }
        switch row {
        case let .bone(id, prop): bones[id]?[prop] = track
        case let .layer(id, prop): layers[id]?[prop] = track
        case let .switchLayer(id): layers[id]?.switchIndex = track
        case .camera: throw ActionInstanceError.invalidKey
        }
    }
}

enum SourceActionEdit {
    case change(Keyframe), insert(Keyframe), remove(UUID)
    case mute(Bool), modifier(TrackModifier?)
}

extension Project {
    /// An imported sparse native segment has a setup value and a last
    /// authored key. The editor's clip-local first frame is a derived
    /// sample, not an independently editable native key in this mode.
    mutating func retouchSparseMohoAction(_ clipID:UUID,row:TimelineChannel,at time:Double,value:Double) throws {
        guard mohoOrigin != nil, value.isFinite, let clip = actionList.first(where:{ $0.id == clipID }),
              clip.layers.isEmpty, clip.bones.count == 1,
              case .bone(let id,let property) = row, property == .x || property == .y,
              let bone = bone(id), bone.name == clip.name,
              bones.filter({ $0.name == bone.name }).count == 1,
              var motion = clip.bones[id] else { throw ActionInstanceError.invalidKey }
        var track = motion[property]
        guard track.keys.count == 2, !track.isMuted, !track.isDiscrete, track.modifier == nil,
              track.keys[0].time == 0, track.keys.allSatisfy({ $0.easing == .linear && $0.editorialLabel == nil && $0.curveWindow == nil }),
              track.keys[1].time == clip.duration, abs(time-clip.duration) <= 1e-9,
              let slot = Int(exactly:(clip.duration*frameRate).rounded()), slot >= 1, slot < 432_000,
              frameClock.seconds(slot) == clip.duration,
              abs(track.keys[0].value - (track.defaultValue+(track.keys[1].value-track.defaultValue)/Double(slot+1))) <= 1e-8
        else { throw ActionInstanceError.invalidKey }
        track.keys[0].value = track.defaultValue+(value-track.defaultValue)/Double(slot+1)
        track.keys[1].value = value
        motion[property] = track
        var next = clip
        next.bones[id] = motion
        try replaceActionSource(next)
    }

    mutating func editActionTrack(_ clipID: UUID, row: TimelineChannel, edit: SourceActionEdit) throws {
        guard var clip = actionList.first(where: { $0.id == clipID }) else { throw ActionInstanceError.missing }
        try clip.applySourceEdit(edit, row: row, in: self)
        try replaceActionSource(clip)
    }
}

// MARK: - Character pose authoring

/// A pose is an edit, not a post-process on rendered pixels. Before the user's
/// first edit on a frame, preserve the character's *authored* controls there.
/// Never copy the solved IK result or an action contribution back into its input.
enum PoseKeys {
    enum Problem: LocalizedError {
        case range, unavailable, driven, unstable, tooLarge
        var errorDescription: String? {
            switch self {
            case .range: return "帧号、区间或骨骼数值无效。请使用片长内的帧。"
            case .unavailable: return "请选择当前可见、可编辑的角色骨骼。"
            case .driven: return "所选通道受控、只读、静音或不能无损拆分。请改驱动骨或先解除限制。"
            case .unstable: return "整段定姿需要稳定的自由骨架。请避开换装、换父级、实时驱动和动作引用。"
            case .tooLarge: return "本次姿势编辑超过骨骼或关键帧上限。"
            }
        }
    }
    struct Report {
        var bones: Int
        var inserted: Int
        var skipped: Int
        var replaced = 0
        var detail: String {
            "\(bones) 根骨骼 · 新增 \(inserted) 键" +
            (replaced > 0 ? " · 改写 \(replaced) 键" : "") +
            (skipped > 0 ? " · 保留 \(skipped) 条受控或不可拆分通道" : "")
        }
    }
    struct Change {
        let id: UUID
        let property: BoneProperty
        let value: Double
        var row: TimelineChannel { .bone(id,property) }
        init(_ id: UUID, _ property: BoneProperty, _ value: Double) {
            self.id = id; self.property = property; self.value = value
        }
    }
    /// Rest ancestry, not time-varying reparenting, identifies the actor. A
    /// temporary hand-off must not cause both actors to receive the other's
    /// pose keys. Include active IK handles but not hidden alternate skeletons.
    private static func component(_ seed: UUID, at t: Double, in p: Project) throws -> Set<UUID> {
        guard t.isFinite, t >= 0, t <= p.duration else { throw Problem.range }
        let inactive = RigActivation(p, at: t).inactive
        let alive = Set(p.bones.map(\.id)).subtracting(inactive)
        guard alive.contains(seed), TimelineEditing.canEdit(.bone(seed,.rotation),in:p) else { throw Problem.unavailable }
        var adjacency = [UUID:[UUID]]()
        for bone in p.bones where alive.contains(bone.id) {
            let links = [bone.parentID].compactMap { $0 } + bone.ikTargets(at:t).map(\.id)
            for other in links where alive.contains(other) {
                adjacency[bone.id,default:[]].append(other)
                adjacency[other,default:[]].append(bone.id)
            }
        }
        var ids: Set<UUID> = [seed], stack = [seed]
        while let here = stack.popLast() {
            for next in adjacency[here] ?? [] where ids.insert(next).inserted {
                guard ids.count <= 1024 else { throw Problem.tooLarge }
                stack.append(next)
            }
        }
        return ids
    }

    /// Keep authored inputs separate from channels driven by other tracks.
    /// The common freeze command also protects IK, Smart Bone rotations,
    /// muted, linked, discrete and procedural channels and exact curve splits.
    private static func eligible(_ ids: Set<UUID>, from first: Double, to last: Double,
                                 in p: Project) -> Set<TimelineChannel> {
        var rows = Set(ids.flatMap { id in BoneProperty.allCases.map { TimelineChannel.bone(id,$0) } })
        for bone in p.bones where ids.contains(bone.id) {
            if bone.fkFollow != nil { rows.remove(.bone(bone.id,.rotation)) }
            for channel in bone.smartChannels ?? [] {
                switch channel.property {
                case .boneRotation: rows.remove(.bone(bone.id,.rotation))
                case .boneX: rows.remove(.bone(bone.id,.x))
                case .boneY: rows.remove(.bone(bone.id,.y))
                case .boneScaleX: rows.remove(.bone(bone.id,.scaleX))
                case .boneScaleY: rows.remove(.bone(bone.id,.scaleY))
                default: break
                }
            }
        }
        for item in p.actionInstanceList where !item.muted && item.weight > 0 && item.start <= last.nextUp && item.end.nextUp >= first {
            guard let clip = p.actionList.first(where: { $0.id == item.clipID }) else { continue }
            for (id,source) in clip.bones where ids.contains(id) {
                for prop in BoneProperty.allCases where !source[prop].isEmpty { rows.remove(.bone(id,prop)) }
            }
        }
        return rows
    }

    private static func limit(_ ids: Set<UUID>, in p: Project) throws {
        for b in p.bones where ids.contains(b.id) {
            for prop in BoneProperty.allCases where b.anim[prop].keys.count > 65_536 { throw Problem.tooLarge }
        }
    }

    /// With Auto Freeze off, only the explicitly requested channels are keyed.
    /// Every write is prepared on a copy so an invalid target cannot leave
    /// "extra" sibling keys, a partially keyed gesture, or an orphan undo.
    @discardableResult
    static func capture(_ seed: UUID, at time: Double, requiring required: Set<TimelineChannel>,
                        in p: inout Project) throws -> Report {
        let actor = try component(seed,at:time,in:p)
        let auto = p.autoFreezePoses == true
        let wanted = auto ? actor : [seed]
        var rows = eligible(wanted,from:time,to:time,in:p)
        if !auto { rows.formIntersection(required) }
        guard required.isSubset(of:rows), !rows.isEmpty else { throw Problem.driven }
        var draft = p
        let current = TimelineEditing.freeze(.allBones,at:time,in:&draft,limitingBonesTo:rows)
        let active = Set(current.selection.map(\.row))
        guard required.isSubset(of:active), !active.isEmpty else { throw Problem.driven }
        // Track extrapolates its first key backwards. Anchor the pre-edit
        // setup *before* changing that key, even for a pre-existing first key.
        let setup = time > TimelineEditing.epsilon
            ? TimelineEditing.freeze(.allBones,at:0,in:&draft,limitingBonesTo:active)
            : TimelineEditing.Snapshot()
        if time > TimelineEditing.epsilon && !required.isSubset(of:Set(setup.selection.map(\.row))) {
            throw Problem.driven
        }
        // A later blend back to FK must not begin at frame zero. The live
        // chain's mix is an authored, strictly linear scalar, not a solved
        // joint angle. Never stamp the discrete handle-switch list.
        var influenceKeys = 0
        if auto {
            for i in draft.bones.indices where wanted.contains(draft.bones[i].id) {
                guard var chain = draft.bones[i].ikChain,
                      TimelineEditing.canEdit(.bone(draft.bones[i].id,.x),in:draft) else { continue }
                let old = chain.influence.keys.count
                let sample = chain.influence.value(at:time)
                let rest = chain.influence.value(at:0)
                if time > TimelineEditing.epsilon { IK.setChainKey(rest,at:0,on:&chain.influence) }
                IK.setChainKey(sample,at:time,on:&chain.influence)
                influenceKeys += chain.influence.keys.count-old
                draft.bones[i].ikChain = chain
            }
            if influenceKeys > 0 { try draft.validateIKChains() }
        }
        try limit(wanted,in:draft)
        p = draft
        let count = auto ? actor.count * BoneProperty.allCases.count : required.count
        return Report(bones:wanted.count,inserted:current.inserted+setup.inserted+influenceKeys,skipped:count-active.count)
    }

    @discardableResult
    static func write(_ changes: [Change], at time: Double, in p: inout Project) throws -> Report {
        let required = Set(changes.map(\.row))
        guard let seed = changes.first?.id, required.count == changes.count,
              changes.allSatisfy({ $0.value.isFinite && $0.row.valueRange.contains($0.value) }) else { throw Problem.range }
        var draft = p
        var result = try capture(seed,at:time,requiring:required,in:&draft)
        for change in changes {
            guard let i = draft.boneIndex(change.id) else { throw Problem.unavailable }
            if let old = p.bones[i].anim[change.property].key(at:time,tolerance:TimelineEditing.epsilon),
               old.value != change.value { result.replaced += 1 }
            IK.setChainKey(change.value,at:time,on:&draft.bones[i].anim[change.property])
        }
        p = draft
        return result
    }

    /// Auto-key the actor when the live chain editor moves its controller.
    /// Assignment/retargeting, Smart Bone action authoring, and playback do not
    /// call this: none is a direct change to a pose on the main timeline.
    static func prepareChain(_ tip: UUID, position: Bool, at t: Double, handleID:UUID? = nil, in p: inout Project) throws {
        guard p.autoFreezePoses == true else { return }
        var required = Set<TimelineChannel>()
        if position {
            guard let bone = p.bone(tip) else { throw Problem.unavailable }
            let handle = try bone.ikEditingHandle(at:t,named:handleID)
            required = [.bone(handle,.x), .bone(handle,.y)]
        }
        try capture(tip,at:t,requiring:required,in:&p)
    }

    /// A separate, explicit hold replaces even intervening subframe keys.
    /// Capture a return sample on the *next* frame before editing the range,
    /// so no movement outside the inclusive range has to be re-authored.
    @discardableResult
    static func hold(_ seed: UUID, frames: Project.PreviewRange, in p: inout Project) throws -> Report {
        let clock = p.frameClock
        guard frames.first < frames.last, frames.valid(clock:clock,duration:p.duration) else { throw Problem.range }
        let a = clock.seconds(frames.first), b = clock.seconds(frames.last)
        let resume = min(p.duration, clock.seconds(frames.last+1))
        let ids = try component(seed,at:a,in:p)
        let endIDs = try component(seed,at:b,in:p)
        guard ids == endIDs else { throw Problem.unstable }
        for bone in p.bones where ids.contains(bone.id) {
            guard bone.ikTargetID == nil, bone.parentCut(at:b) == nil, bone.fkFollow == nil else { throw Problem.unstable }
        }
        for rig in p.rigSetList where !ids.isDisjoint(with:rig.rootIDs) {
            if rig.switches.contains(where:{ $0.time > a && $0.time <= b }) { throw Problem.unstable }
        }
        for layer in p.layers {
            if case .bone(let root,let span) = layer.stageLane, ids.contains(root),
               !layer.visible || !span.contains(a) || !span.contains(b) { throw Problem.unstable }
        }
        let rows = eligible(ids,from:a,to:b,in:p)
        guard rows.count == ids.count * BoneProperty.allCases.count else { throw Problem.unstable }
        var draft = p
        var report = Report(bones:ids.count,inserted:0,skipped:0)
        for time in [a,b,resume] {
            let sample = TimelineEditing.freeze(.allBones,at:time,in:&draft,limitingBonesTo:rows)
            guard Set(sample.selection.map(\.row)) == rows else { throw Problem.driven }
            report.inserted += sample.inserted
        }
        for i in draft.bones.indices where ids.contains(draft.bones[i].id) {
            for prop in BoneProperty.allCases {
                var track = draft.bones[i].anim[prop]
                guard let start = track.key(at:a,tolerance:TimelineEditing.epsilon) else { throw Problem.driven }
                for k in track.keys.indices {
                    let t = track.keys[k].time
                    if t < a-TimelineEditing.epsilon || t > b+TimelineEditing.epsilon { continue }
                    if track.keys[k].value != start.value {
                        track.keys[k].value = start.value
                        report.replaced += 1
                    }
                }
                draft.bones[i].anim[prop] = track
            }
        }
        try limit(ids,in:draft)
        p = draft
        return report
    }
}
