import Foundation

/// Professional chat edits share the same copy-on-write transaction as other scene actions.
/// No file operations, model calls, or renderer-only side channel: these are editable native tracks.
enum StudioActions {
    static let instructions = """
    Native studio tools (use exact names, not guesses; if ambiguous ask, actions=[]). For these tools only, identify duplicate names in project insertion order with #1, #2, etc. only when explicitly specified, e.g. head#2.
    Editor only, never combine these seven tools with export, app effects, project, import or external sources:
    - rig_set: target new group name, switchTo comma-separated existing distinct bone roots (2...16, first default). Static. No overlapping members within a set; nested groups must be contained within one existing branch. rig_cut: target existing group, switchTo member root at start.
    - rig_duplicate: only if explicitly asked to copy a rig. target existing branch, switchTo unique new root name, text group name (same as original group if present), start. One copy per request. Duplicate selects an editable copy, NOT a newly drawn view. It does not copy Action placements. A placement driving copied tracks at the cut blocks duplication; do not mute or retime it automatically.
    - plane_depth: target layer, value 2...100 metres OR shape inherit. Static; enables depth. An isolated group anchors its external slot, while children retain individual projected depths. Alternatively ONLY standalone 图层纵深 NAME 第F至G帧 到D米: shape travel, target NAME, from F and to G absolute zero-based integer frames, value D metres. Linear; hold before and after; no overwrite. On existing travel, 图层纵深 NAME 第F帧 加键到D米 / 改键到D米 / 删键 uses shape addStop / editStop / dropStop respectively, target NAME, from F, value D except omit value for dropStop. Never substitute an operation. 2–16 keys; first fixed. 移除图层纵深 NAME uses shape removeTravel and target only. Requires active multiplane to write, local unbound root art, no masks. Use inspect_layer_pose at time 0 on target before and after.
    - multiplane: static shape on|off, distance (sort by 3D eye-to-transformed-layer-origin distance) or depth (restore Z order); sorting enables depth and never changes focus. Or shape aperture (value 0...36) or perspective (value 0...1). For a local isolated group only, set target=group and shape distance|depth|authored|inherit to control its child order, not its own slot. Finite-pupil masked optics require the exact standalone order command and the verify_with readback; real distance is re-evaluated per raw pupil ray on this raster backend.
    - rack_focus: animate focus in metres to value 2...100 OR to target layer depth. Optional from metres else current. start, duration, ease. Requires nonzero legacy aperture or a valid depth_lens.
    - follow_path: bake target unbound layer pivot (shape layer) or root bone head (shape root) along switchTo single static vector stroke, same parent, duration <=30. Optional hint tangent on layers, rotate offset degrees. from/to normalized along stroke e.g. 1 to 0 reverse. Use ease linear for constant speed.
    Never run linked asset refresh or a render queue via chat. Only propose a split sequence for saved layer comps as specified below.
    - freeze_keys: shape bone|layer|camera|allBones; target required for bone/layer. Stamp current transform keys at start, NOT an interval hold.
    - camera_move: moveX/moveY camera-center deltas in pixels; value optional final zoom 0.1...8; start, duration, ease. Changes requested axes only.
    - follow_through: bake target bone's existing keyed rotation onto switchTo bone for duration, starting at start. value is signed whole frame delay (positive lag, negative lead, max 120), intensity gain 0.1...3, hint inverse for opposite rotation. Animate source first.
    - smartbone: target driver bone; switchTo destination name. shape layerSwitch|boneRotation|layerX|layerY|layerScale|layerOpacity. from/to driver degrees (default -45...45), rotate/moveX neutral/peak output. Continuous output starts at midpoint of input range; neutral 0 for angle/translation, 1 for scale/opacity. Use unkeyed continuous destinations.
    - iktarget: target forearm or shin. autorig: target image; autoweights: target bound layer, value smoothing passes, hint mirror. cutout: target image.
    - modifier: target bone, switchTo rotation|x|y|scale, shape oscillate|bounce|noise|smooth|clear. retime: from/to absolute seconds, value speed multiplier; transforms animation and markers ONLY, never audio. Do not combine retime with speed or clip for one edit.
    - blend: target layer, shape normal|multiply|screen|add|darken|lighten|overlay|hard-light|soft-light|color-dodge|color-burn|difference|exclusion|hue|saturation|color|luminosity. mask: target content layer, switchTo mask-source drawable (will be hidden).
    Example action: {"preset":"follow_through","target":"spine","switchTo":"head","start":0,"duration":2,"value":3,"intensity":0.4}
    """

