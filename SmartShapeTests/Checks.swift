let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
var checks = 0
func check(_ condition: Bool, _ message: String = "", line: Int = #line) {
    if !condition { fatalError("Smart dials \(line): \(message)") }
    checks += 1
}
func near(_ actual: Double, _ expected: Double, line: Int = #line) {
    check(abs(actual - expected) < 0.00001, "got \(actual), expected \(expected)", line: line)
}
func near(_ actual: Vec2, _ expected: Vec2, line: Int = #line) {
    check(actual.distance(to: expected) < 0.00001, "got \(actual), expected \(expected)", line: line)
}
func reject(_ body: () throws -> Void, line: Int = #line) {
    do { try body(); fatalError("accepted invalid dial \(line)") } catch { checks += 1 }
}
func stage(_ name: String) -> Project {
    var p = Project(name: name)
    p.canvasWidth = 320; p.canvasHeight = 192; p.fps = 24; p.duration = 2.25
    p.transparentBackground = false; p.backgroundHex = "#0A1530"
    return p
}
func drawing(_ name: String, _ shapes: [VectorShape], order: Int = 0) -> Layer {
    let v = VectorArt(shapes: shapes)
    return Layer(name: name, kind: .vector, order: order, art: v, pivot: v.bounds.center, bounds: v.bounds)
}
func publish(_ project: Project, _ name: String, frames: [Int]) throws {
    let url = out.appendingPathComponent(name + ".animuse-pack")
    try ProjectPack.save(project, audioURL: nil, to: url)
    let read = try ProjectPack.load(Data(contentsOf: url)).0
    check(read == project, "project-pack roundtrip")
    let page = HTMExport.encode(project: read, audio: nil, options: .init(fps: project.fps))
    check(page.contains("ANIMUSE-RUNTIME-END"))
    try Data(page.utf8).write(to: out.appendingPathComponent(name + ".html"))
    for f in frames {
        let data = try StandaloneSVG.encode(read, time: Double(f)/Double(project.fps))
        try data.write(to: out.appendingPathComponent("\(name)-\(f).svg"))
    }
}
func sample(_ p: Project, _ time: Double, _ index: Int = 0) -> [ArtPoint] {
    let pose = Pose(project: p, time: time)
    return PointEditing.points(in: VectorPointPose(layer: p.layers[index], pose: pose)!.posed)
}

let rectangle = VectorShape(fillHex: "#FFD851", commands: Shapes.polygon([Vec2(48,68), Vec2(160,68), Vec2(160,108), Vec2(48,108)]))
let slat = drawing("Slat", [rectangle])
let width = Bone(name: "Width", head: Vec2(18,148)), lift = Bone(name: "Lift", head: Vec2(18,172))
let a = width.id, b = lift.id, id = slat.id
var legacy = stage("Twin dials")
legacy.layers = [slat]
legacy.bones = [width, lift]
let old = try JSONEncoder().encode(legacy)
check(!String(decoding: old, as: UTF8.self).contains("smartShapes"))
check(!String(decoding: old, as: UTF8.self).contains("smartChannels"))
check(try ProjectFile.decode(old) == legacy)
let vm = AppModel()
vm.project = legacy
let epoch = vm.documentEpoch
reject { try vm.commitSmartDial("stale", epoch: UUID(), revision: 0) { $0.layers = [] } }
reject { try vm.commitSmartDial("stale", epoch: epoch, revision: 1) { $0.layers = [] } }
reject {
    try vm.commitSmartDial("abort", epoch: epoch, revision: 0) { p in
        try p.setSmartShape(layerID: id, driver: a, angle: 32, indices: [1], deltas: [Vec2(20,0)])
        try p.keySmartDriver(driver: a, angle: -500, time: 0)
    }
}
check(vm.project == legacy && !vm.paused && vm.history.undoStack.isEmpty)
try vm.commitSmartDial("signed", epoch: epoch, revision: 0) { p in
    try p.setSmartShape(layerID: id, driver: a, angle: 60, indices: [1,2], deltas: [Vec2(40,0), Vec2(40,0)], strength: 2)
    try p.setSmartShape(layerID: id, driver: a, angle: -60, indices: [1,2], deltas: [Vec2(-20,0), Vec2(-20,0)])
    try p.setSmartShape(layerID: id, driver: a, angle: 30, indices: [1], deltas: [Vec2(2,0)])
    try p.setSmartShape(layerID: id, driver: a, angle: 30, indices: [1,2], deltas: [Vec2(30,0), Vec2(30,0)])
    try p.setSmartShape(layerID: id, driver: b, angle: 40, indices: [0,1,2], deltas: [Vec2(0,-32), Vec2(12,-32), Vec2(12,0)])
    try p.keySmartDriver(driver: a, angle: -60, time: 0)
    try p.keySmartDriver(driver: a, angle: 60, time: 2)
    try p.keySmartDriver(driver: b, angle: 40, time: 2)
}
let rig = vm.project
check(vm.paused && vm.revision == 1 && vm.history.undoStack.count == 1)
check(vm.history.undo(current: rig, time: 0)?.0 == legacy)
check(vm.history.redo(current: legacy, time: 0)?.0 == rig)
check(rig.layers[0].smartShapes![0].stops.map(\.angle) == [-60, 30, 60])
check(rig.layers[0].samplesVectorGeometry && !rig.layers[0].hasPointKeys && rig.layers[0].art == slat.art)
check(AnimatedLayerIndex(rig).authored.contains(id))
check(TraceSettings(mode: .selectedKeys).samples(in: rig, at: 1, count: 2, layerID: id).map(\.time).sorted() == [0,2])
for f in Array(0...48) + [26,0,48,24] {
    let t = Double(f) / 24
    let pose = Pose(project: rig, time: t)
    let source = rig.layers[0]
    let sample = VectorPointPose(layer: source, pose: pose)!
    let points = PointEditing.points(in: sample.posed)
    let dx = t < 1 ? (t - 1)*20 : t < 1.5 ? (t - 1)*60 : 30+(t - 1.5)*100
    near(points[0].position, Vec2(48,68-16*t))
    near(points[1].position, Vec2(160+dx+6*t,68-16*t))
    near(points[2].position, Vec2(160+dx+6*t,108))
    near(points[3].position, Vec2(48,108))
    check(sample.local == source.art && source.art == slat.art)
    near(source.posedDrawingBounds(pose).maxX,161+dx+6*t)
    let render = RenderInputs.pointFrame(layer: source, pose: pose)!
    check(render.art == sample.posed && render.boneIDs.isEmpty && render.bounds == sample.posed.bounds)
    for (rest, shown) in zip(PointEditing.points(in: sample.local), points) {
        near(sample.localTarget(shown.position, for: shown.ref)!, rest.position)
    }
}
try publish(rig,"calibration",frames:[0,12,24,36,48])
var mask = rig
mask.layers[0].visible = false
let panel = VectorShape(fillHex:"#56EED8",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:320,maxY:192)))
var matte = drawing("Paper", [panel], order: 1)
matte.maskLayerID = id
mask.layers.append(matte)
try publish(mask,"matte",frames:[0,12,24,36,48])

