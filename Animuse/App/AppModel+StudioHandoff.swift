import Foundation

extension StudioStereoRecipe {
    func production(in project:Project) throws -> (StereoDelivery,StereoDelivery.Plan) {
        guard let lens = project.camera.multiplane, lens.enabled, var settings = lens.stereo,
              let standard = StereoStandard(rawValue:standard) else { throw StereoSettings.Problem.unavailable }
        settings.layout = layout
        let job = StereoDelivery(settings:settings,standard:standard,first:first,last:last,
                                 channels:channels,transparent:transparent)
        return (job,try job.plan(project))
    }
}

/// Separate from StudioReview: inspecting an inventory and planning an image
/// sequence must never add an undo item or write a file on model response.
struct StudioHandoff: Identifiable {
    enum Kind {
        case inspection(String)
        case picture(StudioPictureQC.Request)
        case pictureNotes(PictureQCNotes.Draft)
        case renderPlan(MovieBatchPlan)
        case studioRun(StudioRun.Approval)
        case files(StudioFileDesk.Proposal)
        case media(StudioMedia.Request)
        case desk(EditorDesk.Proposal)
        case command(EditorDesk.Command, Selection, Double, Clipboard?)
        case trace(StudioTrace.Proposal)
        case viewport(StudioViewport.Proposal)
        case tool(StudioTool)
        case frames(StudioFrames)
        case copyFrame(RenderedFrameCopy)
        case web(ExportOptions, Int)
        case proResMovie(ExportOptions, Int)
        case sequence(ExportOptions, passes: Int)
        case importEXR
    }
    let id = UUID()
    let kind: Kind
    let epoch: UUID
    let revision: Int
    let inChat: Bool
    let wasPlaying: Bool

    func matches(epoch: UUID, revision: Int) -> Bool {
        self.epoch == epoch && self.revision == revision
    }

