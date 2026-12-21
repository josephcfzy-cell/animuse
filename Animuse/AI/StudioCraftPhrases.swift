import Foundation

extension StudioCraft {
    static func matchesVocabulary(_ normalized: String) -> Bool {
        ["跟拍","有限光圈景深","物理景深","传统景深","波纹","三维场景","三维对象","三维顶点","面片贴图","网格贴图",
         "共享样式","样式库","智能骨形变","智能骨通道","智能骨转盘","录制智能拨杆","渐变样式","渐变键","渐变覆盖","渐变硬边"].contains(where:normalized.contains)
            || allCases.contains { normalized.contains($0.rawValue) }
    }

    static let examples = """
    检查跟拍时段、检查波纹编辑、检查智能骨、检查渐变样式、检查三维场景。
    主体跟拍 主角,星星 0到2秒 构图 留边0.15 预判0.1 平滑0.12 过渡0.2
    主体跟拍 前景,远帆 0.5到2.5秒 构图 留边0.15 预判0.25 平滑0.125 过渡0 机感 手持
    删除跟拍 0到2秒
    物理景深 焦距50 光圈2.8 感光面36；恢复传统景深
    有限光圈景深 焦距85mm 光圈2 感光面36mm 叶片5 角度20 宽高比1.3
    波纹插入 第12帧起 6帧
    波纹删除 第12帧起 6帧
    添加三维对象 舞台 源 盒；三维场景 舞台 1 x 0.8；三维场景 舞台 -1 focal 1.4
    三维对象着色 舞台 1 #E75946；移除三维对象 舞台 1
    面片贴图 海报 0 源 画面；解除面片贴图 海报 0
    网格贴图 瓶 0 源 海报；三维场景 瓶 0 tile 1；三维场景 瓶 0 uscale 2；解除网格贴图 瓶 0
    三维顶点键 舞台 0 顶点2 帧3 偏移0.2,0,-0.1；删除三维顶点键 舞台 0 顶点2 帧3
    录制智能拨杆 微笑 新建 表情 角度60；智能骨转盘 表情 1秒 角度60 线性
    录制智能拨杆 皱眉 沿用 表情 角度-45
    智能骨形变 嘴 驱动 表情 角度30 强度1 线性 节点0,0,-5 2,8,0
    采样智能骨形变 嘴 驱动 表情 角度-30 强度1 源 抿嘴 0秒
    智能骨转盘 表情 1秒 角度30 线性；智能骨通道 嘴 驱动 表情 角度30 layerX 增量8
    智能骨通道 嘴 驱动 表情 角度30 线宽 增量4；智能骨通道 脸 驱动 表情 角度30 填色红 增量40
    智能骨通道 光 驱动 日照 角度60 渐变旋转 增量90 线性
    智能骨通道 光 驱动 日照 角度60 形状1 色标0 填色红 增量80 线性；智能骨通道 光 驱动 日照 角度-60 形状0 线宽 增量4
    删除智能骨通道 光 驱动 日照 角度60 形状1 色标0 填色红
    智能骨通道 云 驱动 风 角度-180 layerX 增量8 线性；智能骨通道 云 驱动 风 角度180 layerX 增量8 线性；智能骨通道 云 驱动 风 layerX 开启整圈；智能骨转盘 风 2秒 整圈角度720 线性
    智能骨通道 云 驱动 风 layerX 关闭整圈
    智能骨通道 光 驱动 日照 角度30 图层显隐 隐藏；智能骨通道 光 驱动 日照 角度60 图层显隐 跟随原显隐
    删除智能骨通道 光 驱动 日照 角度30 图层显隐
    智能骨通道 相机 驱动 运镜 角度60 水平环绕 增量15 线性；智能骨通道 相机 驱动 运镜 角度60 对焦距离 增量4 线性
    删除智能骨形变 嘴 驱动 表情 角度30；删除智能骨通道 嘴 驱动 表情 角度30 layerX
    检查共享样式；打开共享样式库（手动导入或导出）
    新建共享样式 墨 线色:#223456 线宽:4 笔刷:1,0.1,0.2,7,12
    提取共享样式 云 0 暖光 填色 全部匹配；关联共享样式 云 0 墨 线色,线宽,笔刷
    更新共享样式 暖光 填色:#AA4466；解除共享样式 云 0 线宽
    共享样式改名 墨 夜墨；删除共享样式 夜墨
    渐变样式 云 0 朝霞 线性 0,0到1,1 色标0:#253C79 0.4:#F78464 1:#FFFFAD
    渐变键 云 0 朝霞 1秒 线性 0,0到1,1 色标0:#536499 0.7:#FA7681 1:#FFECA8
    渐变样式 太阳 0 日光 径向 0.5,0.5到0.4,0.5 半径0.6 色标0:#FFFAC2 1:#FF903100
    关联渐变样式 云二 0 朝霞；解除渐变样式 云二 0
    插入渐变硬边 云 0 朝霞 色标0 到0.2；移动渐变硬边 云 0 朝霞 色标1 到0.25；渐变硬边键 云 0 朝霞 色标1 到0.3 1秒
    删除渐变键 云 0 1秒；清除渐变覆盖 云二 0
    """
}

