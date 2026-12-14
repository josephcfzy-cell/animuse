import Foundation

/// Format/profile intent is decoded without an output path. The app displays
/// the exact resolved recipe and requires a separate tap to begin rendering.
enum StudioSequence {
    static let psdInstructions = "PSD export only: one reviewed action preset export, shape psd. text current = displayed frame, sequence = full ZIP, range = ZIP, frame = one PSD. Explicit frame/range require integer from and to (0-based, inclusive, equal for frame); hint psd16 only for 16-bit. Bare 导出PSD preserves the current pose with empty text. No paths or sharing."
    static let animatedFormats = ["gif", "apng", "webp"]
    static func animatedKind(_ a: ActionSpec) -> String? {
        let name = a.shape.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return a.preset == "export" && animatedFormats.contains(name) ? name : nil
    }

    static func kind(_ a: ActionSpec) -> String? {
        guard a.preset == "export" else { return nil }
        if let animated = animatedKind(a) { return animated }
        switch a.shape.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "psd": return "psd"
        case "png", "pngsequence": return "png"
        case "exr", "exrsequence", "openexr": return "exr"
        default: return nil
        }
    }
    /// Ignore no unrecognized model-specified controls. In particular, never
    /// carry a path, external URL or hidden edit through an unused field.
    private static func permittedFields(_ a: ActionSpec) -> Bool {
        var allowed = ActionSpec()
        allowed.preset = a.preset; allowed.shape = a.shape
        if a.preset == "export" {
            allowed.text = a.text; allowed.target = a.target; allowed.side = a.side
            allowed.hint = a.hint; allowed.switchTo = a.switchTo
            if ["range","rangeComps"].contains(a.text) {
                guard let first = Int(exactly:a.from), let last = Int(exactly:a.to),
                      first >= 0, last >= first, last < 20_736_000, last-first < 65_535 else { return false }
                allowed.from = a.from; allowed.to = a.to
            }
        }
        return allowed == a
    }
    static func valid(_ a: ActionSpec) -> Bool {
        if animatedKind(a) != nil {
            var allowed = ActionSpec()
            allowed.preset = "export"; allowed.shape = a.shape
            return allowed == a
        }
        if kind(a) == "psd" {
            var allowed = ActionSpec()
            allowed.preset = "export"; allowed.shape = a.shape; allowed.text = a.text
            guard a.hint.isEmpty || a.hint == "psd16" else { return false }
            allowed.hint = a.hint
            switch a.text {
            case "", "current", "sequence": break
            case "frame", "range":
                guard let start = Int(exactly:a.from), let end = Int(exactly:a.to),
                      start >= 0, end >= start, end < Int(Int32.max),
                      a.text == "frame" ? start == end : end-start < 65535 else { return false }
                allowed.from = a.from; allowed.to = a.to
            default: return false
            }
            return a == allowed
        }
        guard let format = kind(a), permittedFields(a),
              a.side.isEmpty || (format == "exr" && a.side == "backplate" && a.target.lowercased() != "gamma"),
              a.switchTo.isEmpty || (format == "exr" && ["zip", "zips", "none", "piz", "pxr24", "b44"].contains(a.switchTo)),
              ["","allComps","range","rangeComps"].contains(a.text),
              a.hint.isEmpty || (format == "exr" && a.hint == "float32") ||
                (format == "png" && (a.hint == "png16" || (a.hint == "still" && a.text.isEmpty))) else { return false }
        let common = ["", "srgb", "rec709", "p3", "displayp3"]
        let unique = format == "png" ? ["untagged"] : ["acescg", "rec2020", "gamma"]
        return (common + unique).contains(a.target.lowercased())
    }
    static func isEXRImport(_ a: ActionSpec) -> Bool {
        a.preset == "import" && ["exr","openexr"].contains(a.shape.lowercased())
    }
    static func validEXRImport(_ a: ActionSpec) -> Bool {
        isEXRImport(a) && permittedFields(a)
    }

    private static func refused() -> PlanSpec {
        var result = PlanSpec()
        result.reply = "请单独指定一种图像序列及色彩配置，如「导出 EXR ACEScg PIZ」「导出所有图层组合 PNG P3 16位」。EXR 的 sRGB 默认指线性 Rec.709；如需伽马编码请写「非线性 sRGB」。导入可说「导入 EXR」并手动选文件。"
        return result
    }

    /// Signed or missing endpoints, mixed actions, external paths, and
    /// unsupported bit depth must not fall through to a current-frame export.
    private static func psdPlan(_ input:String) -> PlanSpec {
        var plan = PlanSpec()
        plan.reply = "请单独指定分层 PSD，例如「导出第 4 帧 PSD」「导出分层 PSD 序列 2 到 5 帧 16位」。从 0 开始，含首尾。"
        guard input.utf8.count <= 256 else { return plan }
        let verb = #"(?:请帮我|请|帮我)?(?:导出为?|输出|存成|保存为|生成|export|render)"#
        let fmt = #"(?:分层|layered)?psd"#
        let index = #"(?:第)?([0-9]{1,9})帧?"#
        let seq = #"(?:图像序列|动画序列|序列帧?|帧序列|sequence)"#
        var s = input, a = ActionSpec()
        a.preset = "export"; a.shape = "psd"
        if let c = s.last, "。！!".contains(c) { s.removeLast() }
        for token in ["16位","16bit","16-bit","8位","8bit","8-bit"] where s.hasSuffix(token) {
            if token.hasPrefix("16") { a.hint = "psd16" }
            s.removeLast(token.count)
            break
        }
        func match(_ pattern:String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern:"^"+verb+pattern+"$"),
                  let m = re.firstMatch(in:s,range:NSRange(s.startIndex...,in:s)) else { return nil }
            return (1..<m.numberOfRanges).map { i in
                if let range = Range(m.range(at:i), in:s) { return String(s[range]) }
                return ""
            }
        }
        let span = index + #"(?:到|至|-|–|to)"# + index
        if let m = match(fmt + "(?:" + seq + ")?" + span) ?? match(span + fmt + "(?:" + seq + ")?"),
           let first = Double(m[0]), let last = Double(m[1]) {
            a.text = "range"; a.from = first; a.to = last
        } else if let m = match(fmt + index) ?? match(index + fmt), let frame = Double(m[0]) {
            a.text = "frame"; a.from = frame; a.to = frame
        } else if match(fmt + seq) != nil || match("(?:全片|全部)" + fmt + seq) != nil {
            a.text = "sequence"
        } else if match("(?:当前帧|单帧)" + fmt) != nil || match(fmt + "(?:当前帧|单帧)") != nil {
            a.text = "current"
        } else if match(fmt) == nil { return plan }
        guard valid(a) else { return plan }
        plan.actions = [a]; plan.reply = ""
        return plan
    }

    // Look only at the next complete token. A global search for P3 used to
    // match "ziP 32位" after whitespace removal. Deleting arbitrary substrings
    // could also turn "P ZIP 3" into P3. Longer aliases precede their prefixes.
    private static let exrCodecs = [
        ("不压缩","none"), ("无压缩","none"), ("none","none"),
        ("zips","zips"), ("zip","zip"), ("piz","piz"), ("pxr24","pxr24"), ("b44","b44")
    ]
    private static let exrColors = [
        ("非线性srgb","gamma"), ("srgb（非线性）","gamma"), ("srgb(非线性)","gamma"),
        ("srgb(gamma-encoded)","gamma"), ("srgb（gamma-encoded）","gamma"),
        ("gamma-encodedsrgb","gamma"), ("gammasrgb","gamma"), ("gamma","gamma"),
        ("线性rec.709","srgb"), ("linearrec.709","srgb"), ("rec.709","srgb"), ("rec709","srgb"),
        ("线性rec.2020","rec2020"), ("linearrec.2020","rec2020"), ("rec.2020","rec2020"), ("rec2020","rec2020"),
        ("线性p3-d65","p3"), ("linearp3-d65","p3"), ("p3-d65","p3"), ("displayp3","p3"), ("p3","p3"),
        ("acescg","acescg"), ("线性srgb","srgb"), ("srgb","srgb")
    ]
    private static let exrDepths = [
        ("float32",true), ("32位",true), ("32bit",true), ("32-bit",true), ("全浮点",true),
        ("half",false), ("16位",false), ("16bit",false), ("16-bit",false), ("半浮点",false)
    ]
    private static let plates = ["叠加浮点底片", "合成浮点底片", "浮点底片", "线性底片", "backplate"]

    private static func readEXR(_ options:String, into a:inout ActionSpec) -> Bool {
        var rest = options[...]
        var full:Bool?
        while !rest.isEmpty {
            // "ZIP sRGB" compacts to "zipsrgb", not the ZIPS codec + "rgb".
            if let (name,codec) = exrCodecs.first(where: {
                rest.hasPrefix($0.0) && !($0.0 == "zips" && rest.hasPrefix("zipsrgb"))
            }) {
                guard a.switchTo.isEmpty else { return false }
                a.switchTo = codec
                rest = rest.dropFirst(name.count)
                if rest.hasPrefix("压缩") { rest = rest.dropFirst(2) }
            } else if let (name,profile) = exrColors.first(where: { rest.hasPrefix($0.0) }) {
                // Preserve the established wire contract: bare "srgb" means
                // linear Rec.709 primaries; explicit nonlinear sRGB is "gamma".
                guard a.target.isEmpty else { return false }
                a.target = profile
                rest = rest.dropFirst(name.count)
            } else if let (name,isFloat) = exrDepths.first(where: { rest.hasPrefix($0.0) }) {
                guard full == nil || full == isFloat else { return false }
                full = isFloat
                rest = rest.dropFirst(name.count)
            } else if let name = plates.first(where: { rest.hasPrefix($0) }) {
                a.side = "backplate"
                rest = rest.dropFirst(name.count)
            } else { return false }
        }
        if full == true { a.hint = "float32" }
        return true
    }

    /// Deliberately narrow offline grammar. Never interpret questions, a
    /// negative sentence or a mixed edit as an instruction to start export.
    static func plan(_ prompt: String) -> PlanSpec? {
        let raw = prompt.lowercased()
        var s = raw.filter { !$0.isWhitespace }
        // A request carries the format only. No path, uploads, automatic
        // delivery, audio, guessed alpha conversion, or hidden frame ranges.
        if let format = animatedFormats.first(where: s.contains),
           ["导出","输出","存成","保存成","保存为","生成","做成","给我","来一个","发到","分享","下载","export","render"].contains(where:s.contains) {
            // Keep the legacy phrase planner's motion + export proposals.
            // PreparedPlan still rejects applying a mixed handoff.
            if s.hasSuffix("然后导出" + format) { return nil }
            var result = PlanSpec()
            let verb = #"(?:请帮我|请|帮我|please)?(?:导出[为成]?|输出|存成|保存[成为]|生成|做成|给我|来一个|export|render)"#
            let pattern = "^" + verb + "(?:全片|一个|当前工程)?(?:animated|动图|动画)?" + format + "(?:动画|动图)?[。！!]?$"
            guard s.utf8.count <= 256, s.range(of: pattern, options:.regularExpression) != nil else {
                result.reply = "没有开始导出。请单独发送「导出 WebP 动图」「导出 APNG」或「导出 GIF」，核对后再确认。"
                return result
            }
            var a = ActionSpec(); a.preset = "export"; a.shape = format
            result.actions = [a]
            return result
        }
        // Compact "ZIPS Display P3" contains "psd" across two options.
        // Let the EXR grammar reject an actual second format as a stray token.
        if s.contains("psd"), !s.contains("exr"),
           ["导出","输出","存成","保存为","生成","export","render"].contains(where:s.contains) {
            return psdPlan(s)
        }
        let exr = s.contains("exr"), png = s.replacingOccurrences(of:"apng",with:"").contains("png")
        guard exr || png else { return nil }
        let imports = ["导入","import"].contains { s.contains($0) }
        let exports = ["导出","输出","存成","保存成","保存为","生成","export","render"].contains { s.contains($0) }
        guard exports || (imports && exr) else { return nil }
        guard exr != png, imports != exports, s.utf8.count <= 512, !s.contains("://"),
              !s.contains("/"), !s.contains("\\") else { return refused() }
        var a = ActionSpec()
        a.preset = imports ? "import" : "export"; a.shape = exr ? "exr" : "png"
        var selected = false
        if exports && s.contains("范围") {
            guard let m = StudioPhrases.match(#"(.+)范围([0-9]{1,8})(?:到|至)([0-9]{1,8})帧[。！!]?"#,s),
                  let f = Double(m[2]), let l = Double(m[3]) else { return refused() }
            selected = true; a.from = f; a.to = l; s = m[1]
        }
        if png, exports, !selected, s.range(of: #"^(?:请帮我|请|帮我)?(?:生成|导出|输出|保存为)(?:一张|单帧|当前帧)(?:透明(?:背景|底)?的?)?png(?:图片|图像)?[。！!]?$"#, options: .regularExpression) != nil {
            a.hint = "still"
            var plan = PlanSpec(); plan.actions = [a]; return plan
        }
        // Longer phrases first: removing 存成 from 保存成 would leave 保.
        for token in ["请帮我", "帮我", "请", "导出成", "导出为", "导出", "输出", "保存成", "保存为", "存成", "生成",
                      "导入", "import", "export", "render", "openexr", "exr", "png", "序列帧", "帧序列", "序列", "sequence",
                      "文件", "。", "！", "!", "，", ","] {
            s = s.replacingOccurrences(of: token, with: "")
        }
        if !imports {
            for word in ["所有图层组合","全部图层组合","各图层组合","按图层组合","alllayercomps","allcomps"] where s.contains(word) {
                a.text = "allComps"; s = s.replacingOccurrences(of: word, with: "")
            }
            if exr {
                guard readEXR(s, into:&a) else { return refused() }
                s = ""
            } else {
                for (word, profile) in [("displayp3","p3"), ("p3","p3"), ("rec.709","srgb"),
                                        ("rec709","srgb"), ("线性srgb","srgb"), ("srgb","srgb"),
                                        ("不嵌入配置","untagged"), ("不嵌入色彩配置","untagged"),
                                        ("untagged","untagged")] where s.contains(word) {
                    guard a.target.isEmpty else { return refused() }
                    a.target = profile; s = s.replacingOccurrences(of: word, with: "")
                }
                for word in ["16位", "16bit", "16-bit"] where s.contains(word) {
                    a.hint = "png16"; s = s.replacingOccurrences(of: word, with: "")
                }
                if a.hint.isEmpty {
                    for word in ["8位", "8bit", "8-bit"] { s = s.replacingOccurrences(of: word, with: "") }
                }
            }
        }
        if selected { a.text = a.text == "allComps" ? "rangeComps" : "range" }
        guard s.isEmpty, valid(a) || validEXRImport(a) else { return refused() }
        var plan = PlanSpec(); plan.actions = [a]; return plan
    }

    /// For a model's proposed recipe require the user's sequence format,
    /// transfer/color, scope and precision to agree. Never fall back to MP4.
    static func matches(_ a: ActionSpec, _ request: ActionSpec) -> Bool {
        if isEXRImport(request) { return validEXRImport(a) }
        if kind(request) == "psd" {
            return valid(a) && kind(a) == "psd" && a.text == request.text &&
                a.hint == request.hint && a.from == request.from && a.to == request.to
        }
        func canonical(_ name: String) -> String {
            let s = name.lowercased()
            if ["srgb", "", "rec709"].contains(s) { return "srgb" }
            return s == "displayp3" ? "p3" : s
        }
        return valid(a) && kind(a) == kind(request) && canonical(a.target) == canonical(request.target)
            && a.from == request.from && a.to == request.to
            && a.text == request.text && a.hint == request.hint && a.side == request.side
            && (a.switchTo.isEmpty ? "zip" : a.switchTo) == (request.switchTo.isEmpty ? "zip" : request.switchTo)
    }
}
