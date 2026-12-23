#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Only the platform decoder is substituted. This adapter decodes actual
/// selected MOV bytes using a deterministic synthetic fixture; ffmpeg and
/// Process never compile into Animuse. No network or provider key is used.
enum MovieFixtureHost {
    static let audioDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    static func run(_ args:[String]) throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath:"/usr/bin/env")
        child.arguments = ["python3","-B","MovieClipTests/movie.py"] + args
        try child.run(); child.waitUntilExit()
        guard child.terminationStatus == 0 else { throw StudioMedia.Issue.format }
    }
    static func decode(_ input:PortableMediaFiles.Snapshot,plan:StudioMovie.Schedule,sound:Bool) async throws -> StudioMovie.Decode {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:temp) }
        let source = plan.source
        guard source.frameClock.label == "24000/1001",source.sourceFrame(plan.window.last) < 18 else {
            throw StudioMovie.Problem.range
        }
        try input.bytes.write(to:temp.appendingPathComponent("fixture.mov"))
        try run(["decode",temp.path,plan.reel == nil ? "pixels":"skip",sound ? "audio":"skip"])
        var result = StudioMovie.Decode()
        if plan.reel == nil {
            for i in 0..<source.count {
                let name = String(format:"image-%02d.png",source.sourceFrame(i))
                let png = try StudioMedia.PNG(Data(contentsOf:temp.appendingPathComponent(name)))
                result.frames.append(.init(name:"画面 \(i)",pngBase64:png.bytes.base64EncodedString(),
                                           width:Double(png.width),height:Double(png.height)))
            }
        }
        if sound {
            let data = try Data(contentsOf:temp.appendingPathComponent("stereo.pcm"))
            guard data.count == 18*2002*4 else { throw StudioMovie.Problem.audio }
            var pcm = try StudioMovie.PCM(plan.pcmRange)
            for i in stride(from:0,to:data.count,by:4096) {
                try pcm.add(data.subdata(in:i..<min(i+4096,data.count)),frame:i/4)
            }
            result.pcm = pcm
        }
        return result
    }
}

extension StudioChatTests {
    static let moviePrompts:[(String,String,StudioMovie)] = [
        ("movie","请导入无声电影，取第3到14帧，放到第5帧，正放100%",
         .init(mode:.movie,slot:0,first:3,last:14,destination:5,percent:100)),
        ("movieSound","导入有声电影，取3到14帧，放到5帧，正放100%",
         .init(mode:.movieSound,slot:0,first:3,last:14,destination:5,percent:100)),
        ("videoCut","麻烦帮我重剪视频1，取第2到9帧，放到第8帧，倒放50%",
         .init(mode:.videoCut,slot:1,first:2,last:9,destination:8,percent:-50)),
        ("videoSync","请音画重剪1，取第2到9帧，放到第8帧，倒放50%",
         .init(mode:.videoSync,slot:1,first:2,last:9,destination:8,percent:-50))
    ]

