var checks = 0
func check(_ condition: Bool, _ message: String = "", line: Int = #line) {
    guard condition else { fatalError("PortableActionTests \(line): \(message)") }
    checks += 1
}
func near(_ a: Double, _ b: Double, line: Int = #line) {
    check(abs(a-b) < 1e-6, "got \(a), expected \(b)", line: line)
}
func reject(_ perform: () throws -> Void, line: Int = #line) {
    do { try perform(); fatalError("Expected rejection at line \(line)") }
    catch { checks += 1 }
}
func fixture(proportion: Double, reverse: Bool, source: Bool) -> (Project, Bone, Bone, Layer, Layer, Layer) {
    var p = Project(name: source ? "动作来源" : "长臂角色")
    p.duration = 5; p.fps = 30
    p.canvasWidth = 640; p.canvasHeight = 360
    p.backgroundHex = "#101820"
    let torso = Bone(name: "演员", head: Vec2(200,200), length: 80 * proportion, restAngle: source ? 0 : 20)
    var arm = Bone(name: "手臂", parentID: torso.id, head: Vec2(50 * proportion,0), length: 30 * proportion, restAngle: source ? 0 : -10)
    var face = Layer(name: "眉眼", kind: .switchLayer, order: 2)
    func artwork(_ name: String, _ shapes: [VectorShape], order: Int,
                 parent: UUID? = nil, bone: UUID? = nil) -> Layer {
        let art = VectorArt(shapes: shapes)
        return Layer(name: name, kind: .vector, parentID: parent, order: order, art: art, bounds: art.bounds,
                     boundBoneIDs: bone.map { [$0] } ?? [], bindingMode: .rigid)
    }
    let open = artwork("睁", [VectorShape(fillHex: "#76E2CF", commands: Shapes.circle(center: Vec2(448,154), r: 18)),
                           VectorShape(fillHex: "#76E2CF", commands: Shapes.circle(center: Vec2(516,154), r: 18))],
                       order: 3, parent: face.id)
    let close = artwork("闭", [VectorShape(fillHex: "#FFB266", commands: Shapes.roundedRect(Rect(center: Vec2(448,154), size: Vec2(36,8)), radius: 4)),
                            VectorShape(fillHex: "#FFB266", commands: Shapes.roundedRect(Rect(center: Vec2(516,154), size: Vec2(36,8)), radius: 4))],
                        order: 4, parent: face.id)
    let plate = artwork("舞台", [
        VectorShape(fillHex: "#20343E", strokeHex: "#355462", strokeWidth: 2, commands: Shapes.roundedRect(Rect(center: Vec2(256,181), size: Vec2(342,252)), radius: 24)),
        VectorShape(fillHex: "#253744", strokeHex: "#3E5868", strokeWidth: 2, commands: Shapes.roundedRect(Rect(center: Vec2(482,154), size: Vec2(150,100)), radius: 24)),
        VectorShape(fillHex: "#76A2A7", commands: Shapes.circle(center: Vec2(200,200), r: 22)),
        VectorShape(fillHex: "#324B55", commands: Shapes.circle(center: Vec2(200,200), r: 10))
    ], order: 0)
    let joint = Vec2(200 + 50 * proportion * cos(torso.restAngle * .pi / 180),
                     200 + 50 * proportion * sin(torso.restAngle * .pi / 180))
    let end = joint + Vec2(cos((torso.restAngle + arm.restAngle) * .pi / 180),
                           sin((torso.restAngle + arm.restAngle) * .pi / 180)) * arm.length
    let sleeve = artwork("测量指针", [
        VectorShape(fillHex: "#54B0C3", commands: Shapes.capsule(from: Vec2(200,200), to: joint, width: 20)),
        VectorShape(fillHex: "#FF725D", commands: Shapes.capsule(from: joint, to: end, width: 14)),
        VectorShape(fillHex: "#FFE9D8", commands: Shapes.circle(center: end, r: 7))
    ], order: 1, bone: arm.id)
    face.childIDs = reverse ? [close.id, open.id] : [open.id, close.id]
    if source {
        arm.anim.x.setKey(time: 0, value: 0, easing: .linear)
        arm.anim.x.setKey(time: 1, value: 12, easing: .linear)
        arm.anim.rotation.setKey(time: 0, value: 0, easing: .bezier, cp1: Vec2(0.42,0), cp2: Vec2(0.58,1))
        arm.anim.rotation.setKey(time: 1, value: 64, easing: .linear)
        face.anim.switchIndex.keys = [Keyframe(time: 0.5, value: 1)]
    }
    p.bones = [torso,arm]; p.layers = [face,open,close,plate,sleeve]
    return (p, torso, arm, face, open, close)
}
let (source, _, sourceArm, sourceFace, _, _) = fixture(proportion: 1, reverse: false, source: true)
let (host, root, arm, face, opened, closed) = fixture(proportion: 2, reverse: true, source: false)
let original = ActionLibrary.save(source, name: "眨眼与招手", from: 0, to: 1)
let bytes = try PortableAction.export(original, from: source)
let secondBytes = try PortableAction.export(original, from: source)
check(bytes == secondBytes, "nondeterministic serialization of same packet")
let contents = String(decoding: bytes, as: UTF8.self)
check(!contents.contains(sourceArm.id.uuidString) && !contents.contains(sourceFace.id.uuidString))
check(!contents.contains(source.name) && !contents.contains("asset"))
let preview = try PortableAction.prepare(bytes, in: host, scaleTranslations: true)
check(preview.targets == ["骨骼 · 演员 / 手臂", "图层 · 眉眼"])
check(preview.action.id != original.id)
check(preview.action.bones[arm.id]!.rotation.keys[0].id != original.bones[sourceArm.id]!.rotation.keys[0].id)
check(preview.action.bones[arm.id]!.rotation.keys[0].cp1 == original.bones[sourceArm.id]!.rotation.keys[0].cp1)
near(preview.action.bones[arm.id]!.x.value(at: 1), 24)
let unscaled = try PortableAction.prepare(bytes, in: host, scaleTranslations: false)
near(unscaled.action.bones[arm.id]!.x.value(at: 1), 12)

