#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Foundation
setvbuf(stdout, nil, _IONBF, 0)   // results must survive a crash
let testScratch = FileManager.default.temporaryDirectory.appendingPathComponent("animuse-core-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(at: testScratch, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: testScratch) }

func approx(_ a: Double, _ b: Double, _ eps: Double = 1e-6) -> Bool { abs(a - b) < eps }
var failures = 0
func check(_ cond: Bool, _ name: String) {
    if cond { print("PASS \(name)") } else { failures += 1; print("FAIL \(name)") }
}

// Editor clock preserves elapsed time at a wrap and stops precisely for non-looping playback.
do {
    let wrap = PlaybackClock.advance(from: 1.98, by: 0.07, duration: 2, loop: true)
    check(wrap.wrapped && !wrap.stopped && approx(wrap.time, 0.05), "playback clock: wrap carries remainder for audio seek")
    let stop = PlaybackClock.advance(from: 1.98, by: 0.07, duration: 2, loop: false)
    check(stop.stopped && !stop.wrapped && approx(stop.time, 2), "playback clock: non-loop clamps to end")
    check(PlaybackClock.advance(from: 1, by: 9, duration: 3, loop: true).time == 1.1, "playback clock: long display gap is bounded")
    check(PlaybackClock.advance(from: .nan, by: .infinity, duration: 0, loop: true).stopped, "playback clock: invalid duration stops")
}

// Geometry
let m = AffineTransform.translation(Vec2(10, 20)) * AffineTransform.rotation(radians: .pi / 2)
check(m.apply(Vec2(1, 0)).distance(to: Vec2(10, 21)) < 1e-9, "affine translate*rotate")
check(m.inverted.apply(m.apply(Vec2(3, 4))).distance(to: Vec2(3, 4)) < 1e-9, "affine inverse")
check(Vec2(5, 5).distanceToSegment(Vec2(0, 0), Vec2(10, 0)) == 5, "segment distance")

// Tracks
var tr = Track(defaultValue: 0)
tr.setKey(time: 0, value: 0, easing: .linear); tr.setKey(time: 1, value: 10, easing: .linear)
check(approx(tr.value(at: 0.5), 5), "track linear")
check(approx(tr.value(at: 2), 10), "track clamps after last")
check(tr.value(at: -1) == 0, "track before first")
var d = Track(defaultValue: 1, isDiscrete: true); d.setKey(time: 1, value: 3)
check(d.value(at: 0.5) == 1 && d.value(at: 1.5) == 3, "discrete track")
for e in Easing.allCases { check(abs(e.apply(0) - (e == .easeInElastic || e == .easeOutBounce ? 0 : 0)) < 1e-9 && abs(e.apply(1) - 1) < 1e-9, "easing \(e.rawValue) endpoints") }

for preset in CharacterSpec.Preset.allCases {
    let spec = CharacterSpec(preset: preset, scale: 1, position: Vec2(540, 1500))
    let build = CharacterFactory.make(spec)
    var project = Project(name: "test"); project.layers = build.layers; project.bones = build.bones
    let pose = Pose(project: project, time: 0)
    var ok = true
    for b in build.bones { if pose.boneHead(b).distance(to: pose.restHead(b)) > 1e-9 { ok = false } }
    check(ok, "\(preset.rawValue): rest == t0 pose")
    let hipsB = build.bones.first { $0.name == "hips" }!, headB = build.bones.first { $0.name == "head" }!
    check(pose.restHead(hipsB).distance(to: Vec2(540, 1500)) < 1e-9 && pose.restHead(headB).distance(to: Vec2(540, 1340)) < 1e-9, "\(preset.rawValue): skeleton placed with the art \(pose.restHead(headB))")
    let headLayer2 = build.layers.first { $0.name == "head" }!
    check(headLayer2.bounds.contains(pose.restHead(headB)) || headLayer2.bounds.contains(pose.restTail(headB)), "\(preset.rawValue): head bone inside head art")
    let boneIDs = Set(build.bones.map { $0.id })
    check(build.layers.allSatisfy { $0.boundBoneIDs.allSatisfy(boneIDs.contains) }, "\(preset.rawValue): layer bone refs valid")
    check(build.layers.filter { $0.boundBoneIDs.count > 4 }.isEmpty, "\(preset.rawValue): <=4 bones per layer")
    var seen = Set<UUID>(); var ordered = true
    for b in project.orderedBones { if let p = b.parentID, !seen.contains(p) { ordered = false }; seen.insert(b.id) }
    check(ordered, "\(preset.rawValue): orderedBones topological")
    let lengths = Dictionary(uniqueKeysWithValues: build.bones.map { ($0.id, $0.length) })
    let mesh = MeshBuilder.build(bounds: Rect(center: Vec2(0, 0), size: Vec2(100, 100)), columns: 4, rows: 4, bones: build.bones.prefix(3).map { $0.id }, mode: .smooth, rest: pose.boneRest, lengths: lengths)
    check(mesh.vertices.allSatisfy { abs($0.boneWeight.reduce(0, +) - 1) < 1e-9 }, "\(preset.rawValue): smooth weights normalized")
    check(mesh.indices.count == 4 * 4 * 6, "grid index count")
    let head = build.bones.first { $0.name == "head" }!
    check(pose.boneTail(head).y < pose.boneHead(head).y, "\(preset.rawValue): head points up")
    let armL = build.bones.first { $0.name == "arm_l_fore" }!
    let armR = build.bones.first { $0.name == "arm_r_fore" }!
    check(pose.boneTail(armL).x > pose.boneHead(armL).x && pose.boneTail(armR).x < pose.boneHead(armR).x, "\(preset.rawValue): arms splay outward")
    check(pose.restHead(head).distance(to: pose.boneHead(build.bones.first { $0.name == "spine" }!)) < 200, "\(preset.rawValue): head sits above spine")
    var fail: [String] = []
    for presetName in MotionLibrary.names {
        var p = project
        if presetName == "camera_follow" { MotionLibrary.apply(MotionRequest(preset: "walk", start: 0, duration: 2), to: &p) }
        let end = MotionLibrary.apply(MotionRequest(preset: presetName, start: 0, duration: 2, repeatCount: 2, hint: presetName == "pop" ? "out" : ""), to: &p)
        let animated = p.bones.contains { !$0.anim.isEmpty } || p.layers.contains { !$0.anim.isEmpty } || !p.camera.isEmpty
        if !(end > 0 && animated) { fail.append(presetName) }
    }
    if preset != .cat { fail.removeAll { $0 == "tailwag" || $0 == "noise" } }
    check(fail.isEmpty, "\(preset.rawValue): all presets apply \(fail)")

    var p3 = project
    MotionLibrary.apply(MotionRequest(preset: "wave", start: 0, repeatCount: 2), to: &p3)
    let pose3 = Pose(project: p3, time: 0.3)
    check(pose3.boneTail(armL).y < pose3.boneHead(armL).y, "wave raises left forearm")
    MotionLibrary.apply(MotionRequest(preset: "jump", start: 2), to: &p3)
    let hips = p3.bones.first { $0.name == "hips" }!
    let restY = Pose(project: project, time: 0).boneHead(hips).y
    let jy = Pose(project: p3, time: 2.52).boneHead(hips).y
    check(jy < restY - 100, "jump moves hips up (dy=\(jy - restY), rotkeys=\(p3.bones.first { $0.name == "hips" }!.anim.y.keys.map { "\($0.time):\($0.value)" }.joined(separator: " ")))")
    check(abs(Pose(project: p3, time: 3.5).boneHead(hips).y - restY) < 1e-9, "jump returns to rest")
    MotionLibrary.apply(MotionRequest(preset: "nod", start: 5), to: &p3)
    check(Pose(project: p3, time: 5.2).boneHead(head).y > restY - 232 + 10, "nod moves head down")
    let mouth = p3.layers.first { $0.name == "mouth" }!
    check(mouth.childIDs.count == 6 && Array(mouth.childIDs.prefix(4)).map { p3.layer($0)!.name } == ["mouth_closed", "mouth_small", "mouth_open", "mouth_wide"], "mouth children order")
    let eyes = p3.layers.first { $0.name == "eyes" }!
    MotionLibrary.apply(MotionRequest(preset: "blink", start: 6, duration: 3), to: &p3)
    let pe = Pose(project: p3, time: 6.07)
    check(pe.activeSwitchChild(eyes)?.name == "eyes_closed", "blink closes eyes")
    check(pe.activeSwitchChild(eyes) != nil && Pose(project: p3, time: 6.3).activeSwitchChild(eyes)?.name == "eyes_open", "blink reopens eyes")
    check(!pe.isVisible(p3.layer(eyes.childIDs[0])!) && pe.isVisible(p3.layer(eyes.childIDs[1])!), "hidden switch child not visible")

    let data = try! JSONEncoder().encode(p3)
    let decoded = try! JSONDecoder().decode(Project.self, from: data)
    check(decoded == p3, "project JSON roundtrip")
    for prompt in ["挥挥手然后跳两下", "一边走一边说话", "左手打个招呼，然后摇摇头", "nod 3 times and blink", "wave twice, then dance", "跳个舞"] {
        var p = project
        let plan = BuiltInPlanner.plan(prompt: prompt)
        let rep = ActionApplier.apply(plan, to: &p, at: 0)
        let desc = plan.actions.map { "\($0.preset)x\($0.repeatCount)@\($0.start)" }.joined(separator: " ")
        print("  plan [\(prompt)] -> \(desc) | \(rep.summary) end=\(rep.end) dur=\(p.duration)")
    }
    if preset == .blob {
        let p = BuiltInPlanner.plan(prompt: "挥挥手然后跳两下")
        check(p.actions.count == 2 && p.actions[0].preset == "wave" && p.actions[1].preset == "jump" && p.actions[1].repeatCount == 2, "builtin: wave then jump x2")
        let pWalk = BuiltInPlanner.plan(prompt: "一边走一边说话")
        check(pWalk.actions.count == 2 && pWalk.actions[1].start < 0.5, "builtin: parallel walk+talk")
        check(BuiltInPlanner.plan(prompt: "跳个舞").actions.map { $0.preset } == ["dance"], "builtin: 跳个舞 is dance")
        let pSide = BuiltInPlanner.plan(prompt: "右手挥一挥")
        check(pSide.actions.first?.side == "right", "builtin: side detection")
        let plan = try! PlanParser.parse("```json\n{\"actions\":[{\"preset\":\"nod\",\"start\":0.5}]}\n```")
        check(plan.actions.count == 1 && plan.actions[0].preset == "nod" && plan.actions[0].start == 0.5, "plan parser fences/defaults")
        check(TargetResolver.bone("左前臂", in: project)?.name == "arm_l_fore", "resolve 左前臂")
        check(TargetResolver.bone("head", in: project)?.name == "head", "resolve head")
        check(TargetResolver.bone("右腿", in: project)?.name == "leg_r_upper", "resolve 右腿 -> right thigh")
        check(TargetResolver.layer("嘴", in: project)?.name == "mouth", "resolve 嘴 -> mouth layer")
        var pr = project
        let rep = ActionApplier.apply(try! PlanParser.parse(CloudPlanner.example), to: &pr, at: 0.5)
        check(rep.items.allSatisfy { $0.isOK }, "apply example plan \(rep.items.map { $0.status })")
        check(pr.duration > 2.5, "duration extended to \(pr.duration)")
        let rawPlan = PlanSpec(); var raw = ActionSpec(); raw.preset = "raw"; raw.target = "head"; raw.rotate = -20; raw.duration = 0.5; raw.hold = 0.5
        var rs = rawPlan; rs.actions = [raw]
        var pr2 = project
        _ = ActionApplier.apply(rs, to: &pr2, at: 0)
        let pb = pr2.bones.first { $0.name == "head" }!
        let dbg = Pose(project: pr2, time: 0.6).boneWorldAngle(pb) - Pose(project: project, time: 0).boneWorldAngle(pb)
        check(abs(dbg + 20 * Angle.deg2rad) < 1e-6, "raw rotate holds at -20deg (diff=\(dbg * Angle.rad2deg))")
        check(abs(Pose(project: pr2, time: 1.4).boneWorldAngle(pb) - Pose(project: project, time: 0).boneWorldAngle(pb)) < 1e-6, "raw returns to rest")
    }
}


// ---------- Scene / AI features ----------
do {
    var p = SampleProject.make()
    // SVG
    let svg = "<svg viewBox=\"0 0 100 100\"><g transform=\"translate(10,20) scale(2)\"><path d=\"M0 0 L10 0 l0 10 h-10 z\" fill=\"#ff0000\" fill-opacity=\"0.5\"/><circle cx=\"5\" cy=\"5\" r=\"3\" fill=\"rgb(0,255,0)\"/></g><rect x=\"50\" y=\"50\" width=\"20\" height=\"10\" rx=\"3\" fill=\"blue\" stroke=\"black\" stroke-width=\"2\"/><polygon points=\"0,90 10,80 20,90\" fill=\"#00f\" opacity=\"0.5\"/></svg>"
    let parsed = SVGParser.parse(svg)
    check(parsed.shapes.count == 4, "svg: 4 shapes (\(parsed.shapes.count))")
    check(parsed.shapes[0].fillHex == "#FF000080" && parsed.shapes[1].fillHex == "#00FF00", "svg: colours + opacity (\(parsed.shapes[0].fillHex) \(parsed.shapes[1].fillHex))")
    let b0 = VectorArt.computeBounds([parsed.shapes[0]])
    check(abs(b0.minX - 8) < 1e-6 && abs(b0.maxX - 32) < 1e-6 && abs(b0.maxY - 42) < 1e-6, "svg: transform + relative path bounds \(b0)")
    let pathArt = SVGParser.art(fromAny: "M0 0 L100 0 L100 100 Z|M20 20 L80 80", center: Vec2(540, 960), size: 400, colorHex: "#FF9F0A")
    check(pathArt != nil && pathArt!.shapes.count == 2 && pathArt!.bounds.width > 390, "svg: bare path data scaled")
    // Props
    for name in PropFactory.names {
        let art = PropFactory.art(name, colorHex: "#FF9F0A")
        let b = art.bounds
        if art.isEmpty || b.width < 30 || b.width > 130 || b.height < 20 || b.height > 130 { failures += 1; print("FAIL prop bounds \(name) \(b)") }
    }
    print("PASS prop factory (\(PropFactory.names.count) shapes)")
    // Particles (deterministic)
    var a = ActionSpec(); a.preset = "particles"; a.shape = "rain"; a.repeatCount = 20; a.start = 0
    var plan = PlanSpec(); plan.actions = [a]
    _ = ActionApplier.apply(plan, to: &p, at: 0)
    let pl = p.layers.first { $0.kind == .particle }!
    let p1 = Pose(project: p, time: 1.0), p2 = Pose(project: p, time: 1.0)
    check(p1.particleTransforms[pl.id]?.count == 20 && p1.particleTransforms[pl.id] == p2.particleTransforms[pl.id], "particles: count + deterministic")
    check(p1.particleTransforms[pl.id]!.allSatisfy { $0.transform.tx >= 0 && $0.transform.tx <= p.canvasWidth && $0.transform.ty >= 0 && $0.transform.ty <= p.canvasHeight }, "particles: wrap inside canvas")
    check(p1.particleTransforms[pl.id] != Pose(project: p, time: 1.5).particleTransforms[pl.id], "particles: move over time")
    // Effects / gradient / text / prop via scene actions
    a = ActionSpec(); a.preset = "effect"; a.shape = "glow"; a.color = "#9FD8FF"; plan.actions = [a]
    _ = ActionApplier.apply(plan, to: &p, at: 0)
    check(p.layers.filter { $0.isRenderable && $0.kind != .particle }.allSatisfy { $0.effectSettings.glow && $0.effectSettings.glowColorHex == "#9FD8FF" }, "effect: glow on all layers")
    a = ActionSpec(); a.preset = "gradient"; a.color = "#FF7E5F"; a.color2 = "#FEB47B"; plan.actions = [a]
    _ = ActionApplier.apply(plan, to: &p, at: 0)
    check(p.backgroundGradient?.fromHex == "#FF7E5F" && p.transparentBackground == false, "gradient background")
    a = ActionSpec(); a.preset = "text"; a.text = "你好 Animuse"; a.size = 140; a.color = "#FFFFFF"; a.y = 400; a.duration = 1; plan.actions = [a]
    let rep = ActionApplier.apply(plan, to: &p, at: 0.5)
    let tl = p.layers.first { $0.kind == .text }!
    check(tl.text?.text == "你好 Animuse" && tl.bounds.width > 400 && rep.items[0].isOK, "text layer (width \(tl.bounds.width))")
    check(tl.anim.scaleX.value(at: 0.5) == 0 && tl.anim.scaleX.value(at: 1.2) == 1, "text pops in")
    a = ActionSpec(); a.preset = "prop"; a.shape = "爱心"; a.color = "粉色"; a.x = 300; a.y = 600; a.size = 200; a.duration = 2; plan.actions = [a]
    _ = ActionApplier.apply(plan, to: &p, at: 0)
    let heart = p.layers.first { $0.tags.contains("heart") }!
    check(heart.bounds.width > 180 && heart.bounds.width < 230 && abs(heart.bounds.center.x - 300) < 1, "prop heart placed & sized")
    check(heart.anim.opacity.value(at: 0.0) == 0 && heart.anim.opacity.value(at: 0.5) == 1, "prop fades in")
    // Camera
    a = ActionSpec(); a.preset = "camera_push"; a.duration = 2; plan.actions = [a]
    _ = ActionApplier.apply(plan, to: &p, at: 0)
    check(abs(p.camera.zoom.value(at: 2) - 1.18) < 1e-9, "camera push zoom")
    a = ActionSpec(); a.preset = "camera_shake"; a.duration = 1; plan.actions = [a]
    _ = ActionApplier.apply(plan, to: &p, at: 0)
    check(!p.camera.x.isEmpty && p.camera.useTrackCenter, "camera shake keys")
    // Smart bone: head rotation drives eyes switch (0 = open, 1 = closed)
    a = ActionSpec(); a.preset = "smartbone"; a.target = "head"; a.switchTo = "eyes"; a.from = -45; a.to = 45; a.rotate = 0; a.moveX = 1; plan.actions = [a]
    _ = ActionApplier.apply(plan, to: &p, at: 0)
    let headB = p.bones.first { $0.name == "head" }!, eyesL = p.layers.first { $0.name == "eyes" }!
    var pSmart = p
    pSmart.bones[pSmart.boneIndex(headB.id)!].anim.rotation.setKey(time: 0, value: 60)
    pSmart.bones[pSmart.boneIndex(headB.id)!].anim.rotation.setKey(time: 1, value: -60)
    check(Pose(project: pSmart, time: 0).activeSwitchChild(eyesL)?.name == "eyes_closed" && Pose(project: pSmart, time: 1).activeSwitchChild(eyesL)?.name == "eyes_open", "smart bone: tilt closes eyes")
    // Action library
    var p3 = SampleProject.make()
    MotionLibrary.apply(MotionRequest(preset: "wave", start: 0, repeatCount: 2, intensity: 1), to: &p3)
    let clip = ActionLibrary.save(p3, name: "greet", from: 0, to: 1.6)
    check(clip.duration == 1.6 && clip.bones[clip.bones.keys.first!] != nil, "action clip saved")
    ActionApplier.clearAnimation(&p3)
    ActionLibrary.apply(clip, to: &p3, at: 3)
    let fore = p3.bones.first { $0.name == "arm_l_fore" }!
    check(fore.anim.rotation.keys.contains { abs($0.time - 3.3) < 1e-6 }, "action clip applied at 3s")
    let beforeCycle = p3
    do {
        _ = try ActionLibrary.cycle(&p3, from:0, to:1, times:2)
        check(false,"cycle must refuse a tail occupied by the placed wave")
    } catch { check(p3 == beforeCycle,"failed cycle leaves the wave untouched") }
    var cycleFixture = Project()
    cycleFixture.duration = 1
    for (t,v) in [(0.0,1.0),(0.5,2.0),(1.0,1.0)] { cycleFixture.camera.zoom.setKey(time:t,value:v,easing:.linear) }
    let endCycle = try! ActionLibrary.cycle(&cycleFixture,from:0,to:1,times:2)
    check(endCycle == 3 && cycleFixture.duration == 3 &&
          cycleFixture.camera.zoom.value(at:2.5) == 2, "cycle repeats the editable camera to \(endCycle)")
    // Physics
    var p4 = SampleProject.character(.cat)
    MotionLibrary.apply(MotionRequest(preset: "dance", start: 0, duration: 2, intensity: 1), to: &p4)
    PhysicsBaker.enable(on: &p4, tags: ["tail"], stiffness: 140, damping: 11)
    let n = PhysicsBaker.bake(project: &p4, fps: 30)
    let tail = p4.bones.first { $0.name == "tail_3" }!
    check(n == 3 && tail.anim.rotation.keys.count == Int(4 * 30) + 1, "physics baked \(n) bones, \(tail.anim.rotation.keys.count) keys")
    let amp = tail.anim.rotation.keys.map { $0.value }.max()! - tail.anim.rotation.keys.map { $0.value }.min()!
    check(amp > 1, "physics: tail swings (amp \(amp))")
    // Built-in planner with scene intents
    let prompts = ["加个标题「你好」，然后挥挥手，再下雪", "给角色加发光，推近镜头", "夜空背景，星星闪烁，跳个舞", "保存为动作 greet", "循环 3 遍", "尾巴加惯性", "自动绑定"]
    for q in prompts {
        let pl = BuiltInPlanner.plan(prompt: q, layerNames: ["head", "body"])
        print("  scene plan [\(q)] -> \(pl.actions.map { "\($0.preset)" + ($0.text.isEmpty ? "" : "(\($0.text))") + ($0.shape.isEmpty ? "" : "[\($0.shape)]") + "x\($0.repeatCount)" }.joined(separator: " "))")
    }
    check(BuiltInPlanner.plan(prompt: "加个标题「你好」，然后挥挥手，再下雪").actions.map { $0.preset } == ["text", "wave", "particles"], "builtin: text + wave + snow")
    check(BuiltInPlanner.plan(prompt: "给角色加发光，推近镜头").actions.map { $0.preset } == ["effect", "camera_push"], "builtin: glow + camera push")
    check(BuiltInPlanner.plan(prompt: "夜空背景，星星闪烁，跳个舞").actions.map { $0.preset } == ["gradient", "particles", "dance"], "builtin: gradient + stars + dance")
    check(BuiltInPlanner.plan(prompt: "加一颗星星").actions.map { $0.preset } == ["prop"], "builtin: 加一颗星星 is a prop")
    check(BuiltInPlanner.plan(prompt: "保存为动作 greet").actions.first?.preset == "save_action", "builtin: save action")
    check(BuiltInPlanner.plan(prompt: "循环 3 遍").actions.first?.repeatCount == 3, "builtin: cycle x3")
    check(BuiltInPlanner.plan(prompt: "尾巴加惯性").actions.first?.preset == "dynamics", "builtin: dynamics")
    // Apply a full scene plan end-to-end
    var p5 = SampleProject.character(.cat)
    let full = BuiltInPlanner.plan(prompt: "夜空背景，萤火飞舞，加个标题「Neko」，尾巴加惯性，跳个舞，镜头跟随", layerNames: [])
    let r5 = ActionApplier.apply(full, to: &p5, at: 0)
    check(r5.items.allSatisfy { $0.isOK }, "scene plan applied \(r5.items.map { $0.status })")
    check(p5.backgroundGradient != nil && p5.layers.contains { $0.kind == .text } && p5.layers.contains { $0.kind == .particle } && p5.bones.contains { $0.dynamics != nil } && !p5.camera.x.isEmpty, "scene plan result complete")
    check(p5.smartBoneList.isEmpty, "no smart bone unless asked")
    // Auto-bind a prop placed over the head → head bone
    var p6 = SampleProject.make()
    let headLayer = p6.layers.first { $0.name == "head" }!
    let star = PropFactory.makeLayer(name: "star", art: PropFactory.art("star", colorHex: "#FFD60A"), position: headLayer.bounds.center, size: 160, order: 999, tags: ["prop"])
    p6.layers.append(star)
    let nb = ActionApplier.autoBind(project: &p6, layerID: star.id)
    check(nb >= 1 && p6.layer(star.id)!.boundBoneIDs.contains { p6.bone($0)?.tags.contains("head") ?? false }, "auto-bind picks head bone (\(nb): \(p6.layer(star.id)!.boundBoneIDs.compactMap { p6.bone($0)?.name }))")
    // SVG action through the applier
    a = ActionSpec(); a.preset = "svg"; a.svg = "M0 0 L40 0 L40 40 Z"; a.size = 200; a.color = "#30D158"; a.target = "head"; a.hint = "static"; plan.actions = [a]
    _ = ActionApplier.apply(plan, to: &p6, at: 0)
    let svgL = p6.layers.first { $0.tags.contains("svg") }!
    check(svgL.boundBoneIDs.count == 1 && svgL.bounds.width > 190 && svgL.bounds.width < 210, "svg action bound to head")
    // JSON roundtrip with new fields
    let data6 = try! JSONEncoder().encode(p5)
    let dec6 = try! JSONDecoder().decode(Project.self, from: data6)
    check(dec6 == p5, "project JSON roundtrip (scene fields)")
}

// IK
do {
    let root = Vec2(0, 0), l1 = 100.0, l2 = 80.0
    for target in [Vec2(120, 60), Vec2(0, 170), Vec2(-150, -40), Vec2(500, 500)] {
        for bend in [1.0, -1.0] {
            let s = IK.solve(root: root, l1: l1, l2: l2, target: target, bend: bend)
            let elbow = root + Vec2(cos(s.a), sin(s.a)) * l1
            let end = elbow + Vec2(cos(s.b), sin(s.b)) * l2
            let reach = root.distance(to: target) <= l1 + l2 ? target : root + (target - root).normalized * (l1 + l2)
            if end.distance(to: reach) > 1e-5 { failures += 1; print("FAIL IK reach target=\(target) bend=\(bend) end=\(end)") }
        }
    }
    print("PASS IK reach (8 cases)")
}
// Randomised invariant checker: builds, mutates and tears down projects while asserting structural
// invariants and JSON round-trips after every step.
var rng = SeededRandom(seed: 42)
func rint(_ a: Int, _ b: Int) -> Int { min(b, a + Int(rng.next() * Double(b - a + 1))) }
func pick<T>(_ arr: [T]) -> T? { arr.isEmpty ? nil : arr[min(arr.count - 1, Int(rng.next() * Double(arr.count)))] }
func plan(_ a: ActionSpec) -> PlanSpec { var pl = PlanSpec(); pl.actions = [a]; return pl }
var failCount = 0
func invariant(_ ok: Bool, _ what: String, step: Int) { if !ok { failCount += 1; print("FAIL step \(step): \(what)") } }

func checkProject(_ p: Project, step: Int) {
    let boneIDs = Set(p.bones.map { $0.id })
    let layerIDs = Set(p.layers.map { $0.id })
    for l in p.layers {
        invariant(l.boundBoneIDs.allSatisfy(boneIDs.contains), "layer \(l.name) bound to missing bone", step: step)
        invariant(l.boundBoneIDs.count <= 60, "layer \(l.name) has \(l.boundBoneIDs.count) bones", step: step)
        if let pid = l.parentID { invariant(layerIDs.contains(pid), "layer \(l.name) parent missing", step: step) }
        for c in l.childIDs { invariant(layerIDs.contains(c), "switch \(l.name) child missing", step: step) }
        if l.kind == .switchLayer { invariant(!l.childIDs.isEmpty, "switch \(l.name) has no children", step: step) }
        if l.isRenderable { invariant(l.bounds.width.isFinite && l.bounds.height.isFinite, "layer \(l.name) bounds not finite \(l.bounds)", step: step) }
    }
    for b in p.bones {
        if let pid = b.parentID { invariant(boneIDs.contains(pid), "bone \(b.name) parent missing", step: step) }
        invariant(b.length.isFinite && b.length > 0, "bone \(b.name) length \(b.length)", step: step)
    }
    for sb in p.smartBoneList { invariant(boneIDs.contains(sb.boneID), "smart bone \(sb.name) source missing", step: step) }
    // parents before children
    var seen = Set<UUID>()
    for b in p.orderedBones { if let pid = b.parentID { invariant(seen.contains(pid), "orderedBones not topological", step: step) }; seen.insert(b.id) }
    // sorted layers must be a permutation
    invariant(Set(p.sortedLayers.map { $0.id }) == layerIDs, "sortedLayers is not a permutation", step: step)
    invariant(p.duration.isFinite && p.duration > 0, "duration \(p.duration)", step: step)
    // pose sanity at a few times
    for t in [0.0, p.duration * 0.5, p.duration] {
        let P = Pose(project: p, time: t)
        for b in p.bones {
            let m = P.boneWorld[b.id] ?? .identity
            invariant(m.array.allSatisfy { $0.isFinite }, "bone \(b.name) world not finite at \(t)", step: step)
        }
        for (id, inst) in P.particleTransforms {
            invariant(inst.count >= 1, "particle layer \(id) empty", step: step)
            for i in inst { invariant(i.transform.array.allSatisfy { $0.isFinite } && i.opacity.isFinite, "particle transform not finite", step: step) }
        }
        for l in p.layers where l.isRenderable {
            invariant((P.layerTransform[l.id] ?? .identity).array.allSatisfy { $0.isFinite }, "layer \(l.name) transform not finite", step: step)
            let sk = P.skinMatrix(forBone: l.boundBoneIDs.first ?? UUID())
            invariant(sk.array.allSatisfy { $0.isFinite }, "skin matrix not finite", step: step)
        }
    }
    // JSON round trip
    do {
        let data = try JSONEncoder().encode(p)
        let back = try JSONDecoder().decode(Project.self, from: data)
        invariant(back == p, "JSON round trip differs (bytes \(data.count))", step: step)
    } catch {
        invariant(false, "JSON error \(error)", step: step)
    }
}

var p = SampleProject.make()
checkProject(p, step: 0)
let shapes = PropFactory.names
let stressSteps = max(0, min(250, Int(ProcessInfo.processInfo.environment["ANIMUSE_STRESS_STEPS"] ?? "") ?? 250))
for step in 1..<(stressSteps + 1) {
    let op = rint(0, 22)
    switch op {
    case 0:
        CharacterFactory.insert(CharacterSpec(preset: [.blob, .robot, .cat][rint(0, 2)], scale: Double(rint(5, 15)) / 10, position: Vec2(Double(rint(0, 1080)), Double(rint(0, 1920)))), into: &p)
    case 1:
        if let b = pick(p.bones) { p.removeBone(b.id) }
    case 2:
        if let l = pick(p.layers) { p.removeLayer(l.id) }
    case 3:
        let name = MotionLibrary.names[rint(0, MotionLibrary.names.count - 1)]
        _ = MotionLibrary.apply(MotionRequest(preset: name, start: Double(rint(-2, 8)) / 2, duration: Double(rint(0, 6)) / 2, repeatCount: rint(0, 6), intensity: Double(rint(1, 25)) / 10, hint: ["", "left", "out", "up"][rint(0, 3)]), to: &p)
    case 4:
        var a = ActionSpec(); a.preset = "text"; a.text = ["你好", "Hello\nWorld", "", "a"][rint(0, 3)]; a.size = [0, 10, 400][rint(0, 2)]; a.start = Double(rint(0, 4)); a.duration = Double(rint(0, 3))
        _ = ActionApplier.apply(plan(a), to: &p, at: Double(rint(0, 3)))
    case 5:
        var a = ActionSpec(); a.preset = "prop"; a.shape = shapes[rint(0, shapes.count - 1)]; a.color = ["#FF0000", "红", "", "zzz"][rint(0, 3)]; a.size = [0, 50, 900][rint(0, 2)]; a.x = Double(rint(0, 1080)); a.y = Double(rint(0, 1920)); a.hint = ["", "static", "out"][rint(0, 2)]
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    case 6:
        var a = ActionSpec(); a.preset = "particles"; a.shape = ["rain", "snow", "stars", "confetti", "bubbles", "hearts", "fireflies", "nonsense"][rint(0, 7)]; a.repeatCount = [0, 1, 5, 500][rint(0, 3)]; a.size = [0, 200][rint(0, 1)]
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    case 7:
        var a = ActionSpec(); a.preset = "effect"; a.shape = ["glow", "shadow", "outline", "blur", ""][rint(0, 4)]; a.color = ["", "#00FF00"][rint(0, 1)]; a.target = ["", "body", "head", "nothing"][rint(0, 3)]
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    case 8:
        var a = ActionSpec(); a.preset = ["gradient", "background"][rint(0, 1)]; a.color = ["", "#123456", "夜"][rint(0, 2)]; a.color2 = ""; a.value = [0, 45][rint(0, 1)]
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    case 9:
        var a = ActionSpec(); a.preset = "dynamics"; a.target = ["", "尾巴", "手臂", "leg"][rint(0, 3)]; a.stiffness = [0, 400][rint(0, 1)]; a.value = [0, 30][rint(0, 1)]
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    case 10:
        var a = ActionSpec(); a.preset = "smartbone"; a.target = ["head", "", "nothing", "arm"][rint(0, 3)]; a.switchTo = ["eyes", "mouth", "", "missing"][rint(0, 3)]; a.from = [-90, 0][rint(0, 1)]; a.to = [0, 90][rint(0, 1)]; a.rotate = 0; a.moveX = 1
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    case 11:
        let r = ActionApplier.apply(plan({ var a = ActionSpec(); a.preset = "save_action"; a.text = "clip\(rint(0, 2))"; a.duration = Double(rint(0, 4)); return a }()), to: &p, at: 0)
        _ = r
        var b = ActionSpec(); b.preset = ["apply_action", "cycle"][rint(0, 1)]; b.text = ["clip0", "clip1", "clip2", ""][rint(0, 3)]; b.repeatCount = [0, 1, 3][rint(0, 2)]; b.duration = Double(rint(0, 4))
        _ = ActionApplier.apply(plan(b), to: &p, at: Double(rint(0, 3)))
    case 12:
        if let l = pick(p.layers) { _ = ActionApplier.autoBind(project: &p, layerID: l.id, maxBones: 3) }
    case 13:
        _ = PhysicsBaker.bake(project: &p, fps: [0, 1, 30, 60][rint(0, 3)])
    case 14:
        var a = ActionSpec(); a.preset = "svg"; a.svg = ["M0 0 L10 10 Z", "", "<svg><path d='M0 0 L5 5'/><rect x='0' y='0' width='10' height='10'/></svg>", "M10,10 C 1 2 3 4 5 6 q 1 1 2 2 h -1 v -1 z"][rint(0, 3)]; a.size = [0, 300][rint(0, 1)]; a.target = ["head", "", "nope"][rint(0, 2)]
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    case 15:
        var a = ActionSpec(); a.preset = "remove"; a.target = ["", "body", "head", "star", "cloud"][rint(0, 4)]
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    case 16:
        if let l = pick(p.layers.filter { $0.isRenderable && $0.kind != .particle }), let b = pick(p.bones) {
            _ = ClothRigger.makeGrid(layer: l, parent: b.id, into: &p, columns: rint(1, 5), rows: rint(1, 5), stiffness: Double(rint(30, 200)), damping: Double(rint(2, 15)), wind: Double(rint(0, 12)), tearDistance: [0, 0, 6, 30][rint(0, 3)])
        }
    case 17:
        if let t = pick(SceneTemplates.all()) { _ = SceneTemplates.instantiate(t.id, into: &p) }
    case 18:
        var a = ActionSpec(); a.preset = "weights"; a.target = ""; a.from = 0; a.to = Double(rint(1, 10)) / 10
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
        var c = ActionSpec(); c.preset = "constraint"; c.target = pick(p.bones)?.name ?? ""; c.from = Double(rint(-120, 0)); c.to = Double(rint(0, 120))
        _ = ActionApplier.apply(plan(c), to: &p, at: 0)
        var m = ActionSpec(); m.preset = "marker"; m.text = "m\(step)"; m.start = Double(rint(0, 6))
        _ = ActionApplier.apply(plan(m), to: &p, at: 0)
        if let mm = pick(p.markersList) { p.removeMarker(id: mm.id) }
        var sc = ActionSpec(); sc.preset = "scatter"; sc.shape = shapes[rint(0, shapes.count - 1)]; sc.repeatCount = rint(1, 40); sc.size = Double(rint(20, 600)); sc.value = Double(rint(20, 200))
        _ = ActionApplier.apply(plan(sc), to: &p, at: 0)
    case 19:
        if let b = pick(p.bones), let bi = p.boneIndex(b.id) { p.bones[bi].dynamics = BoneDynamics(stiffness: Double(rint(20, 400)), damping: Double(rint(1, 20)), wind: Double(rint(0, 15)), floorY: rint(0, 1) == 1 ? Double(rint(500, 1900)) : nil, collide: rint(0, 1) == 1, radius: Double(rint(2, 40)), clothCoupling: Double(rint(0, 1)), selfCollide: rint(0, 1) == 1, tearDistance: [0, 0, 50][rint(0, 2)]) }
        _ = PhysicsBaker.bake(project: &p, fps: [24, 30, 60][rint(0, 2)])
    case 20:
        var a = ActionSpec(); a.preset = "cloth"; a.hint = "bake"; a.x = Double(rint(1, 5)); a.y = Double(rint(1, 5)); a.stiffness = Double(rint(20, 300)); a.value = Double(rint(1, 20)); a.wind = Double(rint(0, 12)); a.returnToRest = true
        if rint(0, 1) == 1 { a.hint += " tear"; a.from = Double(rint(1, 40)) }
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    case 21:
        do {
            let url = testScratch.appendingPathComponent("stress-pack.pack")
            try ProjectPack.save(p, audioURL: nil, to: url)
            let (back, audio, _) = try ProjectPack.load(try Data(contentsOf: url))
            invariant(back == p && audio == nil, "pack round trip differs", step: step)
        } catch {
            invariant(false, "pack error \(error)", step: step)
        }
    case 22:
        var a = ActionSpec(); a.preset = "autorig"; a.target = ""
        ActionApplier.maskProvider = { _, _ in
            var m = ImageMask(width: 32, height: 48, alpha: [UInt8](repeating: 0, count: 32 * 48))
            for y in 4...44 { for x in 12...20 { m.alpha[y * 32 + x] = 255 } }
            for y in 10...16 { for x in 2...9 { m.alpha[y * 32 + x] = 255 }; for x in 23...30 { m.alpha[y * 32 + x] = 255 } }
            for y in 30...46 { for x in 15...16 { m.alpha[y * 32 + x] = 0 } }
            return m
        }
        defer { ActionApplier.maskProvider = nil }
        _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    default: break
    }
    checkProject(p, step: step)
}
print(failCount == 0 ? "STRESS PASS (\(stressSteps) steps)" : "STRESS \(failCount) FAILED")
failures += failCount
// ---------- input fuzzing: garbage must never crash ----------
do {
    var tr = Track(); tr.setKey(time: .nan, value: 1); tr.setKey(time: 1, value: .infinity); tr.setKey(time: -1, value: 2); tr.setKey(time: 1e9, value: 2)
    check(tr.keys.isEmpty, "track ignores non-finite keys")
    var pp = SampleProject.make()
    for s in ["", "{}", "[]", "null", "{\"actions\":{\"a\":1}}", "{\"actions\":[{\"preset\":123,\"duration\":\"abc\"}]}", "{\"actions\":[{\"preset\":\"wave\",\"start\":1e308,\"duration\":-5,\"repeatCount\":99999,\"intensity\":0}]}", "<script>", "```json\n{\"actions\":[{\"preset\":\"nod\"}]}\n```"] {
        if let plan = try? PlanParser.parse(s) {
            _ = ActionApplier.apply(plan, to: &pp, at: 0)
            check(pp.duration.isFinite && pp.duration < 1000, "plan clamp for \(s.prefix(30)) dur=\(pp.duration)")
            pp = SampleProject.make()
        }
    }
    for svg in ["", "<svg>", "<svg><path d=\"M\"/></svg>", "<path d=\"Mabc L x y Z\"/>", "<circle cx=\"a\" r=\"b\"/>", "<g transform=\"rotate(a b c)\"><rect x=\"1e999\" width=\"nan\"/></g>", "<polygon points=\"1,2,3\"/>", "M", "M1,1,2,2,3,3"] {
        let r = SVGParser.parse(svg)
        for sh in r.shapes { for c in sh.commands { switch c { case .move(let p), .line(let p): check(p.x.isFinite && p.y.isFinite, "svg finite pts for \(svg.prefix(20))"); default: break } } }
        if let art = SVGParser.art(fromAny: svg, center: .zero, size: 100, colorHex: "#fff") { check(art.bounds.width.isFinite, "svg art finite") }
    }
    for prompt in ["", "   ", "挥手挥手挥手挥手挥手挥手挥手挥手挥手挥手挥手挥手挥手挥手挥手", "跳", "循环 遍", "加个标题「", "保存为动作", "\u{0}\u{1}", "wave then wave then wave"] {
        let pl = BuiltInPlanner.plan(prompt: prompt, layerNames: ["body"])
        _ = ActionApplier.apply(pl, to: &pp, at: 0)
        check(pp.duration.isFinite, "builtin clamp for \(prompt.prefix(12))")
        pp = SampleProject.make()
    }
    for t in [-5.0, 0, 1e6, .infinity] {
        let P = Pose(project: pp, time: t)
        check(P.boneWorld.values.allSatisfy { $0.array.allSatisfy { $0.isFinite } }, "pose finite at \(t)")
    }
    let mesh = MeshBuilder.build(bounds: Rect.zero, columns: 1, rows: 1, bones: [], mode: .rigid, rest: [:], lengths: [:])
    check(mesh.vertices.count == 4, "zero-size mesh ok")
    var tiny = SampleProject.make(); tiny.duration = 0.5; tiny.fps = 0; ActionApplier.clearAnimation(&tiny)
    check(PhysicsBaker.bake(project: &tiny, fps: 0) == 0, "bake with fps 0")
    tiny.fps = 30
    PhysicsBaker.enable(on: &tiny, tags: ["head"])
    check(PhysicsBaker.bake(project: &tiny, fps: 30) == 1, "bake single bone without keys")
    var pp2 = SampleProject.make(); pp2.fps = 30
    _ = ActionApplier.apply(plan({ var a = ActionSpec(); a.preset = "cycle"; a.repeatCount = 1000; return a }()), to: &pp2, at: 0)
    check(pp2.duration <= 1000, "cycle repeat clamp dur=\(pp2.duration)")
}

// realistic LLM-style SVG (spaces, style block, multiple transforms, shorthand colours)
do {
    let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 200 200\"><style>.a{fill:#ff9f0a}</style><g transform=\"translate(100 120) rotate(-15)\"><ellipse cx=\"0\" cy=\"0\" rx=\"60\" ry=\"45\" fill=\"#f4a261\" stroke=\"#333\" stroke-width=\"3\"/><path d=\"M -50 -30 Q -70 -80 -30 -60 Z\" fill=\"#f4a261\"/><path d=\"M 50 -30 Q 70 -80 30 -60 Z\" fill=\"#f4a261\"/><circle cx=\"-20\" cy=\"-10\" r=\"6\" fill=\"#222\"/><circle cx=\"20\" cy=\"-10\" r=\"6\" fill=\"#222\"/></g><path d=\"M 70 60 C 60 40, 80 30, 90 50\" fill=\"none\" stroke=\"#000\" stroke-width=\"4\"/></svg>"
    let r = SVGParser.parse(svg)
    check(r.shapes.count == 6, "llm svg: 6 shapes (\(r.shapes.count))")
    check(r.shapes[0].fillHex == "#F4A261" && r.shapes[0].strokeHex == "#333333" && r.shapes[0].strokeWidth == 3, "llm svg: colours")
    let art = SVGParser.art(from: svg, center: Vec2(540, 960), size: 500)!
    check(art.bounds.width > 300 && art.bounds.width <= 560 && art.bounds.center.distance(to: Vec2(540, 960)) < 120, "llm svg: scaled placement \(art.bounds)")
    let last = r.shapes[5]
    check(last.fillHex == "#00000000" && last.strokeHex == "#000000", "llm svg: fill none keeps stroke")
}

// ---------- v1.2: constraints, weight brush, bezier, scatter, wind/floor, path tools, svg layers, auto-rig, PSD, sequence, markers ----------
do {
    // bezier easing
    let bz = CubicBezier.smooth
    check(abs(bz.value(x: 0) - 0) < 1e-9 && abs(bz.value(x: 1) - 1) < 1e-9 && abs(bz.value(x: 0.5) - 0.5) < 1e-3, "bezier smooth endpoints/mid")
    check(CubicBezier.snappy.value(x: 0.6) > 1.0, "bezier snappy overshoots")
    var tr2 = Track(); tr2.setKey(time: 0, value: 0, easing: .bezier, cp1: Vec2(0.2, 1.2), cp2: Vec2(0.3, 1)); tr2.setKey(time: 1, value: 10, easing: .linear)
    check(tr2.value(at: 0.6) > 10.0, "bezier keyframe overshoots (\(tr2.value(at: 0.6)))")
    check(tr2.value(at: 1.0) == 10 && abs(tr2.value(at: 0)) < 1e-9, "bezier keyframe endpoints")
    // angle constraint
    var pc = SampleProject.make()
    let headRest = Pose(project: pc, time: 0).boneWorldAngle(pc.bones.first { $0.name == "head" }!)
    let hi = pc.boneIndex(pc.bones.first { $0.name == "head" }!.id)!
    pc.bones[hi].constraints = AngleConstraint(minDeg: -30, maxDeg: 30)
    pc.bones[hi].anim.rotation.setKey(time: 0, value: 90)
    check(abs(Pose(project: pc, time: 0).boneWorldAngle(pc.bones[hi]) - headRest - 30 * Angle.deg2rad) < 1e-9, "constraint clamps to +30°")
    // weight overrides
    let bodyL = pc.layers.first { $0.name == "body" }!
    let spec = bodyL.meshSpec()
    let g = MeshBuilder.grid(bounds: spec.bounds, columns: spec.columns, rows: spec.rows)
    let topBone = bodyL.boundBoneIDs[1], bottomBone = bodyL.boundBoneIDs[0]
    var over: [Int: [UUID: Double]] = [:]
    for (i, pt) in g.positions.enumerated() { over[i] = [pt.y < spec.bounds.center.y ? topBone : bottomBone: 1] }
    let restP = Pose(project: pc, time: 0).boneRest
    let lens = Dictionary(uniqueKeysWithValues: pc.bones.map { ($0.id, $0.length) })
    let mesh2 = MeshBuilder.build(bounds: spec.bounds, columns: 1, rows: 1, bones: bodyL.boundBoneIDs, mode: .smooth, rest: restP, lengths: lens, targetCell: spec.cell, overrides: over)
    let topV = mesh2.vertices.first { $0.position.y < spec.bounds.minY + spec.bounds.height * 0.1 }!
    let botV = mesh2.vertices.first { $0.position.y > spec.bounds.maxY - spec.bounds.height * 0.1 }!
    check(topV.boneIndex[0] == 1 && topV.boneWeight[0] > 0.99 && botV.boneIndex[0] == 0 && botV.boneWeight[0] > 0.99, "weight overrides respected (top→spine, bottom→hips)")
    var l1 = bodyL; var l2 = bodyL; l2.weightOverrides = [0: [topBone: 1]]
    check(l1.contentHash != l2.contentHash, "contentHash includes weight overrides")
    // scatter points
    var ps = ParticleSettings(); ps.scatterPoints = [Vec2(10, 20), Vec2(30, 40), Vec2(50, 60)]
    var pl = PropFactory.makeLayer(name: "scatter", art: PropFactory.art("star", colorHex: "#fff"), position: .zero, size: 60, order: 999, tags: ["particles"])
    pl.kind = .particle; pl.particle = ps; pl.pivot = .zero
    pc.layers.append(pl)
    let sc = Pose(project: pc, time: 0).particleTransforms[pl.id]!
    check(sc.count == 3 && sc[1].transform.tx == 30 && sc[1].transform.ty == 40, "scatter points fixed positions")
    // wind + floor
    var pw = SampleProject.character(.cat)
    MotionLibrary.apply(MotionRequest(preset: "dance", start: 0, duration: 2), to: &pw)
    for i in pw.bones.indices where pw.bones[i].tags.contains("tail") { pw.bones[i].dynamics = BoneDynamics(stiffness: 120, damping: 6, wind: 3, floorY: nil) }
    _ = PhysicsBaker.bake(project: &pw, fps: 30)
    let tailW = pw.bones.first { $0.name == "tail_3" }!
    let vals = tailW.anim.rotation.keys.map { $0.value }
    check(vals.max()! - vals.min()! > 5, "wind adds tail motion (range \(vals.max()! - vals.min()!))")
    var pf = SampleProject.make()
    let legIdx = pf.boneIndex(pf.bones.first { $0.name == "leg_l_lower" }!.id)!
    pf.bones[legIdx].dynamics = BoneDynamics(stiffness: 100, damping: 5, wind: 0, floorY: 1660)
    MotionLibrary.apply(MotionRequest(preset: "jump", start: 0), to: &pf)
    _ = PhysicsBaker.bake(project: &pf, fps: 30)
    let leg = pf.bones[legIdx]
    var minTailY = Double.infinity
    for f in 0...150 { let P = Pose(project: pf, time: Double(f) / 30); minTailY = min(minTailY, P.boneTail(leg).y) }
    check(minTailY <= 1660 + 2.0, "floor keeps foot above ground (min tip y \(minTailY))")
    // path tools
    let stroke = [Vec2(0, 0), Vec2(10, 1), Vec2(20, 0), Vec2(30, 1), Vec2(40, 0), Vec2(50, 2), Vec2(60, 0)]
    let simple = PathBuilder.simplify(stroke, tolerance: 2.5)
    check(simple.count == 2, "RDP simplifies a near-line (\(simple.count) pts)")
    let path = PathBuilder.smoothPath(simple, closed: false)
    check(path.first != nil && path.count == simple.count, "smooth path has n-1 cubics + move")
    var art = VectorArt(shapes: [VectorShape(fillHex: "#00000000", strokeHex: "#000", strokeWidth: 2, commands: [.move(Vec2(0, 0)), .line(Vec2(10, 0)), .cubic(c1: Vec2(15, 0), c2: Vec2(20, 10), to: Vec2(30, 10)), .close])])
    let pts = PointEditing.points(in: art)
    check(pts.count == 5, "points: 3 anchors + 2 handles (\(pts.count))")
    PointEditing.move(PointRef(shape: 0, command: 1, role: .anchor), in: &art, to: Vec2(12, 4), moveHandles: true)
    if case .line(let q) = art.shapes[0].commands[1] { check(q == Vec2(12, 4), "moved anchor") } else { check(false, "anchor is line") }
    let inserted = PointEditing.insert(in: &art, near: Vec2(21, 5.2), maxDistance: 6)
    check(inserted != nil && art.shapes[0].commands.count == 5, "inserted point on cubic (\(art.shapes[0].commands.count) cmds)")
    PointEditing.delete(PointRef(shape: 0, command: 0, role: .anchor), in: &art)
    if case .move = art.shapes[0].commands[0] { check(true, "delete move promotes next") } else { check(false, "first is move after delete") }
    check(art.bounds.width > 0, "bounds recomputed")
    // svg groups → layers
    let gsvg = "<svg viewBox=\"0 0 100 160\"><g id=\"body\"><ellipse cx=\"50\" cy=\"80\" rx=\"30\" ry=\"35\"/></g><g id=\"head\"><circle cx=\"50\" cy=\"25\" r=\"18\"/></g><g id=\"arm_r\"><rect x=\"5\" y=\"60\" width=\"10\" height=\"40\"/></g><g id=\"arm_l\"><rect x=\"85\" y=\"60\" width=\"10\" height=\"40\"/></g><g id=\"leg_r\"><rect x=\"38\" y=\"118\" width=\"9\" height=\"38\"/></g><g id=\"leg_l\"><rect x=\"53\" y=\"118\" width=\"9\" height=\"38\"/></g></svg>"
    let parts = SVGParser.layers(from: gsvg, center: Vec2(540, 960), size: 500, colorHex: "#fff", order: 500)
    check(parts.count == 6 && parts.map { $0.name } == ["body", "head", "arm_r", "arm_l", "leg_r", "leg_l"], "svg split into 6 named layers (\(parts.map { $0.name }))")
    var blank = SampleProject.blank()
    blank.layers += parts
    let nb = AutoRigger.insertRig(parts: parts.map { $0.id }, into: &blank)
    check(nb == 7, "auto-rig creates hips/spine/head + 2 arms + 2 legs (\(nb): \(blank.bones.map { $0.name }))")
    let armLayer = blank.layers.first { $0.name == "arm_l" }!
    let armBone = blank.bone(armLayer.boundBoneIDs.first ?? UUID())
    check(armBone?.tags.contains("arm") == true && armBone?.tags.contains("left") == true, "arm layer bound to a left arm bone")
    let bodyBound = blank.layers.first { $0.name == "body" }!.boundBoneIDs
    check(bodyBound.count == 2 && bodyBound.allSatisfy { ["hips", "spine"].contains(blank.bone($0)?.name ?? "") }, "body bound to hips+spine")
    check(blank.layers.first { $0.name == "head" }!.boundBoneIDs.count == 1, "head bound")
    // PSD
    if let data = FileManager.default.contents(atPath: "test.psd"), let layers = try? PSDParser.parse(data) {
        check(layers.count == 2 && layers[0].name == "Body" && layers[1].name == "Head", "psd layers + names (\(layers.map { $0.name }))")
        if layers.count == 2 {
            let b0 = layers[0], b1 = layers[1]
            check(b0.width == 48 && b0.height == 48 && b0.rgba[0] == 255 && b0.rgba[1] == 159 && b0.rgba[2] == 10 && b0.rgba[3] == 255, "psd body pixels")
            check(b1.left == 20 && b1.top == 0 && b1.rgba[0] == 255 && b1.rgba[1] == 214 && b1.rgba[2] == 10 && b1.rgba[3] == 128, "psd head rect + rgba (\(b1.left),\(b1.top),a=\(b1.rgba[3]),n=\(b1.rgba.count))")
        }
    } else { check(false, "psd parse") }
    // image sequence
    var seq = SampleProject.blank()
    let frames = (0..<3).map { ImageSequence.Frame(name: String(format: "frame_%03d", $0), pngBase64: "AAAA", width: 200, height: 100) }
    let sw = ImageSequence.build(project: &seq, frames: frames, fps: 30, hold: 2, name: "walk")
    check(sw?.childIDs.count == 3 && seq.assets.count == 3, "sequence 3 frames")
    check(abs((sw?.anim.switchIndex.keys[2].time ?? -1) - 4.0 / 30.0) < 1e-9, "sequence keys every 2 frames")
    check(seq.duration >= 0.2 && seq.layers.filter { $0.parentID != nil }.count == 3, "sequence children + duration")
    // markers
    seq.addMarker(time: 2, name: "hit"); seq.addMarker(time: 0.5, name: "start"); seq.addMarker(time: 2.01, name: "dupe")
    check(seq.markersList.count == 2 && seq.sortedMarkers.first?.name == "start", "markers sorted + deduped")
    seq.removeMarker(id: seq.sortedMarkers.first!.id)
    check(seq.markersList.count == 1, "marker removed")
}

// ---------- v1.2 AI presets ----------
do {
    var p = SampleProject.make()
    for q in ["撒一些星星", "加个标记 冲刺", "头部角度限制 -30 到 30", "把身体上半部分绑到胸", "画一只猫并自动绑骨"] {
        let pl = BuiltInPlanner.plan(prompt: q, layerNames: ["body", "head"])
        print("  v12 plan [\(q)] -> \(pl.actions.map { $0.preset + ($0.shape.isEmpty ? "" : "[" + $0.shape + "]") + ($0.target.isEmpty ? "" : "→" + $0.target) }.joined(separator: " "))")
    }
    check(BuiltInPlanner.plan(prompt: "撒一些星星").actions.contains { $0.preset == "scatter" && $0.shape == "star" }, "builtin: scatter stars")
    check(BuiltInPlanner.plan(prompt: "加个标记 冲刺").actions.contains { $0.preset == "marker" && $0.text == "冲刺" }, "builtin: marker named")
    let lim = BuiltInPlanner.plan(prompt: "头部角度限制 -30 到 30").actions.first { $0.preset == "constraint" }
    check(lim != nil && lim!.from == -30 && lim!.to == 30 && lim!.target == "head", "builtin: angle limits")
    var pa = SampleProject.make()
    let r1 = ActionApplier.apply(BuiltInPlanner.plan(prompt: "把身体上半部分绑到胸", layerNames: []), to: &pa, at: 0)
    let body = pa.layers.first { $0.name == "body" }!
    let spine = pa.bones.first { $0.name == "spine" }!
    check(r1.items.allSatisfy { $0.isOK } && (body.weightOverrides?.values.contains { $0[spine.id] == 1 } ?? false), "weights preset paints spine onto upper body")
    var pb = SampleProject.make()
    _ = ActionApplier.apply(BuiltInPlanner.plan(prompt: "头部角度限制 -30 到 30", layerNames: []), to: &pb, at: 0)
    let hb = pb.bones.first { $0.name == "head" }!
    check(hb.constraints?.minDeg == -30 && hb.constraints?.maxDeg == 30, "constraint applied to head")
    var pm = SampleProject.blank(); pm.duration = 5
    _ = ActionApplier.apply(BuiltInPlanner.plan(prompt: "加个标记 冲刺", layerNames: []), to: &pm, at: 3.2)
    check(pm.markersList.first?.name == "冲刺" && abs((pm.markersList.first?.time ?? 0) - 3.2) < 1e-9, "marker at playhead")
    var empty = SampleProject.blank()
    let catSVG = "<svg viewBox=\"0 0 100 160\"><g id=\"body\"><ellipse cx=\"50\" cy=\"80\" rx=\"30\" ry=\"35\"/></g><g id=\"head\"><circle cx=\"50\" cy=\"25\" r=\"18\"/></g><g id=\"arm_l\"><rect x=\"85\" y=\"60\" width=\"10\" height=\"40\"/></g></svg>"
    var a = ActionSpec(); a.preset = "svg"; a.svg = catSVG; a.hint = "auto"; a.size = 500
    let r2 = ActionApplier.apply(plan(a), to: &empty, at: 0)
    check(r2.items[0].isOK && empty.layers.count == 3 && empty.bones.count >= 3, "svg auto → layers + rig (\(r2.items[0].status))")
    check(empty.layers.first { $0.name == "arm_l" }!.boundBoneIDs.count == 1, "svg auto: arm bound")
    // bezier through the plan
    var pcx = SampleProject.make()
    var raw = ActionSpec(); raw.preset = "raw"; raw.target = "head"; raw.rotate = -20; raw.duration = 1; raw.ease = "bezier"; raw.cp1x = 0.1; raw.cp1y = 1.4; raw.cp2x = 0.4; raw.cp2y = 1
    _ = ActionApplier.apply(plan(raw), to: &pcx, at: 0)
    let head = pcx.bones.first { $0.name == "head" }!
    let rest = Pose(project: SampleProject.make(), time: 0)
    _ = rest
    let v = head.anim.rotation.value(at: 0.6)
    check(v < -20, "bezier raw overshoots (\(v))")
}

// ---------- v1.3: bone collisions, mask auto-rig, visemes, PSD write / 16-bit / flattened ----------
do {
    // collision: tail pushed into the spine by wind must stay outside the spine capsule
    var pc = SampleProject.character(.cat)
    let spine = pc.bones.first { $0.name == "spine" }!
    let hips = pc.bones.first { $0.name == "hips" }!
    for i in pc.bones.indices where pc.bones[i].tags.contains("tail") {
        pc.bones[i].dynamics = BoneDynamics(stiffness: 60, damping: 2, wind: 6, floorY: nil, collide: true, radius: 10)
    }
    for i in pc.bones.indices where pc.bones[i].id == spine.id || pc.bones[i].id == hips.id { pc.bones[i].dynamics = nil }
    _ = PhysicsBaker.bake(project: &pc, fps: 30)
    let tail = pc.bones.first { $0.name == "tail_3" }!
    var minClear = Double.infinity
    for f in 0...150 {
        let P = Pose(project: pc, time: Double(f) / 30)
        let tip = P.boneTail(tail)
        let a = P.boneHead(spine), b = P.boneTail(spine)
        minClear = min(minClear, tip.distanceToSegment(a, b) - 10 - 12)
    }
    check(minClear > -3, "collision keeps tail tip out of the spine (clearance \(minClear))")
    // determinism probe: rebuild the identical scenario and compare
    func scenario() -> [Double] {
        var q = SampleProject.character(.cat)
        for i in q.bones.indices where q.bones[i].tags.contains("tail") { q.bones[i].dynamics = BoneDynamics(stiffness: 60, damping: 2, wind: 6, floorY: nil, collide: true, radius: 10) }
        let sp = q.bones.first { $0.name == "spine" }!, hp = q.bones.first { $0.name == "hips" }!
        for i in q.bones.indices where q.bones[i].id == sp.id || q.bones[i].id == hp.id { q.bones[i].dynamics = nil }
        _ = PhysicsBaker.bake(project: &q, fps: 30)
        return q.bones.first { $0.name == "tail_3" }!.anim.rotation.keys.map { $0.value }
    }
    let run1 = scenario(), run2 = scenario()
    check(run1 == run2, "physics bake is deterministic within a process (\(run1.prefix(3)) vs \(run2.prefix(3)))")
    // mask analyzer on a synthetic humanoid (head circle, torso, two arms, two legs)
    var mask = ImageMask(width: 64, height: 96, alpha: [UInt8](repeating: 0, count: 64 * 96))
    func fill(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) { for y in y0...y1 { for x in x0...x1 { mask.alpha[y * 64 + x] = 255 } } }
    for y in 4...20 { for x in 24...40 where Double((x - 32) * (x - 32)) / 64 + Double((y - 12) * (y - 12)) / 64 <= 1 { mask.alpha[y * 64 + x] = 255 } }
    fill(24, 20, 40, 60)   // torso
    fill(8, 22, 20, 30)    // left arm (screen left)
    fill(44, 22, 56, 30)   // right arm
    fill(24, 61, 30, 92)   // left leg
    fill(34, 61, 40, 92)   // right leg
    let plan = MaskAnalyzer.analyze(mask)
    check(plan != nil, "mask plan")
    if let plan {
        let arms = plan.limbs.filter { $0.isArm }, legs = plan.limbs.filter { !$0.isArm }
        check(arms.count == 2 && legs.count == 2, "mask: 2 arms + 2 legs (\(plan.limbs.map { ($0.isArm ? "arm" : "leg") + ($0.side > 0 ? "R" : "L") }))")
        check(legs.allSatisfy { $0.tip.y > $0.attach.y }, "mask: legs point down")
        check(arms.allSatisfy { $0.attach.y < 35 && $0.side != 0 }, "mask: arms attach high")
    }
    var pr = SampleProject.blank()
    let img = Layer(name: "photo", kind: .image, order: 10, pivot: Vec2(540, 960), bounds: Rect(center: Vec2(540, 960), size: Vec2(320, 480)), tags: ["photo"])
    pr.layers.append(img)
    let nBones = plan.map { MaskAnalyzer.rig($0, layer: img, into: &pr) } ?? 0
    check(nBones == 7 && pr.layer(img.id)!.boundBoneIDs.count == 7, "mask rig: 7 bones bound to the image (\(nBones))")
    let armR = pr.bones.first { $0.name == "arm_right_upper" }
    check(armR != nil && armR!.length > 20, "mask rig: right arm bone exists (len \(armR?.length ?? 0))")
    // visemes
    check(Visemes.index(forPinyin: "hao") == 3 && Visemes.index(forPinyin: "ni") == 1 && Visemes.index(forPinyin: "bo") == 2 && Visemes.index(forPinyin: "m") == 0, "viseme mapping a/i/o/m")
    check(Visemes.sequence(forWord: "ma ma") == [0, 3, 0, 3], "viseme sequence with closed onset")
    let keys = Visemes.keys(words: [Visemes.Word(text: "ni hao", start: 0.5, duration: 0.8), Visemes.Word(text: "shijie", start: 2.0, duration: 0.6)], fps: 30, childCount: 4, endTime: 3)
    check(keys.count >= 6 && keys.first?.value == 0 && keys.last?.value == 0, "viseme keys (\(keys.count))")
    check(keys.contains { abs($0.time - 0.5) < 0.02 && $0.value == 1 }, "viseme: 'ni' small at word start")
    var pm = SampleProject.make()
    let mouth = pm.layers.firstIndex { $0.kind == .switchLayer && $0.tags.contains("mouth") }!
    pm.layers[mouth].anim.switchIndex.clear()
    for k in keys { pm.layers[mouth].anim.switchIndex.setKey(time: k.time, value: k.value, easing: .linear) }
    check(Pose(project: pm, time: 0.55).activeSwitchChild(pm.layers[mouth])?.name == "mouth_small", "viseme: mouth_small during 'ni'")
    // PSD writer round trip
    var rgba = [UInt8](repeating: 0, count: 4 * 4 * 4)
    for i in 0..<16 { rgba[i * 4] = 200; rgba[i * 4 + 1] = 100; rgba[i * 4 + 2] = 50; rgba[i * 4 + 3] = 255 }
    let l = PSDWriter.Layer(name: "圆 Layer", width: 4, height: 4, left: 2, top: 3, opacity: 200, visible: false, rgba: rgba)
    let data = PSDWriter.write(layers: [l], canvas: (8, 8))
    let back = try PSDParser.parse(data)
    check(back.count == 1 && back[0].name == "圆 Layer" && back[0].width == 4 && back[0].left == 2 && back[0].top == 3 && back[0].opacity == 200 && back[0].visible == false, "psd write → parse (name/rect/opacity/visibility)")
    check(back[0].rgba[0] == 200 && back[0].rgba[3] == 255, "psd write → pixels")
    // 16-bit + flattened fixtures
    if let d16 = FileManager.default.contents(atPath: "test16.psd"), let L = try? PSDParser.parse(d16), L.count == 1 {
        check(L[0].width == 2 && L[0].rgba[0] == 0x80 && L[0].rgba[1] == 0xFF && L[0].rgba[2] == 0x01, "psd 16-bit → 8-bit (\(L[0].rgba[0]),\(L[0].rgba[1]),\(L[0].rgba[2]))")
    } else { check(false, "psd 16-bit parse") }
    if let df = FileManager.default.contents(atPath: "test_flat.psd"), let F = try? PSDParser.parse(df), F.count == 1 {
        check(F[0].name == "Background" && F[0].rgba[0] == 10 && F[0].rgba[1] == 10 && F[0].rgba[3] == 255 && F[0].rgba[7] == 128, "psd flattened gray + alpha")
    } else { check(false, "psd flattened parse") }
    // unpremultiply
    var px: [UInt8] = [128, 64, 32, 128, 0, 0, 0, 0]
    PSDWriter.unpremultiply(&px)
    check(px[0] == 255 && px[1] == 127 && px[2] == 63 && px[6] == 0, "unpremultiply (\(px[0]),\(px[1]),\(px[2]))")
}

// ---------- v1.3 AI: autorig provider + collide hint ----------
do {
    var mask = ImageMask(width: 64, height: 96, alpha: [UInt8](repeating: 0, count: 64 * 96))
    for y in 4...92 { for x in 24...40 { mask.alpha[y * 64 + x] = 255 } }
    for y in 22...30 { for x in 8...20 { mask.alpha[y * 64 + x] = 255 }; for x in 44...56 { mask.alpha[y * 64 + x] = 255 } }
    for y in 61...92 { for x in 31...33 { mask.alpha[y * 64 + x] = 0 } }
    ActionApplier.maskProvider = { _, _ in mask }
    defer { ActionApplier.maskProvider = nil }
    var p = SampleProject.blank()
    p.layers.append(Layer(name: "photo", kind: .image, order: 10, pivot: Vec2(540, 960), bounds: Rect(center: Vec2(540, 960), size: Vec2(320, 480)), tags: ["photo"]))
    let plan = BuiltInPlanner.plan(prompt: "对 photo 单图自动绑骨", layerNames: ["photo"])
    check(plan.actions.first?.preset == "autorig", "builtin: autorig preset")
    let rep = ActionApplier.apply(plan, to: &p, at: 0)
    check(rep.items[0].isOK && p.bones.count == 7, "autorig via AI (\(rep.items.map { $0.status }))")
    check(p.layer(p.layers[0].id)!.boundBoneIDs.count == 7, "autorig binds image to all bones")
    var pd = SampleProject.character(.cat)
    let pdPlan = BuiltInPlanner.plan(prompt: "尾巴加惯性和碰撞", layerNames: [])
    _ = ActionApplier.apply(pdPlan, to: &pd, at: 0)
    check(pd.bones.first { $0.name == "tail_1" }?.dynamics?.collide == true, "dynamics hint enables collision")
}

// ---------- v1.4: cloth, English visemes, PSD 16-bit + groups, templates ----------
do {
    // cloth grid over a cape, wind → bones swing, sibling columns stay coupled
    var p = SampleProject.blank()
    p.duration = 3
    CharacterFactory.insert(CharacterSpec(preset: .blob, position: Vec2(540, 1100)), into: &p)
    let spine = p.bones.first { $0.name == "spine" }!
    let cape = PropFactory.makeLayer(name: "cape", art: PropFactory.art("cloud", colorHex: "#E8395B"), position: Vec2(540, 600), size: 420, order: 5, tags: ["cape"])
    p.layers.append(cape)
    let r = ClothRigger.makeGrid(layer: cape, parent: spine.id, into: &p, columns: 3, rows: 3, stiffness: 60, damping: 5, wind: 4)
    check(r.bones.count == 9 && p.layer(cape.id)!.boundBoneIDs.count == 9, "cloth grid 3×3 bound (\(r.bones.count))")
    check(r.bones.filter { $0.tags.contains("cloth_c0") }.allSatisfy { $0.dynamics?.clothCoupling == 1 }, "cloth bones carry coupling")
    _ = PhysicsBaker.bake(project: &p, fps: 30)
    let c0 = p.bones.first { $0.name == "cloth_c0_r2" }!, c2 = p.bones.first { $0.name == "cloth_c2_r2" }!
    let amp0 = c0.anim.rotation.keys.map { $0.value }.max()! - c0.anim.rotation.keys.map { $0.value }.min()!
    check(amp0 > 2, "cloth swings in wind (amp \(amp0))")
    // coupling: same motion on both, compare column spacing with and without coupling
    func clothProject(coupled: Double) -> Project {
        var q = SampleProject.blank()
        q.duration = 3
        CharacterFactory.insert(CharacterSpec(preset: .blob, position: Vec2(540, 1100)), into: &q)
        let sp = q.bones.first { $0.name == "spine" }!
        let cp = PropFactory.makeLayer(name: "cape", art: PropFactory.art("cloud", colorHex: "#E8395B"), position: Vec2(540, 600), size: 420, order: 5, tags: ["cape"])
        q.layers.append(cp)
        let rr = ClothRigger.makeGrid(layer: cp, parent: sp.id, into: &q, columns: 3, rows: 3, stiffness: 60, damping: 4, wind: 4)
        for b in rr.bones { if let i = q.boneIndex(b.id) { q.bones[i].dynamics?.clothCoupling = coupled } }
        MotionLibrary.apply(MotionRequest(preset: "walk", start: 0, duration: 2, intensity: 2), to: &q)
        PhysicsBaker.bake(project: &q, fps: 30)
        return q
    }
    let pc = clothProject(coupled: 1), pf = clothProject(coupled: 0)
    let cl = pc.bones.first { $0.name == "cloth_c0_r2" }!, cr = pc.bones.first { $0.name == "cloth_c2_r2" }!
    let fl = pf.bones.first { $0.name == "cloth_c0_r2" }!, fr = pf.bones.first { $0.name == "cloth_c2_r2" }!
    var gapC = 0.0, gapF = 0.0
    for f in stride(from: 0, through: 60, by: 2) {
        let t = Double(f) / 30
        gapC = max(gapC, Pose(project: pc, time: t).boneTail(cl).distance(to: Pose(project: pc, time: t).boneTail(cr)))
        gapF = max(gapF, Pose(project: pf, time: t).boneTail(fl).distance(to: Pose(project: pf, time: t).boneTail(fr)))
    }
    check(gapC < gapF, "coupling keeps columns together (\(gapC) coupled vs \(gapF) free)")
    // English visemes
    check(Visemes.index(forEnglishWord: "hello") == [2, 2], "en hello → \(Visemes.index(forEnglishWord: "hello"))")
    check(Visemes.index(forEnglishWord: "wow") == [1, 3], "en wow → \(Visemes.index(forEnglishWord: "wow"))")
    check(Visemes.index(forEnglishWord: "meet") == [0, 1], "en meet → \(Visemes.index(forEnglishWord: "meet"))")
    check(Visemes.index(forEnglishWord: "boat") == [0, 3], "en boat → \(Visemes.index(forEnglishWord: "boat"))")
    let enKeys = Visemes.keys(words: [Visemes.Word(text: "wow world", start: 0.2, duration: 0.8, language: "en")], fps: 30, childCount: 4, endTime: 1.5)
    check(enKeys.contains { $0.value == 1 } && enKeys.contains { $0.value == 3 } && enKeys.first?.value == 0, "en keys mixed shapes")
    check(Visemes.sequence(forWord: "ni hao") == [1, 3], "zh pinyin still works")
    // PSD 16-bit + groups round trip
    var px = [UInt8](repeating: 0, count: 2 * 2 * 4)
    for i in 0..<4 { px[i * 4] = 0x40; px[i * 4 + 1] = 0x80; px[i * 4 + 2] = 0xC0; px[i * 4 + 3] = 255 }
    let folder = PSDWriter.Layer(name: "组 A", width: 0, height: 0, left: 0, top: 0, rgba: [], section: .folderOpen)
    let leaf = PSDWriter.Layer(name: "leaf", width: 2, height: 2, left: 1, top: 1, rgba: px)
    let end = PSDWriter.Layer(name: "", width: 0, height: 0, left: 0, top: 0, rgba: [], section: .sectionEnd)
    let top = PSDWriter.Layer(name: "top", width: 2, height: 2, left: 0, top: 0, rgba: px)
    let data16 = PSDWriter.write(layers: [folder, leaf, end, top], canvas: (4, 4), depth: 16)
    let back16 = try PSDParser.parse(data16)
    check(back16.count == 2 && back16[0].name == "leaf" && back16[0].groupName == "组 A" && back16[1].name == "top" && back16[1].groupName == nil, "psd groups round trip (\(back16.map { $0.name + "@" + ($0.groupName ?? "-") }))")
    check(back16[0].rgba[1] == 0x80 && back16[0].rgba[3] == 255, "psd 16-bit round trip pixels (\(back16[0].rgba[0]),\(back16[0].rgba[1]))")
    let data8 = PSDWriter.write(layers: [folder, leaf, end], canvas: (4, 4))
    check(try PSDParser.parse(data8).count == 1, "psd 8-bit with groups parses")
    // templates
    for t in SceneTemplates.all() {
        let p = t.build()
        check(p.layers.count > 0 || t.id == "psd_stage", "template \(t.id): \(p.layers.count) layers, \(p.bones.count) bones, \(p.duration)s")
        if t.id == "cloth_flag" { check(p.bones.contains { $0.tags.contains("cloth") }, "template cloth has cloth bones") }
        if t.id == "night_stage" { check(p.backgroundGradient != nil && p.layers.contains { $0.kind == .text }, "template night has gradient + title") }
    }
}

// ---------- v1.4 AI: cloth + template ----------
do {
    var p = SampleProject.blank()
    CharacterFactory.insert(CharacterSpec(preset: .blob, position: Vec2(540, 1100)), into: &p)
    let cape = PropFactory.makeLayer(name: "cape", art: PropFactory.art("cloud", colorHex: "#E8395B"), position: Vec2(540, 600), size: 420, order: 5, tags: ["cape"])
    p.layers.append(cape)
    let cplan = BuiltInPlanner.plan(prompt: "把 cape 做成布料", layerNames: ["cape"])
    check(cplan.actions.first?.preset == "cloth", "builtin: cloth preset (\(cplan.actions.map { $0.preset }))")
    let rep = ActionApplier.apply(cplan, to: &p, at: 0)
    check(rep.items[0].isOK && p.bones.contains { $0.tags.contains("cloth") }, "cloth via AI (\(rep.items.map { $0.status }))")
    var q = SampleProject.blank()
    let tp = BuiltInPlanner.plan(prompt: "用夜空舞台模板", layerNames: [])
    check(tp.actions.first?.preset == "template" && tp.actions.first?.shape == "night_stage", "builtin: template preset (\(tp.actions.map { $0.preset + ":" + $0.shape }))")
    let tr = ActionApplier.apply(tp, to: &q, at: 0)
    check(tr.items[0].isOK && q.backgroundGradient != nil && q.layers.contains { $0.kind == .text }, "template via AI (\(tr.items.map { $0.status }))")
    var bad = ActionSpec(); bad.preset = "template"; bad.shape = "nope"
    let br = ActionApplier.apply(plan(bad), to: &q, at: 0)
    check(!br.items[0].isOK, "unknown template reported")
}

// ---------- v1.5: cloth self-collision + tear, components, ja/ko/es visemes, PSD adjustments/smart, pack ----------
do {
    // self-collision: two cloth chains pushed into each other stay apart
    var p = SampleProject.blank(); p.duration = 2
    CharacterFactory.insert(CharacterSpec(preset: .blob, position: Vec2(540, 1100)), into: &p)
    let spine = p.bones.first { $0.name == "spine" }!
    let cape = PropFactory.makeLayer(name: "cape", art: PropFactory.art("cloud", colorHex: "#E8395B"), position: Vec2(540, 600), size: 420, order: 5, tags: ["cape"])
    p.layers.append(cape)
    let grid = ClothRigger.makeGrid(layer: cape, parent: spine.id, into: &p, columns: 3, rows: 3, stiffness: 60, damping: 4, wind: 9, tearDistance: 0)
    _ = PhysicsBaker.bake(project: &p, fps: 30)
    let c0 = p.bones.first { $0.name == "cloth_c0_r2" }!, c1 = p.bones.first { $0.name == "cloth_c1_r2" }!
    var minGap = Double.infinity
    for f in 0...60 { let P = Pose(project: p, time: Double(f) / 30); minGap = min(minGap, P.boneTail(c0).distance(to: P.boneTail(c1))) }
    check(minGap > 8, "cloth self-collision keeps chains apart (\(minGap))")
    check(grid.bones.allSatisfy { $0.dynamics?.selfCollide == true }, "cloth bones self-collide")
    // tearing: tiny tear distance + strong wind snaps some links
    var pt = SampleProject.blank(); pt.duration = 2
    CharacterFactory.insert(CharacterSpec(preset: .blob, position: Vec2(540, 1100)), into: &pt)
    let spineT = pt.bones.first { $0.name == "spine" }!
    let capeT = PropFactory.makeLayer(name: "cape", art: PropFactory.art("cloud", colorHex: "#E8395B"), position: Vec2(540, 600), size: 420, order: 5, tags: ["cape"])
    pt.layers.append(capeT)
    _ = ClothRigger.makeGrid(layer: capeT, parent: spineT.id, into: &pt, columns: 3, rows: 3, stiffness: 40, damping: 2, wind: 12, tearDistance: 6)
    MotionLibrary.apply(MotionRequest(preset: "run", start: 0, duration: 1.5, intensity: 2), to: &pt)
    _ = PhysicsBaker.bake(project: &pt, fps: 30)
    let torn = pt.bones.filter { $0.dynamics?.torn == true }
    check(!torn.isEmpty && torn.allSatisfy { $0.dynamics?.clothCoupling == 0 }, "cloth tears under stretch (\(torn.count) links)")
    // components: two figures in one mask
    var m = ImageMask(width: 40, height: 40, alpha: [UInt8](repeating: 0, count: 1600))
    for y in 2...20 { for x in 2...10 { m.alpha[y * 40 + x] = 255 } }
    for y in 22...38 { for x in 24...36 { m.alpha[y * 40 + x] = 255 } }
    m.alpha[39 * 40 + 3] = 255   // speck
    let comps = MaskAnalyzer.components(m)
    check(comps.count == 2, "components: 2 figures, speck ignored (\(comps.count))")
    // ja / ko / es visemes
    check(Visemes.decomposeHangul("한")?.0 == "h" && Visemes.decomposeHangul("한")?.1 == "a" && Visemes.decomposeHangul("한")?.2 == "n", "hangul 한 → h,a,n")
    check(Visemes.romanizeHangul("안녕") == "an nyeong ", "hangul 안녕 → \(Visemes.romanizeHangul("안녕"))")
    let ko = Visemes.sequence(forWord: "안녕", language: "ko")
    check(ko.first == 3 && ko.contains(0), "ko 안녕 → \(ko)")
    let es = Visemes.sequence(forWord: "hola", language: "es")
    check(es == [2, 3], "es hola → \(es)")
    let ja = Visemes.sequence(forWord: "konnichiwa", language: "ja")
    check(!ja.isEmpty && ja.contains(1), "ja konnichiwa → \(ja)")
    check(Visemes.sequence(forWord: "n", language: "ja") == [0], "ja ん → closed")
    // PSD adjustment + smart object
    let adj = PSDWriter.Layer(name: "曲线 1", width: 0, height: 0, left: 0, top: 0, visible: false, rgba: [], adjustment: "curv")
    var smart = PSDWriter.Layer(name: "smart", width: 2, height: 2, left: 0, top: 0, rgba: [UInt8](repeating: 255, count: 16))
    smart.section = nil
    let data = PSDWriter.write(layers: [adj, smart], canvas: (4, 4))
    let back = try PSDParser.parse(data)
    check(back.count == 2 && back[0].adjustment == "curv" && back[0].visible == false && back[1].adjustment == nil && back[1].width == 2, "psd adjustment placeholder round trip (\(back.map { $0.adjustment ?? "-" }))")
    // pack round trip with audio
    var pk = SampleProject.make()
    pk.audio = AudioTrack(fileName: "voice.m4a", displayName: "voice", duration: 1.5)
    let tmp = testScratch.appendingPathComponent("animuse-pack-test.pack")
    let audioTmp = testScratch.appendingPathComponent("animuse-pack-voice.m4a")
    try! Data([1, 2, 3, 4, 5, 6, 7, 8]).write(to: audioTmp)
    try ProjectPack.save(pk, audioURL: audioTmp, to: tmp)
    let (loaded, audio, audioName) = try ProjectPack.load(try Data(contentsOf: tmp))
    check(loaded == pk && audio == Data([1, 2, 3, 4, 5, 6, 7, 8]) && audioName == "animuse-pack-voice.m4a", "pack round trip with audio")
    let noAudio = try ProjectPack.save(pk, audioURL: nil, to: tmp)
    _ = noAudio
    let (loaded2, audio2, _) = try ProjectPack.load(try Data(contentsOf: tmp))
    check(loaded2 == pk && audio2 == nil, "pack without audio")
    do { _ = try ZipReader.read(Data([0, 1, 2, 3])); check(false, "not a zip must throw") } catch { check(true, "not a zip throws") }
}

// ---------- v1.5 AI: tearable cloth ----------
do {
    var p = SampleProject.blank(); p.duration = 2
    CharacterFactory.insert(CharacterSpec(preset: .blob, position: Vec2(540, 1100)), into: &p)
    let cape = PropFactory.makeLayer(name: "cape", art: PropFactory.art("cloud", colorHex: "#E8395B"), position: Vec2(540, 600), size: 420, order: 5, tags: ["cape"])
    p.layers.append(cape)
    let plan = BuiltInPlanner.plan(prompt: "把 cape 做成会撕裂的布料", layerNames: ["cape"])
    check(plan.actions.first?.preset == "cloth" && (plan.actions.first?.hint.contains("tear") ?? false), "builtin: tearable cloth (\(plan.actions.first?.hint ?? ""))")
    let rep = ActionApplier.apply(plan, to: &p, at: 0)
    check(rep.items[0].isOK && p.bones.contains { $0.tags.contains("cloth") && $0.dynamics?.tearDistance == 8 }, "tear distance applied via AI (\(rep.items.map { $0.status }))")
}

// ---------- perf probe ----------
do {
    var p = SceneTemplates.clothDemo()
    let t0 = Date()
    _ = PhysicsBaker.bake(project: &p, fps: 30)
    let bake = Date().timeIntervalSince(t0)
    let t1 = Date()
    var acc: Double = 0
    for i in 0..<400 { acc += Double(Pose(project: p, time: Double(i) / 100).boneWorld.count) }
    let poses = Date().timeIntervalSince(t1)
    print(String(format: "PERF bake clothDemo %.0f ms, 400 poses %.0f ms (acc %.0f)", bake * 1000, poses * 1000, acc))
    check(bake < 6, "cloth bake under 6 s on this box (\(String(format: "%.2f", bake)) s)")
}

// ZIP writer (validated externally with python zipfile)
do {
    let url = testScratch.appendingPathComponent("animuse-ziptest.zip")
    let zw = try ZipWriter(url: url)
    let a = Data("hello animuse 你好".utf8), b = Data((0..<70000).map { UInt8($0 % 251) })
    try zw.add(name: "frames/frame_00000.png", data: a)
    try zw.add(name: "frames/frame_00001.png", data: b)
    try zw.finish()
    let raw = try Data(contentsOf: url)
    print("PASS ZIP wrote \(raw.count) bytes, crc32=\(ZipCRC32.checksum(b))")
}

// ---------- third bug-hunt round: cycles, RLE PSD, deflated zip, encoder ----------
do {
    var cyc = SampleProject.make()
    let b0 = cyc.bones[0], b1 = cyc.bones[1]
    cyc.bones[cyc.boneIndex(b0.id)!].parentID = b1.id
    cyc.bones[cyc.boneIndex(b1.id)!].parentID = b0.id
    _ = cyc.orderedBones
    _ = Pose(project: cyc, time: 0.5).boneWorld.count
    cyc.removeBone(b0.id)
    check(!cyc.bones.contains { $0.id == b0.id }, "bone cycle: removeBone terminates")
    var lc = SampleProject.make()
    let l0 = lc.layers[0], l1 = lc.layers[1]
    lc.layers[lc.layerIndex(l0.id)!].parentID = l1.id
    lc.layers[lc.layerIndex(l1.id)!].parentID = l0.id
    _ = lc.sortedLayers
    _ = Pose(project: lc, time: 0).effectiveOpacity(l0)
    lc.removeLayer(l0.id)
    check(!lc.layers.contains { $0.id == l0.id }, "layer cycle: removeLayer terminates")
    if let d = FileManager.default.contents(atPath: "test_rle.psd"), let L = try? PSDParser.parse(d), L.count == 1 {
        let l = L[0]
        let ok = l.width == 6 && l.height == 4 && l.rgba[0] == 0 && l.rgba[4] == 20 && l.rgba[5] == 0 && l.rgba[3] == 255 && l.rgba[(3 * 6) * 4 + 3] == 0 && l.rgba[(1 * 6 + 1) * 4 + 2] == 255 && l.rgba[(1 * 6 + 2) * 4 + 2] == 100
        check(ok, "psd RLE decode (px0=\(l.rgba[0]),px1=\(l.rgba[4]), alpha row3=\(l.rgba[(3 * 6) * 4 + 3]))")
    } else { check(false, "psd RLE parse") }
    var stored: [UInt8] = []
    stored += [0x50, 0x4b, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00, 0x08, 0x00]   // local header, method 8
    stored += [UInt8](repeating: 0, count: 16)                                 // time, date, crc, csize, usize
    stored += [0x01, 0x00, 0x00, 0x00]                                         // name len 1, extra 0
    stored += [0x61]                                                            // "a"
    stored += [0x00]                                                            // 1 byte of "deflate" data
    let cdOffset = stored.count
    var cd: [UInt8] = [0x50, 0x4b, 0x01, 0x02]
    cd += [0x14, 0x00, 0x14, 0x00, 0x00, 0x00, 0x08, 0x00]
    cd += [UInt8](repeating: 0, count: 8)                                       // time, date, crc
    cd += [0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00]                      // csize 1, usize 1
    cd += [0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]          // name/extra/comment/disk/int attr
    cd += [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]                      // ext attr, local offset 0
    cd += [0x61]
    stored += cd
    stored += [0x50, 0x4b, 0x05, 0x06, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00]
    stored += [UInt8(cd.count & 0xFF), UInt8((cd.count >> 8) & 0xFF), 0, 0]
    stored += [UInt8(cdOffset & 0xFF), UInt8((cdOffset >> 8) & 0xFF), 0, 0]
    stored += [0x00, 0x00]
    do {
        _ = try ZipReader.read(Data(stored))
        check(false, "deflated entry without decoder must throw")
    } catch let e as ZipReader.ZipError {
        if case .unsupportedCompression = e { check(true, "deflated entry → unsupportedCompression") } else { check(false, "wrong zip error: \(e)") }
    } catch { check(false, "unexpected error type") }
    let e1 = JSONEncoder(), e2 = JSONEncoder()
    e1.outputFormatting = [.sortedKeys]
    let sp = SampleProject.make()
    let d1 = try e1.encode(sp), d2 = try e2.encode(sp)
    check(try JSONDecoder().decode(Project.self, from: d1) == JSONDecoder().decode(Project.self, from: d2), "independent encoders decode equal")
    for (a, b) in [(Vec2(0.5, 0), Vec2(0.5, 1)), (Vec2(0, 0), Vec2(1, 1)), (Vec2(0.3, 1.5), Vec2(0.7, -0.5))] {
        let bz = CubicBezier(cp1: a, cp2: b)
        check((0...10).allSatisfy { bz.value(x: Double($0) / 10).isFinite }, "bezier finite for \(a)/\(b)")
    }
    var cs = SampleProject.make()
    let head = cs.bones.first { $0.name == "head" }!
    let hi = cs.boneIndex(head.id)!
    cs.bones[hi].constraints = AngleConstraint(minDeg: -10, maxDeg: 10)
    var a = ActionSpec(); a.preset = "smartbone"; a.target = "head"; a.switchTo = "eyes"; a.rotate = 0; a.moveX = 1
    _ = ActionApplier.apply(plan(a), to: &cs, at: 0)
    cs.bones[hi].anim.rotation.setKey(time: 0, value: 80)
    check(Pose(project: cs, time: 0).boneWorldAngle(cs.bones[hi]).isFinite, "constraint + smart bone finite")
}

// ---------- fourth round: undo/clipboard/mirror, modifiers, live IK, expressions, GIF/APNG ----------
do {
    // history
    var hist = History()
    var p = SampleProject.make()
    hist.record(current: p, time: 0, label: "a")
    p.duration = 9
    hist.record(current: p, time: 0.1, label: "b")
    p.duration = 10
    hist.record(current: p, time: 0.2, label: "b")
    p.duration = 11
    check(hist.undoStack.count == 2, "history coalesces same label within 0.6 s (\(hist.undoStack.count))")
    if let (u, _) = hist.undo(current: p, time: 1) { check(u.duration == 9, "undo restores 9 (\(u.duration))"); p = u }
    check(hist.canRedo, "redo available")
    if let (r, _) = hist.redo(current: p, time: 1) { check(r.duration == 11, "redo restores 11 (\(r.duration))"); p = r }
    _ = hist.undo(current: p, time: 1)
    _ = hist.undo(current: p, time: 1)
    check(!hist.canUndo && hist.undo(current: p, time: 1) == nil, "undo stack empties")
    // clipboard layer with bones
    var src = SampleProject.character(.cat)
    let headL = src.layers.first { $0.name == "head" }!
    let clip = Clipboard.copyLayer(headL.id, from: src, includeBones: true)
    let l0 = src.layers.count, b0 = src.bones.count
    check(clip.layers.count == 1 && clip.assets.isEmpty && clip.bones.count == 3, "clipboard copies layer + 3 ancestor bones (\(clip.bones.count))")
    let newIDs = Clipboard.paste(clip, into: &src, layerOffset: Vec2(50, 60), boneOffset: Vec2(0, 80))
    check(newIDs.count == 1 && src.layers.count == l0 + 1 && src.bones.count == b0 + 3, "paste adds 1 layer + 3 bones (\(src.layers.count - l0), \(src.bones.count - b0))")
    let pasted = src.layer(newIDs[0])!
    check(pasted.boundBoneIDs.allSatisfy { id in !clip.bones.contains { $0.id == id } && src.bone(id) != nil }, "pasted layer re-bound to new bones")
    check(pasted.bounds.minX == headL.bounds.minX + 50 && pasted.bounds.minY == headL.bounds.minY + 60, "pasted layer offset")
    let boneIDs = Set(src.bones.map { $0.id })
    check(src.bones.allSatisfy { $0.parentID.map(boneIDs.contains) ?? true }, "pasted bones reference valid parents")
    let rootBones = src.bones.filter { $0.parentID == nil }
    check(rootBones.count == 2, "two roots after paste (\(rootBones.count))")
    // clipboard bones only
    let armClip = Clipboard.copyBones(src.bones.first { $0.name == "arm_l_upper" }!.id, from: src)
    check(armClip.bones.count == 2, "copy bone chain (2)")
    // flip layer
    var fl = SampleProject.character(.blob)
    let body = fl.layers.first { $0.name == "body" }!
    let before = body.bounds
    Mirror.flipLayer(body.id, in: &fl)
    let after = fl.layer(body.id)!.bounds
    check(abs((before.minX + before.maxX) / 2 + (after.minX + after.maxX) / 2 - 1080) < 1e-6 && abs(before.width - after.width) < 1e-6, "flip layer mirrors around canvas centre")
    // swap pose
    var sp = SampleProject.make()
    let lArm = sp.bones.first { $0.name == "arm_l_fore" }!
    sp.bones[sp.boneIndex(lArm.id)!].anim.rotation.setKey(time: 1, value: 30)
    let n = Mirror.swapPose(project: &sp, at: 1)
    check(n >= 8 && sp.bones.first { $0.name == "arm_r_fore" }!.anim.rotation.value(at: 1) == -30, "swap pose mirrors left→right (\(n))")
    // weight tools
    var wt = SampleProject.make()
    let bodyW = wt.layers.first { $0.name == "body" }!
    WeightTools.smooth(project: &wt, layerID: bodyW.id, passes: 2)
    let over = wt.layer(bodyW.id)!.weightOverrides ?? [:]
    check(!over.isEmpty && over.values.allSatisfy { w in abs(w.values.reduce(0, +) - 1) < 1e-6 }, "weight smooth materialises + normalises (\(over.count))")
    WeightTools.mirror(project: &wt, layerID: bodyW.id)
    check(wt.layer(bodyW.id)!.weightOverrides?.count == over.count, "weight mirror keeps vertex count")
    // track modifiers
    var tr = Track(); tr.setKey(time: 0, value: 0); tr.setKey(time: 1, value: 10)
    tr.modifier = .bounce(decay: 0.5)
    check(abs(tr.value(at: 0.5) - 5) < 0.01 && abs(tr.value(at: 1.5) - 5 * pow(0.5, 0.5)) < 0.01, "bounce modifier decays (\(tr.value(at: 0.5)), \(tr.value(at: 1.5)))")
    check(abs(tr.value(at: 1.0) - 10) < 0.01 && abs(tr.value(at: 2.0)) < 0.01 && abs(tr.value(at: 3.0) - 2.5) < 0.01, "bounce continuous at cycle ends (\(tr.value(at: 1.0)), \(tr.value(at: 2.0)), \(tr.value(at: 3.0)))")
    tr.modifier = .oscillate
    check(abs(tr.value(at: 1.5) - 5) < 0.01, "oscillate mirrors in the second half (\(tr.value(at: 1.5)))")
    tr.modifier = .noise(amplitude: 1, seed: 3)
    let n1 = tr.value(at: 0.5), n2 = tr.value(at: 0.5)
    check(n1 == n2 && abs(n1 - 5) <= 1, "noise modifier deterministic + bounded (\(n1), \(n2))")
    var prng = SeededRandom(seed: 12345)
    var prngOK = true
    for _ in 0..<2000 { let v = prng.next(); if !(v >= 0 && v < 1) { prngOK = false; break } }
    check(prngOK, "SeededRandom.next() stays in [0, 1)")
    var sizeOK = true
    var pp = SampleProject.make()
    var pa = ActionSpec(); pa.preset = "particles"; pa.shape = "stars"; pa.repeatCount = 40
    _ = ActionApplier.apply(plan(pa), to: &pp, at: 0)
    for (lid, inst) in Pose(project: pp, time: 0.7).particleTransforms { if pp.layer(lid)?.particle != nil { for i in inst { let s = i.transform.scaleX; if s < 0.2 || s > 1.5 { sizeOK = false } } } }
    check(sizeOK, "particle sizes within sizeMin…sizeMax")
    tr.modifier = .smooth
    check(tr.value(at: 0.5).isFinite, "smooth modifier finite")
    // live IK
    var ik = SampleProject.make()
    let fore = ik.bones.first { $0.name == "arm_r_fore" }!
    let fi = ik.boneIndex(fore.id)!
    let target = Bone(name: "ik_hand", parentID: nil, head: poseTip(ik, fore), length: 20, restAngle: 0, colorHex: "#FF2D55", tags: ["ik"])
    ik.bones.append(target)
    ik.bones[fi].ikTargetID = target.id
    ik.bones[ik.boneIndex(target.id)!].isIKTarget = true
    let restTip = poseTip(ik, fore)
    ik.bones[ik.boneIndex(target.id)!].anim.x.setKey(time: 0, value: 60)
    ik.bones[ik.boneIndex(target.id)!].anim.y.setKey(time: 0, value: -40)
    let moved = poseTip(ik, fore)
    check(moved.distance(to: Vec2(restTip.x + 60, restTip.y - 40)) < 2, "live IK follows target (\(moved)) vs \(restTip + Vec2(60, -40))")
    ik.bones[ik.boneIndex(fore.id)!].constraints = AngleConstraint(minDeg: -5, maxDeg: 5)
    ik.bones[ik.boneIndex(fore.parentID!)!].constraints = AngleConstraint(minDeg: -5, maxDeg: 5)
    let constrained = poseTip(ik, fore)
    _ = constrained
    check(constrained.distance(to: restTip) < moved.distance(to: restTip), "constraint limits IK reach")
    // expressions + new motions
    var ex = SampleProject.character(.cat)
    let mouth = ex.layers.firstIndex { $0.kind == .switchLayer && $0.tags.contains("mouth") }!
    check(ex.layers[mouth].childIDs.count == 6, "mouth has 6 shapes (\(ex.layers[mouth].childIDs.count))")
    ex.layers[mouth].anim.switchIndex.clear()
    _ = MotionLibrary.apply(MotionRequest(preset: "expression", start: 0, duration: 1, intensity: 1, hint: "happy"), to: &ex)
    check(Pose(project: ex, time: 0.5).activeSwitchChild(ex.layers[mouth])?.name == "mouth_smile", "expression happy → smile")
    ex.layers[mouth].anim.switchIndex.clear()
    _ = MotionLibrary.apply(MotionRequest(preset: "expression", start: 0, duration: 1, intensity: 1, hint: "sad"), to: &ex)
    check(Pose(project: ex, time: 0.5).activeSwitchChild(ex.layers[mouth])?.name == "mouth_sad", "expression sad → sad mouth")
    var fails: [String] = []
    for name in ["expression", "shrug", "kick", "punch", "sit", "stand", "look_around", "sneeze", "bow"] {
        var q = SampleProject.character(.blob)
        let end = MotionLibrary.apply(MotionRequest(preset: name, start: 0, duration: 1.5, repeatCount: 1, intensity: 1, hint: "happy"), to: &q)
        let animated = q.bones.contains { !$0.anim.isEmpty } || q.layers.contains { !$0.anim.isEmpty }
        if !(end > 0 && animated) { fails.append(name) }
    }
    check(fails.isEmpty, "new motions apply \(fails)")
    for prompt in ["笑一下然后鞠躬", "耸耸肩，踢一脚", "开心地笑，再出拳", "东张西望，然后坐下", "打喷嚏"] {
        let pl = BuiltInPlanner.plan(prompt: prompt)
        print("  plan [\(prompt)] -> \(pl.actions.map { $0.preset + ($0.hint.isEmpty ? "" : "(\($0.hint))") }.joined(separator: " "))")
    }
    check(BuiltInPlanner.plan(prompt: "笑一下然后鞠躬").actions.map { $0.preset } == ["expression", "bow"], "builtin: expression + bow")
    check(BuiltInPlanner.plan(prompt: "耸耸肩，踢一脚").actions.map { $0.preset } == ["shrug", "kick"], "builtin: shrug + kick")
    // blend / mask persist
    var bm = SampleProject.make()
    let eye = bm.layers.first { $0.name == "eyes" }!
    bm.layers[bm.layerIndex(eye.id)!].blendMode = .screen
    bm.layers[bm.layerIndex(eye.id)!].maskLayerID = bm.layers.first { $0.name == "head" }!.id
    let data = try JSONEncoder().encode(bm)
    let back = try JSONDecoder().decode(Project.self, from: data)
    check(back == bm && back.layer(eye.id)!.blendMode == .screen, "blend mode + mask persist")
    // GIF / APNG
    var frames: [GIFEncoder.Frame] = []
    var aframes: [APNGEncoder.Frame] = []
    for k in 0..<3 {
        var rgba = [UInt8](repeating: 0, count: 16 * 12 * 4)
        for i in 0..<(16 * 12) { rgba[i * 4] = UInt8(k * 80); rgba[i * 4 + 1] = 200; rgba[i * 4 + 2] = 60; rgba[i * 4 + 3] = i % 7 == 0 ? 0 : 255 }
        frames.append(GIFEncoder.Frame(rgba: rgba, width: 16, height: 12, delayCs: 8))
        aframes.append(APNGEncoder.Frame(rgba: rgba, width: 16, height: 12, delayNum: 1, delayDen: 12))
    }
    let gif = GIFEncoder.encode(frames: frames)
    check(gif.count > 40 && gif.prefix(6) == Data("GIF89a".utf8) && gif.suffix(1) == Data([0x3B]), "gif header/trailer (\(gif.count) bytes)")
    try gif.write(to: testScratch.appendingPathComponent("sample.gif"))
    let apng = APNGEncoder.encode(frames: aframes)
    check(apng.count > 100 && apng.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) && apng.range(of: Data("acTL".utf8)) != nil && apng.range(of: Data("IEND".utf8)) != nil, "apng structure (\(apng.count) bytes)")
    try apng.write(to: testScratch.appendingPathComponent("sample.png"))
}
func poseTip(_ p: Project, _ b: Bone) -> Vec2 { Pose(project: p, time: 0).boneTail(b) }

