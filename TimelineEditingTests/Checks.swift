
var checks = 0
func expect(_ ok: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !ok() { fatalError("Timeline \(line): " + message) }
}
func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.000_001 }

func baseTrack(_ easing: Easing) -> Track {
    var track = Track()
    let bezier = easing == .bezier
    track.setKey(time: 0, value: 23, easing: easing, cp1: bezier ? Vec2(0.24, -0.35) : nil,
                 cp2: bezier ? Vec2(0.71, 1.4) : nil)
    track.setKey(time: 1, value: 198, easing: .linear)
    return track
}

// Cutting a non-linear move is not equivalent to applying the same ease twice.
// Compare the full sampled motion with four non-chronological insertions.
for easing in Easing.allCases {
    var p = Project(name: "测试片场")
    var b = Bone(name: "腕")
    let source = baseTrack(easing)
    b.anim.rotation = source
    p.bones = [b]
    for t in [0.412, 0.173, 0.772, 0.518] {
        let result = TimelineEditing.freeze(.bone(b.id), at: t, in: &p)
        expect(result.inserted == 5, "\(easing) insert at \(t)")
        expect(result.selection.count == 5, "pose selection")
        let unchanged = p
        let repeatResult = TimelineEditing.freeze(.allBones, at: t, in: &p)
        expect(repeatResult.inserted == 0 && repeatResult.selection == result.selection && unchanged == p, "idempotent")
    }
    let copied = try ProjectFile.decode(JSONEncoder().encode(p))
    expect(copied == p, "serialized pose keys")
    let clip = ActionLibrary.save(p, name: "弧线", from: 0, to: 1)
    var pasted = Project()
    pasted.bones = [Bone(id: b.id, name: b.name)]
    ActionLibrary.apply(clip, to: &pasted, at: 1)
    for i in 0...240 {
        let t = Double(i) / 240.0
        let expected = source.value(at: t)
        expect(near(expected, copied.bones[0].anim.rotation.value(at: t)), "\(easing) changed trajectory at \(t)")
        expect(near(expected, pasted.bones[0].anim.rotation.value(at: t + 1)), "\(easing) lost on reuse at \(t)")
    }
    var cleaned = p.bones[0].anim.rotation
    for k in Array(cleaned.keys.dropFirst().dropLast()).reversed() { cleaned.remove(id: k.id) }
    expect(cleaned == source, "removing an untouched split should restore prior handles")
}

