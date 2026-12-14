import Foundation

/// Unkeyed legs and torso. Only eye switches, scarf acting and an independent
/// cast shadow are authored ahead of time. The same original vector layers
/// used in the selection regression now exercise the *product's* gait solver.
extension HarborRun {
    mutating func exportedStride() throws {
        manualStride = false
        p.name = "潮汐邮差 · 接地步行与反向跑步"
        p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = 4
        p.transparentBackground = false
        p.bones = [motion]
        landscape()
        try profile(1, 0)
        try profile(-1, 56)
        let right = poses[.right]!, left = poses[.left]!
        // Use compact names so the exact same artwork can be addressed by
        // the built-in Chinese chat grammar as well as the UUID-based sheet.
        for i in p.bones.indices { p.bones[i].name = p.bones[i].name.replacingOccurrences(of: " · ", with: "") }
        for body in [right, left] {
            let d = body == right ? 1.0 : -1.0
            let name = (d > 0 ? "右行" : "左行") + "远袖"
            let arm = Bone(name: name, parentID: body, head: Vec2(1, -36), length: 43)
            p.bones.append(arm)
            pane(name, 9, [
                poly("#153347", [-5,-41, 7,-42, 10,-16, 22,-5, 13,4, 0,-7, -7,-26], 0.38),
                poly("#1D525E", [0,-40, 7,-38, 8,-17, 1,-12], 0.33),
                oval("#192F41", 19,-2, 7,7), poly("#B68D54", [4,-6, 11,-13, 16,-9, 9,-3])
            ], arm, d)
        }
        let group = try p.addRigSet(name: "走向", roots: [right, left])
        try p.setRigFacing(group: group, root: right, facing: .right)
        try p.setRigFacing(group: group, root: left, facing: .left)
        try p.switchRig(id: group, rootID: left, at: 56.0 / 24)
        p.bones[p.boneIndex(left)!].anim.x.defaultValue = 192
        let shadowIndex = p.layers.firstIndex { $0.name == "走位投影" }!
        for (f, x) in [(0, 0), (48, 192), (56, 192), (88, 0)] {
            p.layers[shadowIndex].anim.x.setKey(time: Double(f)/24, value: Double(x), easing: .linear)
        }
        let file = out.appendingPathComponent("Harbor-Input.animuse-pack")
        try ProjectPack.save(p, audioURL: nil, to: file)
        let original = try ProjectPack.load(Data(contentsOf: file)).0
        expect(original == p && original.bones.allSatisfy { $0.name.hasSuffix("飘带") || $0.anim.isEmpty })
        let vm = AppModel()
        vm.project = original
        func resolve(_ name: String) -> UUID { original.bones.first { $0.name == name }!.id }
        for rightward in [true, false] {
            let prefix = rightward ? "右行" : "左行"
            let front = prefix + "近腿", rear = prefix + "远腿"
            let s = GroundedGaitSpec(root: resolve(prefix), nearShin: resolve(front + "小腿"),
                farShin: resolve(rear + "小腿"), nearFoot: resolve(front + "踝"), farFoot: resolve(rear + "踝"),
                first: rightward ? 0 : 56, last: rightward ? 48 : 88, distance: rightward ? 192 : -192,
                ankleY: 289, steps: 4, lift: rightward ? 14 : 21, bounce: rightward ? 3 : 5,
                overlap: rightward ? 0.2 : -0.3, nearArm: resolve(prefix + "袖"), farArm: resolve(prefix + "远袖"), swing: rightward ? 22 : 33)
            let draft = try GroundedGaitReview(project: vm.project, spec: s)
            let r = draft.report
            print("Courier", prefix, "frames", r.frames, "double", r.doubleSupport,
                  "flight", r.airborne, "keys", r.keys, "max error", r.maxError)
            expect(r.maxError < 1e-7 && r.frames == s.last - s.first + 1)
            expect(rightward ? r.airborne == 0 && r.doubleSupport == 13 : r.airborne == 9)
            try vm.commitGroundedGait(draft, matching: s)
            let scarf = resolve(prefix + "飘带")
            expect(vm.project.bone(scarf) == original.bone(scarf))
            expect(vm.project.rigSetList == original.rigSetList && vm.project.layers == original.layers)
            for c in r.contacts {
                let id = c.near ? s.nearFoot! : s.farFoot!
                let foot = vm.project.bone(id)!
                for f in c.first...c.last {
                    let frame = Pose(project: vm.project, time: Double(f) / 24)
                    let base = rightward ? 216.0 : 408.0
                    let step = (c.position.x - base) / (rightward ? 48 : -48) - 0.5
                    expect(abs(step.rounded() - step) < 1e-7)
                    expect(frame.boneHead(foot).distance(to: Vec2(c.position.x, 289)) < 1e-7)
                    expect(abs(frame.boneWorldAngle(foot)) < 1e-7)
                }
            }
        }
        expect(vm.revisions == 2)
        try save(vm.project, "Harbor-Stride")
        print("PASS authored input → two controller edits → loadable project and HTML; scarf, eyes and art unchanged")
    }
}
