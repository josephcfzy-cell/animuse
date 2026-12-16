
enum StudioChatTests {}
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory:true)
var count = 0
func expect(_ yes: Bool, _ what: String = "", line: Int = #line) {
    guard yes else { fatalError("Grounded gait \(line) \(what)") }
    count += 1
}
func save(_ p: Project, _ name: String) throws {
    let pack = out.appendingPathComponent(name + ".animuse-pack")
    try ProjectPack.save(p, audioURL: nil, to: pack)
    let loaded = try ProjectPack.load(Data(contentsOf: pack)).0
    expect(loaded == p)
    let html = HTMExport.encode(project: loaded, audio: nil, options: .init(fps: p.fps))
    expect(!html.isEmpty)
    try html.write(to: out.appendingPathComponent(name + ".html"), atomically: true, encoding: .utf8)
}
func rejected(_ input: Project, _ spec: GroundedGaitSpec, line: Int = #line) {
    var draft = input
    do { try draft.bakeGroundedGait(spec); fatalError("Expected rejection at \(line)") }
    catch { expect(draft == input, "atomic rejection \(line)") }
}
func id(_ name: String, in p: Project) -> UUID { p.bones.first { $0.name == name }!.id }
// Independent scalar oracles: weighted COM, mirrored support and
// extrapolated position. Flight and missing samples are not failures.
do {
    let center = GroundedBalance.center([
        .init(head:.zero,tail:Vec2(10,0),weight:10),
        .init(head:Vec2(10,0),tail:Vec2(10,20),weight:20)
    ])
    expect(abs((center?.x ?? -1)-250.0/30)<1e-9 &&
           abs((center?.y ?? -1)-200.0/30)<1e-9)
    expect(GroundedBalance.center([]) == nil)
    expect(GroundedBalance.center([.init(head:.zero,tail:.zero,weight:0)]) == nil)
    expect(GroundedBalance.support([10,-5,5]) == (-5...10))
    expect(GroundedBalance.support([.infinity]) == nil)
    expect(GroundedBalance.signedMargin(4,in:0...10) == 4)
    expect(GroundedBalance.signedMargin(12,in:0...10) == -2)
    expect(GroundedBalance.signedMargin(5,in:5...5) == 0)
    let frames = [
        GroundedBalance.Frame(frame:10,time:0,center:Vec2(0,0),hasSupport:true,support:0...10),
        .init(frame:11,time:0.1,center:Vec2(2,0),hasSupport:true,support:0...10),
        .init(frame:12,time:0.2,center:Vec2(4,0),hasSupport:false,support:nil)
    ]
    let b = GroundedBalance.report(frames,ankleY:600,segmentCount:2)
    expect(b.supportedFrames == 2 && b.staticChecks == 2 && b.dynamicChecks == 2)
    expect(b.staticOutside == 0 && b.dynamicOutside == 2)
    expect(b.worstDynamic?.frame == 11 && abs((b.worstDynamic?.value ?? 0)+12)<1e-9)
    let missing = GroundedBalance.report([frames[0],
        .init(frame:11,time:0.1,center:nil,hasSupport:true,support:0...10),frames[2]],
        ankleY:600,segmentCount:2)
    expect(missing.missingCenters == 1 && missing.staticChecks == 1 && missing.dynamicChecks == 0)
    expect(GroundedBalance.report(frames,ankleY:0,segmentCount:2).dynamicChecks == 0)
    let reverse = frames.map { f in GroundedBalance.Frame(frame:f.frame,time:f.time,
        center:f.center.map { Vec2(-$0.x,$0.y) },hasSupport:f.hasSupport,
        support:f.support.map { (-$0.upperBound)...(-$0.lowerBound) }) }
    expect(GroundedBalance.report(reverse,ankleY:600,segmentCount:2).worstDynamic?.value == b.worstDynamic?.value)
    expect(abs(b.dynamicDeficit-22)<1e-9 && b.staticDeficit == 0)
    var better = b; better.dynamicDeficit -= 1
    expect(GroundedBalance.improves(better,over:b))
    better.staticDeficit += 1
    expect(!GroundedBalance.improves(better,over:b))
    better = b; better.dynamicDeficit -= 1; better.dynamicChecks -= 1
    expect(!GroundedBalance.improves(better,over:b))
    let stationary = (0...8).map { i in
        GroundedBalance.Frame(frame:i,time:Double(i)/24,center:Vec2(20,0),
            hasSupport:i != 4,support:i == 4 ? nil : 0...10)
    }
    let offsets = GroundedBalance.proposedOffsets(stationary,ankleY:600,limit:8)
    expect(offsets[0] == 0 && offsets[4] == 0 && offsets[8] == 0)
    expect(offsets[2] < 0 && offsets[6] < 0)
    expect(offsets.allSatisfy { abs($0)<=8 })
    expect(zip(offsets,offsets.dropFirst()).allSatisfy { abs($0-$1)<=2+1e-9 })
    expect(GroundedBalance.proposedOffsets(stationary,ankleY:600,limit:0).allSatisfy { $0 == 0 })
}
let original = try StudioChatTests.gaitFixture()
let walker = id("Walker", in: original)
let near = id("NearShin", in: original), far = id("FarShin", in: original)
let nearFoot = id("NearFoot", in: original), farFoot = id("FarFoot", in: original)
let nearArm = id("NearArm", in: original), farArm = id("FarArm", in: original)
let spec = GroundedGaitSpec(root: walker, nearShin: near, farShin: far, nearFoot: nearFoot, farFoot: farFoot,
                            first: 0, last: 48, distance: 160, ankleY: 169, steps: 4, lift: 12,
                            bounce: 2, overlap: 0.1, nearArm: nearArm, farArm: farArm, swing: 20)
