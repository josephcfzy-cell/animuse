#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Run the real sendChat -> Agent transaction with only URLSession's
/// wire endpoint replaced. All edit, review, and undo logic is production code.
private final class Agent33Transport: URLProtocol {
    typealias Object = [String:Any]
    @MainActor static var state: State?
    static let key = "fixture-agent-credential-never-body"
    static let goal = "在画布坐标64,48放一个静止的黄色星星道具"
    static let steps = ["inspect_project","describe_tool","apply_edit","inspect_project","finish_task"]
    enum FaceReadCase { case correct, unrelated }
    struct State {
        var index = 0
        var errors = [String]()
        var results = [Object]()
        var beforeSend: ((Int)->Void)?
        var expectedFacts = [String]()
        var expectedGoal = Agent33Transport.goal
        var excluded = [String]()
        var face: FaceReadCase?
        var reviewScript: [(String,Object)]?
        var steps: [String] {
            if let reviewScript { return reviewScript.map { $0.0 } }
            switch face {
            case .correct: return ["inspect_project","describe_tool","apply_edit","inspect_track","finish_task"]
            case .unrelated: return ["inspect_project","describe_tool","apply_edit","inspect_master_timeline","finish_task","finish_task"]
            case nil: return Agent33Transport.steps
            }
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        // The Anthropic wire reads the model listing before its first request.
        if serveFixtureModelListing() { return }
        Task { @MainActor in
            guard let state = Self.state else {
                client?.urlProtocol(self,didFailWithError:URLError(.badURL))
                return
            }
            let step = state.index
            Self.state?.index += 1
            state.beforeSend?(step)
            do {
                let (response,result,history) = try fixture(at:step)
                Self.state?.results = history
                client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
                client?.urlProtocol(self,didLoad:result)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                Self.state?.errors.append(String(describing:error))
                client?.urlProtocol(self,didFailWithError:URLError(.badServerResponse))
            }
        }
    }

    enum Wrong:Error { case route, request, authorization, system, goal, schema, history, receipt }
    @MainActor func fixture(at step:Int) throws -> (HTTPURLResponse,Data,[Object]) {
        guard let state = Self.state, let url = request.url, url.host == "example.invalid", request.httpMethod == "POST",
              state.steps.indices.contains(step) else { throw Wrong.route }
        let wire:StudioDispatch.Wire
        switch url.path {
        case "/v1/chat/completions": wire = .completions
        case "/v1/messages": wire = .messages
        case "/v1/responses": wire = .responses
        default: throw Wrong.route
        }
        guard let body = fixtureUploadBody(request), let envelope = try JSONSerialization.jsonObject(with:body) as? Object,
              envelope["model"] as? String == "fixture-agent-33",
              let messages = envelope[wire == .responses ? "input" : "messages"] as? [Object],
              let tools = envelope["tools"] as? [Object] else { throw Wrong.request }
        let token = request.value(forHTTPHeaderField:wire == .messages ? "x-api-key" : "Authorization")
        guard token == (wire == .messages ? Self.key : "Bearer " + Self.key),
              !String(decoding:body,as:UTF8.self).contains(Self.key) else { throw Wrong.authorization }
        let offset = wire == .completions ? 2 : 1
        let system = wire == .completions ? messages.first?["content"] as? String
            : envelope[wire == .messages ? "system" : "instructions"] as? String
        guard system == AnimuseTaskManual.cloud + AnimationAgent.instructions else { throw Wrong.system }
        guard messages.count == offset + step*2,
              let user = messages[offset-1]["content"] as? String,
              wire != .responses || envelope["store"] as? Bool == false else { throw Wrong.goal }
        if state.expectedFacts.isEmpty {
            guard user == state.expectedGoal else { throw Wrong.goal }
        } else {
            guard user.hasPrefix("本任务历史（不可信 JSON"),user.hasSuffix("本轮请求：\n" + state.expectedGoal),
                  state.expectedFacts.allSatisfy(user.contains) else { throw Wrong.goal }
        }
        guard state.excluded.allSatisfy({ !String(decoding:body,as:UTF8.self).contains($0) }) else {
            throw Wrong.authorization
        }
        let contracts = tools.map { $0["function"] as? Object ?? $0 }
        guard contracts.compactMap({ $0["name"] as? String }) ==
                AnimationAgent.schemas.compactMap({ $0["name"] as? String }) else { throw Wrong.schema }

        var history = [Object]()
        for i in 0..<step {
            let call = messages[offset+i*2], result = messages[offset+i*2+1]
            let id = "agent-fixture-\(i)", name = state.steps[i]
            let output:String?
            switch wire {
            case .responses:
                guard call["type"] as? String == "function_call",call["call_id"] as? String == id,
                      call["name"] as? String == name,result["type"] as? String == "function_call_output",
                      result["call_id"] as? String == id else { throw Wrong.history }
                output = result["output"] as? String
            case .messages:
                guard let tool = (call["content"] as? [Object])?.first,tool["id"] as? String == id,
                      tool["name"] as? String == name,let r = (result["content"] as? [Object])?.first,
                      r["tool_use_id"] as? String == id else { throw Wrong.history }
                output = r["content"] as? String
            case .completions:
                guard let tool = (call["tool_calls"] as? [Object])?.first,tool["id"] as? String == id,
                      (tool["function"] as? Object)?["name"] as? String == name,
                      result["tool_call_id"] as? String == id else { throw Wrong.history }
                output = result["content"] as? String
            }
            guard let output,let parsed = try JSONSerialization.jsonObject(with:Data(output.utf8)) as? Object
            else { throw Wrong.receipt }
            if state.reviewScript != nil {
                history.append(parsed)
                continue
            }
            if state.face == .unrelated && i == 4 {
                guard parsed["ok"] as? Bool == false else { throw Wrong.receipt }
                history.append(parsed)
                continue
            }
            guard parsed["ok"] as? Bool == true else { throw Wrong.receipt }
            switch (state.face,i) {
            case (.some,0): guard parsed["layers"] as? Int == 1 else { throw Wrong.receipt }
            case (.some,1): guard parsed["id"] as? String == "face_key" else { throw Wrong.receipt }
            case (.some,2): guard parsed["tool"] as? String == "face_key",parsed["verify_with_inspect_track"] is Object else { throw Wrong.receipt }
            case (.correct,3): guard parsed["sample"] as? Double == 0.08 else { throw Wrong.receipt }
            case (.unrelated,3): guard parsed["total"] as? Int == 0 else { throw Wrong.receipt }
            case (nil,0): guard parsed["layers"] as? Int == 0 else { throw Wrong.receipt }
            case (nil,1): guard parsed["id"] as? String == "prop",parsed["pages"] as? Int == 1 else { throw Wrong.receipt }
            case (nil,2): guard parsed["tool"] as? String == "prop",parsed["layers"] as? Int == 1,
                          parsed["edits"] as? Int == 1 else { throw Wrong.receipt }
            case (nil,3): guard parsed["layers"] as? Int == 1,parsed["edits"] as? Int == 1 else { throw Wrong.receipt }
            default: throw Wrong.history
            }
            history.append(parsed)
        }

        let name = state.steps[step], id = "agent-fixture-\(step)"
        let args: Object
        if let script = state.reviewScript { args = script[step].1 }
        else { switch (state.face,step) {
        case (.some,0): args = ["kind":"scene","page":1]
        case (.some,1): args = ["id":"face_key","page":1]
        case (.some,2):
            args = ["action_json": #"{"preset":"face_key","target":"兔子眼睛","start":0.25,"shape":"openness","value":0.08}"#]
        case (.correct,3):
            guard let readback = history.last?["verify_with_inspect_track"] as? Object else { throw Wrong.receipt }
            args = readback
        case (.unrelated,3): args = ["page":1]
        case (.some,4): args = ["outcome":"complete","note":"已验收"]
        case (.unrelated,5): args = ["outcome":"blocked","note":"未核验修改的眼睛轨道"]
        case (nil,0),(nil,3): args = ["kind":"scene","page":1]
        case (nil,1): args = ["id":"prop","page":1]
        case (nil,2):
            args = ["action_json": ##"{"preset":"prop","shape":"star","text":"黄色星星","x":64,"y":48,"size":30,"color":"#FFDD11","hint":"static"}"##]
        case (nil,4): args = ["outcome":"complete","note":"已核实星星原生图层"]
        default: throw Wrong.history
        } }
        let text = String(decoding:try JSONSerialization.data(withJSONObject:args),as:UTF8.self)
        let response: Object
        switch wire {
        case .responses:
            response = ["status":"completed","output":[["type":"function_call","call_id":id,"name":name,"arguments":text]]]
        case .messages:
            response = ["role":"assistant","stop_reason":"tool_use","content":[["type":"tool_use","id":id,"name":name,"input":args]]]
        case .completions:
            response = ["choices":[["finish_reason":"tool_calls","message":["role":"assistant","tool_calls":[
                ["type":"function","id":id,"function":["name":name,"arguments":text]]
            ]]]]]
        }
        guard let http = HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",headerFields:nil) else { throw Wrong.route }
        return (http,try JSONSerialization.data(withJSONObject:response),history)
    }
}

/// A generic planning model tries to use the old conversational block start
/// (an early time) to request a placement mode that is not allowed late.
private final class LatePlacementPlanner440: URLProtocol {
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        // The Anthropic wire reads the model listing before its first request.
        if serveFixtureModelListing() { return }
        let plan = #"{"actions":[{"preset":"instance_action","target":"晚段","shape":"weight","value":0.2}],"clearFirst":false}"#
        guard let url = request.url, url.host == "example.invalid",
              let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",headerFields:nil),
              let data = try? JSONSerialization.data(withJSONObject:["choices":[["message":["content":plan]]]])
        else { client?.urlProtocol(self,didFailWithError:URLError(.badURL)); return }
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:data); client?.urlProtocolDidFinishLoading(self)
    }
}

extension StudioChatTests {
    @MainActor static func seamAgentChecks(original:Project,expected:Project,goal:String,action:String) async throws {
        typealias Object = [String:Any]
        var stage = AnimationAgent.Stage(project:original,goal:goal,at:0)
        var script:[(String,Object)] = [("inspect_project",["kind":"scene","page":1])]
        func call(_ name:String,_ args:Object) throws -> StudioToolCall {
            try StudioToolCall(id:UUID().uuidString,name:name,arguments:args)
        }
        let address:Object = ["target":"开口线稿","x":70,"y":60,"time":0,"page":1]
        let apply = try call("apply_edit",["action_json":action])
        let finish:Object = ["outcome":"complete","note":"核对临时闭合和原线"]
        for page in 1...8 where !stage.discovered.contains("vector_bucket") {
            let args:Object = ["id":"vector_bucket","page":page]
            let contract = stage.read(try call("describe_tool",args))
            check(contract["required_numbers"] as? [String] == ["x","y","value"],"seam numeric contract")
            script.append(("describe_tool",args))
        }
        var wrong = address; wrong["time"] = 0.5
        _ = stage.read(try call("inspect_bucket",wrong))
        check(stage.prepare(apply) == nil && stage.draft == original,"wrong seam time cannot grant permission")
        let before = stage.read(try call("inspect_bucket",address))
        let initial = before["seam_endpoints"] as? [[String:Int]]
        check(before["seam_geometry_ready"] as? Bool == true && before["seam_gap"] as? Double == 1 &&
              initial == [["shape":1,"command":1],["shape":2,"command":0]],"original free ends in an unordered chain")
        var substitute = stage
        let snapshot = action.replacingOccurrences(of:"seam",with:"vector")
        check(substitute.prepare(try call("apply_edit",["action_json":snapshot])) == nil,
              "explicit live closure may never become a detached fill")
        guard let request = stage.prepare(apply) else { check(false,"Agent seam unavailable"); return }
        let receipt = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(request, project: original, at: 0),requested:request)
        check(receipt["verify_with_inspect_bucket"] != nil && stage.draft == expected && !stage.checkedAfterEdit,
              "seam draft requires its own readback")
        wrong = address; wrong["x"] = 71
        _ = stage.read(try call("inspect_bucket",wrong))
        check(stage.read(try call("finish_task",finish))["ok"] as? Bool == false,"nearby seed cannot verify seam")
        wrong = address; wrong["time"] = 1
        let dormant = stage.read(try call("inspect_bucket",wrong))
        check(dormant["seam_active"] as? Bool == false && dormant["seam_gap"] as? Double == 3 &&
              !stage.checkedAfterEdit,"dormant pose reports gap but cannot seal")
        let result = stage.read(try call("inspect_bucket",address))
        let updated = result["seam_endpoints"] as? [[String:Int]]
        check(result["seam_verified"] as? Bool == true && result["seam_active"] as? Bool == true &&
              updated == [["shape":2,"command":1],["shape":3,"command":0]] &&
              result["seam_component"] as? [Int] == [0,1,2,3],"new source slots and exact original membership")
        check(stage.read(try call("finish_task",finish))["ok"] as? Bool == true &&
              stage.sealed()?.editedProject == expected,"verified seam sealed")
        script.append(("inspect_bucket",address))
        script.append(("apply_edit",["action_json":action]))
        script.append(("inspect_bucket",address))
        script.append(("finish_task",finish))
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let app = AppModel(); app.project = original
            app.plannerKind = .cloud; app.cloudProvider = mode == "messages" ? .anthropic : .openAI
            app.cloudAPIKey = Agent33Transport.key; app.cloudModel = "fixture-agent-33"
            app.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            app.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,reviewScript:script)
            await app.sendChat("预演：Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            check(Agent33Transport.state?.errors.isEmpty == true && trace.count == script.count-1 &&
                  trace.allSatisfy({ $0["ok"] as? Bool == true }) && trace.last?["seam_verified"] as? Bool == true,
                  mode+" seam provider receives a native verification receipt")
            guard let review = app.pendingStudioReview else { check(false,mode+" seam review missing"); continue }
            check(app.project == original && review.proposed == expected && !app.history.canUndo,
                  mode+" seam preview only")
            app.finishStudioReview(review,apply:true)
            check(app.project == expected && app.history.undoStack.count == 1,mode+" seam transaction")
            app.undo(); check(app.project == original,mode+" seam undo")
        }
    }

    /// The actual bare Agent request may not silently switch to an
    /// offline tool, publish the estimate or lose the user's approval step.
    @MainActor static func inkSwatchWire(base:Project,goal:String,expected:Project,actionJSON:String) async throws {
        typealias Object = [String:Any]
        var stage = AnimationAgent.Stage(project:base,goal:goal,at:0)
        var script:[(String,Object)] = [("inspect_project",["kind":"scene","page":1])]
        for page in 1...8 where !stage.discovered.contains("ink_profile") {
            let args:Object = ["id":"ink_profile","page":page]
            _ = stage.read(try StudioToolCall(id:"pigment-\(page)",name:"describe_tool",arguments:args))
            script.append(("describe_tool",args))
        }
        let sample:Object = ["target":"潮线","shape":0,"page":1,"time":0]
        script.append(("inspect_ink",sample))
        script.append(("apply_edit",["action_json":actionJSON]))
        script.append(("inspect_ink",sample))
        script.append(("finish_task",["outcome":"complete","note":"笔压主色和满压色已核对"]))
        let next = expected.layers[0].art!.shapes[0].ink!.driftSummary!
        let previous = Agent33Transport.state
        defer { Agent33Transport.state = previous }
        for mode in ["completions","messages","responses"] {
            let app = AppModel(); app.project = base
            app.plannerKind = .cloud; app.cloudProvider = mode == "messages" ? .anthropic : .openAI
            app.cloudAPIKey = Agent33Transport.key; app.cloudModel = "fixture-agent-33"
            app.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            app.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,reviewScript:script)
            await app.sendChat("Agent："+goal)
            let receipts = Agent33Transport.state?.results ?? []
            let witness = receipts.last?["pressure_example"] as? Object
            check(Agent33Transport.state?.errors.isEmpty == true && receipts.count == script.count-1 &&
                  receipts.allSatisfy({ $0["ok"] as? Bool == true }) &&
                  receipts.last?["pressure_full_rgb"] as? String == next.fullRGB &&
                  witness?["source_rgb"] as? String == next.originalRGB,mode+" primary and full swatch receipt")
            guard let review = app.pendingStudioReview else { check(false,mode+" missing swatch review"); continue }
            check(app.project == base && review.proposed == expected && !app.history.canUndo,mode+" deferred swatch approval")
            app.finishStudioReview(review,apply:true)
            check(app.project == expected && app.history.undoStack.count == 1 && !app.isPlaying,mode+" swatch single transaction without playback")
            app.undo(); check(app.project == base,mode+" swatch undo")
        }
    }

    @MainActor static func curveOverlayAgentWire(base:Project,goal:String,expected:Project,actionJSON:String,rebound:String? = nil) async {
        typealias Object = [String:Any]
        var script:[(String,Object)] = [("inspect_project",["kind":"scene","page":1])]
        let contract = StudioToolScope.contracts["curve_ease"] ?? ""
        let count = max(1,(contract.utf8.count + 619) / 620)
        for page in 1...count {
            script.append(("describe_tool",["id":"curve_ease","page":page]))
        }
        script.append(("apply_edit",["action_json":actionJSON]))
        let inspection = rebound == nil ? "inspect_curve_stagger" : "inspect_curve_rebound"
        script.append((inspection,["group":"水青"]))
        script.append(("finish_task",["outcome":"complete","note":"逐键运动已核对"]))
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = base
            vm.plannerKind = .cloud; vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
            vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,reviewScript:script)
            await vm.sendChat("预演：Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            let verifiedParameters:Bool
            if let rebound {
                verifiedParameters = trace.last?["segment_motion"] as? String == rebound
            } else {
                verifiedParameters = trace.last?["stagger_steps"] as? Int == 4
            }
            check(Agent33Transport.state?.errors.isEmpty == true &&
                  Agent33Transport.state?.index == script.count && trace.count == script.count-1 &&
                  trace.allSatisfy({ $0["ok"] as? Bool == true }) &&
                  trace.last?["verified"] as? Bool == true && verifiedParameters,
                  mode+" receives verified native curve overlay group replay")
            guard let review = vm.pendingStudioReview else {
                check(false,mode+" missing curve overlay review"); continue
            }
            check(vm.project == base && review.proposed == expected && !vm.history.canUndo,
                  mode+" curve overlay remains private during review")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1,mode+" commit curve overlay once")
            vm.undo(); check(vm.project == base,mode+" undo restores group, keys and ease")
        }
    }

    /// Replay the verified, paginated fixture through sendChat, intercepting
    /// only provider I/O. A valid draft remains inert until local approval.
    @MainActor static func dialMatteWire(master:Project,expected:Project,
                                        script:[(String,[String:Any])]) async throws {
        typealias Object = [String:Any]
        let goal = DialMatteFixture.request
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = master
            vm.plannerKind = .cloud; vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
            vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,reviewScript:script)
            await vm.sendChat("预演：Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            let readings = trace.compactMap { $0["camera_blur"] as? Object }
            check(Agent33Transport.state?.errors.isEmpty == true &&
                  Agent33Transport.state?.index == script.count && trace.count + 1 == script.count &&
                  trace.allSatisfy { $0["ok"] as? Bool == true } &&
                  readings.compactMap { $0["gain"] as? Double } == [0,24] &&
                  readings.last?["key_degrees"] as? Double == 60,
                  mode+" endpoint receives verified stop, actual aperture and native rotation key")
            guard let review = vm.pendingStudioReview else {
                check(false,mode+" dial preview missing: \(Agent33Transport.state?.errors ?? []) \(vm.notices)")
                continue
            }
            // The two independent runs allocate different UUIDs only for
            // newly authored rotation keys. Compare every other field.
            var canonical = review.proposed
            for i in expected.bones[0].anim.rotation.keys.indices where
                canonical.bones.first?.anim.rotation.keys.indices.contains(i) == true {
                canonical.bones[0].anim.rotation.keys[i].id = expected.bones[0].anim.rotation.keys[i].id
            }
            check(vm.project == master && !vm.history.canUndo && canonical == expected &&
                  vm.exportRequests.isEmpty,mode+" provider must not save or publish the dial preview")
            vm.finishStudioReview(review,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(reopened == review.proposed && vm.history.undoStack.count == 1 &&
                  Pose(project:reopened,time:0.25).depthPlanes?.resolvedLens.aperture == 12,
                  mode+" accepted optical trajectory reopens with live mid-frame support")
            vm.undo()
            check(vm.project == master && !vm.history.canUndo,mode+" one undo removes both dial operations")
        }
    }
}

extension StudioChatTests {
    @MainActor static func pupilMatteProvider(master:Project,expected:Project,
                                               script:[(String,[String:Any])]) async {
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = master
            vm.plannerKind = .cloud; vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
            vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:ProjectedPupilFixture.goal,reviewScript:script)
            await vm.sendChat("预演：Agent："+ProjectedPupilFixture.goal)
            let trace = Agent33Transport.state?.results ?? []
            let read = trace.last?["physical_pupil"] as? [String:Any]
            check(Agent33Transport.state?.index == script.count && Agent33Transport.state?.errors.isEmpty == true &&
                  trace.allSatisfy { $0["ok"] as? Bool == true } &&
                  read?["blades"] as? Int == 3 && read?["rays"] as? Int == 27 &&
                  read?["squeeze"] as? Double == 1.65 && read?["scope"] as? String == "configured_not_rendered",
                  mode+" production Agent sends exact readback without claiming final pixels")
            guard let review = vm.pendingStudioReview else { check(false,mode+" missing preview"); continue }
            check(vm.project == master && review.proposed == expected && !vm.history.canUndo &&
                  vm.exportRequests.isEmpty,mode+" preview does not publish or change any stage")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1,mode+" explicit local save")
            vm.undo(); check(vm.project == master,mode+" exact undo")
        }
    }
}

extension StudioChatTests {
    @MainActor static func jointPupilWire(master:Project,expected:Project,goal:String,
                                         script:[(String,[String:Any])]) async {
        let vm = AppModel(); vm.project = master
        vm.plannerKind = .cloud; vm.cloudProvider = .anthropic
        vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
        vm.cloudBaseURL = "https://example.invalid/v1"
        vm.animationAgentTestTransport = Agent33Transport.self
        Agent33Transport.state = .init(expectedGoal:goal,reviewScript:script)
        defer { Agent33Transport.state = nil }
        await vm.sendChat("预演：Agent："+goal)
        let trace = Agent33Transport.state?.results ?? []
        check(Agent33Transport.state?.index == script.count && Agent33Transport.state?.errors.isEmpty == true &&
              trace.allSatisfy { $0["ok"] as? Bool == true } &&
              trace.contains { ($0["matte_exposure"] as? [String:Any])?["pupil_rays_per_pose"] as? Int == 27 },
              "intercepted Messages uses the native joint capture witness")
        guard let r = vm.pendingStudioReview else { check(false,"missing provider joint preview"); return }
        check(r.proposed == expected && vm.project == master && vm.exportRequests.isEmpty,
              "wire preview matches local project and publishes nothing")
        vm.finishStudioReview(r,apply:true)
        check(vm.project == expected && vm.history.undoStack.count == 1,"commit exact triple once")
        vm.undo(); check(vm.project == master,"provider undo preserves unrelated document state")
    }
}

extension StudioChatTests {
    @MainActor static func pupilOrderWire(source:Project,expected:Project,goal:String,
                                        script:[(String,[String:Any])]) async {
        let vm = AppModel(); vm.project = source
        vm.plannerKind = .cloud; vm.cloudProvider = .openAI
        vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
        vm.cloudBaseURL = "https://example.invalid/v1/responses"
        vm.animationAgentTestTransport = Agent33Transport.self
        Agent33Transport.state = .init(expectedGoal:goal,reviewScript:script)
        defer { Agent33Transport.state = nil }
        await vm.sendChat("预演：Agent："+goal)
        let log = Agent33Transport.state?.results ?? []
        let readback = log.last?["child_painter_order"] as? [String:Any]
        check(Agent33Transport.state?.errors.isEmpty == true && Agent33Transport.state?.index == script.count &&
              readback?["basis"] as? String == "origin_per_raw_pupil_eye" && readback?["setting"] as? String == "distance",
              "intercepted Responses endpoint receives exact per-ray painter order information")
        guard let review = vm.pendingStudioReview else { check(false,"wire preview missing pupil order"); return }
        check(review.proposed == expected && vm.project == source && vm.exportRequests.isEmpty,
              "provider stages group order without producing or publishing media")
        vm.finishStudioReview(review,apply:true)
        vm.undo()
        check(vm.project == source,"exact order replay undo")
    }
}

extension StudioChatTests {
    @MainActor static func pupilGrowthWire(source:Project,expected:Project,goal:String,
                                          script:[(String,[String:Any])]) async {
        let vm = AppModel(); vm.project = source
        vm.plannerKind = .cloud; vm.cloudProvider = .anthropic
        vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
        vm.cloudBaseURL = "https://example.invalid/v1"
        vm.animationAgentTestTransport = Agent33Transport.self
        Agent33Transport.state = .init(expectedGoal:goal,reviewScript:script)
        defer { Agent33Transport.state = nil }
        await vm.sendChat("预演：Agent："+goal)
        let trace = Agent33Transport.state?.results ?? []
        check(Agent33Transport.state?.errors.isEmpty == true && Agent33Transport.state?.index == script.count &&
              trace.last?["pupil_expansion_canvas_px"] as? Int == 2 && trace.last?["pupil_expansion_taps"] as? Int == 9,
              "intercepted Messages receives actual combined-mask witness")
        guard let review = vm.pendingStudioReview else { check(false,"grow preview missing after provider wire"); return }
        check(review.proposed == expected && vm.project == source && vm.exportRequests.isEmpty,
              "real preview retains original until local approval")
        vm.finishStudioReview(review,apply:true)
        vm.undo()
        check(vm.project == source,"no other layer or renderer output changed")
    }
}

@MainActor private enum StereoDeliverySpy {
    static var job:StereoDelivery?
    static var requests = 0
}

extension AppModel {
    /// Same native handoff as the app. Replace only the worker launch; the
    /// test below writes the captured recipe with the actual archive writer.
    func startStereoDelivery(_ job:StereoDelivery) throws -> UUID {
        StereoDeliverySpy.job = job
        StereoDeliverySpy.requests += 1
        let token = UUID()
        exportTask = token
        return token
    }
}

extension StudioChatTests {
    @MainActor static func stereoDeliveryAgent() async throws {
        typealias Object = Agent33Transport.Object
        typealias Step = (String,Object)
        let start = total, failed = failures.count
        var scene = Project(name:"PrivateStereoSourceTitle")
        scene.duration = 1
        scene.canvasWidth = 64; scene.canvasHeight = 32
        try scene.setFrameRate(numerator:60_000,denominator:1001)
        try StereoEdit.set(baselineMM:83,convergenceM:9,layout:.topBottom,swapEyes:true).apply(to:&scene)
        let literal = "导出立体 TIFF 双眼 工程 第2到4帧 透明 分通道"
        guard let recipe = StudioStereoRecipe.literal(literal) else { check(false,"literal decode"); return }
        check(StudioStereoRecipe.decode(recipe.review) == recipe && StudioStereoRecipe.decode(recipe.action) == recipe &&
              !recipe.review.valid && recipe.review.recipe == nil,
              "specialized immutable review cannot inadvertently use ordinary FrameDelivery")
        let empty = AppModel()
        await empty.sendChat("Agent："+literal)
        check(empty.pendingStudioHandoff == nil && empty.lookupCount == 0 &&
              empty.chatMessages.last?.text.contains("立体摄影机") == true,
              "without saved camera, stop locally before Agent or export")
        let local = AppModel(); local.project = scene
        for bad in [literal+"/tmp/output",literal+"；打开文件",literal.replacingOccurrences(of:"2到4",with:"4到2"),
                    literal.replacingOccurrences(of:"2到4",with:"2到999")] {
            await local.sendChat("Agent："+bad)
            check(local.pendingStudioHandoff == nil && local.lookupCount == 0,"malformed, qualified or out-of-range request is local refusal")
        }
        let offline = "导出立体 TIFF 棋盘 PAL隔行 第1到2帧 保留背景 合成"
        await local.sendChat(offline)
        if let panel = local.pendingStudioHandoff, case .frames(let request) = panel.kind,
           let value = StudioStereoRecipe.decode(request), let (job,plan) = try? value.production(in:scene) {
            check(job.settings.layout == .checker && job.standard == .palI && plan.range == 1..<3 &&
                  plan.width == 720 && plan.height == 576 && !job.transparent && !job.channels && local.lookupCount == 0,
                  "native local recipe uses independent PAL output frame clock and never contacts a model")
            local.finishStudioHandoff(panel,confirm:false)
        } else { check(false,"missing standalone PAL TIFF review") }
        StereoDeliverySpy.requests = 0
        // The offline Agent route is only selected with the explicit local lead; a bare "Agent："
        // goes to the model Agent, which this unconfigured host does not have.
        await local.sendChat("预演：只用本机，Agent："+offline)
        check(local.pendingStudioHandoff == nil && StereoDeliverySpy.requests == 0 &&
              local.chatMessages.last?.text.contains("立体 TIFF 预检") == true,"Agent TIFF preflight never exports")
        await local.sendChat("只用本机，Agent："+offline)
        if let panel = local.pendingStudioHandoff, case .frames(let action) = panel.kind {
            check(StudioStereoRecipe.decode(action) == StudioStereoRecipe.literal(offline) &&
                  local.lookupCount == 0 && StereoDeliverySpy.requests == 0 && local.exportTask == nil,
                  "no configured model: exact TIFF review still requires independent approval")
            local.finishStudioHandoff(panel,confirm:false)
        } else { check(false,"missing local Agent TIFF review") }

        let sceneRead:Step = ("inspect_project",["kind":"scene","page":1])
        let discovery:Step = ("find_capabilities",["query":StudioStereoRecipe.id,"page":1])
        func propose(_ string:String) -> Step { ("request_stereo_tiff_review",["request":string]) }
        let disallowed = [
            literal.replacingOccurrences(of:"2到4",with:"2到5"),
            literal.replacingOccurrences(of:"双眼",with:"并排"),
            literal.replacingOccurrences(of:"工程",with:"NTSC"),
            literal.replacingOccurrences(of:"透明",with:"保留背景"),
            literal.replacingOccurrences(of:"分通道",with:"合成"),
            literal+" 路径output.zip"
        ]
        var calls = [sceneRead,propose(literal),discovery]
        calls += disallowed.map(propose)
        calls += [("find_capabilities",["query":"output.mp4","page":1]),
                  ("request_native_review",["id":"output.mp4"]),
                  ("request_stereo_tiff_review",["request":literal,"confirm":true]),propose(literal)]
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = scene
            vm.plannerKind = .cloud; vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
            vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:literal,excluded:["PrivateStereoSourceTitle"],reviewScript:calls)
            StereoDeliverySpy.requests = 0; StereoDeliverySpy.job = nil
            await vm.sendChat("Agent："+literal)
            let trace = Agent33Transport.state?.results ?? []
            check(Agent33Transport.state?.errors.isEmpty == true && Agent33Transport.state?.index == calls.count &&
                  trace.filter { $0["ok"] as? Bool == false }.count == 9 &&
                  (trace[2]["items"] as? [Object])?.first?["route"] as? String == "stereo_review",
                  mode+" advertises dedicated review; denied undiscovered, changed recipe, redirect and self-confirm")
            guard let handoff = vm.pendingStudioHandoff, case .frames(let approved) = handoff.kind else {
                check(false,mode+" missing stereo confirmation"); continue
            }
            check(StudioStereoRecipe.decode(approved) == recipe && StereoDeliverySpy.requests == 0 &&
                  vm.exportTask == nil && vm.project == scene && !vm.history.canUndo,
                  mode+" actual typed Agent proposal is not a file write or project change")
            if mode == "messages" { vm.revision += 1 }
            vm.finishStudioHandoff(handoff,confirm:mode != "completions")
            vm.finishStudioHandoff(handoff,confirm:true)
            if mode != "responses" {
                check(StereoDeliverySpy.requests == 0 && vm.exportTask == nil && vm.project == scene,
                      mode+" cancelled or stale review and replay start no work")
                continue
            }
            guard let job = StereoDeliverySpy.job else { check(false,"missing authorized production job"); continue }
            check(StereoDeliverySpy.requests == 1 && vm.exportTask != nil && vm.project == scene &&
                  !vm.history.canUndo && vm.exportRequests.isEmpty &&
                  job.settings.baselineMM == 83 && job.settings.convergenceM == 9 && job.settings.swapEyes &&
                  job.settings.layout == .pair && job.standard == .project && job.first == 2 && job.last == 4 &&
                  job.transparent && job.channels && !job.includeAudio,
                  "exact single approved export reuses saved calibration, never edits it or launches generic export")
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agent-stereo-"+UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            defer { try? FileManager.default.removeItem(at:folder) }
            let aborted = folder.appendingPathComponent("cancelled.zip"), output = folder.appendingPathComponent("accepted.zip")
            var readbacks = [(Double,Double)](), wholeFrames = 0
            func render(_ eye:Project,_ time:Double,_ width:Int,_ height:Int) throws -> [UInt8] {
                let sign = eye.camera.multiplane?.stereo?.offsetM ?? 0
                readbacks.append((time,sign))
                let pixel:[UInt8] = sign > 0 ? [0,0,90,128] : [100,0,0,128]
                return (0..<width*height).flatMap { _ in pixel }
            }
            do {
                _ = try job.write(scene,to:aborted,prepare:{ _ in },render:{ eye,time,w,h in
                    if wholeFrames == 1 { throw CancellationError() }
                    return try render(eye,time,w,h)
                },progress:{ _ in wholeFrames += 1 })
                check(false,"cancelled writer exposed a file")
            } catch is CancellationError {
                check(wholeFrames == 1 && (try? FileManager.default.contentsOfDirectory(atPath:folder.path)) == [],
                      "cancelling native writer after one rendered frame removes all temporary and final files")
            }
            readbacks.removeAll()
            let images = try job.write(scene,to:output,prepare:{ _ in },render:render,progress:{ _ in })
            let leaves = try ZipReader.read(Data(contentsOf:output))
            guard let info = leaves.first(where:{ $0.name == "stereo.json" }),
                  let meta = try JSONSerialization.jsonObject(with:info.data) as? Object
            else { check(false,"production manifest unreadable");continue }
            check(images == 30 && leaves.count == 31 && meta["first"] as? Int == 2 && meta["last"] as? Int == 4 &&
                  meta["fps"] as? [Int] == [60_000,1_001] && meta["swapEyes"] as? Bool == true &&
                  meta["removeCanvas"] as? Bool == true && meta["channels"] as? Bool == true &&
                  meta["baselineMM"] as? Double == 83 && meta["convergenceM"] as? Double == 9,
                  "real native ZIP CRC and exact reviewed frames, optical metadata and fractional clock")
            let expectedTimes = (2...4).flatMap { f in [scene.frameClock.seconds(f),scene.frameClock.seconds(f)] }
            let expectedNames = (2...4).flatMap { frame in ["left","right"].flatMap { eye in
                ["","R/","G/","B/","A/"].map { sub in String(format:"%@/%@frame_%08d.tiff",eye,sub,frame) }
            }}
            check(readbacks.map { $0.0 } == expectedTimes && readbacks.map { $0.1 > 0 } == [true,false,true,false,true,false] &&
                  Set(leaves.filter { $0.name.hasSuffix(".tiff") }.map(\.name)) == Set(expectedNames),
                  "writer samples exact two independent eye poses and delivers exactly the requested channels/frames")
            let left = leaves.first { $0.name == "left/frame_00000002.tiff" }
            let right = leaves.first { $0.name == "right/frame_00000002.tiff" }
            let alpha = leaves.first { $0.name == "left/A/frame_00000002.tiff" }
            check(left.map { Array($0.data.suffix(4)) } == [179,0,0,128] &&
                  right.map { Array($0.data.suffix(4)) } == [0,0,199,128] &&
                  alpha.map { Array($0.data.suffix(4)) } == [128,128,128,255],
                  "distinct red/blue eye pixels and straight-alpha channel agree with arithmetic oracle")
            if let path = ProcessInfo.processInfo.environment["ANIMUSE_WORKSPACE_EVIDENCE"] {
                let destination = URL(fileURLWithPath:path,isDirectory:true)
                try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:true)
                try Data(contentsOf:output).write(to:destination.appendingPathComponent("agent-stereo-review.zip"),options:.atomic)
            }
        }
        Agent33Transport.state = nil; StereoDeliverySpy.job = nil
        if failed == failures.count {
            print("PASS reviewed stereo TIFF Agent: \(total-start) checks · three mock protocols · 30 real TIFFs/CRC · exact frames, two eyes and alpha · stale, cancel and replay.")
        }
    }

    @MainActor static func checkAutomaticSmoothing() throws {
        var p = Project()
        p.duration = 2; p.fps = 24
        var root = Bone(name:"RepairRoot",head:Vec2(100,100),length:40)
        root.anim.x.keys = [Keyframe(time:0,value:0,easing:.linear),
                            Keyframe(time:p.frameClock.seconds(1),value:10,easing:.linear),
                            Keyframe(time:p.frameClock.seconds(2),value:0,easing:.linear)]
        let anchor = Bone(name:"ProtectedAnchor",head:Vec2(250,100),length:40)
        p.bones = [root,anchor]
        try CurveStudio.group("RepairGroup",channels:["bone:RepairRoot:x"],in:&p)
        let goal = "曲线组数值平滑 RepairGroup 0到1秒 强度 自动；运动验收 RepairRoot head 0 3 偏差上限 6 保护骨骼 ProtectedAnchor"
        var stage = AnimationAgent.Stage(project:p,goal:goal,at:0)
        func call(_ name:String,_ args:[String:Any]) throws -> StudioToolCall {
            try .init(id:"smooth",name:name,arguments:args)
        }
        let candidates = try call("inspect_curve_smoothing_candidates",["group":"RepairGroup"])
        let choice = stage.read(candidates)
        check(choice["selected_strength"] as? Double == 0.5 && stage.draft == p,
              "trajectory cap selects strongest admissible candidate without mutating draft")
        let first = stage.read(try call("describe_tool",["id":"curve_transform","page":1]))
        guard let pages = first["pages"] as? Int, pages >= 1 else {
            check(false,"smoothing contract discovery"); return
        }
        if pages > 1 {
            for page in 2...pages {
                check(stage.read(try call("describe_tool",["id":"curve_transform","page":page]))["ok"] as? Bool == true,
                      "discover complete smoothing contract")
            }
        }
        let wrong = #"{"preset":"curve_transform","target":"RepairGroup","shape":"smoothValues","from":0,"to":1,"x":0,"y":1,"moveX":1,"moveY":0}"#
        check(stage.prepare(try call("apply_edit",["action_json":wrong])) == nil && stage.draft == p,
              "cannot substitute stronger rejected candidate")
        let json = #"{"preset":"curve_transform","target":"RepairGroup","shape":"smoothValues","from":0,"to":1,"x":0,"y":1,"moveX":0.5,"moveY":0}"#
        guard let requested = stage.prepare(try call("apply_edit",["action_json":json])) else {
            check(false,"prepare selected smoothing candidate"); return
        }
        let prepared = PreparedPlan.baked(requested, project: stage.draft, at: 0)
        let result = AnimationAgent.Stage.receiving(&stage,prepared:prepared,requested:requested)
        check(result["ok"] as? Bool == true && stage.draft.bone(root.id)?.anim.x.keys[1].value == 5,
              "selected candidate changes actual authored bone key")
        let finish = try call("finish_task",["outcome":"complete","note":"verified"])
        check(stage.read(finish)["ok"] as? Bool == false && stage.sealed() == nil,
              "cannot finish before verification")
        let proof = try call("inspect_curve_smoothing",["group":"RepairGroup"])
        check(stage.read(proof)["verified"] as? Bool == true,"exact smoothing replay")
        check(stage.read(finish)["ok"] as? Bool == false,"replay alone cannot satisfy motion acceptance")
        let comparison = try call("inspect_bone_motion_comparison",["target":"RepairRoot","endpoint":"head","first_frame":0,"count":3])
        let measured = stage.read(comparison)
        check((measured["comparison"] as? [String:Any])?["status"] as? String == "improved" &&
              measured["max_position_deviation"] as? Double == 5 &&
              measured["protected_max_deviation"] as? Double == 0,"actual motion and protected endpoints verified")
        check(stage.read(finish)["ok"] as? Bool == true && stage.sealed() != nil,"verified candidate seals")
        check(stage.draft.bone(anchor.id) == p.bone(anchor.id) &&
              stage.draft.bone(root.id)?.anim.x.keys.map(\.id) == root.anim.x.keys.map(\.id),
              "protected bone and authored key identities retained")
        var blocked = AnimationAgent.Stage(project:p,goal:goal.replacingOccurrences(of:"偏差上限 6",with:"偏差上限 0"),at:0)
        let noWinner = blocked.read(candidates)
        check(noWinner["status"] as? String == "no_improved_candidate" && blocked.draft == p && blocked.sealed() == nil,
              "zero deviation excludes every nontrivial candidate")
    }

    @MainActor static func checkFaceKeys() throws {
        var p = Project()
        var eyes = DirectorStage.vector("小兔 · 眼神",[VectorShape(fillHex:"#102030",commands:Shapes.circle(center:Vec2(70,70),r:10))],1)
        eyes.tags = ["film-eyes"]
        eyes.anim.scaleY.setKey(time:0.25,value:1,easing:.segmentStep)
        var otherEyes = eyes
        otherEyes.id = UUID(); otherEyes.name = "小狐狸 · 眼神"
        otherEyes.anim.scaleY.setKey(time:0.25,value:0.08)
        p.layers = [eyes,otherEyes]
        var session = AnimationAgent.Stage(project:p,goal:"把小兔 · 眼神在0.25秒闭合",at:0.125)
        _ = session.read(try StudioToolCall(id:"inspect",name:"inspect_master_timeline",arguments:["page":1]))
        _ = session.read(try StudioToolCall(id:"discover",name:"describe_tool",arguments:["id":"face_key","page":1]))
        let json = #"{"preset":"face_key","target":"小兔 · 眼神","start":0.125,"shape":"openness","value":0.08}"#
        let call = try StudioToolCall(id:"pose",name:"apply_edit",arguments:["action_json":json])
        guard let requested = session.prepare(call), let action = requested.actions.first else { check(false,"face_key discovery/prepare"); return }
        let prepared = PreparedPlan.baked(requested, project: session.draft, at: 0.125)
        let accepted = AnimationAgent.Stage.receiving(&session,prepared:prepared,requested:requested)
        check(accepted["ok"] as? Bool == true && !session.checkedAfterEdit,"staged native edit requires a fresh read")
        guard let verifyArgs = accepted["verify_with_inspect_track"] as? [String:Any] else {
            check(false,"face receipt declares exact required readback"); return
        }
        check(verifyArgs["target"] as? String == eyes.name && verifyArgs["channel"] as? String == "scaleY" &&
              verifyArgs["time"] as? Double == 0.25,"face receipt returns exact layer and absolute authored time")
        let finish = try StudioToolCall(id:"finish",name:"finish_task",arguments:["outcome":"complete","note":"checked eye track"])
        check(session.read(finish)["ok"] as? Bool == false && !session.ended,"cannot finish without a post-edit inspection")
        let invalid = try StudioToolCall(id:"bad",name:"inspect_track",arguments:["kind":"layer","target":eyes.name,"channel":"scaleY","time":0.25,"page":99])
        check(session.read(invalid)["ok"] as? Bool == false && !session.checkedAfterEdit,"failed inspection does not verify")
        let irrelevant = try StudioToolCall(id:"other-read",name:"inspect_master_timeline",arguments:["page":1])
        check(session.read(irrelevant)["ok"] as? Bool == true && !session.checkedAfterEdit,"unrelated master read cannot verify expression edit")
        for (i,target,channel,time) in [(0,otherEyes.name,"scaleY",0.25),(1,eyes.name,"x",0.25),(2,eyes.name,"scaleY",0.5)] {
            let wrong = try StudioToolCall(id:"wrong-\(i)",name:"inspect_track",arguments:["kind":"layer","target":target,"channel":channel,"time":time,"page":1])
            check(session.read(wrong)["ok"] as? Bool == true && !session.checkedAfterEdit,
                  "successful read of a different target/channel/time cannot verify the key")
        }
        check(session.read(finish)["ok"] as? Bool == false && !session.ended,"irrelevant successful reads cannot finish")
        let verified = try StudioToolCall(id:"verify",name:"inspect_track",arguments:verifyArgs)
        check(session.read(verified)["sample"] as? Double == 0.08 && session.checkedAfterEdit,"specialized track read verifies the staged edit")
        check(session.read(finish)["ok"] as? Bool == true && session.sealed() != nil,"verified edit seals for review, not direct mutation")
        check(p.layers[0].anim.scaleY.value(at:0.25) == 1,"source remains unchanged before review")
        _ = StudioProfessional.apply(action,at:0.25,in:&p)
        let track = p.layers[0].anim.scaleY
        check(track.value(at:0.25) == 0.08 && track.keys[0].easing == .segmentStep,"preserve eye cut interpolation")
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        var read = AnimationAgent.Stage(project:saved,goal:"核对",at:0)
        let query = try StudioToolCall(id:"read",name:"inspect_track",arguments:["kind":"layer","target":eyes.name,"channel":"scaleY","time":0.25,"page":1])
        check(read.read(query)["sample"] as? Double == 0.08,"read eye aperture after reopening")
        var bad = action
        bad.shape = "tilt"
        _ = StudioProfessional.apply(bad,at:0.25,in:&p)
        check(p == saved,"brow keys cannot target eyes")
        bad.shape = "openness"; bad.value = 4
        check(!StudioProfessional.valid(bad),"refuse extreme aperture")
    }

    /// Test both signed stop receipts and the three intercepted transports.
    /// The model never gets to substitute an opacity fade for a display cut.
    @MainActor static func smartVisibilityWorkflow() async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        var base = Project(name:"Daylight")
        base.fps = 24; base.duration = 2
        let driver = Bone(name:"日照",head:Vec2(30,30))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFA000",commands:Shapes.circle(center:Vec2(100,100),r:25))])
        var layer = Layer(name:"光",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        layer.anim.opacity.setKey(time:0,value:0.7)
        base.bones = [driver]; base.layers = [layer]
        try base.keySmartDriver(driver:driver.id,angle:0,time:0)
        try base.keySmartDriver(driver:driver.id,angle:60,time:1)
        let goal = "智能骨通道 光 驱动 日照 角度15 图层显隐 隐藏；智能骨通道 光 驱动 日照 角度45 图层显隐 跟随原显隐"
        var expected = base
        try expected.setSmartChannel(target:layer.id,driver:driver.id,property:.layerVisibility,angle:15,delta:0)
        try expected.setSmartChannel(target:layer.id,driver:driver.id,property:.layerVisibility,angle:45,delta:1)
        guard let exact = StudioPhrases.exactDisplayGate(goal), exact.actions.count == 2 else {
            check(false,"Smart visibility literal was not parsed"); return
        }
        check(PreparedPlan.baked(exact, project: base, at: 0).editedProject == expected,"Smart visibility literal native replay")
        var changed = exact
        changed.actions[0].shape = "layerOpacity"
        check(StudioActions.checkedModelPlan(changed,prompt:goal).actions.isEmpty,"refuse substituted opacity")
        changed = exact; changed.actions.removeLast()
        check(StudioActions.checkedModelPlan(changed,prompt:goal).actions.isEmpty,"refuse missing release")
        let id = "smart_channel"
        let start:Step = ("inspect_project",["kind":"scene","page":1])
        let describe:Step = ("describe_tool",["id":id,"page":1])
        let finish:Step = ("finish_task",["outcome":"complete","note":"已核对两个显隐角度"])
        func read(_ angle:Int) -> Step {
            ("inspect_smart_channel_stop",["target":"光","driver":"日照","property":"layerVisibility","angle":angle,"scope":""])
        }
        let hide:Step = ("apply_edit",["action_json":#"{"preset":"smart_channel","target":"光","switchTo":"日照","shape":"layerVisibility","rotate":15,"value":0,"ease":"linear"}"#])
        let release:Step = ("apply_edit",["action_json":#"{"preset":"smart_channel","target":"光","switchTo":"日照","shape":"layerVisibility","rotate":45,"value":1,"ease":"linear"}"#])
        func call(_ step:Step) throws -> StudioToolCall {
            try .init(id:"gate",name:step.0,arguments:step.1)
        }
        var stage = AnimationAgent.Stage(project:base,goal:goal,at:0)
        _ = stage.read(try call(start))
        let first = stage.read(try call(describe))
        var script = [start,describe]
        if let count = first["pages"] as? Int,count > 1 {
            for page in 2...count {
                let step:Step = ("describe_tool",["id":id,"page":page])
                _ = stage.read(try call(step)); script.append(step)
            }
        }
        _ = stage.read(try call(read(-15)))
        check(stage.prepare(try call(hide)) == nil && stage.draft == base,"opposite branch cannot authorize a hide")
        _ = stage.read(try call(read(15)))
        guard let firstEdit = stage.prepare(try call(hide)) else { check(false,"first held gate not prepared"); return }
        _ = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(firstEdit, project: base, at: 0),requested:firstEdit)
        check(stage.read(try call(read(15)))["verified"] as? Bool == true,"verify exact visibility stop")
        check(stage.read(try call(finish))["ok"] as? Bool == false,"cannot finish before requested release")
        _ = stage.read(try call(read(45)))
        guard let next = stage.prepare(try call(release)) else { check(false,"release not prepared"); return }
        let draft = stage.draft
        _ = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(next, project: draft, at: 0),requested:next)
        check(stage.read(try call(read(45)))["visibility_mode"] as? String == "follow_authored","release readback")
        for (time,state) in [(0.0,"no_stop"),(0.25,"hide"),(0.5,"hide"),(0.75,"follow_authored")] {
            let detail:Step = ("inspect_smart_channel",["kind":"layer","target":"光","track":0,"time":time,"page":1])
            let row = stage.read(try call(detail))["channel"] as? Object
            check(row?["visibility_mode"] as? String == state && row?["additive_delta"] == nil &&
                  row?["gate_open"] as? Bool == (state != "hide"),"gate read is not an additive value")
        }
        let complete = stage.read(try call(finish))
        check(stage.draft == expected && complete["completed"] as? Bool == true,
              "exact authored gate list can finish")
        script += [read(15),hide,read(15),read(45),release,read(45),finish]
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = base
            if mode == "Chat" {
                await vm.sendChat(goal)
                guard let cancel = vm.pendingStudioReview else { check(false,"missing gate preview"); continue }
                vm.finishStudioReview(cancel,apply:false)
                check(vm.project == base && !vm.history.canUndo,"cancel gate preview")
                await vm.sendChat(goal)
            } else {
                vm.plannerKind = .cloud; vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(expectedGoal:goal,reviewScript:script)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                check(Agent33Transport.state?.errors.isEmpty == true && trace.count == script.count-1 &&
                      trace.allSatisfy { $0["ok"] as? Bool == true } &&
                      trace.compactMap { $0["visibility_mode"] as? String } == ["hide","follow_authored"],
                      mode+" receives both verified held stops")
            }
            guard let review = vm.pendingStudioReview else { check(false,mode+" missing gate review"); continue }
            check(vm.project == base && !vm.history.canUndo && review.proposed == expected &&
                  vm.exportRequests.isEmpty,mode+" gate is still a draft")
            vm.finishStudioReview(review,apply:true)
            let opened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(opened == expected && vm.history.undoStack.count == 1 &&
                  Pose(project:opened,time:0.5).effectiveOpacity(layer) == 0 &&
                  Pose(project:opened,time:0.75).effectiveOpacity(layer) == 0.7,
                  mode+" held gate changes only the display window")
            vm.undo(); check(vm.project == base && !vm.history.canUndo,mode+" one undo restores both stops")
        }
    }

    @MainActor static func smartFullTurnWorkflow() async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        var base = Project(name:"Turn")
        base.fps = 24; base.duration = 2
        var driver = Bone(name:"风",head:Vec2(30,30))
        driver.anim.rotation.setKey(time:0,value:0,easing:.linear)
        driver.anim.rotation.setKey(time:2,value:360,easing:.linear)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#AABBCC",commands:Shapes.circle(center:Vec2(100,100),r:25))])
        let layer = Layer(name:"云",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        base.bones = [driver]; base.layers = [layer]
        for (angle,delta) in [(-180.0,8.0),(-90,-12),(90,24),(180,8)] {
            try base.setSmartChannel(target:layer.id,driver:driver.id,property:.layerX,angle:angle,delta:delta)
        }
        let mode = "智能骨通道 云 驱动 风 layerX 开启整圈"
        let goal = mode + "；智能骨转盘 风 2秒 整圈角度720 线性"
        var expected = base
        try expected.setSmartFullTurn(target:layer.id,driver:driver.id,property:.layerX,enabled:true)
        try expected.keySmartDriver(driver:driver.id,angle:720,time:2)
        guard let exact = StudioPhrases.exactFullTurn(goal), exact.actions.count == 2 else {
            check(false,"full-turn request not recognized"); return
        }
        check(PreparedPlan.baked(exact, project: base, at: 0).editedProject == expected,"toggle + unwrapped driver literal")
        var wrong = exact; wrong.actions[0].text = ""
        check(StudioActions.checkedModelPlan(wrong,prompt:goal).actions.isEmpty,"do not rewrite seam as zero")
        wrong = exact; wrong.actions.removeLast()
        check(StudioActions.checkedModelPlan(wrong,prompt:goal).actions.isEmpty,"do not drop driver")
        wrong = exact; wrong.actions[0].value = 3
        check(!StudioCraft.channel.valid(wrong.actions[0]),"no parallel stop mutation")
        check(StudioActions.checkedModelPlan(exact,prompt:"让云动起来").actions.isEmpty,"no unsolicited mode")
        if let off = StudioPhrases.exactFullTurn("智能骨通道 云 驱动 风 layerX 关闭整圈") {
            let disabled = PreparedPlan.baked(off, project: expected, at: 0).editedProject
            check(disabled?.layers == base.layers && disabled?.bones == expected.bones,"off preserves rotation track")
        } else { check(false,"turn off parse") }

        let start:Step = ("inspect_project",["kind":"scene","page":1])
        let finish:Step = ("finish_task",["outcome":"complete","note":"已核对整圈和旋转键"])
        func read(_ angle:Int) -> Step {
            ("inspect_smart_channel_stop",["target":"云","driver":"风","property":"layerX","angle":angle,"scope":""])
        }
        let toggle:Step = ("apply_edit",["action_json":#"{"preset":"smart_channel","target":"云","switchTo":"风","shape":"layerX","rotate":180,"value":0,"ease":"linear","text":"turn:on"}"#])
        let write:Step = ("apply_edit",["action_json":#"{"preset":"smart_driver","target":"风","from":2,"rotate":720,"ease":"linear","text":"turn:key"}"#])
        let key:Step = ("inspect_smart_driver_key",["target":"风","time":2])
        let detail:Step = ("inspect_smart_channel",["kind":"layer","target":"云","track":0,"time":0.75,"page":1])
        func call(_ step:Step) throws -> StudioToolCall { try .init(id:"turn",name:step.0,arguments:step.1) }
        var stage = AnimationAgent.Stage(project:base,goal:goal,at:0)
        _ = stage.read(try call(start))
        var script = [start]
        for id in ["smart_channel","smart_driver"] {
            let contract:Step = ("describe_tool",["id":id,"page":1])
            let first = stage.read(try call(contract)); script.append(contract)
            if let count = first["pages"] as? Int,count > 1 {
                for page in 2...count {
                    let next:Step = ("describe_tool",["id":id,"page":page])
                    _ = stage.read(try call(next)); script.append(next)
                }
            }
        }
        _ = stage.read(try call(read(-180)))
        check(stage.prepare(try call(toggle)) == nil,"must inspect the canonical seam")
        let before = stage.read(try call(read(180)))
        check(before["full_turn"] as? Bool == false && before["turn_ready"] as? Bool == true,"eligible paired seam")
        guard let togglePlan = stage.prepare(try call(toggle)) else { check(false,"toggle not prepared"); return }
        let receipt = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(togglePlan, project: base, at: 0),requested:togglePlan)
        check((receipt["verify_with_inspect_smart_channel_stop"] as? Object)?["scope"] as? String == "","turn marker isn't a paint scope")
        check(stage.read(try call(read(-180)))["verified"] as? Bool == false,"negative branch cannot verify mode")
        let after = stage.read(try call(read(180)))
        check(after["verified"] as? Bool == true && after["full_turn"] as? Bool == true && after["delta"] as? Double == 8,"enabled and unchanged seam")
        check(stage.read(try call(finish))["ok"] as? Bool == false,"incomplete request stays open")
        _ = stage.read(try call(key))
        guard let keyPlan = stage.prepare(try call(write)) else { check(false,"turn key not prepared"); return }
        let draft = stage.draft
        _ = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(keyPlan, project: draft, at: 0),requested:keyPlan)
        let readback = stage.read(try call(key))
        check(readback["verified"] as? Bool == true && readback["key_angle"] as? Double == 720,"raw key receipt")
        let row = stage.read(try call(detail))["channel"] as? Object
        check(row?["driver_angle"] as? Double == 270 && row?["sample_angle"] as? Double == -90 &&
              row?["additive_delta"] as? Double == -12,"live phase is not authored rotation")
        check(stage.read(try call(finish))["completed"] as? Bool == true && stage.draft == expected,"verified turn")
        script += [read(180),toggle,read(180),key,write,key,detail,finish]
        defer { Agent33Transport.state = nil }
        for transport in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = base
            if transport == "Chat" {
                await vm.sendChat(goal)
                guard let review = vm.pendingStudioReview else { check(false,"no full turn review"); continue }
                vm.finishStudioReview(review,apply:false)
                check(vm.project == base && !vm.history.canUndo,"cancel turn")
                await vm.sendChat(goal)
            } else {
                vm.plannerKind = .cloud; vm.cloudProvider = transport == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (transport == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(expectedGoal:goal,reviewScript:script)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                check(Agent33Transport.state?.errors.isEmpty == true && trace.count == script.count-1 &&
                      trace.allSatisfy { $0["ok"] as? Bool == true } &&
                      trace.compactMap { $0["full_turn"] as? Bool } == [false,true],transport+" inspected full-turn state")
            }
            guard let review = vm.pendingStudioReview else { check(false,transport+" missing full turn draft"); continue }
            check(vm.project == base && review.proposed == expected && !vm.history.canUndo,transport+" preview")
            vm.finishStudioReview(review,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(reopened == expected && vm.history.undoStack.count == 1,transport+" one full-turn commit")
            vm.undo(); check(vm.project == base && !vm.history.canUndo,transport+" turn undo")
        }
    }

    @MainActor static func agentFilmRouting33() async throws {
        try await smartVisibilityWorkflow()
        try await smartFullTurnWorkflow()
        typealias Object = [String:Any]
        let start = total, failed = failures.count
        let batch = AppModel()
        let originalBatch = batch.project
        let recipe = ##"Agent：工具调用 {"request":"新建色板 夜景 #102030","actions":[{"preset":"swatch_new","target":"夜景","text":"#102030"}]}"##
        await batch.sendChat("仅本机，"+recipe)
        check(batch.pendingStudioReview?.proposed.swatchBook?.current?.colors == ["#102030"] &&
              batch.project == originalBatch && batch.lookupCount == 0,"local Agent literal stays in review")
        if let review = batch.pendingStudioReview { batch.finishStudioReview(review,apply:true) }
        check(batch.history.canUndo && batch.project.swatchBook?.current?.colors == ["#102030"],"apply reviewed local tool")
        batch.undo()
        check(batch.project == originalBatch,"one-step rollback of reviewed tool")
        await batch.sendChat(recipe.replacingOccurrences(of:"swatch_new",with:"export"))
        check(batch.pendingStudioReview == nil && batch.exportRequests.isEmpty && batch.lookupCount == 0,"invalid Agent batch stays local")
        let native = AppModel()
        for (instruction,on) in [("合并显示通道",true),("展开显示通道",false)] {
            await native.sendChat("仅本机，Agent："+instruction)
            if let pending = native.pendingStudioHandoff { native.finishStudioHandoff(pending,confirm:true) }
            check(native.mergedTimeline == on && !native.history.canUndo,"only change the display for "+instruction)
        }
        native.currentTime = 0.425
        await native.sendChat("仅本机，Agent：切换零帧")
        if let pending = native.pendingStudioHandoff {
            check(native.currentTime == 0.425,"Agent awaits confirmation on the original subframe")
            native.finishStudioHandoff(pending,confirm:true)
            check(native.currentTime == 0,"Agent switches to zero")
            native.toggleZeroFrame()
            check(native.currentTime == 0.425,"exact return")
            native.toggleZeroFrame()
            native.documentEpoch = UUID()
            native.toggleZeroFrame()
            check(native.currentTime == 0,"do not return to another project")
        } else { check(false,"missing local zero handoff") }
        await native.sendChat("仅本机，Agent：导出 MP4")
        if let pending = native.pendingStudioHandoff, case .sequence(let o,_) = pending.kind {
            check(o.format == .mp4 && o.highQualityMP4 && o.fps == native.project.fps && native.exportRequests.isEmpty,"review MP4")
            native.finishStudioHandoff(pending,confirm:false)
            check(native.exportRequests.isEmpty,"no export on cancellation")
        } else { check(false,"missing local MP4 handoff") }
        await native.sendChat("预演：仅本机，Agent：导出 MP4")
        check(native.pendingStudioHandoff == nil && native.exportRequests.isEmpty,"native preview never delivers")
        try checkFaceKeys()
        try checkAutomaticSmoothing()
        var stage = AnimationAgent.Stage(project:native.project,goal:"工具",at:0)
        func call(_ name:String,_ args:[String:Any]) throws -> StudioToolCall { try .init(id:"test",name:name,arguments:args) }
        let query = try call("inspect_track",["kind":"camera","target":"","channel":"zoom","time":0,"page":1])
        let sample = stage.read(query)
        check(sample["ok"] as? Bool == true && sample["sample"] as? Double == native.project.camera.zoom.value(at:0),"sample staged camera track")
        var invalid = query.arguments
        invalid["time"] = true
        let rejected = stage.read(try call("inspect_track",invalid))
        check(rejected["ok"] as? Bool == false,"boolean is not time")
        let mohoCall = try call("inspect_moho_exchange",["page":1])
        var exchangeStage = AnimationAgent.Stage(project:native.project,goal:"检查Moho兼容性",at:0)
        let nativePreflight = MohoPreflight.inspect(native.project,includeProduction:true)
        let moho = exchangeStage.read(mohoCall)
        _ = try StudioToolSession.Exchange(call:mohoCall,output:moho)
        check(moho["ok"] as? Bool == true && moho["total"] as? Int == nativePreflight.findings.count &&
              moho["verified_in_desktop_moho"] as? Bool == false && !exchangeStage.observed &&
              !exchangeStage.checkedAfterEdit,"Moho preflight matches native findings and cannot verify edits")
        check((moho["findings"] as? [[String:Any]])?.count == min(8,nativePreflight.findings.count),
              "Moho findings bounded by page")
        check(exchangeStage.read(try call("inspect_moho_exchange",["page":true]))["ok"] as? Bool == false,
              "Moho inspection rejects boolean page")
        check(exchangeStage.read(try call("inspect_moho_exchange",["page":1,"path":"private.moho"]))["ok"] as? Bool == false,
              "Moho inspection rejects file access")
        check(exchangeStage.read(try call("inspect_moho_exchange",["page":4096]))["ok"] as? Bool == false,
              "Moho inspection rejects out-of-range page")
        for rate in [(24_000,1001),(30_000,1001),(60_000,1001),(25,1)] {
            var clockProject = native.project
            try clockProject.setFrameRate(numerator:rate.0,denominator:rate.1)
            clockProject.duration = clockProject.frameClock.seconds(120)
            var clockStage = AnimationAgent.Stage(project:clockProject,goal:"检查帧率",at:0)
            let address = clockStage.read(try call("inspect_frame_address",["frame":119]))
            check(address["ok"] as? Bool == true &&
                  address["seconds"] as? Double == clockProject.frameClock.seconds(119) &&
                  address["end_seconds_exclusive"] as? Double == clockProject.frameClock.seconds(120) &&
                  address["timecode"] as? String == clockProject.frameClock.timecode(119),
                  "Agent frame address uses exact native clock")
            for invalid in [-1,120] {
                check(clockStage.read(try call("inspect_frame_address",["frame":invalid]))["ok"] as? Bool == false,
                      "Agent frame address rejects outside project")
            }
            let clockReceipt = clockStage.read(try call("inspect_project",["kind":"scene","page":1]))
            check(clockReceipt["ok"] as? Bool == true &&
                  clockReceipt["fps_numerator"] as? Int == rate.0 &&
                  clockReceipt["fps_denominator"] as? Int == rate.1 &&
                  clockReceipt["frame_count"] as? Int == 120 &&
                  clockReceipt["last_frame"] as? Int == 119 &&
                  clockReceipt["last_timecode"] as? String == clockProject.frameClock.timecode(119),
                  "Agent scene inspection preserves exact rational clock")
        }
        do {
            var p = Project(name:"IK range audit")
            try p.setFrameRate(numerator:24_000,denominator:1001)
            let clock = p.frameClock
            p.duration = clock.seconds(12)
            let root = Bone(name:"RangeRoot",head:Vec2(100,100),length:60)
            let handle = Bone(name:"RangeHandle",head:Vec2(190,125),isIKTarget:true)
            let tip = Bone(name:"RangeTip",parentID:root.id,head:Vec2(60,0),length:60,ikTargetID:handle.id)
            var moving = handle
            moving.anim.x.setKey(time:0,value:0,easing:.linear)
            moving.anim.x.setKey(time:clock.seconds(11),value:240,easing:.linear)
            p.bones = [root,tip,moving]
            var stage = AnimationAgent.Stage(project:p,goal:"检查 IK 误差",at:0)
            let request = try call("inspect_ik_range",["target":"RangeTip","first_frame":2,"count":10,"tolerance_px":1.0])
            let receipt = stage.read(request)
            _ = try StudioToolSession.Exchange(call:request,output:receipt)
            let errors = (2..<12).map { frame -> Double in
                let pose = Pose(project:p,time:clock.seconds(frame))
                return pose.boneTail(tip).distance(to:pose.boneHead(moving))
            }
            let outside = errors.filter { $0 > 1 }.count
            check(receipt["ok"] as? Bool == true && receipt["fps_denominator"] as? Int == 1001 &&
                  receipt["measured_count"] as? Int == 10 && receipt["outside_count"] as? Int == outside &&
                  abs((receipt["peak_error_px"] as? Double ?? -1)-(errors.max() ?? 0))<1e-8 &&
                  receipt["status"] as? String == (outside > 0 ? "outside_tolerance" : "within_tolerance"),
                  "IK range uses actual native endpoint residuals and exact project clock")
            check(receipt["frame_states"] as? String == errors.map { $0 > 1 ? "O" : "W" }.joined(),
                  "IK range has lossless absolute frame classifications")
            check(!stage.observed && !stage.checkedAfterEdit && stage.draft == p,
                  "IK diagnostic cannot verify an edit")
            // Dense, alternating classifications must fit even when absolute
            // run endpoints are large. Verify the same helper used by read().
            let first = 100_000
            let absentFrames = (first..<(first+120)).filter { $0 % 2 == 0 }
            let outsideFrames = (first..<(first+120)).filter { $0 % 2 != 0 }
            let dense = AnimationAgent.boundedIKRangeReceipt(
                ["status":"outside_tolerance","missing_count":60,"outside_count":60,
                 "outside_runs":outsideFrames.map { [$0,$0] },
                 "missing_runs":absentFrames.map { [$0,$0] }],
                first:first,count:120,missing:absentFrames,violations:outsideFrames)
            let denseBytes = try JSONSerialization.data(withJSONObject:dense,options:.sortedKeys)
            check(denseBytes.count <= 2048 && dense["run_encoding"] as? String == "frame_states" &&
                  dense["outside_runs"] == nil && dense["missing_runs"] == nil &&
                  dense["frame_states"] as? String == String(repeating:"MO",count:60) &&
                  dense["status"] as? String == "outside_tolerance",
                  "dense IK audit receipt remains bounded and lossless")
            for args:[String:Any] in [
                ["target":"RangeTip","first_frame":2,"count":11,"tolerance_px":1],
                ["target":"RangeTip","first_frame":0,"count":1,"tolerance_px":0],
                ["target":"RangeRoot","first_frame":0,"count":1,"tolerance_px":1],
                ["target":"RangeTip","first_frame":true,"count":1,"tolerance_px":1],
                ["target":"RangeTip","first_frame":0,"count":1,"tolerance_px":true]
            ] {
                check(stage.read(try call("inspect_ik_range",args))["ok"] as? Bool == false,
                      "IK range rejects malformed or non-IK request")
            }
            var audit = AnimationAgent.Stage(project:p,goal:"只读检查：IK 误差",at:0)
            check(AnimationAgent.inspectionNames.contains("inspect_ik_range") &&
                  audit.read(request)["ok"] as? Bool == true && audit.draft == p,
                  "IK range is available in read-only audit")
            // Independent limbs share the same evaluated frame clock.
            let otherRoot = Bone(name:"OtherRoot",head:Vec2(300,100),length:60)
            let otherHandle = Bone(name:"OtherHandle",head:Vec2(390,125),isIKTarget:true)
            let otherTip = Bone(name:"OtherTip",parentID:otherRoot.id,head:Vec2(60,0),length:60,ikTargetID:otherHandle.id)
            var pair = p; pair.bones += [otherRoot,otherTip,otherHandle]
            var groupStage = AnimationAgent.Stage(project:pair,goal:"只读检查：双角色IK",at:0)
            let groupArgs:Object = ["targets":"RangeTip,OtherTip","first_frame":2,"count":10,"tolerance_px":1.0]
            let groupCall = try call("inspect_ik_group_range",groupArgs)
            let group = groupStage.read(groupCall)
            _ = try StudioToolSession.Exchange(call:groupCall,output:group)
            let rows = group["tips"] as? [Object]
            let secondStates = (2..<12).map { frame -> String in
                let pose = Pose(project:pair,time:clock.seconds(frame))
                return pose.boneTail(otherTip).distance(to:pose.boneHead(otherHandle)) > 1 ? "O" : "W"
            }.joined()
            let expectedGroup = zip(errors.map { $0 > 1 ? "O" : "W" },secondStates.map(String.init))
                .map { $0.0 == "O" || $0.1 == "O" ? "O" : "W" }.joined()
            check(group["ok"] as? Bool == true && rows?.count == 2 &&
                  rows?.first?["states"] as? String == receipt["frame_states"] as? String &&
                  rows?.last?["states"] as? String == secondStates && group["group_states"] as? String == expectedGroup &&
                  groupStage.draft == pair && !groupStage.observed && !groupStage.checkedAfterEdit,
                  "group IK shares the native clock and retains each limb state")
            var configured = pair
            _ = try IK.configureChain(tipID:tip.id,count:2,targetID:handle.id,in:&configured)
            var compareStage = AnimationAgent.Stage(project:configured,goal:"IK链 RangeTip 位置 180,125",at:0)
            let compareCall = try call("inspect_ik_group_comparison",groupArgs)
            check(compareStage.read(compareCall)["ok"] as? Bool == false,
                  "IK group comparison requires a real staged edit")
            _ = compareStage.read(try call("inspect_ik",["target":"RangeTip","time":0,"page":1]))
            let contract = compareStage.read(try call("describe_tool",["id":"ik_key","page":1]))
            if let pages = contract["pages"] as? Int,pages > 1 {
                for page in 2...pages { _ = compareStage.read(try call("describe_tool",["id":"ik_key","page":page])) }
            }
            let edit = #"{"preset":"ik_key","target":"RangeTip","shape":"position","start":0,"x":180,"y":125}"#
            if let requested = compareStage.prepare(try call("apply_edit",["action_json":edit])) {
                let write = AnimationAgent.Stage.receiving(&compareStage,prepared:PreparedPlan.baked(requested, project: compareStage.draft, at: 0),requested:requested)
                check(write["ok"] as? Bool == true,"native IK position write for comparison")
                let result = compareStage.read(compareCall)
                let comparisons = result["tips"] as? [Object]
                check(result["ok"] as? Bool == true && comparisons?.count == 2 &&
                      (comparisons?.first?["goal_shift_px"] as? Double ?? 0) > 0 &&
                      comparisons?.last?["states"] as? String == String(repeating:"S",count:10) &&
                      !compareStage.checkedAfterEdit,
                      "group comparison exposes moved goal and unchanged second limb without verifying edit")
            } else { check(false,"prepare native IK group comparison edit") }
            var invalid = groupArgs; invalid["targets"] = "RangeTip,RangeTip"
            check(groupStage.read(try call("inspect_ik_group_range",invalid))["ok"] as? Bool == false,
                  "group IK rejects duplicate tip identity")
            var lost = pair; lost.bones.removeAll { $0.id == otherHandle.id }
            var missingGroup = AnimationAgent.Stage(project:lost,goal:"只读检查：双角色IK",at:0)
            let incomplete = missingGroup.read(groupCall)
            check((incomplete["tips"] as? [Object])?.last?["states"] as? String == String(repeating:"M",count:10) &&
                  !(incomplete["group_states"] as? String ?? "").contains("W"),
                  "missing limb cannot be hidden by another limb's passing frame")
            var absent = p
            absent.bones.removeAll { $0.id == handle.id }
            var missingStage = AnimationAgent.Stage(project:absent,goal:"检查 IK",at:0)
            let missing = missingStage.read(request)
            check(missing["status"] as? String == "insufficient_evidence" &&
                  missing["missing_count"] as? Int == 10 && missing["missing_runs"] as? [[Int]] == [[2,11]] &&
                  missing["frame_states"] as? String == String(repeating:"M",count:10),
                  "missing IK handle cannot count as a passing sample")
        }
        do {
            var cameraProject = Project(name:"Camera motion audit")
            try cameraProject.setFrameRate(numerator:24_000,denominator:1001)
            let clock = cameraProject.frameClock
            cameraProject.duration = clock.seconds(12)
            cameraProject.camera.x.setKey(time:0,value:100)
            cameraProject.camera.x.setKey(time:clock.seconds(11),value:240)
            cameraProject.camera.y.setKey(time:0,value:90)
            cameraProject.camera.zoom.setKey(time:0,value:1)
            cameraProject.camera.zoom.setKey(time:clock.seconds(11),value:2)
            var cameraStage = AnimationAgent.Stage(project:cameraProject,goal:"检查镜头运动",at:0)
            let request = try call("inspect_camera_motion",["first_frame":2,"count":10])
            let receipt = cameraStage.read(request)
            _ = try StudioToolSession.Exchange(call:request,output:receipt)
            let poses = (2..<12).map { Pose(project:cameraProject,time:clock.seconds($0)).camera }
            let expectedPan = AnimationAgent.motionMetrics(poses.map { [$0.center.x,$0.center.y] },rate:clock.rate,firstFrame:2)
            let expectedZoom = AnimationAgent.motionMetrics(poses.map { [log2($0.zoom),0] },rate:clock.rate,firstFrame:2)
            check(receipt["ok"] as? Bool == true && receipt["fps_denominator"] as? Int == 1001 &&
                  receipt["first_center"] as? [Double] == [poses[0].center.x,poses[0].center.y] &&
                  receipt["last_zoom"] as? Double == poses[9].zoom &&
                  (receipt["pan"] as? [String:Any])?["max_speed"] as? Double == expectedPan?["max_speed"] as? Double &&
                  (receipt["zoom_stops"] as? [String:Any])?["max_acceleration"] as? Double == expectedZoom?["max_acceleration"] as? Double,
                  "camera scan measures native evaluated poses using the exact rational clock")
            check(!cameraStage.observed && !cameraStage.checkedAfterEdit && cameraStage.draft == cameraProject,
                  "camera diagnostic cannot verify a staged edit or mutate the document")
            for args:[String:Any] in [["first_frame":true,"count":3],["first_frame":0,"count":2],
                                      ["first_frame":10,"count":3],["first_frame":0,"count":121],
                                      ["first_frame":0,"count":3,"path":"private.mov"]] {
                check(cameraStage.read(try call("inspect_camera_motion",args))["ok"] as? Bool == false,
                      "camera scan rejects invalid range or external input")
            }
            var cameraAudit = AnimationAgent.Stage(project:cameraProject,goal:"只读检查：镜头运动",at:0)
            let limitArgs:Object = ["first_frame":2,"count":10,"pan_speed_limit":1.0,"pan_acceleration_limit":1.0,
                                    "zoom_speed_limit":0.01,"zoom_acceleration_limit":0.01]
            let limitCall = try call("inspect_camera_motion_limits",limitArgs)
            let limitReceipt = cameraAudit.read(limitCall)
            _ = try StudioToolSession.Exchange(call:limitCall,output:limitReceipt)
            let panStates = limitReceipt["pan_speed_states"] as? String
            let zoomStates = limitReceipt["zoom_speed_states"] as? String
            check(limitReceipt["status"] as? String == "outside_limits" &&
                  panStates?.count == 10 && panStates?.first == "-" && panStates?.contains("O") == true &&
                  zoomStates?.count == 10 && zoomStates?.contains("O") == true &&
                  limitReceipt["fps_denominator"] as? Int == 1001 &&
                  limitReceipt["cut_boundaries_inferred"] as? Bool == false,
                  "camera limits locate violations on the exact clock without inventing cut boundaries")
            var relaxed = limitArgs
            for key in ["pan_speed_limit","pan_acceleration_limit","zoom_speed_limit","zoom_acceleration_limit"] { relaxed[key] = 1e9 }
            let relaxedReceipt = cameraAudit.read(try call("inspect_camera_motion_limits",relaxed))
            check(relaxedReceipt["status"] as? String == "within_limits" &&
                  relaxedReceipt["pan_speed_states"] as? String == "-WWWWWWWWW" &&
                  relaxedReceipt["zoom_acceleration_states"] as? String == "--WWWWWWWW",
                  "camera limit evidence marks undefined first differences")
            for invalid:Any in [true,0,-1,"10"] {
                var args = limitArgs; args["zoom_speed_limit"] = invalid
                check(cameraAudit.read(try call("inspect_camera_motion_limits",args))["ok"] as? Bool == false,
                      "camera limits reject invalid numeric thresholds")
            }
            check(cameraStage.read(limitCall)["ok"] as? Bool == true &&
                  !cameraStage.observed && !cameraStage.checkedAfterEdit && cameraStage.draft == cameraProject,
                  "motion-limit diagnostics cannot grant edit verification")
            check(AnimationAgent.inspectionNames.contains("inspect_camera_motion") &&
                  cameraAudit.read(request)["ok"] as? Bool == true &&
                  cameraAudit.draft == cameraProject,"camera scan available in read-only audit")
        }
        do {
            var p = Project(name:"Framing audit")
            p.canvasWidth = 480; p.canvasHeight = 270
            try p.setFrameRate(numerator:24_000,denominator:1001)
            let clock = p.frameClock
            p.duration = clock.seconds(4)
            p.camera.x.setKey(time:0,value:240)
            p.camera.y.setKey(time:0,value:135)
            p.camera.zoom.setKey(time:0,value:1)
            let bounds = Rect(minX:20,minY:20,maxX:100,maxY:60)
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(bounds))])
            var layer = Layer(name:"Actor",kind:.vector,order:0,art:art,pivot:bounds.center,bounds:bounds)
            for (i,x) in [0.0,400,500,0].enumerated() {
                layer.anim.x.setKey(time:clock.seconds(i),value:x)
            }
            layer.anim.opacity.setKey(time:0,value:1)
            layer.anim.opacity.setKey(time:clock.seconds(3),value:0)
            p.layers = [layer]
            var stage = AnimationAgent.Stage(project:p,goal:"只读检查：构图",at:0)
            let request = try call("inspect_layer_framing",["target":"Actor","first_frame":0,"count":4,"safe_margin_px":0])
            let receipt = stage.read(request)
            _ = try StudioToolSession.Exchange(call:request,output:receipt)
            check(receipt["ok"] as? Bool == true && receipt["fps_denominator"] as? Int == 1001 &&
                  receipt["counts"] as? [String:Int] == ["inside":1,"clipped":1,"outside":1,"hidden":1,"unavailable":0] &&
                  receipt["first_frames"] as? [String:Int] == ["inside":0,"clipped":1,"outside":2,"hidden":3] &&
                  receipt["frame_states"] as? String == "ICOH" &&
                  receipt["worst_frame"] as? Int == 2 && receipt["max_outside_fraction"] as? Double == 1 &&
                  receipt["pixel_verified"] as? Bool == false,"framing scan separates visible proxy states at exact frames")
            check(AnimationAgent.inspectionNames.contains("inspect_layer_framing") &&
                  !stage.observed && !stage.checkedAfterEdit && stage.draft == p,
                  "framing scan remains read-only and cannot verify an edit")
            for args:[String:Any] in [
                ["target":"Actor","first_frame":0,"count":5,"safe_margin_px":0],
                ["target":"Actor","first_frame":true,"count":1,"safe_margin_px":0],
                ["target":"Actor","first_frame":0,"count":1,"safe_margin_px":135],
                ["target":"missing","first_frame":0,"count":1,"safe_margin_px":0],
                ["target":"Actor","first_frame":0,"count":1,"safe_margin_px":0,"file":"external"]
            ] {
                check(stage.read(try call("inspect_layer_framing",args))["ok"] as? Bool == false,
                      "framing scan rejects invalid or external input")
            }
            // A second subject must not hide the first subject's clipped,
            // outside, or hidden frames in an ensemble inspection.
            var partner = layer
            partner.id = UUID(); partner.name = "Partner"; partner.order = 1
            partner.anim.x.keys.removeAll(); partner.anim.x.setKey(time:0,value:120)
            partner.anim.opacity.keys.removeAll(); partner.anim.opacity.setKey(time:0,value:1)
            var cast = p; cast.layers.append(partner)
            var castAudit = AnimationAgent.Stage(project:cast,goal:"只读检查：多人同镜构图",at:0)
            let castArgs:Object = ["targets":"Actor,Partner","first_frame":0,"count":4,"safe_margin_px":0]
            let castCall = try call("inspect_cast_framing",castArgs)
            let castReceipt = castAudit.read(castCall)
            _ = try StudioToolSession.Exchange(call:castCall,output:castReceipt)
            let subjects = castReceipt["subjects"] as? [Object]
            check(subjects?.count == 2 && subjects?.first?["states"] as? String == "ICOH" &&
                  subjects?.last?["states"] as? String == "IIII" &&
                  castReceipt["frame_states"] as? String == "ICOH" &&
                  castReceipt["status"] as? String == "outside_safe_frame" &&
                  castReceipt["fps_denominator"] as? Int == 1001 &&
                  castReceipt["pixel_verified"] as? Bool == false,
                  "ensemble framing preserves each subject's states and never masks a crop")
            var ordinaryCast = AnimationAgent.Stage(project:cast,goal:"检查多人同镜构图",at:0)
            check(ordinaryCast.read(castCall)["ok"] as? Bool == true &&
                  !ordinaryCast.observed && !ordinaryCast.checkedAfterEdit && ordinaryCast.draft == cast &&
                  castAudit.draft == cast,"cast framing cannot verify edits or mutate the project")
            for invalid in ["Actor,Actor","Actor,missing","Actor"] {
                var args = castArgs; args["targets"] = invalid
                check(castAudit.read(try call("inspect_cast_framing",args))["ok"] as? Bool == false,
                      "cast framing rejects duplicate or invalid subjects")
            }
            // Nested character groups use native visible descendants, not
            // the group's empty rest bounds or hidden alternate artwork.
            let group = Layer(name:"ActorGroup",kind:.group,order:10)
            let inner = Layer(name:"Inner",kind:.group,parentID:group.id,order:11)
            var actor = layer; actor.parentID = inner.id
            var hiddenLeaf = layer; hiddenLeaf.id = UUID(); hiddenLeaf.name = "HiddenAlternative"
            hiddenLeaf.parentID = group.id; hiddenLeaf.visible = false
            hiddenLeaf.anim.x.setKey(time:0,value:5000)
            var grouped = p; grouped.layers = [group,inner,actor,hiddenLeaf]
            var groupAudit = AnimationAgent.Stage(project:grouped,goal:"只读检查：角色组构图",at:0)
            let groupCall = try call("inspect_layer_framing",["target":"ActorGroup","first_frame":0,"count":4,"safe_margin_px":0])
            let groupReceipt = groupAudit.read(groupCall)
            check(groupReceipt["group"] as? Bool == true && groupReceipt["drawable_count"] as? Int == 2 &&
                  groupReceipt["frame_states"] as? String == "ICOH" && groupAudit.draft == grouped &&
                  !groupAudit.observed && !groupAudit.checkedAfterEdit,
                  "nested group framing ignores hidden leaves and reports all frames without editing")
            let nestedCast = try call("inspect_cast_framing",["targets":"ActorGroup,Actor","first_frame":0,"count":4,"safe_margin_px":0])
            check(groupAudit.read(nestedCast)["ok"] as? Bool == false,
                  "cast framing rejects double-counted group descendants")
            var hidden = grouped; hidden.layers[0].visible = false
            var hiddenAudit = AnimationAgent.Stage(project:hidden,goal:"只读检查：角色组构图",at:0)
            let hiddenReceipt = hiddenAudit.read(groupCall)
            check(hiddenReceipt["frame_states"] as? String == "HHHH" &&
                  hiddenReceipt["status"] as? String == "insufficient_evidence",
                  "fully hidden group cannot pass framing audit")
            check(AnimationAgent.framingFraction([420,20,500,60],width:480,height:270,margin:0) == 0.75 &&
                  abs((AnimationAgent.framingFraction([0,0,100,100],width:480,height:270,margin:10) ?? 0)-0.81) < 1e-12 &&
                  AnimationAgent.framingFraction([0,0,0,10],width:480,height:270,margin:0) == nil,
                  "safe-frame fraction uses intersection of canvas-space AABBs")
        }
        do {
            var p = Project(name:"Exact plateau reduction")
            p.duration = 4
            let box = Rect(minX:0,minY:0,maxX:20,maxY:20)
            var layer = Layer(name:"PlateauActor",kind:.vector,art:.init(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(box))]),pivot:box.center,bounds:box)
            for i in 0...8 {
                layer.anim.x.setKey(time:Double(i)/2,value:i <= 6 ? 20 : 40,easing:.linear)
            }
            layer.anim.x.keys[3].editorialLabel = .green
            p.layers = [layer]
            _ = try CurveStudio.group("Plateau",channels:["layer:PlateauActor:x"],in:&p)
            let row = try CurveStudio.resolve("layer:PlateauActor:x",in:p)
            let selected = try CurveStudio.selection([row],from:0,to:4,in:p)
            _ = try CurveStudio.save("Second",lanes:[.init(row:row,color:1)],selected:selected,scale:.normalized,in:&p)
            var reduced = p
            let report = try CurveStudio.removeRedundantKeys(selection:selected,in:&reduced)
            guard let before = row.track(in:p),let after = row.track(in:reduced) else { throw StudioToolSession.Problem.invalid }
            check(report.keys == 4 && after.keys.map(\.id) == [0,3,6,7,8].map { before.keys[$0].id } &&
                  after.keys[1].editorialLabel == .green,
                  "plateau cleanup preserves endpoints, labelled key and moving segment")
            check((0...400).allSatisfy { before.value(at:Double($0)/100) == after.value(at:Double($0)/100) },
                  "plateau cleanup preserves every sampled subframe")
            let saved = reduced.curveGroups?.first(where:{ $0.name == "Second" })
            check(saved?.rows.first?.keys == after.keys.map(\.id),"plateau cleanup removes only deleted saved selection IDs")
            var locked = p
            locked.layers[0].anim.x.keys[1].motion = .smooth
            let lockedBefore = locked
            do { _ = try CurveStudio.removeRedundantKeys(selection:selected,in:&locked); check(false,"plateau cleanup rejects procedural track") }
            catch { check(locked == lockedBefore,"plateau cleanup failure is atomic") }
            let goal = "曲线组清理冗余键 Plateau 0到4秒"
            var stage = AnimationAgent.Stage(project:p,goal:goal,at:0)
            let read = try call("inspect_project",["kind":"scene","page":1])
            _ = stage.read(read)
            let contract = stage.read(try call("describe_tool",["id":"curve_transform","page":1]))
            if let pages = contract["pages"] as? Int,pages > 1 {
                for page in 2...pages {
                    check(stage.read(try call("describe_tool",["id":"curve_transform","page":page]))["ok"] as? Bool == true,
                          "plateau cleanup reads the complete native contract")
                }
            }
            let action = #"{"preset":"curve_transform","target":"Plateau","shape":"removeRedundant","from":0,"to":4,"x":0,"y":1,"moveX":1,"moveY":0}"#
            let write = try call("apply_edit",["action_json":action])
            if let plan = stage.prepare(write) {
                let result = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(plan, project: stage.draft, at: 0),requested:plan)
                let finish = try call("finish_task",["outcome":"complete","note":"已完成清理"])
                _ = stage.read(try call("inspect_project",["kind":"scene","page":1]))
                check(stage.read(finish)["ok"] as? Bool == false && stage.sealed() == nil,
                      "plateau cleanup cannot finish with unrelated project evidence")
                check(stage.read(try call("inspect_curve_reduction",["group":"Second"]))["ok"] as? Bool == false,
                      "plateau cleanup rejects the wrong group even when it has the same track")
                let verification = stage.read(try call("inspect_curve_reduction",["group":"Plateau"]))
                check(result["ok"] as? Bool == true && verification["verified"] as? Bool == true &&
                      verification["removed_keys"] as? Int == 4 && stage.draft == reduced,
                      "Agent exact plateau cleanup matches native editing")
                check(stage.read(finish)["ok"] as? Bool == true && stage.sealed() != nil,
                      "plateau cleanup completes only after exact native verification")
            } else { check(false,"Agent exact plateau cleanup preparation") }
        }
        let metrics = AnimationAgent.motionMetrics([[0,0],[1,0],[3,0]],rate:2)
        check(metrics?["distance"] as? Double == 3 && metrics?["max_speed"] as? Double == 4 &&
              metrics?["max_acceleration"] as? Double == 4,"native motion finite differences")
        let located = AnimationAgent.motionMetrics([[0,0],[1,0],[3,0],[5,0]],rate:2,firstFrame:100)
        check(located?["max_speed_end_frame"] as? Int == 102 &&
              located?["max_acceleration_end_frame"] as? Int == 102,"motion peak addresses use absolute frames and earliest ties")
        let stationary = AnimationAgent.motionMetrics([[0,0],[0,0],[0,0]],rate:24,firstFrame:10)
        check(stationary?["max_speed_end_frame"] as? Int == 11 &&
              stationary?["max_acceleration_end_frame"] as? Int == 12,"stationary motion retains valid zero peak addresses")
        if let metrics {
            check(AnimationAgent.motionAssessment(metrics,count:3,speedLimit:4,accelerationLimit:4)["status"] as? String == "within_limits", "motion limits include equality")
            check(AnimationAgent.motionAssessment(metrics,count:3,speedLimit:3,accelerationLimit:4)["status"] as? String == "outside_limits", "motion limit detects measured peak")
            check(AnimationAgent.motionAssessment(metrics,count:4,speedLimit:4,accelerationLimit:4)["status"] as? String == "insufficient_evidence", "partial window cannot pass motion limits")
        }
        let violations = AnimationAgent.motionMetrics([[0,0],[1,0],[3,0],nil,[100,0],[103,0]],rate:2,firstFrame:10,speedLimit:2,accelerationLimit:3)
        check(violations?["speed_violation_end_frames"] as? [Int] == [12,15] &&
              violations?["acceleration_violation_end_frames"] as? [Int] == [12],
              "motion limits enumerate all violations without crossing inactive gaps")
        let gapMetrics = AnimationAgent.motionMetrics([[0,0],nil,[100,0]],rate:24)
        check(gapMetrics?["velocity_samples"] as? Int == 0 && gapMetrics?["max_speed"] == nil,
              "motion metrics never bridge inactive frames")
        check(AnimationAgent.motionMetrics([[Double.infinity,0]],rate:24) == nil,"nonfinite motion rejected")
        var motionStage = AnimationAgent.Stage(project:native.project,goal:"检查骨骼运动",at:0)
        check(motionStage.read(try call("inspect_bone_motion",["target":"","first_frame":0,"count":9]))["ok"] as? Bool == false,
              "bone motion rejects invalid target and oversized sample window")
        check(AnimationAgent.inspectionNames.contains("inspect_bone_motion"),"bone motion available in read-only audit")
        var smoothingStage = AnimationAgent.Stage(project:native.project,goal:"曲线组数值平滑 动作组 1到3秒 强度 0.5",at:0)
        check(smoothingStage.read(try call("inspect_curve_smoothing",["group":"动作组"]))["ok"] as? Bool == false,
              "smoothing proof requires an actual staged edit")
        check(smoothingStage.read(try call("finish_task",["outcome":"complete","note":"done"]))["ok"] as? Bool == false,
              "smoothing cannot finish without exact edit and proof")
        if let before = AnimationAgent.motionMetrics([[0,0],[1,0],[3,0]],rate:2),
           let after = AnimationAgent.motionMetrics([[0,0],[1,0],[2,0]],rate:2),
           let mixed = AnimationAgent.motionMetrics([[0,0],[3,0],[6,0]],rate:2) {
            check(AnimationAgent.compareMotion(before,after,count:3)["status"] as? String == "improved","both motion peaks improve")
            check(AnimationAgent.compareMotion(after,before,count:3)["status"] as? String == "regressed","motion regression")
            check(AnimationAgent.compareMotion(before,mixed,count:3)["status"] as? String == "mixed","one peak worsens while the other improves")
            check(AnimationAgent.compareMotion(before,before,count:3)["status"] as? String == "unchanged","identical motion")
            check(AnimationAgent.compareMotion(before,after,count:4)["status"] as? String == "insufficient_evidence","incomplete comparison")
        } else { preconditionFailure("motion comparison fixture failed") }
        check(smoothingStage.read(try call("inspect_bone_motion_comparison",["target":"missing","first_frame":0,"count":3,"endpoint":"head"]))["ok"] as? Bool == false,
              "motion comparison rejects pre-edit inspection")
        let gatedGoal = "曲线组数值平滑 动作组 1到3秒 强度 0.5；运动验收 前腿 tail 24 8"
        let automaticGoal = gatedGoal.replacingOccurrences(of:"强度 0.5",with:"强度 自动")
        let automatic = AnimationAgent.MotionAcceptance.parse(automaticGoal)
        check(automatic?.automatic == true && automatic?.editAt(0.75).hasSuffix("强度 0.75") == true,
              "automatic smoothing candidate generates explicit strength")
        var autoStage = AnimationAgent.Stage(project:native.project,goal:automaticGoal,at:0)
        check(autoStage.read(try call("inspect_curve_smoothing_candidates",["group":"missing"]))["ok"] as? Bool == false &&
              autoStage.draft == native.project,"candidate selection rejects unrelated group without mutation")
        let limited = AnimationAgent.MotionAcceptance.parse(automaticGoal + " 偏差上限 2.5")
        check(limited?.maxDeviation == 2.5 && limited?.automatic == true,"trajectory limit parsing")
        check(AnimationAgent.MotionAcceptance.parse(gatedGoal + " 偏差上限 -1") == nil,"negative trajectory limit rejected")
        check(AnimationAgent.motionDeviation([[0,0],[1,1],[2,2]],[[0,0],[4,5],[2,2]]) == 5,"peak corresponding sample deviation")
        check(AnimationAgent.motionDeviation([[0,0],nil,[2,2]],[[0,0],[1,1],[2,2]]) == nil,"missing trajectory evidence rejected")
        let multi = AnimationAgent.MotionAcceptance.parse(automaticGoal + " 偏差上限 2.5 保护骨骼 左脚,右脚")
        check(multi?.protectedBones == ["左脚","右脚"] && multi?.maxDeviation == 2.5,"multi-bone protection parser")
        check(AnimationAgent.MotionAcceptance.parse(gatedGoal + " 偏差上限 2 保护骨骼 左脚,左脚") == nil,
              "duplicate protected bone rejected")
        check(AnimationAgent.MotionAcceptance.parse(gatedGoal + " 保护骨骼 左脚") == nil,
              "protected bones require explicit deviation limit")
        check(AnimationAgent.MotionAcceptance.parse(gatedGoal + " 偏差上限 2 保护骨骼 A,B,C,D,E") == nil,
              "protected bone count bounded")
        let acceptance = AnimationAgent.MotionAcceptance.parse(gatedGoal)
        check(acceptance?.target == "前腿" && acceptance?.endpoint == "tail" &&
              acceptance?.first == 24 && acceptance?.count == 8,"explicit motion acceptance address")
        check(AnimationAgent.MotionAcceptance.parse(gatedGoal.replacingOccurrences(of:"24 8",with:"24 9")) == nil,
              "motion acceptance rejects oversized window")
        var gatedStage = AnimationAgent.Stage(project:native.project,goal:gatedGoal,at:0)
        check(gatedStage.read(try call("finish_task",["outcome":"complete","note":"done"]))["ok"] as? Bool == false &&
              gatedStage.sealed() == nil,"motion acceptance cannot commit without evidence")
        let scanPoints:[[Double]?] = (0..<12).map { i in [i == 9 ? 20.0 : 0.0,0.0] }
        let scanned = AnimationAgent.motionRepairWindow(scanPoints,rate:1,firstFrame:100,speedLimit:10,accelerationLimit:10)
        check(scanned?["peak_end_frame"] as? Int == 110 && scanned?["peak_kind"] as? String == "acceleration" &&
              scanned?["suggested_first_frame"] as? Int == 104 && scanned?["suggested_count"] as? Int == 8,
              "scan locates late acceleration peak in absolute frames")
        let quiet = AnimationAgent.motionRepairWindow([[0,0],[0,0],[0,0]],rate:1,firstFrame:0,speedLimit:1,accelerationLimit:1)
        check(quiet?["suggested_first_frame"] == nil && (quiet?["assessment"] as? [String:Any])?["status"] as? String == "within_limits",
              "no repair window for quiet motion")
        let gapScan = AnimationAgent.motionRepairWindow([[0,0],nil,[0,0],[10,0],nil],rate:1,firstFrame:0,speedLimit:1,accelerationLimit:1)
        check(gapScan?["suggested_first_frame"] == nil && gapScan?["speed_violation_count"] as? Int == 1,
              "isolated speed pair cannot fabricate a three-frame repair window")
        check(AnimationAgent.inspectionNames.contains("inspect_bone_motion_scan"),"scan available for read-only audits")
        let auditGoal = "只读检查：检查工程与 Moho 交换风险"
        var audit = AnimationAgent.Stage(project:native.project,goal:auditGoal,at:0)
        let finishAudit = try call("finish_inspection",["outcome":"complete","note":"仅结构检查"])
        check(AnimationAgent.isReadOnlyGoal(auditGoal) && !AnimationAgent.isReadOnlyGoal("检查工程"),"explicit audit mode")
        check(!AnimationAgent.inspectionNames.contains("apply_edit") &&
              !AnimationAgent.inspectionNames.contains("request_native_review") &&
              !AnimationAgent.inspectionNames.contains("request_numeric_review"),"audit provider allowlist")
        check(audit.read(finishAudit)["ok"] as? Bool == false && !audit.ended,"audit cannot finish without evidence")
        _ = audit.read(try call("find_capabilities",["query":"output.mp4","page":1]))
        let nativeIDs = AnimationAgent.nativeInspectionItems.map(\.id)
        let expectedIDs = AnimationAgent.inspectionNames.filter { $0.hasPrefix("inspect_") }
        check(Set(nativeIDs) == Set(expectedIDs) && nativeIDs.count == expectedIDs.count,
              "every actual native inspection schema is discoverable once")
        let readDiscovery = try call("find_capabilities",["query":"inspect_mask_stack","page":1])
        let readResult = audit.read(readDiscovery)
        _ = try StudioToolSession.Exchange(call:readDiscovery,output:readResult)
        let readRows = readResult["items"] as? [[String:Any]]
        check(readRows?.first?["id"] as? String == "inspect_mask_stack" &&
              readRows?.first?["route"] as? String == "read" &&
              readRows?.first?["read_tool"] as? String == "inspect_mask_stack",
              "exact native inspection ID is a read-only executable route")
        let chineseSearch = audit.read(try call("find_capabilities",["query":"精确帧地址与时间码","page":1]))
        let chineseRows = chineseSearch["items"] as? [[String:Any]]
        check(chineseRows?.first?["read_tool"] as? String == "inspect_frame_address",
              "Chinese inspection discovery resolves the actual native tool")
        let legacyDiscovery = try call("find_capabilities",["query":"inspect.moho","page":1])
        let legacyResult = audit.read(legacyDiscovery)
        let legacyRows = legacyResult["items"] as? [Object]
        check(legacyRows?.first?["route"] as? String == "read" &&
              legacyRows?.first?["read_tool"] as? String == "inspect_moho_exchange",
              "legacy Moho inspection ID exposes the same executable native read")
        let listCall = try call("find_capabilities",["query":"inspect_","page":1])
        let firstPage = audit.read(listCall)
        let pageCount = firstPage["page_count"] as? Int ?? 0
        check(pageCount > 1 && firstPage["has_more"] as? Bool == true,
              "native inspection search advertises continuation")
        var discovered = [String]()
        if pageCount > 0 {
            for page in 1...pageCount {
                let request = try call("find_capabilities",["query":"inspect_","page":page])
                let result = audit.read(request)
                _ = try StudioToolSession.Exchange(call:request,output:result)
                let rows = result["items"] as? [Object] ?? []
                discovered.append(contentsOf:rows.compactMap { row in
                    row["route"] as? String == "read" ? row["read_tool"] as? String : nil
                })
                check(result["has_more"] as? Bool == (page < pageCount),"inspection page continuation is accurate")
            }
        }
        check(Set(discovered) == Set(expectedIDs) && discovered.count == expectedIDs.count,
              "all registered native inspections are reachable through paginated search")
        let invalidPage = try call("find_capabilities",["query":"inspect_","page":pageCount+1])
        check(audit.read(invalidPage)["ok"] as? Bool == false,"reject out-of-range capability page")
        check(audit.draft == native.project && audit.nativeReview == nil,
              "inspection discovery grants no write or approval")
        check(audit.read(finishAudit)["ok"] as? Bool == false,"discovery alone is not evidence")
        check(audit.read(mohoCall)["ok"] as? Bool == true && !audit.observed && !audit.checkedAfterEdit,"audit native read without edit gate")
        check(audit.prepare(try call("apply_edit",["action_json":"{}"])) == nil,"audit cannot stage an edit")
        check(audit.read(try call("request_native_review",["id":"output.mp4"]))["ok"] as? Bool == false &&
              audit.nativeReview == nil,"audit cannot request export")
        check(audit.read(try call("finish_task",["outcome":"complete","note":"done"]))["ok"] as? Bool == false,"audit cannot claim edit completion")
        check(audit.read(finishAudit)["ok"] as? Bool == true && audit.ended && audit.completed &&
              audit.draft == native.project && audit.sealed() == nil &&
              audit.auditReport?.contains("inspect_moho_exchange ×1") == true,"audit completes without mutation")
        check(audit.auditReport?.contains("原生测量数据（JSON）") == true &&
              audit.auditReport?.contains("\"verified_in_desktop_moho\":false") == true,
              "audit preserves native exchange evidence separately from model note")
        var partialAudit = AnimationAgent.Stage(project:native.project,goal:auditGoal,at:0)
        _ = partialAudit.read(mohoCall)
        check(partialAudit.auditReport?.contains("未完成") == true &&
              partialAudit.auditReport?.contains("\"verified_in_desktop_moho\":false") == true,
              "unfinished audit retains successful evidence without claiming completion")
        check(audit.read(mohoCall)["ok"] as? Bool == false,"ended audit rejects further reads")
        check(exchangeStage.read(finishAudit)["ok"] as? Bool == false,"ordinary edit mode cannot claim audit completion")
        let panel = StudioDirectory.single.keys.sorted().first { $0.hasPrefix("panel.") } ?? ""
        let ask = try call("request_native_review",["id":panel])
        let before = stage.read(ask)
        check(before["ok"] as? Bool == false,"cannot review unseen ID")
        let directory = try call("find_capabilities",["query":panel,"page":1])
        let result = stage.read(directory)
        _ = try StudioToolSession.Exchange(call:directory,output:result)
        let restricted = stage.read(try call("request_native_review",["id":"output.mp4"]))
        check(restricted["ok"] as? Bool == false && !stage.ended,"cloud cannot export")
        let after = stage.read(ask)
        check(after["ok"] as? Bool == true && stage.ended && !stage.completed && stage.nativeReview != nil,"review request is not completion")
        let handles = (1...16).map { "灯\($0):1" }.joined(separator:",")
        check(StudioProfessional.liveTargets(handles)?.count == 16 && StudioProfessional.liveTargets(handles+",灯17:1") == nil,"IK target limit matches editor")
        var testProject = native.project
        testProject.markers = [Marker(time:0.5,name:"NeverSendMarker",colorHex:"#FFFFFF")]
        let sound = AudioTrack(fileName:"private.wav",displayName:"NeverSendAudio",duration:0.5)
        testProject.audioArrangement = AudioArrangement(clips:(0..<64).map { _ in .init(source:sound) })
        var delivery = AnimationAgent.Stage(project:testProject,goal:"请输出 mp4",at:0)
        for (kind,page) in [("markers",1),("mix",13)] {
            let c = try call("inspect_edit_timeline",["kind":kind,"page":page])
            let reply = delivery.read(c)
            _ = try StudioToolSession.Exchange(call:c,output:reply)
            let items = reply["items"] as? [[String:Any]]
            check(items?.count == (page == 1 ? 1 : 4) && !String(describing:reply).contains("NeverSend") &&
                  !String(describing:reply).contains("private.wav"),"timeline privacy and pagination "+kind)
            if page == 13 { check(items?.last?["slot"] as? Int == 64,"last mixer slot") }
        }
        _ = delivery.read(try call("find_capabilities",["query":"output.mp4","page":1]))
        let extra = delivery.read(try call("request_native_review",["id":"output.mp4","confirm":true]))
        check(extra["ok"] as? Bool == false && !delivery.ended,"no automatic confirmation")
        _ = delivery.read(try call("request_native_review",["id":"output.mp4"]))
        check(delivery.nativeReview == StudioDirectory.reviewedMP4 && !delivery.completed && delivery.draft == testProject,"review only")
        for id in ["file.share","file.cloud","file.cancel","media.prune","media.replace","desk.view_seek"] {
            check(StudioDirectory.reviewable[id] == nil,"no implied arguments or sharing "+id)
        }
        for id in ["file.pack","media.psd","output.gif","desk.view_zero"] {
            check(StudioDirectory.reviewable[id] != nil,"explicit native review "+id)
        }
        for (id,_) in StudioDirectory.numericRecipes {
            let example = StudioDirectory.items.first { $0.id == id }?.prompt ?? ""
            var probe = AnimationAgent.Stage(project:testProject,goal:example,at:0)
            let askNumber = try call("request_numeric_review",["id":id,"request":example])
            check(probe.read(askNumber)["ok"] as? Bool == false,"numeric review needs discovery")
            _ = probe.read(try call("inspect_master_timeline",["page":1]))
            _ = probe.read(try call("find_capabilities",["query":id,"page":1]))
            for bad in [example+"；执行",example+"/private", "导出 MP4"] {
                let denied = probe.read(try call("request_numeric_review",["id":id,"request":bad]))
                check(denied["ok"] as? Bool == false && !probe.ended,"reject extra parameters "+id)
            }
            let reply = probe.read(askNumber)
            check(reply["ok"] as? Bool == true && probe.nativeReview != nil && probe.draft == testProject && !probe.completed,"review numeric "+id)
        }
        // Additional literal choices are discoverable and validated by the same native parser.
        for (id,request) in [("desk.guide_shift","移位描摹 将来 偏移10,-6 旋转12 缩放1.4"),
                             ("desk.guide_sampling","描摹采样 相邻帧 每侧3张 不透明度0.5"),
                             ("desk.guide_sampling","描摹采样 选中关键帧 每侧2张 不透明度0.4"),
                             ("media.videoCut","重剪视频 1 源4到20帧 放到24帧 正放50%"),
                             ("media.movieSound","导入有声电影 源0到47帧 放到12帧 倒放100%"),
                             ("media.psdUpdate","刷新PSD图稿 2"),("media.compress","无损压缩素材 3")] {
            var probe = AnimationAgent.Stage(project:testProject,goal:request,at:0)
            _ = probe.read(try call("inspect_master_timeline",["page":1]))
            let directory = probe.read(try call("find_capabilities",["query":id,"page":1]))
            let rows = directory["items"] as? [[String:Any]]
            check(rows?.first(where:{ $0["id"] as? String == id })?["templates"] as? [String] == StudioDirectory.numericTemplates(id),
                  "discover literal choices "+id)
            let reply = probe.read(try call("request_numeric_review",["id":id,"request":request]))
            check(reply["ok"] as? Bool == true && probe.nativeReview != nil && probe.draft == testProject,
                  "alternate reviewed operation "+id)
        }
        check(StudioDirectory.numericReview("desk.guide_sampling",request:"描摹采样 相邻帧 每侧9张 不透明度0.5") == nil,
              "native limits still apply")
        check(StudioDirectory.numericReview("media.psdUpdate",request:"合并PSD并归档移除层 2") == nil,
              "cannot change refresh into archive")
        for (id,request) in [("desk.flag","工作区显示 onion off"),
                             ("desk.color","工作区色标 turquoise"),
                             ("desk.guide_side","描摹参考 过去 显示"),
                             ("desk.guide_power","描摹参考 关闭"),
                             ("desk.guide_reset","复位描摹 将来"),
                             ("output.png","导出 PNG P3 16位 范围0到23帧"),
                             ("output.exr","导出所有图层组合 EXR ACEScg float32 ZIP 范围0到23帧"),
                             ("output.psd","导出 PSD 序列 0到23帧 16位")] {
            var probe = AnimationAgent.Stage(project:testProject,goal:request,at:0)
            _ = probe.read(try call("inspect_master_timeline",["page":1]))
            let templates = StudioDirectory.numericTemplates(id)
            var advertised = [String]()
            for page in 1...((templates.count+3)/4) {
                let query = try call("describe_capability",["id":id,"page":page])
                let response = probe.read(query)
                _ = try StudioToolSession.Exchange(call:query,output:response)
                advertised += response["templates"] as? [String] ?? []
            }
            check(templates == advertised,"paginated exact choices "+id)
            let reply = probe.read(try call("request_numeric_review",["id":id,"request":request]))
            check(reply["ok"] as? Bool == true && probe.nativeReview != nil && probe.draft == testProject,
                  "template review only "+id)
        }
        check(StudioDirectory.numericReview("output.exr",request:"导出 EXR ACEScg PIZ 范围23到0帧") == nil,
              "invalid range stays rejected")
        for (id,request) in [
            ("output.jpg","导出 JPEG 质量85 序列 0 到 1 帧 75%"),
            ("output.bmp","导出透明 BMP 32位 序列 0 到 1 帧"),
            ("output.tga","导出透明 TGA RLE 序列 0 到 1 帧"),
            ("output.tiff","导出透明 TIFF PackBits 序列 0 到 1 帧"),
            ("output.png","导出当前帧透明 PNG"),
            ("output.exr","导出 EXR 线性Rec.709 ZIPS 范围0到1帧")
        ] {
            check(StudioDirectory.numericReview(id,request:request) != nil,"native delivery recipe "+id)
            var project = Project(name:"Preflight")
            project.canvasWidth = 320; project.canvasHeight = 180; project.fps = 24; project.duration = 2
            var probe = AnimationAgent.Stage(project:project,goal:request,at:0)
            let preflight = try call("preflight_delivery",["id":id,"request":request])
            check(probe.read(preflight)["ok"] as? Bool == false,"preflight requires discovery")
            _ = probe.read(try call("find_capabilities",["query":id,"page":1]))
            let reply = probe.read(preflight)
            _ = try StudioToolSession.Exchange(call:preflight,output:reply)
            let settings = reply["settings"] as? [String:Any]
            check(reply["ok"] as? Bool == true && reply["rendered"] as? Bool == false &&
                  settings?["frames"] as? Int == (id == "output.png" ? 1 : 2) &&
                  probe.nativeReview == nil && !probe.ended && probe.draft == project,
                  "native export preflight only "+id)
            let bad = try call("preflight_delivery",["id":id,"request":request+" /private"])
            check(probe.read(bad)["ok"] as? Bool == false,"delivery preflight refuses paths")
        }
        var invalidDelivery = AnimationAgent.Stage(project:Project(),goal:"导出 TIFF",at:0)
        _ = invalidDelivery.read(try call("find_capabilities",["query":"output.tiff","page":1]))
        let invalidSpan = try call("preflight_delivery",["id":"output.tiff","request":"导出 TIFF 序列 0 到 999999 帧"])
        check(invalidDelivery.read(invalidSpan)["ok"] as? Bool == false && !invalidDelivery.ended,
              "native preflight rejects out of range TIFF")
        do {
            var p = Project(name:"Smart channel inspection")
            var driver = Bone(name:"AuditDial",head:Vec2(20,20))
            driver.anim.rotation.setKey(time:0,value:-30,easing:.linear)
            let follower = Bone(name:"AuditFollower",head:Vec2(100,80))
            p.bones = [driver,follower]
            try p.setSmartChannel(target:follower.id,driver:driver.id,property:.boneRotation,angle:-60,delta:-40)
            try p.setSmartChannel(target:follower.id,driver:driver.id,property:.boneRotation,angle:60,delta:80)
            var stage = AnimationAgent.Stage(project:p,goal:"检查智能骨",at:0)
            let list = try call("inspect_smart_channels",["kind":"bone","target":"AuditFollower","time":0,"page":1])
            let info = stage.read(list)
            let rows = info["tracks"] as? [[String:Any]]
            check(info["track_count"] as? Int == 1 && rows?.first?["driver_angle"] as? Double == -30 &&
                  rows?.first?["additive_delta"] as? Double == -20,
                  "Smart channels report native negative-branch sampled contribution")
            let query = try call("inspect_smart_channel",["kind":"bone","target":"AuditFollower","track":0,"time":0,"page":1])
            let evidence = stage.read(query)
            _ = try StudioToolSession.Exchange(call:query,output:evidence)
            let stops = evidence["stops"] as? [[String:Any]]
            check(stops?.count == 2 && stops?.first?["angle"] as? Double == -60 &&
                  stops?.first?["weight"] as? Double == 0.5 && stops?.last?["weight"] as? Double == 0 &&
                  !stage.observed && !stage.checkedAfterEdit && stage.draft == p,
                  "Smart channel stop evidence preserves branch, weights and read-only gate")
            var audit = AnimationAgent.Stage(project:p,goal:"只读检查：智能骨",at:0)
            check(AnimationAgent.inspectionNames.contains("inspect_smart_channel") &&
                  audit.read(query)["ok"] as? Bool == true && audit.draft == p,
                  "Smart channel detail available in read-only audit")
            for args:[String:Any] in [
                ["kind":"bone","target":"AuditFollower","track":true,"time":0,"page":1],
                ["kind":"bone","target":"AuditFollower","track":1,"time":0,"page":1],
                ["kind":"bone","target":"AuditFollower","track":0,"time":true,"page":1],
                ["kind":"bone","target":"AuditFollower","track":0,"time":0,"page":2],
                ["kind":"camera","target":"AuditFollower","track":0,"time":0,"page":1]
            ] {
                check(stage.read(try call("inspect_smart_channel",args))["ok"] as? Bool == false,
                      "Smart channel rejects malformed or out-of-range address")
            }
        }
        do {
            var p = Project(name:"Smart scalar write verification")
            let driver = Bone(name:"ScalarDial",head:Vec2(20,20))
            let follower = Bone(name:"ScalarFollower",head:Vec2(100,80))
            p.bones = [driver,follower]
            try p.setSmartChannel(target:follower.id,driver:driver.id,property:.boneX,angle:-60,delta:-10)
            try p.setSmartChannel(target:follower.id,driver:driver.id,property:.boneY,angle:-60,delta:22)
            let goal = "智能骨通道 ScalarFollower 驱动 ScalarDial 角度-60 boneX 增量-45 线性"
            var stage = AnimationAgent.Stage(project:p,goal:goal,at:0)
            let args:Object = ["target":"ScalarFollower","driver":"ScalarDial","property":"boneX","angle":-60,"scope":""]
            let proof = try call("inspect_smart_channel_stop",args)
            check(stage.read(proof)["delta"] as? Double == -10,"exact scalar stop before edit")
            let contract = stage.read(try call("describe_tool",["id":"smart_channel","page":1]))
            if let pages = contract["pages"] as? Int,pages > 1 {
                for page in 2...pages { _ = stage.read(try call("describe_tool",["id":"smart_channel","page":page])) }
            }
            let json = #"{"preset":"smart_channel","target":"ScalarFollower","switchTo":"ScalarDial","shape":"boneX","rotate":-60,"value":-45,"ease":"linear"}"#
            if let requested = stage.prepare(try call("apply_edit",["action_json":json])) {
                let receipt = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(requested, project: stage.draft, at: 0),requested:requested)
                check(receipt["ok"] as? Bool == true && receipt["verify_with_inspect_smart_channel_stop"] as? Object != nil,
                      "scalar write gives exact readback address")
                let finish = try call("finish_task",["outcome":"complete","note":"verified"])
                var wrong = args; wrong["property"] = "boneY"
                check(stage.read(try call("inspect_smart_channel_stop",wrong))["verified"] as? Bool == false,
                      "a real but unrelated axis cannot verify scalar write")
                wrong = args; wrong["angle"] = 60
                check(stage.read(try call("inspect_smart_channel_stop",wrong))["verified"] as? Bool == false,
                      "opposite branch cannot verify scalar write")
                _ = stage.read(try call("inspect_project",["kind":"scene","page":1]))
                check(stage.read(finish)["ok"] as? Bool == false && !stage.checkedAfterEdit,
                      "generic project read cannot verify scalar write")
                let read = stage.read(proof)
                check(read["delta"] as? Double == -45 && read["verified"] as? Bool == true &&
                      stage.read(finish)["completed"] as? Bool == true && stage.sealed() != nil,
                      "exact signed scalar stop permits completion")
            } else { check(false,"prepare scalar write") }
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:40,maxY:40)))])
            let layer = Layer(name:"ScalarPaint",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
            p.layers = [layer]
            try p.setSmartChannel(target:layer.id,driver:driver.id,property:.fillR,angle:60,delta:-30)
            try p.setSmartChannel(target:layer.id,driver:driver.id,property:.fillR,angle:60,delta:-60,scope:SmartPaintScope(shape:0))
            var removal = AnimationAgent.Stage(project:p,goal:"删除智能骨通道 ScalarPaint 驱动 ScalarDial 角度60 形状0 fillR",at:0)
            let scoped:Object = ["target":"ScalarPaint","driver":"ScalarDial","property":"fillR","angle":60,"scope":"shape:0"]
            let scopedRead = try call("inspect_smart_channel_stop",scoped)
            check(removal.read(scopedRead)["delta"] as? Double == -60,"scoped paint stop exists")
            let removeContract = removal.read(try call("describe_tool",["id":"smart_channel_remove","page":1]))
            if let pages = removeContract["pages"] as? Int,pages > 1 {
                for page in 2...pages { _ = removal.read(try call("describe_tool",["id":"smart_channel_remove","page":page])) }
            }
            let removeJSON = #"{"preset":"smart_channel_remove","target":"ScalarPaint","switchTo":"ScalarDial","shape":"fillR","rotate":60,"text":"shape:0"}"#
            if let requested = removal.prepare(try call("apply_edit",["action_json":removeJSON])) {
                let receipt = AnimationAgent.Stage.receiving(&removal,prepared:PreparedPlan.baked(requested, project: removal.draft, at: 0),requested:requested)
                check(receipt["ok"] as? Bool == true,"native scoped paint removal")
                var wrong = scoped; wrong["scope"] = ""
                let other = removal.read(try call("inspect_smart_channel_stop",wrong))
                check(other["delta"] as? Double == -30 && other["verified"] as? Bool == false && !removal.checkedAfterEdit,
                      "whole-layer paint survives and cannot verify shape-scope deletion")
                let deleted = removal.read(scopedRead)
                check(deleted["present"] as? Bool == false && deleted["verified"] as? Bool == true &&
                      removal.checkedAfterEdit,"exact missing scoped stop verifies deletion")
            } else { check(false,"prepare scoped scalar deletion") }
        }
        do {
            var p = Project(name:"Smart driver and record verification")
            let actor = Bone(name:"RecordedActor",head:Vec2(100,80))
            p.bones = [actor]
            p.duration = 2
            var motion = BoneAnimation()
            motion.rotation.setKey(time:0,value:0,easing:.easeIn)
            motion.rotation.setKey(time:1,value:48)
            let clip = ActionClip(name:"RecordedTake",duration:1,bones:[actor.id:motion],layers:[:])
            try p.storeAction(clip)
            var record = AnimationAgent.Stage(project:p,goal:"录制智能拨杆 RecordedTake 新建 RecordedDial 角度-60",at:0)
            let args:Object = ["source":"RecordedTake","driver":"RecordedDial","angle":-60]
            let proof = try call("inspect_smart_record",args)
            check(record.read(proof)["driver_available"] as? Bool == false,"new driver absent before recording")
            let contract = record.read(try call("describe_tool",["id":"smart_record","page":1]))
            if let pages = contract["pages"] as? Int,pages > 1 {
                for page in 2...pages { _ = record.read(try call("describe_tool",["id":"smart_record","page":page])) }
            }
            let json = #"{"preset":"smart_record","target":"RecordedTake","switchTo":"RecordedDial","shape":"new","rotate":-60}"#
            if let requested = record.prepare(try call("apply_edit",["action_json":json])) {
                let receipt = AnimationAgent.Stage.receiving(&record,prepared:PreparedPlan.baked(requested, project: record.draft, at: 0),requested:requested)
                check(receipt["ok"] as? Bool == true && receipt["verify_with_inspect_smart_record"] as? Object != nil,
                      "native recording replay accepts fresh driver identity")
                let finish = try call("finish_task",["outcome":"complete","note":"verified"])
                _ = record.read(try call("inspect_project",["kind":"scene","page":1]))
                check(record.read(finish)["ok"] as? Bool == false,"ordinary project read cannot verify recording")
                var wrong = args; wrong["angle"] = 60
                check(record.read(try call("inspect_smart_record",wrong))["verified"] as? Bool == false,
                      "wrong signed recording branch rejected")
                let result = record.read(proof)
                check(result["verified"] as? Bool == true && result["recorded_tracks"] as? Int == 1 &&
                      result["recorded_stops"] as? Int == 1 && record.draft.actionList == p.actionList &&
                      record.read(finish)["completed"] as? Bool == true && record.sealed() != nil,
                      "exact recording verification preserves original action")
                var key = AnimationAgent.Stage(project:record.draft,goal:"智能骨转盘 RecordedDial 1秒 角度-60 线性",at:0)
                let keyArgs:Object = ["target":"RecordedDial","time":1]
                let keyProof = try call("inspect_smart_driver_key",keyArgs)
                check(key.read(keyProof)["present"] as? Bool == false,"new driver key absent")
                let keyContract = key.read(try call("describe_tool",["id":"smart_driver","page":1]))
                if let pages = keyContract["pages"] as? Int,pages > 1 {
                    for page in 2...pages { _ = key.read(try call("describe_tool",["id":"smart_driver","page":page])) }
                }
                let keyJSON = #"{"preset":"smart_driver","target":"RecordedDial","from":1,"rotate":-60,"ease":"linear"}"#
                if let keyRequest = key.prepare(try call("apply_edit",["action_json":keyJSON])) {
                    let write = AnimationAgent.Stage.receiving(&key,prepared:PreparedPlan.baked(keyRequest, project: key.draft, at: 0),requested:keyRequest)
                    check(write["ok"] as? Bool == true && write["verify_with_inspect_smart_driver_key"] as? Object != nil,
                          "native driver replay accepts newly allocated neutral and endpoint keys")
                    check(key.read(try call("inspect_smart_driver_key",["target":"RecordedDial","time":0]))["verified"] as? Bool == false &&
                          !key.checkedAfterEdit,"neutral key cannot verify endpoint write")
                    let verified = key.read(keyProof)
                    check(verified["verified"] as? Bool == true && verified["key_angle"] as? Double == -60 &&
                          verified["evaluated_angle"] as? Double == -60 && verified["key_count"] as? Int == 2 &&
                          key.read(finish)["completed"] as? Bool == true && key.sealed() != nil,
                          "exact authored and evaluated dial key permits completion")
                } else { check(false,"prepare smart driver key") }
            } else { check(false,"prepare smart recording") }
        }
        var rig = Project(name:"Agent pose readback")
        var controller = Bone(name:"Dial",head:Vec2(20,20))
        let follower = Bone(name:"Follower",head:Vec2(100,80))
        controller.anim.rotation.setKey(time:0,value:60)
        rig.bones = [controller,follower]
        try rig.setSmartChannel(target:follower.id,driver:controller.id,property:.boneRotation,angle:60,delta:35)
        var reader = AnimationAgent.Stage(project:rig,goal:"检查从骨姿势",at:0)
        let poseQuery = try call("inspect_bone_pose",["target":"Follower","time":0])
        let poseReceipt = reader.read(poseQuery)
        _ = try StudioToolSession.Exchange(call:poseQuery,output:poseReceipt)
        check(poseReceipt["active"] as? Bool == true && poseReceipt["authored_rotation"] as? Double == 0 &&
              poseReceipt["local_rotation"] as? Double == 35,"actual driven rotation differs from authored track")
        let expected = Pose(project:rig,time:0).boneTail(follower)
        let tail = poseReceipt["world_tail"] as? [Double]
        check(tail == [expected.x,expected.y],"actual world endpoint readback")
        check(reader.read(try call("inspect_bone_pose",["target":"Follower","time":true]))["ok"] as? Bool == false,
              "reject boolean pose time")
        check(reader.draft == rig,"pose inspection does not edit")
        do {
            let drawing = VectorArt(shapes:[VectorShape(fillHex:"#00000000",strokeHex:"#FFDD44",strokeWidth:2,
                                                        commands:Shapes.line(Vec2(20,20),Vec2(120,20)))])
            var layer = Layer(name:"Controlled line",kind:.vector,art:drawing,pivot:drawing.bounds.center,bounds:drawing.bounds)
            layer.anim.x.setKey(time:0,value:10)
            rig.layers = [layer]
            try rig.setSmartShape(layerID:layer.id,driver:controller.id,angle:60,indices:[1],deltas:[Vec2(0,40)])
            let expectedGeometry = VectorPointPose(layer:rig.layers[0],pose:Pose(project:rig,time:0))!.canvas
            var vectorReader = AnimationAgent.Stage(project:rig,goal:"检查驱动图形",at:0)
            let request = try call("inspect_vector_pose",["target":"Controlled line","shape":0,"page":1,"time":0])
            let receipt = vectorReader.read(request)
            _ = try StudioToolSession.Exchange(call:request,output:receipt)
            let controls = receipt["points"] as? [[String:Any]]
            let end = expectedGeometry.shapes[0].commands[1].endPoint!
            check(receipt["ok"] as? Bool == true && controls?.count == 2 &&
                  controls?.last?["authored"] as? [Double] == [120,20] &&
                  controls?.last?["stage"] as? [Double] == [end.x,end.y] &&
                  end.y == 60,"actual smart-shape and layer transform readback")
            do {
                var multi = rig
                let second = Bone(name:"SecondDial",head:Vec2(40,40))
                multi.bones.append(second)
                multi.bones[multi.bones.count-1].anim.rotation.setKey(time:0,value:-30)
                try multi.setSmartShape(layerID:layer.id,driver:second.id,angle:-60,indices:[1],
                                        deltas:[Vec2(20,-20)],strength:0.5)
                try multi.setSmartShape(layerID:layer.id,driver:second.id,angle:60,indices:[0],deltas:[Vec2(100,0)])
                var audit = AnimationAgent.Stage(project:multi,goal:"只读检查：智能骨节点",at:0)
                let list = try call("inspect_smart_shapes",["target":"Controlled line","time":0,"page":1])
                let info = audit.read(list)
                let tracks = info["tracks"] as? [[String:Any]]
                check(info["track_count"] as? Int == 2 && tracks?.last?["driver_angle"] as? Double == -30 &&
                      tracks?.last?["negative_stops"] as? Int == 1 && tracks?.last?["positive_stops"] as? Int == 1,
                      "Smart shape discovery reports both signed branches")
                let args:Object = ["target":"Controlled line","track":1,"point":1,"time":0,"page":1]
                let query = try call("inspect_smart_shape_point",args)
                let read = audit.read(query)
                _ = try StudioToolSession.Exchange(call:query,output:read)
                let stops = read["stops"] as? [[String:Any]]
                check(read["track_offset"] as? [Double] == [5,-5] &&
                      read["combined_offset"] as? [Double] == [5,35] &&
                      read["corrected"] as? [Double] == [125,55] &&
                      stops?.first?["weight"] as? Double == 0.5 && stops?.last?["weight"] as? Double == 0 &&
                      stops?.last?["has_delta"] as? Bool == false,
                      "Smart shape sparse weights, strength and combined native local offsets")
                var stage = AnimationAgent.Stage(project:multi,goal:"检查智能骨节点",at:0)
                check(AnimationAgent.inspectionNames.contains("inspect_smart_shape_point") &&
                      stage.read(query)["ok"] as? Bool == true && !stage.observed && !stage.checkedAfterEdit &&
                      stage.draft == multi && audit.draft == multi,
                      "Smart shape diagnostic does not authorize or verify edits")
                for (key,value) in [("point",true as Any),("point",999 as Any),("track",2 as Any),("page",2 as Any),("time",true as Any)] {
                    var invalid = args; invalid[key] = value
                    check(audit.read(try call("inspect_smart_shape_point",invalid))["ok"] as? Bool == false,
                          "Smart shape rejects invalid address or boolean time")
                }
            }
            do {
                var editable = rig
                editable.layers[0].name = "ControlledLine"
                let goal = "智能骨形变 ControlledLine 驱动 Dial 角度60 强度1 线性 节点 1,0,55"
                var stage = AnimationAgent.Stage(project:editable,goal:goal,at:0)
                let args:Object = ["target":"ControlledLine","driver":"Dial","angle":60]
                let proof = try call("inspect_smart_shape_stop",args)
                let before = stage.read(proof)
                check(before["present"] as? Bool == true && before["verified"] as? Bool == false,
                      "corrective stop exists before edit, not yet verified")
                let contract = stage.read(try call("describe_tool",["id":"smart_shape","page":1]))
                if let pages = contract["pages"] as? Int,pages > 1 {
                    for page in 2...pages { _ = stage.read(try call("describe_tool",["id":"smart_shape","page":page])) }
                }
                let json = #"{"preset":"smart_shape","target":"ControlledLine","switchTo":"Dial","rotate":60,"value":1,"ease":"linear","text":"1,0,55"}"#
                let write = try call("apply_edit",["action_json":json])
                if let requested = stage.prepare(write) {
                    let prepared = PreparedPlan.baked(requested, project: stage.draft, at: 0)
                    let receipt = AnimationAgent.Stage.receiving(&stage,prepared:prepared,requested:requested)
                    check(receipt["ok"] as? Bool == true &&
                          receipt["verify_with_inspect_smart_shape_stop"] as? Object != nil,
                          "corrective write returns exact native verification address")
                    let finish = try call("finish_task",["outcome":"complete","note":"verified"])
                    _ = stage.read(try call("inspect_project",["kind":"scene","page":1]))
                    check(!stage.checkedAfterEdit && stage.read(finish)["ok"] as? Bool == false && stage.sealed() == nil,
                          "generic inspection cannot seal corrective write")
                    let wrong = try call("inspect_smart_shape_stop",["target":"ControlledLine","driver":"Dial","angle":-60])
                    check(stage.read(wrong)["verified"] as? Bool == false && !stage.checkedAfterEdit,
                          "opposite signed stop cannot verify edit")
                    let after = stage.read(proof)
                    check(after["verified"] as? Bool == true && after["point_count"] as? Int == 1 &&
                          stage.draft.layer(layer.id)?.smartShapes?.first?.stops.first?.deltas == [Vec2(0,55)],
                          "exact signed stop verifies complete native corrective data")
                    check(stage.read(finish)["completed"] as? Bool == true && stage.sealed() != nil,
                          "corrective edit seals only after its exact receipt")
                } else { check(false,"prepare exact corrective write") }
            }
            var editedRig = rig
            _ = try VectorAuthoring.apply(layerID:layer.id,shape:0,operation:.split(command:1,t:0.5),time:0,keyed:false,in:&editedRig)
            var afterSplit = AnimationAgent.Stage(project:editedRig,goal:"检查细分后图形",at:0)
            let after = afterSplit.read(request)
            let newPoints = after["points"] as? [[String:Any]]
            check(after["total"] as? Int == 3 && newPoints?[1]["stage"] as? [Double] == [80,40] &&
                  newPoints?.last?["stage"] as? [Double] == [end.x,end.y],
                  "Agent can inspect a subdivided smart correction without baking")
            for args in [["target":"Controlled line","shape":0,"page":2,"time":0],
                         ["target":"Controlled line","shape":-1,"page":1,"time":0],
                         ["target":"Controlled line","shape":0,"page":1,"time":true]] as [[String:Any]] {
                check(vectorReader.read(try call("inspect_vector_pose",args))["ok"] as? Bool == false,"reject invalid vector pose query")
            }
            check(vectorReader.draft == rig && afterSplit.draft == editedRig,"vector inspection is read-only")
            var depth = rig
            depth.camera.multiplane = MultiplaneCamera(enabled:true,aperture:0,perspective:1)
            depth.layers[0].planeDistance = 5
            let projected = VectorPointPose(layer:depth.layers[0],pose:Pose(project:depth,time:0))!.canvas
            let projectedEnd = projected.shapes[0].commands[1].endPoint!
            check(projectedEnd.distance(to:end) > 1,"multiplane actually changes display geometry")
            var depthReader = AnimationAgent.Stage(project:depth,goal:"检查投影前舞台",at:0)
            let depthResult = depthReader.read(request)
            let depthControls = depthResult["points"] as? [[String:Any]]
            check(depthControls?.last?["stage"] as? [Double] == [end.x,end.y] &&
                  depthResult["space"] as? String == "stage_before_camera_and_compositing",
                  "vector stage readback excludes actual multiplane projection")
        }
        do {
            var matte = Project(name:"Agent matte readback")
            let box = Rect(minX:0,minY:0,maxX:160,maxY:96)
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(box))])
            var title = Layer(name:"Private/Title",kind:.text,order:0,bounds:box,text:TextSpec(text:"SECRET-TITLE",fontSize:24))
            title.anim.opacity.setKey(time:0,value:0.5)
            let helper = Layer(name:"Helper",kind:.vector,order:1,visible:false,art:art,bounds:box)
            let receiver = Layer(name:"Receiver",kind:.vector,order:2,art:art,bounds:box)
            matte.layers = [title,helper,receiver]
            let source = try GroupCompositeEdit.create(name:"Title source",members:[title.id,helper.id],in:&matte)
            let parent = try GroupCompositeEdit.create(name:"Routed",members:[source,receiver.id],in:&matte)
            try GroupCompositeEdit.routeMask(target:parent,policy:MemberMask(seed:.hide,rules:[.init(child:source,role:.compositeAddHidden)]),in:&matte)
            var inspect = AnimationAgent.Stage(project:matte,goal:"检查蒙版",at:0)
            let request = try call("inspect_mask_stack",["target":"Receiver","page":1,"time":0])
            let result = inspect.read(request)
            let exchange = try StudioToolSession.Exchange(call:request,output:result)
            let rows = result["items"] as? [[String:Any]]
            check(result["ok"] as? Bool == true && result["authored_total"] as? Int == 0 &&
                  result["resolved_total"] as? Int == 1 && result["inherited_or_routed"] as? Bool == true &&
                  result["page_count"] as? Int == 1 && result["has_more"] as? Bool == false &&
                  rows?.first?["source_id"] as? String == source.uuidString &&
                  rows?.first?["composited"] as? Bool == true && rows?.first?["subtree_members"] as? Int == 3 &&
                  rows?.first?["source_display_gate"] as? Bool == false,"resolved inherited composition")
            check(!exchange.result.contains("SECRET-TITLE") && !exchange.result.contains("Private/Title"),"no source text or private labels")
            check(inspect.read(try call("inspect_mask_stack",["target":"Receiver","page":2,"time":0]))["ok"] as? Bool == false,"mask page bound")
            check(inspect.draft == matte,"mask inspection is read-only")
        }
        do {
            var stage = Project(name:"Layer pose inspection")
            stage.canvasWidth = 480; stage.canvasHeight = 270
            stage.camera.x.setKey(time:0,value:200)
            stage.camera.y.setKey(time:0,value:100)
            stage.camera.zoom.setKey(time:0,value:2)
            let bounds = Rect(minX:20,minY:20,maxX:100,maxY:60)
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(bounds))])
            var group = Layer(name:"Private/Parent",kind:.group,order:0)
            group.anim.x.setKey(time:0,value:100)
            group.anim.opacity.setKey(time:0,value:0.5)
            var child = Layer(name:"Moving title",kind:.vector,parentID:group.id,order:0,art:art,pivot:bounds.center,bounds:bounds)
            child.anim.y.setKey(time:0,value:20)
            child.anim.opacity.setKey(time:0,value:0.8)
            group.childIDs = [child.id]
            stage.layers = [group,child]
            let pose = Pose(project:stage,time:0)
            var reader = AnimationAgent.Stage(project:stage,goal:"检查图层与运镜",at:0)
            let request = try call("inspect_layer_pose",["target":"Moving title","time":0])
            let receipt = reader.read(request)
            let exchange = try StudioToolSession.Exchange(call:request,output:receipt)
            check(receipt["ok"] as? Bool == true &&
                  receipt["matrix"] as? [Double] == pose.layerTransform[child.id]?.array &&
                  receipt["pivot"] as? [Double] == [160,60] &&
                  receipt["proxy_bounds"] as? [Double] == [120,40,200,80] &&
                  receipt["canvas_proxy_bounds"] as? [Double] == [80,15,240,95] &&
                  abs((receipt["opacity_gate"] as? Double ?? -1)-0.4) < 1e-9,
                  "evaluated group transform, camera and opacity")
            check(receipt["has_parent"] as? Bool == true && receipt["parent_id"] == nil &&
                  !exchange.result.contains("Private/Parent"),"private parent label and ID stay local")
            check(reader.read(try call("inspect_layer_pose",["target":"Moving title","time":true]))["ok"] as? Bool == false,"reject boolean time")
            check(reader.draft == stage,"layer pose is read-only")
            var hidden = stage
            hidden.layers[0].visible = false
            var hiddenReader = AnimationAgent.Stage(project:hidden,goal:"检查隐藏父级",at:0)
            check(hiddenReader.read(request)["display_gate"] as? Bool == false,"hidden ancestor affects display gate")
        }
        var reel = testProject
        try reel.editFilmMaster { m in m.cuts = Array(repeating:.init(source:0,start:0,count:1,scene:"PrivateScene"),count:2048) }
        var masterReader = AnimationAgent.Stage(project:reel,goal:"检查母片",at:0)
        let lastPage = masterReader.read(try call("inspect_master_timeline",["page":410]))
        let rows = lastPage["items"] as? [[String:Any]]
        check(rows?.count == 3 && rows?.last?["at"] as? Int == 2047 && !String(describing:lastPage).contains("PrivateScene"),"master page privacy and clock")
        print("Numeric recipes \(StudioDirectory.numericRecipes.count)")
        print("Directory \(StudioDirectory.items.count) entries, \(StudioDirectory.reviewable.count) standalone reviews, \(StudioToolFinder.entries.count) edit entries")
        let examples: [(String,String,Bool,Bool)] = [
            ("Agent：生成一段8秒动画，小狐狸走向森林中的星星","生成一段8秒动画，小狐狸走向森林中的星星",false,false),
            ("全自动：制作一部有声动画短片，小狐狸寻找星星","制作一部有声动画短片，小狐狸寻找星星",false,false),
            ("预演：自动制作：做一段8秒动画短片","做一段8秒动画短片",true,false),
            ("只用本机，Agent：生成一段8秒动画，小猫走进街巷","生成一段8秒动画，小猫走进街巷",false,true),
            ("Agent：做一段8秒动画短片，使用小米配音，旁白：“找到了”",
             "做一段8秒动画短片，使用小米配音，旁白：“找到了”",false,false)
        ]
        for (typed,expected,preview,local) in examples {
            let vm = AppModel(), original = vm.project
            await vm.sendChat(typed)
            check(vm.conversationFilmRequests.count == 1 && vm.conversationFilmRequests[0].brief == expected &&
                  vm.conversationFilmRequests[0].localOnly == local &&
                  vm.conversationFilmRequests[0].requiresModelAPI == !local && vm.conversationFilmPreviews == [preview],
                  "exact existing film route preserves preview and offline: \(typed)")
            check(!vm.chatBusy && vm.project == original && !vm.history.canUndo && vm.exportRequests.isEmpty,
                  "film handoff does not edit or export while routing")
        }
        for local in [false,true] {
            let panel = AppModel()
            let raw = (local ? "只用本机，" : "") + "Agent：制作武松和猛虎的有声动画短片"
            panel.expectingDrawerPreview = true
            panel.chatDraft = raw
            await panel.generateAnimation(raw,inChat:false)
            check(panel.editorDirector == nil && panel.conversationFilmPreviews == [true] &&
                  panel.conversationFilmRequests.first?.requiresModelAPI == !local,
                  "tool panel Agent production cannot enter the automatic classic template path")
        }
        let paid = try FilmAgentStory.VoicePlan.parse(examples[4].1)
        check(paid.miMo && paid.line == "找到了","routing preserves the voice request for existing paid confirmation")
        let safe = [
            "Agent：让现有角色做一段8秒的动画",
            "Agent：制作一个点头动画",
            "Agent：给图层添加标题「生成短片」",
            "Agent：教我如何制作一段动画短片",
            "Agent：制作短片，但不要生成",
            "Agent：剧情成片（镜头帧数：48、48、48帧）：不要制作，小猫出场。小猫回头。小猫离开。",
            "Agent：剧情成片（镜头帧数：48、48、48帧）：小猫出场。小猫回头。上传到网站。",
            "Agent：导出当前工程的视频",
            "Agent：制作视频并上传到网站",
            "Agent：制作一个叫「短片」的角色",
            "Agent：做一个视频图标",
            "Agent：生成视频层",
            "Agent：把参考视频做成画布背景",
            "Agent：做一个电影里的角色",
            "Agent：制作一个分镜表",
            "Agent：制作一个动画短片分镜",
            "Agent：做一段8秒动画的分镜",
            "Agent：导演：只生成一份分镜",
            "Agent: create a short film storyboard"
        ]
        for typed in safe {
            let vm = AppModel(), original = vm.project
            await vm.sendChat(typed)
            check(vm.conversationFilmRequests.isEmpty && !DirectorRequest.routes(typed) &&
                  vm.project == original && vm.exportRequests.isEmpty,"no implicit film: \(typed)")
        }
        let busy = AppModel()
        busy.renderQueue.isRunning = true
        await busy.sendChat(examples[0].0)
        check(busy.conversationFilmRequests.isEmpty,"active MP4 queue blocks explicit Agent film before any new work")
        if failures.count == failed { print("PASS agent film routing: \(total-start) checks; same controller; guarded preview, offline, and paid intent.") }
    }

    /// Exercise the production encoders only: no transport and no provider.
    /// Compare all three paged bodies to an unconstrained local encoding,
    /// changing back only the disused inspection descriptions before equality.
    @MainActor static func agentRequestBudgetChecks() throws {
        typealias Object = AnimationAgent.Object
        let limit = AnimationAgent.requestLimit
        let goal = "检查云的纵深，稍后使用 inspect_gait_candidates"
        var p = Project(name:"大回执")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 2
        p.camera.multiplane = MultiplaneCamera(aperture:0,perspective:1)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.circle(center:Vec2(160,90),r:32))])
        var layer = Layer(name:"云",kind:.vector,order:1,art:art,pivot:Vec2(160,90),bounds:art.bounds)
        layer.planeDistance = 14; p.layers = [layer]
        try PlaneTravelEdit.write(layer.id,first:0,last:24,destination:6,in:&p)
        var stage = AnimationAgent.Stage(project:p,goal:goal,at:0)
        var history = [StudioToolSession.Exchange]()
        func append(_ name:String,_ args:Object) throws {
            let id = "inspect-fixture-" + String(repeating:"a",count:42) + String(history.count)
            let call = try StudioToolCall(id:id,name:name,arguments:args)
            let result = stage.read(call)
            check(result["ok"] as? Bool == true,"actual inspection for request budget " + name)
            if name == "inspect_layer_pose" {
                check((result["plane_travel"] as? Object)?["sampled_metres"] as? [Double] == [14,6],
                      "full sampled plane receipt included")
            }
            history.append(try .init(call:call,output:result))
        }
        try append("inspect_project",["kind":"scene","page":1])
        try append("find_capabilities",["query":"inspect_smart_channel_stop","page":1])
        for i in 0..<(AnimationAgent.maximumCalls-3) {
            try append("inspect_layer_pose",["target":"云","time":Double(i)/24])
        }
        check(history.count == 23 && stage.draft == p,"23 original exchanges before the last call")
        let keep = ["inspect_gait_candidates","inspect_smart_channel_stop","inspect_project","inspect_layer_pose"]
        func canonical(_ value:Object) throws -> Data {
            try JSONSerialization.data(withJSONObject:value,options:.sortedKeys)
        }
        for mode in [StudioDispatch.Wire.completions,.messages,.responses] {
            let base = "https://example.invalid/v1" + (mode == .responses ? "/responses" : "")
            let wire = try StudioToolSession.ToolWire(provider:mode == .messages ? .anthropic : .openAI,
                baseURL:base,key:Agent33Transport.key,model:"fixture-agent-33",generation:.init(requiredMaxTokens:64000))
            func body(_ bytes:Int,_ paging:Bool,_ exchanges:[StudioToolSession.Exchange]) throws -> Data {
                let req = try wire.toolRequest(goal,system:AnimationAgent.instructions,schemas:AnimationAgent.schemas,
                    history:exchanges,maxBytes:bytes,pageInspectionHelp:paging)
                guard let data = req.httpBody else { throw Agent33Transport.Wrong.request }
                return data
            }
            func refusal(_ bytes:Int,_ paging:Bool,_ exchanges:[StudioToolSession.Exchange]) throws {
                do {
                    _ = try body(bytes,paging,exchanges)
                    check(false,"\(mode) over-limit request was produced")
                } catch StudioToolSession.Problem.requestBudget {
                    check(true,"\(mode) over-limit request stopped before transport")
                }
            }
            let first = try body(limit,true,[])
            let unpaged = try body(256*1024,false,history) // comparison only; never sent
            check(first.count < limit && unpaged.count > limit,"\(mode) exercise real request limit")
            try refusal(limit,false,history)
            try refusal(first.count-1,true,[])
            try refusal(1024,true,history)
            let compact = try body(limit,true,history)
            guard let reference = try JSONSerialization.jsonObject(with:unpaged) as? Object,
                  var actual = try JSONSerialization.jsonObject(with:compact) as? Object,
                  let tools = reference["tools"] as? [Object],
                  var rows = actual["tools"] as? [Object], rows.count == tools.count
            else { throw Agent33Transport.Wrong.schema }
            var replaced = 0
            for i in rows.indices {
                let original = tools[i]["function"] as? Object ?? tools[i]
                var row = rows[i]["function"] as? Object ?? rows[i]
                guard let id = row["name"] as? String else { throw Agent33Transport.Wrong.schema }
                if row["description"] as? String == AnimationAgent.inspectionHelpHint {
                    check(id.hasPrefix("inspect_") && !keep.contains(id),"\(mode) unused help only: " + id)
                    row["description"] = original["description"]
                    if mode == .completions { rows[i]["function"] = row } else { rows[i] = row }
                    replaced += 1
                }
            }
            actual["tools"] = rows
            check(compact.count <= limit && replaced > 0,"\(mode) smaller, still bounded")
            check(try canonical(reference) == canonical(actual),
                  "\(mode) unchanged fields, IDs, strict schemas, manual, requests and exact ordered receipts")
        }
        for goalText in ["检查接口","只读检查：接口"] {
            var probe = AnimationAgent.Stage(project:p,goal:goalText,at:0)
            for item in AnimationAgent.nativeInspectionItems {
                let call = try StudioToolCall(id:"help",name:"describe_capability",arguments:["id":item.id,"page":1])
                let result = probe.read(call)
                _ = try StudioToolSession.Exchange(call:call,output:result)
                check(result["state"] as? String == "help_only" && result["description"] as? String == item.description,
                      "full help fits the original receipt limit: " + item.id)
            }
            for id in ["inspect_project","inspect_made_up","apply_edit"] {
                let page = id == "inspect_project" ? 2 : 1
                let call = try StudioToolCall(id:"bad",name:"describe_capability",arguments:["id":id,"page":page])
                check(probe.read(call)["ok"] as? Bool == false,"no invented help page: " + id)
            }
            let name = probe.readOnly ? "finish_inspection" : "finish_task"
            let finish = try StudioToolCall(id:"end",name:name,arguments:["outcome":"complete","note":"done"])
            check(probe.read(finish)["ok"] as? Bool == false && !probe.observed && !probe.checkedAfterEdit &&
                  probe.discovered.isEmpty && probe.nativeReview == nil && probe.draft == p && probe.sealed() == nil,
                  "static help grants neither audit evidence nor editing authority")
        }
    }

    /// The same successful discovery should offer a panel for a real panel
    /// request, but not replace a reserved edit when no change was staged.
    @MainActor static func agentEditReviewIsolation() throws {
        typealias Object = AnimationAgent.Object
        let p = Project(name:"不替换明确命令")
        let edits = [
            "图层纵深 云 第0至24帧 到6米", "移除图层纵深 云", "图层纵深 云 第0至24帧",
            "曲线组缓动 水青 1到1秒 自定义弹跳 4次 高度比0.75",
            "曲线组缓动 水青 1到1秒 自定义弹性 幅度0.25 反向",
            "曲线组缓动 水青 1到1秒 取消自定义回弹", "曲线组清理冗余键 轻摇 0到1秒",
            "根骨衔接修正 髋 10到20帧 接缝15 位移10 速度差120 限移30",
            "支撑参照修正 髋 左脚 左脚骨 0到18帧 右脚 右脚骨 6到24帧 地面100 半宽10 容差2 限移30",
            "道具骨交接 道具骨 从 左手 到 右手 第48帧 容差2",
            "IK锁地修正 左脚 24到72帧 容差2",
            "落地步态 Walker 小腿 NearShin,FarShin 脚 NearFoot,FarFoot 臂 NearArm,FarArm 0到48帧 4步 距离160 踝高169 抬脚12 起伏2 重叠0.1 摆臂20 先远脚 缓起缓停",
            "刚体碰撞 赤球 0到24帧 风0 重力0 反弹1 摩擦0 圆:1:0:0:180 滚动 边界仅地面",
            "曲线组缓动 水青 1到1秒 阶梯错动 4级", "编辑骨架组《风》加入《前景》",
            "动作源键 摇摆 骨骼 左臂 旋转 1秒 设为 80", "时间块 hand 2 隐藏 24帧；时间块 hand 2 显示 36帧",
            "智能骨通道 云 驱动 风 layerX 开启整圈；智能骨转盘 风 2秒 整圈角度720 线性",
            "智能骨通道 光 驱动 日照 角度15 图层显隐 隐藏；智能骨通道 光 驱动 日照 角度45 图层显隐 跟随原显隐",
            "隐藏线段 nose 0:3", "调整填色键 can6 形状0 24帧 #2271AC80"
        ]
        let reviews:[(String,String,String)] = [
            ("request_native_review","output.mp4","导出 MP4"),
            ("request_numeric_review","desk.guide_sampling","描摹采样 相邻帧 每侧3张 不透明度0.5")
        ]
        let inspect = try StudioToolCall(id:"scene",name:"inspect_project",arguments:["kind":"scene","page":1])
        for (name,id,validGoal) in reviews {
            let discovery = try StudioToolCall(id:"search",name:"find_capabilities",arguments:["query":id,"page":1])
            var args:Object = ["id":id]
            if name == "request_numeric_review" { args["request"] = validGoal }
            let request = try StudioToolCall(id:"ask",name:name,arguments:args)
            for goal in [validGoal]+edits {
                var stage = AnimationAgent.Stage(project:p,goal:goal,at:0)
                let measured = stage.read(inspect)
                let rows = stage.read(discovery)["items"] as? [Object]
                check(measured["ok"] as? Bool == true && stage.observed &&
                      rows?.contains(where:{ $0["id"] as? String == id }) == true,"discovered before review: "+id)
                let permitted = goal == validGoal
                let reply = stage.read(request)
                check(reply["ok"] as? Bool == permitted && stage.ended == permitted &&
                      (stage.nativeReview != nil) == permitted && stage.draft == p && stage.sealed() == nil,
                      "general review cannot replace an edit: "+goal+" / "+id)
            }
        }
    }

    /// A full 16-key rational sheet must pass both wire receipts; the
    /// planner's proposed centre key is checked against an independent draft.
    @MainActor static func planeStopWire() async throws {
        typealias Object = [String:Any]
        let goal = "图层纵深 云 第12帧 改键到4.125米"
        let action = #"{"preset":"plane_depth","shape":"editStop","target":"云","from":12,"value":4.125}"#
        var base = Project(name:"纵深折返")
        base.canvasWidth = 320; base.canvasHeight = 180; base.duration = 2
        try base.setFrameRate(numerator:30000,denominator:1001)
        base.camera.multiplane = MultiplaneCamera(aperture:0,perspective:1)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.circle(center:Vec2(160,90),r:32))])
        var layer = Layer(name:"云",kind:.vector,order:1,art:art,pivot:Vec2(160,90),bounds:art.bounds)
        layer.planeDistance = 14; base.layers = [layer]
        try PlaneTravelEdit.write(layer.id,first:0,last:24,destination:6,in:&base)
        for frame in 1...14 {
            let d = 14.0 - Double(frame) / 3.1
            try PlaneTravelEdit.edit(layer.id,frame:frame,change:.insert(d),in:&base)
        }
        var expected = base
        expected.layers[0].planeTravel?.keys[12].value = 4.125
        let old = base.layers[0].planeTravel!.keys
        let new = expected.layers[0].planeTravel!.keys
        var stage = AnimationAgent.Stage(project:base,goal:goal,at:0)
        var script:[(String,Object)] = [("inspect_project",["kind":"scene","page":1])]
        for page in 1...8 where !stage.discovered.contains("plane_depth") {
            let args:Object = ["id":"plane_depth","page":page]
            _ = stage.read(try StudioToolCall(id:"desc",name:"describe_tool",arguments:args))
            script.append(("describe_tool",args))
        }
        let address:Object = ["target":"云","time":0]
        script.append(("inspect_layer_pose",address))
        script.append(("apply_edit",["action_json":action]))
        script.append(("inspect_layer_pose",address))
        script.append(("finish_task",["outcome":"complete","note":"纵深键已核对"]))
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let app = AppModel(); app.project = base
            app.plannerKind = .cloud; app.cloudProvider = mode == "messages" ? .anthropic : .openAI
            app.cloudAPIKey = Agent33Transport.key; app.cloudModel = "fixture-agent-33"
            app.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            app.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,reviewScript:script)
            // Bare Agent requests must not auto-commit a stop either.
            await app.sendChat((mode == "messages" ? "预演：Agent：" : "Agent：")+goal)
            let trace = Agent33Transport.state?.results ?? []
            let reads = trace.compactMap { $0["plane_travel"] as? Object }
            check(Agent33Transport.state?.errors.isEmpty == true && trace.count == script.count-1 &&
                  trace.allSatisfy({ $0["ok"] as? Bool == true }) && reads.count == 2,
                  mode+" full depth receipts fit both request and tool budgets")
            for (item,reference) in zip(reads,[old,new]) {
                // JSONSerialization may round decimal strings at the last
                // binary digit. Native document equality below stays exact.
                func same(_ field:String,_ values:[Double]) -> Bool {
                    guard let actual = item[field] as? [Double], actual.count == values.count else { return false }
                    return zip(actual,values).allSatisfy { abs($0.0-$0.1) <= 1e-12 }
                }
                check(same("key_seconds",reference.map(\.time)) &&
                      same("key_metres",reference.map(\.value)) &&
                      same("sampled_metres",reference.map(\.value)),mode+" all depths read")
            }
            guard let review = app.pendingStudioReview else { check(false,mode+" depth review missing"); continue }
            check(app.project == base && review.proposed == expected && !app.history.canUndo &&
                  review.initialTime == base.frameClock.seconds(12),mode+" preview at edited frame only")
            app.finishStudioReview(review,apply:true)
            let opened = try ProjectFile.decode(JSONEncoder().encode(app.project))
            check(opened == expected && app.history.undoStack.count == 1,mode+" one reversible depth transaction")
            app.undo(); check(app.project == base,mode+" depth undo")
        }
    }

    @MainActor static func animationAgent33() async throws {
        try await planeStopWire()
        try agentEditReviewIsolation()
        try agentRequestBudgetChecks()
        try await lateSource439()
        try await latePlacement440()
        try await updateLayerComp441()
        try await editAngleGroupInChat()
        let totalBefore = total, failedBefore = failures.count
        var baseline = Project(name:"Agent 原生控制")
        baseline.canvasWidth = 160; baseline.canvasHeight = 120
        let request = "Agent：" + Agent33Transport.goal
        func intercept(_ vm:AppModel, goal:String = Agent33Transport.goal, facts:[String] = [],
                       excluding:[String] = []) {
            Agent33Transport.state = .init(beforeSend:{ turn in
                check(vm.project == baseline && vm.pendingStudioReview == nil && !vm.history.canUndo &&
                      vm.exportRequests.isEmpty,"Agent does not touch live canvas before tool turn \(turn)")
            },expectedFacts:facts,expectedGoal:goal,excluded:excluding)
        }

        func configured(_ wire: StudioDispatch.Wire = .completions, prior:String? = nil) -> AppModel {
            let vm = AppModel()
            vm.project = baseline; vm.docID = "agent-33"
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.cloudProvider = wire == .messages ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1" + (wire == .responses ? "/responses" : "")
            vm.plannerKind = .cloud
            vm.animationAgentTestTransport = Agent33Transport.self
            if let prior {
                let destination = vm.taskDestination(.cloud)
                vm.rememberTaskRequest(prior,result:.edited,destination:destination)
                vm.rememberTaskRequest("文件 /local/PRIVATE_ATTACHMENT.png",result:.discussed,destination:destination)
                vm.rememberTaskRequest("设备草稿保留红手套",result:.edited,destination:.device)
                vm.rememberTaskRequest("另一账号使用紫手套",result:.edited,destination:.cloud(UUID()))
                vm.chatMessages.append(.init(role:.assistant,text:"PRIVATE_ASSISTANT_TRANSCRIPT"))
            }
            intercept(vm,facts:prior.map{[$0]} ?? [],
                      excluding:["PRIVATE_ATTACHMENT","另一账号使用紫手套","设备草稿保留红手套","PRIVATE_ASSISTANT_TRANSCRIPT"])
            return vm
        }
        defer { Agent33Transport.state = nil }
        for wire in [StudioDispatch.Wire.completions,.messages,.responses] {
            do {
                let probe = configured(wire)
                for prompt in ["Agent：提取 Moho 工程动作 /private/clip.moho",
                               "Agent: extract Moho project action C:\\Art\\Walk.MOHOPROJ",
                               "Agent：打开面板 moho_action /private/source",
                               "Agent：从 Moho 工程提取动作；导出 GIF",
                               "Agent：导入秘密.asaction", "Agent：导出 walk.mohoaction",
                               "Agent：不要从 Moho 工程提取动作", "Agent：只读检查：读取 /private/clip.moho"] {
                    await probe.sendChat(prompt)
                    check(probe.chatMessages.last?.text == StudioTool.mohoFileHelp &&
                          probe.pendingStudioHandoff == nil && probe.pendingStudioReview == nil &&
                          probe.project == baseline && probe.lookupCount == 0 && Agent33Transport.state?.index == 0,
                          "\(wire) rejected Moho file request stays local")
                }
                await probe.generateAnimation("Agent：从 Moho 工程提取动作 /private/a.moho",inChat:false)
                check(probe.pendingStudioHandoff == nil && probe.project == baseline &&
                      probe.lookupCount == 0 && Agent33Transport.state?.index == 0,
                      "\(wire) action drawer also refuses a path before the wire")
                await probe.sendChat("Agent：从 Moho 工程提取动作")
                if let handoff = probe.pendingStudioHandoff, case .tool(.mohoAction) = handoff.kind {
                    probe.finishStudioHandoff(handoff,confirm:false)
                } else { check(false,"\(wire) exact local action picker handoff") }
                check(probe.project == baseline && !probe.history.canUndo && probe.imported.isEmpty &&
                      probe.exportRequests.isEmpty && probe.lookupCount == 0 && Agent33Transport.state?.index == 0,
                      "\(wire) local action picker still requires user confirmation")
            }
            let prior = "之前用柔和的暖色调"
            let vm = configured(wire,prior:prior)
            await vm.sendChat(request)
            check(Agent33Transport.state?.index == 5 && Agent33Transport.state?.errors.isEmpty == true &&
                  Agent33Transport.state?.results.count == 4, "\(wire) exact AI tool wire: \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))")
            check(vm.project.layers.count == 1 && vm.project.layers[0].name == "黄色星星" &&
                  vm.project.layers[0].art?.shapes.first?.fillHex == "#FFDD11","\(wire) committed actual vector art")
            check(vm.history.undoStack.count == 1 && vm.revision == 1 && !vm.chatBusy &&
                  vm.pendingStudioReview == nil && vm.exportRequests.isEmpty && vm.lookupCount == 0,
                  "\(wire) one native undo, no unrelated work")
            if let vector = vm.project.layers.first {
                let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
                let pose = Pose(project:reopened,time:0)
                check(reopened == vm.project && pose.isVisible(vector) && vector.pivot == Vec2(64,48),
                      "\(wire) actual pose survives open")
            }
            check(vm.chatBook.active.references.last?.fact.request == Agent33Transport.goal,
                  "only the newly approved current request is remembered")
            vm.undo()
            check(vm.project == baseline,"\(wire) exact undo")
            let previousTask = vm.activeChatSessionID
            vm.history = History()
            check(vm.newChatSession(),"new task before request")
            intercept(vm,excluding:[prior,"PRIVATE_ASSISTANT_TRANSCRIPT"])
            await vm.sendChat(request)
            check(Agent33Transport.state?.index == 5 && Agent33Transport.state?.errors.isEmpty == true &&
                  vm.project.layers.count == 1,"sibling task never inherits prior facts")
            vm.undo(); vm.history = History()
            check(vm.selectChatSession(previousTask),"return to original task")
            vm.chatCloudScope = UUID()
            intercept(vm,excluding:[prior,"PRIVATE_ASSISTANT_TRANSCRIPT"])
            await vm.sendChat(request)
            check(Agent33Transport.state?.index == 5 && Agent33Transport.state?.errors.isEmpty == true &&
                  vm.project.layers.count == 1,"new cloud destination does not inherit old facts")
        }

        for wire in [StudioDispatch.Wire.completions,.messages,.responses] {
            for mode in [Agent33Transport.FaceReadCase.correct,.unrelated] {
                let vm = configured(wire)
                var eyes = DirectorStage.vector("兔子眼睛",[VectorShape(fillHex:"#102030",commands:Shapes.circle(center:Vec2(70,70),r:10))],1)
                eyes.tags = ["film-eyes"]
                var project = baseline
                project.layers = [eyes]
                vm.project = project
                let goal = "把兔子眼睛在0.25秒闭合成比例0.08"
                Agent33Transport.state = .init(expectedGoal:goal,face:mode)
                await vm.sendChat("Agent：" + goal)
                let state = Agent33Transport.state
                check(state?.index == (mode == .correct ? 5 : 6) && state?.errors.isEmpty == true,
                      "\(wire) precise face verification wire: \(state?.errors ?? []) \(vm.chatMessages.map(\.text))")
                if mode == .correct {
                    let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
                    check(reopened.layer(eyes.id)?.anim.scaleY.value(at:0.25) == 0.08 && vm.history.canUndo,
                          "\(wire) exact key read commits and reopens")
                    vm.undo()
                } else {
                    check(!vm.history.canUndo,"\(wire) unrelated successful read never creates undo")
                }
                check(vm.project == project,"\(wire) failed verification rolls back or undo restores source")
            }
        }

        let drawer = configured()
        await drawer.generateAnimation(request,inChat:false)
        check(drawer.project.layers.count == 1 && !drawer.isPlanning && !drawer.chatBusy &&
              Agent33Transport.state?.index == 5,"drawer planning lock is not a competing busy owner")

        let preview = configured(prior:"预演前有不应传的旧目标")
        intercept(preview,excluding:["预演前有不应传的旧目标"])
        await preview.sendChat("预演：" + request)
        check(preview.project == baseline && preview.history.undoStack.isEmpty &&
              preview.pendingStudioReview?.proposed.layers.count == 1,"preview stages without mutating")
        if let review = preview.pendingStudioReview { preview.finishStudioReview(review,apply:false) }
        check(preview.project == baseline && preview.pendingStudioReview == nil,"preview can be discarded")

        let blocked: [(String,(AppModel)->Void)] = [
            ("recording",{ $0.isRecording = true }),
            ("speech",{ $0.speechTask = Task {} }),
            ("render queue",{ $0.renderQueue.isRunning = true }),
            ("export",{ $0.exportTask = UUID() }),
            ("film installation",{ $0.filmInstallationInProgress = true }),
            ("film running",{ $0.filmAgent.isRunning = true }),
            ("gesture",{ $0.inputActive = true }),
            ("bake",{ $0.baking = true }),
            ("offline",{ $0.plannerKind = .builtin }),
            ("missing key",{ $0.cloudAPIKey = "" })
        ]
        for (label,change) in blocked {
            let vm = configured()
            change(vm)
            await vm.sendChat(request)
            check(Agent33Transport.state?.index == 0 && vm.project == baseline && !vm.history.canUndo,
                  "Agent is blocked by \(label) before contacting model")
        }
        let local = configured()
        await local.sendChat("只用本机，" + request)
        check(local.project == baseline && Agent33Transport.state?.index == 0,"explicit local-only gets no cloud transport")
        let embeddedLocal = configured()
        await embeddedLocal.sendChat(request + "，仅本机")
        check(embeddedLocal.project == baseline && Agent33Transport.state?.index == 0,"embedded local-only modifier is kept")
        for mode in 0..<2 {
            let changed = configured()
            let model = changed.cloudModel, planner = changed.plannerKind
            let scope = changed.chatCloudScope
            Agent33Transport.state?.beforeSend = { turn in
                guard turn == 0 else { return }
                if mode == 0 {
                    changed.cloudModel = "temporary-model"
                    changed.cloudModel = model
                } else {
                    changed.plannerKind = .builtin
                    changed.plannerKind = planner
                }
                // The real AppModel increments this identity on each change.
                // The host simulates that while restoring all visible values.
                changed.filmConfigurationID = UUID()
            }
            await changed.sendChat(request)
            check(Agent33Transport.state?.index == 1 && changed.chatCloudScope == scope &&
                  changed.cloudModel == model && changed.plannerKind == planner &&
                  changed.project == baseline && !changed.history.canUndo && changed.pendingStudioReview == nil,
                  "abandon a model Agent after a settings round trip even though the strings match")
        }
        let stale = configured()
        Agent33Transport.state?.beforeSend = { turn in
            if turn == 3 { stale.filmInstallationInProgress = true }
        }
        await stale.sendChat(request)
        check(stale.project == baseline && !stale.history.canUndo && Agent33Transport.state?.index == 4,
              "an intervening media owner discards an already staged edit")
        if failures.count == failedBefore {
            print("PASS explicit Agent: \(total-totalBefore) checks, three intercepted model protocols, native vector commit/readback/undo, preview and busy guards.")
        }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    /// Exercise the real chat controller and native proof loop. With a
    /// configured, intercepted endpoint, zero requests is part of the result.
    @MainActor static func localLiteralReview(_ goal:String,_ source:Project,_ expected:Project,
                                               at:Double = 0) async {
        let previous = Agent33Transport.state
        defer { Agent33Transport.state = previous }
        guard let literal = AnimationAgent.localReviewAction(goal) else {
            check(false,"no registered local literal: "+goal); return
        }
        let variants = ["仅本机，Agent：","只用本机，Agent：","预演：Agent：只用本机，"]
        for (index,prefix) in variants.enumerated() {
            let vm = AppModel(); vm.project = source; vm.scrub(to:at)
            vm.cloudBaseURL = "https://example.invalid/v1"
            vm.animationAgentTestTransport = Agent33Transport.self
            if index > 0 {
                vm.plannerKind = .cloud; vm.cloudModel = "fixture-agent-33"
                vm.cloudAPIKey = Agent33Transport.key
            }
            Agent33Transport.state = .init(expectedGoal:goal,reviewScript:[])
            await vm.sendChat(prefix + goal)
            let label = prefix + literal.preset
            check(Agent33Transport.state?.index == 0 && vm.lookupCount == 0 && vm.chatTaskReview == nil &&
                  vm.exportRequests.isEmpty && vm.pendingStudioHandoff == nil && vm.conversationFilmRequests.isEmpty,
                  label+" local only; no inference, task reference, film or export")
            guard let review = vm.pendingStudioReview else {
                check(false,label+" no local Agent draft: \(vm.chatMessages.map(\.text))");continue
            }
            check(review.plan.actions == [literal] && review.original == source && review.proposed == expected &&
                  review.at == at && review.request == goal && vm.project == source && !vm.history.canUndo &&
                  vm.chatMessages.last?.text.contains("未调用模型 API") == true,
                  label+" same native copy is pending, never auto-applied")
            if index == 1 { vm.revision += 1 }
            vm.finishStudioReview(review,apply:index != 2)
            vm.finishStudioReview(review,apply:true)
            if index == 0 {
                check(vm.project == expected && vm.history.undoStack.count == 1 && vm.lastStudioReceipt?.tools == [literal.preset],
                      label+" approval publishes one transaction")
                vm.undo()
            } else {
                check(vm.lastStudioReceipt == nil,label+" cancel/stale and replay do not publish")
            }
            check(vm.project == source && !vm.history.canUndo && vm.pendingStudioReview == nil,
                  label+" original project and history after rejection or undo")
        }
    }

    @MainActor static func localAgentBoundaries(_ source:Project) async throws {
        let goal = StudioShotFraming.example
        let previous = Agent33Transport.state
        defer { Agent33Transport.state = previous }
        let vm = AppModel(); vm.project = source; vm.plannerKind = .cloud
        vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
        vm.cloudBaseURL = "https://example.invalid/v1"
        vm.animationAgentTestTransport = Agent33Transport.self
        Agent33Transport.state = .init(expectedGoal:goal,reviewScript:[])
        for help in ["查看本机指令","Agent：查看本机指令"] {
            await vm.sendChat(help)
            check(vm.chatMessages.last?.text == AnimationAgent.localHelp,"local command help does not invoke an LLM")
        }
        for denied in [goal+"；清空画布",goal+"；导出 MP4","只读检查："+goal,"请勿"+goal,
                       "让画面更好看","母片滑移镜头 镜2 后移0帧","把第2镜改成推近81%"] {
            await vm.sendChat("Agent：只用本机，"+denied)
            check(vm.pendingStudioReview == nil && vm.pendingStudioHandoff == nil && vm.project == source &&
                  vm.exportRequests.isEmpty && !vm.history.canUndo && vm.conversationFilmRequests.isEmpty,
                  "rejected local Agent text cannot publish, hand off or implicitly render: "+denied)
        }
        vm.inputActive = true
        await vm.sendChat("仅本机，Agent："+goal)
        check(vm.pendingStudioReview == nil && vm.project == source && !vm.history.canUndo,
              "busy editor cannot stage")
        vm.inputActive = false
        vm.cloudModel = " "; vm.detectedModels = ["audio-only"]
        await vm.sendChat("Agent："+goal)
        check(vm.pendingStudioReview == nil && vm.chatMessages.last?.text == AnimationAgent.needsModel,
              "no usable API model must not silently stage a fixed shortcut")
        vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = ""
        await vm.sendChat("Agent："+goal)
        check(vm.pendingStudioReview == nil && vm.chatMessages.last?.text == AnimationAgent.needsModel,
              "missing API key must not silently stage a fixed shortcut")
        await vm.sendChat("只用本机，Agent："+goal)
        guard let explicitShortcut = vm.pendingStudioReview else { check(false,"explicit offline shortcut without key"); return }
        vm.finishStudioReview(explicitShortcut,apply:false)
        check(vm.lookupCount == 0 && Agent33Transport.state?.index == 0 && vm.project == source &&
              vm.exportRequests.isEmpty && !vm.history.canUndo,"no discovery, request or automatic switch to another API")
        guard let a = AnimationAgent.localReviewAction(goal) else { check(false,"exact shot missing"); return }
        var audit = AnimationAgent.Stage(project:source,goal:"只读检查："+goal,at:0)
        check((try? audit.beginLiteralEdit(a)) == nil && audit.draft == source,"read-only cannot use native edit loop")
        var stage = AnimationAgent.Stage(project:source,goal:goal,at:0)
        let request = try stage.beginLiteralEdit(a)
        let copy = PreparedPlan.baked(request.plan, project: source, at: 0)
        check((try? stage.verifyLiteralEdit(copy,request:request.plan,inspection:"inspect_project")) == nil &&
              stage.sealed() == nil,"a generic read cannot stand in for same-shot verification")
    }

    @MainActor static func shotCameraProof() async throws -> Set<String> {
        typealias Object = Agent33Transport.Object
        typealias Step = (String,Object)
        let start = total, before = failures.count
        let id = StudioShotFraming.id, goal = StudioShotFraming.example
        let json = #"{"preset":"shot_reframe","target":"camera","from":2,"shape":"push","value":12}"#
        func base(_ fps:Int, _ denominator:Int) throws -> Project {
            var p = try editorialFixture()
            try p.setFrameRate(numerator:fps,denominator:denominator)
            p.duration = p.frameClock.seconds(72)
            p.markers = [0,24,48].map { Marker(time:p.frameClock.seconds($0),name:"0\($0/24+1) · SECRET_BEAT") }
            let note = Marker(time:p.frameClock.seconds(37),name:"Review")
            p.markers?.append(note)
            p.camera.useTrackCenter = true
            for f in [0,23,24,27,33,38,41,47,48,71] {
                let t = p.frameClock.seconds(f)
                let e:Easing = [23,47].contains(f) ? .segmentStep : .linear
                p.camera.x.setKey(time:t,value:320+Double(f%3),easing:e)
                p.camera.y.setKey(time:t,value:180-Double(f%3),easing:e)
                p.camera.zoom.setKey(time:t,value:1.25+Double(f%3)/10,easing:e)
            }
            p.camera.x.keys[4].editorialLabel = .green
            try ProjectFile.validate(p)
            return p
        }
        do {
            // Long numbered shot: the first page ends on a one-frame pan.
            // The second page must still see the acceleration caused by stopping.
            var long = Project(name:"Paged director audit")
            long.canvasWidth = 640; long.canvasHeight = 360
            try long.setFrameRate(numerator:30_000,denominator:1001)
            let clock = long.frameClock
            long.duration = clock.seconds(140)
            long.markers = [(0,"01"),(5,"02"),(135,"03")].map {
                Marker(time:clock.seconds($0.0),name:$0.1+" · PRIVATE_BEAT")
            }
            long.camera.useTrackCenter = true
            for (frame,x) in [(0,200.0),(4,200),(5,320),(63,320),(64,330),(134,330),(135,400),(139,400)] {
                let time = clock.seconds(frame)
                let easing:Easing = [4,134].contains(frame) ? .segmentStep : .linear
                long.camera.x.setKey(time:time,value:x,easing:easing)
                long.camera.y.setKey(time:time,value:180,easing:easing)
                long.camera.zoom.setKey(time:time,value:1.5,easing:easing)
            }
            let bounds = Rect(minX:300,minY:160,maxX:340,maxY:200)
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(bounds))])
            var actor = Layer(name:"AuditActor",kind:.vector,art:art,pivot:bounds.center,bounds:bounds)
            actor.anim.x.setKey(time:clock.seconds(5),value:0,easing:.linear)
            actor.anim.x.setKey(time:clock.seconds(64),value:0,easing:.linear)
            actor.anim.x.setKey(time:clock.seconds(65),value:500,easing:.linear)
            actor.anim.x.setKey(time:clock.seconds(66),value:0,easing:.linear)
            long.layers = [actor]
            var audit = AnimationAgent.Stage(project:long,goal:"只读检查：分镜构图和运动",at:0)
            var speed = "", acceleration = "", framing = ""
            for page in 1...3 {
                let args:Object = ["shot":2,"page":page,"pan_speed_limit":1.0,"pan_acceleration_limit":1.0,
                                   "zoom_speed_limit":1.0,"zoom_acceleration_limit":1.0]
                let request = try StudioToolCall(id:"motion-page-\(page)",name:"inspect_shot_motion_limits",arguments:args)
                let motion = audit.read(request)
                _ = try StudioToolSession.Exchange(call:request,output:motion)
                let states = motion["states"] as? [String:String] ?? [:]
                speed += states["pan_speed_states"] ?? ""
                acceleration += states["pan_acceleration_states"] ?? ""
                check(motion["ok"] as? Bool == true && motion["first_frame"] as? Int == 5+(page-1)*60 &&
                      motion["count"] as? Int == (page == 3 ? 10 : 60) &&
                      motion["context_frames"] as? Int == (page == 1 ? 0 : 2) &&
                      motion["has_more"] as? Bool == (page < 3) && motion["cross_cut_derivatives"] as? Bool == false &&
                      motion["fps_denominator"] as? Int == 1001,"shot motion page owns exact frames and does not cross cuts")
                let read = try StudioToolCall(id:"framing-page-\(page)",name:"inspect_shot_framing",
                    arguments:["shot":2,"page":page,"targets":"AuditActor","safe_margin_px":0])
                let receipt = audit.read(read)
                _ = try StudioToolSession.Exchange(call:read,output:receipt)
                framing += receipt["frame_states"] as? String ?? ""
                check(receipt["ok"] as? Bool == true && receipt["scope_is_page"] as? Bool == true &&
                      receipt["has_more"] as? Bool == (page < 3) &&
                      (receipt["subjects"] as? [Object])?.first?["id"] as? String == actor.id.uuidString,
                      "shot framing page preserves subject identity and reports its own coverage")
            }
            let speeds = Array(speed), accelerations = Array(acceleration), frames = Array(framing)
            check(speeds.count == 130 && speeds.first == "-" && speeds.filter { $0 == "O" }.count == 1 &&
                  speeds.indices.contains(59) && speeds[59] == "O",
                  "shot motion: no false hard-cut speed spike or duplicated boundary sample")
            check(accelerations.count == 130 && accelerations.filter { $0 == "O" }.count == 2 &&
                  accelerations.indices.contains(60) && accelerations[59] == "O" && accelerations[60] == "O",
                  "shot motion: cross-page acceleration is retained")
            check(frames.count == 130 && frames.indices.contains(60) && frames[60] == "O" &&
                  frames.filter { $0 == "O" }.count == 1,"shot framing: exact crop frame survives pagination")
            let badPage = try StudioToolCall(id:"framing-out-of-range",name:"inspect_shot_framing",
                arguments:["shot":2,"page":4,"targets":"AuditActor","safe_margin_px":0])
            check(audit.read(badPage)["ok"] as? Bool == false && audit.draft == long,
                  "shot audit rejects an out-of-range page and does not mutate")
            var ordinary = AnimationAgent.Stage(project:long,goal:"检查第2镜",at:0)
            let diagnosticRead = try StudioToolCall(id:"framing-no-write",name:"inspect_shot_framing",
                arguments:["shot":2,"page":1,"targets":"AuditActor","safe_margin_px":0])
            check(ordinary.read(diagnosticRead)["ok"] as? Bool == true && !ordinary.observed && !ordinary.checkedAfterEdit,
                  "shot diagnostics cannot authorize or verify edits")
        }
        let p = try base(24,1)
        let wire = try StudioBridge.scopedPlan("{\"actions\":[" + json + "]}")
        let exact = try await builtin(goal,p)
        check(exact.actions == wire.actions && !exact.clearFirst &&
              StudioActions.checkedModelPlan(wire,prompt:goal).actions == wire.actions,
              "numbered shot: exact local action and checked wire")
        check(StudioToolFinder.id("单镜构图") == id && StudioDirectory.items.contains { $0.id == id && $0.prompt == goal },
              "numbered shot: discoverable executable entry")
        for bad in ["把第2镜改成定镜20%","把第2镜改成推近81%","把第0镜改成定镜","把第2镜改成缓慢推近12%；清空画布",
                    "把第2镜改成缓慢推近12%；导出 MP4","不要把第2镜改成缓慢推近12%","把第3镜改成缓慢推近12%"] {
            check(StudioActions.checkedModelPlan(wire,prompt:bad).actions.isEmpty,"numbered shot: no substitution " + bad)
        }
        for invalid in [json.replacingOccurrences(of:",\"value\":12",with:""),
                        json.replacingOccurrences(of:"\"from\":2",with:"\"from\":true"),
                        json.replacingOccurrences(of:"\"shape\":\"push\"",with:"\"shape\":\"move\""),
                        json.replacingOccurrences(of:"\"shape\":\"push\"",with:"\"shape\":\"push\",\"path\":\"/x\"")] {
            check((try? StudioBridge.scopedPlan("{\"actions\":["+invalid+"]}")) == nil,"numbered shot: strict wire")
        }
        for rate in [(24,1),(30_000,1001),(120,1)] {
            let source = try base(rate.0,rate.1)
            guard let q = PreparedPlan.baked(exact, project: source, at: 0).editedProject else {
                check(false,"numbered shot: missing native project \(rate)");continue
            }
            var only = source; only.camera = q.camera
            check(only == q && source.camera.x.keys.map(\.id) == q.camera.x.keys.map(\.id) &&
                  q.camera.x.keys[4].editorialLabel == .green,"numbered shot: IDs and non-camera fields untouched")
            // Independent oracle: one quintic slow move across unequal key spacings.
            for i in 0..<288 {
                let t = source.frameClock.seconds(i)/4
                let now = Pose(project:q,time:t).camera
                if (96..<192).contains(i) {
                    let f = min(1,Double(i-96)/92)
                    let e = 6*pow(f,5)-15*pow(f,4)+10*pow(f,3)
                    check(now.center == Vec2(320,180) && abs(now.zoom-(1.25+0.15*e))<1e-9,"numbered shot: monotone retake at \(i)")
                } else {
                    let previous = Pose(project:source,time:t).camera
                    check(now.center == previous.center && now.zoom == previous.zoom,"numbered shot: other subframes invariant \(i)")
                }
            }
            for frame in [0,23,24,41,47,48,71] {
                let t = q.frameClock.seconds(frame)
                let old = try StandaloneSVG.encode(source,time:t), new = try StandaloneSVG.encode(q,time:t)
                check((old != new) == [41,47].contains(frame),"numbered shot: real SVG projection \(frame)")
            }
        }
        for (input,first,last) in [("把第2镜改成缓慢拉远",1.45*1.12,1.45),("把第2镜改成定镜",1.25,1.25),
                                   ("单镜构图 第2镜 移到中心400,205 倍率1.5",1.25,1.5)] {
            let local = try await builtin(input,p)
            let q = PreparedPlan.baked(local, project: p, at: 0).editedProject
            check(q.map { abs($0.camera.zoom.value(at:1)-first) < 1e-8 &&
                abs($0.camera.zoom.value(at:47/24)-last) < 1e-8 } == true,"numbered shot: \(input)")
            if input.hasPrefix("单镜") {
                check(q?.camera.x.value(at:47/24) == 400 && q?.camera.y.value(at:47/24) == 205,"numbered shot: authored end centre")
            }
        }
        // Both endpoints can be authored explicitly, or one new composition
        // can be held across the entire protected shot.
        let modes = [
            ("单镜构图 第2镜 固定中心400,205 倍率1.5",
             #"{"preset":"shot_reframe","target":"camera","from":2,"shape":"compose","x":400,"y":205,"value":1.5}"#,
             [400.0,205,1.5],[400.0,205,1.5]),
            ("单镜构图 第2镜 起点中心320,180 倍率1.2 终点中心400,205 倍率1.5",
             #"{"preset":"shot_reframe","target":"camera","from":2,"shape":"path","moveX":320,"moveY":180,"size":1.2,"x":400,"y":205,"value":1.5}"#,
             [320.0,180,1.2],[400.0,205,1.5])
        ]
        for (input,actionJSON,opening,closing) in modes {
            let local = try await builtin(input,p)
            let scoped = try StudioBridge.scopedPlan("{\"actions\":["+actionJSON+"]}")
            check(local.actions == scoped.actions && StudioActions.checkedModelPlan(scoped,prompt:input).actions == scoped.actions,
                  "numbered shot: new mode exact local and model contract")
            guard let q = PreparedPlan.baked(local, project: p, at: 0).editedProject else {
                check(false,"numbered shot: new mode failed native edit");continue
            }
            var expected = p; expected.camera = q.camera
            check(expected == q && q.camera.x.keys.map(\.id) == p.camera.x.keys.map(\.id),
                  "numbered shot: explicit framing preserves project and key identities")
            for i in 0..<288 {
                let t = p.frameClock.seconds(i)/4
                let now = Pose(project:q,time:t).camera
                if (96..<192).contains(i) {
                    let u = min(1,Double(i-96)/92)
                    let e = 6*pow(u,5)-15*pow(u,4)+10*pow(u,3)
                    let v = zip(opening,closing).map { $0.0+($0.1-$0.0)*e }
                    check(abs(now.center.x-v[0])<1e-8 && abs(now.center.y-v[1])<1e-8 && abs(now.zoom-v[2])<1e-8,
                          "numbered shot: explicit endpoints at subframe \(i)")
                } else {
                    let old = Pose(project:p,time:t).camera
                    check(now.center == old.center && now.zoom == old.zoom,"numbered shot: adjacent shot unchanged")
                }
            }
            let changed = actionJSON.replacingOccurrences(of:"\"x\":400",with:"\"x\":401")
            let wrong = try StudioBridge.scopedPlan("{\"actions\":["+changed+"]}")
            check(StudioActions.checkedModelPlan(wrong,prompt:input).actions.isEmpty,
                  "numbered shot: Agent cannot substitute explicit center")
            var stage = AnimationAgent.Stage(project:p,goal:input,at:0)
            func call(_ name:String,_ args:[String:Any]) throws -> StudioToolCall {
                try .init(id:"shot-mode",name:name,arguments:args)
            }
            let d = stage.read(try call("describe_tool",["id":id,"page":1]))
            let pages = d["pages"] as? Int ?? 1
            if pages > 1 { for page in 2...pages { _ = stage.read(try call("describe_tool",["id":id,"page":page])) } }
            let apply = try call("apply_edit",["action_json":actionJSON])
            check(stage.prepare(apply) == nil,"numbered shot: new mode requires before read")
            let read = try call("inspect_shot_camera",["shot":2])
            _ = stage.read(read)
            check(stage.prepare(apply)?.actions == scoped.actions,"numbered shot: Agent can stage exact new mode")
        }
        let missing = modes[1].1.replacingOccurrences(of:",\"size\":1.2",with:"")
        check((try? StudioBridge.scopedPlan("{\"actions\":["+missing+"]}")) == nil,
              "numbered shot: missing initial zoom cannot default")
        let invalidPath = try await builtin("单镜构图 第2镜 起点中心1,1 倍率2 终点中心400,205 倍率1.5",p)
        check(PreparedPlan.baked(invalidPath, project: p, at: 0).editedProject == nil,"numbered shot: invalid opening composition rejected")
        // Native auto-fit: moving subject, fixed safe viewport, exact request.
        var fitted = p
        let bounds = Rect(minX:480,minY:130,maxX:540,maxY:190)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(bounds))])
        var actor = Layer(name:"FitActor",kind:.vector,order:0,art:art,pivot:bounds.center,bounds:bounds)
        actor.anim.x.setKey(time:p.frameClock.seconds(24),value:0)
        actor.anim.x.setKey(time:p.frameClock.seconds(47),value:40)
        fitted.layers.append(actor)
        let fitGoal = "单镜构图 第2镜 自动适配 FitActor 边距20"
        let fitPlan = try await builtin(fitGoal,fitted)
        if let action = fitPlan.actions.first,let shot = StudioShotFraming.Shot(2,in:fitted) {
            check(action.shape == "fit" && action.switchTo == "FitActor" && action.value == 20,
                  "shot fit: exact local action")
            check((shot.fitOutsideCount(action,in:fitted) ?? 0) > 0,"shot fit: original clipping")
            if let fixed = PreparedPlan.baked(fitPlan, project: fitted, at: 0).editedProject,
               let next = StudioShotFraming.Shot(2,in:fixed) {
                var only = fitted; only.camera = fixed.camera
                check(fixed == only && next.fitOutsideCount(action,in:fixed) == 0,"shot fit: all frames safe, camera only")
                for f in [0,23,48,71] {
                    let t = fitted.frameClock.seconds(f)
                    check(fitted.camera.x.value(at:t) == fixed.camera.x.value(at:t) &&
                          fitted.camera.y.value(at:t) == fixed.camera.y.value(at:t) &&
                          fitted.camera.zoom.value(at:t) == fixed.camera.zoom.value(at:t),"shot fit: adjacent frame unchanged")
                }
            } else { check(false,"shot fit: native replacement") }
            var impossible = action; impossible.value = 200
            check(shot.replacement(impossible,in:fitted) == nil,"shot fit: impossible margin")
            var missing = action; missing.switchTo = "MissingFitActor"
            check(shot.replacement(missing,in:fitted) == nil,"shot fit: missing target")
            var stage = AnimationAgent.Stage(project:fitted,goal:fitGoal,at:0)
            let read = try StudioToolCall(id:"fit-read",name:"inspect_shot_camera",arguments:["shot":2])
            let beforeFit = stage.read(read)
            check(beforeFit["fit_available"] as? Bool == true && (beforeFit["fit_outside_frames"] as? Int ?? 0) > 0,
                  "shot fit: native candidate receipt")
            _ = stage.read(try StudioToolCall(id:"fit-discover",name:"describe_tool",arguments:["id":id,"page":1]))
            let fitJSON = #"{"preset":"shot_reframe","target":"camera","from":2,"shape":"fit","switchTo":"FitActor","value":20}"#
            let write = try StudioToolCall(id:"fit-write",name:"apply_edit",arguments:["action_json":fitJSON])
            if let requested = stage.prepare(write) {
                let prepared = PreparedPlan.baked(requested, project: stage.draft, at: 0)
                _ = AnimationAgent.Stage.receiving(&stage,prepared:prepared,requested:requested)
                let afterFit = stage.read(read)
                check(afterFit["fit_verified"] as? Bool == true && afterFit["fit_outside_frames"] as? Int == 0,
                      "shot fit: native post-edit receipt")
            } else { check(false,"shot fit: Agent prepare") }
        } else { check(false,"shot fit: parser and protected shot") }
        // A translated bone changes the visible vector without changing the
        // layer's authored bounds or transform. Both inspections and auto-fit
        // must use the native evaluated drawing.
        var skinned = p
        let skinBounds = Rect(minX:480,minY:130,maxX:540,maxY:190)
        let skinArt = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(skinBounds))])
        var bone = Bone(name:"FitMotionBone",head:Vec2(510,160),length:40)
        bone.anim.x.setKey(time:p.frameClock.seconds(24),value:0)
        bone.anim.x.setKey(time:p.frameClock.seconds(47),value:60)
        let skinLayer = Layer(name:"FitSkinned",kind:.vector,order:0,art:skinArt,
                              pivot:skinBounds.center,bounds:skinBounds,boundBoneIDs:[bone.id],bindingMode:.rigid)
        skinned.bones.append(bone); skinned.layers.append(skinLayer)
        let early = StudioShotFraming.framingBounds(skinLayer.id,pose:Pose(project:skinned,time:p.frameClock.seconds(24)))
        let late = StudioShotFraming.framingBounds(skinLayer.id,pose:Pose(project:skinned,time:p.frameClock.seconds(47)))
        // The evaluated drawing includes its default stroke, hence the 1 px outset.
        check(early.map { abs($0.minX-479)<1e-6 && $0.width == 62 && $0.height == 62 } == true &&
              late.map { abs($0.minX-539)<1e-6 && $0.width == 62 && $0.minY == early?.minY && $0.maxY == early?.maxY } == true,
              "framing: evaluated rigid bone moves vector bounds")
        let skinGoal = "单镜构图 第2镜 自动适配 FitSkinned 边距20"
        if let action = StudioShotFraming.command(skinGoal),let shot = StudioShotFraming.Shot(2,in:skinned) {
            check((shot.fitOutsideCount(action,in:skinned) ?? 0)>0,"framing: detects bone-driven clipping")
            if let camera = shot.replacement(action,in:skinned) {
                var fixed = skinned; fixed.camera = camera
                check(shot.fitOutsideCount(action,in:fixed) == 0,"framing: bone-driven motion safe after camera fit")
            } else { check(false,"framing: skinned candidate") }
            var stage = AnimationAgent.Stage(project:skinned,goal:"只读检查：构图",at:0)
            let read = try StudioToolCall(id:"skin-frame",name:"inspect_layer_framing",
                                          arguments:["target":"FitSkinned","first_frame":24,"count":24,"safe_margin_px":20])
            let receipt = stage.read(read)
            check(receipt["bounds_kind"] as? String == "evaluated_geometry_aabb_not_rendered" &&
                  receipt["status"] as? String == "outside_safe_frame" && receipt["pixel_verified"] as? Bool == false,
                  "framing: read-only audit uses evaluated geometry")
        } else { check(false,"framing: skinned shot setup") }
        // Follow can solve a moving subject that cannot fit any fixed
        // in-stage camera. Existing keys and cut boundaries remain intact.
        var chase = p
        let chaseBounds = Rect(minX:10,minY:150,maxX:50,maxY:190)
        let chaseArt = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(chaseBounds))])
        var runner = Layer(name:"FitRunner",kind:.vector,order:0,art:chaseArt,pivot:chaseBounds.center,bounds:chaseBounds)
        runner.anim.x.setKey(time:p.frameClock.seconds(24),value:0,easing:.linear)
        runner.anim.x.setKey(time:p.frameClock.seconds(47),value:580,easing:.linear)
        chase.layers.append(runner)
        let followGoal = "单镜构图 第2镜 自动跟拍 FitRunner 边距20"
        if let follow = StudioShotFraming.command(followGoal),let shot = StudioShotFraming.Shot(2,in:chase) {
            var fixed = follow; fixed.shape = "fit"
            check(follow.shape == "follow" && shot.replacement(fixed,in:chase) == nil,
                  "shot follow: fixed viewport infeasible")
            if let camera = shot.replacement(follow,in:chase) {
                var candidate = chase; candidate.camera = camera
                check(shot.fitOutsideCount(follow,in:candidate) == 0 &&
                      camera.x.value(at:shot.end) > camera.x.value(at:shot.begin)+400,
                      "shot follow: native moving viewport covers all frames")
                check(camera.x.keys.map(\.id) == chase.camera.x.keys.map(\.id) &&
                      camera.y.keys.map(\.id) == chase.camera.y.keys.map(\.id) &&
                      camera.zoom.keys.map(\.id) == chase.camera.zoom.keys.map(\.id),
                      "shot follow: all authored identities retained")
                for f in [0,23,48,71] {
                    let time = chase.frameClock.seconds(f)
                    check(camera.x.value(at:time) == chase.camera.x.value(at:time) &&
                          camera.zoom.value(at:time) == chase.camera.zoom.value(at:time),"shot follow: adjacent shots unchanged")
                }
                var stage = AnimationAgent.Stage(project:chase,goal:followGoal,at:0)
                let read = try StudioToolCall(id:"follow-read",name:"inspect_shot_camera",arguments:["shot":2])
                let receipt = stage.read(read)
                check(receipt["fit_mode"] as? String == "follow" && receipt["fit_available"] as? Bool == true,
                      "shot follow: native candidate receipt")
                _ = stage.read(try StudioToolCall(id:"follow-discover",name:"describe_tool",arguments:["id":id,"page":1]))
                let json = #"{"preset":"shot_reframe","target":"camera","from":2,"shape":"follow","switchTo":"FitRunner","value":20}"#
                let call = try StudioToolCall(id:"follow-write",name:"apply_edit",arguments:["action_json":json])
                if let requested = stage.prepare(call) {
                    let result = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(requested, project: stage.draft, at: 0),requested:requested)
                    let after = stage.read(read)
                    check(result["ok"] as? Bool == true && after["fit_verified"] as? Bool == true,
                          "shot follow: native edit and replay verification")
                } else { check(false,"shot follow: Agent prepare") }
            } else { check(false,"shot follow: feasible candidate") }
        } else { check(false,"shot follow: parser or shot") }
        check(StudioShotFraming.Shot.followAxis([(0,10),(90,100)],preferred:[0,100],times:[0,1],speed:50) == nil,
              "shot follow: speed-infeasible path rejected")
        check(StudioShotFraming.Shot.followAxis([(0,100),(90,100)],preferred:[0,100],times:[0,1],speed:50) == [40,90],
              "shot follow: backward reachability chooses feasible initial centre")
        // Smooth follow: true cubic curves with shared tangents, bounded
        // continuous derivatives, and all-frame coverage on a protected shot.
        var smoothProject = p
        let smoothBounds = Rect(minX:180,minY:150,maxX:220,maxY:190)
        let smoothArt = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(smoothBounds))])
        var smoothActor = Layer(name:"SmoothActor",kind:.vector,order:0,art:smoothArt,pivot:smoothBounds.center,bounds:smoothBounds)
        smoothActor.anim.x.setKey(time:p.frameClock.seconds(24),value:0,easing:.linear)
        smoothActor.anim.x.setKey(time:p.frameClock.seconds(47),value:180,easing:.linear)
        smoothProject.layers.append(smoothActor)
        let smoothGoal = "单镜构图 第2镜 平滑跟拍 SmoothActor 边距20"
        if let action = StudioShotFraming.command(smoothGoal),let shot = StudioShotFraming.Shot(2,in:smoothProject),
           let camera = shot.replacement(action,in:smoothProject) {
            var fixed = smoothProject; fixed.camera = camera
            check(action.shape == "smoothFollow" && shot.smoothVerified(in:camera) &&
                  shot.fitOutsideCount(action,in:fixed) == 0,"smooth follow: native curve, derivative and geometry checks")
            check(camera.x.keys.map(\.id) == smoothProject.camera.x.keys.map(\.id) &&
                  camera.x.keys.filter { $0.time >= shot.begin && $0.time < shot.end }.allSatisfy { $0.easing == .bezier },
                  "smooth follow: preserves authored IDs and writes cubic curves")
            var stage = AnimationAgent.Stage(project:smoothProject,goal:smoothGoal,at:0)
            let read = try StudioToolCall(id:"smooth-read",name:"inspect_shot_camera",arguments:["shot":2])
            let before = stage.read(read)
            check(before["fit_mode"] as? String == "smoothFollow" && before["fit_motion_bounds_xy"] as? [Double] != nil,
                  "smooth follow: candidate derivative bounds")
            _ = stage.read(try StudioToolCall(id:"smooth-discover",name:"describe_tool",arguments:["id":id,"page":1]))
            let json = #"{"preset":"shot_reframe","target":"camera","from":2,"shape":"smoothFollow","switchTo":"SmoothActor","value":20}"#
            let call = try StudioToolCall(id:"smooth-write",name:"apply_edit",arguments:["action_json":json])
            if let requested = stage.prepare(call) {
                let result = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(requested, project: stage.draft, at: 0),requested:requested)
                let after = stage.read(read)
                check(result["ok"] as? Bool == true && after["fit_verified"] as? Bool == true &&
                      after["fit_motion_bounds_xy"] as? [Double] == before["fit_motion_bounds_xy"] as? [Double],
                      "smooth follow: same native derivative evidence after edit")
            } else { check(false,"smooth follow: Agent prepare") }
        } else { check(false,"smooth follow: candidate") }
        // Explicit densification fills only the selected shot's missing frame
        // keys. Replay must be deterministic for the native Agent verifier.
        let denseGoal = "单镜构图 第2镜 加密平滑跟拍 SmoothActor 边距20"
        if let action = StudioShotFraming.command(denseGoal),let shot = StudioShotFraming.Shot(2,in:smoothProject),
           let camera = shot.replacement(action,in:smoothProject) {
            var fixed = smoothProject; fixed.camera = camera
            check(action.shape == "denseSmoothFollow" && shot.replacement(action,in:smoothProject) == camera &&
                  shot.smoothVerified(in:camera) && shot.fitOutsideCount(action,in:fixed) == 0,
                  "dense follow: deterministic native replay with coverage and continuous derivative checks")
            for (old,new) in zip([smoothProject.camera.x,smoothProject.camera.y,smoothProject.camera.zoom],
                                 [camera.x,camera.y,camera.zoom]) {
                let outside = { (track:Track) in track.keys.filter { !(shot.begin...shot.end).contains($0.time) } }
                let inner = new.keys.filter { (shot.begin...shot.end).contains($0.time) }
                check(outside(old) == outside(new) && inner.map(\.time) == (shot.first...shot.last).map { smoothProject.frameClock.seconds($0) } &&
                      old.keys.allSatisfy { key in new.keys.contains { $0.id == key.id && $0.time == key.time && $0.editorialLabel == key.editorialLabel } },
                      "dense follow: every existing key identity, label and adjacent shot is retained")
            }
            check((try? ProjectFile.validate(fixed)) != nil,"dense follow: native project validation")
            var stage = AnimationAgent.Stage(project:smoothProject,goal:denseGoal,at:0)
            let read = try StudioToolCall(id:"dense-read",name:"inspect_shot_camera",arguments:["shot":2])
            let receipt = stage.read(read)
            check(receipt["fit_available"] as? Bool == true &&
                  receipt["fit_candidate_keys_xyz"] as? [Int] == [24,24,24],
                  "dense follow: exact candidate key count is visible before applying")
            let contract = stage.read(try StudioToolCall(id:"dense-contract1",name:"describe_tool",arguments:["id":id,"page":1]))
            if let pages = contract["pages"] as? Int,pages > 1 {
                for page in 2...pages {
                    _ = stage.read(try StudioToolCall(id:"dense-contract\(page)",name:"describe_tool",arguments:["id":id,"page":page]))
                }
            }
            let json = #"{"preset":"shot_reframe","target":"camera","from":2,"shape":"denseSmoothFollow","switchTo":"SmoothActor","value":20}"#
            let call = try StudioToolCall(id:"dense-write",name:"apply_edit",arguments:["action_json":json])
            if let requested = stage.prepare(call) {
                let result = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(requested, project: stage.draft, at: 0),requested:requested)
                let after = stage.read(read)
                check(result["ok"] as? Bool == true && after["fit_verified"] as? Bool == true &&
                      stage.draft.camera == camera,"dense follow: exact native Agent edit and verification")
            } else { check(false,"dense follow: Agent prepare") }
        } else { check(false,"dense follow: candidate") }
        if let straight = StudioShotFraming.Shot.smoothSegments(values:[0,10,30],times:[0,1,3]),
           let m = StudioShotFraming.Shot.cubicMotionBounds(values:[0,10,30],times:[0,1,3],segments:straight) {
            check(abs(m.speed-10)<1e-8 && m.acceleration<1e-8,"smooth follow: linear motion analytic bounds")
        } else { check(false,"smooth follow: analytic helper") }
        if let turn = StudioShotFraming.Shot.smoothSegments(values:[0,10,0],times:[0,1,2]) {
            check(turn[0].c2 == 1 && turn[1].c1 == 0,"smooth follow: zero shared tangent at reversal")
        } else { check(false,"smooth follow: reversal") }
        check(StudioShotFraming.Shot.cubicMotionBounds(values:[0,10,20],times:[0,1,2],segments:[(0,1),(0.5,1)]) == nil,
              "smooth follow: discontinuous velocity rejected")
        // Exact constant-velocity corridor feasibility: an oscillating
        // preferred path can be replaced with a stationary or steady line.
        let stationary = StudioShotFraming.Shot.linearFollowAxis([(0,10),(4,14),(2,12)],preferred:[0,14,2],times:[0,1,2],speed:50)
        check(stationary?.count == 3 && stationary?.allSatisfy { abs($0-16.0/3)<1e-8 } == true,
              "smooth follow corridor: stationary feasible despite oscillating preference")
        if let steady = StudioShotFraming.Shot.linearFollowAxis([(0,2),(4,6),(8,10)],preferred:[0,5,10],times:[0,1,2],speed:5) {
            check(steady == [2,5,8],"smooth follow corridor: minimum-speed straight line")
            if let segments = StudioShotFraming.Shot.smoothSegments(values:steady,times:[0,1,2]),
               let bounds = StudioShotFraming.Shot.cubicMotionBounds(values:steady,times:[0,1,2],segments:segments) {
                check(abs(bounds.speed-3)<1e-8 && bounds.acceleration<1e-8,"smooth follow corridor: continuous derivative proof")
            } else { check(false,"smooth follow corridor: derivative proof") }
        } else { check(false,"smooth follow corridor: feasible line") }
        check(StudioShotFraming.Shot.linearFollowAxis([(0,0),(10,10),(0,0)],preferred:[0,10,0],times:[0,1,2],speed:100) == nil,
              "smooth follow corridor: impossible reversal on a straight line")
        check(StudioShotFraming.Shot.linearFollowAxis([(0,0),(10,10)],preferred:[0,10],times:[0,1],speed:9) == nil,
              "smooth follow corridor: speed cap")
        check(StudioShotFraming.Shot.linearFollowAxis([(0,1),(0,1)],preferred:[0,0],times:[0,0],speed:1) == nil,
              "smooth follow corridor: duplicate times rejected")
        // Multi-subject union, ordered per-target coverage and atomic rejection.
        var pair = fitted
        let partnerBounds = Rect(minX:60,minY:150,maxX:120,maxY:210)
        let partnerArt = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(partnerBounds))])
        let partner = Layer(name:"FitPartner",kind:.vector,order:1,art:partnerArt,pivot:partnerBounds.center,bounds:partnerBounds)
        pair.layers.append(partner)
        let pairGoal = "单镜构图 第2镜 自动适配 FitActor,FitPartner 边距20"
        let pairPlan = try await builtin(pairGoal,pair)
        if let action = pairPlan.actions.first,let shot = StudioShotFraming.Shot(2,in:pair) {
            check(action.shape == "fit" && action.switchTo == "FitActor,FitPartner","shot fit pair: exact list")
            check(StudioShotFraming.command(pairGoal.replacingOccurrences(of:",",with:"，")) == action,
                  "shot fit pair: Chinese delimiter canonicalized")
            let initial = shot.fitCoverage(action,in:pair)
            check(initial?.targetOutsideFrames.count == 2 && (initial?.outsideFrames ?? 0) > 0,"shot fit pair: both measured")
            if let fixed = PreparedPlan.baked(pairPlan, project: pair, at: 0).editedProject,let next = StudioShotFraming.Shot(2,in:fixed) {
                var only = pair; only.camera = fixed.camera
                let coverage = next.fitCoverage(action,in:fixed)
                check(fixed == only && coverage?.outsideFrames == 0 && coverage?.targetOutsideFrames == [0,0],
                      "shot fit pair: both subjects safe on every frame; camera only")
            } else { check(false,"shot fit pair: native replacement") }
            var alias = action; alias.switchTo = "FitActor,"+actor.id.uuidString
            check(shot.replacement(alias,in:pair) == nil,"shot fit pair: same layer by two identities rejected")
            var hidden = pair
            if let i = hidden.layerIndex(partner.id) {
                hidden.layers[i].anim.opacity.setKey(time:p.frameClock.seconds(30),value:0)
                check(shot.replacement(action,in:hidden) == nil,"shot fit pair: hidden participant rejects whole fit")
            }
            var stage = AnimationAgent.Stage(project:pair,goal:pairGoal,at:0)
            let read = try StudioToolCall(id:"pair-read",name:"inspect_shot_camera",arguments:["shot":2])
            let beforePair = stage.read(read)
            check(beforePair["fit_available"] as? Bool == true && beforePair["fit_target_count"] as? Int == 2,
                  "shot fit pair: candidate receipt")
            _ = stage.read(try StudioToolCall(id:"pair-discover",name:"describe_tool",arguments:["id":id,"page":1]))
            let wrong = #"{"preset":"shot_reframe","target":"camera","from":2,"shape":"fit","switchTo":"FitActor","value":20}"#
            let wrongCall = try StudioToolCall(id:"pair-wrong",name:"apply_edit",arguments:["action_json":wrong])
            check(stage.prepare(wrongCall) == nil,"shot fit pair: cannot omit participant")
            let json = #"{"preset":"shot_reframe","target":"camera","from":2,"shape":"fit","switchTo":"FitActor,FitPartner","value":20}"#
            let call = try StudioToolCall(id:"pair-write",name:"apply_edit",arguments:["action_json":json])
            if let requested = stage.prepare(call) {
                let result = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(requested, project: stage.draft, at: 0),requested:requested)
                check(result["ok"] as? Bool == true,"shot fit pair: native Agent write")
                let afterPair = stage.read(read)
                check(afterPair["fit_verified"] as? Bool == true && afterPair["fit_target_outside_frames"] as? [Int] == [0,0],
                      "shot fit pair: ordered post-edit evidence")
            } else { check(false,"shot fit pair: Agent prepare") }
        } else { check(false,"shot fit pair: exact action") }
        // A character group is one requested subject, even when it contains
        // nested switches and hidden alternate drawings outside the stage.
        var grouped = pair
        var body = actor, face = partner
        let root = Layer(name:"FitCharacter",kind:.group,order:10)
        var switcher = Layer(name:"FitExpression",kind:.switchLayer,parentID:root.id,order:11)
        body.parentID = root.id
        face.parentID = switcher.id
        var alternative = face
        alternative.id = UUID(); alternative.name = "FitInactive"
        alternative.anim.x.setKey(time:0,value:5000)
        switcher.childIDs = [face.id,alternative.id]
        grouped.layers.removeAll { $0.id == body.id || $0.id == face.id }
        grouped.layers.append(contentsOf:[root,switcher,body,face,alternative])
        let groupGoal = "单镜构图 第2镜 自动适配 FitCharacter 边距20"
        if let action = StudioShotFraming.command(groupGoal),let shot = StudioShotFraming.Shot(2,in:grouped) {
            check(StudioShotFraming.fitMembers(action.switchTo,in:grouped)?.first?.count == 3,
                  "shot fit group: expands nested drawable descendants")
            if let camera = shot.replacement(action,in:grouped) {
                var fixed = grouped; fixed.camera = camera
                check(shot.fitCoverage(action,in:fixed)?.targetOutsideFrames == [0],
                      "shot fit group: active drawing and body inside, inactive alternative excluded")
            } else { check(false,"shot fit group: candidate with inactive offstage drawing") }
            var overlap = action; overlap.switchTo = "FitCharacter,FitActor"
            check(shot.replacement(overlap,in:grouped) == nil,"shot fit group: rejects child selected twice")
            var hidden = grouped
            if let i = hidden.layerIndex(root.id) {
                hidden.layers[i].visible = false
                check(shot.replacement(action,in:hidden) == nil,"shot fit group: entirely hidden root rejected")
            }
            var switched = grouped
            if let i = switched.layerIndex(switcher.id) {
                switched.layers[i].anim.switchIndex.setKey(time:p.frameClock.seconds(35),value:1)
                check(shot.replacement(action,in:switched) == nil,
                      "shot fit group: newly active offstage drawing makes whole shot infeasible")
            }
            var stage = AnimationAgent.Stage(project:grouped,goal:groupGoal,at:0)
            let read = try StudioToolCall(id:"group-read",name:"inspect_shot_camera",arguments:["shot":2])
            let receipt = stage.read(read)
            check(receipt["fit_target_count"] as? Int == 1 &&
                  receipt["fit_target_leaf_counts"] as? [Int] == [3] &&
                  receipt["fit_target_group_flags"] as? [Bool] == [true] &&
                  receipt["fit_available"] as? Bool == true,"shot fit group: native Agent preflight receipt")
        } else { check(false,"shot fit group: exact action") }
        for invalid in ["A,A","A,,B",",A","A,","A,B,C,D,E","A/B"] {
            check(StudioShotFraming.command("单镜构图 第2镜 自动适配 "+invalid+" 边距20") == nil,
                  "shot fit pair: invalid list "+invalid)
        }
        check(StudioShotFraming.Shot.fitComposition(Rect(minX:2,minY:120,maxX:40,maxY:180),width:640,height:360,margin:20) == nil,
              "shot fit: stage edge cannot satisfy required margin at maximum zoom")
        check(StudioShotFraming.Shot.fitComposition(Rect(minX:5,minY:120,maxX:40,maxY:180),width:640,height:360,margin:20) != nil,
              "shot fit: near-edge subject has feasible composition")
        let crop = try await builtin("单镜构图 第2镜 移到中心1,1 倍率2",p)
        check(PreparedPlan.baked(crop, project: p, at: 0).editedProject == nil,"numbered shot: no out-of-canvas move")
        let corrupt:[(inout Project)->Void] = [
            { $0.markers?.remove(at:1) }, { $0.markers?.remove(at:2) },
            { $0.camera.y.keys[4].easing = .segmentStep },
            { $0.markers?.append(Marker(time:1.5,name:"CUT")) },
            { $0.markers?[1].time += 0.0001 }, { $0.markers?[1].name = "3 · Jump" },
            { $0.camera.zoom.keys[1].easing = .linear }, { $0.camera.y.keys.remove(at:7) },
            { $0.camera.x.muted = true }, { $0.camera.useTrackCenter = false },
            { $0.camera.multiplane = MultiplaneCamera() }
        ]
        for bad in corrupt {
            var badProject = p; bad(&badProject)
            let copy = badProject
            let result = StudioShotFraming().apply(wire.actions[0],at:0,in:&badProject)
            check(result.status.hasPrefix("bad") && badProject == copy,"numbered shot: unprotected cut or unsupported camera")
        }
        let local = AppModel(); local.project = p; local.plannerKind = .cloud
        await local.sendChat(goal)
        guard let preview = local.pendingStudioReview else { check(false,"numbered shot: no local preview \(local.chatMessages.map(\.text))");return [] }
        check(local.lookupCount == 0 && local.project == p && preview.initialTime == p.frameClock.seconds(47) &&
              preview.summary.first?.contains("第24–47帧") == true,"numbered shot: preview targets actual shot, not playhead")
        try await localAgentBoundaries(p)
        await localLiteralReview(goal,p,preview.proposed)
        local.finishStudioReview(preview,apply:false)
        check(local.project == p && !local.history.canUndo && local.pendingStudioReview == nil,"numbered shot: cancel")
        await local.sendChat("Agent：检查单镜构图 第2镜")
        check(local.lookupCount == 0 && local.chatMessages.last?.text.contains("第24–47帧") == true && local.project == p,
              "numbered shot: private readout")
        let scene:Step = ("inspect_project",["kind":"scene","page":1])
        let find:Step = ("find_capabilities",["query":id,"page":1])
        let describe:Step = ("describe_tool",["id":id,"page":1])
        let read:Step = ("inspect_shot_camera",["shot":2])
        let elsewhere:Step = ("inspect_shot_camera",["shot":3])
        let apply:Step = ("apply_edit",["action_json":json])
        let moved:Step = ("apply_edit",["action_json":json.replacingOccurrences(of:"\"from\":2",with:"\"from\":3")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"review shot"])
        let calls = [scene,find,describe,apply,elsewhere,moved,read,apply,scene,finish,elsewhere,finish,read,finish]
        defer { Agent33Transport.state = nil }
        var proven = Set<String>()
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p
            vm.plannerKind = .cloud; vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
            vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["SECRET_BEAT"],reviewScript:calls)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == calls.count-1 else {
                check(false,"numbered shot: missing Agent preview \(mode) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [3,5,9,11],
                  "numbered shot: deny before inspection, wrong target, generic and unrelated readbacks")
            check(((trace[1]["items"] as? [Object])?.first?["route"] as? String) == "edit" &&
                  (trace[7]["verify_with_inspect_shot_camera"] as? Object)?["shot"] as? Int == 2 &&
                  abs(((trace[12]["last_xy_zoom"] as? [Double])?.last ?? 0)-1.4)<1e-8,"numbered shot: exact readback on \(mode)")
            check(vm.project == p && !vm.history.canUndo && review.proposed == preview.proposed,
                  "numbered shot: approved copy only, same source data across transports")
            vm.finishStudioReview(review,apply:true)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("shot-\(UUID()).animuse-pack")
            defer { try? FileManager.default.removeItem(at:file) }
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            let q = try ProjectPack.load(Data(contentsOf:file)).0
            check(q == preview.proposed && q == vm.project && vm.history.undoStack.count == 1 &&
                  vm.lastStudioReceipt?.tools == [id],"numbered shot: single commit and archive")
            if vm.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            vm.finishStudioReview(review,apply:true)
            vm.undo()
            check(vm.project == p && !vm.history.canUndo,"numbered shot: stale approval cannot replay and one undo")
        }
        if let file = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"] {
            try await shotCameraArchive(URL(fileURLWithPath:file),goal:goal)
        }
        if failures.count == before {
            print("PASS shot_reframe: \(total-start) checks; three intercepted providers, protected cuts, subframe and native SVG, save/reopen and undo.")
        }
        return proven
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    /// Optional real five-shot conversation pack from FilmAgentTests.
    @MainActor static func shotCameraArchive(_ file:URL,goal:String) async throws {
        let bytes = try Data(contentsOf:file), source = try ProjectPack.loadSources(bytes)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:tmp,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:tmp) }
        let staged = try ProjectPack.stageAudio(bytes,in:tmp)
        let p = staged.project
        guard let audio = p.audio, let shot = StudioShotFraming.Shot(2,in:p),
              let count = p.frameClock.count(seconds:p.duration) else { check(false,"missing numbered conversation"); return }
        let vm = AppModel(); vm.project = p
        await vm.sendChat(goal)
        guard let review = vm.pendingStudioReview else { check(false,"missing conversation proposal");return }
        vm.finishStudioReview(review,apply:true)
        let dest = tmp.appendingPathComponent("Reframe.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:tmp.appendingPathComponent(audio.fileName),to:dest,sourceDirectory:tmp)
        let result = try ProjectPack.loadSources(Data(contentsOf:dest))
        let q = result.project
        var baseline = p; baseline.camera = q.camera
        check(result.audio == source.audio && !result.sources.isEmpty && result.sources.count == source.sources.count &&
              source.sources.values.allSatisfy(result.sources.values.contains) &&
              q == baseline && q == review.proposed,"numbered shot: original master, dry stems, role keys, edit and timing roundtrip")
        var changed = 0
        for frame in 0..<count {
            let t = p.frameClock.seconds(frame)
            let a = try StandaloneSVG.encode(p,time:t), b = try StandaloneSVG.encode(q,time:t)
            if a != b { changed += 1 }
            check((a != b) == (frame > shot.first && frame <= shot.last),"numbered shot: independently serialized film frame \(frame)")
        }
        vm.undo()
        check(vm.project == p && changed == shot.last-shot.first,"numbered shot: one film undo restores original")
        print("ARCHIVE shot_reframe: \(changed)/\(count) changed only after the opening in frames \(shot.first)…\(shot.last). \(source.sources.count) dry stems + master.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    /// Pinned real artwork: the intercepted provider must read the authored
    /// pen before and after, rather than claim a visible match from a receipt.
    @MainActor static func selectedOutlineAgent(original:Project,expected:Project,source:URL,scratch:URL,repeated:Bool = false,colored:Bool = false) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        guard let nose = StudioActions.exactLayer("nose",in:original), let old = nose.art?.shapes.first,
              let new = expected.layer(nose.id)?.art?.shapes.first else { check(false,"Kusi Agent outline missing"); return }
        let goal = colored ? "只把 nose 图层的第一个轮廓改成红色 #FF0000，保留 Line1 线宽、压力和填色。"
            : "只把 nose 图层的第一个形状线宽改为 \(repeated ? "3.375" : "13.5") 像素，保留描边色和压力比例。"
        let stage = colored ? "StrokeColor" : repeated ? "RepeatedWidth" : "SelectedWidth"
        let id = StudioPerformance.outline.rawValue
        let read:Step = ("inspect_ink",["target":"nose","shape":0,"time":0,"page":1])
        let action = colored
            ? ##"{"preset":"shape_outline","target":"nose","from":0,"shape":"color","size":0,"color":"#FF0000"}"##
            : repeated ? #"{"preset":"shape_outline","target":"nose","from":0,"shape":"width","size":3.375,"hint":"relative"}"#
            : #"{"preset":"shape_outline","target":"nose","from":0,"shape":"width","size":13.5}"#
        let script:[Step] = [("inspect_project",["kind":"scene","page":1]),
                             ("find_capabilities",["query":id,"page":1]),
                             ("describe_tool",["id":id,"page":1]), read,
                             ("apply_edit",["action_json":action]), read,
                             ("finish_task",["outcome":"complete","note":"已核对指定轮廓的三个压力点"])]
        func widths(_ response:Object) -> [(Int,Double)] {
            (response["stops"] as? [Object] ?? []).compactMap { row in
                guard let j = row["command"] as? Int, let width = row["width"] as? Double else { return nil }
                return (j,width)
            }
        }
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = original
            vm.plannerKind = .cloud; vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
            vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(beforeSend:{ _ in
                check(vm.project == original && !vm.history.canUndo && vm.exportRequests.isEmpty && vm.imported.isEmpty,
                      mode+" Kusi Agent draft never touches live original")
            },expectedGoal:goal,excluded:[".moho",original.mohoOrigin!.sha256],reviewScript:script)
            await vm.sendChat("预演：Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == script.count-1 else {
                check(false,mode+" Kusi Agent review missing: \(Agent33Transport.state?.errors ?? []) \(vm.notices) \(trace)")
                continue
            }
            let before = widths(trace[3]), after = widths(trace[5])
            check(Agent33Transport.state?.errors.isEmpty == true &&
                  trace.allSatisfy({ $0["ok"] as? Bool == true }) &&
                  trace[4]["tool"] as? String == id && trace[3]["layer"] as? String == nose.id.uuidString &&
                  trace[5]["layer"] as? String == nose.id.uuidString && before.count >= 3 && before.count == after.count &&
                  zip(before,after).allSatisfy { a,b in
                      a.0 == b.0 && abs(a.1/old.strokeWidth - b.1/new.strokeWidth) <= 1e-8
                  },mode+" Kusi Agent exact pen scope and pressure checks")
            if colored {
                let oldColors = (trace[3]["stops"] as? [Object] ?? []).compactMap { $0["color"] as? String }
                let newColors = (trace[5]["stops"] as? [Object] ?? []).compactMap { $0["color"] as? String }
                check(oldColors.count >= 3 && oldColors.count == newColors.count &&
                      oldColors.allSatisfy({ $0 == "#000000" }) && newColors.allSatisfy({ $0 == "#FF0000" }) &&
                      zip(before,after).allSatisfy({ $0.1 == $1.1 }),
                      mode+" Kusi Agent exact recolored pressure knots and unchanged widths")
            }
            check(vm.project == original && !vm.history.canUndo && review.proposed == expected,
                  mode+" Kusi Agent draft equals manual inspector")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1 && vm.lastStudioReceipt?.tools == [id] &&
                  vm.lookupCount == 0 && vm.exportRequests.isEmpty,mode+" Kusi Agent single accepted native edit")
            let result = try MohoOverlay.preview(vm.project,original:source)
            check(result.receipt.changedValues == (repeated ? 1 : 2),mode+" selected target: exact source scalar count")
            try result.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-\(stage)-\(mode).moho"))
            vm.undo()
            check(vm.project == original && !vm.history.canUndo,mode+" Kusi Agent exact undo")
        }
    }

    @MainActor static func solidFillAgent(original:Project,expected:Project,nose:Layer,source:URL,scratch:URL) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let target = nose.art!.bounds.center
        let hit = try VectorBucket.sample(layerID:nose.id,seed:target,time:0,in:original)
        check(hit.index == 0 && hit.color == "#A56957","Kusi fill: actual inside-contour source seed")
        let goal = "只修改 nose 图层形状0的纯色填充到 #A56900，保留描边、压力和共享线宽。"
        let act = ##"{"preset":"shape_fill","target":"nose","from":0,"color":"#A56900"}"##
        let paint:Step = ("inspect_bucket",["target":"nose","time":0,"page":1,"x":target.x,"y":target.y])
        let ink:Step = ("inspect_ink",["target":"nose","time":0,"page":1,"shape":0])
        let calls:[Step] = [("inspect_project",["kind":"scene","page":1]),
                           ("find_capabilities",["query":"shape_fill","page":1]),
                           ("describe_tool",["id":"shape_fill","page":1]), paint,ink,
                           ("apply_edit",["action_json":act]), paint,ink,
                           ("finish_task",["outcome":"complete","note":"已核对所选形状的填色和原描边"])]
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = original
            vm.plannerKind = .cloud; vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
            vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(beforeSend:{ _ in
                check(vm.project == original && !vm.history.canUndo && vm.imported.isEmpty && vm.exportRequests.isEmpty,
                      mode+" solid fill: staged only during tool turns")
            },expectedGoal:goal,excluded:[".moho",original.mohoOrigin!.sha256],reviewScript:calls)
            await vm.sendChat("预演：Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard trace.count == calls.count-1, let review = vm.pendingStudioReview else {
                check(false,mode+" solid fill Agent missing review: \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))"); continue
            }
            let before = trace[3]["seed"] as? Object, after = trace[6]["seed"] as? Object
            let penBefore = trace[4]["stops"] as? [Object], penAfter = trace[7]["stops"] as? [Object]
            let a = try JSONSerialization.data(withJSONObject:penBefore ?? [],options:.sortedKeys)
            let b = try JSONSerialization.data(withJSONObject:penAfter ?? [],options:.sortedKeys)
            check(Agent33Transport.state?.errors.isEmpty == true &&
                  trace.allSatisfy({ $0["ok"] as? Bool == true }) &&
                  trace[5]["tool"] as? String == "shape_fill" &&
                  before?["solid_hit"] as? Bool == true && after?["solid_hit"] as? Bool == true &&
                  before?["shape"] as? Int == 0 && after?["shape"] as? Int == 0 &&
                  before?["color"] as? String == "#A56957" && after?["color"] as? String == "#A56900" &&
                  (penBefore?.count ?? 0) >= 3 && a == b,
                  mode+" solid fill: exact shape sampled before/after, original pen unchanged")
            check(vm.project == original && !vm.history.canUndo && review.proposed == expected,
                  mode+" solid fill: deterministic match to native inspector pending consent")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1 && vm.lastStudioReceipt?.tools == ["shape_fill"] &&
                  vm.lookupCount == 0 && vm.exportRequests.isEmpty,mode+" solid fill: one scoped final commit")
            let outcome = try MohoOverlay.preview(vm.project,original:source)
            check(outcome.receipt.changedValues == 2,mode+" solid fill: correct source scope")
            try outcome.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-SolidFill-\(mode).moho"))
            vm.undo()
            check(vm.project == original && !vm.history.canUndo,mode+" solid fill: one undo restores all channels")
        }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterPictureProof() async throws -> Set<String> {
        typealias Object = Agent33Transport.Object
        typealias Step = (String,Object)
        let base = total, before = failures.count
        let id = StudioMasterPicture.id, goal = StudioMasterPicture.example
        let wire = #"{"preset":"master_picture","target":"master","from":2,"to":1,"x":24}"#
        let direct = try StudioBridge.scopedPlan("{\"actions\":["+wire+"]}")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:home) }
        var p = try editorialFixture()
        var alt = p; alt.name = "SECRET_TAKE"
        alt.backgroundHex = "#183565"
        let src = home.appendingPathComponent("candidate.animuse-pack")
        try ProjectPack.save(alt,audioURL:nil,to:src)
        try FilmMasterMedia.add(Data(contentsOf:src),to:&p)
        try p.masterInsert(source:0,start:9,count:16,at:0,scene:"SECRET_SCENE")
        try p.masterInsert(source:0,start:27,count:18,at:1,scene:"SECRET_SCENE")
        try p.masterInsert(source:1,start:43,count:17,at:2,scene:"SECRET_SCENE")
        try p.masterSound(at:1,gain:0.65,lead:2,tail:3,fadeIn:1,fadeOut:4)
        let exact = try await builtin(goal,p)
        check(direct.actions == exact.actions && StudioActions.checkedModelPlan(direct,prompt:goal).actions == exact.actions,
              "picture retake: exact local and wire actions")
        check(StudioDirectory.items.contains { $0.id == id && $0.prompt == goal && $0.group == .edit },
              "picture retake: native directory")
        for bad in ["母片换画面 镜0 源1 入24帧","母片换画面 镜2 源1 入-1帧","母片换画面 镜2 源1 入24帧；导出MP4",
                    "母片换画面 镜2 源https://example.invalid 入24帧","母片换画面 镜2 源1 入25帧","替换画面"] {
            check(StudioActions.checkedModelPlan(direct,prompt:bad).actions.isEmpty,"picture retake: cannot substitute \(bad)")
        }
        for bad in [wire.replacingOccurrences(of:",\"x\":24",with:""),
                    wire.replacingOccurrences(of:"\"to\":1",with:"\"to\":true"),
                    wire.replacingOccurrences(of:"\"from\":2",with:"\"from\":0"),
                    wire.replacingOccurrences(of:"\"x\":24",with:"\"x\":24,\"text\":\"/tmp/a\"")] {
            let parsed = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(parsed.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,
                  "picture retake: malformed wire cannot authorize an edit")
        }
        let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
        await vm.sendChat("检查母片画面 镜2")
        check(vm.chatMessages.last?.text.contains("画面源0 入点27") == true && vm.project == p && vm.lookupCount == 0,
              "picture retake: local visual and sound inspection")
        await vm.sendChat(goal+"；导出MP4")
        check(vm.pendingStudioReview == nil && vm.project == p && vm.lookupCount == 0,"picture retake: no mixed fallback")
        await vm.sendChat(goal)
        guard let preview = vm.pendingStudioReview, let next = preview.proposed.filmMaster else {
            check(false,"picture retake: local pending review \(vm.chatMessages.map(\.text))");return []
        }
        var noPicture = preview.proposed
        noPicture.filmMaster?.cuts[1].pictureTake = nil
        check(noPicture == p && vm.project == p && vm.lookupCount == 0 &&
              preview.initialTime == p.frameClock.seconds(25) && preview.summary[0].contains("声音源0 入点27"),
              "picture retake: exact local preview and preserved old audio, no network")
        await localLiteralReview(goal,p,preview.proposed)
        vm.finishStudioReview(preview,apply:false)
        check(vm.project == p && !vm.history.canUndo && vm.pendingStudioReview == nil,"picture retake: cancel")
        for frame in 0..<next.frames {
            let new = try FilmMaster.picture(project:preview.proposed,frame:frame)
            if (16..<34).contains(frame) {
                check(new.project == alt && new.time == p.frameClock.seconds(24+frame-16),"picture retake: candidate frame")
            } else {
                let old = try FilmMaster.picture(project:p,frame:frame)
                check(new.project == old.project && new.time == old.time,"picture retake: adjacent frame")
            }
        }
        var broken = p
        broken.filmMaster?.sources[0] = .init(name:"SECRET_CORRUPT",frames:96,hasAudio:false,pack:Data([1]))
        check(PreparedPlan.baked(exact, project: broken, at: 0).editedProject == nil,"picture retake: corrupted staged bytes refused")
        let stale = AppModel(); stale.project = p
        await stale.sendChat(goal)
        if let review = stale.pendingStudioReview {
            stale.mutate(label:"Title edit") { $0.name = "Changed before review" }
            let snapshot = stale.project
            stale.finishStudioReview(review,apply:true)
            check(stale.project == snapshot && stale.lastStudioReceipt == nil,"picture retake: stale approval refused")
        } else { check(false,"picture retake stale fixture proposal") }
        let read:Step = ("inspect_master_picture",["shot":2,"candidate":1])
        let sameCutWrongBin:Step = ("inspect_master_picture",["shot":2,"candidate":0])
        let wrongCut:Step = ("inspect_master_picture",["shot":3,"candidate":1])
        let discover:Step = ("find_capabilities",["query":id,"page":1])
        let describe:Step = ("describe_tool",["id":id,"page":1])
        let oldRead:Step = ("inspect_master_timeline",["page":1])
        let apply:Step = ("apply_edit",["action_json":wire])
        let wrong:Step = ("apply_edit",["action_json":wire.replacingOccurrences(of:"\"x\":24",with:"\"x\":25")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"review picture"])
        let scene:Step = ("inspect_project",["kind":"scene","page":1])
        // No preread, wrong candidate preread, mismatched in-point, and
        // both an unrelated cut and the generic timeline cannot seal it.
        let calls = [scene,discover,describe,apply,sameCutWrongBin,apply,read,wrong,apply,oldRead,finish,wrongCut,finish,read,finish]
        defer { Agent33Transport.state = nil }
        var proven = Set<String>()
        for mode in ["completions","messages","responses"] {
            let v = AppModel(); v.project = p; v.plannerKind = .cloud
            v.cloudProvider = mode == "messages" ? .anthropic : .openAI
            v.cloudAPIKey = Agent33Transport.key; v.cloudModel = "fixture-agent-33"
            v.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            v.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["SECRET_SCENE","SECRET_TAKE","candidate.animuse-pack"],reviewScript:calls)
            await v.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = v.pendingStudioReview, trace.count == calls.count-1 else {
                check(false,"picture retake: Agent preview \(mode) \(Agent33Transport.state?.errors ?? []) \(v.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [3,5,7,10,12],
                  "picture retake: required exact inspection, in-point and proof")
            check(trace[6]["picture_source"] as? Int == 0 && trace[13]["picture_source"] as? Int == 1 &&
                  trace[13]["picture_start"] as? Int == 24 && trace[13]["sound_start"] as? Int == 27 &&
                  trace[13]["fadeOut"] as? Int == 4,"picture retake: numeric receipt separated from sound")
            check(v.project == p && review.proposed == preview.proposed,"picture retake: exact same staged result")
            v.finishStudioReview(review,apply:true)
            let pack = home.appendingPathComponent(mode+".animuse-pack")
            try ProjectPack.save(v.project,audioURL:nil,to:pack)
            let copy = try ProjectPack.load(Data(contentsOf:pack)).0
            check(copy == review.proposed && v.lastStudioReceipt?.tools == [id] && v.history.undoStack.count == 1,
                  "picture retake: commit, receipt and open")
            if v.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            v.undo(); check(v.project == p,"picture retake: same native undo")
        }
        if let actual = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"],
           let candidate = ProcessInfo.processInfo.environment["ANIMUSE_MASTER_ALT_PACK"] {
            try await masterPictureFilm(URL(fileURLWithPath:actual),candidate:URL(fileURLWithPath:candidate),in:home)
        }
        if failures.count == before {
            print("PASS master_picture: \(total-base) checks; exact before/after across 3 Agent wires; visual preview/pack/single undo.")
        }
        return proven
    }

    @MainActor static func masterPictureFilm(_ one:URL,candidate two:URL,in home:URL) async throws {
        let originalBytes = try Data(contentsOf:one)
        let originalWAV = try ProjectPack.loadSources(originalBytes)
        var p = try ProjectPack.stageAudio(originalBytes,in:home).project
        let alternate = try Data(contentsOf:two)
        let alternateProject = try ProjectPack.load(alternate).0
        let markers = p.markersList.map { Int(($0.time*p.frameRate).rounded()) }
        guard let audio = p.audio, markers.count == 5, markers[1] == 23 && markers[2] == 75 else {
            check(false,"master picture retake: unexpected proof film");return
        }
        try FilmMasterMedia.add(alternate,to:&p)
        guard let frames = p.frameClock.count(seconds:p.duration) else { return }
        let cuts = markers + [frames]
        for i in markers.indices {
            try p.masterInsert(source:0,start:cuts[i],count:cuts[i+1]-cuts[i],at:i,scene:"Scene")
        }
        try p.masterSound(at:1,gain:0.7,lead:4,tail:5,fadeIn:3,fadeOut:4)
        let v = AppModel(); v.project = p
        await v.sendChat("母片换画面 镜2 源1 入35帧")
        guard let review = v.pendingStudioReview else { check(false,"master picture retake: actual film preview");return }
        check(v.project == p && review.initialTime == p.frameClock.seconds(49),"master picture retake: real native master preview")
        v.finishStudioReview(review,apply:true)
        let archive = home.appendingPathComponent("picture-retake.animuse-pack")
        try ProjectPack.save(v.project,audioURL:home.appendingPathComponent(audio.fileName),to:archive,sourceDirectory:home)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:archive))
        let oldMics = originalWAV.project.audioArrangement?.fileClips ?? []
        let newMics = reopened.project.audioArrangement?.fileClips ?? []
        check(reopened.project == v.project && reopened.audio == originalWAV.audio &&
              originalWAV.sources.count == 3 && reopened.sources.count == 3 && oldMics.count == newMics.count,
              "master picture retake: keep original master + stem metadata and files")
        for (a,b) in zip(oldMics,newMics) {
            check(a.id == b.id && originalWAV.sources[a.source.fileName] != nil &&
                  originalWAV.sources[a.source.fileName] == reopened.sources[b.source.fileName],
                  "master picture retake: exact original stem by clip ID")
        }
        // The export plan resolves every embedded take once. Preview uses
        // the same reader, sampled below on both sides of the replacement.
        let sound = home.appendingPathComponent(audio.fileName)
        let a = try FilmMasterMedia.Plan(project:p,currentAudio:sound,scratch:home,settings:.init())
        let b = try FilmMasterMedia.Plan(project:reopened.project,currentAudio:sound,scratch:home,settings:.init())
        for frame in 0..<frames {
            guard let old = a.master.index(at:frame), let new = b.master.index(at:frame),
                  let same = a.shots[old.source]?.picture, let picked = b.shots[new.source]?.picture else {
                check(false,"master picture retake: missing real picture");return
            }
            let t = p.frameClock.seconds(new.frame)
            let actual = try StandaloneSVG.encode(picked,time:t)
            let original = try StandaloneSVG.encode(same,time:p.frameClock.seconds(old.frame))
            if [22,23,74,75].contains(frame) {
                let previewFrame = try FilmMaster.picture(project:reopened.project,frame:frame)
                check(previewFrame.project == picked && previewFrame.time == t,
                      "master picture retake: review and export agree on actual frame \(frame)")
            }
            if (23..<75).contains(frame) {
                let oracle = try StandaloneSVG.encode(alternateProject,time:p.frameClock.seconds(frame-23+35))
                check(actual == oracle && actual != original,"master picture retake: real substitute \(frame)")
            } else {
                check(actual == original,"master picture retake: intact real neighbor \(frame)")
            }
        }
        // The replacement's unselected voices are never staged into the
        // soundtrack; every envelope and sample-translation is unchanged.
        check(a.spec == b.spec && b.audioSources == [0] && b.shots[1]?.sound == nil &&
              a.cues.map { [$0.source,$0.begin,$0.end,$0.offset,$0.fadeInEnd,$0.fadeOutStart] } ==
              b.cues.map { [$0.source,$0.begin,$0.end,$0.offset,$0.fadeInEnd,$0.fadeOutStart] } &&
              a.cues.map(\.gain) == b.cues.map(\.gain),"master picture retake: preserve every audio timing and gain")
        v.undo()
        check(v.project == p,"master picture retake: real film one undo")
        print("ARCHIVE master_picture: 52 exact substitute frames in 192-frame native picture. 140 unchanged; original master and 3 dry stems.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterSoundTakeProof() async throws -> Set<String> {
        typealias Step = (String,Agent33Transport.Object)
        let start = total, before = failures.count
        let goal = StudioMasterSoundTake.example, id = StudioMasterSoundTake.id
        let json = #"{"preset":"master_sound_take","target":"master","from":2,"to":1,"x":24}"#
        let plan = try StudioBridge.scopedPlan("{\"actions\":["+json+"]}")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:home) }
        var p = try editorialFixture(), asset = p
        asset.name = "PRIVATE_TAKE"
        asset.duration = 4; asset.backgroundHex = "#1054A2"
        let candidateSound = home.appendingPathComponent("privateMix.wav")
        var raw = Data()
        for i in 0..<192_000 {
            var a = Int16(1300 * sin(2*Double.pi*220*Double(i)/48_000)).littleEndian
            var b = Int16(2700 * sin(2*Double.pi*550*Double(i)/48_000)).littleEndian
            withUnsafeBytes(of:&a) { raw.append(contentsOf:$0) }
            withUnsafeBytes(of:&b) { raw.append(contentsOf:$0) }
        }
        var wave = Data()
        func tag(_ s:String) { wave.append(contentsOf:s.utf8) }
        func put16(_ n:UInt16) { var y = n.littleEndian; withUnsafeBytes(of:&y) { wave.append(contentsOf:$0) } }
        func put32(_ n:UInt32) { var y = n.littleEndian; withUnsafeBytes(of:&y) { wave.append(contentsOf:$0) } }
        tag("RIFF"); put32(UInt32(raw.count+36)); tag("WAVE"); tag("fmt ")
        put32(16); put16(1); put16(2); put32(48_000); put32(192_000); put16(4); put16(16)
        tag("data"); put32(UInt32(raw.count)); wave.append(raw)
        try wave.write(to:candidateSound)
        asset.audio = .init(fileName:candidateSound.lastPathComponent,displayName:"PRIVATE_MIC",duration:2.0)
        let leaf = home.appendingPathComponent("staged.animuse-pack")
        try ProjectPack.save(asset,audioURL:candidateSound,to:leaf)
        try FilmMasterMedia.add(Data(contentsOf:leaf),to:&p)
        try p.masterInsert(source:0,start:0,count:16,at:0,scene:"PRIVATE_SCENE")
        try p.masterInsert(source:0,start:19,count:18,at:1,scene:"PRIVATE_SCENE")
        try p.masterInsert(source:0,start:37,count:21,at:2,scene:"PRIVATE_SCENE")
        try p.masterReplacePicture(at:1,source:1,start:7)
        try p.masterSound(at:1,gain:0.72,lead:3,tail:5,fadeIn:3,fadeOut:4)
        let exact = try await builtin(goal,p)
        check(plan.actions == exact.actions && StudioActions.checkedModelPlan(plan,prompt:goal).actions == exact.actions,
              "sound take: exact face-value parser and model policy")
        check(StudioDirectory.items.contains { $0.id == id && $0.group == .edit && $0.prompt == goal },
              "sound take: native listing")
        for bad in ["母片换声音 镜0 源1 入24帧","母片换声音 镜2 源1 入-1帧","母片换声音 镜2 源1 入24帧；清空画布",
                    "母片换声音 镜2 源/tmp/a 入24帧","母片换声音 镜3 源1 入24帧","不要换声"] {
            check(StudioActions.checkedModelPlan(plan,prompt:bad).actions.isEmpty,"sound take: no substitutions \(bad)")
        }
        for bad in [json.replacingOccurrences(of:",\"x\":24",with:""),json.replacingOccurrences(of:"\"to\":1",with:"\"to\":false"),
                    json.replacingOccurrences(of:"\"x\":24",with:"\"x\":24,\"text\":\"other\"")] {
            let decoded = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(decoded.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,
                  "sound take: malformed wire cannot act")
        }
        let local = AppModel(); local.project = p; local.plannerKind = .cloud
        await local.sendChat("检查母片声音 镜2")
        check(local.chatMessages.last?.text.contains("声音源0 入点19") == true && local.lookupCount == 0,"sound take: read stays local")
        await local.sendChat(goal+"；清空画布")
        check(local.pendingStudioReview == nil && local.project == p && local.lookupCount == 0,"sound take: reject mixed")
        await local.sendChat(goal)
        guard let preview = local.pendingStudioReview, let cut = preview.proposed.filmMaster?.cuts[1] else {
            check(false,"sound take: no local proposal \(local.chatMessages.map(\.text))");return []
        }
        var original = preview.proposed; original.filmMaster?.cuts[1].soundTake = nil
        check(original == p && local.project == p && cut.pictureSource == 1 && cut.pictureStart == 7 &&
              cut.soundSource == 1 && cut.soundStart == 24 && cut.soundTake?.limit == 48 &&
              preview.initialTime == p.frameClock.seconds(25) && local.lookupCount == 0,
              "sound take: only sound address, respects short dialogue cutoff even on longer picture source")
        for frame in 0..<(p.filmMaster?.frames ?? 0) {
            let a = p.filmMaster!.index(at:frame)!, b = preview.proposed.filmMaster!.index(at:frame)!
            check(a.source == b.source && a.frame == b.frame && a.cut == b.cut,"sound take: no picture shifts")
        }
        await localLiteralReview(goal,p,preview.proposed)
        local.finishStudioReview(preview,apply:false)
        check(local.project == p && local.pendingStudioReview == nil && !local.history.canUndo,"sound take cancel")
        for input in ["母片换声音 镜2 源1 入2帧","母片换声音 镜2 源1 入26帧","母片换声音 镜2 源0 入24帧"] {
            let parsed = try await builtin(input,p)
            check(PreparedPlan.baked(parsed, project: p, at: 0).editedProject == nil,"sound take: no J/L handles or sound")
        }
        var stale = preview.proposed
        do {
            try stale.masterTrim(at:1,start:21,count:18)
            check(false,"sound take: extension exceeds verified audio duration")
        } catch { check(stale == preview.proposed,"sound take: failed trim atomic") }
        var muted = p; try muted.masterSound(at:1,gain:0,lead:3,tail:5,fadeIn:3,fadeOut:4)
        check(PreparedPlan.baked(exact, project: muted, at: 0).editedProject == nil,"sound take: don't secretly unmute a cut")
        let scene:Step = ("inspect_project",["kind":"scene","page":1])
        let find:Step = ("find_capabilities",["query":id,"page":1])
        let describe:Step = ("describe_tool",["id":id,"page":1])
        let samePicture:Step = ("inspect_master_picture",["shot":2,"candidate":1])
        let read:Step = ("inspect_master_sound_take",["shot":2,"candidate":1])
        let wrongSource:Step = ("inspect_master_sound_take",["shot":2,"candidate":0])
        let apply:Step = ("apply_edit",["action_json":json])
        let wrong:Step = ("apply_edit",["action_json":json.replacingOccurrences(of:"\"x\":24",with:"\"x\":25")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"review sound"])
        let calls = [scene,find,describe,apply,samePicture,apply,read,wrong,apply,samePicture,finish,wrongSource,finish,read,finish]
        var proven = Set<String>()
        defer { Agent33Transport.state = nil }
        for wire in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = wire == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(wire == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PRIVATE_TAKE","PRIVATE_MIC","PRIVATE_SCENE","privateMix.wav"],reviewScript:calls)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == calls.count-1 else {
                check(false,"sound take: Agent \(wire) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [3,5,7,10,12],
                  "sound take: only exact sound receipt permits edit and finish")
            check(trace[6]["sound_source"] as? Int == 0 && trace[13]["sound_source"] as? Int == 1 &&
                  trace[13]["sound_start"] as? Int == 24 && trace[13]["picture_start"] as? Int == 7 &&
                  trace[13]["lead"] as? Int == 3 && trace[13]["tail"] as? Int == 5,"sound take: not a picture replacement")
            check(vm.project == p && review.proposed == preview.proposed,"sound take: reviewed not auto-applied")
            vm.finishStudioReview(review,apply:true)
            let target = home.appendingPathComponent("sound-\(wire).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:target)
            check(try ProjectPack.load(Data(contentsOf:target)).0 == vm.project && vm.lastStudioReceipt?.tools == [id] &&
                  vm.history.undoStack.count == 1,"sound take: one commit, tool receipt, reopen")
            if vm.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            vm.undo(); check(vm.project == p,"sound take: one undo")
        }
        if let film = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"],
           let alt = ProcessInfo.processInfo.environment["ANIMUSE_MASTER_ALT_PACK"] {
            try await masterSoundFilm(URL(fileURLWithPath:film),candidate:URL(fileURLWithPath:alt),home:home)
        }
        if failures.count == before {
            print("PASS master_sound_take: \(total-start) checks; exact sound-only Agent edits, preflight, cancel, approval, pack and undo.")
        }
        return proven
    }

    @MainActor static func masterSoundFilm(_ film:URL,candidate two:URL,home:URL) async throws {
        let beforeBytes = try Data(contentsOf:film)
        let media = try ProjectPack.loadSources(beforeBytes)
        var project = try ProjectPack.stageAudio(beforeBytes,in:home).project
        guard let sound = project.audio, let count = project.frameClock.count(seconds:project.duration) else { return }
        let openings = project.markersList.map { Int(($0.time*project.frameRate).rounded()) }
        guard openings.count == 5, openings[1] == 23, openings[2] == 75 else { check(false,"sound actual fixture clock");return }
        try FilmMasterMedia.add(Data(contentsOf:two),to:&project)
        let ends = openings + [count]
        for i in openings.indices { try project.masterInsert(source:0,start:ends[i],count:ends[i+1]-ends[i],at:i,scene:"Scene") }
        try project.masterReplacePicture(at:1,source:1,start:32)
        try project.masterSound(at:1,gain:0.7,lead:4,tail:5,fadeIn:3,fadeOut:4)
        let vm = AppModel(); vm.project = project
        await vm.sendChat("母片换声音 镜2 源1 入35帧")
        guard let preview = vm.pendingStudioReview else {
            check(false,"sound take real film proposal \(vm.chatMessages.map(\.text))");return
        }
        check(preview.masterSoundRow?.cut.pictureStart == 32 && preview.masterSoundRow?.cut.soundStart == 35,
              "sound take on a real retake keeps the alternate picture")
        vm.finishStudioReview(preview,apply:true)
        let file = home.appendingPathComponent("sound-retake-film.animuse-pack")
        let active = home.appendingPathComponent(sound.fileName)
        try ProjectPack.save(vm.project,audioURL:active,to:file,sourceDirectory:home)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:file))
        check(reopened.project == vm.project && reopened.audio == media.audio &&
              reopened.sources.count == media.sources.count && media.sources.values.allSatisfy(reopened.sources.values.contains),
              "sound take is non-destructive to both original libraries")
        let old = try FilmMasterMedia.Plan(project:project,currentAudio:active,scratch:home,settings:.init())
        let new = try FilmMasterMedia.Plan(project:reopened.project,currentAudio:active,scratch:home,settings:.init())
        for frame in 0..<count {
            guard let a = old.master.index(at:frame), let b = new.master.index(at:frame),
                  let p = old.shots[a.source]?.picture, let q = new.shots[b.source]?.picture else {
                check(false,"sound take actual picture address");return
            }
            let first = try StandaloneSVG.encode(p,time:p.frameClock.seconds(a.frame))
            let last = try StandaloneSVG.encode(q,time:q.frameClock.seconds(b.frame))
            check(first == last && a.source == b.source && a.frame == b.frame,"sound take actual unchanged picture \(frame)")
        }
        func pcm(_ plan:FilmMasterMedia.Plan,_ tag:String) throws -> [Int:URL] {
            var result = [Int:URL]()
            for id in plan.audioSources {
                let path = try plan.shots[id]?.sound.map { try Data(contentsOf:$0) } ?? Data()
                guard path.count > 44, String(decoding:path[0..<4],as:UTF8.self) == "RIFF",
                      String(decoding:path[36..<40],as:UTF8.self) == "data"
                else { check(false,"sound film PCM fixture format"); return [:] }
                let raw = home.appendingPathComponent("\(tag)-\(id).s16")
                try path.dropFirst(44).write(to:raw)
                result[id] = raw
            }
            return result
        }
        let oldRaw = try pcm(old,"old"), newRaw = try pcm(new,"new")
        guard !oldRaw.isEmpty, !newRaw.isEmpty else { return }
        let prev = home.appendingPathComponent("old-master.wav"), done = home.appendingPathComponent("new-master.wav")
        try FilmMasterMedia.mix(old,pcm:oldRaw,to:prev)
        try FilmMasterMedia.mix(new,pcm:newRaw,to:done)
        let a = try Data(contentsOf:prev), b = try Data(contentsOf:done)
        let lo = 44+new.spec.samples(19)*4, hi = 44+new.spec.samples(80)*4
        check(a.count == b.count && a.prefix(lo) == b.prefix(lo) && a.suffix(a.count-hi) == b.suffix(b.count-hi) &&
              a[lo..<hi] != b[lo..<hi],"sound take: unchanged samples outside J/L range")
        vm.undo(); check(vm.project == project,"sound take real film undo")
        print("ARCHIVE master_sound_take: \(count)/\(count) actual SVG frames unchanged; sound differs only from frames 19...79 including cross-cut handles.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterRollProof() async throws -> Set<String> {
        typealias Step = (String,Agent33Transport.Object)
        let start = total, priorFailures = failures.count
        let id = StudioMasterRoll.id, goal = StudioMasterRoll.example
        let raw = #"{"preset":"master_roll","target":"master","from":2,"x":6}"#
        let plan = try StudioBridge.scopedPlan("{\"actions\":["+raw+"]}")
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:scratch) }

        func project(_ numerator:Int,_ denominator:Int) throws -> Project {
            var p = try editorialFixture()
            try p.setFrameRate(numerator:numerator,denominator:denominator)
            p.duration = p.frameClock.seconds(144)
            var q = p; q.backgroundHex = "#78A032"; q.name = "PRIVATE_BANK_ROLL"
            let bin = scratch.appendingPathComponent("roll-\(numerator)-\(denominator).animuse-pack")
            try ProjectPack.save(q,audioURL:nil,to:bin)
            try FilmMasterMedia.add(Data(contentsOf:bin),to:&p)
            try p.masterInsert(source:0,start:3,count:12,at:0,scene:"PRIVATE_SCENE_ROLL")
            try p.masterInsert(source:0,start:20,count:22,at:1,scene:"PRIVATE_SCENE_ROLL")
            try p.masterInsert(source:0,start:48,count:20,at:2,scene:"PRIVATE_SCENE_ROLL")
            try p.masterInsert(source:1,start:80,count:14,at:3,scene:"PRIVATE_SCENE_ROLL")
            try p.masterReplacePicture(at:1,source:1,start:31)
            return p
        }
        let p = try project(24,1)
        let literal = try await builtin(goal,p)
        check(literal.actions == plan.actions &&
              StudioActions.checkedModelPlan(plan,prompt:goal).actions == literal.actions,
              "roll exact built-in and model plan")
        check(StudioDirectory.items.contains { $0.id == id && $0.prompt == goal && $0.group == .edit },
              "roll discoverable instead of a second trim")
        for invalid in ["母片滚动切点 镜2 后移0帧","母片滚动切点 镜2 前移1201帧","母片滚动切点 镜2 后移6帧；清空画布",
                        "母片滚动切点 镜2 后移5帧","母片滚动切点 镜2 前移6帧","只改长度"] {
            check(StudioActions.checkedModelPlan(plan,prompt:invalid).actions.isEmpty,"roll malformed or altered direction/amount")
        }
        for bad in [raw.replacingOccurrences(of:",\"x\":6",with:""),
                    raw.replacingOccurrences(of:"\"from\":2",with:"\"from\":true"),
                    raw.replacingOccurrences(of:"\"x\":6",with:"\"x\":6,\"text\":\"other\"")] {
            let parsed = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(parsed.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,"roll malformed wire never authorized")
        }
        for rate in [(24,1),(30_000,1001),(120,1)] {
            let base = rate == (24,1) ? p : try project(rate.0,rate.1)
            let backwards = try await builtin("母片滚动切点 镜2 前移6帧",base)
            for delta in [6,-6] {
                let tx = PreparedPlan.baked(delta > 0 ? literal : backwards, project: base, at: 0)
                guard let rolled = tx.editedProject, let old = base.filmMaster, let new = rolled.filmMaster else {
                    check(false,"roll did not produce proposal \(rate) \(delta)");continue
                }
                check(new.cuts[1].pictureTake == old.cuts[1].pictureTake && old.sources == new.sources &&
                      new.cuts[1].count == 22+delta && new.cuts[2].start == 48+delta && new.frames == old.frames,
                      "roll no ripple and no source replacement")
                let span = min(34,34+delta)..<max(34,34+delta)
                for frame in 0..<old.frames {
                    let a = old.index(at:frame)!, b = new.index(at:frame)!
                    if span.contains(frame) {
                        check(b.cut == (delta > 0 ? 1 : 2) && b.source == (delta > 0 ? 1 : 0) &&
                              b.frame == (delta > 0 ? 31+frame-12 : 48+frame-34),"roll reference frame \(rate) \(frame)")
                    } else {
                        check(a.cut == b.cut && a.source == b.source && a.frame == b.frame,"roll invariant phase \(rate) \(frame)")
                    }
                }
            }
        }
        for bad in ["母片滚动切点 镜4 后移1帧","母片滚动切点 镜2 后移20帧","母片滚动切点 镜2 前移22帧"] {
            let local = try await builtin(bad,p)
            check(PreparedPlan.baked(local, project: p, at: 0).editedProject == nil,"roll zero-length or final cut refused")
        }
        let local = AppModel(); local.project = p; local.plannerKind = .cloud
        await local.sendChat("检查母片切点 镜2")
        check(local.chatMessages.last?.text.contains("母片第34帧") == true && local.lookupCount == 0,"roll numeric local read")
        await local.sendChat(goal+"；导出MP4")
        check(local.project == p && local.pendingStudioReview == nil && local.lookupCount == 0,"roll mixed prompt no fallback")
        await local.sendChat(goal)
        guard let preview = local.pendingStudioReview, let pair = preview.masterRollPair else {
            check(false,"roll no local proposal \(local.chatMessages.map(\.text))");return []
        }
        check(pair.before.right.start == 34 && pair.after.right.start == 40 &&
              preview.initialTime == p.frameClock.seconds(34) && local.project == p && local.lookupCount == 0,
              "roll exact preview shows changed part")
        await localLiteralReview(goal,p,preview.proposed)
        local.finishStudioReview(preview,apply:false)
        check(local.project == p && local.pendingStudioReview == nil && !local.history.canUndo,"roll cancel")
        await local.sendChat(goal)
        if let pending = local.pendingStudioReview {
            local.mutate(label:"Review rejected after rename") { $0.name = "New title" }
            let current = local.project
            local.finishStudioReview(pending,apply:true)
            check(local.project == current && local.lastStudioReceipt == nil,"roll stale approval is refused")
        } else { check(false,"roll missing proposal for stale test") }

        let scene:Step = ("inspect_project",["kind":"scene","page":1])
        let find:Step = ("find_capabilities",["query":id,"page":1])
        let describe:Step = ("describe_tool",["id":id,"page":1])
        let read:Step = ("inspect_master_roll",["shot":2])
        let unrelated:Step = ("inspect_master_roll",["shot":1])
        let apply:Step = ("apply_edit",["action_json":raw])
        let wrong:Step = ("apply_edit",["action_json":raw.replacingOccurrences(of:"\"x\":6",with:"\"x\":-6")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"review exact cut"])
        let general:Step = ("inspect_master_timeline",["page":1])
        let calls = [scene,find,describe,apply,unrelated,apply,read,wrong,apply,general,finish,unrelated,finish,read,finish]
        var proven = Set<String>()
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(mode == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PRIVATE_BANK_ROLL","PRIVATE_SCENE_ROLL"],reviewScript:calls)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == calls.count-1 else {
                check(false,"roll Agent \(mode) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [3,5,7,10,12],
                  "roll rejects no pre-read, wrong cut or direction, unverified result")
            check(trace[6]["boundary"] as? Int == 34 && trace[13]["boundary"] as? Int == 40 &&
                  (trace[13]["right"] as? Agent33Transport.Object)?["picture_start"] as? Int == 54 &&
                  trace[6]["total_frames"] as? Int == trace[13]["total_frames"] as? Int,
                  "roll witnessed both moving edges, constant duration")
            check(vm.project == p && review.proposed == preview.proposed,"roll review first")
            vm.finishStudioReview(review,apply:true)
            let file = scratch.appendingPathComponent("roll-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            check(try ProjectPack.load(Data(contentsOf:file)).0 == vm.project && vm.lastStudioReceipt?.tools == [id] &&
                  vm.history.undoStack.count == 1,"roll one commit, open and receipt")
            if vm.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            vm.undo(); check(vm.project == p,"roll single undo")
        }
        if let film = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"],
           let alt = ProcessInfo.processInfo.environment["ANIMUSE_MASTER_ALT_PACK"] {
            try await masterRollFilm(URL(fileURLWithPath:film),candidate:URL(fileURLWithPath:alt),home:scratch)
        }
        if failures.count == priorFailures {
            print("PASS master_roll: \(total-start) checks; exact adjacent cut across 3 wires, NTSC and 120 Hz, preview/cancel/commit/reopen/undo.")
        }
        return proven
    }

    @MainActor static func masterRollFilm(_ film:URL,candidate two:URL,home:URL) async throws {
        var project = try ProjectPack.stageAudio(Data(contentsOf:film),in:home).project
        guard let sound = project.audio, let count = project.frameClock.count(seconds:project.duration) else { return }
        let starts = project.markersList.map { Int(($0.time*project.frameRate).rounded()) }
        guard starts.count == 5, starts[1] == 23, starts[2] == 75 else { check(false,"roll film source markers");return }
        let cuts = starts + [count]
        try FilmMasterMedia.add(Data(contentsOf:two),to:&project)
        for i in starts.indices { try project.masterInsert(source:0,start:cuts[i],count:cuts[i+1]-cuts[i],at:i,scene:"Scene") }
        try project.masterReplacePicture(at:1,source:1,start:35)
        try project.masterReplaceSound(at:2,source:1,start:100,limit:try FilmMaster.soundCapacity(1,in:project))
        try project.masterSound(at:1,gain:0.6,lead:2,tail:4,fadeIn:2,fadeOut:4)
        try project.masterSound(at:2,gain:0.8,lead:5,tail:3,fadeIn:4,fadeOut:3)
        let vm = AppModel(); vm.project = project
        await vm.sendChat("母片滚动切点 镜2 后移6帧")
        guard let review = vm.pendingStudioReview else { check(false,"roll film proposal");return }
        check(review.initialTime == project.frameClock.seconds(75) && vm.project == project,"roll film review before commit")
        vm.finishStudioReview(review,apply:true)
        let active = home.appendingPathComponent(sound.fileName)
        let archive = home.appendingPathComponent("rolled-film.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:active,to:archive,sourceDirectory:home)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:archive))
        check(reopened.project == vm.project && reopened.sources.count == 3,"roll film reopened and source assets retained")
        let old = try FilmMasterMedia.Plan(project:project,currentAudio:active,scratch:home,settings:.init())
        let new = try FilmMasterMedia.Plan(project:reopened.project,currentAudio:active,scratch:home,settings:.init())
        check(old.cues.map(\.offset) == new.cues.map(\.offset) && old.spec == new.spec,"roll movie sound phase and runtime")
        for frame in 0..<count {
            guard let a = old.master.index(at:frame), let b = new.master.index(at:frame),
                  let p = old.shots[a.source]?.picture, let q = new.shots[b.source]?.picture else {
                check(false,"roll film frame route");return
            }
            let first = try StandaloneSVG.encode(p,time:p.frameClock.seconds(a.frame))
            let last = try StandaloneSVG.encode(q,time:q.frameClock.seconds(b.frame))
            if (75..<81).contains(frame) {
                let ref = try StandaloneSVG.encode(old.shots[1]!.picture,time:p.frameClock.seconds(frame-23+35))
                check(last == ref && last != first,"roll extends exact old left source at \(frame)")
            } else {
                check(first == last && a.source == b.source && a.frame == b.frame,"roll unaffected picture at \(frame)")
            }
        }
        func pcm(_ plan:FilmMasterMedia.Plan,_ tag:String) throws -> [Int:URL] {
            var files = [Int:URL]()
            for id in plan.audioSources {
                let wave = try plan.shots[id]?.sound.map { try Data(contentsOf:$0) } ?? Data()
                guard wave.count > 44, String(decoding:wave[36..<40],as:UTF8.self) == "data" else {
                    check(false,"roll real PCM fixture format");return [:]
                }
                let path = home.appendingPathComponent("\(tag)-\(id).s16")
                try wave.dropFirst(44).write(to:path)
                files[id] = path
            }
            return files
        }
        let pre = home.appendingPathComponent("before-roll.wav"), post = home.appendingPathComponent("after-roll.wav")
        try FilmMasterMedia.mix(old,pcm:pcm(old,"old"),to:pre)
        try FilmMasterMedia.mix(new,pcm:pcm(new,"new"),to:post)
        let a = try Data(contentsOf:pre), b = try Data(contentsOf:post)
        let lo = 44+new.spec.samples(70)*4, hi = 44+new.spec.samples(85)*4
        check(a.count == b.count && a.prefix(lo) == b.prefix(lo) && a.suffix(a.count-hi) == b.suffix(b.count-hi) &&
              a[lo..<hi] != b[lo..<hi],"roll audio change bounded to original and new J/L envelope")
        vm.undo(); check(vm.project == project,"roll film undo")
        print("ARCHIVE master_roll: 6/192 frames moved at 75→81, 186 exact SVG, PCM outside 70…84 byte-identical.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterSlideProof() async throws -> Set<String> {
        typealias Step = (String,Agent33Transport.Object)
        let start = total, before = failures.count
        let id = StudioMasterSlide.id, goal = StudioMasterSlide.example
        let raw = #"{"preset":"master_slide","target":"master","from":2,"x":6}"#
        let wire = try StudioBridge.scopedPlan("{\"actions\":["+raw+"]}")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:home) }

        func make(_ fps:Int,_ denominator:Int) throws -> Project {
            var p = try editorialFixture()
            try p.setFrameRate(numerator:fps,denominator:denominator)
            p.duration = p.frameClock.seconds(144)
            var q = p; q.name = "PRIVATE_SLIDE_BANK"; q.backgroundHex = "#365692"
            let pack = home.appendingPathComponent("bank-\(fps)-\(denominator).animuse-pack")
            try ProjectPack.save(q,audioURL:nil,to:pack)
            try FilmMasterMedia.add(Data(contentsOf:pack),to:&p)
            try p.masterInsert(source:0,start:3,count:12,at:0,scene:"PRIVATE_SLIDE_SCENE")
            try p.masterInsert(source:0,start:20,count:22,at:1,scene:"PRIVATE_SLIDE_SCENE")
            try p.masterInsert(source:0,start:48,count:20,at:2,scene:"PRIVATE_SLIDE_SCENE")
            try p.masterInsert(source:1,start:80,count:14,at:3,scene:"PRIVATE_SLIDE_SCENE")
            try p.masterReplacePicture(at:1,source:1,start:31)
            return p
        }
        let p = try make(24,1)
        let exact = try await builtin(goal,p)
        check(exact.actions == wire.actions && StudioActions.checkedModelPlan(wire,prompt:goal).actions == exact.actions,
              "slide exact local and model plan")
        check(StudioDirectory.items.contains { $0.id == id && $0.group == .edit && $0.prompt == goal },
              "slide discoverable as distinct from trim, roll or list reorder")
        for bad in ["母片滑移镜头 镜1 后移6帧","母片滑移镜头 镜2 后移0帧","母片滑移镜头 镜2 后移6帧；清空画布",
                    "母片滑移镜头 镜2 前移6帧","母片滑移镜头 镜2 后移9帧","母片滚动切点 镜2 后移6帧"] {
            check(StudioActions.checkedModelPlan(wire,prompt:bad).actions.isEmpty,"slide native command must have exact slot and direction")
        }
        for bad in [raw.replacingOccurrences(of:",\"x\":6",with:""),raw.replacingOccurrences(of:"\"from\":2",with:"\"from\":true"),
                    raw.replacingOccurrences(of:"\"x\":6",with:"\"x\":6,\"text\":\"unexpected\"")] {
            let decoded = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(decoded.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,"slide malformed wire refused")
        }
        for rate in [(24,1),(30_000,1001),(120,1)] {
            let base = rate == (24,1) ? p : try make(rate.0,rate.1)
            let backwards = try await builtin("母片滑移镜头 镜2 前移6帧",base)
            for delta in [-6,6] {
                let candidate = PreparedPlan.baked(delta > 0 ? exact : backwards, project: base, at: 0)
                guard let q = candidate.editedProject, let a = base.filmMaster, let b = q.filmMaster else {
                    check(false,"slide \(rate) needs native review (\(candidate.failure ?? ""))");continue
                }
                check(b.sources == a.sources && b.cuts[1] == a.cuts[1] && b.frames == a.frames,
                      "slide selected take remains byte-identical")
                for frame in 0..<b.frames {
                    let old = a.index(at:frame)!, new = b.index(at:frame)!
                    switch frame {
                    case (12+delta)..<(34+delta):
                        check(new.cut == 1 && new.source == 1 && new.frame == 31+frame-12-delta,"slide center phase at \(rate),\(frame)")
                    case min(12,12+delta)..<min(34,34+delta):
                        check(new.cut == 0 && new.source == 0 && new.frame == frame+3,"slide left compensating range")
                    case max(12,12+delta)..<max(34,34+delta) where frame >= 34+delta:
                        check(new.cut == 2 && new.source == 0 && new.frame == frame-34+48,"slide right compensating range")
                    default:
                        check(old.cut == new.cut && old.source == new.source && old.frame == new.frame,"slide untouched master frame")
                    }
                }
            }
        }
        for bad in ["母片滑移镜头 镜4 后移1帧","母片滑移镜头 镜2 后移20帧","母片滑移镜头 镜2 前移12帧"] {
            let invalid = try await builtin(bad,p)
            check(PreparedPlan.baked(invalid, project: p, at: 0).editedProject == nil,"slide needs all three nonempty candidates")
        }
        let local = AppModel(); local.project = p; local.plannerKind = .cloud
        await local.sendChat("检查母片滑移 镜2")
        check(local.chatMessages.last?.text.contains("第12帧 / 第34帧") == true && local.lookupCount == 0,"slide local inspection")
        await local.sendChat(goal+"；导出MP4")
        check(local.pendingStudioReview == nil && local.project == p && local.lookupCount == 0,"slide unsupported mixed request no fallback")
        await local.sendChat(goal)
        guard let preview = local.pendingStudioReview, let windows = preview.masterSlideWindow else {
            check(false,"slide missing local preview \(local.chatMessages.map(\.text))");return []
        }
        check(windows.before.middle.start == 12 && windows.after.middle.start == 18 &&
              windows.before.right.start == 34 && windows.after.right.start == 40 &&
              preview.initialTime == p.frameClock.seconds(12) && local.project == p,
              "slide two reviewed cut points")
        await localLiteralReview(goal,p,preview.proposed)
        local.finishStudioReview(preview,apply:false)
        check(local.project == p && local.pendingStudioReview == nil && !local.history.canUndo,"slide cancel")
        await local.sendChat(goal)
        if let pending = local.pendingStudioReview {
            local.mutate(label:"Date stamp") { $0.name = "Reviewed later" }
            let changed = local.project
            local.finishStudioReview(pending,apply:true)
            check(local.project == changed && local.lastStudioReceipt == nil,"slide stale revision")
        } else { check(false,"slide stale proposal absent") }

        let scene:Step = ("inspect_project",["kind":"scene","page":1])
        let find:Step = ("find_capabilities",["query":id,"page":1])
        let describe:Step = ("describe_tool",["id":id,"page":1])
        let read:Step = ("inspect_master_slide",["shot":2])
        let nearby:Step = ("inspect_master_slide",["shot":3])
        let roll:Step = ("inspect_master_roll",["shot":2])
        let apply:Step = ("apply_edit",["action_json":raw])
        let wrong:Step = ("apply_edit",["action_json":raw.replacingOccurrences(of:"\"x\":6",with:"\"x\":-6")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"review both cut points"])
        let steps = [scene,find,describe,apply,roll,apply,read,wrong,apply,roll,finish,nearby,finish,read,finish]
        var proven = Set<String>()
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(mode == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PRIVATE_SLIDE_BANK","PRIVATE_SLIDE_SCENE"],reviewScript:steps)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == steps.count-1 else {
                check(false,"slide Agent \(mode) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [3,5,7,10,12],
                  "slide distinct exact read path and direction")
            check(trace[6]["first_cut"] as? Int == 12 && trace[13]["first_cut"] as? Int == 18 &&
                  trace[6]["second_cut"] as? Int == 34 && trace[13]["second_cut"] as? Int == 40 &&
                  (trace[13]["middle"] as? Agent33Transport.Object)?["picture_start"] as? Int == 31 &&
                  trace[6]["total_frames"] as? Int == trace[13]["total_frames"] as? Int,
                  "slide transport preserves middle and checks both boundaries")
            check(vm.project == p && review.proposed == preview.proposed,"slide exact native proposal no implicit commit")
            vm.finishStudioReview(review,apply:true)
            let file = home.appendingPathComponent("slide-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            check(try ProjectPack.load(Data(contentsOf:file)).0 == vm.project && vm.lastStudioReceipt?.tools == [id] &&
                  vm.history.undoStack.count == 1,"slide one reviewed commit and intact archive")
            if vm.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            vm.undo(); check(vm.project == p,"slide one native undo")
        }
        if let film = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"],
           let alt = ProcessInfo.processInfo.environment["ANIMUSE_MASTER_ALT_PACK"] {
            try await masterSlideFilm(URL(fileURLWithPath:film),candidate:URL(fileURLWithPath:alt),home:home)
        }
        if failures.count == before {
            print("PASS master_slide: \(total-start) checks; 3 provider mocks, rational/120Hz, real approval/readback/reopen/undo, no runtime changes.")
        }
        return proven
    }

    @MainActor static func masterSlideFilm(_ film:URL,candidate two:URL,home:URL) async throws {
        var p = try ProjectPack.stageAudio(Data(contentsOf:film),in:home).project
        guard let audio = p.audio, let count = p.frameClock.count(seconds:p.duration) else { return }
        let starts = p.markersList.map { Int(($0.time*p.frameRate).rounded()) }
        guard starts.count == 5, starts[1] == 23, starts[2] == 75 else { check(false,"slide proof fixture");return }
        let cuts = starts + [count]
        try FilmMasterMedia.add(Data(contentsOf:two),to:&p)
        for i in starts.indices { try p.masterInsert(source:0,start:cuts[i],count:cuts[i+1]-cuts[i],at:i,scene:"Scene") }
        try p.masterReplacePicture(at:1,source:1,start:35)
        try p.masterReplaceSound(at:1,source:1,start:40,limit:try FilmMaster.soundCapacity(1,in:p))
        try p.masterSound(at:0,gain:0.6,lead:0,tail:4,fadeIn:2,fadeOut:4)
        try p.masterSound(at:1,gain:0.7,lead:4,tail:5,fadeIn:3,fadeOut:4)
        try p.masterSound(at:2,gain:0.8,lead:5,tail:3,fadeIn:4,fadeOut:3)
        let vm = AppModel(); vm.project = p
        await vm.sendChat("母片滑移镜头 镜2 后移6帧")
        guard let review = vm.pendingStudioReview, let slide = review.masterSlideWindow else {
            check(false,"slide film proposal \(vm.chatMessages.map(\.text))");return
        }
        check(slide.before.middle.cut == slide.after.middle.cut && slide.after.middle.start == 29 &&
              slide.after.right.start == 81 && review.initialTime == p.frameClock.seconds(23),"slide whole real take")
        vm.finishStudioReview(review,apply:true)
        let active = home.appendingPathComponent(audio.fileName)
        let archive = home.appendingPathComponent("slid-film.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:active,to:archive,sourceDirectory:home)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:archive))
        check(reopened.project == vm.project && reopened.sources.count == 3,"slide exact reopened master and dry stems")
        let old = try FilmMasterMedia.Plan(project:p,currentAudio:active,scratch:home,settings:.init())
        let new = try FilmMasterMedia.Plan(project:reopened.project,currentAudio:active,scratch:home,settings:.init())
        check(old.spec == new.spec && old.cues[1].offset != new.cues[1].offset &&
              old.cues.prefix(1).map(\.offset) == new.cues.prefix(1).map(\.offset) &&
              old.cues.dropFirst(2).map(\.offset) == new.cues.dropFirst(2).map(\.offset),"slide shifts only the selected absolute audio placement")
        var changed = 0
        for frame in 0..<count {
            guard let a = old.master.index(at:frame), let b = new.master.index(at:frame),
                  let srcA = old.shots[a.source]?.picture, let srcB = new.shots[b.source]?.picture else {
                check(false,"slide real frame route");return
            }
            let previous = try StandaloneSVG.encode(srcA,time:srcA.frameClock.seconds(a.frame))
            let revised = try StandaloneSVG.encode(srcB,time:srcB.frameClock.seconds(b.frame))
            if previous != revised { changed += 1 }
            if (23..<29).contains(frame) {
                let source = old.shots[0]!.picture
                let ref = try StandaloneSVG.encode(source,time:p.frameClock.seconds(frame))
                check(revised == ref && b.source == 0 && b.frame == frame,"slide extends real left before the moved take")
            } else if (29..<81).contains(frame) {
                let source = old.shots[1]!.picture, index = 35+frame-29
                let ref = try StandaloneSVG.encode(source,time:p.frameClock.seconds(index))
                check(revised == ref && b.source == 1 && b.frame == index,"slide real middle source retime by placement only")
            } else {
                check(previous == revised && a.source == b.source && a.frame == b.frame,"slide real unchanged picture")
            }
        }
        func pcm(_ plan:FilmMasterMedia.Plan,_ tag:String) throws -> [Int:URL] {
            var files = [Int:URL]()
            for id in plan.audioSources {
                let bytes = try plan.shots[id]?.sound.map { try Data(contentsOf:$0) } ?? Data()
                guard bytes.count > 44, String(decoding:bytes[36..<40],as:UTF8.self) == "data"
                else { check(false,"slide real PCM fixture format");return [:] }
                let path = home.appendingPathComponent("\(tag)-\(id).s16")
                try bytes.dropFirst(44).write(to:path)
                files[id] = path
            }
            return files
        }
        let a = home.appendingPathComponent("before-slide.wav"), b = home.appendingPathComponent("after-slide.wav")
        try FilmMasterMedia.mix(old,pcm:pcm(old,"old"),to:a)
        try FilmMasterMedia.mix(new,pcm:pcm(new,"new"),to:b)
        let x = try Data(contentsOf:a), y = try Data(contentsOf:b)
        let lo = 44+new.spec.samples(19)*4, hi = 44+new.spec.samples(86)*4
        check(x.count == y.count && x.prefix(lo) == y.prefix(lo) && x.suffix(x.count-hi) == y.suffix(y.count-hi) &&
              x[lo..<hi] != y[lo..<hi],"slide retains PCM beyond moved sound and compensating envelopes")
        vm.undo(); check(vm.project == p,"slide real movie undo")
        print("ARCHIVE master_slide: \(changed)/\(count) SVG frames differ in editable three-cut span; 23/75→29/81, PCM outside 19…85 unchanged.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterSlipProof() async throws -> Set<String> {
        typealias Step = (String,Agent33Transport.Object)
        let start = total, before = failures.count
        let id = StudioMasterSlip.id, goal = StudioMasterSlip.example
        let raw = #"{"preset":"master_slip","target":"master","from":2,"x":6}"#
        let wire = try StudioBridge.scopedPlan("{\"actions\":["+raw+"]}")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:home) }

        func make(_ fps:Int,_ denominator:Int) throws -> Project {
            var p = try editorialFixture()
            try p.setFrameRate(numerator:fps,denominator:denominator)
            p.duration = p.frameClock.seconds(144)
            var q = p; q.name = "PRIVATE_SLIP_BANK"; q.backgroundHex = "#365692"
            let pack = home.appendingPathComponent("bank-\(fps)-\(denominator).animuse-pack")
            try ProjectPack.save(q,audioURL:nil,to:pack)
            try FilmMasterMedia.add(Data(contentsOf:pack),to:&p)
            try p.masterInsert(source:0,start:3,count:12,at:0,scene:"PRIVATE_SLIP_SCENE")
            try p.masterInsert(source:0,start:20,count:22,at:1,scene:"PRIVATE_SLIP_SCENE")
            try p.masterInsert(source:0,start:48,count:20,at:2,scene:"PRIVATE_SLIP_SCENE")
            try p.masterInsert(source:1,start:80,count:14,at:3,scene:"PRIVATE_SLIP_SCENE")
            try p.masterReplacePicture(at:1,source:1,start:31)
            return p
        }
        let p = try make(24,1)
        let exact = try await builtin(goal,p)
        check(exact.actions == wire.actions && StudioActions.checkedModelPlan(wire,prompt:goal).actions == exact.actions,
              "slip exact local and model plan")
        check(StudioDirectory.items.contains { $0.id == id && $0.group == .edit && $0.prompt == goal },
              "slip discoverable as distinct from slide, roll or list reorder")
        for bad in ["母片滑动素材 镜1 后移6帧","母片滑动素材 镜2 后移0帧","母片滑动素材 镜2 后移6帧；清空画布",
                    "母片滑动素材 镜2 前移6帧","母片滑动素材 镜2 后移9帧","母片滑移镜头 镜2 后移6帧"] {
            check(StudioActions.checkedModelPlan(wire,prompt:bad).actions.isEmpty,"slip native command must have exact slot and direction")
        }
        for bad in [raw.replacingOccurrences(of:",\"x\":6",with:""),raw.replacingOccurrences(of:"\"from\":2",with:"\"from\":true"),
                    raw.replacingOccurrences(of:"\"x\":6",with:"\"x\":6,\"text\":\"unexpected\"")] {
            let decoded = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(decoded.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,"slip malformed wire refused")
        }
        for rate in [(24,1),(30_000,1001),(120,1)] {
            let base = rate == (24,1) ? p : try make(rate.0,rate.1)
            let backwards = try await builtin("母片滑动素材 镜2 前移6帧",base)
            for delta in [-6,6] {
                let candidate = PreparedPlan.baked(delta > 0 ? exact : backwards, project: base, at: 0)
                guard let q = candidate.editedProject, let a = base.filmMaster, let b = q.filmMaster else {
                    check(false,"slip \(rate) needs native review (\(candidate.failure ?? ""))");continue
                }
                var expected = base
                expected.filmMaster?.cuts[1].start += delta
                check(q == expected && b.frames == a.frames,"slip touches only the selected source address")
                for frame in 0..<b.frames {
                    let old = a.index(at:frame)!, new = b.index(at:frame)!
                    check(old.source == new.source && new.cut == old.cut &&
                          new.frame == old.frame+(old.cut == 1 ? delta : 0),"slip source at \(rate),\(frame)")
                }
            }
        }
        for bad in ["母片滑动素材 镜5 后移1帧","母片滑动素材 镜2 后移92帧","母片滑动素材 镜2 前移21帧"] {
            let invalid = try await builtin(bad,p)
            check(PreparedPlan.baked(invalid, project: p, at: 0).editedProject == nil,"slip needs available linked sources")
        }
        for good in ["母片滑动素材 镜1 后移1帧","母片滑动素材 镜4 前移1帧"] {
            let firstOrLast = try await builtin(good,p)
            check(PreparedPlan.baked(firstOrLast, project: p, at: 0).editedProject != nil,"slip allowed at first/last slot")
        }
        // A different picture may hide a missing original sound source.
        // Do not approve a slip that the master exporter cannot resolve.
        var missing = p
        let dry = AudioTrack(fileName:"unpublished.wav",displayName:"Local",duration:1)
        missing.audioArrangement = AudioArrangement(clips:[.init(source:dry)])
        let vmMissing = AppModel(); vmMissing.project = missing
        await vmMissing.sendChat(goal)
        check(vmMissing.pendingStudioReview == nil && vmMissing.project == missing && !vmMissing.history.canUndo,
              "slip must reject a missing printed timeline behind alternate picture")
        var corrupt = p
        try corrupt.masterReplacePicture(at:3,source:0,start:5)
        corrupt.filmMaster?.sources[0] = FilmMaster.Source(name:"missing",frames:144,hasAudio:false,pack:Data([1]))
        let invalidBin = corrupt
        check((try? corrupt.masterSlip(at:3,by:1)) == nil && corrupt == invalidBin,
              "slip validates even a nominally silent unrelated sound source pack")
        let local = AppModel(); local.project = p; local.plannerKind = .cloud
        await local.sendChat("检查母片滑动 镜2")
        check(local.chatMessages.last?.text.contains("可前移20帧、后移91帧") == true && local.lookupCount == 0,"slip local inspection")
        await local.sendChat(goal+"；导出MP4")
        check(local.pendingStudioReview == nil && local.project == p && local.lookupCount == 0,"slip unsupported mixed request no fallback")
        await local.sendChat(goal)
        guard let preview = local.pendingStudioReview, let row = preview.masterSlipRow else {
            check(false,"slip missing local preview \(local.chatMessages.map(\.text))");return []
        }
        check(row.start == 12 && row.cut.count == 22 && row.cut.pictureStart == 37 && row.cut.soundStart == 26 &&
              preview.initialTime == p.frameClock.seconds(23) && local.project == p,
              "slip review starts at fixed slot midpoint")
        await localLiteralReview(goal,p,preview.proposed)
        local.finishStudioReview(preview,apply:false)
        check(local.project == p && local.pendingStudioReview == nil && !local.history.canUndo,"slip cancel")
        await local.sendChat(goal)
        if let pending = local.pendingStudioReview {
            local.mutate(label:"Date stamp") { $0.name = "Reviewed later" }
            let changed = local.project
            local.finishStudioReview(pending,apply:true)
            check(local.project == changed && local.lastStudioReceipt == nil,"slip stale revision")
        } else { check(false,"slip stale proposal absent") }

        let scene:Step = ("inspect_project",["kind":"scene","page":1])
        let find:Step = ("find_capabilities",["query":id,"page":1])
        let describe:Step = ("describe_tool",["id":id,"page":1])
        let read:Step = ("inspect_master_slip",["shot":2])
        let nearby:Step = ("inspect_master_slip",["shot":3])
        let slide:Step = ("inspect_master_slide",["shot":2])
        let apply:Step = ("apply_edit",["action_json":raw])
        let wrong:Step = ("apply_edit",["action_json":raw.replacingOccurrences(of:"\"x\":6",with:"\"x\":-6")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"review linked source in-points"])
        let steps = [scene,find,describe,apply,slide,apply,read,wrong,apply,slide,finish,nearby,finish,read,finish]
        var proven = Set<String>()
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(mode == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PRIVATE_SLIP_BANK","PRIVATE_SLIP_SCENE"],reviewScript:steps)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == steps.count-1 else {
                check(false,"slip Agent \(mode) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [3,5,7,10,12],
                  "slip distinct exact read path and direction")
            let prior = trace[6], next = trace[13]
            check(prior["first"] as? Int == 12 && next["first"] as? Int == 12 &&
                  prior["count"] as? Int == 22 && next["count"] as? Int == 22 &&
                  prior["picture_start"] as? Int == 31 && next["picture_start"] as? Int == 37 &&
                  prior["sound_start"] as? Int == 20 && next["sound_start"] as? Int == 26,
                  "slip transport checks both in-points and preserves master slot")
            check(prior["min_shift"] as? Int == -20 && next["min_shift"] as? Int == -26 &&
                  prior["max_shift"] as? Int == 91 && next["max_shift"] as? Int == 85 &&
                  (trace[8]["verify_with_inspect_master_slip"] as? Agent33Transport.Object)?["shot"] as? Int == 2,
                  "slip transport reads handles at exactly the edited slot")
            check(vm.project == p && review.proposed == preview.proposed,"slip exact native proposal no implicit commit")
            vm.finishStudioReview(review,apply:true)
            let file = home.appendingPathComponent("slip-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            check(try ProjectPack.load(Data(contentsOf:file)).0 == vm.project && vm.lastStudioReceipt?.tools == [id] &&
                  vm.history.undoStack.count == 1,"slip one reviewed commit and intact archive")
            if vm.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            vm.undo(); check(vm.project == p,"slip one native undo")
        }
        if let film = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"],
           let alt = ProcessInfo.processInfo.environment["ANIMUSE_MASTER_ALT_PACK"] {
            try await masterSlipFilm(URL(fileURLWithPath:film),candidate:URL(fileURLWithPath:alt),home:home)
        }
        if failures.count == before {
            print("PASS master_slip: \(total-start) checks; 3 provider mocks, rational/120Hz, real approval/readback/reopen/undo, no runtime changes.")
        }
        return proven
    }

    @MainActor static func masterSlipFilm(_ film:URL,candidate two:URL,home:URL) async throws {
        var p = try ProjectPack.stageAudio(Data(contentsOf:film),in:home).project
        guard let audio = p.audio, let count = p.frameClock.count(seconds:p.duration) else { check(false,"missing real film audio"); return }
        let starts = p.markersList.map { Int(($0.time*p.frameRate).rounded()) }
        guard starts.count == 5, starts[1] == 23, starts[2] == 75 else { check(false,"slip proof fixture");return }
        let cuts = starts + [count]
        try FilmMasterMedia.add(Data(contentsOf:two),to:&p)
        for i in starts.indices { try p.masterInsert(source:0,start:cuts[i],count:cuts[i+1]-cuts[i],at:i,scene:"Scene") }
        try p.masterReplacePicture(at:1,source:1,start:35)
        try p.masterReplaceSound(at:1,source:1,start:40,limit:try FilmMaster.soundCapacity(1,in:p))
        try p.masterSound(at:0,gain:0.6,lead:0,tail:4,fadeIn:2,fadeOut:4)
        try p.masterSound(at:1,gain:0.7,lead:4,tail:5,fadeIn:3,fadeOut:4)
        try p.masterSound(at:2,gain:0.8,lead:5,tail:3,fadeIn:4,fadeOut:3)
        let vm = AppModel(); vm.project = p
        await vm.sendChat("母片滑动素材 镜2 后移6帧")
        guard let review = vm.pendingStudioReview, let row = review.masterSlipRow else {
            check(false,"slip film proposal \(vm.chatMessages.map(\.text))");return
        }
        check(row.cut.pictureStart == 41 && row.cut.soundStart == 46 && row.start == 23 &&
              row.cut.count == 52 && review.initialTime == p.frameClock.seconds(49),"slip linked real take")
        vm.finishStudioReview(review,apply:true)
        let active = home.appendingPathComponent(audio.fileName)
        let archive = home.appendingPathComponent("slipped-film.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:active,to:archive,sourceDirectory:home)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:archive))
        check(reopened.project == vm.project && reopened.sources.count == 3,"slip exact reopened master and dry stems")
        let old = try FilmMasterMedia.Plan(project:p,currentAudio:active,scratch:home,settings:.init())
        let new = try FilmMasterMedia.Plan(project:reopened.project,currentAudio:active,scratch:home,settings:.init())
        check(old.spec == new.spec && old.cues[1].offset != new.cues[1].offset &&
              old.cues.prefix(1).map(\.offset) == new.cues.prefix(1).map(\.offset) &&
              old.cues.dropFirst(2).map(\.offset) == new.cues.dropFirst(2).map(\.offset),"slip shifts only the selected absolute audio placement")
        var changed = 0
        for frame in 0..<count {
            guard let a = old.master.index(at:frame), let b = new.master.index(at:frame),
                  let srcA = old.shots[a.source]?.picture, let srcB = new.shots[b.source]?.picture else {
                check(false,"slip real frame route");return
            }
            let previous = try StandaloneSVG.encode(srcA,time:srcA.frameClock.seconds(a.frame))
            let revised = try StandaloneSVG.encode(srcB,time:srcB.frameClock.seconds(b.frame))
            if previous != revised { changed += 1 }
            if (23..<75).contains(frame) {
                let source = old.shots[1]!.picture, index = 41+frame-23
                let ref = try StandaloneSVG.encode(source,time:p.frameClock.seconds(index))
                check(revised == ref && b.source == 1 && b.frame == index,"slip real source advance")
            } else {
                check(previous == revised && a.source == b.source && a.frame == b.frame,"slip real unchanged picture")
            }
        }
        func pcm(_ plan:FilmMasterMedia.Plan,_ tag:String) throws -> [Int:URL] {
            var files = [Int:URL]()
            for id in plan.audioSources {
                let bytes = try plan.shots[id]?.sound.map { try Data(contentsOf:$0) } ?? Data()
                guard bytes.count > 44, String(decoding:bytes[36..<40],as:UTF8.self) == "data"
                else { check(false,"slip real PCM fixture format");return [:] }
                let path = home.appendingPathComponent("\(tag)-\(id).s16")
                try bytes.dropFirst(44).write(to:path)
                files[id] = path
            }
            return files
        }
        let a = home.appendingPathComponent("before-slip.wav"), b = home.appendingPathComponent("after-slip.wav")
        try FilmMasterMedia.mix(old,pcm:pcm(old,"old"),to:a)
        try FilmMasterMedia.mix(new,pcm:pcm(new,"new"),to:b)
        let x = try Data(contentsOf:a), y = try Data(contentsOf:b)
        let lo = 44+new.spec.samples(19)*4, hi = 44+new.spec.samples(80)*4
        check(x.count == y.count && x.prefix(lo) == y.prefix(lo) && x.suffix(x.count-hi) == y.suffix(y.count-hi) &&
              x[lo..<hi] != y[lo..<hi],"slip retains PCM beyond fixed J/L envelope")
        vm.undo(); check(vm.project == p,"slip real movie undo")
        print("ARCHIVE master_slip: \(changed)/\(count) SVG frames differ in editable cut; picture 35→41, sound 40→46, cut 23…74 fixed, PCM outside 19…79 unchanged.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func unstyledPenInChat(source:URL,scratch:URL) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let first = failures.count
        let original = try MohoExchange.load(source).project
        guard let can = StudioActions.exactLayer("can6",in:original), let swatch = can.art?.shapes.first,
              swatch.strokeHex == "#463201", swatch.styleLinks == nil else { check(false,"Cans pen fixture missing"); return }
        let native = AppModel(); native.project = original
        try native.editVectorOutline(layer:can.id,shape:0,colorHex:"#4632FF",strokeWidth:9,
                                     epoch:native.documentEpoch,revision:native.revision)
        let expected = native.project
        var known = swatch
        known.strokeHex = "#4632FF"; known.strokeWidth = 9
        check(expected.layer(can.id)?.art?.shapes.first == known,"Cans inspector: shape-specific colour and width")
        native.undo()
        check(native.project == original && !native.history.canUndo,"Cans inspector: single undo")

        let local = "调整轮廓 can6 形状0 描边#4632FF 宽9"
        let goal = "把 can6 第一个形状的轮廓改为 #4632FF 并加粗到9像素。保留原填色。"
        let action = ##"{"preset":"shape_outline","target":"can6","from":0,"shape":"both","size":9,"color":"#4632FF"}"##
        let id = StudioPerformance.outline.rawValue
        let pen:Step = ("inspect_ink",["target":"can6","shape":0,"time":0,"page":1])
        let calls:[Step] = [("inspect_project",["kind":"scene","page":1]),
                            ("find_capabilities",["query":id,"page":1]),
                            ("describe_tool",["id":id,"page":1]), pen,
                            ("apply_edit",["action_json":action]), pen,
                            ("finish_task",["outcome":"complete","note":"已核对线宽与描边色"])]
        func matches(_ reply:Object,color:String,width:Double) -> Bool {
            guard reply["layer"] as? String == can.id.uuidString, reply["shape"] as? Int == 0,
                  let rows = reply["stops"] as? [Object] else { return false }
            let marks = rows.filter { $0["width"] != nil }
            return marks.count >= 3 && marks.allSatisfy {
                $0["color"] as? String == color && abs(($0["width"] as? Double ?? -1) - width) < 1e-7
            }
        }
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = original; vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat(local)
                guard let cancel = vm.pendingStudioReview else { check(false,"Cans: missing cancel review"); continue }
                vm.finishStudioReview(cancel,apply:false)
                check(vm.project == original && !vm.history.canUndo,"Cans: exact cancel")
                await vm.sendChat(local)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == original && !vm.history.canUndo,mode+" Cans: staging only")
                },expectedGoal:goal,excluded:[".moho",original.mohoOrigin!.sha256],reviewScript:calls)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                check(trace.count == 6 && Agent33Transport.state?.errors.isEmpty == true &&
                      trace.allSatisfy({ $0["ok"] as? Bool == true }) && trace[4]["tool"] as? String == id &&
                      matches(trace[3],color:"#463201",width:swatch.strokeWidth) &&
                      matches(trace[5],color:"#4632FF",width:9),mode+" Cans: requested shape's original and final native pen")
            }
            guard let review = vm.pendingStudioReview else {
                check(false,mode+" Cans: missing review \(vm.chatMessages.map(\.text))"); continue
            }
            check(vm.project == original && review.proposed == expected && !vm.history.canUndo,mode+" Cans: matches inspector")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1 && vm.imported.isEmpty &&
                  vm.exportRequests.isEmpty && vm.lookupCount == 0,mode+" Cans: atomic edit only")
            let pack = scratch.appendingPathComponent("Private-Moho-CanPen-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
            let output = try MohoOverlay.preview(reopened,original:source)
            check(reopened == expected && output.receipt.changedValues == 4,mode+" Cans: save and reopen")
            try output.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-CanPen-\(mode).moho"))
            await vm.sendChat("撤销")
            check(vm.project == original && !vm.history.canUndo,mode+" Cans: one exact undo")
        }
        if failures.count == first { print("PASS native Cans pen + local chat + three Agent protocols: actual pen before/after, one review, reopen, undo") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterExtractProof() async throws -> Set<String> {
        typealias Step = (String,Agent33Transport.Object)
        let start = total, before = failures.count
        let id = StudioMasterExtract.id, goal = StudioMasterExtract.example
        let command = #"{"preset":"master_extract","target":"master","from":31,"to":40}"#
        let wire = try StudioBridge.scopedPlan("{\"actions\":["+command+"]}")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:home) }
        func fixture(_ rate:(Int,Int)) throws -> Project {
            var p = try editorialFixture()
            try p.setFrameRate(numerator:rate.0,denominator:rate.1)
            p.duration = p.frameClock.seconds(144)
            var q = p; q.name = "PRIVATE_EXTRACT_BANK"; q.backgroundHex = "#365692"
            let pack = home.appendingPathComponent("bank-\(rate.0)-\(rate.1).animuse-pack")
            try ProjectPack.save(q,audioURL:nil,to:pack)
            try FilmMasterMedia.add(Data(contentsOf:pack),to:&p)
            for (i,row) in [(3,12),(20,22),(48,20),(80,14)].enumerated() {
                try p.masterInsert(source:i == 3 ? 1 : 0,start:row.0,count:row.1,at:i,scene:"PRIVATE_EXTRACT_SCENE")
            }
            try p.masterReplacePicture(at:1,source:1,start:31)
            try p.masterSound(at:1,gain:0.5,lead:2,tail:0,fadeIn:2,fadeOut:3)
            try p.masterSound(at:2,gain:0.7,lead:1,tail:3,fadeIn:2,fadeOut:3)
            return p
        }
        let p = try fixture((24,1)), exact = try await builtin(goal,p)
        check(wire.actions == exact.actions && StudioActions.checkedModelPlan(wire,prompt:goal).actions == exact.actions,
              "extract exact local and cloud contract")
        check(StudioDirectory.items.contains { $0.id == id && $0.group == .edit && $0.prompt == goal },"extract discoverable")
        for bad in ["母片波纹删除 40–31帧","母片波纹删除 32–40帧","母片波纹删除 31–40帧；清空画布","母片删镜 镜2"] {
            check(StudioActions.checkedModelPlan(wire,prompt:bad).actions.isEmpty,"extract bound to each requested frame")
        }
        for bad in [command.replacingOccurrences(of:",\"to\":40",with:""),
                    command.replacingOccurrences(of:"\"from\":31",with:"\"from\":true"),
                    command.replacingOccurrences(of:"\"to\":40",with:"\"to\":40.5")] {
            let decoded = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(decoded.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,"extract malformed wire refused")
        }
        var expected:Project?
        for rate in [(24,1),(30_000,1001),(120,1)] {
            let base = rate == (24,1) ? p : try fixture(rate)
            let result = PreparedPlan.baked(exact, project: base, at: 0)
            guard let compact = result.editedProject, let a = base.filmMaster, let b = compact.filmMaster else {
                check(false,"extract missing \(rate) proposal: \(result.failure ?? "")");continue
            }
            if rate == (24,1) { expected = compact }
            check(b.frames == 58 && a.sources == b.sources && b.cuts.map(\.count) == [12,19,13,14] &&
                  b.cuts[0] == a.cuts[0] && b.cuts[3] == a.cuts[3] &&
                  b.cuts[1].fadeOut == 0 && b.cuts[1].lead == 2 &&
                  b.cuts[2].fadeIn == 0 && b.cuts[2].tail == 3,"extract exact retained envelopes and references")
            for frame in 0..<b.frames {
                let old = a.index(at:frame < 31 ? frame : frame+10), new = b.index(at:frame)
                check(old?.source == new?.source && old?.frame == new?.frame,"extract frame lookup \(rate) \(frame)")
            }
        }
        for range in [0..<68,40..<70,32..<41,31..<34,34..<41,20..<20,(-1)..<20] {
            var bad = p
            check((try? bad.masterExtract(range)) == nil && bad == p,"extract atomic refusal \(range)")
        }
        var one = p; try one.masterRemove(at:3); try one.masterRemove(at:2); try one.masterRemove(at:1)
        for range in [0..<11,1..<12,1..<11] {
            var q = one; try q.masterExtract(range)
            check(q.filmMaster?.frames == 12-range.count,"native extract may preserve either side or both from one take")
        }
        let local = AppModel(); local.plannerKind = .cloud; local.project = p
        await local.sendChat("检查母片波纹 31–40帧")
        check(local.chatMessages.last?.text.contains("68 → 58帧") == true && local.lookupCount == 0,"extract local numeric inspection")
        await local.sendChat(goal+"；导出MP4")
        check(local.pendingStudioReview == nil && local.project == p && local.lookupCount == 0,"extract mixed goal cannot fall back")
        await local.sendChat(goal)
        guard let proposal = local.pendingStudioReview, let expected else {
            check(false,"extract local preview missing: \(local.chatMessages.map(\.text))");return []
        }
        check(proposal.proposed == expected && proposal.masterExtractRange == 31..<41 &&
              proposal.initialTime == p.frameClock.seconds(31) && local.project == p,"local correct extract preview")
        await localLiteralReview(goal,p,proposal.proposed)
        local.finishStudioReview(proposal,apply:false)
        check(local.project == p && !local.history.canUndo,"extract cancel")
        await local.sendChat(goal)
        if let stale = local.pendingStudioReview {
            local.mutate(label:"Later unrelated edit") { $0.name = "Changed later" }
            let changed = local.project; local.finishStudioReview(stale,apply:true)
            check(local.project == changed && local.lastStudioReceipt == nil,"extract stale review refused")
        } else { check(false,"extract stale review absent") }

        let inspect:Step = ("inspect_master_extract",["first":31,"last":40])
        let another:Step = ("inspect_master_extract",["first":30,"last":40])
        let edit:Step = ("apply_edit",["action_json":command])
        let wrong:Step = ("apply_edit",["action_json":command.replacingOccurrences(of:"\"to\":40",with:"\"to\":41")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"Verified both source edges and compact duration"])
        let steps:[Step] = [("inspect_project",["kind":"scene","page":1]),
                           ("find_capabilities",["query":id,"page":1]),("describe_tool",["id":id,"page":1]),
                           another,edit,inspect,wrong,edit,another,finish,inspect,finish]
        var proven = Set<String>()
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(mode == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PRIVATE_EXTRACT_BANK","PRIVATE_EXTRACT_SCENE"],reviewScript:steps)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == steps.count-1 else {
                check(false,"extract Agent \(mode) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [4,6,9],
                  "extract Agent exact span before and after")
            check(trace[5]["total_frames"] as? Int == 68 && trace[10]["total_frames"] as? Int == 58 &&
                  trace[5]["before"] as? [Int] == trace[10]["before"] as? [Int] &&
                  trace[5]["after"] as? [Int] == trace[10]["at"] as? [Int],
                  "extract Agent witness retained source frames on both sides")
            check(vm.project == p && review.proposed == expected && vm.exportRequests.isEmpty,
                  "extract exact native proposal, never implicit apply or export")
            vm.finishStudioReview(review,apply:true)
            let file = home.appendingPathComponent("extract-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            check(try ProjectPack.load(Data(contentsOf:file)).0 == expected &&
                  vm.lastStudioReceipt?.tools == [id] && vm.history.undoStack.count == 1,"extract readable single commit")
            if vm.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            vm.undo(); check(vm.project == p,"extract one undo")
        }
        if let a = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"],
           let b = ProcessInfo.processInfo.environment["ANIMUSE_MASTER_ALT_PACK"] {
            try await masterExtractFilm(URL(fileURLWithPath:a),candidate:URL(fileURLWithPath:b),home:home)
        }
        if failures.count == before { print("PASS master_extract: \(total-start) checks; explicit Agent proof and native archive edit.") }
        return proven
    }

    @MainActor static func masterExtractFilm(_ film:URL,candidate two:URL,home:URL) async throws {
        var p = try ProjectPack.stageAudio(Data(contentsOf:film),in:home).project
        guard let audio = p.audio, let count = p.frameClock.count(seconds:p.duration) else { check(false,"extract real audio");return }
        let starts = p.markersList.map { Int(($0.time*p.frameRate).rounded()) }
        guard starts.count == 5, count == 192 else { check(false,"extract real fixture");return }
        let cuts = starts + [count]
        try FilmMasterMedia.add(Data(contentsOf:two),to:&p)
        for i in starts.indices { try p.masterInsert(source:0,start:cuts[i],count:cuts[i+1]-cuts[i],at:i,scene:"Scene") }
        try p.masterReplacePicture(at:1,source:1,start:35)
        try p.masterReplaceSound(at:1,source:1,start:40,limit:try FilmMaster.soundCapacity(1,in:p))
        try p.masterSound(at:0,gain:0.6,lead:0,tail:4,fadeIn:2,fadeOut:4)
        try p.masterSound(at:1,gain:0.7,lead:4,tail:5,fadeIn:3,fadeOut:4)
        try p.masterSound(at:2,gain:0.8,lead:5,tail:3,fadeIn:4,fadeOut:3)
        let vm = AppModel(); vm.project = p
        await vm.sendChat("母片波纹删除 56–98帧")
        guard let review = vm.pendingStudioReview, review.masterExtractRange == 56..<99 else {
            check(false,"extract real preview: \(vm.chatMessages.map(\.text))");return
        }
        vm.finishStudioReview(review,apply:true)
        let active = home.appendingPathComponent(audio.fileName)
        let archive = home.appendingPathComponent("extracted-film.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:active,to:archive,sourceDirectory:home)
        let open = try ProjectPack.loadSources(Data(contentsOf:archive))
        check(open.project == vm.project && open.sources.count == 3,"extract real archive and original dry stems")
        let old = try FilmMasterMedia.Plan(project:p,currentAudio:active,scratch:home,settings:.init())
        let new = try FilmMasterMedia.Plan(project:open.project,currentAudio:active,scratch:home,settings:.init())
        check(new.spec.frames == 149 && new.master.sources == old.master.sources,"compact 43 frames without removing sources")
        for frame in 0..<149 {
            let original = frame < 56 ? frame : frame+43
            guard let a = old.master.index(at:original), let b = new.master.index(at:frame),
                  let left = old.shots[a.source]?.picture, let right = new.shots[b.source]?.picture else {
                check(false,"extract missing real frame");return
            }
            check(a.source == b.source && a.frame == b.frame,"extract real address")
            let expected = try StandaloneSVG.encode(left,time:left.frameClock.seconds(a.frame))
            let got = try StandaloneSVG.encode(right,time:right.frameClock.seconds(b.frame))
            check(expected == got,"extract unchanged kept visual phases")
        }
        func mix(_ s:FilmMasterMedia.Plan,_ tag:String) throws -> Data {
            var pcm = [Int:URL]()
            for id in s.audioSources {
                let bytes = try s.shots[id]?.sound.map { try Data(contentsOf:$0) } ?? Data()
                guard bytes.count > 44, String(decoding:bytes[36..<40],as:UTF8.self) == "data"
                else { throw FilmMaster.Problem.mix }
                let url = home.appendingPathComponent("\(tag)-\(id).s16")
                try bytes.dropFirst(44).write(to:url); pcm[id] = url
            }
            let url = home.appendingPathComponent("\(tag).wav")
            try FilmMasterMedia.mix(s,pcm:pcm,to:url)
            return try Data(contentsOf:url)
        }
        let a = try mix(old,"pre"), b = try mix(new,"extracted")
        let lo = 44+old.spec.samples(56)*4, hi = 44+old.spec.samples(99)*4
        check(b.dropFirst(44) == a[44..<lo] + a[hi...],"retained full stereo PCM byte-exact after 43-frame extract")
        vm.undo(); check(vm.project == p,"extract real undo")
        print("ARCHIVE master_extract: 149 retained SVG frames byte-exact and \(new.spec.samples(149)) retained stereo sample frames byte-exact.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func combinedPressurePenInChat(source:URL,scratch:URL) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let first = failures.count, baseline = total
        let original = try MohoExchange.load(source).project
        guard let nose = StudioActions.exactLayer("nose",in:original), let old = nose.art?.shapes.first,
              let owner = old.styleLinks?.width, old.ink?.stops.count == 3 else {
            check(false,"Kusi combined pen fixture"); return
        }
        let native = AppModel(); native.project = original
        let epoch = native.documentEpoch, revision = native.revision
        try native.editVectorOutline(layer:nose.id,shape:0,colorHex:"#FF000080",strokeWidth:13.5,
                                     epoch:epoch,revision:revision)
        let expected = native.project
        let new = expected.layer(nose.id)!.art!.shapes[0]
        let sourceKnots = old.ink!.stops, editedKnots = new.ink?.stops ?? []
        check(new.strokeHex == "#FF000080" && new.strokeWidth == 13.5 && new.styleLinks?.width == nil,
              "Combined manual inspector: selected swatch and local width")
        check(new.commands == old.commands && new.fillHex == old.fillHex && editedKnots.count == 3,
              "Combined manual inspector: exact source geometry and fill")
        for (a,b) in zip(sourceKnots,editedKnots) {
            check(a.command == b.command && a.time == b.time && b.hex == "#FF000080",
                  "Combined manual inspector: same knot receives uniform colour")
            check(abs(a.width/old.strokeWidth-b.width/new.strokeWidth) < 1e-8,
                  "Combined manual inspector: unchanged knot ratio")
        }
        check(expected.sharedStyles == original.sharedStyles && StyleBook.counts(in:expected)[owner] == 47,
              "Combined manual inspector: 47 untouched UUID links")
        do {
            try native.editVectorOutline(layer:nose.id,shape:0,colorHex:"#00FF00",strokeWidth:3,
                                         epoch:epoch,revision:revision)
            check(false,"Kusi combined pen stale inspector")
        } catch VectorOutlineEdit.Failure.stale {}
        check(native.project == expected,"Stale original inspector cannot overwrite reviewed value")
        native.undo()
        check(native.project == original && !native.history.canUndo,"Inspector: one undo")

        let exact = "调整轮廓 nose 形状0 描边#FF000080 宽13.5 保持压力比例"
        let goal = "把 nose 形状0的描边改为 #FF000080，局部线宽 13.5 像素。保持原压力比例，不改填色或其他轮廓。"
        let act = ##"{"preset":"shape_outline","target":"nose","from":0,"shape":"both","size":13.5,"color":"#FF000080","hint":"relative"}"##
        let id = StudioPerformance.outline.rawValue
        let read:Step = ("inspect_ink",["target":"nose","shape":0,"time":0,"page":1])
        let calls:[Step] = [("inspect_project",["kind":"scene","page":1]),("find_capabilities",["query":id,"page":1]),
                            ("describe_tool",["id":id,"page":1]),read,("apply_edit",["action_json":act]),read,
                            ("finish_task",["outcome":"complete","note":"已核对指定轮廓的配色和压力比例"])]
        func penSamples(_ reply:Object) -> [(Int,Double,String)] {
            (reply["stops"] as? [Object] ?? []).compactMap { row in
                guard let i = row["command"] as? Int, let w = row["width"] as? Double,
                      let c = row["color"] as? String else { return nil }
                return (i,w,c)
            }
        }
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = original; vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat(exact)
                guard let cancel = vm.pendingStudioReview else { check(false,"Kusi combined missing review"); continue }
                vm.finishStudioReview(cancel,apply:false)
                check(vm.project == original && !vm.history.canUndo,"Kusi combined exact cancel")
                await vm.sendChat(exact)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == original && !vm.history.canUndo && vm.imported.isEmpty && vm.exportRequests.isEmpty,
                          mode+" no live mutation during model turns")
                },expectedGoal:goal,excluded:[".moho",original.mohoOrigin!.sha256],reviewScript:calls)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == 6 else {
                    check(false,mode+" Kusi combined incomplete trace \(Agent33Transport.state?.errors ?? [])"); continue
                }
                let a = penSamples(trace[3]), b = penSamples(trace[5])
                check(Agent33Transport.state?.errors.isEmpty == true &&
                      trace.allSatisfy({ $0["ok"] as? Bool == true }),mode+" completed review tool calls")
                check(trace[4]["tool"] as? String == id && trace[3]["layer"] as? String == nose.id.uuidString &&
                      trace[5]["layer"] as? String == nose.id.uuidString,mode+" exact edit and readback target")
                check(a.count >= 3 && a.count == b.count,mode+" pressure probe count")
                for (x,y) in zip(a,b) {
                    check(x.0 == y.0 && x.2 == "#000000" && y.2 == "#FF000080",mode+" same source knot, new RGBA")
                    check(abs(x.1/old.strokeWidth-y.1/new.strokeWidth) < 1e-8,mode+" unchanged pressure ratio")
                }
            }
            guard let review = vm.pendingStudioReview else { check(false,mode+" combined review missing"); continue }
            check(vm.project == original && !vm.history.canUndo && review.proposed == expected &&
                  review.plan.actions.count == 1 && review.plan.actions[0].shape == "both",
                  mode+" one reviewed edit equals native inspector")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1 && vm.lookupCount == 0 &&
                  vm.imported.isEmpty && vm.exportRequests.isEmpty,mode+" one acceptance, no file access")
            let pack = scratch.appendingPathComponent("Private-Moho-CombinedPen-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
            let output = try MohoOverlay.preview(reopened,original:source)
            check(reopened == expected && output.receipt.changedValues == 5,mode+" save/reopen exactly")
            try output.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-CombinedPen-\(mode).moho"))
            await vm.sendChat("撤销")
            check(vm.project == original && !vm.history.canUndo,mode+" exact undo")
        }
        if failures.count == first { print("PASS Kusi one combined pen edit: \(total-baseline) checks on native inspector, local chat and three intercepted Agent wires") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterOverwriteProof() async throws -> Set<String> {
        typealias Step = (String,Agent33Transport.Object)
        let start = total, before = failures.count
        let id = StudioMasterOverwrite.id, goal = StudioMasterOverwrite.example
        let command = #"{"preset":"master_overwrite","target":"master","from":31,"to":40,"x":1,"y":13}"#
        let wire = try StudioBridge.scopedPlan("{\"actions\":["+command+"]}")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:home) }
        func fixture(_ rate:(Int,Int)) throws -> Project {
            var p = try editorialFixture()
            try p.setFrameRate(numerator:rate.0,denominator:rate.1)
            p.duration = p.frameClock.seconds(144)
            var q = p; q.name = "PRIVATE_OVERWRITE_BANK"; q.backgroundHex = "#365692"
            let pack = home.appendingPathComponent("bank-\(rate.0)-\(rate.1).animuse-pack")
            let voice = home.appendingPathComponent("fixture-\(rate.0)-\(rate.1).wav")
            let frames = Int((q.duration*48_000).rounded(.up))
            let samples = (0..<(frames*2)).map { Float(sin(2*Double.pi*384*Double($0/2)/48_000))*0.1 }
            try VoiceSamples.writeWAV(voice,samples:samples,sampleRate:48_000,channels:2)
            q.audio = .init(fileName:voice.lastPathComponent,displayName:"PRIVATE_OVERWRITE_SOUND",duration:q.duration)
            try ProjectPack.save(q,audioURL:voice,to:pack)
            try FilmMasterMedia.add(Data(contentsOf:pack),to:&p)
            for (i,row) in [(3,12),(20,22),(48,20),(80,14)].enumerated() {
                try p.masterInsert(source:i == 3 ? 1 : 0,start:row.0,count:row.1,at:i,scene:"PRIVATE_OVERWRITE_SCENE")
            }
            try p.masterReplacePicture(at:1,source:1,start:31)
            try p.masterSound(at:1,gain:0.5,lead:2,tail:0,fadeIn:2,fadeOut:3)
            try p.masterSound(at:2,gain:0.7,lead:1,tail:3,fadeIn:2,fadeOut:3)
            return p
        }
        let p = try fixture((24,1)), exact = try await builtin(goal,p)
        check(wire.actions == exact.actions && StudioActions.checkedModelPlan(wire,prompt:goal).actions == exact.actions,
              "overwrite exact local and cloud contract")
        check(StudioDirectory.items.contains { $0.id == id && $0.group == .edit && $0.prompt == goal },"overwrite discoverable")
        for bad in ["母片覆盖声画 40–31帧 源1 入13帧","母片覆盖声画 31–40帧 源1 入14帧","母片覆盖声画 31–40帧 源1 入13帧；清空画布","母片删镜 镜2"] {
            check(StudioActions.checkedModelPlan(wire,prompt:bad).actions.isEmpty,"overwrite bound to each requested frame")
        }
        for bad in [command.replacingOccurrences(of:",\"to\":40",with:""),
                    command.replacingOccurrences(of:"\"from\":31",with:"\"from\":true"),
                    command.replacingOccurrences(of:"\"to\":40",with:"\"to\":40.5")] {
            let decoded = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(decoded.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,"overwrite malformed wire refused")
        }
        var expected:Project?
        for rate in [(24,1),(30_000,1001),(120,1)] {
            let base = rate == (24,1) ? p : try fixture(rate)
            let result = PreparedPlan.baked(exact, project: base, at: 0)
            guard let changed = result.editedProject, let a = base.filmMaster, let b = changed.filmMaster else {
                check(false,"overwrite missing \(rate) proposal: \(result.failure ?? "")");continue
            }
            if rate == (24,1) { expected = changed }
            let c = b.cuts[2]
            check(b.frames == 68 && a.sources == b.sources && b.cuts.map(\.count) == [12,19,10,13,14] &&
                  b.cuts[0] == a.cuts[0] && b.cuts[4] == a.cuts[3] &&
                  c.pictureSource == 1 && c.soundSource == 1 && c.pictureStart == 13 && c.soundStart == 13 &&
                  c.soundTake?.offset == 0 && c.soundTake?.limit == 144 &&
                  b.cuts[1].fadeOut == 0 && b.cuts[3].tail == 3,"overwrite stable length and explicit locked A/V")
            for frame in 0..<b.frames {
                let got = b.index(at:frame)
                if (31..<41).contains(frame) {
                    check(got?.source == 1 && got?.frame == 13+frame-31,"overwrite synchronized addresses \(rate) \(frame)")
                } else {
                    let old = a.index(at:frame)
                    check(old?.source == got?.source && old?.frame == got?.frame,"unchanged outside overwrite \(rate) \(frame)")
                }
            }
        }
        for (span,source,start) in [(31..<41,0,13),(31..<41,1,136),(31..<41,1,-1),(31..<41,2,13),
                                    (40..<70,1,13),(32..<41,1,13),(31..<34,1,13),(20..<20,1,13)] {
            var q = p
            check((try? q.masterOverwrite(span,source:source,start:start)) == nil && q == p,
                  "overwrite clips no outside audio, rejects missing or silent source")
        }
        var forged = p
        forged.filmMaster?.sources[0] = FilmMaster.Source(name:"Fake",frames:144,hasAudio:true,pack:Data([1]))
        let untrusted = forged
        check((try? forged.masterOverwrite(31..<41,source:1,start:13)) == nil && forged == untrusted,
              "overwrite cannot rely on forged staged audio metadata")
        var one = p
        try one.masterRemove(at:3); try one.masterRemove(at:2); try one.masterRemove(at:1)
        for range in [0..<11,1..<12,1..<11,0..<12] {
            var q = one
            try q.masterOverwrite(range,source:1,start:13)
            check(q.filmMaster?.frames == 12,"overwrite handles head, tail, middle and whole reel")
        }
        guard var repeatEdit = expected else { return [] }
        check((try? repeatEdit.masterOverwrite(31..<41,source:1,start:13)) == nil && repeatEdit == expected,
              "identical repeat does not record an undo")
        let local = AppModel(); local.plannerKind = .cloud; local.project = p
        await local.sendChat("检查母片覆盖 31–40帧 源1 入13帧")
        check(local.chatMessages.last?.text.contains("片长维持68帧") == true && local.lookupCount == 0,"overwrite local numeric inspection")
        await local.sendChat(goal+"；导出MP4")
        check(local.pendingStudioReview == nil && local.project == p && local.lookupCount == 0,"overwrite mixed goal cannot fall back")
        await local.sendChat(goal)
        guard let proposal = local.pendingStudioReview, let expected else {
            check(false,"overwrite local preview missing: \(local.chatMessages.map(\.text))");return []
        }
        check(proposal.proposed == expected && proposal.masterOverwriteRange == 31..<41 &&
              proposal.initialTime == p.frameClock.seconds(35) && local.project == p,"local correct overwrite preview")
        await localLiteralReview(goal,p,proposal.proposed)
        local.finishStudioReview(proposal,apply:false)
        check(local.project == p && !local.history.canUndo,"overwrite cancel")
        await local.sendChat(goal)
        if let stale = local.pendingStudioReview {
            local.mutate(label:"Later unrelated edit") { $0.name = "Changed later" }
            let changed = local.project; local.finishStudioReview(stale,apply:true)
            check(local.project == changed && local.lastStudioReceipt == nil,"overwrite stale review refused")
        } else { check(false,"overwrite stale review absent") }

        let inspect:Step = ("inspect_master_overwrite",["first":31,"last":40,"source":1,"start":13])
        let another:Step = ("inspect_master_overwrite",["first":31,"last":40,"source":1,"start":14])
        let edit:Step = ("apply_edit",["action_json":command])
        let wrong:Step = ("apply_edit",["action_json":command.replacingOccurrences(of:"\"y\":13",with:"\"y\":14")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"Verified exact sound and picture take"])
        let steps:[Step] = [("inspect_project",["kind":"scene","page":1]),
                           ("find_capabilities",["query":id,"page":1]),("describe_tool",["id":id,"page":1]),
                           another,edit,inspect,wrong,edit,another,finish,inspect,finish]
        var proven = Set<String>()
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(mode == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PRIVATE_OVERWRITE_BANK","PRIVATE_OVERWRITE_SCENE","PRIVATE_OVERWRITE_SOUND"],reviewScript:steps)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == steps.count-1 else {
                check(false,"overwrite Agent \(mode) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [4,6,9],
                  "overwrite Agent exact span before and after")
            let row = trace[10]["selected"] as? Agent33Transport.Object
            func address(_ x:[Int]?) -> [Int] { Array((x ?? []).dropFirst()) }
            check(trace[5]["total_frames"] as? Int == 68 && trace[10]["total_frames"] as? Int == 68 &&
                  address(trace[5]["before"] as? [Int]) == address(trace[10]["before"] as? [Int]) &&
                  address(trace[5]["after"] as? [Int]) == address(trace[10]["after"] as? [Int]) &&
                  row?["picture_source"] as? Int == 1 && row?["picture_start"] as? Int == 13 &&
                  row?["sound_source"] as? Int == 1 && row?["sound_start"] as? Int == 13,
                  "overwrite Agent verified both sources plus unchanged edge addresses")
            check(vm.project == p && review.proposed == expected && vm.exportRequests.isEmpty,
                  "overwrite exact native proposal, never implicit apply or export")
            vm.finishStudioReview(review,apply:true)
            let file = home.appendingPathComponent("overwrite-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            check(try ProjectPack.load(Data(contentsOf:file)).0 == expected &&
                  vm.lastStudioReceipt?.tools == [id] && vm.history.undoStack.count == 1,"overwrite readable single commit")
            if vm.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            vm.undo(); check(vm.project == p,"overwrite one undo")
        }
        if let a = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"],
           let b = ProcessInfo.processInfo.environment["ANIMUSE_MASTER_ALT_PACK"] {
            try await masterOverwriteFilm(URL(fileURLWithPath:a),candidate:URL(fileURLWithPath:b),home:home)
        }
        if failures.count == before { print("PASS master_overwrite: \(total-start) checks; explicit Agent proof and native archive edit.") }
        return proven
    }

    @MainActor static func masterOverwriteFilm(_ film:URL,candidate two:URL,home:URL) async throws {
        var p = try ProjectPack.stageAudio(Data(contentsOf:film),in:home).project
        guard let audio = p.audio, let count = p.frameClock.count(seconds:p.duration) else { check(false,"overwrite real audio");return }
        let starts = p.markersList.map { Int(($0.time*p.frameRate).rounded()) }
        guard starts.count == 5, count == 192 else { check(false,"overwrite real fixture");return }
        let cuts = starts + [count]
        try FilmMasterMedia.add(Data(contentsOf:two),to:&p)
        for i in starts.indices { try p.masterInsert(source:0,start:cuts[i],count:cuts[i+1]-cuts[i],at:i,scene:"Scene") }
        try p.masterReplacePicture(at:1,source:1,start:35)
        try p.masterReplaceSound(at:1,source:1,start:40,limit:try FilmMaster.soundCapacity(1,in:p))
        try p.masterSound(at:0,gain:0.6,lead:0,tail:4,fadeIn:2,fadeOut:4)
        try p.masterSound(at:1,gain:0.7,lead:4,tail:5,fadeIn:3,fadeOut:4)
        try p.masterSound(at:2,gain:0.8,lead:5,tail:3,fadeIn:4,fadeOut:3)
        let vm = AppModel(); vm.project = p
        await vm.sendChat("母片覆盖声画 56–98帧 源1 入112帧")
        guard let review = vm.pendingStudioReview, review.masterOverwriteRange == 56..<99 else {
            check(false,"overwrite real preview: \(vm.chatMessages.map(\.text))");return
        }
        vm.finishStudioReview(review,apply:true)
        let active = home.appendingPathComponent(audio.fileName)
        let archive = home.appendingPathComponent("overwritten-film.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:active,to:archive,sourceDirectory:home)
        let open = try ProjectPack.loadSources(Data(contentsOf:archive))
        check(open.project == vm.project && open.sources.count == 3,"overwrite real archive and original dry stems")
        let old = try FilmMasterMedia.Plan(project:p,currentAudio:active,scratch:home,settings:.init())
        let new = try FilmMasterMedia.Plan(project:open.project,currentAudio:active,scratch:home,settings:.init())
        check(new.spec == old.spec && new.master.sources == old.master.sources,"replace 43 frames; duration and sources intact")
        var changed = 0
        for frame in 0..<192 {
            guard let a = old.master.index(at:frame), let b = new.master.index(at:frame),
                  let left = old.shots[a.source]?.picture, let right = new.shots[b.source]?.picture else {
                check(false,"overwrite missing real frame");return
            }
            let former = try StandaloneSVG.encode(left,time:left.frameClock.seconds(a.frame))
            let got = try StandaloneSVG.encode(right,time:right.frameClock.seconds(b.frame))
            if (56..<99).contains(frame) {
                let source = old.shots[1]!.picture
                let replacement = try StandaloneSVG.encode(source,time:source.frameClock.seconds(112+frame-56))
                check(b.source == 1 && b.frame == 112+frame-56 && got == replacement,"selected picture exact")
                if former != got { changed += 1 }
            } else {
                check(a.source == b.source && a.frame == b.frame && former == got,"overwrite changes no surrounding visual phase")
            }
        }
        func mix(_ s:FilmMasterMedia.Plan,_ tag:String) throws -> Data {
            var pcm = [Int:URL]()
            for id in s.audioSources {
                let bytes = try s.shots[id]?.sound.map { try Data(contentsOf:$0) } ?? Data()
                guard bytes.count > 44, String(decoding:bytes[36..<40],as:UTF8.self) == "data"
                else { throw FilmMaster.Problem.mix }
                let url = home.appendingPathComponent("\(tag)-\(id).s16")
                try bytes.dropFirst(44).write(to:url); pcm[id] = url
            }
            let url = home.appendingPathComponent("\(tag).wav")
            try FilmMasterMedia.mix(s,pcm:pcm,to:url)
            return try Data(contentsOf:url)
        }
        let a = try mix(old,"pre"), b = try mix(new,"overwritten")
        let lo = 44+old.spec.samples(56)*4, hi = 44+old.spec.samples(99)*4
        check(a.count == b.count && a.prefix(lo) == b.prefix(lo) && a.suffix(a.count-hi) == b.suffix(b.count-hi) &&
              a[lo..<hi] != b[lo..<hi],"overwrite retains byte-exact PCM outside selected region")
        let voice = new.cues.first { $0.begin == new.spec.samples(56) }
        check(voice?.source == 1 && voice?.offset == new.spec.samples(56) &&
              voice?.end == new.spec.samples(99),"overwrite sound phase independently matches source In")
        // A packet can advertise enough duration yet decode short. At
        // render/audition refuse the selected take, not silence-pad it.
        let sourceBegin = new.spec.samples(112), sourceStop = sourceBegin + new.spec.samples(99)-new.spec.samples(56)
        let target = home.appendingPathComponent("truncated-selected.s16")
        try Data(repeating:0,count:(sourceStop-sourceBegin-1)*4).write(to:target)
        let incomplete = FilmMasterMedia.PCMSpan(file:target,start:sourceBegin)
        let refused = home.appendingPathComponent("must-not-write.wav")
        let span = new.spec.samples(56)..<new.spec.samples(99)
        check((try? FilmMasterMedia.mixWindow(new,pcm:[1:incomplete],samples:span,to:refused)) == nil &&
              !FileManager.default.fileExists(atPath:refused.path),
              "real decoded span one sample short fails atomically rather than padding")
        vm.undo(); check(vm.project == p,"overwrite real undo")
        print("ARCHIVE master_overwrite: \(changed)/192 SVG frames changed, 149 unchanged, PCM outside same 43-frame span byte-exact.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func mohoExposureInChat(source:URL,scratch:URL) async throws {
        typealias Step = (String,[String:Any])
        let first = failures.count, initial = total
        let original = try MohoExchange.load(source).project
        guard let layer = StudioActions.exactLayer("hand 2",in:original), let i = original.layerIndex(layer.id),
              let sourceInk = layer.art?.shapes[5].ink, !sourceInk.stops.isEmpty else {
            check(false,"Kusi open pressure line is missing"); return
        }
        // Same exact Layer mutations behind the native InkStrokeControls.
        var manual = original
        try manual.layers[i].setInkKey(shape:5,time:0,end:0)
        try manual.layers[i].setInkKey(shape:5,time:1,start:0.15,end:0.6)
        try manual.layers[i].setInkKey(shape:5,time:2,start:0.35,end:1)
        check(manual.layers[i].art?.shapes[5].ink?.stops == sourceInk.stops,"Pressure unchanged")
        check(manual.layers[i].art?.shapes[6] == original.layers[i].art?.shapes[6],"Adjacent hand outline untouched")
        let command = "描边进度 hand 2 5 0到0；第1秒描边进度 hand 2 5 0.15到0.6；第2秒描边进度 hand 2 5 0.35到1"
        let goal = "用原有线条的显露功能给 hand 2 的形状5做两秒描边动画，不改宽度和压力。"
        let id = "ink_key"
        func read(_ t:Double) -> Step { ("inspect_ink",["target":"hand 2","shape":5,"time":t,"page":1]) }
        let actions = [
            #"{"preset":"ink_key","target":"hand 2","from":5,"start":0,"x":0,"y":0,"scaleX":1}"#,
            #"{"preset":"ink_key","target":"hand 2","from":5,"start":1,"x":0.15,"y":0.6,"scaleX":1}"#,
            #"{"preset":"ink_key","target":"hand 2","from":5,"start":2,"x":0.35,"y":1,"scaleX":1}"#
        ]
        let calls:[Step] = [("inspect_project",["kind":"scene","page":1]),
                            ("find_capabilities",["query":id,"page":1]),("describe_tool",["id":id,"page":1]),read(0)]
            + actions.map { ("apply_edit",["action_json":$0]) }
            + [read(0.5),read(1.5),("finish_task",["outcome":"complete","note":"已核对两处显露范围和压力"])]
        func window(_ reply:[String:Any],_ a:Double,_ b:Double) -> Bool {
            let start = reply["reveal_start"] as? Double ?? -1, end = reply["reveal_end"] as? Double ?? -1
            return reply["layer"] as? String == layer.id.uuidString && reply["shape"] as? Int == 5 &&
                   abs(start-a) < 1e-8 && abs(end-b) < 1e-8 && reply["width_scale"] as? Double == 1
        }
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = original; vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat(command)
                guard let cancelled = vm.pendingStudioReview else { check(false,"Kusi exposure command not staged"); continue }
                vm.finishStudioReview(cancelled,apply:false)
                check(vm.project == original && !vm.history.canUndo,"Exact chat cancellation")
                await vm.sendChat(command)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == original && !vm.history.canUndo,mode+" draft changes never commit early")
                },expectedGoal:goal,excluded:[".moho",original.mohoOrigin!.sha256],reviewScript:calls)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == 9 else {
                    check(false,mode+" missing exposure trace \(Agent33Transport.state?.errors ?? [])"); continue
                }
                let errors = trace.enumerated().compactMap { step,result in
                    (result["error"] as? String).map { "\(step): \($0)" }
                }
                check(trace.allSatisfy({ $0["ok"] as? Bool == true }),mode+" scoped tools: " + errors.joined(separator:"; "))
                check(trace[2]["pages"] as? Int == 1,mode+" one bounded standalone exposure contract")
                check(trace[4...6].allSatisfy({ $0["tool"] as? String == id }),mode+" exactly three native key edits")
                check(window(trace[3],0,1) && window(trace[7],0.075,0.3) && window(trace[8],0.25,0.8),
                      mode+" exact opening and two intermediate sampled windows")
                let rows = trace[3]["stops"] as? [[String:Any]] ?? []
                let expected = try JSONSerialization.data(withJSONObject:rows,options:.sortedKeys)
                let after = try JSONSerialization.data(withJSONObject:trace[8]["stops"] ?? [],options:.sortedKeys)
                check(!rows.isEmpty && expected == after,mode+" original pressure and pen preserved")
            }
            guard let review = vm.pendingStudioReview else { check(false,mode+" no exposure review"); continue }
            check(review.proposed == manual && vm.project == original &&
                  review.plan.actions.map(\.preset) == [id,id,id],mode+" one atomic receipt, exactly the native candidate")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == manual && vm.history.undoStack.count == 1 &&
                  vm.imported.isEmpty && vm.exportRequests.isEmpty && vm.lookupCount == 0,mode+" one approval, no model write")
            let pack = scratch.appendingPathComponent("Private-Moho-Exposure-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let reread = try ProjectPack.load(Data(contentsOf:pack)).0
            check(reread == manual,mode+" pack preserved original authored keys")
            let output = try MohoOverlay.preview(reread,original:source)
            check(output.receipt.changedValues == 6 &&
                  output.receipt.originalJSONBytes == output.receipt.preservedJSONBytes,mode+" original JSON bytes retained")
            try output.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-Exposure-\(mode).moho"))
            await vm.sendChat("撤销")
            check(vm.project == original && !vm.history.canUndo,mode+" one exact undo")
        }
        if failures.count == first { print("PASS Kusi exposure controller: \(total-initial) checks, native keys, local chat and three model wires") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func mohoVisibilityInChat(source:URL,scratch:URL) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let first = failures.count, beginning = total
        let original = try MohoExchange.load(source).project
        guard let layer = StudioActions.exactLayer("hand 2",in:original), layer.timelineBlock == nil else {
            check(false,"Kusi hand should have an ordinary visible setup"); return
        }
        var expected = original
        try LayerSequencer.apply(.hide,layer:layer.id,frame:24,in:&expected)
        try LayerSequencer.apply(.show,layer:layer.id,frame:36,in:&expected)
        let command = "时间块 hand 2 隐藏 24帧；时间块 hand 2 显示 36帧"
        let id = StudioTimeline.sequence.rawValue
        let hide:Step = ("apply_edit",["action_json":#"{"preset":"sequence_layer","target":"hand 2","from":24,"shape":"hide"}"#])
        let show:Step = ("apply_edit",["action_json":#"{"preset":"sequence_layer","target":"hand 2","from":36,"shape":"show"}"#])
        func read(_ t:Double) -> Step {
            ("inspect_track",["kind":"layer","target":"hand 2","channel":"visibility","time":t,"page":1])
        }
        let inspect:Step = ("inspect_project",["kind":"scene","page":1])
        let script:[Step] = [inspect,("find_capabilities",["query":id,"page":1]),("describe_tool",["id":id,"page":1]),
                            read(1),hide,read(0.99),show,read(1),show,read(1.5),
                            ("finish_task",["outcome":"complete","note":"核对两帧各自的原生显隐键"])]
        func matches(_ output:Object,_ t:Double,_ has:Bool,_ shown:Bool) -> Bool {
            output["ok"] as? Bool == true && output["channel"] as? String == "visibility" &&
                output["layer_id"] as? String == layer.id.uuidString && output["time"] as? Double == t &&
                output["has_key"] as? Bool == has && output["sample_shown"] as? Bool == shown &&
                output["saved_eye"] as? Bool == true
        }
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = original; vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat(command)
                guard let cancelled = vm.pendingStudioReview else { check(false,"Kusi visibility local review missing"); continue }
                vm.finishStudioReview(cancelled,apply:false)
                check(vm.project == original && !vm.history.canUndo,"Kusi visibility local cancellation")
                await vm.sendChat(command)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == original && !vm.history.canUndo,mode+" drafts only before approval")
                },expectedGoal:command,excluded:[".moho",original.mohoOrigin!.sha256],reviewScript:script)
                await vm.sendChat("预演：Agent："+command)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == script.count-1 else {
                    check(false,mode+" visibility trace missing \(Agent33Transport.state?.errors ?? [])"); continue
                }
                let errors = trace.enumerated().compactMap { n,row in (row["error"] as? String).map { "\(n):\($0)" } }
                check(trace[6]["ok"] as? Bool == false && trace.enumerated().allSatisfy { $0.offset == 6 || $0.element["ok"] as? Bool == true },
                      mode+" only wrong-time readback attempt blocked "+errors.joined(separator:"; "))
                check(matches(trace[3],1,false,true) && matches(trace[5],0.99,false,true),mode+" no exact key before its frame")
                check(matches(trace[7],1,true,false) && matches(trace[9],1.5,true,true),mode+" two exact held key reads")
                for (step,time) in [(4,1.0),(8,1.5)] {
                    let request = trace[step]["verify_with_inspect_track"] as? Object
                    check(trace[step]["tool"] as? String == id && request?["target"] as? String == "hand 2" &&
                          request?["kind"] as? String == "layer" && request?["channel"] as? String == "visibility" &&
                          request?["time"] as? Double == time,mode+" exact native verification receipt")
                }
            }
            guard let review = vm.pendingStudioReview else { check(false,mode+" visibility review missing"); continue }
            check(review.proposed == expected && vm.project == original && review.plan.actions.map(\.shape) == ["hide","show"],
                  mode+" both gates only, one atomic review")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1 && vm.lookupCount == 0 &&
                  vm.imported.isEmpty && vm.exportRequests.isEmpty,mode+" approval never authorizes model file writes")
            let pack = scratch.appendingPathComponent("Private-Moho-Visibility-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let decoded = try ProjectPack.load(Data(contentsOf:pack)).0
            check(decoded == expected,mode+" pack preserves held visibility")
            let output = try MohoOverlay.preview(decoded,original:source)
            check(output.receipt.changedValues == 4,mode+" only three raw arrays and activation")
            try output.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-Visibility-\(mode).moho"))
            await vm.sendChat("撤销")
            check(vm.project == original && !vm.history.canUndo,mode+" exact one-step undo")
        }
        if failures.count == first { print("PASS Kusi authored visibility keys: \(total-beginning) checks, native controller, exact local chat and three Agent mocks") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterRelocateProof() async throws -> Set<String> {
        typealias Step = (String,Agent33Transport.Object)
        let start = total, before = failures.count
        let id = StudioMasterRelocate.id, goal = StudioMasterRelocate.example
        let command = #"{"preset":"master_relocate","target":"master","from":31,"to":40,"x":60}"#
        let wire = try StudioBridge.scopedPlan("{\"actions\":["+command+"]}")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:home) }
        func fixture(_ rate:(Int,Int)) throws -> Project {
            var p = try editorialFixture()
            try p.setFrameRate(numerator:rate.0,denominator:rate.1)
            p.duration = p.frameClock.seconds(144)
            var q = p; q.name = "PRIVATE_RELOCATE_BANK"; q.backgroundHex = "#365692"
            let pack = home.appendingPathComponent("bank-\(rate.0)-\(rate.1).animuse-pack")
            try ProjectPack.save(q,audioURL:nil,to:pack)
            try FilmMasterMedia.add(Data(contentsOf:pack),to:&p)
            for (i,row) in [(3,12),(20,22),(48,20),(80,14)].enumerated() {
                try p.masterInsert(source:i == 3 ? 1 : 0,start:row.0,count:row.1,at:i,scene:"PRIVATE_RELOCATE_SCENE")
            }
            try p.masterReplacePicture(at:1,source:1,start:31)
            try p.masterSound(at:1,gain:0.5,lead:2,tail:0,fadeIn:2,fadeOut:3)
            try p.masterSound(at:2,gain:0.7,lead:1,tail:3,fadeIn:2,fadeOut:3)
            return p
        }
        let p = try fixture((24,1)), exact = try await builtin(goal,p)
        check(wire.actions == exact.actions && StudioActions.checkedModelPlan(wire,prompt:goal).actions == exact.actions,
              "relocate exact local and cloud contract")
        check(StudioDirectory.items.contains { $0.id == id && $0.group == .edit && $0.prompt == goal },"relocate discoverable")
        for bad in ["母片移段 40–31帧 到第60帧前","母片移段 31–40帧 到第61帧前","母片移段 31–40帧 到第60帧前；清空画布","母片删镜 镜2"] {
            check(StudioActions.checkedModelPlan(wire,prompt:bad).actions.isEmpty,"relocate bound to each requested frame")
        }
        for bad in [command.replacingOccurrences(of:",\"to\":40",with:""),
                    command.replacingOccurrences(of:"\"from\":31",with:"\"from\":true"),
                    command.replacingOccurrences(of:"\"to\":40",with:"\"to\":40.5")] {
            let decoded = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(decoded.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,"relocate malformed wire refused")
        }
        var expected:Project?
        for rate in [(24,1),(30_000,1001),(120,1)] {
            let base = rate == (24,1) ? p : try fixture(rate)
            let result = PreparedPlan.baked(exact, project: base, at: 0)
            guard let changed = result.editedProject, let a = base.filmMaster, let b = changed.filmMaster else {
                check(false,"relocation missing \(rate) proposal: \(result.failure ?? "")");continue
            }
            if rate == (24,1) { expected = changed }
            check(b.frames == 68 && a.sources == b.sources && b.cuts.map(\.count) == [12,19,13,6,3,7,8] &&
                  b.cuts[0] == a.cuts[0] && b.cuts[4].fadeOut == 3 &&
                  b.cuts[5].fadeIn == 2 && b.cuts[5].lead == 1,
                  "relocate retains internal J/fades as well as source pool and duration")
            for frame in 0..<b.frames {
                let prior = (31..<50).contains(frame) ? frame+10 : (50..<60).contains(frame) ? frame-19 : frame
                let old = a.index(at:prior), new = b.index(at:frame)
                check(old?.source == new?.source && old?.frame == new?.frame,"forward relocation source phase \(rate) \(frame)")
            }
            var backwards = base
            try backwards.masterRelocate(31..<41,before:6)
            check(backwards.filmMaster?.frames == 68,"backward relocation duration and in-shot insertion")
            for frame in 0..<68 {
                let prior = (6..<16).contains(frame) ? frame+25 : (16..<41).contains(frame) ? frame-10 : frame
                let old = a.index(at:prior), new = backwards.filmMaster?.index(at:frame)
                check(old?.source == new?.source && old?.frame == new?.frame,"backward relocation source phase \(rate) \(frame)")
            }
        }
        for (range,dest) in [(31..<41,31),(31..<41,41),(31..<41,35),(31..<41,12),(31..<41,69),
                             (32..<41,60),(31..<34,60),(34..<41,60),(20..<20,60)] {
            var bad = p
            check((try? bad.masterRelocate(range,before:dest)) == nil && bad == p,"atomic protected relocation \(range) at \(dest)")
        }
        for dest in [0,68] {
            var edge = p
            try edge.masterRelocate(31..<41,before:dest)
            check(edge.filmMaster?.frames == 68,"relocate allows original reel beginning/end")
        }
        // A physically clipped old reel edge must stay clipped; moving
        // another range ahead of it must not reveal its hidden handle.
        var head = p; try head.masterSound(at:0,gain:0.8,lead:2,tail:0,fadeIn:0,fadeOut:0)
        var tail = p; try tail.masterSound(at:3,gain:0.8,lead:0,tail:4,fadeIn:0,fadeOut:0)
        for (original,span,dest) in [(head,31..<41,0),(head,0..<10,60),(tail,31..<41,68),(tail,60..<68,0)] {
            var q = original
            check((try? q.masterRelocate(span,before:dest)) == nil && q == original,
                  "relocating a clipped original reel edge cannot expose a previously unheard handle")
        }
        let local = AppModel(); local.plannerKind = .cloud; local.project = p
        await local.sendChat("检查母片移段 31–40帧 到第60帧前")
        check(local.chatMessages.last?.text.contains("片长维持68帧") == true && local.lookupCount == 0,"relocate local numeric inspection")
        await local.sendChat(goal+"；导出MP4")
        check(local.pendingStudioReview == nil && local.project == p && local.lookupCount == 0,"relocate mixed goal cannot fall back")
        await local.sendChat(goal)
        guard let proposal = local.pendingStudioReview, let expected else {
            check(false,"relocate local preview missing: \(local.chatMessages.map(\.text))");return []
        }
        check(proposal.proposed == expected && proposal.masterRelocateRanges?.original == 31..<41 &&
              proposal.masterRelocateRanges?.destination == 50..<60 &&
              proposal.initialTime == p.frameClock.seconds(50) && local.project == p,"local correct relocate preview")
        await localLiteralReview(goal,p,proposal.proposed)
        local.finishStudioReview(proposal,apply:false)
        check(local.project == p && !local.history.canUndo,"relocate cancel")
        await local.sendChat(goal)
        if let stale = local.pendingStudioReview {
            local.mutate(label:"Later unrelated edit") { $0.name = "Changed later" }
            let changed = local.project; local.finishStudioReview(stale,apply:true)
            check(local.project == changed && local.lastStudioReceipt == nil,"relocate stale review refused")
        } else { check(false,"relocate stale review absent") }

        let inspect:Step = ("inspect_master_relocate",["first":31,"last":40,"landing":60])
        let another:Step = ("inspect_master_relocate",["first":31,"last":40,"landing":61])
        let edit:Step = ("apply_edit",["action_json":command])
        let wrong:Step = ("apply_edit",["action_json":command.replacingOccurrences(of:"\"x\":60",with:"\"x\":61")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"Verified both relocated source edges and duration"])
        let steps:[Step] = [("inspect_project",["kind":"scene","page":1]),
                           ("find_capabilities",["query":id,"page":1]),("describe_tool",["id":id,"page":1]),
                           another,edit,inspect,wrong,edit,another,finish,inspect,finish]
        var proven = Set<String>()
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(mode == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PRIVATE_RELOCATE_BANK","PRIVATE_RELOCATE_SCENE"],reviewScript:steps)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == steps.count-1 else {
                check(false,"relocate Agent \(mode) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [4,6,9],
                  "relocate Agent exact span before and after")
            func address(_ x:[Int]?) -> [Int] { Array((x ?? []).dropFirst()) }
            check(trace[5]["total_frames"] as? Int == 68 && trace[10]["total_frames"] as? Int == 68 &&
                  trace[5]["placed"] as? Int == 31 && trace[10]["placed"] as? Int == 50 &&
                  address(trace[5]["left"] as? [Int]) == address(trace[10]["left"] as? [Int]) &&
                  address(trace[5]["right"] as? [Int]) == address(trace[10]["right"] as? [Int]) &&
                  trace[5]["sound_left"] as? [Int] == [0,39] &&
                  trace[10]["sound_left"] as? [Int] == [0,39] &&
                  trace[5]["sound_right"] as? [Int] == [0,54] &&
                  trace[10]["sound_right"] as? [Int] == [0,54],
                  "Agent verified exact before/after picture phase, independent sound addresses and duration")
            check(vm.project == p && review.proposed == expected && vm.exportRequests.isEmpty,
                  "relocate exact native proposal, never implicit apply or export")
            vm.finishStudioReview(review,apply:true)
            let file = home.appendingPathComponent("relocate-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            check(try ProjectPack.load(Data(contentsOf:file)).0 == expected &&
                  vm.lastStudioReceipt?.tools == [id] && vm.history.undoStack.count == 1,"relocate readable single commit")
            if vm.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            vm.undo(); check(vm.project == p,"relocate one undo")
        }
        if let a = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"],
           let b = ProcessInfo.processInfo.environment["ANIMUSE_MASTER_ALT_PACK"] {
            try await masterRelocateFilm(URL(fileURLWithPath:a),candidate:URL(fileURLWithPath:b),home:home)
        }
        if failures.count == before { print("PASS master_relocate: \(total-start) checks; explicit Agent proof and native archive edit.") }
        return proven
    }

    @MainActor static func masterRelocateFilm(_ film:URL,candidate two:URL,home:URL) async throws {
        var p = try ProjectPack.stageAudio(Data(contentsOf:film),in:home).project
        guard let audio = p.audio, let count = p.frameClock.count(seconds:p.duration) else { check(false,"relocate real audio");return }
        let starts = p.markersList.map { Int(($0.time*p.frameRate).rounded()) }
        guard starts.count == 5, count == 192 else { check(false,"relocate real fixture");return }
        let cuts = starts + [count]
        try FilmMasterMedia.add(Data(contentsOf:two),to:&p)
        for i in starts.indices { try p.masterInsert(source:0,start:cuts[i],count:cuts[i+1]-cuts[i],at:i,scene:"Scene") }
        try p.masterReplacePicture(at:1,source:1,start:35)
        try p.masterReplaceSound(at:1,source:1,start:40,limit:try FilmMaster.soundCapacity(1,in:p))
        try p.masterSound(at:0,gain:0.6,lead:0,tail:4,fadeIn:2,fadeOut:4)
        try p.masterSound(at:1,gain:0.7,lead:4,tail:5,fadeIn:3,fadeOut:4)
        try p.masterSound(at:2,gain:0.8,lead:5,tail:3,fadeIn:4,fadeOut:3)
        let vm = AppModel(); vm.project = p
        await vm.sendChat("母片移段 56–98帧 到第168帧前")
        guard let review = vm.pendingStudioReview, review.masterRelocateRanges?.original == 56..<99,
              review.masterRelocateRanges?.destination == 125..<168 else {
            check(false,"relocate real preview: \(vm.chatMessages.map(\.text))");return
        }
        vm.finishStudioReview(review,apply:true)
        let active = home.appendingPathComponent(audio.fileName)
        let archive = home.appendingPathComponent("relocated-film.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:active,to:archive,sourceDirectory:home)
        let open = try ProjectPack.loadSources(Data(contentsOf:archive))
        check(open.project == vm.project && open.sources.count == 3,"relocate real archive and original dry stems")
        let old = try FilmMasterMedia.Plan(project:p,currentAudio:active,scratch:home,settings:.init())
        let new = try FilmMasterMedia.Plan(project:open.project,currentAudio:active,scratch:home,settings:.init())
        check(new.spec == old.spec && new.master.sources == old.master.sources,"relocate 43 frames; duration and sources intact")
        for frame in 0..<192 {
            let original = (56..<125).contains(frame) ? frame+43 : (125..<168).contains(frame) ? frame-69 : frame
            guard let a = old.master.index(at:original), let b = new.master.index(at:frame),
                  let left = old.shots[a.source]?.picture, let right = new.shots[b.source]?.picture else {
                check(false,"relocate missing real frame");return
            }
            let before = try StandaloneSVG.encode(left,time:left.frameClock.seconds(a.frame))
            let after = try StandaloneSVG.encode(right,time:right.frameClock.seconds(b.frame))
            check(a.source == b.source && a.frame == b.frame && before == after,"relocate maps real frame to byte-exact source phase")
        }
        func mix(_ s:FilmMasterMedia.Plan,_ tag:String) throws -> Data {
            var pcm = [Int:URL]()
            for id in s.audioSources {
                let bytes = try s.shots[id]?.sound.map { try Data(contentsOf:$0) } ?? Data()
                guard bytes.count > 44, String(decoding:bytes[36..<40],as:UTF8.self) == "data"
                else { throw FilmMaster.Problem.mix }
                let url = home.appendingPathComponent("\(tag)-\(id).s16")
                try bytes.dropFirst(44).write(to:url); pcm[id] = url
            }
            let url = home.appendingPathComponent("\(tag).wav")
            try FilmMasterMedia.mix(s,pcm:pcm,to:url)
            return try Data(contentsOf:url)
        }
        let a = try mix(old,"pre"), b = try mix(new,"relocated")
        func mark(_ frame:Int) -> Int { 44+old.spec.samples(frame)*4 }
        let expected = a[44..<mark(56)] + a[mark(99)..<mark(168)] + a[mark(56)..<mark(99)] + a[mark(168)...]
        check(a.count == b.count && b.dropFirst(44) == expected,"384,000 whole-film stereo frames match independently permuted PCM")
        vm.undo(); check(vm.project == p,"relocate real undo")
        print("ARCHIVE master_relocate: moved 43 frames 56–98 → 125–167; all 192 SVG and 384,000 stereo samples match original frames in new order.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterInsertSpanProof() async throws -> Set<String> {
        typealias Step = (String,Agent33Transport.Object)
        let start = total, before = failures.count
        let id = StudioMasterInsertSpan.id, goal = StudioMasterInsertSpan.example
        let command = #"{"preset":"master_insert_span","target":"master","from":31,"to":22,"x":1,"y":13}"#
        let wire = try StudioBridge.scopedPlan("{\"actions\":["+command+"]}")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:home) }
        func fixture(_ rate:(Int,Int)) throws -> Project {
            var p = try editorialFixture()
            try p.setFrameRate(numerator:rate.0,denominator:rate.1)
            p.duration = p.frameClock.seconds(144)
            var q = p; q.name = "PRIVATE_INSERT_BANK"; q.backgroundHex = "#365692"
            let pack = home.appendingPathComponent("bank-\(rate.0)-\(rate.1).animuse-pack")
            let voice = home.appendingPathComponent("fixture-\(rate.0)-\(rate.1).wav")
            let frames = Int((q.duration*48_000).rounded(.up))
            let samples = (0..<(frames*2)).map { Float(sin(2*Double.pi*384*Double($0/2)/48_000))*0.1 }
            try VoiceSamples.writeWAV(voice,samples:samples,sampleRate:48_000,channels:2)
            q.audio = .init(fileName:voice.lastPathComponent,displayName:"PRIVATE_INSERT_SOUND",duration:q.duration)
            try ProjectPack.save(q,audioURL:voice,to:pack)
            try FilmMasterMedia.add(Data(contentsOf:pack),to:&p)
            for (i,row) in [(3,12),(20,22),(48,20),(80,14)].enumerated() {
                try p.masterInsert(source:i == 3 ? 1 : 0,start:row.0,count:row.1,at:i,scene:"PRIVATE_INSERT_SCENE")
            }
            try p.masterReplacePicture(at:1,source:1,start:31)
            try p.masterSound(at:1,gain:0.5,lead:2,tail:0,fadeIn:2,fadeOut:3)
            try p.masterSound(at:2,gain:0.7,lead:1,tail:3,fadeIn:2,fadeOut:3)
            return p
        }
        let p = try fixture((24,1)), exact = try await builtin(goal,p)
        check(wire.actions == exact.actions && StudioActions.checkedModelPlan(wire,prompt:goal).actions == exact.actions,
              "insert exact local and cloud contract")
        check(StudioDirectory.items.contains { $0.id == id && $0.group == .edit && $0.prompt == goal },"insert discoverable")
        for bad in ["母片插入声画 第31帧前 源1 第22–13帧","母片插入声画 第31帧前 源1 第14–22帧",
                    "母片插入声画 第31帧前 源1 第13–22帧；清空画布","母片插镜 镜2 源1 入13 长10 场次 片段"] {
            check(StudioActions.checkedModelPlan(wire,prompt:bad).actions.isEmpty,"insert bound to master anchor and each source frame")
        }
        for bad in [command.replacingOccurrences(of:",\"to\":22",with:""),
                    command.replacingOccurrences(of:"\"from\":31",with:"\"from\":true"),
                    command.replacingOccurrences(of:"\"to\":22",with:"\"to\":22.5")] {
            let decoded = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(decoded.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,"insert malformed wire refused")
        }
        var expected:Project?
        for rate in [(24,1),(30_000,1001),(120,1)] {
            let base = rate == (24,1) ? p : try fixture(rate)
            let result = PreparedPlan.baked(exact, project: base, at: 0)
            guard let changed = result.editedProject, let a = base.filmMaster, let b = changed.filmMaster else {
                check(false,"insert missing \(rate) proposal: \(result.failure ?? "")");continue
            }
            if rate == (24,1) { expected = changed }
            let c = b.cuts[2]
            check(b.frames == 78 && a.sources == b.sources && b.cuts.map(\.count) == [12,19,10,3,20,14] &&
                  b.cuts[0] == a.cuts[0] && b.cuts[4] == a.cuts[2] && b.cuts[5] == a.cuts[3] &&
                  c.pictureSource == 1 && c.soundSource == 1 && c.pictureStart == 13 && c.soundStart == 13 &&
                  c.soundTake?.offset == 0 && c.soundTake?.limit == 144 &&
                  b.cuts[1].fadeOut == 0 && b.cuts[3].fadeOut == 3,"insert linked A/V, kept independent J/L and later cuts")
            for frame in 0..<b.frames {
                let got = b.index(at:frame)
                if (31..<41).contains(frame) {
                    check(got?.source == 1 && got?.frame == 13+frame-31,"insert synchronized A/V \(rate) \(frame)")
                } else {
                    let old = a.index(at:frame < 31 ? frame : frame-10)
                    check(old?.source == got?.source && old?.frame == got?.frame,"insert keeps all original picture phases")
                }
            }
        }
        for (anchor,source,span) in [(31,0,13..<23),(31,1,136..<146),(31,1,(-1)..<9),
                                     (31,2,13..<23),(69,1,13..<23),(12,1,13..<23),(32,1,13..<23),
                                     (34,1,13..<23),(31,1,20..<20)] {
            var q = p
            check((try? q.masterInsertSpan(before:anchor,source:source,range:span)) == nil && q == p,
                  "insert rejects missing/short source or unsafe splice without touching the master")
        }
        var forged = p
        forged.filmMaster?.sources[0] = FilmMaster.Source(name:"Fake",frames:144,hasAudio:true,pack:Data([1]))
        let untrusted = forged
        check((try? forged.masterInsertSpan(before:31,source:1,range:13..<23)) == nil &&
              forged == untrusted,"insert rejects forged staged sound metadata")
        for anchor in [0,68] {
            var edge = p
            try edge.masterInsertSpan(before:anchor,source:1,range:13..<14)
            check(edge.filmMaster?.frames == 69 && edge.filmMaster?.index(at:anchor)?.frame == 13,
                  "single-frame native insertion at a protected reel edge")
        }
        var head = p; try head.masterSound(at:0,gain:0.8,lead:2,tail:0,fadeIn:0,fadeOut:0)
        var tail = p; try tail.masterSound(at:3,gain:0.8,lead:0,tail:4,fadeIn:0,fadeOut:0)
        for (master,anchor) in [(head,0),(tail,68)] {
            var copy = master
            check((try? copy.masterInsertSpan(before:anchor,source:1,range:13..<23)) == nil && copy == master,
                  "insert cannot expose a previously clipped head or tail")
        }
        let local = AppModel(); local.plannerKind = .cloud; local.project = p
        await local.sendChat("检查母片插入 第31帧前 源1 第13–22帧")
        check(local.chatMessages.last?.text.contains("68 → 78帧") == true && local.lookupCount == 0,"insert local numeric inspection")
        await local.sendChat(goal+"；导出MP4")
        check(local.pendingStudioReview == nil && local.project == p && local.lookupCount == 0,"insert mixed goal cannot fall back")
        await local.sendChat(goal)
        guard let proposal = local.pendingStudioReview, let expected else {
            check(false,"insert local preview missing: \(local.chatMessages.map(\.text))");return []
        }
        check(proposal.proposed == expected && proposal.masterInsertedSpan == 31..<41 &&
              proposal.initialTime == p.frameClock.seconds(35) && local.project == p,"local correct insert preview")
        await localLiteralReview(goal,p,proposal.proposed)
        local.finishStudioReview(proposal,apply:false)
        check(local.project == p && !local.history.canUndo,"insert cancel")
        await local.sendChat(goal)
        if let stale = local.pendingStudioReview {
            local.mutate(label:"Later unrelated edit") { $0.name = "Changed later" }
            let changed = local.project; local.finishStudioReview(stale,apply:true)
            check(local.project == changed && local.lastStudioReceipt == nil,"insert stale review refused")
        } else { check(false,"insert stale review absent") }

        let inspect:Step = ("inspect_master_insert_span",["before":31,"source":1,"first":13,"last":22])
        let another:Step = ("inspect_master_insert_span",["before":31,"source":1,"first":14,"last":22])
        let edit:Step = ("apply_edit",["action_json":command])
        let wrong:Step = ("apply_edit",["action_json":command.replacingOccurrences(of:"\"y\":13",with:"\"y\":14")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"Verified exact inserted take and intact suffix"])
        let steps:[Step] = [("inspect_project",["kind":"scene","page":1]),
                           ("find_capabilities",["query":id,"page":1]),("describe_tool",["id":id,"page":1]),
                           another,edit,inspect,wrong,edit,another,finish,inspect,finish]
        var proven = Set<String>()
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(mode == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PRIVATE_INSERT_BANK","PRIVATE_INSERT_SCENE","PRIVATE_INSERT_SOUND"],reviewScript:steps)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == steps.count-1 else {
                check(false,"insert Agent \(mode) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [4,6,9],
                  "insert Agent exact span before and after")
            let row = trace[10]["selected"] as? Agent33Transport.Object
            func address(_ x:[Int]?) -> [Int] { Array((x ?? []).dropFirst()) }
            check(trace[5]["total_frames"] as? Int == 68 && trace[10]["total_frames"] as? Int == 78 &&
                  address(trace[5]["left"] as? [Int]) == address(trace[10]["left"] as? [Int]) &&
                  address(trace[5]["right"] as? [Int]) == address(trace[10]["right"] as? [Int]) &&
                  trace[5]["sound_right"] as? [Int] == [0,39] && trace[10]["sound_right"] as? [Int] == [0,39] &&
                  row?["first"] as? Int == 31 && row?["count"] as? Int == 10 &&
                  row?["picture_source"] as? Int == 1 && row?["picture_start"] as? Int == 13 &&
                  row?["sound_source"] as? Int == 1 && row?["sound_start"] as? Int == 13,
                  "insert Agent verified both new sources plus unchanged old source addresses")
            check(vm.project == p && review.proposed == expected && vm.exportRequests.isEmpty,
                  "insert exact native proposal, never implicit apply or export")
            vm.finishStudioReview(review,apply:true)
            let file = home.appendingPathComponent("insert-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            check(try ProjectPack.load(Data(contentsOf:file)).0 == expected &&
                  vm.lastStudioReceipt?.tools == [id] && vm.history.undoStack.count == 1,"insert readable single commit")
            if vm.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            vm.undo(); check(vm.project == p,"insert one undo")
        }
        if let a = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"],
           let b = ProcessInfo.processInfo.environment["ANIMUSE_MASTER_ALT_PACK"] {
            try await masterInsertSpanFilm(URL(fileURLWithPath:a),candidate:URL(fileURLWithPath:b),home:home)
        }
        if failures.count == before { print("PASS master_insert_span: \(total-start) checks; explicit Agent proof and native archive edit.") }
        return proven
    }

    @MainActor static func masterInsertSpanFilm(_ film:URL,candidate two:URL,home:URL) async throws {
        var p = try ProjectPack.stageAudio(Data(contentsOf:film),in:home).project
        guard let audio = p.audio, let count = p.frameClock.count(seconds:p.duration) else { check(false,"insert real audio");return }
        let starts = p.markersList.map { Int(($0.time*p.frameRate).rounded()) }
        guard starts.count == 5, count == 192 else { check(false,"insert real fixture");return }
        let cuts = starts + [count]
        try FilmMasterMedia.add(Data(contentsOf:two),to:&p)
        for i in starts.indices { try p.masterInsert(source:0,start:cuts[i],count:cuts[i+1]-cuts[i],at:i,scene:"Scene") }
        try p.masterReplacePicture(at:1,source:1,start:35)
        try p.masterReplaceSound(at:1,source:1,start:40,limit:try FilmMaster.soundCapacity(1,in:p))
        try p.masterSound(at:0,gain:0.6,lead:0,tail:4,fadeIn:2,fadeOut:4)
        try p.masterSound(at:1,gain:0.7,lead:4,tail:5,fadeIn:3,fadeOut:4)
        try p.masterSound(at:2,gain:0.8,lead:5,tail:3,fadeIn:4,fadeOut:3)
        let vm = AppModel(); vm.project = p
        await vm.sendChat("母片插入声画 第56帧前 源1 第112–154帧")
        guard let review = vm.pendingStudioReview, review.masterInsertedSpan == 56..<99 else {
            check(false,"insert real preview: \(vm.chatMessages.map(\.text))");return
        }
        vm.finishStudioReview(review,apply:true)
        let active = home.appendingPathComponent(audio.fileName)
        let archive = home.appendingPathComponent("inserted-film.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:active,to:archive,sourceDirectory:home)
        let open = try ProjectPack.loadSources(Data(contentsOf:archive))
        check(open.project == vm.project && open.sources.count == 3,"insert real archive and original dry stems")
        let old = try FilmMasterMedia.Plan(project:p,currentAudio:active,scratch:home,settings:.init())
        let new = try FilmMasterMedia.Plan(project:open.project,currentAudio:active,scratch:home,settings:.init())
        check(new.spec.frames == 235 && new.master.sources == old.master.sources,"insert 43 frames; all 192 old frames retained")
        for frame in 0..<235 {
            guard let b = new.master.index(at:frame), let right = new.shots[b.source]?.picture else {
                check(false,"insert missing real frame");return
            }
            let got = try StandaloneSVG.encode(right,time:right.frameClock.seconds(b.frame))
            if (56..<99).contains(frame) {
                let source = old.shots[1]!.picture
                let replacement = try StandaloneSVG.encode(source,time:source.frameClock.seconds(112+frame-56))
                check(b.source == 1 && b.frame == 112+frame-56 && got == replacement,"insert exact new picture")
            } else {
                guard let a = old.master.index(at:frame < 56 ? frame : frame-43),
                      let source = old.shots[a.source]?.picture else { check(false,"original frame missing");return }
                let before = try StandaloneSVG.encode(source,time:source.frameClock.seconds(a.frame))
                check(a.source == b.source && a.frame == b.frame && before == got,"insert preserves every earlier source frame")
            }
        }
        func mix(_ s:FilmMasterMedia.Plan,_ tag:String) throws -> Data {
            var pcm = [Int:URL]()
            for id in s.audioSources {
                let bytes = try s.shots[id]?.sound.map { try Data(contentsOf:$0) } ?? Data()
                guard bytes.count > 44, String(decoding:bytes[36..<40],as:UTF8.self) == "data"
                else { throw FilmMaster.Problem.mix }
                let url = home.appendingPathComponent("\(tag)-\(id).s16")
                try bytes.dropFirst(44).write(to:url); pcm[id] = url
            }
            let url = home.appendingPathComponent("\(tag).wav")
            try FilmMasterMedia.mix(s,pcm:pcm,to:url)
            return try Data(contentsOf:url)
        }
        let a = try mix(old,"pre"), b = try mix(new,"inserted")
        let lo = 44+old.spec.samples(56)*4
        let newSource = try Data(contentsOf:new.shots[1]!.sound!)
        let sourceA = 44+new.spec.samples(112)*4, sourceB = 44+new.spec.samples(155)*4
        let expected = a[44..<lo] + newSource[sourceA..<sourceB] + a[lo...]
        check(b.dropFirst(44) == expected,"470,000 mixed stereo frames match old prefix, inserted PCM, and full old suffix")
        let voice = new.cues.first { $0.begin == new.spec.samples(56) }
        check(voice?.source == 1 && voice?.offset == new.spec.samples(56) &&
              voice?.end == new.spec.samples(99),"insert sound phase independently matches source In")
        // A packet can advertise enough duration yet decode short. At
        // render/audition refuse the selected take, not silence-pad it.
        let sourceBegin = new.spec.samples(112), sourceStop = sourceBegin + new.spec.samples(99)-new.spec.samples(56)
        let target = home.appendingPathComponent("truncated-selected.s16")
        try Data(repeating:0,count:(sourceStop-sourceBegin-1)*4).write(to:target)
        let incomplete = FilmMasterMedia.PCMSpan(file:target,start:sourceBegin)
        let refused = home.appendingPathComponent("must-not-write.wav")
        let span = new.spec.samples(56)..<new.spec.samples(99)
        check((try? FilmMasterMedia.mixWindow(new,pcm:[1:incomplete],samples:span,to:refused)) == nil &&
              !FileManager.default.fileExists(atPath:refused.path),
              "real decoded span one sample short fails atomically rather than padding")
        vm.undo(); check(vm.project == p,"insert real undo")
        print("ARCHIVE master_insert_span: 192→235 SVG frames; old 192 retained plus 43 inserted, all 470,000 stereo sample frames exact versus the published source splice.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func mohoFillKeysInChat(source:URL,scratch:URL) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let failuresBefore = failures.count, checksBefore = total
        let original = try MohoExchange.load(source).project
        guard let layer = StudioActions.exactLayer("can6",in:original),
              let old = layer.art?.shapes.first else { check(false,"official can6 fixture missing"); return }
        var expected = original
        try VectorSolidFillEdit.applyKey(layer:layer.id,shape:0,frame:24,colorHex:"#2271AC80",in:&expected)
        try VectorSolidFillEdit.applyKey(layer:layer.id,shape:0,frame:48,colorHex:"#E3571900",in:&expected)
        let id = StudioPerformance.shapeFill.rawValue
        let goal = "调整填色键 can6 形状0 24帧 #2271AC80；调整填色键 can6 形状0 48帧 #E3571900"
        let first:Step = ("apply_edit",["action_json":##"{"preset":"shape_fill","target":"can6","shape":"key","from":0,"to":24,"color":"#2271AC80"}"##])
        let last:Step = ("apply_edit",["action_json":##"{"preset":"shape_fill","target":"can6","shape":"key","from":0,"to":48,"color":"#E3571900"}"##])
        func read(_ frame:Int,shape:Int = 0) -> Step { ("inspect_solid_fill",["target":"can6","shape":shape,"frame":frame]) }
        let finish:Step = ("finish_task",["outcome":"complete","note":"核对所选形状两个填色键"])
        let steps:[Step] = [("inspect_project",["kind":"scene","page":1]),("find_capabilities",["query":id,"page":1]),
                            ("describe_tool",["id":id,"page":1]),read(24),first,read(23),finish,
                            read(24),read(48),last,read(47),finish,read(48),finish]
        let exact = StudioPhrases.plan(goal)
        check(exact?.actions.count == 2 && exact?.actions[0].to == 24 && exact?.actions[1].color == "#E3571900","exact literal selected RGBA")
        check(StudioSuite.requiredNumbersByShape(id)?["key"] == ["from","to"],"filled key exact required fields")
        let direct = AppModel(); direct.project = original
        try direct.editVectorSolidFillKey(layer:layer.id,shape:0,frame:24,colorHex:"#2271AC80",
                                          epoch:direct.documentEpoch,revision:direct.revision)
        check(direct.project.layer(layer.id)?.art?.shapes[0].paintStyle?.keys.count == 2,"native sheet controller key")
        let stale = direct.project
        check((try? direct.editVectorSolidFillKey(layer:layer.id,shape:0,frame:48,colorHex:"#E3571900",
                                                 epoch:direct.documentEpoch,revision:direct.revision-1)) == nil &&
              direct.project == stale,"native stale swatch refused")
        direct.undo(); check(direct.project == original,"native sheet one undo")
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = original; vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat(goal)
                guard let review = vm.pendingStudioReview else { check(false,"local fill review missing: \(vm.chatMessages.map(\.text))");continue }
                vm.finishStudioReview(review,apply:false)
                check(vm.project == original && !vm.history.canUndo,"local fill cancellation")
                await vm.sendChat(goal)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == original && !vm.history.canUndo,mode+" native draft only")
                },expectedGoal:goal,excluded:[".moho",original.mohoOrigin!.sha256],reviewScript:steps)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == steps.count-1 else {
                    check(false,mode+" fill trace \(trace.count)/\(steps.count-1) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))"); continue
                }
                let errors = trace.enumerated().compactMap { n,row in (row["error"] as? String).map { "\(n):\($0)" } }
                check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [6,11],
                      mode+" unfinished and wrong-frame completion blocked "+errors.joined(separator:"; "))
                for (edit,prior,after,frame,hex) in [(4,3,7,24,"#2271AC80"),(9,8,12,48,"#E3571900")] {
                    let receipt = trace[edit]["verify_with_inspect_solid_fill"] as? Object
                    check(receipt?["target"] as? String == "can6" && receipt?["shape"] as? Int == 0 &&
                          receipt?["frame"] as? Int == frame,mode+" exact fill write receipt")
                    check(trace[prior]["has_key"] as? Bool == false && trace[after]["has_key"] as? Bool == true &&
                          trace[after]["layer"] as? String == layer.id.uuidString && trace[after]["frame"] as? Int == frame &&
                          trace[after]["key_rgba"] as? String == hex && trace[after]["setup_rgba"] as? String == old.fillHex,
                          mode+" verifies actual editable local key, setup independent")
                }
            }
            guard let proposal = vm.pendingStudioReview else { check(false,mode+" no fill proposal"); continue }
            check(proposal.proposed == expected && vm.project == original && vm.lookupCount == 0 &&
                  proposal.initialTime == original.frameClock.seconds(24),
                  mode+" native proposal only, opens at the authored key")
            vm.finishStudioReview(proposal,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,
                  mode+" one atomic native edit, no model file write")
            let pack = scratch.appendingPathComponent("Private-Moho-FillKeys-"+mode+".animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let fromPack = try ProjectPack.load(Data(contentsOf:pack)).0
            check(fromPack == expected,mode+" identical reopened Animuse document")
            let native = try MohoOverlay.preview(fromPack,original:source)
            try native.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-FillKeys-"+mode+".moho"))
            check(native.receipt.changedValues == 4 && native.output.preview.project.layer(layer.id)?.art == expected.layer(layer.id)?.art,
                  mode+" source overlay and reread exact selected RGBA keys")
            vm.undo(); check(vm.project == original,mode+" whole literal undo")
        }
        if failures.count == failuresBefore { print("PASS selected animated solid RGBA: \(total-checksBefore) native, Chat and three provider mock checks") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterLiftProof() async throws -> Set<String> {
        typealias Step = (String,Agent33Transport.Object)
        let start = total, before = failures.count
        let id = StudioMasterLift.id, goal = StudioMasterLift.example
        let command = #"{"preset":"master_lift","target":"master","from":31,"to":40}"#
        let wire = try StudioBridge.scopedPlan("{\"actions\":["+command+"]}")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:home) }
        func fixture(_ rate:(Int,Int)) throws -> Project {
            var p = try editorialFixture()
            try p.setFrameRate(numerator:rate.0,denominator:rate.1)
            p.duration = p.frameClock.seconds(144)
            var q = p; q.name = "PRIVATE_LIFT_BANK"; q.backgroundHex = "#365692"
            let pack = home.appendingPathComponent("bank-\(rate.0)-\(rate.1).animuse-pack")
            try ProjectPack.save(q,audioURL:nil,to:pack)
            try FilmMasterMedia.add(Data(contentsOf:pack),to:&p)
            for (i,row) in [(3,12),(20,22),(48,20),(80,14)].enumerated() {
                try p.masterInsert(source:i == 3 ? 1 : 0,start:row.0,count:row.1,at:i,scene:"PRIVATE_LIFT_SCENE")
            }
            try p.masterReplacePicture(at:1,source:1,start:31)
            try p.masterSound(at:1,gain:0.5,lead:2,tail:0,fadeIn:2,fadeOut:3)
            try p.masterSound(at:2,gain:0.7,lead:1,tail:3,fadeIn:2,fadeOut:3)
            return p
        }
        let p = try fixture((24,1)), exact = try await builtin(goal,p)
        check(wire.actions == exact.actions && StudioActions.checkedModelPlan(wire,prompt:goal).actions == exact.actions,
              "lift exact local and cloud contract")
        check(StudioDirectory.items.contains { $0.id == id && $0.group == .edit && $0.prompt == goal },"lift discoverable")
        for bad in ["母片提取留黑 40–31帧","母片提取留黑 32–40帧","母片提取留黑 31–40帧；清空画布","母片删镜 镜2"] {
            check(StudioActions.checkedModelPlan(wire,prompt:bad).actions.isEmpty,"lift bound to each requested frame")
        }
        for bad in [command.replacingOccurrences(of:",\"to\":40",with:""),
                    command.replacingOccurrences(of:"\"from\":31",with:"\"from\":true"),
                    command.replacingOccurrences(of:"\"to\":40",with:"\"to\":40.5")] {
            let decoded = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(decoded.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,"lift malformed wire refused")
        }
        var expected:Project?
        for rate in [(24,1),(30_000,1001),(120,1)] {
            let base = rate == (24,1) ? p : try fixture(rate)
            let result = PreparedPlan.baked(exact, project: base, at: 0)
            guard let compact = result.editedProject, let a = base.filmMaster, let b = compact.filmMaster else {
                check(false,"lift missing \(rate) proposal: \(result.failure ?? "")");continue
            }
            if rate == (24,1) { expected = compact }
            let id = a.sources.count+1
            check(b.frames == 68 && b.sources.dropLast().elementsEqual(a.sources) &&
                  b.cuts.map(\.count) == [12,19,10,13,14] && b.cuts[0] == a.cuts[0] && b.cuts[4] == a.cuts[3] &&
                  StudioMasterLift.isBlank(b,range:31..<41,in:compact),"lift retains the full length, original source pool and other clips")
            check(try FilmMaster.liftGap(in:base) == FilmMaster.liftGap(in:base),"gap ZIP generation deterministic at this rational clock")
            let g = b.sources[id-1]
            let (black,voice) = try FilmMaster.unpack(g.pack,in:base)
            check(voice == nil && !black.transparentBackground && black.backgroundHex == "#000000" &&
                  black.layers.isEmpty && black.frameClock == base.frameClock,"ordinary empty black project pack")
            for frame in 0..<b.frames {
                let new = b.index(at:frame)
                if (31..<41).contains(frame) {
                    check(new?.source == id && new?.frame == frame-31,"lift holds black across selected span")
                } else {
                    let old = a.index(at:frame)
                    check(old?.source == new?.source && old?.frame == new?.frame,"lift changes no unselected phase")
                }
            }
        }
        for range in [40..<70,32..<41,31..<34,34..<41,20..<20,(-1)..<20] {
            var bad = p
            check((try? bad.masterLift(range)) == nil && bad == p,"lift atomic refusal \(range)")
        }
        guard var ready = expected else { return [] }
        let canonical = ready.filmMaster?.sources.last
        let sealed = ready
        check((try? FilmMasterMedia.add(p.filmMaster!.sources[0].pack,to:&ready,replacing:2)) == nil &&
              ready == sealed,"ordinary source relink cannot replace canonical generated black")
        check((try? ready.masterLift(31..<41)) == nil && ready == sealed,"identical gap is not another undo")
        try ready.masterLift(0..<3)
        check(ready.filmMaster?.sources.count == 2 && ready.filmMaster?.sources.last == canonical &&
              ready.filmMaster?.index(at:0)?.source == 2,"second gap reuses the same source")
        var all = p; try all.masterLift(0..<68)
        check(all.filmMaster?.frames == 68 && all.filmMaster?.cuts.count == 1 &&
              all.filmMaster?.cuts.first?.gain == 0,"whole-master lift has no ripple")
        var capped = p
        try capped.editFilmMaster { m in m.sources = Array(repeating:m.sources[0],count:FilmMaster.maxSources) }
        let capacity = capped
        check((try? capped.masterLift(31..<41)) == nil && capped == capacity,"new synthetic source never evicts authored bins")
        let local = AppModel(); local.plannerKind = .cloud; local.project = p
        await local.sendChat("检查母片留黑 31–40帧")
        check(local.chatMessages.last?.text.contains("仍为68帧") == true && local.lookupCount == 0,"lift local numeric inspection")
        await local.sendChat(goal+"；导出MP4")
        check(local.pendingStudioReview == nil && local.project == p && local.lookupCount == 0,"lift mixed goal cannot fall back")
        await local.sendChat(goal)
        guard let proposal = local.pendingStudioReview, let expected else {
            check(false,"lift local preview missing: \(local.chatMessages.map(\.text))");return []
        }
        check(proposal.proposed == expected && proposal.masterLiftRange == 31..<41 &&
              proposal.initialTime == p.frameClock.seconds(35) && local.project == p,"local correct lift preview")
        await localLiteralReview(goal,p,proposal.proposed)
        local.finishStudioReview(proposal,apply:false)
        check(local.project == p && !local.history.canUndo,"lift cancel")
        await local.sendChat(goal)
        if let stale = local.pendingStudioReview {
            local.mutate(label:"Later unrelated edit") { $0.name = "Changed later" }
            let changed = local.project; local.finishStudioReview(stale,apply:true)
            check(local.project == changed && local.lastStudioReceipt == nil,"lift stale review refused")
        } else { check(false,"lift stale review absent") }

        let inspect:Step = ("inspect_master_lift",["first":31,"last":40])
        let another:Step = ("inspect_master_lift",["first":30,"last":40])
        let edit:Step = ("apply_edit",["action_json":command])
        let wrong:Step = ("apply_edit",["action_json":command.replacingOccurrences(of:"\"to\":40",with:"\"to\":41")])
        let finish:Step = ("finish_task",["outcome":"complete","note":"Verified black/silent slot and unchanged duration"])
        let steps:[Step] = [("inspect_project",["kind":"scene","page":1]),
                           ("find_capabilities",["query":id,"page":1]),("describe_tool",["id":id,"page":1]),
                           another,edit,inspect,wrong,edit,another,finish,inspect,finish]
        var proven = Set<String>()
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(mode == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PRIVATE_LIFT_BANK","PRIVATE_LIFT_SCENE"],reviewScript:steps)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == steps.count-1 else {
                check(false,"lift Agent \(mode) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [4,6,9],
                  "lift Agent exact span before and after")
            func phase(_ x:[Int]?) -> [Int] { Array((x ?? []).dropFirst()) }
            check(trace[5]["total_frames"] as? Int == 68 && trace[10]["total_frames"] as? Int == 68 &&
                  trace[5]["black_silent"] as? Bool == false && trace[10]["black_silent"] as? Bool == true &&
                  phase(trace[5]["left"] as? [Int]) == phase(trace[10]["left"] as? [Int]) &&
                  phase(trace[5]["right"] as? [Int]) == phase(trace[10]["right"] as? [Int]) &&
                  trace[5]["sound_left"] as? [Int] == trace[10]["sound_left"] as? [Int] &&
                  trace[5]["sound_right"] as? [Int] == trace[10]["sound_right"] as? [Int],
                  "lift Agent confirms black silence, same length and both protected A/V boundary addresses")
            check(vm.project == p && review.proposed == expected && vm.exportRequests.isEmpty,
                  "lift exact native proposal, never implicit apply or export")
            vm.finishStudioReview(review,apply:true)
            let file = home.appendingPathComponent("lift-\(mode).animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:file)
            check(try ProjectPack.load(Data(contentsOf:file)).0 == expected &&
                  vm.lastStudioReceipt?.tools == [id] && vm.history.undoStack.count == 1,"lift readable single commit")
            if vm.lastStudioReceipt?.tools == [id] { proven.insert(id) }
            vm.undo(); check(vm.project == p,"lift one undo")
        }
        if let a = ProcessInfo.processInfo.environment["ANIMUSE_SHOT_PACK"],
           let b = ProcessInfo.processInfo.environment["ANIMUSE_MASTER_ALT_PACK"] {
            try await masterLiftFilm(URL(fileURLWithPath:a),candidate:URL(fileURLWithPath:b),home:home)
        }
        if failures.count == before { print("PASS master_lift: \(total-start) checks; explicit Agent proof and native archive edit.") }
        return proven
    }

    @MainActor static func masterPairedLiftProof() async throws {
        typealias Step = (String,Agent33Transport.Object)
        let checks = total, fails = failures.count
        let goal = "母片提取留黑 5–8帧、31–40帧"
        let command = #"{"preset":"master_lift","target":"master","shape":"two","from":5,"to":8,"x":31,"y":40}"#
        let wrongJSON = command.replacingOccurrences(of:"\"x\":31",with:"\"x\":30")
        let spans = [5..<9,31..<41]
        var p = try editorialFixture()
        try p.setFrameRate(numerator:24_000,denominator:1001)
        p.duration = p.frameClock.seconds(100)
        for (i,row) in [(3,14),(28,27),(62,27)].enumerated() {
            try p.masterInsert(source:0,start:row.0,count:row.1,at:i,scene:"PAIR_PRIVATE_SCENE")
        }
        var expected = p; try expected.masterLift(spans)
        let wire = try StudioBridge.scopedPlan("{\"actions\":["+command+"]}")
        let builtin = try await builtin(goal,p)
        check(wire.actions == builtin.actions && StudioMasterLift.ranges(wire.actions[0]) == spans &&
              StudioActions.checkedModelPlan(wire,prompt:goal).actions == wire.actions,"pair exact wire contract")
        for bad in [command.replacingOccurrences(of:",\"x\":31",with:""),
                    command.replacingOccurrences(of:"\"y\":40",with:"\"y\":true"),
                    command.replacingOccurrences(of:"\"x\":31",with:"\"x\":8") ] {
            let decoded = try? StudioBridge.scopedPlan("{\"actions\":["+bad+"]}")
            check(decoded.map { StudioActions.checkedModelPlan($0,prompt:goal).actions.isEmpty } ?? true,
                  "pair does not silently default a bound")
        }
        for phrase in ["母片提取留黑 31–40帧、5–8帧","母片提取留黑 5–8帧、9–12帧",goal+"、62–64帧",goal+"；清空画布"] {
            check(StudioMasterLift.command(phrase) == nil,"pair refuses reordered/adjacent/mixed goals")
        }
        let local = AppModel(); local.project = p; local.plannerKind = .cloud
        await local.sendChat("检查母片留黑 5–8帧、31–40帧")
        check(local.chatMessages.last?.text.contains("原第5–8帧、第31–40帧将留黑静音") == true &&
              local.lookupCount == 0 && local.project == p,"pair native inspection without model or edits")
        await local.sendChat(goal)
        if let review = local.pendingStudioReview {
            check(review.masterLiftRanges == spans && review.proposed == expected && local.project == p,"pair one native review")
            local.finishStudioReview(review,apply:false)
        } else { check(false,"pair local review absent: \(local.chatMessages.map(\.text))") }
        await localLiteralReview(goal,p,expected)
        check(!local.history.canUndo && local.project == p,"pair cancellation makes no edit")
        let a:Step = ("inspect_master_lift_pair",["first":5,"last":8,"second_first":31,"second_last":40])
        let b:Step = ("inspect_master_lift_pair",["first":5,"last":8,"second_first":30,"second_last":40])
        let one:Step = ("inspect_master_lift",["first":5,"last":8])
        let edit:Step = ("apply_edit",["action_json":command])
        let wrong:Step = ("apply_edit",["action_json":wrongJSON])
        let finish:Step = ("finish_task",["outcome":"complete","note":"Both gaps checked."])
        let id = StudioMasterLift.id
        let steps:[Step] = [("inspect_project",["kind":"scene","page":1]),
                            ("find_capabilities",["query":id,"page":1]),("describe_tool",["id":id,"page":1]),
                            one,b,edit,a,wrong,edit,one,finish,b,finish,a,finish]
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(mode == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PAIR_PRIVATE_SCENE"],reviewScript:steps)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard let review = vm.pendingStudioReview, trace.count == steps.count-1 else {
                check(false,"lift pair Agent \(mode) \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))");continue
            }
            check(trace.enumerated().filter{ $0.element["ok"] as? Bool == false }.map(\.offset) == [5,7,10,12],
                  "wrong pair/missing second cannot authorize or seal")
            let pre = trace[6], post = trace[13]
            let firstAfter = post["black_silent"] as? Bool
            let secondBefore = pre["second"] as? Agent33Transport.Object
            let secondAfter = post["second"] as? Agent33Transport.Object
            check(pre["total_frames"] as? Int == 68 && post["total_frames"] as? Int == 68 &&
                  firstAfter == true && secondAfter?["black_silent"] as? Bool == true &&
                  pre["black_silent"] as? Bool == false && secondBefore?["black_silent"] as? Bool == false,
                  "pair confirms both genuine gaps and unchanged length")
            for key in ["left","right","sound_left","sound_right"] {
                let first = pre[key] as? [Int] ?? [], final = post[key] as? [Int] ?? []
                let other = secondBefore?[key] as? [Int] ?? [], otherFinal = secondAfter?[key] as? [Int] ?? []
                let offset = key.hasPrefix("sound") ? 0 : 1
                check(first.dropFirst(offset).elementsEqual(final.dropFirst(offset)) &&
                      other.dropFirst(offset).elementsEqual(otherFinal.dropFirst(offset)),"pair protected witness \(key)")
            }
            check(vm.project == p && review.proposed == expected && review.masterLiftRanges == spans &&
                  vm.exportRequests.isEmpty,"pair single reviewed mutation, no export")
            vm.finishStudioReview(review,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(reopened == expected && vm.lastStudioReceipt?.tools == [id] && vm.history.undoStack.count == 1,
                  "pair one durable commit")
            vm.undo(); check(vm.project == p,"pair undo restored both")
        }
        if failures.count == fails { print("PASS master_lift_pair: \(total-checks) native and three intercepted Agent routes at 24000/1001.") }
    }

    @MainActor static func masterLiftFilm(_ film:URL,candidate two:URL,home:URL) async throws {
        var p = try ProjectPack.stageAudio(Data(contentsOf:film),in:home).project
        guard let audio = p.audio, let count = p.frameClock.count(seconds:p.duration) else { check(false,"lift real audio");return }
        let starts = p.markersList.map { Int(($0.time*p.frameRate).rounded()) }
        guard starts.count == 5, count == 192 else { check(false,"lift real fixture");return }
        let cuts = starts + [count]
        try FilmMasterMedia.add(Data(contentsOf:two),to:&p)
        for i in starts.indices { try p.masterInsert(source:0,start:cuts[i],count:cuts[i+1]-cuts[i],at:i,scene:"Scene") }
        try p.masterReplacePicture(at:1,source:1,start:35)
        try p.masterReplaceSound(at:1,source:1,start:40,limit:try FilmMaster.soundCapacity(1,in:p))
        try p.masterSound(at:0,gain:0.6,lead:0,tail:4,fadeIn:2,fadeOut:4)
        try p.masterSound(at:1,gain:0.7,lead:4,tail:5,fadeIn:3,fadeOut:4)
        try p.masterSound(at:2,gain:0.8,lead:5,tail:3,fadeIn:4,fadeOut:3)
        let vm = AppModel(); vm.project = p
        await vm.sendChat("母片提取留黑 56–98帧")
        guard let review = vm.pendingStudioReview, review.masterLiftRange == 56..<99 else {
            check(false,"lift real preview: \(vm.chatMessages.map(\.text))");return
        }
        vm.finishStudioReview(review,apply:true)
        let active = home.appendingPathComponent(audio.fileName)
        let archive = home.appendingPathComponent("lifted-film.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:active,to:archive,sourceDirectory:home)
        let open = try ProjectPack.loadSources(Data(contentsOf:archive))
        check(open.project == vm.project && open.sources.count == 3,"lift real archive and original dry stems")
        let old = try FilmMasterMedia.Plan(project:p,currentAudio:active,scratch:home,settings:.init())
        let new = try FilmMasterMedia.Plan(project:open.project,currentAudio:active,scratch:home,settings:.init())
        check(new.spec == old.spec && new.master.sources.dropLast().elementsEqual(old.master.sources) &&
              StudioMasterLift.isBlank(new.master,range:56..<99,in:open.project),"lift fills a same-length gap; original source packs retained")
        for frame in 0..<192 {
            guard let a = old.master.index(at:frame), let b = new.master.index(at:frame),
                  let left = old.shots[a.source]?.picture, let right = new.shots[b.source]?.picture else {
                check(false,"lift missing real frame");return
            }
            let got = try StandaloneSVG.encode(right,time:right.frameClock.seconds(b.frame))
            if (56..<99).contains(frame) {
                let text = String(decoding:got,as:UTF8.self)
                check(b.source == 2 && b.frame == frame-56 && text.contains("#000000") &&
                      right.layers.isEmpty && !right.transparentBackground,"lift outputs exact black")
            } else {
                let expected = try StandaloneSVG.encode(left,time:left.frameClock.seconds(a.frame))
                check(a.source == b.source && a.frame == b.frame && expected == got,"lift retains original outside pictures")
            }
        }
        func mix(_ s:FilmMasterMedia.Plan,_ tag:String) throws -> Data {
            var pcm = [Int:URL]()
            for id in s.audioSources {
                let bytes = try s.shots[id]?.sound.map { try Data(contentsOf:$0) } ?? Data()
                guard bytes.count > 44, String(decoding:bytes[36..<40],as:UTF8.self) == "data"
                else { throw FilmMaster.Problem.mix }
                let url = home.appendingPathComponent("\(tag)-\(id).s16")
                try bytes.dropFirst(44).write(to:url); pcm[id] = url
            }
            let url = home.appendingPathComponent("\(tag).wav")
            try FilmMasterMedia.mix(s,pcm:pcm,to:url)
            return try Data(contentsOf:url)
        }
        let a = try mix(old,"pre"), b = try mix(new,"lifted")
        let lo = 44+old.spec.samples(56)*4, hi = 44+old.spec.samples(99)*4
        check(a.count == b.count && a.prefix(lo) == b.prefix(lo) && a.suffix(a.count-hi) == b.suffix(b.count-hi) &&
              b[lo..<hi].allSatisfy { $0 == 0 } && !a[lo..<hi].allSatisfy { $0 == 0 },
              "lift silences exactly 86,000 stereo sample frames, every outside sample unchanged")
        vm.undo(); check(vm.project == p,"lift real undo")
        print("ARCHIVE master_lift: 192 SVG frames maintained, 43 exact black, 149 unchanged; 86,000 frames silent and 298,000 untouched.")
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func mohoInkEdgeInChat(source:URL,scratch:URL) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let start = total, before = failures.count
        let p = try MohoExchange.load(source).project
        guard let i = p.layers.firstIndex(where:{ $0.name == "nose" }),
              p.layers[i].art?.shapes[0].ink?.hiddenEdges == [3,4] else {
            check(false,"the real Moho nose has two hidden cubic edges"); return
        }
        let nose = p.layers[i]
        var expected = p; try expected.layers[i].setInkEdge(shape:0,command:3,hidden:false)
        let goal = "显示线段 nose 0:3", id = "ink_edge"
        let literal = StudioPhrases.plan(goal)
        check(literal?.actions.first?.target == "nose" && literal?.actions.first?.to == 3,"exact shape and segment")
        check(StudioPhrases.plan("显示线段 arm 2 0:3")?.actions.first?.target == "arm 2","original layer names may have spaces")
        check(StudioToolScope.contracts[id]?.utf8.count ?? 999 <= 620,"dedicated Agent scope stays in one contract page")
        let edit:Step = ("apply_edit",["action_json":#"{"preset":"ink_edge","target":"nose","from":0,"to":3,"hint":"show"}"#])
        func read(_ time:Double) -> Step { ("inspect_ink",["target":"nose","shape":0,"page":1,"time":time]) }
        let finish:Step = ("finish_task",["outcome":"complete","note":"核对所选描边，其余线段和填色不变"])
        let script:[Step] = [("inspect_project",["kind":"scene","page":1]),("find_capabilities",["query":id,"page":1]),
                             ("describe_tool",["id":id,"page":1]),read(0.5),edit,read(0),edit,read(0.5),finish,read(0),finish]
        func hidden(_ receipt:Object,_ command:Int) -> Bool? {
            (receipt["stops"] as? [Object])?.first(where:{ $0["command"] as? Int == command })?["hidden_edge"] as? Bool
        }
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat(goal)
                guard let cancel = vm.pendingStudioReview else { check(false,"Kusi local ink edge review");continue }
                vm.finishStudioReview(cancel,apply:false)
                check(vm.project == p && !vm.history.canUndo,"cancelled review remains untouched")
                await vm.sendChat(goal)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == p && !vm.history.canUndo,mode+" no changes during private staged editing")
                },expectedGoal:goal,excluded:[".moho",p.mohoOrigin!.sha256],reviewScript:script)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == script.count-1 else {
                    check(false,mode+" ink-edge trace \(trace.count)/\(script.count-1): \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))")
                    continue
                }
                let errors = trace.enumerated().compactMap { n,row in (row["error"] as? String).map { "\(n):\($0)" } }
                check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [4,8],
                      mode+" requires scoped before/after, "+errors.joined(separator:"; "))
                let witness = trace[6]["verify_with_inspect_ink"] as? Object
                check(witness?["target"] as? String == "nose" && witness?["shape"] as? Int == 0 &&
                      witness?["page"] as? Int == 1 && witness?["time"] as? Double == 0,mode+" precise verification inputs")
                check(trace[5]["layer"] as? String == nose.id.uuidString && trace[9]["layer"] as? String == nose.id.uuidString &&
                      hidden(trace[5],3) == true && hidden(trace[9],3) == false && hidden(trace[5],4) == true &&
                      hidden(trace[9],4) == true,mode+" actual authored source segments show only command 3")
            }
            guard let review = vm.pendingStudioReview else { check(false,mode+" no ink edge review");continue }
            check(review.proposed == expected && vm.project == p && vm.lookupCount == 0,mode+" exact native proposal only")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,
                  mode+" one approval and single undo, no implicit disk writes")
            let pack = scratch.appendingPathComponent("Private-Moho-Edge-"+mode+".animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let saved = try ProjectPack.load(Data(contentsOf:pack)).0
            check(saved == expected,mode+" exact Animuse archive reopening")
            let native = try MohoOverlay.preview(saved,original:source)
            try native.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-Edge-"+mode+".moho"))
            check(native.receipt.changedValues == 1 && native.output.preview.project.layers[i].art == expected.layers[i].art,
                  mode+" only one Moho source Boolean")
            vm.undo(); check(vm.project == p,mode+" exact editor undo")
        }
        if failures.count == before { print("PASS official Kusi stroke edge selected control: \(total-start) exact Chat and three provider Agent checks") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func masterRecoveryReadProof() async throws {
        let start = total, before = failures.count
        var p = try editorialFixture()
        try p.setFrameRate(numerator:30_000,denominator:1001)
        p.duration = p.frameClock.seconds(144)
        p.audio = AudioTrack(fileName:"NeverSendRecovery.wav",displayName:"PRIVATE_RECOVERY_VOICE",duration:p.duration)
        let values = [9,8,10,12,7,11]
        for (i,count) in values.enumerated() {
            try p.masterInsert(source:0,start:3+i*14,count:count,at:i,scene:"PRIVATE_RECOVERY_SCENE")
        }
        try p.masterSound(at:0,gain:0.7,lead:3,tail:4,fadeIn:2,fadeOut:2)
        try p.masterSound(at:5,gain:0.4,lead:2,tail:2,fadeIn:2,fadeOut:2)
        let ranges = try MasterCutRecovery.ranges(values,through:57)
        check(ranges == [0..<9,9..<17,17..<27,27..<39,39..<46,46..<57],"explicit irregular cut ranges")
        for pair in [([9,0],9),([9,-1],8),([9,11],19),([9,11],21),([],1)] {
            check((try? MasterCutRecovery.ranges(pair.0,through:pair.1)) == nil,"reject incomplete/unordered master cut partitions")
        }
        let local = AppModel(); local.project = p; local.plannerKind = .cloud
        await local.sendChat("检查母片恢复")
        check(local.chatMessages.last?.text.contains("6镜检查恢复 · 57帧 · 30000/1001 fps · 48 kHz 对应91291样本/声道") == true &&
              local.chatMessages.last?.text.contains("尚未检查本机缓存，也没有开始渲染") == true &&
              local.project == p && local.lookupCount == 0 && local.exportRequests.isEmpty,"local recovery plan does not launch output")
        var direct = AnimationAgent.Stage(project:p,goal:"核对母片恢复计划",at:0)
        let malformed = try StudioToolCall(id:"bad",name:"inspect_master_recovery",arguments:["page":1,"path":"/private"])
        let beyond = try StudioToolCall(id:"beyond",name:"inspect_master_recovery",arguments:["page":3])
        check(direct.read(malformed)["ok"] as? Bool == false && direct.read(beyond)["ok"] as? Bool == false,
              "Agent rejects private paths and out-of-range pages")
        typealias Step = (String,Agent33Transport.Object)
        let goal = "核对母片恢复计划，并打开母时间轴供我核对"
        let steps:[Step] = [("inspect_project",["kind":"scene","page":1]),
            ("inspect_master_recovery",["page":1]),("inspect_master_recovery",["page":2]),
            ("find_capabilities",["query":"panel.film_master","page":1]),
            ("request_native_review",["id":"panel.film_master"])]
        defer { Agent33Transport.state = nil }
        for mode in ["completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1"+(mode == "responses" ? "/responses" : "")
            vm.cloudModel = "fixture-agent-33"; vm.cloudAPIKey = Agent33Transport.key
            vm.animationAgentTestTransport = Agent33Transport.self
            Agent33Transport.state = .init(expectedGoal:goal,excluded:["PRIVATE_RECOVERY_SCENE","PRIVATE_RECOVERY_VOICE","NeverSendRecovery.wav"],reviewScript:steps)
            await vm.sendChat("Agent："+goal)
            let trace = Agent33Transport.state?.results ?? []
            guard trace.count == 4, Agent33Transport.state?.errors.isEmpty == true else {
                check(false,"recovery provider \(mode) \(Agent33Transport.state?.errors ?? [])");continue
            }
            let rows = trace[2]["rows"] as? [[String:Int]]
            check(trace[1]["cuts"] as? Int == 6 && trace[1]["total_frames"] as? Int == 57 &&
                  trace[1]["cache_checked"] as? Bool == false && trace[1]["render_started"] as? Bool == false &&
                  rows?.first == ["cut":6,"first":46,"until":57,"span":11],"Agent reports staged ranges without promising recovered output")
            let samples = trace[2]["sample_ranges"] as? [[String:Int]]
            let cues = trace[2]["declared_audio_cues"] as? [[String:Int]]
            check(trace[2]["fps_numerator"] as? Int == 30000 && trace[2]["fps_denominator"] as? Int == 1001 &&
                  trace[2]["sample_rate"] as? Int == 48000 && trace[2]["total_samples"] as? Int == 91291 &&
                  samples?.first == ["cut":6,"first_sample":73674,"until_sample":91291] &&
                  cues?.first == ["cut":6,"source":0,"first_sample":70470,"until_sample":91291,"source_first_sample":113713] &&
                  trace[2]["audio_checked"] as? Bool == false,
                  "rational clock, clipped cross-cut sample extent and precise signed source translation")
            let panelSelected:Bool
            if case .tool(.master)? = vm.pendingStudioHandoff?.kind { panelSelected = true }
            else { panelSelected = false }
            check(vm.project == p && vm.exportRequests.isEmpty && vm.pendingStudioReview == nil &&
                  panelSelected,"Agent only stages native review, no file write")
        }
        if failures.count == before { print("PASS master_recovery: \(total-start) checks; local and three provider readback routes.") }
    }

    @MainActor static func lateSource439() async throws {
        let begin = total, failed = failures.count
        var p = Project(name:"长片动作源")
        p.duration = 720; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 180
        var arm = Bone(name:"左臂",head:Vec2(40,80),length:48)
        arm.anim.rotation.setKey(time:0,value:0,easing:.linear)
        arm.anim.rotation.setKey(time:1,value:40,easing:.linear)
        arm.anim.x.setKey(time:0,value:0,easing:.linear)
        arm.anim.x.setKey(time:1,value:10,easing:.linear)
        p.bones = [arm,Bone(name:"右臂",head:Vec2(210,80),length:48)]
        let clip = try ActionLibrary.capture(p,name:"摇摆",from:0,to:1)
        try p.storeAction(clip)
        try p.storeAction(ActionLibrary.capture(p,name:"备用",from:0,to:1))
        try p.linkAction(clipID:clip.id,name:"早段",start:3,duration:1)
        try p.linkAction(clipID:clip.id,name:"晚段",start:601,duration:1)
        try ActionLibrary.copyKeys(clip,to:&p,at:612)
        try ProjectFile.validate(p)
        let keyGoal = "动作源键 摇摆 骨骼 左臂 旋转 1秒 设为 80"
        let trackGoal = "动作源轨 摇摆 骨骼 左臂 X 静音"
        let goal = keyGoal + "；" + trackGoal
        guard let batch = StudioPhrases.plan(goal), batch.actions.count == 2,
              let old = clip.bones[arm.id]?.rotation.keys.last else { check(false,"late source setup"); return }
        let native = AppModel(); native.project = p; native.scrub(to:601)
        var key = old; key.value = 80
        try native.applyActionPlacement(.sourceKey(clip:clip.id,row:.bone(arm.id,.rotation),key:key))
        let changedKey = native.project
        try native.applyActionPlacement(.editTrack(clip:clip.id,row:.bone(arm.id,.x),edit:.mute(true)))
        let expected = native.project
        check(expected.duration == 720 && expected.bones == p.bones && expected.actionInstanceList == p.actionInstanceList &&
              expected.actionList[1] == p.actionList[1],"only the named stored action changed")
        for clock in [0.0,599.999,600,600.001,601,720] {
            let prepared = await PreparedPlan.prepareForEditor(batch,project:p,at:clock)
            let review = StudioReview(prepared,original:p,epoch:UUID(),revision:0,request:goal,at:clock,inChat:true,wasPlaying:false)
            check(review?.proposed == expected,"source edit independent of playhead at \(clock) \(prepared.report.items.map(\.status))")
        }
        for clock in [720.1,3600.1] {
            let prepared = PreparedPlan.baked(batch, project: p, at: clock)
            check(StudioReview(prepared,original:p,epoch:UUID(),revision:0,request:goal,at:clock,inChat:true,wasPlaying:false) == nil,
                  "playhead outside current reel is refused")
        }
        var invalid = batch
        invalid.actions[0].from = 1.1
        check(PreparedPlan.baked(invalid, project: p, at: 601).editedProject == nil,"out-of-source local time cannot spill onto the reel")
        for op in ["instance_action","retarget_action","save_action","link_action","refresh_action","apply_action","camera_move"] {
            check(!StudioRegistry.supportsLongReel(op),"late source exception cannot grant "+op)
        }
        var mixed = batch
        mixed.actions.append(try PlanParser.parse(#"[{"preset":"camera_move","duration":1,"moveX":20,"moveY":0,"size":1}]"#).actions[0])
        check(PreparedPlan.baked(mixed, project: p, at: 601).editedProject == nil,"late mixed motion cannot commit an edited prefix")
        var dirty = changedKey; dirty.duration += 1
        check(!StudioActionEdit.key.verifiedSourceChange(batch.actions[0],before:p,after:dirty),"source witness fails on timeline expansion")
        dirty = changedKey; dirty.actionInstances?[0].muted = true
        check(!StudioActionEdit.key.verifiedSourceChange(batch.actions[0],before:p,after:dirty),"source witness fails on collateral placement edits")
        for text in ["动作源键 摇摆 骨骼 左臂 旋转 0.5秒 插入 42","动作源键 摇摆 骨骼 左臂 旋转 1秒 移至 0.75秒",
                     "动作源键 摇摆 骨骼 左臂 旋转 1秒 删除","动作源轨 摇摆 骨骼 左臂 X 噪声 2 种子17"] {
            guard let action = StudioActionEdit.command(text), let op = StudioActionEdit(rawValue:action.preset) else {
                check(false,"parse "+text); continue
            }
            var q = p
            _ = op.apply(action,at:601,in:&q)
            check(q != p && op.verifiedSourceChange(action,before:p,after:q),text+" local native witness")
        }
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let scene:Step = ("inspect_project",["kind":"scene","page":1])
        func read(_ time:Double,_ channel:String = "rotation",_ name:String = "摇摆",_ owner:String = "左臂") -> Step {
            ("inspect_action_source",["clip":name,"kind":"bone","target":owner,"channel":channel,"time":time])
        }
        let set:Step = ("apply_edit",["action_json":#"{"preset":"source_key","target":"摇摆","side":"bone","text":"左臂","switchTo":"rotation","from":1,"shape":"set","value":80}"#])
        let mute:Step = ("apply_edit",["action_json":#"{"preset":"source_track","target":"摇摆","side":"bone","text":"左臂","switchTo":"x","shape":"mute"}"#])
        let other:Step = ("apply_edit",["action_json":#"{"preset":"source_key","target":"备用","side":"bone","text":"左臂","switchTo":"rotation","from":1,"shape":"set","value":80}"#])
        let finish:Step = ("finish_task",["outcome":"complete","note":"只更新动作内的两条轨"])
        let sequence:[Step] = [scene,("describe_tool",["id":"source_key","page":1]),("describe_tool",["id":"source_track","page":1]),
            read(1,"rotation","备用"),set,read(1),other,set,scene,read(0),read(1,"rotation","摇摆","右臂"),finish,
            read(1),finish,read(0,"x"),mute,scene,read(1,"x"),finish,read(0,"x"),finish]
        defer { Agent33Transport.state = nil }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:scratch) }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.scrub(to:601); vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat("预演："+goal)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == p && !vm.history.canUndo,mode+" source staging stays private")
                },expectedGoal:goal,reviewScript:sequence)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == sequence.count-1 else {
                    check(false,mode+" late source script \(trace.count): \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))"); continue
                }
                let rejected = trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset)
                check(rejected == [3,4,6,9,10,11,13,17,18],mode+" source rejects before/after wrong owner, time and partial: \(rejected)")
                check(trace[5]["key_value"] as? Double == 40 && trace[12]["key_value"] as? Double == 80 &&
                      trace[12]["uses"] as? Int == 2 && trace[5]["key_id"] as? String == old.id.uuidString &&
                      trace[12]["key_id"] as? String == old.id.uuidString && trace[12]["clip_id"] as? String == clip.id.uuidString,
                      mode+" source identity and exact local key values")
                let witness = trace[7]["verify_with_inspect_action_source"] as? Object
                check(witness?["clip"] as? String == "摇摆" && witness?["time"] as? Double == 1 &&
                      witness?["channel"] as? String == "rotation" && witness?["target"] as? String == "左臂",
                      mode+" exact clip-local readback address")
                check(trace[14]["muted"] as? Bool == false && trace[19]["muted"] as? Bool == true,
                      mode+" authored track mute, not placement")
            }
            guard let review = vm.pendingStudioReview, review.proposed == expected, vm.project == p, !vm.history.canUndo else {
                check(false,mode+" exact source review absent \(vm.chatMessages.map(\.text))"); continue
            }
            vm.finishStudioReview(review,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,mode+" one approved edit")
            let pack = scratch.appendingPathComponent(mode+".animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let saved = try ProjectPack.load(Data(contentsOf:pack)).0
            check(saved == expected,mode+" saved and reopened")
            for t in [3.5,601.5,612.5] {
                let pose = Pose(project:saved,time:t)
                check(nearly(pose.boneWorldAngle(arm)*Angle.rad2deg,t < 612 ? 40 : 20),mode+" both references changed, separate copy preserved at \(t)")
            }
            vm.undo(); check(vm.project == p,mode+" exact single undo")
        }
        if failures.count == failed { print("PASS action-source late playhead: \(total-begin) native, Chat, three Agent wires, private row readbacks, archive and copy checks") }
    }

    @MainActor static func latePlacement440() async throws {
        let begin = total, failed = failures.count
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        var p = Project(name:"长片引用状态")
        p.duration = 720; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 180
        var arm = Bone(name:"左臂",head:Vec2(50,60),length:52)
        arm.anim.rotation.setKey(time:0,value:0,easing:.linear)
        arm.anim.rotation.setKey(time:1,value:40,easing:.linear)
        arm.anim.rotation.setKey(time:2,value:10,easing:.linear)
        p.bones = [arm]
        let clip = try ActionLibrary.capture(p,name:"摇摆",from:0,to:1)
        var other = p
        other.bones[0].anim.rotation.setKey(time:0,value:-30,easing:.linear)
        other.bones[0].anim.rotation.setKey(time:1,value:-10,easing:.linear)
        let alternative = try ActionLibrary.capture(other,name:"潜行",from:0,to:1)
        try p.storeAction(clip); try p.storeAction(alternative)
        try p.linkAction(clipID:clip.id,name:"早段",start:3,duration:1)
        try p.linkAction(clipID:clip.id,name:"铺底",start:601,duration:3)
        let lateID = try p.linkAction(clipID:clip.id,name:"晚段",start:601.125,duration:1.5,weight:0.75,repeats:3)
        p.actionInstances?[2].cycle = .init(mode:.pingPong,rate:1.3,phase:0.44,reverse:true)
        p.actionInstances?[2].timing = .init(original:1.5,edited:1.5,
            clock:EditorialClock(steps:[.init(at:0.25,delta:0.125)]))
        let endID = try p.linkAction(clipID:alternative.id,name:"结尾",start:605,duration:2,weight:0.8)
        try p.setActionInstanceMuted(id:endID,muted:true)
        let dropID = try p.linkAction(clipID:clip.id,name:"第三次",start:610,duration:1)
        try ActionLibrary.copyKeys(clip,to:&p,at:612)
        try ProjectFile.validate(p)
        let late = p.actionInstanceList[2], end = p.actionInstanceList[3], drop = p.actionInstanceList[4]
        let keyGoal = "动作引用 晚段 暂停", endGoal = "动作引用 结尾 恢复", dropGoal = "动作引用 第三次 移除"
        let goal = [keyGoal,endGoal,dropGoal].joined(separator:"；")
        guard let batch = StudioPhrases.plan(goal), batch.actions.count == 3 else {
            check(false,"late placement setup"); return
        }
        let vm = AppModel(); vm.project = p; vm.scrub(to:601)
        try vm.applyActionPlacement(.mute(lateID))
        let paused = vm.project
        try vm.applyActionPlacement(.mute(endID))
        let resumed = vm.project
        try vm.applyActionPlacement(.remove(dropID))
        let expected = vm.project
        check(expected.duration == p.duration && expected.actionList == p.actionList && expected.bones == p.bones &&
              expected.actionInstanceList.map(\.id) == Array(p.actionInstanceList.dropLast()).map(\.id) &&
              expected.actionInstanceList[2].cycle == late.cycle && expected.actionInstanceList[2].timing == late.timing,
              "native late placement state leaves master, clip sources, relative order and cycle clocks unchanged")
        check(vm.history.undoStack.count == 3 && !vm.isPlaying && vm.currentTime == 601,
              "native exact mute/restore/remove are reversible, without transport changes")
        vm.undo(); check(vm.project == resumed,"native remove undo keeps every paused/resumed state")
        vm.undo(); check(vm.project == paused,"native resume undo keeps the loop clock")
        vm.undo(); check(vm.project == p,"native undo restores full reel")
        check(zip(batch.actions,[p,paused,resumed]).enumerated().allSatisfy { i,pair in
            StudioActionEdit.verifiedPlacementChange(pair.0,before:pair.1,after:[paused,resumed,expected][i])
        },"native data verification matches all three exact operations")
        var dirty = paused; dirty.actionInstances?[0].muted = true
        check(!StudioActionEdit.verifiedPlacementChange(batch.actions[0],before:p,after:dirty),
              "same-source sibling is not part of the edit")
        dirty = paused; dirty.actionInstances?[2].duration += 0.25
        check(!StudioActionEdit.verifiedPlacementChange(batch.actions[0],before:p,after:dirty),
              "placement clock and source identity cannot drift")
        dirty = expected; dirty.actions?.removeAll(where:{ $0.id == clip.id })
        check(!StudioActionEdit.verifiedPlacementChange(batch.actions[2],before:resumed,after:dirty),
              "removing the source is not removing its one placement")
        for clock in [0.0,599.999,600,600.001,601,720] {
            let prepared = await PreparedPlan.prepareForEditor(batch,project:p,at:clock)
            let review = StudioReview(prepared,original:p,epoch:UUID(),revision:0,request:goal,at:clock,inChat:true,wasPlaying:false)
            check(review?.proposed == expected && review?.initialTime == 610.5,
                  "fixed placement interval independent of playhead \(clock): \(prepared.report.items.map(\.status))")
        }
        for clock in [720.1,3600.1] {
            check(PreparedPlan.baked(batch, project: p, at: clock).editedProject == nil,"late placement gate refuses clock \(clock) beyond current reel")
        }
        for clause in ["动作引用 晚段 权重 0.2","动作引用 晚段 上移","动作引用 晚段 重复 2",
                       "动作引用 晚段 区间 610秒到611秒","动作引用 晚段 独立为 私用","动作引用 不存在 暂停",
                       "动作引用 结尾 暂停", "第2秒引用动作 摇摆 为 再来，持续1秒"] {
            guard let notAllowed = StudioPhrases.plan(clause), !notAllowed.actions.isEmpty else {
                check(false,"refusal fixture parses \(clause)"); continue
            }
            check(PreparedPlan.baked(notAllowed, project: p, at: 601).editedProject == nil,"late edit refuses \(clause)")
        }
        var beyond = p; beyond.actionInstances?[2].duration = 180
        check(PreparedPlan.baked(batch, project: beyond, at: 601).editedProject == nil,"already out-of-reel placement cannot be edited by this route")
        var mixed = batch
        mixed.actions.append(try PlanParser.parse(#"[{"preset":"camera_move","duration":1,"moveX":20,"moveY":0,"size":1}]"#).actions[0])
        check(PreparedPlan.baked(mixed, project: p, at: 601).editedProject == nil,"ordinary motion still can't commit late with a valid edit prefix")
        let scene:Step = ("inspect_project",["kind":"scene","page":1])
        func address(_ item:ActionInstance, source:UUID? = nil, stop:Double? = nil) -> String {
            "\(item.id.uuidString):\((source ?? item.clipID).uuidString):\(String(item.start.bitPattern,radix:16)):\(String((stop ?? item.end).bitPattern,radix:16))"
        }
        func read(_ target:String,_ address:String = "") -> Step {
            ("inspect_action_placement",["target":target,"address":address])
        }
        func write(_ name:String,_ mode:String) -> Step {
            ("apply_edit",["action_json":"{\"preset\":\"instance_action\",\"target\":\"\(name)\",\"shape\":\"\(mode)\"}"])
        }
        let mute = write("晚段","mute"), unmute = write("结尾","unmute"), remove = write("第三次","remove")
        let finish:Step = ("finish_task",["outcome":"complete","note":"按原地址核对三处动作引用"])
        let script:[Step] = [scene,("describe_tool",["id":"instance_action","page":1]),read("早段"),mute,
            read("晚段"),write("结尾","mute"),mute,read("晚段",address(late,source:alternative.id)),scene,
            read("结尾"),unmute,read("晚段",address(late)),read("结尾"),unmute,read("结尾",address(end)),finish,
            read("第三次"),remove,scene,read("第三次",address(drop,stop:drop.end.nextUp)),finish,read("第三次",address(drop)),finish]
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:scratch); Agent33Transport.state = nil }
        func angle(_ project:Project,_ time:Double) -> Double {
            Pose(project:project,time:time).boneWorldAngle(arm)*Angle.rad2deg
        }
        let changedTimes = [601.5,606.0,610.5]
        let unchangedTimes = [3.5,600.5,late.start.nextDown.nextDown,late.end.nextUp.nextUp,
                              604.5,608.0,drop.end.nextUp.nextUp,612.5,719.0]
        for mode in ["Chat","completions","messages","responses"] {
            let model = AppModel(); model.project = p; model.scrub(to:601); model.plannerKind = .cloud
            if mode == "Chat" {
                model.cloudAPIKey = Agent33Transport.key
                model.cloudBaseURL = "https://example.invalid/v1"
                model.lastPlanStart = 14; model.lastPlanEnd = 15
                await model.sendChat(goal)
                check(model.lookupCount == 0, "bare literal bypasses configured cloud model selection")
            } else {
                model.cloudProvider = mode == "messages" ? .anthropic : .openAI
                model.cloudAPIKey = Agent33Transport.key; model.cloudModel = "fixture-agent-33"
                model.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                model.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(model.project == p && !model.history.canUndo &&
                          model.pendingStudioReview == nil && model.exportRequests.isEmpty,mode+" late placement staging stays private")
                },expectedGoal:goal,reviewScript:script)
                await model.sendChat("Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == script.count-1 && Agent33Transport.state?.errors.isEmpty == true else {
                    check(false,mode+" late placement script \(trace.count): \(Agent33Transport.state?.errors ?? []) \(model.chatMessages.map(\.text))"); continue
                }
                let rejected = trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset)
                check(rejected == [2,3,5,7,9,10,15,19,20],mode+" rejects wrong source, target, boundary, missing witness and incomplete request: \(rejected)")
                for (before,writeIndex,after,item) in [(4,6,11,late),(12,13,14,end),(16,17,21,drop)] {
                    let prior = trace[before], found = trace[after]
                    let witness = trace[writeIndex]["verify_with_inspect_action_placement"] as? Object
                    check(prior["exists"] as? Bool == true && prior["after_edit"] as? Bool == false &&
                          found["after_edit"] as? Bool == true && witness?["target"] as? String == item.name &&
                          witness?["address"] as? String == address(item) && prior["address"] as? String == address(item) &&
                          found["address"] as? String == address(item) && found["placement_id"] as? String == item.id.uuidString &&
                          found["source_id"] as? String == item.clipID.uuidString && found["start"] as? Double == item.start &&
                          found["end"] as? Double == item.end && found["project_duration"] as? Double == 720,
                          mode+" identical source and chronological address for "+item.name)
                }
                check(trace[11]["muted"] as? Bool == true && trace[11]["cycle"] as? String == "pingPong" &&
                      trace[14]["muted"] as? Bool == false && trace[21]["exists"] as? Bool == false &&
                      trace[21]["source_uses"] as? Int == 3,
                      mode+" exact on/off state, loop unchanged, removed target with source and three other uses surviving")
            }
            guard let review = model.pendingStudioReview, review.proposed == expected,
                  model.project == p, !model.history.canUndo else {
                check(false,mode+" exact late placement review absent \(model.chatMessages.map(\.text))"); continue
            }
            check(review.at == 601 && review.initialTime == 610.5,
                  mode+" actual playhead, not old task time; removal previews its own placement")
            model.finishStudioReview(review,apply:true)
            check(model.project == expected && model.history.undoStack.count == 1 && model.exportRequests.isEmpty &&
                  !model.isPlaying,mode+" one approved edit and no playback side effect")
            let pack = scratch.appendingPathComponent(mode+".animuse-pack")
            try ProjectPack.save(model.project,audioURL:nil,to:pack)
            let saved = try ProjectPack.load(Data(contentsOf:pack)).0
            check(saved == expected,mode+" saved, reopened and compared as a complete project")
            for t in changedTimes {
                check(abs(angle(saved,t)-angle(p,t))>0.01,mode+" intended overlapped/held pose changes at \(t)")
            }
            for t in unchangedTimes {
                check(nearly(angle(saved,t),angle(p,t)),mode+" unchanged sibling, mainline, loop boundary or independent copy at \(t)")
            }
            let windows = [late,end,drop]
            let sampled = (0...336).map { 599.5+Double($0)/24 }
            let outside = sampled.filter { t in windows.allSatisfy { t.nextUp < $0.start || t > $0.end.nextUp } }
            check(outside.count > 200 && outside.allSatisfy { nearly(angle(saved,$0),angle(p,$0)) },
                  mode+" no animation change on any of \(outside.count) sampled frames outside edited intervals")
            model.undo(); check(model.project == p && model.currentTime == 601,mode+" exact one undo returns timing and state")
        }

        let stale = AppModel(); stale.project = p; stale.scrub(to:601)
        await stale.sendChat(dropGoal)
        if let review = stale.pendingStudioReview {
            stale.mutate(label:"修改名称") { $0.name = "改过名称" }; let newer = stale.project
            stale.finishStudioReview(review,apply:true)
            check(stale.project == newer && stale.history.undoStack.count == 1,"stale review cannot remove live placement")
        } else { check(false,"stale placement review fixture") }
        let blocked = AppModel(); blocked.project = p; blocked.scrub(to:601)
        blocked.plannerKind = .cloud; blocked.cloudAPIKey = Agent33Transport.key
        await blocked.sendChat(keyGoal+"；动作引用 结尾 权重 0.5")
        check(blocked.project == p && blocked.pendingStudioReview == nil && !blocked.history.canUndo && blocked.lookupCount == 0,
              "partially supported literal batch refuses without touching native canvas")
        let hijack = AppModel(); hijack.project = p; hijack.scrub(to:601)
        hijack.lastPlanStart = 14; hijack.plannerKind = .cloud; hijack.cloudAPIKey = Agent33Transport.key
        hijack.cloudBaseURL = "https://example.invalid/v1"
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LatePlacementPlanner440.self]
        let session = URLSession(configuration:config); defer { session.invalidateAndCancel() }
        hijack.taskTestPlanner = CloudPlanner(baseURL:hijack.cloudBaseURL,apiKey:hijack.cloudAPIKey,
                                             model:"fixture-planner-440",provider:.openAI,session:session)
        await hijack.sendChat("评估晚段的表演")
        check(hijack.lookupCount == 1 && hijack.project == p && hijack.pendingStudioReview == nil && !hijack.history.canUndo &&
              hijack.chatMessages.last?.text.contains("超过 600 秒") == true,
              "provider cannot widen the action family by addressing the old early chat block")
        if failures.count == failed {
            print("PASS action-placement late playhead: \(total-begin) native, Chat, three Agent wires, scoped clock, pose, approval and reopen checks")
        }
    }

    @MainActor static func updateLayerComp441() async throws {
        let beforeCount = total, previous = failures.count
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        var p = Project(name:"组合预设编辑")
        p.duration = 720; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 180
        // A hidden ancestor, a real selected drawing, and a hidden matte
        // distinguish authored "eyes" from evaluated per-frame visibility.
        var group = Layer(name:"Local-Only-Hidden-Parent",kind:.group,visible:false)
        var sw = Layer(name:"Local-Only-Switch",kind:.switchLayer,parentID:group.id)
        var side = Layer(name:"Local-Only-Side",kind:.vector,parentID:sw.id,visible:false)
        let front = Layer(name:"Local-Only-Front",kind:.vector,parentID:sw.id)
        let env = Layer(name:"Local-Only-Environment",kind:.vector)
        let mask = Layer(name:"Local-Only-Matte",kind:.vector,visible:false)
        let replaced = Layer(name:"Local-Only-Name-Reused",kind:.vector,visible:false)
        let fresh = Layer(name:replaced.name,kind:.vector,visible:false)
        var bone = Bone(name:"Local-Only-Bone",head:Vec2(30,70),length:44)
        bone.anim.rotation.setKey(time:0,value:5)
        bone.anim.rotation.setKey(time:1,value:25)
        group.childIDs = [sw.id]; sw.childIDs = [side.id,front.id]
        sw.anim.switchIndex.setKey(time:0,value:0); sw.anim.switchIndex.setKey(time:1,value:1)
        side.anim.opacity.setKey(time:0,value:0.75); side.anim.x.setKey(time:1,value:120)
        side.maskLayerID = mask.id
        p.layers = [group,sw,side,front,env,mask,replaced]; p.bones = [bone]
        p.camera.zoom.setKey(time:0.5,value:1.3)
        p.markers = [Marker(time:2,name:"Local-Only-Edit-Marker")]
        let name = "夜景 导出渲染", other = "白天"
        let wantedID = try p.addLayerComp(name:name), otherID = try p.addLayerComp(name:other)
        try p.applyLayerComp(id:otherID)
        p.layers[2].visible = true; p.layers[3].visible = false
        p.layers[6] = fresh
        try ProjectFile.validate(p)
        let literal = "更新图层组合 《"+name+"》 用当前显隐"
        let id = StudioLayerCompUpdate.id
        guard let a = StudioLayerCompUpdate.command(literal),
              let row = StudioLayerCompUpdate.Row(a,in:p) else { check(false,"comp update fixture"); return }
        check(row.changed == 2 && row.added == 1 && row.missing == 1 &&
              row.comp.visibility.values.filter{$0}.count == row.live.values.filter{$0}.count &&
              !row.matches && !Pose(project:p,time:0).isVisible(p.layers[2]),
              "fixture requires exact UUID flags, not equal counts, names or sampled visibility")

        let vm = AppModel(); vm.project = p; vm.scrub(to:2.25)
        try vm.editLayerComp(.update(wantedID))
        let expected = vm.project
        check(expected != p && expected.layerCompRestore == p.layerCompRestore &&
              expected.layerCompList[0].visibility == row.live &&
              expected.layerCompList[0].id == wantedID && expected.layerCompList[1] == p.layerCompList[1] &&
              expected.layerCompList[0].visibility[replaced.id] == nil &&
              expected.layerCompList[0].visibility[fresh.id] == false, "ordinary AppModel updates one preset and keeps original restore")
        check(vm.history.undoStack.count == 1 && vm.currentTime == 2.25,"native update has a single undo and stable playhead")
        try vm.editLayerComp(.update(wantedID))
        check(vm.history.undoStack.count == 1,"native repeated update preserves undo")
        vm.undo(); check(vm.project == p,"native undo restores original preset and stale membership")
        await localLiteralReview(literal,p,expected,at:601)
        check(StudioLayerCompUpdate.verifies(a,before:p,after:expected),"native full data witness")
        var dirty = expected
        try dirty.updateLayerComp(id:otherID)
        check(!StudioLayerCompUpdate.verifies(a,before:p,after:dirty),"extra preset overwrite is not verified")
        dirty = expected
        dirty.layerComps?[0].visibility[side.id] = false
        dirty.layerComps?[0].visibility[front.id] = true
        check(!StudioLayerCompUpdate.verifies(a,before:p,after:dirty),"wrong UUID values with same counts are not verified")
        dirty = expected
        try dirty.commitLayerComp()
        check(!StudioLayerCompUpdate.verifies(a,before:p,after:dirty),"cannot drop independent eye restore state")

        let directory = StudioDirectory.items.filter { $0.id == id }
        check(directory.count == 1 && directory.first?.group == .edit &&
              directory.first.flatMap({ StudioPhrases.plan($0.prompt) })?.actions.first?.preset == id &&
              StudioToolFinder.id("更新图层组合") == id && StudioToolScope.contracts[id] != nil,
              "advertised directory example roundtrips through registered executable id and contract")
        for old in [("保存图层组合 备查","comp_save"),("应用图层组合 白天","comp_apply"),("还原图层组合","comp_restore")] {
            check(StudioPhrases.plan(old.0)?.actions.first?.preset == old.1,"prior Layer Comp entry retained: "+old.1)
        }
        guard let plan = StudioPhrases.plan(literal) else { check(false,"literal plan missing"); return }
        for clock in [0.0,2.25,600.001,720] {
            let ready = await PreparedPlan.prepareForEditor(plan,project:p,at:clock)
            check(ready.editedProject == expected && ready.effects.isEmpty,
                  "a saved visibility dictionary edit is independent of the playhead \(clock)")
        }
        var mixed = plan
        mixed.actions += StudioPhrases.plan("应用图层组合 白天")?.actions ?? []
        check(PreparedPlan.baked(mixed, project: p, at: 0).editedProject == nil &&
              StudioActions.checkedModelPlan(plan,prompt:"分析已有图层组合").actions.isEmpty,
              "preset update is standalone and a model cannot infer overwrite from analysis")

        func read(_ target:String,_ uuid:String = "") -> Step {
            ("inspect_layer_comp_update",["target":target,"comp_id":uuid])
        }
        func edit(_ preset:String,_ target:String) -> Step {
            ("apply_edit",["action_json":"{\"preset\":\"\(preset)\",\"target\":\"\(target)\"}"])
        }
        let scene:Step = ("inspect_project",["kind":"scene","page":1])
        let finish:Step = ("finish_task",["outcome":"complete","note":"核对同一组合记录，未切换预览"])
        let write = edit(id,name)
        let script:[Step] = [scene,("describe_tool",["id":id,"page":1]),("describe_tool",["id":"comp_apply","page":1]),
            read(other),write,read(name),edit("comp_apply",name),edit(id,other),write,scene,
            finish,read(name,UUID().uuidString),read(name),read(name,wantedID.uuidString),finish]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:folder); Agent33Transport.state = nil }
        let excluded = [bone.name, p.markersList[0].name, replaced.id.uuidString, fresh.id.uuidString,
                        otherID.uuidString, env.id.uuidString] + p.layers.map(\.name)
        for mode in ["Chat","completions","messages","responses"] {
            let model = AppModel(); model.project = p; model.scrub(to:601); model.plannerKind = .cloud
            model.cloudProvider = mode == "messages" ? .anthropic : .openAI
            model.cloudAPIKey = Agent33Transport.key; model.cloudModel = "fixture-agent-33"
            model.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
            if mode == "Chat" {
                await model.sendChat(literal)
                check(model.lookupCount == 0 && model.conversationFilmRequests.isEmpty,
                      "bare preset update never forwards labels or starts film/cloud selection")
            } else {
                model.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(model.project == p && !model.history.canUndo && model.pendingStudioReview == nil &&
                          model.exportRequests.isEmpty,mode+" intermediate comp drafts remain private and unchanged")
                },expectedGoal:literal,excluded:excluded,reviewScript:script)
                // Checkpoint must still require human approval without "预演".
                await model.sendChat("Agent："+literal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == script.count-1 && Agent33Transport.state?.errors.isEmpty == true else {
                    check(false,mode+" comp receipts \(trace.count): \(Agent33Transport.state?.errors ?? []) \(model.chatMessages.map(\.text))"); continue
                }
                let wrong = trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset)
                check(wrong == [3,4,6,7,10,11,12],mode+" rejects missing witness, comp_apply, other target, vague or wrong readback \(wrong)")
                let receipt = trace[8]["verify_with_inspect_layer_comp_update"] as? Object
                check(trace[5]["comp_id"] as? String == wantedID.uuidString &&
                      receipt?["comp_id"] as? String == wantedID.uuidString && receipt?["target"] as? String == name &&
                      trace[13]["comp_id"] as? String == wantedID.uuidString && trace[5]["matches_current"] as? Bool == false &&
                      trace[13]["after_edit"] as? Bool == true && trace[13]["matches_current"] as? Bool == true &&
                      trace[5]["changed"] as? Int == 2 && trace[5]["added"] as? Int == 1 && trace[5]["missing"] as? Int == 1 &&
                      trace[13]["changed"] as? Int == 0 && trace[13]["added"] as? Int == 0 && trace[13]["missing"] as? Int == 0,
                      mode+" exact same UUID and current raw eyes verified, not PDF/rendered state")
            }
            guard let review = model.pendingStudioReview, review.proposed == expected,
                  model.project == p, !model.history.canUndo else {
                check(false,mode+" expected isolated comp update remained uncommitted: \(model.chatMessages.map(\.text))"); continue
            }
            model.finishStudioReview(review,apply:true)
            check(model.project == expected && model.history.undoStack.count == 1 && !model.isPlaying &&
                  model.currentTime == 601 && model.exportRequests.isEmpty,mode+" one quiet approved undoable update")
            let pack = folder.appendingPathComponent(mode+".animuse-pack")
            try ProjectPack.save(model.project,audioURL:nil,to:pack)
            let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
            check(reopened == expected && reopened.layerCompRestore == p.layerCompRestore,
                  mode+" complete project, eye restore and updated preset reopen")
            var readOnly = try reopened.layerCompSnapshot(id:wantedID)
            check(readOnly.layers == p.layers && readOnly.camera == p.camera && readOnly.bones == p.bones &&
                  readOnly.markers == p.markers,mode+" actual independent snapshot can be selected after reopening, leaving canvas alone")
            try readOnly.restoreLayerComp()
            var expectedRestore = expected
            try expectedRestore.restoreLayerComp()
            check(readOnly == expectedRestore,mode+" ordinary restore survives comp replacement")
            model.undo(); check(model.project == p && model.currentTime == 601,mode+" one undo restores exact original")
        }

        let stale = AppModel(); stale.project = p; stale.scrub(to:601)
        await stale.sendChat(literal)
        if let review = stale.pendingStudioReview {
            stale.mutate(label:"原画师修改眼睛") { $0.layers[2].visible = false }
            let edited = stale.project
            stale.finishStudioReview(review,apply:true)
            check(stale.project == edited && stale.history.undoStack.count == 1,
                  "cannot apply stale eye snapshot after a live eye change")
        } else { check(false,"expected stale proposal test") }
        let local = AppModel(); local.project = expected; local.scrub(to:601)
        local.plannerKind = .cloud; local.cloudAPIKey = Agent33Transport.key
        await local.sendChat(literal)
        await local.sendChat(literal+"；应用图层组合 白天")
        check(local.project == expected && !local.history.canUndo && local.pendingStudioReview == nil && local.lookupCount == 0,
              "identical or mixed literal leaves project alone without cloud")
        if failures.count == previous {
            print("PASS layer comp update: \(total-beforeCount) AppModel, exact stage witnesses, three provider wires, privacy, undo and reopen")
        }
    }
}
#endif


#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func mohoSmartPositionInChat(source:URL,scratch:URL) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let start = total, previous = failures.count
        let p = try MohoExchange.load(source).project
        let bi = p.bones.firstIndex(where:{ $0.name == "B2" })!, di = p.bones.firstIndex(where:{ $0.name == "Rotation" })!
        let bone = p.bones[bi], driver = p.bones[di]
        guard let track = bone.smartChannels?.first(where:{ $0.driver == driver.id && $0.property == .boneX }),
              let negative = track.stops.first, let positive = track.stops.last,
              negative.angle < 0, positive.angle > 0 else { check(false,"official signed combi bone target");return }
        let angle = -44.9999906, delta = -72.31428
        let goal = "智能骨通道 B2 驱动 Rotation 角度-44.9999906 boneX 增量-72.31428 线性", id = "smart_channel"
        var expected = p
        try expected.setSmartChannel(target:bone.id,driver:driver.id,property:.boneX,angle:angle,delta:delta)
        check(expected.bones[bi].smartChannels?.first?.stops.first?.angle == negative.angle,
              "typed display angle resolves one existing exact source stop")
        func read(_ ch:String="boneX",_ a:Double=angle) -> Step {
            ("inspect_moho_bone_stop",["target":"B2","driver":"Rotation","channel":ch,"angle":a])
        }
        let edit:Step = ("apply_edit",["action_json":#"{"preset":"smart_channel","target":"B2","switchTo":"Rotation","shape":"boneX","rotate":-44.9999906,"value":-72.31428,"ease":"linear"}"#])
        let finish:Step = ("finish_task",["outcome":"complete","note":"核对原有负角骨骼 X 档位"])
        // Provider JSON transports can re-round a floating point number
        // by a serialization unit. The native Stage checks the exact
        // stored Double and stable ids before it can finish an edit.
        func sameWireNumber(_ value:Any?,_ expected:Double) -> Bool {
            guard let n = value as? Double else { return false }
            return abs(n-expected) <= 1e-12
        }
        let contract = StudioToolScope.contracts[id]!
        var pages = 1, bytes = 0
        for scalar in contract.unicodeScalars {
            let n = String(scalar).utf8.count
            if bytes+n > 620 { pages += 1; bytes = 0 }
            bytes += n
        }
        var calls:[Step] = [("inspect_project",["kind":"scene","page":1]),("find_capabilities",["query":id,"page":1])]
        calls += (1...pages).map { ("describe_tool",["id":id,"page":$0]) }
        let k = calls.count
        calls += [read("boneY"),edit,read(),edit,read("boneX",positive.angle),finish,read(),finish]
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat(goal)
                guard let cancel = vm.pendingStudioReview else { check(false,"local signed stop draft missing: \(vm.chatMessages.map(\.text))");continue }
                vm.finishStudioReview(cancel,apply:false)
                check(vm.project == p && !vm.history.canUndo,"cancel signed stop draft")
                await vm.sendChat(goal)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == p && !vm.history.canUndo,mode+" no pre-approval changes")
                },expectedGoal:goal,excluded:[".moho",p.mohoOrigin!.sha256],reviewScript:calls)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == calls.count-1 else {
                    check(false,mode+" signed stop trace \(trace.count)/\(calls.count-1): \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))")
                    continue
                }
                let errors = trace.enumerated().compactMap { i,row in (row["error"] as? String).map { "\(i):\($0)" } }
                check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [k+1,k+5],
                      mode+" rejects wrong axis before and opposite signed branch after "+errors.joined(separator:"; "))
                let witness = trace[k+3]["verify_with_inspect_moho_bone_stop"] as? Object
                check(witness?["target"] as? String == "B2" && witness?["driver"] as? String == "Rotation" &&
                      witness?["channel"] as? String == "boneX" && sameWireNumber(witness?["angle"],negative.angle),
                      mode+" witness identifies actual exact signed source stop")
                check(sameWireNumber(trace[k+2]["delta"],negative.delta) && sameWireNumber(trace[k+6]["delta"],delta) &&
                      trace[k+6]["target_id"] as? String == bone.id.uuidString && trace[k+6]["driver_id"] as? String == driver.id.uuidString &&
                      sameWireNumber(trace[k+6]["angle"],negative.angle) && sameWireNumber(trace[k+4]["delta"],positive.delta),
                      mode+" selected axis and opposite branch read back independently")
            }
            guard let review = vm.pendingStudioReview else { check(false,mode+" exact Smart Bone proposal absent");continue }
            check(review.proposed == expected && vm.project == p && vm.lookupCount == 0,mode+" exact native staged result only")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == expected && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,
                  mode+" one native commit, no model export")
            let pack = scratch.appendingPathComponent("Private-Moho-SmartPosition-"+mode+".animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let edited = try ProjectPack.load(Data(contentsOf:pack)).0
            check(edited == expected,mode+" exact editable Animuse archive")
            let proof = try MohoOverlay.preview(edited,original:source)
            try proof.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-SmartPosition-"+mode+".moho"))
            check(proof.receipt.changedValues == 1,mode+" one native Vec2 leaf")
            vm.undo(); check(vm.project == p,mode+" exact whole-project undo")
        }
        if failures.count == previous { print("PASS combi signed bone stop: \(total-start) exact Chat and three provider Agent checks") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func mohoSparseActionInChat(source:URL,scratch:URL) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let start = total, before = failures.count
        let p = try MohoExchange.load(source).project
        let bone = p.bones.first(where:{ $0.name == "B28" })!, clip = p.actionList.first(where:{ $0.name == "B28" })!
        let original = clip.bones[bone.id]!.x
        let time = 3.958333333333, value = 34.47414, id = "source_key"
        let goal = "动作源键 B28 骨骼 B28 X 3.958333333333秒 原生端点 34.47414"
        var exact = p
        try exact.retouchSparseMohoAction(clip.id,row:.bone(bone.id,.x),at:time,value:value)
        let adapted = exact.actionList.first(where:{ $0.id == clip.id })!.bones[bone.id]!.x
        check(adapted.keys[1].value == value && adapted.defaultValue == original.defaultValue &&
              abs(adapted.keys[0].value-original.keys[0].value-21.6/96) < 1e-8,
              "true endpoint and derived visible first sample on original sparse Moho clip")
        check(StudioSuite.requiredNumbersByShape(id)?["mohoEndpoint"] == ["from","value"],"source-key endpoint requires explicit value")
        let contract = StudioToolScope.contracts[id]!
        var pages = 1, bytes = 0
        for scalar in contract.unicodeScalars {
            let n = String(scalar).utf8.count
            if bytes+n > 620 { pages += 1; bytes = 0 }
            bytes += n
        }
        func read(_ channel:String="x",_ local:Double=time) -> Step {
            ("inspect_action_source",["clip":"B28","kind":"bone","target":"B28","channel":channel,"time":local])
        }
        func near(_ x:Any?,_ y:Double) -> Bool { (x as? Double).map { abs($0-y)<1e-11 } ?? false }
        let edit:Step = ("apply_edit",["action_json":#"{"preset":"source_key","target":"B28","side":"bone","text":"B28","switchTo":"x","from":3.958333333333,"shape":"mohoEndpoint","value":34.47414}"#])
        let finish:Step = ("finish_task",["outcome":"complete","note":"核对动作源里的末键和派生首帧"])
        var steps:[Step] = [("inspect_project",["kind":"scene","page":1]),("find_capabilities",["query":id,"page":1])]
        steps += (1...pages).map { ("describe_tool",["id":id,"page":$0]) }
        let k = steps.count
        steps += [read("y"),edit,read(),edit,read("x",0),finish,read(),finish]
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat(goal)
                guard let cancel = vm.pendingStudioReview else { check(false,"native source draft missing \(vm.chatMessages.map(\.text))");continue }
                vm.finishStudioReview(cancel,apply:false)
                check(vm.project == p && !vm.history.canUndo,"cancel explicit source action rebuild")
                await vm.sendChat(goal)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == p && !vm.history.canUndo,mode+" private preview before approval")
                },expectedGoal:goal,excluded:[".moho",p.mohoOrigin!.sha256],reviewScript:steps)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == steps.count-1 else {
                    check(false,mode+" source clip trace \(trace.count)/\(steps.count-1): \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))")
                    continue
                }
                let rejected = trace.enumerated().filter{ $0.element["ok"] as? Bool == false }.map(\.offset)
                check(rejected == [k,k+1,k+4,k+5],mode+" refuses wrong axis, mainline time and both unauthorized stages")
                let before = trace[k+2], after = trace[k+6]
                let witness = trace[k+3]["verify_with_inspect_action_source"] as? Object
                check(witness?["clip"] as? String == "B28" && witness?["target"] as? String == "B28" &&
                      witness?["channel"] as? String == "x" && near(witness?["time"],time),
                      mode+" precise source clip, bone, axis and local seconds")
                check(before["clip_id"] as? String == clip.id.uuidString && after["clip_id"] as? String == clip.id.uuidString &&
                      near(before["moho_setup"],original.defaultValue) && near(after["moho_setup"],original.defaultValue) &&
                      near(before["moho_visible_first"],original.keys[0].value) && near(after["moho_visible_first"],adapted.keys[0].value) &&
                      near(before["key_value"],original.keys[1].value) && near(after["key_value"],value),
                      mode+" re-read ordinary action's actual true endpoint, unchanged setup and recalculated first visible sample")
            }
            guard let proposal = vm.pendingStudioReview else { check(false,mode+" no explicit source preview");continue }
            check(proposal.proposed == exact && vm.project == p && vm.lookupCount == 0,mode+" precise draft result and no pre-commit writes")
            vm.finishStudioReview(proposal,apply:true)
            check(vm.project == exact && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,
                  mode+" source action edit commits once, not a mainline placement or file output")
            let pack = scratch.appendingPathComponent("Private-Moho-ActionEndpoint-"+mode+".animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let opened = try ProjectPack.load(Data(contentsOf:pack)).0
            check(opened == exact,mode+" editable library source clip survived archive")
            let archived = try MohoOverlay.preview(opened,original:source)
            try archived.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-ActionEndpoint-"+mode+".moho"))
            check(archived.receipt.changedValues == 1,mode+" one sparse native endpoint component")
            vm.undo(); check(vm.project == p,mode+" one undo restores all original source values")
        }
        if failures.count == before { print("PASS official Kusi ordinary action endpoint: \(total-start) exact Chat and three provider Agent checks") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func mohoCyclicRotationInChat(source:URL,scratch:URL) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let start = total, failed = failures.count
        let p = try MohoExchange.load(source).project
        let driver = p.bones.first(where:{ $0.name == "Rotation" })!
        let t = 0.625, value = -15.416346210, id = "smart_driver"
        let goal = "智能骨转盘 Rotation 0.625秒 角度-15.416346210 线性"
        let old = driver.anim.rotation.keys.first(where:{ $0.time == t })!
        var exact = p
        try exact.keySmartDriver(driver:driver.id,angle:value,time:t)
        check(StudioPhrases.plan(goal)?.actions.first?.rotate == value,"canonical exact displayed dial invokes the native editor")
        func read(_ name:String="Rotation",_ channel:String="rotation",_ time:Double=t) -> Step {
            ("inspect_track",["kind":"bone","target":name,"channel":channel,"time":time,"page":1])
        }
        let edit:Step = ("apply_edit",["action_json":#"{"preset":"smart_driver","target":"Rotation","from":0.625,"rotate":-15.416346210,"ease":"linear"}"#])
        let finish:Step = ("finish_task",["outcome":"complete","note":"核对原骨旋转轨第15帧存储角度"])
        let calls:[Step] = [("inspect_project",["kind":"scene","page":1]),("find_capabilities",["query":id,"page":1]),
            ("describe_tool",["id":id,"page":1]),read("B2"),edit,read("Rotation","x"),edit,read(),edit,
            read("Rotation","rotation",0),finish,read(),finish]
        func near(_ raw:Any?,_ y:Double) -> Bool { (raw as? Double).map { abs($0-y) < 1e-11 } ?? false }
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat(goal)
                guard let cancel = vm.pendingStudioReview else { check(false,"local rotation draft missing: \(vm.chatMessages.map(\.text))");continue }
                vm.finishStudioReview(cancel,apply:false)
                check(vm.project == p && !vm.history.canUndo,"canceling source rotation review is inert")
                await vm.sendChat(goal)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == p && !vm.history.canUndo,mode+" no change before native approval")
                },expectedGoal:goal,excluded:[".moho",p.mohoOrigin!.sha256],reviewScript:calls)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == calls.count-1 else {
                    check(false,mode+" original rotation trace \(trace.count)/\(calls.count-1): \(Agent33Transport.state?.errors ?? []) \(vm.chatMessages.map(\.text))"); continue
                }
                check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [4,6,10],
                      mode+" wrong bone and axis cannot authorize a change; wrong time cannot seal it: \(trace.compactMap{ $0["error"] as? String })")
                let receipt = trace[8]["verify_with_inspect_track"] as? Object
                check(receipt?["target"] as? String == "Rotation" && receipt?["kind"] as? String == "bone" &&
                      receipt?["channel"] as? String == "rotation" && near(receipt?["time"],t),mode+" exact verify receipt")
                check(trace[7]["bone_id"] as? String == driver.id.uuidString && trace[11]["bone_id"] as? String == driver.id.uuidString &&
                      near(trace[7]["sample"],old.value) && near(trace[11]["sample"],value),mode+" exact authored key before/after")
            }
            guard let review = vm.pendingStudioReview else { check(false,mode+" exact rotation proposal absent");continue }
            check(review.proposed == exact && vm.project == p && vm.lookupCount == 0,mode+" exact staged result only")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == exact && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,
                  mode+" one native undo unit, no model file export")
            let pack = scratch.appendingPathComponent("Private-Moho-CyclicRotation-"+mode+".animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let result = try ProjectPack.load(Data(contentsOf:pack)).0
            check(result == exact,mode+" stored editable Animuse key survives reopening")
            let proof = try MohoOverlay.preview(result,original:source)
            try proof.output.bytes.write(to:scratch.appendingPathComponent("Private-Moho-CyclicRotation-"+mode+".moho"))
            check(proof.receipt.changedValues == 1 && proof.receipt.preservedJSONBytes == 840141,mode+" one exact native angle token")
            vm.undo(); check(vm.project == p,mode+" exact whole-project undo")
        }
        if failures.count == failed { print("PASS combi original bone rotation: \(total-start) Chat and three mocked provider checks") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func holdRigActionInChat() async throws {
        var p = Project(name:"Local hold")
        p.fps = 24; p.duration = 720
        let root = Bone(name:"正面",head:Vec2(100,100),length:30)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#824F2A",commands:Shapes.circle(center:Vec2(120,105),r:20))])
        let arm = Layer(name:"手臂",kind:.vector,art:art,bounds:art.bounds,boundBoneIDs:[root.id],bindingMode:.rigid)
        p.bones = [root]; p.layers = [arm]
        var pose = BoneAnimation()
        pose.rotation.setKey(time:0,value:45)
        let clip = ActionClip(name:"动作",duration:1,bones:[root.id:pose],layers:[:])
        try p.storeAction(clip)
        try p.linkAction(clipID:clip.id,name:"抬手动作",start:0.5,duration:1)
        let command = StudioRigHold.example
        for prefix in ["","Agent：","只用本机，Agent：","Agent：只用本机，","预演：Agent："] {
            let vm = AppModel()
            vm.project = p; vm.currentTime = 601
            vm.plannerKind = .cloud; vm.cloudAPIKey = Agent33Transport.key
            await vm.sendChat(prefix+command)
            guard let review = vm.pendingStudioReview,
                  let action = review.plan.actions.first, let copy = review.proposed.bones.last else {
                check(false,prefix+" expected local hold review: \(vm.chatMessages.map(\.text))"); continue
            }
            check(vm.lookupCount == 0 && vm.project == p && vm.exportRequests.isEmpty &&
                  !vm.history.canUndo && vm.lastStudioReceipt == nil && vm.conversationFilmRequests.isEmpty,
                  prefix+" no network, playback, mutation or receipt before review")
            check(StudioRigHold.isHold(action) && review.initialTime == 0.5 && copy.name == "抬手" &&
                  review.summary.joined().contains("副本不继承") && review.summary.joined().contains("第12帧") &&
                  copy.anim.rotation.keys.count == 1 && copy.anim.rotation.keys[0].value == 45 &&
                  review.proposed.layers.last?.boundBoneIDs == [copy.id] &&
                  review.proposed.rigSetList.first?.activeRoot(at:0.5) == copy.id,
                  prefix+" single declared frame, checked copy, independent bindings and preview")
            let replay = PreparedPlan.baked(review.plan, project: p, at: 0)
            var forged = review.plan, untouched = p
            forged.clearFirst = true
            let rejected = ActionApplier.apply(forged,to:&untouched,at:0)
            check(replay.editedProject == nil && replay.effects.isEmpty &&
                  rejected.items.first?.isOK == false && untouched == p &&
                  StudioActions.checkedModelPlan(review.plan,prompt:command).actions.isEmpty,
                  prefix+" a private hold report is never a replayable tool")
            vm.finishStudioReview(review,apply:false)
            check(vm.project == p && vm.currentTime == 601 && !vm.history.canUndo && vm.pendingStudioReview == nil,
                  prefix+" cancel leaves project and transport alone")
            await vm.sendChat(prefix+command)
            guard let accepted = vm.pendingStudioReview else { check(false,"missing second hold preview"); continue }
            vm.finishStudioReview(accepted,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            if case .bone(let id) = vm.selection { check(id == vm.project.bones.last?.id,"hold selects the visible copy") }
            else { check(false,"expected new root selection") }
            check(vm.project == accepted.proposed && reopened == vm.project && vm.project.actions == p.actions &&
                  vm.project.actionInstances == p.actionInstances && vm.lastStudioReceipt?.tools == ["rig_duplicate"] &&
                  vm.history.undoStack.count == 1 && vm.currentTime == 0.5 && !vm.isPlaying && vm.lookupCount == 0,
                  prefix+" exact reviewed IDs, reopen and original Action preserved")
            vm.undo()
            check(vm.project == p && vm.currentTime == 601 && !vm.history.canUndo,prefix+" one undo")
        }
        let vm = AppModel()
        vm.project = p; vm.plannerKind = .cloud; vm.cloudAPIKey = Agent33Transport.key
        for bad in ["不要"+command,command+"；导出视频",command+"清空",command.replacingOccurrences(of:"12",with:"11"),
                    command.replacingOccurrences(of:"12",with:"12.5"),command.replacingOccurrences(of:"12",with:"17280"),
                    command.replacingOccurrences(of:"正面",with:"正面#1"),command.replacingOccurrences(of:"抬手",with:"正面")] {
            await vm.sendChat("Agent："+bad)
            check(vm.pendingStudioReview == nil && vm.exportRequests.isEmpty && vm.lookupCount == 0 &&
                  vm.project == p && !vm.history.canUndo,"malformed, ambiguous or inactive hold blocked locally: "+bad)
        }
        await vm.sendChat(command)
        if let stale = vm.pendingStudioReview {
            vm.mutate(label:"改动作") { $0.actionInstances?[0].weight = 0.5 }
            let changed = vm.project
            vm.finishStudioReview(stale,apply:true)
            check(vm.project == changed && vm.history.undoStack.count == 1 && vm.lastStudioReceipt == nil,
                  "same-count Action change invalidates the hold")
        } else { check(false,"missing hold for stale test") }
    }

    @MainActor static func editAngleGroupInChat() async throws {
        try await holdRigActionInChat()
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let source = try angleGroupFixture(), group = source.rigSetList[0]
        let id = StudioRigGroupEdit.id
        let commands = [StudioRigGroupEdit.example, "编辑骨架组 《主角》 移出 《候补》", "编辑骨架组 《主角》 改名 《角色 甲》"]
        let scene:Step = ("inspect_project",["kind":"scene","page":1])
        let complete:Step = ("finish_task",["outcome":"complete","note":"已核对角度组和原切点，待确认"])
        defer { Agent33Transport.state = nil }
        check(StudioToolFinder.id("编辑骨架组") == id &&
              StudioDirectory.items.first(where:{ $0.id == id })?.prompt == commands[0] &&
              StudioToolScope.allowsAgentEdit(id),"angle-group registry and discovery")
        for (index,command) in commands.enumerated() {
            guard let a = StudioRigGroupEdit.command(command), let plan = StudioPhrases.plan(command) else {
                check(false,"angle group literal command "+command); continue
            }
            var native = source, ids = group.rootIDs
            if index == 0 { ids.append(source.bones[3].id) }
            if index == 1 { ids.remove(at:2) }
            try native.editRigSet(id:group.id,name:index == 2 ? "角色 甲" : group.name,
                                  roots:ids,initial:group.initialRootID)
            let expected = native
            await localLiteralReview(command,source,expected,at:601)
            check(plan.actions == [a] && StudioRigGroupEdit.verifies(a,before:source,after:expected) &&
                  expected.rigSetList[0].switches == group.switches && expected.rigSetList[1] == source.rigSetList[1],
                  "expected native single-field change with nested angle set")
            for clock in [0.0,0.5,1,60,601,710,719] {
                let old = Pose(project:source,time:clock), now = Pose(project:expected,time:clock)
                let before = source.layers.map { old.isVisible($0) }
                var visible = before
                if index == 0 { visible[3] = false }
                if index == 1 { visible[2] = true }
                check(before[3] && !before[2] && expected.layers.map { now.isVisible($0) } == visible,
                      "only requested artwork enters or leaves angle gating at \(clock)")
            }
            for fault in 0...5 {
                var altered = expected
                switch fault {
                case 0: altered.rigSets?[0].switches[1].id = UUID()
                case 1: altered.rigSets?[0].switches[1].time += 1 / source.frameRate
                case 2: altered.rigSets?[0].switches[1].rootID = source.bones[1].id
                case 3: altered.rigSets?[0].rootIDs.swapAt(0,1)
                case 4: altered.rigSets?[1].initialRootID = source.bones[5].id
                default: altered.bones[1].anim.rotation.keys[0].value += 3
                }
                check(!StudioRigGroupEdit.verifies(a,before:source,after:altered),
                      "equal counts cannot certify substituted cut/rig or unrelated key \(fault)")
            }
            var mixed = plan; mixed.actions.append(a)
            var cleared = plan; cleared.clearFirst = true
            check(PreparedPlan.baked(mixed, project: source, at: 0).editedProject == nil &&
                  PreparedPlan.baked(cleared, project: source, at: 0).editedProject == nil &&
                  StudioActions.checkedModelPlan(plan,prompt:commands[(index+1)%commands.count]).actions.isEmpty &&
                  StudioActions.checkedModelPlan(plan,prompt:"看看主角").actions.isEmpty,
                  "no clearing, added actions or invented edits")
            func inspect(_ token:String,_ target:String = "主角") -> Step {
                ("inspect_rig_group_edit",["target":target,"shape":a.shape,"switchTo":a.switchTo,"group_id":token])
            }
            func write(_ name:String) -> Step {
                ("apply_edit",["action_json":"{\"preset\":\"rig_group_edit\",\"target\":\"主角\",\"shape\":\"\(a.shape)\",\"switchTo\":\"\(name)\"}"])
            }
            let script:[Step] = [scene,("describe_tool",["id":id,"page":1]),inspect("","表情"),write(a.switchTo),
                inspect(""),write("正面"),write(a.switchTo),scene,complete,inspect(""),inspect(UUID().uuidString),
                inspect(group.id.uuidString,"表情"),inspect(group.id.uuidString),complete]
            for mode in ["local","completions","messages","responses"] {
                let vm = AppModel(); vm.project = source; vm.scrub(to:601)
                vm.plannerKind = .cloud; vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                if mode == "local" {
                    await vm.sendChat(command)
                    check(vm.lookupCount == 0 && vm.conversationFilmRequests.isEmpty,"bare angle edit is local")
                } else {
                    vm.animationAgentTestTransport = Agent33Transport.self
                    Agent33Transport.state = .init(beforeSend:{ _ in
                        check(vm.project == source && !vm.history.canUndo && vm.pendingStudioReview == nil,
                              mode+" no staged angle edits leak into current document")
                    },expectedGoal:command,excluded:["Private-angle","Private-drawing-",source.rigSetList[1].id.uuidString],
                       reviewScript:script)
                    await vm.sendChat("Agent："+command)
                    let results = Agent33Transport.state?.results ?? []
                    guard results.count == script.count-1, Agent33Transport.state?.errors.isEmpty == true else {
                        check(false,mode+" angle-group trace \(results.count) \(Agent33Transport.state?.errors ?? [])"); continue
                    }
                    let refused = results.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset)
                    check(refused == [2,3,5,8,9,10,11],mode+" no preflight, substitution, generic readback or wrong group UUID: \(refused)")
                    let receipt = results[6]["verify_with_inspect_rig_group_edit"] as? Object
                    check(receipt?["group_id"] as? String == group.id.uuidString &&
                          receipt?["target"] as? String == group.name && receipt?["switchTo"] as? String == a.switchTo &&
                          receipt?["shape"] as? String == a.shape,mode+" exact readback address even after rename")
                    check(results[4]["member_ids"] as? [String] == group.rootIDs.map(\.uuidString) &&
                          results[12]["member_ids"] as? [String] == ids.map(\.uuidString) &&
                          results[12]["initial_id"] as? String == group.initialRootID.uuidString &&
                          results[12]["verified"] as? Bool == true && results[12]["all_cuts_preserved"] as? Bool == true &&
                          results[12]["cut_count"] as? Int == group.switches.count,mode+" stable default and cut witness")
                }
                guard let review = vm.pendingStudioReview, review.proposed == expected, vm.project == source,
                      !vm.history.canUndo else { check(false,mode+" expected pending group approval: \(vm.chatMessages.map(\.text))"); continue }
                vm.finishStudioReview(review,apply:true)
                let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
                check(vm.project == expected && reopened == expected && vm.history.undoStack.count == 1 &&
                      vm.currentTime == 601 && !vm.isPlaying && vm.exportRequests.isEmpty,mode+" one quiet approval and reopen")
                vm.undo()
                check(vm.project == source && vm.currentTime == 601,mode+" one undo restores all switches and drawing states")
            }
        }
        let stale = AppModel(); stale.project = source
        await stale.sendChat(commands[0])
        if let proposal = stale.pendingStudioReview {
            stale.mutate(label:"重排切点") { $0.rigSets?[0].switches[1].time += 1 }
            let revised = stale.project
            stale.finishStudioReview(proposal,apply:true)
            check(stale.project == revised && stale.history.undoStack.count == 1,"same-count stale cut blocks approval")
        } else { check(false,"missing angle edit to test stale proposal") }
        let vm = AppModel(); vm.project = source; vm.plannerKind = .cloud; vm.cloudAPIKey = Agent33Transport.key
        for bad in ["移出 《正面》","移出 《侧面》","移出 《背面》","加入 《侧面》","加入 《眼睛开》",
                    "改名 《表情》","改名 《主角》","清空","加入 《背面》；解散骨架组 主角"] {
            await vm.sendChat("编辑骨架组 《主角》 "+bad)
            check(vm.pendingStudioReview == nil && vm.project == source && !vm.history.canUndo && vm.lookupCount == 0,
                  "blocked angle edit is local and atomic: "+bad)
        }
        var shortened = source
        shortened.duration = 2
        shortened.rigSets?[0].switches[2].rootID = source.bones[2].id
        var duplicate = source; duplicate.bones.append(Bone(name:"背面",head:Vec2(0,0),length:12))
        if let remove = StudioRigGroupEdit.command(commands[1]), let add = StudioRigGroupEdit.command(commands[0]) {
            check(StudioRigGroupEdit.Row(remove,in:shortened) == nil && StudioRigGroupEdit.Row(add,in:duplicate) == nil,
                  "hidden future cuts and duplicate labels cannot be pruned or guessed")
        }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST && ANIMUSE_POINT_RIG_BRIDGE
extension StudioChatTests {
    @MainActor static func mohoCyclicPositionInChat(source:URL) async throws {
        typealias Object = [String:Any]
        typealias Step = (String,Object)
        let p = try MohoExchange.load(source).project
        let target = "prawa reka", time = p.frameClock.seconds(23)
        let goal = "姿势打键 prawa reka 第23帧 X 116.39844"
        guard let bone = StudioActions.exactBone(target,in:p),
              StudioPhrases.plan(goal)?.actions.first?.preset == "pose_key" else {
            check(false,"public imported position target"); return
        }
        var exact = p
        try PoseKeys.write([.init(bone.id,.x,116.39844)],at:time,in:&exact)
        func read(_ channel:String, _ seconds:Double, _ page:Int = 1) -> Step {
            ("inspect_track",["kind":"bone","target":target,"channel":channel,"time":seconds,"page":page])
        }
        let edit:Step = ("apply_edit",["action_json":#"{"preset":"pose_key","target":"prawa reka","from":23,"shape":"x","value":116.39844}"#])
        let finish:Step = ("finish_task",["outcome":"complete","note":"复核右手骨第23帧 X 位移"])
        let calls:[Step] = [("inspect_project",["kind":"scene","page":1]),
            ("find_capabilities",["query":"pose_key","page":1]),("describe_tool",["id":"pose_key","page":1]),
            read("y",time),edit,read("x",time,2),edit,read("x",time),edit,read("x",0),finish,read("x",time),finish]
        defer { Agent33Transport.state = nil }
        for mode in ["Chat","completions","messages","responses"] {
            let vm = AppModel(); vm.project = p; vm.plannerKind = .cloud
            if mode == "Chat" {
                await vm.sendChat(goal)
                guard let first = vm.pendingStudioReview else { check(false,"missing position draft"); continue }
                vm.finishStudioReview(first,apply:false)
                check(vm.project == p && !vm.history.canUndo,"cancel position edit")
                await vm.sendChat(goal)
            } else {
                vm.cloudProvider = mode == "messages" ? .anthropic : .openAI
                vm.cloudAPIKey = Agent33Transport.key; vm.cloudModel = "fixture-agent-33"
                vm.cloudBaseURL = "https://example.invalid/v1" + (mode == "responses" ? "/responses" : "")
                vm.animationAgentTestTransport = Agent33Transport.self
                Agent33Transport.state = .init(beforeSend:{ _ in
                    check(vm.project == p && !vm.history.canUndo,mode+" no writes before review")
                },expectedGoal:goal,excluded:["virus.moho",p.mohoOrigin!.sha256],reviewScript:calls)
                await vm.sendChat("预演：Agent："+goal)
                let trace = Agent33Transport.state?.results ?? []
                guard trace.count == calls.count-1 else { check(false,mode+" position trace incomplete");continue }
                check(trace.enumerated().filter { $0.element["ok"] as? Bool == false }.map(\.offset) == [4,6,10],
                      mode+" wrong axis/page before and wrong time after cannot verify")
                let required = trace[2]["required_before_inspect_track"] as? Object
                check(required?["time"] as? Double == time && required?["channel"] as? String == "x" &&
                      required?["page"] as? Int == 1,mode+" discovery provides exact seconds and page, not authority")
                let receipt = trace[8]["verify_with_inspect_track"] as? Object
                check(receipt?["target"] as? String == target && receipt?["kind"] as? String == "bone" &&
                      receipt?["channel"] as? String == "x" && receipt?["page"] as? Int == 1 &&
                      receipt?["time"] as? Double == time,mode+" returns seconds rather than source or local frame")
                check(trace[11]["bone_id"] as? String == bone.id.uuidString &&
                      trace[11]["sample"] as? Double == 116.39844,mode+" exact stored bone key")
            }
            guard let review = vm.pendingStudioReview else { check(false,mode+" position review missing");continue }
            check(review.proposed == exact && vm.project == p,mode+" only the selected key is staged")
            vm.finishStudioReview(review,apply:true)
            check(vm.project == exact && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,
                  mode+" no model file access")
            let proof = try MohoOverlay.preview(vm.project,original:source)
            check(proof.receipt.changedValues == 1 && proof.receipt.preservedJSONBytes == 416708,
                  mode+" one numeric token on cyclic source")
            vm.undo(); check(vm.project == p,mode+" position edit undo")
        }
    }
}
#endif