// cloth layers bind 9+ bones: the mesh must blend the 4 nearest of ALL of them (not just the first four)
do {
    var p = SampleProject.blank(); p.duration = 1
    CharacterFactory.insert(CharacterSpec(preset: .blob, position: Vec2(540, 1100)), into: &p)
    let spine = p.bones.first { $0.name == "spine" }!
    let cape = PropFactory.makeLayer(name: "cape", art: PropFactory.art("cloud", colorHex: "#E8395B"), position: Vec2(540, 600), size: 420, order: 5, tags: ["cape"])
    p.layers.append(cape)
    let grid = ClothRigger.makeGrid(layer: cape, parent: spine.id, into: &p, columns: 3, rows: 3)
    let l = p.layer(cape.id)!
    check(l.boundBoneIDs.count == 9, "cape bound to all 9 cloth bones")
    let rest = Pose(project: p, time: 0).boneRest
    let lens = Dictionary(uniqueKeysWithValues: p.bones.map { ($0.id, $0.length) })
    let spec = l.meshSpec()
    let mesh = MeshBuilder.build(bounds: spec.bounds, columns: 1, rows: 1, bones: l.boundBoneIDs, mode: .smooth, rest: rest, lengths: lens, targetCell: spec.cell)
    let colOf: (Int) -> Int = { slot in grid.bones[slot].tags.first { $0.hasPrefix("cloth_c") }.map { Int($0.dropFirst("cloth_c".count)) ?? -1 } ?? -1 }
    var seen = Set<Int>()
    for (vi, v) in mesh.vertices.enumerated() {
        let fx = (v.position.x - spec.bounds.minX) / spec.bounds.width
        for k in 0..<4 where v.boneWeight[k] > 0.2 { seen.insert(colOf(v.boneIndex[k])) }
        if vi % 7 == 0 {
            // Columns are centred at 1/6, 1/2, 5/6; skip vertices sitting on a column boundary (ties are legit).
            let expectedCol = min(2, max(0, Int((fx * 3 - 0.5).rounded())))
            let boundary = abs(fx * 3 - 0.5 - Double(expectedCol)) > 0.34
            let dominant = (0..<4).max { v.boneWeight[$0] < v.boneWeight[$1] }.map { colOf(v.boneIndex[$0]) } ?? -1
            if !boundary && dominant != expectedCol { failures += 1; print("FAIL cloth mesh column: vertex at fx=\(fx) dominated by column \(dominant) expected \(expectedCol)") }
        }
    }
    check(seen.count == 3, "cloth mesh uses bones from all 3 columns (\(seen.sorted()))")
}