    static func resolve(_ action: ActionSpec, project: Project, playhead: Double = 0) throws -> Kind {
        if let recipe = StudioStereoRecipe.decode(action) {
            _ = try recipe.production(in:project)
            return .frames(recipe.review)
        }
        if action == StudioDirectory.reviewedMP4 {
            if let mix = project.audioArrangement, !mix.isPublished(in:project) {
                throw ExportError.setupFailed("混音尚未发布或已过期，请先发布混音。")
            }
            var options = ExportOptions()
            options.format = .mp4
            options.fps = project.fps
            options.highQualityMP4 = true
            options.includeAudio = project.audio != nil
            _ = try Exporter.dimensions(project:project,options:options)
            return .sequence(options,passes:1)
        }
        if let media = StudioMedia.decode(action) {
            try media.preflight(in:project)
            return .media(media)
        }
        if StudioRenderPlan.valid(action), action.shape == "batch" {
            return .renderPlan(try StudioRenderPlan.recipe(action,in:project))
        }
        if StudioRenderPlan.valid(action) {
            return .inspection(try StudioRenderPlan.answer(action,in:project,at:playhead))
        }
        if var request = StudioFrames.decode(action) {
            guard let recipe = request.recipe else { throw FrameDeliveryProblem.format }
            let range = try recipe.plan(project:project, playhead:playhead).range
            if recipe.format == .svg {
                try StandaloneSVG.check(project)
                request.requirePerspective = project.isPerspectiveCamera
            }
            request.from = range.lowerBound; request.through = range.upperBound - 1
            return .frames(request)
        }
        if let sound = StudioProRes.soundChoice(action) {
            var options = ExportOptions()
            options.format = .proRes; options.fps = project.fps
            options.includeProResAudio = sound
            _ = try Exporter.dimensions(project:project,options:options)
            guard let frames = project.frameClock.count(seconds:project.duration),
                  (1...Int(Int32.max)).contains(frames) else { throw ProResSoundtrack.Problem.duration }
            if sound {
                _ = try ProResSoundtrack.source(in:project)
                _ = try ProResSoundtrack(clock:project.frameClock,frames:frames,duration:project.duration)
            }
            return .proResMovie(options,frames)
        }
        if let sound = StudioWeb.soundChoice(action) {
            let count = try HTMExport.exactFrameCount(for:project)
            var options = ExportOptions()
            options.format = .html; options.fps = project.fps
            options.includeAudio = sound && project.audio != nil
            options.htmlEverySourceFrame = true
            return .web(options,count)
        }
        if let tool = StudioTool.resolve(action) { return .tool(tool) }
        if let request = StudioPictureQC.decode(action) {
            _ = try request.window(project)
            return .picture(request)
        }
        if StudioDiscovery.valid(action) { return .inspection(StudioDiscovery.answer(action, in: project, at: playhead)) }
        if StudioSequence.validEXRImport(action) { return .importEXR }
        guard StudioSequence.valid(action), FrameClock.editingRates.contains(project.fps) else {
            throw ExportError.setupFailed("请在导出面板选择支持的色彩及帧率（1–120 fps）。")
        }
        if let name = StudioSequence.animatedKind(action), let format = ExportFormat(rawValue:name) {
            var options = ExportOptions()
            options.format = format; options.fps = project.fps
            options.includeAudio = false
            guard project.duration.isFinite, project.duration > 0,
                  let count = options.clock(for:project).count(seconds:project.duration), count <= Int(Int32.max),
                  project.canvasWidth > 0, project.canvasHeight > 0,
                  project.canvasWidth <= 16384, project.canvasHeight <= 16384,
                  project.canvasWidth * project.canvasHeight <= 67_108_864 else {
                throw ExportError.setupFailed("请先检查动图尺寸、时长和帧率。")
            }
            return .sequence(options, passes:1)
        }
        if StudioSequence.kind(action) == "psd" {
            let recipe = try ExportOptions.layeredPSD(project:project,scope:action.text,
                first:Int(action.from),last:Int(action.to),playhead:playhead,deep:action.hint == "psd16")
            return .sequence(recipe,passes:1)
        }
        let split = ["allComps","rangeComps"].contains(action.text)
        guard !split || !project.layerCompList.isEmpty else {
            throw ExportError.setupFailed("请先保存至少一个图层组合。")
        }
        var options = try ExportOptions.sequenceRecipe(format: action.shape, color: action.target, split: split, fps: project.fps)
        options.exrFloat32 = action.hint == "float32"
        options.png16 = action.hint == "png16"
        if ["range","rangeComps"].contains(action.text) {
            guard let first = Int(exactly:action.from), let last = Int(exactly:action.to),
                  first >= 0, last >= first, last < options.frameCount(in:project),
                  last-first < 65535 / max(1,split ? project.layerCompList.count : 1)
            else { throw ExportError.setupFailed("序列帧号超出工程或组合图片超过 65,535 张。") }
            options.sequenceFrames = first..<(last+1)
        }
        options.requiresEXRBackplate = action.side == "backplate"
        if !action.switchTo.isEmpty {
            guard options.format == .exrSequence, let codec = EXRCompression(rawValue: action.switchTo) else {
                throw ExportError.setupFailed("无效的 EXR 压缩方式。")
            }
            options.exrCompression = codec
        }
        if action.hint == "still" {
            // Use the current *displayed* frame. The timeline can sit exactly
            // on the non-inclusive duration endpoint; use the last valid frame.
            let fps = project.frameRate
            guard playhead.isFinite, project.duration.isFinite, project.duration > 0,
                  playhead >= 0, playhead <= project.duration,
                  let count = Int(exactly: ceil(project.duration * fps - 1e-6)), count >= 1,
                  let current = Int(exactly: floor(playhead * fps + 1e-7)) else {
                throw ExportError.setupFailed("请将播放头移到片段内，再导出当前帧。")
            }
            let frame = min(current, count-1)
            options.singlePNG = true
            options.sequenceTransparent = true
            options.sequenceFrames = frame..<(frame+1)
        }
        try options.validateSequence()
        return .sequence(options, passes: split ? project.layerCompList.count : 1)
    }
}

