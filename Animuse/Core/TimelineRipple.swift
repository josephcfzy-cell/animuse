import Foundation

/// A whole-project edit, independent of a visible timeline filter or playhead.
/// Insert F frames BEFORE the given frame, or delete the half-open frame range.
/// Source actions and staged movie/mesh keys are in local time, never moved twice.
/// No file I/O: editing a mixer draft does not publish a master.
enum TimelineRipple {
    struct Report: Equatable {
        let atFrame: Int
        let frames: Int
        let duration: Double
        var curves = 0
        var markers = 0
        var windows = 0
        var actions = 0
        var clips = 0
        var splits = 0
        var removed = 0
        var remix = false

        var summary: String {
            let verb = frames > 0 ? "插入" : "删除"
            var result = "第\(atFrame)帧起\(verb)\(abs(frames))帧 · \(curves) 条曲线、\(markers) 个标记、\(windows) 个区间、\(actions) 个动作、\(clips) 段声音"
            if removed > 0 { result += " · 移除 \(removed) 项" }
            if splits > 0 { result += " · 拆分 \(splits) 段音频" }
            if remix { result += " · 声音须重新混音" }
            return result
        }
    }

    enum Problem: LocalizedError {
        case range, linked, procedural(String), curve, media(String), covered(String), audio, stale
        case ikFade(String), liveRigTiming
        var errorDescription: String? {
            switch self {
            case .range: return "请检查起始帧、帧数和片长。至少保留一帧，单次最多增减 144000 帧。"
            case .linked: return "包含跨工程引用，整片波纹会使其失去同步。请先解除跨工程引用。"
            case .liveRigTiming: return "请先结束图层组合预览，或烘焙弹簧动态后再波纹编辑本工程角色引用。"
            case .procedural(let name): return "「\(name)」含实时修饰、错帧跟随或程序动画，请先烘焙或关闭。"
            case .curve: return "有无效、过密或无法无损分割的曲线。请改用相邻切点。"
            case .media(let name): return "请先把「\(name)」转为专用素材轨，避免改写源帧序列。"
            case .covered(let name): return "删除范围会吞掉整条「\(name)」或只剩单点。请先单独处理该轨。"
            case .audio: return "声音裁切不可无损表达，或会删除整个片段。请在混音台拆分或调整后再试。"
            case .stale: return "预览后工程已改变，请重新预览。"
            case .ikFade(let name): return "波纹切点穿过「\(name)」的实时 IK 过渡。请移到过渡外，或预先烘焙成 FK。"
            }
        }
    }

    @discardableResult
    static func apply(atFrame: Int, frames: Int, in project: inout Project) throws -> Report {
        guard (1...240).contains(project.fps), project.duration > 0, project.duration <= 86_400,
              (0...20_736_000).contains(atFrame), (-144_000...144_000).contains(frames), frames != 0
        else { throw Problem.range }
        let edit = Splice(at: atFrame, delta: frames, clock: project.frameClock)
        let end = edit.shifted(project.duration)
        guard edit.right <= project.duration + 1e-10, end >= 1 / edit.rate - 1e-10, end <= 86_400
        else { throw Problem.range }
        guard project.fileLinkedSceneList.isEmpty else { throw Problem.linked }
        if !project.liveRigReferences.isEmpty {
            // Held angle/parent cuts splice only in the authored source;
            // the copied rigs are refreshed afterwards. A spring instead
            // depends on frame history and has no safe live splice.
            guard project.layerCompRestore == nil, !project.bones.contains(where:{ $0.dynamics != nil })
            else { throw Problem.liveRigTiming }
        }
        try ProjectFile.validate(project)
        var candidate = project
        var report = Report(atFrame: atFrame, frames: frames, duration: end)
        try edit.project(&candidate, report: &report)
        candidate.duration = end
        if let range = project.previewRange {
            // Move the original, half-open material span; the duration setter
            // may already have clamped the old end. Never round to seconds.
            let right = atFrame - min(0,frames)
            let lo = range.first < atFrame ? range.first :
                (range.first >= right ? range.first+frames : atFrame)
            let originalEnd = range.last+1
            let hi = originalEnd <= atFrame ? originalEnd :
                (originalEnd >= right ? originalEnd+frames : atFrame)
            let updated:Project.PreviewRange? = lo < hi ? .init(first:lo,last:hi-1) : nil
            try candidate.setPreviewRange(updated)
            if updated != range { report.windows += 1 }
            if updated == nil { report.removed += 1 }
        }
        // Source tracks and placements were edited once. Materialize every
        // inherited copy from that revised source plus its private tracks.
        try candidate.refreshRigReferences(previous:project)
        try ProjectFile.validate(candidate)
        project = candidate
        return report
    }

