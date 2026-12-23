import Foundation

/// Two artist-authored views -> an ordinary third RigSet branch. No playback
/// special cases, generated images, or new file format: the intermediate branch
/// is made of editable bones, Bézier keys, and (where needed) a Switch.
enum PerspectiveTurnError: LocalizedError {
    case selection, time, angle, occupied, budget, motionBudget, linked, names(String), geometry(String), unsupported(String)
    var errorDescription: String? {
        switch self {
        case .selection: return "请在同一角度组内选择两套不同的原始骨架，并为每套绑定矢量图。"
        case .time: return "请选择片长内相隔 2 到 240 帧的起止点。"
        case .angle: return "左右转角应为 5° 到 150°；前后遮挡交接点为时长的 5% 到 95%。"
        case .occupied: return "这段时间已有其他切换点。请移动切换点，或缩短转身区间。"
        case .budget: return "转身超出预算。每组最多 16 个角度；每段最多 128 对部件、100 万个节点坐标。"
        case .motionBudget: return "逐帧姿势采样超出预算。请缩短区间、减少嵌套分支，或改用起止姿势。"
        case .linked: return "请先解除来源工程的关联，再创建独立的转身分支。"
        case .names(let name): return "「\(name)」没有唯一的配对。请让两套骨架的对应矢量层同名、各不重复。"
        case .geometry(let name): return "「\(name)」两侧应有相同数量和次序的形状，且开闭路径相符。复杂复合轮廓请保留相同节点结构。"
        case .unsupported(let name): return "「\(name)」无法安全投影。请使用独立矢量层，先处理共享绑定、蒙版、液态合成、笔刷及交叉分组。"
        }
    }
}

private struct TurnSurface {
    let id: UUID
    var name: String
    var art: VectorArt
    var opacity: Double
    var slot: Int
    var sub: Int
    var stackName: String
    var externalBand: Int
    var plane: Double
    var effects: LayerEffects?
    var blend: BlendMode?
}

/// Keep the number of whole-document solves bounded, even for deeply
/// nested alternate rigs. Dormant branches are posed in isolated copies;
/// changing which eye is open never wakes its drivers in the live pose.
private final class TurnMotion {
    private let tree: RigPartition
    private var remaining = 2_000_000
    private let cost: Int

    init(_ project: Project) throws {
        tree = try RigPartition(project)
        cost = max(64, project.bones.count + project.layers.count)
    }

    func pose(_ p: Project, at time: Double) throws -> Pose {
        try Task.checkCancellation()
        remaining -= cost
        guard remaining >= 0 else { throw PerspectiveTurnError.motionBudget }
        return Pose(project: p, time: time)
    }

    func dormant(_ project: Project, in root: UUID, drivers: Set<UUID>,
                 layer: Layer, at time: Double) throws -> Pose {
        var requested = [UUID: UUID]()
        for driver in drivers where tree.contains(driver, under: root) {
            var cursor = tree.nearestRoot[driver]
            while let current = cursor, current != root {
                guard let group = tree.groupForRoot[current],
                      requested[group] == nil || requested[group] == current else {
                    throw PerspectiveTurnError.unsupported(layer.name)
                }
                requested[group] = current
                cursor = tree.enclosingRoot[current]
            }
        }
        guard !requested.isEmpty else { throw PerspectiveTurnError.unsupported(layer.name) }
        var copy = project
        for (group, member) in requested { try copy.switchRig(id: group, rootID: member, at: time) }
        let alternate = try pose(copy, at: time)
        guard !alternate.inactiveRigLayers.contains(layer.id) else { throw PerspectiveTurnError.unsupported(layer.name) }
        return alternate
    }
}

private struct TurnView {
    let root: Bone
    let axis: Vec2
    let parts: [TurnSurface]
    let extent: Double

