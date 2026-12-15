import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

/// A local, non-destructive stereo workbench. Playback, the batch renderer
/// and the ordinary MP4 exporter always see the last explicitly published mix.
@MainActor
struct AudioMixerSheet: View {
    typealias Clip = AudioArrangement.Clip
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var selected: UUID?
    @State private var insertion = 0.0
    @State private var importing = false
    @State private var operation: Task<Void, Never>?
    @State private var token = UUID()
    @State private var player: AVAudioPlayer?
    @State private var previewURL: URL?
    @State private var timer: Task<Void, Never>?
    @State private var notice: String?
    @State private var problem: String?
    @State private var newSound: AudioArrangement.Score.Kind = .felt
    @State private var voiceReview: VoiceCueApproval?

    private var arrangement: AudioArrangement? { vm.project.audioArrangement }
    private var clips: [Clip] { arrangement?.clips ?? [] }
    private var duration: Double { vm.project.duration }
    private var maxStart: Double {
        max(0, min(AudioArrangement.maximumSourceDuration, duration - 1 / max(1,vm.project.frameRate)))
    }
    private var current: Clip? { clips.first(where: { $0.id == selected }) ?? clips.first }
    private var needsMaster: Bool {
        !(arrangement ?? AudioArrangement()).containsCurrentMaster(vm.project.audio)
    }
    private var busy: Bool {
        operation != nil || vm.isRecording || vm.speechTask != nil || vm.exportTask != nil ||
        vm.renderQueue.isRunning || vm.filmInstallationInProgress || vm.chatBusy || vm.isPlanning
    }

