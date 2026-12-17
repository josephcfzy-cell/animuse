import Foundation
typealias V = VectorAuthoring
var checks = 0
func check(_ yes: Bool, _ message: String) {
    guard yes else { print("FAIL",message); exit(1) }
    checks += 1
}
func reject(_ label:String, _ doIt: () throws -> Void) {
    do { try doIt(); check(false,label) } catch { check(true,label) }
}
func close(_ a:Vec2,_ b:Vec2) -> Bool { a.distance(to:b) < 1e-6 }
func position(_ art:VectorArt, _ command:Int, _ role:PointRef.Role = .anchor, shape:Int = 0) -> Vec2 {
    let ref = PointRef(shape:shape,command:command,role:role)
    return PointEditing.points(in:art).first(where:{$0.ref == ref})!.position
}
let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
func file(_ name:String) -> URL { out.appendingPathComponent(name) }

let app = AppModel()
app.project.duration = 3
let id = try V.draw(name:"墨迹",points:[Vec2(45,96),Vec2(100,40),Vec2(176,90),Vec2(104,135),Vec2(45,96)],
                    smooth:true,tolerance:0,closed:true,fill:"#9DDCCD",stroke:"#23465A",width:3,appendTo:nil,in:&app.project)
try V.draw(name:"墨迹",points:[Vec2(70,92),Vec2(70,92),Vec2(85.5,86.5),Vec2(101,81),Vec2(130,95)],
           smooth:false,tolerance:1,closed:false,fill:nil,stroke:"#B34829",width:4,appendTo:id,in:&app.project)
let initial = app.project
let art = initial.layer(id)!.art!
check(art.pointTopology == ["MCCCCZ","MLL"],"closed duplicate seam de-duplicated; open stroke simplified and appended")
check(art.shapes[1].fillHex == "#00000000" && art.shapes[0].strokeWidth == 3,"separate fill/stroke channels")
func edit(_ op:V.Operation, at t:Double = 0, keyed:Bool = false, shape:Int = 0) throws {
    app.currentTime = t
    let count = try app.commitVectorEdit(layerID:id,shape:shape,operation:op,time:t,keyed:keyed,
                                          epoch:app.documentEpoch,revision:app.revision)
    check(count > 0,"expected a real change")
}
func sample(_ time:Double = 0) -> VectorArt { app.project.layer(id)!.vectorArt(at:time)! }
let pivot = initial.layer(id)!.pivot
try edit(.split(command:3,t:0.5))
check(sample().pointTopology == ["MCCCCCZ","MLL"],"exact cubic subdivision")
try edit(.delete(command:3))
check(sample().pointTopology == ["MCCCCZ","MLL"],"deleted inserted point")
try edit(.move(command:1,role:.controlIn,target:Vec2(78,37),link:.mirrored))
check(position(sample(),2,.controlOut) == Vec2(122,43),"mirrored opposite control")
try edit(.curvature(command:2,amount:0.85))
let edited = sample()
let previous = app.project
try edit(.curvature(command:2,amount:0),at:1,keyed:true)
check(position(sample(1),2,.controlIn) == Vec2(176,90) && position(sample(1),3,.controlOut) == Vec2(176,90),"both arms collapse exactly at peak")
check(position(sample(0),2,.controlIn) == position(edited,2,.controlIn),"frame zero survives automatic first key")
check(close(position(sample(0.5),2,.controlIn),position(edited,2,.controlIn).lerp(Vec2(176,90),0.5)),"curvature interpolated before rendering")
try edit(.magnet(samples:[Vec2(100,40),Vec2(100,64)],radius:35,strength:1,restore:false),at:1,keyed:true)
check(close(position(sample(1),1),Vec2(100,64)),"centre follows push")
check(close(position(sample(1),1,.controlIn),Vec2(78,61)) && close(position(sample(1),2,.controlOut),Vec2(122,67)),"handles follow their owner")
check(sample(1).shapes[1] == art.shapes[1] && position(sample(1),3) == position(art,3),"untouched shape and distant anchor")
try edit(.magnet(samples:[Vec2(40,64),Vec2(160,64)],radius:32,strength:1,restore:true,falloff:.circular),at:2,keyed:true)
check(position(sample(2),1) == Vec2(100,40) && position(sample(2),1,.controlIn) == Vec2(78,37),"restoration hits centre between sparse samples")
check(app.project.layer(id)!.pointAnimation!.keys.map(\.time) == [0,1,2],"same time merges instead of duplicating keys")
check(app.project.layer(id)!.pivot == pivot,"pivot remains fixed")
check(app.paused && app.history.undoStack.count == 7 && app.revision == 7,"one undo record per gesture")
let after = app.project
let undo = app.history.undo(current:after,time:2)!
check(undo.0.layer(id)!.pointAnimation!.keys.map(\.time) == [0,1],"undo removes only last magnetic stroke")
check(app.history.redo(current:undo.0,time:2)?.0 == after,"redo exact source")
let undoCount = app.history.undoStack.count
for bad in [V.Operation.move(command:99,role:.anchor,target:.zero,link:.free),
            .move(command:0,role:.controlOut,target:.zero,link:.free),
            .magnet(samples:[.zero,.zero],radius:20,strength:1,restore:false),
            .magnet(samples:[.zero,Vec2(1_000_000,0)],radius:1,strength:1,restore:false),
            .curvature(command:0,amount:.nan)] {
    reject("bad action rejected") { try edit(bad,at:2,keyed:true) }
}
reject("no overwrite of base with keys") { try edit(.move(command:1,role:.anchor,target:.zero,link:.free)) }
reject("keyed deletion requires explicit all-frames operation") { try edit(.delete(command:1),at:1,keyed:true) }
reject("first frame cannot restore itself") { try edit(.magnet(samples:[.zero,.unitX],radius:50,strength:1,restore:true),keyed:true) }
for fault in 0...2 {
    reject("stale preview") {
        try app.commitVectorEdit(layerID:id,shape:0,operation:.split(command:1,t:0.4),
            time:fault == 0 ? 1 : app.currentTime,keyed:false,epoch:fault == 1 ? UUID() : app.documentEpoch,
            revision:fault == 2 ? -1 : app.revision)
    }
}
check(after == app.project && app.revision == 7 && app.history.undoStack.count == undoCount,"failed transactions leave no mutation or history")
for (title,w,fill,stroke,closed) in [("hidden",0.0,nil,nil,true),("open fill",3.0,"#12AB89","#123456",false),
                                    ("bad color",2.0,nil,"#HELLO!",false),("empty pen",4.0,nil,"#FF000000",false),
                                    ("bad width",Double.infinity,nil,"#123456",false)] {
    reject(title) {
        try V.draw(name:title,points:[.zero,.unitX,.unitY],smooth:true,tolerance:0,closed:closed,fill:fill,
                   stroke:stroke,width:w,appendTo:nil,in:&app.project)
    }
}
check(after == app.project,"invalid brushes did not add layers")

