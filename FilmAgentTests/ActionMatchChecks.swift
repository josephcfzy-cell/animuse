import Foundation

extension FilmAgentTests {
    static func actionMatchChecks() async throws {
        let brief = "剧情成片：8秒，【暮色竹林】固定机位小狐狸拿着星星向右走，小兔点头。固定机位小狐狸拿着星星挥手。动作接切【灯塔湾】，固定机位小狐狸拿着星星继续挥手。固定机位小兔点头。【暮色竹林】固定机位小狐狸拿着星星向左走。固定机位小兔挥手。"
        let regular = brief.replacingOccurrences(of:"动作接切【",with:"【")
        let script = try StockStory.script(brief,actorIDs:[],hasBackdrop:false)
        let board = script.board, cuts = board.cuts(8)
        let places = try FilmAgentStory.locations(brief,board:board)
        let stage = try FilmSceneContinuity.plan(board,brief:brief,places:places)
        let pair = try FilmActionMatch.pairs(board,brief:brief,seconds:8,staging:stage)
        check(pair.count == 1 && pair.first?.incoming == 2 && pair.first?.actor == 0 && pair.first?.gesture == .wave &&
              pair.first?.start == cuts[1].lowerBound && pair.first?.last == cuts[2].upperBound-1,
              "one named performance clock spans both intended shots")
        func rejects(_ phrase:String,_ proposal:DirectorBoard = board) -> Bool {
            do { _ = try FilmActionMatch.pairs(proposal,brief:phrase,seconds:8,staging:stage); return false }
            catch is DirectionFailure { return true }
            catch { return false }
        }
        var dishonest = board
        dishonest.shots[2].beat = "动作接切【灯塔湾】，小狐狸继续挥手"
        let noConsent = try FilmActionMatch.pairs(dishonest,brief:regular,seconds:8,staging:stage)
        check(noConsent.isEmpty &&
              !FilmActionMatch.hasRequest("剧情成片：小狐狸说：“动作接切，继续挥手！”"),
              "a model-generated title or quoted words cannot enable action match")
        check(rejects(brief.replacingOccurrences(of:"继续挥手",with:"继续点头")) &&
              rejects(brief.replacingOccurrences(of:"小狐狸拿着星星继续挥手",with:"小兔继续挥手")) &&
              rejects(brief.replacingOccurrences(of:"继续挥手",with:"向左走并挥手")),
              "different gesture, performer and moving gesture refused")
        check(rejects(brief.replacingOccurrences(of:"8秒，【暮色竹林】",with:"8秒，动作接切【暮色竹林】")),
                  "cannot connect a nonexistent previous shot even with a leading duration request")
        var moving = stage
        moving[2] = .init(start:[34,84],end:[55,84],recalled:nil,matchCamera:false,limited:false)
        do { _ = try FilmActionMatch.pairs(board,brief:brief,seconds:8,staging:moving); fatalError("moving match") }
        catch let e as DirectionFailure { check(e.message.contains("原地"),"do not silently stop or teleport a staged actor") }
        var foreign = script.sources
        foreign[0] = .branch(UUID())
        do {
            _ = try StockStory.compile(board,brief:brief,seconds:8,sources:foreign,original:Project())
            fatalError("accepted retiming of an imported role")
        } catch let e as DirectionFailure {
            check(e.message.contains("不会改造已导入的绑定"),"existing imported ancestry is not retimed to fit the gesture")
        }

        let proof = AppModel()
        proof.plannerKind = .cloud
        proof.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        // Offline installs were removed upstream (5c10e5e); the scripted
        // storyboard turn feeds the same production pipeline.
        FilmFixture.reset(boards:[script.board]); MiMoOfflineProtocol.reset()
        if let folder = ProcessInfo.processInfo.environment["ANIMUSE_ACTION_MATCH_EXPORT"] {
            proof.outputFolder = URL(fileURLWithPath:folder,isDirectory:true)
        }
        await proof.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
        // board + review + two scenery turns (暮色竹林/灯塔湾) + the star prop
        // + two drawings
        check(proof.commits == 1 && FilmFixture.calls.count == 7 && MiMoOfflineProtocol.calls == 0 &&
              proof.filmAgent.steps.contains("镜 2→3 · 小狐狸 · 挥手动作接切") &&
              (proof.outputFolder == nil || proof.filmAgent.outputURL != nil && proof.filmAgent.failure == nil),
              "native offline conversation runner generates editable project (calls \(FilmFixture.calls.count)): \(proof.notes) \(proof.filmAgent.steps)")
        let saved = proof.project
        let pack = ProjectStore.audioDirectory.appendingPathComponent("film-action-match.animuse-pack")
        try ProjectPack.save(saved,audioURL:ProjectStore.audioDirectory.appendingPathComponent(saved.audio!.fileName),
                             to:pack,sourceDirectory:ProjectStore.audioDirectory)
        let p = try ProjectPack.loadSources(Data(contentsOf:pack)).project
        check(p == saved && p.markersList.count == 6 && p.audioArrangement?.isPublished(in:p) == true,
              "preserved separate native actors, scene spans, keyframes and audio")
        // The scripted turn draws every actor of this film with the plain rig
        // (no leg chains, no articulated arm); the unmatched reference compile
        // gets the same rig, so an untouched performance compares track by track.
        let plain: [DirectorStage.Source] = try board.cast.map {
            .drawing(try StockStory.drawing($0.name, legChains: false, armChain: false))
        }
        let standard = try StockStory.compile(board,brief:regular,seconds:8,sources:plain,original:Project())
        func same(_ a:Track,_ b:Track) -> Bool {
            a.defaultValue == b.defaultValue && a.isDiscrete == b.isDiscrete && a.keys.count == b.keys.count &&
            zip(a.keys,b.keys).allSatisfy { $0.time == $1.time && $0.value == $1.value && $0.easing == $1.easing }
        }
        check(same(p.camera.x,standard.camera.x) && same(p.camera.y,standard.camera.y) &&
              same(p.camera.zoom,standard.camera.zoom),"exact authored camera keys, no blending or widening")
        for name in ["小兔","小兔 · 近臂","小兔 · 近腿","小兔 · 远腿"] {
            let a = p.layers.first { $0.name == name }!.anim, b = standard.layers.first { $0.name == name }!.anim
            let channels = [(a.x,b.x),(a.y,b.y),(a.rotation,b.rotation),(a.scaleX,b.scaleX),(a.scaleY,b.scaleY),(a.opacity,b.opacity)]
            check(channels.allSatisfy { same($0.0,$0.1) },"unaffected performance keys on \(name)")
        }
        let arm = p.layers.first { $0.name == "小狐狸 · 近臂" }!
        let oldArm = standard.layers.first { $0.name == arm.name }!
        let star = p.layers.first { $0.tags.contains("film-prop:star") }!
        let oldStar = standard.layers.first { $0.tags.contains("film-prop:star") }!
        check(p.layers.filter { $0.tags.contains("film-prop:star") }.count == 1,"one owned prop remains in the active grip")
        let at = cuts[2].lowerBound, first = cuts[1].lowerBound, last = cuts[2].upperBound-1
        func time(_ f:Int)->Double { Double(f)/24 }
        func held(_ scene:Project,_ object:Layer,_ f:Int)->Vec2 {
            Pose(project:scene,time:time(f)).layerTransform[object.id]!.apply(object.pivot)
        }
        // Independently derive the arm trajectory on a single shared time
        // base, not FilmActionMatch.Pair.phase or the original clock per shot.
        for f in first...last {
            let f32 = Double(f-first)/Double(last-first)
            let pulse = sin(Double.pi*f32)
            let expected = 9*pulse-min(1,2.5*pulse*pulse)*(119+17*sin(6*Double.pi*f32))
            check(abs(arm.anim.rotation.value(at:time(f))-expected) < 1e-9,"shared phase at frame \(f)")
            let q = Pose(project:p,time:time(f))
            let tip = Vec2(arm.bounds.center.x,arm.bounds.maxY+22)
            check(q.layerTransform[arm.id]!.apply(tip).distance(to:held(p,star,f)) < 1e-6,"actual hand contact at frame \(f)")
        }
        check(abs(oldArm.anim.rotation.value(at:time(at-1))) < 1e-9 &&
              abs(oldArm.anim.rotation.value(at:time(at))) < 1e-9 &&
              arm.anim.rotation.value(at:time(at-1)) < -75 && arm.anim.rotation.value(at:time(at)) < -75,
              "no reset to rest at the cut; unmarked original is unchanged")
        check(held(p,star,at).distance(to:held(p,star,at-1)) < 30 &&
              held(p,star,at).distance(to:held(standard,oldStar,at)) > 170,
              "small ongoing physical motion instead of opting back into the idle pose")
        for (gesture,extra) in [
            ("点头",{ (u:Double,p:Double) in p*p*(8-7*cos(4*Double.pi*u)) }),
            ("摇头",{ (u:Double,p:Double) in p*p*sin(6*Double.pi*u)*13 }),
            ("鞠躬",{ (_:Double,p:Double) in 4.8*p*p })
        ] {
            let text = brief.replacingOccurrences(of:"挥手",with:gesture)
            let other = try StockStory.script(text,actorIDs:[],hasBackdrop:false)
            let c = other.board.cuts(8)
            let rendered = try StockStory.compile(other.board,brief:text,seconds:8,sources:other.sources,original:Project())
            let neck = rendered.layers.first { $0.name == "小狐狸 · 头" }!
            for f in [c[2].lowerBound-1,c[2].lowerBound] {
                let u = Double(f-c[1].lowerBound)/Double(c[2].upperBound-1-c[1].lowerBound)
                let pulse = sin(Double.pi*u)
                check(abs(neck.anim.rotation.value(at:time(f))-(-3*pulse+extra(u,pulse))) < 1e-9,
                      "\(gesture) spans the cut on the same gesture clock")
            }
        }
        var close = board
        close.shots[2].lens = "主角"
        close.shots[2].beat = "小狐狸特写，继续挥手"
        let keepClose = try StockStory.compile(close,brief:brief,seconds:8,sources:script.sources,original:Project())
        let plainClose = try StockStory.compile(close,brief:regular,seconds:8,sources:script.sources,original:Project())
        check(keepClose.camera.zoom.value(at:time(at)) > 1.8 && same(keepClose.camera.zoom,plainClose.camera.zoom) &&
              same(keepClose.camera.x,plainClose.camera.x) && same(keepClose.camera.y,plainClose.camera.y),
              "an explicit changed close-up is retained, not replaced by an action close-up heuristic")
        let responsive = brief.replacingOccurrences(of:"小狐狸拿着星星继续挥手。",with:"小狐狸拿着星星继续挥手，小兔点头。")
        let responsiveScript = try StockStory.script(responsive,actorIDs:[],hasBackdrop:false)
        let responsiveCuts = responsiveScript.board.cuts(8)
        let withReaction = try StockStory.compile(responsiveScript.board,brief:responsive,seconds:8,sources:responsiveScript.sources,original:Project())
        let withoutMatch = try StockStory.compile(responsiveScript.board,brief:responsive.replacingOccurrences(of:"动作接切【",with:"【"),
                                                      seconds:8,sources:responsiveScript.sources,original:Project())
        let reply = withReaction.layers.first { $0.name == "小兔 · 头" }!.anim.rotation
        let independent = withoutMatch.layers.first { $0.name == "小兔 · 头" }!.anim.rotation
        check(same(reply,independent) && abs(reply.value(at:time(responsiveCuts[2].lowerBound+responsiveCuts[2].count/2))) > 0.1,
              "a reaction on the destination shot stays active and exactly unchanged")
        let unclear = responsive.replacingOccurrences(of:"小狐狸拿着星星挥手。",with:"小狐狸拿着星星挥手，小兔点头。")
        let unclearScript = try StockStory.script(unclear,actorIDs:[],hasBackdrop:false)
        check((try? StockStory.compile(unclearScript.board,brief:unclear,seconds:8,sources:unclearScript.sources,original:Project())) == nil,
              "two possible matched gestures remain ambiguous; never choose a performer silently")

        // Same native plan with a mocked cloud director. A wrong adjacent
        // gesture is corrected before either drawing request is made.
        let nod = brief.replacingOccurrences(of:"挥手",with:"点头")
        let desired = try StockStory.script(nod,actorIDs:[],hasBackdrop:false).board
        var wrong = desired
        wrong.shots[2].moves[0] = "摇头"
        FilmFixture.reset(boards:[wrong,desired])
        let cloud = AppModel()
        cloud.plannerKind = .cloud
        cloud.cloudProvider = .anthropic
        cloud.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        cloud.cloudModel = "glm-5.4"
        await cloud.runConversationFilm(.init(brief:nod),protocolClass:FilmFixture.self)
        let sent = FilmFixture.calls
        // The pipeline now also reviews the storyboard, draws the named sets
        // and the prop (5c10e5e, b08279a); an actor drawing is a request that
        // carries pieces but no set or prop label. Both come last.
        let drawings = sent.indices.filter { sent[$0].contains("pieces") && !sent[$0].contains("Location: ") }
        let kinds = sent.map { ($0.contains("Location: ") ? "set" : $0.contains("Object: ") ? "prop" :
                                $0.contains("continuity editor") ? "review" : $0.contains("pieces") ? "drawing" : "board") }
        check(cloud.commits == 1 && sent.count == 8 && drawings == [sent.count - 2, sent.count - 1] &&
              sent[0].contains("same named actor and stationary gesture") && !sent[0].contains("pieces") &&
              sent[1].contains("same named actor and stationary gesture") && !sent[1].contains("pieces") &&
              sent[2].contains("You are a continuity editor") &&
              sent[6].contains("小狐狸") && sent[7].contains("小兔") &&
              cloud.filmAgent.steps.contains("镜 2→3 · 小狐狸 · 点头动作接切"),
              "one mock storyboard repair then the two normal drawings (\(kinds)): \(cloud.notes) \(cloud.filmAgent.steps)")
        print("PASS six-shot action match · \(cuts.map(\.lowerBound)) · editable named gesture, contact and exact nonparticipant/camera goldens")
    }
}
