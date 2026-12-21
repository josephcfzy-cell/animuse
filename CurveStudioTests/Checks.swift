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
var replacedMotion = p
_ = try CurveStudio.apply(.neighborSmooth,name,from:1,to:1,in:&replacedMotion)
check(replacedMotion.layers[1].anim.x.keys[1].motion != nil)
try CurveStudio.handles(name,from:1,to:1,cp1:Vec2(0.3,0),cp2:Vec2(0.7,1),in:&replacedMotion)
check(replacedMotion.layers[1].anim.x.keys[1].motion == nil && replacedMotion.layers[1].anim.x.keys[1].easing == .bezier)
_ = try CurveStudio.apply(.easing(.linear),name,from:1,to:1,in:&replacedMotion)
check(replacedMotion.layers[1].anim.x.keys[1].cp1 == nil && replacedMotion.layers[1].anim.x.keys[1].cp2 == nil)
_ = try CurveStudio.apply(.easing(.bezier),name,from:1,to:1,in:&replacedMotion)
check(replacedMotion.layers[1].anim.x.keys[1].cp1 == CubicBezier.smooth.cp1 && replacedMotion.layers[1].anim.x.keys[1].cp2 == CubicBezier.smooth.cp2)
_ = try CurveStudio.apply(.neighborSmooth,name,from:1,to:1,in:&replacedMotion)
_ = try CurveStudio.apply(.easing(.linear),name,from:1,to:1,in:&replacedMotion)
check(replacedMotion.layers[1].anim.x.keys[1].motion == nil && replacedMotion.layers[1].anim.x.keys[1].easing == .linear)
check(replacedMotion.layers[1].anim.x.keys[0] == p.layers[1].anim.x.keys[0])
for nominal in [24_000,30_000,60_000] {
    var rational = p
    try rational.setFrameRate(numerator:nominal,denominator:1001)
    let clock = rational.frameClock
    let row = CurveStudio.available(rational).first { CurveStudio.external($0,in:rational) == tokens[0] }!
    let key = rational.layers[1].anim.x.keys[1]
    let selection = try CurveStudio.selection([row],from:key.time,to:key.time,in:rational)
    let destination = clock.seconds(Int((key.time * rational.frameRate).rounded()) + 3)
    _ = try CurveStudio.edit(.transform(anchor:key.time,shift:destination-key.time,stretch:1,gain:1,offset:0),selection:selection,in:&rational)
    check(rational.layers[1].anim.x.keys[1].time == destination)
}
var smoothed = p
let smoothRow = CurveStudio.available(p).first { CurveStudio.external($0,in:p) == tokens[0] }!
let smoothSelection = try CurveStudio.selection([smoothRow],from:1,to:2,in:p)
let smoothReport = try CurveStudio.smoothValues(selection:smoothSelection,strength:0.5,in:&smoothed)
check(smoothReport.keys == 2 && smoothReport.tracks == 1)
check(smoothed.layers[1].anim.x.keys[1].value == 151)
check(smoothed.layers[1].anim.x.keys[2].value == 296)
check(smoothed.layers[1].anim.x.keys.map(\.id) == p.layers[1].anim.x.keys.map(\.id))
check(smoothed.layers[1].anim.x.keys.map(\.time) == p.layers[1].anim.x.keys.map(\.time))
check(smoothed.layers[1].anim.x.keys[0] == p.layers[1].anim.x.keys[0] &&
      smoothed.layers[1].anim.x.keys[3] == p.layers[1].anim.x.keys[3] &&
      smoothed.layers[1].anim.y == p.layers[1].anim.y)