// Compound authored point keys, constraints, translation, skin and drag inversion.
var keyed = rig
let warp = slat.art!.transformed(by: .translation(Vec2(12, 9)))
try keyed.layers[0].keyVectorArt(warp, at: 2, easing: .linear)
let capturedKeys = keyed.layers[0].pointAnimation
keyed.layers[0].boundBoneIDs = [a]
keyed.layers[0].bindingMode = .rigid
keyed.layers[0].anim.x.setKey(time: 0, value: 32)
keyed.layers[0].anim.rotation.setKey(time: 0, value: 13)
for f in 0...48 {
    let t = Double(f) / 24
    let pose = Pose(project: keyed, time: t)
    let v = VectorPointPose(layer: keyed.layers[0], pose: pose)!
    let visible = PointEditing.points(in: v.canvas)
    let local = PointEditing.points(in: v.local)
    let raw = sample(rig,t)
    for i in visible.indices {
        let expected = pose.skinMatrix(forBone:a).apply(raw[i].position + Vec2(12,9)*(t/2))
        near(visible[i].position, v.world.apply(expected))
        near(v.localTarget(visible[i].position, for: visible[i].ref)!, local[i].position)
    }
}
check(keyed.layers[0].pointAnimation == capturedKeys && keyed.layers[0].art == slat.art)
var limited = rig
limited.bones[0].constraints = AngleConstraint(minDeg: -15, maxDeg: 20)
near(sample(limited,0)[1].position.x, 155)
near(sample(limited,2)[1].position.x, 192)
let unchanged = limited
reject { try limited.keySmartDriver(driver:a, angle:60, time:1) }
check(limited == unchanged)
var fast = legacy
fast.fps = 120
try fast.keySmartDriver(driver:a, angle:15, time:1/120)
try fast.keySmartDriver(driver:a, angle:30, time:2/120)
let priorID = fast.bones[0].anim.rotation.keys[1].id
try fast.keySmartDriver(driver:a, angle:17, time:1/120)
check(fast.bones[0].anim.rotation.keys.map(\.value) == [0,17,30] && fast.bones[0].anim.rotation.keys[1].id == priorID)
var action = rig
var wave = BoneAnimation()
wave.rotation.setKey(time:0,value:-30)
wave.rotation.setKey(time:2,value:-30)
let clip = ActionClip(name:"narrow",duration:2,bones:[a:wave],layers:[:])
try action.storeAction(clip)
try action.linkAction(clipID:clip.id,name:"blend",start:0,duration:2,weight:0.5)
near(sample(action,1)[1].position.x, 161)  // (-15°) plus the second driver's 6px.
let beforeAction = action
reject { try action.keySmartDriver(driver:a,angle:42,time:1) }
check(action == beforeAction)

