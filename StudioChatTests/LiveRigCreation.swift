#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// No real endpoint. Pass through the configured CloudPlanner wire and the
/// real sendChat review coordinator, recording any attempted literal send.
extension URLProtocol {
    /// Anthropic Messages needs max_tokens; the planner reads the model listing before the first POST.
    /// Returns false for any other request.
    func serveFixtureModelListing() -> Bool {
        guard request.httpMethod == "GET", let url = request.url, url.host == "example.invalid",
              url.path.contains("/models/"), let client else { return false }
        client.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!,
                           cacheStoragePolicy:.notAllowed)
        client.urlProtocol(self,didLoad:Data(#"{"max_tokens":64000}"#.utf8))
        client.urlProtocolDidFinishLoading(self)
        return true
    }
}

/// URLSession moves an upload body into a stream before a protocol sees it.
/// Shared by every fixture transport that inspects what the app uploaded.
func fixtureUploadBody(_ request:URLRequest) -> Data? {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return nil }
    stream.open(); defer { stream.close() }
    var payload = Data(); var buffer = [UInt8](repeating:0,count:4096)
    while payload.count < 4_000_000 {
        let n = stream.read(&buffer,maxLength:buffer.count)
        if n <= 0 { break }
        payload.append(contentsOf:buffer.prefix(n))
    }
    return payload
}

