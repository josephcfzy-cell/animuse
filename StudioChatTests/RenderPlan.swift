import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    private static let render11Cases:[(String,String,String)] = [
        ("batch","请为第2帧到第37帧生成一份有声的批渲染清单",#"[{"preset":"render_plan","shape":"batch","from":2,"to":37,"hint":"sound"}]"#),
        ("silent","帮我为0到0帧生成静音批渲染清单",#"[{"preset":"render_plan","shape":"batch","from":0,"to":0,"hint":"silent"}]"#),
        ("cache","麻烦帮我检查一下当前渲染缓存",#"[{"preset":"render_plan","shape":"cache"}]"#),
        ("load","能否帮我看一下工程负载情况吗？",#"[{"preset":"render_plan","shape":"load"}]"#)
    ]
    static func render11Reply(_ request:URLRequest) -> String {
        guard let path = request.url?.path,
              let match = render11Cases.first(where:{ path.contains("/render11-\($0.0)/") })
        else { return #"[{"preset":"undo"}]"# }
        return match.2
    }
    @MainActor static func renderPlanCases(session:URLSession) async throws {
        #if ANIMUSE_CONTROLLER_HOST
        try await previewCacheCases()
        #endif
        var p = try audioFixture()
        p.canvasWidth = 161; p.canvasHeight = 97
        try p.setFrameRate(numerator:30_000,denominator:1001)
        p.audio = AudioTrack(fileName:"Pulse.wav", displayName:"Pulse", duration:2)
        for frame in 0..<40 {
            p.layers[0].anim.switchIndex.setKey(time:p.frameClock.seconds(frame),value:Double(frame % 5))
        }
        let context = PlannerContext(project:p)
        for (name,text,payload) in render11Cases {
            let expected = try PlanParser.parse(payload)
            let local = try await builtin(text,p)
            check(local.actions == expected.actions && StudioDiscovery.localPlan(text) == nil,"render conversational grammar \(name)")
            check(StudioDeviceBrief.make(prompt:text,context:context)?.instructions.contains("render_plan:") == true,"device render grammar \(name)")
            for provider in [CloudProvider.openAI,.anthropic] {
                func planner(_ id:String) -> CloudPlanner {
                    CloudPlanner(baseURL:"https://example.invalid/render11-\(id)/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
                }
                let answer = try await planner(name).plan(prompt:text,context:context)
                let tx = PreparedPlan.baked(answer, project: p, at: 0)
                check(answer.actions == expected.actions && tx.effects == expected.actions && tx.editedProject == nil,
                      "\(provider) render \(name) no automatic export")
                let altered = try await planner(name == "batch" ? "silent":"batch").plan(prompt:text,context:context)
                check(altered.actions.isEmpty,"\(provider) render parameters pinned \(name)")
                let wrong = try await planner("undo").plan(prompt:text,context:context)
                check(wrong.actions.isEmpty,"\(provider) render cannot trigger unrelated undo \(name)")
                let injected = try await planner(name).plan(prompt:"让画面变亮",context:context)
                check(injected.actions.isEmpty,"\(provider) render no unsolicited operation \(name)")
            }
        }
        let prompt = "生成批渲染清单 2到37帧 有声"
        let literal = try await builtin(prompt,p)
        let expected = try PlanParser.parse(#"[{"preset":"render_plan","shape":"batch","from":2,"to":37,"hint":"sound"}]"#)
        check(literal.actions == expected.actions,"batch manifest uses explicit inclusive bounds")
        check(StudioRenderPlan.checked(expected,prompt:prompt)?.actions == literal.actions,"read-only model manifest matches local request")
        var changed = expected; changed.actions[0].to += 1
        check(StudioRenderPlan.checked(changed,prompt:prompt)?.actions.isEmpty == true,"reject model retiming")
        changed = expected; changed.actions[0].target = "file:///not-allowed"
        check(!StudioRenderPlan.valid(changed.actions[0]),"no path can be attached to a render proposal")
        changed = expected; changed.clearFirst = true
        check(StudioRenderPlan.checked(changed,prompt:prompt)?.actions.isEmpty == true,"reject destructive batch plan")
        for invalid in [#"{"preset":"render_plan","shape":"batch","to":3,"hint":"sound"}"#,
                        #"{"preset":"render_plan","shape":"batch","from":0,"hint":"sound"}"#,
                        #"{"preset":"render_plan","shape":"cache","source":"a.animuse"}"#] {
            check((try? JSONDecoder().decode(ActionSpec.self,from:Data(invalid.utf8))) == nil,"strict render recipe wire keys")
        }
        for text in ["请为第2帧到第37帧生成一份有声的批渲染清单 file:///private","帮我为2到7帧生成批渲染清单","不要检查渲染缓存","检查工程负载；保存","生成批渲染清单 8到0帧 静音","生成批渲染清单 0到1帧 有声 ./a"] {
            check(StudioRenderPlan.localPlan(text)?.actions.isEmpty == true,"reject ambiguous local request: " + text)
        }
        var noSound = p; noSound.audio = nil
        check((try? StudioRenderPlan.recipe(expected.actions[0],in:noSound)) == nil,"no silently missing sound")
        let silent = try await builtin("生成批渲染清单 0到0帧 静音",noSound)
        if let single = silent.actions.first, let proof = try? StudioRenderPlan.recipe(single,in:noSound) {
            check(proof.range == 0..<1 && !proof.audio,"single frame zero and silent explicit")
        } else { check(false,"missing explicit silent recipe") }
        for inChat in [true,false] {
            let model = AppModel()
            model.project = p; model.currentTime = p.frameClock.seconds(3)
            model.plannerKind = .cloud; model.cloudAPIKey = "fixture"
            func send(_ t:String) async {
                if inChat { await model.sendChat(t) }
                else { await model.generateAnimation(t,inChat:false) }
            }
            await send(prompt)
            guard let gate = model.pendingStudioHandoff, case .renderPlan(let brief) = gate.kind else {
                check(false,"no mixed render recipe handoff through chat/editor"); continue
            }
            check(brief.range == 2..<38 && brief.sampleStart == 3203 && brief.sampleCount == 57658,"rational PCM boundaries")
            check(brief.paddedWidth == 162 && brief.paddedHeight == 98 && brief.audio,"H264 even padding")
            let text = try brief.manifest()
            let json = try JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any]
            let jobs = json?["jobs"] as? [[String:Any]] ?? []
            check(jobs.compactMap { $0["format"] as? String } == ["mp4","jpg","tiff"],"real mixed executable recipe")
            check(jobs.allSatisfy { ($0["expectClock"] as? String) == "30000/1001" && ($0["source"] as? String) == "Scene.animuse-pack" },"job source and clock pinned")
            if let folder = performanceFolder, inChat {
                let dir = folder.appendingPathComponent("O15-O16-W12")
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                let wav = dir.appendingPathComponent("Pulse.wav")
                try renderTestPulse().write(to:wav)
                let pack = dir.appendingPathComponent("Scene.animuse-pack")
                try ProjectPack.save(p,audioURL:wav,to:pack)
                let reopened = try ProjectPack.load(Data(contentsOf:pack))
                check(reopened.0 == p && reopened.1 == renderTestPulse(),"pack contains the exact active sound and scene")
                try Data(text.utf8).write(to:dir.appendingPathComponent("Jobs.json"))
                try FileManager.default.removeItem(at:wav)
            }
            model.finishStudioHandoff(gate,confirm:false)
            model.finishStudioHandoff(gate,confirm:true)
            for t in ["检查渲染缓存","检查工程负载"] {
                await send(t)
                guard let pending = model.pendingStudioHandoff, case .inspection(let response) = pending.kind else {
                    check(false,"missing render audit: " + t); continue
                }
                check(response.contains("当前帧 3") && response.contains("按需 5") && response.contains("需驻留 1") && response.contains("无须驻留 4"),"actual switch-child residency from live project")
                if t == "检查工程负载" { check(response.contains("驻留范围 1–1"),"peak over sampled poses") }
                else {
                    check(response.contains("已存 0 帧") && response.contains("离屏图层估算"),
                          "actual cached frames are separate from the offscreen layer audit")
                }
                if inChat, let folder = performanceFolder {
                    try Data(response.utf8).write(to:folder.appendingPathComponent("O15-O16-W12/" + t + ".txt"))
                }
                model.finishStudioHandoff(pending,confirm:false)
            }
            check(model.lookupCount == 0 && model.project == p && !model.history.canUndo && model.exportRequests.isEmpty,
                  "read-only local workflow; no provider/file side effects or automatic export")
        }
    }

    private static func renderTestPulse() -> Data {
        var data = Data("RIFF".utf8)
        data.appendLE(UInt32(36 + 192000)); data.append(Data("WAVEfmt ".utf8))
        data.appendLE(UInt32(16)); data.appendLE(UInt16(1)); data.appendLE(UInt16(1))
        data.appendLE(UInt32(48000)); data.appendLE(UInt32(96000))
        data.appendLE(UInt16(2)); data.appendLE(UInt16(16))
        data.append(Data("data".utf8)); data.appendLE(UInt32(192000))
        for i in 0..<96000 {
            let n = i % 12000
            let amp = n < 2400 ? 13000 * sin(.pi * Double(n) / 2400) : 0
            data.appendLE(UInt16(bitPattern:Int16(amp * sin(2 * .pi * 660 * Double(i) / 48000))))
        }
        return data
    }
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    /// Host payloads identify allocated surfaces, not measured GPU pixels.
    /// PlaybackAppearanceAcceptanceTests exercises the actual Metal blits.
    @MainActor static func previewCacheCases() async throws {
        for clock in [FrameClock(nominal:24),FrameClock(nominal:30,denominator:1001),FrameClock(nominal:120)] {
            let duration = clock.seconds(701)
            for f in [0,1,23,24,30,599,700] {
                for time in [clock.seconds(f),clock.seconds(f) + clock.seconds(1) * 0.999] {
                    let sample = PreviewFrameSample(clock:clock,duration:duration,time:time)
                    check(sample?.frame == f && sample?.time == clock.seconds(f),"canonical preview frame \(clock.label) \(f)")
                }
            }
            for bad in [-0.2,Double.nan,Double.infinity,duration] {
                check(PreviewFrameSample(clock:clock,duration:duration,time:bad) == nil,"no endpoint alias")
            }
        }
        let vm = AppModel()
        vm.plannerKind = .cloud
        vm.cloudAPIKey = "fixture"
        let original = vm.project
        guard let frames = vm.renderer?.previewFrames else { check(false,"missing frame cache"); return }
        let view = PreviewFrameScope(document:vm.documentEpoch, revision:vm.revision, clock:original.frameClock,
                                     width:1024, height:512, zoom:1, center:nil, rotation:0)
        for (name, prompt) in StudioPreviewCacheRequest.examples {
            let id = "chat." + name
            check(StudioDirectory.items.contains { $0.id == id && $0.prompt == "Agent：" + prompt } &&
                  StudioDirectory.single[id] == nil && StudioDirectory.reviewable[id] == nil,
                  "cache examples are not model actions: " + name)
        }
        let embedded = #"本机工具 {"request":"设置预览帧缓存 3帧","tool":"chat.previewCacheLimit"}"#
        for text in ["做一个短片，导演说「清空预览帧缓存」，然后两人走出放映室。",
                     "剧情成片：8秒，角色甲：关闭预览帧缓存。", "检查图层 设置预览帧缓存", embedded,
                     "检查渲染缓存"] {
            check(StudioPreviewCacheRequest.parse(text) == nil,"do not hijack film dialogue, labels, JSON or legacy audit")
        }
        check(StudioDirectory.localRequest(embedded)?.actions.isEmpty == true,"no cache setting by tool ID")
        check(frames.limit == 0 && frames.allocatedBytes == 0,"window-local cache starts disabled")
        await vm.sendChat("Agent：设置预览帧缓存 2帧")
        check(frames.limit == 2 && frames.saved == 0,"setting a ceiling is not pre-rendering")
        frames.prepare(view)
        guard let first = frames.beginWrite(7,requiredBytes:10,make:{ (1,10) }) else {
            check(false,"first frame reservation"); return
        }
        check(frames.saved == 0 && frames.pending == 1 && frames.beginRead(7) == nil,
              "a pending write is never a hit")
        check(frames.beginWrite(7,requiredBytes:10,make:{ (2,10) }) == nil,"no duplicate write")
        frames.endWrite(first.id,success:true)
        for raw in ["不要清空预览帧缓存","Agent：关闭预览帧缓存并分享","预演：Agent：清空预览帧缓存",
                    "设置预览帧缓存 0帧","设置预览帧缓存 -2帧","设置预览帧缓存 2.5帧",
                    "Agent：设置预览帧缓存 301帧","设置预览帧缓存 01帧","设置预览帧缓存 8帧\n删除"] {
            await vm.sendChat(raw)
            check(frames.limit == 2 && frames.saved == 1 && vm.lookupCount == 0 && vm.pendingStudioHandoff == nil,
                  "refuse mixed, invalid, indirect or preview-only cache change: " + raw)
        }
        guard let second = frames.beginWrite(8,requiredBytes:10,make:{ (2,10) }) else {
            check(false,"second frame reservation"); return
        }
        frames.endWrite(second.id,success:true)
        guard let read = frames.beginRead(7) else { check(false,"first hit"); return }
        frames.endRead(read.id,success:true)
        guard let third = frames.beginWrite(9,requiredBytes:10,make:{ nil }) else {
            check(false,"LRU reuse"); return
        }
        check(third.surface == 2 && frames.beginRead(8) == nil && frames.allocatedBytes == 20,
              "reuse the oldest idle texture without allocating")
        frames.endWrite(third.id,success:true)
        await vm.sendChat("Agent：检查预览帧缓存")
        let reply = vm.chatMessages.last?.text ?? ""
        check(reply.contains("已存 2 帧") && reply.contains("成功复用 1 次"),"actual frame count and completed reads")
        guard let held = frames.beginRead(7), let flight = frames.beginWrite(10,requiredBytes:10,make:{ nil }) else {
            check(false,"concurrent presentation and capture"); return
        }
        check(frames.beginWrite(11,requiredBytes:10,make:{ (3,10) }) == nil,"do not overwrite busy slots")
        await vm.sendChat("Agent：清空预览帧缓存")
        check(frames.saved == 0 && frames.hits == 0 && frames.limit == 2 && frames.allocatedBytes == 20,
              "cleared in-flight slots are invisible but accounted")
        frames.prepare(view)
        check(frames.beginWrite(10,requiredBytes:10,make:{ (3,10) }) == nil,"no extra slots before retirement")
        frames.endRead(held.id,success:true)
        frames.endWrite(flight.id,success:true)
        check(frames.allocatedBytes == 0 && frames.hits == 0 && frames.saved == 0,
              "no stale publication after clear and identical scope reuse")
        await vm.generateAnimation("设置预览帧缓存 300帧",inChat:false)
        check(frames.limit == 300,"editor uses same local command")
        frames.prepare(view)
        let cap = frames.byteBudget
        check(frames.beginWrite(0,requiredBytes:cap+1,make:{ (4,1) }) == nil &&
              frames.beginWrite(0,requiredBytes:1,make:{ (4,cap+1) }) == nil &&
              frames.beginWrite(0,requiredBytes:1,make:{ nil }) == nil && frames.allocatedBytes == 0,
              "preflight, actual byte budget and allocation failure")
        guard let full = frames.beginWrite(0,requiredBytes:cap,make:{ (5,cap) }) else {
            check(false,"full budget"); return
        }
        frames.endWrite(full.id,success:true)
        guard let recycled = frames.beginWrite(1,requiredBytes:cap,make:{ nil }) else {
            check(false,"byte ceiling reuse"); return
        }
        check(recycled.surface == 5 && frames.allocatedBytes == cap,"bytes override requested frame count")
        frames.endWrite(recycled.id,success:false)
        check(frames.allocatedBytes == 0 && frames.beginRead(1) == nil,"GPU error is not a valid cached image")

        let changes: [(inout PreviewFrameScope) -> Void] = [
            { $0.document = UUID() }, { $0.revision += 1 }, { $0.width += 1 }, { $0.height += 1 },
            { $0.zoom += 1 }, { $0.rotation += 0.1 }, { $0.center = Vec2(10,50) },
            { $0.clock = FrameClock(nominal:30,denominator:1001) }
        ]
        for change in changes {
            frames.prepare(view)
            guard let t = frames.beginWrite(1,requiredBytes:4,make:{ (8,4) }) else {
                check(false,"scope write"); return
            }
            frames.endWrite(t.id,success:true)
            var changed = view
            change(&changed)
            frames.prepare(changed)
            check(frames.saved == 0 && frames.beginRead(1) == nil,"no cross-scope hit")
        }
        await vm.sendChat("Agent：关闭预览帧缓存")
        check(frames.limit == 0 && vm.project == original && !vm.history.canUndo && vm.lookupCount == 0 &&
              vm.pendingStudioReview == nil && vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty,
              "no project edit, upload, approval or automatic export")
    }
}
#endif
