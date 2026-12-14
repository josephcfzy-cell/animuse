import Foundation

/// Unlike the clean exchange writer, this mode starts from a freshly selected,
/// fingerprint-matched source. It is never exposed as an AI file operation.
/// Only values in reviewed, existing channels are spliced, not layer objects.
final class MohoOverlay {
    typealias Obj = MohoExchange.Object
    typealias Path = [String]
    enum Failure: LocalizedError {
        case mismatch, members, script, syntax, collision, unsupported, structure
        case dependency, budget, time, verification, invalidTrack, sharedPoint
        var errorDescription: String? {
            switch self {
            case .mismatch: return "与导入时的原件指纹不符。请重新选择当时使用的同一文件。"
            case .members: return "压缩包有其他资源文件，不能在保留模式下安全重建。"
            case .script: return "原工程含脚本字段，不能通过原件回写携带。未执行脚本。"
            case .syntax: return "工程结构不完整或缺少原生通道，无法准确定位修改。"
            case .collision: return "存在重复字段或重叠改动，已停止写回。"
            case .unsupported: return "还有不能回写的修改，例如画稿结构、约束、动作、音频或特效。请保留 Animuse 工程，未自动降级导出。"
            case .sharedPoint: return "原件中多个形状或闭合边共用同一锚点；请将对应节点设为同一种绑定后再回写。"
            case .structure: return "源图层、骨架、画布或时间范围已改变，无法逐项对应。"
            case .dependency: return "所改轨道有偏时、翻转、引用、静音、活动深度、物理模拟或其他依赖，不能安全回写。"
            case .budget: return "改动超过写回上限。请减少同时修改的轨道或帧数。"
            case .time: return "只接受源播放范围内的整帧键，不调整片长、帧率或第 0 帧。"
            case .verification: return "重新解码后与本地改动不符，未提供副本。"
            case .invalidTrack: return "修改含无效值、标签、修饰器或不支持的轨道。"
            }
        }
    }

    struct Receipt: Encodable, Equatable {
        let changes: [String]
        let originalJSONBytes, preservedJSONBytes, changedValues: Int
        let referenceFields, noteFields, sampledFrames: Int
        let verifiedInDesktopMoho = false
        var summary: String {
            let label = changes.isEmpty ? "没有改动，工程 JSON 原样保留" : "\(changes.count) 项改动，回读核对 \(sampledFrames) 个轨道帧"
            return "\(label)。保留原 JSON \(preservedJSONBytes) / \(originalJSONBytes) 字节，改写 \(changedValues) 个字段值。原件含 \(referenceFields) 个非空路径类字段、\(noteFields) 个非空制作备注或标签字段。"
        }
    }
    struct Preview {
        let output: MohoExchange.Output
        let receipt: Receipt
    }

    private let splice: MohoSplice
    private let p: Project
    private let start, end: Int
    private var changes = [String]()
    private var sampledFrames = 0
    private var sourceLayers = [UUID:(Obj,Path,Bool)]()
    private var sourceBones = [(Obj,Path,Bool)]()
    private var skeletons = [UUID:Range<Int>]()
    private var pointSources = [UUID:[[Int]]]()
    private var checks = [(Project) throws -> Void]()
    private let interp: Obj = ["im": 1, "v1": 0.1, "v2": 0.5, "in": 1, "h": 0, "s": false, "t": 0]
    private var unit: Double { p.canvasHeight / 2 }
    private var frameCount: Int { end-start+1 }

    private init(_ project: Project, _ json: Data, _ doc: Obj) throws {
        guard let settings = doc["project_data"] as? Obj, let a = settings["start_frame"] as? Int,
              let b = settings["end_frame"] as? Int, (1...1_000_000).contains(a), a <= b,
              let fps = settings["fps"] as? Double, project.isIntegerFrameRate, fps == Double(project.fps) else { throw Failure.time }
        p = project; start = a; end = b; splice = MohoSplice(json)
    }

