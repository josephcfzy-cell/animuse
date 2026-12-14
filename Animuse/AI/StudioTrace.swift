import Foundation

/// A guide edits the current viewport, never a track. Keep this out of Project,
/// the render graph, cloud state, and document undo. Its independent history is
/// conditional on an unchanged live viewport and belongs to one window.
enum StudioTrace {
    static let modes = ["guide_inspect","guide_sampling","guide_shift","guide_side","guide_power","guide_reset","guide_undo","guide_redo"]
    static let instructions = """
    - editor_desk guide commands, standalone + reviewed, never mixed with document edits. shape guide_inspect (local only), guide_sampling target frames|selectedKeys|sceneKeys value integer count per side 1..6 opacity 0.05..1 (enables preview), guide_shift target past|future x,y px ±4096 rotate degrees ±180 size zoom 0.2..4, guide_side target past|future hint on|off, guide_power hint on|off. Preserve other settings. guide_reset target past|future or guide_undo / guide_redo only by exact local command. No effect on files or exports.
    """
    static let examples = """
    检查描摹参考（单独发送，以下每行亦同）
    描摹采样 相邻帧 每侧3张 不透明度0.3
    描摹采样 选中关键帧 每侧2张 不透明度0.5
    描摹采样 场景关键帧 每侧4张 不透明度0.4
    移位描摹 过去 偏移12,-5 旋转15 缩放1.2
    描摹参考 将来 隐藏
    描摹参考 开启
    复位描摹 过去
    撤销描摹 / 重做描摹
    """
    static func mentions(_ s: String) -> Bool {
        ["描摹采样","移位描摹","描摹参考","复位描摹","撤销描摹","重做描摹","guide_","onion guide"].contains(where:s.contains)
    }

    struct View: Equatable {
        var on: Bool
        var count: Int
        var opacity: Double
        var settings: TraceSettings

        func describe(in p: Project, at t: Double, bone: UUID?, layer: UUID?) -> String {
            let samples = on ? settings.samples(in:p,at:t,count:count,boneID:bone,layerID:layer) : []
            func side(_ past: Bool) -> String {
                let visible = past ? settings.pastVisible : settings.futureVisible
                let placement = past ? settings.past : settings.future
                let times = samples.filter { $0.past == past }.map { String(format:"%.5f",$0.time) }.joined(separator:"、")
                return (past ? "过去" : "将来") + (visible ? "（可见）" : "（隐藏）") +
                    " · 位移 \(placement.x),\(placement.y) px · \(placement.degrees)° · ×\(placement.zoom)" +
                    "\n参考秒数：" + (times.isEmpty ? "无" : times)
            }
            return "描摹参考 · " + (on ? "已开启" : "已关闭") +
                " · \(settings.mode.title) · 每侧最多 \(count) 张 · 默认不透明度 \(opacity)" +
                "\n" + side(true) + "\n" + side(false)
        }
    }
    struct Change: Equatable {
        let before: View, after: View
    }
    struct Log: Equatable {
        var undo: [Change] = [], redo: [Change] = []
    }
    struct Proposal {
        let before: View, after: View
        let originalLog: Log, log: Log
        let playhead: Double
        let bone: UUID?, layer: UUID?
        let explanation: String
    }

    enum Request {
        case inspect, undo, redo
        case sampling(TraceMode, Int, Double)
        case shift(Bool, TracePlacement)
        case side(Bool, Bool)
        case power(Bool)
    }

