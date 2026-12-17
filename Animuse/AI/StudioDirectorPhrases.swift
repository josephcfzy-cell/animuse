import Foundation

extension StudioPhrases {
    static func directorCommand(_ t: String, name: String, time: String) -> ActionSpec? {
        let n = #"([+-]?[0-9]{1,10}(?:\.[0-9]{1,7})?)"#
        let xy = n + #"\s*[,，]\s*"# + n
        let color = #"(#[A-Fa-f0-9]{6})"#
        let path = #"([0-9.+,， \-]{3,1800})"#
        let layer = name + #"\s+([0-9]{1,2})"#
        var a = ActionSpec()
        if let m = match(#"新建针骨\s*"# + name + #"\s+源\s*"# + name + #"\s+位置\s*"# + xy + #"\s+半径\s*"# + n,t) {
            a.preset = "local_pin"; a.target = m[1]; a.switchTo = m[2]
            a.x = Double(m[3]) ?? .nan; a.y = Double(m[4]) ?? .nan; a.size = Double(m[5]) ?? .nan; return a
        }
        if let m = match(#"重设针骨中心\s*"# + name + #"\s+源\s*"# + name + #"\s+位置\s*"# + xy + #"\s+半径\s*"# + n,t) {
            a.preset = "local_pin"; a.shape = "center"; a.target = m[2]; a.switchTo = m[1]
            a.x = Double(m[3]) ?? .nan; a.y = Double(m[4]) ?? .nan; a.value = Double(m[5]) ?? .nan; return a
        }
        if let m = match(time + #"移动针骨\s*"# + name + #"\s+到\s*"# + xy,t) {
            a.preset = "local_pin_move"; a.start = Double(m[1]) ?? 0; a.target = m[2]
            a.x = Double(m[3]) ?? .nan; a.y = Double(m[4]) ?? .nan; return a
        }
        if let m = match(#"笔迹骨链\s*"# + name + #"\s+"# + path,t) {
            a.preset = "local_chain"; a.target = m[1]; a.text = m[2]; return a
        }
        let tip = #"(压感线|融合笔|扁锋|粉彩|干刷|叶片|星芒|自绘印章|freehand|blob|chisel|chalk|bristle|leaf|star|stamp)"#
        let stroke = time + #"(新建|追加)矢量画笔\s*"# + name + #"\s+"# + tip + #"\s+宽\s*"# + n + #"\s+"# + color
        let brushArgs = #"(?:\s+间距\s*"# + n + #")?(?:\s+角度\s*"# + n + #")?(?:\s+种子\s*([0-9]{1,7}))?(?:\s+纹理\s*([0-3]{64}))?(?:\s+压感透明\s*([0-9]{1,3})%?(?:\s+(等宽))?)?\s+"#
        if let m = match(stroke + brushArgs + path,t) {
            a.preset = "vector_brush"; a.start = Double(m[1]) ?? 0; a.hint = m[2] == "新建" ? "new" : "append"
            a.target = m[3]; a.shape = VectorBrush.Tip.allCases.first { $0.title == m[4] }?.rawValue ?? m[4].lowercased()
            a.size = Double(m[5]) ?? .nan; a.color = m[6]; a.scaleX = Double(m[7]) ?? 1; a.rotate = Double(m[8]) ?? 0
            a.to = Double(m[9]) ?? 0; a.switchTo = m[10]
            if !m[11].isEmpty {
                guard a.shape == "freehand", let value = Int(m[11]), (1...100).contains(value) else { return nil }
                a.value = Double(value); a.side = m[12].isEmpty ? "" : "constant"
            }
            a.text = m[13]; return a
        }
        if let m = match(time + #"矢量橡皮\s*"# + name + #"\s+宽\s*"# + n + #"\s+"# + path,t) {
            a.preset = "vector_brush"; a.hint = "append"; a.shape = "eraser"; a.start = Double(m[1]) ?? 0
            a.target = m[2]; a.size = Double(m[3]) ?? .nan; a.text = m[4]; return a
        }
        if let m = match(time + #"曲线原轴\s*"# + layer + #"\s+(线性|缓入|缓出|缓入缓出|保持)\s+轴点\s*"# + path,t) {
            a.preset = "curver_axis"; a.shape = "set"; a.target = m[2]; a.from = Double(m[3]) ?? .nan
            a.start = Double(m[1]) ?? 0; a.ease = ["线性":"linear","缓入":"easeIn","缓出":"easeOut"][m[4]] ?? "easeInOut"
            a.hold = m[4] == "保持" ? 1 : 0; a.text = m[5]; return a
        }
        if let m = match(time + #"曲线原轴\s*"# + layer + #"\s+第([0-9]{1,2})点\s*切线倍率\s*"# + n,t) {
            a.preset = "curver_axis"; a.shape = "tangent"; a.target = m[2]
            a.start = Double(m[1]) ?? 0; a.from = Double(m[3]) ?? .nan
            a.to = Double(m[4]) ?? .nan; a.value = Double(m[5]) ?? .nan
            return a
        }
        if let m = match(time + #"删除曲线原轴帧\s*"# + layer,t) {
            guard !m[1].isEmpty else { return nil } // never infer the key to erase
            a.preset = "curver_axis"; a.shape = "remove"; a.target = m[2]; a.from = Double(m[3]) ?? .nan
            a.start = Double(m[1]) ?? 0; return a
        }
        if let m = match(#"共享曲线\s*"# + layer + #"\s+到\s*"# + name,t) {
            a.preset = "curver_link"; a.shape = "share"; a.target = m[1]; a.from = Double(m[2]) ?? .nan
            a.switchTo = m[3]; return a
        }
        if let m = match(#"(解除曲线共享|删除整组曲线)\s*"# + layer,t) {
            a.preset = "curver_link"; a.shape = m[1] == "解除曲线共享" ? "local" : "remove"
            a.target = m[2]; a.from = Double(m[3]) ?? .nan; return a
        }
        let dial = #"曲线拨杆\s*"# + layer + #"\s+骨骼\s*"# + name + #"\s+角度\s*"# + n + #"(?:度|°)?"#
        if let m = match(dial + #"(?:\s+(线性|缓入|缓出|缓入缓出))?\s+偏移\s*"# + path,t) {
            a.preset = "curver_dial"; a.shape = "set"; a.target = m[1]; a.from = Double(m[2]) ?? .nan
            a.switchTo = m[3]; a.rotate = Double(m[4]) ?? .nan
            a.ease = ["线性":"linear","缓入":"easeIn","缓出":"easeOut"][m[5]] ?? "easeInOut"
            a.text = m[6]; return a
        }
        if let m = match("删除" + dial,t) {
            a.preset = "curver_dial"; a.shape = "remove"; a.target = m[1]; a.from = Double(m[2]) ?? .nan
            a.switchTo = m[3]; a.rotate = Double(m[4]) ?? .nan; return a
        }
        let curver = time + #"曲线变形\s*"# + layer + #"\s+(普通|压缩|可压缩)\s+轴\s*"# + xy + #"\s*到\s*"# + xy
        let controls = #"(?:\s+半径\s*"# + n + #")?(?:\s+绑定\s*([\p{Han}A-Za-z0-9_.·#、,，-]{1,1024}))?(?:\s+(线性|缓入|缓出|缓入缓出|保持))?\s+控制点\s*"#
        let rest = #"(?:\s+静轴\s*"# + path + #")?"#
        if let m = match(curver + rest + controls + path,t) {
            a.preset = "curver_key"; a.start = Double(m[1]) ?? 0; a.target = m[2]; a.from = Double(m[3]) ?? .nan
            a.shape = m[4] == "普通" ? "bend" : "compress"
            a.x = Double(m[5]) ?? .nan; a.y = Double(m[6]) ?? .nan
            a.moveX = Double(m[7]) ?? .nan; a.moveY = Double(m[8]) ?? .nan
            a.hint = m[9].trimmingCharacters(in:.whitespaces)
            a.size = Double(m[10]) ?? 0; a.switchTo = m[11]
            a.ease = ["线性":"linear","缓入":"easeIn","缓出":"easeOut"][m[12]] ?? "easeInOut"
            a.hold = m[12] == "保持" ? 1 : 0; a.text = m[13]
            return a
        }
        if let m = match(time + #"删除曲线变形(键|器)\s*"# + layer,t) {
            guard m[1].isEmpty || m[2] == "键" else { return nil }
            a.preset = "curver_remove"; a.shape = m[2] == "键" ? "key" : "curve"; a.target = m[3]
            a.start = Double(m[1]) ?? 0; a.from = Double(m[4]) ?? .nan; return a
        }
        let cap = #"(?:关节补片|关节缝补)\s*"# + name
        let params = #"\s+偏移\s*"# + xy + #"\s+半径\s*"# + n + #"\s+(#[A-Fa-f0-9]{6}|实时取源填充|跟随源填充)"#
        func paint(_ value: String) {
            if value.hasPrefix("#") { a.color = value }
            else { a.hint = "source" }
        }
        let place = #"(?:\s+置于\s*"# + name + #"\s*上方)?"#
        if let m = match("新建" + cap + #"\s+源\s*"# + name + #"\s+骨骼\s*"# + name + params + place,t) {
            a.preset = "patch_create"; a.target = m[1]; a.switchTo = m[2]; a.text = m[3]
            a.x = Double(m[4]) ?? .nan; a.y = Double(m[5]) ?? .nan; a.size = Double(m[6]) ?? .nan; paint(m[7]); a.shape = m[8]; return a
        }
        let retarget = #"(?:\s+源\s*"# + name + #")?(?:\s+骨骼\s*"# + name + #")?"#
        if let m = match("调整" + cap + retarget + params + place,t) {
            a.preset = "patch_adjust"; a.target = m[1]; a.switchTo = m[2]; a.text = m[3]
            a.x = Double(m[4]) ?? .nan; a.y = Double(m[5]) ?? .nan
            a.size = Double(m[6]) ?? .nan; paint(m[7]); a.shape = m[8]; return a
        }
        if let m = match("删除" + cap,t) { a.preset = "patch_remove"; a.target = m[1]; return a }
        // Agent artwork includes spaces, e.g. "松林 · 山径" or "风中落叶 3".
        if let m = match(#"图层快门\s+([^/\\;；\r\n]{1,80}?)\s+(固定本帧|跟随采样|关闭|开启)"#, t) {
            a.preset = "shutter_set"; a.target = m[1]; a.shape = "layer"
            a.value = ["固定本帧", "关闭"].contains(m[2]) ? 0 : 1
            return a
        }
        let shutter = #"摄影快门\s*"# + n + #"(?:度|°)?\s+采样\s*"# + n + #"\s+颗粒\s*"# + n
        if let m = match(shutter + #"(?:\s+种子\s*([0-9]{1,10}))?(?:\s+相位\s*"# + n + #")?(?:\s+(三角|正弦))?(?:\s+(向上|向下)?扫描\s*"# + n + #"(?:帧)?)?"#,t) {
            a.preset = "shutter_set"; a.target = "camera"; a.rotate = Double(m[1]) ?? .nan; a.from = Double(m[2]) ?? .nan
            a.value = Double(m[3]) ?? .nan; a.to = Double(m[4]) ?? 23; a.x = Double(m[5]) ?? 0
            a.hint = ["三角":"triangle","正弦":"sine"][m[6]] ?? ""
            if !m[8].isEmpty {
                let amount = Double(m[8]) ?? .nan
                guard m[7].isEmpty || amount >= 0 else { return nil }
                a.y = m[7] == "向上" ? -amount : amount
            }
            return a
        }
        if t == "关闭摄影快门与颗粒" { a.preset = "shutter_set"; a.target = "camera"; a.from = 8; return a }
        let baseline = #"立体相机\s+(?:基线|眼距)\s*"# + n + #"(?:毫米|mm)?\s+(?:会聚|汇聚)\s*"# + n + #"(?:米|m)?\s+"#
        if let m = match(baseline + #"(独立|左右|并排|上下|红青|逐行|逐列|棋盘|rows|columns|checker|pair|sideBySide|topBottom|anaglyph)(?:\s+(交换|正常))?"#,t) {
            a.preset = "stereo_set"; a.target = "camera"; a.from = Double(m[1]) ?? .nan; a.to = Double(m[2]) ?? .nan
            a.shape = ["独立":"pair","左右":"sideBySide","并排":"sideBySide","上下":"topBottom","红青":"anaglyph","逐行":"rows","逐列":"columns","棋盘":"checker",
                       "sidebyside":"sideBySide","topbottom":"topBottom"][m[3].lowercased()] ?? m[3].lowercased()
            a.hint = m[4] == "交换" ? "swap" : "normal"; return a
        }
        if t == "关闭立体相机" { a.preset = "stereo_clear"; a.target = "camera"; return a }
        if let m = match(#"解除媒体关联\s*#?([0-9]{1,5})"#,t) {
            a.preset = "media_detach"; a.target = m[1]; return a
        }
        return nil
    }
}

