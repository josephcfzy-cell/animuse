import Foundation

/// Local, data-free directory. IDs are derived from executable declarations.
/// Examples go to a draft. They are never evaluated by simply browsing.
enum StudioDirectory {
    enum Group: String, CaseIterable {
        case edit = "工程编辑", inspect = "检查", command = "编辑命令", panel = "面板"
        case desk = "工作区", file = "工程文件", media = "媒体", delivery = "输出", chat = "对话"
    }
    struct Item: Identifiable, Hashable {
        let id:String
        let group:Group
        let title:String
        let description:String
        let prompt:String
        var separateRequest:Bool { group == .edit && StudioToolScope.excludedAgentEdits.contains(id) }
        init(_ group:Group,_ id:String,_ title:String,_ prompt:String,_ description:String = "") {
            self.group = group; self.id = id; self.title = title; self.prompt = prompt; self.description = description
        }
    }

    static let inspectionExamples = [
        "shot_camera":"检查单镜构图 第2镜",
        "master_recovery":"检查母片恢复",
        "master_picture":"检查母片画面 镜2",
        "master_sound_take":"检查母片声音 镜2",
        "master_roll":"检查母片切点 镜2",
        "master_lift":"检查母片留黑 31–40帧",
        "master_lift_two":"检查母片留黑 5–8帧、31–40帧",
        "master_insert_span":"检查母片插入 第31帧前 源1 第13–22帧",
        "master_relocate":"检查母片移段 31–40帧 到第60帧前",
        "master_overwrite":"检查母片覆盖 31–40帧 源1 入13帧",
        "master_extract":"检查母片波纹 31–40帧",
        "master_slip":"检查母片滑动 镜2",
        "master_slide":"检查母片滑移 镜2",
        "tool_lookup":"查找AI工具 样式", "tool_contract":"检查AI工具 point_bend",
        "layer":"检查图层 星", "point_rig":"检查逐点绑定 星", "master_frame":"检查母片帧 0",
        "rig_point":StudioWorkspaceReadback.pointListExample,
        "rig_steps":"检查角色引用显隐 《分身》 原层《围巾》 第24帧",
        "production_filter":"筛选制作层 全部 标签 夜景 色标 蓝色 类型 vector 显隐 可见 搜索 -",
        "bucket":"检查取色 星 40,30", "picture_qc":"像素审片 0到23帧",
        "picture_result":"检查审片结果","picture_notes":"将审片结果标记到时间轴"
    ]
    static let mediaExamples = [
        "psd":"导入分层PSD","psdUpdate":"刷新PSD图稿 1","psdMerge":"合并PSD图层 1","psdArchive":"合并PSD并归档移除层 1",
        "svg":"导入动态SVG","svgArt":"导入静态SVG","sequence":"导入图片序列 每张2帧","video":"导入参考视频 每3帧 最多60张",
        "replace":"替换嵌入素材 1","compress":"无损压缩素材 1","prune":"清理闲置素材",
        "movie":"导入无声电影 源0到47帧 放到12帧 正放100%","movieSound":"导入有声电影 源0到47帧 放到12帧 正放100%",
        "moviePitch":"导入保调电影 源0到47帧 放到12帧 正放75%","videoCut":"重剪视频 1 源4到20帧 放到24帧 倒放50%",
        "videoSync":"音画重剪 1 源4到20帧 放到24帧 倒放50%","videoPitch":"保调音画重剪 1 源4到20帧 放到24帧 倒放125%",
        "routeBind":"登记跨机媒体","routeRefresh":"刷新跨机媒体"
    ]
    static let deskExamples = [
        "inspect":"检查工作区","bind":"设置快捷键 nextKey cmd+shift+r","clear":"取消快捷键 nextKey",
        "layout":"工作区布局 right timeline move 380 240","flag":"工作区显示 bones on","color":"工作区色标 red",
        "tabs":"工作区面板顺序 layers,ai,bones,props,timeline,export","strip":"工作区工具顺序 draw,rotate,ik,move,points,weight,scatter,pan",
        "save":"保存工作区 草图","recall":"切换工作区 原画","remove":"删除工作区 草图","reset":"重置工作区设置",
        "undo":"撤销工作区设置","redo":"重做工作区设置",
        "guide_inspect":"检查描摹参考","guide_sampling":"描摹采样 场景关键帧 每侧4张 不透明度0.4",
        "guide_shift":"移位描摹 过去 偏移12,-5 旋转15 缩放1.2","guide_side":"描摹参考 将来 隐藏",
        "guide_power":"描摹参考 开启","guide_reset":"复位描摹 过去","guide_undo":"撤销描摹","guide_redo":"重做描摹",
        "view_merge":"合并显示通道","view_expand":"展开显示通道","view_zero":"切换零帧","view_read":"检查播放头","view_seek":"跳到第24帧","view_step":"播放头步进 -1","view_play":"开始预览播放",
        "view_pause":"暂停预览播放","view_frame":"画布观察 中心120,90 缩放2 旋转15","view_fit":"画布回正",
        "view_column":"选中键列 12帧","view_track_find":"检索轨道 全部 第1页","view_track_show":"筛选轨道 音频 雨",
        "view_track_seek":"定位轨道 曝光 眼神 第1轨 第2处","view_track_close":"关闭轨道筛选"
    ]
    static let editExamples = [
        StudioRigGroupEdit.id:StudioRigGroupEdit.example,
        StudioLayerCompUpdate.id:StudioLayerCompUpdate.example,
        StudioShotFraming.id:StudioShotFraming.example,
        StudioMasterPicture.id:StudioMasterPicture.example,
        StudioMasterSoundTake.id:StudioMasterSoundTake.example,
        StudioMasterRoll.id:StudioMasterRoll.example,
        StudioMasterLift.id:StudioMasterLift.example,
        StudioMasterInsertSpan.id:StudioMasterInsertSpan.example,
        StudioMasterRelocate.id:StudioMasterRelocate.example,
        StudioMasterOverwrite.id:StudioMasterOverwrite.example,
        StudioMasterExtract.id:StudioMasterExtract.example,
        StudioMasterSlip.id:StudioMasterSlip.example,
        StudioMasterSlide.id:StudioMasterSlide.example,
        "link_rig_bone_delete":"角色引用骨骼删键 《分身》 原骨《前腿》 第24帧 旋转",
        "link_rig_layer_delete":"角色引用图层删键 《分身》 原层《围巾》 第24帧 不透明度",
        "link_rig_point_offset":"角色引用节点偏移 《分身》 原层《围巾》 形状0 锚点1 偏移8,-4",
        "link_rig_point_key":"角色引用节点键 《分身》 原层《围巾》 形状0 入柄1 第12帧 偏移0,-6；第24帧 偏移0,0",
        "link_rig_point_delete":"角色引用节点删键 《分身》 原层《围巾》 形状0 入柄1 第12帧",
        "link_rig_point_follow":"角色引用节点恢复跟随 《分身》 原层《围巾》 形状0 入柄1",
        "point_bend":"第1秒横向弯曲 星 0:全部 45度","point_noise":"基准节点扰动 星 0:1,2 半径 6 种子 17",
        "point_color_fill":"点色填充 《灯面》 形状0 节点0,2 #FF9060 强度75%","point_color_clear":"清除点色 《灯面》 形状0 节点2",
        "swatch_new":"新建色板 夜景 #102030 #FBA842 #FAECCC","swatch_replace":"替换色板 夜景 #102030 #EC8034",
        "swatch_select":"选用色板 夜景","swatch_delete":"删除色板 夜景","swatch_collect":"提取色板 暮色 来自 星",
        "swatch_apply":"色板上色 星 0 填充 夜景 1","track_motion":"多点跟踪 序列 0.2,0.3+0.5,0.7+0.8,0.3 到 星"
    ]

