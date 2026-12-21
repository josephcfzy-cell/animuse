import Foundation

/// Turns "dynamics" bones into damped springs that follow the animated pose, then bakes the result
/// into per-frame rotation keys (Moho's bone dynamics, but deterministic and export-safe).
public enum PhysicsBaker {
    public static func bake(project: inout Project, fps: Int, stiffnessScale: Double = 1) -> Int {
        let dynamic = project.bones.filter { $0.dynamics != nil }
        let rate = project.fps == fps ? project.frameRate : Double(fps)
        let frameCount = ceil(project.duration * rate - 1e-8)
        guard !dynamic.isEmpty, fps > 0, frameCount.isFinite, frameCount > 0, frameCount < Double(Int.max) else { return 0 }
        let frames = max(2, Int(frameCount))
        let dt = 1.0 / rate
        // Bake in topological order so a child's root/colliders see its already-baked parents.
        let ordered = project.orderedBones.filter { $0.dynamics != nil }
        var baked = 0
        for bone in ordered {
            guard var d = bone.dynamics else { continue }
            let animatedHierarchy = project.bones.contains { $0.parentCuts != nil }
            // The project is unchanged until this bone is written back. Reuse the
            // same evaluated pose for its target angles, root and collisions.
            var framePose = Pose(project: project, time: 0)
            // Weight scales inertia: a heavier bone responds slower to spring, wind and gravity.
            let mass = d.weight.isFinite ? max(0.05, min(20, d.weight)) : 1
            let k = d.stiffness * stiffnessScale / mass, c = d.damping / mass
            // Deterministic per-bone wind phase (String.hashValue is randomly seeded per process).
            let phase = Double(bone.name.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 360 }) * Angle.deg2rad
            var theta = framePose.boneWorldAngle(bone), omega = 0.0
            let sub = 4, h = dt / Double(sub)
            var keys: [Keyframe] = []
            keys.reserveCapacity(frames + 1)
            func rootAt(_ f: Int) -> Vec2 {
                let head = framePose.boneWorld[bone.id]?.apply(.zero) ?? .zero
                if animatedHierarchy { return head }
                // Bone head position = parent tail; recover it from the world matrix of the parent if present.
                if let pid = bone.parentID, let pm = framePose.boneWorld[pid] { return pm.apply(Vec2(project.bone(pid)?.length ?? 0, 0)) }
                return head
            }
            // Colliders: every other bone except the direct parent chain and own children (they always touch at joints).
            let baseRest = framePose.boneRest
            // Left sibling = same parent-chain column, previous column index (names are cloth_c<col>_r<row>).
            var leftSibling: UUID?
            if bone.tags.contains(where: { $0.hasPrefix("cloth_c") }), let colTag = bone.tags.first(where: { $0.hasPrefix("cloth_c") }), let col = Int(colTag.dropFirst("cloth_c".count)), col > 0 {
                let suffix = bone.name.components(separatedBy: "_r").last ?? ""
                leftSibling = project.bones.first { $0.name == "cloth_c\(col - 1)_r\(suffix)" }?.id
            }
            let descendantIDs = Set(project.descendants(ofBone: bone.id))
            var chainParent = bone.parentID
            var chainIDs = Set<UUID>()
            while let pid = chainParent, chainIDs.insert(pid).inserted { chainParent = project.bone(pid)?.parentID }
            let myColumn = bone.tags.first { $0.hasPrefix("cloth_c") }
            let colliders = (d.collide || d.selfCollide) ? project.bones.filter { b in
                if b.id == bone.id || (!animatedHierarchy && (descendantIDs.contains(b.id) || chainIDs.contains(b.id))) { return false }
                if b.tags.contains("cloth") {
                    // Cloth bones only collide with other cloth chains when self-collision is on.
                    guard d.selfCollide, b.tags.first(where: { $0.hasPrefix("cloth_c") }) != myColumn else { return false }
                }
                return d.collide || b.tags.contains("cloth")
            } : []
            var colliderSegments: [(Vec2, Vec2, Double)] = []
            func refreshColliders(_ f: Int) {
                guard d.collide || d.selfCollide else { return }
                var excluded = framePose.inactiveBoneIDs
                if animatedHierarchy {
                    let current = project.parented(at: framePose.time)
                    excluded.formUnion(current.descendants(ofBone: bone.id))
                    var ancestor = current.bone(bone.id)?.parentID
                    while let id = ancestor, excluded.insert(id).inserted { ancestor = current.bone(id)?.parentID }
                }
                colliderSegments = colliders.compactMap { c in
                    guard !excluded.contains(c.id) else { return nil }
                    let m = framePose.boneWorld[c.id] ?? .identity
                    let cr = c.dynamics?.radius ?? 12
                    return (m.apply(.zero), m.apply(Vec2(c.length, 0)), cr)
                }
            }
            func resolveCollisions(_ f: Int) {
                guard d.collide else { return }
                let root = rootAt(f)
                let tip = root + Vec2(cos(theta), sin(theta)) * bone.length
                for (ca, cb, cr) in colliderSegments {
                    let ab = cb - ca
                    let l2 = max(1e-9, ab.dot(ab))
                    let t = max(0, min(1, (tip - ca).dot(ab) / l2))
                    let q = ca + ab * t
                    let minD = cr + d.radius
                    let dv = tip - q
                    let dist = dv.length
                    if dist < minD {
                        let dir = dist > 1e-6 ? dv / dist : Vec2(cos(theta), sin(theta))
                        let newTip = q + dir * (minD + 0.5)
                        theta = atan2(newTip.y - root.y, newTip.x - root.x)
                        omega *= -0.3
                    }
                }
            }
            var hidden = false, hadHiddenFrames = false
            for f in 0...frames {
                if f != 0 { framePose = Pose(project: project, time: Double(f) * dt) }
                if framePose.inactiveBoneIDs.contains(bone.id) {
                    hidden = true
                    hadHiddenFrames = true
                    continue
                }
                let targetAngle = framePose.boneWorldAngle(bone)
                // Treat each newly exposed span like frame zero. A spring cannot
                // build momentum against an identity matrix while switched out.
                let resetSpring = hidden
                if hidden { theta = targetAngle; omega = 0; hidden = false }
                let parentAngle = framePose.parentWorldAngle(of: bone)
                refreshColliders(f)
                let root = rootAt(f)
                let time = Double(f) * dt
                if f > 0 && !resetSpring {
                    for _ in 0..<sub {
                        let diff = Angle.difference(targetAngle, theta)
                        var acc = k * diff - c * omega
                        // Wind and gravity are forces divided by the same weight-scaled
                        // mass as stiffness and damping, so a heavier bone responds slower.
                        if d.wind > 0 { acc += (d.wind * 60 * sin(time * 2.1 + phase) + d.wind * 25 * sin(time * 5.3 + phase * 1.7)) / mass }
                        // Gravity torque: the tip falls toward +y (down). The bone direction is
                        // (cos θ, sin θ), so the lever arm of a downward pull is cos θ.
                        if d.gravity != 0 { acc += d.gravity * cos(theta) / mass }
                        omega += acc * h
                        omega = max(-40, min(40, omega))
                        theta += omega * h
                        // Cloth coupling (position-based, unconditionally stable): pull towards keeping the
                        // rest offset from the left sibling's tip, which was baked just before by name order.
                        if d.clothCoupling > 0, let sibling = leftSibling {
                            let now = framePose.boneWorld
                            if let sm = now[sibling], let myRoot = now[bone.id] {
                                let sibLen = project.bone(sibling)?.length ?? 0
                                let offset = (baseRest[bone.id] ?? .identity).apply(Vec2(bone.length, 0)) - (baseRest[sibling] ?? .identity).apply(Vec2(sibLen, 0))
                                let sibTip = sm.apply(Vec2(sibLen, 0))
                                let myTip = myRoot.apply(Vec2(bone.length, 0))
                                // Tear: the link snaps when the sheet is stretched past the threshold.
                                if d.tearDistance > 0, (myTip - sibTip - offset).length > d.tearDistance {
                                    d.clothCoupling = 0
                                    d.torn = true
                                } else {
                                    let want = sibTip + offset
                                    let myHead = myRoot.apply(.zero)
                                    let wantAngle = atan2(want.y - myHead.y, want.x - myHead.x)
                                    theta += min(1, d.clothCoupling) * 0.2 * Angle.difference(wantAngle, theta)
                                }
                            }
                        }
                        resolveCollisions(f)
                        if let floor = d.floorY {
                            // Keep the tip above the ground: solve theta so tip.y == floor, pick the branch nearest theta.
                            let rel = (floor - root.y) / max(1, bone.length)
                            if abs(rel) <= 1, root.y + bone.length * sin(theta) > floor {
                                let a1 = asin(rel), a2 = Double.pi - a1
                                theta = abs(Angle.difference(a1, theta)) < abs(Angle.difference(a2, theta)) ? a1 : a2
                                omega *= -0.35
                            }
                        }
                    }
                }
                resolveCollisions(f)
                var local = (theta - parentAngle - bone.restAngle * Angle.deg2rad) * Angle.rad2deg
                if animatedHierarchy {
                    // Project the simulated world heading back through the
                    // *active* parent basis, including reflection and shear.
                    let m = framePose.parentBasis(of: bone)
                    let direction = m.inverted.applyVector(Vec2(cos(theta), sin(theta)))
                    let sign = bone.anim.scaleX.value(at: time) < 0 ? -1.0 : 1.0
                    let value = (direction * sign).angle - bone.restAngle * Angle.deg2rad
                    let previous = (keys.last?.value ?? bone.anim.rotation.value(at: time)) * Angle.deg2rad
                    local = (previous + Angle.difference(value, previous)) * Angle.rad2deg
                }
                keys.append(Keyframe(time: time, value: local, easing: .linear))
            }
            guard !keys.isEmpty, let i = project.boneIndex(bone.id) else { continue }
            if var dyn = project.bones[i].dynamics { dyn.clothCoupling = d.clothCoupling; dyn.torn = d.torn; project.bones[i].dynamics = dyn }
            if hadHiddenFrames {
                // Preserve authored keys, IDs and handles on dormant spans.
                let dormant = bone.anim.rotation.keys.filter { RigActivation(project, at: $0.time).inactive.contains(bone.id) }
                project.bones[i].anim.rotation.keys = (keys + dormant).sorted { $0.time < $1.time }
            } else {
                // Do not merge adjacent baked samples at high frame rates.
                project.bones[i].anim.rotation.keys = keys
            }
            baked += 1
        }
        return baked
    }

    /// Enables spring dynamics on every bone matching any of the tags (e.g. ["tail"], ["hair"]).
    @discardableResult
    public static func enable(on project: inout Project, tags: [String], stiffness: Double = 140, damping: Double = 11, wind: Double = 0, floorY: Double? = nil, collide: Bool = false, gravity: Double = 0, weight: Double = 1) -> Int {
        var n = 0
        for i in project.bones.indices where project.bones[i].tags.contains(where: { tags.contains($0) }) {
            let coupling: Double = project.bones[i].tags.contains("cloth") ? 1 : 0
            project.bones[i].dynamics = BoneDynamics(stiffness: stiffness, damping: damping, wind: wind, floorY: floorY, collide: collide, radius: project.bones[i].dynamics?.radius ?? 12, clothCoupling: coupling, gravity: gravity, weight: weight)
            n += 1
        }
        return n
    }
}

