import XCTest
@testable import Animuse
final class CurveStudioAcceptanceTests: XCTestCase {
    func testCurveSnapFramesPreservesIdentityAndRejectsCollision() throws {
        var p = Project(name:"整帧吸附")
        try p.setFrameRate(numerator:24000,denominator:1001)
        p.duration = 2
        let clock = p.frameClock
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF8833",commands:Shapes.circle(center:Vec2(20,30),r:7))])
        var layer = Layer(name:"点",kind:.vector,art:art,bounds:art.bounds)
        XCTAssertEqual(try CurveStudio.snappedTime(clock.seconds(4)+0.01,in:p),clock.seconds(4))
        XCTAssertThrowsError(try CurveStudio.snappedTime(-0.01,in:p))
        XCTAssertThrowsError(try CurveStudio.snappedTime(.infinity,in:p))
        var first = Keyframe(time:clock.seconds(4)+0.01,value:15,easing:.easeOut)
        first.editorialLabel = .blue
        layer.anim.x.keys = [.init(time:0,value:0),first,.init(time:clock.seconds(12)-0.01,value:80)]
        layer.anim.y.keys = [.init(time:0,value:0),.init(time:clock.seconds(7)+0.01,value:20)]
        p.layers = [layer]
        _ = try CurveStudio.group("XY",channels:["layer:点:x","layer:点:y"],in:&p)
        let original = p
        let request = "曲线组吸附整帧 XY 0到1秒"
        let action = try XCTUnwrap(StudioPhrases.plan(request)?.actions.first)
        XCTAssertEqual(action.shape,"snapFrames")
        XCTAssertTrue(StudioDynamics.transform.requiresExactRequest(action))
        var wrong = action; wrong.moveX = 2
        XCTAssertFalse(StudioDynamics.transform.valid(wrong))
        _ = try CurveStudio.apply(.snapFrames,"XY",from:0,to:1,in:&p)
        let x = p.layers[0].anim.x.keys
        XCTAssertEqual(x.map(\.time),[0,clock.seconds(4),clock.seconds(12)])
        XCTAssertEqual(p.layers[0].anim.y.keys[1].time,clock.seconds(7))
        var expected = first; expected.time = clock.seconds(4)
        XCTAssertEqual(x[1],expected)
        XCTAssertEqual(try ProjectFile.decode(JSONEncoder().encode(p)),p)
        var agentDraft = original
        _ = StudioDynamics.transform.apply(action,at:0,in:&agentDraft)
        XCTAssertEqual(agentDraft,p)
        var collision = original
        collision.layers[0].anim.x.keys.insert(.init(time:clock.seconds(4)-0.005,value:10),at:1)
        let prior = collision
        XCTAssertThrowsError(try CurveStudio.apply(.snapFrames,"XY",from:0,to:1,in:&collision))
        XCTAssertEqual(collision,prior)
        XCTAssertThrowsError(try CurveStudio.apply(.snapFrames,"XY",from:0,to:1,in:&p))
    }

    func testEvaluatedCurveOverlayIsReadOnly() throws {
        var p = Project(name:"曲线求值")
        p.duration = 2
        p.camera.useTrackCenter = true
        p.camera.x.keys = [.init(time:0,value:100),.init(time:2,value:300)]
        p.camera.x.muted = true
        let row = TimelineChannel.camera(.x)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF8833",commands:Shapes.circle(center:Vec2(20,30),r:7))])
        var layer = Layer(name:"点",kind:.vector,art:art,bounds:art.bounds)
        layer.anim.x.keys = [.init(time:0,value:20,easing:.linear),.init(time:2,value:100)]
        layer.anim.x.muted = true
        p.layers = [layer]
        let localRow = TimelineChannel.layer(layer.id,.x)
        let original = p
        let local = try XCTUnwrap(CurveStudio.Evaluator(p,time:1,rows:[localRow]).sample(localRow))
        XCTAssertEqual(local.authored,60,accuracy:1e-8)
        XCTAssertEqual(local.evaluated,0,accuracy:1e-8)
        XCTAssertEqual(local.scope,"resolved_layer_local_before_binding_parent_path_and_visibility")
        let regularPose = Pose(project:p,time:1)
        XCTAssertTrue(regularPose.curveLayerValues.isEmpty)
        let value = try XCTUnwrap(CurveStudio.Evaluator(p,time:1,rows:[row]).sample(row))
        XCTAssertEqual(value.evaluated,Pose(project:p,time:1).camera.center.x)
        XCTAssertEqual(value.scope,"resolved_camera_center")
        XCTAssertEqual(value.authored,200,accuracy:1e-8)
        let lane = CurveStudio.Lane(row:row,color:0)
        let plot = CurvePlot(project:p,baseline:nil,lanes:[lane],scale:.normalized,window:0...2,showEvaluated:true)
        let series = try XCTUnwrap(plot.series.first)
        XCTAssertEqual(series.evaluated.count,65)
        XCTAssertEqual(series.dots.count,2)
        for point in series.evaluated {
            let actual = series.upper-(point.y-series.origin)*series.unitsPerHeight
            XCTAssertEqual(actual,value.evaluated,accuracy:1e-7)
        }
        XCTAssertEqual(p,original)
        let plain = CurvePlot(project:p,baseline:nil,lanes:[lane],scale:.normalized,window:0...2)
        XCTAssertTrue(plain.series.first?.evaluated.isEmpty == true)
    }