    @MainActor static func movie13Cases(session:URLSession) async throws {
        let base = total, startFailures = failures.count, host = MovieFixtureHost.self
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        let proof = performanceFolder?.appendingPathComponent("L22-Movie",isDirectory:true) ?? temp
        let files = host.audioDirectory
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false)
        try FileManager.default.createDirectory(at:proof,withIntermediateDirectories:true)
        try FileManager.default.createDirectory(at:files,withIntermediateDirectories:false)
        defer {
            try? FileManager.default.removeItem(at:temp)
            try? FileManager.default.removeItem(at:files)
        }
        try host.run(["make",temp.path])
        let movie = temp.appendingPathComponent("fixture.mov"), silent = temp.appendingPathComponent("silent.mov")
        let raw = try Data(contentsOf:temp.appendingPathComponent("tone.raw"))
        try Data(contentsOf:movie).write(to:proof.appendingPathComponent("source.mov"))
        var p = Project(name:"电影剪辑")
        p.canvasWidth = 160; p.canvasHeight = 100; p.transparentBackground = true
        try p.setFrameRate(numerator:24_000,denominator:1001)
        p.duration = p.frameClock.seconds(26)
        let clock = p.frameClock
        let messages = [
            "导入无声电影 源3到14帧 放到5帧 正放100%",
            "导入有声电影 源3到14帧 放到5帧 正放100%",
            "重剪视频 1 源2到9帧 放到8帧 倒放50%",
            "音画重剪 1 源2到9帧 放到8帧 倒放50%"
        ]
        func fileCount() throws -> Int { try FileManager.default.contentsOfDirectory(atPath:files.path).count }
        func restored(_ value:Project,_ name:String) throws -> Project {
            let url = proof.appendingPathComponent(name+".animuse-pack")
            try ProjectPack.save(value,audioURL:nil,to:url,sourceDirectory:files)
            let back = try ProjectPack.loadSources(Data(contentsOf:url))
            check(back.project == value,name+" exact pack reopen")
            check(back.sources.count == (value.audioArrangement?.fileClips.count ?? 0),name+" source count")
            for (entry,bytes) in back.sources {
                check(try Data(contentsOf:files.appendingPathComponent(entry)) == bytes,name+" stereo bytes retained")
            }
            return back.project
        }
        let manifest = StudioInventory.manifest(p)
        for (i,(label,prompt,edit)) in moviePrompts.enumerated() {
            let expect = edit.action
            let local = try await builtin(prompt,p)
            check(local.actions == [expect] && StudioDiscovery.localPlan(prompt) == nil,"L22 provider grammar "+label)
            check(try await builtin(messages[i],p).actions == [expect],"L22 local exact "+label)
            check(manifest.contains(label) && StudioDeviceBrief.make(prompt:prompt,context:PlannerContext(project:p))?.instructions.contains(label) == true,"L22 device contract "+label)
            for provider in [CloudProvider.openAI,.anthropic] {
                let model = CloudPlanner(baseURL:"https://example.invalid/media11-\(label)/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
                let answer = try await model.plan(prompt:prompt,context:PlannerContext(project:p))
                let tx = PreparedPlan.baked(answer, project: p, at: 0)
                check(answer.actions == [expect] && tx.effects == [expect] && tx.editedProject == nil,
                      "L22 \(provider) typed operation "+label)
                let other = try await model.plan(prompt:moviePrompts[(i+1)%4].1,context:PlannerContext(project:p))
                check(other.actions.isEmpty,"L22 no source/slot/audio substitution "+label)
            }
            var payload = try JSONSerialization.jsonObject(with:JSONEncoder().encode(expect)) as! [String:Any]
            for key in StudioMedia.required(label) {
                var invalid = payload; invalid.removeValue(forKey:key.rawValue)
                let text = String(decoding:try JSONSerialization.data(withJSONObject:[invalid]),as:UTF8.self)
                check((try? PlanParser.parse(text)) == nil,"L22 missing \(key) "+label)
            }
            payload["path"] = "/tmp/private.mov"
            let injected = String(decoding:try JSONSerialization.data(withJSONObject:[payload]),as:UTF8.self)
            check((try? PlanParser.parse(injected)) == nil,"L22 no path "+label)
            var forged = expect; forged.text = "https://example.invalid/private.mov"
            check(StudioMedia.decode(forged) == nil,"L22 reject unrelated parameter "+label)
        }
        let vm = AppModel()
        vm.project = p; vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
        for bad in ["重剪视频 0 源2到9帧 放到0帧 倒放50%","导入有声电影 源0到180帧 放到0帧 正放50%",
                    "导入无声电影 源8到6帧 放到0帧 正放100%","导入无声电影 源0到1帧 放到0帧 正放0%",
                    "不要导入有声电影 源0到5帧 放到0帧 正放100%",messages[1]+" /tmp/fixture.mov",messages[0]+"；然后保存"] {
            await vm.sendChat(bad)
            check(vm.pendingStudioHandoff == nil && vm.project == p && vm.lookupCount == 0,"L22 reject "+bad)
            if let ticket = vm.pendingStudioHandoff { vm.finishStudioHandoff(ticket,confirm:false) }
        }
        for withAudio in [false,true] {
            let index = withAudio ? 1 : 0, label = withAudio ? "sound" : "picture"
            if withAudio { await vm.sendChat(messages[index]) }
            else { await vm.generateAnimation(messages[index],inChat:false) }
            guard let ticket = vm.pendingStudioHandoff, case .media(let request) = ticket.kind else {
                check(false,"L22 missing import ticket "+label); return
            }
            check(request.movie == moviePrompts[index].2 && vm.project == p && !vm.history.canUndo && vm.lookupCount == 0,"L22 local read gate "+label)
            let originalCount = try fileCount()
            for invalid in [[],[movie,movie],[URL(string:"https://example.invalid/m.mov")!]] {
                check((try? await vm.stageMedia(ticket,files:invalid)) == nil,"L22 reject nonlocal or multi")
            }
            if withAudio {
                check((try? await vm.stageMedia(ticket,files:[silent])) == nil && vm.project == p,"L22 missing audio rejects whole edit")
            }
            let staged = try await vm.stageMedia(ticket,files:[movie])
            check(try fileCount() == originalCount && vm.project == p && staged.previewTime == clock.seconds(5),"L22 silent staging "+label)
            vm.scrub(to:0.03)
            check((try? vm.acceptMedia(ticket,review:staged)) == nil && vm.project == p,"L22 stale playhead "+label)
            vm.scrub(to:0)
            try vm.acceptMedia(ticket,review:staged)
            let imported = try restored(vm.project,label+"-import")
            guard let reel = StudioMovie.reels(in:imported).first, let samples = reel.mediaSamples else {
                check(false,"L22 no imported video"); return
            }
            check(samples.originFrame == 3 && samples.count == 12 && samples.sourceFrame(11) == 14 && samples.frameClock == clock,"L22 exact original ticks "+label)
            check(vm.history.undoStack.count == 1 && vm.currentTime == clock.seconds(5),"L22 one import transaction "+label)
            if withAudio {
                let expected = raw.subdata(in:3*2002*4..<15*2002*4)
                check(staged.movieStem?.wav.dropFirst(44) == expected,"L22 exact selected stereo interval")
                check(imported.audio == nil && imported.audioArrangement?.needsRender == true,"L22 cannot overwrite master")
                check(imported.audioArrangement?.clips.first?.start == clock.seconds(5),"L22 aligned import stem")
                check(try fileCount() == originalCount+1,"L22 commit created one stem")
                await vm.sendChat(messages[2])
                check(vm.pendingStudioHandoff == nil && vm.project == imported,"L22 refusing silent re-cut on a paired track")
            }
            let clipIndex = 2+index
            if withAudio { await vm.sendChat(messages[clipIndex]) }
            else { _ = vm.presentStudioHandoff(moviePrompts[clipIndex].2.action,inChat:false) }
            guard let editTicket = vm.pendingStudioHandoff else { check(false,"L22 no cut ticket "+label); return }
            let choices = withAudio ? [movie] : []
            if withAudio { check((try? await vm.stageMedia(editTicket,files:[silent])) == nil,"L22 wrong movie refused") }
            else { check((try? await vm.stageMedia(editTicket,files:[movie])) == nil,"L22 local trim cannot open files") }
            let candidate = try await vm.stageMedia(editTicket,files:choices)
            check(vm.project == imported && vm.history.undoStack.count == 1,"L22 trim no mutation while reviewing "+label)
            try vm.acceptMedia(editTicket,review:candidate)
            let recut = try restored(vm.project,label+"-reverse")
            guard let edited = recut.layer(reel.id) else { check(false,"L22 missing maintained ID"); return }
            check(recut.assets == imported.assets && reel.anim == edited.anim && reel.childIDs == edited.childIDs,"L22 no rebake or source-key damage "+label)
            let readback = StudioMedia.inspect(recut)
            check(readback.contains("2到9 倒放50.0%") && !readback.contains("fixture.mov"),"L22 pathless readback "+label)
            check(StudioReadback.lane(edited,in:recut)?.contains("samples=2...9/12 reverse") == true,"L22 source window in planner state")
            let current = moviePrompts[clipIndex].2
            check((try? current.schedule(in:recut)) == nil,"L22 idempotent no duplicate")
            let exposures = try MotionTracking.previewPNG(sourceID:edited.id,index:0,in:recut)
            check(exposures.base64EncodedString() == imported.assets[9].pngBase64,"L22 first tracking seed sees actual reverse exposure")
            for frame in 0..<26 {
                let pose = Pose(project:recut,time:clock.seconds(frame))
                let expected = (8..<24).contains(frame) ? 9-(frame-8)/2 : nil
                let shown = recut.layers.filter { $0.kind == .image && pose.isVisible($0) }.compactMap(\.sourceSample)
                check(shown == (expected.map { [$0] } ?? []),"L22 \(label) displayed ordinal f\(frame)")
            }
            var adjusted = recut
            let fixed = try ProjectFile.decode(JSONEncoder().encode(adjusted))
            check(fixed == adjusted,"L22 document round trip")
            if withAudio {
                guard let mix = recut.audioArrangement, let old = imported.audioArrangement?.clips.first, let stem = mix.clips.first else {
                    check(false,"L22 missing mixer"); return
                }
                check(stem.id == old.id && stem.source.fileName != old.source.fileName && stem.start == clock.seconds(8),"L22 same stem new immutable source and position")
                check(stem.source.duration == Double(16*2002)/48000 && stem.source.fileName == candidate.movieStem?.name,"L22 exact reversed 50% sound duration")
                check(recut.layers.contains { $0.stageLane?.clip == stem.id } && edited.stageLane?.playback?.window?.sound == stem.id,"L22 lane and stem identity")
                try playback13(recut,root:files,proof:proof)
                let request = "时间块 " + reel.name + " 移动音画 3帧"
                let local = try await builtin(request,recut)
                let signed = StudioActions.checkedModelPlan(local,prompt:request)
                check(signed.actions.count == 1 && signed.actions.first?.preset == "sequence_layer" &&
                      signed.actions.first?.shape == "sync" && signed.actions.first?.from == 3,"T11 explicit paired cut")
                check(StudioActions.checkedModelPlan(local,prompt:"时间块 " + reel.name + " 移动单层 3帧").actions.isEmpty,
                      "T11 cannot silently include a stem")
                let answer = await PreparedPlan.prepareForEditor(signed,project:recut,at:0)
                let epoch = UUID()
                var undo = History()
                guard let review = StudioReview(answer,original:recut,epoch:epoch,revision:1,request:request,
                                                at:0,inChat:true,wasPlaying:false) else {
                    check(false,"T11 missing paired review"); return
                }
                check(review.initialTime == clock.seconds(3) && answer.effects.isEmpty,"T11 review new in-point")
                check(review.accept(current:recut,time:0,epoch:epoch,revision:2,history:&undo) == nil && !undo.canUndo,
                      "T11 stale edit refused")
                guard let result = review.accept(current:recut,time:0,epoch:epoch,revision:1,history:&undo) else {
                    check(false,"T11 commit refused"); return
                }
                let replay = try restored(result,"sound-move")
                check(replay.layer(reel.id)?.stageLane?.span?.start == clock.seconds(3) &&
                      replay.audioArrangement?.clips.first?.start == clock.seconds(3) &&
                      replay.audioArrangement?.clips.first?.source == stem.source &&
                      replay.assets == recut.assets && replay.audio == recut.audio,"T11 reopened stem and picture")
                check(undo.undo(current:replay,time:0)?.0 == recut && undo.redo(current:recut,time:0)?.0 == replay,
                      "T11 paired one undo/redo")
                try await paired16(recut,expected:replay,reel:reel,files:files,proof:proof,session:session)
                var routed = imported
                try routed.audioArrangement?.editBus(.create(slot:5,name:"电影原声"))
                if let id = routed.audioArrangement?.bus(slot:5)?.id {
                    try routed.audioArrangement?.editBus(.route(clip:old.id,to:id))
                    try routed.audioArrangement?.editBus(.update(id,.automate(.pan,.set(.init(sample:180,value:-0.2,curve:.linear)))))
                    let updated = try await current.stage(files:[movie],in:routed).proposed
                    check(updated.audioArrangement?.clips.first?.busID == id &&
                          updated.audioArrangement?.busList == routed.audioArrangement?.busList &&
                          updated.audioArrangement?.clips.first?.source != old.source,"S04/L22 re-cut keeps live routing and project-clock curves")
                } else { check(false,"S04/L22 source unavailable") }
                var conflict = imported
                conflict.audioArrangement?.clips[0].start = 0
                check((try? current.schedule(in:conflict)) == nil,"L22 protect an independently edited sound")
                conflict = imported
                try conflict.audioArrangement?.automate(clipID:old.id,lane:.gain,edit:.set(.init(sample:0,value:0.4,curve:.linear)))
                check((try? current.schedule(in:conflict)) == nil,"L22 cannot replace independently automated PCM")
                var removed = mix; removed.clips.removeAll()
                StageLanes.installMix(removed,in:&adjusted)
                check(adjusted.layer(edited.id)?.stageLane?.playback?.window?.sound == nil,"L22 removed stem releases picture")
            } else {
                try testClocks13(imported,layer:reel)
            }
            vm.undo()
            check(vm.project == imported && vm.history.undoStack.count == 1,"L22 trim one undo "+label)
            vm.undo()
            check(vm.project == p && !vm.history.canUndo,"L22 original one undo "+label)
        }
        try await moviePitch21(p,movie:temp.appendingPathComponent("pitch.mov"),mismatch:movie,files:files,
                               proof:proof.appendingPathComponent("T06-Pitch"),session:session)
        let log = "L22 movie import and recut: \(total-base-(failures.count-startFailures))/\(total-base) checks passed."
        print(log)
        try Data((log+"\nReal H.264 + PCM16 MOV via host FFmpeg fixture adapter. Swift planner (simulated protocols), project, pose, history, mixer, pack and export. AVFoundation and iOS UI not run.\n").utf8).write(to:proof.appendingPathComponent("checks.txt"))
    }

