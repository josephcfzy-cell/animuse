import Foundation

public struct CameraState: Hashable {
    public var zoom: Double
    public var center: Vec2
    public init(zoom: Double = 1, center: Vec2 = .zero) { self.zoom = zoom; self.center = center }
}

public struct ParticleInstance: Hashable {
    public var transform: AffineTransform
    public var opacity: Double
}

/// xorshift64* – deterministic randomness so particles look the same on every render / export frame.
public struct SeededRandom {
    public var state: UInt64
    public init(seed: Int) { state = (UInt64(truncatingIfNeeded: seed) &* 0x9E3779B97F4A7C15) | 1 }
    public mutating func next() -> Double {
        state ^= state >> 12; state ^= state << 25; state ^= state >> 27
        // Parentheses matter: `>>` binds tighter than `&*`, so without them the value is hashed by a shifted constant.
        return Double((state &* 0x2545F4914F6CDD1D) >> 11) / Double(1 << 53)
    }
    public mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}

/// Fully evaluated scene at one instant: bone matrices, layer transforms, visibility, particles.
public struct Pose {
    public let project: Project
    public let time: Double
    public private(set) var boneRest: [UUID: AffineTransform] = [:]
    public private(set) var boneWorld: [UUID: AffineTransform] = [:]
    public private(set) var layerTransform: [UUID: AffineTransform] = [:]
    public private(set) var layerOpacity: [UUID: Double] = [:]
    public private(set) var activeChild: [UUID: UUID] = [:]
    public private(set) var particleTransforms: [UUID: [ParticleInstance]] = [:]
    /// Layer id → index in `project.layers`, so parent lookups stay O(1) on big stages.
    private var layerIndex: [UUID: Int] = [:]
    public var camera: CameraState

