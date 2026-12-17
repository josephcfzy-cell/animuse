import Foundation

/// A real glTF 2.0 binary scene. No URLs, encoded source documents or user scripts.
/// Geometry uses 200 design pixels/metre. glTF is Y-up, Animuse is Y-down.
enum GLBExport {
    struct Texture {
        let png: Data
        let bounds: Rect
    }
    struct Output {
        let data: Data
        let samples: Int
        let meshes: Int
        let skeletons: Int
        let skippedParticles: Int
        let approximatedLayers: Int
        var actionCount = 0
        var morphTargets = 0
    }
    enum Problem: LocalizedError {
        case empty, limits, graph, transform, texture(String), timing, weights, action(String), morph(String), compositedParticles, projectedMattes, pointColored(String), fullTurn, planeTravel
        var errorDescription: String? {
            switch self {
            case .planeTravel: return "GLB/FBX 画稿无法保留图层纵深移动，请改用视频或纯骨架。"
            case .fullTurn: return "GLB/FBX 仅采样变换，不能保存整圈智能骨和多圈角度。未生成文件；请保留 Animuse 工程或交付成片。"
            case .empty: return "没有可输出的骨骼或可见图层。请检查导出模式。"
            case .limits: return "工程超出引擎交付预算。请减少图层、分段或仅导出骨架。"
            case .graph: return "存在循环父级、重复标识或丢失的绑定。请先检查工程。"
            case .transform: return "变换包含无效值、奇异父骨或无法按 TRS 表示的斜切。请先简化非均匀缩放。"
            case .texture(let name): return "无法生成「\(name)」的贴图，请检查素材及图层尺寸。"
            case .timing: return "引擎交付支持 1–120 帧/秒、最多 7200 帧。请检查时长和帧率。"
            case .morph(let reason): return "无法导出网格变形：" + reason
            case .action(let reason): return "无法附带动作库：" + reason
            case .weights: return "权重或蒙皮索引不合法，无法安全导出。"
            case .compositedParticles: return "GLB/FBX 画稿无法保留粒子组合成蒙版，未生成文件。请改用视频导出，或只交付骨架。"
            case .projectedMattes: return "GLB/FBX 画稿无法保留跨深度的组合成蒙版，未生成文件。请选择原生图片、视频或纯骨架。"
            case .pointColored(let name): return "GLB/FBX 暂不能保留「\(name)」的点色填充，未生成文件。请导出原生图片、视频或纯骨架。"
            }
        }
    }

    /// Passing nil makes a skinned guide rig without any artwork. Supplying a rasterizer
    /// makes a cutout stage, with the same weights and grid as the editor. Synchronous;
    /// callers should run on a worker. No project changes, file I/O or networking.
    static func encode(_ source: Project, includeActions: Bool = false, includeMorphs: Bool = false,
                       raster: ((Layer) throws -> Texture)? = nil) throws -> Output {
        try write(source, raster:raster, to:Builder(includeActions: includeActions, includeMorphs: includeMorphs))
    }

    /// A clip's own clock never borrows the position, duration or repetitions
    /// of an instance on the mainline. Even unplaced local sources are eligible.
    private struct Take {
        let clip: ActionClip?
        let seconds: [Double]

        init(project: Project, clip: ActionClip? = nil) throws {
            self.clip = clip
            let duration = clip?.duration ?? project.duration
            guard duration.isFinite, duration >= 0.0001,
                  duration * project.frameRate <= 7200 else { throw Problem.timing }
            let count = max(1, Int(ceil(duration * project.frameRate - 1e-8)))
            var times = (0..<count).map { project.frameClock.seconds($0) }
            // An endpoint may round to the last tick in glTF's Float accessor.
            // Sample the true endpoint, without emitting two identical timestamps.
            if Float(times[count-1]) < Float(duration) { times.append(duration) }
            else { times[count-1] = duration }
            guard times.count >= 2 else { throw Problem.timing }
            seconds = times
        }

        func staging(_ project: Project) -> Project {
            guard let clip else { return project }
            var stage = project
            stage.linkedScenes = nil
            stage.actions = [clip]
            stage.actionInstances = [ActionInstance(clipID: clip.id, name: clip.name, start: 0,
                                                      duration: clip.duration, weight: 1, repeats: 1)]
            return stage
        }

        func pose(_ stage: Project, at time: Double) -> Pose {
            guard clip != nil else { return Pose(project: stage, time: time) }
            // The native mixer samples only owned channels and produces constant
            // tracks. Run constraints/IK/Smart Bones on the authored frame-zero
            // setup: no unrelated mainline motion, rig cuts or other placements.
            var sampled = stage.evaluatingActions(at: time)
            sampled.actionInstances = nil
            return Pose(project: sampled, time: 0)
        }
    }

    private static func takes(_ project: Project, includeActions: Bool, artwork: Bool) throws -> [Take] {
        var result = [try Take(project: project)]
        guard includeActions else { return result }
        let clips = project.actionList
        guard !clips.isEmpty else { throw Problem.action("当前工程没有本地动作。") }
        guard clips.count <= 64 else { throw Problem.action("一次最多附带 64 个本地动作。") }
        var names: Set<String> = ["mainline action"], ids = Set<UUID>()
        for clip in clips {
            try Task.checkCancellation()
            let name = clip.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, clip.name.utf8.count <= 512,
                  clip.name.rangeOfCharacter(from: .controlCharacters) == nil,
                  names.insert(name.lowercased()).inserted, ids.insert(clip.id).inserted else {
                throw Problem.action("请检查动作名称和标识是否重复、为空或与 Mainline Action 冲突。")
            }
            var usable = false
            func check(_ tracks: [(Track,Track)], exported: Bool) throws {
                for (track, base) in tracks where !track.isEmpty {
                    var last = -Double.infinity
                    for key in track.keys {
                        guard key.time > last, key.time >= 0, key.time.isFinite,
                              key.time <= clip.duration + 1e-7, key.value.isFinite else {
                            throw Problem.action("「\(name)」关键帧无效，请检查动作源。")
                        }
                        last = key.time
                    }
                    if exported && !track.isMuted && !base.isMuted { usable = true }
                }
            }
            for (id,a) in clip.bones where !a.isEmpty {
                guard let b = project.bone(id)?.anim else { throw Problem.action("「\(name)」缺少目标骨骼。") }
                try check([(a.x,b.x), (a.y,b.y), (a.rotation,b.rotation),
                           (a.scaleX,b.scaleX), (a.scaleY,b.scaleY)], exported: true)
            }
            for (id,a) in clip.layers where !a.isEmpty {
                guard let layer = project.layer(id) else { throw Problem.action("「\(name)」缺少目标图层。") }
                let b = layer.anim
                try check([(a.x,b.x), (a.y,b.y), (a.rotation,b.rotation),
                           (a.scaleX,b.scaleX), (a.scaleY,b.scaleY), (a.opacity,b.opacity)],
                          exported: artwork && layer.kind != .particle)
                try check([(a.switchIndex,b.switchIndex)], exported: artwork && layer.kind == .switchLayer)
            }
            guard usable else { throw Problem.action("「\(name)」没有适用于当前导出模式的活动通道，请检查静音或改用贴图模式。") }
            result.append(try Take(project: project, clip: clip))
        }
        return result
    }

    /// Eligibility is intentionally broader than geometry validation. Both the
    /// editor and a reviewed local tool can offer the same export even when
    /// there is no bitmap cage; hidden layers are checked only if revealed.
    static func hasMorphSource(_ layer: Layer) -> Bool {
        layer.warpCage != nil || layer.hasPointKeys || layer.hasSmartShapes
    }