/// Cloth: a grid of bones laid over a layer (columns = chains hanging from `parent`, rows = segments),
/// bound to the mesh with smooth weights. Dynamics + coupling make it move like a sheet.
public enum ClothRigger {
    public struct Result { public var bones: [Bone]; public var columns: Int; public var rows: Int }

    public static func makeGrid(layer: Layer, parent: UUID, into project: inout Project, columns: Int = 3, rows: Int = 3,
                                stiffness: Double = 90, damping: Double = 7, wind: Double = 1.5, tearDistance: Double = 0) -> Result {
        let cols = max(1, min(6, columns)), rws = max(1, min(6, rows))
        let b = layer.bounds
        let parentBone = project.bone(parent)
        let parentRest = parentBone.map { pb -> AffineTransform in
            let pose = Pose(project: project, time: 0)
            return pose.boneRest[pb.id] ?? .identity
        } ?? .identity
        var bones: [Bone] = []
        var previous: [UUID?] = [UUID?](repeating: nil, count: cols)
        for r in 0..<rws {
            for c in 0..<cols {
                let x = b.minX + b.width * (Double(c) + 0.5) / Double(cols)
                let y = b.minY + b.height * Double(r) / Double(rws)
                let len = b.height / Double(rws)
                let name = String(format: "cloth_c%d_r%d", c, r)
                if r == 0 {
                    let localHead = parentRest.inverted.apply(Vec2(x, y))
                    let worldAngle = 90.0
                    let restAngle = Angle.normalize((worldAngle - parentRest.rotation * Angle.rad2deg) * Angle.deg2rad) * Angle.rad2deg
                    bones.append(Bone(name: name, parentID: parent, head: localHead, length: len, restAngle: restAngle, bendSign: 1, colorHex: "#FF2D55",
                                      tags: ["cloth", "cloth_c\(c)"], dynamics: BoneDynamics(stiffness: stiffness, damping: damping, wind: wind, collide: true, radius: 6, clothCoupling: 1.0, selfCollide: true, tearDistance: tearDistance)))
                } else {
                    bones.append(Bone(name: name, parentID: previous[c], head: Vec2(len, 0), length: len, restAngle: 0, bendSign: 1, colorHex: "#FF2D55",
                                      tags: ["cloth", "cloth_c\(c)"], dynamics: BoneDynamics(stiffness: stiffness, damping: damping, wind: wind, collide: true, radius: 6, clothCoupling: 1.0, selfCollide: true, tearDistance: tearDistance)))
                }
                previous[c] = bones.last?.id
            }
        }
        project.bones.append(contentsOf: bones)
        if let i = project.layerIndex(layer.id) {
            project.layers[i].boundBoneIDs = bones.map { $0.id }
            project.layers[i].bindingMode = .smooth
            project.layers[i].weightOverrides = nil
        }
        return Result(bones: bones, columns: cols, rows: rws)
    }
}