let vm = AppModel()
vm.project = host
try vm.installPortableAction(preview, name: "长臂表演")
check(vm.project.actionList.count == 1 && vm.project.actionList[0].name == "长臂表演")
check(vm.project.bones == host.bones && vm.project.layers == host.layers)
check(vm.history.undoStack.count == 1 && vm.pauses == 1 && vm.revisions == 1)
let stored = vm.project
reject { try vm.installPortableAction(preview, name: "第二次") }
let duplicate = try PortableAction.prepare(bytes, in: stored, scaleTranslations: true)
reject { try vm.installPortableAction(duplicate, name: "长臂表演") }
check(vm.project == stored && vm.history.undoStack.count == 1)
try vm.applyActionPlacement(.place(clip: preview.action.id, name: "第二镜", start: 2, duration: 1, weight: 1, repeats: 1))
for frame in 60...90 {
    let t = Double(frame)/30
    let local = t - 2
    let resolved = vm.project.evaluatingActions(at: t)
    near(resolved.bone(arm.id)!.anim.x.value(at: t), 24 * local)
    let posed = Pose(project: vm.project, time: t)
    near(posed.boneWorldAngle(arm) * Angle.rad2deg, root.restAngle + arm.restAngle + original.bones[sourceArm.id]!.rotation.value(at: local))
    check(posed.isVisible(opened) == (frame < 75))
    check(posed.isVisible(closed) == (frame >= 75))
}
check(Pose(project: vm.project, time: 1.99).isVisible(closed))
check(Pose(project: vm.project, time: 3.01).isVisible(closed))
let roundtrip = try ProjectFile.decode(JSONEncoder().encode(vm.project))
check(roundtrip == vm.project)
let unplaced = vm.history.undo(current: vm.project, time: vm.currentTime)!
check(unplaced.0 == stored)
let notImported = vm.history.undo(current: unplaced.0, time: unplaced.1)!
check(notImported.0 == host)

