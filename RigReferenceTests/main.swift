import Foundation

/// Native puppet reference oracle. No model, camera capture or user asset is
/// involved. Colors identify disjoint geometry and an actual embedded bitmap.
@main struct RigReferenceChecks {
    static var checks = 0
    static let visiblePNG = "iVBORw0KGgoAAAANSUhEUgAAAAwAAAAMCAYAAABWdVznAAAAGElEQVR4nGOUPnHnPwMJgIkUxaMaRpIGAGJjAtb1XCWNAAAAAElFTkSuQmCC"
    static let updatedPNG = "iVBORw0KGgoAAAANSUhEUgAAAAwAAAAMCAYAAABWdVznAAAAGElEQVR4nGP8+fHGfwYSABMpikc1jCQNALRBA9nrJuynAAAAAElFTkSuQmCC"
    static let unrelatedPNG = "iVBORw0KGgoAAAANSUhEUgAAAAwAAAAMCAYAAABWdVznAAAAGElEQVR4nGNc5fb6PwMJgIkUxaMaRpIGAKL7AvIuKA+5AAAAAElFTkSuQmCC"
    static let frames = [0,29,30,59,60,72,89,90,119,120,149,150,179,180,210]
    static let placeA = Vec2(205,17)
    static let placeB = Vec2(410,-18)

    struct Puppet {
        let group, body, wrist, driver, offRig, arm, patch, sw, shy, smile, dial, image, asset, privateAsset, clip: UUID
    }

    static func check(_ ok: Bool, _ text:String, line:Int = #line) {
        precondition(ok,"Rig reference \(line): \(text)")
        checks += 1
    }

    static func rejects(_ text:String, _ run:() throws -> Void) {
        do { try run(); preconditionFailure("Did not reject \(text)") }
        catch { checks += 1 }
    }

