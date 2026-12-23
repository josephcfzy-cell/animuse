import Foundation

extension StudioChatTests {
    static func bucketStudioTests() throws {
        var p = Project(name:"可见层描摹")
        p.canvasWidth = 220; p.canvasHeight = 100; p.duration = 2; p.transparentBackground = true
        let frame = VectorShape(fillHex:"#00000000",strokeHex:"#506077",strokeWidth:2,
                                commands:Shapes.rect(Rect(center:Vec2(50,50),size:Vec2(80,80))))
        func line(_ a:Vec2,_ b:Vec2) -> VectorShape {
            var s = frame; s.commands = [.move(a),.line(b)]; return s
        }
        let first = VectorArt(shapes:[frame])
        let second = first.transformed(by:.translation(Vec2(100,0)))
        let target = Layer(name:"线稿",kind:.vector,art:first,bounds:first.bounds)
        let upper = Layer(name:"参照",kind:.vector,order:1,art:second,bounds:second.bounds)
        p.layers = [target,upper]
        let cmd = "原线填色 线稿 40,30 补缝 0 #825AD9；跨层描摹 线稿 140,30 补缝 2 #825AD9；同色替换 线稿 40,30 #5ECADB；形状换色 线稿 140,30 #DD5511"
        guard let plan = StudioPhrases.plan(cmd) else { check(false,"bucket phrases missing"); return }
        check(plan.actions.map(\.shape) == ["vector","visible","swatch","recolor"],"bucket scope not guessed")
        check(StudioActions.checkedModelPlan(plan,prompt:cmd).actions.count == 4,"explicit compound bucket")
        let tx = PreparedPlan.baked(plan, project: p, at: 0.5)
        let epoch = UUID()
        guard let review = StudioReview(tx,original:p,epoch:epoch,revision:1,request:cmd,at:0.5,inChat:true,wasPlaying:false)
        else { check(false,"bucket preview: \(tx.report.items.map(\.status))"); return }
        check(review.original == p && review.summary.count == 4 && tx.effects.isEmpty,"vector preview never writes or exports")
        var history = History()
        check(review.accept(current:p,time:0.5,epoch:epoch,revision:2,history:&history) == nil && !history.canUndo,"bucket revision guard")
        guard let q = review.accept(current:p,time:0.5,epoch:epoch,revision:1,history:&history) else {
            check(false,"bucket transaction refused"); return
        }
        check(q.layers[0].art?.shapes.map(\.fillHex) == ["#DD5511","#5ECADB"] && q.layers[1] == upper,
              "reuse path + all visible + hit-tested recolor")
        check(try VectorBucket.sample(layerID:target.id,seed:Vec2(40,30),time:0.5,in:q).matches == 1,"readback after AI")
        check(history.undo(current:q,time:0.5)?.0 == p && history.undoStack.isEmpty,"one undo across 4 bucket edits")
        for changed in [cmd.replacingOccurrences(of:"同色替换",with:"形状换色"),
                        cmd.replacingOccurrences(of:"跨层描摹",with:"本层描摹"),
                        cmd.replacingOccurrences(of:"形状换色",with:"同色替换"),
                        cmd.replacingOccurrences(of:"140,30",with:"141,30"),
                        cmd.replacingOccurrences(of:"#5ECADB",with:"#ABCDEC"),
                        cmd.replacingOccurrences(of:"补缝 2",with:"补缝 3")] {
            check(StudioActions.checkedModelPlan(plan,prompt:changed).actions.isEmpty,"reject invented operation, point or color: \(changed)")
        }
        let canvas = "画面描摹 线稿 40,30 补缝 0 #825AD9"
        if let a = StudioPhrases.plan(canvas) {
            check(a.actions.first?.shape == "canvas" && StudioActions.checkedModelPlan(a,prompt:canvas).actions.count == 1,"composed frame exact scope")
            check(StudioActions.checkedModelPlan(a,prompt:"跨层描摹 线稿 40,30 补缝 0 #825AD9").actions.isEmpty,"no implicit frame access")
        } else { check(false,"no frame trace command") }
        let cut = VectorArt(shapes:[line(Vec2(5,50),Vec2(115,50)),line(Vec2(22,8),Vec2(22,90)),line(Vec2(92,8),Vec2(92,90))])
        p.layers[0].art = cut; p.layers[0].bounds = cut.bounds
        for (word,x,mode) in [("裁尾",10,"tail"),("切段",55,"cut"),("焊接",22,"weld")] {
            let text = "\(word) 线稿 \(x),50 容差 2"
            guard let plan = StudioPhrases.plan(text) else { check(false,"missing trim phrase"); continue }
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(plan.actions.first?.shape == mode && tx.editedProject?.layers[0].art != cut && tx.failure == nil &&
                  tx.editedProject?.layers[1] == upper && tx.effects.isEmpty,"trim preview \(text) \(tx.report.items.map(\.status))")
            check(StudioActions.checkedModelPlan(plan,prompt:text).actions.count == 1,"explicit \(text)")
            check(StudioActions.checkedModelPlan(plan,prompt:"更换线稿颜色").actions.isEmpty &&
                  StudioActions.checkedModelPlan(plan,prompt:text.replacingOccurrences(of:"容差 2",with:"容差 8")).actions.isEmpty,
                  "no inferred trim / tolerance")
        }
        for bad in [
            ##"{"preset":"vector_bucket","target":"线稿","shape":"any","x":40,"y":30,"value":0,"color":"#FF5533"}"##,
            ##"{"preset":"vector_bucket","target":"线稿","shape":"swatch","x":40,"y":30,"value":2,"color":"#FF5533"}"##,
            #"{"preset":"vector_trim","target":"线稿","shape":"weld","x":22,"y":50,"value":0}"#,
            #"{"preset":"vector_trim","target":"线稿","shape":"tail","x":10,"y":50,"value":2,"text":"payload"}"#,
            #"{"preset":"vector_trim","target":"线稿","shape":"tail","x":80,"y":50,"value":2}"#
        ] {
            let plan = try PlanParser.parse(#"[{"preset":"vector_trim","target":"线稿","shape":"tail","x":10,"y":50,"value":2},"# + bad + "]")
            let tx = PreparedPlan.baked(plan, project: p, at: 0)
            check(tx.editedProject == nil && tx.failure != nil,"malformed second operation rolls back \(bad)")
        }
    }
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func linkedBucket28() async throws {
        let before = total, bad = failures.count
        let ring = VectorShape(fillHex:"#00000000",strokeHex:"#41628A",strokeWidth:4,
                               commands:Shapes.circle(center:Vec2(60,70),r:42))
        var edge = ring
        edge.commands = [.move(Vec2(70,5)),.line(Vec2(70,150))]
        let art = VectorArt(shapes:[ring,edge])
        let layer = Layer(name:"线稿",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        var source = Project(name:"联动填色")
        source.canvasWidth = 240; source.canvasHeight = 160; source.fps = 24; source.duration = 2
        source.layers = [layer]
        let prompt = "联动填色 线稿 40,70 #FBAA32"
        let wire = ##"{"request":"联动填色 线稿 40,70 #FBAA32","actions":[{"preset":"vector_bucket","target":"线稿","x":40,"y":70,"shape":"linked","value":0,"color":"#FBAA32"}]}"##
        let plan = try PlanParser.parse(wire)
        let parsed = try await builtin(prompt,source)
        check(plan.actions == parsed.actions && parsed.actions.count == 1,"D15 linked planner parity")
        check(StudioActions.checkedModelPlan(plan,prompt:prompt).actions.count == 1,"D15 explicit approved scope")
        for mismatch in ["原线填色 线稿 40,70 补缝 0 #FBAA32","联动填色 线稿 41,70 #FBAA32",
                         "联动填色 线稿 40,70 #FBAA33","固定填色 线稿 40,70"] {
            check(StudioActions.checkedModelPlan(plan,prompt:mismatch).actions.isEmpty,"D15 reject changed scope")
        }
        var direct = source
        try VectorBucket.apply(layerID:layer.id,seed:Vec2(40,70),gap:0,color:"#FBAA32",mode:.linked,in:&direct)
        check(MohoPreflight.inspect(direct).findings.contains { $0.code == "liveBucket" && $0.level == .limit },
              "D15 Moho preflight must warn about a live fill")
        check(MohoPreflight.overlaySummary(direct).contains("联动填色"),"D15 warn before requesting a source")
        #if ANIMUSE_POINT_RIG_BRIDGE
        do { _ = try MohoExchange.encode(direct); check(false,"D15 live references must not disappear in Moho") }
        catch MohoPreflight.LiveBucketError.unsupported { check(true,"D15 safely rejected unsupported link") }
        do { _ = try MohoOverlay.preview(direct,original:URL(fileURLWithPath:"/unused")); check(false,"D15 unsupported writeback") }
        catch MohoPreflight.LiveBucketError.unsupported { check(true,"D15 safely rejected unsupported link") }
        #endif
        for input in [prompt,"工具调用 "+wire] {
            let app = AppModel(); app.project = source
            await app.sendChat(input)
            guard let pending = app.pendingStudioReview else { check(false,"D15 link preview: \(app.notices)"); continue }
            check(pending.proposed == direct && app.project == source,"D15 review only")
            app.finishStudioReview(pending,apply:false)
            check(!app.history.canUndo && app.project == source,"D15 cancel")
            await app.sendChat(input)
            guard let final = app.pendingStudioReview else { check(false,"D15 cannot repeat link"); continue }
            app.finishStudioReview(final,apply:true)
            check(app.project == direct && app.lastStudioReceipt?.tools == ["vector_bucket"],"D15 controller commits native link")
            await app.sendChat("基准点群 线稿 2 偏移 9,0")
            guard let moved = app.pendingStudioReview else { check(false,"D15 source move: \(app.notices)"); continue }
            app.finishStudioReview(moved,apply:true)
            let reopened = try ProjectFile.decode(JSONEncoder().encode(app.project))
            let sampled = try? VectorBucket.sample(layerID:layer.id,seed:Vec2(74,70),time:0,in:reopened)
            check(reopened == app.project && sampled?.color == "#FBAA32","D15 source line drives visible region")
            await app.sendChat("固定填色 线稿 40,70")
            guard let baked = app.pendingStudioReview else { check(false,"D15 freeze preview: \(app.notices)"); continue }
            app.finishStudioReview(baked,apply:true)
            check(app.project.layers[0].art?.hasBucketRegions == false,"D15 explicit freeze")
            app.undo(); check(app.project == reopened,"D15 undo freeze")
            app.undo(); check(app.project == direct,"D15 undo movement")
            app.undo(); check(app.project == source,"D15 undo link")
        }
        try await curvedBucket424()
        if bad == failures.count { print("PASS D15 AI: \(total-before) checks via sendChat, exact tool JSON, confirmation, movement, reopened color, freeze and undo") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func curvedBucket424() async throws {
        let before = total, bad = failures.count
        let rim = Shapes.rect(Rect(minX:20,minY:20,maxX:180,maxY:140))
        let edge = [PathCommand.move(Vec2(88,2)),.cubic(c1:Vec2(156,52),c2:Vec2(156,102),to:Vec2(88,152))]
        let art = VectorArt(shapes:[rim,edge].map {
            VectorShape(fillHex:"#00000000",strokeHex:"#41628A",strokeWidth:4,commands:$0)
        })
        let layer = Layer(name:"线稿",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        var source = Project(name:"弯曲分界线")
        source.canvasWidth = 240; source.canvasHeight = 160; source.fps = 24; source.duration = 2
        source.layers = [layer]
        let prompt = "联动填色 线稿 120,77 #FBAA32"
        let action = ##"{"preset":"vector_bucket","target":"线稿","x":120,"y":77,"shape":"linked","value":0,"color":"#FBAA32"}"##
        let encoded = "{\"request\":\"" + prompt + "\",\"actions\":[" + action + "]}"
        var direct = source
        try VectorBucket.apply(layerID:layer.id,seed:Vec2(120,77),gap:0,color:"#FBAA32",mode:.linked,in:&direct)
        check(direct.layers[0].art?.shapes.first?.bucketRole == .positive,"D15 curve not chord")
        for text in [prompt,"工具调用 "+encoded] {
            let app = AppModel(); app.project = source
            await app.sendChat(text)
            guard let review = app.pendingStudioReview else { check(false,"D15 missing curve preview"); continue }
            check(app.project == source && review.proposed == direct,"D15 curve preview has exact native geometry")
            app.finishStudioReview(review,apply:true)
            check(app.project == direct && app.lastStudioReceipt?.tools == ["vector_bucket"],"D15 curve commit")
            app.undo(); check(app.project == source,"D15 curve undo")
        }
        let app = AppModel(); app.project = source
        await app.sendChat("多区上色 线稿 linked 0 120,77,#FBAA32 165,77,#1769CD")
        guard let both = app.pendingStudioReview else { check(false,"D15 missing batch preview"); return }
        app.finishStudioReview(both,apply:true)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(app.project))
        check(try VectorBucket.sample(layerID:layer.id,seed:Vec2(120,77),time:0,in:reopened).color == "#FBAA32","D15 positive after reopen")
        check(try VectorBucket.sample(layerID:layer.id,seed:Vec2(165,77),time:0,in:reopened).color == "#1769CD","D15 negative after reopen")
        app.undo(); check(app.project == source,"D15 two linked halves are one undo")
        await app.sendChat("多区上色 线稿 linked 0 120,77,#FBAA32 42,77,#1769CD")
        check(app.pendingStudioReview == nil && app.project == source,"D15 two seeds on the same curved side reject together")
        // Exercise the actual Agent Stage, including paginated tool discovery
        // and its inspection of the staged local fill, without a network call.
        var stage = AnimationAgent.Stage(project:source,goal:prompt,at:0)
        let address:[String:Any] = ["target":"线稿","page":1,"x":120,"y":77,"time":0]
        let observation = stage.read(try StudioToolCall(id:"before",name:"inspect_bucket",arguments:address))
        check(observation["has_linked_fill"] as? Bool == false,"D15 Agent inspected source")
        var page = 1
        while !stage.discovered.contains("vector_bucket") && page <= 8 {
            let request = try StudioToolCall(id:"contract-\(page)",name:"describe_tool",arguments:["id":"vector_bucket","page":page])
            guard stage.read(request)["ok"] as? Bool == true else { check(false,"D15 Agent missing tool"); return }
            page += 1
        }
        let call = try StudioToolCall(id:"create",name:"apply_edit",arguments:["action_json":action])
        guard let plan = stage.prepare(call) else { check(false,"D15 Agent requested edit refused"); return }
        let prepared = PreparedPlan.baked(plan, project: stage.draft, at: 0)
        let accepted = AnimationAgent.Stage.receiving(&stage,prepared:prepared,requested:plan)
        check(accepted["ok"] as? Bool == true && !stage.checkedAfterEdit && stage.draft == direct,"D15 Agent staged exact edit")
        let inspect = stage.read(try StudioToolCall(id:"after",name:"inspect_bucket",arguments:address))
        let slots = inspect["slots"] as? [[String:Any]]
        let sample = inspect["seed"] as? [String:Any]
        check(inspect["has_linked_fill"] as? Bool == true && slots?.first?["active"] as? Bool == true &&
              slots?.first?["role"] as? String == "positive" && sample?["color"] as? String == "#FBAA32",
              "D15 Agent reads exact seed and live side")
        let finish = try StudioToolCall(id:"finish",name:"finish_task",arguments:["outcome":"complete","note":"核对联动色块"])
        check(stage.read(finish)["ok"] as? Bool == true && stage.sealed()?.editedProject == direct,"D15 Agent sealed draft")
        if failures.count == bad { print("PASS D15 curved divider Chat + Agent: \(total-before) checks; local, exact JSON, batch, Agent Stage, inspect_bucket") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func bucketRing440() async throws {
        let start = total, bad = failures.count
        let a = Vec2(20,20),b = Vec2(120,20),c = Vec2(120,100),d = Vec2(20,100)
        func ink(_ path:[PathCommand],_ from:Int,_ to:Int) -> VectorShape {
            var s = VectorShape(fillHex:"#00000000",strokeHex:"#224456",strokeWidth:2,commands:path)
            s.pointJunctions = [0:from,path.count-1:to]; return s
        }
        // Intentionally out of traversal order. The cubic has to reverse
        // its handle ordering, but only in the display copy.
        let art = VectorArt(shapes:[ink([.move(c),.line(b)],3,2),
                                    ink([.move(a),.cubic(c1:Vec2(50,4),c2:Vec2(90,4),to:b)],1,2),
                                    ink([.move(d),.line(a)],4,1),
                                    ink([.move(c),.quad(control:Vec2(72,120),to:d)],3,4)])
        var layer = Layer(name:"四笔线稿",kind:.vector,art:art,bounds:art.bounds)
        try layer.keyVectorArt(art,at:0,easing:.easeInOut)
        try layer.keyVectorArt(art.transformed(by:.translation(Vec2(8,0))),at:0.5,easing:.linear)
        var folded = art.transformed(by:.translation(Vec2(8,0)))
        folded.shapes[1].commands[1] = .cubic(c1:Vec2(58,38),c2:Vec2(98,38),to:b+Vec2(8,0))
        try layer.keyVectorArt(folded,at:1,easing:.linear)
        try layer.keyVectorArt(art,at:1.5,easing:.linear)
        layer.pointAnimation!.keys[1].hold = true; layer.pointAnimation!.keys[2].hold = true
        var p = Project(name:"显式四笔闭环"); p.canvasWidth = 160; p.canvasHeight = 132
        p.transparentBackground = true; p.duration = 2; p.layers = [layer]
        try ProjectFile.validate(p)
        let goal = "闭环原线填色 四笔线稿 70,60 #D95224"
        if let evidence = ProcessInfo.processInfo.environment["ANIMUSE_BUCKET_RING_EVIDENCE"] {
            try FileManager.default.createDirectory(atPath:evidence,withIntermediateDirectories:true)
        }
        var native = p
        try VectorBucket.apply(layerID:layer.id,seed:Vec2(70,60),gap:0,color:"#D95224",mode:.ring,in:&native)
        let authored = native.layer(layer.id)!.art!
        check(authored.hasBucketLoop && authored.shapes.first?.commands.isEmpty == true &&
              PointEditing.points(in:authored).count == PointEditing.points(in:art).count &&
              authored.shapes.dropFirst().map(\.commands) == art.shapes.map(\.commands) &&
              authored.shapes.dropFirst().map(\.pointJunctions) == art.shapes.map(\.pointJunctions) &&
              native.layer(layer.id)!.pointAnimation!.keys == layer.pointAnimation!.keys,
              "native fill slot has zero authored commands/anchors; all source paths, junction IDs and key data unchanged")
        let reopened = try ProjectFile.decode(JSONEncoder().encode(native))
        check(reopened == native,"round-trip ring metadata")
        let app = AppModel(); app.project = p
        await app.sendChat(goal)
        guard let review = app.pendingStudioReview else { check(false,"ring Chat did not open native review");return }
        check(review.proposed == native && app.project == p,"literal matches native preview")
        app.finishStudioReview(review,apply:true)
        check(app.project == native && app.history.canUndo,"reviewed closed loop")
        app.undo()
        check(app.project == p && !app.history.canUndo,"only fill undone")
        for mode in 0..<4 {
            var invalid = p
            if mode == 0 { invalid.layers[0].art!.shapes[0].pointJunctions = nil }
            if mode == 1 { invalid.layers[0].art!.shapes[0].pointJunctions![0] = 2 }
            if mode == 2 { invalid.layers[0].art!.shapes[0].pointJunctions![0] = 4 }
            let before = invalid
            do {
                try VectorBucket.apply(layerID:layer.id,seed:mode == 3 ? Vec2(147,115):Vec2(70,60),gap:0,
                                       color:"#D95224",mode:.ring,in:&invalid)
                check(false,"open/branched/retargeted/outside face accepted")
            } catch { check(invalid == before,"invalid request refuses atomically") }
        }
        for f in 0..<48 {
            let t = Double(f)/24
            let sample = try reopened.layer(layer.id)!.vectorArt(at:t)!.resolvingBucketRegions()
            let active = !(24..<36).contains(f)
            check(sample.shapes[0].commands.isEmpty != active &&
                  sample.shapes.dropFirst().map(\.commands) == layer.vectorArt(at:t)!.shapes.map(\.commands),
                  "physical source motion, fail-closed nonconvex frame and resumption")
            if active {
                let p = try VectorBucket.sample(layerID:layer.id,seed:Vec2(70,60),time:t,in:reopened)
                check(p.index == 0 && p.color == "#D95224","native solid hit follows moving loop")
            }
            if let out = ProcessInfo.processInfo.environment["ANIMUSE_BUCKET_RING_EVIDENCE"] {
                let svg = try StandaloneSVG.encode(reopened,time:t,projectedRasters:[:])
                try svg.write(to:URL(fileURLWithPath:out).appendingPathComponent("F"+String(f)+".svg"))
            }
        }
        var stage = AnimationAgent.Stage(project:p,goal:goal,at:0)
        let exact:[String:Any] = ["target":"四笔线稿","x":70,"y":60,"page":1,"time":0]
        var wrong = exact; wrong["x"] = 71
        func call(_ id:String,_ name:String,_ args:[String:Any]) throws -> StudioToolCall {
            try StudioToolCall(id:id,name:name,arguments:args)
        }
        let raw = ##"{"preset":"vector_bucket","target":"四笔线稿","x":70,"y":60,"shape":"ring","value":0,"color":"#D95224"}"##
        let apply = try call("apply","apply_edit",["action_json":raw])
        let finish = try call("finish","finish_task",["outcome":"complete","note":"核对闭环"])
        _ = stage.read(try call("wrong1","inspect_bucket",wrong))
        for page in 1...8 where !stage.discovered.contains("vector_bucket") {
            _ = stage.read(try call("contract"+String(page),"describe_tool",["id":"vector_bucket","page":page]))
        }
        check(stage.prepare(apply) == nil && stage.draft == p,"Agent wrong pre-seed cannot authorize ring")
        _ = stage.read(try call("before","inspect_bucket",exact))
        guard let action = stage.prepare(apply) else { check(false,"Agent ring draft rejected");return }
        let tx = PreparedPlan.baked(action, project: stage.draft, at: 0)
        check(AnimationAgent.Stage.receiving(&stage,prepared:tx,requested:action)["ok"] as? Bool == true && stage.draft == native,"native staged no-anchor ring")
        _ = stage.read(try call("wrong2","inspect_bucket",wrong))
        check(stage.read(finish)["ok"] as? Bool == false,"different post-seed cannot verify ring")
        let observed = stage.read(try call("after","inspect_bucket",exact))
        check(observed["ring_verified"] as? Bool == true &&
              stage.read(finish)["ok"] as? Bool == true && stage.sealed()?.editedProject == native,
              "exact reviewed Agent verifies unchanged authored anchors and actual painted seed")
        if failures.count == bad { print("PASS welded bucket "+String(total-start)+" checks; 48 native frames, authored cubic/quad, true pose visibility, review and undo") }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func bucketMulti441() async throws {
        let begin = total, failuresBefore = failures.count
        func closed(_ p:[Vec2],id:Int,cubic:Bool = false) -> [VectorShape] {
            (0..<4).map { i in
                let a = p[i], b = p[(i+1)%4]
                let cmd:PathCommand = cubic && i == 0 ?
                    .cubic(c1:a.lerp(b,0.30)-Vec2(0,14),c2:a.lerp(b,0.70)-Vec2(0,14),to:b) : .line(b)
                var s = VectorShape(fillHex:"#00000000",strokeHex:"#244258",strokeWidth:2,commands:[.move(a),cmd])
                s.pointJunctions = [0:id+i,1:id+(i+1)%4]; return s
            }
        }
        let lp = [Vec2(20,22),Vec2(76,22),Vec2(76,101),Vec2(20,101)]
        let rp = [Vec2(112,27),Vec2(184,27),Vec2(184,103),Vec2(112,103)]
        let left = closed(lp,id:21), right = closed(rp,id:41,cubic:true)
        func art(_ dxL:Double,_ dxR:Double,fold:Bool = false) -> VectorArt {
            let l = VectorArt(shapes:left).transformed(by:.translation(Vec2(dxL,0))).shapes
            var r = VectorArt(shapes:right).transformed(by:.translation(Vec2(dxR,0))).shapes
            if fold { r[0].commands[1] = .cubic(c1:Vec2(132+dxR,44),c2:Vec2(164+dxR,44),to:rp[1]+Vec2(dxR,0)) }
            return VectorArt(shapes:zip(l,r).flatMap { [$0.0,$0.1] })
        }
        let baseArt = art(0,0)
        var layer = Layer(name:"双环线稿",kind:.vector,art:baseArt,bounds:baseArt.bounds)
        try layer.keyVectorArt(baseArt,at:0,easing:.linear)
        try layer.keyVectorArt(art(-6,16),at:0.5,easing:.linear)
        try layer.keyVectorArt(art(94,83),at:1,easing:.linear)
        try layer.keyVectorArt(art(94,83,fold:true),at:1.5,easing:.linear)
        try layer.keyVectorArt(art(35,42),at:2,easing:.linear)
        layer.pointAnimation!.keys[2].hold = true; layer.pointAnimation!.keys[3].hold = true
        var base = Project(name:"两个由不同焊点串联的区域")
        base.canvasWidth = 300; base.canvasHeight = 136; base.fps = 24; base.duration = 2.5
        base.transparentBackground = true; base.layers = [layer]
        try ProjectFile.validate(base)
        let seed = Vec2(148,60), leftSeed = Vec2(48,60)
        let leftIDs = Set([0,2,4,6]), rightIDs = Set([1,3,5,7])
        check(try VectorBucket.ringSelection(in:baseArt,seed:seed) == rightIDs &&
              VectorBucket.ringSelection(in:baseArt,seed:leftSeed) == leftIDs,
              "two clickable disjoint cycles, interleaved shape order")
        let diagonal = [Vec2(35,35),Vec2(87,87),Vec2(76,98),Vec2(24,46)]
        let separated = VectorArt(shapes:closed(diagonal,id:1)+closed(diagonal.map { $0+Vec2(14,-14) },id:6))
        check(try VectorBucket.ringSelection(in:separated,seed:Vec2(55,66)) == Set([0,1,2,3]),
              "strict separating axis succeeds with overlapping AABBs")
        for (label,other) in [("overlap",art(0,-41)),("edge touch",art(0,-36)),
                             ("nested",VectorArt(shapes:left+VectorArt(shapes:right)
                                .transformed(by:.translation(Vec2(4,25)) * .scale(0.30,0.30)).shapes))] {
            var invalid = base
            invalid.layers[0].pointAnimation = nil; invalid.layers[0].art = other
            let old = invalid
            do {
                try VectorBucket.apply(layerID:layer.id,seed:leftSeed,gap:0,color:"#A632CE",mode:.ring,in:&invalid)
                check(false,"ambiguous geometry committed "+label)
            } catch { check(invalid == old,"ambiguous geometry fails atomically "+label) }
        }
        var native = base
        try VectorBucket.apply(layerID:layer.id,seed:seed,gap:0,color:"#A632CE",mode:.ring,in:&native)
        let stored = native.layers[0].art!
        let marked = Set(stored.shapes.dropFirst().enumerated().compactMap { i,s in s.bucketRole == .rim ? i : nil })
        check(marked == rightIDs && stored.shapes[0].commands.isEmpty &&
              stored.shapes.dropFirst().map(\.commands) == baseArt.shapes.map(\.commands) &&
              stored.shapes.dropFirst().map(\.pointJunctions) == baseArt.shapes.map(\.pointJunctions) &&
              native.layers[0].pointAnimation?.keys == layer.pointAnimation?.keys,
              "only clicked component tagged; zero added authoring commands and every source key unchanged")
        let reopened = try ProjectFile.decode(JSONEncoder().encode(native))
        check(reopened == native,"multi-loop roles round-trip in the existing format")
        let goal = "闭环原线填色 双环线稿 148,60 #A632CE"
        let vm = AppModel(); vm.project = base
        await vm.sendChat(goal)
        guard let review = vm.pendingStudioReview else { check(false,"multi-loop literal preview missing");return }
        check(review.proposed == native && vm.project == base,"local exact preview not prematurely applied")
        vm.finishStudioReview(review,apply:true)
        check(vm.project == reopened,"reviewed paint updated native canvas")
        vm.undo()
        check(vm.project == base && !vm.history.canUndo,"multiloop undo")
        var leftSample = base
        try VectorBucket.apply(layerID:layer.id,seed:leftSeed,gap:0,color:"#009D7C",mode:.ring,in:&leftSample)
        if let out = ProcessInfo.processInfo.environment["ANIMUSE_BUCKET_MULTI_EVIDENCE"] {
            try FileManager.default.createDirectory(atPath:out,withIntermediateDirectories:true)
            try StandaloneSVG.encode(leftSample,time:0).write(to:URL(fileURLWithPath:out).appendingPathComponent("L.svg"))
        }
        for f in 0..<60 {
            let t = Double(f)/24
            let hitDX = f < 12 ? Double(f)*16/12 : f < 24 ? 16+Double(f-12)*67/12 : f < 48 ? 83 : 42
            let leftDX = f < 12 ? -Double(f)*6/12 : f < 24 ? -6+Double(f-12)*100/12 : f < 48 ? 94 : 35
            let after = try reopened.layers[0].vectorArt(at:t)!.resolvingBucketRegions()
            let active = !(36..<48).contains(f)
            check(after.shapes[0].commands.isEmpty != active &&
                  after.shapes.dropFirst().map(\.commands) == layer.vectorArt(at:t)!.shapes.map(\.commands),
                  "display geometry honors original identities and failed pose")
            let chosen = try? VectorBucket.sample(layerID:layer.id,seed:seed+Vec2(hitDX,0),time:t,in:reopened)
            let ignored = try? VectorBucket.sample(layerID:layer.id,seed:leftSeed+Vec2(leftDX,0),time:t,in:reopened)
            check(chosen?.color == (active ? "#A632CE" : nil) && ignored == nil,
                  "unselected loop never fills even after arriving beneath the original tap")
            if let out = ProcessInfo.processInfo.environment["ANIMUSE_BUCKET_MULTI_EVIDENCE"] {
                try StandaloneSVG.encode(reopened,time:t)
                    .write(to:URL(fileURLWithPath:out).appendingPathComponent("F"+String(f)+".svg"))
            }
        }
        let exact:[String:Any] = ["target":"双环线稿","x":148,"y":60,"time":0,"page":1]
        var wrong = exact; wrong["x"] = 48
        var stage = AnimationAgent.Stage(project:base,goal:goal,at:0)
        func call(_ name:String,_ args:[String:Any]) throws -> StudioToolCall {
            try StudioToolCall(id:UUID().uuidString,name:name,arguments:args)
        }
        let before = stage.read(try call("inspect_bucket",exact))
        check(before["ring_component"] as? [Int] == rightIDs.sorted(),"Agent preflight resolves actual selected loop")
        for page in 1...8 where !stage.discovered.contains("vector_bucket") {
            _ = stage.read(try call("describe_tool",["id":"vector_bucket","page":page]))
        }
        let action = ##"{"preset":"vector_bucket","target":"双环线稿","shape":"ring","x":148,"y":60,"value":0,"color":"#A632CE"}"##
        guard let accepted = stage.prepare(try call("apply_edit",["action_json":action]))
        else { check(false,"Agent rejected clicked component");return }
        _ = AnimationAgent.Stage.receiving(&stage,prepared:PreparedPlan.baked(accepted, project: stage.draft, at: 0),requested:accepted)
        _ = stage.read(try call("inspect_bucket",wrong))
        let finish = try call("finish_task",["outcome":"complete","note":"已校验环与种子"])
        check(stage.read(finish)["ok"] as? Bool == false,"same-layer different loop does not verify")
        let verified = stage.read(try call("inspect_bucket",exact))
        check(verified["ring_component"] as? [Int] == rightIDs.sorted() && verified["ring_verified"] as? Bool == true &&
              stage.read(finish)["ok"] as? Bool == true && stage.sealed()?.editedProject == native,
              "Agent verified exact persistent original component membership")
        if failures.count == failuresBefore {
            print("PASS disjoint bucket "+String(total-begin)+" checks, 60 moved frames, 2 independently chosen faces")
        }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    /// The moving chain has two unlabelled endpoints and three existing
    /// junctions. The first, second and last line are stored out of order.
    @MainActor static func bucketSeam() async throws {
        let start = total, bad = failures.count
        let seed = Vec2(70,60), color = "#F34C19", name = "开口线稿"
        func stroke(_ path:[PathCommand],_ ids:[Int:Int]? = nil) -> VectorShape {
            var shape = VectorShape(fillHex:"#00000000",strokeHex:"#224456",strokeWidth:2,commands:path)
            shape.pointJunctions = ids
            return shape
        }
        func chain(_ gap:Double,_ dx:Double = 0,folded:Bool = false) -> VectorArt {
            let a = Vec2(20,20), b = Vec2(120,20), c = Vec2(120,100), d = Vec2(20,100)
            let height = folded ? 38.0 : 4.0
            let pieces = [
                stroke([.move(c),.line(b)],[0:3,1:2]),
                stroke([.move(b),.cubic(c1:Vec2(90,height),c2:Vec2(50,height),to:a)],[0:2]),
                stroke([.move(Vec2(20,20+gap)),.line(d)],[1:4]),
                stroke([.move(c),.quad(control:Vec2(70,116),to:d)],[0:3,1:4])
            ]
            return VectorArt(shapes:pieces).transformed(by:.translation(Vec2(dx,0)))
        }
        let art = chain(1)
        var layer = Layer(name:name,kind:.vector,art:art,bounds:art.bounds)
        try layer.keyVectorArt(art,at:0,easing:.linear)
        try layer.keyVectorArt(chain(2,16),at:0.5,easing:.linear)
        try layer.keyVectorArt(chain(3,24),at:1,easing:.linear)
        try layer.keyVectorArt(chain(1,24,folded:true),at:1.5,easing:.linear)
        try layer.keyVectorArt(chain(0,8),at:2,easing:.linear)
        for i in 1...3 { layer.pointAnimation!.keys[i].hold = true }
        var project = Project(name:"微缝动态填色")
        project.transparentBackground = true; project.canvasWidth = 180; project.canvasHeight = 136
        project.duration = 2.5; project.fps = 24; project.layers = [layer]
        try ProjectFile.validate(project)
        var native = project
        try VectorBucket.apply(layerID:layer.id,seed:seed,gap:0,color:color,mode:.seam,in:&native)
        let saved = try ProjectFile.decode(JSONEncoder().encode(native))
        let stored = saved.layers[0].art!
        let sources = stored.shapes.dropFirst().map { shape -> VectorShape in
            var s = shape; s.bucketRole = nil; return s
        }
        check(native == saved && stored.hasBucketSeam && !stored.hasBucketLoop &&
              stored.shapes.first?.commands.isEmpty == true && sources == art.shapes &&
              saved.layers[0].pointAnimation?.keys == layer.pointAnimation?.keys,
              "seam archive: original cubic, handles, junctions and all point keys unchanged")
        check(PointEditing.points(in:stored).count == PointEditing.points(in:art).count,
              "no new authored point or handle")
        let html = HTMExport.encode(project:saved,audio:nil,options:.init(fps:24,everySourceFrame:true))
        var question = ActionSpec()
        question.preset = "inspect_stage"; question.shape = "bucket"
        question.target = name; question.x = seed.x; question.y = seed.y
        for frame in 0..<60 {
            let time = Double(frame)/24, active = !(24..<48).contains(frame)
            let before = layer.vectorArt(at:time)!
            let sample = try saved.layers[0].vectorArt(at:time)!.resolvingBucketRegions()
            let fill = sample.shapes[0].commands
            let draw = RenderInputs.pointFrame(layer:saved.layers[0],pose:Pose(project:saved,time:time))
            check(draw?.art?.shapes.first?.commands == fill && fill.isEmpty != active &&
                  sample.shapes.dropFirst().map(\.commands) == before.shapes.map(\.commands),
                  "seam follows posed originals, hides over-limit/inverted poses and resumes F\(frame)")
            if active {
                guard case .cubic(let h,let k,let a) = before.shapes[1].commands[1],
                      let b = before.shapes[1].commands[0].endPoint,
                      let c = before.shapes[0].commands[0].endPoint,
                      let e = before.shapes[2].commands[0].endPoint else { throw VectorBucket.Problem.seam }
                let expected:[PathCommand] = [.move(a),.cubic(c1:k,c2:h,to:b),.line(c),
                                              before.shapes[3].commands[1],.line(e),.close]
                check(fill == expected,"preserve reversed cubic and unflattened quadratic; implicit closing chord F\(frame)")
            }
            let hit = try? VectorBucket.sample(layerID:layer.id,seed:seed,time:time,in:saved)
            let local = StudioDynamicsReadback.answer(question,in:saved,at:time)
            check(hit?.color == (active ? color : nil) && local?.contains(active ? "轮廓有效" : "色块暂隐") == true,
                  "sample and local inspection distinguish dormant paint F\(frame)")
            let svg = String(decoding:try StandaloneSVG.encode(saved,time:time),as:UTF8.self)
            let d = HTMExport.pointPath(fill)
            let row = "[" + sample.shapes.map { "\"" + HTMExport.pointPath($0.commands) + "\"" }.joined(separator:",") + "]"
            check(svg.contains("q0\" d=\""+d+"\"") && html.contains(row),
                  "SVG and HTML retain active and empty display slots, not stored empty paint F\(frame)")
        }
        check(MohoPreflight.inspect(saved).findings.contains { $0.code == "liveBucket" && $0.level == .limit },
              "seam cannot silently vanish on Moho export")
        #if ANIMUSE_POINT_RIG_BRIDGE
        do { _ = try MohoExchange.encode(saved); check(false,"reject unsupported seam exchange") }
        catch MohoPreflight.LiveBucketError.unsupported { check(true,"seam blocked before clean exchange") }
        do { _ = try MohoOverlay.preview(saved,original:URL(fileURLWithPath:"/unused")); check(false,"reject seam overlay") }
        catch MohoPreflight.LiveBucketError.unsupported { check(true,"seam blocked before opening original") }
        #endif

        func staticScene(_ art:VectorArt) -> Project {
            var p = project
            p.layers[0].pointAnimation = nil; p.layers[0].art = art; p.layers[0].bounds = art.bounds
            return p
        }
        func refuse(_ source:VectorArt,_ label:String,mode:VectorBucket.Mode = .seam,
                    gap:Double = 0,at point:Vec2 = Vec2(70,60)) {
            var p = staticScene(source)
            let original = p
            do {
                try VectorBucket.apply(layerID:layer.id,seed:point,gap:gap,color:color,mode:mode,in:&p)
                check(false,"unexpected seam: "+label)
            } catch { check(p == original,"atomic refusal: "+label) }
        }
        let single = VectorArt(shapes:[stroke([.move(Vec2(20,20)),.line(Vec2(120,20)),.line(Vec2(120,100)),
                                               .line(Vec2(20,100)),.line(Vec2(20,22))])])
        var plain = staticScene(single)
        try VectorBucket.apply(layerID:layer.id,seed:seed,gap:0,color:color,mode:.seam,in:&plain)
        try VectorBucket.apply(layerID:layer.id,seed:seed,gap:0,color:"#558833",mode:.recolor,in:&plain)
        check(plain.layers[0].art?.hasBucketSeam == true,"recolor preserves live seam")
        try VectorBucket.apply(layerID:layer.id,seed:seed,gap:0,color:"",mode:.bake,in:&plain)
        check(plain.layers[0].art?.hasBucketRegions == false &&
              plain.layers[0].art?.shapes.first?.commands == single.shapes[0].commands + [.close] &&
              plain.layers[0].art?.shapes.last == single.shapes[0],"explicit static bake alone adds an independent contour")
        let notch = [Vec2(20,20),Vec2(60,20),Vec2(60,72),Vec2(80,72),Vec2(80,20),
                     Vec2(120,20),Vec2(120,100),Vec2(20,100),Vec2(20,21)]
        let concave = VectorArt(shapes:[stroke(PathBuilder.polygonPath(notch,closed:false))])
        var inset = staticScene(concave)
        try VectorBucket.apply(layerID:layer.id,seed:Vec2(40,60),gap:0,color:color,mode:.seam,in:&inset)
        let cavity = try? VectorBucket.sample(layerID:layer.id,seed:seed,time:0,in:inset)
        check(cavity == nil && inset.layers[0].art?.hasBucketSeam == true,"concave straight seam leaves the notch clear")
        refuse(concave,"seed in exterior notch")
        let crossing = [Vec2(20,20),Vec2(120,20),Vec2(120,100),Vec2(20,100),Vec2(20,22),
                        Vec2(21,21),Vec2(19,21),Vec2(19,22),Vec2(20,21.5)]
        refuse(VectorArt(shapes:[stroke(PathBuilder.polygonPath(crossing,closed:false))]),
               "temporary closing chord alone would cross another edge")
        refuse(chain(2.00001),"strictly above 2 local pixels")
        refuse(art,"closed cycle does not infer a seam",mode:.ring)
        refuse(art,"no slider overrides explicit mode",gap:1)
        refuse(art,"stroke or seam hit",at:Vec2(20,20.5))
        refuse(art,"outside",at:Vec2(140,60))
        var problem = art
        problem.shapes[2].pointJunctions = nil; problem.shapes[3].pointJunctions = [0:3]
        refuse(problem,"second gap, even if coincident")
        problem = art
        problem.shapes.append(stroke([.move(Vec2(120,20)),.line(Vec2(145,15))],[0:2]))
        refuse(problem,"three-way junction")
        problem = art
        problem.shapes += [stroke([.move(Vec2(130,60)),.line(Vec2(160,80))],[0:5,1:6]),
                           stroke([.move(Vec2(160,80)),.line(Vec2(130,60))],[0:6,1:5])]
        refuse(problem,"detached closed component")
        problem = single
        problem.shapes[0].commands[1] = .line(Vec2(120,100))
        problem.shapes[0].commands[2] = .line(Vec2(120,20))
        refuse(problem,"bow-tie crossing")
        problem = single
        problem.shapes[0].commands[4] = .line(Vec2(20,19))
        refuse(problem,"reversal at seam cannot be merged")
        var corrupt = stored
        corrupt.shapes[0].commands = [.move(seed)]
        do { _ = try JSONEncoder().encode(corrupt); check(false,"nonempty stored seam") }
        catch { check(true,"invalid seam refuses persistence") }

        let goal = "微缝原线填色 开口线稿 70,60 #F34C19"
        let action = ##"{"preset":"vector_bucket","target":"开口线稿","shape":"seam","x":70,"y":60,"value":0,"color":"#F34C19"}"##
        let wire = "{\"request\":\""+goal+"\",\"actions\":["+action+"]}"
        let plan = try PlanParser.parse(wire)
        let local = try await builtin(goal,project)
        check(local.actions == plan.actions && StudioActions.checkedModelPlan(plan,prompt:goal).actions == plan.actions,
              "seam command, required JSON and explicit model policy agree")
        for wrong in ["闭环原线填色 开口线稿 70,60 #F34C19","原线填色 开口线稿 70,60 补缝 2 #F34C19",
                      "微缝原线填色 开口线稿 71,60 #F34C19","微缝原线填色 开口线稿 70,60 #F34C18",
                      "不要"+goal,goal+"；固定填色 开口线稿 70,60"] {
            check(StudioActions.checkedModelPlan(plan,prompt:wrong).actions.isEmpty,"no invented seam action: "+wrong)
        }
        for input in [goal,"工具调用 "+wire] {
            let app = AppModel(); app.project = project
            await app.sendChat(input)
            guard let review = app.pendingStudioReview else { check(false,"missing seam review"); continue }
            check(review.proposed == native && app.project == project,"seam preview changes only a draft")
            app.finishStudioReview(review,apply:false)
            check(app.project == project && !app.history.canUndo,"cancel seam")
            await app.sendChat(input)
            guard let again = app.pendingStudioReview else { check(false,"missing second seam review"); continue }
            app.finishStudioReview(again,apply:true)
            check(app.project == native && app.history.undoStack.count == 1,"reviewed seam edits once")
            app.undo()
            check(app.project == project && !app.history.canUndo,"single seam undo")
        }
        try await seamAgentChecks(original:project,expected:native,goal:goal,action:action)
        if failures.count == bad { print("PASS seam bucket: \(total-start) checks including 60 posed frames") }
    }
}
#endif
