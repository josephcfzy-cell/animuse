import Foundation

extension FilmAgentTests {
    static func dialogueMixChecks() async throws {
        let property = "对白优先混音"
        let story = "剧情成片：12秒，【雨夜街道】固定机位小狐狸挥手，小兔点头。对白延续8帧，小狐狸问：“听见了”。小兔反应特写。对白提前8帧，小狐狸说：“听见了”。【灯塔湾】固定机位小兔鞠躬。固定机位两人挥手。"
        let marked = story.replacingOccurrences(of:"12秒，",with:"12秒，"+property+"，")
        guard let brief = DirectorRequest.agentFilmBrief("Agent："+marked) else { throw DirectionFailure("missing Agent route") }
        let parsed = try FilmAgentStory.VoicePlan.parse(brief)
        let directive = FilmDialogueMix.directive(parsed.story)
        let ordinary = try FilmAgentStory.VoicePlan.parse(story)
        check(directive.enabled && directive.story == ordinary.story && parsed.cues.count == 2 &&
              parsed.cues.map(\.text) == ordinary.cues.map(\.text),"routing flag leaves all shot and speech words intact")
        let quoted = try FilmAgentStory.VoicePlan.parse(story.replacingOccurrences(of:"听见了",with:property))
        check(!FilmDialogueMix.directive(quoted.story).enabled,"words spoken by the actor never request a mixer action")
        // Offline installs were removed upstream (5c10e5e): run the same
        // authored board through the cloud fixture. Two scenery turns cover
        // 雨夜街道 and 灯塔湾, plus one board and two drawings.
        let vm = AppModel()
        vm.plannerKind = .cloud
        vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try parsed.paced(StockStory.script(parsed.story,actorIDs:[],hasBackdrop:false).board)])
        MiMoOfflineProtocol.reset()
        let path = ProcessInfo.processInfo.environment["ANIMUSE_DIALOGUE_MIX_EXPORT"]
        if let path { vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true) }
        await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
        check(vm.commits == 1 && FilmFixture.calls.count == 6 && MiMoOfflineProtocol.calls == 0 &&
              vm.filmAgent.steps.contains { $0.contains("对白优先混音 · 2 段发声") } &&
              vm.filmAgent.steps.contains { $0.contains("先听声") } && vm.filmAgent.steps.contains { $0.contains("切到听者") } &&
              (path == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
              "native film through J/L cuts: \(vm.notes) \(vm.filmAgent.steps)")
        let saved = vm.project, directory = ProjectStore.audioDirectory
        let master = directory.appendingPathComponent(saved.audio!.fileName)
        let pack = directory.appendingPathComponent("ducking-reopen.animuse-pack")
        try ProjectPack.save(saved,audioURL:master,to:pack,sourceDirectory:directory)
        let readback = try ProjectPack.loadSources(Data(contentsOf:pack))
        let p = readback.project, mix = p.audioArrangement!
        check(p == saved && readback.sources.count == 2 && mix.isPublished(in:p) &&
              mix.busList.map(\.name) == ["对白","配乐","环境"] &&
              mix.busList.map { $0.automation?.gain.count ?? 0 } == [0,9,9] &&
              mix.fileClips.count == 2 && mix.fileClips.allSatisfy { $0.busID == mix.bus(slot:1)?.id },
              "three editable buses, exact automation and two independent owned dry sources reopen")
        let music = mix.bus(slot:2)!, room = mix.bus(slot:3)!
        check(mix.clips.filter { $0.score?.kind == .rain || $0.score?.kind == .surf }.count == 2 &&
              mix.clips.filter { $0.score != nil }.allSatisfy { c in
                  c.score?.duck == 0 && (c.busID == ((c.score?.kind == .rain || c.score?.kind == .surf) ? room.id : music.id))
              },"rain and surf separated from music; disable legacy sidechain once, not twice")
        var musicCurve = AudioArrangement.Automation.Cursor(music.automation,lane:.gain)
        var roomCurve = AudioArrangement.Automation.Cursor(room.automation,lane:.gain)
        let cuts = p.markersList.map { Int(($0.time*24).rounded()) }
        let starts = mix.fileClips.map { Int(($0.start*24).rounded()) }
        check(starts == [cuts[2]-6,cuts[3]-8] && cuts.count == 6,"use true placed starts for L and J stems")
        for frame in [cuts[2]-1,cuts[2],cuts[2]+7,cuts[3]-6,cuts[3]-1,cuts[3]] {
            check(musicCurve.value(at:frame*2_000+400) == 0.48 && roomCurve.value(at:frame*2_000+400) == 0.75,
                  "protected audio across picture edit F\(frame)")
        }
        for frame in [0,cuts[2]+17,cuts[3]+17,287] {
            check(musicCurve.value(at:frame*2_000) == 1 && roomCurve.value(at:frame*2_000) == 1,"space to breathe outside actual phrase")
        }

        func render(_ value:AudioArrangement) throws -> AudioMixEngine.Output {
            try AudioMixEngine.render(value,duration:p.duration) { source,range,write in
                guard let data = readback.sources[source.fileName],
                      let pcm = VoiceSamples.decodeWAV(data,sampleRate:48_000,channels:1),
                      pcm.count >= range.upperBound else { throw DirectionFailure("dry archive source missing or malformed") }
                for start in stride(from:range.lowerBound,to:range.upperBound,by:2033) {
                    try write(pcm[start..<min(start+2033,range.upperBound)].flatMap { [$0,$0] })
                }
            }
        }
        func solo(_ bus:AudioArrangement.Bus, unprotected:Bool = false) throws -> AudioMixEngine.Output {
            var modified = mix
            try modified.editBus(.update(bus.id,.solo(true)))
            if unprotected { try modified.editBus(.update(bus.id,.automate(.gain,.clear))) }
            return try render(modified)
        }
        let voice = try solo(mix.bus(slot:1)!), score = try solo(music), atmosphere = try solo(room)
        let bareMusic = try solo(music,unprotected:true), bareRoom = try solo(room,unprotected:true)
        let full = try render(mix), reference = VoiceSamples.readWAV(master,sampleRate:48_000,channels:2)!
        var without = AudioArrangement(clips:mix.fileClips)
        for i in without.clips.indices { without.clips[i].busID = nil }
        let exactVoice = try render(without)
        check(voice.samples == exactVoice.samples && [voice,score,atmosphere,bareMusic,bareRoom,full].allSatisfy { $0.scale == 1 },
              "compensating layers leave dry voice bit-for-bit on both channels")
        var maxPrint = 0.0, maxParts = 0.0, maxGains = 0.0
        for tick in 0..<full.frames {
            let m = Float(musicCurve.value(at:tick)), a = Float(roomCurve.value(at:tick))
            for i in [2*tick,2*tick+1] {
                maxPrint = max(maxPrint,abs(Double(full.samples[i]-reference[i])))
                maxParts = max(maxParts,abs(Double(full.samples[i]-(voice.samples[i]+score.samples[i]+atmosphere.samples[i]))))
                maxGains = max(maxGains,abs(Double(score.samples[i]-m*bareMusic.samples[i])),
                    abs(Double(atmosphere.samples[i]-a*bareRoom.samples[i])))
            }
        }
        check(maxPrint <= 1.0/32767+1e-7 && maxParts < 1e-7 && maxGains < 1e-7,
              "all 1,152,000 samples match export, solo sum and single envelope")
        if let path {
            let target = URL(fileURLWithPath:path,isDirectory:true)
            for (name,signal) in [("Dialogue",voice),("Music",score),("Room",atmosphere),("MusicBare",bareMusic),("RoomBare",bareRoom)] {
                try signal.write(to:target.appendingPathComponent(name+".wav"))
            }
        }
        let blocked = AppModel()
        blocked.plannerKind = .cloud
        FilmFixture.reset(boards:[try parsed.paced(StockStory.script(parsed.story,actorIDs:[],hasBackdrop:false).board)])
        MiMoOfflineProtocol.reset()
        await blocked.runConversationFilm(.init(brief:marked.replacingOccurrences(of:"12秒，",with:"12秒，不要配乐，")),protocolClass:FilmFixture.self)
        check(blocked.commits == 0 && blocked.filmAgent.failure?.contains("需要本次成片的台词和配乐") == true &&
              FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0,"conflicting override stops before a provider request or save")

        // Removing a source or substituting a same-named URL is not
        // permission to derive keys from an imported master.
        var sourceDraft = mix
        sourceDraft.buses = nil
        for i in sourceDraft.clips.indices { sourceDraft.clips[i].busID = nil }
        let dry = Dictionary(uniqueKeysWithValues:sourceDraft.fileClips.map {
            ($0.id,directory.appendingPathComponent($0.source.fileName))
        })
        for altered in [[:],dry.mapValues { $0.deletingLastPathComponent().appendingPathComponent("foreign.wav") }] {
            do {
                _ = try FilmDialogueMix.arrange(sourceDraft,dry:altered,duration:p.duration)
                fatalError("accepted unowned dry source")
            } catch is DirectionFailure { check(true,"only exact dry stems in the current job") }
        }
        print("PASS dialogue first · \(full.frames) stereo sample frames · two J/L-protected regions · starts \(starts) and cuts \(cuts) · print error \(maxPrint), stem error \(maxParts), envelope error \(maxGains)")
    }
}
