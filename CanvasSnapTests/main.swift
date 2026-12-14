import Foundation

var count = 0
func check(_ pass: Bool, _ message: String) {
    guard pass else { print("FAIL",message); exit(1) }
    count += 1
}
func near(_ a: Vec2, _ b: Vec2) -> Bool { a.distance(to:b) < 1e-6 }
let g = CanvasSnap.Preset.grid16Angle45
for x in stride(from:-261,through:267,by:7) {
    for y in stride(from:-262,through:253,by:23) {
        let v = Vec2(Double(x),Double(y))
        let a = g.point(v/2), b = g.endpoint(v,from:a)
        check([a.x,a.y,b.x,b.y].allSatisfy { abs($0/16 - ($0/16).rounded()) < 1e-8 },"lattice")
        let d = b-a
        if d.length > 1e-6 {
            let q = (d.angle*Angle.rad2deg)/45
            check(abs(q-q.rounded()) < 1e-8,"45° exact")
        }
    }
}
check(near(CanvasSnap.Preset.grid8.point(Vec2(-3,6)),Vec2(0,8)),"signed grid")
check(CanvasSnap.Preset.angle15.angle(-368.8) == -375,"retains turns")
check(CanvasSnap.Preset.off.point(Vec2(11,23)) == Vec2(11,23),"unconstrained")
let a = Vec2(9,12)
let ray = CanvasSnap.Preset.angle15.endpoint(a+Vec2(35,23),from:a)
check(abs((ray-a).angle*Angle.rad2deg-30)<1e-7,"angle helper")
let art = VectorArt(shapes:[VectorShape(fillHex:"#E94F82",commands:Shapes.rect(Rect(minX:23,minY:10,maxX:76,maxY:32)))])
var p = Project(name:"吸附与嵌套 · 黄昏的标签")
p.canvasWidth = 192; p.canvasHeight = 128; p.duration = 2; p.fps = 24
var parent = Layer(name:"舞台",kind:.group,order:1,pivot:Vec2(2,3))
parent.anim.x.setKey(time:0,value:19)
parent.anim.y.setKey(time:0,value:7)
parent.anim.rotation.setKey(time:0,value:12)
var child = Layer(name:"标签",kind:.vector,parentID:parent.id,order:2,art:art,pivot:art.bounds.center,bounds:art.bounds)
child.anim.rotation.setKey(time:0,value:37)
let witnessArt = VectorArt(shapes:[VectorShape(fillHex:"#43DCA3",commands:Shapes.circle(center:Vec2(156,91),r:11))])
let other = Layer(name:"位置见证",kind:.vector,order:3,art:witnessArt,pivot:witnessArt.bounds.center,bounds:witnessArt.bounds)
p.layers = [parent,child,other]
let original = p
let prev = Pose(project:p,time:1)
let old = prev.layerTransform[child.id]!
let oldOther = prev.layerTransform[other.id]!
let at = old.apply(child.pivot)
let n = try CanvasSnap.alignLayers(ids:[child.id],primary:child.id,preset:g,time:1,in:&p)
let now = Pose(project:p,time:1)
let xf = now.layerTransform[child.id]!
let angle = atan2(xf.b,xf.a)*Angle.rad2deg
check(n == 1 && near(xf.apply(child.pivot),g.point(at)) && abs(angle-45)<1e-7,"actual composed lattice and orientation")
check(now.layerTransform[other.id] == oldOther && p.layers[0] == parent,"unselected neighbor and parent unchanged")
check(p.layers[1].art == art && p.layers[1].parentID == parent.id,"editable geometry and link unchanged")
let canvasPoint = g.point(Vec2(63.2,44.3))
let shape = VectorPointPose(layer:p.layers[1],pose:now)!
let ref = PointEditing.points(in:shape.local).first!.ref
let inverse = shape.localTarget(canvasPoint,for:ref)!
check(near(xf.apply(inverse),canvasPoint),"inverse on transformed vector point")
var batch = original
let first = try CanvasSnap.alignLayers(ids:[parent.id,child.id,other.id],primary:child.id,preset:g,time:1,in:&batch)
let batchPose = Pose(project:batch,time:1)
check(first == 2 && batch.layers[1] == child,"selected child inherits once")
check(near(batchPose.layerTransform[child.id]!.apply(child.pivot),g.point(at)),"compensated group pivot")
var sheared = original
sheared.layers[0].anim.scaleX.setKey(time:0,value:2)
let locked = sheared
do {
    _ = try CanvasSnap.alignLayers(ids:[child.id],primary:child.id,preset:.angle45,time:1,in:&sheared)
    check(false,"refused shear")
} catch { check(locked == sheared,"shear refusal is atomic") }
var editor = History(); editor.record(current:original,time:1,label:"吸附",coalesce:0)
check(editor.undo(current:p,time:1)?.0 == original,"undo")
check(editor.redo(current:original,time:1)?.0 == p,"redo")
let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
try ProjectPack.save(p,audioURL:nil,to:out.appendingPathComponent("Snap-Align.animuse-pack"))
check(try ProjectPack.load(Data(contentsOf:out.appendingPathComponent("Snap-Align.animuse-pack"))).0 == p,"reopen")
let goal = g.point(at)
try JSONEncoder().encode([goal.x,goal.y]).write(to:out.appendingPathComponent("Expected.json"))
try HTMExport.encode(project:p,audio:nil,options:.init(fps:24)).write(to:out.appendingPathComponent("Snap-Align.html"),atomically:true,encoding:.utf8)
print("PASS CanvasSnap \(count) checks (negative grid, 45°, grouped/keyed project-space pivots, inverse point, neighbor, refusal, undo, pack)")

