import Foundation
import CoreFoundation

/// Boundary between Moho's frame-zero setup / height-normalized, Y-up
/// coordinates and the editable Animuse timeline (seconds, pixels, Y-down).
final class MohoReader {
    typealias Obj = MohoExchange.Object
    typealias Problem = MohoExchange.Problem
    var project = Project()
    var notes = Set<String>()
    var center: Vec2 { Vec2(project.canvasWidth, project.canvasHeight) / 2 }
    var unit: Double { project.canvasHeight / 2 }
    var first = 1, last = 1
    var styles = [String: Obj]()
    var widthStyles = [UUID: SharedStyle]()
    // A locally overridden outline still points to its source style. Keep
    // that entry selectable even when the last linked user was detached.
    var overriddenWidths = Set<UUID>()
    var importedPaint = [String: PaintStyle]()
    var seen = Set<UUID>()
    var pathRequests = [UUID: Set<Int>]()
    var guideShapes = [UUID: [Int: Int]]()
    var pendingPaths = [UUID: (UUID, Int, Obj)]()
    var actionClips = [MohoActionID: ActionClip]()
    var actionOrder = [MohoActionID]()
    var actionNames = Set<String>()
    var dials = [MohoActionID: Dial]()
    var activeDials = Set<MohoActionID>()
    // Filled only by the original-preserving writer's private decode.
    var pointSources: [UUID:[[Int]]]?
    var pointsLeft = 10_000, edgesLeft = 30_000, samplesLeft = 1_000_000, keysLeft = MohoPreflight.documentReadKeyBudget
    var pointGeometry: [UUID:[GeometrySlot]]?

    func label(_ obj: Obj, _ fallback: String) -> String {
        let s = String((obj["name"] as? String ?? "").prefix(128))
            .components(separatedBy: .controlCharacters).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? fallback : s
    }

    func point(_ p: Vec2) -> Vec2 { center + Vec2(p.x, -p.y) * unit }
    func seconds(_ frame: Int) -> Double { project.frameClock.seconds(frame-first) }

    /// A per-layer physics object is frequently present with its default
    /// body properties even in non-physical projects. The enclosing world
    /// channel distinguishes source scenes that actually depend on it.
    static func declaresPhysicsWorld(_ value: Any?) -> Bool {
        if let channel = value as? Obj {
            if (channel["val"] as? [Bool])?.contains(true) == true { return true }
            // Physics authored on an action cannot be previewed locally.
            return (channel["actions"] as? [Obj])?.contains {
                ($0["val"] as? [Bool])?.contains(true) == true ||
                (($0["pose"] as? Obj)?["val"] as? [Bool])?.contains(true) == true
            } == true
        }
        return (value as? Bool) == true
    }

    /// Both read and source-preserving write must recognize exactly the
    /// same 1001-based rates, including their rounded UI spellings.
    static func fractionalClock(_ fps: Double) -> FrameClock? {
        FrameClock.presets.first {
            $0.denominator == 1001 && (abs($0.rate-fps) <= 1e-8 || Double($0.display) == fps)
        }
    }

