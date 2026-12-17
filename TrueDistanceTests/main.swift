import Foundation

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let centre = Vec2(192, 108)
let metres = 20 * tan(Double.pi / 6) / 384
var checks = 0
func check(_ value: Bool, _ name: String, line: Int = #line) {
    precondition(value, "line \(line): \(name)")
    checks += 1
}
func plate(_ name: String, _ fill: String, z: Double, x: Double, order: Int) -> Layer {
    let box = Rect(minX: 5, minY: 6, maxX: 379, maxY: 210)
    let art = VectorArt(shapes: [VectorShape(fillHex: fill, commands: Shapes.rect(box))])
    var layer = Layer(name: name, kind: .vector, order: order, art: art, pivot: Vec2(x, 108), bounds: box)
    layer.planeDistance = z
    return layer
}

func stack(_ pose: Pose) -> (DepthPlanes.Stack,[Layer]) {
    let order = pose.project.renderOrder
    let spans = try! GroupCompositeEdit.spans(pose.project, order:order)
    return (DepthPlanes.Stack(depth:pose.depthPlanes!, order:order, spans:spans), order)
}

func painted(_ pose: Pose) -> [String] {
    let (layout, order) = stack(pose)
    return layout.flattened(in:pose.depthPlanes!).flatMap { order[$0].map(\.name) }
}

func snapshot(_ p: Project, _ name: String, frames: [Int] = [0, 12, 13, 24]) throws {
    let archive = folder.appendingPathComponent(name + ".animuse-pack")
    try ProjectPack.save(p, audioURL:nil, to:archive)
    let opened = try ProjectPack.load(Data(contentsOf:archive)).0
    check(p == opened, "reopened \(name)")
    let html = HTMExport.encode(project:opened, audio:nil, options:.init(fps:p.fps))
    check(!html.isEmpty, "HTML \(name)")
    let expectedMode = p.camera.multiplane?.trueDistanceSort == true || p.layers.contains { $0.childPlaneOrder != nil || $0.planeTravel != nil }
    check(html.contains("\"sortRows\":") == expectedMode, "player mode")
    try Data(html.utf8).write(to:folder.appendingPathComponent(name + ".html"))
    for frame in frames {
        let svg = try StandaloneSVG.encode(opened,time:Double(frame) / Double(p.fps))
        try svg.write(to:folder.appendingPathComponent("\(name)-\(frame).svg"))
    }
}

var red = plate("红", "#FF0000", z:9.9, x:292, order:1)
red.anim.x.setKey(time:0, value:0, easing:.linear)
red.anim.x.setKey(time:1, value:-100, easing:.linear)
let blue = plate("蓝", "#0000FF", z:10, x:192, order:2)
var base = Project(name:"多平面 · 真实距离")
base.layers = [red,blue]
base.canvasWidth = 384; base.canvasHeight = 216; base.fps = 24; base.duration = 1.25
base.camera.multiplane = MultiplaneCamera(aperture:0, perspective:0)
let legacy = try JSONEncoder().encode(base)
check(!String(decoding:legacy, as:UTF8.self).contains("trueDistanceSort"), "legacy missing field")
check(try ProjectFile.decode(legacy) == base, "legacy decoder")
check(painted(Pose(project:base,time:0)) == ["蓝","红"], "baseline Z")
try snapshot(base, "legacy")

var history = History()
history.record(current:base,time:0,label:"真实距离")
var test = base
MultiplaneEdit.sortByDistance(true).apply(to:&test, at:0)
check(test.camera.multiplane?.trueDistanceSort == true, "native preference")
let undone = history.undo(current:test,time:0)!.0
check(undone == base && history.redo(current:undone,time:0)?.0 == test, "undo/redo")
var defocused = test
defocused.camera.multiplane?.aperture = 24
defocused.camera.multiplane?.perspective = 1
defocused.layers[0].planeDistance = 5
defocused.layers[0].pivot = Vec2(580,108)
let nearPose = Pose(project:defocused,time:0)
MultiplaneEdit.sortByDistance(false).apply(to:&defocused,at:0)
let nearZ = Pose(project:defocused,time:0)
check(nearPose.depthPlanes!.orderDistance(red.id) > 10, "origin remains behind")
check(nearPose.depthPlanes![red.id]!.sigma > 0 &&
      nearPose.depthPlanes![red.id]!.sigma == nearZ.depthPlanes![red.id]!.sigma, "physical sigma")
