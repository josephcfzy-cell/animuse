import Foundation

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func emit(_ p: Project, _ file: String) throws {
    let html = HTMExport.encode(project: p, audio: nil, options: .init(fps: p.fps))
    try html.write(to: out.appendingPathComponent(file + ".html"), atomically: true, encoding: .utf8)
}
func requireError(_ block: () throws -> Void) {
    do { try block(); fatalError("Invalid edit was accepted") } catch {}
}
func point(_ art: VectorArt?, _ ref: PointRef) -> Vec2 {
    PointEditing.points(in: art!).first(where: { $0.ref == ref })!.position
}
let sail = VectorShape(fillHex: "#FF862B", commands: [
    .move(Vec2(40, 162)), .line(Vec2(192, 132)),
    .cubic(c1: Vec2(214, 132), c2: Vec2(292, 152), to: Vec2(336, 162)),
    .quad(control: Vec2(180, 208), to: Vec2(40, 162)), .close
])
let dot = VectorShape(fillHex: "#004C96", commands: Shapes.circle(center: Vec2(60, 48), r: 12))
let source = VectorArt(shapes: [sail, dot])
let layer = Layer(name: "Sail", kind: .vector, art: source, pivot: source.bounds.center, bounds: source.bounds)
let tip = PointRef(shape: 0, command: 1, role: .anchor)
let handle = PointRef(shape: 0, command: 2, role: .controlOut)
let incoming = PointRef(shape: 0, command: 2, role: .controlIn)
let curve = PointRef(shape: 0, command: 3, role: .controlIn)
let pin = PointRef(shape: 1, command: 0, role: .anchor)
let seam = PointRef(shape: 0, command: 0, role: .anchor)
let weld = PointRef(shape: 0, command: 3, role: .anchor)
var base = Project(name: "Sail • point test")
base.canvasWidth = 384; base.canvasHeight = 216; base.duration = 2; base.fps = 24
base.layers = [layer]
let data = try JSONEncoder().encode(base)
precondition(!String(decoding: data, as: UTF8.self).contains("pointAnimation"))
let original = try ProjectFile.decode(data)
precondition(original == base)
try emit(base, "flat")

// Same capture and drag dispatch as the inspector and canvas. A finger can
// start slightly off-centre; no grabbing jump, no translation keys.
let session = Session()
session.project = base
session.selection = .layer(layer.id)
try session.project.layers[0].capturePointKey(at: 0)
session.currentTime = 1; session.isPlaying = true
session.drag(Vec2(193, 133), Vec2(193, 33))
let p = session.project, animated = p.layers[0]
precondition(!session.isPlaying && animated.art == source && animated.pivot == layer.pivot && animated.anim.isEmpty)
precondition(animated.pointAnimation!.keys.map(\.time) == [0,1])
precondition(point(animated.vectorArt(at: 0.5), tip) == Vec2(192,82))
precondition(point(animated.vectorArt(at: 1), handle) == Vec2(214,32))
precondition(point(animated.vectorArt(at: 1), incoming) == Vec2(292,152))
precondition(point(animated.vectorArt(at: 1), pin) == point(layer.art, pin))
session.drag(Vec2(214,32), Vec2(243,51))
precondition(point(session.project.layers[0].vectorArt(at: 1), handle) == Vec2(243,51))
precondition(point(session.project.layers[0].vectorArt(at: 1), tip) == Vec2(192,32))
let old = session.project
session.pointMode = .insert; session.drag(Vec2(192,32), Vec2(204,35))
session.pointMode = .delete; session.drag(Vec2(192,32), Vec2(204,35))
session.toggleClosePath()
precondition(old == session.project && !session.toast.isEmpty)
let url = out.appendingPathComponent("Sail.animuse-pack")
try ProjectPack.save(p, audioURL: nil, to: url)
let reopened = try ProjectPack.load(Data(contentsOf: url)).0
precondition(reopened == p)
try emit(reopened, "sail")
var clipped = p; clipped.layers[0].visible = false
let plate = VectorArt(shapes: [VectorShape(fillHex:"#309DFF",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:384,maxY:216)))])
var masked = Layer(name:"Ocean", kind:.vector, order:1, art:plate, bounds:plate.bounds)
masked.maskLayerID = layer.id
clipped.layers.append(masked)
try emit(clipped, "mask")