let vm = AppModel()
vm.project = original
let preview = try GroundedGaitReview(project: vm.project, spec: spec)
expect(vm.revisions == 0 && !vm.paused && vm.project == original && preview.report.keys == 490)
vm.project.name = "different"
do { try vm.commitGroundedGait(preview, matching: spec); fatalError("stale project") }
catch { expect(vm.revisions == 0 && vm.project.name == "different" && !vm.paused) }
vm.project = original
var changed = spec
changed.bounce += 0.1
do { try vm.commitGroundedGait(preview, matching: changed); fatalError("stale parameters") }
catch { expect(vm.revisions == 0 && vm.project == original && !vm.paused) }
try vm.commitGroundedGait(preview, matching: spec)
let output = vm.project
expect(vm.revisions == 1 && vm.paused && vm.selected == walker)
expect(vm.history.undo(current: output, time: 0)?.0 == original)
expect(vm.history.redo(current: original, time: 0)?.0 == output)
expect(original.layers == output.layers && original.camera == output.camera)
expect(preview.report.frames == 49 && preview.report.doubleSupport == 5 && preview.report.airborne == 0)
let balance = preview.report.balance
expect(balance.segmentCount == original.bones.count && balance.missingCenters == 0)
expect(balance.supportedFrames == 49 && balance.staticChecks == 49 && balance.dynamicChecks == 49)
expect(preview.report.maxError < 1e-8)
// Opt-in balance assistance changes only generated root X/leg angles,
 // with the same foot targets, endpoints, and no loss of diagnostic coverage.
