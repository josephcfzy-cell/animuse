import Foundation

extension FilmAgentTests {
    static func sceneContinuityChecks() async throws {
        let brief = "剧情成片：8秒，【暮色竹林】固定机位小狐狸拿着星星向右走。固定机位小狐狸拿着星星向左走。【灯塔湾】固定机位小狐狸拿着星星向右走。固定机位小兔点头。切回【暮色竹林】，小狐狸拿着星星继续走。固定机位小狐狸转身向右走。"
        let old = brief.replacingOccurrences(of:"切回【",with:"【")
        let script = try FilmAgentStory.local(brief,actorIDs:[],hasBackdrop:false)
        let places = try FilmAgentStory.locations(brief,board:script.board)
        check(places == ["暮色竹林","暮色竹林","灯塔湾","灯塔湾","暮色竹林","暮色竹林"],"six shots and an original scene return")
        let plan = try FilmSceneContinuity.plan(script.board,brief:brief,places:places)
        check(plan.map(\.start) == [[19,84],[34,84],[19,84],[34,84],[19,84],[12,84]] &&
              plan.map(\.end) == [[34,84],[19,84],[34,84],[34,84],[12,84],[22,84]],"stage plan math with carried negative direction and the explicit later reversal")
        check(plan[4].recalled == 1 && plan[4].matchCamera && plan[4].limited,"reuse original blocking and camera; restrict travel to physical stage")
        check(FilmSceneContinuity.requested(brief) && !FilmSceneContinuity.requested(old) &&
              !FilmSceneContinuity.requested("剧情成片：小狐狸说：“切回【暮色竹林】！”"),"opt in only from storyboard author, never quoted dialogue")
        let fakeReturn = old.replacingOccurrences(of:"【灯塔湾】",with:"切回【灯塔湾】")
        do { _ = try FilmSceneContinuity.plan(script.board,brief:fakeReturn,places:places); fatalError("returned without a prior visit") }
        catch let error as DirectionFailure { check(error.message.contains("未建立的场景"), "fail closed on a never-established location") }
        for text in ["剧情成片：切回【暮色竹林】，小狐狸继续走。",
                     "剧情成片：【暮色竹林】小狐狸点头。切回【灯塔湾】，小狐狸继续走。"] {
            let short = try FilmAgentStory.local(text,actorIDs:[],hasBackdrop:false).board
            let shortPlaces = try FilmAgentStory.locations(text,board:short)
            do { _ = try FilmSceneContinuity.plan(short,brief:text,places:shortPlaces); fatalError("short script hid bad recall behind added coverage") }
            catch let e as DirectionFailure { check(e.message.contains("未建立的场景"),"synthetic coverage cannot authorize a recall") }
        }
        var spoof = script.board
        spoof.shots[4].beat = "切回【暮色竹林】，全景接回原场。"
        let baseline = try FilmSceneContinuity.plan(spoof,brief:old,places:places)
        check(baseline[4].recalled == nil && baseline[4].start[0] == 34 && baseline[4].end[0] == 49,"do not trust a model's restatement or rewrite an ordinary return")
        let right = brief.replacingOccurrences(of:"继续走。",with:"向右走。")
        let authored = try FilmSceneContinuity.plan(script.board,brief:right,places:places)
        check(authored[4].end[0] == 34 && authored[4].start[0] == 19,"an explicit new direction wins")
        let reframed = brief.replacingOccurrences(of:"小狐狸拿着星星继续走",with:"固定机位，小狐狸拿着星星继续走")
        let manual = try FilmSceneContinuity.plan(script.board,brief:reframed,places:places)
        check(!manual[4].matchCamera && manual[4].recalled == 1 && manual[4].start == plan[4].start,"preserve an explicit return-camera choice")
        let proof = AppModel()
        proof.plannerKind = .cloud
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        if let folder = ProcessInfo.processInfo.environment["ANIMUSE_SCENE_RECALL_EXPORT"] {
            proof.outputFolder = URL(fileURLWithPath:folder,isDirectory:true)
        }
        await proof.runConversationFilm(.init(brief:brief,localOnly:true),protocolClass:FilmFixture.self)
        check(proof.commits == 1 && FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0 &&
              proof.filmAgent.steps.contains("镜 5 · 接回镜 2 的场景站位、起始机位") &&
              proof.filmAgent.steps.contains("镜 5 · 按场地余量缩短位移，保留演员间距") &&
              (proof.outputFolder == nil || proof.filmAgent.outputURL != nil && proof.filmAgent.failure == nil),
              "actual production re-establishes geography without remote calls: \(proof.notes) \(proof.filmAgent.steps)")
        let saved = proof.project
        let pack = ProjectStore.audioDirectory.appendingPathComponent("scene-recall-roundtrip.animuse-pack")
        let wav = ProjectStore.audioDirectory.appendingPathComponent(saved.audio!.fileName)
        try ProjectPack.save(saved,audioURL:wav,to:pack,sourceDirectory:ProjectStore.audioDirectory)
        let p = try ProjectPack.loadSources(Data(contentsOf:pack)).project
        check(p == saved && p.markersList.count == 6 && p.audioArrangement?.isPublished(in:p) == true,
              "native cameras, staging, and mix survive lossless project package reopening")
        let cuts = p.markersList.map { Int(($0.time*24).rounded()) }+[192]
        let fox = p.layers.first{$0.name == "小狐狸"}!
        let head = p.layers.first{$0.name == "小狐狸 · 头"}!
        let hand = p.layers.first{$0.name == "小狐狸 · 近臂"}!
        let stars = p.layers.filter{$0.tags.contains("film-prop:star")}
        check(stars.count == 1,"do not restore stale prop ownership or clone a held object on another visit")
        let star = stars[0]
        func pose(_ f:Int) -> Pose { Pose(project:p,time:Double(f)/24) }
        func x(_ sample:Pose) -> Double { sample.layerTransform[fox.id]!.apply(fox.pivot).x }
        func headSide(_ sample:Pose) -> Double {
            let matrix = sample.layerTransform[head.id]!
            return matrix.apply(Vec2(142,-359)).x-matrix.apply(Vec2(57,-389)).x
        }
        let ordinary = try DirectorStage.compile(script.board,brief:old,seconds:8,sources:script.sources,original:Project())
        let ordinaryFox = ordinary.layers.first{$0.name == "小狐狸"}!
        let untouchedRabbit = ordinary.layers.first{$0.name == "小兔"}!
        let recalledRabbit = p.layers.first{$0.name == "小兔"}!
        let a = untouchedRabbit.anim, b = recalledRabbit.anim
        func sameKeys(_ lhs:Track,_ rhs:Track) -> Bool {
            lhs.defaultValue == rhs.defaultValue && lhs.isDiscrete == rhs.isDiscrete &&
            lhs.keys.count == rhs.keys.count && zip(lhs.keys,rhs.keys).allSatisfy {
                $0.time == $1.time && $0.value == $1.value && $0.easing == $1.easing
            }
        }
        let channels = [(a.x,b.x),(a.y,b.y),(a.scaleX,b.scaleX),(a.scaleY,b.scaleY),
                        (a.rotation,b.rotation),(a.opacity,b.opacity),(a.switchIndex,b.switchIndex)]
        check(channels.allSatisfy { sameKeys($0.0,$0.1) },
              "nonparticipating actor world keys are unchanged, apart from per-project key identity")
        let legacy = Pose(project:ordinary,time:Double(cuts[4])/24)
        let normalCentre = legacy.layerTransform[ordinaryFox.id]!.apply(ordinaryFox.pivot)
        check(abs(normalCentre.x-652.8) < 1e-8 && legacy.camera.zoom == 1.25 &&
              legacy.camera.center.distance(to:Vec2(1132.8,560)) < 1e-8,
              "unmarked return preserves exact old world anchor and camera at the prior boundary")
        let nextLegacy = Pose(project:ordinary,time:Double(cuts[5]-1)/24)
        check(abs(nextLegacy.layerTransform[ordinaryFox.id]!.apply(ordinaryFox.pivot).x-940.8) < 1e-8 &&
              nextLegacy.camera.zoom == 1.25 &&
              nextLegacy.camera.center.distance(to:Vec2(1152,560)) < 1e-8,
              "unmarked return's final frame preserves its original composition")
        let departure = pose(cuts[2]-1), recall = pose(cuts[4]), other = pose(cuts[4]-1)
        check(abs(x(departure)-x(recall)) < 1e-8 && abs(x(other)-x(recall)) > 250 &&
              headSide(departure) < -65 && headSide(recall) < -65 && headSide(other) > 65,
              "resume the old world anchor and profile, not the adjacent scene's")
        check(departure.camera.center == recall.camera.center && departure.camera.zoom == recall.camera.zoom,
              "exact previous camera geography on the cut back")
        let scale = fox.anim.scaleX
        let cut = Double(cuts[4])/24
        check(scale.value(at:cut-1.0/48) > 0.9 && scale.value(at:cut) < -0.9,
              "no silhouette interpolation through zero width across the cut")
        for i in 0..<6 {
            for f in cuts[i]..<cuts[i+1] {
                let q = pose(f)
                let handTip = Vec2(hand.bounds.center.x,hand.bounds.maxY+22)
                check(q.layerTransform[star.id]!.apply(star.pivot).distance(to:q.layerTransform[hand.id]!.apply(handTip)) < 1e-6,
                      "owned prop remains glued to the authored grip at \(f)")
                let face = headSide(q)
                check(i == 1 || i == 4 ? face < -65 : face > 65,"signed true profile throughout shot \(i+1) frame \(f)")
            }
            check(abs(x(pose(cuts[i]))-19.2*Double(plan[i].start[0])) < 1e-6 &&
                  abs(x(pose(cuts[i+1]-1))-19.2*Double(plan[i].end[0])) < 1e-6,"actors agree with planned movement at both endpoints")
            let set = Set(p.layers.filter { pose(cuts[i]).isVisible($0) }.flatMap(\.tags).filter { $0.hasPrefix("film-set:") })
            check(set == ["film-set:"+places[i]],"old set is reused by identity")
        }
        print("PASS six-shot return · \(cuts) · actor anchors, hold-cut facing, camera match and one prop grip at all 192 frames")
    }
}