    /// One native paint slot, with its own primitive and material. Indices
    /// are local to the slice; all slices use the same complete target basis.
    fileprivate struct SolidSurface {
        let fill: HexColor.RGBA
        let vertices: Range<Int>
        let indices: [UInt32]
        let fanSense: Int?
    }

    private struct ContourLayerTake {
        let name: String
        private var paths: [ContourTake]

        init(_ layer: Layer) throws {
            let problem = Problem.morph("「\(layer.name)」的逐点或智能修形须是 1–16 条闭合纯色轮廓，不可叠加描边、渐变、蒙版、蒙皮或特效。")
            guard layer.kind == .vector, !layer.hasCurvers, layer.boundBoneIDs.isEmpty,
                  layer.overlayPins.isEmpty, layer.maskStencils.isEmpty, layer.jointPatch == nil,
                  !layer.hasVisualEffects, !layer.hasPaintKeys, !layer.hasSmartPaint,
                  layer.blendMode == nil || layer.blendMode == .normal,
                  let art = layer.art, (1...16).contains(art.shapes.count),
                  !art.hasInk, !art.hasLiquidShapes, !art.hasBucketRegions, !art.hasArtTracks
            else { throw problem }
            name = layer.name
            paths = try art.shapes.enumerated().map { index, shape in
                guard shape.strokeHex == nil || shape.strokeWidth == 0, shape.gradient == nil,
                      shape.paintStyle == nil, shape.commands.count <= 1024,
                      shape.opacity.isFinite, (0...1).contains(shape.opacity) else { throw problem }
                var color = HexColor.parse(shape.fillHex)
                color.a *= shape.opacity
                guard color.a > 0 else { throw problem }
                if art.shapes.count > 1, color.a != 1 {
                    throw Problem.morph("「\(layer.name)」同层多轮廓必须完全不透明；请先拆分半透明形状。")
                }
                return ContourTake(name:art.shapes.count == 1 ? layer.name : "\(layer.name) #\(index+1)",fill:color)
            }
        }

        mutating func append(_ layer: Layer, pose: Pose, opacity: Double, index: Int, budget: inout Int) throws {
            if paths.count > 1, abs(opacity-1) > 1e-9 {
                // The editor first composites all shapes, then applies layer
                // opacity. Neither sorting individual BLEND primitives nor
                // multiplying each alpha can preserve this when they overlap.
                throw Problem.morph("「\(name)」同层多轮廓不支持部分图层透明度；请保留完全不透明或整层隐藏。")
            }
            guard pose.switchDrawings[layer.id] == nil,
                  let sample = VectorPointPose(layer:layer,pose:pose),
                  sample.posed.shapes.count == paths.count
            else { throw Problem.morph("「\(name)」换图渐变或动态轮廓顺序不能导出为形状键。") }
            for i in paths.indices {
                try paths[i].append(sample.posed.shapes[i],index:index,budget:&budget)
            }
        }

        func finish(count: Int, budget: inout Int) throws -> WarpTake {
            var joined = Array(repeating:[Vec2](),count:count)
            var solids = [SolidSurface](), start = 0
            for path in paths {
                let (frames,indices,sense) = try path.finish(count:count,budget:&budget)
                guard let first = frames.first else { throw Problem.graph }
                let end = start + first.count
                solids.append(SolidSurface(fill:path.fill,vertices:start..<end,indices:indices,fanSense:sense))
                for i in joined.indices { joined[i] += frames[i] }
                start = end
            }
            guard let source = joined.first else { throw Problem.graph }
            return WarpTake(name:name,solids:solids,source:source,frames:joined)
        }
    }

    /// A solid, unoutlined path is geometry, not a frozen texture. Keep each
    /// authored segment at the same parameter values across *all* clips. This
    /// matters for a mouth where only the Bézier handles animate. Independent
    /// flattening per frame would change both correspondence and vertex count.
    private struct ContourTake {
        struct Span {
            let a, b, c, d: Vec2

            func point(_ t: Double) -> Vec2 {
                let u = 1 - t
                return (a * (u*u*u) + b * (3*u*u*t)) + (c * (3*u*t*t) + d * (t*t*t))
            }

            var steps: Int? {
                // Linear interpolation error <= max|P''| / (8*n^2).
                // A cubic's second derivative is linear, so the two ends
                // suffice. Tolerance is local design pixels, before layer TRS.
                let acceleration = 6 * max((a - b*2 + c).length, (b - c*2 + d).length)
                let n = ceil(sqrt(acceleration / (8 * 0.1)))
                guard n.isFinite, n <= 1024 else { return nil }
                return max(1, Int(n))
            }
        }

        let name: String
        let fill: HexColor.RGBA
        private var samples = [[Span]]()
        private var steps = [Int]()
        private var vertices = 0

        init(name:String,fill:HexColor.RGBA) { self.name = name; self.fill = fill }

        mutating func append(_ shape: VectorShape, index: Int, budget: inout Int) throws {
            let problem = Problem.morph("「\(name)」需要独立闭合的矢量轮廓；不支持同一图形含孔洞或多个子路径。")
            guard case .move(let origin) = shape.commands.first, case .close = shape.commands.last else { throw problem }
            var row = [Span](), cursor = origin
            func line(_ p: Vec2) -> Span {
                Span(a:cursor, b:cursor.lerp(p,1.0/3), c:cursor.lerp(p,2.0/3), d:p)
            }
            for command in shape.commands.dropFirst().dropLast() {
                let span: Span
                switch command {
                case .line(let p): span = line(p)
                case .quad(let q, let p): span = Span(a:cursor,b:cursor.lerp(q,2.0/3),c:p.lerp(q,2.0/3),d:p)
                case .cubic(let b,let c,let p): span = Span(a:cursor,b:b,c:c,d:p)
                default: throw problem
                }
                row.append(span)
                cursor = span.d
            }
            if cursor.distance(to:origin) > 1e-8 { row.append(line(origin)) }
            if samples.isEmpty { steps = Array(repeating:1,count:row.count) }
            guard !row.isEmpty, row.count == steps.count else { throw problem }
            for i in row.indices {
                guard let n = row[i].steps else { throw problem }
                steps[i] = max(steps[i], n)
            }
            let total = 1 + steps.reduce(0,+)
            guard total >= 4 else { throw problem }
            guard total <= Int(UInt16.max) else { throw Problem.limits }
            budget -= total - vertices
            guard budget >= 0 else { throw Problem.morph("全部片段的网格顶点采样超过 20 万，请分段导出。") }
            vertices = total
            // A hidden card is scaled to zero. Hold the nearest previous
            // valid shape (or first reveal); never emit unshown geometry.
            while samples.count < index { samples.append(samples.last ?? row) }
            samples.append(row)
        }

        /// Strictly monotone angular order and one turn exclude both folded
        /// triangles and multi-winding stars. Validate decoded Floats too.
        static func winding(_ frame: [Vec2]) -> Int? {
            guard frame.count >= 4 else { return nil }
            let center = frame[0]
            var angle = 0.0, sense = 0
            for i in 1..<frame.count {
                let a = frame[i] - center, b = frame[i+1 == frame.count ? 1 : i+1] - center
                let cross = a.x*b.y - a.y*b.x
                let direction = cross > 0 ? 1 : -1
                guard abs(cross) > 1e-8, sense == 0 || direction == sense else { return nil }
                sense = direction
                angle += atan2(cross, a.dot(b))
            }
            return abs(abs(angle) - 2 * Double.pi) < 1e-6 ? sense : nil
        }

