import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    static let freehand19Wire = #"""
    {"actions":[{"preset":"vector_brush","target":"潮线","hint":"new","shape":"freehand","size":40,"color":"#457AFC","text":"40,110,0.2 132,110,0.2 226,110,1 324,110,0.35 420,110,0.35"}]}
    """#
    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func freehand19(session:URLSession) async throws {
        let before = total, initial = failures.count
        var p = Project(name:"慢潮 · 压感校准")
        p.canvasWidth = 512; p.canvasHeight = 384; p.duration = 2; p.fps = 24; p.transparentBackground = true
        let points = [Vec2(40,110),Vec2(132,110),Vec2(226,110),Vec2(324,110),Vec2(420,110)]
        let forces = [0.2,0.2,1,0.35,0.35]
        let original = try VectorBrush.freehand(points,pressure:forces,width:40,color:"#457AFC",smooth:true,closed:false)
        let phrase = "新建矢量画笔 潮线 压感线 宽40 #457AFC 40,110,0.2 132,110,0.2 226,110,1 324,110,0.35 420,110,0.35"
        let local = try await builtin(phrase,p)
        let expected = try PlanParser.parse(freehand19Wire)
        check(local.actions == expected.actions && StudioWork.valid(expected.actions[0]),"D08 registered exact pressure samples")
        for provider in [CloudProvider.openAI,.anthropic] {
            let cloud = CloudPlanner(baseURL:"https://example.invalid/pressure19/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
            let plan = try await cloud.plan(prompt:phrase,context:PlannerContext(project:p))
            check(plan.actions == expected.actions,"D08 mock \(provider) preserves pressures")
            let prep = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
            check(prep.editedProject?.layers.first?.art?.shapes.first == original,"D08 mock exact editable pressure output")
        }
        for isChat in [true,false] {
            let vm = AppModel(); vm.project = p
            func send() async {
                if isChat { await vm.sendChat(phrase) } else { await vm.generateAnimation(phrase,inChat:false) }
            }
            await send()
            guard let cancel = vm.pendingStudioReview else { check(false,"D08 no first proposal \(vm.notices)"); continue }
            check(vm.project == p && !vm.history.canUndo,"D08 model does not draw until approval")
            vm.finishStudioReview(cancel,apply:false)
            check(vm.project == p && !vm.history.canUndo,"D08 cancellation")
            await send()
            guard let review = vm.pendingStudioReview else { check(false,"D08 no proposal on repeat"); continue }
            vm.finishStudioReview(review,apply:true)
            let project = vm.project
            check(project.layers.count == 1 && project.layers.first?.art?.shapes.first == original &&
                  vm.lastStudioReceipt?.tools == ["vector_brush"] && vm.history.undoStack.count == 1,"D08 actual gesture-equivalent stroke via chat/advanced")
            if let root = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"] {
                let folder = URL(fileURLWithPath:root,isDirectory:true).appendingPathComponent("D08-Pressure")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let name = isChat ? "Chat" : "Panel"
                let pack = folder.appendingPathComponent("\(name).animuse-pack")
                try ProjectPack.save(project,audioURL:nil,to:pack)
                let saved = try ProjectPack.load(Data(contentsOf:pack)).0
                check(saved.layers[0].art?.shapes.first == original && saved == project,"D08 source widths reopen before rendering")
                try HTMExport.encode(project:saved,audio:nil,options:.init(fps:24)).write(to:folder.appendingPathComponent("\(name).html"),atomically:true,encoding:.utf8)
                try StandaloneSVG.encode(saved,time:0).write(to:folder.appendingPathComponent("\(name).svg"))
                if let receipt = vm.lastStudioReceipt {
                    try Data(receipt.json.utf8).write(to:folder.appendingPathComponent("\(name).receipt.json"))
                }
                try phrase.write(to:folder.appendingPathComponent("命令.txt"),atomically:true,encoding:.utf8)
            }
            vm.undo(); check(vm.project == p && !vm.history.canUndo,"D08 atomic undo")
        }
        try await pressureOpacityChat(p)
        if failures.count == initial { print("PASS D08 AI: \(total-before) direct chat/advanced and two mock transports; preview, cancel, commit, project reopen and undo.") }
    }
    #endif
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func pressureOpacityChat(_ source: Project) async throws {
        typealias Object = [String:Any]
        let phrase = "新建矢量画笔 潮线 压感线 宽40 #457AFC 压感透明80 等宽 40,110,0.2 132,110,0.2 226,110,1 324,110,0.35 420,110,0.35"
        let creation = ##"{"preset":"vector_brush","target":"潮线","shape":"freehand","hint":"new","color":"#457AFC","size":40,"value":80,"side":"constant","text":"40,110,0.2 132,110,0.2 226,110,1 324,110,0.35 420,110,0.35"}"##
        let update = "沿线笔压 潮线 0 压感透明 40"
        let tune = #"{"preset":"ink_profile","target":"潮线","text":"0 压感透明 40"}"#
        let local = try await builtin(phrase,source)
        let literal = "工具调用 {\"request\":\"\(phrase)\",\"actions\":[\(creation)]}"
        check(local.actions.count == 1 && StudioBridge.literal(literal)?.actions == local.actions,
              "pressure opacity exact Chinese / strict JSON")
        guard let requested = local.actions.first else { return }
        for field in 0...6 {
            var changed = local
            switch field {
            case 0: changed.actions[0].side = ""
            case 1: changed.actions[0].value = 50
            case 2: changed.actions[0].text = "12,20,0.6 26,48,0.2"
            case 3: changed.actions[0].value = 0; changed.actions[0].side = ""
            case 4: changed.actions[0].target = "错层"
            case 5: changed.clearFirst = true
            default: changed.actions[0].preset = "raw"
            }
            let no = StudioActions.checkedModelPlan(changed,prompt:phrase)
            check(no.actions.isEmpty && !no.clearFirst,"pressure opacity substituted field \(field)")
        }
        for field in 0...6 {
            var bad = requested
            switch field {
            case 0: bad.value = 100.1
            case 1: bad.value = -1
            case 2: bad.value = 0
            case 3: bad.text = "50,12 70,60"
            case 4: bad.shape = "blob"
            case 5: bad.side = "invented"
            default: bad.value = 15.5
            }
            check(!StudioWork.valid(bad),"pressure opacity rejects bad field \(field)")
        }
        let vm = AppModel(); vm.project = source
        await vm.sendChat(phrase)
        guard let first = vm.pendingStudioReview else { check(false,"pressure opacity no preview"); return }
        check(vm.project == source && !vm.history.canUndo,"pressure approval before drawing")
        vm.finishStudioReview(first,apply:false)
        check(vm.project == source && !vm.history.canUndo,"pressure cancellation")
        await vm.sendChat(literal)
        guard let next = vm.pendingStudioReview else { check(false,"pressure literal missing preview"); return }
        vm.finishStudioReview(next,apply:true)
        let created = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        guard let path = created.layers.first?.art?.shapes.first, let profile = path.ink else {
            check(false,"missing pressure ink"); return
        }
        check(profile.stops.map(\.hex) == ["#457AFC5C","#457AFC5C","#457AFC","#457AFC7A","#457AFC7A"] &&
              profile.stops.allSatisfy { $0.width == 40 } && vm.history.undoStack.count == 1,"pressure creation RGBA")
        let inspect = try await builtin("检查矢量层",created)
        if let a = inspect.actions.first {
            let text = StudioDiscovery.answer(a,in:created)
            check(text.contains("压感透明 80%") && text.contains("#457AFC5C") && text.contains("压力0.2"),
                  "pressure inspection reports sample and alpha")
        } else { check(false,"missing vector inspection") }
        var direct = created
        try direct.layers[0].setPressureOpacity(shape:0,strength:40)
        let expected = try await builtin(update,created)
        let draft = PreparedPlan.baked(expected, project: created, at: 0)
        check(draft.editedProject == direct,"retune identical to direct controller")
        let epoch = UUID()
        var history = History()
        if let pending = StudioReview(draft,original:created,epoch:epoch,revision:3,request:update,at:0,inChat:true,wasPlaying:false) {
            check(pending.accept(current:created,time:0,epoch:epoch,revision:4,history:&history) == nil &&
                  !history.canUndo,"pressure retune stale rejection")
        } else { check(false,"retune did not offer review") }
        await vm.sendChat(update)
        guard let review = vm.pendingStudioReview else { check(false,"pressure retune chat"); return }
        vm.finishStudioReview(review,apply:true)
        check(vm.project == direct && vm.lastStudioReceipt?.tools == ["ink_profile"],"pressure commit exactly reuses captures")
        vm.undo(); check(vm.project == created,"retune one undo")
        vm.undo(); check(vm.project == source,"stroke one undo")

        let drift = "沿线笔压 潮线 0 压感变色 120 -20 -30"
        let payload = #"{"preset":"ink_profile","target":"潮线","text":"0 压感变色 120 -20 -30"}"#
        let planned = try await builtin(drift,created)
        let strict = "工具调用 {\"request\":\"\(drift)\",\"actions\":[\(payload)]}"
        check(planned.actions.count == 1 && StudioBridge.literal(strict)?.actions == planned.actions,
              "drift exact Chat and JSON")
        guard let operation = planned.actions.first else { return }
        for text in ["0 压感变色 20 10", "0 压感变色 181 0 0", "0 压感变色 20 101 0",
                     "0 压感变色 20 30 -101", "0 压感变色 20.1 0 0", "0 压感变色 20 0 0 0"] {
            var bad = operation; bad.text = text
            check(!StudioWork.valid(bad),"reject malformed drift \(text)")
        }
        for text in ["0 压感变色 -120 -20 -30","0 压感变色 120 20 -30",
                     "0 压感变色 120 -20 30","1 压感变色 120 -20 -30","0 压感透明 25"] {
            var changed = planned; changed.actions[0].text = text
            let rejected = StudioActions.checkedModelPlan(changed,prompt:drift)
            check(rejected.actions.isEmpty && !rejected.clearFirst,"cannot replace requested hue, saturation, value or shape")
        }
        var tinted = created
        try tinted.layers[0].setPressureDrift(shape:0,drift:.init(hue:120,saturation:-20,value:-30))
        let stagePlan = PreparedPlan.baked(planned, project: created, at: 0)
        check(stagePlan.editedProject == tinted && stagePlan.report.items.first?.status.contains("点 2 #457AFC → #B0536E") == true,
              "drift preflight gives original and authored colour")
        let brush = AppModel(); brush.project = created
        await brush.sendChat(drift)
        guard let rejected = brush.pendingStudioReview else { check(false,"no drift preview"); return }
        check(brush.project == created && !brush.history.canUndo,"drift not applied without approval")
        brush.finishStudioReview(rejected,apply:false)
        check(brush.project == created && !brush.history.canUndo,"cancel drift")
        await brush.sendChat(drift)
        guard let approved = brush.pendingStudioReview else { check(false,"no repeat drift preview"); return }
        brush.finishStudioReview(approved,apply:true)
        let roundTrip = try ProjectFile.decode(JSONEncoder().encode(brush.project))
        check(roundTrip == tinted && brush.lastStudioReceipt?.tools == ["ink_profile"],"drift archive and exact command")
        if let inspectAction = inspect.actions.first {
            let text = StudioDiscovery.answer(inspectAction,in:roundTrip)
            check(text.contains("压感变色 H 120° · S -20 · V -30") && text.contains("#B0536E"),
                  "vector inspection reports drift and changed sample")
        }
        brush.undo(); check(brush.project == created,"one undo restores colour and pressure")

        let pick = "沿线笔压 潮线 0 压感变色 满压色 #FF0000"
        let primary = "沿线笔压 潮线 0 压感变色 主色 #0000FF"
        var chosen = created
        try chosen.layers[0].setPressureSwatch(shape:0,choice:.full("#FF0000"))
        let ink = chosen.layers[0].art!.shapes[0].ink!
        check(ink.driftSummary?.drift == InkStop.Drift(hue:137,saturation:27,value:1) &&
              ink.driftSummary?.fullRGB == "#FF0103","integer relative HSV target, not raw RGB")
        var moved = chosen
        try moved.layers[0].setPressureSwatch(shape:0,choice:.primary("#0000FF"))
        for text in ["0 压感变色 满压色 #00000000","0 压感变色 原色 #FEED00",
                     "0 压感变色 满压色 000000","0 压感变色 主色 #FFF","0 压感变色 主色 #ffrrbb"] {
            var bad = operation; bad.text = text
            check(!StudioWork.valid(bad),"strict swatch rejection")
        }
        let selected = try await builtin(pick,created)
        var changed = selected
        guard changed.actions.count == 1 else { check(false,"missing swatch plan"); return }
        changed.actions[0].text = "0 压感变色 主色 #FF0000"
        check(StudioActions.checkedModelPlan(changed,prompt:pick).actions.isEmpty,
              "same RGB cannot authorize a different kind of edit")
        for (message,expected) in [(pick,chosen),(primary,moved)] {
            let prior = brush.project
            await brush.sendChat(message)
            guard let proposal = brush.pendingStudioReview else { check(false,"swatch proposal"); return }
            check(brush.project == prior && proposal.proposed == expected,"swatch review remains a draft")
            brush.finishStudioReview(proposal,apply:true)
            check(try ProjectFile.decode(JSONEncoder().encode(brush.project)) == expected,"swatch reopen")
        }
        brush.undo(); check(brush.project == chosen,"rebase undo")
        brush.undo(); check(brush.project == created,"picker undo")

        try await inkSwatchWire(base:created,goal:pick,expected:chosen,
            actionJSON:##"{"preset":"ink_profile","target":"潮线","text":"0 压感变色 满压色 #FF0000"}"##)
        try await inkSwatchWire(base:chosen,goal:primary,expected:moved,
            actionJSON:##"{"preset":"ink_profile","target":"潮线","text":"0 压感变色 主色 #0000FF"}"##)

        // Feed actual native tool decoders with synthetic envelopes only.
        // No network, cloud credentials or fixture-only editing functions.
        for kind in [StudioDispatch.Wire.completions,.messages,.responses] {
            let wire = try StudioToolSession.ToolWire(provider:kind == .messages ? .anthropic : .openAI,
                baseURL:"https://example.invalid/v1" + (kind == .responses ? "/responses" : ""),key:"fixture",model:"unit")
            check(wire.kind == kind,"pressure transport selection")
            func call(_ name:String, _ args:Object) throws -> StudioToolCall {
                let raw = String(decoding:try JSONSerialization.data(withJSONObject:args),as:UTF8.self)
                let id = "opacity-" + name
                let packet:Object
                switch kind {
                case .completions:
                    packet = ["choices":[["finish_reason":"tool_calls","message":["role":"assistant","tool_calls":[
                        ["id":id,"type":"function","function":["name":name,"arguments":raw]]
                    ]]]]]
                case .messages:
                    packet = ["role":"assistant","stop_reason":"tool_use","content":[
                        ["type":"tool_use","id":id,"name":name,"input":args]
                    ]]
                case .responses:
                    packet = ["status":"completed","output":[
                        ["type":"function_call","call_id":id,"name":name,"arguments":raw]
                    ]]
                }
                return try wire.decode(JSONSerialization.data(withJSONObject:packet))
            }
            var stage = AnimationAgent.Stage(project:source,goal:phrase+"；"+update,at:0)
            let scene = try call("inspect_project",["kind":"scene","page":1])
            let finish = try call("finish_task",["outcome":"complete","note":"笔压已核对"])
            _ = stage.read(scene)
            for id in ["vector_brush","ink_profile"] {
                var page = 1
                while !stage.discovered.contains(id), page <= 8 {
                    let contract = stage.read(try call("describe_tool",["id":id,"page":page]))
                    guard contract["ok"] as? Bool == true else { check(false,"missing contract \(id)"); return }
                    page += 1
                }
            }
            // A retune requires inspection of retained samples, not just a
            // list of layers. Failures must not mutate the private copy.
            var unread = AnimationAgent.Stage(project:created,goal:update,at:0)
            _ = unread.read(scene)
            for page in 1...8 where !unread.discovered.contains("ink_profile") {
                _ = unread.read(try call("describe_tool",["id":"ink_profile","page":page]))
            }
            let adjust = try call("apply_edit",["action_json":tune])
            check(unread.discovered.contains("ink_profile") && unread.prepare(adjust) == nil &&
                  unread.draft == created,"pressure retune requires exact pre-read")
            for (raw,percent) in [(creation,80),(tune,40)] {
                guard let plan = stage.prepare(try call("apply_edit",["action_json":raw])) else {
                    check(false,"pressure Agent prepare \(kind) \(percent)"); return
                }
                let applied = PreparedPlan.baked(plan, project: stage.draft, at: 0)
                let receipt = AnimationAgent.Stage.receiving(&stage,prepared:applied,requested:plan)
                guard let address = receipt["verify_with_inspect_ink"] as? Object else {
                    check(false,"pressure receipt \(receipt)"); return
                }
                _ = stage.read(scene)
                var wrong = address; wrong["time"] = 0.5
                _ = stage.read(try call("inspect_ink",wrong))
                check(!stage.checkedAfterEdit && stage.read(finish)["ok"] as? Bool != true,
                      "generic or off-time reads cannot seal a pressure edit")
                let observation = stage.read(try call("inspect_ink",address))
                check(stage.checkedAfterEdit && observation["pressure_opacity_percent"] as? Int == percent &&
                      observation["pressure_count"] as? Int == 5 &&
                      observation["pressure_alpha_min"] as? Int == (percent == 80 ? 92 : 173) &&
                      observation["pressure_alpha_max"] as? Int == 255,"pressure Agent exact summary")
                let rows = observation["stops"] as? [Object]
                check(rows?.first?["pressure"] as? Double == 0.2 &&
                      rows?.first?["base_rgba"] as? String == (percent == 80 ? "#457AFC5C" : "#457AFCAD"),
                      "pressure Agent source readback")
                if percent == 80 { check(stage.read(finish)["ok"] as? Bool != true,"cannot omit requested retune") }
            }
            check(stage.read(finish)["ok"] as? Bool == true && stage.sealed()?.editedProject?.layers.first?.art ==
                  direct.layers.first?.art,"pressure Agent verified both actions \(kind)")

            var color = AnimationAgent.Stage(project:created,goal:drift,at:0)
            _ = color.read(scene)
            for page in 1...8 where !color.discovered.contains("ink_profile") {
                _ = color.read(try call("describe_tool",["id":"ink_profile","page":page]))
            }
            let edit = try call("apply_edit",["action_json":payload])
            let exact: Object = ["target":"潮线","shape":0,"page":1,"time":0]
            let probe = try call("inspect_ink",exact)
            check(color.prepare(edit) == nil && color.draft == created,"drift requires source inspection")
            let pre = color.read(probe)
            check(pre["pressure_hsv"] as? [Int] == [0,0,0] && pre["pressure_drift_count"] as? Int == 5,
                  "drift inspectable before editing")
            check(color.prepare(adjust) == nil && color.draft == created,"drift cannot be replaced by opacity")
            guard let command = color.prepare(edit) else { check(false,"drift prepare \(kind)"); return }
            let result = PreparedPlan.baked(command, project: created, at: 0)
            var forged = tinted
            try forged.layers[0].setInkStop(shape:0,command:1,width:9,hex:"#5C4AED5C")
            let alternate = PreparedPlan(scene:command,report:result.report,verifiedProject:forged)
            var tamper = color
            check(AnimationAgent.Stage.receiving(&tamper,prepared:alternate,requested:command)["ok"] as? Bool != true && tamper.draft == created,
                  "drift cannot smuggle a width edit past a matching summary")
            let receipt = AnimationAgent.Stage.receiving(&color,prepared:result,requested:command)
            guard let verify = receipt["verify_with_inspect_ink"] as? Object else {
                check(false,"missing drift verification address \(receipt)"); return
            }
            var wrong = verify; wrong["time"] = 0.5
            _ = color.read(try call("inspect_ink",wrong))
            check(!color.checkedAfterEdit && color.read(finish)["ok"] as? Bool != true,"drift requires exact time")
            let post = color.read(try call("inspect_ink",verify))
            let sample = post["pressure_example"] as? Object
            check(color.checkedAfterEdit && post["pressure_hsv"] as? [Int] == [120,-20,-30] &&
                  post["pressure_shifted"] as? Int == 5 && post["pressure_alpha_min"] as? Int == 92,
                  "drift readback with alpha intact")
            check(sample?["command"] as? Int == 2 && sample?["source_rgb"] as? String == "#457AFC" &&
                  sample?["base_rgba"] as? String == "#B0536E","drift strongest changed command")
            check(color.read(finish)["ok"] as? Bool == true && color.sealed()?.editedProject == tinted,
                  "drift verified and sealed \(kind)")
            for (goal,starting,expected,body) in [
                (pick,created,chosen,##"{"preset":"ink_profile","target":"潮线","text":"0 压感变色 满压色 #FF0000"}"##),
                (primary,chosen,moved,##"{"preset":"ink_profile","target":"潮线","text":"0 压感变色 主色 #0000FF"}"##)
            ] {
                var session = AnimationAgent.Stage(project:starting,goal:goal,at:0)
                _ = session.read(scene)
                for page in 1...8 where !session.discovered.contains("ink_profile") {
                    _ = session.read(try call("describe_tool",["id":"ink_profile","page":page]))
                }
                let replace = try call("apply_edit",["action_json":body])
                check(session.prepare(replace) == nil,"requires exact source read")
                _ = session.read(probe)
                check(session.prepare(edit) == nil,"reject HSV substitution for swatch")
                guard let exactPlan = session.prepare(replace) else { check(false,"swatch prepare"); return }
                let applied = PreparedPlan.baked(exactPlan, project: starting, at: 0)
                let report = AnimationAgent.Stage.receiving(&session,prepared:applied,requested:exactPlan)
                guard let address = report["verify_with_inspect_ink"] as? Object else {
                    check(false,"missing swatch receipt"); return
                }
                _ = session.read(scene)
                check(!session.checkedAfterEdit,"a project summary cannot verify pigment")
                let read = session.read(try call("inspect_ink",address))
                let pressure = expected.layers[0].art!.shapes[0].ink!.driftSummary!
                check(read["pressure_full_rgb"] as? String == pressure.fullRGB &&
                      read["pressure_hsv"] as? [Int] == [137,27,1] &&
                      read["pressure_alpha_min"] as? Int == 92,"actual full-force and alpha")
                check(session.read(finish)["ok"] as? Bool == true && session.sealed()?.editedProject == expected,
                      "verified exact swatch via \(kind)")
            }
        }
    }
}
#endif
