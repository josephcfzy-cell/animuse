
func check(_ condition: Bool, _ label: String) {
    guard condition else { fatalError(label) }
    print("PASS", label)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
if let reviewed = ProcessInfo.processInfo.environment["TURN_INPUT_REVIEWED"] {
    let p = try ProjectPack.load(Data(contentsOf:URL(fileURLWithPath:reviewed))).0
    check(p.bones.filter { $0.tags.contains("turn:motion") }.count == 6,
          "load six reviewed bridges for the print pass")
    try printTurn(p,folder:folder,name:"Harbor-Chat")
    exit(0)
}
func export(_ p: Project, _ name: String) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(p)
    let reloaded = try ProjectFile.decode(data)
    check(reloaded == p, name + " archive preserves every edit")
    try data.write(to: folder.appendingPathComponent(name + ".animuse"))
    let html = HTMExport.encode(project: reloaded, audio: nil, options: .init(fps: p.fps))
    check(!html.isEmpty, name + " exported from reopened project")
    try html.write(to: folder.appendingPathComponent(name + ".html"), atomically: true, encoding: .utf8)
}
var seed = Project(name: "Turn visibility")
seed.fps = 24; seed.duration = 2
seed.canvasWidth = 240; seed.canvasHeight = 160; seed.transparentBackground = true
let first = Bone(name: "Front", head: Vec2(120,80))
let last = Bone(name: "Profile", head: Vec2(120,80))
seed.bones = [first, last]
for (i, branch) in seed.bones.enumerated() {
    for (j, color) in ["#ED4A22", "#1EAECE", "#FFE879"].enumerated() {
        let center = j == 2 ? Vec2(i == 0 ? 120 : 190, 35) : Vec2(120,100)
        let art = VectorArt(shapes: [VectorShape(fillHex: color,
                     commands: Shapes.circle(center: center, r: j == 2 ? 6 : 25))])
        seed.layers.append(Layer(name: "Surface \(j)", kind: .vector, order: i == 1 && j < 2 ? 1-j : j,
                                art: art, bounds: art.bounds, boundBoneIDs: [branch.id], bindingMode: .rigid))
    }
}
let groupID = try seed.addRigSet(name: "Hero", roots: [first.id, last.id])
let vm = AppModel()
vm.project = seed
do {
    try vm.createPerspectiveTurn(from: first.id, to: first.id, start: 0.25, end: 1.25, degrees: 90, crossing: 0.5)
    fatalError("invalid selection")
} catch {
    check(vm.project == seed && vm.revisions == 0 && !vm.paused && !vm.history.canUndo, "failed UI command is inert")
}
try vm.createPerspectiveTurn(from: first.id, to: last.id, start: 0.25, end: 1.25, degrees: 90, crossing: 0.5)
let p = vm.project
let group = p.rigSetList[0]
let bridge = group.rootIDs[2]
check(vm.selected == bridge && vm.paused && vm.currentTime == 0.75 && vm.revisions == 1, "UI command previews intermediate branch")
check(vm.history.undo(current: p, time: vm.currentTime)?.0 == seed &&
      vm.history.redo(current: seed, time: 0)?.0 == p, "one undo and redo restores entire turn")
check(Array(p.layers.prefix(seed.layers.count)) == seed.layers && Array(p.bones.prefix(2)) == seed.bones,
      "original rigs, paint and keys unchanged")
check(group.activeRoot(at: 0.24) == first.id && group.activeRoot(at: 0.25) == bridge
      && group.activeRoot(at: 1.249) == bridge && group.activeRoot(at: 1.25) == last.id, "no cuts leaked outside span")
let generated = p.layers.filter { $0.tags.contains("turn:surface") }
check(generated.count == 5 && generated.allSatisfy { $0.pointAnimation?.keys.count == 25 && $0.boundBoneIDs.count == 1 },
      "only occluding surfaces split; every part retains bone and Bézier keys")
