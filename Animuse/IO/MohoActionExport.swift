import Foundation

extension MohoWriter {
    struct Branch {
        var driver: UUID
        var name: String
        var angles: [Double]
        func contains(_ angle: Double) -> Bool { angles.contains(where: { abs($0 - angle) <= 1e-7 }) }
        func frame(_ angle: Double) -> Int { ((angles.firstIndex(where: { abs($0 - angle) <= 1e-7 }) ?? 0) + 1) * 1 }
    }

    /// A single frame scale per driver direction. The same angle maps to
    /// exactly the same pose frame even when different targets key it.
    func prepareActions() throws {
        guard p.actionList.count <= 256 else { throw Problem.limit }
        try MohoPreflight.checkOrdinaryActionLimits(p)
        var angles = [UUID: Set<Double>]()
        func collect(_ list: [SmartChannelTrack]?, layer:Layer? = nil) {
            for track in list ?? [] {
                if track.property == .layerVisibility {
                    guard let layer, MohoPreflight.supportsSmartVisibility(layer,in:p) else {
                        notes.insert("非矢量层、专用层或已有时间块的智能骨显隐开关未写入；不替换原显隐键或透明度。")
                        continue
                    }
                }
                guard track.property != .boneScaleY && track.property != .layerSwitch else {
                    notes.insert("智能骨骼的纵向骨骼缩放、切换属性暂不写入动作。")
                    continue
                }
                angles[track.driver, default: []].formUnion(track.stops.map(\.angle))
                if track.stops.contains(where: { $0.easing != .linear }) { notes.insert("智能骨骼分档按线性角度键转换。") }
            }
        }
        for bone in p.bones { collect(bone.smartChannels) }
        for layer in p.layers {
            collect(layer.smartChannels,layer:layer)
            for track in layer.smartShapes ?? [] {
                angles[track.driver, default: []].formUnion(track.stops.map(\.angle))
                if track.stops.contains(where: { $0.strength != 1 || $0.easing != .linear }) {
                    notes.insert("点动作已将强度计入位置，分档之间按线性角度键转换。")
                }
            }
        }
        var reserved = Set<String>()
        let drivers = p.bones.filter { angles[$0.id] != nil }
        for b in drivers + p.bones.filter({ angles[$0.id] == nil }) {
            let base = MohoSwitch.validName(b.name) ? String(b.name.prefix(112)) : "Bone"
            var name = base, index = 1
            while reserved.contains(name.lowercased()) || reserved.contains(name.lowercased() + " 2") {
                index += 1; name = base + " · \(index)"
            }
            if b.name != name { notes.insert("为避免动作误绑定，副本中的同名、无效或过长骨名已改为唯一名称。") }
            reserved.insert(name.lowercased()); reserved.insert(name.lowercased() + " 2")
            actionBoneNames[b.id] = name
            guard let all = angles[b.id] else { continue }
            var branches = [Branch]()
            for positive in [false, true] {
                // Radian round-off from another channel must not create
                // duplicate angle stops after editing just one target.
                var stops = [Double]()
                for angle in all.filter({ ($0 > 0) == positive }).sorted(by: { abs($0) < abs($1) }) {
                    if let last = stops.last, abs(last - angle) <= 1e-7 { continue }
                    stops.append(angle)
                }
                guard !stops.isEmpty else { continue }
                guard stops.count <= 256 else { throw Problem.limit }
                let title = branches.isEmpty ? name : name + " 2"
                branches.append(.init(driver: b.id, name: title, angles: stops))
            }
            actionDials[b.id] = branches
        }
        for clip in p.actionList {
            guard MohoPreflight.actionLastFrame(seconds: clip.duration, clock: p.frameClock) != nil
            else { throw MohoPreflight.ActionProblem.duration }
            guard MohoSwitch.validName(clip.name), actionTitles[clip.id] == nil else { throw Problem.malformed }
            let base = String(clip.name.prefix(56))
            var name = base, i = 1
            while !reserved.insert(name.lowercased()).inserted {
                i += 1; name = base + " · \(i)"
            }
            if clip.name != name { notes.insert("过长、重复或与智能骨骼同名的普通动作已在导出副本中改名。") }
            actionTitles[clip.id] = name
            if clip.bones.values.contains(where: { !$0.scaleY.isEmpty }) { notes.insert("普通动作不带独立的骨骼纵向缩放。") }
            if !Set(clip.bones.keys).isSubset(of: Set(p.bones.map(\.id))) ||
                !Set(clip.layers.keys).isSubset(of: Set(p.layers.map(\.id))) {
                notes.insert("动作内失去目标的通道未导出。")
            }
        }
        if !p.actionList.isEmpty { notes.insert("动作库按帧率转换为可编辑的命名通道。成对属性共用键；子帧取整。") }
        if !drivers.isEmpty { notes.insert("智能骨骼按同名与「名称 2」两支动作写入，帧间曲线与原厂算法可能不同。") }
    }