    static func preview(_ project: Project, original url: URL) throws -> Preview {
        let bytes = try MohoExchange.readSource(url)
        guard let stamp = project.mohoOrigin, stamp.bytes == bytes.count,
              PortableMedia.fingerprint(bytes) == stamp else { throw Failure.mismatch }
        try ProjectFile.validate(project)
        let (json, doc, version) = try MohoExchange.prepared(bytes, overlay: true)
        let reader = MohoReader()
        reader.pointSources = [:]
        let base = try reader.read(doc, version: version, name: project.name).project
        let plan = try MohoOverlay(project, json, doc)
        plan.pointSources = reader.pointSources ?? [:]
        try plan.prepare(base, doc)
        let result = try plan.splice.finish()
        let archive = try MohoExchange.archive(result)
        var decoded = try MohoExchange.decode(archive, name: project.name)
        guard decoded.version == version, decoded.project.layers.map(\.id) == project.layers.map(\.id),
              decoded.project.bones.count == project.bones.count else { throw Failure.verification }
        for verify in plan.checks { try verify(decoded.project) }
        let r = Receipt(changes: plan.changes, originalJSONBytes: json.count,
                        preservedJSONBytes: plan.splice.retained, changedValues: plan.splice.count,
                        referenceFields: plan.splice.referenceFields, noteFields: plan.splice.noteFields,
                        sampledFrames: plan.sampledFrames)
        // Clean-writer omissions do not describe this path. Unknown source
        // content remains in the original representation, NOT the preview.
        decoded.notes.insert("保留模式：只改列明的主轨或属性，原动作和其他字段不重建。修改的连续轨按整帧取样，不保留原插值；缩略图不复制。预览仍仅显示本地可解读的部分。", at: 0)
        return Preview(output: .init(bytes: archive, preview: decoded), receipt: r)
    }

    private func collect(_ rows: [Obj], path: Path, unsafe: Bool = false, rig: Range<Int> = 0..<0) throws {
        guard path.count <= 64 else { throw Failure.budget }
        for (i, row) in rows.enumerated() {
            let here = path + [String(i)]
            let driven = unsafe || MohoReader.declaresPhysicsWorld(row["enable_physics"]) ||
                (row["timing_offset"] as? Int ?? 0) != 0 ||
                !(row["layer_ref_uuid"] as? String ?? "").isEmpty || !(row["layer_ref_path"] as? String ?? "").isEmpty
            guard let raw = row["uuid"] as? String, let id = UUID(uuidString: raw),
                  sourceLayers.updateValue((row,here,driven), forKey: id) == nil else { throw Failure.structure }
            let kind = row["type"] as? String
            var childRig = rig
            if kind == "MeshLayer" { skeletons[id] = rig }
            if kind == "BoneLayer" || kind == "SwitchLayer",
               let bones = (row["skeleton"] as? Obj)?["bones"] as? [Obj] {
                if !bones.isEmpty { childRig = sourceBones.count..<(sourceBones.count + bones.count) }
                for (j,b) in bones.enumerated() { sourceBones.append((b,here+["skeleton","bones",String(j)],driven)) }
            }
            if ["GroupLayer","BoneLayer","SwitchLayer"].contains(kind ?? ""), let children = row["layers"] as? [Obj] {
                try collect(children, path: here + ["layers"], unsafe: driven, rig:childRig)
            }
        }
    }

    /// Import creates local IDs for keys, bones, markers and clips. Remove
    /// only those random identities before a full comparison; all bindings,
    /// curves, constraints, point positions and action values still matter.
    private static let nilID = UUID(uuidString:"00000000-0000-0000-0000-000000000000")!
    private static func clean(_ t: Track) -> Track {
        var result = t
        for i in result.keys.indices { result.keys[i].id = nilID }
        return result
    }
    private static func clean(_ anim: LayerAnimation) -> LayerAnimation {
        var a = anim
        a.x = clean(a.x); a.y = clean(a.y); a.rotation = clean(a.rotation)
        a.scaleX = clean(a.scaleX); a.scaleY = clean(a.scaleY)
        a.opacity = clean(a.opacity); a.switchIndex = clean(a.switchIndex)
        return a
    }
    private static func clean(_ anim: BoneAnimation) -> BoneAnimation {
        var a = anim
        a.x = clean(a.x); a.y = clean(a.y); a.rotation = clean(a.rotation)
        a.scaleX = clean(a.scaleX); a.scaleY = clean(a.scaleY)
        return a
    }
    private func canonical(_ project: Project) throws -> Project {
        var a = project
        a.mohoOrigin = nil; a.name = ""
        let ids = Dictionary(uniqueKeysWithValues: zip(a.bones.map(\.id),p.bones.map(\.id)))
        func remap(_ id: UUID) throws -> UUID {
            guard let result = ids[id] else { throw Failure.structure }
            return result
        }
        for i in a.bones.indices {
            var b = a.bones[i]
            b.id = try remap(b.id)
            b.parentID = try b.parentID.map(remap)
            b.anim = Self.clean(b.anim)
            b.smartChannels = SmartChannelTrack.remap(b.smartChannels) { ids[$0] }
            a.bones[i] = b
        }
        for i in a.layers.indices {
            var l = a.layers[i]
            l.boundBoneIDs = try l.boundBoneIDs.map(remap)
            l.smartChannels = SmartChannelTrack.remap(l.smartChannels) { ids[$0] }
            l.smartShapes = try l.smartShapes?.map { orig in
                var v = orig; v.driver = try remap(orig.driver); return v
            }
            if var points = l.pointAnimation {
                points.keys = points.keys.map { key in
                    var k = VectorPointKey(id: Self.nilID, time: key.time, positions: key.positions, easing: key.easing, hold: key.hold)
                    k.curveWindow = key.curveWindow
                    return k
                }
                l.pointAnimation = points
            }
            if var follow = l.pathFollow { follow.progress = Self.clean(follow.progress); l.pathFollow = follow }
            l.anim = Self.clean(l.anim)
            a.layers[i] = l
        }
        a.camera.x = Self.clean(a.camera.x); a.camera.y = Self.clean(a.camera.y); a.camera.zoom = Self.clean(a.camera.zoom)
        a.layerComps = a.layerComps?.map { LayerComp(id:Self.nilID,name:$0.name,visibility:$0.visibility) }
        a.markers = a.markers?.map { var m = $0; m.id = Self.nilID; return m }
        a.actions = try a.actions?.map { item in
            var copy = item; copy.id = Self.nilID
            copy.layers = item.layers.mapValues(Self.clean)
            copy.bones = Dictionary(uniqueKeysWithValues: try item.bones.map { (try remap($0.key), Self.clean($0.value)) })
            return copy
        }.sorted { $0.name < $1.name }
        return a
    }