// Closed seam, end ownership, independent/aligned handles and non-crossing subpaths.
app.project = previous
let beforeSeam = sample()
try edit(.move(command:0,role:.anchor,target:Vec2(52,99),link:.free))
check(position(sample(),0) == Vec2(52,99) && position(sample(),4) == Vec2(52,99),"welded seam")
check(position(sample(),1,.controlOut) == position(beforeSeam,1,.controlOut)+Vec2(7,3),"first arm moves")
check(position(sample(),4,.controlIn) == position(beforeSeam,4,.controlIn)+Vec2(7,3),"last arm moves")
let armLength = position(sample(),4,.controlIn).distance(to:position(sample(),0))
try edit(.move(command:1,role:.controlOut,target:Vec2(59,81),link:.aligned))
check(close(position(sample(),4,.controlIn),Vec2(52,99)-Vec2(7,-18).normalized*armLength),"seam alignment keeps opposite length")
let savedArm = position(sample(),4,.controlIn)
try edit(.move(command:1,role:.controlOut,target:Vec2(78,79),link:.free))
check(position(sample(),4,.controlIn) == savedArm,"free handle leaves opposite untouched")
try edit(.delete(command:4))
check(position(sample(),0) == position(sample(),3) && sample().pointTopology[0] == "MCCCZ","delete closing anchor without opening seam")
reject("triangle cannot be reduced to a malformed closed shape") { try edit(.delete(command:1)) }
try edit(.split(command:1,t:0.2),shape:1)
check(position(sample(),1,shape:1) == Vec2(70,92).lerp(Vec2(101,81),0.2),"line exact split")
try edit(.delete(command:0),shape:1)
check(sample().pointTopology[1] == "MLL","open path retains move")

// Degree elevation and subdivision must commute with animation.
app.project = after
let oldKeys = after.layer(id)!.pointAnimation!.keys
let originalCurve = sample(0.67)
try edit(.split(command:2,t:0.327))
check(app.project.layer(id)!.pointAnimation!.keys.map(\.id) == oldKeys.map(\.id),"split reindexes coordinates while keeping key IDs")
let newCurve = sample(0.67)
func evaluate(_ art:VectorArt,_ i:Int,_ t:Double) -> Vec2 {
    let cmds = art.shapes[0].commands
    let p = cmds[i-1].endPoint!
    switch cmds[i] {
    case .line(let q): return p.lerp(q,t)
    case .quad(let a,let q): return PointEditing.splitQuad(p,a,q,t).0.1
    case .cubic(let a,let b,let q): return PointEditing.splitCubic(p,a,b,q,t).0.2
    default: fatalError()
    }
}
var largest = 0.0
for j in 0...100 {
    let t = Double(j)/100
    let a = evaluate(originalCurve,2,t)
    let b = t < 0.327 ? evaluate(newCurve,2,t/0.327) : evaluate(newCurve,3,(t-0.327)/0.673)
    largest = max(largest,a.distance(to:b))
}
check(largest < 1e-8,"de Casteljau at interpolated time")
try edit(.delete(command:2))
check(app.project.layer(id)!.pointAnimation!.keys.map(\.time) == [0,1,2],"delete preserves key clock")
try ProjectFile.validate(app.project)

