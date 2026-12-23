import Foundation

extension StudioChatTests {
    static func generatedCurveBridge() async throws {
        let before = total, failedBefore = failures.count
        func decodeCurve(_ spec: ActionSpec, _ ease: String, _ values: [Double?]) -> ActionSpec? {
            var a = spec
            return StudioDeviceBrief.mapGeneratedCurve(&a,ease:ease,cp1x:values[0],cp1y:values[1],
                                                       cp2x:values[2],cp2y:values[3]) ? a : nil
        }
        var base = Project(name:"端侧审批缓动校准")
        base.duration = 3; base.fps = 24
        var arm = Bone(name:"摆臂",head:Vec2(80,96),length:60)
        arm.anim.rotation.setKey(time:0,value:0,easing:.linear)
        arm.anim.rotation.setKey(time:1,value:80,easing:.linear)
        base.bones = [arm]
        let drafted = try await edited("第0秒保存动作 弧光，持续1秒；第1秒引用动作 弧光 为 出场，持续1秒",base)
        guard let source = drafted.actionList.first else { check(false,"device curve fixture action source"); return }
        let input = try PlanParser.parse(#"[{"preset":"source_key","target":"弧光","side":"bone","text":"摆臂","switchTo":"rotation","from":0,"shape":"ease","ease":"linear"}]"#)
        guard let spec = input.actions.first else { check(false,"device curve missing source channel"); return }
        let curve:[Double?] = [0.21, -0.28, 0.41, 0.66]
        let expected = try PlanParser.parse(#"[{"preset":"source_key","target":"弧光","side":"bone","text":"摆臂","switchTo":"rotation","from":0,"shape":"ease","ease":"bezier","cp1x":0.21,"cp1y":-0.28,"cp2x":0.41,"cp2y":0.66}]"#)
        if let typed = decodeCurve(spec,"bezier",curve) {
            check(expected.actions == [typed],"generated action equals cloud wire with explicit nondefault handles")
            var plan = PlanSpec(); plan.actions = [typed]
            let candidate = PreparedPlan.baked(plan, project: drafted, at: 0)
            if let next = candidate.editedProject {
                let reopened = try ProjectFile.decode(JSONEncoder().encode(next))
                let key = reopened.actionList.first?.bones[arm.id]?.rotation.keys.first
                check(reopened == next && key?.easing == .bezier && key?.cp1 == Vec2(0.21,-0.28) &&
                      key?.cp2 == Vec2(0.41,0.66),"generated source curve persists through actual native edit and reopen")
                check(reopened.actionList.first?.id == source.id &&
                      reopened.actionInstanceList == drafted.actionInstanceList,"source placements untouched")
                let angle = Pose(project:next,time:1.25).boneWorldAngle(arm)
                let original = Pose(project:drafted,time:1.25).boneWorldAngle(arm)
                check(angle.isFinite && abs(angle-original) > 0.015,"actual referenced pose responds to explicit curve")
                if let dir = performanceFolder {
                    try FileManager.default.createDirectory(at:dir.appendingPathComponent("DeviceCurve"),withIntermediateDirectories:true)
                    try ProjectPack.save(next,audioURL:nil,to:dir.appendingPathComponent("DeviceCurve").appendingPathComponent("校准.animuse-pack"))
                }
            } else { check(false,"generated curve native edit \(candidate.report.items.map(\.status))") }
        } else { check(false,"valid device handle refused") }
        check(decodeCurve(spec,"linear",[nil,nil,nil,nil])?.ease == "linear","device linear must not become default")
        let direction = [0,1,2,3]
        for index in direction {
            var missing = curve; missing[index] = nil
            check(decodeCurve(spec,"bezier",missing) == nil,"missing handle \(index) must fail")
        }
        check(decodeCurve(spec,"bezier",[0.21,.nan,0.41,0.66]) == nil,"invalid handle rejected")
        check(decodeCurve(spec,"bezier",[0.21,0.28,-0.41,0.66]) == nil,"out-of-domain x rejected")
        check(decodeCurve(spec,"linear",curve) == nil,"cannot silently discard extraneous handles")
        var report = ActionSpec(); report.preset = "subject_camera"
        check(decodeCurve(report,"bezier",curve) == nil,"unimplemented curve is not reported as executed")
        check(decodeCurve(report,"linear",[nil,nil,nil,nil])?.ease == "easeInOut","legacy unused easing default unchanged")
        var camera = ActionSpec(); camera.preset = "camera_move"; camera.moveX = 80
        if let a = decodeCurve(camera,"bezier",curve) {
            var plan = PlanSpec(); plan.actions = [a]
            let p = PreparedPlan.baked(plan, project: base, at: 0).editedProject
            check(p?.camera.x.keys.first?.cp1 == Vec2(0.21,-0.28),"camera pan preserves requested handle")
            plan.actions[0].value = 2
            check(PreparedPlan.baked(plan, project: base, at: 0).editedProject == nil,"overshooting zoom still rejected by real validator")
        } else { check(false,"camera curve adapter refused supported value") }
        if failures.count == failedBefore {
            print("DeviceCurve: \(total-before) host bridge checks, native editor transaction and pack round-trip; Apple generator not run.")
        }
    }
}
