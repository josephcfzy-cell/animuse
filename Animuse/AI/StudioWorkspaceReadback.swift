import Foundation

/// Inspector text is local. Provider context deliberately gets neither source
/// identifiers, saved notes, tags nor paths. No network or library access here.
enum StudioWorkspaceReadback {
    static func optics(_ p:Project,at time:Double) -> String {
        guard let m = p.camera.multiplane, let lens = m.photoDefocus else { return "尚未校准物理景深。" }
        let state = m.enabled ? "on" : "off"
        let lensData = "lens=\(lens.focalMM)mm f/\(lens.fNumber(at:time)) keys=\(lens.irisStops?.keys.count ?? 0) sensor=\(lens.sensorMM)mm focus=\(m.focusDistance(at:time))m \(state)"
        if let iris = lens.iris {
            return "depth_iris blades=\(iris.blades) angle=\(iris.angle) squeeze=\(iris.squeeze) · " + lensData
        }
        return "depth_gaussian · " + lensData
    }

    static func group(_ layer:Layer,at time:Double) -> String {
        let prefix = layer.isolatedGroup == true ? "group_composite" : "group_passthrough"
        let mode = (layer.blendMode ?? .normal).rawValue
        return "\(prefix) \(StudioDiscovery.label(layer.name)) \(mode) opacity=\(layer.anim.opacity.value(at:time)) keys=\(layer.anim.opacity.keys.count) masks=\(layer.maskStencils.count)"
    }

    static func placement(_ link:LinkedScene,group:Layer,at time:Double) -> String {
        let a = group.anim
        let head = "link_place \(StudioDiscovery.label(group.name)) depth=\(link.dependencyDepth) dependencies=\(link.dependencyList.count)"
        let position = "xy=\(a.x.value(at:time)),\(a.y.value(at:time)) scale=\(a.scaleX.value(at:time)),\(a.scaleY.value(at:time))"
        return "\(head) \(position) rotation=\(a.rotation.value(at:time)) opacity=\(a.opacity.value(at:time))"
    }

    static func layer(_ l:Layer,at time:Double,expanded:Bool) -> [String] {
        let name = StudioDiscovery.label(l.name)
        var lines = [String]()
        if l.kind == .group, l.stageLane == nil { lines.append(group(l,at:time)) }
        if let meta = l.production {
            lines.append("layer_metadata \(name) color=\(meta.color?.rawValue ?? "none") tags=\(meta.tags.count) hasNote=\(!meta.note.isEmpty)")
            if expanded {
                lines.append("标签：" + meta.tags.joined(separator:"、"))
                lines.append("注释：" + meta.note)
            }
        }
        return lines
    }

    /// Only editor-visible layer labels, never a file ID or a library path.
    private static func continuity(_ link:LinkedScene, project p:Project, limit:Int) -> [String] {
        func label(_ id:UUID?) -> String { p.layer(id).map { StudioDiscovery.label($0.name) } ?? "已移除" }
        return link.plateList.prefix(limit).map { pair in
            let source = label(link.layers[pair.sourceSet]) + " " + label(link.layers[pair.sourceLight])
            let destination = label(pair.targetSet) + " " + label(pair.targetLight)
            let count = p.layer(pair.targetLight)?.art?.shapes.first?.paintStyle?.keys.count ?? 0
            return "link_continuity " + source + " → " + destination + " offset=\(pair.offset)s light_keys=\(count)"
        }
    }

    static func hints(_ p:Project,at time:Double) -> [String] {
        var data = [String]()
        if p.camera.multiplane?.photoDefocus != nil { data.append(optics(p,at:time)) }
        if let s = p.renderCheckpointSeconds { data.append("render_checkpoint seconds=\(s)") }
        for link in p.linkedSceneList.prefix(4) {
            if let group = p.layer(link.groupID) { data.append(placement(link,group:group,at:time)) }
            data += continuity(link,project:p,limit:2)
        }
        for l in p.layers where data.count < 12 && (l.isolatedGroup == true || l.production != nil) {
            data += layer(l,at:time,expanded:false)
        }
        return data
    }

    static let stepInspectionHelp = "请单独发送「检查角色引用显隐 《分身》 原层《围巾》 第24帧」或「检查角色引用换画 《分身》 原层《嘴形》」。可选帧号和页号。"