var balanceSpec = spec
balanceSpec.balanceAssist = true
var balanced = original
let assisted = try balanced.bakeGroundedGait(balanceSpec)
expect(assisted.balanceBeforeAssist != nil && assisted.balanceAssistSummary != nil)
expect(assisted.balanceAdjustedFrames > 0 && assisted.maxBalanceAdjustment <= 7.7+1e-7)
expect(GroundedBalance.improves(assisted.balance,over:assisted.balanceBeforeAssist!))
expect(assisted.keys == preview.report.keys && assisted.frames == preview.report.frames)
expect(balanced.layers == original.layers && balanced.camera == original.camera)
let balancedRead = try ProjectFile.decode(JSONEncoder().encode(balanced))
expect(balancedRead == balanced)
for f in 0...48 {
    let t = original.frameClock.seconds(f)
    let a = Pose(project:output,time:t), b = Pose(project:balancedRead,time:t)
    let root = original.bone(walker)!
    let dx = b.boneHead(root).x-a.boneHead(root).x
    expect(abs(dx)<=7.7+1e-7 && abs(b.boneHead(root).y-a.boneHead(root).y)<1e-8)
    if f == 0 || f == 48 { expect(abs(dx)<1e-8) }
    for id in [near,far,nearFoot,farFoot] {
        let bone = original.bone(id)!
        expect(a.boneTail(bone).distance(to:b.boneTail(bone))<1e-5)
    }
    for id in [nearArm,farArm] {
        expect(output.bone(id)!.anim.rotation.value(at:t) == balancedRead.bone(id)!.anim.rotation.value(at:t))
    }
}
let reopened = try ProjectFile.decode(JSONEncoder().encode(output))
// Recompute the balance proxy directly from the reopened bone poses and
// the recorded contact intervals. No dependency on GroundedBalance helpers.
var centers: [Vec2] = [], supports: [ClosedRange<Double>] = []
for f in 0...48 {
    let pose = Pose(project:reopened,time:reopened.frameClock.seconds(f))
    let weighted = reopened.bones.reduce(Vec2.zero) { value,bone in
        value+(pose.boneHead(bone)+pose.boneTail(bone))*(bone.length/2)
    }
    centers.append(weighted/reopened.bones.reduce(0.0) { $0+$1.length })
    let xs = preview.report.contacts.filter { ($0.first...$0.last).contains(f) }.flatMap { contact in
        let foot = reopened.bone(contact.near ? nearFoot : farFoot)!
        return [contact.position.x,pose.boneTail(foot).x]
    }
    expect(!xs.isEmpty)
    supports.append(xs.min()!...xs.max()!)
}
var staticMin = Double.infinity, dynamicMin = Double.infinity
var staticOutside = 0, dynamicOutside = 0
for f in 0...48 {
    let range = supports[f], x = centers[f].x
    let staticMargin = min(x-range.lowerBound,range.upperBound-x)
    let a = max(0,f-1), b = min(48,f+1)
    let velocity = (centers[b].x-centers[a].x)/(reopened.frameClock.seconds(b)-reopened.frameClock.seconds(a))
    let xc = x+velocity*sqrt((spec.ankleY-centers[f].y)/600)
    let dynamicMargin = min(xc-range.lowerBound,range.upperBound-xc)
    staticMin = min(staticMin,staticMargin); dynamicMin = min(dynamicMin,dynamicMargin)
    if staticMargin < -1e-6 { staticOutside += 1 }
    if dynamicMargin < -1e-6 { dynamicOutside += 1 }
}
expect(abs((balance.worstStatic?.value ?? 0)-staticMin)<1e-8 &&
       abs((balance.worstDynamic?.value ?? 0)-dynamicMin)<1e-8)
expect(balance.staticOutside == staticOutside && balance.dynamicOutside == dynamicOutside)
for f in 0...48 {
    let t = Double(f) / 24
    let pose = Pose(project: reopened, time: t)
    let active = (f / 12) % 2 == 0 ? nearFoot : farFoot
    let leg = reopened.bone(active)!
    let mark = Vec2(120 + 40 * Double(f / 12), 169)
    expect(pose.boneHead(leg).distance(to: mark) < 1e-8 && abs(pose.boneWorldAngle(leg)) < 1e-8)
    expect(pose.boneTail(leg).distance(to: mark + Vec2(20, 0)) < 1e-8)
    expect(abs(pose.boneHead(reopened.bone(walker)!).x - 100 - Double(f) * 160 / 48) < 1e-8)
    let a = reopened.bone(nearArm)!.anim.rotation.value(at: t)
    let b = reopened.bone(farArm)!.anim.rotation.value(at: t)
    expect(abs(a + b) < 1e-8 && abs(a - 20 * cos(.pi * Double(f) / 12)) < 1e-8)
    if f % 12 == 6 {
        let other = reopened.bone(active == nearFoot ? farFoot : nearFoot)!
        expect(abs(pose.boneHead(other).y - 157) < 1e-8)
    }
}
// Independent midpoint oracle on the reopened authored tracks. Contacts
// are grouped by exact world marks; each adjacent pair counts once per foot.
var checkedMidpoints = 0, peakDrift = 0.0, peakYaw = 0.0
for contact in preview.report.contacts where contact.last > contact.first {
    let foot = reopened.bone(contact.near ? nearFoot : farFoot)!
    let shin = reopened.bone(contact.near ? near : far)!
    for f in contact.first..<contact.last {
        let time = (reopened.frameClock.seconds(f)+reopened.frameClock.seconds(f+1))/2
        let pose = Pose(project:reopened,time:time)
        let ankle = pose.boneTail(shin).distance(to:contact.position)
        let head = pose.boneHead(foot).distance(to:contact.position)
        let toe = pose.boneTail(foot).distance(to:contact.position+Vec2(20,0))
        peakDrift = max(peakDrift,ankle,head,toe)
        peakYaw = max(peakYaw,abs(Angle.difference(pose.boneWorldAngle(foot),0))*Angle.rad2deg)
        checkedMidpoints += 1
    }
}
expect(checkedMidpoints > 0 && preview.report.midpointChecks == checkedMidpoints && preview.report.midpointMissing == 0)
expect(abs(preview.report.maxMidpointDrift-peakDrift)<1e-8 && peakDrift > 1e-8,"midpoint detects actual FK interpolation drift")
expect(abs(preview.report.maxMidpointFootAngle-peakYaw)<1e-8)
expect(preview.report.worstMidpointAfterFrame.map { (0..<48).contains($0) } == true)
// Midpoint repair must improve the actual authored pose without replacing
// integer keys, root/arm tracks, artwork, camera or contact marks.
var repairSpec = spec
repairSpec.repairContact = true
var fixedStride = original
let fixedReport = try fixedStride.bakeGroundedGait(repairSpec)
expect(fixedReport.repairedMidpoints > 0 && fixedReport.repairKeys > 0)
expect(fixedReport.keys == preview.report.keys+fixedReport.repairKeys)
expect(abs((fixedReport.driftBeforeRepair ?? -1)-peakDrift)<1e-8)
expect(fixedReport.maxMidpointDrift <= 1e-5 && fixedReport.maxMidpointFootAngle <= 1e-5 &&
       fixedReport.midpointChecks == checkedMidpoints && fixedReport.midpointMissing == 0)
