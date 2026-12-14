import Foundation

/// Selection is ephemeral. Coordinates are in the unprojected 2D design
/// stage, not display pixels, camera pixels or a layer's local coordinates.
/// Keep the camera in the document; strip it only on the inspection copy.
enum LayerMarquee {
    enum Rule: String { case crossing, inside }
    enum Combine: String, CaseIterable { case replace, add, subtract, toggle }
    enum Tool: String, CaseIterable { case pick, primary, move, rotate, scale }
    enum Problem: LocalizedError {
        case complex, invalid, primary, stale, handle
        var errorDescription: String? {
            switch self {
            case .complex: return "选区轮廓过于复杂，或超过 64 层。请缩小选区或从列表选择。"
            case .invalid: return "无法计算图层形状、画布范围或帧位置，未更改工程。"
            case .primary: return "请在选中的图层中指定主选。"
            case .stale: return "工程或播放头已改变。请关闭后重新框选。"
            case .handle: return "请离主选支点稍远一些再拖动。"
            }
        }
    }

    static func flat(_ project: Project) -> Project {
        var stage = project
        stage.camera = CameraAnimation()
        return stage
    }

    static func frame(_ time: Double, in p: Project) throws -> Double {
        guard time.isFinite, time >= 0, time <= p.duration, p.duration.isFinite,
              p.duration > 0, p.duration < 86_400, (1...240).contains(p.fps),
              p.frameRate.isFinite, p.frameRate > 0,
              (1...1_000_000).contains(p.canvasWidth), (1...1_000_000).contains(p.canvasHeight),
              p.layers.count <= 16_384, Set(p.layers.map(\.id)).count == p.layers.count
        else { throw Problem.invalid }
        return min((time*p.frameRate).rounded(), (p.duration*p.frameRate+1e-9).rounded(.down)) / p.frameRate
    }

    /// Stable order and stable pivot are independent: adding foreground layers
    /// or refreshing draw order must never silently change the transform origin.
    struct Pick: Equatable {
        private(set) var ids: [UUID] = []
        private(set) var main: UUID?

        init(_ ids: [UUID] = [], main: UUID? = nil) throws {
            guard ids.count <= 64, Set(ids).count == ids.count else { throw Problem.complex }
            if let main, !ids.contains(main) { throw Problem.primary }
            self.ids = ids
            self.main = main ?? ids.first
        }

        mutating func choose(_ hits: [UUID], _ mode: Combine, primary: UUID? = nil) throws {
            guard Set(hits).count == hits.count else { throw Problem.invalid }
            let old = Set(ids), touched = Set(hits)
            var result: [UUID]
            switch mode {
            case .replace: result = hits
            case .add: result = ids + hits.filter { !old.contains($0) }
            case .subtract: result = ids.filter { !touched.contains($0) }
            case .toggle: result = ids.filter { !touched.contains($0) } + hits.filter { !old.contains($0) }
            }
            let keep = main.flatMap { result.contains($0) ? $0 : nil }
            self = try Self(result, main: primary ?? keep)
        }

        mutating func makePrimary(_ id: UUID) throws {
            guard ids.contains(id) else { throw Problem.primary }
            main = id
        }
    }

    /// One shape may include multiple contours of opposite winding. Do not
    /// test the contours separately or a hole becomes a filled marquee hit.
    private struct Contour {
        let chords: [BucketCurve.Chord]   // local coordinates
        let fill: Bool
        let radius: Double
        let matrix: AffineTransform
        let bounds: Rect

        init?(_ shape: VectorShape, _ m: AffineTransform, budget: inout Int) throws {
            let solid = VectorBucket.hasFill(shape)
            let stroke = VectorBucket.hasStroke(shape)
            guard solid || stroke else { return nil }
            let curves = try BucketCurve.read(shape, shape: 0, implicitClose: solid, hide: !solid)
            var segments = [BucketCurve.Chord]()
            let accuracy = 0.075 / max(1, m.scaleX + m.scaleY)
            for curve in curves {
                let flat = curve.chords(accuracy)
                budget -= flat.count
                guard budget >= 0 else { throw Problem.complex }
                segments += flat
            }
            guard !segments.isEmpty else { return nil }
            let r = stroke ? shape.strokeWidth / 2 : 0
            let extent = Rect.bounding(points: segments.flatMap { [m.apply($0.a), m.apply($0.b)] })
                .insetBy(-r * hypot(m.a, m.c), -r * hypot(m.b, m.d))
            guard [extent.minX,extent.maxX,extent.minY,extent.maxY].allSatisfy({ $0.isFinite && abs($0) <= 1e9 })
            else { throw Problem.invalid }
            bounds = extent; matrix = m; fill = solid; radius = r; chords = segments
        }