    static func isStepInspection(_ raw:String) -> Bool {
        raw.hasPrefix("检查角色引用显隐") || raw.hasPrefix("检查角色引用换画")
    }

    struct StepInspection {
        let wrapper:String, original:String
        let kind:StudioWorkspace.RigStepKind
        let frame:Int?
        let page:Int

        init?(_ text:String) {
            let literal = #"《([^《》/\\;；\n\r]{1,160})》"#
            guard text.utf8.count <= 512, let parts = StudioPhrases.match(
                #"检查角色引用(显隐|换画)\s+"# + literal + #"\s+原(?:图)?层\s*"# + literal +
                #"(?:\s+第([0-9]{1,7})帧)?(?:\s+第([0-9]{1,4})页)?"#,text),
                StudioSuite.validName(parts[2]), StudioSuite.validName(parts[3]),
                let page = parts[5].isEmpty ? 1 : Int(parts[5]), (1...64).contains(page)
            else { return nil }
            wrapper=parts[2];original=parts[3];kind=parts[1] == "显隐" ? .visibility : .drawing
            frame=Int(parts[4]); self.page=page
        }

        func report(in p:Project,at playhead:Double) -> String {
            guard let link = StudioActions.exactLiveRig(wrapper,in:p),
                  let owner = p.layer(link.groupID), let id = StudioActions.exactLiveRigSourceLayer(original,of:link,in:p),
                  let source = p.layer(id), let copy = p.layer(link.layers[id]),
                  let count = p.frameClock.count(seconds:p.duration)
            else { return "找不到唯一的实时实例和它的原层。重名可在本机按 UUID 指定。" }
            let time = frame.map(p.frameClock.seconds) ?? playhead
            guard (0...p.duration).contains(time), frame.map({ (0..<count).contains($0) }) != false
            else { return "帧号超出当前工程。" }
            let title = "「" + StudioDiscovery.label(owner.name) + "」 · 原层「" + StudioDiscovery.label(source.name) + "」"
            let selected = frame.map { "第 \($0) 帧" } ?? String(format:"%.3f 秒",time)
            let start=(page-1)*16
            func child(_ id:UUID) -> String { p.layer(id).map { "「" + StudioDiscovery.label($0.name) + "」" } ?? "未找到原稿" }
            func t(_ seconds:Double) -> String {
                let raw=seconds*p.frameRate
                if abs(raw-raw.rounded())<=1e-8, let frame=Int(exactly:raw.rounded()) { return "第 \(frame) 帧" }
                return String(format:"%.6f 秒",seconds)
            }
            switch kind {
            case .visibility:
                let keys = link.rigVisibilityChannelList.first(where:{ $0.source == id })?.keys ?? []
                let state = copy.visible && copy.timelineBlock?.shown(at:time) != false ? "显示" : "隐藏"
                guard page == 1 || start < keys.count else { return "页号超出该实例的私有显隐键。" }
                let header = "\(title) · \(selected) · 图层显隐门：\(state)。不计透明度、父层或蒙版；\(keys.isEmpty ? "跟随来源" : "私有显隐键 \(keys.count) 个")。"
                return ([header]+keys.dropFirst(start).prefix(16).map { "\(t($0.time)) · \($0.value ? "显示" : "隐藏")" }).joined(separator:"\n")
            case .drawing:
                guard VectorSwitchInterpolation.ordinary(source) else { return "这个原层不是可实例换画的普通切换层。" }
                let keys = link.rigDrawingChannelList.first(where:{ $0.source == id })?.keys ?? []
                guard page == 1 || start < keys.count else { return "页号超出该实例的私有换画键。" }
                let active = Pose(project:p,time:time).activeSwitchChild(copy)?.id
                let live = link.layers.first(where:{ $0.value == active }).map { child($0.key) } ?? "无有效原稿"
                let header = "\(title) · \(selected) · 实例选择 \(live)；\(keys.isEmpty ? "跟随来源" : "私有换画键 \(keys.count) 个")。"
                return ([header]+keys.dropFirst(start).prefix(16).map { "\(t($0.time)) · \(child($0.value))" }).joined(separator:"\n")
            }
        }
    }