var different = host
different.bones[1].name = "脚"
reject { _ = try PortableAction.prepare(bytes, in: different, scaleTranslations: true) }
different = host
different.bones.append(Bone(name: arm.name, parentID: root.id))
reject { _ = try PortableAction.prepare(bytes, in: different, scaleTranslations: true) }
different = host
different.bones[1].isIKTarget = true
reject { _ = try PortableAction.prepare(bytes, in: different, scaleTranslations: true) }
different = host
different.layers[1].name = "其他"
reject { _ = try PortableAction.prepare(bytes, in: different, scaleTranslations: true) }
different = host
different.bones[0].length = 0
reject { _ = try PortableAction.prepare(bytes, in: different, scaleTranslations: true) }
different = host
different.layers[0].tags.append(CelExposure.rootTag)
reject { _ = try PortableAction.prepare(bytes, in: different, scaleTranslations: true) }
different = host
different.bones[0].length += 5
let staleBase = different
reject { try PortableAction.install(preview, name: "不应写入", in: &different) }
check(different == staleBase)
reject { _ = try PortableAction.prepare(Data(repeating: 1, count: PortableAction.maxBytes+1), in: host, scaleTranslations: true) }
reject { _ = try PortableAction.prepare(Data("{}".utf8), in: host, scaleTranslations: true) }
func tamper(_ f: (inout PortableAction.Packet) -> Void) throws {
    var payload = try JSONDecoder().decode(PortableAction.Packet.self, from: bytes)
    f(&payload)
    _ = try PortableAction.prepare(JSONEncoder().encode(payload), in: host, scaleTranslations: true)
}
reject { try tamper { $0.version = 52 } }
reject { try tamper { $0.bones.append($0.bones[0]) } }
reject { try tamper { $0.layers[0].motion.switchIndex.keys[0].value = 0.1 } }
reject { try tamper { $0.layers[0].motion.switchIndex.keys[0].value = 2 } }
reject { try tamper { $0.layers[0].motion.switchIndex.defaultValue = -1 } }
reject { try tamper { $0.bones[0].motion.x.keys[0].time = 2 } }
reject { try tamper { $0.bones[0].motion.x.keys[0].time = 1 } }
reject { try tamper { $0.bones[0].motion.rotation.keys[0].cp1 = Vec2(-0.2, 0) } }
reject { try tamper { $0.bones[0].parentScale = 0.000_01 } }
reject { try tamper { $0.name = "换行\n命令" } }
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
try bytes.write(to: output.appendingPathComponent("Long-Arm.action.json"))
try JSONEncoder().encode(host).write(to: output.appendingPathComponent("Long-Arm-Blank.animuse"))
try JSONEncoder().encode(vm.project).write(to: output.appendingPathComponent("Long-Arm-Demo.animuse"))
try HTMExport.encode(project: vm.project, audio: nil, options: .init(fps: 30))
    .write(to: output.appendingPathComponent("Long-Arm.html"), atomically: true, encoding: .utf8)
print("PASS PortableAction: \(checks) checks; 31 evaluated poses, retargeted bone length, reversed switches, actual editor install/undo, bounded input.")

