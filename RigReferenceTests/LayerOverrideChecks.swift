import Foundation

#if !RIG_REF_FIXTURE_ONLY
extension RigReferenceChecks {
    @MainActor static func layerOverrideChecks(to dir:URL) throws {
        var (source,f) = try make()
        func layerAction(_ p:inout Project, dx:Double, dy:Double) {
            let i = p.actions!.firstIndex(where:{$0.id == f.clip})!
            let mid = p.frameClock.seconds(60)
            var motion = LayerAnimation()
            motion.x.keys = [linear(0,0),linear(mid,dx),linear(1,0)]
            motion.y.keys = [linear(0,0),linear(mid,dy),linear(1,0)]
            p.actions![i].layers[f.image] = motion
        }
        layerAction(&source,dx:14,dy:7)
        let vm = AppModel(); vm.project = source
        let a = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        let b = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        vm.mutate(label:"Place A",coalesce:0) { move(a,placeA,in:&$0) }
        vm.mutate(label:"Place B",coalesce:0) { move(b,placeB,in:&$0) }
        let original = vm.project
        func linked(_ p:Project,_ group:UUID) -> LinkedScene { p.liveRigReferences.first{$0.groupID == group}! }
        let ai = linked(original,a).layers[f.image]!, bi = linked(original,b).layers[f.image]!
        func edit(_ axis:LayerProperty,_ change:LinkedScenes.LiveRigChannelEdit, layer:UUID? = nil) throws {
            _ = try vm.editLocalReference(.rigLayerChannel(a,sourceLayer:layer ?? f.image,channel:axis,edit:change),
                                          epoch:vm.documentEpoch,revision:vm.revision)
        }
        func center(_ p:Project,_ space:UUID,_ frame:Int) -> Vec2 {
            let pose = Pose(project:p,time:p.frameClock.seconds(frame))
            return pose.layerTransform[space]!.apply(Vec2(73,64))
        }
        let old = vm.revision, count = vm.history.undoStack.count
        rejects("copied UUID cannot authorize an override") { try edit(.x,.key(frame:10,value:3),layer:ai) }
        rejects("reference wrapper is not a source child") { try edit(.x,.key(frame:10,value:3),layer:a) }
        rejects("nonfinite value") { try edit(.x,.key(frame:10,value:.nan)) }
        rejects("upper frame edge") { try edit(.x,.key(frame:240,value:2)) }
        rejects("opacity range") { try edit(.opacity,.key(frame:10,value:1.1)) }
        check(vm.revision == old && vm.history.undoStack.count == count && vm.project == original,
              "invalid arguments neither write nor consume undo")
        try edit(.x,.key(frame:89,value:-7))
        let one = vm.project
        check(vm.revision == old+1 && vm.history.undoStack.count == count+1,"native layer key is one undo transaction")
        try edit(.x,.key(frame:90,value:-13))
        let two = vm.project
        let curve = linked(two,a).rigLayerChannelList[0].track
        check(curve.keys.map(\.time) == [0,two.frameClock.seconds(89),two.frameClock.seconds(90)],"120fps adjacent frame keys")
        check(two.layer(ai)?.anim.x == curve && two.layer(bi)?.anim == original.layer(bi)?.anim,
              "only selected materialized axis gets its owned curve")
        let action = linked(two,a).actionPlayback!.clips.first { $0.id == f.clip }!
        check(action.layers[ai]?.x.isEmpty == true && action.layers[ai]?.y.isEmpty == false &&
              two.actionList == original.actionList && two.actionInstanceList == original.actionInstanceList,
              "remove only selected virtual action lane, not original, other lanes or placements")
        for (frame,dx) in [(89,-7.0),(90,-13.0),(120,-13.0)] {
            let pos = center(two,ai,frame), inherited = center(two,f.image,frame)
            check(abs(pos.x-placeA.x-73-dx) < 1e-6 && abs(pos.y-placeA.y-inherited.y) < 1e-6 &&
                  center(two,bi,frame).distance(to:inherited+placeB) < 1e-6,"pose applies private X and inherited Y")
        }
        // Each of the other scalar keys is observable at the evaluator.
        for (axis,value) in [(LayerProperty.y,8.0),(.rotation,27),(.scaleX,1.4),(.scaleY,0.6),(.opacity,0.35)] {
            var probe = two
            try probe.editRigReferenceLayerChannel(a,sourceLayer:f.image,channel:axis,edit:.key(frame:90,value:value))
            let time = probe.frameClock.seconds(90)
            check(probe.evaluatingActions(at:time).layer(ai)?.anim[axis].value(at:time) == value,
                  "\(axis) evaluated private value")
            if axis == .opacity {
                check(abs(Pose(project:probe,time:time).effectiveOpacity(probe.layer(ai)!)-value) < 1e-6,
                      "native opacity is not just metadata")
            }
        }
        var rootProbe = two
        try rootProbe.editRigReferenceLayerChannel(a,sourceLayer:f.group,channel:.opacity,edit:.key(frame:0,value:0.5))
        check(rootProbe.layer(a)?.anim == two.layer(a)?.anim,"mapped source root and placement wrapper stay distinct")
        check(abs(Pose(project:rootProbe,time:0).effectiveOpacity(rootProbe.layer(ai)!)-0.5) < 1e-6,
              "mapped internal root can affect visible children")
        vm.undo(); check(vm.project == one,"undo one native private key")
        vm.redo(); check(vm.project == two,"redo exact source and override snapshot")
        try edit(.x,.deleteKey(curve.keys[1].id))
        check(vm.project.layer(ai)?.anim.x.keys.count == 2,"native deletion retains other local keys")
        vm.undo(); check(vm.project == two,"undo deletion")
        try edit(.x,.followSource); check(vm.project == original,"clear one axis roundtrips back to whole Action")
        vm.undo(); check(vm.project == two,"undo reset")
        let beforeDelete = vm.revision
        vm.mutate(label:"Remove needed source",coalesce:0) { $0.removeLayer(f.image) }
        check(vm.project == two && vm.revision == beforeDelete,"source deletion cannot orphan the owned channel")
        vm.mutate(label:"New art and action",coalesce:0) { p in
            reviseSource(&p,f,revision:1)
            layerAction(&p,dx:22,dy:13)
        }
        let revised = vm.project
        check(linked(revised,a).rigLayerChannelList[0].track == curve &&
              abs(center(revised,ai,90).x-placeA.x-60) < 1e-6 &&
              abs(center(revised,ai,90).y-placeA.y-70.5) < 1e-6 &&
              revised.assets.first(where:{$0.id == linked(revised,a).assets[f.asset]})?.pngBase64 == updatedPNG,
              "new source placement, Y and asset retain private X")
        let archive = dir.appendingPathComponent("LayerOverride.animuse-pack")
        try ProjectPack.save(revised,audioURL:nil,to:archive)
        vm.project = try ProjectPack.load(Data(contentsOf:archive)).0
        check(vm.project == revised,"project pack preserves private layer metadata and its materialized track")

        func output(_ label:String) throws {
            let target = dir.appendingPathComponent(label,isDirectory:true)
            try FileManager.default.createDirectory(at:target,withIntermediateDirectories:true)
            let html = HTMExport.encode(project:vm.project,audio:nil,options:.init(fps:120,everySourceFrame:true))
            try Data(html.utf8).write(to:target.appendingPathComponent("puppet.html"))
            for frame in [89,90,120] {
                try StandaloneSVG.encode(vm.project,time:vm.project.frameClock.seconds(frame))
                    .write(to:target.appendingPathComponent("\(frame).svg"))
            }
        }
        try output("layerOverrideBefore")
        _ = try vm.editLocalReference(.releaseRig(a),epoch:vm.documentEpoch,revision:vm.revision)
        let detached = vm.project
        check(detached.layer(ai)?.anim.x == curve && !detached.liveRigReadOnlyLayers.contains(ai),
              "detach keeps native editable local layer curve")
        for frame in [89,90,120] { check(center(detached,ai,frame) == center(revised,ai,frame),"no detach jump") }
        try output("layerOverrideDetached")
        vm.mutate(label:"Edit after unlink",coalesce:0) { p in
            reviseSource(&p,f,revision:2)
            layerAction(&p,dx:6,dy:3)
        }
        check(center(vm.project,ai,90) == center(detached,ai,90) &&
              center(vm.project,bi,90) != center(detached,bi,90),"detached scene freezes, live peer keeps following")
        try output("layerOverrideLater")
    }
}
#endif
