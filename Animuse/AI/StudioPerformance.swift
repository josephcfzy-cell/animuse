import Foundation

/// Frame-addressed edits are evaluated on the document clock, not measured
/// from playback. Never use a guessed actor, a recording or an asset path.
enum StudioPerformance: String, CaseIterable, StudioOperation {
    case rate = "frame_rate", lip = "lip_patch", gait = "gait_bake", outline = "shape_outline", shapeFill = "shape_fill"

    var title: String {
        switch self {
        case .rate: return "设定帧率"
        case .lip: return "口型校正"
        case .gait: return "落地步态"
        case .outline: return "调整轮廓"
        case .shapeFill: return "调整填色"
        }
    }
    var spec: String {
        switch self {
        case .rate: return "Only on exact 设定帧率. Standalone, target timeline, hint exact rational e.g. 24/1 or 24000/1001, 30000/1001, 60000/1001. Integer rates 1..120 (e.g. 120/1). Change sampling only, preserve seconds. No master edit list."
        case .lip: return "target exact ordinary mouth switch. from zero-based first project frame, value frame COUNT 1..6000. shape variant with text exact child or index; silence (no text); pinyin or english with text 1..256 chars; levels with text one 0..3 digit per frame; shift with text signed integer offset inside range. Optional switchTo='0,1,2,3' closed/small/open/wide child indices for mouth mapping. No file, TTS or audio analysis. Only change the requested interval."
        case .gait: return "target profile root bone. switchTo six comma-separated exact bones: NearShin,FarShin,NearFoot,FarFoot,NearArm,FarArm (use -,- for each missing optional pair). from,to inclusive zero-based project frames. value integer steps 1..128 (4+ frames each); x signed horizontal distance px; y world ankle Y px; size lift px; moveY bounce px; moveX overlap -0.35..0.35 (negative flight); rotate arm swing 0..60 degrees (zero if absent). All required. Optional exact suffix 先远脚 and/or 缓起缓停 uses hint farLead|easeTravel|farLeadEase; default empty = near lead, uniform pace. Eased travel requires at least 6 frames per step. The entire gait shares the same phase clock. Exact optional suffixes 自动调胯 and 修复滑步 (in that order) set shape=autoReach, repairContact or autoReachRepair respectively; otherwise empty. Repair inserts rotation keys only at sustained planted half-frames, rechecks them and rejects unsolved contacts. Adjust root Y minimally inside both legs' reachable intervals, capped at 25% of shorter leg length. Never change foot marks or horizontal timing unless the explicit suffix 平衡辅助 is requested after the other suffixes. Then shape is balance, autoReachBalance, repairContactBalance or autoReachRepairBalance respectively. Balance assist may adjust root X at supported interior frames up to 10% of the shorter leg length, preserving endpoints and feet, and keeps the baseline unless both aggregate deficits do not worsen and one improves. Read-only balance receipt uses equal linear-density bone proxy and signed static/extrapolated support margins (reference gravity 600 px/s²). A negative margin is a diagnostic, not a fall or failed bake. FK profile only, never infer or redraw a side view. No conflicting keys."
        case .outline: return "target writable vector layer; from zero-based shape number. shape both|color|width. color #RRGGBB[AA] unless width. size width 0..512 px, required even for color (0 sentinel then keeps width). Zero only for ordinary strokes. Moho inherited width preserves ratios. Color-only on it preserves width and existing point pressures. If asked to preserve pressure on a local pen, set hint=relative in width or both mode (0.01..512 px) or color mode (size 0). On a uniform imported Moho pen the local swatch also reaches its pressure knots. No topology/fill edits."
        case .shapeFill: return "target exact vector layer, from zero-based shape. Existing closed local solid fill. With no shape field: set color nontransparent #RRGGBB[AA], no existing fill keys; inspect_bucket. Only exact 调整填色键: shape=key, to=zero-based project frame >=1, color #RRGGBB[AA] including zero alpha. Inspect this shape/time with inspect_solid_fill before editing and read the same authored key after. Preserve stroke, shared width, opacity, paths, setup color and other keys. No gradient, shared fill, liquid, bucket or point colors."
        }
    }
    var requiredNumbers:[ActionSpec.CodingKeys] {
        switch self {
        case .rate: return []
        case .lip: return [.from,.value]
        case .outline: return [.from,.size]
        case .shapeFill: return [.from]
        case .gait: return [.from,.to,.value,.x,.y,.size,.moveY,.moveX,.rotate]
        }
    }
    func timed(_ mode:String) -> Bool { false }
    func detail(_ a:ActionSpec,result:String) -> String { result }
    func requiresExactRequest(_ a:ActionSpec) -> Bool {
        self == .rate || (self == .outline && a.shape != "color" && a.size == 0)
            || (self == .lip && ["silence","shift"].contains(a.shape))
            || (self == .shapeFill && a.shape == "key") || (self == .gait && (!a.hint.isEmpty || !a.shape.isEmpty))
    }
    func prerequisite(in p:Project) -> String? {
        switch self {
        case .rate: return p.filmMaster == nil ? nil : "fixed_master_sampling"
        case .lip: return p.layers.contains(where:MouthCorrection.isCandidate) ? nil : "needs_ordinary_switch"
        case .gait: return p.bones.count >= 5 ? nil : "needs_profile_rig"
        case .outline: return p.layers.contains { $0.kind == .vector } ? nil : "needs_vector_art"
        case .shapeFill:
            return p.layers.contains { $0.kind == .vector && $0.art?.shapes.contains(where:{ VectorSolidFillEdit.eligible($0) || VectorSolidFillEdit.keyEligible($0) }) == true }
                ? nil : "needs_existing_solid_fill"
        }
    }
    private static func clock(_ text:String) -> FrameClock? {
        let parts = text.components(separatedBy:"/")
        guard text.utf8.count <= 10, parts.count == 2, let n = Int(parts[0]), let d = Int(parts[1]),
              text == "\(n)/\(d)" else { return nil }
        return try? FrameClock(numerator:n,denominator:d)
    }
    private static func slots(_ raw:String) -> [Int]? {
        let fields = raw.components(separatedBy:",")
        let ids = fields.compactMap(Int.init)
        guard ids.count == 4, fields == ids.map(String.init), ids.allSatisfy({ (0...16383).contains($0) }) else { return nil }
        return ids
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target), a.switchTo.utf8.count <= 2048 else { return false }
        var c = ActionSpec(); c.preset = rawValue; c.target = a.target
        switch self {
        case .rate:
            guard a.target == "timeline", Self.clock(a.hint) != nil else { return false }
            c.hint = a.hint
        case .lip:
            guard let mode = MouthCorrection.Mode(rawValue:a.shape),
                  StudioSuite.integer(a.from,0...(FrameClock.maxProductionFrames-1)), StudioSuite.integer(a.value,1...MouthCorrection.limit),
                  a.switchTo.isEmpty || (mode != .variant && Self.slots(a.switchTo) != nil) else { return false }
            switch mode {
            case .variant: guard StudioSuite.validName(a.text) else { return false }
            case .silence: guard a.text.isEmpty else { return false }
            case .levels:
                guard a.text.utf8.count == Int(a.value), a.text.utf8.allSatisfy({ (48...51).contains($0) }) else { return false }
            case .shift:
                guard let shift = Int(a.text), shift != 0, shift > -Int(a.value), shift < Int(a.value) else { return false }
            case .pinyin,.english:
                guard (1...256).contains(a.text.count), a.text.utf8.count <= 1024,
                      a.text == a.text.trimmingCharacters(in:.whitespacesAndNewlines),
                      a.text.range(of:#"^[\p{Han}A-Za-z\p{M}üÜ ,，’'。!?！？-]+$"#,options:.regularExpression) != nil else { return false }
            }
            c.from = a.from; c.value = a.value; c.shape = a.shape; c.text = a.text; c.switchTo = a.switchTo
        case .gait:
            let names = StudioSuite.names(a.switchTo)
            guard names.count == 6, names.allSatisfy(StudioSuite.validName), names.joined(separator:",") == a.switchTo,
                  names[0] != "-", names[1] != "-", (names[2] == "-") == (names[3] == "-"),
                  (names[4] == "-") == (names[5] == "-"), (names[4] == "-") == (a.rotate == 0),
                  StudioSuite.integer(a.from,0...(FrameClock.maxProductionFrames-1)), StudioSuite.integer(a.to,1...FrameClock.maxProductionFrames),
                  ["","farLead","easeTravel","farLeadEase"].contains(a.hint), ["","autoReach","repairContact","autoReachRepair","balance","autoReachBalance","repairContactBalance","autoReachRepairBalance"].contains(a.shape),
                  StudioSuite.integer(a.value,1...128), a.to-a.from >= (["easeTravel","farLeadEase"].contains(a.hint) ? 6 : 4)*a.value,
                  a.to-a.from <= 2400,
                  (0.01...100000).contains(abs(a.x)), abs(a.y) <= 100000,
                  (0.01...16384).contains(a.size), (0...16384).contains(a.moveY),
                  (-0.35...0.35).contains(a.moveX), (0...60).contains(a.rotate) else { return false }
            let unique = ([a.target] + names.filter { $0 != "-" }).map { TargetResolver.normalize($0) }
            guard Set(unique).count == unique.count else { return false }
            c.switchTo = a.switchTo; c.from = a.from; c.to = a.to; c.x = a.x; c.y = a.y
            c.value = a.value; c.size = a.size; c.moveX = a.moveX; c.moveY = a.moveY; c.rotate = a.rotate; c.hint = a.hint; c.shape = a.shape
        case .outline:
            guard StudioSuite.integer(a.from,0...65535), ["both","color","width"].contains(a.shape),
                  (0...512).contains(a.size), a.shape != "color" || a.size == 0,
                  a.shape == "width" ? a.color.isEmpty : StudioSuite.color(a.color,alpha:true) else { return false }
            guard a.hint.isEmpty || (a.hint == "relative" && (a.shape == "color" || a.size >= 0.01)) else { return false }
            c.from = a.from; c.size = a.size; c.shape = a.shape; c.color = a.color; c.hint = a.hint
        case .shapeFill:
            guard StudioSuite.integer(a.from,0...65535) else { return false }
            if a.shape == "key" {
                guard StudioSuite.integer(a.to,1...FrameClock.maxProductionFrames),
                      VectorOutlineEdit.rgba(a.color) != nil else { return false }
                c.shape = a.shape; c.to = a.to
            } else if VectorSolidFillEdit.color(a.color) == nil { return false }
            c.from = a.from; c.color = a.color
        }
        return c == a
    }

