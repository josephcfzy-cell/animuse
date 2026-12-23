import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    static let suiteArt = ##"""
    {"actions":[
      {"preset":"ink_stop","target":"窗","from":0,"to":1,"shape":"base","value":4,"color":"#442288"},
      {"preset":"ink_stop","target":"窗","from":0,"to":1,"shape":"key","value":12,"color":"#FF880080","start":1},
      {"preset":"ink_key","target":"窗","from":0,"x":0,"y":0,"scaleX":1},
      {"preset":"ink_key","target":"窗","from":0,"x":0,"y":1,"scaleX":1.5,"start":2},
      {"preset":"ink_brush","target":"窗","from":0,"size":1,"x":0.2,"y":0.3,"to":8,"value":12},
      {"preset":"ink_edge","target":"窗","from":0,"to":2,"hint":"hide"},
      {"preset":"vector_bucket","target":"线稿","x":40,"y":30,"value":2,"color":"#FF5533"},
      {"preset":"shape_stack","target":"叠色","switchTo":"0","shape":"front"}
    ]}
    """##
    static let suiteScene = ##"""
    {"actions":[
      {"preset":"bone_parent","target":"花","switchTo":"手","shape":"switch","start":1},
      {"preset":"ik_lock","target":"尾中","shape":"lock"},
      {"preset":"layer_transform_group","target":"窗","switchTo":"线稿,叠色","moveX":10,"moveY":-3,"rotate":0,"scaleX":1,"start":1},
      {"preset":"layer_visible_group","target":"线稿","switchTo":"叠色","hint":"hide"},
      {"preset":"mesh_create","target":"盒","shape":"cube","from":0.4,"to":3,"value":120,"x":30,"y":-20,"rotate":0,"size":3,"color":"#5588FF"},
      {"preset":"mesh_adjust","target":"盒","shape":"light","value":-65},
      {"preset":"bone_parent","target":"花","shape":"world","start":2},
      {"preset":"cast_demo","target":"对话","switchTo":"甲头,乙头","start":0.5}
    ]}
    """##

    static func suiteStage() -> Project {
        var p = professionalStage()
        let cmds = Shapes.polygon([Vec2(0,0),Vec2(100,0),Vec2(100,90),Vec2(0,90)])
        let paper = VectorShape(fillHex:"#00000000", strokeHex:"#221100", strokeWidth:2, commands:cmds)
        let green = VectorShape(fillHex:"#22AA55",commands:cmds)
        let blue = VectorShape(fillHex:"#2233FF",commands:cmds)
        for (name, shapes) in [("线稿",[paper]), ("叠色",[green,blue])] {
            let art = VectorArt(shapes:shapes)
            p.layers.append(Layer(name:name, kind:.vector, order:p.maxOrder+1, art:art, pivot:art.bounds.center, bounds:art.bounds))
        }
        p.bones.append(Bone(name:"手",head:Vec2(30,40)))
        p.bones.append(Bone(name:"花",head:Vec2(130,90)))
        p.bones.append(Bone(name:"甲头",head:Vec2(10,20),tags:["head"]))
        p.bones.append(Bone(name:"乙头",head:Vec2(60,20),tags:["head"]))
        return p
    }

    static func suite(session: URLSession) async throws {
        let p = suiteStage(), context = PlannerContext(project:p)
        let shared = PlannerPrompts.shared(context), compact = PlannerPrompts.shared(context,compact:true)
        for edit in StudioSuite.edits {
            check(shared.contains(edit + ":") && compact.contains(edit + ":") && ChatPlanner.labels[edit] != nil,
                  "advertised in both adapters + local review: \(edit)")
        }
        for wire in [CloudProvider.openAI,.anthropic] {
            func model(_ endpoint: String) -> CloudPlanner {
                CloudPlanner(baseURL:"https://example.invalid/suite-\(endpoint)/v1",apiKey:"fixture",model:"unit",provider:wire,session:session)
            }
            let prompt = "窗的基准笔触和笔触键，描边进度、抖动及隐藏线段；矢量填色 线稿 40,30 补缝 2 #FF5533；形状排序 叠色 0 置顶。"
            let art = try await model("art").plan(prompt:prompt,context:context)
            let stage = await PreparedPlan.prepareForEditor(art,project:p,at:0.25)
            let epoch = UUID()
            guard let proposal = StudioReview(stage,original:p,epoch:epoch,revision:1,request:prompt,at:0.25,inChat:true,wasPlaying:false),
                  proposal.summary.count == 8, stage.effects.isEmpty else {
                check(false,"\(wire) art preview \(art.reply) \(stage.report.items.map(\.status))"); continue
            }
            var history = History()
            check(StudioReview.required(art,explicit:false) && !history.canUndo && proposal.original == p, "\(wire) ink mandatory review")
            check(proposal.accept(current:p,time:0,epoch:epoch,revision:2,history:&history) == nil && !history.canUndo,"\(wire) stale combined edit")
            guard let painted = proposal.accept(current:p,time:0,epoch:epoch,revision:1,history:&history),
                  let ink = StudioActions.exactLayer("窗",in:painted)?.art?.shapes.first?.ink else {
                check(false,"\(wire) native ink not committed"); continue
            }
            check(ink.keys.map(\.time) == [0.25,2.25] && ink.stops.map(\.time) == [nil,1.25] &&
                  ink.stops.map(\.width) == [4,12] && ink.stops.last?.hex == "#FF880080", "\(wire) timed pressure and color")
            check(nearly(ink.sample(at:1.25).end,0.5) && nearly(ink.sample(at:1.25).widthScale,1.25) &&
                  ink.hiddenEdges == [2] && ink.seed == 8 && ink.fps == 12, "\(wire) exact animated arc, brush noise and hidden edge")
            let paper = StudioActions.exactLayer("线稿",in:painted)?.art?.shapes
            check(paper?.first?.fillHex == "#FF5533" && paper?.last == StudioActions.exactLayer("线稿",in:p)?.art?.shapes.first,
                  "\(wire) editable fill below original strokes")
            check(StudioActions.exactLayer("叠色",in:painted)?.art?.shapes.last?.fillHex == "#22AA55", "\(wire) actual shape paint order")
            let setup = "让花在第1秒切到父骨手，第2秒脱离父骨，锁定IK关节尾中，多层变换窗、线稿和叠色后隐藏线稿和叠色，新建三维投影盒并调整灯光，合成多人排练 对话：甲头,乙头"
            let scene = try await model("scene").plan(prompt:setup,context:PlannerContext(project:painted))
            let tx = await PreparedPlan.prepareForEditor(scene,project:painted,at:0.25)
            guard let review = StudioReview(tx,original:painted,epoch:epoch,revision:2,request:setup,at:0.25,inChat:true,wasPlaying:false),
                  let q = review.accept(current:painted,time:0.25,epoch:epoch,revision:2,history:&history),
                  let mesh = StudioActions.exactLayer("盒",in:q), let flower = StudioActions.exactBone("花",in:q)
            else { check(false,"\(wire) scene preview \(scene.reply) \(tx.report.items.map(\.status))"); continue }
            check(review.summary.count == 8 && review.summary.last?.contains("不采集") == true && history.undoStack.count == 2,
                  "\(wire) eight operations single reversible scene transaction")
            check(flower.parentCuts?.map(\.time) == [1.25,2.25] && flower.activeParentID(at:1.5) == StudioActions.exactBone("手",in:q)?.id &&
                  flower.activeParentID(at:2.5) == nil && StudioActions.exactBone("尾中",in:q)?.ikLocked == true,
                  "\(wire) exact dynamic parenting, world detach, FK retained")
            let batch = ["窗","线稿","叠色"].compactMap { StudioActions.exactLayer($0,in:q) }
            check(batch.count == 3 && batch.allSatisfy { nearly($0.anim.x.value(at:1.25),10) && nearly($0.anim.y.value(at:1.25),-3) }
                    && batch.map(\.visible) == [true,false,false], "\(wire) all selected layer keys and static eyes")
            check(mesh.meshStage?.light == -65 && mesh.meshStage?.spin == 120 && mesh.childIDs.count == 3 &&
                  mesh.anim.switchIndex.keys.count == 3 && q.assets.count == painted.assets.count + 3,
                  "\(wire) regenerated actual three-frame projection, no orphan assets")
            check(q.actionInstanceList.suffix(2).allSatisfy { $0.start == 0.75 && $0.duration == 2 } &&
                  q.actionList.count == painted.actionList.count + 2, "\(wire) two native cast clips have common offset")
            let reopened = try ProjectFile.decode(JSONEncoder().encode(q))
            check(reopened == q && history.undo(current:q,time:0)?.0 == painted && history.undo(current:painted,time:0)?.0 == p &&
                  !history.canUndo, "\(wire) round-trip and two exact undos")
            for (query,marker) in [("检查父骨","1.25s→手"),("检查多人排练","甲头"),("检查三维投影","三角面"),("检查图层 窗","FF880080")] {
                let plan = try await model("fake").plan(prompt:query,context:context)
                check(plan.actions.first.map { StudioDiscovery.answer($0,in:q).contains(marker) } == true,
                      "\(wire) offline query \(query) ignores provider")
            }
            let hints = PlannerPrompts.shared(PlannerContext(project:q, at:1.5))
            check(hints.contains("mesh 盒") && hints.contains("parent=手") && hints.contains("cast candidates:") && !hints.contains("iVBOR"),
                  "\(wire) machine hints include real metadata, no PNG payloads")
            for bad in ["不要矢量填色 线稿 40,30","矢量填色 线稿 40,31","矢量填色 线稿 40,300","矢量填色 其他 40,30","给窗改颜色，别动其它内容"] {
                let refused = try await model("art").plan(prompt:bad,context:context)
                check(refused.actions.isEmpty, "\(wire) no inferred bucket seed: \(bad)")
            }
            let invented = try await model("scene").plan(prompt:"只脱离父骨，不需要表演。",context:context)
            check(invented.actions.isEmpty, "\(wire) no invented rehearsal")
            let fake = try await model("fake").plan(prompt:"挥手",context:context)
            check(fake.actions.isEmpty,"\(wire) injected file tool does not reach UI")
        }
        try await artChannelPhrases()
        try await suitePhrases(p)
        try await suiteGuards(p)
    }

    static func suitePhrases(_ p: Project) async throws {
        let ink = try await edited("基准笔触 窗 0:1 宽6 #825AD9；第1秒笔触键 窗 0:1 宽12 #FF6633；描边进度 窗 0 0到0；第1秒描边进度 窗 0 0到1 线宽 1.2；笔刷噪声 窗 0 抖动 1 粗细 0.2 色差 0.1 种子 37 帧率 12；隐藏线段 窗 0:1；矢量填色 线稿 40,30 补缝 2 #825AD9；形状排序 叠色 0 置顶",p)
        func profile(_ x: Project) -> InkProfile? { StudioActions.exactLayer("窗",in:x)?.art?.shapes.first?.ink }
        check(profile(ink)?.stops.count == 2 && profile(ink)?.keys.count == 2 && profile(ink)?.seed == 37 &&
              profile(ink)?.hiddenEdges == [1], "offline ink and vector tools")
        let cut = try await edited("第1秒切换父骨 花 到 手；第2秒脱离父骨 花；锁定 IK 关节 尾中；多层变换 窗:叠色,线稿 位移 18,-5 旋转 30 缩放 1.2；多层隐藏 窗:叠色；合成多人排练 对话：甲头,乙头",ink)
        check(StudioActions.exactBone("花",in:cut)?.parentCuts?.count == 2 && StudioActions.exactLayer("窗",in:cut)?.visible == false &&
              StudioActions.exactBone("尾中",in:cut)?.ikLocked == true && cut.actionList.count == ink.actionList.count + 2,
              "offline parent and native group/cast tools")
        let reset = try await edited("第1秒删除笔触键 窗 0:1；第1秒删除描边进度键 窗 0；显示线段 窗 0:1；第2秒删除父骨切换 花；解锁 IK 关节 尾中；多层显示 窗:叠色",cut)
        check(profile(reset)?.stops.count == 1 && profile(reset)?.keys.count == 1 && profile(reset)?.hiddenEdges.isEmpty == true &&
              StudioActions.exactBone("花",in:reset)?.parentCuts?.count == 1 && StudioActions.exactBone("尾中",in:reset)?.ikLocked != true &&
              StudioActions.exactLayer("窗",in:reset)?.visible == true,"only requested keys and overrides removed")
        let blank = try await edited("清除笔触 窗 0",reset)
        check(profile(blank) == nil, "confirmed ink profile cleared")
        var ensemble = SampleProject.blank()
        ensemble.duration = 5; ensemble.fps = 24
        ensemble.bones = [Bone(name:"head"),Bone(name:"head",head:Vec2(85,65))]
        let actors = try await edited("合成多人排练 相遇：head#1,head#2",ensemble)
        check(StudioDiscovery.castLabels(ensemble) == ["head#1","head#2"] && actors.actionList.count == 2 &&
              actors.actionList[0].bones[ensemble.bones[0].id] != nil && actors.actionList[1].bones[ensemble.bones[1].id] != nil,
              "duplicate factory head names use actual insertion order and independent clips")
        let projected = try await edited("新建三维投影 牌 拉伸 源 窗 深度 0.3；三维投影 牌 灯光 -60",p)
        check(StudioActions.exactLayer("牌",in:projected)?.meshStage?.light == -60 && StudioActions.exactLayer("牌",in:projected)?.meshStage?.source == "extrude", "editable extrusion from local vector")
        let sculpt = try await edited("新建三维投影 瓶 旋转体 源 窗 深度 0.6；新建三维投影 章 膨胀 源 窗；三维投影 章 深度 0.7",p)
        check(StudioActions.exactLayer("瓶",in:sculpt)?.meshStage?.source == "lathe" &&
              StudioActions.exactLayer("章",in:sculpt)?.meshStage?.source == "inflate" &&
              StudioActions.exactLayer("章",in:sculpt)?.meshStage?.depth == 0.7, "offline lathe, inflate and geometry edits")
        let timed = try PlanParser.parse(#"[{"preset":"retime","from":0,"to":3,"value":2}]"#)
        if var q = PreparedPlan.baked(timed, project: cut, at: 0).editedProject {
            check(StudioActions.exactBone("花",in:q)?.parentCuts?.map(\.time) == [0.5,1] &&
                  profile(q)?.keys.map(\.time) == [0,0.5] && profile(q)?.stops.map(\.time) == [nil,0.5],
                  "retime applies to inheritance, pressure and arc tracks")
            ActionApplier.clearAnimation(&q)
            check(StudioActions.exactBone("花",in:q)?.parentCuts == nil && StudioActions.exactBone("尾中",in:q)?.ikLocked == true &&
                  profile(q)?.keys.isEmpty == true && profile(q)?.stops.map(\.time) == [nil] && profile(q)?.seed == 37,
                  "clearing animation keeps locks, static stops and brush settings")
        } else { check(false,"retime of new animation channels failed") }
    }

    static func suiteGuards(_ p: Project) async throws {
        for missing in [
            #"{"preset":"ik_lock","shape":"lock","target":"手","path":"/tmp/x"}"#,
            #"{"preset":"studio_tool","shape":"cast","capture":true}"#,
            ##"{"preset":"ink_stop","target":"窗","from":0,"to":1,"shape":"base","color":"#123456"}"##,
            #"{"preset":"ink_edge","target":"窗","hint":"hide","to":1}"#,
            #"{"preset":"ink_key","target":"窗","from":0,"x":0,"scaleX":1}"#,
            #"{"preset":"ink_brush","target":"窗","from":0,"to":8,"size":1,"x":0,"y":0}"#,
            #"{"preset":"ink_clear","target":"窗"}"#,
            #"{"preset":"ink_delete","shape":"base","target":"窗","from":0}"#,
            #"{"preset":"mesh_adjust","target":"盒","shape":"yaw"}"#,
            #"{"preset":"mesh_create","target":"盒","shape":"cube","from":0.4,"to":3,"value":90,"size":3,"x":30,"rotate":0}"#,
            ##"{"preset":"vector_bucket","target":"线稿","x":40,"value":2,"color":"#AABBCC"}"##
        ] { check((try? PlanParser.parse("["+missing+"]")) == nil,"required field omitted: \(missing)") }
        for bad in [
            ##"{"preset":"ink_stop","target":"窗","from":0,"to":4,"shape":"base","value":12,"color":"#123456"}"##,
            #"{"preset":"ink_edge","target":"窗","hint":"hide","from":0,"to":0}"#,
            #"{"preset":"ink_key","target":"窗","from":0,"x":0.6,"y":0.3,"scaleX":1}"#,
            #"{"preset":"ink_brush","target":"窗","from":0,"size":5,"x":0,"y":0,"to":0.5,"value":12}"#,
            #"{"preset":"ink_clear","target":"窗","from":0,"text":"payload"}"#,
            #"{"preset":"ink_delete","target":"窗","from":0,"shape":"reveal"}"#,
            #"{"preset":"shape_stack","target":"叠色","switchTo":"0,,1","shape":"front"}"#,
            #"{"preset":"shape_stack","target":"叠色","switchTo":"0,0","shape":"back"}"#,
            #"{"preset":"bone_parent","target":"尾根","shape":"switch","switchTo":"尾尖"}"#,
            #"{"preset":"bone_parent","target":"花","shape":"remove"}"#,
            #"{"preset":"ik_lock","target":"手","shape":"unlock"}"#,
            #"{"preset":"layer_transform_group","target":"窗","switchTo":"叠色,","moveX":12}"#,
            #"{"preset":"layer_visible_group","target":"窗","switchTo":"窗#1","hint":"hide"}"#,
            #"{"preset":"layer_visible_group","target":"窗","switchTo":"不存在","hint":"hide"}"#,
            #"{"preset":"layer_transform_group","target":"窗","switchTo":"叠色","scaleX":0}"#,
            #"{"preset":"cast_demo","target":"舞台","switchTo":"甲头,手"}"#,
            #"{"preset":"cast_demo","target":"舞台","switchTo":"甲头,甲头#1"}"#,
            #"{"preset":"mesh_adjust","target":"窗","shape":"frames","value":2}"#,
            ##"{"preset":"mesh_create","target":"盒","shape":"obj","from":0.4,"to":3,"value":90,"x":30,"y":-20,"rotate":0,"size":3,"color":"#5588FF"}"##,
            ##"{"preset":"vector_bucket","target":"线稿","x":-100,"y":30,"value":1,"color":"#FF6633"}"##,
            #"{"preset":"studio_tool","shape":"frames","hint":"frame","target":"svg","from":0,"to":1}"#
        ] {
            let plan = try PlanParser.parse(#"[{"preset":"camera3d","shape":"key","switchTo":"yaw","value":8},"# + bad + "]")
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(tx.editedProject == nil && tx.failure != nil && tx.effects.isEmpty,"rollback entire edit: \(bad)")
        }
        for text in ["删除笔触键 窗 0:1","清除笔触 窗 0","脱离父骨 花","删除父骨切换 花"] {
            let plan = try await builtin(text,p)
            check(!plan.actions.isEmpty && StudioActions.checkedModelPlan(plan,prompt:"挥挥手").actions.isEmpty,
                  "unasked destructive action rejected \(text)")
        }
        for text in ["不要导出 JPEG","导出 SVG /tmp/asset.svg","导出 BMP 序列 8 到 7 帧","导出 TIFF 序列 0 到 65535 帧",
                     "导出第-1帧JPG","导出 SVG 和 PNG","导出 SVG；导出 MP4","打开多人面捕并导出",
                     "打开 OBJ 导入 file:///x.obj","导入 ../abc.obj","打开三维模型；保存工程","导出 BMP 后发到群里"] {
            let plan = StudioDiscovery.localPlan(text)
            check(plan?.actions.isEmpty == true && plan?.reply.isEmpty == false, "reject malformed / mixed local effect: \(text)")
        }
    }
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor private static func frameCopySpokenLines() async throws {
        let vm = AppModel(), original = vm.project
        let paragraph = "剧情成片：8秒，小狐狸走来。小狐狸说：“复制当前渲染帧。”。小狐狸挥手。"
        let timed = "生成 6 秒小狐狸的短片，1秒 小狐狸台词：“复制渲染帧”；3秒 旁白：“copy rendered frame”"
        let single = "做一段 8 秒小狐狸短片，旁白：“复制当前帧到剪贴板”"
        let locked = "剧情成片（镜头帧数：48、48、48帧）：小狐狸走来。小狐狸说：「复制这一帧到剪贴板」。小狐狸挥手。"
        for (prefix,brief,preview,local) in [("",paragraph,false,false), ("Agent：",paragraph,false,false),
                                            ("预演：仅本机，Agent：",timed,true,true), ("Agent：",single,false,false),
                                            ("仅本机，Agent：",locked,false,true)] {
            let voice = try FilmAgentStory.VoicePlan.parse(brief)
            check(StudioFrameCopyRequest.match(brief) == false && StudioFrameCopyRequest.match(voice.story) == nil,
                  "copy phrase appears only in speech")
            let before = vm.conversationFilmRequests.count
            await vm.sendChat(prefix + brief)
            check(vm.conversationFilmRequests.count == before + 1 && vm.conversationFilmRequests.last?.brief == brief &&
                  vm.conversationFilmRequests.last?.localOnly == local && vm.conversationFilmPreviews.last == preview,
                  "spoken frame copy preserves film brief, preview and offline flags: " + brief)
            check(vm.pendingStudioHandoff == nil && vm.pendingStudioReview == nil && vm.chatDirector == nil &&
                  vm.editorDirector == nil && vm.lookupCount == 0 && vm.project == original && vm.exportRequests.isEmpty,
                  "no clipboard, planner or editor side effect in film dispatch")
        }
        let before = vm.conversationFilmRequests.count
        for mixed in ["Agent：剧情成片：8秒，小狐狸说：“复制渲染帧”。然后复制当前渲染帧并上传。",
                      "剧情成片：8秒，小狐狸说：“复制当前渲染帧。",
                      "复制当前渲染帧，旁白：“你好”", "旁白：“复制当前渲染帧”"] {
            await vm.sendChat(mixed)
            check(vm.conversationFilmRequests.count == before && vm.pendingStudioHandoff == nil &&
                  vm.chatMessages.last?.text == StudioFrameCopyRequest.help && vm.lookupCount == 0 &&
                  vm.project == original && vm.exportRequests.isEmpty,
                  "malformed or mixed copy intent remains local and grants no permission: " + mixed)
        }
    }

    /// Real sendChat and export-panel request, real PNG bytes, no real pasteboard.
    @MainActor static func frameCopyController() async throws {
        try await frameCopySpokenLines()
        let command = StudioFrameCopyRequest.command, id = StudioFrameCopyRequest.id
        check(StudioDirectory.items.contains { $0.id == id && $0.prompt == "Agent：" + command } &&
              StudioDirectory.single[id] == nil && StudioDirectory.reviewable[id] == nil,
              "frame copy is discoverable but not a model-supplied approval")
        let vm = AppModel()
        var scene = Project(name:"Local frame only")
        scene.canvasWidth = 160; scene.canvasHeight = 96
        try scene.setFrameRate(numerator:30_000,denominator:1001)
        scene.duration = scene.frameClock.seconds(75)
        vm.project = scene
        vm.currentTime = scene.frameClock.seconds(12) + 0.0001
        vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
        for text in ["不要复制当前渲染帧","预演：Agent：" + command,
                     "Agent：" + command + " 并上传",command + " 到 /tmp/x",
                     "copy rendered frame; confirm", "Agent：复制当前帧到剪贴板 并保存"] {
            await vm.sendChat(text)
            check(vm.pendingStudioHandoff == nil && vm.lookupCount == 0 && vm.project == scene,
                  "frame copy refusals are local: " + text)
        }
        let expectedTime = scene.frameClock.seconds(12)
        let sample: [UInt8] = [0,0,128,128]
        let bgra = Array(repeating:sample,count:160*96).flatMap { $0 }
        let expected = try SequencePNG.encode(bgra:bgra,width:160,height:96,color:.linearSRGB)
        let render: @Sendable (Project,Double,Int,Int) throws -> [UInt8] = { p,t,w,h in
            guard t == expectedTime, p.name == "Local frame only", w == 160, h == 96 else {
                throw FrameDeliveryProblem.range
            }
            return bgra
        }
        var writes = 0, received = Data(), expiry = Date.distantPast
        func capture(_ bytes: Data, _ until: Date) {
            writes += 1
            received = bytes
            expiry = until
        }
        for text in [command,"Agent：" + command,"只用本机，Agent：" + command,
                     "Agent：只用本机，复制渲染帧","copy rendered frame"] {
            await vm.sendChat(text)
            guard let gate = vm.pendingStudioHandoff, case .copyFrame(let job) = gate.kind else {
                check(false,"frame copy request did not reach local review: " + text); return
            }
            check(job.frame == 12 && job.time == expectedTime && writes == 0 && vm.lookupCount == 0,
                  "rational paused frame without writing or model lookup")
            let reviewed = try await vm.prepareFrameCopy(gate,render:render)
            check(reviewed.png == expected && vm.pictureRunID == nil,"correct PNG comes from pinned frame")
            check(!vm.commitFrameCopy(gate,preview:reviewed,foreground:false,write:capture),
                  "background confirmation rejected")
            vm.finishStudioHandoff(gate,confirm:true)
            check(!vm.commitFrameCopy(gate,preview:reviewed,foreground:true,write:capture) && writes == 0,
                  "generic approval consumes ticket without copying")
        }
        vm.isPlaying = true
        _ = vm.requestRenderedFrameCopy(inChat:false)
        guard let first = vm.pendingStudioHandoff else { check(false,"native copy request"); return }
        check(!vm.isPlaying,"native request pauses playback")
        let old = try await vm.prepareFrameCopy(first,render:render)
        vm.finishStudioHandoff(first,confirm:false)
        check(vm.isPlaying && writes == 0,"cancel restores prior playback without writing")
        _ = vm.requestRenderedFrameCopy(inChat:false)
        guard let second = vm.pendingStudioHandoff else { check(false,"second copy request"); return }
        check(!vm.commitFrameCopy(second,preview:old,foreground:true,write:capture),
              "even identical frame from earlier review is stale")
        do {
            _ = try await vm.prepareFrameCopy(second) { _,_,_,_ in [0,0,0,0] }
            check(false,"truncated renderer readback must fail")
        } catch { check(vm.pictureRunID == nil && writes == 0,"failed renderer releases lock") }
        let backgrounded = try await vm.prepareFrameCopy(second,render:render)
        vm.discardFrameCopyPreview(second)
        check(!vm.commitFrameCopy(second,preview:backgrounded,foreground:true,write:capture),
              "returning to foreground cannot resurrect the discarded preview")
        let new = try await vm.prepareFrameCopy(second,render:render)
        check(new.png == backgrounded.png && new.id != backgrounded.id &&
              !vm.commitFrameCopy(second,preview:backgrounded,foreground:true,write:capture),
              "regenerated bytes require the new review ID")
        let before = Date()
        check(vm.commitFrameCopy(second,preview:new,foreground:true,write:capture) && vm.isPlaying &&
              received == new.png && expiry >= before.addingTimeInterval(300) &&
              expiry <= Date().addingTimeInterval(300),"only approved PNG is submitted with a 5-minute lifetime")
        check(!vm.commitFrameCopy(second,preview:new,foreground:true,write:capture) && writes == 1,
              "a ticket is single use")
        vm.pause()
        for reason in ["time","session","revision","document","project","queue","install"] {
            vm.project = scene
            vm.currentTime = scene.frameClock.seconds(12) + 0.0001
            await vm.sendChat("Agent：" + command)
            guard let ticket = vm.pendingStudioHandoff else { check(false,"missing stale-case ticket " + reason); return }
            let preview = try await vm.prepareFrameCopy(ticket,render:render)
            switch reason {
            case "time": vm.currentTime += 0.00001
            case "session": vm.chatBook = ChatTaskBook()
            case "revision": vm.revision += 1
            case "document": vm.documentEpoch = UUID()
            case "project": vm.project.name = "changed without revision notification"
            case "queue": vm.renderQueue.isRunning = true
            default: vm.filmInstallationInProgress = true
            }
            check(!vm.commitFrameCopy(ticket,preview:preview,foreground:true,write:capture) && writes == 1,
                  "frame copy rejects stale " + reason)
            vm.finishStudioHandoff(ticket,confirm:false)
            vm.renderQueue.isRunning = false
            vm.filmInstallationInProgress = false
        }
        vm.project = scene
        vm.currentTime = scene.duration
        await vm.sendChat(command)
        guard let end = vm.pendingStudioHandoff, case .copyFrame(let last) = end.kind else {
            check(false,"endpoint rejected"); return
        }
        check(last.frame == 74 && last.time == scene.frameClock.seconds(74),"endpoint pins last legal source frame")
        vm.finishStudioHandoff(end,confirm:false)
        vm.project.canvasWidth = 4096; vm.project.canvasHeight = 4096
        await vm.sendChat(command)
        check(vm.pendingStudioHandoff == nil && vm.lookupCount == 0 && vm.exportRequests.isEmpty &&
              vm.imported.isEmpty && !vm.history.canUndo && writes == 1,
              "oversize refused; no automatic file, import, model, undo or hidden pasteboard action")
    }

    @MainActor static func suiteController() async throws {
        try await frameCopyController()
        try await projectedSVGController()
        for inChat in [true,false] {
            let vm = AppModel(); vm.project = suiteStage(); let original = vm.project
            func send(_ text: String) async {
                if inChat { await vm.sendChat(text) } else { await vm.generateAnimation(text,inChat:false) }
            }
            let command = "基准笔触 窗 0:1 宽4 #FF3366；第1秒切换父骨 花 到 手；锁定 IK 关节 尾中；多层变换 窗:线稿 位移 12,4；合成多人排练 对话：甲头,乙头；新建三维投影 盒 立方体 旋转 120度 3帧"
            await send(command)
            guard let first = vm.pendingStudioReview else { check(false,"missing native suite preview \(vm.notices)"); continue }
            check(vm.project == original && !vm.history.canUndo && first.summary.count == 6,"review before native edit \(inChat)")
            vm.revision += 1
            vm.finishStudioReview(first,apply:true)
            check(vm.project == original && !vm.history.canUndo, "stale suite preview can't commit")
            await send(command)
            guard let second = vm.pendingStudioReview else { check(false,"missing native suite retry"); continue }
            vm.finishStudioReview(second,apply:true); vm.finishStudioReview(second,apply:true)
            check(vm.project == second.proposed && vm.history.undoStack.count == 1 && vm.project.assets.count == original.assets.count + 3,
                  "six operations including real mesh raster and cast, one commit")
            await send("撤销")
            check(vm.project == original && !vm.history.canUndo, "one undo restores assets too")
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"; vm.currentTime = 1.27
            for (text,goal) in [("打开多人表演",StudioTool.cast),("打开 OBJ 导入",.mesh),("打开单帧与图像序列",.frames)] {
                await send(text)
                guard let gate = vm.pendingStudioHandoff, case .tool(let tool) = gate.kind else { check(false,"missing \(text)"); continue }
                check(goal == tool && !tool.explanation.isEmpty && vm.lookupCount == 0, "typed local route \(text)")
                vm.finishStudioHandoff(gate,confirm:false); vm.finishStudioHandoff(gate,confirm:true)
                check(vm.project == original && vm.imported.isEmpty && vm.exportRequests.isEmpty && !vm.history.canUndo, "no side effect: \(text)")
            }
            for (text,format,sequence,lo,hi) in [("导出当前帧 SVG","svg",false,30,30),("导出第0帧 JPEG","jpg",false,0,0),
                ("导出 BMP 序列 0 到 23 帧","bmp",true,0,23),("导出 TIFF 序列 0-1","tiff",true,0,1),
                ("导出 TGA 序列","tga",true,0,143),("导出 TIFF 第143帧","tiff",false,143,143)] {
                await send(text)
                guard let gate = vm.pendingStudioHandoff, case .frames(let request) = gate.kind else { check(false,"missing \(text) frame intent"); continue }
                check(request.format == format && request.sequence == sequence && request.from == lo && request.through == hi && vm.lookupCount == 0,
                      "actual FrameDeliveryRecipe checked in \(text)")
                vm.finishStudioHandoff(gate,confirm:true)
                check(vm.exportRequests.isEmpty && vm.project == original && !vm.history.canUndo,"opening settings not export \(text)")
            }
            let encodings: [(String, FrameProfile, Int?, Bool, Double)] = [
                ("导出透明 BMP 32位 序列 2 到 7 帧", .bmp32, nil, true, 1),
                ("导出透明 TGA RLE 序列 2 到 7 帧 75%", .tgaRLE, nil, true, 0.75),
                ("导出 TIFF PackBits 序列 2 到 7 帧", .tiffPackBits, nil, false, 1),
                ("导出 TIFF 16位 序列 2 到 7 帧", .tiff16, nil, false, 1),
                ("导出透明 TIFF 16位 PackBits 序列 2 到 7 帧 50%", .tiff16PackBits, nil, true, 0.5),
                ("导出 JPEG 质量85 序列 2 到 7 帧", .standard, 85, false, 1)
            ]
            for (text,profile,quality,alpha,scale) in encodings {
                await send(text)
                guard let gate = vm.pendingStudioHandoff, case .frames(let request) = gate.kind,
                      let recipe = request.recipe else { check(false,"missing typed bitmap proposal: \(text)"); continue }
                check(recipe.profile == profile && recipe.from == 2 && recipe.through == 7 && recipe.sequence &&
                      recipe.quality == (quality ?? 92) && recipe.transparent == alpha && recipe.scale == scale &&
                      request.jpegQuality == quality && vm.lookupCount == 0,"typed profile and pinned range: \(text)")
                check(StudioFrames.decode(request.action) == request, "lossless proposal roundtrip \(text)")
                vm.finishStudioHandoff(gate,confirm:true)
                check(vm.exportRequests.isEmpty && vm.project == original && !vm.history.canUndo,
                      "no file or mutation on review \(text)")
            }
            for blocked in ["导出透明 JPG", "导出透明 BMP", "导出 JPEG 质量0", "导出 TGA PackBits",
                            "导出 TIFF 16位 PackBits 到 /tmp/test", "导出透明 TIFF 16位 序列 0 到 144 帧",
                            "导出 TIFF 序列 0 到 144 帧","导出第144帧JPG","导入 OBJ /tmp/bad.obj","不要打开多人表演","导出 SVG 并分享"] {
                await send(blocked)
                check(vm.pendingStudioHandoff == nil && vm.lookupCount == 0 && vm.exportRequests.isEmpty && vm.imported.isEmpty,"\(blocked) no app effect")
            }
            vm.renderQueue.isRunning = true
            await send("导出当前帧 SVG")
            check(vm.pendingStudioHandoff == nil,"running queue blocks another image output")
        }
    }
}
#endif

extension StudioChatTests {
    static func artChannelPhrases() async throws {
        var p = SampleProject.blank()
        p.duration = 3; p.canvasWidth = 128; p.canvasHeight = 96
        let artist = VectorArt(shapes:[
            VectorShape(fillHex:"#FF0000",commands:Shapes.circle(center:Vec2(41,48),r:20)),
            VectorShape(fillHex:"#0000FF",commands:Shapes.circle(center:Vec2(60,48),r:28)),
            VectorShape(fillHex:"#00FF00",commands:Shapes.circle(center:Vec2(87,48),r:20))
        ])
        let target = Layer(name:"水珠",kind:.vector,art:artist,pivot:artist.bounds.center,bounds:artist.bounds)
        p.layers = [target]
        let viaPoints = try await edited("形状排序 水珠 0:0,0:1,0:2,0:3,2:1,2:2,2:3,2:4 相邻",p)
        check(viaPoints.layers[0].art?.shapes.map(\.fillHex) == ["#FF0000","#00FF00","#0000FF"],"whole cubic shape selection by logical anchor identity")
        let wrong = try PlanParser.parse(#"[{"preset":"shape_stack","target":"水珠","switchTo":"0:0,0:1,0:2,0:3,1:0","shape":"front"}]"#)
        check(PreparedPlan.baked(wrong, project: p, at: 0).editedProject == nil,"partial additional shape selection rolls back")
        for pair in ["0:0,0:0","0:0,1","1:","0::3",":1","-1:0"] {
            let plan = try PlanParser.parse("[{\"preset\":\"shape_stack\",\"target\":\"水珠\",\"switchTo\":\"\(pair)\",\"shape\":\"front\"}]")
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(tx.editedProject == nil && tx.failure != nil && tx.effects.isEmpty, "bad anchor pair rejected: \(pair)")
        }
        let request = "形状排序 水珠 0,2 相邻；液态形状 水珠 1 融合 圆角8；第1秒液态形状 水珠 1 半径键24 线性；第0.5秒形状排序键 水珠 0,1 置顶"
        let planned = try await builtin(request,p)
        let prepared = await PreparedPlan.prepareForEditor(planned,project:p,at:0)
        let stamp = UUID()
        var history = History()
        guard let review = StudioReview(prepared,original:p,epoch:stamp,revision:1,request:request,at:0,inChat:true,wasPlaying:false),
              let q = review.accept(current:p,time:0,epoch:stamp,revision:1,history:&history),
              let l = q.layers.first, let art = l.art else {
            check(false,"reviewed liquid radius + stack plan failed \(planned.reply) \(planned.actions.map(\.shape)) \(prepared.report.items.map(\.status))")
            return
        }
        check(prepared.effects.isEmpty && review.summary.count == 4 && history.undoStack.count == 1,"four art edits, one review and undo")
        check(art.shapes.map(\.fillHex) == ["#FF0000","#00FF00","#0000FF"],"source neighbors preserve relative paint")
        check(art.shapes[1].liquidMode == .blend && l.vectorArt(at:0.5)?.shapes[1].liquidRounding == 16,"live radius interpolation")
        check(art.drawOrder(at:0.49) == [0,1,2] && art.drawOrder(at:0.5) == [2,0,1],"liquid held depth, stable source indices")
        let same = try ProjectFile.decode(JSONEncoder().encode(q))
        check(q == same && history.undo(current:q,time:0)?.0 == p && history.redo(current:p,time:0)?.0 == q,"art channels survive reopen/undo/redo")
        check(StudioDiscovery.vectorHint(l).contains("depthKeys=1") && StudioDiscovery.vectorHint(l).contains("radiusKeys=2"),"art keys in machine inspection")
        let wire = try PlanParser.parse(#"[{"preset":"liquid_move","target":"水珠","from":1,"shape":"radius","value":20,"start":1.5},{"preset":"shape_stack","target":"水珠","hint":"key","shape":"back","switchTo":"0,1","start":1.5}]"#)
        let result = PreparedPlan.baked(wire, project: q, at: 0).editedProject
        check(result?.layers[0].vectorArt(at:1.5)?.shapes[1].liquidRounding == 20 &&
              result?.layers[0].art?.drawOrder(at:1.5) == [0,1,2], "typed wire edits use same document tracks")
        let noValue = #"[{"preset":"liquid_move","target":"水珠","from":1,"shape":"radius","start":1.5}]"#
        check((try? PlanParser.parse(noValue)) == nil,"radius is never inferred")
        let bad = try PlanParser.parse(#"[{"preset":"liquid_move","target":"水珠","from":1,"shape":"radius","start":0.5,"value":20},{"preset":"shape_stack","target":"水珠","switchTo":"1","shape":"back"}]"#)
        let rejected = PreparedPlan.baked(bad, project: q, at: 0)
        check(rejected.editedProject == nil,"partial cluster rejected, preceding width key rolls back")
        let deleted = try await edited("第0.5秒删除形状排序键 水珠；第1秒液态形状 水珠 1 删除半径键",q)
        check(deleted.layers[0].art?.hasStackKeys == false && deleted.layers[0].art?.shapes[1].liquidRadiusTrack?.keys.count == 1,"delete only exact requested keys")
        let cleared = try await edited("液态形状 水珠 1 清除全部半径键",deleted)
        check(cleared.layers[0].art?.hasArtTracks == false && cleared.layers[0].art?.shapes[1].liquidRounding == 8,"clear radius track retains source radius")
        let timed = try PlanParser.parse(#"[{"preset":"retime","from":0,"to":2,"value":2}]"#)
        if var short = PreparedPlan.baked(timed, project: q, at: 0).editedProject {
            check(short.layers[0].art?.shapes[1].liquidRadiusTrack?.keys.map(\.time) == [0,0.5] &&
                  short.layers[0].art?.shapes[0].paintOrderTrack?.keys.map(\.time) == [0.25], "retime carries both art tracks")
            ActionApplier.clearAnimation(&short)
            check(short.layers[0].art == cleared.layers[0].art,"clear animation retains cluster, paint and source paths")
        } else { check(false,"art channel retime rejected") }
    }
}

// BEGIN O07 FIXTURE (also compiled by the focused native export worker)
enum ObliqueDrawing {
    static let command = "导出透明透视 SVG 序列 0 到 12 帧"
    static func project() throws -> Project {
        var p = Project(name:"倾斜的月窗")
        p.canvasWidth = 320; p.canvasHeight = 200; p.fps = 24; p.duration = 1
        p.transparentBackground = false; p.backgroundHex = "#999999"
        var lens = MultiplaneCamera(enabled:true, aperture:0)
        var rig = Camera3D()
        rig.orbitYaw.setKey(time:0, value:-24,easing:.linear)
        rig.orbitYaw.setKey(time:0.5,value:24)
        rig.orbitPitch.defaultValue = -12
        rig.roll.defaultValue = 4
        lens.camera3D = rig; p.camera.multiplane = lens
        func make(_ name:String,_ order:Int,_ distance:Double,_ shape:VectorShape) -> Layer {
            let art = VectorArt(shapes:[shape])
            var l = Layer(name:name,kind:.vector,order:order,art:art,bounds:art.bounds)
            l.planeDistance = distance
            return l
        }
        var moon = make("月",0,9,VectorShape(fillHex:"#FF6150",commands:Shapes.ellipse(center:Vec2(129,93),rx:57,ry:42)))
        moon.anim.x.setKey(time:0,value:0,easing:.linear)
        moon.anim.x.setKey(time:0.5,value:24)
        var matte = make("窗",1,11,VectorShape(fillHex:"#000000",commands:Shapes.rect(Rect(minX:115,minY:45,maxX:184,maxY:154))))
        matte.visible = false
        matte.anim.x.setKey(time:0,value:0,easing:.linear)
        matte.anim.x.setKey(time:0.5,value:12)
        moon.maskLayerID = matte.id
        let wall = make("靛青",2,12,VectorShape(fillHex:"#203963",strokeHex:"#46D5EF",strokeWidth:4,
                    commands:Shapes.rect(Rect(minX:49,minY:37,maxX:262,maxY:168))))
        var ink = make("金线",3,8.5,VectorShape(fillHex:"#00000000",strokeHex:"#FFCD47",strokeWidth:4,
                       commands:Shapes.line(Vec2(68,160),Vec2(248,160))))
        try ink.setInkStop(shape:0,command:0,width:2,hex:"#FFCD47")
        try ink.setInkStop(shape:0,command:1,width:13,hex:"#FFCD47")
        let arch = make("弦",4,8.75,VectorShape(fillHex:"#3BE08F",commands:[
            .move(Vec2(46,72)), .quad(control:Vec2(80,13),to:Vec2(114,72)), .close]))
        let hidden = Layer(name:"UNUSED",kind:.text,order:5,visible:false,text:TextSpec(text:"HIDDEN_TEXT"))
        p.layers = [moon,matte,wall,ink,arch,hidden]
        return p
    }

    static let edgeCommand = "导出透明透视硬切渐变 SVG 序列 0 到 12 帧"
    static let edgeEdit = "渐变样式 光谱 0 晨线 线性 0.1,0.2到0.9,0.8 色标0:#182858 0.35:#48B0F0 0.35:#FF9830 1:#EC3048；渐变硬边键 光谱 0 晨线 色标1 到0.65 0.5秒；渐变样式 辉光 0 日环 径向 0.5,0.5到0.38,0.52 半径0.48 色标0:#FFFAD4 0.34:#FFC060 0.34:#00FF00 0.34:#982068 0.72:#E04888 0.72:#243860 1:#102038；渐变样式 透明度 0 半影 线性 0,0到1,0 色标0.5:#11223340 0.5:#EE3322BF"

    static let paintCommand = "导出透明透视渐变 SVG 序列 0 到 12 帧"

    static let paintEdit = "渐变样式 光谱 0 晨光 线性 0,0到1,0 色标0:#F05030 0.35:#40D090 1:#4060F0；渐变键 光谱 0 晨光 0.5秒 线性 0,0到1,0 色标0:#F05030 0.65:#40D090 1:#4060F0；渐变样式 辉光 0 琥珀 径向 0.5,0.5到0.38,0.52 半径0.48 色标0:#FFFFFF 1:#F08020"

    // The top two shapes intentionally start flat. Both controllers and
    // the focused editor worker perform the paint edit before the export.
    static func paintBase() throws -> Project {
        var p = try project()
        p.name = "棱彩"
        func make(_ name:String,_ order:Int,_ shape:VectorShape) -> Layer {
            let art = VectorArt(shapes:[shape])
            var l = Layer(name:name,kind:.vector,order:order,art:art,bounds:art.bounds)
            l.planeDistance = 10
            return l
        }
        let ribbon = make("光谱",0,VectorShape(fillHex:"#372450",
            commands:Shapes.rect(Rect(minX:48,minY:42,maxX:140,maxY:88))))
        let light = make("辉光",1,VectorShape(fillHex:"#451C2A",
            commands:Shapes.ellipse(center:Vec2(210,65),rx:40,ry:27)))
        var sky = make("天幕",2,VectorShape(fillHex:"#00000000",strokeHex:"#D7FFFF",strokeWidth:2,
            commands:Shapes.rect(Rect(minX:44,minY:115,maxX:136,maxY:161)),
            gradient:Gradient(fromHex:"#100F3C",toHex:"#9A90FD",angleDeg:32)))
        sky.anim.x.setKey(time:0,value:0,easing:.linear)
        sky.anim.x.setKey(time:0.5,value:12)
        let edge = Shapes.rect(Rect(minX:170,minY:115,maxX:262,maxY:161))
        let alpha = Gradient(stops:[.init(offset:0,hex:"#11223300"),.init(offset:1,hex:"#EE3322FF")],
                             start:.zero,end:.unitX)
        var matte = make("透明度",3,VectorShape(fillHex:"#00000000",commands:edge,gradient:alpha))
        matte.visible = false
        var lamp = make("暗灯",4,VectorShape(fillHex:"#EE8822",commands:edge))
        lamp.maskLayerID = matte.id
        p.layers = [ribbon,light,sky,matte,lamp]
        return p
    }

    static func write(_ recipe:FrameDeliveryRecipe,_ project:Project,to url:URL) throws -> Int {
        try recipe.write(project:project,playhead:0,to:url,prepare:{ _ in fatalError("No GPU preparation for SVG") },
                         render:{ _,_,_,_ in fatalError("No raster readback for SVG") },progress:{ _ in })
    }
}
// END O07 FIXTURE

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor private static func projectedHardStopController(_ base:URL) async throws {
        let blank = try ObliqueDrawing.paintBase()
        try JSONEncoder().encode(blank).write(to:base.appendingPathComponent("Halo-before.animuse"))
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = blank; vm.plannerKind = .builtin
            func send(_ s:String) async {
                if chat { await vm.sendChat(s) } else { await vm.generateAnimation(s,inChat:false) }
            }
            await send(ObliqueDrawing.edgeEdit)
            guard let edit = vm.pendingStudioReview else { check(false,"O07 hard stops missing review"); continue }
            check(vm.project == blank && vm.pendingStudioHandoff == nil && !vm.history.canUndo,
                  "O07 no early gradient or mask changes")
            vm.finishStudioReview(edit,apply:true)
            vm.finishStudioReview(edit,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"O07 hard stops no receipt"); continue }
            let painted = vm.project
            check(receipt.tools == ["paint_style","paint_edge","paint_style","paint_style"] &&
                  painted == edit.proposed && vm.history.undoStack.count == 1 && painted != blank,
                  "O07 diagonal sweep, double radial ring and alpha step in one reviewed edit")
            let source = try JSONEncoder().encode(painted)
            let halo = try ProjectFile.decode(source)
            check(halo == painted && halo.layers[0].art?.shapes.first?.paintStyle?.sample(at:0.25).stops?.map(\.offset) == [0,0.5,0.5,1] &&
                  halo.layers[1].art?.shapes.first?.gradient?.stops?.count == 7 &&
                  halo.layers[3].art?.shapes.first?.gradient?.stops?.first?.hex == "#11223340",
                  "O07 paired/triple stops survive sampling and reopen")
            vm.undo()
            check(vm.project == blank && !vm.history.canUndo,"O07 undo all four edits, including hidden stencil")
            vm.project = halo; vm.changed(); vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            await send("检查渐变样式")
            guard let read = vm.pendingStudioHandoff, case .inspection(let labels) = read.kind else {
                check(false,"O07 missing hard-stop readback"); continue
            }
            check(labels.contains("晨线") && labels.contains("日环") && labels.contains("0.35:#48B0F0 0.35:#FF9830"),
                  "O07 inspect hard-stop order after reopen")
            vm.finishStudioHandoff(read,confirm:false)
            for phrase in ["不要导出透视硬切渐变 SVG","导出透视硬切渐变 SVG 并分享","导出透视硬切渐变 SVG /tmp/x"] {
                await send(phrase)
                check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty && vm.lookupCount == 0,
                      "O07 only positive pathless proposals: " + phrase)
            }
            await send(ObliqueDrawing.edgeCommand)
            guard let ticket = vm.pendingStudioHandoff, case .frames(let request) = ticket.kind,
                  let recipe = request.recipe else { check(false,"O07 hard stop no proposal"); continue }
            check(request.requirePerspective && request.transparent && request.sequence &&
                  request.from == 0 && request.through == 12 && request.explanation.contains("保留同位置硬切色标") &&
                  StudioFrames.decode(request.action) == request, "O07 explicit projection preserves hard stops")
            vm.finishStudioHandoff(ticket,confirm:true)
            check(vm.exportRequests.isEmpty && vm.project == halo && !vm.history.canUndo && vm.lookupCount == 0,
                  "O07 opening hard-stop export settings never starts a job or calls a provider")
            // Simulate only the separate user confirmation, not the file writer.
            let output = base.appendingPathComponent(chat ? "Halo.zip" : "Halo-advanced.zip")
            let count = try ObliqueDrawing.write(recipe,vm.project,to:output)
            check(count == 13 && vm.project == halo,"O07 actual native hard-stop sequence, source unchanged")
            if chat {
                try source.write(to:base.appendingPathComponent("Halo.animuse"))
                try Data(receipt.json.utf8).write(to:base.appendingPathComponent("Halo-receipt.json"))
                try Data(edit.summary.joined(separator:"\n").utf8).write(to:base.appendingPathComponent("Halo-review.txt"))
                try Data(ObliqueDrawing.edgeEdit.utf8).write(to:base.appendingPathComponent("Halo-edit.txt"))
                var still = recipe
                still.from = 6; still.through = 6; still.sequence = false
                _ = try ObliqueDrawing.write(still,vm.project,to:base.appendingPathComponent("Halo-6.svg"))
            }
        }
        let primary = try Data(contentsOf:base.appendingPathComponent("Halo.zip"))
        let secondary = try Data(contentsOf:base.appendingPathComponent("Halo-advanced.zip"))
        check(primary == secondary,"O07 chat and advanced produce identical hard-edge archives")
    }

    @MainActor static func projectedSVGController() async throws {
        let before = total, initial = failures.count
        let fm = FileManager.default
        let target = ProcessInfo.processInfo.environment["ANIMUSE_WORKSPACE_EVIDENCE"]
        let base = target.map { URL(fileURLWithPath:$0).appendingPathComponent("O07") } ??
            fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:base,withIntermediateDirectories:true)
        defer { if target == nil { try? fm.removeItem(at:base) } }
        let original = try ObliqueDrawing.project()
        let bytes = try JSONEncoder().encode(original)
        try bytes.write(to:base.appendingPathComponent("Moon.animuse"))
        let reopened = try ProjectFile.decode(bytes)
        check(reopened == original,"O07 saved drawing and 3D camera restored")
        for chat in [true,false] {
            let vm = AppModel()
            vm.project = reopened; vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            func send(_ phrase:String) async {
                if chat { await vm.sendChat(phrase) } else { await vm.generateAnimation(phrase,inChat:false) }
            }
            for invalid in ["不要导出透视 SVG","导出透视 SVG 并分享","导出透视 SVG /tmp/no",
                            "导出透视 SVG 序列 12 到 3 帧","导出透视 SVG 序列 0 到 24 帧"] {
                await send(invalid)
                check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty && vm.lookupCount == 0,
                      "O07 malformed request has no side effect: " + invalid)
            }
            vm.project.camera.multiplane = nil
            await send(ObliqueDrawing.command)
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty,"O07 explicit projection needs active camera")
            vm.project = reopened
            await send(ObliqueDrawing.command)
            guard let cancelled = vm.pendingStudioHandoff else { check(false,"O07 cancelled proposal"); continue }
            vm.finishStudioHandoff(cancelled,confirm:false)
            vm.finishStudioHandoff(cancelled,confirm:true)
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty,"O07 cancelled handoff cannot be replayed")
            await send(ObliqueDrawing.command)
            guard let stale = vm.pendingStudioHandoff else { check(false,"O07 stale proposal"); continue }
            vm.revision += 1
            vm.finishStudioHandoff(stale,confirm:true)
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty,"O07 stale handoff cannot export")
            await send(ObliqueDrawing.command)
            guard let handoff = vm.pendingStudioHandoff, case .frames(let request) = handoff.kind,
                  let recipe = request.recipe else { check(false,"O07 projected handoff"); continue }
            check(request.requirePerspective && request.explanation.contains("近裁面") && recipe.requirePerspective &&
                  request.from == 0 && request.through == 12 && request.sequence && request.transparent &&
                  StudioFrames.decode(request.action) == request,"O07 reviewed projected typed scope")
            check(vm.exportRequests.isEmpty && vm.lookupCount == 0 && !vm.history.canUndo && vm.project == original,
                  "O07 no provider, mutation or export before operator confirmation")
            vm.finishStudioHandoff(handoff,confirm:true)
            check(vm.exportRequests.isEmpty && !vm.history.canUndo && vm.project == original,
                  "O07 opening settings is not an export")
            // The test operator now confirms the unchanged in-sheet settings.
            let output = base.appendingPathComponent(chat ? "Moon.zip" : "Moon-advanced.zip")
            let count = try ObliqueDrawing.write(recipe,vm.project,to:output)
            check(count == 13 && vm.project == original, "O07 actual vector archive, original unchanged")
            if chat {
                var still = recipe
                still.from = 6; still.through = 6; still.sequence = false
                _ = try ObliqueDrawing.write(still,vm.project,to:base.appendingPathComponent("Moon-6.svg"))
            }
            // Both controllers must author the actual paint data, not just
            // request an export of pre-baked demonstration art.
            let blank = try ObliqueDrawing.paintBase()
            vm.project = blank; vm.changed()
            vm.plannerKind = .builtin
            await send(ObliqueDrawing.paintEdit)
            guard let edit = vm.pendingStudioReview else { check(false,"O07 paint edit missing review"); continue }
            check(vm.project == blank && !vm.history.canUndo && vm.pendingStudioHandoff == nil,
                  "O07 before/after paint review has no early mutations")
            vm.finishStudioReview(edit,apply:true)
            vm.finishStudioReview(edit,apply:true)
            guard let receipt = vm.lastStudioReceipt else { check(false,"O07 paint receipt missing"); continue }
            let painted = vm.project
            check(receipt.tools == ["paint_style","paint_key","paint_style"] &&
                  painted == edit.proposed && vm.history.undoStack.count == 1 && painted != blank,
                  "O07 three paint edits in one reviewed, one-shot transaction")
            let source = try JSONEncoder().encode(painted)
            let prism = try ProjectFile.decode(source)
            let style = prism.layers[0].art?.shapes.first?.paintStyle
            check(prism == painted && style?.sample(at:0).stops?[1].offset == 0.35 &&
                  style?.sample(at:0.5).stops?[1].offset == 0.65 && prism.layers[1].art?.shapes.first?.gradient?.isRadial == true,
                  "O07 editable moving stops and displaced radial focus survive reopen")
            if chat {
                try JSONEncoder().encode(blank).write(to:base.appendingPathComponent("Prism-before.animuse"))
                try Data(receipt.json.utf8).write(to:base.appendingPathComponent("Prism-receipt.json"))
                try Data(edit.summary.joined(separator:"\n").utf8).write(to:base.appendingPathComponent("Prism-review.txt"))
                try Data(ObliqueDrawing.paintEdit.utf8).write(to:base.appendingPathComponent("Prism-edit.txt"))
            }
            vm.undo()
            check(vm.project == blank && !vm.history.canUndo,"O07 one undo restores the unpainted original")
            vm.project = prism; vm.changed()
            vm.plannerKind = .cloud
            await send("检查渐变样式")
            guard let inspect = vm.pendingStudioHandoff, case .inspection(let labels) = inspect.kind else {
                check(false,"O07 missing style readback"); continue
            }
            check(labels.contains("晨光") && labels.contains("琥珀") && labels.contains("radial") && vm.lookupCount == 0,
                  "O07 inspect approved and reopened paint before export")
            vm.finishStudioHandoff(inspect,confirm:false)
            for invalid in ["不要导出透视渐变 SVG","导出透视渐变 SVG 并分享","导出透视渐变 SVG 序列 12 到 3 帧"] {
                await send(invalid)
                check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty && vm.lookupCount == 0,
                      "O07 no implicit painted output: "+invalid)
            }
            await send(ObliqueDrawing.paintCommand)
            guard let ticket = vm.pendingStudioHandoff, case .frames(let paintRequest) = ticket.kind,
                  let paintRecipe = paintRequest.recipe else { check(false,"O07 no painted recipe"); continue }
            check(paintRequest.explanation.contains("渐变") && paintRequest.explanation.contains("近裁面") &&
                  paintRequest.requirePerspective && paintRecipe == recipe && StudioFrames.decode(paintRequest.action) == paintRequest,
                  "O07 exposes paint approximation and projection limits before review")
            check(vm.lookupCount == 0 && vm.exportRequests.isEmpty && !vm.history.canUndo && vm.project == painted,
                  "O07 painted proposal isolated from provider, files and project")
            vm.finishStudioHandoff(ticket,confirm:true)
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty && vm.project == painted,
                  "O07 painted proposal opens settings only")
            let paintedURL = base.appendingPathComponent(chat ? "Prism.zip" : "Prism-advanced.zip")
            let paintedCount = try ObliqueDrawing.write(paintRecipe,vm.project,to:paintedURL)
            check(paintedCount == 13 && vm.project == painted,"O07 operator confirmed painted export")
            if chat {
                try source.write(to:base.appendingPathComponent("Prism.animuse"))
                var still = paintRecipe
                still.from = 6; still.through = 6; still.sequence = false
                _ = try ObliqueDrawing.write(still,vm.project,to:base.appendingPathComponent("Prism-6.svg"))
            }
        }
        let main = try Data(contentsOf:base.appendingPathComponent("Moon.zip"))
        let advanced = try Data(contentsOf:base.appendingPathComponent("Moon-advanced.zip"))
        check(main == advanced,"O07 chat and advanced SVG bytes identical")
        let primary = try Data(contentsOf:base.appendingPathComponent("Prism.zip"))
        let secondary = try Data(contentsOf:base.appendingPathComponent("Prism-advanced.zip"))
        check(primary == secondary && primary != main,"O07 painted chat and advanced produce identical, distinct archives")
        try await projectedHardStopController(base)
        if failures.count == initial {
            print("PASS O07 hard stops: chat + advanced invoked four reversible local edits, reopened and read their ordered stops, then reviewed identical native SVG sequences, no provider.")
            print("PASS O07 paint EDIT/REOPEN: chat + advanced applied paint_style, paint_key, paint_style once, undid once, reloaded identical native project and inspected both gradients.")
            print("PASS O07 paint AI: chat + advanced typed gradient review, operator confirmation, identical 13-frame SVGs, no provider or mutation.")
            print("PASS O07 perspective SVG: \(total-before) checks, chat + advanced reviewed recipe, cancellation/stale/disabled camera, identical 13-frame vector archives and one still.")
        }
    }
}
#endif