let vm = AppModel()
vm.project.duration = 3
vm.project.fps = 60
vm.currentTime = 0.25
let center = Pose(project: vm.project, time: vm.currentTime).camera
vm.freezeTimeline(.camera)
let cameraRows = TimelineEditing.channels(in: vm.project, filter: .camera)
expect(cameraRows == [.camera(.x), .camera(.y), .camera(.zoom)], "expose all camera channels")
expect(vm.selectedKeys.count == 3 && vm.paused && vm.revisions == 1, "entry applies one grouped edit")
expect(vm.history.undoStack.count == 1, "camera undo grouping")
expect(Pose(project: vm.project, time: 1).camera == center, "unkeyed camera remains centered")
var oneAxis = vm.project
oneAxis.camera.x.clear()
expect(Pose(project: oneAxis, time: 1).camera == center, "removing only X should preserve the neutral camera")
vm.freezeTimeline(.camera)
expect(vm.history.undoStack.count == 1 && vm.revisions == 1, "no-op freeze not an undo entry")
vm.currentTime += 1.0 / 60
vm.freezeTimeline(.camera)
expect(vm.project.camera.x.keys.count == 2 && vm.history.undoStack.count == 2, "adjacent 60 Hz keys not merged")
let cameraBeforeMove = vm.project
vm.moveTimelineKeys(by: -1.0 / 60)
expect(vm.project == cameraBeforeMove && vm.history.undoStack.count == 2, "no overwrite, no history on rejected move")
vm.moveTimelineKeys(by: 1.0 / 60)
expect(vm.selectedKeys.count == 3 && vm.history.undoStack.count == 3, "selection survives camera key change")
expect(near(vm.currentTime, 0.25 + 2.0 / 60), "playhead follows moved selection")
let cameraMoved = vm.project
let redoTime = vm.currentTime
let undone = vm.history.undo(current: cameraMoved, time: redoTime)!
expect(undone.0 == cameraBeforeMove, "undo restored both axes and zoom")
let redone = vm.history.redo(current: undone.0, time: undone.1)!
expect(redone.0 == cameraMoved, "redo restored all moved keys")
vm.jumpTimeline(rows: cameraRows, forward: false)
expect(near(vm.currentTime, 0.25) && vm.selectedKeys.isEmpty, "jump previous")
vm.selectTimelineColumn(rows: cameraRows)
expect(vm.selectedKeys.count == 3, "camera column selection")
let atFirst = vm.selectedKeys
vm.jumpTimeline(rows: cameraRows, forward: true)
vm.selectTimelineColumn(rows: cameraRows)
expect(near(vm.currentTime, redoTime), "jump forward")
vm.selectedKeys.formUnion(atFirst)
vm.moveTimelineKeys(by: 2.0 / 60)
expect(vm.selectedKeys.count == 6 && vm.project.camera.x.keys.count == 2, "moving onto a vacated key keeps both")
let movedGroup = vm.project
vm.moveTimelineKeys(by: -3)
expect(vm.project == movedGroup, "never collapse against start")
vm.moveTimelineKeys(by: 3)
expect(vm.project == movedGroup, "never collapse against end")
let selectedX = vm.selectedKeys.first(where: { $0.row == .camera(.x) })!
let sourceX = selectedX.row.track(in: vm.project)!.keys.first(where: { $0.id == selectedX.keyID })!
let view = TimelineGraphDraft(ref: selectedX, original: sourceX, track: vm.project.camera.x, title: "相机", fps: vm.project.fps)
expect(view.parse("  307,25 ") == 307.25 && view.parse("inf") == nil && view.parse("NaN") == nil, "numeric editor")
expect(view.points(value: 321).count == 121 && view.track.keys.count == 2, "bounded graph sample")
expect(!vm.commitTimelineValue(.infinity, ref: selectedX, original: sourceX), "nonfinite values rejected")
expect(vm.commitTimelineValue(321, ref: selectedX, original: sourceX), "camera value commit")
expect(!vm.commitTimelineValue(9, ref: selectedX, original: sourceX), "stale draft rejected")
expect(near(Pose(project: vm.project, time: sourceX.time).camera.center.x, 321), "camera changed in real pose")
expect(vm.project.camera.y == movedGroup.camera.y, "graph changes only one channel")
let n = vm.history.undoStack.count
vm.setTimelineEasing(.easeOut)
expect(vm.history.undoStack.count == n + 1 && vm.selectedKeys.count == 6, "single undo step for easing")
vm.deleteTimelineKeys()
expect(vm.history.undoStack.count == n + 2 && vm.selectedKeys.isEmpty && vm.project.camera.isEmpty, "single undo step for delete")

