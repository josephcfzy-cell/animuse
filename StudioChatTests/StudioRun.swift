#if ANIMUSE_CONTROLLER_HOST
import Foundation

#if ANIMUSE_RUN_VIDEO
enum ReelRender {
    static func event(_ row:[String:Any]) {}
    static func binary(_ name:String) throws -> URL {
        for dir in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator:":") where dir.hasPrefix("/") {
            let url = URL(fileURLWithPath:String(dir)).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath:url.path) { return url }
        }
        throw CLIProblem("Missing " + name)
    }
}
#endif

/// Only the encoder is substituted. The app still resolves the local requests,
/// reads the real saved document, creates each job, computes its frame count,
/// forwards settings, verifies completed files, and assembles dependent cuts.
private struct ReviewedWorker: BatchGridChecking, @unchecked Sendable {
    let library: DocumentLibrary
    let directory: URL
    let order: [String]

    func plannedSpec(id: String, settings: BatchRenderSettings) async throws -> BatchMovieSpec {
        try BatchProjectInput(library:library,id:id,audioDirectory:directory,settings:settings).spec
    }

    func render(_ request:BatchRenderRequest, to url:URL, progress:@escaping @Sendable (Double)->Void) async throws -> BatchMovieSpec {
        let expected:BatchMovieSpec
        switch request {
        case .document(let id,let settings):
            expected = try BatchProjectInput(library:library,id:id,audioDirectory:directory,settings:settings).spec
        case .reel(let plan): expected = plan.result
        }
        #if ANIMUSE_RUN_VIDEO
        var sources = [String:URL](), aliases = [String:String]()
        for id in order {
            let pack = directory.appendingPathComponent(id+".animuse-pack")
            let hash = try ReelWorker.input(pack).1
            aliases[id] = hash; sources[hash] = pack
        }
        let worker = ReelWorker(sources:sources,orderedIDs:order.compactMap { aliases[$0] },
                                ffmpeg:try ReelRender.binary("ffmpeg"),ffprobe:try ReelRender.binary("ffprobe"))
        var adapted = request
        if case .document(let id,let settings) = request {
            guard let key = aliases[id] else { throw BatchRenderProblem.invalidSource }
            adapted = .document(id:key,settings:settings)
        }
        let actual = try await worker.render(adapted,to:url,progress:progress)
        guard actual == expected else { throw BatchRenderProblem.badMedia }
        #else
        try Task.checkCancellation()
        // Sentinel bytes exercise atomic publication only, not an MP4 encode.
        try Data("queue-state-fixture".utf8).write(to:url)
        #endif
        return expected
    }
}

