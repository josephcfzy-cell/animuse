import Foundation

/// Import authored 48 kHz viseme intervals into an ordinary Switch. This is
/// intentionally a literal local operation, not a model preset, a file path,
/// a new synthesis request or a claim to have recognized speech.
struct StudioVisemeTake {
    static let id = "private_viseme_take"
    private static let rate = 48_000
    private static let maximumCues = 96
    private static let maximumSample = 3600 * rate
    static let help = """
    先发送「检查干声口型」获取干声音频片段 UUID、原声裁剪范围和口型子图编号。
    再单独发送「导入干声口型 口型层名｜片段 UUID｜2400-4400:0,4400-8400:2」。
    每段为原始干声的 48 kHz 起样本-末样本:子图编号（从 0 起，末样本不含）。各段须连续，停顿也写出闭口子图。只应用你提供的时间点，不会转写、配音或上传。
    """
    static func claims(_ text: String) -> Bool {
        text.contains("干声口型") || text.contains(id)
    }
    enum Problem: LocalizedError {
        case syntax, source, timeline, quantization, target, changed, review
        var errorDescription: String? {
            switch self {
            case .syntax: return StudioVisemeTake.help
            case .source: return "请选择唯一的本工程独立音频片段和它的原始采样区间；不支持配对视频、合成背景乐或已经伸缩的声音。"
            case .timeline: return "范围超出可见片尾或 6000 帧。请分段导入；母片工程请在原始镜头工程中修改。"
            case .quantization: return "至少一个口型区间短到没有落在项目采样帧上，请手工合并该区间。未自动丢弃任何口型。"
            case .target: return "请使用唯一、可写的口型切换层，并核对该层的子图编号。"
            case .changed: return "指定区间的口型已相同，没有改动画布。"
            case .review: return "工程状态已变，请重新预演干声口型。"
            }
        }
    }
    struct Cue {
        let sample: Range<Int>
        let slot: Int
    }
    let mouth: String
    let clipID: UUID
    let cues: [Cue]

    init(_ text: String) throws {
        let prefix = "导入干声口型 "
        guard text.hasPrefix(prefix), text.utf8.count <= 4096,
              text.rangeOfCharacter(from:.controlCharacters.union(.init(charactersIn:";/\\；"))) == nil else {
            throw Problem.syntax
        }
        let fields = text.dropFirst(prefix.count).replacingOccurrences(of:"｜",with:"|")
            .components(separatedBy:"|").map { $0.trimmingCharacters(in:.whitespaces) }
        guard fields.count == 3, StudioSuite.validName(fields[0]), fields[1].hasPrefix("片段 "),
              let id = UUID(uuidString:String(fields[1].dropFirst(3))) else { throw Problem.syntax }
        let entries = fields[2].components(separatedBy:",")
        guard (1...Self.maximumCues).contains(entries.count) else { throw Problem.syntax }
        var result: [Cue] = []
        for entry in entries {
            let columns = entry.components(separatedBy:":")
            guard columns.count == 2 else { throw Problem.syntax }
            let bounds = columns[0].components(separatedBy:"-")
            guard bounds.count == 2, let a = Self.integer(bounds[0],max:Self.maximumSample),
                  let b = Self.integer(bounds[1],max:Self.maximumSample), a < b,
                  let slot = Self.integer(columns[1],max:16_383),
                  (result.last?.sample.upperBound ?? a) == a else { throw Problem.syntax }
            result.append(.init(sample:a..<b,slot:slot))
        }
        mouth = fields[0]; clipID = id; cues = result
    }

    private static func integer(_ text: String, max: Int) -> Int? {
        guard text.utf8.count <= 9, let n = Int(text), (0...max).contains(n), String(n) == text else { return nil }
        return n
    }

    private static func sample(_ seconds: Double) -> Int? {
        guard (0...3600).contains(seconds) else { return nil }
        return Int(exactly:(seconds*Double(rate)).rounded())
    }
    private struct Source {
        let clip: AudioArrangement.Clip
        let trim: Range<Int>
        let placed: Int
        init?(_ clip: AudioArrangement.Clip, in p: Project) {
            guard clip.score == nil, clip.stretchedSamples == nil,
                  !p.layers.contains(where:{ $0.stageLane?.playback?.window?.sound == clip.id }),
                  let sourceStart = StudioVisemeTake.sample(clip.trimIn), let placed = StudioVisemeTake.sample(clip.start),
                  clip.sourceFrames > 0, sourceStart <= clip.sourceEndSample-clip.sourceFrames else { return nil }
            self.clip = clip; self.placed = placed; self.trim = sourceStart..<(sourceStart + clip.sourceFrames)
        }
        func projectSample(_ sample: Int) -> Int { placed + sample - trim.lowerBound }
    }

