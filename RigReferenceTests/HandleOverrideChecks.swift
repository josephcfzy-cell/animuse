import Foundation

#if !RIG_REF_FIXTURE_ONLY
extension RigReferenceChecks {
    /// C1, C2 and an endpoint on one cubic; a fourth channel edits a
    /// quadratic on its own cadence. X(t) is affine for the pixel oracle.
    @MainActor static func handleOverrideChecks(to dir:URL) throws {
        var (base,f) = try make()
        let clock = base.frameClock
        let mouth = VectorShape(fillHex:"#E153FF",commands:[
            .move(Vec2(10,79)),.line(Vec2(10,41)),
            .cubic(c1:Vec2(36,41),c2:Vec2(62,41),to:Vec2(88,41)),
            .line(Vec2(88,79)),.close
        ])
        let brow = VectorShape(fillHex:"#FFBA4D",commands:[
            .move(Vec2(104,78)),.line(Vec2(104,40)),
            .quad(control:Vec2(145,40),to:Vec2(186,40)),.line(Vec2(186,78)),.close
        ])
        let art = VectorArt(shapes:[mouth,brow])
        var actor = Layer(name:"Expression",kind:.vector,parentID:f.group,order:19,
                          art:art,pivot:art.bounds.center,bounds:art.bounds)
        actor.boundBoneIDs = [f.body]; actor.bindingMode = .rigid
        let c1 = PointRef(shape:0,command:2,role:.controlOut)
        let c2 = PointRef(shape:0,command:2,role:.controlIn)
        let anchor = PointRef(shape:0,command:2,role:.anchor)
        let quad = PointRef(shape:1,command:2,role:.controlIn)
        try actor.capturePointKey(at:0,easing:.easeInOut)
        try actor.keyPoint(c1,to:Vec2(36,49),at:1)
        try actor.keyPoint(c2,to:Vec2(62,35),at:1)
        try actor.keyPoint(quad,to:Vec2(145,50),at:1)
        base.layers.append(actor)
        base.layers[base.layerIndex(f.group)!].childIDs.append(actor.id)
        let vm = AppModel(); vm.project = base
        let a = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        let b = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        vm.mutate(label:"Place A",coalesce:0) { move(a,placeA,in:&$0) }
        vm.mutate(label:"Place B",coalesce:0) { move(b,placeB,in:&$0) }
        let pristine = vm.project
        let left = pristine.liveRigReferences.first { $0.groupID == a }!.layers[actor.id]!
        let right = pristine.liveRigReferences.first { $0.groupID == b }!.layers[actor.id]!
        func edit(_ request:LinkedScenes.LiveRigPointEdit) throws {
            _ = try vm.editLocalReference(.rigPoint(a,sourceLayer:actor.id,edit:request),
                                          epoch:vm.documentEpoch,revision:vm.revision)
        }
        func row(_ p:Project,_ point:PointRef) -> LinkedScene.RigPointOverride? {
            LinkedScenes.liveRigPointOffsets(a,sourceLayer:actor.id,in:p).first { $0.point == point }?.control
        }
        func values(_ p:Project,_ id:UUID,_ t:Double) -> [PointRef:Vec2] {
            let art = p.layer(id)!.vectorArt(at:t,samplingPaint:false)!
            return Dictionary(uniqueKeysWithValues:PointEditing.points(in:art).map { ($0.ref,$0.position) })
        }
        let choices = LinkedScenes.editableLiveRigPoints(actor)
        check(choices == PointEditing.points(in:art),"inspector offers exactly the valid controls, including C1/C2")
        let prior = vm.revision, history = vm.history.undoStack.count
        for point in [PointRef(shape:1,command:2,role:.controlOut), // no second control on Q
                      PointRef(shape:0,command:0,role:.controlIn),
                      PointRef(shape:1,command:4,role:.controlOut),
                      PointRef(shape:0,command:1,role:.controlOut),
                      PointRef(shape:1,command:Int.min,role:.controlOut)] {
            rejects("no synthetic handle: \(point)") { try edit(.key(point:point,frame:18,delta:Vec2(0,-18))) }
        }
        check(pristine == vm.project && prior == vm.revision && history == vm.history.undoStack.count,"invalid roles atomic")
        let sketch = LiveRigPointPreview(project:pristine,wrapper:a,sourceLayer:actor.id,point:c1,frame:60,delta:.zero)!
        let drag = sketch.drag(Vec2(0,-48),scale:2)
        check(sketch.origin == Vec2(36,45) && drag == Vec2(0,-24) &&
              sketch.drag(Vec2(9000,0),scale:1) == Vec2(4096,0),"drag inverts display scale on source pose, not rest art")
        let proposed = sketch.proposed(drag)
        check(vm.project == pristine,"draft cannot change live source or instance")
        try edit(.key(point:c1,frame:60,delta:drag))
        let first = vm.project
        check(first.layer(left)?.vectorArt(at:0.5)?.shapes[0] == proposed &&
              vm.revision == prior+1 && vm.history.undoStack.count == history+1,"draft equals committed pose in one undo")
        vm.undo(); check(vm.project == pristine,"undo first handle key")
        vm.redo(); check(vm.project == first,"redo first handle key")
        try edit(.key(point:c1,frame:120,delta:.zero))
        try edit(.key(point:c2,frame:30,delta:Vec2(0,22)))
        try edit(.key(point:c2,frame:120,delta:.zero))
        try edit(.offset(point:anchor,delta:Vec2(0,3)))
        try edit(.offset(point:quad,delta:Vec2(0,6)))
        try edit(.key(point:quad,frame:60,delta:Vec2(0,-24)))
        try edit(.key(point:quad,frame:120,delta:.zero))
        let live = vm.project
        check(row(live,quad)?.keys?.first?.value == Vec2(0,6),"fixed quadratic delta seeds its new key track")
        check(row(live,anchor)?.keys == nil && row(live,anchor)?.delta == Vec2(0,3),"same-command anchor stays independent")
        check(live.layer(actor.id) == pristine.layer(actor.id) && live.layer(right) == pristine.layer(right) &&
              live.bones == pristine.bones && live.actionList == pristine.actionList &&
              live.actionInstanceList == pristine.actionInstanceList,"source, sibling, bones and actions remain exact")
        let keys = row(live,c1)!.keys!
        rejects("cannot delete outgoing handle via incoming handle") { try edit(.deleteKey(point:c2,id:keys[1].id)) }
        try edit(.deleteKey(point:c1,id:keys[1].id))
        check(row(vm.project,c1)?.keys?.map(\.id) == [keys[0].id,keys[2].id] &&
              row(vm.project,c2) == row(live,c2),"one key, one side only")
        vm.undo()
        try edit(.followSource(point:c2))
        check(row(vm.project,c2) == nil && row(vm.project,c1) == row(live,c1) &&
              row(vm.project,anchor) == row(live,anchor) && row(vm.project,quad) == row(live,quad),"follow one handle only")
        vm.undo(); check(vm.project == live,"undo delete/follow restores exact authored keys")
        let old = LiveRigPointPreview(project:live,wrapper:a,sourceLayer:actor.id,point:c1,frame:60,delta:drag)!
        check(old.proposed(drag) == old.instance && old.proposed(.zero).commands[2] ==
              .cubic(c1:old.origin,c2:values(live,left,0.5)[c2]!,to:Vec2(88,44)),
              "preview never doubles a previous offset or moves the paired handle")
        for n in 0...360 {
            let t = Double(n)/240, u = min(1,t), v = 1-u
            let phase = u < 0.5 ? 4*u*u*u : 1-4*v*v*v
            let out = -48 * min(phase,1-phase)
            let incoming = phase <= 1.0/16 ? 22 * 16 * phase : 22 * (1-phase)*16/15
            let q = phase < 0.5 ? 6-60*phase : -48*(1-phase)
            let leftPoints = values(live,left,t), original = values(live,actor.id,t)
            check(values(live,right,t) == original,"sibling preserves source pose \(n)")
            let truth:[PointRef:Vec2] = [
                c1:Vec2(36,41+8*phase+out), c2:Vec2(62,41-6*phase+incoming),
                quad:Vec2(145,40+10*phase+q), anchor:Vec2(88,44)
            ]
            for (ref,x) in truth {
                let offset = LinkedScenes.liveRigPointOffset(a,sourceLayer:actor.id,point:ref,at:t,in:live)!
                check(leftPoints[ref]!.distance(to:x) < 1e-8 && (original[ref]!+offset).distance(to:x) < 1e-8,
                      "independent keyed \(ref), exact readback at \(t)")
            }
            check(original.keys.allSatisfy { truth[$0] != nil || leftPoints[$0] == original[$0] },
                  "all non-selected points stay fixed")
        }
        let shifted = PointRef(shape:1,command:3,role:.controlOut)
        var moved = live
        _ = try ShapeStackEdit.apply(layerID:actor.id,selection:[0],move:.front,in:&moved)
        _ = try VectorAuthoring.apply(layerID:actor.id,shape:1,operation:.split(command:1,t:0.35),time:0,keyed:false,in:&moved)
        try moved.refreshRigReferences(previous:live)
        check(row(moved,shifted) == row(live,c1) && values(moved,left,0.5)[shifted] == Vec2(36,21),
              "unrelated subdivision and reorder remap the directed segment, including timed keys")
        let shiftedIn = PointRef(shape:1,command:3,role:.controlIn)
        try moved.editRigReferencePoint(a,sourceLayer:actor.id,edit:.key(point:shifted,frame:60,delta:Vec2(8,-19)))
        check(row(moved,shifted)!.id == row(live,c1)!.id && row(moved,shiftedIn) == row(live,c2) &&
              values(moved,left,0.5)[shifted] == Vec2(44,26),"editing the reindexed handle retains ownership")
        for shape in 0...1 {
            var cut = live
            rejects("splitting occupied curve must not transfer handles to child \(shape)") {
                _ = try VectorAuthoring.apply(layerID:actor.id,shape:shape,operation:.split(command:2,t:0.52),time:0,keyed:false,in:&cut)
            }
            check(cut == live,"selected-segment split refuses atomically")
        }
        for mode in 0...3 {
            let priorRevision = vm.revision
            vm.mutate(label:"Invalidate selected segment",coalesce:0) { p in
                let i = p.layerIndex(actor.id)!
                p.layers[i].pointAnimation = nil
                var shapes = art.shapes
                switch mode {
                case 0: shapes.append(mouth)
                case 1: shapes[0].commands[2] = .quad(control:Vec2(46,40),to:Vec2(88,41))
                case 2: shapes[0].commands[1] = .line(Vec2(11,41))
                default: shapes[0].commands.insert(.cubic(c1:Vec2(11,40),c2:Vec2(32,40),to:Vec2(88,41)),at:2)
                }
                p.layers[i].art = VectorArt(shapes:shapes)
            }
            check(vm.project == live && vm.revision == priorRevision,"ambiguous/changed segment rollback \(mode)")
        }
        var repeated = actor
        repeated.pointAnimation = nil
        repeated.art = VectorArt(shapes:[VectorShape(fillHex:"#FEDCBA",commands:[
            .move(Vec2(0,15)),.cubic(c1:Vec2(10,0),c2:Vec2(20,0),to:Vec2(30,15)),
            .cubic(c1:Vec2(20,30),c2:Vec2(10,30),to:Vec2(0,15)),.close
        ])])
        let seam = LinkedScenes.editableLiveRigPoints(repeated).map(\.ref)
        check(seam.contains(c1) && seam.contains(c2) && !seam.contains(anchor),
              "a closed seam can own distinct cubic handles without inventing an independent welded endpoint")

        let archive = dir.appendingPathComponent("ExpressionHandles.animuse-pack")
        try ProjectPack.save(live,audioURL:nil,to:archive)
        let reopened = try ProjectPack.load(Data(contentsOf:archive)).0
        check(reopened == live,"exact reopen for anchors, cubic handles and quad control")
        try handleArchiveChecks(anchor:row(live,anchor)!.address, c1:row(live,c1)!.address, quad:row(live,quad)!.address)
        vm.project = reopened
        _ = try vm.editLocalReference(.releaseRig(a),epoch:vm.documentEpoch,revision:vm.revision)
        let detached = vm.project
        check(detached.layer(left)?.pointAnimation == reopened.layer(left)?.pointAnimation &&
              detached.layer(left)?.art == reopened.layer(left)?.art,"detach retains editable sparse Bézier animation")
        vm.mutate(label:"Retouch source handles",coalesce:0) { p in
            let i = p.layerIndex(actor.id)!
            try! p.layers[i].keyPoint(c2,to:Vec2(62,57),at:1)
            try! p.layers[i].keyPoint(quad,to:Vec2(145,28),at:1)
        }
        let later = vm.project
        check(values(later,left,1) == values(detached,left,1) &&
              values(later,right,1)[c2] == Vec2(62,57) && values(later,right,1)[quad] == Vec2(145,28),
              "subsequent edits affect only the source and linked sibling")
        for (name,scene) in [("handles",reopened),("handlesDetached",detached),("handlesLater",later)] {
            let folder = dir.appendingPathComponent(name,isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let html = HTMExport.encode(project:scene,audio:nil,options:.init(fps:120,everySourceFrame:true))
            try html.write(to:folder.appendingPathComponent("puppet.html"),atomically:true,encoding:.utf8)
            for frame in [0,15,30,45,60,75,90,105,120] {
                try StandaloneSVG.encode(scene,time:clock.seconds(frame)).write(to:folder.appendingPathComponent("\(frame).svg"))
            }
        }

        #if RIG_REF_RIPPLE
        for (cut,amount) in [(27,9),(56,-8),(60,-1),(90,12)] {
            vm.project = reopened
            let preview = try vm.previewRipple(atFrame:cut,frames:amount)
            try vm.commitRipple(preview,publishedMaster:nil)
            for frame in 0..<(144+amount) {
                let old = frame < cut ? frame : max(cut,frame-amount)
                let expected = values(reopened,left,clock.seconds(old))
                let edited = values(vm.project,left,clock.seconds(frame))
                check(expected.keys.allSatisfy { expected[$0]!.distance(to:edited[$0]!) < 1e-6 },
                      "joint C1/C2/quad splice \(cut) \(amount) \(frame)")
            }
            vm.undo(); check(vm.project == reopened,"one undo restores pre-splice handle poses")
        }
        #endif
        try savedHandleChecks(mouth:mouth,point:c1,dir:dir)
    }

    private static func handleArchiveChecks(anchor:LinkedScenes.RigPointAddress,c1:LinkedScenes.RigPointAddress,
                                            quad:LinkedScenes.RigPointAddress) throws {
        typealias Address = LinkedScenes.RigPointAddress
        struct OldAddress:Codable { let contour:[Address.Knot]; let anchor:Vec2 }
        let enc = JSONEncoder(), dec = JSONDecoder()
        let old = try dec.decode(OldAddress.self,from:enc.encode(anchor))
        let restored = try dec.decode(Address.self,from:enc.encode(old))
        check(restored == anchor,"old anchor wire remains round-trip compatible")
        rejects("old decoder cannot treat a handle as an anchor") {
            _ = try dec.decode(OldAddress.self,from:enc.encode(c1))
        }
        var data = try JSONSerialization.jsonObject(with:enc.encode(c1)) as! [String:Any]
        data["anchor"] = ["x":88,"y":41]
        rejects("ambiguous anchor + control address") {
            _ = try dec.decode(Address.self,from:JSONSerialization.data(withJSONObject:data))
        }
        for index in [Int.min,0,1,2,4,Int.max] {
            let bad = Address(contour:quad.contour,target:.controlOut(index))
            rejects("Q never has a controlOut \(index)") { _ = try dec.decode(Address.self,from:enc.encode(bad)) }
        }
    }

    private static func savedHandleChecks(mouth:VectorShape,point:PointRef,dir:URL) throws {
        var host = Project(name:"Saved take")
        host.canvasWidth = 220; host.canvasHeight = 100; host.duration = 2; host.fps = 24
        var actor = host
        let bone = Bone(name:"Jaw",head:Vec2(84,42),length:16)
        var root = Layer(name:"Performer",kind:.group)
        let art = VectorArt(shapes:[mouth])
        let child = Layer(name:"Smile",kind:.vector,parentID:root.id,order:1,art:art,bounds:art.bounds,
                          boundBoneIDs:[bone.id],bindingMode:.rigid)
        root.childIDs = [child.id]; actor.layers = [root,child]; actor.bones = [bone]
        let library = DocumentLibrary(directory:dir.appendingPathComponent("ActorLibrary"))
        let doc = DocumentLibrary.draft(name:"Rig"), take = DocumentLibrary.draft(name:"Shot")
        try library.save(actor,to:doc)
        host = try ReferenceShelf.perform(.attach(doc.id,root.id),host:host,hostID:take.id,library:library).project
        let shelf = host.fileLinkedSceneList.first!, cached = shelf.layers[child.id]!
        let a = try host.makeRigReference(to:shelf.groupID)
        let copy = host.liveRigReferences.first!.layers[cached]!
        try host.editRigReferencePoint(a,sourceLayer:cached,edit:.key(point:point,frame:12,delta:Vec2(0,-13)))
        actor.layers[1].art!.shapes[0].commands[2] = .cubic(c1:Vec2(38,45),c2:Vec2(60,35),to:Vec2(88,41))
        try library.save(actor,to:doc)
        let revised = try ReferenceShelf.perform(.refresh(shelf.id,reset:false),host:host,hostID:take.id,library:library).project
        let art2 = revised.layer(copy)!.vectorArt(at:0.5)!
        check(art2.shapes[0].commands[2] == .cubic(c1:Vec2(38,32),c2:Vec2(60,35),to:Vec2(88,41)),
              "upstream tangent edits flow through an on-disk performance without replacing the private offset")
        _ = try VectorAuthoring.apply(layerID:child.id,shape:0,operation:.split(command:2,t:0.35),time:0,keyed:false,in:&actor)
        try library.save(actor,to:doc)
        var candidate = revised
        rejects("saved-rig refresh refuses a redefined controlled segment") {
            try LinkedScenes.refresh(shelf.id,source:actor,hostID:take.id,in:&candidate)
        }
        check(candidate == revised,"failed external refresh leaves entire take intact")
        try library.delete(id:doc.id)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(revised))
        check(reopened == revised,"cached actor control works without external library")
    }
}
#endif