    public init(project: Project, time t: Double) {
        self.project = project
        self.time = t
        self.camera = CameraState()

        for (i, l) in project.layers.enumerated() where layerIndex[l.id] == nil { layerIndex[l.id] = i }
        for bone in project.orderedBones {
            let local = AffineTransform.translation(bone.head)
                * AffineTransform.rotation(radians: bone.restAngle * Angle.deg2rad)
            let parent = bone.parentID.flatMap { boneRest[$0] } ?? .identity
            boneRest[bone.id] = parent * local
        }
        // Smart bones: the source bone's keyed rotation drives other properties (Moho "Smart Bones").
        var smartBoneRotation: [UUID: Double] = [:]
        var smartLayerX: [UUID: Double] = [:], smartLayerY: [UUID: Double] = [:]
        var smartLayerScale: [UUID: Double] = [:], smartLayerOpacity: [UUID: Double] = [:]
        var smartSwitch: [UUID: Double] = [:]
        for sb in project.smartBoneList where sb.enabled {
            guard let src = project.bone(sb.boneID) else { continue }
            let u = sb.output(at: src.anim.rotation.value(at: t))
            for target in sb.targets {
                switch target.kind {
                case .layerSwitch:
                    // Dead zone near inputMin; the rest pose (u ≈ 0.5) rounds to the `from` child, keyed switches keep working.
                    let v = u <= 0.2 ? target.from : target.from + (target.to - target.from) * ((u - 0.2) / 0.8)
                    if Int(v.rounded()) != Int(target.from.rounded()) { smartSwitch[target.targetID] = v }
                default:
                    // Continuous outputs: neutral (= from) at rest, towards `to` past 50 % of the range.
                    let w = max(0, min(1, (u - 0.5) * 2))
                    let v = target.from + (target.to - target.from) * w
                    if abs(v - target.from) > 1e-9 {
                        switch target.kind {
                        case .boneRotation: smartBoneRotation[target.targetID] = v
                        case .layerX: smartLayerX[target.targetID] = v
                        case .layerY: smartLayerY[target.targetID] = v
                        case .layerScale: smartLayerScale[target.targetID] = v
                        case .layerOpacity: smartLayerOpacity[target.targetID] = v
                        case .layerSwitch: break
                        }
                    }
                }
            }
        }
        for bone in project.orderedBones {
            let a = bone.anim
            // Translation is a world-aligned offset layered on top of the parent chain (feels natural on a touch screen).
            var rotDelta = a.rotation.isEmpty ? (smartBoneRotation[bone.id] ?? 0) : a.rotation.value(at: t)
            if let c = bone.constraints { rotDelta = c.clamp(rotDelta) }
            let local = AffineTransform.translation(bone.head)
                * AffineTransform.rotation(radians: (bone.restAngle + rotDelta) * Angle.deg2rad)
                * AffineTransform.scale(a.scaleX.value(at: t), a.scaleY.value(at: t))
            let parent = bone.parentID.flatMap { boneWorld[$0] } ?? .identity
            boneWorld[bone.id] = AffineTransform.translation(Vec2(a.x.value(at: t), a.y.value(at: t))) * (parent * local)
        }
        // Live IK: bones with an IK target re-aim their two-bone chain every frame (no bake needed).
        let ikBones = project.orderedBones.filter { $0.ikTargetID != nil }
        if !ikBones.isEmpty {
            func rebuild(_ bone: Bone) {
                let a = bone.anim
                var rotDelta = a.rotation.isEmpty ? 0 : a.rotation.value(at: t)
                if let c = bone.constraints { rotDelta = c.clamp(rotDelta) }
                if let fixed = forcedRotation[bone.id] { rotDelta = fixed }
                let local = AffineTransform.translation(bone.head)
                    * AffineTransform.rotation(radians: (bone.restAngle + rotDelta) * Angle.deg2rad)
                    * AffineTransform.scale(a.scaleX.value(at: t), a.scaleY.value(at: t))
                let parent = bone.parentID.flatMap { boneWorld[$0] } ?? .identity
                boneWorld[bone.id] = AffineTransform.translation(Vec2(a.x.value(at: t), a.y.value(at: t))) * (parent * local)
            }
            func rebuildSubtree(_ id: UUID) {
                var frontier = project.children(of: id)
                while let b = frontier.popLast() {
                    rebuild(b)
                    frontier.append(contentsOf: project.children(of: b.id))
                }
            }
            var forcedRotation: [UUID: Double] = [:]
            for bone in ikBones {
                guard let tid = bone.ikTargetID, let parent = bone.parentID.flatMap({ project.bone($0) }) else { continue }
                let target = (boneWorld[tid] ?? .identity).apply(.zero)
                let root = (boneWorld[parent.id] ?? .identity).apply(.zero)
                var sol = IK.solve(root: root, l1: parent.length, l2: bone.length, target: target, bend: bone.bendSign)
                let grandWorldAngle = parent.parentID.flatMap { boneWorld[$0]?.rotation } ?? 0
                let parentRestWorld = grandWorldAngle + parent.restAngle * Angle.deg2rad
                var dA = Angle.difference(sol.a, parentRestWorld) * Angle.rad2deg
                if let c = parent.constraints { dA = c.clamp(dA) }
                let aA = parentRestWorld + dA * Angle.deg2rad
                let elbow = root + Vec2(cos(aA), sin(aA)) * parent.length
                var dB = Angle.normalize(atan2(target.y - elbow.y, target.x - elbow.x) - aA - bone.restAngle * Angle.deg2rad) * Angle.rad2deg
                if let c = bone.constraints { dB = c.clamp(dB) }
                _ = sol
                forcedRotation[parent.id] = dA
                forcedRotation[bone.id] = dB
                sol = (a: aA, b: aA + (bone.restAngle + dB) * Angle.deg2rad)
                rebuild(parent)
                rebuild(bone)
                rebuildSubtree(parent.id)
            }
        }
        for layer in project.layers {
            let a = layer.anim
            let pivot = layer.pivot
            let dx = a.x.isEmpty ? (smartLayerX[layer.id] ?? 0) : a.x.value(at: t)
            let dy = a.y.isEmpty ? (smartLayerY[layer.id] ?? 0) : a.y.value(at: t)
            let sc = smartLayerScale[layer.id]
            let m = AffineTransform.translation(pivot + Vec2(dx, dy))
                * AffineTransform.rotation(radians: a.rotation.value(at: t) * Angle.deg2rad)
                * AffineTransform.scale(a.scaleX.isEmpty ? (sc ?? 1) : a.scaleX.value(at: t),
                                       a.scaleY.isEmpty ? (sc ?? 1) : a.scaleY.value(at: t))
                * AffineTransform.translation(-pivot)
            layerTransform[layer.id] = m
            let op = a.opacity.isEmpty ? (smartLayerOpacity[layer.id] ?? 1) : a.opacity.value(at: t)
            layerOpacity[layer.id] = layer.visible ? op : 0
            if layer.kind == .switchLayer, !layer.childIDs.isEmpty {
                let raw = smartSwitch[layer.id] ?? a.switchIndex.value(at: t)
                let i = max(0, min(layer.childIDs.count - 1, Int(raw.rounded())))
                activeChild[layer.id] = layer.childIDs[i]
            }
            if layer.kind == .particle, let ps = layer.particle {
                var rng = SeededRandom(seed: ps.seed)
                var out: [ParticleInstance] = []
                let fixed = ps.scatterPoints ?? []
                out.reserveCapacity(max(1, max(ps.count, fixed.count)))
                let wander: Double = (ps.drift.x == 0 && ps.drift.y == 0) ? (ps.kind == "fireflies" ? 70 : 0) : 0
                for idx in 0..<(fixed.isEmpty ? max(1, ps.count) : fixed.count) {
                    let bx = fixed.isEmpty ? rng.next() * ps.areaW : fixed[idx].x
                    let by = fixed.isEmpty ? rng.next() * ps.areaH : fixed[idx].y
                    let sz = rng.range(ps.sizeMin, ps.sizeMax)
                    let ph = rng.next() * 360, tw = rng.next()
                    func wrap(_ v: Double, _ m: Double) -> Double { let r = v.truncatingRemainder(dividingBy: m); return r < 0 ? r + m : r }
                    var px = wrap(bx + ps.drift.x * t, ps.areaW), py = wrap(by + ps.drift.y * t, ps.areaH)
                    if wander > 0 {
                        px = wrap(px + sin(t * 1.7 + ph * Angle.deg2rad) * wander, ps.areaW)
                        py = wrap(py + cos(t * 1.3 + ph * Angle.deg2rad) * wander, ps.areaH)
                    }
                    let tf = AffineTransform.translation(Vec2(px, py))
                        * AffineTransform.rotation(radians: (ph + ps.spin * t) * Angle.deg2rad)
                        * AffineTransform.scale(sz, sz)
                    let opacity = ps.twinkle ? 0.5 + 0.5 * sin(2 * .pi * (0.9 * tw * t + tw)) : 1
                    out.append(ParticleInstance(transform: tf, opacity: opacity))
                }
                particleTransforms[layer.id] = out
            }
        }
        // Groups carry their children: a group's (or switch's) own transform is composed in front of each descendant's.
        for layer in project.layers where layer.parentID != nil {
            var chain: [AffineTransform] = []
            var seen = Set<UUID>()
            var cur: Layer? = layer
            var combined = AffineTransform.identity
            var cycle = false
            while let l = cur, let pid = l.parentID {
                if seen.contains(pid) { cycle = true; break }
                seen.insert(pid)
                guard let parent = layerAt(pid) else { break }
                chain.append(layerTransform[parent.id] ?? .identity)
                cur = parent
            }
            if !cycle {
                for m in chain.reversed() { combined = combined * m }
                layerTransform[layer.id] = combined * (layerTransform[layer.id] ?? .identity)
            }
        }
        let cam = project.camera
        let zoom = cam.zoom.value(at: t)
        if (cam.useTrackCenter || !cam.x.isEmpty || !cam.y.isEmpty) && !(cam.x.isEmpty && cam.y.isEmpty) {
            camera = CameraState(zoom: zoom, center: Vec2(cam.x.value(at: t), cam.y.value(at: t)))
        } else {
            camera = CameraState(zoom: zoom, center: Vec2(project.canvasWidth / 2, project.canvasHeight / 2))
        }
    }

