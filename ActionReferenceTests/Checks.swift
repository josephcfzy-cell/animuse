
var checks = 0
func check(_ condition: Bool, _ context: String = "", line: Int = #line) {
    if !condition { fatalError("ActionReferenceTests \(line): \(context)") }
    checks += 1
}
func near(_ x: Double, _ y: Double, line: Int = #line) {
    check(abs(x - y) < 0.000001, "expected \(y), got \(x)", line: line)
}
func reject(_ body: () throws -> Void, line: Int = #line) {
    do { try body(); fatalError("Unexpected success near \(line)") }
    catch { checks += 1 }
}

let vm = AppModel()
var actor = Bone(name: "腕", head: Vec2(100, 200), length: 80)
actor.anim.rotation.setKey(time: 0, value: 0, easing: .linear)
actor.anim.rotation.setKey(time: 1, value: 40, easing: .linear)
actor.anim.x.setKey(time: 0, value: 4)
actor.anim.x.setKey(time: 1, value: 13)
let art = VectorArt(shapes: [VectorShape(fillHex: "#99BBAA", commands: Shapes.circle(center: Vec2(100, 220), r: 30))])
var arm = Layer(name: "袖", kind: .vector, order: 1, art: art, bounds: art.bounds, boundBoneIDs: [actor.id], bindingMode: .rigid)
arm.anim.x.setKey(time: 0, value: 2, easing: .linear)
arm.anim.x.setKey(time: 1, value: 10, easing: .linear)
arm.anim.opacity.setKey(time: 0, value: 0.2, easing: .linear)
arm.anim.opacity.setKey(time: 1, value: 0.8, easing: .linear)
var sw = Layer(name: "表情", kind: .switchLayer, order: 2)
let closed = Layer(name: "闭眼", kind: .vector, parentID: sw.id, art: art, bounds: art.bounds)
let open = Layer(name: "睁眼", kind: .vector, parentID: sw.id, art: art, bounds: art.bounds)
sw.childIDs = [closed.id, open.id]
sw.anim.switchIndex.keys = [Keyframe(time: 0, value: 1), Keyframe(time: 0.5, value: 0)]
let indicator = Layer(name: "挂件", kind: .vector, order: 3, art: art, bounds: art.bounds)
let sb = SmartBone(name: "随腕摆", boneID: actor.id, inputMin: -40, inputMax: 40, targets: [
    SmartBoneTarget(kind: .layerY, targetID: indicator.id, from: 0, to: 20)])
