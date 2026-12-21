
var checks = 0
func check(_ ok: Bool, _ message: String = "", line: Int = #line) {
    if !ok { fatalError("RigGraph \(line): \(message)") }
    checks += 1
}
func reject(_ edit: () throws -> Void, line: Int = #line) {
    do { try edit(); fatalError("Unexpected success at \(line)") }
    catch { checks += 1 }
}
func close(_ actual: Vec2, _ expected: Vec2, _ tolerance: Double = 0.00001, line: Int = #line) {
    check(actual.distance(to: expected) < tolerance, "\(actual) vs \(expected)", line: line)
}
func same(_ a: AffineTransform, _ b: AffineTransform, _ tolerance: Double = 0.00001, line: Int = #line) {
    check(zip(a.array, b.array).allSatisfy { abs($0 - $1) < tolerance }, "\(a) vs \(b)", line: line)
}
func bones(_ count: Int, at origin: Vec2, name: String, lengths: [Double] = []) -> [Bone] {
    var result = [Bone]()
    for i in 0..<count {
        let head = result.last.map { Vec2($0.length, 0) } ?? origin
        result.append(Bone(name: name + String(i), parentID: result.last?.id, head: head,
                           length: lengths.isEmpty ? 40 : lengths[i]))
    }
    return result
}
func key(_ track: inout Track, _ values: [(Double, Double)]) {
    for (time, value) in values { IK.setChainKey(value, at: time, on: &track) }
}