// Real local target capture from a cubic path: anchor, handle and welded seam.
let oval = VectorShape(fillHex:"#12BCBE", commands:Shapes.ellipse(center:Vec2(130,110),rx:65,ry:30))
let face = drawing("Draft",[rectangle, oval])
var curved = legacy
curved.layers = [face]
var board = try SmartSculpt(layer:face)
try board.move(PointRef(shape:1, command:0, role:.anchor),to:Vec2(134,56))
try board.move(PointRef(shape:1, command:2, role:.controlIn),to:Vec2(202,137))
check(board.base == face.art && board.base != board.shape)
try curved.setSmartShape(layerID:face.id,driver:a,angle:-45,shape:board.shape,easing:.easeIn)
let recorded = curved.layers[0].smartShapes![0].stops[0]
check(recorded.indices.count >= 4)
check(try SmartSculpt(layer:face,stop:recorded).shape == board.shape)
try curved.keySmartDriver(driver:a,angle:-45,time:1)
let restPts = PointEditing.points(in:board.base), goalPts = PointEditing.points(in:board.shape)
for (i,point) in sample(curved,0.5).enumerated() { near(point.position, restPts[i].position.lerp(goalPts[i].position,0.125)) }
for (i,point) in sample(curved,2).enumerated() { near(point.position, goalPts[i].position) }
var ref = face; ref.id = UUID(); ref.visible = false
try ref.keyVectorArt(board.shape, at:1, easing:.linear)
curved.layers.append(ref)
try curved.setSmartShape(layerID:face.id,driver:b,angle:45,source:ref.id,time:1)
check(curved.layers[0].smartShapes![1].stops[0].deltas == recorded.deltas)
check(curved.layers[1] == ref && curved.layers[0].art == face.art)
try curved.removeSmartShape(layerID:face.id,driver:b,angle:45)
var beforeStack = sample(curved,1)
_ = try ShapeStackEdit.apply(layerID:face.id,selection:[1],move:.back,in:&curved)
try ProjectFile.validate(curved)
let afterStack = sample(curved,1)
check(afterStack.map(\.position) == (Array(beforeStack.dropFirst(4)) + Array(beforeStack.prefix(4))).map(\.position))
Mirror.flipLayer(face.id,in:&curved)
for (old, now) in zip(afterStack,sample(curved,1)) { near(now.position,Vec2(320-old.position.x,old.position.y)) }

