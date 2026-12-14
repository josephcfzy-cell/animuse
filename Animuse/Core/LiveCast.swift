import Foundation

/// No capture APIs in this module. The adapter supplies a *single* monotonic
/// callback time for the entire cast. Only generated action curves are saved.
enum LiveCast {
    typealias FP = FacePerformance
    typealias Route = FP.Route
    typealias Signal = FP.Signal

    enum Issue: LocalizedError {
        case cast, sharedTarget, sharedMic, retake, packet, slot, aborted
        var errorDescription: String? {
            switch self {
            case .cast: return "需要 2 至 4 条独立绑定。请检查头骨、眼口换图或控制骨。"
            case .sharedTarget: return "同一个目标不能分给两条轨道。请检查骨骼和切换层。"
            case .sharedMic: return "同一麦克风只可绑定一条轨道。"
            case .retake: return "补录必须覆盖原片的整段时间。已保留上一次预演。"
            case .packet: return "合演包无效、超限或版本不受支持。"
            case .slot: return "合演包与当前绑定不匹配。请按文件的角色顺序绑定对应通道。"
            case .aborted: return "输入已中断，请重新启动全部所选来源。"
            }
        }
    }

    struct Draft {
        let base: Project
        let project: Project
        let routes: [Route]
        let clips: [ActionClip]
        let start: Double
        let frames: Int
        let keyCount: Int
        var duration: Double { base.frameClock.seconds(frames) }

        /// Auditioning only. Muting here never changes the draft to be committed.
        func preview(muting: Set<Int>) -> Project {
            guard !muting.isEmpty else { return project }
            let ids = Set(clips.indices.filter(muting.contains).map { clips[$0].id })
            var copy = project
            copy.actionInstances = project.actionInstanceList.map { item in
                var item = item
                if ids.contains(item.clipID) { item.muted = true }
                return item
            }
            return copy
        }
    }

    /// Child drawings, rather than the switch group itself, are commonly
    /// bound to a head. Never pair different characters by array position/name.
    static func suggested(_ p: Project, head: UUID, source: FP.Source = .touch) -> Route {
        var route = Route(source: source)
        func pick(_ token: String) -> Layer? {
            let matches = p.layers.filter { layer in
                guard layer.kind == .switchLayer, !CelExposure.isTrack(layer),
                      layer.name.lowercased() == token || layer.tags.contains(token),
                      layer.childIDs.count >= 2 else { return false }
                let bindings = Set(layer.boundBoneIDs + layer.childIDs.flatMap { p.layer($0)?.boundBoneIDs ?? [] })
                return bindings == [head]
            }
            return matches.count == 1 ? matches[0] : nil
        }
        if source != .microphone {
            route.head = head
            route.mapEyes(pick("eyes"), project: p)
        }
        route.mapMouth(pick("mouth"), project: p)
        return route
    }

    static func heads(in p: Project) -> [UUID] {
        p.bones.filter { $0.tags.contains("head") || $0.name.lowercased() == "head" }.map(\.id)
    }

