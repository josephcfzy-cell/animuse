import Foundation

/// Non-destructive palette management and explicit local geometry edits.
/// No action carries a path, a clipboard reference or a photo.
enum StudioDrawing: String, CaseIterable, StudioOperation {
    case new = "swatch_new", replace = "swatch_replace", select = "swatch_select"
    case delete = "swatch_delete", collect = "swatch_collect", paint = "swatch_apply"
    case bend = "point_bend", noise = "point_noise"
    case pointColor = "point_color_fill", pointColorClear = "point_color_clear"

    var title:String {
        switch self {
        case .new: return "新建色板"
        case .replace: return "替换色板"
        case .select: return "选用色板"
        case .delete: return "删除色板"
        case .collect: return "提取色板"
        case .paint: return "色板上色"
        case .bend: return "点群弯曲"
        case .noise: return "节点扰动"
        case .pointColor: return "点色填充"
        case .pointColorClear: return "清除点色"
        }
    }
    var spec:String {
        let palette = "target palette name, text 1..64 distinct space-separated #RRGGBB or #RRGGBBAA colors. Saves and selects it."
        let point = "target exact vector layer, from zero-based shape, text explicit comma-separated command indices or all. shape base|key, to absolute seconds (0 for base). "
        switch self {
        case .new: return "New. " + palette
        case .replace: return "Only exact 替换色板. " + palette
        case .select: return "target existing palette name. Change selection only."
        case .delete: return "Only exact 删除色板. target palette name. Never changes painted artwork."
        case .collect: return "target NEW palette name, switchTo exact vector or embedded image layer. Capture up to 64 vector colors or up to 24 dominant sRGB image colors."
        case .paint: return "target exact vector layer, switchTo palette name, value zero-based color slot, text CSV shape indices, shape fill|stroke. No shared overrides."
        case .bend: return point + "hint horizontal|vertical, value signed arc degrees ±300, nonzero."
        case .noise: return point + "value radius 0.001..4096 px, x integer seed 0..2147483647."
        case .pointColor:
            return "Only explicit 点色填充. target exact local vector layer; from zero-based shape index, text exact comma-separated vertex indices 0..3, color #RRGGBB, value requested 1..100 percent. True interpolated interior of a straight convex triangle/quad. Preserve curves, original base fill, opacity and strokes; no render, fill-region conversion or asset deletion. Do not guess vertices, request review."
        case .pointColorClear:
            return "Only explicit 清除点色. target exact local vector layer; from zero-based shape index, text exact comma-separated vertex indices 0..3. Remove only requested vertex pigments, not other paints or paths. Request review."
        }
    }
    var requiredNumbers:[ActionSpec.CodingKeys] {
        switch self {
        case .bend: return [.from,.to,.value]
        case .noise: return [.from,.to,.value,.x]
        case .paint: return [.value]
        case .pointColor: return [.from,.value]
        case .pointColorClear: return [.from]
        default: return []
        }
    }
    func timed(_ mode:String) -> Bool { false }
    var isPointColor:Bool { self == .pointColor || self == .pointColorClear }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { self == .replace || self == .delete || isPointColor }
    func prerequisite(in p:Project) -> String? {
        if [.select,.replace,.delete,.paint].contains(self) && p.swatchBook == nil { return "needs_document_palette" }
        if self == .collect && p.layers.contains(where:{ $0.kind == .image && $0.assetID != nil }) { return nil }
        if isPointColor, !p.layers.contains(where:{ $0.art?.shapes.contains(where:PointColors.permits) == true }) {
            return "needs_convex_solid_triangle_quad"
        }
        if [.collect,.paint,.bend,.noise].contains(self) &&
            !p.layers.contains(where:{ $0.kind == .vector && $0.art?.isEmpty == false }) { return "needs_vector" }
        return nil
    }
    static func indices(_ text:String, all:Bool) -> [Int]? {
        if all && text == "all" { return [] }
        guard !text.isEmpty, text.utf8.count <= 8192 else { return nil }
        let words = text.split(separator:",",omittingEmptySubsequences:false)
        guard words.count <= (all ? 4096 : 256) else { return nil }
        var result = [Int]()
        for word in words {
            guard let i = Int(word), (0...16383).contains(i), String(i) == String(word) else { return nil }
            result.append(i)
        }
        return Set(result).count == result.count ? result : nil
    }
    private func codes(_ text:String) -> [String] {
        text.split(separator:" ",omittingEmptySubsequences:false).map(String.init)
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target), a.text.utf8.count <= 8192 else { return false }
        var c = ActionSpec(); c.preset = rawValue; c.target = a.target
        switch self {
        case .new,.replace:
            guard SwatchBook.nameOK(a.target), SwatchBook.validColors(codes(a.text)) else { return false }
            c.text = a.text
        case .select,.delete:
            guard SwatchBook.nameOK(a.target) else { return false }
        case .collect:
            guard SwatchBook.nameOK(a.target), StudioSuite.validName(a.switchTo) else { return false }
            c.switchTo = a.switchTo
        case .paint:
            guard SwatchBook.nameOK(a.switchTo), StudioSuite.integer(a.value,0...63),
                  ["fill","stroke"].contains(a.shape), Self.indices(a.text,all:false) != nil else { return false }
            c.switchTo = a.switchTo; c.value = a.value; c.shape = a.shape; c.text = a.text
        case .pointColor,.pointColorClear:
            guard StudioSuite.integer(a.from,0...16383), let vertices = Self.indices(a.text,all:false),
                  (1...4).contains(vertices.count), vertices.allSatisfy({ (0...3).contains($0) }) else { return false }
            c.from = a.from; c.text = a.text
            if self == .pointColor {
                guard StudioSuite.integer(a.value,1...100),
                      PointColors.Swatch(hex:a.color,strength:a.value/100).valid else { return false }
                c.color = a.color; c.value = a.value
            }
        case .bend,.noise:
            guard StudioSuite.integer(a.from,0...16383), Self.indices(a.text,all:true) != nil,
                  (a.shape == "base" && a.to == 0) || (a.shape == "key" && (0...3600).contains(a.to)) else { return false }
            c.from = a.from; c.to = a.to; c.text = a.text; c.value = a.value; c.shape = a.shape
            if self == .bend {
                guard ["horizontal","vertical"].contains(a.hint), (0.001...300).contains(abs(a.value)) else { return false }
                c.hint = a.hint
            } else {
                guard (0.001...4096).contains(a.value), StudioSuite.integer(a.x,0...2147483647) else { return false }
                c.x = a.x
            }
        }
        return a == c
    }
    func apply(_ a:ActionSpec,at t:Double,in p:inout Project) -> (end:Double,status:String) {
        let bad = "bad " + rawValue
        guard valid(a), (0...p.duration).contains(t), prerequisite(in:p) == nil else { return (t,bad) }
        var draft = p
        do {
            let result:String
            switch self {
            case .new,.replace: result = try SwatchBook.apply(.save(a.target,codes(a.text),replace:self == .replace),in:&draft)
            case .select: result = try SwatchBook.apply(.select(a.target),in:&draft)
            case .delete: result = try SwatchBook.apply(.delete(a.target),in:&draft)
            case .collect:
                guard let layer = StudioActions.exactLayer(a.switchTo,in:p) else { return (t,bad) }
                result = try SwatchBook.apply(.collect(a.target,layer.id),in:&draft)
            case .paint:
                guard let layer = StudioActions.exactLayer(a.target,in:p),
                      let ids = Self.indices(a.text,all:false) else { return (t,bad) }
                result = try SwatchBook.apply(.paint(a.switchTo,Int(a.value),layer.id,ids,stroke:a.shape == "stroke"),in:&draft)
                    + " · 形状 " + a.text
            case .pointColor,.pointColorClear:
                guard let layer = StudioActions.exactLayer(a.target,in:p),
                      let indices = Self.indices(a.text,all:false) else { return (t,bad) }
                let shape = Int(a.from)
                let pigment:PointColors.Swatch? = self == .pointColor ? .init(hex:a.color,strength:a.value/100) : nil
                let count = try PointColors.apply(layer:layer.id,shape:shape,vertices:indices,paint:pigment,in:&draft)
                guard count > 0, let verified = draft.layer(layer.id)?.art?.shapes[shape] else { return (t,bad) }
                let stored = verified.pointColors?.vertices
                guard indices.allSatisfy({ stored?[$0] == pigment }) else { return (t,bad) }
                try draft.refreshRigReferences(previous:p)
                let readback = pigment.map { $0.hex + " · " + String(Int(a.value)) + "% 强度" } ?? "已恢复原填色"
                result = "「\(layer.name)」形状 \(shape) 节点 \(a.text) · \(readback) · 原描边和形状帧保留"
            case .bend,.noise:
                guard let layer = StudioActions.exactLayer(a.target,in:p), layer.jointPatch == nil,
                      let ids = Self.indices(a.text,all:true) else { return (t,bad) }
                let op: PointGroupEdit.Operation = self == .bend
                    ? .arc(vertical:a.hint == "vertical",degrees:a.value)
                    : .jitter(radius:a.value,seed:Int(a.x))
                let count = try PointGroupEdit.apply(layerID:layer.id,shape:Int(a.from),anchors:ids,
                    operation:op,time:a.to,keyed:a.shape == "key",in:&draft)
                guard count > 0 else { return (t,bad) }
                let mode = a.shape == "key" ? "\(a.to) 秒" : "基准"
                let how = self == .bend ? (a.hint == "vertical" ? "纵向" : "横向") + "\(a.value)°" : "\(a.value) px · 种子 \(Int(a.x))"
                result = "\(layer.name) · 形状 \(Int(a.from)) · \(mode) · \(how) · \(count) 个节点"
            }
            try ProjectFile.validate(draft)
            p = draft
            return (t,title + " · " + result)
        } catch { return (t,bad + " · " + error.localizedDescription) }
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }

    static let examples = """
    新建色板 夜景 #102030 #FBA842 #FAECCC
    提取色板 暮色 来自 星
    选用色板 夜景
    色板上色 星 0,1 填充 夜景 1
    第1秒横向弯曲 星 0:全部 45度
    基准节点扰动 星 0:1,2 半径 6 种子 17
    点色填充 《灯面》 形状0 节点0,2 #FF9060 强度75%
    清除点色 《灯面》 形状0 节点2
    """
    static let pointColorHelp = "请指定普通实色三角形或凸四边形的原层、形状、节点及强度。例：「点色填充 《灯面》 形状0 节点0,2 #FF9060 强度75%」。未修改工程。"

    static func command(_ s:String) -> ActionSpec? {
        let name = #"([\p{Han}A-Za-z0-9_.·#-]{1,80})"#
        let n = #"(-?\d{1,6}(?:\.\d{1,6})?)"#
        var a = ActionSpec()
        if let m = StudioPhrases.match(#"点色填充\s+《([^《》;；\n]{1,80})》\s+形状(\d{1,5})\s+节点([0-3](?:,[0-3]){0,3})\s+(#[0-9a-fA-F]{6})\s+强度(\d{1,3})[%％]"#,s) {
            a.preset = Self.pointColor.rawValue; a.target = m[1]; a.from = Double(m[2]) ?? -1
            a.text = m[3]; a.color = m[4].uppercased(); a.value = Double(m[5]) ?? -1
        } else if let m = StudioPhrases.match(#"清除点色\s+《([^《》;；\n]{1,80})》\s+形状(\d{1,5})\s+节点([0-3](?:,[0-3]){0,3})"#,s) {
            a.preset = Self.pointColorClear.rawValue; a.target = m[1]; a.from = Double(m[2]) ?? -1; a.text = m[3]
        } else if let m = StudioPhrases.match(#"(新建色板|替换色板)\s+"# + name + #"\s+([#0-9a-fA-F ]+)"#,s) {
            a.preset = (m[1] == "新建色板" ? Self.new : Self.replace).rawValue
            a.target = m[2]; a.text = m[3].split(separator:" ").joined(separator:" ")
        } else if let m = StudioPhrases.match(#"(选用色板|删除色板)\s+"# + name,s) {
            a.preset = (m[1] == "选用色板" ? Self.select : Self.delete).rawValue; a.target = m[2]
        } else if let m = StudioPhrases.match(#"提取色板\s+"# + name + #"\s+来自\s+"# + name,s) {
            a.preset = Self.collect.rawValue; a.target = m[1]; a.switchTo = m[2]
        } else if let m = StudioPhrases.match(#"色板上色\s+"# + name + #"\s+([0-9,]+)\s+(填充|描边)\s+"# + name + #"\s+(\d+)"#,s) {
            a.preset = Self.paint.rawValue; a.target = m[1]; a.text = m[2]
            a.shape = m[3] == "填充" ? "fill" : "stroke"; a.switchTo = m[4]; a.value = Double(m[5]) ?? -1
        } else {
            let stem = #"(?:基准|第"# + n + #"秒)(横向弯曲|纵向弯曲|节点扰动)\s+"# + name + #"\s+(\d+)[:：](全部|[0-9,]+)\s+"#
            guard let m = StudioPhrases.match(stem + #"(.+)"#,s) else { return nil }
            a.shape = m[1].isEmpty ? "base" : "key"; a.to = m[1].isEmpty ? 0 : (Double(m[1]) ?? -1)
            a.target = m[3]; a.from = Double(m[4]) ?? -1; a.text = m[5] == "全部" ? "all" : m[5]
            if m[2] == "节点扰动" {
                guard let q = StudioPhrases.match(#"半径\s*"# + n + #"\s+种子\s*(\d{1,10})"#,m[6]) else { return nil }
                a.preset = Self.noise.rawValue; a.value = Double(q[1]) ?? -1; a.x = Double(q[2]) ?? -1
            } else {
                guard let q = StudioPhrases.match(n + "度?",m[6]) else { return nil }
                a.preset = Self.bend.rawValue; a.hint = m[2] == "横向弯曲" ? "horizontal" : "vertical"; a.value = Double(q[1]) ?? 0
            }
        }
        return Self(rawValue:a.preset)?.valid(a) == true ? a : nil
    }
}
