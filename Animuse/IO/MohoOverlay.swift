import Foundation
import CoreFoundation

/// Unlike the clean exchange writer, this mode starts from a freshly selected,
/// fingerprint-matched source. It is never exposed as an AI file operation.
/// Splice only reviewed scalar/channel values and permutations of existing
/// sibling slots. Never synthesize a layer or serialize an opaque object.
final class MohoOverlay {
    typealias Obj = MohoExchange.Object
    typealias Path = [String]
    enum Failure: LocalizedError {
        case mismatch, members, script, syntax, collision, unsupported, structure
        case dependency, budget, time, verification, invalidTrack, sharedPoint, order, tail, geometry
        var errorDescription: String? {
            switch self {
            case .mismatch: return "与导入时的原件指纹不符。请重新选择当时使用的同一文件。"
            case .members: return "压缩包含不安全、重复或无法保留的成员名称，未写回。"
            case .script: return "原工程含脚本字段，不能通过原件回写携带。未执行脚本。"
            case .syntax: return "工程结构不完整或缺少原生通道，无法准确定位修改。"
            case .collision: return "存在重复字段或重叠改动，已停止写回。"
            case .unsupported: return "还有不能回写的修改，例如画稿结构、约束、动作、音频或特效。请保留 Animuse 工程，未自动降级导出。"
            case .sharedPoint: return "原件中多个形状或闭合边共用同一锚点或控制柄；对应位置、切线或绑定须一致，未写回。"
            case .structure: return "源图层、骨架、画布或时间范围已改变，无法逐项对应。"
            case .dependency: return "所改轨道有偏时、翻转、引用、静音、活动深度、物理模拟或其他依赖，不能安全回写。"
            case .budget: return "改动超过写回上限。请减少同时修改的轨道或帧数。"
            case .time: return "请保留原帧率并使用整帧键。支持整数帧率和 23.976、29.97、59.94。片尾可延长至 \(MohoPreflight.exchangeSeconds) 秒，不能缩短、变速或改第 0 帧。"
            case .order: return "只可重排同一父级内连续的普通矢量层。请检查切换层、遮罩、排序动画、外部引用或物理依赖。"
            case .tail: return "原件含片尾以外的键、固定回放范围、外部素材、物理或其他时间依赖，不能安全延长。请在桌面端核对。"
            case .geometry: return "当前节点动画不能按原路径回写。请保留首个可见帧、原拓扑和共享锚点，并核对共用控制柄或退化曲线。"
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
            return "\(label)。保留原 JSON \(preservedJSONBytes) / \(originalJSONBytes) 字节，调整 \(changedValues) 个字段或层序。原件含 \(referenceFields) 个非空路径类字段、\(noteFields) 个非空制作备注或标签字段。"
        }
    }
    struct Preview {
        let output: MohoExchange.Output
        let receipt: Receipt
    }

    private let splice: MohoSplice
    private let p: Project
    private let start, sourceEnd, end: Int
    private var expectedLayerIDs: [UUID]
    private var changes = [String]()
    private var sampledFrames = 0
    private var sourceLayers = [UUID:(Obj,Path,Bool)]()
    private var sourceWidthOnlyStyles = Set<UUID>()
    private var sourceWidthNoFillStyles = Set<UUID>()
    private var sourceBones = [(Obj,Path,Bool)]()
    private var skeletons = [UUID:Range<Int>]()
    private var pointSources = [UUID:[[Int]]]()
    private var pointGeometry = [UUID:[MohoReader.GeometrySlot]]()
    private var checks = [(Project) throws -> Void]()
    private let interp: Obj = ["im": 1, "v1": 0.1, "v2": 0.5, "in": 1, "h": 0, "s": false, "t": 0]
    private var unit: Double { p.canvasHeight / 2 }
    private var frameCount: Int { end-start+1 }

    private init(_ project: Project, _ json: Data, _ doc: Obj) throws {
        guard let settings = doc["project_data"] as? Obj, let a = Self.integer(settings["start_frame"]),
              let b = Self.integer(settings["end_frame"]), (1...1_000_000).contains(a), a <= b,
              Self.matchesClock(settings["fps"],project.frameClock),
              let count = MohoPreflight.exchangeFrames(project),
              count >= b-a+1, a+count-1 <= 1_000_000, project.frameClock.seconds(count) == project.duration
        else { throw Failure.time }
        p = project; start = a; sourceEnd = b; end = a+count-1
        expectedLayerIDs = project.layers.map(\.id)
        splice = MohoSplice(json)
    }

