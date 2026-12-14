
/// Verify numbers against closed-form channel weights, not a second evaluation
/// of the same dial implementation.
func exerciseScopedPaint25() throws {
    let initial = checks
    let base = ScopedFixture25.make(), target = base.layers[0].id, dial = base.bones[0].id
    let editor = AppModel(); editor.project = base
    try editor.commitSmartDial("分色",epoch:editor.documentEpoch,revision:editor.revision) {
        try ScopedFixture25.record(&$0)
    }
    let fixture = editor.project
    check(fixture.layers[0].art == base.layers[0].art && editor.history.undoStack.count == 1)
    try publish(fixture,"scoped",frames:[0,12,24,36,48])
    var p = try ProjectPack.load(Data(contentsOf:out.appendingPathComponent("scoped.animuse-pack"))).0
    check(p == fixture)
    // Prove old readers still understand entire-layer entries, but cannot
    // silently widen a local colour stop into an entire layer on reopen.
    struct OldTrack: Codable {
        let driver:UUID
        let property:SmartProperty
        let stops:[SmartChannelStop]
    }
    let encoder = JSONEncoder(), decoder = JSONDecoder()
    let whole = fixture.layers[0].smartChannels![0], scoped = fixture.layers[0].smartChannels![2]
    let compatible = try decoder.decode(OldTrack.self,from:encoder.encode(whole))
    check(compatible.property == .fillR && compatible.driver == dial && compatible.stops == whole.stops)
    let old = try encoder.encode(compatible)
    check(try decoder.decode(SmartChannelTrack.self,from:old) == whole)
    let specific = try encoder.encode(scoped)
    reject { _ = try decoder.decode(OldTrack.self,from:specific) }
    let wire = try JSONSerialization.jsonObject(with:specific) as! [String:Any]
    for field in ["scope","scopedProperty","property"] {
        var bad = wire
        if field == "property" { bad[field] = "fillR" } else { bad[field] = nil }
        reject { _ = try decoder.decode(SmartChannelTrack.self,from:JSONSerialization.data(withJSONObject:bad)) }
    }
    func rendered(_ stage:Project,_ time:Double) -> [VectorShape] {
        let l = stage.layers[0]
        let pose = Pose(project:stage,time:time)
        return RenderInputs.pointFrame(layer:l,pose:pose)!.art!.shapes
    }
    for f in Array(0...48) + [48,19,1,44,22] {
        let t = Double(f)/24, positive = max(0,t-1), negative = max(0,1-t)
        let shown = rendered(p,t), colors = shown.compactMap(\.gradient)
        check(colors.count == 2 && shown.count > 3)
        let a = colors[0].stops!, b = colors[1].stops!
        for j in 0...2 {
            let left = HexColor.parse(a[j].hex), right = HexColor.parse(b[j].hex)
            let red = j == 2 ? 144.0 : Double(48 + 48*j + f)
            let blue = j == 2 ? 208.0 : Double(112 + 48*j + f)
            check(abs(left.r*255 - (red + (j == 1 ? 10 : 50)*positive)) <= 0.501)
            check(abs(right.r*255 - min(255,red + 150*positive)) <= 0.501)
            check(abs(left.b*255 - (blue + (j == 0 ? 90 : 0)*negative)) <= 0.501)
            check(abs(right.b*255 - blue) <= 0.501)
            near(left.a,1); near(right.a,1); near(left.g,right.g)
        }
        let pose = Pose(project:p,time:t)
        let frame = VectorPointPose(layer:p.layers[0],pose:pose)!
        near(frame.posed.shapes[0].ink!.stops[1].width,10+12*positive)
        near(frame.posed.shapes[0].ink!.stops[0].width,0)
        let slots = try frame.renderedSlots(layer:p.layers[0],pose:pose)
        check(slots.paintSources?.count == shown.count && !slots.inkSlots.isEmpty)
        for i in slots.inkSlots {
            check(slots.paintSources?[i] == 0)
            check(abs(HexColor.parse(shown[i].fillHex).r*255 - (32+150*negative)) <= 0.501)
        }
        for tile in shown where tile.gradient != nil { near(tile.strokeWidth,4); check(tile.strokeHex == "#D8D8D8") }
        let fill = RenderInputs.pointFrame(layer:p.layers[0],pose:pose,excludingStrokes:true)!.art!.shapes
        check(fill.compactMap(\.gradient) == colors && slots.inkSlots.allSatisfy { fill[$0].opacity == 0 })
    }
    // A direct edit after reopening must not replace either broader scope.
    let stop = SmartPaintScope(shape:1,stop:1)
    try p.setSmartChannel(target:target,driver:dial,property:.fillR,angle:60,delta:-20,scope:stop)
    let grade = rendered(p,2).compactMap(\.gradient)
    check(grade[0].stops?[1].hex == "#AEB0D0" && grade[1].stops?[1].hex == "#FFB0D0")
    try p.removeSmartChannel(target:target,driver:dial,property:.fillR,angle:60,scope:stop)
    check(p.layers[0].smartChannels?.filter { $0.property == .fillR }.count == 2)
    check(rendered(p,2).compactMap(\.gradient)[0].stops?[1].hex == "#C2B0D0")
    let only = p
    reject { try p.removeSmartChannel(target:target,driver:dial,property:.fillR,angle:60,scope:stop) }
    check(only == p)
    p = fixture
    let last = rendered(p,2).compactMap(\.gradient)
    _ = try ShapeStackEdit.apply(layerID:target,selection:[1],move:.front,in:&p)
    check(rendered(p,2).compactMap(\.gradient) == Array(last.reversed()))
    check(p.layers[0].smartChannels?[2].scope == .init(shape:2,stop:1))
    try ProjectFile.validate(p)
    p = fixture
    _ = try ShapeStackEdit.apply(layerID:target,selection:[1],move:.front,time:1,in:&p)
    check(rendered(p,2).compactMap(\.gradient) == Array(last.reversed()))
    check(p.layers[0].smartChannels == fixture.layers[0].smartChannels)
    // The legacy two-colour form supplies stop 0 and 1; scoped alpha is
    // multiplicative and never bleeds to the adjacent paint.
    var simple = stage("双止点")
    let tile = VectorShape(fillHex:"#335577",strokeHex:"#223344",strokeWidth:4,
                           commands:Shapes.rect(Rect(minX:12,minY:16,maxX:82,maxY:96)),
                           gradient:Gradient(fromHex:"#20406080",toHex:"#FFC090",angleDeg:0))
    simple.bones = base.bones; simple.layers = [drawing("双止点",[tile,tile])]
    let u = simple.layers[0].id
    for key in SmartProperty.allCases.filter(\.isPaint) {
        try simple.setSmartChannel(target:u,driver:dial,property:key,angle:60,delta:0.1,scope:.init(shape:0))
        if key.supportsColorStop {
            try simple.setSmartChannel(target:u,driver:dial,property:key,angle:60,delta:-0.5,scope:.init(shape:0,stop:0))
        } else {
            reject { try simple.setSmartChannel(target:u,driver:dial,property:key,angle:60,delta:1,scope:.init(shape:0,stop:1)) }
        }
    }
    try simple.keySmartDriver(driver:dial,angle:60,time:2)
    let swatches = rendered(simple,2)
    check(abs(HexColor.parse(swatches[0].gradient!.fromHex).a*255 - 76.8) < 0.51)
    check(swatches[1] == tile,"an unrelated legacy ramp must not even be converted")
    try ProjectFile.validate(simple)

    // Invalid addresses fail without widening to the old whole-layer command.
    p = fixture
    for bad in [SmartPaintScope(shape:-1),.init(shape:3),.init(shape:0,stop:0),
                .init(shape:1,stop:-1),.init(shape:1,stop:3),.init(shape:1,stop:Int.max)] {
        reject { try p.setSmartChannel(target:target,driver:dial,property:.fillB,angle:45,delta:8,scope:bad) }
    }
    reject { try p.setSmartChannel(target:nil,driver:dial,property:.cameraX,angle:45,delta:1,scope:stop) }
    reject { try p.setSmartChannel(target:target,driver:dial,property:.layerX,angle:45,delta:1,scope:stop) }
    check(p == fixture)
    var forged = p
    forged.layers[0].smartChannels?[2].scope = .init(shape:1,stop:3)
    reject { try ProjectFile.validate(forged) }
    forged = p; forged.layers[0].smartChannels?[2].scope = .init(shape:1)
    reject { try ProjectFile.validate(forged) }
    var copy = stage("分色副本")
    _ = Clipboard.paste(Clipboard.copyLayer(target,from:fixture,includeBones:true),into:&copy,layerOffset:.zero,boneOffset:.zero)
    check(copy.bones[0].id != dial && rendered(copy,2) == rendered(fixture,2))
    try ProjectFile.validate(copy)
    copy.removeBone(copy.bones[0].id)
    check(copy.layers[0].smartChannels == nil)

    // Inserting a hard edge readdresses the matching original pigment on
    // every shared use. An unrecognisable topology change rolls back everything.
    p = base
    for i in [1,2] {
        p.layers[0].art?.shapes[i].paintStyle?.keys = []
        try p.setSmartChannel(target:target,driver:dial,property:.fillR,angle:60,delta:45,scope:.init(shape:i,stop:2))
    }
    let style = p.layers[0].art!.shapes[1].paintStyle!
    let edge = try PaintEdgeEdit.proposal(.insert,style:style,index:0,value:0.25,time:0)
    try p.setPaintStyle(layerID:target,shape:1,name:style.name,gradient:edge)
    check(p.layers[0].smartChannels?.compactMap { $0.scope?.stop } == [4,4])
    try ProjectFile.validate(p)
    let safe = p
    reject { try p.setPaintStyle(layerID:target,shape:1,name:style.name,gradient:style.base) }
    check(p == safe)
    try p.clearPaintStyle(layerID:target,shape:1)
    try ProjectFile.validate(p)
    try p.linkPaintStyle(layerID:target,shape:1,name:style.name)
    check(p == safe)
    try scopeTopology25()
    print("PASS R13 scoped core: \(checks-initial) checks; source-slot and colour-stop controls, signed mixing, pressure expansion, keyed ramps, topology, packs and atomic failures.")
}

