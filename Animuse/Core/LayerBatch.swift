import Foundation

/// Treat a pick as a transient selection, not a new group in the document. The
/// depth/camera does not change while a set is transformed in canvas-world units.
enum LayerBatch {
    enum Problem: LocalizedError {
        case selection, time, locked, driven, shear, numeric
        var errorDescription: String? {
            switch self {
            case .selection: return "请选择 2–64 个不同图层，并指定其中的主选图层。"
            case .time: return "请把播放头移到工程范围内。"
            case .locked: return "选择含只读工程引用；请在原工程编辑或先解除关联。"
            case .driven: return "选择含当前受智能骨、动作引用、已静音或程序修饰器控制的变换通道，未修改任何对象。"
            case .shear: return "该旋转经过非等比父层会产生本图层不支持的斜切。试平移、等比缩放或改选父层。"
            case .numeric: return "变换数值、图层坐标或比例超出工作范围。"
            }
        }
    }

    private static let props: [LayerProperty] = [.x, .y, .rotation, .scaleX, .scaleY]
    private static func editable(_ ids: [UUID], in p: Project, allowSingle: Bool = false) throws -> [Layer] {
        guard ((allowSingle ? 1 : 2)...64).contains(ids.count), Set(ids).count == ids.count else { throw Problem.selection }
        let layers = ids.compactMap { p.layer($0) }
        guard layers.count == ids.count else { throw Problem.selection }
        let selected = Set(ids)
        guard !p.linkedSceneList.contains(where: { link in
            selected.contains(link.groupID) || link.layers.values.contains(where: selected.contains)
        }) else { throw Problem.locked }
        return layers
    }

    private static func near(_ x: Double, _ y: Double) -> Bool {
        abs(x-y) <= 1e-9 * max(1, abs(x), abs(y))
    }

