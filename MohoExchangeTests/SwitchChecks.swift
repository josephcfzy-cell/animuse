import Foundation

private func assertPose(_ p: Project, _ id: UUID, _ names: [String]) {
    let root = p.layer(id)!
    for (f, expected) in names.enumerated() {
        let pose = Pose(project: p, time: Double(f) / Double(p.fps))
        check(pose.activeSwitchChild(root)?.name == expected, "frame \(f + 1) should select \(expected)")
        for cid in root.childIDs {
            let child = p.layer(cid)!
            check(pose.isVisible(child) == (child.name == expected))
        }
    }
}

func switchChecks() throws {
    let t = Track(defaultValue: 0, isDiscrete: true, keys: [Keyframe(time: 0.5, value: 2)])
    check(t.value(at: 0.5.nextDown) == 0 && t.value(at: 0.5) == 2 && t.value(at: 0.5.nextUp) == 2)
    var p = Project(name: "灯号 · Switch study")
    p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 1; p.fps = 24
    p.transparentBackground = false; p.backgroundHex = "#142038"
    func lamp(_ x: Double, _ color: String) -> VectorArt {
        VectorArt(shapes: [VectorShape(fillHex: color, commands: Shapes.circle(center: Vec2(x, 90), r: 42))])
    }
    var root = Layer(name: "口型", kind: .switchLayer, order: 1)
    var a = Layer(name: "A", kind: .vector, parentID: root.id, order: 5, art: lamp(85,"#EB5F45"))
    a.bounds = a.art!.bounds
    var b = Layer(name: "O", kind: .vector, parentID: root.id, order: 2, art: lamp(85,"#EFC342"))
    b.bounds = b.art!.bounds
    root.childIDs = [a.id,b.id] // opposite to drawing order
    root.anim.switchIndex.keys = [Keyframe(time: 0, value: 1, easing: .linear)]
    p.layers = [root, a, b]
    let cel = try CelExposure.create(name: "灯号", in: &p)
    let first = p.layer(cel)!.childIDs[0]
    try CelExposure.append(lamp(235, "#70D7CC").shapes[0], rootID: cel, at: 0, in: &p)
    let blank = try CelExposure.stamp(rootID: cel, at: 6/24.0, mode: .blank, in: &p)
    try CelExposure.append(lamp(235, "#C09BFB").shapes[0], rootID: cel, at: 12/24.0, in: &p)
    let third = p.layer(cel)!.childIDs[2]
    let eNames = [first, blank, third].map { p.layer($0)!.name }
    let text = "MohoSwitch1\n1 O\n5 A\n10 A\n15 O\n24 A\n"
    let bytes = Data(("\u{feff}" + text.replacingOccurrences(of: "\n", with:"\r\n")).utf8)
    let draft = try MohoSwitch.preview(bytes, in: p, target: root.id)
    check(draft.rows.count == 5 && draft.oldCount == 1)
    var stale = p; stale.layers[1].name = "Moved"
    rejected { _ = try draft.checked(against: stale) }
    check(p.layers[0].anim.switchIndex.keys.count == 1)
    p = try draft.checked(against: p)
    let out = try MohoSwitch.export(p, target: root.id)
    check(out == Data(text.utf8))
    let dat = work.appendingPathComponent("SwitchStudy.dat")
    try out.write(to: dat)
    let loaded = try MohoSwitch.load(dat, in: p, target: root.id)
    check(loaded.rows == draft.rows)
    let cdat = "MohoSwitch1\n1 \(eNames[0])\n7 \(eNames[1])\n13 \(eNames[2])\n19 \(eNames[0])\n"
    p = try MohoSwitch.preview(Data(cdat.utf8), in: p, target: cel).project
    let cbytes = try MohoSwitch.export(p, target: cel)
    check(cbytes == Data(cdat.utf8))
    let expected = (0..<24).map { i in (i < 4 || (14...22).contains(i)) ? "O" : "A" }
    let eExpected = (0..<24).map { eNames[[0,1,2,0][$0 / 6]] }
    assertPose(p, root.id, expected); assertPose(p, cel, eExpected)
    let conversion = try MohoExchange.encode(p)
    try conversion.bytes.write(to: work.appendingPathComponent("SwitchStudy.moho"))
    let loadedProject = try MohoExchange.decode(conversion.bytes, name: p.name).project
    let pack = work.appendingPathComponent("SwitchStudy.animuse-pack")
    try ProjectPack.save(loadedProject, audioURL: nil, to: pack)
    var q = try ProjectPack.load(Data(contentsOf: pack)).0
    check(q == loadedProject)
    check(q.layer(root.id)?.childIDs == [a.id,b.id])
    check(q.layer(root.id)?.anim.switchIndex.keys.count == 5)
    check(q.layer(blank)?.art?.isEmpty == true)
    check(CelExposure.rows(rootID: cel, in:q).count == 4)
    check(CelExposure.active(rootID: cel, at: 7/24.0, in:q)?.id == blank)
    assertPose(q, root.id, expected); assertPose(q, cel, eExpected)
    let before = PointEditing.points(in:a.art!), after = PointEditing.points(in:q.layer(a.id)!.art!)
    check(before.count == after.count && before.count == 13, "did not retain cubic control topology")
    for (u,v) in zip(before,after) { near(u.position.distance(to: v.position),0) }
    try saveHTML(p,"SwitchSource"); try saveHTML(q,"SwitchStudy")
    try CelExposure.moveKey(rootID: cel, from: 6/24.0, to: 5/24.0, in: &q)
    check(CelExposure.active(rootID: cel, at: 5/24.0, in:q)?.id == blank)
    try CelExposure.append(lamp(235,"#FF0088").shapes[0], rootID: cel, at: 5/24.0, in:&q)
    let edited = try MohoExchange.encode(q).preview.project
    check(CelExposure.active(rootID: cel, at: 5/24.0, in:edited)?.art?.shapes[0].fillHex == "#FF0088")
    check(CelExposure.active(rootID: cel, at: 4/24.0, in:edited)?.id == first)
    print("PASS SwitchLayer + MohoSwitch1 DAT + cel hold/blank/reuse + pack: both tracks all 24 frames, 13 cubic handles, edit and re-export")

    let invalid = ["Bad\n1 A", "MohoSwitch1", "MohoSwitch1\n1 Missing", "MohoSwitch1\n0 A",
                   "MohoSwitch1\n2 A\n2 O", "MohoSwitch1\n2 O\n1 A", "MohoSwitch1\n25 O", "MohoSwitch1\n-1 A",
                   "MohoSwitch1\n1 O\0", "MohoSwitch1\n１ O", "MohoSwitch1\n+1 O", "MohoSwitch1\n1.5 A"]
    for item in invalid { rejected { _ = try MohoSwitch.preview(Data(item.utf8),in:p,target:root.id) } }
    rejected { _ = try MohoSwitch.preview(Data([255,255]),in:p,target:root.id) }
    rejected { _ = try MohoSwitch.preview(Data(repeating:0,count:MohoSwitch.maxBytes+1),in:p,target:root.id) }
    rejected { _ = try MohoSwitch.preview(bytes,in:p,target:a.id) }
    rejected { _ = try MohoSwitch.load(URL(string:"https://example.invalid/voice.dat")!,in:p,target:root.id) }
    var broken = p; broken.layers[1].name = "O"
    rejected { _ = try MohoSwitch.preview(bytes,in:broken,target:root.id) }
    let duplicateCopy = try MohoExchange.encode(broken).preview
    check(duplicateCopy.notes.contains { $0.contains("唯一名称") })
    check(duplicateCopy.project.layer(root.id)?.childIDs == root.childIDs)
    broken = p; broken.layers[0].anim.switchIndex.keys[1].value = .infinity
    rejected { _ = try MohoExchange.encode(broken) }
    broken = p; broken.layers[0].anim.switchIndex.keys[1].value = 47
    rejected { _ = try MohoExchange.encode(broken) }
    broken = p; broken.layers[0].childIDs = [a.id,a.id]
    rejected { _ = try MohoExchange.encode(broken) }
    broken = p; broken.layers[0].anim.switchIndex.keys[1].time = 4.25/24
    rejected { _ = try MohoSwitch.export(broken,target:root.id) }
    let subframe = try MohoExchange.encode(broken).preview
    near(subframe.project.layer(root.id)!.anim.switchIndex.keys[1].time,5/24.0)
    check(subframe.notes.contains { $0.contains("非整帧") })
    broken = p; broken.layers[2].kind = .image; broken.layers[2].art = nil
    let blanked = try MohoExchange.encode(broken).preview
    check(blanked.notes.contains { $0.contains("同名空白") })
    check(blanked.project.layer(b.id)?.art?.isEmpty == true)
    assertPose(blanked.project, root.id, expected)
    print("PASS switch refusal: bad names, malformed controls/bytes, duplicate or unordered keys, out-of-range, stale preview and invalid target; placeholder timing preserved")
}