        func finish(count: Int, budget: inout Int) throws -> ([[Vec2]],[UInt32],Int?) {
            var frames = [[Vec2]](), sense: Int?, canFan = true
            for row in samples {
                try Task.checkCancellation()
                var points = [Vec2.zero]
                points.reserveCapacity(vertices)
                var sum = Vec2.zero
                for (span,n) in zip(row,steps) {
                    for i in 0..<n {
                        let p = span.point(Double(i)/Double(n))
                        points.append(p)
                        sum += p
                    }
                }
                points[0] = sum / Double(points.count-1)
                if canFan {
                    if let direction = Self.winding(points), sense == nil || sense == direction {
                        sense = direction
                    } else { canFan = false }
                }
                frames.append(points)
            }
            guard let last = frames.last else { throw Problem.graph }
            var indices = [UInt32]()
            if canFan, let sense {
                for i in 1..<vertices {
                    let x = UInt32(i), y = UInt32(i+1 == vertices ? 1 : i+1)
                    // Reflection into glTF Y-up reverses the winding.
                    indices += sense > 0 ? [0,y,x] : [0,x,y]
                }
                while frames.count < count { frames.append(last) }
                return (frames,indices,sense)
            }
            // Keep exactly the authored boundary samples. A deep concavity
            // needs shared diagonals, not a center point outside the path.
            let rings = frames.map { Array($0.dropFirst()) }
            indices = try ContourTopology.ears(rings,name:name,budget:&budget)
            var padded = rings
            guard let tail = rings.last else { throw Problem.graph }
            while padded.count < count { padded.append(tail) }
            return (padded,indices,nil)
        }
    }

    /// A fixed triangulation for sampled, simple concave outlines. A
    /// diagonal must form an ear in every visible sample before it can be
    /// installed. Dynamic topology or very complex data fails closed.
    private enum ContourTopology {
        static let epsilon = 1e-8

        static func charge(_ cost:Int, _ budget:inout Int) throws {
            guard cost <= budget else {
                throw Problem.morph("凹形轮廓验证超出预算，请减少曲线节点、动作或导出帧数。")
            }
            budget -= cost
        }

        static func cross(_ a:Vec2, _ b:Vec2, _ c:Vec2) -> Double {
            (b.x-a.x)*(c.y-a.y) - (b.y-a.y)*(c.x-a.x)
        }

        static func simple(_ p:[Vec2], budget:inout Int) throws -> Bool {
            let count = p.count
            guard (3...256).contains(count) else {
                throw Problem.morph("凹形轮廓逐帧最多 256 个离散边界点；请简化路径。")
            }
            try charge(count*(count-3)/2+count,&budget)
            func meets(_ a:Vec2, _ b:Vec2, _ c:Vec2, _ d:Vec2) -> Bool {
                guard max(min(a.x,b.x), min(c.x,d.x)) <= min(max(a.x,b.x),max(c.x,d.x)) + epsilon,
                      max(min(a.y,b.y), min(c.y,d.y)) <= min(max(a.y,b.y),max(c.y,d.y)) + epsilon else { return false }
                func opposite(_ p:Double, _ q:Double) -> Bool {
                    (min(p,q) <= epsilon) && (max(p,q) >= -epsilon)
                }
                return opposite(cross(a,b,c),cross(a,b,d)) && opposite(cross(c,d,a),cross(c,d,b))
            }
            for i in p.indices {
                let a = p[(i+count-1)%count] - p[i], b = p[(i+1)%count] - p[i]
                if b.dot(b) <= epsilon*epsilon ||
                   (abs(a.x*b.y-a.y*b.x) <= epsilon && a.dot(b) > 0) { return false }
            }
            for i in 0..<(count-2) {
                for j in (i+2)..<count where i != 0 || j != count-1 {
                    if meets(p[i],p[i+1],p[j],p[(j+1)%count]) { return false }
                }
            }
            return true
        }

        static func ears(_ frames:[[Vec2]], name:String, budget:inout Int) throws -> [UInt32] {
            let problem = Problem.morph("「\(name)」在导出帧内发生自交、翻面或没有共用三角剖分；请简化轮廓。")
            guard let seed = frames.first, let root = seed.first else { throw Problem.graph }
            let n = seed.count
            let area = seed.indices.reduce(0.0) { $0 + cross(root,seed[$1],seed[($1+1)%n]) }
            guard abs(area) > epsilon else { throw problem }
            let sign = area > 0 ? 1.0 : -1.0
            for frame in frames {
                try Task.checkCancellation()
                guard try simple(frame,budget:&budget) else { throw problem }
            }
            var active = Array(seed.indices), out = [UInt32]()
            func add(_ a:Int,_ b:Int,_ c:Int) {
                out += [UInt32(a),UInt32(sign > 0 ? c : b),UInt32(sign > 0 ? b : c)]
            }
            while active.count > 3 {
                try Task.checkCancellation()
                let m = active.count
                var found = false
                candidates: for i in 0..<m {
                    let a = active[(i+m-1)%m], b = active[i], c = active[(i+1)%m]
                    for q in frames {
                        try charge(1,&budget)
                        guard cross(q[a],q[b],q[c])*sign > epsilon else { continue candidates }
                        try charge(m-3,&budget)
                        for j in active where j != a && j != b && j != c {
                            if sign*cross(q[a],q[b],q[j]) >= -epsilon &&
                               sign*cross(q[b],q[c],q[j]) >= -epsilon &&
                               sign*cross(q[c],q[a],q[j]) >= -epsilon { continue candidates }
                        }
                    }
                    add(a,b,c)
                    active.remove(at:i)
                    found = true
                    break
                }
                guard found else { throw problem }
            }
            let a = active[0], b = active[1], c = active[2]
            try charge(frames.count,&budget)
            guard frames.allSatisfy({ cross($0[a],$0[b],$0[c])*sign > epsilon }) else { throw problem }
            add(a,b,c)
            return out
        }

        /// Test the actual quantized vertex stream, not just the source.
        static func valid(_ points:[Vec2],indices:[UInt32],budget:inout Int) throws -> Bool {
            guard try simple(points,budget:&budget) else { return false }
            try charge(indices.count/3,&budget)
            for i in stride(from:0,to:indices.count,by:3) {
                if cross(points[Int(indices[i])],points[Int(indices[i+1])],points[Int(indices[i+2])]) >= -epsilon {
                    return false
                }
            }
            return true
        }
    }

    /// Editable glTF POSITION displacements and a scalar weight per
    /// target and sample. Split signed axes so all weights stay in 0...1.
    private struct WarpTake {
        let source: [Vec2]
        let uv: [Vec2]
        let indices: [UInt32]
        let targetName: String
        let solids: [SolidSurface]
        var frames = [[Vec2]]()

        init(name:String, solids:[SolidSurface], source:[Vec2], frames:[[Vec2]]) {
            self.source = source; uv = Array(repeating:.zero,count:source.count)
            indices = []; targetName = name; self.solids = solids; self.frames = frames
        }