        /// Transform the four corners back into layer space. This also
        /// preserves the elliptical pen footprint under anisotropic scale.
        func overlaps(_ box: Rect) -> Bool {
            guard bounds.maxX >= box.minX, bounds.minX <= box.maxX,
                  bounds.maxY >= box.minY, bounds.minY <= box.maxY else { return false }
            let inv = matrix.inverted
            let q = [Vec2(box.minX,box.minY),Vec2(box.maxX,box.minY),
                     Vec2(box.maxX,box.maxY),Vec2(box.minX,box.maxY)].map(inv.apply)
            var winding = 0
            let probe = inv.apply(box.center)
            for s in chords {
                if box.contains(matrix.apply(s.a)) || box.contains(matrix.apply(s.b)) { return true }
                for i in 0..<4 {
                    let a = q[i], b = q[(i+1)%4]
                    if Self.meets(s.a,s.b,a,b) { return true }
                    if radius > 0 && (a.distanceToSegment(s.a,s.b) <= radius ||
                                      s.a.distanceToSegment(a,b) <= radius ||
                                      s.b.distanceToSegment(a,b) <= radius) { return true }
                }
                if fill { winding += BucketCurve.winding(probe,s.a,s.b) }
            }
            return winding != 0
        }

        static func meets(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2) -> Bool {
            func side(_ a: Vec2, _ b: Vec2, _ p: Vec2) -> Double { (b-a).perpendicular.dot(p-a) }
            guard max(a.x,b.x) >= min(c.x,d.x), min(a.x,b.x) <= max(c.x,d.x),
                  max(a.y,b.y) >= min(c.y,d.y), min(a.y,b.y) <= max(c.y,d.y) else { return false }
            return side(a,b,c) * side(a,b,d) <= 0 && side(c,d,a) * side(c,d,b) <= 0
        }
    }

    struct Stage {
        private struct Item {
            let id: UUID
            let contours: [Contour]
            let box: Rect
        }
        private var items: [Item] = []
        private(set) var bounds: [UUID:Rect] = [:]
        private(set) var transforms: [UUID:AffineTransform] = [:]
        let time: Double

        init(_ original: Project, time raw: Double) throws {
            time = try frame(raw, in: original)
            let project = flat(original), pose = Pose(project: project, time: time)
            transforms = pose.layerTransform
            var budget = 300_000
            for layer in project.renderOrder.reversed() where pose.isVisible(layer) && layer.kind != .particle {
                guard let m = transforms[layer.id], m.array.allSatisfy(\.isFinite) else { throw Problem.invalid }
                guard abs(m.a*m.d - m.b*m.c) > 1e-10 else { continue }
                let shapes: [VectorShape]
                if layer.kind == .vector {
                    guard layer.art?.isEmpty == false else { continue }
                    guard let sample = VectorPointPose(layer: layer,pose: pose) else { throw Problem.invalid }
                    shapes = try sample.renderedArt(layer:layer,pose:pose).shapes
                } else if layer.kind == .image || layer.kind == .text {
                    // Select registered planes by their footprint, not the
                    // bounding box of the rotated plane. No asset decoding.
                    let b = layer.posedDrawingBounds(pose)
                    guard !b.isEmpty else { continue }
                    shapes = [VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(b))]
                } else { continue }
                var outlines: [Contour] = []
                for shape in shapes {
                    // A fill implicitly closes an open contour; a stroke must not.
                    if VectorBucket.hasFill(shape) && VectorBucket.hasStroke(shape) {
                        var fill = shape, stroke = shape
                        fill.strokeHex = nil; fill.strokeWidth = 0
                        stroke.fillHex = "#00000000"; stroke.gradient = nil; stroke.paintStyle = nil
                        if let c = try Contour(fill,m,budget:&budget) { outlines.append(c) }
                        if let c = try Contour(stroke,m,budget:&budget) { outlines.append(c) }
                    } else if let c = try Contour(shape,m,budget:&budget) { outlines.append(c) }
                }
                guard let first = outlines.first else { continue }
                let box = outlines.dropFirst().reduce(first.bounds) { $0.union($1.bounds) }
                items.append(Item(id:layer.id,contours:outlines,box:box))
                bounds[layer.id] = box
                var parent = layer.parentID, seen = Set([layer.id])
                while let id = parent {
                    guard seen.insert(id).inserted, seen.count <= 256, let l = project.layer(id) else { throw Problem.invalid }
                    bounds[id] = bounds[id]?.union(box) ?? box
                    parent = l.parentID
                }
            }
        }

