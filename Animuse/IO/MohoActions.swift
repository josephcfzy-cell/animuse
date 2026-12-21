import Foundation
import CoreFoundation

/// Moho names are local to a rig, including the ubiquitous "blink" or
/// "walk". Never let an identically named action animate another character.
struct MohoActionID: Hashable {
    let rig: UUID?
    let name: String
}

/// Extract a *copy* of one ordinary action from a user-selected project. This
/// is deliberately not a decoder for the independent .mohoaction/.asaction
/// formats. Never open a linked file, adopt the other document or attach its
/// archive to the recipient. A fresh read creates fresh selection identities.
struct MohoActionShelf {
    private typealias Obj = MohoExchange.Object
    struct Entry: Identifiable {
        let id: UUID
        let name: String
        let duration: Double
        let bones: Int
        let layers: Int
    }
    enum Problem: LocalizedError {
        case noAction, stale, unknownVersion
        var errorDescription: String? {
            switch self {
            case .noAction: return "没有可单独提取的普通动作。智能拨杆、引用、混合不支持的通道和有歧义的动作不做部分导入。"
            case .stale: return "源动作已变更，请重新选择。"
            case .unknownVersion: return "此工程版本尚未验证动作提取。请保留原件。"
            }
        }
    }
    let entries: [Entry]
    let notes: [String]
    let skipped: Int
    private let source: Project
    private let allowed: [UUID: ActionClip]

    static func load(_ url: URL) throws -> Self {
        try Task.checkCancellation()
        let bytes = try MohoExchange.readSource(url)
        try Task.checkCancellation()
        return try Self(bytes)
    }

    init(_ bytes: Data) throws {
        let (_, doc, version) = try MohoExchange.prepared(bytes)
        guard version <= 1045 else { throw Problem.unknownVersion }
        let reader = MohoReader()
        let draft = try reader.read(doc, version: version, name: "Moho")
        try Task.checkCancellation()
        var audit = Inventory()
        try audit.visit(doc, key: "")
        // Smart Bone fallback rows can look just like a short ActionClip.
        // Reserve both branches, including malformed/non-monotone dials.
        let reserved = Set(draft.project.bones.flatMap { [$0.name, $0.name + " 2"] })
        let counts = Dictionary(grouping: reader.actionOrder, by: { $0.name.lowercased() })
        var result = [Entry](), picked = [UUID: ActionClip]()
        for key in reader.actionOrder {
            guard let clip = reader.actionClips[key], clip.name == key.name,
                  counts[key.name.lowercased()]?.count == 1, reader.dials[key] == nil,
                  !reserved.contains(key.name), !audit.blocked.contains(key.name),
                  let seen = audit.channels[key.name], !seen.isEmpty,
                  seen == Inventory.channels(of: clip) else { continue }
            result.append(Entry(id: clip.id, name: clip.name, duration: clip.duration,
                                bones: clip.bones.count, layers: clip.layers.count))
            picked[clip.id] = clip
        }
        guard !result.isEmpty else { throw Problem.noAction }
        entries = result
        skipped = audit.titles.count - result.count
        notes = draft.notes
        allowed = picked
        // Retain only the identities required to resolve paths, detect
        // duplicates and scale displacement. Discard all art, mainline
        // keys, media, paths, scripts and the rest of the source document.
        var tree = Project()
        tree.bones = draft.project.bones.map {
            Bone(id:$0.id, name:$0.name, parentID:$0.parentID, length:$0.length, isIKTarget:$0.isIKTarget)
        }
        tree.layers = draft.project.layers.map {
            Layer(id:$0.id, name:$0.name, kind:$0.kind, parentID:$0.parentID, childIDs:$0.childIDs)
        }
        source = tree
    }

    func pick(_ id: UUID) throws -> (clip: ActionClip, project: Project) {
        guard let clip = allowed[id] else { throw Problem.stale }
        return (clip, source)
    }

    /// The regular document importer can skip unsupported subtrees or keep
    /// a partial action. For extraction, compare a second inventory of *all*
    /// channel poses with what survived. A missing row blocks that title,
    /// not unrelated ordinary actions in the same archive.
    private struct Inventory {
        var channels = [String: [String: Int]]()
        var blocked = Set<String>()
        var titles = Set<String>()