        init(_ layer: Layer) throws {
            guard let cage = Self.cage(layer) else {
                throw Problem.morph("「\(layer.name)」须是没有其他变形或蒙版的三角笼图片或静态矢量画稿。")
            }
            try cage.validateTopology()
            let mesh = try cage.imageMesh(padded:layer.bounds, refine:false)
            source = mesh.positions; uv = mesh.uvs; indices = mesh.indices; targetName = layer.name
            solids = []
        }
        static func cage(_ layer: Layer) -> WarpCage? {
            // A native bitmap WarpCageField maps each source triangle once.
            // Combined smooth skin is post-skinned in Animuse, the opposite
            // of glTF's order. Refuse rather than invert or apply skin twice.
            // Static vector art can also ride a warp as a rasterised card.
            // Keep its full paint texture in source space; a changing path
            // would require an additional per-frame texture, so reject it.
            let vectorCard = layer.kind == .vector && layer.art?.bounds == layer.bounds &&
                !layer.hasPointKeys && !layer.hasSmartShapes && !layer.hasPaintKeys &&
                !layer.hasSmartPaint && layer.art?.hasArtTracks == false && layer.art?.hasInk == false &&
                layer.art?.hasLiquidShapes == false && layer.art?.hasBucketRegions == false
            guard layer.kind == .image || vectorCard, let cage = layer.warpCage, cage.bounds == layer.bounds,
                  !cage.isPerspectiveQuad, layer.boundBoneIDs.isEmpty,
                  layer.curvers?.isEmpty != false, layer.pathFollow?.bend != true,
                  layer.overlayPins.isEmpty, layer.mediaSamples == nil, layer.sourceSample == nil,
                  layer.maskStencils.isEmpty, layer.jointPatch == nil,
                  !layer.hasVisualEffects
            else { return nil }
            return cage
        }

        mutating func append(layer: Layer, pose: Pose, visible: Bool) throws {
            guard let cage = layer.warpCage else { throw Problem.graph }
            do {
                let field = try WarpCageField(cage, pose:pose)
                frames.append(source.map(field.apply))
            } catch {
                // An invisible card has zero scale. Its latent deformed
                // geometry is irrelevant if its cage is undefined there.
                guard !visible else { throw error }
                frames.append(frames.last ?? source)
            }
        }

        func moves(_ range: Range<Int>) -> Bool {
            guard let first = frames.first, range.upperBound <= frames.count else { return false }
            return frames[range].contains { $0 != first }
        }

        func pack(budget:inout Int) throws -> WarpTargets {
            guard let base = frames.first, base.count == source.count else { throw Problem.graph }
            let mesh = SkinMesh(vertices:zip(base,uv).map {
                SkinVertex(position:$0.0, uv:$0.1, boneIndex:[0,0,0,0], boneWeight:[0,0,0,0])
            },indices:indices)
            let dims = base.count*2
            let tolerance = 0.001 // design px, check the decoded Float below
            let addBasis = tolerance*0.25
            var residual = frames.map { frame -> [Double] in
                zip(frame,base).flatMap { p,b in [p.x-b.x,p.y-b.y] }
            }
            var targets = [[Float]](), columns = [[Float]]()
            func dot(_ a:[Double], _ b:[Double]) -> Double {
                var value = 0.0
                for k in a.indices { value += a[k]*b[k] }
                return value
            }
            func peak(_ r:[Double]) -> Double {
                var value = 0.0
                for j in stride(from:0,to:dims,by:2) { value = max(value, hypot(r[j],r[j+1])) }
                return value
            }
            while true {
                try Task.checkCancellation()
                // Pivot at the largest residual to avoid a weak first sample.
                guard let pivot = residual.indices.max(by: { peak(residual[$0]) < peak(residual[$1]) }),
                      peak(residual[pivot]) > addBasis else { break }
                let candidate = residual[pivot]
                let norm = sqrt(dot(candidate,candidate))
                guard norm.isFinite, norm > 0, targets.count < 8 else {
                    throw Problem.morph("「\(targetName)」超过 8 个可移植变形目标。请缩短片段或减少独立变形。")
                }
                let axis = candidate.map { $0/norm }
                var amplitude = [Double]()
                for i in residual.indices {
                    let weight = dot(residual[i],axis)
                    amplitude.append(weight)
                    for j in 0..<dims { residual[i][j] -= axis[j]*weight }
                }
                for sign in [1.0,-1.0] {
                    let top = amplitude.reduce(0.0) { max($0,$1*sign) }
                    guard top > 1e-9 else { continue }
                    guard targets.count < 8 else {
                        throw Problem.morph("「\(targetName)」超过 8 个可移植变形目标。请缩短片段或减少独立变形。")
                    }
                    var output = [Float]()
                    for j in stride(from:0,to:dims,by:2) {
                        output += [Float(axis[j]*top*sign/200),Float(-axis[j+1]*top*sign/200),0]
                    }
                    targets.append(output)
                    columns.append(amplitude.map { Float(max(0,min(1,$0*sign/top))) })
                }
            }
            // Validate the actual binary Float payload rather than its fit
            // in Doubles. Reject a pose if quantization breaks the bound.
            let weights = frames.indices.map { row in columns.map { $0[row] } }
            for (i, frame) in frames.enumerated() {
                try Task.checkCancellation()
                var decoded = [Vec2]()
                for j in frame.indices {
                    var x = Double(Float(base[j].x/200)), y = Double(Float(-base[j].y/200))
                    for k in targets.indices {
                        x += Double(targets[k][3*j])*Double(weights[i][k])
                        y += Double(targets[k][3*j+1])*Double(weights[i][k])
                    }
                    if !solids.isEmpty { decoded.append(Vec2(x*200, -y*200)) }
                    guard hypot(x*200-frame[j].x, -y*200-frame[j].y) < tolerance else {
                        throw Problem.morph("「\(targetName)」的 GLB 变形超出数值误差界。")
                    }
                }
                for solid in solids {
                    let points = Array(decoded[solid.vertices])
                    let valid: Bool
                    if let sense = solid.fanSense { valid = ContourTake.winding(points) == sense }
                    else { valid = try ContourTopology.valid(points,indices:solid.indices,budget:&budget) }
                    guard valid else { throw Problem.morph("「\(targetName)」量化后存在退化三角形，请简化轮廓。") }
                }
            }
            return WarpTargets(mesh:mesh, solids:solids, deltas:targets, weights:weights)
        }
    }

    fileprivate struct WarpTargets {
        let mesh: SkinMesh
        let solids: [SolidSurface]
        let deltas: [[Float]]
        let weights: [[Float]]
    }

    /// Both interchange formats must evaluate exactly the same poses, frame
    /// clock, material snapshots, skin weights and visibility decisions. Pass
    /// one mesh at a time to a typed writer; never decode a generated GLB.
    protocol StageWriter: AnyObject {
        func start(seconds:[Double], fps:Double) throws
        func rig(index:Int, root:[AffineTransform], bones:[Bone], motion:[UUID:[AffineTransform]],
                 rest:[UUID:AffineTransform]) throws
        func surface(_ mesh:SkinMesh, name:String, png:Data?, alpha:Double, palette:[Int],
                     depth:Float, rig:Int?, transforms:[AffineTransform]) throws
        func finish(fps:Double, seconds:Double) throws -> Data
    }