/// Parametric props and particle sprites, centred on the origin with radius ≈ 50.
public enum PropFactory {
    public static let names = ["star", "heart", "arrow", "bubble", "cloud", "bolt", "sparkle", "dot", "ring", "drop", "snowflake", "flower", "moon", "note", "leaf", "petal", "crate"]
    public static let labels: [String: String] = ["star": "星星", "heart": "爱心", "arrow": "箭头", "bubble": "对话气泡", "cloud": "云朵", "bolt": "闪电", "sparkle": "闪光", "dot": "圆点", "ring": "圆环", "drop": "雨滴", "snowflake": "雪花", "flower": "小花", "moon": "月亮", "note": "音符", "leaf": "叶", "petal": "花瓣", "crate": "箱子"]

    public static func normalized(_ name: String) -> String {
        let n = name.lowercased()
        if names.contains(n) { return n }
        for k in labels.keys.sorted() { if let v = labels[k], v.contains(n) || n.contains(v) { return k } }
        switch n {
        case let s where s.contains("star") || s.contains("星"): return "star"
        case let s where s.contains("heart") || s.contains("心"): return "heart"
        case let s where s.contains("arrow"): return "arrow"
        case let s where s.contains("bubble") || s.contains("气泡"): return "bubble"
        case let s where s.contains("cloud") || s.contains("云"): return "cloud"
        case let s where s.contains("bolt") || s.contains("lightning") || s.contains("闪电"): return "bolt"
        case let s where s.contains("spark"): return "sparkle"
        case let s where s.contains("rain") || s.contains("雨"): return "drop"
        case let s where s.contains("snow") || s.contains("flake"): return "snowflake"
        case let s where s.contains("flower") || s.contains("花"): return "flower"
        case let s where s.contains("moon") || s.contains("月"): return "moon"
        case let s where s.contains("note") || s.contains("音"): return "note"
        default: return "dot"
        }
    }