    // MARK: Layers

    /// O(1) layer lookup by id.
    public func layerAt(_ id: UUID) -> Layer? {
        layerIndex[id].map { project.layers[$0] }
    }

    public func effectiveOpacity(_ layer: Layer) -> Double {
        var o = layerOpacity[layer.id] ?? 0
        var cur = layer
        var seen = Set<UUID>()
        while let pid = cur.parentID, let pl = layerAt(pid), !seen.contains(pid) {
            seen.insert(pid)
            if pl.kind == .switchLayer, activeChild[pid] != cur.id { return 0 }
            o *= layerOpacity[pid] ?? 0
            cur = pl
        }
        return o
    }

    public func isVisible(_ layer: Layer) -> Bool { layer.isRenderable && effectiveOpacity(layer) > 0.001 }

    /// Switch-layer child currently shown (nil if layer is not a switch).
    public func activeSwitchChild(_ layer: Layer) -> Layer? {
        guard layer.kind == .switchLayer, let id = activeChild[layer.id] else { return nil }
        return project.layer(id)
    }

    // MARK: Bones

    public func skinMatrix(forBone id: UUID) -> AffineTransform {
        let w = boneWorld[id] ?? .identity
        let inv = (boneRest[id] ?? .identity).inverted
        return w * inv
    }
    public func boneHead(_ b: Bone) -> Vec2 { (boneWorld[b.id] ?? .identity).apply(.zero) }
    public func boneTail(_ b: Bone) -> Vec2 { (boneWorld[b.id] ?? .identity).apply(Vec2(b.length, 0)) }
    public func boneWorldAngle(_ b: Bone) -> Double { (boneWorld[b.id] ?? .identity).rotation }
    public func restHead(_ b: Bone) -> Vec2 { (boneRest[b.id] ?? .identity).apply(.zero) }
    public func restTail(_ b: Bone) -> Vec2 { (boneRest[b.id] ?? .identity).apply(Vec2(b.length, 0)) }

