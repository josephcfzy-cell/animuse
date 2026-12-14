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