var mixed = initial
let polygon = VectorArt(shapes:[VectorShape(fillHex:"#DDA344",commands:[
    .move(Vec2(10,10)),.quad(control:Vec2(46,2),to:Vec2(102,10)),.line(Vec2(82,62)),.line(Vec2(22,62)),.close,
    .move(Vec2(35,26)),.line(Vec2(40,27)),.line(Vec2(38,32)),.close])])
mixed.layers[0].art = polygon; mixed.layers[0].bounds = polygon.bounds
app.project = mixed
try edit(.move(command:2,role:.anchor,target:Vec2(98,65),link:.free),at:2,keyed:true)
let oldSide = sample(2)
try edit(.curvature(command:0,amount:0.7),at:1,keyed:true)
check(sample().pointTopology == ["MCLLCZMLLZ"],"implicit closure materialised without crossing next subpath")
check(close(evaluate(polygon,1,0.3),evaluate(sample(0),1,0.3)) &&
      close(evaluate(oldSide,1,0.8),evaluate(sample(2),1,0.8)),"quadratic elevation preserves other keys")
check(sample(1).shapes[0].commands.suffix(4) == polygon.shapes[0].commands.suffix(4),"hole retains original control stream")
app.project = mixed
try edit(.split(command:1,t:0.64))
check(close(position(sample(),1),evaluate(polygon,1,0.64)),"exact quadratic subdivision")
try edit(.split(command:5,t:0.5))
check(position(sample(),5) == Vec2(16,36),"split closing Z edge")
try ProjectFile.validate(app.project)

// The reverse operation targets actual frame zero, not stale rest art.
app.project = initial
try edit(.move(command:1,role:.anchor,target:Vec2(96,48),link:.free),at:0,keyed:true)
try edit(.move(command:1,role:.anchor,target:Vec2(96,70),link:.free),at:1,keyed:true)
try edit(.magnet(samples:[Vec2(86,70),Vec2(106,70)],radius:8,strength:1,restore:true),at:2,keyed:true)
check(position(sample(2),1) == Vec2(96,48) && position(art,1) != Vec2(96,48),"recover authored zero rather than base")
let a = Vec2(20,35), b = Vec2(66,43)
for f in V.Falloff.allCases {
    let coarse = try V.Brush([a,b],radius:50,strength:0.66,restore:false,falloff:f)
    let dense = try V.Brush([a,a.lerp(b,0.08),a.lerp(b,0.83),b],radius:50,strength:0.66,restore:false,falloff:f)
    let v = Vec2(41,38)
    check(close(coarse.apply(v,to:v,rest:.zero),dense.apply(v,to:v,rest:.zero)),"\(f) contact independent of collinear polling")
    check(f.weight(1) == 0 && f.weight(0) == 1 && f.weight(0.6) > 0,"\(f) valid kernel")
}
let half = try V.Brush([Vec2(0,0),Vec2(40,0)],radius:60,strength:0.5,restore:true,falloff:.linear)
check(close(half.apply(Vec2(17,30),to:Vec2(100,100),rest:.zero),Vec2(75,75)),"strength and radial weight combine")