    static let pointInspectionCommand = "检查角色引用节点"
    static let pointInspectionExample = "检查角色引用节点 《分身》 原层《围巾》 形状0 锚点1 第24帧"
    static let pointListExample = "检查角色引用节点 《分身》 原层《围巾》 第1页"
    static let pointInspectionHelp = "先发「" + pointListExample + "」查看可用编号，再发「" + pointInspectionExample + "」。可将锚点换成入柄或出柄。帧号可省略；会区分当前采样与该帧实际偏移键。偏移是图层局部坐标，不是屏幕位置。"

    static func isPointInspection(_ raw:String) -> Bool {
        PointInspection(raw) != nil || PointListInspection(raw) != nil
    }

    /// Enumerate the same addressable points as the editor, not all path
    /// commands: line handles, close commands and ambiguous contours do not
    /// appear. The list has no authority to verify a specific private key.
    struct RigPointPage {
        struct Entry {
            let point:PointRef
            let position:Vec2
            /// nil = source inheritance; zero = static private override.
            let keyCount:Int?
        }
        static let size = 6
        let ownerName:String, sourceName:String
        let entries:[Entry]
        let total:Int

        init?(wrapper:String, original:String, page:Int, time:Double, in p:Project) {
            guard (1...2048).contains(page), (0...p.duration).contains(time),
                  let link = StudioActions.exactLiveRig(wrapper,in:p), let owner = p.layer(link.groupID),
                  let id = StudioActions.exactLiveRigSourceLayer(original,of:link,in:p),
                  let source = p.layer(id), LinkedScenes.canEditLiveRigPoints(source),
                  p.layer(link.layers[id])?.kind == .vector,
                  let art = source.vectorArt(at:time,samplingPaint:false) else { return nil }
            let points = LinkedScenes.editableLiveRigPoints(source)
            let start = (page-1) * Self.size
            guard page == 1 || start < points.count else { return nil }
            let positions = Dictionary(uniqueKeysWithValues:PointEditing.points(in:art).map { ($0.ref,$0.position) })
            let overrides = LinkedScenes.liveRigPointOffsets(link.groupID,sourceLayer:id,in:p)
            var items = [Entry]()
            for item in points.dropFirst(start).prefix(Self.size) {
                guard let xy = positions[item.ref], xy.x.isFinite, xy.y.isFinite else { return nil }
                let count = overrides.first(where:{ $0.point == item.ref }).map { $0.control.keys?.count ?? 0 }
                items.append(Entry(point:item.ref,position:xy,keyCount:count))
            }
            ownerName = owner.name; sourceName = source.name; total = points.count; entries = items
        }
    }

    struct PointListInspection {
        let wrapper:String, original:String
        let frame:Int?
        let page:Int

        init?(_ text:String) {
            let label = #"《([^《》/\\;；\n\r]{1,160})》"#
            guard text.utf8.count <= 512, let m = StudioPhrases.match(
                pointInspectionCommand + #"\s+"# + label + #"\s+原(?:图)?层\s*"# + label +
                #"(?:\s+第([0-9]{1,7})帧)?(?:\s+第([0-9]{1,4})页)?"#,text),
                  StudioSuite.validName(m[1]), StudioSuite.validName(m[2]),
                  let page = m[4].isEmpty ? 1 : Int(m[4]), (1...2048).contains(page)
            else { return nil }
            wrapper=m[1]; original=m[2]; frame=Int(m[3]); self.page=page
        }

        func report(in p:Project,at time:Double) -> String {
            let sampled = frame.map(p.frameClock.seconds) ?? time
            guard frame.map({ f in p.frameClock.count(seconds:p.duration).map { (0..<$0).contains(f) } ?? false }) != false,
                  (0...p.duration).contains(sampled) else { return "帧号超出当前工程。" }
            guard let list = RigPointPage(wrapper:wrapper,original:original,page:page,time:sampled,in:p) else {
                return "找不到唯一的实时实例与可编辑原层，或页号超出范围。重名可在本机用 UUID 指定。"
            }
            guard !list.entries.isEmpty else { return "没有能安全识别的锚点或控制柄。" }
            let clock = frame.map { "第 \($0) 帧" } ?? String(format:"%.3f 秒",sampled)
            let pages = (list.total + RigPointPage.size - 1) / RigPointPage.size
            let title = "「\(StudioDiscovery.label(list.ownerName))」 · 原层「\(StudioDiscovery.label(list.sourceName))」"
            let header = "\(title) · \(clock) · 可编辑节点 \(list.total) 个 · 第 \(page)/\(pages) 页\n以下为原稿局部坐标，编号从 0 开始。"
            let lines = list.entries.map { row in
                let label = StudioWorkspace.rigPointLabel(row.point.role)
                let xy = String(format:"(%.2f, %.2f)",row.position.x,row.position.y)
                let state = row.keyCount.map { $0 == 0 ? "固定偏移" : "私有键 \($0) 个" } ?? "跟随"
                return "形状\(row.point.shape) \(label)\(row.point.command) · \(xy) · \(state)"
            }
            return ([header] + lines).joined(separator:"\n")
        }
    }

