import Foundation

extension StudioEditorial {
    static func matchesVocabulary(_ text:String) -> Bool {
        allCases.contains { text.contains($0.title) || text.contains($0.rawValue) }
            || ["母时间轴","母片","骨架朝向","朝向跟随","检查画布","检查动画层","检查moho原件","复制分支","水平镜像分支"].contains(where:text.contains)
    }
    static let examples = """
    检查单镜构图 第2镜、把第2镜改成缓慢推近12%、把第2镜改成定镜、单镜构图 第2镜 移到中心1080,510 倍率1.4
    检查母时间轴、检查母时间轴 镜25、检查母片帧 36、打开母时间轴
    母片插镜 镜1 源0 入12 长48 场次 灯亮；母片插镜 镜2 源0 入0 长12 场次 回望
    母片裁镜 镜1 入10 长40；母片混音 镜1 增益0.7 先入3 延出5 淡入2 淡出4
    母片移镜 镜2 到镜1；母片复制 镜1 到镜3；母片拆镜 镜2 偏移8
    母片场次 镜1 改为 风起；母片移场 镜1 后移；母片删镜 镜2
    检查骨架朝向；指定朝向 行走 成员 左视 左侧；指定朝向 行走 成员 右视 右侧
    按位移转向 行走 驱动 躯干 0到1秒 阈值0.1；切换嵌套骨架 表情 成员 微笑 1.5秒
    清除朝向 行走 成员 右视
    透视转身 正面 到 侧面 0到1秒 转角90 交接0.5 允许遮挡
    透视转身 右视 到 回望 0.5到1秒 转角-60 交接0.5 保留动作 允许遮挡
    检查Moho原件、检查Moho原件 图层 衣角、打开Moho原件回写
    检查画布、检查动画层、检查层序
    分发组蒙版 天光 豁免 云
    联动组蒙版 天光 隐藏全部 月:隐加,云:豁免；联动组蒙版 天光 显示全部 月:隐减
    联动组蒙版 天光 沿用组栈 云:豁免；联动组蒙版 天光 加入 新芽；联动组蒙版 天光 关闭
    联动组蒙版 天光 隐藏全部 月:隐加:排除描边,云:豁免
    联动组蒙版 天光 排除描边 月；联动组蒙版 天光 计入描边 月
    联动组蒙版 天光 隐藏全部 月:隐加:排除描边:外扩一像素；联动组蒙版 天光 取消外扩 月；联动组蒙版 天光 外扩一像素 月
    联动组蒙版 双窗 隐藏全部 叶丛:组轮廓隐加。组轮廓可添加、隐加、隐减、重置添加或重置隐加。
    联动组蒙版 双窗 隐藏全部 叶丛:组合成隐加
    逐层角色可选：豁免、添加、隐加、隐减、重置添加、重置隐加；未列出的层自动接收。
    画布尺寸 1920×1080；画布渐变 #101B32 到 #2F7EA1 角度60；画布底色 透明
    绘制几何 灯 星形 中心160,90 尺寸60,60 填色#FFAC29 描边#FFFFFF 宽2 数量6 比例0.5
    绘制几何 月 椭圆 中心100,40 尺寸50,50 填色#FFDCA8 描边- 宽0
    添加骨骼 主控 根 位置100,50 长60 角度0；添加骨骼 指节 父 主控 位置60,0 长12 角度20
    骨骼改名 指节 改为 末梢；删除末骨 末梢
    图层改名 灯 改为 晨星；图层眼睛 晨星 隐藏；调整层序 晨星 置顶
    复制画稿 月 改为 月影；水平翻稿 月影
    复制分支 船 改为 小舟 偏移20,10；镜像复制分支 船 改为 对岸；水平镜像分支 小舟
    本窗口跨工程请分开发送：暂存分支 船、粘贴分支 改为 同伴 偏移10,0、镜像粘贴分支 改为 对岸、清空分支剪贴板
    """
}

