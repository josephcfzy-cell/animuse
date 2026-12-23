typealias FP = FacePerformance
typealias C = LiveCast
var checks = 0
func expect(_ yes: Bool, _ hint: String = "", line: Int = #line) {
    guard yes else { fatalError("LiveCast line \(line) \(hint)") }
    checks += 1
}
func almost(_ actual: Double, _ expected: Double, line: Int = #line) {
    expect(abs(actual - expected) < 0.00001, "\(actual) vs \(expected)", line:line)
}
func rejects(_ call: () throws -> Void, line: Int = #line) {
    do { try call(); fatalError("Invalid operation accepted at \(line)") }
    catch { checks += 1 }
}
let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
func html(_ project: Project, _ name: String) throws {
    try HTMExport.encode(project: project, audio: nil, options: .init(fps:24))
        .write(to: dir.appendingPathComponent(name + ".html"), atomically: true, encoding: .utf8)
}
func project(_ count: Int = 2) -> Project {
    var p = Project(name:"Private studio")
    p.fps = 24; p.duration = 3; p.canvasWidth = 320 * Double(count); p.canvasHeight = 360
    p.transparentBackground = false; p.backgroundHex = "#111A32"
    for i in 0..<count {
                MannequinFixture.insert(into:&p, position:Vec2(160 + 320 * Double(i),402))
    }
    return p
}
let p = project()
let heads = C.heads(in:p)
expect(heads.count == 2)
var r0 = C.suggested(p,head:heads[0],source:.face)
var r1 = C.suggested(p,head:heads[1],source:.pad)
r0.smoothing = 0; r1.smoothing = 0
let routes = [r0,r1]
let eyes = routes.map { p.layer($0.eyes)! }
let mouths = routes.map { p.layer($0.mouth)! }
expect(eyes[0].id != eyes[1].id && mouths[0].id != mouths[1].id)
try C.preflight(routes,in:p,start:0.49,name:"Private rehearsal")
try ProjectFile.validate(p)

// No camera needed: test the real identity assignment used by the AR adapter.
var roster = FP.FaceRoster()
let left = UUID(), right = UUID(), stranger = UUID()
let bright = FP.Signal(jaw:1)
let dark = FP.Signal(jaw:0)
expect(try roster.assign([(left,-1,bright)],count:2) == [nil,nil])
expect(try roster.assign([(right,1,dark),(left,-1,bright)],count:2) == [bright,dark])
expect(try roster.assign([(right,-1,dark),(left,1,bright)],count:2) == [bright,dark])
expect(try roster.assign([(left,1,dark)],count:2) == [dark,nil])
rejects { _ = try roster.assign([(left,1,dark),(stranger,2,bright)],count:2) }
rejects { _ = try roster.assign([(left,1,dark),(left,2,dark)],count:2) }
rejects { _ = try roster.assign([(left,.nan,dark)],count:2) }