extension StudioPhrases {
    /// Bounded document-only optical transaction. Legacy free-form
    /// shutter and all other editing requests keep their previous scope.
    static func exactPupilCapture(_ text:String) -> PlanSpec? {
        guard text.hasPrefix("有限光圈景深"), let plan = plan(text), !plan.clearFirst,
              let first = plan.actions.first, first.preset == "depth_lens", first.shape == "pupil",
              StudioCraft.lens.valid(first), (1...3).contains(plan.actions.count) else { return nil }
        if plan.actions.count > 1 {
            let shutter = plan.actions[1]
            guard shutter.preset == "shutter_set", shutter.shape.isEmpty, shutter.target == "camera",
                  StudioDirector.shutter.valid(shutter) else { return nil }
        }
        if plan.actions.count > 2 {
            let held = plan.actions[2]
            guard held.preset == "shutter_set", held.shape == "layer",
                  StudioDirector.shutter.valid(held) else { return nil }
        }
        return plan
    }

    static func claimsFullTurn(_ text: String) -> Bool {
        (text.contains("智能骨通道") && (text.contains("开启整圈") || text.contains("关闭整圈"))) ||
            (text.contains("智能骨转盘") && text.contains("整圈角度"))
    }

    /// The existing +180° stop is NOT permission to overwrite it. For a
    /// multi-step request require the literal list, including any setup keys.
    static func exactFullTurn(_ text: String) -> PlanSpec? {
        guard claimsFullTurn(text), let exact = plan(text), !exact.clearFirst,
              exact.actions.contains(where:StudioCraft.isTurnCommand),
              exact.actions.allSatisfy({ a in
                  if a.preset == "smart_driver" { return StudioCraft.driver.valid(a) }
                  return a.preset == "smart_channel" && SmartProperty(rawValue:a.shape)?.supportsFullTurn == true &&
                      StudioCraft.channel.valid(a)
              }) else { return nil }
        return exact
    }

    /// Preserve the complete requested list when a provider proposes a
    /// sequence of held gates and the corresponding driver keys.
    static func exactDisplayGate(_ text:String) -> PlanSpec? {
        guard text.contains("智能骨通道"),
              text.contains("图层显隐") || text.lowercased().contains("layervisibility"),
              let exact = plan(text), !exact.clearFirst else { return nil }
        let gates = exact.actions.filter {
            ($0.preset == "smart_channel" || $0.preset == "smart_channel_remove") &&
                $0.shape == SmartProperty.layerVisibility.rawValue
        }
        let drivers = Set(gates.map { $0.switchTo })
        guard !gates.isEmpty, exact.actions.allSatisfy({ a in
            gates.contains(a) || (a.preset == "smart_driver" && drivers.contains(a.target))
        }) else { return nil }
        return exact
    }

