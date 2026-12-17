import Foundation

/// Editor-only tools. All writes stay on PreparedPlan's value copy until accepted.
/// Time inside a block is relative; cel_move and audio editing use absolute clip seconds.
enum StudioWork {
    static let timed = ["link_action", "refresh_action", "save_action"]
    static let instant = StudioProduction.edits + ["apply_action", "point_key", "comp_save", "comp_apply", "comp_restore",
                          "cel_layer", "cel_stamp", "cel_move", "audio_clip"]
    static let presets = instant + timed
    static let instructions = """
    \(StudioProduction.instructions)
    Preview-only in-document tools (never combine with app effects, files, import, export, or project creation):
    - point_key: target vector layer, start, from=zero-based shape index, to=zero-based path command, shape anchor|controlIn|controlOut, moveX/moveY delta in local pixels, or shape capture for a pose key. For a specific frame use hint=frame, value=absolute zero-based frame index on the current project clock, omit start. Exact layer. Never guess point indices: inspect selection or ask.
    - comp_save: target new visibility preset name, optional switchTo comma-separated layer names to isolate. comp_apply: target preset. comp_restore: restore previous eyes. Static, no rendering.
    - save_action: text source name; start seconds and duration inside authored timeline, duration=0 through end. Explicit replacements only. Shared uses change.
    - apply_action: text exact saved source name, start seconds. Independent copy, not a reference. Conflicting whole-track modifiers refuse; use link_action instead.
    - link_action: target existing action clip name, text new placement name, start, duration total, intensity weight 0.1...1, repeatCount 1...20. refresh_action: ONLY on explicit request replace source from authored keys over start and duration; changes every use.
    - cel_layer: target new name for drawing track. cel_stamp: target track, start, shape blank|duplicate|reuse|capture (capture requires switchTo existing vector layer, no overwrite). cel_move: target track, from/to absolute seconds.
    - audio_clip: target existing 1-based mixer index string ONLY; shape gain (value 0...2), pan (-1...1), start (absolute value seconds), mute, unmute, fade (from fade-in and to fade-out seconds), trim (from/to source seconds). Paired movie stems: no start or trim; use an explicit sequence_layer sync move or reviewed videoSync recut. Never read files or print audio. User must mix manually.
    """

    static func valid(_ a: ActionSpec) -> Bool {
        if StudioProduction.edits.contains(a.preset) { return StudioProduction.valid(a) }
        guard a.target.utf8.count <= 512, a.text.utf8.count <= 512, a.switchTo.utf8.count <= 4096,
              a.svg.isEmpty, (1...20).contains(a.repeatCount) else { return false }
        if ["comp_save", "comp_apply", "comp_restore", "cel_layer", "cel_move", "audio_clip"].contains(a.preset),
           a.start != 0 { return false }
        if a.preset == "point_key", !a.hint.isEmpty {
            return a.hint == "frame" && a.start == 0 && a.repeatCount == 1 &&
                Int(exactly:a.value).map { (0..<864_000).contains($0) } == true
        }
        if a.preset == "audio_clip" { return a.text.isEmpty && a.switchTo.isEmpty && a.hint.isEmpty }
        return true
    }

