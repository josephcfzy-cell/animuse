import Foundation

var checks = 0
func check(_ condition:@autoclosure () -> Bool,_ message:String) {
    checks += 1
    if !condition() { fatalError(message) }
}
func close(_ a:Double,_ b:Double,_ message:String,_ tolerance:Double = 1e-8) {
    check(abs(a-b) <= tolerance,"\(message): \(a) ≠ \(b)")
}
func sameArt(_ a:VectorArt,_ b:VectorArt,_ message:String,_ tolerance:Double = 1e-8) {
    let ar = PointEditing.points(in:a), br = PointEditing.points(in:b)
    check(ar.count == br.count,message+" topology")
    for (x,y) in zip(ar,br) {
        check(x.ref == y.ref,message+" point identity")
        close(x.position.x,y.position.x,message+" x",tolerance)
        close(x.position.y,y.position.y,message+" y",tolerance)
    }
}
func bytes(_ s:String) -> Data { Data(s.utf8) }

let output = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
var p = Project(name:"同拓扑口型 · compatible vector switches")
p.canvasWidth = 220; p.canvasHeight = 120
try p.setFrameRate(numerator:30_000,denominator:1001)
p.duration = p.frameClock.seconds(24)
p.backgroundHex = "#FFFFFF"
p.transparentBackground = true
let clock = p.frameClock
var outer = Layer(name:"特写",kind:.group,order:0)
outer.anim.x.keys = [Keyframe(time:0,value:5)]
var group = Layer(name:"嘴型",kind:.switchLayer,parentID:outer.id,order:1)
outer.childIDs = [group.id]
func art(_ center:Vec2, _ radius:Double, _ fill:String) -> VectorArt {
    VectorArt(shapes:[VectorShape(fillHex:fill,commands:Shapes.circle(center:center,r:radius))])
}
var a = Layer(name:"低头",kind:.vector,parentID:group.id,order:4,art:art(Vec2(44,60),13,"#FF0033"))
var b = Layer(name:"抬头",kind:.vector,parentID:group.id,order:2,art:art(Vec2(150,60),19,"#284CFF"))
a.bounds = a.art!.bounds; b.bounds = b.art!.bounds
a.anim.x.keys = [Keyframe(time:0,value:-2)]
b.anim.x.keys = [Keyframe(time:0,value:8)]
group.childIDs = [a.id,b.id]
let cut = clock.seconds(12) + 0.5/clock.rate
group.anim.switchIndex.keys = [Keyframe(time:cut,value:1),
                              Keyframe(time:clock.seconds(23),value:0)]
p.layers = [b,group,a,outer]  // Reverse array order and exposure/draw order.
let original = p
try ProjectFile.validate(p)
var originalAtEndpoints = [Double:Data]()
for t in [0,cut,clock.seconds(23)] { originalAtEndpoints[t] = try StandaloneSVG.encode(p,time:t) }
let held = Pose(project:p,time:cut/2)
check(held.activeChild[group.id] == a.id && held.switchDrawings.isEmpty,"old hold defaults")
try VectorSwitchInterpolation.set(group.id,enabled:true,in:&p)
try ProjectFile.validate(p)
check(p.layer(group.id)?.switchChildInterpolation == true,"opt in")
check(p.layer(group.id)?.anim.switchIndex == original.layer(group.id)?.anim.switchIndex,"discrete keys unchanged")
check(p.layer(a.id) == original.layer(a.id) && p.layer(b.id) == original.layer(b.id),"source drawings unchanged")
func endpoint(_ time:Double,_ expected:UUID) throws {
    let pose = Pose(project:p,time:time)
    check(pose.activeChild[group.id] == expected && pose.switchDrawings.isEmpty,"exact endpoint unchanged")
    let svg = try StandaloneSVG.encode(p,time:time)
    if let legacy = originalAtEndpoints[time] { check(svg == legacy,"endpoint SVG byte-identical") }
}
try endpoint(0,a.id); try endpoint(cut,b.id); try endpoint(clock.seconds(23),a.id)
func center(_ p:Project,_ t:Double) -> (Double,Double,UUID,Int) {
    let pose = Pose(project:p,time:t)
    let id = pose.activeChild[group.id]!
    let chosen = p.layer(id)!
    let selected = VectorPointPose(layer:chosen,pose:pose)!.canvas
    let anchors = PointEditing.points(in:selected).map(\.position.x)
    let left = anchors.min()!, right = anchors.max()!
    check(pose.isVisible(chosen),"current child visible")
    check(!pose.isVisible(p.layer(id == a.id ? b.id : a.id)!),"only one child painted")
    return ((left+right)/2,(right-left)/2,id,pose.switchDrawings.count)
}
func expected(_ t:Double,_ cut:Double) -> (Double,Double,UUID,Int) {
    let begin = 47.0, end = 163.0, last = clock.seconds(23)
    if t == 0 || t >= last { return (begin,13,a.id,0) }
    if t == cut { return (end,19,b.id,0) }
    if t < cut {
        let u = t/cut
        return (begin+(end-begin)*u,13+6*u,a.id,1)
    }
    let u = (t-cut)/(last-cut)
    return (end+(begin-end)*u,19-6*u,b.id,1)
}