    func apply(_ a:ActionSpec,at t:Double,in p:inout Project) -> (end:Double,status:String) {
        let bad = "bad " + rawValue
        guard valid(a), t.isFinite, t >= 0, t <= p.duration, prerequisite(in:p) == nil else { return (t,bad) }
        var draft = p
        let description: String
        do {
            switch self {
            case .rate:
                guard let clock = Self.clock(a.hint) else { return (t,bad) }
                try draft.setFrameRate(numerator:clock.numerator,denominator:clock.denominator)
                description = "\(p.frameClock.label) → \(clock.label) fps · 改变取样率，保留秒数，不拉伸动画或声音"
            case .lip:
                guard let layer = StudioActions.exactLayer(a.target,in:draft), let mode = MouthCorrection.Mode(rawValue:a.shape) else { return (t,bad) }
                let patch = MouthCorrection.Command(layerID:layer.id,startFrame:Int(a.from),frameCount:Int(a.value),
                                                    mode:mode,text:a.text,slots:Self.slots(a.switchTo))
                let changed = try MouthCorrection.apply(patch,in:&draft)
                let data = a.text.isEmpty ? "" : "「\(a.text.prefix(120))」"
                let slots = a.switchTo.isEmpty ? "默认映射" : "闭/小/开/大 \(a.switchTo)"
                description = "\(mode.label)\(data) · [\(Int(a.from)),\(Int(a.from+a.value))) 帧 · \(slots) · 改动 \(changed) 帧，仅写入切换轨"
            case .gait:
                let names = StudioSuite.names(a.switchTo)
                let ids = names.map { $0 == "-" ? nil : StudioActions.exactBone($0,in:draft)?.id }
                guard let root = StudioActions.exactBone(a.target,in:draft), let near = ids[0], let far = ids[1],
                      zip(names,ids).allSatisfy({ ($0 == "-") == ($1 == nil) }) else { return (t,bad) }
                let report = try draft.bakeGroundedGait(root:root.id,nearShin:near,farShin:far,nearFoot:ids[2],farFoot:ids[3],
                    first:Int(a.from),last:Int(a.to),distance:a.x,ankleY:a.y,steps:Int(a.value),lift:a.size,bounce:a.moveY,
                    overlap:a.moveX,nearArm:ids[4],farArm:ids[5],swing:a.rotate,
                    farLeads:["farLead","farLeadEase"].contains(a.hint),easedTravel:["easeTravel","farLeadEase"].contains(a.hint),autoReach:["autoReach","autoReachRepair","autoReachBalance","autoReachRepairBalance"].contains(a.shape),repairContact:["repairContact","autoReachRepair","repairContactBalance","autoReachRepairBalance"].contains(a.shape),balanceAssist:["balance","autoReachBalance","repairContactBalance","autoReachRepairBalance"].contains(a.shape))
                description = "\(Int(a.from))–\(Int(a.to)) 帧（含首尾），\(Int(a.value)) 步，水平 \(a.x) px，脚踝 Y \(a.y)" +
                    "\n抬脚 \(a.size) · 起伏 \(a.moveY) · 重叠 \(a.moveX) · 摆臂 \(a.rotate)° · 小腿/脚/臂（近、远）：\(a.switchTo)" +
                    "\n起步支撑 " + (["farLead","farLeadEase"].contains(a.hint) ? "远脚" : "近脚") + " · " + (["easeTravel","farLeadEase"].contains(a.hint) ? "缓起缓停" : "匀速") +
                    "\n写入 \(report.keys) 个键 · 双支撑 \(report.doubleSupport) 帧 · 腾空 \(report.airborne) 帧" +
                    (["autoReach","autoReachRepair","autoReachBalance","autoReachRepairBalance"].contains(a.shape) ? "\n自动调胯 \(report.adjustedFrames) 帧 · 最大 Y 修正 \(String(format:"%.3f",report.maxRootAdjustment)) px" : "") +
                    "\n支撑帧间中点抽检 \(report.midpointChecks) 脚次 · 缺失 \(report.midpointMissing) · 最大踝/趾漂移 \(String(format:"%.4f",report.maxMidpointDrift)) px" +
                    (report.worstMidpointAfterFrame.map { " @F\($0)+0.5" } ?? "") +
                    " · 最大脚骨角误差 \(String(format:"%.4f",report.maxMidpointFootAngle))°" +
                    (report.driftBeforeRepair.map { "\n修复滑步 \(report.repairedMidpoints) 脚次 · 新增 \(report.repairKeys) 个半帧键 · 漂移 \(String(format:"%.4f",$0)) → \(String(format:"%.4f",report.maxMidpointDrift)) px" } ?? "") +
                    "\n"+report.balance.summary + (report.balanceAssistSummary.map { "\n"+$0 } ?? "")
            case .outline:
                guard let layer = StudioActions.exactLayer(a.target,in:draft) else { return (t,bad) }
                let width = a.shape == "color" ? nil : a.size
                let index = Int(a.from)
                let inherited = layer.art.flatMap { art in art.shapes.indices.contains(index) ? art.shapes[index] : nil }
                let hasMohoWidth = inherited.map { VectorOutlineEdit.inheritsMohoWidth($0,in:p) } ?? false
                let localMohoWidth = hasMohoWidth && width != nil && width != inherited?.strokeWidth
                try VectorOutlineEdit.apply(layer:layer.id,shape:index,colorHex:a.shape == "width" ? nil : a.color,
                                            strokeWidth:width,preservingPressureRatio:a.hint == "relative",in:&draft)
                description = "形状 \(Int(a.from)) · 描边 \(a.color.isEmpty ? "保留" : a.color) · 宽 " +
                    (width.map { "\($0) px" } ?? "保留") + " · 不改填色或控制点"
                    + (localMohoWidth ? " · 只覆盖此形状的共享线宽，保留压力比例"
                       : hasMohoWidth && a.shape == "color" ? " · 继承线宽和压力宽度不变"
                       : a.hint == "relative" && a.shape == "color" ? " · 原有压力宽度不变"
                       : a.hint == "relative" ? " · 原有压力节点按比例缩放" : "")
            case .shapeFill:
                guard let layer = StudioActions.exactLayer(a.target,in:draft) else { return (t,bad) }
                if a.shape == "key" {
                    try VectorSolidFillEdit.applyKey(layer:layer.id,shape:Int(a.from),frame:Int(a.to),colorHex:a.color,in:&draft)
                    description = "形状 \(Int(a.from)) · 第 \(Int(a.to)) 帧填色 \(a.color) · 连续 RGBA，保留设置色及描边"
                } else {
                    try VectorSolidFillEdit.apply(layer:layer.id,shape:Int(a.from),colorHex:a.color,in:&draft)
                    description = "形状 \(Int(a.from)) · 纯色填充 \(a.color) · 只改填色，描边、线宽和控制点不变"
                }
            }
            guard draft != p else { return (t,bad) }
            try ProjectFile.validate(draft)
        } catch { return (t,bad) }
        p = draft
        return (t,description)
    }
}