// Multi-stop replacement, removal, sparse indices, clamped endpoints.
var modest = rig
try modest.setSmartShape(layerID:id,driver:a,angle:30,indices:[3],deltas:[Vec2(0,-15)])
near(sample(modest,1.75)[1].position.x,160+40+10.5)
near(sample(modest,1.75)[3].position.y,100.5)
try modest.removeSmartShape(layerID:id,driver:a,angle:30)
try modest.keySmartDriver(driver:a,angle:130,time:2)
near(sample(modest,2)[1].position,Vec2(252,36))
try modest.removeSmartShape(layerID:id,driver:a)
try modest.removeSmartShape(layerID:id,driver:b)
check(!modest.layers[0].hasSmartShapes && modest.layers[0].art == slat.art)
var bad = rig
for angle in [0.0,0.001,181,-182,.nan,.infinity] {
    reject { try bad.setSmartShape(layerID:id,driver:a,angle:angle,indices:[0],deltas:[.zero]) }
}
for ids in [[],[0,0],[-1],[4]] {
    reject { try bad.setSmartShape(layerID:id,driver:a,angle:45,indices:ids,deltas:ids.map { _ in Vec2(1,1) }) }
}
reject { try bad.setSmartShape(layerID:id,driver:a,angle:45,indices:[0],deltas:[Vec2(.nan,0)]) }
reject { try bad.setSmartShape(layerID:id,driver:a,angle:45,indices:[0],deltas:[Vec2(20000,0)]) }
reject { try bad.setSmartShape(layerID:id,driver:a,angle:45,indices:[0],deltas:[Vec2(1,0)],strength:2.1) }
reject { try bad.setSmartShape(layerID:id,driver:UUID(),angle:45,indices:[0],deltas:[.zero]) }
reject { try bad.setSmartShape(layerID:id,driver:a,angle:45,source:id,time:0) }
reject { try bad.removeSmartShape(layerID:id,driver:a,angle:37) }
reject { try bad.layers[0].appendLiquidShape(points:[.zero,.unitX,.unitY],fillHex:"#FF5500",operation:.add) }
check(bad == rig)
bad.layers[0].smartShapes![0].stops[0].indices = [9,9]
reject { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
bad = rig; bad.layers[0].smartShapes![0].driver = UUID()
reject { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
bad = rig; bad.layers[0].smartShapes![0].stops.reverse()
reject { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }

// All fifteen signed additive channels, including keyed channels and camera.
var props = rig
let pivot = props.layers[0].pivot
var dest = Bone(name:"Follower", head:Vec2(112,150))
dest.anim.x.setKey(time:0,value:10)
props.bones.append(dest)
props.layers[0].anim.x.setKey(time:0,value:11)
props.layers[0].anim.opacity.setKey(time:0,value:0.75)
let choice = UUID(), first = UUID(), second = UUID()
props.layers.append(Layer(id:choice,name:"Faces",kind:.switchLayer,childIDs:[first,second]))
props.layers.append(Layer(id:first,name:"A",kind:.group,parentID:choice))
props.layers.append(Layer(id:second,name:"B",kind:.group,parentID:choice))
let offsets: [SmartProperty: Double] = [
    .layerX: 23, .layerY: 15, .layerRotation: 30, .layerScaleX: 0.2, .layerScaleY: -0.4, .layerOpacity: -0.3, .layerSwitch: 1,
    .boneX: -8, .boneY: 15, .boneRotation: -20, .boneScaleX: -0.5, .boneScaleY: 0.8,
    .cameraX: 14, .cameraY: -3, .cameraZoom: 0.15
]
check(offsets.count == 15)
for key in SmartProperty.allCases where !key.isPaint && !key.isEffect && key.optic == nil && key != .layerVisibility {
    let target: UUID? = key.isCamera ? nil : key.isBone ? dest.id : key == .layerSwitch ? choice : id
    try props.setSmartChannel(target:target,driver:a,property:key,angle:60,delta:offsets[key]!)
}
try props.setSmartChannel(target:id,driver:a,property:.layerX,angle:-60,delta:-8)
try props.setSmartChannel(target:id,driver:b,property:.layerX,angle:40,delta:5)
let restored = try ProjectFile.decode(JSONEncoder().encode(props))
check(restored == props)
let neutral = Pose(project:props,time:1)
near(neutral.layerTransform[id]!.apply(pivot), pivot+Vec2(13.5,0))
near(Pose(project:props,time:0).layerTransform[id]!.apply(pivot), pivot+Vec2(3,0))
for frame in 0...24 {
    let u = Double(frame)/24, t = 1+u
    let pose = Pose(project:restored,time:t)
    let xf = pose.layerTransform[id]!
    let center = pivot + Vec2(11+u*23+2.5*t,15*u)
    near(xf.apply(pivot),center)
    near(xf.apply(pivot + .unitX),center + Vec2(1+u*0.2,0).rotated(by:30*u*Angle.deg2rad))
    near(xf.apply(pivot + .unitY),center + Vec2(0,1-u*0.4).rotated(by:30*u*Angle.deg2rad))
    near(pose.layerOpacity[id]!,0.75-u*0.3)
    check(pose.activeChild[choice] == (u >= 0.5 ? second : first))
    near(pose.camera.center,Vec2(160+14*u,96-3*u)); near(pose.camera.zoom,1+0.15*u)
    let head = dest.head + Vec2(10-8*u,15*u)
    near(pose.boneHead(dest),head)
    near(pose.boneWorld[dest.id]!.apply(.unitX), head + Vec2(1-u*0.5,0).rotated(by:-20*u*Angle.deg2rad))
    near(pose.boneWorld[dest.id]!.apply(.unitY), head + Vec2(0,1+u*0.8).rotated(by:-20*u*Angle.deg2rad))
    near(pose.dialRotations[dest.id]!, -20*u)
}
let stored = props
reject { try props.setSmartChannel(target:a,driver:a,property:.boneX,angle:20,delta:1) }
reject { try props.setSmartChannel(target:nil,driver:a,property:.layerY,angle:20,delta:1) }
reject { try props.setSmartChannel(target:id,driver:a,property:.cameraZoom,angle:20,delta:1) }
reject { try props.setSmartChannel(target:choice,driver:a,property:.layerSwitch,angle:20,delta:2) }
reject { try props.setSmartChannel(target:id,driver:a,property:.layerOpacity,angle:20,delta:1.2) }
reject { try props.setSmartChannel(target:id,driver:a,property:.layerRotation,angle:20,delta:.nan) }
check(props == stored)
try props.removeSmartChannel(target:id,driver:a,property:.layerX,angle:-60)
near(Pose(project:props,time:0).layerTransform[id]!.apply(pivot),pivot+Vec2(11,0))
try props.removeSmartChannel(target:nil,driver:a,property:.cameraX)
near(Pose(project:props,time:2).camera.center,Vec2(160,93))
props.removeLayer(second)
try ProjectFile.validate(props)
props.removeBone(a)
check(props.layers[0].smartShapes?.map(\.driver) == [b])
check(props.layers[0].smartChannels?.map(\.driver) == [b])
check(props.bones.last?.smartChannels == nil && props.camera.smartChannels == nil)
try ProjectFile.validate(props)

// Opt-in periodic scalar. Reference uses a forward-only 0…360 polygon,
// independent of the production signed-remainder and interpolation paths.
do {
    var base = legacy
    for (angle,x) in [(-180.0,8.0),(-90,-12),(90,24),(180,8)] {
        try base.setSmartChannel(target:id,driver:a,property:.layerX,angle:angle,delta:x)
    }
    for s in [-1.0,1.0] {
        try base.setSmartChannel(target:id,driver:a,property:.layerY,angle:180*s,delta:9*s)
    }
    let original = base.layers[0].smartChannels![0]
    check(!original.fullTurn && original.canLoop)
    near(SmartChannelTrack.sample([original],rotations:[a:270])[.layerX]!,8)
    let oldWire = try JSONEncoder().encode(original)
    check(!String(decoding:oldWire,as:UTF8.self).contains("fullTurnProperty"))
    check(try JSONDecoder().decode(SmartChannelTrack.self,from:oldWire) == original)
    reject { try base.keySmartDriver(driver:a,angle:720,time:1) }
    reject { try base.setSmartFullTurn(target:id,driver:a,property:.layerY,enabled:true) }
    reject { try base.setSmartFullTurn(target:id,driver:a,property:.layerOpacity,enabled:true) }

    let editor = AppModel()
    editor.project = base
    try editor.commitSmartDial("360",epoch:editor.documentEpoch,revision:editor.revision) { draft in
        try draft.setSmartFullTurn(target:id,driver:a,property:.layerX,enabled:true)
    }
    var scene = editor.project
    check(editor.history.undo(current:scene,time:0)?.0 == base)
    let track = scene.layers[0].smartChannels![0]
    check(track.fullTurn && track.stops == original.stops)
    check(SmartChannelTrack.remap([track],{ _ in b })?.first?.fullTurn == true)
    for angle in [-720.0,-360,0,360,720,1080] { check(track.sampleAngle(angle) == 0) }
    for angle in [-900.0,-540,-180,180,540,900] { check(track.sampleAngle(angle) == 180) }
    for angle in [Double.nan,.infinity,-Double.infinity] {
        check(SmartChannelTrack.sample([track],rotations:[a:angle]).isEmpty)
    }
    func reference(_ angle:Double) -> Double {
        let x = angle - floor(angle / 360) * 360
        let lut = [0.0,24,8,-12,0]
        let i = min(3,Int(x / 90))
        return lut[i] + (lut[i+1] - lut[i]) * ((x-Double(i*90))/90)
    }
    for tick in -2880...2880 {
        let degrees = Double(tick)/2
        let actual = SmartChannelTrack.sample([track],rotations:[a:degrees])[.layerX] ?? 0
        near(actual,reference(degrees))
    }
    for corner in [-720.0,-540,-360,-180,0,180,360,540,720] {
        for angle in [corner.nextDown,corner.nextUp,corner-1e-8,corner+1e-8] {
            near(SmartChannelTrack.sample([track],rotations:[a:angle])[.layerX] ?? 0,reference(corner))
        }
    }
    var imported = track
    imported.stops[1].incoming = .init(hold:false,cp1:nil,cp2:nil,window:Vec2(0.3,0.7))
    reject { try SmartChannelTrack.validate([imported],bones:[a],layer:slat) }
    reject { _ = try JSONEncoder().encode(imported) }
    let unchanged = scene
    reject { try scene.setSmartChannel(target:id,driver:a,property:.layerX,angle:180,delta:7) }
    reject { try scene.removeSmartChannel(target:id,driver:a,property:.layerX,angle:-180) }
    reject { try scene.setSmartChannel(target:id,driver:a,property:.layerX,angle:25,delta:2,easing:.segmentStep) }
    reject { try scene.keySmartDriver(driver:a,angle:3600.01,time:1) }
    check(scene == unchanged)
    var malformed = try JSONSerialization.jsonObject(with:JSONEncoder().encode(track)) as! [String:Any]
    check(malformed["property"] == nil && malformed["fullTurnProperty"] as? String == "layerX")
    for field in ["property","scopedProperty","scope"] {
        var broken = malformed; broken[field] = "layerX"
        reject { _ = try JSONDecoder().decode(SmartChannelTrack.self,from:JSONSerialization.data(withJSONObject:broken)) }
    }
    malformed["fullTurnProperty"] = "boneX"
    reject { _ = try JSONDecoder().decode(SmartChannelTrack.self,from:JSONSerialization.data(withJSONObject:malformed)) }

    // Mix a named action first, then wrap this one target, not its driver.
    var take = scene, source = BoneAnimation()
    source.rotation.setKey(time:0,value:0,easing:.linear)
    source.rotation.setKey(time:2,value:-1440,easing:.linear)
    let action = ActionClip(name:"Counterspin",duration:2,bones:[a:source],layers:[:])
    try take.storeAction(action)
    try take.linkAction(clipID:action.id,name:"half",start:0,duration:2,weight:0.5)
    let sample = Pose(project:take,time:0.75)
    near(sample.dialRotations[a]!, -270)
    near(sample.layerTransform[id]!.apply(slat.pivot),slat.pivot + Vec2(24,-9))

    try scene.keySmartDriver(driver:a,angle:-720,time:0)
    try scene.keySmartDriver(driver:a,angle:720,time:2)
    let restored = try ProjectFile.decode(JSONEncoder().encode(scene))
    check(restored == scene)
    for frame in 0...48 {
        let pose = Pose(project:restored,time:Double(frame)/24)
        let degrees = Double(frame*30-720)
        near(pose.dialRotations[a]!,degrees)
        near(pose.layerTransform[id]!.apply(slat.pivot),
             slat.pivot + Vec2(reference(degrees),max(-9,min(9,degrees/20))))
    }
    try scene.setSmartFullTurn(target:id,driver:a,property:.layerX,enabled:false)
    check(scene.layers == base.layers && scene.bones == restored.bones)
    near(Pose(project:scene,time:2).layerTransform[id]!.apply(slat.pivot),slat.pivot + Vec2(8,9))
}

// A held Bool gate is independent of opacity, even when the same angle
// also edits alpha. Neither interpolation nor a new frame may be invented.
do {
    var source = legacy
    source.layers[0].anim.opacity.setKey(time:0,value:0.65)
    try source.setSmartChannel(target:id,driver:a,property:.layerOpacity,angle:60,delta:0.2)
    try source.keySmartDriver(driver:a,angle:-60,time:0)
    try source.keySmartDriver(driver:a,angle:60,time:2)
    let editor = AppModel()
    editor.project = source
    try editor.commitSmartDial("held visibility",epoch:editor.documentEpoch,revision:editor.revision) { trial in
        for (angle,state) in [(15.0,0.0),(-60,1),(-45,0),(45,1)] {
            try trial.setSmartChannel(target:id,driver:a,property:.layerVisibility,angle:angle,delta:state)
        }
    }
    let saved = editor.project
    check(editor.history.undo(current:saved,time:0)?.0 == source)
    check(editor.history.redo(current:source,time:0)?.0 == saved)
    let restored = try ProjectFile.decode(JSONEncoder().encode(saved))
    check(restored == saved && restored.layers[0].anim == source.layers[0].anim)
    let stops = restored.layers[0].smartChannels!.last!.stops
    check(stops.map(\.angle) == [-60,-45,15,45] && stops.allSatisfy { $0.incoming?.hold == true })
    let tracks = restored.layers[0].smartChannels
    func gate(_ angle:Double) -> Double? {
        SmartChannelTrack.sample(tracks,rotations:[a:angle])[.layerVisibility]
    }
    check(gate(0) == nil && gate(14.99999) == nil && gate(-44.99999) == nil)
    check(gate(15) == 0 && gate(44.99999) == 0 && gate(45) == 1 && gate(165) == 1)
    check(gate(-45) == 0 && gate(-59.99999) == 0 && gate(-60) == 1 && gate(-170) == 1)
    check(SmartChannelTrack.sample(tracks,rotations:[b:60])[.layerVisibility] == nil)
    for f in 0...48 {
        let time = Double(f)/24, pose = Pose(project:restored,time:time)
        let hide = (1...6).contains(f) || (30...41).contains(f)
        let alpha = 0.65 + 0.2 * max(0,time-1)
        near(pose.effectiveOpacity(restored.layers[0]), hide ? 0 : alpha)
        near(pose.compositeMatteOpacity(restored.layers[0]),alpha)
        let svg = try StandaloneSVG.encode(restored,time:time)
        check(String(decoding:svg,as:UTF8.self).uppercased().contains("FFD851") == !hide,
              "standalone artwork respects the same held exposure at frame \(f)")
    }
    var hidden = saved
    hidden.layers[0].visible = false
    check(!Pose(project:hidden,time:2).isVisible(hidden.layers[0]))
    hidden.layers[0].visible = true
    hidden.layers[0].timelineBlock = TimelineBlock(gates:[.init(time:1.75,shown:false)])
    check(!Pose(project:hidden,time:2).isVisible(hidden.layers[0]))
    let other = drawing("Other",[rectangle],order:2)
    let parent = Layer(name:"Choice",kind:.switchLayer,childIDs:[other.id,id])
    hidden = saved
    hidden.layers[0].parentID = parent.id
    hidden.layers += [other,parent]; hidden.layers[1].parentID = parent.id
    check(!Pose(project:hidden,time:2).isVisible(hidden.layers[0]))
    hidden.layers[2].anim.switchIndex.setKey(time:0,value:1)
    check(Pose(project:hidden,time:2).isVisible(hidden.layers[0]))
    hidden.layers[2].visible = false
    check(!Pose(project:hidden,time:2).isVisible(hidden.layers[0]))
    reject { try hidden.setSmartChannel(target:parent.id,driver:a,property:.layerVisibility,angle:15,delta:0) }
    var test = saved
    for invalid in [0.5,-1.0,2.0,.nan,.infinity] {
        reject { try test.setSmartChannel(target:id,driver:a,property:.layerVisibility,angle:15,delta:invalid) }
    }
    reject { try test.setSmartChannel(target:id,driver:a,property:.layerVisibility,angle:15,delta:0,easing:.easeIn) }
    reject { try test.setSmartChannel(target:id,driver:a,property:.layerVisibility,angle:15,delta:0,scope:.init(shape:0)) }
    reject { try test.setSmartChannel(target:id,driver:b,property:.layerVisibility,angle:22,delta:1) }
    check(test == saved)
    test.layers[0].smartChannels![1].stops[0].incoming = nil
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(test)) }
    test = saved
    test.layers[0].smartChannels![1].stops[0].delta = 0.2
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(test)) }
    test = saved
    try test.removeSmartChannel(target:id,driver:a,property:.layerVisibility,angle:15)
    check(Pose(project:test,time:1.5).isVisible(test.layers[0]))
    check(!Pose(project:test,time:0.25).isVisible(test.layers[0]))
    try test.removeSmartChannel(target:id,driver:a,property:.layerVisibility)
    check(test == source)

    // A same-document copy owns its remapped driver and its private eye;
    // gate releases never punch through a private hidden frame.
    var linked = saved
    let root = Layer(name:"Rig",kind:.group,childIDs:[id])
    linked.layers[0].parentID = root.id
    linked.layers[0].order = 1
    linked.layers.insert(root,at:0)
    let wrapper = try linked.makeRigReference(to:root.id)
    let link = linked.liveRigReferences[0]
    let copy = link.layers[id]!, driver = link.bones[a]!
    check(linked.layer(copy)?.smartChannels?.last?.driver == driver && driver != a)
    check(!Pose(project:linked,time:1.5).isVisible(linked.layer(copy)!))
    reject { try linked.setSmartChannel(target:copy,driver:a,property:.layerVisibility,angle:15,delta:1) }
    try linked.editRigReferenceVisibility(wrapper,sourceLayer:id,edit:.key(frame:42,visible:false))
    let base = linked
    try linked.removeSmartChannel(target:id,driver:a,property:.layerVisibility,angle:15)
    linked = try linked.reconcilingLiveRigEdit(from:base)
    check(Pose(project:linked,time:1.5).isVisible(linked.layer(copy)!))
    check(!Pose(project:linked,time:2).isVisible(linked.layer(copy)!))
    check(Pose(project:linked,time:2).isVisible(linked.layer(id)!))
    check(try ProjectFile.decode(JSONEncoder().encode(linked)) == linked)
}

