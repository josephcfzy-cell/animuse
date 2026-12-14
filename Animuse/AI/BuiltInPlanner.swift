import Foundation

/// Zero-dependency planner: recognises a vocabulary of Chinese / English motion phrases.
public enum BuiltInPlanner {

    struct Keyword {
        var preset: String
        var words: [String]
        var duration: Double
        var target: String
        var repeatDefault: Int
        var hint: String = ""
    }

    static let table: [Keyword] = [
        Keyword(preset: "dance", words: ["跳个舞", "跳支舞", "来一段舞", "跳舞", "舞蹈", "扭一扭", "dance"], duration: 3, target: "", repeatDefault: 1),
        Keyword(preset: "wave", words: ["挥手", "挥挥手", "挥一挥", "挥动", "招手", "打招呼", "打个招呼", "招呼", "摆摆手", "wave", "hello", "say hi"], duration: 1.6, target: "", repeatDefault: 3),
        Keyword(preset: "nod", words: ["点头", "点点头", "nod"], duration: 0.6, target: "", repeatDefault: 2),
        Keyword(preset: "shake", words: ["摇头", "摇摇头", "shake head", "shake"], duration: 0.6, target: "", repeatDefault: 2),
        Keyword(preset: "tilt", words: ["歪头", "歪歪头", "tilt"], duration: 1.5, target: "", repeatDefault: 1),
        Keyword(preset: "tailwag", words: ["摇尾巴", "尾巴摇", "摇一摇尾巴", "tail wag", "wag"], duration: 2, target: "", repeatDefault: 1),
        Keyword(preset: "jump", words: ["跳起来", "跳跃", "跳一下", "跳", "jump", "hop"], duration: 1.1, target: "", repeatDefault: 1),
        Keyword(preset: "walk", words: ["走路", "步行", "走过来", "走过去", "走", "walk"], duration: 2.5, target: "", repeatDefault: 1),
        Keyword(preset: "run", words: ["跑步", "奔跑", "跑", "run"], duration: 2, target: "", repeatDefault: 1),
        Keyword(preset: "bounce", words: ["弹跳", "bounce"], duration: 1.6, target: "", repeatDefault: 3),
        Keyword(preset: "spin", words: ["转圈", "旋转", "spin", "turn around"], duration: 1.2, target: "", repeatDefault: 1),
        Keyword(preset: "point", words: ["指一指", "指向", "指", "point"], duration: 1.5, target: "", repeatDefault: 1),
        Keyword(preset: "clap", words: ["拍手", "鼓掌", "clap"], duration: 1.2, target: "", repeatDefault: 3),
        Keyword(preset: "breathe", words: ["呼吸", "breathe"], duration: 3, target: "", repeatDefault: 2),
        Keyword(preset: "squash", words: ["挤压", "squash"], duration: 1, target: "", repeatDefault: 2),
        Keyword(preset: "surprise", words: ["惊讶", "吃惊", "吓一跳", "surprise", "shock"], duration: 1.2, target: "", repeatDefault: 1),
        Keyword(preset: "think", words: ["思考", "想一想", "想一下", "think"], duration: 2, target: "", repeatDefault: 1),
        Keyword(preset: "enter", words: ["走进来", "入场", "走进", "enter", "walk in"], duration: 1.5, target: "", repeatDefault: 1),
        Keyword(preset: "exit", words: ["走出去", "出场", "离开", "exit", "leave", "walk out"], duration: 1.5, target: "", repeatDefault: 1),
        Keyword(preset: "talk", words: ["说话", "讲话", "说点什么", "talk", "speak"], duration: 2.5, target: "mouth", repeatDefault: 1),
        Keyword(preset: "blink", words: ["眨眼", "眨眨眼", "blink"], duration: 3, target: "eyes", repeatDefault: 3),
        Keyword(preset: "gesture", words: ["指向前方", "指一下", "指一指", "用手指指", "伸手指标", "point"], duration: 1.6, target: "", repeatDefault: 1, hint: "point"),
        Keyword(preset: "gesture", words: ["握紧拳头", "握紧拳", "握拳", "攥拳", "握起拳", "clench", "fist"], duration: 1.6, target: "", repeatDefault: 1, hint: "fist"),
        Keyword(preset: "gesture", words: ["托住", "捧住", "拿着", "hold"], duration: 1.8, target: "", repeatDefault: 1, hint: "hold"),
        Keyword(preset: "gesture", words: ["张开双手", "张开手", "摊开手", "伸出手", "open hand"], duration: 1.4, target: "", repeatDefault: 1, hint: "open"),
        Keyword(preset: "look", words: ["看左边", "向左看", "look left"], duration: 1.5, target: "eyes", repeatDefault: 1, hint: "left"),
        Keyword(preset: "look", words: ["看右边", "向右看", "look right"], duration: 1.5, target: "eyes", repeatDefault: 1, hint: "right"),
        Keyword(preset: "look", words: ["看上面", "向上看", "look up"], duration: 1.5, target: "eyes", repeatDefault: 1, hint: "up"),
        Keyword(preset: "look", words: ["看下面", "向下看", "look down"], duration: 1.5, target: "eyes", repeatDefault: 1, hint: "down"),
        Keyword(preset: "expression", words: ["笑一下", "开心地笑", "笑", "难过", "伤心", "生气", "吃惊", "happy", "smile", "sad", "angry"], duration: 1.5, target: "", repeatDefault: 1),
        Keyword(preset: "shrug", words: ["耸肩", "耸耸肩", "shrug"], duration: 1.4, target: "", repeatDefault: 1),
        Keyword(preset: "kick", words: ["踢腿", "踢一脚", "踢", "kick"], duration: 1.1, target: "", repeatDefault: 1),
        Keyword(preset: "punch", words: ["出拳", "打一拳", "挥拳", "punch"], duration: 1, target: "", repeatDefault: 1),
        Keyword(preset: "sit", words: ["蹲下", "坐下", "蹲", "sit down", "squat"], duration: 1.2, target: "", repeatDefault: 1),
        Keyword(preset: "stand", words: ["站起来", "站起", "stand up"], duration: 1, target: "", repeatDefault: 1),
        Keyword(preset: "look_around", words: ["张望", "左右看看", "四处张望", "东张西望", "look around"], duration: 2, target: "", repeatDefault: 1),
        Keyword(preset: "sneeze", words: ["打喷嚏", "喷嚏", "sneeze"], duration: 1.1, target: "", repeatDefault: 1),
        Keyword(preset: "bow", words: ["鞠躬", "低头", "bow"], duration: 1.8, target: "", repeatDefault: 1)
    ]