    // Exact names/UUIDs plus a small set of body aliases. In particular, an unknown target
    // containing "head" must NOT write the first character's head on a multi-character stage.
    private static let boneNames: [String: String] = [
        "头": "head", "头部": "head", "脑袋": "head", "脖子": "head",
        "身体": "hips", "腰": "hips", "臀": "hips", "root": "hips", "body": "hips",
        "胸": "spine", "胸部": "spine", "脊椎": "spine", "脊柱": "spine", "躯干": "spine", "chest": "spine",
        "左手": "arm_l_fore", "左前臂": "arm_l_fore", "左小臂": "arm_l_fore", "left_forearm": "arm_l_fore",
        "右手": "arm_r_fore", "右前臂": "arm_r_fore", "右小臂": "arm_r_fore", "right_forearm": "arm_r_fore",
        "左上臂": "arm_l_upper", "右上臂": "arm_r_upper",
        "左大腿": "leg_l_upper", "右大腿": "leg_r_upper",
        "左脚": "leg_l_lower", "左小腿": "leg_l_lower", "left_shin": "leg_l_lower",
        "右脚": "leg_r_lower", "右小腿": "leg_r_lower", "right_shin": "leg_r_lower"
    ]
    private static let layerNames = [
        "头": "head", "头部": "head", "身体": "body", "眼": "eyes", "眼睛": "eyes", "嘴": "mouth",
        "嘴巴": "mouth", "左手": "hand_left", "右手": "hand_right", "衣服": "outfit", "帽子": "hat", "眼镜": "glasses"
    ]
    private static func resolve<T>(_ name: String, in items: [T], id: KeyPath<T, UUID>,
                                   label: KeyPath<T, String>, aliases: [String: String]) -> T? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let uuid = UUID(uuidString: trimmed) { return items.first { $0[keyPath: id] == uuid } }
        let wanted = TargetResolver.normalize(trimmed)
        let matches = items.filter { TargetResolver.normalize($0[keyPath: label]) == wanted }
        if !matches.isEmpty { return matches.count == 1 ? matches[0] : nil }
        if let hash = wanted.lastIndex(of: "#"), let n = Int(wanted[wanted.index(after: hash)...]), n > 0 {
            let base = String(wanted[..<hash])
            let named = items.filter { TargetResolver.normalize($0[keyPath: label]) == base }
            if named.count >= n { return named[n - 1] }
            return nil
        }
        guard let alias = aliases[wanted] else { return nil }
        let found = items.filter { TargetResolver.normalize($0[keyPath: label]) == alias }
        return found.count == 1 ? found[0] : nil
    }
    static func exactBone(_ name: String, in p: Project) -> Bone? {
        resolve(name, in: p.bones, id: \.id, label: \.name, aliases: [:])
    }
    static func exactLayer(_ name: String, in p: Project) -> Layer? {
        resolve(name, in: p.layers, id: \.id, label: \.name, aliases: [:])
    }
    static func exactRigSource(_ name:String, in p:Project) -> Layer? {
        // Copied children intentionally have the same display names as the
        // original. Resolve unique top-level identity before testing rig
        // capability; a selected cached actor is addressed by its file
        // wrapper, never a nested child, ordinal, fuzzy alias or live copy.
        let target = name.trimmingCharacters(in:.whitespacesAndNewlines)
        if let id = UUID(uuidString:target) {
            guard let candidate = p.layer(id), p.mayReferenceRig(candidate) else { return nil }
            return candidate
        }
        let candidates = p.layers.filter { $0.parentID == nil && $0.name == target }
        guard candidates.count == 1, let candidate = candidates.first, p.mayReferenceRig(candidate) else { return nil }
        return candidate
    }
    static func exactLiveRig(_ target:String, in p:Project) -> LinkedScene? {
        let literal = target.trimmingCharacters(in:.whitespacesAndNewlines)
        let matches = p.liveRigReferences.filter { link in
            if let id = UUID(uuidString:literal) { return link.groupID == id }
            return p.layer(link.groupID)?.name == literal
        }
        return matches.count == 1 ? matches.first : nil
    }
    static func exactLiveRigSourceBone(_ target:String, of link:LinkedScene, in p:Project) -> UUID? {
        let literal = target.trimmingCharacters(in:.whitespacesAndNewlines)
        if let id = UUID(uuidString:literal) { return link.bones[id] != nil && p.bone(id) != nil ? id : nil }
        let matches = link.bones.keys.filter { p.bone($0)?.name == literal }
        return matches.count == 1 ? matches.first : nil
    }
    static func exactLiveRigSourceLayer(_ target:String, of link:LinkedScene, in p:Project) -> UUID? {
        let literal = target.trimmingCharacters(in:.whitespacesAndNewlines)
        if let id = UUID(uuidString:literal) { return link.layers[id] != nil && p.layer(id) != nil ? id : nil }
        let matches = link.layers.keys.filter { p.layer($0)?.name == literal }
        return matches.count == 1 ? matches.first : nil
    }
    static func exactLiveRigSourceDrawing(_ target:String, under parent:Layer, of link:LinkedScene,
                                          in p:Project) -> Layer? {
        guard VectorSwitchInterpolation.ordinary(parent), link.layers[parent.id] != nil else { return nil }
        let literal = target.trimmingCharacters(in:.whitespacesAndNewlines)
        guard Int(literal) == nil else { return nil }
        let id = UUID(uuidString:literal)
        let candidates = parent.childIDs.compactMap { p.layer($0) }.filter { child in
            child.parentID == parent.id && link.layers[child.id] != nil && (id.map { $0 == child.id } ?? (child.name == literal))
        }
        return candidates.count == 1 ? candidates.first : nil
    }
    static func bone(_ name: String, in p: Project) -> Bone? {
        resolve(name, in: p.bones, id: \.id, label: \.name, aliases: boneNames)
    }
    static func layer(_ name: String, in p: Project) -> Layer? {
        resolve(name, in: p.layers, id: \.id, label: \.name, aliases: layerNames)
    }

    /// Switch/Group nodes are not drawn themselves. Set the effect on the drawable descendants,
    /// not only the invisible container. Never let malformed parent cycles trap the editor.
    private static func visualIndices(_ target: Layer, in p: Project) -> [Int] {
        if target.isRenderable { return p.layerIndex(target.id).map { [$0] } ?? [] }
        var children = [UUID: [Int]]()
        for i in p.layers.indices {
            if let id = p.layers[i].parentID { children[id, default: []].append(i) }
        }
        var seen = Set<UUID>(), queue = [target.id], result = [Int]()
        while let id = queue.popLast() {
            guard seen.insert(id).inserted else { continue }
            for i in children[id] ?? [] {
                if p.layers[i].isRenderable { result.append(i) }
                else { queue.append(p.layers[i].id) }
            }
        }
        return result
    }

    static func composite(_ a: ActionSpec, in p: inout Project) -> String {
        guard let l = layer(a.target, in: p) else { return "no unique layer" }
        let indices = visualIndices(l, in: p)
        guard !indices.isEmpty else { return "no renderable layer" }
        if a.preset == "blend" {
            let requested = a.shape.lowercased()
            guard let mode = BlendMode.allCases.first(where: {
                $0.rawValue == requested || $0.displayName == requested || ($0 == .add && requested == "linear dodge")
            }) else { return "unknown blend mode" }
            for i in indices { p.layers[i].blendMode = mode == .normal ? nil : mode }
            if let root = p.layerIndex(l.id), l.isContainer { p.layers[root].blendMode = mode == .normal ? nil : mode }
            return "blend \(mode.rawValue)"
        }
        guard let m = layer(a.switchTo, in: p), m.isRenderable, m.kind != .particle, m.jointPatch == nil,
              !((m.kind == .image || m.kind == .text) && m.hasCurvers), !(m.kind == .image && m.boundBoneIDs.count > 1), !indices.contains(where: { p.layers[$0].jointPatch != nil }),
              let mi = p.layerIndex(m.id) else { return "no drawable mask" }
        let targets = Set(indices.map { p.layers[$0].id }).union([l.id])
        guard !targets.contains(m.id), m.maskLayerID == nil,
              !p.layers.contains(where: { $0.maskStencils.contains(where: { targets.contains($0.source) }) })
        else { return "bad mask cycle" }
        for i in indices { p.layers[i].maskLayerID = m.id }
        if let root = p.layerIndex(l.id), l.isContainer { p.layers[root].maskLayerID = m.id }
        p.layers[mi].visible = false
        return "\(l.name) masked by \(m.name)"
    }

    static func smartBone(_ a: ActionSpec, in p: inout Project) -> String {
        let rawKind = a.shape.isEmpty ? "layerSwitch" : a.shape
        guard let kind = SmartBoneTarget.Kind(rawValue: rawKind) else { return "unknown smart bone output" }
        guard let driver = bone(a.target.isEmpty ? "head" : a.target, in: p), !driver.isIKTarget else { return "no unique driver" }
        let implicitRange = a.from == 0 && a.to == 0
        let lo = implicitRange ? -45 : a.from, hi = implicitRange ? 45 : a.to
        guard abs(lo) <= 3600, abs(hi) <= 3600, abs(lo - hi) > 1e-6 else { return "bad smart bone input" }
        let id: UUID, label: String
        let neutral: Double, peak: Double
        switch kind {
        case .boneRotation:
            guard let dest = bone(a.switchTo, in: p), dest.id != driver.id, !dest.isIKTarget,
                  dest.ikTargetID == nil, !p.chainOwnsRotation(dest.id), !p.bones.contains(where: { $0.parentID == dest.id && $0.ikTargetID != nil }),
                  dest.anim.rotation.isEmpty else { return "no available driven bone" }
            guard a.rotate == 0, abs(a.moveX) <= 3600 else { return "bad rotation output" }
            id = dest.id; label = dest.name; neutral = 0; peak = a.moveX
        case .layerSwitch, .layerX, .layerY, .layerScale, .layerOpacity:
            let name = kind == .layerSwitch && a.switchTo.isEmpty ? "eyes" : a.switchTo
            guard let dest = layer(name, in: p) else { return "no unique driven layer" }
            id = dest.id; label = dest.name
            switch kind {
            case .layerSwitch:
                neutral = a.rotate
                peak = a.shape.isEmpty && a.rotate == 0 && a.moveX == 0 ? 1 : a.moveX
                guard dest.kind == .switchLayer, !CelExposure.isTrack(dest), [neutral, peak].allSatisfy({
                    $0 >= 0 && $0 < Double(dest.childIDs.count) && $0.rounded() == $0
                }) else { return "bad switch index" }
            case .layerX, .layerY:
                guard (kind == .layerX ? dest.anim.x : dest.anim.y).isEmpty,
                      a.rotate == 0, abs(a.moveX) <= 16384 else { return "bad translation output" }
                neutral = 0; peak = a.moveX
            case .layerScale, .layerOpacity:
                guard a.rotate == 1 else { return "bad neutral output" }
                if kind == .layerScale {
                    guard dest.anim.scaleX.isEmpty, dest.anim.scaleY.isEmpty, (0.01...10).contains(a.moveX)
                    else { return "bad scale output" }
                } else {
                    guard dest.anim.opacity.isEmpty, (0...1).contains(a.moveX) else { return "bad opacity output" }
                }
                neutral = 1; peak = a.moveX
            case .boneRotation: return "bad smart bone output"
            }
        }
        guard peak != neutral else { return "bad constant output" }
        guard !p.smartBoneList.contains(where: { sb in
            sb.enabled && sb.targets.contains { $0.kind == kind && $0.targetID == id }
        }) else { return "bad duplicate smart bone output" }
        let t = SmartBoneTarget(kind: kind, targetID: id, from: neutral, to: peak)
        let name = a.text.isEmpty ? "\(driver.name) → \(label)" : String(a.text.prefix(80))
        let link = SmartBone(name: name, boneID: driver.id, inputMin: lo, inputMax: hi, targets: [t])
        p.smartBones = p.smartBoneList + [link]
        return "smart bone \(rawKind)"
    }

    /// Write an exact window, leaving keys outside it intact. Reuse key identity at
    /// exact matches, including keys authored at high sample rates.
    static func replace(_ keys: [Keyframe], in track: inout Track) {
        guard let first = keys.first, let last = keys.last else { return }
        var ids = [Double: UUID]()
        for k in track.keys where k.time >= first.time && k.time <= last.time { ids[k.time] = k.id }
        let new = keys.map { key -> Keyframe in
            var k = key
            if let id = ids[k.time] { k.id = id }
            if k.time == last.time, var boundary = track.keys.first(where: { $0.time == k.time }) {
                // Its outgoing curve belongs to the next edit, not the window being replaced.
                boundary.value = k.value
                return boundary
            }
            return k
        }
        track.keys = track.keys.filter { $0.time < first.time } + new + track.keys.filter { $0.time > last.time }
    }

    static func moveCamera(_ a: ActionSpec, at t: Double, in p: inout Project) -> String {
        guard (1...120).contains(p.fps), a.duration >= 1 / p.frameRate,
              abs(a.moveX) <= 16384, abs(a.moveY) <= 16384, a.value == 0 || (0.1...8).contains(a.value),
              a.moveX != 0 || a.moveY != 0 || a.value != 0, let ease = Easing(rawValue: a.ease)
        else { return "bad camera move" }
        if ease == .bezier {
            guard (0...1).contains(a.cp1x), (0...1).contains(a.cp2x),
                  (-1...2).contains(a.cp1y), (-1...2).contains(a.cp2y) else { return "bad camera curve" }
        }
        let zoom = p.camera.zoom.value(at: t)
        if a.value != 0 {
            // A positive endpoint does not guarantee a safe zoom with overshoot curves.
            guard [.linear, .easeIn, .easeOut, .easeInOut, .bezier].contains(ease), zoom.isFinite, zoom > 0,
                  ease != .bezier || ((0...1).contains(a.cp1y) && (0...1).contains(a.cp2y))
            else { return "bad zoom curve" }
        }
        let empty = p.camera.x.isEmpty && p.camera.y.isEmpty
        func tween(_ track: inout Track, _ current: Double, _ end: Double) {
            let k0 = Keyframe(time: t, value: current, easing: ease,
                              cp1: ease == .bezier ? Vec2(a.cp1x, a.cp1y) : nil,
                              cp2: ease == .bezier ? Vec2(a.cp2x, a.cp2y) : nil)
            let k1 = Keyframe(time: t + a.duration, value: end)
            replace([k0, k1], in: &track)
        }
        if a.moveX != 0 || a.moveY != 0 {
            let x = empty ? p.canvasWidth / 2 : p.camera.x.value(at: t)
            let y = empty ? p.canvasHeight / 2 : p.camera.y.value(at: t)
            guard x.isFinite, y.isFinite else { return "bad camera center" }
            if a.moveX != 0 || empty { tween(&p.camera.x, x, x + a.moveX) }
            if a.moveY != 0 || empty { tween(&p.camera.y, y, y + a.moveY) }
            p.camera.useTrackCenter = true
        }
        if a.value != 0 { tween(&p.camera.zoom, zoom, a.value) }
        return "camera move"
    }

    /// Baked delayed constraints. Destination motion outside the window is not retimed;
    /// re-running the same edit does not accumulate rotations. Sampling uses real project fps.
    static func delayed(_ a: ActionSpec, at t: Double, in p: inout Project) -> String {
        guard (1...120).contains(p.fps), a.value.rounded() == a.value, (1...120).contains(abs(a.value)),
              a.duration >= 1 / p.frameRate, a.duration <= 30,
              a.hint.isEmpty || a.hint == "inverse" else { return "bad follow range" }
        guard let source = bone(a.target, in: p), let dest = bone(a.switchTo, in: p),
              let di = p.boneIndex(dest.id), source.id != dest.id, !source.isIKTarget, !dest.isIKTarget,
              source.anim.rotation.keys.count >= 2, dest.anim.rotation.modifier == nil,
              dest.ikTargetID == nil, !p.chainOwnsRotation(dest.id), !p.bones.contains(where: { $0.parentID == dest.id && $0.ikTargetID != nil }),
              !p.smartBoneList.contains(where: { sb in sb.enabled && sb.targets.contains {
                  $0.kind == .boneRotation && $0.targetID == dest.id
              } }) else { return "no usable follow pair" }
        let fps = p.frameRate
        let delay = a.value / fps, gain = a.intensity * (a.hint == "inverse" ? -1 : 1)
        let duration = a.duration
        let baseline = dest.anim.rotation.value(at: t), initial = source.anim.rotation.value(at: t)
        var keys = [Keyframe]()
        let intervals = Int(ceil(duration * fps - 1e-8))
        for i in 0...intervals {
            let elapsed = i == intervals ? duration : Double(i) / fps
            let sample = source.anim.rotation.value(at: max(t, min(t + duration, t + elapsed - delay)))
            // Ease the first frames of an anticipation into the lead. At the insertion
            // point the destination always retains its authored baseline, even on re-bake.
            let ramp = delay < 0 ? min(1, elapsed / -delay) : 1
            let angle = baseline + gain * (sample - initial) * ramp
            guard abs(angle) <= 100000 else { return "bad follow rotation" }
            keys.append(Keyframe(time: t + elapsed, value: dest.constraints?.clamp(angle) ?? angle, easing: .linear))
        }
        guard let first = keys.first, keys.contains(where: { abs($0.value - first.value) > 1e-6 })
        else { return "nothing to follow" }
        replace(keys, in: &p.bones[di].anim.rotation)
        return "follow \(Int(a.value))f / \(keys.count) keys"
    }

    static func freeze(_ a: ActionSpec, at t: Double, in p: inout Project) -> String {
        guard t <= p.duration else { return "bad freeze time" }
        let scope: TimelineEditing.FreezeScope
        switch a.shape {
        case "bone":
            guard let b = bone(a.target, in: p) else { return "no unique bone" }
            scope = .bone(b.id)
        case "layer":
            guard let l = layer(a.target, in: p) else { return "no unique layer" }
            scope = .layer(l.id)
        case "camera" where a.target.isEmpty: scope = .camera
        case "allBones" where a.target.isEmpty: scope = .allBones
        default: return "bad freeze scope"
        }
        let result = TimelineEditing.freeze(scope, at: t, in: &p)
        return !result.selection.isEmpty ? "freeze \(result.inserted) keys, skipped \(result.skipped)" : "nothing to freeze"
    }
}
