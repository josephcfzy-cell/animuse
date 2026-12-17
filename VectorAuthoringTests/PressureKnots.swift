// D09: an editor-visible color/width peak is not allowed to disappear merely
// because an artist drew only a start and an end anchor.
do {
    let initial = checks
    typealias K = ContourTools.Knot
    let cool = [K(position:0,width:4,color:"#FF0000"),
                K(position:0.125,width:14,color:"#FF8000"),
                K(position:0.5,width:50,color:"#00FF00"),
                K(position:0.875,width:18,color:"#00FFFF"),
                K(position:1,width:4,color:"#0000FF")]
    var warm = cool
    warm[2] = K(position:0.5,width:10,color:"#0000FF")
    let start = Vec2(48,128), end = Vec2(432,128)
    func scene(_ commands:[PathCommand]) -> Project {
        let shape = VectorShape(fillHex:"#00000000",strokeHex:"#101010",strokeWidth:2,commands:commands)
        let art = VectorArt(shapes:[shape])
        var p = Project(name:"笔锋 · 弧长")
        p.canvasWidth = 480; p.canvasHeight = 256
        p.fps = 24; p.duration = 2; p.transparentBackground = true
        p.layers = [Layer(name:"笔迹",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)]
        return p
    }
    var p = scene([.move(start),.cubic(c1:start,c2:start,to:end)])
    let target = p.layers[0].id
    var later = p.layers[0].art!
    later.shapes[0].commands[1] = .cubic(c1:Vec2(80,74),c2:Vec2(130,58),to:Vec2(432,110))
    try p.layers[0].keyVectorArt(later,at:1,easing:.linear)
    let before = p
    let cuts = try ContourTools.pressureKnots(target,shape:0,knots:cool,time:nil,in:&p)
    check(cuts.anchors == 5 && cuts.added == 3,"D09 three interior stops")
    let second = try ContourTools.pressureKnots(target,shape:0,knots:warm,time:1,in:&p)
    check(second.anchors == 5 && second.added == 0,"D09 no index drift on repeat")
    let ids = before.layers[0].pointAnimation?.keys.map(\.id)
    check(p.layers[0].pivot == before.layers[0].pivot && p.layers[0].pointAnimation?.keys.map(\.id) == ids,
          "D09 preserve pivot and point-key IDs")
    let shape = p.layers[0].art!.shapes[0]
    check(shape.ink?.stops.count == 10 && shape.ink?.stop(2,on:shape,at:0.5).hex == "#008080","D09 interpolated color")
    check(shape.ink?.stop(2,on:shape,at:0.5).width == 30,"D09 interpolated width")
    // An independent Bernstein basis and x(t) = 48 + 384*t^3 give exact
    // split parameters; compare across a changing, non-affine second pose.
    func bezier(_ origin:Vec2,_ cmd:PathCommand,_ t:Double) -> Vec2 {
        guard case .cubic(let a,let b,let end) = cmd else { fatalError("lost cubic") }
        let u = 1-t
        let lhs = origin*(u*u*u) + a*(3*u*u*t)
        let rhs = b*(3*u*t*t) + end*(t*t*t)
        return lhs+rhs
    }
    var peak = 0.0
    for f in 0...24 {
        let t = Double(f)/24
        let old = before.layers[0].vectorArt(at:t)!.shapes[0].commands
        let revised = p.layers[0].vectorArt(at:t)!.shapes[0].commands
        for i in 1...4 {
            let a = cbrt(cool[i-1].position), b = cbrt(cool[i].position)
            for j in 0...32 {
                let u = Double(j)/32
                let expected = bezier(start,old[1],a+(b-a)*u)
                let actual = bezier(revised[i-1].endPoint!,revised[i],u)
                peak = max(peak,expected.distance(to:actual))
                check(peak < 0.00001,"D09 animated cubic locus")
            }
        }
    }
    let pack = file("D09-Cubic.animuse-pack")
    try ProjectPack.save(p,audioURL:nil,to:pack)
    check(try ProjectPack.load(Data(contentsOf:pack)).0 == p,"D09 two ink profiles and animated positions reopen")
    let original = p
    let different = [cool[0], K(position:0.4,width:22,color:"#123456"), cool[4]]
    // Existing animated colors survive refinement at a later frame.
    let oldShape = original.layers[0].art!.shapes[0]
    let priorEnd = oldShape.commands.count-1
    let previousEnd = oldShape.ink!.stop(priorEnd,on:oldShape,at:1)
    let inserted = try ContourTools.pressureKnots(target,shape:0,knots:different,time:1.5,in:&p)
    check(inserted.added == 1,"D09 insert a knot after ink keys exist")
    let newShape = p.layers[0].art!.shapes[0]
    let newEnd = newShape.commands.count-1
    let remappedEnd = newShape.ink!.stop(newEnd,on:newShape,at:1)
    check(previousEnd.width == remappedEnd.width && previousEnd.hex == remappedEnd.hex,"D09 exact old endpoint ink record")
    check(p.layers[0].pointAnimation?.keys.map(\.id) == original.layers[0].pointAnimation?.keys.map(\.id),"D09 preserve geometry key IDs after keyed ink refinement")
    check(try ProjectFile.decode(JSONEncoder().encode(p)) == p,"D09 keyed ink refinement roundtrip")
    var masked = scene(Shapes.line(start,end))
    let maskedID = masked.layers[0].id
    try masked.layers[0].setInkStop(shape:0,command:0,width:4,hex:"#FF0000",time:0)
    try masked.layers[0].setInkStop(shape:0,command:1,width:12,hex:"#0000FF",time:1)
    try masked.layers[0].setInkEdge(shape:0,command:1,hidden:true)
    try ContourTools.pressureKnots(maskedID,shape:0,knots:cool,time:1.5,in:&masked)
    let maskedShape = masked.layers[0].art!.shapes[0]
    check(maskedShape.ink?.hiddenEdges == [1,2,3,4],"D09 hidden edge follows all new segments")
    check(maskedShape.ink?.stop(4,on:maskedShape,at:1).width == 12,"D09 endpoint key remapped with hidden edges")
    check(try ProjectFile.decode(JSONEncoder().encode(masked)) == masked,"D09 hidden keyed ink roundtrip")
    // The ordinary insert-node command shares the same animated ink
    // remapper, rather than requiring the pressure-knot tool.
    var subdivided = masked
    let originalCommands = maskedShape.commands.count
    _ = try V.apply(layerID:maskedID,shape:0,operation:.split(command:1,t:0.5),time:0,keyed:false,in:&subdivided)
    let splitShape = subdivided.layers[0].art!.shapes[0]
    check(splitShape.commands.count == originalCommands+1 && splitShape.ink?.hiddenEdges == [1,2,3,4,5],
          "ordinary split retains the hidden source edge and remaps others")
    check(splitShape.ink?.stop(originalCommands,on:splitShape,at:1).width == 12,
          "ordinary split retains exact endpoint ink key")
    check(try ProjectFile.decode(JSONEncoder().encode(subdivided)) == subdivided,"ordinary split ink reopen")
    var line = scene(Shapes.line(start,end))
    let lineID = line.layers[0].id
    try line.layers[0].setInkStop(shape:0,command:1,width:3,hex:"#112233")
    try ContourTools.pressureKnots(lineID,shape:0,knots:cool,time:nil,in:&line)
    try ContourTools.pressureKnots(lineID,shape:0,knots:warm,time:1,in:&line)
    let source = file("D09-Profile.animuse-pack")
    try ProjectPack.save(line,audioURL:nil,to:source)
    let reopened = try ProjectPack.load(Data(contentsOf:source)).0
    check(reopened == line,"D09 sparse path with old freehand pressure reopened")
    try HTMExport.encode(project:reopened,audio:nil,options:.init(fps:24))
        .write(to:file("D09-Profile.html"),atomically:true,encoding:.utf8)
    for frame in [0,12,24] {
        try StandaloneSVG.encode(reopened,time:Double(frame)/24).write(to:file("D09-Profile-\(frame).svg"))
    }
    let corner = Rect(minX:20,minY:20,maxX:120,maxY:120)
    var closed = scene(Shapes.rect(corner))
    let square = closed.layers[0].id
    reject("D09 reject seam mismatch") {
        try ContourTools.pressureKnots(square,shape:0,knots:cool,time:nil,in:&closed)
    }
    let seam = [cool[0],K(position:0.875,width:18,color:"#FFFFFF80"),K(position:1,width:4,color:"#FF0000")]
    try ContourTools.pressureKnots(square,shape:0,knots:seam,time:nil,in:&closed)
    let outline = closed.layers[0].art!.shapes[0]
    check(outline.commands.last == .close && outline.commands[4].endPoint == Vec2(20,70) &&
          outline.ink?.stop(4,on:outline,at:nil).hex == "#FFFFFF80","D09 alpha and shape closure")
    var multi = scene([.move(start),.quad(control:start,to:end),.move(Vec2(20,30)),.line(Vec2(180,30))])
    try ContourTools.pressureKnots(multi.layers[0].id,shape:0,knots:cool,time:nil,in:&multi)
    let anchors = multi.layers[0].art!.shapes[0].commands.compactMap(\.endPoint)
    check(anchors.count == 10 && close(anchors[2],Vec2(240,128)) && close(anchors[7],Vec2(100,30)),
          "D09 repeat each stroke without a fictitious gap")
    var bound = scene(Shapes.line(start,end))
    bound.layers[0].boundBoneIDs = [UUID()]
    let locked = bound
    reject("D09 do not change skin point addresses") {
        try ContourTools.pressureKnots(bound.layers[0].id,shape:0,knots:cool,time:nil,in:&bound)
    }
    check(bound == locked,"D09 no mutation under binding")
    for bad in [[cool[0],cool[0],cool[4]],[cool[0],K(position:1,width:513,color:"#112233")],
                [cool[0],K(position:1,width:2,color:"rgba")],[cool[2],cool[4]],[cool[0],cool[1]]] {
        check(!K.valid(bad),"D09 invalid profile")
    }
    print("PASS D09 \(checks-initial) tests: 25 animated poses × 132 Bernstein samples; worst displacement \(peak) px; closure, RGBA, keys and pack re-open.")
}