// Reconstruct the rendered grid result independently of the editor's inverse:
// weighted skin → two parents → depth sheet → camera centre/zoom → film px.
func rigFixture() throws -> Project {
    var p = Project(name:"三维取景 · 纸燕")
    p.canvasWidth = 640; p.canvasHeight = 360; p.duration = 2; p.fps = 24
    p.backgroundHex = "#0F1B36"; p.transparentBackground = false
    let pivot = Vec2(315,178)
    var root = Bone(name:"胸骨",head:Vec2(225,178),length:93)
    root.anim.rotation.setKey(time:0,value:4)
    var tip = Bone(name:"翼骨",parentID:root.id,head:Vec2(93,0),length:108)
    tip.anim.rotation.setKey(time:0,value:-8)
    p.bones = [root,tip]
    var group = Layer(name:"机位组",kind:.group,pivot:pivot)
    group.anim.rotation.setKey(time:0,value:-5)
    group.anim.scaleX.setKey(time:0,value:1.08)
    var sleeve = Layer(name:"翼组",kind:.group,parentID:group.id,order:1,pivot:pivot)
    sleeve.anim.rotation.setKey(time:0,value:11)
    sleeve.anim.scaleY.setKey(time:0,value:0.9)
    let polygon = Shapes.polygon([Vec2(238,112),Vec2(422,161),Vec2(253,225),Vec2(297,176)])
    let art = VectorArt(shapes:[VectorShape(fillHex:"#FF904F",commands:polygon)])
    var wing = Layer(name:"纸翼",kind:.vector,parentID:sleeve.id,order:2,art:art,pivot:pivot,bounds:art.bounds,boundBoneIDs:[root.id,tip.id])
    wing.planeDistance = 8.5
    let mark = VectorArt(shapes:[VectorShape(fillHex:"#49DABB",commands:Shapes.circle(center:Vec2(490,59),r:13))])
    var dot = Layer(name:"位置见证",kind:.vector,order:3,art:mark,pivot:mark.bounds.center,bounds:mark.bounds)
    dot.planeDistance = 12
    p.layers = [group,sleeve,wing,dot]
    p.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0.86)
    p.camera.x.setKey(time:0,value:331); p.camera.y.setKey(time:0,value:173)
    p.camera.zoom.setKey(time:0,value:1.12)
    try Camera3DEdit.key(.orbitYaw,18).apply(to:&p,at:0)
    try Camera3DEdit.key(.roll,-6).apply(to:&p,at:0)
    try ProjectFile.validate(p)
    return p
}
let rig = try rigFixture()
let wingID = rig.layers[2].id
let tipRef = PointRef(shape:0,command:1,role:.anchor)
func filmPoint(_ p:Project,_ ref:PointRef,_ t:Double = 1) -> Vec2 {
    let pose = Pose(project:p,time:t), layer = p.layers[2]
    let posed = VectorPointPose(layer:layer,pose:pose)!
    let v = PointEditing.points(in:posed.canvas).first { $0.ref == ref }!.position
    let screen = pose.depthPlanes?[layer.id]?.pinhole?.screen(v) ?? v
    guard pose.depthPlanes != nil else { return screen }
    return Vec2(320,180) + (screen - pose.camera.center) * pose.camera.zoom
}
let baseTip = filmPoint(rig,tipRef)
let referenceFrame = CanvasSnap.Preset.grid32.point(baseTip)
print("Projected baseline",baseTip,"nearest",referenceFrame)
for lens in 0..<3 {
    for frame in [0,5,13,24,31] {
        for axis in CanvasSnap.Axis.allCases {
            var shot = rig
            if lens == 0 { shot.camera.multiplane = nil }
            if lens == 1 { shot.camera.multiplane?.camera3D = nil }
            shot.bones[1].anim.rotation.setKey(time:1.5,value:13)
            let original = shot
            let sec = Double(frame)/24
            let old = filmPoint(shot,tipRef,sec)
            let result = try CanvasSnap.alignPoint(id:wingID,ref:tipRef,preset:.grid16,axis:axis,time:sec+0.009,in:&shot)
            let point = filmPoint(shot,tipRef,sec)
            let expected = Vec2(axis == .y ? old.x : (old.x/16).rounded()*16,axis == .x ? old.y : (old.y/16).rounded()*16)
            check(near(point,expected) && near(result.from,old) && result.time == sec,"lens \(lens) frame \(frame) axis \(axis)")
            check(shot.layers[2].art == original.layers[2].art && shot.layers[2].boundBoneIDs == original.layers[2].boundBoneIDs &&
                  shot.bones == original.bones && shot.camera == original.camera && shot.layers[3] == original.layers[3],"rest and non-targets")
            let prior = shot
            let repeatMove = try CanvasSnap.alignPoint(id:wingID,ref:tipRef,preset:.grid16,axis:axis,time:sec,in:&shot)
            check(!repeatMove.changed && prior == shot,"repeat point snap is a no-op")
        }
    }
}
let stage = try CanvasSnap.PointStage(rig.layers[2],pose:Pose(project:rig,time:1))
let epoch = UUID(), grab = Vec2(2.3,-2.1)
let start = stage.toWorld.apply(baseTip) + grab
let snappedTip = Vec2(544,192)
var gesture = CanvasSnap.PointDrag(stage:stage,layer:wingID,at:start,tolerance:6,preset:.grid32,axis:.xy,epoch:epoch,revision:33,playhead:1)!
check(gesture.hit.ref == tipRef,"hit tests in projected coordinates")
for i in 0..<30 { try gesture.move(start + Vec2(Double(i),0)) }
try gesture.move(stage.toWorld.apply(snappedTip + Vec2(-4,3)) + grab)
check(near(gesture.target!,stage.toWorld.apply(snappedTip)),"grab offset preserved in 3D")
var draft = rig
for (e,r,t,id) in [(UUID(),33,1.0,wingID),(epoch,34,1,wingID),(epoch,33,1.1,wingID),(epoch,33,1,UUID())] {
    do { _ = try gesture.finish(in:&draft,selected:id,epoch:e,revision:r,playhead:t); check(false,"stale") }
    catch { check(draft == rig,"stale drag changes nothing") }
}
check(try gesture.finish(in:&draft,selected:wingID,epoch:epoch,revision:33,playhead:1),"touch committed")
check(near(filmPoint(draft,tipRef),snappedTip) && near(filmPoint(draft,tipRef,0),baseTip),"final target and rest frame")
check(draft.layers[2].pointAnimation?.keys.map(\.time) == [0,1],"one release one edit")
var undo = History(); undo.record(current:rig,time:1,label:"透视吸附",coalesce:0)
check(undo.undo(current:draft,time:1)?.0 == rig && undo.redo(current:rig,time:1)?.0 == draft,"undo redo across rig and depth")
let url = out.appendingPathComponent("Projected-Wing.animuse-pack")
try ProjectPack.save(draft,audioURL:nil,to:url)
let reopened = try ProjectPack.load(Data(contentsOf:url)).0
check(reopened == draft && near(filmPoint(reopened,tipRef),snappedTip),"reopened film projection")
print("PASS D07 weighted wing gesture edit → undo/redo → pack reopen; projected target (544,192)")
try HTMExport.encode(project:reopened,audio:nil,options:.init(fps:24)).write(to:out.appendingPathComponent("Projected-Wing.html"),atomically:true,encoding:.utf8)
try JSONEncoder().encode([baseTip.x,baseTip.y,snappedTip.x,snappedTip.y]).write(to:out.appendingPathComponent("Projected-Wing.json"))
func reject(_ p:Project,_ ref:PointRef = tipRef,_ preset:CanvasSnap.Preset = .grid16,_ t:Double = 1) {
    var q = p
    do { try CanvasSnap.alignPoint(id:p.layers[2].id,ref:ref,preset:preset,time:t,in:&q); check(false,"unexpected edit") }
    catch { check(q == p,"atomic refusal") }
}
var hidden = rig
hidden.layers[2].art!.shapes[0].hiddenAnchors = [1]
reject(hidden)
hidden = rig; hidden.layers[1].visible = false; reject(hidden)
hidden = rig; hidden.layers[2].anim.opacity.setKey(time:1,value:0); reject(hidden)
hidden = rig; hidden.layers[0].anim.scaleX.setKey(time:0,value:0); reject(hidden)
hidden = rig; hidden.layers[2].tags = ["animuse:linked:test"]; reject(hidden)
hidden = rig; hidden.layers[1].kind = .switchLayer
hidden.layers[1].childIDs = [hidden.layers[3].id,wingID]; hidden.layers[3].parentID = hidden.layers[1].id
reject(hidden)
reject(rig,PointRef(shape:0,command:4,role:.anchor))
reject(rig,PointRef(shape:0,command:0,role:.anchor),.angle45)
reject(rig,tipRef,.grid16,.nan); reject(rig,tipRef,.grid16,3)
var linked = Project(name:"只读"); linked.duration = 2; linked.fps = 24
try LinkedScenes.attach(source:rig,sourceID:"source",hostID:"host",to:&linked)
let linkedWing = linked.layers.first { $0.name == "纸翼" }!
do { _ = try CanvasSnap.PointStage(linkedWing,pose:Pose(project:linked,time:1)); check(false,"read-only") }
catch { check(true,"real linked snapshot veto") }
for role in [PointRef.Role.controlIn,.controlOut,.anchor] {
    for preset in [CanvasSnap.Preset.angle15,.angle45,.grid16Angle45,.grid32] {
        var k = rig
        let art = VectorArt(shapes:[VectorShape(fillHex:"#43DCA3",commands:Shapes.circle(center:Vec2(298,164),r:44))])
        k.layers[2].art = art; k.layers[2].bounds = art.bounds
        k.layers[2].art!.shapes[0].pointRig = [0,1,0,1,0,0]
        let ref = PointRef(shape:0,command:1,role:role)
        let guide = CanvasSnap.PointStage.guide(ref)
        let old = filmPoint(k,guide)
        try CanvasSnap.alignPoint(id:wingID,ref:ref,preset:preset,time:1,in:&k)
        let q = filmPoint(k,ref)
        if let step = preset.angleDegrees {
            let degrees = (q-old).angle*Angle.rad2deg/step
            check(abs(degrees-degrees.rounded()) < 1e-7 && near(old,filmPoint(k,guide)),"projected guide angle \(role)")
        } else { check(near(q,preset.point(q)),"projected handle lattice") }
        check(k.layers[2].art!.shapes[0].pointRig == [0,1,0,1,0,0],"point binding retained")
    }
}
print("PASS projected rig / camera / gesture / angle / read-only tests; total \(count)")