        /// Foremost first. A tap can pick one item without accidentally
        /// toggling layers behind it. Never truncate a rectangular selection.
        func hits(from a: Vec2, to b: Vec2, rule: Rule, firstOnly: Bool = false) throws -> [UUID] {
            guard VectorPointAnimation.valid(a), VectorPointAnimation.valid(b) else { throw Problem.invalid }
            let box = Rect.bounding(points:[a,b])
            guard firstOnly || !box.isEmpty else { throw Problem.invalid }
            var ids: [UUID] = []
            for item in items {
                let chosen = rule == .inside
                    ? box.contains(Vec2(item.box.minX,item.box.minY)) && box.contains(Vec2(item.box.maxX,item.box.maxY))
                    : item.contours.contains { $0.overlaps(box) }
                if chosen {
                    ids.append(item.id)
                    if firstOnly { break }
                }
            }
            return ids
        }
    }

    struct Adjustment {
        var delta = Vec2.zero
        var angle = 0.0
        var scale = 1.0
    }

    /// This live editor owns only staged copies. A fresh drag always starts
    /// from the preceding *finished* gesture, not its previous pointer sample.
    struct Session: Identifiable {
        let id = UUID()
        let original: Project
        let epoch: UUID
        let revision: Int
        let playhead: Double
        private(set) var project: Project
        private(set) var stage: Stage
        var pick: Pick

        init(project: Project, epoch: UUID, revision: Int, time: Double, pick: Pick) throws {
            guard pick.ids.allSatisfy({ project.layer($0) != nil }) else { throw Problem.invalid }
            original = project; self.project = project
            self.epoch = epoch; self.revision = revision; playhead = time
            stage = try Stage(project,time:time); self.pick = pick
        }

        func adjustment(_ tool: Tool, from a: Vec2, to b: Vec2, snap: CanvasSnap.Preset) throws -> Adjustment {
            guard let id = pick.main, let layer = project.layer(id), let m = stage.transforms[id] else { throw Problem.primary }
            guard VectorPointAnimation.valid(a), VectorPointAnimation.valid(b) else { throw Problem.invalid }
            let center = m.apply(layer.pivot)
            var change = Adjustment()
            switch tool {
            case .move: change.delta = snap.point(center + (b-a)) - center
            case .rotate, .scale:
                let u = a-center, v = b-center
                guard u.length > 0.01, v.length > 0.01 else { throw Problem.handle }
                if tool == .rotate {
                    let angle = m.rotation * Angle.rad2deg
                    change.angle = snap.angle(angle + Angle.difference(v.angle,u.angle) * Angle.rad2deg) - angle
                } else {
                    change.scale = v.length / u.length
                }
            default: throw Problem.handle
            }
            return change
        }

        func preview(_ change: Adjustment) throws -> Project {
            guard let primary = pick.main else { throw Problem.primary }
            var next = project
            try LayerBatch.apply(ids:pick.ids,primary:primary,delta:change.delta,rotation:change.angle,
                                 scale:change.scale,time:stage.time,in:&next,allowSingle:true)
            return next
        }

        mutating func finish(_ change: Adjustment) throws {
            let next = try preview(change)
            let newStage = try Stage(next,time:playhead)
            project = next; stage = newStage
        }

        mutating func reset() throws {
            let initial = try Stage(original,time:playhead)
            project = original; stage = initial
        }
    }
}
