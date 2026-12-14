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
        let tx = PreparedPlan(plan,project:p,at:0.5)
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
            let tx = PreparedPlan(plan,project:p,at:0)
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
            let tx = PreparedPlan(plan,project:p,at:0)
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
        if bad == failures.count { print("PASS D15 AI: \(total-before) checks via sendChat, exact tool JSON, confirmation, movement, reopened color, freeze and undo") }
    }
}
#endif