// v2 is explicit; the older all-key version remains byte-compatible.
do {
    let start = checks
    var take = original
    var noisy = take.bones[sourceArm.id]!.x
    noisy.modifier = .noise(amplitude:1.25,seed:812)
    noisy.noiseClockOffset = 0.073
    noisy.keys[0].editorialLabel = .green
    take.bones[sourceArm.id]?.x = noisy
    take.bones[sourceArm.id]?.rotation.muted = true
    let raw = try PortableAction.export(take,from:source)
    let packet = try JSONDecoder().decode(PortableAction.Packet.self,from:raw)
    check(packet.version == 2 && packet.bones[0].motion.x == noisy)
    var renamed = host
    renamed.bones[0].name = "同伴"
    renamed.bones[1].name = "前臂"
    renamed.layers[0].name = "眼神"
    reject { _ = try PortableAction.prepare(raw,in:renamed,scaleTranslations:true) }
    let slots = try PortableAction.slots(raw,in:renamed)
    check(slots.count == 2 && slots[0].choices.contains(arm.id) && slots[1].choices.contains(face.id))
    let map = PortableAction.Mapping(bones:[slots[0].path:arm.id],layers:[slots[1].path:face.id])
    let draft = try PortableAction.prepare(raw,in:renamed,scaleTranslations:true,mapping:map)
    let mapped = draft.action.bones[arm.id]!
    check(mapped.x.noiseClockOffset == noisy.noiseClockOffset && mapped.x.keys[0].editorialLabel == .green)
    check(mapped.rotation.isMuted && mapped.x.modifier == .noise(amplitude:2.5,seed:812))
    for frame in 0...120 { near(mapped.x.value(at:Double(frame)/120),2*noisy.value(at:Double(frame)/120)) }
    var wrong = map
    wrong.layers[slots[1].path] = opened.id
    reject { _ = try PortableAction.prepare(raw,in:renamed,scaleTranslations:true,mapping:wrong) }
    wrong = map; wrong.bones[["不应存在"]] = arm.id
    reject { _ = try PortableAction.prepare(raw,in:renamed,scaleTranslations:true,mapping:wrong) }
    var invalid = packet
    invalid.version = 1
    reject { _ = try PortableAction.prepare(JSONEncoder().encode(invalid),in:host,scaleTranslations:true) }
    invalid = packet; invalid.bones[0].motion.x.noiseClockOffset = 1e15
    reject { _ = try PortableAction.prepare(JSONEncoder().encode(invalid),in:host,scaleTranslations:true) }
    invalid = packet; invalid.bones[0].motion.x.modifier = .bounce(decay:-2)
    reject { _ = try PortableAction.prepare(JSONEncoder().encode(invalid),in:host,scaleTranslations:true) }
    let copy = renamed
    try PortableAction.install(draft,name:"招手保真",in:&renamed)
    check(renamed.bones == copy.bones && renamed.layers == copy.layers && renamed.actionList.count == 1)
    try raw.write(to:output.appendingPathComponent("Take-v2.action.json"))
    try ProjectPack.save(renamed,audioURL:nil,to:output.appendingPathComponent("Take-remap.animuse-pack"))
    print("PASS ActionRemap: \(checks-start) checks · v2 modifier + mute, seed phase, scale amplitude, explicit renamed targets and refusal")
}

// An imported switch can remap the held child as well as later keys.
// Converting to an independent mainline copy must retain that early drawing.
do {
    let n = checks
    var copied = stored
    try ActionLibrary.copyKeys(preview.action,to:&copied,at:2)
    let repeated = copied
    try ActionLibrary.copyKeys(preview.action,to:&copied,at:2)
    check(repeated == copied)
    var mismatch = 0
    for frame in 60...90 {
        let time = Double(frame)/30
        let pasted = Pose(project:copied,time:time)
        let linked = Pose(project:vm.project,time:time)
        if pasted.isVisible(opened) != linked.isVisible(opened) { mismatch += 1 }
    }
    print("Switch copy/linked mismatch: \(mismatch)/31 frames")
    do {
        check(mismatch == 0)
        check(copied.layer(face.id)?.anim.switchIndex.defaultValue == 0)
        check(Pose(project:copied,time:1.99).isVisible(closed))
        check(copied.layer(face.id)?.anim.switchIndex.keys.map(\.time) == [2,2.5])
        var prior = source
        prior.layers[0].anim.switchIndex.keys = [Keyframe(time:0.2,value:1),Keyframe(time:0.7,value:0)]
        let cut = try ActionLibrary.capture(prior,name:"眼神",from:0.4,to:0.9)
        check(cut.layers[sourceFace.id]?.switchIndex.defaultValue == 1)
        var clashing = stored
        clashing.layers[0].anim.switchIndex.keys = [Keyframe(time:2.1,value:0)]
        let before = clashing
        reject { try ActionLibrary.copyKeys(preview.action,to:&clashing,at:2) }
        check(before == clashing)
        try ProjectPack.save(copied,audioURL:nil,to:output.appendingPathComponent("Long-Arm-Copy.animuse-pack"))
        try HTMExport.encode(project:copied,audio:nil,options:.init(fps:30))
            .write(to:output.appendingPathComponent("Long-Arm-Copy.html"),atomically:true,encoding:.utf8)
        print("PASS SwitchCopy: \(checks-n) checks · held drawing, scoped insertion, 31-frame parity, rollback")
    }
}

