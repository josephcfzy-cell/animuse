import Foundation

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAIUlEQVR4nGMQqWX4j4wZRGpt/iNjoEDFf2QMFNjyHxkDAK0RHqGvNxq1AAAAAElFTkSuQmCC")!
func texture(_ layer: Layer) -> GLBExport.Texture { .init(png: png, bounds: layer.bounds) }
func save(_ value: GLBExport.Output, _ file: String) throws {
    try value.data.write(to: folder.appendingPathComponent(file + ".glb"), options: .atomic)
    print("\(file) \(value.meshes) meshes, \(value.skeletons) skins, \(value.samples) samples, \(value.data.count) bytes")
}
func reject(_ caseName: String, _ block: () throws -> GLBExport.Output) {
    do { _ = try block(); fatalError("Unexpected success: \(caseName)") } catch { print("Rejected: \(caseName)") }
}
var p = Project(name: "Private title must not escape")
p.canvasWidth = 640; p.canvasHeight = 480; p.duration = 2; p.fps = 24
var root = Bone(name: "肩", head: Vec2(160, 260), length: 96, restAngle: 13)
var elbow = Bone(name: "Elbow", parentID: root.id, head: Vec2(96, 0), length: 74, restAngle: -4)
var finger = Bone(name: "Finger", parentID: elbow.id, head: Vec2(74, 0), length: 24, restAngle: 12)
var hand = Bone(name: "Handle", head: Vec2(284, 223), length: 12, isIKTarget: true)
elbow.ikTargetID = hand.id
hand.anim.y.keys = [.init(time: 0, value: -23), .init(time: 1, value: 80), .init(time: 2, value: -12)]
root.anim.x.keys = [.init(time: 0, value: 0), .init(time: 2, value: 15)]
finger.anim.y.keys = [.init(time: 0, value: -5), .init(time: 2, value: 10)]
hand.anim.rotation.keys = [.init(time: 0, value: 0), .init(time: 2, value: 45)]
p.smartBones = [SmartBone(name: "Grip", boneID: hand.id, targets: [.init(kind: .boneRotation, targetID: finger.id, from: 0, to: 32)])]
p.bones = [finger, hand, elbow, root] // Deliberately non-topological and non-palette order.
let area = Rect(center: Vec2(250, 270), size: Vec2(178, 58))
var card = Layer(name: "Sleeve", kind: .image, order: 1, bounds: area, boundBoneIDs: [finger.id, root.id, elbow.id])
card.weightOverrides = [0: [root.id: 0.25, finger.id: 0.75]]
var wrapper = Layer(name: "Pose offset", kind: .group, order: 2, pivot: area.center)
wrapper.anim.x.keys = [.init(time: 0, value: 6), .init(time: 2, value: 84)]
wrapper.anim.rotation.keys = [.init(time: 0, value: -15), .init(time: 2, value: 30)]
var held = Layer(name: "Held", kind: .vector, parentID: wrapper.id, bounds: area, boundBoneIDs: [finger.id])
var flag = Layer(name: "Flag", kind: .text, order: 3, pivot: area.center, bounds: area)
flag.anim.x.keys = [.init(time: 0, value: -9), .init(time: 2, value: 42)]
flag.anim.opacity.keys = [.init(time: 0, value: 0.4), .init(time: 2, value: 1)]
flag.anim.scaleX.keys = [.init(time: 0, value: -1), .init(time: 2, value: -1.2)]
var hidden = Layer(name: "NEVER_VISIBLE", kind: .vector, order: 4, visible: false, bounds: area)
p.layers = [wrapper, card, held, flag, hidden, Layer(name: "Sparks", kind: .particle)]
let before = p
let rig = try GLBExport.encode(p)
let scene = try GLBExport.encode(p, raster: texture)
precondition(rig.samples == 49 && rig.skeletons == 1 && rig.meshes == 1)
precondition(scene.meshes == 3 && scene.skeletons == 2 && scene.approximatedLayers == 1 && scene.skippedParticles == 1)
precondition(p == before)
try save(rig, "rig"); try save(scene, "art")
// Every vertex checked against the editor pose, not against exporter internals.
var expected = [[String: [[Double]]]]()
let lengths = Dictionary(uniqueKeysWithValues: p.bones.map { ($0.id, $0.length) })
for frame in 0..<49 {
    let pose = Pose(project: p, time: Double(frame) / 24)
    var rows = [String: [[Double]]]()
    for l in [card, held, flag] {
        let grid = l.meshSpec(), ids = l.boundBoneIDs
        let mesh = MeshBuilder.build(bounds: ids.isEmpty ? l.bounds : grid.bounds,
                                     columns: ids.isEmpty ? 1 : grid.columns, rows: ids.isEmpty ? 1 : grid.rows,
                                     bones: ids, mode: l.bindingMode, rest: pose.boneRest, lengths: lengths, overrides: l.weightOverrides)
        for v in mesh.vertices {
            var point = ids.isEmpty ? v.position : Vec2.zero
            if !ids.isEmpty {
                for k in v.boneWeight.indices {
                    let id = ids[v.boneIndex[k]]
                    point += pose.skinMatrix(forBone: id).apply(v.position) * v.boneWeight[k]
                }
            }
            let q = pose.layerTransform[l.id]!.apply(point)
            rows[l.name, default: []].append([(q.x - 320) / 200, (240 - q.y) / 200])
        }
    }
    for b in p.orderedBones {
        for v in [pose.boneHead(b), pose.boneTail(b)] {
            rows["Joint guides", default: []].append([(v.x - 320) / 200, (240 - v.y) / 200])
        }
    }
    expected.append(rows)
}
try JSONEncoder().encode(expected).write(to: folder.appendingPathComponent("expected.json"))
var alternate = Project(name: "Switch")
alternate.duration = 1; alternate.fps = 24
alternate.bones = [root, hand]
alternate.bones[1].isIKTarget = false
alternate.layers = [Layer(name: "A", kind: .vector, bounds: area, boundBoneIDs: [root.id]),
                    Layer(name: "B", kind: .vector, bounds: area, boundBoneIDs: [hand.id])]
