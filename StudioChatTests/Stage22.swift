import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private final class Router22Transport: URLProtocol {
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        // The Anthropic wire reads the model listing before its first request.
        if serveFixtureModelListing() { return }
        guard let client, let url = request.url, url.host == "example.invalid",
              let data = fixtureUploadBody(request),
              let obj = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let msgs = obj["messages"] as? [[String:Any]],
              let sys = obj["system"] as? String ?? msgs.first(where: { $0["role"] as? String == "system" })?["content"] as? String,
              sys.hasPrefix(AnimuseTaskManual.cloud), sys.components(separatedBy: AnimuseTaskManual.heading).count == 2,
              let prompt = msgs.first(where:{ $0["role"] as? String == "user" })?["content"] as? String,
              prompt == "帮我把天空的底色改成深蓝 #123456" else {
            client?.urlProtocol(self,didFailWithError:URLError(.badURL)); return
        }
        let response:String
        if sys.contains("Select ordered document-edit") && sys.contains("point_bend") && sys.contains("command.duplicate") {
            response = #"{"tools":["background"],"reply":""}"#
        } else if sys.contains("authorized: background.") && sys.contains("- background:") && !sys.contains("- point_bend:") {
            response = url.path.contains("/bad/") ? #"{"actions":[{"preset":"wave"}]}"# :
                ##"{"actions":[{"preset":"background","color":"#123456"}]}"##
        } else { client.urlProtocol(self,didFailWithError:URLError(.badServerResponse)); return }
        let body:[String:Any] = url.path.hasSuffix("/messages") ?
            ["content":[["type":"text","text":response]]] : ["choices":[["message":["content":response]]]]
        let reply = try! JSONSerialization.data(withJSONObject:body)
        client.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client.urlProtocol(self,didLoad:reply)
        client.urlProtocolDidFinishLoading(self)
    }
}