extension AppModel {
    func presentStudioHandoff(_ action: ActionSpec, inChat: Bool) -> String {
        guard pendingStudioHandoff == nil, pendingStudioReview == nil else { return "请先处理当前预演。" }
        do {
            let kind: StudioHandoff.Kind
            if let request = StudioFileDesk.decode(action) {
                kind = try fileDeskProposal(request)
            } else if action.preset == StudioDesk.id {
                guard let request = StudioDesk.decode(action) else { throw EditorDesk.Problem.badLayout }
                switch request {
                case .command(let command):
                    guard !isRecording, !baking, !inputActive, !renderQueue.isRunning, exportTask == nil else {
                        return "请先结束当前编辑、录制或导出。"
                    }
                    guard ![EditorDesk.Command.flip,.copyArt].contains(command) || selection.layerID != nil,
                          ![EditorDesk.Command.copy,.duplicate].contains(command) || selection != .none else {
                        return "请先选中适用的图层或骨骼。"
                    }
                    guard command != .paste || !clipboard.layers.isEmpty || !clipboard.bones.isEmpty else { return "内部剪贴板为空。" }
                    guard command != .undo || history.canUndo, command != .redo || history.canRedo else { return "没有可撤销或重做的编辑。" }
                    kind = .command(command,selection,currentTime,command == .paste ? clipboard : nil)
                case .viewport(let request): kind = try viewportProposal(request)
                case .inspect: kind = .inspection(EditorDesk.inspect(try deskStore.load(),live:currentDeskLayout))
                case .guide(let request): kind = try traceProposal(request)
                case .change(let value):
                    kind = .desk(try EditorDesk.prepare(value,in:deskStore.load(),live:currentDeskLayout))
                }
            } else if StudioRenderPlan.valid(action), action.shape == "cache" {
                let audit = try StudioRenderPlan.answer(action,in:project,at:currentTime)
                kind = .inspection(applyPreviewCache(.inspect) + "\n\n离屏图层估算（与播放缓存分开）：\n" + audit)
            } else if action == PictureQCNotes.command {
                kind = .pictureNotes(try preparePictureNotes())
            } else if StudioDiscovery.valid(action), action.shape == "picture_result" {
                kind = .inspection(currentPictureReport?.readback ?? StudioPictureQC.missing)
            } else if StudioDiscovery.valid(action), action.shape == "receipt",
               let receipt = lastStudioReceipt, receipt.matches(documentEpoch,revision) {
                kind = .inspection(receipt.json)
            } else {
                kind = try StudioHandoff.resolve(action, project: project, playhead: currentTime)
            }
            if renderQueue.isRunning || exportTask != nil {
                switch kind {
                case .picture, .pictureNotes: return PictureQC.Problem.busy.localizedDescription
                case .sequence, .web, .proResMovie, .frames, .tool(.frames), .tool(.stereo): return "已有导出任务，请等它完成后再发起导出。"
                default: break
                }
            }
            let handoff = StudioHandoff(kind: kind, epoch: documentEpoch, revision: revision, inChat: inChat, wasPlaying: isPlaying)
            if action.shape != "view_read" && action.shape != "view_track_find" { pause() }
            pendingStudioHandoff = handoff
            switch kind {
            case .command(let command,_,_,_): return "请核对当前选择并确认「" + command.title + "」。"
            case .files(let item): return item.explanation
            case .media(let item): return item.explanation
            case .viewport: return "请确认本窗口的播放头或观察设置。"
            case .trace: return "请核对描摹设置和参考秒数，不会修改工程。"
            case .desk(let proposal): return "请确认本机工作区改动：" + proposal.title
            case .renderPlan: return "已预检当前工程，可保存清单或确认本机交付。没有启动渲染。"
            case .studioRun: return "请核对本机来源并确认。"
            case .picture: return "请确认要检查的帧和切点。画面留在本机，尚未渲染。"
            case .pictureNotes(let draft): return "请核对 \(draft.additions.count) 个复核位置。确认前不修改时间轴。"
            case .inspection: return "已打开本机只读检查。"
            case .copyFrame: return StudioFrameCopyRequest.help
            case .frames(let request):
                if let recipe = StudioStereoRecipe.decode(request) {
                    let (_,plan) = try recipe.production(in:project)
                    return "请核对立体 TIFF：第 \(recipe.first) 到 \(recipe.last) 帧，共 \(plan.images) 张。确认后只写入本机。"
                }
                return request.explanation
            case .tool(let tool): return "请确认打开「" + tool.title + "」。" + tool.explanation
            case .web: return "请核对工程帧率、逐帧范围与声音，确认后才在本机写出网页。"
            case .proResMovie: return "请核对 ProRes 4444 的透明通道和音频设置，确认后只写入本机。"
            case .sequence(let options, _):
                if options.format == .mp4 { return "请核对全片 MP4 的帧率和声音，确认后才会导出。" }
                if options.format.isAnimated {
                    return "请核对\(options.format.title) 的帧率、透明度和全片范围，确认前不会写入文件。"
                }
                if options.format == .psd { return "请核对分层 PSD：\(options.psdScope)，\(options.psd16 ? 16 : 8) 位。确认前不会写入文件。" }
                if options.requiresEXRBackplate { return "请选一张同尺寸线性 EXR 底片，核对配置后再导出。底片只在本机合成。" }
                return options.singlePNG ? "请核对播放头所在帧，确认后再生成单帧 PNG。" : "请核对序列格式、色彩和范围后再开始导出。"
            case .importEXR: return "请手动选择一张 EXR 文件，没有读取其他文件。"
            }
        } catch { return error.localizedDescription }
    }

