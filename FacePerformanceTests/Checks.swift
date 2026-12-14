typealias FP = FacePerformance
var checks = 0
func check(_ ok: Bool, _ message: String = "", line: Int = #line) {
    guard ok else { fatalError("Performance test failed \(line) \(message)") }
    checks += 1
}
func near(_ actual: Double, _ expected: Double, line: Int = #line) {
    check(abs(actual-expected) < 0.00001, "\(actual) vs \(expected)", line: line)
}
func reject(_ call: () throws -> Void, line: Int = #line) {
    do { try call(); fatalError("Invalid edit accepted at \(line)") }
    catch { checks += 1 }
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
var p = Project(name: "面捕 · 合成校准演示")
p.fps = 24; p.duration = 3; p.canvasWidth = 640; p.canvasHeight = 360
p.transparentBackground = false; p.backgroundHex = "#111A32"
CharacterFactory.insert(.init(preset: .robot, bodyHex: "#BCD0F0", bellyHex: "#303B58",
                              accentHex: "#FFBF3F", eyeHex: "#6FFBFF", position: Vec2(320,402)), into: &p)
let originalRoute = FP.Route.suggested(p)
let head = p.bone(originalRoute.head)!
let eyes = p.layer(originalRoute.eyes)!
let mouth = p.layer(originalRoute.mouth)!
let timeline = p.boneIndex(head.id)!
p.bones[timeline].anim.rotation.setKey(time: 0, value: -4, easing: .linear)
p.bones[timeline].anim.rotation.setKey(time: 3, value: -4, easing: .linear)
let dial = Bone(name: "声音控制骨", head: Vec2(520, 163), length: 42)
p.bones.append(dial)
func dot(_ name: String, x: Double, color: String) -> Layer {
    let art = VectorArt(shapes: [.init(fillHex: color, commands: Shapes.circle(center: Vec2(x,260), r: 11))])
    return Layer(name: name, kind: .vector, order: 99, art: art, pivot: art.bounds.center, bounds: art.bounds)
}
let level = dot("声音指示", x: 536, color: "#86FFB3")
let indicator = dot("按键指示", x: 104, color: "#FC668A")
p.layers += [level,indicator]
p.smartBones = [SmartBone(name: "声音", boneID: dial.id, targets: [.init(kind: .layerY, targetID: level.id, from: 0, to: -160)])]
var buttonMove = LayerAnimation()
buttonMove.y.setKey(time: 0, value: -80, easing: .linear)
buttonMove.y.setKey(time: 0.25, value: 0, easing: .linear)
let button = ActionClip(name: "指示跳动", duration: 0.25, bones: [:], layers: [indicator.id: buttonMove])
try p.storeAction(button)
try ProjectFile.validate(p)
let projectAtStart = p
var route = originalRoute
route.dial = dial.id; route.smoothing = 0
try route.validate(in: p)

// Real rehearsal state machine: uncalibrated rejection, neutral subtraction,
// world-angle wrap, sparse input interpolation, cut positions, actual live Pose.
let neutral = FP.Signal(roll: 179, horizontal: 0.1, vertical: -0.08, blink: 0.05, jaw: 0.04, smile: 0.12)
let wrapped = try FP.Signal(roll: -179).relative(to: neutral, gain: 1, mirror: true)
near(wrapped.roll, -2)
var live = FP.Rehearsal(route: route, now: 9.95)
reject { try live.begin(at: 9.96) }
check(try live.receive(neutral, at: 9.97))
check(!live.canRecord)
reject { try live.begin(at: 9.98) }
try live.calibrate(at: 9.98)
check(live.canRecord)
try live.begin(at: 10)
for i in 1...120 {
    var signal = neutral
    if (10...21).contains(i) { signal.blink = 1 }
    if (30...65).contains(i) { signal.jaw = 1 }
    if (68...83).contains(i) { signal.horizontal = 1; signal.vertical = -0.7 }
    if (90...110).contains(i) { signal.roll = -151; signal.smile = 1 }
    check(try live.receive(signal, at: 10 + Double(i)/60))
    if i == 42 {
        let proj = try FP.live(in: p, route: route, signal: live.value, at: 1.2)
        let pose = Pose(project: proj, time: 1.2)
        check(pose.activeChild[mouth.id] == mouth.childIDs[3])
        near(pose.layerTransform[level.id]!.ty,-160)
    }
}
let recorder = try live.complete(at: 12.01)
check(recorder.samples.count == 121)
let draft = try FP.prepare(in: p, recording: recorder, start: 0.49, name: "同步校准")
let result = draft.project
let clip = result.actionList.first { $0.id == draft.clipID }!
check(p == projectAtStart && p.actions?.count == 1)
check(draft.start == 0.5 && draft.duration == 2 && draft.frames == 48)
check(draft.triggers == 0 && draft.keyCount == 204)
check(clip.bones[head.id]?.rotation.keys.count == 49)
check(clip.layers[eyes.id]?.switchIndex.keys.map(\.value) == [0,1,0])
check(clip.layers[mouth.id]?.switchIndex.keys.map(\.value) == [0,3,0,4,0])
check(clip.editableRows(in: result).count == 6)
check(result.bones[timeline].anim == p.bones[timeline].anim)
check(result.layers == p.layers)
for frame in 0...72 {
    let time = Double(frame)/24
    let pose = Pose(project: result, time: time)
    let active = (12...60).contains(frame)
    let mouthIndex = (24...38).contains(frame) ? 3 : ((48...56).contains(frame) ? 4 : 0)
    let eyesIndex = (16...20).contains(frame) ? 1 : 0
    check(pose.activeChild[mouth.id] == mouth.childIDs[mouthIndex], "frame \(frame) mouth")
    check(pose.activeChild[eyes.id] == eyes.childIDs[eyesIndex], "frame \(frame) eye")
    let roll: Double = active ? (mouthIndex == 4 ? 30 : 0) : -4
    near(pose.boneWorldAngle(head) * Angle.rad2deg, -90 + roll)
    near(pose.layerTransform[level.id]!.ty, mouthIndex == 3 ? -160 : 0)
}
check(Pose(project: result,time: 1.75).layerTransform[eyes.id]!.tx > 4)
check(Pose(project: result,time: 1.75).layerTransform[eyes.id]!.ty < -2)

// AppModel.commitPerformance, existing mutate history, re-edit source, mute, restore.
let vm = AppModel()
vm.project = p
reject { try vm.commitPerformance(draft, epoch: UUID(), revision: 0) }
reject { try vm.commitPerformance(draft, epoch: vm.documentEpoch, revision: 42) }
vm.project.name = "已改变"
reject { try vm.commitPerformance(draft, epoch: vm.documentEpoch, revision: 0) }
vm.project = p
check(vm.revision == 0 && !vm.history.canUndo && !vm.paused)
try vm.commitPerformance(draft, epoch: vm.documentEpoch, revision: 0)
check(vm.project == result && vm.paused && vm.revision == 1 && vm.currentTime == 0.5)
check(vm.history.undo(current: result, time: vm.currentTime)?.0 == p && !vm.history.canUndo)
check(vm.history.redo(current: p, time: 0)?.0 == result)
var revisedKey = clip.bones[head.id]!.rotation.keys[40]
revisedKey.value = -30
try vm.applyActionPlacement(.sourceKey(clip: clip.id, row: .bone(head.id,.rotation), key: revisedKey))
near(Pose(project: vm.project,time: 52.0 / 24).boneWorldAngle(head) * Angle.rad2deg,-120)
let item = result.actionInstanceList.first!
try vm.applyActionPlacement(.mute(item.id))
near(Pose(project: vm.project,time: 52.0 / 24).boneWorldAngle(head) * Angle.rad2deg,-94)

// Real storage/HTML paths: no sensor data or fabricated video needed.
let encoded = try JSONEncoder().encode(result)
let text = String(decoding: encoded, as: UTF8.self)
check(!text.contains("neutral") && !text.contains("blendShapes") && !text.contains("anchorID") && !text.contains("samples"))
check(try ProjectFile.decode(encoded) == result)
let pack = output.appendingPathComponent("Performance.animuse-pack")
try ProjectPack.save(result, audioURL: nil, to: pack)
let (reopened,audio,_) = try ProjectPack.load(Data(contentsOf: pack))
check(reopened == result && audio == nil)
try HTMExport.encode(project: reopened, audio: nil, options: .init(fps:24))
    .write(to: output.appendingPathComponent("Performance.html"), atomically: true, encoding: .utf8)

// Microphone envelope, no audio file, dial creates a Smart Bone target change.
near(FP.Signal.envelope(rms: 0).jaw, 0)
near(FP.Signal.envelope(rms: .nan).jaw, 0)
near(FP.Signal.envelope(rms: 1).jaw, 1)
near(FP.Signal.envelope(rms: pow(10,-28.0 / 20)).jaw, 0.5)
var micRoute = FP.Route.suggested(p, source: .microphone)
check(micRoute.head == nil && micRoute.eyes == nil && micRoute.mouth == mouth.id)
micRoute.dial = dial.id
micRoute.smoothing = 0
var mic = FP.Recorder(route: micRoute)
for i in 0...20 { try mic.append(.envelope(rms: i < 10 ? 0 : 1), at: Double(i)/20) }
let sound = try FP.prepare(in:p, recording:mic, start:0, name:"音量")
near(Pose(project:sound.project,time:0.25).layerTransform[level.id]!.ty,0)
near(Pose(project:sound.project,time:0.75).layerTransform[level.id]!.ty,-160)
check(sound.project.actionList.last?.bones[head.id] == nil && sound.project.audio == nil)

// Extended controller semantics: one rising edge per press, dead zone,
// Smart Bone and visible named action. A held button cannot create a flood.
var padRoute = FP.Route.suggested(p, source: .pad)
padRoute.button = button.id
padRoute.smoothing = 0
var pad = FP.Recorder(route: padRoute)
for i in 0...60 {
    let sample = FP.Signal.pad(horizontal: 0.1, vertical: 0.03, rotation: -0.56, jaw: 0.8,
                               blink:i == 20, smile:false, trigger:(15...30).contains(i) || (45...51).contains(i))
    near(sample.horizontal,0); near(sample.roll,-20)
    try pad.append(sample, at: Double(i)/60)
}
let action = try FP.prepare(in:p, recording:pad, start:0, name:"按键")
check(action.triggers == 2 && action.project.actionInstanceList.count == 3)
near(Pose(project:action.project,time:0.25).layerTransform[indicator.id]!.ty,-80)
near(Pose(project:action.project,time:0.5).layerTransform[indicator.id]!.ty,0)
near(Pose(project:action.project,time:0.75).layerTransform[indicator.id]!.ty,-80)
try HTMExport.encode(project:action.project,audio:nil,options:.init(fps:24))
    .write(to:output.appendingPathComponent("Pad.html"), atomically:true, encoding:.utf8)
var flood = FP.Recorder(route: padRoute)
for i in 0...66 { try flood.append(.init(trigger: i % 2 == 0),at:Double(i)/60) }
reject { _ = try FP.prepare(in:p,recording:flood,start:0,name:"按键过载") }

// Failure cases should neither request hardware nor mutate the source.
var gap = FP.Rehearsal(route: route, now: 0)
check(try gap.receive(neutral, at:0.1))
try gap.calibrate(at:0.1)
check(try gap.receive(nil,at:0.46) && !gap.calibrated && !gap.ready)
check(try gap.receive(neutral,at:0.5))
try gap.calibrate(at:0.5)
try gap.begin(at:0.5)
reject { _ = try gap.receive(nil,at:0.751) }
reject { _ = try gap.complete(at:1) }
reject { _ = try gap.receive(neutral,at:0.3) }
var bad = FP.Recorder(route: route)
reject { try bad.append(.init(roll:.nan),at:0) }
reject { try bad.append(neutral,at:0.1) }
try bad.append(neutral,at:0)
reject { try bad.append(neutral,at:0) }
reject { try bad.append(neutral,at:0.26) }
reject { try bad.append(neutral,at:31) }
reject { _ = try FP.prepare(in:p,recording:bad,start:0,name:"短") }
reject { _ = try FP.prepare(in:p,recording:recorder,start:.infinity,name:"越界") }
reject { _ = try FP.prepare(in:p,recording:recorder,start:0,name:button.name) }
reject { _ = try FP.prepare(in:p,recording:recorder,start:0,name:"x\ny") }
var same = route
same.dial = same.head
reject { try same.validate(in:p) }
same = route; same.mouthWide = 256
reject { try same.validate(in:p) }
same = route; same.button = button.id
reject { try same.validate(in:p) }
var protected = p
protected.bones[timeline].anim.rotation.muted = true
reject { try route.validate(in:protected) }
protected = p; protected.bones[timeline].isIKTarget = true
reject { try route.validate(in:protected) }
protected = p
protected.smartBones?[0].targets.append(.init(kind:.layerSwitch,targetID:eyes.id,from:0,to:1))
reject { try route.validate(in:protected) }
var reordered = p
reordered.layers[reordered.layerIndex(eyes.id)!].childIDs.reverse()
reordered.layers[reordered.layerIndex(mouth.id)!].childIDs.reverse()
let adapted = FP.Route.suggested(reordered)
try adapted.validate(in:reordered)
check(adapted.eyeClosed == 0 && adapted.mouthClosed == 5 && adapted.mouthSmile == 1)
var duplicate = p
CharacterFactory.insert(.init(preset: .cat), into: &duplicate)
check(!FP.Route.suggested(duplicate).hasControl)
reject { _ = try FP.demo(in:&duplicate,start:0,name:"歧义") }
var demo = p
let keys = try FP.demo(in:&demo,start:2,name:"")
check(keys > 100 && demo.duration == 4 && demo.actionList.last?.name == "面捕校准")
let beforeDuplicate = demo
reject { _ = try FP.demo(in:&demo,start:0,name:"面捕校准") }
check(demo == beforeDuplicate && p == projectAtStart)
print("PASS Performance: \(checks) checks, factory rig, 73 poses, 6 editable tracks, Smart Bone, named action edges, history and pack. Synthetic signals only; no physical sensor tested.")