    private func prepare(_ base: Project, _ doc: Obj) throws {
        guard base.canvasWidth == p.canvasWidth, base.canvasHeight == p.canvasHeight,
              base.fps == p.fps, base.duration == p.duration, base.layers.map(\.id) == p.layers.map(\.id),
              base.bones.count == p.bones.count, let rows = doc["layers"] as? [Obj] else { throw Failure.structure }
        try collect(rows, path: ["layers"])
        guard sourceBones.count == p.bones.count else { throw Failure.structure }
        var before = try canonical(base)
        let after = try canonical(p)
        if before.backgroundHex != after.backgroundHex || before.transparentBackground != after.transparentBackground {
            guard let settings = doc["project_data"] as? Obj, let raw = settings["back_color"] as? Obj,
                  after.backgroundGradient == nil, after.backgroundHex.hasPrefix("#"),
                  [7,9].contains(after.backgroundHex.utf8.count),
                  after.backgroundHex.dropFirst().allSatisfy({ $0.isHexDigit }) else { throw Failure.unsupported }
            let rgba = HexColor.parse(after.backgroundHex)
            let alpha = after.transparentBackground ? 0.0 : rgba.a
            guard after.transparentBackground == (alpha == 0) else { throw Failure.unsupported }
            let canonicalHex = HexColor.format(r:rgba.r,g:rgba.g,b:rgba.b,a:alpha)
            // Only touch changed scalar leaves. Preserve unknown sibling fields.
            let channels = [("r",rgba.r),("g",rgba.g),("b",rgba.b),("a",alpha)]
            for (name,value) in channels {
                let new = Int((value*255).rounded())
                guard let old = raw[name] as? Int, (0...255).contains(old) else { throw Failure.syntax }
                if new != old { try splice.replace(["project_data","back_color",name],new) }
            }
            before.backgroundHex = after.backgroundHex
            before.transparentBackground = after.transparentBackground
            changes.append("工程 · 画布底色 " + canonicalHex)
            checks.append { copy in
                guard copy.backgroundHex == canonicalHex, copy.transparentBackground == (alpha == 0)
                else { throw Failure.verification }
            }
        }
        for i in before.layers.indices where before.layers[i] != after.layers[i] {
            try layer(i, old: &before.layers[i], new: after.layers[i])
        }
        for i in before.bones.indices where before.bones[i] != after.bones[i] {
            try bone(i, old: &before.bones[i], new: after.bones[i])
        }
        if before.camera != after.camera { try camera(&before.camera, after.camera, doc["animated_values"] as? Obj ?? [:]) }
        if before.markers != after.markers {
            try markers(after.markersList, doc["animated_values"] as? Obj ?? [:])
            before.markers = after.markers
        }
        guard before == after else { throw Failure.unsupported }
    }

