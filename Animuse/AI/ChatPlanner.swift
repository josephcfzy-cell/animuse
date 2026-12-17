import Foundation

/// Offline understanding of chat-level requests – everything the user used to do by hand:
/// export, projects, imports, undo / redo, clip settings, moving / resizing / recolouring, timed poses,
/// "again" and "slower / faster". Motion and scene phrases are handled by BuiltInPlanner + ScenePlanner.
public enum ChatPlanner {
    public static let initialSuggestions = ["做一段 6 秒的武松打虎动画短片", "让角色挥挥手，然后跳两下", "换成夜空背景", "工具清单"]

    /// Short Chinese labels used to describe a finished plan ("好了：挥手 ×3、跳跃 ×2").
    public static let labels: [String: String] = [
        "brush_stroke": "矢量压感笔刷", "guide_line": "吸附绘线", "camera3d": "三维镜头", "ik_chain": "多节 IK 链", "ik_key": "IK 目标与权重",
        "ik_retarget": "IK 切换手柄", "ik_remove": "删除 IK 关键帧", "point_group": "点群变换", "point_perspective": "点群透视", "point_restore": "点群还原",
        "ink_stop": "锚点笔触", "ink_key": "动态描边", "ink_brush": "笔刷噪声", "ink_edge": "线段显示",
        "ink_delete": "删除笔触键", "ink_clear": "清除笔触", "vector_bucket": "矢量填色", "vector_trim": "裁尾与焊接", "shape_stack": "形状排序",
        "cage_topology": "自定义三角网格", "local_pin": "局部针骨", "bone_parent": "动态父骨", "ik_lock": "IK 关节锁", "layer_transform_group": "多层变换", "layer_visible_group": "多层显隐",
        "mesh_create": "三维投影", "mesh_adjust": "调整三维投影", "cast_demo": "合成多人排练",
        "render_plan": "本机渲染预检", "file_desk": "工程与交付", "media_pick": "本机素材预演",
        "video_face": "视频面捕", "face_key": "表情关键帧", "face_demo": "合成面捕校准", "editor_desk": "工作区与快捷键", "studio_tool": "打开本机工具",
        "x_sheet": "编辑曝光表", "expose_drawing": "复用画稿", "copy_sheet": "复制曝光区间",
        "liquid_shape": "液态形状", "liquid_polygon": "添加液态形状", "liquid_path": "添加复合液态路径", "track_motion": "运动跟踪",
        "inspect_stage": "检查工程", "liquid_move": "移动液态形状", "channel_mute": "调整通道静音", "key_label": "标记关键帧",
        "point_key": "矢量点关键帧", "comp_save": "保存图层组合", "comp_apply": "应用图层组合",
        "comp_restore": "还原图层组合", "link_action": "引用动作", "refresh_action": "更新动作源",
        "cel_layer": "新建画格轨", "cel_stamp": "设置画格", "cel_move": "移动画格", "audio_clip": "调整混音片段",
        "rig_duplicate": "复制骨架和画稿", "rig_set": "建立骨架组", "rig_cut": "切换骨架", "follow_path": "沿路径运动",
        "multiplane": "多平面镜头", "plane_depth": "图层景深距离", "rack_focus": "移焦",
        "freeze_keys": "冻结关键帧", "camera_move": "精确运镜", "follow_through": "延迟跟随",
        "wave": "挥手", "nod": "点头", "shake": "摇头", "tilt": "歪头", "jump": "跳跃", "walk": "走路", "run": "跑步", "dance": "跳舞",
        "bounce": "弹跳", "spin": "转圈", "point": "指向前方", "clap": "拍手", "breathe": "呼吸", "squash": "挤压回弹", "surprise": "惊讶",
        "think": "思考", "tailwag": "摇尾巴", "enter": "走进来", "talk": "说话", "blink": "眨眼", "look": "看向一边", "float": "漂浮",
        "pop": "弹出", "noise": "随机抖动", "expression": "表情", "shrug": "耸肩", "kick": "踢腿", "punch": "出拳", "sit": "蹲下", "stand": "站起",
        "look_around": "张望", "sneeze": "打喷嚏", "bow": "鞠躬", "camera_push": "推近镜头", "camera_pull": "拉远镜头",
        "camera_shake": "镜头晃动", "camera_follow": "镜头跟随", "character": "新角色", "text": "文字", "prop": "道具", "particles": "粒子",
        "effect": "效果", "gradient": "渐变背景", "background": "背景色", "dynamics": "弹簧物理", "smartbone": "智能骨骼",
        "save_action": "保存动作", "apply_action": "复用动作", "cycle": "循环", "svg": "矢量图形", "bind": "自动绑骨", "autorig": "单图绑骨",
        "remove": "删除", "weights": "刷权重", "autoweights": "修权重", "constraint": "角度限制", "marker": "标记", "scatter": "散布",
        "cloth": "布料", "template": "场景模板", "modifier": "关键帧修饰", "retime": "变速", "speed": "变速", "iktarget": "IK 手柄",
        "blend": "混合模式", "mask": "图层蒙版", "speak": "说话", "gesture": "换个手型", "cutout": "去背景", "clip": "片段设置", "transform": "调整位置大小", "scene": "换了场景", "dressup": "换了造型", "recolor": "换颜色", "raw": "摆姿势",
    ].merging(Dictionary(uniqueKeysWithValues: StudioRegistry.operations.map { ($0.rawValue,$0.title) })) { _, title in title }

