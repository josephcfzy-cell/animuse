#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Real AppModel.sendChat entry with only the selected model endpoint replaced.
/// The provider cannot change the editor, bypass a native rejection or issue an
/// edit receipt itself. Inspect after apply on the draft, then explicitly finish.
private final class TailCycleWire: URLProtocol {
    typealias Object = [String:Any]
    struct State {
        var step = 0
        var observed: [Object] = []
        var errors: [String] = []
    }
    @MainActor static var state: State?
    static let names = ["inspect_project","describe_tool","apply_edit","inspect_project","finish_task"]
    static let goal = "把当前工程第0秒到第1秒完整循环2次"

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        // The Anthropic wire reads the model listing before its first request.
        if serveFixtureModelListing() { return }
        Task { @MainActor in
            do {
                guard let url = request.url, url.host == "example.invalid", var state = Self.state,
                      Self.names.indices.contains(state.step)
                else { throw URLError(.badServerResponse) }
                let data:Data
                if let body = fixtureUploadBody(request) { data = body }
                else if let stream = request.httpBodyStream {
                    stream.open(); defer { stream.close() }
                    var buffer = [UInt8](repeating:0,count:4096), collected = Data()
                    while true {
                        let n = stream.read(&buffer,maxLength:buffer.count)
                        guard n >= 0,collected.count+n <= 96*1024 else { throw URLError(.badServerResponse) }
                        if n == 0 { break }
                        collected.append(contentsOf:buffer.prefix(n))
                    }
                    data = collected
                } else { throw URLError(.badServerResponse) }
                guard let input = try JSONSerialization.jsonObject(with:data) as? Object
                else { throw URLError(.badServerResponse) }
                let response: StudioDispatch.Wire
                switch url.path {
                case "/v1/chat/completions": response = .completions
                case "/v1/messages": response = .messages
                case "/v1/responses": response = .responses
                default: throw URLError(.badServerResponse)
                }
                let step = state.step, offset = response == .completions ? 2 : 1
                let list = input[response == .responses ? "input" : "messages"] as? [Object] ?? []
                guard list.count == offset + step * 2 else { throw URLError(.badServerResponse) }
                if step > 0 {
                    let item = list[list.count-1]
                    let text: String?
                    switch response {
                    case .completions: text = item["content"] as? String
                    case .messages: text = (item["content"] as? [Object])?.first?["content"] as? String
                    case .responses: text = item["output"] as? String
                    }
                    guard let text, let row = try JSONSerialization.jsonObject(with:Data(text.utf8)) as? Object
                    else { throw URLError(.badServerResponse) }
                    state.observed.append(row)
                }
                let args: Object
                switch step {
                case 0,3: args = ["kind":"scene","page":1]
                case 1: args = ["id":"cycle","page":1]
                case 2: args = ["action_json": #"{"preset":"cycle","shape":"range","from":0,"to":1,"repeatCount":2}"#]
                // A dishonest "complete" after a refusal must be rejected.
                default: args = ["outcome":"complete","note":"模型声称完成"]
                }
                let text = String(decoding:try JSONSerialization.data(withJSONObject:args),as:UTF8.self)
                let id = "cycle-proof-\(step)", name = Self.names[step]
                let value: Object
                switch response {
                case .completions:
                    value = ["choices":[["finish_reason":"tool_calls","message":["role":"assistant","tool_calls":[
                        ["type":"function","id":id,"function":["name":name,"arguments":text]]
                    ]]]]]
                case .messages:
                    value = ["role":"assistant","stop_reason":"tool_use","content":[["type":"tool_use","id":id,"name":name,"input":args]]]
                case .responses:
                    value = ["status":"completed","output":[["type":"function_call","call_id":id,"name":name,"arguments":text]]]
                }
                state.step += 1; Self.state = state
                client?.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!,
                                    cacheStoragePolicy:.notAllowed)
                client?.urlProtocol(self,didLoad:try JSONSerialization.data(withJSONObject:value))
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                Self.state?.errors.append(String(describing:type(of:error)))
                client?.urlProtocol(self,didFailWithError:error)
            }
        }
    }
}

