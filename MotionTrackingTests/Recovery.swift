import Foundation

extension TrackingAcceptance {
    static let anchorA = Vec2(0.2,0.24), anchorB = Vec2(0.5,0.44)
    static let missingA: Set<Int> = [4,5,6,16], missingB: Set<Int> = [11,12,16]
    static func actualA(_ i:Int) -> Vec2 { Vec2(Double(112+3*i),Double(64+i+(i == 12 ? 3 : 0))) }
    static func actualB(_ i:Int) -> Vec2 { Vec2(Double(160+3*i),Double(84+2*i-(i == 5 ? 3 : 0))) }

    static func interrupted(_ prefix:String) throws -> (Project,UUID,UUID) {
        var p = Project(name:"遮挡后重连")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 2; p.fps = 24
        let frames = try (0..<24).map { i in
            ImageSequence.Frame(name:"F\(i)",pngBase64:try png(prefix+String(format:"-%02d",i)),width:160,height:100)
        }
        let source = ImageSequence.build(project:&p,frames:frames,fps:24,hold:2,name:"序列")!
        let art = VectorArt(shapes:[
            VectorShape(fillHex:"#00FF40",commands:Shapes.circle(center:actualA(0),r:4)),
            VectorShape(fillHex:"#FF0080",commands:Shapes.circle(center:actualB(0),r:4))
        ])
        let l = Layer(name:"星星",kind:.vector,order:100,art:art,pivot:actualA(0),bounds:art.bounds)
        p.layers.append(l)
        return (p,source.id,l.id)
    }

    static func verifyInterrupted(mode:MotionTracking.Mode,p:Project,src:UUID,dst:UUID,tolerance:Double) {
        for f in 0..<48 {
            let i = f/2, pose = Pose(project:p,time:Double(f)/24)
            let child = p.layer(src)!.childIDs[i]
            check(pose.activeChild[src] == child, "interrupted source visibility F\(f)")
            let tr = pose.layerTransform[mode == .stabilize ? child : dst]!
            for point in [actualA,actualB] {
                let world = tr.apply(point(mode == .stabilize ? i : 0))
                check(world.distance(to:point(mode == .stabilize ? 0 : i)) < tolerance,"\(mode) true anchor F\(f)")
            }
        }
    }

    static func refusalCases() throws {
        let (p,src,dst) = try interrupted("oc")
        func refuse(_ input:Project, _ gap:Int, _ reason:String, _ name:String) {
            var q = input
            do {
                try MotionTracking.bake(sourceID:src,targetID:dst,seed:anchorA,secondSeed:anchorB,maxGap:gap,in:&q)
                fatalError("accepted \(name)")
            } catch {
                check(String(describing:error).hasPrefix(reason), "\(name): \(error)")
                check(input == q, "\(name) is atomic")
            }
        }
        refuse(p,0,"lost","strict default")
        refuse(p,-1,"recoveryRange","negative")
        refuse(p,9,"recoveryRange","too long")
        refuse(p,2,"continuity","three absent, two allowed")
        for (i,file,reason) in [(0,"absent-00","flat"),(1,"absent-01","continuity"),
                                (7,"wrong7","continuity"),(7,"twin7","ambiguous"),
                                (8,"wrong8","continuity"),(8,"absent-08","continuity"),
                                (5,"resize","size"),(22,"absent-22","continuity"),(23,"absent-23","continuity")] {
            var q = p; q.assets[i].pngBase64 = try png(file)
            refuse(q,3,reason,file)
        }
        var q = p; q.assets[5].pngBase64 = "?"
        refuse(q,3,"image","bad image during gap")
        q = p; q.duration = 4
        let index = q.layerIndex(src)!
        for i in 7..<24 { q.layers[index].anim.switchIndex.keys[i].time += 1 }
        refuse(q,3,"continuity","one-second span")
        // Exposure 6 has a different hold. Verify the independent ratio,
        // not equidistant interpolation over the three absent images.
        q = p
        q.layers[index].anim.switchIndex.keys[6].time = 11.0/24
        let r = try MotionTracking.prepare(sourceID:src,targetID:dst,seed:anchorA,maxGap:3,in:q)
        check(r.samples[6].point.distance(to:Vec2(128.5,69.5)) < 1e-6,"time-weighted interpolation")
        check(r.samples[6].estimated && r.samples[6].score == 0,"no fabricated score")
        q = p
        for i in 2...9 { q.assets[i].pngBase64 = try png(String(format:"absent-%02d",i)) }
        let long = try MotionTracking.prepare(sourceID:src,targetID:dst,seed:anchorA,maxGap:8,in:q)
        check(long.samples[9].point.distance(to:actualA(9)) < 1e-5,"eight absences, reappears 27 pixels away")
        check(long.samples.filter(\.estimated).count == 9,"per-interval budget")
        refuse(q,7,"continuity","too many absences")
    }

