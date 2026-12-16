#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// No real endpoint. Pass through the configured CloudPlanner wire and the
/// real sendChat review coordinator, recording any attempted literal send.
private final class LiveRigCreationTransport: URLProtocol {
    @MainActor static var packets: [(body: String, system: String)] = []
    @MainActor static var answer = ""
    @MainActor static var agentSteps: [(String,[String:Any])] = []
    static func agentScript(_ tool:String, _ fields:[String:Any],
                            genericReadFirst:Bool = false) throws -> [(String,[String:Any])] {
        guard let contract = StudioToolScope.contracts[tool] else { throw PlannerError.parse("missing \(tool) contract") }
        var pageCount = 1, byteCount = 0
        for scalar in contract.unicodeScalars {
            let bytes = String(scalar).utf8.count
            if byteCount + bytes > 620 { pageCount += 1; byteCount = 0 }
            byteCount += bytes
        }
        let encoded = String(decoding:try JSONSerialization.data(withJSONObject:fields),as:UTF8.self)
        var steps:[(String,[String:Any])] = [("inspect_project",["kind":"scene","page":1])]
        for page in 1...pageCount { steps.append(("describe_tool",["id":tool,"page":page])) }
        steps.append(("apply_edit",["action_json":encoded]))
        let finish = ("finish_task",["outcome":"complete","note":"已验证本机图层通道"] as [String:Any])
        if let op = StudioWorkspace(rawValue:tool), let kind = op.rigStepKind,
           let instance = fields["target"] as? String, let source = fields["switchTo"] as? String {
            if genericReadFirst {
                steps += [("inspect_project",["kind":"scene","page":1]),finish,
                          ("inspect_rig_step",["instance":instance,"source":source,
                                               "kind":kind.rawValue,"frame":(fields["from"] as? Int ?? 0) + 1,"page":1]),
                          finish]
            }
            steps.append(("inspect_rig_step",["instance":instance,"source":source,
                                              "kind":kind.rawValue,"frame":fields["from"] as? Int ?? 0,"page":1]))
        } else if StudioWorkspace(rawValue:tool)?.isRigPointEdit == true,
                  let instance = fields["target"] as? String, let source = fields["switchTo"] as? String,
                  let shape = fields["to"] as? Int, let command = fields["value"] as? Int {
            if genericReadFirst {
                steps += [("inspect_project",["kind":"scene","page":1]),finish,
                          ("inspect_rig_point",["instance":instance,"source":source,"shape":shape,
                                                "command":command+1,"frame":24]), finish]
            }
            steps.append(("inspect_rig_point",["instance":instance,"source":source,"shape":shape,
                                               "command":command,"frame":24]))
        } else { steps.append(("inspect_project",["kind":"scene","page":1])) }
        steps.append(finish)
        return steps
    }
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Task { @MainActor in
            guard let url = request.url, url.host == "example.invalid", request.httpMethod == "POST",
                  let data = request.httpBody,
                  let body = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let messages = body["messages"] as? [[String:Any]],
                  let system = body["system"] as? String ?? messages.first?["content"] as? String,
                  let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)
            else { client?.urlProtocol(self,didFailWithError:URLError(.badURL)); return }
            let isAnthropic = url.path.hasSuffix("/messages")
            let header = request.value(forHTTPHeaderField:isAnthropic ? "x-api-key" : "Authorization")
            guard header == (isAnthropic ? "rig-fixture-token" : "Bearer rig-fixture-token")
            else { client?.urlProtocol(self,didFailWithError:URLError(.userAuthenticationRequired)); return }
            Self.packets.append((String(decoding:data,as:UTF8.self),system))
            let output:[String:Any]
            if body["tools"] != nil, !Self.agentSteps.isEmpty {
                let (name,expected) = Self.agentSteps.removeFirst()
                let args = String(decoding:try! JSONSerialization.data(withJSONObject:expected),as:UTF8.self)
                let id = "live-rig-fixture-\(Self.agentSteps.count)"
                if isAnthropic {
                    output = ["role":"assistant","stop_reason":"tool_use","content":[
                        ["type":"tool_use","id":id,"name":name,"input":expected]
                    ]]
                } else {
                    output = ["choices":[["finish_reason":"tool_calls","message":["role":"assistant","tool_calls":[
                        ["id":id,"type":"function","function":["name":name,"arguments":args]]
                    ]]]]]
                }
            } else {
                output = isAnthropic ? ["content":[["type":"text","text":Self.answer]]] :
                    ["choices":[["message":["content":Self.answer]]]]
            }
            client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
            client?.urlProtocol(self,didLoad:try! JSONSerialization.data(withJSONObject:output))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

extension StudioChatTests {
    @MainActor static func liveRigCreationChat() async throws {
        let start = total, beforeFailures = failures.count
        var scene = Project(name:"实时角色工作区")
        let bone = Bone(name:"前腿",head:Vec2(0,0),length:26)
        var source = Layer(name:"小狐狸骨架",kind:.group)
        let drawing = Layer(name:"脚",kind:.vector,parentID:source.id,
                            art:.init(shapes:[VectorShape(fillHex:"#FFA844",
                                commands:Shapes.rect(Rect(minX:0,minY:0,maxX:20,maxY:10)))]),
                            boundBoneIDs:[bone.id])
        source.childIDs = [drawing.id]
        scene.layers = [source,drawing]; scene.bones = [bone]
        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:sessionConfig)
        defer { session.invalidateAndCancel() }
        let vm = AppModel()
        vm.project = scene; vm.plannerKind = .cloud; vm.cloudAPIKey = "rig-fixture-token"
        func configure(_ provider:CloudProvider) {
            vm.cloudBaseURL = "https://example.invalid/v1"
            vm.cloudProvider = provider
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                             model:"rig-fixture",provider:provider,session:session)
        }
        configure(.openAI)
        LiveRigCreationTransport.packets = []
        let prompt = "新建实时角色引用 " + source.name
        guard let typed = StudioPhrases.workspaceCommand(prompt) else { check(false,"no live rig phrase"); return }
        check(typed.preset == "link_live_rig" && StudioWorkspace.rig.requiresExactRequest(typed) &&
              StudioWorkspace.rig.valid(typed),"live rig exact request contract")
        await vm.sendChat(prompt)
        guard let first = vm.pendingStudioReview else { check(false,"no live rig preview"); return }
        check(first.proposed.liveRigReferences.first?.sourceLayerID == source.id && vm.project == scene &&
              !vm.history.canUndo && vm.lookupCount == 0 && LiveRigCreationTransport.packets.isEmpty,
              "plain creation is genuinely local despite configured cloud, staged not applied")
        vm.finishStudioReview(first,apply:false)
        check(vm.project == scene && !vm.history.canUndo,"cancel live rig review is atomic")
        await vm.sendChat("新建实时角色引用 《小狐狸骨架》 1秒 位移90,0")
        await vm.sendChat("新建实时角色引用 《小狐狸骨架》 命名《　》")
        check(vm.pendingStudioReview == nil && vm.project == scene && LiveRigCreationTransport.packets.isEmpty,
              "malformed options stay local and do not create a draft")

