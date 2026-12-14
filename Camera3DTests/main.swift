import Foundation

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let center = Vec2(320,180)
let zero = Camera3D()
let axes = Camera3DEdit.Channel.allCases
let neutral = Camera3DFrame(rig: zero, center: center, width: 640, time: 0)
func near(_ a: Double, _ b: Double, _ e: Double = 1e-6) -> Bool { abs(a-b) <= e }
func check(_ q: Vec2?, _ expected: Vec2, _ e: Double = 1e-6) {
    guard let q, q.distance(to: expected) < e else { fatalError("projection: \(String(describing:q)), expected \(expected)") }
}
func frame(_ p: Project, _ t: Double = 0) -> Camera3DFrame {
    Pose(project: p, time: t).depthPlanes!.frame!
}
func scene(_ layers: [Layer]) -> Project {
    var p = Project(name: "三维摄影机")
    p.canvasWidth = 640; p.canvasHeight = 360; p.duration = 2; p.fps = 24
    p.layers = layers; p.backgroundHex = "#111111"; p.transparentBackground = false
    return p
}
func panel(_ name: String, _ hex: String, _ z: Double, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Layer {
    let bounds = Rect(minX:x-w/2,minY:y-h/2,maxX:x+w/2,maxY:y+h/2)
    let art = VectorArt(shapes: [VectorShape(fillHex: hex, commands: Shapes.rect(bounds))])
    var layer = Layer(name: name, kind: .vector, order: 0, art: art, bounds: bounds)
    layer.planeDistance = z
    return layer
}
func emit(_ p: Project, _ name: String) throws {
    let pack = folder.appendingPathComponent(name + ".animuse-pack")
    try ProjectPack.save(p, audioURL: nil, to: pack)
    let reopened = try ProjectPack.load(Data(contentsOf: pack)).0
    precondition(reopened == p)
    let html = HTMExport.encode(project: reopened, audio: nil, options: .init(fps:p.fps))
    precondition(html.contains("\"pinhole\":[") == p.isPerspectiveCamera)
    try html.write(to: folder.appendingPathComponent(name + ".html"), atomically: true, encoding: .utf8)
}

let reference = panel("Registration","#00FF00",10,320,180,360,188)
let front = panel("Front","#FF0000",7,221,95,21,21)
let rear = panel("Rear","#00FFFF",15,524,380,36,36)
var p = scene([front,rear,reference])
let noOptics = try JSONEncoder().encode(p)
precondition(!String(decoding:noOptics,as:UTF8.self).contains("camera3D"))
let legacy = try ProjectFile.decode(noOptics)
precondition(!legacy.isPerspectiveCamera && legacy == p)
try emit(legacy, "flat")
for z in [2.0, 7,10,20,100] {
    let h = neutral.plane(at: z)
    for pt in [.zero, center, Vec2(572,320)] {
        check(h.screen(pt), center+(pt-center)*(10/z))
        check(h.unproject(h.screen(pt)!),pt)
    }
}
try Camera3DEdit.enable(true).apply(to:&p, at:0)
precondition(p.isPerspectiveCamera && p.camera.isEmpty)
try emit(p, "neutral")
var orbit = p
try Camera3DEdit.key(.orbitYaw, 0).apply(to:&orbit, at:0)
try Camera3DEdit.key(.orbitYaw, 30).apply(to:&orbit, at:1)
try Camera3DEdit.easing(.orbitYaw,.linear).apply(to:&orbit, at:0)
precondition(!orbit.camera.isEmpty)
let mid = frame(orbit,0.5)
precondition(near(mid.yaw, Double.pi/12))
let end = frame(orbit,1)
precondition(near(end.eyeZ, 10-5*sqrt(3.0)))
check(end.plane(at: 10).screen(center), center)
let left = end.plane(at: 10).screen(Vec2(140,86))!
let right = end.plane(at: 10).screen(Vec2(500,86))!
precondition(left.y < right.y - 25 && left.x < 145 && right.x > 450)
let endPose = Pose(project:orbit,time:1)
precondition(endPose.perspectiveLayer(at: center, in: orbit) == reference.id)
precondition(endPose.perspectiveLayer(at: end.plane(at: 7).screen(Vec2(221,95))!, in: orbit) == front.id)
try emit(orbit,"orbit")

// The same neutral single sheet must retain its original registration. A
// camera dolly is *not* a field-of-view change on a multilayer stage.
var dolly = p, zoom = p, pivot = p
try Camera3DEdit.key(.dolly,1).apply(to:&dolly, at:0)
try Camera3DEdit.key(.fov,2 * atan(0.9*tan(Double.pi/6)) * 180 / Double.pi).apply(to:&zoom, at:0)
let pt = Vec2(354,197)
check(frame(zoom).plane(at:10).screen(pt), frame(dolly).plane(at:10).screen(pt)!)
precondition(frame(zoom).plane(at:5).screen(pt)!.distance(to: frame(dolly).plane(at:5).screen(pt)!) > 5)
try Camera3DEdit.key(.roll,90).apply(to:&pivot, at:0)
check(frame(pivot).plane(at:10).screen(center + Vec2(56,0)), center + Vec2(0,-56))

var mixed = scene([reference,front])
let parameters: [(Camera3DEdit.Channel, Double)] =
    [(.orbitYaw,25),(.orbitPitch,-15),(.yaw,-6),(.pitch,4),(.roll,15),(.fov,72),(.dolly,1.25)]
for (c,v) in parameters {
    try Camera3DEdit.key(c,c.initial).apply(to:&mixed, at:0)
    try Camera3DEdit.key(c,v).apply(to:&mixed, at:1)
}
mixed.camera.x.setKey(time:0,value:320); mixed.camera.x.setKey(time:1,value:343)
mixed.camera.y.setKey(time:0,value:180); mixed.camera.y.setKey(time:1,value:190)
mixed.camera.zoom.setKey(time:0,value:1); mixed.camera.zoom.setKey(time:1,value:1.2)
try emit(mixed, "mixed")
var projectedVertices = 0
for i in 0...24 {
    let rig = frame(mixed, Double(i)/24)
    for z in [4.0,7,10,15,32] {
        let h = rig.plane(at:z)
        for p in [Vec2(80,20), center, Vec2(511,275), Vec2(547,300)] {
            guard let pixel = h.screen(p) else { continue }
            check(h.unproject(pixel),p,1e-5)
            let (a,b,_,d) = h.columns
            let v = a * Float(p.x) + b * Float(p.y) + d
            precondition(v.w >= 0.01 && v.z >= 0 && v.z < v.w)
            check(Vec2(Double(v.x/v.w),Double(v.y/v.w)),pixel,0.005)
            let dst = rig.plane(at:13)
            if let aligned = h.onto(dst) { check(dst.screen(aligned.apply(p)),pixel,1e-5) }
            projectedVertices += 1
        }
    }
}
precondition(projectedVertices >= 480)
let cameraRows = TimelineEditing.channels(in: mixed, filter:.camera)
precondition(cameraRows.count == 11 && cameraRows.contains(.camera(.focus)))
precondition(TimelineEditing.channels(in: legacy,filter:.camera).count == 3)
let initialRig = mixed.camera.multiplane!.camera3D!
var timeline = mixed
let frozen = TimelineEditing.freeze(.camera,at:0.25,in:&timeline)
precondition(frozen.inserted == 11 && frozen.skipped == 0)
for c in axes {
    let row = TimelineChannel.camera(CameraProperty(rawValue:c.rawValue)!)
    precondition(row.valueRange == c.range)
    for i in 0...24 {
        let time = Double(i)/24
        precondition(near(row.track(in:timeline)!.value(at:time), initialRig.track(c).value(at:time)))
    }
}
let changed = try TimelineEditing.setMuted(true,for:.camera(.yaw),in:&timeline)
precondition(changed && near(timeline.camera.multiplane!.camera3D!.sample(.yaw,at:1),0))
precondition(TimelineEditing.move(frozen.selection,by:0.25,in:&timeline) == .moved)
let traces = TraceSettings(mode:.sceneKeys).samples(in:timeline,at:0.52,count:1)
precondition(traces.map(\.time) == [0.5,1])
try ProjectFile.validate(timeline)

var off = mixed
try Camera3DEdit.enable(false).apply(to:&off,at:0)
precondition(!off.isPerspectiveCamera && frame(mixed).eyeZ == 0)
precondition(TimelineChannel.camera(.yaw).track(in:off) == nil)
try Camera3DEdit.enable(true).apply(to:&off,at:0)
precondition(off == mixed)
try Camera3DEdit.remove(.roll).apply(to:&off,at:1)
precondition(off.camera.multiplane!.camera3D!.roll.keys.count == 1)
try Camera3DEdit.reset.apply(to:&off,at:0)
precondition(off.camera.multiplane!.camera3D == nil && off.camera.x == mixed.camera.x)
for change in [Camera3DEdit.key(.dolly,1.8),.key(.fov,.nan),.key(.pitch,-61),.remove(.yaw)] {
    var bad = p
    do { try change.apply(to:&bad,at:0); fatalError("invalid camera edit") }
    catch { precondition(bad == p) }
}
var bad = mixed
bad.camera.multiplane!.camera3D!.fov.keys[1].value = 180
do { try ProjectFile.validate(bad); fatalError("malformed camera accepted") } catch {}
var badTime = mixed
badTime.camera.multiplane!.camera3D!.roll.keys[1].time = 0
do { try ProjectFile.validate(badTime); fatalError("duplicate time accepted") } catch {}

// Camera has passed both foreground planes and turned around. A static
// far-to-near z sort would draw the wrong color over the entire frame.
let a = panel("Far red","#FF0000",2,0,180,640,500)
let b = panel("Near sky","#00FFFF",4,0,180,640,500)
var reverse = scene([a,b,reference])
try Camera3DEdit.key(.orbitYaw,70).apply(to:&reverse, at:0)
try Camera3DEdit.key(.yaw,65).apply(to:&reverse, at:0)
let rev = frame(reverse)
let edge = rev.plane(at:rev.eyeZ)
precondition(edge.edgeOn && edge.screen(center) == nil && edge.unproject(center) == nil)
precondition(rev.plane(at:2).onto(rev.plane(at:10)) == nil)
precondition(rev.plane(at:10).screen(rev.eyeXY) == nil && rev.plane(at:10).unproject(center) == nil)
let backwards = Pose(project:reverse,time:0)
let order = backwards.depthPlanes!.bands(in:reverse.renderOrder,pixelScale:1,visible: backwards.isVisible)
precondition(order.last!.range == 1..<2)
precondition(backwards.perspectiveLayer(at:center,in:reverse) == b.id)
try emit(reverse,"reverse")

var stencil = panel("Hidden matte","#FFFFFF",7,320,180,34,28)
stencil.visible = false
stencil.anim.x.setKey(time:0,value:0); stencil.anim.x.setKey(time:1,value:-30)
var art = panel("Masked","#FFFFFF",14,320,180,1800,1300)
art.maskLayerID = stencil.id
var matte = orbit; matte.layers = [stencil, art]
try emit(matte,"mask")
var focus = orbit
MultiplaneEdit.aperture(10).apply(to:&focus, at:0)
MultiplaneEdit.focus(10).apply(to:&focus, at:0)
precondition(Pose(project:focus,time:1).depthPlanes![reference.id]!.sigma == 0)
precondition(Pose(project:focus,time:1).depthPlanes![front.id]!.sigma > 5)
try emit(focus,"focus")
print("PASS Camera3D \(projectedVertices) projected vertices, seven axes, inverse rays, masks, reverse-Z, timeline, pack and malformed data.")