    /// Keep literals case-sensitive for document names. Property/channel names
    /// are canonicalized to a closed list, never mapped from arbitrary paths.
    static func craftCommand(_ t: String, name: String) -> ActionSpec? {
        guard StudioCraft.matchesVocabulary(t.lowercased().filter { !$0.isWhitespace }) else { return nil }
        let n = #"([+-]?[0-9]{1,9}(?:\.[0-9]{1,9})?)"#
        let num = #"([0-9]{1,8})"#
        let span = #"\s+"# + n + #"秒?\s*(?:到|至)\s*"# + n + #"秒?"#
        let xy = n + #"\s*[,，]\s*"# + n
        let shape = #"\s+"# + name + #"\s+"# + num
        let angle = #"\s+角度\s*"# + n + #"(?:度|°)?"#
        let ease = #"(?:\s+(线性|缓入缓出|缓入|缓出))?"#
        let dial = #"\s+"# + name + #"\s+驱动\s*"# + name + angle
        func easing(_ s: String) -> String { ["线性":"linear","缓入":"easeIn","缓出":"easeOut"][s] ?? "easeInOut" }
        func number(_ s: String) -> Double { Double(s) ?? .nan }
        var a = ActionSpec()
        if let m = match(#"波纹(插入|删除)\s+第?"# + num + #"帧起\s+"# + num + "帧",t) {
            a.preset = "timeline_ripple"; a.target = "timeline"; a.from = number(m[2]); a.value = number(m[3]) * (m[1] == "删除" ? -1 : 1)
            return a
        }
        if let m = match(#"有限光圈景深\s+焦距\s*"# + n + #"(?:mm)?\s+光圈\s*"# + n + #"\s+感光面\s*"# + n +
                         #"(?:mm)?\s+叶片\s*"# + n + #"\s+角度\s*"# + n + #"\s+宽高比\s*"# + n,t) {
            a.preset = "depth_lens"; a.target = "camera"; a.shape = "pupil"
            a.from = number(m[1]); a.to = number(m[2]); a.value = number(m[3])
            a.x = number(m[4]); a.rotate = number(m[5]); a.y = number(m[6]); return a
        }
        if let m = match(#"物理景深\s+焦距\s*"# + n + #"(?:mm)?\s+光圈\s*"# + n + #"\s+感光面\s*"# + n + #"(?:mm)?"#,t) {
            a.preset = "depth_lens"; a.target = "camera"; a.from = number(m[1]); a.to = number(m[2]); a.value = number(m[3]); return a
        }
        if t == "恢复传统景深" { a.preset = "depth_legacy"; a.target = "camera"; return a }
        if let m = match("删除跟拍" + span,t) {
            a.preset = "subject_remove"; a.target = "camera"; a.from = number(m[1]); a.to = number(m[2]); return a
        }
        let follow = #"主体跟拍\s+([\p{Han}A-Za-z0-9_.·#、,，-]{1,680})"# + span
        let settings = #"\s+(平移|构图)\s+留边\s*"# + n + #"\s+预判\s*"# + n + #"\s+平滑\s*"# + n + #"\s+过渡\s*"# + n
        if let m = match(follow + settings + #"(?:\s+机感\s*(平稳|手持|冲击))?"#,t) {
            a.hint = ["平稳":"steady","手持":"handheld","冲击":"impact"][m[9]] ?? ""
            a.preset = "subject_camera"; a.target = "camera"; a.switchTo = m[1]; a.from = number(m[2]); a.to = number(m[3])
            a.shape = m[4] == "平移" ? "pan" : "frame"; a.size = number(m[5]); a.x = number(m[6]); a.y = number(m[7]); a.value = number(m[8]); return a
        }
        if let m = match(#"添加三维对象\s+"# + name + #"\s+源\s*"# + name,t) {
            a.preset = "mesh_add"; a.target = m[1]; a.switchTo = m[2]; return a
        }
        if let m = match(#"三维场景\s+"# + name + #"\s+(-?[0-9]{1,2})\s+([a-z]{1,8})\s+"# + n,t) {
            a.preset = "mesh_scene"; a.target = m[1]; a.from = number(m[2]); a.shape = m[3].lowercased(); a.value = number(m[4]); return a
        }
        if let m = match("三维对象着色" + shape + #"\s+(#[A-Fa-f0-9]{6})"#,t) {
            a.preset = "mesh_tint"; a.target = m[1]; a.from = number(m[2]); a.color = m[3]; return a
        }
        if let m = match("(?:面片|网格)贴图" + shape + #"\s+源\s*"# + name,t) {
            a.preset = "mesh_map"; a.target = m[1]; a.from = number(m[2]); a.switchTo = m[3]; return a
        }
        let simple = ["移除三维对象":"mesh_remove","解除面片贴图":"mesh_unmap","解除网格贴图":"mesh_unmap","解除渐变样式":"paint_detach","清除渐变覆盖":"paint_clear"]
        for (prefix,op) in simple where t.hasPrefix(prefix) {
            if let m = match(prefix + shape,t) { a.preset = op; a.target = m[1]; a.from = number(m[2]); return a }
        }
        let vertex = "三维顶点键" + shape + #"\s+顶点\s*"# + num + #"\s+帧\s*"# + num
        if let m = match(vertex + #"\s+偏移\s*"# + xy + #"\s*[,，]\s*"# + n,t) {
            a.preset = "mesh_vertex"; a.target = m[1]; a.from = number(m[2]); a.to = number(m[3]); a.value = number(m[4])
            a.x = number(m[5]); a.y = number(m[6]); a.moveX = number(m[7]); return a
        }
        if let m = match("删除" + vertex,t) {
            a.preset = "mesh_vertex_remove"; a.target = m[1]; a.from = number(m[2]); a.to = number(m[3]); a.value = number(m[4]); return a
        }
        if let m = match(#"录制智能拨杆\s+"# + name + #"\s+(新建|沿用)\s+"# + name + angle, t) {
            a.preset = "smart_record"; a.target = m[1]; a.shape = m[2] == "新建" ? "new" : "existing"
            a.switchTo = m[3]; a.rotate = number(m[4]); return a
        }
        if let m = match(#"智能骨转盘\s+"# + name + #"\s+"# + n + "秒" + angle + ease,t) {
            a.preset = "smart_driver"; a.target = m[1]; a.from = number(m[2]); a.rotate = number(m[3]); a.ease = easing(m[4]); return a
        }
        if let m = match(#"智能骨转盘\s+"# + name + #"\s+"# + n + #"秒\s+整圈角度\s*"# + n + #"(?:度|°)?"# + ease,t) {
            a.preset = "smart_driver"; a.target = m[1]; a.from = number(m[2]); a.rotate = number(m[3])
            a.ease = easing(m[4]); a.text = "turn:key"
            return StudioCraft.driver.valid(a) ? a : nil
        }
        let turn = #"智能骨通道\s+"# + name + #"\s+驱动\s*"# + name + #"\s+(layerX|layerY|layerRotation)\s+(开启整圈|关闭整圈)"#
        if let m = match(turn,t),
           let property = SmartProperty.allCases.first(where:{ $0.rawValue.caseInsensitiveCompare(m[3]) == .orderedSame }) {
            a.preset = "smart_channel"; a.target = m[1]; a.switchTo = m[2]; a.shape = property.rawValue
            a.rotate = 180; a.value = 0; a.ease = "linear"; a.text = m[4] == "开启整圈" ? "turn:on" : "turn:off"
            return a
        }
        let corrective = "智能骨形变" + dial + #"\s+强度\s*"# + n + ease
        if let m = match(corrective + #"\s+节点\s*([0-9.+,， \-]{5,1800})"#,t) {
            a.preset = "smart_shape"; a.target = m[1]; a.switchTo = m[2]; a.rotate = number(m[3]); a.value = number(m[4])
            a.ease = easing(m[5]); a.text = m[6]; return a
        }
        if let m = match("采样" + corrective + #"\s+源\s*"# + name + #"\s+"# + n + "秒",t) {
            a.preset = "smart_capture"; a.target = m[1]; a.switchTo = m[2]; a.rotate = number(m[3]); a.value = number(m[4])
            a.ease = easing(m[5]); a.text = m[6]; a.from = number(m[7]); return a
        }
        if let m = match("删除智能骨形变" + dial,t) {
            a.preset = "smart_shape_remove"; a.target = m[1]; a.switchTo = m[2]; a.rotate = number(m[3]); return a
        }
        let gate = "智能骨通道" + dial + #"\s+(?:图层显隐|layerVisibility)"#
        if let m = match(gate + #"\s+(隐藏|跟随原显隐)"#,t) {
            a.preset = "smart_channel"; a.target = m[1]; a.switchTo = m[2]; a.rotate = number(m[3])
            a.shape = SmartProperty.layerVisibility.rawValue; a.ease = "linear"
            a.value = m[4] == "隐藏" ? 0 : 1
            return a
        }
        if let m = match("删除" + gate,t) {
            a.preset = "smart_channel_remove"; a.target = m[1]; a.switchTo = m[2]; a.rotate = number(m[3])
            a.shape = SmartProperty.layerVisibility.rawValue
            return a
        }
        let scope = #"(?:\s+形状\s*"# + num + #"(?:\s+色标\s*"# + num + #")?)?"#
        let channel = "智能骨通道" + dial + scope + #"\s+([a-z\p{Han}]{1,20})"#
        let remove = t.hasPrefix("删除")
        if let m = match(remove ? "删除" + channel : channel + #"\s+增量\s*"# + n + ease,t),
           let prop = SmartProperty.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(m[6]) == .orderedSame || $0.paintTitle == m[6] || $0.effectTitle == m[6] || $0.optic?.title == m[6] }) {
            guard prop != .layerVisibility else { return nil } // Never parse a gate as an additive delta.
            a.preset = remove ? "smart_channel_remove" : "smart_channel"; a.target = m[1]; a.switchTo = m[2]; a.rotate = number(m[3])
            if prop.isCamera && ["相机","镜头"].contains(m[1]) { a.target = "camera" }
            a.shape = prop.rawValue
            if !m[4].isEmpty { a.text = "shape:" + m[4] + (m[5].isEmpty ? "" : "/stop:" + m[5]) }
            if !remove { a.value = number(m[7]); a.ease = easing(m[8]) }
            return a
        }
        if t.contains("共享样式") {
            func keys(_ s: String) -> String {
                var result = s.replacingOccurrences(of:"，",with:",").replacingOccurrences(of:"、",with:",")
                    .replacingOccurrences(of:"：",with:":")
                for key in StyleChannel.allCases { result = result.replacingOccurrences(of:key.title,with:key.rawValue) }
                return result
            }
            let fields = #"\s+([填色线宽笔刷A-Za-z0-9.,，、:#： ]{1,256})"#
            let list = #"\s+([填色线宽笔刷A-Za-z,，、]{1,30})"#
            if let m = match(#"(新建|更新)共享样式\s+"# + name + fields,t) {
                a.preset = m[1] == "新建" ? "style_new" : "style_update"
                a.target = m[2]; a.text = keys(m[3]); return a
            }
            if let m = match(#"共享样式改名\s+"# + name + #"\s+"# + name,t) {
                a.preset = "style_rename"; a.target = m[1]; a.switchTo = m[2]; return a
            }
            if let m = match(#"删除共享样式\s+"# + name,t) {
                a.preset = "style_delete"; a.target = m[1]; return a
            }
            if let m = match("提取共享样式" + shape + #"\s+"# + name + list + #"(?:\s+(全部匹配|仅此形状))?"#,t) {
                a.preset = "style_capture"; a.target = m[1]; a.from = number(m[2]); a.switchTo = m[3]
                a.text = keys(m[4]); a.shape = m[5] == "全部匹配" ? "matches" : "single"; return a
            }
            if let m = match("关联共享样式" + shape + #"\s+"# + name + list,t) {
                a.preset = "style_link"; a.target = m[1]; a.from = number(m[2]); a.switchTo = m[3]; a.text = keys(m[4]); return a
            }
            if let m = match("解除共享样式" + shape + list,t) {
                a.preset = "style_detach"; a.target = m[1]; a.from = number(m[2]); a.text = keys(m[3]); return a
            }
        }
        let kind = #"\s+(线性|径向)\s+"# + xy + #"\s*到\s*"# + xy + #"(?:\s+半径\s*"# + n + #")?"#
        let edge = #"(插入渐变硬边|移动渐变硬边|渐变硬边键)"# + shape + #"\s+"# + name
        let position = #"\s+色标\s*"# + num + #"\s+到\s*"# + n + #"(?:\s+"# + n + #"秒)?"#
        if let m = match(edge + position,t) {
            guard (m[1] == "渐变硬边键") == !m[7].isEmpty else { return nil }
            a.preset = "paint_edge"; a.target = m[2]; a.from = number(m[3]); a.switchTo = m[4]
            a.shape = m[1] == "渐变硬边键" ? "key" : (m[1] == "插入渐变硬边" ? "insert" : "move")
            a.to = number(m[5]); a.value = number(m[6]); a.x = Double(m[7]) ?? 0
            return a
        }
        let keyed = t.hasPrefix("渐变键")
        let style = (keyed ? "渐变键" : "渐变样式") + shape + #"\s+"# + name + (keyed ? #"\s+"# + n + "秒" : "")
        if let m = match(style + kind + #"\s+色标\s*([0-9A-Fa-f.：:# ]{13,1600})"#,t) {
            a.preset = keyed ? "paint_key" : "paint_style"; a.target = m[1]; a.from = number(m[2]); a.switchTo = m[3]
            if keyed { a.to = number(m[4]) }
            let i = keyed ? 5 : 4
            a.shape = m[i] == "线性" ? "linear" : "radial"; a.x = number(m[i+1]); a.y = number(m[i+2])
            a.moveX = number(m[i+3]); a.moveY = number(m[i+4]); a.size = Double(m[i+5]) ?? 0; a.text = m[i+6]; return a
        }
        if let m = match("关联渐变样式" + shape + #"\s+"# + name,t) {
            a.preset = "paint_link"; a.target = m[1]; a.from = number(m[2]); a.switchTo = m[3]; return a
        }
        if let m = match("删除渐变键" + shape + #"\s+"# + n + "秒",t) {
            a.preset = "paint_key_remove"; a.target = m[1]; a.from = number(m[2]); a.to = number(m[3]); return a
        }
        return nil
    }
}
