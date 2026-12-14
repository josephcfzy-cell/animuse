import Foundation

/// One exact, local-only movie operation. These are frame indices, never
/// filename guesses or model-provided timestamps. No media enters the prompt.
struct StudioMovie: Equatable {
    typealias Mode = StudioMedia.Mode
    let mode: Mode
    let slot: Int       // 0 for an import; one-based video slot otherwise
    let first, last: Int // inclusive, original movie ticks or reel exposures
    let destination: Int
    let percent: Int    // negative = reverse exposures, also reverse stereo PCM

    var pitch: Bool { mode == .moviePitch || mode == .videoPitch }
    var sound: Bool { pitch || mode == .movieSound || mode == .videoSync }
    var importing: Bool { mode == .movie || mode == .movieSound || mode == .moviePitch }
    var valid: Bool {
        guard importing || mode == .videoCut || mode == .videoSync || mode == .videoPitch,
              (-800...800).contains(percent), abs(percent) >= 13,
              !pitch || (50...200).contains(abs(percent)),
              (0..<864_000).contains(destination), first >= 0, last >= first,
              last < (importing ? 864_000 : 180), last-first < 180 else { return false }
        return importing ? slot == 0 : (1...32768).contains(slot)
    }

    var action: ActionSpec {
        var a = ActionSpec()
        a.preset = StudioMedia.id; a.shape = mode.rawValue
        a.from = Double(first); a.to = Double(last); a.start = Double(destination)
        a.intensity = Double(percent); a.value = Double(slot)
        return a
    }

    static func decode(_ a: ActionSpec, mode: Mode) -> Self? {
        guard let slot = Int(exactly:a.value), let first = Int(exactly:a.from),
              let last = Int(exactly:a.to), let at = Int(exactly:a.start),
              let speed = Int(exactly:a.intensity) else { return nil }
        let cut = Self(mode:mode,slot:slot,first:first,last:last,destination:at,percent:speed)
        return cut.valid && a == cut.action ? cut : nil
    }

    var explanation: String {
        let subject = importing ? "导入本机电影，按工程帧率采样原片第" : "重剪第 \(slot) 个视频轨的本地样本"
        let effect = sound ? (importing ? "同时提取第一条原声到混音台。" : "需重新选择同一原片，替换已配对的原声片段。")
            + (pitch ? "保持音高，源与输出均需 0.08–30 秒。倒放时原声也会反转。" : "音高随速度改变。") +
            "需在混音台应用后才会替换播放和导出的声音。" : "只处理画面，不改音频。"
        return subject + " \(first)–\(last)（从 0 起，含两端），放入工程第 \(destination) 帧。" +
            (percent < 0 ? "倒放 " : "正放 ") + "\(abs(percent))%。" + effect +
            (importing ? "最多 180 张，最长边 900，源文件不超过 128 MiB。" : "保留原图和切换键，替换片段播放范围及速度。")
    }

    enum Problem: LocalizedError {
        case range, source, timing, pairing, audio, conflict, noChange, pitch
        var errorDescription: String? {
            switch self {
            case .range: return "请核对源帧、目标帧和速度。每段 1–180 张，绝对速度 13%–800%，工程最长 60 分钟。"
            case .source: return "视频序号无效、受保护，或抽帧已被增删。发送「检查嵌入素材」核对视频轨。"
            case .timing: return "视频已有波纹切点或切换键被改写，无法保证逐帧对齐。请先在专用图层解除或另行导入。"
            case .pairing: return "此视频的原声配对状态与命令不符。已有配对请用「音画重剪」并选择同一原片。"
            case .pitch: return "保调音画重剪要求原声与结果都在 0.08–30 秒之间，速度为 50%–200%。"
            case .audio: return "没有可完整读取的原声，或超出音频处理限制。可改为只导入画面。"
            case .conflict: return "原声已被编辑或带有自动化键，不能安全覆盖。请保留原轨并另行导入。"
            case .noChange: return "剪辑范围、方向和速度没有变化。"
            }
        }
    }