        var remaining = MohoExchange.maxJSONNodes

        mutating func visit(_ value: Any, key: String, depth: Int = 0) throws {
            guard depth <= MohoExchange.maxJSONDepth, remaining > 0 else { throw MohoExchange.Problem.limit }
            remaining -= 1
            if remaining.isMultiple(of: 4096) { try Task.checkCancellation() }
            if let object = value as? Obj {
                if let raw = object["actions"] {
                    guard let rows = raw as? [Obj], rows.count <= 256 else { throw MohoExchange.Problem.malformed }
                    guard rows.count <= remaining else { throw MohoExchange.Problem.limit }
                    remaining -= rows.count
                    for row in rows {
                        guard let name = row["name"] as? String, MohoSwitch.validName(name) else {
                            throw MohoExchange.Problem.malformed
                        }
                        titles.insert(name)
                        guard titles.count <= 512 else { throw MohoExchange.Problem.limit }
                        // A layer's action catalogue stores integer flags, not keys.
                        if (object["type"] as? String)?.hasSuffix("Layer") == true,
                           row["pose"] as? Int == 0, Set(row.keys) == ["name","pose"] { continue }
                        guard Set(row.keys) == ["name","pose"], let pose = row["pose"] as? Obj,
                              Self.supported(pose, on: object, key: key) else {
                            blocked.insert(name); continue
                        }
                        channels[name, default: [:]][key, default: 0] += 1
                    }
                }
                for (child, nested) in object where child != "actions" {
                    try visit(nested, key: child, depth: depth + 1)
                }
            } else if let rows = value as? [Any] {
                for row in rows { try visit(row, key: key, depth: depth + 1) }
            }
        }

        private static func supported(_ pose: Obj, on parent: Obj, key: String) -> Bool {
            let types = ["anim_pos":"Vec2", "anim_angle":"Val", "anim_scale":"Val",
                         "translation":"Vec3", "scale":"Vec3", "rotation_z":"Val",
                         "alpha":"Val", "switch_keys":"String"]
            guard let type = types[key], parent["type"] as? String == type, pose["type"] as? String == type,
                  Set(pose.keys).isSubset(of:["type","ref","mute","when","val","interp"]),
                  [parent,pose].allSatisfy({ channel in
                      ["ref","mute"].allSatisfy { channel[$0] == nil || MohoReader.styleFlag(channel[$0], false) }
                  }), let frames = pose["when"] as? [NSNumber], let values = pose["val"] as? [Any],
                  frames.count == values.count, let last = frames.last, last.intValue > 0,
                  frames.allSatisfy({ CFGetTypeID($0) != CFBooleanGetTypeID() && $0 as? Int != nil }) else { return false }
            func number(_ raw: Any?) -> Double? {
                guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                      n.doubleValue.isFinite else { return nil }
                return n.doubleValue
            }
            return values.allSatisfy { value in
                switch type {
                case "String": return value is String
                case "Val":
                    guard let n = number(value) else { return false }
                    return key != "alpha" || (0...1).contains(n)
                default:
                    guard let xy = value as? Obj, number(xy["x"]) != nil, number(xy["y"]) != nil else { return false }
                    if type == "Vec2" { return Set(xy.keys) == ["x","y"] }
                    return Set(xy.keys) == ["x","y","z"] && number(xy["z"]) == (key == "scale" ? 1.0 : 0.0)
                }
            }
        }

        static func channels(of clip: ActionClip) -> [String: Int] {
            var seen = [String: Int]()
            for b in clip.bones.values {
                if !b.x.isEmpty && !b.y.isEmpty { seen["anim_pos", default: 0] += 1 }
                if !b.rotation.isEmpty { seen["anim_angle", default: 0] += 1 }
                if !b.scaleX.isEmpty { seen["anim_scale", default: 0] += 1 }
            }
            for l in clip.layers.values {
                if !l.x.isEmpty && !l.y.isEmpty { seen["translation", default: 0] += 1 }
                if !l.scaleX.isEmpty && !l.scaleY.isEmpty { seen["scale", default: 0] += 1 }
                if !l.rotation.isEmpty { seen["rotation_z", default: 0] += 1 }
                if !l.opacity.isEmpty { seen["alpha", default: 0] += 1 }
                if !l.switchIndex.isEmpty { seen["switch_keys", default: 0] += 1 }
            }
            return seen
        }
    }
}