reject(p) { q in _ = try CurveStudio.smoothValues(selection:smoothSelection,strength:1.1,in:&q) }
var groupSmoothed = p
_ = try CurveStudio.smoothGroup(name,from:1,to:2,strength:0.5,in:&groupSmoothed)
check(groupSmoothed.layers[1].anim.x == smoothed.layers[1].anim.x)
check(groupSmoothed.layers[1].anim.x.keys.map(\.time) == p.layers[1].anim.x.keys.map(\.time))
reject(p) { q in _ = try CurveStudio.smoothGroup(name,from:1,to:2,strength:0,in:&q) }
try proof(p,"Before")
let vm = AppModel(); vm.project = p
let rows = CurveStudio.available(p)
var smoothingSession = vm.startCurves(rows:rows,group:name)
smoothingSession.state.selected = smoothSelection
try smoothingSession.smoothValues(strength:0.5)
check(smoothingSession.state.project == smoothed && smoothingSession.canUndo && vm.project == p)
smoothingSession.undo(); check(smoothingSession.state.project == p && smoothingSession.canRedo)
smoothingSession.redo(); check(smoothingSession.state.project == smoothed)
do { try smoothingSession.smoothValues(strength:0); fatalError("accepted zero smoothing strength") }
catch { check(smoothingSession.state.project == smoothed && vm.project == p) }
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

