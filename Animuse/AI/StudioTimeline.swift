import Foundation

/// Static edits to saved playback settings and authored frame columns. Unlike
/// editor_desk/view_*, these must use the project review and history stack.
/// The user's transient selection is deliberately never a model wildcard.
enum StudioTimeline: String, CaseIterable, StudioOperation {
    case autoFreeze = "auto_freeze", pose = "pose_key", hold = "pose_hold"
    case sequence = "sequence_layer"
    case range = "timeline_range", full = "timeline_full", loop = "timeline_loop"
    case add = "column_add", move = "column_move", copy = "column_copy", delete = "column_delete"

    var title: String {
        switch self {
        case .autoFreeze: return "自动冻结"
        case .pose: return "姿势打键"
        case .hold: return "区间定姿"
        case .sequence: return "时间块"
        case .range: return "预览区间"
        case .full: return "预览全片"
        case .loop: return "预览循环"
        case .add: return "新增键列"
        case .move: return "移动键列"
        case .copy: return "复制键列"
        case .delete: return "删除键列"
        }
    }
    private static let columnSpec = "shape bone|layer and target comma-separated exact names (1..32); or shape all|camera|bones|layers and target timeline. from zero-based project frame. "
    var spec: String {
        switch self {
        case .autoFreeze: return "Exact 自动冻结 开启|关闭 only. target timeline, hint on|off. Persist on this project. Future pose edits also key the actor's editable controls."
        case .pose: return "Exact 姿势打键 only. target exact bone; shape rotation|x|y|scaleX|scaleY; from zero-based frame; value degrees ±180, offsets ±800 px or scale 0.1..3. Auto Freeze also keys the active character."
        case .hold: return "Exact 区间定姿 only. target exact bone; from and to inclusive zero-based frames. Replace this FK character's animation inside range by its first pose; resume at next frame."
        case .sequence: return "Exact 时间块 only. target exact layer name, from=absolute 0-based frame. shape layer|tree to reposition layer or its entire subtree, sync only for an explicit 移动音画 request to move a paired movie with its own stem, linked only on explicit 移动联动组 to include descendants, shared action layers and attached stems, hide|show to set a visibility cut there, remove deletes only that visibility cut. For a visibility edit read back the exact layer/time with inspect_track visibility. Never stretch, split shared actions or publish sound."
        case .range: return "target timeline. from and to inclusive zero-based project frames. Save a preview work area; no trim, playback, or export. Inspect using inspect_stage/timeline_columns."
        case .full: return "target timeline. Remove the preview work area. Does not start playback."
        case .loop: return "target timeline. hint on|off to set the project loop flag (also used by HTML playback). No playback or export."
        case .add: return Self.columnSpec + "Freeze editable transform channels only; preserve curves and existing keys. No switch drawings."
        case .move: return Self.columnSpec + "Only on exact 移动键列. value source frame COUNT 1..12000, to destination FIRST frame. Move grid-aligned scalar and switch keys, no overwrite."
        case .copy: return Self.columnSpec + "Only on exact 复制键列. value source frame COUNT 1..12000, to destination FIRST frame. Independent grid-aligned scalar and switch keys, no overwrite."
        case .delete: return Self.columnSpec + "Only on exact 删除键列. value source frame COUNT 1..12000. Delete grid-aligned scalar and switch keys (not drawings, time, sound or subframes)."
        }
    }
    var requiredNumbers: [ActionSpec.CodingKeys] {
        switch self {
        case .pose: return [.from,.value]
        case .range,.hold: return [.from,.to]
        case .autoFreeze,.full,.loop: return []
        case .add,.sequence: return [.from]
        case .move,.copy: return [.from,.value,.to]
        case .delete: return [.from,.value]
        }
    }
    func requiresExactRequest(_ a:ActionSpec) -> Bool {
        [.autoFreeze,.pose,.hold,.move,.copy,.delete,.sequence].contains(self) || (self == .add && ["bones","layers","all"].contains(a.shape))
    }
    func timed(_ mode:String) -> Bool { false }
    func detail(_ a:ActionSpec,result:String) -> String { result }
    func prerequisite(in p:Project) -> String? {
        guard let count = p.frameClock.count(seconds:p.duration), (1...864000).contains(count), (1...240).contains(p.fps)
        else { return "needs_frame_grid" }
        if self == .full && p.previewRange == nil { return "no_preview_range" }
        return nil
    }
    func valid(_ a:ActionSpec) -> Bool {
        guard a.preset == rawValue else { return false }
        var canonical = ActionSpec()
        canonical.preset = rawValue; canonical.target = "timeline"
        let frames = 0...863999
        switch self {
        case .full: break
        case .sequence:
            guard StudioSuite.validName(a.target), a.target.count <= 80, StudioSuite.integer(a.from,frames),
                  LayerSequencer.Command(rawValue:a.shape) != nil else { return false }
            canonical.target = a.target; canonical.from = a.from; canonical.shape = a.shape
        case .range:
            guard StudioSuite.integer(a.from,frames), StudioSuite.integer(a.to,frames), a.from <= a.to else { return false }
            canonical.from = a.from; canonical.to = a.to
        case .pose,.hold:
            guard StudioSuite.validName(a.target), a.target.count <= 80, StudioSuite.integer(a.from,frames) else { return false }
            canonical.target = a.target; canonical.from = a.from
            if self == .pose {
                guard let prop = BoneProperty(rawValue:a.shape), prop.range.contains(a.value) else { return false }
                canonical.shape = a.shape; canonical.value = a.value
            } else {
                guard StudioSuite.integer(a.to,frames), a.from < a.to else { return false }
                canonical.to = a.to
            }
        case .autoFreeze,.loop:
            guard a.hint == "on" || a.hint == "off" else { return false }
            canonical.hint = a.hint
        case .add,.move,.copy,.delete:
            guard StudioSuite.integer(a.from,frames) else { return false }
            canonical.from = a.from; canonical.shape = a.shape
            switch a.shape {
            case "camera","all","layers","bones": break
            case "layer","bone":
                guard a.target.utf8.count <= 512 else { return false }
                let names = StudioSuite.names(a.target)
                guard (1...32).contains(names.count), names.joined(separator:",") == a.target,
                      names.allSatisfy({ StudioSuite.validName($0) && $0.count <= 80 }),
                      Set(names.map(TargetResolver.normalize)).count == names.count else { return false }
                canonical.target = a.target
            default: return false
            }
            if self != .add {
                guard StudioSuite.integer(a.value,1...12000), a.value+a.from <= 864000 else { return false }
                canonical.value = a.value
            }
            if self == .move || self == .copy {
                guard StudioSuite.integer(a.to,frames), a.to != a.from, a.to+a.value <= 864000 else { return false }
                canonical.to = a.to
            }
        }
        return canonical == a
    }
    private static func scope(_ a:ActionSpec,in p:Project) throws -> TimelineEditing.ColumnScope {
        switch a.shape {
        case "all": return .all
        case "bones": return .bones
        case "layers": return .layers
        case "camera": return .camera
        case "bone","layer":
            let names = StudioSuite.names(a.target)
            let ids: [UUID] = names.compactMap { name in
                a.shape == "bone" ? StudioActions.exactBone(name,in:p)?.id : StudioActions.exactLayer(name,in:p)?.id
            }
            guard names.count == ids.count, Set(ids).count == ids.count else { throw TimelineEditing.ColumnProblem.missing }
            return a.shape == "bone" ? .bone(ids) : .layer(ids)
        default: throw TimelineEditing.ColumnProblem.missing
        }
    }
    func apply(_ a:ActionSpec,at t:Double,in p:inout Project) -> (end:Double,status:String) {
        let bad = "bad " + rawValue
        guard valid(a), t.isFinite, t >= 0, t <= p.duration, prerequisite(in:p) == nil else { return (t,bad) }
        var draft = p
        let detail:String
        do {
            switch self {
            case .autoFreeze:
                draft.autoFreezePoses = a.hint == "on" ? true : nil
                detail = draft.autoFreezePoses == true
                    ? "已开启 · 主时间轴改一根骨时，也为同角色可编辑通道打键"
                    : "已关闭 · 已生成的姿势键会保留"
            case .pose,.hold:
                guard let bone = StudioActions.exactBone(a.target,in:p) else { throw PoseKeys.Problem.unavailable }
                let first = Int(a.from)
                if self == .pose {
                    guard let count = p.frameClock.count(seconds:p.duration), first < count,
                          let prop = BoneProperty(rawValue:a.shape) else { throw PoseKeys.Problem.range }
                    let r = try PoseKeys.write([.init(bone.id,prop,a.value)],at:p.frameClock.seconds(first),in:&draft)
                    detail = "\(bone.name) · 第 \(first) 帧 \(prop.title) = \(a.value) · " + r.detail
                } else {
                    let frames = Project.PreviewRange(first:first,last:Int(a.to))
                    let r = try PoseKeys.hold(bone.id,frames:frames,in:&draft)
                    detail = "\(bone.name) 所在角色 · \(frames.label) 按首帧覆盖 · " + r.detail
                }
            case .sequence:
                guard let layer = StudioActions.exactLayer(a.target,in:p), let command = LayerSequencer.Command(rawValue:a.shape)
                else { throw LayerSequencer.Problem.target }
                detail = try LayerSequencer.apply(command,layer:layer.id,frame:Int(a.from),in:&draft)
            case .range,.full:
                let range:Project.PreviewRange? = self == .full ? nil : .init(first:Int(a.from),last:Int(a.to))
                try draft.setPreviewRange(range)
                detail = "\(p.previewRange?.label ?? "全片") → \(range?.label ?? "全片") · 含首尾，仅限制编辑预览，不裁剪输出"
            case .loop:
                draft.loop = a.hint == "on"
                detail = (draft.loop ? "循环" : "单次") + " · 作用于工程预览和 HTML 播放，不会开始播放或导出"
            case .add,.move,.copy,.delete:
                let source = Int(a.from), count = self == .add ? 1 : Int(a.value)
                let edit:TimelineEditing.ColumnEdit
                if self == .add { edit = .add }
                else if self == .copy { edit = .copy(Int(a.to)) }
                else if self == .move { edit = .move(Int(a.to)) }
                else { edit = .delete }
                let scope = try Self.scope(a,in:p)
                let report = try TimelineEditing.editColumns(edit,scope:scope,first:source,count:count,in:&draft)
                let whereTo = self == .move || self == .copy ? " → \(Int(a.to)) 帧起" : ""
                let group = Self.labels[a.shape] ?? a.shape
                detail = "\(group) · \(source) 帧起共 \(count) 帧\(whereTo) · \(report.rows) 条轨道 · \(report.changed) 个键" +
                    (report.skipped == 0 ? "" : " · 跳过 \(report.skipped) 条受控或不可无损拆分的通道") +
                    (self == .add ? " · 仅记录变换" : " · 不移动帧间键或声音")
            }
            guard draft != p || self == .autoFreeze else { return (t,bad) }
            try ProjectFile.validate(draft)
        } catch { return (t,bad + ": " + error.localizedDescription) }
        p = draft
        return (t,detail)
    }
    static func previewTime(_ a:ActionSpec,in p:Project) -> Double? {
        guard let op = Self(rawValue:a.preset), op.valid(a) else { return nil }
        switch op {
        case .autoFreeze: return nil
        case .hold: return p.frameClock.seconds(Int((a.from+a.to)/2))
        case .full,.loop: return p.previewTimes?.start ?? 0
        case .move,.copy: return p.frameClock.seconds(Int(a.to))
        default: return p.frameClock.seconds(Int(a.from))
        }
    }
}

