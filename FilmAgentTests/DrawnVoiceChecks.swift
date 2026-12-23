import Foundation

extension FilmAgentTests {
    static func dialogueCoverageChecks() async throws {
        typealias Fixture = ReverseShotFixture
        typealias Story = FilmAgentStory
        guard let brief = DirectorRequest.agentFilmBrief(Fixture.prompt) else { throw DirectionFailure("Agent route") }
        check(Story.wantsShotReverseShot(brief) && !Story.wantsShotReverseShot("剧情成片：不用正反打，小兔挥手。") &&
              !Story.wantsShotReverseShot("剧情成片：林舟说：“今天，对话正反打，不好吗？”"),
              "only an unquoted by-clause camera control opts in")
        func direct(_ brief:String,path:String = "",movie:String? = nil) async -> AppModel {
            FilmFixture.reset(); MiMoOfflineProtocol.reset()
            let vm = AppModel()
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/reverse-shot"+path
            if let movie { vm.outputFolder = URL(fileURLWithPath:movie,isDirectory:true) }
            await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
            return vm
        }
        let plain = brief.replacingOccurrences(of:Fixture.control,with:"")
        let legacy = await direct(plain)
        let export = ProcessInfo.processInfo.environment["ANIMUSE_REVERSE_SHOT_EXPORT"]
        if let export, FileManager.default.fileExists(atPath:export),
           !(try FileManager.default.contentsOfDirectory(atPath:export)).isEmpty {
            throw DirectionFailure("正反打样片请选择一个空目录。")
        }
        let improved = await direct(brief,movie:export)
        check(improved.commits == 1 && legacy.commits == 1 && FilmFixture.calls.count == 5 &&
              (export == nil || improved.filmAgent.outputURL != nil && improved.filmAgent.failure == nil) &&
              !FilmFixture.calls.contains(where:{ call in Fixture.lines.contains(where:call.contains) }) &&
              !improved.filmAgent.steps.contains(where:{ $0.contains("调整为全景") }) &&
              improved.filmAgent.steps.contains(where:{ $0.contains("镜 2、3、4") && $0.contains("正反打") }),
              "actual film runner uses same three calls and the true speakers: \(improved.filmAgent.steps) \(improved.notes)")
        let p = try ProjectFile.decode(JSONEncoder().encode(improved.project))
        let clock = p.frameClock
        let cuts = (try Story.VoicePlan.parse(brief)).paced(Fixture.board).cuts(8)
        check(p == improved.project && p.markersList.map(\.name) == legacy.project.markersList.map(\.name) &&
              p.markersList.map(\.time) == legacy.project.markersList.map(\.time) &&
              p.markersList.map { Int($0.time*24 + 0.5) } == cuts.map(\.lowerBound),
              "actual project reopening and frame spans are unchanged")
        // Ordinary dialogue repair now prefers the smallest feasible pan or
        // pullback, rather than resetting every wrong pick to full stage.
        // Check the actual native mouth geometry in each speaking frame.
        check(p.audioArrangement?.fileClips.count == 3 &&
              legacy.filmAgent.steps.contains { $0.contains("镜 2、3、4 已返修对白构图") } &&
              !legacy.filmAgent.steps.contains { $0.contains("双人正反打 ·") },
              "ordinary dialogue repairs all three mistaken picks without opting into reverse shots: \(legacy.filmAgent.steps)")
        func verifySpeakingMouths(_ project:Project) throws {
            let resolved = try EvaluatedFraming.members(in:project)
            let w = project.canvasWidth/2, h = project.canvasHeight/2
            for shot in 1...3 {
                let role = Fixture.board.cast[(shot-1)%2]
                guard let mouth = project.layers.first(where:{ $0.name == role.name+" · 口型" }),
                      let neutral = mouth.childIDs.first else { throw DirectionFailure("missing legacy mouth switch") }
                var observed = 0
                for frame in cuts[shot] {
                    let pose = Pose(project:project,time:clock.seconds(frame))
                    guard let active = pose.activeSwitchChild(mouth) else { throw DirectionFailure("missing active legacy mouth") }
                    if active.id == neutral { continue }
                    guard let receiver = resolved[active.id],pose.isVisible(receiver),
                          let box = EvaluatedFraming.bounds(active.id,pose:pose) else {
                        throw DirectionFailure("missing visible evaluated speech geometry")
                    }
                    let z = pose.camera.zoom,c = pose.camera.center
                    let view = Rect(minX:c.x-w/z,minY:c.y-h/z,maxX:c.x+w/z,maxY:c.y+h/z)
                    check(z >= 1 && view.contains(Vec2(box.minX,box.minY)) &&
                          view.contains(Vec2(box.maxX,box.maxY)),
                          "ordinary dialogue: whole speaking mouth stays in repaired frame \(frame)")
                    observed += 1
                }
                check(observed > 0,"ordinary dialogue: speaking frames actually sampled in shot \(shot+1)")
            }
        }
        try verifySpeakingMouths(legacy.project)
        let eyes = try Fixture.board.cast.map { role in
            guard let eye = p.layers.first(where:{ $0.name == role.name+" · 眼神" && $0.tags.contains("film-eyes") }) else {
                throw DirectionFailure("missing exported eye ink")
            }
            return eye
        }
        func screen(_ pose:Pose,_ eye:Layer) throws -> Vec2 {
            guard let m = pose.layerTransform[eye.id] else { throw DirectionFailure("missing eye matrix") }
            return Vec2(960,540)+(m.apply(eye.bounds.center)-pose.camera.center)*pose.camera.zoom
        }
        let once = Pose(project:p,time:clock.seconds(cuts[1].lowerBound)).camera.zoom
        check(once >= 1.8,"repeated wrong wides become matched lenses")
        for (shot,range) in cuts.enumerated() {
            for f in range {
                let t = clock.seconds(f), pose = Pose(project:p,time:t)
                let a = try screen(pose,eyes[0]), b = try screen(pose,eyes[1])
                if [0,4].contains(shot) {
                    check(a.x < 700 && b.x > 1240 && pose.camera.zoom == 1,"established left/right geography \(f)")
                } else {
                    let role = (shot-1)%2, own = role == 0 ? a : b
                    check((role == 0 ? b.x >= 1920 : a.x <= 0) && abs(own.x-(role == 0 ? 646 : 1274)) <= 54 &&
                          abs(own.y-398) <= 32 && pose.camera.zoom == once,
                          "native per-picture eyeline and audience orientation \(f)")
                }
                if f == range.upperBound-1 {
                    let shutter = Pose(project:p,time:t+1/48)
                    check(shutter.camera.center == pose.camera.center && shutter.camera.zoom == pose.camera.zoom,
                          "lens does not blend into next cut during shutter sampling")
                }
            }
        }
        let interruption = brief.replacingOccurrences(of:"阿洛微笑着回答",with:"同框，阿洛微笑着回答")
        let locked = await direct(interruption)
        let misdrawn = await direct(brief,path:"-wrong-axis")
        check([locked,misdrawn].allSatisfy { vm in vm.commits == 1 &&
              vm.filmAgent.steps.contains { $0.contains("保留原分镜") } &&
              !vm.filmAgent.steps.contains { $0.contains("双人正反打 ·") } },
              "explicit common frame and incorrectly facing artwork do not opt into reverse shots")
        try verifySpeakingMouths(locked.project)
        try verifySpeakingMouths(misdrawn.project)
        let mouths = try Dictionary(uniqueKeysWithValues:Fixture.board.cast.enumerated().map { i,role in
            guard let layer = p.layers.first(where:{ $0.name == role.name+" · 口型" }) else {
                throw DirectionFailure("missing saved mouth")
            }
            return (i,layer.id)
        })
        // The middle unclipped shot has no speech START but was already
        // occupied by an earlier line. It cannot stand in for a silent wide.
        let planned:[Story.VoicePlan.Slot] = [
            .init(frames:0..<cuts[2].lowerBound,actor:nil,text:"overlap",acting:""),
            .init(frames:cuts[2],actor:"阿洛",text:"reply",acting:""),
            .init(frames:cuts[3],actor:"林舟",text:"follow-up",acting:"")
        ]
        var guarded = p
        let covered = try Story.DialogueLens.apply(brief:brief,board:Fixture.board,cuts:cuts,
            places:Array(repeating:Fixture.board.setting,count:cuts.count),actors:[1:1,2:0],
            slots:planned,mouths:mouths,into:&guarded)
        check(covered.isEmpty && guarded == p,"an earlier L-cut cannot be recast as a silent establishing shot")
        print("PASS 5-shot rainy dialogue · 3 wrong speaker lenses turned into matching eyeline close-ups; opening geography and authored final wide preserved")
    }

