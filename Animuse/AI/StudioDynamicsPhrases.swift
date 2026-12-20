import Foundation

extension StudioDynamics {
    static func matchesVocabulary(_ s: String) -> Bool {
        ["双脚衔接修正","多骨衔接修正","根骨衔接修正","支撑参照修正","道具骨交接","ik步态漂移修正","ik双手握持","ik握持修正","ik锁地修正","布面烘焙","检查布面","骨骼弹性","刚体碰撞","沿径","蒙版堆栈","蒙版权重","蒙版顺序","蒙版胶片","变形网格","网格面","网格边","网格钉","动作循环","姿态镜像",
         "洋葱皮","曲线组","检查取色","微缝原线填色","闭环原线填色","画面描摹","跨层描摹","可见层填色","原线填色","联动填色","固定填色",
         "形状换色","同色替换","裁尾","焊接","切段","vector_trim","vector_bucket"].contains(where:s.contains)
            || allCases.contains { s.contains($0.rawValue) }
    }

    static let examples = """
    检查实时沿径、检查蒙版堆栈、检查变形网格、检查曲线组、检查动作循环、检查洋葱皮、检查取色 线稿 40,30
    实时沿径 星 引导 轨迹 形状0 0到2秒 进度0到1 切线 偏角0 法向4 线性
    调整实时沿径 星 引导 轨迹 形状0 1秒 弯曲 偏角0 法向0
    沿径进度键 星 1秒 0.7 缓出；删除沿径进度键 星 1秒；解除实时沿径 星
    蒙版堆栈 夜景 月,云 添加:正常:1 减去:反相:0.4
    蒙版堆栈 日光 格一,格二 添加:正常:0.5:排除描边 添加:正常:1
    蒙版堆栈 日光 格一 添加:正常:1:排除描边:外扩一像素
    蒙版堆栈 画面 叶组 添加:反相:0.8:组合成
    蒙版权重 远处红幕 折痕 0.24
    蒙版顺序 远处红幕 亮斑 移到 窗框 之前
    蒙版胶片 远处红幕 磨砂胶片 旋转270度 镜像
    蒙版胶片 远处红幕 磨砂胶片 旋转90度 镜像
    蒙版胶片 远处红幕 磨砂胶片 旋转180度 正常
    蒙版胶片偏移 远处红幕 磨砂胶片 X 0.5 Y -0.75
    清除蒙版堆栈 夜景
    变形网格键 飘带 1秒 2x2 点4 偏移2,1 缓入 绑定 手
    变形网格键 飘带 2秒 2x2 点4 偏移0,2 保持 解绑
    重定位网格钉 飘带 点4 51,51；细分网格面 飘带 面0 0.33,0.33；翻转网格边 飘带 2,4
    删除变形网格键 飘带 1秒；解除变形网格 飘带
    曲线组 轻摇 layer:星:x,bone:手:rotation
    曲线组变换 轻摇 0到1秒 平移0.25 倍时1.5 增益1 偏移2
    曲线组吸附整帧 轻摇 0到1秒
    曲线组清理冗余键 轻摇 0到1秒
    曲线组手柄 轻摇 0到1秒 0.2,0.1 0.8,0.9
    曲线组留格 纸船组 6到30帧 每3帧 相位1
    IK锁地修正 左脚 24到72帧 容差2
    IK锁地修正 左脚 其他 右脚,左手 24到72帧 容差2
    IK握持修正 右手 跟随 道具 24到72帧 容差2
    IK双手握持 左手 右手 跟随 道具 接触 -20,0 20,0 24到72帧 容差2
    IK握持修正 左手 其他 右手,伙伴手 跟随 道具 接触 -20,0 20,0 0,10 24到72帧 容差2
    道具骨交接 道具骨 从 左手 到 右手 第48帧 容差2
    根骨衔接修正 髋 10到20帧 接缝15 位移10 速度差120 限移30
    多骨衔接修正 肩 其他 肘,腕 10到20帧 接缝15 角步15 角速差360 限角45
    双脚衔接修正 髋 左脚 左踝 右脚 右踝 10到20帧 接缝15 位移10 速度差120 限移30 锁地0.5
    支撑参照修正 髋 左脚 左脚骨 0到18帧 右脚 右脚骨 6到24帧 地面100 半宽10 容差2 限移30
    曲线组缓动 轻摇 1到1秒 邻键平滑
    曲线组缓动 水青 1到1秒 阶梯错动 4级
    曲线组缓动 水青 1到1秒 取消阶梯错动
    曲线组缓动 水青 1到1秒 自定义弹跳 4次 高度比0.75
    曲线组缓动 水青 1到1秒 自定义弹性 幅度0.25 反向
    曲线组缓动 水青 1到1秒 取消自定义回弹
    曲线组缓动 轻摇 2到2秒 回指循环 0.25到1.25秒
    曲线组缓动 轻摇 1到1秒 自定义噪声 幅度8 频率4 种子73
    曲线组缓动 轻摇 0到1秒 easeOutBack；曲线组赋值 轻摇 1到1秒 12
    曲线组视图 轻摇 0到1秒 分栏 配色0,4；解散曲线组 轻摇
    动作循环 回眸 往返 速度1.5 相位0.25 反向；解除动作循环 回眸
    姿态镜像 胸 1秒 互换 左肩,右肩,左肘,右肘
    单帧姿态镜像 胸 第12帧 互换 左腕,右腕
    单帧姿态镜像 胸 第12帧 根骨X轴 左到右 左腕,右腕
    布面烘焙 红绸 0到47帧
    布面烘焙 红绸 0到47帧 6x4 钉0,6 缝3 定帧12 断5 风0 重力240 外拉380 刚度0.5 阻尼3 地面0
    布面烘焙 红绸 0到47帧 6x4 钉0,6 缝3 应变0.001 断3 风0 重力240 外拉380 刚度0.5 阻尼3 地面0 圆障 石柱
    无描边矩形底布，钉点从左上 0 开始逐行数。断点从下沿数，地面 0 关闭。检查布面
    刚体碰撞 赤球,金球,悬台 0到47帧 风0 重力160 反弹0.8 摩擦0.1 圆:1:90:0 圆:2:-40:0 方:0:0:0
    刚体可在末尾加「滚动」，可动圆体和旋转矩形（转）可附加初始角速度：刚体碰撞 赤球 0到24帧 风0 重力0 反弹1 摩擦0 圆:1:0:0:180 滚动。角速度单位度/秒，正值顺时针。末尾可加「边界仅地面」或「边界开放舞台」；默认四边封闭。布面设置断裂后可在末尾加「逐针2帧」。
    刚体碰撞 推板,球 0到24帧 风0 重力0 反弹0.5 摩擦0 动方:0:0:0 圆:1:0:0
    动方、动圆或动斜只能选一个，使用图层已有整帧线性 XY，保留原轨。不能和杆绳一起使用。
    刚体碰撞 轴,球 0到47帧 风0 重力160 反弹0.2 摩擦0.1 圆:0:0:0 圆:1:90:0 定长杆
    末尾（滚动、边界之后）可加「定长杆」或「限长绳」。只连列表前两层中心，至少一个可动。以起始中心距为固定长度或最大长度，绳可松弛；只烘焙运动，不画杆绳。
    刚体按图层顺序写「圆/方/斜/转:质量:横向初速:纵向初速」，方是原轴对齐矩形，斜是按图层初始角度的定向矩形，例如斜:0:0:0。固定物体写 0:0:0。定向矩形仅平移；转为旋转矩形，配合滚动允许碰撞力矩和角速度；仅根级图层，区间后保持末帧。
    骨骼弹性 跟随 源 主动 全部 0到47帧 错帧2 增益1 质量1 刚度144 阻尼0.6 风0 重力120
    骨骼弹性 跟随 源 主动 平移 0到47帧 错帧2 增益1 质量1 刚度144 阻尼0.6 风0 重力0 阵风 6:12:360 16:20:-180
    阵风「起帧:停帧:叠加风」按项目帧起停，最多八段，按顺序不重叠。局部 X 方向，仅用于平移或全部且刚度大于零。
    骨骼弹性 跟随 源 主动 旋转 0到47帧 错帧-2 增益1 质量1 刚度0 阻尼1 风0 重力0
    洋葱皮着色 过去 #FF703D 0.35；重置洋葱皮着色 过去
    微缝原线填色 线稿 40,30 #825AD9
    联动填色 线稿 40,70 #FBAA32；固定填色 线稿 40,70
    原线填色 线稿 40,30 补缝 2 #825AD9；跨层描摹 线稿 40,30 补缝 2 #825AD9
    画面描摹 线稿 40,30 补缝 2 #825AD9；形状换色 线稿 40,30 #825AD9；同色替换 线稿 40,30 #825AD9
    裁尾 线稿 10,40 容差 3；焊接 线稿 15,40 容差 3；切段 线稿 25,40 容差 3
    """
}