// An actual three-stage control chain, additive drivers, saved source
// keys, reordered storage and legacy feedback are independent of draw order.
do {
    var p = stage("Cascading dials")
    var driver = Bone(name:"Driver",head:Vec2(10,10))
    let follower = Bone(name:"Follower",head:Vec2(30,10))
    let tip = Bone(name:"Tip",head:Vec2(50,10))
    var extra = Bone(name:"Extra",head:Vec2(70,10))
    driver.anim.rotation.setKey(time:0,value:60)
    extra.anim.rotation.setKey(time:0,value:20)
    p.bones = [tip,follower,extra,driver]
    p.layers = [slat]
    try p.setSmartChannel(target:follower.id,driver:driver.id,property:.boneRotation,angle:60,delta:30)
    try p.setSmartChannel(target:follower.id,driver:extra.id,property:.boneRotation,angle:20,delta:10)
    try p.setSmartChannel(target:tip.id,driver:follower.id,property:.boneRotation,angle:40,delta:-50)
    try p.setSmartChannel(target:tip.id,driver:follower.id,property:.boneX,angle:40,delta:12)
    try p.setSmartChannel(target:id,driver:tip.id,property:.layerX,angle:-50,delta:25)
    let saved = try ProjectFile.decode(JSONEncoder().encode(p))
    check(saved == p)
    for order in [p.bones,Array(p.bones.reversed())] {
        p.bones = order
        let pose = Pose(project:p,time:0)
        near(pose.dialRotations[follower.id]!,40)
        near(pose.dialRotations[tip.id]!,-50)
        near(pose.boneHead(tip),tip.head+Vec2(12,0))
        near(pose.layerTransform[id]!.apply(slat.pivot),slat.pivot+Vec2(25,0))
        check(p.bone(follower.id)!.anim.rotation.isEmpty && p.bone(tip.id)!.anim.rotation.isEmpty)
    }
    let before = p
    reject { try p.setSmartChannel(target:driver.id,driver:tip.id,property:.boneRotation,angle:-50,delta:10) }
    check(before == p,"reject feedback transaction")
    // Existing serialized feedback uses the original one-pass snapshot.
    p.bones[p.boneIndex(driver.id)!].smartChannels = [
        SmartChannelTrack(driver:tip.id,property:.boneRotation,stops:[.init(angle:-50,delta:10,easing:.linear)])
    ]
    let legacy = Pose(project:p,time:0)
    near(legacy.dialRotations[driver.id]!,60)
    near(legacy.dialRotations[follower.id]!,40)
    near(legacy.dialRotations[tip.id]!,0)
    try p.removeSmartChannel(target:driver.id,driver:tip.id,property:.boneRotation)
    near(Pose(project:p,time:0).dialRotations[tip.id]!,-50)
}