    static func preview(_ project: Project, original url: URL) throws -> Preview {
        try MohoExchange.requireRepresentableMatte(project)
        try MohoPreflight.checkFullTurns(project)
        try MohoPreflight.checkLiveBuckets(project)
        let bytes = try MohoExchange.readSource(url)
        guard let stamp = project.mohoOrigin, stamp.bytes == bytes.count,
              PortableMedia.fingerprint(bytes) == stamp else { throw Failure.mismatch }
        try ProjectFile.validate(project)
        let (json, doc, version) = try MohoExchange.prepared(bytes, overlay: true)
        let reader = MohoReader()
        reader.pointSources = [:]
        reader.pointGeometry = [:]
        let base = try reader.read(doc, version: version, name: project.name).project
        let plan = try MohoOverlay(project, json, doc)
        plan.pointSources = reader.pointSources ?? [:]
        plan.pointGeometry = reader.pointGeometry ?? [:]
        try plan.prepare(base, doc)
        let result = try plan.splice.finish()
        let archive = try MohoExchange.replacingProject(in:bytes,before:json,after:result)
        var decoded = try MohoExchange.decode(archive, name: project.name)
        // Recount the freshly reselected original and the actual patched
        // bytes. Never trust a saved project inventory to authorize a splice.
        let sourceCounts = MohoExchange.structure(doc)
        guard decoded.structure == sourceCounts, decoded.version == version, decoded.project.layers.map(\.id) == plan.expectedLayerIDs,
              decoded.project.duration == project.duration, decoded.project.frameClock == project.frameClock,
              decoded.project.bones.count == project.bones.count else { throw Failure.verification }
        // Channel checks use the editor's original storage indices, not the
        // physical order in the returned document. Check identity and painter
        // slots first, then realign a throwaway copy by the verified UUIDs.
        var aligned = decoded.project
        if plan.expectedLayerIDs != project.layers.map(\.id) {
            let index = Dictionary(uniqueKeysWithValues: aligned.layers.map { ($0.id,$0) })
            aligned.layers = try project.layers.map { target in
                guard let layer = index[target.id], layer.order == target.order, layer.parentID == target.parentID
                else { throw Failure.verification }
                return layer
            }
        }
        for verify in plan.checks { try verify(aligned) }
        let r = Receipt(changes: plan.changes, originalJSONBytes: json.count,
                        preservedJSONBytes: plan.splice.retained, changedValues: plan.splice.count,
                        referenceFields: plan.splice.referenceFields, noteFields: plan.splice.noteFields,
                        sampledFrames: plan.sampledFrames)
        // Clean-writer omissions do not describe this path. Unknown source
        // content remains in the original representation, NOT the preview.
        decoded.notes.insert("保留模式：只改列明的主轨、属性或层序，原动作和其他字段不重建。需采样的连续轨不保留原插值；独立实色键按定位写入；原生资源保留。发生编辑时移除过期缩略图。预览显示本地可解读的部分。", at: 0)
        decoded.notes.append("原件与回写副本已核对结构计数：" + MohoPreflight.SourceReview.counts(sourceCounts)
            + "。计数一致不等于全部通道均可编辑。")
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
        a.mohoOrigin = nil; a.mohoSourceCounts = nil; a.name = ""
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

    // JSONSerialization bridges booleans to NSNumber too. Never accept
    // true as frame 1 or a numeric 0 as a disabled source channel.
    private static func integer(_ input: Any?) -> Int? {
        guard let number = input as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number as? Int
    }

    /// Do not let the reader's integer fallback legitimize an arbitrary
    /// decimal rate. The source FPS token itself is never re-serialized.
    private static func matchesClock(_ value: Any?, _ clock: FrameClock) -> Bool {
        guard clock.denominator != 1 else { return integer(value) == clock.nominal }
        guard let source = value as? Double else { return false }
        return MohoReader.fractionalClock(source) == clock
    }

    private static func off(_ value: Any?) -> Bool {
        guard let value else { return true }
        guard let n = value as? NSNumber else { return false }
        return CFGetTypeID(n) == CFBooleanGetTypeID() && !n.boolValue
    }

    private static func independent(_ row: Obj) -> Bool {
        for key in ["layer_ref_uuid", "layer_ref_path", "switch_data"] {
            if let field = row[key], field as? String != "" { return false }
        }
        if let file = row["layer_ref_fileref"], (file as? Obj)?["path"] as? String != "" { return false }
        if let offset = row["timing_offset"], integer(offset) != 0 { return false }
        if let physics = row["enable_physics"], !off(physics) {
            guard let c = physics as? Obj, c["type"] as? String == "Bool",
                  off(c["ref"]), off(c["mute"]), c["actions"] == nil,
                  let flags = c["val"] as? [Any], !flags.isEmpty, flags.allSatisfy({ off($0) }),
                  (c["when"] as? [Int])?.count == flags.count else { return false }
        }
        return true
    }

    /// Every channel, including ones unknown to MohoReader, must end inside
    /// the original range. Otherwise exposing the tail might resurrect or
    /// overwrite an authored key which is absent from the editor's preview.
    private func checkEnd(_ value: Any) throws {
        if let obj = value as? Obj {
            if let when = obj["when"] {
                guard let frames = when as? [Any], frames.allSatisfy({
                    guard let n = Self.integer($0) else { return false }
                    return n <= sourceEnd
                }) else { throw Failure.tail }
            }
            for sub in obj.values { try checkEnd(sub) }
        } else if let values = value as? [Any] {
            for sub in values { try checkEnd(sub) }
        }
    }

    private func extend(_ doc: Obj) throws {
        guard let settings = doc["project_data"] as? Obj,
              settings["soundtrack"] == nil || settings["soundtrack"] as? String == "",
              sourceLayers.count == p.layers.count,
              sourceLayers.values.allSatisfy({ row,_,driven in
                  !driven && Self.independent(row) &&
                  ["MeshLayer","GroupLayer","BoneLayer","SwitchLayer"].contains(row["type"] as? String ?? "")
              }) else { throw Failure.tail }
        if let state = doc["documentviewstate"] {
            guard let view = state as? Obj else { throw Failure.tail }
            for key in ["DocState_playStart","DocState_playEnd"] where view[key] != nil {
                guard Self.integer(view[key]) == -1 else { throw Failure.tail }
            }
        }
        try checkEnd(doc)
        try splice.replace(["project_data","end_frame"],end)
        changes.append("工程 · 播放范围 \(start)…\(sourceEnd) → \(start)…\(end)（共 \(frameCount) 帧），不拉伸原动画")
    }

    private static func staticOrder(_ row: Obj) -> Bool {
        guard off(row["depth_sort"]), off(row["distance_sort"]),
              row["group_mask"] == nil || integer(row["group_mask"]) == 0 else { return false }
        guard let ordering = row["layer_ordering"] else { return true }
        guard let c = ordering as? Obj, c["type"] as? String == "String", off(c["mute"]), off(c["ref"]),
              c["actions"] == nil, c["val"] as? [String] == [""],
              let frames = c["when"] as? [Any], frames.count == 1, integer(frames.first) == 0 else { return false }
        return true
    }

    /// Reordering a layer in the editor permutes sibling order keys, not its
    /// backing array. Keep the source hierarchy and every child's UUID; only
    /// a run of ordinary vector siblings may trade slots. A stationary group
    /// is a hard barrier, even if it was skipped by the local importer.
    private func reorder(_ before: inout Project, _ after: Project, _ doc: Obj, _ roots: [Obj]) throws {
        guard let settings = doc["project_data"] as? Obj, Self.staticOrder(settings), Self.staticOrder(doc)
        else { throw Failure.order }
        let groups = Dictionary(grouping: before.layers.indices, by: { before.layers[$0].parentID })
        for indices in groups.values.sorted(by: { ($0.first ?? 0) < ($1.first ?? 0) }) {
            let changed = indices.indices.filter { before.layers[indices[$0]].order != after.layers[indices[$0]].order }
            guard let lo = changed.first, let hi = changed.last else { continue }
            let parent = before.layers[indices[lo]].parentID
            var rows = roots, path = ["layers"]
            if let parent {
                guard let (raw,base,driven) = sourceLayers[parent], !driven, Self.independent(raw),
                      ["GroupLayer","BoneLayer"].contains(raw["type"] as? String ?? ""),
                      Self.staticOrder(raw), let children = raw["layers"] as? [Obj] else { throw Failure.order }
                rows = children; path = base + ["layers"]
            }
            guard rows.count == indices.count else { throw Failure.order }
            let slots = indices.map { before.layers[$0].order }
            let order = indices.indices.sorted { after.layers[indices[$0]].order < after.layers[indices[$1]].order }
            for j in indices.indices {
                let target = after.layers[indices[order[j]]], source = before.layers[indices[j]]
                guard target.order == slots[j], target.parentID == parent,
                      let (raw,here,driven) = sourceLayers[source.id], here == path+[String(j)] else { throw Failure.order }
                if (lo...hi).contains(j) {
                    guard !driven, Self.independent(raw), raw["type"] as? String == "MeshLayer",
                          raw["layers"] == nil, source.childIDs.isEmpty,
                          ["masking","blend_mode","3d_mode"].allSatisfy({ raw[$0] == nil || Self.integer(raw[$0]) == 0 })
                    else { throw Failure.order }
                }
                expectedLayerIDs[indices[j]] = target.id
                before.layers[indices[j]].order = after.layers[indices[j]].order
            }
            try splice.reorder(path,sourceIndices:order)
            let moves = changed.map { "\(indices[order[$0]]+1)→\(indices[$0]+1)" }
            changes.append("同级矢量层 · 原图层序号→新序号（从 1 起）：" + moves.joined(separator:"、"))
        }
    }

    /// Use the same editor operation for the expected local result, then
    /// change one existing scalar in the original shared entry. Refuse if
    /// a dependent source drawing was skipped, has ambiguous inheritance,
    /// or a pressure stop can't be predicted by the imported scale.
    private func inheritedLineWidths(_ before:inout Project, _ after:Project, _ doc:Obj) throws {
        let prior = before.sharedStyles, target = after.sharedStyles
        guard prior.map(\.id) == target.map(\.id),
              let styleRows = doc["styles"] as? [Obj], let rows = doc["layers"] as? [Obj] else { throw Failure.unsupported }
        var remaining = 40_000
        let renamed = zip(prior,target).filter { $0.name != $1.name }
        if !renamed.isEmpty {
            let names = Set(renamed.flatMap { [$0.name.lowercased(),$1.name.lowercased()] })
            try checkWidthNames(doc,names:names,depth:0)
        }
        let finalCounts = StyleBook.counts(in:after)
        for (old,new) in zip(prior,target) where old != new {
            guard old.mohoLineWidth == true, new.mohoLineWidth == true,
                  old.values.channels == [.width], new.values.channels == [.width],
                  let width = new.values.width, let oldWidth = old.values.width else { throw Failure.unsupported }
            let matches = styleRows.indices.filter { index in
                (styleRows[index]["uuid"] as? String).flatMap(UUID.init(uuidString:)) == old.id
            }
            guard let slot = matches.first, matches.count == 1,
                  abs(width/p.canvasHeight) <= 2,
                  MohoReader.primaryWidthStyle(styleRows[slot],height:p.canvasHeight) == old
            else { throw Failure.structure }
            if old.name != new.name {
                try renameWidth(old,new,slot:slot,styles:styleRows)
            }
            if width == oldWidth { continue }
            var uses = [UUID:[Int]]()
            func scan(_ rows:[Obj], depth:Int) throws {
                guard depth <= 32 else { throw Failure.budget }
                for row in rows {
                    if let shapes = (row["mesh"] as? Obj)?["shapes"] as? [Obj] {
                        remaining -= shapes.count
                        guard remaining >= 0 else { throw Failure.budget }
                        for (j,shape) in shapes.enumerated() {
                            let referring = shape.contains { key,value in
                                guard key.hasPrefix("inherited_style"), let token = value as? String else { return false }
                                return token == old.name || UUID(uuidString:token) == old.id
                            }
                            guard referring else { continue }
                            if MohoReader.styleFlag(shape["has_outline"],false) ||
                                MohoReader.styleFlag((shape["style"] as? Obj)?["define_line_width"],true) { continue }
                            guard row["type"] as? String == "MeshLayer",
                                  MohoReader.primaryWidthOwner(shape) == old.id,
                                  let id = (row["uuid"] as? String).flatMap(UUID.init(uuidString:)),
                                  let (source,_,driven) = sourceLayers[id], !driven, Self.independent(source),
                                  let art = before.layer(id)?.art, art.shapes.count == shapes.count,
                                  art.shapes[j].styleLinks?.width == old.id else { throw Failure.dependency }
                            uses[id,default:[]].append(j)
                        }
                    }
                    if let children = row["layers"] as? [Obj] { try scan(children,depth:depth+1) }
                }
            }
            try scan(rows,depth:0)
            let count = uses.values.reduce(0) { $0 + $1.count }
            guard count == (StyleBook.counts(in:before)[old.id] ?? 0) else { throw Failure.dependency }
            let update = try StyleBook.apply(.update(old.id,StyleValues(width:width)),in:&before)
            guard update.changed == count else { throw Failure.dependency }
            try splice.replace(["styles",String(slot),"line_width"],width/p.canvasHeight)
            changes.append("共享样式 · 静态线宽 · \(finalCounts[old.id] ?? 0) 个继承轮廓")
            let expected = after
            checks.append { read in
                guard let ref = read.sharedStyles.first(where:{ $0.id == old.id }),
                      ref.name == new.name, ref.mohoLineWidth == true,
                      let actual = ref.values.width, abs(actual-width) <= 1e-7 else { throw Failure.verification }
                for (layer,indices) in uses {
                    guard let l = read.layer(layer), let a = l.art?.shapes,
                          let b = expected.layer(layer)?.art?.shapes, a.count == b.count else { throw Failure.verification }
                    for j in indices {
                        guard a[j].styleLinks?.width == b[j].styleLinks?.width, abs(a[j].strokeWidth-b[j].strokeWidth) <= 1e-7,
                              a[j].strokeHex == b[j].strokeHex else { throw Failure.verification }
                        let got = a[j].ink?.stops ?? [], want = b[j].ink?.stops ?? []
                        guard got.count == want.count, zip(got,want).allSatisfy({
                            abs($0.width-$1.width) <= 1e-7 && $0.command == $1.command &&
                            $0.time == $1.time && $0.hex == $1.hex
                        }) else { throw Failure.verification }
                    }
                }
            }
        }
        before.styleLibrary = after.styleLibrary
    }

    /// Scan once across all proposed names, including names in opaque
    /// descendants which the editable importer did not materialize.
    private func checkWidthNames(_ node:Any, names:Set<String>, depth:Int) throws {
        guard depth <= 72 else { throw Failure.budget }
        if let row = node as? Obj {
            for (k,v) in row {
                if k.hasPrefix("inherited_style") {
                    guard let token = v as? String, !names.contains(token.lowercased())
                    else { throw Failure.dependency }
                } else { try checkWidthNames(v,names:names,depth:depth+1) }
            }
        } else if let list = node as? [Any] {
            for v in list { try checkWidthNames(v,names:names,depth:depth+1) }
        }
    }

    /// Renaming is safe only for an unambiguous UUID table. A legacy
    /// name lookup anywhere in the source (including non-imported layers)
    /// could otherwise lose its old target or silently acquire a new one.
    private func renameWidth(_ old:SharedStyle, _ new:SharedStyle, slot:Int, styles:[Obj]) throws {
        let names = Set([old.name.lowercased(),new.name.lowercased()])
        guard UUID(uuidString:old.name) == nil, UUID(uuidString:new.name) == nil,
              styles.indices.allSatisfy({ i in
                  i == slot || (styles[i]["name"] as? String).map { !names.contains($0.lowercased()) } == true
              }) else { throw Failure.collision }
        try splice.replace(["styles",String(slot),"name"],new.name)
        changes.append("共享样式 · 按原 UUID 改名 · \(old.name) → \(new.name)")
        checks.append { read in
            guard let ref = read.sharedStyles.first(where:{ $0.id == old.id }), ref.name == new.name,
                  ref.mohoLineWidth == true else { throw Failure.verification }
        }
    }

    /// A per-shape override is NOT a rebind: leave inherited_style_uuid
    /// intact. A first override sets the local flag; restoration clears it
    /// without deleting the dormant width. A second numeric edit of a local
    /// pressure curve replaces only its existing width. This follows shared
    /// updates so independent edit order doesn't change the proof.
    private func localLineWidths(_ before:inout Project, _ after:Project) throws {
        let owners = Set(before.sharedStyles.filter { $0.mohoLineWidth == true }.map(\.id))
        guard !owners.isEmpty else { return }
        for i in before.layers.indices {
            guard var art = before.layers[i].art, let target = after.layers[i].art,
                  art.shapes.count == target.shapes.count else { continue }
            let linkChanges = art.shapes.indices.filter { art.shapes[$0].styleLinks?.width != target.shapes[$0].styleLinks?.width }
            let possibleLocal = art.shapes.indices.filter {
                let current = art.shapes[$0], next = target.shapes[$0]
                return current.styleLinks?.width == nil && next.styleLinks?.width == nil &&
                       current.strokeWidth != next.strokeWidth && current.ink?.stops.isEmpty == false
            }
            guard !linkChanges.isEmpty || !possibleLocal.isEmpty else { continue }
            guard let (row,path,driven) = sourceLayers[before.layers[i].id], row["type"] as? String == "MeshLayer",
                  let mesh = row["mesh"] as? Obj, let shapes = mesh["shapes"] as? [Obj],
                  shapes.count == art.shapes.count else {
                if !linkChanges.isEmpty { throw Failure.dependency }
                continue
            }
            // Native projects do not guess an owner for an absolute/local
            // pen. Only the corresponding original source record can grant
            // a local-to-local rewrite, and only for the witnessed UUID slot.
            var localOwners = [Int:UUID]()
            for j in possibleLocal {
                if let owner = MohoReader.primaryWidthOwner(shapes[j],localOverride:true), owners.contains(owner) {
                    localOwners[j] = owner
                }
            }
            let slots = (linkChanges + localOwners.keys).sorted()
            guard !slots.isEmpty else { continue }
            guard !driven, Self.independent(row) else { throw Failure.dependency }
            var resized = false
            for j in slots {
                var prior = art.shapes[j]
                let next = target.shapes[j], from = prior.styleLinks?.width, to = next.styleLinks?.width
                let ownerOfRepeat = localOwners[j]
                let repeated = ownerOfRepeat != nil
                let restoring = from == nil && to != nil
                guard let owner = from ?? to ?? ownerOfRepeat, owners.contains(owner), from == nil || to == nil,
                      MohoReader.primaryWidthOwner(shapes[j],localOverride:restoring || repeated) == owner,
                      let style = shapes[j]["style"] as? Obj, let raw = style["line_width"] as? NSNumber,
                      CFGetTypeID(raw) != CFBooleanGetTypeID(), (0...2).contains(raw.doubleValue),
                      prior.strokeWidth > 0, (0.01...512).contains(next.strokeWidth),
                      (0...2).contains(next.strokeWidth / p.canvasHeight) else { throw Failure.dependency }
                if repeated {
                    guard abs(raw.doubleValue * p.canvasHeight - prior.strokeWidth) <= 1e-7,
                          prior.ink?.stops.contains(where:{ $0.width >= 512 }) == false else { throw Failure.dependency }
                }
                let key = path + ["mesh","shapes",String(j),"style"]
                if !repeated {
                    try splice.replace(key+["define_line_width"],!restoring)
                }
                if !restoring && raw.doubleValue * p.canvasHeight != next.strokeWidth {
                    try splice.replace(key+["line_width"],next.strokeWidth/p.canvasHeight)
                }
                // Only relative knot widths can change. The original pressure
                // and reveal channels are never patched or regenerated.
                if let expected = next.ink, var ink = prior.ink {
                    guard ink.stops.count == expected.stops.count else { throw Failure.unsupported }
                    for k in ink.stops.indices {
                        let value = expected.stops[k].width
                        guard abs(ink.stops[k].width * next.strokeWidth / prior.strokeWidth - value) <= 1e-7
                        else { throw Failure.dependency }
                        ink.stops[k].width = value
                    }
                    prior.ink = ink
                }
                if prior.strokeWidth != next.strokeWidth { resized = true; prior.strokeWidth = next.strokeWidth }
                var links = prior.styleLinks ?? StyleLinks()
                links.width = to
                prior.styleLinks = links.empty ? nil : links
                art.shapes[j] = prior
                let label = repeated ? "更新本地线宽并保留压力比例" : restoring ? "恢复继承线宽" : "单独覆写线宽"
                changes.append("图层 \(i+1) · 形状 \(j+1) · \(label)")
                checks.append { read in
                    guard let shapes = read.layers[i].art?.shapes, shapes.indices.contains(j),
                          shapes[j].styleLinks?.width == to,
                          abs(shapes[j].strokeWidth-next.strokeWidth) <= 1e-7,
                          shapes[j].strokeHex == next.strokeHex,
                          read.sharedStyles.contains(where:{ $0.id == owner }) else { throw Failure.verification }
                    let actual = shapes[j].ink?.stops ?? [], expected = next.ink?.stops ?? []
                    guard actual.count == expected.count, zip(actual,expected).allSatisfy({
                        abs($0.width-$1.width) <= 1e-7 && $0.command == $1.command &&
                        $0.time == $1.time && $0.hex == $1.hex
                    }) else { throw Failure.verification }
                }
            }
            if resized {
                art.bounds = VectorArt.computeBounds(art.shapes)
                before.layers[i].bounds = art.bounds
            }
            before.layers[i].art = art
        }
    }

    /// Original Switch cels are addressed by sibling-local strings. An
    /// ordinary layer rename would orphan these native names, while rebuilding
    /// a tape from its local index track would drop setup and dormant entries.
    private func renameDirectSwitchDrawing(_ before:inout Project,_ after:Project,_ doc:Obj) throws {
        let edits = before.layers.indices.filter { i in
            let l=before.layers[i]
            return before.layer(l.parentID)?.kind == .switchLayer && !l.name.utf8.elementsEqual(after.layers[i].name.utf8)
        }
        guard !edits.isEmpty else { return }
        guard edits.count==1,let i=edits.first,end==sourceEnd else { throw Failure.dependency }
        let old=before.layers[i],new=after.layers[i]
        var onlyName=old
        onlyName.name=new.name
        guard old.name != new.name,onlyName==new,old.kind == .vector,old.childIDs.isEmpty,
              !after.layers.indices.contains(where:{ $0 != i && [old.name,new.name].contains(after.layers[$0].name) }),
              let parent=old.parentID,let original=before.layer(parent),original==after.layer(parent),
              original.kind == .switchLayer,original.switchChildInterpolation != true,
              let (child,childPath,childDriven)=sourceLayers[old.id],!childDriven,Self.independent(child),
              child["type"] as? String == "MeshLayer",child["layers"]==nil,
              let (raw,path,driven)=sourceLayers[parent],!driven,Self.independent(raw),Self.staticOrder(raw),
              raw["type"] as? String == "SwitchLayer",Self.off(raw["switch_interpolation"]),Self.off(raw["frame_by_frame"]),
              let rows=raw["layers"] as? [Obj],(2...1024).contains(rows.count) else { throw Failure.dependency }
        // Catalog entries alone (e.g. inherited Smart Bone names in Ayman)
        // have no cel-selection values. Refuse actual String action tapes and
        // unknown catalog topology, but preserve unrelated action metadata.
        for catalog in [raw["actions"],child["actions"]] {
            if let catalog {
                guard let items=catalog as? [Obj],items.count<=256,items.allSatisfy({
                    Set($0.keys)==["name","pose"] && ($0["name"] as? String)?.isEmpty==false && Self.integer($0["pose"])==0
                }) else { throw Failure.dependency }
            }
        }
        let ids=rows.compactMap { ($0["uuid"] as? String).flatMap(UUID.init(uuidString:)) }
        let names=rows.compactMap { $0["name"] as? String }
        let beforeNames=original.childIDs.compactMap { before.layer($0)?.name }
        guard ids.count==rows.count,names.count==rows.count,beforeNames.count==rows.count,ids==original.childIDs,
              zip(names,beforeNames).allSatisfy({ $0.0.utf8.elementsEqual($0.1.utf8) }),
              let slot=ids.firstIndex(of:old.id),childPath==path+["layers",String(slot)],
              !before.actionList.contains(where:{ $0.layers[parent]?.switchIndex.keys.isEmpty == false }),
              !original.anim.switchIndex.isMuted,original.anim.switchIndex.modifier==nil else { throw Failure.dependency }
        var renamed=names
        renamed[slot]=new.name
        let originalIndex=try MohoSwitch.index(names)
        _ = try MohoSwitch.index(renamed)

        guard let tape=raw["switch_keys"] as? Obj,Set(tape.keys).isSubset(of:["type","ref","mute","when","val","interp"]),
              tape["type"] as? String=="String",Self.off(tape["ref"]),Self.off(tape["mute"]),
              let times=tape["when"] as? [Any],let frames=tape["when"] as? [Int],frames.first==0,
              let values=tape["val"] as? [String],let curves=tape["interp"] as? [Obj],
              (1...MohoSwitch.maxKeys).contains(frames.count),times.count==frames.count,
              frames.count==values.count,frames.count==curves.count,
              times.allSatisfy({ Self.integer($0) != nil }),frames.allSatisfy({ (0...2_000_000).contains($0) }),
              zip(frames,frames.dropFirst()).allSatisfy({ $0.0 < $0.1 }),
              curves.allSatisfy({ c in
                  Set(c.keys)==Set(interp.keys) && [0,1,9].contains(Self.integer(c["im"]) ?? -1) &&
                  Self.integer(c["in"])==1 && Self.integer(c["h"])==0 && Self.integer(c["t"])==0 &&
                  Self.off(c["s"]) && Self.smartValue(c["v1"],limit:2_000_000) != nil &&
                  Self.smartValue(c["v2"],limit:2_000_000) != nil
              }) else { throw Failure.dependency }
        for (f,name) in zip(frames,values) {
            if f==0 && name.isEmpty { continue }
            guard let j=originalIndex[name],names[j].utf8.elementsEqual(name.utf8) else { throw Failure.dependency }
        }
        let valuePath=path+["switch_keys","val"], namePath=childPath+["name"]
        try isolatedSwitchName(doc,old:old.name,new:new.name,id:old.id,name:namePath,values:valuePath)

        var count=0
        for j in values.indices where values[j].utf8.elementsEqual(old.name.utf8) {
            try splice.replace(valuePath+[String(j)],new.name)
            count += 1
        }
        try splice.replace(namePath,new.name)
        try reserve(frameCount)
        let clock=p.frameClock,pictures=frameCount
        let expected=Self.clean(original.anim.switchIndex)
        let target=new.name,childID=new.id
        checks.append { copy in
            guard let group=copy.layer(parent),group.childIDs==ids,
                  Self.clean(group.anim.switchIndex)==expected,
                  let drawing=copy.layer(childID),drawing.parentID==parent,drawing.name.utf8.elementsEqual(target.utf8)
            else { throw Failure.verification }
            try Self.verify([expected],against:[group.anim.switchIndex],count:pictures,clock:clock)
        }
        before.layers[i].name=target
        changes.append("切换子画稿 · 仅更换名称与 \(count) 个原始名称引用；保留子层 UUID、设置帧、原时刻和插值")
    }

    /// Refuse ambiguous exact-name references anywhere, including unreadable
    /// layer kinds, and recognized active layer references to this UUID.
    /// Never resolve paths. The identified name and already-validated value
    /// tape are the only name occurrences permitted by this subset.
    private func isolatedSwitchName(_ doc:Obj,old:String,new:String,id:UUID,name:[String],values:[String]) throws {
        let watched=Set([old,new])
        var budget=450_000
        var path=[String]()
        func walk(_ value:Any) throws {
            budget -= 1
            guard budget>=0,path.count<=MohoExchange.maxJSONDepth else { throw Failure.budget }
            if path==name || path==values { return }
            if let text=value as? String {
                guard !watched.contains(text),
                      path.last != "layer_ref_uuid" || UUID(uuidString:text) != id else { throw Failure.dependency }
            } else if let row=value as? Obj {
                for (k,v) in row {
                    guard !watched.contains(k) else { throw Failure.dependency }
                    path.append(k)
                    try walk(v)
                    path.removeLast()
                }
            } else if let list=value as? [Any] {
                for (j,v) in list.enumerated() {
                    path.append(String(j))
                    try walk(v)
                    path.removeLast()
                }
            }
        }
        try walk(doc)
    }

    private func prepare(_ base: Project, _ doc: Obj) throws {
        guard base.canvasWidth == p.canvasWidth, base.canvasHeight == p.canvasHeight,
              base.frameClock == p.frameClock, base.layers.map(\.id) == p.layers.map(\.id),
              base.bones.count == p.bones.count, let rows = doc["layers"] as? [Obj] else { throw Failure.structure }
        try collect(rows, path: ["layers"])
        if let styles = doc["styles"] as? [Obj] {
            let keyed = styles.compactMap { row -> (UUID,Obj)? in
                guard let id = (row["uuid"] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
                return (id,row)
            }
            for (id,records) in Dictionary(grouping:keyed,by:{ $0.0 }) where records.count == 1 {
                let row = records[0].1
                if MohoReader.primaryWidthStyle(row,height:p.canvasHeight)?.id == id {
                    if MohoReader.styleFlag(row["define_line_col"],false) { sourceWidthOnlyStyles.insert(id) }
                    if MohoReader.styleFlag(row["define_fill_color"],false),
                       Set(row.keys).isSubset(of:Self.plainNativeStyleFields) {
                        sourceWidthNoFillStyles.insert(id)
                    }
                }
            }
        }
        guard sourceBones.count == p.bones.count else { throw Failure.structure }
        var before = try canonical(base)
        let after = try canonical(p)
        try renameDirectSwitchDrawing(&before,after,doc)
        if end != sourceEnd {
            try extend(doc)
            before.duration = after.duration
        }
        if before.sharedStyles != after.sharedStyles {
            try inheritedLineWidths(&before,after,doc)
        }
        try localLineWidths(&before,after)
        if before.layers.map(\.order) != after.layers.map(\.order) {
            try reorder(&before, after, doc, rows)
        }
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
        if before.actions != after.actions { try ordinarySourceActions(&before,after) }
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

    private static func verify(_ tracks: [Track], against read: [Track], count: Int, clock: FrameClock) throws {
        guard read.count == tracks.count else { throw Failure.verification }
        for (t,r) in zip(tracks,read) {
            for f in 0..<count {
                let time = clock.seconds(f)
                guard abs(t.value(at: time) - r.value(at: time)) <= 1e-6 else { throw Failure.verification }
            }
        }
    }

    private func sample(_ tracks: [Track], into channel: Any?, kind: String, path: Path, label: String,
                        linearSubframes:Bool = false, read: @escaping (Project) -> [Track],
                        value: (Double) throws -> Any) throws {
        try reserve(frameCount)
        var subframes = false
        for track in tracks {
            guard track.modifier == nil, track.muted != true, !track.isDiscrete, track.keys.count <= 16_384,
                  track.defaultValue.isFinite else { throw Failure.invalidTrack }
            var last = -1.0
            for key in track.keys {
                let slot = key.time * p.frameRate
                guard key.value.isFinite, key.editorialLabel == nil else { throw Failure.invalidTrack }
                guard slot.isFinite, slot >= 0, slot <= Double(frameCount-1)+1e-6, slot > last else { throw Failure.time }
                if abs(slot.rounded()-slot) > 1e-6 {
                    guard linearSubframes, track.keys.allSatisfy({ $0.easing == .linear && $0.motion == nil && $0.curveWindow == nil })
                    else { throw Failure.time }
                    subframes = true
                }
                last = slot
            }
        }
        let samples:[Int]
        if subframes {
            guard tracks.allSatisfy({ $0.keys.allSatisfy { $0.easing == .linear && $0.motion == nil && $0.curveWindow == nil } })
            else { throw Failure.time }
            var pictures: Set<Int> = [1,frameCount]
            for key in tracks.flatMap(\.keys) {
                MohoPreflight.keyPictures(key.time,clock:p.frameClock,last:frameCount,held:false,into:&pictures)
            }
            samples = pictures.sorted().map { $0-1 }
        } else {
            samples = Array(0..<frameCount)
        }
        let values = try samples.map { try value(p.frameClock.seconds($0)) }
        try replace(channel,kind:kind,path:path,frames:samples.map { start+$0 },values:values)
        changes.append("\(label) · \(samples.count) 键 / \(frameCount) 帧")
        let count = frameCount, clock = p.frameClock
        checks.append { copy in
            try Self.verify(tracks, against: read(copy), count: count, clock: clock)
        }
    }

    private enum VectorChannel {
        case layerPosition, bonePosition, layerScale, cameraPosition

        var kind: String { self == .bonePosition ? "Vec2" : "Vec3" }
        var title: String { self == .layerScale ? "缩放" : "位置" }

        func factor(axis: Int, unit: Double) -> Double {
            self == .layerScale ? 1 : (axis == 0 ? unit : -unit)
        }
    }

    /// A native vector shares one clock between axes. Edit existing values
    /// on that clock and preserve F0, unused axes and terminal cycles.
    private func vectorChannel(_ before:[Track], _ after:[Track], channel:Any?, path:Path,
                               mode:VectorChannel, label:String, allowSampling:Bool = true, flips:[MohoReader.Series] = [],
                               read:@escaping (Project) -> [Track],
                               sampleValue:(Double) -> Any) throws {
        let kind = mode.kind
        guard let raw = channel as? Obj, raw["type"] as? String == kind,
              Self.off(raw["ref"]), Self.off(raw["mute"]),
              let times = raw["when"] as? [Any], let frames = raw["when"] as? [Int],
              times.allSatisfy({ Self.integer($0) != nil }),
              let values = raw["val"] as? [Obj], let curves = raw["interp"] as? [Obj],
              !frames.isEmpty, frames.count == values.count, values.count == curves.count,
              zip(frames,frames.dropFirst()).allSatisfy({ $0 < $1 }) else { throw Failure.dependency }
        guard before.count == 2, after.count == 2,
              Set(raw.keys).isSubset(of:["type","when","val","interp","ref","mute","actions"]) else {
            throw Failure.dependency
        }
        let cycle = curves.contains { Self.integer($0["im"]) == 5 }
        let axes:Set<String> = mode == .bonePosition ? ["x","y"] : ["x","y","z"]
        // Validate the source before either path. Resampling an unrecognized
        // authored interpolation would discard native data despite a good
        // local readback (the importer approximates that curve linearly).
        for (j,c) in curves.enumerated() {
            let sentinel = cycle && j == curves.count-1
            guard Set(c.keys) == Set(interp.keys), Self.integer(c["im"]) == (sentinel ? 5 : 1),
                  Self.integer(c["in"]) == 1, Self.integer(c["h"]) == 0, Self.integer(c["t"]) == 0, Self.off(c["s"]),
                  let v1 = Self.smartValue(c["v1"],limit:2_000_000), let v2 = Self.smartValue(c["v2"],limit:2_000_000),
                  sentinel || (v1 == 0.1 && v2 == 0.5),
                  Set(values[j].keys) == axes,
                  values[j].values.allSatisfy({ Self.smartValue($0,limit:120) != nil }) else { throw Failure.dependency }
        }
        let visible = frames.indices.filter { (start...end).contains(frames[$0]) }
        let clock = p.frameClock, count = frameCount
        // A held flip imports extra linear keys at the event and its
        // preceding picture, independently on each axis. Only native Vec
        // slots can be written. Reimport below checks every derived key too.
        guard flips.isEmpty || (mode == .layerScale && flips.count == 2) else { throw Failure.dependency }
        let grid = (0..<2).map { axis -> [Int] in
            var pictures = Set(visible.map { frames[$0] })
            if !flips.isEmpty { flips[axis].addFrames(&pictures,start,end) }
            return pictures.sorted()
        }
        func sameGrid(_ axis:Int) -> Bool {
            let prior = before[axis], target = after[axis], pictures = grid[axis]
            guard !prior.isMuted, !prior.isDiscrete, prior.modifier == nil else { return false }
            // A singleton neutral axis imports as an empty track.
            if pictures.count == 1,prior.isEmpty,target.isEmpty { return prior == target }
            guard prior.keys.count == pictures.count,target.keys.count == pictures.count else { return false }
            var copy = target
            for (index,frame) in pictures.enumerated() {
                let key = prior.keys[index]
                guard key.time == clock.seconds(frame-start),key.easing == .linear,
                      key.curveWindow == nil else { return false }
                copy.keys[index].value = key.value
            }
            return copy == prior
        }
        guard frames.first == 0, let first = visible.first, frames[first] == start,
              sameGrid(0),sameGrid(1) else {
            // Only certified ordinary linear tracks may take the explicit
            // whole-track writer when the editor changed the time grid.
            guard !cycle,allowSampling else { throw Failure.unsupported }
            try sample(after,into:channel,kind:kind,path:path,label:label+mode.title+" XY",
                       linearSubframes:mode != .layerScale,read:read,value:sampleValue)
            return
        }
        try reserve(count)
        var writes = 0
        for (axis,name) in ["x","y"].enumerated() {
            let baseFactor = mode.factor(axis:axis,unit:unit)
            let keyIndices = Dictionary(uniqueKeysWithValues:grid[axis].enumerated().map { ($0.element,$0.offset) })
            guard let setup = Self.smartValue(values[0][name],limit:120) else { throw Failure.dependency }
            let origin: Double
            switch mode {
            case .bonePosition: origin = setup
            case .cameraPosition: origin = -(axis == 0 ? p.canvasWidth/2 : unit)/baseFactor
            case .layerPosition,.layerScale: origin = 0
            }
            for slot in visible {
                guard let index = keyIndices[frames[slot]] else { throw Failure.dependency }
                let flipped = !flips.isEmpty && flips[axis].at(frames[slot]) != 0
                let factor = flipped ? -baseFactor : baseFactor
                let a = before[axis], b = after[axis]
                let previous = a.isEmpty ? a.defaultValue : a.keys[index].value
                let target = b.isEmpty ? b.defaultValue : b.keys[index].value
                guard let original = Self.smartValue(values[slot][name],limit:120),
                      abs((original-origin)*factor-previous) <= 1e-8 else { throw Failure.dependency }
                if previous == target { continue }
                guard slot > 0, !cycle || slot < curves.count-1 else { throw Failure.unsupported }
                let value = ((origin+target/factor)*1e12).rounded()/1e12
                guard value.isFinite, abs(value) <= 120, value != original,
                      abs((value-origin)*factor-target) <= 1e-8 else { throw Failure.invalidTrack }
                try splice.replace(path+["val",String(slot),name],value)
                writes += 1
            }
        }
        guard writes > 0 else { throw Failure.unsupported }
        changes.append(label+"原轴"+mode.title+" · 修改 \(writes) 个分量，保留设置帧、原时刻和插值" + (cycle ? "，保留原循环（本机不模拟）" : ""))
        checks.append { copy in
            let returned = read(copy)
            for (a,b) in zip(after,returned) {
                // Native retains the single key at the original frame. A
                // neutralized axis is intentionally collapsed by import.
                if visible.count == 1, b.isEmpty, a.keys.count == 1,
                   a.keys[0].time == 0, a.defaultValue == b.defaultValue,
                   abs(a.keys[0].value-b.defaultValue) < 1e-9 { continue }
                guard a.keys.map(\.time) == b.keys.map(\.time),
                      zip(a.keys,b.keys).allSatisfy({ x,y in x.easing == y.easing && abs(x.value-y.value) <= 1e-8 })
                else { throw Failure.verification }
            }
            try Self.verify(after,against:returned,count:count,clock:clock)
        }
    }

    private func fixedZ(_ input: Any?) throws -> Double {
        guard let c = input as? Obj, let vals = c["val"] as? [Obj], let z = vals.first?["z"] as? Double,
              z.isFinite, vals.allSatisfy({ $0["z"] as? Double == z }) else { throw Failure.dependency }
        return z
    }

    private func nativeFlip(_ raw:Any?) throws -> MohoReader.Series {
        if let raw {
            guard let channel = raw as? Obj,channel["type"] as? String == "Bool",
                  Self.off(channel["ref"]),Self.off(channel["mute"]),
                  let times = channel["when"] as? [Any],times.allSatisfy({ Self.integer($0) != nil }),
                  let values = channel["val"] as? [NSNumber],
                  values.allSatisfy({ CFGetTypeID($0) == CFBooleanGetTypeID() }),
                  Self.integer(times.first) == 0,times.count == values.count,
                  let first = values.first?.boolValue else { throw Failure.dependency }
            if values.contains(where:{ $0.boolValue != first }) {
                // Same strict Bool tape grammar as held layer visibility.
                guard MohoReader.VisibilityTape(raw) != nil else { throw Failure.dependency }
            } else if first && channel["actions"] != nil { throw Failure.dependency }
        }
        return try MohoReader.Series(raw,step:true)
    }

    private func safeChannel(_ obj: Any?, _ expected: Bool) -> Bool {
        guard let obj else { return true }
        guard let raw = obj as? Obj, let vals = raw["val"] as? [Bool] else { return false }
        return !vals.isEmpty && vals.allSatisfy { $0 == expected }
    }

    /// Activating native effects must not also enable an unrelated
    /// dormant blur, opacity ramp, noise, action branch, or unknown effect.
    private func canActivateVisibility(_ effects:Obj) -> Bool {
        let neutral:[String:Double] = ["alpha":1,"blur":0,"ambient_occlusion":0,
                                      "threshold":0,"noise":0,"pixelation":0]
        return effects.allSatisfy { name,raw in
            if name == "visibility" { return true }
            guard let expected = neutral[name], let track = raw as? Obj, track["type"] as? String == "Val",
                  Self.staticPenChannel(track), let values = track["val"] as? [NSNumber], values.count == 1,
                  CFGetTypeID(values[0]) != CFBooleanGetTypeID() else { return false }
            return values[0].doubleValue == expected
        }
    }

    private func layerVisibility(_ i:Int,old:Layer,new:Layer,raw:Obj,effects:Obj,path:Path) throws {
        guard old.kind == .vector, raw["type"] as? String == "MeshLayer", Self.independent(raw),
              Self.integer(raw["masking"]) == 0, Self.integer(raw["blend_mode"]) == 0,
              new.timelineBlock?.start ?? 0 == 0,
              let tape = MohoReader.VisibilityTape(effects["visibility"]),
              tape.frames.dropFirst().allSatisfy({ (start...sourceEnd).contains($0) }),
              MohoReader.styleFlag(raw["animated_layer_effects"],true) ||
                  (MohoReader.styleFlag(raw["animated_layer_effects"],false) &&
                   tape.frames.count == 1 && canActivateVisibility(effects))
        else { throw Failure.dependency }
        let clock = p.frameClock, count = frameCount
        let requested = new.timelineBlock ?? TimelineBlock()
        guard requested.valid, requested.gates.count <= 2048 else { throw Failure.budget }
        var frames = [Int](), values = [Bool]()
        for gate in requested.gates {
            let n = gate.time * clock.rate
            guard n.isFinite, n >= 0, n.rounded() < Double(count), abs(n.rounded()-n) < 1e-6
            else { throw Failure.time }
            frames.append(start + Int(n.rounded()))
            values.append(gate.shown)
        }
        // A hidden native setup is left untouched. If the native editor
        // removed its opening hidden gate, playback needs a show at start.
        if tape.values[0] == false, frames.first != start {
            frames.insert(start,at:0)
            values.insert(true,at:0)
        }
        guard zip(frames,frames.dropFirst()).allSatisfy({ $0 < $1 }) else { throw Failure.time }
        let target = path+["layer_effects","visibility"]
        if tape.frames.dropFirst().elementsEqual(frames) {
            for (j,value) in values.enumerated() where value != tape.values[j+1] {
                try splice.replace(target+["val",String(j+1)],value)
            }
        } else {
            try splice.replaceArrayTail(target+["when"],frames.map { $0 as Any })
            try splice.replaceArrayTail(target+["val"],values.map { $0 as Any })
            try splice.replaceArrayTail(target+["interp"],Array(repeating:interp as Any,count:frames.count))
        }
        try reserve(count)
        let priorOpacity = new.anim.opacity, eye = new.visible
        checks.append { copy in
            let row = copy.layers[i], returned = row.timelineBlock ?? TimelineBlock()
            guard row.visible == eye else { throw Failure.verification }
            for f in 0..<count {
                let t = clock.seconds(f), subframe = t + 0.5/clock.rate
                guard returned.shown(at:t) == requested.shown(at:t),
                      returned.shown(at:subframe) == requested.shown(at:subframe),
                      abs(row.anim.opacity.value(at:t)-priorOpacity.value(at:t)) <= 1e-6
                else { throw Failure.verification }
            }
        }
        changes.append("图层 \(i+1) · 原生显隐切点 \(frames.count) 键")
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
            // A sparse XY splice never owns the Z component. Whole-track
            // sampling is safe only if the source depth stays constant.
            let z = try? fixedZ(xf["translation"])
            try vectorChannel([a.x,a.y],[b.x,b.y],channel:xf["translation"],path:path+["transforms","translation"],
                              mode:.layerPosition,label:prefix,allowSampling:z != nil,
                              read:{ [$0.layers[i].anim.x,$0.layers[i].anim.y] }) { t in
                ["x":b.x.value(at:t)/scale,"y":-b.y.value(at:t)/scale,"z":z ?? 0]
            }
        }
        if a.scaleX != b.scaleX || a.scaleY != b.scaleY {
            let flips = try [nativeFlip(xf["flip_h"]),nativeFlip(xf["flip_v"])]
            let fixed = flips.allSatisfy { Set($0.values).count == 1 }
            let polarity = Vec2(flips[0].at(start) == 0 ? 1 : -1,flips[1].at(start) == 0 ? 1 : -1)
            let z = try? fixedZ(xf["scale"])
            try vectorChannel([a.scaleX,a.scaleY],[b.scaleX,b.scaleY],channel:xf["scale"],path:path+["transforms","scale"],
                              mode:.layerScale,label:prefix,allowSampling:z != nil && fixed,flips:flips,
                              read:{ [$0.layers[i].anim.scaleX,$0.layers[i].anim.scaleY] }) { t in
                ["x":b.scaleX.value(at:t)*polarity.x,"y":b.scaleY.value(at:t)*polarity.y,"z":z ?? 1]
            }
        }
        if a.rotation != b.rotation {
            let target = path+["transforms","rotation_z"]
            if try !sparseScalar(a.rotation,b.rotation,nativePerUnit:{ _ in -Angle.deg2rad },channel:xf["rotation_z"],path:target,
                                   label:prefix+"平面旋转",read:{ $0.layers[i].anim.rotation },allowSampling:true) {
                try sample([b.rotation],into:xf["rotation_z"],kind:"Val",path:target,
                           label:prefix+"平面旋转",read:{ [$0.layers[i].anim.rotation] }) { -b.rotation.value(at:$0)*Angle.deg2rad }
            }
        }
        let visibilityChanged = old.timelineBlock != new.timelineBlock
        if visibilityChanged {
            try layerVisibility(i,old:old,new:new,raw:raw,effects:fx,path:path)
            old.timelineBlock = new.timelineBlock
        }
        if (visibilityChanged || a.opacity != b.opacity) && raw["animated_layer_effects"] as? Bool != true {
            try splice.replace(path+["animated_layer_effects"],true)
        }
        if a.opacity != b.opacity {
            guard safeChannel(fx["visibility"],true) ||
                  MohoReader.VisibilityTape(fx["visibility"]) != nil && MohoReader.styleFlag(raw["animated_layer_effects"],true)
            else { throw Failure.dependency }
            let target = path+["layer_effects","alpha"]
            if try !sparseScalar(a.opacity,b.opacity,nativePerUnit:{ _ in 1 },range:0...1,
                                 channel:fx["alpha"],path:target,label:prefix+"透明度",
                                 read:{ $0.layers[i].anim.opacity },allowSampling:true) {
                try sample([b.opacity],into:fx["alpha"],kind:"Val",path:target,
                           label:prefix+"透明度",read:{ [$0.layers[i].anim.opacity] }) { b.opacity.value(at:$0) }
            }
        }
        if a.switchIndex != b.switchIndex {
            guard new.kind == .switchLayer, (raw["switch_data"] as? String ?? "").isEmpty,
                  raw["switch_interpolation"] as? Bool != true,
                  b.switchIndex.keys.allSatisfy({ $0.editorialLabel == nil }) else { throw Failure.dependency }
            let names = new.childIDs.compactMap { p.layer($0)?.name }
            guard (raw["layers"] as? [Obj])?.compactMap({ $0["name"] as? String }) == names else { throw Failure.structure }
            _ = try MohoSwitch.index(names)
            let rows = try MohoSwitch.entries(b.switchIndex,names:names,fps:p.fps,end:frameCount,
                                              exact:true,denominator:p.frameRateDenominator).rows
            try reserve(frameCount)
            try replace(raw["switch_keys"],kind:"String",path:path+["switch_keys"],
                        frames:rows.map { $0.frame+start-1 },values:rows.map(\.name))
            let count = frameCount, clock = p.frameClock
            checks.append { copy in
                try Self.verify([b.switchIndex],against:[copy.layers[i].anim.switchIndex],count:count,clock:clock)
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
        if old.pointAnimation != new.pointAnimation {
            try deform(i,old:old,new:new,raw:raw,path:path)
            old.pointAnimation = new.pointAnimation
        }
        if old.art != new.art { try colors(i, old:&old, new:new, raw:raw, path:path) }
    }

    /// Geometry writes only existing, unmuted mainline position/weight/angle
    /// channels. Refuse unknown values inside an edited array; outer fields
    /// (including action branches) continue through the original byte splice.
    private func geometryChannel(_ value: Any?, kind: String) throws -> Obj {
        guard let c = value as? Obj, c["type"] as? String == kind,
              Self.off(c["ref"]), Self.off(c["mute"]),
              let frames = c["when"] as? [Any], frames.allSatisfy({ Self.integer($0) != nil }),
              let data = c["val"] as? [Any], let metadata = c["interp"] as? [Obj],
              metadata.allSatisfy({ Set($0.keys).isSubset(of:["h","im","in","s","t","v1","v2"]) }) else {
            throw Failure.dependency
        }
        func finite(_ value: Any) -> Bool {
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
            return number.doubleValue.isFinite
        }
        guard data.allSatisfy({ value in
            if kind == "Val" { return finite(value) }
            guard let xy = value as? Obj, Set(xy.keys) == ["x","y"] else { return false }
            return xy.values.allSatisfy(finite)
        }) else { throw Failure.dependency }
        return c
    }

    /// Invert MohoReader's native cubic construction without rebuilding the
    /// mesh. Store only a position or handle channel whose existing native
    /// evaluation cannot attain the edited sample. Sample keys at the actual
    /// source clock; keep frame-zero setup, neighboring paths and actions.
    private func deform(_ index: Int, old: Layer, new: Layer, raw: Obj, path: Path) throws {
        typealias Slot = MohoReader.GeometrySlot
        guard raw["type"] as? String == "MeshLayer", Self.independent(raw),
              let art = old.art, let next = new.art,
              art.shapes.map(\.commands) == next.shapes.map(\.commands),
              new.pointAnimation?.clothLayout == nil,
              let mesh = raw["mesh"] as? Obj, let points = mesh["points"] as? [Obj],
              let curves = mesh["curves"] as? [Obj], let map = pointGeometry[old.id],
              !map.isEmpty, points.count <= 240_000/frameCount, map.count <= 240_000/frameCount
        else { throw Failure.geometry }

        let clock = p.frameClock, count = frameCount, size = unit
        for key in new.pointAnimation?.keys ?? [] {
            let f = key.time * clock.rate
            guard f.isFinite, f >= 0, f.rounded() < Double(count), abs(f.rounded()-f) < 1e-6 else {
                throw Failure.time
            }
        }
        let rest = PointEditing.points(in:art).map(\.position)
        let oldFrames = (0..<count).map { old.pointAnimation?.positions(at:clock.seconds($0)) ?? rest }
        let wanted = (0..<count).map { new.pointAnimation?.positions(at:clock.seconds($0)) ?? rest }
        guard rest.count == map.count,
              zip(rest,wanted[0]).allSatisfy({ $0.distance(to:$1) <= 1e-8 }) else { throw Failure.geometry }

        let keys = Dictionary(grouping:map.indices,by:{ map[$0] })
        // Never silently separate two visible uses of a shared original
        // anchor or handle. AI can move all uses in a single reviewed plan.
        for indices in keys.values where indices.count > 1 {
            guard wanted.allSatisfy({ frame in
                indices.dropFirst().allSatisfy { frame[$0].distance(to:frame[indices[0]]) <= 1e-7 }
            }) else { throw Failure.sharedPoint }
        }

        let root = path + ["mesh"]
        let start = self.start, frames = Array(start...end), prefix = "图层 \(index+1) · 节点"
        var moved = Set<Int>()
        let anchorSeries = try points.map { item in
            (try MohoReader.Series(item["position"],"x"),try MohoReader.Series(item["position"],"y"))
        }
        let center = Vec2(p.canvasWidth/2,p.canvasHeight/2)
        func toCanvas(_ n: Int, _ frame: Int) -> Vec2 {
            let s = anchorSeries[n]
            return center + Vec2(s.0.at(start+frame),-s.1.at(start+frame))*size
        }
        func goal(_ n: Int, _ frame: Int) -> Vec2 {
            if let slot = keys[.anchor(n)]?.first { return wanted[frame][slot] }
            return toCanvas(n,frame)
        }
        for n in points.indices {
            guard keys[.anchor(n)] != nil,
                  (0..<count).contains(where:{ toCanvas(n,$0).distance(to:goal(n,$0)) > 1e-7 }) else { continue }
            let values: [Obj] = try (0..<count).map { f in
                let v = (goal(n,f)-center)/size
                guard abs(v.x) <= 120, abs(v.y) <= 120 else { throw Failure.geometry }
                return ["x":v.x,"y":-v.y]
            }
            try reserve(count)
            try replace(geometryChannel(points[n]["position"],kind:"Vec2"),kind:"Vec2",
                        path:root+["points",String(n),"position"],frames:frames,values:values)
            moved.insert(n)
        }

        var handles = 0, changedCurves = Set<Int>()
        let definitions = curves.map { $0["points"] as? [Obj] ?? [] }
        for (i,item) in map.enumerated() {
            if case .control(let h) = item,
               moved.contains(h.anchor) || moved.contains(h.previous) || moved.contains(h.next) ||
               (0..<count).contains(where:{ wanted[$0][i].distance(to:oldFrames[$0][i]) > 1e-7 }) {
                changedCurves.insert(h.curve)
            }
        }
        for (i,item) in map.enumerated() {
            guard case .control(let h) = item, keys[item]?.first == i,
                  changedCurves.contains(h.curve) else { continue }
            let node = definitions[h.curve][h.node]
            let angleKey = h.outgoing ? "offset_out" : "offset_in"
            let weightKey = h.outgoing ? "weight_out" : "weight_in"
            let angle = try MohoReader.Series(node[angleKey])
            let weight = try MohoReader.Series(node[weightKey],fallback:1)
            let smooth = try MohoReader.Series(node["smoothness"],limit:4)
            var weights = [Double](), angles = [Double]()
            var changeWeight = false, changeAngle = false
            for f in 0..<count {
                let here = start+f, owner = goal(h.anchor,f)
                let tangent = ((owner-goal(h.previous,f)).normalized + (goal(h.next,f)-owner).normalized).normalized
                let scale = owner.distance(to:goal(h.neighbor,f))*smooth.at(here)
                let v = h.outgoing ? wanted[f][i]-owner : owner-wanted[f][i]
                var a = angle.at(here), w = weight.at(here)
                let original = tangent.rotated(by:-a)*(scale*w)
                if original.distance(to:v) > 1e-7 {
                    guard tangent.length > 1e-10, abs(scale) > 1e-10 else { throw Failure.geometry }
                    // Keep the existing sign when it expresses the same
                    // handle. Zero-length controls need no angle change.
                    let sign = w < 0 ? -1.0 : 1.0
                    w = v.length/abs(scale)*sign
                    if v.length > 1e-10 {
                        let reference = angles.last ?? a
                        let desired = tangent.angle-(v*((scale*w)<0 ? -1 : 1)).angle
                        a = desired + ((reference-desired)/(2 * Double.pi)).rounded() * (2 * Double.pi)
                    }
                    guard abs(w) <= 120, abs(a) <= 120,
                          (tangent.rotated(by:-a)*(scale*w)).distance(to:v) <= 1e-6 else { throw Failure.geometry }
                }
                changeWeight = changeWeight || abs(w-weight.at(here)) > 1e-10
                changeAngle = changeAngle || abs(a-angle.at(here)) > 1e-10
                weights.append(w); angles.append(a)
            }
            if changeWeight || changeAngle {
                _ = try geometryChannel(node["smoothness"],kind:"Val")
                let target = root+["curves",String(h.curve),"points",String(h.node)]
                if changeWeight {
                    try reserve(count)
                    try replace(geometryChannel(node[weightKey],kind:"Val"),kind:"Val",
                                path:target+[weightKey],frames:frames,values:weights)
                }
                if changeAngle {
                    try reserve(count)
                    try replace(geometryChannel(node[angleKey],kind:"Val"),kind:"Val",
                                path:target+[angleKey],frames:frames,values:angles)
                }
                handles += 1
            }
        }
        // A request that changes only key IDs or timings between otherwise
        // identical stationary samples is not an exact writeable native diff.
        guard !moved.isEmpty || handles != 0 else { throw Failure.geometry }
        changes.append("\(prefix) · \(moved.count) 个锚点、\(handles) 个控制柄，\(count) 帧")
        checks.append { copy in
            let layer = copy.layers[index]
            guard let decoded = layer.art, decoded.pointTopology == art.pointTopology,
                  layer.smartShapes?.count == old.smartShapes?.count else { throw Failure.verification }
            let restCopy = PointEditing.points(in:decoded).map(\.position)
            guard restCopy.count == rest.count else { throw Failure.verification }
            for f in 0..<count {
                let sample = layer.pointAnimation?.positions(at:clock.seconds(f)) ?? restCopy
                guard sample.count == rest.count,
                      zip(sample,wanted[f]).allSatisfy({ $0.distance(to:$1) <= 1e-6 }) else { throw Failure.verification }
            }
        }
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
        // Check the actual source, not just the absence of a sampled ink
        // profile (which may also mean that the importer hit a limit).
        lazy var plainPens = Self.hasPlainPenPoints(mesh)
        var edgeOwners:[SourceInkEdge:Int]?
        for j in shapes.indices where art.shapes[j] != target.shapes[j] {
            var before = art.shapes[j]
            let after = target.shapes[j]
            guard let style = shapes[j]["style"] as? Obj else { throw Failure.unsupported }
            let changedFill = before.fillHex != after.fillHex || before.gradient != after.gradient || before.paintStyle != after.paintStyle
            if (before.ink?.hiddenEdges ?? []) != (after.ink?.hiddenEdges ?? []) {
                if edgeOwners == nil { edgeOwners = try Self.sourceInkEdgeOwners(shapes) }
                try strokeEdgeVisibility(i,j,layer:old.id,sourceLayer:raw,prior:&before,next:after,
                                         mesh:mesh,shape:shapes[j],style:style,path:path,owners:edgeOwners!)
            }
            if (before.ink?.keys ?? []) != (after.ink?.keys ?? []) {
                try strokeExposure(i,j,layer:old.id,sourceLayer:raw,prior:&before,next:after,
                                   mesh:mesh,shapes:shapes,path:path)
            }
            if before.strokeHex != after.strokeHex || before.strokeWidth != after.strokeWidth {
                let native = shapes[j]
                let rawOwner = MohoReader.primaryWidthOwner(native) ??
                    MohoReader.primaryWidthOwner(native,localOverride:true)
                if let owner = rawOwner, sourceWidthOnlyStyles.contains(owner),
                   before.styleLinks?.width == after.styleLinks?.width,
                   before.strokeWidth == after.strokeWidth, before.strokeHex != after.strokeHex {
                    let detached = before.styleLinks?.width == nil
                    if detached {
                        // Local-width processing already proved the width
                        // split; do not normalize another source attribute.
                        guard Self.independent(raw), Self.plainPressurePoints(mesh,pointSources[old.id],index:j,
                              shape:before), native["type"] as? String == "Shape",
                              Set(native.keys).isSubset(of:Self.plainNativeShapeFields),
                              Self.integer(native["combo_mode"]) == 0,
                              style["type"] as? String == "Style",
                              Set(style.keys).isSubset(of:Self.plainNativeStyleFields),
                              style["brush_name"] as? String == "",
                              style["name"] as? String == "" else { throw Failure.dependency }
                    }
                    try outlineColorWithMohoWidth(i,j,owner:owner,prior:&before,next:after,
                                                  raw:native,style:style,path:path)
                } else {
                    // Modern unstyled drawings (e.g. Cans) carry both local
                    // values with *neither* override checkbox selected.
                    if shapes[j]["combo_mode"] != nil, before.strokeHex != nil,
                       shapes[j].allSatisfy({ !$0.key.hasPrefix("inherited_style") || $0.value as? String == "" }) {
                        guard plainPens else { throw Failure.dependency }
                        try plainOutline(i,j,prior:before,next:after,raw:shapes[j],style:style,path:path)
                    } else {
                        try outline(i, j, prior: before, next: after, raw: shapes[j], style: style, path: path)
                    }
                    changedWidth = changedWidth || before.strokeWidth != after.strokeWidth
                    before.strokeHex = after.strokeHex
                    before.strokeWidth = after.strokeWidth
                }
            }
            if changedFill, !((after.paintStyle?.keys ?? []).isEmpty),
               VectorSolidFillEdit.keyEligible(before), VectorSolidFillEdit.keyEligible(after),
               shapes[j]["combo_mode"] != nil {
                try localFillAnimation(i,j,layer:raw,prior:&before,next:after,raw:shapes[j],style:style,path:path)
                guard before == after else { throw Failure.unsupported }
                art.shapes[j] = after
                continue
            }
            if changedFill, VectorSolidFillEdit.eligible(before), VectorSolidFillEdit.eligible(after),
               shapes[j]["combo_mode"] != nil || MohoReader.styleFlag(style["define_fill_color"],false) {
                try localStaticFill(i,j,prior:&before,next:after,raw:shapes[j],style:style,path:path)
                guard before == after else { throw Failure.unsupported }
                art.shapes[j] = after
                continue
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
            let clock = p.frameClock
            var slots = Set([0])
            for k in keys {
                let f = k.time * clock.rate
                guard f.isFinite, abs(f.rounded()-f) < 1e-6, f >= 0, f.rounded() < Double(frameCount) else { throw Failure.time }
                slots.insert(Int(f.rounded()))
            }
            let offsets = slots.sorted()
            let base = after.gradient?.fromHex ?? after.fillHex
            func color(_ s: VectorShape, _ t: Double) -> String {
                s.paintStyle?.sample(at:t).fromHex ?? s.gradient?.fromHex ?? s.fillHex
            }
            let values: [Obj] = try offsets.map { f in
                let hex = color(after,clock.seconds(f))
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
                    let t = clock.seconds(f)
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

    private struct SourceInkEdge:Hashable {
        let curve:Int
        let node:Int
    }

    private struct SourceInkPair:Hashable {
        let lo:Int
        let hi:Int
        init(_ a:Int,_ b:Int) { lo = min(a,b); hi = max(a,b) }
    }

    private static func sourceInkEdges(_ shape:Obj) throws -> [SourceInkEdge] {
        guard let edge = shape["edges"] as? Obj, Set(edge.keys) == ["curve","segment","flag"],
              let curves = edge["curve"] as? [Any], let segments = edge["segment"] as? [Any],
              let flags = edge["flag"] as? [Any], curves.count <= 65_536,
              curves.count == segments.count, flags.count == curves.count,
              flags.allSatisfy({ Self.integer($0).map { (0...1).contains($0) } == true })
        else { throw Failure.dependency }
        return try zip(curves,segments).map { c,n in
            guard let curve = Self.integer(c), let node = Self.integer(n), curve >= 0, node >= 0 else { throw Failure.dependency }
            return SourceInkEdge(curve:curve,node:node)
        }
    }

    private static func sourceInkEdgeOwners(_ shapes:[Obj]) throws -> [SourceInkEdge:Int] {
        var result = [SourceInkEdge:Int](), slots = 0
        for shape in shapes {
            let edges = try sourceInkEdges(shape)
            slots += edges.count
            guard slots <= 65_536 else { throw Failure.budget }
            for key in edges { result[key,default:0] += 1 }
        }
        return result
    }

    /// Imported path commands use the incoming/destination convention.
    /// Match its two raw anchor indices even if the path traverses an edge
    /// backward. A cubic that returns home already covers its closing edge;
    /// its zero-length .close marker must never alias another Moho slot.
    private func strokeEdgeVisibility(_ i:Int,_ j:Int,layer:UUID,sourceLayer:Obj,prior:inout VectorShape,
                                      next:VectorShape,mesh:Obj,shape:Obj,style:Obj,path:Path,
                                      owners:[SourceInkEdge:Int]) throws {
        let existing = prior.ink ?? InkProfile(), desired = next.ink ?? InkProfile()
        let old = Set(existing.hiddenEdges), new = Set(desired.hiddenEdges), changed = old.symmetricDifference(new)
        let selectors = shape.filter { $0.key.hasPrefix("inherited_style") && ($0.value as? String) != "" }
        if !selectors.isEmpty {
            guard let owner = MohoReader.primaryWidthOwner(shape) ?? MohoReader.primaryWidthOwner(shape,localOverride:true),
                  sourceWidthOnlyStyles.contains(owner) else { throw Failure.dependency }
        }
        guard Self.independent(sourceLayer), prior.strokeWidth > 0, prior.strokeHex != nil,
              prior.liquidMode == .normal, next.liquidMode == .normal,
              prior.commands == next.commands, (1...128).contains(changed.count),
              shape["type"] as? String == "Shape", Set(shape.keys).isSubset(of:Self.plainNativeShapeFields),
              Self.integer(shape["combo_mode"]) == 0, MohoReader.styleFlag(shape["has_outline"],true),
              style["type"] as? String == "Style", Set(style.keys).isSubset(of:Self.plainNativeStyleFields),
              style["brush_name"] as? String == "",
              let refs = pointSources[layer].flatMap({ $0.indices.contains(j) ? $0[j] : nil }),
              refs.count == prior.commands.count, refs.count <= 2048,
              let curves = mesh["curves"] as? [Obj] else { throw Failure.dependency }
        var map = [SourceInkPair:[SourceInkEdge]](), sourceBits = [SourceInkEdge:Bool]()
        // Only attributable ordinary curve nodes. A reference to another
        // curve's profile changes the meaning of the local stroke.
        for edge in try Self.sourceInkEdges(shape) {
            guard curves.indices.contains(edge.curve) else { throw Failure.dependency }
            let curve = curves[edge.curve]
            guard curve["type"] as? String == "Curve", curve["profile_layer_uuid"] as? String == "",
                  Self.integer(curve["profile_curve_id"]) == -1,
                  let nodes = curve["points"] as? [Obj], (2...2048).contains(nodes.count),
                  Self.integer(curve["num_points"]) == nodes.count, nodes.indices.contains(edge.node),
                  MohoReader.styleFlag(curve["closed"],false) || MohoReader.styleFlag(curve["closed"],true)
            else { throw Failure.dependency }
            let successor = edge.node+1
            guard nodes.indices.contains(successor) || MohoReader.styleFlag(curve["closed"],true),
                  let from = Self.integer(nodes[edge.node]["point"]),
                  let to = Self.integer(nodes[successor % nodes.count]["point"]),
                  let on = nodes[edge.node]["segments_on"] as? Bool,
                  MohoReader.styleFlag(nodes[edge.node]["segments_on"],on)
            else { throw Failure.dependency }
            map[SourceInkPair(from,to),default:[]].append(edge)
            sourceBits[edge] = on
        }
        var written = Set<SourceInkEdge>()
        for command in changed.sorted() {
            guard command > 0, refs.indices.contains(command), refs[command-1] != refs[command],
                  let list = map[SourceInkPair(refs[command-1],refs[command])], list.count == 1,
                  let edge = list.first, owners[edge] == 1, written.insert(edge).inserted,
                  sourceBits[edge] == !old.contains(command) else { throw Failure.sharedPoint }
            if case .move = prior.commands[command] { throw Failure.dependency }
            try splice.replace(path+["mesh","curves",String(edge.curve),"points",String(edge.node),"segments_on"],!new.contains(command))
        }
        var rest = existing
        rest.hiddenEdges = desired.hiddenEdges
        prior.ink = rest == InkProfile() ? nil : rest
        changes.append("图层 \(i+1) · 形状 \(j+1) · 描边显隐 \(changed.count) 段，保留填色")
        checks.append { copy in
            guard let shapes = copy.layers[i].art?.shapes, shapes.indices.contains(j),
                  shapes[j].ink?.hiddenEdges ?? [] == desired.hiddenEdges else { throw Failure.verification }
        }
    }

    /// Moho stores the endpoints per *curve*, not per painted shape.
    /// Only map one whole, forward, open path with sole painted ownership.
    private func strokeExposure(_ i:Int,_ j:Int,layer:UUID,sourceLayer:Obj,prior:inout VectorShape,
                                next:VectorShape,mesh:Obj,shapes:[Obj],path:Path) throws {
        let shape = shapes[j], old = prior.ink ?? InkProfile()
        guard let wanted = next.ink, !wanted.keys.isEmpty, wanted.keys.count <= 512 else { throw Failure.invalidTrack }
        var rest = wanted
        rest.keys = old.keys
        guard rest == old, !old.hasNoise, prior.opacity == 1,
              prior.strokeWidth > 0, prior.strokeHex != nil, old.hiddenEdges.isEmpty,
              prior.commands == next.commands, next.liquidMode == .normal,
              MohoReader.styleFlag(shape["has_outline"],true), MohoReader.styleFlag(shape["has_fill"],false),
              Self.integer(shape["combo_mode"]) == 0, Self.independent(sourceLayer),
              let style = shape["style"] as? Obj, style["brush_name"] as? String == "",
              let edges = shape["edges"] as? Obj, let ids = edges["curve"] as? [Int], let c = ids.first,
              !ids.isEmpty, ids.allSatisfy({ $0 == c }), let segments = edges["segment"] as? [Int],
              let curves = mesh["curves"] as? [Obj], curves.indices.contains(c),
              let flags = edges["flag"] as? [Int], flags.count == ids.count, flags.allSatisfy({ $0 == 1 }),
              let refs = (pointSources[layer]).flatMap({ $0.indices.contains(j) ? $0[j] : nil }),
              !p.layers.contains(where:{ $0.pathFollow?.guide == layer && $0.pathFollow?.shape == j })
        else { throw Failure.dependency }
        let curve = curves[c]
        guard let nodes = curve["points"] as? [Obj], (2...2048).contains(nodes.count),
              Self.integer(curve["num_points"]) == nodes.count, curve["type"] as? String == "Curve",
              MohoReader.styleFlag(curve["closed"],false),
              Set(curve.keys).isSubset(of:["type","num_points","closed","profile_layer_uuid","profile_curve_id","profile_repeat",
                                           "points","start_percent","end_percent"]),
              curve["profile_layer_uuid"] as? String == "", Self.integer(curve["profile_curve_id"]) == -1,
              segments == Array(0..<nodes.count-1), ids.count == segments.count,
              nodes.allSatisfy({ MohoReader.styleFlag($0["segments_on"],true) }),
              refs == nodes.compactMap({ Self.integer($0["point"]) }), refs.count == nodes.count,
              shapes.enumerated().allSatisfy({ row in
                  if row.offset == j { return true }
                  guard let e = row.element["edges"] as? Obj, let indices = e["curve"] as? [Int] else { return false }
                  return !indices.contains(c)
              }) else { throw Failure.dependency }

        let clock = p.frameClock, count = frameCount
        var frames = [Int]()
        for key in wanted.keys {
            let f = key.time * clock.rate
            guard f.isFinite, f >= 0, f.rounded() < Double(count), abs(f.rounded()-f) < 1e-6,
                  key.route == .serial, key.spacing == 0, key.widthScale == 1 else { throw Failure.time }
            frames.append(start+Int(f.rounded()))
        }
        guard frames.first == start, zip(frames,frames.dropFirst()).allSatisfy({ $0 < $1 }) else { throw Failure.time }
        try reserve(count)
        let root = path+["mesh","curves",String(c)]
        func write(_ name:String, _ kp:KeyPath<InkKey,Double>) throws -> Bool {
            guard let ch = curve[name] as? Obj, ch["type"] as? String == "Val",
                  Set(ch.keys).isSubset(of:["type","ref","mute","when","val","interp"]),
                  MohoReader.styleFlag(ch["ref"],false), MohoReader.styleFlag(ch["mute"],false),
                  let frameValues = ch["when"] as? [Any],
                  frameValues.first.flatMap({ Self.integer($0) }) == 0,
                  frameValues.allSatisfy({ Self.integer($0) != nil }),
                  let values = ch["val"] as? [NSNumber], values.count == frameValues.count,
                  let modes = ch["interp"] as? [Obj], modes.count == values.count,
                  values.allSatisfy({ CFGetTypeID($0) != CFBooleanGetTypeID() && $0.doubleValue.isFinite })
            else { throw Failure.dependency }
            let original = frameValues.compactMap { Self.integer($0) }
            guard original.count <= 2048, zip(original,original.dropFirst()).allSatisfy({ $0 < $1 }),
                  original.dropFirst().allSatisfy({ (start...sourceEnd).contains($0) }),
                  original.count == 1 || original[1] == start,
                  modes.allSatisfy({ Self.integer($0["im"]) == 1 && Set($0.keys).isSubset(of:Set(interp.keys)) }),
                  values.dropFirst().allSatisfy({ (0...1).contains($0.doubleValue) })
            else { throw Failure.dependency }
            guard (0..<count).contains(where:{ f in
                abs(old.sample(at:clock.seconds(f))[keyPath:kp]-wanted.sample(at:clock.seconds(f))[keyPath:kp]) > 1e-9
            }) else { return false }
            let path = root+[name], target = wanted.keys.map { $0[keyPath:kp] }
            if original.dropFirst().elementsEqual(frames) {
                for (k,v) in target.enumerated() where v != values[k+1].doubleValue {
                    try splice.replace(path+["val",String(k+1)],v)
                }
            } else {
                try splice.replaceArrayTail(path+["when"],frames.map { $0 as Any })
                try splice.replaceArrayTail(path+["val"],target.map { $0 as Any })
                try splice.replaceArrayTail(path+["interp"],Array(repeating:interp as Any,count:frames.count))
            }
            return true
        }
        let head = try write("start_percent",\.start)
        let tail = try write("end_percent",\.end)
        guard head || tail else { throw Failure.unsupported }
        prior.ink = wanted
        let authored = wanted
        let affected = head && tail ? "起点／终点" : head ? "起点" : "终点"
        changes.append("图层 \(i+1) · 曲线 \(c+1) · 描边显露" + affected)
        checks.append { copy in
            guard let shapes = copy.layers[i].art?.shapes, shapes.indices.contains(j),
                  var read = shapes[j].ink else { throw Failure.verification }
            for f in 0..<count {
                let t = clock.seconds(f), a = read.sample(at:t), b = authored.sample(at:t)
                guard abs(a.start-b.start) <= 1e-8 && abs(a.end-b.end) <= 1e-8 &&
                      a.widthScale == b.widthScale && a.route == b.route else { throw Failure.verification }
            }
            read.keys = authored.keys
            guard read == authored else { throw Failure.verification }
        }
    }

    private static let plainNativeStyleFields:Set<String> = [
        "type","name","uuid","define_fill_color","fill_color","define_line_width","line_width","define_line_col","line_color",
        "line_caps","brush_name","brush_align","brush_jitter","brush_spacing","brush_angle_drift","brush_randomize",
        "brush_merged_alpha","brush_tint","brush_rand_order","brush_size_amp","brush_size_scale","brush_random_interval"
    ]
    private static let plainNativeShapeFields:Set<String> = [
        "type","name","id","selected","has_fill","has_outline","fill_allowed","combo_mode","combo_blend_anim","effect_scale",
        "effect_rotation","effect_offset","3d_thickness","edges","style","inherited_style_uuid","inherited_style_name",
        "inherited_style2_name"
    ]

    private static func hasPlainPenPoints(_ mesh:Obj) -> Bool {
        guard let points = mesh["points"] as? [Obj], !points.isEmpty else { return false }
        return points.allSatisfy { point in
            guard MohoReader.styleFlag(point["colored"],false),
                  let width = point["width"] as? Obj, width["type"] as? String == "Val",
                  staticPenChannel(width), let values = width["val"] as? [NSNumber],
                  values.count == 1, CFGetTypeID(values[0]) != CFBooleanGetTypeID() else { return false }
            return values[0].doubleValue == 1
        }
    }

    /// Pair existing source anchors with the exact command indices used
    /// by the importer. Refuse hidden animation, coloured points or lost
    /// pressure stops rather than treating a lossy import as uniform ink.
    private static func plainPressurePoints(_ mesh:Obj,_ refs:[[Int]]?,index:Int,shape:VectorShape) -> Bool {
        guard let refs, refs.indices.contains(index), let points = mesh["points"] as? [Obj],
              refs[index].count == shape.commands.count, shape.strokeWidth > 0 else { return false }
        var ratios = [Int:Double]()
        for n in Set(refs[index]) {
            guard points.indices.contains(n), MohoReader.styleFlag(points[n]["colored"],false),
                  let width = points[n]["width"] as? Obj, width["type"] as? String == "Val",
                  staticPenChannel(width), let values = width["val"] as? [NSNumber], values.count == 1,
                  CFGetTypeID(values[0]) != CFBooleanGetTypeID(),
                  (0...512/shape.strokeWidth).contains(values[0].doubleValue)
            else { return false }
            ratios[n] = values[0].doubleValue
        }
        let stops = shape.ink?.stops ?? []
        let recorded = Set(stops.map(\.command))
        guard stops.count == recorded.count, stops.allSatisfy({ stop in
            guard stop.time == nil, refs[index].indices.contains(stop.command),
                  let ratio = ratios[refs[index][stop.command]], abs(ratio-1) > 1e-9 else { return false }
            return abs(stop.width-ratio*shape.strokeWidth) <= 1e-7 && stop.width < 512
        }) else { return false }
        // Import maps only visible contour anchors; a closing cubic can
        // repeat the opening anchor before close without a duplicate pen.
        var first:Int?
        for k in shape.commands.indices {
            let command = shape.commands[k], slot = refs[index][k]
            if case .close = command { first = nil; continue }
            if case .move = command { first = slot }
            else if slot == first, k + 1 < shape.commands.count, shape.commands[k+1] == .close { continue }
            guard let ratio = ratios[slot], recorded.contains(k) == (abs(ratio-1) > 1e-9) else { return false }
        }
        return true
    }

    private static func staticPenChannel(_ channel:Obj) -> Bool {
        guard Set(channel.keys).isSubset(of:["type","ref","mute","when","val","interp"]),
              MohoReader.styleFlag(channel["ref"],false), MohoReader.styleFlag(channel["mute"],false),
              let frames = channel["when"] as? [Any], frames.count == 1,
              integer(frames[0]) == 0, (channel["interp"] as? [Obj])?.count == 1 else { return false }
        return true
    }

    /// Unlinked native pen: promote only the requested attribute(s), and
    /// never normalize a channel merely because its source decimal has
    /// more precision than the imported byte. Both flags may already be on.
    private func plainOutline(_ i:Int,_ j:Int,prior:VectorShape,next:VectorShape,
                              raw:Obj,style:Obj,path:Path) throws {
        guard raw["type"] as? String == "Shape", Set(raw.keys).isSubset(of:Self.plainNativeShapeFields),
              Self.integer(raw["combo_mode"]) == 0, MohoReader.styleFlag(raw["has_outline"],true),
              style["type"] as? String == "Style", Set(style.keys).isSubset(of:Self.plainNativeStyleFields),
              style["brush_name"] as? String == "", style["name"] as? String == "",
              ["define_line_width","define_line_col"].allSatisfy({
                  MohoReader.styleFlag(style[$0],true) || MohoReader.styleFlag(style[$0],false)
              }), prior.styleLinks == nil, next.styleLinks == nil, prior.opacity == 1, next.opacity == 1,
              prior.ink == nil, next.ink == nil,
              let width = style["line_width"] as? NSNumber, CFGetTypeID(width) != CFBooleanGetTypeID(),
              prior.strokeWidth > 0, width.doubleValue * p.canvasHeight == prior.strokeWidth,
              (0.01...512).contains(next.strokeWidth), next.strokeWidth <= 2 * p.canvasHeight,
              let from = prior.strokeHex.flatMap(VectorOutlineEdit.rgba),
              let to = next.strokeHex.flatMap(VectorOutlineEdit.rgba),
              let channel = style["line_color"] as? Obj, channel["type"] as? String == "Color",
              Self.staticPenChannel(channel), let values = channel["val"] as? [Obj], values.count == 1,
              Set(values[0].keys) == ["r","g","b","a"], values[0].values.allSatisfy({ value in
                  guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return false }
                  return (0...1).contains(n.doubleValue)
              }), VectorOutlineEdit.rgba(try MohoReader.color(values[0])) == from,
              from != to || prior.strokeWidth != next.strokeWidth else { throw Failure.dependency }
        let key = path+["mesh","shapes",String(j),"style"]
        if from != to {
            if MohoReader.styleFlag(style["define_line_col"],false) { try splice.replace(key+["define_line_col"],true) }
            for (name,a,b) in [("r",from.r,to.r),("g",from.g,to.g),("b",from.b,to.b),("a",from.a,to.a)]
                where a != b {
                try splice.replace(key+["line_color","val","0",name],b)
            }
        }
        if prior.strokeWidth != next.strokeWidth {
            if MohoReader.styleFlag(style["define_line_width"],false) { try splice.replace(key+["define_line_width"],true) }
            try splice.replace(key+["line_width"],next.strokeWidth/p.canvasHeight)
        }
        let label = from == to ? "线宽" : prior.strokeWidth == next.strokeWidth ? "描边色" : "描边色和线宽"
        changes.append("图层 \(i+1) · 形状 \(j+1) · 独立静态" + label)
        checks.append { copy in
            guard let shapes = copy.layers[i].art?.shapes, shapes.indices.contains(j),
                  shapes[j].styleLinks == nil, shapes[j].ink == nil,
                  shapes[j].strokeHex.flatMap(VectorOutlineEdit.rgba) == to,
                  abs(shapes[j].strokeWidth-next.strokeWidth) <= 1e-7 else { throw Failure.verification }
        }
    }

    /// Edit the actual mainline Color channel. The setup slot and any
    /// untouched visible keys keep their original precision/byte spelling.
    private func localFillAnimation(_ i:Int,_ j:Int,layer:Obj,prior:inout VectorShape,next:VectorShape,
                                    raw:Obj,style:Obj,path:Path) throws {
        let selectors = raw.filter { $0.key.hasPrefix("inherited_style") && ($0.value as? String) != "" }
        if !selectors.isEmpty {
            guard let owner = MohoReader.primaryWidthOwner(raw) ?? MohoReader.primaryWidthOwner(raw,localOverride:true),
                  sourceWidthNoFillStyles.contains(owner), prior.styleLinks?.width == next.styleLinks?.width,
                  prior.styleLinks?.width == nil || prior.styleLinks?.width == owner else { throw Failure.dependency }
        }
        guard end == sourceEnd, Self.independent(layer),
              raw["type"] as? String == "Shape", Set(raw.keys).isSubset(of:Self.plainNativeShapeFields),
              Self.integer(raw["combo_mode"]) == 0, MohoReader.styleFlag(raw["has_fill"],true),
              MohoReader.styleFlag(raw["fill_allowed"],true),
              style["type"] as? String == "Style", Set(style.keys).isSubset(of:Self.plainNativeStyleFields),
              style["name"] as? String == "",
              MohoReader.styleFlag(style["define_fill_color"],true) || MohoReader.styleFlag(style["define_fill_color"],false),
              let channel = style["fill_color"] as? Obj, channel["type"] as? String == "Color",
              Set(channel.keys).isSubset(of:["type","ref","mute","when","val","interp"]),
              MohoReader.styleFlag(channel["ref"],false), MohoReader.styleFlag(channel["mute"],false),
              let times = channel["when"] as? [Int], let values = channel["val"] as? [Obj],
              let timing = channel["interp"] as? [Obj], !times.isEmpty, times.count <= 513,
              times.count == values.count, times.count == timing.count,
              times.first == 0, zip(times,times.dropFirst()).allSatisfy({ $0 < $1 }),
              times.dropFirst().allSatisfy({ (start...end).contains($0) }),
              times.count == 1 || times.dropFirst().first == start,
              // The dormant frame-zero setup from Kusi/Cans carries
              // different interpolation defaults; the visible first key
              // below isolates those defaults from the authored interval.
              Set(timing[0].keys) == Set(interp.keys), Self.integer(timing[0]["in"]) == 0,
              [1,3].contains(Self.integer(timing[0]["im"]) ?? -1),
              Self.integer(timing[0]["h"]) == 0, Self.integer(timing[0]["t"]) == 0,
              MohoReader.styleFlag(timing[0]["s"],false),
              timing.dropFirst().allSatisfy({ NSDictionary(dictionary:$0) == NSDictionary(dictionary:interp) }),
              values.allSatisfy({ item in
                  Set(item.keys) == ["r","g","b","a"] && item.values.allSatisfy({
                      guard let n = $0 as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return false }
                      return (0...1).contains(n.doubleValue)
                  })
              }), let desired = next.paintStyle, !desired.keys.isEmpty, desired.keys.count <= 512,
              next.fillHex == prior.fillHex, try MohoReader.color(values[0]) == prior.fillHex
        else { throw Failure.dependency }
        let old = prior.paintStyle?.keys ?? []
        guard old.count == times.count-1, old.isEmpty || old.first?.time == 0,
              old.isEmpty || MohoReader.styleFlag(style["define_fill_color"],true) else { throw Failure.dependency }
        let clock = p.frameClock
        for (index,key) in old.enumerated() {
            guard key.time == clock.seconds(times[index+1]-start),
                  key.gradient.fromHex == (try MohoReader.color(values[index+1])) else { throw Failure.dependency }
        }
        let rows = try desired.keys.map { key -> (Int,String) in
            let frame = (key.time * clock.rate).rounded()
            guard let slot = Int(exactly:frame), slot >= 0, slot < frameCount,
                  clock.seconds(slot) == key.time else { throw Failure.time }
            return (start+slot,key.gradient.fromHex)
        }
        let targets = Dictionary(uniqueKeysWithValues:rows)
        guard Set(times.dropFirst()).isSubset(of:targets.keys), rows.first?.0 == start,
              rows.first?.1 == prior.fillHex else { throw Failure.dependency }
        let stylePath = path+["mesh","shapes",String(j),"style"]
        let key = stylePath+["fill_color"]
        if MohoReader.styleFlag(style["define_fill_color"],false) {
            try splice.replace(stylePath+["define_fill_color"],true)
        }
        var inserts = [Int:[(Int,Obj)]](), cursor = 0
        for (frame,hex) in rows {
            while cursor+1 < times.count, times[cursor+1] <= frame { cursor += 1 }
            let color = HexColor.parse(hex)
            if times[cursor] == frame {
                let source = HexColor.parse(try MohoReader.color(values[cursor]))
                for (name,before,after) in [("r",source.r,color.r),("g",source.g,color.g),
                                            ("b",source.b,color.b),("a",source.a,color.a)] where before != after {
                    try splice.replace(key+["val",String(cursor),name],after)
                }
            } else {
                let item:Obj = frame == start ? values[0] : ["r":color.r,"g":color.g,"b":color.b,"a":color.a]
                inserts[cursor,default:[]].append((frame,item))
            }
        }
        if !inserts.isEmpty {
            try splice.insertArray(key+["when"],after:inserts.mapValues { $0.map { $0.0 } })
            try splice.insertArray(key+["val"],after:inserts.mapValues { $0.map { $0.1 } })
            try splice.insertArray(key+["interp"],after:inserts.mapValues { $0.map { _ in interp } })
        }
        prior.gradient = next.gradient; prior.paintStyle = next.paintStyle
        let frames = frameCount, base = next.fillHex
        try reserve(frames)
        changes.append("图层 \(i+1) · 形状 \(j+1) · 连续纯色 RGBA · \(rows.count) 键，保留设置色")
        checks.append { copy in
            guard let shapes = copy.layers[i].art?.shapes, shapes.indices.contains(j),
                  let read = shapes[j].paintStyle, read == desired, shapes[j].fillHex == base,
                  shapes[j].gradient == desired.base else { throw Failure.verification }
            for frame in 0..<frames {
                let t = clock.seconds(frame)
                guard read.sample(at:t) == desired.sample(at:t) else { throw Failure.verification }
            }
        }
    }

    /// The official flat-color Shape stores its local swatch even when the
    /// override box is off. Only a proven unowned fill can promote that swatch;
    /// never guess whether a second style, fill effect or live color owns it.
    private func localStaticFill(_ i:Int,_ j:Int,prior:inout VectorShape,next:VectorShape,
                                 raw:Obj,style:Obj,path:Path) throws {
        let selectors = raw.filter { $0.key.hasPrefix("inherited_style") && ($0.value as? String) != "" }
        if !selectors.isEmpty {
            guard let owner = MohoReader.primaryWidthOwner(raw) ?? MohoReader.primaryWidthOwner(raw,localOverride:true),
                  sourceWidthNoFillStyles.contains(owner), prior.styleLinks?.width == next.styleLinks?.width,
                  prior.styleLinks?.width == nil || prior.styleLinks?.width == owner else { throw Failure.dependency }
        }
        guard raw["type"] as? String == "Shape", Set(raw.keys).isSubset(of:Self.plainNativeShapeFields),
              Self.integer(raw["combo_mode"]) == 0, MohoReader.styleFlag(raw["has_fill"],true),
              MohoReader.styleFlag(raw["fill_allowed"],true),
              style["type"] as? String == "Style", Set(style.keys).isSubset(of:Self.plainNativeStyleFields),
              MohoReader.styleFlag(style["define_fill_color"],true) || MohoReader.styleFlag(style["define_fill_color"],false),
              prior.opacity == 1, next.opacity == 1, prior.styleLinks?.fill == nil, next.styleLinks?.fill == nil,
              let old = VectorSolidFillEdit.color(prior.fillHex), let target = VectorSolidFillEdit.color(next.fillHex),
              old != target, let channel = style["fill_color"] as? Obj, channel["type"] as? String == "Color",
              Set(channel.keys).isSubset(of:["type","ref","mute","when","val","interp"]),
              MohoReader.styleFlag(channel["ref"],false), MohoReader.styleFlag(channel["mute"],false),
              channel["when"] as? [Int] == [0], let values = channel["val"] as? [Obj], values.count == 1,
              Set(values[0].keys) == ["r","g","b","a"],
              values[0].values.allSatisfy({ value in
                  guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return false }
                  return (0...1).contains(n.doubleValue)
              }),
              VectorSolidFillEdit.color(try MohoReader.color(values[0])) == old else { throw Failure.dependency }
        let key = path+["mesh","shapes",String(j),"style"]
        if MohoReader.styleFlag(style["define_fill_color"],false) { try splice.replace(key+["define_fill_color"],true) }
        // An unchanged channel may have any old decimal spelling that maps
        // to the same 8-bit color. Do not "normalize" the original's bytes.
        for (name,before,after) in [("r",old.r,target.r),("g",old.g,target.g),("b",old.b,target.b),("a",old.a,target.a)]
            where before != after {
            try splice.replace(key+["fill_color","val","0",name],after)
        }
        prior.fillHex = next.fillHex
        let desired = prior
        changes.append("图层 \(i+1) · 形状 \(j+1) · 本地静态填色，保留描边")
        checks.append { copy in
            guard let shapes = copy.layers[i].art?.shapes, shapes.indices.contains(j) else { throw Failure.verification }
            var read = shapes[j]
            guard VectorSolidFillEdit.color(read.fillHex) == target, read.styleLinks == desired.styleLinks,
                  abs(read.strokeWidth-desired.strokeWidth) <= 1e-7 else { throw Failure.verification }
            read.fillHex = desired.fillHex
            // Changing a named width in the same reviewed transaction can
            // regroup insignificant relative pressure multiplications.
            if let want = desired.ink, var got = read.ink {
                guard want.stops.count == got.stops.count else { throw Failure.verification }
                for k in got.stops.indices {
                    guard abs(got.stops[k].width-want.stops[k].width) <= 1e-7 else { throw Failure.verification }
                    got.stops[k].width = want.stops[k].width
                }
                read.ink = got
            }
            let links = read.styleLinks
            read.strokeWidth = desired.strokeWidth
            read.styleLinks = links
            guard read == desired else { throw Failure.verification }
        }
    }

    /// A color swatch is independent of the selected primary Moho width
    /// style. Validate both existing channels; never guess a color owner or
    /// emit authored per-node colors as if they belonged to the swatch.
    private func outlineColorWithMohoWidth(_ i:Int,_ j:Int,owner:UUID,prior:inout VectorShape,
                                            next:VectorShape,raw:Obj,style:Obj,path:Path) throws {
        let inherited = prior.styleLinks?.width
        guard inherited == nil || inherited == owner, inherited == next.styleLinks?.width,
              MohoReader.primaryWidthOwner(raw) == owner || MohoReader.primaryWidthOwner(raw,localOverride:true) == owner,
              prior.strokeWidth > 0, prior.opacity == 1, next.opacity == 1,
              let oldColor = prior.strokeHex, let base = VectorOutlineEdit.rgba(oldColor),
              let color = next.strokeHex, let rgba = VectorOutlineEdit.rgba(color), base != rgba,
              MohoReader.styleFlag(style["define_line_col"],true) || MohoReader.styleFlag(style["define_line_col"],false),
              let channel = style["line_color"] as? Obj, channel["type"] as? String == "Color",
              Self.staticPenChannel(channel), let values = channel["val"] as? [Obj], values.count == 1,
              Set(values[0].keys) == ["r","g","b","a"], values[0].values.allSatisfy({ value in
                  guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return false }
                  return (0...1).contains(n.doubleValue)
              }),
              VectorOutlineEdit.rgba(try MohoReader.color(values[0])) == base,
              (prior.ink?.stops ?? []).allSatisfy({ VectorOutlineEdit.rgba($0.hex) == base })
        else { throw Failure.dependency }
        let ink = VectorOutlineEdit.recoloredPressure(prior.ink,from:oldColor,to:color)
        guard ink == next.ink else { throw Failure.dependency }
        let key = path+["mesh","shapes",String(j),"style"]
        if MohoReader.styleFlag(style["define_line_col"],false) {
            try splice.replace(key+["define_line_col"],true)
        }
        for (component,a,b) in [("r",base.r,rgba.r),("g",base.g,rgba.g),("b",base.b,rgba.b),("a",base.a,rgba.a)]
            where a != b {
            try splice.replace(key+["line_color","val","0",component],b)
        }
        prior.ink = ink
        prior.strokeHex = color
        let label = inherited == nil ? "本地描边色，保留压力" : "本地描边色，继承线宽不变"
        changes.append("图层 \(i+1) · 形状 \(j+1) · " + label)
        checks.append { copy in
            guard let shapes = copy.layers[i].art?.shapes, shapes.indices.contains(j),
                  let actual = shapes[j].strokeHex, VectorOutlineEdit.rgba(actual) == rgba,
                  shapes[j].styleLinks?.width == inherited, abs(shapes[j].strokeWidth-next.strokeWidth) <= 1e-7
            else { throw Failure.verification }
            // A parallel edit of the shared width may change the order of
            // normalized-scalar multiplication by a rounding unit only.
            var actualInk = shapes[j].ink
            if var actual = actualInk, let ink {
                guard actual.stops.count == ink.stops.count else { throw Failure.verification }
                for k in actual.stops.indices {
                    guard abs(actual.stops[k].width-ink.stops[k].width) <= 1e-7 else { throw Failure.verification }
                    actual.stops[k].width = ink.stops[k].width
                }
                actualInk = actual
            }
            guard actualInk == ink else { throw Failure.verification }
        }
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

    private func smartActionPair(_ channel:Obj,name:String,kind:String) throws -> (Int,Obj,[Int],[Any])? {
        guard channel["type"] as? String == kind, MohoReader.styleFlag(channel["ref"],false),
              MohoReader.styleFlag(channel["mute"],false),
              let actions = channel["actions"] as? [Obj], actions.count <= 256 else { throw Failure.dependency }
        let found = actions.enumerated().filter { $0.element["name"] as? String == name }
        guard !found.isEmpty else { return nil }
        guard found.count == 1, let action = found.first, Set(action.element.keys) == ["name","pose"],
              let pose = action.element["pose"] as? Obj, pose["type"] as? String == kind,
              Set(pose.keys) == ["type","ref","mute","when","val","interp"],
              MohoReader.styleFlag(pose["ref"],false), MohoReader.styleFlag(pose["mute"],false),
              let frames = pose["when"] as? [Any], frames.count == 2, Self.integer(frames[0]) == 0,
              let last = Self.integer(frames[1]), last > 0,
              last <= MohoPreflight.maximumActionLastFrame(p.frameClock),
              let values = pose["val"] as? [Any], values.count == 2,
              let shape = pose["interp"] as? [Obj], shape.count == 2,
              shape.allSatisfy({ k in
                  Set(k.keys) == Set(interp.keys) && Self.integer(k["im"]) == 1 && Self.integer(k["in"]) == 1 &&
                  Self.integer(k["h"]) == 0 && Self.integer(k["t"]) == 0 && MohoReader.styleFlag(k["s"],false) &&
                  Self.smartValue(k["v1"],limit:2) == 0.1 && Self.smartValue(k["v2"],limit:2) == 0.5
              }) else { throw Failure.dependency }
        return (action.offset,pose,[0,last],values)
    }

    private static func smartValue(_ x:Any?,limit:Double) -> Double? {
        guard let n = x as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              n.doubleValue.isFinite, abs(n.doubleValue) <= limit else { return nil }
        return n.doubleValue
    }

    /// The importer models a Smart Bone's own relative position row as an
    /// ordinary editable action clip, not a live position dial. Write only
    /// a linear existing endpoint in that exact source row. The native
    /// driver, action setup, companion component and mainline stay intact.
    private func ordinarySourceActions(_ base:inout Project,_ desired:Project) throws {
        guard let before = base.actions, let after = desired.actions,
              before.count == after.count else { throw Failure.dependency }
        for (old,new) in zip(before,after) where old != new {
            guard old.name == new.name, old.name.utf8.count <= 64, old.duration == new.duration,
                  old.layers.isEmpty, new.layers.isEmpty, old.bones.count == 1, new.bones.count == 1,
                  let (id,previous) = old.bones.first, let requested = new.bones[id],
                  let index = p.bones.firstIndex(where:{ $0.id == id }), index < sourceBones.count else { throw Failure.dependency }
            var mask = requested
            mask.x = previous.x; mask.y = previous.y
            guard mask == previous else { throw Failure.unsupported }
            let (bone,path,driven) = sourceBones[index], rest = p.bones[index]
            guard !driven, let title = bone["name"] as? String, title == rest.name, old.name == title,
                  sourceBones.filter({ $0.0["name"] as? String == title }).count == 1,
                  let position = bone["anim_pos"] as? Obj, let angle = bone["anim_angle"] as? Obj,
                  let (slot,_,frames,pos) = try smartActionPair(position,name:title,kind:"Vec2"),
                  let (_,dial,df,angles) = try smartActionPair(angle,name:title,kind:"Val"), df == frames,
                  angles.allSatisfy({ Self.smartValue($0,limit:10_000) != nil }),
                  let setup = pos[0] as? Obj, let last = pos[1] as? Obj,
                  Set(setup.keys) == ["x","y"], Set(last.keys) == ["x","y"],
                  [setup,last].allSatisfy({ $0.values.allSatisfy({ Self.smartValue($0,limit:120) != nil }) })
            else { throw Failure.dependency }
            let rotation = try MohoReader.Series(dial,limit:10_000)
            let deltaAngle = MohoReader.Dial(driver:id,rotation:rotation).angle(df[1])
            guard (0.01...180).contains(abs(deltaAngle)) else { throw Failure.dependency }
            let rootOffset = rest.parentID == nil ? Vec2(p.canvasWidth/2,unit) : .zero
            let baseHead = rest.head-rootOffset
            let firstVisible = 1, endTime = p.frameClock.seconds(frames[1]-firstVisible)
            guard frames[1] > firstVisible, old.duration == endTime else { throw Failure.dependency }
            for (axis,from,to,scale,head) in [("x",previous.x,requested.x,unit,baseHead.x),
                                              ("y",previous.y,requested.y,-unit,baseHead.y)] where from != to {
                guard from.keys.count == 2, to.keys.count == 2, from.keys[0].time == 0,
                      from.keys[1].time == endTime, from.keys.allSatisfy({ $0.easing == .linear }),
                      !from.isDiscrete, !from.isMuted, from.modifier == nil,
                      let origin = Self.smartValue(setup[axis],limit:120),
                      let endpoint = Self.smartValue(last[axis],limit:120),
                      abs(from.defaultValue - (origin*scale-head)) <= 1e-8,
                      abs(from.keys[1].value - (endpoint*scale-head)) <= 1e-8,
                      abs(from.keys[0].value - ((origin+(endpoint-origin)/Double(frames[1]))*scale-head)) <= 1e-8
                else { throw Failure.dependency }
                var normal = to; normal.keys[0].value = from.keys[0].value; normal.keys[1].value = from.keys[1].value
                guard normal == from else { throw Failure.unsupported }
                let value = (((to.keys[1].value+head)/scale)*1e12).rounded()/1e12
                guard value.isFinite, abs(value) <= 120, value != endpoint,
                      abs(to.keys[0].value-((origin+(value-origin)/Double(frames[1]))*scale-head)) <= 1e-8
                else { throw Failure.invalidTrack }
                try splice.replace(path+["anim_pos","actions",String(slot),"pose","val","1",axis],value)
                try reserve(2)
                changes.append("动作「\(title)」 · 骨骼 \(index+1) · 源内末键 \(axis.uppercased())，设置帧及主轨不变")
                checks.append { copy in
                    guard let action = copy.actionList.first(where:{ $0.name == title }),
                          let row = action.bones[copy.bones[index].id],
                          action.duration == endTime else { throw Failure.verification }
                    // No extra source key: the draft already resampled
                    // the visible first frame from the immutable setup.
                    try Self.verify([to],against:[axis == "x" ? row.x : row.y],
                                    count:frames[1],clock:copy.frameClock)
                }
            }
        }
        base.actions = desired.actions
    }

    /// Retouch existing signed XY stops of an existing relative Smart
    /// Bone only. A source action stores a position, not a delta; convert
    /// through its own unchanged frame-zero setup. The other coordinate,
    /// complementary angular branch, driver and action clock stay raw.
    private func smartBonePosition(_ i:Int,old:inout Bone,new:Bone,raw:Obj,path:Path) throws {
        guard let prior = old.smartChannels, let requested = new.smartChannels,
              prior.count == requested.count, let position = raw["anim_pos"] as? Obj,
              raw["name"] as? String == old.name else { throw Failure.dependency }
        let owner = Array(path.dropLast())
        for (before,after) in zip(prior,requested) where before != after {
            guard before.driver == after.driver, before.property == after.property,
                  before.scope == nil, after.scope == nil, before.stops.count == after.stops.count,
                  before.property == .boneX || before.property == .boneY,
                  let d = p.bones.firstIndex(where:{ $0.id == before.driver }), d != i else { throw Failure.dependency }
            let (driver,dpath,driven) = sourceBones[d], driverName = p.bones[d].name
            guard !driven, Array(dpath.dropLast()) == owner, driver["name"] as? String == driverName,
                  sourceBones.filter({ Array($0.1.dropLast()) == owner && $0.0["name"] as? String == driverName }).count == 1,
                  let rotation = driver["anim_angle"] as? Obj else { throw Failure.dependency }
            let siblingName = driverName+" 2"
            let hasSibling = sourceBones.contains { Array($0.1.dropLast()) == owner && $0.0["name"] as? String == siblingName }
            let titles = hasSibling ? [driverName] : [driverName,siblingName]
            let axis = before.property == .boneX ? "x" : "y", factor = before.property == .boneX ? unit : -unit
            var visited = Set<Int>()
            for (was,want) in zip(before.stops,after.stops) where was != want {
                guard was.angle == want.angle, was.easing == .linear, want.easing == .linear,
                      was.incoming == nil, want.incoming == nil, abs(want.delta) > 1e-10 else { throw Failure.dependency }
                var matches = [(Int,Double)]()
                for title in titles {
                    guard let (_,dial,df,dv) = try smartActionPair(rotation,name:title,kind:"Val"),
                          dv.allSatisfy({ Self.smartValue($0,limit:10_000) != nil }),
                          let (slot,_,pf,pv) = try smartActionPair(position,name:title,kind:"Vec2"),
                          pf == df else { continue }
                    let r = try MohoReader.Series(dial,limit:10_000)
                    let source = MohoReader.Dial(driver:before.driver,rotation:r).angle(df[1])
                    guard abs(source-want.angle) <= 1e-8 else { continue }
                    guard let setup = pv[0] as? Obj, let end = pv[1] as? Obj,
                          Set(setup.keys) == ["x","y"], Set(end.keys) == ["x","y"],
                          [setup,end].allSatisfy({ $0.values.allSatisfy({ Self.smartValue($0,limit:120) != nil }) }),
                          let zero = Self.smartValue(setup[axis],limit:120), let oldAt = Self.smartValue(end[axis],limit:120),
                          abs(factor*(oldAt-zero)-was.delta) <= 1e-8
                    else { throw Failure.dependency }
                    // Stable across divide/multiply and inverse edits,
                    // while below the editor's sub-pixel readback tolerance.
                    let next = ((zero+want.delta/factor)*1e12).rounded()/1e12
                    guard next.isFinite, abs(next) <= 120, next != oldAt else { throw Failure.invalidTrack }
                    matches.append((slot,next))
                }
                guard matches.count == 1, let m = matches.first, visited.insert(m.0).inserted else { throw Failure.dependency }
                try splice.replace(path+["anim_pos","actions",String(m.0),"pose","val","1",axis],m.1)
                changes.append("骨骼 \(i+1) · 拨杆 \(axis.uppercased()) · \(want.angle)°，保留源动作")
            }
            let property = before.property, desired = after.stops
            checks.append { copy in
                guard let read = copy.bones[i].smartChannels?.first(where:{ $0.driver == copy.bones[d].id && $0.property == property && $0.scope == nil }),
                      read.stops.count == desired.count,
                      zip(read.stops,desired).allSatisfy({ a,b in
                          a.angle == b.angle && a.easing == b.easing && a.incoming == b.incoming && abs(a.delta-b.delta) <= 1e-8
                      }) else { throw Failure.verification }
            }
        }
        old.smartChannels = new.smartChannels
    }

    private func linearNativeKey(_ curve:Obj) -> Bool {
        Set(curve.keys) == Set(interp.keys) && Self.integer(curve["im"]) == 1 &&
            Self.integer(curve["in"]) == 1 && Self.integer(curve["h"]) == 0 &&
            Self.integer(curve["t"]) == 0 && Self.off(curve["s"]) &&
            Self.smartValue(curve["v1"],limit:2) == 0.1 && Self.smartValue(curve["v2"],limit:2) == 0.5
    }

    /// Retouch existing native values while keeping the source clock, setup,
    /// interpolation, cycle sentinel and companion actions in the package.
    private func sparseScalar(_ before:Track,_ next:Track,nativePerUnit:(Int)->Double,offset:Double = 0,
                              range:ClosedRange<Double> = -10_000...10_000,channel raw:Any?,path:Path,
                              label:String,read:@escaping (Project)->Track,allowSampling:Bool = false) throws -> Bool {
        guard let channel = raw as? Obj, channel["type"] as? String == "Val",
              Set(channel.keys).isSubset(of:["type","ref","mute","when","val","interp","actions"]),
              Self.off(channel["ref"]), Self.off(channel["mute"]),
              let frames = channel["when"] as? [Int], let values = channel["val"] as? [Any],
              let curves = channel["interp"] as? [Obj], frames.count == values.count, values.count == curves.count,
              !frames.isEmpty, frames[0] == 0, zip(frames,frames.dropFirst()).allSatisfy({ $0 < $1 }),
              values.allSatisfy({ raw in
                  Self.smartValue(raw,limit:10_000).map(range.contains) == true
              }) else {
            if allowSampling { return false }
            throw Failure.dependency
        }
        let entirelyLinear = curves.allSatisfy(linearNativeKey)
        let tail = curves.last!
        let knownCycle = curves.dropLast().allSatisfy(linearNativeKey) && Set(tail.keys) == Set(interp.keys) &&
            Self.integer(tail["im"]) == 5 && Self.integer(tail["in"]) == 1 &&
            Self.integer(tail["h"]) == 0 && Self.integer(tail["t"]) == 0 && Self.off(tail["s"]) &&
            Self.smartValue(tail["v1"],limit:2_000_000) != nil && Self.smartValue(tail["v2"],limit:2_000_000) != nil
        guard entirelyLinear || knownCycle else {
            if allowSampling,channel["actions"] == nil,!curves.contains(where:{ Self.integer($0["im"]) == 5 }) { return false }
            throw Failure.dependency
        }
        let clock = p.frameClock
        let visible = frames.indices.filter { (start...end).contains(frames[$0]) }
        var unchanged = next
        for j in unchanged.keys.indices where before.keys.indices.contains(j) { unchanged.keys[j].value = before.keys[j].value }
        guard unchanged == before, before.modifier == nil, !before.isMuted, !before.isDiscrete,
              visible.count == next.keys.count, visible.first.map({ frames[$0] }) == start,
              zip(visible,before.keys).allSatisfy({ j,k in
                  k.time == clock.seconds(frames[j]-start) && k.easing == .linear && k.curveWindow == nil &&
                  abs(k.value - Self.smartValue(values[j],limit:10_000)! / nativePerUnit(frames[j]) + offset) <= 1e-8
              }) else {
            guard entirelyLinear else { throw Failure.unsupported }
            return false
        }
        var writes = [(Int,Double)]()
        for (j,pair) in zip(visible,zip(before.keys,next.keys)) where pair.0.value != pair.1.value {
            let revised = pair.1
            // Never edit a cycle sentinel or the hidden native setup frame.
            guard j > 0, linearNativeKey(curves[j]) else { throw Failure.unsupported }
            let scale = nativePerUnit(frames[j])
            let native = (revised.value+offset)*scale
            let value = (native*1e10).rounded()/1e10
            guard range.contains(value),
                  abs(value/scale-offset-revised.value) <= 1e-8 else { throw Failure.invalidTrack }
            writes.append((j,value))
        }
        guard !writes.isEmpty else { throw Failure.unsupported }
        for (j,value) in writes { try splice.replace(path+["val",String(j)],value) }
        changes.append(label+" · 原生标量 \(writes.count) 键：保留设置帧、插值、循环和源动作")
        let count = frameCount
        checks.append { copy in
            let track = read(copy)
            guard track.keys.map(\.time) == next.keys.map(\.time),
                  zip(track.keys,next.keys).allSatisfy({ a,b in a.easing == b.easing && abs(a.value-b.value) <= 1e-8 })
            else { throw Failure.verification }
            try Self.verify([next],against:[track],count:count,clock:clock)
        }
        return true
    }

    private func bone(_ i: Int, old: inout Bone, new: Bone) throws {
        let (raw,path,driven) = sourceBones[i]
        guard !driven else { throw Failure.dependency }
        if old.smartChannels != new.smartChannels {
            try smartBonePosition(i,old:&old,new:new,raw:raw,path:path)
        }
        let prefix = "骨骼 \(i+1) · ", a = old.anim, b = new.anim
        let scale = unit
        if a.x != b.x || a.y != b.y {
            let head = old.head - (old.parentID == nil ? Vec2(p.canvasWidth/2,scale) : .zero)
            try vectorChannel([a.x,a.y],[b.x,b.y],channel:raw["anim_pos"],path:path+["anim_pos"],
                              mode:.bonePosition,label:prefix,read:{ [$0.bones[i].anim.x,$0.bones[i].anim.y] }) { t in
                ["x":(head.x + b.x.value(at:t))/scale,"y":-(head.y + b.y.value(at:t))/scale]
            }
        }
        if a.rotation != b.rotation, try !sparseScalar(a.rotation,b.rotation,nativePerUnit:{ _ in -Angle.deg2rad },offset:old.restAngle,
                    channel:raw["anim_angle"],path:path+["anim_angle"],label:prefix+"旋转",
                    read:{ $0.bones[i].anim.rotation }) {
            let rest = old.restAngle
            try sample([b.rotation],into:raw["anim_angle"],kind:"Val",path:path+["anim_angle"],
                       label:prefix+"旋转",read:{ [$0.bones[i].anim.rotation] }) {
                -(rest + b.rotation.value(at:$0))*Angle.deg2rad
            }
        }
        if a.scaleX != b.scaleX {
            let target = path+["anim_scale"]
            if try !sparseScalar(a.scaleX,b.scaleX,nativePerUnit:{ _ in 1 },range:0.01...20,
                                 channel:raw["anim_scale"],path:target,label:prefix+"骨长倍率",
                                 read:{ $0.bones[i].anim.scaleX },allowSampling:true) {
                try sample([b.scaleX],into:raw["anim_scale"],kind:"Val",path:target,
                           label:prefix+"骨长倍率",read:{ [$0.bones[i].anim.scaleX] }) { b.scaleX.value(at:$0) }
            }
        }
        guard a.scaleY == b.scaleY else { throw Failure.unsupported }
        old.anim = b
    }

    private func camera(_ a: inout CameraAnimation, _ b: CameraAnimation, _ raw: Obj) throws {
        let base = ["animated_values"], s = unit, c = Vec2(p.canvasWidth/2,unit)
        if a.x != b.x || a.y != b.y || a.useTrackCenter != b.useTrackCenter {
            let z = try? fixedZ(raw["camera_track"])
            guard b.useTrackCenter || (b.x.isEmpty && b.y.isEmpty) else { throw Failure.dependency }
            try vectorChannel([a.x,a.y],[b.x,b.y],channel:raw["camera_track"],path:base+["camera_track"],
                              mode:.cameraPosition,label:"摄影机 · ",allowSampling:z != nil,
                              read:{ [$0.camera.x,$0.camera.y] }) { t in
                ["x":(b.x.value(at:t)-c.x)/s,"y":-(b.y.value(at:t)-c.y)/s,"z":z ?? 0]
            }
            a.x = b.x; a.y = b.y; a.useTrackCenter = b.useTrackCenter
        }
        if a.zoom != b.zoom {
            let target = base+["camera_zoom"], channel = raw["camera_zoom"]
            if let z = try? fixedZ(raw["camera_track"]),z > 0.01 {
                let units = 2*z/3.732051
                if try !sparseScalar(a.zoom,b.zoom,nativePerUnit:{ _ in units },
                                     channel:channel,path:target,label:"摄影机 · 缩放",
                                     read:{ $0.camera.zoom },allowSampling:true) {
                    try sample([b.zoom],into:channel,kind:"Val",path:target,
                               label:"摄影机 · 缩放",read:{ [$0.camera.zoom] }) { b.zoom.value(at:$0)*units }
                }
            } else {
                // Dynamic Z stays native. Only write values at existing zoom
                // slots whose local replay uses the original, linear Z tape.
                guard let position = raw["camera_track"] as? Obj,position["type"] as? String == "Vec3",
                      Self.off(position["ref"]),Self.off(position["mute"]),
                      let times = position["when"] as? [Int], let curves = position["interp"] as? [Obj],
                      times.count == curves.count, times.first == 0,curves.allSatisfy(linearNativeKey)
                else { throw Failure.dependency }
                let depth = try MohoReader.Series(position,"z")
                guard depth.frames == times,depth.values.allSatisfy({ $0 > 0.01 }),
                      try sparseScalar(a.zoom,b.zoom,nativePerUnit:{ 2*depth.at($0)/3.732051 },
                                       channel:channel,path:target,label:"摄影机 · 缩放",
                                       read:{ $0.camera.zoom }) else { throw Failure.unsupported }
            }
            a.zoom = b.zoom
        }
    }

    private func markers(_ list: [Marker], _ raw: Obj) throws {
        guard list.count <= 4095 else { throw Failure.budget }
        var frames = [Int]()
        for m in list {
            let t = m.time * p.frameRate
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