    func finishStudioHandoff(_ handoff: StudioHandoff, confirm: Bool, selectedFile: URL? = nil) {
        guard pendingStudioHandoff?.id == handoff.id else { return }
        pendingStudioHandoff = nil
        // Generic handoff confirmation cannot stand in for a reviewed run.
        if case .studioRun(let run) = handoff.kind { run.cancel() }
        guard handoff.epoch == documentEpoch else { return }
        func note(_ text: String, error: Bool = false) {
            if handoff.inChat { assistantNote(text) } else { showToast(text, error: error) }
        }
        guard handoff.matches(epoch: documentEpoch, revision: revision) else {
            if confirm { note("工程已更改，请重新发送请求。", error: true) }
            return
        }
        var resume = handoff.wasPlaying
        defer { if resume && !isPlaying { play() } }
        switch handoff.kind {
        case let .command(command,selected,time,copy):
            guard confirm else { note("已取消编辑命令。"); return }
            guard selected == selection, currentTime == time, copy == nil || copy == clipboard,
                  !isRecording, !inputActive, !baking, !chatBusy, !isPlanning, !renderQueue.isRunning, exportTask == nil else {
                note("选区、播放头、剪贴板或编辑器状态已变化。请重新发送。",error:true); return
            }
            if command == .play {
                resume = false
                if handoff.wasPlaying { pause() } else { play() }
                return
            }
            if [EditorDesk.Command.first,.back,.forward,.nextKey,.prevKey,.prevColor,.nextColor,.mark,.undo,.redo].contains(command) {
                resume = false
            }
            if EditorDesk.panels.contains(command) || EditorDesk.tools.contains(command) ||
               [EditorDesk.Command.settings,.hidePanel,.hideTools].contains(command) { showAdvanced = true }
            dispatchDesk(command)
        case .files(let item):
            finishFileDesk(item, confirm:confirm, inChat:handoff.inChat, selectedFile:selectedFile)
        case .media:
            // Staging and committing a decoded project requires a paired
            // review. No arbitrary URL can take a shortcut through this API.
            if confirm { note("请先在素材预演中选择文件并核对更改。",error:true) }
        case .viewport(let proposal):
            guard confirm else { note("没有更改播放头或观察设置。"); return }
            guard viewportReady(proposal) else {
                note("播放头或当前视图已变动，请重新发送。",error:true); return
            }
            let keepPlayback = applyViewport(proposal)
            resume = resume && keepPlayback
            switch proposal.request {
            case .tracks,.locate: note("已筛选轨道。在画布右上角的「更多」中选择「时间轴」查看。")
            case .closeTracks: note("已关闭本窗口的轨道筛选。")
            default: note("已应用本窗口预览设置。可用「检查播放头」核对。")
            }
        case .trace(let proposal):
            guard confirm else { note("描摹设置未改动。"); return }
            guard traceReady(proposal) else {
                note("描摹设置、所选对象或播放头已更改，请重新发送。",error:true); return
            }
            traceLog = proposal.log
            traceSettings = proposal.after.settings; onionFrames = proposal.after.count
            onionOpacity = proposal.after.opacity; onionSkin = proposal.after.on
            note("已更新本窗口的描摹参考。可用「检查描摹参考」或「撤销描摹」。")
        case .desk(let proposal):
            guard confirm else { note("工作区未更改。"); return }
            do {
                try commitDesk(proposal)
                note("已应用：" + proposal.title + "。可用「检查工作区」核对。")
            } catch { note(error.localizedDescription,error:true) }
        case .studioRun(let run):
            if run.didStartQueue && run.queue.isRunning { resume = false }
            if confirm { note("请在来源核对页执行；没有启动其他任务。",error:true) }
        case .copyFrame:
            // A generic confirmation has neither the reviewed PNG nor the
            // dedicated foreground user gesture. Never copy here.
            if confirm { note("请在画面预览中确认复制，没有修改剪贴板。",error:true) }
        case .renderPlan, .picture, .inspection, .tool: break
        case .frames(let request):
            guard let recipe = StudioStereoRecipe.decode(request) else { return }
            guard confirm else { note("已取消，没有导出立体 TIFF。"); return }
            guard selectedFile == nil, !renderQueue.isRunning, exportTask == nil, !isRecording, !filmInstallationInProgress
            else { note("导出状态已变化，请重新发起。",error:true); return }
            do {
                let (job,plan) = try recipe.production(in:project)
                _ = try startStereoDelivery(job)
                note("正在导出 \(plan.images) 张立体 TIFF。完成后可在本机保存或分享。")
            } catch { note(error.localizedDescription,error:true) }
        case .pictureNotes(let draft):
            guard confirm else { note("已取消，没有写入标记。"); return }
            guard selectedFile == nil else { note("复核标记不接受文件。",error:true); return }
            do {
                try applyPictureNotes(draft)
                note("已写入 \(draft.additions.count) 个复核标记，可一次撤销。")
            } catch { note(error.localizedDescription,error:true) }
        case .proResMovie(let options,let count):
            guard confirm else { note("已取消，没有导出 ProRes。"); return }
            guard selectedFile == nil, options.format == .proRes, options.fps == project.fps,
                  !renderQueue.isRunning, exportTask == nil,
                  project.frameClock.count(seconds:project.duration) == count else {
                note("导出状态或画格范围已变化，请重新发起。",error:true); return
            }
            startExport(options:options)
            if exportTask != nil { note("正在导出 ProRes 4444。完成后可在本机分享。") }
            else { note("未开始导出，请查看音轨或重试。",error:true) }
        case .web(let options, let count):
            guard confirm else { note("已取消，没有开始逐帧网页导出。"); return }
            guard selectedFile == nil, options.format == .html, options.htmlEverySourceFrame,
                  !renderQueue.isRunning, exportTask == nil, options.fps == project.fps,
                  (try? HTMExport.exactFrameCount(for:project)) == count else {
                note("导出状态或工程帧率已更改，请重新发起。",error:true); return
            }
            startExport(options:options)
            if exportTask != nil { note("正在逐帧导出网页；完成后可选择在本机分享。") }
            else { note("未能开始逐帧网页导出，请查看导出面板。", error:true) }
        case .sequence(let options, let passes):
            guard confirm else { note("已取消，没有开始导出。"); return }
            guard !renderQueue.isRunning, exportTask == nil, options.fps == project.fps,
                  !options.splitLayerComps || project.layerCompList.count == passes else {
                note("导出状态或图层组合已更改，请稍后再试。", error: true); return
            }
            if options.format == .psd, options.psdFrames == nil, options.psdTime != currentTime {
                note("播放头已改变，请重新确认当前姿势。", error:true); return
            }
            var resolved = options
            if options.requiresEXRBackplate {
                guard let url = selectedFile, url.isFileURL, url.pathExtension.lowercased() == "exr" else {
                    note("未选择有效的 EXR 底片，没有开始导出。", error: true); return
                }
                resolved.exrBackplateURL = url
            } else if selectedFile != nil {
                note("该请求不含底片，没有读取文件。", error: true); return
            }
            startExport(options: resolved)
            if exportTask != nil { note("正在导出\(options.singlePNG ? "单帧 PNG" : options.format.title)，完成后可在本机分享。") }
            else { note("未能开始导出，请检查导出面板。", error: true) }
        case .importEXR:
            guard confirm, let url = selectedFile else { note("已取消导入。"); return }
            guard url.isFileURL, url.pathExtension.lowercased() == "exr" else {
                note("请选择本机或文件提供方中的 EXR 文件。", error: true); return
            }
            Task { @MainActor [weak self] in
                guard let self, handoff.matches(epoch: self.documentEpoch, revision: self.revision) else { return }
                await self.importEXR(from: url)
            }
        }
    }
}