var rig = Project(name: "受控通道")
var driver = Bone(name: "源")
driver.anim.rotation.setKey(time: 0, value: 42)
driver.anim.x.modifier = .noise(amplitude: 3, seed: 10)
driver.anim.x.setKey(time: 0, value: 0)
driver.anim.x.setKey(time: 1, value: 10)
let head = Bone(name: "头")
let target = Bone(name: "手柄", head: Vec2(40, 90), isIKTarget: true)
let arm = Bone(name: "上臂")
let forearm = Bone(name: "前臂", parentID: arm.id, head: Vec2(60, 0), ikTargetID: target.id)
rig.bones = [driver, head, target, arm, forearm]
let face = Layer(name: "脸", kind: .vector)
var faceSwitch = Layer(name: "表情", kind: .switchLayer)
faceSwitch.anim.switchIndex.setKey(time: 0.5, value: 1, easing: .linear)
rig.layers = [face, faceSwitch]
rig.smartBones = [SmartBone(name: "跟随", boneID: driver.id, targets: [
    SmartBoneTarget(kind: .boneRotation, targetID: head.id, from: 0, to: 30),
    SmartBoneTarget(kind: .layerX, targetID: face.id, from: 0, to: 20),
    SmartBoneTarget(kind: .layerScale, targetID: face.id, from: 1, to: 1.25)
])]
let before = rig
let poseSnapshot = TimelineEditing.freeze(.allBones, at: 0.5, in: &rig)
expect(poseSnapshot.inserted == 21 && poseSnapshot.skipped == 4, "skip modifier, smart rotation, two live IK joints")
let layerSnapshot = TimelineEditing.freeze(.layer(face.id), at: 0.5, in: &rig)
expect(layerSnapshot.inserted == 3 && layerSnapshot.skipped == 3, "skip driven layer X and both scales")
expect(rig.bones[1].anim.rotation.isEmpty && rig.bones[3].anim.rotation.isEmpty && rig.bones[4].anim.rotation.isEmpty, "no override")
expect(rig.bones[0].anim.x == before.bones[0].anim.x, "do not bake modifiers")
for i in 0...24 {
    let t = Double(i) / 24
    let a = Pose(project: before, time: t), b = Pose(project: rig, time: t)
    expect(a.boneWorld == b.boneWorld && a.layerTransform == b.layerTransform && a.layerOpacity == b.layerOpacity, "live posed rig unchanged")
}
let captured = rig
expect(TimelineEditing.freeze(.bone(UUID()), at: 0.1, in: &rig).inserted == 0, "no accidental global scope")
for t in [Double.nan, Double.infinity, -0.5, 200] {
    expect(TimelineEditing.freeze(.allBones, at: t, in: &rig).inserted == 0 && rig == captured, "invalid time ignored")
}
let focused = TimelineEditing.channels(in: rig, filter: .focused, layerID: face.id)
expect(focused.count == 3 && !focused.contains(.switchLayer(faceSwitch.id)), "focused filter")
let layerRows = TimelineEditing.channels(in: rig, filter: .layers)
expect(layerRows.count == 4 && layerRows.contains(.switchLayer(faceSwitch.id)), "discrete channel filter")
vm.project = rig
vm.currentTime = 0.5
vm.selectTimelineColumn(rows: layerRows)
vm.setTimelineEasing(.easeInBack)
expect(vm.project.layers[1].anim.switchIndex.keys[0].easing == .linear && vm.selectedKeys.count == 4, "discrete keys untouched by easing")
expect(vm.project.layers[0].anim.opacity.keys[0].easing == .easeInBack, "continuous keys edited")
let savedID = driver.anim.rotation.keys[0].id
let copiedBone = Bone(name: "副本", anim: driver.anim)
vm.project.bones.append(copiedBone)
let selectedOriginal = TimelineKey(row: .bone(driver.id, .rotation), keyID: savedID)
let copiedRef = TimelineKey(row: .bone(copiedBone.id, .rotation), keyID: savedID)
vm.selectedKeys = [selectedOriginal, copiedRef]
vm.mutate { $0.bones.removeFirst() }
expect(vm.selectedKeys == [copiedRef], "same key UUID on another channel does not keep a stale selection")

// A collision on one track must not commit any other track.
var mixed = Project()
mixed.camera.x.keys = [Keyframe(time: 0, value: 10), Keyframe(time: 0.7, value: 30)]
mixed.camera.y.keys = [Keyframe(time: 0, value: 20)]
let mixedSelection = TimelineEditing.column(in: mixed, rows: cameraRows, at: 0)
let mixedOriginal = mixed
expect(TimelineEditing.move(mixedSelection, by: 0.7, in: &mixed) == .collision && mixed == mixedOriginal, "atomic collision")
expect(TimelineEditing.move(mixedSelection, by: .nan, in: &mixed) == .unchanged && mixed == mixedOriginal, "invalid delta ignored")
mixed.camera.zoom.keys = [Keyframe(time: 0.7001, value: 1.2), Keyframe(time: 0.7002, value: 1.25)]
expect(TimelineEditing.adjacentTime(in: mixed, rows: cameraRows, at: 0.7, forward: true) == 0.7001, "preserve subframe timing")
expect(TimelineEditing.adjacentTime(in: mixed, rows: cameraRows, at: 0.7001, forward: true) == 0.7002, "skip exact timestamp")