    @MainActor static func paired16(_ recut: Project, expected: Project, reel: Layer, files: URL, proof: URL,
                                   session: URLSession) async throws {
        let start = total, failed = failures.count
        let clock = recut.frameClock
        guard let proxy = recut.layers.first(where:{ $0.stageLane?.clip != nil }) else {
            check(false,"T11 no paired audio proxy"); return
        }
        for forbidden in ["混音片段 1 起点 0.05秒","混音片段 1 裁切 0.1秒到0.4秒",
                          "时间块 电影片段 1 移动音画 3帧；混音片段 1 起点 0.4秒"] {
            let plan = try await builtin(forbidden,recut)
            let tx = PreparedPlan.baked(plan, project: recut, at: 0)
            check(plan.actions.last?.preset == "audio_clip" && tx.failure != nil && tx.editedProject == nil &&
                  tx.effects.isEmpty,"T11 reject split scheduling and mixed-plan bypass: "+forbidden)
        }
        let fader = try await edited("混音片段 1 音量 0.75",recut)
        check(fader.audioArrangement?.clips.first?.gain == 0.75,"T11 independent gain remains editable")
        var grouped = recut
        var folder = Layer(name:"镜头组",kind:.group)
        folder.childIDs = [reel.id]
        grouped.layers.append(folder)
        grouped.layers[grouped.layerIndex(reel.id)!].parentID = folder.id
        try ProjectFile.validate(grouped)
        for (index,job) in sequence16Jobs.enumerated() {
            let source = index == 0 ? recut : grouped
            let destination = index == 0 ? 3 : 10
            let frame = index == 0 ? 3 : 2
            let baseline = try PlanParser.parse(job.wire)
            let local = try await builtin(job.prompt,source)
            check(local.actions == baseline.actions,"T11 local typed "+job.id)
            let brief = StudioDeviceBrief.make(prompt:job.prompt,context:PlannerContext(project:source))
            check(brief?.instructions.contains("sequence_layer:") == true &&
                  brief?.instructions.contains(index == 0 ? "移动音画" : "移动联动组") == true,"T11 localized device brief "+job.id)
            for provider in [CloudProvider.openAI,.anthropic] {
                let api = CloudPlanner(baseURL:"https://example.invalid/timeline11-"+job.id+"/v1",
                    apiKey:"fixture",model:"unit",provider:provider,session:session)
                let result = try await api.plan(prompt:job.prompt,context:PlannerContext(project:source))
                check(result.actions == local.actions,"T11 mock transport "+job.id)
                let narrowed = job.prompt.replacingOccurrences(of:index == 0 ? "移动音画" : "移动联动组",with:"移动单层")
                let invalid = try await api.plan(prompt:narrowed,context:PlannerContext(project:source))
                check(invalid.actions.isEmpty,"T11 model cannot promote single to linked or paired")
            }
            for chat in [true,false] {
                let vm = AppModel()
                vm.project = source
                let mode = job.id+(chat ? "-chat" : "-advanced")
                func issue(_ prompt:String) async {
                    if chat { await vm.sendChat(prompt) }
                    else { await vm.generateAnimation(prompt,inChat:false) }
                }
                await issue(job.prompt)
                guard let first = vm.pendingStudioReview else { check(false,"missing "+mode+" proposal"); return }
                check(first.original == source && first.initialTime == clock.seconds(frame) && !vm.history.canUndo &&
                      vm.project == source && first.summary.joined().contains(proxy.name),"T11 read-only preview lists affected stem "+mode)
                vm.finishStudioReview(first,apply:false)
                check(vm.project == source && !vm.history.canUndo && vm.pendingStudioReview == nil,"T11 cancelled "+mode)
                await issue(job.prompt)
                guard let stale = vm.pendingStudioReview else { check(false,"missing restarted "+mode); return }
                vm.revision += 1
                vm.finishStudioReview(stale,apply:true)
                check(vm.project == source && !vm.history.canUndo && vm.lastStudioReceipt == nil,"T11 stale rejected "+mode)
                await issue(job.prompt)
                guard let item = vm.pendingStudioReview else { check(false,"missing valid "+mode); return }
                vm.finishStudioReview(item,apply:true)
                guard let receipt = vm.lastStudioReceipt, receipt.tools == ["sequence_layer"] else {
                    check(false,"T11 no actual edit receipt "+mode); return
                }
                check(vm.project == item.proposed && vm.history.undoStack.count == 1 && !vm.isPlaying &&
                      vm.lookupCount == 0 && vm.exportRequests.isEmpty && vm.pendingStudioHandoff == nil,
                      "T11 one reviewed transaction, no new I/O "+mode)
                if index == 0 { check(vm.project == expected,"T11 typed and actual app match "+mode) }
                let url = proof.appendingPathComponent(mode+".animuse-pack")
                try ProjectPack.save(vm.project,audioURL:nil,to:url,sourceDirectory:files)
                let saved = try ProjectPack.loadSources(Data(contentsOf:url))
                let project = saved.project
                check(project == vm.project && project.layer(reel.id)?.stageLane?.span?.start == clock.seconds(destination) &&
                      project.audioArrangement?.clips.first?.start == clock.seconds(destination) &&
                      project.audioArrangement?.needsRender == true && project.audio == nil &&
                      project.assets == source.assets && saved.sources.count == 1,"T11 exact reopened pair "+mode)
                let query = try editorialInspection("检查图层 "+reel.name,in:project,at:0)
                check(query.contains("起帧 "+String(destination)) && query.contains("音画关联") &&
                      query.contains("待应用混音") && !query.contains(".wav"),"T11 readback "+mode+" "+query)
                try Data(receipt.json.utf8).write(to:proof.appendingPathComponent(mode+".receipt.json"))
                let review = ([job.prompt]+item.summary+[query]).joined(separator:"\n")
                try Data(review.utf8).write(to:proof.appendingPathComponent(mode+".review.txt"))
                var h = vm.history
                check(h.undo(current:project,time:0)?.0 == source && h.redo(current:source,time:0)?.0 == project,
                      "T11 history "+mode)
                if chat && index == 0 {
                    // Applying the mix is an explicit, separate action here.
                    // Never call this branch from a production AI transaction.
                    var published = project
                    let mix = project.audioArrangement!
                    let rendered = try AudioMixEngine.render(mix,duration:project.duration) { track,range,consume in
                        guard let pcm = VoiceSamples.readWAV(files.appendingPathComponent(track.fileName),sampleRate:48000,channels:2),
                              pcm.count == range.count*2 && range.lowerBound == 0 else { throw StudioMovie.Problem.audio }
                        try consume(pcm)
                    }
                    let wav = proof.appendingPathComponent("T11-master.wav")
                    try rendered.write(to:wav)
                    let master = AudioTrack(fileName:wav.lastPathComponent,displayName:"音画测试",duration:rendered.duration)
                    try AudioMixEngine.publish(master,mix:mix,to:&published)
                    let out = proof.appendingPathComponent("T11-finished.animuse-pack")
                    try ProjectPack.save(published,audioURL:wav,to:out,sourceDirectory:files)
                    let checked = try ProjectPack.loadSources(Data(contentsOf:out))
                    let renderedBytes = try Data(contentsOf:wav)
                    check(checked.project == published && checked.audio == renderedBytes &&
                          checked.sources == saved.sources && checked.project.audioArrangement?.isPublished(in:published) == true,
                          "T11 separate publish then reopen")
                    let player = HTMExport.encode(project:checked.project,audio:checked.audio,audioMime:"audio/wav",
                                                 options:.init(fps:published.fps,everySourceFrame:true))
                    try Data(player.utf8).write(to:proof.appendingPathComponent("T11-finished.html"))
                    for f in 0..<26 {
                        let bytes = try StandaloneSVG.encode(checked.project,time:clock.seconds(f))
                        try bytes.write(to:proof.appendingPathComponent("T11-frame-\(f).svg"))
                    }
                }
            }
        }
        if failed == failures.count {
            print("PASS T11 AI paired controller: \(total-start) checks; chat + advanced, 2 mock protocols, 4 real confirmations with receipts, cancelled/stale, undo/redo, frame readback, paired publication separately.")
        }
    }