extension StudioChatTests {
    @MainActor static func studioRunCases(viaTools:Bool = false) async throws {
        let start = total, failed = failures.count
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("review-" + UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:dir) }
        let library = DocumentLibrary(directory:dir)
        let vm = AppModel()
        vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
        vm.docID = "project-under-test"
        let initial = vm.project
        func source(_ name:String, color:String) -> Project {
            var p = Project(name:name)
            p.canvasWidth = 224; p.canvasHeight = 128; p.duration = 1; p.fps = 24
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.circle(center:.init(64,64),r:25))])
            var layer = Layer(name:"光点",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
            layer.anim.x.setKey(time:0,value:0); layer.anim.x.setKey(time:1,value:80)
            p.layers = [layer]
            return p
        }
        var docs = [DocumentLibrary.Handle]()
        for (i,title) in ["片头","片尾"].enumerated() {
            let handle = DocumentLibrary.draft(name:title)
            var p = source(title,color:i == 0 ? "#ED643B" : "#2671D9")
            let wave = dir.appendingPathComponent("tone-\(i).wav")
            let hz = i == 0 ? 330.0 : 660.0
            let pcm:[Float] = (0..<48000).map { t in Float(0.28 * sin(2 * Double.pi * hz * Double(t) / 48000)) }
            try VoiceSamples.writeWAV(wave,samples:pcm,sampleRate:48000)
            p.audio = AudioTrack(fileName:wave.lastPathComponent,displayName:"节拍",duration:1)
            try library.save(p,to:handle)
            try ProjectPack.save(p,audioURL:wave,to:dir.appendingPathComponent(handle.id+".animuse-pack"))
            docs.append(handle)
        }
        let queue = BatchRenderQueue(directory:dir.appendingPathComponent("Exports"),worker:ReviewedWorker(library:library,directory:dir,order:docs.map(\.id)))
        vm.studioRunTestLibrary = library; vm.studioRunTestQueue = queue
        func ask(_ s:String, chat:Bool = true) async throws -> (StudioHandoff,StudioRun.Approval) {
            var input = s
            if viaTools {
                let local = s.hasPrefix("智能编排：") ? "reverse" : s
                guard let n = DispatchFixture.examples.firstIndex(where:{ $0.local == local }) else {
                    check(false,"No dispatch mapping: " + s); throw StudioDispatch.Problem.invalid
                }
                DispatchFixture.configure(vm,n)
                input = DispatchFixture.examples[n].prompt
                if local == "reverse" || n == 6 {
                    // The real, approved MP4 queue and scoped link also go
                    // through one ordinary sentence with no command prefix.
                    input = String(input.dropFirst(5))
                }
            }
            if chat { await vm.sendChat(input) } else { await vm.generateAnimation(input,inChat:false) }
            guard let handoff = vm.pendingStudioHandoff, case .studioRun(let item) = handoff.kind else {
                check(false,"24 missing approval \(s): \(vm.chatMessages.last?.text ?? "") / \(vm.notices.last ?? "")")
                throw StudioRun.Problem.missing
            }
            check(handoff.inChat == chat && item.state == .ready && vm.lookupCount == 0,"review without model discovery \(s)")
            check(item.review.details.hasPrefix("云端工具提案") == viaTools,"review identifies its source \(s)")
            return (handoff,item)
        }
        func wait() async throws {
            for _ in 0..<6000 {
                if !queue.isRunning { return }
                try await Task.sleep(nanoseconds:10_000_000)
            }
            throw BatchRenderProblem.output
        }
        if viaTools {
            try await dispatchCases(vm,queue:queue)
            _ = queue.addDocument(id:docs[0].id,title:"片头")
            let (pending,review) = try await ask("开始渲染队列")
            check(review.review.batch?.indices == [0] && !queue.isRunning,"dispatch only proposes start")
            vm.finishStudioHandoff(pending,confirm:false)
            queue.clear()
        }
        let exact = "批量导出 片头、片尾 合片 有声 分段5秒"
        for bad in ["不要批量导出 片头、片尾","批量导出 片头、片尾；上传","批量导出 片头、片尾 半尺寸 原尺寸",
                    "批量导出 片头、片尾 逐段：0静音","批量导出 片头、片尾 逐段：01半尺寸",
                    "批量导出 片头、片尾 逐段：2半尺寸、2静音","批量导出 片头、片尾 合片 逐段：3静音",
                    "批量导出 片头、片尾 静音 逐段：1有声","批量导出 片头、片尾 逐段：2半尺寸、",
                    "批量导出 片头、片尾 分段601秒","批量导出 片头、../片尾","批量导出 未命名、片尾",
                    "刷新第0个引用","引用工程《../片头》","刷新全部引用并导出","批量导出 片头、片尾 静音 有声",
                    "批量导出 片头、片尾 合片 合片","重排渲染队列第2段","刷新第2个引用"] {
            await vm.sendChat(bad)
            check(vm.pendingStudioHandoff == nil && vm.lookupCount == 0 && queue.jobs.isEmpty && vm.exportRequests.isEmpty &&
                  vm.project == initial && !vm.history.canUndo,"24 rejected before planner \(bad)")
            if let handoff = vm.pendingStudioHandoff { vm.finishStudioHandoff(handoff,confirm:false) }
        }
        if case .batch(.named(let names),_) = StudioRun.request("批量导出 雾  港、林 海 合片") {
            check(names == ["雾  港","林 海"],"24 preserve internal title whitespace")
        } else { check(false,"24 whitespace in a local title") }
        let other = DocumentLibrary.draft(name:"片尾")
        try library.save(source("片尾",color:"#AAAFFF"),to:other)
        await vm.sendChat(exact)
        check(vm.pendingStudioHandoff == nil && vm.chatMessages.last?.text.contains("重名") == true,"24 duplicate title")
        try library.delete(id:other.id,matching:other)
        let (cancel,_) = try await ask("请帮我把《片头》和《片尾》批量导出成有声合片")
        vm.finishStudioHandoff(cancel,confirm:false); await vm.approveStudioRun(cancel)
        check(queue.jobs.isEmpty && !queue.isRunning && !fm.fileExists(atPath:dir.appendingPathComponent("Exports").path),"24 cancel/replay")
        let (forged,_) = try await ask(exact,chat:false)
        vm.finishStudioHandoff(forged,confirm:true,selectedFile:dir)
        check(queue.jobs.isEmpty && !queue.isRunning,"24 generic approve and arbitrary URL cannot bypass")
        let (stale,staleItem) = try await ask(exact)
        let before = try library.open(id:docs[1].id).0
        try library.save(before,to:docs[1])
        await vm.approveStudioRun(stale)
        if case .finished(_,true) = staleItem.state { check(queue.jobs.isEmpty,"24 source replacement invalidates") }
        else { check(false,"24 unexpected stale source success") }
        vm.finishStudioHandoff(stale,confirm:false)
        let (busy,_) = try await ask(exact)
        vm.isRecording = true; await vm.approveStudioRun(busy); vm.isRecording = false
        check(queue.jobs.isEmpty && !queue.isRunning,"24 recording after prompt")
        vm.finishStudioHandoff(busy,confirm:false)
        let (drift,_) = try await ask(exact)
        _ = queue.addDocument(id:docs[0].id,title:"额外任务")
        await vm.approveStudioRun(drift)
        check(queue.jobs.count == 1 && !queue.isRunning,"24 queue changed, no edit")
        queue.clear(); vm.finishStudioHandoff(drift,confirm:false)
        let (gate,approval) = try await ask("智能编排：" + exact)
        check(approval.review.batch?.indices == [0,1,2] && approval.review.batch?.settings.segmentSeconds == 5 &&
              approval.review.sources.count == 2 && queue.jobs.isEmpty,"24 frozen plan before consent")
        await vm.approveStudioRun(gate); await vm.approveStudioRun(gate)
        try await wait()
        func completed() -> [BatchMovie] {
            queue.jobs.compactMap { if case .completed(let m) = $0.state { return m }; return nil }
        }
        let files = completed()
        if files.count != 3 { print("24 worker failure \(queue.jobs)") }
        guard files.count == 3 else { throw BatchRenderProblem.output }
        check(files.map(\.spec.frames) == [24,24,48] && files.allSatisfy { $0.spec.hasAudio && $0.spec.width == 224 } &&
              Set(files.map(\.url)).count == 3 && queue.jobs[2].isReel,"24 actual queue and ordered matter")
        check(vm.chatMessages.last?.text.contains("3/3") == true && vm.project == initial && !vm.history.canUndo,
              "24 completion receipt, no active editor writes")
        vm.finishStudioHandoff(gate,confirm:false)
        await vm.sendChat("重新渲染第2段 静音")
        check(vm.pendingStudioHandoff == nil && completed() == files,"24 no retained hidden audio on partial silent reel")
        let (redo,item) = try await ask("重新渲染第2段",chat:false)
        check(item.review.entries.count == 3 && item.review.entries[0].contains("复用"),"24 show preserved segment in review")
        check(item.review.batch?.indices == [1,2] && item.review.sources.count == 1,"24 dependent reel only")
        await vm.approveStudioRun(redo); try await wait()
        let next = completed()
        check(next.count == 3 && next[0].url == files[0].url && next[1].url != files[1].url &&
              next[2].url != files[2].url && files.allSatisfy { fm.fileExists(atPath:$0.url.path) },"24 original intact")
        vm.finishStudioHandoff(redo,confirm:false)
        let (repeatAll,_) = try await ask("整批重新渲染 半尺寸 静音")
        await vm.approveStudioRun(repeatAll); try await wait()
        let mini = completed()
        check(mini.count == 3 && mini.allSatisfy { $0.spec.width == 112 && !$0.spec.hasAudio } &&
              mini.last?.spec.frames == 48,"24 full replay settings and audio")
        vm.finishStudioHandoff(repeatAll,confirm:false)
        #if ANIMUSE_RUN_VIDEO
        if let out = ProcessInfo.processInfo.environment["ANIMUSE_STUDIO_RUN_OUTPUT"] {
            let folder = viaTools ? URL(fileURLWithPath:out).appendingPathComponent("dispatch") : URL(fileURLWithPath:out)
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            for (run,group) in [files,next,mini].enumerated() {
                for (i,movie) in group.enumerated() {
                    try fm.copyItem(at:movie.url,to:folder.appendingPathComponent("take\(run)-\(i).mp4"))
                }
            }
        }
        #endif
        let (stop,_) = try await ask("整批重新渲染")
        await vm.approveStudioRun(stop)
        vm.finishStudioHandoff(stop,confirm:false); try await wait()
        check(queue.jobs.allSatisfy({ $0.state == .cancelled }),"24 stop all")
        let (retry,_) = try await ask("重试未完成渲染")
        await vm.approveStudioRun(retry); try await wait()
        check(completed().count == 3,"24 retry unfinished and dependent reel")
        vm.finishStudioHandoff(retry,confirm:false)
        let pair = "批量导出 片头、片头 有声 逐段：1原尺寸、2半尺寸静音"
        let keep = completed()
        let (skip,proposal) = try await ask(pair)
        check(proposal.review.sources.count == 1 && proposal.review.entries.count == 2 &&
              proposal.review.entries[0].contains("原尺寸（本段）") && proposal.review.entries[0].contains("保留已有音轨") &&
              proposal.review.entries[1].contains("半尺寸（本段）") && proposal.review.entries[1].contains("本段静音"),
              "two explicit outputs, one saved source, exact agent readback")
        vm.finishStudioHandoff(skip,confirm:false)
        await vm.approveStudioRun(skip)
        check(completed() == keep,"cancelling proxy pair preserves earlier queue")
        let (masterProxy,_) = try await ask(pair)
        await vm.approveStudioRun(masterProxy); try await wait()
        let variants = completed()
        guard variants.count == 2 else { throw BatchRenderProblem.output }
        check(variants.map(\.spec.width) == [224,112] && variants.map(\.spec.height) == [128,64] &&
              variants.map(\.spec.hasAudio) == [true,false] && queue.jobs[0].id != queue.jobs[1].id &&
              queue.jobs[0].source == queue.jobs[1].source,"same document, independent full sound master and silent proxy")
        vm.finishStudioHandoff(masterProxy,confirm:false)
        await vm.sendChat("重新渲染第2段 逐段：1静音")
        check(vm.pendingStudioHandoff == nil && completed() == variants,"cannot retarget retained row on redo")
        let (resize,changes) = try await ask("整批重新渲染 逐段：2原尺寸")
        check(changes.review.entries[1].contains("本段静音"),"size change explicitly preserves row mute")
        await vm.approveStudioRun(resize); try await wait()
        let resized = completed()
        check(resized.map(\.spec.width) == [224,224] && resized.map(\.spec.hasAudio) == [true,false],"retained mute applied")
        vm.finishStudioHandoff(resize,confirm:false)
        let (reset,defaulted) = try await ask("重新渲染第2段 逐段：2跟随队列")
        check(defaulted.review.entries.count == 1 && defaulted.review.entries[0].contains("保留已有音轨"),
              "audio restoration visible on reset")
        await vm.approveStudioRun(reset); try await wait()
        check(completed().map(\.spec.hasAudio) == [true,true] && completed().first == resized.first,
              "reset only selected clip; preserve unselected master")
        vm.finishStudioHandoff(reset,confirm:false)
        let (different,_) = try await ask("批量导出 片头、片尾 合片 有声 逐段：2静音")
        await vm.approveStudioRun(different); try await wait()
        let mixed = completed()
        check(mixed.map(\.spec.hasAudio) == [true,false,true] && mixed.map(\.spec.frames) == [24,24,48],
              "a muted occurrence keeps its entire interval in the joined film")
        vm.finishStudioHandoff(different,confirm:false)
        #if ANIMUSE_RUN_VIDEO
        if let out = ProcessInfo.processInfo.environment["ANIMUSE_STUDIO_RUN_OUTPUT"] {
            let folder = viaTools ? URL(fileURLWithPath:out).appendingPathComponent("dispatch") : URL(fileURLWithPath:out)
            for (i,movie) in (variants + mixed).enumerated() {
                try fm.copyItem(at:movie.url,to:folder.appendingPathComponent("row\(i).mp4"))
            }
        }
        #endif
        queue.prepareAgain()
        let (driftOptions,driftReview) = try await ask("开始渲染队列")
        check(queue.setItemOptions(.init(halfSize:true),for:queue.jobs[0].id),"manual row change while reviewing")
        await vm.approveStudioRun(driftOptions)
        if case .finished(_,true) = driftReview.state {
            check(!queue.isRunning && queue.jobs.allSatisfy { $0.state == .pending },"stale per-row settings refused")
        } else { check(false,"per-row settings changed without stale rejection") }
        vm.finishStudioHandoff(driftOptions,confirm:false)
        queue.clear()
        let remote = DocumentLibrary.draft(name:"布景")
        var sourceOne = source("布景",color:"#78BB88")
        try library.save(sourceOne,to:remote)
        let (firstLink,_) = try await ask("引用工程《布景》")
        await vm.approveStudioRun(firstLink)
        guard let link = vm.project.linkedSceneList.first, let lid = link.layers[sourceOne.layers[0].id] else {
            check(false,"24 attach did not create reference: \(vm.chatMessages.last?.text ?? "")"); throw StudioRun.Problem.missing
        }
        let linked = vm.project
        check(vm.history.undoStack.count == 1 && link.sourceID == remote.id,"24 attach creates real editable link")
        sourceOne.layers[0].name = "换色的光点"
        try library.save(sourceOne,to:remote)
        let (cancelLink,_) = try await ask("刷新全部引用")
        vm.finishStudioHandoff(cancelLink,confirm:false); await vm.approveStudioRun(cancelLink)
        check(vm.project == linked && vm.history.undoStack.count == 1,"24 cancel refresh")
        let (updateLink,_) = try await ask("刷新第1个引用")
        await vm.approveStudioRun(updateLink); await vm.approveStudioRun(updateLink)
        check(vm.history.undoStack.count == 2 && vm.project.layer(lid)?.name == sourceOne.layers[0].name &&
              vm.project.linkedSceneList[0].id == link.id && vm.pendingStudioHandoff == nil,"24 instant refresh and stable layer")
        let saved = dir.appendingPathComponent("reopened.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:nil,to:saved)
        let opened = try ProjectPack.load(Data(contentsOf:saved)).0
        check(opened == vm.project,"24 reference survives package")
        vm.undo(); check(vm.project == linked,"24 reference undo restores precisely")
        let nested = DocumentLibrary.draft(name:"场景")
        var scene = source("场景",color:"#8074EE")
        try LinkedScenes.attach(source:sourceOne,sourceID:remote.id,hostID:nested.id,to:&scene)
        try library.save(scene,to:nested)
        let (secondLink,_) = try await ask("引用工程《场景》",chat:false)
        await vm.approveStudioRun(secondLink)
        let attached = vm.project
        check(attached.linkedSceneList.count == 2 && attached.linkedSceneList.last?.dependencyList.count == 1,"24 nested link approved by name")
        sourceOne.layers[0].name = "远山"
        try library.save(sourceOne,to:remote)
        let (all,allItem) = try await ask("逐级刷新全部引用")
        check(allItem.review.entries.count == 3 && allItem.review.sources.count == 2 &&
              allItem.review.entries.joined().contains(remote.id),"24 all and only listed local dependencies")
        await vm.approveStudioRun(all)
        check(vm.project.layers.filter { $0.name == "远山" }.count == 2 &&
              vm.project.layer(lid)?.name == "远山","24 atomic nested update")
        check(try library.open(id:nested.id).0 == scene,"24 linked source never written")
        vm.undo(); check(vm.project == attached,"24 one undo of all links")
        let (driftLink,_) = try await ask("刷新全部引用")
        try library.save(sourceOne,to:remote)
        await vm.approveStudioRun(driftLink)
        check(vm.project == attached && vm.lookupCount == 0 && vm.exportRequests.isEmpty,"24 change in a dependency cancels the full merge")
        vm.finishStudioHandoff(driftLink,confirm:false)
        let newSource = DocumentLibrary.draft(name:"布景副本")
        var fork = sourceOne
        fork.layers[0].name = "青峰"
        fork.layers.append(source("树",color:"#07A673").layers[0])
        try library.save(fork,to:newSource)
        let (select,scope) = try await ask("引用工程《布景副本》的图层《青峰》")
        check(scope.review.sources.count == 1 && scope.review.entries.first?.contains("青峰") == true,"24 scope visible")
        await vm.approveStudioRun(select)
        let scoped = vm.project.linkedSceneList.last
        check(scoped?.sourceLayerID == fork.layers[0].id && scoped?.layers.count == 1 &&
              scoped?.layers[fork.layers[1].id] == nil,"24 single root only")
        vm.undo(); check(vm.project == attached,"24 restore before scope")
        let (reject,_) = try await ask("引用工程《布景副本》的图层《湖面》")
        await vm.approveStudioRun(reject)
        check(vm.project == attached,"24 missing scoped title never widens to whole scene")
        vm.finishStudioHandoff(reject,confirm:false)
        let (unsafe,_) = try await ask("重新关联第1个引用到《片尾》")
        await vm.approveStudioRun(unsafe)
        check(vm.project == attached,"24 unrelated source rejected")
        vm.finishStudioHandoff(unsafe,confirm:false)
        let (relink,relinkReview) = try await ask("重新关联第1个引用到《布景副本》")
        check(relinkReview.review.sources.map(\.id) == [newSource.id],"24 relink only reads approved replacement")
        await vm.approveStudioRun(relink)
        let relinked = vm.project
        check(relinked.linkedSceneList.first?.sourceID == newSource.id &&
              relinked.layer(lid)?.name == "青峰" && relinked.linkedSceneList.first?.id == link.id,"24 stable local IDs after relink")
        let (release,releaseReview) = try await ask("解除第1个引用")
        check(releaseReview.review.sources.isEmpty,"24 unlink local only")
        await vm.approveStudioRun(release)
        check(vm.project.linkedSceneList.count == 1 && vm.project.layer(lid)?.name == "青峰","24 editable snapshot retained")
        vm.undo(); check(vm.project == relinked,"24 relink restored")
        vm.undo(); check(vm.project == attached,"24 original restored")
        #if ANIMUSE_RUN_VIDEO
        let boundary = "real FFmpeg/Cairo host MP4"
        #else
        let boundary = "state-only worker, no MP4"
        #endif
        print("Reviewed batch and references (\(viaTools ? "provider tools" : "local")): \(total-start-(failures.count-failed))/\(total-start) (\(boundary), no Apple SDK).")
    }
}
#endif
