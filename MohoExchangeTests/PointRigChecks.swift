import Foundation

private func pointRigRead(_ p:Project, _ id:UUID, frame:Int) -> VectorPointPose {
    let pose = Pose(project:p, time:p.frameClock.seconds(frame))
    return VectorPointPose(layer:pose.layerAt(id)!, pose:pose)!
}

private func saveRig(_ p:Project, _ name:String) throws -> Project {
    let file = work.appendingPathComponent(name+".animuse-pack")
    try ProjectPack.save(p,audioURL:nil,to:file)
    let q = try ProjectPack.load(Data(contentsOf:file)).0
    check(q == p); return q
}

/// Original study. A flexible tongue and a pinned upper tip share the
/// same mesh. The third (nearby) bone must never affect either one.
func pointRigChecks() throws {
    var p = Project(name:"色标 · Relay")
    p.canvasWidth=480; p.canvasHeight=270; p.fps=24; p.duration=1
    p.transparentBackground=false; p.backgroundHex="#09182B"
    var a = Bone(name:"向右",head:Vec2(45,49),length:60)
    var b = Bone(name:"向上",head:Vec2(350,180),length:40)
    var other = Bone(name:"不参与",head:Vec2(219,48),length:72)
    a.anim.x=track([(0,0),(23,92)])
    b.anim.y=track([(0,0),(23,-69)])
    other.anim.x=track([(0,0),(23,150)])
    p.bones=[a,b,other]
    func tile(_ x:Double,_ y:Double,_ color:String,_ slot:Int) -> VectorShape {
        let pts=[Vec2(x,y),Vec2(x+36,y),Vec2(x+36,y+32),Vec2(x,y+32)]
        var s=VectorShape(fillHex:color,commands:Shapes.polygon(pts))
        s.pointRig=Array(repeating:slot,count:s.commands.count)
        return s
    }
    var arc=VectorShape(fillHex:"#FFC347",commands:[
        .move(Vec2(36,192)),.cubic(c1:Vec2(65,132),c2:Vec2(135,132),to:Vec2(165,192)),
        .line(Vec2(165,225)),.line(Vec2(36,225)),.close])
    arc.pointRig=[-1,1,1,-1,-1]
    let art = VectorArt(shapes:[tile(36,34,"#ED466D",1),tile(350,181,"#27E5BC",-2),tile(210,34,"#5C88FE",-1),arc])
    var layer=Layer(name:"扇片",kind:.vector,art:art,pivot:Vec2(240,135),bounds:art.bounds,
                    boundBoneIDs:[b.id,a.id],bindingMode:.smooth)
    layer.flexibleBoneCount=1
    p.layers=[layer]
    try ProjectFile.validate(p)
    let url=work.appendingPathComponent("Relay.moho")
    let output=try MohoExchange.encode(p)
    check(!output.preview.notes.contains(where: { $0.contains("对应") }))
    try output.bytes.write(to:url)
    let source=try MohoExchange.load(url).project
    let q=try saveRig(source,"Relay")
    let i=q.layerIndex(layer.id)!
    check(q.layers[i].boundBoneIDs == [q.bones[1].id,q.bones[0].id])
    check(q.layers[i].flexibleBoneCount == 1 && q.layers[i].samplesVectorGeometry)
    // Rebuilding a curved closing segment may insert a second endpoint
    // before .close. It is the same anchored point, not a new binding.
    for (written,authored) in zip(q.layers[i].art!.shapes,art.shapes) {
        let slots=written.pointRig!, source=authored.pointRig!
        check(slots.prefix(source.count)==source[...])
        check(slots.dropFirst(source.count).allSatisfy { $0 == source[0] })
    }
    let receipt=MohoPreflight.inspect(q)
    check(receipt.counts["pointRigLayers"] == 1 && receipt.counts["flexiLayers"] == 1)
    check(receipt.summary.contains("逐点绑定") && receipt.summary.contains("柔性骨骼"))
    check(!receipt.summary.contains("扇片"))
    try JSONEncoder().encode(receipt).write(to:work.appendingPathComponent("Relay.receipt.json"))
    let unchanged=try MohoOverlay.preview(q,original:url)
    check(unchanged.output.bytes == output.bytes || unchanged.receipt.changedValues == 0)
    var background = q
    background.backgroundHex = "#204060"
    let solid = try MohoOverlay.preview(background,original:url)
    check(solid.receipt.changedValues == 3 && solid.output.preview.project.backgroundHex == "#204060")
    check(solid.output.preview.project.layers.map(\.id) == q.layers.map(\.id))
    background.transparentBackground = true
    let clear = try MohoOverlay.preview(background,original:url)
    check(clear.receipt.changedValues == 4 && clear.output.preview.project.transparentBackground)
    check(clear.output.preview.project.backgroundHex == "#20406000")
    let unchangedBytes = try Data(contentsOf:url)
    check(unchangedBytes == output.bytes)
    try saveHTML(p,"RelaySource")
    try saveHTML(q,"Relay")
    for f in 0..<24 {
        let sample=pointRigRead(q,layer.id,frame:f)
        let s=sample.posed.shapes
        near(firstAnchor(s[0]).x,36+4*Double(f)); near(firstAnchor(s[0]).y,34)
        near(firstAnchor(s[1]).x,350); near(firstAnchor(s[1]).y,181-3*Double(f))
        near(firstAnchor(s[2]).x,210); near(firstAnchor(s[2]).y,34)
        guard case .cubic(let c1,let c2,let anchor) = s[3].commands[1] else { fatalError("curve") }
        near(c1.x,65); near(c1.y,132); near(c2.x,135+4*Double(f)); near(c2.y,132)
        near(anchor.x,165+4*Double(f))
        let inverse = sample.localTarget(anchor,for:.init(shape:3,command:1,role:.anchor))!
        near(inverse.x,165); near(inverse.y,192)
    }
    var changed=q
    changed.bones[0].anim.x=track([(0,0),(23,46)])
    let overlay=try MohoOverlay.preview(changed,original:url)
    check(overlay.receipt.sampledFrames==24)
    let destination=work.appendingPathComponent("RelayEdit.moho")
    try overlay.output.bytes.write(to:destination)
    let revised=try MohoExchange.load(destination).project
    near(firstAnchor(pointRigRead(revised,layer.id,frame:23).posed.shapes[0]).x,82)
    try saveHTML(revised,"RelayEdit")
    _=try saveRig(revised,"RelayEdit")

    var fractional = q
    var inserted = Track(defaultValue:0)
    inserted.setKey(time:0,value:0,easing:.linear)
    inserted.setKey(time:7.5/24,value:18,easing:.linear)
    inserted.setKey(time:23.0/24,value:46,easing:.linear)
    fractional.bones[0].anim.x = inserted
    let sparse = try MohoOverlay.preview(fractional,original:url)
    let reopened = sparse.output.preview.project.bones[0].anim.x
    check(reopened.keys.count < 24)
    for frame in 0..<24 {
        let time = q.frameClock.seconds(frame)
        near(reopened.value(at:time),inserted.value(at:time))
    }

    // A real binding edit, *not* a transform on its pre-existing parent.
    // Include the seam in a multi-selection; only four native points change.
    var binding = q
    try PointRigEdit.apply(.points(shape:0,anchors:[0,1,2,3],binding:.pin(q.bones[1].id)),layer:layer.id,in:&binding)
    try PointRigEdit.apply(.points(shape:3,anchors:[1],binding:.free),layer:layer.id,in:&binding)
    try PointRigEdit.apply(.palette([q.bones[0].id]),layer:layer.id,in:&binding)
    let editRig = try MohoOverlay.preview(binding,original:url)
    check(editRig.receipt.changedValues == 6 && editRig.receipt.sampledFrames == 0 && editRig.receipt.changes.count == 1)
    check(editRig.receipt.changes.first?.contains("逐点绑定 5 处") == true)
    let rigURL = work.appendingPathComponent("RelayBound.moho")
    try editRig.output.bytes.write(to:rigURL)
    let round = try saveRig(MohoExchange.load(rigURL).project,"RelayBound")
    try saveHTML(binding,"RelayAuthored")
    try saveHTML(round,"RelayBound")
    try JSONEncoder().encode(editRig.receipt).write(to:work.appendingPathComponent("RelayBound.receipt.json"))
    for f in 0..<24 {
        let result = pointRigRead(round,layer.id,frame:f)
        let s = result.posed.shapes
        near(firstAnchor(s[0]).x,36); near(firstAnchor(s[0]).y,34-3*Double(f))
        near(firstAnchor(s[1]).x,350+4*Double(f)); near(firstAnchor(s[1]).y,181)
        near(firstAnchor(s[2]).x,210); near(firstAnchor(s[2]).y,34)
        guard case .cubic(_,let incoming,let anchor) = s[3].commands[1] else { fatalError("curve") }
        near(incoming.x,135); near(anchor.x,165)
        let before = PointEditing.points(in:pointRigRead(binding,layer.id,frame:f).canvas)
        let after = PointEditing.points(in:result.canvas)
        check(before.count == after.count)
        for (a,b) in zip(before,after) { near(a.position.distance(to:b.position),0) }
    }
    var detached = q
    try PointRigEdit.apply(.detach,layer:layer.id,in:&detached)
    let unbound = try MohoOverlay.preview(detached,original:url)
    check(unbound.output.preview.project.layer(layer.id)?.boundBoneIDs == [])
    for change in [PointRigEdit.Edit.points(shape:0,anchors:[0,0],binding:.free),
                   .points(shape:0,anchors:[4],binding:.free),.points(shape:0,anchors:[],binding:.free),
                   .points(shape:5,anchors:[0],binding:.free),.points(shape:1,anchors:[0],binding:.pin(UUID())),
                   .palette([]),.palette([q.bones[1].id,q.bones[1].id]),.palette([UUID()])] {
        var fail = q
        rejected { try PointRigEdit.apply(change,layer:layer.id,in:&fail) }
        check(fail == q)
    }
    var capacity = q
    let fill = (0..<60).map { Bone(name:"外部\($0)") }
    capacity.bones += fill
    let unchangedCapacity = capacity
    rejected { try PointRigEdit.apply(.palette(fill.map(\.id)),layer:layer.id,in:&capacity) }
    check(capacity == unchangedCapacity)
    var weighted = q
    weighted.layers[i].weightOverrides = [0:[q.bones[1].id:1]]
    rejected { try PointRigEdit.apply(.detach,layer:layer.id,in:&weighted) }
    var independent = q
    independent.layers[i].art!.shapes[0].commands[1] = .line(Vec2(80,30))
    rejected { _=try MohoOverlay.preview(independent,original:url) }
    let compound:[PathCommand] = [
        .move(Vec2(5,6)),.line(Vec2(8,9)),.cubic(c1:Vec2(8,2),c2:Vec2(9,1),to:Vec2(5,6)),.close,
        .move(Vec2(5,6)),.line(Vec2(8,9)),.line(Vec2(4,9)),.close]
    let seam = try PointRigEdit.targets(compound,[2])
    check(seam == [0,2,3])
    let distinct = try PointRigEdit.targets(compound,[4])
    check(distinct == [4,7])
    print("PASS W06 RelayBound: 5 native point parents + Flexi subset, 24/24 canvas poses and cubic controls after Moho overlay + pack reload; invalid edits atomic")
    for slot in [-3,2,Int.max] {
        var bad=q
        bad.layers[i].art!.shapes[0].pointRig![0]=slot
        rejected { try ProjectFile.validate(bad) }
    }
    var stale=q
    stale.layers[i].art!.shapes[0].pointRig![0]=0
    rejected { _=try MohoOverlay.preview(stale,original:url) }
    stale.layers[i].boundBoneIDs.swapAt(0,1)
    check(!stale.layers[i].hasPointRig)
    stale=q
    stale.layers[i].boundBoneIDs.removeFirst()
    check(!stale.layers[i].hasPointRig)
    stale=q
    stale.layers[i].bindingMode = .rigid
    check(!stale.layers[i].hasPointRig)
    stale=q
    stale.layers[i].flexibleBoneCount=3
    rejected { try ProjectFile.validate(stale) }
    var mutated = q.layers[i].art!.shapes[0]
    mutated.commands.removeLast()
    check(mutated.pointRig==nil)
    for subset:Any in ["1|1","-1","4","1||2",7] {
        var doc=try MohoExchange.prepared(output.bytes).1
        var groups=doc["layers"] as! [[String:Any]]
        var meshes=groups[0]["layers"] as! [[String:Any]]
        meshes[0]["flexi_bone_subset"]=subset; groups[0]["layers"]=meshes
        doc["layers"]=groups
        let bad=try MohoExchange.decode(JSONSerialization.data(withJSONObject:doc),name:"Test")
        check(bad.notes.contains(where: { $0.contains("柔性骨骼子集") }))
        let sample=pointRigRead(bad.project,layer.id,frame:23)
        near(firstAnchor(sample.posed.shapes[1]).y,181)
        near(firstAnchor(sample.posed.shapes[0]).x,128)
    }
    print("PASS Relay: pinned/flexible/detached + cubic handle split and inverse editing, 24 frames, pack/overlay/new file, invalid palettes and stale-slot guards")
}