    static func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end: Double, status: String) {
        if StudioProduction.edits.contains(a.preset) { return StudioProduction.apply(a, at: t, in: &p) }
        let target = a.target.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = t + a.duration
        do {
            switch a.preset {
            case "save_action", "apply_action":
                let name = a.text.trimmingCharacters(in:.whitespacesAndNewlines)
                guard StudioSuite.validName(name), name.count <= 64, a.target.isEmpty,
                      a.repeatCount == 1 else { return (t,"bad action source") }
                let clips = p.actionList.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
                if a.preset == "save_action" {
                    guard clips.isEmpty || (clips.count == 1 && clips.first?.name == name),
                          clips.count == 1 || p.actionList.count < 256 else { return (t,"bad action source") }
                    let last = a.duration == 0 ? p.duration : end
                    guard last <= p.duration + 1e-9 else { return (t,"bad action source") }
                    let source = try ActionLibrary.capture(p,name:name,from:t,to:min(last,p.duration))
                    try p.storeAction(source)
                    return (t,"saved action")
                }
                guard clips.count == 1, let clip = clips.first, t + clip.duration <= max(p.duration,600) else { return (t,"bad action source") }
                try ActionLibrary.copyKeys(clip,to:&p,at:t)
                return (t + clip.duration,"copied action")
            case "point_key":
                let instant: Double
                let chosen: Layer?
                if a.hint == "frame" {
                    guard a.start == 0, a.repeatCount == 1, let frame = Int(exactly:a.value),
                          let count = p.frameClock.count(seconds:p.duration), (0..<min(864_000,count)).contains(frame)
                    else { return (t,"bad point frame") }
                    instant = p.frameClock.seconds(frame)
                    chosen = StudioActions.exactLayer(target,in:p)
                } else {
                    guard a.hint.isEmpty else { return (t,"bad point frame") }
                    instant = t; chosen = StudioActions.layer(target,in:p)
                }
                guard let l = chosen, let i = p.layerIndex(l.id), l.kind == .vector,
                      let art = l.vectorArt(at:instant), art.shapes.count <= 4096,
                      art.shapes.reduce(0, { $0 + $1.commands.count }) <= 8192,
                      let ease = Easing(rawValue: a.ease), [.linear, .easeIn, .easeOut, .easeInOut].contains(ease)
                else { return (t, "bad point target") }
                if a.shape == "capture" {
                    guard a.moveX == 0, a.moveY == 0 else { return (t, "bad point target") }
                    try p.layers[i].capturePointKey(at:instant,easing:ease)
                } else {
                    guard let si = Int(exactly: a.from), let ci = Int(exactly: a.to),
                          let role = PointRef.Role(rawValue: a.shape),
                          abs(a.moveX) <= 8192, abs(a.moveY) <= 8192, a.moveX != 0 || a.moveY != 0
                    else { return (t, "bad point offset") }
                    let ref = PointRef(shape: si, command: ci, role: role)
                    guard let point = PointEditing.points(in: art).first(where: { $0.ref == ref }) else {
                        return (t, "bad point target")
                    }
                    try p.layers[i].keyPoint(ref, to: point.position + Vec2(a.moveX, a.moveY), at:instant,easing:ease)
                }
                return (instant,"point key")
            case "comp_save":
                var ids = [UUID]()
                if !a.switchTo.isEmpty {
                    let names = a.switchTo.components(separatedBy: CharacterSet(charactersIn: ",，、"))
                    guard names.count <= 16 else { return (t, "bad comp selection") }
                    ids = names.compactMap { StudioActions.layer($0, in: p)?.id }
                    guard Set(ids).count == names.count else { return (t, "bad comp selection") }
                }
                try p.addLayerComp(name: target, isolating: ids)
                return (t, "saved visibility")
            case "comp_apply":
                let options = p.layerCompList.filter { $0.name.caseInsensitiveCompare(target) == .orderedSame }
                guard options.count == 1, let id = options.first?.id else { return (t, "bad comp selection") }
                try p.applyLayerComp(id: id)
                return (t, "applied visibility")
            case "comp_restore":
                guard target.isEmpty else { return (t, "bad comp selection") }
                try p.restoreLayerComp()
                return (t, "restored visibility")
            case "link_action", "refresh_action":
                let clips = p.actionList.filter { $0.name.caseInsensitiveCompare(target) == .orderedSame }
                guard clips.count == 1, let source = clips.first, (1...120).contains(p.fps),
                      a.duration >= 1 / p.frameRate else { return (t, "bad action source") }
                if a.preset == "link_action" {
                    guard (0.1...1).contains(a.intensity), !a.text.isEmpty else { return (t, "bad action placement") }
                    try p.linkAction(clipID: source.id, name: a.text, start: t, duration: a.duration,
                                     weight: a.intensity, repeats: a.repeatCount)
                    return (end, "linked action")
                }
                try p.updateActionSource(id: source.id, from: t, to: end)
                return (end, "updated action source")
            case "cel_layer":
                guard !p.layers.contains(where: { TargetResolver.normalize($0.name) == TargetResolver.normalize(target) }),
                      p.layers.count < 16_383 else { return (t, "bad cel name") }
                _ = try CelExposure.create(name: target, in: &p)
                return (t, "created drawing track")
            case "cel_stamp", "cel_move":
                guard let l = StudioActions.layer(target, in: p), CelExposure.isTrack(l) else { return (t, "bad cel track") }
                if a.preset == "cel_move" {
                    guard (0...600).contains(a.from), (0...600).contains(a.to), a.from != a.to else { return (t, "bad cel key") }
                    try CelExposure.moveKey(rootID: l.id, from: a.from, to: a.to, in: &p)
                    return (a.to, "moved drawing")
                }
                guard p.layers.count < 16_384 else { return (t, "bad cel key") }
                if a.shape == "capture" {
                    guard let source = StudioActions.layer(a.switchTo, in: p), source.kind == .vector,
                          source.boundBoneIDs.isEmpty else { return (t, "bad cel source") }
                    try CelExposure.capture(vectorID: source.id, rootID: l.id, at: t, in: &p)
                } else {
                    guard let mode = CelExposure.Mode(rawValue: a.shape), a.switchTo.isEmpty else { return (t, "bad cel key") }
                    try CelExposure.stamp(rootID: l.id, at: t, mode: mode, in: &p)
                }
                return (t, "drawing key")
            case "audio_clip":
                guard let n = Int(target), (1...AudioArrangement.maximumClips).contains(n),
                      String(n) == target else { return (t, "bad mixer edit") }
                let i = n - 1
                if (a.shape == "start" || a.shape == "trim"), let mix = p.audioArrangement,
                   mix.clips.indices.contains(i), p.layers.contains(where:{
                       $0.stageLane?.playback?.window?.sound == mix.clips[i].id
                   }) {
                    return (t, "bad mixer edit: 已配对的原声请用“移动音画”或“音画重剪”。")
                }
                switch a.shape {
                case "gain": try AudioArrangement.edit(&p, clipIndex: i, gain: a.value)
                case "pan": try AudioArrangement.edit(&p, clipIndex: i, pan: a.value)
                case "mute", "unmute": try AudioArrangement.edit(&p, clipIndex: i, muted: a.shape == "mute")
                case "start": try AudioArrangement.edit(&p, clipIndex: i, start: a.value)
                case "fade": try AudioArrangement.edit(&p, clipIndex: i, fadeIn: a.from, fadeOut: a.to)
                case "trim": try AudioArrangement.edit(&p, clipIndex: i, trimIn: a.from, length: a.to - a.from)
                default: return (t, "bad mixer edit")
                }
                return (t, "mixer draft")
            default: return (t, "unknown editor tool")
            }
        } catch {
            switch a.preset {
            case "link_action": return (t, "bad action placement")
            case "refresh_action", "save_action", "apply_action":
                if case ActionInstanceError.modifierConflict = error { return (t, "bad action modifier") }
                return (t, "bad action source")
            case "point_key": return (t, "bad point target")
            case "audio_clip": return (t, "bad mixer edit")
            case "cel_layer", "cel_stamp", "cel_move": return (t, "bad cel key")
            default: return (t, "bad comp selection")
            }
        }
    }

    static func detail(_ a: ActionSpec, fallback: String) -> String {
        if StudioProduction.edits.contains(a.preset) { return StudioProduction.detail(a, fallback: fallback) }
        switch a.preset {
        case "point_key":
            let frame = a.hint == "frame" ? "第 \(Int(exactly:a.value) ?? 0) 帧（从 0 开始） · " : ""
            if a.shape == "capture" { return frame + "记录当前路径形状" }
            return frame + "形状 \(a.from) · 命令 \(a.to) · \(a.shape) · Δ(\(a.moveX), \(a.moveY))"
        case "comp_save": return a.switchTo.isEmpty ? "记录当前图层显隐" : "独显：\(a.switchTo.prefix(160))"
        case "comp_apply": return "应用图层显隐组合，动画不变"
        case "comp_restore": return "恢复应用组合之前的显隐"
        case "link_action": return "\(a.text) · 共 \(a.duration) 秒 · 循环 \(a.repeatCount) 次 · 权重 \(a.intensity)"
        case "camera_move":
            let zoom = a.value == 0 ? "" : " · 变焦到 \(a.value) 倍"
            return "\(a.duration) 秒 · 位移 (\(a.moveX), \(a.moveY)) 像素" + zoom
        case "apply_action": return "独立复制「\(a.text)」至主时间线，同一时刻的键会替换，后续源编辑不会同步"
        case "save_action": return "保存或替换「\(a.text.isEmpty ? "action" : a.text)」，已有引用将同步更新"
        case "refresh_action": return "替换 \(a.duration) 秒动作源，所有引用同步更新"
        case "cel_layer": return "在零帧创建空白画格"
        case "cel_stamp": return ["blank":"空白", "duplicate":"复制", "reuse":"复用", "capture":"采集：\(a.switchTo)"][a.shape] ?? ""
        case "cel_move": return "从 \(a.from) 秒移至 \(a.to) 秒"
        case "audio_clip":
            let op = ["gain":"增益", "pan":"声像", "start":"起点", "mute":"静音", "unmute":"解除静音", "fade":"淡入 / 淡出", "trim":"裁切范围"][a.shape] ?? ""
            if ["mute", "unmute"].contains(a.shape) { return op + " · 待手动混音" }
            let value = ["fade", "trim"].contains(a.shape) ? "\(a.from) / \(a.to) 秒" : "\(a.value)"
            return "\(op) \(value) · 待手动混音"
        default:
            if fallback == "ok" { return "时长 \(a.duration) 秒 · 次数 \(a.repeatCount) · 强度 \(a.intensity)" }
            return String(fallback.prefix(160))
        }
    }
}