    static func reels(in p: Project) -> [Layer] {
        let locked = Set(p.linkedSceneList.flatMap { Array($0.layers.values) + [$0.groupID] })
        return p.layers.filter { $0.kind == .switchLayer && $0.mediaSamples != nil &&
            $0.meshStage == nil && !locked.contains($0.id) }
    }

    /// Destination and source clocks can differ, e.g. after changing a
    /// project's frame rate. One integer ceiling, no per-picture drift.
    struct Schedule {
        let reel: Layer?
        let source: MediaSamples
        let span: StageLane.Span
        let window: StageLane.VideoWindow
        let stop: Int // timeline out, exclusive
        let pcmRange: Range<Int> // absolute, in 48 kHz frames
        let pcmCount: Int        // retimed output, in 48 kHz frames
    }
    func schedule(in p: Project) throws -> Schedule {
        guard valid, (1...240).contains(p.fps), p.duration.isFinite, p.duration > 0 else { throw Problem.range }
        let reel: Layer?, source: MediaSamples
        let a: Int, b: Int
        if importing {
            reel = nil; a = 0; b = last-first
            source = MediaSamples(fps:p.fps,hold:1,count:b+1,frameRateDenominator:p.frameRateDenominator,originFrame:first)
            guard p.layers.count+source.count+(sound ? 2 : 1) <= 32_768 else { throw Problem.range }
        } else {
            let list = Self.reels(in:p)
            guard list.indices.contains(slot-1) else { throw Problem.source }
            let l = list[slot-1]
            guard let samples = l.mediaSamples, last < samples.count,
                  l.childIDs.count == samples.count, Set(l.childIDs).count == samples.count else { throw Problem.source }
            try samples.validate()
            let switchTrack = l.anim.switchIndex
            guard l.stageLane?.playback?.clock?.steps.isEmpty != false, switchTrack.isDiscrete,
                  switchTrack.modifier == nil, switchTrack.keys.count == samples.count,
                  !p.smartBoneList.contains(where:{ $0.enabled && $0.targets.contains { $0.targetID == l.id } }),
                  !p.actionList.contains(where:{ $0.layers[l.id]?.switchIndex.keys.isEmpty == false })
            else { throw Problem.timing }
            let assets = Set(p.assets.map(\.id))
            for (i,key) in switchTrack.keys.enumerated() {
                guard key.time == samples.frameClock.seconds(i*samples.hold),
                      let index = Int(exactly:key.value), l.childIDs.indices.contains(index),
                      let child = p.layer(l.childIDs[index]), child.kind == .image, child.parentID == l.id,
                      child.sourceSample == i, let id = child.assetID, assets.contains(id) else { throw Problem.timing }
            }
            let previous = l.stageLane?.playback?.window
            guard (previous?.sound != nil) == sound else { throw Problem.pairing }
            if sound {
                guard let id = previous?.sound, let stamp = previous?.soundStamp,
                      let stem = p.audioArrangement?.clips.first(where: { $0.id == id }),
                      stem.score == nil, stem.trimIn == 0, stem.length == stem.source.duration,
                      stem.fadeIn == 0, stem.fadeOut == 0, stem.envelope == nil, stem.automation == nil,
                      stem.source.externalMedia == stamp, l.externalMedia != nil,
                      let playback = l.stageLane?.playback, let cut = previous,
                      cut.matchesPitch(stem,media:samples,rate:playback.rate),
                      stem.start == l.stageLane?.span?.start,
                      p.layers.filter({ $0.stageLane?.playback?.window?.sound == id }).count == 1,
                      p.layers.contains(where: { $0.stageLane?.clip == id }) else { throw Problem.conflict }
            }
            source = samples; reel = l; a = first; b = last
        }
        try source.validate()
        let input = source.frameClock, output = p.frameClock
        let ticks = (b-a+1)*source.hold
        let n = ticks * input.denominator * output.numerator * 100
        let d = input.numerator * output.denominator * abs(percent)
        let stop = destination + (n+d-1)/d
        let start = output.seconds(destination), end = output.seconds(stop)
        guard stop <= 864_000, end <= 3600 else { throw Problem.range }
        let fromSample = Int((input.seconds(source.sourceFrame(a))*48_000).rounded())
        let toSample = Int((input.seconds(source.sourceFrame(b+1))*48_000).rounded())
        let length = input.seconds(ticks)*100/Double(abs(percent))
        var pcmCount = Int(((start+length)*48_000).rounded()) - Int((start*48_000).rounded())
        if pitch {
            let selected = toSample - fromSample
            // A source window and a destination can start at different
            // fractional samples. At the exact 2:1 limits preserve the
            // mixer's strict bound, without shifting the in-point.
            if abs(percent) == 100 { pcmCount = selected }
            if abs(percent) == 200 { pcmCount = max(pcmCount,(selected+1)/2) }
            if abs(percent) == 50 { pcmCount = min(pcmCount,2*selected) }
            guard (3840...1_440_000).contains(selected), (3840...1_440_000).contains(pcmCount),
                  selected == pcmCount || AudioArrangement.Clip.validStretch(source:selected,output:pcmCount)
            else { throw Problem.pitch }
        }
        if sound {
            guard max(p.duration,end) <= 120, (1...1_440_000).contains(toSample-fromSample),
                  (1...1_440_000).contains(pcmCount) else { throw Problem.audio }
            if importing {
                let mix = p.audioArrangement ?? AudioArrangement()
                let extra = mix.containsCurrentMaster(p.audio) ? 1 : 2
                guard mix.clips.count + extra <= AudioArrangement.maximumClips else { throw AudioArrangement.Problem.limit }
            }
        }
        var window = StageLane.VideoWindow(first:a,last:b,reverse:percent < 0)
        if let old = reel?.stageLane?.playback?.window { window.sound = old.sound; window.soundStamp = old.soundStamp }
        if pitch { window.pitchFrames = pcmCount }
        let span = StageLane.Span(start:start,end:end)
        if reel?.stageLane == .video(span:span,playback:.init(rate:Double(abs(percent))/100,window:window)) { throw Problem.noChange }
        return Schedule(reel:reel,source:source,span:span,window:window,stop:stop,
                        pcmRange:fromSample..<toSample,pcmCount:pcmCount)
    }