// Hand-off between mirrored, anisotropic animated frames with world-space
// animation above them. Keep the bind matrix and all local channels intact.
let vm = AppModel()
var a = Bone(name: "A", head: Vec2(94, 166), restAngle: 37)
var b = Bone(name: "B", head: Vec2(428, 219), restAngle: -51)
var c = Bone(name: "Prop", parentID: a.id, head: Vec2(64, 9), length: 12, restAngle: 41)
let child = Bone(name: "Tag", parentID: c.id, head: Vec2(12, 1))
key(&a.anim.rotation, [(0, 0), (2, 96)])
key(&a.anim.scaleX, [(0, 1.2), (2, 2.3)])
key(&a.anim.scaleY, [(0, 0.6)])
key(&a.anim.x, [(0, 0), (2, 41)])
key(&b.anim.scaleX, [(0, -0.82), (2, -1.61)])
key(&b.anim.scaleY, [(0, 1.16)])
key(&b.anim.rotation, [(0, 18), (2, -45)])
key(&b.anim.y, [(0, 12), (2, 130)])
key(&c.anim.x, [(0, -11), (2, 95)])
key(&c.anim.rotation, [(0, 8), (2, -14)])
vm.project.bones = [child, c, b, a]
vm.project.duration = 2
vm.project.fps = 240
let original = vm.project
let old = try JSONEncoder().encode(original)
let oldText = String(decoding: old, as: UTF8.self)
check(!oldText.contains("parentCuts") && !oldText.contains("ikLocked"))
check(try ProjectFile.decode(old) == original)
vm.scrub(to: 0.5)
for target in [UUID(), c.id, child.id] {
    reject { try vm.applyChainEdit(.parent(bone: c.id, parent: target)) }
}
check(vm.history.undoStack.isEmpty && vm.project == original && !vm.paused)
try vm.applyChainEdit(.parent(bone: c.id, parent: b.id))
check(vm.selected == c.id && vm.revisions == 1 && vm.paused)
let atCut = vm.project
check(atCut.bone(c.id)?.anim == c.anim && atCut.bone(c.id)?.parentID == a.id)
check(atCut.bone(c.id)?.activeParentID(at: 0.5 - 1e-7) == a.id)
check(atCut.bone(c.id)?.activeParentID(at: 0.5) == b.id)
let before = Pose(project: original, time: 0.5)
let after = Pose(project: atCut, time: 0.5)
for item in original.bones {
    same(after.boneWorld[item.id]!, before.boneWorld[item.id]!)
    same(after.skinMatrix(forBone: item.id), before.skinMatrix(forBone: item.id))
}
let basis = before.boneWorld[b.id]!.inverted * before.boneWorld[a.id]!
for f in (0...480).reversed() {
    let t = Double(f) / 240
    let pose = Pose(project: atCut, time: t)
    let pristine = Pose(project: original, time: t)
    let frame = t < 0.5 ? pristine.boneWorld[a.id]! : pristine.boneWorld[b.id]! * basis
    let angle = (c.restAngle + c.anim.rotation.value(at: t)) * Angle.deg2rad
    let local = AffineTransform.translation(c.head) * AffineTransform.rotation(radians: angle)
    let expected = AffineTransform.translation(Vec2(c.anim.x.value(at: t), 0)) * frame * local
    same(pose.boneWorld[c.id]!, expected)
    same(pose.parentBasis(of: pose.project.bone(c.id)!), frame)
    same(pose.boneWorld[child.id]!, expected * AffineTransform.translation(child.head))
    same(pose.skinMatrix(forBone: child.id), pose.boneWorld[child.id]! * pristine.boneRest[child.id]!.inverted)
    check(pose.boneRest == pristine.boneRest)
    check(abs(pose.parentWorldAngle(of: pose.project.bone(c.id)!) - frame.rotation) < 1e-9)
}
// Re-key, remove, undo and redo at sub-frame precision.
try vm.applyChainEdit(.parent(bone: c.id, parent: b.id))
check(vm.history.undoStack.count == 1)
vm.scrub(to: 121.0 / 240)
try vm.applyChainEdit(.parent(bone: c.id, parent: nil))
check(vm.project.bone(c.id)?.activeParentID(at: vm.currentTime) == nil)
check(vm.project.bone(c.id)?.parentCuts?.count == 2)
try vm.applyChainEdit(.removeParent(bone: c.id, time: vm.currentTime))
check(vm.project == atCut)
let undo = vm.history.undo(current: vm.project, time: vm.currentTime)!
check(undo.0.bone(c.id)?.parentCuts?.count == 2)
check(vm.history.redo(current: undo.0, time: undo.1)!.0 == atCut)
reject { try vm.applyChainEdit(.removeParent(bone: c.id, time: vm.currentTime)) }
vm.scrub(to: 1.5)
try vm.applyChainEdit(.parent(bone: c.id, parent: nil))
let late = vm.project
vm.scrub(to: 0.9)
try vm.applyChainEdit(.parent(bone: c.id, parent: a.id))
let reordered = vm.project
let bound = Pose(project: reordered, time: 1.5)
var withoutLast = reordered
try IK.removeParentCut(boneID: c.id, at: 1.5, in: &withoutLast)
same(bound.boneWorld[c.id]!, Pose(project: withoutLast, time: 1.5).boneWorld[c.id]!)
try vm.applyChainEdit(.removeParent(bone: c.id, time: 0.9))
check(vm.project == late)
var dropping = late
dropping.removeBone(b.id)
try ProjectFile.validate(dropping)
check(dropping.bone(c.id)?.activeParentID(at: 0.5) == nil)
same(Pose(project: dropping, time: 0.5).boneWorld[c.id]!, before.boneWorld[c.id]!)
var acute = original
acute.bones[2].anim.scaleX = Track(defaultValue: 0)
let acuteBase = acute
reject { try IK.parentCut(boneID: c.id, parentID: b.id, at: 0.5, in: &acute) }
check(acute == acuteBase)
for t in [Double.nan, .infinity, -1.0, 2.01] {
    reject { try IK.parentCut(boneID: c.id, parentID: b.id, at: t, in: &acute) }
}
for mutation in 0..<11 {
    var bad = late
    switch mutation {
    case 0: bad.bones[1].parentCuts![1].time = 0.5
    case 1: bad.bones[1].parentCuts![1].time = -0.1
    case 2: bad.bones[1].parentCuts![1].time = 1_000_000
    case 3: bad.bones[1].parentCuts![1].offset = .scale(1, 0)
    case 4: bad.bones[1].parentCuts![1].worldBasis = .scale(1e12, 1)
    case 5: bad.bones[1].parentCuts![0].parentID = child.id
    case 6: bad.bones[1].parentCuts![0].parentID = UUID()
    case 7: bad.bones[1].isIKTarget = true
    case 8: bad.bones[2].isIKTarget = true
    case 9: bad.bones[2].parentID = child.id
    default: bad.bones[1].parentCuts = []
    }
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
}
// Future cycles, simultaneous parent reversal, and conflict on deletion.
var graph = Project()
graph.duration = 4
graph.bones = [a, b]
try IK.parentCut(boneID: b.id, parentID: a.id, at: 2, in: &graph)
let untouched = graph
reject { try IK.parentCut(boneID: a.id, parentID: b.id, at: 1, in: &graph) }
check(graph == untouched)
try IK.parentCut(boneID: b.id, parentID: nil, at: 3, in: &graph)
try IK.parentCut(boneID: a.id, parentID: b.id, at: 3, in: &graph)
let swapped = graph
reject { try IK.removeParentCut(boneID: b.id, at: 3, in: &graph) }
check(graph == swapped)
for id in [a.id, b.id] {
    same(Pose(project: graph, time: 3).boneWorld[id]!, Pose(project: untouched, time: 3).boneWorld[id]!)
}
var hidden = original
reject {
    try IK.parentCut(boneID: c.id, parentID: b.id, at: 0.4, in: &hidden)
    _ = try hidden.addRigSet(name: "Alternates", roots: [a.id, b.id])
}
check(hidden.rigSetList.isEmpty)
print("PASS RigGraph \(checks) editor, bind matrices, reverse seeking, future cycles, malformed archives")