extension AppModel {
    var traceView: StudioTrace.View {
        .init(on:onionSkin,count:onionFrames,opacity:onionOpacity,settings:traceSettings)
    }

    func traceReady(_ proposal: StudioTrace.Proposal) -> Bool {
        !inputActive && !isRecording && !baking && traceView == proposal.before &&
            traceLog == proposal.originalLog && currentTime == proposal.playhead &&
            selection.boneID == proposal.bone && selection.layerID == proposal.layer
    }

    private func traceProposal(_ request: StudioTrace.Request) throws -> StudioHandoff.Kind {
        let before = traceView
        var next = before, log = traceLog
        let bone = selection.boneID, layer = selection.layerID
        func details(_ view:StudioTrace.View) -> String {
            view.describe(in:project,at:currentTime,bone:bone,layer:layer)
        }
        var record = true
        switch request {
        case .inspect: return .inspection(details(before) + "\n仅限此编辑窗口，不参与渲染。")
        case .undo:
            guard let change = log.undo.popLast(), change.after == before else {
                throw ExportError.setupFailed("没有可撤销的描摹改动，或设置已由其他操作更改。")
            }
            next = change.before; log.redo.append(change); record = false
        case .redo:
            guard let change = log.redo.popLast(), change.before == before else {
                throw ExportError.setupFailed("没有可重做的描摹改动，或设置已由其他操作更改。")
            }
            next = change.after; log.undo.append(change); record = false
        case .sampling(let mode,let count,let alpha):
            guard mode != .selectedKeys || project.bone(bone) != nil || project.layer(layer) != nil else {
                throw ExportError.setupFailed("请先选中一根骨骼或一个图层，再以选中关键帧采样。")
            }
            next.on = true; next.settings.mode = mode; next.count = count; next.opacity = alpha
        case .shift(let past,let placement):
            if past { next.settings.past = placement } else { next.settings.future = placement }
        case .side(let past,let visible):
            if past { next.settings.pastVisible = visible } else { next.settings.futureVisible = visible }
        case .power(let on): next.on = on
        }
        guard before != next else { throw ExportError.setupFailed("描摹参考已经是这个设置。") }
        if record {
            if log.undo.last?.after != before { log.undo = [] }
            log.undo.append(.init(before:before,after:next))
            log.undo = Array(log.undo.suffix(24)); log.redo = []
        }
        let explanation = "当前\n" + details(before) + "\n\n确认后\n" + details(next)
            + "\n\n只改变此窗口的参考显示，不写入动画或导出结果。"
        return .trace(.init(before:before,after:next,originalLog:traceLog,log:log,playhead:currentTime,
                            bone:bone,layer:layer,explanation:explanation))
    }
}