    static func testClocks13(_ source:Project,layer:Layer) throws {
        let rates = [(24_000,1001),(30_000,1001),(60_000,1001),(25,1),(60,1)]
        var tested = 0
        for (numerator,denominator) in rates {
            var p = source
            try p.setFrameRate(numerator:numerator,denominator:denominator)
            for speed in [-800,-125,-100,-75,-50,13,25,100,150,400,800] {
                let edit = StudioMovie(mode:.videoCut,slot:1,first:1,last:10,destination:6,percent:speed)
                let timeline = try edit.schedule(in:p)
                var value = layer
                value.stageLane = .video(span:timeline.span,playback:.init(rate:Double(abs(speed))/100,window:timeline.window))
                var correct = true
                for frame in 6..<timeline.stop {
                    // Independent ratio: destination ticks × fps ratio × playback.
                    let index = (frame-6)*denominator*24_000*abs(speed)/(numerator*1001*100)
                    let expected = speed < 0 ? 10-index : 1+index
                    let now = p.frameClock.seconds(frame)
                    let time = value.stageSwitchTime(at:now)
                    if !timeline.span.contains(now) || index >= 10 || value.anim.switchIndex.value(at:time) != Double(expected) { correct = false }
                    tested += 1
                }
                let out = (timeline.stop-6)*denominator*24_000*abs(speed)/(numerator*1001*100)
                check(correct && out >= 10 && !timeline.span.contains(p.frameClock.seconds(timeline.stop)),
                      "L22 precise \(numerator)/\(denominator), \(speed)%")
            }
        }
        print("L22 frame-clock sample comparisons: \(tested) positions.")
        var malformed = source
        let i = malformed.layerIndex(layer.id)!
        malformed.layers[i].stageLane = .video(span:.init(start:0,end:1),playback:.init(window:.init(first:0,last:Int.max,reverse:true)))
        check((try? ProjectFile.validate(malformed)) == nil,"L22 validates untrusted source range")
        malformed = source
        malformed.layers[i].mediaSamples?.originFrame = Int.max
        check((try? ProjectFile.validate(malformed)) == nil,"L22 validates untrusted origin")
        malformed = source
        malformed.layers[i].anim.switchIndex.keys[2].value = 0
        check((try? moviePrompts[2].2.schedule(in:malformed)) == nil,"L22 protects manually edited source")
        var delays = try StudioMovie.PCM(100..<116)
        let block = Data((1...16).map { UInt8($0) })
        try delays.add(block,frame:103)
        check((try? delays.add(block,frame:103)) == nil,"L22 rejects overlapping packets")
        let mirror = try delays.wave(frames:16,percent:-100)
        check(mirror.suffix(12) == Data(count:12) && mirror[44..<(44+36)] == Data(count:36) &&
              mirror[80..<84] == block[12..<16],"L22 PCM gap preservation, reversal and channel order")
    }

