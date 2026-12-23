import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    private static let profiles: [(name:String,hex:String,mode:Easing)] = [
        ("漆红","#F24F5F",.segmentNoise), ("冷青","#5AE8BC",.segmentOscillate),
        ("钴蓝","#5B9CFF",.segmentSmooth), ("琥珀","#FFC35D",.easeOutBounce),
    ]
    private static let segmentRequest = "曲线组缓动 漆红 1到1秒 段内抖动；曲线组缓动 冷青 1到1秒 段内往复；曲线组缓动 钴蓝 1到1秒 段内平滑；曲线组缓动 琥珀 1到1秒 段内弹跳"
    static let segmentWire = #"""
    {"actions":[
      {"preset":"curve_ease","target":"漆红","from":1,"to":1,"shape":"segmentNoise"},
      {"preset":"curve_ease","target":"冷青","from":1,"to":1,"shape":"segmentOscillate"},
      {"preset":"curve_ease","target":"钴蓝","from":1,"to":1,"shape":"segmentSmooth"},
      {"preset":"curve_ease","target":"琥珀","from":1,"to":1,"shape":"easeOutBounce"}
    ]}
    """#

    @MainActor static func segment17(session:URLSession) async throws {
        try await motion20(session:session)
        try await staggerReview(session:session)
        try await reboundReview()
        let originalCheckCount = total, previousFailures = failures.count
        var base = Project(name:"四路节奏 · 分段校准")
        base.canvasWidth = 240; base.canvasHeight = 160; base.fps = 24; base.duration = 3
        base.backgroundHex = "#131A2A"
        for (i,profile) in profiles.enumerated() {
            let center = Vec2(40, 25 + Double(i)*36)
            let art = VectorArt(shapes:[VectorShape(fillHex:profile.hex,commands:Shapes.circle(center:center,r:7))])
            var layer = Layer(name:profile.name,kind:.vector,order:i,art:art,pivot:center,bounds:art.bounds)
            layer.anim.x.keys = [0,1,2,3].map { Keyframe(time:Double($0),value:[0,24,112,152][$0],easing:.linear) }
            base.layers.append(layer)
            _ = try CurveStudio.group(profile.name,channels:["layer:\(profile.name):x"],in:&base)
        }
        try ProjectFile.validate(base)
        let source = base, originalLayers = source.layers
        var cycling = Track(keys:[.init(time:1,value:0,easing:.linear),.init(time:2,value:100,easing:.linear)])
        cycling.modifier = .oscillate
        check(nearly(cycling.value(at:0.75),25) && nearly(cycling.value(at:1.25),25) &&
              nearly(cycling.value(at:2.25),75),"T09 mirror correctly before start and after end")
        cycling.modifier = .bounce(decay:0.3)
        check(cycling.value(at:.infinity).isFinite && cycling.value(at:Double.greatestFiniteMagnitude).isFinite,
              "T09 parse and sample large or infinite time without integer overflow")
        let answer = try PlanParser.parse(segmentWire), local = try await builtin(segmentRequest,source)
        check(local.actions == answer.actions && local.actions.count == 4,"T09 four exact local segments")
        let brief = StudioDeviceBrief.make(prompt:"曲线组缓动 钴蓝 1到1秒 段内平滑",context:PlannerContext(project:source))
        check(brief?.instructions.contains("segmentNoise|segmentOscillate|segmentSmooth") == true,"T09 bounded on-device brief fanout")
        for provider in [CloudProvider.openAI,.anthropic] {
            let planner = CloudPlanner(baseURL:"https://example.invalid/t09/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
            let cloud = try await planner.plan(prompt:segmentRequest,context:PlannerContext(project:source))
            check(cloud.actions == local.actions,"T09 decoded mock protocol \(provider)")
        }

        let editor = AppModel(); editor.project = source
        for (i, profile) in profiles.enumerated() {
            let id = source.layers[i].id, row = TimelineChannel.layer(id,.x)
            let key = source.layers[i].anim.x.keys[1]
            editor.selectedKeys = [TimelineKey(row:row,keyID:key.id)]
            var draft = editor.startCurves(rows:[row],group:nil)
            check(draft.state.selected.map(\.keyID) == [key.id],"T09 native curve inspector selects exact outgoing key")
            try draft.edit(.easing(profile.mode))
            check(editor.project.layers[i].anim.x.keys[1].easing == .linear,"T09 draft does not mutate native project")
            try editor.commitCurves(draft,visible:[row])
            check(editor.project.layers[i].anim.x.keys[1].easing == profile.mode,"T09 native edit commits")
        }
        check(editor.history.undoStack.count == 4,"T09 native edits each one transaction")
        let beforeHTML = HTMExport.encode(project:source,audio:nil,options:.init(fps:24,everySourceFrame:true))

        for inChat in [true,false] {
            let vm = AppModel()
            vm.project = source
            func send(_ text:String) async {
                if inChat { await vm.sendChat(text) }
                else { await vm.generateAnimation(text,inChat:false) }
            }
            await send(segmentRequest)
            guard let draft = vm.pendingStudioReview else { check(false,"T09 review missing"); continue }
            check(vm.project == source && !vm.history.canUndo && draft.summary.count == 4,"T09 preview actual app")
            vm.finishStudioReview(draft,apply:false)
            check(vm.project == source && vm.pendingStudioReview == nil,"T09 cancel transparent")
            await send(segmentRequest)
            guard let stale = vm.pendingStudioReview else { check(false,"T09 stale review missing"); continue }
            vm.revision += 1
            vm.finishStudioReview(stale,apply:true)
            check(vm.project == source && vm.lastStudioReceipt == nil,"T09 stale blocked")
            await send(segmentRequest)
            guard let request = vm.pendingStudioReview else { check(false,"T09 final review missing"); continue }
            vm.finishStudioReview(request,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"T09 no receipt"); continue }
            let edited = vm.project
            check(edited.layers == editor.project.layers && receipt.tools == Array(repeating:"curve_ease",count:4) &&
                  vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,"T09 both routes same as native edit")
            let folder = performanceFolder?.appendingPathComponent("T09-Segments",isDirectory:true) ??
                FileManager.default.temporaryDirectory.appendingPathComponent("segment17-"+UUID().uuidString)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            defer { if performanceFolder == nil { try? FileManager.default.removeItem(at:folder) } }
            let prefix = inChat ? "Chat" : "Panel"
            let file = folder.appendingPathComponent(prefix+".animuse-pack")
            try ProjectPack.save(edited,audioURL:nil,to:file)
            let loaded = try ProjectPack.load(Data(contentsOf:file)).0
            check(loaded == edited,"T09 editable pack roundtrip")
            for (i,layer) in loaded.layers.enumerated() {
                let old = originalLayers[i].anim.x, new = layer.anim.x
                check(new.keys.map(\.id) == old.keys.map(\.id) && new.keys.map(\.time) == [0,1,2,3] &&
                      new.keys.map(\.value) == [0,24,112,152] && new.keys[1].easing == profiles[i].mode &&
                      new.keys[0] == old.keys[0] && new.keys[2] == old.keys[2] && new.keys[3] == old.keys[3] &&
                      new.modifier == nil,"T09 only outgoing profile metadata changed")
                for f in 0...72 {
                    let t = Double(f)/24
                    let now = new.value(at:t), earlier = old.value(at:t)
                    if (25..<48).contains(f) { check((24...112).contains(now),"T09 bounded animation \(f)") }
                    else { check(now == earlier,"T09 no spillover \(f)") }
                }
            }
            let read = try await builtin("检查曲线组",loaded)
            if let a = read.actions.first {
                let status = StudioDiscovery.answer(a,in:loaded,at:1.25)
                check(a.preset == "inspect_stage" && profiles.allSatisfy { status.contains($0.mode.rawValue) },
                      "T09 read-only inspection reports exact authored styles")
            } else { check(false,"T09 query missing") }
            let hw = HTMExport.encode(project:loaded,audio:nil,options:.init(fps:24,everySourceFrame:true))
            check(hw != beforeHTML,"T09 actually rendered a different path")
            if performanceFolder != nil {
                if inChat { try Data(beforeHTML.utf8).write(to:folder.appendingPathComponent("Before.html")) }
                try Data(hw.utf8).write(to:folder.appendingPathComponent(prefix+".html"))
                try Data(receipt.json.utf8).write(to:folder.appendingPathComponent(prefix+".receipt.json"))
                try Data(segmentRequest.utf8).write(to:folder.appendingPathComponent("命令.txt"))
                for f in [0,24,28,32,36,40,44,48,60,71] {
                    try StandaloneSVG.encode(loaded,time:Double(f)/24).write(to:folder.appendingPathComponent("\(prefix)-\(f).svg"))
                }
            }
            var history = vm.history
            check(history.undo(current:edited,time:0)?.0 == source && history.redo(current:source,time:0)?.0 == edited,
                  "T09 backward/forward exact")
        }
        if previousFailures == failures.count {
            print("PASS T09 AI edit/reopen: \(total-originalCheckCount) host checks, native curve editor, sendChat + advanced, both simulated wire formats, preview/cancel/stale, pack and undo; no iOS model execution.")
        }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    static let motionWire20 = #"""
    {"actions":[
      {"preset":"curve_ease","target":"水青","from":1,"to":1,"shape":"neighborSmooth"},
      {"preset":"curve_ease","target":"琥珀","from":2,"to":2,"shape":"rangeCycle","x":0.25,"y":1.25},
      {"preset":"curve_ease","target":"绛红","from":1,"to":1,"shape":"customNoise","x":26,"y":4,"value":73}
    ]}
    """#
    @MainActor private static func motion20(session:URLSession) async throws {
        let initial = total, failed = failures.count
        let base = try MotionFixture.project()
        let request = MotionFixture.prompt, expected = try PlanParser.parse(motionWire20)
        let local = try await builtin(request,base)
        check(local.actions == expected.actions && local.actions.count == 3,"T09-20 local typed operations")
        let device = StudioDeviceBrief.make(prompt:request,context:PlannerContext(project:base))
        check(device?.instructions.contains("neighborSmooth|rangeCycle|customNoise") == true,
              "T09-20 device contract includes dynamic modes")
        for provider in [CloudProvider.openAI,.anthropic] {
            let planner = CloudPlanner(baseURL:"https://example.invalid/t09motion/v1",apiKey:"fixture",model:"fixture",provider:provider,session:session)
            let plan = try await planner.plan(prompt:request,context:PlannerContext(project:base))
            check(plan.actions == expected.actions,"T09-20 cloud mock \(provider)")
            let blocked = try await planner.plan(prompt:"曲线组缓动 水青 1到1秒 线性",context:PlannerContext(project:base))
            check(blocked.actions.isEmpty,"T09-20 cloud cannot substitute a historical segment")
        }
        let malformed = [
            #"{"preset":"curve_ease","target":"琥珀","from":2,"to":2,"shape":"rangeCycle","y":1.25}"#,
            #"{"preset":"curve_ease","target":"绛红","from":1,"to":1,"shape":"customNoise","x":26,"y":4}"#
        ]
        for wire in malformed {
            check((try? JSONDecoder().decode(ActionSpec.self,from:Data(wire.utf8))) == nil,"T09-20 required mode fields")
        }
        let editor = AppModel(); editor.project = base
        for i in MotionFixture.indices.indices {
            let layer = base.layers[i], row = TimelineChannel.layer(layer.id,.x)
            let ref = TimelineKey(row:row,keyID:layer.anim.x.keys[MotionFixture.indices[i]].id)
            editor.selectedKeys = [ref]
            var draft = editor.startCurves(rows:[row],group:nil)
            try draft.edit(MotionFixture.edits[i])
            try editor.commitCurves(draft,visible:[row])
        }
        let folder = performanceFolder?.appendingPathComponent("T09-Motion") ??
            FileManager.default.temporaryDirectory.appendingPathComponent("Motion20-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { if performanceFolder == nil { try? FileManager.default.removeItem(at:folder) } }
        for inChat in [true,false] {
            let vm = AppModel(); vm.project = base
            func send() async {
                if inChat { await vm.sendChat(request) } else { await vm.generateAnimation(request,inChat:false) }
            }
            await send()
            guard let preview = vm.pendingStudioReview else { check(false,"T09-20 missing preview "+local.reply); return }
            check(vm.project == base && preview.summary.count == 3 && !vm.history.canUndo,"T09-20 no mutation in preview")
            vm.finishStudioReview(preview,apply:false)
            check(vm.project == base && vm.pendingStudioReview == nil,"T09-20 cancellation")
            await send()
            guard let stale = vm.pendingStudioReview else { check(false,"T09-20 missing stale offer"); return }
            vm.revision += 1; vm.finishStudioReview(stale,apply:true)
            check(vm.project == base && vm.lastStudioReceipt == nil,"T09-20 stale revision refused")
            await send()
            guard let offer = vm.pendingStudioReview else { check(false,"T09-20 missing confirmation"); return }
            vm.finishStudioReview(offer,apply:true)
            let edited = vm.project
            check(edited.layers == editor.project.layers && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,
                  "T09-20 touch, chat, panel share one transaction")
            guard let receipt = vm.lastStudioReceipt else { check(false,"T09-20 no receipt"); return }
            check(receipt.tools == Array(repeating:"curve_ease",count:3),"T09-20 exact committed tools")
            let title = inChat ? "Chat" : "Panel"
            let archive = folder.appendingPathComponent(title+".animuse-pack")
            try ProjectPack.save(edited,audioURL:nil,to:archive)
            let reopened = try ProjectPack.load(Data(contentsOf:archive)).0
            check(reopened == edited,"T09-20 editable package")
            let read = try await builtin("检查曲线组",reopened)
            if let inspect = read.actions.first {
                let answer = StudioDiscovery.answer(inspect,in:reopened,at:2.125)
                check(["邻键平滑","回指循环","自定义噪声","种子73"].allSatisfy(answer.contains),"T09-20 readback includes motion parameters")
            } else { check(false,"T09-20 missing curve inspection") }
            if performanceFolder != nil {
                try MotionFixture.page(reopened).write(to:folder.appendingPathComponent(title+".html"),atomically:true,encoding:.utf8)
                try Data(receipt.json.utf8).write(to:folder.appendingPathComponent(title+".receipt.json"))
                try Data(request.utf8).write(to:folder.appendingPathComponent("commands.txt"))
                for f in [24,30,36,48,66,72,90] {
                    try StandaloneSVG.encode(reopened,time:Double(f)/24).write(to:folder.appendingPathComponent("\(title)-\(f).svg"))
                }
            }
            var history = vm.history
            check(history.undo(current:edited,time:0)?.0 == base && history.redo(current:base,time:0)?.0 == edited,
                  "T09-20 exact grouped undo-redo")
        }
        var invalid = expected
        invalid.actions[2].value = 73.5
        let tx = PreparedPlan.baked(invalid, project: base, at: 0)
        check(tx.editedProject == nil && tx.effects.isEmpty && tx.failure != nil,"T09-20 malformed seed rolls back previous operations")
        invalid = expected; invalid.actions[1].y = 2.5
        let bad = PreparedPlan.baked(invalid, project: base, at: 0)
        check(bad.editedProject == nil && bad.effects.isEmpty && bad.failure != nil,"T09-20 forward cycle rejected atomically")
        if failures.count == failed {
            print("PASS T09 AI20: \(total-initial) checks; native draft and both production controllers, two mocked model adapters, precise readback, cancel/stale/undo, saved HTML and SVG.")
        }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    static let staggerAction = #"{"preset":"curve_ease","target":"水青","from":1,"to":1,"shape":"stagger","value":4}"#
    static let staggerWire = "{\"actions\":[" + staggerAction + "]}"

    @MainActor private static func staggerReview(session:URLSession) async throws {
        let initial = total, failed = failures.count
        let goal = "曲线组缓动 水青 1到1秒 阶梯错动 4级"
        let clear = "曲线组缓动 水青 1到1秒 取消阶梯错动"
        var base = try MotionFixture.project()
        base.layers[0].anim.x.keys[1].easing = .easeIn
        let local = try await builtin(goal,base)
        let exact = try PlanParser.parse(staggerWire)
        check(local.actions == exact.actions && local.actions.count == 1,"stagger exact local action")
        let brief = StudioDeviceBrief.make(prompt:goal,context:PlannerContext(project:base))
        check(brief?.instructions.contains("customNoise|stagger") == true,"stagger discoverable on device")
        check(StudioSuite.requiredNumbersByShape("curve_ease")?["stagger"] == ["from","to","value"],
              "stagger mandatory fields published to Agent")
        let missing = #"{"preset":"curve_ease","target":"水青","from":1,"to":1,"shape":"stagger"}"#
        check((try? JSONDecoder().decode(ActionSpec.self,from:Data(missing.utf8))) == nil,"stagger missing count")
        for count in [-1.0,0,1.5,129] {
            var bad = exact
            bad.actions[0].value = count
            check(PreparedPlan.baked(bad, project: base, at: 0).editedProject == nil,"stagger invalid count \(count)")
        }
        var substituted = exact
        substituted.actions[0].shape = "linear"; substituted.actions[0].value = 0
        check(StudioActions.checkedModelPlan(substituted,prompt:goal).actions.isEmpty,
              "ordinary ease cannot erase the original curve instead of staggering")
        for provider in [CloudProvider.openAI,.anthropic] {
            let planner = CloudPlanner(baseURL:"https://example.invalid/t09stagger/v1",apiKey:"fixture",
                                       model:"fixture",provider:provider,session:session)
            let cloud = try await planner.plan(prompt:goal,context:PlannerContext(project:base))
            check(cloud.actions == exact.actions,"stagger intercepted planner \(provider)")
            let wrong = try await planner.plan(prompt:clear,context:PlannerContext(project:base))
            check(wrong.actions.isEmpty,"stagger set cannot substitute for restore \(provider)")
        }
        var expected = base
        _ = try CurveStudio.apply(.stagger(steps:4),"水青",from:1,to:1,in:&expected)
        let vm = AppModel(); vm.project = base
        await vm.sendChat("预演：" + goal)
        guard let preview = vm.pendingStudioReview else { check(false,"stagger preview"); return }
        check(preview.proposed == expected && vm.project == base && !vm.history.canUndo,"stagger private preview")
        vm.finishStudioReview(preview,apply:false)
        check(vm.project == base && vm.pendingStudioReview == nil,"stagger preview cancelled")
        await vm.sendChat("预演：" + goal)
        guard let stale = vm.pendingStudioReview else { check(false,"stagger stale review"); return }
        vm.revision += 1; vm.finishStudioReview(stale,apply:true)
        check(vm.project == base && vm.lastStudioReceipt == nil,"stagger stale review refused")
        await vm.sendChat("预演：" + goal)
        guard let offer = vm.pendingStudioReview else { check(false,"stagger commit review"); return }
        vm.finishStudioReview(offer,apply:true)
        check(vm.project == expected && vm.history.undoStack.count == 1 &&
              vm.lastStudioReceipt?.tools == ["curve_ease"],"stagger native and chat result")
        let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let digest = try await builtin("检查曲线组",reopened)
        if let query = digest.actions.first {
            let status = StudioDiscovery.answer(query,in:reopened,at:1.375)
            check(status.contains("阶梯错动 4 级 · easeIn"),"stagger readback retains original easing")
        } else { check(false,"stagger readback query") }
        let restored = try await edited(clear,reopened)
        check(restored.layers == base.layers,"stagger clear via local chat restores all authored channels")
        var history = vm.history
        check(history.undo(current:vm.project,time:0)?.0 == base,"stagger undo restores group and channels")
        check(history.redo(current:base,time:0)?.0 == expected,"stagger redo")
        try staggerStage(base:base,goal:goal,expected:expected)
        await curveOverlayAgentWire(base:base,goal:goal,expected:expected,actionJSON:staggerAction)
        if failures.count == failed {
            print("PASS T09 STAGGER Agent: \(total-initial) checks, planner fixtures, chat, inspection, cancellation, history and private Agent stage.")
        }
    }

    @MainActor private static func staggerStage(base:Project,goal:String,expected:Project) throws {
        func call(_ name:String,_ args:[String:Any]) throws -> StudioToolCall {
            try .init(id:"stagger",name:name,arguments:args)
        }
        var stage = AnimationAgent.Stage(project:base,goal:goal,at:0)
        let read = try call("inspect_curve_value",["channel":"layer:水青:x","time":1.375])
        let before = stage.read(read)
        check(before["stagger_steps"] as? Int == 0,"Agent sees original curve")
        let contract = stage.read(try call("describe_tool",["id":"curve_ease","page":1]))
        if let pages = contract["pages"] as? Int,pages > 1 {
            for page in 2...pages {
                let reply = stage.read(try call("describe_tool",["id":"curve_ease","page":page]))
                check(reply["ok"] as? Bool == true,"Agent sees whole curve contract")
            }
        }
        var rejected = stage
        let swapped = staggerAction.replacingOccurrences(of:"\"value\":4",with:"\"value\":8")
        let wrong = try call("apply_edit",["action_json":swapped])
        check(rejected.prepare(wrong) == nil && rejected.draft == base,"Agent cannot swap stagger count")
        let write = try call("apply_edit",["action_json":staggerAction])
        guard let plan = stage.prepare(write) else { check(false,"Agent stagger preparation"); return }
        let proposal = PreparedPlan.baked(plan, project: stage.draft, at: 0)
        let receipt = AnimationAgent.Stage.receiving(&stage,prepared:proposal,requested:plan)
        check(receipt["ok"] as? Bool == true && stage.draft == expected && !stage.checkedAfterEdit,
              "Agent native result, still needs inspection")
        let after = stage.read(read)
        let target = 24.0 + 88.0/64.0  // easeIn on the plateau at 1.25, not 1.375
        check(after["base_easing"] as? String == "easeIn" && after["segment_motion"] as? String == "stagger" &&
              after["stagger_steps"] as? Int == 4 && after["authored"] as? Double == target &&
              after["evaluated"] as? Double == target && after["pixel_verified"] as? Bool == false,
              "Agent observes both the authored step and its actual layer-local evaluation")
        let finish = try call("finish_task",["outcome":"complete","note":"已按原缓动预演四级阶梯错动"])
        check(stage.read(finish)["ok"] as? Bool == false && stage.sealed() == nil,
              "one scalar sample cannot prove every changed key")
        let other = stage.read(try call("inspect_curve_stagger",["group":"琥珀"]))
        check(other["ok"] as? Bool == false,"unrelated curve group cannot verify the edit")
        let proof = stage.read(try call("inspect_curve_stagger",["group":"水青"]))
        check(proof["verified"] as? Bool == true && proof["changed_keys"] as? Int == 1 &&
              proof["base_curves_preserved"] as? Bool == true,"exact private native stagger replay")
        check(stage.read(finish)["ok"] as? Bool == true && stage.sealed()?.editedProject == expected,
              "Agent offers native stagger candidate for local review")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor private static func reboundReview() async throws {
        let start = total, failed = failures.count
        let source = try MotionFixture.project()
        let prefix = "曲线组缓动 水青 1到1秒 "
        let bounce = #"{"preset":"curve_ease","target":"水青","from":1,"to":1,"shape":"customBounce","value":4,"x":0.75}"#
        let elastic = #"{"preset":"curve_ease","target":"水青","from":1,"to":1,"shape":"customElastic","value":0.25,"hint":"reverse"}"#
        let clear = #"{"preset":"curve_ease","target":"水青","from":1,"to":1,"shape":"clearRebound"}"#
        let fields = StudioSuite.requiredNumbersByShape("curve_ease")
        check(fields?["customBounce"] == ["from","to","value","x"] &&
              fields?["customElastic"] == ["from","to","value"],"Agent lists mandatory rebound fields")
        for raw in [bounce.replacingOccurrences(of:",\"x\":0.75",with:""),
                    elastic.replacingOccurrences(of:",\"hint\":\"reverse\"",with:""),
                    elastic.replacingOccurrences(of:"reverse",with:"backwards"),
                    clear.replacingOccurrences(of:",\"from\":1",with:"")] {
            check((try? JSONDecoder().decode(ActionSpec.self,from:Data(raw.utf8))) == nil,"reject missing or invalid rebound fields")
        }
        for text in ["自定义弹跳 0次 高度比0.75","自定义弹跳 3次 高度比1.2","自定义弹性 幅度0.25",
                     "自定义弹性 幅度1.5 反向","clearRebound","自定义弹性 幅度0.25 正向 附加"] {
            check(StudioPhrases.plan(prefix+text)?.actions.isEmpty != false,"reject incomplete rebound "+text)
        }
        let cases:[(String,String,SegmentMotion?)] = [
            ("自定义弹跳 4次 高度比0.75",bounce,.bounce(count:4,height:0.75)),
            ("自定义弹性 幅度0.25 正向",elastic.replacingOccurrences(of:"reverse",with:"forward"),.elastic(amplitude:0.25,reverse:false)),
            ("自定义弹性 幅度0.25 反向",elastic,.elastic(amplitude:0.25,reverse:true)),
            ("取消自定义回弹",clear,nil)]
        var base = source
        for (phrase,raw,effect) in cases {
            let goal = prefix+phrase, reply = try await builtin(goal,base)
            let wire = try PlanParser.parse("{\"actions\":["+raw+"]}")
            check(reply.actions.count == 1 && reply.actions == wire.actions,"same exact rebound via typed action and chat")
            let prompt = StudioDeviceBrief.make(prompt:goal,context:PlannerContext(project:base))
            check(prompt?.instructions.contains("customBounce|customElastic|clearRebound") == true,"whole rebound contract available")
            var other = wire; other.actions[0].target = "琥珀"
            check(StudioActions.checkedModelPlan(other,prompt:goal).actions.isEmpty,"wrong group rejected")
            other = wire; other.actions[0].from = 0
            check(StudioActions.checkedModelPlan(other,prompt:goal).actions.isEmpty,"wrong interval rejected")
            other = wire; other.actions[0].shape = "easeOutBounce"; other.actions[0].x = 0
            other.actions[0].value = 0; other.actions[0].hint = ""
            check(StudioActions.checkedModelPlan(other,prompt:goal).actions.isEmpty,"fixed ease cannot replace user parameters")
            if let effect {
                other = wire
                if effect.mode == .customBounce { other.actions[0].x = 0.25 }
                else { other.actions[0].hint = effect.b == 1 ? "forward" : "reverse" }
                check(StudioActions.checkedModelPlan(other,prompt:goal).actions.isEmpty,"reject changed height or direction")
            }
            var expected = base
            _ = try CurveStudio.apply(.rebound(effect),"水青",from:1,to:1,in:&expected)
            let vm = AppModel(); vm.project = base
            await vm.sendChat("预演："+goal)
            guard let first = vm.pendingStudioReview else { check(false,"missing native rebound review"); return }
            check(first.proposed == expected && vm.project == base && !vm.history.canUndo,"private rebound draft")
            vm.finishStudioReview(first,apply:false)
            check(vm.project == base && vm.pendingStudioReview == nil,"cancel private rebound")
            await vm.sendChat("预演："+goal)
            guard let stale = vm.pendingStudioReview else { check(false,"missing stale rebound"); return }
            vm.revision += 1; vm.finishStudioReview(stale,apply:true)
            check(vm.project == base && !vm.history.canUndo,"stale rebound rejected")
            await vm.sendChat("预演："+goal)
            guard let current = vm.pendingStudioReview else { check(false,"missing rebound offer"); return }
            vm.finishStudioReview(current,apply:true)
            let opened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(opened == expected && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,"one reopened rebound edit")
            let track = opened.layers[0].anim.x
            check(track.keys[1].motion == effect && track.keys[1].easing == .linear,"preserve linear base beneath overlay")
            let plan = try MohoPreflight.actionScalarPlan([track],duration:opened.duration,clock:opened.frameClock)
            check(plan?.samplesEveryFrame == (effect != nil),"Moho action uses dense samples only while overlay is present")
            let warning = MohoPreflight.inspect(opened).findings.first { $0.code == "customRebound" }
            check(effect == nil ? warning == nil : (warning?.level == .approximation && warning?.count == 1),
                  "Moho preflight reports sampled curve without native parameter claim")
            let visible = try StandaloneSVG.encode(opened,time:1.375)
            let original = try StandaloneSVG.encode(source,time:1.375)
            check((visible != original) == (effect != nil),"actual sampled SVG changes and restores")
            try reboundStage(base:base,goal:goal,expected:expected,raw:raw,effect:effect)
            await curveOverlayAgentWire(base:base,goal:goal,expected:expected,actionJSON:raw,rebound:effect?.mode.rawValue ?? "none")
            vm.undo(); check(vm.project == base,"single undo restores previous overlay or original")
            base = opened
        }
        check(base.layers == source.layers,"clearing rebound restores every layer and key")
        if failures.count == failed { print("PASS T09 REBOUND Agent: \(total-start) explicit edits, review, reopen, three wire adapters and receipts.") }
    }

    @MainActor private static func reboundStage(base:Project,goal:String,expected:Project,raw:String,effect:SegmentMotion?) throws {
        func call(_ name:String,_ args:[String:Any]) throws -> StudioToolCall {
            try .init(id:"rebound",name:name,arguments:args)
        }
        var stage = AnimationAgent.Stage(project:base,goal:goal,at:0)
        let sample = try call("inspect_curve_value",["channel":"layer:水青:x","time":1.375])
        _ = stage.read(sample)
        let contract = stage.read(try call("describe_tool",["id":"curve_ease","page":1]))
        if let pages = contract["pages"] as? Int, pages > 1 {
            for i in 2...pages { _ = stage.read(try call("describe_tool",["id":"curve_ease","page":i])) }
        }
        let inspect = try call("inspect_curve_rebound",["group":"水青"])
        check(stage.read(inspect)["ok"] as? Bool == false,"no premature rebound receipt")
        var refused = stage
        let wrong = try call("apply_edit",["action_json":raw.replacingOccurrences(of:"水青",with:"琥珀")])
        check(refused.prepare(wrong) == nil && refused.draft == base,"Agent cannot swap rebound target")
        let write = try call("apply_edit",["action_json":raw])
        guard let plan = stage.prepare(write) else { check(false,"Agent rebound preparation"); return }
        let prepared = PreparedPlan.baked(plan, project: stage.draft, at: 0)
        let edit = AnimationAgent.Stage.receiving(&stage,prepared:prepared,requested:plan)
        check(edit["verify_with_inspect_curve_rebound"] as? [String:String] == ["group":"水青"] &&
              stage.draft == expected,"rebound receipt returns exact address")
        let state = stage.read(sample)
        let mode = effect?.mode.rawValue ?? "none"
        check(state["segment_motion"] as? String == mode && state["base_easing"] as? String == "linear" &&
              state["authored"] as? Double == expected.layers[0].anim.x.value(at:1.375),"actual segment mode and authored value")
        let finish = try call("finish_task",["outcome":"complete","note":"回弹参数已核实"])
        check(stage.read(finish)["ok"] as? Bool == false && stage.sealed() == nil,"single sample insufficient")
        let other = stage.read(try call("inspect_curve_rebound",["group":"琥珀"]))
        let wrongKind = stage.read(try call("inspect_curve_stagger",["group":"水青"]))
        check(other["ok"] as? Bool == false && wrongKind["ok"] as? Bool == false,"different group or mode invalid")
        let proof = stage.read(inspect)
        check(proof["verified"] as? Bool == true && proof["base_curves_preserved"] as? Bool == true &&
              proof["changed_keys"] as? Int == 1 && proof["segment_motion"] as? String == mode &&
              proof["pixel_verified"] as? Bool == false,"exact authoring replay, not a pixel claim")
        for result in [proof,state] {
            if effect?.mode == .customBounce {
                check(result["bounce_count"] as? Int == 4 && result["height_ratio"] as? Double == 0.75,"read exact rebound ratio")
            } else if let effect {
                check(result["elastic_amplitude"] as? Double == 0.25 &&
                      result["direction"] as? String == (effect.b == 1 ? "reverse" : "forward"),"read elastic direction")
            } else { check(result["bounce_count"] == nil && result["elastic_amplitude"] == nil,"clear removes rebound fields") }
        }
        check(stage.read(finish)["ok"] as? Bool == true && stage.sealed()?.editedProject == expected,"verified rebound is reviewable")
    }
}
#endif