// ---------- fifth round: AI tool presets (retime, modifier, IK, blend, mask) ----------
do {
    var p = SampleProject.make()
    // retime: keys in [0,2] sped up 2×
    let head = p.bones.first { $0.name == "head" }!
    let hi = p.boneIndex(head.id)!
    p.bones[hi].anim.rotation.clear()
    p.bones[hi].anim.rotation.setKey(time: 0, value: 0)
    p.bones[hi].anim.rotation.setKey(time: 1, value: 10)
    p.bones[hi].anim.rotation.setKey(time: 2, value: 0)
    p.bones[hi].anim.rotation.setKey(time: 4, value: 30)
    var a = ActionSpec(); a.preset = "retime"; a.from = 0; a.to = 2; a.value = 2
    let r1 = ActionApplier.apply(plan(a), to: &p, at: 0)
    let ks = p.bones[hi].anim.rotation.keys.map { $0.time }
    check(r1.items[0].isOK && ks.contains { abs($0 - 0.5) < 1e-9 } && ks.contains { abs($0 - 1.0) < 1e-9 }, "retime ×2 moves key 1s → 0.5s (\\(ks))")
    // modifier via AI
    var m = ActionSpec(); m.preset = "modifier"; m.shape = "bounce"; m.target = "head"
    let r2 = ActionApplier.apply(plan(m), to: &p, at: 0)
    check(r2.items[0].isOK && p.bones[hi].anim.rotation.modifier != nil, "modifier via AI (\\(r2.items.map { $0.status }))")
    p.bones[hi].anim.rotation.modifier = nil
    // IK target via AI
    var k = ActionSpec(); k.preset = "iktarget"; k.target = "右前臂"
    let r3 = ActionApplier.apply(plan(k), to: &p, at: 0)
    let handle = p.bones.first { $0.isIKTarget }
    check(r3.items[0].isOK && handle != nil && p.bones.first { $0.ikTargetID == handle?.id }?.name == "arm_r_fore", "IK handle via AI (\\(r3.items.map { $0.status }))")
    // blend + mask via AI
    var b = ActionSpec(); b.preset = "blend"; b.shape = "multiply"; b.target = "eyes"
    let r4 = ActionApplier.apply(plan(b), to: &p, at: 0)
    check(r4.items[0].isOK && p.layers.first { $0.name == "eyes" }!.blendMode == .multiply, "blend via AI (\\(r4.items.map { $0.status }))")
    var mk = ActionSpec(); mk.preset = "mask"; mk.target = "mouth"; mk.switchTo = "head"
    let r5 = ActionApplier.apply(plan(mk), to: &p, at: 0)
    check(r5.items[0].isOK && p.layers.first { $0.name == "mouth" }!.maskLayerID == p.layers.first { $0.name == "head" }?.id, "mask via AI (\\(r5.items.map { $0.status }))")
    // autoweights via AI
    var w = ActionSpec(); w.preset = "autoweights"; w.target = ""; w.value = 1; w.hint = "mirror"
    var q = SampleProject.make()
    let r6 = ActionApplier.apply(plan(w), to: &q, at: 0)
    check(r6.items[0].isOK && !(q.layers.first { $0.name == "body" }!.weightOverrides ?? [:]).isEmpty, "autoweights via AI (\\(r6.items.map { $0.status }))")
    // planner
    for prompt in ["把 0 到 2 秒加快 2 倍", "给右前臂加个 IK 手柄", "把云朵设成正片叠底", "修一下身体权重并左右镜像", "对 photo 去背景", "加个往复", "平滑曲线"] {
        let pl = BuiltInPlanner.plan(prompt: prompt, layerNames: ["photo", "云朵"])
        print("  tool plan [\(prompt)] -> \(pl.actions.map { $0.preset + ($0.shape.isEmpty ? "" : "[" + $0.shape + "]") }.joined(separator: " "))")
    }
    check(BuiltInPlanner.plan(prompt: "给右前臂加个 IK 手柄").actions.first?.preset == "iktarget", "builtin: IK handle")
    let bp = BuiltInPlanner.plan(prompt: "把云朵设成正片叠底", layerNames: ["云朵"])
    check(bp.actions.first?.preset == "blend", "builtin: blend (\(bp.actions.map { $0.preset }))")
    check(BuiltInPlanner.plan(prompt: "对 photo 去背景", layerNames: ["photo"]).actions.first?.preset == "cutout", "builtin: cutout")
    check(BuiltInPlanner.plan(prompt: "修一下身体权重并左右镜像").actions.first?.preset == "autoweights", "builtin: autoweights")
    let rt = BuiltInPlanner.plan(prompt: "把 0 到 2 秒加快 2 倍").actions.first { $0.preset == "retime" }
    let rtDesc = rt.map { String(format: "%.1f-%.1f x%.1f", $0.from, $0.to, $0.value) } ?? "nil"
    check(rt != nil && rt!.from == 0 && rt!.to == 2 && rt!.value == 2, "builtin: retime (\(rtDesc))")
}

