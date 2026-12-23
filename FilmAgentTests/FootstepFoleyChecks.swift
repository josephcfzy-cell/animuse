import Foundation

extension FilmAgentTests {
    static func footstepFoleyChecks() async throws {
        let ending = "【暮色竹林】固定机位小狐狸点头，小兔向左侧身走。固定机位小兔继续向左侧身走。固定机位小狐狸和小兔一起向右侧身走。双人行走接切，小狐狸和小兔继续一起向右侧身走，镜头横移。【灯塔湾】固定机位小狐狸把星星抛给小兔。小兔说：“听见了”。"
        let ordinary = "剧情成片：12秒，对白优先混音，"+ending
        let marked = "剧情成片：12秒，脚步拟音，接住拟音，对白优先混音，"+ending
        let target = ProcessInfo.processInfo.environment["ANIMUSE_FOOTSTEP_FOLEY_EXPORT"].map {
            URL(fileURLWithPath:$0,isDirectory:true)
        }
        let home = ProjectStore.audioDirectory
        func run(_ text:String,output:URL? = nil) async throws -> AppModel {
            guard let brief = DirectorRequest.agentFilmBrief("Agent："+text) else { throw DirectionFailure("missing Agent route") }
            let vm = AppModel()
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            vm.outputFolder = output
            // Offline installs were removed upstream (5c10e5e); serve the
            // scripted storyboard for the same brief.
            let plan = try FilmAgentStory.VoicePlan.parse(brief)
            FilmFixture.reset(boards:[try StockStory.script(StockStory.directedStory(plan),actorIDs:[],hasBackdrop:false).board])
            MiMoOfflineProtocol.reset()
            await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
            return vm
        }
        let voice = try FilmAgentStory.VoicePlan.parse(marked)
        let spec = FilmFoleyRequest(FilmDialogueMix.directive(voice.story).story)
        let other = FilmFoleyRequest("剧情成片：12秒，接住拟音，脚步拟音，"+ending)
        check(spec.catching && spec.stepping && other.enabled && other.catching && other.stepping &&
              !spec.story.contains("脚步拟音") && !spec.story.contains("接住拟音"),
              "independent film directives in either order, outside dialogue")
        let quoted = try FilmAgentStory.VoicePlan.parse(ordinary.replacingOccurrences(of:"听见了",with:"脚步拟音，走吧"))
        check(!FilmFoleyRequest(quoted.story).enabled &&
              !FilmFoleyRequest("剧情成片：12秒，"+ending+"脚步拟音，小兔点头。").enabled,
              "a later shot or spoken phrase cannot trigger effects")
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        let vm = try await run(marked,output:target)
        guard vm.commits == 1, let published = vm.project.audio, let mix = vm.project.audioArrangement else {
            throw DirectionFailure("footstep Agent failed: \(vm.notes) \(vm.filmAgent.steps)")
        }
        let baseline = try await run(ordinary)
        guard let control = baseline.project.audioArrangement, baseline.commits == 1 else {
            throw DirectionFailure("original mix failed: \(baseline.notes)")
        }
        // The scripted storyboard, its review, the sets, the prop and the two
        // drawings all come from the intercepted fixture; the offline protocol
        // stays unused. Without an output folder the host export is skipped.
        check(MiMoOfflineProtocol.calls == 0 && FilmFixture.calls.count >= 5 &&
              (target == nil || (vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil)),
              "actual Agent orchestration saved, verified and never called the provider (calls \(FilmFixture.calls.count)): \(vm.notes) \(vm.filmAgent.steps.suffix(6))")
        let p = vm.project, pack = home.appendingPathComponent("footstep-reopen.animuse-pack")
        try ProjectPack.save(p,audioURL:home.appendingPathComponent(published.fileName),to:pack,sourceDirectory:home)
        let readback = try ProjectPack.loadSources(Data(contentsOf:pack))
        let bus = mix.busList.last!
        let clips = mix.fileClips.filter { $0.busID == bus.id }
        let steps = clips.filter { $0.source.displayName.contains("脚步") }
        let catches = clips.filter { $0.source.displayName.contains("接住") }
        check(p == readback.project && mix.isPublished(in:p) && mix.busList.map(\.name) == ["对白","配乐","环境","拟音"] &&
              readback.sources.count == clips.count+1 && catches.count == 1 &&
              control.busList.map(\.automation) == mix.busList.dropLast().map(\.automation),
              "exact old envelopes and separate clips, buses \(mix.busList.map(\.name)), archive \(readback.sources.count), effects \(clips.count), catches \(catches.count)")
        let clock = p.frameClock, cuts = p.markersList.map { Int(($0.time*24).rounded()) }
        let range = (cuts[2]+1)..<cuts[4]
        let actors = ["小狐狸","小兔"]
        var expected = [String:(frame:Int,x:Double,y:Double,pan:Double)](), counts = [0,0], maxDrift = 0.0
        for (a,actor) in actors.enumerated() {
            for side in ["近","远"] {
                let l = p.layers.first { $0.name == actor+" · "+side+"腿" }!
                // Each leg is one ink piece skinned to a three-bone chain, so the
                // visible sole is the toe bone's tail, read on the picture clock.
                guard let toe = p.bones.first(where: { $0.id == l.boundBoneIDs.last }) else {
                    throw DirectionFailure("missing toe bone for \(l.name)")
                }
                // Cross-check independently, starting at every potential landing
                // and searching backwards for the height of its last swing.
                let points = range.lowerBound-1...range.upperBound
                let soles = points.map { f in
                    let pose = Pose(project:p,time:clock.seconds(f))
                    return pose.layerTransform[l.id]!.apply(pose.boneTail(toe))
                }
                func sole(_ f:Int) -> Vec2 { soles[f-points.lowerBound] }
                // The director keeps one sole on the floor through the paired
                // walk, so the lowest measured point of this walk is the floor.
                let neutral = soles.map(\.y).max()!
                for frame in range where abs(sole(frame).y-neutral) < 1e-6 && sole(frame-1).y < neutral-0.000001 {
                    let planted = sole(frame)
                    let drift = planted.distance(to:sole(frame+1))
                    guard drift <= 0.000001 else { continue }
                    var height = 0.0, prev = frame-1
                    while prev >= points.lowerBound && sole(prev).y < neutral-0.000001 {
                        height = max(height,neutral-sole(prev).y)
                        prev -= 1
                    }
                    guard height >= 4 else { continue }
                    maxDrift = max(maxDrift,drift)
                    let pose = Pose(project:p,time:clock.seconds(frame))
                    let x = 960+(planted.x-pose.camera.center.x)*pose.camera.zoom
                    let y = 540+(planted.y-pose.camera.center.y)*pose.camera.zoom
                    let label = "拟音 · "+actor+side+"脚 · 脚步 · 镜"+(frame < cuts[3] ? "3" : "4")
                    expected[label+":"+String(frame)] = (frame,x,y,(x/960-1)*0.68)
                    counts[a] += 1
                }
            }
        }
        let cadence = actors.map { actor in steps.filter { $0.source.displayName.contains(actor) }.map(\.start) }
        check(steps.count == expected.count && counts.allSatisfy { $0 >= 5 } &&
              Set(cadence[0]).symmetricDifference(Set(cadence[1])).count >= 6,
              "each unlooped footstep is from a measured real sole, not root displacement or a cloned period: \(counts)")
        var witness = [[String:Any]]()
        for (i,clip) in clips.enumerated() {
            let f = Int((clip.start*24).rounded()), bytes = readback.sources[clip.source.fileName]!
            let file = "Strike\(i).wav", isStep = clip.source.displayName.contains("脚步")
            var row: [String:Any] = ["frame":f,"file":file,"pan":clip.pan,"gain":clip.gain,"samples":clip.playbackFrames,"label":clip.source.displayName]
            if isStep {
                let event = expected[clip.source.displayName+":"+String(f)]
                check(event != nil && abs(event!.pan-clip.pan) < 1e-12 && clip.playbackFrames == 7680 &&
                      f > cuts[2] && f < cuts[4],"exact evaluated landing, not the cut or an earlier unmarked walk")
                row["x"] = event!.x
                row["y"] = event!.y
            }
            check(Set(bytes.dropFirst(44)).count > 15 && clip.trimIn == 0,"independent source WAV and nontrivial transient")
            if let target { try bytes.write(to:target.appendingPathComponent(file)) }
            witness.append(row)
        }
        check(steps.contains(where:{ $0.start < clock.seconds(cuts[3]) }) &&
              steps.contains(where:{ $0.start > clock.seconds(cuts[3]) }) &&
              steps.filter{ abs(Int(($0.start*24).rounded())-cuts[3]) <= 4 }.count >= 1,
              "footsteps land on either side of the hard cut with no artificial restart")
        func render(_ m:AudioArrangement) throws -> AudioMixEngine.Output {
            try AudioMixEngine.render(m,duration:p.duration) { source,span,append in
                let mono = VoiceSamples.readWAV(home.appendingPathComponent(source.fileName),sampleRate:48_000)!
                try append(mono[span].flatMap { [$0,$0] })
            }
        }
        var effectsOff = mix
        try effectsOff.editBus(.update(bus.id,.muted(true)))
        let base = try render(control), removed = try render(effectsOff), complete = try render(mix)
        check(base.samples == removed.samples && complete.scale == 1,
              "muting the effects restores every original voice, score and ambience sample")
        for (f,_) in zip(cuts,cuts.dropFirst()) {
            let a = Pose(project:p,time:clock.seconds(f)), b = Pose(project:baseline.project,time:clock.seconds(f))
            check(a.camera == b.camera,"original camera at each cut unchanged")
        }
        if let target {
            try base.write(to:target.appendingPathComponent("OriginalMix.wav"))
            try JSONSerialization.data(withJSONObject:witness,options:[.prettyPrinted,.sortedKeys])
                .write(to:target.appendingPathComponent("footstep-witness.json"))
        }
        var hidden = p
        hidden.camera.x.setKey(time:steps[0].start,value:-2000,easing:.segmentStep)
        let board = voice.paced(try StockStory.script(spec.story,actorIDs:[],hasBackdrop:false).board)
        check((try? FilmFootstepFoley.plan(board,brief:spec.story,seconds:12,in:hidden)) == nil,
              "cropping a verified landing does not invent panned offscreen Foley")
        let idle = "剧情成片：6秒，脚步拟音，固定机位小狐狸点头。固定机位小狐狸回望。固定机位小狐狸点头。"
        let bad = AppModel()
        bad.plannerKind = .cloud
        bad.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        await bad.runConversationFilm(.init(brief:idle),protocolClass:FilmFixture.self)
        // The grounded-walk requirement text was reworded when the stock
        // profile tag was removed (38d5336); the request is still rejected
        // before any storyboard request.
        check(bad.commits == 0 && bad.filmAgent.failure?.contains("脚步拟音需要") == true &&
              FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0,
              "no grounded walk: fail closed before save (commits \(bad.commits) calls \(FilmFixture.calls.count) failure \(String(describing: bad.filmAgent.failure))): \(bad.filmAgent.steps)")
        print("PASS footstep Foley · each actor \(counts) measured contact(s), cut F\(cuts[3]), maximal point drift \(maxDrift) world px, all \(base.frames) original mix samples recoverable")
    }
}