let fixedRead = try ProjectFile.decode(JSONEncoder().encode(fixedStride))
expect(fixedRead == fixedStride && fixedRead.layers == original.layers && fixedRead.camera == original.camera)
for name in ["Walker","NearArm","FarArm"] {
    let before = reopened.bone(id(name,in:reopened))!, after = fixedRead.bone(id(name,in:fixedRead))!
    for f in 0...48 {
        let t = reopened.frameClock.seconds(f)
        expect(before.anim.x.value(at:t) == after.anim.x.value(at:t) &&
               before.anim.y.value(at:t) == after.anim.y.value(at:t) &&
               before.anim.rotation.value(at:t) == after.anim.rotation.value(at:t))
    }
}
for contact in preview.report.contacts where contact.last > contact.first {
    let foot = fixedRead.bone(contact.near ? nearFoot : farFoot)!
    for f in contact.first..<contact.last {
        let t = (fixedRead.frameClock.seconds(f)+fixedRead.frameClock.seconds(f+1))/2
        let pose = Pose(project:fixedRead,time:t)
        expect(pose.boneHead(foot).distance(to:contact.position)<=1e-5 &&
               pose.boneTail(foot).distance(to:contact.position+Vec2(20,0))<=1e-5)
    }
}
for f in 0...48 {
    let t = fixedRead.frameClock.seconds(f)
    let a = Pose(project:reopened,time:t), b = Pose(project:fixedRead,time:t)
    for bone in fixedRead.bones {
        expect(a.boneHead(bone).distance(to:b.boneHead(bone))<1e-8 &&
               a.boneTail(bone).distance(to:b.boneTail(bone))<1e-8)
    }
}
try save(reopened, "Sole-Probe")