extension PlannerContext {
    /// Send a small inventory of editable resources, never clip names from the file
    /// picker, filesystem paths, raw SVG or recordings. Time is the edit's true offset.
    mutating func addStudioInventory(_ p: Project, at t: Double) {
        var data = StudioInventory.hints(p) + StudioReadback.hints(p) + StudioCraftReadback.hints(p)
        data.insert(contentsOf:StudioTimeline.hints(p) + StudioSound.hints(p),at:0)
        data.insert(contentsOf:StudioPerformance.hints(p),at:0)
        data.insert(contentsOf:StudioEditorial.hints(p),at:0)
        data += StudioWorkspaceReadback.hints(p,at:t)
        data += StudioDynamicsReadback.hints(p,at:t)
        if let lens = p.camera.multiplane, let rig = lens.camera3D {
            let names = Camera3DEdit.Channel.allCases.map { channel in
                "\(channel.rawValue)=\(rig.sample(channel, at:t))(\(rig.track(channel).keys.count) keys)"
            }.joined(separator: ",")
            data.append("camera3d enabled=\(lens.enabled && rig.enabled) " + names)
        }
        for tip in p.bones.lazy.filter({ $0.ikChain != nil }).prefix(6) {
            if let chain = tip.ikChain {
                let names = tip.ikTargets(at:t).map { entry in
                    (p.bone(entry.id).map { StudioDiscovery.label($0.name) } ?? "?") + String(format:":%.3f",entry.weight)
                }.joined(separator:",")
                data.append("ik_chain \(StudioDiscovery.label(tip.name)): \(chain.count) links, active handles=\(names), influence=\(chain.influence.value(at:t)), cuts=\(chain.cuts.count)")
            }
        }
        data.append(contentsOf: StudioDiscovery.suiteHints(p, at:t))
        let handles = p.bones.lazy.filter(\.isIKTarget).prefix(10).map { StudioDiscovery.label($0.name) }.joined(separator: ",")
        if !handles.isEmpty { data.append("IK handles: " + handles) }
        if !p.actionList.isEmpty {
            let names = p.actionList.prefix(8).map(StudioDiscovery.actionHint)
            data.append("actions: " + names.joined(separator: ", "))
        }
        if !p.actionInstanceList.isEmpty {
            let names = p.actionInstanceList.prefix(6).map { "\($0.name.prefix(40))@\($0.start)s" }
            data.append("placements: " + names.joined(separator: ", "))
        }
        if p.canRestoreLayerComp || !p.layerCompList.isEmpty {
            data.append("comps restore=\(p.canRestoreLayerComp): " + p.layerCompList.prefix(8).map { String($0.name.prefix(48)) }.joined(separator: ", "))
        }
        for l in p.layers.lazy.filter(CelExposure.isTrack).prefix(4) {
            data.append(StudioDiscovery.celHint(l, fps: p.frameRate))
        }
        if let mixer = p.audioArrangement {
            for (i, c) in mixer.clips.prefix(6).enumerated() {
                data.append("audio_clip \(i+1): start=\(c.start) gain=\(c.gain) pan=\(c.pan) muted=\(c.muted) source=\(c.source.duration)s")
            }
        }
        for l in p.layers.lazy.filter({ $0.kind == .vector && ($0.hasPointKeys || $0.tags.contains("stroke")) }).prefix(4) {
            if let shape = l.art?.shapes.first {
                data.append("vector \(l.name.prefix(48)): shape 0 has \(shape.commands.count) commands, point keys=\(l.pointAnimation?.keys.count ?? 0)")
            }
        }
        data.append(contentsOf: StudioDiscovery.productionHints(p))
        if !data.isEmpty || t != 0 { data.insert("edit starts at \(t)s", at: 0) }
        studioHints.insert(contentsOf: data, at: 0)
    }