// IK locks retain authored rotation including 180° dead-centre poses.
// Create an independent reachable target from random FK, not the solver.
var rng = SeededRandom(seed: 175)
for count in 2...16 {
    for scenario in 0..<12 {
        var p = Project()
        var chain = bones(count, at: Vec2(113, 89), name: "Rig")
        var desired = chain
        for i in chain.indices {
            let skip = scenario == 0 ? i != 0 : scenario == 1 ? i != count-1 : scenario == 2 ? true : rng.range(0, 1) < 0.6
            let base = scenario < 2 ? 0 : rng.range(-80, 80)
            let delta = skip ? base : scenario < 2 ? 180 : rng.range(-149, 149)
            chain[i].ikLocked = skip ? true : nil
            key(&chain[i].anim.rotation, [(0, base)])
            key(&desired[i].anim.rotation, [(0, delta)])
        }
        var goalPose = Project()
        goalPose.bones = desired
        let tip = chain.last!
        let goal = Pose(project: goalPose, time: 0).boneTail(tip)
        p.bones = chain
        if count == 2 {
            let handle = Bone(name: "Target", head: goal, isIKTarget: true)
            p.bones[1].ikTargetID = handle.id
            p.bones.append(handle)
        } else {
            try IK.configureChain(tipID: tip.id, count: count, in: &p)
            try IK.keyChain(tipID: tip.id, at: 0, position: goal, influence: 1, in: &p)
        }
        let pose = Pose(project: p, time: 0)
        close(pose.boneTail(tip), goal)
        for joint in chain where joint.ikLocked == true {
            let angle = Angle.difference(pose.boneWorldAngle(joint), pose.parentWorldAngle(of: joint))
            let expected = joint.anim.rotation.value(at: 0) * Angle.deg2rad
            check(abs(Angle.difference(angle, expected)) < 1e-7)
        }
        if count == 2 {
            let manual = IK.gestureAngles(tip: tip, at: goal, pose: pose)
            for joint in chain where joint.ikLocked == true { check(manual[joint.id] == nil) }
        }
    }
}
print("PASS RigGraph \(checks) live IK locks on 2–16 links, dead centre, all-locked and gestures")

// Production fixture: two live three-link rigs pass the same luminous
// object. Both wrists keep an authored FK curve during the interaction.
var scene = Project(name: "Relay · 双臂交接")
scene.canvasWidth = 640; scene.canvasHeight = 360; scene.duration = 2; scene.fps = 24
scene.backgroundHex = "#0A1429"
scene.backgroundGradient = Gradient(fromHex: "#182548", toHex: "#060C1B", angleDeg: 90)
var left = bones(3, at: Vec2(94, 220), name: "Left", lengths: [111, 95, 60])
var right = bones(3, at: Vec2(546, 220), name: "Right", lengths: [111, 95, 60])
right[0].restAngle = 180
right[2].bendSign = -1
key(&left[2].anim.rotation, [(0, 18), (1, -8), (2, 12)])
key(&right[2].anim.rotation, [(0, -11), (1, -18), (2, 8)])
let lt = left[2], rt = right[2]
var orb = Bone(name: "Signal", parentID: lt.id, head: Vec2(lt.length, 0), length: 14)
key(&orb.anim.y, [(0, 0), (1.25, 0), (1.75, 100), (2, 100)])
scene.bones = [orb] + right.reversed() + left
let neutral = Pose(project: scene, time: 0)
let leftKeys: [(Double, Vec2)] = [(0, Vec2(216,150)), (0.5, Vec2(320,174)), (1, Vec2(188,218)), (2, Vec2(216,150))]
let rightKeys: [(Double, Vec2)] = [(0, Vec2(448,116)), (0.5, Vec2(320,174)), (0.875, Vec2(408,110)),
                                   (1.25, Vec2(447,185)), (1.8, Vec2(490,95)), (2, Vec2(485,96))]