    // MARK: - Matching

    /// Returns chat-level actions found in the request (each preset at most once).
    /// - hasMotion: the phrase planner already found a motion, so "slower / faster" belongs to that motion.
    public static func matches(original: String, lower text: String, layerNames: [String], duration: Double, hasMotion: Bool) -> [ActionSpec] {
        if let local = StudioDiscovery.localPlan(original) { return local.actions }
        if let exact = StudioSequence.plan(original) { return exact.actions }
        var out: [ActionSpec] = []
        func has(_ words: [String]) -> Bool { words.contains { text.contains($0) } }
        func numbers(_ s: String) -> Double? {
            let filtered = s.filter { "0123456789.".contains($0) }
            return filtered.isEmpty ? nil : Double(filtered)
        }

        // Export (a format word plus an export verb; "保存" alone means save the project).
        let fmt = format(in: text)
        let strongVerb = has(["导出", "输出", "存成", "保存成", "下载", "发到", "分享", "export", "render", "交作业"])
        let weakVerb = has(["做成", "生成", "给我", "来一个", "要一个", "导出成"])
        let noExport = has(["不导出", "不要导出", "别导出", "无需导出", "do not export", "don't export"])
        if !noExport && ((strongVerb && !has(["存成动作", "保存成动作"])) || (weakVerb && fmt != nil && !has(["布料", "标题", "角色", "动作"]))) {
            var a = ActionSpec()
            a.preset = "export"
            a.shape = fmt ?? "mp4"
            out.append(a)
        }

        // Projects
        if has(["工程列表", "我的工程", "打开工程", "之前的工程", "打开之前", "上次那个", "open project", "所有工程"]) {
            var a = ActionSpec(); a.preset = "project"; a.text = "open"; out.append(a)
        } else if has(["新建", "新工程", "新的工程", "重新开始", "重来一个", "从零开始", "新作品", "换个新的"]) && !has(["图层"]) {
            var a = ActionSpec(); a.preset = "project"; a.text = "new"; a.shape = templateID(text); out.append(a)
        } else if has(["保存", "存一下", "帮我存", "save"]) && !has(["保存成", "存成", "保存为", "保存到相册", "保存动作", "save action"]) {
            var a = ActionSpec(); a.preset = "project"; a.text = "save"; out.append(a)
        }

        // Imports (file pickers are presented by the app)
        let fileWords = ["图片", "照片", "psd", "svg", "视频", "配音", "音频", "录音", "背景音乐", "音乐", "序列", "photo", "image"]
        if has(["导入", "插入", "上传", "放上", "加一张", "换成我的", "用我的", "放进去", "配上我的", "给它配音", "录一段", "import"])
            || (has(fileWords) && has(["加", "导入", "换", "用", "配"])) {
            var kind = "image"
            if text.lowercased().contains("svg") { kind = has(["示例", "例子", "sample", "demo"]) ? "svg-sample" : "svg" }
            else if text.contains("psd") { kind = "psd" }
            else if text.contains("视频") || text.contains("video") { kind = "video" }
            else if has(["序列", "逐帧"]) { kind = "sequence" }
            else if has(["音频", "配音", "录音", "录", "声音", "音乐", "mp3", "wav", "m4a", "语音"]) { kind = "audio" }
            var a = ActionSpec(); a.preset = "import"; a.shape = kind; out.append(a)
        }

        // Undo / redo / help
        if has(["撤销", "回退一步", "撤回", "取消上一步", "不要刚才", "删掉刚才", "去掉刚才", "undo"]) {
            var a = ActionSpec(); a.preset = "undo"; out.append(a)
        } else if has(["重做", "恢复上一步", "redo"]) {
            var a = ActionSpec(); a.preset = "redo"; out.append(a)
        }
        if has(["你能做什么", "你会什么", "怎么用", "帮助", "help", "能做什么", "有哪些功能", "使用说明", "教程"]) {
            var a = ActionSpec(); a.preset = "help"; out.append(a)
        }

        // Clip settings: length, frame rate, looping
        var clip: ActionSpec? = nil
        func CLIP() -> ActionSpec {
            if let c = clip { return c }
            var a = ActionSpec(); a.preset = "clip"; clip = a; return a
        }
        if let r = text.range(of: #"(\d+)(\.\d+)?\s*(秒|s)"#, options: .regularExpression),
           has(["时长", "改成", "调成", "设为", "设成", "调到", "改为", "延长", "缩短", "一共", "总长", "变成", "变为", "剪", "裁", "掐头", "去尾", "再给", "增加"]),
           let n = numbers(String(text[r])), n >= 0.5 {
            var a = CLIP()
            if has(["去掉", "剪掉", "裁掉", "截掉", "删掉", "掐掉"]) && has(["最后", "结尾", "后面", "开头", "前面"]) {
                a.to = max(0.5, duration - n)
            } else {
                a.to = min(120, n)
            }
            clip = a
        }
        if clip == nil {
            var a = CLIP()
            if has(["太长", "短一点", "再短", "精简"]) { a.to = (duration * 0.7).rounded(toPlaces: 1); clip = a }
            else if has(["太短", "长一点", "再长", "加长", "再给"]) && !has(["手", "腿", "脖子"]) { a.to = min(120, (duration * 1.5).rounded(toPlaces: 1)); clip = a }
        }
        if let r = text.range(of: #"(\d{2,3})\s*(帧率|帧|fps)"#, options: .regularExpression),
           let n = Int(String(text[r]).filter { $0.isNumber }), (10...120).contains(n) {
            var a = CLIP(); a.value = Double(n); clip = a
        }
        if has(["不要循环", "别循环", "不循环", "只播一次", "只播放一次", "播一遍就停", "播完就停", "play once", "no loop"]) {
            var a = CLIP(); a.hint = "once"; clip = a
        } else if has(["循环播放", "一直循环", "无限循环", "自动循环", "做成循环", "设成循环", "要循环", "loop"]) {
            var a = CLIP(); a.hint = "loop"; clip = a
        }
        if let c = clip, c.to > 0 || c.value > 0 || !c.hint.isEmpty { out.append(c) }

        // Background colour ("背景改成蓝色"); gradients and named scenes are handled by ScenePlanner.
        if let bg = text.range(of: "背景"),
           !has(["夜空", "星空", "日落", "夕阳", "黄昏", "晴空", "蓝天", "草地", "薄荷", "森林", "海洋", "极光", "渐变", "透明"]) {
            let tail = String(text[bg.upperBound...].prefix(8))
            for (name, hex) in ColorNames.table where tail.contains(name) {
                var a = ActionSpec(); a.preset = "background"; a.color = hex; out.append(a)
                break
            }
        }

        // Move / resize / flip a character or layer
        var dx = 0.0, dy = 0.0, factor = 1.0, rot = 0.0
        var flip = false, center = false, anyTransform = false
        if has(["放大", "变大", "大一点", "大一些", "再大", "大一点点", "大点"]) { factor = 1.25; anyTransform = true }
        if has(["缩小", "变小", "小一点", "小一些", "再小", "太大了", "小点"]) { factor = 0.8; anyTransform = true }
        if text.range(of: #"(往|向|朝|到|放在?|挪到|移到|挪|移|靠|去)\s*左边?(?!手|脚|臂|腿|眼|肩)|左移|左边\s*(一点|些)|再往左"#, options: .regularExpression) != nil { dx = -140; anyTransform = true }
        if text.range(of: #"(往|向|朝|到|放在?|挪到|移到|挪|移|靠|去)\s*右边?(?!手|脚|臂|腿|眼|肩)|右移|右边\s*(一点|些)|再往右"#, options: .regularExpression) != nil { dx = 140; anyTransform = true }
        if has(["往上", "向上", "上移", "移到上面", "抬高一点", "再高", "上面一点", "顶上"]) { dy = -110; anyTransform = true }
        if has(["往下", "向下", "下移", "移到下面", "低一点", "压低", "下面一点", "贴地"]) { dy = 110; anyTransform = true }
        if has(["居中", "放中间", "放正", "回到原位", "正中间"]) { center = true; anyTransform = true }
        if has(["翻转", "镜像", "面朝左", "面朝右", "转过身", "反过来看", "翻过来", "背对"]) && !has(["权重", "weights"]) { flip = true; anyTransform = true }
        for (pattern, sign) in [(#"(向左|往左|朝左|逆时针)([^，。]{0,6})(转|旋转|转过去)([^，。]{0,8})(\d+)?\s*(度|°)?"#, -1.0),
                                (#"(向右|往右|朝右|顺时针)([^，。]{0,6})(转|旋转|转过去)([^，。]{0,8})(\d+)?\s*(度|°)?"#, 1.0)] {
            if let r = text.range(of: pattern, options: .regularExpression), !has(["转圈", "转身", "转头", "转过身"]) {
                let digits = String(text[r]).filter { $0.isNumber }
                rot = sign * (digits.isEmpty ? 30 : (Double(digits) ?? 30))
                anyTransform = true
            }
        }
        if anyTransform {
            var a = ActionSpec()
            a.preset = "transform"
            a.moveX = dx; a.moveY = dy; a.scaleX = factor; a.rotate = rot
            a.hint = (flip ? "flip " : "") + (center ? "center" : "")
            a.target = namedTarget(text, layerNames: layerNames)
            out.append(a)
        }

        // Recolour ("把角色改成红色", "换成蓝色")
        if let r = text.range(of: #"(改成|换成|变成|涂成|染成|换色|设为|调为|上了?色)\s*(红|橙|黄|绿|青|蓝|紫|粉|白|黑|灰|棕|金|银)"#, options: .regularExpression) {
            let before = String(text[..<r.lowerBound].suffix(10))
            // Exactly the colour word the pattern captured ("改成金" → 金), so a second colour later in the sentence does not win.
            let captured = String(text[r]).dropFirst(2)
            let hex = ColorNames.hex(captured.count >= 2 ? String(captured.prefix(2)) : String(captured), default: "")
            if hex.hasPrefix("#"), hex.count >= 7, !before.contains("背景"), !before.contains("灯"), !before.suffix(3).contains("光"),
                   !before.contains("星"), !before.contains("云"), !before.contains("标题"), !before.contains("字") {
                var a = ActionSpec()
                a.preset = "recolor"
                a.color = hex
                a.target = namedTarget(text, layerNames: layerNames)
                if before.contains("衣服") { a.target = "body" }
                if before.contains("头发") { a.target = "hair" }
                if before.contains("帽") { a.target = "hat" }
                if before.contains("裙") || before.contains("校服") || before.contains("围巾") || before.contains("西装") { a.target = "outfit" }
                out.append(a)
            }
        }

        // "2 秒的时候抬起左手" → a timed pose, but only when no motion keyword already covers the verb.
        let keywordWords = BuiltInPlanner.table.flatMap { $0.words }
        let bodyParts: [(String, String)] = [("左手", "左手"), ("左臂", "左手"), ("右手", "右手"), ("右臂", "右手"), ("左脚", "左脚"), ("左腿", "左脚"),
                                             ("右脚", "右脚"), ("右腿", "右脚"), ("头", "头"), ("脑袋", "头"), ("腰", "spine"), ("身体", "spine"), ("上半身", "spine"),
                                             ("手", "左手"), ("胳膊", "左手"), ("脚", "右脚"), ("腿", "右脚")]
        let poses: [(String, Double, Double)] = [("抬头", -18, 0), ("仰头", -18, 0), ("举头", -18, 0), ("低头", 18, 0), ("垂头", 18, 0),
                                                 ("举高", -70, -40), ("举起", -70, -40), ("抬高", -60, -30), ("抬起", -60, -30), ("抬手", -70, -40), ("抬起来", -60, -30), ("举起来", -70, -40),
                                                 ("伸高", -70, -40), ("向上举", -70, -40), ("伸手", -80, 0), ("放下", 20, 0), ("落下", 20, 0),
                                                 ("弯腰", 25, 0), ("鞠躬", 25, 0), ("前倾", 20, 0), ("后仰", -20, 0), ("站直", 0, 0), ("挺直", 0, 0),
                                                 ("向左转", -25, 0), ("往左转", -25, 0), ("向左偏", -20, 0), ("向右转", 25, 0), ("往右转", 25, 0), ("向右偏", 20, 0)]
        var rest = text.startIndex
        while let r = text.range(of: #"(\d+)(\.\d+)?\s*(秒|s)(钟)?(的时候|时|处|钟时)?"#, options: .regularExpression, range: rest..<text.endIndex, locale: nil) {
            rest = r.upperBound
            let window = String(text[r.upperBound...].prefix(16))
            guard let n = numbers(String(text[r])), n >= 0,
                  !keywordWords.contains(where: { $0.count >= 2 && window.contains($0) }),
                  let body = bodyParts.first(where: { window.contains($0.0) }),
                  let pose = poses.first(where: { window.contains($0.0) }) else { continue }
            var a = ActionSpec()
            a.preset = "raw"
            a.target = body.1
            a.start = n
            a.duration = 0.6
            a.hold = 1.0
            a.rotate = pose.1
            a.moveY = pose.2
            if body.1 == "spine" && pose.1 > 0 { a.rotate = pose.1 }
            out.append(a)
        }

        // ---- Whole places: "搭一个雨夜街道的场景", "换个森林背景", "下雨的森林"
        // Naming a place is enough ("下雨的森林，加一个机器人"); "用森林模板" stays with the template rule.
        if let theme = SceneComposer.theme(matching: text), !has(["模板", "template", "太空步"]) {
            do {
                var a = ActionSpec()
                a.preset = "scene"
                a.text = theme.id
                if let kind = weatherKind(in: text) { a.shape = kind }
                if has(["不下雨", "不要雨", "不要下雨", "雨停", "别下雨", "别再下雨", "不下雪", "不要下雪", "雪停", "别下雪", "no rain", "no snow", "stop the rain"]) { a.shape = "none" }
                out.append(a)
            }
        }

        // ---- Make a character ("加一个红头发戴眼镜穿校服的女孩") or dress up the one on stage ("给角色戴顶帽子")
        do {
            let person = ["角色", "机器人", "女孩", "男孩", "小姑娘", "小男孩", "小朋友", "小人", "人物", "伙伴", "朋友", "主角", "公主", "猫", "巫师", "忍者",
                          "hero", "robot", "cat", "girl", "boy", "character", "princess", "wizard", "ninja"]
            let addVerb = ["加一个", "加个", "加一位", "新建一个", "新建个", "来一个", "来个", "再来一个", "创建", "做一个", "做个", "生成一个", "生成个", "添加", "再放一个", "来一只", "加一只", "来一位", "画一个", "画一只", "画个", "add ", "create ", "new ", "make a", "spawn"]
            let making = person.contains { text.contains($0) } && addVerb.contains { text.contains($0) }
            let recolourPhrase = text.range(of: #"(改成|换成|变成|涂成|染成)"#, options: .regularExpression) != nil
            // Which colour belongs to which part is decided by the words right after the colour.
            let hairAnchors = ["头发", "发色", "hair"]
            let hatAnchors = ["帽", "皇冠", "王冠", "蝴蝶结", "发箍", "发夹", "发卡", "hat", "crown"]
            let outfitAnchors = ["校服", "制服", "水手服", "海军领", "连帽衫", "卫衣", "帽衫", "西装", "礼服", "裙", "围巾", "披肩", "领结", "领带", "t恤", "体恤", "衣服", "wear", "dress", "suit", "scarf"]
            var hairHex: String?, hatHex: String?, outfitHex: String?, bodyHex: String?
            for (word, hex) in ColorNames.table.sorted(by: { $0.0.count > $1.0.count }) {
                var from = text.startIndex
                while let r = text.range(of: word, range: from..<text.endIndex) {
                    from = r.upperBound
                    let after = String(text[r.upperBound...].prefix(5))
                    let before = String(text[..<r.lowerBound].suffix(2))
                    // Only a colour that describes the character itself ("蓝色的机器人", "黑猫") becomes its body colour;
                    // colours elsewhere in the sentence belong to the scene or the action.
                    let afterPerson = String(text[r.upperBound...].prefix(10))
                    if hairHex == nil, after.hasPrefix("发") || hairAnchors.contains(where: { after.contains($0) }) { hairHex = hex }
                    else if hatHex == nil, hatAnchors.contains(where: { after.contains($0) }) { hatHex = hex }
                    else if outfitHex == nil, outfitAnchors.contains(where: { after.contains($0) }) || before.contains("穿") { outfitHex = hex }
                    else if bodyHex == nil, person.contains(where: { afterPerson.contains($0) }) { bodyHex = hex }
                }
            }
            func pick(_ table: [CharacterParts.Style]) -> String? {
                var best: (String, Int)?
                for st in table {
                    for label in st.labels where text.contains(label.lowercased()) {
                        if best == nil || label.count > best!.1 { best = (st.id, label.count) }
                    }
                }
                return best?.0
            }
            var hairToken = pick(CharacterParts.hairStyles)
            var hatToken = pick(CharacterParts.hats)
            let outfitToken = pick(CharacterParts.outfits)
            var glassesToken: String?
            if has(["眼镜", "glasses"]) { glassesToken = "round" }
            if has(["墨镜", "太阳镜", "sunglasses"]) { glassesToken = "sun" }
            if has(["方框", "黑框", "square glasses"]) { glassesToken = "square" }
            if has(["摘掉眼镜", "摘眼镜", "不戴眼镜", "不要眼镜", "拿下眼镜"]) { glassesToken = "none" }
            if has(["不戴帽子", "摘掉帽子", "摘帽子", "脱帽", "不要帽子", "摘掉皇冠"]) { hatToken = "none" }
            if has(["剪光", "光头", "剃头", "剃光"]) { hairToken = "none" }
            if has(["剪短", "头发剪短", "短发剪"]) { hairToken = "short" }
            // A bare colour with "把头发改成金色" is handled by the recolour rule; do not also rebuild the hair.
            if hairToken == nil, recolourPhrase { hairHex = nil }
            var kind = "blob"
            if has(["机器人", "robot"]) { kind = "robot" } else if has(["猫", "cat"]) { kind = "cat" }
            var name: String?
            if let m = text.range(of: #"(?:叫|名字叫|命名为|取名|叫作)\s*([\p{Han}A-Za-z0-9_·]{1,8})"#, options: .regularExpression) {
                let raw = String(text[m])
                let value = raw.replacingOccurrences(of: #"^(?:名字叫|命名为|取名|叫作|叫)\s*"#, with: "", options: .regularExpression)
                name = trimTail(value)
            }
            var pos: String?
            if has(["左边", "靠左", "左侧", "left side"]) { pos = "left" }
            else if has(["右边", "靠右", "右侧", "right side"]) { pos = "right" }
            else if has(["中间", "正中", "center", "middle"]) { pos = "center" }
            // A colour without a style still needs hair: long for a girl, short otherwise.
            if hairToken == nil, hairHex != nil { hairToken = has(["女孩", "公主", "girl", "princess", "queen"]) ? "long" : "short" }
            let tokens: [(String, String?)] = [("hair", hairToken), ("hairColor", hairHex), ("outfit", outfitToken), ("outfitColor", outfitHex),
                                               ("hat", hatToken), ("hatColor", hatHex), ("glasses", glassesToken), ("pos", pos)]
            let hint = ActionHint.format(tokens)
            if making {
                var a = ActionSpec()
                a.preset = "character"
                a.shape = kind
                a.text = name ?? ""
                a.color = bodyHex ?? ""
                a.hint = hint
                out.append(a)
            } else if !hint.isEmpty {
                var a = ActionSpec()
                a.preset = "dressup"
                a.hint = hint
                out.append(a)
            }
        }

        // ---- Hand poses: "用左手向前指", "握拳", "托住", "张开双手"
        do {
            let poseWords: [(String, String)] = [("指向前方", "point"), ("指一下", "point"), ("指一指", "point"), ("point", "point"), ("fist", "fist"), ("握紧拳头", "fist"), ("握紧拳", "fist"), ("握拳", "fist"), ("攥拳", "fist"),
                                                 ("托住", "hold"), ("捧住", "hold"), ("hold", "hold"), ("张开双手", "open"), ("张开手", "open"), ("摊开手", "open"), ("伸出手", "open")]
            if let hit = poseWords.first(where: { text.contains($0.0) }), !has(["指导", "手指"]) {
                var a = ActionSpec()
                a.preset = "gesture"
                a.hint = hit.1
                a.duration = hit.1 == "hold" ? 1.8 : 1.6
                a.start = 0
                if let m = text.range(of: #"(\d+(?:\.\d+)?)\s*秒(的时候|时|再)"#, options: .regularExpression) {
                    _ = m
                    let digits = text[m].prefix { $0.isNumber || $0 == "." }
                    a.start = Double(digits) ?? 0
                }
                if has(["左手", "左臂", "left hand", "left arm"]) { a.side = "left" }
                else if has(["右手", "右臂", "right hand", "right arm"]) { a.side = "right" }
                out.append(a)
            }
        }

        // ---- Speech: 让角色说「你好」 · 2 秒的时候说：今天天气真好 · 大声喊「出发」
        do {
            let speechRegex = try! NSRegularExpression(pattern: #"(?<![小听再说不演解传])(说一句|说道|说|喊|念|朗读|回答|嘀咕|叫道|(?<![A-Za-z])(?:whisper|say))\s*[：:，,]?\s*[「“"‘]([^」”"’]{1,120})[」”"’]"#)
            let colonRegex = try! NSRegularExpression(pattern: #"(?<![小听再说不演解传])(说|回答)[：:]\s*([^，。,.!！?？\n]{1,40})"#)
            let timeRegex = try! NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*秒(的时候|时|再)"#)
            let ns = text as NSString
            var line: String?
            var verb = ""
            if let m = speechRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), let r = Range(m.range(at: 2), in: text) {
                line = String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if let vr = Range(m.range(at: 1), in: text) { verb = String(text[vr]) }
            } else if let m = colonRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), let r = Range(m.range(at: 2), in: text) {
                line = String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if let vr = Range(m.range(at: 1), in: text) { verb = String(text[vr]) }
            }
            if let words = line, !words.isEmpty {
                var a = ActionSpec()
                a.preset = "speak"
                a.text = words
                if let m = timeRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
                   let r = Range(m.range(at: 1), in: text), let t = Double(text[r]) { a.start = t }
                var style: [String] = []
                if verb == "喊" || has(["大声"]) { style.append("shout") }
                if verb == "whisper" || has(["轻声", "小声", "悄悄"]) { style.append("soft") }
                if has(["慢一点", "慢慢地", "慢速"]) { style.append("slow") }
                if has(["快一点", "快点"]) { style.append("fast") }
                if has(["娃娃音", "童声", "萝莉"]) { style.append("high") }
                if has(["低沉", "粗嗓"]) { style.append("low") }
                if has(["英文", "用英语", "english"]) { style.append("english") }
                a.hint = style.joined(separator: " ")
                out.append(a)
            }
        }

        // Small talk gets a spoken answer instead of an action.
        if has(["你好", "嗨", "在吗", "hello", "hi ", "hey"]) && !hasMotion && !has(["动画", "角色"]) {
            var a = ActionSpec(); a.preset = "say"; a.text = "你好！告诉我你想要什么动画，比如「让角色挥挥手，然后跳两下」。"; out.append(a)
        } else if has(["谢谢", "感谢", "thank", "辛苦"]) {
            var a = ActionSpec(); a.preset = "say"; a.text = "不客气。还想让它做什么？"; out.append(a)
        }

        // "again" and global speed (only when the phrase planner found no motion of its own)
        if has(["再来一次", "再做一遍", "重复一遍", "再重复一次", "继续再来", "再演一遍", "again", "one more time"]) {
            var a = ActionSpec(); a.preset = "again"; out.append(a)
        }
        if !hasMotion {
            var speed = 0.0
            if has(["慢一点", "慢一些", "再慢", "放慢", "慢动作", "慢下来", "太快了", "慢点", "slow", "slower"]) { speed = 0.6 }
            if has(["快一点", "快一些", "再快", "加快", "加速", "太慢了", "快进", "快点", "快起来", "faster", "speed up"]) { speed = 1.7 }
            if speed > 0 {
                var a = ActionSpec(); a.preset = "speed"; a.value = speed; out.append(a)
            }
        }
        return dedupe(out)
    }

    /// Cuts trailing conjunctions off a name taken from "叫小樱，然后…".
    static func trimTail(_ value: String) -> String {
        var v = value.trimmingCharacters(in: .whitespaces)
        for stop in ["，", ",", "然后", "接着", "并", "而且", "再", "站在", "靠", "走", "跳", "笑", "挥", "。", "！", "!", "?", "？", "的"] {
            if let r = v.range(of: stop) { v = String(v[..<r.lowerBound]) }
        }
        return v.trimmingCharacters(in: .whitespaces)
    }

    /// Weather named in the sentence, as a particle kind.
    static func weatherKind(in text: String) -> String? {
        let table: [(String, String)] = [("花瓣", "petals"), ("樱花", "petals"), ("落叶", "leaves"), ("叶子", "leaves"), ("下雪", "snow"), ("下雪了", "snow"), ("雪花", "snow"),
                                         ("下雨", "rain"), ("雨滴", "rain"), ("raining", "rain"), ("萤火", "fireflies"), ("fireflies", "fireflies"),
                                         ("彩纸", "confetti"), ("confetti", "confetti"), ("泡泡", "bubbles"), ("气泡", "bubbles"), ("爱心", "hearts"),
                                         ("星星", "stars"), ("star", "stars"), ("满天星", "stars"), ("雪", "snow"), ("雨", "rain")]
        return table.first { text.contains($0.0) }?.1
    }

    /// The character (empty target) unless the request names an existing layer.
    static func namedTarget(_ text: String, layerNames: [String]) -> String {
        let lower = text.lowercased()
        return layerNames.first { lower.contains($0.lowercased()) } ?? ""
    }

    static func dedupe(_ actions: [ActionSpec]) -> [ActionSpec] {
        var seen: Set<String> = []
        var out: [ActionSpec] = []
        for a in actions {
            // Timed poses ("raw") may appear several times; everything else once.
            if a.preset != "raw" {
                if seen.contains(a.preset) { continue }
                seen.insert(a.preset)
            }
            out.append(a)
        }
        return out
    }

    static func format(in text: String) -> String? {
        if text.contains("exr") { return "exr" }
        if text.contains("html") || text.contains("网页") || text.contains("h5") { return "html" }
        if text.contains("gif") { return "gif" }
        if text.contains("apng") { return "apng" }
        if text.contains("webp") { return "webp" }
        if text.contains("psd") { return "psd" }
        if text.contains("prores") || text.contains("pro res") { return "proRes" }
        if text.contains("mp4") || text.contains("mov") || text.contains("视频") || text.contains("短片") || text.contains("成片") { return "mp4" }
        if text.contains("png") || text.contains("序列帧") || text.contains("透明") { return "png" }
        if text.contains("动图") || text.contains("表情包") { return "gif" }
        return nil
    }

    static func templateID(_ text: String) -> String {
        let map: [(String, String)] = [("夜空", "night_stage"), ("星空", "night_stage"), ("晴空", "sunny_field"), ("草地", "sunny_field"),
                                       ("实验室", "robot_lab"), ("标题", "title_card"), ("布料", "cloth_flag"), ("斗篷", "cloth_flag"),
                                       ("空白", "psd_stage"), ("16:9", "psd_stage"), ("横屏", "psd_stage")]
        for (k, v) in map where text.contains(k) { return v }
        if text.contains("猫") { return "cat" }
        if text.contains("机器人") { return "robot" }
        return "blob"
    }

    // MARK: - Reply helpers

    /// "好了：挥手 ×3、跳跃 ×2。" – what the app says when the model gave no reply of its own.
    public static func summary(for report: ApplyReport) -> String {
        if report.items.count == 1, let item = report.items.first, item.isOK, StudioRigHold.isHold(item.action) {
            return "已复制动作定格并切到副本，未复制动作引用。"
        }
        if report.items.count == 1, let item = report.items.first, item.isOK,
           let window = StudioProduction.trackingWindow(item.action) {
            return window.label + "：" + item.status + "。"
        }
        if report.items.count == 1, let item = report.items.first, StudioPlaneTravel.isMove(item.action), item.isOK {
            return item.status + "。"
        }
        if report.items.count == 1, let item = report.items.first, item.action.preset == "cycle", item.isOK {
            return item.status + "。"
        }
        var counts: [String: Int] = [:]
        var order: [String] = []
        var failed: [String] = []
        for item in report.items {
            let label = labels[item.action.preset] ?? item.action.preset
            if !item.isOK { failed.append(label); continue }
            let times = item.action.repeatCount > 1 && MotionLibrary.bonePresets.contains(item.action.preset) ? " ×\(item.action.repeatCount)" : ""
            let key = label + times
            if counts[key] == nil { order.append(key) }
            counts[key, default: 0] += 1
        }
        var parts: [String] = []
        for k in order {
            let n = counts[k] ?? 0
            parts.append(k.contains("×") || n == 1 ? k : "\(k) ×\(n)")
        }
        var text = parts.isEmpty ? "这一步没有改动画面。" : "好了：" + parts.joined(separator: "、") + "。"
        if !failed.isEmpty { text += "（没找到：" + failed.joined(separator: "、") + "）" }
        return text
    }

    /// Next thing to try, offered as tappable chips under the input.
    public static func suggestions(after presets: [String]) -> [String] {
        if presets.contains(where: { ["x_sheet", "expose_drawing", "copy_sheet", "cel_layer", "cel_stamp"].contains($0) }) {
            return ["检查曝光表", "检查工程", "工具清单"]
        }
        if presets.contains(where: { ["liquid_shape", "liquid_polygon", "track_motion"].contains($0) }) {
            return ["检查矢量层", "检查跟踪源", "工具清单"]
        }
        if presets.contains("comp_apply") { return ["还原图层组合", "预演：镜头右移 120 像素，持续 2 秒"] }
        if presets.contains(where: { StudioWork.presets.contains($0) }) {
            return ["预演：镜头右移 120 像素，持续 2 秒", "冻结相机", "预演：镜头移焦到 5 米，持续 2 秒"]
        }
        if presets.contains("plane_depth") || presets.contains("rack_focus") {
            return ["景深强度设为 8", "镜头移焦到 10 米，持续 2 秒", "关闭多平面镜头"]
        }
        if presets.contains("camera_move") { return ["冻结相机", "镜头左移 120 像素，持续 2 秒", "导出视频"] }
        if presets.contains("freeze_keys") { return ["给右前臂加个 IK 手柄", "镜头右移 120 像素，持续 2 秒", "导出视频"] }
        if presets.contains("export") { return ["导出 APNG", "做成循环播放", "加个表情", "换个背景"] }
        if presets.contains(where: { MotionLibrary.bonePresets.contains($0) || MotionLibrary.layerPresets.contains($0) }) {
            return ["再来一次", "慢一点", "加个表情", "导出 GIF"]
        }
        if presets.contains("speak") { return ["再说一句：再见", "慢一点再说一遍", "导出网页动画"] }
        if presets.contains("scene") { return ["让角色在场景里走两步", "下点雨", "镜头慢慢推近", "导出 GIF"] }
        if presets.contains("character") || presets.contains("project") { return ["让角色挥挥手", "跳个舞", "换成夜空背景", "导出 GIF"] }
        if presets.contains("import") { return ["让它挥挥手", "给它配上跑步", "换成夜空背景", "导出 GIF"] }
        return Array(initialSuggestions.shuffled().prefix(4))
    }
}

/// Plain-text description of the stage, fed to the model so it knows what exists.
public enum SceneSummary {
    public static func describe(_ p: Project) -> String {
        var lines: [String] = []
        let characters = p.bones.filter { $0.parentID == nil && p.descendants(ofBone: $0.id).count >= 3 }
        if characters.isEmpty {
            lines.append("No character yet.")
        } else {
            lines.append("Characters: " + characters.map { "\($0.name) (\(p.descendants(ofBone: $0.id).count + 1) bones)" }.joined(separator: ", "))
        }
        var names: [String] = []
        for l in p.layers {
            guard l.isRenderable else { continue }
            if let pid = l.parentID, let parent = p.layer(pid), parent.kind == .switchLayer { continue }
            names.append(l.name)
        }
        lines.append("Layers: " + (names.isEmpty ? "none" : names.prefix(40).joined(separator: ", ")))
        lines.append("Clip: \(String(format: "%.1f", p.duration)) s, \(p.frameClock.label) fps, \(p.loop ? "looping" : "plays once")" + (p.audio == nil ? "" : ", has audio"))
        let keys = p.bones.reduce(0) { $0 + $1.anim.rotation.keys.count } + p.layers.reduce(0) { $0 + $1.anim.rotation.keys.count }
        lines.append("Animation so far: \(keys) rotation keys")
        return lines.joined(separator: "\n")
    }
}