    func read(_ doc: Obj, version: Int, name: String) throws -> MohoExchange.Draft {
        guard let data = doc["project_data"] as? Obj,
              let w = data["width"] as? Int, let h = data["height"] as? Int,
              let fps = data["fps"] as? Double, let start = data["start_frame"] as? Int,
              let end = data["end_frame"] as? Int, let layers = doc["layers"] as? [Obj] else { throw Problem.malformed }
        guard (1...8192).contains(w), (1...8192).contains(h), (1...120).contains(fps),
              (0...1_000_000).contains(start), (start...1_000_000).contains(end) else { throw Problem.limit }
        first = start; last = end
        project.name = label(["name": name], "Moho")
        project.canvasWidth = Double(w); project.canvasHeight = Double(h)
        // Accept the three canonical SMPTE fractions and their usual rounded
        // UI spellings. Never treat a rounded decimal as the physical clock.
        if let clock = Self.fractionalClock(fps) {
            try project.setFrameRate(numerator:clock.numerator,denominator:clock.denominator)
            if fps != clock.rate { notes.insert("帧率按 \(clock.label) fps 解读，保留帧号。") }
        } else {
            project.fps = Int(fps.rounded())
            if fps != Double(project.fps) { notes.insert("帧率已取整为 \(project.fps) fps，保留帧号。") }
        }
        project.duration = seconds(end+1)
        guard MohoPreflight.exchangeFrames(project) == end-start+1 else { throw Problem.limit }
        if version > 1045 { notes.insert("比已测样本更新的版本；只读取可识别字段。") }
        if let color = data["back_color"] as? Obj {
            project.backgroundHex = try Self.color(color, divisor: 255)
            project.transparentBackground = HexColor.parse(project.backgroundHex).a == 0
        }
        let styleRows = doc["styles"] as? [Obj] ?? []
        let uuids = styleRows.compactMap { ($0["uuid"] as? String).flatMap(UUID.init(uuidString:)) }
        let names = styleRows.compactMap { ($0["name"] as? String)?.lowercased() }
        let idCounts = Dictionary(grouping:uuids,by:{ $0 }).mapValues(\.count)
        let nameCounts = Dictionary(grouping:names,by:{ $0 }).mapValues(\.count)
        for style in styleRows {
            if let key = style["name"] as? String, !key.isEmpty { styles[key] = style }
            if let id = style["uuid"] as? String { styles[id] = style }
            if let width = Self.primaryWidthStyle(style,height:project.canvasHeight),
               idCounts[width.id] == 1, nameCounts[width.name.lowercased()] == 1, widthStyles.count < 256 {
                widthStyles[width.id] = width
            }
        }
        if let channels = doc["animated_values"] as? Obj { try camera(channels) }
        try collectGuides(layers, depth: 0)
        for layer in layers { _ = try append(layer, parent: nil, rig: [], depth: 0) }
        try restorePathLinks()
        let linkedWidths = overriddenWidths.union(project.layers.flatMap { ($0.art?.shapes ?? []).compactMap { $0.styleLinks?.width } })
        if !linkedWidths.isEmpty {
            project.styleLibrary = widthStyles.values.filter { linkedWidths.contains($0.id) }.sorted { $0.name < $1.name }
            notes.insert("UUID 描边宽度保留为共享样式，支持单独覆写线宽与恢复继承。")
        }
        guard !project.bones.isEmpty || project.layers.contains(where: { $0.art?.isEmpty == false }) else {
            throw Problem.empty
        }
        var comps = [LayerComp]()
        if !project.layers.isEmpty {
            for obj in doc["layercomps"] as? [Obj] ?? [] {
                guard comps.count < LayerComp.maxCount, let name = LayerComp.cleanName(label(obj, "组合")),
                      let ids = obj["layer_ids"] as? [String],
                      !comps.contains(where: { LayerComp.nameKey($0.name) == LayerComp.nameKey(name) }) else {
                    notes.insert("名称重复、无效或过多的图层组合已跳过。"); continue
                }
                let enabled = Set(ids.compactMap(UUID.init(uuidString:)))
                let flags = Dictionary(uniqueKeysWithValues: project.layers.map { ($0.id, enabled.contains($0.id)) })
                comps.append(LayerComp(id: UUID(), name: name, visibility: flags))
            }
        }
        if !comps.isEmpty { project.layerComps = comps }
        if !(data["soundtrack"] as? String ?? "").isEmpty { notes.insert("音轨为外部资源，未读取。") }
        try finishActions(doc)
        try ProjectFile.validate(project)
        return .init(project: project, version: version, notes: notes.sorted())
    }