let merged = TimelineEditing.mergedColumns(in:mixed,rows:cameraRows)
expect(merged.map(\.time) == [0,0.7,0.7001,0.7002] && merged[0].keys == mixedSelection,"merge columns without subframe collapse")
let filtered = TimelineEditing.mergedColumns(in:mixed,rows:[.camera(.x),.camera(.x)])
expect(filtered.count == 2 && filtered[0].keys.count == 1,"group only filtered rows")
var mergedEdit = mixed
expect(TimelineEditing.move(merged[0].keys,by:0.25,in:&mergedEdit) == .moved &&
       mergedEdit.camera.x.keys[0].time == 0.25 && mergedEdit.camera.y.keys[0].time == 0.25 &&
       mergedEdit.camera.zoom == mixed.camera.zoom,"move a whole visible column together")
var denseKeys = Track(keys: [Keyframe(time: 0.104, value: 0), Keyframe(time: 0.105, value: 1)])
denseKeys.setKey(time: 0.105, value: 2)
expect(denseKeys.keys.map(\.value) == [0, 2], "editing an exact key never steals a nearby key")
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".animuse-pack")
defer { try? FileManager.default.removeItem(at: temp) }
try ProjectPack.save(rig, audioURL: nil, to: temp)
let reopened = try ProjectPack.load(Data(contentsOf: temp)).0
expect(reopened == rig, "pack round trip")
print("PASS Timeline: \(checks) assertions across editor commands, \(Easing.allCases.count) easing families, live rigs, grouped undo, graph and pack.")

// Optional: old or new production pack. Compare the actual evaluated rig and
// camera on every source frame, not just the three inserted timestamps.
if let path = CommandLine.arguments.dropFirst().first {
    let pack = try ProjectPack.load(Data(contentsOf: URL(fileURLWithPath: path)))
    let source = pack.0
    var edited = source
    let actorResult = TimelineEditing.freeze(.allBones, at: source.duration * 0.15173, in: &edited)
    let camResult = TimelineEditing.freeze(.camera, at: source.duration * 0.51483, in: &edited)
    expect(actorResult.inserted > 0 && camResult.inserted > 0, "expected a film with an actor and camera")
    let frameCount = Int((source.duration * Double(source.fps)).rounded())
    for i in 0..<frameCount {
        let t = Double(i) / Double(source.fps)
        let a = Pose(project: source, time: t), b = Pose(project: edited, time: t)
        expect(a.camera.center.distance(to: b.camera.center) < 0.000_001 &&
               near(a.camera.zoom, b.camera.zoom), "camera changed on frame \(i)")
        for bone in source.bones {
            expect(a.boneHead(bone).distance(to: b.boneHead(bone)) < 0.000_001 &&
                   a.boneTail(bone).distance(to: b.boneTail(bone)) < 0.000_001, "rig changed on frame \(i)")
        }
        expect(a.activeChild == b.activeChild, "switch changed on frame \(i)")
    }
    print("PASS pack: \(frameCount) source frames, \(source.bones.count) bones, \(actorResult.inserted) bone keys + \(camResult.inserted) camera keys, same evaluated head/tail, framing and switch state.")
}