    mutating func addEditorSelection(_ p: Project, layerID: UUID?, point: PointRef?, at t: Double) {
        guard let id = layerID, let l = p.layer(id) else { return }
        var selection = "selected layer \(l.name.prefix(64)) id=\(id.uuidString)"
        if let r = point, let art = l.vectorArt(at: t), art.shapes.indices.contains(r.shape),
           art.shapes[r.shape].commands.indices.contains(r.command) {
            let cmd = art.shapes[r.shape].commands[r.command]
            let part = VectorArt(shapes: [VectorShape(fillHex: "", commands: [cmd])])
            if let pt = PointEditing.points(in: part).first(where: { $0.ref.role == r.role }) {
                selection = "selected point from=\(r.shape) to=\(r.command) shape=\(r.role.rawValue) "
                    + "local=(\(pt.position.x),\(pt.position.y)) " + selection
            }
        }
        if l.kind == .vector { studioHints.insert(StudioDiscovery.vectorHint(l), at: 0) }
        if CelExposure.isTrack(l) { studioHints.insert(StudioDiscovery.celHint(l, fps: p.frameRate), at: 0) }
        studioHints.insert(selection, at: 0)
    }
}

extension StudioWork {
    /// Stage all extra time maps before editing any live track. A compressed exposure
    /// that would land on another frame is not a licence to throw a drawing away.
    static func retimeExtra(_ p: inout Project, map: (Double) -> Double) -> Bool {
        var placements = p.actionInstances
        if var items = placements {
            for i in items.indices {
                let start = map(items[i].start), end = map(items[i].end)
                guard end < 1_000_000, end - start >= 1e-6 else { return false }
                items[i].start = start; items[i].duration = end - start
            }
            placements = items
        }
        var curves = [Int: VectorPointAnimation](), cells = [Int: Track]()
        for i in p.layers.indices {
            if var animation = p.layers[i].pointAnimation {
                var previous = -1.0
                for j in animation.keys.indices {
                    let t = map(animation.keys[j].time)
                    guard t < 1_000_000, t - previous > 1e-7 else { return false }
                    animation.keys[j].time = t; previous = t
                }
                curves[i] = animation
            }
            guard CelExposure.isTrack(p.layers[i]) else { continue }
            var track = p.layers[i].anim.switchIndex
            let fps = max(1,p.frameRate)
            var previous = -1.0
            for j in track.keys.indices {
                let t = (map(track.keys[j].time) * fps).rounded() / fps
                guard t < 1_000_000, t > previous else { return false }
                track.keys[j].time = t; previous = t
            }
            cells[i] = track
        }
        // Keep simultaneity of hierarchy switches across bones. A collapsed
        // event could otherwise turn a valid hand-off into a parent cycle.
        var draft = p
        for i in draft.bones.indices {
            guard var cuts = draft.bones[i].parentCuts else { continue }
            for j in cuts.indices { cuts[j].time = map(cuts[j].time) }
            draft.bones[i].parentCuts = cuts
        }
        do {
            try draft.validateParentCuts()
            let boneIDs = Set(draft.bones.map(\.id))
            for i in draft.layers.indices {
                try draft.layers[i].effects?.mapEffectTimes(map)
                if var mesh = draft.layers[i].warpCage {
                    for k in mesh.keys.indices { mesh.keys[k].time = map(mesh.keys[k].time) }
                    try mesh.validate(boneIDs:boneIDs)
                    draft.layers[i].warpCage = mesh
                }
                if var f = draft.layers[i].pathFollow {
                    for k in f.progress.keys.indices { f.progress.keys[k].time = map(f.progress.keys[k].time) }
                    draft.layers[i].pathFollow = f
                }
                if var tracks = draft.layers[i].curvers {
                    for index in tracks.indices {
                        var track = tracks[index]
                        for k in track.keys.indices { track.keys[k].time = map(track.keys[k].time) }
                        if var source = track.axisKeys {
                            for k in source.indices { source[k].time = map(source[k].time) }
                            track.axisKeys = source
                        }
                        try track.validate(boneIDs:boneIDs)
                        tracks[index] = track
                    }
                    draft.layers[i].curvers = tracks
                }
                guard var art = draft.layers[i].art, art.hasInk || art.hasArtTracks else { continue }
                for j in art.shapes.indices {
                    if var track = art.shapes[j].liquidRadiusTrack {
                        for k in track.keys.indices { track.keys[k].time = map(track.keys[k].time) }
                        art.shapes[j].liquidRadiusTrack = track
                    }
                    if var track = art.shapes[j].paintOrderTrack {
                        for k in track.keys.indices { track.keys[k].time = map(track.keys[k].time) }
                        art.shapes[j].paintOrderTrack = track
                    }
                    guard var profile = art.shapes[j].ink else { continue }
                    for k in profile.stops.indices {
                        if let t = profile.stops[k].time { profile.stops[k].time = map(t) }
                    }
                    for k in profile.keys.indices { profile.keys[k].time = map(profile.keys[k].time) }
                    if var keys = profile.brushKeys {
                        for k in keys.indices { keys[k].time = map(keys[k].time) }
                        profile.brushKeys = keys
                    }
                    art.shapes[j].ink = profile
                }
                try art.validateInk()
                try art.validateArtTracks()
                draft.layers[i].art = art
            }
            try draft.validatePathFollows()
        } catch { return false }
        p = draft
        p.actionInstances = placements
        for (i, track) in curves { p.layers[i].pointAnimation = track }
        for (i, track) in cells { p.layers[i].anim.switchIndex = track }
        return true
    }