// Production session, no test mapper, one shared start and independent status.
var session = try C.Session(routes:routes,now:0)
try session.receive([dark,nil],at:0.01)
expect(!session.ready)
rejects { try session.begin(at:0.02) }
try session.receive([dark,dark],at:0.03)
expect(session.ready && !session.canRecord)
try session.calibrate(at:0.04)
try session.begin(at:0.05)
for i in 1...120 {
    let blinkA = (13...31).contains(i)
    let blinkB = (43...61).contains(i)
    let turn = (75...99).contains(i)
    let a = FP.Signal(roll:turn ? 30 : 0, horizontal:turn ? -0.5 : 0, blink:blinkA ? 1 : 0, jaw:blinkB ? 1 : 0)
    let b = FP.Signal.pad(horizontal:turn ? 0.56 : 0, vertical:0, rotation:turn ? -0.56 : 0,
                          jaw:blinkA ? 1 : 0, blink:blinkB, smile:false,trigger:false)
    let t = 0.05 + Double(i)/60
    // Different rates. The pad provides a sample every second tick.
    expect(try session.receive([a,i.isMultiple(of:2) ? b : nil],at:t))
    if i == 20 || i == 50 || i == 90 {
        let live = try session.frame(in:p,at:1.4)
        let pose = Pose(project:live,time:1.4)
        expect(pose.activeChild[eyes[0].id] == eyes[0].childIDs[blinkA ? 1 : 0])
        expect(pose.activeChild[mouths[1].id] == mouths[1].childIDs[blinkA ? 3 : 0])
        almost(pose.boneWorldAngle(p.bone(heads[0])!) * Angle.rad2deg,turn ? -60 : -90)
        almost(pose.boneWorldAngle(p.bone(heads[1])!) * Angle.rad2deg,turn ? -110 : -90)
    }
}
let records = try session.complete(at:2.06)
expect(records[0].samples.count == 121 && records[1].samples.count == 61)
let take = try C.prepare(in:p,recordings:records,start:0.49,name:"Private rehearsal")
let result = take.project
expect(take.frames == 48 && take.start == 0.5 && take.duration == 2)
expect(result.actionList.count == 2 && result.actionInstanceList.count == 2)
expect(result.actionInstanceList.allSatisfy { $0.start == 0.5 && $0.duration == 2 })
expect(take.clips.allSatisfy { $0.editableRows(in:result).count == 5 })
expect(take.keyCount == take.clips.reduce(0) { $0 + C.countKeys($1) })
expect(result.layers == p.layers && result.bones == p.bones && result.audio == nil)
let noB = take.preview(muting:[1])
for f in 0...72 {
    let t = Double(f)/24
    let pose = Pose(project:result,time:t), solo = Pose(project:noB,time:t)
    almost(pose.boneWorldAngle(p.bone(heads[0])!),solo.boneWorldAngle(p.bone(heads[0])!))
    almost(solo.boneWorldAngle(p.bone(heads[1])!) * Angle.rad2deg,-90)
    expect(solo.activeChild[eyes[1].id] == eyes[1].childIDs[0])
    expect(solo.activeChild[mouths[1].id] == mouths[1].childIDs[0])
    if f == 20 || f == 32 || f == 48 {
        expect(pose.activeChild[eyes[0].id] == eyes[0].childIDs[f == 20 ? 1 : 0])
        expect(pose.activeChild[mouths[0].id] == mouths[0].childIDs[f == 32 ? 3 : 0])
        expect(pose.activeChild[eyes[1].id] == eyes[1].childIDs[f == 32 ? 1 : 0])
        expect(pose.activeChild[mouths[1].id] == mouths[1].childIDs[f == 20 ? 3 : 0])
        almost(pose.boneWorldAngle(p.bone(heads[0])!) * Angle.rad2deg,f == 48 ? -60 : -90)
        almost(pose.boneWorldAngle(p.bone(heads[1])!) * Angle.rad2deg,f == 48 ? -110 : -90)
    }
}
try html(result,"Cast")
try html(noB,"Solo")
let pack = dir.appendingPathComponent("TwoActors.animuse-pack")
try ProjectPack.save(result,audioURL:nil,to:pack)
let (fresh,sound,_) = try ProjectPack.load(Data(contentsOf:pack))
expect(fresh == result && sound == nil)

// A shorter last lane is a common cut, never padding by stale measurements.
var short = FP.Recorder(route:r1)
for i in 0...55 { try short.append(dark,at:Double(i)/30) }
let cut = try C.prepare(in:p,recordings:[records[0],short],start:2,name:"对齐")
expect(cut.frames == 44 && cut.clips.allSatisfy { $0.duration == Double(44)/24 })
almost(cut.project.duration, 2 + Double(44)/24)
rejects { _ = try C.replace(1,in:take,recording:short) }
rejects { _ = try C.replace(1,in:take,recording:records[0]) }
var rewrite = FP.Recorder(route:r1)
for i in 0...125 { try rewrite.append(.init(roll:24),at:Double(i)/60) }
let retake = try C.replace(1,in:take,recording:rewrite)
expect(retake.clips[0] == take.clips[0] && retake.clips[1].id == take.clips[1].id)
expect(retake.project.actionInstanceList == result.actionInstanceList)
expect(retake.clips[1].bones[heads[1]]!.rotation.keys.count == 49)
almost(Pose(project:retake.project,time:2).boneWorldAngle(p.bone(heads[1])!) * Angle.rad2deg,-66)
try html(retake.project,"Retake")