    fileprivate struct Splice {
        let at: Int
        let delta: Int
        let rate: Double
        let clock: FrameClock
        let cut: Double       // first output frame affected
        let right: Double     // first source frame surviving the edit
        let distance: Double
        init(at: Int, delta: Int, clock: FrameClock) {
            self.at = at
            self.delta = delta
            self.clock = clock
            rate = clock.rate
            cut = clock.seconds(at)
            right = clock.seconds(at-min(delta,0))
            distance = clock.seconds(delta)
        }

        // Frame-aligned keys must remain exactly on the same rational grid.
        // Fractional keys, e.g. a 1/1000 s cut, retain their fractional offset.
        func canonical(_ x: Double) -> Double {
            let f = x * rate
            guard let i = Int(exactly:f.rounded()), abs(f - f.rounded()) < 1e-9 else { return x }
            return clock.seconds(i)
        }
        func shifted(_ x: Double) -> Double {
            let f = x * rate
            guard let i = Int(exactly:f.rounded()+Double(delta)), abs(f - f.rounded()) < 1e-9 else { return x+distance }
            return clock.seconds(i)
        }

        /// Stable UUIDs keep a reviewed model transaction reproducible when
        /// replayed. Input IDs, surviving labels and action source IDs remain.
        func derived(_ id: UUID, _ purpose: String, except used: Set<UUID>) -> UUID {
            var attempt = 0
            while true {
                var a: UInt64 = 0xcbf29ce484222325, b: UInt64 = 0x84222325cbf29ce4
                for byte in "\(id)|\(at)|\(delta)|\(purpose)|\(attempt)".utf8 {
                    a = (a ^ UInt64(byte)) &* 0x100000001b3
                    b = (b &* 0x100000001b3) ^ UInt64(byte)
                }
                let v = a.bigEndian, w = b.bigEndian
                var bytes = withUnsafeBytes(of: v) { Array($0) } + withUnsafeBytes(of: w) { Array($0) }
                bytes[6] = (bytes[6] & 15) | 0x80
                bytes[8] = (bytes[8] & 63) | 0x80
                let result = bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
                if !used.contains(result) { return result }
                attempt += 1
            }
        }

        /// This operation preserves the complete editable transition, not
        /// a frozen sample of the synthetic target. A splice through a live
        /// interpolation would require sliced curves and mixed source reuse.
        private func spliceIK(_ chain:inout IKChain,name:String,report:inout Report) throws {
            try track(&chain.influence,name:name,report:&report)
            var merged = [IKChain.Cut]()
            for var key in chain.cuts {
                let start = canonical(key.time), end = canonical(key.end)
                if key.fade != nil {
                    let interrupted = delta > 0 ? start < cut && cut < end : start < right && cut < end
                    if interrupted { throw Problem.ikFade(name) }
                }
                if start >= cut {
                    if delta > 0 && start == cut && key.fade == nil {
                        merged.append(key)
                    } else if start < right {
                        key.time = cut
                        report.removed += 1
                        if merged.last?.time == cut { merged.removeLast() }
                        merged.append(key)
                        continue
                    }
                    key.time = shifted(key.time)
                }
                // A deleted held cut may land exactly on the next cut.
                // The next fade needs both bases, so repurpose only the
                // ordinary hard-cut collision and refuse the ambiguous case.
                if let prior = merged.last, prior.time == key.time {
                    guard key.fade == nil else { throw Problem.ikFade(name) }
                    merged.removeLast()
                }
                merged.append(key)
            }
            if merged != chain.cuts { report.curves += 1; chain.cuts = merged }
        }

        /// Absolute held events share the same project-time splice as scalar
        /// keys. On insertion, a cut exactly at the boundary already belongs
        /// to the held pose; keep it there. On deletion, the final source
        /// event in the removed range becomes the state at the join, unless
        /// the first surviving frame has its own event. Preserve its ID and
        /// full payload (in particular a parent cut's affine compensation).
        private func heldEvents<T:Equatable>(_ events:[T],time:WritableKeyPath<T,Double>,
                                              report:inout Report) -> [T] {
            var output = [T]()
            for var event in events {
                let t = canonical(event[keyPath:time])
                if t >= cut {
                    if t < right {
                        event[keyPath:time] = cut
                        report.removed += 1
                    } else if delta > 0 && t == cut {
                        event[keyPath:time] = cut
                    } else {
                        event[keyPath:time] = shifted(event[keyPath:time])
                    }
                }
                if output.last?[keyPath:time] == event[keyPath:time] {
                    output.removeLast()
                }
                output.append(event)
            }
            if output != events { report.curves += 1 }
            return output
        }

        func project(_ p: inout Project, report: inout Report) throws {
            let copiedBones = p.liveRigReadOnlyBones, copiedLayers = p.liveRigReadOnlyLayers
            // Private offsets share the *original* source's easing at each cut;
            // the materialized rig layers below are always rebuilt, never spliced.
            let pointSources = Set(p.liveRigReferences.flatMap { $0.rigPointOverrideList.map(\.source) })
            var inherited = [UUID:VectorPointAnimation]()
            for l in p.layers where pointSources.contains(l.id) { inherited[l.id] = l.pointAnimation }
            if var sets = p.rigSets {
                let copiedRigs = Set(p.liveRigReferences.flatMap { Array($0.rigs.values) })
                for i in sets.indices where !copiedRigs.contains(sets[i].id) {
                    sets[i].switches = heldEvents(sets[i].switches,time:\.time,report:&report)
                }
                p.rigSets = sets
            }
            for i in p.bones.indices where !copiedBones.contains(p.bones[i].id) {
                var bone = p.bones[i]
                if bone.fkFollow != nil { throw Problem.procedural(bone.name) }
                if let cuts = bone.parentCuts {
                    bone.parentCuts = heldEvents(cuts,time:\.time,report:&report)
                }
                if var chain = bone.ikChain {
                    try spliceIK(&chain,name:bone.name,report:&report)
                    bone.ikChain = chain
                }
                for property in BoneProperty.allCases {
                    try track(&bone.anim[property], name: bone.name, report: &report)
                }
                p.bones[i] = bone
            }
            for i in p.layers.indices where !copiedLayers.contains(p.layers[i].id) {
                var layer = p.layers[i]
                if var block = layer.timelineBlock {
                    // A cut through hidden material retains the gate in force
                    // on the first surviving frame. Never move local media keys.
                    if block.start > 0 && canonical(block.start) >= cut {
                        block.start = canonical(block.start) < right ? cut : shifted(block.start)
                    }
                    var gates = [TimelineBlock.Gate]()
                    for var gate in block.gates {
                        if canonical(gate.time) >= cut {
                            gate.time = canonical(gate.time) < right ? cut : shifted(gate.time)
                        }
                        if gates.last?.time == gate.time { gates.removeLast() }
                        gates.append(gate)
                    }
                    block.gates = gates
                    if block.optional != layer.timelineBlock { report.windows += 1 }
                    layer.timelineBlock = block.optional
                }
                if layer.kind == .particle && layer.particle != nil { throw Problem.procedural(layer.name) }
                for property in LayerProperty.allCases {
                    try track(&layer.anim[property], name: layer.name, report: &report)
                }
                if layer.stageLane?.playback == nil {
                    if layer.meshStage != nil || layer.mediaSamples != nil {
                        if let last = layer.anim.switchIndex.keys.last, last.time >= cut { throw Problem.media(layer.name) }
                    } else {
                        try track(&layer.anim.switchIndex, name: layer.name, report: &report)
                        if CelExposure.isTrack(layer) {
                            guard layer.anim.switchIndex.keys.first?.time == 0, layer.anim.switchIndex.keys.count <= 4000
                            else { throw Problem.curve }
                        }
                    }
                }
                if var z = layer.planeTravel {
                    // A splice across this two-key curve needs new boundary
                    // keys. Only translate the entire move or leave it alone.
                    guard let first = z.keys.first, let last = z.keys.last else { throw Problem.curve }
                    if canonical(last.time) >= cut {
                        guard canonical(first.time) >= right else { throw Problem.curve }
                        try track(&z,name:layer.name,report:&report)
                        layer.planeTravel = z
                    }
                }
                if var f = layer.pathFollow {
                    try track(&f.progress, name: layer.name, report: &report)
                    f.progress.defaultValue = f.progress.keys.first?.value ?? 0
                    layer.pathFollow = f
                }
                try vector(&layer, report: &report)
                if let lane = layer.stageLane, let span = lane.span {
                    guard let next = interval(span) else { throw Problem.covered(layer.name) }
                    switch lane {
                    case .bone(let root, _): layer.stageLane = .bone(root: root, span: next)
                    case .note(_, let text): layer.stageLane = .note(span: next, text: text)
                    case .video(_, let play): layer.stageLane = .video(span: next, playback: playback(play, span))
                    case .mesh(_, let play): layer.stageLane = .mesh(span: next, playback: playback(play, span))
                    case .audio: break
                    }
                    if layer.stageLane != lane { report.windows += 1 }
                }
                p.layers[i] = layer
            }
            if var links = p.linkedScenes {
                for i in links.indices where links[i].isLiveRig {
                    let name = p.layer(links[i].groupID)?.name ?? "实时角色引用"
                    if var rows = links[i].rigBoneChannels {
                        for j in rows.indices {
                            try track(&rows[j].track,name:name,report:&report)
                        }
                        links[i].rigBoneChannels = rows
                    }
                    if var rows = links[i].rigLayerChannels {
                        for j in rows.indices {
                            try track(&rows[j].track,name:name,report:&report)
                        }
                        links[i].rigLayerChannels = rows
                    }
                    if var rows = links[i].rigVisibilityChannels {
                        for j in rows.indices { rows[j].keys = privateSteps(rows[j].keys,report:&report) }
                        links[i].rigVisibilityChannels = rows
                    }
                    if var rows = links[i].rigDrawingChannels {
                        for j in rows.indices { rows[j].keys = privateSteps(rows[j].keys,report:&report) }
                        links[i].rigDrawingChannels = rows
                    }
                    if var rows = links[i].rigPointOverrides {
                        for j in rows.indices {
                            let original = inherited[rows[j].source]
                            try privatePoints(&rows[j],source:original,report:&report)
                        }
                        links[i].rigPointOverrides = rows
                    }
                }
                p.linkedScenes = links
            }
            try camera(&p.camera, report: &report)
            if let markers = p.markers {
                p.markers = try markers.compactMap { source -> Marker? in
                    guard (0..<1_000_000).contains(source.time) else { throw Problem.curve }
                    if canonical(source.time) < cut { return source }
                    report.markers += 1
                    if canonical(source.time) < right { report.removed += 1; return nil }
                    var m = source
                    m.time = shifted(m.time)
                    return m
                }
            }
            if let actions = p.actionInstances {
                p.actionInstances = try actions.compactMap { item in
                    let edited = try action(item)
                    if edited != item { report.actions += 1 }
                    if edited == nil { report.removed += 1 }
                    return edited
                }
            }
            try audio(&p, report: &report)
        }

        func camera(_ cam: inout CameraAnimation, report: inout Report) throws {
            try track(&cam.x, name: "相机 X", report: &report)
            try track(&cam.y, name: "相机 Y", report: &report)
            try track(&cam.zoom, name: "相机变焦", report: &report)
            if var lens = cam.multiplane {
                try track(&lens.focus, name: "对焦", report: &report)
                if var stops = lens.photoDefocus?.irisStops {
                    try track(&stops, name: "光圈", report: &report)
                    lens.photoDefocus?.irisStops = stops.isEmpty ? nil : stops
                }
                if var rig = lens.camera3D {
                    // Include temporarily disabled axes. Film and lens settings
                    // are not project-time animation and remain untouched.
                    for channel in Camera3DEdit.Channel.allCases {
                        try track(&rig[keyPath: channel.path], name: channel.title, report: &report)
                    }
                    lens.camera3D = rig
                }
                cam.multiplane = lens
            }
            if let cues = cam.subjectCues {
                cam.subjectCues = cues.compactMap { cue in
                    guard let next = interval(.init(start: cue.start, end: cue.end)) else {
                        report.windows += 1; report.removed += 1
                        return nil
                    }
                    var c = cue
                    c.start = next.start
                    c.end = next.end
                    if c != cue { report.windows += 1 }
                    return c
                }
            }
        }

        func interval(_ span: StageLane.Span) -> StageLane.Span? {
            let a = canonical(span.start), b = canonical(span.end)
            guard b > cut else { return span }
            if a >= right { return .init(start: shifted(a), end: shifted(b)) }
            let updated = StageLane.Span(start: min(a, cut), end: b > right ? shifted(b) : cut)
            return updated.valid ? updated : nil
        }

        func playback(_ play: StageLane.Playback, _ span: StageLane.Span) -> StageLane.Playback {
            guard canonical(span.start) < right, canonical(span.end) > right else { return play }
            var next = play
            var clock = play.clock ?? EditorialClock()
            let skip = delta > 0 ? distance : max(cut, span.start) - right
            clock.steps.append(.init(at: max(0, cut - span.start), delta: skip))
            next.clock = clock
            return next
        }

        func action(_ source: ActionInstance) throws -> ActionInstance? {
            var item = source
            let a = canonical(source.start), b = canonical(source.end)
            if b < cut { return item }
            if a >= right {
                item.start = shifted(a)
                return item
            }
            if b < right && a >= cut { return nil }
            if b == right && a >= cut { throw Problem.covered(item.name) }
            // A placement includes its end pose, unlike a movie/mesh window.
            // Preserve it across insertion, and mark trimmed tails half-open.
            let start = min(a, cut)
            let end = b < right ? cut : shifted(b)
            guard end - start >= 1e-6 else { throw Problem.covered(item.name) }
            var timing = item.timing ?? .init(original: item.duration, edited: item.duration)
            let scale = timing.edited / item.duration
            if b < right { timing.openEnd = true }
            else {
                let skip = delta > 0 ? distance : max(cut, a) - right
                timing.clock.steps.append(.init(at: max(0, cut - a) * scale, delta: skip * scale))
            }
            item.start = start
            item.duration = end - start
            timing.edited = item.duration * scale
            item.timing = timing
            return item
        }
    }
}