    @discardableResult
    func attach(_ pose: Obj, as name: String, to object: inout Obj, key: String) throws -> Bool {
        guard var target = object[key] as? Obj, target["type"] as? String == pose["type"] as? String,
              let frames = pose["when"] as? [Int] else { throw Problem.malformed }
        var list = target["actions"] as? [Obj] ?? []
        guard list.count < 256, !list.contains(where: { $0["name"] as? String == name }) else { throw Problem.malformed }
        guard frames.count <= samplesLeft else { throw Problem.limit }
        samplesLeft -= frames.count
        list.append(["name": name, "pose": pose])
        target["actions"] = list
        object[key] = target
        usedActions.insert(name)
        return true
    }

    func catalog(_ names: Set<String>) -> [Obj] {
        names.sorted().map { ["name": $0, "pose": 0] }
    }

    private func clipPose(_ kind: String, duration: Double, tracks: [Track], rest: Any,
                          sample: (Double) -> Any) throws -> Obj? {
        if tracks.contains(where: { $0.isMuted }) { notes.insert("静音的动作轨已跳过。") }
        guard let plan = try MohoPreflight.actionScalarPlan(tracks, duration: duration, clock: p.frameClock)
        else { return nil }
        guard plan.work <= workLeft else { throw MohoPreflight.ActionProblem.documentWork }
        guard plan.frames.count+1 <= samplesLeft else { throw MohoPreflight.ActionProblem.documentSamples }
        workLeft -= plan.work
        if plan.samplesEveryFrame { notes.insert("动作中非线性的变换轨按帧采样。") }
        return channel(kind, [0] + plan.frames, [rest] + plan.frames.map { sample(min(duration,seconds($0))) })
    }

    /// Both ordinary clips and signed dial targets attach to the real Moho
    /// animation channel, not an Animuse extension object or hidden archive.
    private func poses(_ key: String, _ kind: String, _ properties: [SmartProperty],
                       in target: inout Obj, base: [Double], smart: [SmartChannelTrack]?,
                       clips: [(ActionClip,[Track])], convert: ([Double]) -> Any) throws -> Set<String> {
        var names = Set<String>()
        for (clip, tracks) in clips {
            guard let title = actionTitles[clip.id] else { throw Problem.malformed }
            let channel = try clipPose(kind, duration: clip.duration, tracks: tracks, rest: convert(base)) { t in
                convert(tracks.enumerated().map { i, track in
                    track.isEmpty || track.isMuted ? base[i] : track.value(at: t)
                })
            }
            if let channel {
                try attach(channel, as: title, to: &target, key: key)
                names.insert(title)
            }
        }
        let tracks = (smart ?? []).filter { properties.contains($0.property) }
        for driver in Set(tracks.map(\.driver)).sorted(by: { $0.uuidString < $1.uuidString }) {
            let selected = tracks.filter { $0.driver == driver }
            let used = Set(selected.flatMap { $0.stops.map(\.angle) })
            for branch in actionDials[driver] ?? [] {
                let stops = branch.angles.filter { a in used.contains(where: { abs(a - $0) <= 1e-7 }) }
                guard !stops.isEmpty else { continue }
                let values: [Any] = [convert(base)] + stops.map { angle in
                    let deltas = SmartChannelTrack.sample(selected, rotations: [driver: angle])
                    return convert(properties.enumerated().map { i, property in
                        let d = deltas[property] ?? 0
                        if property == .layerScaleX || property == .layerScaleY || property == .boneScaleX {
                            return SmartChannelTrack.scale(base[i], d)
                        }
                        return base[i] + d
                    })
                }
                let pose = channel(kind, [0] + stops.map(branch.frame), values)
                try attach(pose, as: branch.name, to: &target, key: key)
                names.insert(branch.name)
            }
        }
        return names
    }