extension StudioPhrases {
    static func dynamicsCommand(_ t: String, name: String) -> ActionSpec? {
        guard StudioDynamics.matchesVocabulary(t.lowercased().filter { !$0.isWhitespace }) else { return nil }
        let n = #"([+-]?[0-9]{1,9}(?:\.[0-9]{1,9})?)"#
        let index = #"([0-9]{1,6})"#
        let pair = n + #"\s*[,，]\s*"# + n
        let target = #"\s+"# + name
        let list = #"\s+([\p{Han}A-Za-z0-9_.·#、,，-]{1,1400})"#
        let at = #"\s+"# + n + "秒"
        let span = #"\s+"# + n + #"秒?\s*(?:到|至)\s*"# + n + "秒"
        let ease = #"(?:\s+(线性|缓入缓出|缓入|缓出))?"#
        func number(_ s: String) -> Double { Double(s) ?? .nan }
        func easing(_ s: String) -> String { ["线性":"linear","缓入":"easeIn","缓出":"easeOut"][s] ?? "easeInOut" }
        var a = ActionSpec()
        let frames = #"\s+([0-9]{1,10})\s*(?:到|至)\s*([0-9]{1,10})帧"#
        if let m = match("双脚衔接修正" + target + #"\s+左脚\s+"# + name + #"\s+右脚\s+"# + name + frames + #"\s+接缝\s*([0-9]{1,10})\s+位移\s*"# + n + #"\s+速度差\s*"# + n + #"\s+限移\s*"# + n + #"\s+锁地\s*"# + n,t) {
            a.preset = "transition_repair"; a.shape = "plantedRoot"; a.target = m[1]; a.text = m[2]; a.switchTo = m[3]
            a.from = number(m[4]); a.to = number(m[5]); a.value = number(m[6])
            a.x = number(m[7]); a.y = number(m[8]); a.size = number(m[9]); a.moveX = number(m[10])
            return StudioDynamics.transition.valid(a) ? a : nil
        }
        if let m = match("多骨衔接修正" + target + #"\s+其他"# + list + frames + #"\s+接缝\s*([0-9]{1,10})\s+角步\s*"# + n + #"\s+角速差\s*"# + n + #"\s+限角\s*"# + n,t) {
            a.preset = "transition_repair"; a.shape = "rotationGroup"; a.target = m[1]
            a.switchTo = m[2].replacingOccurrences(of:"，",with:",").replacingOccurrences(of:"、",with:",")
            a.from = number(m[3]); a.to = number(m[4]); a.value = number(m[5])
            a.x = number(m[6]); a.y = number(m[7]); a.size = number(m[8])
            return StudioDynamics.transition.valid(a) ? a : nil
        }
        if let m = match("根骨衔接修正" + target + frames + #"\s+接缝\s*([0-9]{1,10})\s+位移\s*"# + n + #"\s+速度差\s*"# + n + #"\s+限移\s*"# + n,t) {
            a.preset = "transition_repair"; a.target = m[1]; a.from = number(m[2]); a.to = number(m[3])
            a.value = number(m[4]); a.x = number(m[5]); a.y = number(m[6]); a.size = number(m[7])
            return StudioDynamics.transition.valid(a) ? a : nil
        }
        if let m = match("支撑参照修正" + target + #"\s+左脚\s+"# + name + frames + #"\s+右脚\s+"# + name + frames + #"\s+地面\s*"# + n + #"\s+半宽\s*"# + n + #"\s+容差\s*"# + n + #"\s+限移\s*"# + n + #"(?:\s+脚限移\s*"# + n + ")?",t) {
            a.preset = "support_repair"; a.target = m[1]; a.text = m[2]; a.from = number(m[3]); a.to = number(m[4])
            a.switchTo = m[5]; a.x = number(m[6]); a.y = number(m[7]); a.floorY = number(m[8])
            a.size = number(m[9]); a.value = number(m[10]); a.moveX = number(m[11])
            if !m[12].isEmpty { a.shape = "contactSupport"; a.moveY = number(m[12]) }
            return StudioDynamics.support.valid(a) ? a : nil
        }
        if let m = match("道具骨交接" + target + #"\s+从\s+"# + name + #"\s+到\s+"# + name + #"\s+第([0-9]{1,10})帧\s+容差\s*"# + n,t) {
            a.preset = "prop_handoff"; a.target = m[1]; a.text = m[2]; a.switchTo = m[3]
            a.from = number(m[4]); a.value = number(m[5])
            return StudioDynamics.handoff.valid(a) ? a : nil
        }
        if let m = match("IK双手握持" + target + target + #"\s+跟随\s+"# + name + #"\s+接触\s+"# + pair + #"\s+"# + pair + #"\s+([0-9]{1,10})\s*(?:到|至)\s*([0-9]{1,10})帧\s+容差\s*"# + n,t) {
            a.preset = "ik_plant_repair"; a.shape = "dualGrip"; a.target = m[1]; a.text = m[2]; a.switchTo = m[3]
            a.x = number(m[4]); a.y = number(m[5]); a.moveX = number(m[6]); a.moveY = number(m[7])
            a.from = number(m[8]); a.to = number(m[9]); a.value = number(m[10])
            return StudioDynamics.plant.valid(a) ? a : nil
        }
        let gripPairs = #"\s+接触\s+([+0-9.,，\-]+(?:\s+[+0-9.,，\-]+){1,3})"#
        if let m = match("IK握持修正" + target + #"\s+其他"# + list + #"\s+跟随\s+"# + name + gripPairs + #"\s+([0-9]{1,10})\s*(?:到|至)\s*([0-9]{1,10})帧\s+容差\s*"# + n,t) {
            a.preset = "ik_plant_repair"; a.shape = "gripGroup"; a.target = m[1]
            a.text = m[2].replacingOccurrences(of:"，",with:",").replacingOccurrences(of:"、",with:",")
            a.switchTo = m[3]
            a.hint = m[4].replacingOccurrences(of:"，",with:",").split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
            a.from = number(m[5]); a.to = number(m[6]); a.value = number(m[7])
            return StudioDynamics.plant.valid(a) ? a : nil
        }
        if let m = match("IK步态漂移修正" + target + #"\s+右脚\s+"# + name + #"\s+([0-9]{1,10})\s*(?:到|至)\s*([0-9]{1,10})帧\s+地面\s*"# + n + #"\s+地差\s*"# + n + #"\s+速限\s*"# + n + #"\s+最短\s*([0-9]{1,2})帧\s+容差\s*"# + n + #"\s+限移\s*"# + n,t) {
            a.preset = "ik_plant_repair"; a.shape = "gaitDrift"; a.target = m[1]; a.switchTo = m[2]
            a.from = number(m[3]); a.to = number(m[4]); a.floorY = number(m[5]); a.size = number(m[6])
            a.x = number(m[7]); a.hold = number(m[8]); a.value = number(m[9]); a.moveX = number(m[10])
            return StudioDynamics.plant.valid(a) ? a : nil
        }
        if let m = match("IK握持修正" + target + #"\s+双向\s+"# + name + #"\s+([0-9]{1,10})\s*(?:到|至)\s*([0-9]{1,10})帧\s+容差\s*"# + n + #"\s+限移\s*"# + n,t) {
            a.preset = "ik_plant_repair"; a.shape = "mutualContact"; a.target = m[1]; a.switchTo = m[2]
            a.from = number(m[3]); a.to = number(m[4]); a.value = number(m[5]); a.x = number(m[6])
            return StudioDynamics.plant.valid(a) ? a : nil
        }
        if let m = match("IK握持修正" + target + #"\s+跟随骨端\s+"# + name + #"\s+([0-9]{1,10})\s*(?:到|至)\s*([0-9]{1,10})帧\s+容差\s*"# + n,t) {
            a.preset = "ik_plant_repair"; a.shape = "boneContact"; a.target = m[1]; a.switchTo = m[2]
            a.from = number(m[3]); a.to = number(m[4]); a.value = number(m[5])
            return StudioDynamics.plant.valid(a) ? a : nil
        }
        if let m = match("IK握持修正" + target + #"\s+跟随\s+"# + name + #"\s+([0-9]{1,10})\s*(?:到|至)\s*([0-9]{1,10})帧\s+容差\s*"# + n,t) {
            a.preset = "ik_plant_repair"; a.target = m[1]; a.switchTo = m[2]
            a.from = number(m[3]); a.to = number(m[4]); a.value = number(m[5])
            return StudioDynamics.plant.valid(a) ? a : nil
        }
        if let m = match("IK锁地修正" + target + #"\s+其他"# + list + #"\s+([0-9]{1,10})\s*(?:到|至)\s*([0-9]{1,10})帧\s+容差\s*"# + n,t) {
            a.preset = "ik_plant_repair"; a.shape = "plantGroup"; a.target = m[1]
            a.text = m[2].replacingOccurrences(of:"，",with:",").replacingOccurrences(of:"、",with:",")
            a.from = number(m[3]); a.to = number(m[4]); a.value = number(m[5])
            return StudioDynamics.plant.valid(a) ? a : nil
        }
        if let m = match("IK锁地修正" + target + #"\s+([0-9]{1,10})\s*(?:到|至)\s*([0-9]{1,10})帧\s+容差\s*"# + n,t) {
            a.preset = "ik_plant_repair"; a.target = m[1]; a.from = number(m[2]); a.to = number(m[3]); a.value = number(m[4])
            return StudioDynamics.plant.valid(a) ? a : nil
        }
        if t.hasPrefix("布面烘焙") {
            let window = #"\s+([0-9]{1,8})\s*帧?\s*(?:到|至)\s*([0-9]{1,8})\s*帧"#
            let grid = #"(?:\s+"# + index + "[x×]" + index + #"\s+钉\s*([0-9,，、]{1,128})\s+缝\s*"# + index + ")?"
            let tear = #"(?:\s+(定帧|应变)\s*"# + n + #"\s+断\s*"# + index + ")?"
            let load = #"(?:\s+风\s*"# + n + #"\s+重力\s*"# + n + #"\s+外拉\s*"# + n
            let response = #"\s+刚度\s*"# + n + #"\s+阻尼\s*"# + n + #"\s+地面\s*"# + n + ")?"
            let disk = #"(?:\s+圆障\s+"# + name + ")?"
            guard let m = match("布面烘焙" + target + window + grid + tear + load + response + disk + #"(?:\s+逐针([0-9]{1,2})帧)?"#,t) else { return nil }
            let s = ClothStage.Settings()
            a.preset = "cloth_bake"; a.target = m[1]; a.from = number(m[2]); a.to = number(m[3])
            a.x = Double(m[4]) ?? Double(s.columns); a.y = Double(m[5]) ?? Double(s.rows)
            a.text = m[6].isEmpty ? s.pins.map(String.init).joined(separator:",") :
                m[6].replacingOccurrences(of:"，",with:",").replacingOccurrences(of:"、",with:",")
            a.size = Double(m[7]) ?? Double(s.seam)
            a.shape = ["定帧":"frame","应变":"strain"][m[8]] ?? "none"
            a.value = Double(m[9]) ?? 0; a.hold = Double(m[10]) ?? 0
            a.wind = Double(m[11]) ?? s.wind; a.moveY = Double(m[12]) ?? s.gravity
            a.moveX = Double(m[13]) ?? s.pull; a.stiffness = Double(m[14]) ?? s.stiffness
            a.intensity = Double(m[15]) ?? s.damping; a.floorY = Double(m[16]) ?? s.floorY
            a.switchTo = m[17]; a.hint = m[18]
            return a
        }
        if t.hasPrefix("骨骼弹性") {
            let pair = "骨骼弹性" + target + #"\s+源"# + target + #"\s+(平移|旋转|缩放|全部)"#
            let window = #"\s+([0-9]{1,8})\s*帧?\s*(?:到|至)\s*([0-9]{1,8})\s*帧"#
            let shift = #"\s+错帧\s*"# + n + #"\s+增益\s*"# + n + #"\s+质量\s*"# + n
            let spring = #"\s+刚度\s*"# + n + #"\s+阻尼\s*"# + n
            let forces = #"\s+风\s*"# + n + #"\s+重力\s*"# + n
            let gusts = #"(?:\s+阵风\s+([0-9.:： -]{5,320}))?"#
            guard let m = match(pair + window + shift + spring + forces + gusts,t),
                  let mode = SpringFollow.Mode.allCases.first(where:{ $0.title == m[3] }) else { return nil }
            a.preset = "spring_bake"; a.target = m[1]; a.switchTo = m[2]; a.shape = mode.rawValue
            a.from = number(m[4]); a.to = number(m[5]); a.rotate = number(m[6]); a.intensity = number(m[7])
            a.value = number(m[8]); a.stiffness = number(m[9]); a.moveY = number(m[10])
            a.x = number(m[11]); a.y = number(m[12])
            a.text = m[13].replacingOccurrences(of:"：",with:":")
            return a
        }
        if t.hasPrefix("刚体碰撞") {
            let window = #"\s+([0-9]{1,8})\s*帧?\s*(?:到|至)\s*([0-9]{1,8})\s*帧"#
            let forces = #"\s+风\s*"# + n + #"\s+重力\s*"# + n + #"\s+反弹\s*"# + n + #"\s+摩擦\s*"# + n
            let bodies = #"\s+([动圆方斜转0-9.:： -]{7,512})"#
            guard let m = match("刚体碰撞" + list + window + forces + bodies + #"(?:\s+(滚动))?(?:\s+边界(仅地面|开放舞台|四边封闭))?(?:\s+(定长杆|限长绳))?"#,t) else { return nil }
            let names = StudioSuite.names(m[1])
            guard let first = names.first, names.count == 1 || names.last?.isEmpty == false else { return nil }
            a.preset = "rigid_bake"; a.target = first; a.switchTo = names.dropFirst().joined(separator:",")
            a.from = number(m[2]); a.to = number(m[3]); a.x = number(m[4]); a.y = number(m[5])
            a.value = number(m[6]); a.moveX = number(m[7])
            if m[9] == "滚动" { a.hint = "roll" }
            if m[11] == "定长杆" { a.shape = "rod" }
            else if m[11] == "限长绳" { a.shape = "rope" }
            if m[10] == "仅地面" { a.side = "floor" }
            else if m[10] == "开放舞台" { a.side = "open" }
            a.text = m[8].split(separator:" ").map { String($0).replacingOccurrences(of:"：",with:":")
                .replacingOccurrences(of:"动",with:"keyed-")
                .replacingOccurrences(of:"圆",with:"circle").replacingOccurrences(of:"方",with:"box").replacingOccurrences(of:"斜",with:"orientedBox").replacingOccurrences(of:"转",with:"rotatingBox") }.joined(separator:" ")
            return StudioDynamics.rigid.valid(a) ? a : nil
        }
        let remove: [StudioDynamics] = [.unfollow,.unmask,.removeCage,.removeGroup,.stopCycle]
        for op in remove where t.hasPrefix(op.title) {
            if let m = match(op.title + target,t) { a.preset = op.rawValue; a.target = m[1]; return a }
        }
        for op in [StudioDynamics.dropProgress,.dropCageKey] where t.hasPrefix(op.title) {
            if let m = match(op.title + target + at,t) {
                a.preset = op.rawValue; a.target = m[1]; a.from = number(m[2]); return a
            }
        }
        let rail = "实时沿径" + target + #"\s+引导\s*"# + name + #"\s+形状\s*"# + index
        let direction = #"\s+(固定|切线|弯曲)\s+偏角\s*"# + n + #"(?:°|度)?\s+法向\s*"# + n
        let edit = t.hasPrefix("调整实时沿径")
        let start = edit ? "调整" + rail + at : rail + span + #"\s+进度\s*"# + n + #"\s*到\s*"# + n
        if let m = match(start + direction + (edit ? "" : ease),t) {
            a.preset = edit ? "follow_edit" : "live_follow"
            a.target = m[1]; a.switchTo = m[2]; a.value = number(m[3]); a.from = number(m[4])
            if !edit { a.to = number(m[5]); a.x = number(m[6]); a.y = number(m[7]); a.ease = easing(m[11]) }
            let d = edit ? 5 : 8
            a.shape = ["切线":"tangent","弯曲":"bend"][m[d]] ?? "fixed"
            a.rotate = number(m[d+1]); a.moveY = number(m[d+2]); return a
        }
        if let m = match("沿径进度键" + target + at + #"\s+"# + n + ease,t) {
            a.preset = "follow_key"; a.target = m[1]; a.from = number(m[2]); a.value = number(m[3]); a.ease = easing(m[4]); return a
        }
        if let m = match("蒙版胶片" + target + target + #"\s+旋转\s*(0|[1-9][0-9]?|[12][0-9]{2}|3[0-5][0-9])(?:度|°)\s+(正常|镜像|水平镜像|垂直镜像|双轴镜像)"#,t) {
            a.preset = "mask_stack"; a.target = m[1]; a.switchTo = m[2]
            a.shape = "plate"; a.rotate = number(m[3])
            a.hint = ["镜像":"mirror","水平镜像":"mirror","垂直镜像":"vertical","双轴镜像":"both"][m[4]] ?? "normal"
            return StudioDynamics.mask.valid(a) ? a : nil
        }
        if let m = match("蒙版胶片偏移" + target + target + #"\s+X\s*"# + n + #"\s+Y\s*"# + n,t) {
            a.preset = "mask_stack"; a.target = m[1]; a.switchTo = m[2]
            a.shape = "plate_offset"; a.moveX = number(m[3]); a.moveY = number(m[4])
            return StudioDynamics.mask.valid(a) ? a : nil
        }
        if let m = match("蒙版权重" + target + target + #"\s+"# + n,t) {
            a.preset = "mask_stack"; a.target = m[1]; a.switchTo = m[2]
            a.shape = "strength"; a.opacity = number(m[3])
            return StudioDynamics.mask.valid(a) ? a : nil
        }
        if let m = match("蒙版顺序" + target + target + #"\s+移到"# + target + #"\s+(之前|之后)"#,t) {
            a.preset = "mask_stack"; a.target = m[1]; a.switchTo = m[2]
            a.shape = m[4] == "之前" ? "before" : "after"; a.text = m[3]
            return StudioDynamics.mask.valid(a) ? a : nil
        }
        if let m = match("蒙版堆栈" + target + list + #"\s+([\p{Han}A-Za-z0-9.:： ]{5,512})"#,t) {
            a.preset = "mask_stack"; a.target = m[1]; a.switchTo = m[2]
            let words = ["添加":"add","减去":"subtract","相交":"intersect","正常":"normal","反相":"invert","排除描边":"fill","外扩一像素":"expand","组合成":"composite"]
            a.text = m[3].split(separator:" ").map { token in
                token.split(omittingEmptySubsequences:false) { $0 == ":" || $0 == "：" }.map {
                    words[String($0)] ?? String($0)
                }.joined(separator:":")
            }.joined(separator:" ")
            return StudioDynamics.mask.valid(a) ? a : nil
        }
        let cage = "变形网格键" + target + at + #"\s+"# + index + "[x×]" + index + #"\s+点\s*"# + index
        let binding = #"(?:\s+(线性|缓入缓出|缓入|缓出|保持))?(?:\s+(?:(解绑)|绑定\s+"# + name + "))?"
        if let m = match(cage + #"\s+偏移\s*"# + pair + binding,t) {
            a.preset = "cage_key"; a.target = m[1]; a.from = number(m[2])
            a.x = number(m[3]); a.y = number(m[4]); a.value = number(m[5])
            a.moveX = number(m[6]); a.moveY = number(m[7]); a.ease = easing(m[8]); a.hold = m[8] == "保持" ? 1 : 0
            a.shape = m[9] == "解绑" ? "unbind" : m[10].isEmpty ? "keep" : "bind"; a.switchTo = m[10]; return a
        }
        let rebind = t.hasPrefix("重定位网格钉")
        if let m = match((rebind ? "重定位网格钉" : "细分网格面") + target + (rebind ? " 点" : " 面") + index + #"\s+"# + pair,t) {
            a.preset = rebind ? "cage_rebind" : "cage_split"; a.target = m[1]; a.from = number(m[2])
            a.x = number(m[3]); a.y = number(m[4]); return a
        }
        if let m = match("翻转网格边" + target + #"\s+"# + index + #"\s*[,，]\s*"# + index,t) {
            a.preset = "cage_flip"; a.target = m[1]; a.from = number(m[2]); a.to = number(m[3]); return a
        }
        if let m = match("动作循环" + target + #"\s+(连续|往返|停留)\s+速度\s*"# + n + #"\s+相位\s*"# + n + #"\s+(正向|反向)"#,t) {
            a.preset = "action_cycle"; a.target = m[1]; a.shape = ["连续":"loop","往返":"pingPong"][m[2]] ?? "hold"
            a.value = number(m[3]); a.from = number(m[4]); a.hint = m[5] == "正向" ? "forward" : "reverse"; return a
        }
        let isolated = t.hasPrefix("单帧姿态镜像")
        let reflect = isolated ? "单帧姿态镜像" + target + #"\s+第"# + index + #"帧(?:\s+根骨([XYxy])轴)?"# : "姿态镜像" + target + at
        if let m = match(reflect + #"\s+(互换|左到右|右到左)"# + list,t) {
            if isolated {
                a.hint = "singleFrame"
                if !m[3].isEmpty { a.text = "local" + m[3].uppercased() }
            }
            a.preset = "pose_reflect"; a.target = m[1]; a.from = number(m[2])
            let direction = isolated ? 4 : 3
            a.shape = ["左到右":"firstToSecond","右到左":"secondToFirst"][m[direction]] ?? "swap"
            a.switchTo = m[direction+1]; return a
        }
        let tint = #"洋葱皮着色\s+(过去|将来)"#
        let reset = t.hasPrefix("重置")
        if let m = match(reset ? "重置" + tint : tint + #"\s+(#[A-Fa-f0-9]{6})\s+"# + n,t) {
            a.preset = reset ? "trace_reset" : "trace_tint"; a.target = m[1] == "过去" ? "past" : "future"
            if !reset { a.color = m[2]; a.value = number(m[3]) }
            return a
        }
        if let m = match("曲线组" + target + #"\s+([\p{Han}A-Za-z0-9_.·#、,，:：-]{1,1500})"#,t) {
            a.preset = "curve_group"; a.target = m[1]; a.switchTo = m[2].replacingOccurrences(of:"：",with:":"); return a
        }
        let holds = #"\s*第?\s*([0-9]{1,10})\s*帧?\s*(?:到|至)\s*第?\s*([0-9]{1,10})\s*帧[，,]?\s*每\s*([0-9]{1,10})\s*帧"#
        let phase = #"(?:[，,]?\s*相位\s*([0-9]{1,10}))?"#
        if let m = match("曲线组留格" + target + holds + phase,t)
            ?? match(#"(?:请)?(?:把|将)曲线组\s*"# + name + holds + #"\s*留一格"# + phase,t) {
            a.preset = "curve_hold_frames"; a.target = m[1]; a.from = number(m[2])
            a.to = number(m[3]); a.value = number(m[4]); a.x = m[5].isEmpty ? 0 : number(m[5]); return a
        }
        let group = target + span
        func range(_ m: [String], _ op: StudioDynamics) {
            a.preset = op.rawValue; a.target = m[1]; a.from = number(m[2]); a.to = number(m[3])
        }
        if let m = match("曲线组数值平滑" + group + #"\s+强度\s*"# + n,t) {
            range(m,.transform); a.shape = "smoothValues"; a.x = 0; a.y = 1; a.moveX = number(m[4]); a.moveY = 0
            return a
        }
        if let m = match("曲线组清理冗余键" + group,t) {
            range(m,.transform); a.shape = "removeRedundant"; a.x = 0; a.y = 1; a.moveX = 1; a.moveY = 0
            return a
        }
        if let m = match("曲线组吸附整帧" + group,t) {
            range(m,.transform); a.shape = "snapFrames"; a.x = 0; a.y = 1; a.moveX = 1; a.moveY = 0
            return a
        }
        if let m = match("曲线组变换" + group + #"\s+平移\s*"# + n + #"\s+倍时\s*"# + n + #"\s+增益\s*"# + n + #"\s+偏移\s*"# + n,t) {
            range(m,.transform); a.x = number(m[4]); a.y = number(m[5]); a.moveX = number(m[6]); a.moveY = number(m[7]); return a
        }
        if let m = match("曲线组手柄" + group + #"\s+"# + pair + #"\s+"# + pair,t) {
            range(m,.handles); a.x = number(m[4]); a.y = number(m[5]); a.moveX = number(m[6]); a.moveY = number(m[7]); return a
        }
        if let m = match("曲线组缓动" + group + #"\s+自定义噪声\s+幅度\s*"# + n + #"\s+频率\s*"# + n + #"(?:Hz)?\s+种子\s*([0-9]{1,10})"#,t) {
            range(m,.easeGroup); a.shape = "customNoise"; a.x = number(m[4]); a.y = number(m[5]); a.value = number(m[6]); return a
        }
        if let m = match("曲线组缓动" + group + #"\s+回指循环"# + span,t) {
            range(m,.easeGroup); a.shape = "rangeCycle"; a.x = number(m[4]); a.y = number(m[5]); return a
        }
        if let m = match("曲线组缓动" + group + #"\s+阶梯错动\s*([0-9]{1,3})级"#,t) {
            guard let steps = Int(m[4]), SegmentMotion.staggerSteps.contains(steps) else { return nil }
            range(m,.easeGroup); a.shape = "stagger"; a.value = Double(steps); return a
        }
        if let m = match("曲线组缓动" + group + #"\s+取消阶梯错动"#,t) {
            range(m,.easeGroup); a.shape = "stagger"; a.value = 1; return a
        }
        if let m = match("曲线组缓动" + group + #"\s+自定义弹跳\s*([0-9]{1,2})次\s+高度比\s*"# + n,t) {
            range(m,.easeGroup); a.shape = "customBounce"; a.value = number(m[4]); a.x = number(m[5])
            return StudioDynamics.easeGroup.valid(a) ? a : nil
        }
        if let m = match("曲线组缓动" + group + #"\s+自定义弹性\s+幅度\s*"# + n + #"\s+(正向|反向)"#,t) {
            range(m,.easeGroup); a.shape = "customElastic"; a.value = number(m[4]); a.hint = m[5] == "反向" ? "reverse" : "forward"
            return StudioDynamics.easeGroup.valid(a) ? a : nil
        }
        if let m = match("曲线组缓动" + group + #"\s+取消自定义回弹"#,t) {
            range(m,.easeGroup); a.shape = "clearRebound"; return a
        }
        if let m = match("曲线组缓动" + group + #"\s+邻键平滑"#,t) {
            range(m,.easeGroup); a.shape = "neighborSmooth"; return a
        }
        if let m = match("曲线组缓动" + group + #"\s+([A-Za-z]{1,20}|线性|缓入|缓出|缓入缓出|段内抖动|段内往复|段内平滑|段内弹跳|段内留格)"#,t) {
            range(m,.easeGroup)
            let named = ["段内抖动":"segmentNoise","段内往复":"segmentOscillate",
                         "段内平滑":"segmentSmooth","段内弹跳":"easeOutBounce","段内留格":"segmentStep"]
            a.shape = named[m[4]] ?? (m[4].first?.isASCII == true ? m[4] : easing(m[4]))
            // Bare wire identifiers must not stand in for the user's full instruction.
            return StudioDynamics.isRebound(a) ? nil : a
        }
        if let m = match("曲线组赋值" + group + #"\s+"# + n,t) {
            range(m,.values); a.value = number(m[4]); return a
        }
        if let m = match("曲线组视图" + group + #"\s+(同刻度|归一化|分栏)\s+配色\s*([0-9,，、]{1,64})"#,t) {
            range(m,.view); a.shape = CurveDeck.Scale.allCases.first { $0.title == m[4] }?.rawValue ?? ""; a.switchTo = m[5]; return a
        }
        return nil
    }
}
