import Foundation

/// Rule-based scene intents for the built-in planner: text, props, particles, effects, gradients,
/// camera moves, physics, smart bones, action clips, auto-binding and deletion.
public enum ScenePlanner {
    public struct SceneMatch {
        public var range: Range<String.Index>
        public var spec: ActionSpec
        /// Seconds the sequential cursor should advance after this action (0 = additive).
        public var advance: Double
    }

    static let particles: [(String, String)] = [
        ("下雨", "rain"), ("雨滴", "rain"), ("雨天", "rain"), ("rain", "rain"),
        ("下雪", "snow"), ("飘雪", "snow"), ("雪花飘", "snow"), ("snow fall", "snow"), ("snowing", "snow"),
        ("星星", "stars"), ("繁星", "stars"), ("星空", "stars"), ("stars", "stars"), ("twinkle", "stars"),
        ("彩纸", "confetti"), ("纸屑", "confetti"), ("confetti", "confetti"),
        ("气泡上升", "bubbles"), ("上升的气泡", "bubbles"), ("bubbles", "bubbles"),
        ("飘爱心", "hearts"), ("爱心飘", "hearts"), ("漂浮爱心", "hearts"), ("hearts float", "hearts"),
        ("萤火", "fireflies"), ("fireflies", "fireflies"),
        ("落叶", "leaves"), ("叶子", "leaves"), ("leaf", "leaves"), ("leaves", "leaves"), ("花瓣", "petals"), ("樱花", "petals"), ("petal", "petals"), ("petals", "petals"),
    ]
    static let props: [(String, String)] = [
        ("星星", "star"), ("star", "star"), ("爱心", "heart"), ("心形", "heart"), ("heart", "heart"),
        ("箭头", "arrow"), ("arrow", "arrow"), ("对话气泡", "bubble"), ("气泡框", "bubble"), ("speech bubble", "bubble"), ("对话框", "bubble"),
        ("云朵", "cloud"), ("白云", "cloud"), ("cloud", "cloud"), ("闪电", "bolt"), ("lightning", "bolt"), ("bolt", "bolt"),
        ("闪光", "sparkle"), ("sparkle", "sparkle"), ("spark", "sparkle"), ("月亮", "moon"), ("moon", "moon"),
        ("小花", "flower"), ("花朵", "flower"), ("flower", "flower"), ("音符", "note"), ("music note", "note"),
        ("树叶", "leaf"), ("叶子", "leaf"), ("花瓣", "petal"), ("箱子", "crate"),
        ("圆环", "ring"), ("ring", "ring"), ("圆点", "dot"), ("雨滴", "drop"), ("雪花", "snowflake"), ("snowflake", "snowflake"),
    ]
    static let effects: [(String, String)] = [
        ("发光", "glow"), ("光晕", "glow"), ("glow", "glow"), ("阴影", "shadow"), ("投影", "shadow"), ("shadow", "shadow"),
        ("描边", "outline"), ("轮廓", "outline"), ("outline", "outline"), ("模糊", "blur"), ("blur", "blur"),
    ]
    static let gradients: [(String, String, String)] = [
        ("夜空", "#0B1D3A", "#2B1055"), ("夜晚", "#0B1D3A", "#2B1055"), ("星空背景", "#0B1D3A", "#2B1055"), ("night", "#0B1D3A", "#2B1055"),
        ("日落", "#FF7E5F", "#FEB47B"), ("夕阳", "#FF7E5F", "#FEB47B"), ("sunset", "#FF7E5F", "#FEB47B"),
        ("天空", "#7FC8F8", "#E0F4FF"), ("晴空", "#7FC8F8", "#E0F4FF"), ("sky", "#7FC8F8", "#E0F4FF"),
        ("薄荷", "#0F9B8E", "#D7FFEC"), ("mint", "#0F9B8E", "#D7FFEC"),
        ("渐变", "#0B1D3A", "#2B1055"), ("gradient", "#0B1D3A", "#2B1055"),
    ]
    static let camera: [(String, String, String)] = [
        ("推镜头", "camera_push", ""), ("镜头推近", "camera_push", ""), ("推近", "camera_push", ""), ("zoom in", "camera_push", ""), ("push in", "camera_push", ""),
        ("拉远", "camera_push", "out"), ("zoom out", "camera_push", "out"), ("pull back", "camera_push", "out"),
        ("镜头晃动", "camera_shake", ""), ("镜头震动", "camera_shake", ""), ("晃动镜头", "camera_shake", ""), ("camera shake", "camera_shake", ""), ("手持镜头", "camera_shake", ""),
        ("镜头跟随", "camera_follow", ""), ("跟拍", "camera_follow", ""), ("跟随角色", "camera_follow", ""), ("camera follow", "camera_follow", ""), ("follow the character", "camera_follow", ""),
    ]