    init(_ project: Project, group: RigSet, id: UUID, time: Double, ordered: [Layer],
         planes: [UUID: Double], branches: [UUID: UUID], motion: TurnMotion?) throws {
        guard let bone = project.bone(id), !bone.tags.contains("turn:bridge") else {
            throw PerspectiveTurnError.selection
        }
        var sample = project
        // Do NOT bake camera motion, depth plane projection or stereo into the
        // artwork: these are still applied live on the resulting branch.
        sample.camera.multiplane = nil
        sample.camera.subjectCues = nil
        // Switch keys sit on whole frames. A sample taken between frames,
        // ahead of the entrance key, must still see the root it asked for.
        let frames = time * sample.frameRate
        let key = frames.rounded() > frames + 1e-9 ? max(0, time - 1 / sample.frameRate) : time
        try sample.switchRig(id: group.id, rootID: id, at: key)
        let pose = try motion?.pose(sample, at: time) ?? Pose(project: sample, time: time)
        guard pose.boneWorld[id] != nil else { throw RigDirectionError.gated }
        let masks = Set(project.layers.flatMap { $0.maskStencils.map(\.source) })
        var items: [TurnSurface] = []
        var bounds: Rect?
        let prefixes = group.rootIDs.compactMap { project.bone($0)?.name }.map { $0 + " · " }
            .sorted { $0.count > $1.count }
        var work = 0, externalBand = 0
        for layer in ordered {
            var owners = Set<UUID>()
            var drivers = Set<UUID>()
            var seen = Set<UUID>()
            var cursor: Layer? = layer
            var hasStack = false
            while let node = cursor {
                guard seen.insert(node.id).inserted else { throw PerspectiveTurnError.unsupported(layer.name) }
                if node.tags.contains(LinkedScene.stackTag) { hasStack = true }
                for driver in node.rigDriverIDs {
                    if let owner = branches[driver] { owners.insert(owner) }
                    if motion != nil { drivers.insert(driver) }
                }
                cursor = node.parentID.flatMap { pose.layerAt($0) }
            }
            if owners.isEmpty { externalBand += 1 }
            guard owners.contains(id) else { continue }
            // A selected pose includes just one live variant of each nested
            // set. Dormant head/hand alternates are not missing mates.
            let dormant = pose.inactiveRigLayers.contains(layer.id)
            if owners.count == 1 && dormant && motion == nil { continue }
            guard owners.count == 1, !hasStack, layer.kind == .vector, layer.maskLayerID == nil,
                  !masks.contains(layer.id), let art = layer.art, !art.isEmpty,
                  !art.hasInk, !art.hasLiquidShapes else { throw PerspectiveTurnError.unsupported(layer.name) }
            let count = PointEditing.points(in: art).count
            work += count
            guard count > 0, count <= 4096, work <= 100_000, items.count < 128 else {
                throw PerspectiveTurnError.budget
            }
            let drawingPose: Pose
            if dormant, let motion {
                drawingPose = try motion.dormant(sample, in: id, drivers: drivers, layer: layer, at: time)
            } else { drawingPose = pose }
            guard let evaluated = VectorPointPose(layer: layer, pose: drawingPose) else {
                throw PerspectiveTurnError.unsupported(layer.name)
            }
            var drawn = evaluated.canvas
            // Canvas positions already include every point binding. A copied
            // palette index would address a different bone on the new branch.
            // Paint keys, in contrast, still run in the original project clock.
            for i in drawn.shapes.indices {
                drawn.shapes[i].pointRig = nil
                // A generated view can gain or reverse commands. Its source
                // editor-only labels must not accidentally target new slots.
                drawn.shapes[i].pointJunctions = nil
                drawn.shapes[i].hiddenAnchors = nil
                if let style = drawn.shapes[i].paintStyle { drawn.shapes[i].gradient = style.base }
            }
            // Stroke is measured in layer coordinates at render time. Convert
            // uniform scale to the flattened canvas; nonuniform scales cannot
            // be represented by a single flattened stroke width.
            let m = evaluated.world
            let sx = hypot(m.a, m.b), sy = hypot(m.c, m.d)
            if drawn.shapes.contains(where: { $0.strokeHex != nil && $0.strokeWidth > 0 }) {
                guard abs(sx - sy) < 1e-6, abs(m.a * m.c + m.b * m.d) < 1e-6 else {
                    throw PerspectiveTurnError.unsupported(layer.name)
                }
                for i in drawn.shapes.indices { drawn.shapes[i].strokeWidth *= sx }
                drawn = VectorArt(shapes: drawn.shapes)
            }
            let opacity = pose.effectiveOpacity(layer)
            guard opacity.isFinite, PointEditing.points(in: drawn).allSatisfy({ VectorPointAnimation.valid($0.position) }) else {
                throw PerspectiveTurnError.geometry(layer.name)
            }
            let parent = layer.parentID.flatMap { pose.layerAt($0) }
            // Repeated "duplicate angle" commands can leave several prefixes.
            // Strip only names that actually belong to this set.
            var part = layer.name
            for _ in prefixes.indices {
                guard let prefix = prefixes.first(where: { part.hasPrefix($0) }) else { break }
                part = String(part.dropFirst(prefix.count))
            }
            let name = part.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(TurnSurface(id: layer.id, name: name, art: drawn, opacity: min(1, max(0, opacity)),
                                     slot: parent?.order ?? layer.order, sub: parent == nil ? 0 : layer.order,
                                     stackName: layer.name, externalBand: externalBand,
                                     plane: planes[layer.id] ?? MultiplaneCamera.reference,
                                     effects: layer.effects, blend: layer.blendMode))
            bounds = bounds?.union(drawn.bounds) ?? drawn.bounds
        }
        guard let box = bounds, motion != nil || items.contains(where: { $0.opacity > 0.001 }) else {
            throw PerspectiveTurnError.selection
        }
        root = bone
        let pivot = pose.boneHead(bone)
        // Default bones sometimes sit at canvas (0,0), far from their drawing.
        // In that case rotate around the subject, not the corner of the stage.
        let margin = max(1, max(box.width, box.height) * 0.3)
        axis = box.insetBy(-margin, -margin).contains(pivot) ? pivot : box.center
        extent = max(1, max(axis.x - box.minX, box.maxX - axis.x))
        parts = items
    }
}