private final class LiveRigCreationTransport: URLProtocol {
    @MainActor static var packets: [(body: String, system: String)] = []
    @MainActor static var answer = ""
    @MainActor static var agentSteps: [(String,[String:Any])] = []
    static func agentScript(_ tool:String, _ fields:[String:Any], genericReadFirst:Bool = false,
                            scalarFollowFrame:Int = 0) throws -> [(String,[String:Any])] {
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
            let frame=fields["from"] as? Int ?? 0
            let role=fields["shape"] as? String ?? "anchor"
            if genericReadFirst {
                steps += [("inspect_project",["kind":"scene","page":1]),finish,
                          ("inspect_rig_point",["instance":instance,"source":source,"shape":shape,"role":role,
                                                "command":command+1,"frame":frame]),finish,
                          ("inspect_rig_point",["instance":instance,"source":source,"shape":shape,"role":role,
                                                "command":command,"frame":frame+1]),finish]
            }
            steps.append(("inspect_rig_point",["instance":instance,"source":source,"shape":shape,"role":role,
                                               "command":command,"frame":frame]))
        } else if let op = StudioWorkspace(rawValue:tool), let kind = op.rigScalarKind,
                  let instance = fields["target"] as? String, let source = fields["switchTo"] as? String,
                  let channel = fields["shape"] as? String {
            let read:(String,[String:Any]) = ("inspect_rig_channel",["instance":instance,"source":source,"kind":kind,
                                                                    "channel":channel,"frame":fields["from"] as? Int ?? scalarFollowFrame])
            if op.isRigScalarDelete { steps.insert(read,at:steps.count-1) }
            steps.append(read)
        } else { steps.append(("inspect_project",["kind":"scene","page":1])) }
        steps.append(finish)
        return steps
    }
    // Read individual native tool observations, not the number of times
    // an error string is echoed in each provider's cumulative history.
    @MainActor static func lastResults() throws -> [[String:Any]] {
        guard let raw=LiveRigCreationTransport.packets.last?.body,
              let body=try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any],
              let messages=(body["messages"] ?? body["input"]) as? [[String:Any]] else { return [] }
        return try messages.compactMap { m -> [String:Any]? in
            let first=(m["content"] as? [[String:Any]])?.first
            let output:String?
            if m["role"] as? String == "tool" { output=m["content"] as? String }
            else if first?["type"] as? String == "tool_result" { output=first?["content"] as? String }
            else if m["type"] as? String == "function_call_output" { output=m["output"] as? String }
            else { return nil }
            guard let output else { return nil }
            return try JSONSerialization.jsonObject(with:Data(output.utf8)) as? [String:Any]
        }
    }
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Task { @MainActor in
            guard let url = request.url, url.host == "example.invalid" else {
                client?.urlProtocol(self,didFailWithError:URLError(.badURL)); return
            }
            if serveFixtureModelListing() { return }
            let payload = fixtureUploadBody(request)
            guard request.httpMethod == "POST",
                  let data = payload,
                  let body = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let messages = (body["messages"] ?? body["input"]) as? [[String:Any]],
                  let system = body["system"] as? String ?? body["instructions"] as? String ?? messages.first?["content"] as? String,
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
                if url.path.hasSuffix("/responses") {
                    output = ["status":"completed","output":[
                        ["type":"function_call","call_id":id,"name":name,"arguments":args]
                    ]]
                } else if isAnthropic {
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
    /// The donor and destination have separate world placements. Read back the
    /// actual sampled pose, drawing selection and vector coordinates after reopen.
    @MainActor static func liveRigTakeChat() async throws {
        let start = total, failed = failures.count
        var p = Project(name:"同一角色的两次表演"); p.duration = 2
        try p.setFrameRate(numerator:60_000,denominator:1001)
        let clock = p.frameClock
        var root = Layer(name:"舞者",kind:.group)
        var arm = Bone(name:"前臂",head:Vec2(0,0),length:22)
        arm.anim.rotation.setKey(time:0,value:3,easing:.linear)
        arm.anim.rotation.setKey(time:clock.seconds(80),value:23,easing:.linear)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#DF9C33",commands:[
            .move(Vec2(0,0)),.quad(control:Vec2(12,-3),to:Vec2(24,0)),.line(Vec2(24,12)),.line(Vec2(0,12)),.close])])
        let scarf = Layer(name:"围巾",kind:.vector,parentID:root.id,order:1,art:art,
                          bounds:art.bounds,boundBoneIDs:[arm.id],bindingMode:.rigid)
        var mouth = Layer(name:"嘴形",kind:.switchLayer,parentID:root.id,order:2)
        let shut = Layer(name:"闭嘴",kind:.vector,parentID:mouth.id,order:3,art:art)
        let open = Layer(name:"张嘴",kind:.vector,parentID:mouth.id,order:4,art:art)
        mouth.childIDs = [shut.id,open.id]; root.childIDs = [scarf.id,mouth.id]
        p.layers = [root,scarf,mouth,shut,open]; p.bones = [arm]
        let donor = try p.makeRigReference(to:root.id), target = try p.makeRigReference(to:root.id)
        let a = p.liveRigReferences[0], b = p.liveRigReferences[1]
        let aScarf = a.layers[scarf.id]!, bScarf = b.layers[scarf.id]!
        let aMouth = a.layers[mouth.id]!, bMouth = b.layers[mouth.id]!
        let aArm = a.bones[arm.id]!, bArm = b.bones[arm.id]!
        let node = PointRef(shape:0,command:1,role:.controlIn)
        try p.editRigReferenceChannel(donor,sourceBone:arm.id,channel:.x,edit:.key(frame:0,value:0,outgoing:.segmentSmooth))
        try p.editRigReferenceChannel(donor,sourceBone:arm.id,channel:.x,edit:.key(frame:80,value:42))
        try p.editRigReferenceLayerChannel(donor,sourceLayer:scarf.id,channel:.opacity,edit:.key(frame:0,value:1,outgoing:.easeOut))
        try p.editRigReferenceLayerChannel(donor,sourceLayer:scarf.id,channel:.opacity,edit:.key(frame:80,value:0.48))
        try p.editRigReferenceVisibility(donor,sourceLayer:scarf.id,edit:.key(frame:48,visible:false))
        try p.editRigReferenceDrawing(donor,sourceLayer:mouth.id,edit:.key(frame:40,sourceChild:open.id))
        try p.editRigReferencePoint(donor,sourceLayer:scarf.id,edit:.key(point:node,frame:0,delta:Vec2(2,-3)))
        try p.editRigReferencePoint(donor,sourceLayer:scarf.id,edit:.key(point:node,frame:80,delta:Vec2(9,-7)))
        try p.editRigReferenceChannel(target,sourceBone:arm.id,channel:.rotation,edit:.key(frame:0,value:-29))
        try p.editRigReferenceVisibility(target,sourceLayer:shut.id,edit:.key(frame:12,visible:false))
        try LinkedScenes.place(a.id,at:0,x:14,y:6,scale:1,rotation:0,opacity:1,in:&p)
        try LinkedScenes.place(b.id,at:0,x:120,y:-8,scale:1,rotation:0,opacity:1,in:&p)
        p.layers[p.layerIndex(donor)!].name = "领舞"
        p.layers[p.layerIndex(target)!].name = "替身"
        let vm = AppModel()
        vm.project = p
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:settings)
        defer { session.invalidateAndCancel() }
        func configure(_ provider:CloudProvider,responses:Bool = false) {
            vm.cloudProvider = provider
            vm.cloudBaseURL = "https://example.invalid/v1" + (responses ? "/responses" : "")
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                              model:vm.cloudModel,provider:provider,session:session)
        }
        configure(.openAI)
        var native = p
        try LinkedScenes.transferRigTake(from:donor,to:target,in:&native)
        do {
            _ = try vm.transferRigTake(from:donor,to:target,epoch:UUID(),revision:vm.revision)
            check(false,"stale native take accepted")
        } catch { check(vm.project == p && !vm.history.canUndo,"stale native confirm leaves all tracks") }
        _ = try vm.transferRigTake(from:donor,to:target,epoch:vm.documentEpoch,revision:vm.revision)
        check(vm.project == native && vm.history.canUndo,"native confirmed operation matches evaluated project")
        vm.undo()
        check(vm.project == p && !vm.history.canUndo,"native transfer undo")
        let cmd = "复制角色实例表演 《领舞》 到《替身》 替换私有轨"
        let bad = ["复制角色实例表演 《领舞》 到《替身》","复制角色实例表演 《领舞》 到《舞者》 替换私有轨",
                   "复制角色实例表演 《领舞》 到《领舞》 替换私有轨",
                   cmd.replacingOccurrences(of:"《领舞》",with:"《../角色》")]
        LiveRigCreationTransport.packets = []
        for text in bad {
            await vm.sendChat(text)
            check(vm.pendingStudioReview == nil && vm.project == p && LiveRigCreationTransport.packets.isEmpty,
                  "offline failure, no literal is uploaded: "+text)
        }
        await vm.sendChat(cmd)
        guard let local = vm.pendingStudioReview else { check(false,"local take review missing");return }
        check(local.proposed == native && vm.project == p && !vm.history.canUndo && LiveRigCreationTransport.packets.isEmpty,
              "literal staged exact native project before consent")
        vm.finishStudioReview(local,apply:false)
        check(vm.project == p && !vm.history.canUndo,"cancel replacement")
        let take = ("inspect_rig_take",["donor":"领舞","recipient":"替身"] as [String:Any])
        let swapped = ("inspect_rig_take",["donor":"替身","recipient":"领舞"] as [String:Any])
        let generic = ("inspect_project",["kind":"scene","page":1] as [String:Any])
        let finish = ("finish_task",["outcome":"complete","note":"已检查实例"] as [String:Any])
        let end = ("finish_task",["outcome":"blocked","note":"拒绝未验证的实例"] as [String:Any])
        let fields:[String:Any] = ["preset":"link_live_rig","target":"领舞","switchTo":"替身","shape":"copy_take"]
        let steps = try LiveRigCreationTransport.agentScript("link_live_rig",fields)
        let base = Array(steps.dropLast(2))
        LiveRigCreationTransport.agentSteps = base + [generic,finish,end]
        await vm.sendChat("Agent："+cmd)
        check(vm.pendingStudioReview == nil && vm.project == p,"Agent must inspect exact pair before edit")
        for i in 0..<3 {
            configure(i == 1 ? .anthropic : .openAI,responses:i == 2)
            LiveRigCreationTransport.packets = []
            LiveRigCreationTransport.agentSteps = [take] + base + [generic,finish,swapped,finish,take,finish]
            await vm.sendChat("Agent："+cmd)
            let results = try LiveRigCreationTransport.lastResults()
            let readbacks = results.filter { $0["verified"] != nil }
            check(readbacks.count == 2 && readbacks.first?["verified"] as? Bool == false &&
                  readbacks.last?["verified"] as? Bool == true &&
                  readbacks.last?["donor_tracks"] as? Int == 5 &&
                  readbacks.last?["recipient_tracks_before"] as? Int == 2 &&
                  results.filter({$0["ok"] as? Bool == false}).count == 3,
                  "Agent needs matching pre/post evidence, not scene counts or reversed pair")
            guard let proposal = vm.pendingStudioReview else {
                check(false,"Agent take missing "+(vm.chatMessages.last?.text ?? "")); return
            }
            check(proposal.proposed == native && vm.project == p && !vm.history.canUndo,"Agent staged native replacement")
            vm.finishStudioReview(proposal,apply:true)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("take-"+UUID().uuidString+".animuse-pack")
            defer { try? FileManager.default.removeItem(at:file) }
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            let reopened = try ProjectPack.load(Data(contentsOf:file)).0
            let first = reopened.liveRigReferences[0], second = reopened.liveRigReferences[1]
            check(reopened == native && first == p.liveRigReferences[0] && reopened.layer(root.id) == p.layer(root.id) &&
                  reopened.bone(arm.id) == p.bone(arm.id) && reopened.layer(target) == p.layer(target) &&
                  reopened.layer(donor) == p.layer(donor) && first.layers == a.layers && second.layers == b.layers &&
                  first.rigBoneChannelList.first!.track.keys[0].id != second.rigBoneChannelList.first!.track.keys[0].id &&
                  first.rigPointOverrideList.first!.id != second.rigPointOverrideList.first!.id &&
                  second.rigBoneChannelList.filter({$0.channel == .rotation}).isEmpty &&
                  second.rigVisibilityChannelList.map(\.source) == [scarf.id],
                  "reopened pack keeps wrapper, source/copy IDs and only copies donor private controls")
            for frame in 0...80 {
                let t = clock.seconds(frame), phase = Double(frame)/80
                let pose = Pose(project:reopened,time:t), before = Pose(project:p,time:t)
                let shift = 42*phase*phase*phase*(10-15*phase+6*phase*phase)
                // Bone pose is solved before placement. Artwork combines the
                // rigid skin and final parent matrices in the renderer.
                func stage(_ p:Project, _ pose:Pose, _ layer:UUID, _ bone:UUID) -> Vec2 {
                    let offset = p.layer(layer)!.rigidBindOffset ?? .identity
                    return (pose.layerTransform[layer]! * pose.skinMatrix(forBone:bone) * offset).apply(.zero)
                }
                let head = stage(reopened,pose,bScarf,bArm), donorHead = stage(reopened,pose,aScarf,aArm)
                check(head.distance(to:donorHead+Vec2(106,-14)) < 1e-6 && abs(head.x-120-shift) < 1e-6 &&
                      donorHead.distance(to:stage(p,before,aScarf,aArm)) < 1e-7,"independent placement and matching skinned artwork")
                let visible = pose.isVisible(reopened.layer(bScarf)!), donorVisible = pose.isVisible(reopened.layer(aScarf)!)
                check(visible == donorVisible && visible == (frame<48) && pose.isVisible(reopened.layer(scarf.id)!),
                      "donor stepped visibility, original remains visible")
                check(pose.activeSwitchChild(reopened.layer(aMouth)!)?.id == a.layers[frame<40 ? shut.id : open.id] &&
                      pose.activeSwitchChild(reopened.layer(bMouth)!)?.id == b.layers[frame<40 ? shut.id : open.id] &&
                      pose.activeSwitchChild(reopened.layer(mouth.id)!)?.id == shut.id,
                      "transfer exact cel, not ordinal identity")
                let offset = LinkedScenes.liveRigPointOffset(target,sourceLayer:scarf.id,point:node,at:t,in:reopened)
                let position = Vec2(2+7*phase,-3-4*phase)
                check((offset?.distance(to:position) ?? .infinity) < 1e-6 &&
                      LinkedScenes.liveRigPointOffset(donor,sourceLayer:scarf.id,point:node,at:t,in:reopened) == offset,
                      "private handle position follows donor's relative channel")
                let alpha = 1-0.52*(1-pow(1-phase,3))
                check(abs(reopened.layer(bScarf)!.anim.opacity.value(at:t)-alpha) < 1e-8 &&
                      reopened.layer(aScarf)!.anim.opacity.value(at:t) == reopened.layer(bScarf)!.anim.opacity.value(at:t) &&
                      abs(reopened.bone(bArm)!.anim.rotation.value(at:t) - (3+20*phase)) < 1e-8,
                      "transferred easing and restored inheritance on cleared rotation")
            }
            vm.undo()
            check(vm.project == p && !vm.history.canUndo,"one undo restores both original recipient tracks")
        }
        var isolated = native
        try isolated.editRigReferenceChannel(target,sourceBone:arm.id,channel:.x,edit:.key(frame:80,value:11))
        check(isolated.bone(bArm)!.anim.x.value(at:clock.seconds(80)) == 11 &&
              isolated.bone(aArm) == native.bone(aArm) && isolated.bone(arm.id) == native.bone(arm.id),
              "editing a transferred key does not mutate its donor or source")
        var refreshed = native
        refreshed.layers[refreshed.layerIndex(mouth.id)!].childIDs = [open.id,shut.id]
        try refreshed.refreshRigReferences(previous:native)
        let late = Pose(project:refreshed,time:clock.seconds(70))
        check(late.activeSwitchChild(refreshed.layer(aMouth)!)?.id == a.layers[open.id] &&
              late.activeSwitchChild(refreshed.layer(bMouth)!)?.id == b.layers[open.id],"source reorder keeps transferred cel ID")
        if failures.count == failed { print("PASS rig take \(total-start) checks; 243 fractional-clock poses with distinct placement, all five track families, source reorder, review, pack, undo, 3 intercepted wires") }
    }

    /// Independent analytic source functions, tested on reopened native
    /// artwork placement and authored curves including step endpoints.
    @MainActor static func liveRigScalarSpanChat() async throws {
        let start = total, failed = failures.count
        var base = Project(name:"在同源替身上移植一段表演"); base.duration = 2
        try base.setFrameRate(numerator:60_000,denominator:1001)
        let clock = base.frameClock
        var root = Layer(name:"人偶",kind:.group)
        let bone = Bone(name:"前臂",head:.zero,length:24)
        let art = VectorArt(shapes:[.init(fillHex:"#DDA3BE",commands:Shapes.rect(.init(minX:0,minY:0,maxX:24,maxY:10)))])
        let scarf = Layer(name:"围巾",kind:.vector,parentID:root.id,order:1,art:art,bounds:art.bounds,
                          boundBoneIDs:[bone.id],bindingMode:.rigid)
        root.childIDs = [scarf.id]; base.layers = [root,scarf]; base.bones = [bone]
        let aID = try base.makeRigReference(to:root.id), bID = try base.makeRigReference(to:root.id)
        let a = base.liveRigReferences[0], b = base.liveRigReferences[1]
        let aArm = a.bones[bone.id]!, bArm = b.bones[bone.id]!
        let aScarf = a.layers[scarf.id]!, bScarf = b.layers[scarf.id]!
        try base.editRigReferenceLayerChannel(aID,sourceLayer:scarf.id,channel:.opacity,
                                              edit:.key(frame:0,value:1,outgoing:.segmentSmooth))
        try base.editRigReferenceLayerChannel(aID,sourceLayer:scarf.id,channel:.opacity,
                                              edit:.key(frame:80,value:0.2))
        // Two nested slices: production ripple first keeps old smootherstep
        // phase on either side; a later copy starts/ends within its right window.
        _ = try TimelineRipple.apply(atFrame:24,frames:8,in:&base)
        let frames:[(Int,Double,Easing)] = [(0,0,.segmentSmooth),(48,90,.segmentStep),(72,65,.easeOut),(96,45,.linear)]
        for (f,v,e) in frames {
            try base.editRigReferenceChannel(aID,sourceBone:bone.id,channel:.x,edit:.key(frame:f,value:v,outgoing:e))
        }
        try base.editRigReferenceChannel(bID,sourceBone:bone.id,channel:.x,edit:.key(frame:0,value:8))
        try base.editRigReferenceChannel(bID,sourceBone:bone.id,channel:.y,edit:.key(frame:0,value:11))
        try base.editRigReferenceLayerChannel(bID,sourceLayer:scarf.id,channel:.opacity,edit:.key(frame:0,value:0.88))
        try LinkedScenes.place(a.id,at:0,x:14,y:6,scale:1,rotation:0,opacity:1,in:&base)
        try LinkedScenes.place(b.id,at:0,x:120,y:-8,scale:1,rotation:0,opacity:1,in:&base)
        base.layers[base.layerIndex(aID)!].name = "领舞"
        base.layers[base.layerIndex(bID)!].name = "替身"
        let prefix = "移植角色实例轴 《领舞》 到《替身》 "
        let boneGoal = prefix + "原骨《前臂》 横移 第12帧至第84帧 放到第18帧 替换此轴"
        let layerGoal = prefix + "原层《围巾》 不透明度 第39帧至第58帧 放到第5帧 替换此轴"
        let boneSpan = LinkedScenes.RigScalarSpan(first:12,last:84,destination:18)!
        let layerSpan = LinkedScenes.RigScalarSpan(first:39,last:58,destination:5)!
        var nativeBone = base, nativeLayer = base
        try LinkedScenes.transferRigScalarSpan(from:aID,to:bID,source:bone.id,axis:.bone(.x),span:boneSpan,in:&nativeBone)
        try LinkedScenes.transferRigScalarSpan(from:aID,to:bID,source:scarf.id,axis:.layer(.opacity),span:layerSpan,in:&nativeLayer)
        check(["复制角色实例表演","移植角色实例轴"].allSatisfy { name in
            StudioToolFinder.matches(name).contains { $0.id == "link_live_rig" }
        },"same capability is discoverable by both Chinese workflow names")
        var subframes = base
        let originalSubframe = (clock.seconds(48)+clock.seconds(49))*0.5
        // Imported authored subframe, not a wall-clock approximation.
        subframes.linkedScenes![0].rigBoneChannels![0].track.keys[1].time = originalSubframe
        subframes.linkedScenes![0].rigBoneChannels![0].track.keys[1].editorialLabel = .turquoise
        try subframes.refreshRigReferences(previous:base)
        try LinkedScenes.transferRigScalarSpan(from:aID,to:bID,source:bone.id,axis:.bone(.x),span:boneSpan,in:&subframes)
        let exactSubframe = subframes.bone(bArm)!.anim.x.keys[1]
        check(abs(exactSubframe.time-54.5/clock.rate) < 1e-12 && exactSubframe.editorialLabel == .turquoise &&
              exactSubframe.easing == .segmentStep,"private subframe and key color are preserved, not rounded")
        var outside = base
        var different = Layer(name:"另一套人偶",kind:.group)
        let differentBone = Bone(name:"前臂",head:.zero,length:24)
        let differentScarf = Layer(name:"围巾",kind:.vector,parentID:different.id,order:outside.maxOrder+1,
                                   art:art,bounds:art.bounds,boundBoneIDs:[differentBone.id],bindingMode:.rigid)
        different.childIDs = [differentScarf.id]
        outside.layers += [different,differentScarf]; outside.bones.append(differentBone)
        let other = try outside.makeRigReference(to:different.id), beforeOutside = outside
        do {
            try LinkedScenes.transferRigScalarSpan(from:aID,to:other,source:bone.id,axis:.bone(.x),span:boneSpan,in:&outside)
            check(false,"span crossed a different matching-name rig source")
        } catch { check(outside == beforeOutside,"same labels alone do not qualify different source") }
        let boneTrack = nativeBone.bone(bArm)!.anim.x
        check(boneTrack.keys.count == 4 && boneTrack.keys.map(\.time) == [18,54,78,90].map(clock.seconds) &&
              boneTrack.keys[0].curveWindow == Vec2(0.25,1) &&
              boneTrack.keys[1].easing == .segmentStep &&
              (boneTrack.keys[2].curveWindow?.distance(to:Vec2(0,0.5)) ?? 1) < 1e-7,
              "cropped continuous boundaries and interior step stay authored")
        let lw = nativeLayer.layer(bScarf)!.anim.opacity.keys.first?.curveWindow
        check((lw?.distance(to:Vec2(31.0/80,50.0/80)) ?? 1) < 1e-7,
              "ripple ease window is restricted, not restarted a second time")
        let vm = AppModel(); vm.project = base
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:settings)
        defer { session.invalidateAndCancel() }
        func configure(_ provider:CloudProvider,responses:Bool = false) {
            vm.cloudProvider = provider
            vm.cloudBaseURL = "https://example.invalid/v1" + (responses ? "/responses" : "")
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                              model:vm.cloudModel,provider:provider,session:session)
        }
        configure(.openAI)
        do {
            _ = try vm.copyRigScalarSpan(from:aID,to:bID,source:bone.id,axis:.bone(.x),span:boneSpan,
                                         epoch:vm.documentEpoch,revision:vm.revision+1)
            check(false,"stale native span applied")
        } catch { check(vm.project == base && !vm.history.canUndo,"stale native confirmation fails closed") }
        _ = try vm.copyRigScalarSpan(from:aID,to:bID,source:bone.id,axis:.bone(.x),span:boneSpan,
                                     epoch:vm.documentEpoch,revision:vm.revision)
        check(vm.project == nativeBone,"native editor applies only chosen span and axis")
        vm.undo()
        check(vm.project == base && !vm.history.canUndo,"native copy span undo")
        LiveRigCreationTransport.packets = []
        let bad = [boneGoal.replacingOccurrences(of:"放到第18帧",with:"放到第119帧"),
                   boneGoal.replacingOccurrences(of:"第84帧",with:"第12帧"),
                   boneGoal.replacingOccurrences(of:"横移",with:"旋转"),
                   boneGoal.replacingOccurrences(of:"替换此轴",with:""),
                   boneGoal.replacingOccurrences(of:"原骨《前臂》",with:"原骨《肌肉》")]
        for phrase in bad {
            await vm.sendChat(phrase)
            check(vm.pendingStudioReview == nil && vm.project == base && LiveRigCreationTransport.packets.isEmpty,
                  "unsafe span declined locally")
        }
        await vm.sendChat(boneGoal)
        guard let local = vm.pendingStudioReview else { check(false,"literal span approval missing"); return }
        check(local.proposed == nativeBone && vm.project == base,"literal prepared exact native draft")
        vm.finishStudioReview(local,apply:false)
        check(vm.project == base && !vm.history.canUndo,"literal decline untouched")
        let exact = ("inspect_rig_take",["donor":"领舞","recipient":"替身"] as [String:Any])
        let wrong = ("inspect_rig_take",["donor":"替身","recipient":"领舞"] as [String:Any])
        let generic = ("inspect_project",["kind":"scene","page":1] as [String:Any])
        let finish = ("finish_task",["outcome":"complete","note":"已验证移植的轴"] as [String:Any])
        let stop = ("finish_task",["outcome":"blocked","note":"已拒绝错误的帧"] as [String:Any])
        func smoother(_ u:Double) -> Double { u*u*u*(10-15*u+6*u*u) }
        func boneValue(_ f:Double) -> Double {
            if f < 48 { return 90*smoother(f/48) }
            if f < 72 { return 90 }
            return 65 - 20*(1-pow(1-(f-72)/24,3))
        }
        for i in 0..<3 {
            let isBone = i != 1
            configure(i == 1 ? .anthropic : .openAI,responses:i == 2)
            let goal = isBone ? boneGoal : layerGoal
            let span = isBone ? boneSpan : layerSpan
            let fields:[String:Any] = ["preset":"link_live_rig","shape":"copy_span","target":"领舞","switchTo":"替身",
                                       "text":isBone ? "前臂" : "围巾","hint":isBone ? "bone.x" : "layer.opacity",
                                       "from":span.first,"to":span.last,"value":span.destination]
            let all = try LiveRigCreationTransport.agentScript("link_live_rig",fields)
            let baseCalls = Array(all.dropLast(2))
            if i == 0 {
                // No source-range rewriting by a tool, even after correctly
                // inspecting both existing instances.
                var changed = fields; changed["value"] = span.destination+1
                let altered = try LiveRigCreationTransport.agentScript("link_live_rig",changed)
                LiveRigCreationTransport.agentSteps = [exact] + Array(altered.dropLast(2)) + [exact,finish,stop]
                await vm.sendChat("Agent："+goal)
                check(vm.pendingStudioReview == nil && vm.project == base,"Agent cannot shift another target frame")
                LiveRigCreationTransport.agentSteps = baseCalls + [generic,finish,stop]
                await vm.sendChat("Agent："+goal)
                check(vm.pendingStudioReview == nil && vm.project == base,"Agent must first inspect exact pair")
            }
            LiveRigCreationTransport.packets = []
            LiveRigCreationTransport.agentSteps = [exact]+baseCalls+[generic,finish,wrong,finish,exact,finish]
            await vm.sendChat("Agent："+goal)
            let reports = try LiveRigCreationTransport.lastResults()
            let reread = reports.filter { $0["verified"] != nil }
            check(reread.count == 2 && reread.first?["verified"] as? Bool == false &&
                  reread.last?["verified"] as? Bool == true &&
                  reread.last?["destination_first"] as? Int == span.destination &&
                  reread.last?["destination_last"] as? Int == span.placedLast &&
                  reread.last?["destination_keys"] as? Int == (isBone ? 4:2) &&
                  reports.filter({$0["ok"] as? Bool == false}).count == 3,
                  "Agent exact authored span verification; generic and reversed witnesses rejected")
            guard let proposal = vm.pendingStudioReview else {
                check(false,"Agent span approval missing "+(vm.chatMessages.last?.text ?? "")); return
            }
            let native = isBone ? nativeBone : nativeLayer
            check(proposal.proposed == native && vm.project == base && !vm.history.canUndo,"Agent staged exact one-axis repair")
            vm.finishStudioReview(proposal,apply:true)
            let path = FileManager.default.temporaryDirectory.appendingPathComponent("span-"+UUID().uuidString+".animuse-pack")
            defer { try? FileManager.default.removeItem(at:path) }
            try ProjectPack.save(vm.project,audioURL:nil,to:path)
            let reopen = try ProjectPack.load(Data(contentsOf:path)).0
            check(reopen == native && reopen.layer(aID) == base.layer(aID) && reopen.layer(bID) == base.layer(bID) &&
                  reopen.bone(aArm) == base.bone(aArm) && reopen.bone(bone.id) == base.bone(bone.id) &&
                  reopen.layer(aScarf) == base.layer(aScarf) && reopen.layer(scarf.id) == base.layer(scarf.id) &&
                  reopen.bone(bArm)!.anim.y == base.bone(bArm)!.anim.y &&
                  (isBone ? reopen.layer(bScarf)!.anim.opacity == base.layer(bScarf)!.anim.opacity :
                            reopen.bone(bArm)!.anim.x == base.bone(bArm)!.anim.x),
                  "exact reopened source, sibling and unrelated recipient axis")
            var peak = 0.0
            for sample in 0...456 {
                let frame = Double(sample)/4
                let original = min(Double(span.last),max(Double(span.first),frame-Double(span.destination-span.first)))
                let t = sample%4 == 0 ? clock.seconds(sample/4) : frame/clock.rate
                let pose = Pose(project:reopen,time:t)
                if isBone {
                    let loc = (pose.layerTransform[bScarf]! * pose.skinMatrix(forBone:bArm)).apply(.zero)
                    let expected = Vec2(120+boneValue(original),3)
                    peak = max(peak,loc.distance(to:expected))
                    check(loc.distance(to:expected) < 1e-6,"skinned clip samples with held tails and exact step")
                } else {
                    let value = reopen.layer(bScarf)!.anim.opacity.value(at:t)
                    let measured = pose.layerOpacity[bScarf] ?? -1
                    let expected = 1-0.8*smoother((original-8)/80)
                    peak = max(peak,abs(measured-expected))
                    check(abs(measured-expected)<1e-8 && abs(value-expected)<1e-8,
                          "applied opacity reproduces twice-cropped nonlinear phase")
                }
            }
            print("Rig span "+(fields["hint"] as! String)+" peak analytic error "+String(peak))
            vm.undo()
            check(vm.project == base && !vm.history.canUndo,"one undo restores selected recipient axis")
        }
        if failures.count == failed { print("PASS scalar span: "+String(total-start)+" checks, 1371 native fractional-clock samples, 3 intercepted Agent wires, exact pack/review/undo") }
    }

    /// Independently evaluate the donor's cropped cubic, subframe hold and
    /// outgoing ease, checking the *placed* contour and opacity after reopen.
    @MainActor private static func checkScalarSplicePose(_ scene:Project, before:Project, copy:UUID,
                                                        arm:UUID, moved:Bool) {
        let clock = scene.frameClock
        guard let art = scene.layer(copy)?.art else { check(false,"missing private artwork"); return }
        for q in 0...448 {
            let f = Double(q)/4, t = q%4 == 0 ? clock.seconds(q/4) : f/clock.rate
            let pose = Pose(project:scene,time:t), old = Pose(project:before,time:t)
            let matrix = pose.layerTransform[copy]! * pose.skinMatrix(forBone:arm)
            let original = old.layerTransform[copy]! * old.skinMatrix(forBone:arm)
            let path = art.transformed(by:matrix).shapes[0].commands
            guard case .quad(let c,let tip) = path[1] else { check(false,"missing quadratic segment"); return }
            if f < 36 || f >= 56 {
                check(path == art.transformed(by:original).shapes[0].commands &&
                      pose.layerOpacity[copy] == old.layerOpacity[copy],"exact recipient before/after interval")
                continue
            }
            if moved {
                let x:Double
                if f < 42.5 {
                    let u = 0.25 + 0.5*(f-36)/6.5
                    let phase = (u*u*u-0.015625)/(0.421875-0.015625)
                    x = 2+40*phase
                } else if f < 50 { x = 42 }
                else { x = -10+16*(1-pow(1-(f-50)/6,3)) }
                let offset = Vec2(120+x,3)
                check(c.distance(to:offset+Vec2(12,-3)) < 1e-7 && tip.distance(to:offset+Vec2(24,0)) < 1e-7 &&
                      pose.layerOpacity[copy] == old.layerOpacity[copy],"native placed curve and held edge")
            } else {
                let u = (f-36)/10
                let alpha = f < 46 ? 0.4+0.52*u*u*u*(10-15*u+6*u*u) : 0.92-0.32*(f-46)/10
                check(abs((pose.layerOpacity[copy] ?? -1)-alpha) < 1e-8 &&
                      path == art.transformed(by:original).shapes[0].commands,"alpha edit leaves original contour")
            }
        }
    }

    /// Same source artwork, different private values. Test the layer path
    /// independently of FK bone transfer, including source and sibling safety.
    @MainActor private static func liveRigRelativeLayerChat(_ source:Project, donor:UUID, target:UUID,
                                                            artwork:UUID) async throws {
        var p = source
        let clock = p.frameClock
        let lead = p.liveRigReferences[0].layers[artwork]!, child = p.liveRigReferences[1].layers[artwork]!
        let observer = p.liveRigReferences[2].layers[artwork]!
        let span = LinkedScenes.RigScalarSpan(first:8,last:28,destination:36)!
        let rows:[(LayerProperty,Int,[Double],[Double])] = [
            (.x,14,[1200,1220,1240],[-400,-360]), (.y,20,[-2,6,2],[30,34]),
            (.scaleX,14,[4,6,5],[0.5,0.625]), (.scaleY,20,[1.25,0.625,1.25],[1.5,1.5]),
            (.rotation,16,[450,810,490],[-300,-260])
        ]
        for (channel,mid,values,edges) in rows {
            for (frame,value) in zip([8,mid,28],values) {
                try p.editRigReferenceLayerChannel(donor,sourceLayer:artwork,channel:channel,
                    edit:.key(frame:frame,value:value,outgoing:frame == 8 ? .easeIn : .linear))
            }
            for (frame,value) in zip([36,56],edges) {
                try p.editRigReferenceLayerChannel(target,sourceLayer:artwork,channel:channel,
                    edit:.key(frame:frame,value:value,outgoing:.easeOut))
            }
        }
        // Existing 0.4 → 0.92 → 0.6 becomes 0.1 → 0.62 → 0.3,
        // despite 0.1 + (0.6 - 0.4) and 0.3 differing by a few ULPs.
        for (f,v) in [(36,0.1),(56,0.3)] {
            try p.editRigReferenceLayerChannel(target,sourceLayer:artwork,channel:.opacity,edit:.key(frame:f,value:v))
        }
        func paste(_ input:inout Project, _ channel:LayerProperty, _ paired:Bool) throws {
            try LinkedScenes.transferRigScalarSpan(from:donor,to:target,source:artwork,axis:.layer(channel),span:span,
                                                   preserveOutside:true,relative:true,paired:paired,in:&input)
        }
        for i in 0..<5 {
            var bad = p
            switch i {
            case 0: try bad.editRigReferenceLayerChannel(target,sourceLayer:artwork,channel:.y,edit:.followSource)
            case 1: try bad.editRigReferenceLayerChannel(target,sourceLayer:artwork,channel:.y,edit:.key(frame:56,value:34.00001))
            case 2: try bad.editRigReferenceLayerChannel(donor,sourceLayer:artwork,channel:.scaleY,edit:.key(frame:20,value:10))
            case 3:
                try bad.editRigReferenceLayerChannel(target,sourceLayer:artwork,channel:.opacity,edit:.key(frame:36,value:0.6))
                try bad.editRigReferenceLayerChannel(target,sourceLayer:artwork,channel:.opacity,edit:.key(frame:56,value:0.8))
            default: bad.layers[bad.layerIndex(child)!].anim.y.keys[0].value += 1
            }
            let prior = bad
            do { try paste(&bad,i == 3 ? .opacity : (i == 2 ? .scaleX : .x),i != 3)
                check(false,"reject missing second axis, seam mismatch, overflow or stale materialization") }
            catch { check(bad == prior,"invalid private layer transfer is atomic") }
        }
        let vm = AppModel(); vm.project = p
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:cfg)
        defer { session.invalidateAndCancel() }
        let read = ("inspect_rig_take",["donor":"领舞","recipient":"替身"] as [String:Any])
        let done = ("finish_task",["outcome":"complete","note":"已核对接收图层"] as [String:Any])
        let stop = ("finish_task",["outcome":"blocked","note":"图层不匹配"] as [String:Any])
        let cases:[(String,String,LayerProperty,Bool,Double,Int)] = [
            ("双轴缩放","layer.scaleXY",.scaleX,true,0.75,42),("双轴位移","layer.xy",.x,true,-380,42),
            ("旋转","layer.rotation",.rotation,false,60,44),("不透明度","layer.opacity",.opacity,false,0.62,46),
            ("纵移","layer.y",.y,false,38,48),("纵向缩放","layer.scaleY",.scaleY,false,0.75,48)
        ]
        for (label,hint,channel,paired,peak,frame) in cases {
            var expected = p
            try paste(&expected,channel,paired)
            let scope = LinkedScenes.RigScalarAxis.layer(channel)
            let anim = expected.layer(child)!.anim
            check(abs(anim[channel].value(at:clock.seconds(frame))-peak) < 1e-12,"relative layer peak")
            if paired {
                let b:LayerProperty = channel == .x ? .y : .scaleY
                check(anim[b].value(at:clock.seconds(48)) == (channel == .x ? 38 : 0.75),"independent paired phase")
            } else {
                for other in LayerProperty.allCases where other != channel {
                    check(anim[other] == p.layer(child)!.anim[other],"no implicit companion axis")
                }
            }
            check(expected.layer(artwork) == p.layer(artwork) && expected.layer(observer) == p.layer(observer) &&
                  expected.layer(lead) == p.layer(lead) && expected.bones == p.bones,"no edits to siblings, bones or artwork")
            try vm.copyRigScalarSpan(from:donor,to:target,source:artwork,axis:scope,span:span,
                preserveOutside:true,relative:true,paired:paired,epoch:vm.documentEpoch,revision:vm.revision)
            check(vm.project == expected,"native sheet and layer splice agree")
            vm.undo(); check(vm.project == p && !vm.history.canUndo,"one-step layer undo")
            let goal = "相对粘贴实例轴段 《领舞》 到《替身》 原层《围巾》 " + label + " 第8帧至第28帧 放到第36帧 保留段外"
            LiveRigCreationTransport.packets = []
            await vm.sendChat(goal)
            guard let plain = vm.pendingStudioReview else { check(false,"missing literal layer proposal"); return }
            check(plain.proposed == expected && vm.project == p && LiveRigCreationTransport.packets.isEmpty,
                  "local layer transfer requests no network")
            vm.finishStudioReview(plain,apply:false)
            var fields:[String:Any] = ["preset":"link_live_rig","shape":"paste_relative_span","target":"领舞",
                                      "switchTo":"替身","text":"围巾","hint":hint,"from":8,"to":28,"value":36]
            let steps = Array(try LiveRigCreationTransport.agentScript("link_live_rig",fields).dropLast(2))
            for i in 0..<3 {
                vm.cloudProvider = i == 1 ? .anthropic : .openAI
                vm.cloudBaseURL = "https://example.invalid/v1"+(i == 2 ? "/responses":"")
                vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                                  model:vm.cloudModel,provider:vm.cloudProvider,session:session)
                if i == 0 && paired {
                    fields["hint"] = hint.replacingOccurrences(of:"layer.",with:"bone.")
                    fields["text"] = "前臂"
                    let invalid = Array(try LiveRigCreationTransport.agentScript("link_live_rig",fields).dropLast(2))
                    LiveRigCreationTransport.agentSteps = [read]+invalid+[read,done,stop]
                    await vm.sendChat("Agent："+goal)
                    check(vm.pendingStudioReview == nil && vm.project == p,"cannot swap a drawing for a bone")
                }
                LiveRigCreationTransport.packets = []
                LiveRigCreationTransport.agentSteps = [read]+steps+[read,done]
                await vm.sendChat("Agent："+goal)
                let receipt = try LiveRigCreationTransport.lastResults().last { $0["verified"] as? Bool == true }
                let proof = scope.usesRelativeRatio ? "ratios_verified" : "deltas_verified"
                let partner = receipt?["paired_axis"] as? [String:Any]
                guard let review = vm.pendingStudioReview else { check(false,"missing API layer proposal"); return }
                check(receipt?["same_source_layer"] as? Bool == true && receipt?[proof] as? Bool == true &&
                      receipt?["other_layer_channels_unchanged"] as? Bool == true &&
                      receipt?["outside_unchanged"] as? Bool == true && receipt?["axis"] as? String == scope.code,
                      "native layer and each authored segment verified")
                check(paired ? (partner?[proof] as? Bool == true && partner?["axis"] as? String == scope.relativePartner?.code)
                             : partner == nil,"partner independently verified only for pairs")
                check(vm.project == p && review.proposed == expected,"review before commit")
                vm.finishStudioReview(review,apply:i != 0)
                if i == 0 { check(vm.project == p && !vm.history.canUndo,"cancel layer paste"); continue }
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("layer-"+UUID().uuidString+".animuse-pack")
                defer { try? FileManager.default.removeItem(at:url) }
                try ProjectPack.save(vm.project,audioURL:nil,to:url)
                let scene = try ProjectPack.load(Data(contentsOf:url)).0
                check(scene == expected,"layer edits survive reopen")
                for n in 0...188 {
                    let t = n % 2 == 0 ? clock.seconds(n/2) : Double(n)/(2*clock.rate)
                    let before = Pose(project:p,time:t), after = Pose(project:scene,time:t)
                    if n <= 72 || n >= 112 {
                        check(before.layerTransform[child] == after.layerTransform[child] &&
                              before.layerOpacity[child] == after.layerOpacity[child],"untouched outside layer motion")
                    } else if n == frame*2 {
                        if channel == .opacity { check(abs((after.layerOpacity[child] ?? -1)-peak)<1e-10,"physical fade") }
                        else { check(before.layerTransform[child] != after.layerTransform[child],"physical transform changed") }
                    }
                }
                vm.undo(); check(vm.project == p && !vm.history.canUndo,"restore pre-transfer project")
            }
        }
    }

    @MainActor static func liveRigScalarSpliceChat() async throws {
        var p = Project(name:"替身只换中间动作"); p.duration = 2
        try p.setFrameRate(numerator:60_000,denominator:1001)
        let clock = p.frameClock
        var root = Layer(name:"舞者",kind:.group)
        let arm = Bone(name:"前臂",head:.zero,length:24)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#DF9C33",commands:[
            .move(.zero),.quad(control:Vec2(12,-3),to:Vec2(24,0)),.line(Vec2(24,12)),.line(Vec2(0,12)),.close])])
        let scarf = Layer(name:"围巾",kind:.vector,parentID:root.id,order:1,art:art,bounds:art.bounds,
                          boundBoneIDs:[arm.id],bindingMode:.rigid)
        root.childIDs = [scarf.id]; p.layers = [root,scarf]; p.bones = [arm]
        let donor = try p.makeRigReference(to:root.id), target = try p.makeRigReference(to:root.id)
        let observer = try p.makeRigReference(to:root.id)
        let a = p.liveRigReferences[0], b = p.liveRigReferences[1], c = p.liveRigReferences[2]
        let bArm = b.bones[arm.id]!, bScarf = b.layers[scarf.id]!
        let lead:[(Int,Double,Easing)] = [(0,-3,.linear),(8,2,.easeIn),(14,42,.segmentStep),(22,-10,.easeOut),(28,6,.linear)]
        let tail:[(Int,Double,Easing)] = [(0,-7,.linear),(36,2,.easeOut),(50,14,.linear),(56,6,.easeIn),(100,50,.linear)]
        for (id,rows) in [(donor,lead),(target,tail)] {
            for (f,v,e) in rows {
                try p.editRigReferenceChannel(id,sourceBone:arm.id,channel:.x,edit:.key(frame:f,value:v,outgoing:e))
            }
        }
        try p.editRigReferenceChannel(target,sourceBone:arm.id,channel:.y,edit:.key(frame:0,value:11))
        let fade:[(Int,Double,Easing)] = [(0,0.8,.linear),(8,0.4,.segmentSmooth),(18,0.92,.linear),(28,0.6,.linear)]
        let oldFade:[(Int,Double,Easing)] = [(0,1,.easeIn),(36,0.4,.linear),(44,0.7,.linear),(56,0.6,.easeOut),(94,0.98,.linear)]
        for (id,rows) in [(donor,fade),(target,oldFade)] {
            for (f,v,e) in rows {
                try p.editRigReferenceLayerChannel(id,sourceLayer:scarf.id,channel:.opacity,edit:.key(frame:f,value:v,outgoing:e))
            }
        }
        p.linkedScenes![0].rigBoneChannels![0].track.keys[1].curveWindow = Vec2(0.25,0.75)
        p.linkedScenes![0].rigBoneChannels![0].track.keys[2].time = 14.5/clock.rate
        p.linkedScenes![0].rigBoneChannels![0].track.keys[2].editorialLabel = .turquoise
        p.linkedScenes![1].rigBoneChannels![0].track.keys[1].editorialLabel = .violet
        try p.refreshRigReferences()
        try LinkedScenes.place(a.id,at:0,x:14,y:6,scale:1,rotation:0,opacity:1,in:&p)
        try LinkedScenes.place(b.id,at:0,x:120,y:-8,scale:1,rotation:0,opacity:1,in:&p)
        for (id,name) in [(donor,"领舞"),(target,"替身"),(observer,"旁观")] { p.layers[p.layerIndex(id)!].name = name }
        let span = LinkedScenes.RigScalarSpan(first:8,last:28,destination:36)!
        try await liveRigRelativeLayerChat(p,donor:donor,target:target,artwork:scarf.id)
        func splice(_ base:Project,_ moved:Bool) throws -> Project {
            var copy = base
            try LinkedScenes.transferRigScalarSpan(from:donor,to:target,source:moved ? arm.id : scarf.id,
                                                   axis:moved ? .bone(.x) : .layer(.opacity),span:span,
                                                   preserveOutside:true,in:&copy)
            return copy
        }
        let bone = try splice(p,true), layer = try splice(p,false)
        let old = p.bone(bArm)!.anim.x.keys, keys = bone.bone(bArm)!.anim.x.keys
        guard keys.count == 6 else { check(false,"private axis not spliced"); return }
        check(keys[0] == old[0] && keys[1].id == old[1].id && keys[1].editorialLabel == .violet &&
              keys[1].curveWindow == Vec2(0.25,0.75) && keys[1].easing == .easeIn &&
              keys[4] == old[3] && keys[5] == old[4],"seam IDs, incoming and outgoing neighborhoods retained")
        check(abs(keys[2].time-42.5/clock.rate) < 1e-12 && keys[2].editorialLabel == .turquoise &&
              keys[2].easing == .segmentStep && keys[3].id == old[2].id && keys[3].time == clock.seconds(50) &&
              keys[2].id != p.bone(a.bones[arm.id]!)!.anim.x.keys[2].id,"scoped new key and retained coincident recipient key")
        check(bone.liveRigReferences[1].rigBoneChannelList.map(\.channel) == [.x,.y] &&
              bone.bone(bArm)!.anim.y == p.bone(bArm)!.anim.y,"other axes and ordering intact")
        var mismatch = p
        try mismatch.editRigReferenceChannel(target,sourceBone:arm.id,channel:.x,edit:.key(frame:56,value:Double(6).nextUp))
        var near = p
        near.linkedScenes![1].rigBoneChannels![0].track.keys[1].time += 1e-5
        try near.refreshRigReferences()
        var stale = p
        stale.bones[stale.boneIndex(bArm)!].anim.x.keys[0].value += 1
        var crowded = p
        let extra = (1...1019).map { Keyframe(time:Double($0)/3000,value:0,easing:.linear) }
        crowded.linkedScenes![1].rigBoneChannels![0].track.keys.insert(contentsOf:extra,at:1)
        try crowded.refreshRigReferences()
        for bad in [mismatch,near,stale,crowded,bone] {
            var copy = bad
            do {
                try LinkedScenes.transferRigScalarSpan(from:donor,to:target,source:arm.id,axis:.bone(.x),
                                                       span:span,preserveOutside:true,in:&copy)
                check(false,"accepted mismatched seam, stale child, overflow or duplicate")
            } catch { check(copy == bad,"unsafe splice never partially replaces an axis") }
        }

        let vm = AppModel(); vm.project = p
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:cfg)
        defer { session.invalidateAndCancel() }
        func configure(_ provider:CloudProvider,responses:Bool = false) {
            vm.cloudProvider = provider; vm.cloudBaseURL = "https://example.invalid/v1"+(responses ? "/responses":"")
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                              model:vm.cloudModel,provider:provider,session:session)
        }
        configure(.openAI)
        do {
            try vm.copyRigScalarSpan(from:donor,to:target,source:arm.id,axis:.bone(.x),span:span,
                                     preserveOutside:true,epoch:vm.documentEpoch,revision:vm.revision+1)
            check(false,"stale dialog applied splice")
        } catch { check(vm.project == p && !vm.history.canUndo,"revision mismatch is nonmutating") }
        try vm.copyRigScalarSpan(from:donor,to:target,source:arm.id,axis:.bone(.x),span:span,
                                 preserveOutside:true,epoch:vm.documentEpoch,revision:vm.revision)
        check(vm.project == bone,"native UI applies same isolated scalar splice")
        vm.undo(); check(vm.project == p && !vm.history.canUndo,"single native undo")
        let prefix = "粘贴实例轴段 《领舞》 到《替身》 ", suffix = " 第8帧至第28帧 放到第36帧 保留段外"
        let boneGoal = prefix+"原骨《前臂》 横移"+suffix, layerGoal = prefix+"原层《围巾》 不透明度"+suffix
        check(StudioToolFinder.matches("粘贴实例轴段").contains { $0.id == "link_live_rig" } &&
              StudioSuite.requiredNumbersByShape("link_live_rig")?["paste_scalar_span"] == ["from","to","value"],
              "discoverable splice with required wire frame addresses")
        LiveRigCreationTransport.packets = []
        for invalid in [boneGoal.replacingOccurrences(of:"保留段外",with:"替换此轴"),
                        boneGoal.replacingOccurrences(of:"第36帧",with:"第37帧"),
                        boneGoal.replacingOccurrences(of:"替身",with:"旁观"),
                        layerGoal.replacingOccurrences(of:"不透明度",with:"旋转")] {
            await vm.sendChat(invalid)
            check(vm.pendingStudioReview == nil && vm.project == p && LiveRigCreationTransport.packets.isEmpty,
                  "missing private row, unsafe mode and misaligned spans refused locally")
        }
        await vm.sendChat(boneGoal)
        guard let local = vm.pendingStudioReview else { check(false,"local scalar splice absent"); return }
        check(local.proposed == bone && vm.project == p && LiveRigCreationTransport.packets.isEmpty &&
              abs(local.initialTime-clock.seconds(46)) < 1e-12,"literal review inside interval; no provider")
        vm.finishStudioReview(local,apply:false)
        check(vm.project == p && !vm.history.canUndo,"cancel leaves both takes untouched")
        let exact = ("inspect_rig_take",["donor":"领舞","recipient":"替身"] as [String:Any])
        let wrong = ("inspect_rig_take",["donor":"领舞","recipient":"旁观"] as [String:Any])
        let generic = ("inspect_project",["kind":"scene","page":1] as [String:Any])
        let finish = ("finish_task",["outcome":"complete","note":"已核对段外"] as [String:Any])
        let stop = ("finish_task",["outcome":"blocked","note":"未完成段内核验"] as [String:Any])
        for i in 0..<3 {
            configure(i == 1 ? .anthropic : .openAI,responses:i == 2)
            let moved = i != 1, goal = moved ? boneGoal : layerGoal
            let fields:[String:Any] = ["preset":"link_live_rig","shape":"paste_scalar_span","target":"领舞","switchTo":"替身",
                                       "text":moved ? "前臂":"围巾","hint":moved ? "bone.x":"layer.opacity",
                                       "from":8,"to":28,"value":36]
            let lead = Array(try LiveRigCreationTransport.agentScript("link_live_rig",fields).dropLast(2))
            if i == 0 {
                for missing in ["from","to","value"] {
                    var incomplete = fields; incomplete[missing] = nil
                    let data = try JSONSerialization.data(withJSONObject:incomplete)
                    check((try? JSONDecoder().decode(ActionSpec.self,from:data)) == nil,"must supply all splice frames")
                }
                var unsafe = fields; unsafe["shape"] = "copy_span"
                let escalated = Array(try LiveRigCreationTransport.agentScript("link_live_rig",unsafe).dropLast(2))
                LiveRigCreationTransport.agentSteps = [exact]+escalated+[exact,finish,stop]
                await vm.sendChat("Agent："+goal)
                check(vm.pendingStudioReview == nil && vm.project == p,"cannot upgrade protected splice into whole-axis replacement")
                LiveRigCreationTransport.agentSteps = lead+[generic,finish,stop]
                await vm.sendChat("Agent："+goal)
                check(vm.pendingStudioReview == nil && vm.project == p,"exact pair inspection required before edit")
            }
            LiveRigCreationTransport.packets = []
            LiveRigCreationTransport.agentSteps = [exact]+lead+[generic,finish,wrong,finish,exact,finish]
            await vm.sendChat("Agent："+goal)
            let results = try LiveRigCreationTransport.lastResults()
            let reads = results.filter { $0["verified"] != nil }
            check(reads.count == 2 && reads.first?["verified"] as? Bool == false &&
                  reads.last?["verified"] as? Bool == true && reads.last?["materialized_tracks_match"] as? Bool == true &&
                  reads.last?["outside_unchanged"] as? Bool == true && reads.last?["destination_first"] as? Int == 36 &&
                  reads.last?["destination_last"] as? Int == 56 && reads.last?["destination_interior_keys"] as? Int == (moved ? 2:1) &&
                  results.filter({$0["ok"] as? Bool == false}).count == 3,
                  "inspect exact pair and materialized channels; reject generic and wrong-pair witnesses")
            guard let review = vm.pendingStudioReview else { check(false,"missing protected splice review"); return }
            let native = moved ? bone : layer
            check(review.proposed == native && vm.project == p && !vm.history.canUndo,"staged native result, approval not assumed")
            vm.finishStudioReview(review,apply:true)
            let path = FileManager.default.temporaryDirectory.appendingPathComponent("scalar-paste-"+UUID().uuidString+".animuse-pack")
            defer { try? FileManager.default.removeItem(at:path) }
            try ProjectPack.save(vm.project,audioURL:nil,to:path)
            let saved = try ProjectPack.load(Data(contentsOf:path)).0
            check(saved == native && saved.layer(scarf.id) == p.layer(scarf.id) && saved.bone(arm.id) == p.bone(arm.id) &&
                  saved.layer(a.layers[scarf.id]!) == p.layer(a.layers[scarf.id]!) &&
                  saved.bone(a.bones[arm.id]!) == p.bone(a.bones[arm.id]!) &&
                  saved.layer(c.layers[scarf.id]!) == p.layer(c.layers[scarf.id]!) &&
                  saved.layer(target) == p.layer(target),"pack reopen retains donor, sibling, master and wrapper")
            checkScalarSplicePose(saved,before:p,copy:bScarf,arm:bArm,moved:moved)
            vm.undo(); check(vm.project == p && !vm.history.canUndo,"single undo after reviewed splice")
        }
    }

    /// Check native display at every quarter frame; don't use the splice
    /// implementation as the oracle for where a blink/stroke starts and ends.
    @MainActor static func liveRigStepSpanChat() async throws {
        let begin = total, beforeFailures = failures.count
        var p = Project(name:"替身对口型"); try p.setFrameRate(numerator:60_000,denominator:1001)
        let clock = p.frameClock; p.duration = clock.seconds(120)
        var root = Layer(name:"演员",kind:.group)
        let arm = Bone(name:"前臂",head:.zero,length:20)
        let art = VectorArt(shapes:[.init(fillHex:"#F28775",commands:Shapes.rect(.init(minX:0,minY:0,maxX:20,maxY:10)))])
        let scarf = Layer(name:"围巾",kind:.vector,parentID:root.id,order:1,art:art,bounds:art.bounds,
                          boundBoneIDs:[arm.id],bindingMode:.rigid)
        var mouth = Layer(name:"嘴形",kind:.switchLayer,parentID:root.id,order:2)
        let shut = Layer(name:"闭嘴",kind:.vector,parentID:mouth.id,order:3,art:art)
        let half = Layer(name:"半开",kind:.vector,parentID:mouth.id,order:4,art:art)
        let open = Layer(name:"张嘴",kind:.vector,parentID:mouth.id,order:5,art:art)
        mouth.childIDs = [shut.id,half.id,open.id]; root.childIDs = [scarf.id,mouth.id]
        p.layers = [root,scarf,mouth,shut,half,open]; p.bones = [arm]
        let donor = try p.makeRigReference(to:root.id), target = try p.makeRigReference(to:root.id)
        let observer = try p.makeRigReference(to:root.id)
        let a = p.liveRigReferences[0], b = p.liveRigReferences[1], c = p.liveRigReferences[2]
        let aMouth = a.layers[mouth.id]!, bMouth = b.layers[mouth.id]!, cMouth = c.layers[mouth.id]!
        let aScarf = a.layers[scarf.id]!, bScarf = b.layers[scarf.id]!, cScarf = c.layers[scarf.id]!
        for (f,cel) in [(0,shut.id),(10,half.id),(14,open.id),(21,shut.id),(22,half.id)] {
            try p.editRigReferenceDrawing(donor,sourceLayer:mouth.id,edit:.key(frame:f,sourceChild:cel))
        }
        // Simulate a key imported between whole frames, on the original
        // fractional project clock. Relocation must not round this switch.
        p.linkedScenes![0].rigDrawingChannels![0].keys[2].time = 14.5/clock.rate
        try p.refreshRigReferences()
        for (f,cel) in [(0,open.id),(36,shut.id),(50,half.id),(63,open.id),(90,half.id)] {
            try p.editRigReferenceDrawing(target,sourceLayer:mouth.id,edit:.key(frame:f,sourceChild:cel))
        }
        for (f,show) in [(7,false),(8,true)] {
            try p.editRigReferenceVisibility(donor,sourceLayer:scarf.id,edit:.key(frame:f,visible:show))
        }
        try p.editRigReferenceVisibility(target,sourceLayer:scarf.id,edit:.key(frame:80,visible:true))
        let zero = p.liveRigReferences[1].rigVisibilityChannelList[0].keys[0].id
        try p.editRigReferenceVisibility(target,sourceLayer:scarf.id,edit:.deleteKey(zero))
        try p.editRigReferenceLayerChannel(target,sourceLayer:scarf.id,channel:.opacity,edit:.key(frame:0,value:0.67))
        try LinkedScenes.place(a.id,at:0,x:14,y:6,scale:1,rotation:0,opacity:1,in:&p)
        try LinkedScenes.place(b.id,at:0,x:120,y:-8,scale:1,rotation:0,opacity:1,in:&p)
        for (wrapper,alias) in [(donor,"领舞"),(target,"替身"),(observer,"旁观")] {
            p.layers[p.layerIndex(wrapper)!].name = alias
        }
        let drawSpan = LinkedScenes.RigStepSpan(first:10,last:21,destination:51)!
        let visSpan = LinkedScenes.RigStepSpan(first:7,last:7,destination:55)!
        var nativeDraw = p, nativeVis = p
        try LinkedScenes.pasteRigStepSpan(from:donor,to:target,source:mouth.id,axis:.drawing,span:drawSpan,in:&nativeDraw)
        try LinkedScenes.pasteRigStepSpan(from:donor,to:target,source:scarf.id,axis:.visibility,span:visSpan,in:&nativeVis)
        let oldDraw = p.liveRigReferences[1].rigDrawingChannelList[0].keys
        let newDraw = nativeDraw.liveRigReferences[1].rigDrawingChannelList[0].keys
        let oldVis = p.liveRigReferences[1].rigVisibilityChannelList[0].keys
        let newVis = nativeVis.liveRigReferences[1].rigVisibilityChannelList[0].keys
        check(newDraw.count == 8 && newDraw.filter({$0.time < clock.seconds(51) || $0.time >= clock.seconds(63)}) == oldDraw &&
              abs(newDraw[4].time-55.5/clock.rate) < 1e-12 && newDraw[4].value == open.id,
              "exact untouched IDs, original UUID and relocated authored subframe")
        check(newVis.count == 4 && newVis.map(\.time) == [0,55,56,80].map(clock.seconds) &&
              newVis.map(\.value) == [true,false,true,true] && newVis.last == oldVis.last,
              "one frame only, synthesized left first-value seed and restoration")
        var terminal = p
        try LinkedScenes.pasteRigStepSpan(from:donor,to:target,source:scarf.id,axis:.visibility,
                                         span:.init(first:7,last:7,destination:119)!,in:&terminal)
        check(!Pose(project:terminal,time:clock.seconds(119)).isVisible(terminal.layer(bScarf)!) &&
              Pose(project:terminal,time:p.duration).isVisible(terminal.layer(bScarf)!),
              "next-frame boundary is restored even at the exact end of the timeline")
        let vm = AppModel(); vm.project = p
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:cfg)
        defer { session.invalidateAndCancel() }
        func provider(_ kind:CloudProvider, responses:Bool = false) {
            vm.cloudProvider = kind; vm.cloudBaseURL = "https://example.invalid/v1" + (responses ? "/responses" : "")
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                              model:vm.cloudModel,provider:kind,session:session)
        }
        provider(.openAI)
        do {
            _ = try vm.pasteRigStepSpan(from:donor,to:target,source:mouth.id,axis:.drawing,span:drawSpan,
                                       epoch:UUID(),revision:vm.revision)
            check(false,"stale native paste applied")
        } catch { check(vm.project == p && !vm.history.canUndo,"stale native confirmation refusal") }
        _ = try vm.pasteRigStepSpan(from:donor,to:target,source:mouth.id,axis:.drawing,span:drawSpan,
                                   epoch:vm.documentEpoch,revision:vm.revision)
        check(vm.project == nativeDraw && vm.history.canUndo,"native exact one-range replacement")
        vm.undo()
        check(vm.project == p && !vm.history.canUndo,"native range undo")
        let prefix = "粘贴实例阶跃 《领舞》 到《替身》 原层"
        let drawGoal = prefix + "《嘴形》 换画 第10帧至第21帧 放到第51帧 保留段外"
        let visGoal = prefix + "《围巾》 显隐 第7帧至第7帧 放到第55帧 保留段外"
        await vm.sendChat(drawGoal)
        guard let literal = vm.pendingStudioReview else { check(false,"literal drawing splice approval missing");return }
        check(vm.project == p && literal.proposed == nativeDraw,"literal proposes only reviewed native splice")
        vm.finishStudioReview(literal,apply:false)
        LiveRigCreationTransport.packets = []
        for request in [drawGoal.replacingOccurrences(of:"《替身》",with:"《旁观》"),
                        drawGoal.replacingOccurrences(of:"保留段外",with:""),
                        drawGoal.replacingOccurrences(of:"放到第51帧",with:"放到第115帧"),
                        visGoal.replacingOccurrences(of:"《围巾》",with:"《嘴形》")] {
            await vm.sendChat(request)
            check(vm.pendingStudioReview == nil && vm.project == p && !vm.history.canUndo &&
                  LiveRigCreationTransport.packets.isEmpty,"invalid, inherited or unsafe range refused without network")
        }
        let exact = ("inspect_rig_take",["donor":"领舞","recipient":"替身"] as [String:Any])
        let wrong = ("inspect_rig_take",["donor":"替身","recipient":"领舞"] as [String:Any])
        let generic = ("inspect_project",["kind":"scene","page":1] as [String:Any])
        let finish = ("finish_task",["outcome":"complete","note":"已验证显隐或换画"] as [String:Any])
        let stop = ("finish_task",["outcome":"blocked","note":"拒绝未经完整验证的接收范围"] as [String:Any])
        for i in 0..<3 {
            let draw = i != 1, span = draw ? drawSpan : visSpan
            provider(i == 1 ? .anthropic : .openAI,responses:i == 2)
            let goal = draw ? drawGoal : visGoal
            let fields:[String:Any] = ["preset":"link_live_rig","shape":"paste_step_span","target":"领舞","switchTo":"替身",
                                       "text":draw ? "嘴形":"围巾","hint":draw ? "drawing":"visibility",
                                       "from":span.first,"to":span.last,"value":span.destination]
            let script = try LiveRigCreationTransport.agentScript("link_live_rig",fields)
            let lead = Array(script.dropLast(2))
            if i == 0 {
                LiveRigCreationTransport.agentSteps = lead+[generic,finish,stop]
                await vm.sendChat("Agent："+goal)
                check(vm.pendingStudioReview == nil && vm.project == p,"same-pair witness required before native edit")
            }
            LiveRigCreationTransport.packets = []
            LiveRigCreationTransport.agentSteps = [exact]+lead+[generic,finish,wrong,finish,exact,finish]
            await vm.sendChat("Agent："+goal)
            let output = try LiveRigCreationTransport.lastResults()
            let verify = output.filter { $0["verified"] != nil }
            check(verify.count == 2 && verify.first?["verified"] as? Bool == false &&
                  verify.last?["verified"] as? Bool == true &&
                  verify.last?["resume_frame"] as? Int == span.resume &&
                  verify.last?["destination_keys"] as? Int == (draw ? 8:4) &&
                  output.filter({$0["ok"] as? Bool == false}).count == 3,
                  "only same exact pair and source range verify, not a scene read")
            guard let review = vm.pendingStudioReview else {
                check(false,"step span Agent review missing "+(vm.chatMessages.last?.text ?? "")); return
            }
            let native = draw ? nativeDraw : nativeVis
            check(review.proposed == native && vm.project == p && !vm.history.canUndo,"Agent staged exact review without early writes")
            vm.finishStudioReview(review,apply:true)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("steps-"+UUID().uuidString+".animuse-pack")
            defer { try? FileManager.default.removeItem(at:file) }
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            let saved = try ProjectPack.load(Data(contentsOf:file)).0
            check(saved == native && saved.liveRigReferences[0] == p.liveRigReferences[0] &&
                  saved.liveRigReferences[2] == p.liveRigReferences[2] && saved.layer(target) == p.layer(target) &&
                  saved.layer(mouth.id) == p.layer(mouth.id) && saved.layer(scarf.id) == p.layer(scarf.id) &&
                  saved.layer(bScarf)!.anim.opacity == p.layer(bScarf)!.anim.opacity,
                  "pack reopen preserves donor, observer, originals, wrapper and unrelated opacity")
            for j in 0...480 {
                let f = Double(j)/4, t = j%4 == 0 ? clock.seconds(j/4) : f/clock.rate
                let pose = Pose(project:saved,time:t)
                let oldCel = f < 36 ? open.id : f < 50 ? shut.id : f < 63 ? half.id : f < 90 ? open.id : half.id
                let pastedCel = f < 51 || f >= 63 ? oldCel : f < 55.5 ? half.id : f < 62 ? open.id : shut.id
                let donorCel = f < 10 ? shut.id : f < 14.5 ? half.id : f < 21 ? open.id : f < 22 ? shut.id : half.id
                check(pose.activeSwitchChild(saved.layer(bMouth)!)?.id == b.layers[draw ? pastedCel : oldCel] &&
                      pose.activeSwitchChild(saved.layer(aMouth)!)?.id == a.layers[donorCel] &&
                      pose.activeSwitchChild(saved.layer(cMouth)!)?.id == c.layers[shut.id] &&
                      pose.activeSwitchChild(saved.layer(mouth.id)!)?.id == shut.id,
                      "exact current and exterior drawing ID")
                check(pose.isVisible(saved.layer(bScarf)!) == (draw || f < 55 || f >= 56) &&
                      pose.isVisible(saved.layer(aScarf)!) == (f < 7 || f >= 8) &&
                      pose.isVisible(saved.layer(cScarf)!) && pose.isVisible(saved.layer(scarf.id)!),
                      "recipient blink one frame, donor/source/observer independent")
                check((pose.layerTransform[bScarf]?.apply(.zero).distance(to:Vec2(120,-8)) ?? .infinity) < 1e-7,
                      "skinned companion stays in its own stage placement")
            }
            vm.undo()
            check(vm.project == p && !vm.history.canUndo,"single undo restores pre-existing cuts")
        }
        var reorder = nativeDraw
        reorder.layers[reorder.layerIndex(mouth.id)!].childIDs = [open.id,shut.id,half.id]
        try reorder.refreshRigReferences(previous:nativeDraw)
        let pose = Pose(project:reorder,time:clock.seconds(56))
        check(pose.activeSwitchChild(reorder.layer(bMouth)!)?.id == b.layers[open.id],"source reorder keeps pasted drawing identity")
        if failures.count == beforeFailures {
            print("PASS step splice: "+String(total-begin)+" checks, 1443 native fractional-clock poses, exact outside and one-frame blink, three intercepted Agent protocols")
        }
    }

    /// A copied C1 segment must reproduce the donor curve on the real drawing
    /// through the source's easing *and* held intervals, not only at the keys.
    @MainActor static func liveRigPointSpanChat() async throws {
        let begin = total, beforeFailures = failures.count
        var p = Project(name:"同源飘带表演"); try p.setFrameRate(numerator:60_000,denominator:1001)
        let clock = p.frameClock; p.duration = clock.seconds(132)
        var root = Layer(name:"演员",kind:.group)
        let arm = Bone(name:"肩",head:.zero,length:20)
        let art = VectorArt(shapes:[.init(fillHex:"#E37C55",commands:[.move(.zero),
            .cubic(c1:.init(6,-3),c2:.init(19,8),to:.init(24,0)),.line(.init(24,10)),.line(.init(0,10)),.close])])
        var scarf = Layer(name:"围巾",kind:.vector,parentID:root.id,order:1,art:art,bounds:art.bounds,
                          boundBoneIDs:[arm.id],bindingMode:.rigid)
        let c1 = PointRef(shape:0,command:1,role:.controlOut), c2 = PointRef(shape:0,command:1,role:.controlIn)
        let sourceData:[(Int,Vec2,Easing)] = [(0,Vec2(6,-3),.easeInOut),(24,Vec2(15,-10),.segmentStep),
                                              (48,Vec2(10,2),.linear),(72,Vec2(11,4),.linear)]
        for (f,v,e) in sourceData { try scarf.keyPoint(c1,to:v,at:clock.seconds(f),easing:e) }
        root.childIDs = [scarf.id]; p.layers = [root,scarf]; p.bones = [arm]
        let donor = try p.makeRigReference(to:root.id), target = try p.makeRigReference(to:root.id)
        let observer = try p.makeRigReference(to:root.id)
        let a = p.liveRigReferences[0], b = p.liveRigReferences[1], c = p.liveRigReferences[2]
        let aScarf = a.layers[scarf.id]!, bScarf = b.layers[scarf.id]!, cScarf = c.layers[scarf.id]!, bArm = b.bones[arm.id]!
        for (f,v) in [(12,Vec2.zero),(20,Vec2(8,-4)),(36,Vec2(3,7)),(60,Vec2.zero)] {
            try p.editRigReferencePoint(donor,sourceLayer:scarf.id,edit:.key(point:c1,frame:f,delta:v))
        }
        p.linkedScenes![0].rigPointOverrides![0].keys![3].time = 36.5/clock.rate
        try p.refreshRigReferences()
        for (f,v) in [(0,Vec2(1,2)),(12,Vec2.zero),(30,Vec2(-6,4)),(60,Vec2.zero),
                      (72,Vec2(5,2)),(75,Vec2.zero),(123,Vec2.zero)] {
            try p.editRigReferencePoint(target,sourceLayer:scarf.id,edit:.key(point:c1,frame:f,delta:v))
        }
        try p.editRigReferencePoint(target,sourceLayer:scarf.id,edit:.offset(point:c2,delta:Vec2(2,-1)))
        try LinkedScenes.place(a.id,at:0,x:14,y:6,scale:1,rotation:0,opacity:1,in:&p)
        try LinkedScenes.place(b.id,at:0,x:120,y:-8,scale:1,rotation:0,opacity:1,in:&p)
        for (id,name) in [(donor,"领舞"),(target,"替身"),(observer,"旁观")] { p.layers[p.layerIndex(id)!].name = name }
        let span = LinkedScenes.RigScalarSpan(first:12,last:60,destination:12)!
        let shifted = LinkedScenes.RigScalarSpan(first:12,last:60,destination:75)!
        var native = p
        try LinkedScenes.pasteRigPointSpan(from:donor,to:target,source:scarf.id,point:c1,span:span,in:&native)
        let beforeKeys = p.liveRigReferences[1].rigPointOverrideList[0].keys!
        let oldExterior = beforeKeys.filter { $0.time <= clock.seconds(12) || $0.time >= clock.seconds(60) }
        let authored = native.liveRigReferences[1].rigPointOverrideList[0].keys!
        check(authored.count == 8 &&
              authored.filter { $0.time <= clock.seconds(12) || $0.time >= clock.seconds(60) } == oldExterior &&
              authored[3].time == 36.5/clock.rate &&
              native.liveRigReferences[1].rigPointOverrideList[1] == p.liveRigReferences[1].rigPointOverrideList[1],
              "both authored seams, all exterior IDs and the other handle preserved")
        var nonLinearMove = p
        do {
            try LinkedScenes.pasteRigPointSpan(from:donor,to:target,source:scarf.id,point:c1,span:shifted,in:&nonLinearMove)
            check(false,"nonlinear retime silently changed timing")
        } catch { check(nonLinearMove == p,"nonlinear retime rejected despite matching endpoints") }
        var staticSource = p
        staticSource.layers[staticSource.layerIndex(scarf.id)!].pointAnimation = nil
        try staticSource.refreshRigReferences(previous:p)
        try LinkedScenes.pasteRigPointSpan(from:donor,to:target,source:scarf.id,point:c1,span:shifted,in:&staticSource)

        func artAt(_ p:Project,_ id:UUID,_ time:Double) -> VectorArt { p.layer(id)!.vectorArt(at:time,samplingPaint:false)! }
        func position(_ art:VectorArt,_ node:PointRef) -> Vec2 { PointEditing.points(in:art).first { $0.ref == node }!.position }
        func cubicEase(_ u:Double) -> Double { u < 0.5 ? 4*u*u*u : 1-pow(-2*u+2,3)/2 }
        func originalC1(_ f:Double) -> Vec2 {
            if f < 24 { return Vec2(6,-3).lerp(Vec2(15,-10),cubicEase(f/24)) }
            if f < 48 { return Vec2(15,-10) }
            return Vec2(10,2).lerp(Vec2(11,4),min(1,(f-48)/24))
        }
        func donorOffset(_ f:Double,sourceTimed:Bool = true) -> Vec2 {
            let entries = [(12.0,Vec2.zero),(20.0,Vec2(8,-4)),(36.5,Vec2(3,7)),(60.0,Vec2.zero)]
            guard let next = entries.firstIndex(where:{ $0.0 > f }), next > 0 else { return .zero }
            let (leftTime,left) = entries[next-1], (rightTime,right) = entries[next]
            func line(_ t:Double) -> Vec2 { left.lerp(right,(t-leftTime)/(rightTime-leftTime)) }
            if !sourceTimed || f >= 48 { return line(f) }
            if f >= 24 { return line(max(leftTime,24)) }
            let rightBoundary = min(rightTime,24)
            let lo = cubicEase(leftTime/24), hi = cubicEase(rightBoundary/24)
            return left.lerp(line(rightBoundary),(cubicEase(f/24)-lo)/(hi-lo))
        }
        for q in 0...192 {
            let f = Double(q)/4, time = q%4 == 0 ? clock.seconds(75+q/4) : (75+f)/clock.rate
            let expected = Vec2(6,-3)+donorOffset(12+f,sourceTimed:false)
            check(position(artAt(staticSource,bScarf,time),c1).distance(to:expected) < 1e-7,
                  "independent linear relocated subframe sample")
        }
        let vm = AppModel(); vm.project = p
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:cfg)
        defer { session.invalidateAndCancel() }
        func provider(_ kind:CloudProvider,responses:Bool = false) {
            vm.cloudProvider = kind; vm.cloudBaseURL = "https://example.invalid/v1" + (responses ? "/responses" : "")
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                              model:vm.cloudModel,provider:kind,session:session)
        }
        provider(.openAI)
        do {
            _ = try vm.pasteRigPointSpan(from:donor,to:target,source:scarf.id,point:c1,span:span,
                                        epoch:vm.documentEpoch,revision:vm.revision+1)
            check(false,"stale native point splice applied")
        } catch { check(vm.project == p && !vm.history.canUndo,"stale native confirmation is atomic") }
        _ = try vm.pasteRigPointSpan(from:donor,to:target,source:scarf.id,point:c1,span:span,
                                    epoch:vm.documentEpoch,revision:vm.revision)
        check(vm.project == native && vm.history.canUndo,"native controller matches independently prepared span")
        vm.undo()
        check(vm.project == p && !vm.history.canUndo,"native undo")
        let goal = "粘贴实例节点段 《领舞》 到《替身》 原层《围巾》 形状0 出柄1 第12帧至第60帧 放到第12帧 对齐端点"
        LiveRigCreationTransport.packets = []
        for bad in [goal.replacingOccurrences(of:"《替身》",with:"《旁观》"),
                    goal.replacingOccurrences(of:"放到第12帧",with:"放到第75帧"),
                    goal.replacingOccurrences(of:"第60帧",with:"第59帧"),
                    goal.replacingOccurrences(of:"出柄1",with:"入柄1"),
                    goal.replacingOccurrences(of:"对齐端点",with:"")] {
            await vm.sendChat(bad)
            check(vm.pendingStudioReview == nil && vm.project == p && LiveRigCreationTransport.packets.isEmpty,
                  "invalid/mismatched endpoints and unauthorized handles declined offline")
        }
        await vm.sendChat(goal)
        guard let literal = vm.pendingStudioReview else { check(false,"point span local preview missing");return }
        check(literal.proposed == native && vm.project == p,"exact local draft")
        vm.finishStudioReview(literal,apply:false)
        let exact = ("inspect_rig_take",["donor":"领舞","recipient":"替身"] as [String:Any])
        let wrong = ("inspect_rig_take",["donor":"替身","recipient":"领舞"] as [String:Any])
        let generic = ("inspect_project",["kind":"scene","page":1] as [String:Any])
        let finish = ("finish_task",["outcome":"complete","note":"已验证节点片段"] as [String:Any])
        let fields:[String:Any] = ["preset":"link_live_rig","shape":"paste_point_span","target":"领舞","switchTo":"替身",
                                   "text":"围巾","hint":"0:1:controlOut","from":12,"to":60,"value":12]
        let lead = Array(try LiveRigCreationTransport.agentScript("link_live_rig",fields).dropLast(2))
        for i in 0..<3 {
            provider(i == 1 ? .anthropic : .openAI,responses:i == 2)
            LiveRigCreationTransport.packets = []
            LiveRigCreationTransport.agentSteps = [exact]+lead+[generic,finish,wrong,finish,exact,finish]
            await vm.sendChat("Agent："+goal)
            let result = try LiveRigCreationTransport.lastResults()
            let read = result.filter { $0["verified"] != nil }
            check(read.count == 2 && read.first?["verified"] as? Bool == false && read.last?["verified"] as? Bool == true &&
                  read.last?["point_role"] as? String == "controlOut" && read.last?["destination_keys"] as? Int == 8 &&
                  result.filter({$0["ok"] as? Bool == false}).count == 3,"exact selected point and pair required")
            guard let review = vm.pendingStudioReview else { check(false,"point span Agent preview missing "+(vm.chatMessages.last?.text ?? ""));return }
            check(review.proposed == native && vm.project == p && !vm.history.canUndo,"Agent review is not a commit")
            vm.finishStudioReview(review,apply:true)
            let path = FileManager.default.temporaryDirectory.appendingPathComponent("point-paste-"+UUID().uuidString+".animuse-pack")
            defer { try? FileManager.default.removeItem(at:path) }
            try ProjectPack.save(vm.project,audioURL:nil,to:path)
            let saved = try ProjectPack.load(Data(contentsOf:path)).0
            check(saved == native && saved.layer(scarf.id) == p.layer(scarf.id) && saved.layer(aScarf) == p.layer(aScarf) &&
                  saved.layer(cScarf) == p.layer(cScarf) && saved.layer(target) == p.layer(target),"reopen preserves original, donor, sibling, wrapper")
            var peak = 0.0
            for q in 0...516 {
                let f = Double(q)/4, t = q%4 == 0 ? clock.seconds(q/4) : f/clock.rate
                let current = artAt(saved,bScarf,t), before = artAt(p,bScarf,t)
                let expected = (12...60).contains(f) ? originalC1(f)+donorOffset(f) : position(before,c1)
                let pose = Pose(project:saved,time:t)
                let matrix = pose.layerTransform[bScarf]! * pose.skinMatrix(forBone:bArm)
                let actual = matrix.apply(position(current,c1)), world = expected+Vec2(120,-8)
                peak = max(peak,actual.distance(to:world))
                check(actual.distance(to:world) < 1e-7 &&
                      position(current,c2).distance(to:position(before,c2)) < 1e-7,"native curve phase and unchanged adjacent C2")
            }
            print("Rig point span max analytic world error "+String(peak))
            vm.undo(); check(vm.project == p && !vm.history.canUndo,"one undo restores native point row")
        }
        if failures.count == beforeFailures {
            print("PASS point splice: "+String(total-begin)+" checks, 1551 world C1/C2 samples, 193 shifted linear samples, three intercepted Agent protocols")
        }
    }

    /// Native Curver shape clock, source-axis clock, signed dial, and bound
    /// control are independent signals. Sample their measured world knots.
    @MainActor static func liveRigCurverChat() async throws {
        let begin = total, failuresBefore = failures.count
        var base = Project(name:"弯曲角色引用"); try base.setFrameRate(numerator:60_000,denominator:1001)
        let clock = base.frameClock; base.duration = clock.seconds(96)
        let start = Vec2(0,0), end = Vec2(100,0)
        let rootLabel = "弯曲骨架"
        var root = Layer(name:rootLabel,kind:.group)
        var pin = Bone(name:"夹点",head:Vec2(50,0),length:15)
        var dial = Bone(name:"拨杆",head:Vec2(5,0),length:15)
        pin.anim.y.setKey(time:0,value:0,easing:.linear)
        pin.anim.y.setKey(time:clock.seconds(48),value:10,easing:.linear)
        dial.anim.rotation.setKey(time:0,value:-30,easing:.linear)
        dial.anim.rotation.setKey(time:clock.seconds(48),value:30,easing:.linear)
        let art = VectorArt(shapes:[.init(fillHex:"#DB9B49",commands:Shapes.rect(.init(minX:0,minY:-4,maxX:100,maxY:4)))])
        let scarf = Layer(name:"衣带",kind:.vector,parentID:root.id,order:1,art:art,bounds:art.bounds)
        root.childIDs = [scarf.id]; base.layers = [root,scarf]; base.bones = [pin,dial]
        func setShape(_ p:inout Project,_ frame:Int,_ height:Double,_ ease:Easing,_ hold:Bool) throws {
            try p.setCurver(layerID:scarf.id,index:0,start:start,end:end,controls:[start,Vec2(50,height),end],
                            widths:[1,1.1,1],compress:true,time:clock.seconds(frame),easing:ease,hold:hold,
                            bones:[nil,pin.id,nil],radius:40)
        }
        try setShape(&base,0,8,.easeIn,false)
        try setShape(&base,24,20,.linear,true)
        try setShape(&base,48,12,.linear,false)
        try base.editCurverAxis(layerID:scarf.id,index:0,time:0,points:[start,Vec2(50,-6),end],
                                tensions:[1,1.1,1],easing:.easeOut)
        try base.editCurverAxis(layerID:scarf.id,index:0,time:clock.seconds(48),points:[start,Vec2(50,5),end],
                                tensions:[1,1.25,1])
        for (angle,offset,factor) in [(-60.0,-8.0,0.8),(60.0,12.0,1.4)] {
            try base.editCurverDial(layerID:scarf.id,index:0,driver:dial.id,angle:angle,
                                    offsets:[.zero,Vec2(0,offset),.zero],factors:[1,factor,1])
        }
        var shared = base
        var sharedSource = shared.layer(scarf.id)!
        sharedSource.curvers![0].sharedID = UUID()
        shared.layers[shared.layerIndex(scarf.id)!] = sharedSource
        var other = Layer(name:"第二衣带",kind:.vector,parentID:root.id,order:2,art:art,bounds:art.bounds)
        other.curvers = sharedSource.curvers; shared.layers.append(other)
        shared.layers[shared.layerIndex(root.id)!].childIDs.append(other.id)
        try ProjectFile.validate(shared)
        let unchangedShared = shared
        do {
            _ = try shared.makeRigReference(to:root.id)
            check(false,"editable shared Curver was silently flattened")
        } catch { check(shared == unchangedShared,"shared Curver remains outside scope") }
        let existing = try base.makeRigReference(to:root.id)
        let a = base.liveRigReferences[0]
        try LinkedScenes.place(a.id,at:0,x:-35,y:12,scale:1,rotation:0,opacity:1,in:&base)
        base.layers[base.layerIndex(existing)!].name = "旧镜"
        check(LinkedScenes.liveCurverWitness(a,in:base)?.axisKeys == 2,"native live scope sees independent authored Curver clocks")
        let vm = AppModel(); vm.project = base
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:cfg)
        defer { session.invalidateAndCancel() }
        func provider(_ kind:CloudProvider,responses:Bool = false) {
            vm.cloudProvider = kind; vm.cloudBaseURL = "https://example.invalid/v1" + (responses ? "/responses" : "")
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                              model:vm.cloudModel,provider:kind,session:session)
        }
        let cmd = "新建实时角色引用 《弯曲骨架》 命名《新镜》 0秒 位移120,5 缩放1 旋转0 不透明度1"
        provider(.openAI)
        LiveRigCreationTransport.packets = []
        await vm.sendChat(cmd)
        guard let literal = vm.pendingStudioReview else { check(false,"offline Curver rig creation missing");return }
        check(vm.project == base && LiveRigCreationTransport.packets.isEmpty &&
              LinkedScenes.liveCurverWitness(literal.proposed.liveRigReferences.last!,in:literal.proposed)?.dials == 1,
              "offline draft contains real mapped Curver, not an empty clone")
        vm.finishStudioReview(literal,apply:false)
        let exact = ("inspect_rig_curvers",["source":rootLabel] as [String:Any])
        let wrong = ("inspect_rig_curvers",["source":"旧镜"] as [String:Any])
        let generic = ("inspect_project",["kind":"scene","page":1] as [String:Any])
        let finish = ("finish_task",["outcome":"complete","note":"已验证弯曲引用"] as [String:Any])
        let fields:[String:Any] = ["preset":"link_live_rig","target":rootLabel,"text":"新镜","shape":"place",
                                   "from":0,"x":120,"y":5,"scaleX":1,"rotate":0,"opacity":1]
        let lead = Array(try LiveRigCreationTransport.agentScript("link_live_rig",fields).dropLast(2))
        for i in 0..<3 {
            provider(i == 1 ? .anthropic : .openAI,responses:i == 2)
            LiveRigCreationTransport.packets = []
            LiveRigCreationTransport.agentSteps = lead+[generic,finish,wrong,finish,exact,finish]
            await vm.sendChat("Agent："+cmd)
            let trace = try LiveRigCreationTransport.lastResults()
            guard let review = vm.pendingStudioReview else { check(false,"Curver Agent review missing "+(vm.chatMessages.last?.text ?? ""));return }
            check(trace.filter({$0["ok"] as? Bool == false}).count == 3 &&
                  trace.last?["verified"] as? Bool == true && trace.last?["curves"] as? Int == 1 &&
                  trace.last?["motion_keys"] as? Int == 3 && trace.last?["axis_keys"] as? Int == 2 &&
                  trace.last?["bone_slots"] as? Int == 1 && trace.last?["signed_dials"] as? Int == 1 && vm.project == base,
                  "wrong alias and scene summary can't attest exact copied Curver ownership")
            vm.finishStudioReview(review,apply:true)
            let b = vm.project.liveRigReferences.last!, bScarf = b.layers[scarf.id]!, aScarf = a.layers[scarf.id]!
            let bCurve = vm.project.layer(bScarf)!.curvers!.first!
            check(bCurve.bones == [nil,b.bones[pin.id],nil] && bCurve.dials?.first?.driver == b.bones[dial.id] &&
                  vm.project.layer(aScarf)!.curvers!.first!.dials?.first?.driver == a.bones[dial.id],
                  "all control and dial IDs owned by the right copy")
            var rejected = vm.project
            do {
                try rejected.editCurverAxis(layerID:bScarf,index:0,time:0,points:[start,Vec2(50,9),end],tensions:[1,1,1])
                check(false,"raw child Curver edit slipped past reference ownership")
            } catch { check(rejected == vm.project,"raw Curver edit stayed atomic") }
            await vm.sendChat("角色引用骨骼键 《新镜》 原骨《拨杆》 第0帧 旋转 -60")
            guard let edit = vm.pendingStudioReview else { check(false,"offline private Curver driver key missing");return }
            vm.finishStudioReview(edit,apply:true)
            let beforeSource = vm.project
            var refreshed = beforeSource
            try setShape(&refreshed,48,22,.linear,false)
            refreshed = try refreshed.reconcilingLiveRigEdit(from:beforeSource)
            let deliver = FileManager.default.temporaryDirectory.appendingPathComponent("curver-rig-"+UUID().uuidString+".animuse-pack")
            defer { try? FileManager.default.removeItem(at:deliver) }
            try ProjectPack.save(refreshed,audioURL:nil,to:deliver)
            let reopened = try ProjectPack.load(Data(contentsOf:deliver)).0
            check(reopened == refreshed && reopened.liveRigReferences.last?.rigBoneChannelList.count == 1 &&
                  LinkedScenes.liveCurverWitness(reopened.liveRigReferences.last!,in:reopened)?.axisKeys == 2,
                  "source refresh keeps private signed dial through pack reopen")
            var peak = 0.0
            for q in 0...208 {
                let f = Double(q)/4, t = q%4 == 0 ? clock.seconds(q/4) : f/clock.rate
                let shapeY = f < 24 ? 8+12*pow(f/24,3) : f < 48 ? 20 : 22
                let u = min(1,f/48), sourceAxis = -6+11*(1-pow(1-u,3))
                let angle = -30+60*u, signed = angle < 0 ? 8*angle/60 : 12*angle/60
                let expected = [Vec2(50,shapeY+signed+10*u), Vec2(15,12+shapeY+signed+10*u),
                                Vec2(170,5+shapeY-8+10*u)]
                let pose = Pose(project:reopened,time:t)
                for (j,id) in [scarf.id,aScarf,bScarf].enumerated() {
                    let field = try CurverField(layer:reopened.layer(id)!,pose:pose)
                    guard let spline = field.splines.first, spline.path.count > 32, spline.bindPath.count > 32
                    else { check(false,"missing actual deformed Curver field");continue }
                    let xy = pose.layerTransform[id]!.apply(spline.path[32])
                    peak = max(peak,xy.distance(to:expected[j]))
                    check(xy.distance(to:expected[j]) < 1e-7 && abs(spline.bindPath[32].y-sourceAxis) < 1e-7,
                          "real Curver knot combines authored hold, animated axis, mapped bone and signed dial")
                }
            }
            // Confirm that the vector delivery path consumes the physical field.
            let time = clock.seconds(48), pose = Pose(project:reopened,time:time)
            let layer = reopened.layer(bScarf)!
            let vector = try VectorPointPose(layer:layer,pose:pose)!.renderedArt(layer:layer,pose:pose)
            check(vector.shapes[0].commands.count > art.shapes[0].commands.count && vector != art,
                  "tessellated native vector delivery really deforms geometry")
            print("Live Curver max analytic world error "+String(peak))
            vm.undo(); vm.undo()
            check(vm.project == base && !vm.history.canUndo,"undo local driver change and reviewed rig creation")
        }
        if failures.count == failuresBefore {
            print("PASS live Curver: "+String(total-begin)+" checks, 1881 native deformed-world knot samples, three intercepted Agent wires")
        }
    }

    /// Two unrelated originals: same unique names and bind hierarchy, but
    /// different bone lengths, rest angles and private starting poses.
    @MainActor static func liveRigRelativeSpanChat() async throws {
        var p = Project(name:"两位舞者共用同一段抬臂"); p.duration = 4
        try p.setFrameRate(numerator:30_000,denominator:1001)
        let clock = p.frameClock
        let aParent = Bone(name:"上臂",length:40), bParent = Bone(name:"上臂",length:30)
        let aArm = Bone(name:"前臂",parentID:aParent.id,head:Vec2(40,0),length:24)
        let bArm = Bone(name:"前臂",parentID:bParent.id,head:Vec2(30,0),length:18,restAngle:11)
        p.bones = [aParent,aArm,bParent,bArm]
        var roots = [UUID]()
        for (i,arm) in [aArm,bArm].enumerated() {
            var root = Layer(name:"角色"+String(i),kind:.group,order:2*i)
            let art = VectorArt(shapes:[VectorShape(fillHex:"#307ADF",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:32,maxY:8)))])
            let hand = Layer(name:"画稿"+String(i),kind:.vector,parentID:root.id,order:2*i+1,art:art,
                             bounds:art.bounds,boundBoneIDs:[arm.id],bindingMode:.rigid)
            root.childIDs = [hand.id]; p.layers += [root,hand]; roots.append(root.id)
        }
        let donor = try p.makeRigReference(to:roots[0]), target = try p.makeRigReference(to:roots[1])
        let a = p.liveRigReferences[0], b = p.liveRigReferences[1]
        check(LinkedScenes.relativeRigDestination(from:a,to:b,source:p.layer(roots[0])!.childIDs[0],
                                                 axis:.layer(.x),in:p) == nil,"even matching FK topology cannot authorize layer transfer")
        let arm = b.bones[bArm.id]!, original = a.bones[aArm.id]!
        let lead:[(Int,Double,Easing)] = [(0,-7,.linear),(8,10,.easeIn),(14,50,.segmentStep),(22,-5,.linear),(28,20,.linear)]
        let tail:[(Int,Double,Easing)] = [(0,20,.easeOut),(36,-20,.linear),(44,12,.linear),(56,-10,.easeOut),(90,5,.linear)]
        for (id,source,rows) in [(donor,aArm.id,lead),(target,bArm.id,tail)] {
            for (f,v,e) in rows {
                try p.editRigReferenceChannel(id,sourceBone:source,channel:.rotation,edit:.key(frame:f,value:v,outgoing:e))
            }
        }
        try p.editRigReferenceChannel(target,sourceBone:bArm.id,channel:.y,edit:.key(frame:0,value:7))
        p.linkedScenes![0].rigBoneChannels![0].track.keys[2].time = 14.5/clock.rate
        p.linkedScenes![0].rigBoneChannels![0].track.keys[2].editorialLabel = .turquoise
        try p.refreshRigReferences()
        p.layers[p.layerIndex(donor)!].name = "领舞"; p.layers[p.layerIndex(target)!].name = "搭档"
        let span = LinkedScenes.RigScalarSpan(first:8,last:28,destination:36)!
        func paste(_ project:inout Project, relative:Bool = true, keep:Bool = true) throws {
            try LinkedScenes.transferRigScalarSpan(from:donor,to:target,source:aArm.id,axis:.bone(.rotation),
                                                   span:span,preserveOutside:keep,relative:relative,in:&project)
        }
        var expected = p
        try paste(&expected)
        let old = p.bone(arm)!.anim.rotation.keys, keys = expected.bone(arm)!.anim.rotation.keys
        check(keys.map(\.value) == [20,-20,20,-35,-10,5] && keys[0] == old[0] && keys[1].id == old[1].id &&
              keys[4] == old[3] && keys[5] == old[4] && keys[2].editorialLabel == .turquoise &&
              abs(keys[2].time-42.5/clock.rate) < 1e-12,"relative keys, subframe and both neighboring curves")
        check(expected.liveRigReferences[1].rigBoneChannelList.first?.source == bArm.id &&
              expected.bone(arm)?.anim.y == p.bone(arm)?.anim.y && expected.bone(original) == p.bone(original) &&
              expected.bone(aArm.id) == p.bone(aArm.id) && expected.bone(bArm.id) == p.bone(bArm.id),
              "bind to recipient source, never donor UUID or original bones")
        for index in 0..<9 {
            var bad = p
            switch index {
            case 0: bad.bones[bad.boneIndex(bParent.id)!].name = "另一骨"
            case 1: bad.bones[bad.boneIndex(bParent.id)!].name = "前臂"
            case 2: bad.bones[bad.boneIndex(bArm.id)!].parentID = nil
            case 3: bad.bones[bad.boneIndex(bArm.id)!].isIKTarget = true
            case 4: try bad.editRigReferenceChannel(target,sourceBone:bArm.id,channel:.rotation,edit:.key(frame:56,value:-9))
            case 5:
                try bad.editRigReferenceChannel(target,sourceBone:bArm.id,channel:.rotation,edit:.key(frame:36,value:150))
                try bad.editRigReferenceChannel(target,sourceBone:bArm.id,channel:.rotation,edit:.key(frame:56,value:160))
            case 6: bad = expected
            default: break
            }
            let prior = bad
            do { try paste(&bad,relative:index != 7,keep:index != 8); check(false,"unsafe or duplicate cross-rig paste") }
            catch { check(bad == prior,"failed transfer is atomic") }
        }
        // The old same-source requirement must survive on both legacy modes.
        var copy = p
        do { try paste(&copy,relative:false,keep:false); check(false,"whole-axis retarget not authorized") }
        catch { check(copy == p,"protected whole-axis mode") }
        let third = try copy.makeRigReference(to:roots[0])
        try copy.editRigReferenceChannel(third,sourceBone:aArm.id,channel:.rotation,edit:.key(frame:36,value:4))
        try copy.editRigReferenceChannel(third,sourceBone:aArm.id,channel:.rotation,edit:.key(frame:56,value:14))
        try LinkedScenes.transferRigScalarSpan(from:donor,to:third,source:aArm.id,axis:.bone(.rotation),
                                               span:span,preserveOutside:true,relative:true,in:&copy)
        let own = copy.liveRigReferences[2].bones[aArm.id]!
        check(copy.bone(own)?.anim.rotation.keys.map(\.value) == [0,4,44,-11,14],"same-source shifted baseline")
        let goal = "相对粘贴实例轴段 《领舞》 到《搭档》 原骨《前臂》 旋转 第8帧至第28帧 放到第36帧 保留段外"
        check(StudioToolFinder.matches("相对粘贴实例轴段").contains { $0.id == "link_live_rig" } &&
              StudioSuite.requiredNumbersByShape("link_live_rig")?["paste_relative_span"] == ["from","to","value"] &&
              StudioWorkspace.literalRigPlan(goal)?.actions.first?.shape == "paste_relative_span",
              "exact relative command and discovery")
        for malformed in [goal+"；全部替换",goal.replacingOccurrences(of:"旋转",with:"不透明度"),
                          goal.replacingOccurrences(of:"原骨",with:"副本"),goal.replacingOccurrences(of:"保留段外",with:"替换此轴")] {
            check(StudioWorkspace.literalRigPlan(malformed) == nil,"reject unsupported relative command")
        }

        let vm = AppModel(); vm.project = p
        try vm.copyRigScalarSpan(from:donor,to:target,source:aArm.id,axis:.bone(.rotation),span:span,
                                 preserveOutside:true,relative:true,epoch:vm.documentEpoch,revision:vm.revision)
        check(vm.project == expected,"sheet uses the same destination mapping")
        vm.undo(); check(vm.project == p && !vm.history.canUndo,"relative native undo")
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:cfg)
        defer { session.invalidateAndCancel() }
        LiveRigCreationTransport.packets = []
        await vm.sendChat(goal)
        guard let plain = vm.pendingStudioReview else { check(false,"literal review absent"); return }
        check(plain.proposed == expected && vm.project == p && LiveRigCreationTransport.packets.isEmpty,
              "plain exact command stays local")
        vm.finishStudioReview(plain,apply:false)
        let read = ("inspect_rig_take",["donor":"领舞","recipient":"搭档"] as [String:Any])
        let done = ("finish_task",["outcome":"complete","note":"已回读接收骨"] as [String:Any])
        let stop = ("finish_task",["outcome":"blocked","note":"尚未验证"] as [String:Any])
        let fields:[String:Any] = ["preset":"link_live_rig","shape":"paste_relative_span","target":"领舞",
                                   "switchTo":"搭档","text":"前臂","hint":"bone.rotation","from":8,"to":28,"value":36]
        let steps = Array(try LiveRigCreationTransport.agentScript("link_live_rig",fields).dropLast(2))
        for i in 0..<3 {
            vm.cloudProvider = i == 1 ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(i == 2 ? "/responses":"")
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                              model:vm.cloudModel,provider:vm.cloudProvider,session:session)
            if i == 0 {
                LiveRigCreationTransport.agentSteps = steps+[read,done,stop]
                await vm.sendChat("Agent："+goal)
                check(vm.pendingStudioReview == nil && vm.project == p,"no relative edit without first read")
                LiveRigCreationTransport.agentSteps = [read]+steps+[done,stop]
                await vm.sendChat("Agent："+goal)
                check(vm.pendingStudioReview == nil && vm.project == p,"cannot finish on stale read")
            }
            LiveRigCreationTransport.packets = []
            LiveRigCreationTransport.agentSteps = [read]+steps+[read,done]
            await vm.sendChat("Agent："+goal)
            let reads = try LiveRigCreationTransport.lastResults().filter { $0["verified"] != nil }
            guard let review = vm.pendingStudioReview else { check(false,"missing relative review"); return }
            check(reads.count == 2 && reads.first?["verified"] as? Bool == false &&
                  reads.last?["verified"] as? Bool == true && reads.last?["cross_rig"] as? Bool == true &&
                  reads.last?["deltas_verified"] as? Bool == true && reads.last?["outside_unchanged"] as? Bool == true &&
                  reads.last?["materialized_tracks_match"] as? Bool == true,"both rig addresses and deltas verified")
            check(vm.project == p && review.proposed == expected &&
                  abs(review.initialTime-clock.seconds(46)) < 1e-12,"await approval on shifted interior frame")
            vm.finishStudioReview(review,apply:i != 0)
            if i == 0 { check(vm.project == p && !vm.history.canUndo,"cancel never writes pose"); continue }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("relative-"+UUID().uuidString+".animuse-pack")
            defer { try? FileManager.default.removeItem(at:url) }
            try ProjectPack.save(vm.project,audioURL:nil,to:url)
            let scene = try ProjectPack.load(Data(contentsOf:url)).0
            check(scene == expected,"all IDs, wrappers and outside curves survive reopen")
            for quarter in 0...400 {
                let f = Double(quarter)/4
                let t = quarter%4 == 0 ? clock.seconds(quarter/4) : f/clock.rate
                let pose = Pose(project:scene,time:t)
                if f <= 36 || f >= 56 {
                    check(pose.boneWorld[arm] == Pose(project:p,time:t).boneWorld[arm],"outside segment unchanged")
                } else {
                    let angle:Double
                    if f < 42.5 { angle = -20 + 40*pow((f-36)/6.5,3) }
                    else if f < 50 { angle = 20 }
                    else { angle = -35 + 25*(f-50)/6 }
                    check(abs((pose.dialRotations[arm] ?? -1000)-angle) < 1e-7,
                          "recipient evaluated local angle, not donor values or baked sample")
                }
            }
            vm.undo(); check(vm.project == p && !vm.history.canUndo,"relative single undo")
        }
        try await liveRigPairedChat(p,donor:donor,target:target,from:aArm.id,to:bArm.id)
    }

    @MainActor private static func liveRigPairedChat(_ source:Project,donor:UUID,target:UUID,from:UUID,to:UUID) async throws {
        var p = source
        let arm = p.liveRigReferences[1].bones[to]!, clock = p.frameClock
        let span = LinkedScenes.RigScalarSpan(first:8,last:28,destination:36)!
        // Distinct timing on the two axes. A pair is not a uniform scaling
        // track and neither axis may be resampled at the other's keys.
        let channels:[(BoneProperty,Int,[Double],[Double])] = [
            (.x,14,[20,-10,10],[-100,-110]), (.y,20,[-2,6,2],[30,34]),
            (.scaleX,14,[1,1.5,1.25],[0.5,0.625]), (.scaleY,20,[1.25,0.625,1.25],[1.5,1.5])
        ]
        for (channel,mid,values,edges) in channels {
            for (f,v) in zip([8,mid,28],values) {
                try p.editRigReferenceChannel(donor,sourceBone:from,channel:channel,
                                              edit:.key(frame:f,value:v,outgoing:f == 8 ? .easeIn : .linear))
            }
            for (f,v) in zip([36,56],edges) {
                try p.editRigReferenceChannel(target,sourceBone:to,channel:channel,
                                              edit:.key(frame:f,value:v,outgoing:.easeOut))
            }
        }
        func transfer(_ p:inout Project, _ channel:BoneProperty, paired:Bool = true) throws {
            try LinkedScenes.transferRigScalarSpan(from:donor,to:target,source:from,axis:.bone(channel),span:span,
                                                   preserveOutside:true,relative:true,paired:paired,in:&p)
        }
        var scale = p, move = p, one = p
        try transfer(&scale,.scaleX)
        try transfer(&move,.x)
        try transfer(&one,.scaleY,paired:false)
        check(scale.bone(arm)!.anim.scaleX.keys.map(\.value) == [1,0.5,0.75,0.625] &&
              scale.bone(arm)!.anim.scaleY.keys.map(\.value) == [1,1.5,0.75,1.5] &&
              scale.bone(arm)!.anim.y == p.bone(arm)!.anim.y,"scale uses ratios on both axes")
        check(move.bone(arm)!.anim.x.keys.map(\.value) == [0,-100,-130,-110] &&
              move.bone(arm)!.anim.y.keys.map(\.value) == [7,30,38,34] &&
              move.bone(arm)!.anim.rotation == p.bone(arm)!.anim.rotation,"XY preserves distinct baselines")
        check(one.bone(arm)!.anim.scaleY == scale.bone(arm)!.anim.scaleY &&
              one.bone(arm)!.anim.scaleX == p.bone(arm)!.anim.scaleX,"no implicit second axis")
        for i in 0...5 {
            var bad = p
            switch i {
            case 0: try bad.editRigReferenceChannel(target,sourceBone:to,channel:.scaleY,edit:.followSource)
            case 1: try bad.editRigReferenceChannel(target,sourceBone:to,channel:.scaleY,edit:.key(frame:56,value:1.51))
            case 2: try bad.editRigReferenceChannel(donor,sourceBone:from,channel:.scaleY,edit:.key(frame:20,value:3))
            case 3: try bad.editRigReferenceChannel(target,sourceBone:to,channel:.y,edit:.key(frame:56,value:35))
            default: break
            }
            let prior = bad
            let axis:BoneProperty = i == 3 ? .x : (i == 4 ? .rotation : (i == 5 ? .scaleY : .scaleX))
            do { try transfer(&bad,axis); check(false,"reject invalid pair, missing Y seams and ratio overflow") }
            catch { check(bad == prior,"cannot leave behind an X-only edit") }
        }

        let vm = AppModel(); vm.project = p
        try vm.copyRigScalarSpan(from:donor,to:target,source:from,axis:.bone(.scaleX),span:span,
                                 preserveOutside:true,relative:true,paired:true,epoch:vm.documentEpoch,revision:vm.revision)
        check(vm.project == scale,"sheet transfers both tracks in one review")
        vm.undo(); check(vm.project == p && !vm.history.canUndo,"native single undo for both channels")
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:cfg)
        defer { session.invalidateAndCancel() }
        let read = ("inspect_rig_take",["donor":"领舞","recipient":"搭档"] as [String:Any])
        let done = ("finish_task",["outcome":"complete","note":"已核验两轴"] as [String:Any])
        let stop = ("finish_task",["outcome":"blocked","note":"轴不一致"] as [String:Any])
        for (label,hint,expected) in [("双轴缩放","bone.scaleXY",scale),("双轴位移","bone.xy",move)] {
            let isScale = hint == "bone.scaleXY"
            let goal = "相对粘贴实例轴段 《领舞》 到《搭档》 原骨《前臂》 " + label + " 第8帧至第28帧 放到第36帧 保留段外"
            check(StudioWorkspace.literalRigPlan(goal)?.actions.first?.hint == hint &&
                  StudioWorkspace.literalRigPlan(goal.replacingOccurrences(of:"原骨",with:"副本")) == nil &&
                  StudioWorkspace.literalRigPlan(goal.replacingOccurrences(of:"相对粘贴",with:"粘贴")) == nil,
                  "pair requires original subject and explicit relative scope")
            var fields:[String:Any] = ["preset":"link_live_rig","shape":"paste_relative_span","target":"领舞",
                                     "switchTo":"搭档","text":"前臂","hint":hint,"from":8,"to":28,"value":36]
            let steps = Array(try LiveRigCreationTransport.agentScript("link_live_rig",fields).dropLast(2))
            for i in 0..<3 {
                vm.cloudProvider = i == 1 ? .anthropic : .openAI
                vm.cloudBaseURL = "https://example.invalid/v1"+(i == 2 ? "/responses":"")
                vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                                  model:vm.cloudModel,provider:vm.cloudProvider,session:session)
                if i == 0 {
                    fields["hint"] = isScale ? "bone.scaleX" : "bone.x"
                    let swapped = Array(try LiveRigCreationTransport.agentScript("link_live_rig",fields).dropLast(2))
                    LiveRigCreationTransport.agentSteps = [read]+swapped+[read,done,stop]
                    await vm.sendChat("Agent："+goal)
                    check(vm.pendingStudioReview == nil && vm.project == p,"model cannot substitute a single axis")
                }
                LiveRigCreationTransport.packets = []
                LiveRigCreationTransport.agentSteps = [read]+steps+[read,done]
                await vm.sendChat("Agent："+goal)
                let receipt = try LiveRigCreationTransport.lastResults().last { $0["verified"] as? Bool == true }
                let witness = receipt?["paired_axis"] as? [String:Any]
                let verified = isScale ? "ratios_verified" : "deltas_verified"
                guard let review = vm.pendingStudioReview else { check(false,"missing paired-axis review"); return }
                check(receipt?["requested_axes"] as? String == hint && receipt?[verified] as? Bool == true &&
                      witness?[verified] as? Bool == true && witness?["materialized_tracks_match"] as? Bool == true &&
                      witness?["outside_unchanged"] as? Bool == true,"both materialized axes checked")
                check(vm.project == p && review.proposed == expected,"paired changes stay pending")
                vm.finishStudioReview(review,apply:i != 0)
                if i == 0 { check(vm.project == p && !vm.history.canUndo,"cancel both channels"); continue }
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("xy-"+UUID().uuidString+".animuse-pack")
                defer { try? FileManager.default.removeItem(at:url) }
                try ProjectPack.save(vm.project,audioURL:nil,to:url)
                let scene = try ProjectPack.load(Data(contentsOf:url)).0
                check(scene == expected,"paired channel identities survive reopen")
                for q in 0...272 {
                    let f = Double(q)/4
                    let t = q%4 == 0 ? clock.seconds(q/4) : f/clock.rate
                    let before = Pose(project:p,time:t).boneWorld[arm]!, after = Pose(project:scene,time:t).boneWorld[arm]!
                    if f <= 36 || f >= 56 { check(after == before,"untouched external motion"); continue }
                    func curve(_ a:Double,_ b:Double,_ c:Double,_ middle:Double) -> Double {
                        f < middle ? a+(b-a)*pow((f-36)/(middle-36),3) : b+(c-b)*(f-middle)/(56-middle)
                    }
                    if isScale {
                        check(abs(after.scaleX-curve(0.5,0.75,0.625,42)) < 1e-8 &&
                              abs(after.scaleY-curve(1.5,0.75,1.5,48)) < 1e-8,"actual physical X/Y ratios")
                    } else {
                        let offset = Vec2(curve(-100,-130,-110,42),curve(30,38,34,48))
                        let previous = Vec2(p.bone(arm)!.anim.x.value(at:t),p.bone(arm)!.anim.y.value(at:t))
                        check((after.translation-before.translation).distance(to:offset-previous) < 1e-8,"actual XY placement")
                    }
                }
                vm.undo(); check(vm.project == p && !vm.history.canUndo,"both channels undo as one")
            }
        }
    }

    @MainActor static func liveRigCreationChat() async throws {
        try await liveRigRelativeSpanChat()
        try await liveRigCurverChat()
        try await liveRigPointSpanChat()
        try await liveRigStepSpanChat()
        try await liveRigScalarSpanChat()
        try await liveRigScalarSpliceChat()
        try await liveRigTakeChat()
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
        // Exercise the native creation path, cold document validator and
        // private ownership on the full 16-instance structural boundary.
        var crowd = scene
        var wrappers = [UUID]()
        for _ in 0..<LinkedScene.liveRigLimit {
            wrappers.append(try crowd.makeRigReference(to:source.id))
        }
        check(LinkedScene.liveRigLimit == 16 && crowd.liveRigReferences.count == 16 &&
              Set(wrappers).count == 16,"crowd: sixteen independent live character references")
        let mapped = crowd.liveRigReferences.flatMap { Array($0.bones.values) }
        check(Set(mapped).count == mapped.count && mapped.count == 16 &&
              !mapped.contains(bone.id),"crowd: every copied skeleton owns a distinct ID")
        try ProjectFile.validate(crowd)
        let encoded = try JSONEncoder().encode(crowd)
        let reopened = try JSONDecoder().decode(Project.self,from:encoded)
        try ProjectFile.validate(reopened)
        check(reopened == crowd,"crowd: all references survive encode/decode")
        var audit = AnimationAgent.Stage(project:crowd,goal:"只读检查：角色实例容量",at:0)
        var listed = [String]()
        for page in 1...4 {
            let call = try StudioToolCall(id:"crowd-\(page)",name:"inspect_live_rig_inventory",arguments:["page":page])
            let receipt = audit.read(call)
            _ = try StudioToolSession.Exchange(call:call,output:receipt)
            let rows = receipt["items"] as? [[String:Any]] ?? []
            listed += rows.compactMap { $0["wrapper_id"] as? String }
            check(receipt["remaining_slots"] as? Int == 0 && receipt["page_count"] as? Int == 4 &&
                  receipt["has_more"] as? Bool == (page < 4) && rows.count == 4,
                  "crowd: accurate paginated capacity receipt")
        }
        check(Set(listed) == Set(wrappers.map(\.uuidString)) && listed.count == 16 && audit.draft == crowd,
              "crowd: inventory covers every instance without mutation")
        let invalidPage = try StudioToolCall(id:"crowd-invalid",name:"inspect_live_rig_inventory",arguments:["page":5])
        check(audit.read(invalidPage)["ok"] as? Bool == false,"crowd: reject unavailable page")
        var ordinary = AnimationAgent.Stage(project:crowd,goal:"检查角色实例",at:0)
        let read = try StudioToolCall(id:"crowd-read",name:"inspect_live_rig_inventory",arguments:["page":1])
        check(ordinary.read(read)["ok"] as? Bool == true && !ordinary.observed && !ordinary.checkedAfterEdit,
              "crowd: inventory cannot authorize or verify an edit")
        let full = crowd
        do { _ = try crowd.makeRigReference(to:source.id); check(false,"crowd: reject seventeenth instance") }
        catch { check(crowd == full,"crowd: over-capacity creation leaves entire project unchanged") }
        try crowd.unlinkRigReference(wrappers[0])
        check(crowd.liveRigReferences.count == 15,"crowd: releasing a reference restores a slot")
        _ = try crowd.makeRigReference(to:source.id)
        check(crowd.liveRigReferences.count == 16,"crowd: freed slot is reusable")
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
        let followScript = try LiveRigCreationTransport.agentScript("link_rig_layer_follow",agentFollow,scalarFollowFrame:12)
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

    /// Same-value, authored keys on another axis/frame/replica/source are
    /// genuine reads, not proof of the requesting instance's scalar edit.
    /// The target and sibling share the original, not each other's timing.
    /// Independent closed form oracle, unrounded 60000/1001 clock.
    @MainActor static func privateRigCurveChat() async throws {
        let begin = total, before = failures.count
        var p = Project(name:"单独给分身加节奏")
        p.duration = 2
        try p.setFrameRate(numerator:60_000,denominator:1001)
        let arm = Bone(name:"手腕",head:Vec2(0,0),length:30)
        var root = Layer(name:"舞者",kind:.group)
        let patch = Layer(name:"袖口",kind:.vector,parentID:root.id,
                          art:.init(shapes:[.init(fillHex:"#CC0055",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:20,maxY:10)))]),
                          boundBoneIDs:[arm.id])
        root.childIDs = [patch.id]
        p.layers = [root,patch]; p.bones = [arm]
        let wrapper = try p.makeRigReference(to:root.id)
        let other = try p.makeRigReference(to:root.id)
        p.layers[p.layerIndex(wrapper)!].name = "领舞"
        p.layers[p.layerIndex(other)!].name = "群舞"
        let link = p.liveRigReferences[0], neighbor = p.liveRigReferences[1]
        let wrist = link.bones[arm.id]!, art = link.layers[patch.id]!
        let clock = p.frameClock
        try p.editRigReferenceChannel(wrapper,sourceBone:arm.id,channel:.x,edit:.key(frame:48,value:80))
        try p.editRigReferenceLayerChannel(wrapper,sourceLayer:patch.id,channel:.x,edit:.key(frame:48,value:80))
        let vm = AppModel()
        vm.project = p
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:settings)
        defer { session.invalidateAndCancel() }
        func configure(_ provider:CloudProvider,responses:Bool = false) {
            vm.cloudProvider = provider
            vm.cloudBaseURL = "https://example.invalid/v1" + (responses ? "/responses" : "")
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                              model:vm.cloudModel,provider:provider,session:session)
        }
        configure(.openAI)
        let literal = "角色引用骨骼键 《领舞》 原骨《手腕》 第0帧 横移 0 出段 "
        let layer = "角色引用图层键 《领舞》 原层《袖口》 第0帧 横移 0 出段 "
        let curves:[(String,Easing,Double)] = [
            ("线性",.linear,20),("缓入",.easeIn,1.25),("缓出",.easeOut,46.25),
            ("缓入缓出",.easeInOut,5),("平滑",.segmentSmooth,8.28125),("保持",.segmentStep,0)]
        LiveRigCreationTransport.packets = []
        let quarter = clock.seconds(12)
        for (name,e,expected) in curves {
            var preview = p
            try preview.editRigReferenceChannel(wrapper,sourceBone:arm.id,channel:.x,edit:.key(frame:0,value:0,outgoing:e))
            check(abs(preview.bone(wrist)!.anim.x.value(at:quarter)-expected) < 1e-7,"native private "+name)
            let request = StudioWorkspace.literalRigPlan(literal+name)?.actions.first
            check(request?.hint == e.rawValue,"exact private timing phrase "+name)
            if e == .linear { continue }
            await vm.sendChat(literal + name)
            guard let proposal = vm.pendingStudioReview else { check(false,"private easing missing "+name);return }
            check(proposal.proposed == preview && vm.project == p && !vm.history.canUndo && LiveRigCreationTransport.packets.isEmpty,
                  "native and Chinese exact local review "+name)
            vm.finishStudioReview(proposal,apply:false)
        }
        for word in ["抖动","线性 删键","缓出 旋转","弹性"] {
            await vm.sendChat(layer+word)
            check(vm.pendingStudioReview == nil && vm.project == p && LiveRigCreationTransport.packets.isEmpty,
                  "unsupported timing fails closed "+word)
        }
        var invalid = p
        do {
            try invalid.editRigReferenceLayerChannel(wrapper,sourceLayer:patch.id,channel:.x,
                                                     edit:.key(frame:0,value:0,outgoing:.easeOutElastic))
            check(false,"unbounded private curve accepted")
        } catch { check(invalid == p,"unbounded private curve rejected atomically") }
        for i in 0..<3 {
            let isBone = i == 0
            let tool = isBone ? "link_rig_bone_key" : "link_rig_layer_key"
            let (label,e,expected) = curves[[4,5,2][i]]
            let goal = (isBone ? literal : layer)+label
            configure(i == 1 ? .anthropic : .openAI,responses:i == 2)
            let fields:[String:Any] = ["preset":tool,"target":"领舞","switchTo":isBone ? "手腕":"袖口",
                                       "shape":"x","from":0,"value":0,"hint":e.rawValue]
            LiveRigCreationTransport.packets = []
            LiveRigCreationTransport.agentSteps = try LiveRigCreationTransport.agentScript(tool,fields)
            await vm.sendChat("Agent："+goal)
            guard let proposal = vm.pendingStudioReview else {
                check(false,"easing Agent missing "+(vm.chatMessages.last?.text ?? ""));return
            }
            let results = try LiveRigCreationTransport.lastResults()
            let witness = results.last
            check(witness?["outgoing"] as? String == e.rawValue &&
                  abs((witness?["quarter_sample"] as? Double ?? -1)-expected) < 1e-7 &&
                  witness?["next_key_time"] as? Double == clock.seconds(48) && vm.project == p,
                  "real Agent verifies curve, not just endpoint "+label)
            vm.finishStudioReview(proposal,apply:true)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("rig-curve-"+UUID().uuidString+".animuse-pack")
            defer { try? FileManager.default.removeItem(at:file) }
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            let reopened = try ProjectPack.load(Data(contentsOf:file)).0
            check(reopened == proposal.proposed && reopened.bone(arm.id) == p.bone(arm.id) &&
                  reopened.layer(patch.id) == p.layer(patch.id) &&
                  reopened.layer(neighbor.layers[patch.id]!) == p.layer(neighbor.layers[patch.id]!) &&
                  reopened.bone(neighbor.bones[arm.id]!) == p.bone(neighbor.bones[arm.id]!),
                  "only the selected instance changed "+label)
            let curve = isBone ? reopened.bone(wrist)!.anim.x : reopened.layer(art)!.anim.x
            for tick in 0...192 {
                let t = Double(tick)/192
                let u = i == 0 ? t*t*t*(10-15*t+6*t*t) : i == 1 ? (tick == 192 ? 1.0 : 0) : 1-pow(1-t,3)
                let instant = t*clock.seconds(48)
                check(abs(curve.value(at:instant)-80*u) < 1e-6,"private quarter-frame curve "+label)
            }
            var edited = reopened
            if isBone {
                try edited.editRigReferenceChannel(wrapper,sourceBone:arm.id,channel:.x,edit:.key(frame:0,value:4))
                check(edited.bone(wrist)!.anim.x.keys.first?.easing == e,"value-only edit retains private curve")
            }
            if i != 1 {
                var ripple = reopened
                _ = try TimelineRipple.apply(atFrame:12,frames:6,in:&ripple)
                let shifted = isBone ? ripple.bone(wrist)!.anim.x : ripple.layer(art)!.anim.x
                for f in 0...54 {
                    let old = f < 12 ? f : max(12,f-6)
                    check(abs(shifted.value(at:clock.seconds(f))-curve.value(at:clock.seconds(old))) < 1e-6,
                          "nonlinear private seam stays on original phase")
                }
            }
            vm.undo()
            check(vm.project == p && !vm.history.canUndo,"one private timing undo")
        }
        if failures.count == before { print("PASS private rig timing: \(total-begin) checks, 579 quarter-frame samples and 110 retained seam samples, all three mocked Agent wires.") }
    }

    /// Two original objects share a name. Two instances carry the same
    /// rotation, and their X keys can pose as it. The inherited Action is
    /// moving even when the private keys on that axis hold still.
    @MainActor static func liveRigScalarDeleteChat(scene:Project,arm:UUID,paw:UUID) async throws {
        typealias Fields = [String:Any]
        let link = scene.liveRigReferences[0]
        let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:cfg)
        defer { session.invalidateAndCancel() }
        for bone in [true,false] {
            let op:StudioWorkspace = bone ? .rigBoneDelete : .rigLayerDelete
            let source = bone ? arm : paw
            let axis:LinkedScenes.RigScalarAxis = bone ? .bone(.rotation) : .layer(.rotation)
            let prefix = op.title+" 《第一分身》 "+(bone ? "原骨" : "原层")+"《前爪》"
            func edit(_ e:LinkedScenes.LiveRigChannelEdit,_ p:inout Project) throws {
                if bone { try p.editRigReferenceChannel(link.groupID,sourceBone:arm,channel:.rotation,edit:e) }
                else { try p.editRigReferenceLayerChannel(link.groupID,sourceLayer:paw,channel:.rotation,edit:e) }
            }
            for last in [false,true] {
                var p = scene
                if last {
                    try edit(.followSource,&p)
                    try edit(.key(frame:0,value:-27),&p)
                } else {
                    try edit(.key(frame:41,value:33,outgoing:.easeOut),&p)
                    try edit(.key(frame:42,value:-27),&p)
                    try edit(.key(frame:74,value:11),&p)
                    if bone {
                        p.linkedScenes![0].rigBoneChannels![0].track.keys[1].curveWindow = Vec2(0.25,0.75)
                        p.linkedScenes![0].rigBoneChannels![0].track.keys[1].editorialLabel = .turquoise
                    } else {
                        p.linkedScenes![0].rigLayerChannels![0].track.keys[1].curveWindow = Vec2(0.25,0.75)
                        p.linkedScenes![0].rigLayerChannels![0].track.keys[1].editorialLabel = .turquoise
                    }
                    try p.refreshRigReferences()
                }
                let frame = last ? 0 : 42, time = p.frameClock.seconds(frame)
                let goal = prefix+" 第\(frame)帧 旋转"
                guard let track = axis.privateTrack(source,in:p.liveRigReferences[0]),
                      let key = track.keys.first(where:{ $0.time == time }),
                      let literal = StudioWorkspace.literalRigPlan(goal), let action = literal.actions.first
                else { check(false,"missing exact private scalar fixture "+goal); return }
                if !last {
                    var subframe = p
                    // Deliberately inside Track.key's hit tolerance, but not
                    // the exact frame address exposed by inspect_rig_channel.
                    if bone { subframe.linkedScenes![0].rigBoneChannels![0].track.keys[2].time += 1e-10 }
                    else { subframe.linkedScenes![0].rigLayerChannels![0].track.keys[2].time += 1e-10 }
                    try subframe.refreshRigReferences()
                    check(PreparedPlan.baked(literal, project: subframe, at: 0).editedProject == nil,
                          "subframe key must not be rounded onto a destructive command")
                    var copied = action
                    copied.switchTo = (bone ? link.bones[arm]! : link.layers[paw]!).uuidString
                    check(StudioWorkspace.RigScalarDeletion(copied,in:p) == nil,"no copied-child substitution")
                    var extra = action; extra.hint = "easeOut"
                    check(!op.valid(extra),"a delete cannot also author easing")
                    extra = action; extra.value = 17
                    check(!op.valid(extra),"a delete cannot change a value")
                }
                let untouched = track.keys.filter { $0.id != key.id }
                var native = p
                try edit(.deleteKey(key.id),&native)
                let kept = axis.privateTrack(source,in:native.liveRigReferences[0])
                check((kept?.keys ?? []) == untouched && (kept == nil) == last &&
                      native.liveRigReferences[1] == p.liveRigReferences[1] &&
                      native.bone(arm) == p.bone(arm) && native.layer(paw) == p.layer(paw),
                      "native scalar deletion keeps every other authored key and the sibling "+goal)
                let fields:Fields = ["preset":op.rawValue,"target":"第一分身","switchTo":"前爪",
                                     "shape":"rotation","from":frame]
                let calls = try LiveRigCreationTransport.agentScript(op.rawValue,fields)
                let vm = AppModel()
                vm.project = p; vm.plannerKind = .cloud; vm.cloudAPIKey = "rig-fixture-token"
                vm.cloudModel = "rig-fixture"; vm.animationAgentTestTransport = LiveRigCreationTransport.self
                vm.cloudProvider = bone ? .openAI : .anthropic
                vm.cloudBaseURL = "https://example.invalid/v1" + (last && bone ? "/responses" : "")
                vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                                  model:vm.cloudModel,provider:vm.cloudProvider,session:session)
                LiveRigCreationTransport.packets = []; LiveRigCreationTransport.agentSteps = []
                for bad in [goal+" 0",goal+" 出段 保持",goal+"；"+goal,prefix+" 第43帧 旋转",prefix+" 第999帧 旋转"] {
                    await vm.sendChat(bad)
                    check(vm.pendingStudioReview == nil && vm.project == p && LiveRigCreationTransport.packets.isEmpty,
                          "literal missing/extra or interpolated key stays local "+bad)
                }
                await vm.sendChat((last ? "只用本机，Agent：" : "")+goal)
                guard let local = vm.pendingStudioReview else { check(false,"missing local scalar delete "+goal); return }
                check(local.initialTime == time && local.proposed == native && local.original == p &&
                      local.summary.joined().contains(last ? "恢复跟随来源" : "保留该轴其余") &&
                      LiveRigCreationTransport.packets.isEmpty,"show actual scalar key and final-key impact "+goal)
                if last { vm.revision += 1 }
                vm.finishStudioReview(local,apply:last)
                check(vm.project == p && !vm.history.canUndo,"cancel/stale review leaves private tracks intact")
                try scalarDeleteWitnessChecks(p,goal:goal,action:action,steps:calls,native:native)
                LiveRigCreationTransport.agentSteps = calls
                await vm.sendChat("Agent："+goal)
                guard let review = vm.pendingStudioReview else {
                    check(false,"missing agent scalar delete "+goal+" "+(vm.chatMessages.last?.text ?? "")); return
                }
                let results = try LiveRigCreationTransport.lastResults()
                let reads = results.filter { $0["authored_track_matches"] as? Bool == true }
                let before = reads.first, after = reads.last
                check(reads.count == 2 && before?["has_key"] as? Bool == true &&
                      before?["key_value"] as? Double == key.value && after?["has_key"] as? Bool == false &&
                      after?["key_count"] as? Int == untouched.count && after?["private_track"] as? Bool == !last,
                      "wire observes exact private key then its disappearance "+goal)
                check(LiveRigCreationTransport.packets.count == calls.count && LiveRigCreationTransport.agentSteps.isEmpty &&
                      review.proposed == native && review.initialTime == time && vm.project == p && !vm.history.canUndo,
                      "Agent native-equal review before mutation "+goal)
                vm.finishStudioReview(review,apply:true)
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("one-private-"+UUID().uuidString+".animuse-pack")
                defer { try? FileManager.default.removeItem(at:file) }
                try ProjectPack.save(vm.project,audioURL:nil,to:file)
                let reopened = try ProjectPack.load(Data(contentsOf:file)).0
                check(reopened == native && vm.lastStudioReceipt?.tools == [op.rawValue] && vm.history.undoStack.count == 1,
                      "approved scalar delete survives pack reopen "+goal)
                for f in [0,3,41,42,43,59,74,88] {
                    let at = reopened.frameClock.seconds(f), evaluated = reopened.evaluatingActions(at:at)
                    let original = bone ? evaluated.bone(arm)!.anim.rotation : evaluated.layer(paw)!.anim.rotation
                    let sampled = axis.materializedTrack(source,in:link,project:evaluated)?.value(at:at)
                    check(sampled == (kept ?? original).value(at:at),"surviving curve or restored Action sample F\(f) "+goal)
                }
                vm.undo()
                check(vm.project == p && !vm.history.canUndo && vm.exportRequests.isEmpty,"one undo restores the private key")
            }
        }
    }

    @MainActor static func scalarDeleteWitnessChecks(_ p:Project,goal:String,action:ActionSpec,
                                                     steps:[(String,[String:Any])],native:Project) throws {
        typealias Fields = [String:Any]
        func call(_ name:String,_ args:Fields) throws -> StudioToolCall {
            try StudioToolCall(id:UUID().uuidString,name:name,arguments:args)
        }
        guard let index = steps.firstIndex(where:{ $0.0 == "apply_edit" }), index > 0 else {
            check(false,"missing scalar delete tool call"); return
        }
        let address = steps[index-1].1
        let write = try call("apply_edit",steps[index].1)
        let finish = try call("finish_task",["outcome":"complete","note":"checked"])
        var session = AnimationAgent.Stage(project:p,goal:goal,at:0.1)
        for entry in steps.prefix(index-1) { _ = session.read(try call(entry.0,entry.1)) }
        check(session.prepare(write) == nil && session.draft == p,"no private deletion without a pre-read")
        let swaps:[(String,Any)] = [("instance","第二分身"),("source","后爪"),("channel","x"),
                                    ("kind",action.preset == "link_rig_bone_delete" ? "layer" : "bone"),
                                    ("frame",action.from == 0 ? 41 : 43)]
        var incorrect = [StudioToolCall]()
        for (field,value) in swaps {
            var args = address; args[field] = value
            let read = try call("inspect_rig_channel",args)
            incorrect.append(read)
            _ = session.read(read)
            check(session.prepare(write) == nil,"wrong \(field) pre-read cannot authorize "+goal)
        }
        let exact = try call("inspect_rig_channel",address)
        _ = session.read(exact)
        guard let plan = session.prepare(write), plan.actions == [action] else {
            check(false,"missing exact scalar deletion preflight "+goal); return
        }
        let prepared = PreparedPlan.baked(plan, project: p, at: 0.1)
        var altered = native
        try altered.editRigReferenceChannel(p.liveRigReferences[1].groupID,
            sourceBone:p.liveRigReferences[1].bones.keys.first!,channel:.scaleY,edit:.key(frame:0,value:1.25))
        let forged = PreparedPlan(scene:plan,report:prepared.report,verifiedProject:altered)
        var attacked = session
        check(AnimationAgent.Stage.receiving(&attacked,prepared:forged,requested:plan)["ok"] as? Bool == false && attacked.draft == p,
              "even a valid native result cannot also change another replica")
        let receipt = AnimationAgent.Stage.receiving(&session,prepared:prepared,requested:plan)
        let proof = receipt["verify_with_inspect_rig_channel"] as? Fields
        check(proof?["channel"] as? String == action.shape && proof?["frame"] as? Int == Int(action.from) &&
              session.draft == native && !session.checkedAfterEdit,"exact pre-read cannot complete a deletion")
        for read in incorrect {
            _ = session.read(read)
            check(session.read(finish)["ok"] as? Bool == false && !session.ended,
                  "different address cannot verify a disappearance")
        }
        _ = session.read(exact)
        check(session.read(finish)["ok"] as? Bool == true && session.sealed()?.editedProject == native,
              "only exact post-read seals the correct clip")
        var wrong = action
        wrong.preset = action.preset.replacingOccurrences(of:"_delete",with:"_follow"); wrong.from = 0
        var widened = PlanSpec(); widened.actions = [wrong]
        check(StudioActions.checkedModelPlan(widened,prompt:goal).actions.isEmpty,
              "no implicit whole-axis clear, even when deleting the last private key")
    }

    @MainActor static func liveRigScalarAgentChat() async throws {
        try await privateRigCurveChat()
        typealias Fields = [String:Any]
        typealias Step = (String,Fields)
        let start = total, failed = failures.count
        var scene = Project(name:"引用私有标量回读")
        scene.duration = 3
        try scene.setFrameRate(numerator:60_000,denominator:1001)
        let clock = scene.frameClock, frame = 42, prior = frame-1, angle = 33.0
        let time = clock.seconds(frame)
        var root = Layer(name:"狐狸骨架",kind:.group)
        var arm = Bone(name:"前爪",head:Vec2(0,0),length:23)
        let otherBone = Bone(name:"后爪",head:Vec2(20,0),length:19)
        arm.anim.rotation.setKey(time:0,value:3)
        var paw = Layer(name:"前爪",kind:.vector,parentID:root.id,order:1,boundBoneIDs:[arm.id])
        let otherLayer = Layer(name:"后爪",kind:.vector,parentID:root.id,order:2,boundBoneIDs:[otherBone.id])
        paw.anim.rotation.setKey(time:0,value:7)
        root.childIDs = [paw.id,otherLayer.id]
        scene.layers = [root,paw,otherLayer]; scene.bones = [arm,otherBone]
        var clipBone = BoneAnimation(), clipLayer = LayerAnimation()
        clipBone.rotation.setKey(time:0,value:14,easing:.linear)
        clipBone.rotation.setKey(time:2,value:66,easing:.linear)
        clipLayer.rotation.setKey(time:0,value:9,easing:.linear)
        clipLayer.rotation.setKey(time:2,value:57,easing:.linear)
        let clip = ActionClip(name:"原稿动作",duration:2,bones:[arm.id:clipBone],layers:[paw.id:clipLayer])
        try scene.storeAction(clip)
        try scene.linkAction(clipID:clip.id,name:"表演",start:0,duration:2,weight:0.75)
        let first = try scene.makeRigReference(to:root.id), second = try scene.makeRigReference(to:root.id)
        scene.layers[scene.layerIndex(first)!].name = "第一分身"
        scene.layers[scene.layerIndex(second)!].name = "第二分身"
        let a = scene.liveRigReferences[0], b = scene.liveRigReferences[1]
        let firstArm = a.bones[arm.id]!, secondArm = b.bones[arm.id]!
        let firstPaw = a.layers[paw.id]!, secondPaw = b.layers[paw.id]!
        let boneKeys:[(UUID,UUID,BoneProperty,Int)] = [
            (first,arm.id,.rotation,prior),(first,arm.id,.x,frame),
            (first,otherBone.id,.rotation,frame),(second,arm.id,.rotation,frame)
        ]
        for (owner,id,property,f) in boneKeys {
            try scene.editRigReferenceChannel(owner,sourceBone:id,channel:property,edit:.key(frame:f,value:angle))
        }
        let layerKeys:[(UUID,UUID,LayerProperty,Int)] = [
            (first,paw.id,.rotation,prior),(first,paw.id,.x,frame),
            (first,otherLayer.id,.rotation,frame),(second,paw.id,.rotation,frame)
        ]
        for (owner,id,property,f) in layerKeys {
            try scene.editRigReferenceLayerChannel(owner,sourceLayer:id,channel:property,edit:.key(frame:f,value:angle))
        }
        try await liveRigScalarDeleteChat(scene:scene,arm:arm.id,paw:paw.id)
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [LiveRigCreationTransport.self]
        let session = URLSession(configuration:settings)
        defer { session.invalidateAndCancel() }
        let vm = AppModel()
        vm.project = scene
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudAPIKey = "rig-fixture-token"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        func configure(_ provider:CloudProvider,responses:Bool = false) {
            vm.cloudProvider = provider
            vm.cloudBaseURL = "https://example.invalid/v1" + (responses ? "/responses" : "")
            vm.taskTestPlanner = CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,
                                              model:vm.cloudModel,provider:provider,session:session)
        }
        let finish:Step = ("finish_task",["outcome":"complete","note":"核对完成"])
        let blocked:Step = ("finish_task",["outcome":"blocked","note":"缺少同地址回读"])
        let generic:Step = ("inspect_project",["kind":"scene","page":1])
        func run(_ calls:[Step],_ goal:String) async -> StudioReview? {
            LiveRigCreationTransport.packets=[]
            LiveRigCreationTransport.agentSteps=calls
            await vm.sendChat("Agent："+goal)
            check(LiveRigCreationTransport.agentSteps.isEmpty && LiveRigCreationTransport.packets.count == calls.count &&
                  LiveRigCreationTransport.packets.allSatisfy { !$0.body.contains("rig-fixture-token") },
                  "each scalar tool request is used, without key disclosure: "+goal)
            return vm.pendingStudioReview
        }

        for kind in ["bone","layer"] {
            let axialBone = kind == "bone"
            configure(axialBone ? .openAI : .anthropic)
            let prefix = axialBone ? "角色引用骨骼" : "角色引用图层"
            let address = " 《第一分身》 "+(axialBone ? "原骨" : "原层")+"《前爪》"
            let keyGoal = prefix+"键"+address+" 第42帧 旋转 33"
            let keyTool = "link_rig_"+kind+"_key", followTool = "link_rig_"+kind+"_follow"
            let base:Fields = ["target":"第一分身","switchTo":"前爪","shape":"rotation"]
            var fields = base; fields["preset"] = keyTool; fields["from"] = frame; fields["value"] = angle
            let keyCalls = try LiveRigCreationTransport.agentScript(keyTool,fields)
            let exact = keyCalls[keyCalls.count-2].1
            let prefixCalls = Array(keyCalls.dropLast(2))
            let original = vm.project, undoStart = vm.history.undoStack.count
            let stop = await run(prefixCalls+[generic,finish,blocked],keyGoal)
            let stopTrace = try LiveRigCreationTransport.lastResults()
            check(stop == nil && vm.project == original && vm.history.undoStack.count == undoStart &&
                  stopTrace.last?["error"] as? String == "No verified completed edit. Use every exact verify_with inspection in the live-rig write receipts before finishing.",
                  kind+" cannot seal if it only inspects project after writing")

            var wrong = [Step]()
            let substitutions:[(String,Any)] = [
                ("frame",prior),("channel","x"),("source","后爪"),("instance","第二分身"),("kind",axialBone ? "layer" : "bone")
            ]
            for (field,value) in substitutions {
                var read = exact; read[field] = value
                wrong += [("inspect_rig_channel",read),finish]
            }
            var copied = exact; copied["source"] = axialBone ? firstArm.uuidString : firstPaw.uuidString
            wrong += [("inspect_rig_channel",copied),finish]
            guard let keyedReview = await run(prefixCalls+wrong+Array(keyCalls.suffix(2)),keyGoal) else {
                check(false,"could not review an exact valid "+kind+" witness: "+(vm.chatMessages.last?.text ?? "none"));return
            }
            let trace = try LiveRigCreationTransport.lastResults()
            let receipt = trace.compactMap { $0["verify_with_inspect_rig_channel"] as? Fields }.first
            let scalarReads = trace.filter { $0["authored_track_matches"] as? Bool == true }
            check(receipt?["kind"] as? String == kind && receipt?["channel"] as? String == "rotation" &&
                  receipt?["frame"] as? Int == frame && receipt?["instance"] as? String == "第一分身" &&
                  receipt?["source"] as? String == "前爪" && scalarReads.count == 6 &&
                  scalarReads.dropLast().filter({ $0["key_value"] as? Double == angle }).count >= 4 &&
                  trace.filter({ ($0["error"] as? String)?.contains("No verified completed edit") == true }).count == 6 &&
                  scalarReads.last?["has_key"] as? Bool == true && scalarReads.last?["time"] as? Double == time &&
                  scalarReads.last?["key_value"] as? Double == angle && scalarReads.last?["instance_sample"] as? Double == angle &&
                  scalarReads.last?["source_sample"] as? Double != angle,
                  kind+" wrong stable rig address cannot satisfy even an exact numeric key; copied ID is not the original")
            check(vm.project == original && vm.history.undoStack.count == undoStart && keyedReview.initialTime == time,
                  "verified "+kind+" key still waits for review at the exact fractional frame")
            vm.finishStudioReview(keyedReview,apply:true)
            let keyed = vm.project
            check(keyed == keyedReview.proposed && vm.lastStudioReceipt?.tools == [keyTool] &&
                  vm.history.undoStack.count == undoStart+1 &&
                  keyed.bone(arm.id) == original.bone(arm.id) && keyed.bone(secondArm) == original.bone(secondArm) &&
                  keyed.layer(paw.id) == original.layer(paw.id) && keyed.layer(secondPaw) == original.layer(secondPaw),
                  "one reviewed "+kind+" transaction leaves source and sibling untouched")
            let keyFile = FileManager.default.temporaryDirectory.appendingPathComponent("rig-scalar-"+UUID().uuidString+".animuse-pack")
            defer { try? FileManager.default.removeItem(at:keyFile) }
            try ProjectPack.save(keyed,audioURL:nil,to:keyFile)
            let reopened = try ProjectPack.load(Data(contentsOf:keyFile)).0
            check(reopened == keyed,"reopened "+kind+" archive keeps the full private track and fractional frame")

            configure(.openAI,responses:true)
            let followGoal = prefix+"恢复跟随"+address+" 旋转"
            fields=base;fields["preset"] = followTool
            let followCalls = try LiveRigCreationTransport.agentScript(followTool,fields,scalarFollowFrame:frame)
            var previous = followCalls[followCalls.count-2].1; previous["frame"] = prior
            var otherAxis = previous; otherAxis["frame"] = frame; otherAxis["channel"] = "scaleX"
            let followWrong:[Step] = [generic,finish,("inspect_rig_channel",previous),finish,("inspect_rig_channel",otherAxis),finish]
            guard let restore = await run(Array(followCalls.dropLast(2))+followWrong+Array(followCalls.suffix(2)),followGoal) else {
                check(false,"no exact "+kind+" follow review: "+(vm.chatMessages.last?.text ?? "none"));return
            }
            let restoredTrace = try LiveRigCreationTransport.lastResults()
            let last = restoredTrace.last
            check(restoredTrace.filter({ ($0["error"] as? String)?.contains("No verified completed edit") == true }).count == 3 &&
                  last?["frame"] as? Int == frame && last?["private_track"] as? Bool == false &&
                  last?["has_key"] as? Bool == false && last?["key_count"] as? Int == 0 &&
                  last?["authored_track_matches"] as? Bool == true &&
                  last?["instance_sample"] as? Double == last?["source_sample"] as? Double &&
                  vm.project == keyed && vm.history.undoStack.count == undoStart+1,
                  "restore "+kind+" requires the exact authored channel witness even when another axis already follows")
            vm.finishStudioReview(restore,apply:true)
            let inherited = vm.project
            try ProjectPack.save(inherited,audioURL:nil,to:keyFile)
            let roundtrip = try ProjectPack.load(Data(contentsOf:keyFile)).0
            func sourceAndInstance(_ p:Project,_ t:Double) -> (Double?,Double?) {
                let q = p.evaluatingActions(at:t)
                if axialBone { return (q.bone(arm.id)?.anim.rotation.value(at:t),q.bone(firstArm)?.anim.rotation.value(at:t)) }
                return (q.layer(paw.id)?.anim.rotation.value(at:t),q.layer(firstPaw)?.anim.rotation.value(at:t))
            }
            check((0..<120).allSatisfy {
                let pair = sourceAndInstance(roundtrip,clock.seconds($0))
                return pair.0 != nil && pair.0 == pair.1
            } && sourceAndInstance(roundtrip,0).0 != sourceAndInstance(roundtrip,time).0 &&
                roundtrip == inherited && vm.lastStudioReceipt?.tools == [followTool] &&
                vm.history.undoStack.count == undoStart+2,"reopened "+kind+" follow reinstates live Action clips, not a static copy")
            vm.undo()
            check(vm.project == keyed && vm.history.undoStack.count == undoStart+1 && vm.exportRequests.isEmpty,
                  "one undo restores the single cleared "+kind+" private channel")
        }
        if failures.count == failed {
            print("PASS Agent live-rig scalar witnesses: \(total-start) checks · 240 restored frames · fractional clock · Chat Completions/Messages/Responses · address/value negative controls, review, pack reopen + undo.")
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

    @MainActor static func savedPerformanceChat() async throws {
        let start = total, beforeFailures = failures.count
        var actor = Project(name:"灯下")
        let bone = Bone(name:"尾骨",head:Vec2(10,10),length:25)
        var actorRoot = Layer(name:"棕狐",kind:.group)
        let tail = Layer(name:"尾巴",kind:.vector,parentID:actorRoot.id,
            art:.init(shapes:[VectorShape(fillHex:"#FF7700",commands:Shapes.rect(Rect(minX:10,minY:8,maxX:40,maxY:14)))]),
            boundBoneIDs:[bone.id])
        actorRoot.childIDs = [tail.id]; actor.layers = [actorRoot,tail]; actor.bones = [bone]
        let fileName = "private-master.animuse"
        var host = Project(name:"镜头"); host.duration = 2; host.fps = 24
        try LinkedScenes.attach(source:actor,sourceID:fileName,sourceLayerID:actorRoot.id,hostID:"take",to:&host)
        let shelf = host.fileLinkedSceneList[0]
        host.layers[host.layerIndex(shelf.groupID)!].visible = false
        let name = host.layer(shelf.groupID)!.name
        let vm = AppModel()
        vm.project = host; vm.plannerKind = .cloud
        vm.cloudBaseURL = "https://example.invalid/v1"
        vm.cloudAPIKey = "rig-fixture-token"; vm.cloudProvider = .anthropic
        vm.cloudModel = "rig-fixture"; vm.animationAgentTestTransport = LiveRigCreationTransport.self
        LiveRigCreationTransport.packets = []
        let request = "新建实时角色引用 《" + name + "》 命名《灯下表演》"
        await vm.sendChat("新建实时角色引用 " + shelf.layers[actorRoot.id]!.uuidString)
        check(vm.pendingStudioReview == nil && vm.project == host && LiveRigCreationTransport.packets.isEmpty,
              "never accept a hidden nested shelf child in place of the explicit wrapper")
        await vm.sendChat(request)
        guard let literal = vm.pendingStudioReview else {
            check(false,"no local cached rig review: " + (vm.chatMessages.last?.text ?? "none")); return
        }
        check(vm.project == host && !vm.history.canUndo && vm.lookupCount == 0 &&
              LiveRigCreationTransport.packets.isEmpty && literal.proposed.liveRigReferences.count == 1,
              "the local path stages one performance with no provider request or library lookup")
        vm.finishStudioReview(literal,apply:false)
        let fields:[String:Any] = ["preset":"link_live_rig","target":name,"text":"灯下表演"]
        let script = try LiveRigCreationTransport.agentScript("link_live_rig",fields)
        LiveRigCreationTransport.agentSteps = script
        await vm.sendChat("Agent：" + request)
        guard let review = vm.pendingStudioReview, let live = review.proposed.liveRigReferences.first,
              let cached = shelf.layers[tail.id], let copied = live.layers[cached],
              let cachedBone = shelf.bones[bone.id], let ownBone = live.bones[cachedBone] else {
            check(false,"no authorized saved-rig Agent preview: " + (vm.chatMessages.last?.text ?? "none")); return
        }
        check(LiveRigCreationTransport.packets.count == script.count && LiveRigCreationTransport.agentSteps.isEmpty &&
              LiveRigCreationTransport.packets.allSatisfy({ !$0.body.contains(fileName) }) &&
              vm.project == host && !vm.history.canUndo && live.sourceLayerID == shelf.layers[actorRoot.id] &&
              review.proposed.fileLinkedSceneList == [shelf], "Agent touches only the selected cache, no file path or source read")
        vm.finishStudioReview(review,apply:true)
        let acted = vm.project
        check(acted == review.proposed && vm.history.undoStack.count == 1 &&
              vm.lastStudioReceipt?.tools == ["link_live_rig"] &&
              Pose(project:acted,time:0).isVisible(acted.layer(copied)!) &&
              !Pose(project:acted,time:0).isVisible(acted.layer(cached)!), "approved copy remains visible off the hidden shelf")
        await vm.sendChat("角色引用骨骼键 《灯下表演》 原骨《尾骨》 第12帧 旋转 30")
        guard let key = vm.pendingStudioReview else { check(false,"no cached performance key review");return }
        vm.finishStudioReview(key,apply:true)
        let keyed = vm.project
        check(keyed.bone(ownBone)?.anim.rotation.value(at:0.5) == 30 &&
              keyed.bone(cachedBone)?.anim.rotation.value(at:0.5) == 0 &&
              vm.lastStudioReceipt?.tools == ["link_rig_bone_key"] && vm.history.undoStack.count == 2,
              "existing checked key command can address an independent saved-project actor")
        var changed = keyed
        actor.layers[1].art!.shapes[0].fillHex = "#336699"
        actor.bones[0].anim.rotation.setKey(time:0,value:-12)
        try LinkedScenes.refresh(shelf.id,source:actor,hostID:"take",in:&changed)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(changed))
        check(reopened == changed && reopened.layer(copied)?.art?.shapes.first?.fillHex == "#336699" &&
              reopened.bone(ownBone)?.anim.rotation.value(at:0.5) == 30 &&
              reopened.bone(cachedBone)?.anim.rotation.value(at:0.5) == -12,
              "new saved drawing and old native private pose survive reload together")
        vm.undo()
        check(vm.project == acted && vm.imported.isEmpty && vm.exportRequests.isEmpty &&
              LiveRigCreationTransport.packets.count == script.count, "one undo restores the creation, no extra provider work")
        if failures.count == beforeFailures {
            print("PASS saved-rig chat: \(total-start) checks · native reviewed command, mocked Anthropic Agent, private key, refresh, reopen, undo.")
        }
    }

    @MainActor static func liveRigPointChat() async throws {
        let start=total, failed=failures.count
        var scene=Project(name:"局部节点偏移");scene.duration=3;scene.fps=24
        var root=Layer(name:"狐狸骨架",kind:.group)
        let bone=Bone(name:"前腿",head:Vec2(0,0),length:30)
        let art=VectorArt(shapes:[VectorShape(fillHex:"#F3793A",
            commands:[.move(Vec2(0,0)),.quad(control:Vec2(12,-4),to:Vec2(24,0)),
                      .cubic(c1:Vec2(31,3),c2:Vec2(29,12),to:Vec2(24,16)),.line(Vec2(0,16)),.close])])
        var paw=Layer(name:"爪部",kind:.vector,parentID:root.id,order:1,art:art,
                      bounds:art.bounds,boundBoneIDs:[bone.id],bindingMode:.rigid)
        let anchor=PointRef(shape:0,command:1,role:.anchor), other=PointRef(shape:0,command:2,role:.anchor)
        let handle=PointRef(shape:0,command:1,role:.controlIn)
        try paw.keyPoint(anchor,to:Vec2(28,3),at:1,easing:.linear)
        try paw.keyPoint(anchor,to:Vec2(34,5),at:2,easing:.linear)
        try paw.keyPoint(.init(shape:0,command:2,role:.controlOut),to:Vec2(38,2),at:1,easing:.linear)
        try paw.keyPoint(.init(shape:0,command:2,role:.controlIn),to:Vec2(34,13),at:2,easing:.linear)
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
        let countStatic = total - start
        try await liveRigPointKeys(in:twoOffsets,source:paw,instance:one,copy:a,sibling:b)
        try await liveRigHandleBeats(in:twoOffsets,source:paw,instance:one,copy:a,sibling:b)
        if failures.count==failed { print("PASS reviewed live rig anchor offsets: \(countStatic) checks · animated node, true local router, mocked OpenAI/Anthropic, exact Agent proof, approval/reopen/undo.") }
    }

    @MainActor static func liveRigPointKeys(in base:Project,source:Layer,instance:UUID,copy:UUID,sibling:UUID) async throws {
        let start=total, failed=failures.count
        let vm=AppModel();vm.project=base
        let anchor=PointRef(shape:0,command:1,role:.anchor)
        let other=PointRef(shape:0,command:2,role:.anchor)
        let address=" 《第一分身》 原层《爪部》 形状0 锚点1"
        let key="角色引用节点键"+address+" 第24帧 偏移0,0"
        let remove="角色引用节点删键"+address+" 第24帧"
        let follow="角色引用节点恢复跟随"+address
        let inspect="检查角色引用节点"+address
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[LiveRigCreationTransport.self]
        let session=URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        func configure(_ provider:CloudProvider) {
            vm.plannerKind = .cloud;vm.cloudProvider=provider;vm.cloudModel="rig-fixture"
            vm.cloudAPIKey="rig-fixture-token";vm.cloudBaseURL="https://example.invalid/v1"
            vm.taskTestPlanner=CloudPlanner(baseURL:vm.cloudBaseURL,apiKey:vm.cloudAPIKey,model:vm.cloudModel,provider:provider,session:session)
            vm.animationAgentTestTransport=LiveRigCreationTransport.self
        }
        func track(_ p:Project) -> [LinkedScene.RigStepKey<Vec2>] {
            LinkedScenes.liveRigPointOffsets(instance,sourceLayer:source.id,in:p)
                .first(where:{ $0.point == anchor })?.control.keys ?? []
        }
        func shifted(_ p:Project,_ frame:Int,_ delta:Vec2) -> Bool {
            let t=p.frameClock.seconds(frame)
            guard p.layer(source.id)==base.layer(source.id),p.layer(sibling)==base.layer(sibling),
                  let art=source.vectorArt(at:t,samplingPaint:false),
                  let replica=p.layer(copy)?.vectorArt(at:t,samplingPaint:false) else { return false }
            let points=PointEditing.points(in:art), destinations=PointEditing.points(in:replica)
            guard points.count==destinations.count else { return false }
            return zip(points,destinations).allSatisfy { src,dst in
                let offset = src.ref==anchor ? delta : (src.ref==other ? Vec2(-3,7) : .zero)
                return src.ref==dst.ref && (src.position + offset).distance(to:dst.position) < 1e-7
            }
        }
        configure(.openAI);LiveRigCreationTransport.packets=[]
        for bad in [key.replacingOccurrences(of:"第24帧",with:"第72帧"),
                    key.replacingOccurrences(of:"第24帧",with:"第-1帧"),
                    key.replacingOccurrences(of:"第24帧",with:"第2.5帧"),
                    key.replacingOccurrences(of:"第24帧 ",with:""),
                    key.replacingOccurrences(of:"偏移0,0",with:"偏移0"),
                    key.replacingOccurrences(of:"偏移0,0",with:"偏移-4096,4097"),
                    key.replacingOccurrences(of:"《爪部》",with:"《"+copy.uuidString+"》"),
                    key+"；"+follow,remove] {
            await vm.sendChat(bad)
            check(vm.project==base && !vm.history.canUndo && vm.pendingStudioReview==nil &&
                  LiveRigCreationTransport.packets.isEmpty,"refuse bad local timed anchor without network: "+bad)
        }
        await vm.sendChat("只用本机，Agent："+key)
        guard let stale=vm.pendingStudioReview else {
            check(false,"missing local keyed anchor preview: "+(vm.chatMessages.last?.text ?? ""));return
        }
        check(stale.initialTime==1 && vm.project==base && LiveRigCreationTransport.packets.isEmpty &&
              stale.summary.joined().contains("第 24 帧"),"offline Agent anchors preview at selected project frame")
        vm.revision += 1; vm.finishStudioReview(stale,apply:true)
        check(vm.project==base && !vm.history.canUndo,"stale key cannot be committed")
        let fields:[String:Any]=["preset":"link_rig_point_key","target":"第一分身","switchTo":"爪部",
                                 "to":0,"value":1,"from":24,"x":0,"y":0]
        var wrong=fields;wrong["from"]=25
        LiveRigCreationTransport.answer=String(decoding:try JSONSerialization.data(withJSONObject:["actions":[wrong]]),as:UTF8.self)
        await vm.sendChat("仅用工具 link_rig_point_key："+key)
        check(vm.project==base && vm.pendingStudioReview==nil && !vm.history.canUndo &&
              LiveRigCreationTransport.packets.count==1,"scoped cloud cannot substitute a different valid frame")
        let script=try LiveRigCreationTransport.agentScript("link_rig_point_key",fields,genericReadFirst:true)
        LiveRigCreationTransport.agentSteps=script
        await vm.sendChat("Agent："+key)
        guard let preview=vm.pendingStudioReview else {
            check(false,"missing verified Agent keyed preview: "+(vm.chatMessages.last?.text ?? ""));return
        }
        let trace=try LiveRigCreationTransport.lastResults()
        let last=trace.last ?? [:]
        check(trace.filter({ ($0["error"] as? String)?.contains("No verified completed edit") == true }).count == 3 &&
              trace.contains(where:{ ($0["verify_with_inspect_rig_point"] as? [String:Any])?["frame"] as? Int == 24 }) &&
              last["has_key"] as? Bool == true && last["key_x"] as? Double == 0 && last["key_y"] as? Double == 0 &&
              last["key_count"] as? Int == 2 && last["source_x"] as? Double == 28 && last["instance_x"] as? Double == 28 &&
              LiveRigCreationTransport.agentSteps.isEmpty,"generic, other-node and same-value wrong-frame reads cannot seal a real zero key")
        check(vm.project==base && !vm.history.canUndo && preview.initialTime==1 &&
              track(preview.proposed).map(\.value)==[Vec2(12,-5),.zero] && track(preview.proposed).map(\.time)==[0,1],
              "key conversion carries forward static offset as the private frame-zero seed")
        vm.finishStudioReview(preview,apply:true)
        let keyed=vm.project
        check(vm.history.undoStack.count==1 && keyed==preview.proposed && vm.lastStudioReceipt?.tools==["link_rig_point_key"],
              "one approval records exactly one timed anchor commit")
        for f in [0,1,12,23,24,25,48,71] {
            let delta=Vec2(12,-5) * max(0,1-keyed.frameClock.seconds(f))
            check(shifted(keyed,f,delta),"geometry, handles, untouched anchor, sibling and source at frame \(f)")
        }
        let count=LiveRigCreationTransport.packets.count
        await vm.sendChat(inspect+" 第12帧")
        let half=vm.chatMessages.last?.text ?? ""
        check(half.contains("本帧无键") && half.contains("私有偏移 (6.000, -2.500)") && half.contains("共 2 个偏移键"),
              "sampled midpoint is not labeled an authored private key")
        await vm.sendChat(inspect+" 第24帧")
        let exact=vm.chatMessages.last?.text ?? ""
        check(exact.contains("本帧键 (0.000, 0.000)") && exact.contains("实例 (28.000, 3.000)"),
              "explicit zero offset key remains distinguishable from inheritance")
        for bad in [key,remove.replacingOccurrences(of:"第24帧",with:"第23帧"),"角色引用节点偏移"+address+" 偏移9,-2"] {
            await vm.sendChat(bad)
            check(vm.project==keyed && vm.history.undoStack.count==1 && vm.pendingStudioReview==nil &&
                  LiveRigCreationTransport.packets.count==count,"refuse unchanged key, absent deletion and destructive static overwrite")
        }
        await vm.sendChat("角色引用节点键"+address+" 第48帧 偏移20,10")
        guard let add=vm.pendingStudioReview else { check(false,"no local third key");return }
        vm.finishStudioReview(add,apply:true)
        let three=vm.project
        let archive=FileManager.default.temporaryDirectory.appendingPathComponent("live-keys-\(UUID()).animuse-pack")
        defer { try? FileManager.default.removeItem(at:archive) }
        try ProjectPack.save(three,audioURL:nil,to:archive)
        let reopened=try ProjectPack.load(Data(contentsOf:archive)).0
        check(three==reopened && track(reopened).map(\.time)==[0,1,2] && shifted(reopened,36,Vec2(10,5)),
              "three native keys reopen with exact source and private interpolation")
        configure(.anthropic)
        let erased:[String:Any]=["preset":"link_rig_point_delete","target":"第一分身","switchTo":"爪部","to":0,"value":1,"from":24]
        LiveRigCreationTransport.agentSteps=try LiveRigCreationTransport.agentScript("link_rig_point_delete",erased,genericReadFirst:true)
        await vm.sendChat("Agent："+remove)
        guard let previewDelete=vm.pendingStudioReview else {
            check(false,"missing verified private delete: "+(vm.chatMessages.last?.text ?? ""));return
        }
        let deletedTrace=try LiveRigCreationTransport.lastResults(), after=previewDelete.proposed
        let receipt=deletedTrace.last ?? [:]
        check(deletedTrace.filter({ ($0["error"] as? String)?.contains("No verified completed edit") == true }).count==3 &&
              receipt["has_key"] as? Bool == false && receipt["key_count"] as? Int == 2 &&
              receipt["offset_x"] as? Double == 16 && receipt["offset_y"] as? Double == 2.5 &&
              shifted(after,24,Vec2(16,2.5)) && vm.project==three && previewDelete.initialTime==1,
              "Anthropic deletion must read the exact absent key plus the inherited interpolated pose")
        check(track(after)==[track(three)[0],track(three)[2]],"retains both neighboring keys and stable IDs")
        vm.finishStudioReview(previewDelete,apply:true)
        check(vm.project==after && vm.history.undoStack.count==3 && vm.lastStudioReceipt?.tools==["link_rig_point_delete"],
              "one reviewed deletion commits the verified copy")
        await vm.sendChat(follow)
        guard let clear=vm.pendingStudioReview else { check(false,"restore whole keyed anchor unavailable");return }
        check(clear.summary.joined().contains("全部 2 个偏移键") && track(clear.proposed).isEmpty &&
              shifted(clear.proposed,24,.zero),"restore explains all private keys, keeps other anchor and source intact")
        vm.finishStudioReview(clear,apply:false)
        check(vm.project==after && vm.history.undoStack.count==3,"cancel whole keyed-anchor restore writes nothing")
        vm.undo()
        check(vm.project==three,"undo restores the exact three-key track")
        vm.undo()
        check(vm.project==keyed,"undo restores seeded track")
        for frame in [24,0] {
            await vm.sendChat("角色引用节点删键"+address+" 第\(frame)帧")
            guard let cut=vm.pendingStudioReview else { check(false,"cannot delete private key at \(frame)");return }
            vm.finishStudioReview(cut,apply:true)
        }
        check(track(vm.project).isEmpty && shifted(vm.project,0,.zero) && shifted(vm.project,24,.zero) &&
              LinkedScenes.liveRigPointOffset(instance,sourceLayer:source.id,point:anchor,in:vm.project)==nil &&
              vm.imported.isEmpty && vm.exportRequests.isEmpty,"deleting the final key resumes source inheritance without file effects")
        if failures.count==failed {
            print("PASS reviewed live rig anchor timing: \(total-start) checks · actual chat, mock OpenAI and Anthropic, exact-frame proof, native editable geometry, zero keys, undo and pack reopen.")
        }
    }

    /// One command can animate a contour without granting the model a
    /// general-purpose batch. The two cubic handles deliberately get identical
    /// values at identical times: verification must distinguish their roles.
    @MainActor static func liveRigHandleBeats(in base:Project,source:Layer,instance:UUID,copy:UUID,sibling:UUID) async throws {
        let start = total, failed = failures.count
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let vm = AppModel(); vm.project = base
        vm.plannerKind = .cloud; vm.cloudModel = "rig-fixture"; vm.cloudProvider = .openAI
        vm.cloudAPIKey = "rig-fixture-token"; vm.cloudBaseURL = "https://example.invalid/v1"
        vm.animationAgentTestTransport = LiveRigCreationTransport.self
        LiveRigCreationTransport.packets = []
        let address = " 《第一分身》 原层《爪部》 形状0 "
        let prefix = "角色引用节点键" + address
        let beats = " 第12帧 偏移6,-4；第24帧 偏移-8,9; 第48帧 偏移0,0"
        let times = [12,24,48], values = [Vec2(6,-4),Vec2(-8,9),Vec2.zero]
        let quad = PointRef(shape:0,command:1,role:.controlIn)
        let c1 = PointRef(shape:0,command:2,role:.controlOut)
        let c2 = PointRef(shape:0,command:2,role:.controlIn)
        let id = "link_rig_point_key"
        let finish:Step = ("finish_task",["outcome":"complete","note":"逐键核对"])
        func fields(_ point:PointRef,_ preset:String) -> Object {
            ["preset":preset,"target":"第一分身","switchTo":"爪部","to":point.shape,"value":point.command,"shape":point.role.rawValue]
        }
        func key(_ point:PointRef,_ i:Int) -> Object {
            var item = fields(point,id)
            item["from"] = times[i]; item["x"] = values[i].x; item["y"] = values[i].y
            return item
        }
        func write(_ fields:Object) throws -> Step {
            let json = try JSONSerialization.data(withJSONObject:fields)
            return ("apply_edit",["action_json":String(decoding:json,as:UTF8.self)])
        }
        func read(_ point:PointRef,_ frame:Int) -> Step {
            ("inspect_rig_point",["instance":"第一分身","source":"爪部","shape":0,"command":point.command,
                                   "role":point.role.rawValue,"frame":frame])
        }
        func inspect(_ p:Project,_ point:PointRef,_ frame:Int) -> StudioWorkspaceReadback.RigPointSample? {
            .init(wrapper:"第一分身",original:"爪部",point:point,time:p.frameClock.seconds(frame),in:p)
        }
        func staged(_ calls:[Step],_ prompt:String) async -> StudioReview? {
            LiveRigCreationTransport.packets = []
            LiveRigCreationTransport.agentSteps = calls
            await vm.sendChat("Agent：" + prompt)
            check(LiveRigCreationTransport.packets.count == calls.count && LiveRigCreationTransport.agentSteps.isEmpty,
                  "every scripted call must be consumed before review: " + prompt)
            return vm.pendingStudioReview
        }
        let eight = (0..<8).map { "第\($0)帧 偏移\($0),-1" }.joined(separator:"；")
        let first = " 第12帧 偏移6,-4"
        for malformed in ["入柄2"+first+"；","入柄2"+first+"；；第24帧 偏移3,2",
                          "入柄2"+first+"；第6帧 偏移0,0","入柄2"+first+"；第12帧 偏移0,0",
                          "入柄2"+first+"；第24帧 偏移0,4097","入柄2"+first+"；第72帧 偏移3,2",
                          "入柄2"+first+"；出柄2 第24帧 偏移1,2","入柄2"+first+"；"+prefix+"出柄2 第24帧 偏移1,2",
                          "出柄1"+beats,"入柄3"+beats,"入柄0"+beats,"入柄2 "+eight+"；第8帧 偏移1,2"] {
            await vm.sendChat(prefix+malformed)
            check(vm.project == base && !vm.history.canUndo && vm.pendingStudioReview == nil &&
                  LiveRigCreationTransport.packets.isEmpty,"invalid or partial beat batch refuses atomically: "+malformed)
        }
        await vm.sendChat("只用本机，Agent："+prefix+"锚点1 "+eight)
        guard let offline = vm.pendingStudioReview else { check(false,"eight local beats missing");return }
        check(offline.plan.actions.map(\.from) == (0..<8).map(Double.init) && offline.summary.count == 8 &&
              vm.project == base && LiveRigCreationTransport.packets.isEmpty,"offline eight-beat anchor preview, no provider")
        vm.revision += 1;vm.finishStudioReview(offline,apply:true)
        check(vm.project == base && !vm.history.canUndo,"stale multi-beat review cannot commit even a prefix")

        var offset = fields(quad,"link_rig_point_offset");offset["x"] = 1.5;offset["y"] = -3
        let fixed = try LiveRigCreationTransport.agentScript("link_rig_point_offset",offset)
        guard let q = await staged(fixed,"角色引用节点偏移"+address+"入柄1 偏移1.5,-3") else {
            check(false,"quadratic offset inaccessible through Chat Completions");return
        }
        check(inspect(q.proposed,quad,24)?.offset == Vec2(1.5,-3) && vm.project == base &&
              q.summary.joined().contains("入柄命令 1"),"quadratic handle review before commit")
        vm.finishStudioReview(q,apply:true)
        let seeded = vm.project
        let firstCalls = try LiveRigCreationTransport.agentScript(id,key(c2,0))
        vm.cloudProvider = .anthropic
        let abort:Step = ("finish_task",["outcome":"blocked","note":"未完成"])
        let partial = Array(firstCalls.dropLast()) + [finish, abort]
        let declined = await staged(partial,prefix+"入柄2"+beats)
        let rejected = try LiveRigCreationTransport.lastResults()
        check(declined == nil && vm.project == seeded && vm.history.undoStack.count == 1 &&
              (rejected.last?["error"] as? String)?.contains("Complete all requested live-rig edits") == true,
              "one verified key is not permission to submit a prefix")
        var enter = Array(firstCalls.dropLast())
        enter += [try write(key(c2,1)),read(c2,24),try write(key(c2,2)),read(c2,48),finish]
        guard let inbound = await staged(enter,prefix+"入柄2"+beats) else {
            check(false,"Anthropic controlIn beats unavailable: "+(vm.chatMessages.last?.text ?? "")); return
        }
        check(inbound.plan.actions.map(\.from) == [12,24,48] && inbound.initialTime == 2 &&
              inbound.plan.actions.allSatisfy({ $0.shape == "controlIn" }) &&
              vm.project == seeded && inbound.summary.allSatisfy({ $0.contains("入柄命令 2") }),
              "review shows each authorized cubic C2 key before one commit")
        vm.finishStudioReview(inbound,apply:true)
        let inOnly = vm.project
        check(vm.history.undoStack.count == 2 && vm.lastStudioReceipt?.tools == [id,id,id] &&
              inspect(inOnly,c1,24)?.offset == nil,"C2 leaves C1 inherited at same command")
        try await liveRigPointDirectory(vm,source:source,goal:prefix+"出柄2"+beats)

        vm.cloudProvider = .openAI;vm.cloudBaseURL += "/responses"
        var runs = Array(firstCalls.prefix(while:{ $0.0 != "apply_edit" }))
        // A missing or malformed role, or a valid C2 key at exactly the right
        // frame and value, must all fail to verify C1. A later write cannot
        // hide an unread intermediate key.
        var omitted = read(c1,24);omitted.1.removeValue(forKey:"role")
        var unknown = read(c1,24);unknown.1["role"] = "in"
        runs += [try write(key(c1,1)),try write(key(c2,0)),try write(key(c1,0)),read(c1,12),finish]
        runs += [try write(key(c1,1)),try write(key(c1,2)),read(c1,48),read(c2,24),finish]
        runs += [("inspect_rig_points",["instance":"第一分身","source":"爪部","frame":24,"page":1]),finish]
        runs += [omitted,unknown,read(c1,36),finish,read(c1,24),finish]
        guard let outbound = await staged(runs,prefix+"出柄2"+beats) else {
            check(false,"Responses controlOut beats unavailable: "+(vm.chatMessages.last?.text ?? ""));return
        }
        let trace = try LiveRigCreationTransport.lastResults()
        let receipts = trace.compactMap { $0["verify_with_inspect_rig_point"] as? Object }
        let errors = trace.compactMap { $0["error"] as? String }
        check(receipts.compactMap({ $0["frame"] as? Int }) == times &&
              receipts.allSatisfy({ $0["role"] as? String == "controlOut" }) &&
              errors.filter({ $0.contains("supply a valid single action") }).count == 2 &&
              errors.filter({ $0.contains("Complete all requested live-rig edits") }).count == 1 &&
              errors.filter({ $0.contains("No verified completed edit") }).count == 3 &&
              errors.filter({ $0.contains("Unknown instance") }).count == 2,
              "Responses rejects reordered keys, role swaps, partial completion and unread beats")
        check(trace.contains(where:{ $0["role"] as? String == "controlIn" && $0["key_x"] as? Double == -8 &&
                    $0["key_y"] as? Double == 9 && $0["frame"] as? Int == 24 }) &&
              trace.last?["role"] as? String == "controlOut" && trace.last?["key_x"] as? Double == -8 &&
              trace.last?["key_y"] as? Double == 9 && trace.last?["key_count"] as? Int == 4,
              "an equal C2 value cannot satisfy the C1 address")
        let page = trace.first { $0["points"] != nil }
        let rows = page?["points"] as? [Object]
        check(page?["total"] as? Int == 7 && rows?.count == 6 &&
              rows?.last?["role"] as? String == "controlOut" && rows?.last?["key_count"] as? Int == 4,
              "Responses can discover the correct key count but the list does not verify a key")
        check(vm.project == inOnly && outbound.summary.count == 3 && outbound.initialTime == 2,
              "staged Responses batch has no unreviewed side effects")
        vm.finishStudioReview(outbound,apply:true)
        let final = vm.project
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("live-handles-\(UUID()).animuse-pack")
        defer { try? FileManager.default.removeItem(at:file) }
        try ProjectPack.save(final,audioURL:nil,to:file)
        let reloaded = try ProjectPack.load(Data(contentsOf:file)).0
        check(reloaded == final && reloaded.layer(source.id) == source && reloaded.layer(sibling) == base.layer(sibling) &&
              reloaded.bones == base.bones && vm.history.undoStack.count == 3 &&
              vm.lastStudioReceipt?.tools == [id,id,id],"all three curves reopen without source, sibling or bone edits")
        // Compare every pre-skin point to the independently animated source,
        // not just metadata, including the two existing anchor offsets.
        for f in 0..<72 {
            let t = final.frameClock.seconds(f), tick = Double(f)
            let d:Vec2
            if f <= 12 { d = values[0] * (tick / 12) }
            else if f <= 24 { d = values[0] + (values[1] - values[0]) * ((tick - 12) / 12) }
            else { d = values[1] * max(0,(48 - tick) / 24) }
            guard let vector = source.vectorArt(at:t,samplingPaint:false),
                  let copyArt = reloaded.layer(copy)?.vectorArt(at:t,samplingPaint:false) else {
                check(false,"missing reloaded geometry at \(f)"); return
            }
            let src = PointEditing.points(in:vector), dst = PointEditing.points(in:copyArt)
            check(src.count == dst.count && zip(src,dst).allSatisfy { a,b in
                let delta:Vec2
                if a.ref == quad { delta = Vec2(1.5,-3) }
                else if a.ref == c1 || a.ref == c2 { delta = d }
                else if a.ref.command == 1 { delta = Vec2(12,-5) }
                else if a.ref.command == 2 { delta = Vec2(-3,7) }
                else { delta = .zero }
                return a.ref == b.ref && (a.position + delta).distance(to:b.position) < 1e-7
            },"pack round trip: C1, C2, quadratic control and all anchors at frame \(f)")
        }
        let before = LiveRigCreationTransport.packets.count
        await vm.sendChat("检查角色引用节点"+address+"出柄2 第36帧")
        let note = vm.chatMessages.last?.text ?? ""
        check(note.contains("出柄命令 2") && note.contains("本帧无键") && note.contains("(-4.000, 4.500)") &&
              before == LiveRigCreationTransport.packets.count,"local C1 sample does not pretend to be authored")
        let remove = "link_rig_point_delete"
        var erasure = fields(c1,remove); erasure["from"] = 24
        let erase = try LiveRigCreationTransport.agentScript(remove,erasure)
        guard let cut = await staged(erase,"角色引用节点删键"+address+"出柄2 第24帧") else {
            check(false,"missing C1 key deletion");return
        }
        check(inspect(cut.proposed,c1,24)?.key == nil && inspect(cut.proposed,c2,24)?.key == values[1] &&
              inspect(cut.proposed,c1,24)?.keyCount == 3 && inspect(cut.proposed,c2,24)?.keyCount == 4,
              "delete only the addressed key, not the opposite handle")
        vm.finishStudioReview(cut,apply:true)
        let follow = "link_rig_point_follow"
        let clear = try LiveRigCreationTransport.agentScript(follow,fields(c2,follow))
        guard let reset = await staged(clear,"角色引用节点恢复跟随"+address+"入柄2") else {
            check(false,"missing C2 follow");return
        }
        check(inspect(reset.proposed,c2,24)?.offset == nil && inspect(reset.proposed,c1,24)?.keyCount == 3 &&
              reset.summary.joined().contains("解除该入柄的全部 4 个偏移键"),"follow targets only C2")
        vm.finishStudioReview(reset,apply:false)
        vm.undo();check(vm.project == final,"undo C1 deletion restores both roles")
        vm.undo();check(vm.project == inOnly,"single undo restores all three C1 beats together")
        vm.undo();check(vm.project == seeded,"single undo restores all three C2 beats together")
        vm.undo();check(vm.project == base && !vm.history.canUndo && vm.imported.isEmpty && vm.exportRequests.isEmpty,
                       "undo quadratic control, exact original restored, no file operations")
        if failures.count == failed {
            print("PASS reviewed live rig Bézier beats: \(total-start) checks · 72 frames · all three role addresses · local, mock Chat Completions/Messages/Responses · strict order, exact readback and one undo.")
        }
    }

    @MainActor static func liveRigPointDirectory(_ vm:AppModel,source:Layer,goal:String) async throws {
        typealias Object = [String:Any]
        let original = vm.project, count = LiveRigCreationTransport.packets.count
        let prompt = "检查角色引用节点 《第一分身》 原层《爪部》 第24帧"
        await vm.sendChat("Agent："+prompt)
        let first = vm.chatMessages.last?.text ?? ""
        check(first.contains("可编辑节点 7 个") && first.contains("第 1/2 页") && first.contains("形状0 入柄1") &&
              first.contains("形状0 入柄2") && first.contains("私有键 4 个") && first.contains("固定偏移") &&
              first.contains("形状0 出柄2") && !first.contains("出柄1") && !first.contains("锚点3"),
              "local discovery distinguishes inherited cubic controls, keyed C2 and static quadratic control")
        await vm.sendChat(prompt+" 第2页")
        let last = vm.chatMessages.last?.text ?? ""
        check(last.contains("第 2/2 页") && last.contains("形状0 锚点3") && !last.contains("出柄") &&
              !last.contains("入柄") && !last.contains("锚点4"),"last page contains line endpoint, not synthetic handles or close")
        await vm.sendChat(prompt+" 第3页")
        check(vm.chatMessages.last?.text.contains("页号超出") == true,"local page overflow")
        await vm.sendChat(prompt.replacingOccurrences(of:"第24帧",with:"第72帧 第1页"))
        check(vm.chatMessages.last?.text.contains("帧号超出") == true,"local sample out of bounds")
        check(vm.project == original && vm.pendingStudioHandoff == nil && vm.pendingStudioReview == nil &&
              vm.history.undoStack.count == 2 && LiveRigCreationTransport.packets.count == count,
              "listing even with Agent prefix is local and read-only")
        for tool in StudioWorkspace.rigPointTools {
            let prompt = StudioDirectory.items.first(where:{ $0.id == tool.rawValue })?.prompt ?? ""
            let actions = StudioWorkspace.literalRigPlan(prompt)?.actions ?? []
            check(!actions.isEmpty && actions.allSatisfy({ $0.preset == tool.rawValue }),"executable example for \(tool.rawValue)")
        }
        var stage = AnimationAgent.Stage(project:original,goal:goal,at:0)
        func call(_ a:Object) throws -> StudioToolCall {
            try StudioToolCall(id:"list",name:"inspect_rig_points",arguments:a)
        }
        let query:Object = ["instance":"第一分身","source":"爪部","frame":24,"page":1]
        let answer = try stage.read(call(query))
        let rows = answer["points"] as? [Object] ?? []
        let fields:Set<String> = ["shape","command","role","source_x","source_y","has_offset","key_count"]
        let encoded = try JSONSerialization.data(withJSONObject:answer)
        let text = String(decoding:encoded,as:UTF8.self)
        check(Set(answer.keys) == ["ok","frame","page","page_size","total","points"] && encoded.count < 2048 &&
              rows.count == 6 && rows.allSatisfy({ Set($0.keys) == fields }) &&
              !text.contains(source.id.uuidString) && !text.contains(source.name) && !text.contains("第一分身"),
              "point page returns bounded numbers and roles, no labels, IDs, media or paths")
        check(rows.last?["source_x"] as? Double == 38 && rows.last?["source_y"] as? Double == 2 &&
              rows.last?["role"] as? String == "controlOut" && rows.last?["has_offset"] as? Bool == false,
              "source position is evaluated at frame 24, independent of current playhead and copied animation")
        for override:Object in [["page":true],["page":0],["page":3],["page":0.5],["frame":false],
                                 ["frame":72],["frame":-1],["frame":0.5],["instance":"第二分身"],
                                 ["source":source.id.uuidString],["role":"anchor"]] {
            let result = try stage.read(call(query.merging(override) { _,new in new }))
            check(result["ok"] as? Bool == false && result["points"] == nil,"out-of-scope or malformed enumeration")
        }
        var redacted = AnimationAgent.Stage(project:original,goal:goal,at:0,keys:["第一分身"])
        let refused = try redacted.read(call(query))
        check(refused["ok"] as? Bool == false && refused["points"] == nil,"sensitive labels cannot be used to read a point page")
    }

}
#endif