    static func drawnVoiceChecks() async throws {
        typealias Fixture = DrawnVoiceFixture
        typealias Plan = FilmAgentStory.VoicePlan
        typealias Drawing = DirectorDrawing.Speaking
        let harbor = ProcessInfo.processInfo.environment["ANIMUSE_CINEMA_HARBOR"] == "1"
        let control = Fixture.prompt.replacingOccurrences(of:"12秒，",with:"12秒，电影布景，")
        guard let brief = DirectorRequest.agentFilmBrief(harbor ? control : Fixture.prompt) else { throw DirectionFailure("Agent route") }
        let plan = try Plan.parse(brief)
        let board = plan.paced(Fixture.board), cuts = board.cuts(12)
        let slots = try plan.scheduled(for:board,seconds:12).slots(seconds:12)
        check(DirectorRequest.routes(Fixture.prompt) && !DirectorRequest.requestsLocalOnly(Fixture.prompt) &&
              slots.map(\.actor) == ["林舟","阿洛","林舟","阿洛"] && slots.map(\.text) == Fixture.lines &&
              slots.map(\.acting) == ["担心地","惊喜地","微笑着","笑着"] &&
              slots.map(\.frames) == Array(cuts[1...4]),"strict speaker, delivery and shot assignment")

        func identity(_ raw:String,_ names:[String]) throws -> (Int,String) {
            let sample = try Plan.parse("剧情成片："+raw+"说：“林舟担心地说，大声笑。”")
            var fixture = Fixture.board
            fixture.cast = names.map { .init(name:$0,design:"原画") }
            fixture.shots = Array(fixture.shots.prefix(3))
            let cue = try sample.scheduled(for:fixture,seconds:6).cues[0]
            return (try Plan.actorIndex(cue.actor!,in:fixture.cast),cue.acting)
        }
        let exact = try identity("阿笑",["阿","阿笑"])
        let protected = try identity("阿微笑着",["阿","阿微笑着"])
        let custom = try identity("猫头鹰难过地",["小猫","猫头鹰"])
        check(exact == (1,"") && protected == (1,"") && custom == (1,"难过地"),
              "quoted acting words cannot direct the face; the entire credited name wins")
        check((try? identity("阿微笑着",["阿","阿微"])) == nil &&
              (try? identity("林舟笑",["林舟"])) == nil &&
              (try? identity("猫头鹰担心地",["猫"])) == nil &&
              (try? identity("阿洛惊喜地",["阿洛","阿 洛"])) == nil,
              "ambiguous, incomplete, duplicate or unknown speaker must not move another jaw")
        // Both drawing routes share the same contour/pivot validation.
        // Mirroring an authored profile must not invalidate its own pivots.
        for left in [false,true] {
            let data = Fixture.drawing(left:left)
            let ordinary = try JSONDecoder().decode(DirectorDrawing.self,from:data)
            let valid = try ordinary.parts()
            check(valid.allSatisfy { $0.art.bounds.contains($0.pivot) },
                  "cloud artwork pivots lie inside each corresponding parsed part")
            var probe = Project(name:"Drawn native binding")
            probe.duration = 2; probe.fps = 24
            let rig = try DirectorStage.install(.drawing(valid),name:"角色",index:0,original:Project(),into:&probe)
            let second = try DirectorStage.install(.drawing(valid),name:"角色",index:1,original:Project(),into:&probe)
            check(probe.bones.count == valid.count*2 &&
                  Set(probe.bones.map(\.name)).count == probe.bones.count,"distinct named bone graphs")
            let roots = probe.bones.filter { $0.tags.contains("director:drawn-root") }
            check(roots.count == 2 && roots.allSatisfy { $0.parentID == nil },"one native root per actor")
            let pose = Pose(project:probe,time:0)
            var firstIDs = Set<UUID>(), secondIDs = Set<UUID>()
            for part in valid {
                let a = probe.layers[rig.joints[part.joint]!], b = probe.layers[second.joints[part.joint]!]
                guard a.boundBoneIDs.count == 1,b.boundBoneIDs.count == 1,
                      let aid = a.boundBoneIDs.first,let bid = b.boundBoneIDs.first,
                      let bone = probe.bone(aid) else { throw DirectionFailure("missing native part binding") }
                firstIDs.insert(aid); secondIDs.insert(bid)
                check(a.art == part.art && a.pivot == part.pivot && a.bindingMode == .rigid &&
                      pose.restHead(bone).distance(to:part.pivot)<1e-7,
                      "native binding preserves original contours and exact attachment pivot")
                for point in [part.pivot,part.art.bounds.center] {
                    check(pose.skinMatrix(forBone:aid).apply(point).distance(to:point)<1e-7,
                          "unposed bone never changes generated pixels")
                }
            }
            check(firstIDs.isDisjoint(with:secondIDs),"no shared native actor bones")
            let headLayer = probe.layers[rig.joints["头"]!]
            let headID = headLayer.boundBoneIDs[0]
            let headIndex = probe.boneIndex(headID)!
            probe.bones[headIndex].anim.rotation.setKey(time:1,value:25,easing:.linear)
            let edited = Pose(project:probe,time:1)
            let pivot = headLayer.pivot, point = pivot+Vec2(20,0)
            check(edited.skinMatrix(forBone:headID).apply(pivot).distance(to:pivot)<1e-7 &&
                  edited.skinMatrix(forBone:headID).apply(point).distance(to:pivot+Vec2(20,0).rotated(by:25*Angle.deg2rad))<1e-7,
                  "native head bone rotates around supplied pivot")
            check(secondIDs.allSatisfy { edited.skinMatrix(forBone:$0).apply(point).distance(to:point)<1e-7 },
                  "editing one actor cannot deform the other")
            try ProjectFile.validate(probe)
            let reopenedRig = try ProjectFile.decode(JSONEncoder().encode(probe))
            check(reopenedRig == probe,"native cutout rig reopens")
            check((try? JSONDecoder().decode(Drawing.self,from:data).checked()) != nil,
                  "speaking profile retains its valid pivots and mouths")
            guard var json = try JSONSerialization.jsonObject(with:data) as? [String:Any],
                  var pieces = json["pieces"] as? [[String:Any]], !pieces.isEmpty else {
                throw DirectionFailure("Invalid original drawing fixture")
            }
            // Explicit landmarks are optional, but malformed declarations
            // must fail in both routes before the installer can create a rig.
            var articulated = pieces
            let sign = left ? -1 : 1
            articulated[0]["limb"] = [40*sign,-100,55*sign,-20]
            json["pieces"] = articulated
            let detailed = try JSONSerialization.data(withJSONObject:json)
            let detail = try JSONDecoder().decode(DirectorDrawing.self,from:detailed).parts()
            let speaking = try JSONDecoder().decode(Drawing.self,from:detailed).checked()
            check(speaking.parts[0].limb != nil && detail[0].limb != nil,"both drawing routes retain authored joints")
            let leg = detail[0], limb = leg.limb!
            check(abs(limb.distalWeight(at:limb.hinge,from:leg.pivot)-0.5)<1e-12 &&
                  limb.distalWeight(at:leg.pivot,from:leg.pivot)==0 &&
                  limb.distalWeight(at:limb.tip,from:leg.pivot)==1,"normalized joint transition")
            let reflected = leg.lookingLeft()
            check(reflected.limb?.hinge == Vec2(-limb.hinge.x,limb.hinge.y) &&
                  reflected.limb?.tip == Vec2(-limb.tip.x,limb.tip.y),"mirroring preserves landmarks")
            var articulatedProject = Project(name:"Two segment original")
            articulatedProject.duration = 2; articulatedProject.fps = 24
            let articulatedRig = try DirectorStage.install(.drawing(detail),name:"分件",index:0,original:Project(),into:&articulatedProject)
            let layer = articulatedProject.layers[articulatedRig.joints[leg.joint]!]
            check(layer.art == leg.art && layer.bindingMode == .smooth && layer.boundBoneIDs.count == 2 &&
                  articulatedProject.bones.count == detail.count+1,"native two-bone skin preserves contours")
            let a = articulatedProject.bone(layer.boundBoneIDs[0])!, d = articulatedProject.bone(layer.boundBoneIDs[1])!
            let rest = Pose(project:articulatedProject,time:0)
            check(d.parentID == a.id && rest.restHead(a).distance(to:leg.pivot)<1e-7 &&
                  rest.restTail(a).distance(to:limb.hinge)<1e-7 &&
                  rest.restHead(d).distance(to:limb.hinge)<1e-7 &&
                  rest.restTail(d).distance(to:limb.tip)<1e-7,"exact native elbow/knee topology")
            let mesh = layer.meshSpec(), weights = layer.weightOverrides ?? [:]
            check(weights.count == (mesh.columns+1)*(mesh.rows+1) &&
                  weights.values.allSatisfy { Set($0.keys)==Set(layer.boundBoneIDs) &&
                      $0.values.allSatisfy { (0...1).contains($0) } &&
                      abs($0.values.reduce(0,+)-1)<1e-12 } &&
                  weights.values.contains { ($0[d.id] ?? 0)>0 && ($0[d.id] ?? 0)<1 },
                  "complete normalized editable joint weights")
            guard let restInk = VectorPointPose(layer:layer,pose:rest) else { throw DirectionFailure("missing weighted rest ink") }
            let authoredPoints = PointEditing.points(in:leg.art).map(\.position)
            check(zip(PointEditing.points(in:restInk.posed).map(\.position),authoredPoints).allSatisfy { $0.distance(to:$1)<1e-7 },
                  "smooth skin leaves original artwork in rest pose")
            articulatedProject.bones[articulatedProject.boneIndex(d.id)!].anim.rotation.setKey(time:1,value:25,easing:.linear)
            let bent = Pose(project:articulatedProject,time:1)
            guard let bentInk = VectorPointPose(layer:layer,pose:bent) else { throw DirectionFailure("missing bent ink") }
            check(bent.boneHead(d).distance(to:limb.hinge)<1e-7 &&
                  zip(PointEditing.points(in:bentInk.posed).map(\.position),authoredPoints).contains { $0.distance(to:$1)>1 },
                  "distal rotation deforms native vector artwork")
            try ProjectFile.validate(articulatedProject)
            let loaded = try ProjectFile.decode(JSONEncoder().encode(articulatedProject))
            check(loaded == articulatedProject,"two-segment weighted rig survives project reopen")
            // Upgrade both a leg and an arm without changing any contour or
            // adding a guessed hand to the other limbs.
            articulated[0]["limb"] = [40*sign,-100,55*sign,-20,95*sign,-10]
            let armIndex = articulated.firstIndex { $0["part"] as? String == "近臂" }!
            articulated[armIndex]["limb"] = [-40*sign,-228,-40*sign,-164,-35*sign,-132]
            json["pieces"] = articulated
            let fullData = try JSONSerialization.data(withJSONObject:json)
            let full = try JSONDecoder().decode(DirectorDrawing.self,from:fullData).parts()
            let fullSpeaking = try JSONDecoder().decode(Drawing.self,from:fullData).checked()
            check(fullSpeaking.parts.filter { $0.limb?.end != nil }.count == 2,
                  "speaking route preserves palm and toe landmarks")
            var fullProject = Project(name:"Three segment original")
            fullProject.duration = 2; fullProject.fps = 24
            let fullRig = try DirectorStage.install(.drawing(full),name:"手脚",index:0,original:Project(),into:&fullProject)
            check(fullProject.bones.count == full.count+4,"two independent three-bone limbs")
            for part in full where part.limb?.end != nil {
                let chain = part.limb!, endpoint = chain.end!
                let mirror = part.lookingLeft()
                check(mirror.limb?.end == Vec2(-endpoint.x,endpoint.y),"mirror terminal landmark")
                let l = fullProject.layers[fullRig.joints[part.joint]!]
                check(l.art == part.art && l.bindingMode == .smooth && l.boundBoneIDs.count == 3,
                      "native three-bone skin preserves authored layer")
                let upper = fullProject.bone(l.boundBoneIDs[0])!
                let lower = fullProject.bone(l.boundBoneIDs[1])!
                let terminal = fullProject.bone(l.boundBoneIDs[2])!
                let neutral = Pose(project:fullProject,time:0)
                check(lower.parentID == upper.id && terminal.parentID == lower.id &&
                      neutral.restTail(lower).distance(to:chain.tip)<1e-7 &&
                      neutral.restHead(terminal).distance(to:chain.tip)<1e-7 &&
                      neutral.restTail(terminal).distance(to:endpoint)<1e-7,"exact wrist/ankle and palm/toe chain")
                let sample = [part.pivot,chain.hinge,chain.tip,endpoint].map { chain.weights(at:$0,from:part.pivot) }
                check(zip(sample,[[1.0,0,0],[0.5,0.5,0],[0,0.5,0.5],[0,0,1]]).allSatisfy { pair in
                    zip(pair.0,pair.1).allSatisfy { abs($0-$1)<1e-9 }
                },"isolated ordered hinge transitions")
                let grid = l.meshSpec(), weights = l.weightOverrides ?? [:]
                check(weights.count == (grid.columns+1)*(grid.rows+1) &&
                      weights.values.allSatisfy { Set($0.keys)==Set(l.boundBoneIDs) &&
                          $0.values.allSatisfy { (0...1).contains($0) } &&
                          abs($0.values.reduce(0,+)-1)<1e-12 } &&
                      weights.values.contains { ($0[terminal.id] ?? 0)>0 },"editable normalized three-bone grid")
                guard let beforeInk = VectorPointPose(layer:l,pose:neutral) else { throw DirectionFailure("missing rest ink") }
                let points = PointEditing.points(in:part.art).map(\.position)
                check(zip(PointEditing.points(in:beforeInk.posed).map(\.position),points).allSatisfy { $0.distance(to:$1)<1e-7 },
                      "rest pose artwork unchanged")
                fullProject.bones[fullProject.boneIndex(terminal.id)!].anim.rotation.setKey(time:1,value:25,easing:.linear)
                let moved = Pose(project:fullProject,time:1)
                guard let afterInk = VectorPointPose(layer:l,pose:moved) else { throw DirectionFailure("missing terminal ink") }
                check(moved.boneHead(terminal).distance(to:chain.tip)<1e-7 &&
                      moved.boneHead(lower).distance(to:chain.hinge)<1e-7 &&
                      zip(PointEditing.points(in:afterInk.posed).map(\.position),points).contains { $0.distance(to:$1)>1 },
                      "terminal bone bends artwork without moving knee/elbow or wrist/ankle")
            }
            try ProjectFile.validate(fullProject)
            let fullRead = try ProjectFile.decode(JSONEncoder().encode(fullProject))
            check(fullRead == fullProject,"three-segment weighted actors survive project reopen")

            // The real director action writer must use bones, not just
            // install a dormant rig. Start with a fresh actor to exclude
            // the manual terminal-edit test above.
            var performance = Project(name:"Native director action")
            performance.duration = 3; performance.fps = 24
            let actorIndex = left ? 1 : 0
            let performer = try DirectorStage.install(.drawing(full),name:"表演",index:actorIndex,original:Project(),into:&performance)
            for (time,phase) in [(0.0,0.0),(0.5,0.5),(1.0,1.0)] {
                DirectorStage.act(performer,"挥手",actorIndex,50,phase,time,&performance)
            }
            let arm = performance.layers[performer.joints["近臂"]!]
            let armBones = arm.boundBoneIDs.compactMap { performance.bone($0) }
            check(armBones.count == 3 && arm.anim.rotation.keys.isEmpty &&
                  armBones.allSatisfy { $0.anim.rotation.keys.count == 3 },
                  "director writes native shoulder, elbow and wrist keys, without duplicate layer rotation")
            check(abs(armBones[0].anim.rotation.value(at:0.5))>30 &&
                  abs(armBones[1].anim.rotation.value(at:0.5))>10 &&
                  abs(armBones[2].anim.rotation.value(at:0.5))>5 &&
                  armBones.allSatisfy { abs($0.anim.rotation.value(at:0))<1e-8 && abs($0.anim.rotation.value(at:1))<1e-8 },
                  "wave articulates and returns to neutral")
            let acting = Pose(project:performance,time:0.5)
            guard let placement = acting.layerTransform[arm.id],
                  let actualGrip = FilmPropFoley.Grip.layer(arm.id).point(in:performance,pose:acting) else {
                throw DirectionFailure("missing native director hand contact")
            }
            check(actualGrip.distance(to:placement.apply(acting.boneTail(armBones[2])))<1e-8 &&
                  actualGrip.distance(to:placement.apply(Vec2(arm.bounds.center.x,arm.bounds.maxY+22)))>10,
                  "prop and catch audio use articulated hand, not obsolete bounds marker")
            DirectorStage.act(performer,"蓄力",actorIndex,50,0.5,1.5,&performance)
            let legLayer = performance.layers[performer.joints["远腿"]!]
            let legBones = legLayer.boundBoneIDs.compactMap { performance.bone($0) }
            check(legLayer.anim.rotation.keys.isEmpty && legBones.count == 3 &&
                  abs(legBones[1].anim.rotation.value(at:1.5))>10 &&
                  abs(legBones[2].anim.rotation.value(at:1.5))>5,
                  "director crouch articulates knee and ankle")
            DirectorStage.act(performer,"静候",actorIndex,50,0,2,&performance)
            check((armBones+legBones).allSatisfy { id in
                abs(performance.bone(id.id)!.anim.rotation.value(at:2))<1e-8
            },"subsequent hold clears generated limb flex")
            try ProjectFile.validate(performance)
            let reopenedPerformance = try ProjectFile.decode(JSONEncoder().encode(performance))
            check(reopenedPerformance == performance,"generated native action keys survive reopen")
            // Both arms and two distinct torso targets are mandatory.
            var hugPieces = articulated
            let farArmIndex = hugPieces.firstIndex { $0["part"] as? String == "远臂" }!
            let torsoIndex = hugPieces.firstIndex { $0["part"] as? String == "躯干" }!
            hugPieces[farArmIndex]["limb"] = [62*sign,-234,80*sign,-178,86*sign,-153]
            hugPieces[torsoIndex]["embrace"] = [45*sign,-268,45*sign,-218]
            json["pieces"] = hugPieces
            let hugData = try JSONSerialization.data(withJSONObject:json)
            let hugArt = try JSONDecoder().decode(DirectorDrawing.self,from:hugData).parts()
            let hugVoice = try JSONDecoder().decode(Drawing.self,from:hugData).checked()
            let torsoPart = hugArt.first { $0.joint=="躯干" }!
            check(torsoPart.embrace?.count==2 && hugVoice.parts.first(where:{ $0.joint=="躯干" })?.embrace==torsoPart.embrace &&
                  torsoPart.lookingLeft().embrace==torsoPart.embrace?.map { Vec2(-$0.x,$0.y) },
                  "both drawing routes and mirror preserve torso anchors")
            var invalidMarks = hugPieces
            invalidMarks[torsoIndex]["embrace"] = [45*sign,-268,45*sign,-267]
            json["pieces"] = invalidMarks
            let badMarks = try JSONSerialization.data(withJSONObject:json)
            let badHug = try JSONDecoder().decode(DirectorDrawing.self,from:badMarks)
            // Detail errors are repaired locally instead of refusing the whole
            // drawing (eb084e5): marks that are not two separated points are
            // dropped, so the torso carries no embrace anchors.
            let dropped = try badHug.parts()
            check(dropped.first { $0.joint=="躯干" }?.embrace == nil && dropped.count == hugArt.count,
                  "collapsed torso contact marks are dropped, never used")
            // Orient the left actor toward the right and the right actor
            // toward the left, independently of the fixture's outer loop.
            let facingRight = left ? hugArt.map { $0.lookingLeft() } : hugArt
            var hug = Project(name:"Four-arm contact")
            hug.duration = 3;hug.fps = 24;hug.canvasWidth = 1920;hug.canvasHeight = 1080
            let h0 = try DirectorStage.install(.drawing(facingRight),name:"拥抱甲",index:0,original:Project(),into:&hug)
            let h1 = try DirectorStage.install(.drawing(facingRight.map { $0.lookingLeft() }),name:"拥抱乙",index:1,original:Project(),into:&hug)
            for f in 0...48 {
                let t = Double(f)/24,u = Double(f)/48
                DirectorStage.act(h0,"拥抱",0,46,u,t,&hug)
                DirectorStage.act(h1,"拥抱",1,54,u,t,&hug)
            }
            let hugBefore = hug
            let core = Rect(minX:10,minY:10,maxX:30,maxY:30)
            check(abs(DirectorStage.torsoPenetration(Vec2(0,20),Vec2(40,20),in:core)-20)<1e-9 &&
                  DirectorStage.torsoPenetration(Vec2(0,10),Vec2(40,10),in:core)==0 &&
                  DirectorStage.torsoPenetration(Vec2(0,0),Vec2(5,5),in:core)==0,
                  "segment clipping measures deep crossing, not tangency")
            let route = DirectorStage.chooseEmbraceRoute(shoulder:.zero,restWrist:Vec2(0,80),
                contact:Vec2(70,0),palm:10,upper:40,lower:40,restYaw:0,preferredYaw:0,
                bend:1,straight:true,core:Rect(minX:15,minY:10,maxX:45,maxY:35),
                amounts:[0,1])
            check(route?.bend == -1,"straight rest chain switches elbow side to avoid foreign torso")
            let blocked = DirectorStage.chooseEmbraceRoute(shoulder:.zero,restWrist:Vec2(0,80),
                contact:Vec2(70,0),palm:10,upper:40,lower:40,restYaw:0,preferredYaw:0,
                bend:1,straight:true,core:Rect(minX:-100,minY:-100,maxX:100,maxY:100),
                amounts:[0,1])
            check(blocked==nil,"unavoidable core crossing rejects all candidate routes")
            // Same grid, union not double-counting the painter's layers,
            // disjoint masks, mirrored negative coordinates and curves.
            func rectangleInk(_ x:Double,_ y:Double) -> VectorShape {
                VectorShape(fillHex:"#123456",commands:[.move(Vec2(x,y)),.line(Vec2(x+16,y)),
                    .line(Vec2(x+16,y+16)),.line(Vec2(x,y+16)),.close])
            }
            let rectA = rectangleInk(0,0),rectB = rectangleInk(8,0)
            let maskA = DirectorStage.embraceInkMask(VectorArt(shapes:[rectA]))!
            let maskB = DirectorStage.embraceInkMask(VectorArt(shapes:[rectB]))!
            check(maskA.count==16 && maskA.intersection(maskB).count==8 &&
                  DirectorStage.embraceInkMask(VectorArt(shapes:[rectA,rectB]))?.count==24,
                  "projected fill cells count overlap and painter union")
            check(DirectorStage.embraceInkMask(VectorArt(shapes:[rectangleInk(-16,-16)]))?.count==16,
                  "negative grid coordinates preserve coverage")
            let curve = VectorShape(fillHex:"#123456",commands:[.move(.zero),.quad(control:Vec2(8,16),to:Vec2(16,0)),.close])
            check((DirectorStage.embraceInkMask(VectorArt(shapes:[curve]))?.count ?? 0)>0,
                  "quadratic fill contributes sampled silhouette")
            var invalidInk = rectA
            invalidInk.opacity = 0.5
            check(DirectorStage.embraceInkMask(VectorArt(shapes:[invalidInk]))==nil,
                  "unsupported alpha cannot masquerade as a solid fill")
            let reportA = DirectorStage.EmbraceInkAudit(samples:32,meanArms:20,meanCore:10,peakCombined:40,peakTime:1)
            let reportB = DirectorStage.EmbraceInkAudit(samples:32,meanArms:10,meanCore:11,peakCombined:39,peakTime:1)
            check(!reportB.noWorse(than:reportA),"lower arm overlap cannot hide greater torso overlap")
            // Crossings, parallel clearance and collinear contact exercise
            // the same finite-radius proxy used by the route optimizer.
            check(DirectorStage.armSegmentDistance(Vec2(0,0),Vec2(10,10),Vec2(0,10),Vec2(10,0))==0 &&
                  DirectorStage.armSegmentDistance(.zero,Vec2(10,0),Vec2(0,5),Vec2(10,5))==5 &&
                  DirectorStage.armSegmentDistance(.zero,Vec2(10,0),Vec2(5,0),Vec2(15,0))==0,
                  "segment distance handles crossing, clearance and collinear overlap")
            func proxy(_ y:Double) -> DirectorStage.EmbraceArmProxy {
                .init(shoulder:Vec2(0,y),elbow:Vec2(10,y),wrist:Vec2(20,y),radius:3)
            }
            let pathSet = [[[proxy(0)],[proxy(-20)]],[[proxy(0)]],[[proxy(100)]],[[proxy(200)]]]
            let combo = try DirectorStage.bestEmbraceCombination(pathSet)
            check(combo?.indices == [1,0,0,0] && combo?.selected==0 && (combo?.baseline ?? 0)>0,
                  "joint route search prefers a nonintersecting complete combination")
            let noSearch = try DirectorStage.bestEmbraceCombination(pathSet,optimize:false)
            check(noSearch?.indices == [0,0,0,0] && noSearch?.searched==false &&
                  noSearch?.baseline==noSearch?.selected,"bounded baseline mode reports no optimization")
            var independent = hugBefore, oldAudit:DirectorStage.EmbraceAvoidanceReport?
            let independentOK = try DirectorStage.lockDrawnEmbrace([h0,h1],cut:0..<49,in:&independent,
                optimizeArms:false,onAudit:{ oldAudit = $0 })
            var jointAudit:DirectorStage.EmbraceAvoidanceReport?
            let hugged = try DirectorStage.lockDrawnEmbrace([h0,h1],cut:0..<49,in:&hug,onAudit:{ jointAudit = $0 })
            check(hugged && independentOK,"four native palm chains meet four authored torso targets")
            if let oldAudit,let jointAudit {
                check(jointAudit.searched && abs(oldAudit.actual-jointAudit.baseline)<1e-5 &&
                      jointAudit.actual<=oldAudit.actual+1e-5,"evaluated joint score cannot worsen independent routes")
            } else { check(false,"missing evaluated clearance receipts") }
            let baselineInk = try DirectorStage.auditEmbraceInk([h0,h1],cut:0..<49,in:independent)
            let jointInk = try DirectorStage.auditEmbraceInk([h0,h1],cut:0..<49,in:hug)
            check(baselineInk?.samples==32 && jointInk?.samples==32,"native deformed contours measured on the shared sample grid")
            var finalHug = hugBefore
            let quality = try DirectorStage.lockDrawnEmbraceWithInk([h0,h1],cut:0..<49,in:&finalHug)
            check(quality != nil && finalHug.layers==hugBefore.layers,"quality selection preserves original layer tracks")
            if let baselineInk,let final = quality?.ink {
                check(final.noWorse(than:baselineInk),"selected silhouette metrics cannot worsen verified baseline")
            } else { check(false,"missing actual contour measurements") }
            let hugTimes = try DirectorStage.drawnWalkSampleTimes(0..<49,in:hug,shutter:true)
            for t in hugTimes where t>=0.7 && t<=1.3 {
                let pose = Pose(project:hug,time:t),rigs = [h0,h1]
                for (i,rig) in rigs.enumerated() {
                    let target = rigs[1-i]
                    let body = hug.layers[target.joints["躯干"]!]
                    let m = pose.layerTransform[body.id]!
                    for (slot,label) in ["近臂","远臂"].enumerated() {
                        let arm = hug.layers[rig.joints[label]!],palm = hug.bone(arm.boundBoneIDs.last!)!
                        let hand = pose.layerTransform[arm.id]!.apply(pose.boneTail(palm))
                        check(hand.distance(to:m.apply(target.embraceMarks[slot]))<1e-5,"actual four separate torso contacts")
                        let corners = [Vec2(body.bounds.minX,body.bounds.minY),Vec2(body.bounds.maxX,body.bounds.maxY)]
                        let foreign = Rect.bounding(points:corners.map { m.apply($0) })
                        let inner = foreign.insetBy(foreign.width*0.15,foreign.height*0.15)
                        let chain = rig.drawnLimbs[label]!,placement = pose.layerTransform[arm.id]!
                        let shoulder = placement.apply(pose.boneHead(hug.bones[chain[0]]))
                        let elbow = placement.apply(pose.boneHead(hug.bones[chain[1]]))
                        let wrist = placement.apply(pose.boneHead(palm))
                        // Independent dense sampling along both native bone
                        // segments, not the solver's clipping routine.
                        let probes = (0...128).flatMap { n in
                            [shoulder.lerp(elbow,Double(n)/128),elbow.lerp(wrist,Double(n)/128)]
                        }
                        check(!probes.contains { v in v.x>inner.minX+1e-6 && v.x<inner.maxX-1e-6 &&
                              v.y>inner.minY+1e-6 && v.y<inner.maxY-1e-6 },"native upper and lower arm avoid foreign torso core")
                    }
                }
            }
            check(hug.layers==hugBefore.layers && hug.camera==hugBefore.camera,"embrace preserves actor placement and camera")
            let hugRead = try ProjectFile.decode(JSONEncoder().encode(hug))
            check(hugRead==hug,"four-arm tracks reopen")
            var failedHug = hugBefore,missing = h1
            missing.drawnLimbs["远臂"] = nil
            let failedHugOK = try DirectorStage.lockDrawnEmbrace([h0,missing],cut:0..<49,in:&failedHug)
            check(!failedHugOK && failedHug==hugBefore,"missing fourth arm leaves the whole candidate unchanged")
            // Two independent actors reaching one authored contact. The
            // test uses closer stage placement than the public storyboard
            // minimum to exercise both successful and impossible geometry.
            var pair = Project(name:"Native handshake")
            pair.duration = 3; pair.fps = 24
            pair.canvasWidth = 1920; pair.canvasHeight = 1080
            let p0 = try DirectorStage.install(.drawing(full),name:"甲",index:0,original:Project(),into:&pair)
            let p1 = try DirectorStage.install(.drawing(full.map { $0.lookingLeft() }),name:"乙",index:1,original:Project(),into:&pair)
            for f in 0...48 {
                let t = Double(f)/24,u = Double(f)/48
                DirectorStage.act(p0,"握手",0,45,u,t,&pair)
                DirectorStage.act(p1,"握手",1,55,u,t,&pair)
            }
            let pairBefore = pair
            let paired = try DirectorStage.lockDrawnHandshake([p0,p1],cut:0..<49,in:&pair)
            check(paired,"two native palm chains can meet")
            let times = try DirectorStage.drawnWalkSampleTimes(0..<49,in:pair,shutter:true)
            var holdPoint:Vec2?
            for t in times where t>=0.7 && t<=1.3 {
                let pose = Pose(project:pair,time:t)
                let hand0 = pair.layers[p0.joints["近臂"]!],hand1 = pair.layers[p1.joints["近臂"]!]
                let h0 = pose.layerTransform[hand0.id]!.apply(pose.boneTail(pair.bone(hand0.boundBoneIDs.last!)!))
                let h1 = pose.layerTransform[hand1.id]!.apply(pose.boneTail(pair.bone(hand1.boundBoneIDs.last!)!))
                if let mark = holdPoint { check(h0.distance(to:mark)<1e-5,"fixed common hand mark") }
                else { holdPoint = h0 }
                check(h0.distance(to:h1)<1e-5,"two evaluated palm endpoints coincide")
            }
            check(pair.layers == pairBefore.layers && pair.camera == pairBefore.camera,
                  "handshake changes bone rotation channels only")
            let pairRead = try ProjectFile.decode(JSONEncoder().encode(pair))
            check(pairRead == pair,"handshake tracks reopen")
            var impossiblePair = pairBefore
            for f in 0...48 { impossiblePair.layers[p1.base].anim.x.setKey(time:Double(f)/24,value:1600,easing:.linear) }
            let untouchedPair = impossiblePair
            let failedPair = try DirectorStage.lockDrawnHandshake([p0,p1],cut:0..<49,in:&impossiblePair)
            check(!failedPair && impossiblePair == untouchedPair,"unreachable handshake rolls back both actors")
            let sharedReachPoint = DirectorStage.sharedHandPoint(.zero,Vec2(100,0),innerA:5,outerA:60,innerB:10,outerB:70)
            check(sharedReachPoint == Vec2(50,0),"analytic shared reach overlap")
            check(DirectorStage.sharedHandPoint(.zero,Vec2(200,0),innerA:5,outerA:60,innerB:10,outerB:70)==nil,
                  "disjoint hand reach rejected")
            // The shared rigid prop uses two distinct local side grips,
            // not two copies of an object or a coincident hand point.
            var lift = pairBefore
            // Use the actual public storyboard minimum (18% separation)
            // instead of the closer handshake-only test placement.
            for f in 0...48 {
                let t = Double(f)/24,u = Double(f)/48
                DirectorStage.act(p0,"共同抬举",0,41,u,t,&lift)
                DirectorStage.act(p1,"共同抬举",1,59,u,t,&lift)
            }
            let crate = PropFactory.makeLayer(name:"箱子",art:PropFactory.art("crate",colorHex:"#C99A63"),
                position:.zero,size:125,order:222,tags:["prop","director:shared-lift"])
            let crateIndex = lift.layers.count
            lift.layers.append(crate)
            let liftBefore = lift
            let lifted = try DirectorStage.lockDrawnHandshake([p0,p1],cut:0..<49,in:&lift,sharedProp:crateIndex)
            check(lifted,"paired native arms lift one rigid crate")
            let lifts = try DirectorStage.drawnWalkSampleTimes(0..<49,in:lift,shutter:true)
            var highest = Double.infinity, lowest = -Double.infinity
            for t in lifts where t>=0.7 && t<=1.3 {
                let pose = Pose(project:lift,time:t)
                let box = lift.layers[crateIndex], m = pose.layerTransform[box.id]!
                let a = lift.layers[p0.joints["近臂"]!], b = lift.layers[p1.joints["近臂"]!]
                let gripA = pose.layerTransform[a.id]!.apply(pose.boneTail(lift.bone(a.boundBoneIDs.last!)!))
                let gripB = pose.layerTransform[b.id]!.apply(pose.boneTail(lift.bone(b.boundBoneIDs.last!)!))
                check(gripA.distance(to:m.apply(Vec2(box.bounds.minX,box.bounds.center.y)))<1e-5 &&
                      gripB.distance(to:m.apply(Vec2(box.bounds.maxX,box.bounds.center.y)))<1e-5 &&
                      abs(gripA.distance(to:gripB)-box.bounds.width)<1e-5,"two distinct rigid crate contacts at each held ray")
                let y = m.apply(box.pivot).y
                highest = min(highest,y); lowest = max(lowest,y)
            }
            check(lowest-highest>20 && lowest-highest<=24+1e-6,"actual rigid prop rises then returns")
            check(Array(lift.layers.dropLast()) == Array(liftBefore.layers.dropLast()) &&
                  lift.camera == liftBefore.camera,"shared lift preserves other layer and camera tracks")
            let liftRead = try ProjectFile.decode(JSONEncoder().encode(lift))
            check(liftRead == lift,"shared prop and native keys reopen")

            var pushing = liftBefore
            let pushed = try DirectorStage.lockDrawnHandshake([p0,p1],cut:0..<49,in:&pushing,sharedProp:crateIndex,pushPull:true)
            check(pushed,"paired native arms perform a symmetric crate stroke")
            let pushTimes = try DirectorStage.drawnWalkSampleTimes(0..<49,in:pushing,shutter:true)
            let pushedBox = pushing.layers[crateIndex]
            let origin = Pose(project:pushing,time:0).layerTransform[pushedBox.id]!.apply(pushedBox.pivot)
            var minX = origin.x,maxX = origin.x
            for t in pushTimes {
                let pose = Pose(project:pushing,time:t),m = pose.layerTransform[pushedBox.id]!
                let centre = m.apply(pushedBox.pivot)
                minX = min(minX,centre.x); maxX = max(maxX,centre.x)
                check(abs(centre.y-origin.y)<1e-5 && abs(m.a-1)<1e-7 && abs(m.d-1)<1e-7 &&
                      abs(m.b)<1e-7 && abs(m.c)<1e-7,"horizontal rigid stroke, no lift or deformation")
                if t<0.7 || t>1.3 { check(centre.distance(to:origin)<1e-5,"crate stationary without grip") }
                else {
                    for (i,rig) in [p0,p1].enumerated() {
                        let arm = pushing.layers[rig.joints["近臂"]!]
                        let palm = pushing.bone(arm.boundBoneIDs.last!)!
                        let grip = Vec2(i==0 ? pushedBox.bounds.minX : pushedBox.bounds.maxX,pushedBox.bounds.center.y)
                        check(pose.layerTransform[arm.id]!.apply(pose.boneTail(palm)).distance(to:m.apply(grip))<1e-5,
                              "both palms stay on their actual side grips")
                    }
                }
            }
            check(maxX-origin.x>=3 && origin.x-minX>=3 &&
                  maxX-origin.x<=24+1e-6 && origin.x-minX<=24+1e-6,"measurable bounded bidirectional stroke")
            check(Array(pushing.layers.dropLast()) == Array(liftBefore.layers.dropLast()) &&
                  pushing.camera == liftBefore.camera,"push-pull preserves all actor layer tracks and camera")
            let pushRead = try ProjectFile.decode(JSONEncoder().encode(pushing))
            check(pushRead==pushing,"push-pull native keys reopen")
            var shortPush = liftBefore
            let shortOK = try DirectorStage.lockDrawnHandshake([p0,p1],cut:0..<24,in:&shortPush,sharedProp:crateIndex,pushPull:true)
            check(!shortOK && shortPush==liftBefore,"short push-pull is atomic")
            check(DirectorStage.sharedPushPullTarget(.zero,Vec2(116,0),innerA:5,outerA:60,innerB:5,outerB:60)==nil,
                  "insufficient reach margin rejects push-pull")
            if let target = DirectorStage.sharedPushPullTarget(.zero,Vec2(80,0),innerA:8,outerA:65,innerB:10,outerB:60) {
                for step in 0...100 {
                    let delta = DirectorStage.sharedPushPullOffset(Double(step)/100,stroke:target.stroke)
                    let centre = target.point+delta
                    check((8...65).contains(centre.length) &&
                          (10...60).contains(centre.distance(to:Vec2(80,0))),"whole stroke remains reachable")
                }
            } else { check(false,"missing feasible stroke") }
            var badLift = liftBefore
            for f in 0...48 { badLift.layers[p1.base].anim.x.setKey(time:Double(f)/24,value:1600,easing:.linear) }
            let unmodified = badLift
            let badLiftResult = try DirectorStage.lockDrawnHandshake([p0,p1],cut:0..<49,in:&badLift,sharedProp:crateIndex)
            check(!badLiftResult && badLift == unmodified,"failed shared lift preserves both actors and crate")
            // Exercise the same shot repair called by the film compiler.
            // Give both legs verified ankle/toe landmarks, not a guessed sole.
            var walkingPieces = articulated
            let nearLegIndex = walkingPieces.firstIndex { $0["part"] as? String == "近腿" }!
            walkingPieces[nearLegIndex]["limb"] = [-40*sign,-100,-48*sign,-30,-5*sign,-10]
            json["pieces"] = walkingPieces
            let walkingData = try JSONSerialization.data(withJSONObject:json)
            let walkingArt = try JSONDecoder().decode(DirectorDrawing.self,from:walkingData).parts()
            var walking = Project(name:"Native foot lock")
            walking.duration = 3; walking.fps = 24
            let walker = try DirectorStage.install(.drawing(walkingArt),name:"行走",index:actorIndex,original:Project(),into:&walking)
            let direction = Double(sign)
            for frame in 0...48 {
                let u = Double(frame)/48, q = u*u*(3-2*u)
                DirectorStage.act(walker,"前行",actorIndex,50+direction*5*q,u,Double(frame)/24,&walking,travel:direction*96)
            }
            // Build both full three-bone leg rigs and one shared crate;
            // keep a copy to verify rollback of all six contact chains.
            var transport = Project(name:"Native shared carry")
            transport.duration = 3; transport.fps = 24
            transport.canvasWidth = 1920; transport.canvasHeight = 1080
            let c0 = try DirectorStage.install(.drawing(walkingArt),name:"搬运甲",index:0,original:Project(),into:&transport)
            let c1 = try DirectorStage.install(.drawing(walkingArt.map { $0.lookingLeft() }),name:"搬运乙",index:1,original:Project(),into:&transport)
            for frame in 0...48 {
                let u = Double(frame)/48,q = DirectorStage.sharedCarryProgress(u)
                DirectorStage.act(c0,"共同搬运",0,41+direction*5*q,u,Double(frame)/24,&transport,travel:direction*96)
                DirectorStage.act(c1,"共同搬运",1,59+direction*5*q,u,Double(frame)/24,&transport,travel:direction*96)
            }
            let cargo = PropFactory.makeLayer(name:"箱子",art:PropFactory.art("crate",colorHex:"#C99A63"),
                position:.zero,size:125,order:222,tags:["prop","director:shared-lift"])
            let cargoIndex = transport.layers.count
            transport.layers.append(cargo)
            let transportBefore = transport
            let transported = try DirectorStage.lockDrawnCarry([c0,c1],cut:0..<49,sharedProp:cargoIndex,in:&transport)
            check(transported,"four native legs and two palms verified in one shared carry")
            let carrySamples = try DirectorStage.drawnWalkSampleTimes(0..<49,in:transport,shutter:true)
            let initialPose = Pose(project:transport,time:0)
            let initialCargo = initialPose.layerTransform[cargo.id]!.apply(cargo.pivot)
            let finalCargo = Pose(project:transport,time:2).layerTransform[cargo.id]!.apply(cargo.pivot)
            check(abs(finalCargo.x-initialCargo.x-direction*96)<1e-5 && abs(finalCargo.y-initialCargo.y)<1e-5,
                  "one rigid crate translated by the full formation distance")
            for t in carrySamples {
                let pose = Pose(project:transport,time:t),m = pose.layerTransform[cargo.id]!
                for (i,rig) in [c0,c1].enumerated() {
                    let q = (transport.layers[rig.base].anim.x.value(at:t)-transport.layers[rig.base].anim.x.value(at:0))/(direction*96)
                    let near = q<0.5
                    let leg = transport.layers[rig.joints[near ? "近腿" : "远腿"]!]
                    let toe = transport.bone(leg.boundBoneIDs.last!)!
                    let mark = initialPose.layerTransform[leg.id]!.apply(initialPose.boneTail(toe))+Vec2(near ? 0 : direction*96,0)
                    check(pose.layerTransform[leg.id]!.apply(pose.boneTail(toe)).distance(to:mark)<1e-5,
                          "both actors maintain independent fixed stance marks")
                    if t>=0.7 && t<=1.3 {
                        let hand = transport.layers[rig.joints["近臂"]!]
                        let palm = transport.bone(hand.boundBoneIDs.last!)!
                        let grip = Vec2(i==0 ? cargo.bounds.minX : cargo.bounds.maxX,cargo.bounds.center.y)
                        check(pose.layerTransform[hand.id]!.apply(pose.boneTail(palm)).distance(to:m.apply(grip))<1e-5,
                              "both palms remain on the moving crate")
                    }
                }
            }
            let transportedRead = try ProjectFile.decode(JSONEncoder().encode(transport))
            check(transportedRead == transport,"shared carry reopens")
            var rejectedTransport = transportBefore
            // The second actor has no valid foot chain; the first may
            // already have solved successfully, but neither may be committed.
            var invalidRig = c1
            invalidRig.drawnLimbs["远腿"] = nil
            let carryFailed = try DirectorStage.lockDrawnCarry([c0,invalidRig],cut:0..<49,sharedProp:cargoIndex,in:&rejectedTransport)
            check(!carryFailed && rejectedTransport == transportBefore,"atomic rollback after a second actor failure")
            // Unequal shot lengths and distances share one action
            // envelope, one prop and a stationary one-frame cut gap.
            var across = Project(name:"Shared carry across camera cut")
            across.duration = 5; across.fps = 24
            across.canvasWidth = 1920; across.canvasHeight = 1080
            across.markers = [Marker(time:2,name:"2 · 双人",colorHex:"#FAB956")]
            let crossA = try DirectorStage.install(.drawing(walkingArt),name:"甲",index:0,original:Project(),into:&across)
            let crossB = try DirectorStage.install(.drawing(walkingArt.map { $0.lookingLeft() }),name:"乙",index:1,original:Project(),into:&across)
            let seam = 48, stop = 108
            for frame in 0..<stop {
                let t = Double(frame)/24, second = frame>=seam
                let phase = DirectorStage.sharedCarryPhase(t,first:0,last:Double(stop-1)/24,seam:2)
                let progress = DirectorStage.sharedCarryShotProgress(phase,second:second)
                let dx = direction*(second ? 2+3*progress : 2*progress)
                DirectorStage.act(crossA,"共同搬运",0,41+dx,phase,t,&across,travel:direction*96)
                DirectorStage.act(crossB,"共同搬运",1,59+dx,phase,t,&across,travel:direction*96)
                across.camera.zoom.setKey(time:t,value:second ? 1.25 : 1,easing:.segmentStep)
            }
            let crossBox = PropFactory.makeLayer(name:"同一箱子",art:PropFactory.art("crate",colorHex:"#C99A63"),
                position:.zero,size:125,order:222,tags:["prop","director:shared-lift"])
            let crossIndex = across.layers.count
            across.layers.append(crossBox)
            let acrossBefore = across
            let acrossOK = try DirectorStage.lockDrawnCarry([crossA,crossB],cut:0..<stop,sharedProp:crossIndex,in:&across,seam:seam)
            check(acrossOK,"one paired carry across two different camera shots")
            let seamTimes = [Double(seam-1)/24,(Double(seam)-0.5)/24,2.0.nextDown,2.0]
            var seamMarks:[Vec2]?
            for t in seamTimes {
                let pose = Pose(project:across,time:t),m = pose.layerTransform[crossBox.id]!
                var marks = [m.apply(crossBox.pivot)]
                for (i,rig) in [crossA,crossB].enumerated() {
                    let part = across.layers[rig.joints["近臂"]!]
                    let palm = across.bone(part.boundBoneIDs.last!)!
                    let hand = pose.layerTransform[part.id]!.apply(pose.boneTail(palm))
                    let grip = Vec2(i==0 ? crossBox.bounds.minX : crossBox.bounds.maxX,crossBox.bounds.center.y)
                    check(hand.distance(to:m.apply(grip))<1e-5,"both grips stay attached at cut")
                    marks.append(hand)
                    for label in ["近腿","远腿"] {
                        let leg = across.layers[rig.joints[label]!],toe = across.bone(leg.boundBoneIDs.last!)!
                        marks.append(pose.layerTransform[leg.id]!.apply(pose.boneTail(toe)))
                    }
                }
                if let old = seamMarks {
                    check(zip(old,marks).allSatisfy { $0.distance(to:$1)<1e-5 },"no contact reset or prop jump at cut")
                } else { seamMarks = marks }
            }
            check(across.camera == acrossBefore.camera &&
                  across.layers.filter { $0.tags.contains("director:shared-lift") }.count==1,
                  "camera cut preserved, single prop identity")
            let acrossRead = try ProjectFile.decode(JSONEncoder().encode(across))
            check(acrossRead == across,"cross-cut carry reopens")
            var invalidAcross = acrossBefore
            let rejectedAcross = try DirectorStage.lockDrawnCarry([crossA,crossB],cut:0..<stop,sharedProp:crossIndex,in:&invalidAcross,seam:30)
            check(!rejectedAcross && invalidAcross == acrossBefore,"short incoming/outgoing cut rolls back")

            let baseline = walking
            let locked = try DirectorStage.lockDrawnWalk(walker,cut:0..<49,in:&walking)
            check(locked,"eligible original dual-leg shot accepts a common reachable root height")
            let start = Pose(project:walking,time:0)
            let base = baseline.layers[walker.base]
            let nearPart = walking.layers[walker.joints["近腿"]!],farPart = walking.layers[walker.joints["远腿"]!]
            let nearToe = walking.bone(nearPart.boundBoneIDs.last!)!,farToe = walking.bone(farPart.boundBoneIDs.last!)!
            let markNear = start.layerTransform[nearPart.id]!.apply(start.boneTail(nearToe))
            let markFar = start.layerTransform[farPart.id]!.apply(start.boneTail(farToe))+Vec2(direction*96,0)
            for frame in 0...48 {
                let t = Double(frame)/24, pose = Pose(project:walking,time:t)
                check(walking.layers[walker.base].anim.x.value(at:t) == base.anim.x.value(at:t),
                      "root travel timing preserved")
                let part = frame<24 ? nearPart : farPart, toe = frame<24 ? nearToe : farToe
                let mark = frame<24 ? markNear : markFar
                check(pose.layerTransform[part.id]!.apply(pose.boneTail(toe)).distance(to:mark)<1e-5,
                      "independent fixed stance mark at each output frame")
            }
            let loadedWalk = try ProjectFile.decode(JSONEncoder().encode(walking))
            check(loadedWalk == walking,"locked shot native tracks reopen")
            // Independent oracle for the default sine shutter (not the
            // scheduling helper used by the implementation).
            var dense = baseline
            let denseOK = try DirectorStage.lockDrawnWalk(walker,cut:0..<49,in:&dense,shutter:true)
            check(denseOK,"same reachable walk locks at shutter and half-frame times")
            var rays = Set<Double>()
            for f in 0...48 {
                let t = Double(f)/24
                rays.insert(t)
                if f<48 { rays.insert((Double(f)+0.5)/24) }
                for i in 0..<4 {
                    let u = (Double(i)+0.5)/4
                    let ray = t+(acos(1-2*u)/Double.pi-0.5)/48
                    rays.insert(max(0,min(2,ray)))
                }
            }
            let actualTimes = try DirectorStage.drawnWalkSampleTimes(0..<49,in:baseline,shutter:true)
            check(actualTimes.count == rays.count &&
                  zip(actualTimes,rays.sorted()).allSatisfy { abs($0-$1)<1e-10 },
                  "actual renderer schedule equals independent shutter oracle")
            let denseBase = dense.layers[walker.base]
            for t in rays.sorted() {
                let pose = Pose(project:dense,time:t)
                let fraction = (base.anim.x.value(at:t)-base.anim.x.value(at:0))/(direction*96)
                let nearStance = fraction<0.5
                let part = nearStance ? nearPart : farPart, toe = nearStance ? nearToe : farToe
                let target = nearStance ? markNear : markFar
                check(denseBase.anim.x.value(at:t)==base.anim.x.value(at:t) &&
                      pose.layerTransform[part.id]!.apply(pose.boneTail(toe)).distance(to:target)<1e-5,
                      "independent world foot mark at sine shutter or half frame")
            }
            check(denseBase.anim.y.keys.count>walking.layers[walker.base].anim.y.keys.count &&
                  denseBase.anim.y.keys.allSatisfy { (0...2).contains($0.time) },
                  "additional native keys stay inside the shot")
            let denseRead = try ProjectFile.decode(JSONEncoder().encode(dense))
            check(denseRead == dense,"dense shutter keys reopen")
            var impossible = baseline
            impossible.layers[walker.base].anim.x.setKey(time:1,value:5000,easing:.linear)
            let unchanged = impossible
            let rejected = try DirectorStage.lockDrawnWalk(walker,cut:0..<49,in:&impossible)
            check(!rejected && impossible == unchanged,"unreachable/nonmonotone trial never changes the baseline")
            let rejectedDense = try DirectorStage.lockDrawnWalk(walker,cut:0..<49,in:&impossible,shutter:true)
            check(!rejectedDense && impossible == unchanged,"failed dense trial also leaves baseline intact")
            var wholeJSON = json
            wholeJSON["pieces"] = articulated
            let articulatedWhole = try JSONDecoder().decode(DirectorDrawing.self,
                from: try JSONSerialization.data(withJSONObject: wholeJSON)).parts()
            let articulatedLimbs = articulatedWhole.filter { $0.limb != nil }.map(\.joint)
            for invalidLimb in [[40*sign,-100,240*sign,-520],[25*sign,-171,55*sign,-20],[40*sign,-100,25*sign,-171],[1,2],
                                [40*sign,-100,55*sign,-20,55*sign,-20],
                                [40*sign,-100,55*sign,-20,240*sign,0],
                                [40*sign,-100,55*sign,-20,40*sign,-100],
                                [40*sign,-100,55*sign,-20,95*sign]] {
                articulated[0]["limb"] = invalidLimb
                json["pieces"] = articulated
                let bad = try JSONSerialization.data(withJSONObject:json)
                let plain = try JSONDecoder().decode(DirectorDrawing.self,from:bad)
                let voice = try JSONDecoder().decode(Drawing.self,from:bad)
                // A limb the model got wrong stays rigid, or keeps the two
                // joints that are valid, instead of refusing the actor
                // (eb084e5); a performance that needs the missing joint is
                // left out of its shot once the board is settled against the
                // finished artwork. The wrong landmark itself is never used.
                let limbName = articulated[0]["part"] as? String
                let kept = try plain.parts(), spoken = try voice.checked().parts
                let limbs = [kept, spoken].map { $0.first { $0.joint == limbName }?.limb }
                let others = articulatedLimbs.filter { $0 != limbName }
                func limbsOf(_ parts: [DirectorPart]) -> String {
                    parts.map { $0.joint + ":" + ($0.limb.map { "h\($0.hinge) t\($0.tip) e\($0.end.map { "\($0)" } ?? "-")" } ?? "rigid") }.joined(separator: " ")
                }
                check(kept.count == spoken.count && limbs.count == 2 && limbs.allSatisfy { $0?.end == nil } &&
                      limbs[0]?.hinge == limbs[1]?.hinge && limbs[0]?.tip == limbs[1]?.tip &&
                      others.allSatisfy { name in kept.first { $0.joint == name }?.limb != nil },
                      "invalid landmark chain leaves that limb rigid or two-jointed in both routes: \(invalidLimb) name \(limbName) others \(others) limbs \(limbs.map { $0 == nil ? "rigid" : "h\($0!.hinge) t\($0!.tip) e\(String(describing: $0!.end))" }) kept \(limbsOf(kept)) whole \(limbsOf(articulatedWhole))")
            }
            // Still within the allowed stage, but well outside the far leg.
            pieces[0]["x"] = left ? -240 : 240
            pieces[0]["y"] = -520
            json["pieces"] = pieces
            let malformed = try JSONSerialization.data(withJSONObject:json)
            let invalid = try JSONDecoder().decode(DirectorDrawing.self,from:malformed)
            let invalidSpeaking = try JSONDecoder().decode(Drawing.self,from:malformed)
            check((try? invalid.parts()) == nil && (try? invalidSpeaking.checked()) == nil,
                  "both drawing routes reject off-part pivots before building an editable actor")
        }
        for hint:Any? in [nil,"bad",[6,1],[0,0],[1,Int.max],[5,2],[2,1,1]] {
            let value = try JSONDecoder().decode(Drawing.self,from:Fixture.drawing(left:false,guide:hint)).checked()
            check(value.guide == nil && value.parts.first { $0.joint == "头" }?.art.shapes.count == 17 &&
                  value.poses.map(\.count) == [1,1,2,3],"bad eye hint does not corrupt or discard legacy artwork")
        }
        let vm = AppModel()
        func configure(_ model:AppModel) {
            FilmFixture.reset(); MiMoOfflineProtocol.reset()
            model.plannerKind = .cloud
            model.cloudBaseURL = "https://example.invalid/drawn-acting"
        }
        configure(vm)
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_DRAWN_DIALOGUE_EXPORT"], !path.isEmpty {
            if FileManager.default.fileExists(atPath:path), !(try FileManager.default.contentsOfDirectory(atPath:path)).isEmpty {
                throw DirectionFailure("请选择空白样片目录。")
            }
            vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
        let calls = FilmFixture.calls
        check(vm.commits == 1 && calls.count == 5 && calls.filter { $0.contains("faceInk") }.count == 2 &&
              calls.allSatisfy { body in !Fixture.lines.contains(where:body.contains) } && MiMoOfflineProtocol.calls == 0 &&
              vm.filmAgent.steps.contains("原画口型 2 位 · 可编辑眼眉 2 位") &&
              (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
              "board + two intercepted drawings, no spoken text, charge or stock substitution: \(vm.notes) \(vm.filmAgent.steps)")
        let p = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        if harbor {
            check(vm.filmAgent.steps.contains(where:{ $0.contains("灯塔湾电影布景") }) &&
                  p.layers.filter { $0.tags.contains("cinema-harbor") }.count == 7,
                  "explicit cinematic setting is available through the same controller")
            let proof = try StandaloneSVG.encode(p,time:2)
            print("PASS paragraph cinema set: \(proof.count) bytes per SVG, \(p.layers.count) editable layers")
        } else {
            check(!p.layers.contains(where:{ $0.tags.contains("cinema-harbor") }),"default composition unchanged")
        }
        let clips = p.audioArrangement?.fileClips ?? []
        check(p == vm.project && clips.count == 4 && p.markersList.count == 6 &&
              p.layers.filter { $0.tags.contains("film-mouth-expression") }.count == 8 &&
              p.layers.filter { $0.tags.contains("mouth") }.count == 2,
              "reopen with eight point tracks, two switches and four separately editable takes")
        var selected = Array(repeating:[Int](repeating:0,count:288),count:2)
        for (i,slot) in slots.enumerated() {
            let clip = clips[i]
            check(clip.source.displayName == "本机"+slot.actor!+"台词 · 镜\(i+2)" &&
                  abs(clip.start*24-Double(slot.frames.lowerBound)) < 1e-7,"editable take ID with shot and speaker")
            let wav = ProjectStore.audioDirectory.appendingPathComponent(clip.source.fileName)
            let pcm = VoiceSamples.readWAV(wav,sampleRate:48_000)!
            var envelope = AudioEnvelope(sampleCount:slot.frames.count*2000,sampleRate:48_000,fps:24)!
            for (j,x) in pcm.enumerated() { envelope.add(power:Double(x)*Double(x),at:j) }
            selected[i%2].replaceSubrange(slot.frames,with:AudioEnvelope.levels(envelope.rms(smoothing:true)))
        }
        let widths = [[1.0,0.86,1,1.15,1,1],[1.0,1,0.64,1,1.15,1]]
        for (i,name) in Fixture.cast.enumerated() {
            let original = try JSONDecoder().decode(Drawing.self,from:Fixture.drawing(left:i==1)).checked()
            let face = p.layers.first { $0.name == name+" · 面部" }!
            let parts = face.childIDs.compactMap { p.layer($0) }
            if let head = parts.first,let id = head.boundBoneIDs.first,let mouth = parts.last {
                let ink = Array(parts.prefix(3))+mouth.childIDs.compactMap { p.layer($0) }
                check(ink.allSatisfy { $0.boundBoneIDs == [id] && $0.bindingMode == .rigid } &&
                      p.bone(id)?.tags.contains("director:part:头") == true,
                      "head, eyes, brows and every mouth exposure share the same native head bone")
            } else { check(false,"drawn speaking actor lost native head binding") }
            check(parts.count == 4 && parts.map(\.name) == ["头","眼神","眉毛","口型"].map { name+" · "+$0 } &&
                  parts.prefix(3).compactMap(\.art).flatMap(\.shapes) == original.parts.first { $0.joint == "头" }!.art.shapes,
                  "exact eye, glint, brow and remaining head ink, in original paint order")
            let eye = parts[1], brow = parts[2], mouth = parts[3]
            check(eye.anim.scaleY.keys.contains { $0.value < 0.6 } &&
                  brow.anim.y.keys.contains { $0.value < 0 } && mouth.childIDs.count == 4,
                  "an independently editable brow beat and eye squint")
            for (level,id) in mouth.childIDs.enumerated() {
                let cel = p.layer(id)!, base = cel.art!, bank = cel.pointAnimation!
                check(base.shapes == original.poses[level] && bank.keys.count == 6 && bank.keys.allSatisfy(\.hold) &&
                      Set(bank.keys.map(\.positions)).count == 3,"no flattening, extra mouth, recolouring or substitution")
                for (k,cut) in cuts.enumerated() {
                    let time = Double(cut.lowerBound)/24
                    let art = cel.vectorArt(at:time)!
                    let ratio = Rect.bounding(points:bank.keys[k].positions).width / Rect.bounding(points:bank.keys[0].positions).width
                    check(abs(ratio-widths[i][k]) < 1e-7 && art.pointTopology == base.pointTopology &&
                          (widths[i][k] != 1 || art == base) &&
                          cel.vectorArt(at:(Double(cut.upperBound)-0.1)/24) == art,
                          "held, cast-specific contours with no cut interpolation at actor \(i) cel \(level) shot \(k)")
                }
            }
            for f in 0..<288 {
                let pose = Pose(project:p,time:p.frameClock.seconds(f))
                check(pose.activeSwitchChild(mouth)?.id == mouth.childIDs[selected[i][f]],"dry voice controls exposure \(f) actor \(i)")
            }
        }
        try await preserveImportedFace(control,configure:configure)
        print("PASS drawn dialogue · intercepted board + 2 original drawings, 4 private takes, 576 switch samples, 48 held point keys, independent eyes/brows; mixed import preserved and missing rig rejected")
    }


    private static func preserveImportedFace(_ prompt:String,configure:@MainActor (AppModel)->Void) async throws {
        guard let brief = DirectorRequest.agentFilmBrief(prompt) else { throw DirectionFailure("Agent route") }
        let drawing = try JSONDecoder().decode(DirectorDrawing.Speaking.self,
            from:DrawnVoiceFixture.drawing(left:false)).checked()
        var source = Project(name:"private artist")
        source.duration = 12; source.fps = 24
        let rig = try DirectorStage.install(.drawing(drawing.parts),name:"私人角色",index:0,original:Project(),into:&source)
        let actor = source.layers[rig.base].id
        let id = try FilmAgentStory.prepareSpeaker("私人角色",drawnMouths:drawing.poses,in:&source)
        let cel = source.layerIndex(source.layer(id)!.childIDs[0])!
        try source.layers[cel].keyPoint(.init(shape:0,command:0,role:.anchor),to:Vec2(44,-369),at:0)
        let expected = source.layers[cel]
        let mixed = AppModel()
        configure(mixed)
        let reference = DirectorStage.vector("本机参考布景",[.init(fillHex:"#482663",
            commands:Shapes.rect(Rect(minX:0,minY:0,maxX:1920,maxY:1080)))],-800)
        await mixed.runConversationFilm(.init(brief:brief),
            assets:.init(source:source,actorIDs:[actor],backdropCount:1,decorate:{ p,_ in p.layers.append(reference); return [] }),
            protocolClass:FilmFixture.self)
        let retained = mixed.project.layers.first { $0.name.hasSuffix(expected.name) }
        check(mixed.commits == 1 && FilmFixture.calls.count == 3 &&
              FilmFixture.calls.allSatisfy { !$0.contains("私人角色") && !$0.contains("private artist") } &&
              retained?.art == expected.art && retained?.pointAnimation?.keys.map(\.positions) == expected.pointAnimation?.keys.map(\.positions) &&
              mixed.project.layers.filter { $0.tags.contains("film-mouth-expression") }.count == 4 &&
              mixed.project.layers.filter { $0.tags.contains("film-eyes") }.count == 1 &&
              mixed.project.layer(reference.id) == reference &&
              !mixed.project.layers.contains { $0.tags.contains("cinema-harbor") } &&
              !mixed.filmAgent.steps.contains { $0.contains("灯塔湾电影布景") },
              "preserve a supplied reference backdrop and imported mouth in cinema mode: \(mixed.notes)")
        source.layers[source.layerIndex(id)!].tags.removeAll { $0 == "mouth" }
        let blocked = AppModel(), before = blocked.project
        configure(blocked)
        await blocked.runConversationFilm(.init(brief:brief),assets:.init(source:source,actorIDs:[actor]),protocolClass:FilmFixture.self)
        check(blocked.commits == 0 && blocked.project == before && blocked.optionsUsed == nil &&
              blocked.filmAgent.failure?.contains("口型") == true && MiMoOfflineProtocol.calls == 0,
              "no guessed jaw, external speech call or replacement for an unsupported imported rig")
    }
}

/// Only intercepted replies opt into the optional field. The original
/// dialogue, outlines, actor names and budgets remain unchanged.
enum DrawnTrailFixture {
    static func data(left:Bool,tail:Bool = false,three:Bool = true,flex:Int = 60,
                     edit:((inout [String:Any])->Void)? = nil) throws -> Data {
        let original = DrawnVoiceFixture.drawing(left:left)
        var json = try JSONSerialization.jsonObject(with:original) as! [String:Any]
        var pieces = json["pieces"] as! [[String:Any]]
        let i = pieces.firstIndex { $0["part"] as? String == "衣带" }!
        let sign = left ? -1 : 1
        let points = three ? [-90*sign,-306,-137*sign,-294,-186*sign,-303] : [-105*sign,-300,-186*sign,-303]
        if tail { pieces[i]["part"] = "尾" }
        pieces[i]["trail"] = ["points":points,"flex":flex] as [String:Any]
        edit?(&pieces[i])
        json["pieces"] = pieces
        return try JSONSerialization.data(withJSONObject:json)
    }
}

extension FilmAgentTests {
    static func drawnTrailChecks() async throws {
        for left in [false,true] {
            let sign = left ? -1.0 : 1.0
            for three in [false,true] {
                let flex = three ? 100 : 1
                let data = try DrawnTrailFixture.data(left:left,tail:!three,three:three,flex:flex)
                let parts = try JSONDecoder().decode(DirectorDrawing.self,from:data).parts()
                let speaking = try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:data).checked()
                let label = three ? "衣带" : "尾"
                guard let part = parts.first(where:{ $0.joint == label }),let strip = part.trail else {
                    throw DirectionFailure("missing flexible strip")
                }
                check(part.limb == nil && strip.flex == flex && speaking.poses.count == 4 &&
                      speaking.parts.first(where:{ $0.joint == label })?.trail?.flex == flex &&
                      part.lookingLeft().trail?.chain.hinge == Vec2(-strip.chain.hinge.x,strip.chain.hinge.y),
                      "both routes retain strip landmarks and mirror without reclassifying anatomy")
                var p = Project(name:"柔性原画"); p.duration = 2; p.fps = 24
                let actor = left ? 1 : 0
                let rig = try DirectorStage.install(.drawing(parts),name:"林舟",index:actor,original:Project(),into:&p)
                let layerIndex = rig.joints[label]!, layer = p.layers[layerIndex]
                let chain = rig.drawnTrails[label]!.bones
                check(rig.drawnLimbs[label] == nil && layer.art == part.art && layer.bindingMode == .smooth &&
                      chain.count == (three ? 3 : 2) && chain.map { p.bones[$0].id } == layer.boundBoneIDs,
                      "authored smooth strip has an isolated ordered palette")
                let rest = Pose(project:p,time:0)
                let end = p.bones[chain.last!]
                check(rest.restHead(p.bones[chain[0]]).distance(to:part.pivot)<1e-7 &&
                      rest.restTail(end).distance(to:Vec2(-186*sign,-303))<1e-7 &&
                      !end.tags.contains("director:hand") && !end.tags.contains("director:foot"),
                      "strip lands on supplied tip and never acquires a contact tag")
                guard let initial = VectorPointPose(layer:layer,pose:rest) else { throw DirectionFailure("no strip ink") }
                var bent = p
                bent.bones[chain.last!].anim.rotation.setKey(time:1,value:25,easing:.linear)
                guard let after = VectorPointPose(layer:layer,pose:Pose(project:bent,time:1)) else {
                    throw DirectionFailure("no bent strip ink")
                }
                let positions = PointEditing.points(in:part.art).map(\.position)
                check(zip(PointEditing.points(in:initial.posed).map(\.position),positions).allSatisfy { $0.distance(to:$1)<1e-7 } &&
                      zip(PointEditing.points(in:after.posed).map(\.position),positions).contains { $0.distance(to:$1)>1 },
                      "exact neutral contours and independently editable tip deformation")
                for f in 0...24 {
                    let t = Double(f)/24
                    DirectorStage.act(rig,"静候",actor,50,t,t,&p)
                    var sum = 0.0
                    for (j,id) in chain.enumerated() {
                        sum += p.bones[id].anim.rotation.value(at:t)
                        let wanted = sign*(three ? 10.0 : 19.0)*sin(6*t-0.55*Double(j)*Double(flex)/100)
                        check(abs(sum-wanted)<1e-8,"bounded phase lag with no double rotation")
                    }
                }
                try ProjectFile.validate(p)
                let read = try ProjectFile.decode(JSONEncoder().encode(p))
                let notes = try DirectorStage.trailNotes(parts,root:read.layers[rig.base],index:actor,in:read)
                check(read == p && notes.count == 1 && notes[0].contains("每段 25 个旋转键"),"native trail survives reopen")
                var damaged = read
                damaged.layers[layerIndex].weightOverrides = nil
                check((try? DirectorStage.trailNotes(parts,root:read.layers[rig.base],index:actor,in:damaged)) == nil,
                      "no receipt for an unweighted layer")
                damaged = read
                damaged.bones[chain.last!].length += 1
                check((try? DirectorStage.trailNotes(parts,root:read.layers[rig.base],index:actor,in:damaged)) == nil,
                      "native tip must still reach the artist's endpoint")
                var stale = parts
                let slot = stale.firstIndex(where:{ $0.joint == label })!
                stale[slot] = part.withTrail(.init(chain:strip.chain,flex:101))
                var untouched = read
                let failed = try? DirectorStage.install(.drawing(stale),name:"错误",index:2,original:Project(),into:&untouched)
                check(failed == nil && untouched == read,"invalid native strip fails before adding shadow or bones")
            }
        }
        let malformed:[[String:Any]] = [
            ["points":[-100,-305,-182,-303],"flex":0],
            ["points":[-100,-305,-182,-303],"flex":101],
            ["points":[-100,-305,-182],"flex":60],
            ["points":[-38,-327,-182,-303],"flex":60],
            ["points":[-100,-305,-38,-327],"flex":60],
            ["points":[-100,-305,-230,-303],"flex":60],
            ["points":[-100,-305,-182,-303],"flex":"60"]
        ]
        var bad = try malformed.map { hint in try DrawnTrailFixture.data(left:false) { $0["trail"] = hint } }
        bad.append(try DrawnTrailFixture.data(left:false) { $0["part"] = "饰物" })
        bad.append(try DrawnTrailFixture.data(left:false) { $0["limb"] = [-100,-305,-182,-303] })
        bad.append(try DrawnTrailFixture.data(left:false) { $0["embrace"] = [-100,-305,-182,-303] })
        for (n,data) in bad.enumerated() {
            // A strip that cannot bend stays rigid and a wrong key is ignored
            // (eb084e5) instead of refusing the actor, so nothing malformed
            // reaches the editable actor.
            let ordinary = try? JSONDecoder().decode(DirectorDrawing.self,from:data).parts()
            let speaking = try? JSONDecoder().decode(DirectorDrawing.Speaking.self,from:data).checked().parts
            func trails(_ parts: [DirectorPart]) -> [String] {
                parts.compactMap { part in part.trail.map { "\(part.joint) flex \($0.flex)" } }
            }
            func sound(_ parts: [DirectorPart]) -> Bool {
                parts.allSatisfy { part in
                    part.trail.map { (1...100).contains($0.flex) && $0.chain.valid(from: part.pivot, in: part.art.bounds) } ?? true
                }
            }
            // Hints with no usable chain or a renamed strip leave the strip
            // rigid. A numeric string flex reads as its number.
            let rigid = [0,1,2,3,5,7].contains(n)
            check(ordinary != nil && speaking != nil && ordinary!.count == speaking!.count &&
                  sound(ordinary!) && sound(speaking!) && trails(ordinary!) == trails(speaking!) &&
                  (!rigid || trails(ordinary!).isEmpty),
                  "invalid strip metadata never reaches an editable actor in either route (\(n) ordinary \(trails(ordinary ?? [])) speaking \(trails(speaking ?? [])) parts \(ordinary?.count ?? -1)/\(speaking?.count ?? -1))")
        }
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        let vm = AppModel()
        vm.plannerKind = .cloud
        vm.cloudBaseURL = "https://example.invalid/drawn-acting-trail"
        let brief = DirectorRequest.agentFilmBrief(DrawnVoiceFixture.prompt)!
        await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
        let calls = FilmFixture.calls
        let artCalls = calls.filter { $0.contains("pieces") && $0.contains("trail") && $0.contains("flex") }
        check(vm.commits == 1 && calls.count == 5 && artCalls.count == 2 &&
              calls.allSatisfy { body in !DrawnVoiceFixture.lines.contains(where:body.contains) } &&
              vm.filmAgent.steps.filter { $0.contains("衣带 · 3 段柔性骨链 · 柔度 60") }.count == 2,
              "two intercepted drawing requests, two verified native trails, no dialogue disclosure: \(vm.filmAgent.steps)")
        let published = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let tips = published.bones.filter { $0.tags.contains("director:trail:tip") }
        let board = try FilmAgentStory.VoicePlan.parse(brief).paced(DrawnVoiceFixture.board)
        check(tips.count == 2 && tips.allSatisfy { tip in
            board.cuts(12).dropLast().allSatisfy { cut in
                tip.anim.rotation.keys.contains { $0.time == Double(cut.upperBound-1)/24 && $0.easing == .segmentStep }
            }
        },"outgoing tip keys hold across all hard cuts")
        print("PASS model-drawn flexible strips · ordinary/speaking, two/three bones, mirror, cut holds and native readback")
    }
}