/// All dimensions in the yaw solve are normalized by focal distance F.
/// Given screen correspondences a = X/(1-Z), b = (X cos θ + Z sin θ) /
/// (1-Z cos θ + X sin θ), solve X,Z rather than linearly moving an image.
/// Local contours are bent between the two authored projections in the
/// inverse-projected plane of each shape. Its width does not explode at 45°.
private struct TurnProjection {
    let source: Vec2
    let target: Vec2
    let focal: Double
    let tick: Double
    let sinEnd: Double
    let cosEnd: Double
    let sine: Double
    let cosine: Double
    let preserveContacts: Bool

    init(_ a: TurnView, _ b: TurnView, angle: Double, u: Double, preserveContacts: Bool) {
        self.preserveContacts = preserveContacts
        source = a.axis; target = b.axis
        tick = u
        sinEnd = sin(angle); cosEnd = cos(angle)
        sine = sin(angle * u); cosine = cos(angle * u)
        // Bound both rays away from the vanishing plane, including shallow
        // angles and very wide art. This is a two-view estimate, not a depth map.
        focal = 10 * max(a.extent, b.extent) / abs(sinEnd)
    }

    func frame(_ a: Vec2, _ b: Vec2) -> (center: Vec2, left: Double, right: Double) {
        if tick == 0 { return (a, 1, 0) }
        if tick == 1 { return (b, 0, 1) }
        // A planted sole or shared shoulder already has the same world mark
        // in both poses. Projecting it again would introduce an artificial arc.
        if preserveContacts && (a.distance(to: b) < 1e-7 || (a-source).distance(to: b-target) < 1e-7) {
            return (a.lerp(b, tick), 1 - tick, tick)
        }
        let p = (a - source) / focal, q = (b - target) / focal
        let z = (q.x * (1 + p.x * sinEnd) - p.x * cosEnd)
            / (q.x * (cosEnd + p.x * sinEnd) + sinEnd - p.x * cosEnd)
        let x = p.x * (1 - z)
        let depth = 1 - z * cosine + x * sine
        let left = (1 - z) * (1 - tick) / depth
        let right = (1 - z * cosEnd + x * sinEnd) * tick / depth
        let horizontal = (x * cosine + z * sine) / depth
        let vertical = p.y * left + q.y * right
        return (source.lerp(target, tick) + Vec2(horizontal, vertical) * focal, left, right)
    }
}

private struct TurnContour {
    let a: Vec2
    let b: Vec2
    let left: [Vec2]
    let right: [Vec2]

    init(_ source: VectorShape, _ target: VectorShape) {
        let x = VectorArt(shapes: [source]), y = VectorArt(shapes: [target])
        a = x.bounds.center; b = y.bounds.center
        left = PointEditing.points(in: x).map(\.position)
        right = PointEditing.points(in: y).map(\.position)
    }

    func append(to positions: inout [Vec2], projection: TurnProjection, offset: Vec2) {
        let f = projection.frame(a, b)
        let center = f.center - offset
        for i in left.indices {
            let u = (left[i] - a) * f.left
            let v = (right[i] - b) * f.right
            positions.append(center + u + v)
        }
    }
}

/// Mismatched single contours are elevated to cubic Béziers. Splitting the
/// longer segments with de Casteljau preserves both endpoint silhouettes,
/// unlike vertex padding or flattening an artist's curves into a polygon.
private struct TurnCubic {
    var a: Vec2, c: Vec2, d: Vec2, b: Vec2
    var length: Double { a.distance(to: c) + c.distance(to: d) + d.distance(to: b) }
    var reversed: Self { Self(a: b, c: d, d: c, b: a) }

    static func path(_ commands: [PathCommand], name: String) throws -> ([Self], Bool) {
        guard case .move(let start) = commands.first else { throw PerspectiveTurnError.geometry(name) }
        var lines: [Self] = [], p = start, closed = false
        func line(_ end: Vec2) -> Self {
            Self(a: p, c: p.lerp(end, 1.0/3), d: p.lerp(end, 2.0/3), b: end)
        }
        for cmd in commands.dropFirst() {
            guard !closed else { throw PerspectiveTurnError.geometry(name) }
            switch cmd {
            case .move: throw PerspectiveTurnError.geometry(name)
            case .line(let end): lines.append(line(end)); p = end
            case .quad(let ctl, let end):
                lines.append(Self(a: p, c: p.lerp(ctl, 2.0/3), d: end.lerp(ctl, 2.0/3), b: end))
                p = end
            case .cubic(let c, let d, let end): lines.append(Self(a: p, c: c, d: d, b: end)); p = end
            case .close:
                if p != start { lines.append(line(start)) }
                closed = true
            }
        }
        guard !lines.isEmpty, lines.count <= 256 else { throw PerspectiveTurnError.geometry(name) }
        return (lines, closed)
    }

