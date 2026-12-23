#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Intercept the real transport, and only return the next tool call when the
/// preceding tool result matches the current fixture's actual state.
private final class Tool26Transport:URLProtocol {
    typealias Object = [String:Any]
    struct Fixture {
        let operations:[String]
        let task:String
        let offsets:[String:Double]
        let fail:String
        let failAt:Int
    }
    struct State {
        var fixture:Fixture
        var count = 0
        var outputs:[Object] = []
        var errors:[String] = []
        var atSend:((Int)->Void)?
    }
    @MainActor static var state:State?
    static let key = "scope-credential-never-body"
    static let model = "fixture"
    static let secrets = [
        "主角-内部项目V7","幕布-私有V7","绝密稿","private/output.mov","never-send/voice.wav","NEVER_SEND_THIS_NOTE",
        "NeverSendArtBytes",key
    ]

    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func startLoading() {
        // The Anthropic wire reads the model listing before its first request.
        if serveFixtureModelListing() { return }
        Task { @MainActor in
            guard var state = Self.state else { client?.urlProtocol(self,didFailWithError:URLError(.badURL));return }
            let index = state.count
            state.count += 1
            Self.state = state
            state.atSend?(index)
            do {
                let (http,data,history) = try response(state.fixture,index:index)
                if Self.state != nil { Self.state?.outputs = history }
                // Hold open until the initiating async Task actually cancels.
                if state.fixture.fail == "cancel",index == state.fixture.failAt { return }
                client?.urlProtocol(self,didReceive:http,cacheStoragePolicy:.notAllowed)
                client?.urlProtocol(self,didLoad:data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                Self.state?.errors.append(String(describing:error))
                client?.urlProtocol(self,didFailWithError:URLError(.badServerResponse))
            }
        }
    }
    override func stopLoading() {}

    enum Probe:Error { case request, schema, privacy, history, geometry }
    func response(_ fixture:Fixture,index:Int) throws -> (HTTPURLResponse,Data,[Object]) {
        guard let url = request.url,url.host == "example.invalid",request.httpMethod == "POST",
              let body = fixtureUploadBody(request),let input = try JSONSerialization.jsonObject(with:body) as? Object,
              input["model"] as? String == Self.model,let tools = input["tools"] as? [Object],
              fixture.operations.indices.contains(index) else { throw Probe.request }
        let bodyText = String(decoding:body,as:UTF8.self)
        guard Self.secrets.allSatisfy({ !bodyText.contains($0) }) else { throw Probe.privacy }
        let wire:StudioDispatch.Wire
        if url.path.hasSuffix("/responses") { wire = .responses }
        else if url.path.hasSuffix("/messages") { wire = .messages }
        else if url.path.hasSuffix("/chat/completions") { wire = .completions }
        else { throw Probe.request }
        let token = request.value(forHTTPHeaderField:wire == .messages ? "x-api-key" : "Authorization")
        guard token == (wire == .messages ? Self.key : "Bearer " + Self.key),
              let messages = input[wire == .responses ? "input" : "messages"] as? [Object] else { throw Probe.privacy }
        let offset = wire == .completions ? 2 : 1
        let instructions = wire == .completions ? messages.first?["content"] as? String :
            input[wire == .messages ? "system" : "instructions"] as? String
        let current = fixture.operations[index]
        guard instructions?.hasPrefix(AnimuseTaskManual.cloud + "You are a scoped iOS animation editor.") == true,
              instructions?.contains("Call only \(current) for step \(index+1)") == true,
              messages.count == offset+index*2,messages[offset-1]["content"] as? String == fixture.task,
              wire != .responses || input["store"] as? Bool == false else { throw Probe.schema }
        let schema = tools.map { $0["function"] as? Object ?? $0 }
        var order = [current]
        for old in fixture.operations.prefix(index).reversed() where !order.contains(old) { order.append(old) }
        guard schema.compactMap({ $0["name"] as? String }) == order, schema.allSatisfy({
            let p = $0[wire == .messages ? "input_schema" : "parameters"] as? Object
            return p?["additionalProperties"] as? Bool == false &&
                Set(p?["required"] as? [String] ?? []) == Set((p?["properties"] as? Object ?? [:]).keys)
        }) else { throw Probe.schema }

        var resultRows = [Object]()
        for i in 0..<index {
            let call = messages[offset+i*2], output = messages[offset+i*2+1]
            let id = "tool-\(i)"
            let name = fixture.operations[i]
            let result:String?
            switch wire {
            case .responses:
                guard call["type"] as? String == "function_call",call["call_id"] as? String == id,call["name"] as? String == name,
                      output["type"] as? String == "function_call_output",output["call_id"] as? String == id else { throw Probe.history }
                result = output["output"] as? String
            case .completions:
                guard call["role"] as? String == "assistant",let c = (call["tool_calls"] as? [Object])?.first,
                      c["id"] as? String == id,(c["function"] as? Object)?["name"] as? String == name,
                      output["role"] as? String == "tool",output["tool_call_id"] as? String == id else { throw Probe.history }
                result = output["content"] as? String
            case .messages:
                guard call["role"] as? String == "assistant",let c = (call["content"] as? [Object])?.first,
                      c["type"] as? String == "tool_use",c["id"] as? String == id,c["name"] as? String == name,
                      output["role"] as? String == "user",let r = (output["content"] as? [Object])?.first,
                      r["type"] as? String == "tool_result",r["tool_use_id"] as? String == id else { throw Probe.history }
                result = r["content"] as? String
            }
            guard let result,let parsed = try JSONSerialization.jsonObject(with:Data(result.utf8)) as? Object else { throw Probe.history }
            if name == "inspect_camera", fixture.operations.last == "follow_subject" {
                guard Set(parsed.keys) == ["slot","first_frame","frame_count"],
                      parsed["slot"] as? Int == 1,
                      parsed["first_frame"] as? Int == Int(fixture.offsets["first"] ?? 24),
                      parsed["frame_count"] as? Int == Int(fixture.offsets["count"] ?? 24) else { throw Probe.geometry }
            } else if name == "inspect_camera", fixture.operations.last == "frame_subject" {
                guard Set(parsed.keys) == ["slot","dx","dy","zoom"],
                      parsed["slot"] as? Int == 1, let dx = parsed["dx"] as? Double,
                      let dy = parsed["dy"] as? Double,let z = parsed["zoom"] as? Double,
                      abs(dx-(fixture.offsets["dx"] ?? 130)) < 1e-8,
                      abs(dy-(fixture.offsets["dy"] ?? 103)) < 1e-8,
                      abs(z-(fixture.offsets["zoom"] ?? 96.0/40.0)) < 1e-8 else { throw Probe.geometry }
            } else if name == "inspect_layer", fixture.operations.last == "replay_layer_rotation" {
                var fields:Set<String> = ["slot","visible","opacity_track"]
                if i == 1 {
                    fields.insert("destination_frame")
                    guard parsed["destination_frame"] as? Int == 24 else { throw Probe.geometry }
                }
                guard Set(parsed.keys) == fields, parsed["slot"] as? Int == i+1,
                      parsed["visible"] as? Bool == true, parsed["opacity_track"] as? Double == 1
                else { throw Probe.privacy }
            } else if name == "inspect_layer", fixture.operations.last == "stagger_layer_nods" {
                var fields:Set<String> = ["slot","visible","opacity_track"]
                if i == 1 {
                    fields.insert("allowed_rhythms")
                    let expected = fixture.offsets["balanced"] == 1 ? ["balanced"] : ["balanced","quick"]
                    guard parsed["allowed_rhythms"] as? [String] == expected else { throw Probe.geometry }
                }
                guard Set(parsed.keys) == fields, parsed["slot"] as? Int == i+1,
                      parsed["visible"] as? Bool == true, parsed["opacity_track"] as? Double == 1
                else { throw Probe.privacy }
            } else if name == "inspect_layer", fixture.operations.last == "crossfade_layers" {
                var fields:Set<String> = ["slot","visible","opacity_track"]
                if i == 1 {
                    fields.insert("allowed_curves")
                    let expected = fixture.offsets["linear"] == 1 ? ["linear"] : ["linear","easeInOut"]
                    guard parsed["allowed_curves"] as? [String] == expected else { throw Probe.geometry }
                }
                let opacity = i == 0 || fixture.offsets["empty"] == 1 ? 1.0 : 0.0
                guard Set(parsed.keys) == fields, parsed["slot"] as? Int == i+1,
                      parsed["visible"] as? Bool == true, parsed["opacity_track"] as? Double == opacity
                else { throw Probe.privacy }
            } else if name == "inspect_layer", fixture.operations.last == "swap_layer_positions" {
                var fields:Set<String> = ["slot","visible","opacity_track"]
                if i == 1 {
                    fields.insert("allowed_turns")
                    let expected = fixture.offsets["single"] == 1 ? ["clockwise"] : ["clockwise","counterclockwise"]
                    guard parsed["allowed_turns"] as? [String] == expected else { throw Probe.geometry }
                }
                guard Set(parsed.keys) == fields, parsed["slot"] as? Int == i+1 else { throw Probe.privacy }
            } else if name == "inspect_layer" || name == "inspect_camera" {
                guard parsed.keys.allSatisfy({ ["slot","visible","opacity_track","centerable","dx","dy","flat_centerable"].contains($0) })
                else { throw Probe.privacy }
                if let expected = fixture.offsets[name] {
                    guard parsed["centerable"] as? Bool == true,parsed["dx"] as? Double == expected else { throw Probe.geometry }
                }
            } else if name == "inspect_canvas" {
                guard parsed.keys.count == 8, parsed["width_px"] as? Double == 256,parsed["frames"] as? Int == 72
                else { throw Probe.geometry }
            } else {
                guard parsed["state"] as? String == "staged_only",parsed["edited_tool"] as? String == name,
                      parsed.count == 2 else { throw Probe.history }
            }
            resultRows.append(parsed)
        }

        var args:Object
        switch current {
        case "inspect_layer":
            let pair = fixture.operations.last == "replay_layer_rotation" || fixture.operations.last == "stagger_layer_nods" || fixture.operations.last == "swap_layer_positions" || fixture.operations.last == "crossfade_layers"
            args = ["slot":pair ? index+1 : 1]
        case "replay_layer_rotation":
            guard let first = resultRows.last?["destination_frame"] as? Int else { throw Probe.history }
            args = ["slot":1,"partner_slot":2,"source_first":0,"source_last":24,"destination_frame":first,
                    "percent":80,"direction":fixture.offsets["same"] == 1 ? "same" : "mirror"]
        case "stagger_layer_nods":
            guard let choices = resultRows.last?["allowed_rhythms"] as? [String], !choices.isEmpty else { throw Probe.history }
            args = ["slot":1,"partner_slot":2,"degrees":12,"partner_degrees":-8,
                    "delay_frames":4,"span_frames":Int(fixture.offsets["span"] ?? 24),"rhythm":choices[wire == .messages ? 0 : choices.count-1]]
        case "crossfade_layers":
            guard let curves = resultRows.last?["allowed_curves"] as? [String], !curves.isEmpty else { throw Probe.history }
            args = ["slot":1,"partner_slot":2,"duration_s":1,"curve":curves[wire == .messages ? 0 : curves.count-1]]
        case "swap_layer_positions":
            guard let choices = resultRows.last?["allowed_turns"] as? [String], !choices.isEmpty else { throw Probe.history }
            args = ["slot":1,"partner_slot":2,"gap_px":8,"duration_s":1,"turn":choices[wire == .messages && choices.count == 2 ? 1 : 0]]
        case "inspect_canvas","inspect_camera": args = [:]
        case "center_layer","center_camera":
            let kind = current == "center_layer" ? "inspect_layer" : "inspect_camera"
            guard let i = fixture.operations.prefix(index).lastIndex(of:kind),
                  let dx = resultRows[i]["dx"] as? Double,let dy = resultRows[i]["dy"] as? Double else { throw Probe.geometry }
            args = ["dx":dx,"dy":dy,"duration_s":1]
            if current == "center_layer" { args["slot"] = 1 }
        case "follow_subject":
            guard let measurement = resultRows.last, let slot = measurement["slot"] as? Int,
                  let first = measurement["first_frame"] as? Int, let count = measurement["frame_count"] as? Int
            else { throw Probe.geometry }
            args = ["slot":slot,"first_frame":first,"frame_count":count,"duration_s":1,"margin_percent":15]
        case "frame_subject":
            guard let measurement = resultRows.last, let slot = measurement["slot"] as? Int,
                  let dx = measurement["dx"] as? Double, let dy = measurement["dy"] as? Double,
                  let zoom = measurement["zoom"] as? Double else { throw Probe.geometry }
            args = ["slot":slot,"dx":dx,"dy":dy,"zoom":zoom,"duration_s":1,"percent":50]
        case "animate_opacity": args = ["slot":1,"value":0.35,"duration_s":1]
        case "set_layer_eye": args = ["slot":2,"visible":false]
        case "set_background": args = ["color":"#112244"]
        default: throw Probe.schema
        }
        var name = current, id = "tool-\(index)"
        let fail = index == fixture.failAt ? fixture.fail : ""
        switch fail {
        case "replay-first": args["source_first"] = 1
        case "replay-last": args["source_last"] = 25
        case "replay-start": args["destination_frame"] = 25
        case "replay-sign": args["direction"] = "same"
        case "nod-sign": args["partner_degrees"] = 8
        case "nod-angle": args["degrees"] = 13
        case "nod-offset": args["delay_frames"] = 3
        case "nod-span": args["span_frames"] = 23
        case "nod-rhythm": args["rhythm"] = "elastic"
        case "nod-unavailable": args["rhythm"] = "quick"
        case "partner": args["partner_slot"] = 1
        case "turn": args["turn"] = "straight"
        case "curve": args["curve"] = "easeInBack"
        case "wrong-curve": args["curve"] = "easeInOut"
        case "forbidden-turn": args["turn"] = "counterclockwise"
        case "gap": args["gap_px"] = 7
        case "target": args["slot"] = 2
        case "index-type": args["slot"] = true
        case "duration": args["duration_s"] = 2
        case "coordinates": args["dx"] = (args["dx"] as? Double ?? 0)+1
        case "zoom": args["zoom"] = (args["zoom"] as? Double ?? 0)+0.001
        case "percent": args["percent"] = 49
        case "margin": args["margin_percent"] = 16
        case "out": args["frame_count"] = 25
        case "in": args["first_frame"] = 23
        case "approval": args["approved"] = true
        case "wrong-color": args["color"] = "#FF0000"
        case "path": args["output"] = "file:///private"
        case "read-scope": name = "inspect_canvas"
        case "delete": name = "remove_layer"
        case "repeat-id": id = "tool-0"
        default: break
        }
        let data = try JSONSerialization.data(withJSONObject:args)
        let json = fail == "duplicate-key" ? #"{"slot":1,"sl\u006Ft":1}"# : String(decoding:data,as:UTF8.self)
        let envelope:Object
        func extra(_ item:Object) -> [Object] { fail == "multiple" ? [item,item] : [item] }
        if wire == .responses {
            let call:Object = ["type":"function_call","call_id":id,"name":name,"arguments":json]
            envelope = ["status":fail == "cutoff" ? "incomplete" : "completed",
                        "output":fail == "text" ? [["type":"message","content":"approved"]] : extra(call)]
        } else if wire == .messages {
            let call:Object = ["type":"tool_use","id":id,"name":name,"input":args]
            envelope = ["role":"assistant","stop_reason":fail == "cutoff" ? "max_tokens" : "tool_use",
                        "content":fail == "text" ? [["type":"text","text":"approved"]] : extra(call)]
        } else {
            let call:Object = ["type":"function","id":id,"function":["name":name,"arguments":json]]
            let msg:Object = ["role":"assistant","content":fail == "text" ? "approved" as Any : NSNull(),"tool_calls":extra(call)]
            envelope = ["choices":[["finish_reason":fail == "cutoff" ? "length" : "tool_calls","message":msg] as Object]]
        }
        let http = HTTPURLResponse(url:url,statusCode:fail == "429" ? 429 : 200,httpVersion:nil,headerFields:nil)!
        return (http,fail == "429" ? Data("NEVER_ECHO_PROVIDER_PAYLOAD".utf8) : try JSONSerialization.data(withJSONObject:envelope),resultRows)
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func toolSession26() async throws {
        let start = total, failed = failures.count
        let p = Tool26Fixture.project()
        let vm = AppModel()
        vm.cloudModel = Tool26Transport.model; vm.cloudAPIKey = Tool26Transport.key; vm.plannerKind = .cloud
        vm.studioToolSessionTestTransport = Tool26Transport.self
        let export = ProcessInfo.processInfo.environment["ANIMUSE_TOOL26_OUTPUT"].map { URL(fileURLWithPath:$0,isDirectory:true) }
        if let export { try FileManager.default.createDirectory(at:export,withIntermediateDirectories:true) }
        let prompt = "工具对话：先检查画布；检查图层《主角-内部项目V7》，然后把它移动到画布中央，持续1秒；把它的透明度淡到35%持续1秒；隐藏图层《幕布-私有V7》；背景色改成 #112244"
        let task = "检查当前画布和时间轴；检查图层 SLOT_1；把 SLOT_1 移到画布中央，持续 1.0 秒；把 SLOT_1 透明度改到 35%，持续 1.0 秒；隐藏图层 SLOT_2；把画布底色设置为 #112244"
        let good = ["inspect_canvas","inspect_layer","center_layer","animate_opacity","set_layer_eye","set_background"]
        let offsets = ["inspect_layer":48.0]
        let camPrompt = "工具对话：检查镜头，然后把镜头移回画布中央，用时 1 秒"
        let camText = "检查当前镜头；把镜头移到画布中央，持续 1.0 秒"
        let cam = ["inspect_camera","center_camera"]
        let mainID = p.layers[0].id, curtainID = p.layers[1].id
        check(StudioToolSession(prompt,in:p,selected:mainID)?.sanitized == task,"six logical tools fit even when duration follows a comma")
        func setup(_ wire:StudioDispatch.Wire,fixture:Tool26Transport.Fixture,source:Project = p,onSend:((Int)->Void)? = nil) {
            vm.project = source; vm.revision = 0; vm.documentEpoch = UUID(); vm.docID = "isolated"
            vm.currentTime = 1; vm.selection = .layer(mainID); vm.history = History()
            vm.isPlaying = false;vm.plannerKind = .cloud;vm.cloudProvider = wire == .messages ? .anthropic : .openAI
            vm.cloudBaseURL = "https://example.invalid/v1" + (wire == .responses ? "/responses" : "")
            vm.cloudModel = Tool26Transport.model; vm.cloudAPIKey = Tool26Transport.key
            vm.chatMessages = []; vm.notices = []; vm.chatDraft = ""
            vm.pendingStudioReview = nil; vm.lastStudioReceipt = nil
            Tool26Transport.state = .init(fixture:fixture,atSend:{ i in
                check(vm.project == source && !vm.history.canUndo && vm.pendingStudioReview == nil &&
                      vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty,
                      "transport step \(i) observes untouched live project")
                onSend?(i)
            })
        }
        func fixture(_ steps:[String] = good,_ body:String = task,_ read:[String:Double] = offsets,
                     fail:String = "",at:Int = -1) -> Tool26Transport.Fixture {
            .init(operations:steps,task:body,offsets:read,fail:fail,failAt:at)
        }
        func send(_ text:String,chat:Bool) async {
            if chat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
        }
        func network(_ count:Int) {
            check(Tool26Transport.state?.count == count && Tool26Transport.state?.errors.isEmpty == true &&
                  vm.lookupCount == 0,"\(count) requests; no discovery, fallback or privacy failures: \(Tool26Transport.state?.errors ?? [])")
        }
        func exact(_ review:StudioReview,chat:Bool) throws {
            check(review.inChat == chat && review.at == 1 && review.plan.actions.count == 4 &&
                  review.original == p && vm.project == p && vm.history.undoStack.isEmpty,
                  "four edits in one native review, untouched source")
            let draft = review.proposed
            guard let l = draft.layer(mainID),let c = draft.layer(curtainID) else { throw StudioToolSession.Problem.target }
            var baseline = p
            baseline.layers[0].anim.x = l.anim.x;baseline.layers[0].anim.y = l.anim.y;baseline.layers[0].anim.opacity = l.anim.opacity
            baseline.layers[1].visible = false;baseline.transparentBackground = false;baseline.backgroundHex = "#112244"
            check(baseline == draft && c.anim == p.layers[1].anim && l.art == p.layers[0].art &&
                  draft.layers[2] == p.layers[2] && draft.camera == p.camera,"exact write set, preserving art, unrelated track, camera and media")
            check(review.summary.contains(where:{ $0.contains("中央") }) &&
                  review.summary.contains(where:{ $0.contains("35%") }) &&
                  review.summary.contains(where:{ $0.contains(p.layers[0].name) }),"native review lists correct local target and changes")
            for f in 0...71 {
                let t = Double(f)/24
                let shift = min(1,max(0,t-1))
                let e = Easing.easeInOut.apply(shift)
                check(abs(l.anim.x.value(at:t) - 48*shift) < 1e-8 &&
                      abs(l.anim.y.value(at:t) - 44*shift) < 1e-8 &&
                      abs(l.anim.opacity.value(at:t) - (1-0.65*e)) < 1e-8,"exact authored time sample \(f)")
            }
        }
        for (i,wire) in [StudioDispatch.Wire.completions,.responses,.messages].enumerated() {
            let chat = i != 1
            setup(wire,fixture:fixture())
            await send(prompt,chat:chat)
            network(6)
            guard let review = vm.pendingStudioReview else {
                check(false,"missing compound review: \(vm.chatMessages.map(\.text)) \(vm.notices)"); throw StudioToolSession.Problem.invalid
            }
            try exact(review,chat:chat)
            vm.finishStudioReview(review,apply:false);vm.finishStudioReview(review,apply:true)
            check(vm.project == p && !vm.history.canUndo,"discard cannot be replayed")

            setup(wire,fixture:fixture())
            await send(prompt,chat:chat)
            network(6)
            guard let accepted = vm.pendingStudioReview else { throw StudioToolSession.Problem.invalid }
            vm.finishStudioReview(accepted,apply:true);vm.finishStudioReview(accepted,apply:true)
            check(vm.project == accepted.proposed && vm.history.undoStack.count == 1 &&
                  vm.lastStudioReceipt?.tools == ["raw","raw","layer_eye","canvas_fill"],"same frozen draft committed once")
            let url = (export ?? FileManager.default.temporaryDirectory).appendingPathComponent("tool26-"+UUID().uuidString+".animuse-pack")
            defer { if export == nil { try? FileManager.default.removeItem(at:url) } }
            try ProjectPack.save(vm.project,audioURL:nil,to:url)
            let reopened = try ProjectPack.load(Data(contentsOf:url)).0
            check(vm.project == reopened,"exact editable package reopening")
            #if ANIMUSE_RUN_VIDEO
            // Remove the independent offset camera only from this render
            // view to isolate the authored canvas-world layer positions.
            var raster = reopened
            raster.camera = CameraAnimation()
            let raster0 = try SVGHost.pixels(raster,1,256,192)
            let raster1 = try SVGHost.pixels(raster,2,256,192)
            func dominant(_ pixels:[UInt8],_ x:Int,_ y:Int) -> UInt8 { pixels[(y*256+x)*4+2] }
            check(raster0 != raster1 && dominant(raster0,80,52) > 200 &&
                  dominant(raster0,128,96) < 25 && dominant(raster1,128,96) > 50 &&
                  dominant(raster1,80,52) < 25,"independent CPU raster confirms real position plus opacity")
            #endif
            if let export {
                for frame in [24,36,48] {
                    try StandaloneSVG.encode(reopened,time:Double(frame)/24)
                        .write(to:export.appendingPathComponent("wire\(i)-\(frame).svg"))
                }
            }
            vm.undo()
            check(vm.project == p && !vm.history.canUndo,"one undo reverts all four operations")
        }
        setup(.messages,fixture:fixture(cam,camText,["inspect_camera":48]))
        await vm.sendChat(camPrompt); network(2)
        guard let camera = vm.pendingStudioReview else { throw StudioToolSession.Problem.invalid }
        check(camera.proposed.camera.x.value(at:2) == 128 && camera.proposed.camera.y.value(at:2) == 96 &&
              camera.proposed.camera.zoom == p.camera.zoom && camera.proposed.layers == p.layers,"real camera keys, zoom and stage untouched")
        vm.finishStudioReview(camera,apply:true); vm.undo(); check(vm.project == p,"checked camera undo")

        // Transfer one real segment, including a hold, different easing,
        // Bézier handles and an editorial label. Preserve both tails.
        let replayPrompt = "Agent：工具对话：检查所选图层；检查图层《幕布-私有V7》；把第一层第0至24帧的旋转镜像复用到第二层当前帧，幅度80%"
        let replayNames = ["inspect_layer","inspect_layer","replay_layer_rotation"]
        let replayText = "检查图层 SLOT_1；检查图层 SLOT_2；把 SLOT_1 第 0 至 24 帧的旋转镜像复用到 SLOT_2 当前帧，幅度 80%"
        func replayExample(_ numerator:Int,_ denominator:Int) throws -> Project {
            var example = p
            try example.setFrameRate(numerator:numerator,denominator:denominator)
            let rate = example.frameClock
            example.layers[1].pivot = Vec2(210,174)
            var input = Track(), output = Track()
            input.setKey(time:0,value:10.5,easing:.easeIn)
            input.setKey(time:rate.seconds(5),value:-3.5,easing:.bezier,cp1:Vec2(0.2,0.8),cp2:Vec2(0.7,0.9))
            input.setKey(time:rate.seconds(14),value:31.5,easing:.linear)
            input.setKey(time:rate.seconds(15),value:31.5,easing:.easeOut)
            input.setKey(time:rate.seconds(24),value:10.5,easing:.easeInBack)
            input.setKey(time:rate.seconds(25),value:12.5)
            input.keys[2].editorialLabel = .red
            output.setKey(time:rate.seconds(1),value:20)
            output.setKey(time:rate.seconds(21),value:3.75)
            output.setKey(time:rate.seconds(50),value:3.75,easing:.easeOut)
            output.setKey(time:rate.seconds(53),value:-4)
            output.keys[2].editorialLabel = .blue
            example.layers[0].anim.rotation = input
            example.layers[1].anim.rotation = output
            return example
        }
        let replayExample24 = try replayExample(24,1)
        for wire in [StudioDispatch.Wire.completions,.messages,.responses] {
            let same = wire == .messages
            let direction = same ? "同向" : "镜像"
            let prompt = replayPrompt.replacingOccurrences(of:"镜像",with:direction)
            let text = replayText.replacingOccurrences(of:"镜像",with:direction)
            let scene = try replayExample(wire == .responses ? 30000 : 24,wire == .responses ? 1001 : 1)
            setup(wire,fixture:fixture(replayNames,text,["same":same ? 1 : 0]),source:scene)
            let clock = scene.frameClock
            vm.currentTime = clock.seconds(24)
            await vm.sendChat(prompt); network(3)
            guard let review = vm.pendingStudioReview else { throw StudioToolSession.Problem.inconsistent }
            let input = scene.layers[0].anim.rotation, old = scene.layers[1].anim.rotation
            let track = review.proposed.layers[1].anim.rotation
            var restored = review.proposed
            restored.layers[1].anim.rotation = old
            check(restored == scene && vm.project == scene && !vm.history.canUndo &&
                  track.keys.count == old.keys.count+5 && review.summary.contains(where:{ $0.contains(direction) }),
                  "transfer changes only proposed target track, not the document")
            let copies = Array(track.keys.dropFirst(2).prefix(5))
            check(Array(track.keys.prefix(2))+Array(track.keys.suffix(2)) == old.keys &&
                  copies.map(\.time) == [24,29,38,39,48].map({clock.seconds($0)}) &&
                  copies[1].cp1 == input.keys[1].cp1 && copies[1].cp2 == input.keys[1].cp2 &&
                  copies[2].editorialLabel == .red && copies.last?.easing == .linear,
                  "exact timing, local labels, handles and outside key identities")
            check(review.initialTime == clock.seconds(38) || review.initialTime == clock.seconds(39),
                  "review opens inside the actual gesture")
            for halfFrame in 0...120 {
                let t = clock.seconds(halfFrame)/2
                var expected = old.value(at:t)
                if (48...96).contains(halfFrame) {
                    let sample = clock.seconds(halfFrame-48)/2
                    expected += (input.value(at:sample)-10.5)*(same ? 0.8 : -0.8)
                }
                check(abs(track.value(at:t)-expected) < 1e-6,"exact replay including half-frames, hold and both tails")
            }
            vm.finishStudioReview(review,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(reopened == review.proposed && vm.history.undoStack.count == 1,"one editable transfer survives reload")
            vm.undo(); check(vm.project == scene && !vm.history.canUndo,"one replay undo")
            for attack in ["target","partner","replay-first","replay-last","replay-start","replay-sign","percent","approval","index-type","repeat-id"] {
                setup(wire,fixture:fixture(replayNames,replayText,[:],fail:attack,at:2),source:replayExample24)
                await vm.sendChat(replayPrompt); network(3)
                check(vm.project == replayExample24 && vm.pendingStudioReview == nil && !vm.history.canUndo,
                      "untrusted replay argument rejected: "+attack)
            }
        }
        for bad in [replayPrompt+"；隐藏它",replayPrompt.replacingOccurrences(of:"80%",with:"151%"),
                    replayPrompt.replacingOccurrences(of:"0至24",with:"24至0"),
                    replayPrompt.replacingOccurrences(of:"0至24",with:"0至121"),
                    replayPrompt.replacingOccurrences(of:"《幕布-私有V7》",with:"《主角-内部项目V7》"),
                    "只用本机，"+replayPrompt] {
            setup(.messages,fixture:fixture(replayNames,replayText,[:]),source:replayExample24)
            await vm.sendChat(bad); network(0)
            check(vm.project == replayExample24 && vm.pendingStudioReview == nil,"malformed replay not sent")
        }
        for index in 0...8 {
            var example = replayExample24
            switch index {
            case 0: example.layers[1].anim.rotation.setKey(time:1,value:3.75)
            case 1: example.layers[1].anim.rotation.setKey(time:2,value:3.75)
            case 2: example.layers[1].anim.rotation.keys[2].value = 4
            case 3: example.layers[0].anim.rotation.keys[4].value = 0
            case 4: example.layers[0].anim.rotation.keys[1].time += 0.001
            case 5: example.layers[0].anim.rotation.muted = true
            case 6: example.layers[1].anim.rotation.keys[0].motion = .smooth
            case 7: example.layers[1].anim.rotation.setKey(time:1.333,value:3.75)
            default: break
            }
            setup(.responses,fixture:fixture(replayNames,replayText,[:]),source:example)
            if index == 8 { vm.currentTime = 1.01 }
            await vm.sendChat(replayPrompt); network(2)
            check(vm.project == example && vm.pendingStudioReview == nil && !vm.history.canUndo,
                  "reject occupied seams, changing tails, nonreturning and driven motion")
        }
        for stale in [false,true] {
            setup(.responses,fixture:fixture(replayNames,replayText,[:]),source:replayExample24)
            await vm.sendChat(replayPrompt); network(3)
            guard let review = vm.pendingStudioReview else { throw StudioToolSession.Problem.inconsistent }
            if stale { vm.revision += 1 }
            vm.finishStudioReview(review,apply:stale)
            check(vm.project == replayExample24 && !vm.history.canUndo,"no stale or declined replay")
        }

        // Unlike a global move, these acting cues are relative to each
        // individual pivot, even when the parent is already moving.
        let nodPrompt = "Agent：工具对话：检查所选图层；检查图层《幕布-私有V7》；两层错峰点头，顺时针12度，逆时针8度，错开4帧，各24帧"
        let nodNames = ["inspect_layer","inspect_layer","stagger_layer_nods"]
        let nodText = "检查图层 SLOT_1；检查图层 SLOT_2；SLOT_1 转 12 度、SLOT_2 转 -8 度，错峰点头，错开 4 帧，各 24 帧"
        var actors = p
        actors.layers[0].pivot = Vec2(80,64)
        actors.layers[1].pivot = Vec2(210,174)
        actors.layers[0].anim.rotation.setKey(time:0.25,value:1.2)
        actors.layers[0].anim.rotation.setKey(time:0.75,value:3.7)
        actors.layers[0].anim.rotation.keys[1].editorialLabel = .red
        actors.layers[0].parentID = p.layers[2].id
        actors.layers[2].childIDs = [mainID]
        actors.layers[2].anim.x.setKey(time:0,value:0)
        actors.layers[2].anim.x.setKey(time:2,value:10)
        actors.layers[1].anim.x.setKey(time:1.5,value:-4)
        for wire in [StudioDispatch.Wire.completions,.messages,.responses] {
            setup(wire,fixture:fixture(nodNames,nodText,[:]),source:actors)
            await vm.sendChat(nodPrompt); network(3)
            guard let review = vm.pendingStudioReview else { throw StudioToolSession.Problem.inconsistent }
            let peak = wire == .messages ? 12 : 8
            var untouched = review.proposed
            for i in 0...1 {
                let old = actors.layers[i].anim.rotation, track = untouched.layers[i].anim.rotation
                let f = 24+i*4, delta = i == 0 ? 12.0 : -8.0
                let base = old.value(at:1)
                let keys = Array(track.keys.suffix(3))
                let expectedTimes = [f,f+peak,f+24].map { actors.frameClock.seconds($0) }
                check(Array(track.keys.dropLast(3)) == old.keys && keys.map(\.time) == expectedTimes &&
                      keys.map(\.value) == [base,base+delta,base] && keys.allSatisfy({ $0.easing == .easeInOut }),
                      "add three timed keys, retaining earlier labels and fractional rotation")
                for frame in 0...71 {
                    let t = actors.frameClock.seconds(frame)
                    let a = Double(frame-f)/Double(peak), b = Double(f+24-frame)/Double(24-peak)
                    let u = max(0,min(a,b)), v = 1-u
                    let weight = u <= 0.5 ? 4*u*u*u : 1-4*v*v*v
                    check(abs(track.value(at:t)-(old.value(at:t)+delta*weight)) < 1e-8,
                          "relative nod with delay, anchored before and after")
                }
                untouched.layers[i].anim.rotation = old
            }
            check(untouched == actors && vm.project == actors && !vm.history.canUndo && review.plan.actions.count == 4 &&
                  review.summary.contains(where:{ $0.contains("回位") }),"review explicitly returns to rest; rotation tracks only")
            vm.finishStudioReview(review,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(reopened == review.proposed && vm.history.undoStack.count == 1,"paired nod survives reopen")
            vm.undo(); check(vm.project == actors && !vm.history.canUndo,"paired nod undoes atomically")
            for attack in ["partner","target","nod-sign","nod-angle","nod-offset","nod-span","nod-rhythm","approval","repeat-id","index-type"] {
                setup(wire,fixture:fixture(nodNames,nodText,[:],fail:attack,at:2),source:actors)
                await vm.sendChat(nodPrompt); network(3)
                check(vm.pendingStudioReview == nil && vm.project == actors && !vm.history.canUndo,
                      "unauthorized acting tool arguments: "+attack)
            }
        }
        for bad in [nodPrompt+"；隐藏它",nodPrompt.replacingOccurrences(of:"错开4帧",with:"错开0帧"),
                    nodPrompt.replacingOccurrences(of:"顺时针12度",with:"顺时针36度"),
                    nodPrompt.replacingOccurrences(of:"各24帧",with:"各5帧"),
                    nodPrompt.replacingOccurrences(of:"《幕布-私有V7》",with:"《主角-内部项目V7》"),
                    "只用本机，"+nodPrompt] {
            setup(.responses,fixture:fixture(nodNames,nodText,[:]),source:actors)
            await vm.sendChat(bad); network(0)
            check(vm.project == actors && vm.pendingStudioReview == nil,"unscoped nod must not leave device")
        }
        for reason in 0...8 {
            var source = actors
            switch reason {
            case 0: source.layers[0].anim.rotation.setKey(time:1,value:3)
            case 1: source.layers[1].anim.rotation.setKey(time:2.75,value:0)
            case 2: source.layers[1].anim.rotation.isDiscrete = true
            case 3: source.layers[1].anim.rotation.muted = true
            case 4: source.layers[1].anim.scaleX.setKey(time:1.2,value:0.5)
            case 5: source.layers[1].visible = false
            case 6: source.duration = 2
            case 7: break
            default: source.layers[0].anim.opacity.setKey(time:1,value:1)
                source.layers[0].anim.opacity.setKey(time:1.5,value:0)
            }
            setup(.messages,fixture:fixture(nodNames,nodText,[:]),source:source)
            if reason == 7 { vm.currentTime = 1.01 }
            await vm.sendChat(nodPrompt); network(reason == 8 ? 3 : 2)
            check(vm.project == source && vm.pendingStudioReview == nil && !vm.history.canUndo,
                  "no occupied, driven, hidden, truncated, fractional-frame or vanishing nod")
        }
        var actorNTSC = actors
        try actorNTSC.setFrameRate(numerator:30000,denominator:1001)
        let lockedNod = nodPrompt.replacingOccurrences(of:"错峰点头",with:"舒展错峰点头")
        let lockedNodText = nodText.replacingOccurrences(of:"错峰点头",with:"舒展错峰点头")
        for mode in ["decline","stale","nod-unavailable"] {
            setup(.responses,fixture:fixture(nodNames,lockedNodText,["balanced":1],fail:mode,at:2),source:actorNTSC)
            vm.currentTime = actorNTSC.frameClock.seconds(30)
            await vm.sendChat(lockedNod); network(3)
            check((vm.pendingStudioReview != nil) == (mode != "nod-unavailable"),"honor the user-selected timing")
            if let review = vm.pendingStudioReview {
                let times = [34,46,58].map { actorNTSC.frameClock.seconds($0) }
                check(review.proposed.layers[1].anim.rotation.keys.map(\.time) == times,"exact NTSC partner key times")
                if mode == "stale" { vm.revision += 1 }
                vm.finishStudioReview(review,apply:mode == "stale")
            }
            check(vm.project == actorNTSC && !vm.history.canUndo,"declined, obsolete and unoffered nods cannot commit")
        }
        // Six frames is exactly 50ms at 120 Hz. A four-frame rise is
        // unavailable; the provider cannot force a clipped timing profile.
        var fastActors = actors
        try fastActors.setFrameRate(numerator:120,denominator:1)
        let fastNod = nodPrompt.replacingOccurrences(of:"各24帧",with:"各12帧")
        let fastNodText = nodText.replacingOccurrences(of:"各 24 帧",with:"各 12 帧")
        for fail in ["","nod-unavailable"] {
            setup(.completions,fixture:fixture(nodNames,fastNodText,["balanced":1,"span":12],fail:fail,at:2),source:fastActors)
            await vm.sendChat(fastNod); network(3)
            check((vm.pendingStudioReview != nil) == fail.isEmpty,"high-rate inspection removes infeasible rhythm")
            if let review = vm.pendingStudioReview {
                let times = [124,130,136].map { fastActors.frameClock.seconds($0) }
                check(review.proposed.layers[1].anim.rotation.keys.map(\.time) == times,"50ms segments survive")
                vm.finishStudioReview(review,apply:false)
            }
        }
        // A group can rotate as a unit. Its own descendant cannot also be
        // the second target, because it would get both rotation deltas.
        for overlap in [false,true] {
            setup(.responses,fixture:fixture(nodNames,nodText,[:]),source:actors)
            vm.selection = .layer(p.layers[2].id)
            let prompt = overlap ? nodPrompt.replacingOccurrences(of:"《幕布-私有V7》",with:"《主角-内部项目V7》") : nodPrompt
            await vm.sendChat(prompt); network(overlap ? 2 : 3)
            check((vm.pendingStudioReview != nil) != overlap,"group/descendant overlap rejected")
            if let review = vm.pendingStudioReview {
                check(review.proposed.layers[0] == actors.layers[0] &&
                      review.proposed.layers[2].anim.rotation.keys.count == 3,"group transform only")
                vm.finishStudioReview(review,apply:false)
            }
        }

        // The second read discloses viable turns, not positions or sizes.
        // Both native axes on both layers must be authorized in the same draft.
        let fadePrompt = "Agent：工具对话：检查所选图层；检查图层《幕布-私有V7》；两层交叉淡化，持续1秒"
        let fadeNames = ["inspect_layer","inspect_layer","crossfade_layers"]
        let fadeText = "检查图层 SLOT_1；检查图层 SLOT_2；SLOT_1 淡出、SLOT_2 淡入，交叉淡化，持续 1.0 秒"
        var paired = p
        paired.layers[0].anim.opacity.setKey(time:0,value:0.25)
        paired.layers[0].anim.opacity.setKey(time:0.75,value:1)
        paired.layers[1].anim.opacity.setKey(time:0.25,value:0)
        paired.layers[1].anim.x.setKey(time:1.5,value:3)
        for wire in [StudioDispatch.Wire.completions,.messages,.responses] {
            setup(wire,fixture:fixture(fadeNames,fadeText,[:]),source:paired)
            await vm.sendChat(fadePrompt); network(3)
            guard let review = vm.pendingStudioReview else { throw StudioToolSession.Problem.inconsistent }
            let curve:Easing = wire == .messages ? .linear : .easeInOut
            var untouched = review.proposed
            for j in 0...1 {
                let track = untouched.layers[j].anim.opacity, old = paired.layers[j].anim.opacity
                let prior = Array(track.keys.dropLast(2)), new = Array(track.keys.suffix(2))
                check(prior == old.keys && new.map(\.time) == [1,2] && new.first?.easing == curve &&
                      new.map(\.value) == (j == 0 ? [1.0,0.0] : [0.0,1.0]),"shared model curve, preserved original IDs")
                untouched.layers[j].anim.opacity = old
            }
            check(untouched == paired && vm.project == paired && !vm.history.canUndo && review.plan.actions.count == 2,
                  "only the two approved opacity channels differ in the draft")
            for n in 0...240 {
                let time = Double(n)/80, pose = Pose(project:review.proposed,time:time)
                let alpha = pose.effectiveOpacity(review.proposed.layers[0])
                let beta = pose.effectiveOpacity(review.proposed.layers[1])
                if time < 1 {
                    check(alpha == paired.layers[0].anim.opacity.value(at:time) && beta == 0,"no pre-roll damage")
                } else {
                    let u = min(1,time-1)
                    let v = 1-u
                    let cubic:Double = u <= 0.5 ? 4*u*u*u : 1-4*v*v*v
                    let expected = curve == .linear ? u : cubic
                    check(abs(beta-expected) < 1e-8 && abs(alpha+beta-1) < 1e-8,"independent complementary envelope")
                }
            }
            vm.finishStudioReview(review,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(reopened == review.proposed && vm.history.undoStack.count == 1,"editable pair persists, one review")
            vm.undo(); check(vm.project == paired && !vm.history.canUndo,"one undo restores both prior timelines")
            for mismatch in ["partner","target","curve","duration","coordinates","approval","repeat-id","index-type"] {
                setup(wire,fixture:fixture(fadeNames,fadeText,[:],fail:mismatch,at:2),source:paired)
                await vm.sendChat(fadePrompt); network(3)
                check(vm.pendingStudioReview == nil && vm.project == paired && !vm.history.canUndo,
                      "cannot expand opacity authorization: "+mismatch)
            }
        }
        // A newly inserted first key holds backwards: initialize the
        // incoming layer only at zero, never by erasing existing pre-roll.
        setup(.responses,fixture:fixture(fadeNames,fadeText,["empty":1]))
        vm.currentTime = 0
        await vm.sendChat(fadePrompt); network(3)
        guard let fromZero = vm.pendingStudioReview else { throw StudioToolSession.Problem.inconsistent }
        check(fromZero.proposed.layers[1].anim.opacity.keys.map(\.value) == [0,1],"empty incoming layer starts transparent")
        vm.finishStudioReview(fromZero,apply:false)
        check(vm.project == p && !vm.history.canUndo,"decline restores the empty track")
        var ntsc = paired
        try ntsc.setFrameRate(numerator:30000,denominator:1001)
        let origin = ntsc.frameClock.seconds(30)
        setup(.completions,fixture:fixture(fadeNames,fadeText,[:]),source:ntsc)
        vm.currentTime = origin
        await vm.sendChat(fadePrompt); network(3)
        guard let rationalFade = vm.pendingStudioReview else { throw StudioToolSession.Problem.inconsistent }
        for j in 0...1 {
            let times = rationalFade.proposed.layers[j].anim.opacity.keys.suffix(2).map(\.time)
            check(times == [origin,origin+1],"one second is not thirty NTSC frames")
        }
        vm.finishStudioReview(rationalFade,apply:false)
        let forcedPrompt = fadePrompt.replacingOccurrences(of:"交叉淡化",with:"线性交叉淡化")
        let forcedText = fadeText.replacingOccurrences(of:"交叉淡化",with:"线性交叉淡化")
        for mismatch in ["","wrong-curve"] {
            var source = paired
            source.layers[1].anim.opacity.setKey(time:1,value:0,easing:.linear)
            source.layers[1].anim.opacity.keys[1].editorialLabel = .red
            setup(.messages,fixture:fixture(fadeNames,forcedText,["linear":1],fail:mismatch,at:2),source:source)
            await vm.sendChat(forcedPrompt); network(3)
            check((vm.pendingStudioReview != nil) == mismatch.isEmpty,"requested easing must match")
            if let review = vm.pendingStudioReview {
                check(review.proposed.layers[1].anim.opacity.keys[1] == source.layers[1].anim.opacity.keys[1],
                      "reused ordinary boundary keeps ID, interpolation and label")
                vm.revision += 1; vm.finishStudioReview(review,apply:true)
            }
            check(vm.project == source && !vm.history.canUndo,"stale or forged pair never commits")
        }
        for invalid in [fadePrompt+"；隐藏它",fadePrompt.replacingOccurrences(of:"1秒",with:"13秒"),
                        fadePrompt.replacingOccurrences(of:"《幕布-私有V7》",with:"《主角-内部项目V7》"),
                        fadePrompt.replacingOccurrences(of:"检查所选图层；",with:""),"只用本机，"+fadePrompt] {
            setup(.responses,fixture:fixture(fadeNames,fadeText,[:]),source:paired)
            await vm.sendChat(invalid); network(0)
            check(vm.project == paired && vm.pendingStudioReview == nil,"no implicit partner or extra action")
        }
        for reason in 0...8 {
            var source = paired
            switch reason {
            case 0: source = p
            case 1: source.layers[1].visible = false
            case 2: source.layers[1].anim.opacity.setKey(time:2.5,value:0.25)
            case 3: source.layers[1].anim.opacity.isDiscrete = true
            case 4: source.layers[1].anim.opacity.muted = true
            case 5: source.layers[1].anim.opacity.setKey(time:1-5e-9,value:0)
            case 6: source.layers[1].anim.opacity.setKey(time:1,value:0,easing:.easeOutBounce)
            case 7: source.layers[1].anim.opacity.setKey(time:0.9,value:0.1)
            default: source.layers[0].anim.opacity.setKey(time:1,value:1,easing:.linear)
                source.layers[1].anim.opacity.setKey(time:1,value:0,easing:.easeInOut)
            }
            setup(.completions,fixture:fixture(fadeNames,fadeText,[:]),source:source)
            await vm.sendChat(fadePrompt); network(2)
            check(vm.project == source && vm.pendingStudioReview == nil && !vm.history.canUndo,
                  "incompatible tracks fail before the third API call")
        }

        let swapPrompt = "Agent：工具对话：检查所选图层；检查图层《幕布-私有V7》；两层绕行换位，至少相隔8像素，持续1秒"
        let swapNames = ["inspect_layer","inspect_layer","swap_layer_positions"]
        let swapText = "检查图层 SLOT_1；检查图层 SLOT_2；SLOT_1 与 SLOT_2 绕行换位，至少相隔 8 像素，持续 1.0 秒"
        for wire in [StudioDispatch.Wire.completions,.messages,.responses] {
            setup(wire,fixture:fixture(swapNames,swapText,[:]))
            await vm.sendChat(swapPrompt); network(3)
            guard let review = vm.pendingStudioReview else { throw StudioToolSession.Problem.inconsistent }
            var baseline = review.proposed
            for i in 0...1 {
                let anim = baseline.layers[i].anim
                for track in [anim.x,anim.y] {
                    check(track.keys.map(\.time) == [1,1.5,2] && track.keys.allSatisfy({ $0.easing == .easeInOut }),
                          "three editable keys on each channel")
                }
                baseline.layers[i].anim.x = p.layers[i].anim.x
                baseline.layers[i].anim.y = p.layers[i].anim.y
            }
            check(baseline == p && vm.project == p && !vm.history.canUndo && review.plan.actions.count == 4,
                  "atomic exchange writes nothing outside the four position tracks")
            for n in 0...240 {
                let time = Double(n)/80
                let pose = Pose(project:review.proposed,time:time)
                guard let left = EvaluatedFraming.bounds(mainID,pose:pose),
                      let right = EvaluatedFraming.bounds(curtainID,pose:pose) else { throw StudioToolSession.Problem.inconsistent }
                let distance = left.center.distance(to:right.center)
                let clearance = distance - hypot(left.width,left.height)/2 - hypot(right.width,right.height)/2
                check(clearance >= 8 && (left.center+right.center).distance(to:Vec2(290,207)) < 1e-6,
                      "exchange always disjoint and symmetric")
                if n <= 80 || n >= 160 {
                    check(left.center.distance(to:n <= 80 ? Vec2(80,52) : Vec2(210,155)) < 1e-6,
                          "pre-roll is untouched and final positions hold")
                }
                if n == 120 {
                    check((left.center.y > right.center.y) == (wire == .messages),"uses the requested feasible turn")
                }
            }
            vm.finishStudioReview(review,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(reopened == review.proposed && vm.history.undoStack.count == 1,"exchange saves as ordinary curves")
            vm.undo(); check(vm.project == p && !vm.history.canUndo,"one undo for both layers")
            for mismatch in ["partner","target","turn","gap","duration","coordinates","approval","repeat-id","index-type"] {
                setup(wire,fixture:fixture(swapNames,swapText,[:],fail:mismatch,at:2))
                await vm.sendChat(swapPrompt); network(3)
                check(vm.pendingStudioReview == nil && vm.project == p && !vm.history.canUndo,
                      "model may not broaden exchange: "+mismatch)
            }
        }
        var edge = p
        for i in 0...1 {
            let center = Vec2(i == 0 ? 50 : 206,45)
            let art = VectorArt(shapes:[VectorShape(fillHex:"#F34339",commands:Shapes.circle(center:center,r:i == 0 ? 12 : 19))])
            edge.layers[i].art = art; edge.layers[i].bounds = art.bounds; edge.layers[i].pivot = center
        }
        for mismatch in ["","forbidden-turn"] {
            setup(.responses,fixture:fixture(swapNames,swapText,["single":1],fail:mismatch,at:2),source:edge)
            await vm.sendChat(swapPrompt); network(3)
            check((vm.pendingStudioReview != nil) == mismatch.isEmpty,"only the feasible direction may be staged near an edge")
            if let review = vm.pendingStudioReview { vm.finishStudioReview(review,apply:false) }
            check(vm.project == edge && !vm.history.canUndo,"decline or reject the entire exchange")
        }
        for invalid in [swapPrompt+"；隐藏它",swapPrompt.replacingOccurrences(of:"8像素",with:"257像素"),
                        swapPrompt.replacingOccurrences(of:"《幕布-私有V7》",with:"《主角-内部项目V7》"),
                        "只用本机，"+swapPrompt] {
            setup(.responses,fixture:fixture(swapNames,swapText,[:]))
            await vm.sendChat(invalid); network(0)
            check(vm.project == p && vm.pendingStudioReview == nil,"no unscoped, aliased or local-only exchange")
        }
        for reason in 0...3 {
            var blocked = p
            switch reason {
            case 0: blocked.layers[0].anim.x.setKey(time:2.6,value:9)
            case 1: blocked.layers[1].visible = false
            case 2: blocked.canvasWidth = 220
            default: blocked.layers[0].anim.opacity.setKey(time:1,value:1)
                blocked.layers[0].anim.opacity.setKey(time:1.5,value:0)
            }
            setup(.messages,fixture:fixture(swapNames,swapText,[:]),source:blocked)
            await vm.sendChat(swapPrompt); network(reason == 3 ? 3 : 2)
            check(vm.project == blocked && vm.pendingStudioReview == nil && !vm.history.canUndo,
                  "occupied curves, invisible, out of canvas or vanished at the bend: no half exchange")
        }
        setup(.completions,fixture:fixture(swapNames,swapText,[:]))
        await vm.sendChat(swapPrompt); network(3)
        guard let staleSwap = vm.pendingStudioReview else { throw StudioToolSession.Problem.inconsistent }
        vm.revision += 1; vm.finishStudioReview(staleSwap,apply:true)
        check(vm.project == p && !vm.history.canUndo,"stale swap cannot publish one or both layers")

        // Distinct from a single end-pose pan: follow every covered image,
        // preserve everything outside the cue, including other cue IDs.
        let followPrompt = "Agent：工具对话：检查所选图层；检查镜头；镜头跟拍它，留边15%，持续1秒"
        let followNames = ["inspect_layer","inspect_camera","follow_subject"]
        let followText = "检查图层 SLOT_1；检查当前镜头；镜头跟拍 SLOT_1，留边 15%，持续 1.0 秒"
        var traveling = p
        traveling.layers[0].anim.x.setKey(time:1,value:0,easing:.linear)
        traveling.layers[0].anim.x.setKey(time:2,value:96,easing:.linear)
        let followingCue = try SubjectCameraEdit.apply(.set(id:nil,targets:[curtainID],start:2,end:3,
            mode:.frame,margin:0.1,lookAhead:0,smooth:0,blend:0),in:&traveling)
        for wire in [StudioDispatch.Wire.completions,.messages,.responses] {
            setup(wire,fixture:fixture(followNames,followText,[:]),source:traveling)
            await vm.sendChat(followPrompt); network(3)
            guard let review = vm.pendingStudioReview, let cues = review.proposed.camera.subjectCues,
                  cues.count == 2 else { throw StudioToolSession.Problem.inconsistent }
            var baseline = review.proposed
            baseline.camera.subjectCues = traveling.camera.subjectCues
            check(baseline == traveling && vm.project == traveling && review.plan.actions.map(\.preset) == ["subject_camera"] &&
                  cues[0].targets == [mainID] && cues[0].start == 1 && cues[0].end == 2 &&
                  cues[1].id == followingCue && cues[1] == traveling.camera.subjectCues?.first &&
                  !vm.history.canUndo && review.initialTime == 1.5,
                  "review only adds an editable cue, preserving neighbors, art, keys and times")
            for frame in 0..<72 {
                let time = Double(frame)/24
                let camera = Pose(project:review.proposed,time:time).camera
                if (24..<48).contains(frame) {
                    check(abs(camera.center.x-(80+4*Double(frame-24))) < 1e-7 &&
                          abs(camera.center.y-52) < 1e-7 && abs(camera.zoom*26/192-0.70) < 1e-7,
                          "continuous fit at frame \(frame), not endpoint interpolation")
                } else {
                    let prior = Pose(project:traveling,time:time).camera
                    check(camera.center == prior.center && camera.zoom == prior.zoom,
                          "exact unchanged camera outside the half-open follow interval \(frame)")
                }
            }
            vm.finishStudioReview(review,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            check(reopened == review.proposed && vm.history.undoStack.count == 1,"editable follow reopens after one commit")
            vm.undo(); check(vm.project == traveling && !vm.history.canUndo,"undo restores original follow window")
            for mismatch in ["target","duration","in","out","margin","approval","path","repeat-id"] {
                setup(wire,fixture:fixture(followNames,followText,[:],fail:mismatch,at:2),source:traveling)
                await vm.sendChat(followPrompt); network(3)
                check(vm.pendingStudioReview == nil && vm.project == traveling && !vm.history.canUndo,
                      "reject changed tracking authorization: "+mismatch)
            }
        }
        for invalid in [followPrompt+"；隐藏它",followPrompt.replacingOccurrences(of:"15%",with:"41%"),
                        followPrompt.replacingOccurrences(of:"检查镜头；",with:""),"只用本机，"+followPrompt] {
            setup(.responses,fixture:fixture(followNames,followText,[:]),source:traveling)
            await vm.sendChat(invalid); network(0)
            check(vm.pendingStudioReview == nil && vm.project == traveling,"no fallback after invalid or offline request")
        }
        for failure in 0..<4 {
            var source = traveling
            switch failure {
            case 0: source.markers = [Marker(time:1.75,name:"cut")]
            case 1: source.camera.zoom.setKey(time:1.5,value:2)
            case 2:
                _ = try SubjectCameraEdit.apply(.set(id:nil,targets:[curtainID],start:1,end:2,
                        mode:.frame,margin:0.1,lookAhead:0,smooth:0,blend:0),in:&source)
            default:
                source.layers[0].anim.opacity.setKey(time:1,value:1)
                source.layers[0].anim.opacity.setKey(time:1.25,value:0)
                source.layers[0].anim.opacity.setKey(time:1.5,value:1)
            }
            setup(.responses,fixture:fixture(followNames,followText,[:]),source:source)
            await vm.sendChat(followPrompt); network(failure == 3 ? 3 : 2)
            check(vm.project == source && vm.pendingStudioReview == nil && !vm.history.canUndo,
                  "no overlay replacement, hidden interior frame or crossed cut")
        }
        // At a fractional frame rate the API copies exact integer addresses
        // while the comparable native interval uses the same clock as export.
        var fractional = p
        try fractional.setFrameRate(numerator:30_000,denominator:1001)
        setup(.messages,fixture:fixture(followNames,followText,["first":30,"count":30]),source:fractional)
        vm.currentTime = fractional.frameClock.seconds(30)
        await vm.sendChat(followPrompt); network(3)
        guard let fp = vm.pendingStudioReview, let cue = fp.proposed.camera.subjectCues?.first
        else { throw StudioToolSession.Problem.inconsistent }
        check(cue.start == fractional.frameClock.seconds(30) && cue.end == fractional.frameClock.seconds(60),
              "half-open cue boundaries align to rational presentation timestamps")
        for frame in [29,30,59,60] {
            let zoom = Pose(project:fp.proposed,time:fractional.frameClock.seconds(frame)).camera.zoom
            let expected = (30..<60).contains(frame) ? 192.0*0.7/26.0 : 1.0
            check(abs(zoom-expected) < 1e-7,"the exact first frame follows and exact out point returns to baseline")
        }
        vm.finishStudioReview(fp,apply:false)
        check(vm.project == fractional && !vm.history.canUndo,"rational cancel")
        let framing = "Agent：工具对话：检查图层《幕布-私有V7》；检查镜头；把镜头对准它，占画面50%，用时1秒"
        let fitText = "检查图层 SLOT_1；检查当前镜头；镜头对准 SLOT_1，构图占比 50%，用时 1.0 秒"
        let fitNames = ["inspect_layer","inspect_camera","frame_subject"]
        let fitExample = "Agent：工具对话：检查所选图层；检查镜头；把镜头对准它，占画面50%，用时1秒"
        for wire in [StudioDispatch.Wire.completions,.messages,.responses] {
            setup(wire,fixture:fixture(fitNames,fitText,[:]))
            await vm.sendChat(framing); network(3)
            guard let fit = vm.pendingStudioReview else { throw StudioToolSession.Problem.invalid }
            let camera = fit.proposed.camera
            var untouched = fit.proposed; untouched.camera = p.camera
            check(untouched == p && vm.project == p && fit.initialTime == 2 && !vm.history.canUndo &&
                  camera.x.keys.first == p.camera.x.keys.first && camera.y.keys.first == p.camera.y.keys.first &&
                  fit.plan.actions.map(\.preset) == ["camera_move"] && fit.summary.first?.contains("末帧构图 50%") == true,
                  "measured camera-only draft keeps exact previous keys, art, time and timeline")
            for f in 0..<72 {
                let t = Double(f)/24, ease = Easing.easeInOut.apply(max(0,min(1,t-1)))
                let state = Pose(project:fit.proposed,time:t).camera
                check(abs(state.center.x-(80+130*ease)) < 1e-8 && abs(state.center.y-(52+103*ease)) < 1e-8 &&
                      abs(state.zoom-(1+(96.0/40.0-1)*ease)) < 1e-8,"subject camera authored interpolation \(f)")
            }
            vm.finishStudioReview(fit,apply:true)
            check(vm.project == fit.proposed && vm.history.undoStack.count == 1,"subject camera one approved transaction")
            vm.undo(); check(vm.project == p,"framing undo restores exact project")
            for mismatch in ["target","duration","coordinates","zoom","percent","approval","delete","repeat-id"] {
                setup(wire,fixture:fixture(fitNames,fitText,[:],fail:mismatch,at:2))
                await vm.sendChat(framing); network(3)
                check(vm.pendingStudioReview == nil && vm.project == p && !vm.history.canUndo,
                      "reject unmeasured camera argument or tool: "+mismatch)
            }
        }
        setup(.responses,fixture:fixture(fitNames,fitText,[:]))
        vm.currentTime = 0
        await vm.sendChat(framing);network(3)
        guard let reuse = vm.pendingStudioReview else { throw StudioToolSession.Problem.invalid }
        check(reuse.proposed.camera.x.keys.count == 2 && reuse.proposed.camera.x.keys.first == p.camera.x.keys.first &&
              reuse.proposed.camera.y.keys.first == p.camera.y.keys.first && reuse.initialTime == 1,
              "unaltered compatible starting camera keys keep UUIDs")
        vm.finishStudioReview(reuse,apply:false)
        // Move the target, then frame its *destination* within one review.
        let both = "工具对话：检查所选图层；把它移到画布中央用时1秒；检查所选图层；检查镜头；把镜头对准它占画面50%用时1秒"
        setup(.responses,fixture:fixture(["inspect_layer","center_layer"]+fitNames,
              "检查图层 SLOT_1；把 SLOT_1 移到画布中央，持续 1.0 秒；"+fitText,
              ["dx":48,"dy":44,"zoom":96.0/26.0]))
        await vm.sendChat(both);network(5)
        guard let staged = vm.pendingStudioReview else { throw StudioToolSession.Problem.invalid }
        check(staged.proposed.camera.x.value(at:2) == 128 && staged.proposed.camera.y.value(at:2) == 96 &&
              abs(staged.proposed.camera.zoom.value(at:2)-96.0/26.0) < 1e-8 && staged.plan.actions.map(\.preset) == ["raw","camera_move"] &&
              vm.project == p,"camera targets the staged layer endpoint rather than original position")
        vm.finishStudioReview(staged,apply:false); check(vm.project == p && !vm.history.canUndo,"discard compound fit")
        setup(.messages,fixture:fixture(fitNames,fitText,["dx":0,"dy":0,"zoom":96.0/26.0]))
        await vm.sendChat(fitExample);network(3)
        guard let zoomOnly = vm.pendingStudioReview else { throw StudioToolSession.Problem.invalid }
        check(zoomOnly.proposed.camera.x == p.camera.x && zoomOnly.proposed.camera.y == p.camera.y &&
              abs(zoomOnly.proposed.camera.zoom.value(at:2)-96.0/26.0) < 1e-8,"coincident subject changes only zoom")
        vm.finishStudioReview(zoomOnly,apply:false)
        for bad in ["只用本机，"+framing,framing+"；隐藏它",framing.replacingOccurrences(of:"50%",with:"96%"),
                    framing.replacingOccurrences(of:"检查镜头；",with:""),
                    framing.replacingOccurrences(of:"对准它",with:"对准所选图层"),
                    framing.replacingOccurrences(of:"用时1秒",with:"导出视频")] {
            setup(.completions,fixture:fixture(fitNames,fitText,[:]))
            await vm.sendChat(bad);network(0)
            check(vm.project == p && vm.pendingStudioReview == nil && vm.pendingStudioHandoff == nil,
                  "unscoped/unauthorized Agent tool dialogue cannot fall through to model or files")
        }
        // The native vector bounds expand each side by one pixel, even
        // without an outline: union x=67...230, y=39...175 (height wins).
        var grouped = p
        let parentID = p.layers[2].id
        grouped.layers[2].childIDs = [mainID,curtainID]
        grouped.layers[0].parentID = parentID; grouped.layers[1].parentID = parentID
        setup(.completions,fixture:fixture(fitNames,fitText,["dx":68.5,"dy":55,"zoom":96.0/136.0]),source:grouped)
        vm.selection = .layer(parentID)
        await vm.sendChat(fitExample); network(3)
        guard let groupFit = vm.pendingStudioReview else { throw StudioToolSession.Problem.invalid }
        let fitted = Pose(project:groupFit.proposed,time:2).camera
        check(fitted.center == Vec2(148.5,107) && abs(fitted.zoom-96.0/136.0) < 1e-8 &&
              groupFit.proposed.layers == grouped.layers,"fit evaluated group, not its empty rest rectangle")
        vm.finishStudioReview(groupFit,apply:false)
        for failure in 0..<4 {
            var original = p
            switch failure {
            case 0: original.camera.zoom.setKey(time:2.5,value:2)
            case 1: original.layers[1].visible = false
            case 2: original.camera.x.muted = true
            default: break
            }
            setup(.messages,fixture:fixture(fitNames,fitText,[:]),source:original)
            if failure == 3 { vm.currentTime = 2 }
            await vm.sendChat(framing);network(2)
            check(vm.project == original && !vm.history.canUndo && vm.pendingStudioReview == nil,
                  "unfit geometry, no camera tail or no time stops before frame_subject")
        }
        setup(.completions,fixture:fixture(["inspect_layer"],"检查图层 SLOT_1",offsets))
        await vm.sendChat("工具对话：检查所选图层");network(1)
        check(vm.chatMessages.contains(where:{ $0.text.contains("少量工程数值") && $0.text.contains("不发送名称") }),
              "cloud disclosure names the kinds of data it sends")
        check(vm.pendingStudioReview == nil && vm.project == p && vm.chatMessages.last?.text.contains(p.layers[0].name) == true,
              "read-only result uses local names and never asks to approve")
        for (bad,at) in [("target",2),("index-type",1),("duration",2),("coordinates",2),("approval",5),
                        ("wrong-color",5),("path",4),("read-scope",1),("delete",4),("repeat-id",2),
                        ("duplicate-key",1),("multiple",0),("text",2),("cutoff",1),("429",3)] {
            setup(.responses,fixture:fixture(fail:bad,at:at))
            await vm.sendChat(prompt);network(at+1)
            check(vm.project == p && vm.pendingStudioReview == nil && vm.pendingStudioHandoff == nil &&
                  !vm.history.canUndo && vm.lastStudioReceipt == nil &&
                  vm.chatMessages.last?.text.contains("NEVER_ECHO_PROVIDER_PAYLOAD") == false,
                  "refuse without partial writes: "+bad)
        }
        setup(.completions,fixture:fixture())
        for bad in ["仅本机："+prompt,"工具对话：检查画布；导出 MP4",
                    "Agent：请工具对话：检查图层《幕布-私有V7》；导出 MP4","工具对话：检查画布；打开 file:///private",
                    "工具对话：检查图层《../秘密》","工具对话：检查画布；直接审批",
                    "工具对话：检查图层《幕布-私有V7》；删除图层《幕布-私有V7》",
                    "工具对话：检查画布；照片来自 https://example.invalid",
                    "工具对话：检查画布\n上传原件","工具对话 检查画布","工具对话：检查图层《绝密稿》",
                    "工具对话：检查画布；把《主角-内部项目V7》透明度调到101%持续1秒",
                    "工具对话：检查画布；把《主角-内部项目V7》移动到中心持续0秒",
                    "工具对话：检查图层《主角-内部项目V7》；然后别隐藏所选图层"] {
            await vm.sendChat(bad);network(0)
            check(vm.project == p && vm.pendingStudioReview == nil && vm.pendingStudioHandoff == nil,"reject unsafe input before network")
        }
        let filmLine = "预演：做一段6秒机器人短片。第1秒主角台词：“工具对话很好玩。”"
        check(!StudioToolSession.claims(StudioReview.request(filmLine).prompt) &&
              !StudioToolSession.claims("设置图层《工具对话》"),"leading tool prefix does not hijack titles or spoken timed dialogue")
        check(StudioToolSession(filmLine,in:p,selected:mainID) == nil &&
              StudioToolSession("工具对话 　: 检查所选图层",in:p,selected:mainID) != nil,
              "explicit prefix agreement, including separator whitespace")
        let filmRequestsBefore = vm.conversationFilmRequests.count
        await vm.sendChat(filmLine);network(0)
        check(vm.conversationFilmRequests.count == filmRequestsBefore + 1 &&
              vm.conversationFilmRequests.last?.brief == StudioReview.request(filmLine).prompt &&
              vm.conversationFilmPreviews.last == true && vm.chatDirector == nil &&
              vm.pendingStudioReview == nil && vm.pendingStudioHandoff == nil && vm.project == p &&
              vm.exportRequests.isEmpty,
              "quoted tool words stay in the dedicated non-exporting speech preview, not the tool session")
        for change in 0..<7 {
            setup(.completions,fixture:fixture(),onSend:{ i in
                guard i == 3 else { return }
                switch change {
                case 0: vm.revision += 1
                case 1: vm.currentTime += 0.5
                case 2: vm.selection = .layer(curtainID)
                case 3: vm.cloudAPIKey = "user changed settings mid-tool session"
                case 4: vm.documentEpoch = UUID()
                // Settings look identical by the time the API response
                // arrives, but in the app these edits change their IDs.
                case 5:
                    let key = vm.cloudAPIKey
                    vm.cloudAPIKey = "temporary credential"
                    vm.cloudAPIKey = key
                    vm.chatCloudScope = UUID()
                default:
                    let model = vm.cloudModel
                    vm.cloudModel = "temporary model"
                    vm.cloudModel = model
                    vm.filmConfigurationID = UUID()
                }
            })
            await vm.sendChat(prompt);network(4)
            check(vm.pendingStudioReview == nil && vm.project == p && !vm.history.canUndo,"reject drift, no later steps")
        }
        for draft in ["","正在输入新内容"] {
            setup(.messages,fixture:fixture(fail:"cancel",at:4))
            let run = Task { @MainActor in await vm.sendChat(prompt) }
            let previous = Tool26Transport.state?.atSend
            Tool26Transport.state?.atSend = { i in
                previous?(i)
                if i == 4 { vm.chatDraft = draft;run.cancel() }
            }
            await run.value; network(5)
            check(vm.project == p && vm.pendingStudioReview == nil && !vm.history.canUndo &&
                  vm.chatDraft == (draft.isEmpty ? prompt : draft) && vm.chatMessages.last?.text.contains("已停止") == true,
                  "actual cancellation keeps later draft and discards all staged work")
        }
        setup(.messages,fixture:fixture())
        await vm.sendChat(prompt);network(6)
        guard let stale = vm.pendingStudioReview else { throw StudioToolSession.Problem.invalid }
        vm.revision += 1;vm.finishStudioReview(stale,apply:true)
        check(vm.project == p && !vm.history.canUndo,"stale approval makes no edit")
        Tool26Transport.state = nil
        print("Tool dialogue: \(total-start-(failures.count-failed))/\(total-start). Three intercepted APIs, real tool results and native draft; no cloud credentials or iOS SDK.")
    }
}

private enum Tool26Fixture {
    static func project() -> Project {
        var p = Project(name:"Tool sample")
        p.canvasWidth = 256;p.canvasHeight = 192;p.fps = 24;p.duration = 3
        let dot = VectorArt(shapes:[VectorShape(fillHex:"#F34339",commands:Shapes.circle(center:Vec2(80,52),r:12))])
        let target = Layer(name:"主角-内部项目V7",kind:.vector,order:20,art:dot,pivot:dot.bounds.center,bounds:dot.bounds)
        let strip = VectorArt(shapes:[VectorShape(fillHex:"#29D07A",commands:Shapes.circle(center:Vec2(210,155),r:19))])
        let curtain = Layer(name:"幕布-私有V7",kind:.vector,order:10,art:strip,pivot:strip.bounds.center,bounds:strip.bounds)
        let unnamed = Layer(name:"private/output.mov",kind:.group,order:30,tags:["NEVER_SEND_THIS_NOTE"])
        p.layers = [target,curtain,unnamed]
        p.camera.useTrackCenter = false; // non-empty tracks are active even if legacy flag is unset
        p.camera.x.defaultValue = 80;p.camera.y.defaultValue = 52
        p.camera.x.setKey(time:0,value:80);p.camera.y.setKey(time:0,value:52)
        return p
    }
}
#endif
