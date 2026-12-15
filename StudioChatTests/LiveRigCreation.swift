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
            if body["tools"] != nil, !isAnthropic, !Self.agentSteps.isEmpty {
                let (name,expected) = Self.agentSteps.removeFirst()
                let args = String(decoding:try! JSONSerialization.data(withJSONObject:expected),as:UTF8.self)
                output = ["choices":[["finish_reason":"tool_calls","message":["role":"assistant","tool_calls":[
                    ["id":"live-rig-fixture-\(Self.agentSteps.count)","type":"function",
                     "function":["name":name,"arguments":args]]
                ]]]]]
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
}
#endif