    public static func art(_ name: String, colorHex: String) -> VectorArt {
        let name = normalized(name)
        let dark = HexColor.darker(colorHex, 0.35)
        let grad = Gradient(fromHex: HexColor.lighter(colorHex, 0.35), toHex: colorHex, angleDeg: 90)
        var shapes: [VectorShape] = []
        func add(_ cmds: [PathCommand], _ fill: String, stroke: String? = dark, width: Double = 4, gradient: Gradient? = grad) {
            shapes.append(VectorShape(fillHex: fill, strokeHex: stroke, strokeWidth: width, commands: cmds, gradient: gradient))
        }
        switch name {
        case "star":
            add(starShape(points: 5, outer: 50, inner: 22), colorHex)
        case "snowflake":
            add(starShape(points: 6, outer: 50, inner: 11), "#FFFFFF", stroke: "#CFE9FF", width: 3, gradient: nil)
            add(Shapes.capsule(from: Vec2(-46, 0), to: Vec2(46, 0), width: 7), "#FFFFFF", stroke: nil, width: 0, gradient: nil)
            add(Shapes.capsule(from: Vec2(-40, -23), to: Vec2(40, 23), width: 7), "#FFFFFF", stroke: nil, width: 0, gradient: nil)
            add(Shapes.capsule(from: Vec2(-40, 23), to: Vec2(40, -23), width: 7), "#FFFFFF", stroke: nil, width: 0, gradient: nil)
        case "sparkle":
            add(starShape(points: 4, outer: 50, inner: 10), "#FFFFFF", stroke: "#FFE9A8", width: 3, gradient: Gradient(fromHex: "#FFFFFF", toHex: "#FFD36E"))
        case "heart":
            add(heartShape(size: 50), "#FF3B5C")
        case "arrow":
            add(Shapes.polygon([Vec2(-50, -14), Vec2(10, -14), Vec2(10, -32), Vec2(50, 0), Vec2(10, 32), Vec2(10, 14), Vec2(-50, 14)]), colorHex)
        case "bubble":
            add(Shapes.roundedRect(Rect(minX: -50, minY: -36, maxX: 50, maxY: 22), radius: 18), "#FFFFFF")
            add(Shapes.polygon([Vec2(-18, 20), Vec2(-2, 20), Vec2(-26, 46)]), "#FFFFFF", stroke: nil, width: 0, gradient: nil)
            for x in [-24.0, 0.0, 24.0] { add(Shapes.circle(center: Vec2(x, -7), r: 5), "#7A7A85", stroke: nil, width: 0, gradient: nil) }
        case "cloud":
            for (x, y, r) in [(-28.0, 6.0, 22.0), (0.0, -8.0, 30.0), (28.0, 8.0, 22.0)] { add(Shapes.circle(center: Vec2(x, y), r: r), "#FFFFFF", gradient: Gradient(fromHex: "#FFFFFF", toHex: "#DCE9FF")) }
            add(Shapes.roundedRect(Rect(minX: -46, minY: 4, maxX: 46, maxY: 30), radius: 13), "#FFFFFF", gradient: Gradient(fromHex: "#FFFFFF", toHex: "#DCE9FF"))
        case "bolt":
            add(Shapes.polygon([Vec2(10, -50), Vec2(-24, 4), Vec2(-2, 4), Vec2(-12, 50), Vec2(26, -10), Vec2(4, -10)]), "#FFD60A")
        case "crate":
            // Symmetric side-centre grip marks on the outer rectangle.
            add(Shapes.rect(Rect(minX:-50,minY:-32,maxX:50,maxY:32)), "#A97448",stroke: "#604225",width: 3,gradient: nil)
            add(Shapes.rect(Rect(minX:-44,minY:-26,maxX:44,maxY:26)), "#C99A63",stroke: "#80532F",width: 2,gradient: nil)
            for x in [-32.0,32.0] {
                add(Shapes.rect(Rect(minX:x-4,minY:-26,maxX:x+4,maxY:26)), "#865C37",stroke: nil,width: 0,gradient: nil)
            }
        case "dot":
            add(Shapes.circle(center: .zero, r: 22), colorHex)
        case "ring":
            add(Shapes.circle(center: .zero, r: 44), "#00000000", stroke: colorHex, width: 12, gradient: nil)
        case "drop":
            add(dropShape(), "#5AC8FA")
        case "flower":
            for i in 0..<6 { let a = Double(i) * 60 * Angle.deg2rad; add(Shapes.ellipse(center: Vec2(cos(a) * 26, sin(a) * 26), rx: 18, ry: 18), colorHex) }
            add(Shapes.circle(center: .zero, r: 16), "#FFE3B3", stroke: dark, width: 3, gradient: nil)
        case "moon":
            add(moonShape(), "#FFE9A8", stroke: "#E3B85C")
        case "leaf":
            add(leafShape(), colorHex, stroke: dark, width: 2, gradient: nil)
            add(Shapes.line(Vec2(46, -38), Vec2(-46, 38)), "#00000000", stroke: dark, width: 2, gradient: nil)
        case "petal":
            add(petalShape(), colorHex, stroke: dark, width: 2, gradient: Gradient(fromHex: HexColor.lighter(colorHex, 0.35), toHex: colorHex, angleDeg: 90))
        case "note":
            add(Shapes.ellipse(center: Vec2(-18, 28), rx: 16, ry: 12), colorHex)
            add(Shapes.rect(Rect(minX: -6, minY: -46, maxX: 2, maxY: 30)), colorHex, stroke: nil, width: 0, gradient: nil)
            add(Shapes.polygon([Vec2(2, -46), Vec2(36, -38), Vec2(36, -20), Vec2(2, -28)]), colorHex, stroke: nil, width: 0, gradient: nil)
        default:
            add(Shapes.circle(center: .zero, r: 22), colorHex)
        }
        return VectorArt(shapes: shapes)
    }

