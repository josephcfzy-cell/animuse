import Foundation

#if RIG_REF_RIPPLE && !RIG_REF_FIXTURE_ONLY
extension RigReferenceChecks {
    @MainActor static func layerOverrideRippleChecks() throws {
        var (source,f) = try make()
        let clock = source.frameClock
        let action = source.actions!.firstIndex{$0.id == f.clip}!
        var motion = LayerAnimation()
        motion.x.keys = [linear(0,0),linear(clock.seconds(60),18),linear(1,0)]
        motion.y.keys = [linear(0,0),linear(clock.seconds(60),9),linear(1,0)]
        source.actions![action].layers[f.image] = motion
        let a = try source.makeRigReference(to:f.group)
        let b = try source.makeRigReference(to:f.group)
        move(a,placeA,in:&source); move(b,placeB,in:&source)
        source.layers[source.layerIndex(a)!].anim.x.setKey(time:clock.seconds(110),value:219,easing:.linear)
        for (frame,value) in [(50,4.0),(90,-13.0),(130,-7.0)] {
            try source.editRigReferenceLayerChannel(a,sourceLayer:f.image,channel:.x,edit:.key(frame:frame,value:value))
        }
        try source.editRigReferenceChannel(a,sourceBone:f.wrist,channel:.x,edit:.key(frame:90,value:-11))
        let map = source.liveRigReferences.first{$0.groupID == a}!, sibling = source.liveRigReferences.first{$0.groupID == b}!
        let aImage = map.layers[f.image]!, bImage = sibling.layers[f.image]!, aWrist = map.bones[f.wrist]!
        func link(_ p:Project) -> LinkedScene { p.liveRigReferences.first{$0.groupID == a}! }
        func checkPose(_ edited:Project,_ newFrame:Int,_ oldFrame:Int) {
            let left = Pose(project:source,time:clock.seconds(oldFrame))
            let right = Pose(project:edited,time:clock.seconds(newFrame))
            for layer in [f.image,aImage,bImage] {
                let anchor = Vec2(73,64)
                let original = left.layerTransform[layer]!.apply(anchor)
                let after = right.layerTransform[layer]!.apply(anchor)
                check(original.distance(to:after) < 1e-6,
                      "ripple \(newFrame)->\(oldFrame) actual original/local/sibling image pose")
            }
            let original = left.boneHead(source.bone(aWrist)!)
            let after = right.boneHead(edited.bone(aWrist)!)
            check(original.distance(to:after) < 1e-6,"ripple preserves the independent bone curve too")
        }

        let vm = AppModel(); vm.project = source
        let oldRevision = vm.revision, oldHistory = vm.history.undoStack.count
        let insert = try vm.previewRipple(atFrame:80,frames:11)
        let replay = try vm.previewRipple(atFrame:80,frames:11)
        check(insert.output == replay.output,"a real reviewed ripple preview is deterministic")
        check(insert.output.duration == clock.seconds(251) &&
              insert.output.actionList == source.actionList && insert.report.actions == 1,
              "one source action placement ripple, no baked or double edits to source clips")
        let retained = link(insert.output).rigLayerChannelList[0].track
        let oldKeyID = map.rigLayerChannelList[0].track.keys.first{$0.time == clock.seconds(90)}!.id
        check(retained.keys.first{$0.id == oldKeyID}?.time == clock.seconds(101),
              "absolute private key and cached layer remain canonical")
        check(insert.output.layer(aImage)?.anim.x == retained,"metadata and actual materialized layer agree")
        check(insert.output.bone(aWrist)?.anim.x == link(insert.output).rigBoneChannelList[0].track,
              "private bone follows the same exact project-time edit")
        for f in [0,33,74,79,91,100,101,115,130,161,205] {
            checkPose(insert.output,f,f < 80 ? f : f-11)
        }
        try vm.commitRipple(insert,publishedMaster:nil)
        check(vm.project == insert.output && vm.revision == oldRevision+1 &&
              vm.history.undoStack.count == oldHistory+1,"real reviewed insert commits once")
        rejects("previous revision cannot replay reviewed ripple") { try vm.commitRipple(insert,publishedMaster:nil) }
        vm.undo(); check(vm.project == source,"undo restore source, wrappers and both metadata rows")
        vm.redo(); check(vm.project == insert.output,"redo restores the exact spliced instance")
        vm.undo()

        let deletion = try vm.previewRipple(atFrame:83,frames:-9)
        check(deletion.output.duration == clock.seconds(231) && deletion.report.actions == 1,
              "native delete trims one source placement")
        check(!link(deletion.output).rigLayerChannelList[0].track.keys.contains{$0.id == oldKeyID},
              "deleted source interval cannot retain private key UUID")
        for f in [0,33,76,82,83,84,90,121,161,200] {
            checkPose(deletion.output,f,f < 83 ? f : f+9)
        }
        try vm.commitRipple(deletion,publishedMaster:nil)
        check(vm.project == deletion.output,"reviewed delete keeps exact reviewed preview")
        vm.undo(); check(vm.project == source,"undo delete")

        var blocked = source
        blocked.bones[blocked.bones.firstIndex{$0.id == f.wrist}!].dynamics = BoneDynamics()
        try blocked.refreshRigReferences()
        let prior = blocked
        rejects("unsupported procedural source splicing is still refused") {
            _ = try TimelineRipple.apply(atFrame:80,frames:11,in:&blocked)
        }
        check(blocked == prior,"unsupported source stays byte-for-byte unchanged in memory")
        let (plain,_) = try make()
        var fileBacked = source
        _ = try LinkedScenes.attach(source:plain,sourceID:"test-external",hostID:"test-host",to:&fileBacked)
        let beforeExternal = fileBacked
        rejects("a saved external project is still refused") {
            _ = try TimelineRipple.apply(atFrame:80,frames:11,in:&fileBacked)
        }
        check(fileBacked == beforeExternal,"no temporal edit to external reference")
    }
}
#endif