    private func replace(_ channel: Any?, kind: String, path: Path, frames: [Int], values: [Any]) throws {
        guard let c = channel as? Obj, c["type"] as? String == kind,
              c["ref"] as? Bool != true, c["mute"] as? Bool != true,
              let when = c["when"] as? [Int], let val = c["val"] as? [Any],
              let interpolation = c["interp"] as? [Obj], interpolation.count == when.count,
              when.count == val.count, zip(when,when.dropFirst()).allSatisfy({ $0 < $1 }),
              frames.count == values.count else { throw Failure.dependency }
        let pre = when.indices.filter { when[$0] < start }
        let post = when.indices.filter { when[$0] > end }
        let merged = pre.map { when[$0] } + frames + post.map { when[$0] }
        guard !merged.isEmpty, merged.count <= 16384 else { throw Failure.budget }
        try splice.replace(path+["when"],merged)
        try splice.replace(path+["val"],pre.map { val[$0] } + values + post.map { val[$0] })
        try splice.replace(path+["interp"],pre.map { interpolation[$0] } +
                           Array(repeating: interp, count:frames.count) + post.map { interpolation[$0] })
    }

    private func reserve(_ count: Int) throws {
        sampledFrames += count
        guard sampledFrames <= 64_000 else { throw Failure.budget }
    }

    private func verify(_ tracks: [Track], against read: [Track], count: Int, fps: Int) throws {
        guard read.count == tracks.count else { throw Failure.verification }
        for (t,r) in zip(tracks,read) {
            for f in 0..<count {
                let time = Double(f)/Double(fps)
                guard abs(t.value(at: time) - r.value(at: time)) <= 1e-6 else { throw Failure.verification }
            }
        }
    }

    private func sample(_ tracks: [Track], into channel: Any?, kind: String, path: Path, label: String,
                        read: @escaping (Project) -> [Track], value: (Double) throws -> Any) throws {
        try reserve(frameCount)
        for track in tracks {
            guard track.modifier == nil, track.muted != true, !track.isDiscrete, track.keys.count <= 16_384,
                  track.defaultValue.isFinite else { throw Failure.invalidTrack }
            var last = -1.0
            for key in track.keys {
                let slot = key.time * Double(p.fps)
                guard key.value.isFinite, key.editorialLabel == nil else { throw Failure.invalidTrack }
                guard slot.isFinite, slot >= 0, slot.rounded() < Double(frameCount), abs(slot.rounded()-slot) <= 1e-6,
                      slot > last else { throw Failure.time }
                last = slot
            }
        }
        let values = try (0..<frameCount).map { try value(Double($0)/Double(p.fps)) }
        try replace(channel,kind:kind,path:path,frames:Array(start...end),values:values)
        changes.append("\(label) · \(frameCount) 帧")
        let count = frameCount, fps = p.fps
        checks.append { [weak self] copy in
            guard let self else { throw Failure.verification }
            try self.verify(tracks, against: read(copy), count: count, fps: fps)
        }
    }

    private func fixedZ(_ input: Any?) throws -> Double {
        guard let c = input as? Obj, let vals = c["val"] as? [Obj], let z = vals.first?["z"] as? Double,
              z.isFinite, vals.allSatisfy({ $0["z"] as? Double == z }) else { throw Failure.dependency }
        return z
    }

    private func safeChannel(_ obj: Any?, _ expected: Bool) -> Bool {
        guard let obj else { return true }
        guard let raw = obj as? Obj, let vals = raw["val"] as? [Bool] else { return false }
        return !vals.isEmpty && vals.allSatisfy { $0 == expected }
    }