// Swapped lead and easing share the same phase for feet, arms and root.
// All native solver samples must still match the planned ankles.
var alternate = original
var alternateSpec = spec
alternateSpec.farLeads = true; alternateSpec.easedTravel = true
let alternateReport = try alternate.bakeGroundedGait(alternateSpec)
expect(alternateReport.frames == 49 && alternateReport.maxError < 1e-5)
expect(alternateReport.airborne == 0)
let firstPose = Pose(project:alternate,time:0)
expect(firstPose.boneHead(alternate.bone(farFoot)!).distance(to:Vec2(120,169)) < 1e-5)
expect(firstPose.boneHead(alternate.bone(nearFoot)!).distance(to:Vec2(80,169)) < 1e-5)
for f in 0...48 {
    let time = Double(f)/24
    let phase = alternateSpec.phase(at:f)
    let pose = Pose(project:alternate,time:time)
    expect(abs(pose.boneHead(alternate.bone(walker)!).x-100-phase*40) < 1e-5)
    expect(abs(alternate.bone(nearArm)!.anim.rotation.value(at:time)+20*cos(.pi*phase)) < 1e-5)
}
var short = alternateSpec; short.last = 20
rejected(original,short)
let pacedCommand = "落地步态 Walker 小腿 NearShin,FarShin 脚 NearFoot,FarFoot 臂 NearArm,FarArm 0到48帧 4步 距离160 踝高169 抬脚12 起伏2 重叠0.1 摆臂20 先远脚 缓起缓停"
let pacedAction = StudioPhrases.plan(pacedCommand)?.actions.first
expect(pacedAction?.hint == "farLeadEase")
if let pacedAction {
    var replay = original
    let receipt = StudioPerformance.gait.apply(pacedAction,at:0,in:&replay)
    expect(!receipt.status.hasPrefix("bad"))
    expect(abs(Pose(project:replay,time:0.25).boneHead(replay.bone(walker)!).x-Pose(project:alternate,time:0.25).boneHead(alternate.bone(walker)!).x)<1e-5)
}
// Opt-in shared reach repair preserves the world marks at every planted
// sample, while the same overextended legacy request is rejected atomically.
var overextended = spec
overextended.ankleY = 180
rejected(original,overextended)
overextended.autoReach = true
var repaired = original
let repair = try repaired.bakeGroundedGait(overextended)
expect(repair.adjustedFrames > 0 && repair.maxRootAdjustment > 3 &&
       repair.maxRootAdjustment <= 77*0.25 && repair.maxError < 1e-5)
for f in 0...48 {
    let pose = Pose(project:repaired,time:Double(f)/24)
    let active = (f/12)%2 == 0 ? nearFoot : farFoot
    let mark = Vec2(120+40*Double(f/12),180)
    expect(pose.boneHead(repaired.bone(active)!).distance(to:mark) < 1e-5,"corrected planted mark")
    expect(abs(pose.boneHead(repaired.bone(walker)!).x-100-Double(f)*160/48)<1e-5,"horizontal timing unchanged")
}
let repairedStart = Pose(project:repaired,time:0)
let expectedY = 180-sqrt(pow(77-1e-5,2)-400)
expect(abs(repairedStart.boneHead(repaired.bone(walker)!).y-expectedY)<1e-5,"minimum common root correction")
var impossibleReach = overextended
impossibleReach.ankleY = 230
rejected(original,impossibleReach)
impossibleReach = overextended; impossibleReach.distance = 1000
rejected(original,impossibleReach)
let fixCommand = pacedCommand+" 修复滑步"
if let action = StudioPhrases.plan(fixCommand)?.actions.first {
    expect(action.shape == "repairContact" && action.hint == "farLeadEase")
    expect(StudioPerformance.gait.requiresExactRequest(action))
    var viaAgent = original
    let receipt = StudioPerformance.gait.apply(action,at:0,in:&viaAgent)
    expect(!receipt.status.hasPrefix("bad") && receipt.status.contains("修复滑步") &&
           receipt.status.contains("骨段重心代理"))
} else { expect(false,"exact contact-repair command missing") }
let combinedCommand = pacedCommand+" 自动调胯 修复滑步"
expect(StudioPhrases.plan(combinedCommand)?.actions.first?.shape == "autoReachRepair")
expect(StudioPhrases.plan(combinedCommand+" 平衡辅助")?.actions.first?.shape == "autoReachRepairBalance")
if let action = StudioPhrases.plan(pacedCommand+" 平衡辅助")?.actions.first {
    expect(action.shape == "balance" && StudioPerformance.gait.requiresExactRequest(action))
    var viaAgent = original
    let receipt = StudioPerformance.gait.apply(action,at:0,in:&viaAgent)
    expect(!receipt.status.hasPrefix("bad") && receipt.status.contains("平衡辅助"))
} else { expect(false,"balance assistance command missing") }
let reachCommand = pacedCommand.replacingOccurrences(of:"踝高169",with:"踝高180")+" 自动调胯"
if let action = StudioPhrases.plan(reachCommand)?.actions.first {
    expect(action.shape == "autoReach" && action.hint == "farLeadEase")
    expect(StudioPerformance.gait.requiresExactRequest(action))
    var viaAgent = original
    let receipt = StudioPerformance.gait.apply(action,at:0,in:&viaAgent)
    expect(!receipt.status.hasPrefix("bad") && receipt.status.contains("自动调胯") &&
           receipt.status.contains("支撑帧间中点抽检"))
    expect(viaAgent != original)
} else { expect(false,"exact auto-reach command missing") }
var harbor = HarborRun()
try harbor.exportedStride()
print("PASS controller review, stale source and input, history, independent ankle, toe and arm checks", count)