func expected(_ keys: [(Double, Vec2)], _ t: Double) -> Vec2 {
    for i in 1..<keys.count where keys[i].0 >= t {
        let a = keys[i-1], b = keys[i]
        return a.1 + (b.1 - a.1) * ((t - a.0) / (b.0 - a.0))
    }
    return keys.last!.1
}
func signal(_ t: Double) -> Vec2 {
    if t < 0.5 { return expected(leftKeys, t) }
    if t < 1.25 { return expected(rightKeys, t) }
    return Vec2(447, 185 + min(100, 200 * (t-1.25)))
}
for (tip, route) in [(lt, leftKeys), (rt, rightKeys)] {
    try IK.configureChain(tipID: tip.id, count: 3, in: &scene)
    for (t, goal) in route { try IK.keyChain(tipID: tip.id, at: t, position: goal, influence: 1, in: &scene) }
}
let staged = AppModel()
staged.project = scene
try staged.applyChainEdit(.lock(bone: lt.id, locked: true))
try staged.applyChainEdit(.lock(bone: rt.id, locked: true))
staged.scrub(to: 0.5)
try staged.applyChainEdit(.parent(bone: orb.id, parent: rt.id))
staged.scrub(to: 1.25)
try staged.applyChainEdit(.parent(bone: orb.id, parent: nil))
scene = staged.project
check(staged.revisions == 4 && staged.history.undoStack.count == 4)
let handle = scene.bone(lt.id)!.ikTargetID!
reject { try staged.applyChainEdit(.parent(bone: left[1].id, parent: nil)) }
reject { try staged.applyChainEdit(.parent(bone: lt.id, parent: b.id)) }
reject { try staged.applyChainEdit(.parent(bone: orb.id, parent: handle)) }
reject { try staged.applyChainEdit(.lock(bone: handle, locked: true)) }
check(staged.project == scene && staged.revisions == 4)
var inverted = original
try IK.parentCut(boneID: c.id, parentID: b.id, at: 0.25, in: &inverted)
let intact = inverted
reject { try IK.configureChain(tipID: child.id, count: 3, in: &inverted) }
check(inverted == intact)

// Detailed, individually skinned vector pieces, never pre-rendered frames.
func addArt(_ name: String, _ shapes: [VectorShape], bone: UUID? = nil) {
    let art = VectorArt(shapes: shapes)
    scene.layers.append(Layer(name: name, kind: .vector, order: scene.layers.count * 10, art: art,
                              bounds: art.bounds, boundBoneIDs: bone.map { [$0] } ?? [], bindingMode: .rigid))
}
func disk(_ p: Vec2, _ r: Double, _ hex: String, _ alpha: Double = 1) -> VectorShape {
    VectorShape(fillHex: hex, commands: Shapes.circle(center: p, r: r), opacity: alpha)
}
func bar(_ p: Vec2, _ q: Vec2, _ w: Double, _ hex: String) -> VectorShape {
    VectorShape(fillHex: hex, commands: Shapes.capsule(from: p, to: q, width: w))
}
var backdrop = [VectorShape]()
for x in stride(from: 20, through: 620, by: 20) {
    for y in stride(from: 20, through: 340, by: 20) {
        backdrop.append(disk(Vec2(Double(x), Double(y)), 0.8, "#4B83B2", 0.5))
    }
}
for x in [94.0, 546] {
    let anchor = Vec2(x, 220)
    backdrop += [disk(anchor, 46, "#1B3857"), disk(anchor, 44, "#0C1630"), disk(anchor, 37, "#193352"),
                 disk(anchor, 34, "#0D1B30"), disk(anchor, 25, "#355274")]
}
backdrop += [bar(Vec2(410,306), Vec2(484,306), 7, "#365E7F"), bar(Vec2(425,306), Vec2(469,306), 3, "#84F6F1")]
addArt("Workbench", backdrop)
for (i, joint) in (left + right).enumerated() {
    let p = neutral.restHead(joint), q = neutral.restTail(joint)
    let v = (q - p) / (q - p).length
    let tint = i < 3 ? "#58DED5" : "#FFB957"
    let metal = i < 3 ? "#237797" : "#A25230"
    let width = 28.0 - Double(i % 3) * 5.5
    let inset = p + v * 23, edge = q - v * 17
    var pieces = [bar(p,q,width + 6,"#040D1E"), bar(p,q,width,metal),
                  bar(inset,edge,width * 0.42,"#10233C"), bar(inset,edge,width * 0.18,tint),
                  disk(p,width*0.67,"#091528"), disk(p,width*0.55,tint), disk(p,width*0.47,metal),
                  disk(p,width*0.34,"#13203A"), disk(p,width*0.16,"#BCE4F0")]
    if i % 3 == 2 { pieces += [disk(q, 15, "#040D1E"), disk(q, 12, tint), disk(q, 9, "#10233C")] }
    addArt(joint.name, pieces, bone: joint.id)
}
let center = neutral.restHead(orb)
addArt("Signal", [disk(center, 33, "#FF6678", 0.08), disk(center, 23, "#FF6678", 0.16),
                  disk(center, 17, "#27192B"), disk(center, 15, "#FFE7A0"),
                  disk(center, 12.5, "#671726"), disk(center, 10.5, "#FF4257")], bone: orb.id)
