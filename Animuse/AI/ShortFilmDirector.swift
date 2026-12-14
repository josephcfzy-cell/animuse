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
    private static let urban: Set<String> = ["rain_night", "night_roof", "cyberpunk"]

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
    static let characters = ["robot", "cat", "blob"]
    static let looks = SceneComposer.themes.map(\.id)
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
            "robot": "小机器人", "cat": "小猫", "blob": "团子",
            "wave": "挥手", "nod": "点头", "shake": "摇头", "tilt": "歪头", "jump": "跳跃",
            "walk": "走路", "run": "奔跑", "dance": "跳舞", "bounce": "弹跳", "point": "指向",
            "clap": "拍手", "surprise": "惊讶", "think": "思考",
            "wide": "全景", "push": "推近", "pull": "拉远", "pan_left": "左移", "pan_right": "右移", "close": "近景"
        ]
        return labels[slug] ?? SceneComposer.theme(id: slug)?.name ?? slug
    }

    private enum Invalid: LocalizedError {
        case duration, count, shot(Int), field(String)
        var errorDescription: String? {
            switch self {
            case .duration: return "短片总时长须为 10 到 30 秒。"
            case .count: return "请保留 3 到 6 个镜头。"
            case .shot(let n): return "第 \(n) 个镜头的时长无效，请填写正数，最多 30 秒。"
            case .field(let name): return "\(name)不在可用选项中，请重新选择。"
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
        result.character = try choice(draft.character, in: characters, name: "主角")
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
            shot.look = try choice(shot.look, in: looks, name: name + "场景")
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

    // MARK: Local templates (explicitly selected by the user, not an AI response)

    /// Preserve the order of requested settings and actions; longer keywords win overlapping matches.
    private static func matches(_ text: String, vocabulary: [(String, [String])]) -> [String] {
        var hits: [(slug: String, range: Range<String.Index>)] = []
        for (slug, words) in vocabulary {
            for word in words {
                if let range = text.range(of: word) { hits.append((slug, range)) }
            }
        }
        hits.sort {
            if $0.range.lowerBound != $1.range.lowerBound { return $0.range.lowerBound < $1.range.lowerBound }
            return $0.range.upperBound > $1.range.upperBound
        }
        var result: [String] = []
        var next = text.startIndex
        for hit in hits where hit.range.lowerBound >= next {
            next = hit.range.upperBound
            if !result.contains(hit.slug) { result.append(hit.slug) }
        }
        return result
    }

    static func offline(brief: String, seconds: Double, format: String? = nil,
                        continuity: String? = nil) -> ShortFilmDraft {
        let duration = seconds.isFinite ? max(10, min(30, seconds)) : 20
        let summary = line(brief, limit: synopsisLimit)
        let text = line(brief, limit: 600).lowercased()
        let hero = matches(text, vocabulary: [
            ("robot", ["机器人", "机器猫", "robot", "android"]), ("cat", ["猫", "cat", "kitten"]),
            ("blob", ["团子", "团团", "果冻", "blob", "精灵"])
        ]).first ?? "robot"
        var places = SceneComposer.themes.map { ($0.id, $0.keywords) }
        places += [("rain_night", ["雨中", "下雨", "雨天", "rain"]), ("snow_scape", ["下雪", "雪夜", "snow"]),
                   ("classroom", ["学校", "school"]), ("night_roof", ["星空", "屋顶"]), ("sunset_beach", ["海岸", "海风"])]
        let scenes = matches(text, vocabulary: places)
        let actions = matches(text, vocabulary: [
            ("dance", ["跳舞", "舞蹈", "起舞", "dance", "dancing"]), ("wave", ["招手", "挥手", "wave"]),
            ("jump", ["跳跃", "跃起", "跳起", "jump"]), ("run", ["奔跑", "跑步", "跑向", "跑过", "快跑", "run"]),
            ("walk", ["走路", "散步", "走过", "行走", "走向", "漫步", "步行", "walk"]), ("clap", ["鼓掌", "拍手", "clap"]),
            ("think", ["思考", "沉思", "think"]), ("point", ["指向", "指路", "point"]), ("nod", ["点头", "nod"]),
            ("shake", ["摇头", "shake"]), ("bounce", ["弹跳", "bounce"]), ("tilt", ["歪头", "tilt"]),
            ("surprise", ["惊讶", "吃惊", "surprise"])
        ])
        let stage = actions.contains("dance") || scenes.contains("stage")
        let name = label(for: hero)
        let beats: [(String, String, String, String, String)]
        if stage {
            beats = [
                ("第一拍", "living_room", "tilt", "push", "脚尖，听见鼓声了吗？"),
                ("试步", "city_day", "walk", "pan_right", "左脚，右脚，别着急。"),
                ("合拍", "sunset_beach", "bounce", "pull", "原来海浪也会打拍子。"),
                ("灯光亮起", "night_roof", "clap", "close", "连星星都为我鼓掌。"),
                ("我的舞台", "stage", "dance", "wide", "这一次，跳给自己看！")
            ]
        } else {
            let opening = scenes.first == "rain_night" ? "雨点里，谁在眨眼？" : "一颗星星，迷路了。"
            beats = [
                ("微光", scenes.first ?? "forest", "surprise", "push", opening),
                ("掌心的灯", "cyberpunk", "point", "pan_right", "别怕，我照亮回家的路。"),
                ("追光", "city_day", "run", "pan_left", "跟紧我，风可大了！"),
                ("最后一级", "night_roof", "jump", "pull", "从这里，再跳高一点！"),
                ("归位", "space", "wave", "wide", "看，你的位置还亮着。")
            ]
        }
        let indices = duration <= 14 ? [0, 1, 4] : duration <= 24 ? [0, 1, 3, 4] : [0, 1, 2, 3, 4]
        var shots = indices.map { i -> ShortFilmShot in
            let beat = beats[i]
            return ShortFilmShot(title: beat.0, duration: duration / Double(indices.count), look: beat.1,
                                 motion: beat.2, camera: beat.3, subtitle: beat.4, narration: beat.4)
        }
        if format == "cinema" {
            // Establish a place, cut in for the decision, then let the last shot breathe.
            // Distances, not a change of locale at every edit, carry the rhythm.
            let locations = stage ? ["stage", "stage", "stage", "stage", "stage"]
                : ["rain_night", "rain_night", "night_roof", "night_roof", "night_roof"]
            let weights = [0.92, 0.84, 1.12, 0.88, 1.36]
            let lenses = ["establish", "detail", "medium", "establish", "establish"]
            let moves = ["wide", "push", "pan_right", "push", "pull"]
            for (j, i) in indices.enumerated() {
                shots[j].look = locations[i]
                shots[j].duration = weights[i] * duration / Double(indices.count)
                shots[j].framing = lenses[i]
                shots[j].blocking = stage ? "center" : "left"
                shots[j].camera = moves[i]
            }
            if stage {
                let lines = ["这一拍，怎么落空了？", "慢一点，听。", "原来心跳也有节奏。", "灯亮了。", "这一次，跳给自己看！"]
                for (j, i) in indices.enumerated() { shots[j].subtitle = lines[i]; shots[j].narration = lines[i] }
            }
        }
        // Pin explicit scene changes to the same story order, retaining a requested destination.
        func apply(_ values: [String], to field: WritableKeyPath<ShortFilmShot, String>, single: Int) {
            let selected = values.count <= shots.count ? values : Array(values.prefix(shots.count - 1)) + Array(values.suffix(1))
            for (i, value) in selected.enumerated() {
                let target = selected.count == 1 ? single : Int((Double(i * (shots.count - 1)) / Double(selected.count - 1)).rounded())
                shots[target][keyPath: field] = value
            }
        }
        if format == "cinema", !scenes.isEmpty {
            // Hold the requested location until the next one; a single named location stays put.
            for i in shots.indices {
                let place = min(scenes.count - 1, i * scenes.count / shots.count)
                shots[i].look = i == shots.count - 1 ? (scenes.last ?? scenes[place]) : scenes[place]
            }
        } else {
            apply(scenes, to: \.look, single: scenes.first == "stage" ? shots.count - 1 : 0)
        }
        let lastAction = ["dance", "wave", "clap", "nod"].contains(actions.first ?? "")
        let actionIndex = lastAction ? shots.count - 1 : shots.count - 2
        apply(actions, to: \.motion, single: actionIndex)
        // Explicit local cues, not a claim that the template understands arbitrary emotion.
        // Never rewrite the main action or invent an accent in an older, unmarked brief.
        let intentions = matches(text, vocabulary: [
            ("notice", ["察觉", "注意到", "notices", "noticed"]),
            ("resolve", ["下定决心", "坚定起来", "makes a decision", "resolves to"]),
            ("relief", ["如释重负", "松了一口气", "松了口气", "sigh of relief"]),
            ("doubt", ["迟疑", "犹豫", "hesitates", "hesitated"])
        ])
        let cues = intentions.count > shots.count ? Array(intentions.prefix(shots.count - 1)) + Array(intentions.suffix(1)) : intentions
        for (i, beat) in cues.enumerated() {
            let target: Int
            if cues.count > 1 {
                target = Int((Double(i * (shots.count - 1)) / Double(cues.count - 1)).rounded())
            } else if actions.count == 1 {
                // "走路时察觉" is a single performance, not two widely separated shots.
                target = actionIndex
            } else {
                target = beat == "relief" ? shots.count - 1 : beat == "notice" ? 0 : shots.count - 2
            }
            shots[target].acting = beat
            if cues.count == 1 {
                shots[target].actingTiming = matches(text, vocabulary: [
                    ("early", ["镜头前段", "镜头开始时", "early in the shot"]),
                    ("middle", ["镜头中段", "镜头中间", "middle of the shot"]),
                    ("late", ["镜头后段", "镜头结束前", "late in the shot"])
                ]).first
            }
        }
        // Don't put a requested walk into the template's face insert. Keep the feet visible.
        if format == "cinema" {
            for i in shots.indices where Motion(rawValue: shots[i].motion)?.travels == true {
                shots[i].framing = "establish"
                shots[i].camera = "wide"
                if text.contains("正面") || text.contains("朝镜头") || text.contains("front view") {
                    shots[i].characterView = "front"
                }
            }
        }
        let title = stage ? "\(name)的第一支舞" : "\(name)给星星带路"
        let draft = ShortFilmDraft(title: title, synopsis: summary.isEmpty ? title : summary,
                                   duration: duration, character: hero, shots: shots, format: format, continuity: continuity)
        return (try? normalize(draft, requestedSeconds: duration)) ?? draft
    }

    // MARK: Storyboard → ordinary, editable Animuse objects

    private struct Window {
        let index: Int
        let start: Double
        let last: Double     // last rendered frame, one frame before the next cut
        let end: Double
        let final: Bool
        var tag: String { "shot-\(index + 1)" }
        var number: String { String(format: "%02d", index + 1) }
        func at(_ fraction: Double) -> Double { start + (last - start) * fraction }

        /// Discrete opacity keeps cuts exact even when the viewer scrubs between frames.
        var exposure: Track {
            let initial = start == 0 ? 1.0 : 0.0
            var track = Track(defaultValue: initial, isDiscrete: true)
            track.setKey(time: 0, value: initial, easing: .linear)
            if start > 0 { track.setKey(time: start, value: 1, easing: .linear) }
            if !final { track.setKey(time: end, value: 0, easing: .linear) }
            return track
        }
    }

    /// Resolve the setting only for this render. Switching back to independent locations in
    /// the storyboard must not discard the user's original choices. The three city looks
    /// share physical scenery in the widescreen renderer; the other sets are distinct.
    static func staged(_ draft: ShortFilmDraft) throws -> ShortFilmDraft {
        var film = try normalize(draft, requestedSeconds: draft.duration)
        if film.continuity == "linked", let first = film.shots.first?.look {
            for i in film.shots.indices {
                if film.format == "cinema", urban.contains(first), urban.contains(film.shots[i].look) { continue }
                film.shots[i].look = first
            }
        }
        return film
    }

    private struct Cue {
        let window: Window
        let shot: ShortFilmShot
        let stage: Composition?
    }

    static func project(from draft: ShortFilmDraft) throws -> Project {
        let film = try staged(draft)
        guard let preset = CharacterSpec.Preset(rawValue: film.character) else { throw Invalid.field("主角") }
        var project = Project(name: film.title)
        let cinema = film.format == "cinema"
        project.fps = frameRate(for: film.format)
        project.duration = film.duration
        project.canvasWidth = cinema ? 1920 : 1080
        project.canvasHeight = cinema ? 1080 : 1920
        project.transparentBackground = false
        project.backgroundHex = "#101629"
        project.camera.useTrackCenter = true
        project.loop = false
        project.markers = []

        // One shared rig, so later edits, voice lip sync and bone selection address the same character.
        let root = cinema ? Vec2(960, 750) : Vec2(540, 1315)
        CharacterFactory.insert(CharacterSpec(preset: preset, scale: cinema ? 1.28 : 1.62, position: root), into: &project)
        let story = ([film.title, film.synopsis] + film.shots.flatMap { [$0.subtitle, $0.narration] }).joined().lowercased()
        let hasStar = ["星星", "星光", "流星", "小星", "star"].contains { story.contains($0) }
        var companion = star()
        // When the author leaves screen position on Auto, keep the same axis across cuts.
        let travelling = film.shots.contains { $0.motion == "run" || $0.motion == "walk" }
        var axis = hasStar || travelling ? "left" : "center"
        var heading: Int?
        var cues: [Cue] = []
        func connected(_ i: Int, _ j: Int) -> Bool {
            guard film.continuity != "independent",
                  film.shots.indices.contains(i), film.shots.indices.contains(j) else { return false }
            let a = film.shots[i].look, b = film.shots[j].look
            return a == b || (cinema && urban.contains(a) && urban.contains(b))
        }
        func crossing(_ i: Int) -> Bool {
            let shot = film.shots[i]
            return shot.characterView != "front" && Motion(rawValue: shot.motion)?.travels == true
        }
        let rate = project.frameRate
        var frame = 0
        for (index, shot) in film.shots.enumerated() {
            let start = Double(frame) / rate
            frame += Int((shot.duration * rate).rounded())
            let w = Window(index: index, start: start, last: Double(frame - 1) / rate,
                           end: Double(frame) / rate, final: index == film.shots.count - 1)
            guard let theme = SceneComposer.theme(id: shot.look), let camera = Camera(rawValue: shot.camera),
                  let motion = Motion(rawValue: shot.motion) else { throw Invalid.field("分镜") }
            project.markers?.append(Marker(time: w.start, name: "\(w.number) · \(shot.title)", colorHex: theme.sky.bottom))
            if !connected(index - 1, index) { heading = nil }
            if let blocking = shot.blocking, blocking != "auto" { axis = blocking }
            else if motion.travels && heading == nil && (camera == .pan_left || camera == .pan_right) {
                axis = camera == .pan_left ? "right" : "left"
            }
            // A reaction insert between two strides stays on the same side of the line.
            // An explicit front view or a deliberately independent shot opts out.
            let bridge = [.tilt, .think, .nod].contains(motion) &&
                connected(index - 1, index) && connected(index, index + 1) && crossing(index - 1) && crossing(index + 1)
            let profile = shot.characterView == "profile" || (shot.characterView != "front" && (motion.travels || bridge))
            if profile && heading == nil { heading = axis == "right" ? -1 : 1 }
            let direction = profile ? (heading ?? 1) : 0
            let directed = cinema || motion.travels || profile ||
                (shot.framing ?? "auto") != "auto" || (shot.blocking ?? "auto") != "auto"
            let composition = directed ? Composition(shot: shot, cinema: cinema, motion: motion,
                                                      camera: camera, blocking: axis, profileDirection: direction) : nil
            if let composition { composition.directCamera(in: w, project: &project) }
            else { setCamera(camera, in: w, project: &project) }
            setScene(theme, in: w, project: &project)
            animate(motion, in: w, composition: composition, hasStar: hasStar, project: &project)
            cues.append(Cue(window: w, shot: shot, stage: composition))
        }
        MotionLibrary.apply(MotionRequest(preset: "blink", start: 0.55, duration: film.duration - 0.55,
                                          repeatCount: 12), to: &project)
        MotionLibrary.apply(MotionRequest(preset: "breathe", start: 0, duration: film.duration,
                                          repeatCount: Int(film.duration / 1.8)), to: &project)

        // Body first, dolly second. Only then bake screen-locked type and props; otherwise
        // the camera would drag captions through the frame. Sampling the gait also keeps the
        // light, ground and shadow on its actual ease-in, contact and settling frames.
        var views: [FilmProfileRig.Shot] = []
        let matches = Composition.matchCuts(cues, connected: connected)
        for cue in cues {
            let w = cue.window, shot = cue.shot
            let direction = cue.stage?.profileDirection ?? 0
            views.append(.init(start: w.start, last: w.last, direction: direction))
            if let stage = cue.stage {
                let match = matches[w.index]
                if let match, !stage.motion.travels {
                    stage.track(match, in: w, project: &project)
                }
                if stage.motion.travels {
                    if direction == 0 {
                        frontalSteps(in: w, stage: stage, project: &project)
                    } else {
                        let path = match ?? stage.path(in: w)
                        FilmGroundedGait.apply(to: &project, start: w.start, last: w.last,
                                               fromX: path.from, toX: path.to, running: stage.motion == .run)
                        stage.track(path, in: w, project: &project)
                    }
                } else if direction != 0 {
                    FilmGroundedGait.stageProfile(in: &project, start: w.start, last: w.last,
                                                  direction: direction, motion: shot.motion)
                }
            }
            if hasStar {
                if let stage = cue.stage {
                    let hips = project.bones.first { $0.tags.contains("root") }
                    guideStar(&companion, in: w, stage: stage, camera: project.camera, rootX: hips?.anim.x)
                }
                else { moveStar(&companion, in: w, camera: project.camera) }
            }
            if !shot.subtitle.isEmpty { addSubtitle(shot.subtitle, in: w, project: &project) }
        }
        if hasStar { project.layers.append(companion) }
        // Solve the main action first; an expressive head turn must not replace the gait
        // or compete with the original speech switch. No acting field = no extra pass.
        FilmActing.apply(to: &project, cues: cues.map {
            FilmActing.Cue(shot: $0.shot, view: views[$0.window.index], facing: $0.stage?.lookDirection ?? 1)
        })
        addShadow(to: &project)
        if cinema { CinemaLighting.apply(to: &project, continuity: film.continuity) }
        if cinema || views.contains(where: { $0.direction != 0 }) {
            FilmProfileRig.install(in: &project, preset: preset, shots: views)
        }
        try ProjectFile.validate(project)
        return project
    }

    // MARK: Screen grammar

    /// This is staging data, not a second animator or a new project-file schema.
    /// All the decisions below are baked to the editor's regular tracks.
    private struct Composition {
        let cinema: Bool
        let framing: String
        let side: Double           // actor's position on screen: -1/0/+1
        let motion: Motion
        let camera: Camera
        let profileDirection: Int
        var viewCenter: Vec2 { cinema ? Vec2(960, 540) : Vec2(540, 960) }
        var eyeY: Double { cinema ? 750 - 244 * 1.28 : 1315 - 244 * 1.62 }
        var offset: Double {
            if cinema { return side * 304 }
            return side * (framing == "detail" ? 98 : 142)
        }
        var gestureSide: String { profileDirection == 0 && side > 0 ? "right" : "left" }
        var lookDirection: Double { profileDirection == 0 ? (side > 0 ? -1 : 1) : Double(profileDirection) }

        init(shot: ShortFilmShot, cinema: Bool, motion: Motion, camera: Camera, blocking: String,
             profileDirection: Int) {
            self.cinema = cinema
            self.motion = motion
            self.camera = camera
            self.profileDirection = profileDirection
            side = blocking == "left" ? -1 : (blocking == "right" ? 1 : 0)
            if let value = shot.framing, value != "auto" {
                framing = value
            } else if camera == .wide || camera == .pull || motion == .jump || motion == .dance ||
                (motion.travels && camera != .close) {
                framing = "establish"
            } else if camera == .close || motion == .think || motion == .surprise {
                framing = "detail"
            } else {
                framing = "medium"
            }
        }

        /// Each framing chooses a lens range, while the move determines how we travel through it.
        /// A jump needs extra headroom. Opening the lens beats cropping the actor at the apex.
        var lens: (low: Double, high: Double) {
            // A vertical gate has less lateral room for tilted heads, whiskers and travel.
            // Apply this only to the new directed shots, never to legacy portrait framing.
            if !cinema && [.shake, .tilt, .walk, .run, .dance, .think].contains(motion) {
                if framing == "detail" { return (2.01, 2.22) }
                if framing == "medium" { return (1.46, 1.80) }
            }
            switch framing {
            case "establish": return cinema ? (1.02, 1.22) : (1.04, 1.34)
            case "detail":
                if motion == .jump { return cinema ? (1.68, 1.93) : (2.16, 2.68) }
                if motion == .surprise || (cinema && motion == .bounce) { return cinema ? (2.44, 2.90) : (2.55, 3.02) }
                return cinema ? (2.58, 3.10) : (2.60, 3.12)
            default:
                if motion == .jump { return cinema ? (1.32, 1.60) : (1.50, 2.01) }
                return cinema ? (1.44, 1.98) : (1.62, 2.18)
            }
        }
        /// World displacement drives the IK; the camera takes up only the part that does
        /// not fit on screen. A close-up can therefore show a real stride without losing
        /// the head. Widescreen light plates have overscan, legacy portrait sets do not.
        struct Path {
            var from, to: Double
            var screenFrom, screenTo: Double   // relative to the centre of the gate
        }

        private func reach(_ z: Double) -> Double {
            if cinema { return z >= 1.44 ? 450 : 300 }
            return max(0, viewCenter.x * (1 - 1 / z) - 3)
        }

        private func distance(in w: Window) -> Double {
            guard motion.travels && profileDirection != 0 else { return 0 }
            let speed = (motion == .run ? 240.0 : 130.0) * (cinema ? 1.28 : 1.62)
            return speed * (w.last - w.start - 0.35)
        }

        private var counterPan: Bool {
            (camera == .pan_right && lookDirection < 0) || (camera == .pan_left && lookDirection > 0)
        }

        func path(in w: Window) -> Path {
            let a = cameraPose(atEnd: false).zoom, b = cameraPose(atEnd: true).zoom
            let natural = distance(in: w)
            let room: Double
            switch framing {
            case "detail": room = cinema ? 54 : 18
            case "medium": room = cinema ? 136 : 48
            default: room = cinema ? 226 : 124
            }
            let d = lookDirection
            let visible = min(room, natural * 0.40 * min(a, b))
            let first = offset - d * visible, last = offset + d * visible
            let crossing = d * (last / b - first / a)
            // Respect a deliberate counter-pan rather than silently reversing it. If there
            // is little travel room the gait solver will take fewer steps, then settle.
            let budget = reach(a) + reach(b)
            let dolly = counterPan ? -min(36, min(budget, crossing * 0.22)) : min(budget, max(0, natural - crossing))
            let pan = d * dolly
            let begin = max(max(-reach(a), -reach(b) - pan), min(min(reach(a), reach(b) - pan), -pan * 0.5))
            return Path(from: first / a + begin, to: last / b + begin + pan, screenFrom: first, screenTo: last)
        }

        /// Solve a single stretch of street, including reaction inserts, rather than
        /// restarting at the left edge of the set on each edit. Each gate constrains
        /// the legal starting mark of the whole sequence. Cut on the *same* world mark
        /// and screen mark, even across a change of lens. A re-block or a counter-pan
        /// is an intentional new setup, not a reason to mirror the actor mid-stride.
        static func matchCuts(_ cues: [Cue], connected: (Int, Int) -> Bool) -> [Int: Path] {
            var paths: [Int: Path] = [:]
            var begin = 0
            while begin < cues.count {
                var stages: [Composition] = []
                var stops = [0.0]
                var index = begin
                while index < cues.count, let s = cues[index].stage, s.cinema,
                      index == begin || (connected(index - 1, index) && s.side == stages.last?.side) {
                    if s.motion.travels {
                        if s.profileDirection == 0 || s.counterPan { break }
                    } else if s.camera == .pan_left || s.camera == .pan_right {
                        break
                    }
                    stages.append(s)
                    stops.append(stops[stages.count - 1] + s.distance(in: cues[index].window))
                    index += 1
                }
                defer { begin = max(begin + 1, index) }
                guard stages.count > 1, let move = stages.first(where: { $0.motion.travels }),
                      let requested = stops.last, requested > 0 else { continue }
                let d = move.lookDirection
                let fractions = stops.map { $0 / requested }
                var screen = fractions.map { (2 * $0 - 1) * min(238, requested * 0.40) }
                // Protect both sides of every cut, including a tighter insert.
                for i in stages.indices {
                    let limit = stages[i].framing == "detail" ? 56.0 : stages[i].framing == "medium" ? 174.0 : 238.0
                    for k in i...(i + 1) { screen[k] = min(limit, max(-limit, screen[k])) }
                }
                for i in screen.indices { screen[i] = move.offset + d * screen[i] }
                var limits: [(fraction: Double, low: Double, high: Double)] = []
                for (i, stage) in stages.enumerated() {
                    for k in i...(i + 1) {
                        let z = stage.cameraPose(atEnd: k != i).zoom
                        let x = screen[k] / z, room = stage.reach(z)
                        limits.append((fractions[k] * d, x - room, x + room))
                    }
                }
                // At most twelve intervals. Search the longest legal take, never stretching
                // a stride to fit. If the stage ends early the gait settles naturally.
                func range(_ length: Double) -> (low: Double, high: Double) {
                    var low = -Double.infinity, high = Double.infinity
                    for mark in limits {
                        low = max(low, mark.low - mark.fraction * length)
                        high = min(high, mark.high - mark.fraction * length)
                    }
                    return (low, high)
                }
                var length = 0.0, ceiling = requested
                for _ in 0..<24 {
                    let test = (length + ceiling) / 2, available = range(test)
                    if available.low <= available.high { length = test } else { ceiling = test }
                }
                guard length > 0 else { continue }
                let available = range(length)
                let origin = (available.low + available.high) / 2
                let world = fractions.map { origin + $0 * length * d }
                for i in stages.indices {
                    paths[begin + i] = Path(from: world[i], to: world[i + 1],
                                             screenFrom: screen[i], screenTo: screen[i + 1])
                }
            }
            return paths
        }

        func track(_ path: Path, in w: Window, project p: inout Project) {
            guard let id = p.bones.firstIndex(where: { $0.tags.contains("root") }) else { return }
            let moving = abs(path.to - path.from) > 0.001
            if !moving {
                var x = p.bones[id].anim.x
                for i in x.keys.indices where x.keys[i].time >= w.start && x.keys[i].time <= w.last {
                    x.keys[i].value += path.from - offset
                }
                p.bones[id].anim.x = x
            }
            let root = p.bones[id]
            let count = Int(((w.last - w.start) * p.frameRate).rounded())
            p.camera.x.keys.removeAll { $0.time >= w.start && $0.time <= w.last }
            for i in 0...count where i % 2 == 0 || i == count {
                let t = w.at(Double(i) / Double(count))
                let x = moving ? root.anim.x.value(at: t) : path.from
                let z = p.camera.zoom.value(at: t)
                let f = moving ? min(1, max(0, (x - path.from) / (path.to - path.from))) : 0
                let target = path.screenFrom + f * (path.screenTo - path.screenFrom)
                let cx = min(reach(z), max(-reach(z), x - target / z))
                p.camera.x.setKey(time: t, value: viewCenter.x + cx, easing: .linear)
            }
        }

        private func cameraPose(atEnd end: Bool) -> (zoom: Double, center: Vec2) {
            let range = lens
            let fraction: Double
            switch camera {
            case .wide: fraction = end ? 0.12 : 0
            case .close: fraction = end ? 1 : 0.84
            case .push: fraction = end ? 1 : 0
            case .pull: fraction = end ? 0 : 1
            case .pan_left, .pan_right: fraction = 0.64
            }
            let z = range.low + fraction * (range.high - range.low)
            let panSign: Double = camera == .pan_right ? 1 : (camera == .pan_left ? -1 : 0)
            let pan = motion.travels ? 0 : panSign * (end ? 1 : -1) * viewCenter.x * (framing == "detail" ? 0.052 : 0.112)
            // Pin a dolly to the character's third, not to the canvas centre. The eyes stay
            // above the midline, with separate headroom for a spring or a startled antenna.
            let x = viewCenter.x + offset - (offset - pan) / z
            let eyeLine: Double
            if motion == .jump { eyeLine = framing == "detail" ? 0.54 : 0.485 }
            else if framing == "detail" { eyeLine = motion == .surprise || (cinema && motion == .bounce) ? 0.47 : 0.43 }
            else { eyeLine = cinema ? 0.355 : 0.393 }
            let y = eyeY + viewCenter.y * (1 - 2 * eyeLine) / z
            // Bound the viewport rather than merely clamping the camera's centre. The
            // endpoints use the same monotone easing, so coverage holds between keys too.
            func clamp(_ position: Double, _ mid: Double) -> Double {
                let reach = max(0, mid - mid / z - 2)
                return min(mid + reach, max(mid - reach, position))
            }
            return (z, Vec2(clamp(x, viewCenter.x), clamp(y, viewCenter.y)))
        }

        func directCamera(in w: Window, project p: inout Project) {
            let a = cameraPose(atEnd: false), b = cameraPose(atEnd: true)
            let rate = p.frameRate
            let frames = (w.last - w.start) * rate
            let lead = min(8, (frames * 0.10).rounded()) / rate
            let tail = min(w.final ? 15 : 9, (frames * (w.final ? 0.18 : 0.11)).rounded()) / rate
            // Hold both ends of the move, reserving a longer beat for the last image.
            // Use a shallow cubic S instead of the library's steep ease-in-out.
            let t0 = w.start + lead, t1 = w.last - tail
            func write(_ track: inout Track, _ start: Double, _ end: Double) {
                track.setKey(time: w.start, value: start, easing: .linear)
                track.setKey(time: t0, value: start, easing: .bezier,
                             cp1: Vec2(0.31, 0.02), cp2: Vec2(0.62, 1))
                track.setKey(time: t1, value: end, easing: .linear)
                track.setKey(time: w.last, value: end, easing: .easeIn)
            }
            write(&p.camera.zoom, a.zoom, b.zoom)
            write(&p.camera.x, a.center.x, b.center.x)
            write(&p.camera.y, a.center.y, b.center.y)
        }
    }

    private static func setCamera(_ camera: Camera, in w: Window, project p: inout Project) {
        typealias View = (zoom: Double, x: Double, y: Double)
        let from: View, to: View
        switch camera {
        case .wide:      from = (1, 540, 960);    to = (1.035, 540, 970)
        case .push:      from = (1.02, 540, 960); to = (1.38, 540, 1000)
        case .pull:      from = (1.42, 540, 995); to = (1, 540, 960)
        case .pan_left:  from = (1.22, 610, 995); to = (1.22, 470, 995)
        case .pan_right: from = (1.22, 470, 995); to = (1.22, 610, 995)
        case .close:     from = (1.68, 540, 970); to = (1.78, 540, 950)
        }
        for (t, view) in [(w.start, from), (w.last, to)] {
            p.camera.zoom.setKey(time: t, value: view.zoom)
            p.camera.x.setKey(time: t, value: view.x)
            p.camera.y.setKey(time: t, value: view.y)
        }
    }

    private static func vector(_ name: String, _ shapes: [VectorShape], order: Int, tags: [String]) -> Layer {
        let art = VectorArt(shapes: shapes)
        return Layer(name: name, kind: .vector, order: order, art: art, pivot: art.bounds.center,
                     bounds: art.bounds, bindingMode: .rigid, tags: tags)
    }

    private static func setScene(_ theme: SceneTheme, in w: Window, project p: inout Project) {
        // SceneComposer.build replaces earlier sets. Reuse its vector pieces instead, batching
        // the sky and far scenery into ONE raster per shot, including the small glow shapes.
        let width = p.canvasWidth, height = p.canvasHeight
        let sky = Gradient(stops: [GradientStop(offset: 0, hex: theme.sky.top), GradientStop(offset: 1, hex: theme.sky.bottom)],
                           start: Vec2(0.5, 0), end: Vec2(0.5, 1))
        let full = Rect(minX: -1, minY: -1, maxX: width + 1, maxY: height + 1)
        var background = [VectorShape(fillHex: theme.sky.top, commands: Shapes.rect(full), gradient: sky)]
        var foreground: [VectorShape] = []
        for piece in theme.draw(width, height) {
            let shape = VectorShape(fillHex: piece.fill, strokeHex: piece.stroke, strokeWidth: piece.width,
                                    commands: piece.cmds, opacity: piece.opacity)
            if piece.front { foreground.append(shape) } else { background.append(shape) }
        }
        let tags = ["scene", theme.id, w.tag]
        var back = vector("\(w.number) · \(theme.name)", background, order: -500 + w.index, tags: tags + ["backdrop"])
        back.anim.opacity = w.exposure
        p.layers.append(back)
        if !foreground.isEmpty {
            var front = vector("\(w.number) · 前景", foreground, order: 500 + w.index, tags: tags + ["foreground"])
            front.anim.opacity = w.exposure
            p.layers.append(front)
        }
        if let weather = theme.weather {
            _ = SceneComposer.addWeather(weather, count: 18, into: &p)
            let i = p.layers.count - 1
            p.layers[i].name = "\(w.number) · \(theme.name)氛围"
            p.layers[i].tags.append(w.tag)
            p.layers[i].order = 600 + w.index
            p.layers[i].anim.opacity = w.exposure
        }
    }

    private static func animate(_ action: Motion, in w: Window, composition: Composition?,
                                hasStar: Bool, project p: inout Project) {
        let span = w.last - w.start
        let lead = composition == nil ? 0.14 : min(0.42, span * 0.12)
        let tail = composition == nil ? 0.14 : min(0.28, span * 0.10)
        let room = span - lead - tail
        // Some library presets are cycle-based, others span the given duration.
        let count: Int
        switch action {
        case .wave: count = max(1, min(6, Int((room - 0.6) / 0.4)))
        case .jump: count = max(1, min(2, Int(room / 1.05)))
        case .clap: count = max(1, min(6, Int(room / 0.4)))
        case .nod: count = max(1, min(3, Int(room / 0.55)))
        case .shake: count = max(1, min(3, Int(room / 0.45)))
        case .bounce: count = max(1, min(6, Int(room / 0.5)))
        default: count = 1
        }
        let begin = w.start + lead
        let side = composition?.gestureSide ?? "left"
        let preset = composition != nil && action == .point ? "gesture" : action.rawValue
        if !action.travels {
            MotionLibrary.apply(MotionRequest(preset: preset, side: side, start: begin, duration: room,
                                              repeatCount: count, hint: preset == "gesture" ? "point" : ""), to: &p)
        }
        if let stage = composition, hasStar { directGaze(stage, in: w, project: &p) }
        // Without rest keys a dance or walk's last sample can leak into another shot,
        // or the first raised arm can extrapolate backwards through an earlier shot.
        let paths: [WritableKeyPath<BoneAnimation, Track>] = [\.rotation, \.x, \.y, \.scaleX, \.scaleY]
        for i in p.bones.indices {
            for path in paths {
                let track = p.bones[i].anim[keyPath: path]
                guard !track.isEmpty, track.lastTime >= begin - 0.001 else { continue }
                p.bones[i].anim[keyPath: path].setKey(time: w.start, value: track.defaultValue)
                p.bones[i].anim[keyPath: path].setKey(time: w.last, value: track.defaultValue)
            }
        }
        if let i = p.bones.firstIndex(where: { $0.tags.contains("root") }) {
            let offset = composition?.offset ?? 0
            var x = p.bones[i].anim.x
            // Preserve the dance preset's internal side-to-side keys relative to its new mark.
            if offset != 0 {
                for j in x.keys.indices where x.keys[j].time > w.start && x.keys[j].time < w.last {
                    x.keys[j].value += offset
                }
            }
            x.setKey(time: w.start, value: offset, easing: .linear)
            x.setKey(time: w.last, value: offset, easing: .linear)
            p.bones[i].anim.x = x
        }
    }

    /// A deliberately frontal walk is a different performance: foreshorten the lifted leg
    /// along its local axis instead of splaying the thighs or translating the body sideways.
    /// The planted leg compensates the vertical weight shift; both feet settle at each cut.
    private static func frontalSteps(in w: Window, stage: Composition, project p: inout Project) {
        let run = stage.motion == .run
        let cycles = max(1, Int(((w.last - w.start) / (run ? 0.66 : 1.04)).rounded()))
        let samples = cycles * 12, scale = stage.cinema ? 1.28 : 1.62
        for i in p.bones.indices {
            let tags = p.bones[i].tags
            guard tags.contains("root") || tags.contains("thigh") || tags.contains("spine") ||
                    (tags.contains("arm") && tags.contains("upper")) else { continue }
            let side = tags.contains("left") ? 1.0 : -1.0
            var anim = p.bones[i].anim
            for k in 0...samples {
                let t = w.at(Double(k) / Double(samples))
                let phase = Double(k) * .pi / 6
                let weight = min(1, Double(min(k, samples - k)) / 4)
                let swing = sin(phase)
                let bob = (run ? -7.0 : 4.0) * weight * swing * swing
                if tags.contains("root") {
                    anim.y.setKey(time: t, value: bob * scale, easing: .linear)
                } else if tags.contains("thigh") {
                    let knee = max(0, side * swing)
                    let lift = (run ? 35.0 : 20.0) * weight * knee * knee
                    anim.scaleX.setKey(time: t, value: 1 - (max(0, bob) + lift) / 150, easing: .linear)
                } else if tags.contains("spine") {
                    anim.rotation.setKey(time: t, value: 2.5 * weight * sin(phase - 0.22), easing: .linear)
                } else {
                    let arc = (run ? 16.0 : 10.0) * weight * sin(phase - 0.34)
                    anim.rotation.setKey(time: t, value: arc, easing: .linear)
                }
            }
            p.bones[i].anim = anim
        }
    }

    private static func addShadow(to p: inout Project) {
        let wide = p.canvasWidth > p.canvasHeight
        let center = wide ? Vec2(960, 962) : Vec2(540, 1584)
        let spot = Shapes.ellipse(center: center, rx: wide ? 126 : 154, ry: wide ? 18 : 29)
        let shape = VectorShape(fillHex: "#101329", commands: spot, opacity: 0.28)
        var shadow = vector("脚下投影", [shape], order: -20, tags: ["shadow"])
        if let root = p.bones.first(where: { $0.tags.contains("root") }) {
            shadow.anim.x = root.anim.x
            for i in shadow.anim.x.keys.indices { shadow.anim.x.keys[i].id = UUID() }
            for key in root.anim.y.keys {
                let scale = max(0.48, min(1, 1 + key.value / 320))
                shadow.anim.scaleX.setKey(time: key.time, value: scale)
                shadow.anim.scaleY.setKey(time: key.time, value: scale)
            }
        }
        p.layers.append(shadow)
    }

    /// Counter the animated camera in ordinary editable layer keys. No new runtime or export format.
    private static func place(_ layer: inout Layer, at screen: Vec2, scale: Double, time t: Double,
                              camera: CameraAnimation, viewCenter: Vec2 = Vec2(540, 960), easing: Easing = .easeInOut) {
        let zoom = camera.zoom.value(at: t)
        let center = Vec2(camera.x.value(at: t), camera.y.value(at: t))
        let world = center + (screen - viewCenter) / zoom
        let offset = world - layer.pivot
        layer.anim.x.setKey(time: t, value: offset.x, easing: easing)
        layer.anim.y.setKey(time: t, value: offset.y, easing: easing)
        layer.anim.scaleX.setKey(time: t, value: scale / zoom, easing: easing)
        layer.anim.scaleY.setKey(time: t, value: scale / zoom, easing: easing)
    }

    private static func addSubtitle(_ text: String, in w: Window, project p: inout Project) {
        // A single line also fits the SVG/HTML exporter, which does not wrap UIKit text boxes.
        let units = text.reduce(0.0) { $0 + ($1.isASCII ? 0.76 : 1.04) }
        let wide = p.canvasWidth > p.canvasHeight
        let view = Vec2(p.canvasWidth * 0.5, p.canvasHeight * 0.5)
        let size = wide ? min(49, 1500 / max(1, units)) : min(58, 840 / max(1, units))
        let spec = TextSpec(text: text, fontSize: size, colorHex: wide ? "#FFF9EB" : "#FFFFFF", bold: !wide,
                            alignment: "center", strokeHex: "#101528", strokeWidth: wide ? 0.077 : 0.055)
        let center = wide ? Vec2(960, 968) : Vec2(540, 1672)
        let box = TextFactory.estimateBounds(text: text, fontSize: size)
        let bounds = Rect(center: center, size: box.size)
        let prefix = w.number + " · "
        var label = Layer(name: prefix + "字幕", kind: .text, order: 920 + w.index, pivot: center,
                          bounds: bounds, tags: ["subtitle", w.tag], text: spec)
        let rect = Rect(center: center, size: Vec2(min(960, max(260, units * size + 82)), size * 1.8))
        let shape = VectorShape(fillHex: "#081021B8", commands: Shapes.roundedRect(rect, radius: 34))
        var band = vector(prefix + "字幕底色", [shape], order: 900 + w.index, tags: ["caption-band", w.tag])
        var opacity = Track(defaultValue: 0)
        opacity.setKey(time: w.start, value: 0)
        opacity.setKey(time: w.start + 0.18, value: 1)
        opacity.setKey(time: w.last - 0.18, value: 1)
        opacity.setKey(time: w.last, value: 0)
        label.anim.opacity = opacity
        band.anim.opacity = opacity
        let samples = wide ? 28 : 20
        for i in 0...samples {
            let t = w.at(Double(i) / Double(samples))
            place(&label, at: center, scale: 1, time: t, camera: p.camera, viewCenter: view, easing: .linear)
            if !wide { place(&band, at: center, scale: 1, time: t, camera: p.camera, viewCenter: view, easing: .linear) }
        }
        if !wide { p.layers.append(band) }
        p.layers.append(label)
    }

    private static func star() -> Layer {
        var shapes = [VectorShape(fillHex: "#FFD66D", commands: Shapes.circle(center: .zero, r: 136), opacity: 0.18),
                      VectorShape(fillHex: "#FFE485", commands: Shapes.circle(center: .zero, r: 105), opacity: 0.28),
                      VectorShape(fillHex: "#FFE77D", strokeHex: "#FFF4C4", strokeWidth: 8,
                                  commands: PropFactory.starShape(points: 5, outer: 86, inner: 49))]
        for side in [-1.0, 1.0] {
            shapes.append(VectorShape(fillHex: "#552B23", commands: Shapes.ellipse(center: Vec2(16 * side, -4), rx: 5, ry: 9)))
            shapes.append(VectorShape(fillHex: "#FA9660", commands: Shapes.ellipse(center: Vec2(29 * side, 10), rx: 10, ry: 5)))
        }
        shapes.append(VectorShape(fillHex: "#00000000", strokeHex: "#864322", strokeWidth: 4,
                                  commands: [.move(Vec2(-7, 8)), .quad(control: Vec2(0, 16), to: Vec2(7, 8))]))
        return vector("小星星 · 引路", shapes, order: 700, tags: ["prop", "story-light"])
    }

    /// Lead the action with the eyes. Follow the companion with the exposed eye switch,
    /// not a duplicate face, so blinks, user edits and lip-sync stay on the original rig.
    private static func directGaze(_ stage: Composition, in w: Window, project p: inout Project) {
        if let i = p.layers.firstIndex(where: { $0.kind == .switchLayer && $0.tags.contains("eyes") }) {
            var eyes = p.layers[i].anim
            // The generic "think" gesture looks right. Remove that one cue when the partner
            // is actually to screen left rather than letting the two eye lines compete.
            eyes.x.keys.removeAll { $0.time >= w.start && $0.time <= w.last }
            eyes.y.keys.removeAll { $0.time >= w.start && $0.time <= w.last }
            let dx = stage.lookDirection * (stage.cinema ? 6.0 : 7.0)
            let first = w.index == 0
            let cues: [(Double, Double, Double)] = [
                (0, first ? 0 : dx, first ? 0 : -1),
                (0.085, dx, first ? 4 : -1),
                (0.36, dx, first ? 1 : -2),
                (0.78, w.final ? dx * 0.7 : dx, w.final ? -7 : -3),
                (1, w.final ? dx * 0.7 : dx, w.final ? -7 : -1)
            ]
            for (u, x, y) in cues {
                eyes.x.setKey(time: w.at(u), value: x, easing: .easeOut)
                eyes.y.setKey(time: w.at(u), value: y)
            }
            p.layers[i].anim = eyes
        }
        if w.final, stage.motion == .wave || stage.motion == .nod,
           let i = p.layers.firstIndex(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") && $0.childIDs.count > 4 }) {
            var mouth = p.layers[i].anim.switchIndex
            mouth.setKey(time: w.start, value: 0, easing: .linear)
            mouth.setKey(time: w.at(0.23), value: 4, easing: .linear)
            mouth.setKey(time: w.last, value: 4, easing: .linear)
            p.layers[i].anim.switchIndex = mouth
        }
    }

    /// Arc, settle, lift. Endpoints match between adjacent shots on the same side of
    /// the line. A close lens enlarges the partner while leaving clear space for the face.
    private static func guideStar(_ layer: inout Layer, in w: Window, stage: Composition,
                                  camera: CameraAnimation, rootX: Track?) {
        let view = stage.viewCenter, direction = stage.lookDirection
        let baseX = stage.cinema ? (stage.side == 0 ? 0.79 : 0.67) : 0.81
        let baseY = stage.cinema ? 0.43 : 0.31
        let scale: Double = stage.cinema ? (stage.framing == "detail" ? 1.30 : 0.89) : 0.70
        for step in 0...24 {
            let u = Double(step) / 24, t = w.at(u)
            let phase = u * 2 * Double.pi
            var x = baseX + 0.029 * sin(phase)
            var y = baseY - 0.052 * sin(phase) + 0.014 * sin(phase * 2)
            var size = scale * (1 + 0.035 * sin(phase * 2))
            if w.index == 0 {
                let settle = (1 - u) * (1 - u)
                x += 0.084 * settle
                y += (stage.cinema ? 0.25 : 0.16) * settle
                size *= 1 - 0.48 * settle
            } else if w.final {
                // After a short goodbye, release the star up and away. The last 15%
                // is a still sky rather than cutting away in the middle of the move.
                let lift = Easing.easeInOut.apply((u - 0.13) / 0.72)
                x += ((stage.cinema ? 0.61 : 0.65) - baseX) * lift + 0.040 * sin(lift * .pi)
                y += (0.16 - baseY) * lift
                size *= 1 - 0.77 * lift
            } else if stage.motion == .walk || stage.motion == .run {
                x += 0.06 * sin(u * .pi)
            }
            // Re-blocking from the left third to the right third need not reverse the
            // performance. In that case the old fixed partner mark would cross the face.
            // Follow the projected hips, leaving room for the head and for a runner's lean.
            if stage.profileDirection != 0, stage.side * direction > 0, let rootX {
                let z = camera.zoom.value(at: t)
                let actor = direction * (view.x + rootX.value(at: t) - camera.x.value(at: t)) * z
                let reach = (stage.motion == .run ? 149.0 : 116.0) * (stage.cinema ? 1.28 : 1.62) * z
                let edge = view.x - 14
                let available = max(0, edge - actor - reach)
                let follow = Easing.easeInOut.apply((y - 0.16) / 0.14)
                size -= follow * max(0, size - max(0.40, available / 232))
                let lead = min(edge - 136 * size, actor + reach + 96 * size)
                let target = 0.5 + lead / (2 * view.x)
                x += follow * max(0, target - x)
                let lift = Easing.easeInOut.apply((232 * size - available) / (115 * size))
                y -= follow * lift * max(0, y - 0.14)
            }
            let screen = Vec2(view.x * (1 + direction * (2 * x - 1)), view.y * 2 * y)
            place(&layer, at: screen, scale: size, time: t, camera: camera, viewCenter: view, easing: .linear)
            layer.anim.rotation.setKey(time: t, value: direction * 11 * sin(phase), easing: .linear)
        }
    }

    private static func moveStar(_ layer: inout Layer, in w: Window, camera: CameraAnimation) {
        for step in 0...6 {
            let u = Double(step) / 6
            let time = w.at(u)
            let drift = u * 2 * Double.pi
            var x = 825 + 38 * sin(drift), y = 750 + 94 * cos(drift)
            var size = 0.9 + 0.09 * sin(2 * drift)
            if w.index == 0 {
                x = 790 + 72 * sin(drift)
                y += (1 - u) * 444
                size *= 0.6 + 0.4 * u
            } else if w.final {
                x = 825 - 285 * u + 52 * sin(drift)
                y = 844 - 572 * u + 30 * sin(drift)
                size *= 1 - 0.45 * u
            } else {
                y -= 180 * sin(u * .pi)
            }
            place(&layer, at: Vec2(x, y), scale: size, time: time, camera: camera)
            layer.anim.rotation.setKey(time: time, value: 12 * sin(drift))
        }
    }
}
