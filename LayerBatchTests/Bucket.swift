
func bucketProofs() throws {
    let initial = checks
    let outline = "#41628A", yellow = "#FBAA32", red = "#E3475F"
    func line(_ path:[PathCommand],_ color:String = "#41628A") -> VectorShape {
        VectorShape(fillHex:"#00000000",strokeHex:color,strokeWidth:4,commands:path)
    }
    func segment(_ a:Vec2,_ b:Vec2) -> VectorShape { line([.move(a),.line(b)]) }
    func layer(_ shapes:[VectorShape], _ title:String = "线稿",_ order:Int = 0) -> Layer {
        let art = VectorArt(shapes:shapes)
        return Layer(name:title,kind:.vector,order:order,art:art,pivot:art.bounds.center,bounds:art.bounds)
    }
    func stage(_ layers:[Layer]) -> Project {
        var p = Project(name:"分层描摹与焊接")
        p.canvasWidth = 240; p.canvasHeight = 160; p.duration = 2; p.fps = 24
        p.transparentBackground = true; p.layers = layers
        return p
    }
    func write(_ p:Project,_ name:String) throws {
        let packet = out.appendingPathComponent(name+".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:packet)
        check(try ProjectPack.load(Data(contentsOf:packet)).0 == p,name+" archive")
        let html = HTMExport.encode(project:p,audio:nil,options:.init(fps:24))
        check(!html.isEmpty)
        try html.write(to:out.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
    }
    let circle = line(Shapes.circle(center:Vec2(60,70),r:42))
    let simple = layer([circle])
    var p = stage([simple])
    check(try VectorBucket.apply(layerID:simple.id,seed:Vec2(60,70),gap:0,color:yellow,mode:.vector,in:&p) == circle.commands.count)
    var painted = circle; painted.fillHex = yellow
    check(p.layers[0].art!.shapes == [painted],"closed curve reuses all original commands")
    let beforeDouble = p
    reject { _ = try VectorBucket.apply(layerID:simple.id,seed:Vec2(60,70),gap:0,color:red,mode:.vector,in:&p) }
    check(p == beforeDouble)
    // Intersect a cubic twice; the left half remains two exact cubics and a straight closing edge.
    let halved = layer([circle,segment(Vec2(60,5),Vec2(60,150))])
    p = stage([halved])
    try VectorBucket.apply(layerID:halved.id,seed:Vec2(40,70),gap:0,color:yellow,mode:.vector,in:&p)
    check(p.layers[0].art!.shapes[0].commands.filter({ if case .cubic = $0 { return true }; return false }).count == 2)
    check(p.layers[0].art!.shapes.dropFirst() == halved.art!.shapes[...])
    check(try VectorBucket.sample(layerID:halved.id,seed:Vec2(30,70),time:0,in:p).color == yellow)
    reject { _ = try VectorBucket.sample(layerID:halved.id,seed:Vec2(87,70),time:0,in:p) }
    let cross = layer([circle,segment(Vec2(70,5),Vec2(70,150))])
    p = stage([cross])
    try VectorBucket.apply(layerID:cross.id,seed:Vec2(40,70),gap:0,color:yellow,mode:.vector,in:&p)
    check(try VectorBucket.sample(layerID:cross.id,seed:Vec2(67,70),time:0,in:p).color == yellow)
    reject { _ = try VectorBucket.sample(layerID:cross.id,seed:Vec2(87,70),time:0,in:p) }
    try write(p,"Bucket-Cubic")
    // Two disconnected holes (one with a further island) test nonzero winding.
    let loops = [
        line(Shapes.rect(Rect(minX:12,minY:15,maxX:224,maxY:145))),
        line(Shapes.circle(center:Vec2(80,80),r:28)),
        line(Shapes.circle(center:Vec2(80,80),r:9)),
        line(Shapes.circle(center:Vec2(164,78),r:23))
    ]
    let nested = layer(loops)
    p = stage([nested])
    try VectorBucket.apply(layerID:nested.id,seed:Vec2(40,70),gap:0,color:yellow,mode:.vector,in:&p)
    let ring = p.layers[0].art!.shapes.first!
    check(ring.commands.filter { $0 == .close }.count == 3, "outer and two inverted boundaries; inner island stays empty")
    check(ring.commands.filter { if case .cubic = $0 { return true }; return false }.count == 8)
    for q in [Vec2(80,80),Vec2(164,78),Vec2(60,80),Vec2(5,80)] {
        reject { _ = try VectorBucket.sample(layerID:nested.id,seed:q,time:0,in:p) }
    }
    try write(p,"Bucket-Holes")

    // Visible lines only: parent placement, current keyed source, invisible
    // switch child and an invisible parent. The hidden verticals must not split.
    let group = Layer(name:"移动父层",kind:.group)
    var parent = group
    parent.anim.x.keys = [Keyframe(time:0,value:10)]
    let top = line([.move(Vec2(112,20)),.line(Vec2(210,20)),.line(Vec2(210,140))])
    var target = layer([top])
    target.parentID = parent.id
    let left = line([.move(Vec2(210,130)),.line(Vec2(10,130)),.line(Vec2(10,10)),.line(Vec2(102,10))])
    let inset = line(Shapes.circle(center:Vec2(150,70),r:23))
    var lower = layer([left,inset],"参考",1)
    lower.anim.x.keys = [Keyframe(time:0,value:55),Keyframe(time:1,value:10)]
    lower.anim.y.keys = [Keyframe(time:0,value:10)]
    var hidden = layer([segment(Vec2(86,0),Vec2(86,160))],"隐藏",2)
    let invisible = Layer(name:"隐藏父",kind:.group,visible:false)
    hidden.parentID = invisible.id
    var alternate = layer([segment(Vec2(115,0),Vec2(115,160))],"另一画格",3)
    var active = layer([segment(Vec2(18,152),Vec2(30,152))],"活动画格",4)
    let selector = Layer(name:"切换",kind:.switchLayer,childIDs:[active.id,alternate.id])
    active.parentID = selector.id; alternate.parentID = selector.id
    p = stage([target,lower,parent,hidden,invisible,alternate,active,selector])
    let before = p
    let point = Vec2(45,75)
    reject { _ = try VectorBucket.apply(layerID:target.id,seed:point,gap:12,color:yellow,mode:.trace,time:1,in:&p) }
    reject { _ = try VectorBucket.apply(layerID:target.id,seed:point,gap:12,color:yellow,mode:.visible,time:0,in:&p) }
    reject { _ = try VectorBucket.apply(layerID:target.id,seed:point,gap:0,color:yellow,mode:.visible,time:1,in:&p) }
    check(p == before)
    let local = AppModel(); local.project = p; local.currentTime = 1
    local.selectedPoint = PointRef(shape:0,command:0,role:.anchor)
    let n = try local.fillVectorRegion(layerID:target.id,seed:point,gap:12,color:yellow,mode:.visible)
    p = local.project
    check(n > 8 && p.layers[0].art!.shapes.count == 2 && p.layers[0].art!.shapes[1] == top)
    check(p.layers.dropFirst() == before.layers.dropFirst() && local.selectedPoint == nil)
    check(local.writes == 1 && local.history.undo(current:p,time:1)?.0 == before)
    check(local.history.redo(current:before,time:1)?.0 == p)
    check(try VectorBucket.sample(layerID:target.id,seed:Vec2(187,72),time:1,in:p).color == yellow)
    reject { _ = try VectorBucket.sample(layerID:target.id,seed:Vec2(150,80),time:1,in:p) }
    try write(p,"Bucket-Visible")
    let original = p
    _ = try local.fillVectorRegion(layerID:target.id,seed:point,gap:0,color:red,mode:.recolor)
    p = local.project
    check(p.layers[0].art!.shapes.count == 2 && p.layers[0].art!.shapes[1] == top)
    check(p.layers[0].art!.shapes[0].commands == original.layers[0].art!.shapes[0].commands)
    check(local.history.undo(current:p,time:1)?.0 == original)
    try write(p,"Bucket-Recolor")
    var open = before
    try open.layers[0].setInkEdge(shape:0,command:2,hidden:true)
    let hiddenFrame = open
    reject { _ = try VectorBucket.apply(layerID:target.id,seed:point,gap:12,color:red,mode:.visible,time:1,in:&open) }
    check(open == hiddenFrame)
    let seam = layer([top,line([.move(Vec2(210,140)),.line(Vec2(10,140)),.line(Vec2(10,20)),.line(Vec2(102,20))])])
    p = stage([seam])
    reject { _ = try VectorBucket.apply(layerID:seam.id,seed:point,gap:9,color:red,mode:.vector,in:&p) }
    try VectorBucket.apply(layerID:seam.id,seed:point,gap:10,color:red,mode:.vector,in:&p)
    check(p.layers[0].art!.shapes.first!.commands.count <= 8)
    check(p.layers[0].art!.shapes.dropFirst() == seam.art!.shapes[...])
    // Alpha swatch and overlapping fills: topmost only, or all exact matches;
    // do not modify a gradient, palette or other layer, even on an animated target.
    var a = painted; a.fillHex = "#fbAA3280"
    var b = a; b.commands = Shapes.translated(a.commands,by:Vec2(60,0))
    var c = a; c.gradient = .sunset; c.commands = Shapes.translated(a.commands,by:Vec2(125,0))
    var colors = layer([a,b,c])
    try colors.keyVectorArt(colors.art!.transformed(by:.translation(Vec2(0,10))),at:1)
    p = stage([colors,lower])
    let pick = try VectorBucket.sample(layerID:colors.id,seed:Vec2(90,80),time:1,in:p)
    check(pick.index == 1 && pick.matches == 2)
    let frozen = p
    reject { _ = try VectorBucket.apply(layerID:colors.id,seed:Vec2(185,80),gap:0,color:red,mode:.recolor,time:1,in:&p) }
    reject { _ = try VectorBucket.apply(layerID:colors.id,seed:Vec2(90,80),gap:1,color:red,mode:.swatch,in:&p) }
    check(frozen == p)
    let count = try VectorBucket.apply(layerID:colors.id,seed:Vec2(90,80),gap:0,color:red,mode:.swatch,time:1,in:&p)
    check(count == 2 && p.layers[0].art!.shapes.map(\.fillHex) == [red+"80",red+"80",c.fillHex])
    check(p.layers[0].pointAnimation == colors.pointAnimation && p.layers[0].art!.shapes[2] == c && p.layers[1] == lower)
    try write(p,"Bucket-Swatch")
    // A raster witness: sampled color is neither transparent nor black, two
    // sides of an edge are similar colors, and a separate internal island
    // remains unchanged. Test camera/target inverse even without Metal.
    let w = 120, h = 80
    var bgra = [UInt8](repeating:0,count:w*h*4)
    for y in 10...69 {
        for x in 12...107 {
            let i = 4*(y*w+x)
            bgra[i] = 75; bgra[i+1] = 100; bgra[i+2] = UInt8(120+x/10); bgra[i+3] = 255
            if (55...72).contains(x) && (30...50).contains(y) { bgra[i+2] = 154 }
        }
    }
    let frame = BucketCanvas(pixels:bgra,width:w,height:h,localToPixel:.translation(Vec2(3,2)) * .scale(0.5,0.5))
    let trace = try frame.trace(seed:Vec2(32,32),gap:0,color:yellow)
    check(trace.commands.filter({$0 == .close}).count == 2)
    reject { _ = try frame.trace(seed:Vec2(0,0),gap:0,color:red) }
    let raster = layer([trace])
    check(try VectorBucket.sample(layerID:raster.id,seed:Vec2(32,32),time:0,in:stage([raster])).color == yellow)
    reject { _ = try VectorBucket.sample(layerID:raster.id,seed:Vec2(120,80),time:0,in:stage([raster])) }
    try write(stage([raster]),"Bucket-Frame")
    // Trim, cut and weld. Geometric edits split an untouched cross-line only
    // at its junction. Reject a wrong operation before recording history.
    let horizontal = segment(Vec2(5,80),Vec2(233,80))
    let rails = layer([horizontal,segment(Vec2(45,14),Vec2(45,145)),segment(Vec2(186,14),Vec2(186,145)),circle])
    let railsBefore = stage([rails])
    local.project = railsBefore
    let writes = local.writes
    reject { _ = try local.trimVector(layerID:rails.id,seed:Vec2(130,80),tolerance:3,mode:.tail) }
    reject { _ = try local.trimVector(layerID:rails.id,seed:Vec2(8,80),tolerance:3,mode:.cut) }
    check(local.writes == writes && local.project == railsBefore)
    try local.trimVector(layerID:rails.id,seed:Vec2(8,80),tolerance:3,mode:.tail)
    let trimmed = local.project
    check(trimmed.layers[0].art!.shapes[0].commands.first != horizontal.commands.first)
    check(local.history.undo(current:trimmed,time:1)?.0 == railsBefore)
    try write(trimmed,"Bucket-Tail")
    local.project = railsBefore
    try local.trimVector(layerID:rails.id,seed:Vec2(130,80),tolerance:3,mode:.cut)
    let cut = local.project
    check(cut.layers[0].art!.shapes[0].commands.filter({ if case .move = $0 { return true }; return false }).count == 2)
    check(cut.layers[0].art!.shapes[3].commands.filter({if case .cubic = $0 { return true }; return false}).count > 4)
    try write(cut,"Bucket-Cut")
    let weld = layer([segment(Vec2(14,60),Vec2(100,60)),line([.move(Vec2(106,60)),.quad(control:Vec2(120,125),to:Vec2(226,80))])])
    p = stage([weld])
    reject { _ = try VectorTrim.apply(layerID:weld.id,seed:Vec2(100,60),tolerance:4,mode:.weld,in:&p) }
    try VectorTrim.apply(layerID:weld.id,seed:Vec2(100,60),tolerance:7,mode:.weld,in:&p)
    check(p.layers[0].art!.shapes.count == 1)
    check(p.layers[0].art!.shapes[0].commands == [.move(Vec2(14,60)),.line(Vec2(106,60)),.quad(control:Vec2(120,125),to:Vec2(226,80))])
    try write(p,"Bucket-Weld")
    check(outline == circle.strokeHex)
    print("PASS Bucket/Trim \(checks-initial) checks: exact segment winding + holes, timed visible-layer trace, no margin erosion, hidden edges, sample/swatch alpha, BGRA inverse, tail, cut, weld, undo + archived output.")
}
try bucketProofs()