// Subdivide an animated, signed multi-dial drawing without baking either
// source point keys or smart-shape stops. Compare the actual corrected locus.
do {
    var source = rig
    let original = source.layers[0].art!
    var shifted = original
    shifted.shapes[0].commands[1] = .line(original.shapes[0].commands[1].endPoint!+Vec2(24,-12))
    try source.layers[0].keyVectorArt(shifted,at:2,easing:.linear)
    let prior = source
    let bone = Bone(name:"Rigid support",head:Vec2(20,20))
    source.bones.append(bone)
    source.layers[0].bindingMode = .rigid
    source.layers[0].boundBoneIDs = [bone.id]
    let bound = source
    _ = try VectorAuthoring.apply(layerID:id,shape:0,operation:.split(command:1,t:0.375),time:0,keyed:false,in:&source)
    check(source.layers[0].boundBoneIDs == [bone.id])
    check(source.layers[0].pointAnimation?.keys.map(\.id) == prior.layers[0].pointAnimation?.keys.map(\.id))
    check(source.layers[0].smartShapes?.map(\.driver) == prior.layers[0].smartShapes?.map(\.driver))
    for frame in 0...48 {
        let t = Double(frame)/24
        let a = VectorPointPose(layer:bound.layers[0],pose:Pose(project:bound,time:t))!.posed.shapes[0].commands
        let b = VectorPointPose(layer:source.layers[0],pose:Pose(project:source,time:t))!.posed.shapes[0].commands
        near(b[0].endPoint!,a[0].endPoint!)
        near(b[1].endPoint!,a[0].endPoint!.lerp(a[1].endPoint!,0.375))
        near(b[2].endPoint!,a[1].endPoint!)
    }
    check(try ProjectFile.decode(JSONEncoder().encode(source)) == source)
    var smooth = bound
    smooth.layers[0].bindingMode = .smooth
    let saved = smooth
    // 851fbb1 added hasStableSkinGrid: a smooth skin grid keeps its lattice
    // registration across refinement, so this split is now accepted (mirrored
    // by NativeTests/VectorAuthoringAcceptanceTests smooth-sleeve test).
    _ = try VectorAuthoring.apply(layerID:id,shape:0,operation:.split(command:1,t:0.5),time:0,keyed:false,in:&smooth)
    check(smooth.layers[0].bindingMode == .smooth && smooth.layers[0].boundBoneIDs == [bone.id])
    check(smooth.layers[0].pointAnimation?.keys.map(\.id) == saved.layers[0].pointAnimation?.keys.map(\.id))
    check(smooth.layers[0].smartShapes?.map(\.driver) == saved.layers[0].smartShapes?.map(\.driver))
    check(smooth.layers[0].art!.shapes[0].commands.count == saved.layers[0].art!.shapes[0].commands.count + 1)
}