// Actual app mutation, revision, edit-source, mute and history paths.
let vm = AppModel()
vm.project = p
rejects { try vm.commitCast(retake,epoch:UUID(),revision:0) }
rejects { try vm.commitCast(retake,epoch:vm.documentEpoch,revision:1) }
vm.project.name = "changed"
rejects { try vm.commitCast(retake,epoch:vm.documentEpoch,revision:0) }
expect(!vm.history.canUndo && !vm.paused)
vm.project = p
try vm.commitCast(retake,epoch:vm.documentEpoch,revision:0)
expect(vm.currentTime == 0.5 && vm.paused && vm.revision == 1)
expect(vm.history.undo(current:vm.project,time:vm.currentTime)?.0 == p && !vm.history.canUndo)
expect(vm.history.redo(current:p,time:0)?.0 == retake.project)
var key = retake.clips[0].bones[heads[0]]!.rotation.keys[36]
key.value = -35
try vm.applyActionPlacement(.sourceKey(clip:retake.clips[0].id,row:.bone(heads[0],.rotation),key:key))
almost(Pose(project:vm.project,time:2).boneWorldAngle(p.bone(heads[0])!) * Angle.rad2deg,-125)
almost(Pose(project:vm.project,time:2).boneWorldAngle(p.bone(heads[1])!) * Angle.rad2deg,-66)
try html(vm.project,"Edited")
try vm.applyActionPlacement(.mute(result.actionInstanceList[0].id))
almost(Pose(project:vm.project,time:2).boneWorldAngle(p.bone(heads[0])!) * Angle.rad2deg,-90)

// Movement-only file. Test absence of names, project IDs and device data.
let data = try C.encode(take)
try data.write(to:dir.appendingPathComponent("TwoActors.cast.json"))
let json = String(decoding:data,as:UTF8.self)
for forbidden in ["Private", "UUID", "anchor", "source", "samples", "neutral", "audio", heads[0].uuidString] {
    expect(!json.contains(forbidden))
}
let packet = try C.decode(data)
// No bundled avatars (5c10e5e): a packet plays on any document that has as
// many headed actors as the packet has lanes.
let stage = project()
let player = try C.replay(packet,in:stage,routes:C.heads(in:stage).map { C.suggested(stage,head:$0) },start:0,name:"合演包")
expect(stage.layers != p.layers && player.clips.count == 2 && player.start == 0)
expect(player.frames == 48 && player.project.duration == stage.duration)
try html(player.project,"Player")
let clone = try C.replay(packet,in:p,routes:routes,start:0.5,name:"镜像")
expect(clone.clips.map(\.id) != take.clips.map(\.id))
for f in 0...48 {
    let t = 0.5 + Double(f)/24
    let a = Pose(project:result,time:t), b = Pose(project:clone.project,time:t)
    for i in 0..<2 {
        almost(a.boneWorldAngle(p.bone(heads[i])!),b.boneWorldAngle(p.bone(heads[i])!))
        almost(a.layerTransform[eyes[i].id]!.tx,b.layerTransform[eyes[i].id]!.tx)
        expect(a.activeChild[eyes[i].id] == b.activeChild[eyes[i].id])
        expect(a.activeChild[mouths[i].id] == b.activeChild[mouths[i].id])
    }
}
var foreign = project()
foreign.fps = 30; foreign.duration = 1
for i in foreign.layers.indices where foreign.layers[i].kind == .switchLayer { foreign.layers[i].childIDs.reverse() }
let reversed = C.heads(in:foreign).reversed().map { C.suggested(foreign,head:$0) }
let swapped = try C.replay(packet,in:foreign,routes:reversed,start:0,name:"重定向")
expect(swapped.frames == 60 && swapped.project.duration == 2)
let replayPose = Pose(project:swapped.project,time:0.33333333333)
expect(replayPose.activeChild[reversed[0].eyes!] == foreign.layer(reversed[0].eyes)!.childIDs[reversed[0].eyeClosed])
expect(replayPose.activeChild[reversed[1].mouth!] == foreign.layer(reversed[1].mouth)!.childIDs[reversed[1].mouthWide])

