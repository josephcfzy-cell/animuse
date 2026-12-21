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

extension StudioVisemeTake {
    static let datHelp = """
    在对话附件「文件」选择一张 Moho/Papagayo 的 .dat 切换表，再发送：
    导入口型切换表 阿岚口型｜片段 UUID｜源帧率 24/1｜到干声末
    也可写「｜至源第 24 帧」（含末帧）。切换名称默认须与该层子图完全相同；可附「｜映射 rest=0,AI=2,O=4」。按原干声音频定位，不重新配音。
    """
    static func tableClaims(_ text: String) -> Bool {
        text.contains("导入口型切换表") || text.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("MohoSwitch1")
    }

    /// Convert the DAT timeline to project frames before quantizing. For
    /// example, 29.97's 1601.6-sample frame must not round to 1602 then snap
    /// one frame late. Int64 is bounded by the 1-hour / 60,000 clock limits.
    static func prepareTable(_ data: Data, request: String, in p: Project) throws -> PreparedPlan {
        let prefix = "导入口型切换表 "
        guard request.hasPrefix(prefix), request.utf8.count <= 2048,
              request.rangeOfCharacter(from:.controlCharacters.union(.init(charactersIn:"\\;；"))) == nil
        else { throw TableProblem.command }
        let fields = request.dropFirst(prefix.count).replacingOccurrences(of:"｜",with:"|")
            .components(separatedBy:"|").map { $0.trimmingCharacters(in:.whitespaces) }
        guard (4...5).contains(fields.count), StudioSuite.validName(fields[0]),
              fields[1].hasPrefix("片段 "), let id = UUID(uuidString:String(fields[1].dropFirst(3))),
              fields[2].hasPrefix("源帧率 ") else { throw TableProblem.command }
        let rateText = String(fields[2].dropFirst(4))
        let nd = rateText.components(separatedBy:"/")
        guard nd.count == 2, let n = Self.integer(nd[0],max:60_000), let d = Self.integer(nd[1],max:1001),
              let sourceClock = try? FrameClock(numerator:n,denominator:d) else { throw TableProblem.command }
        guard p.filmMaster == nil, let projectLimit = Self.sample(p.duration),
              (1...240).contains(p.frameClock.nominal) else { throw Problem.timeline }
        guard let mix = p.audioArrangement else { throw Problem.source }
        try mix.validate()
        let matches = mix.clips.filter { $0.id == id }
        guard matches.count == 1, let clip = matches.first.flatMap({ Source($0,in:p) }) else { throw Problem.source }
        guard let mouth = StudioActions.exactLayer(fields[0],in:p), MouthCorrection.isCandidate(mouth),
              !mouth.anim.switchIndex.isMuted, mouth.switchChildInterpolation != true else { throw Problem.target }
        let names = mouth.childIDs.map { p.layer($0)?.name ?? "" }
        let index = Dictionary(grouping:names.indices,by:{ names[$0] })
        // Units: (48 kHz sample * source fps numerator). Both an authored
        // source-frame boundary and an edited source trim are exact here.
        let unitsPerFrame = Int64(rate)*Int64(sourceClock.denominator)
        let unitsPerSample = Int64(sourceClock.numerator)
        let low = Int64(clip.trim.lowerBound)*unitsPerSample
        let high = Int64(clip.trim.upperBound)*unitsPerSample
        let maxSourceFrame = Int((Int64(maximumSample)*unitsPerSample)/unitsPerFrame)+1
        let limit: Int64
        if fields[3] == "到干声末" { limit = high }
        else {
            guard fields[3].hasPrefix("至源第 "), fields[3].hasSuffix(" 帧"),
                  let f = integer(String(fields[3].dropFirst(4).dropLast(2)),max:maxSourceFrame),
                  f > 0 else { throw TableProblem.command }
            limit = Int64(f)*unitsPerFrame
        }
        guard low < limit, limit <= high else { throw Problem.source }
        let rows = try tableRows(data,maximumFrame:maxSourceFrame)
        let usedNames = Set(rows.map(\.name))
        var overrides: [String:Int] = [:]
        if fields.count == 5 {
            guard fields[4].hasPrefix("映射 ") else { throw TableProblem.command }
            for field in fields[4].dropFirst(3).components(separatedBy:",") {
                let pair = field.components(separatedBy:"=")
                guard pair.count == 2, usedNames.contains(pair[0]),
                      let idx = integer(pair[1],max:names.count-1),
                      overrides.updateValue(idx,forKey:pair[0]) == nil else { throw TableProblem.mapping }
            }
        }
        func slot(_ name: String) throws -> Int {
            if let v = overrides[name] { return v }
            guard let m = index[name], m.count == 1 else { throw TableProblem.mapping }
            return m[0]
        }
        let placedOffset = Int64(clip.placed-clip.trim.lowerBound)*unitsPerSample
        func at(_ origin: Int64) throws -> Int {
            let placed = origin + placedOffset
            guard placed >= 0, placed <= Int64(projectLimit)*unitsPerSample else { throw Problem.timeline }
            let m = placed*Int64(p.frameClock.numerator)
            let divisor = unitsPerSample*Int64(rate)*Int64(p.frameClock.denominator)
            return Int((m+divisor-1)/divisor)
        }
        func origin(_ row: MohoSwitchData.Entry) -> Int64 { Int64(row.frame-1)*unitsPerFrame }
        var parts: [(Range<Int>,Int)] = [], lines: [String] = []
        for i in rows.indices {
            let row = rows[i], a = max(low,origin(row))
            let b = min(limit,i+1 == rows.count ? limit : origin(rows[i+1]))
            if a >= b { continue }
            let selected = try slot(row.name)
            let lo = try at(a), hi = try at(b)
            guard lo < hi else { throw Problem.quantization }
            guard parts.count < maximumCues else { throw TableProblem.limit }
            parts.append((lo..<hi,selected))
            let child = StudioDiscovery.label(names[selected])
            lines.append("源第 \(row.frame) 帧 · \(StudioDiscovery.label(row.name)) → 项目帧 [\(lo),\(hi)) · \(selected)=\(child)" +
                         (origin(row) < low ? "（继承到裁切起点）" : ""))
        }
        guard let begin = parts.first?.0.lowerBound, let end = parts.last?.0.upperBound,
              (1...MouthCorrection.limit).contains(end-begin),
              end <= MouthCorrection.totalFrames(p) else { throw Problem.timeline }
        let slots = parts.flatMap { Array(repeating:$0.1,count:$0.0.count) }
        // Preserve even a same-drawing cut at a visible authored key. Never
        // create one at a held-in trim boundary; that is not a source key.
        let anchors = Set(parts.dropFirst().map { $0.0.lowerBound })
        var candidate = p
        let changed = try MouthCorrection.applyTimedSlots(layerID:mouth.id,startFrame:begin,slots:slots,
                                                          retain:anchors,in:&candidate)
        guard candidate != p else { throw Problem.changed }
        guard try candidate.reconcilingLiveRigEdit(from:p) == candidate else { throw Problem.target }
        try ProjectFile.validate(candidate)
        let trimmed = rows.count-parts.count
        let title = StudioDiscovery.label(clip.clip.source.displayName)
        let summary = "MohoSwitch1 · 原声起点为源第 1 帧 · \(sourceClock.label) → \(p.frameClock.label) fps" +
            "\n干声「\(title)」 · \(id.uuidString) · 源采样裁切 [\(clip.trim.lowerBound),\(clip.trim.upperBound))" +
            "\n覆盖项目帧 [\(begin),\(end)) · \(changed) 帧改变画稿 · \(anchors.count) 个表内切点 · \(trimmed) 条在选段外。" +
            "\n只写可编辑切换键，不改音频。\n" + lines.joined(separator:"\n")
        var action = ActionSpec(); action.preset = Self.id; action.target = mouth.name
        action.from = Double(begin); action.to = Double(end)
        var plan = PlanSpec(); plan.actions = [action]
        let endTime = min(p.duration,p.frameClock.seconds(end))
        return .init(scene:plan,report:.init(items:[.init(action:action,status:summary,endTime:endTime)],end:endTime),
                     verifiedProject:candidate)
    }

    private static func tableRows(_ data: Data, maximumFrame: Int) throws -> [MohoSwitchData.Entry] {
        do { return try MohoSwitchData.parse(data,maximumFrame:maximumFrame) }
        catch MohoSwitchData.Problem.limit { throw TableProblem.limit }
        catch { throw TableProblem.format }
    }

    enum TableProblem: LocalizedError {
        case command, format, mapping, limit
        var errorDescription: String? {
            switch self {
            case .command: return StudioVisemeTake.datHelp
            case .format: return "需要 UTF-8 的 MohoSwitch1 表，帧号须从 1 起、严格递增，不能重复。未修改工程。"
            case .mapping: return "表内口型未唯一匹配直接子图；请核对图名，或显式使用「映射 rest=0,AI=2,O=4」。"
            case .limit: return "切换表超出限制（1 MiB、4,000 条；每次审核最多 96 段）。请分段导入。"
            }
        }
    }
}