// Restricted continuous strokes: all other knots are deliberately inside
// the brush. Check ownership, not just the final outline or command count.
do {
    let host = AppModel()
    host.project = initial
    func commit(_ op:V.Operation,_ t:Double,_ keyed:Bool = true) throws {
        host.currentTime = t
        let count = try host.commitVectorEdit(layerID:id,shape:0,operation:op,time:t,keyed:keyed,
            epoch:host.documentEpoch,revision:host.revision)
        check(count > 0,"selected stroke changed native geometry")
    }
    func shifted(_ slots:[Int]) -> V.Operation {
        .magnet(samples:[Vec2(45,96),Vec2(61,112)],radius:500,strength:1,
                restore:false,falloff:.constant,anchors:slots)
    }
    try commit(shifted([2,4]),0,false)
    let pushed = host.project.layers[0]
    for (left,right) in zip(PointEditing.points(in:art),PointEditing.points(in:pushed.art!)) {
        let owner = left.ref.command - (left.ref.role == .controlOut ? 1 : 0)
        let moved = left.ref.shape == 0 && [0,2,4].contains(owner)
        check(right.ref == left.ref && right.position == (moved ? left.position+Vec2(16,16) : left.position),
              "selected seam and disjoint knot own only their own tangent arms")
    }
    let summary = try V.magnetReport([2,4],shape:0,time:0,before:initial.layers[0],after:pushed)
    check(summary.contains("#0 锚 45,96 → 61,112") && summary.contains("#4 锚 45,96 → 61,112") &&
          summary.contains("入柄") && summary.contains("出柄") && !summary.contains("#1 "),"seam aliases and measured arms")
    let snapshot = host.project, revision = host.revision
    for slots in [[],[-1],[1,1],[0,4],[5],[9],Array(0...16)] {
        reject("invalid or duplicate magnet selection \(slots)") { try commit(shifted(slots),0,false) }
    }
    reject("replayed selected stroke") {
        try host.commitVectorEdit(layerID:id,shape:0,operation:shifted([1]),time:0,keyed:false,
                                  epoch:host.documentEpoch,revision:revision-1)
    }
    check(host.project == snapshot && host.history.undoStack.count == 1,"failed selected strokes are atomic")
    try commit(.visibility(command:1,hidden:true),0,false)
    reject("hidden magnet anchor") { try commit(shifted([1]),0,false) }

    host.project = initial
    try commit(.move(command:1,role:.anchor,target:Vec2(96,48),link:.free),0)
    try commit(.move(command:1,role:.anchor,target:Vec2(96,104),link:.free),2)
    try commit(.move(command:2,role:.anchor,target:Vec2(182,130),link:.free),2)
    host.project.layers[0].pointAnimation!.keys[0].curveWindow = Vec2(0.1,0.9)
    let original = host.project, t = 0.75
    let source = original.layers[0], old = source.vectorArt(at:t)!, q = position(old,1)
    var ambiguous = original
    let seam = PointEditing.points(in:art).firstIndex(where:{ $0.ref == PointRef(shape:0,command:4,role:.anchor) })!
    ambiguous.layers[0].pointAnimation!.keys[1].positions[seam].x += 10
    let splitSeam = ambiguous
    reject("a seam that separates only in a later key cannot silently select two points") {
        try V.apply(layerID:id,shape:0,operation:shifted([0]),time:0,keyed:true,in:&ambiguous)
    }
    check(ambiguous == splitSeam,"ambiguous closure unchanged")
    try commit(.magnet(samples:[q+Vec2(-80,5),q+Vec2(80,5)],radius:10,strength:0.8,
                       restore:true,falloff:.smooth,anchors:[1]),t)
    let output = host.project, result = output.layers[0], keys = result.pointAnimation!.keys
    check(keys.map(\.time) == [0,t,2] && keys[0].id == source.pointAnimation!.keys[0].id &&
          keys[2] == source.pointAnimation!.keys[1],"slice protects existing IDs and terminal key")
    check(keys[0].curveWindow?.y == keys[1].curveWindow?.x && keys[1].curveWindow?.y == 0.9,
          "outgoing window is split, not restarted")
    let edited = result.vectorArt(at:t)!, zero = source.vectorArt(at:0)!
    for (command,role) in [(1,PointRef.Role.anchor),(1,.controlIn),(2,.controlOut)] {
        let expected = position(old,command,role).lerp(position(zero,command,role),0.4)
        check(close(position(edited,command,role),expected),"reverse blends toward authored frame zero by smooth(1/2)*0.8")
    }
    for frame in 0...96 {
        let time = Double(frame)/48
        let lhs = PointEditing.points(in:source.vectorArt(at:time)!)
        let rhs = PointEditing.points(in:result.vectorArt(at:time)!)
        for (a,b) in zip(lhs,rhs) {
            let owner = a.ref.command - (a.ref.role == .controlOut ? 1 : 0)
            if a.ref.shape != 0 || owner != 1 {
                check(close(a.position,b.position),"unselected source clock at \(frame), \(a.ref)")
            }
        }
    }
    try ProjectPack.save(output,audioURL:nil,to:file("Selected-Magnet.animuse-pack"))
    let reopened = try ProjectPack.load(Data(contentsOf:file("Selected-Magnet.animuse-pack"))).0
    check(reopened == output && host.history.undo(current:reopened,time:t)?.0 == original,"selected stroke reopen + one undo")
    check(host.history.redo(current:original,time:t)?.0 == reopened,"selected stroke redo")
    host.project = original
    host.project.layers[0].pointAnimation!.keys[0].easing = .segmentStep
    host.project.layers[0].pointAnimation!.keys[0].curveWindow = nil
    let noSplit = host.project
    reject("unsliceable easing fails closed") { try commit(shifted([1]),t) }
    check(host.project == noSplit,"no partial step key")
    host.project = original
    host.project.layers[0].pointAnimation!.keys.removeFirst()
    let first = host.project.layers[0].vectorArt(at:0)
    try commit(shifted([1]),2)
    check(host.project.layers[0].vectorArt(at:0) == first,"retain implicit frame zero before first late key is changed")

    var long = Project(name:"长轮廓")
    long.duration = 3
    let points = (0...18).map { Vec2(10+Double($0)*8,50) }
    let line = try V.draw(name:"长笔画",points:points,smooth:true,tolerance:0,closed:false,
                          fill:nil,stroke:"#115599",width:2,appendTo:nil,in:&long)
    try V.apply(layerID:line,shape:0,operation:.move(command:14,role:.controlOut,target:Vec2(119,47),link:.free),
                time:1,keyed:true,in:&long)
    let before = long
    try V.apply(layerID:line,shape:0,operation:.magnet(samples:[Vec2(110,50),Vec2(120,50)],radius:4,
                strength:1,restore:true,anchors:[13]),time:1,keyed:true,in:&long)
    let measured = try V.magnetReport([13],shape:0,time:1,before:before.layers[0],after:long.layers[0])
    check(measured.contains("#13 出柄 119,47 → ") && !measured.contains("锚 ") &&
          long.layers[0].vectorArt(at:1) == before.layers[0].vectorArt(at:0),"handle-only recovery past first inspection page")
    let complete = long
    let miss = try V.apply(layerID:line,shape:0,operation:.magnet(samples:[.zero,.unitX],radius:3,
                           strength:1,restore:false,anchors:[13]),time:1.5,keyed:true,in:&long)
    check(miss == 0 && long == complete,"a miss does not split the track or create an empty key")
}