    static func validCelTracks(_ p: Project) -> Bool {
        for l in p.layers where CelExposure.isTrack(l) {
            let track = l.anim.switchIndex
            guard track.isDiscrete, track.keys.first?.time == 0, track.keys.first?.value == track.defaultValue else { return false }
            var previous = -1.0
            for key in track.keys {
                guard key.time > previous, let child = Int(exactly: key.value),
                      l.childIDs.indices.contains(child) else { return false }
                previous = key.time
            }
        }
        return true
    }
}


/// Capture one existing preset from the current document's raw eye flags,
/// exactly like LayerCompsSheet. It never applies the preset or changes a
/// layer's visible state, opacity, animation, or pending restore snapshot.
struct StudioLayerCompUpdate: StudioOperation {
    static let id = "comp_update"
    static let example = "更新图层组合 《夜景》 用当前显隐"
    static let help = "请单独指定已有组合，例如「" + example + "」。只更新记录，不切换画面。"
    let rawValue = Self.id
    let title = "更新图层组合"
    let spec = "Only on the exact standalone 更新图层组合 《NAME》 用当前显隐. target exact existing preset name; no other fields. Snapshot current authored eyes into this one preset, including new layers, dropping missing ones. Never apply it or alter the scene. Use inspect_layer_comp_update before and after; local approval required."
    let requiredNumbers: [ActionSpec.CodingKeys] = []
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    func prerequisite(in p:Project) -> String? {
        p.layerCompList.isEmpty || p.layers.isEmpty ? "needs_layer_comp_and_layers" : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target),
              LayerComp.cleanName(a.target) == a.target else { return false }
        var canonical = ActionSpec()
        canonical.preset = rawValue; canonical.target = a.target
        return canonical == a
    }

    static func claims(_ text:String) -> Bool { text.hasPrefix("更新图层组合") }
    static func command(_ text:String) -> ActionSpec? {
        let s = text.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。.!！")))
        guard let m = StudioPhrases.match(#"更新图层组合\s*《([^《》;；\n]{1,80})》\s*用当前显隐"#,s) else { return nil }
        var result = ActionSpec()
        result.preset = id; result.target = m[1]
        return Self().valid(result) ? result : nil
    }

    struct Row {
        let comp:LayerComp
        let live:[UUID:Bool]
        var added:Int { live.keys.filter { comp.visibility[$0] == nil }.count }
        var missing:Int { comp.visibility.keys.filter { live[$0] == nil }.count }
        var changed:Int {
            live.filter { entry in
                comp.visibility[entry.key].map { $0 != entry.value } == true
            }.count
        }
        var matches:Bool { comp.visibility == live }
        init?(_ a:ActionSpec,in p:Project) {
            guard StudioLayerCompUpdate().valid(a), !p.layers.isEmpty, p.layers.count <= LayerComp.maxLayers else { return nil }
            let found = p.layerCompList.filter { $0.name == a.target }
            guard found.count == 1, let comp = found.first,
                  p.layerCompList.filter({ $0.id == comp.id }).count == 1 else { return nil }
            var live = [UUID:Bool](minimumCapacity:p.layers.count)
            for layer in p.layers {
                guard live.updateValue(layer.visible,forKey:layer.id) == nil else { return nil }
            }
            self.comp = comp; self.live = live
        }
    }

    func detail(_ a:ActionSpec,result:String) -> String { result }
    func apply(_ a:ActionSpec,at t:Double,in p:inout Project) -> (end:Double,status:String) {
        let refusal = "bad comp_update"
        guard t.isFinite, (0...min(3600,p.duration)).contains(t), let row = Row(a,in:p) else {
            return (t,refusal)
        }
        guard !row.matches else { return (t,"bad unchanged edit") }
        var draft = p
        do {
            try draft.updateLayerComp(id:row.comp.id)
            try ProjectFile.validate(draft)
        } catch { return (t,refusal + ": " + error.localizedDescription) }
        p = draft
        return (t,"只更新图层组合记录 · 显隐变化 \(row.changed) · 新增 \(row.added) 层 · 移除 \(row.missing) 条失效记录 · 不切换画面")
    }

    static func verifies(_ a:ActionSpec,before:Project,after:Project) -> Bool {
        guard let row = Row(a,in:before), !row.matches,
              let result = Row(a,in:after), result.comp.id == row.comp.id, result.live == row.live, result.matches else { return false }
        // Verify the whole project rather than trusting a matching count or
        // opening the new preset. Applying it would change live scene state.
        var expected = before
        guard (try? expected.updateLayerComp(id:row.comp.id)) != nil else { return false }
        return expected == after
    }
}