    func writeBoneActions(_ b: Bone, head: Vec2, object: inout Obj) throws {
        let src = p.actionList.compactMap { c in c.bones[b.id].map { (c,$0) } }
        _ = try poses("anim_pos", "Vec2", [.boneX,.boneY], in: &object, base: [0,0], smart: b.smartChannels,
                      clips: src.map { ($0.0,[$0.1.x,$0.1.y]) }) { xy(delta(head + Vec2($0[0],$0[1]))) }
        _ = try poses("anim_angle", "Val", [.boneRotation], in: &object, base: [0], smart: b.smartChannels,
                      clips: src.map { ($0.0,[$0.1.rotation]) }) { -(b.restAngle + $0[0]) * Angle.deg2rad }
        _ = try poses("anim_scale", "Val", [.boneScaleX], in: &object, base: [1], smart: b.smartChannels,
                      clips: src.map { ($0.0,[$0.1.scaleX]) }) { $0[0] }
        for d in actionDials[b.id] ?? [] {
            let values: [Any] = ([0] + d.angles).map { -(b.restAngle + $0) * Angle.deg2rad }
            let pose = channel("Val", [0] + d.angles.map(d.frame), values)
            try attach(pose, as: d.name, to: &object, key: "anim_angle")
        }
        if let limits = b.constraints {
            let lo = -max(limits.minDeg,limits.maxDeg) * Angle.deg2rad
            let hi = -min(limits.minDeg,limits.maxDeg) * Angle.deg2rad
            guard abs(lo) <= 100, abs(hi) <= 100 else { throw Problem.limit }
            object["constraints"] = true
            object["min_constraint"] = lo; object["max_constraint"] = hi
        }
    }

    func writeLayerActions(_ layer: Layer, object: inout Obj) throws {
        let src = p.actionList.compactMap { c in c.layers[layer.id].map { (c,$0) } }
        let smart = layer.smartChannels, a = layer.anim
        var names = Set<String>()
        for track in layer.smartShapes ?? [] {
            for d in actionDials[track.driver] ?? [] {
                if track.stops.contains(where: { d.contains($0.angle) }) { names.insert(d.name) }
            }
        }
        if !src.isEmpty || smart != nil {
            guard var xf = object["transforms"] as? Obj, var fx = object["layer_effects"] as? Obj else { throw Problem.malformed }
            names.formUnion(try poses("translation", "Vec3", [.layerX,.layerY], in: &xf,
                                      base: [a.x.value(at: 0),a.y.value(at: 0)], smart: smart,
                                      clips: src.map { ($0.0,[$0.1.x,$0.1.y]) }) { xyz(delta(Vec2($0[0], $0[1]))) })
            names.formUnion(try poses("scale", "Vec3", [.layerScaleX,.layerScaleY], in: &xf,
                                      base: [a.scaleX.value(at: 0),a.scaleY.value(at: 0)], smart: smart,
                                      clips: src.map { ($0.0,[$0.1.scaleX,$0.1.scaleY]) }) { xyz(Vec2($0[0],$0[1]),1) })
            names.formUnion(try poses("rotation_z", "Val", [.layerRotation], in: &xf, base: [a.rotation.value(at: 0)],
                                      smart: smart, clips: src.map { ($0.0,[$0.1.rotation]) }) { -$0[0] * Angle.deg2rad })
            names.formUnion(try poses("alpha", "Val", [.layerOpacity], in: &fx, base: [a.opacity.value(at: 0)],
                                      smart: smart, clips: src.map { ($0.0,[$0.1.opacity]) }) { max(0,min(1,$0[0])) })
            if (fx["alpha"] as? Obj)?["actions"] != nil { object["animated_layer_effects"] = true }
            if let gate = smart?.first(where:{ $0.property == .layerVisibility }),
               MohoPreflight.supportsSmartVisibility(layer,in:p) {
                // This is an absolute Bool pose with an open setup, NOT an
                // additive numeric pose. Do not merge a nearly equal stop
                // into another property: that would move a discontinuity.
                var count = 0
                for branch in actionDials[gate.driver] ?? [] {
                    let stops = gate.stops.filter { branch.angles.contains($0.angle) }
                        .sorted { abs($0.angle) < abs($1.angle) }
                    guard !stops.isEmpty else { continue }
                    let frames = [0] + stops.map { branch.frame($0.angle) }
                    let values:[Any] = [true] + stops.map { ($0.delta == 1) as Any }
                    try attach(channel("Bool",frames,values),as:branch.name,to:&fx,key:"visibility")
                    names.insert(branch.name)
                    count += stops.count
                }
                guard count == gate.stops.count else { throw Problem.malformed }
                object["animated_layer_effects"] = true
            }
            object["transforms"] = xf; object["layer_effects"] = fx
            for (clip, anim) in src where !anim.switchIndex.isEmpty {
                if anim.switchIndex.isMuted {
                    notes.insert("静音的换画动作源轨已跳过。")
                    continue
                }
                guard let children = object["layers"] as? [Obj], layer.kind == .switchLayer,
                      let title = actionTitles[clip.id] else { throw MohoPreflight.ActionProblem.keys }
                let labels = children.compactMap { $0["name"] as? String }
                guard let plan = try MohoPreflight.actionSwitchPlan(anim.switchIndex, duration: clip.duration,
                                                                   clock: p.frameClock, childCount: labels.count)
                else { continue }
                if plan.sampled { notes.insert("动作内非整帧切点顺延到下一个画格。") }
                guard plan.frames.count <= samplesLeft else { throw MohoPreflight.ActionProblem.documentSamples }
                let pose = channel("String", plan.frames, plan.choices.map { labels[$0] })
                try attach(pose, as: title, to: &object, key: "switch_keys")
                names.insert(title)
            }
        }
        if !names.isEmpty { object["actions"] = catalog(names) }
    }
}