/// Probe the actual course rig without exporting third-party artwork to QA.
/// The derivatives below live only in the disposable test sandbox.
func pointRigCourseChecks(_ root:URL) throws {
    for (name,layerName,bone,subset,expected) in [
        ("Kusi","hand 1",26,[26],[26,25]),
        ("combi","combi",1,[0],[0,1,2,3,4])
    ] {
        let url=root.appendingPathComponent(name+".moho")
        let input=try MohoExchange.load(url).project
        var p=try saveRig(input,"Private-"+name)
        let layer=p.layers.first { $0.kind == .vector && $0.name == layerName }!
        check(layer.hasPointRig)
        check(layer.flexibleBoneCount == subset.count)
        check(layer.boundBoneIDs == expected.map { p.bones[$0].id })
        if name == "Kusi" {
            for name in ["head ears","eyes","nose"] {
                let child=p.layers.first { $0.name==name }!
                check(child.boundBoneIDs == [p.bones[11].id])
            }
        }
        // Source shape 0 commands 1 and 2 are distinct, unshared anchor
        // indices in both pinned fixtures. The independent ZIP oracle checks
        // the exact native rows (12,11 and 266,267), not their local order.
        var edited = p
        let id = layer.id
        let chosen = name == "Kusi" ? 24 : 4
        let group = name == "Kusi" ? [25,26] : [2,0]
        try PointRigEdit.apply(.points(shape:0,anchors:[1],binding:.pin(p.bones[chosen].id)),layer:id,in:&edited)
        try PointRigEdit.apply(.points(shape:0,anchors:[2],binding:.free),layer:id,in:&edited)
        try PointRigEdit.apply(.palette(group.map { p.bones[$0].id }),layer:id,in:&edited)
        let proposed = try saveRig(edited,"Private-"+name+"-candidate")
        let rebind = try MohoOverlay.preview(proposed,original:url)
        check(rebind.receipt.changedValues == 3 && rebind.receipt.changes.count == 1)
        let destination = work.appendingPathComponent("Private-"+name+"-rebind.moho")
        try rebind.output.bytes.write(to:destination)
        let restored = try MohoExchange.load(destination).project
        let imported = restored.layer(id)!
        check(PointRigEdit.binding(imported,shape:0,anchor:1) == .pin(restored.bones[chosen].id))
        check(PointRigEdit.binding(imported,shape:0,anchor:2) == .free)
        check(PointRigEdit.flexibleIDs(imported) == group.map { restored.bones[$0].id })
        // Shared original point across multiple native contours. An edit
        // which changed just one local copy must not write over its siblings.
        var shared = p
        try PointRigEdit.apply(.points(shape:name == "Kusi" ? 0 : 1,anchors:[0],binding:.free),layer:id,in:&shared)
        do { _ = try MohoOverlay.preview(shared,original:url); fatalError("missed shared original") }
        catch MohoOverlay.Failure.sharedPoint {}
        print("PASS W06 actual \(name) original: pin + detach + subset -> 3 native values after pack and .moho reopen; divergent shared knot refused")
        let clean=try MohoExchange.encode(p)
        try clean.bytes.write(to:work.appendingPathComponent("Private-"+name+"-clean.moho"))
        check(!clean.preview.notes.contains(where:{ $0.contains("该轮廓的逐点绑定已移除") }),name)
        let cleanLayer=clean.preview.project.layer(layer.id)!
        check(cleanLayer.boundBoneIDs == expected.map { clean.preview.project.bones[$0].id })
        // A leaf-bone translation affects the designated family, not a
        // neighbouring pinned/flexible set on this very same vector layer.
        p.bones[bone].anim.x = track([(0,0),(23,48),(239,0)])
        let result=try MohoOverlay.preview(p,original:url)
        check(result.receipt.changes.count == 1 && result.receipt.sampledFrames==240)
        let edit=work.appendingPathComponent("Private-"+name+"-overlay.moho")
        try result.output.bytes.write(to:edit)
        let revised=try MohoExchange.load(edit).project
        var moving=0, still=0
        let start=pointRigRead(input,layer.id,frame:23)
        let moved=pointRigRead(revised,layer.id,frame:23)
        for (a,b) in zip(PointEditing.points(in:start.posed),PointEditing.points(in:moved.posed)) {
            let i=a.ref.command - (a.ref.role == .controlOut ? 1 : 0)
            let slot=layer.art!.shapes[a.ref.shape].pointRig![i]
            let affected = slot == -2 ? subset == [bone] : slot >= 0 && expected[slot] == bone
            let delta=b.position.distance(to:a.position)
            if affected { moving+=1; near(delta,48) }
            else { still+=1; near(delta,0) }
        }
        check(moving>0 && still>0)
        let receipt=MohoPreflight.inspect(p)
        check(receipt.counts["pointRigLayers"]! > 0 && receipt.counts["flexiLayers"]!>0)
        print("PASS course \(name): selected \(subset), whole palette \(expected); \(moving) points/handles moved 48px, \(still) stayed fixed; 240-frame bone overlay and pack")
    }
}
