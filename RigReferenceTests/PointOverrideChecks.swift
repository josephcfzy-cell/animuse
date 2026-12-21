import Foundation

#if !RIG_REF_FIXTURE_ONLY
extension RigReferenceChecks {
    @MainActor static func pointOverrideChecks(to dir:URL) throws {
        var (source,f) = try make()
        let clock = source.frameClock
        let plate = VectorShape(fillHex:"#5655FF",commands:Shapes.rect(Rect(minX:110,minY:20,maxX:134,maxY:42)))
        let curve = VectorShape(fillHex:"#FFBD33",commands:[
            .move(Vec2(145,8)), .cubic(c1:Vec2(152,2),c2:Vec2(166,2),to:Vec2(176,8)),
            .line(Vec2(176,15)), .line(Vec2(145,15)), .close
        ])
        let art = VectorArt(shapes:[plate,curve])
        var panel = Layer(name:"Anchor test plate",kind:.vector,parentID:f.group,order:19,
                          art:art,pivot:art.bounds.center,bounds:art.bounds)
        panel.boundBoneIDs = [f.body]; panel.bindingMode = .rigid
        let point = PointRef(shape:0,command:1,role:.anchor)
        let basePoint = PointEditing.points(in:art).first{$0.ref == point}!.position
        check(basePoint == Vec2(134,20),"fixture target is a known rectangular corner")
        try panel.capturePointKey(at:0,easing:.linear)
        try panel.keyPoint(point,to:basePoint+Vec2(6,0),at:clock.seconds(120),easing:.linear)
        source.layers.append(panel)
        source.layers[source.layerIndex(f.group)!].childIDs.append(panel.id)
        let vm = AppModel(); vm.project = source
        let a = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        let b = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        vm.mutate(label:"Place A",coalesce:0) { move(a,placeA,in:&$0) }
        vm.mutate(label:"Place B",coalesce:0) { move(b,placeB,in:&$0) }
        let before = vm.project
        let links = before.liveRigReferences
        let aPanel = links.first{$0.groupID == a}!.layers[panel.id]!
        let bPanel = links.first{$0.groupID == b}!.layers[panel.id]!
        func edit(_ request:LinkedScenes.LiveRigPointEdit, layer:UUID? = nil) throws {
            _ = try vm.editLocalReference(.rigPoint(a,sourceLayer:layer ?? panel.id,edit:request),
                                          epoch:vm.documentEpoch,revision:vm.revision)
        }
        func coordinate(_ q:Project, _ id:UUID, _ ref:PointRef, _ t:Double) -> Vec2 {
            PointEditing.points(in:q.layer(id)!.vectorArt(at:t)!).first{$0.ref == ref}!.position
        }
        let delta = Vec2(24,0)
        let history = vm.history.undoStack.count, revision = vm.revision
        rejects("copy cannot be addressed as source") { try edit(.offset(point:point,delta:delta),layer:aPanel) }
        rejects("shared point rig incompatible") { try edit(.offset(point:point,delta:delta),layer:f.arm) }
        rejects("a line handle cannot silently become its anchor") {
            try edit(.offset(point:PointRef(shape:1,command:2,role:.controlIn),delta:delta))
        }
        rejects("outside offset range") { try edit(.offset(point:point,delta:Vec2(4097,0))) }
        check(vm.project == before && vm.revision == revision && vm.history.undoStack.count == history,
              "invalid addresses and values are atomic")
        try edit(.offset(point:point,delta:delta))
        let after = vm.project
        check(vm.revision == revision+1 && vm.history.undoStack.count == history+1,
              "native editor commits exactly one undo item")
        let authored = LinkedScenes.liveRigPointOffsets(a,sourceLayer:panel.id,in:after).first!.control
        check(after.layer(panel.id) == before.layer(panel.id) && after.layer(bPanel) == before.layer(bPanel) &&
              after.bones == before.bones && after.actionList == before.actionList,
              "original and sibling unchanged, including baked keys and binding")
        check(after.layer(aPanel)!.boundBoneIDs == before.layer(aPanel)!.boundBoneIDs,"own copy still has the original remapped bone")
        for frame in [0,1,30,60,119,120,179,239] {
            let t = clock.seconds(frame)
            let rest = Vec2(134+Double(min(frame,120))*0.05,20)
            check(coordinate(after,panel.id,point,t).distance(to:rest) < 1e-8 &&
                  coordinate(after,bPanel,point,t).distance(to:rest) < 1e-8 &&
                  coordinate(after,aPanel,point,t).distance(to:rest+delta) < 1e-8,
                  "native pose samples at frame (frame) track source animation with a private offset")
        }

        var cubic = before
        let cubicPoint = PointRef(shape:1,command:1,role:.anchor)
        let cubicDelta = Vec2(0,6)
        try cubic.editRigReferencePoint(a,sourceLayer:panel.id,edit:.offset(point:cubicPoint,delta:cubicDelta))
        _ = try VectorAuthoring.apply(layerID:panel.id,shape:1,operation:.split(command:1,t:0.4),time:0,keyed:false,in:&cubic)
        try cubic.refreshRigReferences()
        let movedCubic = PointRef(shape:1,command:2,role:.anchor)
        let sameHandle = PointRef(shape:1,command:2,role:.controlIn)
        check(LinkedScenes.liveRigPointOffset(a,sourceLayer:panel.id,point:movedCubic,in:cubic) == cubicDelta &&
              coordinate(cubic,aPanel,movedCubic,0) == Vec2(176,14) &&
              coordinate(cubic,aPanel,sameHandle,0) == coordinate(cubic,panel.id,sameHandle,0),
              "a targeted cubic endpoint survives real de Casteljau subdivision without shifting its handle")

        // Shape Stack and the native subdivision commands update the source
        // keys as an artist would; the reference never owns their old ordinals.
        var moved = vm.project
        _ = try ShapeStackEdit.apply(layerID:panel.id,selection:[0],move:.front,in:&moved)
        _ = try VectorAuthoring.apply(layerID:panel.id,shape:0,operation:.split(command:1,t:0.4),time:0,keyed:false,in:&moved)
        _ = try VectorAuthoring.apply(layerID:panel.id,shape:1,operation:.split(command:1,t:0.5),time:0,keyed:false,in:&moved)
        try moved.refreshRigReferences(previous:vm.project)
        vm.mutate(label:"Reorder and subdivide source",coalesce:0) { $0 = moved }
        check(vm.project == moved,"authored source split and reorder actually commit")
        let shifted = PointRef(shape:1,command:2,role:.anchor)
        let inherited = LinkedScenes.liveRigPointOffsets(a,sourceLayer:panel.id,in:moved).first!
        check(inherited.point == shifted && inherited.control == authored &&
              LinkedScenes.liveRigPointOffset(a,sourceLayer:panel.id,point:shifted,in:moved) == delta &&
              LinkedScenes.liveRigPointOffset(a,sourceLayer:panel.id,point:point,in:moved) == nil &&
              LinkedScenes.liveRigPointOffset(b,sourceLayer:panel.id,point:shifted,in:moved) == nil,
              "durable witness and override UUID survive reorder and splits; no stale index/sibling")
        var revised = moved
        try revised.layers[revised.layerIndex(panel.id)!].keyPoint(shifted,to:Vec2(147,20),at:1,easing:.linear)
        try revised.refreshRigReferences(previous:moved)
        check(coordinate(revised,bPanel,shifted,1) == Vec2(147,20) &&
              coordinate(revised,aPanel,shifted,1) == Vec2(171,20) &&
              LinkedScenes.liveRigPointOffsets(a,sourceLayer:panel.id,in:revised).first?.control == authored,
              "a later authored point key propagates through both instances while retaining only A's offset")
        let nextOffset = Vec2(18,2)
        try edit(.offset(point:shifted,delta:nextOffset))
        check(LinkedScenes.liveRigPointOffsets(a,sourceLayer:panel.id,in:vm.project).first?.control.id == authored.id,
              "editing a reindexed anchor updates the same override UUID")
        vm.undo(); check(vm.project == moved,"undo updates metadata and the rendered copy together")
        try edit(.followSource(point:shifted))
        check(LinkedScenes.liveRigPointOffsets(a,sourceLayer:panel.id,in:vm.project).isEmpty &&
              vm.project.layer(aPanel)?.art == moved.layer(panel.id)?.art &&
              vm.project.layer(aPanel)?.pointAnimation == moved.layer(panel.id)?.pointAnimation,
              "detach override only, restore exact inherited drawing and geometry keys")
        vm.undo(); check(vm.project == moved,"undo follow restores private anchor")
        let stale = vm.revision
        vm.mutate(label:"Remove occupied rest anchor",coalesce:0) { q in
            let i = q.layerIndex(panel.id)!
            q.layers[i].pointAnimation = nil
            q.layers[i].art!.shapes[1].commands[2] = .line(Vec2(137,20))
        }
        check(vm.project == moved && vm.revision == stale,"source anchor redefinition is never guessed")
        vm.mutate(label:"Make witness ambiguous",coalesce:0) { q in
            let i = q.layerIndex(panel.id)!
            q.layers[i].pointAnimation = nil
            let duplicate = q.layers[i].art!.shapes[1]
            q.layers[i].art!.shapes.append(duplicate)
        }
        check(vm.project == moved && vm.revision == stale,"ambiguous rest contour atomically refuses")
        let archive = dir.appendingPathComponent("RigPointOverride.animuse-pack")
        try ProjectPack.save(moved,audioURL:nil,to:archive)
        let reopened = try ProjectPack.load(Data(contentsOf:archive)).0
        check(reopened == moved && LinkedScenes.liveRigPointOffset(a,sourceLayer:panel.id,point:shifted,in:reopened) == delta,
              "archive preserves original witness and private copy")
        func picture(_ q:Project,_ name:String) throws {
            let output = dir.appendingPathComponent(name,isDirectory:true)
            try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
            let html = HTMExport.encode(project:q,audio:nil,options:.init(fps:120,everySourceFrame:true))
            try html.write(to:output.appendingPathComponent("puppet.html"),atomically:true,encoding:.utf8)
            for frame in [0,60,120] {
                try StandaloneSVG.encode(q,time:clock.seconds(frame)).write(to:output.appendingPathComponent(String(frame) + ".svg"))
            }
        }
        try picture(before,"pointOverrideBase")
        try picture(reopened,"pointOverrideEdited")
        vm.project = reopened
        _ = try vm.editLocalReference(.releaseRig(a),epoch:vm.documentEpoch,revision:vm.revision)
        let detached = vm.project
        check(detached.layer(aPanel)?.pointAnimation == reopened.layer(aPanel)?.pointAnimation &&
              detached.layer(aPanel)?.art == reopened.layer(aPanel)?.art &&
              !detached.liveRigReadOnlyLayers.contains(aPanel),"unlink promotes editable geometry exactly")
        try picture(detached,"pointOverrideDetached")
        vm.mutate(label:"Edit inherited keyed poses after detach",coalesce:0) { q in
            let i = q.layerIndex(panel.id)!
            try! q.layers[i].keyPoint(shifted,to:Vec2(148,20),at:clock.seconds(120),easing:.linear)
        }
        check(vm.project != detached &&
              coordinate(vm.project,aPanel,shifted,1) == coordinate(detached,aPanel,shifted,1) &&
              coordinate(vm.project,bPanel,shifted,1) == Vec2(148,20),
              "detached geometry is isolated but sibling continues receiving live vector poses")
        try picture(vm.project,"pointOverrideLater")
    }
}
#endif