// Native editorial actions: channel muting is evaluative but reversible,
// key labels survive serialization with no influence on a single pose.
do {
    let editor = AppModel()
    var p = Project(name: "通道标记")
    p.duration = 4
    p.canvasWidth = 800; p.canvasHeight = 400
    var b = Bone(name: "手")
    b.anim.rotation.setKey(time: 0, value: 30, easing: .linear)
    b.anim.rotation.setKey(time: 2, value: 70, easing: .linear)
    var l = Layer(name: "道具", kind: .vector)
    l.anim.opacity.setKey(time: 0, value: 0.3, easing: .linear)
    l.anim.opacity.setKey(time: 2, value: 0.7, easing: .linear)
    p.camera.x.setKey(time: 0, value: 512)
    p.camera.y.setKey(time: 0, value: 150)
    p.bones = [b]; p.layers = [l]
    let rotation = TimelineChannel.bone(b.id, .rotation)
    let opacity = TimelineChannel.layer(l.id, .opacity)
    let first = TimelineKey(row: rotation, keyID: b.anim.rotation.keys[0].id)
    let second = TimelineKey(row: opacity, keyID: l.anim.opacity.keys[0].id)
    let original = ActionLibrary.save(p, name: "挥手", from: 0, to: 2)
    try p.storeAction(original)
    try p.linkAction(clipID: original.id, name: "镜中动作", start: 1, duration: 2, weight: 1, repeats: 1)
    editor.project = p
    editor.selectedKeys = [first, second]
    editor.labelTimelineKeys(.violet)
    let labelled = editor.project
    expect(editor.history.undoStack.count == 1 && editor.paused, "label UI command commits once")
    expect(labelled.bones[0].anim.rotation.keys[0].editorialLabel == .violet &&
           labelled.layers[0].anim.opacity.keys[0].editorialLabel == .violet, "group labels")
    for frame in 0...96 {
        let t = Double(frame)/24
        let a = Pose(project: p, time: t), c = Pose(project: labelled, time: t)
        expect(near(a.boneWorldAngle(b), c.boneWorldAngle(b)) &&
               near(a.effectiveOpacity(l), c.effectiveOpacity(l)) && a.camera.center == c.camera.center, "label is metadata only")
    }
    editor.selectedKeys.insert(TimelineKey(row: opacity, keyID: UUID()))
    editor.labelTimelineKeys(.red)
    expect(editor.project == labelled && editor.history.undoStack.count == 1, "stale group leaves all key colors")
    editor.selectedKeys = [first]
    editor.setTimelineMute(true, row: rotation)
    editor.setTimelineMute(true, row: .camera(.x))
    let muted = editor.project
    expect(muted.bones[0].anim.rotation.keys == labelled.bones[0].anim.rotation.keys, "mute keeps authored keys")
    expect(muted.bones[0].anim.rotation.isMuted && muted.camera.x.isMuted, "mute flags set")
    let readback = try ProjectFile.decode(JSONEncoder().encode(muted))
    expect(readback == muted, "mute survives JSON")
    for frame in 0...96 {
        let t = Double(frame)/24
        let pose = Pose(project: readback, time: t), originalPose = Pose(project: p, time: t)
        expect(near(pose.boneWorldAngle(b), 0), "mute includes live placements")
        expect(pose.camera.center == Vec2(400,150), "camera re-centers only selected axis")
        expect(near(pose.effectiveOpacity(l), originalPose.effectiveOpacity(l)), "unrelated opac unchanged")
    }
    editor.setTimelineMute(true, row: rotation)
    expect(editor.project == muted && editor.history.undoStack.count == 3, "repeat is no-op")
    editor.setTimelineMute(true, row: .switchLayer(l.id))
    expect(editor.project == muted, "discrete protection")
    let beforeUnmute = editor.history.undo(current: editor.project, time: 0)!
    expect(beforeUnmute.0.bones[0].anim.rotation.isMuted && !beforeUnmute.0.camera.x.isMuted, "undo one camera command")
    editor.setTimelineMute(false, row: rotation)
    let sample = Pose(project: editor.project, time: 2)
    expect(near(sample.boneWorldAngle(b), Pose(project: p, time: 2).boneWorldAngle(b)), "unmute restores linked pose")
    editor.labelTimelineKeys(nil)
    expect(editor.project.bones[0].anim.rotation.keys[0].editorialLabel == nil &&
           editor.project.layers[0].anim.opacity.keys[0].editorialLabel == .violet, "clear only selected")
    print("PASS Timeline editorial: exact poses, no write on stale keys, mute through action placements, key labels and restore.")
}

do {
    let editor = AppModel()
    editor.project.fps = 24
    let root = try CelExposure.create(name: "测试曝光时钟", in: &editor.project)
    let from = 7.0/24, to = 8.0/24
    expect(from + 1.0/24 > to, "test hits a one-ULP late cut")
    let drawing = try CelExposure.stamp(rootID: root, at: from, mode: .blank, in: &editor.project)
    let row = TimelineChannel.switchLayer(root)
    let key = row.track(in: editor.project)!.key(at: from, tolerance: 0)!
    editor.currentTime = from
    editor.selectedKeys = [TimelineKey(row: row, keyID: key.id)]
    editor.moveTimelineKeys(by: 1.0/24)
    expect(editor.currentTime == to, "playhead follows snapped exposure")
    expect(row.track(in: editor.project)!.keys.last?.time == to, "destination uses exact division")
    expect(CelExposure.active(rootID: root, at: to, in: editor.project)?.id == drawing, "new cel is present at the exact frame")
    print("PASS Timeline exposure nudge: exact integer 24-fps cut and playhead.")
}