extension StudioPerformance {
    static let examples = """
    检查帧率、检查口型轨、检查步态、检查轮廓、检查图层效果
    图层效果键 月亮 0帧 阴影 8 #00112299 偏移3,10 线性；图层效果键 月亮 24帧 阴影 18 #112244CC 偏移-9,20 缓入缓出
    图层效果键 月亮 0帧 发光 12 #FFBB88CC 线性；图层效果键 月亮 0帧 描边 3 #F5EFEA 保持
    图层效果键 月亮 10帧 模糊 8 线性；图层效果键 月亮 20帧 发光 关闭；图层效果键 月亮 0帧 描边 删除
    设定帧率 24000/1001（请单独发送；也支持 23.976、29.97、59.94 和 1–120 整数，例如「设定帧率 120」）
    口型校正 口型组 0帧起 12帧 拼音 ba ma
    口型校正 口型组 12帧起 12帧 英文 hello
    口型校正 口型组 24帧起 4帧 指定 mouth_smile
    口型校正 口型组 28帧起 4帧 映射0,1,2,3 音量 0321
    口型校正 口型组 30帧起 2帧 闭口
    口型校正 口型组 0帧起 12帧 平移 2
    落地步态 Walker 小腿 NearShin,FarShin 脚 NearFoot,FarFoot 臂 NearArm,FarArm 0到48帧 4步 距离160 踝高169 抬脚12 起伏2 重叠0.1 摆臂20
    落地步态 Walker 小腿 NearShin,FarShin 脚 NearFoot,FarFoot 臂 NearArm,FarArm 0到48帧 4步 距离160 踝高169 抬脚12 起伏2 重叠0.1 摆臂20 先远脚 缓起缓停
    没有脚或手臂时分别写「脚 -,-」「臂 -,-」，无臂时摆臂0。侧视原画需自行准备。
    调整轮廓 墨迹 形状0 描边#2271AC 宽2；调整轮廓 墨迹 形状1 描边保留 宽3
    调整轮廓 nose 形状0 描边保留 宽3.375 保持压力比例
    调整轮廓 nose 形状0 描边#FF000080 宽6.75 保持压力比例
    调整填色 nose 形状0 #A56900
    调整填色键 nose 形状0 24帧 #2271AC80（仅独立纯色填充，保留设置色；可用 00 透明度）
    """
    static func matchesVocabulary(_ s:String) -> Bool {
        s.contains("图层效果键") || s.contains("layer_fx") || allCases.contains { s.contains($0.title) || s.contains($0.rawValue) }
    }
    static func command(_ s:String) -> ActionSpec? {
        if s.hasPrefix("图层效果键") { return StudioLayerEffect.command(s) }
        guard matchesVocabulary(s) else { return nil }
        var a = ActionSpec()
        let name = #"([^,，、;/\\；\n]{1,80}?)"#
        let f = #"([0-9]{1,6})"#, d = #"([+-]?[0-9]{1,6}(?:\.[0-9]{1,6})?)"#
        if let m = StudioPhrases.match(#"设定帧率\s+([0-9]{1,5}(?:/[0-9]{1,4}|\.[0-9]{2,3})?)(?:\s*fps)?"#,s) {
            a.preset = rate.rawValue; a.target = "timeline"
            a.hint = ["23.976":"24000/1001","29.97":"30000/1001","59.94":"60000/1001"][m[1]]
                ?? (m[1].contains("/") ? m[1] : m[1] + "/1")
        } else if let m = StudioPhrases.match(#"口型校正\s+"# + name + #"\s+"# + f + #"帧起\s+"# + f +
            #"帧\s+(?:映射\s*([0-9,]{7,23})\s+)?(指定|闭口|拼音|英文|音量|平移)(?:\s+(.+))?"#,s) {
            a.preset = lip.rawValue; a.target = m[1]; a.from = Double(m[2]) ?? -1; a.value = Double(m[3]) ?? -1
            a.switchTo = m[4]; a.text = m[6]
            a.shape = ["指定":"variant","闭口":"silence","拼音":"pinyin","英文":"english","音量":"levels","平移":"shift"][m[5]] ?? ""
        } else if s.hasPrefix("落地步态") {
            let pair = #"\s+([^,，、\s]{1,80})[,，、]([^,，、\s]{1,80})"#
            let names = #"落地步态\s+"# + name + #"\s+小腿"# + pair + #"\s+脚"# + pair + #"\s+臂"# + pair
            let frames = #"\s+"# + f + "到" + f + #"帧\s+"# + f + "步"
            let foot = #"\s+距离\s*"# + d + #"\s+踝高\s*"# + d + #"\s+抬脚\s*"# + d
            let body = #"\s+起伏\s*"# + d + #"\s+重叠\s*"# + d + #"\s+摆臂\s*"# + d + "°?"
            let style = #"(?:\s+先(近|远)脚)?(?:\s+(匀速|缓起缓停))?(?:\s+(自动调胯))?(?:\s+(修复滑步))?(?:\s+(平衡辅助))?"#
            guard let m = StudioPhrases.match(names + frames + foot + body + style,s) else { return nil }
            a.preset = gait.rawValue; a.target = m[1]; a.switchTo = m[2...7].joined(separator:",")
            a.from = Double(m[8]) ?? -1; a.to = Double(m[9]) ?? -1; a.value = Double(m[10]) ?? -1
            a.x = Double(m[11]) ?? .nan; a.y = Double(m[12]) ?? .nan; a.size = Double(m[13]) ?? .nan
            a.moveY = Double(m[14]) ?? .nan; a.moveX = Double(m[15]) ?? .nan; a.rotate = Double(m[16]) ?? .nan
            if m[17] == "远" { a.hint = m[18] == "缓起缓停" ? "farLeadEase" : "farLead" }
            else if m[18] == "缓起缓停" { a.hint = "easeTravel" }
            if m[19] == "自动调胯" { a.shape = m[20] == "修复滑步" ? "autoReachRepair" : "autoReach" }
            else if m[20] == "修复滑步" { a.shape = "repairContact" }
            if m[21] == "平衡辅助" { a.shape = a.shape.isEmpty ? "balance" : a.shape+"Balance" }
        } else if let m = StudioPhrases.match(#"调整填色键\s+"# + name + #"\s+形状\s*"# + f + #"\s+"# + f +
                  #"帧\s+(#[A-Fa-f0-9]{6}(?:[A-Fa-f0-9]{2})?)"#,s) {
            a.preset = shapeFill.rawValue; a.target = m[1]; a.from = Double(m[2]) ?? -1
            a.shape = "key"; a.to = Double(m[3]) ?? -1; a.color = m[4]
        } else if let m = StudioPhrases.match(#"调整填色\s+"# + name + #"\s+形状\s*"# + f +
                  #"\s+(#[A-Fa-f0-9]{6}(?:[A-Fa-f0-9]{2})?)"#,s) {
            a.preset = shapeFill.rawValue; a.target = m[1]; a.from = Double(m[2]) ?? -1; a.color = m[3]
        } else if let m = StudioPhrases.match(#"调整轮廓\s+"# + name + #"\s+形状\s*"# + f +
                  #"\s+描边\s*(保留|#[A-Fa-f0-9]{6}(?:[A-Fa-f0-9]{2})?)\s+宽\s*(保留|[0-9]{1,3}(?:\.[0-9]{1,5})?)(?:\s+(保持压力比例))?"#,s) {
            guard m[3] != "保留" || m[4] != "保留" else { return nil }
            a.preset = outline.rawValue; a.target = m[1]; a.from = Double(m[2]) ?? -1
            a.shape = m[3] == "保留" ? "width" : m[4] == "保留" ? "color" : "both"
            a.color = m[3] == "保留" ? "" : m[3]; a.size = Double(m[4]) ?? 0
            if !m[5].isEmpty { a.hint = "relative" }
        } else { return nil }
        return Self(rawValue:a.preset)?.valid(a) == true ? a : nil
    }
}

