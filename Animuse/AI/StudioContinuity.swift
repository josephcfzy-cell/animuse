import Foundation

/// Both the snapshot and the persistent edition operate on layers already in
/// the reviewable project. Attaching/refreshing documents stays on the shelf.
enum StudioContinuity:String, CaseIterable, StudioOperation {
    case transfer = "set_continuity", bind = "link_continuity", reset = "restore_continuity"
    case detach = "detach_continuity", light = "light_key"

    var title:String {
        switch self {
        case .transfer: return "跨镜同步布景和照明"
        case .bind: return "关联布景灯光"
        case .reset: return "还原布景灯光"
        case .detach: return "解除布景灯光"
        case .light: return "照明键"
        }
    }
    var spec:String {
        switch self {
        case .transfer: return "Exact command 同步布景灯光 源景 源光 到 目标景 目标光. target=source backdrop name, hint=source lighting, switchTo=destination backdrop, text=destination lighting. Snapshot two static vector artworks once, keeping target exposure, transform, order and camera. No file or live links."
        case .bind: return "Exact 关联布景灯光 源景 源光 到 目标景 目标光 偏移0.5秒. target,hint=vector layers inside one existing linked group; switchTo,text=local set,light layers. from=signed paint offset seconds ±86400. Follow approved shelf refreshes; no files or grants."
        case .reset: return "Exact 还原布景灯光 目标景 目标光. target,hint=local set,light. Replace both artwork overrides from existing in-memory reference."
        case .detach: return "Exact 解除布景灯光 目标景 目标光. target,hint=local set,light. Keep artwork; stop following only this pair."
        case .light: return "Exact 照明键 乙光 1秒 灯心0.5,0.5 半径0.6 颜色#FFAA22 强度0.8. target=local single closed fill; from=absolute seconds, x,y=center in 0..1, size=radius 0.001..4, color=#RRGGBB, value=0..1. Editable radial key, not a 3D light."
        }
    }
    var requiredNumbers:[ActionSpec.CodingKeys] {
        switch self {
        case .bind: return [.from]
        case .light: return [.from,.x,.y,.size,.value]
        default: return []
        }
    }
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    func detail(_ a:ActionSpec,result:String) -> String { result }
    static let example = """
    同步布景灯光 甲景 甲光 到 乙景 乙光（仅复制静态画稿）
    关联布景灯光 源景 源光 到 乙景 乙光 偏移0.5秒（先在「工程引用」加入来源，按需隐藏源组。检查引用组可看映射。）
    照明键 乙光 1秒 灯心0.5,0.5 半径0.6 颜色#FFAA22 强度0.8
    还原布景灯光 乙景 乙光（覆盖两层本地画稿）；解除布景灯光 乙景 乙光（保留画面）
    """
    static func matchesVocabulary(_ text: String) -> Bool {
        text.contains("布景灯光") || text.contains("照明键") || allCases.contains { text.contains($0.rawValue) }
    }
    static func command(_ t:String) -> ActionSpec? {
        guard matchesVocabulary(t) else { return nil }
        let n = #"([\p{Han}A-Za-z0-9_.·#-]{1,80})"#
        let number = #"([0-9]{1,6}(?:\.[0-9]{1,6})?)"#
        let pair = n + #"\s+"# + n
        var a = ActionSpec()
        if let m = StudioPhrases.match(#"(同步|关联)布景灯光\s+"# + pair + #"\s+到\s+"# + pair + #"(?:\s+偏移([+-]?[0-9]{1,5}(?:\.[0-9]{1,6})?)秒)?"#, t) {
            guard m[1] == "关联" || m[6].isEmpty else { return nil }
            a.preset = m[1] == "关联" ? bind.rawValue : transfer.rawValue
            a.target = m[2]; a.hint = m[3]; a.switchTo = m[4]; a.text = m[5]; a.from = Double(m[6]) ?? 0
        } else if let m = StudioPhrases.match(#"(还原|解除)布景灯光\s+"# + pair, t) {
            a.preset = m[1] == "还原" ? reset.rawValue : detach.rawValue
            a.target = m[2]; a.hint = m[3]
        } else {
            let pos = #"照明键\s+"# + n + #"\s+"# + number + #"秒\s+灯心"# + number + #"[,，]"# + number
            let color = #"\s+半径"# + number + #"\s+颜色(#[0-9a-fA-F]{6})\s+强度"# + number
            guard let m = StudioPhrases.match(pos + color,t) else { return nil }
            a.preset = light.rawValue; a.target = m[1]; a.from = Double(m[2]) ?? -1
            a.x = Double(m[3]) ?? -1; a.y = Double(m[4]) ?? -1; a.size = Double(m[5]) ?? -1
            a.color = m[6]; a.value = Double(m[7]) ?? -1
        }
        return StudioContinuity(rawValue:a.preset)?.valid(a) == true ? a : nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        var b = ActionSpec(); b.preset = rawValue; b.target = a.target
        var names = [a.target]
        switch self {
        case .transfer,.bind:
            if self == .bind {
                guard abs(a.from) <= 86400 else { return false }
                b.from = a.from
            }
            b.hint = a.hint; b.switchTo = a.switchTo; b.text = a.text
            names += [a.hint,a.switchTo,a.text]
        case .reset,.detach:
            b.hint = a.hint; names.append(a.hint)
        case .light:
            guard (0..<1_000_000).contains(a.from), (0...1).contains(a.x), (0...1).contains(a.y),
                  (0.001...4).contains(a.size), StudioSuite.color(a.color), (0...1).contains(a.value) else { return false }
            b.from = a.from; b.x = a.x; b.y = a.y; b.size = a.size; b.color = a.color; b.value = a.value
        }
        return a == b && Set(names.map(TargetResolver.normalize)).count == names.count &&
            names.allSatisfy { StudioSuite.validName($0) && $0.count <= 80 }
    }
    private func eligible(_ l:Layer) -> Bool {
        guard l.kind == .vector, let art = l.art, !art.shapes.isEmpty, l.parentID == nil, l.boundBoneIDs.isEmpty,
              l.childIDs.isEmpty, l.maskLayerID == nil, l.maskStack == nil, l.jointPatch == nil, l.curvers == nil,
              l.pointAnimation == nil, l.pathFollow == nil, l.warpCage == nil, l.smartShapes == nil,
              l.meshStage == nil, l.production == nil, l.text == nil, l.stageLane == nil else { return false }
        return art.shapes.allSatisfy { $0.paintStyle == nil && $0.ink == nil &&
            $0.liquidRadiusTrack == nil && $0.paintOrderTrack == nil }
    }
    func prerequisite(in p:Project) -> String? {
        switch self {
        case .transfer:
            return p.layers.lazy.filter(eligible).prefix(4).count == 4 ? nil : "needs_four_static_vector_plates"
        case .bind:
            let used = p.paintReadOnlyLayers
            let local = p.layers.lazy.filter { !used.contains($0.id) && LinkedScenes.Continuity.eligible($0) }
            guard local.prefix(2).count == 2, p.linkedSceneList.contains(where: { link in
                link.layers.values.lazy.compactMap { p.layer($0) }.filter(LinkedScenes.Continuity.eligible).prefix(2).count == 2
            }) else { return "needs_linked_set_and_two_local_plates" }
        case .detach,.reset:
            if !p.linkedSceneList.contains(where: { !$0.plateList.isEmpty }) { return "needs_bound_set_and_light" }
        case .light:
            let used = p.paintReadOnlyLayers
            if !p.layers.contains(where: { !used.contains($0.id) && LinkedScenes.Continuity.eligible($0) && $0.art?.shapes.count == 1 }) {
                return "needs_single_local_vector_fill"
            }
        }
        return nil
    }
    func apply(_ a:ActionSpec,at t:Double,in p:inout Project) -> (end:Double,status:String) {
        let bad = (t,"bad " + rawValue)
        guard valid(a), t.isFinite, t >= 0, t <= p.duration else { return bad }
        let resolved = [a.target,a.hint,a.switchTo,a.text].filter { !$0.isEmpty }.compactMap { StudioActions.exactLayer($0,in:p) }
        guard Set(resolved.map(\.id)).count == resolved.count else { return bad }
        var draft = p
        let status: String
        do {
            switch self {
            case .transfer:
                guard resolved.count == 4, resolved.allSatisfy(eligible) else { return bad }
                let used = p.paintReadOnlyLayers.union(p.linkedSceneList.flatMap { $0.plateList.flatMap { [$0.targetSet,$0.targetLight] } })
                guard resolved.allSatisfy({ !used.contains($0.id) }) else { return bad }
                for i in 0...1 {
                    let src = resolved[i], dst = resolved[i+2]
                    guard let index = draft.layerIndex(dst.id), let art = src.art,
                          src.pivot == dst.pivot, src.bounds == dst.bounds, src.art?.bounds == dst.art?.bounds else { return bad }
                    draft.layers[index].art = art
                }
                try ProjectFile.validate(draft)
                status = "布景 \(a.target) → \(a.switchTo)，照明 \(a.hint) → \(a.text) · 替换两层静态画稿，保留相机、曝光和变换；后续独立编辑。"
            case .bind:
                guard resolved.count == 4 else { return bad }
                try LinkedScenes.Continuity.bind(set:resolved[0].id, light:resolved[1].id, to:resolved[2].id, resolved[3].id, offset:a.from, in:&draft)
                status = "\(a.target)、\(a.hint) → \(a.switchTo)、\(a.text) · 替换画稿，渐变偏移 \(a.from) 秒。随后按工程引用刷新；不隐藏源组、不改相机或曝光。"
            case .reset,.detach:
                guard resolved.count == 2 else { return bad }
                try LinkedScenes.Continuity.change(set:resolved[0].id, light:resolved[1].id, detach:self == .detach, in:&draft)
                status = "\(a.target)、\(a.hint)：" + (self == .detach ? "保留本镜画面，解除这对映射。" : "用现有引用画稿覆盖这两层本地编辑。")
            case .light:
                guard resolved.count == 1 else { return bad }
                try LinkedScenes.Continuity.lightKey(resolved[0].id, at:a.from, center:Vec2(a.x,a.y), radius:a.size, rgb:a.color, gain:a.value, in:&draft)
                status = "\(a.target) · \(a.from) 秒 径向灯心 \(a.x),\(a.y)，半径 \(a.size)，\(a.color) 强度 \(a.value)。仅修改本镜照明画稿。"
            }
        } catch { return bad }
        guard draft != p else { return bad }
        p = draft
        return (self == .light ? a.from : t,status)
    }
}