extension MohoReader {
    struct Dial {
        var driver: UUID
        var rotation: Series
        func angle(_ frame: Int) -> Double {
            MohoPreflight.dialDegrees(rotation.at(frame), setup: rotation.at(0))
        }
    }

    /// Parse nested channel.actions[].pose rather than layer.actions[],
    /// which is only a catalog with integer flags and no motion data.
    func motions(_ value: Any?, kind: String) throws -> [(String, Obj)] {
        guard let raw = (value as? Obj)?["actions"] else { return [] }
        guard let list = raw as? [Obj], list.count <= 256 else { throw Problem.malformed }
        let maximumLast = MohoPreflight.maximumActionLastFrame(project.frameClock)
        var names = Set<String>(), result = [(String, Obj)]()
        for action in list {
            guard let name = action["name"] as? String, MohoSwitch.validName(name),
                  names.insert(name).inserted, let pose = action["pose"] as? Obj,
                  pose["type"] as? String == kind, let when = pose["when"] as? [Int],
                  let values = pose["val"] as? [Any], when.count == values.count, !when.isEmpty
            else { throw Problem.malformed }
            guard when.count <= MohoPreflight.actionChannelSampleLimit else { throw MohoPreflight.ActionProblem.channelSamples }
            guard when.first! >= 0, zip(when, when.dropFirst()).allSatisfy({ $0 < $1 }) else { throw Problem.malformed }
            guard when.last! <= maximumLast else { throw MohoPreflight.ActionProblem.duration }
            if pose["ref"] as? Bool == true || pose["actions"] != nil {
                notes.insert("动作内的引用或嵌套动作未展开。")
            }
            if pose["mute"] as? Bool == true {
                notes.insert("静音的动作通道已跳过。"); continue
            }
            result.append((name, pose))
        }
        return result
    }

    /// Two monotone actions ("Dial", "Dial 2") may drive the two halves of
    /// one signed native dial. Reversals cannot be represented by angle alone.
    func registerDials(_ raw: [Obj], ids: [UUID]) throws {
        let counts = Dictionary(grouping: raw.compactMap { $0["name"] as? String }, by: { $0 })
        for (i, bone) in raw.enumerated() {
            guard let name = bone["name"] as? String, counts[name]?.count == 1 else { continue }
            var signs = Set<Bool>()
            for (title, pose) in try motions(bone["anim_angle"], kind: "Val")
                where title == name || (title == name + " 2" && counts[title] == nil) {
                let rot = try Series(pose, limit: 10_000)
                let dial = Dial(driver: ids[i], rotation: rot)
                let angles = rot.frames.map { dial.angle($0) }
                guard rot.frames.first == 0, angles.count >= 2, let end = angles.last,
                      (0.01...180).contains(abs(end)), zip(angles, angles.dropFirst()).allSatisfy({
                          end < 0 ? $0 > $1 : $0 < $1
                      }), signs.insert(end < 0).inserted else {
                    notes.insert("非单调、同向重复或越界的智能骨骼动作仅按普通动作读取可用轨道。")
                    continue
                }
                dials[MohoActionID(rig: ids.first, name: title)] = dial
            }
        }
    }