    struct Match { var range: Range<String.Index>; var keyword: Keyword }

    static let chineseNumbers: [(String, Int)] = [("两", 2), ("二", 2), ("三", 3), ("四", 4), ("五", 5), ("六", 6), ("七", 7), ("八", 8), ("九", 9), ("十", 10)]

    public static func plan(prompt: String, layerNames: [String] = []) -> PlanSpec {
        if let exact = StudioPhrases.plan(prompt) { return exact }
        return phrases(prompt: prompt, layerNames: layerNames)
    }

    fileprivate static func phrases(prompt: String, layerNames: [String]) -> PlanSpec {
        let text = prompt.lowercased()
        struct Item { var pos: Int; var action: ActionSpec; var advance: Double }
        var items: [Item] = []
        func pos(_ r: Range<String.Index>) -> Int { text.distance(from: text.startIndex, to: r.lowerBound) }

        // 1. Motion keywords
        var matches: [Match] = []
        for kw in table {
            for w in kw.words {
                var start = text.startIndex
                while let r = text.range(of: w, range: start..<text.endIndex) {
                    matches.append(Match(range: r, keyword: kw))
                    start = r.upperBound
                }
            }
        }
        let nested = matches.map { m -> Bool in
            let ml = text.distance(from: m.range.lowerBound, to: m.range.upperBound)
            return matches.contains { o in
                guard o.range != m.range else { return false }
                guard o.range.lowerBound <= m.range.lowerBound, o.range.upperBound >= m.range.upperBound else { return false }
                return text.distance(from: o.range.lowerBound, to: o.range.upperBound) > ml
            }
        }
        for i in stride(from: matches.count - 1, through: 0, by: -1) where nested[i] { matches.remove(at: i) }
        for m in matches {
            var a = ActionSpec()
            a.preset = m.keyword.preset
            a.target = m.keyword.target
            a.hint = m.keyword.hint
            if a.preset == "expression" { a.hint = String(text[m.range]) }
            a.duration = m.keyword.duration
            a.repeatCount = m.keyword.repeatDefault
            a.side = sideHint(text, around: m.range)
            let windowStart = text.index(m.range.lowerBound, offsetBy: -8, limitedBy: text.startIndex) ?? text.startIndex
            let windowEnd = text.index(m.range.upperBound, offsetBy: 6, limitedBy: text.endIndex) ?? text.endIndex
            let window = String(text[windowStart..<windowEnd])
            if let r = window.range(of: "[0-9]+", options: .regularExpression), let n = Int(window[r]), n > 0 {
                a.repeatCount = max(1, min(12, n))
            } else {
                for (w, n) in chineseNumbers where window.contains(w) { a.repeatCount = n; break }
            }
            if window.contains("快") || window.contains("faster") || window.contains("quick") { a.intensity = 1.3; a.duration *= 0.8 }
            if window.contains("慢") || window.contains("slower") || window.contains("slow") { a.intensity = 0.7; a.duration *= 1.3 }
            if a.preset == "walk" || a.preset == "run" { a.repeatCount = 1 }
            if ["jump", "nod", "shake", "spin", "surprise"].contains(a.preset) { a.duration *= Double(a.repeatCount) }
            items.append(Item(pos: pos(m.range), action: a, advance: a.duration))
        }

        // 2. Scene intents (text / props / particles / effects / camera / physics / clips …)
        for sm in ScenePlanner.matches(original: prompt, lower: text, layerNames: layerNames) {
            items.append(Item(pos: pos(sm.range), action: sm.spec, advance: sm.advance))
        }

        var plan = PlanSpec()
        plan.title = String(prompt.prefix(40))
        if text.contains("清空") || text.contains("clear") || text.contains("reset") { plan.clearFirst = true }
        items.sort { $0.pos < $1.pos }
        guard !items.isEmpty else { return plan }

        let parallel = ["同时", "一边", "并", "while", " and ", "&", "along with", "with "].contains { text.contains($0) }
            || text.components(separatedBy: "边").count >= 3
        var cursor = 0.0
        for (i, item) in items.enumerated() {
            var a = item.action
            a.start = parallel ? Double(i) * 0.15 : cursor
            cursor += a.duration > 0 && item.advance > 0 ? item.advance : (item.advance > 0 ? item.advance : 0)
            if a.preset == "cycle" { a.start = 0 }
            plan.actions.append(a)
        }
        return plan
    }

