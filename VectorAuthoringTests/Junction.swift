
// D06: two different strokes touch the interior of the same beam. They must
// stay connected when any branch moves after pack reload, not just at rest.
do {
    let host = AppModel()
    var p = Project(name:"交汇 · 共享锚点")
    p.canvasWidth = 320; p.canvasHeight = 240; p.fps = 24; p.duration = 2.5
    p.backgroundHex = "#102638"; p.transparentBackground = false
    let beam = try V.draw(name:"树冠",points:[Vec2(25,120),Vec2(160,120),Vec2(295,120)],
                          smooth:true,tolerance:0,closed:false,fill:nil,stroke:"#FFC875",width:10,appendTo:nil,in:&p)
    let twigs = [([Vec2(160,104),Vec2(160,70),Vec2(160,20)],"#15D7C5"),
                 ([Vec2(160,220),Vec2(160,178),Vec2(160,136)],"#E66844")]
    for (pts,color) in twigs {
        try V.draw(name:"树冠",points:pts,smooth:true,tolerance:0,closed:false,fill:nil,stroke:color,width:8,appendTo:beam,in:&p)
    }
    try V.draw(name:"树冠",points:[Vec2(160,120),Vec2(212,168)],smooth:false,tolerance:0,closed:false,
               fill:nil,stroke:"#7070C4",width:3,appendTo:beam,in:&p)
    for (s,c,y) in [(0,1,140),(1,0,124),(2,2,156)] {
        try V.apply(layerID:beam,shape:s,operation:.move(command:c,role:.anchor,target:Vec2(160,Double(y)),link:.free),
                    time:2,keyed:true,in:&p)
    }
    p.layers[0].pointAnimation!.keys[0].curveWindow = Vec2(0.1,0.87)
    host.project = p; host.currentTime = 1; host.selection = .layer(beam)
    func editBranch(_ op:V.Operation, _ s:Int = 0,_ keyed:Bool = false) throws {
        let changed = try host.commitVectorEdit(layerID:beam,shape:s,operation:op,time:host.currentTime,
                                              keyed:keyed,epoch:host.documentEpoch,revision:host.revision)
        check(changed == 1,"one D06 operation")
    }
    let upper = V.Operation.junction(command:1,other:1,anchor:0,tolerance:16)
    let lower = V.Operation.junction(command:1,other:2,anchor:2,tolerance:16)
    var later = p
    later.layers[0].pointAnimation!.keys[1].positions[7].y -= 0.0001
    let untouched = later
    reject("later key over tolerance") {
        try V.apply(layerID:beam,shape:0,operation:upper,time:0,keyed:false,in:&later)
    }
    check(later == untouched,"no partially welded frames")
    try StandaloneSVG.encode(p,time:0).write(to:file("Junction-Original.svg"))
    try editBranch(upper)
    let tee = host.project
    try editBranch(lower)
    let cross = host.project
    reject("selected brush must not move an unselected linked branch") {
        try editBranch(.magnet(samples:[Vec2(160,120),Vec2(160,150)],radius:80,strength:1,
                               restore:false,anchors:[1]),0,true)
    }
    check(host.project == cross,"restricted brush cannot propagate through junctions")
    check(host.history.undo(current:cross,time:1)?.0 == tee,"one undo restores T")
    check(host.history.redo(current:tee,time:1)?.0 == cross,"redo restores three members")
    let base = cross.layers[0].art!
    check(base.shapes.map(\.strokeHex) == p.layers[0].art!.shapes.map(\.strokeHex),"independent paint")
    check(base.pointTopology == p.layers[0].art!.pointTopology && base.junctionMembers(1).count == 3,"stable source indices")
    check(cross.layers[0].pointAnimation!.keys.map(\.id) == p.layers[0].pointAnimation!.keys.map(\.id) &&
          cross.layers[0].pointAnimation!.keys.first?.curveWindow == Vec2(0.1,0.87),"key IDs and window")
    func tight(_ art:VectorArt, _ expected:Vec2) {
        for (s,c) in [(0,1),(1,0),(2,2)] {
            check(position(art,c,shape:s) == expected,"junction connects exact source slots \(s):\(c)")
        }
        check(position(art,0,shape:3) == Vec2(160,120),"coincidence is not identity")
    }
    for n in 0...96 {
        let t = Double(n)/48
        let source = p.layers[0].vectorArt(at:t)!, result = cross.layers[0].vectorArt(at:t)!
        tight(result,position(source,1))
        for (s,c,k,role) in [(1,0,1,PointRef.Role.controlOut),(2,2,2,.controlIn)] {
            let a = position(result,k,role,shape:s)-position(result,c,shape:s)
            let b = position(source,k,role,shape:s)-position(source,c,shape:s)
            check(close(a,b),"follower tangent \(s) @ \(t)")
        }
    }
    try StandaloneSVG.encode(cross,time:0).write(to:file("Junction-Rest.svg"))
    try editBranch(.visibility(command:1,hidden:true))
    let hidden = host.project
    check(hidden.layers[0].pointAnimation == cross.layers[0].pointAnimation,"visibility does not retime")
    check(hidden.layers[0].art?.shapes[0].ink == nil,"visibility is independent of ink")
    check(MohoPreflight.inspect(hidden).findings.contains { $0.code == "editorPoints" && $0.level == .omitted },
          "native-only hidden points and link identities disclosed")
    try ProjectPack.save(hidden,audioURL:nil,to:file("Junction.animuse-pack"))
    let reloaded = try ProjectPack.load(Data(contentsOf:file("Junction.animuse-pack"))).0
    check(reloaded == hidden,"multi-branch pack survives reopen")
    try StandaloneSVG.encode(reloaded,time:0).write(to:file("Junction-Hidden.svg"))
    host.project = reloaded
    let mid = reloaded.layers[0].vectorArt(at:1)!
    let refs = host.editablePoints().map(\.ref)
    check(refs.count == PointEditing.points(in:mid).count - 3,"hide only anchor and attached handles")
    for (i,role) in [(1,PointRef.Role.anchor),(1,.controlIn),(2,.controlOut)] {
        check(!refs.contains(.init(shape:0,command:i,role:role)),"point tool omits \(i) \(role)")
    }
    host.pick(position(mid,1,.controlIn))
    check(host.selectedPoint == nil,"hidden control does not intercept touches")
    host.pick(position(mid,1))
    check(host.selectedPoint == PointRef(shape:1,command:0,role:.anchor),"touch picks a visible branch, not hidden primary")
    host.drag(Vec2(183,88))
    let moved = host.project
    check(host.notice.isEmpty,"real touch command succeeded: \(host.notice)")
    tight(moved.layers[0].vectorArt(at:1)!,Vec2(183,88))
    check(host.history.undo(current:moved,time:1)?.0 == hidden,"single touch undo")
    check(host.history.redo(current:hidden,time:1)?.0 == moved,"touch redo")
    try ProjectPack.save(moved,audioURL:nil,to:file("Junction-Move.animuse-pack"))
    let final = try ProjectPack.load(Data(contentsOf:file("Junction-Move.animuse-pack"))).0
    for n in 0...48 {
        let frame = final.layers[0].vectorArt(at:Double(n)/24)!
        tight(frame,position(frame,1))
    }
    for (time,name) in [(0.0,"First"),(0.5,"Half"),(1.0,"Moved"),(2.0,"Last")] {
        try StandaloneSVG.encode(final,time:time).write(to:file("Junction-\(name).svg"))
    }
    try HTMExport.encode(project:final,audio:nil).write(to:file("Junction.html"),atomically:true,encoding:.utf8)
    host.project = final
    try editBranch(.visibility(command:1,hidden:false))
    host.pick(Vec2(183,88))
    check(host.selectedPoint == PointRef(shape:0,command:1,role:.anchor),"restored editable anchor")
    try editBranch(.move(command:2,role:.anchor,target:Vec2(150,132),link:.free),2,true)
    tight(host.project.layers[0].vectorArt(at:1)!,Vec2(150,132))
    var group = host.project
    try PointGroupEdit.apply(layerID:beam,shape:1,anchors:[0],
        operation:.affine(scale:Vec2(1,1),rotation:0,shear:.zero,offset:Vec2(8,-7)),time:1,keyed:true,in:&group)
    tight(group.layers[0].vectorArt(at:1)!,Vec2(158,125))
    try ShapeStackEdit.apply(layerID:beam,selection:[0],move:.front,in:&group)
    try V.apply(layerID:beam,shape:0,operation:.move(command:0,role:.anchor,target:Vec2(142,90),link:.free),
                time:1,keyed:true,in:&group)
    let reordered = group.layers[0].vectorArt(at:1)!
    check(reordered.junctionMembers(1).map(\.shape) == [0,1,3],"reorder keeps identity")
    check(reordered.junctionMembers(1).allSatisfy({position(reordered,$0.command,shape:$0.shape) == Vec2(142,90)}),"reordered peers follow")
    try ProjectFile.validate(group)
    try editBranch(.release(command:2),2)
    try editBranch(.move(command:2,role:.anchor,target:Vec2(190,176),link:.free),2,true)
    let detached = host.project.layers[0].vectorArt(at:1)!
    check(position(detached,1) == Vec2(150,132) && position(detached,0,shape:1) == Vec2(150,132) &&
          position(detached,2,shape:2) == Vec2(190,176),"detach one branch only")
    try StandaloneSVG.encode(host.project,time:1).write(to:file("Junction-Detached.svg"))
    try editBranch(.release(command:1))
    check(!host.project.layers[0].art!.hasPointLabels,"remove singleton metadata")
    host.project = final
    let revision = host.revision
    for operation in [upper,V.Operation.junction(command:1,other:0,anchor:0,tolerance:0),.junction(command:1,other:2,anchor:0,tolerance:512),
                      .junction(command:1,other:7,anchor:0,tolerance:512),.junction(command:1,other:1,anchor:99,tolerance:0),
                      .release(command:2),.visibility(command:88,hidden:true),.delete(command:1),.split(command:1,t:0.4)] {
        reject("bad or destructive alias rewrite") { try editBranch(operation) }
    }
    check(host.project == final && host.revision == revision,"all rejected operations atomic")
    for n in 0...6 {
        var corrupt = final
        switch n {
        case 0: corrupt.layers[0].art?.shapes[1].pointJunctions = [0:2]
        case 1: corrupt.layers[0].art?.shapes[2].pointJunctions = [99:1]
        case 2: corrupt.layers[0].pointAnimation!.keys[1].positions[7].x += 0.01
        case 3: corrupt.layers[0].art?.shapes[1].pointJunctions = [0:1,1:1]
        case 4: corrupt.layers[0].art?.shapes[1].hiddenAnchors = [1,1]
        case 5: corrupt.layers[0].art?.shapes[1].hiddenAnchors = [-1]
        default: corrupt.layers[0].art?.shapes[0].pointJunctions = [1:Int.max]
        }
        reject("malformed graph \(n)") { try ProjectFile.validate(corrupt) }
    }
    var circle = Project()
    let disc = try V.draw(name:"圆",points:[Vec2(10,10),Vec2(110,10),Vec2(80,90)],smooth:true,
        tolerance:0,closed:true,fill:"#FFDD44",stroke:"#431216",width:3,appendTo:nil,in:&circle)
    try circle.layers[0].setInkEdge(shape:0,command:1,hidden:true)
    let plain = circle
    try V.apply(layerID:disc,shape:0,operation:.visibility(command:3,hidden:true),time:0,keyed:false,in:&circle)
    check(circle.layers[0].art!.shapes[0].hiddenAnchors == [0,3],"closed repeated seam treated as one knot")
    check(circle.layers[0].art!.shapes[0].ink?.hiddenEdges == [1],"point visibility independent from hidden segment")
    try V.apply(layerID:disc,shape:0,operation:.visibility(command:0,hidden:false),time:0,keyed:false,in:&circle)
    check(circle == plain,"restore from opposite seam alias")
    print("PASS Junction: \(checks) cumulative checks; 97 source poses, 49 re-opened frames, native hit/drag + history, hidden handles, shifts and release")
}