    private func store(_ id: MohoActionID, bone: UUID? = nil, layer: UUID? = nil,
                       property: SmartProperty, track: Track) throws {
        if actionClips[id] == nil {
            guard actionClips.count < 256 else { throw Problem.limit }
            let name = String(id.name.prefix(64))
            var title = name, suffix = 1
            while !actionNames.insert(title.lowercased()).inserted {
                suffix += 1
                title = String(name.prefix(56)) + " · \(suffix)"
            }
            if title != id.name { notes.insert("同名或过长动作已在本地副本中分开命名。") }
            actionClips[id] = ActionClip(name: title, duration: 1 / project.frameRate, bones: [:], layers: [:])
            actionOrder.append(id)
        }
        actionClips[id]!.duration = max(actionClips[id]!.duration, track.lastTime)
        if let b = bone {
            switch property {
            case .boneX: actionClips[id]!.bones[b, default: BoneAnimation()].x = track
            case .boneY: actionClips[id]!.bones[b, default: BoneAnimation()].y = track
            case .boneRotation: actionClips[id]!.bones[b, default: BoneAnimation()].rotation = track
            case .boneScaleX: actionClips[id]!.bones[b, default: BoneAnimation()].scaleX = track
            default: throw Problem.malformed
            }
        } else if let l = layer {
            switch property {
            case .layerX: actionClips[id]!.layers[l, default: LayerAnimation()].x = track
            case .layerY: actionClips[id]!.layers[l, default: LayerAnimation()].y = track
            case .layerScaleX: actionClips[id]!.layers[l, default: LayerAnimation()].scaleX = track
            case .layerScaleY: actionClips[id]!.layers[l, default: LayerAnimation()].scaleY = track
            case .layerRotation: actionClips[id]!.layers[l, default: LayerAnimation()].rotation = track
            case .layerOpacity: actionClips[id]!.layers[l, default: LayerAnimation()].opacity = track
            case .layerSwitch: actionClips[id]!.layers[l, default: LayerAnimation()].switchIndex = track
            default: throw Problem.malformed
            }
        }
    }

    private func action(_ value: Any?, kind: String, rig: UUID?, bone: UUID? = nil, layer: Layer? = nil,
                        properties: [SmartProperty], channels: inout [SmartChannelTrack],
                        convert: (Series, Int, Int) -> Double) throws {
        for (name, pose) in try motions(value, kind: kind) {
            let id = MohoActionID(rig: rig, name: name)
            let dial = dials[id]
            if let dial, dial.driver == bone, properties.first == .boneRotation { continue }
            for (i, property) in properties.enumerated() {
                let component = properties.count > 1 ? (i == 0 ? "x" : "y") : nil
                let limit: Double = property == .layerRotation || property == .boneRotation ? 10_000 : 120
                let s = try Series(pose, component, step: kind == "Bool", limit: limit)
                let readKeys = s.frames.count+1
                guard readKeys <= keysLeft else {
                    if dial == nil { throw MohoPreflight.ActionProblem.documentReadKeys }
                    throw Problem.limit
                }
                keysLeft -= readKeys
                let rest = convert(s, i, 0)
                if let dial, dial.driver != bone {
                    let stops = s.frames.filter { $0 > 0 }.map { f in
                        SmartChannelStop(angle: dial.angle(f), delta: convert(s, i, f) - rest, easing: .linear)
                    }
                    guard stops.contains(where: { abs($0.delta) > 1e-10 }) else { continue }
                    let j = channels.firstIndex { $0.driver == dial.driver && $0.property == property }
                    var all = j.map { channels[$0].stops } ?? []
                    all.append(contentsOf: stops)
                    all.sort { $0.angle < $1.angle }
                    guard (j != nil || channels.count < 128), (try? all.validateDial()) != nil,
                          all.allSatisfy({ property.accepts($0.delta, layer: layer) }) else {
                        notes.insert("部分智能骨骼属性超出本地范围或存在重叠角度，未挂接。"); continue
                    }
                    if let j { channels[j].stops = all }
                    else { channels.append(.init(driver: dial.driver, property: property, stops: all)) }
                    activeDials.insert(id)
                } else {
                    let frames = [1] + s.frames.filter { $0 > 1 }
                    let keys = frames.map { f in
                        Keyframe(time: project.frameClock.seconds(f-1), value: convert(s, i, f), easing: .linear)
                    }
                    try store(id, bone: bone, layer: layer?.id, property: property,
                              track: Track(defaultValue: rest, keys: keys))
                }
            }
        }
    }