    static let items:[Item] = {
        var list = StudioToolFinder.entries.map { e in
            let note = StudioToolScope.excludedAgentEdits.contains(e.id) ? StudioToolScope.separateRequestNote + "\n" : ""
            return Item(.edit,e.id,e.title,StudioBatchEdit(rawValue:e.id)?.example ?? editExamples[e.id] ?? "仅用工具 " + e.id + "：",note + e.contract)
        }
        for id in StudioDiscovery.inspectionNames {
            let names = StudioDiscovery.queries.filter { $0.value == id }.map(\.key).sorted()
            let prompt = inspectionExamples[id] ?? names.first(where: { $0.hasPrefix("检查") }) ?? names.first(where: { $0 == "工具清单" }) ?? names.first ?? ""
            list.append(Item(.inspect,"inspect."+id,prompt,prompt,id == "picture_notes" ? "确认后写入复核标记" : "本机检查"))
        }
        for c in EditorDesk.Command.allCases {
            list.append(Item(.command,"command."+c.rawValue,c.title,"执行编辑命令 " + c.rawValue,"核对选区后执行一次原生编辑命令"))
        }
        for panel in StudioTool.allCases {
            list.append(Item(.panel,"panel."+panel.rawValue,panel.title,"打开面板 " + panel.title,panel.explanation))
        }
        for mode in StudioDesk.modes where mode != "command" {
            let s = deskExamples[mode] ?? ""
            list.append(Item(.desk,"desk."+mode,s,s,"工作区与视图独立于工程动画"))
        }
        for mode in StudioFileDesk.Mode.allCases {
            list.append(Item(.file,"file."+mode.rawValue,mode.title,mode.title,"单独请求，按本机提示核对"))
        }
        for mode in StudioMedia.Mode.allCases {
            let s = mediaExamples[mode.rawValue] ?? ""
            list.append(Item(.media,"media."+mode.rawValue,s,s,"请替换示例帧号和素材编号，需要文件时手动选择"))
        }
        let delivery = ["mp4":"导出 MP4","prores":"导出有声 ProRes","proressilent":"导出无声 ProRes","gif":"导出 GIF","apng":"导出 APNG","webp":"导出 WebP",
                        "png":"导出 PNG 序列","psd":"导出 PSD","exr":"导出 EXR 序列","jpg":"导出当前帧 JPEG 质量85",
                        "bmp":"导出当前帧 BMP","tga":"导出当前帧 TGA","tiff":"导出透明 TIFF 16位 PackBits 序列 0 到 23 帧","svg":"导出 SVG 序列 0 到 12 帧",
                        "html":"逐帧导出有声网页","silent":"逐帧导出无声网页","batch":"生成批渲染清单 0到23帧 有声",
                        "cache":"检查渲染缓存","load":"检查工程负载"]
        for key in delivery.keys.sorted() {
            let s = delivery[key] ?? ""
            list.append(Item(.delivery,"output."+key,s,s))
        }
        list.append(Item(.delivery,StudioStereoRecipe.id,"立体 TIFF 通道包",StudioStereoRecipe.example,StudioStereoRecipe.help))
        // Local user request, never an ID-only provider capability. Merely
        // opening a draft or a handoff must not change the system pasteboard.
        list.append(Item(.chat,StudioFrameCopyRequest.id,StudioFrameCopyRequest.command,
                         "Agent：" + StudioFrameCopyRequest.command,StudioFrameCopyRequest.help))
        for (name, prompt) in StudioPreviewCacheRequest.examples {
            list.append(Item(.chat,"chat." + name,prompt,"Agent：" + prompt,StudioPreviewCacheRequest.help))
        }
        let toolDialogue = "工具对话：检查图层《主角》，然后把图层《主角》移动到画布中央，持续1秒"
        list.append(Item(.chat,"chat.toolDialogue","先检查再编辑",toolDialogue,
                         "所选云端模型接收匿名操作与获准的数值（如画布尺寸、当前帧、居中偏移）。名称、素材、路径和聊天历史留在本机。"))
        list.append(Item(.chat,"chat.toolFrameSubject","镜头对准主体并推拉",
                         "Agent：工具对话：检查所选图层；检查镜头；把镜头对准它，占画面50%，用时1秒",
                         "所选模型 API 仅接收匿名操作、指定图层的眼睛和透明度、构图偏移及倍率。按结束时的可见几何框预演，不是逐帧跟拍。"))
        list.append(Item(.chat,"chat.toolReplayRotation","跨层复用旋转表演",
                         "Agent：工具对话：检查图层《左翼》；检查图层《右翼》；把第一层第0至24帧的旋转镜像复用到第二层当前帧，幅度80%",
                         "同向或镜像复用已有回位片段。模型 API 只收匿名步骤、显隐、透明度和目标帧号。旋转键不上传；本机预演后确认，目标区间外不变。"))
        list.append(Item(.chat,"chat.toolStaggerNods","双层错峰点头",
                         "Agent：工具对话：检查图层《甲头》；检查图层《乙头》；两层错峰点头，顺时针12度，逆时针8度，错开4帧，各24帧",
                         "选两个有合适枢轴的头部图层或组。模型 API 从匿名授权的节奏中选一种，本机核对两条旋转轨，确认后一起生效。"))
        list.append(Item(.chat,"chat.toolCrossfade","双层交叉淡化",
                         "Agent：工具对话：检查图层《夜景》；检查图层《晨景》；两层交叉淡化，持续1秒",
                         "第一层淡出，第二层淡入。片头可用两个空轨。模型 API 接收匿名步骤、显隐、透明度和可选曲线。本机核验两条透明度轨，确认后一起生效。"))
        list.append(Item(.chat,"chat.toolSwapPositions","双层绕行换位",
                         "Agent：工具对话：检查图层《主角》；检查图层《搭档》；两层绕行换位，至少相隔8像素，持续1秒",
                         "两层需独立且位置轨为空。模型 API 只接收匿名步骤、显隐、透明度及可行方向。本机按画布上两层几何框外接圆验距，不避让其他物体。"))
        list.append(Item(.chat,"chat.toolFollowSubject","连续跟拍与自动构图",
                         "Agent：工具对话：检查所选图层；检查镜头；镜头跟拍它，留边15%，持续1秒",
                         "模型 API 接收匿名检查结果、起始帧和帧数。按可见几何核验 2–120 帧，在本机创建一段可编辑跟拍。"))
        for (id,prompt) in [("dispatchBatch","智能调度：把《片头》和《片尾》按顺序拼成有声短片"),
                            ("dispatchRows","智能调度：把《片头》和《片尾》分别导出 逐段：1原尺寸、2半尺寸静音"),
                            ("dispatchRetry","智能调度：重试渲染队列中未完成的任务"),
                            ("dispatchLink","智能调度：把《布景》中的图层《远山》作为引用"),
                            ("dispatchRefresh","智能调度：逐级同步全部工程引用")] {
            list.append(Item(.chat,"chat."+id,prompt,prompt,"云端工具提案，只发送操作词和编号，确认前不执行"))
        }
        for (id,prompt) in [("batchRun","批量导出 片头、片尾 合片 有声"),("batchStart","开始渲染队列"),
                            ("batchRows","批量导出 片头、片尾 有声 逐段：1原尺寸、2半尺寸静音"),
                            ("batchRetry","重试未完成渲染"),("batchRedo","重新渲染第2段"),("batchReplay","整批重新渲染 半尺寸 静音"),
                            ("linkScene","引用工程《布景》"),("refreshScene","刷新第1个引用"),("refreshScenes","刷新全部引用"),
                            ("linkRoot","引用工程《布景》的图层《远山》"),("relinkScene","重新关联第1个引用到《新布景》"),
                            ("unlinkScene","解除第1个引用"),("branch","暂存分支 星"),("pasteBranch","粘贴分支 改为 晚星 偏移 120,0"),
                            ("videoFace","视频面捕 参考序列"),("portraitFace","视频面捕 参考序列｜网格=头像｜隐藏参考"),
                            ("mirrorBranch","镜像粘贴分支 改为 倒影"),("emptyBranch","清空分支剪贴板"),
                            ("project","保存工程"),("import","导入图片"),("audio","导入音频"),("exr","导入 EXR"),
                            ("undo","撤销"),("redo","重做"),("help","帮助"),("again","再来一次"),
                            ("speed","把 0 到 2 秒加快 2 倍"),("speak","让它说「你好」"),("cutout","对 photo 去背景")] {
            list.append(Item(.chat,"chat."+id,prompt,prompt))
        }
        return list
    }()