    func testWorldMotionUsesParentAndExactRationalClock() throws {
        var p = Project(name:"世界轨迹")
        try p.setFrameRate(numerator:24000,denominator:1001)
        p.duration = 2
        let clock = p.frameClock
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF8833",commands:Shapes.circle(center:Vec2(20,30),r:7))])
        var parent = Layer(name:"父组",kind:.group)
        var child = Layer(name:"点",kind:.vector,art:art,bounds:art.bounds)
        child.parentID = parent.id; parent.childIDs = [child.id]
        parent.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:200)]
        p.layers = [parent,child]
        let original = p
        let report = try CurveStudio.motion(.layerPivot(child.id),first:0,last:10,step:2,in:p)
        XCTAssertEqual(report.samples.map(\.frame),[0,2,4,6,8,10])
        XCTAssertEqual(report.intervals,5)
        XCTAssertEqual(try XCTUnwrap(report.peakSpeed),100,accuracy:1e-7)
        XCTAssertEqual(try XCTUnwrap(report.peakAcceleration),0,accuracy:1e-6)
        XCTAssertEqual(report.distance,clock.seconds(10)*100,accuracy:1e-7)
        for sample in report.samples {
            let pose = Pose.unprojected(project:p,time:clock.seconds(sample.frame))
            XCTAssertEqual(sample.position,pose.layerTransform[child.id]?.apply(child.pivot))
        }
        XCTAssertEqual(p,original)
        XCTAssertThrowsError(try CurveStudio.motion(.layerPivot(child.id),first:0,last:12,step:1,in:p))
        XCTAssertThrowsError(try CurveStudio.motion(.layerPivot(child.id),first:0,last:100,step:10,in:p))
        let gap = CurveStudio.summarizeMotion([
            .init(frame:0,position:.zero),.init(frame:1,position:Vec2(1,0)),
            .init(frame:2,position:nil),.init(frame:3,position:Vec2(100,0)),
            .init(frame:4,position:Vec2(101,0))],clock:clock,scope:"fixture")
        XCTAssertEqual(gap.intervals,2)
        XCTAssertEqual(gap.distance,2)
        XCTAssertNil(gap.peakAcceleration)
    }

    func testAgentReadsNativeMotionWithoutEditing() throws {
        var p = Project(name:"Agent 轨迹")
        p.fps = 24; p.duration = 2
        var bone = Bone(name:"手",head:Vec2(48,40),length:40)
        bone.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:1,value:96,easing:.linear)]
        p.bones = [bone]
        var agent = AnimationAgent.Stage(project:p,goal:"检查手骨运动",at:0)
        let args:[String:Any] = ["target":"手","kind":"boneTail","shape":-1,"point":-1,
                                "first":0,"last":12,"step":3]
        let result = agent.read(try StudioToolCall(id:"motion",name:"inspect_motion_path",arguments:args))
        XCTAssertEqual(result["ok"] as? Bool,true)
        XCTAssertEqual(result["scope"] as? String,"stage_bone_endpoint")
        XCTAssertEqual(result["pixel_verified"] as? Bool,false)
        XCTAssertEqual(result["valid_intervals"] as? Int,4)
        XCTAssertEqual(try XCTUnwrap(result["peak_speed_px_s"] as? Double),96,accuracy:1e-7)
        XCTAssertEqual((result["samples_frame_xy"] as? [[Double]])?.count,5)
        var wrong = args; wrong["step"] = 1
        let rejected = agent.read(try StudioToolCall(id:"oversize",name:"inspect_motion_path",arguments:wrong))
        XCTAssertEqual(rejected["ok"] as? Bool,false)
        wrong = args; wrong["point"] = 0
        let invalid = agent.read(try StudioToolCall(id:"address",name:"inspect_motion_path",arguments:wrong))
        XCTAssertEqual(invalid["ok"] as? Bool,false)
        XCTAssertEqual(agent.draft,p)
        XCTAssertTrue(agent.plan.actions.isEmpty)
    }

    func testDeclaredContactChecksEveryFrameWithoutEditing() throws {
        var p = Project(name:"锁地")
        p.fps = 24; p.duration = 6
        var bone = Bone(name:"脚",head:Vec2(48,40),length:40)
        bone.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:1,value:24,easing:.linear)]
        p.bones = [bone]
        let original = p
        let report = try CurveStudio.contact(.boneTail(bone.id),first:0,last:24,tolerance:2,in:p)
        XCTAssertEqual(report.status,"outside_tolerance")
        XCTAssertEqual(report.firstViolation,3)
        XCTAssertEqual(report.violationCount,22)
        XCTAssertEqual(report.maxDrift,24,accuracy:1e-7)
        XCTAssertEqual(report.maxHorizontal,24,accuracy:1e-7)
        XCTAssertEqual(report.maxVertical,0,accuracy:1e-7)
        XCTAssertEqual(report.maxDriftFrame,24)
        let stable = try CurveStudio.contact(.boneTail(bone.id),first:24,last:144,tolerance:0.01,in:p)
        XCTAssertEqual(stable.status,"within_tolerance")
        let incomplete = try CurveStudio.summarizeContact([.init(frame:0,position:.zero),
            .init(frame:1,position:nil),.init(frame:2,position:Vec2(1,0))],tolerance:2)
        XCTAssertEqual(incomplete.status,"incomplete")
        XCTAssertEqual(incomplete.firstMissing,1)
        XCTAssertThrowsError(try CurveStudio.contact(.boneTail(bone.id),first:0,last:121,tolerance:2,in:p))
        XCTAssertThrowsError(try CurveStudio.contact(.boneTail(bone.id),first:0,last:24,tolerance:.nan,in:p))
        var agent = AnimationAgent.Stage(project:p,goal:"检查脚骨0到24帧锁地，容差2像素",at:0)
        let args:[String:Any] = ["target":"脚","kind":"boneTail","first":0,"last":24,"tolerance_px":2]
        let result = agent.read(try StudioToolCall(id:"contact",name:"inspect_planted_contact",arguments:args))
        XCTAssertEqual(result["ok"] as? Bool,true)
        XCTAssertEqual(result["status"] as? String,"outside_tolerance")
        XCTAssertEqual(result["first_violation_frame"] as? Int,3)
        XCTAssertEqual(result["pixel_verified"] as? Bool,false)
        XCTAssertEqual(agent.draft,original)
        XCTAssertTrue(agent.plan.actions.isEmpty)
        XCTAssertEqual(p,original)
    }

    func testPlantRepairSingleHandleAndOutsideFrames() throws {
        var p = Project(name:"锁地修正")
        p.fps = 24; p.duration = 2
        let root = Bone(name:"腿",head:Vec2(100,100),length:60)
        let tip = Bone(name:"脚",parentID:root.id,head:Vec2(60,0),length:60)
        var handle = Bone(name:"手柄",head:Vec2(180,120),isIKTarget:true)
        handle.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:-20,easing:.linear)]
        p.bones = [root,tip,handle]
        try IK.configureChain(tipID:tip.id,count:2,targetID:handle.id,in:&p)
        let original = p
        let before = try CurveStudio.contact(.boneTail(tip.id),first:12,last:24,tolerance:0.5,in:p)
        XCTAssertEqual(before.status,"outside_tolerance")
        let report = try CurveStudio.repairPlant(tipID:tip.id,first:12,last:24,tolerance:0.5,in:&p)
        XCTAssertEqual(report.after.status,"within_tolerance")
        XCTAssertEqual(p.bone(root.id),original.bone(root.id))
        XCTAssertEqual(p.bone(tip.id),original.bone(tip.id))
        for f in [0,11,25,48] {
            let t = p.frameClock.seconds(f)
            XCTAssertLessThan(Pose.unprojected(project:p,time:t).boneTail(tip).distance(to:Pose.unprojected(project:original,time:t).boneTail(tip)),1e-6)
        }
        let action = try XCTUnwrap(StudioPhrases.plan("IK锁地修正 脚 12到24帧 容差0.5")?.actions.first)
        XCTAssertEqual(action.preset,"ik_plant_repair")
        XCTAssertTrue(StudioDynamics.plant.requiresExactRequest(action))
        var replay = original
        _ = StudioDynamics.plant.apply(action,at:0,in:&replay)
        XCTAssertEqual(replay.bone(tip.id),p.bone(tip.id))
        let check = try CurveStudio.contact(.boneTail(tip.id),first:12,last:24,tolerance:0.5,in:replay)
        XCTAssertEqual(check.status,"within_tolerance")
        var invalid = original
        invalid.bones[2].anim.x.keys[0].easing = .easeIn
        let snapshot = invalid
        XCTAssertThrowsError(try CurveStudio.repairPlant(tipID:tip.id,first:12,last:24,tolerance:0.5,in:&invalid))
        XCTAssertEqual(invalid,snapshot)
    }

    func testPlantGroupPreservesOriginalAnchorsAndRollsBack() throws {
        var p = Project(name:"多末端锁地")
        p.fps = 24; p.duration = 2
        var tips:[UUID] = []
        for i in 0..<3 {
            let x = Double(i)*200+100
            let root = Bone(name:"Root"+String(i),head:Vec2(x,100),length:60)
            let tip = Bone(name:"Tip"+String(i),parentID:root.id,head:Vec2(60,0),length:60)
            var handle = Bone(name:"Handle"+String(i),head:Vec2(x+80,120),isIKTarget:true)
            handle.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:i == 2 ? 0 : -20,easing:.linear)]
            p.bones += [root,tip,handle]
            try IK.configureChain(tipID:tip.id,count:2,targetID:handle.id,in:&p)
            tips.append(tip.id)
        }
        let original = p
        let before = try CurveStudio.plantGroup(tips,first:12,last:24,tolerance:0.5,in:p)
        XCTAssertEqual(before.status,"outside_tolerance")
        let action = try XCTUnwrap(StudioPhrases.plan("IK锁地修正 Tip0 其他 Tip1,Tip2 12到24帧 容差0.5")?.actions.first)
        XCTAssertEqual(action.shape,"plantGroup")
        XCTAssertTrue(StudioDynamics.plant.valid(action))
        _ = try CurveStudio.repairPlantGroup(tips,first:12,last:24,tolerance:0.5,in:&p)
        XCTAssertEqual(try CurveStudio.plantGroup(tips,first:12,last:24,tolerance:0.5,in:p).status,"within_tolerance")
        for f in 12...24 {
            let pose = Pose.unprojected(project:p,time:p.frameClock.seconds(f))
            for i in tips.indices {
                XCTAssertLessThanOrEqual(pose.boneTail(try XCTUnwrap(p.bone(tips[i]))).distance(to:before.reports[i].anchor),0.5)
            }
        }
        XCTAssertEqual(p.bones[8],original.bones[8],"passing limb stays untouched")
        var invalid = original
        invalid.bones[5].anim.x.keys[0].easing = .easeIn
        let snapshot = invalid
        XCTAssertThrowsError(try CurveStudio.repairPlantGroup(tips,first:12,last:24,tolerance:0.5,in:&invalid))
        XCTAssertEqual(invalid,snapshot,"failure in second limb rolls back first")
        var stage = AnimationAgent.Stage(project:original,goal:"只读检查：联合锁地",at:0)
        let query = try StudioToolCall(id:"plant-group",name:"inspect_plant_group",
            arguments:["targets":"Tip0,Tip1,Tip2","first":12,"last":24,"tolerance_px":0.5])
        XCTAssertEqual(stage.read(query)["status"] as? String,"outside_tolerance")
        XCTAssertEqual(stage.draft,original)
        var agent = AnimationAgent.Stage(project:original,goal:"IK锁地修正 Tip0 其他 Tip1,Tip2 12到24帧 容差0.5",at:0)
        XCTAssertEqual(agent.read(query)["status"] as? String,"outside_tolerance")
        let contract = agent.read(try StudioToolCall(id:"plant-discover",name:"describe_tool",
            arguments:["id":"ik_plant_repair","page":1]))
        if let pages = contract["pages"] as? Int,pages > 1 {
            for page in 2...pages {
                _ = agent.read(try StudioToolCall(id:"plant-discover",name:"describe_tool",
                    arguments:["id":"ik_plant_repair","page":page]))
            }
        }
        let raw = #"{"preset":"ik_plant_repair","shape":"plantGroup","target":"Tip0","text":"Tip1,Tip2","from":12,"to":24,"value":0.5}"#
        let request = try XCTUnwrap(agent.prepare(try StudioToolCall(id:"plant-write",name:"apply_edit",arguments:["action_json":raw])))
        let receipt = agent.receive(PreparedPlan(request,project:agent.draft,at:0),requested:request)
        XCTAssertEqual(receipt["ok"] as? Bool,true)
        XCTAssertNotNil(receipt["verify_with_inspect_plant_group"])
        let finish = try StudioToolCall(id:"plant-finish",name:"finish_task",arguments:["outcome":"complete","note":"verified"])
        XCTAssertEqual(agent.read(finish)["ok"] as? Bool,false)
        let subset = try StudioToolCall(id:"plant-subset",name:"inspect_plant_group",
            arguments:["targets":"Tip0,Tip1","first":12,"last":24,"tolerance_px":0.5])
        XCTAssertEqual(agent.read(subset)["status"] as? String,"within_tolerance")
        XCTAssertEqual(agent.read(finish)["ok"] as? Bool,false,"subset cannot verify full group")
        XCTAssertEqual(agent.read(query)["status"] as? String,"within_tolerance")
        XCTAssertEqual(agent.read(finish)["completed"] as? Bool,true)
        XCTAssertNotNil(agent.sealed())
    }

    func testMovingContactDoesNotSubtractInitialError() throws {
        var p = Project(name:"移动握持")
        p.fps = 24; p.duration = 2
        var hand = Bone(name:"手",head:Vec2(20,40),length:30)
        hand.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:1,value:48,easing:.linear)]
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF8833",commands:Shapes.circle(center:Vec2(50,40),r:7))])
        var prop = Layer(name:"道具",kind:.vector,art:art,pivot:Vec2(50,40),bounds:art.bounds)
        prop.anim.x = hand.anim.x
        p.bones = [hand]; p.layers = [prop]
        let original = p
        let report = try CurveStudio.relativeContact(.boneTail(hand.id),reference:.layerPivot(prop.id),
                                                      first:0,last:24,tolerance:0.01,in:p)
        XCTAssertEqual(report.contact.status,"within_tolerance")
        XCTAssertEqual(report.contact.maxDrift,0,accuracy:1e-7)
        var offset = p
        offset.layers[0].anim.y.defaultValue = 5
        // Use keys: the renderer's unkeyed XY fallback is setup zero.
        offset.layers[0].anim.y.keys = [.init(time:0,value:5)]
        let displaced = try CurveStudio.relativeContact(.boneTail(hand.id),reference:.layerPivot(prop.id),
                                                         first:0,last:24,tolerance:2,in:offset)
        XCTAssertEqual(displaced.firstSeparation,5,accuracy:1e-7)
        XCTAssertEqual(displaced.contact.firstViolation,0)
        XCTAssertEqual(displaced.contact.violationCount,25)
        let distant = try CurveStudio.summarizeContact([.init(frame:0,position:Vec2(2e8,0)),
            .init(frame:1,position:Vec2(2e8,0))],tolerance:2,referenceAnchor:.zero)
        XCTAssertEqual(distant.violationCount,2)
        XCTAssertEqual(distant.missingCount,0)
        XCTAssertEqual(distant.maxDrift,2e8)
        var drawing = p
        drawing.layers[0].art = VectorArt(shapes:[VectorShape(fillHex:"#FF8833",
            commands:[.move(Vec2(50,40)),.line(Vec2(60,40))])])
        let grip = try CurveStudio.relativeContact(.boneTail(hand.id),reference:.vectorPoint(prop.id,shape:0,point:0),
                                                    first:0,last:24,tolerance:0.01,in:drawing)
        XCTAssertEqual(grip.contact.status,"within_tolerance")
        XCTAssertEqual(grip.referenceScope,"stage_deformed_vector_control_point")
        var agent = AnimationAgent.Stage(project:offset,goal:"检查手与道具移动接触",at:0)
        let args:[String:Any] = ["target":"手","kind":"boneTail","reference":"道具","reference_kind":"layerPivot",
            "shape":-1,"point":-1,"first":0,"last":24,"tolerance_px":2]
        let result = agent.read(try StudioToolCall(id:"moving",name:"inspect_moving_contact",arguments:args))
        XCTAssertEqual(result["ok"] as? Bool,true)
        XCTAssertEqual(result["first_violation_frame"] as? Int,0)
        XCTAssertEqual(result["pixel_verified"] as? Bool,false)
        XCTAssertEqual(agent.draft,offset)
        XCTAssertEqual(p,original)
        XCTAssertThrowsError(try CurveStudio.relativeContact(.boneTail(hand.id),reference:.layerPivot(prop.id),
                                                              first:0,last:121,tolerance:2,in:p))
    }

    func testMovingGripRepairPreservesPropAndGuards() async throws {
        var p = Project(name:"握持修正")
        p.fps = 24; p.duration = 2
        let root = Bone(name:"臂",head:Vec2(100,100),length:60)
        let tip = Bone(name:"手",parentID:root.id,head:Vec2(60,0),length:60)
        let handle = Bone(name:"手柄",head:Vec2(180,120),isIKTarget:true)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF8833",commands:Shapes.circle(center:Vec2(180,120),r:7))])
        var prop = Layer(name:"道具",kind:.vector,art:art,pivot:Vec2(180,120),bounds:art.bounds)
        prop.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:-24,easing:.linear)]
        p.bones = [root,tip,handle]; p.layers = [prop]
        try IK.configureChain(tipID:tip.id,count:2,targetID:handle.id,in:&p)
        let original = p
        let report = try CurveStudio.repairPlant(tipID:tip.id,referenceID:prop.id,first:12,last:24,tolerance:0.5,in:&p)
        XCTAssertEqual(report.before.status,"outside_tolerance")
        XCTAssertEqual(report.after.status,"within_tolerance")
        XCTAssertEqual(p.layers,original.layers)
        XCTAssertEqual(p.bone(tip.id),original.bone(tip.id))
        for f in [0,11,25,48] {
            let t = p.frameClock.seconds(f)
            XCTAssertLessThan(Pose.unprojected(project:p,time:t).boneTail(tip).distance(to:Pose.unprojected(project:original,time:t).boneTail(tip)),1e-6)
        }
        let prompt = "IK握持修正 手 跟随 道具 12到24帧 容差0.5"
        let action = try XCTUnwrap(StudioPhrases.plan(prompt)?.actions.first)
        XCTAssertEqual(action.preset,"ik_plant_repair")
        XCTAssertEqual(action.switchTo,"道具")
        var replay = original
        _ = StudioDynamics.plant.apply(action,at:0,in:&replay)
        XCTAssertEqual(try CurveStudio.relativeContact(.boneTail(tip.id),reference:.layerPivot(prop.id),
            first:12,last:24,tolerance:0.5,in:replay).contact.status,"within_tolerance")
        var dependent = original
        dependent.layers[0].boundBoneIDs = [tip.id]
        let snapshot = dependent
        XCTAssertThrowsError(try CurveStudio.repairPlant(tipID:tip.id,referenceID:prop.id,first:12,last:24,tolerance:0.5,in:&dependent))
        XCTAssertEqual(dependent,snapshot)

        // The provider cannot swap the moving reference for a static anchor
        // or seal its draft using an unrelated successful project read.
        var stage = AnimationAgent.Stage(project:original,goal:prompt,at:0)
        let id = action.preset
        let desc = stage.read(try StudioToolCall(id:"d1",name:"describe_tool",arguments:["id":id,"page":1]))
        let pages = try XCTUnwrap(desc["pages"] as? Int)
        if pages > 1 {
            for page in 2...pages {
                _ = stage.read(try StudioToolCall(id:"d"+String(page),name:"describe_tool",arguments:["id":id,"page":page]))
            }
        }
        let exact:[String:Any] = ["preset":id,"target":"手","switchTo":"道具","from":12,"to":24,"value":0.5]
        let data = try JSONSerialization.data(withJSONObject:exact)
        let edit = try StudioToolCall(id:"apply",name:"apply_edit",arguments:["action_json":String(decoding:data,as:UTF8.self)])
        _ = stage.read(try StudioToolCall(id:"scene",name:"inspect_project",arguments:["kind":"scene","page":1]))
        XCTAssertNil(stage.prepare(edit))
        let query:[String:Any] = ["target":"手","kind":"boneTail","reference":"道具","reference_kind":"layerPivot",
            "shape":-1,"point":-1,"first":12,"last":24,"tolerance_px":0.5]
        let inspection = stage.read(try StudioToolCall(id:"before",name:"inspect_moving_contact",arguments:query))
        XCTAssertEqual(inspection["status"] as? String,"outside_tolerance")
        let request = try XCTUnwrap(stage.prepare(edit))
        let native = await PreparedPlan.prepareForEditor(request,project:stage.draft,at:0)
        let receipt = stage.receive(native,requested:request)
        XCTAssertEqual(receipt["ok"] as? Bool,true)
        XCTAssertNotNil(receipt["verify_with_inspect_moving_contact"])
        _ = stage.read(try StudioToolCall(id:"unrelated",name:"inspect_project",arguments:["kind":"scene","page":1]))
        let finish = try StudioToolCall(id:"finish",name:"finish_task",arguments:["outcome":"complete","note":"已复检"])
        XCTAssertEqual(stage.read(finish)["ok"] as? Bool,false)
        let verified = stage.read(try StudioToolCall(id:"after",name:"inspect_moving_contact",arguments:query))
        XCTAssertEqual(verified["status"] as? String,"within_tolerance")
        XCTAssertEqual(stage.read(finish)["ok"] as? Bool,true)
        XCTAssertNotNil(stage.sealed())
    }

    func testMutualContactMidpointShiftLimitAndAgentReceipt() throws {
        var p = Project(name:"双向骨端接触")
        p.fps = 24; p.duration = 2
        let a = Bone(name:"RootA",head:Vec2(80,100),length:60)
        let b = Bone(name:"RootB",head:Vec2(240,100),length:60,restAngle:180)
        let l = Bone(name:"HandA",parentID:a.id,head:Vec2(60,0),length:60)
        let r = Bone(name:"HandB",parentID:b.id,head:Vec2(60,0),length:60)
        var lh = Bone(name:"HandleA",head:Vec2(135,125),isIKTarget:true)
        let rh = Bone(name:"HandleB",head:Vec2(185,125),isIKTarget:true)
        lh.anim.y.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:12,easing:.linear)]
        p.bones = [a,l,b,r,lh,rh]
        try IK.configureChain(tipID:l.id,count:2,targetID:lh.id,in:&p)
        try IK.configureChain(tipID:r.id,count:2,targetID:rh.id,in:&p)
        let original = p
        XCTAssertThrowsError(try CurveStudio.repairMutualContact(l.id,r.id,first:12,last:24,tolerance:0.5,maxShift:1,in:&p))
        XCTAssertEqual(p,original)
        _ = try CurveStudio.repairMutualContact(l.id,r.id,first:12,last:24,tolerance:0.5,maxShift:40,in:&p)
        XCTAssertEqual(try CurveStudio.boneContact(tipID:l.id,reference:r.id,first:12,last:24,tolerance:0.5,in:p).status,"within_tolerance")
        for f in 12...24 {
            let time = p.frameClock.seconds(f),old = Pose.unprojected(project:original,time:p.frameClock.seconds(f))
            let new = Pose.unprojected(project:p,time:time),mid = (old.boneTail(l)+old.boneTail(r))*0.5
            XCTAssertLessThanOrEqual(new.boneTail(l).distance(to:mid),0.25)
            XCTAssertLessThanOrEqual(new.boneTail(r).distance(to:mid),0.25)
        }
        var invalid = original
        invalid.bones[5].anim.x.keys = [.init(time:0,value:0,easing:.easeIn),.init(time:2,value:0)]
        let snapshot = invalid
        XCTAssertThrowsError(try CurveStudio.repairMutualContact(l.id,r.id,first:12,last:24,tolerance:0.5,maxShift:40,in:&invalid))
        XCTAssertEqual(invalid,snapshot)
        let goal = "IK握持修正 HandA 双向 HandB 12到24帧 容差0.5 限移40"
        let action = try XCTUnwrap(StudioPhrases.plan(goal)?.actions.first)
        XCTAssertEqual(action.shape,"mutualContact"); XCTAssertEqual(action.x,40)
        var agent = AnimationAgent.Stage(project:original,goal:goal,at:0)
        let args:[String:Any] = ["target":"HandA","reference":"HandB","first":12,"last":24,"tolerance_px":0.5]
        let query = try StudioToolCall(id:"mutual",name:"inspect_bone_contact",arguments:args)
        XCTAssertEqual(agent.read(query)["status"] as? String,"outside_tolerance")
        let contract = agent.read(try StudioToolCall(id:"mutual-discover",name:"describe_tool",arguments:["id":"ik_plant_repair","page":1]))
        if let pages = contract["pages"] as? Int,pages > 1 {
            for page in 2...pages {
                _ = agent.read(try StudioToolCall(id:"mutual-discover",name:"describe_tool",arguments:["id":"ik_plant_repair","page":page]))
            }
        }
        let raw = #"{"preset":"ik_plant_repair","shape":"mutualContact","target":"HandA","switchTo":"HandB","from":12,"to":24,"value":0.5,"x":40}"#
        let request = try XCTUnwrap(agent.prepare(try StudioToolCall(id:"mutual-write",name:"apply_edit",arguments:["action_json":raw])))
        let receipt = agent.receive(PreparedPlan(request,project:agent.draft,at:0),requested:request)
        XCTAssertEqual(receipt["ok"] as? Bool,true)
        XCTAssertNotNil(receipt["verify_with_inspect_bone_contact"])
        let finish = try StudioToolCall(id:"mutual-finish",name:"finish_task",arguments:["outcome":"complete","note":"verified"])
        XCTAssertEqual(agent.read(finish)["ok"] as? Bool,false)
        XCTAssertEqual(agent.read(query)["status"] as? String,"within_tolerance")
        XCTAssertEqual(agent.read(finish)["completed"] as? Bool,true)
        XCTAssertNotNil(agent.sealed())
    }

    func testDirectionalBoneContactRepairPreservesReferenceAndRollsBack() throws {
        var p = Project(name:"角色间骨端接触")
        p.fps = 24; p.duration = 2
        let root = Bone(name:"ActorA",head:Vec2(80,100),length:60)
        let tip = Bone(name:"HandA",parentID:root.id,head:Vec2(60,0),length:60)
        let handle = Bone(name:"HandleA",head:Vec2(135,145),isIKTarget:true)
        var source = Bone(name:"HandB",head:Vec2(135,120),length:20)
        source.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:10,easing:.linear)]
        p.bones = [root,tip,handle,source]
        try IK.configureChain(tipID:tip.id,count:2,targetID:handle.id,in:&p)
        let original = p
        let before = try CurveStudio.boneContact(tipID:tip.id,reference:source.id,first:12,last:24,tolerance:0.5,in:p)
        XCTAssertEqual(before.status,"outside_tolerance")
        _ = try CurveStudio.repairPlant(tipID:tip.id,referenceBoneID:source.id,first:12,last:24,tolerance:0.5,in:&p)
        XCTAssertEqual(try CurveStudio.boneContact(tipID:tip.id,reference:source.id,first:12,last:24,tolerance:0.5,in:p).status,"within_tolerance")
        XCTAssertEqual(p.bone(source.id),original.bone(source.id))
        for f in 11...25 {
            let time = p.frameClock.seconds(f)
            let old = Pose.unprojected(project:original,time:time),new = Pose.unprojected(project:p,time:time)
            XCTAssertLessThanOrEqual(old.boneTail(source).distance(to:new.boneTail(source)),1e-6)
            if f == 11 || f == 25 {
                XCTAssertLessThanOrEqual(old.boneTail(tip).distance(to:new.boneTail(tip)),1e-6)
            } else { XCTAssertLessThanOrEqual(new.boneTail(tip).distance(to:old.boneTail(source)),0.5) }
        }
        var invalid = original
        XCTAssertThrowsError(try CurveStudio.repairPlant(tipID:tip.id,referenceBoneID:root.id,first:12,last:24,tolerance:0.5,in:&invalid))
        XCTAssertEqual(invalid,original)
        invalid.bones[3].head.x += 900
        let snapshot = invalid
        XCTAssertThrowsError(try CurveStudio.repairPlant(tipID:tip.id,referenceBoneID:source.id,first:12,last:24,tolerance:0.5,in:&invalid))
        XCTAssertEqual(invalid,snapshot)
        let goal = "IK握持修正 HandA 跟随骨端 HandB 12到24帧 容差0.5"
        let action = try XCTUnwrap(StudioPhrases.plan(goal)?.actions.first)
        XCTAssertEqual(action.shape,"boneContact")
        var agent = AnimationAgent.Stage(project:original,goal:goal,at:0)
        let args:[String:Any] = ["target":"HandA","reference":"HandB","first":12,"last":24,"tolerance_px":0.5]
        let query = try StudioToolCall(id:"bone-contact",name:"inspect_bone_contact",arguments:args)
        XCTAssertEqual(agent.read(query)["status"] as? String,"outside_tolerance")
        let contract = agent.read(try StudioToolCall(id:"bc-discover",name:"describe_tool",arguments:["id":"ik_plant_repair","page":1]))
        if let pages = contract["pages"] as? Int,pages > 1 {
            for page in 2...pages {
                _ = agent.read(try StudioToolCall(id:"bc-discover",name:"describe_tool",arguments:["id":"ik_plant_repair","page":page]))
            }
        }
        let raw = #"{"preset":"ik_plant_repair","shape":"boneContact","target":"HandA","switchTo":"HandB","from":12,"to":24,"value":0.5}"#
        let request = try XCTUnwrap(agent.prepare(try StudioToolCall(id:"bc-write",name:"apply_edit",arguments:["action_json":raw])))
        let receipt = agent.receive(PreparedPlan(request,project:agent.draft,at:0),requested:request)
        XCTAssertEqual(receipt["ok"] as? Bool,true)
        XCTAssertNotNil(receipt["verify_with_inspect_bone_contact"])
        let finish = try StudioToolCall(id:"bc-finish",name:"finish_task",arguments:["outcome":"complete","note":"verified"])
        XCTAssertEqual(agent.read(finish)["ok"] as? Bool,false)
        var wrong = args; wrong["reference"] = "ActorA"
        _ = agent.read(try StudioToolCall(id:"bc-wrong",name:"inspect_bone_contact",arguments:wrong))
        XCTAssertEqual(agent.read(finish)["ok"] as? Bool,false)
        XCTAssertEqual(agent.read(query)["status"] as? String,"within_tolerance")
        XCTAssertEqual(agent.read(finish)["completed"] as? Bool,true)
        XCTAssertNotNil(agent.sealed())
    }

    func testMovingGripGroupThreeChainsAndExactReceipt() throws {
        var p = Project(name:"三手移动握持")
        p.fps = 24; p.duration = 2
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF8833",commands:Shapes.circle(center:Vec2(160,120),r:20))])
        var prop = Layer(name:"GripProp",kind:.vector,art:art,pivot:Vec2(160,120),bounds:art.bounds)
        prop.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:8,easing:.linear)]
        p.layers = [prop]
        var tips:[UUID] = []
        let offsets = [Vec2(-20,0),Vec2(20,0),Vec2(0,10)]
        for i in 0..<3 {
            let root = Bone(name:"GripRoot"+String(i),head:Vec2(80+Double(i)*10,100),length:60)
            let tip = Bone(name:"GripTip"+String(i),parentID:root.id,head:Vec2(60,0),length:60)
            let handle = Bone(name:"GripHandle"+String(i),head:Vec2(145+Double(i)*8,145),isIKTarget:true)
            p.bones += [root,tip,handle]
            try IK.configureChain(tipID:tip.id,count:2,targetID:handle.id,in:&p)
            tips.append(tip.id)
        }
        let original = p
        XCTAssertEqual(try CurveStudio.plantGroup(tips,reference:prop.id,offsets:offsets,first:12,last:24,tolerance:0.5,in:p).status,"outside_tolerance")
        _ = try CurveStudio.repairPlantGroup(tips,reference:prop.id,offsets:offsets,first:12,last:24,tolerance:0.5,in:&p)
        XCTAssertEqual(try CurveStudio.plantGroup(tips,reference:prop.id,offsets:offsets,first:12,last:24,tolerance:0.5,in:p).status,"within_tolerance")
        XCTAssertEqual(p.layers,original.layers)
        for i in tips.indices { XCTAssertEqual(p.bone(tips[i]),original.bone(tips[i])) }
        var invalid = original
        XCTAssertThrowsError(try CurveStudio.repairPlantGroup(tips,reference:prop.id,offsets:[offsets[0],offsets[1],Vec2(900,0)],
            first:12,last:24,tolerance:0.5,in:&invalid))
        XCTAssertEqual(invalid,original)
        XCTAssertNil(StudioDynamics.gripOffsets("-20,0 -20,0 0,10",count:3))
        let goal = "IK握持修正 GripTip0 其他 GripTip1,GripTip2 跟随 GripProp 接触 -20,0 20,0 0,10 12到24帧 容差0.5"
        let action = try XCTUnwrap(StudioPhrases.plan(goal)?.actions.first)
        XCTAssertEqual(action.shape,"gripGroup")
        XCTAssertEqual(action.hint,"-20,0 20,0 0,10")
        var agent = AnimationAgent.Stage(project:original,goal:goal,at:0)
        let args:[String:Any] = ["targets":"GripTip0,GripTip1,GripTip2","reference":"GripProp","offsets":action.hint,
            "first":12,"last":24,"tolerance_px":0.5]
        let query = try StudioToolCall(id:"grip",name:"inspect_grip_group",arguments:args)
        XCTAssertEqual(agent.read(query)["status"] as? String,"outside_tolerance")
        let contract = agent.read(try StudioToolCall(id:"grip-discover",name:"describe_tool",arguments:["id":"ik_plant_repair","page":1]))
        if let pages = contract["pages"] as? Int,pages > 1 {
            for page in 2...pages {
                _ = agent.read(try StudioToolCall(id:"grip-discover",name:"describe_tool",arguments:["id":"ik_plant_repair","page":page]))
            }
        }
        let raw = #"{"preset":"ik_plant_repair","shape":"gripGroup","target":"GripTip0","text":"GripTip1,GripTip2","switchTo":"GripProp","hint":"-20,0 20,0 0,10","from":12,"to":24,"value":0.5}"#
        let request = try XCTUnwrap(agent.prepare(try StudioToolCall(id:"grip-write",name:"apply_edit",arguments:["action_json":raw])))
        XCTAssertEqual(agent.receive(PreparedPlan(request,project:agent.draft,at:0),requested:request)["ok"] as? Bool,true)
        let finish = try StudioToolCall(id:"grip-finish",name:"finish_task",arguments:["outcome":"complete","note":"verified"])
        var wrong = args; wrong["offsets"] = "20,0 -20,0 0,10"
        _ = agent.read(try StudioToolCall(id:"grip-wrong",name:"inspect_grip_group",arguments:wrong))
        XCTAssertEqual(agent.read(finish)["ok"] as? Bool,false)
        XCTAssertEqual(agent.read(query)["status"] as? String,"within_tolerance")
        XCTAssertEqual(agent.read(finish)["completed"] as? Bool,true)
        XCTAssertNotNil(agent.sealed())
    }

    func testDualGripAtomicAndDistinctOffsets() throws {
        var p = Project(name:"双手")
        p.fps = 24; p.duration = 2
        let a = Bone(name:"左臂",head:Vec2(80,100),length:60)
        let b = Bone(name:"右臂",head:Vec2(240,100),length:60,restAngle:180)
        let l = Bone(name:"左手",parentID:a.id,head:Vec2(60,0),length:60)
        let r = Bone(name:"右手",parentID:b.id,head:Vec2(60,0),length:60)
        let lh = Bone(name:"左柄",head:Vec2(145,125),isIKTarget:true)
        let rh = Bone(name:"右柄",head:Vec2(175,125),isIKTarget:true)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF8833",commands:Shapes.circle(center:Vec2(160,120),r:20))])
        var prop = Layer(name:"道具",kind:.vector,art:art,pivot:Vec2(160,120),bounds:art.bounds)
        prop.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:8,easing:.linear)]
        p.bones = [a,l,b,r,lh,rh]; p.layers = [prop]
        try IK.configureChain(tipID:l.id,count:2,targetID:lh.id,in:&p)
        try IK.configureChain(tipID:r.id,count:2,targetID:rh.id,in:&p)
        let original = p
        let left = Vec2(-20,0),right = Vec2(20,0)
        let before = try CurveStudio.dualGrip(l.id,r.id,reference:prop.id,firstOffset:left,secondOffset:right,
            first:12,last:24,tolerance:0.5,in:p)
        XCTAssertEqual(before.status,"outside_tolerance")
        _ = try CurveStudio.repairDualGrip(l.id,r.id,reference:prop.id,firstOffset:left,secondOffset:right,
            first:12,last:24,tolerance:0.5,in:&p)
        let after = try CurveStudio.dualGrip(l.id,r.id,reference:prop.id,firstOffset:left,secondOffset:right,
            first:12,last:24,tolerance:0.5,in:p)
        XCTAssertEqual(after.status,"within_tolerance")
        XCTAssertEqual(p.layers,original.layers)
        XCTAssertEqual(p.bone(l.id),original.bone(l.id))
        XCTAssertEqual(p.bone(r.id),original.bone(r.id))
        var unreachable = original
        let snapshot = unreachable
        XCTAssertThrowsError(try CurveStudio.repairDualGrip(l.id,r.id,reference:prop.id,firstOffset:left,secondOffset:Vec2(900,0),
            first:12,last:24,tolerance:0.5,in:&unreachable))
        XCTAssertEqual(unreachable,snapshot)
        let action = try XCTUnwrap(StudioPhrases.plan("IK双手握持 左手 右手 跟随 道具 接触 -20,0 20,0 12到24帧 容差0.5")?.actions.first)
        XCTAssertEqual(action.shape,"dualGrip")
        XCTAssertEqual(action.text,"右手")
        XCTAssertEqual(action.x,-20)
        XCTAssertEqual(action.moveX,20)
        var agent = AnimationAgent.Stage(project:original,goal:"检查双手接触",at:0)
        let query:[String:Any] = ["target":"左手","second":"右手","reference":"道具","x1":-20,"y1":0,"x2":20,"y2":0,
            "first":12,"last":24,"tolerance_px":0.5]
        let receipt = agent.read(try StudioToolCall(id:"dual",name:"inspect_dual_grip",arguments:query))
        XCTAssertEqual(receipt["status"] as? String,"outside_tolerance")
        XCTAssertEqual(agent.draft,original)
    }

    func testVerifiedPropHandoffKeepsWorldPose() throws {
        var p = Project(name:"交接")
        p.fps = 24; p.duration = 2
        let giver = Bone(name:"左手",head:Vec2(40,80),length:40)
        var receiver = Bone(name:"右手",head:Vec2(120,80),length:40,restAngle:180)
        receiver.anim.x.keys = [.init(time:1,value:0,easing:.linear),.init(time:2,value:30,easing:.linear)]
        let prop = Bone(name:"道具骨",parentID:giver.id,head:Vec2(40,0),length:15)
        p.bones = [giver,receiver,prop]
        let original = p
        let before = try CurveStudio.handoffWitness(prop:prop.id,giver:giver.id,receiver:receiver.id,frame:24,tolerance:0.01,in:p)
        XCTAssertTrue(before.contactReady)
        XCTAssertEqual(before.parent,giver.id)
        _ = try CurveStudio.handoff(prop:prop.id,giver:giver.id,receiver:receiver.id,frame:24,tolerance:0.01,in:&p)
        let after = try CurveStudio.handoffWitness(prop:prop.id,giver:giver.id,receiver:receiver.id,frame:24,tolerance:0.01,in:p)
        XCTAssertEqual(after.parent,receiver.id)
        for (a,b) in zip(before.matrix.array,after.matrix.array) { XCTAssertEqual(a,b,accuracy:1e-6) }
        XCTAssertEqual(p.bones[0],giver)
        XCTAssertEqual(p.bones[1],receiver)
        XCTAssertEqual(Pose.unprojected(project:p,time:2).boneHead(prop).x,110,accuracy:1e-6)
        let prompt = "道具骨交接 道具骨 从 左手 到 右手 第24帧 容差0.01"
        let action = try XCTUnwrap(StudioPhrases.plan(prompt)?.actions.first)
        XCTAssertEqual(action.preset,"prop_handoff")
        var replay = original
        _ = StudioDynamics.handoff.apply(action,at:0,in:&replay)
        XCTAssertEqual(replay,p)
        var separated = original
        separated.bones[1].head.y += 20
        let snapshot = separated
        XCTAssertThrowsError(try CurveStudio.handoff(prop:prop.id,giver:giver.id,receiver:receiver.id,frame:24,tolerance:0.01,in:&separated))
        XCTAssertEqual(separated,snapshot)
        var stage = AnimationAgent.Stage(project:original,goal:prompt,at:0)
        let query:[String:Any] = ["target":"道具骨","giver":"左手","receiver":"右手","frame":24,"tolerance_px":0.01]
        let receipt = stage.read(try StudioToolCall(id:"handoff",name:"inspect_prop_handoff",arguments:query))
        XCTAssertEqual(receipt["contact_ready"] as? Bool,true)
        XCTAssertEqual(receipt["active_parent_id"] as? String,giver.id.uuidString)
        XCTAssertEqual(stage.draft,original)
    }

    func testSupportScheduleAndMissingAnchor() throws {
        let schedule = CurveStudio.SupportSchedule(left:0...3,right:2...5)
        let samples = (0...5).map { frame in
            CurveStudio.SupportSample(frame:frame,center:Vec2(frame < 2 ? 20 : frame > 3 ? 80 : 50,30),
                left:Vec2(20,100),right:Vec2(80,100))
        }
        let stable = try CurveStudio.summarizeSupport(samples,schedule:schedule,floorY:100,tolerance:2,halfWidth:5)
        XCTAssertEqual(stable.status,"within_tolerance")
        XCTAssertEqual(stable.leftOnly,2); XCTAssertEqual(stable.rightOnly,2); XCTAssertEqual(stable.doubleSupport,2)
        var moved = samples
        moved[1] = .init(frame:1,center:Vec2(50,30),left:Vec2(23,96),right:Vec2(80,100))
        let bad = try CurveStudio.summarizeSupport(moved,schedule:schedule,floorY:100,tolerance:2,halfWidth:5)
        XCTAssertEqual(bad.status,"outside_tolerance")
        XCTAssertEqual(bad.firstOutside,1); XCTAssertEqual(bad.worstOutside,22,accuracy:1e-9)
        XCTAssertEqual(bad.firstSliding,1); XCTAssertEqual(bad.worstDrift,5,accuracy:1e-9)
        XCTAssertEqual(bad.firstOffFloor,1); XCTAssertEqual(bad.worstFloorError,4,accuracy:1e-9)
        moved = samples
        moved[0] = .init(frame:0,center:Vec2(20,30),left:nil,right:Vec2(80,100))
        let missing = try CurveStudio.summarizeSupport(moved,schedule:schedule,floorY:100,tolerance:2,halfWidth:5)
        XCTAssertEqual(missing.status,"incomplete"); XCTAssertEqual(missing.missing,4)
        XCTAssertThrowsError(try CurveStudio.summarizeSupport(samples,schedule:.init(left:0...1,right:3...5),
            floorY:100,tolerance:2,halfWidth:5))
    }

    func testNativeSupportBalanceAgentReadOnly() throws {
        var p = Project(name:"支撑参照")
        p.fps = 24; p.duration = 2
        var center = Bone(name:"髋",head:Vec2(20,30),length:10)
        center.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:1,value:60,easing:.linear)]
        let left = Bone(name:"左脚",head:Vec2(10,100),length:10)
        let right = Bone(name:"右脚",head:Vec2(70,100),length:10)
        p.bones = [center,left,right]
        let schedule = CurveStudio.SupportSchedule(left:0...18,right:6...24)
        let report = try CurveStudio.supportBalance(center:center.id,left:left.id,right:right.id,schedule:schedule,
            floorY:100,tolerance:2,halfWidth:15,in:p)
        XCTAssertEqual(report.status,"within_tolerance")
        XCTAssertEqual(report.doubleSupport,13)
        var stage = AnimationAgent.Stage(project:p,goal:"检查双脚支撑",at:0)
        let query:[String:Any] = ["center":"髋","left":"左脚","right":"右脚","left_first":0,"left_last":18,
            "right_first":6,"right_last":24,"floor_y":100,"foot_half_width_px":15,"tolerance_px":2]
        let result = stage.read(try StudioToolCall(id:"balance",name:"inspect_support_balance",arguments:query))
        XCTAssertEqual(result["ok"] as? Bool,true)
        XCTAssertEqual(result["physical_balance_verified"] as? Bool,false)
        XCTAssertEqual(result["status"] as? String,"within_tolerance")
        XCTAssertEqual(stage.draft,p)
        XCTAssertTrue(stage.plan.actions.isEmpty)
    }

    func testSupportRepairOnlyCenterXAndShiftLimit() throws {
        var p = Project(name:"支撑修正")
        p.fps = 24; p.duration = 2
        let center = Bone(name:"髋",head:Vec2(50,30),length:10)
        let left = Bone(name:"左脚骨",head:Vec2(10,100),length:10)
        let right = Bone(name:"右脚骨",head:Vec2(70,100),length:10)
        p.bones = [center,left,right]
        let original = p
        let schedule = CurveStudio.SupportSchedule(left:6...18,right:12...24)
        XCTAssertThrowsError(try CurveStudio.repairSupport(center:center.id,left:left.id,right:right.id,
            schedule:schedule,floorY:100,tolerance:2,halfWidth:5,maxShift:10,in:&p))
        XCTAssertEqual(p,original)
        _ = try CurveStudio.repairSupport(center:center.id,left:left.id,right:right.id,
            schedule:schedule,floorY:100,tolerance:2,halfWidth:5,maxShift:30,in:&p)
        XCTAssertEqual(try CurveStudio.supportBalance(center:center.id,left:left.id,right:right.id,
            schedule:schedule,floorY:100,tolerance:2,halfWidth:5,in:p).status,"within_tolerance")
        var expected = original
        expected.bones[0].anim.x = p.bones[0].anim.x
        XCTAssertEqual(p,expected)
        for frame in [0,5,25,48] {
            let time = p.frameClock.seconds(frame)
            XCTAssertEqual(Pose.unprojected(project:p,time:time).boneHead(center).x,50,accuracy:1e-6)
        }
        let prompt = "支撑参照修正 髋 左脚 左脚骨 6到18帧 右脚 右脚骨 12到24帧 地面100 半宽5 容差2 限移30"
        let action = try XCTUnwrap(StudioPhrases.plan(prompt)?.actions.first)
        XCTAssertEqual(action.preset,"support_repair")
        XCTAssertEqual(action.moveX,30)
        var replay = original
        _ = StudioDynamics.support.apply(action,at:0,in:&replay)
        XCTAssertEqual(try CurveStudio.supportBalance(center:center.id,left:left.id,right:right.id,
            schedule:schedule,floorY:100,tolerance:2,halfWidth:5,in:replay).status,"within_tolerance")
        var offFloor = original
        offFloor.bones[1].head.y = 95
        let snapshot = offFloor
        XCTAssertThrowsError(try CurveStudio.repairSupport(center:center.id,left:left.id,right:right.id,
            schedule:schedule,floorY:100,tolerance:2,halfWidth:5,maxShift:30,in:&offFloor))
        XCTAssertEqual(offFloor,snapshot)
    }

    func testCombinedSupportContactsPreserveSwingAndLimitShift() throws {
        var p = Project(name:"联合支撑修正")
        p.fps = 24; p.duration = 2
        let root = Bone(name:"Hip",head:Vec2(100,100),length:10)
        let a = Bone(name:"LegL",parentID:root.id,head:.zero,length:60,restAngle:90)
        let b = Bone(name:"LegR",parentID:root.id,head:.zero,length:60,restAngle:90)
        let l = Bone(name:"FootL",parentID:a.id,head:Vec2(60,0),length:60)
        let r = Bone(name:"FootR",parentID:b.id,head:Vec2(60,0),length:60)
        var lh = Bone(name:"HandleL",head:Vec2(80,180),isIKTarget:true)
        var rh = Bone(name:"HandleR",head:Vec2(145,180),isIKTarget:true)
        lh.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:12,easing:.linear)]
        rh.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:-12,easing:.linear)]
        p.bones = [root,a,b,l,r,lh,rh]
        try IK.configureChain(tipID:l.id,count:2,targetID:lh.id,in:&p)
        try IK.configureChain(tipID:r.id,count:2,targetID:rh.id,in:&p)
        let original = p,schedule = CurveStudio.SupportSchedule(left:6...18,right:12...24)
        let before = try CurveStudio.supportBalance(center:root.id,left:l.id,right:r.id,schedule:schedule,
                                                    floorY:180,tolerance:0.5,halfWidth:5,in:p)
        XCTAssertGreaterThan(before.sliding,0); XCTAssertGreaterThan(before.outside,0)
        XCTAssertThrowsError(try CurveStudio.repairSupportContacts(center:root.id,left:l.id,right:r.id,schedule:schedule,
            floorY:180,tolerance:0.5,halfWidth:5,maxShift:60,maxFootShift:1,in:&p))
        XCTAssertEqual(p,original)
        _ = try CurveStudio.repairSupportContacts(center:root.id,left:l.id,right:r.id,schedule:schedule,
            floorY:180,tolerance:0.5,halfWidth:5,maxShift:60,maxFootShift:20,in:&p)
        XCTAssertEqual(try CurveStudio.supportBalance(center:root.id,left:l.id,right:r.id,schedule:schedule,
            floorY:180,tolerance:0.5,halfWidth:5,in:p).status,"within_tolerance")
        try CurveStudio.verifySupportContacts(center:root.id,left:l.id,right:r.id,schedule:schedule,
            floorY:180,tolerance:0.5,halfWidth:5,maxShift:60,maxFootShift:20,before:original,after:p)
        var invalid = original
        invalid.bones[6].anim.x.keys[0].easing = .easeIn
        let snapshot = invalid
        XCTAssertThrowsError(try CurveStudio.repairSupportContacts(center:root.id,left:l.id,right:r.id,schedule:schedule,
            floorY:180,tolerance:0.5,halfWidth:5,maxShift:60,maxFootShift:20,in:&invalid))
        XCTAssertEqual(invalid,snapshot)
        let goal = "支撑参照修正 Hip 左脚 FootL 6到18帧 右脚 FootR 12到24帧 地面180 半宽5 容差0.5 限移60 脚限移20"
        let action = try XCTUnwrap(StudioPhrases.plan(goal)?.actions.first)
        XCTAssertEqual(action.shape,"contactSupport"); XCTAssertEqual(action.moveY,20)
        var agent = AnimationAgent.Stage(project:original,goal:goal,at:0)
        let args:[String:Any] = ["center":"Hip","left":"FootL","right":"FootR","left_first":6,"left_last":18,
            "right_first":12,"right_last":24,"floor_y":180,"foot_half_width_px":5,"tolerance_px":0.5]
        let query = try StudioToolCall(id:"support-combined",name:"inspect_support_balance",arguments:args)
        XCTAssertEqual(agent.read(query)["status"] as? String,"outside_tolerance")
        let contract = agent.read(try StudioToolCall(id:"support-discover",name:"describe_tool",arguments:["id":"support_repair","page":1]))
        if let pages = contract["pages"] as? Int,pages > 1 {
            for page in 2...pages {
                _ = agent.read(try StudioToolCall(id:"support-discover",name:"describe_tool",arguments:["id":"support_repair","page":page]))
            }
        }
        let raw = #"{"preset":"support_repair","shape":"contactSupport","target":"Hip","text":"FootL","switchTo":"FootR","from":6,"to":18,"x":12,"y":24,"floorY":180,"size":5,"value":0.5,"moveX":60,"moveY":20}"#
        let request = try XCTUnwrap(agent.prepare(try StudioToolCall(id:"support-write",name:"apply_edit",arguments:["action_json":raw])))
        let receipt = agent.receive(PreparedPlan(request,project:agent.draft,at:0),requested:request)
        XCTAssertEqual(receipt["ok"] as? Bool,true)
        XCTAssertNotNil(receipt["verify_with_inspect_support_balance"])
        let finish = try StudioToolCall(id:"support-finish",name:"finish_task",arguments:["outcome":"complete","note":"verified"])
        XCTAssertEqual(agent.read(finish)["ok"] as? Bool,false)
        XCTAssertEqual(agent.read(query)["status"] as? String,"within_tolerance")
        XCTAssertEqual(agent.read(finish)["completed"] as? Bool,true)
        XCTAssertNotNil(agent.sealed())
    }

    func testGaitCandidatesSplitAtMotionAndMissing() throws {
        let clock = try FrameClock(numerator:24,denominator:1)
        let positions:[Vec2?] = [Vec2(0,100),Vec2(0,100),Vec2(0,100),Vec2(6,100),Vec2(12,100),
            nil,Vec2(20,100),Vec2(20,100),Vec2(20,100),Vec2(20,94),Vec2(20,106)]
        let samples = positions.enumerated().map { CurveStudio.MotionSample(frame:10+$0.offset,position:$0.element) }
        let r = try CurveStudio.gaitFoot(samples,clock:clock,floorY:100,floorTolerance:1,maxSpeed:12,minRun:3,driftTolerance:2)
        XCTAssertEqual(r.candidates,[10...12,16...18])
        XCTAssertEqual(r.states.map(\.rawValue).joined(),"PPPMM?PPPAB")
        XCTAssertEqual(r.driftFrames,0)
        XCTAssertEqual(r.fastEdges,2)
        XCTAssertEqual(r.firstFastEdgeEnd,13)
        XCTAssertEqual(r.startMask(first:10),"10000010000")
        let jump = [0.0,0,0,50,50,50].enumerated().map {
            CurveStudio.MotionSample(frame:$0.offset,position:Vec2($0.element,100))
        }
        let split = try CurveStudio.gaitFoot(jump,clock:clock,floorY:100,floorTolerance:1,maxSpeed:12,minRun:3,driftTolerance:2)
        XCTAssertEqual(split.states.map(\.rawValue).joined(),"PPPPPP")
        XCTAssertEqual(split.candidates,[0...2,3...5])
        XCTAssertEqual(split.startMask(first:0),"100100")
        XCTAssertEqual(split.fastEdges,1)
        XCTAssertEqual(split.firstFastEdgeEnd,3)
        let creeping = (0...8).map { CurveStudio.MotionSample(frame:$0,position:Vec2(Double($0)*0.4,100)) }
        let d = try CurveStudio.gaitFoot(creeping,clock:clock,floorY:100,floorTolerance:1,maxSpeed:12,minRun:3,driftTolerance:2)
        XCTAssertEqual(d.candidates,[0...8])
        XCTAssertEqual(d.firstDrift,6)
        XCTAssertEqual(d.driftFrames,3)
        XCTAssertEqual(d.maxDrift,3.2,accuracy:1e-9)
        XCTAssertThrowsError(try CurveStudio.gaitFoot(samples,clock:clock,floorY:100,floorTolerance:1,
            maxSpeed:12,minRun:1,driftTolerance:2))
    }

    func testGaitDriftRepairFreezesCandidatesAndSwingFrames() throws {
        var p = Project(name:"步态候选漂移")
        p.fps = 24; p.duration = 2
        let a = Bone(name:"LegA",head:Vec2(100,100),length:60)
        let b = Bone(name:"LegB",head:Vec2(300,100),length:60)
        let l = Bone(name:"FootA",parentID:a.id,head:Vec2(60,0),length:60)
        let r = Bone(name:"FootB",parentID:b.id,head:Vec2(60,0),length:60)
        var lh = Bone(name:"HandleA",head:Vec2(150,160),isIKTarget:true)
        let rh = Bone(name:"HandleB",head:Vec2(350,140),isIKTarget:true)
        lh.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:2,value:24,easing:.linear)]
        p.bones = [a,l,b,r,lh,rh]
        try IK.configureChain(tipID:l.id,count:2,targetID:lh.id,in:&p)
        try IK.configureChain(tipID:r.id,count:2,targetID:rh.id,in:&p)
        let original = p
        let before = try CurveStudio.gaitAnalysis(left:l.id,right:r.id,first:6,last:24,floorY:160,
            floorTolerance:1,maxSpeed:20,minRun:3,driftTolerance:0.5,in:p)
        XCTAssertEqual(before.left.candidates,[6...24]); XCTAssertTrue(before.right.candidates.isEmpty)
        XCTAssertGreaterThan(before.left.driftFrames,0)
        XCTAssertThrowsError(try CurveStudio.repairGaitDrift(left:l.id,right:r.id,first:6,last:24,floorY:160,
            floorTolerance:1,maxSpeed:20,minRun:3,driftTolerance:0.5,maxShift:1,in:&p))
        XCTAssertEqual(p,original)
        _ = try CurveStudio.repairGaitDrift(left:l.id,right:r.id,first:6,last:24,floorY:160,
            floorTolerance:1,maxSpeed:20,minRun:3,driftTolerance:0.5,maxShift:20,in:&p)
        let after = try CurveStudio.gaitAnalysis(left:l.id,right:r.id,first:6,last:24,floorY:160,
            floorTolerance:1,maxSpeed:20,minRun:3,driftTolerance:0.5,in:p)
        XCTAssertEqual(after.left.candidates,before.left.candidates); XCTAssertEqual(after.left.driftFrames,0)
        XCTAssertEqual(p.bones[5],original.bones[5])
        try CurveStudio.verifyGaitDrift(left:l.id,right:r.id,first:6,last:24,floorY:160,floorTolerance:1,
            maxSpeed:20,minRun:3,driftTolerance:0.5,maxShift:20,before:original,after:p)
        let goal = "IK步态漂移修正 FootA 右脚 FootB 6到24帧 地面160 地差1 速限20 最短3帧 容差0.5 限移20"
        let action = try XCTUnwrap(StudioPhrases.plan(goal)?.actions.first)
        XCTAssertEqual(action.shape,"gaitDrift")
        var agent = AnimationAgent.Stage(project:original,goal:goal,at:0)
        let args:[String:Any] = ["left":"FootA","right":"FootB","first":6,"last":24,"floor_y":160,
            "floor_tolerance_px":1,"max_speed_px_s":20,"min_run_frames":3,"drift_tolerance_px":0.5]
        let query = try StudioToolCall(id:"gait-drift",name:"inspect_gait_candidates",arguments:args)
        XCTAssertEqual(agent.read(query)["candidate_drift_status"] as? String,"outside_tolerance")
        let contract = agent.read(try StudioToolCall(id:"gait-discover",name:"describe_tool",arguments:["id":"ik_plant_repair","page":1]))
        if let pages = contract["pages"] as? Int,pages > 1 {
            for page in 2...pages {
                _ = agent.read(try StudioToolCall(id:"gait-discover",name:"describe_tool",arguments:["id":"ik_plant_repair","page":page]))
            }
        }
        let raw = #"{"preset":"ik_plant_repair","shape":"gaitDrift","target":"FootA","switchTo":"FootB","from":6,"to":24,"floorY":160,"size":1,"x":20,"hold":3,"value":0.5,"moveX":20}"#
        let request = try XCTUnwrap(agent.prepare(try StudioToolCall(id:"gait-write",name:"apply_edit",arguments:["action_json":raw])))
        XCTAssertEqual(agent.receive(PreparedPlan(request,project:agent.draft,at:0),requested:request)["ok"] as? Bool,true)
        let finish = try StudioToolCall(id:"gait-finish",name:"finish_task",arguments:["outcome":"complete","note":"verified"])
        XCTAssertEqual(agent.read(finish)["ok"] as? Bool,false)
        var wrong = args; wrong["max_speed_px_s"] = 30
        _ = agent.read(try StudioToolCall(id:"gait-wrong",name:"inspect_gait_candidates",arguments:wrong))
        XCTAssertEqual(agent.read(finish)["ok"] as? Bool,false)
        XCTAssertEqual(agent.read(query)["candidate_drift_status"] as? String,"within_tolerance")
        XCTAssertEqual(agent.read(finish)["completed"] as? Bool,true)
        XCTAssertNotNil(agent.sealed())
    }

    func testGaitAgentReadsActualBoneTails() throws {
        var p = Project(name:"步态候选")
        p.fps = 24; p.duration = 2
        let left = Bone(name:"左脚",head:Vec2(10,100),length:10)
        var right = Bone(name:"右脚",head:Vec2(70,100),length:10)
        right.anim.y.keys = [.init(time:0,value:-10,easing:.linear),.init(time:1,value:-10,easing:.linear)]
        p.bones = [left,right]
        let result = try CurveStudio.gaitAnalysis(left:left.id,right:right.id,first:0,last:24,floorY:100,
            floorTolerance:1,maxSpeed:30,minRun:3,driftTolerance:2,in:p)
        XCTAssertEqual(result.leftOnly,25)
        XCTAssertEqual(result.left.candidates,[0...24])
        XCTAssertEqual(result.right.candidates,[])
        var stage = AnimationAgent.Stage(project:p,goal:"分析步态",at:0)
        let query:[String:Any] = ["left":"左脚","right":"右脚","first":0,"last":24,"floor_y":100,
            "floor_tolerance_px":1,"max_speed_px_s":30,"min_run_frames":3,"drift_tolerance_px":2]
        let receipt = stage.read(try StudioToolCall(id:"gait",name:"inspect_gait_candidates",arguments:query))
        XCTAssertEqual(receipt["ok"] as? Bool,true)
        XCTAssertEqual(receipt["phase_codes"] as? String,String(repeating:"L",count:25))
        XCTAssertEqual(receipt["left_start_mask"] as? String,"1"+String(repeating:"0",count:24))
        XCTAssertEqual(receipt["right_start_mask"] as? String,String(repeating:"0",count:25))
        XCTAssertEqual(receipt["physical_contact_verified"] as? Bool,false)
        XCTAssertEqual(stage.draft,p)
        XCTAssertTrue(stage.plan.actions.isEmpty)
    }

    func testTransitionFourFramesUsesVectorVelocityAndRejectsMissing() throws {
        let clock = try FrameClock(numerator:24000,denominator:1001)
        let dt = clock.seconds(1)
        func measure(_ positions:[Vec2?],maxDistance:Double = 2,maxDelta:Double = 1) throws -> CurveStudio.TransitionReport {
            try CurveStudio.summarizeTransition(positions.enumerated().map {
                .init(frame:10+$0.offset,position:$0.element)
            },frame:12,clock:clock,maxCrossing:maxDistance,maxVelocityDelta:maxDelta)
        }
        let straight = try measure([Vec2(0,0),Vec2(1,0),Vec2(2,0),Vec2(3,0)])
        XCTAssertEqual(straight.status,"within_tolerance")
        XCTAssertEqual(straight.crossing ?? -1,1,accuracy:1e-9)
        XCTAssertEqual(straight.incomingDelta ?? -1,0,accuracy:1e-9)
        let reversal = try measure([Vec2(0,0),Vec2(1,0),Vec2(0,0),Vec2(-1,0)])
        XCTAssertEqual(reversal.status,"outside_tolerance")
        XCTAssertEqual(reversal.incomingDelta ?? -1,2/dt,accuracy:1e-9)
        XCTAssertEqual(reversal.outgoingDelta ?? -1,0,accuracy:1e-9)
        let missing = try measure([Vec2(0,0),nil,Vec2(2,0),Vec2(3,0)])
        XCTAssertEqual(missing.status,"incomplete")
        XCTAssertEqual(missing.missing,[11])
        XCTAssertNil(missing.crossing)
        XCTAssertNil(missing.incomingDelta)
        XCTAssertThrowsError(try measure([Vec2(0,0),Vec2(1,0),Vec2(2,0)]))
        XCTAssertThrowsError(try measure([Vec2(0,0),Vec2(1,0),Vec2(2,0),Vec2(3,0)],maxDistance:-1))
    }

    func testNativeTransitionAgentReadOnly() throws {
        var p = Project(name:"动作衔接")
        p.fps = 24; p.duration = 1
        var bone = Bone(name:"髋",head:Vec2(100,100),length:10)
        bone.anim.x.keys = [0.0,1,21,22].enumerated().map {
            Keyframe(time:Double($0.offset)/24,value:$0.element,easing:.linear)
        }
        p.bones = [bone]
        let report = try CurveStudio.inspectTransition(.boneHead(bone.id),frame:2,maxCrossing:10,maxVelocityDelta:100,in:p)
        XCTAssertEqual(report.status,"outside_tolerance")
        XCTAssertEqual(report.crossing ?? -1,20,accuracy:1e-8)
        XCTAssertEqual(report.incomingDelta ?? -1,456,accuracy:1e-8)
        XCTAssertEqual(report.outgoingDelta ?? -1,456,accuracy:1e-8)
        var agent = AnimationAgent.Stage(project:p,goal:"检查动作衔接",at:0)
        let query:[String:Any] = ["target":"髋","kind":"boneHead","frame":2,
            "max_crossing_px":10,"max_velocity_delta_px_s":100]
        let result = agent.read(try StudioToolCall(id:"transition",name:"inspect_motion_transition",arguments:query))
        XCTAssertEqual(result["ok"] as? Bool,true)
        XCTAssertEqual(result["status"] as? String,"outside_tolerance")
        XCTAssertEqual(result["crossing_px"] as? Double,20)
        XCTAssertEqual(agent.draft,p)
        XCTAssertTrue(agent.plan.actions.isEmpty)
        XCTAssertThrowsError(try CurveStudio.inspectTransition(.boneHead(bone.id),frame:1,maxCrossing:10,maxVelocityDelta:100,in:p))
    }

    func testRootTransitionBridgePreservesExteriorAndRejectsLimits() throws {
        var p = Project(name:"衔接修正")
        p.fps = 24; p.duration = 2
        var root = Bone(name:"髋",head:Vec2(100,100),length:10)
        let values = [0.0,0,0,0,0,24,24,24,24,24]
        root.anim.x.keys = values.enumerated().map { Keyframe(time:Double($0.offset)/24,value:$0.element,easing:.linear) }
        p.bones = [root]
        let original = p
        XCTAssertThrowsError(try CurveStudio.repairTransition(root:root.id,first:1,last:8,cut:5,maxCrossing:6,
            maxVelocityDelta:100,maxShift:1,in:&p))
        XCTAssertEqual(p,original)
        var spike = original
        spike.bones[0].anim.x.keys.insert(Keyframe(time:4.5/24,value:100,easing:.linear),at:5)
        let spikeOriginal = spike
        XCTAssertThrowsError(try CurveStudio.repairTransition(root:root.id,first:1,last:8,cut:5,maxCrossing:6,
            maxVelocityDelta:100,maxShift:24,in:&spike))
        XCTAssertEqual(spike,spikeOriginal)
        _ = try CurveStudio.repairTransition(root:root.id,first:1,last:8,cut:5,maxCrossing:6,
            maxVelocityDelta:100,maxShift:24,in:&p)
        for f in 2...8 {
            XCTAssertEqual(try CurveStudio.inspectTransition(.boneHead(root.id),frame:f,maxCrossing:6,
                maxVelocityDelta:100,in:p).status,"within_tolerance")
        }
        var expected = original
        expected.bones[0].anim.x = p.bones[0].anim.x
        expected.bones[0].anim.y = p.bones[0].anim.y
        XCTAssertEqual(p,expected)
        XCTAssertEqual(p.bones[0].anim.x.keys.map(\.id),root.anim.x.keys.map(\.id))
        for f in [0,1,8,9,24] {
            XCTAssertEqual(p.bones[0].anim.x.value(at:p.frameClock.seconds(f)),
                root.anim.x.value(at:p.frameClock.seconds(f)),accuracy:1e-9)
        }
        let a = try XCTUnwrap(StudioPhrases.plan("根骨衔接修正 髋 1到8帧 接缝5 位移6 速度差100 限移24")?.actions.first)
        XCTAssertEqual(a.preset,"transition_repair")
        var replay = original
        _ = StudioDynamics.transition.apply(a,at:0,in:&replay)
        XCTAssertEqual(try CurveStudio.inspectTransition(.boneHead(root.id),frame:5,maxCrossing:6,
            maxVelocityDelta:100,in:replay).status,"within_tolerance")
    }

    func testMultiBoneRotationBridgeAtomicAndUnwrapped() throws {
        var p = Project(name:"多骨过渡")
        p.fps = 24; p.duration = 2
        var arm = Bone(name:"肩",head:Vec2(100,100),length:40)
        var forearm = Bone(name:"肘",parentID:arm.id,head:Vec2(40,0),length:30)
        arm.anim.rotation.keys = (0...9).map { Keyframe(time:Double($0)/24,value:$0 < 5 ? 350 : 374,easing:.linear) }
        forearm.anim.rotation.keys = (0...9).map { Keyframe(time:Double($0)/24,value:$0 < 5 ? 20 : -4,easing:.linear) }
        p.bones = [arm,forearm]
        let original = p,ids = [arm.id,forearm.id]
        let before = try CurveStudio.inspectRotationTransition(ids,frame:5,maxStep:6,maxDelta:100,in:p)
        XCTAssertEqual(before.status,"outside_tolerance")
        XCTAssertEqual(before.maxStep,24,accuracy:1e-8)
        XCTAssertThrowsError(try CurveStudio.repairRotationTransition(ids,first:1,last:8,cut:5,maxStep:6,maxDelta:100,maxShift:1,in:&p))
        XCTAssertEqual(p,original)
        _ = try CurveStudio.repairRotationTransition(ids,first:1,last:8,cut:5,maxStep:6,maxDelta:100,maxShift:24,in:&p)
        for f in 2...8 {
            XCTAssertEqual(try CurveStudio.inspectRotationTransition(ids,frame:f,maxStep:6,maxDelta:100,in:p).status,"within_tolerance")
        }
        XCTAssertEqual(p.bones[0].anim.rotation.keys.map(\.id),arm.anim.rotation.keys.map(\.id))
        XCTAssertEqual(p.bones[1].anim.rotation.keys.map(\.id),forearm.anim.rotation.keys.map(\.id))
        XCTAssertEqual(p.bones[0].anim.rotation.value(at:8.0/24),374,accuracy:1e-8)
        var expected = original
        expected.bones[0].anim.rotation = p.bones[0].anim.rotation
        expected.bones[1].anim.rotation = p.bones[1].anim.rotation
        XCTAssertEqual(p,expected)
        let a = try XCTUnwrap(StudioPhrases.plan("多骨衔接修正 肩 其他 肘 1到8帧 接缝5 角步6 角速差100 限角24")?.actions.first)
        XCTAssertEqual(a.shape,"rotationGroup")
        XCTAssertEqual(a.switchTo,"肘")
        var replay = original
        _ = StudioDynamics.transition.apply(a,at:0,in:&replay)
        XCTAssertEqual(replay,p)
        var stage = AnimationAgent.Stage(project:original,goal:"检查旋转接缝",at:0)
        let query:[String:Any] = ["bones":"肩,肘","frame":5,"max_step_deg":6,"max_delta_deg_s":100]
        let receipt = stage.read(try StudioToolCall(id:"rotation",name:"inspect_rotation_transition",arguments:query))
        XCTAssertEqual(receipt["status"] as? String,"outside_tolerance")
        XCTAssertEqual(stage.draft,original)
    }

    func testPlantedRootTransitionKeepsBothIKContacts() throws {
        var p = Project(name:"双脚衔接")
        p.fps = 24; p.duration = 2
        var root = Bone(name:"髋",head:Vec2(100,100),length:10)
        root.anim.x.keys = (0...9).map { Keyframe(time:Double($0)/24,value:$0 < 5 ? 0 : 24,easing:.linear) }
        let a = Bone(name:"左腿",parentID:root.id,head:Vec2(0,0),length:60,restAngle:90)
        let b = Bone(name:"右腿",parentID:root.id,head:Vec2(0,0),length:60,restAngle:90)
        let l = Bone(name:"左踝",parentID:a.id,head:Vec2(60,0),length:60)
        let r = Bone(name:"右踝",parentID:b.id,head:Vec2(60,0),length:60)
        let lh = Bone(name:"左柄",head:Vec2(80,180),isIKTarget:true)
        let rh = Bone(name:"右柄",head:Vec2(145,180),isIKTarget:true)
        p.bones = [root,a,b,l,r,lh,rh]
        try IK.configureChain(tipID:l.id,count:2,targetID:lh.id,in:&p)
        try IK.configureChain(tipID:r.id,count:2,targetID:rh.id,in:&p)
        let original = p,feet = [l.id,r.id]
        let before = try CurveStudio.inspectPlantedTransition(root:root.id,feet:feet,first:1,last:8,cut:5,
            maxCrossing:6,maxVelocityDelta:100,contactTolerance:0.5,in:p)
        XCTAssertEqual(before.status,"outside_tolerance")
        var moving = original
        moving.bones[5].anim.x.keys = [
            Keyframe(time:0,value:0,easing:.linear),Keyframe(time:8.0/24,value:8,easing:.linear)
        ]
        let movingOriginal = moving
        let contactFailed = try CurveStudio.inspectPlantedTransition(root:root.id,feet:feet,first:1,last:8,cut:5,
            maxCrossing:6,maxVelocityDelta:100,contactTolerance:0.5,in:moving)
        XCTAssertEqual(contactFailed.status,"contact_failed")
        XCTAssertThrowsError(try CurveStudio.repairTransition(root:root.id,first:1,last:8,cut:5,
            maxCrossing:6,maxVelocityDelta:100,maxShift:24,feet:feet,contactTolerance:0.5,in:&moving))
        XCTAssertEqual(moving,movingOriginal)
        XCTAssertThrowsError(try CurveStudio.repairTransition(root:root.id,first:1,last:8,cut:5,
            maxCrossing:6,maxVelocityDelta:100,maxShift:24,feet:[l.id,l.id],contactTolerance:0.5,in:&p))
        XCTAssertEqual(p,original)
        XCTAssertThrowsError(try CurveStudio.repairTransition(root:root.id,first:1,last:8,cut:5,
            maxCrossing:6,maxVelocityDelta:100,maxShift:24,in:&p))
        XCTAssertEqual(p,original)
        XCTAssertThrowsError(try CurveStudio.repairTransition(root:root.id,first:1,last:8,cut:5,
            maxCrossing:6,maxVelocityDelta:100,maxShift:1,feet:feet,contactTolerance:0.5,in:&p))
        XCTAssertEqual(p,original)
        _ = try CurveStudio.repairTransition(root:root.id,first:1,last:8,cut:5,
            maxCrossing:6,maxVelocityDelta:100,maxShift:24,feet:feet,contactTolerance:0.5,in:&p)
        let after = try CurveStudio.inspectPlantedTransition(root:root.id,feet:feet,first:1,last:8,cut:5,
            maxCrossing:6,maxVelocityDelta:100,contactTolerance:0.5,in:p)
        XCTAssertEqual(after.status,"within_tolerance")
        var expected = original
        expected.bones[0].anim.x = p.bones[0].anim.x; expected.bones[0].anim.y = p.bones[0].anim.y
        XCTAssertEqual(p,expected)
        let action = try XCTUnwrap(StudioPhrases.plan("双脚衔接修正 髋 左脚 左踝 右脚 右踝 1到8帧 接缝5 位移6 速度差100 限移24 锁地0.5")?.actions.first)
        XCTAssertEqual(action.shape,"plantedRoot")
        XCTAssertEqual(action.moveX,0.5)
        var stage = AnimationAgent.Stage(project:original,goal:"检查双脚衔接",at:0)
        let query:[String:Any] = ["target":"髋","left":"左踝","right":"右踝","first":1,"last":8,"frame":5,
            "max_crossing_px":6,"max_velocity_delta_px_s":100,"contact_tolerance_px":0.5]
        let receipt = stage.read(try StudioToolCall(id:"planted",name:"inspect_planted_transition",arguments:query))
        XCTAssertEqual(receipt["status"] as? String,"outside_tolerance")
        XCTAssertEqual(stage.draft,original)
    }

    func testSavedGroupCurveUndoRedo() throws {
        var p = Project(name: "曲线")
        p.canvasWidth = 192; p.canvasHeight = 128; p.duration = 2; p.fps = 24
        let art = VectorArt(shapes: [VectorShape(fillHex: "#FF8833", commands: Shapes.circle(center: Vec2(20,30), r: 7))])
        var layer = Layer(name: "Dot", kind: .vector, art: art, bounds: art.bounds)
        layer.anim.x.keys = [.init(time: 0, value: 0), .init(time: 1, value: 90)]
        layer.anim.y.keys = [.init(time: 0, value: 0), .init(time: 1, value: 30)]
        p.layers = [layer]
        try CurveStudio.group("XY", channels: ["layer:Dot:x","layer:Dot:y"], in: &p)
        let source = p
        var history = History()
        history.record(current:p,time:0,label:"curves")
        try CurveStudio.transform("XY",from:1,to:1,shift:0.5,stretch:1,gain:1,offset:10,in:&p)
        let saved = try ProjectFile.decode(JSONEncoder().encode(p))
        let group = try XCTUnwrap(saved.curveGroups?.first)
        XCTAssertEqual(CurveStudio.restore(group,in:saved).selected.count,2)
        XCTAssertEqual(history.undo(current:p,time:0)?.0,source)
        XCTAssertEqual(history.redo(current:source,time:0)?.0,saved)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:saved)
        let pixels = try XCTUnwrap(renderer.renderBGRA(project:saved,time:1.5,width:192,height:128))
        XCTAssertEqual(pixels[(70 * 192 + 120) * 4 + 3],255)
        XCTAssertEqual(pixels[(60 * 192 + 110) * 4 + 3],0)
    }
    func testOutgoingOscillationKeepsNeighboringSegmentInMetal() throws {
        var p = Project(name:"逐键往复")
        p.canvasWidth = 170; p.canvasHeight = 96; p.duration = 2; p.fps = 24
        let art = VectorArt(shapes:[VectorShape(fillHex:"#65D3FF",commands:Shapes.circle(center:Vec2(20,40),r:6))])
        var layer = Layer(name:"点",kind:.vector,art:art,bounds:art.bounds)
        layer.anim.x.keys = [.init(time:0,value:0,easing:.linear), .init(time:1,value:80,easing:.linear),
                             .init(time:2,value:120,easing:.linear)]
        p.layers = [layer]
        try CurveStudio.group("水平",channels:["layer:点:x"],in:&p)
        let start = p
        try CurveStudio.apply(.easing(.segmentOscillate),"水平",from:0,to:0,in:&p)
        let fresh = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(start.layers[0].anim.x.keys.dropFirst(),fresh.layers[0].anim.x.keys.dropFirst())
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:fresh)
        for (frame,on,off) in [(8,100,20),(16,20,100),(36,120,100)] {
            let pixels = try XCTUnwrap(renderer.renderBGRA(project:fresh,time:Double(frame)/24,width:170,height:96))
            XCTAssertEqual(pixels[(40*170+on)*4+3],255)
            XCTAssertEqual(pixels[(40*170+off)*4+3],0)
        }
    }
    func testFractionalFrameSteppingHoldsAtNativeRender() throws {
        var p = Project(name:"拍三")
        p.canvasWidth = 200; p.canvasHeight = 100
        try p.setFrameRate(numerator:24000,denominator:1001)
        let clock = p.frameClock
        p.duration = clock.seconds(18)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF7250",commands:Shapes.circle(center:Vec2(30,45),r:5))])
        var layer = Layer(name:"星",kind:.vector,art:art,bounds:art.bounds)
        layer.anim.x.keys = [0,3,12,18].map {
            Keyframe(time:clock.seconds($0),value:Double($0)*8,easing:.linear)
        }
        p.layers = [layer]
        let row = TimelineChannel.layer(layer.id,.x)
        _ = try CurveStudio.holdFrames([row],from:3,to:12,step:3,phase:1,in:&p)
        let q = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:q)
        for (frame,hit) in [(3,54),(4,62),(6,62),(7,86),(9,86),(12,126)] {
            let bgra = try XCTUnwrap(renderer.renderBGRA(project:q,time:clock.seconds(frame),width:200,height:100))
            XCTAssertEqual(bgra[(45*200+hit)*4+3],255)
            XCTAssertEqual(bgra[(45*200+20)*4+3],0)
        }
    }
}