    static func vector(_ name:String, _ box:Rect, _ color:String, parent:UUID?, order:Int) -> Layer {
        let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(box))])
        return Layer(name:name,kind:.vector,parentID:parent,order:order,art:art,pivot:box.center,bounds:box)
    }

    static func linear(_ t:Double,_ value:Double) -> Keyframe {
        Keyframe(time:t,value:value,easing:.linear)
    }

    static func wristKeys(height:Double,clock:FrameClock) -> BoneAnimation {
        var keys = BoneAnimation()
        keys.x.keys = [linear(0,0),linear(clock.seconds(60),height),linear(clock.seconds(120),0)]
        return keys
    }

    static func make() throws -> (Project,Puppet) {
        var p = Project(name:"Puppet reference bench")
        p.fps = 120; p.duration = 2; p.loop = false
        p.canvasWidth = 620; p.canvasHeight = 224
        p.transparentBackground = false; p.backgroundHex = "#182437"
        let body = Bone(name:"Torso",head:Vec2(83,116),length:40)
        let wrist = Bone(name:"Forearm",parentID:body.id,head:Vec2(43,0),length:41)
        var driver = Bone(name:"Expression lever",head:Vec2(18,192),length:18)
        driver.anim.rotation.keys = [linear(0,0),linear(p.frameClock.seconds(119),0),linear(1,45)]
        let offRig = Bone(name:"Outside of source scope",head:Vec2(520,194),length:18)
        p.bones = [body,wrist,driver,offRig]

        var group = Layer(name:"Puppet source",kind:.group,order:10)
        let shell = vector("Body",Rect(minX:74,minY:82,maxX:148,maxY:182),"#283C6C",parent:group.id,order:1)
        let arm = vector("Pinned sleeve",Rect(minX:72,minY:116,maxX:161,maxY:136),"#E72F70",parent:group.id,order:2)
        var patch = vector("Weighted cuff",Rect(minX:102,minY:148,maxX:124,maxY:168),"#3B70E8",parent:group.id,order:3)
        patch.boundBoneIDs = [body.id,wrist.id]
        let mesh = patch.meshSpec()
        patch.weightOverrides = Dictionary(uniqueKeysWithValues:(0..<((mesh.columns+1)*(mesh.rows+1))).map {
            ($0,[body.id:0.25,wrist.id:0.75])
        })

        var sw = Layer(name:"Face switch",kind:.switchLayer,parentID:group.id,order:4)
        var shy = vector("Darling A",Rect(minX:130,minY:54,maxX:154,maxY:77),"#F0B625",parent:sw.id,order:1)
        var smile = vector("Darling B",Rect(minX:130,minY:54,maxX:154,maxY:77),"#76E747",parent:sw.id,order:2)
        for i in 0..<2 {
            if i == 0 { shy.boundBoneIDs = [body.id]; shy.bindingMode = .rigid }
            else { smile.boundBoneIDs = [body.id]; smile.bindingMode = .rigid }
        }
        sw.childIDs = [shy.id,smile.id]
        sw.anim.switchIndex.keys = [linear(0,0),linear(p.frameClock.seconds(72),1)]
        let dial = vector("Smart ribbon",Rect(minX:101,minY:87,maxX:120,maxY:100),"#B592EA",parent:group.id,order:5)

        let asset = Asset(name:"PRIVATE_SYNTHETIC_PNG",pngBase64:visiblePNG)
        let privateAsset = Asset(name:"UNUSED_PRIVATE_FIXTURE",pngBase64:unrelatedPNG)
        p.assets = [asset,privateAsset]
        let bitmapBox = Rect(minX:63,minY:54,maxX:83,maxY:74)
        let bitmap = Layer(name:"Bitmap crest",kind:.image,parentID:group.id,order:6,assetID:asset.id,
                           pivot:bitmapBox.center,bounds:bitmapBox)
        group.childIDs = [shell.id,arm.id,patch.id,sw.id,dial.id,bitmap.id]
        p.layers = [group,shell,arm,patch,sw,shy,smile,dial,bitmap]
        try PointRigEdit.apply(.points(shape:0,anchors:[0,3],binding:.pin(body.id)),layer:arm.id,in:&p)
        try PointRigEdit.apply(.points(shape:0,anchors:[1,2],binding:.pin(wrist.id)),layer:arm.id,in:&p)
        p.smartBones = [SmartBone(name:"Lift a ribbon",boneID:driver.id,
                                  targets:[SmartBoneTarget(kind:.layerY,targetID:dial.id,from:0,to:12)])]
        let clip = ActionClip(name:"Reach",duration:1,bones:[wrist.id:wristKeys(height:18,clock:p.frameClock)],layers:[:])
        try p.storeAction(clip)
        try p.linkAction(clipID:clip.id,name:clip.name,start:p.frameClock.seconds(30),duration:1)
        try ProjectFile.validate(p)
        return (p,Puppet(group:group.id,body:body.id,wrist:wrist.id,driver:driver.id,offRig:offRig.id,arm:arm.id,
                         patch:patch.id,sw:sw.id,shy:shy.id,smile:smile.id,dial:dial.id,image:bitmap.id,
                         asset:asset.id,privateAsset:privateAsset.id,clip:clip.id))
    }

    static func move(_ id:UUID,_ offset:Vec2,in p:inout Project) {
        let i = p.layerIndex(id)!
        p.layers[i].anim.x.keys = [linear(0,offset.x)]
        p.layers[i].anim.y.keys = [linear(0,offset.y)]
    }

    static func reviseSource(_ p:inout Project,_ f:Puppet, revision:Int) {
        let action = p.actions!.firstIndex(where:{$0.id == f.clip})!
        p.actions![action].bones[f.wrist] = wristKeys(height:revision == 1 ? 32 : 9,clock:p.frameClock)
        let placing = p.actionInstances!.firstIndex(where:{$0.clipID == f.clip})!
        p.actionInstances![placing].start = p.frameClock.seconds(revision == 1 ? 60 : 15)
        let sw = p.layerIndex(f.sw)!
        p.layers[sw].anim.switchIndex.keys[1].time = p.frameClock.seconds(revision == 1 ? 54 : 99)
        let arm = p.layerIndex(f.arm)!
        p.layers[arm].art!.shapes[0].fillHex = revision == 1 ? "#F68339" : "#35B983"
        p.assets[p.assets.firstIndex(where:{$0.id == f.asset})!].pngBase64 = revision == 1 ? updatedPNG : visiblePNG
        p.smartBones![0].targets[0].to = revision == 1 ? 18 : 6
    }

    /// Independent scalar trajectory: one second action follows a triangle.
    /// It is not extracted from Pose, HTMExport, or reference code.
    static func displacement(_ frame:Int, revision:Int) -> Double {
        let start = [30,60,15][revision]
        let q = frame - start
        if q < 0 || q >= 120 { return 0 }
        return [18,32,9][revision] * Double(min(q,120-q))/60
    }

    static func inspect(_ p:Project,_ f:Puppet,_ link:LinkedScene?, revision:Int) {
        func b(_ source:UUID) -> UUID { link.map { $0.bones[source]! } ?? source }
        func l(_ source:UUID) -> UUID { link.map { $0.layers[source]! } ?? source }
        let wrist = p.bone(b(f.wrist))!
        check(wrist.parentID == b(f.body),"remapped bone hierarchy")
        if let link {
            check(link.groupID != f.group && link.sourceLayerID == f.group,"separate source and wrapper")
            check(Set(link.bones.keys) == Set([f.body,f.wrist,f.driver]) && link.bones[f.offRig] == nil,
                  "only bound bones and Smart driver enter reference")
            check(Set(link.assets.keys) == Set([f.asset]) && link.assets[f.privateAsset] == nil,"no unused asset cloned")
            check(p.layer(l(f.image))?.assetID == link.assets[f.asset],"bitmap points only at its own asset")
        }
        let layerAsset = p.layer(l(f.image))!.assetID!
        let expectedPNG = revision == 1 ? updatedPNG : visiblePNG
        check(p.assets.first(where:{$0.id == layerAsset})?.pngBase64 == expectedPNG,"only the intended private bitmap is refreshed")
        let sleeve = p.layer(l(f.arm))!
        check(PointRigEdit.binding(sleeve,shape:0,anchor:0) == .pin(b(f.body)) &&
              PointRigEdit.binding(sleeve,shape:0,anchor:1) == .pin(b(f.wrist)) &&
              PointRigEdit.binding(sleeve,shape:0,anchor:2) == .pin(b(f.wrist)),
              "point slots reference scoped mapped bone IDs")
        let weights = p.layer(l(f.patch))!.weightOverrides!
        check(!weights.isEmpty && weights.values.allSatisfy { $0 == [b(f.body):0.25,b(f.wrist):0.75] },
              "painted weight dictionaries use mapped UUIDs, not source bones")
        for frame in frames {
            let t = p.frameClock.seconds(frame)
            let pose = Pose(project:p,time:t)
            let expected = Vec2(126 + displacement(frame,revision:revision),116)
            check(pose.boneHead(wrist).distance(to:expected) < 1e-6,"source action timing \(frame)")
            let threshold = [72,54,99][revision]
            check(pose.activeChild[l(f.sw)] == l(frame < threshold ? f.shy : f.smile),"mapped Switch holds \(frame)")
        }
    }

    static func render(_ name:String, p:Project, to dir:URL) throws {
        let spot = dir.appendingPathComponent(name,isDirectory:true)
        try FileManager.default.createDirectory(at:spot,withIntermediateDirectories:true)
        let html = HTMExport.encode(project:p,audio:nil,options:.init(fps:p.fps,everySourceFrame:true))
        check(!html.isEmpty && !html.contains("UNUSED_PRIVATE_FIXTURE") && !html.contains(unrelatedPNG),
              "exact HTML output omits unused private asset")
        try html.write(to:spot.appendingPathComponent("puppet.html"),atomically:true,encoding:.utf8)
        for frame in frames {
            let svg = try StandaloneSVG.encode(p,time:p.frameClock.seconds(frame))
            check(!String(decoding:svg,as:UTF8.self).contains(unrelatedPNG),"standalone uses visible raster only")
            try svg.write(to:spot.appendingPathComponent("\(frame).svg"))
        }
    }

    @MainActor static func main() throws {
        let dir = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var (p,f) = try make()
        inspect(p,f,nil,revision:0)
        try render("source",p:p,to:dir)
        #if !RIG_REF_FIXTURE_ONLY
        let a = try p.makeRigReference(to:f.group)
        let b = try p.makeRigReference(to:f.group)
        move(a,placeA,in:&p); move(b,placeB,in:&p)
        let aLink = p.liveRigReferences.first(where:{$0.groupID == a})!
        let bLink = p.liveRigReferences.first(where:{$0.groupID == b})!
        check(a != b && Set(aLink.layers.values).isDisjoint(with:bLink.layers.values) &&
              Set(aLink.bones.values).isDisjoint(with:bLink.bones.values),"two independent remap namespaces")
        check(p.actionInstanceList.count == 1 && aLink.actionPlayback?.instances.count == 1 &&
              bLink.actionPlayback?.instances.count == 1,"each instance has a virtual clip placement")
        inspect(p,f,aLink,revision:0); inspect(p,f,bLink,revision:0)
        try render("initial",p:p,to:dir)

        let original = p
        var history = History()
        history.record(current:original,time:0,label:"Update source",coalesce:0)
        reviseSource(&p,f,revision:1)
        try p.refreshRigReferences()
        let edited = p
        check(p.liveRigReferences.first(where:{$0.groupID == a})?.layers == aLink.layers &&
              p.liveRigReferences.first(where:{$0.groupID == b})?.bones == bLink.bones,"source refresh keeps identity")
        check(p.layer(a)?.anim == original.layer(a)?.anim && p.layer(b)?.anim == original.layer(b)?.anim,
              "source changes never overwrite instance placement")
        inspect(p,f,nil,revision:1); inspect(p,f,aLink,revision:1); inspect(p,f,bLink,revision:1)
        check(history.undo(current:edited,time:0)?.0 == original && history.redo(current:original,time:0)?.0 == edited,
              "one undo/redo for a complete source edit + refresh")
        let archived = dir.appendingPathComponent("reopened.animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:archived)
        p = try ProjectPack.load(Data(contentsOf:archived)).0
        check(p == edited,"project pack preserves both instance maps and native source keys")
        try render("updated",p:p,to:dir)

        try p.unlinkRigReference(b)
        check(p.liveRigReferences.count == 1 && p.liveRigReferences.first?.groupID == a &&
              p.actionInstanceList.count == 2,"unlink promotes just the detached action clone")
        try render("detachedBefore",p:p,to:dir)
        reviseSource(&p,f,revision:2)
        try p.refreshRigReferences()
        inspect(p,f,aLink,revision:2); inspect(p,f,bLink,revision:1)
        check(p.layer(a)?.anim == original.layer(a)?.anim && p.layer(b)?.anim == original.layer(b)?.anim,
              "detached and live wrappers retain local placement")
        try render("detachedAfter",p:p,to:dir)

        let safe = p
        rejects("link an existing reference") { _ = try p.makeRigReference(to:a) }
        check(p == safe,"scope failure cannot partially append a copy")
        var broken = p
        broken.layers.removeAll { $0.id == f.group || aLink.layers.keys.contains($0.id) }
        let missing = broken
        rejects("refresh a missing source") { try broken.refreshRigReferences() }
        check(broken == missing,"refresh failure is all-or-nothing")
        try controllerChecks()
        try rigOverrideChecks(to:dir)
        try layerOverrideChecks(to:dir)
        try discreteOverrideChecks(to:dir)
        try pointOverrideChecks(to:dir)
        try keyedPointChecks(to:dir)
        try handleOverrideChecks(to:dir)
        #if RIG_REF_RIPPLE
        try layerOverrideRippleChecks()
        #endif
        #if RIG_REF_COMPOSITE
        try compositeChecks(to:dir)
        #endif
        #endif
        print("PASS RigReferenceChecks: \(checks) assertions on real project, pose and export paths.")
    }
}