    var body: some View {
        NavigationStack {
            Form {
                outputSection
                sourceSection.disabled(busy)
                soundDesign.disabled(busy)
                MixerBusSection(mix:arrangement ?? AudioArrangement(),duration:duration,
                    isPlaying:player != nil,
                    audition:{ if player == nil { render(preview:true) } else { stopPreview() } },
                    edit:editBus).disabled(busy)
                if !clips.isEmpty {
                    timeline.disabled(busy)
                    if let current {
                        inspector(current).disabled(busy)
                        MixerStretchEditor(project:vm.project,clip:current,
                            playing:player != nil,
                            audition:{ if player == nil { render(preview:true) } else { stopPreview() } },
                            edit:{ frame in stretch(current,until:frame) })
                            .id(current.id).disabled(busy)
                        MixerAutomationEditor(source:.clip(current), isPlaying:player != nil,
                            canPreview:duration <= AudioMixEngine.maximumDuration,
                            audition:{ if player == nil { render(preview:true) } else { stopPreview() } },
                            onEdit:{ lane,edit in automate(current,lane:lane,edit:edit) })
                            .id(current.id).disabled(busy)
                    }
                }
            }
            .navigationTitle("多轨混音台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(operation == nil ? "完成" : "取消并关闭") { stop(); dismiss() }
                        .accessibilityIdentifier("mixer.close")
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.audio], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls): if let url = urls.first { stage(url) }
                case .failure(let error): problem = error.localizedDescription
                }
            }
            .alert(item:$voiceReview) { approval in
                let line = approval.line
                let details = approval.remote
                    ? "仅将下列台词发送至小米 MiMo，使用音色「\(approval.preset)」，可能产生 API 费用。超出片尾不会写入，仍可能计费。"
                    : "使用系统语音合成本句。不会调用小米 MiMo。"
                return Alert(title:Text(approval.remote ? "确认发送到小米？" : "确认系统合成？"),
                    message:Text(details + "\n\n「" + line.text + "」\n起点 " + String(format:"%.3f",line.at) + " 秒"),
                    primaryButton:.default(Text(approval.remote ? "发送并合成" : "本机合成")) { performVoice(approval) },
                    secondaryButton:.cancel())
            }
            .alert("混音台", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("好", role: .cancel) { problem = nil }
            } message: { Text(problem ?? "") }
        }
        .onAppear { insertion = min(maxStart, max(0, vm.currentTime)); vm.pause() }
        .onDisappear { stop() }
        .onChange(of: phase) { _, state in if state != .active { voiceReview = nil }; if state == .background { stop() } }
        .onChange(of: vm.documentEpoch) { _, _ in stop(); dismiss() }
    }

    private var outputSection: some View {
        Section {
            if operation != nil {
                HStack {
                    ProgressView()
                    Text("正在处理音频…")
                    Spacer()
                    Button("取消") { stop() }
                }
            } else {
                if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
                if !clips.isEmpty {
                    let published = arrangement?.isPublished(in: vm.project) == true
                    Label(published ? "已应用到工程音轨" : "有尚未应用的混音编辑",
                          systemImage: published ? "checkmark.circle.fill" : "clock")
                        .font(.subheadline).accessibilityIdentifier("mixer.status")
                    Button {
                        if player == nil { render(preview: true) } else { stopPreview() }
                    } label: {
                        Label(player == nil ? "试听混音" : "停止试听", systemImage: player == nil ? "play.circle" : "stop.circle")
                    }
                    .disabled(busy || duration > AudioMixEngine.maximumDuration)
                    .accessibilityIdentifier("mixer.preview")
                    Button { render(preview: false) } label: {
                        Label("应用混音到工程", systemImage: "waveform.badge.plus")
                    }
                    .disabled(busy || needsMaster || duration > AudioMixEngine.maximumDuration)
                    .accessibilityIdentifier("mixer.publish")
                }
                if duration > AudioMixEngine.maximumDuration { Text("仅能混音最长 120 秒的工程。").foregroundStyle(.orange) }
            }
        } header: {
            Text("48 kHz · 双声道 · 峰值保护")
        } footer: {
            Text("片段编辑自动保存；试听不改变主音轨。应用后播放、MP4 与批量渲染使用新混音，可撤销。源文件随工程包保留，口型关键帧不变。")
        }
    }

    private var sourceSection: some View {
        Section {
            if needsMaster {
                Button { stage(nil) } label: { Label("加入当前音轨", systemImage: "plus.circle") }
                    .accessibilityIdentifier("mixer.master")
                Text("应用前请保留当前音轨。若只想保留原件，可在下方将它静音。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if maxStart > 0 {
                HStack {
                    Text("插入点")
                    Slider(value: $insertion, in: 0...maxStart)
                    Text("\(insertion, specifier: "%.2f") s").monospacedDigit().font(.caption)
                }
            }
            Button { importing = true } label: { Label("从文件添加片段", systemImage: "plus.rectangle.on.folder") }
                .disabled(clips.count >= AudioArrangement.maximumClips)
                .accessibilityIdentifier("mixer.import")
        } footer: {
            Text("首次添加将保留现有工程音轨。最多 \(AudioArrangement.maximumClips) 段，单/双声道，源文件合计 128 MiB。")
        }
    }

    @ViewBuilder private var soundDesign: some View {
        Section {
            Picker("音色",selection:$newSound) {
                ForEach(AudioArrangement.Score.Kind.allCases,id:\.self) { item in
                    Text(item.title).tag(item)
                }
            }
            Button("在插入点添加本机合成片段") {
                var mix = arrangement ?? AudioArrangement()
                let frames = Int((duration*48_000).rounded()) - Int((insertion*48_000).rounded())
                let score = AudioArrangement.Score(kind:newSound,bpm:84,root:57,frames:frames,duck:0.7)
                guard score.valid else { problem = "请将插入点设在距片尾至少 0.01 秒的位置。"; return }
                let clip = score.makeClip(start:insertion,gain:0.65,pan:0)
                mix.clips.append(clip); mix.needsRender = true
                do { try replace(mix,label:"添加本机配乐"); selected = clip.id }
                catch { problem = error.localizedDescription }
            }
            .disabled(needsMaster || duration > 120 || clips.count >= AudioArrangement.maximumClips)
            .accessibilityIdentifier("mixer.addScore")
        } header: { Text("本机原创音色") } footer: {
            Text("片段从插入点持续至片尾，可裁剪。先加入已有主音轨。避让信号来自所有可听文件片段，不会互相压低合成音色。")
        }
        if let pending = vm.project.voiceCues, !pending.isEmpty {
            Section {
                ForEach(pending) { line in
                    VStack(alignment:.leading,spacing:8) {
                        Text(line.voice == .system ? "系统合成" : "小米 MiMo · 需另行确认").bold().font(.subheadline)
                        Text(line.text)
                        Text("起点 \(line.at,specifier:"%.3f") s").font(.caption).monospacedDigit()
                        HStack {
                            Button("确认台词…") { requestVoice(line) }
                                .disabled(needsMaster || duration > 120 || clips.count >= AudioArrangement.maximumClips || line.at >= duration)
                                .accessibilityIdentifier("mixer.approveLine")
                            Spacer()
                            Button("移至插入点") { reviseLine(line,remove:false) }
                            Button("移除",role:.destructive) { reviseLine(line,remove:true) }
                        }.buttonStyle(.borderless).font(.footnote)
                    }
                }
            } header: { Text("台词草稿 · \(pending.count)") } footer: {
                Text("逐句确认后才合成，成功后变成独立片段，不会改写原主音轨或口型。台词草稿会随工程保存。")
            }
        }
    }

    @ViewBuilder private func synthControls(_ clip: Clip) -> some View {
        if let score = clip.score {
            Picker("音色",selection:Binding(get:{ score.kind },set:{ kind in
                update(clip.id) { c in c.score?.kind = kind; c.source.displayName = "本机合成 · " + kind.title }
            })) {
                ForEach(AudioArrangement.Score.Kind.allCases,id:\.self) { item in Text(item.title).tag(item) }
            }
            Stepper("速度 \(score.bpm) BPM",value:Binding(get:{ score.bpm },set:{ n in
                update(clip.id) { $0.score?.bpm = n }
            }),in:36...200)
            Stepper("根音 MIDI \(score.root)",value:Binding(get:{ score.root },set:{ n in
                update(clip.id) { $0.score?.root = n }
            }),in:24...84)
            Text("避让文件片段 \(Int((100*score.duck).rounded()))%").font(.footnote)
            Slider(value:Binding(get:{ score.duck },set:{ v in update(clip.id) { $0.score?.duck = v } }),in:0...1)
                .accessibilityLabel("避让文件片段")
        }
    }

    private func reviseLine(_ line:AudioArrangement.Line,remove:Bool) {
        guard !busy, var lines = vm.project.voiceCues, let i = lines.firstIndex(of:line) else { return }
        if remove { lines.remove(at:i) }
        else {
            lines[i].at = insertion
            guard lines[i].valid else { problem = "台词起点须早于第 120 秒。"; return }
        }
        vm.mutate(label:remove ? "移除台词草稿" : "移动台词草稿",coalesce:0) { $0.voiceCues = lines.isEmpty ? nil : lines }
    }

    private func requestVoice(_ line:AudioArrangement.Line) {
        guard !busy, phase == .active else { return }
        let request = VoiceCueApproval(line:line,epoch:vm.documentEpoch,revision:vm.revision,
                                       configuration:vm.miMoConfigurationVersion,preset:vm.miMoVoice)
        do {
            try verify(request)
            voiceReview = request
        } catch { problem = error.localizedDescription }
    }

    private func verify(_ approval:VoiceCueApproval) throws {
        guard phase == .active else { throw CancellationError() }
        try approval.check(vm.project,epoch:vm.documentEpoch,revision:vm.revision,
                           configuration:vm.miMoConfigurationVersion,voice:vm.miMoVoice)
        if approval.remote, vm.miMoAPIKey.isEmpty { throw VoiceCueApproval.Failure.credentials }
    }

    private func performVoice(_ approval:VoiceCueApproval) {
        voiceReview = nil
        guard !busy else { return }
        run { check in
            try check(); try verify(approval)
            let key = approval.remote ? vm.miMoAPIKey : ""
            let file = try await approval.prepare(duration:duration,system:{ text,rate in
                try await AppModel.renderSpeech(text,style:"",sampleRate:rate)
            },remoteSynthesis:{ text,rate in
                try await AppModel.renderMiMoSpeech(text:text,apiKey:key,voice:approval.preset,sampleRate:rate)
            })
            defer { try? FileManager.default.removeItem(at:file) }
            try check(); try verify(approval)
            let result = try await AudioMixFiles.stage(selected:file,master:vm.project.audio,previous:arrangement,start:approval.line.at)
            var committed = false
            defer { if !committed, let copied = result.copied { try? FileManager.default.removeItem(at:copied) } }
            try check(); try verify(approval)
            let project = try approval.installing(result.arrangement,in:vm.project)
            vm.mutate(label:"加入合成台词",coalesce:0) { $0 = project }
            committed = true
            selected = result.arrangement.clips.last?.id
            notice = "已加入台词片段。请试听后应用混音。"
        }
    }

    private var timeline: some View {
        Section {
            HStack {
                Text("0 s")
                Spacer()
                Text("\(duration, specifier: "%.2f") s")
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            ForEach(Array(clips.enumerated()), id: \.element.id) { i, clip in
                Button { selected = clip.id } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Image(systemName: clip.muted ? "speaker.slash" : "waveform")
                            Text("\(i + 1). \(clip.source.displayName)").lineLimit(1)
                            if let curve = clip.automation {
                                Label("\(curve.gain.count + curve.pan.count)",systemImage:"point.topleft.down.to.point.bottomright.curvepath")
                                    .font(.caption).accessibilityLabel("自动化键 \(curve.gain.count + curve.pan.count)")
                            }
                            Spacer()
                            Text("\(clip.start, specifier: "%.2f") s").font(.caption.monospacedDigit())
                        }
                        if let mix = arrangement, !mix.busList.isEmpty {
                            let b = mix.bus(id:clip.busID)
                            let silent = clip.muted || clip.gain == 0 || b?.muted == true ||
                                b?.gain == 0 || (mix.soloing && b?.solo != true)
                            let route = b.map { "总线 \($0.slot) · \($0.name)" } ?? "直出"
                            Text(route + (silent ? " · 不发声" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        GeometryReader { box in
                            let a = min(1, clip.start / duration)
                            let b = min(1, clip.playbackEnd / duration)
                            ZStack(alignment: .leading) {
                                Capsule().fill(.secondary.opacity(0.16))
                                if b > a {
                                    Capsule().fill(clip.muted ? Color.gray : Color.accentColor)
                                        .frame(width: box.size.width * CGFloat(b - a))
                                        .offset(x: box.size.width * CGFloat(a))
                                }
                            }
                        }.frame(height: current?.id == clip.id ? 12 : 6)
                    }
                    .foregroundStyle(current?.id == clip.id ? Color.accentColor : Color.primary)
                }
                .accessibilityIdentifier("mixer.clip.\(i)")
            }
        } header: { Text("声音时间线 · 点按片段编辑") }
    }

    private func value(_ clip: Clip, _ key: WritableKeyPath<Clip, Double>) -> Binding<Double> {
        Binding(get: { clips.first(where: { $0.id == clip.id })?[keyPath: key] ?? clip[keyPath: key] },
                set: { number in update(clip.id) { $0[keyPath: key] = number } })
    }

    private func meter(_ title: String, _ clip: Clip, _ key: WritableKeyPath<Clip, Double>,
                       _ interval: ClosedRange<Double>, _ id: String) -> some View {
        let binding = value(clip, key)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text("\(binding.wrappedValue, specifier: "%.3f")").monospacedDigit().foregroundStyle(.secondary)
            }.font(.footnote)
            if interval.upperBound > interval.lowerBound {
                Slider(value: binding, in: interval).accessibilityIdentifier("mixer." + id)
            }
        }
    }

    private func inspector(_ clip: Clip) -> some View {
        let step = min(0.01, clip.source.duration)
        let pairedPitch = vm.project.layers.contains { layer in
            guard let cut = layer.stageLane?.playback?.window else { return false }
            return cut.sound == clip.id && cut.pitchFrames != nil
        }
        return Section {
            synthControls(clip)
            if let mix = arrangement, !mix.busList.isEmpty {
                Picker("输出",selection:Binding<Int>(
                    get:{ mix.bus(id:clip.busID)?.slot ?? 0 },
                    set:{ slot in
                        guard slot == 0 || mix.bus(slot:slot) != nil else { return }
                        _ = editBus(.route(clip:clip.id,to:mix.bus(slot:slot)?.id),"片段路由",0)
                    })) {
                    Text("直出主轨").tag(0)
                    ForEach(mix.busList) { bus in Text("\(bus.slot) · \(bus.name)").tag(bus.slot) }
                }.pickerStyle(.menu).accessibilityIdentifier("mixer.route")
            }
            Toggle("静音", isOn: Binding(get: { clip.muted }, set: { enabled in update(clip.id) { $0.muted = enabled } }))
                .accessibilityIdentifier("mixer.mute")
            meter("时间线起点（秒）", clip, \.start, 0...maxStart, "start")
                .disabled(pairedPitch)
            HStack {
                Button("起点对齐插入点") { update(clip.id) { $0.start = insertion } }
                Spacer()
                Button("复位到 0") { update(clip.id) { $0.start = 0 } }
            }.buttonStyle(.borderless).font(.footnote).disabled(pairedPitch)
            meter("音量倍率", clip, \.gain, 0...2, "gain")
            meter("声像 · 左 −1 / 右 +1", clip, \.pan, -1...1, "pan")
            if clip.envelope != nil {
                Text("保留原片段的淡入淡出曲线。若调整源入点、长度或淡入淡出，将按本段重新计算。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            meter("源入点（秒）", clip, \.trimIn, 0...max(0, clip.source.duration - step), "trim")
                .disabled(pairedPitch || clip.stretchedSamples != nil)
            let available = max(1.0 / 48_000, clip.source.duration - clip.trimIn)
            meter("截取长度（秒）", clip, \.length, min(step, available)...available, "length")
                .disabled(pairedPitch || clip.stretchedSamples != nil)
            if pairedPitch {
                Text("此原声随画面保调变速。在「电影片段」同步重剪，或在时间块中移动音画。")
                    .font(.caption).foregroundStyle(.secondary)
            } else if clip.stretchedSamples != nil {
                Text("先恢复原速再裁剪。淡入淡出按原音源秒数设定，随时长一起伸缩。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            meter("淡入（秒）", clip, \.fadeIn, 0...clip.length, "fadeIn")
            meter("淡出（秒）", clip, \.fadeOut, 0...clip.length, "fadeOut")
            if clip.playbackEnd > duration + 0.5 / 48_000 {
                Text("超出片尾的部分仅在混音时截断，不会裁剪原文件。").font(.caption).foregroundStyle(.secondary)
            }
            Button("复制到插入点") { duplicate(clip) }
                .disabled(clips.count >= AudioArrangement.maximumClips)
                .accessibilityIdentifier("mixer.duplicate")
            Button("移除片段", role: .destructive) { remove(clip) }.accessibilityIdentifier("mixer.remove")
        } header: { Text(clip.source.displayName) }
    }

    private func replace(_ mix: AudioArrangement, label: String, coalesce: Double = 0) throws {
        try mix.validate()
        stopPreview()
        notice = nil
        vm.mutate(label: label, coalesce: coalesce) { StageLanes.installMix(mix, in: &$0) }
    }

    private func editBus(_ edit:AudioArrangement.BusEdit, _ label:String, _ coalesce:Double) -> Bool {
        guard !busy else { return false }
        var mix = arrangement ?? AudioArrangement()
        do {
            try mix.editBus(edit)
            try replace(mix,label:label,coalesce:coalesce)
            return true
        } catch AudioArrangement.Problem.changed { return false }
        catch { problem = error.localizedDescription; return false }
    }

    private func automate(_ clip:Clip, lane:AudioArrangement.Automation.Lane, edit:AudioArrangement.Automation.Edit) {
        guard !busy, var mix = arrangement, current == clip else {
            problem = AudioArrangement.Problem.changed.localizedDescription; return
        }
        do {
            try mix.automate(clipID:clip.id,lane:lane,edit:edit)
            try replace(mix,label:"编辑混音自动化")
            notice = "已更新\(lane.title)，试听后再应用到工程。"
        } catch { problem = error.localizedDescription }
    }

    private func stretch(_ clip:Clip, until frame:Int?) {
        guard !busy, current == clip else {
            problem = AudioArrangement.Problem.changed.localizedDescription; return
        }
        do {
            var p = vm.project
            try AudioArrangement.stretch(&p,clipID:clip.id,untilFrame:frame)
            guard let next = p.audioArrangement else { throw AudioArrangement.Problem.missing }
            try replace(next,label:frame == nil ? "恢复音源原速" : "保调伸缩")
            notice = "已更新混音草稿，试听后再应用。"
        } catch { problem = error.localizedDescription }
    }

    private func update(_ id: UUID, change: (inout Clip) -> Void) {
        guard !busy, var mix = arrangement, let i = mix.clips.firstIndex(where: { $0.id == id }) else { return }
        var c = mix.clips[i]
        change(&c)
        if c.stretchedSamples == nil { c.length = min(c.length, c.source.duration - c.trimIn) }
        c.fadeIn = min(c.fadeIn, c.length)
        c.fadeOut = min(c.fadeOut, c.length)
        guard c != mix.clips[i] else { return }
        mix.clips[i] = c
        mix.needsRender = true
        do { try replace(mix, label: "编辑声音片段", coalesce: 0.5) }
        catch { problem = error.localizedDescription }
    }

    private func duplicate(_ clip: Clip) {
        guard !busy, var mix = arrangement else { return }
        var copy = clip
        copy.id = UUID()
        copy.start = insertion
        mix.clips.append(copy)
        mix.needsRender = true
        do { try replace(mix, label: "复制声音片段"); selected = copy.id }
        catch { problem = error.localizedDescription }
    }

    private func remove(_ clip: Clip) {
        guard !busy, var mix = arrangement else { return }
        mix.clips.removeAll { $0.id == clip.id }
        mix.needsRender = true
        do { try replace(mix, label: "移除声音片段"); selected = nil }
        catch { problem = error.localizedDescription }
    }

    private func stopPreview() {
        timer?.cancel()
        timer = nil
        player?.stop()
        player = nil
        if let previewURL { try? FileManager.default.removeItem(at: previewURL) }
        previewURL = nil
    }
    private func stop() {
        token = UUID()
        operation?.cancel()
        operation = nil
        stopPreview()
    }

    private func run(_ body: @escaping @MainActor (@MainActor () throws -> Void) async throws -> Void) {
        guard !busy else { return }
        stopPreview()
        notice = nil
        vm.pause()
        let key = UUID(), epoch = vm.documentEpoch, revision = vm.revision
        let request = vm.audioRequestID, audio = vm.project.audio
        token = key
        operation = Task { @MainActor in
            defer { if token == key { operation = nil } }
            do {
                try await body {
                    try Task.checkCancellation()
                    guard token == key, vm.documentEpoch == epoch, vm.revision == revision,
                          vm.audioRequestID == request, vm.project.audio == audio,
                          !vm.isRecording, vm.speechTask == nil else { throw AudioArrangement.Problem.changed }
                }
            } catch is CancellationError { }
            catch { if token == key && !Task.isCancelled { problem = error.localizedDescription } }
        }
    }

    private func stage(_ url: URL?) {
        let previous = arrangement, master = vm.project.audio, start = insertion
        run { check in
            let result = try await AudioMixFiles.stage(selected: url, master: master, previous: previous, start: start)
            var committed = false
            defer { if !committed, let file = result.copied { try? FileManager.default.removeItem(at: file) } }
            try check()
            try replace(result.arrangement, label: "添加声音片段")
            committed = true
            selected = result.arrangement.clips.last?.id
        }
    }

    private func render(preview: Bool) {
        guard let mix = arrangement else { return }
        let length = duration
        run { check in
            let result = try await AudioMixFiles.render(mix, duration: length, preview: preview)
            var committed = false
            defer { if !committed { try? FileManager.default.removeItem(at: result.url) } }
            try check()
            if preview {
                let playback = try AVAudioPlayer(contentsOf: result.url)
                guard playback.play() else { throw AudioArrangement.Problem.decoding }
                player = playback
                previewURL = result.url
                timer = Task { @MainActor in
                    do { try await Task.sleep(nanoseconds: UInt64(length * 1_000_000_000)) } catch { return }
                    if previewURL == result.url { stopPreview() }
                }
            } else {
                var candidate = vm.project
                try AudioMixEngine.publish(result.track, mix: mix, to: &candidate)
                vm.audioRequestID = UUID()
                vm.mutate(label: "应用混音", coalesce: 0) { p in
                    p.audio = candidate.audio
                    p.audioArrangement = candidate.audioArrangement
                }
                vm.attachAudioPlayer()
                notice = result.peakScale < 1 ? "已应用立体声混音，并整体降低峰值以防削波。" : "已应用立体声混音。"
            }
            committed = true
        }
    }
}

/// All controls before “写入草稿” are private to the sheet. Derive the
/// preview from the same typed operation as chat, including paired stem checks.
@MainActor
private struct MixerStretchEditor: View {
    let project: Project
    let clip: AudioArrangement.Clip
    let playing: Bool
    let audition: () -> Void
    let edit: (Int?) -> Void
    @State private var expanded = false
    @State private var entry = ""
    @FocusState private var typing: Bool

    private var paired: Bool {
        project.layers.contains { $0.stageLane?.playback?.window?.sound == clip.id }
    }
    private var last: Int { max(1,project.frameClock.count(seconds:project.duration) ?? 0) }
    private var frame: Int? {
        guard let n = Int(entry), (1...last).contains(n) else { return nil }
        return n
    }
    private func resetEntry() {
        let current = Int((clip.playbackEnd * project.frameRate).rounded())
        entry = String(min(last,max(1,current)))
    }
    private var proposal: AudioArrangement.Clip? {
        guard let frame else { return nil }
        var draft = project
        do {
            try AudioArrangement.stretch(&draft,clipID:clip.id,untilFrame:frame)
            return draft.audioArrangement?.clips.first { $0.id == clip.id }
        } catch { return nil }
    }

    var body: some View {
        Section {
            DisclosureGroup(isExpanded:$expanded) {
                if paired {
                    Text("画面与原声已配对，不能单独伸缩。请在电影片段中同步重剪。")
                } else {
                    Text("原长 \(clip.length,specifier:"%.3f") 秒 · 播放 \(clip.playbackLength,specifier:"%.3f") 秒")
                        .font(.footnote.monospacedDigit())
                    HStack {
                        TextField("结束帧（不含）",text:$entry)
                            .keyboardType(.numberPad).focused($typing).textFieldStyle(.roundedBorder)
                            .accessibilityIdentifier("mixer.stretch.end")
                        Stepper("逐帧调整",value:Binding(get:{ frame ?? 1 },set:{ entry = String($0) }),in:1...last)
                            .labelsHidden()
                    }
                    Text("工程第 \(entry) 帧前结束 · 0 起编帧 · 上限 \(last)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    if let next = proposal {
                        Text("新时长 \(next.playbackLength,specifier:"%.6f") 秒 · \(next.playbackFrames) 采样")
                            .font(.footnote.monospacedDigit())
                        Button("写入草稿") { typing = false; edit(frame) }
                            .buttonStyle(.borderedProminent).accessibilityIdentifier("mixer.stretch.apply")
                    } else {
                        Text("请输入与当前不同、符合下方时长限制的结束帧。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("恢复原速") { typing = false; edit(nil) }
                            .disabled(clip.stretchedSamples == nil)
                            .accessibilityIdentifier("mixer.stretch.reset")
                        Spacer()
                        Button(playing ? "停止试听" : "试听当前草稿",action:audition)
                            .disabled(project.duration > AudioMixEngine.maximumDuration)
                            .accessibilityIdentifier("mixer.stretch.preview")
                    }.buttonStyle(.borderless)
                }
            } label: {
                Label(clip.stretchedSamples == nil ? "保调伸缩" : "保调伸缩 · 已启用",systemImage:"waveform")
            }.accessibilityIdentifier("mixer.stretch")
        } footer: {
            if expanded && !paired {
                Text("源片段 0.08–60 秒，新时长至少 0.08 秒、原长的 0.5–2 倍，工程最长 120 秒。离线保调可能改变鼓点或辅音。源文件不变，试听后手动应用混音。")
            }
        }
        .onAppear { resetEntry() }
        .onChange(of:clip.playbackEnd) { _,_ in resetEntry() }
        .onChange(of:project.frameClock) { _,_ in resetEntry() }
    }
}

/// Submix and the selected clip share the same UUID-bound transactions as
/// chat planning. The bus fader never overwrites individual clip levels.
@MainActor
private struct MixerBusSection: View {
    typealias Mix = AudioArrangement
    typealias Bus = Mix.Bus
    let mix: Mix
    let duration: Double
    let isPlaying: Bool
    let audition: () -> Void
    let edit: (Mix.BusEdit, String, Double) -> Bool
    @State private var selection = 1
    @State private var name = ""
    @State private var expanded = false
    @State private var pendingRemoval: Bus?

    private var current: Bus? { mix.bus(slot:selection) ?? mix.busList.first }
    private var trimmed: String { name.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var available: Bool {
        Bus.validName(trimmed) && !mix.busList.contains { $0.name.lowercased() == trimmed.lowercased() }
    }

    var body: some View {
        Section {
            DisclosureGroup(isExpanded:$expanded) {
                HStack {
                    TextField("总线名称",text:$name)
                        .textFieldStyle(.roundedBorder).accessibilityIdentifier("mixer.bus.name")
                    Button("新建") {
                        if let slot = mix.freeBusSlot,
                           edit(.create(slot:slot,name:trimmed),"新建混音总线",0) {
                            selection = slot; name = ""
                        }
                    }.disabled(!available || mix.freeBusSlot == nil)
                        .accessibilityIdentifier("mixer.bus.create")
                    if let bus = current {
                        Button("改名") {
                            if edit(.update(bus.id,.rename(trimmed)),"总线改名",0) { name = "" }
                        }.disabled(!available).accessibilityIdentifier("mixer.bus.rename")
                    }
                }.buttonStyle(.borderless)
                if let bus = current { controls(bus) }
            } label: {
                Label("混音总线 · \(mix.busList.count)/\(Bus.limit)",systemImage:"slider.horizontal.3")
            }.accessibilityIdentifier("mixer.buses")
            if mix.soloing {
                Text("独奏中：试听和应用都只输出独奏总线，直出片段不发声。静音优先。")
                    .font(.footnote).foregroundStyle(.orange).accessibilityIdentifier("mixer.bus.warning")
            }
        } footer: {
            if expanded {
                Text("给总线命名后新建，再在各片段的「输出」中选择。每个片段只输出一次。可同时独奏多条总线。")
            }
        }
        if expanded, let bus = current {
            MixerAutomationEditor(source:.bus(bus,duration),isPlaying:isPlaying,
                canPreview:!mix.clips.isEmpty && duration <= AudioMixEngine.maximumDuration,
                audition:audition,onEdit:{ lane,key in
                    _ = edit(.update(bus.id,.automate(lane,key)),"编辑总线自动化",0)
                })
                .id(bus.id)
        }
    }

    @ViewBuilder private func controls(_ bus: Bus) -> some View {
        let slots = mix.clips.enumerated().filter { $0.element.busID == bus.id }.map { String($0.offset + 1) }
        Picker("编辑总线",selection:Binding(get:{ bus.slot },set:{ selection = $0; name = "" })) {
            ForEach(mix.busList) { b in Text("\(b.slot) · \(b.name)").tag(b.slot) }
        }.pickerStyle(.menu).accessibilityIdentifier("mixer.bus.selection")
        Text(slots.isEmpty ? "尚未接入片段" : "接入片段 " + slots.joined(separator:"、"))
            .font(.footnote).foregroundStyle(.secondary)
            .accessibilityIdentifier("mixer.bus.members")
        Toggle("静音",isOn:Binding(get:{ bus.muted },set:{ enabled in
            _ = edit(.update(bus.id,.muted(enabled)),"总线静音",0)
        })).accessibilityIdentifier("mixer.bus.mute")
        Toggle("独奏",isOn:Binding(get:{ bus.solo },set:{ enabled in
            _ = edit(.update(bus.id,.solo(enabled)),"总线独奏",0)
        })).accessibilityIdentifier("mixer.bus.solo")
        fader(bus,gain:true)
        fader(bus,gain:false)
        Button("删除总线…",role:.destructive) { pendingRemoval = bus }
            .accessibilityIdentifier("mixer.bus.remove")
            .confirmationDialog("删除总线「\(bus.name)」？",isPresented:Binding(
                get:{ pendingRemoval == bus },set:{ if !$0 { pendingRemoval = nil } }),
                titleVisibility:.visible) {
                Button("删除总线并让片段直出",role:.destructive) {
                    _ = edit(.update(bus.id,.remove),"删除混音总线",0)
                }
                Button("取消",role:.cancel) {}
            } message: {
                Text("此总线的自动化键也会删除。保留片段和已应用的主音轨。")
            }
    }

    private func fader(_ bus:Bus,gain:Bool) -> some View {
        let title = gain ? "总线增益" : "总线声像"
        let binding = Binding<Double>(get:{ gain ? bus.gain : bus.pan },set:{ value in
            let change: Bus.Change = gain ? .gain(value) : .pan(value)
            _ = edit(.update(bus.id,change),"\(title) \(bus.slot)",0.4)
        })
        return VStack(alignment:.leading,spacing:3) {
            HStack {
                Text(title); Spacer()
                Text("\(binding.wrappedValue,specifier:"%.3f")").monospacedDigit()
            }.font(.footnote)
            Slider(value:binding,in:gain ? 0...2 : -1...1,step:0.001)
                .accessibilityLabel(title)
                .accessibilityIdentifier(gain ? "mixer.bus.gain" : "mixer.bus.pan")
        }
    }
}

/// Scrubbing and changing controls are local until a key operation is
/// explicitly chosen. Source clock navigation remains available outside trims.
@MainActor
private struct MixerAutomationEditor: View {
    typealias Automation = AudioArrangement.Automation
    enum Source {
        case clip(AudioArrangement.Clip)
        case bus(AudioArrangement.Bus,Double)
    }
    let source: Source
    private var clip: AudioArrangement.Clip? {
        if case let .clip(c) = source { return c }; return nil
    }
    private var automation: Automation? {
        switch source {
        case let .clip(c): return c.automation
        case let .bus(b,_): return b.automation
        }
    }
    private var isBus: Bool { clip == nil }
    private var prefix: String { isBus ? "mixer.bus.curve" : "mixer.curve" }
    private var sampleLabel: String { isBus ? "工程" : "源" }
    private var title: String { isBus ? "总线" : "片段" }
    let isPlaying: Bool
    let canPreview: Bool
    let audition: () -> Void
    let onEdit: (Automation.Lane, Automation.Edit) -> Void
    @State private var expanded = false
    @State private var lane: Automation.Lane = .gain
    @State private var sample = 0
    @State private var entry = "0"
    @State private var level = 1.0
    @State private var curve: Automation.Curve = .linear
    @State private var moving: Int?
    @State private var confirmClear = false
    @State private var page = 0
    @FocusState private var entering: Bool
    private var keys: [Automation.Key] { automation?.keys(lane) ?? [] }
    private var selected: Automation.Key? { keys.first(where:{ $0.sample == sample }) }
    private var last: Int {
        if let clip { return clip.sourceEndSample }
        return max(outPoint,automation?.gain.last?.sample ?? 0,automation?.pan.last?.sample ?? 0)
    }
    private var inPoint: Int { Int(((clip?.trimIn ?? 0) * Automation.rate).rounded()) }
    private var outPoint: Int {
        switch source {
        case let .clip(c): return min(c.sourceEndSample,inPoint + Int((c.length * Automation.rate).rounded()))
        case let .bus(_,d): return min(AudioArrangement.Bus.endSample,Int((d * Automation.rate).rounded()))
        }
    }
    private var pageCount: Int { max(1,(keys.count+5)/6) }
    private var key: Automation.Key { .init(sample:sample,value:level,curve:curve) }

    var body: some View {
        Section {
            DisclosureGroup(isExpanded:$expanded) {
                Picker("曲线",selection:$lane) {
                    ForEach(Automation.Lane.allCases,id:\.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).disabled(moving != nil)
                graph
                position
                controls
                if !keys.isEmpty { keyList }
                Button(action:audition) {
                    Label(isPlaying ? "停止试听" : "试听混音草稿",systemImage:isPlaying ? "stop.circle" : "play.circle")
                }.disabled(!canPreview).accessibilityIdentifier(prefix + ".preview")
            } label: {
                Label("自动化 · \(automation?.gain.count ?? 0) 增益 / \(automation?.pan.count ?? 0) 声像",
                      systemImage:"slider.horizontal.3")
            }
            .accessibilityIdentifier(prefix)
        } header: { Text("\(title)自动化 · 48 kHz") } footer: {
            if expanded {
                Text(isBus
                    ? "按工程起点计时，不随单个片段移动。高亮区为工程范围。增益乘总线音量，声像与总线声像相加并限于 ±1。键间按前一键过渡，首尾保持。"
                    : "高亮区为源截取范围。按原音源采样计时，移动、裁剪和波纹拆分时保留曲线。增益乘原音量，声像偏移与原声像相加并限于 ±1。键之间按前一键的方式过渡，首尾保持。")
            }
        }
        .onAppear { seek(inPoint) }
        .onChange(of:lane) { _,_ in page = 0; seek(sample) }
        .onChange(of:automation) { _,_ in
            moving = nil; seek(sample)
            page = min(page,pageCount-1)
            if let index = keys.firstIndex(where:{ $0.sample == sample }) { page = index / 6 }
        }
        .confirmationDialog("清空当前\(title)的\(lane.title)？",isPresented:$confirmClear,titleVisibility:.visible) {
            Button("清空 \(keys.count) 个键",role:.destructive) { onEdit(lane,.clear) }
            Button("取消",role:.cancel) {}
        } message: { Text("包括范围外的键，另一条曲线和已发布主音轨不变。") }
    }

    private func seek(_ n:Int) {
        entering = false
        sample = min(last,max(0,n))
        entry = String(sample)
        var cursor = Automation.Cursor(automation,lane:lane)
        level = cursor.value(at:sample)
        curve = keys.last(where: { $0.sample <= sample })?.curve ?? .linear
    }

    private var position: some View {
        VStack(alignment:.leading,spacing:8) {
            Text("\(sampleLabel) \(Double(sample)/Automation.rate,specifier:"%.6f") 秒 · \(sample) 采样")
                .font(.footnote.monospacedDigit()).accessibilityIdentifier(prefix + ".position")
            if let clip, sample >= inPoint && sample < outPoint {
                Text("工程 \(clip.start + clip.playbackOffset(sourceSeconds:Double(sample-inPoint)/Automation.rate),specifier:"%.6f") 秒")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            } else if sample < inPoint || sample >= outPoint {
                Text("在播放区间外，仍会影响相邻区间的过渡。").font(.caption).foregroundStyle(.orange)
            }
            if last > 0 {
                Slider(value:Binding(get:{ Double(sample) },set:{ seek(Int($0.rounded())) }),in:0...Double(last),step:1)
                    .accessibilityLabel(sampleLabel + "采样点").accessibilityIdentifier(prefix + ".scrub")
            }
            HStack {
                TextField(sampleLabel + "采样",text:$entry).keyboardType(.numberPad).focused($entering)
                    .textFieldStyle(.roundedBorder).accessibilityIdentifier(prefix + ".sample")
                Button("定位") { if let n = Int(entry) { seek(n) } }
                    .disabled(!(0...last).contains(Int(entry) ?? -1))
                Stepper("逐采样",value:Binding(get:{ sample },set:{ seek($0) }),in:0...last).labelsHidden()
            }.buttonStyle(.borderless)
            HStack {
                Button(isBus ? "工程起点" : "源入点") { seek(inPoint) }
                Spacer()
                Button("最后采样") { seek(max(0,outPoint-1)) }
            }.font(.footnote).buttonStyle(.borderless)
        }
    }

    @ViewBuilder private var controls: some View {
        if let from = moving {
            HStack {
                Button("取消移动") { moving = nil; seek(from) }
                Spacer()
                Button("移至 \(sample)") { onEdit(lane,.move(from:from,to:sample)) }
                    .disabled(selected != nil || entry != String(sample))
            }.buttonStyle(.borderless)
            Text("移动\(sampleLabel)采样 \(from) 的键。请在上方定位新时间，不能覆盖另一个键。").font(.caption)
        } else {
            VStack(alignment:.leading,spacing:8) {
                Text("\(lane.title) \(level,specifier:"%.4f")").monospacedDigit()
                Slider(value:$level,in:lane.range,step:0.001)
                    .accessibilityLabel(lane.title).accessibilityIdentifier(prefix + ".value")
                Picker("至下一键",selection:$curve) {
                    ForEach(Automation.Curve.allCases,id:\.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Button(selected == nil ? "在此添加键" : "更新此键") { onEdit(lane,.set(key)) }
                    .disabled(selected == key || (selected == nil && keys.count >= Automation.maximumKeys) || entry != String(sample))
                    .buttonStyle(.borderedProminent).accessibilityIdentifier(prefix + ".set")
            }
            if selected != nil {
                HStack {
                    Button("移动此键") { moving = sample }
                    Spacer()
                    Button("删除此键",role:.destructive) { onEdit(lane,.remove(sample)) }
                        .accessibilityIdentifier(prefix + ".remove")
                }.buttonStyle(.borderless).disabled(entry != String(sample))
            }
        }
    }

    private var keyList: some View {
        VStack(spacing:10) {
            HStack {
                Text("\(keys.count) 键").bold()
                Spacer()
                if pageCount > 1 {
                    Stepper("第 \(page+1)/\(pageCount) 页",value:$page,in:0...(pageCount-1))
                }
            }
            ForEach(Array(keys.dropFirst(page*6).prefix(6))) { k in
                Button { seek(k.sample) } label: {
                    HStack {
                        Image(systemName:k.sample == sample ? "diamond.fill" : "diamond")
                        Text("\(k.sample)").monospacedDigit()
                        Spacer()
                        Text("\(k.value,specifier:"%.4f") · \(k.curve.title)")
                    }.frame(minHeight:32)
                }.accessibilityIdentifier(prefix + ".key.\(k.sample)")
            }
            Button("清空此曲线…",role:.destructive) { confirmClear = true }
        }.font(.footnote).buttonStyle(.borderless).disabled(moving != nil)
    }

    private var graph: some View {
        GeometryReader { box in
            let points = keys, end = max(1,last), range = lane.range
            let neutral = lane.neutral, location = sample, start = inPoint, tail = outPoint
            Canvas { context,size in
                let margin: CGFloat = 5
                let width = max(1,size.width-2*margin), height = max(1,size.height-2*margin)
                func x(_ s:Int) -> CGFloat { margin + width * CGFloat(s) / CGFloat(end) }
                func y(_ v:Double) -> CGFloat { margin + height * CGFloat((range.upperBound-v)/2) }
                let trim = CGRect(x:x(start),y:0,width:max(0,x(tail)-x(start)),height:size.height)
                context.fill(Path(trim),with:.color(.accentColor.opacity(0.10)))
                var grid = Path()
                grid.move(to:.init(x:x(0),y:y(neutral))); grid.addLine(to:.init(x:x(end),y:y(neutral)))
                grid.move(to:.init(x:x(location),y:0)); grid.addLine(to:.init(x:x(location),y:size.height))
                context.stroke(grid,with:.color(.secondary),style:StrokeStyle(lineWidth:1,dash:[4,3]))
                var line = Path()
                line.move(to:.init(x:x(0),y:y(points.first?.value ?? neutral)))
                var previous: Automation.Key?
                for k in points {
                    let next = CGPoint(x:x(k.sample),y:y(k.value))
                    if let prior = previous, prior.curve == .smooth {
                        let dx = (next.x-x(prior.sample))/3
                        line.addCurve(to:next,control1:.init(x:x(prior.sample)+dx,y:y(prior.value)),
                                      control2:.init(x:next.x-dx,y:next.y))
                    } else {
                        if let prior = previous, prior.curve == .hold { line.addLine(to:.init(x:next.x,y:y(prior.value))) }
                        line.addLine(to:next)
                    }
                    previous = k
                }
                line.addLine(to:.init(x:x(end),y:y(points.last?.value ?? neutral)))
                context.stroke(line,with:.color(.accentColor),lineWidth:2)
                for k in points {
                    let r: CGFloat = k.sample == location ? 5 : 3
                    let dot = CGRect(x:x(k.sample)-r,y:y(k.value)-r,width:2*r,height:2*r)
                    context.fill(Path(ellipseIn:dot),with:.color(k.sample == location ? .primary : .accentColor))
                }
            }.contentShape(Rectangle()).onTapGesture { target in
                let fraction = max(0,min(1,(target.x-5)/max(1,box.size.width-10)))
                seek(Int((fraction * CGFloat(end)).rounded()))
            }
        }.frame(height:104).background(.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:9))
        .accessibilityLabel("\(lane.title)曲线，\(keys.count) 个键。可用下方逐采样定位。")
    }
}