// Capture data moves with original anchors, never onto an interpolated
// anchor or another path. An indexed weld must fail without dropping ink.
do {
    var p = Project(name:"压感线 · 分段")
    p.canvasWidth = 480; p.canvasHeight = 256; p.duration = 2
    let target = try VectorBrush.apply(layerID:nil,tip:.freehand,
        points:[Vec2(12,50),Vec2(224,50),Vec2(414,50)],pressure:[0.2,1,0.3],
        width:8,color:"#334455",pressureOpacity:80,fixedWidth:true,in:&p)
    let before = p
    reject("weld must not erase pressure metadata") {
        try V.apply(layerID:target,shape:0,operation:.weld(other:0,ends:.endStart,tolerance:512),
                    time:0,keyed:false,in:&p)
    }
    check(p == before,"failed weld did not detach pressure")
    try V.apply(layerID:target,shape:0,operation:.split(command:1,t:0.5),time:0,keyed:false,in:&p)
    let split = p.layers[0].art!.shapes[0].ink!
    check(split.stops.count == 4 && split.stops[1].pressure == nil,"new midpoint is not an input sample")
    check(split.stops.compactMap { $0.adjustablePressure?.force } == [0.2,1,0.3],"pressure survived split")
    try p.layers[0].setPressureOpacity(shape:0,strength:45)
    check(p.layers[0].art!.shapes[0].ink!.stops[1] == split.stops[1],"preserve interpolated midpoint")
    try p.layers[0].setPressureDrift(shape:0,drift:.init(hue:120,saturation:-20,value:-30))
    let tinted = p.layers[0].art!.shapes[0].ink!
    check(tinted.stops[1] == split.stops[1] && tinted.driftSummary?.count == 3,
          "split point never inherits pressure or source pigment")
    check(try ProjectFile.decode(JSONEncoder().encode(p)) == p,"reopen pressure after split and adjustment")
}