#if CANVAS_SNAP_CONTROLLER
let controller = AppModel()
controller.project = rig; controller.selection = .layer(wingID)
let size = CGSize(width:468,height:740)
let viewport = controller.viewState(pose:controller.pose,size:size)
controller.toolBegan(at:viewport.screen(fromWorld:start),size:size)
check(controller.selectedPoint == tipRef && controller.usePointGuide,"native tool hit via rotated portrait view")
let screen = viewport.screen(fromWorld:stage.toWorld.apply(snappedTip + Vec2(-4,3)) + grab)
controller.toolChanged(at:screen,size:size)
check(controller.project == rig && controller.pointSnapDrag?.target != nil && !controller.history.canUndo,"preview crosshair only")
controller.toolEnded()
check(controller.errors.isEmpty && near(filmPoint(controller.project,tipRef),snappedTip) && controller.pointSnapDrag == nil &&
      controller.history.undoStack.count == 1 && !controller.inputActive,"production dispatch releases once")
controller.project = rig
controller.toolBegan(at:viewport.screen(fromWorld:start),size:size)
controller.toolChanged(at:screen,size:size)
controller.currentTime = 0.25
controller.toolEnded()
check(controller.project == rig && controller.history.undoStack.count == 1 && controller.errors.count == 1,"controller stale release refused")
print("PASS actual point tool dispatch, rotated portrait viewport, single undo, stale guard; total \(count)")
#endif