    /// Numeric channels have a common representation. Resolve frame-zero
    /// rest values separately from visible keys; never treat action storage
    /// at large negative frame numbers as part of the main timeline.
    struct Series {
        var frames: [Int]
        var values: [Double]
        var step: Bool
        init(_ value: Any?, _ key: String? = nil, fallback: Double = 0,
             step: Bool = false, limit: Double = 120) throws {
            self.step = step
            guard let value else { frames = [0]; values = [fallback]; return }
            guard let raw = value as? Obj, let times = raw["when"] as? [Int], let data = raw["val"] as? [Any],
                  times.count == data.count, !times.isEmpty, times.count <= 16_384 else { throw Problem.malformed }
            frames = []; values = []
            for (t, obj) in zip(times, data) {
                guard t >= 0 else { continue }
                guard t <= 2_000_000, t > (frames.last ?? -1) else { throw Problem.malformed }
                let v: Double?
                if let key { v = (obj as? Obj)?[key] as? Double }
                else if step { v = (obj as? Bool).map { $0 ? 1 : 0 } }
                else { v = obj as? Double }
                guard let v, v.isFinite, abs(v) <= limit else { throw Problem.malformed }
                frames.append(t); values.append(v)
                if raw["mute"] as? Bool == true { break }
            }
            if frames.isEmpty { frames = [0]; values = [fallback] }
        }

        func at(_ frame: Int) -> Double {
            guard frame > frames[0] else { return values[0] }
            var a = 0, b = frames.count - 1
            if frame >= frames[b] { return values[b] }
            while b - a > 1 {
                let mid = (a + b) / 2
                if frame < frames[mid] { b = mid } else { a = mid }
            }
            if step { return values[a] }
            let u = Double(frame - frames[a]) / Double(frames[b] - frames[a])
            return values[a] + (values[b] - values[a]) * u
        }

        func addFrames(_ dest: inout Set<Int>, _ start: Int, _ end: Int) {
            guard frames.count > 1 else { return }
            for frame in frames where frame > start && frame <= end {
                dest.insert(frame)
                if step { dest.insert(frame - 1) }
            }
            if let tail = frames.last, tail > end { dest.insert(end) }
        }
    }

    func track(_ channels: [Series], neutral: Double = 0, value: (Int) -> Double) throws -> Track {
        var frames: Set<Int> = [first]
        for channel in channels { channel.addFrames(&frames, first, last) }
        let initial = value(first)
        guard initial.isFinite else { throw Problem.malformed }
        if frames.count == 1 && abs(initial - neutral) < 1e-9 { return Track(defaultValue: neutral) }
        keysLeft -= frames.count
        guard keysLeft >= 0 else { throw Problem.limit }
        if frames.count > 1 { notes.insert("保留主时间线关键值；曲线插值按线性近似，不包含循环与脚本。") }
        let keys = frames.sorted().map { Keyframe(time: seconds($0), value: value($0), easing: .linear) }
        return Track(defaultValue: neutral, keys: keys)
    }

    private func camera(_ channels: Obj) throws {
        let pos = channels["camera_track"]
        let x = try Series(pos, "x"), y = try Series(pos, "y"), z = try Series(pos, "z", fallback: 3.732051)
        let zoom = try Series(channels["camera_zoom"], fallback: 2)
        var camera = CameraAnimation()
        camera.x = try track([x], neutral: center.x) { center.x + unit * x.at($0) }
        camera.y = try track([y], neutral: center.y) { center.y - unit * y.at($0) }
        camera.useTrackCenter = !camera.x.isEmpty || !camera.y.isEmpty
        camera.zoom = try track([zoom, z], neutral: 1) {
            max(0.01, min(100, zoom.at($0) / 2 * 3.732051 / max(0.01, z.at($0))))
        }
        if !camera.isEmpty || (try? Series(channels["camera_roll"]).values.contains(where: { $0 != 0 })) == true ||
            (try? Series(channels["camera_pan_tilt"], "x").values.contains(where: { $0 != 0 })) == true ||
            (try? Series(channels["camera_pan_tilt"], "y").values.contains(where: { $0 != 0 })) == true {
            notes.insert("相机按平面位移和缩放近似，不还原摇移角度、景深或透视。")
        }
        project.camera = camera
        if let m = channels["timeline_markers"] as? Obj, let times = m["when"] as? [Int],
           let names = m["val"] as? [String] {
            guard times.count == names.count, names.count <= 4096 else { throw Problem.malformed }
            let markers = zip(times, names).compactMap { t, name -> Marker? in
                guard (first...last).contains(t), !name.isEmpty else { return nil }
                return Marker(time: seconds(t), name: String(name.prefix(256)))
            }
            if !markers.isEmpty { project.markers = markers }
        }
    }