// MARK: Keyed data

private protocol RippleSample: Equatable {
    var time: Double { get set }
    var rippleID: UUID? { get }
    var window: Vec2? { get set }
    var nonlinear: Bool { get }
    func original(_ phase: Double) -> Double
    mutating func renew(_ id: UUID)
    mutating func bridge()
}

private extension RippleSample {
    var rippleID: UUID? { nil }
    var window: Vec2? { get { nil } set {} }
    var nonlinear: Bool { false }
    func original(_ phase: Double) -> Double { phase }
    mutating func renew(_ id: UUID) {}
    mutating func bridge() {}
}

extension Keyframe: RippleSample {
    fileprivate var rippleID: UUID? { id }
    fileprivate var window: Vec2? { get { curveWindow } set { curveWindow = newValue } }
    fileprivate var nonlinear: Bool { easing != .linear }
    fileprivate func original(_ phase: Double) -> Double { baseCurve(phase) }
    fileprivate mutating func renew(_ id: UUID) { self.id = id; editorialLabel = nil }
    fileprivate mutating func bridge() { easing = .linear; cp1 = nil; cp2 = nil; curveWindow = nil }
}
extension VectorPointKey: RippleSample {
    fileprivate var rippleID: UUID? { id }
    fileprivate var window: Vec2? { get { curveWindow } set { curveWindow = newValue } }
    fileprivate var nonlinear: Bool { !hold && easing != .linear }
    fileprivate func original(_ phase: Double) -> Double { easing.apply(phase) }
    fileprivate mutating func renew(_ id: UUID) {
        let arc = curveWindow
        self = .init(id: id, time: time, positions: positions, easing: easing, hold: hold)
        curveWindow = arc
    }
    fileprivate mutating func bridge() { easing = .linear; hold = true; curveWindow = nil }
}
extension WarpCageKey: RippleSample {
    fileprivate var window: Vec2? { get { curveWindow } set { curveWindow = newValue } }
    fileprivate var nonlinear: Bool { !hold && easing != .linear }
    fileprivate func original(_ phase: Double) -> Double { easing.apply(phase) }
    fileprivate mutating func bridge() { easing = .linear; hold = true; curveWindow = nil }
}
extension CurverAxisKey: RippleSample {
    fileprivate var window: Vec2? { get { curveWindow } set { curveWindow = newValue } }
    fileprivate var nonlinear: Bool { !hold && easing != .linear }
    fileprivate func original(_ phase: Double) -> Double { easing.apply(phase) }
    fileprivate mutating func bridge() { easing = .linear; hold = true; curveWindow = nil }
}
extension CurverKey: RippleSample {
    fileprivate var window: Vec2? { get { curveWindow } set { curveWindow = newValue } }
    fileprivate var nonlinear: Bool { !hold && easing != .linear }
    fileprivate func original(_ phase: Double) -> Double { easing.apply(phase) }
    fileprivate mutating func bridge() { easing = .linear; hold = true; curveWindow = nil }
}
extension LayerEffects.Key: RippleSample {
    fileprivate var window:Vec2? { get { arc } set { arc = newValue } }
    fileprivate var nonlinear:Bool { mode == .smooth }
    fileprivate func original(_ x:Double) -> Double { x*x*(3-2*x) }
    fileprivate mutating func bridge() { mode = .hold; arc = nil }
}
extension InkKey: RippleSample {}
extension InkBrushKey: RippleSample {}
extension PaintKey: RippleSample {}
private struct InkPoint: RippleSample {
    var time: Double
    var stop: InkStop
}