    /// This entry point accepts only a single local, user-visible request.
    /// No model can choose a file, emit a keystroke or confirm the handoff.
    static func localRequest(_ text:String) -> PlanSpec? {
        guard text.hasPrefix("本机工具") else { return nil }
        let refuse = StudioToolScope.reply("请核对本机工具 ID 和与之对应的单条指令。没有执行。")
        guard text.utf8.count <= 4096,
              let obj = (try? JSONSerialization.jsonObject(with:Data(text.dropFirst(4).utf8))) as? [String:Any],
              Set(obj.keys) == Set(["tool","request"]), let id = obj["tool"] as? String,
              let item = items.first(where:{ $0.id == id }), item.group != .edit && item.group != .chat,
              let prompt = obj["request"] as? String, let native = handoff(prompt), native.id == id
        else { return refuse }
        return native.plan
    }

    static let reviewedMP4:ActionSpec = {
        var a = ActionSpec()
        a.preset = "review_mp4"
        return a
    }()

    /// A model may propose numeric variations of these explicit recipes.
    /// Every other literal must match one of the finite advertised choices.
    /// A template without # is an exact choice, not free-form text.
    static let numericRecipes:[String:String] = [
        "desk.view_seek":"跳到第#帧","desk.view_step":"播放头步进 #",
        "desk.view_frame":"画布观察 中心#,# 缩放# 旋转#","desk.view_column":"选中键列 #帧",
        "desk.view_track_find":"检索轨道 全部 第#页",
        "desk.flag":"工作区显示 bones on","desk.color":"工作区色标 red",
        "desk.guide_side":"描摹参考 将来 隐藏","desk.guide_power":"描摹参考 开启",
        "desk.guide_reset":"复位描摹 过去",
        "desk.guide_shift":"移位描摹 过去 偏移#,# 旋转# 缩放#",
        "desk.guide_sampling":"描摹采样 场景关键帧 每侧#张 不透明度#",
        "media.psdUpdate":"刷新PSD图稿 #","media.psdMerge":"合并PSD图层 #",
        "media.psdArchive":"合并PSD并归档移除层 #",
        "media.replace":"替换嵌入素材 #","media.compress":"无损压缩素材 #",
        "media.sequence":"导入图片序列 每张#帧","media.video":"导入参考视频 每#帧 最多#张",
        "media.movie":"导入无声电影 源#到#帧 放到#帧 正放#%",
        "media.movieSound":"导入有声电影 源#到#帧 放到#帧 正放#%",
        "media.moviePitch":"导入保调电影 源#到#帧 放到#帧 正放#%",
        "media.videoCut":"重剪视频 # 源#到#帧 放到#帧 倒放#%",
        "media.videoSync":"音画重剪 # 源#到#帧 放到#帧 倒放#%",
        "media.videoPitch":"保调音画重剪 # 源#到#帧 放到#帧 倒放#%",
        "output.png":"导出 PNG 序列","output.exr":"导出 EXR 序列","output.psd":"导出 PSD",
        "output.jpg":"导出当前帧 JPEG 质量#",
        "output.bmp":"导出当前帧 BMP","output.tga":"导出当前帧 TGA",
        "output.tiff":"导出透明 TIFF 16位 PackBits 序列 # 到 # 帧",
        "output.svg":"导出 SVG 序列 # 到 # 帧",
        "output.batch":"生成批渲染清单 #到#帧 有声"
    ]