    static func authorizationCases(_ p:Project) async throws {
        let base = "运动跟踪 序列 0.2,0.24 到 星星"
        let suffix = " 遮挡补间最多3张"
        let prompt = base + suffix
        let planner = BuiltInPlannerService(), context = PlannerContext(project:p)
        let strict = try await planner.plan(prompt:base,context:context)
        let trial = await PreparedPlan.prepareForEditor(strict,project:p,at:0)
        check(trial.editedProject == nil && trial.failure != nil,"no silent retry")
        let valid = try await planner.plan(prompt:prompt,context:context)
        check(valid.actions.first?.value == 3,"explicit single anchor")
        check(StudioActions.checkedModelPlan(valid,prompt:base).actions.isEmpty,"no model opt-in")
        check(StudioActions.checkedModelPlan(strict,prompt:prompt).actions.isEmpty,"no silently dropped opt-in")
        for val in [-1.0,1.5,2,4,9,1e300,Double.nan] {
            var bad = valid; bad.actions[0].value = val
            check(StudioActions.checkedModelPlan(bad,prompt:prompt).actions.isEmpty,"no changed or invalid count \(val)")
        }
        for msg in [base+" 遮挡补间最多0张",base+" 遮挡补间最多9张",base+" 遮挡补间最多3.5张",
                    "不要"+prompt, prompt+" /tmp/test.mov", prompt+"；新建工程"] {
            check(StudioActions.checkedModelPlan(valid,prompt:msg).actions.isEmpty,"forged prompt \(msg)")
            let local = try await planner.plan(prompt:msg,context:context)
            check(local.actions.isEmpty || StudioActions.unsafeEffect(local) != nil,"reject malformed phrase \(msg)")
        }
        for key in ["target","source","anchor","mode","extra","wipe","mixed","other"] {
            var bad = valid
            switch key {
            case "target": bad.actions[0].target = "星球"
            case "source": bad.actions[0].switchTo = "花"
            case "anchor": bad.actions[0].from += 0.001
            case "mode": bad.actions[0].shape = "pin"
            case "extra": bad.actions[0].wind = 1
            case "wipe": bad.clearFirst = true
            case "mixed": bad.actions.append(valid.actions[0])
            default: bad.actions[0].preset = "new_project"
            }
            check(StudioActions.checkedModelPlan(bad,prompt:prompt).actions.isEmpty,"wrong \(key)")
        }
        let badJSON = #"[{"preset":"track_motion","from":0.2,"to":0.24,"target":"星星","switchTo":"序列","value":3,"path":"secret.mov"}]"#
        check((try? PlanParser.parse(badJSON)) == nil,"reject unknown path")
        let prepared = await PreparedPlan.prepareForEditor(valid,project:p,at:0)
        let transform = prepared.editedProject?.layers.last?.anim
        check(transform?.x.keys.filter { $0.editorialLabel == .orange }.count == 8 &&
              transform?.rotation.keys.isEmpty == true, "single-point labels and no extra channels")
    }