private extension TimelineRipple.Splice {
    typealias Problem = TimelineRipple.Problem
    typealias Report = TimelineRipple.Report

    func curve<K: RippleSample>(_ original: [K], report: inout Report,
                               sample: (Double, K) throws -> K) throws -> [K] {
        guard let last = original.last, canonical(last.time) >= cut else { return original }
        var ids = Set(original.compactMap(\.rippleID))
        func clone(_ source: K, at t: Double, role: String) -> K {
            var k = source
            if let id = k.rippleID {
                let next = derived(id, role, except: ids)
                k.renew(next)
                ids.insert(next)
            }
            k.time = t
            return k
        }
        // Construct one side of a split directly from the original unsliced
        // segment. Two boundaries may intersect the SAME nonlinear segment.
        func seam(_ t: Double, _ slot: Int, _ role: String,
                  left: inout [K], preservingLeft: Bool) throws -> K {
            if slot < original.count, canonical(original[slot].time) == t {
                var result = original[slot]
                result.time = t
                return result
            }
            let seed = original[max(0, slot - 1)]
            var result = clone(try sample(t, seed), at: t, role: role)
            guard slot > 0, slot < original.count, seed.nonlinear else {
                if slot == 0 || slot == original.count { result.bridge() }
                return result
            }
            let w = seed.window ?? Vec2(0, 1)
            let u = (t - seed.time) / (original[slot].time - seed.time)
            let mid = w.x + (w.y - w.x) * u
            guard mid > w.x, mid < w.y else { throw Problem.curve }
            if preservingLeft {
                guard !left.isEmpty, abs(seed.original(mid) - seed.original(w.x)) > 1e-9 else { throw Problem.curve }
                left[left.count - 1].window = Vec2(w.x, mid)
            }
            if role != "previous" {
                guard abs(seed.original(w.y) - seed.original(mid)) > 1e-9 else { throw Problem.curve }
                result.window = Vec2(mid, w.y)
            }
            return result
        }
        let a = original.firstIndex { canonical($0.time) >= cut } ?? original.count
        let b = delta > 0 ? a : original.firstIndex { canonical($0.time) >= right } ?? original.count
        var result = Array(original.prefix(a))
        var tail = b
        if delta > 0 {
            if a > 0 {
                var key = try seam(cut, a, "next", left: &result, preservingLeft: true)
                if canonical(original[a].time) == cut { tail += 1 }
                var frozen = clone(key, at: cut, role: "frozen")
                frozen.bridge()
                result.append(frozen)
                key.time = shifted(cut)
                result.append(key)
            }
        } else {
            report.removed += b - a
            if b > 0 {
                if at > 0 {
                    let before = clock.seconds(at-1)
                    if result.isEmpty || canonical(result[result.count - 1].time) < before {
                        let previous = try seam(before, a, "previous", left: &result, preservingLeft: !result.isEmpty)
                        result.append(previous)
                    }
                    result[result.count - 1].bridge()
                }
                var key = try seam(right, b, "next", left: &result, preservingLeft: false)
                if b < original.count && canonical(original[b].time) == right { tail += 1 }
                key.time = cut
                result.append(key)
            }
        }
        for key in original.dropFirst(tail) {
            var next = key
            next.time = shifted(key.time)
            result.append(next)
        }
        if original != result { report.curves += 1 }
        return result
    }

