import Foundation

extension FilmAgentTests {
    static func walkMatchChecks() async throws {
        // The removed stock route carried a prop past an onlooking second
        // cast member. The drawn walk exchange takes one original biped and
        // no prop, so the migrated briefs drop the star and the observer.
        let text = "剧情成片：8秒，【暮色竹林】固定机位小狐狸向右侧身走。行走接切，小狐狸继续向右侧身走，镜头横移。行走接切，固定机位小狐狸继续向右侧身走。固定机位小狐狸挥手。"
        let api = AppModel()
        api.plannerKind = .cloud
        FilmFixture.reset()
        await api.runConversationFilm(.init(brief:text,localOnly:true,requiresModelAPI:true),protocolClass:FilmFixture.self)
        check(api.commits == 0 && api.filmAgent.failure?.contains("已按仅本机要求停止") == true &&
              FilmFixture.calls.isEmpty, "a local-only walk request stops before any storyboard request")
        let ordinary = text.replacingOccurrences(of:"行走接切，",with:"")
        let opposite = "剧情成片：8秒，【暮色竹林】固定机位小狐狸向左侧身走。行走接切，固定机位小狐狸继续向左侧身走。固定机位小狐狸点头。固定机位小狐狸鞠躬。"
        var seamErrors = [Double]()
        // The removed stock plate held its soles to 1e-6 px; the toe lock of a
        // drawn walk is held to the same figure.
        let planted = 1e-6, skate = 1e-6
        var soleDrift = 0.0, slide = 0.0
        func make(_ story:String,movie:Bool = false) async throws -> (vm:AppModel,cuts:[Range<Int>]) {
            guard let brief = DirectorRequest.agentFilmBrief("Agent："+story) else { throw DirectionFailure("no film route") }
            let parsed = try FilmAgentStory.VoicePlan.parse(brief)
            let board = try StockStory.script(parsed.story,actorIDs:[],hasBackdrop:false).board
            let vm = AppModel()
            // The on-device stock walk route was removed upstream (5c10e5e);
            // the same storyboard now goes through the intercepted pipeline.
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            FilmFixture.reset(boards:[board]); MiMoOfflineProtocol.reset()
            if movie, let folder = ProcessInfo.processInfo.environment["ANIMUSE_WALK_MATCH_EXPORT"] {
                vm.outputFolder = URL(fileURLWithPath:folder,isDirectory:true)
            }
            await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
            // Board, semantic review, one set and the actor drawing.
            check(vm.commits == 1 && FilmFixture.calls.count == 4 && MiMoOfflineProtocol.calls == 0 &&
                  (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
                  "installed the continuous drawn walk through the storyboard turn (calls \(FilmFixture.calls.count)): \(vm.notes) \(vm.filmAgent.steps)")
            return (vm,board.cuts(8))
        }

        let right = try await make(text,movie:true)
        let left = try await make(opposite)
        let control = try await make(ordinary)
        let stock = control.vm.project
        for (run,d,count) in [(right,1.0,3),(left,-1.0,2)] {
            let saved = run.vm.project, folder = ProjectStore.audioDirectory
            let mix = folder.appendingPathComponent(saved.audio!.fileName)
            let pack = folder.appendingPathComponent("walk-match-\(count).animuse-pack")
            try ProjectPack.save(saved,audioURL:mix,to:pack,sourceDirectory:folder)
            let reopened = try ProjectPack.loadSources(Data(contentsOf:pack))
            let p = reopened.project
            check(p == saved && p.markersList.count == 4 && p.audioArrangement?.isPublished(in:p) == true,
                  "editable stage + original soundtrack survive reopen")
            let body = p.layers.first { $0.name == "小狐狸" }!
            let head = p.layers.first { $0.name == "小狐狸 · 头" }!
            let arm = p.layers.first { $0.name == "小狐狸 · 近臂" }!
            let feet = ["近腿","远腿"].map { part in p.layers.first { $0.name == "小狐狸 · "+part }! }
            // Each leg is one ink piece skinned to a three-bone chain, so its
            // layer transform only follows the body. The planted point is the
            // toe bone's tail, read the way the native tests read it.
            let toes = feet.map { layer in p.bones.first { $0.id == layer.boundBoneIDs.last }! }
            let prop = p.layers.first { $0.tags.contains("film-prop:star") }
            let cuts = run.cuts, seams = Set(cuts[1..<count].map(\.lowerBound))
            let start = cuts[0].lowerBound, end = cuts[count-1].upperBound
            // The removed stock plate stood its soles at a fixed 869; the
            // invariant under test is floor-lock, so take the stage floor
            // from the toe's planted frame and assert it never drifts.
            let firstPose = Pose(project:p,time:p.frameClock.seconds(start))
            let ground = firstPose.layerTransform[feet[0].id]!.apply(firstPose.boneTail(toes[0])).y
            var previous = [Vec2](), x = [Double](), support = [0,0], soleLift = [0,0]
            for frame in start..<end {
                let time = p.frameClock.seconds(frame), pose = Pose(project:p,time:time)
                let m = pose.layerTransform[head.id]!
                // The fixture head carries its nose farther from the neck than the
                // back of the skull, so the longer side is the facing whether the
                // pipeline mirrored the drawing or the layer.
                let neck = m.apply(Vec2(0,-310)).x
                let front = m.apply(Vec2(head.bounds.maxX,-310)).x-neck, rear = neck-m.apply(Vec2(head.bounds.minX,-310)).x
                let facing = abs(front) > abs(rear) ? front : -rear
                let now = feet.indices.map { pose.layerTransform[feet[$0].id]!.apply(pose.boneTail(toes[$0])) }
                x.append(pose.layerTransform[body.id]!.apply(body.pivot).x)
                soleDrift = max(soleDrift,abs(now.map(\.y).max()!-ground))
                check(d*facing > 15 && abs(now.map(\.y).max()!-ground) < planted,
                      "side-facing head and planted world sole F\(frame): profile \(d*facing) (front \(front) rear \(rear)) soles \(now.map(\.y)) ground \(ground)")
                if frame > start {
                    check(d*(x[frame-start]-x[frame-start-1]) > 0,"non-stop, same screen direction F\(frame)")
                    var cutContact = 0
                    for i in feet.indices {
                        if now[i].y < ground-5 { soleLift[i] += 1 }
                        if abs(now[i].y-ground) < planted && abs(previous[i].y-ground) < planted {
                            cutContact += 1
                            support[i] += 1
                            let movement = now[i].distance(to:previous[i])
                            slide = max(slide,movement)
                            if seams.contains(frame) { seamErrors.append(movement) }
                            check(movement < skate,"heel contact doesn't skate above ground F\(frame): foot \(i) moved \(movement) from \(previous[i]) to \(now[i])")
                        }
                    }
                    if seams.contains(frame) {
                        let near = (-3...3).flatMap { delta in
                            let sample = Pose(project:p,time:p.frameClock.seconds(frame+delta))
                                return feet.indices.map { sample.layerTransform[feet[$0].id]!.apply(sample.boneTail(toes[$0])).y }
                        }
                        check(cutContact >= 1 && near.min()! < ground-3,
                              "support stays planted; nearby frames show swing or natural touchdown at camera edit F\(frame): contact \(cutContact) now \(now.map { $0.y-ground }) near \(near.map { $0-ground })")
                    }
                }
                if let prop {
                    let hand = pose.layerTransform[arm.id]!.apply(Vec2(arm.bounds.center.x,arm.bounds.maxY+22))
                    let grip = pose.layerTransform[prop.id]!.apply(prop.pivot)
                    check(grip.distance(to:hand) < 1e-6,"the same editable star stays on actual hand")
                }
                previous = now
            }
            check(support.allSatisfy { $0 > 20 } && soleLift.allSatisfy { $0 > 12 },"both sides plant and lift over the full walk")
            for f in seams.sorted() {
                let previousVelocity = d*(x[f-1]-x[f-2]), across = d*(x[f]-x[f-1]), next = d*(x[f+1]-x[f])
                check(min(previousVelocity,across,next) >= 1.4 && max(abs(across-previousVelocity),abs(next-across)) < max(0.5,across*0.12),
                      "real velocity carries across F\(f): \(previousVelocity) \(across) \(next)")
                let mid = p.frameClock.seconds(f)-1.0/48
                let before = p.frameClock.seconds(f-1)
                let pose = Pose(project:p,time:mid)
                check(pose.camera == Pose(project:p,time:before).camera &&
                      pose.layerTransform[body.id]!.apply(body.pivot).x != x[f-1],
                      "camera holds the cut but walking actor DOES NOT freeze in shutter interval")
            }
        }
        let p = right.vm.project
        func track(_ a:Track,_ b:Track) -> Bool {
            a.keys.map(\.time) == b.keys.map(\.time) && a.keys.map(\.value) == b.keys.map(\.value) &&
                a.keys.map(\.easing) == b.keys.map(\.easing)
        }
        check(p.markersList.map(\.time) == stock.markersList.map(\.time) && track(p.camera.x,stock.camera.x) &&
              track(p.camera.y,stock.camera.y) && track(p.camera.zoom,stock.camera.zoom),
              "author's frames, camera and easing kept exactly unchanged")
        // A cast member who only watches used to keep an independent
        // performance; the walk match now needs everyone travelling the same
        // way, so such a story is refused (last entry of the list below).
        let cut = right.cuts[2].lowerBound
        let legacy = stock.layers.first { $0.name == "小狐狸" }!.anim.x
        check(legacy.value(at:Double(cut)/24) == legacy.value(at:Double(cut-1)/24),"negative control has per-shot stop across same cut")
        let before = try Data(contentsOf:ProjectStore.audioDirectory.appendingPathComponent(stock.audio!.fileName))
        let after = try Data(contentsOf:ProjectStore.audioDirectory.appendingPathComponent(p.audio!.fileName))
        check(before == after,"unrelated 48 kHz stereo score stays bit identical")
        let quoted = "剧情成片：8秒，小狐狸向右走。小狐狸说：“行走接切，小狐狸向右走。”。小狐狸点头。"
        check(!FilmAgentStory.requiresOffline(quoted),"the actor speaking the phrase cannot enable the tool")
        for bad in [
            text.replacingOccurrences(of:"继续向右侧身走",with:"继续向左侧身走"),
            text.replacingOccurrences(of:"行走接切，小狐狸",with:"【灯塔湾】行走接切，小狐狸"),
            text.replacingOccurrences(of:"镜头横移",with:"小狐狸特写"),
            text.replacingOccurrences(of:"固定机位小狐狸向右",with:"行走接切，固定机位小狐狸向右"),
            text.replacingOccurrences(of:"继续向右侧身走",with:"继续向右侧身走并挥手"),
            text.replacingOccurrences(of:"固定机位小狐狸向右侧身走。",with:"固定机位小狐狸向右侧身走，小兔点头。")
        ] {
            let vm = AppModel()
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            let badPlan = try FilmAgentStory.VoicePlan.parse(bad)
            FilmFixture.reset(boards:[try StockStory.script(badPlan.story,actorIDs:[],hasBackdrop:false).board])
            MiMoOfflineProtocol.reset()
            await vm.runConversationFilm(.init(brief:bad),protocolClass:FilmFixture.self)
            // Board, its semantic review and at most one repair; no artwork turn.
            check(vm.commits == 0 && vm.filmAgent.failure != nil && FilmFixture.calls.count <= 3 &&
                  FilmFixture.calls.allSatisfy { !$0.contains("pieces") },
                  "invalid direction, placement, scene, lens or action rejected at the storyboard stage (commits \(vm.commits) calls \(FilmFixture.calls.count) failure \(String(describing: vm.filmAgent.failure))): \(bad) \(vm.filmAgent.steps)")
        }
        print("PASS continuous drawn profile walking · camera seams right \(right.cuts.map(\.lowerBound)), left \(left.cuts.map(\.lowerBound)) · maximal cross-cut sole drift \(seamErrors.max() ?? -1) px · sole off floor \(soleDrift) px · skate \(slide) px")
    }
}
