import Foundation

/// Two editable rig operations: compact-support point pin and a chain
/// authored from drawn control points. Both write real rig data, not poses.
enum LocalRigTools {
    enum Edit {
        case pin(layer: UUID, name: String, center: Vec2, radius: Double)
        case movePin(id: UUID, time: Double, position: Vec2)
        case resizePin(layer: UUID, id: UUID, radius: Double)
        case recenterPin(layer: UUID, id: UUID, center: Vec2, radius: Double)
        case removePin(layer: UUID, id: UUID)
        case chain(name: String, points: [Vec2])
    }
    enum Problem: LocalizedError {
        case name, nameTaken, point, source, resolution, duration, limit
        var errorDescription: String? {
            switch self {
            case .name: return "名称须为 1–40 个字，不得包含换行或控制字符。"
            case .nameTaken: return "已有同名骨骼；请改名以便明确选取。"
            case .point: return "请输入有限坐标；相邻建链点需要至少相距 3 像素。"
            case .source: return "请选择本机矢量层或静态 PNG，不能使用逐点绑定、变形网格、补片、特效或受保护图层。"
            case .resolution: return "针骨半径过小，无法覆盖矢量控制点或位图网格。"
            case .duration: return "选择片长范围内的一帧和本机针骨。"
            case .limit: return "叠加针场最多 16 个针骨，旧式矢量蒙皮最多 3 个、每条链需要 2–17 个点，工程不得超过 512 根骨骼。"
            }
        }
    }