// Cross-project install of a genuine mouth Switch, different child names and
// order. The same named source is used for a live take and editable copy.
do {
    typealias Profile = ActionProfileFixture
    let n = checks
    let directory = output.appendingPathComponent("Profiles",isDirectory:true)
    let studio = AppModel()
    studio.project = Profile.project(source:true)
    try studio.applyActionPlacement(.capture(name:"呼喊",from:0,to:1))
    let motion = try PortableAction.export(studio.project.actionList[0],from:studio.project)
    let host = Profile.project(), target = host.layers[1]
    let blank = try Profile.reopen(host,directory,"Blank")
    check(blank == host)
    try motion.write(to:directory.appendingPathComponent("Voice.action.json"))
    let list = try PortableAction.slots(motion,in:host)
    check(list.count == 1 && list[0].switches == ["vector:张口","vector:闭口","vector:圆口"])
    check(PortableAction.drawingGroups(list,mapping:.init(),in:host).isEmpty)
    let map = Profile.mapping(host)
    let picks = PortableAction.drawingGroups(list,mapping:map,in:host)
    check(picks.count == 1 && picks[0].choices[.vector] == target.childIDs)
    let draft = try PortableAction.prepare(motion,in:host,scaleTranslations:true,mapping:map)
    let hold = draft.action.layers[target.id]!.switchIndex
    check(hold.defaultValue == 2 && hold.keys.map(\.value) == [0,1,0])
    check(draft.targets.contains("换图 · 侧嘴 · 张口 → 大喊"))
    func refuse(_ edit:(inout PortableAction.Mapping)->Void) {
        var attempt = map; edit(&attempt)
        reject { _ = try PortableAction.prepare(motion,in:host,scaleTranslations:true,mapping:attempt) }
    }
    refuse { $0.drawings = [:] }
    refuse { $0.drawings[Profile.sourcePath]?["vector:张口"] = target.childIDs[0] }
    refuse { $0.drawings[Profile.sourcePath]?["vector:闭口"] = host.layers[0].id }
    refuse { $0.drawings[Profile.sourcePath]?["vector:不存在"] = target.childIDs[1] }
    refuse { $0.drawings[["假的父层"]] = [:] }
    var wrongKind = host
    wrongKind.layers[2].kind = .image
    reject { _ = try PortableAction.prepare(motion,in:wrongKind,scaleTranslations:true,mapping:map) }
    let actor = AppModel(); actor.project = blank
    try actor.installPortableAction(draft,name:"侧喊")
    let clip = actor.project.actionList[0], row = TimelineChannel.switchLayer(target.id)
    check(actor.history.undoStack.count == 1 && actor.project.layers == host.layers)
    try actor.applyActionPlacement(.place(clip:clip.id,name:"第一声",start:2,duration:1,weight:1,repeats:1))
    try actor.applyActionPlacement(.copy(clip:clip.id,at:4))
    let first = try Profile.reopen(actor.project,directory,"Native")
    check(first == actor.project)
    let copied = first.layer(target.id)!.anim.switchIndex
    check(copied.defaultValue == 0 && copied.keys.map(\.time) == [4,4.5,4.7,5])
    check(copied.keys.map(\.value) == [2,0,1,0])
    check(Set(copied.keys.map(\.id)).isDisjoint(with:hold.keys.map(\.id)))
    var updated = hold.keys[0]; updated.value = 1
    try actor.applyActionPlacement(.editTrack(clip:clip.id,row:row,edit:.change(updated)))
    let second = try Profile.reopen(actor.project,directory,"NativeEdit")
    check(second == actor.project && second.layer(target.id)!.anim.switchIndex == copied)
    for f in 0...30 {
        for (stage,changed) in [(first,false),(second,true)] {
            check(Profile.visible(stage,frame:60+f) == [Profile.expected(f,revised:changed)],"link \(f) \(changed)")
            check(Profile.visible(stage,frame:120+f) == [Profile.expected(f,revised:false)],"copy \(f) \(changed)")
        }
    }
    for f in [59,91,119,151] { check(Profile.visible(second,frame:f) == ["抿唇"]) }
    check(actor.history.undo(current:second,time:0)?.0 == first)
    check(actor.history.redo(current:first,time:0)?.0 == second)
    var independent = second
    independent.layers[1].anim.switchIndex.keys[0].value = 1
    check(Profile.visible(independent,frame:120) == ["圆唇"] && Profile.visible(independent,frame:60) == ["大喊"])
    check(independent.actionList == second.actionList)
    // If a drawing has its own animated transform, the layer and the Switch
    // are resolved together. A contradictory explicit map must be refused.
    var expressive = Profile.project(source:true)
    expressive.layers[4].anim.y.setKey(time:0,value:5,easing:.linear)
    let childSource = try ActionLibrary.capture(expressive,name:"重音",from:0,to:1)
    let accent = try PortableAction.export(childSource,from:expressive)
    let routed = try PortableAction.prepare(accent,in:host,scaleTranslations:true,mapping:map)
    check(routed.action.layers[target.childIDs[2]]?.y.keys.first?.value == 5)
    var detached = map
    detached.layers[["原嘴","张口"]] = target.childIDs[0]
    reject { _ = try PortableAction.prepare(accent,in:host,scaleTranslations:true,mapping:detached) }
    let local = Profile.project(both:true)
    let current = try ActionLibrary.capture(local,name:"呼喊",from:0,to:1)
    let exact = try PortableAction.retarget(current,in:local,bone:false,sources:["原嘴","张口","闭口","圆口"],
                                            targets:["侧嘴","大喊","抿唇","圆唇"],scaleTranslations:false)
    check(exact.action.layers[local.layers[5].id]?.switchIndex.keys.map(\.value) == [0,1,0])
    reject { _ = try PortableAction.retarget(current,in:local,bone:false,sources:["原嘴","张口"],
                                             targets:["侧嘴","月下"],scaleTranslations:false) }
    let collision = AppModel()
    collision.project = blank
    try collision.installPortableAction(draft,name:"侧喊")
    collision.project.layers[1].anim.switchIndex.keys = [Keyframe(time:4.1,value:0)]
    let pre = collision.project, transactions = collision.history.undoStack.count
    reject { try collision.applyActionPlacement(.copy(clip:clip.id,at:4)) }
    check(collision.project == pre && collision.history.undoStack.count == transactions)
    print("PASS ActionProfile: \(checks-n) checks · named Switch, 31 frames × 2 edits × 2 placements, real controllers, reopening, refusal and undo")
}

