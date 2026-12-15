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
    }
    enum Problem: LocalizedError {
        case empty, limits, graph, transform, texture(String), timing, weights, action(String)
        var errorDescription: String? {
            switch self {
            case .empty: return "没有可输出的骨骼或可见图层。请检查导出模式。"
            case .limits: return "工程超出引擎交付预算。请减少图层、分段或仅导出骨架。"
            case .graph: return "存在循环父级、重复标识或丢失的绑定。请先检查工程。"
            case .transform: return "变换包含无效值、奇异父骨或无法按 TRS 表示的斜切。请先简化非均匀缩放。"
            case .texture(let name): return "无法生成「\(name)」的贴图，请检查素材及图层尺寸。"
            case .timing: return "引擎交付支持 1–120 帧/秒、最多 7200 帧。请检查时长和帧率。"
            case .action(let reason): return "无法附带动作库：" + reason
            case .weights: return "权重或蒙皮索引不合法，无法安全导出。"
            }
        }
    }

    /// Passing nil makes a skinned guide rig without any artwork. Supplying a rasterizer
    /// makes a cutout stage, with the same weights and grid as the editor. Synchronous;
    /// callers should run on a worker. No project changes, file I/O or networking.
    static func encode(_ source: Project, includeActions: Bool = false,
                       raster: ((Layer) throws -> Texture)? = nil) throws -> Output {
        try write(source, raster:raster, to:Builder(includeActions: includeActions))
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
        let builder = writer as? Builder
        let takes = try takes(project, includeActions: builder?.includeActions == true, artwork: raster != nil)
        if raster == nil { project.layers.removeAll() }
        let samples = takes.reduce(0) { $0 + $1.seconds.count }
        guard art.count <= 256, samples * (art.count + bones.count) <= 500_000 else { throw Problem.limits }
        let centre = AffineTransform.translation(Vec2(-project.canvasWidth / 2, -project.canvasHeight / 2))
        var motion = [UUID: [AffineTransform]]()
        var layerMotion = [UUID: [AffineTransform]](), opacity = [UUID: [Double]]()
        var rest = [UUID: AffineTransform]()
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
                    opacity[layer.id, default: []].append(min(1, max(0, alpha)))
                    let m = alpha > 0.001 ? (pose.layerTransform[layer.id] ?? .identity) : .scale(0, 0)
                    layerMotion[layer.id, default: []].append(centre * m)
                }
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
        var meshCount = 0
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
                    layer.effectSettings.animated || layer.hasPointKeys || layer.hasSmartShapes || layer.hasSmartPaint || layer.hasCurvers || layer.maskLayerID != nil || (layer.blendMode != nil && layer.blendMode != .normal) {
                    approximated += 1
                }
                guard layer.effectSettings.padding.isFinite, abs(layer.effectSettings.padding) < 1e6,
                      layer.bounds.arrayForGLB.allSatisfy({ $0.isFinite && abs($0) < 1e7 }) else { throw Problem.transform }
                let image = try raster(layer)
                guard image.png.count >= 33, image.png.prefix(8) == Data([137,80,78,71,13,10,26,10]),
                      image.bounds.width > 0, image.bounds.height > 0 else { throw Problem.texture(layer.name) }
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
        let data = try writer.finish(fps: project.frameRate, seconds: project.duration)
        return Output(data: data, samples: samples, meshes: meshCount, skeletons: groups.count,
                      skippedParticles: raster == nil ? 0 : source.layers.filter { $0.kind == .particle }.count,
                      approximatedLayers: approximated, actionCount: takes.count - 1)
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
        private var animations = [Animation]()
        private var starts = Set<Int>()
        private var channelCount = 0

        init(includeActions: Bool) { self.includeActions = includeActions }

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
                let target: Object = ["node": index, "path": key]
                for i in animations.indices {
                    let range = animations[i].range
                    guard range.upperBound * n <= values.count else { throw Problem.graph }
                    channelCount += 1
                    guard channelCount <= 40_000 else { throw Problem.limits }
                    let data = Array(values[range.lowerBound * n ..< range.upperBound * n])
                    let id = try floats(data, type: n == 3 ? "VEC3" : "VEC4", size: n, reuse: true)
                    let sampler = animations[i].samplers.count, clock = animations[i].clock
                    animations[i].samplers.append(["input": clock, "output": id, "interpolation": "STEP"])
                    animations[i].channels.append(["sampler": sampler, "target": target])
                }
            }
            try track("translation", position, 3)
            try track("rotation", rotation, 4)
            try track("scale", scale, 3)
            nodes.append(node)
            return index
        }

        func material(png: Data?, alpha: Double) throws -> Int {
            var pbr: Object = ["metallicFactor": 0, "roughnessFactor": 1]
            if let png {
                let img = images.count
                images.append(["mimeType": "image/png", "bufferView": try view(png)])
                pbr["baseColorTexture"] = ["index": textures.count]
                pbr["baseColorFactor"] = [1.0, 1, 1, alpha]
                textures.append(["source": img, "sampler": 0])
            } else { pbr["baseColorFactor"] = [0.12, 0.65, 1.0, 1.0] }
            let extensions: Object = ["KHR_materials_unlit": Object()]
            materials.append(["pbrMetallicRoughness": pbr, "doubleSided": true,
                              "alphaMode": png == nil ? "OPAQUE" : "BLEND", "extensions": extensions])
            return materials.count - 1
        }

        func mesh(_ mesh: SkinMesh, name: String, material: Int, palette: [Int], depth: Float) throws -> Int {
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
            if !textures.isEmpty { attributes["TEXCOORD_0"] = try floats(uvs, type: "VEC2", size: 2, vertex: true) }
            if !palette.isEmpty {
                attributes["JOINTS_0"] = try shorts(joints, joints: true)
                attributes["WEIGHTS_0"] = try floats(weights, type: "VEC4", size: 4, vertex: true)
            }
            guard mesh.indices.allSatisfy({ $0 < UInt16.max }) else { throw Problem.limits }
            let indices = try shorts(mesh.indices.map { UInt16($0) }, joints: false)
            let primitive: Object = ["attributes": attributes, "indices": indices, "material": material]
            meshes.append(["name": name, "primitives": [primitive]])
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