let manifest = try (0..<24).map { frame -> [String:Any] in
    let t = clock.seconds(frame), actual = center(p,t), gold = expected(t,cut)
    close(actual.0,gold.0,"frame \(frame) center"); close(actual.1,gold.1,"frame \(frame) radius")
    check(actual.2 == gold.2 && actual.3 == gold.3,"frame \(frame) active and morph")
    let svg = try StandaloneSVG.encode(p,time:t)
    try svg.write(to:output.appendingPathComponent(String(format:"%02d.svg",frame)))
    return ["frame":frame,"x":gold.0,"radius":gold.1,"red":gold.2 == a.id]
}
try JSONSerialization.data(withJSONObject:manifest,options:.sortedKeys).write(to:output.appendingPathComponent("frames.json"))
let mid = cut/2
let middle = Pose(project:p,time:mid)
check(middle.switchDrawings.keys.sorted(by:{ $0.uuidString < $1.uuidString }) == [a.id],"one live drawing")
check(middle.switchDrawings[a.id]?.shapes[0].fillHex == a.art?.shapes[0].fillHex,"no temporary cross-fade")
let x0 = middle.layerTransform[a.id]!.apply(.zero).x
let Y = VectorPointPose(layer:a,pose:middle)!.posed
let raster = RenderInputs.pointFrame(layer:a,pose:middle)!
sameArt(raster.art!,Y,"Metal input uses actual in-between geometry")
check(raster.bounds == Y.bounds && raster.boneIDs.isEmpty,"Metal local bounds follow new art without double skinning")
let pa = PointEditing.points(in:a.art!), pb = PointEditing.points(in:b.art!), py = PointEditing.points(in:Y)
for i in pa.indices {
    close(py[i].position.x+x0,(pa[i].position.x+3+pb[i].position.x+13)/2,"interpolated original Bézier handles")
    close(py[i].position.y,(pa[i].position.y+pb[i].position.y)/2,"interpolated Y")
}
var moving = p
let drawing = moving.layerIndex(b.id)!
let shifted = b.art!.transformed(by:.translation(Vec2(0,12)))
try moving.layers[drawing].keyVectorArt(shifted,at:cut,easing:.linear)
try ProjectFile.validate(moving)
let animated = Pose(project:moving,time:mid)
let animatedArt = VectorPointPose(layer:a,pose:animated)!.posed
close(animatedArt.bounds.center.y,63,"keyed child art is sampled at the same pose time")
let pack = output.appendingPathComponent("Mouth.animuse-pack")
try ProjectPack.save(p,audioURL:nil,to:pack)
let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
check(reopened == p,"save/reopen retains opt-in and exact fractional keys")
let opts = HTMExport.Options(maxFrames:32,everySourceFrame:true)
let playback = HTMExport.encode(project:reopened,audio:nil,options:opts)
check(!playback.isEmpty && playback.contains("\"ptf\":"),"HTML interpolated paths")
try bytes(playback).write(to:output.appendingPathComponent("Mouth.html"))
let nativeMid = try StandaloneSVG.encode(p,time:mid), reopenedMid = try StandaloneSVG.encode(reopened,time:mid)
check(nativeMid == reopenedMid,"reopened standalone SVG")
let legacyMid = try StandaloneSVG.encode(original,time:mid)
check(nativeMid != legacyMid,"isolated primary C fixture detects old hard switch")