    func boneActions(_ raw: Obj, bone: inout Bone, rig: UUID?) throws {
        let start = bone.head - (bone.parentID == nil ? center : .zero)
        let base = bone.restAngle
        var tracks = [SmartChannelTrack]()
        try action(raw["anim_pos"], kind: "Vec2", rig: rig, bone: bone.id,
                   properties: [.boneX,.boneY], channels: &tracks) { s, i, f in
            i == 0 ? s.at(f) * unit - start.x : -s.at(f) * unit - start.y
        }
        try action(raw["anim_angle"], kind: "Val", rig: rig, bone: bone.id,
                   properties: [.boneRotation], channels: &tracks) { s, _, f in -s.at(f) * Angle.rad2deg - base }
        try action(raw["anim_scale"], kind: "Val", rig: rig, bone: bone.id,
                   properties: [.boneScaleX], channels: &tracks) { s, _, f in s.at(f) }
        if !tracks.isEmpty { bone.smartChannels = tracks }
        if raw["constraints"] as? Bool == true {
            guard let lo = raw["min_constraint"] as? Double, let hi = raw["max_constraint"] as? Double,
                  lo <= hi, abs(lo) <= 100, abs(hi) <= 100 else { throw Problem.malformed }
            bone.constraints = AngleConstraint(minDeg: -hi * Angle.rad2deg, maxDeg: -lo * Angle.rad2deg)
        }
    }

    /// Keep native Bool stops separate from the numeric alpha actions.
    /// A safe gate needs an open setup, a single monotone driver and an
    /// explicit driver key at every cut. Never guess an angle between keys.
    private func visibilityActions(_ raw:Obj, layer:Layer, rig:UUID?, value:Any?,
                                   channels:inout [SmartChannelTrack]) throws {
        guard var base = value as? Obj, base["actions"] != nil else { return }
        let rows = try motions(base,kind:"Bool")
        var ordinary = [Obj](), signed = [(MohoActionID,Dial,Obj)]()
        for (name,pose) in rows {
            let id = MohoActionID(rig:rig,name:name)
            if let dial = dials[id] {
                signed.append((id,dial,pose))
            } else if actionClips[id]?.layers[layer.id]?.opacity.isEmpty == false {
                notes.insert("普通动作中的显隐与透明度重叠，仅保留原透明度轨。")
            } else {
                ordinary.append(["name":name,"pose":pose])
            }
        }
        if !ordinary.isEmpty {
            // Preserve the pre-existing approximation for ordinary clips,
            // but never let a Bool track overwrite a matching alpha track.
            notes.insert("普通动作中的可见性近似为透明度渐变。")
            let source:Obj = ["actions":ordinary]
            try action(source,kind:"Bool",rig:rig,layer:layer,
                       properties:[.layerOpacity],channels:&channels) { s,_,f in s.at(f) }
        }
        guard !signed.isEmpty else { return }
        let warning = "智能骨显隐含不支持的图层、主轨、驱动或角度；未挂接显隐，未替换原透明度轨。"
        base.removeValue(forKey:"actions")
        guard let setup = VisibilityTape(base), setup.frames == [0], setup.values == [true],
              Self.styleFlag(raw["animated_layer_effects"],true),
              layer.kind == .vector, SmartProperty.layerVisibility.accepts(0,layer:layer),
              signed.count <= 2, channels.count < 128, let owner = signed.first?.1.driver
        else { notes.insert(warning); return }
        var stops = [SmartChannelStop]()
        for (_,dial,pose) in signed {
            guard dial.driver == owner, let tape = VisibilityTape(pose),
                  (2...33).contains(tape.frames.count), tape.values.first == true,
                  Set(tape.frames).isSubset(of:Set(dial.rotation.frames)) else {
                notes.insert(warning); return
            }
            let readKeys = tape.frames.count + 1
            guard readKeys <= keysLeft else { throw Problem.limit }
            keysLeft -= readKeys
            for i in tape.frames.indices.dropFirst() {
                let angle = dial.angle(tape.frames[i])
                stops.append(.displayGate(angle:angle,shown:tape.values[i]))
            }
        }
        stops.sort { $0.angle < $1.angle }
        guard (try? stops.validateDial()) != nil else { notes.insert(warning); return }
        channels.append(SmartChannelTrack(driver:owner,property:.layerVisibility,stops:stops))
        for (id,_,_) in signed { activeDials.insert(id) }
    }

