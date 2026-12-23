import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    static var soundJobs: [(String,String,String)] {
        [
            ("stage", "加入主音轨；配乐片段 柔音琴 0帧起 36帧 速度84 根音57 增益0.7 声像-0.1 避让0.75；配乐片段 海潮 24帧起 36帧 速度68 根音48 增益0.45 声像0.25 避让0.55", #"""
            {"actions":[
              {"preset":"sound_source","target":"mixer"},
              {"preset":"score_cue","target":"mixer","shape":"felt","from":0,"to":36,"value":84,"size":57,"x":0.7,"y":-0.1,"moveX":0.75},
              {"preset":"score_cue","target":"mixer","shape":"surf","from":24,"to":36,"value":68,"size":48,"x":0.45,"y":0.25,"moveX":0.55}
            ]}
            """#),
            ("lines", "台词草稿 系统 12帧「灯亮了。」；台词草稿 小米 48帧「请回头看。」", #"""
            {"actions":[
              {"preset":"voice_cue","target":"mixer","shape":"system","from":12,"text":"灯亮了。"},
              {"preset":"voice_cue","target":"mixer","shape":"mimo","from":48,"text":"请回头看。"}
            ]}
            """#),
            ("mapping", "信号映射 音量 NearArm 角度0到42 灵敏度1 平滑0.04 阈值-50；信号映射 左杆横 FarArm 角度-25到25 灵敏度1 平滑0.06 阈值0.1 按键Y 动作起身", #"""
            {"actions":[
              {"preset":"signal_bind","target":"NearArm","shape":"level","from":0,"to":42,"value":1,"x":0.04,"y":-50},
              {"preset":"signal_bind","target":"FarArm","shape":"leftX","from":-25,"to":25,"value":1,"x":0.06,"y":0.1,"hint":"Y","switchTo":"起身"}
            ]}
            """#),
            ("envelopes", "混音片段1 增益键 0秒 0.25 平滑；混音片段1 增益键 0.5秒 1 线性；混音片段2 声像键 0采样 -1 保持；混音片段2 声像键 24001采样 0.6 平滑；混音片段2 增益键 0秒 0.7 线性", #"""
            {"actions":[
              {"preset":"mix_key","target":"1","shape":"gain","from":0,"value":0.25,"hint":"smooth"},
              {"preset":"mix_key","target":"1","shape":"gain","from":24000,"value":1,"hint":"linear"},
              {"preset":"mix_key","target":"2","shape":"pan","from":0,"value":-1,"hint":"hold"},
              {"preset":"mix_key","target":"2","shape":"pan","from":24001,"value":0.6,"hint":"smooth"},
              {"preset":"mix_key","target":"2","shape":"gain","from":0,"value":0.7,"hint":"linear"}
            ]}
            """#),
            ("revise", "混音片段2 移动声像键 24001采样到0.75秒；混音片段1 删除增益键 0.5秒；混音片段2 清空增益键", #"""
            {"actions":[
              {"preset":"mix_move","target":"2","shape":"pan","from":24001,"to":36000},
              {"preset":"mix_remove","target":"1","shape":"gain","from":24000},
              {"preset":"mix_clear","target":"2","shape":"gain"}
            ]}
            """#),
            ("submix", "新建混音总线2「对白」；新建混音总线7「环境」；混音片段1 送至总线2；混音片段2 送至总线7；混音片段3 送至总线7；混音总线2 增益 0.8；混音总线7 声像 -0.25", #"""
            {"actions":[
              {"preset":"mix_bus","target":"bus2","shape":"create","text":"对白"},
              {"preset":"mix_bus","target":"bus7","shape":"create","text":"环境"},
              {"preset":"mix_route","target":"1","value":2},
              {"preset":"mix_route","target":"2","value":7},
              {"preset":"mix_route","target":"3","value":7},
              {"preset":"mix_fader","target":"bus2","shape":"gain","value":0.8},
              {"preset":"mix_fader","target":"bus7","shape":"pan","value":-0.25}
            ]}
            """#),
            ("busKeys", "混音总线2 增益键 0秒 0.3 平滑；混音总线2 增益键 0.5秒 1 线性；混音总线7 声像键 0采样 -1 保持；混音总线7 声像键 24999采样 0.75 平滑；混音总线7 增益键 1秒 0.9 线性；混音总线2 独奏 开；混音总线7 静音 开", #"""
            {"actions":[
              {"preset":"mix_key","target":"bus2","shape":"gain","from":0,"value":0.3,"hint":"smooth"},
              {"preset":"mix_key","target":"bus2","shape":"gain","from":24000,"value":1,"hint":"linear"},
              {"preset":"mix_key","target":"bus7","shape":"pan","from":0,"value":-1,"hint":"hold"},
              {"preset":"mix_key","target":"bus7","shape":"pan","from":24999,"value":0.75,"hint":"smooth"},
              {"preset":"mix_key","target":"bus7","shape":"gain","from":48000,"value":0.9,"hint":"linear"},
              {"preset":"mix_fader","target":"bus2","shape":"solo","value":1},
              {"preset":"mix_fader","target":"bus7","shape":"mute","value":1}
            ]}
            """#),
            ("busEdit", "混音总线7 移动声像键 24999采样到24001采样；混音总线7 清空增益键；混音总线2 删除增益键 0.5秒；混音总线7 改名「氛围」；混音总线2 独奏 关；混音总线7 静音 关", #"""
            {"actions":[
              {"preset":"mix_move","target":"bus7","shape":"pan","from":24999,"to":24001},
              {"preset":"mix_clear","target":"bus7","shape":"gain"},
              {"preset":"mix_remove","target":"bus2","shape":"gain","from":24000},
              {"preset":"mix_bus","target":"bus7","shape":"rename","text":"氛围"},
              {"preset":"mix_fader","target":"bus2","shape":"solo","value":0},
              {"preset":"mix_fader","target":"bus7","shape":"mute","value":0}
            ]}
            """#),
            ("stretch", "混音片段1 保调伸缩到第45帧；混音片段3 保调伸缩到第49帧", #"""
            {"actions":[
              {"preset":"mix_stretch","target":"1","shape":"fit","to":45},
              {"preset":"mix_stretch","target":"3","shape":"fit","to":49}
            ]}
            """#),
            ("restore", "混音片段1 恢复原速", #"""
            {"actions":[{"preset":"mix_stretch","target":"1","shape":"reset","to":0}]}
            """#),
            ("busDirect", "新建混音总线1「临时」；混音片段3 送至总线1；混音片段3 直出；混音片段3 送至总线1；删除混音总线1", #"""
            {"actions":[
              {"preset":"mix_bus","target":"bus1","shape":"create","text":"临时"},
              {"preset":"mix_route","target":"3","value":1},
              {"preset":"mix_route","target":"3","value":0},
              {"preset":"mix_route","target":"3","value":1},
              {"preset":"mix_bus","target":"bus1","shape":"remove"}
            ]}
            """#)
        ]
    }
    static func sound11Reply(_ request: URLRequest) -> String {
        guard let path = request.url?.path, let item = soundJobs.first(where: { path.contains("/sound11-" + $0.0 + "/") }) else { return "[]" }
        var data = fixtureUploadBody(request) ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var b = [UInt8](repeating:0,count:4096)
            while data.count < 1_000_000 {
                let count = stream.read(&b,maxLength:b.count)
                if count <= 0 { break }
                data.append(contentsOf:b.prefix(count))
            }
        }
        let body = String(decoding:data,as:UTF8.self)
        guard ["sound_source:","score_cue:","voice_cue:","signal_bind:","mix_master=",
               "mix_key:","mix_move:","mix_remove:","mix_clear:","mix_bus:","mix_route:","mix_fader:","mix_stretch:"].allSatisfy(body.contains),
              !body.contains("PRIVATE_AUDIO"), !body.contains("fixture-secret") else { return "[]" }
        if item.0 == "mapping" {
            guard body.contains("pending_lines=2"), !body.contains("请回头看。") else { return "[]" }
        }
        return item.2
    }

    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func speechQueueLifetime() async {
        let vm = AppModel()
        var delivered = [String]()
        var first = ActionSpec(); first.preset = "speak"; first.text = "一"
        var second = first; second.text = "二"
        vm.hostSpeech = { text in
            check(vm.speechTask != nil, "active queue unlocked prematurely")
            delivered.append(text)
        }
        _ = vm.performChatEffects([first])
        let one = vm.speechTask
        _ = vm.performChatEffects([second])
        let two = vm.speechTask
        check(one != nil && two != nil && one != two, "two distinct speech tickets")
        await two?.value
        check(delivered == ["一","二"] && vm.speechTask == nil, "ordered speech releases mixer")
        _ = vm.performChatEffects([first])
        let cancelled = vm.speechTask
        cancelled?.cancel()
        await cancelled?.value
        check(vm.speechTask == nil && delivered.count == 2, "cancelled speech releases mixer")
        _ = vm.performChatEffects([second])
        let old = vm.speechTask
        vm.documentEpoch = UUID()
        vm.speechTask = nil
        _ = vm.performChatEffects([first])
        await old?.value
        await vm.speechTask?.value
        check(vm.speechTask == nil && delivered == ["一","二","一"], "changed document ignores stale speech")
        vm.hostSpeech = nil
        print("PASS chat speech: FIFO successor lock, completion, cancellation & epoch release")
    }
    #endif

    static func sound11(session: URLSession) async throws -> Set<String> {
        #if ANIMUSE_CONTROLLER_HOST
        await speechQueueLifetime()
        #endif
        var p = try gaitFixture()
        try p.setFrameRate(numerator:30_000,denominator:1001)
        p.duration = p.frameClock.seconds(90)
        p.audio = .init(fileName:"fixture-secret.wav",displayName:"PRIVATE_AUDIO",duration:1)
        var anim = BoneAnimation()
        anim.rotation.setKey(time:0,value:0,easing:.linear)
        anim.rotation.setKey(time:0.25,value:10,easing:.linear)
        p.actions = [.init(name:"起身",duration:0.25,bones:[p.bones[0].id:anim],layers:[:])]
        try ProjectFile.validate(p)
        let failuresBefore = failures.count
        let all = Set(StudioSound.allCases.map(\.rawValue))
        var proven = all
        for wire in [CloudProvider.openAI,.anthropic] {
            let epoch = UUID()
            var project = p, history = History(), commits = [p], actual = Set<String>()
            for (revision,job) in soundJobs.enumerated() {
                let label = "sound \(wire) \(job.0)"
                let planner = CloudPlanner(baseURL:"https://example.invalid/sound11-\(job.0)/v1",apiKey:"fixture",
                    model:"test",provider:wire,session:session)
                let local = try await builtin(job.1,project)
                let cloud = try await planner.plan(prompt:job.1, context:PlannerContext(project:project))
                let expected = try PlanParser.parse(job.2)
                check(local.actions == expected.actions,label + " builtin " + local.reply)
                check(cloud.actions == expected.actions,label + " planner " + cloud.reply)
                let stage = await PreparedPlan.prepareForEditor(cloud,project:project,at:0)
                check(stage.effects.isEmpty && StudioReview.required(cloud,explicit:false),label + " no service effect")
                guard let review = StudioReview(stage,original:project,epoch:epoch,revision:revision,request:job.1,
                                    at:0,inChat:true,wasPlaying:false) else {
                    check(false,label + " proposal \(stage.report.items.map(\.status))"); continue
                }
                check(review.accept(current:project,time:0,epoch:epoch,revision:revision+1,history:&history) == nil,
                      label + " stale proposal rejected")
                guard let accepted = review.accept(current:project,time:0,epoch:epoch,revision:revision,history:&history),
                        let receipt = StudioReceipt(review,result:accepted,revision:revision+1) else {
                    check(false,label + " commit"); continue
                }
                let bytes = try JSONEncoder().encode(accepted)
                project = try ProjectFile.decode(bytes)
                check(accepted == project && project != commits.last && project.audio == p.audio,label + " reopen original master unchanged")
                check(!receipt.json.contains("PRIVATE_AUDIO") && !receipt.json.contains("fixture-secret"),label + " private filenames")
                if job.0 == "stretch" {
                    check(project.audioArrangement?.clips[0].stretchedSamples == 72072 &&
                          project.audioArrangement?.clips[2].stretchedSamples == 40040 &&
                          review.summary.joined().contains("72072") && StudioSound.inspect(project).contains("40040"),
                          label + " 30000/1001 absolute boundaries, review and readback")
                } else if job.0 == "restore" {
                    check(project.audioArrangement?.clips[0].stretchedSamples == nil &&
                          project.audioArrangement?.clips[2].stretchedSamples == 40040 &&
                          StudioSound.hints(project).joined().contains("3:57658>40040"),label + " restore just one slot")
                }
                actual.formUnion(receipt.tools)
                commits.append(project)
                if let folder = performanceFolder, wire == .openAI {
                    let directory = folder.appendingPathComponent("Sound")
                    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                    let base = "Sound/" + job.0
                    try performanceEvidence(job.1,base + ".prompt.txt")
                    try performanceEvidence(job.2,base + ".actions.json")
                    try performanceEvidence(receipt.json,base + ".receipt.json")
                    try performanceEvidence(review.summary.joined(separator:"\n"),base + ".review.txt")
                }
            }
            let mix = project.audioArrangement
            check(mix?.clips.count == 3 && mix?.fileClips.count == 1 && mix?.needsRender == true,"\(wire) synthesis metadata")
            check(mix?.clips.last?.start == p.frameClock.seconds(24) && mix?.clips.last?.score?.kind == .surf,"\(wire) actual fractional positions")
            check(project.voiceCues?.count == 2 && project.voiceCues?.last?.voice == .mimo && project.voiceCues?.last?.at == p.frameClock.seconds(48),"\(wire) staged TTS not submitted")
            check(project.microphoneDial?.input == .level && project.controllerDial?.input == .leftX && project.controllerDial?.action == p.actionList.first?.id,"\(wire) editable mappings")
            let detail = try await builtin("检查混音片段2 声像键 第1页",project)
            let read = detail.actions.first.map { StudioDiscovery.answer($0,in:project) } ?? ""
            check(read.contains("36000 采样") && read.contains("平滑") && !read.contains("fixture-secret"),"\(wire) paged post-edit readback")
            check(mix?.clips[0].automation?.gain.map(\.sample) == [0] &&
                  mix?.clips[1].automation?.pan.map(\.sample) == [0,36000] &&
                  mix?.clips[1].automation?.gain.isEmpty == true,"\(wire) independent edited lanes")
            let busLookup = try await builtin("检查混音总线7 声像键 第1页",project)
            let busRead = busLookup.actions.first.map { StudioDiscovery.answer($0,in:project) } ?? ""
            check(busRead.contains("24001 采样") && busRead.contains("按工程采样") && busRead.contains("氛围"),
                  "\(wire) bus clock readback: " + busRead)
            if let mix, mix.clips.count == 3, let dialogue = mix.bus(slot:2), let bed = mix.bus(slot:7) {
                check(mix.busList.count == 2 && mix.clips.map(\.busID) == [dialogue.id,bed.id,nil],
                      "\(wire) stable routes, deleted bus to direct")
                check(dialogue.gain == 0.8 && !dialogue.solo && dialogue.automation?.gain.map(\.sample) == [0] &&
                      !bed.muted && bed.pan == -0.25 && bed.automation?.gain.isEmpty == true &&
                      bed.automation?.pan.map(\.sample) == [0,24001],"\(wire) independent project and clip clocks")
                let hints = StudioSound.hints(project).joined(separator:" ")
                check(hints.contains("clip_routes=[2,7,0]") && !hints.contains("氛围") && !hints.contains("fixture-secret"),
                      "\(wire) planner receives only typed route slots")
                let inspect = try await builtin("检查混音总线",project)
                check(inspect.actions.first?.shape == "sound_design", "\(wire) local bus query")
            } else { check(false,"\(wire) missing buses") }
            let query = try await builtin("检查声音设计",project)
            let reply = StudioSound.inspect(project)
            check(query.actions.first?.shape == "sound_design" && reply.contains("海潮") && reply.contains("左杆横") &&
                  !reply.contains("fixture-secret") && !reply.contains("请回头看。"),"\(wire) local readback")
            for prior in commits.dropLast().reversed() {
                check(history.undo(current:project,time:0)?.0 == prior,"\(wire) sound undo"); project = prior
            }
            for next in commits.dropFirst() {
                check(history.redo(current:project,time:0)?.0 == next,"\(wire) sound redo"); project = next
            }
            check(actual == all,"\(wire) all sound routes covered")
            proven.formIntersection(actual)
        }
        for raw in [
            #"{"preset":"score_cue","target":"mixer","shape":"felt","from":0,"to":12,"value":72,"size":52,"x":1,"y":0}"#,
            #"{"preset":"voice_cue","target":"mixer","shape":"mimo","from":0,"text":"你好","apiKey":"x"}"#,
            #"{"preset":"signal_bind","target":"head","shape":"level","from":0,"to":42,"value":1,"x":0.04}"#,
            #"{"preset":"mix_key","target":"1","shape":"gain","hint":"linear","value":1}"#,
            #"{"preset":"mix_key","target":"1","shape":"pan","hint":"smooth","from":0}"#,
            #"{"preset":"mix_move","target":"1","shape":"pan","from":0}"#,
            #"{"preset":"mix_remove","target":"1","shape":"gain"}"#,
            #"{"preset":"mix_clear","target":"1","shape":"pan","path":"unsafe.wav"}"#,
            #"{"preset":"mix_stretch","target":"1","shape":"fit"}"#,
            #"{"preset":"mix_stretch","target":"1","shape":"reset","to":0,"url":"unsafe.wav"}"#,
            #"{"preset":"mix_route","target":"1"}"#,
            #"{"preset":"mix_fader","target":"bus1","shape":"mute"}"#,
            #"{"preset":"mix_bus","target":"bus1","shape":"create","text":"bg","path":"else.wav"}"#
        ] { check((try? JSONDecoder().decode(ActionSpec.self,from:Data(raw.utf8))) == nil,"wire rejects missing/extra sound parameters") }
        for text in [
            "加入主音轨；加入主音轨",
            "加入主音轨；混音片段1 保调伸缩到第1帧",
            "加入主音轨；混音片段1 保调伸缩到第45帧；混音片段2 恢复原速",
            "加入主音轨；混音片段1 保调伸缩到第91帧",
            "不要混音片段1 保调伸缩到第45帧",
            "加入主音轨；配乐片段 弦乐 85帧起 12帧 速度80 根音57 增益1 声像0 避让0.7",
            "台词草稿 系统 100帧「不在片内」",
            "信号映射 右杆纵 错误骨骼 角度-20到30 灵敏度1 平滑0.1 阈值0.2",
            "信号映射 音量 NearArm 角度0到30 灵敏度1 平滑0.1 阈值-55 按键Y 动作起身",
            "不要加入主音轨",
            "新建混音总线1「对白」；新建混音总线7「对白」",
            "新建混音总线1「对白」；混音片段1 送至总线3",
            "新建混音总线1「对白」；混音总线1 增益键 120.1秒 1 平滑",
            "新建混音总线1「对白」；混音总线1 独奏 开；删除混音总线8",
            "不要新建混音总线1「对白」"
        ] {
            let plan = try await builtin(text,p)
            let tx = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
            check(tx.effects.isEmpty && (tx.editedProject == nil || tx.editedProject == p),"no partial edit: " + text)
        }
        if failures.count == failuresBefore && proven == all {
            print("PASS S04 AI: Chinese builtin and mock OpenAI/Anthropic wires, 12 sound tools, T06 stretch + restore, 4 bus bundles, review/stale guard, dirty save/reopen, grouped undo/redo, exact clip vs project sample readback")
        }
        return proven
    }
}