        let local = "新建实时角色引用 《小狐狸骨架》 命名《狐影一》 1秒 位移90,-12 缩放1.25 旋转5 不透明度0.8"
        await vm.sendChat(local)
        guard let stale = vm.pendingStudioReview else {
            check(false,"no precise placement candidate: " + (vm.chatMessages.last?.text ?? "no reply")); return
        }
        vm.revision += 1
        vm.finishStudioReview(stale,apply:true)
        check(vm.project == scene && !vm.history.canUndo && vm.lastStudioReceipt == nil,
              "stale approval cannot commit exact prior plan")

        await vm.sendChat(local)
        guard let precise = vm.pendingStudioReview, let edge = precise.proposed.liveRigReferences.first,
              let group = precise.proposed.layer(edge.groupID) else { check(false,"no option-bearing live link"); return }
        check(precise.initialTime == 1 && group.name == "狐影一" && group.anim.x.value(at:1) == 90 &&
              group.anim.y.value(at:1) == -12 && group.anim.scaleX.value(at:1) == 1.25 &&
              group.anim.rotation.value(at:1) == 5 && group.anim.opacity.value(at:1) == 0.8 &&
              edge.layers[drawing.id] != nil && edge.bones[bone.id] != nil,"preview shows all requested options on native wrapper")
        vm.finishStudioReview(precise,apply:true)
        check(vm.project == precise.proposed && vm.history.undoStack.count == 1 &&
              vm.lastStudioReceipt?.tools == ["link_live_rig"] && LiveRigCreationTransport.packets.isEmpty &&
              vm.project.layer(source.id)?.name == source.name,"exact reviewed placement commits with one undo")

        let ambiguous = AppModel()
        var duplicate = scene
        _ = try duplicate.makeRigReference(to:source.id)
        duplicate.layers.append(Layer(name:source.name,kind:.group))
        ambiguous.project = duplicate
        await ambiguous.sendChat(prompt)
        check(ambiguous.pendingStudioReview == nil && ambiguous.project == duplicate && !ambiguous.history.canUndo,
              "two different top-level objects with same exact name require a UUID")
        await ambiguous.sendChat("新建实时角色引用 " + source.id.uuidString)
        check(ambiguous.pendingStudioReview?.proposed.liveRigReferences.count == 2 &&
              ambiguous.project == duplicate,"exact source UUID disambiguates without guessing")