    public static func starShape(points: Int, outer: Double, inner: Double) -> [PathCommand] {
        var pts: [Vec2] = []
        for i in 0..<(points * 2) {
            let a = (Double(i) * 180 / Double(points) - 90) * Angle.deg2rad
            let r = i % 2 == 0 ? outer : inner
            pts.append(Vec2(cos(a) * r, sin(a) * r))
        }
        return Shapes.polygon(pts)
    }

    /// Pointed leaf built from two mirrored cubic curves, plus a vein.
    public static func leafShape() -> [PathCommand] {
        let a = Vec2(46, -38), b = Vec2(-46, 38)
        let d = (b - a).normalized, n = Vec2(-d.y, d.x)
        return [.move(a),
                .cubic(c1: a + d * 40 + n * 34, c2: b - d * 40 + n * 34, to: b),
                .cubic(c1: b - d * 40 - n * 34, c2: a + d * 40 - n * 34, to: a),
                .close]
    }

    /// Round-topped petal with a pointed base.
    public static func petalShape() -> [PathCommand] {
        [.move(Vec2(0, 44)),
         .cubic(c1: Vec2(-52, 6), c2: Vec2(-30, -46), to: Vec2(0, -44)),
         .cubic(c1: Vec2(30, -46), c2: Vec2(52, 6), to: Vec2(0, 44)),
         .close]
    }