    /// Finite, discoverable variants. No free text, paths or arbitrary flags.
    static func numericTemplates(_ id:String) -> [String] {
        guard let recipe = numericRecipes[id] else { return [] }
        switch id {
        case "desk.flag":
            return ["tools","panel","bones","onion"].flatMap { flag in
                ["on","off"].map { "工作区显示 "+flag+" "+$0 }
            }
        case "desk.color":
            return EditorDesk.ColorJump.allCases.map { "工作区色标 "+$0.rawValue }
        case "desk.guide_side":
            return ["过去","将来"].flatMap { side in ["显示","隐藏"].map { "描摹参考 "+side+" "+$0 } }
        case "desk.guide_power": return [recipe,"描摹参考 关闭"]
        case "desk.guide_reset": return [recipe,"复位描摹 将来"]
        case "output.png":
            return [recipe,"导出当前帧透明 PNG","导出 PNG 不嵌入配置 范围#到#帧",
                    "导出 PNG 范围#到#帧","导出 PNG P3 16位 范围#到#帧",
                    "导出 PNG sRGB 16位 范围#到#帧","导出所有图层组合 PNG P3 16位 范围#到#帧"]
        case "output.exr":
            return [recipe,"导出 EXR 范围#到#帧","导出 EXR ACEScg PIZ 范围#到#帧",
                    "导出 EXR ACEScg float32 ZIP 范围#到#帧","导出 EXR Rec.2020 PXR24 范围#到#帧",
                    "导出 EXR P3 B44 范围#到#帧","导出 EXR 线性Rec.709 ZIPS 范围#到#帧",
                    "导出 EXR 非线性sRGB 无压缩 范围#到#帧",
                    "导出 EXR ACEScg float32 浮点底片 ZIP 范围#到#帧",
                    "导出所有图层组合 EXR ACEScg float32 ZIP 范围#到#帧"]
        case "output.jpg":
            return [recipe,"导出第#帧 JPEG 质量#","导出 JPEG 质量# 序列 # 到 # 帧",
                    "导出 JPEG 质量# 序列 # 到 # 帧 50%","导出 JPEG 质量# 序列 # 到 # 帧 75%"]
        case "output.bmp":
            return [recipe,"导出第#帧 BMP","导出透明 BMP 32位","导出透明 BMP 32位 序列 # 到 # 帧",
                    "导出 BMP 序列 # 到 # 帧"]
        case "output.tga":
            return [recipe,"导出第#帧 TGA","导出透明 TGA RLE","导出透明 TGA RLE 序列 # 到 # 帧",
                    "导出 TGA 序列 # 到 # 帧"]
        case "output.tiff":
            return [recipe,"导出当前帧 TIFF","导出第#帧 TIFF 16位","导出 TIFF 序列 # 到 # 帧",
                    "导出透明 TIFF PackBits 序列 # 到 # 帧","导出透明 TIFF 16位 序列 # 到 # 帧",
                    "导出所有图层组合 透明 TIFF 16位 PackBits 序列 # 到 # 帧"]
        case "output.svg":
            return [recipe,"导出当前帧 SVG","导出第#帧 SVG","导出透视 SVG 序列 # 到 # 帧",
                    "导出所有图层组合 SVG 序列 # 到 # 帧"]
        case "output.psd":
            return [recipe,"导出第#帧 PSD","导出 PSD 序列",
                    "导出 PSD 序列 #到#帧 16位","导出 PSD 序列 #到#帧"]
        case "desk.guide_shift":
            return [recipe,recipe.replacingOccurrences(of:"过去",with:"将来")]
        case "desk.guide_sampling":
            return [recipe,recipe.replacingOccurrences(of:"场景关键帧",with:"相邻帧"),
                    recipe.replacingOccurrences(of:"场景关键帧",with:"选中关键帧")]
        case "media.movie","media.movieSound","media.moviePitch":
            return [recipe,recipe.replacingOccurrences(of:"正放",with:"倒放")]
        case "media.videoCut","media.videoSync","media.videoPitch":
            return [recipe,recipe.replacingOccurrences(of:"倒放",with:"正放")]
        default: return [recipe]
        }
    }

