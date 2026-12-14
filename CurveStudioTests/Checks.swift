let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
var n = 0
func check(_ test: Bool, line: Int = #line) {
    precondition(test, "line \(line)")
    n += 1
}
func reject(_ p: Project, _ f: (inout Project) throws -> Void) {
    var q = p
    do { try f(&q); fatalError("incorrectly accepted") }
    catch { check(q == p) }
}
var p = Project(name:"双星 · 交会")
p.canvasWidth = 640; p.canvasHeight = 360; p.duration = 4; p.fps = 12
func artLayer(_ name:String, _ shapes:[VectorShape], _ index:Int) -> Layer {
    let art = VectorArt(shapes:shapes)
    return Layer(name:name,kind:.vector,order:index,art:art,bounds:art.bounds)
}
func circle(_ x:Double, _ y:Double, _ r:Double, _ color:String, _ alpha:Double = 1) -> VectorShape {
    VectorShape(fillHex:color,commands:Shapes.circle(center:Vec2(x,y),r:r),opacity:alpha)
}
var sky = [VectorShape(fillHex:"#101F38",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:640,maxY:360)))]
for i in 0..<100 {
    sky.append(circle(Double((i*479)%640),Double((i*73)%295),Double(i%3+1)*0.42,"#DAEBFD",0.64))
}
sky.append(circle(460,68,36,"#E8C999"))
sky.append(circle(449,58,33,"#101F38"))
for i in 0...2 {
    let pts = (0...80).map { j -> Vec2 in
        let h = 292.0 + Double(i) * 23 + sin(Double(j)*0.15+Double(i)*3)*17
        return Vec2(Double(j*8),h)
    }
    sky.append(VectorShape(fillHex:["#354D6B","#223855","#0B152E"][i],commands:Shapes.polygon(pts + [Vec2(640,360),Vec2(0,360)])))
}
p.layers = [artLayer("星野",sky,0)]
func probe(_ name:String,_ color:String,_ x:[Double],_ y:[Double],_ sign:Int) -> Layer {
    var shapes = [circle(0,0,28,color,0.12),circle(0,0,19,color,0.25)]
    for i in 1...5 { shapes.append(circle(Double(sign*i*10),0,Double(6-i),color,0.8)) }
    shapes.append(circle(0,0,10,color))
    var layer = artLayer(name,shapes,sign+3)
    layer.anim.x.keys = x.enumerated().map { Keyframe(time:Double($0.offset),value:$0.element,easing:.linear) }
    layer.anim.y.keys = y.enumerated().map { Keyframe(time:Double($0.offset),value:$0.element,easing:.linear) }
    return layer
}
p.layers.append(probe("琥珀","#FFB151",[54,132,286,480,586],[165,137,107,98,130],-1))
p.layers.append(probe("冰蓝","#58EAF6",[575,428,351,206,76],[203,210,250,217,181],1))
let tokens = ["layer:琥珀:x","layer:琥珀:y","layer:冰蓝:x","layer:冰蓝:y"]
let name = "轨道交会"
try CurveStudio.group(name,channels:tokens,in:&p)
try CurveStudio.view(name,from:1,to:3,scale:.normalized,colors:[1,5,0,9],in:&p)
func proof(_ q:Project, _ title:String) throws {
    let url = out.appendingPathComponent(title+".animuse-pack")
    try ProjectPack.save(q,audioURL:nil,to:url)
    let restored = try ProjectPack.loadSources(Data(contentsOf:url)).project
    check(restored == q)
    let html = HTMExport.encode(project:restored,audio:nil,options:.init(fps:12))
    try html.write(to:out.appendingPathComponent(title+".html"),atomically:true,encoding:.utf8)
}
try proof(p,"Before")
let vm = AppModel(); vm.project = p
let rows = CurveStudio.available(p)
var session = vm.startCurves(rows:rows,group:name)
check(session.state.selected.count == 12)
try session.edit(.transform(anchor:1,shift:0.25,stretch:0.75,gain:1,offset:10))
let moved = session.state.project
try session.edit(.handles(Vec2(1.0/3,0),Vec2(2.0/3,1)))
let done = session.state.project
session.undo(); check(session.state.project == moved)
session.redo(); check(session.state.project == done)
check(vm.project == p)
try vm.commitCurves(session,visible:rows)
check(vm.history.undoStack.count == 1 && vm.selectedKeys.count == 12)
check(vm.history.undo(current:done,time:0)?.0 == p)
check(vm.history.redo(current:p,time:0)?.0 == done)
do { try vm.commitCurves(session,visible:rows); fatalError("accepted stale") } catch { check(vm.revision == 1) }
var replay = p
try CurveStudio.transform(name,from:1,to:3,shift:0.25,stretch:0.75,gain:1,offset:10,in:&replay)
try CurveStudio.handles(name,from:1.25,to:2.75,cp1:Vec2(1.0/3,0),cp2:Vec2(2.0/3,1),in:&replay)
check(replay == done)
try proof(done,"Orbit")
let live = CurveStudio.restore(done.curveGroups![0],in:done)
check(live.selected == vm.selectedKeys)
var renamed = done; renamed.layers[1].name = "改名"
check(CurveStudio.restore(done.curveGroups![0],in:renamed).selected == live.selected)
var linked = done; var link = LinkedScene(sourceID:"Ref",sourceName:"Fixture")
link.layers[UUID()] = done.layers[1].id; linked.linkedScenes = [link]
reject(linked) { q in _ = try CurveStudio.apply(.setValue(0),name,from:0,to:0,in:&q) }
reject(done) { q in try CurveStudio.transform(name,from:0,to:0,shift:1.25,stretch:1,gain:1,offset:0,in:&q) }
reject(done) { q in try CurveStudio.transform(name,from:0,to:0,shift:-1,stretch:1,gain:1,offset:0,in:&q) }
reject(done) { q in try CurveStudio.handles(name,from:0,to:1,cp1:Vec2(.nan,0),cp2:.zero,in:&q) }
reject(done) { q in try CurveStudio.handles(name,from:4,to:4,cp1:.zero,cp2:.zero,in:&q) }
reject(done) { q in try CurveStudio.group("same",channels:[tokens[0],tokens[0]],in:&q) }
for scale in CurveDeck.Scale.allCases {
    let plot = CurvePlot(project:done,baseline:p,lanes:live.lanes,scale:scale,window:0...4,samples:240)
    check(plot.series.count == 4)
    check(plot.inside(.zero,Vec2(1,1)).count == 20)
    for line in plot.series {
        let track = line.lane.row.track(in:done)!
        check(line.dots.count == 5 && line.before.count >= 241)
        for pt in line.line {
            let v = line.upper - (pt.y - line.origin) * line.unitsPerHeight
            check(abs(track.value(at:pt.x*4) - v) < 0.00001)
        }
        for dot in line.dots { check(plot.nearest(dot.position,size:Vec2(600,300),preferred:line.lane.row)?.ref == dot.ref) }
    }
    var changed = done
    let r = try plot.drag(Vec2(0.02,-0.01),snap:true,selection:live.selected,in:&changed)
    check(r.tracks == 4 && r.keys == 12)
    for line in plot.series {
        let key = line.lane.row.track(in:changed)!.keys[1]
        check(key.time == 16.0/12 && abs(key.value - line.dots[1].value - line.unitsPerHeight*0.01) < 1e-7)
    }
}
print("PASS CurveStudio: \(n) checks; four tracks, three scales, 12 stable selected keys, app draft, history, replay, pack, rejected edits")
// Exact pre-optimization tie policy: discrete holds use the last matching
// key, scalar motion uses the incoming segment. Include duplicate timestamps.
func linearScan(_ k: [Keyframe], _ discrete: Bool, _ t: Double) -> Double {
    if t < k[0].time { return discrete ? -10 : k[0].value }
    if t == k[0].time { return k[0].value }
    if t >= k.last!.time { return k.last!.value }
    if discrete { return k.last(where: { $0.time <= t })!.value }
    for (a,b) in zip(k,k.dropFirst()) where a.time <= t && t <= b.time {
        if b.time - a.time <= 1e-9 { return b.value }
        return a.value + (b.value - a.value)*a.curveValue((t-a.time)/(b.time-a.time))
    }
    fatalError("missing sample")
}
for discrete in [true,false] {
    let keys = (0..<90).map { i in
        Keyframe(time:Double(i / 3)/10,value:Double(i%13),easing:Easing.allCases[i%Easing.allCases.count])
    }
    let tr = Track(defaultValue:-10,isDiscrete:discrete,keys:keys)
    for i in -2...305 {
        let t = Double(i)/100
        check(tr.value(at:t) == linearScan(keys,discrete,t))
    }
}
print("PASS 616 additional binary-search regression samples including duplicate and subframe ties (\(n) checks total).")
