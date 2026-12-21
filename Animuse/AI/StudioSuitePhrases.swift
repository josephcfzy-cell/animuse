import Foundation

extension StudioPhrases {
    static func projectCameraCommand(_ text: String) -> ActionSpec? {
        if text.utf8.count <= 2048,
           let m = match(#"(?:三维|3D)投影\s*([\p{Han}A-Za-z0-9_.·#-]{1,80})\s+(?:网格景深|projectdof)\s*(开启|关闭|重采样|0|1)"#,text) {
            var a = ActionSpec()
            a.preset = "mesh_adjust"; a.shape = "projectdof"; a.target = m[1]
            a.value = (m[2] == "关闭" || m[2] == "0") ? 0 : 1
            return a
        }
        guard text.utf8.count <= 2048,
              let m = match(#"(?:三维|3D)投影\s*([\p{Han}A-Za-z0-9_.·#-]{1,80})\s+(?:工程镜头|工程相机|projectcamera)\s*([+-]?[0-9]{1,7}(?:\.[0-9]{1,7})?)"#, text),
              let ratio = Double(m[2]) else { return nil }
        var a = ActionSpec()
        a.preset = "mesh_adjust"; a.shape = "projectcamera"; a.target = m[1]; a.value = ratio
        return a
    }

    static func marqueeCommand(_ t: String) -> ActionSpec? {
        guard t.utf8.count <= 2048, t.contains("框选") else { return nil }
        let n = #"([+-]?[0-9]{1,7}(?:\.[0-9]{1,7})?)"#
        let time = #"(?:在?第?\s*"# + n + #"\s*秒(?:时|处)?[，,]?\s*)?"#
        let pair = #"[(（]?\s*"# + n + #"\s*[,，]\s*"# + n + #"\s*[)）]?"#
        let box = #"(全含|相交)?框选(?:图层|多层)\s*"# + pair + #"\s*(?:到|至)\s*"# + pair
        let pivot = #"\s+主选\s*([\p{Han}A-Za-z0-9_.·#-]{1,80})"#
        let move = #"(?:\s+(?:位移|偏移|移动)\s*"# + pair + #")?"#
        let turn = #"(?:\s+旋转\s*"# + n + #"(?:度|°)?)?"#
        let zoom = #"(?:\s+缩放\s*"# + n + #"倍?)?"#
        guard let m = match(time+box+pivot+move+turn+zoom,t) else { return nil }
        var a = ActionSpec()
        a.preset = "layer_transform_group"; a.start = Double(m[1]) ?? 0
        a.shape = m[2] == "全含" ? "inside" : "crossing"
        a.x = Double(m[3]) ?? .nan; a.y = Double(m[4]) ?? .nan
        a.from = Double(m[5]) ?? .nan; a.to = Double(m[6]) ?? .nan
        a.target = m[7]; a.moveX = Double(m[8]) ?? 0; a.moveY = Double(m[9]) ?? 0
        a.rotate = Double(m[10]) ?? 0; a.scaleX = Double(m[11]) ?? 1
        return a
    }

    /// Full-clause commands only. Never recycle unparsed clauses as movement,
    /// layer deletion, file export or a camera request.
    static func suiteCommand(_ t: String, name: String, time: String) -> ActionSpec? {
        let n = #"([+-]?[0-9]{1,7}(?:\.[0-9]{1,7})?)"#
        let pair = n + #"\s*[,，]\s*"# + n
        let shape = name + #"\s+([0-9]{1,5})"#
        let anchor = shape + #"\s*[:：]\s*([0-9]{1,5})"#
        let list = #"([\p{Han}A-Za-z0-9_.·#、,，-]{1,1024})"#
        var a = ActionSpec()
        func target(_ m: [String], at i: Int) {
            a.target = m[i]; a.from = Double(m[i+1]) ?? .nan
        }
        if let m = match(time + #"(基准笔触|笔触键|笔触关键帧)\s*"# + anchor + #"\s+(?:宽度?\s*)?"# + n + #"\s+(#[A-Fa-f0-9]{6}(?:[A-Fa-f0-9]{2})?)"#, t) {
            a.preset = "ink_stop"; a.start = Double(m[1]) ?? 0; a.shape = m[2] == "基准笔触" ? "base" : "key"
            target(m,at:3); a.to = Double(m[5]) ?? .nan; a.value = Double(m[6]) ?? .nan; a.color = m[7]; return a
        }
        // Native Moho drawing names often contain spaces. Keep the
        // trailing shape number and two endpoints mandatory and anchored.
        let exposureShape = #"([^,，、;/\\；\n]{1,80}?)\s+([0-9]{1,5})"#
        let progress = time + #"(?:动态描边|描边进度)\s*"# + exposureShape + #"\s+"# + n + #"\s*(?:到|至|,|，)\s*"# + n
        let route = #"(?:\s+线宽\s*"# + n + #")?(?:\s+(连续正写|连续反写|分笔正写|分笔反写|分笔交替)(?:\s+错峰\s*"# + n + #")?)?"#
        if let m = match(progress + route, t) {
            a.preset = "ink_key"; a.start = Double(m[1]) ?? 0; target(m,at:2)
            a.x = Double(m[4]) ?? .nan; a.y = Double(m[5]) ?? .nan; a.scaleX = Double(m[6]) ?? 1
            if !m[7].isEmpty {
                guard let flow = InkFlow.allCases.first(where: { $0.label == m[7] }), flow.perPath || m[8].isEmpty else { return nil }
                a.shape = flow.rawValue; a.value = Double(m[8]) ?? 0
            }
            return a
        }
        if let m = match(#"笔刷噪声节拍\s*"# + shape + #"\s+(随动|按秒|每\s*([1-9][0-9]{0,2})\s*帧)"#,t) {
            a.preset = "ink_brush"; a.shape = "clock"; target(m,at:1)
            a.to = m[3] == "随动" ? 0 : m[3] == "按秒" ? -1 : (Double(m[4]) ?? .nan)
            return a
        }
        let keyedBrush = time + #"笔刷噪声键\s*"# + shape + #"\s+抖动\s*"# + n + #"\s+粗细\s*"# + n + #"\s+色差\s*"# + n
        if let m = match(keyedBrush,t) {
            a.preset = "ink_brush"; a.shape = "key"; a.start = Double(m[1]) ?? 0; target(m,at:2)
            a.size = Double(m[4]) ?? .nan; a.x = Double(m[5]) ?? .nan; a.y = Double(m[6]) ?? .nan
            return a
        }
        if let m = match(time + #"删除笔刷噪声键\s*"# + shape,t) {
            a.preset = "ink_delete"; a.shape = "brush"; a.start = Double(m[1]) ?? 0; target(m,at:2)
            return a
        }
        let brush = #"笔刷噪声\s*"# + shape + #"\s+抖动\s*"# + n + #"\s+粗细\s*"# + n + #"\s+色差\s*"# + n
        if let m = match(brush + #"\s+种子\s*([0-9]{1,7})\s+帧率\s*"# + n, t) {
            a.preset = "ink_brush"; target(m,at:1)
            a.size = Double(m[3]) ?? .nan; a.x = Double(m[4]) ?? .nan; a.y = Double(m[5]) ?? .nan
            a.to = Double(m[6]) ?? .nan; a.value = Double(m[7]) ?? .nan; return a
        }
        let inkEdge = exposureShape + #"\s*[:：]\s*([0-9]{1,5})"#
        if let m = match(#"(隐藏|显示)线段\s*"# + inkEdge,t) {
            a.preset = "ink_edge"; a.hint = m[1] == "隐藏" ? "hide" : "show"
            target(m,at:2); a.to = Double(m[4]) ?? .nan; return a
        }
        if let m = match(time + #"删除(基准笔触|笔触键|笔触关键帧)\s*"# + anchor,t) {
            a.preset = "ink_delete"; a.shape = m[2] == "基准笔触" ? "base" : "key"
            a.start = Double(m[1]) ?? 0; target(m,at:3); a.to = Double(m[5]) ?? .nan; return a
        }
        if let m = match(time + #"删除描边进度键?\s*"# + shape,t) {
            a.preset = "ink_delete"; a.shape = "reveal"; a.start = Double(m[1]) ?? 0; target(m,at:2); return a
        }
        if let m = match(#"清除笔触\s*"# + shape,t) { a.preset = "ink_clear"; target(m,at:1); return a }
        if let m = match(time + #"删除形状排序键\s*"# + name,t) {
            a.preset = "shape_stack"; a.target = m[2]; a.shape = "removeKey"; a.start = Double(m[1]) ?? 0; return a
        }
        if let m = match(time + #"形状排序(键?)\s*"# + name + #"\s+([0-9:,，、]{1,1024})\s+(前移|后移|置顶|置底|相邻)"#,t) {
            a.preset = "shape_stack"; a.target = m[3]; a.switchTo = m[4]
            if !m[1].isEmpty || !m[2].isEmpty { a.start = Double(m[1]) ?? 0; a.hint = "key" }
            a.shape = ["前移":"forward","后移":"backward","置顶":"front","置底":"back","相邻":"neighbors"][m[5]] ?? ""; return a
        }
        if let m = match(#"(矢量填色|油漆桶|本层描摹|原线填色|跨层描摹|可见层填色|画面描摹)\s*"# + name + #"\s+"# + pair + #"\s+补缝\s*"# + n + #"\s+(#[A-Fa-f0-9]{6})"#,t) {
            a.preset = "vector_bucket"; a.target = m[2]; a.x = Double(m[3]) ?? .nan; a.y = Double(m[4]) ?? .nan
            a.shape = ["原线填色":"vector","跨层描摹":"visible","可见层填色":"visible","画面描摹":"canvas"][m[1]] ?? ""
            a.value = Double(m[5]) ?? .nan; a.color = m[6]; return a
        }
        if let m = match(#"(闭环原线填色|微缝原线填色)\s*"# + name + #"\s+"# + pair + #"\s+(#[A-Fa-f0-9]{6})"#,t) {
            a.preset = "vector_bucket"; a.shape = m[1] == "微缝原线填色" ? "seam" : "ring"; a.target = m[2]
            a.x = Double(m[3]) ?? .nan; a.y = Double(m[4]) ?? .nan; a.color = m[5]; return a
        }
        if let m = match(#"固定填色\s*"# + name + #"\s+"# + pair,t) {
            a.preset = "vector_bucket"; a.shape = "bake"; a.target = m[1]
            a.x = Double(m[2]) ?? .nan; a.y = Double(m[3]) ?? .nan; a.value = 0; return a
        }
        if let m = match(#"(形状换色|同色替换|联动填色)\s*"# + name + #"\s+"# + pair + #"\s+(#[A-Fa-f0-9]{6})"#,t) {
            a.preset = "vector_bucket"; a.target = m[2]; a.x = Double(m[3]) ?? .nan; a.y = Double(m[4]) ?? .nan
            a.shape = m[1] == "同色替换" ? "swatch" : (m[1] == "联动填色" ? "linked" : "recolor"); a.color = m[5]; return a
        }
        if let m = match(#"(裁尾|焊接|切段)\s*"# + name + #"\s+"# + pair + #"\s+容差\s*"# + n,t) {
            a.preset = "vector_trim"; a.target = m[2]; a.x = Double(m[3]) ?? .nan; a.y = Double(m[4]) ?? .nan
            a.shape = ["裁尾":"tail","焊接":"weld","切段":"cut"][m[1]] ?? ""
            a.value = Double(m[5]) ?? .nan; return a
        }
        if let m = match(time + #"(?:切换父骨|动态父骨)\s*"# + name + #"\s+(?:切到|到|至)\s*"# + name,t) {
            a.preset = "bone_parent"; a.shape = "switch"; a.start = Double(m[1]) ?? 0
            a.target = m[2]; a.switchTo = m[3]; return a
        }
        if let m = match(time + #"(脱离父骨|删除父骨切换)\s*"# + name,t) {
            a.preset = "bone_parent"; a.shape = m[2] == "脱离父骨" ? "world" : "remove"
            a.start = Double(m[1]) ?? 0; a.target = m[3]; return a
        }
        if let m = match(#"(锁定|解锁)\s*IK\s*关节\s*"# + name,t) {
            a.preset = "ik_lock"; a.shape = m[1] == "锁定" ? "lock" : "unlock"; a.target = m[2]; return a
        }
        if let action = marqueeCommand(t) { return action }
        if let action = projectCameraCommand(t) { return action }
        let selection = name + #"\s*[:：]\s*"# + list
        if let m = match(time + #"多层变换\s*"# + selection + #"(?:\s+(?:位移|偏移)\s*"# + pair + #")?(?:\s+旋转\s*"# + n + #"(?:度|°)?)?(?:\s+缩放\s*"# + n + #"倍?)?"#,t) {
            a.preset = "layer_transform_group"; a.start = Double(m[1]) ?? 0; a.target = m[2]; a.switchTo = m[3]
            a.moveX = Double(m[4]) ?? 0; a.moveY = Double(m[5]) ?? 0
            a.rotate = Double(m[6]) ?? 0; a.scaleX = Double(m[7]) ?? 1; return a
        }
        if let m = match(#"多层(显示|隐藏)\s*"# + selection,t) {
            a.preset = "layer_visible_group"; a.hint = m[1] == "显示" ? "show" : "hide"
            a.target = m[2]; a.switchTo = m[3]; return a
        }
        let mesh = #"(?:三维|3D)投影\s*"# + name
        let kind = #"\s+(立方体|棱柱|面片|拉伸|旋转体|膨胀|cube|prism|quad|extrude|lathe|inflate)(?:\s+源\s*"# + name + #")?"#
        let depth = #"(?:\s+深度\s*"# + n + #")?(?:\s+旋转\s*"# + n + #"(?:度|°)?\s+([0-9]{1,3})帧)?"#
        if let m = match(#"(?:新建|创建)"# + mesh + kind + depth + #"(?:\s+(#[A-Fa-f0-9]{6}))?"#,t) {
            a.preset = "mesh_create"; a.target = m[1]
            a.shape = ["立方体":"cube","棱柱":"prism","面片":"quad","拉伸":"extrude","旋转体":"lathe","膨胀":"inflate"][m[2]] ?? m[2].lowercased()
            a.switchTo = m[3]; a.from = Double(m[4]) ?? (a.shape == "cube" ? 1 : 0.4); a.value = Double(m[5]) ?? 0; a.to = Double(m[6]) ?? 1
            let quad = a.shape == "quad"
            a.color = m[7].isEmpty ? (quad ? "#FFFFFF" : "#42BEEB") : m[7]
            a.x = quad ? 0 : 30; a.y = quad ? 0 : -20; a.size = 3; return a
        }
        if let m = match(mesh + #"\s+(偏航|俯仰|滚转|距离|旋转|帧数|灯光|深度|depth|yaw|pitch|roll|distance|spin|frames|light)\s*"# + n,t) {
            a.preset = "mesh_adjust"; a.target = m[1]
            a.shape = ["偏航":"yaw","俯仰":"pitch","滚转":"roll","距离":"distance","旋转":"spin","帧数":"frames","灯光":"light","深度":"depth"][m[2]] ?? m[2].lowercased()
            a.value = Double(m[3]) ?? .nan; return a
        }
        if let m = match(time + #"(?:合成|预演)多人排练\s*"# + selection,t) {
            a.preset = "cast_demo"; a.start = Double(m[1]) ?? 0; a.target = m[2]; a.switchTo = m[3]; return a
        }
        return nil
    }
}

extension StudioSuite {
    /// A model cannot infer a flood-fill point, submit an invented casting,
    /// or erase work when not explicitly asked. All successful edits still go
    /// through the real, revision-bound native preview.
    static func refusal(_ plan: PlanSpec, prompt: String, denied: Bool) -> String? {
        let studio = plan.actions.filter { edits.contains($0.preset) }
        let s = prompt.lowercased().filter { !$0.isWhitespace }
        if s.hasPrefix("微缝原线填色") || studio.contains(where:{ $0.preset == "vector_bucket" && $0.shape == "seam" }) {
            guard !plan.clearFirst, plan.actions.count == 1, let action = studio.first,
                  action.preset == "vector_bucket", action.shape == "seam", bucketRequested(action,by:prompt)
            else { return "请单独指定微缝原线填色，例如「微缝原线填色 线稿 40,30 #825AD9」。不自动改为描摹或焊接。" }
        }
        guard !studio.isEmpty else { return nil }
        if denied || ["无需","不必","不要","禁止","不允许","donot","never"].contains(where:s.contains) {
            return "没有执行编辑。请单独指定需要的操作。"
        }
        let regions = studio.filter { $0.preset == "layer_transform_group" && !$0.shape.isEmpty }
        if !regions.isEmpty || s.contains("框选图层") || s.contains("框选多层") {
            let clauses = prompt.components(separatedBy:CharacterSet(charactersIn:";；\n"))
            let requested = clauses.compactMap {
                StudioPhrases.marqueeCommand($0.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。!！"))))
            }
            guard !requested.isEmpty, requested == regions, !plan.clearFirst else {
                return "请明确框选坐标、主选和变换，例如：全含框选图层 80,40 到 280,150 主选 星 位移 24,0。"
            }
        }
        if let reason = StudioDirector.refusal(plan,prompt:prompt) { return reason }
        func mentions(_ words: [String]) -> Bool { words.contains(where:s.contains) }
        for a in studio {
            switch a.preset {
            case "ink_clear":
                guard mentions(["清除笔触","重置笔触","clearink","resetink"]) else { return "清除会移除整个形状的笔触及相关关键帧，请明确说「清除笔触 图层名 形状号」。" }
            case "ink_delete",
                 "bone_parent" where a.shape == "remove":
                guard mentions(["删除","移除","清除","去掉","remove","delete"]) else { return "请明确指定要删除的关键帧类型、目标和时间。" }
            case "bone_parent" where a.shape == "world":
                guard mentions(["脱离","解绑","世界坐标","解除","detach","unparent"]) else { return "请明确指定要脱离父骨的骨骼和时间。" }
            case "cast_demo":
                guard mentions(["合成多人排练","预演多人排练","syntheticrehearsal","castdemo"]),
                      names(a.switchTo).allSatisfy({ s.contains($0.lowercased().filter { !$0.isWhitespace }) }) else {
                    return "合成测试请指定演员，例如「合成多人排练 对话：甲头,乙头」。真人输入请单独发送「打开多人表演」。"
                }
            case "vector_bucket", "vector_trim":
                guard bucketRequested(a, by:prompt) else { return "请明确图层、操作、局部坐标和参数，例如「原线填色 线稿 40,30 补缝 2 #825AD9」或「裁尾 线稿 10,40 容差 3」。" }
            default: break
            }
        }
        return nil
    }

    private static func bucketRequested(_ a: ActionSpec, by prompt: String) -> Bool {
        guard prompt.utf8.count <= 8192 else { return false }
        let n = #"([+-]?[0-9]{1,7}(?:\.[0-9]{1,7})?)"#
        let layer = NSRegularExpression.escapedPattern(for:a.target)
        let trim = a.preset == "vector_trim"
        let mode: String
        switch (a.preset,a.shape) {
        case ("vector_bucket",""): mode = #"(?:矢量填色|油漆桶|本层描摹|(?<!原线)(?<!可见层)(?<!联动)(?<!固定)填色|填充|bucket|flood\s*fill)"#
        case ("vector_bucket","ring"), ("vector_bucket","seam"):
            let exact = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
            let operation = a.shape == "seam" ? "微缝原线填色" : "闭环原线填色"
            let pattern = operation + #"\s*"# + layer + #"\s+"# + n + #"\s*[,，]\s*"# + n + #"\s+(#[A-Fa-f0-9]{6})"#
            guard valid(a),let parsed = StudioPhrases.match(pattern,exact) else { return false }
            return Double(parsed[1]) == a.x && Double(parsed[2]) == a.y && parsed[3].uppercased() == a.color.uppercased()
        case ("vector_bucket","linked"): mode = "联动填色"
        case ("vector_bucket","bake"):
            // A freeze removes a live dependency. Require the complete local
            // command, never just an incidental mention of the word "填色".
            return valid(a) && prompt.components(separatedBy:CharacterSet(charactersIn:"；;\n")).contains {
                let exact = $0.trimmingCharacters(in:.whitespacesAndNewlines)
                let pattern = #"固定填色\s*"# + layer + #"\s+"# + n + #"\s*[,，]\s*"# + n
                guard let parsed = StudioPhrases.match(pattern,exact) else { return false }
                return Double(parsed[1]) == a.x && Double(parsed[2]) == a.y
            }
        case ("vector_bucket","vector"): mode = #"(?:原线填色|vector\s*fill)"#
        case ("vector_bucket","visible"): mode = #"(?:跨层描摹|可见层填色|visible\s*trace)"#
        case ("vector_bucket","canvas"): mode = #"(?:画面描摹|canvas\s*trace)"#
        case ("vector_bucket","recolor"): mode = #"(?:形状换色|recolor)"#
        case ("vector_bucket","swatch"): mode = #"(?:同色替换|replace\s*swatch)"#
        case ("vector_trim","tail"): mode = #"(?:裁尾|trim\s*tail)"#
        case ("vector_trim","weld"): mode = #"(?:焊接|weld)"#
        case ("vector_trim","cut"): mode = #"(?:切段|cut\s*span)"#
        default: return false
        }
        let scope = "(?:" + mode + #"\s*"# + layer + "|" + layer + #"\s*"# + mode + ")"
        let prefix = scope + #"\s+(?:局部|坐标|内点|seed)?\s*[(（]?\s*"# + n + #"\s*[,，]\s*"# + n + #"\s*[)）]?\s+"#
        let recolor = !trim && ["recolor","swatch","linked"].contains(a.shape)
        let paint = #"(#[a-f0-9]{6})(?![a-f0-9])"#
        let suffix = trim ? #"(?:容差|tolerance)\s*"# + n + #"(?![0-9.eE])"# :
            (recolor ? paint : #"(?:补缝|gap)\s*"# + n + #"\s+"# + paint)
        guard valid(a), let re = try? NSRegularExpression(pattern:prefix+suffix,options:.caseInsensitive) else { return false }
        let input = prompt as NSString
        let matches = re.matches(in:prompt,range:NSRange(location:0,length:input.length))
        return matches.contains { m in
            func part(_ i:Int) -> String { input.substring(with:m.range(at:i)) }
            guard Double(part(1)) == a.x, Double(part(2)) == a.y else { return false }
            if !recolor && Double(part(3)) != a.value { return false }
            return trim || part(recolor ? 3 : 4).uppercased() == a.color.uppercased()
        }
    }
}