extension AppModel {
    var currentTrackBrowser: TimelineFinder.Window? {
        trackBrowser?.epoch == documentEpoch ? trackBrowser : nil
    }

    /// Both the touch and AI path resolve exact event times from the live
    /// document. No hidden key selection when leaving the editable timeline.
    func showTrackBrowser(_ query: TimelineFinder.Query, page:Int = 1, row:Int? = nil, event:Int? = nil) {
        guard query.valid, page > 0, !isRecording, !baking else { return }
        if let row, let event {
            guard let hit = TimelineFinder.search(in:project,query:query).row(row)?.event(event) else { return }
            pause()
            scrub(to:hit.start)
        }
        selectedKeys = []
        panel = .timeline
        deskLayout.showPanel = true
        trackBrowser = .init(epoch:documentEpoch,query:query,page:page,row:row,event:event)
    }

    func viewportReady(_ v:StudioViewport.Proposal) -> Bool {
        !inputActive && !isRecording && !baking && !isPlaying && currentTime == v.from && currentTrackBrowser?.id == v.browserID &&
            viewCenter == v.center && viewZoom == v.zoom && viewRotation == v.rotation && selectedKeys == v.keys
    }

    func toggleZeroFrame() {
        do {
            guard case .viewport(let proposal) = try viewportProposal(.zero) else { return }
            pause()
            _ = applyViewport(proposal)
        } catch { showToast(error.localizedDescription,error:true) }
    }

    private func viewportProposal(_ request:StudioViewport.Request) throws -> StudioHandoff.Kind {
        let clock = project.frameClock
        guard let count = clock.count(seconds:project.duration), (1...864000).contains(count),
              let cursor = Int(exactly:floor(currentTime*clock.rate + 1e-7)), cursor >= 0 else {
            throw ExportError.setupFailed("播放头未在有效时段内。")
        }
        let frame = min(count-1,cursor)
        var destination = currentTime
        let current = "\(clock.label) fps · 第 \(frame) 帧 / 末帧 \(count-1) · \(clock.timecode(frame)) · \(currentTime) 秒"
        func time(_ index:Int) throws -> Double {
            guard index >= 0, index < count else { throw ExportError.setupFailed("请选 0–\(count-1) 帧，未移动播放头。") }
            return clock.seconds(index)
        }
        let next:String
        switch request {
        case .tracks(let query,let page,let inspect):
            let found = TimelineFinder.search(in:project,query:query)
            guard let summary = found.summary(page,project:project) else {
                throw ExportError.setupFailed("当前检索只有 \(found.pages) 页。")
            }
            if inspect { return .inspection(summary) }
            guard !found.rows.isEmpty else { throw ExportError.setupFailed("没有匹配的轨道，保留原筛选。") }
            next = summary + "\n确认后显示时间轴筛选并清除键选择"
        case .locate(let query,let ordinal,let number):
            let found = TimelineFinder.search(in:project,query:query)
            guard let row = found.row(ordinal), let event = row.event(number) else {
                throw ExportError.setupFailed("匹配的轨道或事件不存在。请先「检索轨道 \(query.family.rawValue) \(query.text)」。")
            }
            destination = event.start
            next = "第\(ordinal)轨 \(row.title) · 第\(number)处 · \(event.detail)\n暂停并定位 \(event.position(in:project)) · \(destination) 秒，显示时间轴筛选并清除键选择"
        case .closeTracks:
            guard currentTrackBrowser != nil else { throw ExportError.setupFailed("当前未开启轨道筛选。") }
            next = "关闭本窗口的轨道筛选"
        case .inspect:
            let center = viewCenter.map { "\($0.x),\($0.y)" } ?? "跟随相机"
            let status = isPlaying ? "播放中" : "暂停"
            let loop = project.loop ? "循环" : "单次"
            return .inspection(current + "\n\(status) · \(loop) · 预览：\(project.previewRange?.label ?? "全片") · 已选 \(selectedKeys.count) 个键" +
                "\n观察中心 \(center) · ×\(viewZoom) · 旋转 \(viewRotation / Angle.deg2rad)°")
        case .seek(let target):
            destination = try time(target); next = "暂停并跳到第 \(target) 帧 · " + clock.timecode(target)
        case .step(let delta):
            let target = frame + delta
            destination = try time(target); next = "暂停并移动到第 \(target) 帧 · " + clock.timecode(target)
        case .column(let target):
            destination = try time(target)
            let count = TimelineEditing.column(in:project,rows:TimelineEditing.channels(in:project),at:destination).count
            guard count > 0 else { throw ExportError.setupFailed("该帧没有时间轴键，不改变当前选择。") }
            next = "暂停并选中第 \(target) 帧的 \(count) 个时间轴键"
        case .playback(let on): next = on ? "开始播放预览：\(project.previewRange?.label ?? "全片")，可能播放工程音频" : "暂停播放"
        case .merged(let on):
            next = on ? "合并显示当前筛选内的标量通道，保留独立关键帧" : "分别显示当前筛选内的标量通道"
        case .zero:
            if currentTime > 0 {
                destination = 0
                next = "暂存当前位置并回到零帧"
            } else {
                guard let saved = zeroReturn, saved.epoch == documentEpoch,
                      saved.time > 0, saved.time <= project.duration else {
                    throw ExportError.setupFailed("请在其他帧使用切换零帧来记住当前位置。")
                }
                destination = saved.time
                next = "返回暂存位置 \(destination) 秒"
            }
        case .fit: next = "恢复观察倍率并跟随相机"
        case .frame(let center,let zoom,let degrees): next = "观察中心 \(center.x),\(center.y) · ×\(zoom) · 旋转 \(degrees)°"
        }
        return .viewport(.init(request:request,from:currentTime,to:destination,center:viewCenter,zoom:viewZoom,
                               rotation:viewRotation,keys:selectedKeys,browserID:currentTrackBrowser?.id,explanation:current + "\n\n" + next + "。仅改变本窗口，不改工程或导出画面。"))
    }