check(nearPose.layerTransform == nearZ.layerTransform, "physical magnification")
var paused = test
MultiplaneEdit.enable(false).apply(to:&paused,at:0)
check(Pose(project:paused,time:0).depthPlanes == nil, "disable")
MultiplaneEdit.enable(true).apply(to:&paused,at:0)
check(paused == test, "preference survives disable")

// Exercise actual chat parser and native prepared transaction, not a second
// implementation of the renderer or a command-name census.
for (prompt, start, expected) in [("按真实距离排序",base,test), ("图层按深度排序",test,base),
                                  ("多平面按真实距离排序",base,test)] {
    check(StudioActions.isSetupRequest(prompt), "dispatch \(prompt)")
    guard let plan = StudioPhrases.plan(prompt) else { fatalError(prompt) }
    check(plan.actions.count == 1 && plan.actions[0].preset == "multiplane", "route \(prompt)")
    let stage = PreparedPlan(plan,project:start,at:0)
    check(stage.failure == nil && stage.editedProject == expected && stage.effects.isEmpty, "apply \(prompt)")
}
let context = PlannerContext(project:test)
let localBrief = StudioDeviceBrief.make(prompt:"按真实距离排序",context:context)?.instructions ?? ""
check(localBrief.contains("multiplane:") && localBrief.contains("distance|depth|authored|inherit"), "device contract")
check(CloudPlanner.systemPrompt(context:context).contains("distance|depth|authored|inherit"), "cloud contract")
for invalid in ["unknown","distance","depth"] {
    var spec = ActionSpec()
    spec.preset = "multiplane"; spec.shape = invalid; spec.value = invalid == "unknown" ? 0 : 1
    var plan = PlanSpec(); plan.actions = [spec]
    let stage = PreparedPlan(plan,project:base,at:0)
    check(stage.failure != nil && stage.editedProject == nil, "reject invalid \(invalid)")
}

