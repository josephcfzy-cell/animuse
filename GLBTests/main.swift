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


// A real stored + reloaded library. Only the first clip is placed, and only on
// the second half of the mainline. The two weighted layers are identical on
// that timeline; the unplaced second clip moves only one of them.
func actionLibraryCases() throws {
    func line(_ start: Double, _ end: Double, _ seconds: Double) -> Track {
        Track(keys:[.init(time:0, value:start, easing:.linear), .init(time:seconds, value:end, easing:.linear)])
    }
    var stage = Project(name: "Private title must not escape")
    stage.canvasWidth = 400; stage.canvasHeight = 240; stage.duration = 1; stage.fps = 24
    var joint = Bone(name: "Mover", head: .init(200,120), length: 40)
    joint.anim.x = line(4,28,1); joint.anim.y = line(3,15,1)
    stage.bones = [joint]
    let bounds = Rect(center: .init(220, 120), size: .init(40,20))
    let fixed = Layer(name: "Fixed", kind: .image, order: 1, bounds: bounds, boundBoneIDs: [joint.id])
    var drift = Layer(name: "Drift", kind: .image, order: 2, bounds: bounds, boundBoneIDs: [joint.id])
    drift.anim.opacity = line(0.5,0.5,1)
    stage.layers = [fixed, drift]
    var draft = stage
    draft.layers[1].anim = LayerAnimation()
    draft.bones[0].anim = BoneAnimation()
    draft.bones[0].anim.x = line(-20,40,0.5)
    let stride = try ActionLibrary.capture(draft, name: "横移", from: 0, to: 0.5)
    try stage.storeAction(stride)
    try stage.linkAction(clipID: stride.id, name: "Private placement", start: 0.5, duration: 0.5)
    draft.bones[0].anim = BoneAnimation()
    draft.bones[0].anim.y = line(-10,-34,0.75)
    draft.layers[1].anim.x = line(0,36,0.75)
    draft.layers[1].anim.opacity = line(0.5,1,0.75)
    let jump = try ActionLibrary.capture(draft, name: "Jump", from: 0, to: 0.75)
    try stage.storeAction(jump)
    let saved = try JSONEncoder().encode(stage)
    try saved.write(to: folder.appendingPathComponent("library.animuse"))
    let reopened = try ProjectFile.decode(Data(contentsOf: folder.appendingPathComponent("library.animuse")))
    precondition(reopened == stage && reopened.actionList.count == 2 && reopened.actionInstanceList.count == 1)
    let legacy = try GLBExport.encode(reopened, raster:texture)
    var withoutExtra = reopened; withoutExtra.actions = [stride]
    let usedOnly = try GLBExport.encode(withoutExtra, raster:texture)
    precondition(legacy.data == usedOnly.data && legacy.actionCount == 0 && legacy.skeletons == 1)
    precondition(!legacy.data.contains(Data("Jump".utf8)))
    try save(legacy, "main-only")
    let withArt = try GLBExport.encode(reopened, includeActions:true, raster:texture)
    let bare = try GLBExport.encode(reopened, includeActions:true)
    let repeatExport = try GLBExport.encode(reopened, includeActions:true, raster:texture)
    precondition(withArt.data == repeatExport.data && !withArt.data.contains(Data("Private placement".utf8)))
    precondition(withArt.approximatedLayers == 1)
    precondition(withArt.actionCount == 2 && withArt.samples == 25+13+19 && withArt.skeletons == 2 && withArt.meshes == 2)
    precondition(bare.actionCount == 2 && bare.samples == withArt.samples && bare.skeletons == 1)
    precondition(reopened == stage)
    try save(withArt, "library"); try save(bare, "library-rig")

    // Static mainline; the second cel only appears inside a standalone action.
    var cels = Project()
    cels.duration = 1; cels.fps = 24; cels.bones = [joint]
    cels.bones[0].anim = BoneAnimation()
    var selector = Layer(name: "Choose", kind: .switchLayer)
    let a = Layer(name: "First", kind: .image, parentID: selector.id, order: 1, bounds: bounds)
    let b = Layer(name: "Second", kind: .image, parentID: selector.id, order: 2, bounds: bounds)
    selector.childIDs = [a.id,b.id]; cels.layers = [selector,a,b]
    var pick = LayerAnimation()
    pick.switchIndex.keys = [.init(time:0.25, value:1)]
    let smile = ActionClip(name:"Smile", duration:0.54, bones:[:], layers:[selector.id: pick])
    try cels.storeAction(smile)
    let plain = try GLBExport.encode(cels, raster:texture)
    let included = try GLBExport.encode(cels, includeActions:true, raster:texture)
    precondition(plain.meshes == 1 && included.meshes == 2 && included.samples == 25 + 13 + 1)
    try save(included, "library-cels")
    reject("layer-only action in bone mode") { try GLBExport.encode(cels, includeActions:true) }
    reject("no local clips") { try GLBExport.encode(p, includeActions:true) }
    reject("missing action target") {
        var edit = stage; edit.layers = [fixed]
        return try GLBExport.encode(edit, includeActions:true, raster:texture)
    }
    reject("no skinned or driven artwork") {
        var edit = withoutExtra
        for i in edit.layers.indices { edit.layers[i].boundBoneIDs.removeAll() }
        return try GLBExport.encode(edit, includeActions:true, raster:texture)
    }
    reject("duplicate action names") {
        var edit = stage; edit.actions?[1].name = " 横移 "
        return try GLBExport.encode(edit, includeActions:true)
    }
    reject("reserved name") {
        var edit = stage; edit.actions?[1].name = "Mainline Action"
        return try GLBExport.encode(edit, includeActions:true)
    }
    reject("muted bone action") {
        var edit = stage; edit.actions?[1].bones[joint.id]?.y.muted = true
        return try GLBExport.encode(edit, includeActions:true)
    }
    reject("invalid local key") {
        var edit = stage; edit.actions?[1].bones[joint.id]?.y.keys[1].time = 0.9
        return try GLBExport.encode(edit, includeActions:true)
    }
    reject("non-finite local time") {
        var edit = stage; edit.actions?[1].duration = .nan
        return try GLBExport.encode(edit, includeActions:true)
    }
    reject("library limit") {
        var edit = stage
        for i in 0..<63 {
            var temp = jump; temp.id = UUID(); temp.name = "take \(i)"
            try edit.storeAction(temp)
        }
        return try GLBExport.encode(edit, includeActions:true)
    }
    // A captured two-second reach now lives only in the library on a shorter
    // static stage. It must still match the original native IK + Smart Bone
    // solve and every skinned vertex at all 49 ticks, including its end.
    var setup = p
    setup.duration = 0.5
    for i in setup.bones.indices { setup.bones[i].anim = BoneAnimation() }
    for i in setup.layers.indices { setup.layers[i].anim = LayerAnimation() }
    let reach = try ActionLibrary.capture(p, name:"Reach", from:0, to:2)
    try setup.storeAction(reach)
    let rigReach = try GLBExport.encode(setup, includeActions:true)
    let artReach = try GLBExport.encode(setup, includeActions:true, raster:texture)
    precondition(rigReach.samples == 13+49 && artReach.samples == rigReach.samples)
    try save(rigReach, "action-rig"); try save(artReach, "action-art")

    // Unplaced sources must not change the original FBX delivery.
    let fbx1 = try FBXExport.encode(stage, raster:texture)
    let fbx2 = try FBXExport.encode(withoutExtra, raster:texture)
    precondition(fbx1.data == fbx2.data && fbx1.actionCount == 0)
    print("PASS GLB library: native save/reopen, source isolation, privacy, counts, invalid input and unchanged FBX")
}
try actionLibraryCases()