    /// Parent's animated world angle (0 for roots).
    public func parentWorldAngle(of b: Bone) -> Double {
        guard let pid = b.parentID, let p = project.bone(pid) else { return 0 }
        return boneWorldAngle(p)
    }

    /// Hit test: nearest bone segment within tolerance (world units).
    public func hitBone(at p: Vec2, tolerance: Double) -> Bone? {
        var best: (Bone, Double)?
        for b in project.bones {
            let d = p.distanceToSegment(boneHead(b), boneTail(b))
            if d <= tolerance && (best == nil || d < best!.1) { best = (b, d) }
        }
        return best?.0
    }
}

// MARK: - Skinned mesh

public struct SkinVertex: Hashable {
    public var position: Vec2
    public var uv: Vec2
    public var boneIndex: [Int]
    public var boneWeight: [Double]
}

public struct SkinMesh: Hashable {
    public var vertices: [SkinVertex]
    public var indices: [UInt32]
    public var isEmpty: Bool { vertices.isEmpty || indices.isEmpty }
}

public enum MeshBuilder {
    /// Row-major grid; vertex index = r * (columns + 1) + c.
    public static func grid(bounds: Rect, columns: Int, rows: Int) -> (positions: [Vec2], uvs: [Vec2], indices: [UInt32]) {
        let cols = max(1, columns), rws = max(1, rows)
        var positions: [Vec2] = [], uvs: [Vec2] = [], indices: [UInt32] = []
        for r in 0...rws {
            for c in 0...cols {
                let u = Double(c) / Double(cols), v = Double(r) / Double(rws)
                positions.append(Vec2(bounds.minX + bounds.width * u, bounds.minY + bounds.height * v))
                uvs.append(Vec2(u, v))
            }
        }
        let stride = cols + 1
        for r in 0..<rws {
            for c in 0..<cols {
                let i0 = UInt32(r * stride + c), i1 = i0 + 1, i2 = i0 + UInt32(stride), i3 = i2 + 1
                indices.append(contentsOf: [i0, i2, i1, i1, i2, i3])
            }
        }
        return (positions, uvs, indices)
    }