// Mesh: use actual AppModel commit, native cage fold checks and SVG exports.
app.project = Project(name:"网格磁笔")
app.project.canvasWidth = 300; app.project.canvasHeight = 180; app.project.duration = 3
app.project.backgroundHex = "#102A36"; app.project.transparentBackground = false
let bounds = Rect(minX:30,minY:20,maxX:270,maxY:160)
let card = VectorArt(shapes:[
    VectorShape(fillHex:"#34726A",commands:Shapes.rect(bounds)),
    VectorShape(fillHex:"#FFD081",commands:Shapes.circle(center:bounds.center,r:10))
])
app.project.layers = [Layer(id:id,name:"叶芯",kind:.vector,art:card,pivot:bounds.center,bounds:bounds)]
try app.project.setWarpCage(layerID:id,columns:2,rows:2,vertex:4,offset:Vec2(4,0),time:0)
let gridBefore = app.project
reject("an anchor mask never falls back to all warp controls") {
    try edit(.magnet(samples:[Vec2(154,90),Vec2(156,98)],radius:32,strength:1,restore:false,anchors:[1]),at:1,keyed:true,shape:-1)
}
check(app.project == gridBefore,"restricted cage rejection is atomic")
let center = bounds.center+Vec2(4,0), destination = center+Vec2(42,-15)
try edit(.magnet(samples:[center,destination],radius:32,strength:1,restore:false),at:1,keyed:true,shape:-1)
let meshChanged = app.project
check(app.history.undo(current:meshChanged,time:1)?.0 == gridBefore,"mesh stroke one undo")
check(app.history.redo(current:gridBefore,time:1)?.0 == meshChanged,"mesh stroke redo")
check(close(app.project.layers[0].warpCage!.sample(at:1)!.controls[4],destination),"mesh control moved locally")
reject("mesh fold transaction rejected") {
    try edit(.magnet(samples:[destination,Vec2(336,75)],radius:16,strength:1,restore:false),
             at:1,keyed:true,shape:-1)
}
check(app.project == meshChanged,"fold error atomic")
try edit(.magnet(samples:[Vec2(150,75),Vec2(230,75)],radius:18,strength:1,restore:true),at:2,keyed:true,shape:-1)
check(app.project.layers[0].warpCage!.sample(at:2)!.controls == gridBefore.layers[0].warpCage!.sample(at:0)!.controls,"mesh exact frame zero")
check(app.project.layers[0].warpCage!.rest == gridBefore.layers[0].warpCage!.rest,"mesh UV unchanged")
try ProjectPack.save(app.project,audioURL:nil,to:file("Cage.animuse-pack"))
let openedCage = try ProjectPack.load(Data(contentsOf:file("Cage.animuse-pack"))).0
check(openedCage == app.project,"mesh frame/reverse restored after reopening")
for (t,name) in [(0.0,"Before"),(1.0,"Push"),(2.0,"Reverse")] {
    try StandaloneSVG.encode(openedCage,time:t).write(to:file("Cage-\(name).svg"))
}