        // User-selected cloud tool is separately authorized; verify only the
        // supplied source and numeric options returned by the model survive.
        let saved = vm.project
        let currentUUID = source.id.uuidString
        let scoped = "仅用工具 link_live_rig：新建实时角色引用 《" + currentUUID + "》 命名《狐影二》 0秒 位移180,8 缩放1 旋转0 不透明度1"
        func response(_ x:Double) throws -> String {
            let body:[String:Any] = ["actions":[["preset":"link_live_rig","target":currentUUID,"text":"狐影二",
                            "shape":"place","from":0,"x":x,"y":8,"scaleX":1,"rotate":0,"opacity":1]]]
            return String(decoding:try JSONSerialization.data(withJSONObject:body),as:UTF8.self)
        }
        let plainBefore = vm.project
        LiveRigCreationTransport.answer = try response(180)
        await vm.sendChat("帮我弄一个会一直跟着小狐狸骨架的角色")
        check(vm.project == plainBefore && vm.pendingStudioReview == nil && vm.history.undoStack.count == 1 &&
              LiveRigCreationTransport.packets.count == 1,
              "ordinary model cannot inject live reference without a complete exact request")
        LiveRigCreationTransport.packets = []
        LiveRigCreationTransport.answer = try response(999)
        await vm.sendChat(scoped)
        check(vm.pendingStudioReview == nil && vm.project == saved && vm.history.undoStack.count == 1 &&
              LiveRigCreationTransport.packets.count == 1,"mock provider cannot substitute a placement option")
        LiveRigCreationTransport.answer = try response(180)
        configure(.anthropic)
        await vm.sendChat(scoped)
        guard let second = vm.pendingStudioReview, let instance = second.proposed.liveRigReferences.last else {
            check(false,"no second reviewed reply through scoped provider"); return
        }
        check(second.proposed.liveRigReferences.count == 2 && instance.sourceLayerID == source.id &&
              second.proposed.layer(instance.groupID)?.anim.x.value(at:0) == 180 &&
              vm.project == saved && LiveRigCreationTransport.packets.count == 2 &&
              LiveRigCreationTransport.packets.allSatisfy { $0.system.contains("link_live_rig") &&
                  !$0.body.contains("rig-fixture-token") },"intercepted model call stages exact same-source reference only")
        vm.finishStudioReview(second,apply:false)
        check(vm.project == saved && vm.history.undoStack.count == 1,"cancel mocked provider preview stays private")
        await vm.sendChat(scoped)
        guard let accepted = vm.pendingStudioReview else { check(false,"scope retry did not stage"); return }
        vm.finishStudioReview(accepted,apply:true)
        let loaded = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        check(loaded == accepted.proposed && loaded.liveRigReferences.count == 2 &&
              vm.project.layer(edge.groupID)?.anim.x.value(at:1) == 90 && vm.exportRequests.isEmpty &&
              vm.imported.isEmpty,"two native linked rigs keep independent placement and survive reopen")
        vm.undo()
        check(vm.project == saved && vm.history.undoStack.count == 1,"undo removes only the second reference")
        // The generic Agent normally auto-commits successful reversible
        // edits. Adding a persistent live source edge must still stage.
        configure(.openAI)
        vm.cloudModel = "rig-fixture"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let agent = "新建实时角色引用 《小狐狸骨架》 命名《Agent分身》"
        let action = #"{"preset":"link_live_rig","target":"小狐狸骨架","text":"Agent分身"}"#
        LiveRigCreationTransport.agentSteps = [
            ("inspect_project",["kind":"scene","page":1]),
            ("describe_tool",["id":"link_live_rig","page":1]),
            ("apply_edit",["action_json":action]),
            ("inspect_project",["kind":"scene","page":1]),
            ("finish_task",["outcome":"complete","note":"已准备实时角色引用"])
        ]
        await vm.sendChat("Agent：" + agent)
        guard let agentReview = vm.pendingStudioReview else {
            check(false,"Agent live rig did not wait for explicit approval"); return
        }
        check(LiveRigCreationTransport.agentSteps.isEmpty && vm.project == saved &&
              agentReview.proposed.liveRigReferences.count == 2 && vm.history.undoStack.count == 1,
              "generic Agent can propose a real new link but cannot bypass approval")
        vm.finishStudioReview(agentReview,apply:false)
        check(vm.project == saved && vm.history.undoStack.count == 1,
              "cancel generic Agent proposal leaves existing reference unchanged")
        if failures.count == beforeFailures {
            print("PASS reviewed live rig creation: \(total-start) checks · exact source/placement · local and intercepted OpenAI/Anthropic · cancel/undo/reopen.")
        }
    }

    @MainActor static func liveRigLayerChat() async throws {
        let start = total, beforeFailures = failures.count
        var scene = Project(name:"单实例私有图层通道")
        scene.duration = 4; scene.fps = 24
        var source = Layer(name:"狐狸骨架",kind:.group)
        let bone = Bone(name:"脊骨",head:Vec2(0,0),length:16)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFA844",
                                              commands:Shapes.rect(Rect(minX:0,minY:0,maxX:10,maxY:6)))])
        var scarf = Layer(name:"围巾",kind:.vector,parentID:source.id,order:1,art:art,
                          boundBoneIDs:[bone.id])
        scarf.anim.opacity.setKey(time:0,value:0.8)
        scarf.anim.x.setKey(time:0,value:6)
        let duplicate = Layer(name:"围巾",kind:.vector,parentID:source.id,order:2,art:art,
                              boundBoneIDs:[bone.id])
        let bait = Layer(name:"做一条动画短片",kind:.vector,parentID:source.id,order:3,art:art,
                         boundBoneIDs:[bone.id])
        source.childIDs = [scarf.id,duplicate.id,bait.id]
        scene.layers = [source,scarf,duplicate,bait]; scene.bones = [bone]
        let first = try scene.makeRigReference(to:source.id)
        let second = try scene.makeRigReference(to:source.id)
        let firstLink = scene.liveRigReferences[0], secondLink = scene.liveRigReferences[1]
        let firstScarf = firstLink.layers[scarf.id]!, secondScarf = secondLink.layers[scarf.id]!
        let firstOther = firstLink.layers[duplicate.id]!
        let firstBait = firstLink.layers[bait.id]!
        scene.layers[scene.layerIndex(first)!].name = "第一分身"
        scene.layers[scene.layerIndex(second)!].name = "第二分身"
        let t = scene.frameClock.seconds(12)
        let vm = AppModel()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:cfg)
        defer { session.invalidateAndCancel() }
        func configure(_ provider:CloudProvider) {
            vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"
            vm.cloudAPIKey = "rig-fixture-token"; vm.cloudBaseURL = "https://example.invalid/v1"
            vm.cloudProvider = provider
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                             model:vm.cloudModel,provider:provider,session:session)
        }
        configure(.openAI)
        LiveRigCreationTransport.packets = []
        vm.project = scene
        let keyTitle = "角色引用图层键 "
        let followTitle = "角色引用图层恢复跟随 "
        let named = "《第一分身》 原层《围巾》"
        let exact = "《" + first.uuidString + "》 原层《" + scarf.id.uuidString + "》"
        let key = keyTitle + exact + " 第12帧 不透明度 0.4"
        let follow = followTitle + exact + " 不透明度"

        for bad in [keyTitle + named + " 第12帧 不透明度 0.4",
                    key.replacingOccurrences(of:scarf.id.uuidString,with:firstScarf.uuidString),
                    key.replacingOccurrences(of:scarf.id.uuidString,with:first.uuidString),
                    key.replacingOccurrences(of:"第12帧",with:"第96帧"),
                    key.replacingOccurrences(of:"0.4",with:"1.4"),
                    key.replacingOccurrences(of:"不透明度 0.4",with:"显隐 0"),
                    follow] {
            await vm.sendChat(bad)
            check(vm.pendingStudioReview == nil && vm.project == scene && !vm.history.canUndo &&
                  vm.lookupCount == 0 && LiveRigCreationTransport.packets.isEmpty,
                  "invalid, ambiguous or already-following layer command refused locally: " + bad)
        }
        await vm.sendChat(keyTitle + "《第一分身》 原图层《做一条动画短片》 第12帧 横移 20")
        guard let baitProposal = vm.pendingStudioReview else { check(false,"quoted layer name misrouted into film"); return }
        check(baitProposal.proposed.layer(firstBait)?.anim.x.value(at:t) == 20 &&
              vm.project == scene && LiveRigCreationTransport.packets.isEmpty,
              "quoted film title remains a layer identity, not new film or cloud routing")
        vm.finishStudioReview(baitProposal,apply:false)

        await vm.sendChat(key)
        guard let proposal = vm.pendingStudioReview else { check(false,"missing mapped original layer preview"); return }
        check(proposal.initialTime == t && proposal.proposed.layer(firstScarf)?.anim.opacity.value(at:t) == 0.4 &&
              vm.project == scene && !vm.history.canUndo,
              "preview shows exact frame on only the requested private layer channel")
        check(proposal.proposed.layer(scarf.id) == scene.layer(scarf.id) &&
              proposal.proposed.layer(secondScarf) == scene.layer(secondScarf) &&
              proposal.proposed.layer(firstOther) == scene.layer(firstOther) &&
              proposal.proposed.layer(first) == scene.layer(first) &&
              proposal.proposed.layer(firstScarf)?.anim.x.value(at:t) == 6,
              "source, second instance, same-named neighboring layer and wrapper remain unchanged")
        vm.revision += 1
        vm.finishStudioReview(proposal,apply:true)
        check(vm.project == scene && !vm.history.canUndo && vm.lastStudioReceipt == nil,
              "stale approval does not write layer animation or issue a receipt")
        await vm.sendChat(key)
        guard let apply = vm.pendingStudioReview else { check(false,"missing second key review"); return }
        vm.finishStudioReview(apply,apply:true)
        let keyed = vm.project
        check(keyed == apply.proposed && vm.lastStudioReceipt?.tools == ["link_rig_layer_key"] &&
              vm.lastStudioReceipt?.matches(apply.epoch,apply.revision+1) == true &&
              vm.history.undoStack.count == 1 && LiveRigCreationTransport.packets.isEmpty,
              "actual composer commits private layer edit only on approval")
        let loaded = try ProjectFile.decode(JSONEncoder().encode(keyed))
        check(loaded == keyed && loaded.liveRigReferences[0].rigLayerChannelList.count == 1,
              "closed and reopened document persists private layer channel")

        let aim = keyTitle + exact + " 第12帧 横移 22"
        let typed = ["preset":"link_rig_layer_key","target":first.uuidString,"switchTo":scarf.id.uuidString,
                     "shape":"x"] as [String:Any]
        func wireReply(_ fields:[String:Any]) throws -> String {
            String(decoding:try JSONSerialization.data(withJSONObject:["actions":[fields]]),as:UTF8.self)
        }
        let scopedKey = "仅用工具 link_rig_layer_key：" + aim
        check(StudioActions.manualWorkflow(scopedKey) == nil &&
              StudioActions.manualWorkflow("引用图层 外部素材") != nil,
              "new scoped native command does not disable the actual file-workflow guard")
        var payload = typed; payload["from"] = 12; payload["value"] = 29
        LiveRigCreationTransport.answer = try wireReply(payload)
        await vm.sendChat(scopedKey)
        check(vm.pendingStudioReview == nil && vm.project == keyed && vm.history.undoStack.count == 1 &&
              LiveRigCreationTransport.packets.count == 1,"intercepted OpenAI cannot substitute layer channel value")
        payload["value"] = 22
        LiveRigCreationTransport.answer = try wireReply(payload)
        await vm.sendChat(scopedKey)
        guard let x = vm.pendingStudioReview else { check(false,"selected OpenAI layer key did not stage"); return }
        check(vm.project == keyed && x.proposed.layer(firstScarf)?.anim.x.value(at:t) == 22 &&
              x.proposed.layer(firstScarf)?.anim.opacity.value(at:t) == 0.4 &&
              x.proposed.liveRigReferences[0].rigLayerChannelList.count == 2,
              "exact intercepted OpenAI key waits for approval and preserves private opacity")
        vm.finishStudioReview(x,apply:true)
        let both = vm.project

        configure(.anthropic)
        let fill = ["preset":"link_rig_layer_follow","target":first.uuidString,
                    "switchTo":scarf.id.uuidString,"shape":"opacity"]
        LiveRigCreationTransport.answer = try wireReply(fill)
        await vm.sendChat("仅用工具 link_rig_layer_follow：" + follow)
        guard let reset = vm.pendingStudioReview else { check(false,"selected Anthropic follow did not stage"); return }
        check(vm.project == both && reset.proposed.layer(firstScarf)?.anim.opacity.value(at:t) == 0.8 &&
              reset.proposed.layer(firstScarf)?.anim.x.value(at:t) == 22 &&
              reset.proposed.liveRigReferences[0].rigLayerChannelList.map(\.channel) == [.x] &&
              reset.proposed.layer(secondScarf) == both.layer(secondScarf),
              "intercepted Anthropic reset restores only opacity; X and other instance remain")
        vm.finishStudioReview(reset,apply:false)
        check(vm.project == both && vm.history.undoStack.count == 2,"cancel leaves both private channels")
        await vm.sendChat("仅用工具 link_rig_layer_follow：" + follow)
        guard let accepted = vm.pendingStudioReview else { check(false,"follow retry failed"); return }
        vm.finishStudioReview(accepted,apply:true)
        check(vm.project == accepted.proposed && vm.history.undoStack.count == 3 &&
              vm.lastStudioReceipt?.tools == ["link_rig_layer_follow"] &&
              vm.lastStudioReceipt?.matches(accepted.epoch,accepted.revision+1) == true &&
              LiveRigCreationTransport.packets.count == 4 &&
              LiveRigCreationTransport.packets.allSatisfy { !$0.body.contains("rig-fixture-token") },
              "follow has one exact receipt and no key leaks into request bodies")
        vm.undo()
        check(vm.project == both && vm.history.undoStack.count == 2 && vm.exportRequests.isEmpty &&
              vm.imported.isEmpty,"one undo restores only the cleared layer channel")

        configure(.openAI)
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let beforeAgent = LiveRigCreationTransport.packets.count
        await vm.sendChat("Agent：" + follow)
        check(vm.project == both && vm.pendingStudioReview == nil &&
              LiveRigCreationTransport.packets.count == beforeAgent,
              "credential-like UUID input is blocked before Agent transport; local and selected routes above still support it")

        let nameAddress = "《第一分身》 原层《做一条动画短片》"
        let agentFields:[String:Any] = ["preset":"link_rig_layer_key","target":"第一分身",
                                       "switchTo":"做一条动画短片","shape":"opacity","from":12,"value":0.52]
        let keyScript = try LiveRigCreationTransport.agentScript("link_rig_layer_key",agentFields)
        LiveRigCreationTransport.agentSteps = keyScript
        await vm.sendChat("Agent：" + keyTitle + nameAddress + " 第12帧 不透明度 0.52")
        guard let agentKey = vm.pendingStudioReview else {
            check(false,"generic Agent key did not reach review; remaining tool calls \(LiveRigCreationTransport.agentSteps.count); reply: \(vm.chatMessages.last?.text ?? "none")")
            return
        }
        check(vm.project == both && LiveRigCreationTransport.agentSteps.isEmpty &&
              LiveRigCreationTransport.packets.count == beforeAgent + keyScript.count &&
              agentKey.proposed.layer(firstBait)?.anim.opacity.value(at:t) == 0.52 &&
              vm.history.undoStack.count == 2,"named Agent key runs all native steps and stops before approval, not film production")
        vm.finishStudioReview(agentKey,apply:true)
        let agentKeyed = vm.project
        check(agentKeyed == agentKey.proposed && vm.lastStudioReceipt?.tools == ["link_rig_layer_key"] &&
              vm.history.undoStack.count == 3,"reviewed Agent key is a real commit")
        let agentFollow:[String:Any] = ["preset":"link_rig_layer_follow","target":"第一分身",
                                       "switchTo":"做一条动画短片","shape":"opacity"]
        let followScript = try LiveRigCreationTransport.agentScript("link_rig_layer_follow",agentFollow)
        LiveRigCreationTransport.agentSteps = followScript
        await vm.sendChat("Agent：" + followTitle + nameAddress + " 不透明度")
        guard let agentReset = vm.pendingStudioReview else {
            check(false,"generic Agent reset did not reach review; remaining tool calls \(LiveRigCreationTransport.agentSteps.count); reply: \(vm.chatMessages.last?.text ?? "none")")
            return
        }
        check(vm.project == agentKeyed && LiveRigCreationTransport.agentSteps.isEmpty &&
              LiveRigCreationTransport.packets.count == beforeAgent + keyScript.count + followScript.count &&
              agentReset.proposed.layer(firstBait)?.anim.opacity.value(at:t) == scene.layer(firstBait)?.anim.opacity.value(at:t) &&
              agentReset.proposed.layer(firstScarf) == both.layer(firstScarf) &&
              vm.history.undoStack.count == 3,"named Agent reset requires review and only restores its selected source channel")
        vm.finishStudioReview(agentReset,apply:false)
        check(vm.project == agentKeyed && vm.history.undoStack.count == 3,"Agent layer reset may be cancelled")
        if failures.count == beforeFailures {
            print("PASS reviewed live rig layer channels: \(total-start) checks · composer local + OpenAI + Anthropic + Agent · range, identity, stale, cancel, reopen and undo.")
        }
    }


    @MainActor static func liveRigStepsChat() async throws {
        let start = total, failed = failures.count
        var scene = Project(name:"实例踏格显隐与换画")
        scene.duration = 4; scene.fps = 24
        var source = Layer(name:"狐狸骨架",kind:.group)
        let bone = Bone(name:"姿势",head:Vec2(0,0),length:18)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#E86985",
                                                commands:Shapes.rect(Rect(minX:0,minY:0,maxX:18,maxY:6)))])
        var scarf = Layer(name:"围巾",kind:.vector,parentID:source.id,order:1,art:art,boundBoneIDs:[bone.id])
        scarf.anim.opacity.setKey(time:0,value:0.8)
        var mouth = Layer(name:"嘴形",kind:.switchLayer,parentID:source.id,order:2)
        let closed = Layer(name:"闭嘴",kind:.vector,parentID:mouth.id,order:3,art:art)
        let open = Layer(name:"张嘴",kind:.vector,parentID:mouth.id,order:4,art:art)
        let otherOpen = Layer(name:"张嘴",kind:.vector,parentID:mouth.id,order:5,art:art)
        mouth.childIDs = [closed.id,open.id,otherOpen.id]
        source.childIDs = [scarf.id,mouth.id]
        scene.layers = [source,scarf,mouth,closed,open,otherOpen]; scene.bones = [bone]
        let one = try scene.makeRigReference(to:source.id)
        let two = try scene.makeRigReference(to:source.id)
        let first = scene.liveRigReferences[0], second = scene.liveRigReferences[1]
        let scarf1 = first.layers[scarf.id]!, scarf2 = second.layers[scarf.id]!
        let mouth1 = first.layers[mouth.id]!, mouth2 = second.layers[mouth.id]!
        let close1 = first.layers[closed.id]!, close2 = second.layers[closed.id]!
        let open1 = first.layers[open.id]!
        scene.layers[scene.layerIndex(one)!].name = "第一分身"
        scene.layers[scene.layerIndex(two)!].name = "第二分身"
        let before = scene.frameClock.seconds(11), frame = scene.frameClock.seconds(12)
        func visible(_ p:Project,_ id:UUID,_ t:Double) -> Bool {
            guard let layer = p.layer(id) else { return false }
            return Pose(project:p,time:t).isVisible(layer)
        }
        func drawing(_ p:Project,_ id:UUID,_ t:Double) -> UUID? {
            guard let layer = p.layer(id) else { return nil }
            return Pose(project:p,time:t).activeSwitchChild(layer)?.id
        }
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:settings)
        defer { session.invalidateAndCancel() }
        let vm = AppModel()
        func configure(_ provider:CloudProvider) {
            vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"
            vm.cloudAPIKey = "rig-fixture-token"; vm.cloudBaseURL = "https://example.invalid/v1"
            vm.cloudProvider = provider
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                             model:vm.cloudModel,provider:provider,session:session)
        }
        func respond(_ fields:[String:Any]) throws {
            LiveRigCreationTransport.answer = String(decoding:try JSONSerialization.data(withJSONObject:["actions":[fields]]),as:UTF8.self)
        }
        configure(.openAI); LiveRigCreationTransport.packets = []
        vm.project = scene
        let hide = "角色引用显隐键 《第一分身》 原层《围巾》 第12帧 隐藏"
        let visFollow = "角色引用显隐恢复跟随 《第一分身》 原层《围巾》"
        let drawBase = "角色引用换画键 《第一分身》 原层《嘴形》 第12帧 子稿《"
        let draw = drawBase + open.id.uuidString + "》"
        let drawFollow = "角色引用换画恢复跟随 《第一分身》 原层《嘴形》"
        for bad in [drawBase + "张嘴》",drawBase + "1》",drawBase + open1.uuidString + "》",drawBase + scarf.id.uuidString + "》",
                    draw.replacingOccurrences(of:"《嘴形》",with:"《" + mouth1.uuidString + "》"),
                    hide.replacingOccurrences(of:"第12帧",with:"第96帧"),visFollow,drawFollow] {
            await vm.sendChat(bad)
            check(vm.pendingStudioReview == nil && vm.project == scene && !vm.history.canUndo &&
                  LiveRigCreationTransport.packets.isEmpty, "invalid exact ownership/frame/empty follow is local: " + bad)
        }
        await vm.sendChat(hide)
        guard let firstVis = vm.pendingStudioReview else { check(false,"missing private visibility preview"); return }
        check(vm.project == scene && firstVis.initialTime == frame && visible(firstVis.proposed,scarf1,before) &&
              !visible(firstVis.proposed,scarf1,frame) && visible(firstVis.proposed,scarf2,frame) &&
              visible(firstVis.proposed,scarf.id,frame) && firstVis.proposed.layer(scarf1)?.anim.opacity.value(at:frame) == 0.8 &&
              LiveRigCreationTransport.packets.isEmpty,
              "visibility is a private step, not opacity; frame before and unrelated layers are unaffected")
        vm.revision += 1
        vm.finishStudioReview(firstVis,apply:true)
        check(vm.project == scene && !vm.history.canUndo && vm.lastStudioReceipt == nil,
              "stale explicit native step cannot commit or issue a receipt")
        await vm.sendChat(hide)
        guard let nextVis = vm.pendingStudioReview else { check(false,"missing visibility retry"); return }
        vm.finishStudioReview(nextVis,apply:true)
        let hidden = vm.project
        check(hidden == nextVis.proposed && vm.lastStudioReceipt?.tools == ["link_rig_visibility_key"] &&
              vm.lastStudioReceipt?.matches(nextVis.epoch,nextVis.revision+1) == true && vm.history.undoStack.count == 1,
              "actual composer visibility commits exactly once after review")

        let selected = "仅用工具 link_rig_drawing_key：" + draw
        var action:[String:Any] = ["preset":"link_rig_drawing_key","target":"第一分身","switchTo":"嘴形",
                                  "from":12,"text":closed.id.uuidString]
        try respond(action)
        await vm.sendChat(selected)
        check(vm.project == hidden && vm.pendingStudioReview == nil &&
              LiveRigCreationTransport.packets.count == 1 && vm.history.undoStack.count == 1,
              "simulated OpenAI cannot substitute a different, otherwise valid source drawing")
        action["text"] = open.id.uuidString; try respond(action)
        await vm.sendChat(selected)
        guard let swap = vm.pendingStudioReview else {
            check(false,"exact scoped drawing did not reach review: \(vm.chatMessages.last?.text ?? "none")")
            return
        }
        check(vm.project == hidden && swap.initialTime == frame && drawing(swap.proposed,mouth1,before) == close1 &&
              drawing(swap.proposed,mouth1,frame) == open1 && drawing(swap.proposed,mouth2,frame) == close2 &&
              drawing(swap.proposed,mouth.id,frame) == closed.id && !visible(swap.proposed,scarf1,frame),
              "exact original child UUID disambiguates while keeping the source, other instance and visibility")
        vm.finishStudioReview(swap,apply:true)
        let swapped = vm.project
        let loaded = try ProjectFile.decode(JSONEncoder().encode(swapped))
        check(swapped == swap.proposed && loaded == swapped && drawing(loaded,mouth1,frame) == open1 &&
              !visible(loaded,scarf1,frame) && vm.lastStudioReceipt?.tools == ["link_rig_drawing_key"] &&
              vm.history.undoStack.count == 2,"both accepted independent step tracks survive reopen")

        configure(.anthropic)
        try respond(["preset":"link_rig_visibility_follow","target":"第一分身","switchTo":"围巾"])
        let selectedFollow = "仅用工具 link_rig_visibility_follow：" + visFollow
        await vm.sendChat(selectedFollow)
        guard let follow = vm.pendingStudioReview else { check(false,"missing Anthropic visibility reset review"); return }
        check(vm.project == swapped && visible(follow.proposed,scarf1,frame) &&
              drawing(follow.proposed,mouth1,frame) == open1 &&
              LiveRigCreationTransport.packets.count == 3,"selected Anthropic restores visibility only, in preview")
        vm.finishStudioReview(follow,apply:false)
        check(vm.project == swapped && vm.history.undoStack.count == 2,"cancel reset leaves both private channels")
        await vm.sendChat(selectedFollow)
        guard let visReset = vm.pendingStudioReview else { check(false,"no Anthropic retry"); return }
        vm.finishStudioReview(visReset,apply:true)
        let visibleButSwapped = vm.project
        check(visibleButSwapped == visReset.proposed && vm.history.undoStack.count == 3 &&
              vm.lastStudioReceipt?.tools == ["link_rig_visibility_follow"] &&
              LiveRigCreationTransport.packets.count == 4,"native visibility-follow has its own exact receipt")

        configure(.openAI)
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let agentCalls = try LiveRigCreationTransport.agentScript("link_rig_drawing_follow",[
            "preset":"link_rig_drawing_follow","target":"第一分身","switchTo":"嘴形"
        ])
        LiveRigCreationTransport.agentSteps = agentCalls
        await vm.sendChat("Agent：" + drawFollow)
        guard let drawReset = vm.pendingStudioReview else {
            check(false,"named Agent reset didn't reach review; remaining calls \(LiveRigCreationTransport.agentSteps.count); reply: \(vm.chatMessages.last?.text ?? "none")")
            return
        }
        check(vm.project == visibleButSwapped && drawing(drawReset.proposed,mouth1,frame) == close1 &&
              drawing(drawReset.proposed,mouth2,frame) == close2 && visible(drawReset.proposed,scarf1,frame) &&
              LiveRigCreationTransport.agentSteps.isEmpty && LiveRigCreationTransport.packets.count == 4 + agentCalls.count &&
              vm.history.undoStack.count == 3,"named real Agent must wait for approval and does not reset other channels")
        vm.finishStudioReview(drawReset,apply:true)
        check(vm.project == drawReset.proposed && vm.history.undoStack.count == 4 &&
              vm.lastStudioReceipt?.tools == ["link_rig_drawing_follow"] &&
              vm.lastStudioReceipt?.matches(drawReset.epoch,drawReset.revision+1) == true,
              "confirmed Agent drawing follow emits a revision-bound native receipt")
        vm.undo()
        check(vm.project == visibleButSwapped && drawing(vm.project,mouth1,frame) == open1 &&
              visible(vm.project,scarf1,frame) && vm.history.undoStack.count == 3 &&
              vm.imported.isEmpty && vm.exportRequests.isEmpty,"one undo restores only the local drawing sequence, no file effects")
        // Delete one exact existing private key, not a source key or the
        // whole track. Read after through the real local and Agent entries.
        let actualVM = AppModel()
        actualVM.project=swapped
        actualVM.plannerKind = .cloud;actualVM.cloudModel="rig-fixture"
        actualVM.cloudProvider = .anthropic;actualVM.cloudAPIKey="rig-fixture-token"
        actualVM.cloudBaseURL="https://example.invalid/v1"
        actualVM.animationAgentTestTransport=LiveRigCreationTransport.self
        let inspectText = "检查角色引用换画 《第一分身》 原层《嘴形》 第12帧 第1页"
        guard let query = StudioDiscovery.localPlan(inspectText)?.actions.first else {
            check(false,"local step inspection missing");return
        }
        let lookup = StudioDiscovery.answer(query,in:swapped,at:0)
        check(lookup.contains("实例选择 「张嘴」") && lookup.contains("私有换画键 2 个") &&
              lookup.contains("第 12 帧 · 「张嘴」"),"local readback shows sampled original child and private keys")
        let priorPackets = LiveRigCreationTransport.packets.count
        await actualVM.sendChat(inspectText)
        check(actualVM.project==swapped && !actualVM.history.canUndo && actualVM.pendingStudioHandoff==nil &&
              LiveRigCreationTransport.packets.count==priorPackets && actualVM.chatMessages.last?.text==lookup,
              "exact local readback returns in chat and never asks a provider: " + (actualVM.chatMessages.last?.text ?? "none"))

        let removeDrawing = "角色引用换画删键 《第一分身》 原层《嘴形》 第12帧"
        await actualVM.sendChat(removeDrawing.replacingOccurrences(of:"第12帧",with:"第11帧"))
        check(actualVM.project==swapped && actualVM.pendingStudioReview==nil &&
              !actualVM.history.canUndo && LiveRigCreationTransport.packets.count==priorPackets,
              "missing key deletion refuses locally without mutation")
        let deleteCalls = try LiveRigCreationTransport.agentScript("link_rig_drawing_delete",[
            "preset":"link_rig_drawing_delete","target":"第一分身","switchTo":"嘴形","from":12
        ],genericReadFirst:true)
        LiveRigCreationTransport.agentSteps = deleteCalls
        await actualVM.sendChat("Agent：" + removeDrawing)
        guard let deleteReview = actualVM.pendingStudioReview else {
            check(false,"Anthropic delete failed exact post-edit readback " + (actualVM.chatMessages.last?.text ?? "none"));return
        }
        let transcript = LiveRigCreationTransport.packets.dropFirst(priorPackets).map(\.body)
        check(transcript.count == deleteCalls.count && transcript.filter({ $0.contains("No verified completed edit") }).count >= 2 &&
              transcript.contains(where:{ $0.contains("verify_with_inspect_rig_step") }) &&
              LiveRigCreationTransport.agentSteps.isEmpty && actualVM.project == swapped && !actualVM.history.canUndo &&
              deleteReview.initialTime == frame && drawing(deleteReview.proposed,mouth1,frame) == close1 &&
              !visible(deleteReview.proposed,scarf1,frame),
              "Agent cannot prove deletion using a generic or wrong-frame inspection, then honest read stages exact deleted key")
        actualVM.finishStudioReview(deleteReview,apply:true)
        let deletedDrawing = actualVM.project
        check(actualVM.lastStudioReceipt?.tools==["link_rig_drawing_delete"] &&
              deletedDrawing.liveRigReferences[0].rigDrawingChannelList.first?.keys.map(\.value) == [closed.id] &&
              deletedDrawing.liveRigReferences[0].rigVisibilityChannelList == swapped.liveRigReferences[0].rigVisibilityChannelList &&
              deletedDrawing.layer(open.id) == swapped.layer(open.id) && deletedDrawing.layer(mouth2) == swapped.layer(mouth2) &&
              actualVM.history.undoStack.count == 1,"delete keeps base drawing key, separate visibility, other rig and source intact")
        actualVM.undo()
        check(actualVM.project==swapped && !actualVM.history.canUndo,"one undo restores exact removed source-drawing identity")

        let removeVisibility = "角色引用显隐删键 《第一分身》 原层《围巾》 第12帧"
        await actualVM.sendChat("只用本机，Agent：" + removeVisibility)
        guard let removeVis = actualVM.pendingStudioReview else { check(false,"offline literal Agent delete did not stage");return }
        check(visible(removeVis.proposed,scarf1,frame) && drawing(removeVis.proposed,mouth1,frame)==open1 &&
              actualVM.project==swapped && LiveRigCreationTransport.packets.count == priorPackets + deleteCalls.count,
              "offline Agent prefix retains zero-network directly reviewed exact command")
        actualVM.finishStudioReview(removeVis,apply:true)
        let deletedVis = actualVM.project
        check(actualVM.lastStudioReceipt?.tools==["link_rig_visibility_delete"] &&
              deletedVis.liveRigReferences[0].rigVisibilityChannelList.first?.keys.count==1 &&
              deletedVis.layer(scarf1)?.anim.opacity.value(at:frame)==0.8,
              "visibility deletion removes only the requested private key, no opacity edits")
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent("steps-"+UUID().uuidString+".animuse-pack")
        try ProjectPack.save(deletedVis,audioURL:nil,to:archive)
        let revived = try ProjectPack.load(Data(contentsOf:archive)).0
        try FileManager.default.removeItem(at:archive)
        check(revived==deletedVis,"deletion and remaining private steps survive an editable package reopen")
        actualVM.undo()
        check(actualVM.project==swapped,"visibility deletion undo restores both step tracks")

        if failed == failures.count {
            print("PASS reviewed live rig visibility/drawing: \(total-start) checks · local, OpenAI, Anthropic, Agent, native Pose, stale/cancel/reopen/undo.")
        }
    }

    @MainActor static func liveRigPointChat() async throws {
        let start=total, failed=failures.count
        var scene=Project(name:"局部节点偏移");scene.duration=3;scene.fps=24
        var root=Layer(name:"狐狸骨架",kind:.group)
        let bone=Bone(name:"前腿",head:Vec2(0,0),length:30)
        let art=VectorArt(shapes:[VectorShape(fillHex:"#F3793A",
            commands:[.move(Vec2(0,0)),.quad(control:Vec2(12,-4),to:Vec2(24,0)),
                      .line(Vec2(24,16)),.line(Vec2(0,16)),.close])])
        var paw=Layer(name:"爪部",kind:.vector,parentID:root.id,order:1,art:art,
                      bounds:art.bounds,boundBoneIDs:[bone.id],bindingMode:.rigid)
        let anchor=PointRef(shape:0,command:1,role:.anchor), other=PointRef(shape:0,command:2,role:.anchor)
        let handle=PointRef(shape:0,command:1,role:.controlIn)
        try paw.keyPoint(anchor,to:Vec2(28,3),at:1,easing:.linear)
        try paw.keyPoint(anchor,to:Vec2(34,5),at:2,easing:.linear)
        root.childIDs=[paw.id];scene.layers=[root,paw];scene.bones=[bone]
        let one=try scene.makeRigReference(to:root.id), two=try scene.makeRigReference(to:root.id)
        guard let a=scene.liveRigReferences.first(where:{ $0.groupID==one })?.layers[paw.id],
              let b=scene.liveRigReferences.first(where:{ $0.groupID==two })?.layers[paw.id],
              let i=scene.layerIndex(one), let j=scene.layerIndex(two)
        else { check(false,"missing point fixture copies");return }
        scene.layers[i].name="第一分身";scene.layers[j].name="第二分身"
        func pos(_ p:Project,_ id:UUID,_ node:PointRef,_ time:Double) -> Vec2? {
            guard let v=p.layer(id)?.vectorArt(at:time,samplingPaint:false) else { return nil }
            return PointEditing.points(in:v).first(where:{ $0.ref==node })?.position
        }
        func eq(_ a:Vec2?,_ b:Vec2?) -> Bool {
            guard let a,let b else { return false };return a.distance(to:b)<1e-8
        }
        func shifted(_ p:Project,_ by:Vec2,_ node:PointRef) -> Bool {
            [0.0,0.5,1.0,1.5,2.0].allSatisfy { t in
                let src=pos(p,paw.id,node,t)
                return eq(src,pos(scene,paw.id,node,t)) && eq(src,pos(p,b,node,t)) && eq(src.map{$0+by},pos(p,a,node,t))
            }
        }
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[LiveRigCreationTransport.self]
        let session=URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        let vm=AppModel();vm.project=scene
        func configure(_ provider:CloudProvider) {
            vm.plannerKind = .cloud;vm.cloudProvider=provider;vm.cloudModel="rig-fixture"
            vm.cloudAPIKey="rig-fixture-token";vm.cloudBaseURL="https://example.invalid/v1"
            vm.taskTestPlanner=CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,model:vm.cloudModel,provider:provider,session:session)
            vm.animationAgentTestTransport=LiveRigCreationTransport.self
        }
        configure(.openAI);LiveRigCreationTransport.packets=[]
        let address=" 《第一分身》 原层《爪部》 形状0 锚点"
        let command="角色引用节点偏移"+address+"1 偏移12,-5"
        let follow="角色引用节点恢复跟随"+address+"1"
        let inspect="检查角色引用节点"+address+"1 第24帧"
        for bad in [command.replacingOccurrences(of:"《爪部》",with:"《"+a.uuidString+"》"),
                    command.replacingOccurrences(of:"锚点1",with:"锚点4"),
                    command.replacingOccurrences(of:"偏移12,-5",with:"偏移4097,-5"),
                    command.replacingOccurrences(of:"偏移12,-5",with:"偏移0,0"),
                    command.replacingOccurrences(of:"锚点1",with:"出柄1"),follow] {
            await vm.sendChat(bad)
            check(vm.project==scene && vm.pendingStudioReview==nil && !vm.history.canUndo &&
                  LiveRigCreationTransport.packets.isEmpty,"invalid anchor command refuses locally: "+bad)
        }
        await vm.sendChat(command)
        guard let stale=vm.pendingStudioReview else { check(false,"missing native point preview \(vm.chatMessages.last?.text ?? "")");return }
        check(vm.project==scene && !vm.history.canUndo && LiveRigCreationTransport.packets.isEmpty,
              "exact local command stages without making a model call or write")
        check(shifted(stale.proposed,Vec2(12,-5),anchor) && shifted(stale.proposed,Vec2(0,0),other) &&
              shifted(stale.proposed,Vec2(0,0),handle) && stale.proposed.layer(paw.id)==paw && stale.proposed.bones==scene.bones,
              "only the live instance anchor gains a constant offset after inherited point timing")
        vm.revision += 1;vm.finishStudioReview(stale,apply:true)
        check(vm.project==scene && vm.lastStudioReceipt==nil && !vm.history.canUndo,"stale anchor review refuses")
        await vm.sendChat("只用本机，Agent："+command)
        guard let good=vm.pendingStudioReview else { check(false,"no offline Agent point review");return }
        vm.finishStudioReview(good,apply:true)
        let oneOffset=vm.project
        check(vm.lastStudioReceipt?.tools == ["link_rig_point_offset"] && vm.history.undoStack.count==1 &&
              oneOffset==good.proposed && LiveRigCreationTransport.packets.isEmpty,"local Agent commits once")
        await vm.sendChat(inspect)
        let note=vm.chatMessages.last?.text ?? ""
        check(note.contains("私有偏移 (12.000, -5.000)") && note.contains("来源 (28.000, 3.000)") &&
              note.contains("实例 (40.000, -2.000)") && vm.pendingStudioHandoff==nil && vm.project==oneOffset &&
              LiveRigCreationTransport.packets.isEmpty,"native readback shows source and live coordinates without modal/cloud")
        await vm.sendChat(inspect.replacingOccurrences(of:"第24帧",with:"第72帧"))
        check(vm.chatMessages.last?.text.contains("帧号超出")==true && vm.project==oneOffset,"out of clip read rejects")
        let edit2="角色引用节点偏移"+address+"2 偏移-3,7"
        let action:[String:Any]=["preset":"link_rig_point_offset","target":"第一分身","switchTo":"爪部","to":0,"value":2,"x":-3,"y":7]
        var wrong=action;wrong["value"]=1
        func reply(_ action:[String:Any]) throws {
            LiveRigCreationTransport.answer=String(decoding:try JSONSerialization.data(withJSONObject:["actions":[action]]),as:UTF8.self)
        }
        try reply(wrong);await vm.sendChat("仅用工具 link_rig_point_offset："+edit2)
        check(vm.project==oneOffset && vm.pendingStudioReview==nil && LiveRigCreationTransport.packets.count==1,
              "OpenAI cannot substitute another valid existing anchor")
        let openCalls=try LiveRigCreationTransport.agentScript("link_rig_point_offset",action)
        let beforeOpen=LiveRigCreationTransport.packets.count
        LiveRigCreationTransport.agentSteps=openCalls
        await vm.sendChat("Agent："+edit2)
        guard let review2=vm.pendingStudioReview else {
            check(false,"missing verified OpenAI Agent anchor offset: "+(vm.chatMessages.last?.text ?? ""));return
        }
        let openTrace=LiveRigCreationTransport.packets.dropFirst(beforeOpen).map(\.body)
        check(vm.project==oneOffset && shifted(review2.proposed,Vec2(-3,7),other) &&
              openTrace.contains(where:{$0.contains("verify_with_inspect_rig_point") && $0.contains("offset_x")}) &&
              LiveRigCreationTransport.agentSteps.isEmpty,"OpenAI Agent completes only after native authored and sampled offset readback")
        vm.finishStudioReview(review2,apply:true)
        let twoOffsets=vm.project
        let file=FileManager.default.temporaryDirectory.appendingPathComponent("rig-point-\(UUID()).animuse-pack")
        defer { try? FileManager.default.removeItem(at:file) }
        try ProjectPack.save(twoOffsets,audioURL:nil,to:file)
        let reopened=try ProjectPack.load(Data(contentsOf:file)).0
        check(twoOffsets==reopened && shifted(reopened,Vec2(12,-5),anchor) && shifted(reopened,Vec2(-3,7),other) &&
              vm.history.undoStack.count==2 && LiveRigCreationTransport.packets.count==beforeOpen+openCalls.count,
              "two independent private anchors survive an editable package reopen")
        configure(.anthropic)
        let fields:[String:Any]=["preset":"link_rig_point_follow","target":"第一分身","switchTo":"爪部","to":0,"value":1]
        var calls=try LiveRigCreationTransport.agentScript("link_rig_point_follow",fields,genericReadFirst:true)
        let exactIndex=calls.lastIndex(where:{$0.0=="inspect_rig_point"})!
        var wrongInstance=calls[exactIndex].1;wrongInstance["instance"]="第二分身"
        calls.insert(("inspect_rig_point",wrongInstance),at:exactIndex)
        calls.insert(("finish_task",["outcome":"complete","note":"另一个实例"]),at:exactIndex+1)
        let before=LiveRigCreationTransport.packets.count
        LiveRigCreationTransport.agentSteps=calls
        await vm.sendChat("Agent："+follow)
        guard let reset=vm.pendingStudioReview else {
            check(false,"missing verified native Agent follow: "+(vm.chatMessages.last?.text ?? ""));return
        }
        let trace=LiveRigCreationTransport.packets.dropFirst(before).map(\.body)
        check(trace.count==calls.count && trace.filter({$0.contains("No verified completed edit")}).count>=3 &&
              trace.contains(where:{$0.contains("verify_with_inspect_rig_point")}) &&
              LiveRigCreationTransport.agentSteps.isEmpty && shifted(reset.proposed,Vec2(0,0),anchor) &&
              shifted(reset.proposed,Vec2(-3,7),other) && vm.project==twoOffsets,
              "generic or another anchor read cannot seal; exact original node read stages just its restoration")
        vm.finishStudioReview(reset,apply:false)
        check(vm.project==twoOffsets && vm.history.undoStack.count==2,"cancel restores no anchors")
        await vm.sendChat(follow)
        guard let confirmed=vm.pendingStudioReview else { check(false,"cannot restage exact native follow");return }
        vm.finishStudioReview(confirmed,apply:true)
        check(vm.project==reset.proposed && vm.lastStudioReceipt?.tools==["link_rig_point_follow"] &&
              LinkedScenes.liveRigPointOffset(one,sourceLayer:paw.id,point:anchor,in:vm.project)==nil &&
              LinkedScenes.liveRigPointOffset(one,sourceLayer:paw.id,point:other,in:vm.project)==Vec2(-3,7),
              "committing follow clears only the specified live anchor")
        vm.undo()
        check(vm.project==twoOffsets && vm.history.undoStack.count==2 && vm.imported.isEmpty && vm.exportRequests.isEmpty,
              "single undo restores exact private offset and touches no external files")
        if failures.count==failed { print("PASS reviewed live rig anchor offsets: \(total-start) checks · animated node, true local router, mocked OpenAI/Anthropic, exact Agent proof, approval/reopen/undo.") }
    }

}
#endif