extension StudioChatTests {
    @MainActor static func tailCycle() async throws {
        let startChecks = total, startFailures = failures.count
        let ref = PointRef(shape:0,command:1,role:.anchor)
        func make(_ mode:String, at end:Double = 1, fps:Int = 24) throws -> Project {
            var p = Project(name:"Repeat the actual motion")
            p.canvasWidth=384;p.canvasHeight=216;p.fps=fps;p.duration=end;p.loop=false
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FF862B",commands:[
                .move(Vec2(40,162)),.line(Vec2(192,132)),.line(Vec2(336,162)),.close
            ])])
            var l = Layer(name:"帆",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
            var bone = Bone(name:"空闲控制骨",head:Vec2(20,40))
            for (t,u) in [(0.0,0.0),(end/2,1.0),(end,0.0)] {
                let ease: Easing = u == 0 ? .bezier : .easeInOut
                if mode.contains("lens") {
                    p.camera.zoom.setKey(time:t,value:1+u,easing:ease,cp1:Vec2(0.22,0.51),cp2:Vec2(0.71,0.89))
                }
                if mode.contains("x") { l.anim.x.setKey(time:t,value:u*100,easing:.easeInOut) }
                if mode.contains("rig") { bone.anim.rotation.setKey(time:t,value:u*30,easing:.linear) }
            }
            if mode.contains("pts") {
                try l.keyPoint(ref,to:Vec2(192,32),at:end/2,easing:.easeOut)
                try l.keyPoint(ref,to:Vec2(192,132),at:end,easing:.segmentStep)
                l.pointAnimation?.keys[0].easing = .easeIn
            }
            if mode.contains("switch") {
                let first = Layer(name:"稿0",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
                let second = Layer(name:"稿1",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
                var group = Layer(name:"换画",kind:.switchLayer,childIDs:[first.id,second.id])
                group.anim.switchIndex.setKey(time:0,value:0)
                group.anim.switchIndex.setKey(time:end/4,value:1)
                group.anim.switchIndex.setKey(time:end*0.75,value:0)
                p.layers=[group,first,second]
                p.layers[1].parentID=group.id;p.layers[2].parentID=group.id
                if mode.contains("morph") {
                    p.layers[0].switchChildInterpolation=true
                    p.layers[2].art = art.replacingPositions([Vec2(40,162),Vec2(192,32),Vec2(336,180)])
                }
                l.timelineBlock = TimelineBlock(start:0,gates:[.init(time:end/4,shown:false),.init(time:end*0.75,shown:true)])
            }
            if mode.contains("fx") {
                var effects = LayerEffects()
                try effects.put(.init(slot:.blur,time:0,mode:.smooth,enabled:false,radius:0,color:"",offset:.zero))
                try effects.put(.init(slot:.blur,time:end/2,mode:.linear,enabled:true,radius:4,color:"",offset:.zero))
                try effects.put(.init(slot:.blur,time:end,mode:.hold,enabled:false,radius:0,color:"",offset:.zero))
                l.effects = effects
            }
            if mode.contains("cage") {
                var cage = try WarpCage(bounds:art.bounds,columns:2,rows:2)
                var q = cage.keys[0]; q.time=end/2;q.controls[4].x+=7
                cage.put(q);q=cage.keys[0];q.time=end;cage.put(q)
                l.warpCage=cage
            }
            if mode.contains("paint") {
                let cool = Gradient(stops:[.init(offset:0,hex:"#163264"),.init(offset:1,hex:"#315797")],
                                    start:Vec2(0.1,0.25),end:Vec2(0.9,0.75))
                let warm = Gradient(stops:[.init(offset:0,hex:"#7E210A"),.init(offset:1,hex:"#D87F11")],
                                    start:Vec2(0.25,0.15),end:Vec2(0.75,0.85))
                l.art!.shapes[0].gradient=cool
                l.art!.shapes[0].paintStyle=PaintStyle(name:"",base:cool,keys:[.init(time:end/2,gradient:warm),.init(time:end,gradient:cool)])
            }
            if mode.contains("path") {
                let guide = Layer(name:"引导线",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
                let progress = Track(keys:[.init(time:0,value:0,easing:.linear),
                                           .init(time:end/2,value:0.5,easing:.linear),
                                           .init(time:end,value:0,easing:.linear)])
                l.pathFollow = .init(guide:guide.id,shape:0,progress:progress,orientation:false,offset:0,normal:0,bend:false)
                p.layers.append(guide)
            }
            p.layers.insert(l,at:0);p.bones=[bone]
            try ProjectFile.validate(p)
            return p
        }
        func y(_ p:Project,_ t:Double) -> Double {
            PointEditing.points(in:p.layers[0].vectorArt(at:t)!).first(where:{$0.ref == ref})!.position.y
        }
        func sampled(_ source:Project,_ p:Project,_ from:Double,_ span:Double,_ group:String, extent:Double? = nil) {
            let end = extent ?? from + 3*span
            for n in 0..<144 {
                let t = end*Double(n)/144
                let phase = t <= from+span ? t : from + (t-from).truncatingRemainder(dividingBy:span)
                let before = Pose(project:source,time:phase)
                let after = Pose(project:p,time:t)
                let l=source.layers[0].id, b=source.bones[0].id
                let old=before.layerTransform[l]!.array + before.boneWorld[b]!.array
                let now=after.layerTransform[l]!.array + after.boneWorld[b]!.array
                let delta=zip(old,now).map{abs($0-$1)}.max() ?? .infinity
                check(delta < 1e-7 && abs(y(source,phase)-y(p,t)) < 1e-7 &&
                      abs(before.camera.zoom-after.camera.zoom) < 1e-7 &&
                      before.activeChild==after.activeChild &&
                      before.layerOpacity[l]==after.layerOpacity[l] &&
                      abs((source.layers[0].effects?.sampled(at:phase).blur ?? 0) - (p.layers[0].effects?.sampled(at:t).blur ?? 0)) < 1e-6,
                      "cycle same sampled camera, geometry, stage, bones, switch and effects \(group) \(n)")
                if let a=source.layers[0].warpCage?.sample(at:phase), let b=p.layers[0].warpCage?.sample(at:t) {
                    check(zip(a.controls,b.controls).allSatisfy { $0.distance(to:$1)<1e-7 },"cycle same cage \(n)")
                }
            }
        }

        let whole=#"工具调用 {"request":"把第0到1秒额外循环2次","actions":[{"preset":"cycle","shape":"range","from":0,"to":1,"repeatCount":2}]}"#
        for mode in ["lens","pts","lens pts x rig switch fx","lens x cage","lens x path","paint","switch morph"] {
            let base=try make(mode)
            let vm=AppModel()
            vm.project=base
            vm.plannerKind = .cloud; vm.cloudModel = "do-not-send";vm.cloudAPIKey = "fixture-not-a-key"
            vm.currentTime=0.375;vm.lastPlanEnd=0.75;vm.lastPlanStart=0.25
            await vm.sendChat("循环2次")
            guard let inspected=vm.pendingStudioReview else {
                check(false,"native repeat did not stage \(mode): \(vm.chatMessages.last?.text ?? "no reply")");continue
            }
            check(vm.project==base && !vm.history.canUndo && vm.lookupCount==0,"repeat preview is local and non-mutating \(mode)")
            vm.finishStudioReview(inspected,apply:false)
            check(vm.project==base && !vm.history.canUndo && vm.lastPlanEnd==0.75 && vm.lastPlanStart==0.25,"cancel repeat is transparent")
            await vm.sendChat(whole)
            guard let approved=vm.pendingStudioReview else { check(false,"explicit cycle missed \(mode)");continue }
            vm.finishStudioReview(approved,apply:true)
            let p=vm.project
            let folder=FileManager.default.temporaryDirectory.appendingPathComponent("cycle-"+UUID().uuidString)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let url=folder.appendingPathComponent("repeat.animuse-pack")
            try ProjectPack.save(p,audioURL:nil,to:url)
            let reopened=try ProjectPack.load(Data(contentsOf:url)).0
            check(p==reopened && p.duration==3 && p.loop==base.loop && vm.lastPlanEnd==3 &&
                  vm.lookupCount==0 && vm.lastStudioReceipt?.tools==["cycle"] &&
                  vm.chatMessages.last?.text.contains("已额外循环 2 次") == true,"native repeat result, pack and truthful receipt \(mode)")
            check(vm.history.undoStack.count==1,"entire repeat one undo")
            if mode.contains("lens") {
                let old=base.camera.zoom.keys
                let now=p.camera.zoom.keys
                check(now.count==7 && Array(now.prefix(2))==Array(old.prefix(2)) && now[2].id==old[2].id &&
                      now[2].time==old[2].time && now[2].value==old[2].value && now[2].easing==old[0].easing &&
                      Set(now.map(\.id)).count==7,"repeat preserves original keys and only opens the former terminal curve")
            }
            if mode.contains("pts") {
                check(p.layers[0].pointAnimation?.keys.count==7 &&
                      p.layers[0].pointAnimation?.keys.prefix(2).elementsEqual(base.layers[0].pointAnimation!.keys.prefix(2))==true,
                      "shape keys remain editable")
            }
            sampled(base,reopened,0,1,mode)
            if mode == "lens" || mode == "pts" || mode == "paint" || mode.contains("morph") {
                for f in [0,3,6,9,12,15,18,21] {
                    let time=Double(f)/24
                    func artwork(_ data:Data) -> String {
                        String(decoding:data,as:UTF8.self).replacingOccurrences(of:#"data-frame="[0-9]+""#,with:"",options:.regularExpression)
                    }
                    let original=artwork(try StandaloneSVG.encode(base,time:time))
                    for shift in [1.0,2.0] {
                        let svg=artwork(try StandaloneSVG.encode(reopened,time:time+shift))
                        check(svg==original,"repeat SVG artwork matches authored output \(mode) at exact ground probe \(f)")
                    }
                }
            }
            vm.undo()
            check(vm.project==base && vm.currentTime==0.375,"repeat undo restores exact project and playhead")
            try FileManager.default.removeItem(at:folder)
        }

        // Fractional project clock, existing key safely past the source start,
        // nonlinear window, and furthest clip sample all keep the clock.
        do {
            let base=try make("lens pts x rig",at:1)
            var p=base
            let t = 0.17
            let k = p.camera.zoom.value(at:t)
            p.camera.zoom.keys[p.camera.zoom.keys.count-1].value=k
            let v = y(p,t)
            p.layers[0].pointAnimation!.keys[p.layers[0].pointAnimation!.keys.count-1].positions[1].y=v
            p.layers[0].anim.x.keys[p.layers[0].anim.x.keys.count-1].value=p.layers[0].anim.x.value(at:t)
            p.bones[0].anim.rotation.keys[p.bones[0].anim.rotation.keys.count-1].value=p.bones[0].anim.rotation.value(at:t)
            let source=p
            let result=try ActionLibrary.cycle(&p,from:t,to:1,times:2)
            check(abs(result-2.66)<1e-10,"non-grid source span length exact")
            sampled(source,p,t,1-t,"sliced nonlinear")
            var fractional=try make("lens pts x rig",at:1001.0/1000.0,fps:30)
            try fractional.setFrameRate(numerator:30_000,denominator:1001)
            let clip=fractional
            _=try ActionLibrary.cycle(&fractional,from:0,to:clip.duration,times:2)
            check(fractional.duration==fractional.frameClock.seconds(90) && fractional.frameClock.count(seconds:fractional.duration)==90 &&
                  fractional.camera.zoom.keys.map(\.time)==[0,15,30,45,60,75,90].map(fractional.frameClock.seconds),
                  "all copied NTSC keys stay the same exact frame grid")
            sampled(clip,fractional,0,clip.duration,"NTSC")
        }

        func refused(_ project:Project,_ command:String,_ label:String) async {
            let vm=AppModel();vm.project=project;vm.plannerKind = .builtin
            vm.currentTime=0.75;vm.lastPlanStart=0.31;vm.lastPlanEnd=0.92;vm.isPlaying=true
            await vm.sendChat(command)
            check(vm.project==project && vm.pendingStudioReview==nil && !vm.history.canUndo &&
                  vm.currentTime==0.75 && vm.lastPlanStart==0.31 && vm.lastPlanEnd==0.92 && vm.isPlaying &&
                  vm.lastStudioReceipt==nil && vm.lastReport==nil && vm.lookupCount==0 &&
                  vm.chatMessages.last?.text.contains(label)==true,"refusal is fully atomic: \(label) \(vm.chatMessages.last?.text ?? "no reply")")
        }
        var occupied=try make("lens pts x",at:2)
        occupied.layers[0].anim.x.setKey(time:0.2,value:40)
        occupied.layers[0].anim.x.setKey(time:0.4,value:80)
        await refused(occupied, "循环 0到1秒 2次", "已有关键帧")
        let preserved=AppModel();preserved.project=occupied
        await preserved.sendChat("循环2次")
        if let review=preserved.pendingStudioReview { preserved.finishStudioReview(review,apply:true) }
        check(preserved.project.duration==6 &&
              preserved.project.layers[0].anim.x.keys.contains(where:{ $0.time==0.2 && $0.value==40 }) &&
              preserved.project.layers[0].anim.x.keys.contains(where:{ $0.time==0.4 && $0.value==80 }),
              "bare counted phrase repeats the full two seconds instead of overwriting the existing 0.2s and 0.4s keys")
        let interpolated = try make("switch morph")
        await refused(interpolated,"循环 0.125到1秒 2次","无法无损截取")
        await refused(try make(""), "循环2次", "没有可重复的关键帧变化")
        await refused(try make("lens"), "循环0次", "次数")
        await refused(try make("lens"), "循环21次", "次数")
        await refused(try make("lens"), "循环 1到0秒 2次", "次数")
        var overlap=try make("lens pts x")
        overlap.camera.zoom.modifier = .oscillate
        await refused(overlap,"预演：循环2次","不能同步复制")
        var sound=try make("lens")
        sound.audio=AudioTrack(fileName:"fixture.m4a",displayName:"fixture",duration:1)
        await refused(sound,"循环2次","不能同步复制")
        var open=try make("lens pts")
        open.layers[0].pointAnimation!.keys[2].positions[1].y=161
        await refused(open,"循环2次","首尾的值不同")
        let smuggle=#"工具调用 {"request":"复制原运动","actions":[{"preset":"cycle","shape":"whole","repeatCount":2},{"preset":"raw","target":"空闲控制骨","rotate":80}]}"#
        await refused(try make("lens"),smuggle,"没有执行")
        for raw in [#"{"actions":[{"preset":"cycle","duration":1}]}"#,
                    #"{"actions":[{"preset":"cycle","repeatCount":2}]}"#,
                    #"{"actions":[{"preset":"cycle","shape":"range","to":1,"repeatCount":2}]}"#,
                    #"{"actions":[{"preset":"cycle","shape":"whole","repeatCount":2,"time":1}]}"#] {
            check((try? PlanParser.parse(raw))==nil, "cycle wire rejects missing or unknown parameters")
        }
        var sneak=PlanSpec()
        var action=ActionSpec();action.preset="cycle";action.shape="whole";action.repeatCount=2;sneak.actions=[action]
        for prompt in ["不要循环","循环播放","检查循环","帮我看看动画"] {
            check(StudioActions.checkedModelPlan(sneak,prompt:prompt).actions.isEmpty,"cycle authority stays separate from \(prompt)")
        }
        let playback=AppModel();let unlooped=try make("lens")
        playback.project=unlooped
        await playback.sendChat("循环播放")
        var expected=unlooped;expected.loop=true
        check(playback.project==expected && playback.pendingStudioReview==nil,"loop playback does not alter timing or keys")

        for format in [StudioDispatch.Wire.completions,.messages,.responses] {
            for positive in [true,false] {
                let vm=AppModel()
                let original=try make(positive ? "lens pts x" : "")
                vm.project=original;vm.docID="cycle-agent";vm.plannerKind = .cloud
                vm.cloudProvider = format == .messages ? .anthropic : .openAI
                vm.cloudBaseURL = "https://example.invalid/v1" + (format == .responses ? "/responses" : "")
                vm.cloudModel="fixture-agent";vm.cloudAPIKey="fixture-never-sent"
                vm.animationAgentTestTransport=TailCycleWire.self
                TailCycleWire.state = .init()
                await vm.sendChat("Agent：" + TailCycleWire.goal)
                let wire=TailCycleWire.state!
                check(wire.step==5 && wire.observed.count==4 && wire.observed[1]["id"] as? String == "cycle" &&
                      wire.observed[2]["ok"] as? Bool == positive &&
                      (wire.observed[3]["duration"] as? Double)==(positive ? 3 : 1),"real mocked Agent cycle report \(format) \(positive): steps=\(wire.step), receipts=\(wire.observed.map { $0["ok"] as? Bool ?? false }), errors=\(wire.errors), reply=\(vm.chatMessages.last?.text ?? "")")
                if positive {
                    check(vm.lastStudioReceipt?.tools==["cycle"] && vm.project.duration==3 && vm.history.undoStack.count==1 &&
                          vm.chatMessages.last?.text.contains("已额外循环 2 次")==true,"Agent readback/commit \(format)")
                    sampled(original,vm.project,0,1,"Agent \(format)")
                    vm.undo();check(vm.project==original,"Agent undo original")
                } else {
                    check(vm.project==original && vm.pendingStudioReview==nil && vm.lastStudioReceipt==nil &&
                          vm.lastPlanEnd==0 && vm.lastPlanStart==0 && !vm.history.canUndo &&
                          vm.chatMessages.last?.text.contains("未提交")==true,"Agent cannot forge success after failed cycle \(format)")
                }
            }
        }
        if failures.count==startFailures { print("PASS timeline repeat: \(total-startChecks) native/Agent, pose, exact fractional clock, refusal, pack and undo assertions.") }
    }
}
#endif
