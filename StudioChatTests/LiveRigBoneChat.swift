#if ANIMUSE_CONTROLLER_HOST
import Foundation

extension StudioChatTests {
    /// Actual composer entry, not a registry-only proof.
    @MainActor static func liveRigBoneChat() async throws {
        let count = total, failed = failures.count
        var scene = Project(name:"单实例跟随与覆盖")
        var hip = Bone(name:"前腿",head:Vec2(0,0),length:22)
        hip.anim.rotation.setKey(time:0,value:10)
        var source = Layer(name:"小狐狸骨架",kind:.group)
        let child = Layer(name:"脚",kind:.vector,parentID:source.id,
                          art:.init(shapes:[VectorShape(fillHex:"#FF9922",
                              commands:Shapes.rect(Rect(minX:0,minY:0,maxX:8,maxY:6)))]),
                          boundBoneIDs:[hip.id])
        source.childIDs = [child.id]
        scene.layers = [source,child]; scene.bones = [hip]
        let first = try scene.makeRigReference(to:source.id)
        let second = try scene.makeRigReference(to:source.id)
        let firstRig = scene.liveRigReferences[0], secondRig = scene.liveRigReferences[1]
        let b1 = firstRig.bones[hip.id]!, b2 = secondRig.bones[hip.id]!
        let vm = AppModel()
        vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"

        vm.project = scene
        let sameName = scene.layer(first)!.name
        await vm.sendChat("角色引用骨骼键 《" + sameName + "》 原骨《前腿》 第12帧 旋转 35")
        check(vm.pendingStudioReview == nil && vm.project == scene && !vm.history.canUndo &&
              vm.lookupCount == 0,"ambiguous live instance name is refused locally")

        scene.layers[scene.layerIndex(first)!].name = "第一分身"
        scene.layers[scene.layerIndex(second)!].name = "第二分身"
        vm.project = scene
        let key = "角色引用骨骼键 《第一分身》 原骨《前腿》 第12帧 旋转 35"
        let frameTime = scene.frameClock.seconds(12)
        await vm.sendChat(key)
        guard let firstReview = vm.pendingStudioReview else {
            check(false,"no reviewed per-instance bone key: " + (vm.chatMessages.last?.text ?? "no reply")); return
        }
        check(vm.project == scene && !vm.history.canUndo && firstReview.initialTime == frameTime &&
              firstReview.proposed.bone(b1)?.anim.rotation.value(at:frameTime) == 35 &&
              firstReview.proposed.bone(hip.id)?.anim.rotation.value(at:frameTime) == 10 &&
              firstReview.proposed.bone(b2)?.anim.rotation.value(at:frameTime) == 10 &&
              firstReview.proposed.liveRigReferences[0].rigBoneChannelList.count == 1,
              "private preview changes just one exact source-bone track on one live replica")
        vm.finishStudioReview(firstReview,apply:false)
        check(vm.project == scene && vm.lookupCount == 0 && !vm.history.canUndo,"cancelled override does not send or write")
        await vm.sendChat(key)
        guard let applyKey = vm.pendingStudioReview else { check(false,"no repeat bone key review"); return }
        vm.finishStudioReview(applyKey,apply:true)
        let keyed = vm.project
        let reopened = try ProjectFile.decode(JSONEncoder().encode(keyed))
        check(keyed == applyKey.proposed && keyed == reopened && vm.history.undoStack.count == 1 &&
              vm.lastStudioReceipt?.tools == ["link_rig_bone_key"],"exact override commits once and survives reopen")
        let malformed = "角色引用骨骼键 《第一分身》 原骨《" + b1.uuidString + "》 第12帧 旋转 55"
        await vm.sendChat(malformed)
        check(vm.pendingStudioReview == nil && vm.project == keyed && vm.history.undoStack.count == 1,
              "materialized bone UUID is not eligible as the original")
        await vm.sendChat("角色引用骨骼键 《第一分身》 原骨《前腿》 第9999帧 旋转 25")
        check(vm.pendingStudioReview == nil && vm.project == keyed && vm.lookupCount == 0,
              "out-of-range absolute frame stays local and cannot stage a key")

        let restore = "角色引用骨骼恢复跟随 《第一分身》 原骨《前腿》 旋转"
        await vm.sendChat(restore)
        guard let follow = vm.pendingStudioReview else { check(false,"no exact-channel follow review"); return }
        check(vm.project == keyed && follow.proposed.liveRigReferences[0].rigBoneChannelList.isEmpty &&
              follow.proposed.bone(b1)?.anim.rotation.value(at:frameTime) == 10 &&
              follow.proposed.bone(hip.id) == keyed.bone(hip.id) && follow.proposed.bone(b2) == keyed.bone(b2),
              "restoring one private axis re-enables source inheritance in review")
        vm.finishStudioReview(follow,apply:true)
        check(vm.project == follow.proposed && vm.history.undoStack.count == 2 &&
              vm.lastStudioReceipt?.tools == ["link_rig_bone_follow"],"reviewed reset commits with one undo")
        vm.undo()
        check(vm.project == keyed && vm.history.undoStack.count == 1 && vm.exportRequests.isEmpty,
              "undo reset restores the previous private curve")
        if failures.count == failed {
            print("PASS reviewed live rig channels: \(total-count) checks · exact instance/source, preview/cancel, one-axis key and restore, persistence and undo.")
        }
    }
}
#endif