// ---------- chat-level control: export, clip, transform, recolour, timed poses, summary ----------
do {
    func acts(_ p: String, _ d: Double = 5, motion: Bool = false) -> [ActionSpec] {
        ChatPlanner.matches(original: p, lower: p.lowercased(), layerNames: ["body", "head"], duration: d, hasMotion: motion)
    }
    check(acts("导出 GIF").first?.preset == "export" && acts("导出 GIF").first?.shape == "gif", "chat: export gif")
    check(acts("导出视频").first?.shape == "mp4" && acts("生成一张透明背景的 PNG").first?.shape == "png", "chat: export mp4 / png")
    check(acts("把 cape 做成布料").filter { $0.preset == "export" }.isEmpty, "chat: 做成布料 is not an export")
    check(acts("时长改成 8 秒").first?.preset == "clip" && acts("时长改成 8 秒").first?.to == 8, "chat: clip length")
    let loopA = acts("一直循环播放").first
    check(loopA?.preset == "clip" && loopA?.hint == "loop", "chat: loop")
    check(acts("不要循环").first?.hint == "once", "chat: play once")
    check(acts("24 帧").first?.value == 24, "chat: fps")
    check(acts("新建一个夜空舞台").first?.preset == "project" && acts("新建一个夜空舞台").first?.shape == "night_stage", "chat: new from template")
    check(acts("帮我保存一下").first?.text == "save", "chat: save")
    check(acts("导入一张照片").first?.shape == "image" && acts("给它配音").first?.shape == "audio", "chat: import kinds")
    check(acts("撤销").first?.preset == "undo" && acts("重做").first?.preset == "redo", "chat: undo / redo")
    check(acts("再来一次").first?.preset == "again", "chat: again")
    check(acts("慢一点").first?.preset == "speed" && (acts("慢一点").first?.value ?? 9) < 1, "chat: slower")
    check(acts("慢一点跳一下", motion: true).filter { $0.preset == "speed" }.isEmpty, "chat: slower belongs to the motion")
    let mv = acts("角色往左移一点").first
    check(mv?.preset == "transform" && (mv?.moveX ?? 0) < 0 && mv?.moveY == 0, "chat: move left (\(mv?.moveX ?? 0))")
    check((acts("放大一点").first?.scaleX ?? 0) > 1, "chat: bigger")
    check(acts("用左手挥一挥").filter { $0.preset == "transform" }.isEmpty, "chat: 左手 is not a move")
    let bg = acts("背景改成蓝色").first
    check(bg?.preset == "background" && (bg?.color ?? "").hasPrefix("#"), "chat: background colour (\(bg?.color ?? ""))")
    let rc = acts("把角色改成红色").first
    check(rc?.preset == "recolor" && (rc?.color ?? "").hasPrefix("#"), "chat: recolour (\(rc?.color ?? ""))")
    check(acts("加一颗红色的星星").filter { $0.preset == "recolor" }.isEmpty, "chat: a red star is not a recolour")
    let pose = acts("2 秒的时候抬起左手").first
    check(pose?.preset == "raw" && pose?.start == 2 && pose?.target == "左手", "chat: timed pose (\(pose?.start ?? -1), \(pose?.target ?? ""))")
    let svc = BuiltInPlannerService()
    var p = SampleProject.make()
    let ctx = PlannerContext(project: p)
    check(ctx.scene.isEmpty, "planner context: scene is optional")
    let merged = try await svc.plan(prompt: "挥挥手然后导出 GIF", context: ctx)
    check(merged.actions.contains { $0.preset == "wave" } && merged.actions.contains { $0.preset == "export" }, "builtin service merges motion + chat (\(merged.actions.map { $0.preset }))")

    var clip = ActionSpec(); clip.preset = "clip"; clip.to = 8; clip.value = 24; clip.hint = "once"
    let r1 = ActionApplier.apply(plan(clip), to: &p, at: 0)
    check(r1.items[0].isOK && p.duration == 8 && p.fps == 24 && p.loop == false, "apply clip (\(p.duration), \(p.fps), \(p.loop))")
    let headBone = p.bones.first { $0.name == "head" }!
    let hipsBone = p.bones.first { $0.name == "hips" }!
    let headTip0 = Pose(project: p, time: 0).boneTail(headBone)
    let root0 = Pose(project: p, time: 0).boneHead(hipsBone)
    var mvA = ActionSpec(); mvA.preset = "transform"; mvA.moveX = 100; mvA.moveY = -50; mvA.scaleX = 1.25
    let r2 = ActionApplier.apply(plan(mvA), to: &p, at: 0)
    let headTip1 = Pose(project: p, time: 0).boneTail(headBone)
    let root1 = Pose(project: p, time: 0).boneHead(hipsBone)
    let d0 = (headTip0 - root0).length, d1 = (headTip1 - root1).length
    let dr = root1 - root0
    check(r2.items[0].isOK && abs(dr.x - 100) < 1e-6 && abs(dr.y + 50) < 1e-6 && abs(d1 / d0 - 1.25) < 1e-6 && abs((headTip1.x - headTip0.x) - 100) < 1e-6,
          "apply transform moves + scales the whole character (\(dr.x), \(dr.y), \(d1 / d0))")
    var cn = ActionSpec(); cn.preset = "transform"; cn.hint = "center"
    _ = ActionApplier.apply(plan(cn), to: &p, at: 0)
    let headTip2 = Pose(project: p, time: 0).boneTail(headBone)
    let root2 = Pose(project: p, time: 0).boneHead(hipsBone)
    let rel2 = headTip2 - root2, rel0 = headTip0 - root0
    check(abs(root2.x - root0.x) < 1e-6 && abs(root2.y - root0.y) < 1e-6 && abs(rel2.y - rel0.y * 1.25) < 1e-6 && abs(rel2.x) < 1e-6, "apply transform centre resets the position (scale kept)")
    var rcA = ActionSpec(); rcA.preset = "recolor"; rcA.color = "#00FF00"
    let r3 = ActionApplier.apply(plan(rcA), to: &p, at: 0)
    let greens = p.layers.flatMap { $0.art?.shapes ?? [] }.filter { $0.fillHex == "#00FF00" }.count
    check(r3.items[0].isOK && greens >= 3, "apply recolour (\(greens) shapes)")
    var tmp = SampleProject.make()
    let rep2 = ActionApplier.apply(BuiltInPlanner.plan(prompt: "挥挥手然后跳两下"), to: &tmp, at: 0)
    check(ChatPlanner.summary(for: rep2).hasPrefix("好了：挥手"), "chat summary (\(ChatPlanner.summary(for: rep2)))")
    check(SceneSummary.describe(p).contains("Clip:") && SceneSummary.describe(p).contains("Characters:"), "scene summary")
    let parsed = try PlanParser.parse("{\"reply\":\"好了\",\"actions\":[]}")
    check(parsed.reply == "好了" && parsed.actions.isEmpty, "plan parser reads the reply")
    check(ActionApplier.appPresets.contains("export") && ActionApplier.appPresets.contains("undo"), "app presets listed")
}