    /// Return whether prior playback should resume after the sheet closes.
    private func applyViewport(_ proposal:StudioViewport.Proposal) -> Bool {
        switch proposal.request {
        case .tracks(let query,let page,_):
            showTrackBrowser(query,page:page)
        case .locate(let query,let ordinal,let event):
            showTrackBrowser(query,page:1+(ordinal-1)/TimelineFinder.Result.pageSize,row:ordinal,event:event)
            return false
        case .closeTracks: trackBrowser = nil
        case .merged(let on):
            mergedTimeline = on
        case .zero:
            zeroReturn = proposal.from > 0 ? (documentEpoch,proposal.from) : nil
            scrub(to:proposal.to)
            return false
        case .seek,.step:
            scrub(to:proposal.to)
            return false
        case .column:
            scrub(to:proposal.to)
            selectedKeys = TimelineEditing.column(in:project,rows:TimelineEditing.channels(in:project),at:proposal.to)
            return false
        case .playback(let on):
            if on { play() } else { pause() }
            return false
        case .frame(let center,let zoom,let degrees):
            viewCenter = center; viewZoom = zoom; viewRotation = degrees * Angle.deg2rad
        case .fit: fitView()
        case .inspect: break
        }
        return true
    }
}

// Bind the path-free planner proposal to the real export worker at the
// controller boundary. Reject drift between the wire and codec vocabularies.
extension StudioFrames {
    var recipe: FrameDeliveryRecipe? {
        guard valid, let kind = FrameFormat(rawValue:format),
              let codec = FrameProfile(rawValue:profile.rawValue), codec.supports(kind) else { return nil }
        return FrameDeliveryRecipe(format:kind, sequence:sequence, from:from, through:through,
            split:split, transparent:transparent, quality:jpegQuality ?? 92, scale:scale, profile:codec, requirePerspective:requirePerspective)
    }

    var explanation: String {
        guard let recipe else { return "图像编码不匹配，请重新指定。" }
        let range = sequence ? "第 \(from ?? 0)–\(through ?? 0) 帧（含首尾）" : "第 \(from ?? 0) 帧"
        let encoding = jpegQuality.map { "质量 \($0)" } ?? recipe.profile.label
        let alpha = (transparent || split) ? " · 去除画布底色与渐变" : ""
        let passes = split ? " · 全部组合分目录" : ""
        let view = requirePerspective ? "透视 · 现有纯色、线性或径向渐变与矢量蒙版。路径逐帧投影，渐变用分区矢量近似，保留同位置硬切色标。近裁面、精度超限、图层特效或非矢量素材会中止整组输出。\n" : ""
        return "\(view)\(format.uppercased()) · \(encoding) · \(Int(scale * 100))% · \(range)\(alpha)\(passes)，从 0 开始。仅打开设置，需手动确认生成，不会自动写入文件或分享。"
    }
}

/// A frozen render job. No PNG is persisted in chat, history or projects;
/// the sole outward destination is the explicitly confirmed pasteboard.
final class RenderedFrameCopy {
    let frame: Int
    let width: Int
    let height: Int
    let time: Double
    fileprivate let snapshot: Project
    fileprivate let playhead: Double
    fileprivate let session: UUID
    @MainActor fileprivate var previewID: UUID?

    fileprivate init(project: Project, playhead: Double, session: UUID) throws {
        // Reuse the original-size raster preflight (lens, shutter, memory,
        // rational frame clock and inclusive last frame), not a TIFF writer.
        let plan = try FrameDeliveryRecipe(format:.tiff).plan(project:project,playhead:playhead)
        frame = plan.range.lowerBound
        width = plan.width
        height = plan.height
        time = project.frameClock.seconds(plan.range.lowerBound)
        self.snapshot = project
        self.playhead = playhead
        self.session = session
    }