    static func occlusion() async throws {
        let baseline = checks
        try refusalCases()
        let (source,_,_) = try interrupted("oc")
        try await authorizationCases(source)
        let folder = URL(fileURLWithPath:ProcessInfo.processInfo.environment["MOTION_OUTPUT"] ?? dir.path)
        let movie = dir.appendingPathComponent("Occlusion.mov")
        let compressed = FileManager.default.fileExists(atPath:movie.path)
        if compressed && folder.standardizedFileURL != dir.standardizedFileURL {
            try Data(contentsOf:movie).write(to:folder.appendingPathComponent("Occlusion.mov"))
        }
        for prefix in compressed ? ["oc","ocmov"] : ["oc"] {
            let (p,src,dst) = try interrupted(prefix)
            let name = prefix == "oc" ? "OcclusionPNG" : "OcclusionMOV"
            let tolerance = prefix == "oc" ? 1e-5 : 0.5
            let before = folder.appendingPathComponent(name+"-Before.animuse-pack")
            try ProjectPack.save(p,audioURL:nil,to:before)
            check(try ProjectPack.load(Data(contentsOf:before)).0 == p,"\(name) before verified")
            let trace = try MotionTracking.prepare(sourceID:src,targetID:dst,seed:anchorA,secondSeed:anchorB,maxGap:3,in:p)
            check(trace.estimateReport.contains("第 5–7、12–13、17 张"),"exposure report: "+trace.estimateReport)
            var worst = 0.0
            for (i,shot) in trace.samples.enumerated() {
                check(shot.firstEstimated == missingA.contains(i) && shot.secondEstimated == missingB.contains(i),"per point flags \(i)")
                check(shot.estimated ? shot.score == 0 : shot.score > 0.90,"measured NCC vs estimate \(i)")
                worst = max(worst,shot.point.distance(to:actualA(i)),shot.secondPoint!.distance(to:actualB(i)))
                check(worst < tolerance,"\(name) max anchor error \(worst) at \(i)")
            }
            for (mode,verb) in [(MotionTracking.Mode.follow,"运动跟踪"),(.pin,"跟踪贴附"),(.stabilize,"运动稳像")] {
                let prompt = verb + " 序列 0.2,0.24 + 0.5,0.44" + (mode == .stabilize ? "" : " 到 星星") + " 遮挡补间最多3张"
                let local = try await BuiltInPlannerService().plan(prompt:prompt,context:PlannerContext(project:p))
                let json = String(decoding:try JSONEncoder().encode(local),as:UTF8.self)
                let plan = StudioActions.checkedModelPlan(try PlanParser.parse(json),prompt:prompt)
                check(plan.actions.count == 1 && plan.actions.first?.value == 3 && plan.actions.first?.shape == mode.rawValue,"\(name) wire \(verb)")
                let tx = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
                let epoch = UUID()
                guard let review = StudioReview(tx,original:p,epoch:epoch,revision:4,request:prompt,at:0,inChat:true,wasPlaying:false)
                else { fatalError("\(verb): \(tx.failure ?? "no review")") }
                let description = review.summary.joined()
                check(description.contains("补间 6 张") && description.contains("橙色键"),"\(name) estimates visible: "+description)
                check(abs(review.initialTime-8.0/24) < 1e-7,"\(name) jump to first estimate")
                var history = History()
                check(review.accept(current:p,time:0,epoch:epoch,revision:5,history:&history) == nil && !history.canUndo,"stale blocked")
                let edited = review.accept(current:p,time:0,epoch:epoch,revision:4,history:&history)!
                check(history.undo(current:edited,time:0)?.0 == p && history.redo(current:p,time:0)?.0 == edited,"atomic")
                let after = folder.appendingPathComponent(name+"-"+mode.rawValue+".animuse-pack")
                try ProjectPack.save(edited,audioURL:nil,to:after)
                let reopened = try ProjectPack.load(Data(contentsOf:after)).0
                check(reopened == edited && reopened.assets == p.assets,"lossless keyframe and source persistence")
                let anim = reopened.layer(mode == .stabilize ? src : dst)!.anim
                let expected = (0..<47).filter { missingA.union(missingB).contains($0/2) }
                for channel in [anim.x,anim.y,anim.rotation,anim.scaleX,anim.scaleY] {
                    let orange = channel.keys.filter { $0.editorialLabel == .orange }.map { Int(($0.time*24).rounded()) }
                    check(orange == expected && channel.keys.count == 47,"\(verb) holds retain confidence labels")
                }
                verifyInterrupted(mode:mode,p:reopened,src:src,dst:dst,tolerance:tolerance)
                if mode == .pin {
                    let html = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:24))
                    try html.write(to:folder.appendingPathComponent(name+"-pin.html"),atomically:true,encoding:.utf8)
                }
            }
            print("PASS \(name): 24 exposures, 6 estimated (3 A + 2 B + 1 pair), 48 project frames × 3 modes, worst anchor error \(worst) px")
        }
        if !compressed { print("SKIP compressed MOV recovery: ffmpeg/libx264 absent") }
        print("PASS \(checks-baseline) recovery checks · review boundaries, timestamp interpolation, 1–8 lost exposures, refusal atomicity, planner/JSON/undo/reload")
    }
}