/// Edit one existing angle group, never a newly inferred group. The native
/// editor may intentionally delete cuts when removing a member; this route
/// must prove it can preserve every cut and the default before proposing it.
struct StudioRigGroupEdit: StudioOperation {
    static let id = "rig_group_edit"
    static let example = "编辑骨架组 《主角》 加入 《背面》"
    static let help = "单独发送「" + example + "」，也可将“加入”换成“移出”或“改名”。移出前请先核对默认角度与所有切点。"
    let rawValue = Self.id
    let title = "编辑骨架组"
    let spec = "Exact standalone 编辑骨架组 《GROUP》 加入|移出|改名 《NAME》. target original local group name; shape add|remove|rename respectively; switchTo exact existing local bone name (rename: new group name). No new roots, no cuts or default changes. Never remove a referenced member. Use inspect_rig_group_edit before and after. Local approval required."
    let requiredNumbers: [ActionSpec.CodingKeys] = []
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    func prerequisite(in p:Project) -> String? {
        let owned = Set(p.linkedSceneList.flatMap { $0.rigs.values })
        let source = Set(p.liveRigReferences.flatMap { $0.rigs.keys })
        return p.rigSetList.contains { !owned.contains($0.id) && !source.contains($0.id) } ? nil : "needs_local_rig_set"
    }