    /// A closed path can have the same number of commands but a reversed
    /// winding or a start vertex on the opposite edge. Naïve matching would
    /// cause it to collapse through zero area halfway through the turn.
    static func needsAlignment(_ a: VectorShape, _ b: VectorShape, topology: String) -> Bool {
        guard topology.last == "Z", topology.count <= 257, !topology.dropFirst().contains("M") else {
            return false
        }
        func descriptor(_ s: VectorShape) -> (Double, Vec2)? {
            let points = s.commands.compactMap(\.endPoint)
            guard points.count > 2, let first = points.first, var prev = points.last else { return nil }
            let box = Rect.bounding(points: points)
            var area = 0.0
            for p in points { area += prev.x * p.y - prev.y * p.x; prev = p }
            return (area, Vec2((first.x - box.center.x) / max(1, box.width),
                               (first.y - box.center.y) / max(1, box.height)))
        }
        guard let p = descriptor(a), let q = descriptor(b) else { return false }
        return p.0 * q.0 < 0 || p.1.distance(to: q.1) > 0.8
    }

    /// Cache the split tree, winding and seam once per pair. Re-matching at
    /// each instant makes a symmetric pupil, cuff or rotating wheel change
    /// point identity when a different vertex becomes marginally closer.
    struct Alignment {
        var leftSplits: [Int] = []
        var rightSplits: [Int] = []
        var reversed = false
        var seam = 0
    }

    static func match(_ left: inout VectorShape, _ right: inout VectorShape, name: String,
                      reusing previous: Alignment?) throws -> Alignment {
        let (one, closed) = try path(left.commands, name: name)
        let (two, closedB) = try path(right.commands, name: name)
        guard closed == closedB else { throw PerspectiveTurnError.geometry(name) }
        let count = max(one.count, two.count)
        var plan = previous ?? Alignment()
        func expand(_ path: [Self], splits: inout [Int]) throws -> [Self] {
            var out = path
            if previous != nil && path.count + splits.count != count { throw PerspectiveTurnError.geometry(name) }
            while out.count < count {
                let i: Int
                if previous != nil {
                    i = splits[out.count - path.count]
                    guard out.indices.contains(i) else { throw PerspectiveTurnError.geometry(name) }
                } else {
                    guard let candidate = out.indices.max(by: { out[$0].length < out[$1].length }) else {
                        throw PerspectiveTurnError.geometry(name)
                    }
                    i = candidate
                    splits.append(i)
                }
                let s = out[i]
                let e = (s.a + s.c) / 2, f = (s.c + s.d) / 2, g = (s.d + s.b) / 2
                let h = (e + f) / 2, j = (f + g) / 2, m = (h + j) / 2
                out.replaceSubrange(i...i, with: [Self(a: s.a, c: e, d: h, b: m), Self(a: m, c: j, d: g, b: s.b)])
            }
            return out
        }
        let a = try expand(one, splits: &plan.leftSplits)
        var b = try expand(two, splits: &plan.rightSplits)
        if closed && previous == nil {
            // Pick the closest normalized start vertex and direction so a
            // clockwise profile is not pulled through a counterclockwise face.
            func normalized(_ path: [Self]) -> [Vec2] {
                let points = path.map(\.a)
                let bounds = Rect.bounding(points: points)
                return points.map { Vec2(($0.x - bounds.center.x) / max(1, bounds.width),
                                          ($0.y - bounds.center.y) / max(1, bounds.height)) }
            }
            let x = normalized(a)
            var lowest = Double.infinity
            for (direction, trial) in [b, b.reversed().map(\.reversed)].enumerated() {
                let y = normalized(trial)
                for k in 0..<count {
                    var score = 0.0
                    for i in x.indices {
                        let diff = x[i] - y[(i + k) % count]
                        score += diff.dot(diff)
                    }
                    if score < lowest {
                        lowest = score
                        plan.seam = k
                        plan.reversed = direction == 1
                    }
                }
            }
        }
        guard b.indices.contains(plan.seam) else { throw PerspectiveTurnError.geometry(name) }
        if plan.reversed { b = b.reversed().map(\.reversed) }
        if plan.seam > 0 { b = Array(b[plan.seam...]) + Array(b[..<plan.seam]) }
        func commands(_ path: [Self]) -> [PathCommand] {
            var output: [PathCommand] = [.move(path[0].a)]
            for seg in path { output.append(.cubic(c1: seg.c, c2: seg.d, to: seg.b)) }
            if closed { output.append(.close) }
            return output
        }
        left.commands = commands(a); right.commands = commands(b)
        return plan
    }
}