let marker = generated.first { $0.name.contains("Surface 2") }!
var centers: [Double] = []
for f in 0...48 {
    let pose = Pose(project: p, time: Double(f) / 24)
    let visible = p.renderOrder.filter { pose.isVisible($0) }
    guard visible.count == 3, let top = visible.last else { fatalError("visibility \(f)") }
    guard visible[1].art?.shapes[0].fillHex == (f < 18 ? "#1EAECE" : "#ED4A22") else { fatalError("wrong occlusion \(f)") }
    guard let canvas = VectorPointPose(layer: top, pose: pose)?.canvas else { fatalError("missing pose") }
    centers.append(canvas.bounds.center.x)
}
check(centers[18] > 166 && centers[18] < 174 && Set(centers[6...30]).count == 25 &&
      zip(centers[6...29], centers[7...30]).allSatisfy { $1 > $0 - 0.5 && $1 - $0 < 8 }, "25 distinct nonlinear, continuous poses and exact crossing")
check(centers[0] == centers[6] && abs(centers[30] - 190) < 1e-7, "world-space endpoints agree")
try export(p, "Turn-Probe")
var edit = p
let ref = PointRef(shape: 0, command: 0, role: .anchor)
let index = edit.layerIndex(marker.id)!
let point = PointEditing.points(in: marker.vectorArt(at: 0.75)!)[0].position
try edit.layers[index].keyPoint(ref, to: point + Vec2(0, -3), at: 0.75)
let changed = VectorPointPose(layer: edit.layers[index], pose: Pose(project: edit, time: 0.75))!.canvas
let previous = VectorPointPose(layer: marker, pose: Pose(project: p, time: 0.75))!.canvas
check(abs(changed.bounds.minY - previous.bounds.minY + 3) < 1e-6 &&
      edit.layers[index].vectorArt(at: 0.25) == marker.vectorArt(at: 0.25), "edit the midpoint anchor without damaging endpoints")

func rejection(_ project: Project, _ name: String, start: Double = 0.25, end: Double = 1.25,
               angle: Double = 90, crossing: Double = 0.5) {
    var copy = project
    do {
        try copy.bakePerspectiveTurn(fromRoot: first.id, toRoot: last.id, start: start,
                                     end: end, degrees: angle, crossing: crossing)
        fatalError("accepted invalid " + name)
    } catch { check(copy == project, "atomic refusal: " + name) }
}
rejection(seed, "non-finite angle", angle: .nan)
rejection(seed, "infinite time", end: .infinity)
rejection(seed, "one frame", end: 7.0/24)
rejection(seed, "out-of-range crossing", crossing: 0)
var clash = seed
try clash.switchRig(id: groupID, rootID: last.id, at: 0.75)
rejection(clash, "occupied interior")
var ambiguous = seed; ambiguous.layers[3].name = "Surface 2"
rejection(ambiguous, "ambiguous correspondence")
var shared = seed; shared.layers[0].boundBoneIDs.append(last.id)
rejection(shared, "mixed palettes")
var malformed = seed; malformed.layers[0].art?.shapes[0].commands = [.move(Vec2(4,55)), .line(Vec2(8,99))]
rejection(malformed, "open vs closed")
var unsupported = seed; unsupported.layers[0].maskLayerID = seed.layers[1].id
rejection(unsupported, "stencil")
var short = seed
short.fps = 120
try short.bakePerspectiveTurn(fromRoot: first.id, toRoot: last.id, start: 0.25,
                              end: 1.25, degrees: -90, crossing: 0.25)
let keys = short.bones.last!.anim.x.keys
let handoff = short.layers.first { $0.tags.contains("turn:occlusion") }!
check(keys.count == 121 && handoff.anim.switchIndex.value(at: 0.5) == 1 &&
      handoff.anim.switchIndex.value(at: 0.49) == 0, "120 fps keys survive; custom crossover is frame-exact")