    static func claims(_ text:String) -> Bool {
        text.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("编辑骨架组")
    }
    static func command(_ text:String) -> ActionSpec? {
        let s = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard s.utf8.count <= 1024, s.rangeOfCharacter(from:.newlines) == nil,
              let m = StudioPhrases.match(#"编辑骨架组\s*《([^《》;；]{1,80})》\s*(加入|移出|改名)\s*《([^《》;；]{1,80})》[。.!！]?"#,s) else { return nil }
        var a = ActionSpec()
        a.preset = id; a.target = m[1]; a.switchTo = m[3]
        a.shape = m[2] == "加入" ? "add" : (m[2] == "移出" ? "remove" : "rename")
        return Self().valid(a) ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard a.preset == rawValue, ["add","remove","rename"].contains(a.shape),
              a.target.count <= 48, a.switchTo.count <= (a.shape == "rename" ? 48 : 80),
              [a.target,a.switchTo].allSatisfy({ label in
                  StudioSuite.validName(label) && label.utf8.count <= 384 &&
                  label.rangeOfCharacter(from:CharacterSet(charactersIn:"《》").union(.newlines)) == nil &&
                  !label.unicodeScalars.contains(where:{ $0.properties.isBidiControl })
              }) else { return false }
        var c = ActionSpec()
        c.preset = rawValue; c.target = a.target; c.shape = a.shape; c.switchTo = a.switchTo
        return c == a
    }

    struct Row {
        let index:Int
        let group:RigSet
        let member:UUID?
        let changed:RigSet
        init?(_ a:ActionSpec,in p:Project) {
            guard StudioRigGroupEdit().valid(a) else { return nil }
            let groups = p.rigSetList
            let hits = groups.indices.filter { groups[$0].name.caseInsensitiveCompare(a.target) == .orderedSame }
            guard hits.count == 1, let index = hits.first, groups[index].name == a.target else { return nil }
            let old = groups[index]
            var next = old
            var selected:UUID?
            if a.shape == "rename" {
                guard old.name != a.switchTo,
                      !groups.contains(where:{ $0.id != old.id && $0.name.caseInsensitiveCompare(a.switchTo) == .orderedSame })
                else { return nil }
                next.name = a.switchTo
            } else {
                // Do not fall back to aliases, selection, first match, or #N.
                let matches = p.bones.filter { $0.name.caseInsensitiveCompare(a.switchTo) == .orderedSame }
                guard matches.count == 1, let bone = matches.first, bone.name == a.switchTo,
                      !bone.isIKTarget, !bone.tags.contains("turn:bridge") else { return nil }
                selected = bone.id
                if a.shape == "add" {
                    guard old.rootIDs.count < 16, !old.rootIDs.contains(bone.id) else { return nil }
                    next.rootIDs.append(bone.id)
                } else {
                    guard old.rootIDs.count > 2, let i = old.rootIDs.firstIndex(of:bone.id),
                          old.initialRootID != bone.id, !old.switches.contains(where:{ $0.rootID == bone.id }) else { return nil }
                    next.rootIDs.remove(at:i)
                }
            }
            // A branch edit must not control or implicitly refresh a file
            // reference, live source or private replica through a descendant.
            if !p.linkedSceneList.isEmpty {
                guard let tree = try? RigPartition(p) else { return nil }
                let roots = Set(old.rootIDs + next.rootIDs)
                var protected = Set<UUID>()
                for link in p.linkedSceneList {
                    guard !link.rigs.values.contains(old.id), !(link.isLiveRig && link.rigs[old.id] != nil) else { return nil }
                    protected.formUnion(link.bones.values)
                    if link.isLiveRig { protected.formUnion(link.bones.keys) }
                }
                guard !protected.contains(where:{ id in roots.contains(where:{ tree.contains(id,under:$0) }) }) else { return nil }
            }
            // Independent expected value: mutate only the requested field.
            // validateRigSets checks nested ownership, IK, parent cuts, facing
            // tags, distinct IDs, and cuts beyond a temporarily shorter reel.
            var expected = p
            expected.rigSets?[index] = next
            guard (try? expected.validateRigSets()) != nil else { return nil }
            self.index = index; group = old; member = selected; changed = next
        }

        func matches(_ result:Project,from source:Project) -> Bool {
            var expected = source
            expected.rigSets?[index] = changed
            return expected == result
        }
    }

    static func verifies(_ a:ActionSpec,before:Project,after:Project) -> Bool {
        Row(a,in:before)?.matches(after,from:before) == true
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
    func apply(_ a:ActionSpec,at t:Double,in p:inout Project) -> (end:Double,status:String) {
        let refusal = "bad rig_group_edit"
        guard t.isFinite, (0...min(3600,p.duration)).contains(t), let row = Row(a,in:p) else { return (t,refusal) }
        var draft = p
        do {
            try draft.editRigSet(id:row.group.id,name:row.changed.name,roots:row.changed.rootIDs,initial:row.group.initialRootID)
            guard row.matches(draft,from:p) else { return (t,refusal) }
            try ProjectFile.validate(draft)
        } catch { return (t,refusal) }
        let verb = a.shape == "rename" ? "改名为" : (a.shape == "add" ? "加入" : "移出")
        let effect = a.shape == "rename" ? "不改变画面" :
            (a.shape == "add" ? "新成员随组切换，当前未被选中" : "不删除骨骼或画稿，移出后不再受本组显隐控制")
        p = draft
        return (t,"《\(a.target)》\(verb)《\(a.switchTo)》 · 成员 \(row.group.rootIDs.count)→\(row.changed.rootIDs.count) · 保留默认角度及 \(row.group.switches.count) 个切点 · \(effect)")
    }
}