enum DrawnPupilFixture {
    static func data(left:Bool, count:Any? = 2) throws -> Data {
        let original = DrawnVoiceFixture.drawing(left:left)
        var json = try JSONSerialization.jsonObject(with:original) as! [String:Any]
        var pieces = json["pieces"] as! [[String:Any]]
        let i = pieces.firstIndex { $0["part"] as? String == "头" }!
        var paths = pieces[i]["paths"] as! [String]
        let s = left ? -1 : 1
        paths[paths.count-4] = "FFF5DF M \(35*s) -415 Q \(35*s) -429 \(57*s) -429 Q \(79*s) -429 \(79*s) -415 Q \(79*s) -401 \(57*s) -401 Q \(35*s) -401 \(35*s) -415 Z"
        paths[paths.count-3] = "15283B M \(52*s) -416 C \(52*s) -423 \(62*s) -423 \(62*s) -416 C \(63*s) -407 \(51*s) -407 \(52*s) -416 Z"
        paths[paths.count-2] = "FFFFEC M \(57*s) -417 L \(59*s) -420 L \(61*s) -417 Z"
        pieces[i]["paths"] = paths
        json["pieces"] = pieces
        json["pupilInk"] = count
        return try JSONSerialization.data(withJSONObject:json)
    }
}

extension FilmAgentTests {
    static func drawnPupilChecks() async throws {
        typealias Drawing = DirectorDrawing.Speaking
        for hint:Any? in [nil,"bad",0,-1,4,Int.max] {
            let data = try DrawnPupilFixture.data(left:false,count:hint)
            let original = try JSONDecoder().decode(Drawing.self,from:data).checked()
            check(original.guide?.eyes == 4 && original.guide?.pupilInk == nil,
                  "a broken pupil hint retains legacy eye and brows")
        }
        let white = "FFEEAA M 0 -30 L 30 -30 L 30 0 L 0 0 Z"
        let good = "112233 M 10 -15 C 10 -20 20 -20 20 -15 L 10 -10 Z"
        func travel(_ socket:String,_ pupil:String) -> Drawing.PupilTravel? {
            let eye = DirectorPart("眼",0,0,socket+"\n"+pupil).art
            return Drawing.PupilTravel(art:eye,count:1)
        }
        check(travel(white,good) != nil &&
              travel(white,good.replacingOccurrences(of:"10 -20",with:"-1 -20")) == nil &&
              travel("FFEEAA M 0 -30 L 30 -30 L 15 -15 L 30 0 L 0 0 Z",good) == nil &&
              travel("FFEEAA M 0 -30 L 30 0 L 30 -30 L 0 0 Z",good) == nil &&
              travel("FFEEAA M 0 -30 Q 15 -3 30 -30 L 30 0 L 0 0 Z",good) == nil,
              "reject protruding controls, concavity, bow tie and inward curve, not just a bad box")
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        let vm = AppModel()
        vm.plannerKind = .cloud
        vm.cloudBaseURL = "https://example.invalid/drawn-acting-pupil"
        let prompt = DrawnVoiceFixture.prompt.replacingOccurrences(of:"担心地",with:"抬眼地")
            .replacingOccurrences(of:"惊喜地",with:"垂眼地")
        let brief = DirectorRequest.agentFilmBrief(prompt)!
        await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
        let calls = FilmFixture.calls
        check(vm.commits == 1 && calls.count == 5 && calls.filter { $0.contains("pupilInk") }.count == 2 &&
              calls.allSatisfy { body in !DrawnVoiceFixture.lines.contains(where:body.contains) } &&
              vm.filmAgent.steps.filter { $0.contains("瞳孔视线 · 18 个节点关键帧") }.count == 2,
              "two guided model drawings, local acting, no extra prompt: \(vm.filmAgent.steps)")
        let p = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let board = try FilmAgentStory.VoicePlan.parse(brief).paced(DrawnVoiceFixture.board)
        let cuts = board.cuts(12)
        for (actor,name) in DrawnVoiceFixture.cast.enumerated() {
            let eye = p.layers.first { $0.name == name+" · 眼神" }!
            let art = eye.art!, points = PointEditing.points(in:art)
            let track = eye.pointAnimation!
            let radius = Drawing.PupilTravel(art:art,count:2)!.radius
            let head = p.layers.first { $0.name == name+" · 头" }!
            check(eye.tags.contains("film-pupil") && eye.boundBoneIDs == head.boundBoneIDs &&
                  eye.boundBoneIDs.count == 1 && eye.anim.scaleY.keys.contains { $0.value < 0.6 } &&
                  p == vm.project,"pupil and blink stay on the same editable rigid eye after reopening")
            let sign = actor == 0 ? 1.0 : -1.0
            for (k,cut) in cuts.enumerated() {
                let base = p.frameClock.seconds(cut.lowerBound), end = p.frameClock.seconds(cut.upperBound-1)
                check(eye.vectorArt(at:base) == art && eye.vectorArt(at:end) == art,"neutral cut boundary")
                let time = p.frameClock.seconds(cut.lowerBound+2)
                let positions = track.positions(at:time)!
                let delta = positions.last!-points.last!.position
                if k == actor+1 { check((delta-Vec2(0,-sign*radius)).length < 1e-7,"external up/down cue") }
                if k == 2-actor { check((delta-Vec2(sign*radius*0.73,0)).length < 1e-7,"listener attends to partner") }
                for f in cut {
                    let t = p.frameClock.seconds(f)+0.5/24
                    let sample = PointEditing.points(in:eye.vectorArt(at:t)!)
                    let shift = sample.last!.position-points.last!.position
                    check(shift.length <= radius+1e-7 && zip(sample,points).allSatisfy { a,b in
                        let expected = b.ref.shape < 2 ? Vec2.zero : shift
                        return (a.position-b.position-expected).length < 1e-7
                    },"white and outline fixed, every moving anchor, cubic handle and glint translated together")
                }
            }
        }
    }
}
