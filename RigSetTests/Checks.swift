
var checks = 0
func check(_ condition: Bool, _ message: String = "", line: Int = #line) {
    if !condition { fatalError("RigSets line \(line): \(message)") }
    checks += 1
}
func reject(_ body: () throws -> Void, line: Int = #line) {
    do { try body(); fatalError("Unexpected success near \(line)") }
    catch { checks += 1 }
}
let vm = AppModel()
let trunk = Bone(name: "base", head: Vec2(110, 110), length: 10)
var a = Bone(name: "front", parentID: trunk.id, head: Vec2(0, 20), length: 60)
var b = Bone(name: "side", parentID: trunk.id, head: Vec2(0, -20), length: 60)
let ta = Bone(name: "front target", head: Vec2(190, 165), isIKTarget: true)
let tb = Bone(name: "side target", head: Vec2(135, 35), isIKTarget: true)
let fingerA = Bone(name: "front wrist", parentID: a.id, head: Vec2(60, 0), length: 45, ikTargetID: ta.id)
let fingerB = Bone(name: "side wrist", parentID: b.id, head: Vec2(60, 0), length: 45, ikTargetID: tb.id)
a.anim.rotation.setKey(time: 0, value: 45, easing: .bezier, cp1: Vec2(0.2, 0.3), cp2: Vec2(0.8, 0.7))
b.anim.rotation.setKey(time: 0, value: 45)
let shape = VectorArt(shapes: [VectorShape(fillHex: "#11AA22", commands: Shapes.circle(center: Vec2(100, 100), r: 20))])
var front = Layer(name: "shirt", kind: .vector, order: 1, art: shape, bounds: shape.bounds,
                  boundBoneIDs: [trunk.id, a.id])
front.weightOverrides = [3: [trunk.id: 0.25, a.id: 0.75]]
var side = Layer(name: "side group", kind: .group, order: 2, boundBoneIDs: [b.id])
let sideArt = Layer(name: "side art", kind: .vector, parentID: side.id, art: shape, bounds: shape.bounds)
side.childIDs = [sideArt.id]
let common = Layer(name: "signal", kind: .vector, order: 3, art: shape, bounds: shape.bounds)
var sw = Layer(name: "pose", kind: .switchLayer, order: 5)
var palm = Layer(name: "palm", kind: .vector, parentID: sw.id, art: shape, bounds: shape.bounds,
                 boundBoneIDs: [fingerA.id], bindingMode: .rigid)
let fist = Layer(name: "fist", kind: .vector, parentID: sw.id, art: shape, bounds: shape.bounds,
                 boundBoneIDs: [fingerA.id], bindingMode: .rigid)
sw.childIDs = [palm.id, fist.id]
sw.anim.switchIndex.setKey(time: 0.1, value: 1)
palm.maskLayerID = front.id
let drivers = [
    SmartBone(name: "signal A", boneID: a.id, targets: [
        SmartBoneTarget(kind: .layerX, targetID: common.id, from: 0, to: 12),
        SmartBoneTarget(kind: .layerY, targetID: front.id, from: 0, to: 18)]),
    SmartBone(name: "signal B", boneID: b.id, targets: [
        SmartBoneTarget(kind: .layerX, targetID: common.id, from: 0, to: 55)]),
    SmartBone(name: "global", boneID: trunk.id, targets: [
        SmartBoneTarget(kind: .layerScale, targetID: sw.id, from: 1, to: 2)])
]
var base = Project(name: "Alternate artwork")
base.fps = 24; base.duration = 2
base.layers = [common, sideArt, front, side, sw, palm, fist]
base.bones = [fingerA, b, trunk, fingerB, a, ta, tb]
base.smartBones = drivers
vm.project = base
let oldJSON = try JSONEncoder().encode(base)
check(!String(decoding: oldJSON, as: UTF8.self).contains("rigSets"))
check(try ProjectFile.decode(oldJSON) == base)
let old = Pose(project: base, time: 0)
check(old.isVisible(front) && old.isVisible(sideArt) && old.boneWorld.count == base.bones.count)