private struct TurnPair {
    let a: TurnSurface
    let b: TurnSurface
    let contours: [TurnContour]
    let count: Int
    let split: Bool
    let alignment: [TurnCubic.Alignment?]

    init(_ source: TurnSurface, _ target: TurnSurface, rankChanged: Bool, following initial: TurnPair? = nil) throws {
        guard source.art.shapes.count == target.art.shapes.count,
              initial == nil || initial?.alignment.count == source.art.shapes.count else {
            throw PerspectiveTurnError.geometry(source.name)
        }
        var lhs = source, rhs = target
        var shapes: [TurnContour] = []
        var plans = [TurnCubic.Alignment?]()
        let from = source.art.pointTopology, to = target.art.pointTopology
        var changes = rankChanged || source.slot != target.slot || source.sub != target.sub
            || source.externalBand != target.externalBand
            || source.plane != target.plane || source.effects != target.effects || source.blend != target.blend
            || (source.opacity == 0) != (target.opacity == 0)
        for i in from.indices {
            var x = source.art.shapes[i], y = target.art.shapes[i]
            let previous = initial?.alignment[i]
            if previous != nil || (initial == nil && (from[i] != to[i] || TurnCubic.needsAlignment(x, y, topology: from[i]))) {
                plans.append(try TurnCubic.match(&x, &y, name: source.name, reusing: previous))
                lhs.art.shapes[i] = x; rhs.art.shapes[i] = y
            } else { plans.append(nil) }
            let contour = TurnContour(x, y)
            guard contour.left.count == contour.right.count, !contour.left.isEmpty else {
                throw PerspectiveTurnError.geometry(source.name)
            }
            shapes.append(contour)
            if let initial {
                // A changing layer scale cannot be represented by the one
                // flattened stroke of a contour whose shape is also changing.
                guard abs(x.strokeWidth - initial.a.art.shapes[i].strokeWidth) < 1e-6,
                      abs(y.strokeWidth - initial.b.art.shapes[i].strokeWidth) < 1e-6,
                      contour.left.count == initial.contours[i].left.count else {
                    throw PerspectiveTurnError.unsupported(source.name)
                }
            }
            x.commands = []; y.commands = []
            if x != y { changes = true }
        }
        lhs.art = VectorArt(shapes: lhs.art.shapes)
        rhs.art = VectorArt(shapes: rhs.art.shapes)
        a = lhs; b = rhs
        contours = shapes
        alignment = plans
        count = shapes.reduce(0) { $0 + $1.left.count }
        split = changes
    }
}

private struct TurnRow {
    var time: Double
    var translation: Vec2
    var positions: [Vec2]
    var opacityA: Double
    var opacityB: Double
}

/// Stream two evaluated views into final editable coordinates. Do not hold
/// every solved Pose or all the sampled path commands for the whole take.
private struct TurnTrack {
    let initial: TurnPair
    var split: Bool
    var rows = [TurnRow]()

    init(_ pair: TurnPair) {
        initial = pair
        split = pair.split
    }

    mutating func append(_ pair: TurnPair, at time: Double, projection: TurnProjection,
                         rootOffset: Vec2) throws {
        let a = pair.a, b = pair.b
        let center = projection.frame(a.art.bounds.center, b.art.bounds.center).center
        let offset = center - initial.a.art.bounds.center
        let local = offset - rootOffset
        guard pair.count == initial.count, VectorPointAnimation.valid(local) else {
            throw PerspectiveTurnError.geometry(a.name)
        }
        var positions = [Vec2]()
        positions.reserveCapacity(initial.count)
        for contour in pair.contours { contour.append(to: &positions, projection: projection, offset: offset) }
        split = split || pair.split
        // Visibility switches and nested alternate keys are held, never
        // blended. Continuous opacity changes still share the turn phase.
        let both = a.opacity > 0 && b.opacity > 0
        let alpha = a.opacity + (b.opacity - a.opacity) * projection.tick
        rows.append(TurnRow(time: time, translation: local, positions: positions,
                            opacityA: both ? alpha : a.opacity, opacityB: both ? alpha : b.opacity))
    }
}

private struct TurnStage {
    var layers: [Layer] = []
    var bones: [Bone] = []
    private var slots: [UUID: [Int: Int]] = [:]
    private let common: Int
    private let first: Int
    private let second: Int

