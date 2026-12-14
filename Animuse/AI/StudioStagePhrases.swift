import Foundation

extension StudioPhrases {
    /// Keep explicitly typed note text on-device, including malformed attempts.
    /// This check happens before model discovery in the chat controller.
    static func containsLiteralNote(_ text: String) -> Bool {
        let normalized = text.filter { !$0.isWhitespace }
        return (normalized.contains("：") || normalized.contains(":")) &&
            ["审片意见","审片标记","改写注释","新建注释层"].contains(where:normalized.contains)
    }

    /// Seconds on lane ranges and rig cuts are absolute; the binding capture
    /// uses a relative key time. Free text never becomes another inline command.
    static func stageCommand(_ t: String, name: String, time: String) -> ActionSpec? {
        let n = #"([+-]?[0-9]{1,9}(?:\.[0-9]{1,7})?)"#
        let span = #"\s+"# + n + #"秒?\s*(?:到|至)\s*"# + n + #"秒?"#
        let text = #"\s*[：:]\s*(\S(?:.*\S)?)"#
        var a = ActionSpec()
        let group = #"(?:\s+(旋转|平移|缩放|全部))?"#
        let from = #"\s+(延迟|提前)\s*"# + n + #"帧\s+混合\s*"# + n
        if let m = match(#"实时跟随\s*"# + name + #"\s+源\s*"# + name + from + group,t) {
            guard let frames=Double(m[4]), m[3] != "提前" || frames >= 0 else { return nil }
            a.preset = "fk_follow"; a.target = m[1]; a.switchTo = m[2]
            a.from = m[3] == "提前" ? -frames : frames
            a.value = Double(m[5]) ?? .nan; a.shape = FKFollowEdit.Group(label:m[6])?.rawValue ?? ""
            return a
        }
        if let m = match(#"解除实时跟随\s*"# + name + group,t) {
            a.preset = "fk_clear"; a.target = m[1]; a.shape = FKFollowEdit.Group(label:m[2])?.rawValue ?? ""
            return a
        }
        if let m = match(#"针骨半径\s*"# + name + #"\s+源\s*"# + name + #"\s+"# + n,t) {
            a.preset = "local_pin_radius"; a.target = m[1]; a.switchTo = m[2]; a.size = Double(m[3]) ?? .nan; return a
        }
        if let m = match(#"删除针骨\s*"# + name + #"\s+源\s*"# + name,t) {
            a.preset = "local_pin_radius"; a.hint = "remove"; a.target = m[1]; a.switchTo = m[2]; a.size = 0; return a
        }
        if let m = match(time + #"多骨保姿绑定\s*"# + name + #"\s+到\s*([\p{Han}A-Za-z0-9_.·#、,，-]{1,512})"#,t) {
            a.preset = "rig_bind_offset"; a.shape = "smooth"; a.target = m[2]; a.switchTo = m[3]; a.start = Double(m[1]) ?? 0; return a
        }
        if let m = match(time + #"保姿绑定\s*"# + name + #"\s+到\s*"# + name,t) {
            a.preset = "rig_bind_offset"; a.target = m[2]; a.switchTo = m[3]; a.start = Double(m[1]) ?? 0; return a
        }
        if let m = match(#"解除保姿绑定\s*"# + name,t) { a.preset = "rig_unbind_offset"; a.target = m[1]; return a }
        let turn = #"透视转身\s*"# + name + #"\s+到\s*"# + name + span
        let option = #"(?:\s+(允许遮挡|保留动作))?"#
        if let m = match(turn + #"\s+转角\s*"# + n + #"(?:度|°)?\s+交接\s*"# + n + option + option,t) {
            guard m[7].isEmpty || m[7] != m[8] else { return nil }
            if m[7] == "允许遮挡" || m[8] == "允许遮挡" { a.hint = "occlusion" }
            if m[7] == "保留动作" || m[8] == "保留动作" { a.shape = "motion" }
            a.preset = "rig_turn"; a.target = m[1]; a.switchTo = m[2]; a.from = Double(m[3]) ?? .nan
            a.to = Double(m[4]) ?? .nan; a.rotate = Double(m[5]) ?? .nan; a.value = Double(m[6]) ?? .nan; return a
        }
        if let m = match(#"(隐藏|显示)控制骨(分支)?\s+"# + name + #"(?:\s*[,，、]\s*([\p{Han}A-Za-z0-9_.·#、,，-]{1,1024}))?"#,t) {
            guard m[2].isEmpty || m[4].isEmpty else { return nil }
            a.preset = "rig_controls"; a.hint = m[1] == "隐藏" ? "hide" : "show"
            a.target = m[3]; a.switchTo = m[4]; a.shape = m[2].isEmpty ? (m[4].isEmpty ? "single" : "list") : "branch"; return a
        }
        if let m = match(#"移动骨架切点\s*"# + name + span,t) {
            a.preset = "rig_cut_move"; a.target = m[1]; a.from = Double(m[2]) ?? .nan; a.to = Double(m[3]) ?? .nan; return a
        }
        if let m = match(#"删除骨架切点\s*"# + name + #"\s+"# + n + #"秒?"#,t) {
            a.preset = "rig_cut_delete"; a.target = m[1]; a.from = Double(m[2]) ?? .nan; return a
        }
        if let m = match(#"骨架组\s*"# + name + #"\s+默认\s*"# + name,t) {
            a.preset = "rig_initial"; a.target = m[1]; a.switchTo = m[2]; return a
        }
        if let m = match(#"解散骨架组\s*"# + name,t) { a.preset = "rig_dissolve"; a.target = m[1]; return a }
        if let m = match(#"新建骨骼层\s*"# + name + #"\s+根\s*"# + name,t) {
            a.preset = "lane_bone"; a.target = m[1]; a.switchTo = m[2]; return a
        }
        if let m = match(#"新建音频层\s*"# + name + #"\s+片段\s*([0-9]{1,5})"#,t) {
            a.preset = "lane_audio"; a.target = m[1]; a.from = Double(m[2]) ?? .nan; return a
        }
        if let m = match(#"新建注释层\s*"# + name + span + text,t) {
            a.preset = "lane_note"; a.target = m[1]; a.from = Double(m[2]) ?? .nan; a.to = Double(m[3]) ?? .nan; a.text = m[4]; return a
        }
        if let m = match(#"启用(视频|模型)层\s*"# + name,t) {
            a.preset = m[1] == "视频" ? "lane_video" : "lane_mesh"; a.target = m[2]; return a
        }
        if let m = match(#"专用层时段\s*"# + name + span,t) {
            a.preset = "lane_range"; a.target = m[1]; a.from = Double(m[2]) ?? .nan; a.to = Double(m[3]) ?? .nan; return a
        }
        let play = #"专用层播放\s*"# + name + #"\s+偏移\s*"# + n + #"秒?\s+速度\s*"# + n
        if let m = match(play + #"倍?\s+(单次|循环)"#,t) {
            a.preset = "lane_playback"; a.target = m[1]; a.from = Double(m[2]) ?? .nan; a.value = Double(m[3]) ?? .nan
            a.hint = m[4] == "循环" ? "loop" : "once"; return a
        }
        if let m = match(#"(启用|停用)专用层\s*"# + name,t) {
            a.preset = "lane_mute"; a.target = m[2]; a.hint = m[1] == "停用" ? "mute" : "unmute"; return a
        }
        if let m = match(#"改写注释\s*"# + name + text,t) { a.preset = "lane_text"; a.target = m[1]; a.text = m[2]; return a }
        if let m = match(#"解除专用层\s*"# + name,t) { a.preset = "lane_detach"; a.target = m[1]; return a }
        if let m = match(#"审片(?:标记|意见)\s*第?([0-9]{1,8})帧"# + text,t) {
            a.preset = "review_note"; a.target = "timeline"; a.from = Double(m[1]) ?? .nan; a.text = m[2]; return a
        }
        return nil
    }
}
