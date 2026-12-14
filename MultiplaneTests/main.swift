import Foundation

// Real Swift inspector commands → ProjectPack → Pose → production HTML, no mock renderer.
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
func rectangle(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: String) -> VectorShape {
    VectorShape(fillHex: color, commands: Shapes.rect(Rect(minX: x, minY: y, maxX: x+w, maxY: y+h)))
}
func layer(_ name: String, order: Int, shapes: [VectorShape]) -> Layer {
    let art = VectorArt(shapes: shapes)
    return Layer(name: name, kind: .vector, order: order, art: art, bounds: art.bounds)
}
func stage(_ layers: [Layer]) -> Project {
    var p = Project(name: "Depth test")
    p.canvasWidth = 384; p.canvasHeight = 216; p.duration = 2; p.fps = 24
    p.layers = layers
    return p
}
@discardableResult
func emit(_ p: Project, _ name: String) throws -> String {
    let source = HTMExport.encode(project: p, audio: nil, options: .init(fps: 24))
    try source.write(to: folder.appendingPathComponent(name + ".html"), atomically: true, encoding: .utf8)
    return source
}
func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }
let foreground = (0..<10).map { rectangle(Double(40 + 10 * $0), 62, 5, 82, "#FFFFFF") }
let background = (0..<10).map { rectangle(Double(244 + 10 * $0), 62, 5, 82, "#FFFFFF") }
let subject = layer("A", order: 0, shapes: foreground + [rectangle(156, 76, 72, 64, "#F03322")])
var group = Layer(name: "B group", kind: .group, order: 20)
var back = layer("B", order: 1, shapes: background + [rectangle(156, 76, 72, 64, "#0055FF")])
back.parentID = group.id
var seamA = layer("C", order: 2, shapes: [rectangle(90, 164, 102, 40, "#B8F478")])
var seamB = layer("D", order: 3, shapes: [rectangle(192, 164, 102, 40, "#B8F478")])
seamA.parentID = group.id; seamB.parentID = group.id
group.childIDs = [back.id, seamA.id, seamB.id]
var p = stage([subject, group, back, seamA, seamB])
let old = try JSONEncoder().encode(p)
let oldData = String(decoding: old, as: UTF8.self)
precondition(!oldData.contains("planeDistance") && !oldData.contains("multiplane"))
let legacy = try ProjectFile.decode(old)
precondition(legacy == p && legacy.camera.multiplane == nil)
let flat = try emit(legacy, "legacy")
precondition(Pose(project: legacy, time: 0).depthPlanes == nil)

MultiplaneEdit.enable(true).apply(to: &p, at: 0)
MultiplaneEdit.place(subject.id, 5).apply(to: &p, at: 0)
MultiplaneEdit.place(group.id, 20).apply(to: &p, at: 0)
MultiplaneEdit.aperture(4).apply(to: &p, at: 0)
MultiplaneEdit.perspective(0).apply(to: &p, at: 0)
MultiplaneEdit.focus(5).apply(to: &p, at: 0)
precondition(p.camera.multiplane!.focus.isEmpty)
MultiplaneEdit.pull(back.id).apply(to: &p, at: 0)
precondition(p.camera.multiplane!.focus.keys.map(\.time) == [0, 1])
precondition(p.renderOrder.map(\.id) == [back.id, seamA.id, seamB.id, subject.id])
precondition(p.planeDistance(for: back.id) == 20)
let url = folder.appendingPathComponent("depth.animuse-pack")
try ProjectPack.save(p, audioURL: nil, to: url)
let reopened = try ProjectPack.load(Data(contentsOf: url)).0
precondition(reopened == p && reopened.camera.multiplane == p.camera.multiplane)
let html = try emit(reopened, "focus")
precondition(html.contains("feGaussianBlur") && html.contains("\"planes\":["))
for (t, d, a, b) in [(0.0,5.0,0.0,6.0), (0.5,12.5,4.8,1.2), (1.0,20.0,6.0,0.0)] {
    let pose = Pose(project: reopened, time: t)
    let planes = pose.depthPlanes!
    precondition(near(planes.focus, d) && near(planes[subject.id]!.sigma, a) && near(planes[back.id]!.sigma, b))
    let ranges = planes.bands(in: p.renderOrder, pixelScale: 2, visible: pose.isVisible)
    precondition(ranges.map(\.range) == [0..<3, 3..<4])
    precondition(near(ranges[0].sigma, 2*b) && near(ranges[1].sigma, 2*a))
    precondition(planes.bands(in: p.renderOrder, pixelScale: 1, visible: { $0.id == subject.id }).count == 1)
}
var off = p
MultiplaneEdit.enable(false).apply(to: &off, at: 0)
let offPage = try emit(off, "disabled")
precondition(flat == offPage && off.renderOrder == legacy.renderOrder.map { original in off.layer(original.id)! })
precondition(Pose(project: off, time: 1).depthPlanes == nil)
MultiplaneEdit.enable(true).apply(to: &off, at: 0)
precondition(off == p)
MultiplaneEdit.aperture(0).apply(to: &off, at: 0)
let zero = try emit(off, "pinhole")
precondition(!zero.contains("feGaussianBlur") && !zero.contains("\"planes\":["))
MultiplaneEdit.place(back.id, 8).apply(to: &off, at: 0)
precondition(off.planeDistance(for: back.id) == 8 && off.planeDistance(for: seamA.id) == 20)
MultiplaneEdit.place(back.id, nil).apply(to: &off, at: 0)
precondition(off.planeDistance(for: back.id) == 20)

