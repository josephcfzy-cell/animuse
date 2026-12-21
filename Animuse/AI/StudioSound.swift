import Foundation

/// A reviewed change stores a recipe, not an authorization. The planner can
/// neither read an external file nor start a capture, synthesis or upload.
enum StudioSound: String, CaseIterable, StudioOperation {
    case score = "score_cue", source = "sound_source", bind = "signal_bind", voice = "voice_cue"
    case mixKey = "mix_key", mixMove = "mix_move", mixRemove = "mix_remove", mixClear = "mix_clear"
    case bus = "mix_bus", route = "mix_route", fader = "mix_fader"
    case stretch = "mix_stretch"
    typealias Mix = AudioArrangement
    typealias Automation = Mix.Automation
    var automationEdit: Bool { [.mixKey,.mixMove,.mixRemove,.mixClear].contains(self) }

    var busEdit: Bool { [.bus,.route,.fader].contains(self) }
    var changesMix: Bool { automationEdit || busEdit || self == .stretch }
    var title: String {
        switch self {
        case .stretch: return "保调伸缩"
        case .bus: return "混音总线"
        case .route: return "片段路由"
        case .fader: return "总线推子"
        case .score: return "配乐片段"
        case .source: return "加入主音轨"
        case .bind: return "信号映射"
        case .voice: return "台词草稿"
        case .mixKey: return "混音自动化键"
        case .mixMove: return "移动混音键"
        case .mixRemove: return "删除混音键"
        case .mixClear: return "清空混音曲线"
        }
    }
    var spec: String {
        switch self {
        case .stretch:
            return "Exact 混音片段N 保调伸缩到第K帧 (shape fit, to K absolute exclusive project frame 1..28800), or 混音片段N 恢复原速 (shape reset, to 0). target existing clip slot string 1..\(AudioArrangement.maximumClips). Unpaired clips only; source 0.08..60s, result >=0.08s and 0.5..2x length. Offline pitch compensation; no file or print."
        case .bus:
            return "Exact 新建混音总线N「name」/混音总线N 改名「name」/删除混音总线N. target bus1..bus8 fixed slot, shape create|rename (text unique name 1..32 chars) or remove (no text, reroutes members direct). No print."
        case .route:
            return "Exact 混音片段N 送至总线K or 混音片段N 直出. target existing mixer slot string, value integer bus 1..8, 0 direct. Replaces one route. No print."
        case .fader:
            return "Exact 混音总线N 增益/声像 n or 静音/独奏 开/关. target bus1..bus8, shape gain 0..2, pan -1..1, mute|solo 0|1, value required. Any solos exclude direct and non-solo; mute wins. No print."
        case .score:
            return "target mixer, shape felt|strings|pulse|rain|surf. from first 0-based frame, to COUNT, value BPM 36..200, size MIDI root 24..84, x gain >0..2, y pan -1..1, moveX duck 0..1 from file stems. All required. Adds editable local synth stem, no files, publish manually. Existing unrepresented master requires sound_source first."
        case .source:
            return "Exact 加入主音轨 only. target mixer. Add existing master by internal reference once; no files or device access, no duplicate printed mix."
        case .bind:
            return "Exact 信号映射. target unique writable bone, shape level|leftX|leftY|rightX|rightY|leftTrigger|rightTrigger. from,to degrees (-360..360), value gain .25..3, x smoothing 0..0.3 seconds, y gate -90..-15 dB for level or dead zone 0..0.5 for pad. Optional pad hint A|B|X|Y|LB|RB plus switchTo exact action name. Stores one idle profile per device, never starts input."
        case .voice:
            return "Exact 台词草稿 only. target mixer, from 0-based frame, shape system|mimo, text explicit 1..160 chars. Saves a line in project. No TTS call. Separate confirmation inside local mixer for each line."
        case .mixKey:
            return "target 1-based clip slot string OR bus1..bus8 (PROJECT sample clock), shape gain (multiplier 0..2) or pan (offset -1..1), from original source sample for clip or project sample for bus (integer seconds*48000 rounded, not playhead/trim), value required, hint linear|smooth|hold outgoing. Upsert; edge values hold. Review only, no print. Inspect sound_design."
        case .mixMove:
            return "Exact 移动增益键/移动声像键 only. target mixer slot string or bus1..bus8, shape gain|pan, from exact sample to unused sample (48 kHz source for clip/project for bus). No print."
        case .mixRemove:
            return "Exact 删除增益键/删除声像键 only. target mixer slot string or bus1..bus8, shape gain|pan, from exact 48k sample (source for clip/project for bus). No print."
        case .mixClear:
            return "Exact 清空增益键/清空声像键 only. target mixer slot string or bus1..bus8, shape gain|pan. Clears only this lane, including trimmed keys. No print."
        }
    }
    var requiredNumbers: [ActionSpec.CodingKeys] {
        switch self {
        case .stretch: return [.to]
        case .score: return [.from,.to,.value,.size,.x,.y,.moveX]
        case .source,.bus: return []
        case .route,.fader: return [.value]
        case .bind: return [.from,.to,.value,.x,.y]
        case .voice: return [.from]
        case .mixKey: return [.from,.value]
        case .mixMove: return [.from,.to]
        case .mixRemove: return [.from]
        case .mixClear: return []
        }
    }
    func timed(_ mode: String) -> Bool { false }
    func requiresExactRequest(_ a: ActionSpec) -> Bool { self != .score && self != .mixKey }
    func detail(_ a: ActionSpec, result: String) -> String { result }

