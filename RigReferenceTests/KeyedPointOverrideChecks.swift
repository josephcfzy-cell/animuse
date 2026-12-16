import Foundation

#if !RIG_REF_FIXTURE_ONLY
extension RigReferenceChecks {
    /// Two offsets on the same authored curve, one of which has keys *inside*
    /// the other's easing. Neither is allowed to re-time the other anchors.
    @MainActor static func keyedPointChecks(to dir:URL) throws {
        var (base,f) = try make()
        let clock = base.frameClock
        let plate = VectorShape(fillHex:"#5655FF",commands:Shapes.rect(Rect(minX:110,minY:20,maxX:134,maxY:42)))
        let detail = VectorShape(fillHex:"#FFBD33",commands:[
            .move(Vec2(146,8)),.cubic(c1:Vec2(153,2),c2:Vec2(166,2),to:Vec2(176,8)),
            .line(Vec2(176,15)),.line(Vec2(146,15)),.close
        ])
        let art = VectorArt(shapes:[plate,detail])
        var source = Layer(name:"Keyed puppet",kind:.vector,parentID:f.group,order:19,
                           art:art,pivot:art.bounds.center,bounds:art.bounds)
        source.boundBoneIDs = [f.body]; source.bindingMode = .rigid
        let corner = PointRef(shape:0,command:1,role:.anchor)
        let tip = PointRef(shape:1,command:1,role:.anchor)
        try source.capturePointKey(at:0,easing:.easeInOut)
        try source.keyPoint(corner,to:Vec2(140,20),at:clock.seconds(120),easing:.linear)
        base.layers.append(source)
        base.layers[base.layerIndex(f.group)!].childIDs.append(source.id)
        let vm = AppModel(); vm.project = base
        let a = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        let b = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        vm.mutate(label:"Place A",coalesce:0) { move(a,placeA,in:&$0) }
        vm.mutate(label:"Place B",coalesce:0) { move(b,placeB,in:&$0) }
        let pristine = vm.project
        let left = pristine.liveRigReferences.first { $0.groupID == a }!.layers[source.id]!
        let right = pristine.liveRigReferences.first { $0.groupID == b }!.layers[source.id]!
        let flat = PointEditing.points(in:art)
        let cornerIndex = flat.firstIndex { $0.ref == corner }!, tipIndex = flat.firstIndex { $0.ref == tip }!
        func edit(_ request:LinkedScenes.LiveRigPointEdit) throws {
            _ = try vm.editLocalReference(.rigPoint(a,sourceLayer:source.id,edit:request),
                                          epoch:vm.documentEpoch,revision:vm.revision)
        }
        func row(_ p:Project,_ point:PointRef) -> LinkedScene.RigPointOverride? {
            LinkedScenes.liveRigPointOffsets(a,sourceLayer:source.id,in:p).first { $0.point == point }?.control
        }
        func coords(_ p:Project,_ id:UUID,_ time:Double) -> [Vec2] {
            PointEditing.points(in:p.layer(id)!.vectorArt(at:time,samplingPaint:false)!).map(\.position)
        }
        func key(_ point:PointRef,_ frame:Int,_ delta:Vec2) throws {
            try edit(.key(point:point,frame:frame,delta:delta))
        }

        let revision = vm.revision, undo = vm.history.undoStack.count
        for invalid in [-1,240,Int.max] {
            rejects("outside project clock: \(invalid)") { try key(corner,invalid,Vec2(9,0)) }
        }
        for q in [Vec2(.nan,0),Vec2(4097,0),Vec2(-4096.1,12),Vec2(0,.infinity)] {
            rejects("reject nonfinite/out-of-range") { try key(corner,60,q) }
        }
        rejects("no tangent masquerading as anchor") {
            try key(PointRef(shape:1,command:1,role:.controlIn),60,.zero)
        }
        check(vm.project == pristine && vm.revision == revision && vm.history.undoStack.count == undo,"invalid edits are atomic")
        try key(corner,60,Vec2(24,0))
        let first = vm.project, initial = row(first,corner)!
        check(initial.keys?.map(\.time) == [0,0.5] && initial.keys?.map(\.value) == [.zero,Vec2(24,0)],
              "first authored key seeds inherited frame zero")
        check(vm.revision == revision+1 && vm.history.undoStack.count == undo+1,"controller undo boundary")
        try key(corner,120,.zero)
        let one = vm.project
        let ids = row(one,corner)!.keys!.map(\.id)
        try key(corner,60,Vec2(16,0))
        check(row(vm.project,corner)!.keys!.map(\.id) == ids && row(vm.project,corner)!.keys![1].value == Vec2(16,0),
              "replace, don't duplicate, at the same tick")
        vm.undo(); check(vm.project == one,"undo restores full point metadata")
        try key(tip,35,Vec2(-4,4))
        try key(tip,36,Vec2(1,2))
        try key(tip,91,Vec2(-2,6))
        let two = vm.project
        check(row(two,tip)?.keys?.map(\.time) == [0,clock.seconds(35),clock.seconds(36),clock.seconds(91)],
              "adjacent 120-fps private keys remain distinct")
        check(two.layer(source.id) == pristine.layer(source.id) && two.layer(right) == pristine.layer(right) &&
              two.bones == pristine.bones && two.actions == pristine.actions && two.actionInstances == pristine.actionInstances,
              "no collateral changes to shared art, sibling, skeleton, action source or placements")
        check(two.layer(left)?.pointAnimation?.keys.map(\.time) == [0,clock.seconds(35),clock.seconds(36),0.5,clock.seconds(91),1],
              "compact union only, no frame sampling or duplicate coincident source keys")
        var refreshed = two; try refreshed.refreshRigReferences()
        check(refreshed == two,"no random IDs in periodic refresh")
        for subframe in 0...480 {
            let t = Double(subframe)/240.0
            let u = min(1,t)
            let r = 1-u
            let phase = u < 0.5 ? 4*u*u*u : 1-4*r*r*r
            let offset = 48*min(phase,1-phase)
            let src = coords(two,source.id,t), sibling = coords(two,right,t)
            let solo = coords(one,left,t), paired = coords(two,left,t)
            let actual = LinkedScenes.liveRigPointOffset(a,sourceLayer:source.id,point:corner,at:t,in:two)
            check(abs(src[cornerIndex].x - (134+6*phase)) < 1e-8 && sibling == src,"inherited source tempo \(t)")
            check(abs(paired[cornerIndex].x-(134+6*phase+offset)) < 1e-8 &&
                  paired[cornerIndex].distance(to:solo[cornerIndex]) < 1e-8 &&
                  actual?.distance(to:Vec2(offset,0)) ?? 1 < 1e-8,"second node cannot restart first node's curve \(t)")
            check(src.indices.allSatisfy { $0 == cornerIndex || $0 == tipIndex || paired[$0].distance(to:src[$0]) < 1e-8 },
                  "untouched nodes including Bézier handles retain the inherited clock")
        }
        for key in row(two,tip)!.keys! {
            check(coords(two,left,key.time)[tipIndex] == flat[tipIndex].position+key.value,"key endpoint exact")
        }
        rejects("static edit cannot silently destroy a timed row") { try edit(.offset(point:corner,delta:.zero)) }
        rejects("cannot delete another anchor's key") { try edit(.deleteKey(point:tip,id:ids[1])) }
        rejects("stale revision") {
            _ = try vm.editLocalReference(.rigPoint(a,sourceLayer:source.id,edit:.key(point:tip,frame:1,delta:.zero)),
                                          epoch:vm.documentEpoch,revision:revision)
        }
        check(two == vm.project,"failure preserves authored rows and geometry")
        try edit(.deleteKey(point:corner,id:ids[1]))
        check(row(vm.project,corner)?.keys?.map(\.id) == [ids.first!,ids.last!] && row(vm.project,tip) == row(two,tip),
              "delete one key only")
        try edit(.deleteKey(point:corner,id:ids[0]))
        try edit(.deleteKey(point:corner,id:ids[2]))
        check(row(vm.project,corner) == nil && row(vm.project,tip) == row(two,tip),"delete final zero key resumes follow")
        vm.undo(); vm.undo(); vm.undo()
        check(vm.project == two,"all timed keys restored")
        try edit(.followSource(point:tip))
        check(vm.project == one,"followSource removes just the second row and associated pose splits")
        vm.undo(); check(vm.project == two,"follow rollback")
        let pack = dir.appendingPathComponent("KeyedInstance.animuse-pack")
        try ProjectPack.save(two,audioURL:nil,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        check(reopened == two,"real archive preserves the sparse private keys and native poses")
        vm.project = reopened
        _ = try vm.editLocalReference(.releaseRig(a),epoch:vm.documentEpoch,revision:vm.revision)
        let detached = vm.project
        check(detached.layer(left)?.pointAnimation == reopened.layer(left)?.pointAnimation &&
              !detached.liveRigReadOnlyLayers.contains(left),"detach exposes original editable keyed geometry")
        vm.mutate(label:"Change source after detachment",coalesce:0) { p in
            try! p.layers[p.layerIndex(source.id)!].keyPoint(corner,to:Vec2(145,21),at:1,easing:.linear)
        }
        let later = vm.project
        check(later.layer(left) == detached.layer(left) && later.layer(right) != detached.layer(right),"detached copy stays still")
        for (name,scene) in [("pointAnimated",reopened),("pointAnimatedDetached",detached),("pointAnimatedLater",later)] {
            let folder = dir.appendingPathComponent(name,isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let html = HTMExport.encode(project:scene,audio:nil,options:.init(fps:120,everySourceFrame:true))
            try html.write(to:folder.appendingPathComponent("puppet.html"),atomically:true,encoding:.utf8)
            for frame in [0,30,35,36,45,60,75,91,120] {
                try StandaloneSVG.encode(scene,time:clock.seconds(frame)).write(to:folder.appendingPathComponent("\(frame).svg"))
            }
        }
        // The same lease follows source subdivisions, but not deletion or ambiguity.
        var moved = two
        _ = try ShapeStackEdit.apply(layerID:source.id,selection:[0],move:.front,in:&moved)
        _ = try VectorAuthoring.apply(layerID:source.id,shape:0,operation:.split(command:1,t:0.6),time:0,keyed:false,in:&moved)
        _ = try VectorAuthoring.apply(layerID:source.id,shape:1,operation:.split(command:1,t:0.3),time:0,keyed:false,in:&moved)
        try moved.refreshRigReferences(previous:two)
        check(row(moved,PointRef(shape:1,command:2,role:.anchor)) == row(two,corner) &&
              row(moved,PointRef(shape:0,command:2,role:.anchor)) == row(two,tip),"timed lease survives shape reorder and splits")
        var held = two
        held.layers[held.layerIndex(source.id)!].pointAnimation!.keys[0].hold = true
        try held.refreshRigReferences(previous:two)
        for f in [0,1,34,35,36,59,60,89,91,119,120,121] {
            let t = clock.seconds(f), x = f < 60 ? 134.0 : (f < 120 ? 158.0 : 140.0)
            check(coords(held,left,t)[cornerIndex] == Vec2(x,20),"source hold at \(f)")
        }
        var longHold = held
        try longHold.editRigReferencePoint(a,sourceLayer:source.id,edit:.key(point:tip,frame:180,delta:Vec2(8,6)))
        let edgeTime = Double(1).nextDown
        let drawn = coords(longHold,left,edgeTime)[tipIndex]-coords(longHold,source.id,edgeTime)[tipIndex]
        let sampled = LinkedScenes.liveRigPointOffset(a,sourceLayer:source.id,point:tip,at:edgeTime,in:longHold)
        check(sampled?.distance(to:drawn) ?? 1 < 1e-8 && drawn.x > 1,"one-ULP source hold readback agrees with native pose")
        var staticSource = pristine
        staticSource.layers[staticSource.layerIndex(source.id)!].pointAnimation = nil
        try staticSource.refreshRigReferences()
        try staticSource.editRigReferencePoint(a,sourceLayer:source.id,edit:.offset(point:corner,delta:Vec2(3,4)))
        try staticSource.editRigReferencePoint(a,sourceLayer:source.id,edit:.key(point:corner,frame:60,delta:Vec2(13,8)))
        check(coords(staticSource,left,0.25)[cornerIndex] == Vec2(142,26) &&
              row(staticSource,corner)?.keys?.first?.value == Vec2(3,4),"legacy static conversion on an unanimated original")
        var rational = pristine; try rational.setFrameRate(numerator:30000,denominator:1001)
        try rational.editRigReferencePoint(a,sourceLayer:source.id,edit:.key(point:corner,frame:17,delta:Vec2(7,5)))
        check(row(rational,corner)?.keys?.last?.time == 17017.0/30000.0,"exact rational 29.97 frame")
        let index = two.linkedSceneList.firstIndex { $0.groupID == a }!
        for mutation in 0...5 {
            var illegal = two
            var items = illegal.linkedSceneList[index].rigPointOverrideList
            switch mutation {
            case 0: items[0].keys![1].value = Vec2(4097,1)
            case 1: items[0].keys![1].time = 0
            case 2: items[0].keys![1].id = items[0].keys![0].id
            case 3: items[0].keys = []
            case 4: items[0].delta = Vec2(2,4)
            default: items[0].keys = (0...1024).map { .init(time:Double($0)/120,value:.zero) }
            }
            illegal.linkedScenes![index].rigPointOverrides = items
            rejects("invalid raw metadata \(mutation)") { try ProjectFile.validate(illegal) }
        }
        #if RIG_REF_RIPPLE
        var three = two
        try three.layers[three.layerIndex(source.id)!].keyPoint(corner,to:Vec2(136,26),at:clock.seconds(49),easing:.easeOut)
        try three.refreshRigReferences(previous:two)
        for original in [three,held,staticSource] {
            for (cut,amount) in [(28,9),(43,-9),(63,7),(81,-5),(35,2),(34,-4),(60,-1)] {
                vm.project = original
                let proposal = try vm.previewRipple(atFrame:cut,frames:amount)
                let replay = try vm.previewRipple(atFrame:cut,frames:amount)
                check(replay.output == proposal.output,"sparse point splice preview IDs deterministic")
                try vm.commitRipple(proposal,publishedMaster:nil)
                check(vm.project == proposal.output,"reviewed native splice exactly committed")
                for frame in 0..<(145+amount) {
                    let old = frame < cut ? frame : max(cut,frame-amount)
                    let expected = coords(original,left,clock.seconds(old))
                    let actual = coords(vm.project,left,clock.seconds(frame))
                    check(zip(actual,expected).allSatisfy { $0.distance(to:$1) < 1e-6 },
                          "insert/delete \(cut),\(amount) \(frame) → \(old) \(actual[cornerIndex]) vs \(expected[cornerIndex])")
                }
                vm.undo()
                check(vm.project == original,"undo splice restores private poses")
            }
        }
        #endif
    }
}
#endif