// A small original production fixture. Every contour is editable. The
// changing tail is authored only via the same native edit operations.
var fish = Project(name:"月潮 · 尾鳍")
fish.canvasWidth = 768; fish.canvasHeight = 432; fish.duration = 3.5; fish.fps = 24
fish.transparentBackground = false; fish.backgroundHex = "#0B2231"
fish.backgroundGradient = Gradient(fromHex:"#164357",toHex:"#06192D",angleDeg:70)
@discardableResult
func path(_ title:String,_ xy:[(Double,Double)],_ color:String?,_ line:String? = nil,
          _ width:Double = 0, smooth:Bool = true) throws -> UUID {
    try V.draw(name:title,points:xy.map {Vec2($0.0,$0.1)},smooth:smooth,tolerance:0,
               closed:color != nil,fill:color,stroke:line,width:width,appendTo:nil,in:&fish)
}
func disk(_ title:String,_ x:Double,_ y:Double,_ r:Double,_ color:String,_ line:String? = nil) {
    let shape = VectorShape(fillHex:color,strokeHex:line,strokeWidth:line == nil ? 0 : 1.5,
                             commands:Shapes.circle(center:Vec2(x,y),r:r))
    let art = VectorArt(shapes:[shape])
    fish.layers.append(Layer(name:title,kind:.vector,order:fish.maxOrder+10,art:art,pivot:art.bounds.center,bounds:art.bounds))
}
disk("水月",403,211,171,"#205362")
disk("月晕",403,211,185,"#00000000","#54969288")
for i in 0...4 {
    let y = 58+Double(i)*69
    try path("涟漪 \(i)",[(0,y),(121,y-12),(234,y+14),(372,y-12),(581,y+3),(700,y-24),(768,y-11)],nil,"#86D7BD29",1.4)
}
for (i,d) in [(96.0,174.0,5.0),(122,114,8),(97,94,2),(229,339,5),(197,350,2),
              (615,183,14),(653,146,7),(647,100,13),(703,94,3),(683,265,4),(679,243,2),
              (316,50,3),(255,91,2),(493,336,3),(540,343,9)].enumerated() {
    disk("气泡 \(i)",d.0,d.1,d.2,"#6CD8BC22","#84CBB9AA")
    if d.2 > 6 { disk("微光 \(i)",d.0-0.38*d.2,d.1-0.42*d.2,1.8,"#CFEDE0") }
}
try path("背鳍",[(316,175),(363,112),(415,111),(479,162),(404,185)],"#DE5843")
try path("下鳍",[(340,251),(372,303),(422,310),(403,267)],"#CF4A3D")
let tail = try path("尾鳍 · 磁笔与曲率",[(337,219),(235,153),(139,123),(191,215),(144,303),(234,280)],"#F4754B","#FFC880",2.5)
fish.layers[fish.layerIndex(tail)!].art?.shapes[0].gradient = Gradient(fromHex:"#FAAE50",toHex:"#D9483E",angleDeg:105)
try V.apply(layerID:tail,shape:0,operation:.move(command:2,role:.controlIn,target:Vec2(158,96),link:.mirrored),
            time:0,keyed:false,in:&fish)
try path("鱼身",[(276,216),(379,154),(473,147),(543,174),(588,216),(546,256),(461,279),(366,262)],"#FFB351")
fish.layers[fish.layers.count-1].art?.shapes[0].gradient = Gradient(fromHex:"#FB7842",toHex:"#FFD375",angleDeg:87)
try path("暖斑",[(280,211),(379,153),(454,146),(416,176),(358,183),(318,219)],"#E6533E")
try path("腹鳞",[(322,238),(408,254),(498,250),(578,226),(524,265),(453,277),(376,265)],"#FFE6AA")
for i in 0..<5 {
    let x = 348+Double(i)*26
    let y = 196 - Double(i)*2.5
    try path("鳞片 \(i)",[(x,y),(x-8,y+10),(x,y+20)],nil,"#FFE9ABBA",2.4)
    if i > 0 { try path("鳞光 \(i)",[(x-12,y+24),(x-18,y+34),(x-12,y+43)],nil,"#FFE9AB99",2) }
}
try path("胸鳍",[(462,221),(426,233),(408,264),(451,251)],"#DE5944")
try path("鳃",[(499,172),(481,211),(496,244)],nil,"#BE503E",3)
disk("眼白",537,198,16,"#FFEFC6")
disk("眼睛",541,196,10,"#102638")
disk("亮点",544,192,3.3,"#F6FBF8")
try path("唇线",[(555,224),(568,223),(583,217)],nil,"#A24838",3)
for i in 0...3 {
    let x = 60 + Double(i)*207
    try path("水草 \(i)",[(x-21,452),(x-61,365),(x-28,377),(x,432)],"#1F5A5B")
    try path("叶片 \(i)",[(x-8,455),(x+24,343),(x+58,307),(x+42,386)],"#23716B")
    try path("叶脉 \(i)",[(x+5,435),(x+22,389),(x+51,321)],nil,"#5C9D88",1.5)
}
let app2 = AppModel()
app2.project = fish
func tailEdit(_ op:V.Operation,_ time:Double) throws {
    app2.currentTime = time
    try app2.commitVectorEdit(layerID:tail,shape:0,operation:op,time:time,keyed:true,
                              epoch:app2.documentEpoch,revision:app2.revision)
}
try tailEdit(.curvature(command:2,amount:0),1)
check(app2.history.undo(current:app2.project,time:1)?.0 == fish,"native curvature undo restores no keys")
check(app2.history.redo(current:fish,time:1)?.0 == app2.project,"native curvature redo")
try tailEdit(.magnet(samples:[Vec2(144,303),Vec2(165,269),Vec2(204,252)],radius:70,strength:1,restore:false),2)
try tailEdit(.magnet(samples:[Vec2(139,123),Vec2(191,215),Vec2(204,252),Vec2(234,280)],
                     radius:85,strength:1,restore:true,falloff:.constant),3)