    func prerequisite(in p: Project) -> String? {
        let mix = p.audioArrangement ?? Mix()
        switch self {
        case .stretch:
            guard !mix.clips.isEmpty else { return "needs_mixer_clip" }
            let paired = Set(p.layers.compactMap { $0.stageLane?.playback?.window?.sound })
            guard mix.clips.contains(where:{ !paired.contains($0.id) }) else { return "needs_unpaired_clip" }
            return p.duration > 0 && p.duration <= 120 ? nil : "needs_short_mix"
        case .bind: return p.bones.isEmpty ? "needs_signal_bone" : nil
        case .voice:
            guard (p.voiceCues?.count ?? 0) < 24 else { return "voice_queue_full" }
        case .source: if mix.containsCurrentMaster(p.audio) { return "needs_unstaged_master" }
        case .score: if !mix.containsCurrentMaster(p.audio) { return "stage_master_first" }
        case .bus,.route,.fader:
            guard p.duration > 0 && p.duration <= 120 else { return "needs_short_mix" }
            if self == .route && mix.clips.isEmpty { return "needs_mixer_clip" }
            if self != .bus && mix.busList.isEmpty { return "needs_mix_bus" }
            return nil
        case .mixKey,.mixMove,.mixRemove,.mixClear:
            if mix.busList.isEmpty && mix.clips.isEmpty { return "needs_mixer_clip" }
            if !(p.duration > 0 && p.duration <= 120) { return "needs_short_mix" }
            if self != .mixKey && !mix.clips.contains(where: { $0.automation != nil }) &&
                !mix.busList.contains(where: { $0.automation != nil }) { return "needs_mix_key" }
            return nil // An edit is legal even with all slots occupied.
        }
        if mix.clips.count >= Mix.maximumClips { return "mixer_full" }
        return p.duration > 0 && p.duration <= 120 ? nil : "needs_short_mix"
    }
    func valid(_ a: ActionSpec) -> Bool {
        if self == .stretch {
            guard a.preset == rawValue, Self.number(a.target) != nil, !a.target.hasPrefix("bus"),
                  (a.shape == "fit" && StudioSuite.integer(a.to,1...28800)) || (a.shape == "reset" && a.to == 0)
            else { return false }
            var clean = ActionSpec()
            clean.preset = rawValue; clean.target = a.target; clean.shape = a.shape; clean.to = a.to
            return a == clean
        }
        if busEdit { return validBus(a) }
        if automationEdit { return self == Self(rawValue:a.preset) && Self.automationRequest(a) != nil }
        guard a.preset == rawValue, a.target == "mixer" || (self == .bind && StudioSuite.validName(a.target)) else { return false }
        var c = ActionSpec(); c.preset = rawValue; c.target = a.target
        switch self {
        case .score:
            guard Mix.Score.Kind(rawValue:a.shape) != nil, StudioSuite.integer(a.from,0...28799),
                  StudioSuite.integer(a.to,1...28800), StudioSuite.integer(a.value,36...200),
                  StudioSuite.integer(a.size,24...84), a.x > 0, a.x <= 2,
                  (-1...1).contains(a.y), (0...1).contains(a.moveX) else { return false }
            c.shape = a.shape; c.from = a.from; c.to = a.to; c.value = a.value; c.size = a.size
            c.x = a.x; c.y = a.y; c.moveX = a.moveX
        case .source: break
        case .mixKey,.mixMove,.mixRemove,.mixClear,.bus,.route,.fader,.stretch: return false
        case .voice:
            guard StudioSuite.integer(a.from,0...28799), let v = Mix.Line.Voice(rawValue:a.shape),
                  Mix.Line(voice:v,at:0,text:a.text).valid, StudioSuite.validName(a.text),
                  !a.text.contains("「"), !a.text.contains("」") else { return false }
            c.from = a.from; c.shape = a.shape; c.text = a.text
        case .bind:
            guard let input = Mix.Dial.Input(rawValue:a.shape), (-360...360).contains(a.from),
                  (-360...360).contains(a.to), a.from != a.to, (0.25...3).contains(a.value),
                  (0...0.3).contains(a.x),
                  input == .level ? ((-90 ... -15).contains(a.y) && a.hint.isEmpty) : (0...0.5).contains(a.y),
                  a.hint.isEmpty ? a.switchTo.isEmpty :
                    (Mix.Dial.Button(rawValue:a.hint) != nil && StudioSuite.validName(a.switchTo)) else { return false }
            c.shape = a.shape; c.from = a.from; c.to = a.to; c.value = a.value; c.x = a.x; c.y = a.y
            c.hint = a.hint; c.switchTo = a.switchTo
        }
        return c == a
    }