    /// Sparse XY metadata uses the same freeze / trim seams as vector
    /// geometry. If a seam falls inside a nonlinear source segment, retain
    /// the adjacent original boundary too: otherwise re-interpolating across
    /// that boundary would change an earlier or later private pose.
    private func privatePoints(_ row:inout LinkedScene.RigPointOverride, source:VectorPointAnimation?,
                               report:inout Report) throws {
        guard let keys = row.keys, let first = keys.first, let last = keys.last,
              canonical(last.time) >= cut else { return }
        let timing = LinkedScenes.RigPointClock(source)
        let saved = row
        var input = keys.map { VectorPointKey(id:$0.id,time:$0.time,positions:[$0.value],easing:.linear) }
        if let poses = source?.keys, poses.count > 1 {
            func anchor(_ t:Double, keepingLeft:Bool) throws {
                guard let i = poses.lastIndex(where:{ $0.time < t }), i+1 < poses.count,
                      t < poses[i+1].time, poses[i].hold || poses[i].easing != .linear else { return }
                let boundary = keepingLeft ? poses[i].time : poses[i+1].time
                guard first.time < boundary, boundary < last.time,
                      !input.contains(where:{ $0.time == boundary }) else { return }
                let id = derived(saved.id,"anchor:\(boundary.bitPattern)",except:Set(input.map(\.id)))
                let value = try timing.value(saved,at:boundary)
                input.append(.init(id:id,time:boundary,positions:[value],easing:.linear))
            }
            if at > 0 { try anchor(delta > 0 ? cut : clock.seconds(at-1), keepingLeft:true) }
            try anchor(right,keepingLeft:false)
            input.sort { $0.time < $1.time }
        }
        let result = try curve(input,report:&report) { t, seed in
            var k = seed
            k.positions = [try timing.value(saved,at:t)]
            return k
        }
        guard let initial = result.first?.positions.first else { throw Problem.curve }
        row.delta = initial
        row.keys = result.map { .init(id:$0.id,time:$0.time,value:$0.positions[0]) }
    }

