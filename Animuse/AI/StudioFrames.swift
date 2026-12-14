import Foundation

/// A path-free *proposal*, not an export action. Keep frame 0 separate from
/// the playhead; the handoff pins the resolved range and project revision.
struct StudioFrames: Equatable {
    // Core-only planners do not link the export worker. Convert this
    // closed wire vocabulary at the editor handoff, never in a provider.
    static let formats = ["svg","jpg","bmp","tga","tiff"]
    enum Encoding: String {
        case standard, bmp32, tiff16
        case tgaRLE = "tga-rle"
        case tiffPackBits = "tiff-packbits"
        case tiff16PackBits = "tiff16-packbits"

        func accepts(_ format: String) -> Bool {
            switch self {
            case .standard: return StudioFrames.formats.contains(format)
            case .bmp32: return format == "bmp"
            case .tgaRLE: return format == "tga"
            case .tiff16, .tiffPackBits, .tiff16PackBits: return format == "tiff"
            }
        }
    }

    let format: String
    let sequence: Bool
    var from: Int?
    var through: Int?
    var profile: Encoding = .standard
    var jpegQuality: Int?
    var transparent = false
    var split = false
    var scale = 1.0
    var requirePerspective = false

    var valid: Bool {
        profile.accepts(format) && (!requirePerspective || format == "svg") &&
        (jpegQuality.map { format == "jpg" && (1...100).contains($0) } ?? true) &&
        (!transparent || (format != "jpg" && (format != "bmp" || profile == .bmp32))) &&
        [0.5, 0.75, 1.0].contains(scale) && (format != "svg" || scale == 1) &&
        (from == nil) == (through == nil) && (sequence || from == through)
    }

    var action: ActionSpec {
        var a = StudioTool.frames.action
        a.target = format
        a.hint = sequence ? (from == nil ? "sequence" : "range") : (from == nil ? "still" : "frame")
        a.from = Double(from ?? 0); a.to = Double(through ?? 0)
        a.text = requirePerspective ? "projected" : (profile == .standard ? "" : profile.rawValue)
        a.value = Double(jpegQuality ?? 0)
        a.switchTo = transparent ? "transparent" : ""
        a.side = split ? "allComps" : ""
        a.scaleX = scale; a.scaleY = scale
        return a
    }

    static func decode(_ a: ActionSpec) -> StudioFrames? {
        guard a.preset == "studio_tool", a.shape == "frames", formats.contains(a.target),
              let profile = Encoding(rawValue: (a.text.isEmpty || a.text == "projected") ? "standard" : a.text),
              let quality = Int(exactly: a.value), let first = Int(exactly: a.from), let last = Int(exactly: a.to),
              first >= 0, last >= first, last < 1_000_000, last - first < 65_535 else { return nil }
        let explicit = a.hint == "range" || a.hint == "frame"
        let sequence = a.hint == "range" || a.hint == "sequence"
        let parsed = StudioFrames(format:a.target, sequence:sequence, from:explicit ? first : nil,
            through:explicit ? last : nil, profile:profile, jpegQuality:quality == 0 ? nil : quality,
            transparent:a.switchTo == "transparent", split:a.side == "allComps", scale:a.scaleX, requirePerspective:a.text == "projected")
        return parsed.action == a && parsed.valid ? parsed : nil
    }

    /// Require a standalone, positive, fully parsed user request. Catch paths,
    /// mixed clauses, negatives and unsupported profiles before a cloud call.
    static func localPlan(_ s: String) -> PlanSpec? {
        let mentionsFormat = (formats + ["jpeg","tif"]).contains { s.contains($0) }
        let output = ["导出","输出","存成","保存为","export","render","生成一张","生成单帧"].contains { s.contains($0) }
        guard s.contains("单帧与图像序列") || (mentionsFormat && output) else { return nil }
        var plan = PlanSpec()
        plan.reply = "请单独指定匹配的格式、编码和帧范围，如「导出透明 TIFF 16位 PackBits 序列 0 到 23 帧」「导出当前帧 JPEG 质量85」「导出透视 SVG 序列 0 到 12 帧」。帧号从 0 开始。"
        guard s.utf8.count < 256 else { return plan }
        let verb = #"(?:请帮我|请|帮我)?(?:导出为?|输出|存成|保存为|export|render|生成)"#
        let split = #"(所有图层组合|全部组合|allcomps)?"#
        let alpha = #"(透明(?:背景的?)?|transparent)?"#
        let fmt = #"((?:透视(?:硬切渐变|渐变)?|perspective(?:hardstopgradient|gradient)?)?svg|jpe?g|bmp|tga|tiff?)"#
        let options = #"((?:16位?|16bit)?packbits|16位?|16bit|32位?|32bit|rle|质量[0-9]{1,3}|quality[0-9]{1,3})?"#
        let frame = #"(?:第)?([0-9]{1,6})帧?"#
        let span = #"(?:图像序列|序列帧?|帧序列|sequence)(?:"# + frame + #"(?:到|至|-|–|to)"# + frame + #")?"#
        let still = #"(一张|当前帧|单帧|第([0-9]{1,6})帧)?"#
        let sizing = #"(?:(?:缩放|scale)?(50|75|100)%)?"#
        let pattern = verb + split + alpha + still + alpha + fmt + options +
            "(?:(" + span + ")" + #"|(第([0-9]{1,6})帧|当前帧|单帧|图像|图片))?"# + sizing
        guard let m = StudioPhrases.match(pattern, s),
              m[2].isEmpty || m[5].isEmpty else { return plan }
        // 1: comps, 2/5: matte, 3/4: prefix frame, 6/7: format & profile,
        // 8–10: sequence and inclusive range, 11/12: suffix frame, 13: scale.
        let projected = m[6].hasSuffix("svg") && m[6] != "svg"
        let kind = projected ? "svg" : (m[6] == "jpeg" ? "jpg" : (m[6] == "tif" ? "tiff" : m[6]))
        let seq = !m[8].isEmpty
        guard m[3].isEmpty || (!seq && ["","图像","图片"].contains(m[11])) else { return plan }
        let first = seq ? Int(m[9]) : (Int(m[4]) ?? Int(m[12]))
        let last = seq ? Int(m[10]) : first
        var result = StudioFrames(format:kind, sequence:seq, from:first, through:last,
            transparent:!m[2].isEmpty || !m[5].isEmpty, split:!m[1].isEmpty, scale:(Double(m[13]) ?? 100) / 100, requirePerspective:projected)
        switch m[7] {
        case "": break
        case "32","32位","32bit": result.profile = .bmp32
        case "rle": result.profile = .tgaRLE
        case "packbits": result.profile = .tiffPackBits
        case "16","16位","16bit": result.profile = .tiff16
        case "16packbits","16位packbits","16bitpackbits": result.profile = .tiff16PackBits
        default:
            guard let q = Int(m[7].filter(\.isNumber)), (1...100).contains(q) else { return plan }
            result.jpegQuality = q
        }
        let action = result.action
        guard decode(action) == result else { return plan }
        plan.actions = [action]
        plan.reply = ""
        return plan
    }
}
