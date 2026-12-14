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