    static func numericReview(_ id:String,request:String) -> ActionSpec? {
        guard request.utf8.count <= 240 else { return nil }
        let matches = numericTemplates(id).contains { recipe in
            let pattern = recipe.components(separatedBy:"#").map { NSRegularExpression.escapedPattern(for:$0) }
                .joined(separator:#"-?[0-9]{1,7}(?:\.[0-9]{1,3})?"#)
            return request.range(of:pattern, options:.regularExpression) == request.startIndex..<request.endIndex
        }
        guard matches, let parsed = handoff(request), parsed.id == id else { return nil }
        return parsed.plan.actions.first
    }

    /// Reuse the finite directory and the local parser for a path-free export
    /// preflight. This does not select a destination or create a handoff.
    static func deliveryPreflightAction(_ id:String,request:String) -> ActionSpec? {
        guard id.hasPrefix("output."),request.utf8.count <= 240 else { return nil }
        if let action = numericReview(id,request:request) { return action }
        guard let action = reviewable[id],let parsed = handoff(request),
              parsed.id == id,parsed.plan.actions.first == action else { return nil }
        return action
    }

    static func handoff(_ prompt:String) -> (id:String,plan:PlanSpec)? {
        if let stereo = StudioStereoRecipe.literal(prompt) {
            var plan = PlanSpec()
            plan.actions = [stereo.action]
            return (StudioStereoRecipe.id,plan)
        }
        if ["导出 MP4","导出MP4","导出当前工程的视频"].contains(prompt) {
            var plan = PlanSpec()
            plan.actions = [reviewedMP4]
            return ("output.mp4",plan)
        }
        guard !prompt.isEmpty, prompt.utf8.count <= 1800,
              let p = StudioDiscovery.localPlan(prompt) ?? StudioSequence.plan(prompt),
              !p.clearFirst, p.actions.count == 1, let a = p.actions.first, StudioActions.unsafeEffect(p) == nil
        else { return nil }
        let expected:String
        if let frame = StudioFrames.decode(a) { expected = "output." + frame.format }
        else if let sound = StudioWeb.soundChoice(a) { expected = sound ? "output.html" : "output.silent" }
        else if let sound = StudioProRes.soundChoice(a) { expected = sound ? "output.prores" : "output.proressilent" }
        else if let output = StudioSequence.kind(a), StudioSequence.valid(a) { expected = "output." + output }
        else {
            switch a.preset {
            case "studio_tool": expected = "panel." + a.shape
            case "inspect_stage": expected = "inspect." + a.shape
            case StudioDesk.id: expected = a.shape == "command" ? "command." + a.target : "desk." + a.shape
            case StudioMedia.id: expected = "media." + a.shape
            case StudioFileDesk.id: expected = "file." + a.shape
            case StudioRenderPlan.id: expected = "output." + a.shape
            default: return nil
            }
        }
        guard items.contains(where: { $0.id == expected }) else { return nil }
        return (expected,p)
    }
    static func sample(_ item:Item) -> String? {
        if item.group == .edit, let op = StudioBatchEdit(rawValue:item.id),
           let action = StudioBatchEdit.command(op.example) {
            let row = ["preset":action.preset,"target":action.target,"text":action.text]
            let recipe:[String:Any] = ["request":op.example,"actions":[row]]
            guard let data = try? JSONSerialization.data(withJSONObject:recipe,options:[.sortedKeys]) else { return nil }
            return "工具调用 " + String(decoding:data,as:UTF8.self)
        }
        guard item.group != .edit && item.group != .chat,
              let data = try? JSONSerialization.data(withJSONObject:["request":item.prompt,"tool":item.id],options:[.sortedKeys]) else { return nil }
        let text = "本机工具 " + String(decoding:data,as:UTF8.self)
        guard localRequest(text)?.actions.count == 1 else { return nil }
        return text
    }

    /// ID-only proposals. Only include fixed recipes whose inputs are fully
    /// specified by the title. The model cannot substitute an example index,
    /// path, name, export range, share destination or a confirmation flag.
    static let reviewable:[String:ActionSpec] = {
        var result = single
        let fixed:Set<String> = [
            "desk.inspect","desk.view_read","desk.view_merge","desk.view_expand","desk.view_zero",
            "desk.view_fit","desk.view_pause","desk.view_track_close","desk.guide_inspect",
            "file.clone","file.window","file.pack","file.restore","file.celShelf",
            "media.psd","media.svg","media.svgArt",
            "output.bmp","output.tga","desk.view_play","desk.guide_undo","desk.guide_redo","desk.undo","desk.redo",
            "output.mp4","output.gif","output.apng","output.webp","output.png","output.psd","output.exr",
            "output.prores","output.proressilent","output.html","output.silent","output.cache","output.load"
        ]
        for item in items where fixed.contains(item.id) {
            guard let request = handoff(item.prompt), request.id == item.id,
                  let action = request.plan.actions.first else { continue }
            result[item.id] = action
        }
        return result
    }()

    /// Only local reports and a typed confirmation may be selected without
    /// arguments. Files, sensor activation, generated scripts and delivery
    /// cannot be supplied by this router.
    static let single:[String:ActionSpec] = {
        var table = [String:ActionSpec]()
        for item in items where [.inspect,.panel,.command].contains(item.group) {
            if item.id == "command.save" { continue }
            if item.group == .inspect && inspectionExamples.keys.contains(String(item.id.dropFirst(8))) { continue }
            guard let plan = StudioDiscovery.localPlan(item.prompt), plan.actions.count == 1,
                  let action = plan.actions.first, StudioActions.unsafeEffect(plan) == nil else { continue }
            table[item.id] = action
        }
        return table
    }()
}

/// Path-free literal contract. Optical calibration and a concrete output
/// path are deliberately not provider arguments. The native handoff maps
/// these choices onto the exact saved camera and the existing TIFF writer.
struct StudioStereoRecipe: Equatable {
    static let id = "output.stereo_tiff"
    static let shape = "stereo_tiff"
    static let example = "导出立体 TIFF 双眼 工程 第0到23帧 透明 分通道"
    static let help = "例如「" + example + "」。布局：双眼、并排、上下、红青、行交错、列交错、棋盘；制式：工程、PAL、NTSC、PAL隔行、NTSC隔行；选「透明」或「保留背景」，选「分通道」或「合成」。帧号从 0 开始，按所选制式、包含末帧。沿用已保存的眼距、会聚及左右眼顺序。"
    private static let layouts: [String:StereoLayout] = [
        "双眼":.pair,"并排":.sideBySide,"上下":.topBottom,"红青":.anaglyph,
        "行交错":.rows,"列交错":.columns,"棋盘":.checker
    ]
    private static let standards = ["工程":"project","pal":"pal","ntsc":"ntsc","pal隔行":"palI","ntsc隔行":"ntscI"]