// Binary FBX uses the identical editable project and animation fixtures.
// Check real imported armatures, clusters and textures in blender.py.
func saveFBX(_ value: GLBExport.Output, _ file: String) throws {
    precondition(value.data.starts(with: Data("Kaydara FBX Binary  \0\u{1A}\0".utf8)))
    for text in ["Private title must not escape", "NEVER_VISIBLE", folder.path] {
        precondition(value.data.range(of: Data(text.utf8)) == nil)
    }
    try value.data.write(to: folder.appendingPathComponent(file + ".fbx"), options: .atomic)
    print("FBX \(file) \(value.meshes) meshes, \(value.skeletons) skins, \(value.samples) samples, \(value.data.count) bytes")
}
let fbxRig = try FBXExport.encode(p)
let fbxAgain = try FBXExport.encode(p)
let fbxArt = try FBXExport.encode(p, raster: texture)
precondition(fbxRig.samples == 49 && fbxRig.skeletons == 1 && fbxRig.meshes == 1)
precondition(fbxRig.data == fbxAgain.data && p == before)
precondition(fbxArt.meshes == 3 && fbxArt.skeletons == 2 && fbxArt.approximatedLayers == 1 && fbxArt.skippedParticles == 1)
try saveFBX(fbxRig, "rig"); try saveFBX(fbxArt, "art")
try saveFBX(FBXExport.encode(alternate, raster: texture), "switch")
try saveFBX(FBXExport.encode(flat, raster: texture), "static")
try saveFBX(FBXExport.encode(robot), "robot-rig")
if CommandLine.arguments.count > 2 {
    let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    try saveFBX(FBXExport.encode(robot) { layer in
        let png = try Data(contentsOf: root.appendingPathComponent(layer.id.uuidString + ".png"))
        return .init(png: png, bounds: layer.bounds)
    }, "robot-stage")
}
var fractional = Project()
fractional.canvasWidth = 400; fractional.canvasHeight = 240
try fractional.setFrameRate(numerator: 24000, denominator: 1001)
fractional.duration = fractional.frameClock.seconds(48)
var slider = Bone(name: "Clock", head: Vec2(200, 120), length: 50, restAngle: 0)
slider.anim.x.keys = [.init(time: 0, value: 0), .init(time: fractional.duration, value: 48)]
fractional.bones = [slider]
let clockFBX = try FBXExport.encode(fractional)
precondition(clockFBX.samples == 49)
try saveFBX(clockFBX, "fractional")
let headX = (0...48).map { frame -> Double in
    let pose = Pose(project: fractional, time: fractional.frameClock.seconds(frame))
    return (pose.boneHead(slider).x - 200) / 200
}
try JSONEncoder().encode(headX).write(to: folder.appendingPathComponent("fractional.json"))
reject("FBX no bones") { try FBXExport.encode(flat) }
reject("FBX invalid raster") { try FBXExport.encode(flat) { _ in .init(png: Data(), bounds: area) } }
reject("FBX timing") { var copy = p; copy.duration = 400; return try FBXExport.encode(copy) }
reject("FBX cycle") { var copy = p; copy.bones[3].parentID = finger.id; return try FBXExport.encode(copy) }
reject("FBX shear") {
    var copy = p; copy.layers[0].anim.scaleX.keys = [.init(time: 0, value: 3)]
    copy.layers[2].anim.rotation.keys = [.init(time: 0, value: 30)]
    return try FBXExport.encode(copy, raster: texture)
}
print("PASS FBX Swift writer, deterministic output, fractional clock, invalid input and saved project")