    private func privateSteps<Value>(_ keys:[LinkedScene.RigStepKey<Value>],
                                     report:inout Report) -> [LinkedScene.RigStepKey<Value>] {
        // The temporary numeric value is a slot in this array, NOT a
        // Switch child ordinal. The authored UUID/Bool survives unchanged.
        let slots = keys.enumerated().map { index, key in
            Keyframe(id:key.id,time:key.time,value:Double(index),easing:.linear)
        }
        return discrete(slots,report:&report).map {
            .init(id:$0.id,time:$0.time,value:keys[Int($0.value)].value)
        }
    }

    func discrete(_ keys: [Keyframe], report: inout Report) -> [Keyframe] {
        var result: [Keyframe] = []
        var clipped: Keyframe?
        for key in keys {
            if canonical(key.time) < cut { result.append(key); continue }
            if canonical(key.time) < right { clipped = key; report.removed += 1; continue }
            if let clipped, canonical(key.time) > right {
                var held = clipped
                held.time = cut
                result.append(held)
            }
            clipped = nil
            if delta > 0, canonical(key.time) == cut {
                var duplicate = key
                duplicate.time = cut
                duplicate.renew(derived(key.id, "exposure", except: Set(keys.map(\.id))))
                result.append(duplicate)
            }
            var next = key
            next.time = shifted(key.time)
            result.append(next)
        }
        if var clipped { clipped.time = cut; result.append(clipped) }
        if result != keys { report.curves += 1 }
        return result
    }

    func track(_ target: inout Track, name: String, report: inout Report) throws {
        guard !target.keys.isEmpty else { return }
        guard target.modifier == nil, !target.keys.contains(where:{ $0.motion != nil }) else { throw Problem.procedural(name) }
        func check(_ keys: [Keyframe]) throws {
            var last = -1.0, seen = Set<UUID>()
            for key in keys {
                guard key.value.isFinite, (0..<1_000_000).contains(key.time), key.time - last > 1e-9,
                      seen.insert(key.id).inserted else { throw Problem.curve }
                for p in [key.cp1, key.cp2].compactMap({ $0 }) {
                    guard p.x.isFinite, p.y.isFinite else { throw Problem.curve }
                }
                if let w = key.curveWindow {
                    guard w.x >= 0, w.x < w.y, w.y <= 1 else { throw Problem.curve }
                }
                last = key.time
            }
        }
        try check(target.keys)
        if target.isDiscrete {
            target.keys = discrete(target.keys, report: &report)
        } else {
            var source = target
            source.muted = nil // edit authored values even if currently bypassed
            target.keys = try curve(source.keys, report: &report) { t, seed in
                var key = seed
                key.value = source.value(at: t)
                return key
            }
        }
        try check(target.keys)
    }