    /// Moho has two different values: the layer's saved eye and its
    /// held native Bool channel. Neither should alter the opacity curve.
    struct VisibilityTape {
        let frames:[Int]
        let values:[Bool]

        init?(_ value:Any?) {
            guard let channel = value as? Obj, channel["type"] as? String == "Bool",
                  Set(channel.keys).isSubset(of:["type","ref","mute","when","val","interp"]),
                  MohoReader.styleFlag(channel["ref"],false), MohoReader.styleFlag(channel["mute"],false),
                  let when = channel["when"] as? [NSNumber], let val = channel["val"] as? [NSNumber],
                  let modes = channel["interp"] as? [Obj], (1...16384).contains(when.count),
                  when.count == val.count, val.count == modes.count,
                  when.allSatisfy({ CFGetTypeID($0) != CFBooleanGetTypeID() && $0 as? Int != nil }),
                  val.allSatisfy({ CFGetTypeID($0) == CFBooleanGetTypeID() }),
                  modes.allSatisfy({ k in
                      let mode = k["im"] as? NSNumber
                      return mode.map { CFGetTypeID($0) != CFBooleanGetTypeID() && [1,2].contains($0 as? Int ?? -1) } == true &&
                          Set(k.keys).isSubset(of:["im","v1","v2","in","h","s","t"])
                  })
            else { return nil }
            frames = when.map(\.intValue)
            values = val.map(\.boolValue)
            guard frames.first == 0, (frames.last ?? -1) <= 1_000_000,
                  zip(frames,frames.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
        }

        func visible(_ start:Int,_ end:Int,clock:FrameClock) -> TimelineBlock? {
            var gates = [TimelineBlock.Gate]()
            var preceding = true
            for (frame,value) in zip(frames,values) {
                if frame < start { preceding = value; continue }
                guard frame <= end else { break }
                if gates.isEmpty && frame > start && !preceding { gates.append(.init(time:0,shown:false)) }
                gates.append(.init(time:clock.seconds(frame-start),shown:value))
            }
            if gates.isEmpty && !preceding { gates.append(.init(time:0,shown:false)) }
            return TimelineBlock(gates:gates).optional
        }
    }