    static func sideHint(_ text: String, around range: Range<String.Index>) -> String {
        let s = text.index(range.lowerBound, offsetBy: -4, limitedBy: text.startIndex) ?? text.startIndex
        let e = text.index(range.upperBound, offsetBy: 3, limitedBy: text.endIndex) ?? text.endIndex
        let w = text[s..<e]
        if w.contains("左") || w.contains("left") { return "left" }
        if w.contains("右") || w.contains("right") { return "right" }
        return ""
    }

    public static let helpText = "试试：挥手 / 点头 / 摇头 / 歪头 / 跳一下 / 走路 / 跑步 / 跳舞 / 转圈 / 拍手 / 指向前方 / 说话 / 眨眼 / 看左边 / 摇尾巴 / 走进来 / 走出去 / 呼吸 / 惊讶 / 思考。可以组合：“挥挥手然后跳两下”、“一边走一边说话”、“左边手打招呼”。专业指令：第 1 秒冻结骨骼 head；镜头右移 120 像素，持续 2 秒；镜头移焦到 5 米，持续 2 秒。输入「预演：镜头右移 120 像素，持续 2 秒」可先对照画面。还可以「保存图层组合 全景」「新建画格轨 草稿」。想限制 AI 只能调用指定工具，可先发「检查AI工具」。"
}

/// Planner protocol adapter for the built-in phrase planner.
public struct BuiltInPlannerService: Planner {
    public let name = "Built-in"
    public init() {}
    public func plan(prompt: String, context: PlannerContext) async throws -> PlanSpec {
        if let exact = StudioPhrases.plan(prompt) { return exact }
        var plan = BuiltInPlanner.phrases(prompt: prompt, layerNames: context.layerNames)
        // Chat-level requests (export, projects, clip settings, move / resize / recolour…) sit on top of the phrase planner.
        let hasMotion = plan.actions.contains { MotionLibrary.bonePresets.contains($0.preset) || MotionLibrary.layerPresets.contains($0.preset) }
        let chat = ChatPlanner.matches(original: prompt, lower: prompt.lowercased(), layerNames: context.layerNames,
                                       duration: context.duration, hasMotion: hasMotion)
        let existing = Set(plan.actions.map { $0.preset })
        for c in chat where !existing.contains(c.preset) || c.preset == "raw" {
            // Deliberately ordered: an interval edit is not a second global "speed"
            // command, and looping playback does not duplicate any keys.
            if existing.contains("retime") && c.preset == "speed" { continue }
            if c.preset == "clip" && !c.hint.isEmpty {
                plan.actions.removeAll { $0.preset == "cycle" }
            }
            plan.actions.append(c)
        }
        // A scene brings its own weather; drop the separate weather action the phrase planner added for the same words.
        if let sc = plan.actions.first(where: { $0.preset == "scene" }) {
            let effective = (sc.shape.isEmpty ? (SceneComposer.theme(id: sc.text)?.weather ?? "") : sc.shape).lowercased()
            if effective == "none" {
                plan.actions.removeAll { $0.preset == "particles" }
            } else if !effective.isEmpty {
                plan.actions.removeAll { $0.preset == "particles" && $0.shape.lowercased() == effective }
            }
        }
        return plan
    }
}
