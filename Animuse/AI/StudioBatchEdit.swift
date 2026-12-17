import Foundation

/// Local typed operations shared by the parameter form, canonical phrases,
/// reviewed JSON and model contracts. No nested commands or evaluated scripts.
enum StudioBatchEdit: String, CaseIterable, StudioOperation {
    case rail = "curve_particles", railEdit = "curve_particles_edit"
    case switchMorph = "switch_interpolate"
    case bend = "bend_subdivide"
    case ink = "ink_profile"
    case stamp = "stamp_image"
    case paint = "bucket_batch"
    case seam = "liquid_envelope"
    case alphaRig = "alpha_rig"
    case pins = "pin_field"
    case blend = "ik_mix_bake"
    case parent = "parent_sequence"
    case cage = "cage_patch"
    case effect = "bone_effect_bake"
    case matte = "mask_distribute"
    case ramp = "layer_time_map"
    case orbit = "camera_path3d"
    case notes = "review_range"
    case stagger = "lane_stagger"
    case ensemble = "ensemble_build"
    case balance = "performance_mix"
    case reuse = "media_reuse_leaf"
    case plates = "psd_source_comp"

    var info:(title:String,example:String,fields:String) {
        switch self {
        case .switchMorph: return ("子画稿补间","口型 开启","target 必须是确切的本地普通切换组；text 为开启或关闭（on/off）。只修改同拓扑矢量子层的轮廓补间模式，不新增或改写任何切换键。关闭即旧版逐帧保持；不支持把位图、形变网格、蒙版或特效素材混入补间。")
        case .rail: return ("曲线粒子","轨迹 花,叶 12 顺序 2 3 随向","target 是独立无填充单曲线。素材名列表(1–8个独立矢量层) 总数(素材数–160) 顺序或随机 每粒错帧±432000 更新间隔正整数帧 随向或固定 [种子0–2147483647 [速度X,速度Y,加速度X,加速度Y,角速度,寿命帧]]。速度、加速度单位为像素/秒与像素/秒²，限±8192；角速度±3600度/秒；寿命0–432000，0不循环。新建独立组，按图层顺序而非名称输入顺序。保留原图，隐藏组内引导副本；编辑副本节点或素材变换键可实时更新。")
        case .railEdit: return ("粒子节拍","轨迹·粒子 12 随机 -2 5 固定 42 0,40,0,100,30,24","target 为已有曲线粒子组。总数(素材数–160) 顺序或随机 每粒错帧±432000 间隔正整数帧 随向或固定 [种子 [速度X,速度Y,加速度X,加速度Y,角速度,寿命帧]]。整组替换，未给运动参数即归零，默认种子7，保留组内图稿和动画。")
        case .bend: return ("细分弯曲","星 0 横 35 8","形状编号 横或纵 角度±300 每条直线分段数2–32。仅独立基准稿，含闭合边。")
        case .ink: return ("沿线笔压","星 0 1,8,3 #1565C0 #EF476F","形状编号 宽度序列(2–32值，0–512) 起色 终色。按贝塞尔弧长写基准笔触，保留基准路径及关键帧。或：形状编号 布点[@帧号] 2–32个位置,笔宽,#RRGGBB[AA]，位置从0递增到1，每条子路径按弧长补点，闭合首尾同色同宽。例：沿线笔压 星 0 布点@12 0,2,#1554AA 0.4,18,#FF5500 1,2,#1554AA。另可明确指定「沿线笔压 星 0 压感透明 60」，形状编号从0起，强度整数0–100，仅重调留有笔压的基准点，不改笔宽或笔锋帧。或明确指定「沿线笔压 星 0 压感变色 45 -20 10」，整数 H(-180…180°) S V(各-100…100百分点)，满压偏移，0 0 0 恢复原色。仅限 inspect_ink 第1页 pressure_drift_count>0 的原色点，写后按回执核对，不动透明度。也可用「0 压感变色 主色 #FF8800」保留原偏移换主色，或「0 压感变色 满压色 #FF8800」按目标反算整数 HSV，回读 pressure_full_rgb 为实际近似满压色。")
        case .stamp:
            let edges = VectorBrush.ImageStamp.edges.map(String.init).joined(separator:"/")
            return ("图像印章","星 纹理 alpha 24 #3564AA 60,80 130,80","嵌入PNG层 模式 长边[,角度,间距] 色值 1–32个路径点x,y[,压力]。模式alpha/dark旧8×8；加 \(edges) 后缀保比例、256级，如 alpha64。color 加相同后缀须写原色而非色值。长边1–256，角度±360，间距0.25–4，压力0–1全填或不填。例：图像印章 星 纹理 color32 96,15,1.5 原色 60,80,1")
        case .paint: return ("多区上色","星 recolor 0 70,70,#2196F3 135,85,#FFE045","模式recolor或vector或visible或linked 补缝0–16 2–16个局部x,y,#RRGGBB。重着色和联动时补缝为0。linked在同一贯穿线两侧各取一点：直线贯穿凸曲线或简单多边形，或单段单调贝塞尔贯穿凸多边形。")
        case .seam: return ("融合包络","星 1 0,2 12,14 24,3","形状编号 2–32组帧号,融合半径1–128。仅已配置的液态运算，按帧递增。")
        case .alphaRig: return ("轮廓建骨","纹理 布偶 96","角色名前缀 透明度门限1–254。从未绑定的独立PNG估算双足骨架，保留透明留白的位置与比例。")
        case .pins: return ("叠加针场","星 布 120 60,65 140,65 60,105 140,105","针名前缀 半径8–2048 1–16个静止坐标x,y。按序命名，保留原蒙皮。")
        case .blend: return ("双源牵引","手尖 左标 右标 0 24 0 1","来源骨A 来源骨B 首帧 末帧 起始B权重 终止B权重。按原姿态的世界骨头位置混合，写长链目标，最多121帧。")
        case .parent: return ("换父序列","道具 4,左手 16,右手 30,-","2–16组帧号,父骨名。减号表示切回根，每次保持世界姿势。")
        case .cage: return ("网格多钉","星 2 2 12 3,2,1 4,5,-1 5,2,1","列数 行数 帧号 2–32组顶点编号,横偏移,纵偏移。同帧写多点。")
        case .effect: return ("骨骼效果驱动","星 手腕 blur 0 24 0 90 0 12","骨名 blur或glow或outline或shadow 首帧 末帧 角度下界 角度上界 最小半径 最大半径。世界角度以度计，钳位后烘焙，最多121帧。")
        case .matte: return ("分发蒙版","月 星,云 0.8 normal","目标图层名列表 不透明度0–1 normal或invert或fill，可在末尾加外扩一像素或expand。以目标参数target指定的源图层追加蒙版，保留旧栈。")
        case .ramp: return ("分段变速","星 0,0 12,18 36,36","3–16组源帧,目标帧。首末不动，分段映射六条变换与透明度轨的键时间。")
        case .orbit: return ("立体运镜","camera 0,0,0,0,60,10 24,25,5,3,50,6","2–16组帧号,水平环绕,垂直环绕,滚转,视角,焦距米。启用三维镜头并按屈光度逐帧移焦，跨度≤600帧。")
        case .stagger: return ("专用层错帧","提示 提示二,提示三 0 12 8","其余层名列表 首帧 每层帧数 错开帧数。支持注记、骨架、无配对声轨的视频和三维层，范围末端不含。")
        case .ensemble: return ("合演模板","剧组 robot,90,205,0.26,#4795B4 cat,255,205,0.26,#D88952","2–4个角色，每个写预设(blob或cat或robot),根X,根Y,缩放,主体色。添加独立骨架和本机合成排练。")
        case .reuse: return ("同源登记","media 1 2 3","按检查来源冲突中的媒体编号，第一项为已登记来源，后接 1–32 个未登记同内容副本。只补跨机名称标识，不替换素材或传递文件权限。")
        case .plates: return ("分稿组合","夜景 1 1,3","目标为新组合名。参数依次为 PSD 批次与源层编号列表，从 1 起。仅隔离该批次，保留其他层的显隐。")
        case .balance: return ("表演混合","timeline 1,0.8 2,0.4","2–16组动作实例序号,强度0–1。序号从1开始，保留原静音状态与源动作。")
        case .notes: return ("区间审片","timeline 0 24 6 核对口型","首帧 末帧 间隔帧 审片文字。最多64个本机定帧标记。")
        }
    }
    var title:String { info.title }
    var example:String { title + " " + info.example }
    var spec:String { "target = first argument (exact name), text = remaining space-separated arguments. " + info.fields + " Example: " + example }
    var requiredNumbers:[ActionSpec.CodingKeys] { [] }
    func missing(in p:Project) -> String? {
        guard let id = prerequisite(in:p) else { return nil }
        return ["needs_vector_switch":"需要本地普通切换组和直接矢量子画稿。","needs_particle_pair":"需要独立曲线和普通矢量素材。","needs_particle_bank":"请先建立曲线粒子组。",
                "needs_leaf_pair":"先登记同内容的一个副本，其他副本需要保留相同内容指纹且无名称登记。","needs_plates":"请先导入有独立来源记录的分层 PSD。",
                "needs_ik_chain":"请先为末端骨设置长链 IK。","needs_bones":"至少需要两根骨骼。",
                "needs_driver_and_art":"缺少驱动骨或可写效果的画稿。","needs_source_and_targets":"需要一个源和至少两个目标层。",
                "needs_transform_keys":"请先写入图层变换键。","needs_image_and_vector":"需要嵌入 PNG 和矢量目标层。",
                "needs_unbound_image":"需要未绑定的透明 PNG。","needs_art":"需要矢量层或图片层。",
                "needs_vector":"请先建立非空矢量层。","needs_timed_lanes":"至少需要两条有时间段的专用层。",
                "needs_performances":"至少需要两个本机动作实例。","needs_longer_shot":"请延长镜头后再排练。"][id] ?? id
    }
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool {
        [.switchMorph,.bend,.parent,.ramp,.seam,.paint,.reuse,.plates].contains(self)
        || (self == .ink && (a.text.contains("压感透明") || a.text.contains("压感变色")))
    }
    static func command(_ prompt:String) -> ActionSpec? {
        let parts = prompt.split(separator:" ",maxSplits:2).map(String.init)
        guard parts.count == 3, let op = allCases.first(where:{ $0.title == parts[0] }) else { return nil }
        var a = ActionSpec()
        a.preset = op.rawValue; a.target = parts[1]; a.text = parts[2]
        return op.valid(a) ? a : nil
    }
    func prerequisite(in p:Project) -> String? {
        switch self {
        case .switchMorph:
            return p.layers.contains { $0.switchChildInterpolation == true || VectorSwitchInterpolation.available($0,in:p) } ? nil : "needs_vector_switch"
        case .rail: return p.layers.lazy.filter { $0.kind == .vector && $0.parentID == nil }.prefix(2).count == 2 ? nil : "needs_particle_pair"
        case .railEdit: return p.layers.contains { $0.kind == .group && $0.tags.contains(CurveParticles.groupTag) } ? nil : "needs_particle_bank"
        case .reuse: return StudioSourceAudit.pairs(in:p).isEmpty ? "needs_leaf_pair" : nil
        case .plates: return p.layers.contains(where:StudioSourceAudit.selectable) ? nil : "needs_plates"
        case .ensemble: return p.duration >= 0.25 ? nil : "needs_longer_shot"
        case .orbit,.notes: return nil
        case .stagger: return p.layers.filter { $0.stageLane?.span != nil }.count >= 2 ? nil : "needs_timed_lanes"
        case .balance: return p.actionInstanceList.count >= 2 ? nil : "needs_performances"
        case .blend: return p.bones.contains(where:{ $0.ikChain != nil }) ? nil : "needs_ik_chain"
        case .parent: return p.bones.count > 1 ? nil : "needs_bones"
        case .effect: return !p.bones.isEmpty && p.layers.contains(where:p.mayKeyEffect) ? nil : "needs_driver_and_art"
        case .matte: return p.layers.count >= 3 ? nil : "needs_source_and_targets"
        case .ramp: return p.layers.contains(where:{ !$0.anim.isEmpty }) ? nil : "needs_transform_keys"
        case .stamp: return p.layers.contains(where:{ $0.kind == .image && $0.assetID != nil }) &&
            p.layers.contains(where:{ $0.kind == .vector }) ? nil : "needs_image_and_vector"
        case .alphaRig: return p.layers.contains(where:{ $0.kind == .image && $0.boundBoneIDs.isEmpty && $0.assetID != nil }) ? nil : "needs_unbound_image"
        case .pins,.cage: return p.layers.contains(where:{ $0.kind == .image || $0.kind == .vector }) ? nil : "needs_art"
        default: return p.layers.contains(where:{ $0.kind == .vector && $0.art?.isEmpty == false }) ? nil : "needs_vector"
        }
    }
    enum Problem:LocalizedError {
        case format, missing, bound, conflict
        var errorDescription:String? {
            switch self {
            case .format: return "请核对数字、编号、名称和参数顺序。"
            case .missing: return "没有找到唯一的目标图层、骨骼或控制器。"
            case .bound: return "目标由引用或其他动画控制，不能直接改写。"
            case .conflict: return "时间、选区或关键帧有冲突，未写入更改。"
            }
        }
    }
    private struct StampInput {
        let source:String
        let channel:VectorBrush.ImageStamp.Channel
        let edge:Int?
        var recipe:VectorBrush.Recipe
        let points:[Vec2]
        let forces:[Double]
    }

