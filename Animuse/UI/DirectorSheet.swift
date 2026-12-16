import SwiftUI
import UIKit
import AVFoundation

@MainActor
struct DirectorSheet:View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let request:DirectorRequest
    var installed:()->Void = {}
    @State private var brief = ""
    @State private var localCast = ""
    @State private var seconds = 12
    @State private var board:DirectorBoard?
    @State private var branches:[Int:UUID] = [:]
    @State private var drawings:[Int:[DirectorPart]] = [:]
    @State private var status = ""
    @State private var failure:String?
    @State private var job:Task<Void,Never>?
    @State private var result:Project?
    @State private var frames:[UIImage] = []
    @State private var sample = 0
    @State private var playing = true
    @State private var music = true
    @State private var player: AVAudioPlayer?
    @State private var pendingAudio: URL?
    @State private var approved = false
    @State private var started = false
    @State private var epoch = UUID()
    @State private var version = 0
    @State private var resume = false
    @State private var discard = false
    @State private var notes = ""
    @State private var localLegend = false
    @State private var localStorySources:[DirectorStage.Source] = []
    @State private var requiredNames = ""
    private var castList:[String] {
        requiredNames.components(separatedBy:CharacterSet(charactersIn:"，,、"))
            .map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty }
    }
    private var trace:ProductionTrace { request.trace }
    private var busy:Bool { job != nil }
    private var cloud:Bool { !request.localOnly && vm.effectivePlannerKind == .cloud }
    private var clean:String { brief.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var timedStory:Bool { FilmAgentStory.ShotTiming.claims(clean) }
    private var visualBrief:String { timedStory ? FilmAgentStory.routingBrief(clean) : clean + " " + requiredNames }

    private func syncDuration() {
        if timedStory {
            if let timing = try? FilmAgentStory.ShotTiming.parse(clean) { seconds = timing.total }
        } else {
            seconds = DirectorRequest.length(clean,fallback:min(30,seconds))
        }
    }

    private func exactTiming() throws -> FilmAgentStory.ShotTiming? {
        guard let timing = try FilmAgentStory.ShotTiming.parse(clean) else { return nil }
        let voice = try FilmAgentStory.VoicePlan.parse(clean)
        guard voice.cues.isEmpty else {
            throw DirectionFailure("带逐镜对白的故事请使用对话成片流程，独立导演不丢弃台词或伪造配音。")
        }
        guard timing.total == seconds else { throw DirectionFailure("锁定时长与片长不一致。") }
        return timing
    }
    private var inputs:[Layer] { vm.project.layers.filter { $0.parentID == nil && $0.visible && ($0.isRenderable || $0.isContainer) } }
    private var current:Bool { epoch == vm.documentEpoch && version == vm.revision && scenePhase == .active }

    var body:some View {
        NavigationStack {
            Form {
                Section {
                    Label(result != nil ? "03   交付审片" : board == nil ? "01   故事与片长" : "02   选角与分镜",systemImage:"movieclapper.fill")
                        .font(.headline).foregroundStyle(Theme.accent)
                    Text("1920 × 1080   ·   24 fps   ·   \(seconds) 秒   ·   2D 分层").font(.caption.monospacedDigit())
                }
                if result != nil {
                    review
                } else if let binding = Binding<DirectorBoard>($board) {
                    edit(binding).disabled(busy)
                } else {
                    setup.disabled(busy)
                }
            }
            .id(result != nil ? 3 : board == nil ? 1 : 2)
            .safeAreaInset(edge:.bottom) { taskBar }
            .navigationTitle("动画导演")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(busy ? "停止" : "关闭") {
                        if busy { job?.cancel() }
                        else if board != nil || brief != request.brief { discard = true }
                        else { dismiss() }
                    }
                }
            }
            .confirmationDialog("退出会丢弃尚未创建的分镜",isPresented:$discard) {
                Button("放弃草稿",role:.destructive) { dismiss() }
                Button("继续制作",role:.cancel) {}
            }
        }
        .animuseAppearance().tint(Theme.accent)
        .interactiveDismissDisabled(busy || board != nil || brief != request.brief)
        .onAppear {
            guard !started else { return }
            started = true
            epoch = vm.documentEpoch
            version = vm.revision
            resume = vm.isPlaying
            vm.pause()
            brief = request.brief
            seconds = request.seconds
            syncDuration()
            trace.begin(brief,route:"打开动画导演")
            if !timedStory && DirectorRequest.legend(brief) { useLegend() }
            if brief.contains("无声") || brief.contains("不要配乐") { music = false }
        }
        .onChange(of:scenePhase) { _,state in if state != .active { job?.cancel(); playing = false } }
        .onDisappear {
            job?.cancel()
            releaseScore()
            if resume && current { vm.play() }
        }
    }

    @ViewBuilder private var taskBar:some View {
        if busy {
            HStack {
                ProgressView()
                Text(status).font(.subheadline.weight(.medium))
                Spacer()
                Button("停止") { job?.cancel() }
            }.padding().background(.regularMaterial)
        } else if let failure {
            HStack {
                Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(failure).font(.footnote).textSelection(.enabled)
                Spacer()
                Button { self.failure = nil } label: { Image(systemName:"xmark.circle") }.accessibilityLabel("关闭提示")
            }.padding().background(.regularMaterial)
        }
    }

    @ViewBuilder private var setup:some View {
        Section("创作要求") {
            TextField("主角、场景、冲突和结局",text:$brief,axis:.vertical).lineLimit(3...8)
                .onChange(of:brief) { _,_ in syncDuration() }
            if clean.utf8.count > 4800 { Text("请将故事缩短到 4800 字节以内。").foregroundStyle(.orange) }
            if timedStory {
                Text("逐镜时长锁定 · \(seconds) 秒").font(.caption)
                Button("本机按剧情生成锁时分镜") { makeTimedLocal() }
            } else {
                Stepper("时长 \(seconds) 秒",value:$seconds,in:6...30)
            }
            if !timedStory && (clean.isEmpty || DirectorRequest.legend(clean)) {
                Button("载入《武松打虎》· 双角色六镜") {
                    if clean.isEmpty { brief = "武松打虎，暮色竹林，六个镜头" }
                    useLegend()
                }
            }
            if cloud {
                TextField("必选角色（可选，逗号分隔）",text:$requiredNames)
                Button("AI 编排分镜") { plan() }.disabled(clean.isEmpty || clean.utf8.count > 4800)
                Text("向已配置的云端模型发送要求、必选角色和时长。每次规划或绘制每个角色最多请求两次，可能产生费用。").font(.caption)
            } else {
                Text("本地可用武松打虎样片或自选素材。自由故事自动分镜与绘制需要在 AI 设置中选择云端模型。").font(.footnote)
            }
        }
        Section("用已有素材排戏") {
            TextField("角色名，逗号分隔，最多三位",text:$localCast)
            Button("建立本地三镜草稿") { makeLocal() }.disabled(localCast.isEmpty || timedStory)
            Text("先在编辑器中导入 PSD、PNG 或矢量，下一步按角色指定顶层图层或组。只在设备上复制素材和已有绑定。").font(.caption)
        }
    }

    @ViewBuilder private func edit(_ binding:Binding<DirectorBoard>) -> some View {
        let b = binding.wrappedValue
        Section("导演方案") {
            Text(clean).font(.callout).foregroundStyle(.secondary)
            if localLegend {
                Text("当前为武松与猛虎的本地六镜方案，额外角色或情节请重新分镜。").font(.footnote)
            }
            TextField("片名",text:binding.title)
            if b.lockedShotFrames != nil {
                Text("逐镜时长已锁定 · \(seconds) 秒").font(.caption)
            } else {
                Stepper("时长 \(seconds) 秒",value:$seconds,in:6...30)
            }
            Picker("场景",selection:binding.setting) {
                ForEach(DirectorBoard.settings,id:\.self) { Text($0).tag($0) }
            }
            Button("修改要求或重新选角") { board = nil; drawings = [:]; branches = [:]; localStorySources = []; requiredNames = ""; notes = ""; failure = nil }
            if cloud {
                TextField("必选角色（可选，逗号分隔）",text:$requiredNames)
                TextField("修改意见，例如第三镜慢一点",text:$notes,axis:.vertical)
                Button("交给云端重新分镜") { plan() }.disabled(notes.isEmpty || notes.utf8.count > 1200)
                Text("发送创作要求、分镜文字和修改意见。成功后重新选材。").font(.caption)
            }
        }
        Section("锁定演员") {
            ForEach(b.cast.indices,id:\.self) { i in
                VStack(alignment:.leading,spacing:6) {
                    Text(b.cast[i].name).bold()
                    Text(b.cast[i].design).font(.caption).foregroundStyle(.secondary)
                    Picker("素材",selection:Binding<UUID?>(get:{ branches[i] },set:{ branches[i] = $0 })) {
                        Text(localLegend || localStorySources.indices.contains(i) ? "内置分层原画" : drawings[i] != nil ? "已生成的矢量原画" : cloud ? "云端绘制分层矢量" : "请选择素材").tag(nil as UUID?)
                        ForEach(inputs) { layer in Text(layer.name).tag(Optional(layer.id)) }
                    }
                    if drawings[i] != nil && branches[i] == nil {
                        Button("舍弃原画，下次重新绘制") { drawings[i] = nil }.font(.caption)
                    }
                }
            }
            if !localLegend && cloud {
                Text("未指定素材的角色会将角色描述发给模型绘制，每位最多两次请求。不会发送工程或图片。").font(.caption)
            }
        }
        Section("分镜 · 点击展开修改") {
            ForEach(b.shots.indices,id:\.self) { i in
                DirectorShotEditor(number:i+1,shot:binding.shots[i],cast:b.cast,frames:b.cuts(seconds)[i],locked:b.lockedShotFrames != nil)
            }
        }
        Section {
            Toggle("按分镜配乐 · 本地合成",isOn:$music)
            Button("制作并检查预演") { render() }.buttonStyle(.borderedProminent)
            Text("制作独立草稿。确认审片后才会创建工程。").font(.footnote)
        }
    }

    @ViewBuilder private var review:some View {
        if let b = board, let p = result, !frames.isEmpty {
            Section {
                Image(uiImage:frames[min(sample,frames.count-1)]).resizable().aspectRatio(contentMode:.fit)
                    .clipShape(RoundedRectangle(cornerRadius:10))
                    .task(id:playing) {
                        guard playing else { player?.pause(); return }
                        if let player {
                            player.currentTime = Double(sample)/4
                            player.numberOfLoops = -1
                            player.play()
                        }
                        while playing && !Task.isCancelled {
                            do { try await Task.sleep(nanoseconds:250_000_000) } catch { return }
                            if let player, player.isPlaying {
                                sample = max(0,min(frames.count-1,Int(player.currentTime*4)))
                            } else if !frames.isEmpty { sample = (sample+1)%frames.count }
                        }
                    }
                HStack {
                    Button { playing.toggle() } label: {
                        Image(systemName:playing ? "pause.fill" : "play.fill")
                    }.buttonStyle(.borderless).accessibilityLabel(playing ? "暂停" : "播放")
                    Slider(value:Binding(get:{Double(sample)},set:{ playing = false; sample = Int($0) }),in:0...Double(frames.count-1),step:1)
                    Text(String(format:"%.2f s",Double(sample)/4)).monospacedDigit()
                }
                let index = b.cuts(seconds).firstIndex { $0.contains(sample*6) } ?? 0
                Text("镜 \(index+1) · "+b.shots[index].beat)
                Text("4 fps 抽帧预演，成片为 24 fps。").font(.caption)
            }
            Section("交付检查") {
                Label("逐镜首、中、尾帧角色边界检查通过",systemImage:"checkmark.circle")
                Label("\(b.cast.count) 位演员 · \(p.layers.count) 图层 · \(b.shots.count) 镜",systemImage:"checkmark.circle")
                Label("工程校验通过 · 已渲染 \(frames.count) 个采样帧",systemImage:"checkmark.circle")
                Text(music ? "已加入分镜配乐，可在混音台单独编辑。请核对外形、动作、构图与声音。" : "无声预演。请核对角色外形、动作穿插和构图。").font(.caption)
                Toggle("选角和画面符合要求",isOn:$approved)
                Button("返回调镜或换素材") { releaseScore(); result = nil; frames = []; approved = false; failure = nil }
            }
            Section {
                Button("创建可编辑工程") { install(false) }
                Button("创建工程并导出高清 MP4") { install(true) }
            }.disabled(!approved)
        }
    }

    private func makeTimedLocal() {
        do {
            guard let timing = try exactTiming() else { return }
            let script = try FilmAgentStory.local(visualBrief,actorIDs:[],hasBackdrop:false)
            guard !script.scenic else { throw DirectionFailure("纯风景锁时故事请使用对话成片。") }
            let candidate = try timing.apply(script.board)
            try candidate.validateClock(seconds)
            board = candidate; localStorySources = script.sources
            localLegend = false; branches = [:]; drawings = [:]; requiredNames = ""; failure = nil
        } catch { failure = error.localizedDescription }
    }

    private func useLegend() {
        localStorySources = []
        localLegend = true
        requiredNames = "武松，猛虎"
        board = .legend
        branches = [:]; drawings = [:]; failure = nil
        trace.step("离线分镜 · 武松、猛虎 · 6 镜 · \(seconds)s")
    }

    private func makeLocal() {
        let names = localCast.components(separatedBy:CharacterSet(charactersIn:"，,、")).map { $0.trimmingCharacters(in:.whitespaces) }
        guard (1...3).contains(names.count) else { failure = "请指定一至三位角色。"; return }
        let cast = names.map { DirectorBoard.Role(name:$0,design:"本地选角 · 自选图层") }
        let end = names.count == 1 ? [50] : names.count == 2 ? [35,65] : [20,50,80]
        let shots = ["登场","交锋","落幕"].enumerated().map { i,beat in
            DirectorBoard.Shot(beat:beat,lens:["全景","推进","拉远"][i],moves:Array(repeating:["前行","回望","静候"][i],count:names.count),end:end,weight:3)
        }
        do {
            board = try DirectorBoard(title:"分层短片",setting:DirectorBoard.settings[0],cast:cast,shots:shots).checked(brief:clean+" "+localCast)
            requiredNames = localCast
            if clean.isEmpty { brief = localCast }
            localStorySources = []
            localLegend = false; failure = nil
            trace.step("本地草稿 · \(cast.count) 角色")
        } catch { failure = error.localizedDescription }
    }

    private func service() async throws -> DirectorService {
        guard cloud,vm.cloudBaseURL.lowercased().hasPrefix("https://"),let model = await vm.ensureCloudModel(),cloud else {
            throw DirectionFailure("请检查云端模型和 HTTPS 地址，或选择已有图层。")
        }
        try Task.checkCancellation()
        return DirectorService(provider:vm.cloudProvider,url:vm.cloudBaseURL,key:vm.cloudAPIKey,model:model,trace:trace)
    }

    private func work(_ label:String,_ run:@escaping @MainActor () async throws -> Void) {
        guard !busy, current else { failure = "工程已切换或更改，请重新打开导演。"; return }
        failure = nil; status = label
        job = Task { @MainActor in
            defer { job = nil; status = "" }
            do { try await run() }
            catch {
                let reason = Task.isCancelled ? "已停止，原工程没有改动。" : (error as? DirectionFailure)?.message ??
                    ((error as? URLError) != nil ? "网络连接失败，请检查模型连接。" : "制作中断，请检查素材依赖和渲染资源。")
                failure = reason
                trace.step("\(status) · \(reason) · \(type(of:error))",failed:true)
            }
        }
    }

    private func plan() {
        work("正在编排镜头") {
            trace.begin(clean,route:"云端分镜")
            let timing = try exactTiming()
            var input = "\(seconds)秒 · "+(timing == nil ? clean : visualBrief)
            let names = castList
            guard names.count <= 3, Set(names).count == names.count,
                  names.allSatisfy({ $0.count <= 22 && $0.utf8.count <= 132 }),clean.utf8.count <= 4800 else {
                throw DirectionFailure("必选角色最多三位，不能重名，每位最多 22 字；创作要求最多 4800 字节。")
            }
            if !names.isEmpty {
                input += "\nRequired cast names, copy exactly: "+String(decoding:try JSONEncoder().encode(names),as:UTF8.self)
            }
            if var b = board {
                b.lockedShotFrames = nil
                input += "\n"+String(decoding:try JSONEncoder().encode(b),as:UTF8.self)+"\n修改："+notes
            }
            var instruction = DirectorBoard.instructions
            if let timing {
                instruction = instruction.replacingOccurrences(of:"3-8 shots",with:"3-24 shots")
                instruction += "\nExactly \(timing.seconds.count) shots, one per story sentence. Do not add or remove shots or return lockedShotFrames."
            }
            let client = try await service()
            let candidate = try await client.ask(DirectorBoard.self,system:instruction,input:input) {
                let checked = try timing?.apply($0) ?? $0
                _ = try checked.checked(brief:timing == nil ? clean+" "+names.joined(separator:" ") : visualBrief)
                try checked.validateClock(seconds)
                try checked.verifyCast(names)
            }
            let response = try timing?.apply(candidate) ?? candidate
            try Task.checkCancellation()
            guard current else { throw CancellationError() }
            board = response
            localStorySources = []
            localLegend = false; branches = [:]; drawings = [:]; notes = ""
            trace.step("分镜通过 · \(response.cast.count) 角色 · \(response.shots.count) 镜")
        }
    }

    private func render() {
        guard let b = board else { return }
        work("检查选角与镜头") {
            _ = try b.checked(brief:visualBrief)
            try b.validateClock(seconds)
            if let timing = try exactTiming(),try timing.apply(b).lockedShotFrames != b.lockedShotFrames {
                throw DirectionFailure("分镜时钟已变更，请重新规划。")
            }
            try b.verifyCast(castList)
            if !localLegend && localStorySources.isEmpty && !cloud && branches.count != b.cast.count {
                throw DirectionFailure("请为每个角色选择已导入的顶层素材。没有可选项时请先导入分层文件。")
            }
            var sources:[DirectorStage.Source] = []
            for i in b.cast.indices {
                try Task.checkCancellation()
                if let id = branches[i] {
                    sources.append(.branch(id)); trace.step("角色 \(i+1) · 本地分支")
                } else if localStorySources.indices.contains(i) {
                    sources.append(localStorySources[i])
                } else if localLegend {
                    sources.append(.drawing(i == 0 ? DirectorArt.hero : DirectorArt.tiger))
                    trace.step("角色 \(i+1) · 内置分层")
                } else {
                    if drawings[i] == nil {
                        status = "绘制角色 \(i+1) / \(b.cast.count)"
                        let role = b.cast[i]
                        let client = try await service()
                        let input = role.name+" · "+role.design+(i == 0 ? " facing right" : " facing left")
                        let response = try await client.ask(DirectorDrawing.self,system:DirectorDrawing.instructions,input:input) { _ = try $0.parts() }
                        try Task.checkCancellation()
                        drawings[i] = try response.parts()
                    }
                    guard let parts = drawings[i] else { throw DirectionFailure("角色原画缺失。") }
                    sources.append(.drawing(parts))
                    trace.step("角色 \(i+1) · 云端矢量 · \(parts.count) 部件")
                }
            }
            status = "编排动作与镜头"
            let builder = ShortFilmFrameBuilder()
            var film = try await builder.stage(b,brief:visualBrief,seconds:seconds,sources:sources,original:vm.project)
            for (i,s) in b.shots.enumerated() {
                trace.step("镜 \(i+1) \(b.cuts(seconds)[i]) · \(s.lens) · \(s.moves.joined(separator:"/")) → \(s.end)")
            }
            status = "渲染并检查预演"
            let times = (0..<(seconds*4)).map { Double($0)/4 }
            let data = try await builder.directorPreview(film,times:times)
            try Task.checkCancellation()
            let images = data.compactMap { UIImage(data:$0) }
            guard current,images.count == times.count else { throw DirectionFailure("预演不完整或工程已更改，请重试。") }
            if music {
                status = "制作分镜配乐"
                let mix = try b.music(seconds)
                let audio = try await AudioMixFiles.render(mix,duration:film.duration,preview:false)
                var held = false
                defer { if !held { try? FileManager.default.removeItem(at:audio.url) } }
                try Task.checkCancellation()
                guard current else { throw CancellationError() }
                film.audioArrangement = mix
                try AudioMixEngine.publish(audio.track,mix:mix,to:&film)
                try ProjectFile.validate(film)
                player = try AVAudioPlayer(contentsOf:audio.url)
                pendingAudio = audio.url
                held = true
                trace.step("本地配乐 · \(mix.clips.count) 分轨 · 48 kHz")
            }
            sample = 0; playing = true; frames = images; result = film; approved = false
            trace.step("质检通过 · \(images.count) 采样帧 · \(film.layers.count) 图层 · 等待审片")
        }
    }

    private func releaseScore() {
        player?.stop()
        player = nil
        if let pendingAudio { try? FileManager.default.removeItem(at:pendingAudio) }
        pendingAudio = nil
    }

    private func install(_ export:Bool) {
        guard approved,let p = result,current,!vm.renderQueue.isRunning,vm.exportTask == nil,!vm.isRecording else {
            failure = "工程状态变化或正在导出、录音，请检查后重新制作。"; return
        }
        guard vm.createDocument(p) else { failure = "无法保存工程，请检查存储空间。"; trace.step("创建失败",failed:true); return }
        pendingAudio = nil
        player?.stop()
        playing = false
        vm.fitView()
        trace.step("已确认并创建工程 · \(p.fps)fps · MP4=\(export)")
        if export {
            var options = ExportOptions()
            options.format = .mp4
            options.fps = p.fps
            options.scale = 1
            options.includeAudio = p.audio != nil
            options.highQualityMP4 = true
            vm.startExport(options:options)
        } else { vm.play() }
        dismiss()
        installed()
    }
}