    let layout: StereoLayout
    let standard: String
    let first, last: Int
    let transparent, channels: Bool

    static func claims(_ text:String) -> Bool {
        text.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("导出立体")
    }

    static func literal(_ text:String) -> Self? {
        guard text.utf8.count <= 240,
              let m = StudioPhrases.match(
                #"导出立体\s+TIFF\s+(双眼|并排|上下|红青|行交错|列交错|棋盘)\s+(工程|PAL隔行|NTSC隔行|PAL|NTSC)\s+第([0-9]{1,7})到([0-9]{1,7})帧\s+(透明|保留背景)\s+(分通道|合成)"#,
                text.trimmingCharacters(in:.whitespacesAndNewlines)),
              let layout = layouts[m[1]], let standard = standards[m[2].lowercased()],
              let first = Int(m[3]), let last = Int(m[4]), first <= last,
              last <= FrameClock.maxProductionFrames
        else { return nil }
        return .init(layout:layout,standard:standard,first:first,last:last,transparent:m[5] == "透明",channels:m[6] == "分通道")
    }

    var action:ActionSpec {
        var a = ActionSpec()
        a.preset = "studio_tool"; a.shape = Self.shape; a.target = layout.rawValue; a.hint = standard
        a.from = Double(first); a.to = Double(last); a.x = transparent ? 1 : 0; a.y = channels ? 1 : 0
        return a
    }

