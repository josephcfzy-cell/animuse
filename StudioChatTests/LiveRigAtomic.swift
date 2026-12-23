#if ANIMUSE_CONTROLLER_HOST
import Foundation

extension StudioChatTests {
    /// The caller sees the same source-derived pose in the private review,
    /// native commit and receipt. Reject forged/stale copied children before
    /// recording history, and through the ordinary repeat-plan entry too.
    @MainActor static func liveRigAtomicChat() async throws {
        let initialCount = total, initialFailures = failures.count
        var scene = Project(name:"角色引用对话验收")
        let hip = Bone(name:"躯干",head:Vec2(20,20),length:26)
        var source = Layer(name:"小狐狸骨架",kind:.group)
        let drawing = Layer(name:"脚",kind:.vector,parentID:source.id,
                            art:.init(shapes:[VectorShape(fillHex:"#FFA844",
                                commands:Shapes.rect(Rect(minX:0,minY:0,maxX:20,maxY:10)))]),
                            boundBoneIDs:[hip.id])
        source.childIDs = [drawing.id]
        scene.layers = [source,drawing]; scene.bones = [hip]
        _ = try scene.makeRigReference(to:source.id)
        _ = try scene.makeRigReference(to:source.id)
        let first = scene.liveRigReferences[0], second = scene.liveRigReferences[1]
        let firstDrawing = first.layers[drawing.id]!, firstSource = first.layers[source.id]!
        let secondSource = second.layers[source.id]!

        let vm = AppModel()
        vm.project = scene
        let prompt = "制作流程：图层眼睛 " + source.id.uuidString + " 隐藏"
        await vm.sendChat(prompt)
        guard let confirmed = vm.pendingStudioReview else { check(false,"rig source edit missing reviewed draft"); return }
        check(vm.project == scene && !vm.history.canUndo,"private review does not publish")
        check(confirmed.proposed.layer(source.id)?.visible == false &&
              confirmed.proposed.layer(firstSource)?.visible == false &&
              confirmed.proposed.layer(secondSource)?.visible == false,
              "the source eye edit is visibly propagated to both live references in preview")
        vm.finishStudioReview(confirmed,apply:true)
        check(vm.project == confirmed.proposed && vm.history.undoStack.count == 1 &&
              vm.lastStudioReceipt?.tools == ["layer_eye"],"review commits the exact reconciled value with one receipt and undo")
        vm.undo()
        check(vm.project == scene && !vm.history.canUndo,"one undo restores source and both live instances together")

        var forbidden = ActionSpec()
        forbidden.preset = "raw"; forbidden.shape = "layer"; forbidden.target = firstDrawing.uuidString
        forbidden.moveX = 90; forbidden.duration = 0.4
        var plan = PlanSpec()
        plan.actions = [forbidden]
        let privateEdit = PreparedPlan.baked(plan, project: scene, at: 0)
        check(privateEdit.editedProject == nil && privateEdit.effects.isEmpty &&
              privateEdit.failure?.contains("实时引用") == true,"generic candidate rejects raw cloned-child write before commit")
        vm.lastPlan = plan
        await vm.sendChat("再来一次")
        check(vm.project == scene && !vm.history.canUndo && vm.lastStudioReceipt?.matches(vm.documentEpoch,vm.revision) != true,
              "ordinary repeat route cannot manufacture undo or current success receipt")

        var forged = scene
        forged.layers[forged.layerIndex(firstDrawing)!].anim.x.setKey(time:0,value:99)
        let report = ApplyReport(items:[AppliedAction(action:forbidden,status:"synthetic test",endTime:0)],end:0)
        let bad = PreparedPlan(scene:plan,report:report,verifiedProject:forged)
        let invalid = StudioReview(bad,original:scene,epoch:vm.documentEpoch,revision:vm.revision,
                                   request:"伪造引用子层",at:0,inChat:true,wasPlaying:false)
        check(invalid == nil && !vm.history.canUndo,"even already-reported forged candidate cannot show or commit")
        var missing = scene
        missing.removeLayer(source.id)
        do {
            _ = try missing.reconcilingLiveRigEdit(from:scene)
            check(false,"missing source passed transaction gate")
        } catch {
            check(vm.project == scene && !vm.history.canUndo,"source removal is atomic")
        }
        if failures.count == initialFailures { print("PASS atomic live rig chat: \(total-initialCount) checks, preview and exact commit, repeat and forged edits rejected.") }
    }
}
#endif