    private func layer(_ i: Int, old: inout Layer, new: Layer) throws {
        guard let (raw,path,driven) = sourceLayers[new.id] else { throw Failure.structure }
        guard !driven else { throw Failure.dependency }
        let xf = raw["transforms"] as? Obj ?? [:], fx = raw["layer_effects"] as? Obj ?? [:]
        let prefix = "图层 \(i+1) · ", a = old.anim, b = new.anim, scale = unit
        if old.visible != new.visible {
            try splice.replace(path+["visible"],new.visible)
            changes.append(prefix+"显隐")
            checks.append { guard $0.layers[i].visible == new.visible else { throw Failure.verification } }
            old.visible = new.visible
        }
        if old.name != new.name {
            guard p.layer(new.parentID)?.kind != .switchLayer, MohoSwitch.validName(new.name) else { throw Failure.dependency }
            try splice.replace(path+["name"],new.name)
            changes.append(prefix+"名称")
            checks.append { guard $0.layers[i].name == new.name else { throw Failure.verification } }
            old.name = new.name
        }
        if old.production != new.production {
            guard old.production?.color == new.production?.color,
                  new.production?.tags.allSatisfy({ !$0.contains(",") }) != false else { throw Failure.unsupported }
            if old.production?.note != new.production?.note {
                try splice.replace(path+["layer_user_comments"],new.production?.note ?? "")
            }
            if old.production?.tags != new.production?.tags {
                try splice.replace(path+["layer_user_tags"],new.production?.tags.joined(separator:", ") ?? "")
            }
            changes.append(prefix+"制作注释或标签")
            checks.append { guard $0.layers[i].production == new.production else { throw Failure.verification } }
            old.production = new.production
        }
        if a.x != b.x || a.y != b.y {
            let z = try fixedZ(xf["translation"])
            try sample([b.x,b.y],into:xf["translation"],kind:"Vec3",path:path+["transforms","translation"],
                       label:prefix+"位置 XY",read:{ [$0.layers[i].anim.x,$0.layers[i].anim.y] }) { t in
                ["x":b.x.value(at:t)/scale,"y":-b.y.value(at:t)/scale,"z":z]
            }
        }
        if a.scaleX != b.scaleX || a.scaleY != b.scaleY {
            guard safeChannel(xf["flip_h"],false),safeChannel(xf["flip_v"],false) else { throw Failure.dependency }
            let z = try fixedZ(xf["scale"])
            try sample([b.scaleX,b.scaleY],into:xf["scale"],kind:"Vec3",path:path+["transforms","scale"],
                       label:prefix+"缩放 XY",read:{ [$0.layers[i].anim.scaleX,$0.layers[i].anim.scaleY] }) { t in
                ["x":b.scaleX.value(at:t),"y":b.scaleY.value(at:t),"z":z]
            }
        }
        if a.rotation != b.rotation {
            try sample([b.rotation],into:xf["rotation_z"],kind:"Val",path:path+["transforms","rotation_z"],
                       label:prefix+"平面旋转",read:{ [$0.layers[i].anim.rotation] }) { -b.rotation.value(at:$0)*Angle.deg2rad }
        }
        if a.opacity != b.opacity {
            guard safeChannel(fx["visibility"],true) else { throw Failure.dependency }
            if raw["animated_layer_effects"] as? Bool != true { try splice.replace(path+["animated_layer_effects"],true) }
            try sample([b.opacity],into:fx["alpha"],kind:"Val",path:path+["layer_effects","alpha"],
                       label:prefix+"透明度",read:{ [$0.layers[i].anim.opacity] }) { b.opacity.value(at:$0) }
        }
        if a.switchIndex != b.switchIndex {
            guard new.kind == .switchLayer, (raw["switch_data"] as? String ?? "").isEmpty,
                  raw["switch_interpolation"] as? Bool != true,
                  b.switchIndex.keys.allSatisfy({ $0.editorialLabel == nil }) else { throw Failure.dependency }
            let names = new.childIDs.compactMap { p.layer($0)?.name }
            guard (raw["layers"] as? [Obj])?.compactMap({ $0["name"] as? String }) == names else { throw Failure.structure }
            _ = try MohoSwitch.index(names)
            let rows = try MohoSwitch.entries(b.switchIndex,names:names,fps:p.fps,end:frameCount,exact:true).rows
            try reserve(frameCount)
            try replace(raw["switch_keys"],kind:"String",path:path+["switch_keys"],
                        frames:rows.map { $0.frame+start-1 },values:rows.map(\.name))
            let count = frameCount, fps = p.fps
            checks.append { [weak self] copy in
                guard let self else { throw Failure.verification }
                try self.verify([b.switchIndex],against:[copy.layers[i].anim.switchIndex],count:count,fps:fps)
            }
            changes.append(prefix+"切换曝光 · \(rows.count) 键")
        }
        old.anim = b
        if var fa = old.pathFollow, let fb = new.pathFollow, fa.progress != fb.progress {
            try sample([fb.progress],into:xf["following"],kind:"Val",path:path+["transforms","following"],
                       label:prefix+"跟随进度",read:{ $0.layers[i].pathFollow.map { [$0.progress] } ?? [] }) {
                fb.progress.value(at:$0)
            }
            fa.progress = fb.progress; old.pathFollow = fa
        }
        if old.boundBoneIDs != new.boundBoneIDs || old.flexibleBoneCount != new.flexibleBoneCount ||
            old.art?.shapes.map(\.pointRig) != new.art?.shapes.map(\.pointRig) {
            try binding(i,old:&old,new:new,raw:raw,path:path)
        }
        if old.art != new.art { try colors(i, old:&old, new:new, raw:raw, path:path) }
    }

