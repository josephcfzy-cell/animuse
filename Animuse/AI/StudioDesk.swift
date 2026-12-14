import Foundation

/// Separate from document operations: a response only proposes one reviewed
/// local preference change. No dynamic selector names or synthesized key events.
enum StudioDesk {
    static let id = "editor_desk"
    static let modes = ["command","inspect","bind","clear","layout","flag","color","tabs","strip","save","recall","remove","reset","undo","redo"] + StudioTrace.modes + StudioViewport.modes
    static let instructions = """
    - editor_desk: explicit workspace or shortcut request only; standalone, clearFirst=false. Local preview; never press a key. shape inspect|undo|redo|reset, save|recall|remove target exact preset (built-ins 原画 绑定 剪辑 审片); flag target panel|tools|bones|onion hint on|off; color target any|red|orange|green|blue|violet|cadetBlue|coral|pink|tan|turquoise|yellow; tabs or strip target all panel or tool IDs in desired order, comma-separated. layout hint auto|left|right|bottom target panel switchTo tool x side width 316..570 y bottom height 168..600 integer, both required. bind or clear target one of \(EditorDesk.Command.allCases.map(\.rawValue).joined(separator:"|")); bind hint cmd+[ctrl+][opt+][shift+]<a-z or 0-9> e.g. cmd+shift+r. Panel IDs ai,layers,bones,props,timeline,export; tool IDs rotate,ik,move,draw,points,weight,scatter,pan.
    \(StudioTrace.instructions)
    \(StudioViewport.instructions)
    """
    enum Request {
        case inspect
        case command(EditorDesk.Command)
        case guide(StudioTrace.Request)
        case viewport(StudioViewport.Request)
        case change(EditorDesk.Change)
    }
    static func action(_ mode: String, target: String = "", hint: String = "") -> ActionSpec {
        var a = ActionSpec(); a.preset = id; a.shape = mode; a.target = target; a.hint = hint; return a
    }
    static func decode(_ a: ActionSpec) -> Request? {
        guard a.preset == id, a.target.utf8.count <= 128, a.hint.utf8.count <= 48 else { return nil }
        if let guide = StudioTrace.decode(a) { return .guide(guide) }
        if let view = StudioViewport.decode(a) { return .viewport(view) }
        var c = action(a.shape)
        let out: Request
        switch a.shape {
        case "command":
            guard let command = EditorDesk.Command(rawValue:a.target) else { return nil }
            c.target = a.target; out = .command(command)
        case "inspect": out = .inspect
        case "undo": out = .change(.undo)
        case "redo": out = .change(.redo)
        case "reset": out = .change(.reset)
        case "save","recall","remove":
            guard EditorDesk.validName(a.target) else { return nil }
            c.target = a.target
            if a.shape == "recall" { out = .change(.recall(a.target)) }
            else if a.shape == "save" { out = .change(.save(a.target)) }
            else { out = .change(.remove(a.target)) }
        case "flag":
            guard ["tools","panel","bones","onion"].contains(a.target), ["on","off"].contains(a.hint) else { return nil }
            c.target = a.target; c.hint = a.hint; out = .change(.flag(a.target,a.hint == "on"))
        case "bind","clear":
            guard let command = EditorDesk.Command(rawValue:a.target) else { return nil }
            c.target = a.target
            if a.shape == "bind" {
                guard let chord = EditorDesk.Chord(wire:a.hint) else { return nil }
                c.hint = a.hint; out = .change(.bind(command,chord))
            } else { out = .change(.bind(command,nil)) }
        case "layout":
            guard let w = Int(exactly:a.x), (316...570).contains(w),
                  let h = Int(exactly:a.y), (168...600).contains(h),
                  let panel = EditorDesk.Command(rawValue:a.target), EditorDesk.panels.contains(panel),
                  let tool = EditorDesk.Command(rawValue:a.switchTo), EditorDesk.tools.contains(tool),
                  let dock = EditorDesk.Dock(rawValue:a.hint) else { return nil }
            c.target = a.target; c.hint = a.hint; c.switchTo = a.switchTo; c.x = a.x; c.y = a.y
            out = .change(.layout(dock,panel,tool,w,h))
        case "color":
            guard let mode = EditorDesk.ColorJump(rawValue:a.target) else { return nil }
            c.target = a.target; out = .change(.color(mode))
        case "tabs","strip":
            let parts = a.target.components(separatedBy:",")
            let commands = parts.compactMap(EditorDesk.Command.init(rawValue:))
            let allowed = a.shape == "tabs" ? EditorDesk.panels : EditorDesk.tools
            guard parts.count == commands.count, commands.count == allowed.count, Set(commands) == Set(allowed) else { return nil }
            c.target = a.target; out = .change(.order(commands,a.shape == "tabs"))
        default: return nil
        }
        return c == a ? out : nil
    }
    static func mentions(_ raw: String) -> Bool {
        let text = raw.lowercased()
        return StudioViewport.mentions(text) || StudioTrace.mentions(text) || ["工作区","快捷键","workspace","hotkey","shortcut","editor_desk"].contains(where:text.contains)
    }
    static func refusal() -> PlanSpec {
        var p = PlanSpec()
        p.reply = "请单独说明工作区改动。例如「检查快捷键」「设置快捷键 下一关键帧 cmd+shift+r」「切换工作区 原画」。不改变工程。"
        return p
    }
    /// Keep literal settings and names local. Natural-language requests may be
    /// sent to the configured planner, but only a preview can come back.
    static func localPlan(_ raw: String) -> PlanSpec? {
        guard mentions(raw) else { return nil }
        let t = raw.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。!！")))
        let lower = t.lowercased()
        guard t.utf8.count <= 512, !["不要","不想","别","do not","don't","；",";","\n","/", "\\","://"].contains(where:lower.contains) else { return refusal() }
        var a: ActionSpec
        let exact = ["检查工作区":"inspect","检查快捷键":"inspect","inspect workspace":"inspect",
                     "撤销工作区设置":"undo","重做工作区设置":"redo","重置工作区设置":"reset"]
        if StudioViewport.mentions(lower) {
            if let view = StudioViewport.command(t), StudioViewport.decode(view) != nil {
                var p = PlanSpec(); p.actions = [view]; return p
            }
            if StudioViewport.words.contains(where:t.hasPrefix) || StudioViewport.trackWords.contains(where:lower.contains) { return StudioViewport.refusal() }
            return nil
        }
        if StudioTrace.mentions(lower) {
            if let guide = StudioTrace.command(t), StudioTrace.decode(guide) != nil {
                var p = PlanSpec(); p.actions = [guide]; return p
            }
            // Leave a natural-language request for the selected planner; do
            // not let a malformed literal silently change a different setting.
            if ["检查描摹参考","描摹采样","移位描摹","描摹参考","复位描摹","撤销描摹","重做描摹"].contains(where:t.hasPrefix) { return StudioTrace.refusal() }
            return nil
        }
        if let mode = exact[lower] { a = action(mode) }
        else if let m = StudioPhrases.match(#"(保存|切换|删除)工作区\s+(.+)"#,t) {
            guard !["然后","并且","并导出","再导出","并删除","并保存","再保存"].contains(where:m[2].contains) else { return refusal() }
            a = action(m[1] == "保存" ? "save" : m[1] == "切换" ? "recall" : "remove",target:m[2])
        } else if let m = StudioPhrases.match(#"(设置|取消)快捷键\s+(\S+)(?:\s+(\S+))?"#,t) {
            guard let cmd = EditorDesk.Command.allCases.first(where:{ $0.title == m[2] || $0.rawValue == m[2] }) else { return refusal() }
            a = action(m[1] == "设置" ? "bind" : "clear",target:cmd.rawValue,hint:m[3].lowercased())
        } else if let m = StudioPhrases.match(#"工作区布局\s+(\w+)\s+(\w+)\s+(\w+)\s+([0-9]{3})\s+([0-9]{3})"#,t) {
            a = action("layout",target:m[2],hint:m[1]); a.switchTo = m[3]; a.x = Double(m[4]) ?? 0; a.y = Double(m[5]) ?? 0
        } else if let m = StudioPhrases.match(#"工作区显示\s+(\w+)\s+(on|off)"#,t) {
            a = action("flag",target:m[1],hint:m[2])
        } else if let m = StudioPhrases.match(#"工作区(色标|面板顺序|工具顺序)\s+([^\s]+)"#,t) {
            a = action(m[1] == "色标" ? "color" : m[1] == "面板顺序" ? "tabs" : "strip",target:m[2])
        } else {
            if ["设置快捷键","取消快捷键","工作区布局","工作区色标","工作区显示","保存工作区","删除工作区","切换工作区","撤销工作区","重做工作区","重置工作区","工作区面板顺序","工作区工具顺序"].contains(where:t.hasPrefix) { return refusal() }
            return nil
        }
        guard decode(a) != nil else { return refusal() }
        var plan = PlanSpec(); plan.actions = [a]; return plan
    }
    static func checked(_ plan: PlanSpec, prompt: String) -> PlanSpec? {
        if plan.actions.contains(where:{ $0.preset == id && $0.shape == "command" }) {
            guard prompt.hasPrefix("执行编辑命令"), let local = StudioDiscovery.localPlan(prompt),
                  !plan.clearFirst, local.actions == plan.actions else { return refusal() }
            return local
        }
        guard mentions(prompt) || plan.actions.contains(where:{ $0.preset == id }) else { return nil }
        guard mentions(prompt), plan.actions.count == 1, !plan.clearFirst, let a = plan.actions.first, decode(a) != nil else { return refusal() }
        // Only an explicit, fully parsed local request may reset, erase, or
        // replace a saved configuration. Never infer a delete from a vague ask.
        let text = prompt.lowercased()
        if StudioViewport.mentions(text) || StudioViewport.decode(a) != nil {
            guard StudioViewport.mentions(text), StudioViewport.decode(a) != nil,
                  !["不要","不想","别","do not","don't","；",";","\n"].contains(where:text.contains) else { return StudioViewport.refusal() }
            if let exact = localPlan(prompt) { return exact.actions == [a] ? exact : StudioViewport.refusal() }
            if a.shape.hasPrefix("view_track_") || StudioViewport.trackWords.contains(where:text.contains) { return StudioViewport.refusal() }
            if a.shape == "view_play" && !text.contains("开始预览播放") { return StudioViewport.refusal() }
            var response = PlanSpec(); response.actions = [a]; return response
        }
        if StudioTrace.mentions(text) || StudioTrace.decode(a) != nil {
            guard StudioTrace.mentions(text), StudioTrace.decode(a) != nil,
                  !["不要","不想","别","do not","don't","；",";","\n"].contains(where:text.contains) else { return StudioTrace.refusal() }
            if let exact = localPlan(prompt) {
                return exact.actions == [a] ? exact : StudioTrace.refusal()
            }
            guard !["guide_undo","guide_redo","guide_reset"].contains(a.shape) else { return StudioTrace.refusal() }
            var response = PlanSpec(); response.actions = [a]; return response
        }
        switch a.shape {
        case "reset","remove","clear","undo","redo": return refusal()
        case "save","recall":
            guard text.contains(a.target.lowercased()) else { return refusal() }
        case "bind":
            guard text.contains(a.hint), let cmd = EditorDesk.Command(rawValue:a.target),
                  text.contains(cmd.title.lowercased()) || text.contains(cmd.rawValue.lowercased()) else { return refusal() }
        default: break
        }
        var response = PlanSpec(); response.actions = [a]; return response
    }
}