var changed = p
let ai = changed.layerIndex(a.id)!, bi = changed.layerIndex(b.id)!, gi = changed.layerIndex(group.id)!
changed.layers[bi].art?.shapes[0].commands.removeLast()
check(Pose(project:changed,time:mid).switchDrawings.isEmpty,"after topology edit, fallback to hold")
try VectorSwitchInterpolation.set(group.id,enabled:false,in:&changed)
let invalid = changed
do { try VectorSwitchInterpolation.set(group.id,enabled:true,in:&changed); fatalError("invalid topology accepted") }
catch VectorSwitchInterpolation.Problem.artwork { check(changed == invalid,"invalid operation is atomic") }
changed = p
changed.layers[gi].anim.switchIndex.muted = true
check(Pose(project:changed,time:mid).switchDrawings.isEmpty,"mute preserves discrete setup")
changed = p
changed.layers[bi].anim.opacity.defaultValue = 0.5
changed.layers[bi].anim.opacity.keys = [Keyframe(time:0,value:0.5)]
check(Pose(project:changed,time:mid).switchDrawings.isEmpty,"unequal layer opacity safely holds")
changed = p
changed.layers[bi].visible = false
check(Pose(project:changed,time:mid).switchDrawings.isEmpty,"hidden target safely holds")
changed = p
changed.layers[ai].switchChildInterpolation = true
do { try ProjectFile.validate(changed); fatalError("non-switch enabled") }
catch VectorSwitchInterpolation.Problem.owner { check(true,"invalid stored owner rejected") }
changed = p
try VectorSwitchInterpolation.set(group.id,enabled:false,in:&changed)
check(changed == original,"disable restores original project exactly")

// The .moho file's switch timestamps are integer frames. Refuse to pretend
// that rounding preserves the shape trajectory of a fractional cut.
let effective = try MohoExchange.encode(p)
check(effective.preview.project.layer(group.id)?.switchChildInterpolation != true,"fractional .moho fallback is honest")
check(effective.preview.notes.contains { $0.contains("含非整帧鍵") || $0.contains("含非整帧键") },"fractional .moho note")
var exact = p
exact.layers[gi].anim.switchIndex.keys[0].time = clock.seconds(12)
let encoded = try MohoExchange.encode(exact)
try encoded.bytes.write(to:output.appendingPathComponent("Mouth.moho"))
let reimport = try MohoExchange.decode(encoded.bytes,name:exact.name).project
check(reimport.layer(group.id)?.switchChildInterpolation == true,".moho bool roundtrip")
for frame in [0,1,5,6,11,12,13,17,22,23] {
    let time = clock.seconds(frame)
    let x = Pose(project:exact,time:time), y = Pose(project:reimport,time:time)
    guard let id = x.activeChild[group.id], let actual = reimport.layer(id), let model = exact.layer(id) else {
        fatalError("missing reimported source")
    }
    check(y.activeChild[group.id] == id,"Moho active child at frame \(frame)")
    let gold = VectorPointPose(layer:model,pose:x)!.canvas
    let copy = VectorPointPose(layer:actual,pose:y)!.canvas
    sameArt(gold,copy,"Moho source/pose at frame \(frame)",1e-7)
}
print("PASS \(checks) switch-interpolation checks: legacy holds, exact endpoints, fractions at \(clock.label) fps, every Bézier point, nested transforms, SVG+HTML+pack, and scoped .moho flag reimport")