    static func write(_ source:Project, raster:((Layer) throws -> Texture)?,
                      to writer:StageWriter) throws -> Output {
        try Task.checkCancellation()
        try ProjectFile.validate(source)
        // Matrices/quaternions lose turn count and these formats carry no
        // editable dial. Refuse before baking either mainline or named takes,
        // even in skeleton-only mode where the target layers are omitted.
        guard !source.layers.contains(where: { $0.smartChannels?.contains(where: { $0.fullTurn }) == true })
        else { throw Problem.fullTurn }
        if raster != nil {
            guard !source.layers.contains(where:{ $0.planeTravel != nil }) else { throw Problem.planeTravel }
            let mattePlan = try CompositeMaskGraph.plan(source)
            guard !mattePlan.usesProjectedMattes else { throw Problem.projectedMattes }
            // The cutout writer omits ordinary particle artwork entirely.
            // A missing scoped emitter would also change other layers' alpha.
            guard mattePlan.particleLayers.isEmpty else { throw Problem.compositedParticles }
        }
        guard (1...120).contains(source.fps), source.duration.isFinite, source.duration >= 0.0001,
              source.duration * source.frameRate <= 7200 else { throw Problem.timing }
        guard source.layers.count <= 1024, source.bones.count <= 256 else { throw Problem.limits }
        guard raster != nil || !source.bones.isEmpty else { throw Problem.empty }
        let bones = source.orderedBones
        var known = Set<UUID>()
        for b in bones {
            if let p = b.parentID, !known.contains(p) { throw Problem.graph }
            guard b.length.isFinite, abs(b.length) <= 1e7 else { throw Problem.transform }
            known.insert(b.id)
        }
        let ids = Set(source.layers.map(\.id))
        // Imported indices will be converted to Int by Pose; reject outliers before sampling.
        func validSwitch(_ track: Track) -> Bool {
            guard track.defaultValue.isFinite, abs(track.defaultValue) <= 1e7,
                  track.keys.allSatisfy({ $0.value.isFinite && abs($0.value) <= 1e7 }) else { return false }
            if case .noise(let amplitude, _) = track.modifier { return amplitude.isFinite && abs(amplitude) <= 1e7 }
            if case .bounce(let decay) = track.modifier { return decay.isFinite && decay >= 0 }
            return true
        }
        for control in source.smartBoneList where control.enabled {
            for target in control.targets where target.kind == .layerSwitch {
                guard abs(target.from) < 1e7, abs(target.to) < 1e7 else { throw Problem.graph }
            }
        }
        for clip in source.actionList {
            guard clip.layers.values.allSatisfy({ validSwitch($0.switchIndex) }) else { throw Problem.graph }
        }
        for layer in source.layers {
            if layer.kind == .switchLayer, !validSwitch(layer.anim.switchIndex) { throw Problem.graph }
            var parent = layer.parentID, path = Set<UUID>()
            while let p = parent {
                guard ids.contains(p), path.insert(p).inserted else { throw Problem.graph }
                parent = source.layer(p)?.parentID
            }
            guard Set(layer.boundBoneIDs).isSubset(of: known),
                  Set(layer.boundBoneIDs).count == layer.boundBoneIDs.count else { throw Problem.graph }
        }
        // Particle artwork cannot be represented by one textured card. Never ask Pose
        // to allocate unrelated particle buffers, even for malformed imported counts.
        var project = source
        for i in project.layers.indices where project.layers[i].kind == .particle { project.layers[i].particle = nil }
        let art = raster == nil ? [] : project.renderOrder.filter { $0.kind != .particle }
        // Flat morph geometry has only a uniform material. Do not silently
        // drop anchor pigments there or bake unverified PNG color behind the
        // ordinary GLB/FBX button. The guide-only route has no artwork.
        let pointColored = Set(art.filter { $0.art?.hasPointColors == true }.map(\.id))
        let builder = writer as? Builder
        let takes = try takes(project, includeActions: builder?.includeActions == true, artwork: raster != nil)
        if raster == nil { project.layers.removeAll() }
        let samples = takes.reduce(0) { $0 + $1.seconds.count }
        var warp = [UUID: WarpTake]()
        var outlines = [UUID: ContourLayerTake]()
        var topologyBudget = 8_000_000
        var vertexBudget = 200_000 / samples
        let withMorphs = builder?.includeMorphs == true
        if withMorphs {
            guard raster != nil else { throw Problem.morph("请选择贴图纸片动画。") }
            for layer in art where WarpTake.cage(layer) != nil { warp[layer.id] = try WarpTake(layer) }
            vertexBudget -= warp.values.reduce(0) { $0 + $1.source.count }
            guard vertexBudget >= 0
            else { throw Problem.morph("全部片段的网格顶点采样超过 20 万，请分段导出。") }
        }
        guard art.count <= 256, samples * (art.count + bones.count) <= 500_000 else { throw Problem.limits }
        let centre = AffineTransform.translation(Vec2(-project.canvasWidth / 2, -project.canvasHeight / 2))
        var motion = [UUID: [AffineTransform]]()
        var layerMotion = [UUID: [AffineTransform]](), opacity = [UUID: [Double]]()
        var rest = [UUID: AffineTransform]()
        var sampleIndex = 0
        for take in takes {
            let stage = take.staging(project)
            for (frame, time) in take.seconds.enumerated() {
                try Task.checkCancellation()
                let pose = take.pose(stage, at: time)
                if frame == 0 && take.clip == nil { rest = pose.boneRest }
                for b in bones {
                    let local: AffineTransform
                    if let world = pose.boneWorld[b.id] {
                        let parent = b.parentID.flatMap { pose.boneWorld[$0] } ?? .identity
                        guard abs(parent.a * parent.d - parent.b * parent.c) > 1e-12 else { throw Problem.transform }
                        local = parent.inverted * world
                    } else {
                        // Inactive rig variants retain their rest axes. In guide mode
                        // collapse only their own branch, not the active sibling.
                        let base = AffineTransform.translation(b.head) * AffineTransform.rotation(radians: b.restAngle * Angle.deg2rad)
                        local = raster == nil ? base * .scale(0, 0) : base
                    }
                    motion[b.id, default: []].append(local)
                }
                for layer in art {
                    let alpha = pose.effectiveOpacity(layer)
                    guard alpha.isFinite else { throw Problem.transform }
                    if alpha > 0.001, pointColored.contains(layer.id) {
                        throw Problem.pointColored(layer.name)
                    }
                    opacity[layer.id, default: []].append(min(1, max(0, alpha)))
                    if withMorphs && hasMorphSource(layer) {
                        if warp[layer.id] != nil {
                            guard alpha <= 0.001 || pose.switchDrawings[layer.id] == nil else {
                                throw Problem.morph("「\(layer.name)」的换图渐变不能随三角笼一起导出。")
                            }
                            try warp[layer.id]?.append(layer:layer, pose:pose, visible:alpha > 0.001)
                        } else if alpha > 0.001 {
                            guard layer.warpCage == nil else {
                                throw Problem.morph("「\(layer.name)」不是支持的独立三角笼图片或静态矢量画稿。请简化或关闭变形输出。")
                            }
                            if outlines[layer.id] == nil { outlines[layer.id] = try ContourLayerTake(layer) }
                            try outlines[layer.id]?.append(layer,pose:pose,opacity:alpha,index:sampleIndex,budget:&vertexBudget)
                        }
                    }
                    let m = alpha > 0.001 ? (pose.layerTransform[layer.id] ?? .identity) : .scale(0, 0)
                    layerMotion[layer.id, default: []].append(centre * m)
                }
                sampleIndex += 1
            }
        }
        for layer in art {
            if let contour = outlines.removeValue(forKey:layer.id) {
                warp[layer.id] = try contour.finish(count:samples,budget:&topologyBudget)
            }
        }
        if raster != nil && takes.count > 1 {
            // Artwork-only scenes need not have a skin. A bone clip on such
            // a stage must actually drive exported cards (e.g. Smart Bones);
            // never substitute a motionless placeholder for a missing rig.
            let cards = art.filter { opacity[$0.id]?.contains(where: { $0 > 0.001 }) == true }
            let hasRig = cards.contains { !$0.boundBoneIDs.isEmpty }
            var visible = Set<UUID>()
            for card in cards {
                var current: UUID? = card.id
                while let id = current, visible.insert(id).inserted { current = project.layer(id)?.parentID }
            }
            var start = takes[0].seconds.count
            for take in takes.dropFirst() {
                let end = start + take.seconds.count
                guard let clip = take.clip else { throw Problem.graph }
                let hasBone = hasRig && clip.bones.values.contains { !$0.isEmpty }
                let hasLayer = clip.layers.contains { visible.contains($0.key) && !$0.value.isEmpty }
                let drivesCards = hasBone || hasLayer || cards.contains { card in
                    if warp[card.id]?.moves(start..<end) == true { return true }
                    guard let m = layerMotion[card.id] else { return false }
                    return m[start..<end].contains { $0 != m[start] }
                }
                guard drivesCards else {
                    throw Problem.action("「\(clip.name)」没有可见目标或可输出的蒙皮，请检查绑定或改用骨架模式。")
                }
                start = end
            }
        }
        try writer.start(seconds:takes[0].seconds, fps:project.frameRate)
        for take in takes.dropFirst() {
            if let clip = take.clip { try builder?.appendTake(clip.name, seconds: take.seconds) }
        }
        // Group skins by their full motion across every take, not just the
        // mainline: two cards in sync there may diverge in an unplaced clip.
        let lengths = Dictionary(uniqueKeysWithValues: bones.map { ($0.id, $0.length) })
        var groups = [[AffineTransform]: Int](), approximated = 0
        func skin(for matrices: [AffineTransform]) throws -> Int {
            if let old = groups[matrices] { return old }
            guard groups.count < 128, (groups.count + 1) * bones.count <= 4096,
                  (groups.count + 1) * bones.count * samples <= 3_000_000 else { throw Problem.limits }
            let index = groups.count
            try writer.rig(index:index,root:matrices,bones:bones,motion:motion,rest:rest)
            groups[matrices] = index
            return index
        }
        var meshCount = 0, morphTargets = 0
        if let raster {
            let map = Dictionary(uniqueKeysWithValues: bones.enumerated().map { ($0.element.id, $0.offset) })
            for (order, layer) in art.enumerated() {
                try Task.checkCancellation()
                guard let alphas = opacity[layer.id], let maximum = alphas.max(), maximum > 0.001,
                      let matrices = layerMotion[layer.id] else { continue }
                // Materials are shared between takes. Preserve the original
                // mainline's nonzero peak; never brighten it for an unused clip.
                let mainPeak = alphas.prefix(takes[0].seconds.count).max() ?? 0
                let peak = mainPeak > 0.001 ? mainPeak : maximum
                if alphas.contains(where: { $0 > 0.001 && abs($0 - peak) > 0.001 }) ||
                    layer.effectSettings.animated || layer.hasSmartPaint ||
                    ((layer.hasPointKeys || layer.hasSmartShapes) && warp[layer.id]?.solids.isEmpty != false) ||
                    (layer.hasCurvers && (warp[layer.id] == nil || layer.kind == .vector)) ||
                    layer.maskLayerID != nil || (layer.blendMode != nil && layer.blendMode != .normal) {
                    approximated += 1
                }
                guard layer.effectSettings.padding.isFinite, abs(layer.effectSettings.padding) < 1e6,
                      layer.bounds.arrayForGLB.allSatisfy({ $0.isFinite && abs($0) < 1e7 }) else { throw Problem.transform }
                func texture() throws -> Texture {
                    let image = try raster(layer)
                    guard image.png.count >= 33, image.png.prefix(8) == Data([137,80,78,71,13,10,26,10]),
                          image.bounds.width > 0, image.bounds.height > 0 else { throw Problem.texture(layer.name) }
                    return image
                }
                if let deformation = warp[layer.id], let builder {
                    var png: Data?
                    if deformation.solids.isEmpty {
                        // Texture UVs and authored cage order are the native grid.
                        let image = try texture()
                        guard zip(image.bounds.arrayForGLB,layer.bounds.arrayForGLB).allSatisfy({ abs($0-$1) <= 1e-7 })
                        else { throw Problem.morph("「\(layer.name)」的贴图边界与网格不一致。") }
                        png = image.png
                    }
                    let packet = try deformation.pack(budget:&topologyBudget)
                    try builder.warpSurface(packet,name:layer.name,png:png,alpha:peak,
                                            depth:Float(order)*0.0001,transforms:matrices)
                    morphTargets += packet.deltas.count
                    meshCount += 1
                    continue
                }
                let image = try texture()
                let palette = Array(layer.boundBoneIDs.prefix(60))
                let grid = layer.meshSpec()
                let weighted = !palette.isEmpty
                let mesh = MeshBuilder.build(bounds: weighted ? grid.bounds : image.bounds,
                                             columns: weighted ? grid.columns : 1, rows: weighted ? grid.rows : 1,
                                             bones: palette, mode: layer.bindingMode, rest: rest,
                                             lengths: lengths, overrides: layer.weightOverrides)
                let skinID = weighted ? try skin(for:matrices) : nil
                try writer.surface(mesh,name:layer.name,png:image.png,alpha:peak,
                                   palette:palette.compactMap { map[$0] },depth:Float(order) * 0.0001,
                                   rig:skinID,transforms:matrices)
                meshCount += 1
            }
        } else {
            let skinID = try skin(for: Array(repeating: centre, count: samples))
            var guide = SkinMesh(vertices: [], indices: [])
            for (i, b) in bones.enumerated() {
                guard let transform = rest[b.id] else { throw Problem.graph }
                let n = UInt32(guide.vertices.count), length = max(1.0, abs(b.length)), width = min(13, length / 6)
                for p in [Vec2(0, 0), Vec2(length * 0.28, width), Vec2(length, 0), Vec2(length * 0.28, -width)] {
                    guide.vertices.append(SkinVertex(position: transform.apply(p), uv: .zero,
                                                     boneIndex: [i, 0, 0, 0], boneWeight: [1, 0, 0, 0]))
                }
                guide.indices += [n, n+1, n+2, n, n+2, n+3]
            }
            try writer.surface(guide,name:"Joint guides",png:nil,alpha:1,palette:Array(bones.indices),
                               depth:0,rig:skinID,transforms:[])
            meshCount += 1
        }
        guard meshCount > 0 else { throw Problem.empty }
        if withMorphs && morphTargets == 0 {
            throw Problem.morph("当前采样范围没有可见的三角笼或矢量形变；请检查变形关键帧或拨杆动作。")
        }
        let data = try writer.finish(fps: project.frameRate, seconds: project.duration)
        return Output(data: data, samples: samples, meshes: meshCount, skeletons: groups.count,
                      skippedParticles: raster == nil ? 0 : source.layers.filter { $0.kind == .particle }.count,
                      approximatedLayers: approximated, actionCount: takes.count - 1, morphTargets: morphTargets)
    }
}

