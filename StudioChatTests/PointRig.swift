import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    static var pointRigWire:String { #"""
    {"actions":[
        {"preset":"flexi_set","target":"纸翼 1","switchTo":"主骨,衬骨"},
        {"preset":"point_bind","target":"纸翼 1","shape":"pin","from":0,"text":"1,2","switchTo":"翼尖"},
        {"preset":"point_bind","target":"纸翼 1","shape":"free","from":0,"text":"3"},
        {"preset":"flexi_set","target":"纸翼 1","switchTo":"衬骨"},
        {"preset":"point_bind","target":"纸翼 1","shape":"flexi","from":0,"text":"2"}
    ]}
    """# }

    static func pointRig13(session:URLSession) async throws -> Set<String> {
        let command = "柔性骨组 纸翼 1 仅用 主骨,衬骨；逐点绑定 纸翼 1 形状0 节点1,2 到 翼尖；逐点释放 纸翼 1 形状0 节点3；柔性骨组 纸翼 1 仅用 衬骨；逐点柔性 纸翼 1 形状0 节点2"
        var p = Project(name:"折纸")
        p.fps = 24; p.duration = 1; p.canvasWidth = 480; p.canvasHeight = 270
        var main = Bone(name:"主骨"), tip = Bone(name:"翼尖"), back = Bone(name:"衬骨")
        main.anim.x.setKey(time:0,value:100,easing:.linear)
        back.anim.y.setKey(time:0,value:-20,easing:.linear)
        tip.anim.x.setKey(time:0,value:30,easing:.linear)
        main.anim.x.setKey(time:23.0/24,value:0,easing:.linear)
        tip.anim.x.setKey(time:23.0/24,value:0,easing:.linear)
        back.anim.y.setKey(time:23.0/24,value:0,easing:.linear)
        p.transparentBackground = false; p.backgroundHex = "#092438"
        p.bones = [main,tip,back]
        let shape = VectorShape(fillHex:"#40ACA0",commands:[
            .move(Vec2(60,30)), .cubic(c1:Vec2(70,30),c2:Vec2(90,30),to:Vec2(110,30)),
            .line(Vec2(110,90)), .line(Vec2(60,90)), .close])
        let art = VectorArt(shapes:[shape])
        let layer = Layer(name:"纸翼 1",kind:.vector,art:art,bounds:art.bounds)
        p.layers = [layer]
        try ProjectFile.validate(p)
        let expected = try PlanParser.parse(pointRigWire)
        let local = try await builtin(command,p)
        check(local.actions == expected.actions,"point_rig local exact anchors and subset: "+local.reply)
        var proven = Set<String>()
        for wire in [CloudProvider.openAI,.anthropic] {
            let model = CloudPlanner(baseURL:"https://example.invalid/point-rig13/v1",apiKey:"fixture",model:"test",provider:wire,session:session)
            let cloud = try await model.plan(prompt:command,context:PlannerContext(project:p))
            let label = "\(wire) point_rig"
            check(cloud.actions == expected.actions,label+" checked model branch: "+cloud.reply)
            let stage = await PreparedPlan.prepareForEditor(cloud,project:p,at:0)
            check(stage.effects.isEmpty && StudioReview.required(cloud,explicit:false),label+" needs review")
            let epoch = UUID()
            var history = History()
            guard let review = StudioReview(stage,original:p,epoch:epoch,revision:40,request:command,at:0,inChat:true,wasPlaying:false) else {
                check(false,label+" preview missing: \(stage.report.items.map(\.status))"); continue
            }
            check(review.accept(current:p,time:0,epoch:epoch,revision:41,history:&history) == nil,label+" stale review")
            guard let result = review.accept(current:p,time:0,epoch:epoch,revision:40,history:&history),
                  let receipt = StudioReceipt(review,result:result,revision:41) else {
                check(false,label+" accept"); continue
            }
            let q = try ProjectFile.decode(JSONEncoder().encode(result))
            check(q == result && q.duration == p.duration && q.bones == p.bones && q.fps == p.fps,label+" duration, rig and save/reload")
            check(history.undo(current:q,time:0)?.0 == p && history.redo(current:p,time:0)?.0 == q,label+" one undo/redo")
            let revised = q.layers[0]
            check(revised.boundBoneIDs == [back.id,tip.id] && revised.flexibleBoneCount == 1 &&
                  revised.art?.shapes[0].pointRig == [-2,1,-2,-1,-2],label+" trim detached bone, preserve pin")
            check(StudioDiscovery.vectorHint(revised).contains("pointRig=[-2,1,-2,-1,-2]"),label+" inspection")
            let sample = VectorPointPose(layer:revised,pose:Pose(project:q,time:0))?.posed.shapes.first
            let points = sample?.commands.compactMap(\.endPoint) ?? []
            check(points == [Vec2(60,10),Vec2(140,30),Vec2(110,70),Vec2(60,90)],label+" four point pose")
            if case .cubic(let out,let incoming,_)? = sample?.commands[1] {
                check(out == Vec2(70,10) && incoming == Vec2(120,30),label+" split handles")
            } else { check(false,label+" curve lost") }
            proven.formUnion(receipt.tools)
        }
        var spoof = expected
        spoof.actions[1].switchTo = "主骨"
        check(StudioActions.checkedModelPlan(spoof,prompt:command).actions.isEmpty,"point_rig refuses different bone")
        check(StudioActions.checkedModelPlan(expected,prompt:"不要逐点绑定 纸翼 1 形状0 节点1,2 到 翼尖").actions.isEmpty,"point_rig negated")
        check(StudioActions.checkedModelPlan(expected,prompt:"播放").actions.isEmpty,"point_rig unrelated")
        for bad in ["逐点绑定 纸翼 1 形状0 节点1,1 到 翼尖","逐点绑定 纸翼 1 形状0 节点0 到 ../翼尖","柔性骨组 纸翼 1 仅用 主骨,主骨"] {
            let result = try await builtin(bad,p)
            check(result.actions.isEmpty,"point_rig malformed: "+bad)
        }
        for k in ["4","5","16383"] {
            var bad = expected.actions[1], copy = p
            bad.text = k
            _ = StudioPointRig.point.apply(bad,at:0,in:&copy)
            check(copy == p,"point_rig invalid command "+k)
        }
        try await pointRigController(p, command:command, expected:expected)
        #if ANIMUSE_POINT_RIG_BRIDGE
        try await pointRigNativeBridge()
        #endif
        let brief = StudioDeviceBrief.make(prompt:command,context:PlannerContext(project:p))?.instructions ?? ""
        check(brief.contains("point_bind:") && brief.contains("flexi_set:"),"on-device targeted binding contracts")
        return proven
    }

    /// The real sendChat / advanced generateAnimation methods (no key, no
    /// network), review -> accept -> receipt, native editor mutation and
    /// component-level controller history. Export the accepted project,
    /// never the expected fixture or a hand-authored rendering.
    @MainActor static func pointRigController(_ p: Project, command: String, expected: PlanSpec) async throws {
        let prior = failures.count
        let id = p.layers[0].id
        var accepted: Project?
        for inChat in [true,false] {
            let vm = AppModel()
            vm.project = p
            func send(_ s:String) async {
                if inChat { await vm.sendChat(s) } else { await vm.generateAnimation(s,inChat:false) }
            }
            let label = inChat ? "point rig chat" : "point rig advanced"
            await send(command)
            guard let cancelled = vm.pendingStudioReview else { check(false,label+" missing preview"); continue }
            vm.finishStudioReview(cancelled,apply:false)
            vm.finishStudioReview(cancelled,apply:true)
            check(vm.project == p && !vm.history.canUndo,label+" cancel and replay")
            await send(command)
            guard let old = vm.pendingStudioReview else { check(false,label+" stale preview"); continue }
            vm.revision += 1
            vm.finishStudioReview(old,apply:true)
            check(vm.project == p && !vm.history.canUndo,label+" reject stale")
            await send(command+"；逐点绑定 纸翼 1 形状0 节点4 到 主骨")
            check(vm.pendingStudioReview == nil && vm.project == p && !vm.history.canUndo,label+" refuse partial on close")
            await send(command)
            guard let review = vm.pendingStudioReview else { check(false,label+" real review"); continue }
            check(vm.project == p && !vm.history.canUndo && review.plan.actions == expected.actions,label+" preview read-only")
            vm.finishStudioReview(review,apply:true)
            let q = vm.project
            guard let receipt = vm.lastStudioReceipt else { check(false,label+" no committed receipt"); continue }
            check(receipt.matches(vm.documentEpoch,vm.revision) && Set(receipt.tools) == Set(["flexi_set","point_bind"]) &&
                    vm.history.undoStack.count == 1 && q == review.proposed,label+" revision receipt and single commit")
            check(q.layers[0].art?.shapes[0].pointRig == [-2,1,-2,-1,-2] && q.layers[0].boundBoneIDs == [q.bones[2].id,q.bones[1].id],label+" anchor slots")
            check(!vm.isPlaying && vm.exportRequests.isEmpty && vm.imported.isEmpty && vm.lookupCount == 0,label+" no incidental app effects")
            if let first = accepted { check(q == first,label+" same project as chat") }
            accepted = q
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            await send("检查逐点绑定 纸翼 1 形状0 从节点0")
            if let h = vm.pendingStudioHandoff, case let .inspection(text) = h.kind {
                check(text.contains("固定→翼尖") && text.contains("柔性骨组前 1 根") && text.contains("未绑定") &&
                      text.contains("0:衬骨,1:翼尖") && !text.contains("节点4 ") && vm.lookupCount == 0,label+" private live inspector")
                vm.finishStudioHandoff(h,confirm:false)
                if inChat { try performanceEvidence(text,"PointRig-readback.txt") }
            } else { check(false,label+" missing query") }
            vm.plannerKind = .builtin
            if inChat {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("PointRig-author.animuse-pack")
                try ProjectPack.save(q,audioURL:nil,to:url)
                let bytes = try Data(contentsOf:url)
                let reopened = try ProjectPack.load(bytes).0
                check(reopened == q,label+" pack reload")
                if let dir = performanceFolder { try bytes.write(to:dir.appendingPathComponent("PointRig-author.animuse-pack")) }
                try performanceEvidence(command,"PointRig-author.txt")
                try performanceEvidence(receipt.json,"PointRig.receipt.json")
                try performanceEvidence(review.summary.joined(separator:"\n"),"PointRig-review.txt")
                for (name,scene) in [("before",p),("accepted",q),("reopened",reopened)] {
                    let html = HTMExport.encode(project:scene,audio:nil,options:.init(fps:24))
                    check(!html.isEmpty,label+" HTML "+name)
                    try performanceEvidence(html,"PointRig-"+name+".html")
                }
                for f in 0..<24 {
                    let k = 1 - Double(f)/23
                    let art = VectorPointPose(layer:reopened.layers[0],pose:Pose(project:reopened,time:Double(f)/24))!.posed
                    let v = art.shapes[0].commands.compactMap(\.endPoint)
                    check(v.count == 4 && nearly(v[0].y,30-20*k) && nearly(v[1].x,110+30*k) &&
                          nearly(v[2].y,90-20*k) && v[3] == Vec2(60,90),label+" actual 4 anchors f\(f)")
                }
            }
            await send("撤销")
            check(vm.project == p && !vm.history.canUndo,label+" actual controller undo")
            check(vm.history.redo(current:p,time:0)?.0 == q,label+" redo")
        }

        let editor = AppModel()
        editor.project = p
        func commit(_ edit:PointRigEdit.Edit) throws {
            try editor.editPointRig(edit,layer:id,epoch:editor.documentEpoch,revision:editor.revision)
        }
        let main = p.bones[0].id, tip = p.bones[1].id, back = p.bones[2].id
        try commit(.palette([main,back]))
        try commit(.points(shape:0,anchors:[1,2],binding:.pin(tip)))
        try commit(.points(shape:0,anchors:[3],binding:.free))
        try commit(.palette([back]))
        try commit(.points(shape:0,anchors:[2],binding:.flexi))
        check(accepted == editor.project && editor.history.undoStack.count == 5,"inspector and chat identical")
        let revised = editor.project
        for (epoch,revision) in [(UUID(),editor.revision),(editor.documentEpoch,editor.revision - 1)] {
            do {
                try editor.editPointRig(.detach,layer:id,epoch:epoch,revision:revision)
                check(false,"manual detached stale")
            } catch { check(editor.project == revised,"no stale manual mutation") }
        }
        try commit(.detach)
        check(!editor.project.layers[0].hasPointRig && editor.project.layers[0].boundBoneIDs.isEmpty,"manual detach")
        editor.undo()
        check(editor.project == revised,"manual detach undo")
        guard let final = accepted else { check(false,"point rig no accepted project"); return }
        let clear = "全部解除逐点绑定 纸翼 1"
        let remove = try await builtin(clear,final)
        check(remove.actions.count == 1 && remove.actions.first?.shape == "detach" &&
              StudioActions.checkedModelPlan(remove,prompt:command).actions.isEmpty,"whole-layer removal requires explicit request")
        let cleared = try await edited(clear,final)
        check(cleared.layers[0].boundBoneIDs.isEmpty && !cleared.layers[0].hasPointRig && cleared.layers[0].art == p.layers[0].art,"chat detach")
        if failures.count == prior {
            print("PASS W06 point-rig: sendChat + advanced + native edit controller, 5 actions, revision receipt, cancel/stale/undo/redo, 24 reopened frames (anchor 1 x110→140, anchor 3 fixed)")
        }
    }
}
