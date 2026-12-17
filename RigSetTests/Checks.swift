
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

    // The ordinary action above refused. Only an explicit hold can create
    // a copy from the effective cut without transferring the placement.
    try editor.applyRigEdit(.duplicateHeld(root:source.id,name:"Hold",groupName:"Turns"))
    let snap = editor.project, copy = snap.bones.last!, sleeve = snap.layers.last!
    let held = onBone ? copy.anim.rotation : sleeve.anim.opacity
    let originalSeed = onBone ? rotation.rotation.keys[0].id : opacity.opacity.keys[0].id
    check(held.keys.count == 1 && held.keys[0].time == 0.5 && held.keys[0].id != originalSeed)
    check(held.keys[0].value == (onBone ? 45 : 0.2) && held.value(at:1.9) == held.keys[0].value)
    check(editor.currentTime == 0.5 && editor.selected == copy.id && editor.paused && editor.revisions == 1)
    check(snap.rigSetList[0].activeRoot(at:0.49) == source.id && snap.rigSetList[0].activeRoot(at:0.5) == copy.id)
    check(snap.bone(source.id) == source && snap.layer(drawing.id) == drawing && snap.bone(otherRoot.id) == otherRoot)
    check(snap.actions == playback.actions && snap.actionInstances == playback.actionInstances)
    let pose = Pose(project:playback,time:0.5), heldPose = Pose(project:snap,time:0.5)
    check(heldPose.boneWorld[copy.id] == pose.boneWorld[source.id] && heldPose.boneWorld[source.id] == nil)
    check(heldPose.effectiveOpacity(sleeve) == pose.effectiveOpacity(drawing) && !heldPose.isVisible(drawing))
    check(try ProjectFile.decode(JSONEncoder().encode(snap)) == snap)
    let step = editor.history.undo(current:snap,time:editor.currentTime)
    check(step?.0 == playback && step?.1 == 0.49 && !editor.history.canUndo)
    let silent = AppModel()
    silent.project = playback; silent.currentTime = 0.45
    reject { try silent.applyRigEdit(.duplicateHeld(root:source.id,name:"Silent",groupName:"Turns")) }
    check(silent.project == playback && !silent.history.canUndo && !silent.paused && silent.selected == nil)
}