var shape = layer
try shape.keyPoint(curve, to: Vec2(150,185), at: 1, easing: .linear)
precondition(shape.pointAnimation!.keys.count == 2)
precondition(point(shape.vectorArt(at: 0.25), curve) == Vec2(172.5,202.25))
shape.pointAnimation!.keys[0].hold = true
precondition(shape.vectorArt(at: 0.999) == layer.art)
try shape.keyPoint(seam, to: Vec2(55,156), at: 1)
precondition(point(shape.vectorArt(at: 1), weld) == Vec2(55,156))
let saved = shape
var bad = source
bad.shapes[0].commands[0] = .line(Vec2(40,162))
requireError { try shape.keyVectorArt(bad, at: 1) }
requireError { try shape.keyPoint(tip, to: Vec2(.infinity,12), at: 0) }
requireError { try shape.keyPoint(PointRef(shape: 0, command: 1, role: .controlOut), to: .zero, at: 1) }
requireError { try shape.keyPoint(tip, to: .zero, at: -.infinity) }
precondition(saved == shape)
var corrupt = p
corrupt.layers[0].pointAnimation!.keys[0].positions.removeLast()
requireError { try ProjectFile.validate(corrupt) }
corrupt = p; corrupt.layers[0].pointAnimation!.keys[1].time = 0
requireError { try ProjectFile.validate(corrupt) }
shape.bakePointShape(at: 1)
precondition(shape.pointAnimation == nil && shape.art == saved.vectorArt(at: 1))
var remove = animated
for key in animated.pointAnimation!.keys { remove.removePointKey(key.id) }
precondition(remove == layer)

// Exercise native per-frame raster inputs, including a parent, camera projection,
// a bound bone and a stable rest-space weight map. The rig must be applied once.
var rig = p
var bone = Bone(name:"joint",head:Vec2(192,108),length:80)
bone.anim.x.setKey(time: 0, value: 8)
rig.bones = [bone]
rig.layers[0].boundBoneIDs = [bone.id]
rig.layers[0].anim.x.setKey(time: 0, value: 4)
let frame = Pose(project:rig,time:1)
let inputs = RenderInputs.pointFrame(layer:rig.layers[0], pose:frame)!
precondition(inputs.boneIDs.isEmpty && inputs.bounds == inputs.art!.bounds)
precondition(point(inputs.art,tip) == Vec2(200,32))
let before = RenderInputs.pointFrame(layer:rig.layers[0], pose:Pose(project:rig,time:0))!
precondition(before != inputs && inputs.bounds.minY < before.bounds.minY)
try emit(rig, "skinned")
var parent = Layer(name:"group",kind:.group)
parent.anim.y.setKey(time: 0, value: 12)
parent.childIDs = [layer.id]
rig.layers[0].parentID = parent.id
rig.layers.append(parent)
rig.camera.multiplane = MultiplaneCamera(aperture:0, perspective:0.5)
rig.layers[0].planeDistance = 5
let live = VectorPointPose(layer:rig.layers[0], pose:Pose(project:rig,time:1))!
let hit = point(live.canvas,tip)
precondition(live.localTarget(hit,for:tip)!.distance(to:Vec2(192,32)) < 0.00001)
session.project = rig; session.pointMode = .move
session.drag(hit,hit + Vec2(9,12))
precondition(point(session.project.layers[0].vectorArt(at:1), tip).distance(to:Vec2(198,40)) < 0.00001)
print("PASS production drag/handle/insert/delete guards, inverse rig and projection, keyed Q/C geometry, holds, welded seam, v1/pack, topology rejection, native raster inputs")