    static func command(_ text: String, conversational: Bool) -> Self? {
        let pattern = conversational
            ? #"(?:请|麻烦)?(?:帮我)?(导入保调电影|导入有声电影|导入无声电影|重剪视频|保调音画重剪|音画重剪)\s*([0-9]{0,5})[，,]\s*取第?([0-9]{1,6})到([0-9]{1,6})帧[，,]\s*放到第?([0-9]{1,6})帧[，,]\s*(正放|倒放)\s*([0-9]{1,3})[%％]"#
            : #"(导入保调电影|导入有声电影|导入无声电影|重剪视频|保调音画重剪|音画重剪)\s*([0-9]{0,5})\s*源\s*([0-9]{1,6})(?:到|至|-)\s*([0-9]{1,6})帧\s*放到\s*([0-9]{1,6})帧\s*(正放|倒放)\s*([0-9]{1,3})[%％]"#
        guard let m = StudioPhrases.match(pattern,text), let a = Int(m[3]), let b = Int(m[4]),
              let position = Int(m[5]), let rate = Int(m[7]) else { return nil }
        let mode: Mode
        switch m[1] {
        case "导入有声电影": mode = .movieSound
        case "导入保调电影": mode = .moviePitch
        case "保调音画重剪": mode = .videoPitch
        case "导入无声电影": mode = .movie
        case "音画重剪": mode = .videoSync
        default: mode = .videoCut
        }
        guard m[2].isEmpty == (mode == .movieSound || mode == .movie || mode == .moviePitch) else { return nil }
        let edit = Self(mode:mode,slot:Int(m[2]) ?? 0,first:a,last:b,destination:position,percent:m[6] == "倒放" ? -rate : rate)
        return edit.valid ? edit : nil
    }
}