private extension Rect {
    var arrayForGLB: [Double] { [minX, minY, maxX, maxY] }
}

private extension GLBExport {
    final class Builder: StageWriter {
        private struct Animation {
            let name: String
            let clock: Int
            let range: Range<Int>
            var channels = [Object]()
            var samplers = [Object]()
        }
        let includeActions: Bool
        let includeMorphs: Bool
        private var animations = [Animation]()
        private var starts = Set<Int>()
        private var channelCount = 0

        init(includeActions: Bool, includeMorphs: Bool) {
            self.includeActions = includeActions; self.includeMorphs = includeMorphs
        }

        func start(seconds:[Double],fps:Double) throws {
            try appendTake(includeActions ? "Mainline Action" : "Animuse", seconds: seconds)
        }
        func appendTake(_ name: String, seconds: [Double]) throws {
            let clock = try floats(seconds.map(Float.init),type:"SCALAR",size:1,bounds:true)
            let start = animations.last?.range.upperBound ?? 0
            starts.insert(start)
            animations.append(Animation(name: name, clock: clock, range: start..<(start + seconds.count)))
        }

        func rig(index:Int,root matrices:[AffineTransform],bones:[Bone],
                 motion:[UUID:[AffineTransform]],rest:[UUID:AffineTransform]) throws {
            let root = try movingNode("Stage \(index + 1)", matrices)
            roots.append(root)
            var indices = [UUID: Int](), joints = [Int](), inverse = [Float]()
            for b in bones {
                guard let track = motion[b.id], let bind = rest[b.id] else { throw Problem.graph }
                let joint = try movingNode(b.name, track)
                let parent = b.parentID.flatMap { indices[$0] } ?? root
                child(joint, of: parent)
                nodes[joint]["extras"] = ["lengthMetres": b.length / 200, "isHandle": b.isIKTarget]
                indices[b.id] = joint
                joints.append(joint)
                let m = bind.inverted
                inverse += [Float(m.a), -Float(m.b), 0, 0, -Float(m.c), Float(m.d), 0, 0,
                            0, 0, 1, 0, Float(m.tx / 200), -Float(m.ty / 200), 0, 1]
            }
            let bind = try floats(inverse, type: "MAT4", size: 16)
            skins.append(["name": "Armature \(index + 1)", "joints": joints,
                                 "skeleton": root, "inverseBindMatrices": bind])
        }

