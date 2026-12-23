import Foundation

extension FilmAgentTests {
    static func ambienceBridgeChecks() async throws {
        let visual = "【海边日落】固定机位小狐狸挥手，小兔点头。对白延续8帧，小狐狸问：“听见了”。小兔反应特写。对白提前8帧，小狐狸说：“听见了”。【灯塔湾】固定机位小兔鞠躬。【雨夜街道】固定机位两人挥手。【赛博朋克】固定机位小狐狸点头。【海边日落】固定机位小兔回望。"
        let ordinary = "剧情成片：14秒，对白优先混音，"+visual
        let marked = "剧情成片：14秒，环境声桥，对白优先混音，"+visual
        let home = ProjectStore.audioDirectory
        let target = ProcessInfo.processInfo.environment["ANIMUSE_AMBIENCE_BRIDGE_EXPORT"].map {
            URL(fileURLWithPath:$0,isDirectory:true)
        }
        func run(_ text:String,source:Project? = nil,output:URL? = nil) async throws -> AppModel {
            guard let brief = DirectorRequest.agentFilmBrief("Agent："+text) else { throw DirectionFailure("missing Agent route") }
            let vm = AppModel()
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            vm.outputFolder = output
            // Offline installs were removed upstream (5c10e5e); the scripted
            // storyboard turn feeds the same pipeline.
            let plan = try FilmAgentStory.VoicePlan.parse(brief)
            FilmFixture.reset(boards:[try StockStory.script(StockStory.directedStory(plan),actorIDs:[],hasBackdrop:false).board])
            MiMoOfflineProtocol.reset()
            await vm.runConversationFilm(.init(brief:brief),assets:.init(source:source),protocolClass:FilmFixture.self)
            return vm
        }
        let originalIntent = try FilmAgentStory.VoicePlan.parse(ordinary)
        let option = try FilmAgentStory.VoicePlan.parse(marked)
        let selected = FilmAtmosphereBridge.directive(FilmDialogueMix.directive(option.story).story)
        let quoted = try FilmAgentStory.VoicePlan.parse(ordinary.replacingOccurrences(of:"听见了",with:"环境声桥"))
        check(selected.enabled && selected.story == FilmDialogueMix.directive(originalIntent.story).story &&
              !FilmAtmosphereBridge.directive(quoted.story).enabled &&
              !FilmAtmosphereBridge.directive("剧情成片：8秒，小兔点头。环境声桥，小兔回望。").enabled,
              "only a standalone opening option opts in, never spoken words or later shot text")
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        let hero = try await run(marked,output:target)
        guard hero.commits == 1, let mix = hero.project.audioArrangement, let published = hero.project.audio else {
            throw DirectionFailure("ambience production failed: \(hero.notes) \(hero.filmAgent.steps)")
        }
        let baseline = try await run(ordinary)
        guard baseline.commits == 1, let prior = baseline.project.audioArrangement else {
            throw DirectionFailure("disabled production changed: \(baseline.notes)")
        }
        // board + review + four scenery turns (海边日落/灯塔湾/雨夜街道/赛博朋克) + two drawings
        check(FilmFixture.calls.count == 8 && MiMoOfflineProtocol.calls == 0 &&
              (target == nil || (hero.filmAgent.outputURL != nil && hero.filmAgent.failure == nil)),
              "Agent ran the intercepted pipeline with native picture, mixer and delivery")
        let p = hero.project, cuts = p.markersList.map { Int(($0.time*24).rounded()) }
        let keep = [cuts[4],cuts[6]], overlap = [cuts[5],cuts[7]]
        let pack = home.appendingPathComponent("room-bridge-reopen.animuse-pack")
        try ProjectPack.save(p,audioURL:home.appendingPathComponent(published.fileName),to:pack,sourceDirectory:home)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:pack))
        let bus = mix.busList.last!
        let rooms = mix.clips.filter { $0.busID == bus.id }
        check(reopened.project == p && reopened.sources.count == 2 && mix.isPublished(in:p) &&
              mix.busList.map(\.name) == ["对白","配乐","环境"] &&
              rooms.compactMap{ $0.score?.kind } == [.surf,.rain,.surf] &&
              rooms.allSatisfy{ Int(($0.trimIn*48000).rounded()) == Int(($0.start*48000).rounded()) } &&
              unchangedRoomLayout(rooms,prior:prior) &&
              hero.filmAgent.steps.contains(where:{ $0.contains("环境声桥") && $0.contains("F"+String(keep[0])) }),
              "three editable ambient spans on absolute source phase, prior disabled path remains five separate named room entries (reopened \(reopened.project == p) sources \(reopened.sources.count) buses \(mix.busList.map(\.name)) rooms \(rooms.map { "\(($0.score?.kind).map { String(describing:$0) } ?? "-") start \($0.start) trim \($0.trimIn) end \($0.playbackEnd)" }) prior \(prior.clips.filter { $0.busID == prior.busList.last?.id }.count) cuts \(cuts) steps \(hero.filmAgent.steps.suffix(8)))")
        check(mix.busList.map(\.automation) == prior.busList.map(\.automation) &&
              mix.fileClips.map(\.start) == prior.fileClips.map(\.start) &&
              mix.fileClips.map(\.pan) == prior.fileClips.map(\.pan) &&
              p.markersList.map(\.time) == baseline.project.markersList.map(\.time) &&
              hero.filmAgent.steps.contains(where:{ $0.contains("先听声") }) &&
              hero.filmAgent.steps.contains(where:{ $0.contains("切到听者") }),
              "original J/L positions, voices, pan, picture cuts and dialogue-driven room automation preserved")
        func render(_ value:AudioArrangement) throws -> AudioMixEngine.Output {
            try AudioMixEngine.render(value,duration:p.duration) { track,span,append in
                let pcm = VoiceSamples.readWAV(home.appendingPathComponent(track.fileName),sampleRate:48000)!
                try append(pcm[span].flatMap { [$0,$0] })
            }
        }
        // Comparing with ambience muted also catches nonlinear bus gain,
        // score synthesis, dialogue timing or peak-scale regressions.
        var detached = mix, oldDetached = prior, roomOnly = mix, unDucked = mix
        try detached.editBus(.update(bus.id,.muted(true)))
        try oldDetached.editBus(.update(prior.busList.last!.id,.muted(true)))
        roomOnly.clips = rooms
        unDucked.clips = rooms
        unDucked.buses?[2].automation = nil
        let fixed = try render(detached), old = try render(oldDetached)
        let heard = try render(roomOnly), room = try render(unDucked), print = try render(mix)
        check(fixed.samples == old.samples && [fixed,room,heard,print].allSatisfy{ $0.scale == 1 },
              "every original voice and score sample matches the no-option film with ambience muted")
        let sound = [AudioArrangement.Score.Kind.surf,.rain]
        var phase = [[Float]]()
        for k in sound {
            let s = AudioArrangement.Score(kind:k,bpm:72,root:48,frames:room.frames,duck:0)
            var source = s.makeClip(start:0,gain:1,pan:0)
            source.fadeIn = 0
            source.fadeOut = 0
            phase.append(try render(AudioArrangement(clips:[source])).samples)
        }
        var maxContinuous = 0.0, maximumPowerLoss = 0.0, maxBridge = 0.0, error = 0.0
        for (j,f) in keep.enumerated() {
            for sample in (f*2000-4000)..<(f*2000+4000) {
                for c in 0..<2 {
                    let k = sample*2+c
                    maxContinuous = max(maxContinuous,abs(Double(room.samples[k]-phase[j][k]*0.22)))
                }
            }
        }
        for (j,f) in overlap.enumerated() {
            let mid = f*2000, start = mid-8000, end = mid+8000
            check(Int((rooms[j].playbackEnd*48000).rounded()) == end &&
                  Int((rooms[j+1].start*48000).rounded()) == start,
                  "full eight-frame overlap fits on authored cut F\(f) and neither clip changes picture")
            for sample in start..<end {
                let elapsed = sample-start, piece = elapsed/4000
                let u = Double(elapsed%4000)/4000
                let t0 = Double(piece)*Double.pi/8, t1 = Double(piece+1)*Double.pi/8
                let g0 = cos(t0)+(cos(t1)-cos(t0))*u, g1 = sin(t0)+(sin(t1)-sin(t0))*u
                maximumPowerLoss = max(maximumPowerLoss,1-g0*g0-g1*g1)
                for c in 0..<2 {
                    let k = sample*2+c
                    let expected = (phase[j][k]*Float(g0)+phase[1-j][k]*Float(g1))*0.22
                    maxBridge = max(maxBridge,abs(Double(room.samples[k]-expected)))
                }
            }
        }
        for k in fixed.samples.indices {
            error = max(error,abs(Double(print.samples[k]-fixed.samples[k]-heard.samples[k])))
        }
        check(maxContinuous < 1e-7 && maxBridge < 1e-7 && maximumPowerLoss < 0.039 && error < 1e-7,
              "same room never resets; crossfade is centered, jointly powered, with exact ordinary dialogue and score")
        if let target {
            try fixed.write(to:target.appendingPathComponent("NoRoom.wav"))
            try heard.write(to:target.appendingPathComponent("Room.wav"))
            try room.write(to:target.appendingPathComponent("RoomRaw.wav"))
            for j in 0..<2 {
                try VoiceSamples.writeWAV(target.appendingPathComponent(j == 0 ? "Surf.wav" : "Rain.wav"),
                    samples:phase[j],sampleRate:48000,channels:2)
            }
            let witness = ["continuous":keep,"overlaps":overlap,"cuts":cuts,
                           "speech":mix.fileClips.map { Int(($0.start*24).rounded()) }]
            try JSONEncoder().encode(witness).write(to:target.appendingPathComponent("ambience-witness.json"))
        }
        let natural = "剧情成片：6秒，切换场景时环境声别断，无配乐，【海边日落】固定机位小狐狸点头。【雨夜街道】固定机位小狐狸回望。固定机位小狐狸点头。"
        let dryFilm = try await run(natural)
        check(dryFilm.commits == 1 && dryFilm.project.audioArrangement?.clips.map{ $0.score?.kind } == [.surf,.rain],
              "natural opening option works without music, adding editable room only")
        for label in ["静音","无环境音"] {
            let blocked = try await run(natural.replacingOccurrences(of:"无配乐，",with:"无配乐，"+label+"，"))
            check(blocked.commits == 0 && blocked.filmAgent.failure?.contains("冲突") == true,
                  "muted user instruction cannot silently produce room signal")
        }
        var borrowed = Project()
        borrowed.audio = AudioTrack(fileName:"borrowed.wav",displayName:"附件原声",duration:6)
        let locked = try await run(natural,source:borrowed)
        check(locked.commits == 0 && locked.filmAgent.failure?.contains("不改写") == true &&
              FilmFixture.calls.isEmpty,"existing user audio is never changed")
        check((try? FilmAtmosphereBridge.plan(["海边日落","雨夜街道"],cuts:[0..<141,141..<144])) == nil &&
              (try? FilmAtmosphereBridge.plan(["森林","沙漠"],cuts:[0..<72,72..<144])) == nil,
              "insufficient duration or unmodeled adjacent rooms never invent a bridge")
        Swift.print("PASS editable ambient bridges · continuous \(keep), 8 frame overlaps \(overlap), power deficit \(maximumPowerLoss), same-stream error \(maxContinuous), crossover error \(maxBridge), unchanged voice+score \(fixed.frames) stereo sample frames")
    }

    private static func unchangedRoomLayout(_ rooms:[AudioArrangement.Clip],prior:AudioArrangement) -> Bool {
        guard let id = prior.busList.last?.id else { return false }
        let entries = prior.clips.filter { $0.busID == id }
        return rooms.count == 3 && entries.count == 5 &&
            entries.allSatisfy{ $0.trimIn == 0 && $0.automation == nil }
    }
}