private struct DirectorShotEditor:View {
    let number:Int
    @Binding var shot:DirectorBoard.Shot
    let cast:[DirectorBoard.Role]
    let frames:Range<Int>
    let locked:Bool
    var body:some View {
        DisclosureGroup {
            TextField("镜头目的",text:$shot.beat,axis:.vertical)
            Picker("景别",selection:$shot.lens) {
                ForEach(DirectorBoard.lenses.filter { $0 != "中间角色" || cast.count == 3 },id:\.self) { lens in
                    Text(lens == "中间角色" ? cast[1].name+"特写" : lens).tag(lens)
                }
            }
            Picker("点缀道具",selection:$shot.prop) {
                Text("无").tag(nil as String?)
                ForEach(PropFactory.names,id:\.self) { key in
                    Text(PropFactory.labels[key] ?? key).tag(Optional(key))
                }
            }
            if locked {
                Text("锁定时长 \(frames.count) 帧 · \(frames.count/24) 秒")
            } else {
                Stepper("时长权重 \(shot.weight)",value:$shot.weight,in:1...8)
            }
            ForEach(cast.indices,id:\.self) { i in
                Picker(cast[i].name,selection:$shot.moves[i]) {
                    ForEach(DirectorBoard.moves,id:\.self) { Text($0).tag($0) }
                }
                Stepper("落点 \(shot.end[i])%",value:$shot.end[i],in:12...88)
            }
        } label: {
            VStack(alignment:.leading) {
                Text("\(number)   \(shot.lens)   ·   \(frames.count) 帧").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(shot.beat)
            }
        }
    }
}