    public static func heartShape(size s: Double) -> [PathCommand] {
        // Classic cubic heart, centred on the origin.
        let k = s / 50
        func p(_ x: Double, _ y: Double) -> Vec2 { Vec2(x * k, y * k) }
        return [
            .move(p(0, 38)),
            .cubic(c1: p(-60, -4), c2: p(-36, -52), to: p(0, -20)),
            .cubic(c1: p(36, -52), c2: p(60, -4), to: p(0, 38)),
            .close
        ]
    }

    public static func dropShape() -> [PathCommand] {
        Shapes.circle(center: Vec2(0, 14), r: 26) + [.move(Vec2(0, -46)), .cubic(c1: Vec2(10, -20), c2: Vec2(20, -2), to: Vec2(22, 12)),
         .cubic(c1: Vec2(22, 30), c2: Vec2(-22, 30), to: Vec2(-22, 12)), .cubic(c1: Vec2(-20, -2), c2: Vec2(-10, -20), to: Vec2(0, -46)), .close]
    }

    public static func moonShape() -> [PathCommand] {
        [.move(Vec2(14, -42)),
         .cubic(c1: Vec2(52, -24), c2: Vec2(52, 24), to: Vec2(14, 42)),
         .cubic(c1: Vec2(34, 20), c2: Vec2(34, -20), to: Vec2(14, -42)), .close]
    }