    @discardableResult
    static func preflight(_ routes: [Route], in p: Project, start: Double, name: String) throws -> [String] {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...4).contains(routes.count), !clean.isEmpty, clean.count <= 40 else { throw Issue.cast }
        guard routes.filter({ $0.source == .microphone }).count <= 1 else { throw Issue.sharedMic }
        let linked = p.linkedSceneList.reduce(0) { $0 + ($1.actionPlayback?.instances.count ?? 0) }
        guard p.actionList.count + routes.count <= 256,
              p.actionInstanceList.count + linked + routes.count <= 256 else { throw FP.Issue.budget }
        var bones = Set<UUID>(), layers = Set<UUID>()
        return try routes.enumerated().map { index, route in
            guard route.button == nil else { throw Issue.cast }
            let work = try FP.preflight(in: p, route: route, start: start, name: clean + " · " + String(index + 1))
            for id in [route.head, route.dial].compactMap({ $0 }) {
                guard bones.insert(id).inserted else { throw Issue.sharedTarget }
            }
            for id in [route.eyes, route.mouth].compactMap({ $0 }) {
                guard layers.insert(id).inserted else { throw Issue.sharedTarget }
            }
            return work
        }
    }

    /// A failed tick permanently invalidates the current capture. A stale
    /// device cannot leave three apparently complete actors and one bad lane.
    struct Session {
        private(set) var runs: [FP.Rehearsal]
        private(set) var recording = false
        private(set) var failed = false
        var ready: Bool { !failed && runs.allSatisfy(\.ready) }
        var canRecord: Bool { ready && runs.allSatisfy(\.canRecord) }
        var elapsed: Double { runs.map(\.elapsed).min() ?? 0 }

        init(routes: [Route], now: Double) throws {
            guard (1...4).contains(routes.count), now.isFinite, now >= 0 else { throw Issue.cast }
            runs = routes.map { FP.Rehearsal(route: $0, now: now) }
        }

        mutating func calibrate(at time: Double) throws {
            guard !recording, ready else { throw FP.Issue.noSignal }
            var copy = runs
            for i in copy.indices where copy[i].route.source == .face { try copy[i].calibrate(at: time) }
            runs = copy
        }

        mutating func begin(at time: Double) throws {
            guard canRecord else { throw FP.Issue.noSignal }
            var copy = runs
            for i in copy.indices { try copy[i].begin(at: time) }
            runs = copy; recording = true
        }

        @discardableResult
        mutating func receive(_ inputs: [Signal?], at time: Double) throws -> Bool {
            guard !failed else { throw Issue.aborted }
            do {
                guard inputs.count == runs.count else { throw Issue.cast }
                var more = true
                for i in runs.indices {
                    let moving = try runs[i].receive(inputs[i], at: time)
                    if !moving { more = false }
                }
                return more
            } catch {
                failed = true
                throw error
            }
        }

        func frame(in background: Project, at playhead: Double) throws -> Project {
            guard ready else { throw FP.Issue.noSignal }
            var project = background
            for run in runs {
                project = try FP.live(in: project, route: run.route, signal: run.value, at: playhead)
            }
            return project
        }

        func complete(at time: Double) throws -> [FP.Recorder] {
            guard !failed, recording else { throw Issue.aborted }
            return try runs.map { try $0.complete(at: time) }
        }
    }

    static func prepare(in p: Project, recordings: [FP.Recorder], start: Double, name: String) throws -> Draft {
        let routes = recordings.map(\.route)
        let names = try preflight(routes, in: p, start: start, name: name)
        let end = recordings.map { $0.samples.last?.time ?? 0 }.min() ?? 0
        var result = p, clips = [ActionClip](), keyCount = 0, frames = 0, placement = 0.0
        for i in recordings.indices {
            let record = try FP.prefix(recordings[i], through: end)
            let draft = try FP.prepare(in: result, recording: record, start: start, name: names[i])
            guard let clip = draft.project.actionList.last, clip.id == draft.clipID else { throw Issue.cast }
            result = draft.project
            clips.append(clip); keyCount += draft.keyCount
            frames = draft.frames; placement = draft.start
        }
        return Draft(base: p, project: result, routes: routes, clips: clips, start: placement,
                     frames: frames, keyCount: keyCount)
    }

    /// Full-length punch-in for exactly one actor over the approved guide.
    /// Preserve *all* old clip/placement IDs, and all keys in every other lane.
    static func replace(_ index: Int, in guide: Draft, recording: FP.Recorder) throws -> Draft {
        guard guide.routes.indices.contains(index), recording.route == guide.routes[index],
              let last = recording.samples.last, last.time >= 0.1,
              (last.time * guide.base.frameRate).rounded() >= Double(guide.frames) else { throw Issue.retake }
        let cut = try FP.prefix(recording, through: min(last.time, max(0.1, guide.duration)))
        let take = try FP.prepare(in: guide.base, recording: cut, start: guide.start, name: guide.clips[index].name)
        guard take.frames == guide.frames, var new = take.project.actionList.last,
              new.id == take.clipID else { throw Issue.retake }
        var clips = guide.clips
        var project = guide.project
        new.id = clips[index].id
        try project.replaceActionSource(new)
        clips[index] = new
        return Draft(base: guide.base, project: project, routes: guide.routes, clips: clips, start: guide.start,
                     frames: guide.frames, keyCount: clips.reduce(0) { $0 + countKeys($1) })
    }

    static func countKeys(_ clip: ActionClip) -> Int {
        let bones = clip.bones.values.reduce(0) { $0 + $1.rotation.keys.count }
        return clip.layers.values.reduce(bones) { $0 + $1.x.keys.count + $1.y.keys.count + $1.switchIndex.keys.count }
    }

    static func rehearsal(in p: Project, routes: [Route], start: Double, name: String) throws -> Draft {
        try preflight(routes, in: p, start: start, name: name)
        // Build staggered expression and turn cues, not duplicated single-face motion.
        let pattern = FP.calibrationTake()
        var recordings = routes.map { FP.Recorder(route: $0) }
        for i in pattern.indices {
            for j in routes.indices {
                let k = (i + j * 31) % pattern.count
                var v = pattern[k].value
                if j % 2 == 1 { v.roll = -v.roll; v.horizontal = -v.horizontal }
                if routes[j].source == .microphone { v = Signal(jaw: v.jaw) }
                try recordings[j].append(v, at: pattern[i].time)
            }
        }
        return try prepare(in: p, recordings: recordings, start: start, name: name)
    }

    /// AI may only request numeric, synthetic rehearsal. No device actions,
    /// I/O, virtual camera, actor substitution or implicit resource creation.
    @discardableResult
    static func demo(in p: inout Project, start: Double, name: String, heads: [UUID] = []) throws -> Int {
        let roles = heads.isEmpty ? self.heads(in: p) : heads
        guard (2...4).contains(roles.count), Set(roles).count == roles.count else { throw Issue.cast }
        let routes = roles.map { suggested(p, head: $0) }
        let result = try rehearsal(in: p, routes: routes, start: start, name: name.isEmpty ? "多人排练" : name)
        p = result.project
        return result.keyCount
    }
}