    private func animation(_ obj: Obj, independentVisibility:Bool) throws -> LayerAnimation {
        let xf = obj["transforms"] as? Obj ?? [:], effects = obj["layer_effects"] as? Obj ?? [:]
        let x = try Series(xf["translation"], "x"), y = try Series(xf["translation"], "y")
        let scaleX = try Series(xf["scale"], "x", fallback: 1, limit: 20)
        let scaleY = try Series(xf["scale"], "y", fallback: 1, limit: 20)
        let flipX = try Series(xf["flip_h"], step: true), flipY = try Series(xf["flip_v"], step: true)
        let angle = try Series(xf["rotation_z"], limit: 10_000)
        let alpha = try Series(effects["alpha"], fallback: 1)
        let visible = try Series(effects["visibility"], fallback: 1, step: true)
        var a = LayerAnimation()
        a.x = try track([x]) { x.at($0) * unit }
        a.y = try track([y]) { -y.at($0) * unit }
        a.scaleX = try track([scaleX, flipX], neutral: 1) { scaleX.at($0) * (flipX.at($0) == 0 ? 1 : -1) }
        a.scaleY = try track([scaleY, flipY], neutral: 1) { scaleY.at($0) * (flipY.at($0) == 0 ? 1 : -1) }
        a.rotation = try track([angle]) { -angle.at($0) * Angle.rad2deg }
        a.opacity = try track(independentVisibility ? [alpha] : [alpha,visible], neutral:1) {
            max(0,min(1,alpha.at($0))) * (independentVisibility ? 1 : visible.at($0))
        }
        if !independentVisibility && visible.values.contains(0) {
            notes.insert("未核实的显隐通道只作原有透明度近似，不作为可回写的显隐键。")
        }
        if (obj["blend_mode"] as? Int ?? 0) != 0 || (obj["masking"] as? Int ?? 0) != 0 ||
            (obj["timing_offset"] as? Int ?? 0) != 0 ||
            (try? Series(xf["translation"], "z").values.contains(where: { $0 != 0 })) == true ||
            (try? Series(xf["rotation_x"]).values.contains(where: { $0 != 0 })) == true ||
            (try? Series(xf["rotation_y"]).values.contains(where: { $0 != 0 })) == true {
            notes.insert("检测到遮罩、混合、时间偏移或空间变换；仅导入平面变换。")
        }
        return a
    }