func switchFixtures(_ root: URL) throws {
    for (name, version, layers, bones, shapes, count) in [
        ("ayman.moho",1043,40,28,55,1),
        ("ep01_scene1_redwater.moho",1040,84,51,183,46),
        ("ep02_sc01_open_loop_hook.moho",1038,62,31,125,57)
    ] {
        let begin = ProcessInfo.processInfo.systemUptime
        let original = try MohoExchange.load(root.appendingPathComponent(name))
        let s = original.project
        let switches = s.layers.filter { $0.kind == .switchLayer }
        check(original.version == version && s.layers.count == layers && s.bones.count == bones && original.shapeCount == shapes,name)
        check(switches.reduce(0) { $0 + $1.anim.switchIndex.keys.count } == count, name)
        if name == "ep01_scene1_redwater.moho" { check(original.notes.contains { $0.contains("形变插值") }) }
        let read = ProcessInfo.processInfo.systemUptime
        let pack = try ProjectFile.decode(JSONEncoder().encode(s))
        check(pack == s)
        let output = try MohoExchange.encode(pack)
        try output.bytes.write(to:work.appendingPathComponent("Round-" + name))
        let q = output.preview.project
        check(output.preview.shapeCount == shapes && q.bones.count == bones)
        print("ACTIONS",name,s.actionList.count,s.bones.filter { $0.constraints != nil }.count,s.layers.flatMap { $0.smartShapes ?? [] }.count,s.layers.flatMap { $0.smartChannels ?? [] }.count,s.bones.flatMap { $0.smartChannels ?? [] }.count)
        let frames = Int((s.duration * Double(s.fps)).rounded())
        var samples = 0
        for l in switches {
            let copy = q.layer(l.id)!
            check(copy.kind == .switchLayer && copy.childIDs == l.childIDs)
            for f in 0..<frames {
                let time = Double(f) / Double(s.fps)
                let choice = l.anim.switchIndex.value(at:time)
                check(choice == copy.anim.switchIndex.value(at: time))
                if f == 0 || l.anim.switchIndex.keys.contains(where: { $0.time == time }) {
                    let wanted = l.childIDs[Int(choice)]
                    check(Pose(project:q,time:time).activeSwitchChild(copy)?.id == wanted)
                }
                samples += 1
            }
        }
        let finished = ProcessInfo.processInfo.systemUptime
        print("PASS \(name) v\(version) · \(layers) layers / \(bones) bones / \(shapes) shapes / \(count) switch keys / \(samples) sampled choices, output \(output.bytes.count) bytes, read \(Int((read-begin)*1000)) ms, total incl. local round-trip & checks \(Int((finished-begin)*1000)) ms")
    }
}