// Fractional projects use exact physical seconds, not nominal labels.
// Legacy high-rate files must retain every sample (Track.setKey merges <1/60s).
for denominator in [1, 1001] {
    var p = original
    if denominator == 1 { p.fps = 120 }
    else { try p.setFrameRate(numerator: 30000, denominator: 1001) }
    var plan = spec
    plan.first = 4
    plan.last = denominator == 1 ? 164 : 55
    let r = try p.bakeGroundedGait(plan)
    let read = try ProjectFile.decode(JSONEncoder().encode(p))
    let keys = read.bone(near)!.anim.rotation.keys
    expect(keys.count == plan.last - plan.first + 2)
    expect(keys[0].time == p.frameClock.seconds(3) && keys[0].value == 0)
    for f in plan.first...plan.last {
        expect(keys[f - plan.first + 1].time == p.frameClock.seconds(f))
    }
    expect(r.airborne == 0 && r.maxError < 1e-8)
}
let hint = try GroundedGaitEstimate(project: original, near: near, far: far, frame: 0)
var estimated = spec
estimated.distance = hint.step * Double(spec.steps)
estimated.ankleY = hint.y; estimated.lift = hint.lift; estimated.bounce = hint.bounce
var hinted = original
expect(try hinted.bakeGroundedGait(estimated).maxError < 1e-8)

// Off-grid curves on both sides: sample every quarter frame, not just
// original key IDs. Preserve both a cubic and a Bezier easing window.
var curved = original
curved.duration = 6
let wi = curved.boneIndex(walker)!, ni = curved.boneIndex(near)!
let ai = curved.boneIndex(nearArm)!, fi = curved.boneIndex(farFoot)!
curved.bones[wi].anim.x.setKey(time: 0, value: 0, easing: .easeInOut)
curved.bones[wi].anim.x.setKey(time: 6, value: 60, easing: .easeInOut)
curved.bones[ni].anim.rotation.setKey(time: 0, value: -10, easing: .bezier, cp1: Vec2(0.2, 0.1), cp2: Vec2(0.7, 0.8))
curved.bones[ni].anim.rotation.setKey(time: 6, value: 15)
curved.bones[ai].anim.rotation.setKey(time: 2.7, value: 38)
curved.bones[ai].anim.rotation.setKey(time: 3.5, value: -15)
curved.camera.zoom.setKey(time: 2.8, value: 1.4)
curved.camera.zoom.setKey(time: 4.4, value: 1)
var cut = spec
cut.first = 48; cut.last = 96
cut.nearArm = nil
let before = curved
try curved.bakeGroundedGait(cut)
expect(before.camera == curved.camera && before.bones[ai] == curved.bones[ai])
for tick in 0...576 where tick <= 188 || tick >= 388 {
    let t = Double(tick) / 96
    expect(abs(before.bones[wi].anim.x.value(at: t) - curved.bones[wi].anim.x.value(at: t)) < 1e-7)
    expect(abs(before.bones[ni].anim.rotation.value(at: t) - curved.bones[ni].anim.rotation.value(at: t)) < 1e-6)
}