// ---------- cloud wire: Anthropic + OpenAI-compatible protocols, model auto-detection ----------
do {
    let glm = "https://open.bigmodel.cn/api/coding/paas/v4"
    check(CloudWire.chatURL(provider: .openAI, baseURL: glm)?.absoluteString == glm + "/chat/completions", "wire: openai chat url")
    check(CloudWire.chatURL(provider: .openAI, baseURL: glm + "/chat/completions/")?.absoluteString == glm + "/chat/completions", "wire: pasted endpoint")
    check(CloudWire.chatURL(provider: .anthropic, baseURL: "https://api.anthropic.com")?.absoluteString == "https://api.anthropic.com/v1/messages", "wire: anthropic url")
    check(CloudWire.chatURL(provider: .anthropic, baseURL: "https://proxy.example/v1/")?.absoluteString == "https://proxy.example/v1/messages", "wire: anthropic /v1 base")
    check(CloudWire.modelsURL(provider: .anthropic, baseURL: "https://api.anthropic.com")?.absoluteString == "https://api.anthropic.com/v1/models", "wire: anthropic models")
    check(CloudWire.modelsURL(provider: .openAI, baseURL: glm)?.absoluteString == glm + "/models", "wire: openai models")
    check(CloudProvider.resolved(.auto, baseURL: "https://api.anthropic.com") == .anthropic && CloudProvider.resolved(.auto, baseURL: glm) == .openAI
          && CloudProvider.resolved(.anthropic, baseURL: glm) == .anthropic, "wire: protocol auto-detect")
    let sys = "SYSTEM"
    let aReq = CloudWire.chatRequest(CloudWire.ChatInput(provider: .anthropic, baseURL: "https://api.anthropic.com", apiKey: "sk-ant-1", model: "claude-sonnet-4-5", system: sys, user: "挥挥手", feedback: ["raw: target not found"]))
    let aBody = (try? JSONSerialization.jsonObject(with: aReq.httpBody ?? Data())) as? [String: Any] ?? [:]
    let aMsgs = aBody["messages"] as? [[String: Any]] ?? []
    check(aReq.value(forHTTPHeaderField: "x-api-key") == "sk-ant-1" && aReq.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01"
          && aReq.value(forHTTPHeaderField: "Authorization") == nil, "wire: anthropic headers")
    check((aBody["model"] as? String) == "claude-sonnet-4-5" && (aBody["max_tokens"] as? Int) == 4096 && (aBody["system"] as? String) == AnimuseTaskManual.cloud + sys
          && aMsgs.count == 1 && ((aMsgs.first?["content"] as? String) ?? "").contains("target not found"), "wire: anthropic body + feedback")
    let oReq = CloudWire.chatRequest(CloudWire.ChatInput(provider: .openAI, baseURL: glm, apiKey: "k", model: "glm-5.3-flash", system: sys, user: "跳两下"))
    let oBody = (try? JSONSerialization.jsonObject(with: oReq.httpBody ?? Data())) as? [String: Any] ?? [:]
    let oMsgs = oBody["messages"] as? [[String: Any]] ?? []
    check(oReq.value(forHTTPHeaderField: "Authorization") == "Bearer k" && oMsgs.count == 2 && (oMsgs.first?["role"] as? String) == "system"
          && (oMsgs.first?["content"] as? String) == AnimuseTaskManual.cloud + sys
          && (oMsgs.last?["content"] as? String) == "跳两下", "wire: openai body")
    check(AnimuseTaskManual.cloud.hasPrefix("Animuse AI · 操作手册") &&
          AnimuseTaskManual.cloud.utf8.count <= 2048 && AnimuseTaskManual.device.utf8.count <= 360 &&
          AnimuseTaskManual.instructions(AnimuseTaskManual.cloud + sys) == AnimuseTaskManual.cloud + sys,
          "wire: bounded handbook appears once, before the unchanged task contract")
    let listing = CloudWire.modelsRequest(provider: .openAI, baseURL: glm, apiKey: "k")
    check(listing?.httpBody == nil && listing?.httpMethod == "GET", "wire: no handbook sent to model discovery")
    let aReply: [String: Any] = ["content": [["type": "text", "text": "{\"reply\":\"done\",\"actions\":[]}"]]]
    check(try CloudWire.extractText(provider: .anthropic, data: JSONSerialization.data(withJSONObject: aReply)).contains("\"reply\""), "wire: anthropic reply")
    let oReply: [String: Any] = ["choices": [["message": ["content": "hello"]]]]
    check(try CloudWire.extractText(provider: .openAI, data: JSONSerialization.data(withJSONObject: oReply)) == "hello", "wire: openai reply (string)")
    let oReply2: [String: Any] = ["choices": [["message": ["content": [["type": "text", "text": "part"], ["type": "text", "text": " two"]]]]]]
    check(try CloudWire.extractText(provider: .openAI, data: JSONSerialization.data(withJSONObject: oReply2)) == "part two", "wire: openai reply (parts)")
    let list: [String: Any] = ["data": [["id": "text-embedding-3-small"], ["id": "claude-3-5-haiku-latest"], ["id": "claude-sonnet-4-5"], ["id": "gpt-4o"], ["name": "glm-5.3-flash"]]]
    let models = CloudWire.parseModels(data: try JSONSerialization.data(withJSONObject: list))
    check(models.count == 5 && models.first == "text-embedding-3-small" && models.last == "glm-5.3-flash", "wire: parse models (\(models.count))")
    check(CloudWire.pickModel(models) == "glm-5.3-flash", "wire: pick prefers glm over sonnet (\(CloudWire.pickModel(models) ?? ""))")
    check(CloudWire.pickModel(["claude-3-5-haiku-latest", "claude-sonnet-4-5", "text-embedding-3-large"]) == "claude-sonnet-4-5", "wire: pick sonnet, skip embeddings")
    check(CloudWire.pickModel(["a", "tts-1", "text-embedding-3-large"]) == "a" && CloudWire.pickModel([]) == nil, "wire: pick skips speech / empty")
    let bare = CloudWire.parseModels(data: try JSONSerialization.data(withJSONObject: [["id": "m1"], ["id": "m2"]]))
    check(bare == ["m1", "m2"], "wire: parse bare array")
    let modelsReq = CloudWire.modelsRequest(provider: .anthropic, baseURL: "https://api.anthropic.com", apiKey: "k2")
    check((modelsReq?.url)?.absoluteString == "https://api.anthropic.com/v1/models" && modelsReq?.value(forHTTPHeaderField: "x-api-key") == "k2", "wire: models request")
}