        func surface(_ mesh:SkinMesh,name:String,png:Data?,alpha:Double,palette:[Int],
                     depth:Float,rig:Int?,transforms:[AffineTransform]) throws {
            let material = try material(png:png,alpha:alpha)
            let token = try self.mesh(mesh,name:name,material:material,palette:palette,depth:depth)
            if let rig {
                roots.append(nodes.count)
                nodes.append(["name":name,"mesh":token,"skin":rig])
            } else {
                let node = try movingNode(name,transforms)
                nodes[node]["mesh"] = token
                roots.append(node)
            }
        }

        fileprivate func warpSurface(_ data: WarpTargets,name:String,png:Data?,
                                     alpha:Double,depth:Float,transforms:[AffineTransform]) throws {
            let meshID: Int
            if data.solids.isEmpty {
                let material = try material(png:png,alpha:alpha)
                meshID = try mesh(data.mesh,name:name,material:material,palette:[],depth:depth,targets:data.deltas)
            } else {
                let count = data.solids.count
                let parts = try data.solids.enumerated().map { i, solid -> Object in
                    let material = try material(png:nil,alpha:alpha,fill:solid.fill,opaque:count > 1)
                    let shape = SkinMesh(vertices:Array(data.mesh.vertices[solid.vertices]),indices:solid.indices)
                    let slice = (3*solid.vertices.lowerBound)..<(3*solid.vertices.upperBound)
                    // Opaque, sized offsets inside the layer's own depth slot:
                    // later paint slots win ordinary depth testing, not a
                    // consumer-specific alpha sort or equal-depth tie.
                    let z = depth + 0.0001 * (Float(i)/Float(count))
                    return try primitive(shape,material:material,palette:[],depth:z,
                                         targets:data.deltas.map { Array($0[slice]) })
                }
                meshID = appendMesh(name:name,parts:parts,targetCount:data.deltas.count)
            }
            let node = try movingNode(name,transforms)
            nodes[node]["mesh"] = meshID
            roots.append(node)
            guard !data.deltas.isEmpty else { return }
            // A scalar stream: frames times all targets, not a vector accessor.
            // Each named variant resets unrelated targets.
            try animationTrack(node:node,path:"weights",width:data.deltas.count,type:"SCALAR",
                               values:data.weights.flatMap { $0 })
        }

        typealias Object = [String: Any]
        var nodes = [Object](), roots = [Int](), skins = [Object](), meshes = [Object]()
        private var accessors = [Object](), views = [Object]()
        private var images = [Object](), textures = [Object](), materials = [Object]()
        private var bytes = Data()
        private var animatedValues = [Data: Int]()

        func child(_ id: Int, of parent: Int) {
            let existing = nodes[parent]["children"] as? [Int] ?? []
            nodes[parent]["children"] = existing + [id]
        }

        private func view(_ data: Data, _ target: Int? = nil) throws -> Int {
            while bytes.count % 4 != 0 { bytes.append(0) }
            guard !data.isEmpty, data.count <= 48 * 1024 * 1024 - bytes.count else { throw Problem.limits }
            var object: Object = ["buffer": 0, "byteOffset": bytes.count, "byteLength": data.count]
            if let target { object["target"] = target }
            bytes.append(data)
            views.append(object)
            return views.count - 1
        }

        func floats(_ values: [Float], type: String, size: Int, bounds: Bool = false,
                    vertex: Bool = false, reuse: Bool = false) throws -> Int {
            guard !values.isEmpty, values.count % size == 0, values.allSatisfy(\.isFinite) else { throw Problem.transform }
            // iOS arm64 and all supported test hosts are little endian. Encode the
            // integer bit patterns explicitly, including on any future big-endian host.
            let data = values.map { $0.bitPattern.littleEndian }.withUnsafeBytes { Data($0) }
            if reuse, let id = animatedValues[data], accessors[id]["type"] as? String == type { return id }
            var entry: Object = ["bufferView": try view(data, vertex ? 34962 : nil), "componentType": 5126,
                                 "count": values.count / size, "type": type]
            if bounds {
                var minimum = Array(values.prefix(size)), maximum = minimum
                for (i, x) in values.enumerated() {
                    minimum[i % size] = min(minimum[i % size], x)
                    maximum[i % size] = max(maximum[i % size], x)
                }
                entry["min"] = minimum
                entry["max"] = maximum
            }
            accessors.append(entry)
            if reuse { animatedValues[data] = accessors.count - 1 }
            return accessors.count - 1
        }

        private func shorts(_ values: [UInt16], joints: Bool) throws -> Int {
            let data = values.map(\.littleEndian).withUnsafeBytes { Data($0) }
            let entry: Object = ["bufferView": try view(data, joints ? 34962 : 34963), "componentType": 5123,
                                 "count": values.count / (joints ? 4 : 1), "type": joints ? "VEC4" : "SCALAR"]
            accessors.append(entry)
            return accessors.count - 1
        }

        private func animationTrack(node:Int,path:String,width:Int,type:String,values:[Float]) throws {
            let target: Object = ["node": node, "path": path]
            guard animations.last?.range.upperBound == values.count / width else { throw Problem.graph }
            for i in animations.indices {
                let range = animations[i].range
                channelCount += 1
                guard channelCount <= 40_000 else { throw Problem.limits }
                let data = Array(values[range.lowerBound * width ..< range.upperBound * width])
                let id = try floats(data, type:type, size:type == "SCALAR" ? 1 : width, reuse:true)
                let sampler = animations[i].samplers.count, clock = animations[i].clock
                animations[i].samplers.append(["input": clock, "output": id, "interpolation": "STEP"])
                animations[i].channels.append(["sampler": sampler, "target": target])
            }
        }

