import Foundation

enum CanvasSnap {
    enum Preset: String, CaseIterable, Identifiable {
        case off, grid8, grid16, grid32, angle15, angle45, grid16Angle45
        var id: String { rawValue }
        var title: String {
            switch self {
            case .off: return "关闭吸附"; case .grid8: return "网格 8 px"; case .grid16: return "网格 16 px"
            case .grid32: return "网格 32 px"; case .angle15: return "角度 15°"; case .angle45: return "角度 45°"
            case .grid16Angle45: return "网格 16 px / 角度 45°"
            }
        }
        var spacing: Double? {
            switch self {
            case .grid8: return 8; case .grid16, .grid16Angle45: return 16; case .grid32: return 32
            default: return nil
            }
        }
        var angleDegrees: Double? {
            switch self {
            case .angle15: return 15; case .angle45, .grid16Angle45: return 45
            default: return nil
            }
        }
        func point(_ p: Vec2) -> Vec2 {
            guard let spacing, VectorPointAnimation.valid(p) else { return p }
            return Vec2((p.x/spacing).rounded()*spacing, (p.y/spacing).rounded()*spacing)
        }
        func angle(_ degrees: Double) -> Double {
            guard let step = angleDegrees, degrees.isFinite else { return degrees }
            return (degrees / step).rounded() * step
        }
        /// Unlike a freehand stroke, a guided line quantizes endpoints only.
        /// At 15° there is no exact grid ray in most directions; angle wins.
        func endpoint(_ world: Vec2, from start: Vec2) -> Vec2 {
            guard let step = angleDegrees else { return point(world) }
            let d = world - start
            guard d.length.isFinite, d.length > 1e-7 else { return start }
            let a = angle(d.angle * Angle.rad2deg) * Angle.deg2rad
            let u = Vec2(cos(a), sin(a))
            if step == 45, let spacing {
                let v = Vec2(u.x.rounded(),u.y.rounded())
                return start + v * ((d.dot(v) / (v.dot(v) * spacing)).rounded() * spacing)
            }
            return start + u * d.dot(u)
        }
    }

    @discardableResult
    static func alignLayers(ids: [UUID], primary: UUID, preset: Preset, time: Double, in p: inout Project) throws -> Int {
        guard preset != .off, ids.contains(primary), let layer = p.layer(primary) else { throw LayerBatch.Problem.selection }
        guard time.isFinite, p.duration.isFinite, (0...p.duration).contains(time),
              p.duration > 0, p.duration < 86_400, (1...240).contains(p.fps) else { throw LayerBatch.Problem.time }
        var flat = p
        flat.camera = CameraAnimation()
        let fps = p.frameRate
        let t = min((time * fps).rounded(), (p.duration * fps + 1e-9).rounded(.down)) / fps
        guard let m = Pose(project:flat,time:t).layerTransform[primary],
              m.array.allSatisfy(\.isFinite), abs(m.a*m.d-m.b*m.c) > 1e-10 else { throw LayerBatch.Problem.numeric }
        let pivot = m.apply(layer.pivot)
        guard VectorPointAnimation.valid(pivot) else { throw LayerBatch.Problem.numeric }
        let angle = atan2(m.b,m.a) * Angle.rad2deg
        return try LayerBatch.apply(ids:ids,primary:primary,delta:preset.point(pivot)-pivot,
            rotation:preset.angle(angle)-angle,scale:1,time:t,in:&p,allowSingle:true)
    }
}

extension CanvasSnap {
    enum Axis: String, CaseIterable {
        case xy, x, y
        var title: String { self == .xy ? "双轴" : (self == .x ? "仅 X" : "仅 Y") }
    }
    enum PointProblem: LocalizedError {
        case source, hidden, guide, projection, changed, switchTween
        var errorDescription: String? {
            switch self {
            case .source: return "请选择可编辑的本机矢量层，不能重写工程引用、三维面片、关节补片或布面烘焙。"
            case .hidden: return "当前帧没有这个可见节点或笔柄。请检查显隐、骨架、切换层、近裁面和节点编号。"
            case .guide: return "角度吸附需要同一路径的前一锚点，或笔柄所属的可见锚点；单轴只适用于网格。"
            case .projection: return "无法稳定反算到节点，或重新投影不吻合。请检查机位、跟拍、变形与绑定。"
            case .changed: return "工程、选层或时间已变，请重新拖动节点。"
            case .switchTween: return "这是两份子画稿的补间预览。请移动到实际切换键，再编辑源画稿的节点。"
            }
        }
    }