reject { try vm.applyRigEdit(.configure(id: nil, name: "bad", roots: [a.id, fingerA.id], initial: a.id)) }
reject { try vm.applyRigEdit(.configure(id: nil, name: "bad", roots: [a.id, ta.id], initial: a.id)) }
reject { try vm.applyRigEdit(.configure(id: nil, name: "bad", roots: [a.id, a.id], initial: a.id)) }
reject { try vm.applyRigEdit(.configure(id: nil, name: "bad", roots: [a.id, b.id], initial: trunk.id)) }
check(vm.revisions == 0 && vm.project == base && !vm.paused)
try vm.applyRigEdit(.configure(id: nil, name: "arm", roots: [b.id, a.id], initial: a.id))
let group = vm.project.rigSetList[0].id
check(vm.paused && vm.selected == a.id && vm.history.undoStack.count == 1)
vm.scrub(to: 0.498)
try vm.applyRigEdit(.set(group: group, root: b.id))
check(vm.currentTime == 0.5 && vm.selected == b.id)
let cut = vm.project.rigSetList[0].switches[0]
try vm.applyRigEdit(.set(group: group, root: a.id))
try vm.applyRigEdit(.set(group: group, root: b.id))
check(vm.project.rigSetList[0].switches == [cut], "overwrite with stable ID")
let pre = vm.project
try vm.applyRigEdit(.set(group: group, root: b.id))
check(vm.history.undoStack.count == 4 && vm.revisions == 4, "no duplicate history")
reject { try vm.applyRigEdit(.set(group: group, root: fingerA.id)) }
reject { try vm.applyRigEdit(.configure(id: nil, name: "other", roots: [fingerA.id, fingerB.id], initial: fingerA.id)) }
check(pre == vm.project && vm.history.undoStack.count == 4)
vm.scrub(to: 1.5)
try vm.applyRigEdit(.set(group: group, root: a.id))
reject { try vm.applyRigEdit(.move(group: group, cut: cut.id)) }
vm.scrub(to: 0.29)
try vm.applyRigEdit(.move(group: group, cut: cut.id))
check(vm.currentTime == 7.0 / 24)
check(vm.project.rigSetList[0].switches[0].id == cut.id)
check(vm.project.rigSetList[0].activeRoot(at: 7 * (1.0 / 24)) == b.id)
check(vm.project.rigSetList[0].activeRoot(at: 7.0 / 24 - 1e-8) == a.id)
try vm.applyRigEdit(.deleteCut(group: group, time: vm.currentTime))
check(vm.selected == a.id)
let undo = vm.history.undo(current: vm.project, time: vm.currentTime)!
vm.project = undo.0
check(vm.project.rigSetList[0].switches.count == 2)
let pp = vm.project
let html = HTMExport.encode(project: pp, audio: nil, options: .init(fps: 24))
let start = html.range(of: "<script type=\"application/json\" id=\"animuse-data\">")!.upperBound
let end = html[start...].range(of: "</script>")!.lowerBound
let data = try JSONSerialization.jsonObject(with: Data(html[start..<end].utf8)) as! [String: Any]
let exported = data["layers"] as! [[String: Any]]
for frame in 0...48 {
    let pose = Pose(project: pp, time: Double(frame)/24)
    let right = frame >= 7 && frame < 36
    let wrist = right ? fingerB : fingerA
    let target = right ? tb : ta
    let inactive = right ? a : b
    let offHandle = right ? ta : tb
    check(pose.boneWorld[inactive.id] == nil)
    check(pose.boneWorld[offHandle.id] == nil)
    check(pose.skinMatrix(forBone: inactive.id) == .identity)
    check(pose.isVisible(front) == !right && pose.isVisible(sideArt) == right)
    check(PSDLayerVisibility.isVisible(front, in: pose) == !right)
    check(PSDLayerVisibility.isVisible(sideArt, in: pose) == right)
    check(pose.boneTail(wrist).distance(to: target.head) < 1e-7, "only live chain reaches handle")
    check(pose.hitBone(at: old.boneHead(inactive), tolerance: 0.01)?.id != inactive.id)
    check(pose.layerTransform[common.id]!.tx == (right ? 55 : 12), "inactive smart controller cannot overwrite")
    for (i, l) in pp.renderOrder.enumerated() {
        let op = (exported[i]["o"] as? [Double])?[frame] ?? 1
        check(op == pose.effectiveOpacity(l), "SVG parity")
    }
}
var shared = pp
shared.bones[shared.boneIndex(fingerB.id)!].ikTargetID = ta.id
check(Pose(project: shared, time: 1).boneWorld[ta.id] != nil)
var malformed = pp
malformed.rigSets?[0].switches[0].time = 1.5
reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
malformed = pp
malformed.rigSets?[0].switches[0].rootID = UUID()
reject { try ProjectFile.validate(malformed) }
malformed = pp
malformed.rigSets?[0].switches[0].time = .nan
reject { try ProjectFile.validate(malformed) }
malformed = pp
malformed.bones[malformed.boneIndex(a.id)!].parentID = fingerA.id
reject { try ProjectFile.validate(malformed) }
reject { try vm.project.switchRig(id: group, rootID: b.id, at: -.infinity) }
reject { try vm.project.switchRig(id: group, rootID: b.id, at: 3) }
var dormant = pp
dormant.duration = 0.25
try ProjectFile.validate(dormant)
try dormant.removeRigSwitch(id: group, at: 1.5)
check(dormant.rigSetList[0].switches.count == 1)
dormant.removeBone(b.id)
check(dormant.rigSets == nil && dormant.bone(a.id) != nil)
try vm.applyRigEdit(.dissolve(group: group))
check(vm.project == base)
vm.currentTime = 0.75
try vm.applyRigEdit(.duplicate(root: a.id, name: "profile", groupName: "camera"))
let clone = vm.selected!
let first = vm.project
let alternate = first.bone(clone)!
let child = first.children(of: clone)[0]
check(alternate.parentID == trunk.id)
check(alternate.anim.rotation.keys[0].cp1 == a.anim.rotation.keys[0].cp1)
check(alternate.anim.rotation.keys[0].id != a.anim.rotation.keys[0].id)
check(child.ikTargetID != ta.id && first.bone(child.ikTargetID)?.isIKTarget == true)
let copied = first.layers.first(where: { $0.name == "profile · shirt" })!
let newPalm = first.layers.first(where: { $0.name == "profile · palm" })!
let selector = first.layer(newPalm.parentID)!
check(copied.weightOverrides?[3]?[clone] == 0.75 && copied.weightOverrides?[3]?[trunk.id] == 0.25)
check(newPalm.maskLayerID == copied.id)
check(selector.id != sw.id && selector.childIDs.count == 2 && selector.childIDs[0] == newPalm.id)
check(selector.anim.switchIndex.keys[0].id != sw.anim.switchIndex.keys[0].id)
check(first.smartBoneList.last?.boneID == clone && first.smartBoneList.last?.targets.last?.targetID == copied.id)
check(first.smartBoneList[2].targets.last?.targetID == selector.id)
let past = Pose(project: first, time: 0.2), future = Pose(project: first, time: 1)
check(past.isVisible(front) && !past.isVisible(copied))
check(future.isVisible(copied) && !future.isVisible(front) && future.boneWorld[ta.id] == nil)
check(future.layerTransform[copied.id]?.ty == 18)
check(future.isVisible(first.layer(selector.childIDs[1])!) && !future.isVisible(fist))
check(first.layers.filter { future.isVisible($0) }.count == first.layers.filter { past.isVisible($0) }.count)
vm.currentTime = 1.25
try vm.applyRigEdit(.duplicate(root: clone, name: "back", groupName: ""))
check(vm.project.rigSetList.count == 1 && vm.project.rigSetList[0].rootIDs.count == 3)
let three = vm.project
reject { try vm.applyRigEdit(.duplicate(root: clone, name: "back", groupName: "")) }
check(vm.project == three)
let url = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("rig.animuse-pack")
try ProjectPack.save(three, audioURL: nil, to: url)
let roundTrip = try ProjectPack.load(Data(contentsOf: url)).0
check(roundTrip == three && roundTrip.version == 1)
var pruned = three
pruned.removeBone(clone)
check(pruned.rigSetList[0].rootIDs.count == 2 && pruned.rigSetList[0].switches.count == 1)
try pruned.validateRigSets()
var linked = base
var link = LinkedScene(sourceID: "A", sourceName: "Source")
link.bones = [UUID(): fingerA.id]
linked.linkedScenes = [link]
reject { try linked.duplicateRigAngle(rootID: a.id, name: "new", groupName: "bad", at: 0) }
check(linked.bones == base.bones && linked.rigSets == nil)
var mixed = base
mixed.layers[mixed.layerIndex(front.id)!].boundBoneIDs.append(b.id)
reject { try mixed.duplicateRigAngle(rootID: a.id, name: "new", groupName: "bad", at: 0) }
check(mixed.bones == base.bones && mixed.rigSets == nil)
// At 24 fps, a request at 0.49 selects frame 12, not the last
// unposed frame. Test a bone and a drawing independently.
for onBone in [true,false] {
    var playback = Project(name:"Action-driven angle")
    playback.fps = 24; playback.duration = 2
    let source = Bone(name:"Actor",head:Vec2(80,80),length:40)
    let otherRoot = Bone(name:"Other",head:Vec2(140,80),length:40)
    let drawing = Layer(name:"Actor sleeve",kind:.vector,art:shape,bounds:shape.bounds,
                        boundBoneIDs:[source.id],bindingMode:.rigid)
    playback.bones = [source,otherRoot]; playback.layers = [drawing]
    var rotation = BoneAnimation()
    var opacity = LayerAnimation()
    rotation.rotation.setKey(time:0,value:45)
    opacity.opacity.setKey(time:0,value:0.2)
    let clip = ActionClip(name:"Cue",duration:1,bones:onBone ? [source.id:rotation] : [:],
                          layers:onBone ? [:] : [drawing.id:opacity])
    try playback.storeAction(clip)
    let placement = try playback.linkAction(clipID:clip.id,name:"Live",start:0.5,duration:1)
    try ProjectFile.validate(playback)
    let mixedPose = playback.evaluatingActions(at:0.5)
    check(onBone ? mixedPose.bones[0].anim.rotation.value(at:0.5) == 45 :
          mixedPose.layers[0].anim.opacity.value(at:0.5) == 0.2, "fixture must be Action-driven")
    let editor = AppModel()
    editor.project = playback; editor.currentTime = 0.49
    do {
        try editor.applyRigEdit(.duplicate(root:source.id,name:"Wrong",groupName:"Turns"))
        fatalError("Action-driven clone must not snap to its base pose")
    } catch RigSetError.activeAction {
        check(editor.project == playback && editor.history.undoStack.isEmpty && editor.revisions == 0 &&
              editor.selected == nil && editor.currentTime == 0.49 && !editor.paused)
    }
    var muted = playback, early = playback, unrelated = playback
    try muted.setActionInstanceMuted(id:placement,muted:true)
    try muted.duplicateRigAngle(rootID:source.id,name:"Muted",groupName:"Turns",at:0.5)
    try early.duplicateRigAngle(rootID:source.id,name:"Early",groupName:"Turns",at:0.45)
    try unrelated.duplicateRigAngle(rootID:otherRoot.id,name:"Other copy",groupName:"Turns",at:0.5)
    check(muted.rigSetList.count == 1 && early.rigSetList.count == 1 && unrelated.rigSetList.count == 1,
          "unmixed copies remain editable")
}
var physics = Project()
physics.fps = 24; physics.duration = 1
var hair = Bone(name: "hair", head: Vec2(100, 50), restAngle: 45, dynamics: BoneDynamics(wind: 2))
hair.anim.rotation.setKey(time: 0.25, value: 23, easing: .easeInBack)
let other = Bone(name: "hair alt")
physics.bones = [other, hair]
let h = try physics.addRigSet(name: "bangs", roots: [other.id, hair.id])
check(PhysicsBaker.bake(project: &physics, fps: 24) == 0)
check(physics.bone(hair.id) == hair)
try physics.switchRig(id: h, rootID: hair.id, at: 0.5)
check(PhysicsBaker.bake(project: &physics, fps: 24) == 1)
let baked = physics.bone(hair.id)!.anim.rotation.keys
check(baked.first == hair.anim.rotation.keys[0])
check(baked[1].time == 0.5 && abs(baked[1].value - 23) < 1e-8)
print("PASS RigSets: \(checks) checks · editor, IK/Smart, clone, physics, history, PSD/HTML and pack")