    private enum Operation {
        case switchMorph(Bool)
        case rail([String],CurveParticles.Recipe)
        case bend(Int,Bool,Double,Int)
        case ink(Int,[Double],[String])
        case pressureOpacity(Int,Int)
        case pressureDrift(Int,InkStop.Drift)
        case pressureSwatch(Int,InkStop.Swatch)
        case profile(Int,Int?,[ContourTools.Knot])
        case stamp(StampInput)
        case paint(VectorBucket.Mode,Double,[(Vec2,String)])
        case seam(Int,[(Int,Double)])
        case pins(String,Double,[Vec2])
        case alphaRig(String,Int)
        case blend(String,String,Int,Int,Double,Double)
        case parent([(Int,String)])
        case cage(Int,Int,Int,[(Int,Vec2)])
        case effect(String,LayerEffects.Slot,Int,Int,Double,Double,Double,Double)
        case matte([String],Double,String,Bool)
        case ramp([(Int,Int)])
        case orbit([(Int,[Double])])
        case notes(Int,Int,Int,String)
        case stagger([String],Int,Int,Int)
        case ensemble([CharacterSpec])
        case reuse([Int])
        case plates(Int,[Int])
        case balance([(Int,Double)])
    }
    private func decode(_ a:ActionSpec) throws -> Operation {
        var clean = ActionSpec()
        clean.preset = rawValue; clean.target = a.target; clean.text = a.text
        guard clean == a, StudioSuite.validName(a.target), !a.target.contains(" "), (1...1500).contains(a.text.utf8.count),
              !a.text.unicodeScalars.contains(where:{ $0.properties.isBidiControl || $0.properties.generalCategory == .control }),
              !a.text.contains("://"), !a.text.contains(";"), !a.text.contains("；") else { throw Problem.format }
        let w = a.text.components(separatedBy:" ")
        guard !w.contains("") else { throw Problem.format }
        func need(_ ok:Bool) throws { if !ok { throw Problem.format } }
        func num(_ raw:String,_ range:ClosedRange<Double> = -100_000...100_000) throws -> Double {
            guard let d = Double(raw), d.isFinite, range.contains(d) else { throw Problem.format }
            return d
        }
        func int(_ raw:String,_ range:ClosedRange<Int> = 0...20_736_000) throws -> Int {
            guard let i = Int(raw), range.contains(i) else { throw Problem.format }
            return i
        }
        func csv(_ s:String,_ count:Int) throws -> [String] {
            let parts = s.components(separatedBy:",")
            try need(parts.count == count)
            return parts
        }
        func point(_ s:String) throws -> Vec2 {
            let pair = try csv(s,2)
            return try Vec2(num(pair[0]),num(pair[1]))
        }
        func color(_ text:String) throws -> String {
            try need(VectorBrush.colorIsValid(text))
            return text
        }
        func ordered(_ frames:[Int]) throws {
            try need(zip(frames,frames.dropFirst()).allSatisfy { $0 < $1 })
        }
        func window() throws -> (Int,Int) {
            let f = try int(w[2]), l = try int(w[3])
            try need(f < l && l-f <= 120)
            return (f,l)
        }
        switch self {
        case .switchMorph:
            try need(w.count == 1 && ["开启","关闭","on","off"].contains(w[0]))
            return .switchMorph(w[0] == "开启" || w[0] == "on")
        case .rail,.railEdit:
            let skip = self == .rail ? 1 : 0
            try need(w.count == skip+5 || w.count == skip+6 || w.count == skip+7)
            var names = [String]()
            if skip > 0 {
                names = w[0].components(separatedBy:",")
                try need((1...8).contains(names.count) && Set(names).count == names.count &&
                         names.allSatisfy { StudioSuite.validName($0) && $0 != a.target })
            }
            let args = Array(w.dropFirst(skip))
            try need(["顺序","随机","ordered","random"].contains(args[1]) &&
                     ["随向","固定","tangent","fixed"].contains(args[4]))
            var recipe = CurveParticles.Recipe(total:try int(args[0],max(1,names.count)...160),
                ordered:["顺序","ordered"].contains(args[1]),shift:try int(args[2],-432_000...432_000),
                interval:try int(args[3],1...Int(Int32.max)),tangent:["随向","tangent"].contains(args[4]))
            if args.count > 5 { recipe.seed = try int(args[5],0...Int(Int32.max)) }
            if args.count > 6 {
                let v = try csv(args[6],6)
                recipe.velocity = try Vec2(num(v[0]),num(v[1]))
                recipe.gravity = try Vec2(num(v[2]),num(v[3]))
                recipe.spin = try num(v[4])
                recipe.lifetime = try int(v[5],0...432_000)
            }
            try need(recipe.valid)
            return .rail(names,recipe)
        case .bend:
            try need(w.count == 4 && ["横","纵"].contains(w[1]))
            let angle = try num(w[2],-300...300)
            try need(abs(angle) >= 0.001)
            return try .bend(int(w[0],0...16383),w[1] == "纵",angle,int(w[3],2...32))
        case .ink:
            if let request = a.pressureInkRequest, let slot = request.shape {
                if let percent = request.percent { return .pressureOpacity(slot,percent) }
                if let drift = request.drift { return .pressureDrift(slot,drift) }
                if let choice = request.swatch { return .pressureSwatch(slot,choice) }
            }
            if (4...34).contains(w.count), w[1] == "布点" || w[1].hasPrefix("布点@") {
                let frame:Int? = w[1] == "布点" ? nil : try int(String(w[1].dropFirst(3)))
                let knots:[ContourTools.Knot] = try w.dropFirst(2).map {
                    let v = try csv($0,3)
                    return try ContourTools.Knot(position:num(v[0],0...1),width:num(v[1],0...512),color:v[2])
                }
                try need(ContourTools.Knot.valid(knots))
                return try .profile(int(w[0],0...16383),frame,knots)
            }
            try need(w.count == 4)
            let widths = try w[1].components(separatedBy:",").map { try num($0,0...512) }
            try need((2...32).contains(widths.count))
            return try .ink(int(w[0],0...16383),widths,[color(w[2]),color(w[3])])
        case .stamp:
            try need((5...36).contains(w.count) && StudioSuite.validName(w[0]))
            guard let channel = VectorBrush.ImageStamp.Channel.allCases.first(where:{ w[1].hasPrefix($0.rawValue) })
            else { throw Problem.format }
            let edge = VectorBrush.ImageStamp.edges.first { w[1] == channel.rawValue + String($0) }
            try need(edge != nil || (channel != .color && w[1] == channel.rawValue))
            var recipe = VectorBrush.Recipe()
            recipe.tip = .stamp
            if channel == .color { try need(w[3] == "原色") }
            else { recipe.color = try color(w[3]) }
            let size = w[2].components(separatedBy:",")
            try need(size.count == 1 || size.count == 3)
            recipe.width = try num(size[0],1...256)
            if size.count == 3 {
                recipe.angle = try num(size[1],-360...360)
                recipe.spacing = try num(size[2],0.25...4)
            }
            let pressured = w[4].components(separatedBy:",").count == 3
            var points = [Vec2](), forces = [Double]()
            for word in w.dropFirst(4) {
                let v = try csv(word,pressured ? 3 : 2)
                points.append(try Vec2(num(v[0]),num(v[1])))
                if pressured { forces.append(try num(v[2],0...1)) }
            }
            return .stamp(StampInput(source:w[0],channel:channel,edge:edge,recipe:recipe,points:points,forces:forces))
        case .paint:
            try need((4...18).contains(w.count) && ["vector","visible","recolor","linked"].contains(w[0]))
            guard let mode = VectorBucket.Mode(rawValue:w[0]) else { throw Problem.format }
            let gap = try num(w[1],0...16)
            try need((mode.takesGap || gap == 0) && (mode != .linked || w.count == 4))
            let seeds:[(Vec2,String)] = try w.dropFirst(2).map {
                let v = try csv($0,3)
                return try (Vec2(num(v[0]),num(v[1])),color(v[2]))
            }
            return .paint(mode,gap,seeds)
        case .seam:
            try need((3...33).contains(w.count))
            let keys:[(Int,Double)] = try w.dropFirst().map {
                let v = try csv($0,2)
                return try (int(v[0]),num(v[1],1...128))
            }
            try ordered(keys.map { $0.0 })
            return try .seam(int(w[0],0...16383),keys)
        case .alphaRig:
            try need(w.count == 2 && StudioSuite.validName(w[0]) && w[0].count <= 22)
            return try .alphaRig(w[0],int(w[1],1...254))
        case .pins:
            try need((3...(Layer.maxOverlayPins+2)).contains(w.count) && StudioSuite.validName(w[0]) && w[0].count <= 36)
            let pts = try w.dropFirst(2).map(point)
            try need(Set(pts).count == pts.count)
            return try .pins(w[0],num(w[1],8...2048),pts)
        case .blend:
            try need(w.count == 6 && StudioSuite.validName(w[0]) && StudioSuite.validName(w[1]) && w[0] != w[1])
            let (f,l) = try window()
            return try .blend(w[0],w[1],f,l,num(w[4],0...1),num(w[5],0...1))
        case .parent:
            try need((2...16).contains(w.count))
            let cuts:[(Int,String)] = try w.map {
                let v = try csv($0,2)
                try need(v[1] == "-" || StudioSuite.validName(v[1]))
                return try (int(v[0]),v[1])
            }
            try ordered(cuts.map { $0.0 })
            return .parent(cuts)
        case .cage:
            try need((5...35).contains(w.count))
            let offsets:[(Int,Vec2)] = try w.dropFirst(3).map {
                let v = try csv($0,3)
                return try (int(v[0],0...4095),Vec2(num(v[1]),num(v[2])))
            }
            try need(Set(offsets.map { $0.0 }).count == offsets.count)
            return try .cage(int(w[0],1...16),int(w[1],1...16),int(w[2]),offsets)
        case .effect:
            try need(w.count == 8 && StudioSuite.validName(w[0]))
            guard let slot = LayerEffects.Slot(rawValue:w[1]) else { throw Problem.format }
            let (f,l) = try window()
            let lo = try num(w[4],-180...180), hi = try num(w[5],-180...180)
            try need(lo < hi)
            let r = (slot == .glow || slot == .outline ? 0.1 : 0)...slot.limit
            return try .effect(w[0],slot,f,l,lo,hi,num(w[6],r),num(w[7],r))
        case .matte:
            try need((w.count == 3 || (w.count == 4 && ["expand","外扩一像素"].contains(w[3]))) &&
                     ["normal","invert","fill"].contains(w[2]))
            let names = w[0].components(separatedBy:",")
            try need((2...16).contains(names.count) && names.allSatisfy(StudioSuite.validName) &&
                     !names.contains(a.target) && Set(names).count == names.count)
            return try .matte(names,num(w[1],0...1),w[2],w.count == 4)
        case .ramp:
            try need((3...16).contains(w.count))
            let knots:[(Int,Int)] = try w.map {
                let v = try csv($0,2)
                return try (int(v[0]),int(v[1]))
            }
            try ordered(knots.map { $0.0 }); try ordered(knots.map { $0.1 })
            try need(knots[0].0 == knots[0].1 && knots[w.count-1].0 == knots[w.count-1].1)
            return .ramp(knots)
        case .orbit:
            try need(a.target == "camera" && (2...16).contains(w.count))
            let keys:[(Int,[Double])] = try w.map {
                let v = try csv($0,6)
                let data = try [num(v[1],-70...70),num(v[2],-55...55),num(v[3],-720...720),
                                num(v[4],15...125),num(v[5],2...100)]
                return try (int(v[0]),data)
            }
            try ordered(keys.map { $0.0 })
            try need(keys[w.count-1].0 - keys[0].0 <= 600)
            return .orbit(keys)
        case .stagger:
            try need(w.count == 4)
            let names = [a.target] + w[0].components(separatedBy:",")
            try need((2...16).contains(names.count) && names.allSatisfy(StudioSuite.validName) && Set(names).count == names.count)
            return try .stagger(names,int(w[1]),int(w[2],1...20_736_000),int(w[3]))
        case .ensemble:
            try need((2...4).contains(w.count) && a.target.count <= 24)
            let actors:[CharacterSpec] = try w.enumerated().map { index,word in
                let row = try csv(word,5)
                guard let preset = CharacterSpec.Preset(rawValue:row[0]) else { throw Problem.format }
                return try CharacterSpec(preset:preset,name:a.target+String(index+1),bodyHex:color(row[4]),
                                         scale:num(row[3],0.1...4),position:Vec2(num(row[1]),num(row[2])))
            }
            return .ensemble(actors)
        case .balance:
            try need(a.target == "timeline" && (2...16).contains(w.count))
            let pairs:[(Int,Double)] = try w.map {
                let pair = try csv($0,2)
                return try (int(pair[0],1...256)-1,num(pair[1],0...1))
            }
            try need(Set(pairs.map { $0.0 }).count == pairs.count)
            return .balance(pairs)
        case .reuse:
            try need(a.target == "media" && (2...33).contains(w.count))
            let slots = try w.map { try int($0,1...32768) }
            try need(Set(slots).count == slots.count)
            return .reuse(slots)
        case .plates:
            try need(w.count == 2 && LayerComp.cleanName(a.target) == a.target)
            let rows = try w[1].components(separatedBy:",").map { try int($0,1...32768) }
            try need((1...64).contains(rows.count) && Set(rows).count == rows.count)
            return try .plates(int(w[0],1...32768),rows)
        case .notes:
            try need(a.target == "timeline" && w.count >= 4)
            let f = try int(w[0]), l = try int(w[1]), step = try int(w[2],1...20_736_000)
            try need(f < l && step <= l-f && (l-f)/step < 64)
            return try .notes(f,l,step,ReviewDraftNote.clean(w.dropFirst(3).joined(separator:" ")))
        }
    }
    func valid(_ a:ActionSpec) -> Bool { (try? decode(a)) != nil }
    func previewTime(_ a:ActionSpec,in p:Project) -> Double? {
        guard let op = try? decode(a) else { return nil }
        let frame:Int
        switch op {
        case .switchMorph:
            guard let target = StudioActions.exactLayer(a.target,in:p) else { return nil }
            let track = target.anim.switchIndex
            var time = 0.0, value = track.defaultValue
            for key in track.keys.prefix(128) {
                if key.value != value && key.time > time && key.time <= p.duration { return (time + key.time) / 2 }
                time = key.time; value = key.value
            }
            return nil
        case .profile(_,let value,_):
            guard let value else { return nil }
            frame = value
        case .seam(_,let v): frame = v[v.count/2].0
        case .parent(let v): frame = v[v.count/2].0
        case .blend(_,_,let f,let l,_,_),.effect(_,_,let f,let l,_,_,_,_): frame = (f+l)/2
        case .cage(_,_,let n,_): frame = n
        case .ramp(let v): frame = v[v.count/2].1
        case .orbit(let v): frame = (v[0].0 + v[v.count-1].0)/2
        case .notes(let f,_,_ ,_): frame = f
        case .stagger(_,let f,_,let gap): frame = f+gap
        default: return nil
        }
        return min(p.duration,p.frameClock.seconds(frame))
    }
    func detail(_ a:ActionSpec,result:String) -> String { result + "\n" + a.target + " · " + a.text }

