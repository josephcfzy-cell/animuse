import Foundation

extension FilmAgentTests {
    static func duetWalkChecks() async throws {
        let right = "剧情成片：10秒，【暮色竹林】固定机位小狐狸点头，小兔向左侧身走。固定机位小兔继续向左侧身走。固定机位小狐狸和小兔一起向右侧身走。双人行走接切，小狐狸和小兔继续一起向右侧身走，镜头横移。固定机位两人鞠躬。"
        let left = "剧情成片：10秒，【暮色竹林】固定机位小狐狸向右侧身走，小兔点头。固定机位小狐狸继续向右侧身走。固定机位小狐狸和小兔一起向左侧身走。双人行走接切，小狐狸和小兔继续一起向左侧身走，镜头横移。固定机位两人鞠躬。"
        let ordinary = right.replacingOccurrences(of:"双人行走接切，",with:"")
        func route(_ source:String,export:Bool = false) async throws -> AppModel {
            guard let prompt = DirectorRequest.agentFilmBrief("Agent："+source) else { throw DirectionFailure("missing Agent film route") }
            let vm = AppModel()
            // The on-device stock duet route was removed upstream (5c10e5e);
            // the same storyboard now goes through the intercepted pipeline.
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            let plan = try FilmAgentStory.VoicePlan.parse(prompt)
            FilmFixture.reset(boards:[try StockStory.script(StockStory.directedStory(plan),actorIDs:[],hasBackdrop:false).board])
            MiMoOfflineProtocol.reset()
            if export, let path = ProcessInfo.processInfo.environment["ANIMUSE_DUET_WALK_EXPORT"] {
                vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
            }
            await vm.runConversationFilm(.init(brief:prompt),protocolClass:FilmFixture.self)
            check(vm.commits == 1 && FilmFixture.calls.count == 5 && MiMoOfflineProtocol.calls == 0 &&
                  (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
                  "the installed duet remains within the real Agent route: \(vm.notes) \(vm.filmAgent.steps)")
            return vm
        }
        let vms = [try await route(right,export:true),try await route(left)]
        var recent = [String]()
        for (scenario,vm) in vms.enumerated() {
            let sign:Double = scenario == 0 ? 1 : -1
            let home = ProjectStore.audioDirectory
            let packURL = home.appendingPathComponent("duet-\(scenario).animuse-pack")
            guard let track = vm.project.audio else { throw DirectionFailure("missing installed audio") }
            try ProjectPack.save(vm.project,audioURL:home.appendingPathComponent(track.fileName),to:packURL,sourceDirectory:home)
            let decoded = try ProjectPack.loadSources(Data(contentsOf:packURL))
            let p = decoded.project
            check(p == vm.project && p.markersList.count == 5 && p.audioArrangement?.isPublished(in:p) == true,
                  "stored poses and cues remain editable; five actual picture cuts")
            let cuts = p.markersList.map { Int(($0.time*24).rounded()) }
            let range = cuts[2]..<cuts[4], seam = cuts[3]
            let roles = ["小狐狸","小兔"]
            let body = roles.map { name in p.layers.first { $0.name == name }! }
            let head = roles.map { name in p.layers.first { $0.name == name+" · 头" }! }
            let feet = roles.map { name in ["近腿","远腿"].map { part in p.layers.first{ $0.name == name+" · "+part }! } }
            // One ink piece per leg, skinned to a three-bone chain: the planted
            // point is the toe bone's tail, and the floor is where it starts.
            let toes = feet.map { $0.map { layer in p.bones.first { $0.id == layer.boundBoneIDs.last }! } }
            let opening = Pose(project:p,time:p.frameClock.seconds(range.lowerBound))
            let grounds = toes.indices.map { i in opening.layerTransform[feet[i][0].id]!.apply(opening.boneTail(toes[i][0])).y }
            var positions = [[Double](),[Double]()], supports = [[Int](),[Int]()]
            var runs = [[0,0],[0,0]], lifts = [[0,0],[0,0]]
            var old = [[Vec2](),[Vec2]()]
            var seamDrift = 0.0, minimumGap = Double.infinity
            for f in range {
                let pose = Pose(project:p,time:p.frameClock.seconds(f))
                for i in roles.indices {
                    let face = pose.layerTransform[head[i].id]!
                    // The nose reaches farther from the neck than the back of the
                    // skull: the longer side is the facing, mirrored or not.
                    let neck = face.apply(Vec2(0,-310)).x
                    let front = face.apply(Vec2(head[i].bounds.maxX,-310)).x-neck, rear = neck-face.apply(Vec2(head[i].bounds.minX,-310)).x
                    let profile = sign*(abs(front) > abs(rear) ? front : -rear)
                    let x = pose.layerTransform[body[i].id]!.apply(.zero).x
                    positions[i].append(x)
                    let now = feet[i].indices.map { j in pose.layerTransform[feet[i][j].id]!.apply(pose.boneTail(toes[i][j])) }
                    let ground = grounds[i]
                    check(profile > 65 && abs(now.map(\.y).max()!-ground) < 1e-6,"each actor shows real signed profile and ground contact at F\(f)")
                    if f > range.lowerBound {
                        let last = positions[i].count-1
                        check(sign*(x-positions[i][last-1]) > 0,"each actor continues in the authored direction")
                        var common = 0
                        for j in 0..<2 {
                            if now[j].y < ground-5 { lifts[i][j] += 1 }
                            if abs(now[j].y-ground) < 1e-6 && abs(old[i][j].y-ground) < 1e-6 {
                                common += 1; runs[i][j] += 1
                                let drift = now[j].distance(to:old[i][j])
                                if f == seam { seamDrift = max(seamDrift,drift) }
                                check(drift < 1e-6,"planted sole locked even during paired travel")
                            }
                        }
                        if f == seam { check(common > 0,"each actor has stable stance through the hard cut") }
                    }
                    old[i] = now
                    supports[i].append(now[0].y < ground-1 ? 1 : now[1].y < ground-1 ? -1 : 0)
                }
                let distance = positions[1].last!-positions[0].last!
                minimumGap = min(minimumGap,distance)
                check(distance >= 18*19.2-1e-7,"no actor crosses or closes into the other")
            }
            let hits = zip(supports[0],supports[1])
            let mismatched = hits.filter { $0 != $1 }.count
            let bothInSwing = hits.filter { $0 != 0 && $1 != 0 && $0 != $1 }.count
            let perActorPulses = supports.map { seq in seq.enumerated().filter { i,s in s != 0 && (i == 0 || s != seq[i-1]) }.count }
            check(mismatched > range.count/2 && bothInSwing > 24 && perActorPulses[0] != perActorPulses[1] &&
                  runs.flatMap { $0 }.allSatisfy { $0 > 20 } && lifts.flatMap { $0 }.allSatisfy { $0 > 15 },
                  "actual contact patterns are distinct, not clone gait: \(perActorPulses) \(mismatched) \(bothInSwing)")
            let k = seam-range.lowerBound
            let speeds = positions.map { x in sign*(x[k]-x[k-1]) }
            check(speeds.allSatisfy { $0 > 3.5 } && abs(minimumGap-35*19.2) < 1e-6,
                  "both actors retain speed at exact cut and authored spacing through the passage")
            recent.append("F\(seam), stance count \(perActorPulses), \(mismatched)/\(range.count) different stance frames, drift \(seamDrift), min gap \(minimumGap), velocity \(speeds)")
        }

        let control = try await route(ordinary), p = vms[0].project, stock = control.project
        func same(_ a:Track,_ b:Track) -> Bool {
            a.keys.map(\.time) == b.keys.map(\.time) && a.keys.map(\.value) == b.keys.map(\.value) &&
            a.keys.map(\.easing) == b.keys.map(\.easing)
        }
        check(p.markersList.map(\.time) == stock.markersList.map(\.time) &&
              same(p.camera.x,stock.camera.x) && same(p.camera.y,stock.camera.y) && same(p.camera.zoom,stock.camera.zoom),
              "same picture cameras, edit frames and lenses")
        let cut = p.markersList[3].time, prior = cut-1.0/24
        for lead in ["小狐狸","小兔"] {
            let original = stock.layers.first { $0.name == lead }!
            check(abs(original.anim.x.value(at:cut) - original.anim.x.value(at:prior)) < 1e-7,
                  "unmarked control restarts the gait on the same hard cut")
        }
        func pcm(_ p:Project) throws -> Data {
            try Data(contentsOf:ProjectStore.audioDirectory.appendingPathComponent(p.audio!.fileName))
        }
        let original = try pcm(stock), effect = try pcm(p)
        check(original == effect,"the previous local score remains byte-for-byte")
        let quoted = "剧情成片：10秒，小狐狸向右走。小狐狸说：“双人行走接切，小狐狸和小兔向右走”。小兔摇头。"
        check(!FilmAgentStory.requiresOffline(quoted),"quoted command cannot trigger the local operator")
        let tooTight = right.replacingOccurrences(of:"镜头横移",with:"小狐狸特写")
        let tightBoard = try StockStory.script(tooTight,actorIDs:[],hasBackdrop:false).board
        check(tightBoard.shots[3].lens == "主角","the operation name is not a lens; explicit tight lens must be evaluated")
        let contradictory = right.replacingOccurrences(of:"双人行走接切，",with:"双人行走接切，行走接切，")
        for error in [
            right.replacingOccurrences(of:"小狐狸和小兔继续一起",with:"小狐狸继续"),
            right.replacingOccurrences(of:"继续一起向右",with:"继续一起向左"),
            right.replacingOccurrences(of:"双人行走接切，",with:"【灯塔湾】双人行走接切，"),
            right.replacingOccurrences(of:"小狐狸和小兔继续一起",with:"小狐狸和小兔和机器人继续一起"),
            tooTight,
            contradictory,
            right.replacingOccurrences(of:"双人行走接切，",with:"行走接切，")
        ] {
            let vm = AppModel()
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            let badPlan = try FilmAgentStory.VoicePlan.parse(error)
            // Every attempt repeats the same storyboard (the client asks three
            // times), so the final refusal names what is wrong with it rather
            // than the fallback reply.
            let badBoard = try StockStory.script(badPlan.story,actorIDs:[],hasBackdrop:false).board
            FilmFixture.reset(boards:[badBoard,badBoard,badBoard])
            MiMoOfflineProtocol.reset()
            await vm.runConversationFilm(.init(brief:error),protocolClass:FilmFixture.self)
            // Board, its semantic review and at most one repair; no artwork turn.
            check(vm.commits == 0 && vm.filmAgent.failure != nil && FilmFixture.calls.count <= 3 &&
                  FilmFixture.calls.allSatisfy { !$0.contains("pieces") } &&
                  MiMoOfflineProtocol.calls == 0 && (error != tooTight || vm.filmAgent.failure?.contains("全身可见") == true) &&
                  (error != contradictory || vm.filmAgent.failure?.contains("同时指定") == true),
                  "missing partner/direction, optics, set or ambiguous mode fails closed (\(String(describing: vm.filmAgent.failure)) calls \(FilmFixture.calls.count)): \(error)")
        }
        // The knots of both paths may all be valid even when different
        // tangents close the spacing in the interior of their shared shot.
        // This is intentionally not a photo/optics rejection.
        let marked = try StockStory.script(right,actorIDs:[],hasBackdrop:false)
        var compressed = marked.board
        compressed.shots[1].end = [32,50]
        compressed.shots[2].end = [44,62]
        compressed.shots[3].end = [54,80]
        compressed.shots[4].end = [54,80]
        do {
            _ = try StockStory.compile(compressed,brief:right,seconds:10,sources:marked.sources,original:Project())
            fatalError("accepted a duet whose individually valid cut positions collapse between frames")
        } catch let failure as DirectionFailure {
            check(failure.message.contains("过于接近"),"stage gap is checked continuously before optical fit")
        }
        print("PASS editable coordinated profiles · " + recent.joined(separator:" | "))
    }
}