    /// Never serialise a replacement mesh for a binding change. Restrict
    /// the splice to existing parent integers and the named subset string.
    private func binding(_ i: Int, old: inout Layer, new: Layer, raw: Obj, path: Path) throws {
        guard raw["type"] as? String == "MeshLayer", let mesh = raw["mesh"] as? Obj,
              let points = mesh["points"] as? [Obj], raw["parent_bone"] as? Int == -1,
              let subset = raw["flexi_bone_subset"] as? String, subset.utf8.count <= 4096,
              let scope = skeletons[new.id], !scope.isEmpty, let refs = pointSources[new.id],
              var art = old.art, let target = new.art, art.shapes.count == target.shapes.count,
              zip(art.shapes,target.shapes).allSatisfy({ $0.commands == $1.commands })
        else { throw Failure.structure }
        let before = try MohoBindingMap(layer:old,project:p,scope:scope,refs:refs)
        let after = try MohoBindingMap(layer:new,project:p,scope:scope,refs:refs)
        // A malformed or unsupported original may have displayed a safe
        // static fallback. Never turn that fallback into a new binding.
        var changed = 0
        for id in before.parents.keys.sorted() {
            guard points.indices.contains(id), let number = points[id]["parent"] as? NSNumber,
                  !["c","B","f","d"].contains(String(cString:number.objCType)),
                  let value = number as? Int, value == before.parents[id], let parent = after.parents[id]
            else { throw Failure.dependency }
            if value != parent {
                try splice.replace(path+["mesh","points",String(id),"parent"],parent)
                changed += 1
            }
        }
        if !subset.isEmpty {
            guard subset == before.flexible.map(String.init).joined(separator:"|") else { throw Failure.dependency }
        } else if !before.flexible.isEmpty && before.flexible != Array(0..<scope.count) {
            throw Failure.dependency
        }
        let subsetChanged = before.flexible != after.flexible
        if subsetChanged {
            // Hidden guide points could also inherit the new subset. Refuse
            // unless every source anchor participates in the local mapping.
            guard before.parents.count == points.count else { throw Failure.dependency }
            try splice.replace(path+["flexi_bone_subset"],after.flexible.map(String.init).joined(separator:"|"))
        }
        guard changed > 0 || subsetChanged else { throw Failure.unsupported }
        for j in art.shapes.indices { art.shapes[j].pointRig = target.shapes[j].pointRig }
        old.boundBoneIDs = new.boundBoneIDs
        old.art = art
        old.flexibleBoneCount = new.flexibleBoneCount
        changes.append("图层 \(i+1) · 逐点绑定 \(changed) 处" + (subsetChanged ? " · 柔性骨组 \(after.flexible.count) 根" : ""))
        checks.append { copy in
            let actual = try MohoBindingMap(layer:copy.layers[i],project:copy,scope:scope,refs:refs)
            guard actual == after else { throw Failure.verification }
        }
    }