// Link/clipboard cloning must map the controls, not depend on old UUIDs.
var clone = stage("Copy")
_ = Clipboard.paste(Clipboard.copyLayer(id,from:rig,includeBones:true),into:&clone,layerOffset:.zero,boneOffset:.zero)
check(clone.bones.count == 2 && Set(clone.layers[0].rigDriverIDs).isDisjoint(with:[a,b]))
try ProjectFile.validate(clone)
near(sample(clone,2)[1].position,Vec2(252,36))
var host = stage("Link")
let link = try LinkedScenes.attach(source:rig,sourceID:"source",sourceLayerID:id,hostID:"host",to:&host)
let owned = host.linkedSceneList[0]
let mapped = owned.layers[id]!
check(host.bones.count == 2)
near(sample(host,2,host.layerIndex(mapped)!)[1].position,Vec2(252,36))
reject { try host.removeSmartShape(layerID:mapped,driver:owned.bones[a]!) }
reject { try host.keySmartDriver(driver:owned.bones[a]!,angle:25,time:1) }
try LinkedScenes.refresh(link,source:legacy,hostID:"host",in:&host)
check(host.layer(mapped)?.smartShapes == nil)
print("PASS \(checks) dial checks: signed multi-driver geometry, 15 additive channels, sculpt, inverse touch, mixed actions, undo, native pack, clipboard and links")