    func apply(_ a:ActionSpec,at t:Double,in p:inout Project) -> (end:Double,status:String) {
        let src = p
        var draft = src
        let clock = src.frameClock
        func layer(_ name:String) throws -> Layer {
            guard let l = StudioActions.exactLayer(name,in:src) else { throw Problem.missing }
            guard !l.tags.contains(where:{ $0.hasPrefix("animuse:linked:") }),
                  !src.linkedSceneList.contains(where:{ $0.groupID == l.id || $0.layers.values.contains(l.id) }),
                  src.layer(l.parentID)?.meshStage == nil, l.jointPatch == nil else { throw Problem.bound }
            return l
        }
        func bone(_ name:String) throws -> Bone {
            guard let b = StudioActions.exactBone(name,in:src) else { throw Problem.missing }
            return b
        }
        func time(_ frame:Int) throws -> Double {
            guard let total = clock.count(seconds:src.duration), frame >= 0, frame < total else { throw Problem.conflict }
            return clock.seconds(frame)
        }
        do {
            guard t.isFinite, t >= 0, t <= src.duration, prerequisite(in:src) == nil else { throw Problem.missing }
            let report:String
            switch try decode(a) {
            case .switchMorph(let enabled):
                let target = try layer(a.target)
                try VectorSwitchInterpolation.set(target.id,enabled:enabled,in:&draft)
                report = enabled ? "已启用兼容矢量子画稿的轮廓补间；原子层和切换键未改变" :
                    "已恢复逐帧保持；原子层和切换键未改变"
            case let .rail(names,recipe):
                let target = try layer(a.target)
                let title:String
                if self == .rail {
                    let ids = try names.map { try layer($0).id }
                    title = try CurveParticles.create(guide:target.id,artwork:ids,recipe:recipe,in:&draft)
                } else {
                    try CurveParticles.update(group:target.id,recipe:recipe,in:&draft)
                    title = target.name
                }
                let order = recipe.ordered ? "按图层顺序" : "随机种子 \(recipe.seed)"
                let note = self == .rail ? "。独立复制引导与素材轨，原图层显隐不变" : ""
                report = "\(title) · \(recipe.total) 个粒子 · \(order) · 每粒错开 \(recipe.shift) 帧 · 每 \(recipe.interval) 帧更新" + note
            case let .bend(index,vertical,angle,n):
                let added = try PointGroupEdit.bendLines(layer(a.target).id,shape:index,vertical:vertical,
                                                        degrees:angle,divisions:n,in:&draft)
                report = "新增 \(added) 个可编辑节点"
            case let .ink(index,widths,colors):
                let n = try ContourTools.pressure(layer(a.target).id,shape:index,widths:widths,colors:colors,in:&draft)
                report = "写入 \(n) 个宽度和颜色节点"
            case let .pressureOpacity(index,percent):
                let target = try layer(a.target)
                guard let i = draft.layerIndex(target.id), let art = target.art,
                      art.shapes.indices.contains(index),
                      let before = art.shapes[index].ink?.pressureSummary else { throw InkError.missing }
                try draft.layers[i].setPressureOpacity(shape:index,strength:percent)
                guard let after = draft.layers[i].art?.shapes[index].ink?.pressureSummary,
                      after.strength == percent, after.count == before.count else { throw Problem.conflict }
                report = "形状 \(index) · 原 \(before.detail) → \(after.detail) · 保留笔宽、手调透明度和笔锋帧"
            case let .pressureDrift(index,drift):
                let target = try layer(a.target)
                guard let i = draft.layerIndex(target.id), let art = target.art,
                      art.shapes.indices.contains(index),
                      let before = art.shapes[index].ink?.driftSummary else { throw InkError.missing }
                try draft.layers[i].setPressureDrift(shape:index,drift:drift)
                guard let after = draft.layers[i].art?.shapes[index].ink?.driftSummary,
                      after.drift == drift, after.count == before.count else { throw Problem.conflict }
                report = "形状 \(index) · 原 \(before.detail) → \(after.detail) · 不改透明度、手调点、笔宽和笔锋帧"
            case let .pressureSwatch(index,choice):
                let target = try layer(a.target)
                guard let i = draft.layerIndex(target.id), let art = target.art,
                      art.shapes.indices.contains(index),
                      let before = art.shapes[index].ink?.driftSummary else { throw InkError.missing }
                try draft.layers[i].setPressureSwatch(shape:index,choice:choice)
                guard let after = draft.layers[i].art?.shapes[index].ink?.driftSummary,
                      after.count == before.count else { throw Problem.conflict }
                report = "形状 \(index) · 主色 \(before.originalRGB) → \(after.originalRGB) · 满压近似色 \(before.fullRGB) → \(after.fullRGB) · \(after.detail) · 不改透明度、手调点、笔宽和笔锋帧"
            case let .profile(index,frame,knots):
                let result = try ContourTools.pressureKnots(layer(a.target).id,shape:index,knots:knots,
                                                             time:frame.map(time),in:&draft)
                let target = frame.map { "第 \($0) 帧" } ?? "基准"
                report = "\(target)笔锋 \(result.anchors) 点 · 沿线新增 \(result.added) 个可编辑锚点"
            case let .stamp(input):
                let dest = try layer(a.target), bitmap = try layer(input.source)
                guard bitmap.kind == .image, bitmap.assetID != nil, dest.kind == .vector else { throw Problem.missing }
                let raster = try MeshStage.Surface.snapshot(bitmap.id,in:src)
                var recipe = input.recipe
                if let edge = input.edge {
                    let stamp = try VectorBrush.ImageStamp(raster,channel:input.channel,edge:edge)
                    recipe.imageStamp = stamp
                    report = "从 \(input.source) 采样 \(stamp.columns)×\(stamp.rows) \(input.channel.title)印章"
                } else {
                    recipe.texture = try ContourTools.texture(raster,dark:input.channel == .dark)
                    report = "从 \(input.source) 采样 8×8 印章"
                }
                try recipe.apply(layerID:dest.id,points:input.points,pressure:input.forces,time:t,in:&draft)
            case let .paint(mode,gap,seeds):
                let id = try layer(a.target).id
                var seen = Set<Int>()
                for (v,hex) in seeds {
                    if mode == .recolor {
                        let hit = try VectorBucket.sample(layerID:id,seed:v,time:t,in:src)
                        guard seen.insert(hit.index).inserted else { throw Problem.conflict }
                    }
                    try VectorBucket.apply(layerID:id,seed:v,gap:gap,color:hex,mode:mode,time:t,in:&draft)
                }
                report = "\(seeds.count) 处 · \(mode.title)"
            case let .seam(index,keys):
                let l = try layer(a.target)
                guard let i = src.layerIndex(l.id), l.art?.shapes.indices.contains(index) == true else { throw Problem.missing }
                for (f,r) in keys {
                    try draft.layers[i].keyLiquidRadius(at:index,radius:r,time:time(f),easing:.easeInOut)
                }
                report = "融合半径 \(keys.count) 键"
            case let .alphaRig(prefix,cut):
                var art = try layer(a.target)
                guard art.kind == .image, art.isStaticRigBitmap(in:src), art.parentID == nil, art.anim.isEmpty,
                      art.boundBoneIDs.isEmpty, art.weightOverrides == nil, !art.hasCurvers, art.stageLane == nil,
                      !src.layers.contains(where:{ $0.maskStencils.contains(where:{ $0.source == art.id }) })
                else { throw Problem.bound }
                let img = try MeshStage.Surface.snapshot(art.id,in:src)
                guard img.width > 3, img.height > 3, img.width <= 8192, img.height <= 8192,
                      img.width*img.height <= 16_777_216 else { throw Problem.format }
                var mask = ImageMask.fromRGBA([UInt8](img.rgba),width:img.width,height:img.height).downsampled()
                mask.alpha = mask.alpha.map { Int($0) >= cut ? 255 : 0 }
                guard mask.alpha.contains(0), let plan = MaskAnalyzer.analyze(mask) else { throw Problem.missing }
                let rect = art.bounds
                let sx = rect.width / Double(mask.width), sy = rect.height / Double(mask.height)
                // Give the estimator the occupied rectangle, never stretch the
                // opaque silhouette to the entire transparent image bounds.
                art.bounds = Rect(minX:rect.minX+plan.bounds.minX*sx,minY:rect.minY+plan.bounds.minY*sy,
                                  maxX:rect.minX+plan.bounds.maxX*sx,maxY:rect.minY+plan.bounds.maxY*sy)
                let start = draft.bones.count
                let n = MaskAnalyzer.rig(plan,layer:art,into:&draft)
                guard draft.bones.count <= 512 else { throw Problem.conflict }
                var names = Set(src.bones.map(\.name))
                for i in start..<draft.bones.count {
                    let new = prefix+"_"+draft.bones[i].name
                    guard names.insert(new).inserted else { throw Problem.conflict }
                    draft.bones[i].name = new
                }
                report = "\(n) 根骨，识别到 \(plan.limbs.count) 个肢体分支。请核对遮挡和权重"
            case let .pins(prefix,radius,pts):
                let l = try layer(a.target)
                guard l.overlayPins.count + pts.count <= Layer.maxOverlayPins else { throw Problem.conflict }
                for (i,v) in pts.enumerated() {
                    let name = prefix + String(i+1)
                    try LocalRigTools.apply(.pin(layer:l.id,name:name,center:v,radius:radius),in:&draft,overlay:true)
                }
                report = "新增 \(prefix)1 至 \(prefix)\(pts.count)，原蒙皮保留"
            case let .blend(one,two,f,l,start,end):
                let tip = try bone(a.target), left = try bone(one), right = try bone(two)
                let handles = tip.ikHandles
                guard tip.ikChain != nil, !handles.contains(left.id), !handles.contains(right.id),
                      left.id != tip.id, right.id != tip.id else { throw Problem.bound }
                let frames = try PhysicsKeys.window(f,l,in:src)
                for n in frames {
                    guard !Task.isCancelled else { throw CancellationError() }
                    let s = clock.seconds(n)
                    guard let id = tip.ikHandle(at:s), let dest = src.bone(id),
                          dest.anim.x.key(at:s,tolerance:1e-8) == nil,
                          dest.anim.y.key(at:s,tolerance:1e-8) == nil else { throw Problem.conflict }
                    let pose = Pose(project:src,time:s)
                    guard !pose.inactiveBoneIDs.contains(left.id), !pose.inactiveBoneIDs.contains(right.id) else { throw Problem.bound }
                    let weight = start+(end-start)*Double(n-f)/Double(l-f)
                    let point = pose.boneHead(left).lerp(pose.boneHead(right),weight)
                    try IK.keyChain(tipID:tip.id,at:s,position:point,influence:nil,in:&draft)
                }
                report = "世界坐标牵引 \(frames.count) 帧，原有 IK 强度不变"
            case .parent(let cuts):
                let child = try bone(a.target)
                for (n,name) in cuts {
                    let s = try time(n)
                    guard child.parentCuts?.contains(where:{ abs($0.time-s) < 1e-8 }) != true else { throw Problem.conflict }
                    let parent:UUID? = name == "-" ? nil : try bone(name).id
                    try IK.parentCut(boneID:child.id,parentID:parent,at:s,in:&draft)
                }
                report = "保姿切换 \(cuts.count) 次"
            case let .cage(c,r,n,edits):
                let art = try layer(a.target), s = try time(n)
                var mesh = try art.warpCage ?? WarpCage(bounds:art.bounds,columns:c,rows:r)
                guard mesh.columns == c, mesh.rows == r, var key = mesh.sample(at:s),
                      key.controls.count == mesh.rest.count else { throw Problem.conflict }
                for (i,delta) in edits {
                    guard mesh.rest.indices.contains(i), mesh.bones.indices.contains(i), mesh.bones[i] == nil
                    else { throw Problem.bound }
                    key.controls[i] = mesh.rest[i]+delta
                }
                key.time = s; key.curveWindow = nil
                mesh.put(key)
                try draft.installWarpCage(layerID:art.id,mesh:mesh,at:s)
                report = "第 \(n) 帧 · \(edits.count) 个网格顶点"
            case let .effect(driver,slot,f,l,lo,hi,r0,r1):
                let b = try bone(driver), art = try layer(a.target)
                let frames = try PhysicsKeys.window(f,l,in:src)
                var fx = art.effectSettings
                for n in frames {
                    guard !Task.isCancelled else { throw CancellationError() }
                    let s = clock.seconds(n)
                    guard fx.key(slot,at:s) == nil else { throw Problem.conflict }
                    let pose = Pose(project:src,time:s)
                    guard !pose.inactiveBoneIDs.contains(b.id) else { throw Problem.bound }
                    let deg = pose.boneWorldAngle(b)/Angle.deg2rad
                    let u = max(0,min(1,(deg-lo)/(hi-lo)))
                    var key = art.effectSettings.state(slot,at:s)
                    key.radius = r0+(r1-r0)*u
                    key.enabled = key.radius > 0
                    try fx.put(key)
                }
                try draft.changeLayerEffect(art.id,at:clock.seconds(f)) { $0 = fx }
                report = "\(driver) → \(slot.label) · \(frames.count) 个可编辑键"
            case let .matte(names,opacity,mode,expanded):
                let source = try layer(a.target)
                let entry = MaskStencil(source:source.id,operation:.add,inverted:mode == "invert",
                                        opacity:opacity,excludeStrokes:mode == "fill" ? true : nil,expandPixel:expanded ? true : nil)
                for name in names {
                    let dest = try layer(name)
                    guard !dest.maskStencils.contains(where:{ $0.source == source.id }) else { throw Problem.conflict }
                    try MaskStackEdit.apply(.set(target:dest.id,entries:dest.maskStencils+[entry]),in:&draft)
                }
                report = "追加到 \(names.count) 个目标，保留旧蒙版" + (expanded ? "；外扩一像素" : "")
            case .ramp(let knots):
                let art = try layer(a.target)
                guard let i = src.layerIndex(art.id), art.stageLane == nil, art.pathFollow == nil, art.smartChannels == nil,
                      !src.actionInstanceList.contains(where:{ instance in
                          src.actionList.contains { $0.id == instance.clipID && $0.layers[art.id] != nil }
                      }) else { throw Problem.bound }
                let map:[(Double,Double)] = try knots.map { try (time($0.0),time($0.1)) }
                var count = 0
                let paths:[WritableKeyPath<LayerAnimation,Track>] = [\.x,\.y,\.rotation,\.scaleX,\.scaleY,\.opacity]
                for path in paths {
                    var track = art.anim[keyPath:path]
                    if track.keys.isEmpty { continue }
                    guard track.modifier == nil, !track.isMuted, !track.keys.contains(where:{ $0.motion != nil }) else { throw Problem.bound }
                    for j in track.keys.indices {
                        let old = track.keys[j].time
                        guard old > map[0].0 && old < map[map.count-1].0,
                              let k = map.firstIndex(where:{ $0.0 >= old }) else { continue }
                        let x = map[k-1], y = map[k]
                        let u = (old-x.0)/(y.0-x.0)
                        let new = x.1+u*(y.1-x.1)
                        if abs(new-old) > 1e-9 { count += 1; track.keys[j].time = new }
                    }
                    guard zip(track.keys,track.keys.dropFirst()).allSatisfy({ $1.time-$0.time > 1e-8 }) else { throw Problem.conflict }
                    draft.layers[i].anim[keyPath:path] = track
                }
                guard count > 0 else { throw Problem.conflict }
                report = "重排 \(count) 个键，保留键编号与缓动"
            case .orbit(let knots):
                guard src.camera.smartChannels == nil else { throw Problem.bound }
                let frames = try PhysicsKeys.window(knots[0].0,knots[knots.count-1].0,in:src)
                let channels:[Camera3DEdit.Channel] = [.orbitYaw,.orbitPitch,.roll,.fov]
                let rig = src.camera.multiplane?.camera3D ?? Camera3D()
                var lens = src.camera.multiplane ?? MultiplaneCamera()
                let window = clock.seconds(frames.lowerBound)...clock.seconds(frames.upperBound)
                for track in channels.map({ rig.track($0) })+[lens.focus] {
                    guard !track.isMuted, track.modifier == nil, !track.keys.contains(where:{ window.contains($0.time) })
                    else { throw Problem.conflict }
                }
                lens.enabled = true
                for n in frames {
                    guard let k = knots.indices.dropFirst().first(where:{ knots[$0].0 >= n }) else { throw Problem.conflict }
                    let x = knots[k-1], y = knots[k]
                    let u = Double(n-x.0)/Double(y.0-x.0)
                    let focus = min(100,max(2,1/((1-u)/x.1[4]+u/y.1[4])))
                    IK.setChainKey(focus,at:clock.seconds(n),on:&lens.focus)
                }
                draft.camera.multiplane = lens
                for (n,v) in knots {
                    for (channel,value) in zip(channels,v) {
                        try Camera3DEdit.key(channel,value).apply(to:&draft,at:clock.seconds(n))
                        try Camera3DEdit.easing(channel,.easeInOut).apply(to:&draft,at:clock.seconds(n))
                    }
                }
                report = "三维机位 \(knots.count) 个 · 按屈光度移焦 \(frames.count) 帧"
            case let .stagger(names,first,length,stride):
                for (j,name) in names.enumerated() {
                    let art = try layer(name)
                    guard art.stageLane?.span != nil, art.stageLane?.playback?.window?.sound == nil else { throw Problem.bound }
                    let start = first+j*stride, end = start+length
                    let begin = try time(start)
                    _ = try time(end-1)
                    try StageLanes.apply(.range(layer:art.id,start:begin,end:min(src.duration,clock.seconds(end))),in:&draft)
                }
                report = "\(names.count) 条专用层 · 每层 \(length) 帧 · 起点间隔 \(stride) 帧"
            case let .ensemble(actors):
                var heads = [UUID]()
                for actor in actors {
                    guard (0...src.canvasWidth).contains(actor.position.x), (0...src.canvasHeight).contains(actor.position.y),
                          !draft.bones.contains(where:{ $0.name.hasPrefix(actor.name + "_") }) else { throw Problem.conflict }
                    let first = draft.bones.count, lower = draft.layers.count
                    let order = draft.maxOrder
                    guard abs(Double(order)) < 1_000_000 else { throw Problem.conflict }
                    CharacterFactory.insert(actor,into:&draft)
                    for i in first..<draft.bones.count {
                        if draft.bones[i].tags.contains("head") || draft.bones[i].name == "head" { heads.append(draft.bones[i].id) }
                        draft.bones[i].name = actor.name + "_" + draft.bones[i].name
                    }
                    for i in lower..<draft.layers.count {
                        draft.layers[i].order += order+100
                        draft.layers[i].tags.append("ensemble:" + actor.name)
                    }
                }
                guard heads.count == actors.count, draft.bones.count <= 512 else { throw Problem.bound }
                let total = try LiveCast.demo(in:&draft,start:t,name:a.target,heads:heads)
                report = "\(actors.count) 个角色 · \(total) 个排练键，不采集传感器输入"
            case .balance(let pairs):
                var instances = src.actionInstanceList
                var rows = [String]()
                for (i,gain) in pairs {
                    guard instances.indices.contains(i) else { throw Problem.missing }
                    let item = instances[i]
                    guard src.actionList.contains(where:{ $0.id == item.clipID }) else { throw Problem.bound }
                    instances[i].weight = gain
                    rows.append("\(i+1) \(item.name) \(item.weight) → \(gain)" + (item.muted ? "（已静音）" : ""))
                }
                draft.actionInstances = instances
                report = rows.joined(separator:" · ")
            case let .reuse(slots):
                let source = slots[0]
                let entries = PortableMedia.entries(in:src)
                let allowed = StudioSourceAudit.pairs(in:src)[source] ?? []
                guard slots.dropFirst().allSatisfy({ allowed.contains($0) }),
                      entries.indices.contains(source-1), let leaf = entries[source-1].leaf else { throw Problem.conflict }
                for slot in slots.dropFirst() {
                    try PortableMedia.bindLeaf(leaf,target:entries[slot-1].id,in:&draft)
                }
                report = "来源 #\(source) · 补登 \(slots.count-1) 项，未读取文件或替换像素与声音"
            case let .plates(number,rows):
                let groups = StudioMedia.psdBatches(in:src)
                guard groups.indices.contains(number-1) else { throw Problem.missing }
                let batch = groups[number-1]
                let members = src.layers.filter { $0.psdBinding?.batch == batch }
                let sources = members.compactMap { $0.psdBinding?.sourceIndex }
                guard sources.count == members.count, Set(sources).count == members.count else { throw Problem.conflict }
                let chosen = Set(rows.map { $0-1 })
                let ids = members.filter {
                    StudioSourceAudit.selectable($0) && chosen.contains($0.psdBinding?.sourceIndex ?? -1)
                }.map(\.id)
                guard ids.count == rows.count else { throw Problem.missing }
                let comp = try draft.addLayerComp(name:a.target,isolating:ids)
                guard var list = draft.layerComps, let index = list.firstIndex(where:{ $0.id == comp }) else { throw Problem.missing }
                var eyes = list[index].visibility
                for l in src.layers where l.psdBinding?.batch != batch { eyes[l.id] = l.visible }
                list[index].visibility = eyes
                draft.layerComps = list
                report = "第 \(number) 批 · 选择 \(ids.count) 层，已拟定组合 \(a.target)。其他批次和当前画面保持原样"
            case let .notes(f,l,step,text):
                _ = try time(l)
                let frames = stride(from:f,through:l,by:step)
                for n in frames { try ReviewDraftNote.add(to:&draft,frame:n,text:text) }
                report = "已拟定 \((l-f)/step+1) 条本机标记"
            }
            try ProjectFile.validate(draft)
            guard draft != src else { throw Problem.conflict }
            p = draft
            return (t,title + " · " + report)
        } catch { return (t,"bad " + rawValue + " · " + error.localizedDescription) }
    }
}