// Two mixed placements, an independent animated X, and a categorical
// Switch. At 24000/1001, 9/rate can be one ULP before the correct key.
for (numerator,denominator) in [(24,1),(24_000,1001),(30_000,1001),(120,1)] {
    var p = Project(name:"Switch hold")
    try p.setFrameRate(numerator:numerator,denominator:denominator)
    p.duration = 3
    let t = p.frameClock.seconds(9)
    var actor = Bone(name:"Actor",head:Vec2(92,75),length:42)
    actor.anim.rotation.setKey(time:0,value:10)
    actor.anim.x.setKey(time:0,value:5,easing:.linear)
    actor.anim.x.setKey(time:2,value:25)
    let sideRoot = Bone(name:"Side")
    let separate = Bone(name:"Other")
    p.bones = [actor,sideRoot,separate]
    var face = Layer(name:"face",kind:.switchLayer,order:10)
    let eyes = (0...1).map { slot in
        Layer(name:"eyes\(slot)",kind:.vector,parentID:face.id,order:slot,art:shape,
              bounds:shape.bounds,boundBoneIDs:[actor.id],bindingMode:.rigid)
    }
    face.childIDs = eyes.map(\.id)
    p.layers = [face]+eyes
    let angles = try p.addRigSet(name:"Views",roots:[actor.id,sideRoot.id])
    try p.switchRig(id:angles,rootID:sideRoot.id,at:2.25)
    let nextCut = p.rigSetList[0].switches[0]
    var rotate = BoneAnimation(), offset = BoneAnimation(), expression = LayerAnimation()
    rotate.rotation.setKey(time:0,value:45,easing:.linear)
    rotate.rotation.setKey(time:1,value:105)
    rotate.y.setKey(time:0,value:8)
    rotate.scaleX.setKey(time:0,value:1.5)
    rotate.scaleY.setKey(time:0,value:0.5)
    offset.rotation.setKey(time:0,value:-12.5)
    expression.x.setKey(time:0,value:6)
    expression.y.setKey(time:0,value:-2)
    expression.rotation.setKey(time:0,value:-16)
    expression.scaleX.setKey(time:0,value:0.5)
    expression.scaleY.setKey(time:0,value:1.5)
    expression.switchIndex.setKey(time:0,value:1)
    expression.switchIndex.setKey(time:0.5,value:0)
    expression.opacity.setKey(time:0,value:0.25)
    let main = ActionClip(name:"Turn",duration:1,bones:[actor.id:rotate,separate.id:rotate],layers:[face.id:expression])
    let correction = ActionClip(name:"Offset",duration:1,bones:[actor.id:offset],layers:[:])
    try p.storeAction(main); try p.storeAction(correction)
    let live = try p.linkAction(clipID:main.id,name:"Loop",start:t,duration:2,weight:0.5,repeats:2)
    try p.linkAction(clipID:correction.id,name:"Correction",start:t,duration:1,weight:0.25)
    let original = p
    let result = try p.duplicateHeldRigAngle(rootID:actor.id,name:"Held",groupName:"Views",at:t)
    let clone = p.bone(result.root)!, copiedFace = p.layers[3]
    check(result.time == t && result.boneKeys == 4 && result.layerKeys == 7)
    check(p.rigSetList[0].switches[0].time == t && p.rigSetList[0].switches[1] == nextCut)
    check(p.rigSetList[0].initialRootID == actor.id && p.rigSetList[0].rootIDs == [actor.id,sideRoot.id,result.root])
    check(clone.anim.rotation.keys.count == 1 && clone.anim.rotation.keys[0].value == 17.5)
    check(clone.anim.y.value(at:t) == 4 && clone.anim.scaleX.value(at:t) == 1.25 && clone.anim.scaleY.value(at:t) == 0.75)
    check(clone.anim.x.keys.count == 2 && clone.anim.x.keys.map(\.value) == [5,25])
    check(Set(clone.anim.x.keys.map(\.id)).isDisjoint(with:actor.anim.x.keys.map(\.id)))
    check(copiedFace.anim.switchIndex.isDiscrete && copiedFace.anim.switchIndex.keys[0].time == t)
    check(copiedFace.anim.switchIndex.defaultValue == 1 && copiedFace.anim.opacity.keys[0].value == 0.625)
    check(copiedFace.anim.rotation.value(at:t) == -8 && copiedFace.anim.x.value(at:t) == 3 && copiedFace.anim.y.value(at:t) == -1)
    check(copiedFace.anim.scaleX.value(at:t) == 0.75 && copiedFace.anim.scaleY.value(at:t) == 1.25)
    check(p.actions == original.actions && p.actionInstances == original.actionInstances)
    let onset = Pose(project:p,time:t), later = Pose(project:p,time:t+0.75)
    check(onset.activeChild[copiedFace.id] == p.layers[5].id && onset.isVisible(p.layers[5]))
    check(!onset.isVisible(p.layers[4]) && !onset.isVisible(eyes[1]) && later.isVisible(p.layers[5]))
    check(later.boneWorld[separate.id] == Pose(project:original,time:t+0.75).boneWorld[separate.id])
    check(later.boneWorld[result.root] != onset.boneWorld[result.root], "unowned channels still animate")
    check(Pose(project:original,time:t+0.75).activeChild[face.id] == eyes[0].id)
    check(Pose(project:p,time:nextCut.time).boneWorld[result.root] == nil &&
          p.rigSetList[0].activeRoot(at:nextCut.time) == sideRoot.id)
    try p.setActionInstanceMuted(id:live,muted:true)
    check(Pose(project:p,time:t).boneWorld[result.root] == onset.boneWorld[result.root])
    check(try ProjectFile.decode(JSONEncoder().encode(p)) == p)
    for mode in 0..<5 {
        var unsafe = original
        switch mode {
        case 0:
            try unsafe.setActionInstanceMuted(id:live,muted:true)
            try unsafe.setActionInstanceMuted(id:original.actionInstanceList[1].id,muted:true)
        case 1: try unsafe.switchRig(id:angles,rootID:actor.id,at:t)
        case 2: try unsafe.switchRig(id:angles,rootID:sideRoot.id,at:0)
        case 3: unsafe.layers[0].switchChildInterpolation = true
        default: unsafe.bones[2].fkFollow = FKFollowSpec(source:actor.id,frames:1,mix:0.2)
        }
        let prior = unsafe
        reject { try unsafe.duplicateHeldRigAngle(rootID:actor.id,name:"No",groupName:"Views",at:t) }
        check(unsafe == prior, "no stale, inactive, shared, interpolated or occupied hold")
    }
}
do {
    // Identical order: a rename would move the visible actor behind a
    // different drawing even if the skeletal matrices remain unchanged.
    var p = Project()
    let arm = Bone(name:"Arm")
    p.bones = [arm]
    p.layers = [Layer(name:"A",kind:.vector,art:shape,bounds:shape.bounds,boundBoneIDs:[arm.id],bindingMode:.rigid),
                Layer(name:"M",kind:.vector,art:shape,bounds:shape.bounds)]
    var shift = BoneAnimation()
    shift.x.setKey(time:0,value:7)
    let clip = ActionClip(name:"Shift",duration:1,bones:[arm.id:shift],layers:[:])
    try p.storeAction(clip)
    try p.linkAction(clipID:clip.id,name:"Slide",start:0,duration:1)
    let before = p
    do {
        try p.duplicateHeldRigAngle(rootID:arm.id,name:"Z",groupName:"Angles",at:0.5)
        fatalError("renaming a tied layer must not silently change painter order")
    } catch RigSetError.holdMismatch { check(p == before) }
    let safe = try p.duplicateHeldRigAngle(rootID:arm.id,name:"B",groupName:"Angles",at:0.5)
    check(p.bone(safe.root)?.anim.x.keys.first?.value == 7)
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