try ProjectPack.save(app2.project,audioURL:nil,to:file("Moon-Tide.animuse-pack"))
let reopened = try ProjectPack.load(Data(contentsOf:file("Moon-Tide.animuse-pack"))).0
check(reopened == app2.project,"curve, linked handle and sweep roundtrip")
check(reopened.layer(tail)?.vectorArt(at:0) == reopened.layer(tail)?.vectorArt(at:3),"frame 3 exactly resets animated tail")
for (t,name) in [(0.0,"Rest"),(0.5,"Half"),(1.0,"Peak"),(2.0,"Sweep"),(3.0,"Reverse")] {
    try StandaloneSVG.encode(reopened,time:t).write(to:file("Moon-\(name).svg"))
}
try HTMExport.encode(project:reopened,audio:nil).write(to:file("Moon-Tide.html"),atomically:true,encoding:.utf8)
app2.project = reopened
try tailEdit(.move(command:5,role:.controlIn,target:Vec2(241,335),link:.aligned),2)
check(app2.project != reopened,"reopened points remain editable")
try StandaloneSVG.encode(app2.project,time:2).write(to:file("Moon-Reedit.svg"))
print("PASS VectorAuthoring: \(checks) assertions, wire-equivalent strokes, edit/undo, cubic remap error \(largest), cage, frame-zero restore, project reload, SVG + HTML")

