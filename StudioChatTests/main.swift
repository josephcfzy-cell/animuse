import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// No live endpoint, no real API key. Exercise both production wire formats and the same chat
// decoder + atomic transaction used by AppModel.generateAnimation. Apple UI is a separate test.
private final class StudioTransport: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        if serveFixtureModelListing() { return }
        guard let url = request.url, url.host == "example.invalid", request.httpMethod == "POST",
              let client else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        var actions = """
        {"title":"表演和运镜","actions":[
          {"preset":"raw","target":"spine","start":0,"duration":0.5,"rotate":20},
          {"preset":"follow_through","target":"spine","switchTo":"head","value":3,"intensity":0.5,"duration":1.5},
          {"preset":"camera_move","moveX":80,"moveY":-12,"duration":1.5,"value":1.25,"ease":"linear"},
          {"preset":"freeze_keys","shape":"camera","start":0.75}
        ]}
        """
        if url.path.contains("/craft-r04-live26/") { actions = LiveTargetFixture.wire }
        else if url.path.contains("/continuity11/") { actions = StudioChatTests.continuityWire }
        else if url.path.contains("/t09/") { actions = StudioChatTests.segmentWire }
        else if url.path.contains("/t09motion/") { actions = StudioChatTests.motionWire20 }
        else if url.path.contains("/t09stagger/") { actions = StudioChatTests.staggerWire }
        else if url.path.contains("/effect21/") { actions = LayerEffectFixture.wire }
        else if url.path.contains("/pressure19/") { actions = StudioChatTests.freehand19Wire }
        else if url.path.contains("/hold18/") { actions = StudioChatTests.holdFrames18Wire }
        else if url.path.contains("/continuity12-") { actions = StudioChatTests.continuity12Reply(request) }
        else if url.path.contains("/action12-") { actions = StudioChatTests.action12Reply(request) }
        else if url.path.contains("/qc14/") { actions = StudioChatTests.qcWire }
        else if url.path.contains("/depth20/") { actions = MeshDepthFixture.wire }
        else if url.path.contains("/project-camera19/") { actions = ProjectCameraFixture.wire }
        else if url.path.contains("/point-rig13/") { actions = StudioChatTests.pointRigWire }
        else if url.path.contains("/timeline11-") { actions = StudioChatTests.timeline11Reply(request) }
        else if url.path.contains("/files-") { actions = StudioChatTests.fileDeskReply(request) }
        else if url.path.contains("/render11-") { actions = StudioChatTests.render11Reply(request) }
        else if url.path.contains("/media11-") { actions = StudioChatTests.media11Reply(request) }
        else if url.path.contains("/sound11-") { actions = StudioChatTests.sound11Reply(request) }
        else if url.path.contains("/perform-") { actions = StudioChatTests.performanceReply(request) }
        else if url.path.contains("/director-") { actions = StudioChatTests.directorReply(request) }
        else if url.path.contains("/desk-bind/") { actions = #"[{"preset":"editor_desk","shape":"bind","target":"nextKey","hint":"cmd+shift+r"}]"# }
        else if url.path.contains("/dynamic-") { actions = StudioChatTests.dynamicReply(request) }
        else if url.path.contains("/editorial-") { actions = StudioChatTests.editorialReply(request) }
        else if url.path.contains("/workspace-") { actions = StudioChatTests.workspaceReply(request) }
        else if url.path.contains("/craft-") { actions = StudioChatTests.craftReply(request) }
        else if url.path.contains("/stages-") { actions = StudioChatTests.stageReply(request) }
        else if url.path.contains("/suite-art/") {
            actions = StudioChatTests.suiteArt
        } else if url.path.contains("/suite-scene/") {
            actions = StudioChatTests.suiteScene
        } else if url.path.contains("/suite-marquee17/") {
            actions = "{\"actions\":[" + MarqueeFixture.json + "]}"
        } else if url.path.contains("/suite-fake/") {
            actions = #"[{"preset":"studio_tool","shape":"frames","target":"jpg","hint":"still"}]"#
        } else if url.path.contains("/setup/") {
            actions = """
            {"title":"沿路径切换并移焦","actions":[
              {"preset":"rig_set","target":"主角","switchTo":"正面,侧面,背面"},
              {"preset":"rig_cut","target":"主角","switchTo":"侧面","start":1},
              {"preset":"plane_depth","target":"塔","value":20},
              {"preset":"multiplane","shape":"aperture","value":12},
              {"preset":"rack_focus","from":5,"target":"塔","duration":2,"ease":"linear"},
              {"preset":"follow_path","target":"星星","switchTo":"stroke 1","duration":2,"hint":"tangent","ease":"linear"}
            ]}
            """
        } else if url.path.contains("/editor/") {
            actions = """
            {"actions":[
              {"preset":"point_key","target":"stroke_1","from":0,"to":1,"shape":"anchor","moveY":36,"start":1},
              {"preset":"cel_layer","target":"飞线"},
              {"preset":"cel_stamp","target":"飞线","shape":"capture","switchTo":"stroke_1","start":1},
              {"preset":"link_action","target":"偏头","text":"回眸","start":2,"duration":2,"repeatCount":2},
              {"preset":"comp_save","target":"只看飞线","switchTo":"飞线"},
              {"preset":"comp_apply","target":"只看飞线"},
              {"preset":"audio_clip","target":"1","shape":"gain","value":0.6},
              {"preset":"comp_restore"}
            ]}
            """
        } else if url.path.contains("/production/") {
            actions = #"""
            {"actions":[
                {"preset":"liquid_shape","target":"窗","from":1,"shape":"subtract"},
                {"preset":"liquid_move","target":"窗","from":1,"shape":"key","start":1,"moveX":16},
                {"preset":"cel_layer","target":"甲"},
                {"preset":"cel_layer","target":"乙"},
                {"preset":"x_sheet","target":"甲,乙","from":12,"to":8,"shape":"blank"},
                {"preset":"copy_sheet","target":"甲,乙","from":12,"to":8,"switchTo":"36"},
                {"preset":"key_label","shape":"camera","target":"camera","switchTo":"zoom","from":1,"hint":"blue"},
                {"preset":"channel_mute","shape":"camera","target":"camera","switchTo":"zoom","hint":"mute"}
            ]}
            """#
        } else if url.path.contains("/pro-studio/") {
            actions = ##"""
            {"actions":[
                {"preset":"camera3d","shape":"key","switchTo":"orbitYaw","value":0,"ease":"linear"},
                {"preset":"camera3d","shape":"key","switchTo":"orbitYaw","value":30,"start":2},
                {"preset":"guide_line","shape":"grid16","text":"轨道","from":12,"to":25,"moveX":72,"moveY":130,"color":"#8A70FE","value":4},
                {"preset":"ik_chain","target":"尾尖","value":3},
                {"preset":"ik_key","target":"尾尖","shape":"both","x":170,"y":140,"value":1,"start":1},
                {"preset":"ik_retarget","target":"尾尖","shape":"new","start":2},
                {"preset":"point_group","target":"窗","from":0,"shape":"key","switchTo":"0,1","moveX":8,"moveY":-3,"start":1},
                {"preset":"face_demo","target":"校准动作","start":0.5}
            ]}
            """##
        } else if url.path.contains("/animated17/") {
            let ext = ["gif","apng","webp"].first { url.path.contains("/" + $0 + "/") } ?? "bad"
            actions = #"[{"preset":"export","shape":"\#(ext)"}]"#
        } else if url.path.contains("/psd14/") {
            actions = #"[{"preset":"export","shape":"psd","text":"range","from":2,"to":5,"hint":"psd16"}]"#
        } else if url.path.contains("/sequence/") {
            actions = #"[{"preset":"export","shape":"exr","target":"acescg","hint":"float32","text":"allComps"}]"#
        } else if url.path.contains("/track-window/") {
            actions = #"[{"preset":"track_motion","target":"星星","switchTo":"序列","shape":"pin","from":0.2,"to":0.24,"moveX":0.5,"moveY":0.44,"value":3,"side":"frames:1:43"}]"#
        } else if url.path.contains("/track14/") {
            actions = #"[{"preset":"track_motion","target":"星星","switchTo":"序列","shape":"pin","from":0.2,"to":0.24,"moveX":0.5,"moveY":0.44,"value":3}]"#
        } else if url.path.contains("/track/") {
            actions = #"[{"preset":"track_motion","target":"星星","switchTo":"片段","from":0.25,"to":0.48}]"#
        } else if url.path.contains("/unexpected/") {
            actions = #"[{"preset":"export","shape":"mp4"}]"#
        }
        let envelope: [String: Any] = url.path.hasSuffix("/messages")
            ? ["content": [["type":"text", "text": actions]]]
            : ["choices": [["message": ["content": actions]]]]
        let data = try! JSONSerialization.data(withJSONObject: envelope)
        let reply = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: data)
        client.urlProtocolDidFinishLoading(self)
    }
}

#if compiler(>=6.2)
/// Runs the harness's async jobs on threads with a generous stack.
private final class RoomyExecutor: TaskExecutor, @unchecked Sendable {
    private let lock = NSLock()
    private var jobs: [UnownedJob] = []
    private let signal = DispatchSemaphore(value: 0)

    init(width: Int = max(4, ProcessInfo.processInfo.activeProcessorCount), stack: Int = 64 << 20) {
        for _ in 0..<width {
            let thread = Thread { [self] in
                while true {
                    signal.wait()
                    lock.lock()
                    let job = jobs.isEmpty ? nil : jobs.removeFirst()
                    lock.unlock()
                    job?.runSynchronously(on: asUnownedTaskExecutor())
                }
            }
            thread.stackSize = stack
            thread.qualityOfService = QualityOfService.userInitiated
            thread.name = "Animuse.ChatHarness"
            thread.start()
        }
    }

    func enqueue(_ job: UnownedJob) {
        lock.lock()
        jobs.append(job)
        lock.unlock()
        signal.signal()
    }

    func asUnownedTaskExecutor() -> UnownedTaskExecutor { UnownedTaskExecutor(ordinary: self) }
}
#endif

@main
enum StudioChatTests {
    static var total = 0
    static var failures: [String] = []
    static func check(_ good: Bool, _ label: String) {
        total += 1
        if !good { failures.append(label); diagnostic("FAIL: \(label)") }
    }
    static func diagnostic(_ message:String) {
        // stderr is not held until normal process exit on CI. Keep the
        // last suite and failures visible even on SIGBUS or SIGSEGV.
        FileHandle.standardError.write(Data((message+"\n").utf8))
    }
    static func nearly(_ x: Double, _ y: Double) -> Bool { abs(x - y) < 0.00001 }
    static func builtin(_ text: String, _ p: Project) async throws -> PlanSpec {
        try await BuiltInPlannerService().plan(prompt: text, context: PlannerContext(project: p))
    }
    static func edited(_ text: String, _ p: Project, at: Double = 0) async throws -> Project {
        let plan = try await builtin(text, p)
        // The app's entry point: plan baking runs on a dedicated large stack. This top-level
        // code runs on a 512 KB cooperative thread, where an IK plan overflows in debug builds.
        let prepared = await PreparedPlan.prepareForEditor(plan, project: p, at: at)
        check(prepared.effects.isEmpty && prepared.failure == nil && prepared.editedProject != nil,
              "\(text) → \(plan.actions.map { $0.preset + ":" + $0.target }) / \(prepared.report.items.map { $0.status })")
        return prepared.editedProject ?? p
    }
    @MainActor static func clearCanvasCommands() async {
        let original = MannequinFixture.project()
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = original
            vm.currentTime = 1
            vm.selection = .layer(original.layers[0].id)
            vm.weightBoneID = original.bones.first?.id
            vm.docID = "existing"
            let epoch = vm.documentEpoch
            if chat { await vm.sendChat("清空画布。") }
            else { await vm.generateAnimation("清空画布",inChat:false) }
            check(vm.project.layers.isEmpty && vm.project.bones.isEmpty && vm.history.canUndo &&
                  vm.docID == "existing" && vm.documentEpoch == epoch && vm.currentTime == 0 &&
                  vm.weightBoneID == nil && vm.project.duration == original.duration &&
                  vm.project.canvasWidth == original.canvasWidth && vm.project.assets == original.assets,
                  "immediate clear in place (chat=\(chat))")
            if chat {
                check(vm.chatMessages.count == 2 && vm.chatMessages.last?.text.contains("已清空画布") == true,
                      "clear reports success in the original conversation")
            }
            check(!vm.chatBusy && !vm.isPlanning && vm.lookupCount == 0 && vm.conversationFilmRequests.isEmpty,
                  "clear uses a synchronous local edit, not a cloud request")
            vm.undo()
            check(vm.project == original && vm.currentTime == 1 && !vm.history.canUndo && vm.history.canRedo,
                  "clear has one undo record")
        }
        for busy in ["film","hold","bake","input","queue","speech","install","export","record","chat","plan"] {
            let vm = AppModel()
            vm.project = original
            switch busy {
            case "film": vm.filmAgent.isRunning = true
            case "hold": vm.filmAgent.hasDrawingHold = true
            case "bake": vm.baking = true
            case "input": vm.inputActive = true
            case "queue": vm.renderQueue.isRunning = true
            case "speech": vm.speechTask = Task { }
            case "install": vm.filmInstallationInProgress = true
            case "export": vm.exportTask = UUID()
            case "record": vm.isRecording = true
            case "chat": vm.chatBusy = true
            default: vm.isPlanning = true
            }
            await vm.sendChat("清空画布")
            check(vm.project == original && !vm.history.canUndo, "clear respects concurrent \(busy)")
        }
    }

    static func main() async throws {
        // Suite progress must stay visible when output is piped and a run ends early.
        setvbuf(stdout, nil, _IOLBF, 0)
        #if compiler(>=6.2)
        // Swift's cooperative threads get 512 KB. A -Onone build of the offline
        // planner needs more than that below this call chain, so give the whole
        // harness room instead of picking stack sizes call by call.
        try await withTaskExecutorPreference(RoomyExecutor()) { try await run() }
        #else
        try await run()
        #endif
    }

    private static func run() async throws {
        #if ANIMUSE_CONTROLLER_HOST
        if ProcessInfo.processInfo.environment["ANIMUSE_VISEME_TAKE_ONLY"] == "1" {
            diagnostic("BEGIN visemeTakeChat")
            try await visemeTakeChat()
            diagnostic("END visemeTakeChat")
            precondition(failures.isEmpty,failures.joined(separator:"\n"))
            return
        }
        diagnostic("BEGIN parityChecks")
        parityChecks()
        diagnostic("END parityChecks")
        diagnostic("BEGIN visemeTakeChat")
        try await visemeTakeChat()
        diagnostic("END visemeTakeChat")
        diagnostic("BEGIN tailCycle")
        try await tailCycle()
        diagnostic("END tailCycle")
        diagnostic("BEGIN liveRigAtomicChat")
        try await liveRigAtomicChat()
        diagnostic("END liveRigAtomicChat")
        diagnostic("BEGIN liveRigCreationChat")
        try await liveRigCreationChat()
        diagnostic("END liveRigCreationChat")
        diagnostic("BEGIN liveRigBoneChat")
        try await liveRigBoneChat()
        diagnostic("END liveRigBoneChat")
        diagnostic("BEGIN liveRigLayerChat")
        try await liveRigLayerChat()
        diagnostic("END liveRigLayerChat")
        diagnostic("BEGIN liveRigScalarAgentChat")
        try await liveRigScalarAgentChat()
        diagnostic("END liveRigScalarAgentChat")
        diagnostic("BEGIN liveRigStepsChat")
        try await liveRigStepsChat()
        diagnostic("END liveRigStepsChat")
        diagnostic("BEGIN savedPerformanceChat")
        try await savedPerformanceChat()
        diagnostic("END savedPerformanceChat")
        diagnostic("BEGIN liveRigPointChat")
        try await liveRigPointChat()
        diagnostic("END liveRigPointChat")
        #endif
        await clearCanvasCommands()
        var rig = MannequinFixture.project()
        rig.fps = 24; rig.duration = 5
        let src = rig.bones.firstIndex { $0.name == "spine" }!
        let dst = rig.bones.firstIndex { $0.name == "head" }!
        rig.bones[src].anim.rotation.setKey(time: 0, value: 0, easing: .linear)
        rig.bones[src].anim.rotation.setKey(time: 0.5, value: 20, easing: .linear)
        rig.bones[src].anim.rotation.setKey(time: 1, value: 0, easing: .linear)

        let prompt = CloudPlanner.systemPrompt(context: PlannerContext(project: rig))
        let common = PlannerPrompts.shared(PlannerContext(project: rig))
        for name in ["freeze_keys", "camera_move", "follow_through", "smartbone", "iktarget", "autorig",
                     "autoweights", "modifier", "retime", "blend", "mask", "cutout"] {
            check(common.contains(name + ":"), "studio tool available to both model adapters: " + name)
        }
        // Stock locations were removed outright; the model must not be offered them.
        check(!prompt.contains("lighthouse_bay") && !prompt.contains("rain_night"), "removed stock locations are not offered")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StudioTransport.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        #if ANIMUSE_TRACK_RECOVERY
        if let input = ProcessInfo.processInfo.environment["ANIMUSE_TRACK_INPUT"] {
            try await recovery14(session:session,input:input)
        }
        #endif
        for provider in [CloudProvider.openAI, .anthropic] {
            let model = CloudPlanner(baseURL: "https://example.invalid/v1", apiKey: "fixture", model: "unit",
                                     provider: provider, session: session)
            let base = MannequinFixture.project()
            let plan = try await model.plan(prompt: "躯干带动头部并缓慢运镜", context: PlannerContext(project: base))
            let result = await PreparedPlan.prepareForEditor(plan, project: base, at: 0)
            check(result.failure == nil && result.effects.isEmpty && result.report.items.count == 4, "\(provider): complete native edit")
            if let p = result.editedProject {
                check(nearly(p.bones[dst].anim.rotation.value(at: 0.6), 10), "\(provider): source rotation appears three frames later")
                check(nearly(p.camera.x.value(at: 0.75), p.canvasWidth / 2 + 40), "\(provider): exact camera midpoint")
                check(p.camera.zoom.keys.count == 3, "\(provider): camera freeze inserts a native key")
                let back = try ProjectFile.decode(JSONEncoder().encode(p))
                check(back == p, "\(provider): complete project round-trip")
            } else { check(false, "no model result") }
        }
        for (phrase, expected) in [
            ("把 0 到 2 秒加快 2 倍", ["retime"]), ("把 0 秒到 2 秒放慢 2 倍", ["retime"]),
            ("修一下身体权重并左右镜像", ["autoweights"]), ("一直循环播放", ["clip"]),
            ("再来一次", ["again"]), ("保存动作 greet", ["save_action"]), ("存成动作 greet", ["save_action"]),
            ("给右前臂加个 IK 手柄", ["iktarget"]), ("左小腿添加IK目标", ["iktarget"]),
            ("第 1 秒冻结骨骼 head；冻结相机", ["freeze_keys", "freeze_keys"]),
            ("让 head 延迟 24 帧跟随 spine，持续 3 秒", ["follow_through"]),
            ("镜头右移 120 像素，持续 2 秒", ["camera_move"]),
            ("挥挥手然后跳两下", ["wave", "jump"])
        ] {
            let plan = try await builtin(phrase, rig)
            check(plan.actions.map(\.preset) == expected, "no accidental side edit: \(phrase) → \(plan.actions.map(\.preset))")
        }
        let ik = try await edited("给右前臂加个 IK 手柄", rig)
        let fore = ik.bones.first { $0.name == "arm_r_fore" }!
        check(fore.ikTargetID != nil && ik.bones.filter({ $0.isIKTarget }).count == 1, "IK attaches to correct forearm")
        let duplicate = try await edited("给右前臂加个 IK 手柄", ik)
        check(duplicate == ik, "IK handle is idempotent")
        let pose = try await edited("第1秒冻结骨骼 head；冻结相机", rig)
        check(pose.bones[dst].anim.rotation.keys.first?.time == 1 && pose.camera.zoom.keys.first?.time == 0,
              "freeze scopes stay independent")
        check(Pose(project: pose, time: 0).camera.center == Vec2(540,960), "freezing a blank camera does not jump")
        let layerFreeze = try await edited("第 1.25 秒冻结图层 eyes", rig)
        check(layerFreeze.layers.first { $0.name == "eyes" }?.anim.opacity.keys.first?.time == 1.25, "layer freeze")
        let move = try await edited("第1秒镜头向右平移120像素并推近到1.4倍，持续2秒", rig)
        check(move.camera.x.keys.map(\.time) == [1,3] && move.camera.y.keys.map(\.value) == [960,960], "camera center anchored")
        check(nearly(move.camera.zoom.value(at: 2), 1.2) && nearly(move.camera.x.value(at: 2), 600), "simultaneous pan / zoom")
        check(move.bones == rig.bones && move.layers == rig.layers && move.duration == rig.duration, "camera doesn't move hero")
        let h = try await edited("镜头上移 18 像素，持续 2 秒", move, at: 1)
        check(h.camera.y.value(at: 3) == 942 && h.camera.x == move.camera.x && h.camera.zoom == move.camera.zoom, "only requested axes change")
        let slow = try await edited("把 0 到 2 秒放慢 2 倍", rig)
        check(slow.duration == 7 && slow.bones[src].anim.rotation.keys.map(\.time) == [0,1,2], "slow once, preserve tail")
        var marked = slow
        marked.addMarker(time: 1, name: "inside"); marked.addMarker(time: 4, name: "tail")
        let fast = try await edited("把 0 到 2 秒加快 2 倍", marked)
        check(fast.markersList.map(\.time) == [0.5,3] && fast.bones[src].anim.rotation.keys.map(\.time) == [0,0.5,1],
              "retime applies once and markers follow")
        let mod = try await edited("给 spine 的旋转曲线添加平滑修饰器", rig)
        check(mod.bones[src].anim.rotation.modifier == .smooth, "modifier requested on rotation channel")
        let composite = try await edited("把 head 作为 mouth 的蒙版；把 eyes 设为滤色", rig)
        let mouth = composite.layers.first { $0.name == "mouth" }!
        let headID = composite.layers.first { $0.name == "head" }!.id
        let eyes = composite.layers.first { $0.name == "eyes" }!
        check(mouth.childIDs.allSatisfy { composite.layer($0)?.maskLayerID == headID }, "mask reaches switch children")
        check(eyes.childIDs.allSatisfy { composite.layer($0)?.blendMode == .screen }, "blend reaches switch children")
        check(composite.layer(headID)?.visible == false, "hide mask source")

        for fps in [24, 30, 60, 120] {
            var p = rig; p.fps = fps
            p.bones[dst].anim.rotation.setKey(time: 0, value: 0)
            p.bones[dst].anim.rotation.setKey(time: 3.5, value: 7)
            let q = try await edited("让 head 延迟 3 帧跟随 spine，持续 2 秒", p)
            let keys = q.bones[dst].anim.rotation
            check(keys.keys.count == 2 * fps + 2 && keys.keys.last?.value == 7, "frame-accurate follow, retained tail at \(fps)")
            check(nearly(keys.value(at: 0.5 + 3 / Double(fps)), 20), "peak lag at \(fps)")
            let r = try await edited("让 head 提前 3 帧反向跟随 spine，持续 2 秒", p)
            check(nearly(r.bones[dst].anim.rotation.value(at: 0.5 - 3 / Double(fps)), -20), "opposite anticipation at \(fps)")
            let again = try await edited("让 head 提前 3 帧反向跟随 spine，持续 2 秒", r)
            check(again == r, "baking lead twice preserves baseline and IDs at \(fps)")
        }
        var controlled = rig
        let smart = ["智能骨骼 spine 驱动 eyes 切换 1", "智能骨骼 spine 驱动 head 旋转 15 度",
                     "智能骨骼 spine 驱动 eyes 水平位移 12", "智能骨骼 spine 驱动 eyes 垂直位移 -3",
                     "智能骨骼 spine 驱动 eyes 缩放 1.2", "智能骨骼 spine 驱动 mouth 不透明度 0.25"]
        controlled = try await edited(smart.joined(separator: "；"), controlled)
        check(controlled.smartBoneList.count == 6, "six editable native driver bindings")
        controlled.bones[src].anim.rotation.setKey(time: 1, value: 45)
        let active = Pose(project: controlled, time: 1)
        check(active.activeSwitchChild(eyes)?.name == "eyes_closed", "driven switch")
        check(nearly(active.layerOpacity[mouth.id] ?? -1, 0.25), "driven opacity")
        let xy = (active.layerTransform[eyes.id] ?? .identity).apply(eyes.pivot)
        check(nearly(xy.x, eyes.pivot.x + 12) && nearly(xy.y, eyes.pivot.y - 3), "driven x and y")
        let x2 = (active.layerTransform[eyes.id] ?? .identity).apply(eyes.pivot + Vec2(1,0))
        check(nearly(x2.x - xy.x, 1.2), "driven scale")
        let drivenAngle = active.boneWorldAngle(controlled.bones[dst]) - active.boneWorldAngle(controlled.bones[src])
        check(nearly(drivenAngle * Angle.rad2deg, 15), "driven rotation")
        for bad in [
            #"{"preset":"smartbone","target":"spine","switchTo":"eyes","shape":"layerSwitch","moveX":1e50}"#,
            #"{"preset":"smartbone","target":"ghost_head","switchTo":"eyes"}"#,
            #"{"preset":"smartbone","target":"spine","switchTo":"spine","shape":"boneRotation","moveX":20}"#,
            #"{"preset":"mask","target":"head","switchTo":"head"}"#,
            #"{"preset":"blend","target":"bogus_head","shape":"screen"}"#,
            #"{"preset":"blend","target":"head","shape":"bogus"}"#,
            #"{"preset":"autoweights","target":"missing_body"}"#,
            #"{"preset":"modifier","target":"head","shape":"noise","switchTo":"wrong"}"#,
            #"{"preset":"follow_through","target":"head","switchTo":"spine","value":2}"#,
            #"{"preset":"follow_through","target":"spine","switchTo":"head","value":2.1}"#,
            #"{"preset":"follow_through","target":"spine","switchTo":"head","value":1e20}"#,
            #"{"preset":"camera_move","duration":0,"moveY":3}"#,
            #"{"preset":"camera_move","moveY":-1e20}"#,
            #"{"preset":"camera_move","value":3,"ease":"easeOutBack"}"#,
            #"{"preset":"freeze_keys","shape":"allBones","target":"head"}"#,
            #"{"preset":"freeze_keys","shape":"camera","start":8}"#,
            #"{"preset":"retime","from":2,"to":1,"value":2}"#,
            #"{"preset":"retime","from":0,"to":8,"value":2}"#
        ] {
            let raw = #"[{"preset":"marker","text":"not committed"},"# + bad + #",{"preset":"export","shape":"mp4"}]"#
            let tx = PreparedPlan.baked(try PlanParser.parse(raw), project: rig, at: 0)
            check(tx.failure != nil && tx.editedProject == nil && tx.effects.isEmpty, "reject and roll back: \(bad)")
        }
        var ambiguous = rig
        MannequinFixture.insert(into: &ambiguous, position: Vec2(400, 0))
        let test = try await builtin("冻结骨骼 head", ambiguous)
        check(PreparedPlan.baked(test, project: ambiguous, at: 0).failure != nil, "ambiguous multi-actor target")
        let separate = try await edited("冻结骨骼 head#2；冻结图层 eyes#2", ambiguous)
        let heads = separate.bones.filter { $0.name == "head" }, pairs = separate.layers.filter { $0.name == "eyes" }
        check(heads.count == 2 && heads[0].anim.isEmpty && !heads[1].anim.isEmpty, "explicit second skeleton only")
        check(pairs.count == 2 && pairs[0].anim.isEmpty && !pairs[1].anim.isEmpty, "explicit second layer only")
        let fade = try PlanParser.parse(#"[{"preset":"raw","target":"head","opacity":0.25,"duration":1}]"#)
        let faded = PreparedPlan.baked(fade, project: rig, at: 0).editedProject
        check(faded?.layer(headID)?.anim.opacity.keys.last?.value == 0.25 && faded?.bones[dst] == rig.bones[dst],
              "raw opacity reaches the layer rather than its same-named bone")
        let invalid = try PlanParser.parse(#"[{"preset":"raw","target":"eyes","switchTo":"999999999999999999"}]"#)
        check(PreparedPlan.baked(invalid, project: rig, at: 0).failure != nil, "raw switch index range checked")
        let oversized = "[" + Array(repeating: #"{"preset":"wave"}"#, count: 9).joined(separator: ",") + "]"
        check((try? PlanParser.parse(oversized)) == nil, "external planner respects eight-action limit")
        diagnostic("BEGIN studioSetup")
        try await studioSetup(session: session)
        diagnostic("END studioSetup")
        diagnostic("BEGIN productionTools")
        try await productionTools(session: session)
        diagnostic("END productionTools")
        diagnostic("BEGIN productionBridge")
        try await productionBridge(session: session)
        diagnostic("END productionBridge")
        diagnostic("BEGIN professional")
        try await professional(session: session)
        diagnostic("END professional")
        diagnostic("BEGIN suite")
        try await suite(session: session)
        diagnostic("END suite")
        diagnostic("BEGIN projectCamera19")
        try await projectCamera19(session:session)
        diagnostic("END projectCamera19")
        diagnostic("BEGIN meshDepth20")
        try await meshDepth20(session:session)
        diagnostic("END meshDepth20")
        diagnostic("BEGIN marquee17")
        try await marquee17(session:session)
        diagnostic("END marquee17")
        try bucketStudioTests()
        #if ANIMUSE_CONTROLLER_HOST
        diagnostic("BEGIN bucketRing440")
        try await bucketRing440()
        diagnostic("END bucketRing440")
        diagnostic("BEGIN bucketMulti441")
        try await bucketMulti441()
        diagnostic("END bucketMulti441")
        diagnostic("BEGIN bucketSeam")
        try await bucketSeam()
        diagnostic("END bucketSeam")
        #endif
        #if ANIMUSE_CONTROLLER_HOST
        diagnostic("BEGIN linkedBucket28")
        try await linkedBucket28()
        diagnostic("END linkedBucket28")
        #endif
        diagnostic("BEGIN director")
        try await director(session: session)
        diagnostic("END director")
        diagnostic("BEGIN generatedCurveBridge")
        try await generatedCurveBridge()
        diagnostic("END generatedCurveBridge")
        #if ANIMUSE_CONTROLLER_HOST
        diagnostic("BEGIN liveIK26")
        try await liveIK26(session:session)
        diagnostic("END liveIK26")
        diagnostic("BEGIN segment17")
        try await segment17(session:session)
        diagnostic("END segment17")
        diagnostic("BEGIN holdFrames18")
        try await holdFrames18(session:session)
        diagnostic("END holdFrames18")
        diagnostic("BEGIN freehand19")
        try await freehand19(session:session)
        diagnostic("END freehand19")
        diagnostic("BEGIN inkFlow21")
        try await inkFlow21()
        diagnostic("END inkFlow21")
        diagnostic("BEGIN orderedTools20")
        try await orderedTools20()
        diagnostic("END orderedTools20")
        diagnostic("BEGIN toolFinder21")
        try await toolFinder21()
        diagnostic("END toolFinder21")
        #endif
        #if ANIMUSE_CONTROLLER_HOST
        diagnostic("BEGIN fileDeskController")
        try await fileDeskController(session:session)
        diagnostic("END fileDeskController")
        diagnostic("BEGIN renderPlanCases")
        try await renderPlanCases(session:session)
        diagnostic("END renderPlanCases")
        diagnostic("BEGIN studioRunCases")
        try await studioRunCases()
        diagnostic("END studioRunCases")
        try await studioRunCases(viaTools:true)
        diagnostic("BEGIN toolSession26")
        try await toolSession26()
        diagnostic("END toolSession26")
        diagnostic("BEGIN animationAgent33")
        try await animationAgent33()
        diagnostic("END animationAgent33")
        diagnostic("BEGIN stereoDeliveryAgent")
        try await stereoDeliveryAgent()
        diagnostic("END stereoDeliveryAgent")
        diagnostic("BEGIN agentFilmRouting33")
        try await agentFilmRouting33()
        diagnostic("END agentFilmRouting33")
        diagnostic("BEGIN mediaReviewCases")
        try await mediaReviewCases(session:session)
        diagnostic("END mediaReviewCases")
        diagnostic("BEGIN deskController")
        try await deskController(session:session)
        diagnostic("END deskController")
        diagnostic("BEGIN psdDelivery")
        try await psdDelivery(session:session)
        diagnostic("END psdDelivery")
        diagnostic("BEGIN pictureQCProof")
        try await pictureQCProof(session:session)
        diagnostic("END pictureQCProof")
        diagnostic("BEGIN editorController")
        // The film phase reports its own failures; an error escaping it must not end the whole run.
        do { try await editorController() } catch { check(false,"editorController: \(error)") }
        diagnostic("END editorController")
        diagnostic("BEGIN videoFaceController")
        try await videoFaceController()
        diagnostic("END videoFaceController")
        diagnostic("BEGIN webController")
        try await webController(session:session)
        diagnostic("END webController")
        diagnostic("BEGIN professionalController")
        try await professionalController()
        diagnostic("END professionalController")
        diagnostic("BEGIN suiteController")
        try await suiteController()
        diagnostic("END suiteController")
        diagnostic("BEGIN taskConversation")
        try await taskConversation()
        diagnostic("END taskConversation")
        #endif
        print("Studio chat: \(total - failures.count)/\(total) checks passed.")
        if !failures.isEmpty { exit(1) }
    }
}

private extension StudioChatTests {
    static func stage() -> Project {
        var p = SampleProject.blank()
        p.fps = 24
        p.duration = 5
        for (i, name) in ["正面", "侧面", "背面"].enumerated() {
            let b = Bone(name: name, head: Vec2(130, 70))
            p.bones.append(b)
            var l = PropFactory.makeLayer(name: name + "原画", art: PropFactory.art(["dot","arrow","heart"][i], colorHex: "#FFD60A"),
                                          position: b.head, size: 48, order: i)
            l.boundBoneIDs = [b.id]; l.bindingMode = .rigid
            p.layers.append(l)
        }
        // The exact name, shape and tags produced by the editor's new-stroke mode.
        let cmds: [PathCommand] = [.move(Vec2(100,100)), .line(Vec2(140,100)), .line(Vec2(140,220))]
        let art = VectorArt(shapes: [VectorShape(fillHex: "#00000000", strokeHex: "#FFAAFF", strokeWidth: 3, commands: cmds)])
        p.layers.append(Layer(name: "stroke 1", kind: .vector, order: 3, art: art, pivot: art.bounds.center,
                              bounds: art.bounds, tags: ["stroke", "drawn"]))
        p.layers.append(PropFactory.makeLayer(name: "星星", art: PropFactory.art("star", colorHex: "#FFFACD"),
                                              position: Vec2(15,10), size: 40, order: 4))
        p.layers.append(PropFactory.makeLayer(name: "塔", art: PropFactory.art("arrow", colorHex: "#AAFFFF"),
                                              position: Vec2(220,110), size: 60, order: 5))
        return p
    }

    static func studioSetup(session: URLSession) async throws {
        let p = stage()
        let context = PlannerContext(project: p)
        for compact in [true, false] {
            let guide = PlannerPrompts.shared(context, compact: compact)
            for tool in StudioActions.setupPresets {
                check(guide.contains(tool + ":"), "native tool \(tool) advertised (compact: \(compact))")
            }
            check(guide.contains("drawn guide candidate: stroke 1"), "actual stroke advertised in context")
        }
        for provider in [CloudProvider.openAI, .anthropic] {
            let model = CloudPlanner(baseURL: "https://example.invalid/setup/v1", apiKey: "fixture", model: "unit",
                                     provider: provider, session: session)
            let plan = try await model.plan(prompt: "切到侧面、移焦到塔并让星星沿路径运动", context: context)
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(tx.effects.isEmpty && tx.report.items.count == 6 && tx.failure == nil, "\(provider): all six editor actions")
            guard let q = tx.editedProject else { check(false, "\(provider): no edit"); continue }
            check(Pose(project: q, time: 1).isVisible(q.layers[1]) && !Pose(project: q, time: 1).isVisible(q.layers[0]),
                  "\(provider): actual Pose switches bound artwork")
            check(nearly(q.camera.multiplane?.focusDistance(at: 1) ?? -1, 12.5) && q.camera.multiplane?.aperture == 12,
                  "\(provider): native lens track")
            check(q.layers[4].anim.rotation.keys.count == 49 && q.layers[4].anim.x.keys.count == 49,
                  "\(provider): editable guide samples")
            let back = try ProjectFile.decode(JSONEncoder().encode(q))
            check(q == back, "\(provider): rig cuts, path and depth survive native project round-trip")
            model.baseURL = "https://example.invalid/unexpected/v1"
            let unsolicited = try await model.plan(prompt: "请移焦", context: context)
            check(unsolicited.actions.isEmpty && !unsolicited.reply.isEmpty, "\(provider): no surprise export")
        }
        let q = try await edited("建立骨架组 主角：正面、侧面、背面；第1秒骨架组 主角 切到 侧面；第 2 秒骨架组 主角 切换到 背面", p)
        guard let g = q.rigSetList.first else { check(false, "missing native angle set"); return }
        check(g.initialRootID == p.bones[0].id && g.switches.map(\.time) == [1,2] && g.activeRoot(at: 2) == p.bones[2].id,
              "default angle and two frame-held switches")
        check(Pose(project: q, time: 23 / 24).isVisible(q.layers[0]) && Pose(project: q, time: 1).isVisible(q.layers[1]),
              "no interpolated double exposure at angle cut")
        check(PlannerPrompts.shared(PlannerContext(project: q)).contains("rig_set 主角: 正面, 侧面, 背面"), "authored members visible to next request")
        let tilted = try await edited("骨架组 主角 切到 背面", q, at: 1)
        check(tilted.rigSetList.first?.switches.first?.id == g.switches.first?.id &&
              tilted.rigSetList.first?.activeRoot(at: 1) == p.bones[2].id, "playhead offset and stable switch identity")
        var labels = p
        labels.bones[0].name = "hips"; labels.bones[1].name = "hips"
        let named = try await edited("新建骨架组 主角：hips#1,hips#2；第 1 秒骨架组 主角 切换到 hips#2", labels)
        check(PlannerPrompts.shared(PlannerContext(project: named)).contains("hips#1, hips#2"), "explicit duplicate order in model context")
        let lens = try await edited("图层 星星 的景深距离设为 5 米；图层 塔 深度设为 20 米；景深强度设为 12；透视强度设为 0.5；镜头从 5 米移焦到图层 塔，持续 2 秒", q)
        let front = Pose(project: lens, time: 0), back = Pose(project: lens, time: 2)
        guard let near0 = front.depthPlanes?[lens.layers[4].id], let far0 = front.depthPlanes?[lens.layers[5].id],
              let near1 = back.depthPlanes?[lens.layers[4].id], let far1 = back.depthPlanes?[lens.layers[5].id] else {
            check(false, "no native depth data in Pose"); return
        }
        check(near0.sigma == 0 && far0.sigma > 0 && near1.sigma > 0 && far1.sigma == 0, "sharpness changes from front to back")
        check(nearly(near0.magnification, 1.5) && nearly(far0.magnification, 0.75), "native 2.5D perspective")
        check(lens.renderOrder.first?.name == "塔" && lens.renderOrder.last?.name == "星星", "native depth order")
        let flat = try await edited("关闭多平面镜头", lens)
        check(Pose(project: flat,time: 1).depthPlanes == nil && flat.camera.multiplane?.focus == lens.camera.multiplane?.focus,
              "switch off without losing lens animation")
        let inherited = try await edited("打开多平面相机；让图层 星星 继承深度；第 3 秒镜头移焦到 7 米，持续 1 秒", flat)
        check(inherited.layers[4].planeDistance == nil && inherited.camera.multiplane?.focusDistance(at: 4) == 7,
              "restore inheritance and animate to metres")
        let slowed = try await edited("把 0 到 2 秒放慢 2 倍", lens)
        check(slowed.camera.multiplane?.focus.keys.map(\.time) == [0,4] && slowed.rigSetList.first?.switches.map(\.time) == [2,4],
              "angle cuts and rack focus track retime together")
        let snapped = try await edited("第 1.042 秒骨架组 主角 切到 背面；把 0 到 2 秒加快 12 倍", q)
        check(snapped.rigSetList.first?.switches.count == 2 && snapped.rigSetList.first?.switches.first?.rootID == p.bones[2].id,
              "compressed same-frame cuts keep last angle")
        try ProjectFile.validate(snapped)
        var cleared = lens
        ActionApplier.clearAnimation(&cleared)
        check(cleared.camera.multiplane?.aperture == 12 && cleared.camera.multiplane?.focus.isEmpty == true &&
              cleared.rigSetList.first?.rootIDs == g.rootIDs && cleared.rigSetList.first?.switches.isEmpty == true,
              "clear only animation, preserve rig design and depth setup")
        try await motionPath(p)
        try await guardedEdits(p, grouped: q)
    }
}

private extension StudioChatTests {
    static func motionPath(_ p: Project) async throws {
        func center(_ stage: Project, _ t: Double) -> Vec2 {
            let l = stage.layers[4], pose = Pose(project: stage, time: t)
            return (pose.layerTransform[l.id] ?? .identity).apply(l.pivot)
        }
        let phrase = "让图层 星星 沿路径 stroke 1 移动并沿切线转向，持续 2 秒"
        let flight = try await edited(phrase, p)
        let l = flight.layers[4]
        check(center(flight, 0) == Vec2(100,100) && center(flight, 0.5) == Vec2(140,100) &&
              center(flight, 1) == Vec2(140,140) && center(flight, 2) == Vec2(140,220),
              "arc length, not point count: 25% of elapsed time at first corner")
        check(nearly(l.anim.rotation.value(at: 0), 0) && nearly(l.anim.rotation.value(at: 1), 90),
              "tangent follows each segment")
        check(flight.layers[3] == p.layers[3] && flight.bones == p.bones, "leave guide and unrelated actors intact")
        let duplicate = try await edited(phrase, flight)
        check(flight == duplicate, "same path re-bake retains key identities")
        let delayed = try await edited("第 1 秒让图层 星星 反向沿路径 stroke_1 飞行，持续 2 秒", p)
        check(center(delayed, 0) == p.layers[4].pivot && center(delayed, 1) == Vec2(140,220) &&
              center(delayed, 3) == Vec2(100,100) && delayed.layers[4].anim.rotation.isEmpty,
              "delayed reverse starts on requested frame without turning")
        let carried = try await edited("让根骨 正面 沿路径 stroke_1 运动，持续 2 秒", p)
        check(Pose(project: carried, time: 1).boneHead(carried.bones[0]) == Vec2(140,140) &&
              carried.bones[0].anim.rotation.isEmpty && carried.bones[1] == p.bones[1],
              "root carries its bound art, without rotating or translating other actors")
        let half = try PlanParser.parse(#"[{"preset":"follow_path","target":"星星","switchTo":"stroke 1","duration":1,"from":0.25,"to":0.75,"ease":"linear"}]"#)
        let part = PreparedPlan.baked(half, project: p, at: 0).editedProject ?? p
        check(center(part, 0) == Vec2(140,100) && center(part, 1) == Vec2(140,180), "normalized subrange")
        var curve = p
        curve.layers[3].anim.x.setKey(time: 0, value: 35)
        curve.layers[3].art?.shapes[0].commands = [
            .move(Vec2(0,0)), .quad(control: Vec2(50,100), to: Vec2(100,0)),
            .cubic(c1: Vec2(100 + 100 / 3, 200 / 3), c2: Vec2(200 - 100 / 3, 200 / 3), to: Vec2(200,0))
        ]
        // Quadratic and its degree-elevated cubic, offset by 100, have equal length.
        let curved = try await edited(phrase, curve)
        check(center(curved, 0.5).distance(to: Vec2(85,50)) < 0.2 &&
              center(curved, 1.5).distance(to: Vec2(185,50)) < 0.2,
              "quadratic and cubic accuracy after guide transform")
        var loop = p
        loop.layers[3].art?.shapes[0].commands = Shapes.ellipse(center: Vec2(100,100), rx: 85, ry: 85)
        loop.fps = 120
        loop.layers[4].anim.x.setKey(time: 3, value: 42)
        let circle = try await edited(phrase, loop)
        let angles = circle.layers[4].anim.rotation.keys
        check(circle.layers[4].anim.x.keys.count == 242 && circle.layers[4].anim.x.keys.last?.value == 42,
              "all 120 fps keys retained, outside key untouched")
        check(angles.count == 241 && zip(angles, angles.dropFirst()).allSatisfy { abs($0.value - $1.value) < 12 } &&
              center(circle, 0).distance(to: center(circle, 2)) < 1e-5, "closed guide has no 360° angle seam")
        let changes = zip(angles, angles.dropFirst()).map { abs($1.value - $0.value) }
        check(changes.count == 240 && changes.allSatisfy { $0 > 1 && $0 < 2 },
              "slow circular turn stays smooth at 120 fps, no repeated chord angles")
        let blank = SampleProject.blank()
        let example = try PlanParser.parse(#"""
        {"actions":[
          {"preset":"svg","text":"航线","svg":"M0 0 C180 -300 350 230 600 0","hint":"static","x":540,"y":780,"size":760},
          {"preset":"prop","shape":"arrow","text":"纸飞机","hint":"static","size":90},
          {"preset":"follow_path","target":"纸飞机","switchTo":"航线","hint":"tangent","duration":3,"ease":"linear"}
        ]}
        """#)
        let exampleTx = PreparedPlan.baked(example, project: blank, at: 0)
        if let e = exampleTx.editedProject {
            check(e.layers.count == 2 && e.layers[1].anim.rotation.keys.count == 91 && e.layers[1].anim.x.keys.count == 91,
                  "an entirely editor-generated SVG guide drives a named prop on a blank canvas")
            check(!HTMExport.encode(project: e, audio: nil).isEmpty, "path project reaches the production HTML renderer")
        } else { check(false, "documented SVG example: \(exampleTx.report.items.map(\.status))") }
    }

    static func guardedEdits(_ p: Project, grouped q: Project) async throws {
        let copied = try await edited("第 1 秒复制骨架 正面 为 左视图，加入骨架组 主角", p)
        check(copied.bones.count == p.bones.count + 1 && copied.layers.count == p.layers.count + 1 &&
              copied.rigSetList.first?.activeRoot(at: 1) == copied.bones.last?.id &&
              copied.layers.last?.boundBoneIDs.first == copied.bones.last?.id &&
              copied.layers.last?.art == p.layers[0].art, "duplicate creates independent bindings and unchanged drawing")
        let appended = try await edited("第 2 秒复制骨架 正面 为 右视图，加入骨架组 主角", copied)
        check(appended.rigSetList.count == 1 && appended.rigSetList.first?.rootIDs.count == 3,
              "append variant to the same group")
        for input in ["新建骨架组 主角：正面", "让图层 星星 沿路径 stroke_1 移动并沿切线旋转，持续 2 秒；导出视频",
                      "导出所有项目到渲染队列", "批量导出 MP4", "刷新引用图层并导出", "batch render", "refresh reference layers"] {
            let plan = try await builtin(input, p)
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(tx.effects.isEmpty && tx.editedProject == nil, "never trigger a second action: \(input)")
        }
        let export = try await builtin("导出 MP4", p)
        check(PreparedPlan.baked(export, project: p, at: 0).effects.first?.shape == "mp4", "legacy explicit single-file request is preserved")
        let negated = try await builtin("挥手，不要导出视频", p)
        check(!negated.actions.contains { $0.preset == "export" }, "negated export is not an export")
        let newProject = try PlanParser.parse(#"[{"preset":"project","text":"new","shape":"blank"}]"#)
        check(StudioActions.checkedModelPlan(newProject, prompt: "新建骨架组 主角：正面，侧面").actions.isEmpty,
              "new group must not become new project")
        let copy = try PlanParser.parse(#"[{"preset":"rig_duplicate","target":"正面","switchTo":"副本","text":"主角"}]"#)
        check(StudioActions.checkedModelPlan(copy, prompt: "骨架组主角切到侧面").actions.isEmpty &&
              StudioActions.checkedModelPlan(copy, prompt: "复制骨架正面").actions.count == 1,
              "a copy needs a specific request")
        let offline = CloudPlanner(baseURL: "", apiKey: "", model: "")
        let ui = try await offline.plan(prompt: "批量导出视频", context: PlannerContext(project: p))
        check(ui.actions.isEmpty && !ui.reply.isEmpty, "batch workflow redirected locally, before contacting a model")
        for bad in [
            #"{"preset":"rig_set","target":"B","switchTo":"侧面,背面"}"#,
            #"{"preset":"rig_set","target":"主角","switchTo":"正面,正面"}"#,
            #"{"preset":"rig_set","target":"主角","switchTo":"正面,,背面"}"#,
            #"{"preset":"rig_duplicate","target":"正面","switchTo":"左视图","text":"其他组"}"#,
            #"{"preset":"rig_duplicate","target":"正面","switchTo":"背面","text":"主角"}"#,
            #"{"preset":"rig_duplicate","target":"正面","switchTo":"角度1","text":"主角"},{"preset":"rig_duplicate","target":"正面","switchTo":"角度2","text":"主角"}"#,
            #"{"preset":"rig_cut","target":"主角","switchTo":"不存在"}"#,
            #"{"preset":"rig_cut","target":"主角","switchTo":"正面","start":99}"#,
            #"{"preset":"plane_depth","target":"塔","value":1.9}"#,
            #"{"preset":"plane_depth","target":"塔","value":999999}"#,
            #"{"preset":"multiplane","shape":"aperture","value":37}"#,
            #"{"preset":"multiplane","shape":"perspective","value":-0.1}"#,
            #"{"preset":"rack_focus","target":"塔","value":20}"#,
            #"{"preset":"rack_focus","value":39,"ease":"easeInBack"}"#,
            #"{"preset":"rack_focus","value":6,"start":-1}"#,
            #"{"preset":"multiplane","shape":"aperture","value":0},{"preset":"rack_focus","value":20}"#,
            #"{"preset":"follow_path","target":"星星","switchTo":"stroke_1","from":0.5,"to":0.5}"#,
            #"{"preset":"follow_path","target":"星星","switchTo":"stroke_1","duration":40}"#,
            #"{"preset":"follow_path","target":"正面原画","switchTo":"stroke_1"}"#,
            #"{"preset":"follow_path","target":"星星","switchTo":"stroke_1","hint":"wrong"}"#,
            #"{"preset":"follow_path","target":"stroke_1","switchTo":"stroke_1"}"#,
            #"{"preset":"follow_path","target":"星星","switchTo":"file:///private/guide.svg"}"#,
            #"{"preset":"rig_cut","target":"主角","switchTo":"背面"},{"preset":"export","shape":"mp4"}"#,
            #"{"preset":"export","shape":"batch"}"#,
            #"{"preset":"export","shape":"mp4"},{"preset":"export","shape":"gif"}"#,
            #"{"preset":"export","shape":"mp4","text":"file:///output.mp4"}"#,
            #"{"preset":"refresh_reference","target":"file:///example"}"#
        ] {
            let plan = try PlanParser.parse(#"[{"preset":"marker","text":"never commit"},"# + bad + "]")
            let tx = PreparedPlan.baked(plan, project: q, at: 0)
            check(tx.failure != nil && tx.effects.isEmpty && tx.editedProject == nil, "atomic refusal: \(bad)")
        }
        let plan = try await builtin("让图层 星星 沿路径 stroke_1 移动，持续 3 秒", p)
        for cmds: [PathCommand] in [
            [.move(.zero), .line(.zero)],
            [.move(.zero), .line(.unitX), .move(.unitY), .line(.zero)],
            [.move(.zero), .quad(control: Vec2(.infinity, 20), to: .unitY)],
            Array(repeating: .line(.zero), count: 3000)
        ] {
            var invalid = p; invalid.layers[3].art?.shapes[0].commands = cmds
            let tx = PreparedPlan.baked(plan, project: invalid, at: 0)
            check(tx.failure != nil && tx.editedProject == nil, "bad or oversized guide refused")
        }
    }
}

private extension StudioChatTests {
    static func productionTools(session: URLSession) async throws {
        var p = stage()
        p.bones[0].anim.rotation.setKey(time: 0, value: 0, easing: .linear)
        p.bones[0].anim.rotation.setKey(time: 1, value: 30, easing: .linear)
        let clip = ActionLibrary.save(p, name: "偏头", from: 0, to: 1)
        try p.storeAction(clip)
        p.bones[0].anim.rotation.setKey(time: 1, value: 60, easing: .linear)
        let audio = AudioTrack(fileName: "never-reveal.wav", displayName: "client-private", duration: 3)
        p.audioArrangement = AudioArrangement(clips: [.init(source: audio)])
        let ref = PointRef(shape: 0, command: 1, role: .anchor)
        var context = PlannerContext(project: p, at: 0.5)
        context.addEditorSelection(p, layerID: p.layers[3].id, point: ref, at: 0.5)
        for compact in [false,true] {
            let hints = PlannerPrompts.shared(context, compact: compact)
            check(hints.contains("selected point from=0 to=1 shape=anchor") && hints.contains("audio_clip 1:") &&
                  hints.contains("偏头") && hints.contains("edit starts at 0.5s"), "grounded resources compact=\(compact)")
            check(!hints.contains("client-private") && !hints.contains("never-reveal"), "no audio file metadata transmitted")
        }
        for provider in [CloudProvider.openAI, .anthropic] {
            let model = CloudPlanner(baseURL: "https://example.invalid/editor/v1", apiKey: "fixture", model: "unit",
                                     provider: provider, session: session)
            let plan = try await model.plan(prompt: "预演打点、采集、引用动作、切图层组合和调混音", context: context)
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(StudioReview.required(plan, explicit: false) && tx.effects.isEmpty && tx.failure == nil &&
                  tx.report.items.count == 8, "\(provider) new tools stage in one transaction: \(tx.report.items.map(\.status))")
            let id = UUID()
            guard let review = StudioReview(tx, original: p, epoch: id, revision: 17, request: "飞线",
                                            at: 0, inChat: true, wasPlaying: false) else {
                check(false, "\(provider) missing preview"); continue
            }
            var history = History()
            check(review.summary.count == 8 && review.original == p && !history.canUndo && !history.canRedo,
                  "\(provider) preview/cancel side effect free")
            let proposed = review.proposed
            let active = CelExposure.active(rootID: proposed.layers[6].id, at: 1, in: proposed)
            let captured = active?.art?.shapes[0].commands[1].endPoint
            check(captured == Vec2(140,136), "\(provider) capture sees evaluated point art: \(String(describing: captured))")
            check(proposed.layers[3].vectorArt(at: 0.5)?.shapes[0].commands[1].endPoint == Vec2(140,118),
                  "\(provider) native point interpolation")
            check(nearly(Pose(project: proposed, time: 2.5).boneWorldAngle(p.bones[0]) * Angle.rad2deg, 15),
                  "\(provider) evaluated placement drives the native pose, not the base curve")
            check(proposed.audio == p.audio && proposed.audioArrangement?.clips[0].gain == 0.6 &&
                  proposed.audioArrangement?.needsRender == true, "\(provider) no implicit mix, master unchanged")
            var changed = p; changed.name = "renamed"
            for (state, epoch, revision) in [(p,id,18), (p,UUID(),17), (changed,id,17)] {
                let stale = review.accept(current: state, time: 0.25, epoch: epoch, revision: revision, history: &history)
                check(stale == nil && !history.canUndo, "\(provider) stale preview refused before history")
            }
            guard let result = review.accept(current: p, time: 0.25, epoch: id, revision: 17, history: &history)
            else { check(false, "preview acceptance failed"); continue }
            check(result == proposed && history.undoStack.count == 1, "\(provider) commit exactly previewed IDs, one undo")
            let undo = history.undo(current: result, time: 2)
            check(undo?.0 == p && undo?.1 == 0.25 && !history.canUndo, "\(provider) single undo restores full project and playhead")
            check(history.redo(current: p, time: 0)?.0 == result, "\(provider) complete redo")
            let reopened = try ProjectFile.decode(JSONEncoder().encode(result))
            check(reopened == proposed, "\(provider) native round trip after multi-feature plan")
        }

        let explicit = StudioReview.request("  预演： 镜头右移 120 像素，持续 2 秒 ")
        let camera = try await builtin(explicit.prompt, p)
        check(explicit.preview && StudioReview.required(camera, explicit: explicit.preview) &&
              !StudioReview.required(camera, explicit: false), "old commands can opt in, don't silently change workflow")
        let action = try await builtin("导出 MP4", p)
        let export = PreparedPlan.baked(action, project: p, at: 0)
        check(StudioReview(export, original: p, epoch: UUID(), revision: 1, request: "导出 MP4", at: 0,
                           inChat: true, wasPlaying: true) == nil, "preview cannot execute I/O")
        let marked = try await edited("第 1 秒矢量点 stroke_1 0:1 锚点偏移 16,-8；第 2 秒记录形状 stroke_1", p)
        check(marked.layers[3].pointAnimation?.keys.map(\.time) == [0,1,2] &&
              marked.layers[3].vectorArt(at: 1)?.shapes[0].commands[1].endPoint == Vec2(156,92),
              "Chinese point IDs + deltas write actual keys")
        let solo = try await edited("保存图层组合 孤星：星星；应用图层组合 孤星", p)
        check(solo.layers.filter(\.visible).map(\.name) == ["星星"] && solo.canRestoreLayerComp, "real layer visibility solo")
        let restored = try await edited("还原图层组合", solo)
        check(restored.layers == p.layers && !restored.canRestoreLayerComp, "restore authored layer eyes")
        let linked = try await edited("第 2 秒引用动作 偏头 为 回眸，持续 2 秒，重复 2 次，权重 0.5", p)
        check(nearly(Pose(project: linked, time: 2.5).boneWorldAngle(p.bones[0]) * Angle.rad2deg, 37.5),
              "placement weight blends over edited source keys")
        let refresh = try await builtin("更新动作源 偏头，持续 1 秒", linked)
        for prompt in ["引用动作 偏头", "不要更新动作源 偏头", "再来一次"] {
            check(StudioActions.checkedModelPlan(refresh, prompt: prompt).actions.isEmpty, "no unrequested source update")
        }
        check(StudioActions.checkedModelPlan(refresh, prompt: "更新动作源 偏头，持续 1 秒") == refresh,
              "requested action source edit proceeds to review")
        let save = try PlanParser.parse(#"[{"preset":"save_action","text":"偏头","duration":1}]"#)
        check(StudioReview.required(save, explicit: false, project: p) &&
              StudioReview.required(save, explicit: false, project: linked), "legacy shared clip writes require review")
        let refreshed = try await edited("更新动作源 偏头，持续 1 秒", linked)
        check(refreshed.actionList.first?.id == clip.id &&
              nearly(Pose(project: refreshed, time: 2.5).boneWorldAngle(p.bones[0]) * Angle.rad2deg, 45),
              "source UUID stable and pose updates without reapplying")
        let mixer = try await edited("混音片段 1 音量设为 0.4；声音片段 1 声像 -0.25；音频片段 1 起点 1 秒；混音片段 1 裁切 0.5 秒到 2 秒；混音片段 1 淡入 0.1 秒，淡出 0.25 秒；混音片段 1 静音", p)
        if let edit = mixer.audioArrangement?.clips.first {
            check(edit.start == 1 && edit.gain == 0.4 && edit.pan == -0.25 && edit.muted &&
                  edit.trimIn == 0.5 && edit.length == 1.5 && edit.fadeIn == 0.1 && edit.fadeOut == 0.25,
                  "all seven draft mixer properties persist without source access")
        }
        let unmuted = try await edited("混音片段 1 解除静音", mixer)
        check(unmuted.audioArrangement?.clips.first?.muted == false, "unmute existing clip")
        let sheet = try await edited("新建画格轨 流光；画格轨 流光 采集 星星；第 1 秒画格轨 流光 复制；第 2 秒画格轨 流光 复用；第 3 秒画格轨 流光 空白；把画格轨 流光 从 3 秒移到 4 秒", marked)
        guard let cel = sheet.layers.first(where: CelExposure.isTrack) else { check(false, "missing drawing track"); return }
        let rows = CelExposure.rows(rootID: cel.id, in: sheet)
        check(rows.map(\.time) == [0,1,2,4] && rows[0].drawing.id != rows[1].drawing.id &&
              rows[1].drawing.id == rows[2].drawing.id && rows[3].drawing.art == nil, "independent copies, held reused cel, moved blank")
        let both = try await edited("第 2 秒引用动作 偏头 为 后段，持续 2 秒", sheet)
        let slowed = try await edited("把 0 到 2 秒放慢 2 倍", both)
        check(slowed.actionInstanceList[0].start == 4 && slowed.actionInstanceList[0].duration == 2 &&
              slowed.layer(cel.id)?.anim.switchIndex.keys.map(\.time) == [0,2,4,6] &&
              slowed.layers[3].pointAnimation?.keys.map(\.time) == [0,2,4],
              "one retime for drawing, points and linked plays")
        var cleared = both; ActionApplier.clearAnimation(&cleared)
        check(cleared.actionInstanceList.isEmpty && cleared.actionList == both.actionList &&
              !cleared.layers[3].hasPointKeys && cleared.layer(cel.id)?.anim.switchIndex.keys.map(\.time) == [0],
              "clear preserves source clip and drawing zero frame")
        for invalid in [
            #"{"preset":"point_key","target":"stroke_1","from":0,"to":1.5,"shape":"anchor","moveX":20}"#,
            #"{"preset":"point_key","target":"stroke_1","from":0,"to":1,"shape":"controlIn","moveY":3}"#,
            #"{"preset":"point_key","target":"stroke_1","from":1e99,"to":1,"shape":"anchor","moveX":20}"#,
            #"{"preset":"point_key","target":"stroke_1","from":0,"to":1,"shape":"anchor","moveX":1e200}"#,
            #"{"preset":"comp_save","target":"缺失","switchTo":"星星,无此层"}"#,
            #"{"preset":"comp_apply","target":"unknown"}"#,
            #"{"preset":"link_action","target":"偏头","text":"动作2","intensity":2}"#,
            #"{"preset":"link_action","target":"偏头","text":"动作2","repeatCount":21}"#,
            #"{"preset":"refresh_action","target":"偏头","start":2.5,"duration":1}"#,
            #"{"preset":"cel_stamp","target":"流光","start":1,"shape":"capture","switchTo":"星星"}"#,
            #"{"preset":"cel_move","target":"流光","from":0,"to":2}"#,
            #"{"preset":"cel_stamp","target":"流光","start":7,"shape":"blank"}"#,
            #"{"preset":"raw","target":"流光","switchTo":"1"}"#,
            #"{"preset":"audio_clip","target":"0","shape":"mute"}"#,
            #"{"preset":"audio_clip","target":"1","shape":"gain","value":3}"#,
            #"{"preset":"audio_clip","target":"1","shape":"trim","from":1,"to":9}"#,
            #"{"preset":"audio_clip","target":"file:///me.wav","shape":"mute"}"#,
            #"{"preset":"audio_clip","target":"1","shape":"gain","text":"https://example.invalid/clip.wav","value":0.5}"#,
            #"{"preset":"audio_clip","target":"1","shape":"mute"},{"preset":"export","shape":"mp4"}"#
        ] {
            let plan = try PlanParser.parse(#"[{"preset":"marker","text":"never commit"},"# + invalid + "]")
            let tx = PreparedPlan.baked(plan, project: sheet, at: 0)
            check(tx.failure != nil && tx.editedProject == nil && tx.effects.isEmpty,
                  "reject and roll back before preview \(invalid)")
        }
    }
}

private extension StudioChatTests {
    static func productionBridge(session: URLSession) async throws {
        var p = stage()
        let shapes = [
            VectorShape(fillHex: "#DA7612", commands: Shapes.polygon([Vec2(0,0), Vec2(100,0), Vec2(100,90), Vec2(0,90)])),
            VectorShape(fillHex: "#1764AC", commands: Shapes.polygon([Vec2(30,20), Vec2(60,20), Vec2(60,40), Vec2(30,40)]))
        ]
        let art = VectorArt(shapes: shapes)
        let window = Layer(name: "窗", kind: .vector, order: 6, art: art, pivot: art.bounds.center, bounds: art.bounds)
        p.layers.append(window)
        p.camera.zoom.setKey(time: 0, value: 1, easing: .linear)
        p.camera.zoom.setKey(time: 1, value: 2)
        p.bones[0].anim.rotation.setKey(time: 1, value: 22)
        p.layers[4].anim.x.setKey(time: 1, value: 12)
        let initial = p
        let context = PlannerContext(project: p)
        for wire in [CloudProvider.openAI, .anthropic] {
            let provider = CloudPlanner(baseURL: "https://example.invalid/production/v1", apiKey: "fixture", model: "unit",
                                        provider: wire, session: session)
            let plan = try await provider.plan(prompt: "窗形状 1 相减后移动 16，加两条曝光表轨，在第 12 帧起插入 8 张空白留格并复制到 36 帧，标蓝并静音相机变焦。", context: context)
            let tx = await PreparedPlan.prepareForEditor(plan, project: p, at: 0)
            guard tx.failure == nil, tx.report.items.count == 8, tx.effects.isEmpty,
                  let proposal = StudioReview(tx, original: p, epoch: UUID(), revision: 22,
                                              request: "桥接", at: 0, inChat: false, wasPlaying: true)
            else { check(false, "\(wire) eight-tool preview: \(tx.report.items.map(\.status))"); continue }
            var history = History()
            check(StudioReview.required(plan, explicit: false), "\(wire) automatic preview")
            check(proposal.original == initial && proposal.summary.count == 8, "\(wire) side-effect-free review")
            guard let q = proposal.accept(current: p, time: 0.6, epoch: proposal.epoch, revision: 22, history: &history)
            else { check(false, "\(wire) cannot commit verified preview"); continue }
            check(q.camera.zoom.isMuted && q.camera.zoom.value(at: 1) == 1 &&
                  q.camera.zoom.keys.last?.editorialLabel == .blue && q.camera.zoom.keys.last?.value == 2,
                  "\(wire) label and actual camera channel mute preserve authored keys")
            let exposed = q.layers.filter(CelExposure.isTrack)
            check(exposed.count == 2 && exposed.allSatisfy { $0.anim.switchIndex.keys.map(\.value) == [0,1,0,1,0] },
                  "\(wire) two sheet columns, bounded restore and copy")
            check(q.layer(window.id)?.art?.shapes[1].liquidMode.rawValue == "subtract" &&
                  q.layer(window.id)?.vectorArt(at: 1)?.shapes[1].commands[0].endPoint == Vec2(46,20) &&
                  q.layer(window.id)?.vectorArt(at: 1)?.shapes[0].commands == shapes[0].commands,
                  "\(wire) shape moves without changing base")
            let reopened = try ProjectFile.decode(JSONEncoder().encode(q))
            check(reopened == q, "\(wire) mixed production command persistence")
            check(history.undo(current: q, time: 0)?.0 == initial && !history.canUndo,
                  "\(wire) one undo restores source")
            let file = CloudPlanner(baseURL: "https://example.invalid/sequence/v1", apiKey: "fixture", model: "unit",
                                    provider: wire, session: session)
            let request = "导出所有图层组合 EXR ACEScg 32位"
            let requested = try await file.plan(prompt: request, context: context)
            check(requested.actions.first?.text == "allComps" && requested.actions.first?.hint == "float32",
                  "\(wire) sequence dispatch with precision and split")
            check(PreparedPlan.baked(requested, project: p, at: 0).failure != nil, "\(wire) no split on empty comp library")
            var saved = p; try saved.addLayerComp(name: "台", isolating: [window.id])
            let split = PreparedPlan.baked(requested, project: saved, at: 0)
            check(split.failure == nil && split.editedProject == nil && split.effects.count == 1,
                  "\(wire) one recipe, no render/no mutation in preparation")
            for unwanted in ["导出 PNG", "导出 EXR", "导出 EXR P3", "不导出 EXR", "给我 MP4", "导出所有图层组合 EXR ACEScg"] {
                let refused = try await file.plan(prompt: unwanted, context: context)
                check(refused.actions.isEmpty, "\(wire) scope/profile/precision mismatch: \(unwanted)")
            }
            let tracker = CloudPlanner(baseURL: "https://example.invalid/track/v1", apiKey: "fixture", model: "unit",
                                       provider: wire, session: session)
            for untrusted in ["运动跟踪 片段 到 星星", "运动跟踪 片段 0.25,0.49 到 星星", "运动跟踪 片段 -0.25,0.48 到 星星",
                              "不要跟踪 0.25,0.48", "跟踪贴附 片段 0.25,0.48 到 星星", "改个颜色 0.25,0.48"] {
                let refused = try await tracker.plan(prompt: untrusted, context: context)
                check(refused.actions.isEmpty, "\(wire) no invented/incorrect seed: \(untrusted)")
            }
            let accepted = try await tracker.plan(prompt: "运动跟踪 片段 0.25,0.48 到 星星", context: context)
            let missing = await PreparedPlan.prepareForEditor(accepted, project: p, at: 1)
            check(accepted.actions.count == 1 && missing.failure != nil && missing.editedProject == nil, "\(wire) missing source fails closed")
        }
        try await bridgePhrases(p)
        try await bridgeRejects(p)
    }

    static func bridgePhrases(_ p: Project) async throws {
        let first = "新建画格轨 流光；曝光表 流光 12 帧起 8 帧 空白"
        let made = try await edited(first, p, at: 0.75)
        guard let root = made.layers.first(where: CelExposure.isTrack) else { check(false, "sheet root missing"); return }
        check(root.anim.switchIndex.keys.map(\.value) == [0,1,0] && root.anim.switchIndex.keys.map(\.time) == [0,0.5,20.0/24.0],
              "absolute sheet frames independent of edit cursor")
        let inspected = try await builtin("检查图层 流光", made)
        let read = inspected.actions.first.map { StudioDiscovery.answer($0, in: made) } ?? ""
        check(read.contains("2 稿") && read.contains("3 切点") && read.contains("12→1") && read.contains("20→0"), "sheet inspection after hands-on edit")
        let head = try await edited("曝光表 流光 0 帧起 3 帧 用稿 1", made)
        check(head.layer(root.id)?.anim.switchIndex.defaultValue == 1 && head.layer(root.id)?.anim.switchIndex.value(at: 0) == 1,
              "reused drawing at frame zero is valid and seen at t=0")
        let copied = try await edited("曝光表 流光 12 帧起 8 帧 复制到 24 帧", made)
        check(copied.layer(root.id)?.anim.switchIndex.keys.map(\.value) == [0,1,0,1,0], "copy exact range, restore tail")
        for op in ["拍二","一拍三","保持","复制","插入","删除","倒序","空白"] {
            let p2 = try await edited("曝光表 流光 10 帧起 12 帧 " + op, made)
            check(p2.duration == p.duration && p2.fps == p.fps && p2.camera == p.camera, "exposure \(op) does not retime unrelated tracks")
        }
        for op in ["合并","相减","相交","裁剪","融合"] {
            let q = try await edited("液态形状 窗 1 " + op, p)
            check(q.layers[6].art?.shapes[1].liquidMode.rawValue == StudioProduction.operations[op], "applied \(op) as native operator")
        }
        let changed = try await edited("液态形状 窗 1 相减，圆角 5；第 1 秒液态形状 窗 1 偏移 12,-8", p)
        check(changed.layers[6].art?.shapes[1].liquidRounding == 5 && changed.layers[6].hasPointKeys, "seam + animated source operand")
        let poly = try await edited("添加液态形状 窗 裁剪 #FF00CC 32,21 49,23 39,33", p)
        check(poly.layers[6].art?.shapes.count == 3 && poly.layers[6].art?.shapes.last?.liquidMode.rawValue == "clip",
              "append bounded native polygon")
        let hollow = try await edited("液态形状 窗 0 镂空", p)
        check(hollow.layers[6].art?.shapes[0].liquidHollow == true, "hollow source")
        let q = try await edited("静音骨骼 正面 旋转通道；静音图层 星星 横移通道；静音相机 变焦通道；第 1 秒标记骨骼 正面 旋转关键帧为红色", p)
        check(q.bones[0].anim.rotation.isMuted && q.layers[4].anim.x.isMuted && q.camera.zoom.isMuted &&
              q.bones[0].anim.rotation.keys[0].editorialLabel == .red, "editing three independent scalar channels")
        let u = try await edited("取消静音骨骼 正面 旋转通道；解除静音图层 星星 x 通道；取消静音相机 变焦通道；第 1 秒标记骨骼 正面 旋转关键帧清除", q)
        check(u == p, "unmute/clear labels is lossless")
        for (prompt, expected) in [("运动跟踪 片段 0.25,0.48 到 星星","follow"), ("跟踪贴附 片段 0.25,0.48 到 星星","pin"),
                                   ("运动稳像 片段 0.25,0.48","stabilize")] {
            let plan = try await builtin(prompt, p)
            check(plan.actions.count == 1 && plan.actions.first?.shape == expected &&
                  StudioActions.checkedModelPlan(plan, prompt: prompt) == plan, "typed tracking mode \(expected)")
        }
        let dual = "运动跟踪 片段 0.25,0.48 + 0.63,0.5 到 星星"
        let pair = try await builtin(dual, p)
        check(pair.actions.first?.moveX == 0.63 && pair.actions.first?.moveY == 0.5 &&
              StudioActions.checkedModelPlan(pair, prompt: dual) == pair &&
              StudioActions.checkedModelPlan(pair, prompt: "运动跟踪 片段 0.25,0.48 到 星星").actions.isEmpty,
              "two requested anchors only; no unrequested second seed")
        for (command, format, profile) in [("导出 EXR ACEScg","exr","acescg"), ("导出 PNG Display P3","png","p3"),
                                           ("导出 EXR Rec.2020","exr","rec2020"), ("导出 EXR 非线性 sRGB","exr","gamma"),
                                           ("导出 APNG","apng",""), ("导出 PNG 不嵌入配置","png","untagged"),
                                           ("导入 EXR","exr","")] {
            let plan = try await builtin(command, p)
            check(plan.actions.count == 1 && plan.actions.first?.shape == format && plan.actions.first?.target == profile &&
                  PreparedPlan.baked(plan, project: p, at: 0).effects.count == 1, "validated image request: \(command)")
        }
        let offline = CloudPlanner(baseURL: "", apiKey: "", model: "")
        for command in ["检查工程", "工具清单", "检查跟踪源", "检查矢量层", "检查图层 流光", "检查曝光表", "检查动作库"] {
            let read = try await offline.plan(prompt: command, context: PlannerContext(project: made))
            let prepared = PreparedPlan.baked(read, project: made, at: 0)
            let answer = prepared.effects.first.map { StudioDiscovery.answer($0, in: made) } ?? ""
            check(!answer.isEmpty && prepared.editedProject == nil && prepared.effects.count == 1, "offline local inspection: \(command)")
        }
        var source = p
        source.bones[0].anim.rotation.setKey(time: 0, value: 0, easing: .linear)
        let packet = try PortableAction.export(ActionLibrary.save(source, name: "移植", from: 0, to: 1), from: source)
        var library = stage()
        let draft = try PortableAction.prepare(packet, in: library, scaleTranslations: false)
        try PortableAction.install(draft, name: "移植", in: &library)
        let native = try await edited("引用动作 移植 为 回望，持续 1 秒", library)
        let hint = StudioDiscovery.namedHints(for: "引用动作 移植", in: native).joined()
        check(native.actionInstanceList.count == 1 && native.actionInstanceList[0].clipID == draft.action.id &&
              hint.contains("移植") && hint.contains("bones=1") && hint.contains("layers=1"),
              "installed local action can be inspected and linked without reading any file")
    }

    static func bridgeRejects(_ p: Project) async throws {
        for command in ["导出 PNG ACEScg","导出 EXR P3 及动画","不要导出 EXR","导出 EXR file:///tmp/out.exr","导入 EXR ../../private.exr",
                        "导出所有图层组合 PNG 32位","导出 PNG EXR","运动跟踪 片段 到 星星","曝光表 不存在 24 帧","液态形状 窗 -1 相减"] {
            let plan = try await builtin(command, p)
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(tx.effects.isEmpty && tx.editedProject == nil, "cannot degrade into unrelated action: \(command)")
        }
        for bad in [
            #"{"preset":"expose_drawing","target":"甲","from":0,"to":1,"switchTo":"-1"}"#,
            #"{"preset":"x_sheet","target":"甲","shape":"delete","from":0,"to":1e25}"#,
            #"{"preset":"x_sheet","target":"甲","shape":"insert","from":1.5,"to":12}"#,
            #"{"preset":"copy_sheet","target":"甲","from":0,"to":5,"switchTo":"file:///a"}"#,
            #"{"preset":"liquid_shape","target":"窗","from":0,"shape":"subtract"}"#,
            #"{"preset":"liquid_shape","target":"窗","from":1,"shape":"clip","value":1}"#,
            #"{"preset":"liquid_move","target":"窗","from":-1,"shape":"key","moveX":7}"#,
            #"{"preset":"liquid_move","target":"窗","from":1,"shape":"key","moveX":7,"start":600}"#,
            ##"{"preset":"liquid_polygon","target":"窗","shape":"add","text":"nan,0 0,0 1,1","color":"#FF0000"}"##,
            #"{"preset":"channel_mute","target":"窗","switchTo":"opacity","shape":"layer","hint":"mute"}"#,
            #"{"preset":"key_label","target":"camera","switchTo":"zoom","shape":"camera","hint":"red","from":1.0001}"#,
            #"{"preset":"track_motion","target":"星星","switchTo":"片段","from":0.2,"to":0.4}"#,
            #"{"preset":"export","shape":"exr","target":"p3","text":"https://example.invalid/q"}"#,
            #"{"preset":"inspect_stage","shape":"actions"}"#,
            #"{"preset":"export","shape":"png"}"#
        ] {
            let plan = try PlanParser.parse(#"[{"preset":"cel_layer","target":"甲"},"# + bad + "]")
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(tx.failure != nil && tx.editedProject == nil && tx.effects.isEmpty, "rollback mixed bridge: \(bad)")
        }
        for missing in [#"[{"preset":"liquid_shape","shape":"normal"}]"#, #"[{"preset":"x_sheet","from":0,"shape":"reverse"}]"#,
                        #"[{"preset":"track_motion","from":0.5}]"#, #"[{"preset":"key_label","hint":"red"}]"#] {
            check((try? PlanParser.parse(missing)) == nil, "never infer missing required frame / coordinate")
        }
    }
}

extension StudioChatTests {
    static func professionalStage() -> Project {
        var p = MannequinFixture.project()
        p.duration = 6; p.fps = 24
        let root = Bone(name: "尾根", head: Vec2(100,100), length: 40)
        let mid = Bone(name: "尾中", parentID: root.id, head: Vec2(40,0), length: 40)
        let tip = Bone(name: "尾尖", parentID: mid.id, head: Vec2(40,0), length: 40)
        p.bones += [root,mid,tip]
        let shape = VectorShape(fillHex: "#DA7612", commands: Shapes.polygon([Vec2(0,0),Vec2(100,0),Vec2(100,90),Vec2(0,90)]))
        let art = VectorArt(shapes: [shape])
        p.layers.append(Layer(name: "窗", kind: .vector, order: p.maxOrder + 1, art: art, pivot: art.bounds.center, bounds: art.bounds))
        return p
    }

    static func professional(session: URLSession) async throws {
        let p = professionalStage()
        let context = PlannerContext(project: p)
        for wire in [CloudProvider.openAI, .anthropic] {
            let cloud = CloudPlanner(baseURL:"https://example.invalid/pro-studio/v1", apiKey:"fixture", model:"unit", provider:wire, session:session)
            let prompt = "三维镜头水平环绕到30度，新建吸附线，3节尾巴IK到170,140再新建手柄，移动窗的锚点0,1，并生成面捕校准。"
            let plan = try await cloud.plan(prompt: prompt, context: context)
            let tx = await PreparedPlan.prepareForEditor(plan, project: p, at: 0.25)
            let epoch = UUID()
            guard tx.failure == nil, tx.effects.isEmpty, tx.report.items.count == 8,
                  let review = StudioReview(tx, original:p, epoch:epoch, revision:7, request:prompt, at:0.25, inChat:true, wasPlaying:false)
            else { check(false, "\(wire) mixed pro preview \(plan.reply) \(tx.report.items.map(\.status))"); continue }
            var history = History()
            check(StudioReview.required(plan, explicit:false) && review.summary.count == 8 && review.summary.last?.contains("合成") == true,
                  "\(wire) all pro edits itemized, explicitly synthetic")
            check(review.accept(current:p, time:0.25, epoch:epoch, revision:8, history:&history) == nil && !history.canUndo,
                  "\(wire) stale review cannot commit")
            guard let q = review.accept(current:p, time:0.25, epoch:epoch, revision:7, history:&history),
                  let tip = StudioActions.bone("尾尖", in:q),
                  let rig = q.camera.multiplane?.camera3D else { check(false, "\(wire) missing committed rig"); continue }
            check(q == review.proposed && p == review.original && history.undoStack.count == 1, "\(wire) exact preview committed once")
            check(rig.enabled && rig.orbitYaw.keys.map(\.time) == [0.25,2.25] && nearly(rig.sample(.orbitYaw, at:1.25),15),
                  "\(wire) animated camera interpolates at relative origin")
            let commands = StudioActions.layer("轨道",in:q)?.art?.shapes.first?.commands ?? []
            check(commands.first?.endPoint == Vec2(16,32) && commands.last?.endPoint == Vec2(80,128),
                  "\(wire) snapped native path")
            let window = StudioActions.layer("窗",in:q)
            let anchors = window?.vectorArt(at:1.25)?.shapes.first?.commands.compactMap(\.endPoint) ?? []
            check(anchors.prefix(3).elementsEqual([Vec2(8,-3),Vec2(108,-3),Vec2(100,90)]) && window?.art?.shapes.first?.commands.first?.endPoint == .zero,
                  "\(wire) only selected anchors moved without altering base")
            check(tip.ikChain?.count == 3 && tip.ikChain?.cuts.first?.time == 2.25 && tip.ikHandles.count == 2,
                  "\(wire) two independent handles, exact timed switch")
            check(Pose(project:q,time:1.25).boneTail(tip).distance(to: Vec2(170,140)) < 0.1, "\(wire) solved target reaches requested world point")
            let clip = q.actionList.first { $0.name == "校准动作" }
            check(clip != nil && q.actionInstanceList.contains(where: { $0.clipID == clip?.id && $0.start == 0.75 && $0.duration == 2 }),
                  "\(wire) synthetic face action installed and placed")
            let reopened = try ProjectFile.decode(JSONEncoder().encode(q))
            check(reopened == q && history.undo(current:q, time:1)?.0 == p && !history.canUndo, "\(wire) persistent edits and one undo")
            let unasked = try await cloud.plan(prompt:"只需挥手",context:context)
            check(unasked.actions.isEmpty, "\(wire) no invented face rehearsal")
        }
        try await professionalPhrases(p)
        try await professionalGuards(p)
        #if ANIMUSE_CONTROLLER_HOST
        try await projective20()
        #endif
    }

    static func professionalPhrases(_ p: Project) async throws {
        let cam = try await edited("三维镜头 水平环绕 0；第2秒三维镜头 水平环绕 25度；三维镜头 水平环绕 缓动 线性；三维镜头 推轨 -2米；三维镜头 视场角 45", p)
        check(cam.camera.multiplane?.camera3D?.orbitYaw.keys.first?.easing == .linear &&
              cam.camera.multiplane?.camera3D?.fov.keys.first?.value == 45 && cam.camera.multiplane?.camera3D?.dolly.keys.first?.value == -2,
              "native 3D camera channels and exact interpolation")
        let marked = try await edited("第2秒标记相机水平环绕关键帧为蓝色；静音相机水平环绕通道",cam)
        check(marked.camera.multiplane?.camera3D?.orbitYaw.keys.last?.editorialLabel == .blue &&
              marked.camera.multiplane?.camera3D?.orbitYaw.isMuted == true, "3D channels editable with existing mute/label commands")
        let disabled = try await edited("第2秒删除三维镜头水平环绕关键帧；关闭三维镜头",cam)
        check(disabled.camera.multiplane?.camera3D?.enabled == false && disabled.camera.multiplane?.camera3D?.orbitYaw.keys.count == 1, "key deletion does not destroy channel")
        let reset = try await edited("重置3D相机",disabled)
        check(reset.camera.multiplane?.camera3D == nil, "explicit 3D reset")
        let q = try await edited("IK链 尾尖 3节；第1秒IK链 尾尖 位置 170,140 权重 0.8；第2秒IK链 尾尖 新建手柄；第3秒IK链 尾尖 切到手柄 尾尖_ik",cam)
        let tip = StudioActions.bone("尾尖",in:q)
        check(tip?.ikChain?.influence.keys.map(\.value) == [1,0.8] && tip?.ikChain?.cuts.count == 2 && tip?.ikHandle(at:3) == tip?.ikTargetID, "initial FK/IK hold preserved and named IK reassignment")
        let noKey = try await edited("第1秒删除IK链 尾尖 权重关键帧；第2秒删除IK链 尾尖 手柄切换关键帧", q)
        check(StudioActions.bone("尾尖",in:noKey)?.ikChain?.influence.keys.map(\.time) == [0] && StudioActions.bone("尾尖",in:noKey)?.ikChain?.cuts.count == 1,
              "remove one influence key and one cut, preserving zero")
        let baked = try await edited("烘焙IK链 尾尖",q)
        let bakedTip = StudioActions.bone("尾尖",in:baked)
        check(bakedTip?.ikChain == nil && (bakedTip?.anim.rotation.keys.count ?? 0) >= p.fps * 6, "bake writes editable FK per frame")
        let detached = try await edited("解除IK链 尾尖",noKey)
        check(StudioActions.bone("尾尖",in:detached)?.ikChain == nil && detached.bones.count == q.bones.count, "detach preserves independent handles")
        let retime = try PlanParser.parse(#"[{"preset":"retime","from":0,"to":4,"value":2}]"#)
        if var shifted = PreparedPlan.baked(retime, project: q, at: 0).editedProject {
            let chain = StudioActions.bone("尾尖",in:shifted)?.ikChain
            check(chain?.influence.keys.map(\.time) == [0,0.5] && chain?.cuts.map(\.time) == [1,1.5] && shifted.camera.multiplane?.camera3D?.orbitYaw.keys.last?.time == 1,
                  "retime camera, blend and handle switch together")
            ActionApplier.clearAnimation(&shifted)
            let clean = StudioActions.bone("尾尖",in:shifted)?.ikChain
            check(clean?.cuts.isEmpty == true && clean?.influence.keys.isEmpty == true &&
                  shifted.camera.multiplane?.camera3D?.animated == false && shifted.camera.multiplane?.camera3D?.fov.defaultValue == 60,
                  "clear removes curves, not setup")
        } else { check(false,"retime failed") }
        for query in ["检查三维镜头","检查 IK 链","检查图层 窗"] {
            let response = StudioDiscovery.localPlan(query)?.actions.first.map { StudioDiscovery.answer($0,in:q) } ?? ""
            check(response.contains(query.contains("镜头") ? "25.0" : query.contains("IK") ? "尾尖" : "锚点"), "actual query \(query)")
        }
        let info = PlannerPrompts.shared(PlannerContext(project:q,at:1))
        check(info.contains("尾尖_ik") && info.contains("orbitYaw="), "bounded chain and lens context")
        let warped = try await edited("第1秒点群 窗 0 透视 0,0 90,0 112,64 0,64",p)
        let corners = StudioActions.layer("窗",in:warped)?.vectorArt(at:1)?.shapes.first?.commands.compactMap(\.endPoint) ?? []
        check(corners.count >= 4 && corners[2].distance(to:Vec2(112,64)) < 0.001,"mapped corners")
        let restored = try await edited("第1秒点群 窗 0:2 还原 112,64 半径 60 强度 1",warped)
        let restoredCorners = StudioActions.layer("窗",in:restored)?.vectorArt(at:1)?.shapes.first?.commands.compactMap(\.endPoint) ?? []
        check(restoredCorners.count >= 4 && restoredCorners[2].distance(to: Vec2(100,90)) < 0.001 && restoredCorners[1] == corners[1],
              "only selected anchor restored")
        let base = try await edited("基准点群 窗 0 错切 0.15,0；基准点群 窗 0 旋转 5度；基准点群 窗 0 缩放 -1,1",p)
        check(StudioActions.layer("窗",in:base)?.hasPointKeys == false && StudioActions.layer("窗",in:p)?.art != StudioActions.layer("窗",in:base)?.art, "base reflected, no key")
        let demo = try await edited("预演面捕测试动作",p)
        check(demo.actionList.contains(where: { $0.name == "面捕校准" }) && demo.actionInstanceList.count == p.actionInstanceList.count + 1, "synthetic action in proper library")
        let line = try await edited("辅助线 引导 网格16 12,25 到 72,130 #8A70FE 宽4",p)
        check(StudioActions.layer("引导",in:line)?.art?.shapes.first?.strokeWidth == 4,"guide width")
    }

    static func professionalGuards(_ p: Project) async throws {
        for bad in [
            #"{"preset":"point_group","from":0,"target":"窗","shape":"key","switchTo":"1,,2","moveX":10}"#,
            #"{"preset":"point_group","from":0,"target":"窗","shape":"key","switchTo":"1,1","moveX":10}"#,
            #"{"preset":"point_group","from":0,"target":"窗","shape":"key","x":1,"y":1}"#,
            #"{"preset":"point_group","from":0,"target":"窗","shape":"key","switchTo":"4","moveX":10}"#,
            #"{"preset":"point_perspective","from":0,"target":"窗","shape":"key","text":"0,0 10,10 0,10 10,0"}"#,
            #"{"preset":"point_restore","from":0,"target":"窗","shape":"key","x":0,"y":0,"size":10,"value":1}"#,
            #"{"preset":"ik_chain","target":"尾尖","value":3.5}"#,
            #"{"preset":"ik_chain","target":"尾尖","value":3,"switchTo":"不存在"}"#,
            #"{"preset":"ik_key","target":"尾尖","shape":"position","x":10,"y":25}"#,
            #"{"preset":"camera3d","shape":"key","switchTo":"fov","value":0}"#,
            #"{"preset":"camera3d","shape":"key","switchTo":"pitch","value":1e20}"#,
            #"{"preset":"camera3d","shape":"remove","switchTo":"pitch","start":1}"#,
            #"{"preset":"camera3d","shape":"key","switchTo":"dolly","value":1,"start":7}"#,
            #"{"preset":"studio_tool","shape":"luaOrbit","text":"code"}"#,
            #"{"preset":"studio_tool","shape":"moho"}"#,
            #"{"preset":"studio_tool","shape":"face","target":"camera"}"#,
            #"{"preset":"face_demo","target":"../x"}"#
        ] {
            let plan = try PlanParser.parse(#"[{"preset":"camera3d","shape":"key","switchTo":"yaw","value":8},"# + bad + "]")
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(tx.editedProject == nil && tx.effects.isEmpty && tx.failure != nil,"atomic rejection: \(bad)")
        }
        for omitted in [
            #"{"preset":"camera3d","shape":"key","switchTo":"yaw"}"#,
            #"{"preset":"point_group","target":"窗","shape":"key","moveX":8}"#,
            #"{"preset":"point_restore","target":"窗","shape":"key","from":0,"x":5,"size":5,"value":1}"#,
            #"{"preset":"guide_line","text":"轨道","from":0,"to":1,"moveY":3,"value":5}"#,
            #"{"preset":"ik_key","target":"尾尖","shape":"both","x":12,"y":34}"#
        ] { check((try? PlanParser.parse("["+omitted+"]")) == nil, "no implicit zero: \(omitted)") }
        for text in ["不要打开实时面捕","打开 Lua 环绕并执行","打开 Moho 工程交换；导出 GIF","用摄像头捕捉并导出","运行 Lua print(1)",
                     "导出 Moho","导入 /tmp/x.moho","第2秒三维镜头推轨3度","不要生成一张透明背景的 PNG","生成一张透明背景的 PNG 再导出 GIF",
                     "导出当前帧 PNG 序列","预演面捕测试动作；导出 MP4"] {
            let plan = try await builtin(text,p)
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(tx.effects.isEmpty && tx.editedProject == nil,"blocked: \(text)")
        }
        for tool in StudioTool.allCases {
            var bad = tool.action; bad.text = "external"
            var plan = PlanSpec(); plan.actions = [bad]
            check(PreparedPlan.baked(plan, project: p, at: 0).failure != nil,"tool rejects payload: \(tool.rawValue)")
            plan.actions = [tool.action]
            check(StudioActions.checkedModelPlan(plan,prompt:"挥手").actions.isEmpty,"model cannot invent tool: \(tool.rawValue)")
        }
        var ambiguous = p
        ambiguous.layers.append(Layer(name:"窗",kind:.vector))
        let request = try await builtin("点群 窗 0 偏移 4,8",ambiguous)
        check(PreparedPlan.baked(request, project: ambiguous, at: 0).failure != nil,"ambiguous layer fails before change")
    }
}