let artwork = scene.layers.last!
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let pack = out.appendingPathComponent("Relay.animuse-pack")
try ProjectPack.save(scene, audioURL: nil, to: pack)
let reopened = try ProjectPack.load(Data(contentsOf: pack)).0
check(scene == reopened && scene == (try! ProjectFile.decode(JSONEncoder().encode(scene))))
let trace = TraceSettings(mode: .selectedKeys)
let samples = trace.samples(in: reopened, at: 0.8, count: 3, layerID: artwork.id)
check(samples.contains { $0.past && $0.time == 0.5 } && samples.contains { !$0.past && $0.time == 1.25 })
var untracked = scene
untracked.bones[0].anim = BoneAnimation()
check(AnimatedLayerIndex(untracked).authored.contains(artwork.id))
var frozen = scene
_ = TimelineEditing.freeze(.allBones, at: 0.3, in: &frozen)
check(frozen.bone(lt.id)!.anim.rotation.keys.count == lt.anim.rotation.keys.count + 1)
check(frozen.bone(left[1].id)!.anim.rotation.keys.isEmpty)

// Cross-document copy and reference closure must bring both IK chains
// even though only one drawing, bound to one prop, was selected.
let clip = Clipboard.copyLayer(artwork.id, from: scene, includeBones: true)
check(clip.bones.count == scene.bones.count)
var copy = Project()
let move = Vec2(17, -8)
Clipboard.paste(clip, into: &copy, layerOffset: move, boneOffset: move)
try ProjectFile.validate(copy)
let copyOrb = copy.bones.first { $0.name == orb.name }!
check(copyOrb.parentCuts?.count == 2 && !copyOrb.switchedParentIDs.contains(rt.id))
var host = Project()
let link = try LinkedScenes.attach(source: scene, sourceID: "relay", sourceLayerID: artwork.id,
                                   hostID: "host", to: &host)
let localOrb = host.bone(host.linkedSceneList[0].bones[orb.id])!
check(host.bones.count == scene.bones.count && !localOrb.switchedParentIDs.contains(rt.id))
let protected = host
reject { try IK.lockJoint(boneID: localOrb.id, locked: true, in: &host) }
reject { try IK.parentCut(boneID: localOrb.id, parentID: nil, at: 0, in: &host) }
reject { try IK.removeParentCut(boneID: localOrb.id, at: 1.25, in: &host) }
check(host == protected)
for frame in 0...48 {
    let t = Double(frame) / 24
    close(Pose(project: copy, time: t).boneHead(copyOrb), signal(t) + move)
    close(Pose(project: host, time: t).boneHead(localOrb), signal(t))
}
var revised = scene
try IK.removeParentCut(boneID: orb.id, at: 1.25, in: &revised)
try LinkedScenes.refresh(link, source: revised, hostID: "host", in: &host)
check(host.bone(localOrb.id)?.parentCuts?.count == 1)
close(Pose(project: host, time: 1.8).boneHead(localOrb), Vec2(490,195))
check(LinkedScenes.unlink(link, in: &host))
try IK.parentCut(boneID: localOrb.id, parentID: nil, at: 1.25, in: &host)
close(Pose(project: host, time: 1.8).boneHead(localOrb), signal(1.8))