    static func frame(_ time:Double, in p:Project) throws -> Double {
        let fps = p.frameRate
        guard time.isFinite, p.duration.isFinite, p.duration > 0, p.duration < 86_400,
              (0...p.duration).contains(time), (1...240).contains(p.fps), fps.isFinite, fps > 0
        else { throw LayerBatch.Problem.time }
        return min((time * fps).rounded(), (p.duration * fps + 1e-9).rounded(.down)) / fps
    }

    /// Editor world includes affine depth and (when active) pinhole projection.
    /// Flat shots retain the old document grid. A depth shot registers the
    /// lattice to film pixels, not view zoom/pan, device pixels or layer depth.
    static func gridToWorld(_ pose:Pose) -> AffineTransform {
        guard pose.depthPlanes != nil else { return .identity }
        let center = Vec2(pose.project.canvasWidth/2,pose.project.canvasHeight/2)
        let factor = 1 / max(0.01,pose.camera.zoom)
        return .translation(pose.camera.center) * .scale(factor,factor) * .translation(-center)
    }

    struct PointStage {
        let sample: VectorPointPose
        let points: [ArtPoint]
        let lens: PlaneHomography?
        let toWorld: AffineTransform

        init(_ layer: Layer, pose: Pose) throws {
            guard pose.switchDrawings[layer.id] == nil else { throw PointProblem.switchTween }
            let p = pose.project
            guard layer.kind == .vector, layer.jointPatch == nil, layer.pointAnimation?.clothLayout == nil,
                  let art = layer.art, !art.isEmpty, art.shapes.count <= 4096,
                  art.shapes.reduce(0,{ $0 + $1.commands.count }) <= 8192,
                  layer.boundBoneIDs.count <= 60, Set(layer.boundBoneIDs).count == layer.boundBoneIDs.count,
                  !p.linkedSceneList.contains(where: { $0.layers.values.contains(layer.id) || $0.groupID == layer.id })
            else { throw PointProblem.source }
            var ancestor: Layer? = layer, seen = Set<UUID>()
            while let l = ancestor {
                guard seen.insert(l.id).inserted, seen.count <= 256, l.meshStage == nil,
                      !l.tags.contains(where: { $0.hasPrefix("animuse:linked:") })
                else { throw PointProblem.source }
                ancestor = p.layer(l.parentID)
                if l.parentID != nil && ancestor == nil { throw PointProblem.source }
            }
            guard pose.isVisible(layer), !pose.inactiveRigLayers.contains(layer.id),
                  layer.boundBoneIDs.allSatisfy({ pose.boneWorld[$0] != nil }),
                  let posed = VectorPointPose(layer:layer,pose:pose) else { throw PointProblem.hidden }
            let pin = pose.depthPlanes?[layer.id]?.pinhole
            guard !p.isPerspectiveCamera || pin != nil else { throw PointProblem.projection }
            let matrix = CanvasSnap.gridToWorld(pose)
            guard matrix.array.allSatisfy(\.isFinite), abs(matrix.a * matrix.d) > 1e-10,
                  posed.world.array.allSatisfy(\.isFinite) else { throw PointProblem.projection }
            sample = posed; lens = pin; toWorld = matrix
            points = PointEditing.visiblePoints(in:posed.canvas).compactMap { point in
                var v = point.position
                if let pin {
                    guard let projected = pin.screen(v) else { return nil }
                    v = projected
                }
                guard VectorPointAnimation.valid(v), posed.local.shapes[point.ref.shape].opacity > 0.001 else { return nil }
                return ArtPoint(ref:point.ref,position:v)
            }
        }

        static func guide(_ ref: PointRef) -> PointRef {
            PointRef(shape:ref.shape,command:ref.command - (ref.role == .controlIn ? 0 : 1),role:.anchor)
        }

        func location(_ ref: PointRef) throws -> Vec2 {
            guard let point = points.first(where: { $0.ref == ref }) else { throw PointProblem.hidden }
            return toWorld.inverted.apply(point.position)
        }

        func target(_ ref:PointRef, preset:Preset, axis:Axis, drag:Vec2?) throws -> Vec2 {
            let original = try location(ref)
            let value = drag.map(toWorld.inverted.apply) ?? original
            guard preset != .off, VectorPointAnimation.valid(value) else { throw PointProblem.projection }
            if preset.angleDegrees != nil {
                let cmds = sample.local.shapes[ref.shape].commands
                guard axis == .xy else { throw PointProblem.guide }
                if ref.role == .anchor, case .move = cmds[ref.command] {
                    guard preset.spacing != nil else { throw PointProblem.guide }
                    return preset.point(value)
                }
                guard let guide = try? location(Self.guide(ref)) else { throw PointProblem.guide }
                let q = preset.endpoint(value,from:guide)
                guard q.distance(to:guide) > 1e-6 else { throw PointProblem.guide }
                return q
            }
            let g = preset.point(value)
            return Vec2(axis == .y ? value.x : g.x, axis == .x ? value.y : g.y)
        }
    }

