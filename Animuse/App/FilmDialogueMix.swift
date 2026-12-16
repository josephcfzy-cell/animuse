import Foundation

/// Dialogue-first mix for an authored paragraph. Write ordinary editable bus
/// automation from owned dry takes, not a detector that treats every file as speech.
enum FilmDialogueMix {
    static func directive(_ story:String) -> (story:String, enabled:Bool) {
        // The caller uses VoicePlan's visual text, after quoted lines have
        // been separated. Require an independent, comma-delimited directive.
        let cleaned = story.replacingOccurrences(
            of:#"([：:，,])(?:\s*对白优先混音\s*[，,])+"#,with:"$1",options:.regularExpression)
        return (cleaned, cleaned != story)
    }

    static let attack = 2_880   // 60 ms before the first voiced 10 ms block.
    static let release = 11_520 // 240 ms after the last voiced block.
    private static let hop = 480

    struct Result {
        let mix: AudioArrangement
        let phrases: Int
        let hasRoom: Bool
    }

    /// Work on a draft; preserve all source metadata, pans, trims and fades.
    /// The session must own *every* file in this new mix. Imported soundtrack
    /// content cannot accidentally trigger a dialogue envelope.
    static func arrange(_ draft:AudioArrangement, dry:[UUID:URL], duration:Double) throws -> Result {
        try draft.validate()
        let reason = DirectionFailure("对白优先混音仅用于本次成片的独立干声和本机配乐，不重写附件原声。")
        let files = draft.fileClips
        guard duration.isFinite, (6...60).contains(duration), draft.busList.isEmpty,
              !files.isEmpty, Set(files.map(\.id)) == Set(dry.keys),
              draft.clips.contains(where:{ $0.score.map { $0.kind != .rain && $0.kind != .surf } ?? false }) else {
            throw reason
        }
        let rate = AudioArrangement.Automation.rate, end = Int((duration*rate).rounded())
        // Analyse the *final project clock* from the placed clips (including
        // J/L overlap), not nominal dialogue slots or picture markers.
        var power = [Double](repeating:0,count:(end+hop-1)/hop)
        for clip in files {
            try Task.checkCancellation()
            guard let url = dry[clip.id], url.lastPathComponent == clip.source.fileName,
                  clip.trimIn == 0, clip.fadeIn == 0, clip.fadeOut == 0,
                  clip.gain == 1, !clip.muted, clip.envelope == nil,
                  clip.automation == nil, clip.stretchedSamples == nil,
                  clip.start <= duration, clip.length <= 30,
                  let pcm = VoiceSamples.readWAV(url,sampleRate:rate),
                  pcm.count == clip.playbackFrames else { throw reason }
            let start = Int((clip.start*rate).rounded())
            guard start < end, pcm.count <= end-start else { throw reason }
            for (i,v) in pcm.enumerated() {
                if i.isMultiple(of:8192) { try Task.checkCancellation() }
                let x = Double(v)
                power[(start+i)/hop] += x*x
            }
        }
        var active = [Range<Int>]()
        for (b,value) in power.enumerated() where value >= Double(hop)*0.008*0.008 {
            let start = b*hop, stop = min(end,start+hop)
            if let last = active.last, start-last.upperBound <= attack+release {
                // Short pauses are intentional breathing space, not a reason
                // to pump the music twice. Longer pauses recover to unity.
                active[active.count-1] = last.lowerBound..<stop
            } else { active.append(start..<stop) }
        }
        guard !active.isEmpty, active.count*4+2 <= AudioArrangement.Automation.maximumKeys else {
            throw DirectionFailure("无法从本次干声找到可编辑的清晰发声段，未改写原工程。")
        }
        func envelope(_ reduction:Double) -> AudioArrangement.Automation {
            var keys = [AudioArrangement.Automation.Key]()
            func add(_ sample:Int,_ value:Double,_ curve:AudioArrangement.Automation.Curve) {
                let key = AudioArrangement.Automation.Key(sample:sample,value:value,curve:curve)
                if keys.last?.sample == sample { keys[keys.count-1] = key }
                else { keys.append(key) }
            }
            add(0,1,.hold)
            for range in active {
                add(max(0,range.lowerBound-attack),1,.smooth)
                add(range.lowerBound,reduction,.hold)
                add(range.upperBound,reduction,.smooth)
                // The tail can outlive a short film; keep its real duration
                // rather than whipping the score back to unity at the end.
                add(range.upperBound+release,1,.hold)
            }
            return .init(gain:keys)
        }
        let voice = AudioArrangement.Bus(slot:1,name:"对白")
        var music = AudioArrangement.Bus(slot:2,name:"配乐")
        music.automation = envelope(0.48)
        var room = AudioArrangement.Bus(slot:3,name:"环境")
        room.automation = envelope(0.75)
        var hasRoom = false
        var mix = draft
        for i in mix.clips.indices {
            if let score = mix.clips[i].score {
                let ambience = score.kind == .rain || score.kind == .surf
                hasRoom = hasRoom || ambience
                mix.clips[i].busID = ambience ? room.id : music.id
                mix.clips[i].score?.duck = 0  // The authored keys are the only ducking.
            } else {
                mix.clips[i].busID = voice.id
            }
        }
        mix.buses = hasRoom ? [voice,music,room] : [voice,music]
        mix.needsRender = true
        try mix.validate()
        return .init(mix:mix,phrases:active.count,hasRoom:hasRoom)
    }
}

/// Builds ordinary editable ambience sources on the same 48 kHz clock as
/// picture, with no new files, model request, voice metadata or mixer schema.
enum FilmAtmosphereBridge {
    static let halfFrames = 4
    private static let ticks = 2000