    struct Preview {
        fileprivate let ticket: UUID
        let id: UUID
        let png: Data
    }
}

extension AppModel {
    var canRequestFrameCopy: Bool {
        !renderQueue.isRunning && exportTask == nil && !isRecording && !baking &&
        !inputActive && !filmInstallationInProgress && !filmAgent.isRunning &&
        pictureRunID == nil && pendingStudioReview == nil && pendingStudioHandoff == nil
    }

    /// Called only by an exact local user request or the native export panel.
    func requestRenderedFrameCopy(inChat: Bool) -> String {
        guard canRequestFrameCopy else { return "请先结束当前编辑、录制、审片或导出。" }
        do {
            let job = try RenderedFrameCopy(project:project,playhead:currentTime,session:activeChatSessionID)
            let ticket = StudioHandoff(kind:.copyFrame(job),epoch:documentEpoch,revision:revision,
                                       inChat:inChat,wasPlaying:isPlaying)
            pause()
            pendingStudioHandoff = ticket
            return "请核对第 \(job.frame) 帧（\(job.width)×\(job.height)），确认前不会修改剪贴板。"
        } catch { return error.localizedDescription }
    }

    func frameCopyCurrent(_ ticket: StudioHandoff) -> Bool {
        guard case .copyFrame(let job) = ticket.kind else { return false }
        return pendingStudioHandoff?.id == ticket.id && ticket.matches(epoch:documentEpoch,revision:revision) &&
            currentTime == job.playhead && activeChatSessionID == job.session &&
            !isPlaying && !renderQueue.isRunning && exportTask == nil && !isRecording &&
            !baking && !inputActive && !filmInstallationInProgress && !filmAgent.isRunning &&
            pendingStudioReview == nil && (pictureRunID == nil || pictureRunID == ticket.id)
    }

    /// A scene transition invalidates even a previously rendered preview with
    /// the same bytes. A late worker cannot reinstate it on its way out.
    func discardFrameCopyPreview(_ ticket: StudioHandoff) {
        guard pendingStudioHandoff?.id == ticket.id, case .copyFrame(let job) = ticket.kind else { return }
        job.previewID = nil
    }

    /// Same code in the controller harness and on iOS except for the Metal
    /// boundary. The encoding, preview and final write all use one PNG.
    func prepareFrameCopy(_ ticket: StudioHandoff,
                          render: @escaping @Sendable (Project, Double, Int, Int) throws -> [UInt8]) async throws -> RenderedFrameCopy.Preview {
        try Task.checkCancellation()
        guard case .copyFrame(let job) = ticket.kind, frameCopyCurrent(ticket),
              project == job.snapshot else { throw PictureQC.Problem.stale }
        guard pictureRunID == nil else { throw PictureQC.Problem.busy }
        let previewID = UUID()
        job.previewID = previewID
        pictureRunID = ticket.id
        defer { if pictureRunID == ticket.id { pictureRunID = nil } }
        let snapshot = job.snapshot, time = job.time, width = job.width, height = job.height
        let worker = Task.detached(priority:.userInitiated) {
            try Task.checkCancellation()
            try ProjectFile.validate(snapshot)
            try Task.checkCancellation()
            let pixels = try render(snapshot,time,width,height)
            try Task.checkCancellation()
            return try SequencePNG.encode(bgra:pixels,width:width,height:height,color:.linearSRGB)
        }
        let png = try await withTaskCancellationHandler(operation:{ try await worker.value },
                                                        onCancel:{ worker.cancel() })
        try Task.checkCancellation()
        guard frameCopyCurrent(ticket), pictureRunID == ticket.id,
              job.previewID == previewID, project == snapshot else {
            throw PictureQC.Problem.stale
        }
        return RenderedFrameCopy.Preview(ticket:ticket.id,id:previewID,png:png)
    }

    /// A synchronous main-actor commit only after the user saw this ticket's
    /// exact PNG. Never schedule a delayed clipboard write on render completion.
    func commitFrameCopy(_ ticket: StudioHandoff, preview: RenderedFrameCopy.Preview,
                         foreground: Bool, write: (Data, Date) -> Void) -> Bool {
        guard foreground, ticket.id == preview.ticket, frameCopyCurrent(ticket),
              case .copyFrame(let job) = ticket.kind, pictureRunID == nil, preview.id == job.previewID,
              !chatBusy, !isPlanning, project == job.snapshot else { return false }
        job.previewID = nil
        pendingStudioHandoff = nil
        write(preview.png, Date().addingTimeInterval(300))
        let message = "已复制第 \(job.frame) 帧 PNG 到本机剪贴板，5 分钟后过期。"
        if ticket.inChat { assistantNote(message) } else { showToast(message) }
        if ticket.wasPlaying && !isPlaying { play() }
        return true
    }
}