extension StudioPerformance {
    /// Recompute at the actual playhead. Queries are bounded, local, and never
    /// assert provenance: a pose may have been edited manually since baking.
    static func read(_ action:ActionSpec, in p:Project, at time:Double) -> String? {
        let t = time.isFinite ? max(0,min(time,p.duration)) : 0
        let clock = p.frameClock
        let n = max(1,clock.count(seconds:p.duration) ?? 1)
        let frame = min(n-1,Int(exactly:floor(t * p.frameRate + 1e-7)) ?? 0)
        switch action.shape {
        case "sampling":
            let tc = clock.timecode(frame)
            return "\(clock.label) fps · \(n) 帧 · 保留原秒数\n当前画面 \(frame) / \(n-1) · 时间码 \(tc)" +
                (p.filmMaster == nil ? "" : "\n存在母片剪辑，采样率锁定。")
        case "mouth_tracks":
            var lines = ["口型候选 · 第 \(frame) 帧 · 普通切换组（受驱动时不可写）"]
            for layer in p.layers.lazy.filter(MouthCorrection.isCandidate).prefix(24) {
                let track = layer.anim.switchIndex
                let slots = layer.childIDs.prefix(24).enumerated().map {
                    "\($0.offset)=" + StudioDiscovery.label(p.layer($0.element)?.name ?? "?")
                }
                let changes = track.keys.prefix(48).map { k in
                    let f = Int(exactly:(k.time*p.frameRate).rounded()) ?? -1
                    let v = Int(exactly:k.value) ?? -1
                    return "\(f)→\(v)"
                }
                let value = Int(exactly:track.value(at:t)) ?? -1
                lines.append(StudioDiscovery.label(layer.name) + " · 当前槽 \(value) · \(track.keys.count) 切点")
                lines.append(slots.joined(separator:"、") + (layer.childIDs.count > 24 ? "…" : ""))
                if !changes.isEmpty { lines.append(changes.joined(separator:"、") + (track.keys.count > 48 ? "…" : "")) }
            }
            return lines.count == 1 ? "无普通口型候选。请先创建切换组并添加至少两张子图。" : lines.joined(separator:"\n")
        case "gait_pose":
            let pose = Pose(project:p,time:t)
            var lines = ["第 \(frame) 帧 · 世界坐标，最多列出 96 根骨骼。朝向与落地须对照原画复核。"]
            for b in p.bones.prefix(96) {
                let parent = p.bone(b.parentID).map { StudioDiscovery.label($0.name) } ?? "根"
                let start = pose.boneHead(b), end = pose.boneTail(b)
                lines.append(StudioDiscovery.label(b.name) + " ← " + parent +
                             String(format:" · (%.2f,%.2f) → (%.2f,%.2f)",start.x,start.y,end.x,end.y) +
                             " · 旋转键 \(b.anim.rotation.keys.count)")
            }
            return lines.joined(separator:"\n")
        case "layer_effects":return StudioLayerEffect.report(p,at:t,frame:frame)
        case "outlines":
            var lines = ["轮廓 · 静态源画，形状从 0 起（最多列出 32 层，每层 24 项）"]
            for layer in p.layers.lazy.filter({ $0.art != nil && $0.kind == .vector }).prefix(32) {
                guard let art = layer.art else { continue }
                lines.append(StudioDiscovery.label(layer.name) + " · \(art.shapes.count) 形状 · \(layer.pointAnimation?.keys.count ?? 0) 个点键")
                for (i,s) in art.shapes.prefix(24).enumerated() {
                    let commands = s.commands.count
                    lines.append("\(i) · 描边 \(s.strokeHex ?? "无") · 宽 \(s.strokeWidth) px · \(commands) 条路径命令")
                    if s.hasPointLabels {
                        lines.append(pointLabels(s,index:i))
                    }
                }
            }
            return lines.joined(separator:"\n")
        default: return nil
        }
    }
    private static func pointLabels(_ s:VectorShape,index:Int) -> String {
        var items = ["形状\(index)"]
        if let hidden = s.hiddenAnchors { items.append("隐藏锚点 \(hidden.prefix(16))" + (hidden.count > 16 ? "…" : "")) }
        if let slots = s.pointJunctions {
            let pairs = slots.keys.sorted().prefix(16).map { "\($0)→J\(slots[$0] ?? 0)" }
            items.append("联动 " + pairs.joined(separator:",") + (slots.count > 16 ? "…" : ""))
        }
        return items.joined(separator:" · ")
    }
    static func hints(_ p:Project) -> [String] {
        var result = ["project_frame_rate=\(p.frameClock.label), count=\(p.frameClock.count(seconds:p.duration) ?? 0), rate_locked_by_master=\(p.filmMaster != nil)"]
        for layer in p.layers.lazy.filter({$0.art?.hasPointLabels == true}).prefix(3) {
            guard let art = layer.art else { continue }
            let entries = art.shapes.enumerated().lazy.filter { $0.element.hasPointLabels }.prefix(4)
            let labels = entries.map { pointLabels($0.element,index:$0.offset) }.joined(separator:"；")
            result.append("point_editor " + StudioDiscovery.label(layer.name) + ": " + String(labels.prefix(320)))
        }
        for layer in p.layers.lazy.filter(MouthCorrection.isCandidate).prefix(4) {
            let names = layer.childIDs.prefix(12).map { StudioDiscovery.label(p.layer($0)?.name ?? "?") }
            result.append("switch candidate \(StudioDiscovery.label(layer.name)) child names from slot 0: " + names.joined(separator:","))
        }
        return result
    }
}