var angled = Project()
var root = Bone(name: "Root", head: Vec2(7,12))
var x = a, y = b
x.parentID = root.id; y.parentID = root.id
angled.bones = [x,y,c,child,root]
try IK.parentCut(boneID: c.id, parentID: y.id, at: 0.25, in: &angled)
let angle2 = try angled.duplicateRigAngle(rootID: root.id, name: "Side", groupName: "Rig", at: 1)
let altIDs = Set(angled.descendants(ofBone: angle2))
let alt = angled.bones.first { altIDs.contains($0.id) && $0.parentCuts != nil }!
check(alt.switchedParentIDs.isSubset(of: altIDs) && alt.switchedParentIDs.count == 1)
var baseline = angled
baseline.rigSets = nil
for t in [1.0, 1.35, 1.9] {
    same(Pose(project: angled, time: t).boneWorld[alt.id]!, Pose(project: baseline, time: t).boneWorld[c.id]!)
}
print("PASS RigGraph \(checks) rig variants, clipboard, linked refresh, protected writes, history, trace, pack")

for fps in [24, 30, 60] {
    var p = reopened
    p.fps = fps
    var baked = p
    for tip in [lt, rt] {
        check(try IK.bakeChain(tipID: tip.id, in: &baked) == 2 * fps + 1)
        check(baked.bone(tip.id)?.anim.rotation == tip.anim.rotation)
    }
    let html = HTMExport.encode(project: p, audio: nil, options: .init(fps: fps))
    let start = html.range(of: "<script type=\"application/json\" id=\"animuse-data\">")!.upperBound
    let end = html[start...].range(of: "</script>")!.lowerBound
    let doc = try JSONSerialization.jsonObject(with: Data(html[start..<end].utf8)) as! [String: Any]
    let palette = doc["bones"] as! [String: Any]
    let matrices = palette["f"] as! [Double]
    let ids = (left + right + [orb]).map(\.id).sorted { $0.uuidString < $1.uuidString }
    check(matrices.count == (2 * fps + 1) * ids.count * 6)
    var reference = [[Double]]()
    for frame in 0...(2*fps) {
        let t = Double(frame) / Double(fps)
        let pose = Pose(project: p, time: t)
        let frozen = Pose(project: baked, time: t)
        close(pose.boneTail(lt), expected(leftKeys, t))
        close(pose.boneTail(rt), expected(rightKeys, t))
        close(pose.boneHead(orb), signal(t))
        reference.append([signal(t).x, signal(t).y])
        for (slot, id) in ids.enumerated() {
            let k = (frame * ids.count + slot) * 6
            let skin = pose.skinMatrix(forBone: id)
            check(zip(skin.array, matrices[k..<k+6]).allSatisfy { abs($0 - $1) < 0.00000051 })
            same(skin, frozen.skinMatrix(forBone: id))
        }
    }
    if fps == 24 {
        try Data(html.utf8).write(to: out.appendingPathComponent("Relay.html"))
        try JSONEncoder().encode(reference).write(to: out.appendingPathComponent("expected.json"))
    }
}
print("PASS RigGraph \(checks) total: native pose, FK lock and bake, exact hand-offs, 24/30/60 fps web matrices")

// A short IK branch can be handed to a proximal joint on a much longer
// chain. Solving tips by depth instead of pivots breaks this case.
var nested = Project()
nested.duration = 2
let prior = bones(7, at: Vec2(80,120), name: "Main")
let follower = bones(3, at: Vec2(100,125), name: "Sub")
nested.bones = follower + prior.reversed()
try IK.configureChain(tipID: prior[6].id, count: 7, in: &nested)
try IK.keyChain(tipID: prior[6].id, at: 0, position: Vec2(270,120), influence: nil, in: &nested)
try IK.keyChain(tipID: prior[6].id, at: 2, position: Vec2(265,195), influence: nil, in: &nested)
try IK.configureChain(tipID: follower[2].id, count: 3, in: &nested)
try IK.keyChain(tipID: follower[2].id, at: 0, position: Vec2(160,136), influence: nil, in: &nested)
let oldNested = Pose(project: nested, time: 0.5)
try IK.parentCut(boneID: follower[0].id, parentID: prior[0].id, at: 0.5, in: &nested)
let newNested = Pose(project: nested, time: 0.5)
for b in nested.bones { same(newNested.boneWorld[b.id]!, oldNested.boneWorld[b.id]!) }
for frame in 0...48 {
    let t = Double(frame) / 24
    let pose = Pose(project: nested, time: t)
    close(pose.boneTail(follower[2]), Vec2(160,136))
    close(pose.boneTail(prior[6]), Vec2(270 - 2.5*t,120 + 37.5*t))
}
// An undriven spring preserves its world heading, not its old local
// angle, after a mirrored affine hand-off. Keep every high-rate sample.
var spring = late
spring.fps = 120
spring.bones[1].dynamics = BoneDynamics(stiffness: 0, damping: 0)
let heading = Pose(project: spring, time: 0).boneWorldAngle(c)
check(PhysicsBaker.bake(project: &spring, fps: 120) == 1)
check(spring.bone(c.id)!.anim.rotation.keys.count == 241)
for frame in 0...240 {
    let pose = Pose(project: spring, time: Double(frame)/120)
    check(abs(Angle.difference(pose.boneWorldAngle(c), heading)) < 1e-6)
}
// The UI and import gate must not recurse per ancestor or repeatedly
// scan the whole array for every link of a reversed, deep skeleton.
var deep = Project()
let skeleton = bones(4096, at: Vec2(30,50), name: "Deep")
deep.bones = skeleton.reversed()
try IK.parentCut(boneID: skeleton[2047].id, parentID: skeleton[17].id, at: 0, in: &deep)
close(Pose(project: deep, time: 0).boneHead(skeleton[4095]), Vec2(30+40*4095,50))
reject { try IK.parentCut(boneID: skeleton[17].id, parentID: skeleton[4095].id, at: 0, in: &deep) }
print("PASS RigGraph \(checks) including nested switched IK, 120 Hz mirrored spring and 4096-deep import")