// Even a frame-aligned change can be one frame late after subtracting a
// shifted take in floating point: 2.3 - 2.0 < 0.3. Test every cut position.
do {
    let n = checks
    for (num,den) in [(24,1),(30,1),(60,1),(24000,1001),(30000,1001),(60000,1001)] {
        var p = host
        try p.setFrameRate(numerator:num,denominator:den)
        let clock = p.frameClock, span = clock.seconds(p.fps)
        for offset in [2*p.fps,3*p.fps+7] {
            for cut in 1..<p.fps {
                var take = preview.action
                take.duration = span
                take.bones = [:]
                take.layers[face.id]?.switchIndex.keys[0].time = clock.seconds(cut)
                p.actions = [take]
                let start = clock.seconds(offset)
                var linked = p, pasted = p
                try linked.linkAction(clipID:take.id,name:"帧",start:start,duration:span)
                try ActionLibrary.copyKeys(take,to:&pasted,at:start)
                for f in [cut-1,cut,cut+1] {
                    let t = clock.seconds(offset+f)
                    let before = f < cut
                    check(Pose(project:linked,time:t).isVisible(opened) == before,"linked \(num)/\(den) @\(offset)+\(cut),\(f)")
                    check(Pose(project:pasted,time:t).isVisible(opened) == before,"pasted \(num)/\(den) @\(offset)+\(cut),\(f)")
                }
            }
        }
    }
    print("PASS SwitchClock: \(checks-n) checks · every single-frame switch position at six rational/integer rates")
}