// The first diamond enables auto-key. A second move cannot overwrite a future key.
var edits = p
let prior = edits.camera.multiplane!.focus.keys[1]
MultiplaneEdit.pull(subject.id).apply(to: &edits, at: 0.5)
precondition(edits.camera.multiplane!.focus.keys.count == 4)
precondition(edits.camera.multiplane!.focus.keys.last == prior)
let before = edits
MultiplaneEdit.pull(back.id).apply(to: &edits, at: 0.98)
precondition(edits == before)
MultiplaneEdit.toggleKey.apply(to: &edits, at: 0.5)
MultiplaneEdit.focus(7).apply(to: &edits, at: 0.5)
precondition(near(edits.camera.multiplane!.focusDistance(at: 0.5), 7))
precondition(MultiplaneCamera.distance(.infinity) == 10 && MultiplaneCamera.distance(-2) == 2)
precondition(MultiplaneCamera.distance(200) == 100 && MultiplaneCamera.safeAperture(500) == 36)
precondition(MultiplaneCamera.safePerspective(.nan) == 0)
var cyclic = stage([group, back])
cyclic.layers[0].parentID = back.id
precondition(cyclic.planeDistance(for: back.id) == 10)

// At full perspective, a 12 px right pan moves 5 m art left 24 px and 20 m art
// left 6 px. The animated camera is the projection centre, not the sprite pivot.
var left = layer("near", order: 0, shapes: [rectangle(154, 94, 12, 28, "#FF0000")])
var right = layer("far", order: 1, shapes: [rectangle(256, 86, 24, 44, "#00FFFF")])
left.planeDistance = 5; right.planeDistance = 20
var pan = stage([left,right])
pan.camera.multiplane = MultiplaneCamera(aperture: 0, perspective: 1)
pan.camera.x.setKey(time: 0, value: 192); pan.camera.x.setKey(time: 1, value: 204)
pan.camera.y.setKey(time: 0, value: 108)
for (t,x,y) in [(0.0,128.0,230.0), (1.0,104.0,224.0)] {
    let pose = Pose(project: pan, time: t)
    let a = pose.layerTransform[left.id]!.apply(Vec2(160,108)) - pose.camera.center
    let b = pose.layerTransform[right.id]!.apply(Vec2(268,108)) - pose.camera.center
    precondition(near(192+a.x, x) && near(192+b.x,y))
}
try emit(pan, "pan")

// A hidden mask is still a valid stencil. It must use its own layer distance,
// not the target plane's projection, or it drifts away from its cutout.
var stencil = layer("mask", order: 0, shapes: [rectangle(182,98,20,20,"#FFFFFF")])
stencil.visible = false; stencil.planeDistance = 5
var full = layer("target", order: 1, shapes: [rectangle(-192,-108,768,432,"#FFFFFF")])
full.maskLayerID = stencil.id; full.planeDistance = 20
var mask = pan; mask.layers = [stencil, full]
try emit(mask, "mask")
print("PASS multiplane inspector, inclusive v1 compatibility, pack reopen, inheritance, stable order, camera pan, full-canvas focus and Metal pass schedule")