    static func playback13(_ project:Project,root:URL,proof:URL) throws {
        var p = project
        let mix = p.audioArrangement!
        let rendered = try AudioMixEngine.render(mix,duration:p.duration) { track,range,consume in
            guard let samples = VoiceSamples.readWAV(root.appendingPathComponent(track.fileName),sampleRate:48_000,channels:2),
                  samples.count == range.count*2, range.lowerBound == 0 else { throw StudioMovie.Problem.audio }
            try consume(samples)
        }
        let destination = proof.appendingPathComponent("reverse-mix.wav")
        try rendered.write(to:destination)
        let audio = try Data(contentsOf:destination)
        let master = AudioTrack(fileName:destination.lastPathComponent,displayName:"原声试听",duration:rendered.duration)
        try AudioMixEngine.publish(master,mix:mix,to:&p)
        check(p.audioArrangement?.isPublished(in:p) == true && rendered.frames == 26*2002,"L22 exact native mix output")
        let pack = proof.appendingPathComponent("published.animuse-pack")
        try ProjectPack.save(p,audioURL:destination,to:pack,sourceDirectory:root)
        let loaded = try ProjectPack.loadSources(Data(contentsOf:pack))
        check(loaded.project == p && loaded.audio == audio && loaded.sources.count == 1,"L22 published pack with distinct stem")
        let html = HTMExport.encode(project:loaded.project,audio:audio,audioMime:"audio/wav",options:.init(fps:p.fps))
        try Data(html.utf8).write(to:proof.appendingPathComponent("published.html"))
        for frame in [7,8,9,10,23,24] {
            let bytes = try StandaloneSVG.encode(p,time:p.frameClock.seconds(frame))
            try bytes.write(to:proof.appendingPathComponent("frame-\(frame).svg"))
        }
    }
}
#endif