for pinhole in [false,true] {
    var p = test, zOnly = base
    if pinhole {
        try Camera3DEdit.enable(true).apply(to:&p,at:0)
        try Camera3DEdit.enable(true).apply(to:&zOnly,at:0)
    }
    for frame in Array(0...29) + [20,2,24,0,13,12] {
        let time = Double(frame) / 24
        let pose = Pose(project:p,time:time), depth = pose.depthPlanes!
        let original = Pose(project:zOnly,time:time)
        let x = 100 * max(0,1-time) * metres
        let d = sqrt(x*x + 9.9*9.9)
        check(abs(depth.orderDistance(red.id)-d) < 1e-8, "world origin \(frame)")
        check(abs(depth.orderDistance(blue.id)-10) < 1e-8, "centred")
        let backToFront = d > 10 ? ["红","蓝"] : ["蓝","红"]
        check(painted(pose) == backToFront, "frame order \(frame)")
        check(painted(original) == ["蓝","红"], "preserve Z")
        check(depth[red.id]?.distance == 9.9 && depth[red.id]?.sigma == original.depthPlanes?[red.id]?.sigma, "optical depth")
        check(pose.layerTransform == original.layerTransform, "no projection drift")
        let bands = depth.bands(in:p.renderOrder, pixelScale:1, visible:{_ in true})
        check(bands.map { p.renderOrder[$0.range.lowerBound].name } == backToFront, "bands")
        if pinhole {
            let front = d > 10 ? blue.id : red.id
            check(pose.perspectiveLayer(at:centre,in:p) == front, "pick foremost")
        }
    }
    try snapshot(p,pinhole ? "perspective" : "parallel")

    // A coplanar pair needs two slots even at the tie; camera motion and
    // per-eye offsets reverse order without a Z or lens change.
    var pair = p
    pair.layers = [plate("左","#FF0000",z:10,x:152,order:1),
                   plate("右","#0000FF",z:10,x:232,order:2)]
    let tied = Pose(project:pair,time:0)
    check(stack(tied).0.parts.count == 2 && painted(tied) == ["左","右"], "tie")
    try StereoEdit.set(baselineMM:100, convergenceM:10, layout:.pair, swapEyes:false).apply(to:&pair)
    check(painted(Pose(project:try pair.stereoView(.left),time:0)) == ["右","左"], "left eye")
    check(painted(Pose(project:try pair.stereoView(.right),time:0)) == ["左","右"], "right eye")
    pair.camera.x.setKey(time:0,value:170,easing:.linear)
    pair.camera.x.setKey(time:1,value:214,easing:.linear)
    pair.camera.y.setKey(time:0,value:108)
    check(painted(Pose(project:pair,time:0)) == ["右","左"], "pan left")
    check(painted(Pose(project:pair,time:1)) == ["左","右"], "pan right")
    try snapshot(pair,pinhole ? "pan3D" : "pan")

    // The folder's own origin is closer than green. Its children are farther
    // than green, yet should only compete against one another.
    var grouped = p
    var group = Layer(name:"组",kind:.group,order:2,pivot:centre)
    group.childIDs = [red.id,blue.id]; group.planeDistance = 9.5
    grouped.layers[0].parentID=group.id; grouped.layers[1].parentID=group.id
    grouped.layers.append(group)
    grouped.layers.append(plate("绿","#00FF00",z:9.8,x:192,order:3))
    try GroupCompositeEdit.apply(target:group.id,isolate:true,blend:.normal,opacity:1,at:0,in:&grouped)
    check(painted(Pose(project:grouped,time:0)) == ["绿","红","蓝"], "isolated start")
    check(painted(Pose(project:grouped,time:1)) == ["绿","蓝","红"], "isolated end")
    try snapshot(grouped,pinhole ? "group3D" : "group")
    // Per-folder settings never pull a child out of its stacking context.
    var local = grouped
    MultiplaneEdit.sortByDistance(false).apply(to:&local,at:0)
    let original = local
    func command(_ phrase:String, in scene:Project) -> Project? {
        guard let plan = StudioPhrases.plan(phrase), plan.actions.count == 1 else { return nil }
        return PreparedPlan(plan,project:scene,at:0).editedProject
    }
    check(command("合成组 红 按真实距离排序",in:local) == nil, "not a folder")
    MultiplaneEdit.sortChildren(group.id,.distance).apply(to:&local,at:0)
    check(command("合成组 组 按真实距离排序",in:original) == local, "group chat")
    check(command("合成组 组 跟随工程排序",in:local) == original, "group inherit")
    check(painted(Pose(project:local,time:0)) == ["绿","红","蓝"], "local distance only")
    check(painted(Pose(project:local,time:1)) == ["绿","蓝","红"], "local distance animated")
    try snapshot(local,pinhole ? "local3D" : "local")
    let inZ = command("合成组 组 按深度排序",in:grouped)!
    check(painted(Pose(project:inZ,time:0)) == ["绿","蓝","红"], "folder Z beats project distance")
    try snapshot(inZ,pinhole ? "byZ3D" : "byZ")
    let inOrder = command("合成组 组 按图层顺序排序",in:grouped)!
    check(painted(Pose(project:inOrder,time:1)) == ["绿","红","蓝"], "authored beats animated")
    try snapshot(inOrder,pinhole ? "authored3D" : "authored")
    try GroupCompositeEdit.apply(target:group.id,isolate:false,blend:.normal,opacity:nil,at:0,in:&local)
    check(local.layers[2].childPlaneOrder == nil, "release removes override")
    check(command("合成组 组 按真实距离排序",in:local) == nil, "pass-through can't own a slot")

    grouped.layers[2].anim.y.setKey(time:0,value:150)
    let moved = Pose(project:grouped,time:0)
    check(abs(moved.depthPlanes!.orderDistance(blue.id)-hypot(10,150*metres)) < 1e-8, "parent affects child")
    check(painted(moved).last == "绿", "folder uses its own animated pivot")
}

