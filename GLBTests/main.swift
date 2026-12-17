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
// Even a complete matrix bake cannot carry the editable full-turn dial.
do {
    var stage = Project(name:"Periodic")
    let driver = Bone(name:"Turn",head:Vec2(10,10))
    let layer = Layer(name:"Plate",kind:.image,bounds:Rect(center:Vec2(20,20),size:Vec2(30,30)))
    stage.bones = [driver]; stage.layers = [layer]
    for angle in [-180.0,180] {
        try stage.setSmartChannel(target:layer.id,driver:driver.id,property:.layerRotation,angle:angle,delta:35)
    }
    try stage.setSmartFullTurn(target:layer.id,driver:driver.id,property:.layerRotation,enabled:true)
    func noBake(_ output:() throws -> GLBExport.Output) throws {
        do { _ = try output(); fatalError("full turn silently baked") }
        catch GLBExport.Problem.fullTurn {}
    }
    try noBake { try GLBExport.encode(stage) }
    try noBake { try GLBExport.encode(stage,includeActions:true,raster:texture) }
    try noBake { try FBXExport.encode(stage,raster:texture) }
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

// Closed-form triangle fan: only the interior vertex is moved. The first
// motion combines cage keys with a pinned joint driven by a Smart Bone; the
// second and third motions reuse named action sources with empty main clocks.
func morphCases() throws {
    func line(_ a:Double,_ b:Double,_ seconds:Double) -> Track {
        Track(keys:[.init(time:0,value:a,easing:.linear),.init(time:seconds,value:b,easing:.linear)])
    }
    var stage = Project(name:"Private title must not escape")
    stage.canvasWidth = 400; stage.canvasHeight = 240; stage.duration = 1; stage.fps = 24
    let bounds = Rect(center:Vec2(200,120),size:Vec2(100,80))
    var dial = Bone(name:"Face dial",head:Vec2(120,120),length:20)
    dial.anim.rotation = line(0,30,1)
    let pin = Bone(name:"Mouth pin",head:Vec2(180,120),length:30)
    stage.bones = [dial,pin]
    stage.smartBones = [.init(name:"Smile driver",boneID:dial.id,inputMin:-60,inputMax:60,
                              targets:[.init(kind:.boneRotation,targetID:pin.id,from:0,to:20)])]
    let asset = Asset(name:"Warp bitmap",pngBase64:png.base64EncodedString())
    stage.assets = [asset]
    var image = Layer(name:"WarpMouth",kind:.image,order:0,assetID:asset.id,bounds:bounds)
    image.anim.x = line(0,15,1)
    var cage = try WarpCage.custom(bounds:bounds,text:"0.5,0.5 | 0,2,4 2,3,4 3,1,4 1,0,4")
    cage.bones[4] = pin.id
    var end = cage.rest; end[4].x += 8
    cage.keys[0].easing = .linear
    cage.keys.append(.init(time:1,controls:end,easing:.linear,hold:false))
    image.warpCage = cage
    let regular = Layer(name:"OrdinarySkin",kind:.image,order:1,assetID:asset.id,bounds:bounds,boundBoneIDs:[pin.id])
    stage.layers = [image,regular]
    var smile = BoneAnimation(); smile.rotation = line(0,60,0.5)
    let a = ActionClip(name:"Smile",duration:0.5,bones:[dial.id:smile],layers:[:])
    var lean = BoneAnimation(); lean.x = line(0,-14,0.75)
    let b = ActionClip(name:"Lean",duration:0.75,bones:[pin.id:lean],layers:[:])
    try stage.storeAction(a); try stage.storeAction(b)
    let file = folder.appendingPathComponent("warp.animuse")
    try JSONEncoder().encode(stage).write(to:file)
    let p = try ProjectFile.decode(Data(contentsOf:file))
    precondition(p == stage && p.actionInstanceList.isEmpty)
    let legacy = try GLBExport.encode(p, includeActions:true, raster:texture)
    precondition(legacy.morphTargets == 0 && legacy.skeletons == 1)
    try save(legacy,"warp-legacy")
    let rendered = try GLBExport.encode(p, includeActions:true, includeMorphs:true, raster:texture)
    let again = try GLBExport.encode(p, includeActions:true, includeMorphs:true, raster:texture)
    precondition(rendered.actionCount == 2 && rendered.skeletons == 1 && rendered.meshes == 2 &&
                 rendered.morphTargets >= 2 && rendered.morphTargets <= 8 && rendered.approximatedLayers == 0)
    precondition(rendered.data == again.data && p == stage)
    try save(rendered,"warp-actions")
    try save(GLBExport.encode(p, includeMorphs:true, raster:texture),"warp-main")
    var solo = p; solo.layers = [image]
    let only = try GLBExport.encode(solo, includeActions:true, includeMorphs:true, raster:texture)
    precondition(only.meshes == 1 && only.skeletons == 0 && only.actionCount == 2)
    try save(only,"warp-solo")
    reject("warp guide-only") { try GLBExport.encode(p, includeMorphs:true) }
    reject("warp padding mismatch") { try GLBExport.encode(p,includeMorphs:true) { layer in
        .init(png:png,bounds:layer.bounds.insetBy(-5,-5))
    } }
    reject("warp + ordinary skin double-bake") {
        var bad = p; bad.layers[0].boundBoneIDs = [pin.id]
        return try GLBExport.encode(bad,includeMorphs:true,raster:texture)
    }
    reject("warp requires nonprojective topology") {
        var bad = p; bad.layers[0].warpCage = try WarpCage(bounds:bounds,columns:1,rows:1)
        return try GLBExport.encode(bad,includeMorphs:true,raster:texture)
    }
    reject("warp requires animated poses") {
        var bad = p; bad.bones[0].anim = BoneAnimation(); bad.layers[0].warpCage?.keys.removeLast()
        return try GLBExport.encode(bad,includeMorphs:true,raster:texture)
    }
    reject("unevaluable cage due to action pin fold") {
        var bad = p
        bad.actions?[1].bones[pin.id]?.x = line(0,-80,0.75)
        return try GLBExport.encode(bad,includeActions:true,includeMorphs:true,raster:texture)
    }
    reject("warp target budget") {
        var bad = p
        var grid = try WarpCage(bounds:bounds,columns:4,rows:4)
        grid.keys[0].easing = .linear
        for (i,v) in [6,7,8,11,12,13,16,17,18].enumerated() {
            var points = grid.rest; points[v].x += 2
            grid.keys.append(.init(time:Double(i+1)/24,controls:points,easing:.linear,hold:false))
        }
        bad.layers[0].warpCage = grid; bad.bones[0].anim = BoneAnimation()
        return try GLBExport.encode(bad,includeMorphs:true,raster:texture)
    }
    print("PASS GLB morph Swift: native save/reopen, genuine cage + Smart Bone + action samples, static fallback, conventional skin, refusal limits")
}
try morphCases()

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
do {
    var masked = p
    let art = VectorArt(shapes:[VectorShape(fillHex:"#117755",commands:Shapes.rect(.init(minX:1,minY:1,maxX:12,maxY:12)))])
    var settings = ParticleSettings()
    settings.areaW = masked.canvasWidth; settings.areaH = masked.canvasHeight
    let emission = Layer(name:"遮罩粒子",kind:.particle,order:masked.maxOrder+1,art:art,bounds:art.bounds,particle:settings)
    let base = Layer(name:"辅助画层",kind:.vector,order:masked.maxOrder+2,visible:false,art:art,bounds:art.bounds)
    let content = Layer(name:"遮罩内容",kind:.vector,order:masked.maxOrder+3,art:art,bounds:art.bounds)
    masked.layers += [emission,base,content]
    let source = try GroupCompositeEdit.create(name:"引擎交付拒绝测试",members:[emission.id,base.id],in:&masked)
    try MaskStackEdit.apply(.set(target:content.id,entries:[.init(source:source,composited:true)]),in:&masked)
    for fbx in [false,true] {
        var called = false
        let raster: (Layer) throws -> GLBExport.Texture = { row in called = true; return texture(row) }
        do {
            if fbx { _ = try FBXExport.encode(masked,raster:raster) }
            else { _ = try GLBExport.encode(masked,raster:raster) }
            fatalError("engine artwork silently dropped a composed particle mask")
        } catch GLBExport.Problem.compositedParticles {
            precondition(!called,"unsupported output should fail before requesting raster data")
        }
        if fbx { let rig = try FBXExport.encode(masked); precondition(!rig.data.isEmpty) }
        else { let rig = try GLBExport.encode(masked); precondition(!rig.data.isEmpty) }
    }
    print("PASS GLB/FBX authored particle-mask artwork refused; rig-only survives")
}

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

// One mouth, no bitmap, no armature: animate quadratic and cubic handles
// both by hand and through a Smart Shape dial in two unplaced Action clips.
// A texture callback here would conceal a frozen first-frame regression.
func vectorMorphCases() throws {
    func line(_ a:Double,_ b:Double,_ seconds:Double) -> Track {
        Track(keys:[.init(time:0,value:a,easing:.linear),.init(time:seconds,value:b,easing:.linear)])
    }
    var stage = Project(name:"Private title must not escape")
    stage.canvasWidth = 400; stage.canvasHeight = 240; stage.duration = 1; stage.fps = 24
    var dial = Bone(name:"Lip driver",head:Vec2(80,20),length:40)
    dial.anim.rotation = line(0,30,1)
    stage.bones = [dial]
    func lips(_ t:Double,_ dial:Double) -> VectorArt {
        let left = Vec2(155,120), right = Vec2(245,120)
        let commands:[PathCommand] = [
            .move(left), .quad(control:Vec2(200+12*t,96-20*dial),to:right),
            .cubic(c1:Vec2(234,148+11*t+6*dial),c2:Vec2(166,148+4*t+6*dial),to:left), .close
        ]
        return VectorArt(shapes:[VectorShape(fillHex:"#C04488CC",commands:commands,opacity:0.75)])
    }
    let base = lips(0,0)
    var lip = Layer(name:"Lip",kind:.vector,order:1,art:base,bounds:base.bounds)
    lip.anim.x = line(0,10,1)
    try lip.keyVectorArt(lips(1,0),at:1,easing:.linear)
    stage.layers = [lip]
    for angle in [-60.0,60.0] {
        try stage.setSmartShape(layerID:lip.id,driver:dial.id,angle:angle,shape:lips(0,angle/60))
    }
    for (name,duration,end) in [("Smile",0.5,60.0),("Narrow",0.75,-60.0)] {
        var performance = BoneAnimation(); performance.rotation = line(0,end,duration)
        try stage.storeAction(ActionClip(name:name,duration:duration,bones:[dial.id:performance],layers:[:]))
    }
    let file = folder.appendingPathComponent("mouth.animuse")
    try JSONEncoder().encode(stage).write(to:file)
    let p = try ProjectFile.decode(Data(contentsOf:file))
    precondition(p == stage && p.actionInstanceList.isEmpty && GLBExport.hasMorphSource(p.layers[0]))
    let legacy = try GLBExport.encode(p,raster:texture)
    precondition(legacy.approximatedLayers == 1 && legacy.morphTargets == 0)
    func vector(_ project:Project,_ actions:Bool) throws -> GLBExport.Output {
        try GLBExport.encode(project,includeActions:actions,includeMorphs:true) { layer in
            fatalError("Solid morph must not bake a bitmap: " + layer.name)
        }
    }
    let result = try vector(p,true), again = try vector(p,true)
    precondition(result.data == again.data && stage == p && result.samples == 57)
    precondition(result.meshes == 1 && result.skeletons == 0 && result.actionCount == 2 &&
                 result.approximatedLayers == 0 && (2...8).contains(result.morphTargets))
    try save(result,"mouth-actions")
    try save(vector(p,false),"mouth-main")
    var mixed = p
    let cardBounds = Rect(center:Vec2(200,120),size:Vec2(100,80))
    let cardArt = VectorArt(shapes:[VectorShape(fillHex:"#113355",commands:Shapes.rect(cardBounds))],bounds:cardBounds)
    var card = Layer(name:"Caged",kind:.vector,order:0,art:cardArt,bounds:cardBounds)
    var cage = try WarpCage.custom(bounds:cardBounds,text:"0.5,0.5 | 0,2,4 2,3,4 3,1,4 1,0,4")
    cage.keys[0].easing = .linear
    var end = cage.rest; end[4].x += 10
    cage.keys.append(.init(time:1,controls:end,easing:.linear,hold:false))
    let pin = Bone(name:"Vector pin",head:Vec2(180,120),length:20)
    mixed.bones.append(pin)
    for angle in [-60.0,60.0] {
        try mixed.setSmartChannel(target:pin.id,driver:dial.id,property:.boneRotation,angle:angle,delta:angle/3)
    }
    cage.bones[4] = pin.id
    card.warpCage = cage; mixed.layers.insert(card,at:0)
    let combo = try GLBExport.encode(mixed,includeActions:true,includeMorphs:true) { layer in
        precondition(layer.id == card.id)
        return texture(layer)
    }
    precondition(combo.meshes == 2 && combo.approximatedLayers == 1 &&
                 combo.morphTargets >= result.morphTargets+2)
    try save(combo,"mouth-cage")
    var loneCage = mixed; loneCage.layers = [card]
    let baked = try GLBExport.encode(loneCage,includeActions:true,includeMorphs:true,raster:texture)
    precondition(baked.meshes == 1 && baked.skeletons == 0 && baked.actionCount == 2 &&
                 baked.morphTargets == combo.morphTargets - result.morphTargets)
    try save(baked,"vector-cage")
    var only = p; only.layers[0].pointAnimation = nil; only.bones[0].anim = BoneAnimation()
    let actionOnly = try vector(only,true)
    precondition(actionOnly.morphTargets == 2)
    try save(actionOnly,"mouth-actions-only")
    var pointOnly = p; pointOnly.layers[0].smartShapes = nil; pointOnly.bones = []
    pointOnly.actions = nil
    try save(vector(pointOnly,false),"mouth-point")
    func refused(_ label:String,_ project:Project, actions:Bool = false) throws {
        try ProjectFile.validate(project)
        do { _ = try vector(project,actions); fatalError("Unexpected vector success: " + label) }
        catch GLBExport.Problem.morph { print("Rejected vector:",label) }
    }
    try refused("no mainline movement",only)
    var stroke = p; stroke.layers[0].art?.shapes[0].strokeHex = "#F5F5F5"
    stroke.layers[0].art?.shapes[0].strokeWidth = 3
    try refused("outline",stroke)
    var skin = p; skin.layers[0].boundBoneIDs = [dial.id]
    try refused("skin",skin)
    // Stable source topology alone is not enough. Reject actual
    // self-intersection, a reversed winding and a non-simple star.
    func polygon(_ from:[Vec2],_ to:[Vec2]) throws -> Project {
        var project = Project(); project.duration = 1; project.fps = 24
        func art(_ points:[Vec2]) -> VectorArt {
            VectorArt(shapes:[VectorShape(fillHex:"#833177",commands:Shapes.polygon(points))])
        }
        let rest = art(from)
        var layer = Layer(name:"Plane",kind:.vector,art:rest,bounds:rest.bounds)
        try layer.keyVectorArt(art(to),at:1,easing:.linear)
        project.layers = [layer]
        return project
    }
    let box = [Vec2(0,0),Vec2(100,0),Vec2(100,100),Vec2(0,100)]
    var crossed = box; crossed.swapAt(1,2)
    try refused("fold between keys",polygon(box,crossed))
    let stars = (0..<5).map { Vec2(40,0).rotated(by:4 * Double.pi * Double($0) / 5) }
    try refused("winding twice",polygon(stars,stars.map { $0 + .unitY }))
    var rectangle = box; rectangle[1].x += 13
    try save(vector(polygon(box,rectangle),false),"vector-lines")
    var long = p; long.duration = 300
    try refused("flattened vertex budget",long)
    var invalidAction = p
    try invalidAction.setSmartShape(layerID:lip.id,driver:dial.id,angle:-60,shape:lips(0,-6))
    try refused("fold in unplaced clip",invalidAction,actions:true)
    print("PASS GLB vector: native point keys, Smart Shape, two unplaced clips, cage texture, fail-closed topology and budget")
}
try vectorMorphCases()

/// Three independently painted contours, including a U with its mean in
/// empty space and a reverse-wound forepart. A common mesh clock, not three
/// adjacent images of the first pose, must carry the animator's edits.
func layeredMorphCases() throws {
    func line(_ a:Double,_ b:Double,_ seconds:Double) -> Track {
        Track(keys:[.init(time:0,value:a,easing:.linear),.init(time:seconds,value:b,easing:.linear)])
    }
    func art(_ hand:Double,_ dial:Double) -> VectorArt {
        let u = [Vec2(140,76),Vec2(232,76),Vec2(232,154),Vec2(208,154),
                 Vec2(208-8*hand,107),Vec2(164,107+6*dial),Vec2(164,154),Vec2(140,154)]
        let bridge = [Vec2(152+8*dial,129),Vec2(214+9*dial,96-3*hand),
                      Vec2(220+9*dial,114),Vec2(158+8*dial,145)]
        let tack = [Vec2(215,98),Vec2(228,98),Vec2(228,116),Vec2(215,116)]
        return VectorArt(shapes:[
            VectorShape(fillHex:"#AA4433",commands:Shapes.polygon(u)),
            VectorShape(fillHex:"#33885C",commands:Shapes.polygon(bridge.reversed())),
            VectorShape(fillHex:"#244BA8",commands:Shapes.polygon(tack)),
        ])
    }
    var stage = Project(name:"Private title must not escape")
    stage.canvasWidth = 400; stage.canvasHeight = 240; stage.duration = 1; stage.fps = 24
    var dial = Bone(name:"Window driver",head:Vec2(80,20),length:40)
    dial.anim.rotation = line(0,30,1)
    stage.bones = [dial]
    let base = art(0,0)
    var layer = Layer(name:"Window",kind:.vector,order:0,art:base,bounds:base.bounds)
    layer.anim.x = line(0,10,1)
    try layer.keyVectorArt(art(1,0),at:1,easing:.linear)
    stage.layers = [layer]
    for angle in [-60.0,60.0] {
        try stage.setSmartShape(layerID:layer.id,driver:dial.id,angle:angle,shape:art(0,angle/60))
    }
    for (name,seconds,end) in [("Open",0.5,60.0),("Close",0.75,-60.0)] {
        var motion = BoneAnimation(); motion.rotation = line(0,end,seconds)
        try stage.storeAction(.init(name:name,duration:seconds,bones:[dial.id:motion],layers:[:]))
    }
    let file = folder.appendingPathComponent("layered-vector.animuse")
    try JSONEncoder().encode(stage).write(to:file)
    let p = try ProjectFile.decode(Data(contentsOf:file))
    func output(_ project:Project) throws -> GLBExport.Output {
        try GLBExport.encode(project,includeActions:true,includeMorphs:true) { layer in
            fatalError("No texture expected for the overlapping contours: " + layer.name)
        }
    }
    let glb = try output(p), repeatExport = try output(p)
    precondition(stage == p && p.actionInstanceList.isEmpty && glb.data == repeatExport.data)
    precondition(glb.meshes == 1 && glb.skeletons == 0 && glb.actionCount == 2 &&
                 glb.approximatedLayers == 0 && (2...8).contains(glb.morphTargets))
    try save(glb,"layered-vector")
    func refuse(_ project:Project,_ label:String) throws {
        try ProjectFile.validate(project)
        do { _ = try output(project); fatalError("Unexpected layered contour success: " + label) }
        catch GLBExport.Problem.morph { print("Rejected layered vector:",label) }
    }
    var alpha = p; alpha.layers[0].art?.shapes[1].opacity = 0.5
    try refuse(alpha,"partly translucent overlapped paint")
    var wrapper = Layer(name:"Translucent group",kind:.group,childIDs:[layer.id])
    wrapper.anim.opacity = line(0.8,0.8,1)
    var group = p; group.layers[0].parentID = wrapper.id; group.layers.append(wrapper)
    try refuse(group,"effective opacity from parent")
    var compound = p
    compound.layers[0].pointAnimation = nil; compound.layers[0].smartShapes = nil
    var hole = art(0,0)
    hole.shapes[0].commands += Shapes.rect(Rect(minX:181,minY:83,maxX:201,maxY:98))
    compound.layers[0].art = hole
    try compound.layers[0].keyVectorArt(hole.transformed(by:.translation(.unitX)),at:1,easing:.linear)
    try refuse(compound,"multiple subpaths inside one shape")
    var folded = p
    var bad = art(0,0)
    bad.shapes[0].commands.swapAt(1,6)
    try folded.setSmartShape(layerID:layer.id,driver:dial.id,angle:-60,shape:bad)
    try refuse(folded,"shared concave topology folds in an unplaced action")
    print("PASS GLB layered vector: three paint slots, native save/reopen, shared action weights, alpha/subpath/fold refusal")
}
try layeredMorphCases()

func coloredHandoffCases() throws {
    var p = Project(); p.fps = 24; p.duration = 1
    p.bones = [Bone(name:"Guide",head:Vec2(70,70),length:40)]
    let box = Rect(minX:100,minY:100,maxX:160,maxY:140)
    var shape = VectorShape(fillHex:"#662A34",commands:Shapes.rect(box))
    let plain = VectorArt(shapes:[shape])
    shape.pointColors = PointColors(vertices:[.init(hex:"#08A858",strength:0.75),nil,nil,nil])
    let colored = VectorArt(shapes:[shape])
    var tint = Layer(name:"Tint",kind:.vector,art:colored,bounds:colored.bounds)
    try tint.keyVectorArt(colored.transformed(by:.translation(.unitX)),at:1,easing:.linear)
    p.layers = [tint]

    func refused(_ source:Project, fbx:Bool = false, morph:Bool = false, library:Bool = false) throws {
        var rasterized = false
        func raster(_ layer:Layer) -> GLBExport.Texture {
            rasterized = true; return texture(layer)
        }
        do {
            if fbx { _ = try FBXExport.encode(source,raster:raster) }
            else { _ = try GLBExport.encode(source,includeActions:library,includeMorphs:morph,raster:raster) }
            fatalError("Visible interior pigment was silently discarded")
        } catch GLBExport.Problem.pointColored(let name) {
            precondition(name == tint.name && !rasterized)
        }
    }
    try ProjectFile.validate(p)
    try refused(p)
    try refused(p,morph:true)
    try refused(p,fbx:true)
    let glb = try GLBExport.encode(p), fbx = try FBXExport.encode(p)
    precondition(glb.meshes == 1 && glb.skeletons == 1 && fbx.meshes == 1 && fbx.skeletons == 1)

    var cel = Layer(name:"Base",kind:.vector,art:plain,bounds:plain.bounds)
    let sw = Layer(name:"Select",kind:.switchLayer,childIDs:[cel.id,tint.id])
    cel.parentID = sw.id; tint.parentID = sw.id
    p.layers = [sw,cel,tint]
    var reveal = LayerAnimation()
    reveal.switchIndex.keys = [.init(time:0,value:0),.init(time:0.5,value:1)]
    try p.storeAction(.init(name:"Pigment",duration:0.5,bones:[:],layers:[sw.id:reveal]))
    let staticExport = try GLBExport.encode(p) { layer in precondition(layer.id == cel.id); return texture(layer) }
    precondition(staticExport.meshes == 1 && p.actionInstanceList.isEmpty)
    try refused(p,library:true)
    print("PASS GLB/FBX point colors: visible ordinary/morph/FBX or action-only guard before raster; skeleton and hidden branches survive")
}
try coloredHandoffCases()