    static func required(_ shape:String) -> [ActionSpec.CodingKeys] {
        switch shape {
        case "guide_sampling": return [.value,.opacity]
        case "guide_shift": return [.x,.y,.rotate,.size]
        default: return []
        }
    }
    static func decode(_ a:ActionSpec) -> Request? {
        var c = StudioDesk.action(a.shape)
        let result: Request
        switch a.shape {
        case "guide_inspect": result = .inspect
        case "guide_undo": result = .undo
        case "guide_redo": result = .redo
        case "guide_sampling":
            guard let mode = TraceMode(rawValue:a.target), let count = Int(exactly:a.value),
                  (1...6).contains(count), (0.05...1).contains(a.opacity) else { return nil }
            c.target = a.target; c.value = a.value; c.opacity = a.opacity
            result = .sampling(mode, count, a.opacity)
        case "guide_shift","guide_reset","guide_side":
            guard ["past","future"].contains(a.target) else { return nil }
            let past = a.target == "past"
            c.target = a.target
            if a.shape == "guide_reset" { result = .shift(past, TracePlacement()) }
            else if a.shape == "guide_shift" {
                guard abs(a.x) <= 4096, abs(a.y) <= 4096, abs(a.rotate) <= 180, (0.2...4).contains(a.size) else { return nil }
                c.x = a.x; c.y = a.y; c.rotate = a.rotate; c.size = a.size
                result = .shift(past, TracePlacement(x:a.x,y:a.y,degrees:a.rotate,zoom:a.size))
            } else {
                guard ["on","off"].contains(a.hint) else { return nil }
                c.hint = a.hint
                result = .side(past,a.hint == "on")
            }
        case "guide_power":
            guard ["on","off"].contains(a.hint) else { return nil }
            c.hint = a.hint
            result = .power(a.hint == "on")
        default: return nil
        }
        return c == a ? result : nil
    }

    static func command(_ s:String) -> ActionSpec? {
        if s == "检查描摹参考" { return StudioDesk.action("guide_inspect") }
        if s == "撤销描摹" { return StudioDesk.action("guide_undo") }
        if s == "重做描摹" { return StudioDesk.action("guide_redo") }
        let n = #"([+-]?\d{1,5}(?:\.\d{1,6})?)"#
        if let m = StudioPhrases.match(#"描摹采样\s+(相邻帧|选中关键帧|场景关键帧)\s+每侧\s*([1-6])\s*张\s+不透明度\s*"# + n,s) {
            let mode: TraceMode = m[1] == "相邻帧" ? .frames : m[1] == "选中关键帧" ? .selectedKeys : .sceneKeys
            var a = StudioDesk.action("guide_sampling",target:mode.rawValue)
            a.value = Double(m[2]) ?? -1; a.opacity = Double(m[3]) ?? -1; return a
        }
        if let m = StudioPhrases.match(#"移位描摹\s+(过去|将来)\s+偏移\s*"# + n + #"\s*[,，]\s*"# + n + #"\s+旋转\s*"# + n + #"°?\s+缩放\s*"# + n,s) {
            var a = StudioDesk.action("guide_shift",target:m[1] == "过去" ? "past" : "future")
            a.x = Double(m[2]) ?? .nan; a.y = Double(m[3]) ?? .nan
            a.rotate = Double(m[4]) ?? .nan; a.size = Double(m[5]) ?? .nan; return a
        }
        if let m = StudioPhrases.match(#"描摹参考\s+(过去|将来)\s+(显示|隐藏)"#,s) {
            return StudioDesk.action("guide_side",target:m[1] == "过去" ? "past" : "future",hint:m[2] == "显示" ? "on" : "off")
        }
        if let m = StudioPhrases.match(#"描摹参考\s+(开启|关闭)"#,s) {
            return StudioDesk.action("guide_power",hint:m[1] == "开启" ? "on" : "off")
        }
        if let m = StudioPhrases.match(#"复位描摹\s+(过去|将来)"#,s) {
            return StudioDesk.action("guide_reset",target:m[1] == "过去" ? "past" : "future")
        }
        return nil
    }
    static func refusal() -> PlanSpec {
        var plan = PlanSpec()
        plan.reply = "请单独指定参考设置，例如「描摹采样 相邻帧 每侧3张 不透明度0.3」。不修改工程。"
        return plan
    }
}