    func layerActions(_ raw: Obj, at index: Int, rig: UUID?) throws {
        let l = project.layers[index]
        let xf = raw["transforms"] as? Obj ?? [:], fx = raw["layer_effects"] as? Obj ?? [:]
        var tracks = [SmartChannelTrack]()
        try action(xf["translation"], kind: "Vec3", rig: rig, layer: l,
                   properties: [.layerX,.layerY], channels: &tracks) { s, i, f in s.at(f) * (i == 0 ? unit : -unit) }
        try action(xf["scale"], kind: "Vec3", rig: rig, layer: l,
                   properties: [.layerScaleX,.layerScaleY], channels: &tracks) { s, _, f in s.at(f) }
        try action(xf["rotation_z"], kind: "Val", rig: rig, layer: l,
                   properties: [.layerRotation], channels: &tracks) { s, _, f in -s.at(f) * Angle.rad2deg }
        try action(fx["alpha"], kind: "Val", rig: rig, layer: l,
                   properties: [.layerOpacity], channels: &tracks) { s, _, f in max(0, min(1,s.at(f))) }
        try visibilityActions(raw,layer:l,rig:rig,value:fx["visibility"],channels:&tracks)
        if !tracks.isEmpty { project.layers[index].smartChannels = tracks }
        if (raw["layer_ordering"] as? Obj)?["actions"] != nil { notes.insert("动作中的图层重排未转换。") }
        for (name, pose) in try motions(raw["switch_keys"], kind: "String") {
            guard let frames = pose["when"] as? [Int], let vals = pose["val"] as? [String],
                  l.kind == .switchLayer else { throw Problem.malformed }
            let names = l.childIDs.compactMap { project.layer($0)?.name }
            let rows = zip(frames,vals).compactMap { f, name in
                f == 0 && name.isEmpty ? nil : MohoSwitch.Entry(frame: f, name: name)
            }
            // motions already checked the physical action clock; track the
            // actual last action frame, not the duration of the main line.
            let track = try MohoSwitch.track(rows, names: names, first: 1, last: max(1,frames.last ?? 1),
                                             fps: project.fps, denominator: project.frameRateDenominator)
            guard track.keys.count <= keysLeft else { throw MohoPreflight.ActionProblem.documentReadKeys }
            keysLeft -= track.keys.count
            let id = MohoActionID(rig: rig, name: name)
            if dials[id] != nil { notes.insert("智能骨骼中的切换轨仅转为普通动作，不随角度切换。") }
            try store(id, layer: l.id, property: .layerSwitch, track: track)
        }
    }

    func finishActions(_ doc: Obj) throws {
        if let refs = doc["action_refs"] as? [Any], !refs.isEmpty { notes.insert("动作引用未还原为时间线实例。") }
        for (id, dial) in dials where !activeDials.contains(id) {
            let frames = [1] + dial.rotation.frames.filter { $0 > 1 }
            keysLeft -= frames.count
            guard keysLeft >= 0 else { throw Problem.limit }
            let keys = frames.map { Keyframe(time: project.frameClock.seconds($0-1),
                                            value: dial.angle($0), easing: .linear) }
            try store(id, bone: dial.driver, property: .boneRotation, track: Track(keys: keys))
            notes.insert("没有可用受控轨的智能骨骼动作只保留旋转关键帧。")
        }
        if !actionOrder.isEmpty {
            project.actions = actionOrder.compactMap { actionClips[$0] }
            notes.insert("动作存入本地库，不自动插入主线。骨骼、平面变换与透明度按线性键近似，切换按名称。")
        }
        if !activeDials.isEmpty {
            notes.insert("同名智能骨骼动作按相对角度重建点、控制柄或属性分档；插值、蒙皮及组合顺序可能不同。")
        }
    }
}