    /// Change only named style values of a matching original shape. A local
    /// static outline can be safely replaced without rebuilding the native
    /// points, fill, inherited styles or action channels.
    private func colors(_ i: Int, old: inout Layer, new: Layer, raw: Obj, path: Path) throws {
        guard let mesh = raw["mesh"] as? Obj, let shapes = mesh["shapes"] as? [Obj],
              var art = old.art, let target = new.art, art.shapes.count == shapes.count,
              art.shapes.count == target.shapes.count else { throw Failure.unsupported }
        var changedWidth = false
        for j in shapes.indices where art.shapes[j] != target.shapes[j] {
            var before = art.shapes[j]
            let after = target.shapes[j]
            guard let style = shapes[j]["style"] as? Obj else { throw Failure.unsupported }
            let changedFill = before.fillHex != after.fillHex || before.gradient != after.gradient || before.paintStyle != after.paintStyle
            if before.strokeHex != after.strokeHex || before.strokeWidth != after.strokeWidth {
                try outline(i, j, prior: before, next: after, raw: shapes[j], style: style, path: path)
                changedWidth = changedWidth || before.strokeWidth != after.strokeWidth
                before.strokeHex = after.strokeHex
                before.strokeWidth = after.strokeWidth
            }
            if changedFill {
                guard shapes[j]["has_fill"] as? Bool == true,
                      style["define_fill_color"] as? Bool == true,
                      before.gradient == nil || MohoPreflight.isSolidPaint(before),
                      after.gradient == nil || MohoPreflight.isSolidPaint(after),
                      (before.paintStyle?.name ?? "").isEmpty, (after.paintStyle?.name ?? "").isEmpty,
                      before.opacity == 1, after.opacity == 1 else { throw Failure.unsupported }
                before.fillHex = after.fillHex
                before.gradient = after.gradient
                before.paintStyle = after.paintStyle
            }
            guard before == after else { throw Failure.unsupported }
            if !changedFill {
                art.shapes[j] = after
                continue
            }
            let keys = after.paintStyle?.keys ?? []
            guard keys.count <= 510 else { throw Failure.budget }
            let fps = p.fps
            var slots = Set([0])
            for k in keys {
                let f = k.time * Double(fps)
                guard f.isFinite, abs(f.rounded()-f) < 1e-6, f >= 0, f.rounded() < Double(frameCount) else { throw Failure.time }
                slots.insert(Int(f.rounded()))
            }
            let offsets = slots.sorted()
            let base = after.gradient?.fromHex ?? after.fillHex
            func color(_ s: VectorShape, _ t: Double) -> String {
                s.paintStyle?.sample(at:t).fromHex ?? s.gradient?.fromHex ?? s.fillHex
            }
            let values: [Obj] = try offsets.map { f in
                let hex = color(after,Double(f)/Double(fps))
                guard [7,9].contains(hex.utf8.count), hex.first == "#", hex.dropFirst().allSatisfy({ $0.isHexDigit })
                else { throw Failure.invalidTrack }
                let c = HexColor.parse(hex)
                return ["r":c.r,"g":c.g,"b":c.b,"a":c.a]
            }
            // Do not change setup paint if its meaning is separate from frame 1.
            if after.gradient != nil, let original = art.shapes[j].gradient, original.fromHex != base {
                throw Failure.unsupported
            }
            try replace(style["fill_color"],kind:"Color",path:path+["mesh","shapes",String(j),"style","fill_color"],
                        frames:offsets.map { start+$0 },values:values)
            try reserve(frameCount)
            let count = frameCount
            checks.append { copy in
                guard let shapes = copy.layers[i].art?.shapes, shapes.indices.contains(j) else { throw Failure.verification }
                for f in 0..<count {
                    let t = Double(f)/Double(fps)
                    guard HexColor.parse(color(after,t)) == HexColor.parse(color(shapes[j],t)) else { throw Failure.verification }
                }
            }
            changes.append("图层 \(i+1) · 形状 \(j+1) 填色 · \(offsets.count) 键")
            art.shapes[j] = after
        }
        if changedWidth {
            guard target.bounds == VectorArt.computeBounds(target.shapes),
                  new.bounds == target.bounds, old.bounds == art.bounds else { throw Failure.unsupported }
            art.bounds = target.bounds
            old.bounds = target.bounds
        } else {
            guard art.bounds == target.bounds else { throw Failure.unsupported }
        }
        old.art = art
    }

    private func outline(_ i: Int, _ j: Int, prior: VectorShape, next: VectorShape,
                         raw: Obj, style: Obj, path: Path) throws {
        guard let color = next.strokeHex, let rgba = VectorOutlineEdit.rgba(color),
              let hasOutline = raw["has_outline"] as? Bool,
              next.strokeWidth > 0, next.strokeWidth <= min(512, 2 * p.canvasHeight),
              next.opacity == 1,
              style["define_line_width"] as? Bool == true, style["define_line_col"] as? Bool == true,
              let channel = style["line_color"] as? Obj, channel["type"] as? String == "Color",
              channel["ref"] as? Bool != true, channel["mute"] as? Bool != true,
              channel["actions"] == nil, channel["when"] as? [Int] == [0],
              let values = channel["val"] as? [Obj], values.count == 1,
              ["r","g","b","a"].allSatisfy({ values[0][$0] is Double }) else { throw Failure.dependency }
        let shapePath = path+["mesh","shapes",String(j)]
        let key = shapePath+["style"]
        if !hasOutline { try splice.replace(shapePath+["has_outline"],true) }
        if prior.strokeWidth != next.strokeWidth {
            try splice.replace(key+["line_width"],next.strokeWidth/p.canvasHeight)
        }
        if prior.strokeHex != color || !hasOutline {
            for (component,value) in [("r",rgba.r),("g",rgba.g),("b",rgba.b),("a",rgba.a)] {
                try splice.replace(key+["line_color","val","0",component],value)
            }
        }
        changes.append("图层 \(i+1) · 形状 \(j+1) 原生静态描边色、宽")
        checks.append { copy in
            guard let shapes = copy.layers[i].art?.shapes, shapes.indices.contains(j),
                  let read = shapes[j].strokeHex, VectorOutlineEdit.rgba(read) == rgba,
                  abs(shapes[j].strokeWidth-next.strokeWidth) <= 1e-6 else { throw Failure.verification }
        }
    }