extension StudioDirector {
    /// A renderer may choose a new brush shape or width, but it cannot decide
    /// what to erase. Require a complete local command for destructive calls,
    /// with the identical target, time, slot and (for an eraser) path.
    func requiresExactRequest(_ a: ActionSpec) -> Bool {
        switch self {
        case .detach, .remove, .unbend, .mono, .clearFK, .clearOffset, .laneText, .laneDetach, .deleteCut, .discard: return true
        case .resizePin: return a.hint == "remove"
        case .bindOffset: return a.shape == "smooth"
        case .perspective: return a.hint == "occlusion"
        case .shutter: return a.shape == "layer" || a.y != 0 || !a.hint.isEmpty || (a.rotate == 0 && a.value == 0)
        case .brush: return a.shape == "eraser"
        case .curverLink, .curverAxis: return true
        case .curverDial: return a.shape == "remove"
        default: return false
        }
    }

    static func refusal(_ plan: PlanSpec, prompt: String) -> String? {
        let actions = plan.actions.filter { StudioRegistry.byID[$0.preset] != nil }
        guard !actions.isEmpty else { return nil }
        if let edit = actions.first(where: { $0.preset == "media_detach" }),
           plan.actions.count != 1 || edit.target.isEmpty {
            return "请先检查媒体关联，另发「解除媒体关联 1」。不会删除已嵌入的素材。"
        }
        // Treat a named shape/stop as part of the user's intent. Even a
        // well-formed provider reply may omit it and repaint the whole layer.
        if prompt.contains("智能骨通道"), prompt.contains("形状"),
           let exact = StudioPhrases.plan(prompt),
           exact.actions.contains(where:{ ($0.preset == "smart_channel" || $0.preset == "smart_channel_remove") && !$0.text.isEmpty }),
           (plan.clearFirst || plan.actions != exact.actions) {
            return "请按指定的形状、色标和档位操作，不要扩大画稿拨杆的作用范围。"
        }
        if actions.contains(where:{ $0.preset == "fk_follow" }),
           let exact = StudioPhrases.plan(prompt),
           exact.actions.contains(where:{ $0.preset == "fk_follow" || $0.preset == "fk_clear" }),
           (plan.clearFirst || plan.actions != exact.actions) {
            return "实时跟随的目标、来源、通道、帧数和混合必须与指定命令一致。"
        }
        guard actions.contains(where: { StudioRegistry.byID[$0.preset]?.requiresExactRequest($0) == true }) else { return nil }
        // A model may not add a second erasure to an explicit first one, or
        // reorder conditions so that an ordinal refers to different artwork.
        guard let exact = StudioPhrases.plan(prompt), !plan.clearFirst,
              exact.actions == plan.actions else {
            return "删除、解散、改写注释、擦除或解除控制须按完整命令指定目标、编号和时间。请按「工具清单」中的例子指定目标和参数。"
        }
        return nil
    }
}