    func vector(_ layer: inout Layer, report: inout Report) throws {
        if let fx = layer.effects, let keys = fx.keys {
            var result:[LayerEffects.Key] = []
            for slot in LayerEffects.Slot.allCases {
                let samples = keys.filter { $0.slot == slot }
                result += try curve(samples,report:&report) { t, seed in
                    fx.sampled(at:t).state(slot,at:t,mode:seed.mode)
                }
            }
            var changed = fx
            try changed.replaceKeys(result)
            layer.effects = changed.isActive ? changed : nil
        }
        if let points = layer.pointAnimation {
            let values = try curve(points.keys, report: &report) { t, seed -> VectorPointKey in
                guard let coords = points.positions(at: t) else { throw Problem.curve }
                var k = seed
                k.positions = coords
                return k
            }
            layer.pointAnimation?.keys = values
        }
        if let mesh = layer.warpCage {
            let values = try curve(mesh.keys,report:&report) { t,seed -> WarpCageKey in
                guard let frame = mesh.sample(at:t) else { throw Problem.curve }
                var key = seed
                key.controls = frame.controls
                return key
            }
            layer.warpCage?.keys = values
        }
        if var curves = layer.curvers {
            for i in curves.indices {
                let shape = curves[i]
                if let source = shape.axisKeys {
                    curves[i].axisKeys = try curve(source,report:&report) { t, seed -> CurverAxisKey in
                        guard let target = shape.sourceAxis(at:t) else { throw Problem.curve }
                        var key = seed
                        key.points = target.points; key.tensions = target.tensions
                        return key
                    }
                }
                curves[i].keys = try curve(shape.keys, report: &report) { t, seed -> CurverKey in
                    guard let sample = shape.sample(at: t) else { throw Problem.curve }
                    var key = seed
                    key.controls = sample.controls
                    key.widths = sample.widths
                    // A clamped overshoot cannot be the endpoint of an exact
                    // restricted curve. Do not silently change its amplitude.
                    if !seed.hold, seed.nonlinear, t > seed.time,
                       let next = shape.keys.first(where: { $0.time > t }) {
                        let u = seed.easing.phase((t - seed.time) / (next.time - seed.time), within: seed.curveWindow)
                        for (a, b) in zip(seed.widths, next.widths) where !(0.05...8).contains(a + (b - a) * u) {
                            throw Problem.curve
                        }
                    }
                    return key
                }
            }
            layer.curvers = curves
        }
        guard var art = layer.art, art.hasInk || layer.hasPaintKeys || art.hasArtTracks else { return }
        for i in art.shapes.indices {
            let shape = art.shapes[i]
            if var radius = shape.liquidRadiusTrack {
                try track(&radius, name: layer.name, report: &report)
                art.shapes[i].liquidRadiusTrack = radius.isEmpty ? nil : radius
            }
            if var depth = shape.paintOrderTrack {
                try track(&depth, name: layer.name, report: &report)
                art.shapes[i].paintOrderTrack = depth.isEmpty ? nil : depth
            }
            if let style = shape.paintStyle, !style.keys.isEmpty {
                var keys = style.keys
                let hasBase = keys[0].time > 0
                if hasBase { keys.insert(.init(time: 0, gradient: style.base), at: 0) }
                keys = try curve(keys, report: &report) { t, _ in .init(time: t, gradient: style.sample(at: t)) }
                if hasBase, keys.first?.time == 0, keys.first?.gradient == style.base { keys.removeFirst() }
                art.shapes[i].paintStyle?.keys = keys
            }
            guard let ink = shape.ink else { continue }
            if ink.usesTimeNoise {
                throw Problem.procedural(layer.name)
            }
            art.shapes[i].ink?.keys = try curve(ink.keys, report: &report) { t, _ in ink.sample(at: t) }
            if let keys = ink.brushKeys {
                let shifted = try curve(keys, report: &report) { t, _ in ink.brush(at: t) }
                art.shapes[i].ink?.brushKeys = shifted.isEmpty ? nil : shifted
            }
            var output: [InkStop] = []
            let groups = Dictionary(grouping: ink.stops, by: \.command)
            for command in groups.keys.sorted() {
                let group = groups[command] ?? []
                output.append(contentsOf: group.filter { $0.time == nil })
                var keys = group.compactMap { item in item.time.map { InkPoint(time: $0, stop: item) } }
                guard let first = keys.first else { continue }
                let base = ink.stop(command, on: shape, at: nil)
                if first.time > 0 { keys.insert(.init(time: 0, stop: base), at: 0) }
                let values = try curve(keys, report: &report) { t, _ in
                    .init(time: t, stop: ink.stop(command, on: shape, at: t))
                }
                for key in values {
                    var stop = key.stop
                    if first.time > 0 && key.time == 0 && stop.width == base.width && stop.hex == base.hex { continue }
                    stop.time = key.time
                    stop.pressure = nil // a generated time key is never a captured base sample
                    output.append(stop)
                }
            }
            art.shapes[i].ink?.stops = output
        }
        layer.art = art
    }
}