func scopeTopology25() throws {
    var p = stage("位置不漂移")
    let control = Bone(name:"灯",head:Vec2(12,16))
    let slot = VectorShape(fillHex:"#102030",commands:Shapes.rect(Rect(minX:180,minY:20,maxX:250,maxY:90)))
    func line(_ a:Vec2,_ b:Vec2) -> VectorShape {
        VectorShape(fillHex:"#00000000",strokeHex:"#223344",strokeWidth:3,commands:[.move(a),.line(b)])
    }
    p.bones = [control]
    func attach(_ i:Int) throws {
        try p.setSmartChannel(target:p.layers[0].id,driver:control.id,property:.fillR,angle:60,delta:64,scope:.init(shape:i))
    }
    func address(_ i:Int) throws {
        try ProjectFile.validate(p)
        check(p.layers[0].smartChannels?.first?.scope?.shape == i && p.layers[0].art?.shapes[i] == slot)
    }
    let paths = [line(Vec2(20,44),Vec2(46,44)),line(Vec2(46,44),Vec2(64,44)),slot]
    p.layers = [drawing("焊合",paths)]
    try attach(2)
    let old = p
    _ = try VectorAuthoring.apply(layerID:p.layers[0].id,shape:0,operation:.weld(other:1,ends:.endStart,tolerance:0.1),time:0,keyed:false,in:&p)
    try address(1)
    p = old
    try p.setSmartChannel(target:p.layers[0].id,driver:control.id,property:.strokeWidth,angle:60,delta:4,scope:.init(shape:1))
    let blocked = p
    reject { _ = try VectorAuthoring.apply(layerID:p.layers[0].id,shape:0,operation:.weld(other:1,ends:.endStart,tolerance:0.1),time:0,keyed:false,in:&p) }
    check(p == blocked)
    let outline = VectorShape(fillHex:"#00000000",strokeHex:"#223344",strokeWidth:3,
                              commands:Shapes.rect(Rect(minX:24,minY:24,maxX:96,maxY:96)))
    p.layers = [drawing("填充",[outline,slot])]
    try attach(1)
    _ = try VectorBucket.apply(layerID:p.layers[0].id,seed:Vec2(56,56),gap:0,color:"#447799",mode:.trace,in:&p)
    try address(2)
    let dot = VectorShape(fillHex:"#AA4488",commands:Shapes.rect(Rect(minX:40,minY:40,maxX:60,maxY:60)))
    p.layers = [drawing("擦除",[dot,slot])]
    try attach(1)
    _ = try VectorBrush.apply(layerID:p.layers[0].id,tip:.eraser,points:[Vec2(50,50)],width:64,in:&p)
    try address(0)
    let keep = p
    reject { _ = try VectorBrush.apply(layerID:p.layers[0].id,tip:.eraser,points:[Vec2(210,55)],width:32,in:&p) }
    check(keep == p)
    p.layers = [drawing("裁尾",[line(Vec2(40,40),Vec2(24,40)),line(Vec2(40,20),Vec2(40,60)),slot])]
    try attach(2)
    _ = try VectorTrim.apply(layerID:p.layers[0].id,seed:Vec2(32,40),tolerance:2,mode:.tail,in:&p)
    try address(1)
}
try exerciseScopedPaint25()