let posed = Pose(project: short, time: 0.75)
let opposite = short.layers.first { $0.tags.contains("turn:surface") && $0.name.contains("Surface 2") }!
let negative = VectorPointPose(layer: opposite, pose: posed)!.canvas.bounds.center.x
check(abs(negative - centers[18]) > 0.5, "signed perspective changes the depth projection")
var differing = seed
let newArt = VectorArt(shapes: [VectorShape(fillHex: "#FFE879", commands: Shapes.polygon([
    Vec2(198,36), Vec2(190,29), Vec2(182,36), Vec2(185,42), Vec2(195,42)]))])
differing.layers[5].art = newArt; differing.layers[5].bounds = newArt.bounds
try differing.bakePerspectiveTurn(fromRoot: first.id, toRoot: last.id, start: 0, end: 1)
let cubic = differing.layers.first { $0.tags.contains("turn:surface") && $0.name.contains("Surface 2") }!
check(cubic.pointAnimation?.topology == ["MCCCCCZ"] && cubic.pointAnimation?.keys[0].positions.count == 16,
      "ellipse to five-sided reverse polygon uses exact matched cubic pieces")
var high = seed
high.fps = 240
rejection(high, "longer than 240 frames", start: 0, end: 2)

var copied = Project(name: "Existing duplicate workflow")
copied.fps = 24; copied.duration = 2; copied.layers = Array(seed.layers.prefix(3))
copied.bones = [first]
let twin = try copied.duplicateRigAngle(rootID: first.id, name: "Alternate", groupName: "Views", at: 1.25)
let twinIndex = copied.boneIndex(twin)!
copied.bones[twinIndex].anim.x.setKey(time: 1.25, value: 15)
copied.layers[5].anim.x.setKey(time: 1.25, value: 10)
let clonedTurn = try copied.bakePerspectiveTurn(fromRoot: first.id, toRoot: twin, start: 0.25, end: 1.25)
let pin = copied.bones.first { $0.parentID == clonedTurn && $0.name.contains("Surface 2") }!
let m = Pose(project: copied, time: 0.75)
check(m.boneHead(pin).x > 132 && m.boneHead(pin).x < 138, "duplicated names, posed bones and layer placement sampled")
var winding = seed
let corners = [Vec2(110,25),Vec2(130,25),Vec2(130,45),Vec2(110,45)]
for (idx, order) in [(2,[0,1,2,3]), (5,[2,1,0,3])] {
    let square = VectorArt(shapes: [VectorShape(fillHex: "#FFE879", commands: Shapes.polygon(order.map { corners[$0] }))])
    winding.layers[idx].art = square; winding.layers[idx].bounds = square.bounds
}
let skyline = VectorArt(shapes: [VectorShape(fillHex: "#13181C", commands: Shapes.rect(Rect(minX: 0,minY: 0,maxX: 240,maxY: 160)))])
let backdrop = Layer(name: "Background", kind: .vector, order: 0, art: skyline, bounds: skyline.bounds)
winding.layers.append(backdrop)
try winding.bakePerspectiveTurn(fromRoot: first.id, toRoot: last.id, start: 0, end: 1)
let midpoint = Pose(project: winding, time: 0.5)
let display = winding.renderOrder.filter { midpoint.isVisible($0) }
let square = VectorPointPose(layer: display.last!, pose: midpoint)!.canvas
check(display.first?.id == backdrop.id && abs(square.bounds.width - 22) < 0.01 &&
      abs(square.bounds.height - 22) < 0.01, "equal-order backdrop and reversed winding do not swallow the silhouette")
try export(makeFoxTurn(), "Moon-Courier")
try checkCourier(folder)

// Both endpoints are on the floor. Only interior samples reveal this lift.
// A source-only earring must follow the pose until the exact handover.
var live = seed
for i in live.bones.indices {
    live.bones[i].anim.y.keys = [Keyframe(time:0,value:0,easing:.linear),
                                 Keyframe(time:0.5,value:-40,easing:.linear),
                                 Keyframe(time:1,value:0,easing:.linear)]
}
let earArt = VectorArt(shapes:[VectorShape(fillHex:"#90F044",commands:Shapes.circle(center:Vec2(62,107),r:7))])
live.layers.append(Layer(name:"Ear",kind:.vector,order:8,art:earArt,bounds:earArt.bounds,
                         boundBoneIDs:[first.id],bindingMode:.rigid))