extension StudioPhrases {
    /// Exact grammar, including shot index convention: display numbers start
    /// at one, source numbers and frame addresses are zero-based. No media URI.
    static func editorialCommand(_ s:String) -> ActionSpec? {
        guard StudioEditorial.matchesVocabulary(s) else { return nil }
        let name = #"([^/\\;；]{1,160}?)"#
        let f = #"([0-9]{1,6})"#
        let d = #"([+-]?[0-9]{1,7}(?:\.[0-9]{1,9})?)"#
        let pair = d + #"\s*[,，]\s*"# + d
        let shot = #"\s+镜\s*([1-9][0-9]{0,3})"#
        let rgb = #"(#[a-fA-F0-9]{6})"#
        func num(_ text:String) -> Double { Double(text) ?? .nan }
        var a = ActionSpec()
        if let m = match(#"联动组蒙版\s+"# + name + #"\s+(排除描边|计入描边|外扩一像素|取消外扩)\s+"# + name,s) {
            a.preset = StudioEditorial.maskMembers.rawValue; a.target = m[1]
            switch m[2] {
            case "排除描边": a.shape = "fill"
            case "计入描边": a.shape = "full"
            case "外扩一像素": a.shape = "expand"
            default: a.shape = "unexpand"
            }
            a.switchTo = m[3]
            return a
        }
        if let m = match(#"联动组蒙版\s+"# + name + #"\s+加入\s+"# + name,s) {
            a.preset = StudioEditorial.maskMembers.rawValue; a.target = m[1]
            a.shape = "join"; a.switchTo = m[2]; return a
        }
        if let m = match(#"联动组蒙版\s+"# + name + #"\s+(隐藏全部|显示全部|沿用组栈|关闭)(?:\s+([^/\\;；]{1,1800}))?"#,s) {
            guard let rules = StudioEditorial.memberRules(m[3],localized:true) else { return nil }
            a.preset = StudioEditorial.maskMembers.rawValue; a.target = m[1]
            if m[2] == "关闭" {
                guard rules.isEmpty else { return nil }
                a.shape = "off"
            } else {
                guard let seed = MemberMask.Seed.allCases.first(where:{ $0.title == m[2] }) else { return nil }
                a.shape = seed.rawValue
                a.switchTo = rules.map {
                    $0.name + ":" + $0.role.rawValue + ($0.fill ? ":fill" : "") + ($0.expand ? ":expand" : "")
                }.joined(separator:",")
            }
            return a
        }
        if let m = match(#"分发组蒙版\s+"# + name + #"\s+豁免\s+"# + name,s) {
            a.preset = "group_mask_split"; a.target = m[1]; a.switchTo = m[2]; return a
        }
        if s.hasPrefix("母片") {
            a.target = "master"
            if let m = match("母片插镜" + shot + #"\s+源\s*"# + f + #"\s+入\s*"# + f + #"帧?\s+长\s*"# + f + #"帧?\s+场次\s+"# + name,s) {
                a.preset = "master_insert"; a.from = num(m[1])-1; a.to = num(m[2]); a.x = num(m[3]); a.value = num(m[4]); a.text = m[5]; return a
            }
            if let m = match(#"母片(移镜|复制)"# + shot + #"\s+到\s*镜([1-9][0-9]{0,3})"#,s) {
                a.preset = m[1] == "移镜" ? "master_move" : "master_duplicate"
                a.from = num(m[2])-1; a.to = num(m[3])-1; return a
            }
            if let m = match("母片裁镜" + shot + #"\s+入\s*"# + f + #"帧?\s+长\s*"# + f + "帧?",s) {
                a.preset = "master_trim"; a.from = num(m[1])-1; a.x = num(m[2]); a.value = num(m[3]); return a
            }
            if let m = match("母片拆镜" + shot + #"\s+偏移\s*"# + f + "帧?",s) {
                a.preset = "master_split"; a.from = num(m[1])-1; a.value = num(m[2]); return a
            }
            if let m = match("母片场次" + shot + #"\s+改为\s+"# + name,s) {
                a.preset = "master_scene"; a.from = num(m[1])-1; a.text = m[2]; return a
            }
            if let m = match("母片移场" + shot + #"\s+(前移|后移)"#,s) {
                a.preset = "master_move_scene"; a.from = num(m[1])-1; a.shape = m[2] == "前移" ? "previous" : "next"; return a
            }
            if let m = match("母片删镜" + shot,s) {
                a.preset = "master_remove"; a.from = num(m[1])-1; return a
            }
            let sound = "母片混音" + shot + #"\s+增益\s*"# + d + #"\s+先入\s*"# + f + #"帧?\s+延出\s*"# + f
            if let m = match(sound + #"帧?\s+淡入\s*"# + f + #"帧?\s+淡出\s*"# + f + "帧?",s) {
                a.preset = "master_audio"; a.from = num(m[1])-1; a.value = num(m[2])
                a.x = num(m[3]); a.y = num(m[4]); a.moveX = num(m[5]); a.moveY = num(m[6]); return a
            }
            return nil
        }
        let member = #"\s+"# + name + #"\s+成员\s+"# + name
        if let m = match("指定朝向" + member + #"\s+(\S{1,16})"#,s),
           let facing = RigFacing.allCases.first(where: { $0.title == m[3] || $0.rawValue.lowercased() == m[3].lowercased() }) {
            a.preset = "rig_facing"; a.target = m[1]; a.switchTo = m[2]; a.shape = facing.rawValue; return a
        }
        if let m = match("清除朝向" + member,s) {
            a.preset = "rig_facing_clear"; a.target = m[1]; a.switchTo = m[2]; return a
        }
        if let m = match("切换嵌套骨架" + member + #"\s+"# + d + "秒",s) {
            a.preset = "rig_path"; a.target = m[1]; a.switchTo = m[2]; a.from = num(m[3]); return a
        }
        let driver = #"按位移转向\s+"# + name + #"\s+驱动\s+"# + name
        if let m = match(driver + #"\s+"# + d + #"秒?\s*到\s*"# + d + #"秒\s+阈值\s*"# + d,s) {
            a.preset = "rig_motion"; a.target = m[1]; a.switchTo = m[2]
            a.from = num(m[3]); a.to = num(m[4]); a.value = num(m[5]); return a
        }
        if let m = match(#"画布尺寸\s+"# + f + #"\s*[xX×,*，]\s*"# + f,s) {
            a.preset = "canvas_size"; a.target = "canvas"; a.x = num(m[1]); a.y = num(m[2]); return a
        }
        if let m = match(#"画布底色\s+(透明|#[a-fA-F0-9]{6})"#,s) {
            a.preset = "canvas_fill"; a.target = "canvas"
            if m[1] == "透明" { a.shape = "transparent" } else { a.shape = "solid"; a.color = m[1] }
            return a
        }
        if let m = match(#"画布渐变\s+"# + rgb + #"\s+到\s+"# + rgb + #"\s+角度\s*"# + d + "°?",s) {
            a.preset = "canvas_gradient"; a.target = "canvas"; a.color = m[1]; a.color2 = m[2]; a.rotate = num(m[3]); return a
        }
        if s.hasPrefix("绘制几何") {
            let base = #"绘制几何\s+"# + name + #"\s+(\S{1,20})\s+中心\s*"# + pair + #"\s+尺寸\s*"# + pair
            let colors = #"\s+填色\s*(#[a-fA-F0-9]{6}(?:[a-fA-F0-9]{2})?)\s+描边\s*(-|#[a-fA-F0-9]{6}(?:[a-fA-F0-9]{2})?)\s+宽\s*"#
            if let m = match(base + colors + d + #"(?:\s+数量\s*"# + f + #")?(?:\s+比例\s*"# + d + ")?",s),
               let kind = GeometryPreset.Kind.allCases.first(where: { $0.title == m[2] || $0.rawValue == m[2].lowercased() }) {
                a.preset = "draw_geometry"; a.target = m[1]; a.shape = kind.rawValue
                a.x = num(m[3]); a.y = num(m[4]); a.moveX = num(m[5]); a.moveY = num(m[6])
                a.color = m[7]; a.color2 = m[8] == "-" ? "" : m[8]; a.size = num(m[9])
                a.from = m[10].isEmpty ? 5 : num(m[10]); a.value = m[11].isEmpty ? 0.45 : num(m[11]); return a
            }
        }
        let add = #"添加骨骼\s+"# + name + #"\s+(?:根|父\s+"# + name + #")\s+位置\s*"# + pair
        if let m = match(add + #"\s+长\s*"# + d + #"\s+角度\s*"# + d + "°?",s) {
            a.preset = "bone_add"; a.target = m[1]; a.switchTo = m[2]; a.shape = m[2].isEmpty ? "root" : "child"
            a.x = num(m[3]); a.y = num(m[4]); a.size = num(m[5]); a.rotate = num(m[6]); return a
        }
        let branch = #"(复制分支|镜像复制分支)\s+"# + name + #"\s+改为\s+"# + name
        if let m = match(branch + #"(?:\s+偏移\s*"# + pair + ")?",s), !m[3].contains(" 偏移") {
            a.preset = "layer_copy"; a.target = m[2]; a.switchTo = m[3]
            a.shape = m[1] == "复制分支" ? "branch" : "mirrorBranch"
            if !m[4].isEmpty { a.x = num(m[4]); a.y = num(m[5]) }
            return a
        }
        if let m = match(#"水平镜像分支\s+"# + name,s) {
            a.preset = "layer_flip"; a.target = m[1]; a.shape = "branch"; return a
        }
        if let m = match(#"(图层改名|骨骼改名|复制画稿)\s+"# + name + #"\s+改为\s+"# + name,s) {
            a.preset = m[1] == "图层改名" ? "layer_rename" : m[1] == "骨骼改名" ? "bone_rename" : "layer_copy"
            a.target = m[2]; a.switchTo = m[3]; return a
        }
        if let m = match(#"(删除末骨|水平翻稿)\s+"# + name,s) {
            a.preset = m[1] == "删除末骨" ? "bone_delete" : "layer_flip"; a.target = m[2]; return a
        }
        if let m = match(#"图层眼睛\s+"# + name + #"\s+(显示|隐藏)"#,s) {
            a.preset = "layer_eye"; a.target = m[1]; a.shape = m[2] == "显示" ? "show" : "hide"; return a
        }
        if let m = match(#"调整层序\s+"# + name + #"\s+(上移|下移|置顶|置底)"#,s) {
            a.preset = "layer_order"; a.target = m[1]; a.shape = ["上移":"up","下移":"down","置顶":"front","置底":"back"][m[2]] ?? ""; return a
        }
        return nil
    }
}