do {
    let start = checks
    let engine = AppModel()
    var p = Project(name:"Elbow squash")
    p.fps = 120
    p.duration = 2
    let root = Bone(name:"Rig root",head:Vec2(50,80),restAngle:21)
    var elbow = Bone(name:"Forearm",parentID:root.id,head:Vec2(50,7),length:60,restAngle:26)
    let fingers = Bone(name:"Fingers",parentID:elbow.id,head:Vec2(60,8),length:15)
    let other = Bone(name:"Other",parentID:root.id,head:Vec2(0,-80),length:20)
    key(&elbow.anim.scaleX,[(0,1),(0.5,2),(1,0.5),(2,1)])
    key(&elbow.anim.scaleY,[(0,1),(1,1.5),(2,0.6)])
    p.bones = [other,fingers,elbow,root]  // authored order independent of hierarchy
    engine.project = p
    _ = try ProjectFile.decode(JSONEncoder().encode(p))
    check(!String(decoding:try JSONEncoder().encode(p),as:UTF8.self).contains("squashStretch"),"legacy optional field absent")
    let original = engine.project
    try engine.applyChainEdit(.squashStretch(bone:elbow.id,strength:1))
    let full = engine.project
    check(engine.revisions == 1 && engine.paused && engine.selected == elbow.id,"native editor transaction")
    check(full.bone(elbow.id)?.squashStretch == 1,"non-root bone owns constraint")
    check(full.bones.filter { $0.id != elbow.id } == original.bones.filter { $0.id != elbow.id } &&
          full.bone(elbow.id)?.anim == elbow.anim,"unrelated bones and original keys untouched")
    check(engine.history.undo(current:full,time:0)?.0 == original,"undo precise")
    check(engine.history.redo(current:original,time:0)?.0 == full,"redo precise")
    let archive = URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("Squash-Arbitrary-Bone.animuse-pack")
    try ProjectPack.save(full,audioURL:nil,to:archive)
    let reopened = try ProjectPack.load(Data(contentsOf:archive)).0
    check(reopened == full,"native pack preserves intensity")
    let bind = Pose(project:original,time:0)
    for frame in 0...240 {
        let t = full.frameClock.seconds(frame)
        let old = Pose(project:original,time:t), posed = Pose(project:reopened,time:t)
        let oldMatrix = old.boneWorld[elbow.id]!, matrix = posed.boneWorld[elbow.id]!
        let sx = elbow.anim.scaleX.value(at:t), sy = elbow.anim.scaleY.value(at:t)
        let x = matrix.applyVector(Vec2(1,0)), y = matrix.applyVector(Vec2(0,1))
        check(abs(x.length-sx) < 1e-8 && abs(y.length-sy/sx) < 1e-8,"exact local longitudinal/transverse scale")
        check(abs(abs(matrix.a*matrix.d-matrix.b*matrix.c)-sy) < 1e-8,"preserves local area at full strength")
        close(posed.boneTail(elbow),old.boneTail(elbow))
        close(posed.boneHead(fingers),matrix.apply(fingers.head))
        close(posed.skinMatrix(forBone:elbow.id).apply(bind.boneRest[elbow.id]!.apply(Vec2(14,9))),matrix.apply(Vec2(14,9)))
        close(posed.boneTail(other),old.boneTail(other))
        same(matrix,oldMatrix * .scale(1,1/sx))
    }

    try engine.applyChainEdit(.squashStretch(bone:elbow.id,strength:0.5))
    let half = Pose(project:engine.project,time:0.5).boneWorld[elbow.id]!
    check(abs(half.applyVector(Vec2(0,1)).length-elbow.anim.scaleY.value(at:0.5)/sqrt(2)) < 1e-8,"half strength")
    let beforeError = engine.project
    for invalid in [-1,1.001,Double.infinity,Double.nan] {
        reject { try engine.applyChainEdit(.squashStretch(bone:elbow.id,strength:invalid)) }
        check(engine.project == beforeError,"invalid settings are atomic")
    }
    reject { try engine.applyChainEdit(.squashStretch(bone:UUID(),strength:1)) }
    try engine.applyChainEdit(.squashStretch(bone:elbow.id,strength:0))
    check(engine.project == original,"disable restores old poses, no new animation")
    let safe = BoneSquashStretch.width(Vec2(0,2),strength:1)
    check(safe == Vec2(0,64),"zero is bounded")
    check(BoneSquashStretch.width(Vec2(-2,-3),strength:1) == Vec2(-2,-1.5),"mirrored signs")
    check(BoneSquashStretch.width(Vec2(1e6,1),strength:1) == Vec2(1e6,1/32),"only width compensation is bounded")
    var broken = full
    broken.bones[broken.boneIndex(elbow.id)!].squashStretch = -1
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
    broken = full
    broken.bones[broken.boneIndex(elbow.id)!].isIKTarget = true
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }

    // Rotation and scale evaluated by a reusable action, not by the
    // original mainline keys. The target still uses its own compensation.
    var fromAction = full
    fromAction.bones[fromAction.boneIndex(elbow.id)!].anim = BoneAnimation()
    var scaleRecord = BoneAnimation()
    key(&scaleRecord.scaleX,[(0,1),(0.5,2),(1,1)])
    let action = ActionClip(name:"Reach",duration:1,bones:[elbow.id:scaleRecord],layers:[:])
    try fromAction.storeAction(action)
    try fromAction.linkAction(clipID:action.id,name:action.name,start:0,duration:1)
    let actionScale = Pose(project:fromAction,time:0.5).boneWorld[elbow.id]!
    check(abs(actionScale.applyVector(Vec2(1,0)).length-2) < 1e-8 &&
          abs(actionScale.applyVector(Vec2(0,1)).length-0.5) < 1e-8,"action output drives compensation")

    // The IK solver must model the same affine bases as rendered Pose.
    // Independent target taken from non-collinear FK ground truth.
    var looking = full
    key(&looking.bones[looking.boneIndex(elbow.id)!].anim.rotation,[(0,11)])
    key(&looking.bones[looking.boneIndex(fingers.id)!].anim.rotation,[(0,-37)])
    let goal = Pose(project:looking,time:0.5).boneTail(fingers)
    check(Pose(project:full,time:0.5).boneTail(fingers).distance(to:goal) > 1,"nontrivial IK solve")
    var solved = full
    try IK.configureChain(tipID:fingers.id,count:2,in:&solved)
    try IK.keyChain(tipID:fingers.id,at:0.5,position:goal,influence:1,in:&solved)
    let ik = Pose(project:solved,time:0.5)
    close(ik.boneTail(fingers),goal,0.01)
    check(abs(ik.boneWorld[elbow.id]!.applyVector(Vec2(0,1)).length-elbow.anim.scaleY.value(at:0.5)/2) < 1e-8,"IK uses compensated Y")
    if let handle = solved.bone(fingers.id)?.ikTargetID {
        reject { try solved.setBoneSquashStretch(handle,strength:1) }
        var legacy = full
        legacy.bones.append(Bone(id:handle,name:"Legacy handle",head:goal,length:10,isIKTarget:true))
        legacy.bones[legacy.boneIndex(fingers.id)!].ikTargetID = handle
        close(Pose(project:legacy,time:0.5).boneTail(fingers),goal,0.01)
    } else { check(false,"expected handle") }
    print("PASS bone-local squash/stretch, undo, pack, 241 evaluated frames, action and two IK paths: \(checks-start) assertions")
}