    struct PointInspection {
        let wrapper:String, original:String
        let point:PointRef
        let frame:Int?

        init?(_ text:String) {
            let literal = #"《([^《》/\\;；\n\r]{1,160})》"#
            guard text.utf8.count <= 512, let m = StudioPhrases.match(
                StudioWorkspaceReadback.pointInspectionCommand + #"\s+"# + literal +
                #"\s+原(?:图)?层\s*"# + literal +
                StudioWorkspace.rigPointName + #"(?:\s+第([0-9]{1,7})帧)?"#,text),
                StudioSuite.validName(m[1]), StudioSuite.validName(m[2]),
                let a = Double(m[3]), let b = Double(m[5]), let role = StudioWorkspace.rigPointRole[m[4]],
                let point = StudioWorkspace.rigPoint(a,b,role:role)
            else { return nil }
            wrapper=m[1]; original=m[2]; self.point=point; frame=Int(m[6])
        }

        func report(in p:Project,at time:Double) -> String {
            let sampled=frame.map(p.frameClock.seconds) ?? time
            guard frame.map({ f in p.frameClock.count(seconds:p.duration).map { (0..<$0).contains(f) } ?? false }) != false,
                  (0...p.duration).contains(sampled) else { return "帧号超出当前工程。" }
            guard let info = RigPointSample(wrapper:wrapper,original:original,point:point,time:sampled,in:p)
            else { return "找不到该实例中能识别的原始锚点或控制柄。请核对图层绑定、形状、命令编号及控制柄类型；重名可在本机填 UUID。" }
            func xy(_ q:Vec2) -> String { String(format:"(%.3f, %.3f)",q.x,q.y) }
            let state = info.offset.map { "私有偏移 " + xy($0) } ?? "跟随来源（无私有偏移）"
            let sample = frame.map { "第 \($0) 帧" } ?? String(format:"%.6f 秒",sampled)
            let track = info.keyCount == 0 ? (info.offset == nil ? "" : " · 静态") :
                " · 共 \(info.keyCount) 个偏移键 · " + (info.key.map { "本帧键 " + xy($0) } ?? "本帧无键，显示采样值")
            return "「\(StudioDiscovery.label(info.ownerName))」 · 原层「\(StudioDiscovery.label(info.sourceName))」 · 形状 \(point.shape) \(StudioWorkspace.rigPointLabel(point.role))命令 \(point.command) · \(sample) · \(state)\(track)\n" +
                "来源 \(xy(info.source))，实例 \(xy(info.instance))。这是变形和投影前的图层局部坐标。"
        }
    }

    /// Only one explicitly addressed node; no other geometry or file data.
    struct RigPointSample {
        let wrapperID:UUID, sourceID:UUID
        let ownerName:String, sourceName:String
        let offset:Vec2?, source:Vec2, instance:Vec2
        let keyCount:Int, key:Vec2?