    /// Input and edits are evaluated at the same snapped project frame. In a
    /// nested selection only highest picked ancestors get keys: their selected
    /// children inherit the operation once, as do the non-selected siblings.
    @discardableResult
    static func apply(ids: [UUID], primary: UUID, delta: Vec2, rotation: Double, scale: Double,
                      time: Double, in p: inout Project, allowSingle: Bool = false) throws -> Int {
        let layers = try editable(ids, in: p, allowSingle: allowSingle)
        guard let main = layers.first(where: { $0.id == primary }) else { throw Problem.selection }
        guard abs(delta.x) <= 100_000, abs(delta.y) <= 100_000,
              abs(rotation) <= 360, (0.05...20).contains(scale) else { throw Problem.numeric }
        guard time.isFinite, p.duration.isFinite, time >= 0, time <= p.duration,
              p.duration > 0, p.duration < 86_400, (1...240).contains(p.fps) else { throw Problem.time }
        if delta == .zero && near(rotation, 0) && near(scale, 1) { return 0 }
        let fps = p.frameRate
        let t = min((time*fps).rounded(), (p.duration*fps+1e-9).rounded(.down)) / fps
        let selected = Set(ids)
        // Validate ancestry before querying Pose, including any imported cycles.
        var roots = [Layer]()
        for l in layers {
            var next = l.parentID, seen = Set([l.id]), inherited = false
            while let id = next {
                guard seen.insert(id).inserted, seen.count <= 256, let parent = p.layer(id) else { throw Problem.selection }
                inherited = inherited || selected.contains(id)
                next = parent.parentID
            }
            if !inherited { roots.append(l) }
        }
        // Reject a picked ancestor of read-only linked artwork too; otherwise
        // the linked hierarchy can be moved outside the reference lifecycle.
        let affected = Set(roots.flatMap { [$0.id] + p.descendants(ofLayer: $0.id) })
        guard !p.linkedSceneList.contains(where: { !affected.isDisjoint(with: $0.layers.values) || affected.contains($0.groupID) })
        else { throw Problem.locked }

        // A path follower has no ordinary XY origin to invert. Keying
        // its composed world transform as XY would move it twice.
        guard !roots.contains(where: { $0.pathFollow != nil }) else { throw Problem.driven }
        var flat = p
        flat.camera = CameraAnimation()
        let pose = Pose(project: flat, time: t)
        let evaluated = flat.evaluatingActions(at: t)
        guard let primaryWorld = pose.layerTransform[primary] else { throw Problem.selection }
        let pivot = primaryWorld.apply(main.pivot)
        guard VectorPointAnimation.valid(pivot) else { throw Problem.numeric }
        let change = AffineTransform.translation(pivot + delta) * .rotation(radians: rotation * Angle.deg2rad)
            * .scale(scale, scale) * .translation(-pivot)

        func valid(_ m: AffineTransform) -> Bool { m.array.allSatisfy { $0.isFinite && abs($0) <= 1e8 } }
        func det(_ m: AffineTransform) -> Double { m.a*m.d - m.b*m.c }
        var out = p
        var changed = 0
        for l in roots {
            guard var new = out.layer(l.id), let idx = out.layerIndex(l.id),
                  let oldWorld = pose.layerTransform[l.id] else { throw Problem.selection }
            let parentWorld = l.parentID.flatMap { pose.layerTransform[$0] } ?? .identity
            guard valid(parentWorld), abs(det(parentWorld)) > 1e-10 else { throw Problem.numeric }
            let old = parentWorld.inverted * oldWorld
            let desired = parentWorld.inverted * change * oldWorld
            guard valid(old), valid(desired) else { throw Problem.numeric }
            let c1 = Vec2(desired.a, desired.b), c2 = Vec2(desired.c, desired.d)
            guard c1.length >= 0.001, c2.length >= 0.001,
                  c1.length <= 100, c2.length <= 100 else { throw Problem.numeric }
            guard abs(c1.dot(c2)) <= 1e-8*c1.length*c2.length else { throw Problem.shear }
            let evaluatedAnim = evaluated.layer(l.id)?.anim ?? l.anim
            let sign = evaluatedAnim.scaleX.value(at:t) < 0 ? -1.0 : 1.0
            let sx = sign*c1.length, sy = det(desired) / sx
            let oldRotation = evaluatedAnim.rotation.value(at:t)
            let oldPivot = old.apply(l.pivot) - l.pivot
            let position = desired.apply(l.pivot) - l.pivot
            let targetRadians = atan2(desired.b/sx,desired.a/sx)
            // Retain the requested full turns even when the terminal matrix is
            // identical. Mirrored parents reverse the direction of a world turn.
            let seedRotation = oldRotation + rotation * (det(parentWorld) < 0 ? -1 : 1)
            let rotation = seedRotation + Angle.difference(targetRadians,seedRotation*Angle.deg2rad)*Angle.rad2deg
            guard abs(det(old)) > 1e-10 else { throw Problem.numeric }
            let before = [oldPivot.x, oldPivot.y, oldRotation, sign * Vec2(old.a,old.b).length,
                          det(old)/(sign * Vec2(old.a,old.b).length)]
            let values = [position.x, position.y, rotation, sx, sy]
            var layerChanged = false
            for index in props.indices where !near(before[index],values[index]) {
                let prop = props[index]
                guard values[index].isFinite, abs(values[index]) <= (prop == .rotation ? 36_000 : 1_000_000) else {
                    throw Problem.numeric
                }
                let track = new.anim[prop]
                guard !track.isMuted, !track.isDiscrete, track.modifier == nil,
                      !isDriven(prop, layer: l.id, time: t, in: p) else { throw Problem.driven }
                var a = track
                if a.isEmpty && t > 1e-8 { a.keys = [Keyframe(time: 0, value: before[index], easing: .linear)] }
                if let key = a.keys.firstIndex(where: { abs($0.time-t) <= 1e-8 }) {
                    a.keys[key].value = values[index]
                } else {
                    let insertion = a.keys.firstIndex(where: { $0.time > t }) ?? a.keys.count
                    a.keys.insert(Keyframe(time:t, value:values[index]),at:insertion)
                }
                new.anim[prop] = a
                layerChanged = true
            }
            if layerChanged { out.layers[idx] = new; changed += 1 }
        }
        p = out
        return changed
    }

    private static func isDriven(_ prop: LayerProperty, layer id: UUID, time: Double, in p: Project) -> Bool {
        if p.layer(id)?.smartChannels?.contains(where: { channel in
            switch (prop,channel.property) {
            case (.x,.layerX), (.y,.layerY), (.rotation,.layerRotation),
                 (.scaleX,.layerScaleX), (.scaleY,.layerScaleY): return true
            default: return false
            }
        }) == true { return true }
        let drivers = p.smartBoneList.filter(\.enabled).flatMap(\.targets)
        if drivers.contains(where: { target in
            guard target.targetID == id else { return false }
            switch (prop,target.kind) {
            case (.x,.layerX), (.y,.layerY), (.scaleX,.layerScale), (.scaleY,.layerScale): return true
            default: return false
            }
        }) { return true }
        func has(_ clips: [ActionClip], _ instances: [ActionInstance]) -> Bool {
            instances.contains { ref in
                guard let clip = clips.first(where: { $0.id == ref.clipID }),
                      ref.localTime(at:time,length:clip.duration) != nil else { return false }
                return clip.layers[id].map { !$0[prop].isEmpty } ?? false
            }
        }
        return has(p.actionList,p.actionInstanceList) || p.linkedSceneList.contains { link in
            link.actionPlayback.map { has($0.clips,$0.instances) } ?? false
        }
    }

    @discardableResult
    static func setVisible(ids: [UUID], visible: Bool, in p: inout Project) throws -> Int {
        let layers = try editable(ids,in:p)
        var changed = 0
        for l in layers where l.visible != visible {
            if let i = p.layerIndex(l.id) { p.layers[i].visible = visible; changed += 1 }
        }
        return changed
    }
}
