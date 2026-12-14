import Foundation

/// Anchors refer to explicit source commands, not arbitrary screen picks.
/// Never move unrelated anchors simply because their bones are nearby.
enum StudioPointRig: String, CaseIterable, StudioOperation {
    case point = "point_bind"
    case flexi = "flexi_set"

    var title:String { self == .point ? "逐点骨骼绑定" : "柔性骨骼范围" }
    var spec:String {
        switch self {
        case .point:
            return "Explicit 逐点绑定/逐点释放/逐点柔性 only: target exact vector layer, from zero-based source shape, text comma-separated zero-based command indices (anchors, never close/handles), shape pin + switchTo exact bone, or free|flexi. Preserves non-target anchors. No file write."
        case .flexi:
            return "Explicit 柔性骨组 only: target exact vector layer, switchTo ordered comma-separated list of 1..60 exact bone names. Changes flexible points, not fixed/detached points. Only shape detach on explicit 全部解除逐点绑定 + exact target clears all pins and palette; then omit switchTo. Never guess names."
        }
    }
    var requiredNumbers:[ActionSpec.CodingKeys] { self == .point ? [.from] : [] }
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    func prerequisite(in p:Project) -> String? {
        !p.bones.contains(where: { PointRigEdit.available($0,in:p) }) || !p.layers.contains(where: { PointRigEdit.canEdit($0,in:p) })
            ? "needs_vector_and_bones" : nil
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }

    static func mentions(_ prompt:String) -> Bool {
        ["逐点绑定","逐点释放","逐点柔性","柔性骨组"].contains(where:prompt.contains)
    }
    private static func commands(_ text:String) -> [Int]? {
        guard !text.isEmpty, text.utf8.count <= 512 else { return nil }
        let raw = text.split(separator:",",omittingEmptySubsequences:false)
        let ids = raw.compactMap { Int($0) }
        guard ids.count == raw.count, (1...128).contains(ids.count), Set(ids).count == ids.count,
              ids.allSatisfy({ (0...16_383).contains($0) }), ids.map(String.init).joined(separator:",") == text
        else { return nil }
        return ids
    }
    func valid(_ a:ActionSpec) -> Bool {
        var c = ActionSpec()
        c.target = a.target; c.preset = rawValue
        guard a.preset == rawValue, StudioSuite.validName(a.target) else { return false }
        switch self {
        case .point:
            guard StudioSuite.integer(a.from,0...2047), Self.commands(a.text) != nil,
                  ["pin","free","flexi"].contains(a.shape) else { return false }
            c.from = a.from; c.text = a.text; c.shape = a.shape
            if a.shape == "pin" {
                guard StudioSuite.validName(a.switchTo) else { return false }
                c.switchTo = a.switchTo
            }
        case .flexi:
            if a.shape == "detach" { c.shape = a.shape; return c == a }
            let names = StudioSuite.names(a.switchTo)
            guard a.switchTo.utf8.count <= 4096, (1...60).contains(names.count),
                  names.allSatisfy(StudioSuite.validName), Set(names.map(TargetResolver.normalize)).count == names.count else { return false }
            c.switchTo = a.switchTo
        }
        return c == a
    }

