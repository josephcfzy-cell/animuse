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
                let tx = PreparedPlan(answer,project:p,at:0)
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
