import Foundation

/// A bounded creative handoff. No arbitrary layer graphs, file paths, URLs or executable instructions.
struct ShortFilmDraft: Codable, Equatable, Sendable {
    var title: String
    var synopsis: String
    var duration: Double
    var character: String
    var shots: [ShortFilmShot]
    /// Absent in v1 storyboards, which always use a portrait 30 fps timeline.
    var format: String? = nil
    /// Optional in imported boards. The author may explicitly hold the first location.
    var continuity: String? = nil
    /// A direction for the local composer, not a request to synthesize or upload speech.
    var scoreStyle: String? = nil
}

struct ShortFilmShot: Codable, Equatable, Sendable {
    var title: String
    var duration: Double
    var look: String
    var motion: String
    var camera: String
    var subtitle: String
    var narration: String
    /// Shot scale and screen position are independent of how the lens moves.
    var framing: String? = nil
    var blocking: String? = nil
    /// The actor's view, independent of both camera movement and screen position.
    var characterView: String? = nil
    /// Optional secondary intention. It never takes ownership of the legs or voice.
    var acting: String? = nil
    /// Placement relative to this shot, so a cut edit still keeps the beat in bounds.
    var actingTiming: String? = nil
}

enum ShortFilmDirector {
    static let secondsRange: ClosedRange<Double> = 10...30
    static let shotRange: ClosedRange<Int> = 3...6
    static let minimumShotSeconds: Double = 1.5
    static let titleLimit = 24, synopsisLimit = 100, shotTitleLimit = 16
    static let subtitleLimit = 24, narrationLimit = 48
    static let formats = ["portrait", "cinema"]
    static let framings = ["auto", "establish", "medium", "detail"]
    static let blockings = ["auto", "left", "center", "right"]
    static let characterViews = ["auto", "front", "profile"]
    static let continuities = ["auto", "linked", "independent"]
    static let scoreStyles = ["auto", "ambient", "tension", "warm"]
    static let actings = FilmActing.Intention.allCases.map(\.rawValue)
    static let actingTimings = ["middle", "early", "late"]


    static func frameRate(for format: String?) -> Int { format == "cinema" ? 24 : 30 }

    /// Visual and musical reactions share the same *frame*, even after trimming a cut.
    static func actingPeak(for timing: String?) -> Double {
        switch timing {
        case "early": return 0.30
        case "late": return 0.70
        default: return 0.50
        }
    }

    private enum Motion: String, CaseIterable {
        case wave, nod, shake, tilt, jump, walk, run, dance, bounce, point, clap, surprise, think
        var travels: Bool { self == .walk || self == .run }
    }
    private enum Camera: String, CaseIterable {
        case wide, push, pull, pan_left, pan_right, close
    }
    // Compatibility catalogs are empty; story identities are unrestricted text.
    static let characters: [String] = []
    static let looks: [String] = []
    static func validStoryName(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        value.count <= 48 && value.utf8.count <= 192 &&
        value.rangeOfCharacter(from: .controlCharacters) == nil
    }
    static let motions = Motion.allCases.map(\.rawValue)
    static let cameras = Camera.allCases.map(\.rawValue)

    static func label(for slug: String) -> String {
        let labels = [
            "portrait": "竖屏 9:16", "cinema": "宽银幕 16:9",
            "auto": "自动", "establish": "远景", "medium": "中景", "detail": "特写",
            "left": "左侧", "center": "居中", "right": "右侧",
            "front": "正面", "profile": "侧面", "linked": "同一场景", "independent": "独立场景",
            "ambient": "环境氛围", "tension": "悬念脉冲", "warm": "温暖琴声",
            "none": "不叠加", "notice": "察觉", "resolve": "下定决心", "relief": "如释重负", "doubt": "迟疑",
            "middle": "镜头中段", "early": "镜头前段", "late": "镜头后段",

            "wave": "挥手", "nod": "点头", "shake": "摇头", "tilt": "歪头", "jump": "跳跃",
            "walk": "走路", "run": "奔跑", "dance": "跳舞", "bounce": "弹跳", "point": "指向",
            "clap": "拍手", "surprise": "惊讶", "think": "思考",
            "wide": "全景", "push": "推近", "pull": "拉远", "pan_left": "左移", "pan_right": "右移", "close": "近景"
        ]
        return labels[slug] ?? slug
    }

    private enum Invalid: LocalizedError {
        case duration, count, shot(Int), field(String), removed
        var errorDescription: String? {
            switch self {
            case .duration: return "短片总时长须为 10 到 30 秒。"
            case .count: return "请保留 3 到 6 个镜头。"
            case .shot(let n): return "第 \(n) 个镜头的时长无效，请填写正数，最多 30 秒。"
            case .removed: return "旧版预制角色与场景的短片编译器已移除。请通过原创动画导演制作。"
            case .field(let name): return "\(name)无效，请重新填写。"
            }
        }
    }