    struct Plan {
        let clips: [AudioArrangement.Clip]
        let continuous: [Int]
        let overlaps: [Int]
        var note: String {
            var groups = [String]()
            if !continuous.isEmpty { groups.append("同类环境不断声 "+continuous.map{ "F"+String($0) }.joined(separator:"、")) }
            if !overlaps.isEmpty { groups.append("8帧交叠 "+overlaps.map{ "F"+String($0) }.joined(separator:"、")) }
            return "环境声桥 · " + groups.joined(separator:" · ")
        }
    }

    static func directive(_ text:String) -> (story:String,enabled:Bool) {
        let short = FilmPropFoley.directive(text,option:"环境声桥")
        return short.enabled ? short : FilmPropFoley.directive(text,option:"切换场景时环境声别断")
    }

    static func check(_ brief:String,hasImportedMaster:Bool) throws {
        guard !FilmAgentStory.muted(brief),
              !["无环境音","无环境声","不要环境音","没有环境音","没有环境声","不要环境声","不加环境声","不加环境音","no ambience"]
                .contains(where:brief.lowercased().contains) else {
            throw DirectionFailure("环境声桥与静音或关闭环境声冲突，请只保留一项。")
        }
        guard !hasImportedMaster else {
            throw DirectionFailure("环境声桥只衔接本次生成的环境音，不改写附件的已有原声。")
        }
    }

    static func kind(_ place:String) -> AudioArrangement.Score.Kind? {
        switch place {
        case "海边日落","灯塔湾": return .surf
        case "雨夜街道","赛博朋克": return .rain
        default: return nil
        }
    }

    private struct Span {
        var frames: Range<Int>
        let kind: AudioArrangement.Score.Kind?
    }

    static func plan(_ places:[String],cuts:[Range<Int>]) throws -> Plan {
        let failure = DirectionFailure("环境声桥需要相邻可衔接的内置环境，例如【海边日落】→【灯塔湾】或【灯塔湾】→【雨夜街道】。")
        guard places.count == cuts.count, (2...24).contains(cuts.count),
              cuts.first?.lowerBound == 0, let end = cuts.last?.upperBound,
              (144...1440).contains(end), cuts.allSatisfy({ $0.count >= 12 }),
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.upperBound == $1.lowerBound })
        else { throw failure }

        var spans = [Span](), continuous = [Int](), overlaps = [Int]()
        for (i,cut) in cuts.enumerated() {
            let family = kind(places[i])
            if let previous = spans.last, previous.kind == family {
                if family != nil && i > 0 && places[i] != places[i-1] { continuous.append(cut.lowerBound) }
                spans[spans.count-1].frames = previous.frames.lowerBound..<cut.upperBound
            } else {
                if family != nil && spans.last?.kind != nil { overlaps.append(cut.lowerBound) }
                spans.append(.init(frames:cut,kind:family))
            }
        }
        guard !continuous.isEmpty || !overlaps.isEmpty else { throw failure }
        let bridges = Set(overlaps)
        let rate = AudioArrangement.Automation.rate

        let clips = spans.compactMap { group -> AudioArrangement.Clip? in
            guard let family = group.kind else { return nil }
            let a = group.frames.lowerBound, b = group.frames.upperBound
            let fadeUp = bridges.contains(a), fadeDown = bridges.contains(b)
            let first = (a-(fadeUp ? halfFrames : 0))*ticks
            let stop = (b+(fadeDown ? halfFrames : 0))*ticks
            // Each acoustic family has a single absolute synthetic phase for
            // this film. Seeking, return visits and overlapping need no pad file.
            let stem = AudioArrangement.Score(kind:family,bpm:72,root:48,frames:end*ticks,duck:0.65)
            var clip = stem.makeClip(start:Double(first)/rate,gain:0.22,pan:0)
            clip.source.displayName += " · 环境声桥"
            clip.trimIn = Double(first)/rate
            clip.length = Double(stop-first)/rate
            if fadeUp { clip.fadeIn = 0 }
            if fadeDown { clip.fadeOut = 0 }

            var keys = [AudioArrangement.Automation.Key]()
            func overlap(at frame:Int,enter:Bool) {
                let start = (frame-halfFrames)*ticks, length = halfFrames*2*ticks
                // Four segments in source/sample coordinates approximate the
                // equal-power sin/cos pair. Offsets do not depend on sample reads.
                for i in 0...4 {
                    let phase = Double(i)*Double.pi/8
                    let power = i == 0 ? (enter ? 0.0 : 1.0) : i == 4 ? (enter ? 1.0 : 0.0) :
                        (enter ? sin(phase) : cos(phase))
                    keys.append(.init(sample:start+i*length/4,value:power,curve:i == 4 ? .hold : .linear))
                }
            }
            if fadeUp { overlap(at:a,enter:true) }
            if fadeDown { overlap(at:b,enter:false) }
            if !keys.isEmpty { clip.automation = .init(gain:keys) }
            return clip
        }
        return Plan(clips:clips,continuous:continuous,overlaps:overlaps)
    }
}