    private static let pinTag = "local-rig:pin"
    private static let anchorTag = "local-rig:anchor"
    private static func clean(_ name: String) throws -> String {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...40).contains(title.count), title.utf8.count <= 160,
              !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw Problem.name }
        return title
    }
    private static func valid(_ p: Vec2) -> Bool { abs(p.x) <= 100_000 && abs(p.y) <= 100_000 }

    @discardableResult
    static func apply(_ edit: Edit, in project: inout Project, overlay: Bool = false) throws -> [UUID] {
        switch edit {
        case let .pin(id, raw, center, radius):
            let title = try clean(raw)
            guard !project.bones.contains(where: { $0.name == title || $0.name == title+" · 稳定基准" })
            else { throw Problem.nameTaken }
            guard valid(center), (8...2048).contains(radius) else { throw Problem.point }
            let i = try pinLayer(id,in:project)
            let layer = project.layers[i]
            if overlay || layer.kind == .image || layer.pinOverlayCount != nil ||
                (!layer.boundBoneIDs.isEmpty && !layer.tags.contains("local-rig:weighted")) {
                try checkOverlay(layer,in:project)
                guard (layer.pinOverlayCount ?? 0) < Layer.maxOverlayPins, layer.boundBoneIDs.count < 60,
                      project.bones.count < 512 else { throw Problem.limit }
                try checkInfluence(center:center,radius:radius,layer:layer)
                let pin = Bone(name:title,head:center,length:0,colorHex:"#39D8C6",tags:[pinTag,radiusTag(radius)])
                project.bones.append(pin)
                project.layers[i].boundBoneIDs.append(pin.id)
                project.layers[i].pinOverlayCount = (layer.pinOverlayCount ?? 0) + 1
                if !layer.tags.contains("local-rig:weighted") { project.layers[i].tags.append("local-rig:weighted") }
                return [pin.id]
            }
            let existing = try pinGroup(layer,in:project)
            guard existing.pins.count < 3, project.bones.count + (existing.anchor == nil ? 2 : 1) <= 512
            else { throw Problem.limit }
            try checkInfluence(center: center, radius:radius, layer:layer)
            let pin = Bone(name:title,head:center,length:0,colorHex:"#39D8C6",tags:[pinTag,radiusTag(radius)])
            let anchor = existing.anchor ?? Bone(name:title+" · 稳定基准",head:center,length:0,colorHex:"#8196A8",tags:[anchorTag])
            let group = existing.pins+[pin]
            let overrides = makeWeights(layer, pins:group, anchor:anchor.id)
            project.bones.append(pin)
            if existing.anchor == nil { project.bones.append(anchor) }
            project.layers[i].boundBoneIDs = group.map(\.id)+[anchor.id]
            project.layers[i].bindingMode = .smooth
            if !layer.tags.contains("local-rig:weighted") { project.layers[i].tags.append("local-rig:weighted") }
            project.layers[i].weightOverrides = overrides
            return existing.anchor == nil ? [pin.id,anchor.id] : [pin.id]
        case let .recenterPin(layerID,id,center,r):
            guard valid(center),(8...2048).contains(r) else { throw Problem.point }
            let i = try pinLayer(layerID,in:project)
            let layer = project.layers[i]
            guard let j = project.boneIndex(id),layer.boundBoneIDs.contains(id),
                  project.bones[j].tags.contains(pinTag),
                  project.bones[j].parentID == nil,project.bones[j].parentCuts == nil,
                  !project.bones.contains(where:{ $0.parentID == id || $0.switchedParentIDs.contains(id) || $0.ikHandles.contains(id) }),
                  !project.layers.contains(where:{ $0.id != layerID && $0.boundBoneIDs.contains(id) }),
                  !project.linkedSceneList.contains(where:{ $0.bones.values.contains(id) })
            else { throw Problem.source }
            if layer.pinOverlayCount != nil {
                try checkOverlay(layer,in:project)
                guard layer.overlayPins.contains(id) else { throw Problem.source }
            } else {
                let group = try pinGroup(layer,in:project)
                guard group.pins.contains(where:{ $0.id == id }) else { throw Problem.source }
            }
            try checkInfluence(center:center,radius:r,layer:layer)
            // Move the rest-space center, not a pose key. The authored
            // displacement tracks remain unchanged; absolute pin positions
            // shift with the new center. Rebuild legacy weights atomically.
            var draft = project
            draft.bones[j].head = center
            _ = try apply(.resizePin(layer:layerID,id:id,radius:r),in:&draft)
            try ProjectFile.validate(draft)
            project = draft
            return [id]
        case let .resizePin(layerID,id,r):
            guard (8...2048).contains(r) else { throw Problem.point }
            let i = try pinLayer(layerID,in:project)
            let layer = project.layers[i]
            if layer.pinOverlayCount != nil {
                try checkOverlay(layer,in:project)
                guard layer.overlayPins.contains(id), let j = project.boneIndex(id) else { throw Problem.source }
                try checkInfluence(center:project.bones[j].head,radius:r,layer:layer)
                project.bones[j].tags.removeAll { $0.hasPrefix(radiusPrefix) }
                project.bones[j].tags.append(radiusTag(r))
                return [id]
            }
            let existing = try pinGroup(layer,in:project)
            guard let k = existing.pins.firstIndex(where: { $0.id == id }), let j = project.boneIndex(id),
                  let anchor = existing.anchor else { throw Problem.source }
            try checkInfluence(center:existing.pins[k].head,radius:r,layer:layer)
            var pins = existing.pins
            pins[k].tags.removeAll { $0.hasPrefix(radiusPrefix) }
            pins[k].tags.append(radiusTag(r))
            project.layers[i].weightOverrides = makeWeights(layer, pins:pins, anchor:anchor.id)
            project.bones[j] = pins[k]
            return [id]
        case let .removePin(layerID,id):
            let i = try pinLayer(layerID,in:project)
            let layer = project.layers[i]
            guard layer.tags.contains("local-rig:weighted"), layer.boundBoneIDs.contains(id),
                  let pin = project.bone(id), pin.tags.contains(pinTag),
                  !project.linkedSceneList.contains(where:{ $0.bones.values.contains(id) })
            else { throw Problem.source }
            if layer.pinOverlayCount != nil {
                try checkOverlay(layer,in:project)
                guard layer.overlayPins.contains(id) else { throw Problem.source }
            } else { _ = try pinGroup(layer,in:project) }
            var draft = project
            var discarded: Set<UUID> = [id]
            draft.removeBone(id)
            if layer.pinOverlayCount == nil, layer.boundBoneIDs.count == 2,
               let anchor = layer.boundBoneIDs.last, project.bone(anchor)?.tags.contains(anchorTag) == true {
                discarded.insert(anchor); draft.removeBone(anchor)
            }
            // No cascaded deletion of children, stage lanes or dependencies.
            guard let updated = draft.layer(layerID) else { throw Problem.source }
            var expected = project
            expected.bones.removeAll { discarded.contains($0.id) }
            expected.layers[i] = updated
            guard draft == expected else { throw Problem.source }
            try ProjectFile.validate(draft)
            project = draft
            return []
        case let .movePin(id,time,position):
            guard valid(position), time.isFinite, time >= 0, time < project.duration, time < 1_000_000 else { throw Problem.duration }
            guard let i = project.boneIndex(id), project.bones[i].tags.contains(pinTag),
                  project.bones[i].parentID == nil, project.bones[i].parentCuts == nil,
                  !project.linkedSceneList.contains(where: { $0.bones.values.contains(id) }) else { throw Problem.duration }
            let offset = position - project.bones[i].head
            func stamp(_ old: Track, value: Double) -> Track {
                var t = old
                if t.keys.isEmpty && time > 0 { t.keys.append(Keyframe(time:0,value:t.defaultValue,easing:.easeInOut)) }
                if let index = t.keys.firstIndex(where: { abs($0.time-time) < 1e-9 }) {
                    t.keys[index].value = value
                } else {
                    let insertion = t.keys.firstIndex { $0.time > time } ?? t.keys.endIndex
                    t.keys.insert(Keyframe(time:time,value:value,easing:.easeInOut),at:insertion)
                }
                return t
            }
            project.bones[i].anim.x = stamp(project.bones[i].anim.x,value:offset.x)
            project.bones[i].anim.y = stamp(project.bones[i].anim.y,value:offset.y)
            return [id]
        case let .chain(raw,points):
            let name = try clean(raw)
            guard (2...17).contains(points.count), project.bones.count + points.count-1 <= 512 else { throw Problem.limit }
            guard points.allSatisfy(valid) else { throw Problem.point }
            var bases = [Bone]()
            var lastAngle = 0.0
            for i in 0..<points.count-1 {
                let delta = points[i+1]-points[i]
                guard (3...4096).contains(delta.length) else { throw Problem.point }
                let angle = delta.angle
                let local = i == 0 ? points[i] : AffineTransform.rotation(radians:-lastAngle).apply(points[i]-points[i-1])
                let title = "\(name)·\(i+1)"
                guard !project.bones.contains(where: { $0.name == title }) else { throw Problem.nameTaken }
                let part = Bone(name:title,parentID:bases.last?.id,head:local,length:delta.length,
                                restAngle:(angle-lastAngle)/Angle.deg2rad,colorHex:"#D4AD70",tags:["local-rig:stroke"])
                bases.append(part)
                lastAngle = angle
            }
            project.bones.append(contentsOf:bases)
            return bases.map(\.id)
        }
    }
    private static let radiusPrefix = "local-rig:radius:"
    private static func radiusTag(_ r: Double) -> String { radiusPrefix + String(r) }
    static func radius(of pin: Bone) -> Double? {
        pin.localPinRadius
    }

    private static func pinLayer(_ id:UUID,in p:Project) throws -> Int {
        guard let i = p.layerIndex(id), !p.linkedSceneList.contains(where: { $0.layers.values.contains(id) })
        else { throw Problem.source }
        let l = p.layers[i]
        guard !l.tags.contains(where:{ $0.hasPrefix("animuse:linked:") }), !l.hasPointRig,
              l.jointPatch == nil, !l.hasVisualEffects, !l.hasCurvers else { throw Problem.source }
        if l.kind == .image {
            guard l.isStaticRigBitmap(in:p), !p.layers.contains(where:{ $0.maskStencils.contains(where:{ $0.source == id }) })
            else { throw Problem.source }
        } else {
            guard l.kind == .vector, let art = l.art, !art.isEmpty, !art.hasLiquidShapes else { throw Problem.source }
        }
        return i
    }

    /// Keep the user's ordinary skin and painted overrides untouched.
    /// The pin field is evaluated separately, not as a fifth weight in a
    /// four-component palette that would silently discard a contributor.
    private static func checkOverlay(_ layer: Layer, in p: Project) throws {
        let base = Set(layer.skinBaseIDs)
        guard layer.boundBoneIDs.count == Set(layer.boundBoneIDs).count,
              layer.overlayPins.allSatisfy({ id in
                  guard let b = p.bone(id) else { return false }
                  return b.tags.contains(pinTag) && b.parentID == nil && b.parentCuts == nil && b.localPinRadius != nil
              }), base.allSatisfy({ id in
                  guard let b = p.bone(id) else { return false }
                  return !b.tags.contains(pinTag) && !b.tags.contains(anchorTag) && !b.isIKTarget
              }), !p.linkedSceneList.contains(where:{ link in layer.boundBoneIDs.contains(where:link.bones.values.contains) })
        else { throw Problem.source }
        if let weights = layer.weightOverrides {
            guard !base.isEmpty, weights.values.allSatisfy({ row in
                row.keys.allSatisfy(base.contains) && row.values.allSatisfy({ $0.isFinite && $0 >= 0 })
            }) else { throw Problem.source }
        }
    }

    private static func pinGroup(_ l:Layer,in p:Project) throws -> (pins:[Bone],anchor:Bone?) {
        if l.boundBoneIDs.isEmpty && l.weightOverrides == nil { return ([],nil) }
        guard l.tags.contains("local-rig:weighted"),
              let id = l.boundBoneIDs.last, let anchor = p.bone(id), anchor.tags.contains(anchorTag),
              anchor.parentID == nil, anchor.parentCuts == nil, anchor.anim.isEmpty,
              l.weightOverrides != nil, (2...4).contains(l.boundBoneIDs.count),
              l.boundBoneIDs.count == Set(l.boundBoneIDs).count else { throw Problem.source }
        let ids = Array(l.boundBoneIDs.dropLast())
        let pin = ids.compactMap { p.bone($0) }
        guard ids.count == pin.count, pin.allSatisfy({ $0.tags.contains(pinTag) && $0.parentID == nil && $0.parentCuts == nil }),
              !p.linkedSceneList.contains(where: { link in l.boundBoneIDs.contains(where: { link.bones.values.contains($0) }) })
        else { throw Problem.source }
        return (pin,anchor)
    }

    private static func checkInfluence(center:Vec2,radius:Double,layer:Layer) throws {
        let spec = layer.meshSpec(), b = spec.bounds
        guard b.width >= 4, b.height >= 4, b.width <= 200_000, b.height <= 200_000,
              center.x >= b.minX, center.x <= b.maxX, center.y >= b.minY, center.y <= b.maxY else { throw Problem.point }
        if layer.kind == .image {
            let g = layer.rasterSkinResolution
            guard radius > hypot(b.width/Double(g.columns),b.height/Double(g.rows)) else { throw Problem.resolution }
            return
        }
        guard let art = layer.art else { throw Problem.source }
        let slack = hypot(b.width/Double(spec.columns),b.height/Double(spec.rows))
        // A long segment with no interior control point has no local degree of freedom.
        guard radius > slack, PointEditing.points(in: art).contains(where: { $0.position.distance(to:center) < radius - slack })
        else { throw Problem.resolution }
    }

    private static func makeWeights(_ layer:Layer,pins:[Bone],anchor:UUID) -> [Int:[UUID:Double]] {
        let spec = layer.meshSpec()
        let g = MeshBuilder.grid(bounds:spec.bounds,columns:spec.columns,rows:spec.rows)
        let influence = pins.map { (bone:$0, radius:radius(of:$0)) }
        var weights = [Int:[UUID:Double]]()
        for (index,p) in g.positions.enumerated() {
            var values = [UUID:Double](), total = 0.0
            for (b,r) in influence {
                // Projects created before the radius was retained carry one
                // equivalent raw pin value in their existing mesh table.
                let w:Double
                if let r {
                    let edge = max(0,1-p.distance(to:b.head)/r)
                    w = edge*edge*(3-2*edge)
                } else { w = layer.weightOverrides?[index]?[b.id] ?? 0 }
                let clamped = w.isFinite ? min(1,max(0,w)) : 0
                values[b.id] = clamped
                total += clamped
            }
            if total > 1 { values = values.mapValues { $0/total } }
            values[anchor] = max(0,1-total)
            weights[index] = values
        }
        return weights
    }

    /// Turn a single stylus stroke into joints rather than evenly placing
    /// arbitrary nodes. Retain its strongest corners, then obey hard bounds.
    static func points(fromStroke input:[Vec2],tolerance:Double) throws -> [Vec2] {
        guard (2...4096).contains(input.count), input.allSatisfy(valid),
              (0.5...1024).contains(tolerance) else { throw Problem.point }
        var clean = [input[0]]
        for p in input.dropFirst() where p.distance(to:clean.last!) >= 3 { clean.append(p) }
        guard clean.count > 1 else { throw Problem.point }
        var selected = [0,clean.count-1]
        while selected.count < 17 {
            var best:(at:Int, slot:Int, error:Double)?
            for j in 0..<selected.count-1 {
                let a = selected[j],b = selected[j+1]
                if b <= a+1 { continue }
                for k in (a+1)..<b {
                    if clean[k].distance(to:clean[a]) < 3 || clean[k].distance(to:clean[b]) < 3 { continue }
                    let d = clean[k].distanceToSegment(clean[a],clean[b])
                    if d > (best?.error ?? tolerance) { best = (k,j+1,d) }
                }
            }
            guard let best else { break }
            selected.insert(best.at,at:best.slot)
        }
        let result = selected.map { clean[$0] }
        guard zip(result,result.dropFirst()).allSatisfy({ (3...4096).contains($0.0.distance(to:$0.1)) }) else { throw Problem.point }
        return result
    }

}