// A scaled, mirrored and rotated parent plus asynchronous displacement.
// The two legs still hit absolute world coordinates; unchanged ancestor
// travel is not incorrectly added a second time.
var mirrored = original
var carrier = Bone(name: "Moving set", head: Vec2(30, 40), length: 10, restAngle: 8)
carrier.anim.x.setKey(time: 0, value: 0)
carrier.anim.x.setKey(time: 2, value: -70)
carrier.anim.y.setKey(time: 0, value: 0)
carrier.anim.y.setKey(time: 2, value: 7)
carrier.anim.scaleX.defaultValue = -1.25
carrier.anim.scaleY.defaultValue = 1.25
mirrored.bones[wi].parentID = carrier.id
mirrored.bones[wi].head = .zero
mirrored.bones.append(carrier)
mirrored.bones.reverse()
var west = spec
west.distance = -180; west.ankleY = 126
let mirrorReport = try mirrored.bakeGroundedGait(west)
expect(mirrored.bone(carrier.id) == carrier && mirrorReport.maxError < 1e-7)
for f in 0...48 {
    let pose = Pose(project: mirrored, time: Double(f) / 24)
    let ankle = mirrored.bone((f / 12) % 2 == 0 ? nearFoot : farFoot)!
    let x = 30 - 45 * (Double(f / 12) + 0.5)
    expect(pose.boneHead(ankle).distance(to: Vec2(x, 126)) < 1e-8)
    expect(abs(Angle.difference(pose.boneWorldAngle(ankle), .pi - 8 * Angle.deg2rad)) < 1e-8)
}
var bare = original
let nearThigh = bare.boneIndex(id("NearThigh", in: bare))!
let farThigh = bare.boneIndex(id("FarThigh", in: bare))!
bare.bones[nearThigh].head = Vec2(2, 0)
bare.bones[farThigh].head = Vec2(-2, 1)
bare.bones[nearThigh].restAngle = 64
bare.bones[ni].head = Vec2(39, 7)
bare.bones[ni].restAngle = 11
bare.bones[wi].anim.rotation.setKey(time: 0, value: -4)
bare.bones[wi].anim.rotation.setKey(time: 1.6, value: 10)
let originalRotation = bare.bones[wi].anim.rotation
let bareReport = try bare.bakeGroundedGait(root: walker, nearShin: near, farShin: far, first: 0, last: 48,
                                            distance: 148, ankleY: 168, steps: 4, lift: 14, bounce: 2)
expect(bareReport.keys == 294 && bareReport.maxError < 1e-7)
expect(bare.bones[wi].anim.rotation == originalRotation && bare.bones[fi] == original.bones[fi])
print("PASS 120 fps + 30000/1001, spliced curves, unselected acting/camera, offset joints, mirrored moving parent", count)

// A rejection never edits the source even if failure occurs at the last frame.
rejected(output, spec)
var occupied = original
occupied.bones[ni].anim.rotation.setKey(time: 2, value: 60)
rejected(occupied, spec)
var bad = spec
bad.distance = .nan; rejected(original, bad)
bad = spec; bad.ankleY = 179; rejected(original, bad)
bad = spec; bad.distance = 500; rejected(original, bad)
bad = spec; bad.first = -1; rejected(original, bad)
bad = spec; bad.last = Int.max; rejected(original, bad)
bad = spec; bad.steps = Int.max; rejected(original, bad)
bad = spec; bad.overlap = -0.5; rejected(original, bad)
bad = spec; bad.overlap = -0.2; bad.steps = 1; bad.distance = 40; rejected(original, bad)
bad = spec; bad.nearShin = far; rejected(original, bad)
bad = spec; bad.nearFoot = farFoot; rejected(original, bad)
bad = spec; bad.nearArm = far; rejected(original, bad)
bad = spec; bad.root = nearArm; rejected(original, bad)
bad = spec; bad.farShin = UUID(); rejected(original, bad)
var locked = original
locked.bones[ni].anim.rotation.muted = true
rejected(locked, spec)
locked = original; locked.bones[ni].constraints = .init(minDeg: 0, maxDeg: 1)
rejected(locked, spec)
locked = original; locked.bones[ni].ikLocked = true
rejected(locked, spec)
locked = original; locked.bones[ni].anim.x.defaultValue = 10
rejected(locked, spec)
locked = original; locked.bones[wi].anim.scaleX.defaultValue = 1.25
rejected(locked, spec)
locked = original; locked.bones[fi].head = .zero
rejected(locked, spec)
locked = original; locked.bones[fi].dynamics = BoneDynamics()
rejected(locked, spec)
locked = original; locked.bones[fi].anim.rotation.modifier = .oscillate
rejected(locked, spec)
locked = original
let target = Bone(name: "Live handle", head: Vec2(130, 169), isIKTarget: true)
locked.bones.append(target); locked.bones[ni].ikTargetID = target.id
rejected(locked, spec)
var hidden = original
let other = Bone(name: "Dormant")
hidden.bones.append(other)
let group = try hidden.addRigSet(name: "Pair", roots: [walker, other.id])
try hidden.setRigFacing(group: group, root: walker, facing: .front)
rejected(hidden, spec)
try hidden.setRigFacing(group: group, root: walker, facing: .right)
try hidden.switchRig(id: group, rootID: other.id, at: 2)
rejected(hidden, spec)
print("PASS 26 atomic rejection cases; total gait checks", count)