    static func inspect(_ p: Project) -> String {
        guard p.filmMaster == nil else { return Problem.timeline.localizedDescription }
        let sources = (p.audioArrangement?.clips ?? []).compactMap { Source($0,in:p) }
        var note = ["本机干声候选（请选择确实是该角色的独立对白；未分析或试听）。", "原声起点和末点都是 48 kHz 样本编号。"]
        for s in sources.prefix(64) {
            let label = StudioDiscovery.label(s.clip.source.displayName)
            note.append("「\(label)」 · \(s.clip.id.uuidString) · 原声 [\(s.trim.lowerBound),\(s.trim.upperBound)) → 工程样本 \(s.placed)")
        }
        if sources.isEmpty { note.append("尚无可绑定的独立音频片段。") }
        for layer in p.layers.lazy.filter(MouthCorrection.isCandidate).prefix(24) {
            let label = StudioDiscovery.label(layer.name)
            let slots = layer.childIDs.prefix(16).enumerated().map {
                "\($0.offset)=\(StudioDiscovery.label(p.layer($0.element)?.name ?? "?"))"
            }.joined(separator:"、")
            note.append("口型候选「\(label)」 · \(layer.id.uuidString) · " + slots)
        }
        return note.joined(separator:"\n")
    }

    /// Match AudioMixEngine's integer-sample placement and the project's exact
    /// rational frame grid. A hold is selected at the first picture timestamp
    /// at or after its start, with an exclusive end and no epsilon guesses.
    private static func projectFrame(_ sample: Int, clock: FrameClock) -> Int {
        let n = Int64(sample)*Int64(clock.numerator), d = Int64(rate)*Int64(clock.denominator)
        return Int((n+d-1)/d)
    }

    func prepare(_ p: Project) throws -> PreparedPlan {
        guard p.filmMaster == nil, let endSample = Self.sample(p.duration) else { throw Problem.timeline }
        guard let mix = p.audioArrangement else { throw Problem.source }
        try mix.validate()
        let matching = mix.clips.filter { $0.id == clipID }
        guard matching.count == 1, let clip = matching.first.flatMap({ Source($0,in:p) }),
              let a = cues.first?.sample.lowerBound, let b = cues.last?.sample.upperBound,
              a >= clip.trim.lowerBound, b <= clip.trim.upperBound else { throw Problem.source }
        guard clip.projectSample(b) <= endSample else { throw Problem.timeline }
        guard let mouth = StudioActions.exactLayer(mouth,in:p), MouthCorrection.isCandidate(mouth),
              !mouth.anim.switchIndex.isMuted, mouth.switchChildInterpolation != true,
              cues.allSatisfy({ mouth.childIDs.indices.contains($0.slot) }) else { throw Problem.target }
        let clock = p.frameClock
        guard (1...240).contains(clock.nominal) else { throw Problem.timeline }
        let projectStart = Self.projectFrame(clip.projectSample(a),clock:clock)
        let projectEnd = Self.projectFrame(clip.projectSample(b),clock:clock)
        guard (1...MouthCorrection.limit).contains(projectEnd-projectStart),
              projectEnd <= MouthCorrection.totalFrames(p) else { throw Problem.timeline }
        var slots: [Int] = [], listing: [String] = []
        for cue in cues {
            let lo = Self.projectFrame(clip.projectSample(cue.sample.lowerBound),clock:clock)
            let hi = Self.projectFrame(clip.projectSample(cue.sample.upperBound),clock:clock)
            guard lo < hi else { throw Problem.quantization }
            slots += Array(repeating:cue.slot,count:hi-lo)
            let drawing = p.layer(mouth.childIDs[cue.slot]).map { StudioDiscovery.label($0.name) } ?? ""
            listing.append("[\(cue.sample.lowerBound),\(cue.sample.upperBound)) → 帧 [\(lo),\(hi)) · \(cue.slot)=\(drawing)")
        }
        var candidate = p
        let changed = try MouthCorrection.applyTimedSlots(layerID:mouth.id,startFrame:projectStart,slots:slots,in:&candidate)
        guard changed > 0 else { throw Problem.changed }
        guard try candidate.reconcilingLiveRigEdit(from:p) == candidate else { throw Problem.target }
        try ProjectFile.validate(candidate)
        let title = StudioDiscovery.label(clip.clip.source.displayName)
        let summary = "本机提供的时间码 · 干声「\(title)」 · \(clip.clip.id.uuidString)" +
            "\n源样本 [\(a),\(b)) · 48 kHz → \(clock.label) fps · 改动 \(changed) 帧。仅写口型切换键，不改声音。" +
            "\n" + listing.joined(separator:"\n")
        var action = ActionSpec(); action.preset = Self.id; action.target = mouth.name
        action.from = Double(projectStart); action.to = Double(projectEnd)
        var plan = PlanSpec(); plan.actions = [action]
        let end = min(p.duration,clock.seconds(projectEnd))
        return PreparedPlan(scene:plan,report:.init(items:[.init(action:action,status:summary,endTime:end)],end:end),
                            verifiedProject:candidate)
    }
}