    init(title: String, root: Bone, crossing: Double, split: Bool) {
        common = 0; first = 2; second = 3
        let folder = Layer(name: title, kind: .group, boundBoneIDs: [root.id], tags: ["turn:stage"])
        layers = [folder]
        bones = [root]
        if split {
            var selector = Layer(name: "转身 · 遮挡交接", kind: .switchLayer, parentID: folder.id,
                                 tags: ["turn:occlusion"])
            let a = Layer(name: "转身 · 交接前", kind: .group, parentID: selector.id)
            let b = Layer(name: "转身 · 交接后", kind: .group, parentID: selector.id)
            selector.childIDs = [a.id, b.id]
            selector.anim.switchIndex.keys = [
                Keyframe(time: 0, value: 0, easing: .linear),
                // n/fps and n*(1/fps) can differ by one ULP on export.
                Keyframe(time: crossing.nextDown, value: 1, easing: .linear)
            ]
            layers[0].childIDs.append(selector.id)
            layers.append(contentsOf: [selector, a, b])
        }
    }

    /// Keep the same numeric draw slot and depth plane as the corresponding
    /// original, even when foreground props sit between parts of the rig.
    private mutating func folder(_ index: Int, slot: Int) -> Int {
        let parent = layers[index].id
        if let found = slots[parent]?[slot] { return found }
        let value = layers.count
        let group = Layer(name: "转身 · 层位 \(slot)", kind: .group, parentID: parent, order: slot)
        slots[parent, default: [:]][slot] = value
        layers[index].childIDs.append(group.id)
        layers.append(group)
        return value
    }

    mutating func add(_ take: TurnTrack) throws {
        let a = take.initial.a, b = take.initial.b
        let origin = a.art.bounds.center
        var bone = Bone(name: bones[0].name + " · " + a.name, parentID: bones[0].id,
                        head: origin - bones[0].head, length: max(5, min(40, a.art.bounds.height * 0.24)),
                        colorHex: "#9C86FD", tags: ["turn:part"])
        for row in take.rows {
            // Append instead of Track.setKey: closely spaced keys at >60 fps
            // are intentional and must not be coalesced as touch gestures.
            bone.anim.x.keys.append(Keyframe(time: row.time, value: row.translation.x, easing: .linear))
            bone.anim.y.keys.append(Keyframe(time: row.time, value: row.translation.y, easing: .linear))
        }
        bones.append(bone)
        let copies: [(TurnSurface, Int)] = take.split ? [(a, first), (b, second)] : [(a, common)]
        for (view, index) in copies {
            let group = folder(index, slot: view.slot)
            let side = index == common ? "" : index == first ? " · 前" : " · 后"
            // Name is the final draw-order tiebreaker in Project.sortedLayers.
            // Prefixing numbers would push a rig *behind* a same-order backdrop.
            let title = view.stackName + " · " + bones[0].name + side
            guard let base = view.art.replacingPositions(take.rows[0].positions) else { throw PerspectiveTurnError.geometry(a.name) }
            var layer = Layer(name: title, kind: .vector, parentID: layers[group].id, order: view.sub,
                              art: base, pivot: origin, bounds: base.bounds, boundBoneIDs: [bone.id],
                              bindingMode: .rigid, tags: ["turn:surface"], effects: view.effects)
            layer.planeDistance = view.plane
            layer.blendMode = view.blend
            var track = VectorPointAnimation(art: base)
            let alpha = take.rows.map { index == second ? $0.opacityB : $0.opacityA }
            let varying = alpha.contains { $0 != alpha[0] }
            let held = varying && alpha.contains(0)
            layer.anim.opacity.isDiscrete = held
            for (i, row) in take.rows.enumerated() {
                track.keys.append(VectorPointKey(time: row.time, positions: row.positions, easing: .linear))
                if varying || (alpha[i] < 1 && i == 0) {
                    if held && i > 0 && alpha[i] == alpha[i-1] { continue }
                    let t = held && row.time > 0 ? row.time.nextDown : row.time
                    layer.anim.opacity.keys.append(Keyframe(time: t, value: alpha[i], easing: .linear))
                }
            }
            try track.validate(for: base)
            layer.pointAnimation = track
            layers[group].childIDs.append(layer.id)
            layers.append(layer)
        }
    }
}