var orbit = test
try Camera3DEdit.enable(true).apply(to:&orbit,at:0)
try Camera3DEdit.key(.orbitYaw, 30).apply(to:&orbit,at:0)
try Camera3DEdit.key(.dolly, 1).apply(to:&orbit,at:0)
let angled = Pose(project:orbit,time:0).depthPlanes!
check(abs(angled.orderDistance(red.id)-hypot(100*metres+4.5,9*cos(.pi/6)-0.1)) < 1e-8, "orbit and dolly move the eye")
try Camera3DEdit.key(.yaw, -10).apply(to:&orbit,at:0)
try Camera3DEdit.key(.fov, 45).apply(to:&orbit,at:0)
check(abs(Pose(project:orbit,time:0).depthPlanes!.orderDistance(red.id)-angled.orderDistance(red.id)) < 1e-8, "orientation and zoom do not move the eye")
// One authored layer actually moves through another sheet. The old static
// fixture above is unchanged. Test depth, tie-breaking, projection and
// re-opened SVG/HTML seek order without using the motion curve as oracle.
do {
    check(!String(decoding:legacy,as:UTF8.self).contains("planeTravel"),"no legacy movement field")
    var clean = base
    clean.layers[0].anim = LayerAnimation()
    clean.layers[0].planeDistance = 14
    clean.camera.multiplane?.perspective = 1
    let phrase = "图层纵深 红 第0至24帧 到6米"
    check(StudioActions.isSetupRequest(phrase),"depth command routing")
    let plan = StudioPhrases.plan(phrase)!
    check(plan.actions.count == 1 && plan.actions.first?.shape == "travel","depth action")
    let move = PreparedPlan(plan,project:clean,at:0.25)
    guard let moving = move.editedProject else { fatalError(move.failure ?? "no plane travel") }
    let z = moving.layers[0].planeTravel!
    check(z.keys.map(\.time) == [0,1] && z.keys.map(\.value) == [14,6],"absolute pair")
    var restored = moving
    try PlaneTravelEdit.remove(red.id,in:&restored)
    check(restored == clean,"restoration")
    let remove = StudioPhrases.plan("移除图层纵深 红")!
    check(PreparedPlan(remove,project:moving,at:0).editedProject == clean,"explicit removal")
    check(PreparedPlan(plan,project:moving,at:0).editedProject == nil,"no silent overwrite")
    let bad = StudioPhrases.plan("图层 红 深度设为 8 米")!
    check(PreparedPlan(bad,project:moving,at:0).editedProject == nil,"no base write underneath")
    check(StudioActions.checkedModelPlan(bad,prompt:phrase).actions.isEmpty,"no static downgrade")
    check(StudioActions.checkedModelPlan(plan,prompt:"检查图层").actions.isEmpty,"not inferred")
    check(StudioActions.checkedModelPlan(plan,prompt:"图层纵深 红 第0至23帧 到6米").actions.isEmpty,"no frame substitution")
    var invalid = moving
    invalid.layers[0].planeTravel?.keys[1].easing = .easeOut
    check((try? ProjectFile.validate(invalid)) == nil,"reject unsupported curve")
    invalid = moving
    invalid.layers[1].maskLayerID = red.id
    check((try? ProjectFile.validate(invalid)) == nil,"reject travelling matte")
    var invisible = moving
    MultiplaneEdit.enable(false).apply(to:&invisible,at:0)
    check(Pose(project:invisible,time:1).depthPlanes == nil && invisible.layers[0].planeTravel == z,"lens pause")
    MultiplaneEdit.enable(true).apply(to:&invisible,at:0)
    check(invisible == moving,"lens resume")
    for pinhole in [false,true] {
        var p = moving
        if pinhole { try Camera3DEdit.enable(true).apply(to:&p,at:0) }
        for f in Array(0..<30) + [24,0,13,12,11,14,0] {
            let t = p.frameClock.seconds(f)
            let pose = Pose(project:p,time:t), depth = pose.depthPlanes!
            let expected = 14.0 - Double(min(f,24))/3
            check(abs(depth[red.id]!.distance-expected) < 1e-9,"plane position")
            check(depth[blue.id]!.distance == 10,"stationary neighbour")
            check(depth.ranges(in:p.renderOrder).count == 2,"persistent independent passes at tie")
            check(painted(pose) == (f <= 12 ? ["红","蓝"] : ["蓝","红"]),"depth crossing")
            if pinhole {
                check(abs(depth[red.id]!.pinhole!.signedDistance-expected) < 1e-9,"pinhole depth")
                check(pose.perspectiveLayer(at:centre,in:p) == (f <= 12 ? blue.id : red.id),"crossing hit")
            } else {
                check(abs(depth[red.id]!.magnification-10/expected) < 1e-9,"perspective scale")
            }
        }
        try snapshot(p,pinhole ? "travel3D" : "travel")
    }
    // Moving behind -> in front -> behind with an exact return to the
    // static depth must retain the interior key, not collapse to static.
    var turn = moving
    let add = "图层纵深 红 第12帧 加键到6米"
    let change = "图层纵深 红 第24帧 改键到14米"
    let drop = "图层纵深 红 第12帧 删键"
    for (text,kind) in [(add,"addStop"),(change,"editStop")] {
        let exact = StudioPhrases.plan(text)!
        check(exact.actions.first?.shape == kind,"stop command")
        let wrong = kind == "editStop" ? add : change
        check(StudioActions.checkedModelPlan(exact,prompt:wrong).actions.isEmpty,"no operation drift")
        let proposal = PreparedPlan(exact,project:turn,at:0.1)
        guard let next = proposal.editedProject else { fatalError(proposal.failure ?? "no key") }
        let command = exact.actions[0]
        check(StudioPlaneTravel.verifiesStop(command,before:turn,after:next),"verified changed key")
        var altered = next
        altered.layers[0].planeTravel?.keys[0].id = UUID()
        check(!StudioPlaneTravel.verifiesStop(command,before:turn,after:altered),"reject neighbor reidentification")
        altered = next
        altered.layers[1].visible.toggle()
        check(!StudioPlaneTravel.verifiesStop(command,before:turn,after:altered),"reject collateral edit")
        turn = next
        check(turn.layers[0].planeTravel!.keys.first?.id == z.keys[0].id &&
              turn.layers[0].planeTravel!.keys.last?.id == z.keys[1].id,"endpoint identities")
        check(PreparedPlan(exact,project:turn,at:0.1).editedProject == nil,"no upsert/no-op")
    }
    check(turn.layers[0].planeTravel!.keys.map(\.value) == [14,6,14],"through and back")
    check(PreparedPlan(StudioPhrases.plan(drop)!,project:turn,at:0).editedProject == nil,"no static collapse")
    for pinhole in [false,true] {
        var p = turn
        if pinhole { try Camera3DEdit.enable(true).apply(to:&p,at:0) }
        for f in 0..<30 {
            let pose = Pose(project:p,time:p.frameClock.seconds(f))
            let expected = 6.0 + Double(min(12,abs(f-12))) * 2.0/3.0
            check(abs(pose.depthPlanes![red.id]!.distance-expected)<1e-8,"return depth")
            if f != 6 && f != 18 {
                check(painted(pose) == ((7...17).contains(f) ? ["蓝","红"] : ["红","蓝"]),"two crossings")
            }
        }
        try snapshot(p,pinhole ? "return3D" : "return")
    }
    let middle = turn.layers[0].planeTravel!.keys[1].id
    try PlaneTravelEdit.edit(red.id,frame:12,change:.update(8),in:&turn)
    check(turn.layers[0].planeTravel!.keys[1].id == middle,"edit identity")
    try PlaneTravelEdit.edit(red.id,frame:28,change:.insert(3),in:&turn)
    check(turn.planeDistance(for:red.id,at:turn.frameClock.seconds(29)) == 3,"tail hold")
    try PlaneTravelEdit.edit(red.id,frame:12,change:.remove,in:&turn)
    check(turn.layers[0].planeTravel!.keys.map(\.value) == [14,14,3],"hold retained")
    var crowded = moving
    for f in 1...14 { try PlaneTravelEdit.edit(red.id,frame:f,change:.insert(Double(f)+2),in:&crowded) }
    let full = crowded
    check((try? PlaneTravelEdit.edit(red.id,frame:15,change:.insert(16),in:&crowded)) == nil &&
          full == crowded,"seventeenth rejected atomically")
    var malformed = moving
    var duplicate = z.keys[1]; duplicate.time = 0.5
    malformed.layers[0].planeTravel?.keys.insert(duplicate,at:1)
    check((try? ProjectFile.validate(malformed)) == nil,"duplicate key id")
    let badStops:[(Int,PlaneTravelEdit.StopChange)] = [
        (0,.update(9)),(0,.remove),(24,.remove),(1,.update(9)),(1,.remove),
        (24,.insert(9)),(30,.insert(8)),(1,.insert(.nan)),(1,.insert(101))]
    for (f,op) in badStops {
        var denied = moving
        check((try? PlaneTravelEdit.edit(red.id,frame:f,change:op,in:&denied)) == nil &&
              denied == moving,"blocked key edit")
    }
    var shifted = moving
    shifted.layers[0].planeTravel?.keys[1].time = 1.000000001
    let originalShift = shifted
    let near:[PlaneTravelEdit.StopChange] = [.insert(4),.update(4),.remove]
    for op in near {
        check((try? PlaneTravelEdit.edit(red.id,frame:24,change:op,in:&shifted)) == nil &&
              originalShift == shifted,"no nearest-key mutation or duplicate")
    }
    // Host retime splits Z at both speed boundaries, preserving the old
    // source-time function and IDs everywhere including subframes.
    var rate = ActionSpec(); rate.preset = "retime"; rate.from = 0.25; rate.to = 0.75; rate.value = 2
    var block = PlanSpec(); block.actions = [rate]
    let split = PreparedPlan(block,project:moving,at:0).editedProject!
    let newZ = split.layers[0].planeTravel!
    check(newZ.keys.map(\.time) == [0,0.25,0.5,0.75],"speed boundaries")
    check(newZ.keys.map(\.value) == [14,12,8,6] && newZ.keys[0].id == z.keys[0].id &&
          newZ.keys[3].id == z.keys[1].id,"split identity and values")
    for i in 0...480 {
        let source = Double(i)/480
        let t = source < 0.25 ? source : (source > 0.75 ? source-0.25 : 0.25 + (source-0.25)/2)
        check(abs(newZ.value(at:t)-(14-8*source)) < 1e-9,"subframe speed equivalence")
    }
    check(PreparedPlan(block,project:full,at:0).editedProject == nil,"over-budget split refused")

    var coplanar = clean
    coplanar.layers[0].planeDistance = nil
    try PlaneTravelEdit.write(red.id,first:6,last:18,destination:4,in:&coplanar)
    check(Pose(project:coplanar,time:0).depthPlanes!.ranges(in:coplanar.renderOrder).count == 2,"coplanar start")
    check(painted(Pose(project:coplanar,time:0)) == ["红","蓝"],"initial tie")
    check(painted(Pose(project:coplanar,time:0.5)) == ["蓝","红"],"after tie")
    var withFocus = coplanar
    withFocus.camera.multiplane?.aperture = 10
    MultiplaneEdit.pull(red.id).apply(to:&withFocus,at:0)
    check(withFocus.camera.multiplane?.focusDistance(at:1) == 4,"focus pulls to moving endpoint")
    check(Pose(project:withFocus,time:1).depthPlanes?[red.id]?.sigma == 0,"arrival sharp")
    try PlaneTravelEdit.remove(red.id,in:&coplanar)
    check(coplanar.layers[0].planeDistance == nil,"inheritance restored")
    var ntsc = clean
    try ntsc.setFrameRate(numerator:30000,denominator:1001)
    let clock = ntsc.frameClock
    try PlaneTravelEdit.write(red.id,first:2,last:26,destination:6,in:&ntsc)
    check(ntsc.layers[0].planeTravel!.keys.map(\.time) == [clock.seconds(2),clock.seconds(26)],"rational timing")
    check(abs(ntsc.planeDistance(for:red.id,at:clock.seconds(14))-10) < 1e-9,"rational midpoint")
    check(abs(ntsc.planeDistance(for:red.id,at:clock.seconds(2)+0.5*clock.seconds(1))-(14-1.0/6)) < 1e-8,"subframe")
    let beforeSplice = ntsc
    check((try? TimelineRipple.apply(atFrame:8,frames:3,in:&ntsc)) == nil && ntsc == beforeSplice,"no slicing")
    try TimelineRipple.apply(atFrame:0,frames:3,in:&ntsc)
    check(ntsc.layers[0].planeTravel!.keys.map(\.time) == [clock.seconds(5),clock.seconds(29)],"rational ripple")
    check(ntsc.layers[0].planeTravel!.keys.map(\.id) == beforeSplice.layers[0].planeTravel!.keys.map(\.id),"ripple identity")
    let invalidMoves:[(Int,Int,Double)] = [(0,30,7),(1,1,7),(-1,15,7),(0,12,14),(0,12,1.9),(1,2,.nan)]
    for (a,b,d) in invalidMoves {
        var denied = clean
        check((try? PlaneTravelEdit.write(red.id,first:a,last:b,destination:d,in:&denied)) == nil &&
              denied == clean,"atomic rejection")
    }
}
print("PASS true-distance sorting: \(checks) checks, native pose, transactional AI, reopened projects, SVG + HTML")