    /// Particle sprite for a kind ("rain" → drop, "snow" → snowflake, "stars" → sparkle, "hearts" → heart, else dot).
    public static func particleSprite(kind: String, colorHex: String?) -> VectorArt {
        let k = kind.lowercased()
        switch k {
        case "rain", "雨": return art("drop", colorHex: "#5AC8FA")
        case "snow", "雪": return art("snowflake", colorHex: "#FFFFFF")
        case "stars", "星": return art("sparkle", colorHex: "#FFFFFF")
        case "hearts", "爱心", "心": return art("heart", colorHex: colorHex ?? "#FF3B5C")
        case "confetti", "彩纸", "纸屑": return VectorArt(shapes: [VectorShape(fillHex: colorHex ?? "#FFD60A", strokeHex: nil, commands: Shapes.rect(Rect(minX: -14, minY: -9, maxX: 14, maxY: 9)))])
        case "bubbles", "气泡": return art("ring", colorHex: colorHex ?? "#CFE9FF")
        case "fireflies", "萤火": return art("dot", colorHex: colorHex ?? "#FFF3A8")
        case "leaves", "落叶", "叶子": return art("leaf", colorHex: colorHex ?? "#7CB342")
        case "petals", "花瓣", "樱花": return art("petal", colorHex: colorHex ?? "#FFB3C8")
        default: return art("dot", colorHex: colorHex ?? "#FFFFFF")
        }
    }

    /// Creates a prop / particle / text-free vector layer centred at `position`.
    public static func makeLayer(name: String, art: VectorArt, position: Vec2, size: Double, order: Int, tags: [String] = ["prop"]) -> Layer {
        let s = size / max(art.bounds.width, art.bounds.height, 1)
        let m = AffineTransform.translation(position) * AffineTransform.scale(s, s) * AffineTransform.translation(-art.bounds.center)
        var scaled = art.transformed(by: m)
        scaled.shapes = scaled.shapes.map { sh in var c = sh; c.strokeWidth *= s; return c }
        let bounds = VectorArt.computeBounds(scaled.shapes)
        return Layer(name: name, kind: .vector, order: order, art: scaled, pivot: bounds.center, bounds: bounds, bindingMode: .rigid, tags: tags)
    }
}