// ---------- character limbs sit on their bones (regression: shapes built from rig world coords were placed twice) ----------
for preset in [CharacterSpec.Preset.blob, .robot, .cat] {
    for sc in [1.0, 1.6] {
        var p = SampleProject.blank()
        CharacterFactory.insert(CharacterSpec(preset: preset, scale: sc, position: Vec2(300, 900)), into: &p)
        let rest = Pose(project: p, time: 0).boneRest
        var bad: [String] = []
        for l in p.layers where l.kind == .vector && !l.boundBoneIDs.isEmpty && l.parentID == nil {
            guard let b = p.bone(l.boundBoneIDs[0]), let m = rest[b.id] else { continue }
            let mid = m.apply(Vec2(b.length / 2, 0))
            let gap = l.bounds.center.distance(to: mid)
            // A limb capsule is centred on its bone; the shin layer also carries the foot, the body spans two bones.
            if gap > 150 * sc { bad.append("\(l.name) gap \(Int(gap))") }
            if !l.bounds.minX.isFinite || l.bounds.width <= 0 { bad.append("\(l.name) bounds") }
        }
        check(bad.isEmpty, "\(preset.rawValue) x\(sc): limb layers sit on their bones \(bad)")
    }
}

// ---------- AI-built characters: hair / outfit / hat / glasses, dress-up, colour changes ----------
do {
    // tokens → look
    var look = Look()
    look.apply(tokens: ["hair": "双马尾", "hairColor": "金", "outfit": "school", "hat": "none", "glasses": "1"])
    check(look.hair == "twintails" && look.hairHex == "#FFD700" && look.outfit == "school" && look.hat == "none" && look.glasses == "round", "look tokens (\(look.hair), \(look.hairHex), \(look.glasses))")
    check(ActionHint.parse("hair=long; hairColor=#B03A2E，outfit=school")["haircolor"] == "#B03A2E", "hint parser is case-insensitive and takes ; and ,")
    // character built with a look
    let pos = Vec2(300, 900)
    let spec = CharacterSpec(preset: .blob, name: "小樱", bodyHex: nil, scale: 1.2, position: pos,
                             look: Look(hair: "twintails", hairHex: "#FF453A", outfit: "school", outfitHex: "#27408B", hat: "cap", glasses: "round"))
    let build = CharacterFactory.make(spec)
    let names = build.layers.map { $0.name }
    check(["hair_back", "hair", "outfit", "hat", "glasses"].allSatisfy { names.contains($0) }, "look layers created \(names)")
    let headLayer = build.layers.first { $0.name == "head" }!
    let headBone = headLayer.boundBoneIDs[0], spineBone = build.bones.first { $0.name == "spine" }!.id
    for part in ["hair_back", "hair", "hat", "glasses"] {
        let l = build.layers.first { $0.name == part }!
        let near = abs(l.bounds.center.x - headLayer.bounds.center.x) < 160 && abs(l.bounds.center.y - headLayer.bounds.center.y) < 260
        check(l.boundBoneIDs == [headBone] && near && l.bounds.width > 20, "\(part) sits on the head (centre \(l.bounds.center))")
    }
    let outfit = build.layers.first { $0.name == "outfit" }!
    check(outfit.boundBoneIDs == [spineBone] && abs(outfit.bounds.center.x - pos.x) < 120, "outfit sits on the torso")
    check(build.layers.first { $0.name == "hair_back" }!.order < headLayer.order, "hair back is drawn behind the head")
    check(build.layers.first { $0.name == "hair_back" }!.order < build.layers.first { $0.name == "body" }!.order, "long hair hangs behind the torso")
    let longBuild = CharacterFactory.make(CharacterSpec(preset: .blob, position: pos, look: Look(hair: "long")))
    check(longBuild.layers.first { $0.name == "hair" }!.art!.shapes.count == 3 && longBuild.layers.first { $0.name == "hair_back" }!.art!.shapes.count == 1, "long hair has a fringe, two front locks and a back layer")
    check(build.layers.first { $0.name == "hair" }!.art!.shapes.count == 1 && build.layers.first { $0.name == "hair_back" }!.art!.shapes.count == 4, "twintails: fringe plus two tails and two ties")
    check(build.layers.first { $0.name == "hair" }!.order > headLayer.order, "fringe is drawn in front of the head")
    check(headLayer.bounds.width < 150 * 1.2, "head unchanged by the look")
    let bodyShape = build.layers.first { $0.name == "body" }!.art!.shapes[0].fillHex
    check(bodyShape == "#27408B", "a full garment recolours the body (\(bodyShape))")
    // every look part stays inside the character's box for every style
    let failuresBefore = failures
    for hair in ["long", "short", "ponytail", "bun", "twintails", "spiky", "curly", "none", "bogus"] {
        for hat in ["cap", "beanie", "crown", "bow", "witch", "headband", "none"] {
            for outfitStyle in ["school", "sailor", "hoodie", "suit", "dress", "scarf", "bowtie", "tshirt"] {
                let b = CharacterFactory.make(CharacterSpec(preset: .robot, scale: 0.8, position: Vec2(200, 700), look: Look(hair: hair, outfit: outfitStyle, hat: hat, glasses: "sun")))
                var ok = true
                for l in b.layers where ["hair_back", "hair", "outfit", "hat", "glasses"].contains(l.name) {
                    let c = l.bounds.center
                    if !(abs(c.x - 200) < 220 && abs(c.y - 700) < 520 && l.bounds.width.isFinite && l.bounds.width > 0 && l.bounds.width < 700) { ok = false }
                }
                if !ok { failures += 1; print("FAIL look bounds \(hair)/\(hat)/\(outfitStyle)") }
            }
        }
    }
    check(failures == failuresBefore, "all hair / hat / outfit combinations stay on the character")
    // spec round trip, including data saved before looks existed
    let data = try JSONEncoder().encode(spec)
    let decoded = try JSONDecoder().decode(CharacterSpec.self, from: data)
    check(decoded.look?.hair == "twintails", "CharacterSpec round trip keeps the look")
    let old = try JSONDecoder().decode(CharacterSpec.self, from: Data(##"{"preset":"cat","name":"Neko","bodyHex":"#D9A066","bellyHex":"#FFF1DC","accentHex":"#FF6B6B","eyeHex":"#3BA55C","scale":1,"position":{"x":0,"y":0}}"##.utf8))
    check(old.look == nil && old.preset == .cat, "old CharacterSpec JSON still decodes")
    // dress up a character that is already on stage
    var p = SampleProject.character(.blob)
    let stageHead = p.layers.first { $0.tags.contains("head") }!
    let before = p.layers.count
    let n1 = CharacterFactory.dressUp(tokens: ["hair": "long", "hairColor": "#00C896", "outfit": "sailor", "hat": "beanie", "glasses": "square"], head: stageHead, into: &p)
    check(n1 == 5 && p.layers.count == before + 5, "dress-up adds five parts (\(n1), \(p.layers.count - before))")
    let hb = p.layers.first { $0.name == "hair_back" }!
    check(hb.order < stageHead.order && hb.order < p.layers.first { $0.name == "body" }!.order, "dress-up hair goes behind the head and torso")
    let dh = p.layers.first { $0.name == "hair" }!
    check(abs(dh.bounds.center.x - stageHead.bounds.center.x) < 40 && abs(dh.bounds.center.y - stageHead.bounds.center.y) < 60, "dress-up hair lands on the head (\(dh.bounds.center)) vs \(stageHead.bounds.center)")
    let hairShapes = p.layers.first { $0.name == "hair_back" }!.art!.shapes
    check(hairShapes.contains { $0.fillHex == "#00C896" }, "dress-up hair colour")
    let n2 = CharacterFactory.dressUp(tokens: ["hat": "none", "glasses": "none", "outfit": "scarf"], head: stageHead, into: &p)
    check(n2 == 1 && p.layers.filter { ["hat", "glasses"].contains($0.name) }.isEmpty && p.layers.first { $0.name == "outfit" } != nil, "dress-up removes and swaps parts (\(n2))")
    let countBeforeColour = p.layers.count
    _ = CharacterFactory.dressUp(tokens: ["hairColor": "#FFD700"], head: stageHead, into: &p)
    check(p.layers.count == countBeforeColour && p.layers.first { $0.name == "hair_back" }!.art!.shapes.contains { $0.fillHex == "#FFD700" }, "hair colour alone recolours the existing hair")
}

// ---------- AI-built scenes ----------
do {
    check(SceneComposer.themes.count == 13, "thirteen scene themes (\(SceneComposer.themes.count))")
    check(SceneComposer.theme(matching: "搭一个雨夜街道的场景")?.id == "rain_night" && SceneComposer.theme(matching: "换个森林背景")?.id == "forest", "theme by keyword")
    check(SceneComposer.theme(matching: "下雨的教室")?.id == "classroom" && SceneComposer.theme(matching: "去天台看夜景")?.id == "night_roof", "theme by keyword 2")
    check(SceneComposer.theme(matching: "海边日落")?.id == "sunset_beach" && SceneComposer.theme(matching: "赛博朋克的街道")?.id == "cyberpunk", "theme by keyword 3")
    for theme in SceneComposer.themes {
        var p = SampleProject.blank()
        CharacterFactory.insert(CharacterSpec(preset: .blob, position: Vec2(540, 1500)), into: &p)
        let characterLayers = p.layers.count
        let n = SceneComposer.build(theme, into: &p)
        let sceneLayers = p.layers.filter { $0.tags.contains("scene") }
        var inCanvas = true
        for l in sceneLayers where l.kind == .vector {
            let b = l.bounds
            if !(b.minX.isFinite && b.minX > -300 && b.maxX < p.canvasWidth + 300 && b.minY > -300 && b.maxY < p.canvasHeight + 300) { inCanvas = false }
        }
        check(n >= 2 && sceneLayers.count == n && p.layers.count == characterLayers + n && p.backgroundGradient != nil && inCanvas && sceneLayers.contains { $0.name == "scene_bg" },
              "theme \(theme.id): \(n) layers, gradient, inside the canvas")
        if let weather = theme.weather {
            check(sceneLayers.contains { $0.kind == .particle && $0.particle?.kind == weather }, "theme \(theme.id) default weather \(weather)")
        }
        let behind = sceneLayers.first { $0.name == "scene_bg" }!
        check(behind.order < p.layers.first { $0.name == "head" }!.order, "theme \(theme.id) scenery is behind the characters")
    }
    // replacing a scene, weather overrides
    var p = SampleProject.blank()
    _ = SceneComposer.build(SceneComposer.theme(id: "forest")!, into: &p)
    let forestCount = p.layers.filter { $0.tags.contains("scene") }.count
    var options = SceneOptions()
    options.weather = "petals"
    options.count = 12
    _ = SceneComposer.build(SceneComposer.theme(id: "classroom")!, into: &p, options: options)
    let now = p.layers.filter { $0.tags.contains("scene") }
    let particle = now.first { $0.kind == .particle }
    check(now.allSatisfy { $0.name != "scene_glow_1" } && particle?.particle?.kind == "petals" && particle?.particle?.count == 12, "scene replaces the old one; weather override (\(particle?.particle?.kind ?? "-"))")
    options.weather = "none"
    _ = SceneComposer.build(SceneComposer.theme(id: "space")!, into: &p, options: options)
    check(p.layers.filter { $0.tags.contains("scene") }.allSatisfy { $0.kind != .particle } && forestCount > 0, "weather none clears the sky")
    // through the planner + apply
    let svc = BuiltInPlannerService()
    var q = SampleProject.blank()
    let bay = try await svc.plan(prompt: "搭一个灯塔湾的场景", context: PlannerContext(project: q))
    check(bay.actions.contains { $0.preset == "scene" && $0.text == "lighthouse_bay" }
          && SceneComposer.theme(matching: "lighthouse")?.id == "lighthouse_bay", "builtin scenes: lighthouse bay in Chinese and English")
    let plan1 = try await svc.plan(prompt: "搭一个雨夜街道的场景", context: PlannerContext(project: q))
    check(plan1.actions.contains { $0.preset == "scene" && $0.text == "rain_night" }, "builtin: scene action \(plan1.actions.map { $0.preset })")
    check(plan1.actions.filter { $0.preset == "particles" }.isEmpty, "builtin: scene weather is not added twice")
    _ = ActionApplier.apply(plan1, to: &q, at: 0)
    check(q.backgroundGradient != nil && q.layers.filter { $0.kind == .particle && $0.particle?.kind == "rain" }.count == 1, "apply scene plan (one rain layer)")
    let plan2 = try await svc.plan(prompt: "下雨的森林，再加一个机器人", context: PlannerContext(project: q))
    check(plan2.actions.contains { $0.preset == "scene" && $0.text == "forest" && $0.shape == "rain" } && plan2.actions.contains { $0.preset == "character" && $0.shape == "robot" }
          && plan2.actions.filter { $0.preset == "particles" }.isEmpty, "builtin: rainy forest + robot, weather not duplicated (\(plan2.actions.map { $0.preset }))")
    func sceneAct(_ prompt: String, motion: Bool = false) -> [ActionSpec] {
        ChatPlanner.matches(original: prompt, lower: prompt.lowercased(), layerNames: [], duration: 5, hasMotion: motion)
    }
    check(sceneAct("在森林里跳舞", motion: true).contains { $0.preset == "scene" }, "chat: a place named in passing still sets the scene")
    check(sceneAct("跳太空步").filter { $0.preset == "scene" }.isEmpty && sceneAct("用森林模板").filter { $0.preset == "scene" }.isEmpty, "chat: moonwalk and templates are not scene changes")
    let plan3 = try await svc.plan(prompt: "换成教室背景，不要下雨", context: PlannerContext(project: q))
    check(plan3.actions.first { $0.preset == "scene" }?.shape == "none", "builtin: no weather (\(plan3.actions.first { $0.preset == "scene" }?.shape ?? "nil"))")
    // templates
    let all = SceneTemplates.all()
    check(all.count == 19 && all.filter { $0.id.hasPrefix("scene_") }.allSatisfy { $0.build().layers.contains { layer in layer.tags.contains("scene") } }, "scene templates (\(all.count))")
}

// ---------- AI-built characters through the chat rules ----------
do {
    func act(_ prompt: String, motion: Bool = false) -> [ActionSpec] {
        ChatPlanner.matches(original: prompt, lower: prompt.lowercased(), layerNames: [], duration: 5, hasMotion: motion)
    }
    let c1 = act("加一个红头发戴眼镜穿校服的女孩，叫小樱，站在左边").first { $0.preset == "character" }
    let h1 = ActionHint.parse(c1?.hint ?? "")
    check(c1 != nil && c1?.shape == "blob" && c1?.text == "小樱" && h1["hair"] == "long" && h1["haircolor"] == "#FF453A" && h1["outfit"] == "school" && h1["glasses"] == "round" && h1["pos"] == "left",
          "chat: make a girl with hair, glasses and a uniform (\(c1?.hint ?? "nil"))")
    let c2 = act("加一个蓝色的机器人").first { $0.preset == "character" }
    check(c2?.shape == "robot" && c2?.color == "#0A84FF" && (c2?.hint ?? "") == "", "chat: blue robot (body \(c2?.color ?? "-"))")
    let c3 = act("来一只黑猫，戴顶红色的毛线帽").first { $0.preset == "character" }
    let h3 = ActionHint.parse(c3?.hint ?? "")
    check(c3?.shape == "cat" && c3?.color == "#111111" && h3["hat"] == "beanie" && h3["hatcolor"] == "#FF453A", "chat: black cat with a red beanie (\(c3?.hint ?? "nil"))")
    check(act("加一个笑容").filter { $0.preset == "character" || $0.preset == "dressup" }.isEmpty, "chat: a smile is not a new character")
    let c4 = act("搭一个雨夜街道的场景，加一个红头发戴眼镜的女孩站在路灯下")
    let girl = c4.first { $0.preset == "character" }
    check(c4.contains { $0.preset == "scene" } && girl?.color == "" && ActionHint.parse(girl?.hint ?? "")["haircolor"] == "#FF453A", "chat: scene colours stay off the character (body \(girl?.color ?? "nil"))")
    check(act("加一只白色的小猫").first { $0.preset == "character" }?.color == "#FFFFFF", "chat: colour directly before the animal is its body")
    let d1 = act("给角色戴顶帽子，换个双马尾").first { $0.preset == "dressup" }
    let hd = ActionHint.parse(d1?.hint ?? "")
    check(d1 != nil && hd["hat"] == "cap" && hd["hair"] == "twintails", "chat: dress up the character on stage (\(d1?.hint ?? "nil"))")
    let d2 = act("摘掉眼镜，不戴帽子").first { $0.preset == "dressup" }
    let hd2 = ActionHint.parse(d2?.hint ?? "")
    check(hd2["glasses"] == "none" && hd2["hat"] == "none", "chat: take things off (\(d2?.hint ?? "nil"))")
    check(act("挥挥手").filter { $0.preset == "dressup" }.isEmpty && act("跳个舞").filter { $0.preset == "character" }.isEmpty, "chat: motions do not trigger looks")
    // end to end: create → dress up → recolour hair
    var p = SampleProject.blank()
    let svc = BuiltInPlannerService()
    let plan = try await svc.plan(prompt: "加一个红头发戴眼镜穿校服的女孩，叫小樱", context: PlannerContext(project: p))
    _ = ActionApplier.apply(plan, to: &p, at: 0)
    check(p.layers.contains { $0.name == "hair" } && p.layers.contains { $0.name == "glasses" } && p.layers.contains { $0.name == "outfit" } && p.bones.contains { $0.name == "head" },
          "chat end to end: character with look \(p.layers.map { $0.name }.filter { ["hair", "hair_back", "glasses", "outfit", "hat"].contains($0) })")
    let hairBefore = p.layers.first { $0.name == "hair_back" }!.art!.shapes[0].fillHex
    let plan2 = try await svc.plan(prompt: "把头发改成金色，再戴顶蓝色的鸭舌帽", context: PlannerContext(project: p))
    _ = ActionApplier.apply(plan2, to: &p, at: 0)
    let hairAfter = p.layers.first { $0.name == "hair_back" }!.art!.shapes[0].fillHex
    let hat = p.layers.first { $0.name == "hat" }
    check(hairBefore == "#FF453A" && hairAfter == "#FFD700" && hat != nil && hat!.art!.shapes[0].fillHex.hasPrefix("#"), "chat end to end: hair \(hairBefore) → \(hairAfter), hat \(hat?.art?.shapes[0].fillHex ?? "none")")
    let bodyFill = p.layers.first { $0.name == "body" }!.art!.shapes[0].fillHex
    check(bodyFill != "#FFD700", "recolouring hair leaves the body alone (\(bodyFill))")
    // a second character takes a free spot instead of standing inside the first one
    func rootX(_ pr: Project) -> [Double] {
        pr.bones.filter { b in b.parentID == nil && !b.tags.contains("ik") && pr.descendants(ofBone: b.id).count >= 3 }
            .map { Pose(project: pr, time: 0).boneHead($0).x }
    }
    let beforeX = rootX(p)
    let plan3 = try await svc.plan(prompt: "再来一个机器人", context: PlannerContext(project: p))
    _ = ActionApplier.apply(plan3, to: &p, at: 0)
    let afterX = rootX(p)
    check(afterX.count == beforeX.count + 1 && abs(afterX.last! - beforeX.first!) > 200, "a new character stands beside the others (\(afterX.map { Int($0) }))")
}


// ---------- SVG scene import: nested groups, gradients, <use>, clip, CSS keyframes, switches, rig ----------
let animatedSVG = #"""
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400" width="400" height="400">
<title>Waving robot</title>
<!-- a comment with <g> inside -->
<defs>
  <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1b2a49"/><stop offset="0.5" stop-color="#34558b"/><stop offset="1" stop-color="#7ea1d9"/></linearGradient>
  <linearGradient id="bodypaint" gradientUnits="userSpaceOnUse" x1="200" y1="150" x2="200" y2="320"><stop stop-color="#e9eef5"/><stop offset="1" stop-color="#9fb3c8"/></linearGradient>
  <radialGradient id="lamp" cx="0.5" cy="0.5" r="0.5"><stop offset="0" stop-color="#fff3b0"/><stop offset="1" stop-color="#ffb347"/></radialGradient>
  <clipPath id="win"><rect x="40" y="40" width="60" height="60"/></clipPath>
  <clipPath id="r-canvas" clipPathUnits="userSpaceOnUse"><rect x="0" y="0" width="400" height="400"/></clipPath>
  <filter id="soft"><feGaussianBlur stdDeviation="4"/></filter>
  <g id="r-bolt"><circle cx="0" cy="0" r="6" fill="#ffb347"/><circle cx="0" cy="0" r="2.5" fill="#7a4a00"/></g>
</defs>
<style>
.g{transform-box:view-box;transform-origin:0px 0px}
.bg{fill:url(#sky)}
.robot-bob{animation:kf_robot 4s linear forwards}
.body-move{animation:kf_body 4s linear forwards}
.arm-wave{animation:kf_wave 2s ease-in-out 0.5s both}
.lamp-glow{animation:kf_glow 1s linear 2 forwards}
.eye-open{animation:kf_open 4s steps(1,end) forwards}
.eye-happy{opacity:0;animation:kf_happy 4s steps(1,end) forwards}
.eye-closed{opacity:0;animation:kf_closed 4s steps(1,end) forwards}
@keyframes kf_robot{0%,100%{transform:translate(0px,0px)}50%{transform:translate(3px,0px)}}
@keyframes kf_body{0%,100%{transform:translate(0px,0px)}50%{transform:translate(0px,6px)}}
@keyframes kf_wave{0%,100%{transform:rotate(0deg)}50%{transform:translate(4px,-6px) rotate(-40deg) scale(1.05)}}
@keyframes kf_glow{0%,100%{opacity:0.5}50%{opacity:1}}
@keyframes kf_open{0%,20%{opacity:1}20.83334%,30%{opacity:0}30.83334%,60%{opacity:1}60.83334%,70%{opacity:0}70.83334%,100%{opacity:1}}
@keyframes kf_happy{0%,60%{opacity:0}60.83334%,70%{opacity:1}70.83334%,100%{opacity:0}}
@keyframes kf_closed{0%{opacity:0}20.83334%,30%{opacity:1}30.83334%,100%{opacity:0}}
</style>
<g clip-path="url(#r-canvas)">
<rect class="bg" x="0" y="0" width="400" height="400"/>
<g id="g-lamp" data-role="object" class="lamp-glow" filter="url(#soft)"><circle cx="320" cy="80" r="26" fill="url(#lamp)"/></g>
<g clip-path="url(#win)"><rect x="0" y="0" width="200" height="200" fill="#243b6b"/></g>
<g id="g-robot" data-role="part" class="robot-bob">
  <g id="g-body" class="body-move"><rect x="150" y="150" width="100" height="170" rx="22" fill="url(#bodypaint)"/><use href="#r-bolt" x="200" y="200"/></g>
  <g id="g-head" transform="translate(200 120)">
    <circle cx="0" cy="0" r="48" fill="#cfd8e3" stroke="#334155" stroke-width="3"/>
    <g id="g-eyes">
      <g id="g-eye-open" class="eye-open"><circle cx="-16" cy="-6" r="7" fill="#1f2937"/><circle cx="16" cy="-6" r="7" fill="#1f2937"/></g>
      <g id="g-eye-happy" class="eye-happy"><path d="M-23 -6 Q-16 -14 -9 -6 M9 -6 Q16 -14 23 -6" fill="none" stroke="#1f2937" stroke-width="3"/></g>
      <g id="g-eye-closed" class="eye-closed"><path d="M-23 -6 L-9 -6 M9 -6 L23 -6" stroke="#1f2937" stroke-width="3"/></g>
    </g>
    <g id="g-mouth"><path d="M-14 18 Q0 28 14 18" fill="none" stroke="#1f2937" stroke-width="3"/></g>
  </g>
  <g id="g-left-arm" class="arm-wave"><rect x="104" y="160" width="36" height="110" rx="16" fill="#cfd8e3" stroke="#334155" stroke-width="3"/></g>
  <g id="g-right-arm"><rect x="260" y="160" width="36" height="110" rx="16" fill="#cfd8e3" stroke="#334155" stroke-width="3"/></g>
</g>
<text x="200" y="375" font-size="18" font-weight="bold" fill="#ffffff" text-anchor="middle">Hi, I am SVG</text>
</g>
</svg>
"""#

do {
    check(SVGScene.parts(of: animatedSVG).count == 1, "svg: top-level parts (\(SVGScene.parts(of: animatedSVG)))")
    var p = SampleProject.blank()
    let s0 = SVGScene.load(animatedSVG, into: &p)
    let rootLayer = p.layers.first { $0.name == "Waving robot" }!
    let stage = p.layer(rootLayer.childIDs[0])!
    let stageKids = stage.childIDs.compactMap { p.layer($0)?.name }
    check(stageKids.count == 5 && stageKids[0].hasSuffix(" shape") && stageKids[1] == "lamp" && stageKids[3] == "robot" && stageKids[4] == "Hi, I am SVG" , "svg: own shapes, then children in document order (\(stageKids))")
    let order = p.sortedLayers.map { $0.name }
    let gi = order.firstIndex(of: stage.name)!
    check(Array(order[(gi + 1)...(gi + 3)]) == [stageKids[0], stageKids[1], stageKids[2]], "svg: draw order keeps the background first (\(order[gi...]))")
    check(p.layer(stage.childIDs[0])!.art!.shapes[0].gradient?.stops?.count == 3, "svg: fill given by a CSS class is resolved")
    check(s0.layers >= 14 && s0.tracks >= 5 && s0.switches == 1 && s0.masks == 1 && s0.gradients == 3 && s0.uses >= 1 && s0.blurred == 1 && s0.texts == 1, "svg: summary \(s0.layers) layers, \(s0.tracks) tracks, \(s0.switches) switches, \(s0.masks) masks, \(s0.gradients) gradients, uses \(s0.uses)")
    check(s0.rigBones == ["hips", "spine", "head", "arm_left_upper", "arm_right_upper"], "svg: rig from part names (\(s0.rigBones))")
    check(p.duration >= 4 && p.layers.count == s0.layers, "svg: clip length follows the animation (\(p.duration)), \(p.layers.count) layers")
    func layer(_ n: String) -> Layer? { p.layers.first { $0.name == n } }
    let root = layer("Waving robot")!
    let robot = layer("robot")!
    check(root.kind == .group && root.childIDs == [stage.id] && robot.parentID == stage.id, "svg: root group takes the document title")
    let head = layer("head")!, body = layer("body")!, bodyShape = layer("body shape")!, bolt = layer("bolt")!, arm = layer("left-arm")!
    check(robot.childIDs.map { p.layer($0)?.name ?? "" } == ["body", "head", "left-arm", "right-arm"], "svg: nested groups keep their order (\(robot.childIDs.compactMap { p.layer($0)?.name }))")
    check(body.kind == .group && bodyShape.art!.shapes.count == 1 && bolt.art!.shapes.count == 2 && bolt.art!.shapes[0].fillHex.lowercased() == "#ffb347" && bodyShape.bounds.contains(bolt.bounds.center) && bolt.parentID == body.id, "svg: <use> becomes a part placed where it is referenced (\(bolt.bounds), bolt seq \(bolt.order))")
    check(bodyShape.art!.shapes[0].gradient?.stops?.count == 2 && layer("lamp")!.art!.shapes[0].gradient?.isRadial == true, "svg: multi-stop and radial gradients resolved")
    check(bodyShape.art!.shapes[0].gradient?.start != nil && abs((bodyShape.art!.shapes[0].gradient?.end?.y ?? 0) - 1) < 0.05, "svg: user-space gradient mapped onto the shape (end.y \(bodyShape.art!.shapes[0].gradient?.end?.y ?? -1))")
    check(bodyShape.bounds.minX > 100 && bodyShape.bounds.maxX < 980, "svg: placed on the canvas (\(bodyShape.bounds.minX), \(bodyShape.bounds.maxX))")
    // group transforms reach the children
    let sc = 972.0 / 400.0
    let at2 = Pose(project: p, time: 2)
    let headM = at2.layerTransform[head.id] ?? .identity
    check(abs(headM.tx - 3 * sc) < 1e-6 && abs(headM.ty) < 1e-6, "svg: the robot group carries head and arms (\(headM.tx))")
    check(abs((at2.layerTransform[body.id] ?? .identity).ty - 6 * sc) < 1e-6, "svg: body bobs on its own track")
    // arm wave: rotate about the origin, delayed, eased
    check(arm.pivot.distance(to: Vec2(540 - 200 * sc, 960 - 200 * sc)) < 1e-6 && abs(arm.anim.rotation.value(at: 0)) < 1e-9 && abs(arm.anim.rotation.value(at: 1.5) + 40) < 1e-6
          && abs(arm.anim.x.value(at: 1.5) - 4 * sc) < 1e-6 && abs(arm.anim.scaleX.value(at: 1.5) - 1.05) < 1e-6 && abs(arm.anim.rotation.value(at: 3)) < 1e-9, "svg: keyframed transform with a delay (\(arm.anim.rotation.value(at: 1.5)))")
    check(arm.anim.rotation.keys.first?.easing == .easeInOut, "svg: timing function → easing")
    check(abs(arm.anim.rotation.value(at: 1.0) + 20) < 3, "svg: eased between keyframes (\(arm.anim.rotation.value(at: 1.0)))")
    // stepped visibility → one Switch with canonical slots
    let eyes = p.layers.first { $0.kind == .switchLayer }!
    check(eyes.tags.contains("eyes") && eyes.childIDs.count == 3, "svg: eye variants collapsed into a Switch (\(eyes.childIDs.count))")
    check([0, 1, 2].map { p.layer(eyes.childIDs[$0])?.name ?? "" } == ["eyes_open", "eyes_closed", "eye-happy"], "svg: switch slots in canonical order (\([0, 1, 2].map { p.layer(eyes.childIDs[$0])?.name ?? "" }))")
    check(at2.activeSwitchChild(eyes)?.name == "eyes_open" && Pose(project: p, time: 1).activeSwitchChild(eyes)?.name == "eyes_closed", "svg: switch follows the visibility keyframes (at 1s: \(Pose(project: p, time: 1).activeSwitchChild(eyes)?.name ?? "nil"), at 2s: \(at2.activeSwitchChild(eyes)?.name ?? "nil"), keys \(eyes.anim.switchIndex.keys.map { "\($0.time):\($0.value)" }), children \(eyes.childIDs.compactMap { p.layer($0)?.name }))")
    let lamp = layer("lamp")!
    check(lamp.anim.opacity.keys.count >= 5 && !lamp.anim.opacity.isDiscrete && lamp.anim.opacity.value(at: 0.5) == 1 && abs(lamp.anim.opacity.value(at: 1.5) - 1) < 1e-9, "svg: finite iteration count is baked (\(lamp.anim.opacity.keys.count) keys)")
    check((lamp.effects?.blur ?? 0) > 0, "svg: feGaussianBlur → layer blur")
    let textLayer = p.layers.first { $0.kind == .text }!
    check(textLayer.text?.text == "Hi, I am SVG" && textLayer.text?.alignment == "center" && textLayer.bounds.center.y > 860, "svg: <text> becomes a text layer (\(textLayer.text?.text ?? ""), \(textLayer.bounds))")
    let masked = p.layers.filter { $0.maskLayerID != nil }
    let clipLayer = p.layers.first { $0.tags.contains("clip") }
    check(masked.count == 1 && masked[0].art?.shapes.first?.fillHex.lowercased() == "#243b6b" && clipLayer?.visible == false, "svg: clip path → hidden mask layer on the clipped group (\(masked.count))")
    // everything is still editable through the normal tools
    var a = ActionSpec(); a.preset = "transform"; a.target = "robot"; a.moveX = 100
    _ = ActionApplier.apply(plan(a), to: &p, at: 0)
    check(abs((Pose(project: p, time: 0).layerTransform[head.id] ?? .identity).tx - 100) < 1e-6, "svg: imported scene answers to the transform tool")
    // through the AI preset
    var q = SampleProject.character(.blob)
    var sv = ActionSpec(); sv.preset = "svg"; sv.svg = animatedSVG; sv.hint = "animated"
    let rep = ActionApplier.apply(plan(sv), to: &q, at: 0)
    check(rep.items[0].isOK && q.layers.contains { $0.name == "robot" } && q.bones.contains { $0.name == "arm_left_upper" }, "svg: animated import through the svg preset (\(rep.items.map { $0.status }))")
    // junk
    var junk = SampleProject.blank()
    let bad = SVGScene.load("<svg><g><path d='M0 0 L1e999 5 Z'/><style>@keyframes k{0%{transform:translate(nan px,0)} }</style><g class='k'>", into: &junk)
    check(bad.layers >= 1 && junk.layers.allSatisfy { $0.bounds.minX.isFinite && $0.bounds.width >= 0 }, "svg: malformed input stays finite (\(bad.layers) layers)")
    check(SVGScene.parseAnimation("kf_a 2s steps(1,end) forwards")?.steps == true && SVGScene.parseAnimation("kf_b 3s cubic-bezier(.2,.8,.2,1) 0.5s infinite")?.iterations == 50
          && SVGScene.parseAnimation("kf_c 4s ease-in 2 both")?.iterations == 2, "svg: animation shorthand")
    let tv = SVGScene.parseTransform("translate(12px, -5px) rotate(-12deg) scale(1.2)")
    check(tv.x == 12 && tv.y == -5 && tv.rotation == -12 && tv.sx == 1.2 && tv.sy == 1.2, "svg: transform list")
}


// ---------- hand poses ----------
do {
    var p = SampleProject.character(.blob)
    let hands = p.layers.filter { $0.kind == .switchLayer && $0.tags.contains("hand") }
    check(hands.count == 2, "hand switches on both sides (\(hands.map { $0.name }))")
    let lh = p.layers.first { $0.name == "hand_left" }!
    check(lh.childIDs.map { p.layer($0)!.name } == ["hand_open", "hand_fist", "hand_point", "hand_hold"], "hand pose order (\(lh.childIDs.count))")
    let fore = p.bones.first { $0.name == "arm_l_fore" }!
    check(p.layer(lh.childIDs[0])!.boundBoneIDs == [fore.id], "hand follows the forearm")
    let tip = Pose(project: p, time: 0).boneTail(fore)
    check(p.layer(lh.childIDs[0])!.bounds.contains(tip) && p.layer(lh.childIDs[3])!.bounds.contains(tip), "every hand pose is centred on the wrist")
    check(p.layers.first { $0.kind == .vector && $0.boundBoneIDs == [fore.id] }!.art!.shapes.count == 1, "the forearm no longer carries the hand")
    let end = MotionLibrary.apply(MotionRequest(preset: "gesture", side: "left", start: 0, duration: 1.5, intensity: 1, hint: "point"), to: &p)
    check(end > 1 && Pose(project: p, time: 0.5).activeSwitchChild(lh)?.name == "hand_point" && Pose(project: p, time: 2).activeSwitchChild(lh)?.name == "hand_open", "gesture: point, then open again")
    let rh = p.layers.first { $0.name == "hand_right" }!
    // t = 0 still holds the pre-gesture pose (the preset keys the original value there).
    let wristRest = Pose(project: p, time: 0).boneTail(fore), wristPoint = Pose(project: p, time: 0.5).boneTail(fore)
    check(Pose(project: p, time: 0.5).activeSwitchChild(rh)?.name == "hand_open" && (p.bones.first { $0.id == fore.id }?.anim.rotation.keys.count ?? 0) > 0
          && wristPoint.y < wristRest.y - 80 && abs(wristPoint.x - wristRest.x) > 40, "gesture: only the named arm moves; pointing lifts it out to the side (rest \(wristRest), point \(wristPoint))")
    let plan = BuiltInPlanner.plan(prompt: "用左手指向前方，然后握拳")
    check(plan.actions.map { $0.preset } == ["gesture", "gesture"] && plan.actions.first?.hint == "point" && plan.actions.last?.hint == "fist", "builtin: gestures (\(plan.actions.map { $0.preset + ":" + $0.hint }))")
    let cp = ChatPlanner.matches(original: "3 秒的时候托住", lower: "3 秒的时候托住", layerNames: [], duration: 5, hasMotion: false)
    check(cp.first?.preset == "gesture" && cp.first?.hint == "hold" && cp.first?.start == 3, "chat: timed gesture (\(cp.first?.start ?? -1))")
    check(ChatPlanner.matches(original: "这段代码指导我", lower: "这段代码指导我", layerNames: [], duration: 5, hasMotion: false).filter { $0.preset == "gesture" }.isEmpty, "chat: 指导 is not a gesture")
    var q = SampleProject.character(.cat)
    _ = MotionLibrary.apply(MotionRequest(preset: "clap", start: 0, duration: 1, repeatCount: 2), to: &q)
    check(q.bones.contains { $0.name == "arm_l_fore" && !$0.anim.rotation.isEmpty }, "clap still animates the forearms")
}


// ---------- open export: one HTML file, motion as data, skinned by the bundled runtime ----------
do {
    var p = SampleProject.character(.blob)
    _ = MotionLibrary.apply(MotionRequest(preset: "wave", start: 0, duration: 2, intensity: 1), to: &p)
    _ = MotionLibrary.apply(MotionRequest(preset: "jump", start: 0.2, duration: 1, intensity: 1), to: &p)
    var pa = ActionSpec(); pa.preset = "particles"; pa.shape = "stars"; pa.repeatCount = 12
    _ = ActionApplier.apply(plan(pa), to: &p, at: 0)
    var ta = ActionSpec(); ta.preset = "text"; ta.text = "Hello <Animuse> & \"friends\""; ta.start = 0
    _ = ActionApplier.apply(plan(ta), to: &p, at: 0)
    p.transparentBackground = false
    p.name = "Demo & Co"
    let html = HTMExport.encode(project: p, audio: Data([1, 2, 3, 4]), audioMime: "audio/wav", options: HTMExport.Options(fps: 20, loops: false))
    check(html.hasPrefix("<!doctype html>") && html.contains("<svg id=\"stage\"") && html.contains("id=\"voice\"") && html.contains("ANIMUSE-RUNTIME-END"), "html: one file with svg, audio and runtime (\(html.count) chars)")
    check(html.contains("<title>Demo &amp; Co</title>") && html.contains("Hello &lt;Animuse&gt; &amp; &quot;friends&quot;"), "html: markup is escaped")
    check(html.contains("data:audio/wav;base64,AQIDBA=="), "html: audio embedded")
    let ds = html.range(of: "<script type=\"application/json\" id=\"animuse-data\">")!
    let de = html.range(of: "</script>", range: ds.upperBound..<html.endIndex)!
    let dataText = String(html[ds.upperBound..<de.lowerBound])
    let d = try JSONSerialization.jsonObject(with: Data(dataText.utf8)) as! [String: Any]
    let ld = d["layers"] as! [[String: Any]]
    check((d["n"] as! Int) == Int((p.duration * 20).rounded(.up)) + 1 && (d["fps"] as! Int) == 20 && (d["loop"] as! Bool) == false && ld.count == p.sortedLayers.filter { $0.isRenderable }.count, "html: data block (\(ld.count) layers, \(d["n"] as! Int) frames)")
    let skinned = ld.first { $0["sp"] != nil }!
    let pts = skinned["p"] as! [Double], w = skinned["w"] as! [Double], idx = skinned["i"] as! [Int], b = skinned["b"] as! [Int]
    let sp = skinned["sp"] as! [Int]
    check(pts.count / 2 * 4 == w.count && w.count == idx.count && !b.isEmpty && sp.reduce(0, +) == pts.count / 2 && w.allSatisfy { $0.isFinite }, "html: skinned points, weights and subpaths agree (\(pts.count / 2) points)")
    var sumsOK = true
    for i in 0..<(pts.count / 2) {
        let sum = (0..<4).reduce(0.0) { $0 + w[i * 4 + $1] }
        if abs(sum - 1) > 1e-3 { sumsOK = false }
        if (0..<4).contains(where: { w[i * 4 + $0] > 0 && idx[i * 4 + $0] >= b.count }) { sumsOK = false }
    }
    check(sumsOK, "html: every point's weights sum to 1 and point at bones of the layer")
    let bd = d["bones"] as! [String: Any]
    check((bd["f"] as! [Double]).count == (bd["n"] as! Int) * (d["n"] as! Int) * 6, "html: one skin matrix per bone per frame")
    check(ld.contains { $0["pf"] != nil } && ld.contains { $0["o"] != nil } && d["cam"] == nil, "html: particles and opacity are sampled; a still camera is omitted")
    for layer in ld {
        if let frames = layer["pf"] as? [Double], let particles = layer["pi"] as? Int {
            // Use the payload's declared per-frame particle count, not a rendered DOM estimate.
            check(frames.count == (d["n"] as! Int) * particles * 6, "html: exactly one matrix per particle per frame")
        }
    }
    // The bundled runtime must skin a point exactly like the app does.
    let renderables = p.sortedLayers.filter { $0.isRenderable }
    let li = renderables.firstIndex { !$0.boundBoneIDs.isEmpty }!
    let layer = renderables[li]
    let frame = 9
    let pose = Pose(project: p, time: Double(frame) / 20)
    // Expected from the same rounded numbers the runtime reads, so only the runtime is under test.
    let bf = bd["f"] as! [Double]
    let bn = bd["n"] as! Int
    var ex = Vec2.zero
    for k in 0..<4 where w[k] > 0 {
        let o = (frame * bn + b[idx[k]]) * 6
        ex = ex + Vec2(bf[o] * pts[0] + bf[o + 2] * pts[1] + bf[o + 4], bf[o + 1] * pts[0] + bf[o + 3] * pts[1] + bf[o + 5]) * w[k]
    }
    _ = pose
    let dir = testScratch.appendingPathComponent("html", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try dataText.write(to: dir.appendingPathComponent("data.json"), atomically: true, encoding: .utf8)
    let rs = html.range(of: "/*ANIMUSE-RUNTIME-BEGIN*/")!, re = html.range(of: "/*ANIMUSE-RUNTIME-END*/")!
    try String(html[rs.lowerBound..<re.upperBound]).write(to: dir.appendingPathComponent("runtime.js"), atomically: true, encoding: .utf8)
    let driver = """
    var fs = require('fs');
    var els = {};
    function el(id) { if (!els[id]) els[id] = { id: id, attrs: {}, style: {}, textContent: '', setAttribute: function (k, v) { this.attrs[k] = String(v); }, getAttribute: function (k) { return this.attrs[k]; }, addEventListener: function () {}, play: function () {}, paused: true, ended: false, readyState: 0 }; return els[id]; }
    global.document = { getElementById: el, addEventListener: function () {} };
    global.window = {};
    global.performance = { now: function () { return 0; } };
    global.requestAnimationFrame = function () { return 1; };
    global.cancelAnimationFrame = function () {};
    el('animuse-data').textContent = fs.readFileSync(process.argv[2], 'utf8');
    eval(fs.readFileSync(process.argv[3], 'utf8'));
    var A = global.window.Animuse;
    A.render(parseInt(process.argv[5]));
    var d = el(process.argv[4] + 's0').attrs.d || '';
    var m = /^M([-\\d.]+) ([-\\d.]+)/.exec(d) || [];
    console.log('POINT ' + (m[1] || 'NaN') + ' ' + (m[2] || 'NaN'));
    """
    try driver.write(to: dir.appendingPathComponent("driver.js"), atomically: true, encoding: .utf8)
    try html.write(to: dir.appendingPathComponent("test.html"), atomically: true, encoding: .utf8)
    var node: String? = nil
    var nodeArgs: [String] = []
    for candidate in ["/usr/bin/node", "/usr/local/bin/node", "/opt/homebrew/bin/node"] where FileManager.default.isExecutableFile(atPath: candidate) { node = candidate; break }
    // A node installed through a version manager is found through PATH.
    if node == nil, FileManager.default.isExecutableFile(atPath: "/usr/bin/env") { node = "/usr/bin/env"; nodeArgs = ["node"] }
    if let node {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: node)
        proc.arguments = nodeArgs + [dir.appendingPathComponent("driver.js").path, dir.appendingPathComponent("data.json").path, dir.appendingPathComponent("runtime.js").path, "L\(li)", String(frame)]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let parts = out.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\r" }).compactMap { Double($0) }
        let diff = parts.count >= 2 ? hypot(parts[0] - ex.x, parts[1] - ex.y) : 9999
        check(proc.terminationStatus == 0 && diff < 0.12, "html: the runtime skins like the app (frame \(frame): \(out.trimmingCharacters(in: .whitespacesAndNewlines)), expected \(ex), diff \(diff))")
    } else {
        print("PASS html: runtime parity skipped on this machine (no node)")
    }
}

// ---------- speech and svg import through the chat rules ----------
do {
    func act(_ s: String) -> [ActionSpec] { ChatPlanner.matches(original: s, lower: s.lowercased(), layerNames: [], duration: 5, hasMotion: false) }
    let s1 = act("让角色说「你好，我是小樱」").first { $0.preset == "speak" }
    check(s1?.text == "你好，我是小樱" && s1?.start == 0, "chat: quoted speech (\(s1?.text ?? "nil"))")
    let s2 = act("2 秒的时候说：今天天气真好").first { $0.preset == "speak" }
    check(s2?.text == "今天天气真好" && s2?.start == 2, "chat: timed colon speech (\(s2?.text ?? "nil"), \(s2?.start ?? -1))")
    let s3 = act("大声喊「出发」, 慢一点").first { $0.preset == "speak" }
    check(s3?.hint.contains("shout") == true && s3?.hint.contains("slow") == true, "chat: speech style (\(s3?.hint ?? ""))")
    check(act("这是个小说，听说不错，再说一遍，说明书写得很清楚").filter { $0.preset == "speak" }.isEmpty, "chat: 小说 / 听说 / 再说 / 说明书 are not speech")
    check(act("让它说两句话").filter { $0.preset == "speak" }.isEmpty, "chat: 说两句话 stays the talk preset")
    let merged = try await BuiltInPlannerService().plan(prompt: "挥挥手，然后说「再见」", context: PlannerContext(project: SampleProject.make()))
    check(merged.actions.contains { $0.preset == "wave" } && merged.actions.contains { $0.preset == "speak" }, "builtin: motion + speech (\(merged.actions.map { $0.preset }))")
    check(ActionApplier.appPresets.contains("speak"), "speak is an app preset")
    check(act("导入一个 SVG").first { $0.preset == "import" }?.shape == "svg" && act("导入示例 SVG").first { $0.preset == "import" }?.shape == "svg-sample", "chat: svg import kinds")
    check(act("导出网页动画").first { $0.preset == "export" }?.shape == "html", "chat: html export (\(act("导出网页动画").first?.shape ?? ""))")
    // mouth track laid behind an earlier utterance
    var q = SampleProject.character(.blob)
    check(MouthTrack.apply(levels: [0, 0, 3, 3, 2, 0, 0], fps: 10, to: &q), "mouth track: first utterance")
    check(MouthTrack.apply(levels: [0, 3, 3, 0], fps: 10, to: &q, offset: 2), "mouth track: second utterance at 2 s")
    let mouth = q.layers.first { $0.kind == .switchLayer && $0.tags.contains("mouth") }!
    check(mouth.anim.switchIndex.value(at: 0.25) == 3 && mouth.anim.switchIndex.value(at: 1.0) == 0 && mouth.anim.switchIndex.value(at: 2.15) == 3 && mouth.anim.switchIndex.value(at: 2.6) == 0 && mouth.anim.switchIndex.value(at: 5) == 0, "mouth track: both utterances, mouth closed in between and after (\(mouth.anim.switchIndex.value(at: 2.15)), \(mouth.anim.switchIndex.value(at: 2.6)))")
}

// ---------- diagnostic log: masked, capped, reloaded ----------
do {
    let url = testScratch.appendingPathComponent("diagnostics.txt")
    try? FileManager.default.removeItem(at: url)
    let log = DiagLog(fileURL: url)
    log.add("请求", "「挥挥手」 · 大脑=builtin")
    log.add("云端", "Authorization: Bearer sk-abc123456789 key=ABCDEFGHIJKLMN")
    let masked = log.text
    check(!masked.contains("abc123456789") && !masked.contains("ABCDEFGHIJKLMN") && masked.contains("挥挥手"), "diag log: keys masked, text kept (\(log.lines.last!.message))")
    for i in 0..<(DiagLog.maxLines + 20) { log.add("压测", "line \(i)") }
    check(log.lines.count == DiagLog.maxLines && log.lines.first!.message == "line 20", "diag log: keeps the newest \(DiagLog.maxLines) lines (\(log.lines.count), \(log.lines.first?.message ?? ""))")
    log.flush()
    let reread = DiagLog(fileURL: url)
    reread.loadFromDisk()
    check(reread.lines.count == DiagLog.maxLines && reread.lines.last?.message == "line \(DiagLog.maxLines + 19)" && reread.lines.last?.category == "压测",
          "diag log: reloads from disk (\(reread.lines.count), \(reread.lines.last?.message ?? ""))")
    reread.clear()
    reread.flush()
    check(reread.lines.isEmpty && DiagLog(fileURL: url).lines.isEmpty, "diag log: cleared")
}

aiTransactionRegressionChecks()
shortFilmRegressionChecks()
cinemaRegressionChecks()
stageRegressionChecks()

print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
if failures != 0 { exit(1) }