// Adversarial packet, channel and binding tests.
rejects { _ = try C.decode(Data()) }
rejects { _ = try C.decode(Data(repeating:0,count:C.maxBytes + 1)) }
rejects { _ = try C.decode(try JSONEncoder().encode(p)) }
rejects { _ = try C.replay(packet,in:p,routes:[r0],start:0,name:"错位") }
var missing = r1; missing.eyes = nil
rejects { _ = try C.replay(packet,in:p,routes:[r0,missing],start:0,name:"少轨") }
var invalid = packet; invalid.version = 2
rejects { _ = try C.replay(invalid,in:p,routes:routes,start:0,name:"坏包") }
invalid = packet; invalid.lanes[0].mouth?[1] = 5
rejects { _ = try C.replay(invalid,in:p,routes:routes,start:0,name:"坏包") }
invalid = packet; invalid.lanes[1].roll?[0] = .nan
rejects { _ = try C.replay(invalid,in:p,routes:routes,start:0,name:"坏包") }
invalid = packet; invalid.lanes[0].lookX = []
rejects { _ = try C.replay(invalid,in:p,routes:routes,start:0,name:"坏包") }
invalid = packet; invalid.fps = Int.max
rejects { _ = try C.replay(invalid,in:p,routes:routes,start:0,name:"坏包") }
invalid = packet; invalid.frames = Int.max
rejects { _ = try C.replay(invalid,in:p,routes:routes,start:0,name:"坏包") }

var interrupted = try C.Session(routes:routes,now:0)
try interrupted.receive([dark,dark],at:0.1)
try interrupted.calibrate(at:0.1)
try interrupted.begin(at:0.1)
try interrupted.receive([dark,nil],at:0.2)
rejects { _ = try interrupted.receive([dark,nil],at:0.36) }
expect(interrupted.failed)
rejects { _ = try interrupted.complete(at:0.37) }
rejects { _ = try interrupted.receive([dark,dark],at:0.38) }
rejects { _ = try C.preflight([r0,r0],in:p,start:0,name:"重复") }
var conflict = r1; conflict.mouth = r0.mouth
rejects { _ = try C.preflight([r0,conflict],in:p,start:0,name:"冲突") }
var mic0 = C.suggested(p,head:heads[0],source:.microphone)
let mic1 = C.suggested(p,head:heads[1],source:.microphone)
rejects { _ = try C.preflight([mic0,mic1],in:p,start:0,name:"同源") }
var ensemble = project(4)
let quartet = C.heads(in:ensemble)
let arm = ensemble.bones.first { $0.name == "arm_l_upper" }!
var quartetRoutes = quartet.map { C.suggested(ensemble,head:$0) }
quartetRoutes[0] = C.suggested(ensemble,head:quartet[0],source:.microphone)
quartetRoutes[0].dial = arm.id
quartetRoutes[1].source = .face; quartetRoutes[2].source = .pad
let four = try C.rehearsal(in:ensemble,routes:quartetRoutes,start:0,name:"四人")
let fourPacket = try C.decode(C.encode(four))
expect(try C.replay(fourPacket,in:ensemble,routes:quartetRoutes,start:0,name:"四人包").clips.count == 4)
expect(fourPacket.lanes[0].roll == nil && fourPacket.lanes[0].dial?.count == 49)
let count = try C.demo(in:&ensemble,start:2,name:"合演")
expect(count > 500 && ensemble.duration == 4 && ensemble.actionList.count == 4)
let safe = ensemble
rejects { try C.demo(in:&ensemble,start:0,name:"合演") }
rejects { try C.demo(in:&ensemble,start:0,name:"重复",heads:[quartet[1],quartet[1]]) }
expect(ensemble == safe)
var bare = Project()
bare.bones = [Bone(name:"A",head:.zero,length:10,tags:["head"]), Bone(name:"B",head:.zero,length:10,tags:["head"])]
expect(try C.demo(in:&bare,start:0,name:"无表情") > 0)
print("PASS LiveCast: \(checks) assertions, \(take.keyCount) keys, 10 editable rows, 2-4 actors, independent takes, retargeting, app history and project pack; numeric inputs only.")