// A mixed drawing, with motion independent of the shape being transferred.
// The reference layer is hidden. Pixel proof must be from the edited subject.
do {
    let host = AppModel()
    var p = Project(name:"折纸与绸带")
    p.canvasWidth = 320; p.canvasHeight = 240; p.duration = 2.5; p.fps = 24
    p.backgroundHex = "#102638"; p.transparentBackground = false
    let subject = try V.draw(name:"折纸",points:[Vec2(60,58),Vec2(188,58),Vec2(188,146),Vec2(60,146)],
        smooth:false,tolerance:0,closed:true,fill:"#FFC875",stroke:nil,width:0,appendTo:nil,in:&p)
    for points in [[Vec2(36,182),Vec2(112,182)],[Vec2(128,182),Vec2(222,182)]] {
        try V.draw(name:"折纸",points:points,smooth:false,tolerance:0,closed:false,fill:nil,
                   stroke:"#E66844",width:8,appendTo:subject,in:&p)
    }
    let outline = [Vec2(254,105),Vec2(225,35),Vec2(135,16),Vec2(65,28),
                   Vec2(22,95),Vec2(66,140),Vec2(148,156),Vec2(225,140)]
    let stencil = try V.draw(name:"花瓣",points:outline,smooth:true,tolerance:0,closed:true,
        fill:"#CC22AA",stroke:nil,width:0,appendTo:nil,in:&p)
    p.layers[1].visible = false
    for (i,j,v) in [(1,1,Vec2(112,214)),(2,0,Vec2(128,214))] {
        try V.apply(layerID:subject,shape:i,operation:.move(command:j,role:.anchor,target:v,link:.free),
                    time:2,keyed:true,in:&p)
    }
    p.layers[0].pointAnimation!.keys[0].curveWindow = Vec2(0.1,0.87)
    let old = p.layers[0], oldTrack = old.pointAnimation!, ref = p.layers[1]
    host.project = p; host.currentTime = 1
    func commit(_ operation:V.Operation,_ slot:Int,_ keyed:Bool) throws {
        let changed = try host.commitVectorEdit(layerID:subject,shape:slot,operation:operation,time:host.currentTime,
            keyed:keyed,epoch:host.documentEpoch,revision:host.revision)
        check(changed > 0,"one intentional source edit")
    }
    let morph = V.Operation.morph(reference:stencil,shape:0,direction:.auto,seam:0)
    let weld = V.Operation.weld(other:2,ends:.endStart,tolerance:16)
    try commit(morph,0,true)
    let result = host.project, changed = result.layers[0], track = changed.pointAnimation!
    check(changed.art?.pointTopology == ["MCCCCCCCCZ","ML","ML"],"4 straight edges -> 8 exact cubics")
    check(changed.pivot == old.pivot && changed.art!.shapes[0].fillHex == "#FFC875" && result.layers[1] == ref,"no reference edits, style transfer or pivot change")
    check(track.keys.map(\.time) == [0,1,2] && track.keys[0].id == oldTrack.keys[0].id &&
          track.keys[2].id == oldTrack.keys[1].id,"original key IDs survive remap")
    var maxDrift = 0.0
    for n in 0...240 {
        let t = Double(n)/120
        let a = old.vectorArt(at:t)!, b = changed.vectorArt(at:t)!
        for slot in [1,2] {
            for i in 0...1 {
                let e = position(a,i,shape:slot).distance(to:position(b,i,shape:slot))
                maxDrift = max(maxDrift,e)
                check(e < 1e-8,"unrelated eased motion survives insertion")
            }
        }
    }
    let posed = changed.vectorArt(at:1)!.shapes[0].commands
    check(Set(posed.compactMap(\.endPoint)) == Set(outline),"exact reference endpoints")
    check(posed.first?.endPoint == posed[posed.count-2].endPoint,"closed seam")
    let details = track.keys.map { ($0.id,$0.time,$0.hold,$0.curveWindow) }
    try commit(weld,1,false)
    let joined = host.project, line = joined.layers[0]
    check(line.art?.pointTopology == ["MCCCCCCCCZ","MCC"],"one editable welded stroke")
    for (n,k) in line.pointAnimation!.keys.enumerated() {
        let d = details[n]
        check(k.id == d.0 && k.time == d.1 && k.hold == d.2 && k.curveWindow == d.3,"weld preserves metadata")
    }
    for n in 0...48 {
        let t = Double(n)/24, before = changed.vectorArt(at:t)!, after = line.vectorArt(at:t)!
        let l = position(before,1,shape:1), r = position(before,0,shape:2)
        check(close(position(after,1,shape:1),(l+r)/2),"single shared animated knot")
        check(before.shapes[0] == after.shapes[0],"welding never touches upper shape")
    }
    check(host.history.undoStack.count == 2 && host.history.undo(current:joined,time:1)?.0 == result,"one undo restores both strokes on every frame")
    check(host.history.redo(current:result,time:1)?.0 == joined,"redo canonical topology")
    try ProjectPack.save(joined,audioURL:nil,to:file("Ribbon.animuse-pack"))
    let opened = try ProjectPack.load(Data(contentsOf:file("Ribbon.animuse-pack"))).0
    check(opened == joined,"editable topology survives reopening")
    try StandaloneSVG.encode(p,time:0).write(to:file("Ribbon-Original.svg"))
    for (time,name) in [(0.0,"Rest"),(0.5,"Tween"),(1,"Match"),(2,"Exit")] {
        try StandaloneSVG.encode(opened,time:time).write(to:file("Ribbon-\(name).svg"))
    }
    try HTMExport.encode(project:opened,audio:nil).write(to:file("Ribbon.html"),atomically:true,encoding:.utf8)
    host.project = opened
    let before = opened.layers[0].vectorArt(at:1)!
    try commit(.move(command:1,role:.anchor,target:Vec2(120,163),link:.free),1,true)
    let after = host.project.layers[0].vectorArt(at:1)!
    let delta = position(after,1,shape:1)-position(before,1,shape:1)
    check(close(position(after,1,.controlIn,shape:1),position(before,1,.controlIn,shape:1)+delta) &&
          close(position(after,2,.controlOut,shape:1),position(before,2,.controlOut,shape:1)+delta),"single moved seam owns both arms")
    try StandaloneSVG.encode(host.project,time:1).write(to:file("Ribbon-Edit.svg"))
    func denied(_ why:String,_ op:V.Operation,_ slot:Int,_ keyed:Bool,_ source:Project) {
        var copy = source
        reject(why) { try V.apply(layerID:subject,shape:slot,operation:op,time:1,keyed:keyed,in:&copy) }
        check(copy == source,why+" no partial writes")
    }
    denied("morph needs an explicit key",morph,0,false,p)
    denied("sample must differ",.morph(reference:subject,shape:0,direction:.auto,seam:0),0,true,p)
    denied("invalid seam",.morph(reference:stencil,shape:0,direction:.reverse,seam:8),0,true,p)
    denied("open vs closed",morph,1,true,p)
    denied("same layer indexed pair",.weld(other:2,ends:.endStart,tolerance:512),0,false,p)
    denied("tolerance",.weld(other:2,ends:.endStart,tolerance:15.99),1,false,p)
    denied("wrong direction",.weld(other:2,ends:.startStart,tolerance:16),1,false,p)
    denied("key-only weld",weld,1,true,p)
    var mixed = p; mixed.layers[0].art!.shapes[2].strokeHex = "#00BB66"
    denied("paint mismatch",weld,1,false,mixed)
    mixed = p; mixed.layers[0].pointAnimation!.keys[1].positions[6].y -= 1
    denied("a later pose is out of range",weld,1,false,mixed)
    mixed = p; mixed.layers[0].art!.shapes[1].pointRig = [0,0]
    denied("never delete imported pin indices",weld,1,false,mixed)
    denied("never redirect imported pin indices",morph,0,true,mixed)
    var manual = p
    try V.apply(layerID:subject,shape:0,operation:.morph(reference:stencil,shape:0,direction:.reverse,seam:4),
                time:1,keyed:true,in:&manual)
    let path = manual.layers[0].vectorArt(at:1)!
    check(position(path,0) == outline[4] && position(path,1) == outline[3],"manual phase and reversed orientation")
    var back = p
    try V.apply(layerID:subject,shape:2,operation:.weld(other:1,ends:.startEnd,tolerance:16),
                time:1,keyed:false,in:&back)
    check(position(back.layers[0].art!,0,shape:1) == Vec2(222,182),"reversed selection remains in original painting slot")
    var ring = Project()
    let ringID = try V.draw(name:"闭环",points:[Vec2(10,10),Vec2(110,10),Vec2(80,90),Vec2(14,14)],smooth:true,
        tolerance:0,closed:false,fill:nil,stroke:"#FFDD44",width:2,appendTo:nil,in:&ring)
    try V.apply(layerID:ringID,shape:0,operation:.weld(other:0,ends:.endStart,tolerance:6),time:0,keyed:false,in:&ring)
    check(ring.layers[0].art?.pointTopology == ["MCCCZ"] && position(ring.layers[0].art!,0) == Vec2(12,12),"self-close seam")
    print("PASS Topology: \(checks) cumulative checks, 241 sampled poses, unrelated max drift \(maxDrift), reopened Ribbon SVG/HTML, edit + undo")
}