    /// Bound scalar work before traversing grapheme clusters, including pathological combining sequences.
    private static func line(_ raw: String, limit: Int) -> String {
        var cleaned = ""
        for scalar in raw.unicodeScalars.prefix(limit * 12) {
            switch scalar.value {
            case 0...31, 127...159, 0x2028...0x202E, 0x2066...0x2069: cleaned.append(" ")
            default: cleaned.unicodeScalars.append(scalar)
            }
        }
        return String(cleaned.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(limit))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func choice(_ value: String, in options: [String], name: String) throws -> String {
        guard value.utf8.count <= 64 else { throw Invalid.field(name) }
        let slug = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard options.contains(slug) else { throw Invalid.field(name) }
        return slug
    }

    /// Quantize cumulative boundaries, not each duration independently. The final frame count is
    /// exact, every shot has enough room for a gesture, and a second normalization is a no-op.
    static func normalize(_ draft: ShortFilmDraft, requestedSeconds: Double) throws -> ShortFilmDraft {
        guard requestedSeconds.isFinite, secondsRange.contains(requestedSeconds),
              draft.duration.isFinite, draft.duration > 0, draft.duration <= secondsRange.upperBound else { throw Invalid.duration }
        guard shotRange.contains(draft.shots.count) else { throw Invalid.count }
        var result = draft
        if let format = draft.format {
            result.format = try choice(format, in: formats, name: "画幅")
        }
        if let continuity = draft.continuity {
            result.continuity = try choice(continuity, in: continuities, name: "场景衔接")
        }
        if let style = draft.scoreStyle {
            result.scoreStyle = try choice(style, in: scoreStyles, name: "配乐风格")
        }
        guard validStoryName(draft.character) else { throw Invalid.field("主角") }
        result.character = draft.character.trimmingCharacters(in: .whitespacesAndNewlines)
        result.title = line(draft.title, limit: titleLimit)
        if result.title.isEmpty { result.title = "\(label(for: result.character))的短片" }
        result.synopsis = line(draft.synopsis, limit: synopsisLimit)
        let rate = Double(frameRate(for: result.format))
        let frames = Int((requestedSeconds * rate).rounded())
        let minimum = Int(minimumShotSeconds * rate)
        result.duration = Double(frames) / rate
        for (i, shot) in draft.shots.enumerated() {
            guard shot.duration.isFinite, shot.duration > 0, shot.duration <= secondsRange.upperBound else {
                throw Invalid.shot(i + 1)
            }
        }
        let weights = draft.shots.map { max(1.0 / rate, $0.duration) }
        let total = weights.reduce(0, +)
        var sum = 0.0, previous = 0
        for (i, var shot) in draft.shots.enumerated() {
            let name = "第 \(i + 1) 个镜头的"
            guard validStoryName(shot.look) else { throw Invalid.field(name + "场景") }
            shot.look = shot.look.trimmingCharacters(in: .whitespacesAndNewlines)
            shot.motion = try choice(shot.motion, in: motions, name: name + "动作")
            shot.camera = try choice(shot.camera, in: cameras, name: name + "运镜")
            if let framing = shot.framing {
                shot.framing = try choice(framing, in: framings, name: name + "景别")
            }
            if let blocking = shot.blocking {
                shot.blocking = try choice(blocking, in: blockings, name: name + "站位")
            }
            if let view = shot.characterView {
                shot.characterView = try choice(view, in: characterViews, name: name + "角色朝向")
            }
            if let acting = shot.acting {
                shot.acting = try choice(acting, in: actings, name: name + "表演")
            }
            if let timing = shot.actingTiming {
                shot.actingTiming = try choice(timing, in: actingTimings, name: name + "表演时机")
            }
            shot.title = line(shot.title, limit: shotTitleLimit)
            if shot.title.isEmpty { shot.title = "镜头 \(i + 1)" }
            shot.subtitle = line(shot.subtitle, limit: subtitleLimit)
            shot.narration = line(shot.narration, limit: narrationLimit)
            sum += weights[i]
            let remaining = draft.shots.count - i - 1
            let requestedCut = Int((Double(frames) * sum / total).rounded())
            let cut = min(frames - remaining * minimum, max(previous + minimum, requestedCut))
            shot.duration = Double(cut - previous) / rate
            previous = cut
            result.shots[i] = shot
        }
        return result
    }

    // Legacy callers may decode a draft, but cannot generate a stock story.
    @available(*, deprecated, message: "Use the original production director")
    static func offline(brief: String, seconds: Double, format: String? = nil,
                        continuity: String? = nil) -> ShortFilmDraft {
        ShortFilmDraft(title: "", synopsis: brief, duration: seconds,
                       character: "", shots: [], format: format, continuity: continuity)
    }

    // Preserve explicit user-authored location continuity in storyboard data.

    static func staged(_ draft: ShortFilmDraft) throws -> ShortFilmDraft {
        var film = try normalize(draft, requestedSeconds: draft.duration)
        if film.continuity == "linked", let first = film.shots.first?.look {
            for i in film.shots.indices {

                film.shots[i].look = first
            }
        }
        return film
    }

    static func project(from draft: ShortFilmDraft) throws -> Project {
        throw Invalid.removed
    }
}