let variant = try alternate.addRigSet(name: "Sides", roots: [root.id, hand.id])
try alternate.switchRig(id: variant, rootID: hand.id, at: 0.5)
try save(GLBExport.encode(alternate, raster: texture), "switch")
var flat = Project()
flat.layers = [Layer(name: "Static", kind: .image, bounds: area)]
try save(GLBExport.encode(flat, raster: texture), "static")
reject("no bones") { try GLBExport.encode(flat) }
reject("empty") { try GLBExport.encode(Project(), raster: texture) }
reject("timing") { var copy = p; copy.duration = 400; return try GLBExport.encode(copy) }
reject("duplicate") { var copy = p; copy.bones.append(root); return try GLBExport.encode(copy) }
reject("cycle") { var copy = p; copy.bones[3].parentID = finger.id; return try GLBExport.encode(copy) }
reject("orphan") { var copy = p; copy.layers[0].boundBoneIDs = [UUID()]; return try GLBExport.encode(copy, raster: texture) }
reject("nonfinite") { var copy = p; copy.bones[1].head.x = .nan; return try GLBExport.encode(copy) }
reject("invalid raster") { try GLBExport.encode(flat) { _ in .init(png: Data(), bounds: area) } }
reject("invalid switch") {
    var copy = p
    var selector = Layer(name: "Broken", kind: .switchLayer, childIDs: [card.id])
    selector.anim.switchIndex.defaultValue = 1e40
    copy.layers.append(selector)
    return try GLBExport.encode(copy, raster: texture)
}
reject("shear") {
    var copy = p; copy.layers[0].anim.scaleX.keys = [.init(time: 0, value: 3)]
    copy.layers[2].anim.rotation.keys = [.init(time: 0, value: 30)]
    return try GLBExport.encode(copy, raster: texture)
}
let original = try Data(contentsOf: URL(fileURLWithPath: "Examples/Generated/Robot-and-Star.animuse"))
let robot = try ProjectFile.decode(original)
try save(GLBExport.encode(robot), "robot-rig")
if CommandLine.arguments.count > 2 {
    let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    try save(GLBExport.encode(robot) { layer in
        let png = try Data(contentsOf: root.appendingPathComponent(layer.id.uuidString + ".png"))
        return .init(png: png, bounds: layer.bounds)
    }, "robot-stage")
}
print("PASS GLB Swift writer, editor poses, invalid input and saved project")