    func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end:Double,status:String) {
        let bad = (t, "bad " + rawValue)
        guard valid(a), t.isFinite, t >= 0, t <= p.duration, prerequisite(in:p) == nil else { return bad }
        var draft = p, mix = p.audioArrangement ?? Mix()
        let clock = p.frameClock, result: String
        do {
            switch self {
            case .stretch:
                guard let n = Self.number(a.target), mix.clips.indices.contains(n-1) else { return bad }
                let clip = mix.clips[n-1]
                try Mix.stretch(&draft,clipID:clip.id,untilFrame:a.shape == "fit" ? Int(a.to) : nil)
                guard let changed = draft.audioArrangement?.clips[n-1] else { return bad }
                let end = a.shape == "fit" ? "结束于第\(Int(a.to))帧前" : "恢复原速"
                result = "混音片段 \(n) · \(end) · \(clip.playbackFrames) → \(changed.playbackFrames) 采样（48 kHz）" +
                    "\n仅改草稿，源文件、自动化键和已发布主轨不变。保调算法可能改变瞬态，请在混音台试听并应用。"
            case .bus,.route,.fader:
                result = try editBus(a,in:&mix) + "\n只改草稿，须到混音台试听并应用。"
                draft.audioArrangement = mix
            case .mixKey,.mixMove,.mixRemove,.mixClear:
                guard let request = Self.automationRequest(a) else { return bad }
                if request.isBus {
                    guard let bus = mix.bus(slot:request.index+1) else { return bad }
                    try mix.editBus(.update(bus.id,.automate(request.lane,request.edit)))
                    result = "总线 \(bus.slot)「\(bus.name)」· " + request.summary(
                        before:bus.automation,after:mix.bus(id:bus.id)?.automation,clip:nil)
                } else {
                    guard mix.clips.indices.contains(request.index) else { return bad }
                    let clip = mix.clips[request.index]
                    try mix.automate(clipID:clip.id,lane:request.lane,edit:request.edit)
                    result = request.summary(before:clip.automation,after:mix.clips[request.index].automation,clip:clip)
                }
                draft.audioArrangement = mix
            case .source:
                guard let master = p.audio else { return bad }
                mix.clips.append(.init(source:master))
                mix.needsRender = true; draft.audioArrangement = mix
                result = "保留原主音轨，加入混音片段 \(mix.clips.count) · \(master.duration) 秒 · 尚未读文件或发布"
            case .score:
                guard let kind = Mix.Score.Kind(rawValue:a.shape), let count = clock.count(seconds:p.duration),
                      Int(a.from + a.to) <= count else { return bad }
                let start = clock.seconds(Int(a.from))
                // Round the two endpoints, not the duration. Prevents a
                // one-sample gap/overlap between adjacent 1001-clock clips.
                let end = min(p.duration, clock.seconds(Int(a.from + a.to)))
                let frames = Int((end * 48_000).rounded()) - Int((start * 48_000).rounded())
                let score = Mix.Score(kind:kind,bpm:Int(a.value),root:Int(a.size),frames:frames,duck:a.moveX)
                guard score.valid else { return bad }
                mix.clips.append(score.makeClip(start:start,gain:a.x,pan:a.y))
                mix.needsRender = true; draft.audioArrangement = mix
                result = "\(kind.title) · [\(Int(a.from)),\(Int(a.from+a.to))) 帧 · \(score.bpm) BPM · MIDI \(score.root)" +
                    "\n增益 \(a.x) · 声像 \(a.y) · 避让 \(score.duck) · 混音片段 \(mix.clips.count)；请在混音台试听并应用"
            case .voice:
                let start = clock.seconds(Int(a.from))
                guard start < p.duration, let voice = Mix.Line.Voice(rawValue:a.shape) else { return bad }
                let line = Mix.Line(voice:voice,at:start,text:a.text)
                var lines = p.voiceCues ?? []
                guard !lines.contains(where:{ $0.at == start && $0.text == line.text && $0.voice == voice }) else { return bad }
                lines.append(line); draft.voiceCues = lines
                let service = voice == .mimo ? "小米 MiMo" : "系统"
                result = "第 \(Int(a.from)) 帧 · \(service) · 「\(a.text)」\n台词将随工程保存。仅存草稿，未合成或联网。请在混音台逐句确认。"
            case .bind:
                guard let bone = StudioActions.exactBone(a.target,in:p), let input = Mix.Dial.Input(rawValue:a.shape) else { return bad }
                var action: UUID?
                if !a.switchTo.isEmpty {
                    let candidates = p.actionList.filter { $0.name == a.switchTo }
                    guard candidates.count == 1 else { return bad }
                    action = candidates[0].id
                }
                let profile = Mix.Dial(input:input,bone:bone.id,minimum:a.from,maximum:a.to,gain:a.value,
                    smoothing:a.x,threshold:a.y,button:Mix.Dial.Button(rawValue:a.hint),action:action)
                let route = try FacePerformance.boundRoute(profile,in:p)
                if route.source == .microphone { draft.microphoneDial = profile }
                else { draft.controllerDial = profile }
                result = "\(input.title) → \(bone.name) · \(a.from)° 至 \(a.to)° · 灵敏度 \(a.value) · 平滑 \(a.x)s · 阈值 \(a.y)" +
                    (action == nil ? "" : " · \(a.hint) → \(a.switchTo)") +
                    "\n只保存该输入的单人表演映射，覆盖旧设置。不启动设备或录制，先在实时表演中排练。"
            }
            guard draft != p else { return bad }
            try ProjectFile.validate(draft)
        } catch { return bad }
        p = draft
        return (t,result)
    }

    static func previewTime(_ a:ActionSpec,in p:Project) -> Double? {
        if stretch.valid(a), let n = number(a.target), let clips = p.audioArrangement?.clips,
           clips.indices.contains(n-1) { return min(p.duration,clips[n-1].start) }
        if let edit = automationRequest(a), let mix = p.audioArrangement {
            let sample = a.preset == mixMove.rawValue ? a.to : a.from
            if edit.isBus { return min(p.duration,sample/Automation.rate) }
            guard mix.clips.indices.contains(edit.index) else { return nil }
            let c = mix.clips[edit.index]
            return min(p.duration,c.start + c.playbackOffset(sourceSeconds:min(c.length,max(0,sample/Automation.rate - c.trimIn))))
        }
        guard let op = Self(rawValue:a.preset), op == .score || op == .voice, op.valid(a) else { return nil }
        return min(p.duration,p.frameClock.seconds(Int(a.from)))
    }
    static let examples = """
    检查声音设计；加入主音轨（仅已有主音轨且还未入混音时）
    配乐片段 柔音琴 0帧起 48帧 速度84 根音57 增益0.7 声像-0.1 避让0.75
    片段支持柔音琴、弦乐、低频脉冲、雨幕、海潮。试听和发布请到混音台。
    混音片段1 保调伸缩到第45帧；混音片段1 恢复原速（分开发送；结束帧不含，0 起编帧，不动配对原声）
    混音片段1 增益键 0秒 0.2 平滑；混音片段1 增益键 1秒 1 线性；混音片段1 声像键 24000采样 -0.6 保持
    混音片段1 移动增益键 1秒到0.8秒；混音片段1 删除声像键 24000采样；混音片段1 清空增益键
    键按音源起点计时。增益键乘原音量，声像键叠加原声像。单发「检查混音片段1 增益键 第1页」。
    新建混音总线1「对白」；混音片段1 送至总线1；混音总线1 增益 0.8；混音总线1 声像 -0.2
    混音总线1 独奏 开；混音总线1 静音 关；混音总线1 增益键 0秒 0.5 平滑；混音总线1 声像键 1秒 1 保持
    总线键按工程起点计时，也可移动、删除、清空或逐页检查。混音总线1 改名「近景」；混音片段1 直出；删除混音总线1
    信号映射 音量 颌骨 角度0到42 灵敏度1 平滑0.04 阈值-50
    信号映射 左杆横 头 角度-25到25 灵敏度1 平滑0.06 阈值0.1 按键X 动作点头
    台词草稿 系统 12帧「灯亮了。」；台词草稿 小米 48帧「请回头看。」
    草稿随工程保存。合成、云服务和硬件输入需在对应面板单独确认。
    """
    static func matchesVocabulary(_ s:String) -> Bool {
        allCases.contains { s.contains($0.title) || s.contains($0.rawValue) } ||
            ["增益键","声像键","音量键","混音自动化","送至总线","直出主轨","混音片段","恢复原速"].contains(where:s.contains)
    }
    static func command(_ s:String) -> ActionSpec? {
        guard matchesVocabulary(s.filter { !$0.isWhitespace }) else { return nil }
        if let m = StudioPhrases.match(slot + #"(?:保调伸缩(?:到|至)\s*第?\s*([1-9][0-9]{0,4})\s*帧|恢复原速)"#,s) {
            var stretchEdit = ActionSpec()
            stretchEdit.preset = stretch.rawValue; stretchEdit.target = m[1]
            stretchEdit.shape = m[2].isEmpty ? "reset" : "fit"
            stretchEdit.to = Double(m[2]) ?? 0
            return stretch.valid(stretchEdit) ? stretchEdit : nil
        }
        if let action = busCommand(s) { return action }
        if let automation = automationCommand(s) { return automation }
        var a = ActionSpec(); a.target = "mixer"
        let num = #"([+-]?[0-9]{1,5}(?:\.[0-9]{1,6})?)"#
        let name = #"([^/\\;；\n]{1,80}?)"#
        func n(_ t:String) -> Double { Double(t) ?? .nan }
        if s == source.title { a.preset = source.rawValue }
        else if let m = StudioPhrases.match(#"配乐片段\s+(\S+)\s+([0-9]{1,5})帧起\s+([0-9]{1,5})帧\s+速度\s*"# + num +
                    #"\s+根音\s*"# + num + #"\s+增益\s*"# + num + #"\s+声像\s*"# + num + #"\s+避让\s*"# + num,s),
                let kind = Mix.Score.Kind.allCases.first(where:{ $0.title == m[1] || $0.rawValue == m[1] }) {
            a.preset = score.rawValue; a.shape = kind.rawValue; a.from = n(m[2]); a.to = n(m[3])
            a.value = n(m[4]); a.size = n(m[5]); a.x = n(m[6]); a.y = n(m[7]); a.moveX = n(m[8])
        } else if let m = StudioPhrases.match(#"信号映射\s+(\S+)\s+"# + name + #"\s+角度\s*"# + num + "到" + num +
                    #"\s+灵敏度\s*"# + num + #"\s+平滑\s*"# + num + #"\s+阈值\s*"# + num +
                    #"(?:\s+按键\s*(A|B|X|Y|LB|RB)\s+动作\s*"# + name + ")?",s),
                  let kind = Mix.Dial.Input.allCases.first(where:{ $0.title == m[1] || $0.rawValue == m[1] }) {
            a.preset = bind.rawValue; a.shape = kind.rawValue; a.target = m[2]
            a.from = n(m[3]); a.to = n(m[4]); a.value = n(m[5]); a.x = n(m[6]); a.y = n(m[7])
            a.hint = m[8].uppercased(); a.switchTo = m[9]
        } else if let m = StudioPhrases.match(#"台词草稿\s+(系统|小米|MiMo)\s+([0-9]{1,5})帧\s*「([^「」\n]{1,160})」"#,s) {
            a.preset = voice.rawValue; a.shape = m[1] == "系统" ? "system" : "mimo"; a.from = n(m[2]); a.text = m[3]
        } else { return nil }
        return Self(rawValue:a.preset)?.valid(a) == true ? a : nil
    }

    static func inspect(_ p:Project) -> String {
        let mix = p.audioArrangement ?? Mix()
        var out = ["文件声源 \(mix.fileClips.count) · 本机合成 \(mix.clips.count-mix.fileClips.count) · " +
            (mix.isPublished(in:p) ? "已发布" : "未发布") + " · 待配音 \(p.voiceCues?.count ?? 0) 句"]
        for b in mix.busList {
            let members = mix.clips.enumerated().filter { $0.element.busID == b.id }.map { String($0.offset+1) }
            out.append("总线 \(b.slot)「\(b.name)」· 片段 " + (members.isEmpty ? "无" : members.joined(separator:",")) +
                " · 增益 \(b.gain) · 声像 \(b.pan)" + (b.muted ? " · 静音" : "") + (b.solo ? " · 独奏" : ""))
            out.append("工程增益键 \(b.automation?.gain.count ?? 0) · 声像键 \(b.automation?.pan.count ?? 0)")
        }
        if mix.soloing { out.append("独奏中：直出和未独奏总线不发声，静音优先。") }
        for (i,c) in mix.clips.prefix(Mix.maximumClips).enumerated() {
            let type = c.score.map { "\($0.kind.title) \($0.bpm) BPM 根音 \($0.root) 避让 \($0.duck)" } ?? "文件声源"
            out.append("\(i+1). \(type) · \(c.start)s 起 · \(c.length)s · 增益 \(c.gain) · 声像 \(c.pan)" + (c.muted ? " · 静音" : ""))
            if let n = c.stretchedSamples {
                out.append("保调伸缩 · 源 \(c.sourceFrames) → 播放 \(n) 采样（48 kHz） · 结束 \(c.playbackEnd)s")
            }
            if let curve = c.automation {
                out.append("增益键 \(curve.gain.count) · 声像键 \(curve.pan.count) · 源入点 \(c.trimIn)s")
            }
        }
        if mix.clips.contains(where:{ $0.automation != nil }) {
            out.append("完整曲线请单发「检查混音片段1 增益键 第1页」，可换编号、页码和声像键。")
        }
        for dial in [p.microphoneDial,p.controllerDial].compactMap({$0}) {
            let ok = (try? FacePerformance.boundRoute(dial,in:p)) != nil
            out.append("\(dial.input.title) → " + (ok ? StudioDiscovery.label(p.bone(dial.bone)?.name ?? "?") : "目标失效，请重新映射") +
                       " · \(dial.minimum)°…\(dial.maximum)°")
        }
        out.append("未读文件、未合成台词、未调用输入设备。")
        return out.joined(separator:"\n")
    }
    static func read(_ action:ActionSpec,in p:Project,at time:Double) -> String? {
        guard action.shape == "sound_design" else { return nil }
        guard let query = automationQuery(action.target) else { return inspect(p) }
        let mix = p.audioArrangement ?? Mix()
        let list: [Automation.Key], title: String, location: String, base: String
        if query.isBus {
            guard let b = mix.bus(slot:query.index+1) else { return "没有这条混音总线。" }
            list = b.automation?.keys(query.lane) ?? []
            title = "总线 \(b.slot)「\(b.name)」"
            location = "按工程采样 · 片长 \(p.duration)s"
            base = "基准音量 \(b.gain) · 声像 \(b.pan) · " + (b.muted ? "静音 · " : "") + (b.solo ? "独奏 · " : "")
        } else {
            guard mix.clips.indices.contains(query.index) else { return "没有这个混音片段。" }
            let c = mix.clips[query.index]
            list = c.automation?.keys(query.lane) ?? []
            title = "片段 \(query.index+1)"
            location = "源 \(c.sourceEndSample) 采样 · 入点 \(c.trimIn)s · 长度 \(c.length)s · 工程起点 \(c.start)s"
            base = "基准音量 \(c.gain) · 声像 \(c.pan) · " + (c.muted ? "静音 · " : "")
        }
        let pages = max(1,(list.count+15)/16)
        guard query.page <= pages else { return "该曲线只有 \(pages) 页。" }
        let lower = (query.page-1)*16
        var out = ["\(title) · \(query.lane.title) · \(list.count) 键 · 第 \(query.page)/\(pages) 页",
                   location,base + (mix.isPublished(in:p) ? "已发布" : "未发布")]
        for key in list.dropFirst(lower).prefix(16) {
            out.append("\(key.sample) 采样（\(Double(key.sample)/Automation.rate)s）· \(key.value) · \(key.curve.title)")
        }
        return out.joined(separator:"\n")
    }
    static func hints(_ p:Project) -> [String] {
        let mix = p.audioArrangement ?? Mix()
        let source = p.audio == nil ? "none" : mix.containsCurrentMaster(p.audio) ? "represented" : "unstaged"
        var hints = ["mix_master=\(source), clips=\(mix.clips.count)/\(Mix.maximumClips), pending_lines=\(p.voiceCues?.count ?? 0), level_mapping=\(p.microphoneDial != nil), pad_mapping=\(p.controllerDial != nil)"]
        let stretches = mix.clips.enumerated().compactMap { i,c in
            c.stretchedSamples.map { "\(i+1):\(c.sourceFrames)>\($0)" }
        }
        if !stretches.isEmpty { hints.append("mix_stretch slot:source>output(48k)=" + stretches.joined(separator:",")) }
        if !mix.busList.isEmpty {
            let slots = mix.busList.map { String($0.slot) }.joined(separator:",")
            let routes = mix.clips.map { String(mix.bus(id:$0.busID)?.slot ?? 0) }.joined(separator:",")
            hints.append("mix_bus slots=\(slots), direct=0, clip_routes=[\(routes)], solo=\(mix.soloing)")
        }
        for (i,c) in mix.clips.enumerated() where c.score != nil {
            if let s = c.score { hints.append("score_cue clip=\(i+1), kind=\(s.kind.rawValue), bpm=\(s.bpm), root=\(s.root), duck=\(s.duck)") }
            if hints.count >= 5 { break }
        }
        for (i,c) in mix.clips.enumerated() where c.automation != nil && hints.count < 8 {
            hints.append(automationHint(c,index:i))
        }
        return hints
    }
}

extension StudioSound {
    /// This descriptor contains only a slot and typed scalar arguments. The
    /// current clip UUID is resolved on the review's immutable document copy.
    private struct AutomationRequest {
        let index: Int
        let isBus: Bool
        let lane: Automation.Lane
        let edit: Automation.Edit

        func summary(before: Automation?, after: Automation?, clip: Mix.Clip?) -> String {
            let old = before?.keys(lane) ?? []
            let new = after?.keys(lane) ?? []
            func position(_ n: Int) -> String {
                let t = Double(n)/Automation.rate
                guard let clip else { return "工程 \(n) 采样 · \(t) 秒" }
                let suffix = t < clip.trimIn || t >= clip.trimIn + clip.length ? "（裁切区间外的锚点）" : ""
                return "源 \(n) 采样 · \(t) 秒" + suffix
            }
            func existing(_ n: Int) -> String {
                guard let k = old.first(where: { $0.sample == n }) else { return "新建" }
                return "\(k.value) \(k.curve.title)"
            }
            let action: String
            switch edit {
            case .set(let key):
                action = position(key.sample) + " · \(existing(key.sample)) → \(key.value) \(key.curve.title)"
            case let .move(a,b):
                action = "\(position(a)) · \(existing(a)) → \(position(b))"
            case .remove(let n):
                action = "删除 \(position(n)) · \(existing(n))"
            case .clear:
                action = "清空此曲线，含裁切区外的键。另一条曲线保留。"
            }
            return "\(lane.title) · \(old.count) → \(new.count) 键 · \(action)\n只改混音草稿；请到混音台试听并应用。"
        }
    }

    private static func automationRequest(_ a: ActionSpec) -> AutomationRequest? {
        guard let op = Self(rawValue:a.preset), op.automationEdit,
              let index = number(a.target),
              let lane = Automation.Lane(rawValue:a.shape) else { return nil }
        var c = ActionSpec()
        c.preset = a.preset; c.target = a.target; c.shape = a.shape
        let isBus = a.target.hasPrefix("bus")
        let samples = 0...(isBus ? Mix.Bus.endSample : Int(Mix.maximumSourceDuration*Automation.rate))
        guard StudioSuite.integer(a.from,samples) else { return nil }
        let edit: Automation.Edit
        switch op {
        case .mixKey:
            guard lane.range.contains(a.value), let curve = Automation.Curve(rawValue:a.hint) else { return nil }
            c.from = a.from; c.value = a.value; c.hint = a.hint
            edit = .set(.init(sample:Int(a.from),value:a.value,curve:curve))
        case .mixMove:
            guard StudioSuite.integer(a.to,samples), a.from != a.to else { return nil }
            c.from = a.from; c.to = a.to
            edit = .move(from:Int(a.from),to:Int(a.to))
        case .mixRemove:
            c.from = a.from; edit = .remove(Int(a.from))
        case .mixClear:
            edit = .clear
        default: return nil
        }
        guard c == a else { return nil }
        return .init(index:index-1,isBus:isBus,lane:lane,edit:edit)
    }

    private static let slot = #"(?:声音|混音|音频)片段\s*([1-9][0-9]?)\s*"#
    private static let lanePattern = #"(增益|音量|声像)键\s*"#
    private static func automationCommand(_ original:String) -> ActionSpec? {
        let isBus = original.hasPrefix("混音总线")
        if isBus && original.contains("源") { return nil }
        let s = isBus ? "混音片段" + original.dropFirst(4) : original
        let t = #"(?:源)?([0-9]{1,9}(?:\.[0-9]{1,9})?)\s*(秒|采样)\s*"#
        func sample(_ text:String,_ unit:String) -> Double {
            guard let n = Double(text) else { return -1 }
            if unit == "秒" { return n <= Mix.maximumSourceDuration ? (n*Automation.rate).rounded() : -1 }
            return text.contains(".") ? -1 : n
        }
        var a = ActionSpec()
        if let m = StudioPhrases.match(slot + lanePattern + t +
            #"(?:设为|调到|改为)?\s*([+-]?[0-9]{1,5}(?:\.[0-9]{1,8})?)\s*(线性|平滑|保持)?"#,s) {
            a.preset = mixKey.rawValue; a.target = m[1]; a.shape = m[2] == "声像" ? "pan" : "gain"
            a.from = sample(m[3],m[4]); a.value = Double(m[5]) ?? .nan
            a.hint = ["平滑":"smooth","保持":"hold"][m[6]] ?? "linear"
        } else if let m = StudioPhrases.match(slot + "移动" + lanePattern + t + #"(?:到|至)\s*"# + t,s) {
            a.preset = mixMove.rawValue; a.target = m[1]; a.shape = m[2] == "声像" ? "pan" : "gain"
            a.from = sample(m[3],m[4]); a.to = sample(m[5],m[6])
        } else if let m = StudioPhrases.match(slot + "删除" + lanePattern + t,s) {
            a.preset = mixRemove.rawValue; a.target = m[1]; a.shape = m[2] == "声像" ? "pan" : "gain"
            a.from = sample(m[3],m[4])
        } else if let m = StudioPhrases.match(slot + "清空" + lanePattern,s) {
            a.preset = mixClear.rawValue; a.target = m[1]; a.shape = m[2] == "声像" ? "pan" : "gain"
        } else { return nil }
        if isBus { a.target = "bus" + a.target }
        return automationRequest(a) != nil ? a : nil
    }

    static func automationTarget(_ original:String) -> String? {
        let isBus = original.hasPrefix("检查混音总线")
        let text = isBus ? "检查混音片段" + original.dropFirst(6) : original
        guard text.utf8.count <= 160,
              let m = StudioPhrases.match("检查" + slot + lanePattern + #"(?:第\s*([1-9][0-9]{0,2})\s*页)?"#,text)
        else { return nil }
        let lane = m[2] == "声像" ? "pan" : "gain"
        return (isBus ? "bus" : "") + "\(m[1]):\(lane):\(m[3].isEmpty ? "1" : m[3])"
    }

    static func automationQuery(_ target:String) -> (index:Int,isBus:Bool,lane:Automation.Lane,page:Int)? {
        guard let m = StudioPhrases.match(#"((?:bus)?[1-9][0-9]?):(gain|pan):([1-9][0-9]{0,2})"#,target),
              let slot = number(m[1]), let lane = Automation.Lane(rawValue:m[2]),
              let page = Int(m[3]), page <= (Automation.maximumKeys+15)/16 else { return nil }
        return (slot-1,m[1].hasPrefix("bus"),lane,page)
    }

    private static func automationHint(_ clip: Mix.Clip,index: Int) -> String {
        func lane(_ which: Automation.Lane) -> String {
            let list = clip.automation?.keys(which) ?? []
            let preview = list.prefix(3).map { "\($0.sample)=\($0.value):\($0.curve.rawValue)" }.joined(separator:",")
            return "\(which.rawValue)[\(list.count)]:\(preview)" + (list.count > 3 ? "…" : "")
        }
        return "mix_key slot=\(index+1) 48k sourceEnd=\(clip.sourceEndSample) trim=\(clip.trimIn)s length=\(clip.length)s start=\(clip.start)s out48k=\(clip.playbackFrames) " +
            lane(.gain) + " " + lane(.pan)
    }

    /// Keep the relevant slot visible even for a full mixer. Never
    /// include the source name, external reference, filename or voice text.
    static func namedMixHint(_ prompt:String,in p:Project) -> String? {
        if let mix = p.audioArrangement,
           let m = StudioPhrases.match(#"(?s).*?(?:总线|bus)\s*([1-8])(?![0-9]).*"#,prompt),
           let n = Int(m[1]), let b = mix.bus(slot:n) {
            return "mix_bus bus\(n) gain=\(b.gain),pan=\(b.pan),mute=\(b.muted),solo=\(b.solo), projectKeys=\(b.automation?.gain.count ?? 0)/\(b.automation?.pan.count ?? 0)"
        }
        guard let mix = p.audioArrangement, let match = StudioPhrases.match(#"(?s).*?"# + slot + #".*"#,prompt),
              let n = Int(match[1]), mix.clips.indices.contains(n-1) else { return nil }
        return automationHint(mix.clips[n-1],index:n-1)
    }
}

private extension StudioSound {
    /// Resolve only canonical 1-based slots. Names are for display; a secret
    /// filename, an asset path or a supplied UUID never serves as an address.
    static func number(_ target: String) -> Int? {
        let bus = target.hasPrefix("bus")
        let text = bus ? String(target.dropFirst(3)) : target
        guard let n = Int(text), String(n) == text, n > 0,
              n <= (bus ? Mix.Bus.limit : Mix.maximumClips) else { return nil }
        return n
    }

    func validBus(_ a: ActionSpec) -> Bool {
        guard a.preset == rawValue, Self.number(a.target) != nil,
              a.target.hasPrefix("bus") == (self != .route) else { return false }
        var c = ActionSpec()
        c.preset = rawValue; c.target = a.target
        switch self {
        case .bus:
            guard ["create","rename","remove"].contains(a.shape) else { return false }
            if a.shape != "remove" {
                guard Mix.Bus.validName(a.text) else { return false }
                c.text = a.text
            }
            c.shape = a.shape
        case .route:
            guard StudioSuite.integer(a.value,0...Mix.Bus.limit) else { return false }
            c.value = a.value
        case .fader:
            switch a.shape {
            case "gain": guard (0...2).contains(a.value) else { return false }
            case "pan": guard (-1...1).contains(a.value) else { return false }
            case "mute","solo": guard a.value == 0 || a.value == 1 else { return false }
            default: return false
            }
            c.shape = a.shape; c.value = a.value
        default: return false
        }
        return a == c
    }

    func editBus(_ a: ActionSpec, in mix: inout Mix) throws -> String {
        let bad = Mix.Problem.invalidBus
        guard validBus(a), let slot = Self.number(a.target) else { throw bad }
        if self == .route {
            guard mix.clips.indices.contains(slot-1) else { throw Mix.Problem.missing }
            let clip = mix.clips[slot-1], destination = mix.bus(slot:Int(a.value))
            guard a.value == 0 || destination != nil else { throw bad }
            let previous = mix.bus(id:clip.busID)
            func display(_ bus: Mix.Bus?) -> String { bus.map { "总线 \($0.slot)「\($0.name)」" } ?? "直出" }
            try mix.editBus(.route(clip:clip.id,to:destination?.id))
            return "片段 \(slot) · \(display(previous)) → \(display(destination))"
        }
        if self == .bus && a.shape == "create" {
            try mix.editBus(.create(slot:slot,name:a.text))
            return "新建总线 \(slot)「\(a.text)」· 尚无输入"
        }
        guard let b = mix.bus(slot:slot) else { throw bad }
        let count = mix.clips.filter { $0.busID == b.id }.count
        let change: Mix.Bus.Change
        let summary: String
        switch a.shape {
        case "remove":
            change = .remove
            summary = "删除此总线和它的自动化键，\(count) 段转为直出；原片段保留"
        case "rename":
            change = .rename(a.text); summary = "改名为「\(a.text)」"
        case "gain":
            change = .gain(a.value); summary = "增益 \(b.gain) → \(a.value)"
        case "pan":
            change = .pan(a.value); summary = "声像 \(b.pan) → \(a.value)"
        case "mute":
            change = .muted(a.value == 1); summary = a.value == 1 ? "静音（优先于独奏）" : "取消静音"
        case "solo":
            change = .solo(a.value == 1); summary = a.value == 1 ? "独奏（直出和非独奏总线不发声）" : "取消独奏"
        default: throw bad
        }
        try mix.editBus(.update(b.id,change))
        return "总线 \(slot)「\(b.name)」· \(count) 段 · \(summary)"
    }

    static func busCommand(_ s: String) -> ActionSpec? {
        guard s.contains("总线") || s.contains("直出") else { return nil }
        let b = #"混音总线\s*([1-8])\s*"#
        let name = #"「([^「」\n]{1,96})」"#
        var a = ActionSpec()
        if let m = StudioPhrases.match("新建" + b + name,s) {
            a.preset = bus.rawValue; a.target = "bus" + m[1]; a.shape = "create"; a.text = m[2]
        } else if let m = StudioPhrases.match(b + #"改名\s*"# + name,s) {
            a.preset = bus.rawValue; a.target = "bus" + m[1]; a.shape = "rename"; a.text = m[2]
        } else if let m = StudioPhrases.match("删除" + b,s) {
            a.preset = bus.rawValue; a.target = "bus" + m[1]; a.shape = "remove"
        } else if let m = StudioPhrases.match(slot + #"(?:送至总线\s*([1-8])|直出(?:主轨)?)"#,s) {
            a.preset = route.rawValue; a.target = m[1]; a.value = Double(m[2]) ?? 0
        } else if let m = StudioPhrases.match(b + #"(静音|独奏)\s*(开|关)"#,s) {
            a.preset = fader.rawValue; a.target = "bus" + m[1]; a.shape = m[2] == "静音" ? "mute" : "solo"
            a.value = m[3] == "开" ? 1 : 0
        } else if let m = StudioPhrases.match(b + #"(增益|声像)\s*([+-]?[0-9](?:\.[0-9]{1,8})?)"#,s) {
            a.preset = fader.rawValue; a.target = "bus" + m[1]; a.shape = m[2] == "增益" ? "gain" : "pan"
            a.value = Double(m[3]) ?? .nan
        } else { return nil }
        return Self(rawValue:a.preset)?.validBus(a) == true ? a : nil
    }
}