extension MohoWriter {
    private enum BakePath: Hashable {
        case layer(Int, WritableKeyPath<LayerAnimation, Track>)
        case bone(Int, WritableKeyPath<BoneAnimation, Track>)

        func track(_ project: Project) -> Track {
            switch self {
            case let .bone(i,path): return project.bones[i].anim[keyPath: path]
            case let .layer(i,path): return project.layers[i].anim[keyPath: path]
            }
        }
        func install(_ t: Track, into project: inout Project) {
            switch self {
            case let .bone(i,path): project.bones[i].anim[keyPath: path] = t
            case let .layer(i,path): project.layers[i].anim[keyPath: path] = t
            }
        }
    }

    /// Preserve placements, weighted overlaps, repeat seams and linked
    /// snapshots visually at the document rate. Do not bake *all* channels
    /// or a solved Pose: that would apply bone and dial transforms twice.
    func bakeInstances() throws {
        let sources = p.linkedSceneList.compactMap(\.actionPlayback)
        guard !sources.isEmpty || !p.actionInstanceList.isEmpty else { return }
        let boneSlots = Dictionary(uniqueKeysWithValues: p.bones.enumerated().map { ($1.id,$0) })
        let layerSlots = Dictionary(uniqueKeysWithValues: p.layers.enumerated().map { ($1.id,$0) })
        let bonePaths: [WritableKeyPath<BoneAnimation, Track>] = [\.x,\.y,\.rotation,\.scaleX]
        let layerPaths: [WritableKeyPath<LayerAnimation, Track>] = [\.x,\.y,\.rotation,\.scaleX,\.scaleY,\.opacity,\.switchIndex]
        var paths = Set<BakePath>()
        var effort = p.layers.count + p.bones.count
        func collect(_ clips: [ActionClip], _ placements: [ActionInstance]) throws {
            for place in placements where !place.muted && place.weight > 0 && place.start < p.duration {
                guard let clip = clips.first(where: { $0.id == place.clipID }) else { throw Problem.malformed }
                effort += clips.count + clip.layers.count + clip.bones.count
                for (id, anim) in clip.bones {
                    guard let i = boneSlots[id] else { continue }
                    if !anim.scaleY.isEmpty { notes.insert("动作实例的纵向骨骼缩放不能写入单轴骨长。") }
                    for key in bonePaths where !anim[keyPath:key].isEmpty && !anim[keyPath:key].isMuted {
                        paths.insert(.bone(i,key))
                        effort += anim[keyPath:key].keys.count
                    }
                }
                for (id, anim) in clip.layers {
                    guard let i = layerSlots[id] else { continue }
                    for key in layerPaths where !anim[keyPath:key].isEmpty && !anim[keyPath:key].isMuted {
                        paths.insert(.layer(i,key))
                        effort += anim[keyPath:key].keys.count
                    }
                }
            }
        }
        try collect(p.actionList, p.actionInstanceList)
        for src in sources { try collect(src.clips,src.instances) }
        notes.insert("动作实例仅按帧写入受影响的主线轨；不带引用、权重、重复和关联工程的实例设置。")
        guard !paths.isEmpty else { return }
        let ordered = Array(paths)
        effort += ordered.reduce(0) { $0 + $1.track(p).keys.count }
        guard effort <= workLeft / end, ordered.count <= samplesLeft / end else { throw Problem.limit }
        workLeft -= effort * end
        var result = ordered.map { key -> Track in
            let src = key.track(p)
            return Track(defaultValue: src.defaultValue, isDiscrete: src.isDiscrete)
        }
        for frame in 1...end {
            let time = seconds(frame), current = p.evaluatingActions(at: time)
            for i in ordered.indices {
                let v = ordered[i].track(current).value(at: time)
                guard v.isFinite else { throw Problem.malformed }
                if result[i].isDiscrete && result[i].keys.last?.value == v { continue }
                // Only remove a middle sample if the three points really
                // form a straight line. Preserve hold boundaries and reversals.
                if !result[i].isDiscrete, result[i].keys.count >= 2 {
                    let n = result[i].keys.count
                    let a = result[i].keys[n-2], b = result[i].keys[n-1]
                    let y = a.value + (v - a.value) * (b.time - a.time) / (time - a.time)
                    if abs(y - b.value) <= 1e-10 { result[i].keys.removeLast() }
                }
                result[i].keys.append(Keyframe(time: time, value: v, easing: .linear))
            }
        }
        for i in ordered.indices { ordered[i].install(result[i], into: &p) }
    }
}
