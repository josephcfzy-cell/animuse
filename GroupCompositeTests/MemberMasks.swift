import Foundation

func memberMaskProof() throws {
    var p = Project(name:"联动遮片 · 层序练习")
    p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24; p.transparentBackground = true
    var group = Layer(name:"联动",kind:.group,order:1)
    group.isolatedGroup = true
    p.layers = [group]
    @discardableResult func add(_ name:String,_ x:Double,_ end:Double,_ color:String = "#FFFFFF",
                                _ y:Double = 0,_ bottom:Double = 96) -> UUID {
        var item = rect(name,x,end,p.layers.count+1,color,visible:true,top:y,bottom:bottom)
        item.parentID = group.id
        p.layers[0].childIDs.append(item.id)
        p.layers.append(item)
        return item.id
    }
    let first = add("先画",0,160,"#FF00FF",0,16)
    let a = add("游动",8,88)
    p.layers[2].anim.x.setKey(time:0,value:0,easing:.linear)
    p.layers[2].anim.x.setKey(time:0.5,value:16)
    let red = add("红",0,160,"#FF0000",16,32)
    let b = add("缺口",32,56)
    p.layers[4].anim.opacity.setKey(time:0,value:0.5)
    let green = add("绿",0,160,"#00FF00",32,48)
    let c = add("补片",110,144)
    let blue = add("蓝",0,160,"#0000FF",48,64)
    let d = add("清空重置",124,156)
    let exempt = add("例外",0,160,"#FFFF00",80,96)
    let local = rect("私有遮片",48,124,99)
    p.layers.append(local)
    try MaskStackEdit.apply(.set(target:blue,entries:[.init(source:local.id)]),in:&p)

    let old = p
    let plain = try JSONEncoder().encode(p)
    precondition(!String(decoding:plain,as:UTF8.self).contains("\"memberMask\""))
    let decoded = try ProjectFile.decode(plain)
    precondition(decoded == p)
    let policy = MemberMask(seed:.hide,rules:[
        .init(child:a,role:.addHidden), .init(child:b,role:.subtract),
        .init(child:c,role:.addHidden), .init(child:d,role:.replaceHidden), .init(child:exempt,role:.skip)])
    var history = History()
    history.record(current:p,time:0,label:"联动组蒙版")
    try GroupCompositeEdit.routeMask(target:group.id,policy:policy,in:&p)
    let linked = p
    precondition(history.undo(current:p,time:0)?.0 == old && history.redo(current:old,time:0)?.0 == linked)
    let rows = Dictionary(uniqueKeysWithValues:p.renderOrder.map { ($0.id,$0) })
    precondition(rows[first]?.visible == false && rows[a]?.visible == false && p.layer(a)?.visible == true)
    precondition(rows[red]?.maskStencils.map(\.source) == [a])
    precondition(rows[green]?.maskStencils.map(\.source) == [a,b])
    precondition(rows[blue]?.maskStencils.map(\.source) == [a,b,c,local.id])
    precondition(rows[blue]?.maskStencils.last?.operation == .intersect && p.layer(blue)?.maskStencils == old.layer(blue)?.maskStencils)
    precondition(rows[exempt] == old.layer(exempt))
    expectFailure { try release(group.id,&p) }
    expectFailure { try MaskStackEdit.apply(.set(target:a,entries:[.init(source:local.id)]),in:&p) }
    expectFailure { try GroupCompositeEdit.routeMask(target:group.id,policy:policy,in:&p) }
    expectFailure { try GroupCompositeEdit.routeMask(target:group.id,policy:.init(seed:.stack,rules:[]),in:&p) }
    for id in [a,local.id,UUID(),group.id] {
        var invalid = policy; invalid.rules.append(.init(child:id,role:.skip))
        expectFailure { try GroupCompositeEdit.routeMask(target:group.id,policy:invalid,in:&p) }
        var corrupt = p
        corrupt.layers[0].memberMask = invalid
        expectFailure { _ = try ProjectFile.decode(JSONEncoder().encode(corrupt)) }
        precondition(p == linked)
    }
    try GroupCompositeEdit.routeMask(target:group.id,policy:nil,in:&p)
    precondition(p == old)
    p = linked
    // A new pass-through group added AFTER approval inherits the mask.
    // A nested isolated group receives it once as a complete surface.
    var branch = Layer(name:"后加入的文件夹",kind:.group,parentID:group.id,order:11)
    var inner = Layer(name:"子隔离",kind:.group,parentID:branch.id,order:12)
    inner.isolatedGroup = true
    var magenta = rect("嵌套",0,160,13,"#FF00FF",visible:true,top:64,bottom:80)
    magenta.parentID = inner.id
    inner.childIDs = [magenta.id]; branch.childIDs = [inner.id]
    p.layers[0].childIDs.append(branch.id)
    p.layers += [branch,inner,magenta]
    let spans = try GroupCompositeEdit.spans(p,order:p.renderOrder)
    precondition(spans.first { $0.layer.id == inner.id }?.layer.maskStencils == [.init(source:d)])
    precondition(p.renderOrder.first { $0.id == magenta.id }?.maskStencils.isEmpty == true)
    try save(p,"member-hide",frames:[0,6,12])
    let nested = p
    var clip = Clipboard(); clip.layers = p.layers
    var pasted = Project()
    let ids = Clipboard.paste(clip,into:&pasted,layerOffset:.zero,boneOffset:.zero)
    precondition(ids.count == p.layers.count)
    try ProjectFile.validate(pasted)
    let newGroup = pasted.layers.first { $0.name == group.name }!
    precondition(newGroup.memberMask?.rules.count == 5)
    precondition(newGroup.memberMask!.rules.allSatisfy { pasted.layer($0.child)?.parentID == newGroup.id && p.layer($0.child) == nil })
    p.layers[2].order = 4; p.layers[3].order = 3
    precondition(p.renderOrder.first { $0.id == red }?.visible == false)
    try save(p,"member-moved")
    p = nested
    p.removeLayer(a)
    try ProjectFile.validate(p)
    precondition(p.layers[0].memberMask?.sources.contains(a) == false && p.renderOrder.first { $0.id == green }?.visible == false)
    p = old
    var visible = policy
    visible.rules[0].role = .add
    visible.rules[3].role = .replace
    try GroupCompositeEdit.routeMask(target:group.id,policy:visible,in:&p)
    try save(p,"member-visible")
    p = old
    var reveal = policy
    reveal.seed = .reveal
    try GroupCompositeEdit.routeMask(target:group.id,policy:reveal,in:&p)
    precondition(p.renderOrder.first { $0.id == red }?.maskStencils.isEmpty == true)
    try save(p,"member-reveal")
    p = old
    try MaskStackEdit.apply(.set(target:group.id,entries:[.init(source:local.id,opacity:0.5)]),in:&p)
    let seeded = p
    let stack = MemberMask(seed:.stack,rules:[.init(child:a,role:.skip),.init(child:exempt,role:.skip)])
    try GroupCompositeEdit.routeMask(target:group.id,policy:stack,in:&p)
    precondition(p.layer(group.id)?.maskStencils == seeded.layer(group.id)?.maskStencils)
    let actual = try GroupCompositeEdit.spans(p,order:p.renderOrder)
    precondition(actual.first?.layer.maskStencils.isEmpty == true)
    expectFailure { try MaskStackEdit.apply(.clear(target:group.id),in:&p) }
    expectFailure { try GroupCompositeEdit.distributeMask(target:group.id,exempt:[exempt],in:&p) }
    try GroupCompositeEdit.routeMask(target:group.id,policy:nil,in:&p)
    precondition(p == seeded)
    // One receiver, a half-alpha external matte and an exempt window sill.
    p = old
    for id in [first,a,b,c,d,green,blue] { p.removeLayer(id) }
    try MaskStackEdit.apply(.set(target:group.id,entries:[.init(source:local.id,opacity:0.5)]),in:&p)
    try GroupCompositeEdit.routeMask(target:group.id,policy:.init(seed:.stack,rules:[.init(child:exempt,role:.skip)]),in:&p)
    try save(p,"member-stack")
    // Keep both unions, even when neither side can be reduced to factors.
    p = old
    try MaskStackEdit.apply(.set(target:blue,entries:[.init(source:local.id),.init(source:first)]),in:&p)
    let doubleUnion = p
    try GroupCompositeEdit.routeMask(target:group.id,policy:policy,in:&p)
    let nodes = p.renderOrder.first { $0.id == blue }!.maskStencils
    precondition(nodes.map(\.source) == [a,b,c,local.id,first] && nodes.map(\.shaderOperation) == [0,1,0,3,0])
    precondition(p.layer(blue) == doubleUnion.layer(blue))
    try GroupCompositeEdit.routeMask(target:group.id,policy:nil,in:&p)
    precondition(p == doubleUnion)
    p = old
    var nine = MemberMask(seed:.hide,rules:[])
    for i in 0..<9 { nine.rules.append(.init(child:add("叠\(i)",0,80),role:.addHidden)) }
    let before = p
    expectFailure { try GroupCompositeEdit.routeMask(target:group.id,policy:nine,in:&p) }
    precondition(p == before)
    print("PASS live masks: 3 seeds, 6 roles, future nested receiver, local intersection, reordered/removed source, paste IDs, rollback, legacy decode, reopen, undo/redo")
}