    private func bone(_ i: Int, old: inout Bone, new: Bone) throws {
        let (raw,path,driven) = sourceBones[i]
        guard !driven else { throw Failure.dependency }
        let prefix = "骨骼 \(i+1) · ", a = old.anim, b = new.anim
        let scale = unit
        if a.x != b.x || a.y != b.y {
            let head = old.head - (old.parentID == nil ? Vec2(p.canvasWidth/2,scale) : .zero)
            try sample([b.x,b.y],into:raw["anim_pos"],kind:"Vec2",path:path+["anim_pos"],
                       label:prefix+"位置 XY",read:{ [$0.bones[i].anim.x,$0.bones[i].anim.y] }) { t in
                ["x":(head.x + b.x.value(at:t))/scale,"y":-(head.y + b.y.value(at:t))/scale]
            }
        }
        if a.rotation != b.rotation {
            let rest = old.restAngle
            try sample([b.rotation],into:raw["anim_angle"],kind:"Val",path:path+["anim_angle"],
                       label:prefix+"旋转",read:{ [$0.bones[i].anim.rotation] }) {
                -(rest + b.rotation.value(at:$0))*Angle.deg2rad
            }
        }
        if a.scaleX != b.scaleX {
            try sample([b.scaleX],into:raw["anim_scale"],kind:"Val",path:path+["anim_scale"],
                       label:prefix+"骨长倍率",read:{ [$0.bones[i].anim.scaleX] }) { b.scaleX.value(at:$0) }
        }
        guard a.scaleY == b.scaleY else { throw Failure.unsupported }
        old.anim = b
    }

    private func camera(_ a: inout CameraAnimation, _ b: CameraAnimation, _ raw: Obj) throws {
        let base = ["animated_values"], s = unit, c = Vec2(p.canvasWidth/2,unit)
        if a.x != b.x || a.y != b.y || a.useTrackCenter != b.useTrackCenter {
            let z = try fixedZ(raw["camera_track"])
            guard b.useTrackCenter || (b.x.isEmpty && b.y.isEmpty) else { throw Failure.dependency }
            try sample([b.x,b.y],into:raw["camera_track"],kind:"Vec3",path:base+["camera_track"],
                       label:"摄影机 · 位置 XY",read:{ [$0.camera.x,$0.camera.y] }) { t in
                ["x":(b.x.value(at:t)-c.x)/s,"y":-(b.y.value(at:t)-c.y)/s,"z":z]
            }
            a.x = b.x; a.y = b.y; a.useTrackCenter = b.useTrackCenter
        }
        if a.zoom != b.zoom {
            let z = try fixedZ(raw["camera_track"])
            guard z > 0.01 else { throw Failure.dependency }
            try sample([b.zoom],into:raw["camera_zoom"],kind:"Val",path:base+["camera_zoom"],
                       label:"摄影机 · 缩放",read:{ [$0.camera.zoom] }) { 2*b.zoom.value(at:$0)*z/3.732051 }
            a.zoom = b.zoom
        }
    }

    private func markers(_ list: [Marker], _ raw: Obj) throws {
        guard list.count <= 4095 else { throw Failure.budget }
        var frames = [Int]()
        for m in list {
            let t = m.time * Double(p.fps)
            guard t.isFinite, t >= 0, t.rounded() < Double(frameCount), abs(t.rounded()-t) <= 1e-6,
                  start + Int(t.rounded()) > (frames.last ?? 0), !m.name.isEmpty, m.name.count <= 256,
                  m.colorHex == "#FF9F0A" else { throw Failure.time }
            frames.append(start+Int(t.rounded()))
        }
        try replace(raw["timeline_markers"],kind:"String",path:["animated_values","timeline_markers"],
                    frames:frames,values:list.map(\.name))
        changes.append("主时间线标记 · \(frames.count) 个")
        checks.append { result in
            let a = result.markersList
            guard a.map(\.name) == list.map(\.name),
                  zip(a,list).allSatisfy({ abs($0.time-$1.time) < 1e-8 }) else { throw Failure.verification }
        }
    }
}