var base = Project(name: "引用试验")
base.bones = [actor]; base.layers = [arm, sw, closed, open, indicator]; base.smartBones = [sb]
base.duration = 6; base.fps = 24
let old = try JSONEncoder().encode(base)
check(!String(decoding: old, as: UTF8.self).contains("actionInstances"))
check(try ProjectFile.decode(old) == base)
check(base.evaluatingActions(at: 0.2) == base)
vm.project = base
let capture = ActionPlacementEdit.capture(name: "招手", from: 0, to: 1)
try vm.applyActionPlacement(capture)
let source = vm.project.actionList[0]
check(source.duration == 1 && source.editableRows(in: vm.project).count == 5)
let place = ActionPlacementEdit.place(clip: source.id, name: "第一拍", start: 2, duration: 2, weight: 1, repeats: 2)
try vm.applyActionPlacement(place)
check(vm.paused && vm.currentTime == 2 && vm.history.undoStack.count == 2)
let ref = vm.project.actionInstanceList[0]
let first = vm.project
check(first.layers == base.layers && first.bones == base.bones)
check(first.evaluatingActions(at: 1.99) == first && first.evaluatingActions(at: 4.001) == first)
for f in 0...144 {
    let t = Double(f) / 24
    let pose = Pose(project: first, time: t)
    let active = f >= 48 && f <= 96
    let local = active ? (f == 96 ? 1 : Double((f - 48) % 24)/24) : min(t, 1)
    near(pose.boneWorldAngle(actor) * Angle.rad2deg, 40 * local)
    near(pose.layerTransform[arm.id]!.tx, 2 + 8 * local)
    near(pose.effectiveOpacity(arm), 0.2 + 0.6 * local)
    near(pose.layerTransform[indicator.id]!.ty, 20 * local)
    let showOpen = active ? local < 0.5 : sw.anim.switchIndex.value(at: t) == 1
    check(pose.isVisible(open) == showOpen)
    check(PSDLayerVisibility.isVisible(closed, in: pose) != showOpen)
    check(pose.project == first, "Synthetic sample escaped into authored project")
}
let state = vm.history.undoStack.count
reject { try vm.applyActionPlacement(place) }
reject { try vm.applyActionPlacement(.update(id: ref.id, name: "第一拍", start: .nan, duration: 2, weight: 1, repeats: 2)) }
reject { try vm.applyActionPlacement(.update(id: ref.id, name: "第一拍", start: 2, duration: -1, weight: 1, repeats: 2)) }
reject { try vm.applyActionPlacement(.update(id: ref.id, name: "第一拍", start: 2, duration: 2, weight: .infinity, repeats: 2)) }
reject { try vm.applyActionPlacement(.update(id: ref.id, name: "第一拍", start: 2, duration: 2, weight: 1, repeats: 65)) }
reject { try vm.applyActionPlacement(.deleteSource(source.id)) }
reject { try vm.applyActionPlacement(.move(id: ref.id, offset: 1)) }
reject { try vm.applyActionPlacement(.refresh(id: source.id, from: 4, to: 5)) }
reject { try vm.applyActionPlacement(.place(clip: UUID(), name: "丢失", start: 0, duration: 2, weight: 1, repeats: 1)) }
check(vm.history.undoStack.count == state && vm.project == first)
vm.deleteAction(named: source.name)
check(vm.project == first && vm.toast.contains("引用"))
// A copy, two linked placements and an edit on the actual source-key command.
vm.currentTime = 5
vm.applyAction(named: source.name)
let copied = vm.project.bone(actor.id)!.anim.rotation.keys
check(copied.count == 4 && copied.last!.time == 6 && copied.last!.value == 40)
try vm.applyActionPlacement(.place(clip: source.id, name: "第二拍", start: 4.1, duration: 0.8, weight: 1, repeats: 1))
var changed = source.bones[actor.id]!.rotation.keys[1]
changed.value = 70
let row = TimelineChannel.bone(actor.id, .rotation)
try vm.applyActionPlacement(.sourceKey(clip: source.id, row: row, key: changed))
near(Pose(project: vm.project, time: 2.5).boneWorldAngle(actor) * Angle.rad2deg, 35)
near(Pose(project: vm.project, time: 4.5).boneWorldAngle(actor) * Angle.rad2deg, 35)
near(Pose(project: vm.project, time: 5.5).boneWorldAngle(actor) * Angle.rad2deg, 20)
check(vm.project.bone(actor.id)!.anim.rotation.keys == copied)
let editState = vm.project
let previous = vm.history.undo(current: editState, time: vm.currentTime)!
near(Pose(project: previous.0, time: 2.5).boneWorldAngle(actor) * Angle.rad2deg, 20)
let redo = vm.history.redo(current: previous.0, time: previous.1)!
check(redo.0 == editState)
changed.time = 0
reject { try vm.applyActionPlacement(.sourceKey(clip: source.id, row: row, key: changed)) }
var opacity = source.layers[arm.id]!.opacity.keys[0]
opacity.value = 2
reject { try vm.applyActionPlacement(.sourceKey(clip: source.id, row: .layer(arm.id, .opacity), key: opacity)) }
var invalidSwitch = source.layers[sw.id]!.switchIndex.keys[0]
invalidSwitch.value = 0.75
reject { try vm.applyActionPlacement(.sourceKey(clip: source.id, row: .switchLayer(sw.id), key: invalidSwitch)) }
check(vm.project == editState)
// Verify update, blend, mute, explicit priority, half-weight categorical cut and loop boundaries.
vm.project = first
try vm.applyActionPlacement(.update(id: ref.id, name: "弱", start: 2, duration: 2, weight: 0.25, repeats: 1))
let lighter = vm.project
near(Pose(project: lighter, time: 2).boneWorldAngle(actor) * Angle.rad2deg, 30)
near(Pose(project: lighter, time: 3).boneWorldAngle(actor) * Angle.rad2deg, 35)
check(Pose(project: lighter, time: 2).isVisible(closed))
try vm.applyActionPlacement(.mute(ref.id))
check(vm.project.evaluatingActions(at: 3) == vm.project)
try vm.applyActionPlacement(.mute(ref.id))
try vm.applyActionPlacement(.place(clip: source.id, name: "叠加", start: 2, duration: 2, weight: 0.5, repeats: 2))
near(Pose(project: vm.project, time: 3).boneWorldAngle(actor) * Angle.rad2deg, 17.5)
check(Pose(project: vm.project, time: 3).isVisible(open))
let top = vm.project.actionInstanceList.last!
try vm.applyActionPlacement(.move(id: top.id, offset: -1))
near(Pose(project: vm.project, time: 3).boneWorldAngle(actor) * Angle.rad2deg, 20)
try vm.applyActionPlacement(.remove(top.id))
check(vm.project == lighter)
try vm.applyActionPlacement(.remove(ref.id))
check(vm.project.actionInstances == nil)
try vm.applyActionPlacement(.deleteSource(source.id))
check(vm.project.actions == nil)
vm.project = first
vm.project.bones[0].anim.rotation.keys[1].value = 24
try vm.applyActionPlacement(.refresh(id: source.id, from: 0, to: 1))
near(Pose(project: vm.project, time: 2.5).boneWorldAngle(actor) * Angle.rad2deg, 12)
check(vm.project.actionList.first?.id == source.id)
vm.saveAction(named: source.name)
check(vm.project.actionList.count == 1 && vm.project.actionList[0].id == source.id)
check(vm.project.actionList.first?.duration == 6)
near(Pose(project: vm.project, time: 2.5).boneWorldAngle(actor) * Angle.rad2deg, 24)
var bad = first
bad.actionInstances?[0].clipID = UUID()
reject { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
bad = first
bad.actionInstances?[0].weight = 1.25
reject { try ProjectFile.validate(bad) }
bad = first
bad.actionInstances?.append(ref)
reject { try ProjectFile.validate(bad) }
bad = first
bad.actionInstances?[0].repeats = 0
reject { try ProjectFile.validate(bad) }
var dormant = first
dormant.duration = 1
try ProjectFile.validate(dormant)
check(dormant.actionInstanceList.first == ref)
let file = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("motion.animuse-pack")
try ProjectPack.save(editState, audioURL: nil, to: file)
let restored = try ProjectPack.load(Data(contentsOf: file)).0
check(restored == editState && restored.version == 1)
let html = HTMExport.encode(project: restored, audio: nil, options: .init(fps: 24))
let start = html.range(of: "<script type=\"application/json\" id=\"animuse-data\">")!.upperBound
let end = html[start...].range(of: "</script>")!.lowerBound
let json = try JSONSerialization.jsonObject(with: Data(html[start..<end].utf8)) as! [String: Any]
let layers = json["layers"] as! [[String: Any]]
let matrices = (json["bones"] as! [String: Any])["f"] as! [Double]
for frame in 0...144 {
    let pose = Pose(project: restored, time: Double(frame)/24)
    let m = pose.skinMatrix(forBone: actor.id).array
    for i in 0..<6 { near(matrices[frame * 6 + i], m[i]) }
    for (i, layer) in restored.renderOrder.enumerated() {
        let o = (layers[i]["o"] as? [Double])?[frame] ?? 1
        check(abs(o - pose.effectiveOpacity(layer)) < 0.00051, "HTML opacity")
        if let values = layers[i]["m"] as? [Double] {
            let matrix = pose.layerTransform[layer.id]!.array
            for j in 0..<6 { near(values[6 * frame + j], matrix[j]) }
        }
    }
}
// Host: preserve source playback with fresh local targets, selective import,
// refresh a changed source, promote on unlink and keep host override priority.
var host = Project()
host.duration = 6
let linked = try LinkedScenes.attach(source: first, sourceID: "source", hostID: "host", to: &host)
let map = host.linkedSceneList[0]
let instanceBone = host.bone(map.bones[actor.id])!
check(host.actionList.isEmpty && map.actionPlayback?.instances.count == 1)
near(Pose(project: host, time: 2.5).boneWorldAngle(instanceBone) * Angle.rad2deg, 20)
try LinkedScenes.refresh(linked, source: editState, hostID: "host", in: &host)
near(Pose(project: host, time: 2.5).boneWorldAngle(instanceBone) * Angle.rad2deg, 35)
let hostData = try JSONEncoder().encode(host)
check(try ProjectFile.decode(hostData) == host)
check(LinkedScenes.unlink(linked, in: &host))
check(host.linkedSceneList.isEmpty && host.actionList.count == 1 && host.actionInstanceList.count == 2)
near(Pose(project: host, time: 2.5).boneWorldAngle(instanceBone) * Angle.rad2deg, 35)
var subset = Project()
_ = try LinkedScenes.attach(source: first, sourceID: "source", sourceLayerID: sw.id, hostID: "host", to: &subset)
let scoped = subset.linkedSceneList[0]
let localClip = scoped.actionPlayback!.clips.first!
check(localClip.bones.isEmpty && localClip.layers.count == 1)
check(localClip.layers[scoped.layers[sw.id]!] != nil)
check(Pose(project: subset, time: 2).isVisible(subset.layer(scoped.layers[open.id])!))
// Indexing a pure placement with no authored tracks still identifies endpoints.
var pure = first
pure.bones[0].anim = BoneAnimation()
for i in pure.layers.indices { pure.layers[i].anim = LayerAnimation() }
let motion = AnimatedLayerIndex(pure)
check(motion.authored.contains(arm.id) && motion.authored.contains(sw.id) && motion.authored.contains(indicator.id))
pure.actionInstances?[0].muted = true
check(AnimatedLayerIndex(pure).authored.isEmpty)
print("PASS ActionReference: \(checks) checks · source edits + copy isolation, repeats/mix/mute, Pose/PSD/HTML, pack, mapped refresh/unlink")
