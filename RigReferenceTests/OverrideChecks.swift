import Foundation

#if !RIG_REF_FIXTURE_ONLY
extension RigReferenceChecks {
    @MainActor static func rigOverrideChecks(to dir:URL) throws {
        var (source,f) = try make()
        func yTrack(_ project:inout Project,_ peak:Double) {
            let i = project.actions!.firstIndex(where:{$0.id == f.clip})!
            let clock = project.frameClock
            project.actions![i].bones[f.wrist]!.y.keys = [linear(0,0),linear(clock.seconds(60),peak),linear(1,0)]
        }
        yTrack(&source,8)
        let vm = AppModel()
        vm.project = source
        let a = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        let b = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        vm.mutate(label:"Place A",coalesce:0) { move(a,placeA,in:&$0) }
        vm.mutate(label:"Place B",coalesce:0) { move(b,placeB,in:&$0) }
        let aBone = vm.project.liveRigReferences.first(where:{$0.groupID == a})!.bones[f.wrist]!
        let bBone = vm.project.liveRigReferences.first(where:{$0.groupID == b})!.bones[f.wrist]!
        let original = vm.project
        func edit(_ wrapper:UUID,_ channel:BoneProperty,_ e:LinkedScenes.LiveRigChannelEdit) throws {
            _ = try vm.editLocalReference(.rigChannel(wrapper,sourceBone:f.wrist,channel:channel,edit:e),
                                          epoch:vm.documentEpoch,revision:vm.revision)
        }
        func values(_ p:Project,_ frame:Int,_ bones:[UUID]) -> [Vec2] {
            let t = p.frameClock.seconds(frame)
            let pose = Pose(project:p,time:t)
            return bones.map { pose.boneHead(p.bone($0)!) }
        }

        let rev = vm.revision, history = vm.history.undoStack.count
        rejects("invalid value") { try edit(a,.x,.key(frame:89,value:.infinity)) }
        rejects("frame at end") { try edit(a,.x,.key(frame:240,value:14)) }
        rejects("arbitrary source address") {
            _ = try vm.editLocalReference(.rigChannel(a,sourceBone:f.offRig,channel:.x,edit:.key(frame:89,value:-14)),
                                          epoch:vm.documentEpoch,revision:vm.revision)
        }
        check(vm.revision == rev && vm.history.undoStack.count == history && vm.project == original,
              "bounded app input, invalid ownership and bad frames cannot commit histories")
        try edit(a,.x,.key(frame:89,value:-14))
        let first = vm.project
        check(vm.revision == rev+1 && vm.history.undoStack.count == history+1 &&
              vm.selection.layerID == a,"one explicitly authored instance key uses the real app undo")
        try edit(a,.x,.key(frame:90,value:-20))
        let second = vm.project
        let track = second.liveRigReferences.first(where:{$0.groupID == a})!.rigBoneChannelList[0].track
        check(track.keys.map(\.time) == [0,second.frameClock.seconds(89),second.frameClock.seconds(90)],
              "adjacent 120fps keys remain distinct")
        check(second.bone(aBone)?.anim.x == track && second.bone(bBone)?.anim == original.bone(bBone)?.anim,
              "only the local materialized channel is changed")
        check(second.actionList == original.actionList && second.actionInstanceList == original.actionInstanceList,
              "original action library and placements are never mutated")
        var malformed = second
        let wrongSlot = malformed.linkedSceneList.firstIndex(where:{$0.groupID == a})!
        malformed.linkedScenes![wrongSlot].rigBoneChannels!.append(malformed.linkedSceneList[wrongSlot].rigBoneChannelList[0])
        rejects("duplicate override archive") { try ProjectFile.validate(malformed) }
        for (frame,x) in [(89,-14.0),(90,-20.0),(120,-20.0)] {
            let rows = values(second,frame,[f.wrist,aBone,bBone])
            check(abs(rows[1].x-126-x) < 1e-6 && rows[0].distance(to:rows[2]) < 1e-6,
                  "local axis supersedes the inherited action without touching B")
            check(abs(rows[0].y-rows[1].y) < 1e-6 && rows[1].y > 116,
                  "non-overridden axis from the exact same inherited Action still moves")
        }

        vm.undo()
        check(vm.project == first,"undo preserves the previous local curve")
        vm.redo()
        check(vm.project == second,"redo restores exact local curve and source")
        let firstKey = track.keys[1].id
        try edit(a,.x,.deleteKey(firstKey))
        check(vm.project.bone(aBone)?.anim.x.keys.contains(where:{$0.id == firstKey}) == false,
              "deleting a key changes only its populated curve")
        vm.undo()
        check(vm.project == second,"undo restores the deleted key")
        try edit(a,.x,.followSource)
        check(vm.project == original,"reset explicitly resumes both original Action axes")
        vm.undo()
        check(vm.project == second,"undo restores overridden axis after reset")

        vm.mutate(label:"Revise source poses and paint",coalesce:0) { p in
            reviseSource(&p,f,revision:1)
            yTrack(&p,15)
        }
        let revised = vm.project
        let now = values(revised,90,[f.wrist,aBone,bBone])
        check(abs(now[1].x-106) < 1e-6 && now[0].distance(to:now[2]) < 1e-6 &&
              abs(now[0].y-now[1].y) < 1e-6 && now[1].y > 116,
              "source action edit and new timing propagate untouched Y, not local X")
        let aPaint = revised.liveRigReferences.first(where:{$0.groupID == a})!.layers[f.arm]!
        check(revised.layer(aPaint)?.art?.shapes[0].fillHex == "#F68339",
              "source art updates even on the instance with a private bone track")

        let pack = dir.appendingPathComponent("RigOverride.animuse-pack")
        try ProjectPack.save(revised,audioURL:nil,to:pack)
        vm.project = try ProjectPack.load(Data(contentsOf:pack)).0
        check(vm.project == revised,"actual project pack roundtrip retains local and source channels")

        func renderOverride(_ label:String) throws {
            let target = dir.appendingPathComponent(label,isDirectory:true)
            try FileManager.default.createDirectory(at:target,withIntermediateDirectories:true)
            let html = HTMExport.encode(project:vm.project,audio:nil,options:.init(fps:120,everySourceFrame:true))
            try Data(html.utf8).write(to:target.appendingPathComponent("puppet.html"))
            for f in [89,90,120] {
                try StandaloneSVG.encode(vm.project,time:vm.project.frameClock.seconds(f))
                    .write(to:target.appendingPathComponent("\(f).svg"))
            }
        }
        try renderOverride("overrideBefore")
        _ = try vm.editLocalReference(.releaseRig(a),epoch:vm.documentEpoch,revision:vm.revision)
        let detached = vm.project
        check(detached.bone(aBone)?.anim.x == track && detached.liveRigReferences.map(\.groupID) == [b],
              "detach promotes the local keys into an independently editable bone")
        for frame in [89,90,120] {
            check(values(detached,frame,[f.wrist,aBone,bBone]) == values(revised,frame,[f.wrist,aBone,bBone]),
                  "no detach pose jump, including inherited action axis")
        }
        try renderOverride("overrideDetached")
        vm.mutate(label:"Edit original after unlink",coalesce:0) { p in
            reviseSource(&p,f,revision:2)
            yTrack(&p,10)
        }
        let later = vm.project
        check(values(later,90,[aBone]) == values(detached,90,[aBone]) &&
              values(later,90,[bBone]) != values(detached,90,[bBone]),
              "detached instance freezes both local curve and inherited axes; B keeps following")
        try renderOverride("overrideLater")
        vm.undo()
        vm.undo()
        check(vm.project == revised,"undo restores attached overrides as metadata")
    }
}
#endif