let spec = PerspectiveTurnRequest(from:first.id,to:last.id,start:0,end:1,degrees:90,crossing:0.5,
                                  allowOcclusion:true,followMotion:true)
let draft = try PerspectiveTurnReview(project:live,request:spec)
let controller = AppModel()
controller.project = live
controller.project.name = "Stale"
do { try controller.commitPerspectiveTurn(draft,matching:spec); fatalError("replaced stale project") }
catch { check(!controller.paused && !controller.history.canUndo,"stale motion drawing refused") }
controller.project = live
let changedOptions = PerspectiveTurnRequest(from:first.id,to:last.id,start:0,end:1,degrees:90,crossing:0.5,
                                           allowOcclusion:true,followMotion:false)
do { try controller.commitPerspectiveTurn(draft,matching:changedOptions); fatalError("replaced stale options") }
catch { check(controller.project == live && !controller.history.canUndo,"changed motion settings refused") }
try controller.commitPerspectiveTurn(draft,matching:spec)
let result = controller.project
check(controller.revisions == 1 && result == draft.result && result.bone(draft.root)?.anim.y.value(at:0.5) == -40,
      "prepared review and exact midpoint lift committed once")
check(controller.history.undo(current:result,time:0)?.0 == live &&
      controller.history.redo(current:live,time:0)?.0 == result,"full motion review undo/redo")
try export(result,"Motion-Probe")
var partial = live
partial.layers[0].anim.scaleY.keys = [Keyframe(time:0,value:1),Keyframe(time:0.5,value:2),Keyframe(time:1,value:1)]
partial.layers[0].art!.shapes[0].strokeHex = "#FE5544"
partial.layers[0].art!.shapes[0].strokeWidth = 3
let invalid = partial
do {
    try partial.bakePerspectiveTurn(fromRoot:first.id,toRoot:last.id,start:0,end:1,allowOcclusion:true,followMotion:true)
    fatalError("unsafe dynamic stroke")
} catch { check(partial == invalid,"mid-span invalid geometry rolls back the entire bake") }

var fractional = seed
try fractional.setFrameRate(numerator:30000,denominator:1001)
fractional.layers[5].art = newArt
fractional.layers[5].bounds = newArt.bounds
fractional.layers[5].pivot = newArt.bounds.center
fractional.layers[5].anim.rotation.keys = [Keyframe(time:0,value:0,easing:.linear),Keyframe(time:1,value:270)]
let start24 = fractional.frameClock.seconds(3), end24 = fractional.frameClock.seconds(39)
let spin = try fractional.bakePerspectiveTurn(fromRoot:first.id,toRoot:last.id,start:start24,end:end24,followMotion:true)
let ticks = fractional.bone(spin)!.anim.x.keys.map(\.time)
let patch = fractional.layers.first { $0.name.contains("Surface 2") && $0.tags.contains("turn:surface") }!
check(ticks == (3...39).map(fractional.frameClock.seconds) && patch.pointAnimation?.topology == ["MCCCCCZ"] &&
      patch.pointAnimation?.keys.map(\.time) == ticks,"rotating mismatched cubic pair at exact 30000/1001 samples")
let parsed = try ProjectFile.decode(JSONEncoder().encode(fractional))
check(parsed == fractional,"rotating unmatched topology reopens with per-frame keys")

// Do not double-apply pinned points on the flattened intermediate palette.
var palette = seed
palette.layers[0].bindingMode = .smooth
let layerArt = palette.layers[0].art!
palette.layers[0].art?.shapes[0].pointRig = [Int](repeating:-1,count:layerArt.shapes[0].commands.count)
try palette.bakePerspectiveTurn(fromRoot:first.id,toRoot:last.id,start:0,end:1,followMotion:true)
check(palette.layers.filter { $0.tags.contains("turn:surface") }.allSatisfy { !$0.hasPointRig },
      "source point palette never leaks into projected branch")
