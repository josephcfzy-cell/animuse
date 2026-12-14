import Foundation

/// A read-only, offline operation. The model never supplies paths, filenames,
/// executable names or flags. The app generates a closed, replayable recipe.
enum StudioRenderPlan {
    static let id = "render_plan"
    static let instructions = """
    - render_plan: one standalone read-only operation, clearFirst=false. Only for explicit requests. shape=batch requires integer from and to (zero-based, inclusive) and hint=sound|silent. Optional value=chunk size 1..65535 frames, text=svg or tiff16 for a matching extra sequence per chunk, explicit suffix 每12帧 附加svg. Creates a LOCAL job manifest, never uploads, renders or launches a process. “生成批渲染清单 2到7帧 有声”. shape=cache for “检查渲染缓存” or load for “检查工程负载” with no other arguments. These are CPU residency inspections, NOT GPU measurements.
    """

    private static func action(_ shape:String, first:Int = 0, last:Int = 0, hint:String = "") -> ActionSpec {
        var a = ActionSpec()
        a.preset = id; a.shape = shape; a.from = Double(first); a.to = Double(last); a.hint = hint
        return a
    }

    static func valid(_ a:ActionSpec) -> Bool {
        switch a.shape {
        case "cache","load": return a == action(a.shape)
        case "batch":
            guard let first = Int(exactly:a.from), let last = Int(exactly:a.to),
                  (0...999999).contains(first), (first...999999).contains(last),
                  ["sound","silent"].contains(a.hint) else { return false }
            guard let chunk = Int(exactly:a.value), (0...65535).contains(chunk),
                  ["","svg","tiff16"].contains(a.text) else { return false }
            let count = chunk == 0 ? 1 : ((last-first)/chunk+1)
            guard count * (a.text.isEmpty ? 1 : 2) + 2 <= 256,
                  a.text.isEmpty || chunk > 0 || last-first < 65535 else { return false }
            var expected = action("batch",first:first,last:last,hint:a.hint)
            expected.value = a.value; expected.text = a.text
            return a == expected
        default: return false
        }
    }

    private static func refusal() -> PlanSpec {
        var p = PlanSpec()
        p.reply = "请单独发送「生成批渲染清单 2到7帧 有声」「检查渲染缓存」或「检查工程负载」。清单可改为静音；不指定路径，也不自动启动渲染。"
        return p
    }

    static func mentions(_ raw:String) -> Bool {
        let t = raw.lowercased().filter { !$0.isWhitespace }
        return ["批渲染清单","渲染缓存","工程负载","render_plan","rendermanifest","rendercache","projectload"].contains(where:t.contains)
    }

    // Keep conversational plans reachable by all three planners, but only
    // within a path-free grammar. Both bounds and audio intent must be
    // explicit and identical to a provider's response.
    static func freePlan(_ raw:String) -> PlanSpec? {
        let t = raw.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。!！?？")))
        guard t.utf8.count <= 192, t.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        let a:ActionSpec
        if let m = StudioPhrases.match(#"(?:请|麻烦|能否)?(?:帮我)?(?:为|把)第?\s*([0-9]{1,6})\s*帧?\s*(?:到|至)\s*第?\s*([0-9]{1,6})\s*帧(?:生成|做)(?:一份)?(有声|静音)(?:的)?批渲染清单(?:吗)?"#,t),
           let first = Int(m[1]), let last = Int(m[2]), first <= last {
            a = action("batch",first:first,last:last,hint:m[3] == "有声" ? "sound" : "silent")
        } else if let m = StudioPhrases.match(#"(?:请|麻烦|能否)?(?:帮我)?(?:查看一下|看一下|检查一下)(?:当前|这个)?(工程负载|渲染缓存)(?:情况)?(?:吗)?"#,t) {
            a = action(m[1] == "工程负载" ? "load" : "cache")
        } else { return nil }
        var p = PlanSpec(); p.actions = [a]; return p
    }

    static func localPlan(_ raw:String) -> PlanSpec? {
        let t = raw.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。!！"))).lowercased()
        guard mentions(raw), freePlan(raw) == nil else { return nil }
        guard t.utf8.count <= 192, !t.contains("\n") else { return refusal() }
        let a: ActionSpec
        switch t {
        case "检查渲染缓存","查看渲染缓存","inspect render cache": a = action("cache")
        case "检查工程负载","查看工程负载","inspect project load": a = action("load")
        default:
            guard let m = StudioPhrases.match(#"(?:生成批渲染清单|render manifest)\s*([0-9]{1,6})\s*(?:到|至|-|to)\s*([0-9]{1,6})帧?\s*(有声|静音|sound|silent)(?:\s+每([1-9][0-9]{0,4})帧)?(?:\s+附加(svg|tiff16))?"#,t),
                  let start = Int(m[1]), let end = Int(m[2]), start <= end else { return refusal() }
            var job = action("batch",first:start,last:end,hint:["有声","sound"].contains(m[3]) ? "sound" : "silent")
            job.value = Double(m[4]) ?? 0; job.text = m[5]
            guard valid(job) else { return refusal() }
            a = job
        }
        var result = PlanSpec(); result.actions = [a]; return result
    }

    static func checked(_ plan:PlanSpec,prompt:String) -> PlanSpec? {
        let literal = localPlan(prompt) ?? freePlan(prompt)
        guard literal != nil || plan.actions.contains(where:{ $0.preset == id }) else { return nil }
        guard let literal, !plan.clearFirst, plan.actions.count == 1,
              plan.actions == literal.actions, valid(plan.actions[0]) else { return refusal() }
        return literal
    }
}