    private func append(_ obj: Obj, parent: UUID?, rig: [UUID], depth: Int, switchChild: Bool = false) throws -> UUID? {
        guard depth < 32, project.layers.count < 1024 else { throw Problem.limit }
        if Self.declaresPhysicsWorld(obj["enable_physics"]) {
            notes.insert("源图层组启用了物理模拟；本地只预览可编辑关键帧，不模拟刚体、重力和碰撞。")
        }
        guard let type = obj["type"] as? String else { throw Problem.malformed }
        let kind: LayerKind
        switch type {
        case "MeshLayer": kind = .vector
        case "BoneLayer", "GroupLayer": kind = .group
        case "SwitchLayer": kind = .switchLayer
        default:
            if switchChild {
                // Do not shift all following indices or show another mouth on a missing frame.
                kind = .vector
                notes.insert("切换组中不支持的子层保留为同名空白画格，不读取外部素材。")
                break
            }
            notes.insert("已跳过不支持的图层类型：\(String(type.prefix(40)))。")
            return nil
        }
        let id = (obj["uuid"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
        guard seen.insert(id).inserted else { throw Problem.malformed }
        let pivot = obj["origin"] as? Obj ?? [:]
        let origin = Vec2(pivot["x"] as? Double ?? 0, pivot["y"] as? Double ?? 0)
        guard origin.length <= 120 else { throw Problem.malformed }
        let curve = (obj["layer_effects"] as? Obj)?["visibility"]
        // Named actions have their own clock. Validate only the main tape
        // here; layerActions checks the actions separately. Do not change
        // the stricter VisibilityTape gate used for source-file overlays.
        let candidate:VisibilityTape?
        if var base = curve as? Obj, base.removeValue(forKey:"actions") != nil {
            candidate = VisibilityTape(base)
        } else { candidate = VisibilityTape(curve) }
        let visibility = candidate.flatMap {
            $0.frames.count <= 1 || Self.styleFlag(obj["animated_layer_effects"],true) ? $0 : nil
        }
        var l = Layer(id: id, name: label(obj, "图层 \(project.layers.count + 1)"), kind: kind,
                      parentID: parent, order: project.layers.count, visible: obj["visible"] as? Bool ?? true,
                      pivot: point(origin), anim: try animation(obj,independentVisibility:visibility != nil))
        l.timelineBlock = visibility?.visible(first,last,clock:project.frameClock)
        if let block = l.timelineBlock {
            keysLeft -= block.gates.count
            guard keysLeft >= 0 else { throw Problem.limit }
        }
        readProduction(obj, into: &l)
        if let rawGuide = obj["follow_layer_uuid"] as? String, !rawGuide.isEmpty {
            if let guide = UUID(uuidString: rawGuide), let curve = obj["follow_curve"] as? Int, curve >= 0 {
                pendingPaths[id] = (guide, curve, obj)
            } else { notes.insert("路径引用缺少可用的导线标识，未关联。") }
        }
        var childRig = rig
        if type == "BoneLayer" || type == "SwitchLayer", let skeleton = obj["skeleton"] as? Obj,
           let bones = skeleton["bones"] as? [Obj], !bones.isEmpty { childRig = try addBones(bones) }
        if type == "MeshLayer" {
            guard let mesh = obj["mesh"] as? Obj else { throw Problem.malformed }
            let slots = try readPointRig(obj, mesh: mesh, into: &l, rig: childRig)
            try makeArt(mesh, layer: &l, rig: childRig.first, slots: slots)
        }
        if kind != .vector, let parentBone = obj["parent_bone"] as? Int, parentBone >= 0 {
            notes.insert("容器绑定到父骨的变换未还原，请复核切换组和组的位置。")
        }
        let index = project.layers.count
        project.layers.append(l)
        if kind != .vector {
            var children = [Int]()
            if obj["layers"] != nil, !(obj["layers"] is [Obj]) { throw Problem.malformed }
            for child in obj["layers"] as? [Obj] ?? [] {
                let next = project.layers.count
                if try append(child, parent: id, rig: childRig, depth: depth + 1, switchChild: kind == .switchLayer) != nil {
                    children.append(next)
                }
            }
            project.layers[index].childIDs = children.map { project.layers[$0].id }
            if kind == .switchLayer { try restoreSwitch(obj, at: index, children: children) }
        }
        try layerActions(obj, at: index, rig: childRig.first)
        return id
    }

    private func addBones(_ input: [Obj]) throws -> [UUID] {
        guard project.bones.count + input.count <= 512 else { throw Problem.limit }
        let ids = input.map { _ in UUID() }
        try registerDials(input, ids: ids)
        let parents = input.map { $0["parent"] as? Int ?? -1 }
        for i in input.indices {
            var visited = Set<Int>(), p = i
            while p != -1 {
                guard ids.indices.contains(p), visited.insert(p).inserted, visited.count <= 96 else { throw Problem.malformed }
                p = parents[p]
            }
            let obj = input[i], root = parents[i] == -1
            let x = try Series(obj["anim_pos"], "x"), y = try Series(obj["anim_pos"], "y")
            let angle = try Series(obj["anim_angle"], limit: 10_000)
            let scale = try Series(obj["anim_scale"], fallback: 1, limit: 20)
            guard let length = obj["length"] as? Double, (0...120).contains(length) else { throw Problem.malformed }
            let local = Vec2(x.at(0), -y.at(0)) * unit
            var b = Bone(id: ids[i], name: label(obj, "骨骼 \(i+1)"), parentID: root ? nil : ids[parents[i]],
                         head: root ? local + center : local, length: max(0.001, length * unit),
                         restAngle: -angle.at(0) * Angle.rad2deg)
            b.anim.x = try track([x]) { (x.at($0) - x.at(0)) * unit }
            b.anim.y = try track([y]) { -(y.at($0) - y.at(0)) * unit }
            b.anim.rotation = try track([angle]) { -(angle.at($0) - angle.at(0)) * Angle.rad2deg }
            b.anim.scaleX = try track([scale], neutral: 1) { scale.at($0) }
            try boneActions(obj, bone: &b, rig: ids.first)
            project.bones.append(b)
        }
        notes.insert("骨骼读入父子、静止姿势、平移、旋转和长度缩放；子骨位移近似，保留静态角度范围，不带 IK、动力学和其他约束。")
        return ids
    }
}