    struct PointChange {
        let from: Vec2
        let to: Vec2
        let time: Double
        var changed: Bool { from.distance(to:to) > 1e-7 }
    }

    /// Use the original skin lattice, inverse curver and Smart Bone correction.
    /// Never bake a weighted drag into its own rest mesh. A second evaluated
    /// projection proves the candidate before any history or model mutation.
    @discardableResult
    static func alignPoint(id:UUID, ref:PointRef, preset:Preset, axis:Axis = .xy,
                           drag:Vec2? = nil, time:Double, in p:inout Project) throws -> PointChange {
        let t = try frame(time,in:p)
        guard let i = p.layerIndex(id) else { throw PointProblem.source }
        var layer = p.layers[i]
        let stage = try PointStage(layer,pose:Pose(project:p,time:t))
        let target = try stage.target(ref,preset:preset,axis:axis,drag:drag)
        let change = PointChange(from:try stage.location(ref),to:target,time:t)
        guard change.changed else { return change }
        var desired = stage.toWorld.apply(target)
        if let pin = stage.lens {
            guard let plane = pin.unproject(desired) else { throw PointProblem.projection }
            desired = plane
        }
        guard VectorPointAnimation.valid(target), VectorPointAnimation.valid(desired),
              let local = stage.sample.localTarget(desired,for:ref), VectorPointAnimation.valid(local)
        else { throw PointProblem.projection }
        let prior = layer.pointAnimation?.key(at:t)
        let staticDrag = drag != nil && p.camera.multiplane?.enabled != true &&
            layer.boundBoneIDs.isEmpty && !layer.hasCurvers && !layer.hasPointKeys && !layer.hasSmartShapes
        try layer.keyPoint(ref,to:local,at:t,easing:prior?.easing ?? .easeInOut)
        if let key = prior, let k = layer.pointAnimation?.keys.firstIndex(where: { $0.id == key.id }) {
            layer.pointAnimation?.keys[k].curveWindow = key.curveWindow
        }
        if staticDrag { layer.bakePointShape(at:t) }
        var candidate = p
        candidate.layers[i] = layer
        let pose = Pose(project:candidate,time:t)
        let check = try PointStage(layer,pose:pose)
        let result = try check.location(ref)
        guard result.distance(to:target) <= 0.025 else { throw PointProblem.projection }
        if preset.angleDegrees != nil, let origin = try? stage.location(PointStage.guide(ref)) {
            guard try check.location(PointStage.guide(ref)).distance(to:origin) <= 0.025 else { throw PointProblem.guide }
        }
        _ = try check.sample.renderedArt(layer:layer,pose:pose)
        p = candidate
        return change
    }
}

extension CanvasSnap {
    /// Only a crosshair is previewed while touching. Key once on release, not
    /// once per pointer sample; cancelling a gesture has no document effects.
    struct PointDrag {
        let stage: PointStage
        let preset: Preset
        let axis: Axis
        let epoch: UUID
        let revision: Int
        let playhead: Double
        let layer: UUID
        let hit: ArtPoint
        let offset: Vec2
        private(set) var target: Vec2?

        init?(stage:PointStage, layer:UUID, at cursor:Vec2, tolerance:Double,
              preset:Preset, axis:Axis, epoch:UUID, revision:Int, playhead:Double) {
            guard let point = stage.points.min(by: { $0.position.distance(to:cursor) < $1.position.distance(to:cursor) }),
                  point.position.distance(to:cursor) <= tolerance else { return nil }
            self.stage = stage; self.layer = layer; hit = point; offset = point.position - cursor
            self.preset = preset; self.axis = preset.angleDegrees == nil ? axis : .xy
            self.epoch = epoch; self.revision = revision; self.playhead = playhead
        }

        mutating func move(_ cursor:Vec2) throws {
            target = nil
            let next = try stage.target(hit.ref,preset:preset,axis:axis,drag:cursor+offset)
            guard VectorPointAnimation.valid(next) else { throw PointProblem.projection }
            target = stage.toWorld.apply(next)
        }

        func finish(in p:inout Project, selected:UUID?, epoch:UUID, revision:Int, playhead:Double) throws -> Bool {
            guard self.epoch == epoch, self.revision == revision, self.playhead == playhead,
                  selected == layer, let target else { throw PointProblem.changed }
            return try CanvasSnap.alignPoint(id:layer,ref:hit.ref,preset:preset,axis:axis,
                                             drag:target,time:playhead,in:&p).changed
        }
    }
}
