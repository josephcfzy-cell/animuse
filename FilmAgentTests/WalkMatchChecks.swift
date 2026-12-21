import Foundation

extension FilmAgentTests {
    static func walkMatchChecks() async throws {
        let text = "剧情成片：8秒，【暮色竹林】固定机位小狐狸拿着星星向右侧身走，小兔点头。行走接切，小狐狸拿着星星继续向右侧身走，镜头横移。行走接切，固定机位小狐狸拿着星星继续向右侧身走。固定机位小兔挥手。"
        let api = AppModel()
        api.plannerKind = .cloud
        FilmFixture.reset()
        await api.runConversationFilm(.init(brief:text,requiresModelAPI:true),protocolClass:FilmFixture.self)
        check(api.commits == 0 && api.filmAgent.failure?.contains("请明确加「只用本机」") == true &&
              FilmFixture.calls.isEmpty, "a model-required job cannot silently choose the walk-match local fallback")
        let ordinary = text.replacingOccurrences(of:"行走接切，",with:"")
        let opposite = "剧情成片：8秒，【暮色竹林】固定机位小狐狸向左侧身走。行走接切，固定机位小狐狸继续向左侧身走。固定机位小狐狸点头。固定机位小狐狸鞠躬。"
        var seamErrors = [Double]()
        func make(_ story:String,movie:Bool = false) async throws -> (vm:AppModel,cuts:[Range<Int>]) {
            guard let brief = DirectorRequest.agentFilmBrief("Agent："+story) else { throw DirectionFailure("no film route") }
            let parsed = try FilmAgentStory.VoicePlan.parse(brief)
            let board = try FilmAgentStory.local(parsed.story,actorIDs:[],hasBackdrop:false).board
            let vm = AppModel()
            // The directive formally chooses the supported local stock
            // route. It must not try a configured cloud fallback.
            vm.plannerKind = FilmWalkMatch.hasRequest(parsed.story) ? .cloud : .builtin
            FilmFixture.reset(); MiMoOfflineProtocol.reset()
            if movie, let folder = ProcessInfo.processInfo.environment["ANIMUSE_WALK_MATCH_EXPORT"] {
                vm.outputFolder = URL(fileURLWithPath:folder,isDirectory:true)
            }
            await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
            check(vm.commits == 1 && FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0 &&
                  (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
                  "installed the real side-profile film without model calls: \(vm.notes) \(vm.filmAgent.steps)")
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
            let prop = p.layers.first { $0.tags.contains("film-prop:star") }
            let cuts = run.cuts, seams = Set(cuts[1..<count].map(\.lowerBound))
            let start = cuts[0].lowerBound, end = cuts[count-1].upperBound
            let ground = 869.0
            var previous = [Vec2](), x = [Double](), support = [0,0], soleLift = [0,0]
            for frame in start..<end {
                let time = p.frameClock.seconds(frame), pose = Pose(project:p,time:time)
                let m = pose.layerTransform[head.id]!
                let nose = m.apply(Vec2(142,-359)).x, eye = m.apply(Vec2(57,-389)).x
                let now = feet.map { pose.layerTransform[$0.id]!.apply(Vec2($0.bounds.center.x,$0.bounds.maxY)) }
                x.append(pose.layerTransform[body.id]!.apply(body.pivot).x)
                check(d*(nose-eye) > 65 && abs(now.map(\.y).max()!-ground) < 1e-6,
                      "side-facing head and planted world sole F\(frame)")
                if frame > start {
                    check(d*(x[frame-start]-x[frame-start-1]) > 0,"non-stop, same screen direction F\(frame)")
                    var cutContact = 0
                    for i in feet.indices {
                        if now[i].y < ground-5 { soleLift[i] += 1 }
                        if abs(now[i].y-ground) < 1e-6 && abs(previous[i].y-ground) < 1e-6 {
                            cutContact += 1
                            support[i] += 1
                            let movement = now[i].distance(to:previous[i])
                            if seams.contains(frame) { seamErrors.append(movement) }
                            check(movement < 1e-6,"heel contact doesn't skate above ground F\(frame)")
                        }
                    }
                    if seams.contains(frame) {
                        let near = (-3...3).flatMap { delta in
                            let sample = Pose(project:p,time:p.frameClock.seconds(frame+delta))
                            return feet.map { sample.layerTransform[$0.id]!.apply(Vec2($0.bounds.center.x,$0.bounds.maxY)).y }
                        }
                        check(cutContact >= 1 && near.min()! < ground-3,
                              "support stays planted; nearby frames show swing or natural touchdown at camera edit F\(frame)")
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
        let observer = p.layers.filter { $0.name == "小兔" || $0.name.hasPrefix("小兔 ·") }
        for part in observer {
            let other = stock.layers.first { $0.name == part.name }!
            check(track(part.anim.x,other.anim.x) && track(part.anim.y,other.anim.y) &&
                  track(part.anim.rotation,other.anim.rotation),"other cast and gestures remain independent")
        }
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
            text.replacingOccurrences(of:"固定机位小狐狸拿着星星向右",with:"行走接切，固定机位小狐狸拿着星星向右"),
            text.replacingOccurrences(of:"继续向右侧身走",with:"继续向右侧身走并挥手")
        ] {
            let vm = AppModel()
            vm.plannerKind = .cloud
            await vm.runConversationFilm(.init(brief:bad),protocolClass:FilmFixture.self)
            check(vm.commits == 0 && vm.filmAgent.failure != nil && FilmFixture.calls.isEmpty,
                  "invalid direction, placement, scene, lens or action rejected without cloud fallback: \(bad) \(vm.filmAgent.steps)")
        }
        print("PASS continuous stock profile walking · camera seams right \(right.cuts.map(\.lowerBound)), left \(left.cuts.map(\.lowerBound)) · maximal cross-cut sole drift \(seamErrors.max() ?? -1) px")
    }
}