/// 24-frame time-varying brush, with alpha on both sides of the product.
/// A single flattened union would incorrectly reveal the fourth matte.
func fillMaskProof() throws {
    var p = Project(name:"灯影 · 两道窗")
    p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24; p.transparentBackground = true
    var a = rect("左扇",16,60,1,"#5847FF",visible:true)
    var b = rect("右扇",100,144,2,"#ACE5AB",visible:true)
    let content = rect("日光",0,160,3,"#FF0000",visible:true)
    var c = rect("格一",12,44,4)
    let d = rect("格二",56,112,5)
    func ink(_ layer:inout Layer) {
        var shape = layer.art!.shapes[0]
        shape.strokeHex = "#3ABB44"; shape.strokeWidth = 12
        layer.art = VectorArt(shapes:[shape]); layer.bounds = layer.art!.bounds
    }
    ink(&a); ink(&b); ink(&c)
    try a.setInkKey(shape:0,time:0,widthScale:1)
    try a.setInkKey(shape:0,time:1,widthScale:2)
    a.anim.x.setKey(time:0,value:0,easing:.linear)
    a.anim.x.setKey(time:1,value:24)
    b.anim.opacity.setKey(time:0,value:0.5)
    p.layers = [a,b,content,c,d]
    let folder = try GroupCompositeEdit.create(name:"双窗",members:[a.id,b.id,content.id],in:&p)
    let local: [MaskStencil] = [.init(source:c.id,opacity:0.5,excludeStrokes:true),.init(source:d.id)]
    try MaskStackEdit.apply(.set(target:content.id,entries:local),in:&p)
    let old = p
    let policy = MemberMask(seed:.hide,rules:[
        .init(child:a.id,role:.addHidden,excludeStrokes:true),
        .init(child:b.id,role:.addHidden,excludeStrokes:true)])
    var undo = History()
    undo.record(current:p,time:0,label:"双窗")
    try GroupCompositeEdit.routeMask(target:folder,policy:policy,in:&p)
    precondition(p.layer(content.id)?.maskStencils == local && p.layer(a.id)?.art == a.art)
    let result = p.renderOrder.first { $0.id == content.id }!.maskStencils
    precondition(result.map(\.shaderOperation) == [0,0,3,0])
    precondition(result.map { $0.excludeStrokes == true } == [true,true,true,false])
    precondition(undo.undo(current:p,time:0)?.0 == old && undo.redo(current:old,time:0)?.0 == p)
    var probes = 0
    for f in 0..<24 {
        let pose = Pose(project:p,time:Double(f)/24)
        let full = RenderInputs.pointFrame(layer:a,pose:pose)!
        let fill = RenderInputs.pointFrame(layer:a,pose:pose,excludingStrokes:true)!
        precondition(fill.bounds == full.bounds && fill.boneIDs.isEmpty)
        precondition(full.art!.shapes.count > 1 && full.art!.shapes.dropFirst().contains { $0.opacity > 0 })
        precondition(fill.art!.shapes.dropFirst().allSatisfy { $0.opacity == 0 && $0.strokeHex == nil })
        precondition(fill.art!.shapes[0] == full.art!.shapes[0])
        for x in 0..<160 {
            let left = (16+f..<60+f).contains(x) ? 1.0 : 0.0
            let right = (100..<144).contains(x) ? 0.5 : 0.0
            let first = (12..<44).contains(x) ? 1.0 : 0.0
            let second = (56..<112).contains(x) ? 1.0 : 0.0
            let samples = [a.id:left,b.id:right,c.id:first,d.id:second]
            let expected = max(left,right)*max(0.5*first,second)
            precondition(MaskStencil.coverage(result) { samples[$0]! } == expected)
            probes += 1
        }
    }
    print("L09 EDIT: live stroke exclusion preserves source ink, full and fill-only RenderInputs, undo/redo, \(probes) independent double-union samples")
    let data = try JSONEncoder().encode(p)
    precondition(!String(decoding:data,as:UTF8.self).contains("beginsProduct"))
    let restored = try ProjectFile.decode(data)
    precondition(restored == p && restored.renderOrder.first { $0.id == content.id }?.maskStencils == result)
    var clip = Clipboard(); clip.layers = p.layers
    var pasted = Project()
    let ids = Clipboard.paste(clip,into:&pasted,layerOffset:.zero,boneOffset:.zero)
    precondition(ids.count == p.layers.count)
    try ProjectFile.validate(pasted)
    let remapped = pasted.renderOrder.first { $0.name == content.name }!.maskStencils
    precondition(remapped.map(\.shaderOperation) == [0,0,3,0] && remapped.map(\.excludeStrokes) == result.map(\.excludeStrokes))
    precondition(remapped.allSatisfy { p.layer($0.source) == nil })
    print("L09 REOPEN: authored rules, local exclusions, new clipboard IDs; transient product boundary regenerated from two stacks")
    try save(restored,"member-fill",frames:Array(0..<24))
    let before = p
    var invalid = policy; invalid.rules[0].role = .skip
    expectFailure { try GroupCompositeEdit.routeMask(target:folder,policy:invalid,in:&p) }
    var forged = p
    var product = local; product[0].beginsProduct = true
    expectFailure { try MaskStackEdit.apply(.set(target:content.id,entries:product),in:&p) }
    precondition(p == before)
    forged.layers[forged.layerIndex(folder)!].memberMask = invalid
    expectFailure { _ = try ProjectFile.decode(JSONEncoder().encode(forged)) }
    // A source drawn in full and used as a fill-only matte at the same time.
    var shown = policy; shown.rules[0].role = .add; shown.rules[1].role = .add
    try GroupCompositeEdit.routeMask(target:folder,policy:shown,in:&p)
    try save(p,"member-ink",frames:[0,12,23])
    // One source sampled *both* ways: full in the lower band, fill only above.
    var halves = old
    try GroupCompositeEdit.routeMask(target:folder,policy:policy,in:&halves)
    try MaskStackEdit.apply(.clear(target:content.id),in:&halves)
    let lower = rect("保留描边",0,160,6,"#0000FF",visible:true,top:48)
    halves.layers.append(lower)
    try MaskStackEdit.apply(.set(target:lower.id,entries:[.init(source:a.id),.init(source:b.id)]),in:&halves)
    try save(halves,"member-both",frames:[0,12,23])
}