/// Color/size/offset keys live on the document clock, independent of shape
/// stroke width, shutter blur and depth of field. One action = one channel.
enum StudioLayerEffect:String,CaseIterable,StudioOperation {
    case key = "layer_fx"
    var title:String { "图层效果键" }
    var spec:String {
        "target one exact writable vector/image/text layer. from absolute zero-based project frame. shape shadow|glow|outline|blur. text linear|smooth|hold for outgoing interpolation, or off (disable here), remove (delete one key; both require exact request). Always supply from,size,x,y. size radius in px: shadow/blur 0..64, glow 0.1..64, outline 0.1..32. x,y -128..128 shadow offset; otherwise both 0. color #RRGGBB[AA] except blur. For off/remove supply size=x=y=0 and no color. Independent tracks, old static state before first key. Inspect via inspect_stage shape layer_effects."
    }
    var requiredNumbers:[ActionSpec.CodingKeys] { [.from,.size,.x,.y] }
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { a.text == "off" || a.text == "remove" }
    func prerequisite(in p:Project) -> String? {
        p.layers.contains { p.mayKeyEffect($0) } ? nil : "needs_writable_drawable"
    }
    func detail(_ a:ActionSpec,result:String) -> String { result }
    func valid(_ a:ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target),
              StudioSuite.integer(a.from,0...(FrameClock.maxProductionFrames-1)), let slot = LayerEffects.Slot(rawValue:a.shape) else { return false }
        var c = ActionSpec()
        c.preset = rawValue; c.target = a.target; c.shape = a.shape; c.from = a.from; c.text = a.text
        if requiresExactRequest(a) { return c == a }
        guard let mode = LayerEffects.Segment(rawValue:a.text) else { return false }
        let key = LayerEffects.Key(slot:slot,time:0,mode:mode,enabled:slot != .blur || a.size > 0,
                                   radius:a.size,color:a.color,offset:Vec2(a.x,a.y))
        c.size = a.size; c.x = a.x; c.y = a.y; c.color = a.color
        return key.valid && a == c
    }
    func apply(_ a:ActionSpec,at t:Double,in p:inout Project) -> (end:Double,status:String) {
        let invalid = (t,"bad " + rawValue)
        guard valid(a), t.isFinite, (0...p.duration).contains(t),
              let slot = LayerEffects.Slot(rawValue:a.shape), let layer = StudioActions.exactLayer(a.target,in:p),
              let count = p.frameClock.count(seconds:p.duration), Int(a.from) < count else { return invalid }
        let time = p.frameClock.seconds(Int(a.from))
        var draft = p
        var key = layer.effectSettings.sampled(at:time).state(slot,at:time,mode:.hold)
        let description:String
        if let mode = LayerEffects.Segment(rawValue:a.text) {
            key = .init(slot:slot,time:time,mode:mode,enabled:slot != .blur || a.size > 0,radius:a.size,
                        color:a.color,offset:Vec2(a.x,a.y))
            let delta = slot == .shadow ? " · 偏移 (\(a.x), \(a.y))" : ""
            description = "\(a.size) px \(a.color)" + delta + " · " + mode.label
        } else {
            key.enabled = false
            if slot == .blur { key.radius = 0 }
            description = a.text == "remove" ? "仅移除此键，保留其他轨" : "从此处关闭"
        }
        do {
            try draft.changeLayerEffect(layer.id,at:time) { try $0.put(key,remove:a.text == "remove") }
            guard draft != p else { return invalid }
        } catch { return invalid }
        p = draft
        return (t,"第 \(Int(a.from)) 帧 · \(slot.label) · \(description)")
    }
    static func command(_ s:String) -> ActionSpec? {
        let head = #"图层效果键\s+([^,，、;/\\；\n]{1,80}?)\s+([0-9]{1,6})帧\s+(阴影|发光|描边|模糊)\s+"#
        let size = #"([0-9]{1,3}(?:\.[0-9]{1,5})?)"#
        let offset = #"([+-]?[0-9]{1,3}(?:\.[0-9]{1,5})?)"#
        let suffix = "(?:偏移" + offset + "[,，]" + offset + #"\s+)?(线性|缓入缓出|保持)"#
        let paint = size + #"(?:\s+(#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?))?\s+"# + suffix
        guard s.hasPrefix("图层效果键"),
              let m = StudioPhrases.match(head + "(?:(关闭|删除)|" + paint + ")",s),
              let slot = LayerEffects.Slot.allCases.first(where:{ $0.label == m[3] }) else { return nil }
        var a = ActionSpec()
        a.preset = key.rawValue; a.target = m[1]; a.from = Double(m[2]) ?? -1; a.shape = slot.rawValue
        if m[4].isEmpty {
            guard (slot == .shadow) == !m[7].isEmpty else { return nil }
            a.size = Double(m[5]) ?? -1; a.color = m[6]; a.x = Double(m[7]) ?? 0; a.y = Double(m[8]) ?? 0
            a.text = LayerEffects.Segment.allCases.first { $0.label == m[9] }?.rawValue ?? ""
        } else { a.text = m[4] == "关闭" ? "off" : "remove" }
        return key.valid(a) ? a : nil
    }
    static func report(_ p:Project,at t:Double,frame:Int) -> String {
        var lines = ["图层效果 · 第 \(frame) 帧 · 显示前 48 个含效果的图层，键数按独立通道统计。"]
        for layer in p.layers.lazy.filter({ $0.effectSettings.isActive }).prefix(48) {
            let e = layer.effectSettings.sampled(at:t)
            let detail = LayerEffects.Slot.allCases.map { slot -> String in
                let k = e.state(slot,at:t)
                let count = e.keys?.filter { $0.slot == slot }.count ?? 0
                let delta = slot == .shadow ? String(format:" (%g,%g)",k.offset.x,k.offset.y) : ""
                let value = k.enabled ? String(format:"%g px ",k.radius) + k.color + delta : "关"
                return "\(slot.label) \(value) · \(count) 键"
            }
            let status = p.mayKeyEffect(layer) ? "" : "（只读）"
            lines.append(StudioDiscovery.label(layer.name) + status + "：" + detail.joined(separator:"，"))
        }
        return lines.joined(separator:"\n")
    }
}