    public static func cellCount(for size: Double, targetCell: Double) -> Int {
        guard size > 0 else { return 1 }
        return max(1, min(24, Int((size / max(1, targetCell)).rounded())))
    }

    public static func weights(for p: Vec2, bones: [UUID], mode: BindingMode, rest: [UUID: AffineTransform], lengths: [UUID: Double]) -> (idx: [Int], w: [Double]) {
        guard !bones.isEmpty else { return ([0, 0, 0, 0], [0, 0, 0, 0]) }
        if mode == .rigid || bones.count == 1 { return ([0, 0, 0, 0], [1, 0, 0, 0]) }
        var scored: [(Int, Double)] = []
        for (i, id) in bones.enumerated() {
            guard let m = rest[id] else { continue }
            let a = m.apply(.zero)
            let b = m.apply(Vec2(lengths[id] ?? 0, 0))
            let d = p.distanceToSegment(a, b)
            scored.append((i, 1 / pow(d + 10, 2.4)))
        }
        scored.sort { $0.1 > $1.1 }
        let top = Array(scored.prefix(4))
        let sum = top.reduce(0) { $0 + $1.1 }
        var idx = [0, 0, 0, 0], w = [0.0, 0, 0, 0]
        guard sum > 0 else { return (idx, w) }
        for (k, s) in top.enumerated() { idx[k] = s.0; w[k] = s.1 / sum }
        return (idx, w)
    }

    public static func build(bounds: Rect, columns: Int, rows: Int, bones: [UUID], mode: BindingMode,
                             rest: [UUID: AffineTransform], lengths: [UUID: Double], targetCell: Double? = nil,
                             overrides: [Int: [UUID: Double]]? = nil) -> SkinMesh {
        var cols = columns, rws = rows
        if let cell = targetCell {
            cols = cellCount(for: bounds.width, targetCell: cell)
            rws = cellCount(for: bounds.height, targetCell: cell)
        }
        let g = grid(bounds: bounds, columns: cols, rows: rws)
        var verts: [SkinVertex] = []
        verts.reserveCapacity(g.positions.count)
        for (i, p) in g.positions.enumerated() {
            var w = weights(for: p, bones: bones, mode: mode, rest: rest, lengths: lengths)
            if let over = overrides?[i], !bones.isEmpty {
                // Painted weights: map bone → palette slot, keep the four strongest, normalise.
                var slots: [(Int, Double)] = []
                for (bid, v) in over { if let slot = bones.firstIndex(of: bid), v > 1e-6 { slots.append((slot, v)) } }
                let sum = slots.reduce(0) { $0 + $1.1 }
                if sum > 1e-6 {
                    slots.sort { $0.1 > $1.1 }
                    let top = Array(slots.prefix(4))
                    var idx = [0, 0, 0, 0], wts = [0.0, 0, 0, 0]
                    for (k, s) in top.enumerated() { idx[k] = s.0; wts[k] = s.1 / sum }
                    w = (idx, wts)
                }
            }
            verts.append(SkinVertex(position: p, uv: g.uvs[i], boneIndex: w.idx, boneWeight: w.w))
        }
        return SkinMesh(vertices: verts, indices: g.indices)
    }
}