        init?(wrapper:String,original:String,point:PointRef,time:Double,in p:Project) {
            guard let link = StudioActions.exactLiveRig(wrapper,in:p), let owner = p.layer(link.groupID),
                  let id = StudioActions.exactLiveRigSourceLayer(original,of:link,in:p),
                  let original = p.layer(id), LinkedScenes.canEditLiveRigPoints(original),
                  let copy = p.layer(link.layers[id]), copy.kind == .vector,
                  let srcArt = original.vectorArt(at:time,samplingPaint:false),
                  let dstArt = copy.vectorArt(at:time,samplingPaint:false),
                  let q = PointEditing.points(in:srcArt).first(where:{ $0.ref == point })?.position,
                  let r = PointEditing.points(in:dstArt).first(where:{ $0.ref == point })?.position
            else { return nil }
            wrapperID=link.groupID; sourceID=id; ownerName=owner.name; sourceName=original.name
            let track=LinkedScenes.liveRigPointOffsets(link.groupID,sourceLayer:id,in:p)
                .first(where:{ $0.point == point })?.control.keys ?? []
            keyCount=track.count
            key=track.first(where:{ abs($0.time-time) <= 1e-9 })?.value
            offset=LinkedScenes.liveRigPointOffset(link.groupID,sourceLayer:id,point:point,at:time,in:p)
            source=q; instance=r
        }
    }

    static func answer(_ a:ActionSpec,in p:Project,at time:Double) -> String? {
        switch a.shape {
        case "bone_labels":
            let rows = p.bones.filter { !$0.tags.contains("local-rig:anchor") }
            let names = rows.prefix(64).map { b in
                let state = b.tags.contains(RigVisibility.tag) ? "隐藏" : "显示"
                return "\(StudioDiscovery.label(b.name)) · \(b.colorHex) · \(b.controlLabel ?? "无标牌") · \(state)"
            }
            return (["控制骨 \(rows.count) 根，显示前 64 根"] + names).joined(separator:"\n")
        case "moho": return MohoPreflight.summary(p)
        case "iris": return ([optics(p,at:time)] + StudioCraftReadback.lensReading(p,at:time)).joined(separator:"\n")
        case "segments": return p.renderCheckpointSummary
        case "isolation":
            let all = p.layers.filter { $0.kind == .group && $0.stageLane == nil }
            return (["文件夹 \(all.count) 个，显示前 64 个 · \(time)s"] + all.prefix(64).map { group($0,at:time) + " · " + GroupCompositeEdit.depthSummary(for:$0.id,in:p) }).joined(separator:"\n")
        case "rig_point":
            return PointInspection(a.target)?.report(in:p,at:time) ??
                PointListInspection(a.target)?.report(in:p,at:time) ?? pointInspectionHelp
        case "rig_steps":
            return StepInspection(a.target)?.report(in:p,at:time) ?? stepInspectionHelp
        case "references":
            var lines = ["本机引用快照 \(p.linkedSceneList.count) 个 · \(time)s，未读取源工程。"]
            for (index,item) in p.linkedSceneList.prefix(32).enumerated() {
                guard let wrapper = p.layer(item.groupID) else { continue }
                lines.append("第 \(index+1) 个引用 · " + placement(item,group:wrapper,at:time) + " · \(item.layers.count) 层，\(item.bones.count) 骨")
                lines += continuity(item,project:p,limit:64)
                for entry in item.dependencyList.prefix(12) {
                    lines.append("    第 \(entry.depth) 级 · " + StudioDiscovery.label(entry.sourceName))
                }
            }
            return lines.joined(separator:"\n")
        case "metadata","production_filter":
            let rows:[Layer]
            if a.shape == "metadata" { rows = p.sortedLayers.reversed().filter { $0.production != nil } }
            else {
                guard let q = StudioWorkspace.query(a.target), let found = try? LayerMetadataEdit.search(q,in:p) else { return "制作筛选条件无效。" }
                rows = found
            }
            var lines = ["命中 \(rows.count) 层，显示前 64 层；显隐按已保存的层级，不包含时间轴开关。"]
            for row in rows.prefix(64) {
                let metadata = row.production
                let name = StudioDiscovery.label(row.name)
                let color = metadata?.color?.title ?? "无色标"
                let tags = (metadata?.tags ?? []).joined(separator:"、")
                lines.append("\(name) · \(row.kind.rawValue) · \(color) · \(tags.prefix(128))")
            }
            lines.append("单独发送「检查图层 层名」查看该层完整注释。")
            return lines.joined(separator:"\n")
        default: return nil
        }
    }
}