    static func decode(_ a:ActionSpec) -> Self? {
        guard a.preset == "studio_tool", a.shape == shape,
              let layout = StereoLayout(rawValue:a.target), standards.values.contains(a.hint),
              let first = Int(exactly:a.from), let last = Int(exactly:a.to), first >= 0, first <= last,
              last <= FrameClock.maxProductionFrames else { return nil }
        let recipe = Self(layout:layout,standard:a.hint,first:first,last:last,transparent:a.x == 1,channels:a.y == 1)
        return recipe.action == a ? recipe : nil
    }

    /// Reuse the immutable frame-review payload without enlarging the
    /// controller's handoff enum. The ordinary FrameDelivery decoder never
    /// accepts this namespace; all stereo work uses the stereo writer.
    var review: StudioFrames {
        StudioFrames(format:"stereoTIFF:\(layout.rawValue):\(standard)",sequence:true,from:first,through:last,
                     transparent:transparent,split:channels)
    }

    static func decode(_ request:StudioFrames) -> Self? {
        let fields = request.format.split(separator:":")
        guard fields.count == 3, fields[0] == "stereoTIFF", let layout = StereoLayout(rawValue:String(fields[1])),
              let first = request.from, let last = request.through else { return nil }
        let recipe = Self(layout:layout,standard:String(fields[2]),first:first,last:last,
                          transparent:request.transparent,channels:request.split)
        return decode(recipe.action) != nil && recipe.review == request ? recipe : nil
    }
}

/// The general pasteboard is not the editor's internal branch clipboard.
/// No ActionSpec or generic approval may authorize a system pasteboard write.
enum StudioFrameCopyRequest {
    static let id = "chat.copyRenderedFrame"
    static let command = "复制当前渲染帧"
    static let help = "单独发送「" + command + "」。仅在本机预览，点「确认复制 PNG」后才替换系统剪贴板。"