extension Project {
    /// Bake the selected span only. Both endpoint rigs stay independent.
    /// The end key resumes live evaluation of the target rig. Nothing is
    /// committed until the entire new branch and its keys validate.
    @discardableResult
    mutating func bakePerspectiveTurn(fromRoot: UUID, toRoot: UUID, start: Double, end: Double,
                                      degrees: Double = 90, crossing: Double = 0.5,
                                      allowOcclusion: Bool = false, followMotion: Bool = false,
                                      motionTimes: [Double]? = nil) throws -> UUID {
        try Task.checkCancellation()
        try ProjectFile.validate(self)
        guard fromRoot != toRoot, let group = rigSetList.first(where: {
            $0.rootIDs.contains(fromRoot) && $0.rootIDs.contains(toRoot)
        }) else { throw PerspectiveTurnError.selection }
        guard group.rootIDs.count < 16, layers.count <= 16_384, bones.count <= 8_192 else {
            throw PerspectiveTurnError.budget
        }
        guard (5...150).contains(abs(degrees)), (0.05...0.95).contains(crossing) else {
            throw PerspectiveTurnError.angle
        }
        guard fps <= 240, start.isFinite, end.isFinite, start >= 0, end <= duration, end < 1_000_000,
              end > start else { throw PerspectiveTurnError.time }
        let rate = frameRate
        let first = (start * rate).rounded(), last = (end * rate).rounded()
        let lo = frameClock.seconds(Int(first)), hi = frameClock.seconds(Int(last))
        guard (2...240).contains(last - first), hi <= duration, hi < 1_000_000 else {
            throw PerspectiveTurnError.time
        }
        let frames = Int(last - first)
        let frameTimes = (Int(first)...Int(last)).map(frameClock.seconds)
        let samples = motionTimes ?? frameTimes
        if motionTimes != nil {
            // A frame-held entrance can already expose its bridge on a ray
            // slightly before the first picture. Before the cut use the
            // animated source pose with zero turn progress.
            guard followMotion,samples.count <= 1600,let firstSample = samples.first,
                  firstSample >= max(0,lo-0.5/rate),firstSample <= lo,samples.last == hi,
                  zip(samples,samples.dropFirst()).allSatisfy({ $0.1-$0.0 > 1e-7 }),
                  Set(samples).isSuperset(of:frameTimes) else { throw PerspectiveTurnError.time }
        }
        let firstSample = samples[0]
        for cut in group.switches where cut.time >= firstSample - 1e-8 && cut.time <= hi + 1e-8 {
            guard (abs(cut.time - lo) < 1e-8 || abs(cut.time - hi) < 1e-8)
                    && (cut.rootID == fromRoot || cut.rootID == toRoot)
            else { throw PerspectiveTurnError.occupied }
        }
        var branches: [UUID: UUID] = [:]
        let members = Set(group.rootIDs)
        for b in orderedBones {
            if members.contains(b.id) { branches[b.id] = b.id }
            else if let parent = b.parentID, let owner = branches[parent] { branches[b.id] = owner }
        }
        guard !linkedSceneList.contains(where: { link in
            link.rigs.values.contains(group.id) || link.bones.values.contains(where: { branches[$0] != nil })
        }) else { throw PerspectiveTurnError.linked }
        let ordered = sortedLayers.filter { $0.isRenderable }, planes = planeDistances()
        let motion = followMotion ? try TurnMotion(self) : nil
        func view(_ id: UUID, _ time: Double) throws -> TurnView {
            try TurnView(self, group: group, id: id, time: time, ordered: ordered,
                         planes: planes, branches: branches, motion: motion)
        }
        let a = try view(fromRoot, firstSample)
        let b = try view(toRoot, followMotion ? firstSample : hi)
        var tracks: [TurnTrack] = []
        var spent = 0
        let containers = try rigContainers(of: group.id)
        for id in containers {
            guard let outer = rigSetList.first(where: { $0.rootIDs.contains(id) }),
                  outer.activeRoot(at: firstSample) == id, outer.activeRoot(at: hi) == id,
                  !outer.switches.contains(where: { $0.time > firstSample && $0.time < hi && $0.rootID != id })
            else { throw RigDirectionError.gated }
        }
        func append(_ source: TurnSurface, _ target: TurnSurface, _ changed: Bool) throws {
            let pair = try TurnPair(source, target, rankChanged: changed)
            spent += pair.count * samples.count * (pair.split ? 2 : 1)
            guard pair.count <= 4096, spent <= 1_000_000, tracks.count < 128 else { throw PerspectiveTurnError.budget }
            tracks.append(TurnTrack(pair))
        }
        // A named accessory present only on one side may pass behind the
        // silhouette. Move its ghost endpoint with the pivot, never fabricate
        // unseen art. Even with explicit opt-in at least one match is required.
        func ghost(_ surface: TurnSurface, shift: Vec2) throws -> TurnSurface {
            var hidden = surface
            let points = PointEditing.points(in: surface.art).map { $0.position + shift }
            guard let projected = surface.art.replacingPositions(points) else {
                throw PerspectiveTurnError.geometry(surface.name)
            }
            hidden.art = projected
            hidden.opacity = 0
            return hidden
        }
        let single = a.parts.count == 1 && b.parts.count == 1
        var names = Set<String>(), targets = Set<String>()
        for part in b.parts where !single {
            guard !part.name.isEmpty, targets.insert(part.name).inserted else { throw PerspectiveTurnError.names(part.name) }
        }
        var aligned = 0
        for (i, part) in a.parts.enumerated() {
            guard names.insert(part.name).inserted, single || !part.name.isEmpty else {
                throw PerspectiveTurnError.names(part.name)
            }
            if let j = b.parts.firstIndex(where: { single || $0.name == part.name }) {
                try append(part, b.parts[j], i != j)
                aligned += 1
            } else if allowOcclusion {
                try append(part, ghost(part, shift: b.axis - a.axis), true)
            } else { throw PerspectiveTurnError.names(part.name) }
        }
        guard aligned > 0 else { throw PerspectiveTurnError.names(a.root.name) }
        if !single {
            for part in b.parts where !names.contains(part.name) {
                guard allowOcclusion else { throw PerspectiveTurnError.names(part.name) }
                try append(ghost(part, shift: a.axis - b.axis), part, true)
            }
        }
        let title = (followMotion ? "随动转身" : "转身") + " · \(a.root.name) → \(b.root.name) · \(Int(first))"
        var root = Bone(name: title, head: a.axis, length: max(10, min(60, a.root.length)),
                        colorHex: "#42C6BA", tags: ["turn:bridge"])
        if followMotion { root.tags.append("turn:motion") }
        var seenSource = false, seenTarget = false
        for (i,t) in samples.enumerated() {
            try Task.checkCancellation()
            let resample = followMotion && i > 0
            let source = resample ? try view(fromRoot, t) : a
            let target = resample ? try view(toRoot, t) : b
            seenSource = seenSource || source.parts.contains(where: { $0.opacity > 0.001 })
            seenTarget = seenTarget || target.parts.contains(where: { $0.opacity > 0.001 })
            let u = motionTimes == nil ? Double(i) / Double(frames) : max(0,(t-lo)/(hi-lo))
            let smooth = u * u * (3 - 2 * u)
            let projection = TurnProjection(source, target, angle: degrees * Angle.deg2rad,
                                            u: smooth, preserveContacts: followMotion)
            let move = source.axis.lerp(target.axis, smooth) - a.axis
            guard VectorPointAnimation.valid(move) else { throw PerspectiveTurnError.geometry(title) }
            root.anim.x.keys.append(Keyframe(time: t, value: move.x, easing: .linear))
            root.anim.y.keys.append(Keyframe(time: t, value: move.y, easing: .linear))
            let left = resample ? Dictionary(uniqueKeysWithValues: source.parts.map { ($0.id, $0) }) : [:]
            let right = resample ? Dictionary(uniqueKeysWithValues: target.parts.map { ($0.id, $0) }) : [:]
            for j in tracks.indices {
                let pair = tracks[j].initial
                var current = pair
                if resample {
                    var x = left[pair.a.id], y = right[pair.b.id]
                    if pair.a.id == pair.b.id {
                        // A one-sided accessory keeps moving even after the
                        // crossover. Its missing side remains an invisible proxy.
                        if let item = x { y = try ghost(item, shift: target.axis - source.axis) }
                        else if let item = y { x = try ghost(item, shift: source.axis - target.axis) }
                    }
                    guard let x, let y else { throw PerspectiveTurnError.names(pair.a.name) }
                    current = try TurnPair(x, y, rankChanged: false, following: pair)
                    if current.split && !tracks[j].split {
                        spent += pair.count * samples.count
                        guard spent <= 1_000_000 else { throw PerspectiveTurnError.budget }
                    }
                }
                try tracks[j].append(current, at: t, projection: projection, rootOffset: move)
            }
        }
        guard seenSource, seenTarget else { throw PerspectiveTurnError.selection }
        let cut = max(1, min(frames - 1, Int((crossing * Double(frames)).rounded())))
        var stage = TurnStage(title: title, root: root, crossing: frameClock.seconds(Int(first) + cut),
                              split: tracks.contains(where: { $0.split }))
        for track in tracks { try stage.add(track) }
        if let container = containers.last {
            // The baked artwork is in world coordinates. Retain the enclosing
            // selector in the rest tree for visibility, but use a stable world
            // basis while playing so the already sampled parent isn't applied
            // a second time. Local bind matrices stay identical.
            let pose = Pose(project: self, time: lo)
            guard let parent = pose.boneRest[container], BoneParentCut.stable(parent) else {
                throw PerspectiveTurnError.geometry(title)
            }
            stage.bones[0].parentID = container
            stage.bones[0].head = parent.inverted.apply(a.axis)
            stage.bones[0].restAngle = -parent.rotation * Angle.rad2deg
            stage.bones[0].parentCuts = [BoneParentCut(time: 0, parentID: nil, offset: parent, worldBasis: parent)]
        }
        guard bones.count + stage.bones.count <= 8192, layers.count + stage.layers.count <= 16_384 else {
            throw PerspectiveTurnError.budget
        }
        var draft = self
        draft.bones += stage.bones
        draft.layers += stage.layers
        try draft.editRigSet(id: group.id, name: group.name, roots: group.rootIDs + [root.id],
                             initial: group.initialRootID)
        try draft.switchRig(id: group.id, rootID: root.id, at: lo)
        try draft.switchRig(id: group.id, rootID: toRoot, at: hi)
        try ProjectFile.validate(draft)
        try Task.checkCancellation()
        self = draft
        return root.id
    }
}