    func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end:Double,status:String) {
        let fail = (t,"bad " + rawValue)
        guard valid(a), t.isFinite, t >= 0, t <= p.duration,
              let source = StudioActions.exactLayer(a.target,in:p) else { return fail }
        let edit: PointRigEdit.Edit
        let description: String
        switch self {
        case .point:
            guard let i = Int(exactly:a.from), let indices = Self.commands(a.text) else { return fail }
            let binding: PointRigEdit.Binding
            let prefix = "「\(a.target)」形状 \(i) · 节点 \(a.text) · "
            switch a.shape {
            case "pin":
                guard let bone = StudioActions.exactBone(a.switchTo,in:p) else { return fail }
                binding = .pin(bone.id)
                description = prefix + "固定到「" + a.switchTo + "」"
            case "free":
                binding = .free; description = prefix + "释放到图层空间"
            case "flexi":
                binding = .flexi; description = prefix + "改用柔性骨组"
            default: return fail
            }
            edit = .points(shape:i,anchors:indices,binding:binding)
        case .flexi:
            if a.shape == "detach" {
                edit = .detach; description = "「\(a.target)」解除整层逐点与柔性绑定"
            } else {
                let names = StudioSuite.names(a.switchTo)
                let ids = names.compactMap { StudioActions.exactBone($0,in:p)?.id }
                guard ids.count == names.count else { return fail }
                edit = .palette(ids)
                description = "「\(a.target)」柔性骨组：\(a.switchTo)；独立指定和释放的节点不变"
            }
        }
        do {
            try PointRigEdit.apply(edit,layer:source.id,in:&p)
            return (t,description)
        } catch { return (t,"bad " + rawValue + " · " + error.localizedDescription) }
    }

    static let examples = """
    检查逐点绑定 纸翼 1；单独查询可加「形状0 从节点0」。形状与锚点从 0 开始，不含闭合指令和控制柄。
    柔性骨组 纸翼 1 仅用 主骨,衬骨；逐点绑定 纸翼 1 形状0 节点1,2 到 翼尖
    逐点释放 纸翼 1 形状0 节点3；逐点柔性 纸翼 1 形状0 节点2
    全部解除逐点绑定 纸翼 1（清除该层全部固定点和柔性骨组）
    """

    static func palette(_ layer: Layer, in p: Project) -> String {
        let flexi = PointRigEdit.flexibleIDs(layer).count
        let labels = layer.boundBoneIDs.prefix(60).enumerated().map { i,id in
            "\(i):" + StudioDiscovery.label(p.bone(id)?.name ?? "?")
        }
        return "柔性骨组前 \(flexi) 根 · 骨骼槽 [" + labels.joined(separator:",") + "]"
    }

    static func inspect(_ a: ActionSpec, in p: Project) -> String {
        guard let layer = StudioActions.exactLayer(a.target,in:p), layer.kind == .vector, let art = layer.art else {
            return "未找到唯一矢量层。同名可加 #2 等序号。"
        }
        guard let s = Int(exactly:a.from), let k = Int(exactly:a.to), art.shapes.indices.contains(s),
              art.shapes[s].commands.indices.contains(k) else { return "形状或节点超出范围，请先检查矢量层。" }
        let commands = art.shapes[s].commands
        var result = ["\(StudioDiscovery.label(layer.name)) · 共 \(art.shapes.count) 形状 · 形状 \(s) · 编号从 0 开始",
                      palette(layer,in:p)]
        if !PointRigEdit.canEdit(layer,in:p) { result.append("仅供查看，当前绑定类型不支持逐点修改。") }
        for i in k..<min(k+48,commands.count) {
            guard let v = commands[i].endPoint else { continue }
            let style: String
            switch PointRigEdit.binding(layer,shape:s,anchor:i) {
            case .free: style = "未绑定"
            case .flexi: style = "柔性"
            case .pin(let id):
                style = "固定→" + StudioDiscovery.label(p.bone(id)?.name ?? "?")
            case nil: style = "专用绑定"
            }
            result.append("节点\(i) " + String(format:"(%.2f, %.2f)",v.x,v.y) + " · " + style)
        }
        if k+48 < commands.count { result.append("续查：形状\(s) 从节点\(k+48)") }
        return result.joined(separator:"\n")
    }

    static func command(_ text:String) -> ActionSpec? {
        guard text.utf8.count <= 2048, mentions(text) else { return nil }
        let name = #"([^;/；\\]{1,128}?)"#
        var a = ActionSpec()
        if let m = StudioPhrases.match(#"全部解除逐点绑定\s+"# + name,text) {
            a.preset = Self.flexi.rawValue; a.target = m[1]; a.shape = "detach"
            return Self.flexi.valid(a) ? a : nil
        }
        if let m = StudioPhrases.match(#"柔性骨组\s+"# + name + #"\s+仅用\s+(.{1,512})"#, text) {
            a.preset = Self.flexi.rawValue; a.target = m[1]; a.switchTo = StudioSuite.names(m[2]).joined(separator:",")
            return Self.flexi.valid(a) ? a : nil
        }
        let command = #"(逐点绑定|逐点释放|逐点柔性)\s+"# + name + #"\s+形状\s*([0-9]{1,4})\s+节点\s*([0-9,，、]{1,512})(?:\s+到\s+(.{1,128}))?"#
        guard let m = StudioPhrases.match(command,text), let i = Double(m[3]) else { return nil }
        a.preset = Self.point.rawValue; a.target = m[2]; a.from = i
        a.text = StudioSuite.names(m[4]).joined(separator:",")
        a.shape = m[1] == "逐点绑定" ? "pin" : m[1] == "逐点柔性" ? "flexi" : "free"
        a.switchTo = m[5]
        return Self.point.valid(a) ? a : nil
    }
}