func silhouetteSourceProof() throws {
    var p = Project(name:"轮廓组")
    p.canvasWidth=160; p.canvasHeight=96; p.duration=1; p.fps=24; p.transparentBackground=true
    var a = rect("左",16,68,1,"#FFFFFF",visible:true)
    var b = rect("右",44,96,2,"#FFFFFF",visible:false)
    let red = rect("日光",0,160,3,"#FF0000",visible:true)
    let hidden = rect("备份",0,160,4)
    a.anim.opacity.setKey(time:0,value:0.5)
    b.anim.opacity.setKey(time:0,value:0.5)
    p.layers = [a,b,red,hidden]
    let group = try GroupCompositeEdit.create(name:"叶丛",members:[a.id,b.id],in:&p)
    let folder = try GroupCompositeEdit.create(name:"双窗",members:[group,red.id],in:&p)
    let index = p.layerIndex(group)!
    p.layers[index].anim.x.setKey(time:0,value:0,easing:.linear)
    p.layers[index].anim.x.setKey(time:1,value:24)
    p.layers[index].anim.opacity.setKey(time:0,value:0.25)
    let before = p
    for role in MemberMask.Role.allCases where role.silhouettes {
        p = before
        let policy = MemberMask(seed:role == .groupSubtract ? .reveal : .hide,
                                rules:[.init(child:group,role:role)])
        try GroupCompositeEdit.routeMask(target:folder,policy:policy,in:&p)
        let restored = try ProjectFile.decode(JSONEncoder().encode(p))
        precondition(p == restored)
        let output = restored.renderOrder
        let masks = output.first { $0.id == red.id }!.maskStencils
        precondition(masks.map(\.source) == [a.id,b.id])
        let spans = try GroupCompositeEdit.spans(p,order:output)
        precondition(spans.first { $0.layer.id == group }!.layer.visible == role.draws)
        let pins = ShotTextureWindow(project:p)!.pinned
        precondition(pins.contains(a.id) && pins.contains(b.id))
        if !role.draws { try save(p,"raw-"+role.rawValue,frames:[0,6,12,18,23]) }
        var invalid = p
        invalid.layers[invalid.layerIndex(a.id)!].maskLayerID = hidden.id
        expectFailure { try ProjectFile.validate(invalid) }
        var edited = p; edited.removeLayer(b.id)
        try ProjectFile.validate(edited)
        precondition(edited.renderOrder.first { $0.id == red.id }!.maskStencils.map(\.source) == [a.id])
    }
    print("L09 GROUP-EDIT: all 5 raw folder roles, live child removal, pinning hidden sibling, masked child refusal and reopen")
}
