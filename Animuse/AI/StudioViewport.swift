import Foundation

/// Local transport and editor camera, not the animated camera. Preserve
/// subframes on read; discrete jumps use one exact frame clock.
enum StudioViewport {
    static let modes = ["view_merge","view_expand","view_zero","view_read","view_seek","view_step","view_play","view_pause","view_frame","view_fit","view_column","view_track_find","view_track_show","view_track_seek","view_track_close"]
    static let instructions = """
    - editor_desk viewport, standalone: shape view_merge or view_expand to collapse or expand the filtered key lanes without merging their data, view_zero to toggle between the current time and frame zero, view_read for local snapshot, view_seek with value zero-based displayed frame, view_step with signed integer frame delta; view_play or view_pause for playback; view_frame with x,y absolute canvas centre px, size zoom 0.15..10 rotate degrees -180..180, view_fit to follow preview camera again. view_column with value frame selects existing scalar key column. Reviewed; never edits camera or document.
    - editor_desk view_track_find|view_track_show: hint 轨类(全部|骨骼|图层|相机|曝光|音频|视频|三维|注记|标记|节点|绘制|动作|视角|显隐), target keywords, value page (1-based); view_track_seek same hint/target, value row and from event (both 1-based); view_track_close. Exact standalone track commands only.
    """
    static let examples = """
    检查播放头、跳到第24帧、播放头步进 -1、开始预览播放、暂停预览播放
    画布观察 中心120,90 缩放2 旋转15、画布回正（不改相机）
    选中键列 12帧
    检索轨道 全部 第1页、筛选轨道 音频 雨、定位轨道 曝光 眼神 第1轨 第2处、关闭轨道筛选
    """
    static let trackWords = ["检索轨道","筛选轨道","定位轨道","关闭轨道筛选","view_track_"]
    static let words = trackWords + ["合并显示通道","展开显示通道","切换零帧","检查播放头","跳到第","播放头步进","预览播放","画布观察","画布回正","选中键列","view_seek","view_step","view_column","view_frame"]
    static func mentions(_ text:String) -> Bool {
        words.contains(where:text.contains) || text.contains("playhead")
    }
    enum Request: Equatable {
        case tracks(TimelineFinder.Query, page:Int, inspect:Bool)
        case locate(TimelineFinder.Query, row:Int, event:Int)
        case closeTracks
        case merged(Bool), zero, inspect, seek(Int), step(Int), playback(Bool), frame(Vec2, Double, Double), fit, column(Int)
    }
    struct Proposal {
        let request: Request
        let from: Double, to: Double
        let center: Vec2?
        let zoom: Double, rotation: Double
        let keys: Set<TimelineKey>
        let browserID: UUID?
        let explanation: String
    }
    static func required(_ shape:String) -> [ActionSpec.CodingKeys] {
        switch shape {
        case "view_track_seek": return [.value,.from]
        case "view_seek","view_step","view_column","view_track_find","view_track_show": return [.value]
        case "view_frame": return [.x,.y,.size,.rotate]
        default: return []
        }
    }
    static func decode(_ a:ActionSpec) -> Request? {
        var c = StudioDesk.action(a.shape)
        let result: Request
        switch a.shape {
        case "view_track_close": result = .closeTracks
        case "view_track_find","view_track_show","view_track_seek":
            guard let family = TimelineFinder.Family(rawValue:a.hint),
                  let n = Int(exactly:a.value), (1...9_999_999).contains(n) else { return nil }
            let query = TimelineFinder.Query(family:family,text:a.target)
            guard query.valid else { return nil }
            c.hint = a.hint; c.target = a.target; c.value = a.value
            if a.shape == "view_track_seek" {
                guard let event = Int(exactly:a.from), (1...9_999_999).contains(event) else { return nil }
                c.from = a.from
                result = .locate(query,row:n,event:event)
            } else {
                result = .tracks(query,page:n,inspect:a.shape == "view_track_find")
            }
        case "view_merge","view_expand": result = .merged(a.shape == "view_merge")
        case "view_zero": result = .zero
        case "view_read": result = .inspect
        case "view_play","view_pause": result = .playback(a.shape == "view_play")
        case "view_fit": result = .fit
        case "view_seek","view_column":
            guard let frame = Int(exactly:a.value), (0...863999).contains(frame) else { return nil }
            c.value = a.value; result = a.shape == "view_seek" ? .seek(frame) : .column(frame)
        case "view_step":
            guard let offset = Int(exactly:a.value), offset != 0, (-864000...864000).contains(offset) else { return nil }
            c.value = a.value; result = .step(offset)
        case "view_frame":
            guard abs(a.x) <= 100000, abs(a.y) <= 100000, (0.15...10).contains(a.size), abs(a.rotate) <= 180 else { return nil }
            c.x = a.x; c.y = a.y; c.size = a.size; c.rotate = a.rotate
            result = .frame(Vec2(a.x,a.y),a.size,a.rotate)
        default: return nil
        }
        return c == a ? result : nil
    }
    static func command(_ text:String) -> ActionSpec? {
        if text == "关闭轨道筛选" { return StudioDesk.action("view_track_close") }
        if let m = StudioPhrases.match(#"(检索轨道|筛选轨道)\s+(\S+)(?:\s+(.+?))?(?:\s+第([0-9]{1,7})页)?"#,text) {
            var term = m[3], page = m[4]
            if page.isEmpty, let suffix = StudioPhrases.match(#"第([0-9]{1,7})页"#,term) {
                page = suffix[1]; term = ""
            }
            guard !term.contains("第") || !term.contains("页") else { return nil }
            var a = StudioDesk.action(m[1] == "检索轨道" ? "view_track_find" : "view_track_show",target:term,hint:m[2])
            a.value = page.isEmpty ? 1 : Double(page) ?? .nan
            return a
        }
        if let m = StudioPhrases.match(#"定位轨道\s+(\S+)(?:\s+(.+?))?\s+第([0-9]{1,7})轨\s+第([0-9]{1,7})处"#,text) {
            var a = StudioDesk.action("view_track_seek",target:m[2],hint:m[1])
            a.value = Double(m[3]) ?? .nan; a.from = Double(m[4]) ?? .nan
            return a
        }
        let exact = ["合并显示通道":"view_merge","展开显示通道":"view_expand","切换零帧":"view_zero","检查播放头":"view_read","画布回正":"view_fit","开始预览播放":"view_play","暂停预览播放":"view_pause"]
        if let key = exact[text] { return StudioDesk.action(key) }
        if let m = StudioPhrases.match(#"(跳到第|选中键列)\s*([0-9]{1,6})\s*帧"#,text) {
            var a = StudioDesk.action(m[1] == "跳到第" ? "view_seek" : "view_column")
            a.value = Double(m[2]) ?? .nan; return a
        }
        if let m = StudioPhrases.match(#"播放头步进\s+([+-]?[0-9]{1,6})"#,text) {
            var a = StudioDesk.action("view_step"); a.value = Double(m[1]) ?? .nan; return a
        }
        let n = #"([+-]?[0-9]{1,6}(?:\.[0-9]{1,6})?)"#
        if let m = StudioPhrases.match(#"画布观察\s+中心\s*"# + n + #"\s*[,，]\s*"# + n + #"\s+缩放\s*"# + n + #"\s+旋转\s*"# + n + "°?",text) {
            var a = StudioDesk.action("view_frame")
            a.x = Double(m[1]) ?? .nan; a.y = Double(m[2]) ?? .nan; a.size = Double(m[3]) ?? .nan; a.rotate = Double(m[4]) ?? .nan
            return a
        }
        return nil
    }
    static func refusal() -> PlanSpec {
        var p = PlanSpec(); p.reply = "请单独指定播放头或观察设置，例如「跳到第24帧」「画布回正」「检索轨道 全部」「定位轨道 音频 第1轨 第1处」。"; return p
    }
}
