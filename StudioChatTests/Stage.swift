import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    // Only JSON returned by a mock URLProtocol is simulated. The dispatcher,
    // edits, pose sampling, persistence, review and history are production code.
    static let stageScripts: [(id:String,prompt:String,wire:String)] = [
        ("lanes","新建骨骼层 主演 根 手；新建音频层 旁白 片段1；新建注释层 提示 0到2秒：私有场记橙；启用视频层 参考；启用模型层 盒；专用层播放 参考 偏移0.125 速度0.5 循环；专用层时段 旁白 0.5到2秒；审片标记 第12帧：私有审片蓝",#"""
        {"actions":[
          {"preset":"lane_bone","target":"主演","switchTo":"手"},
          {"preset":"lane_audio","target":"旁白","from":1},
          {"preset":"lane_note","target":"提示","from":0,"to":2,"text":"私有场记橙"},
          {"preset":"lane_video","target":"参考"},
          {"preset":"lane_mesh","target":"盒"},
          {"preset":"lane_playback","target":"参考","from":0.125,"value":0.5,"hint":"loop"},
          {"preset":"lane_range","target":"旁白","from":0.5,"to":2},
          {"preset":"review_note","target":"timeline","from":12,"text":"私有审片蓝"}
        ]}
        """#),
        ("follow","停用专用层 旁白；专用层时段 主演 0.25到3秒；专用层播放 盒 偏移0.05 速度2 循环；第1秒保姿绑定 徽章 到 手；隐藏控制骨 手,袖；实时跟随 袖 源 手 延迟3帧 混合0.75；透视转身 正面 到 侧面 0.5到1.5秒 转角90 交接0.5；骨架组 主角 默认 侧面",#"""
        {"actions":[
          {"preset":"lane_mute","target":"旁白","hint":"mute"},
          {"preset":"lane_range","target":"主演","from":0.25,"to":3},
          {"preset":"lane_playback","target":"盒","from":0.05,"value":2,"hint":"loop"},
          {"preset":"rig_bind_offset","target":"徽章","switchTo":"手","start":1},
          {"preset":"rig_controls","target":"手","switchTo":"袖","shape":"list","hint":"hide"},
          {"preset":"fk_follow","target":"袖","switchTo":"手","from":3,"value":0.75},
          {"preset":"rig_turn","target":"正面","switchTo":"侧面","from":0.5,"to":1.5,"rotate":90,"value":0.5},
          {"preset":"rig_initial","target":"主角","switchTo":"侧面"}
        ]}
        """#),
        ("refine","移动骨架切点 主角 1.5到2秒；新建针骨 左角 源 布料 位置10,10 半径70；新建针骨 右角 源 布料 位置100,10 半径70；针骨半径 左角 源 布料 92；第1秒移动针骨 右角 到106,20；显示控制骨分支 手；改写注释 提示：转身后停顿；启用专用层 旁白",#"""
        {"actions":[
          {"preset":"rig_cut_move","target":"主角","from":1.5,"to":2},
          {"preset":"local_pin","target":"左角","switchTo":"布料","x":10,"y":10,"size":70},
          {"preset":"local_pin","target":"右角","switchTo":"布料","x":100,"y":10,"size":70},
          {"preset":"local_pin_radius","target":"左角","switchTo":"布料","size":92},
          {"preset":"local_pin_move","target":"右角","x":106,"y":20,"start":1},
          {"preset":"rig_controls","target":"手","shape":"branch","hint":"show"},
          {"preset":"lane_text","target":"提示","text":"转身后停顿"},
          {"preset":"lane_mute","target":"旁白","hint":"unmute"}
        ]}
        """#),
        ("clear","解除专用层 参考；解除保姿绑定 徽章；解除实时跟随 袖；删除骨架切点 主角 2秒；解散骨架组 主角",#"""
        {"actions":[
          {"preset":"lane_detach","target":"参考"},
          {"preset":"rig_unbind_offset","target":"徽章"},
          {"preset":"fk_clear","target":"袖"},
          {"preset":"rig_cut_delete","target":"主角","from":2},
          {"preset":"rig_dissolve","target":"主角"}
        ]}
        """#)
    ]

    static func stageReply(_ request: URLRequest) -> String {
        let path = request.url?.path ?? ""
        #if ANIMUSE_CONTROLLER_HOST
        if path.contains("/stages-bitmap20/") { return BitmapRigFixture.wire }
        #endif
        if path.contains("/stages-delays/") { return DelayFixture.wire }
        guard let script = stageScripts.first(where: { path.contains("/stages-" + $0.id + "/") }) else {
            return #"[{"preset":"studio_tool","shape":"batch"}]"#
        }
        if script.id == "follow" {
            var body = fixtureUploadBody(request) ?? Data()
            if body.isEmpty, let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var chunk = [UInt8](repeating:0,count:4096)
                while body.count < 500_000 {
                    let n = stream.read(&chunk,maxLength:chunk.count)
                    if n <= 0 { break }
                    body.append(contentsOf:chunk.prefix(n))
                }
            }
            let raw = String(decoding:body,as:UTF8.self)
            // Only continue when caller passed *committed*, privacy-filtered document state.
            let need = ["lane 主演","lane 旁白","lane 提示","lane 参考","lane 盒","offset=0.125 rate=0.5 loop","本机审片标记 1","rig_set 主角"]
            guard need.allSatisfy(raw.contains), !stagePrivateSentinels.contains(where:raw.contains) else {
                return #"{"actions":[],"reply":"missing confirmed lane or private state leaked"}"#
            }
        }
        return script.wire
    }

    // Match the authored secrets, not the generic word “私有”, which
    // is also part of the public live-rig tool example.
    private static let stagePrivateSentinels = ["私有审片蓝","私有场记橙","NEVER_SHARE","iVBOR","secret-audio.wav"]

    static func stageFixture() throws -> Project {
        var p = Project(name:"Stage acceptance")
        p.fps = 12; p.duration = 4; p.canvasWidth = 320; p.canvasHeight = 180
        var hand = Bone(name:"手",head:Vec2(60,110),length:36)
        hand.anim.rotation.keys = [Keyframe(time:0,value:0,easing:.linear),Keyframe(time:2,value:50,easing:.linear)]
        let cuff = Bone(name:"袖",parentID:hand.id,head:Vec2(36,0),length:16)
        let front = Bone(name:"正面",head:Vec2(160,92),length:30)
        let side = Bone(name:"侧面",head:Vec2(168,92),length:30)
        p.bones = [hand,cuff,front,side]
        func draw(_ name:String, _ x:Double, _ y:Double, _ width:Double, _ color:String, _ root:Bone? = nil) {
            let pts = [Vec2(x,y),Vec2(x+width,y),Vec2(x+width,y+45),Vec2(x,y+45)]
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.polygon(pts))])
            var layer = Layer(name:name,kind:.vector,order:p.maxOrder+1,art:art,pivot:art.bounds.center,bounds:art.bounds)
            if let root { layer.boundBoneIDs = [root.id]; layer.bindingMode = .rigid }
            p.layers.append(layer)
        }
        draw("脸",132,66,56,"#FFBE69",front); draw("脸",148,66,40,"#FFBE69",side)
        draw("徽章",20,110,15,"#73BAED"); draw("布料",0,0,110,"#A99DFA")
        _ = try p.addRigSet(name:"主角",roots:[front.id,side.id])
        _ = try MeshStage.create(name:"盒",shape:"cube",spin:90,frames:3,in:&p)
        let frames = p.assets.enumerated().map { ImageSequence.Frame(name:"Sample\($0.offset)",pngBase64:$0.element.pngBase64,width:96,height:96) }
        let video = ImageSequence.build(project:&p,frames:frames,fps:8,hold:1,name:"参考")!
        try PortableMedia.identifyVideo(video.id,in:&p,fps:8,hold:1,stamp:nil)
        let source = AudioTrack(fileName:"secret-audio.wav",displayName:"NEVER_SHARE",duration:4)
        p.audioArrangement = AudioArrangement(clips:[.init(source:source)])
        p.addMarker(time:1,name:"片头")
        try ProjectFile.validate(p)
        return p
    }

    static func stageProof(session:URLSession) async throws -> Set<String> {
        let base = try stageFixture()
        stageRouter(base)
        try await stageGuardrails(base)
        try await delayProof(session:session)
        #if ANIMUSE_CONTROLLER_HOST
        try await autoRig28()
        try await bitmapRig20(session:session)
        #endif
        var intersection: Set<String>?
        for wire in [CloudProvider.openAI,.anthropic] {
            func model(_ type:String) -> CloudPlanner {
                CloudPlanner(baseURL:"https://example.invalid/stages-\(type)/v1",apiKey:"fixture",model:"unit",provider:wire,session:session)
            }
            var p = base, history = History()
            let epoch = UUID()
            var states = [base], completed = Set<String>()
            for (i,script) in stageScripts.enumerated() {
                let context = PlannerContext(project:p)
                let endpoint = model(script.id)
                if script.id == "follow" {
                    let stale = try await endpoint.plan(prompt:script.prompt,context:PlannerContext(project:base))
                    check(stale.actions.isEmpty && stale.reply.contains("missing confirmed"),"\(wire) mock detects stale stage before second turn")
                }
                let plan = try await endpoint.plan(prompt:script.prompt,context:context)
                let local = try await builtin(script.prompt,p)
                let expected = try PlanParser.parse(script.wire)
                check(local.actions == expected.actions,"\(wire) \(script.id) offline parser matches wire: \(local.reply) \(local.actions.map(\.preset))")
                check(plan.actions == expected.actions,"\(wire) \(script.id) full wire accepted: \(plan.reply)")
                let tx = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
                guard let review = StudioReview(tx,original:p,epoch:epoch,revision:i,request:script.prompt,at:0,inChat:true,wasPlaying:false) else {
                    check(false,"\(wire) \(script.id) review: \(tx.failure ?? "") \(tx.report.items.map(\.status))"); break
                }
                check(review.summary.count == expected.actions.count && tx.effects.isEmpty && StudioReview.required(plan,explicit:false),"\(wire) preview complete and no effects")
                check(review.accept(current:p,time:0,epoch:epoch,revision:i+1,history:&history) == nil && history.undoStack.count == i &&
                      StudioReceipt(review,result:p,revision:i) == nil,"\(wire) stale preview rejected, no undo or receipt")
                guard let accepted = review.accept(current:p,time:0,epoch:epoch,revision:i,history:&history),
                      let receipt = StudioReceipt(review,result:accepted,revision:i+1) else { check(false,"\(wire) missing receipt"); break }
                p = try ProjectFile.decode(JSONEncoder().encode(accepted))
                check(p == accepted && accepted == review.proposed && receipt.tools == expected.actions.map(\.preset) && history.undoStack.count == i+1,
                      "\(wire) \(script.id) exactly one commit and byte-independent document round trip")
                check(!receipt.json.contains("私有") && !receipt.json.contains("secret-audio"),"\(wire) \(script.id) anonymous receipt")
                completed.formUnion(receipt.tools)
                states.append(p)
                func layer(_ name:String) -> Layer? { StudioActions.exactLayer(name,in:p) }
                func bone(_ name:String) -> Bone? { StudioActions.exactBone(name,in:p) }
                if script.id == "lanes" {
                    let lanes = Set(p.layers.compactMap { $0.stageLane?.kind.rawValue })
                    check(lanes == ["bone","audio","video","mesh","note"] && layer("主演")?.stageLane?.root == bone("手")?.id,
                          "\(wire) all five specialized layers installed")
                    check(p.audioArrangement?.clips.first?.start == 0.5 && p.audioArrangement?.clips.first?.length == 1.5 &&
                          layer("参考")?.stageLane?.playback?.loop == true && layer("参考")?.stageLane?.playback?.rate == 0.5,
                          "\(wire) active media and mixer edits")
                    check(p.markersList.count == 2 && p.markersList.last?.name == "[审片] 私有审片蓝" && p.markersList.last?.time == 1 &&
                          p.markersList.first == base.markersList.first,"\(wire) review note preserves same-frame shot mark")
                    check(StageLanes.notes(in:Pose(project:p,time:1)).first?.stageLane?.text == "私有场记橙" &&
                          StageLanes.notes(in:Pose(project:p,time:2)).isEmpty,"\(wire) note visibility [in,out)")
                    check(review.initialTime == 1,"\(wire) preview focuses note frame")
                } else if script.id == "follow" {
                    let g = p.rigSetList.first
                    check(g?.switches.map(\.time) == [0.5,1.5] && g?.initialRootID == bone("侧面")?.id &&
                          p.bones.contains(where: { $0.tags.contains("turn:bridge") }) &&
                          p.layers.contains(where: { $0.tags.contains("turn:surface") && $0.pointAnimation?.keys.count == 13 }),
                          "\(wire) real intermediate rig, 13 point keys and both cuts")
                    check(p.audioArrangement?.clips.first?.muted == true && layer("盒")?.stageLane?.playback?.rate == 2 &&
                          layer("主演")?.stageLane?.span?.start == 0.25,"\(wire) actual muted clip, projection playback and span")
                    check(layer("徽章")?.rigidBindOffset != nil && layer("徽章")?.boundBoneIDs.first == bone("手")?.id &&
                          bone("手")?.tags.contains(RigVisibility.tag) == true && bone("袖")?.tags.contains(RigVisibility.tag) == true &&
                          bone("袖")?.fkFollow?.mix == 0.75 && bone("袖")?.fkFollow?.frames == 3,"\(wire) real captured bind, visibility and delayed FK")
                    let hints = CloudPlanner.systemPrompt(context:PlannerContext(project:p))
                    check(hints.contains("fk_follow 袖") && hints.contains("保姿绑定 徽章") && hints.contains("切点 2") &&
                          !stagePrivateSentinels.contains(where:hints.contains),
                          "\(wire) follow-up sees filtered committed rig results without authored secrets")
                } else if script.id == "refine" {
                    check(p.rigSetList.first?.switches.last?.time == 2 && layer("布料")?.boundBoneIDs.count == 3 &&
                          bone("左角").flatMap(LocalRigTools.radius) == 92 && bone("右角")?.anim.y.keys.last?.value == 10,
                          "\(wire) cut moved, two pins share one anchor and independent radius and motion")
                    check(bone("手")?.tags.contains(RigVisibility.tag) == false && bone("袖")?.tags.contains(RigVisibility.tag) == false &&
                          p.audioArrangement?.clips.first?.muted == false && layer("提示")?.stageLane?.text == "转身后停顿",
                          "\(wire) branch reveal, unmute, exact rewrite")
                } else {
                    check(layer("参考")?.stageLane == nil && layer("参考")?.mediaSamples == StudioActions.exactLayer("参考",in:base)?.mediaSamples &&
                          layer("参考")?.childIDs == StudioActions.exactLayer("参考",in:base)?.childIDs && p.assets == base.assets,
                          "\(wire) detached lane preserves video source and artwork")
                    check(layer("徽章")?.rigidBindOffset == nil && layer("徽章")?.boundBoneIDs.isEmpty == true &&
                          bone("袖")?.fkFollow == nil && p.rigSetList.isEmpty && review.summary.last?.contains("全部 1 个切点") == true,
                          "\(wire) exact cut delete then dissolve, FK and bind cleared")
                }
            }
            while states.count > 1 {
                let current = states.removeLast()
                check(history.undo(current:current,time:0)?.0 == states.last,"\(wire) each stage batch undoes to exact prior state")
            }
            check(!history.canUndo && states == [base],"\(wire) undo baseline")
            intersection = intersection?.intersection(completed) ?? completed
            let fake = try await model("fake").plan(prompt:"向右转头",context:PlannerContext(project:base))
            check(fake.actions.isEmpty,"\(wire) no provider-generated batch handoff")
            let malicious = try await model("clear").plan(prompt:"解除专用层 其他",context:PlannerContext(project:p))
            check(malicious.actions.isEmpty,"\(wire) rejects substituted target or extra destructive operations")
        }
        return intersection ?? []
    }
}

extension StudioChatTests {
    static func stageGuardrails(_ base: Project) async throws {
        for bad in [
            #"{"preset":"lane_range","target":"提示","to":1}"#,
            #"{"preset":"lane_playback","target":"参考","hint":"loop","value":1}"#,
            #"{"preset":"rig_turn","target":"正面","switchTo":"侧面","from":0,"to":1,"rotate":90}"#,
            #"{"preset":"rig_cut_move","target":"主角","to":1}"#,
            #"{"preset":"local_pin_radius","target":"左角","switchTo":"布料"}"#,
            #"{"preset":"review_note","target":"timeline","text":"核对"}"#,
            #"{"preset":"review_note","target":"timeline","text":"核对","from":0,"publish":true}"#,
            #"{"preset":"lane_video","target":"参考","path":"/tmp/source"}"#,
            #"{"preset":"fk_follow","target":"袖","switchTo":"手","value":0.5}"#
        ] {
            check((try? PlanParser.parse("["+bad+"]")) == nil,"omission, unknown fields and external action rejected: \(bad)")
        }
        for bad in [
            #"{"preset":"review_note","target":"timeline","text":"超出","from":48}"#,
            #"{"preset":"review_note","target":"timeline","text":"小数","from":1.5}"#,
            #"{"preset":"review_note","target":"timeline","text":"私密\u202e隐藏","from":1}"#,
            #"{"preset":"lane_bone","target":"主演","switchTo":"未知骨架"}"#,
            #"{"preset":"lane_audio","target":"旁白","from":0}"#,
            #"{"preset":"lane_audio","target":"旁白","from":2}"#,
            #"{"preset":"lane_note","target":"注释","text":"  ","from":0,"to":1}"#,
            #"{"preset":"lane_note","target":"注释","text":"越界","from":1,"to":5}"#,
            #"{"preset":"lane_video","target":"盒"}"#,
            #"{"preset":"lane_mesh","target":"参考"}"#,
            #"{"preset":"lane_playback","target":"参考","hint":"loop","from":0,"value":9}"#,
            #"{"preset":"rig_controls","target":"手","switchTo":"手","shape":"list","hint":"hide"}"#,
            #"{"preset":"rig_turn","target":"正面","switchTo":"正面","from":0,"to":1,"rotate":90,"value":0.5}"#,
            #"{"preset":"rig_turn","target":"正面","switchTo":"侧面","from":0,"to":0.05,"rotate":90,"value":0.5}"#,
            #"{"preset":"rig_turn","target":"正面","switchTo":"侧面","from":0,"to":1,"rotate":151,"value":0.5}"#,
            #"{"preset":"rig_initial","target":"主角","switchTo":"手"}"#,
            #"{"preset":"rig_cut_move","target":"主角","from":0,"to":0.5}"#,
            #"{"preset":"rig_bind_offset","target":"脸","switchTo":"手"}"#,
            #"{"preset":"fk_follow","target":"手","switchTo":"手","value":0.4,"from":2}"#,
            #"{"preset":"fk_follow","target":"手","switchTo":"袖","value":0.4,"from":-49}"#,
            #"{"preset":"studio_tool","shape":"review_desk"}"#,
            #"{"preset":"export","shape":"mp4"}"#
        ] {
            let plan = try PlanParser.parse(#"[{"preset":"review_note","target":"timeline","from":0,"text":"必须回滚"},"# + bad + "]")
            let tx = PreparedPlan.baked(plan, project: base, at: 0)
            check(tx.failure != nil && tx.effects.isEmpty && tx.editedProject == nil,"invalid second edit discards pending review note: \(bad)")
        }
        for prompt in ["打开渲染队列并导出 MP4","不要打开合片","提交审片 请求审批","打开审片台；审核通过","导出 MohoSwitch1 到 /tmp/cue.dat",
                       "打开审片台 token=private","打开合片；打开审片台","open batch queue and render","请导入口型切换表并播放"] {
            let local = StudioDiscovery.localPlan(prompt)
            check(local?.actions.isEmpty == true && local?.reply.isEmpty == false,"local manual workflow boundary: \(prompt)")
        }
        for prompt in ["第1秒保姿绑定 徽章 到 手","显示控制骨 袖","新建注释层 注释 0到1秒：检查树影","审片标记 第0帧：入场",
                       "实时跟随 袖 源 手 延迟-3帧 混合0.6"] {
            let plan = try await builtin(prompt,base)
            check(plan.actions.count == 1 && StudioSuite.valid(plan.actions[0]),"strict local grammar: \(prompt)")
        }
        let repeated = try await builtin("新建骨骼层 动作 根 手；新建骨骼层 第二轨 根 手",base)
        let duplicate = PreparedPlan.baked(repeated, project: base, at: 0)
        check(duplicate.failure != nil && duplicate.editedProject == nil,"same source cannot gain two control layers atomically")
        let cycle = try await builtin("实时跟随 袖 源 手 延迟3帧 混合0.75；实时跟随 手 源 袖 延迟2帧 混合0.5",base)
        let invalid = PreparedPlan.baked(cycle, project: base, at: 0)
        check(invalid.failure != nil && invalid.editedProject == nil,"second FK edge closing a cycle rolls back both")
        var control = try PlanParser.parse(#"[{"preset":"review_note","target":"timeline","from":0,"text":"拒绝清空"}]"#)
        control.clearFirst = true
        check(PreparedPlan.baked(control, project: base, at: 0).editedProject == nil,"clearFirst blocked before stage write")
        let hidden = try await edited("隐藏控制骨 手",base)
        let visible = try await edited("显示控制骨 手",hidden)
        check(visible == base,"single controller hide/show exact inverse")
        let branch = try await edited("新建针骨 甲 源 布料 位置0,0 半径64；新建针骨 乙 源 布料 位置110,0 半径64；新建针骨 丙 源 布料 位置0,45 半径64",base)
        let fourth = try await builtin("新建针骨 丁 源 布料 位置110,45 半径64",branch)
        check(StudioActions.exactLayer("布料",in:branch)?.boundBoneIDs.count == 4 &&
              PreparedPlan.baked(fourth, project: branch, at: 0).failure != nil,"3 named pins + one anchor; fourth rejected")
        #if ANIMUSE_CONTROLLER_HOST
        try await stageController(base)
        #endif
    }
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func stageController(_ base:Project) async throws {
        for inChat in [true,false] {
            let vm = AppModel(); vm.project = base
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            func send(_ text:String) async { await vm.generateAnimation(text,inChat:inChat) }
            let command = "新建注释层 提醒 0到2秒：从头核对；审片标记 第12帧：私有文字；启用视频层 参考"
            await send(command)
            guard let pending = vm.pendingStudioReview else { check(false,"missing local note review"); continue }
            check(vm.lookupCount == 0 && vm.project == base && vm.lastStudioReceipt == nil && !vm.history.canUndo,
                  "typed note never starts model discovery, cue 'from scratch' remains literal")
            vm.finishStudioReview(pending,apply:false)
            check(vm.project == base && vm.lastStudioReceipt == nil,"cancelled stage does not leak into document")
            await send(command)
            guard let review = vm.pendingStudioReview else { check(false,"missing stage retry"); continue }
            vm.finishStudioReview(review,apply:true)
            check(vm.lastStudioReceipt?.tools == ["lane_note","review_note","lane_video"] && vm.history.undoStack.count == 1,
                  "same reviewed draft committed once")
            let committed = vm.project
            for (text,expected) in [("检查专用层","lane 提醒"),("检查图层 参考","offset=0.0"),("检查骨架组","主角"),("检查控制骨","暂无"),
                                    ("检查审片标记","帧号 12"),("检查合片","320×180"),("检查切换轨","媒体或模型轨 2"),("检查AI回执","review_note")] {
                await send(text)
                guard let handoff = vm.pendingStudioHandoff, case .inspection(let report) = handoff.kind else { check(false,"missing readback \(text)"); continue }
                check(report.contains(expected) && !report.contains("私有文字") && !report.contains("secret-audio") && !report.contains("iVBOR"),
                      "\(text) actual bounded readback: \(report.prefix(80))")
                vm.finishStudioHandoff(handoff,confirm:false)
            }
            for (text,target) in [("打开合片",StudioTool.batch),("打开渲染队列",.batch),("打开审片台",.review),
                                  ("导入口型切换表",.moho),("导出 Moho .dat",.moho)] {
                await send(text)
                guard let handoff = vm.pendingStudioHandoff, case .tool(let tool) = handoff.kind else { check(false,"missing gate \(text)"); continue }
                check(target == tool && !tool.explanation.isEmpty,"user-only navigation: \(text)")
                vm.finishStudioHandoff(handoff,confirm:false)
            }
            check(vm.project == committed && vm.lookupCount == 0 && vm.exportRequests.isEmpty && vm.imported.isEmpty &&
                  vm.history.undoStack.count == 1,"no extra edits, provider, export or import through navigation")
        }
    }
}
#endif

extension StudioChatTests {
    static func stageRouter(_ p: Project) {
        var context = PlannerContext(project:p)
        let noisy = Array(repeating:String(repeating:"长",count:130),count:700)
        context.boneNames = noisy + ["精确关节"]; context.layerNames = noisy + ["精确画稿"]
        context.feedback = noisy + ["review_note: bad frame"]
        let dataOnly = "同任务参考（数据）：[\"不要擅自导出\"]\n本轮请求：\n"
        let request = "让精确关节挥手"
        let continued = StudioDeviceBrief.make(prompt:request, context:context, taskContext:dataOnly)
        let fresh = StudioDeviceBrief.make(prompt:request, context:context)
        check(continued?.instructions.hasPrefix(AnimuseTaskManual.device) == true &&
              continued?.instructions == fresh?.instructions &&
              continued?.request == dataOnly + String((fresh?.request ?? "").dropFirst("User request: ".count)) &&
              fresh?.request.hasPrefix("User request: " + request) == true,
              "device: task reference stays out of instructions and new sessions")
        let tooLong = StudioDeviceBrief.make(prompt:request, context:context,
                                              taskContext:String(repeating:"长",count:800))
        check(tooLong?.request == fresh?.request, "device: preserve request and feedback, omit an over-budget reference whole")
        let scoped = StudioDeviceBrief.make(prompt:"仅用工具 background：设置背景颜色", context:context, taskContext:dataOnly)
        check(scoped?.instructions.hasPrefix(AnimuseTaskManual.device) == true &&
              scoped?.request.contains(dataOnly) == false, "device: restricted scope never inherits ordinary history")
        for local in ["导入分层 PSD", "复制当前工程", "检查快捷键", "批渲染清单", " 智能编排：换颜色", " 工具对话：检查画布"] {
            let privateTask = StudioDeviceBrief.make(prompt:local, context:context, taskContext:dataOnly)
            check(privateTask?.request.contains(dataOnly) != true, "device: no history for \(local)")
        }
        for id in StudioWork.presets {
            let result = StudioDeviceBrief.make(prompt:"使用 " + id + " 操作精确关节和精确画稿",context:context)
            check(result?.instructions.contains(id + ":") == true &&
                  result?.instructions.contains("精确关节") == true && result?.instructions.contains("精确画稿") == true &&
                  (result?.instructions.utf8.count ?? 99999) <= StudioDeviceBrief.instructionLimit &&
                  (result?.request.utf8.count ?? 99999) <= StudioDeviceBrief.requestLimit,
                  "on-device retrieval for registered operation \(id)")
        }
        for (phrase,id) in [("透视转身","rig_turn"),("调整视频层的播放速度","lane_playback"),("实时跟随","fk_follow"),
                            ("混音音频片段","audio_clip"),("审片意见","review_note"),("画格曝光表","x_sheet"),("帮我挥手","wave")] {
            let brief = StudioDeviceBrief.make(prompt:phrase,context:context)
            check(brief?.instructions.contains(id) == true,"on-device natural phrase \(phrase) selects \(id)")
        }
        check(StudioDeviceBrief.make(prompt:String(repeating:"长",count:700),context:context) == nil,
              "never truncate user text or coordinates at budget boundary")
    }
}