    public static func matches(original prompt: String, lower text: String, layerNames: [String]) -> [SceneMatch] {
        var out: [SceneMatch] = []
        func offset(_ i: String.Index) -> Int { text.distance(from: text.startIndex, to: i) }
        func all(_ word: String) -> [Range<String.Index>] {
            var res: [Range<String.Index>] = []
            var start = text.startIndex
            while let r = text.range(of: word, range: start..<text.endIndex) { res.append(r); start = r.upperBound }
            return res
        }
        let generic = ["head", "body", "eyes", "mouth", "face", "arms", "legs", "text", "eyes_open", "mouth_open", "mouth_closed"]
        let layerTarget = layerNames.first { n in !n.isEmpty && !generic.contains(n.lowercased()) && text.contains(n.lowercased()) } ?? ""
        let color = firstColor(text)

        for (word, kind) in particles { for r in all(word) where !(nearAdd(text, r) && ["星星", "爱心", "雪花", "气泡", "花瓣", "叶子"].contains(word)) {
            var a = ActionSpec(); a.preset = "particles"; a.shape = kind; a.color = color ?? ""; a.start = 0; a.duration = 0
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        // Mentioning an existing layer's name ("把云朵设成正片叠底") references it – it must not create a second cloud.
        let knownLayers = Set(layerNames.map { $0.lowercased() })
        for (word, shape) in props where !knownLayers.contains(word) { for r in all(word) where (nearAdd(text, r) || !["星星", "爱心", "雪花", "气泡", "rain", "花瓣", "树叶", "落叶", "叶子", "箱子"].contains(word)) && !nearScatter(text, r) {
            var a = ActionSpec(); a.preset = "prop"; a.shape = shape; a.color = color ?? ""; a.duration = 1.5
            out.append(SceneMatch(range: r, spec: a, advance: 0.4))
        } }
        for (word, eff) in effects { for r in all(word) {
            var a = ActionSpec(); a.preset = "effect"; a.shape = eff; a.target = layerTarget; a.color = color ?? ""
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        for (word, c1, c2) in gradients { for r in all(word) {
            var a = ActionSpec(); a.preset = "gradient"; a.color = c1; a.color2 = c2
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        for (word, preset, hint) in camera { for r in all(word) {
            var a = ActionSpec(); a.preset = preset; a.hint = hint; a.duration = 2
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        for word in ["惯性", "弹簧", "甩动", "物理", "spring", "dynamics", "inertia", "follow-through"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "dynamics"; a.target = text; a.duration = 0
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        for word in ["智能骨骼", "smart bone", "smartbone", "随角度切换", "转头切换"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "smartbone"; a.duration = 0
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        for word in ["单图自动绑骨", "自动识别骨架", "识别骨架", "auto rig", "autorigger", "自动绑骨", "自动绑定", "绑到骨骼", "auto bind", "autobind"] { for r in all(word) {
            let single = word.contains("单图") || word.contains("识别") || word.contains("auto rig") || (layerTarget.isEmpty && text.range(of: "photo|图|image|照片", options: .regularExpression) != nil)
            var a = ActionSpec(); a.preset = single ? "autorig" : "bind"; a.target = layerTarget
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        // Text styling: edit an existing text layer instead of creating another one.
        let textNoun = ["文字", "标题", "字幕", "字样", "text", "title", "caption"].contains { text.contains($0) }
        let createVerb = ["加个", "加一个", "加上", "添加", "新建", "创建", "写上", "加字", "写一个", "写一行", "显示", "add ", "create ", "write ", "insert ", "put "].contains { text.contains($0) }
        let typoWord = ["斜体", "italic", "正体", "upright", "粗体", "加粗", "bold", "字体", "font", "字号", "字距", "tracking", "文本框", "换行", "wrap", "box width", "描边宽度", "描边粗细", "strokewidth", "左对齐", "右对齐", "居中", "对齐", "align", "文字颜色", "字色"].contains { text.contains($0) }
        let strokeWord = text.contains("描边") || text.contains("stroke")
        let editVerb = ["改为", "改成", "设为", "换成", "换为", "变成", "调为", "调成", "修改", "edit", "change ", "set ", "make "].contains { text.contains($0) }
        func styleFirstGroup(_ pattern: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
            let ns = prompt as NSString
            guard let m = re.firstMatch(in: prompt, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 else { return nil }
            return ns.substring(with: m.range(at: 1))
        }
        func styleNumber(_ pattern: String) -> Double? { styleFirstGroup(pattern).flatMap(Double.init) }
        func trackingValue() -> Double? { styleNumber("(?:字距|字间距|tracking)\\s*(?:改为|改成|设为|调到|调为|换成|为|到|to|:|=)?\\s*(-?[0-9]+(?:\\.[0-9]+)?)") }
        func strokeWidthValue() -> Double? { styleNumber("(?:描边(?:宽度|粗细)|stroke\\s*width|strokewidth)\\s*(?:改为|改成|设为|调到|调为|换成|为|到|to|:|=)?\\s*([0-9]+(?:\\.[0-9]+)?)") }
        func boxWidthValue() -> Double? { styleNumber("(?:文本框(?:宽度|宽)?|换行(?:宽度|宽)?|box\\s*width|wrap\\s*width)\\s*(?:改为|改成|设为|调到|调为|换成|为|到|to|:|=)?\\s*([0-9]+(?:\\.[0-9]+)?)") }
        var textStyleFired = false
        if !createVerb && (typoWord || (strokeWord && textNoun) || (editVerb && textNoun)) {
            func wordMatch(_ w: String) -> Bool {
                if w.allSatisfy({ $0.isASCII }) {
                    return text.range(of: "\\b" + NSRegularExpression.escapedPattern(for: w) + "\\b", options: .regularExpression) != nil
                }
                return text.contains(w)
            }
            func firstGroup(_ pattern: String) -> String? {
                guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
                let ns = prompt as NSString
                guard let m = re.firstMatch(in: prompt, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 else { return nil }
                return ns.substring(with: m.range(at: 1))
            }
            var a = ActionSpec(); a.preset = "text_style"; a.target = layerTarget; a.duration = 0
            var hints: [String] = []
            let upright = wordMatch("upright") || text.contains("正体") || text.contains("非斜体") || text.contains("取消斜体") || text.contains("not italic")
            if upright { hints.append("upright") }
            else if wordMatch("italic") || text.contains("斜体") { a.italic = true }
            let regular = wordMatch("regular") || wordMatch("normal") || text.contains("取消粗体") || text.contains("非粗体") || text.contains("细体") || text.contains("not bold")
            if regular { hints.append("regular") }
            else if wordMatch("bold") || text.contains("粗体") || text.contains("加粗") { hints.append("bold") }
            if wordMatch("left") || text.contains("左对齐") { hints.append("left") }
            else if wordMatch("right") || text.contains("右对齐") { hints.append("right") }
            else if wordMatch("center") || text.contains("居中") { hints.append("center") }
            if text.contains("无描边") || text.contains("取消描边") || text.contains("nostroke") || text.contains("no stroke") { hints.append("nostroke") }
            a.hint = hints.joined(separator: " ")
            if let q = quoted(in: prompt) { a.text = q }
            if let c = color {
                if strokeWord && !text.contains("文字颜色") && !text.contains("字色") { a.color2 = c }
                else { a.color = c }
            }
            if let raw = firstGroup("(?:字号|font\\s*size)\\s*(?:改为|改成|设为|调到|调为|换成|为|到|to|:|=)?\\s*([0-9]+(?:\\.[0-9]+)?)"), let v = Double(raw), v > 0 {
                a.size = v
            }
            if let v = trackingValue() { a.tracking = v }
            if let v = strokeWidthValue() { a.strokeWidth = v }
            if let v = boxWidthValue() { a.boxWidth = v }
            else if text.contains("不换行") || text.contains("单行") || text.contains("取消换行") || wordMatch("nowrap") || text.contains("no wrap") { a.boxWidth = 0 }
            let familyPatterns = [
                "(?:字体|font\\s*family)\\s*(?:改为|改成|设为|换成|换为|用|使用|:|=|为|是|to)?\\s*([A-Za-z][A-Za-z0-9 _-]{0,39}|[\\p{Han}]{2,12})",
                "(?:用|使用|换用|use)\\s*([A-Za-z][A-Za-z0-9 _-]{1,39}|[\\p{Han}]{2,12})\\s*(?:字体|font)",
                "font\\s*[:=]\\s*([A-Za-z][A-Za-z0-9 _-]{1,39})",
            ]
            let familyStop: Set<String> = ["颜色", "大小", "样式", "加粗", "斜体", "描边", "字号", "居中", "字距", "粗体", "正体", "字体", "文本框", "换行", "描边宽度", "描边粗细"]
            for pat in familyPatterns {
                if let raw = firstGroup(pat) {
                    let family = raw.trimmingCharacters(in: CharacterSet(charactersIn: " :：=,，。"))
                    if !family.isEmpty && !familyStop.contains(family) { a.fontFamily = String(family.prefix(80)); break }
                }
            }
            if let r = text.range(of: "斜体|italic|正体|upright|粗体|加粗|bold|字体|font|字号|字距|tracking|文本框|换行|wrap|描边|stroke|左对齐|右对齐|居中", options: .regularExpression) {
                out.append(SceneMatch(range: r, spec: a, advance: 0))
                textStyleFired = true
            } else if editVerb, let r = text.range(of: "改为|改成|设为|换成|变成|修改|edit|change|set|make", options: .regularExpression) {
                out.append(SceneMatch(range: r, spec: a, advance: 0))
                textStyleFired = true
            }
        }
        // Text: 标题/文字/写上 + quoted or trailing content
        if !textStyleFired {
            for word in ["标题", "文字", "写上", "显示", "加字", "title", "text", "caption"] { for r in all(word) {
                var a = ActionSpec(); a.preset = "text"; a.duration = 1
                a.text = quoted(in: prompt) ?? trailingText(text, after: r.upperBound, stop: ["，", "。", "！", "？", ",", ".", "!", "?", "然后", "再", "并"]) ?? (word == "标题" || word == "title" ? "Animuse" : "Hello")
                a.color = color ?? ""
                if prompt.contains("斜体") || prompt.range(of: "italic", options: .caseInsensitive) != nil { a.italic = true }
                if let raw = styleFirstGroup("(?:字号|font\\s*size)\\s*(?:改为|改成|设为|调到|调为|换成|为|到|to|:|=)?\\s*([0-9]+(?:\\.[0-9]+)?)"), let v = Double(raw), v > 0 { a.size = v }
                if let v = trackingValue() { a.tracking = v }
                if let v = strokeWidthValue() { a.strokeWidth = v }
                if let v = boxWidthValue() { a.boxWidth = v }
                out.append(SceneMatch(range: r, spec: a, advance: 0.3))
            } }
        }
        // Action clips
        for word in ["保存为动作", "存成动作", "保存动作", "save action"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "save_action"; a.text = trailingText(text, after: r.upperBound, stop: ["，", "。", ",", "."]) ?? "action"; a.duration = 0
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        for word in ["用动作", "使用动作", "apply action", "reuse action"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "apply_action"; a.text = trailingText(text, after: r.upperBound, stop: ["，", "。", ",", "."]) ?? "action"; a.duration = 0
            out.append(SceneMatch(range: r, spec: a, advance: 1))
        } }
        // A counted repeat is a dedicated range edit, never a loose
        // keyword match embedded in unrelated motion, labels or playback.
        // Constraints / markers / scatter / weight painting
        for word in ["角度限制", "角度约束", "限制角度", "angle limit", "constraint"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "constraint"; a.target = layerTarget.isEmpty ? (text.contains("头") || text.contains("head") ? "head" : "") : ""
            let range = text.range(of: "-?[0-9]+\\s*(到|至|~|-|to)\\s*-?[0-9]+", options: .regularExpression).map { String(text[$0]) } ?? ""
            let parts = range.split(whereSeparator: { !$0.isNumber && $0 != "-" }).map { Double($0) ?? 0 }
            if parts.count >= 2 { a.from = min(parts[0], parts[1]); a.to = max(parts[0], parts[1]) } else { a.from = -30; a.to = 30 }
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        for word in ["做个标记", "加个标记", "打标记", "标记一下", "add marker", "marker"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "marker"; a.text = trailingText(text, after: r.upperBound, stop: ["，", "。", ",", "."]) ?? "marker"; a.start = 0
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        for word in ["撒一些", "撒点", "撒满", "散布", "scatter", "撒"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "scatter"
            for (pw, ps) in props { if text.contains(pw) { a.shape = ps; break } }
            if a.shape.isEmpty { a.shape = "star" }
            a.color = color ?? ""; a.repeatCount = numberNear(text, r) ?? 14; a.start = 0; a.duration = 0
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        // Weight painting: "(把)身体(的)上半部分(全部)绑到胸" → weights(layer, bone, band)
        let weightRegex = try! NSRegularExpression(pattern: "(?:把)?([\\p{Han}A-Za-z_0-9]*?)(?:的)?(上半部分|上半身|上半|下半部分|下半身|下半|顶部|底部)?(?:全部)?(?:绑到|绑在|绑至|绑给)([\\p{Han}A-Za-z_0-9]+)")
        for m in weightRegex.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)) {
            let r = Range(m.range, in: text)!
            func group(_ i: Int) -> String { Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
            var a = ActionSpec(); a.preset = "weights"; a.target = group(1).isEmpty ? layerTarget : group(1); a.switchTo = group(3)
            switch group(2) {
            case "上半部分", "上半身", "上半": a.from = 0; a.to = 0.5
            case "下半部分", "下半身", "下半": a.from = 0.5; a.to = 1
            case "顶部": a.from = 0; a.to = 0.3
            case "底部": a.from = 0.7; a.to = 1
            default: a.from = 0; a.to = 1
            }
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        }
        // Cloth + templates
        for word in ["布料网格", "布料绑骨", "做成布料", "当布料", "斗篷", "披风", "cloth", "cape"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "cloth"; a.target = layerTarget
            if let n = numberNear(text, r), n > 1, n <= 6 { a.x = Double(n); a.y = Double(n) }
            a.hint = "bake"
            if text.contains("撕裂") || text.contains("tear") { a.hint += " tear"; a.from = 8 }
            a.returnToRest = true
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        // Stock scene templates are no longer planned by the editor.
        // Weight / curve / retime / IK / blend / mask / cutout helpers
        for word in ["修一下权重", "权重修一下", "平滑权重", "自动权重", "autoweights", "fix weights", "smooth weights"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "autoweights"; a.target = layerTarget; a.value = 2
            if text.contains("镜像") { a.hint = "mirror" }
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        // "(修一下|调整|优化|平滑)…权重" with up to four characters in between (e.g. 修一下身体权重)
        let weightFixRegex = try! NSRegularExpression(pattern: "(修|调整|优化|平滑|修一下)[^，。]{0,4}权重|权重[^，。]{0,3}(修|平滑|优化)")
        for m in weightFixRegex.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)) {
            guard let r = Range(m.range, in: text) else { continue }
            if out.contains(where: { $0.spec.preset == "autoweights" && !(r.upperBound <= $0.range.lowerBound || r.lowerBound >= $0.range.upperBound) }) { continue }
            var a = ActionSpec(); a.preset = "autoweights"; a.target = layerTarget; a.value = 2
            let windowS = text.index(r.lowerBound, offsetBy: -6, limitedBy: text.startIndex) ?? text.startIndex
            let windowE = text.index(r.upperBound, offsetBy: 6, limitedBy: text.endIndex) ?? text.endIndex
            if text[windowS..<windowE].contains("镜像") { a.hint = "mirror" }
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        }
        for (word, shape) in [("加个往复", "oscillate"), ("往复运动", "oscillate"), ("加个弹跳修饰", "bounce"), ("随机抖动修饰", "noise"), ("曲线平滑一点", "smooth"), ("平滑曲线", "smooth")] { for r in all(word) {
            var a = ActionSpec(); a.preset = "modifier"; a.shape = shape; a.target = ""; a.switchTo = ""
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        let retimeRegex = try! NSRegularExpression(pattern: "(?:把)?([0-9.]+)\\s*(?:到|至|~|-)\\s*([0-9.]+)\\s*(?:秒|s)?.*?(加快|放慢|提速|加速|慢放|speed up|slow down)\\s*([0-9.]+)?\\s*(?:倍|x)?")
        for m in retimeRegex.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)) {
            let r = Range(m.range, in: text)!
            func group(_ i: Int) -> String { Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
            var a = ActionSpec(); a.preset = "retime"; a.from = Double(group(1)) ?? 0; a.to = Double(group(2)) ?? projectHintDuration
            let faster = group(3).contains("加快") || group(3).contains("提速") || group(3).contains("加速") || group(3).contains("speed")
            let f = Double(group(4)) ?? 2
            a.value = faster ? f : 1 / f
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        }
        for word in ["ik 手柄", "ik手柄", "加个 ik", "ik 目标", "ik target", "ik handle", "加个ik", "ik控制"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "iktarget"; a.target = impliedBoneName(text, near: r) ?? ""
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        // Do not turn a generic "颜色" (or “颜色减淡”) into a second
        // color-blend action. The explicit studio phrase handles that mode.
        for mode in BlendMode.allCases where mode != .normal && mode != .color { for r in all(mode.displayName) {
            var a = ActionSpec(); a.preset = "blend"; a.shape = mode.rawValue; a.target = layerTarget
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        for word in ["去背景", "抠图", "抠出来", "remove background", "cutout"] { for r in all(word) {
            var a = ActionSpec(); a.preset = "cutout"; a.target = layerTarget
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        // Deletion: 删掉/删除/去掉 + layer or bone name
        for word in ["删掉", "删除", "去掉", "移除", "remove", "delete"] { for r in all(word) {
            let tail = String(text[r.upperBound...].prefix(24))
            guard !layerTarget.isEmpty, tail.contains(layerTarget) else { continue }
            var a = ActionSpec(); a.preset = "remove"; a.target = layerTarget
            out.append(SceneMatch(range: r, spec: a, advance: 0))
        } }
        // Drop matches nested inside a longer phrase (any preset): 单图自动绑骨 beats 自动绑骨, 跳个舞 beats 跳.
        let nested = out.map { m -> Bool in
            out.contains { o in o.range != m.range && o.range.lowerBound <= m.range.lowerBound && o.range.upperBound >= m.range.upperBound &&
                text.distance(from: o.range.lowerBound, to: o.range.upperBound) > text.distance(from: m.range.lowerBound, to: m.range.upperBound) }
        }
        for i in stride(from: out.count - 1, through: 0, by: -1) where nested[i] { out.remove(at: i) }
        return out
    }

    /// "加一颗星星" is a prop; "满天星星" is particles. Only ambiguous words require an "add" verb nearby.
    static func nearAdd(_ text: String, _ r: Range<String.Index>) -> Bool {
        let a = text.index(r.lowerBound, offsetBy: -4, limitedBy: text.startIndex) ?? text.startIndex
        let b = text.index(r.upperBound, offsetBy: 4, limitedBy: text.endIndex) ?? text.endIndex
        let w = text[a..<b]
        return ["加", "画", "放", "撒", "散布", "一颗", "一个", "add", "draw", "place", "put", "scatter"].contains { w.contains($0) }
    }

    static func firstColor(_ text: String) -> String? {
        for (k, v) in ColorNames.table where text.contains(k) && k.count >= 1 && !["天", "夜"].contains(k) { return v }
        return nil
    }

    static func quoted(in s: String) -> String? {
        for (l, r) in [("“", "”"), ("\"", "\""), ("「", "」"), ("‘", "’")] {
            if let a = s.firstIndex(of: Character(l)), let b = s.firstIndex(of: Character(r)), a < b {
                return String(s[s.index(after: a)..<b]).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    static func trailingText(_ text: String, after idx: String.Index, stop: [String]) -> String? {
        var rest = String(text[idx...])
        for s in stop { if let r = rest.range(of: s) { rest = String(rest[..<r.lowerBound]) } }
        rest = rest.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: ":：，,。"))
        return rest.isEmpty ? nil : String(rest.prefix(40))
    }

    /// "撒一些星星" is a scatter field, not a single prop.
    static func nearScatter(_ text: String, _ r: Range<String.Index>) -> Bool {
        let a = text.index(r.lowerBound, offsetBy: -5, limitedBy: text.startIndex) ?? text.startIndex
        let b = text.index(r.upperBound, offsetBy: 4, limitedBy: text.endIndex) ?? text.endIndex
        let w = text[a..<b]
        return ["撒", "散布", "scatter", "满天", "飘"].contains { w.contains($0) }
    }

    static var projectHintDuration: Double { 5 }
    static func impliedBoneName(_ text: String, near range: Range<String.Index>) -> String? {
        let before = String(text[..<range.lowerBound].suffix(20))
        let after = String(text[range.upperBound...].prefix(20))
        let options = ["左前臂", "右前臂", "左小臂", "右小臂", "左小腿", "右小腿",
                       "左手", "右手", "左脚", "右脚", "arm_l_fore", "arm_r_fore", "leg_l_lower", "leg_r_lower",
                       "left forearm", "right forearm", "left shin", "right shin"]
        return options.first { before.contains($0) } ?? options.first { after.contains($0) }
    }

    static func numberNear(_ text: String, _ r: Range<String.Index>) -> Int? {
        let a = text.index(r.lowerBound, offsetBy: -6, limitedBy: text.startIndex) ?? text.startIndex
        let b = text.index(r.upperBound, offsetBy: 8, limitedBy: text.endIndex) ?? text.endIndex
        let w = String(text[a..<b])
        if let n = w.range(of: "[0-9]+", options: .regularExpression).flatMap({ Int(w[$0]) }), n > 0 { return n }
        return numberWord(w)
    }

    /// Local-only exact grammar. Capture the requested count and interval
    /// before any planner is allowed to reinterpret them. No default range
    /// or fallback for incomplete or combined cycle commands.
    static func cyclePlan(_ prompt: String) -> PlanSpec? {
        let s = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(.init(charactersIn:"。.!！")))
        guard s.utf8.count <= 512 else { return nil }
        let count = #"([0-9]{1,6}|[一二两三四五六七八九十]{1,3})"#
        let number = #"([0-9]{1,6}(?:\.[0-9]{1,9})?)"#
        let whole = #"(?:(?:请|帮我)\s*)?(?:(?:把|将)\s*)?(?:当前工程|当前动画|整段动画|整段|全片|整片)?\s*循环\s*"#
        let unit = #"\s*(?:次|遍)(?:吧)?"#
        let range = #"(?:(?:请|帮我)\s*)?循环(?:区间)?\s*"# + number + #"\s*秒?\s*(?:到|至|~|—|-)\s*"# + number + #"\s*秒\s*(?:，|,)?\s*"# + count + unit
        func countValue(_ value: String) -> Int? {
            if let n=Int(value) { return n }
            if value.count == 1 { return numberWord(value) }
            if value == "二十" { return 20 }
            if value.count == 2, value.first == "十", let tail = value.last,
               let n = numberWord(String(tail)), (1...9).contains(n) { return 10+n }
            return nil
        }
        var a = ActionSpec()
        a.preset = "cycle"
        if let m = StudioPhrases.match(range,s) {
            a.shape = "range"; a.from = Double(m[1]) ?? -1; a.to = Double(m[2]) ?? -1
            a.repeatCount = countValue(m[3]) ?? 0
        } else if let m = StudioPhrases.match(whole + count + unit,s) ??
                              StudioPhrases.match(#"(?:please\s+)?loop\s+"# + count + #"\s*(?:times?|x)"#,s) {
            a.shape = "whole"; a.repeatCount = countValue(m[1]) ?? 0
        } else if s.hasPrefix("循环区间") || StudioPhrases.match(whole + #"[-+－＋0-9一二两三四五六七八九十].*"#,s) != nil {
            return StudioToolScope.reply(TimelineCycle.Problem.arguments.localizedDescription + "工程没有改动。")
        } else { return nil }
        guard TimelineCycle.accepts(a) else {
            return StudioToolScope.reply(TimelineCycle.Problem.arguments.localizedDescription + "工程没有改动。")
        }
        var plan = PlanSpec(); plan.title = "循环时间轴"; plan.actions = [a]; return plan
    }

    static func requestsCycle(_ prompt: String) -> Bool {
        let t = prompt.lowercased()
        let no = #"(?:不要|别|禁止|不许|不必|无需)\s*(?:把.{0,18})?\s*(?:循环|重复)|(?:do not|don't|never|no)\s+(?:loop|repeat)"#
        guard t.range(of:no,options:.regularExpression) == nil,
              !["循环播放","预览循环","检查循环","如何循环","怎么循环","how to repeat","how to loop"].contains(where:t.contains)
        else { return false }
        return ["循环","重复","loop","repeat"].contains(where:t.contains)
    }

    static func numberWord(_ s: String) -> Int? {
        if let n = s.range(of: "[0-9]+", options: .regularExpression).flatMap({ Int(s[$0]) }) { return n }
        let table = ["一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10]
        for (k, v) in table where s.contains(k) { return v }
        return nil
    }
}