// New roots may have renamed intermediate bones and a different scale.
do {
    let n = checks
    var p = Project(name:"异名映射")
    let a = Bone(name:"甲",head:Vec2(80,50),length:50)
    let chest = Bone(name:"胸",parentID:a.id,length:40)
    var wrist = Bone(name:"腕",parentID:chest.id,length:14)
    wrist.anim.x.setKey(time:0,value:8,easing:.linear)
    let b = Bone(name:"乙",head:Vec2(140,150),length:75)
    let upper = Bone(name:"上身",parentID:b.id,length:100)
    let hand = Bone(name:"手",parentID:upper.id,length:23)
    let other = Bone(name:"旁支",parentID:b.id,length:7)
    let wrong = Bone(name:"岔路",parentID:other.id,length:10)
    p.bones = [a,chest,wrist,b,upper,hand,other,wrong]
    let take = try ActionLibrary.capture(p,name:"摆",from:0,to:1)
    let left = ["甲","胸","腕"]
    func move(_ right:[String],scale:Bool = true) throws -> PortableAction.Draft {
        try PortableAction.retarget(take,in:p,bone:true,sources:left,targets:right,scaleTranslations:scale)
    }
    let scaled = try move(["乙","上身","手"]), absolute = try move(["乙","上身","手"],scale:false)
    near(scaled.action.bones[hand.id]!.x.value(at:0),20)
    near(absolute.action.bones[hand.id]!.x.value(at:0),8)
    reject { _ = try move(["乙","上身","岔路"]) }
    reject { _ = try move(["乙","上身","上身"]) }
    reject { _ = try move(["乙","上身","不存在"]) }
    reject { _ = try move(["乙","上身"]) }
    reject { _ = try move(["乙","上身","胸"]) }
    p.bones.append(Bone(name:"手",parentID:other.id))
    reject { _ = try move(["乙","上身","手"]) }
    print("PASS ActionBranches: \(checks-n) checks · nested renamed arms, scale 2.5×, ambiguous/missing/wrong-parent refusal")
}

// Exercise all four modifier types in the exchanged file itself, not merely
// in the in-memory clip. Compare values in the rescaled receiving skeleton.
do {
    let n = checks
    var take = original, motion = take.bones[sourceArm.id]!
    let head = motion.x
    motion.x.modifier = .noise(amplitude:0.75,seed:77)
    motion.x.noiseClockOffset = 0.023
    motion.y = head
    motion.y.modifier = .bounce(decay:0.6)
    motion.rotation.modifier = .oscillate
    motion.scaleX = head
    motion.scaleX.keys[0].value = 1
    motion.scaleX.keys[1].value = 2
    motion.scaleX.modifier = .smooth
    motion.scaleY = head
    motion.scaleY.muted = true
    take.bones[sourceArm.id] = motion
    var host = host
    host.layers[1].name = "视:线/上"
    let packet = try PortableAction.export(take,from:source)
    let map = PortableAction.Mapping(drawings:[["眉眼"]:["vector:睁":opened.id]])
    let decoded = try PortableAction.prepare(packet,in:host,scaleTranslations:true,mapping:map)
    let result = decoded.action.bones[arm.id]!
    check(result.x.modifier == .noise(amplitude:1.5,seed:77) && result.x.noiseClockOffset == 0.023)
    check(result.y.modifier == .bounce(decay:0.6) && result.rotation.modifier == .oscillate)
    check(result.scaleX.modifier == .smooth && result.scaleY.isMuted)
    let mapped = try PortableAction.export(decoded.action,from:host)
    let confirmation = try PortableAction.prepare(mapped,in:host,scaleTranslations:true)
    check(confirmation.action.layers[face.id]?.switchIndex.defaultValue == 1)
    check(confirmation.action.layers[face.id]?.switchIndex.keys.first?.value == 0)
    for step in 0...90 {
        let t = Double(step)/30
        near(result.x.value(at:t),2*motion.x.value(at:t))
        near(result.y.value(at:t),2*motion.y.value(at:t))
        near(result.rotation.value(at:t),motion.rotation.value(at:t))
        near(result.scaleX.value(at:t),motion.scaleX.value(at:t))
        near(result.scaleY.value(at:t),motion.scaleY.value(at:t))
    }
    print("PASS ActionV2: \(checks-n) checks · four serialized modifiers, 91 samples, mute, colon/slash drawing names and re-export")
}