        func movingNode(_ name: String, _ frames: [AffineTransform]) throws -> Int {
            try Task.checkCancellation()
            let index = nodes.count
            var node: Object = ["name": name]
            var position = [Float](), scale = [Float](), rotation = [Float]()
            for (frame, m) in frames.enumerated() {
                // Recover proper rotation and signed scale, including reflected axes.
                let sx = m.scaleX, sy = m.scaleY
                let angle = sx > 1e-12 ? atan2(m.b, m.a) : atan2(-m.c, m.d)
                let dot = m.a * m.c + m.b * m.d
                guard m.array.allSatisfy(\.isFinite), abs(dot) <= 1e-7 * max(1, sx * sy) else { throw Problem.transform }
                var z = Float(-sin(angle / 2)), w = Float(cos(angle / 2))
                if !starts.contains(frame), let previous = rotation.last, previous * w + rotation[rotation.count - 2] * z < 0 { z = -z; w = -w }
                rotation += [0, 0, z, w]
                position += [Float(m.tx / 200), -Float(m.ty / 200), 0]
                scale += [Float(sx), Float(m.a * m.d - m.c * m.b < 0 ? -sy : sy), 1]
            }
            func track(_ key: String, _ values: [Float], _ n: Int) throws {
                guard !values.isEmpty, values.allSatisfy(\.isFinite) else { throw Problem.transform }
                node[key] = Array(values.prefix(n))
                // The reference pose in the file must remain invertible for tools
                // (e.g. Blender's armature importer) even if the scene starts on
                // an invisible angle. The STEP channel still carries true zero at t=0.
                if key == "scale", values[0] == 0 || values[1] == 0,
                   let first = stride(from: 0, to: values.count, by: n).first(where: {
                       values[$0] != 0 && values[$0 + 1] != 0
                   }) {
                    node[key] = Array(values[first..<(first + n)])
                }
                // All takes address the same animated channels. A constant
                // channel in take B must reset the last value left by take A.
                // Keep a clock even for a completely static keyed pose library.
                guard (includeActions && index == 0 && key == "translation") ||
                        values.indices.contains(where: { values[$0] != values[$0 % n] }) else { return }
                try animationTrack(node:index,path:key,width:n,type:n == 3 ? "VEC3" : "VEC4",values:values)
            }
            try track("translation", position, 3)
            try track("rotation", rotation, 4)
            try track("scale", scale, 3)
            nodes.append(node)
            return index
        }

        func material(png: Data?, alpha: Double, fill: HexColor.RGBA? = nil, opaque:Bool = false) throws -> Int {
            var pbr: Object = ["metallicFactor": 0, "roughnessFactor": 1]
            if let fill {
                // Hex is sRGB, glTF material factors are linear, straight alpha.
                func linear(_ s: Double) -> Double {
                    s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
                }
                pbr["baseColorFactor"] = [linear(fill.r), linear(fill.g), linear(fill.b), alpha * fill.a]
            } else if let png {
                let img = images.count
                images.append(["mimeType": "image/png", "bufferView": try view(png)])
                pbr["baseColorTexture"] = ["index": textures.count]
                pbr["baseColorFactor"] = [1.0, 1, 1, alpha]
                textures.append(["source": img, "sampler": 0])
            } else { pbr["baseColorFactor"] = [0.12, 0.65, 1.0, 1.0] }
            let extensions: Object = ["KHR_materials_unlit": Object()]
            materials.append(["pbrMetallicRoughness": pbr, "doubleSided": true,
                              "alphaMode": opaque || (png == nil && fill == nil) ? "OPAQUE" : "BLEND", "extensions": extensions])
            return materials.count - 1
        }

        func mesh(_ mesh: SkinMesh, name: String, material: Int, palette: [Int], depth: Float,
                  targets: [[Float]] = []) throws -> Int {
            let part = try primitive(mesh,material:material,palette:palette,depth:depth,targets:targets)
            return appendMesh(name:name,parts:[part],targetCount:targets.count)
        }

        private func primitive(_ mesh:SkinMesh,material:Int,palette:[Int],depth:Float,targets:[[Float]]) throws -> Object {
            var positions = [Float](), uvs = [Float](), weights = [Float](), joints = [UInt16]()
            for v in mesh.vertices {
                positions += [Float(v.position.x / 200), -Float(v.position.y / 200), depth]
                uvs += [Float(v.uv.x), Float(v.uv.y)]
                guard !palette.isEmpty else { continue }
                let sum = v.boneWeight.reduce(0, +)
                guard sum.isFinite, sum > 1e-9 else { throw Problem.weights }
                for (k, weight) in v.boneWeight.enumerated() {
                    guard weight >= 0, palette.indices.contains(v.boneIndex[k]) else { throw Problem.weights }
                    joints.append(weight > 0 ? UInt16(palette[v.boneIndex[k]]) : 0)
                    weights.append(Float(weight / sum))
                }
            }
            var attributes = ["POSITION": try floats(positions, type: "VEC3", size: 3, bounds: true, vertex: true)]
            if let paint = materials[material]["pbrMetallicRoughness"] as? Object, paint["baseColorTexture"] != nil {
                attributes["TEXCOORD_0"] = try floats(uvs, type: "VEC2", size: 2, vertex: true)
            }
            if !palette.isEmpty {
                attributes["JOINTS_0"] = try shorts(joints, joints: true)
                attributes["WEIGHTS_0"] = try floats(weights, type: "VEC4", size: 4, vertex: true)
            }
            guard mesh.indices.allSatisfy({ $0 < UInt16.max }) else { throw Problem.limits }
            let indices = try shorts(mesh.indices.map { UInt16($0) }, joints: false)
            var primitive: Object = ["attributes": attributes, "indices": indices, "material": material]
            if !targets.isEmpty {
                primitive["targets"] = try targets.map { delta -> [String:Int] in
                    guard delta.count == positions.count else { throw Problem.graph }
                    return ["POSITION": try floats(delta,type:"VEC3",size:3,bounds:true,vertex:true)]
                }
            }
            return primitive
        }

        private func appendMesh(name:String,parts:[Object],targetCount:Int) -> Int {
            var object: Object = ["name":name,"primitives":parts]
            if targetCount > 0 {
                object["weights"] = Array(repeating:0,count:targetCount)
                object["extras"] = ["targetNames":(1...targetCount).map { "Warp \($0)" }]
            }
            meshes.append(object)
            return meshes.count - 1
        }

        func finish(fps: Double, seconds: Double) throws -> Data {
            try Task.checkCancellation()
            let asset: Object = ["version": "2.0", "generator": "Animuse GLB"]
            let extras: Object = ["pixelsPerMetre": 200, "framesPerSecond": fps, "duration": seconds]
            let scene: Object = ["nodes": roots, "name": "Animuse", "extras": extras]
            var root: Object = ["asset": asset, "scene": 0, "scenes": [scene], "nodes": nodes,
                                "meshes": meshes, "materials": materials, "accessors": accessors,
                                "bufferViews": views, "buffers": [["byteLength": bytes.count]],
                                "extensionsUsed": ["KHR_materials_unlit"]]
            if !images.isEmpty {
                root["images"] = images
                root["textures"] = textures
                root["samplers"] = [["wrapS": 33071, "wrapT": 33071, "magFilter": 9729, "minFilter": 9729]]
            }
            if !skins.isEmpty { root["skins"] = skins }
            if channelCount > 0 {
                root["animations"] = animations.map { a -> Object in
                    ["name": a.name, "samplers": a.samplers, "channels": a.channels]
                }
            }
            var json = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
            while json.count % 4 != 0 { json.append(0x20) }
            while bytes.count % 4 != 0 { bytes.append(0) }
            guard json.count <= 8 * 1024 * 1024 else { throw Problem.limits }
            var file = Data()
            func word(_ value: Int) {
                var bits = UInt32(value).littleEndian
                withUnsafeBytes(of: &bits) { file.append(contentsOf: $0) }
            }
            word(0x46546c67); word(2); word(28 + json.count + bytes.count)
            word(json.count); word(0x4e4f534a); file.append(json)
            word(bytes.count); word(0x004e4942); file.append(bytes)
            return file
        }
    }
}