extension StudioChatTests {
    @MainActor static func stage22() async throws -> Set<String> {
        var p = Project(name:"色卡")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 2
        let bounds = Rect(center:Vec2(100,85),size:Vec2(120,90))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#23354C",commands:Shapes.rect(bounds))])
        p.layers = [Layer(name:"星",kind:.vector,art:art,pivot:bounds.center,bounds:bounds)]
        let surface = MeshStage.Surface(width:4,height:1,rgba:Data([255,0,0,255,0,0,128,128,0,0,0,0,255,0,0,255]))
        let dominant = try SwatchBook.dominant(surface)
        check(dominant == ["#FF0000","#0000FF"],"22 unpremultiply and discard invisible colors")
        let source = p
        let before = try JSONEncoder().encode(p)
        let old = try JSONDecoder().decode(Project.self,from:before)
        check(old.swatchBook == nil && old == p,"22 legacy document")
        let steps = [
            "新建色板 夜景 #102030 #FBA842 #FAECCC","提取色板 暮色 来自 星","选用色板 夜景",
            "色板上色 星 0 填充 夜景 1","替换色板 夜景 #173D63 #FFBA50","删除色板 暮色",
            "基准节点扰动 星 0:1,2 半径 6 种子 17","第1秒横向弯曲 星 0:全部 45度"
        ]
        var proven = Set<String>()
        for prompt in steps {
            guard let parsed = StudioPhrases.plan(prompt), parsed.actions.count == 1 else {
                check(false,"22 parse " + prompt); continue
            }
            let checked = StudioActions.checkedModelPlan(parsed,prompt:prompt)
            let proposal = PreparedPlan.baked(checked, project: p, at: 0)
            let epoch = UUID()
            var history = History()
            guard let review = StudioReview(proposal,original:p,epoch:epoch,revision:11,request:prompt,at:0,inChat:true,wasPlaying:false),
                  review.accept(current:p,time:0,epoch:epoch,revision:12,history:&history) == nil, !history.canUndo,
                  let changed = review.accept(current:p,time:0,epoch:epoch,revision:11,history:&history) else {
                check(false,"22 commit " + prompt + checked.reply); continue
            }
            try ProjectFile.validate(changed)
            let restored = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(changed))
            check(restored == changed && history.undo(current:changed,time:0)?.0 == p,"22 reopen + undo " + prompt)
            if checked.actions.first?.preset == "point_noise" {
                check(PreparedPlan.baked(checked, project: p, at: 0).editedProject == changed,"22 deterministic noise")
            }
            p = restored
            proven.insert(parsed.actions[0].preset)
        }
        check(p.swatchBook?.current?.colors == ["#173D63","#FFBA50"] && p.swatchBook?.palettes.count == 1 &&
              p.layers[0].art?.shapes.first?.fillHex == "#FBA842","22 swatches do not silently recolor art")
        check(p.layers[0].art != source.layers[0].art && p.layers[0].pointAnimation?.key(at:1) != nil,"22 rest and keyed geometry")
        var q = p
        do { try SwatchBook.apply(.paint("夜景",0,p.layers[0].id,[0,77],stroke:false),in:&q); check(false,"22 invalid shape") }
        catch { check(p == q,"22 atomic rejection") }
        let call = ##"工具调用 {"request":"新建色板 夜景 #102030","actions":[{"preset":"swatch_new","target":"夜景","text":"#102030"}]}"##
        check(StudioBridge.literal(call)?.actions.first?.preset == "swatch_new","22 literal accepted")
        for bad in [call.replacingOccurrences(of:"swatch_new",with:"export"),
                    call.replacingOccurrences(of:"\"target\":",with:"\"other\":1,\"target\":"),
                    call.replacingOccurrences(of:"\"actions\":",with:"\"clearFirst\":true,\"actions\":"),
                    call.replacingOccurrences(of:"夜景 #102030",with:"夜景 #111111")] {
            check(StudioBridge.literal(bad)?.actions.isEmpty == true,"22 reject mixed, mismatched or invalid calls")
        }
        let setColor = "点色填充 《星》 形状0 节点1,3 #D93642 强度75%"
        let eraseColor = "清除点色 《星》 形状0 节点1,3"
        var painting = source
        for prompt in [setColor,eraseColor] {
            guard let parsed = StudioPhrases.plan(prompt), let action = parsed.actions.first,
                  StudioDrawing(rawValue:action.preset)?.isPointColor == true else {
                check(false,"point color phrase route " + prompt)
                continue
            }
            let wired:String = prompt == setColor
                ? ##"工具调用 {"request":"点色填充 《星》 形状0 节点1,3 #D93642 强度75%","actions":[{"preset":"point_color_fill","target":"星","from":0,"text":"1,3","color":"#D93642","value":75}]}"##
                : #"工具调用 {"request":"清除点色 《星》 形状0 节点1,3","actions":[{"preset":"point_color_clear","target":"星","from":0,"text":"1,3"}]}"#
            check(StudioBridge.literal(wired)?.actions == parsed.actions,"point pigment canonical tool-call ABI")
            var different = parsed
            different.actions[0].text = "0"
            check(StudioActions.checkedModelPlan(different,prompt:prompt).actions.isEmpty,
                  "rewritten colour point is refused before the model can edit")
            check(StudioActions.checkedModelPlan(parsed,prompt:"把星改得更亮").actions.isEmpty,
                  "no inferred point painting slots")
            let checked = StudioActions.checkedModelPlan(parsed,prompt:prompt)
            let plan = PreparedPlan.baked(checked, project: painting, at: 0)
            let epoch = UUID()
            var undo = History()
            guard let review = StudioReview(plan,original:painting,epoch:epoch,revision:1,
                request:prompt,at:0,inChat:true,wasPlaying:false),
                  review.accept(current:painting,time:0,epoch:epoch,revision:2,history:&undo) == nil,
                  let result = review.accept(current:painting,time:0,epoch:epoch,revision:1,history:&undo)
            else { check(false,"point paint review not available: \(plan.report.items.map(\.status))"); continue }
            if prompt == setColor {
                let values = result.layers[0].art!.shapes[0].pointColors?.vertices
                let red = PointColors.Swatch(hex:"#D93642",strength:0.75)
                check(values == [nil,red,nil,red], "actual edited swatches, only original requested nodes")
            } else { check(result == source,"clearing only requested point colours restores old artwork") }
            let reopen = try ProjectFile.decode(JSONEncoder().encode(result))
            check(reopen == result && undo.undo(current:result,time:0)?.0 == painting,"point paint source persists and one-step undo")
            check(plan.report.items.contains { $0.status.contains(prompt == setColor ? "#D93642" : "恢复原填色") },
                  "agent receipt reads changed pigment instead of counting generic actions")
            painting = result
            proven.insert(action.preset)
        }
        let entries = StudioDirectory.items
        check(entries.allSatisfy { !$0.prompt.isEmpty } && Set(entries.map(\.id)).count == entries.count,"22 unique directory and usable drafts")
        check(StudioBridge.documentIDs == Set(StudioToolScope.contracts.keys),"22 every document action has an ordered contract")
        for entry in entries where [.panel,.command,.desk,.media,.file,.inspect].contains(entry.group) {
            let text = StudioDirectory.sample(entry)
            check(text != nil,"22 local request roundtrip " + entry.id)
        }
        let paired = entries.first { $0.id == "inspect.master_lift_two" }
        let pairedAction = paired.flatMap(StudioDirectory.sample).flatMap(StudioDirectory.localRequest)?.actions.first
        check(pairedAction?.shape == "master_lift_two" && pairedAction?.from == 5 && pairedAction?.to == 8 &&
              pairedAction?.x == 31 && pairedAction?.y == 40,"22 typed paired lift directory handoff preserves both ranges")
        let wrongPair = #"本机工具 {"tool":"inspect.master_lift_two","request":"检查母片留黑 31–40帧"}"#
        check(StudioDirectory.localRequest(wrongPair)?.actions.isEmpty == true &&
              StudioDirectory.single["inspect.master_lift_two"] == nil,
              "22 paired lift requires an exact two-range request, not the single range or an ID-only model sample")
        let wrong = #"本机工具 {"tool":"command.duplicate","request":"执行编辑命令 save"}"#
        check(StudioDirectory.localRequest(wrong)?.actions.isEmpty == true,"22 never confuse local identifiers")
        for panel in StudioTool.allCases {
            check(StudioDirectory.single["panel." + panel.rawValue] == panel.action,"22 panel " + panel.rawValue)
        }
        for command in EditorDesk.Command.allCases {
            let item = StudioDiscovery.localPlan("执行编辑命令 " + command.rawValue)
            check(item?.actions.first == StudioDesk.action("command",target:command.rawValue),"22 desk " + command.rawValue)
        }
        for malformed in [#"{"tools":["command.save","wave"]}"#,#"{"tools":["export"]}"#,#"{"tools":["bogus"]}"#] {
            if case .stop(let result) = StudioBridge.selection(malformed,body:"给星上色") {
                check(result.actions.isEmpty,"22 selector refused")
            } else { check(false,"22 invalid selection accepted") }
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Router22Transport.self]
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        for provider in [CloudProvider.openAI,.anthropic] {
            for mode in ["good","bad"] {
                let cloud = CloudPlanner(baseURL:"https://example.invalid/\(mode)/v1",apiKey:"fixture",model:"test",provider:provider,session:session)
                let plan = try await cloud.plan(prompt:"智能编排：帮我把天空的底色改成深蓝 #123456",context:PlannerContext(project:p))
                check(plan.actions.map(\.preset) == (mode == "good" ? ["background"] : []),"22 two-stage mock \(provider) \(mode)")
            }
        }
        #if ANIMUSE_CONTROLLER_HOST
        let vm = AppModel()
        vm.project = source; vm.plannerKind = .cloud
        await vm.sendChat(call)
        if let review = vm.pendingStudioReview {
            check(vm.lookupCount == 0 && vm.project == source,"22 local-only JSON")
            vm.finishStudioReview(review,apply:true)
            check(vm.project.swatchBook?.selected == "夜景","22 reviewed literal")
        } else { check(false,"22 missing literal review") }
        let colorVM = AppModel()
        colorVM.project = source
        colorVM.plannerKind = .builtin
        for accept in [false,true] {
            await colorVM.sendChat(setColor)
            guard let review = colorVM.pendingStudioReview else {
                check(false,"native chat requires colour preview (accept \(accept))"); break
            }
            check(colorVM.project == source && colorVM.lookupCount == 0,"point paint stage is local and uncommitted")
            colorVM.finishStudioReview(review,apply:accept)
            check(colorVM.project.layers[0].art?.hasPointColors == accept,"only accepted point pigment is visible")
        }
        colorVM.undo()
        check(colorVM.project == source,"real chat undo clears just the staged point pigment")
        vm.selection = .layer(source.layers[0].id)
        for outcome in ["cancel","stale","accept"] {
            await vm.sendChat("执行编辑命令 duplicate")
            guard let handoff = vm.pendingStudioHandoff else { check(false,"22 missing typed handoff"); break }
            if outcome == "stale" { vm.selection = .none }
            vm.finishStudioHandoff(handoff,confirm:outcome != "cancel")
            check(vm.project.layers.count == (outcome == "accept" ? 2 : 1) && vm.lookupCount == 0,"22 duplicate " + outcome)
            vm.selection = .layer(source.layers[0].id)
        }
        #endif
        return proven
    }
}