// MARK: PCM-domain edits
private extension TimelineRipple.Splice {
    func audio(_ p: inout Project, report: inout Report) throws {
        typealias Clip = AudioArrangement.Clip
        let hz = 48_000.0
        func frames(_ seconds: Double) -> Int { Int((seconds * hz).rounded()) }
        if var lines = p.voiceCues {
            for i in lines.indices where canonical(lines[i].at) >= cut {
                // Do not silently discard a line just because its speech has
                // not been rendered yet. The user must move/remove it first.
                guard canonical(lines[i].at) >= right else { throw Problem.audio }
                lines[i].at = shifted(lines[i].at)
                guard lines[i].valid, lines[i].at < report.duration else { throw Problem.audio }
                report.clips += 1
            }
            p.voiceCues = lines
        }
        var mix = p.audioArrangement ?? AudioArrangement()
        if let master = p.audio, mix.clips.isEmpty {
            // A legacy single track has no editable source schedule. Preserve
            // the original file as a stem without reading or replacing it.
            let origin = UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0))
            mix.clips = [.init(id: derived(origin, "original", except: []), source: master)]
        }
        guard !mix.clips.isEmpty else { return }
        guard mix.containsCurrentMaster(p.audio) else { throw AudioArrangement.Problem.unpublished }
        guard report.duration <= 120 else { throw AudioArrangement.Problem.duration }
        try mix.validate()
        let a = frames(cut), b = frames(right), after = frames(shifted(right))
        var used = Set(mix.clips.map(\.id))
        var extra: [Clip] = []
        var layers = Set(p.layers.map(\.id))
        let proxies = Dictionary(uniqueKeysWithValues: p.layers.compactMap { l in l.stageLane?.clip.map { ($0, l) } })
        for i in mix.clips.indices {
            let original = mix.clips[i]
            let begin = frames(original.start), length = original.playbackFrames, end = begin + length
            if end <= a { continue }
            report.clips += 1
            if begin >= b {
                mix.clips[i].start = shifted(original.start)
                continue
            }
            // A WSOLA splice is contextual. Rescaling each half independently
            // would change samples around the seam. Whole-clip moves are safe.
            guard original.stretchedSamples == nil else { throw AudioArrangement.Problem.stretchTrim }
            let leftCount = max(0, a - begin)
            let rightCount = max(0, end - b)
            // Keep source files and UUID-addressed control layers intact.
            // Never silently drop a whole audio clip, even a muted stem.
            guard leftCount > 0 || rightCount > 0 else { throw Problem.audio }
            func section(_ start: Int, _ offset: Int, _ count: Int) throws -> Clip {
                var clip = original
                let trim = frames(original.trimIn) + offset
                clip.start = Double(start) / hz
                clip.trimIn = Double(trim) / hz
                clip.length = min(Double(count) / hz, clip.source.duration - clip.trimIn)
                guard clip.length >= 1 / hz, frames(clip.length) == count else { throw Problem.audio }
                clip.fadeIn = min(clip.length, max(0, original.fadeIn - Double(offset) / hz))
                clip.fadeOut = min(clip.length, max(0, original.fadeOut - Double(length - offset - count) / hz))
                if var origin = original.envelope {
                    origin.origin += offset
                    clip.envelope = origin
                } else if original.fadeIn > 0 || original.fadeOut > 0 {
                    // The mixer places its release at the audible tail. A
                    // release clipped by the old project boundary is ambiguous.
                    if original.fadeOut > 0 && end > frames(p.duration) { throw Problem.audio }
                    clip.envelope = .init(origin: offset, count: length, attack: frames(original.fadeIn),
                                          release: frames(original.fadeOut))
                }
                return clip
            }
            if leftCount > 0 { mix.clips[i] = try section(begin, 0, leftCount) }
            if rightCount > 0 {
                var tail = try section(after, b - begin, rightCount)
                if leftCount == 0 {
                    mix.clips[i] = tail
                } else {
                    guard mix.clips.count + extra.count < AudioArrangement.maximumClips else {
                        throw AudioArrangement.Problem.limit
                    }
                    tail.id = derived(original.id, "rightAudio", except: used)
                    used.insert(tail.id)
                    extra.append(tail)
                    // Existing clip indices stay valid for following reviewed
                    // operations. The second proxy is bound by ID, not position.
                    if var proxy = proxies[original.id] {
                        guard p.layers.count < 32_768, p.maxOrder <= Int.max - 10, proxy.childIDs.isEmpty,
                              proxy.parentID == nil, !p.layers.contains(where: { $0.parentID == proxy.id })
                        else { throw Problem.covered(proxy.name) }
                        proxy.id = derived(proxy.id, "rightLane", except: layers)
                        layers.insert(proxy.id)
                        proxy.order = p.maxOrder + 10
                        let stem = String(proxy.name.prefix(36))
                        var name = stem + " · B", number = 2
                        while p.layers.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                            name = stem + " · B\(number)"
                            number += 1
                        }
                        proxy.name = name
                        proxy.stageLane = .audio(clip: tail.id)
                        p.layers.append(proxy)
                    }
                    report.splits += 1
                }
            }
        }
        mix.clips += extra
        mix.needsRender = true
        try mix.validate()
        p.audioArrangement = mix
        report.remix = true
    }
}