// Stage 24: holds coexist with live, independent action placements.
func checkCadence24() throws {
    let first = n
    var source = Project(name:"节拍 · 独立动作")
    source.canvasWidth = 300; source.canvasHeight = 140
    try source.setFrameRate(numerator:24000,denominator:1001)
    let clock = source.frameClock
    source.duration = clock.seconds(96)
    let stops = [0,6,36,78,96]
    func track(_ origin:Double,_ gain:Double) -> Track {
        var t = Track(defaultValue:origin)
        for i in stops {
            t.keys.append(Keyframe(time:clock.seconds(i),value:origin + gain*Double(i),easing:.linear))
        }
        return t
    }
    var actor = artLayer("星",[circle(30,48,8,"#FFB657")],0)
    actor.anim.x = track(10,1.5)
    var elbow = Bone(name:"肘",head:Vec2(120,60),length:28)
    elbow.anim.rotation = track(-40,0.7)
    source.bones = [elbow]; source.layers = [actor]
    source.camera.x = track(150,0.2); source.camera.y = track(70,0)
    var accent = LayerAnimation()
    accent.y.keys = [.init(time:0,value:-10,easing:.linear),.init(time:clock.seconds(24),value:10,easing:.linear)]
    let clip = ActionClip(name:"呼吸",duration:clock.seconds(24),bones:[:],layers:[actor.id:accent])
    try source.storeAction(clip)
    try source.linkAction(clipID:clip.id,name:"活引用",start:0,duration:clock.seconds(96),weight:0.7,repeats:4)
    let rows:[TimelineChannel] = [.camera(.x),.bone(elbow.id,.rotation),.layer(actor.id,.x)]
    let tokens = rows.map { CurveStudio.external($0,in:source) }
    try CurveStudio.group("整组",channels:tokens,in:&source)
    for (step,phase) in [(1,0),(2,0),(13,0),(23,15),(71,70),(72,0),(144,97),(Int(Int32.max),0)] {
        let vm = AppModel(); vm.project = source
        var draft = vm.startCurves(rows:rows,group:"整组")
        try draft.stepFrames(from:6,to:78,step:step,phase:phase)
        check(vm.project == source && vm.history.undoStack.isEmpty)
        try vm.commitCurves(draft,visible:rows)
        let p = vm.project
        check(p.actionList == source.actionList && p.actionInstanceList == source.actionInstanceList)
        check(p.layers[0].anim.y == actor.anim.y && p.camera.y == source.camera.y)
        for row in rows {
            let dst = row.track(in:p)!, src = row.track(in:source)!
            check(dst.keys.first == src.keys.first && dst.keys.suffix(2) == src.keys.suffix(2))
            check(dst.keys[1].id == src.keys[1].id)
        }
        var sampled = 6
        for f in 0...96 {
            if f >= 6 && f < 78 && (f-6)%step == phase { sampled = f }
            let ref = f < 6 || f >= 78 ? f : sampled
            let t = clock.seconds(f), previous = source.evaluatingActions(at:t), current = p.evaluatingActions(at:t)
            check(previous.layers[0].anim.y == current.layers[0].anim.y)
            for row in rows {
                let expected = row.track(in:source)!.value(at:clock.seconds(ref))
                let result = row.track(in:current)!.value(at:t)
                check(abs(expected-result) < 1e-8)
            }
        }
        let dest = out.appendingPathComponent("Cadence-\(step).animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:dest)
        let reopened = try ProjectPack.load(Data(contentsOf:dest)).0
        check(reopened == p)
        check(vm.history.undo(current:p,time:0)?.0 == source)
        check(vm.history.redo(current:source,time:0)?.0 == p)
        if step == 23 {
            let output = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:24,everySourceFrame:true))
            try Data(output.utf8).write(to:out.appendingPathComponent("Cadence.html"))
        }
    }
    var conflict = source
    var mark = LayerAnimation(); mark.x = accent.y
    var pose = BoneAnimation(); pose.rotation = accent.y
    let blocking = ActionClip(name:"抢占",duration:clock.seconds(24),bones:[elbow.id:pose],layers:[actor.id:mark])
    try conflict.storeAction(blocking)
    try conflict.linkAction(clipID:blocking.id,name:"叠加",start:clock.seconds(21),duration:clock.seconds(21),weight:0.06)
    func hold(_ p: inout Project,_ selected:[TimelineChannel]) throws {
        _ = try CurveStudio.holdFrames(selected,from:6,to:78,step:13,phase:0,in:&p)
    }
    reject(conflict) { try hold(&$0,rows) }
    reject(conflict) { try hold(&$0,[rows[0],rows[2]]) }
    reject(conflict) { try hold(&$0,[rows[1]]) }
    var cameraOnly = conflict
    try hold(&cameraOnly,[rows[0]])
    check(cameraOnly.bones == conflict.bones && cameraOnly.layers == conflict.layers)
    var changed = conflict
    changed.actionInstances?[1].muted = true
    try hold(&changed,rows)
    changed = conflict; changed.actionInstances?[1].weight = 0
    try hold(&changed,rows)
    changed = conflict; changed.actionInstances?[1].start = clock.seconds(78)
    try hold(&changed,rows)
    changed = conflict; changed.actions?[1].layers[actor.id]?.x.muted = true
    try hold(&changed,[rows[2]])
    changed = conflict; changed.actionInstances?[1].start = 0; changed.actionInstances?[1].duration = clock.seconds(6)
    reject(changed) { try hold(&$0,rows) }
    changed.actionInstances?[1].duration = clock.seconds(5)
    try hold(&changed,rows)
    changed = source; changed.bones[0].isIKTarget = true
    reject(changed) { try hold(&$0,rows) }
    changed = source; changed.layers[0].tags.append("animuse:linked:still")
    reject(changed) { try hold(&$0,rows) }
    for (step,phase) in [(0,0),(-1,0),(5,5),(3,-1),(Int.max,0)] {
        reject(source) { _ = try CurveStudio.holdFrames(rows,from:6,to:78,step:step,phase:phase,in:&$0) }
    }
    var long = Project(name:"长片"); long.fps = 60; long.duration = 3600
    long.camera.x.keys = [.init(time:0,value:1),.init(time:3600,value:100)]
    reject(long) { _ = try CurveStudio.holdFrames([.camera(.x)],from:0,to:216000,step:1,phase:0,in:&$0) }
    let keys = try CurveStudio.holdFrames([.camera(.x)],from:0,to:216000,step:50000,phase:135,in:&long)
    check(keys.count == 6)
    check(long.camera.x.keys.last?.time == 3600)
    print("PASS T10 cadence native: \(n-first) checks, one-frame to long holds, phase, FK & camera, action ownership, 8 exact archives, 1h timeline.")
}
try checkCadence24()