    /// Claim malformed combinations locally instead of interpreting an extra
    /// path / destination / confirmation as a separate instruction.
    static func match(_ text: String) -> Bool? {
        let s = text.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        let phrases = [command, "复制渲染帧", "复制当前帧到剪贴板", "copy rendered frame"]
        if phrases.contains(s) { return true }
        if phrases.contains(where: { s.contains($0) }) ||
            (s.contains("剪贴板") && s.contains("帧") && s.contains("复制")) { return false }
        return nil
    }
}

/// Local playback preferences, never provider-authored ActionSpecs. The
/// pre-existing "检查渲染缓存" remains a read-only offscreen texture audit.
enum StudioPreviewCacheRequest: Equatable {
    case inspect, clear, limit(Int), invalid

    static let examples = [
        ("previewCacheInspect","检查预览帧缓存"),
        ("previewCacheLimit","设置预览帧缓存 100帧"),
        ("previewCacheClear","清空预览帧缓存"),
        ("previewCacheOff","关闭预览帧缓存")
    ]
    static let help = "请单独发送「设置预览帧缓存 100帧」（1–300 帧）、「检查预览帧缓存」、「清空预览帧缓存」或「关闭预览帧缓存」。仅本窗口，最多 48 MiB。"

    static func parse(_ raw: String) -> Self? {
        let text = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        // A quoted line in a film, layer label or JSON parameter is data,
        // not an instruction. Claim only the leading verb + noun. A leading
        // negation can block an effect but is never removed for execution.
        let verbs = ["设置","清空","关闭","检查","查看"]
        let nouns = ["预览帧缓存","预览缓存"]
        let denied = ["不要","别","先别","不允许"].first(where:text.hasPrefix)
        let head = text.dropFirst(denied?.count ?? 0)
        let startsCommand = verbs.contains { verb in
            nouns.contains { head.hasPrefix(verb + $0) }
        } || ["设置渲染缓存","清空渲染缓存","关闭渲染缓存"].contains { head.hasPrefix($0) }
        guard startsCommand else { return nil }
        guard denied == nil else { return .invalid }
        guard text.utf8.count <= 128, text.rangeOfCharacter(from:.controlCharacters) == nil else { return .invalid }
        switch text {
        case "检查预览帧缓存","检查预览缓存","查看预览帧缓存","查看预览缓存": return .inspect
        case "清空预览帧缓存","清空预览缓存","清空渲染缓存": return .clear
        case "关闭预览帧缓存","关闭预览缓存","关闭渲染缓存": return .limit(0)
        default:
            guard let parts = StudioPhrases.match(#"设置(?:预览帧缓存|预览缓存|渲染缓存) *([1-9][0-9]{0,2}) *帧"#,text),
                  let limit = Int(parts[1]), limit <= 300 else { return .invalid }
            return .limit(limit)
        }
    }
}