extension StudioTimeline {
    static let examples = """
    检查时间轴键列（本机检查当前帧） / 检查播放头
    自动冻结 开启；姿势打键 左腿 第20帧 旋转 25；姿势打键 左臂 第40帧 Y -32
    姿势打键也支持 X、缩放X、缩放Y。自动冻结 关闭 不移除已有键。
    区间定姿 左臂 20到27帧（覆盖同一自由骨架的区间动作，下一帧接回）
    时间块 主角 移动整组 8帧；时间块 飞鸟 移动单层 15帧
    时间块 飞鸟 隐藏 24帧；时间块 飞鸟 显示 36帧；时间块 飞鸟 删除显隐键 36帧
    时间块 电影片段 1 移动音画 10帧（同移配对原声，待手动应用混音）
    时间块 晨星 移动联动组 4帧（含下级、共享曲线、共享动作的关联图层与配对原声，确认前检查同移名单）
    时间块使用绝对起帧。可先单独发送「检查图层 飞鸟」查看起点、显隐切点。
    预览区间 12到47帧；预览循环 开启
    预览全片；预览循环 关闭
    新增键列 图层 近景,远景 12帧；新增键列 相机 12帧
    移动键列 全部 12帧起 1帧 到18帧
    复制键列 骨骼 左臂,右臂 6帧起 4帧 到24帧
    删除键列 全部图层 24帧起 2帧
    范围：全部、相机、全部骨骼、全部图层、骨骼 名称列表、图层 名称列表。帧号从零起；帧间键不参加整列移动。
    """
    static let labels = ["camera":"相机","bones":"全部骨骼","layers":"全部图层","all":"全部","bone":"骨骼","layer":"图层"]
    static func matchesVocabulary(_ text:String) -> Bool {
        allCases.contains { text.contains($0.title) || text.contains($0.rawValue) }
    }
    static func command(_ s:String) -> ActionSpec? {
        guard matchesVocabulary(s) else { return nil }
        var a = ActionSpec(); a.target = "timeline"
        if s == "预览全片" { a.preset = full.rawValue }
        else if let m = StudioPhrases.match(#"时间块\s+([^/\\;；\n]{1,80}?)\s+(移动单层|移动整组|移动音画|移动联动组|隐藏|显示|删除显隐键)\s*(?:到|至)?第?([0-9]{1,6})\s*帧"#,s),
                let op = LayerSequencer.Command.allCases.first(where:{ $0.title == m[2] }) {
            a.preset = sequence.rawValue; a.target = m[1]; a.shape = op.rawValue; a.from = Double(m[3]) ?? -1
        }
        else if let m = StudioPhrases.match(#"自动冻结\s+(开启|关闭)"#,s) {
            a.preset = autoFreeze.rawValue; a.hint = m[1] == "开启" ? "on" : "off"
        } else if let m = StudioPhrases.match(#"姿势打键\s+([^/\\;；\n]{1,80}?)\s+第?([0-9]{1,6})\s*帧\s+(旋转|X|Y|缩放X|缩放Y)\s+(-?[0-9]{1,4}(?:\.[0-9]{1,8})?)"#,s) {
            let props = ["旋转":"rotation","x":"x","y":"y","缩放x":"scaleX","缩放y":"scaleY"]
            guard let prop = props[m[3].lowercased()], let value = Double(m[4]) else { return nil }
            a.preset = pose.rawValue; a.target = m[1]; a.from = Double(m[2]) ?? -1
            a.shape = prop; a.value = value
        } else if let m = StudioPhrases.match(#"区间定姿\s+([^/\\;；\n]{1,80}?)\s+([0-9]{1,6})\s*帧?\s*(?:到|至|–|-)\s*([0-9]{1,6})\s*帧"#,s) {
            a.preset = hold.rawValue; a.target = m[1]; a.from = Double(m[2]) ?? -1; a.to = Double(m[3]) ?? -1
        } else if let m = StudioPhrases.match(#"预览区间\s+([0-9]{1,6})\s*帧?\s*(?:到|至|–|-)\s*([0-9]{1,6})\s*帧"#,s) {
            a.preset = range.rawValue; a.from = Double(m[1]) ?? -1; a.to = Double(m[2]) ?? -1
        } else if let m = StudioPhrases.match(#"预览循环\s+(开启|关闭)"#,s) {
            a.preset = loop.rawValue; a.hint = m[1] == "开启" ? "on" : "off"
        } else {
            // A group cannot have a name: an optional name here also swallowed
            // "12帧起" as a name, treating the frame count as the source.
            let verb = #"(新增键列|移动键列|复制键列|删除键列)\s+"#
            let frames = #"\s+([0-9]{1,6})\s*帧(?:起\s*([0-9]{1,5})\s*帧)?(?:\s*(?:到|至)\s*([0-9]{1,6})\s*帧)?"#
            guard let m = StudioPhrases.match(verb + #"(全部骨骼|全部图层|全部|相机)()"# + frames,s)
                        ?? StudioPhrases.match(verb + #"(骨骼|图层)\s+([^/\\;；\n]{1,512}?)"# + frames,s),
                  let op = allCases.first(where:{ $0.title == m[1] }),
                  let scope = labels.first(where:{ $0.value == m[2] })?.key,
                  (scope == "bone" || scope == "layer") == !m[3].isEmpty,
                  (op == .add) == m[5].isEmpty, (op == .copy || op == .move) == !m[6].isEmpty else { return nil }
            a.preset = op.rawValue; a.shape = scope
            if !m[3].isEmpty { a.target = StudioSuite.names(m[3]).joined(separator:",") }
            a.from = Double(m[4]) ?? -1
            if !m[5].isEmpty { a.value = Double(m[5]) ?? -1 }
            if !m[6].isEmpty { a.to = Double(m[6]) ?? -1 }
        }
        return Self(rawValue:a.preset)?.valid(a) == true ? a : nil
    }
    static func hints(_ p:Project) -> [String] {
        ["preview_work_area=" + (p.previewRange.map { "\($0.first)...\($0.last)" } ?? "full") +
            " auto_freeze=\(p.autoFreezePoses == true) loop=\(p.loop), frame_grid=\(p.frameClock.label), frames=\(p.frameClock.count(seconds:p.duration) ?? 0)"]
    }
    static func read(_ action:ActionSpec,in p:Project,at time:Double) -> String? {
        guard action.shape == "timeline_columns" else { return nil }
        let total = p.frameClock.count(seconds:p.duration) ?? 1
        let index = max(0,min(total-1,Int(exactly:floor(time*p.frameRate + 1e-7)) ?? 0))
        let anchor = p.frameClock.seconds(index)
        var lines = ["\(p.frameClock.label) fps · 第 \(index) 帧 · \(p.frameClock.timecode(index))",
                     "自动冻结：" + (p.autoFreezePoses == true ? "开启" : "关闭"),
                     "预览：" + (p.previewRange?.label ?? "全片") + (p.loop ? " · 循环" : " · 单次")]
        var count = 0
        for row in TimelineEditing.channels(in:p) {
            guard let k = row.track(in:p)?.key(at:anchor,tolerance:TimelineEditing.epsilon) else { continue }
            count += 1
            guard count <= 48 else { continue }
            let name:String
            switch row {
            case .layer(let id,let prop): name = "图层 " + StudioDiscovery.label(p.layer(id)?.name ?? "?") + "." + prop.rawValue
            case .switchLayer(let id): name = "切换 " + StudioDiscovery.label(p.layer(id)?.name ?? "?")
            case .bone(let id,let prop): name = "骨骼 " + StudioDiscovery.label(p.bone(id)?.name ?? "?") + "." + prop.rawValue
            case .camera(let prop): name = "相机." + prop.rawValue
            }
            let tint = k.editorialLabel.map { " · " + $0.title + "色" } ?? ""
            let mute = row.track(in:p)?.isMuted == true ? " · 已静音" : ""
            lines.append("\(name) = \(k.value) · \(k.easing.rawValue)" + tint + mute)
        }
        lines.append("共 \(count) 个整帧键 · 最多列出 48 个。")
        return lines.joined(separator:"\n")
    }
}
