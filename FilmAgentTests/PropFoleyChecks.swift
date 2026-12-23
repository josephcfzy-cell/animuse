import Foundation

extension FilmAgentTests {
    static func propFoleyChecks() async throws {
        let story = "剧情成片：10秒，对白优先混音，【海边日落】固定机位小狐狸拿着星星。固定机位小狐狸把星星抛给小兔。小兔说：“听见了”。固定机位小兔把星星抛给小狐狸。固定机位小狐狸点头。"
        let marked = story.replacingOccurrences(of:"10秒，",with:"10秒，接住拟音，")
        let path = ProcessInfo.processInfo.environment["ANIMUSE_PROP_FOLEY_EXPORT"]
        let target = path.map { URL(fileURLWithPath:$0,isDirectory:true) }
        let directory = ProjectStore.audioDirectory
        func run(_ text:String,out:URL? = nil,preview:Bool = false,failSave:Bool = false) async throws -> AppModel {
            guard let brief = DirectorRequest.agentFilmBrief("Agent："+text) else { throw DirectionFailure("missing Agent film route") }
            let vm = AppModel()
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            vm.outputFolder = out
            vm.failureAtSave = failSave
            // Offline installs were removed upstream (5c10e5e); the scripted
            // storyboard turn now feeds the same pipeline.
            let plan = try FilmAgentStory.VoicePlan.parse(brief)
            FilmFixture.reset(boards:[try StockStory.script(StockStory.directedStory(plan),actorIDs:[],hasBackdrop:false).board])
            MiMoOfflineProtocol.reset()
            await vm.runConversationFilm(.init(brief:brief),assets:.init(previewOnly:preview),protocolClass:FilmFixture.self)
            return vm
        }
        FilmFixture.reset()
        let voice = try FilmAgentStory.VoicePlan.parse(marked)
        let duck = FilmDialogueMix.directive(voice.story)
        let flag = FilmPropFoley.directive(duck.story)
        check(duck.enabled && flag.enabled && !flag.story.contains("接住拟音") &&
              voice.cues.map(\.text) == ["听见了"],"head option is consumed without changing dialogue")
        let quotation = try FilmAgentStory.VoicePlan.parse(story.replacingOccurrences(of:"听见了",with:"接住拟音，继续"))
        check(!FilmPropFoley.directive(FilmDialogueMix.directive(quotation.story).story).enabled &&
              !FilmPropFoley.directive("剧情成片：8秒，小狐狸拿着星星。接住拟音，小狐狸点头。").enabled,
              "spoken or later-shot text cannot add sound to the film")
        let vm = try await run(marked,out:target)
        guard vm.commits == 1, let mix = vm.project.audioArrangement, let printTrack = vm.project.audio else {
            throw DirectionFailure("foley pipeline failed: \(vm.notes) \(vm.filmAgent.steps)")
        }
        let p = vm.project
        // board + review + scenery + one prop drawing + two actor drawings
        check(FilmFixture.calls.count == 6 && (target == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
              "real Agent route completes through the intercepted pipeline with native project, audio and delivery")
        let baseline = try await run(story)
        guard baseline.commits == 1, let prior = baseline.project.audioArrangement else {
            throw DirectionFailure("baseline pipeline failed: \(baseline.notes)")
        }
        let pack = directory.appendingPathComponent("foley-reopen.animuse-pack")
        try ProjectPack.save(p,audioURL:directory.appendingPathComponent(printTrack.fileName),to:pack,sourceDirectory:directory)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:pack))
        let bus = mix.busList.last!
        let foley = mix.fileClips.filter { $0.busID == bus.id }
        check(reopened.project == p && reopened.sources.count == 3 && mix.isPublished(in:p) &&
              foley.count == 2 && mix.busList.map(\.name) == ["对白","配乐","环境","拟音"] &&
              prior.busList.map(\.automation) == mix.busList.dropLast().map(\.automation),
              "separate editable Foley takes, original voice, and exact original gain automation round-trip")
        let printStats = vm.filmAgent.steps.filter { $0.contains("段发声") }
        check(printStats == baseline.filmAgent.steps.filter{ $0.contains("段发声") },
              "the sound effects do not start or change dialogue detection")
        let layer = p.layers.first { $0.tags.contains("film-prop:star") }!
        let oldLayer = baseline.project.layers.first { $0.tags.contains("film-prop:star") }!
        func unstamp(_ track:Track) -> Track {
            var out = track
            let id = UUID(uuidString:"00000000-0000-0000-0000-000000000000")!
            for i in out.keys.indices { out.keys[i].id = id }
            return out
        }
        let cameras:[KeyPath<CameraAnimation,Track>] = [\.x,\.y,\.zoom]
        check(cameras.allSatisfy { unstamp(p.camera[keyPath:$0]) == unstamp(baseline.project.camera[keyPath:$0]) } &&
              [layer.anim.x,layer.anim.y,layer.anim.rotation,layer.anim.opacity].map(unstamp) ==
              [oldLayer.anim.x,oldLayer.anim.y,oldLayer.anim.rotation,oldLayer.anim.opacity].map(unstamp) &&
              p.markersList.map(\.time) == baseline.project.markersList.map(\.time) &&
              p.markersList.map(\.name) == baseline.project.markersList.map(\.name),
              "Foley cannot change cuts, hand trajectory or camera")
        let board = voice.paced(try StockStory.script(flag.story,actorIDs:[],hasBackdrop:false).board)
        let cuts = board.cuts(10)
        let expected = [1,3].map { k in cuts[k].upperBound - 1 - Int((0.22 * Double(cuts[k].count-1)).rounded()) }
        let hands = ["小兔","小狐狸"].map { name in p.layers.first { $0.name == name+" · 近臂" }! }
        var witness = [[String:Any]]()
        for (i,clip) in foley.enumerated() {
            let frame = expected[i], t = p.frameClock.seconds(frame)
            let pose = Pose(project:p,time:t), hand = hands[i]
            let point = pose.layerTransform[layer.id]!.apply(layer.pivot)
            let actual = pose.layerTransform[hand.id]!.apply(Vec2(hand.bounds.center.x,hand.bounds.maxY+22))
            let x = 960+(point.x-pose.camera.center.x)*pose.camera.zoom
            let y = 540+(point.y-pose.camera.center.y)*pose.camera.zoom
            let sound = reopened.sources[clip.source.fileName]!
            let mono = VoiceSamples.decodeWAV(sound,sampleRate:48_000,channels:1)!
            check(clip.start == t && clip.playbackFrames == 11_520 && clip.trimIn == 0 &&
                  point.distance(to:actual) < 1e-7 && abs(clip.pan-0.68*(x/960-1)) < 1e-12 &&
                  mono.first == 0 && mono.last == 0 && mono.prefix(2000).max()! > 0.1 &&
                  vm.filmAgent.steps.contains(where:{ $0.contains(clip.source.displayName) && $0.hasSuffix("F"+String(frame)) }),
                  "cue \(i) uses exact hand, frame, pan and independently owned PCM")
            witness.append(["frame":frame,"x":x,"y":y,"pan":clip.pan,"gain":clip.gain,"file":"Strike\(i).wav"])
            if let target { try sound.write(to:target.appendingPathComponent("Strike\(i).wav")) }
        }
        check(foley[0].pan > 0.1 && foley[1].pan < -0.1,"opposite camera sides yield opposite stereo emphasis")
        func render(_ draft:AudioArrangement) throws -> AudioMixEngine.Output {
            try AudioMixEngine.render(draft,duration:p.duration) { source,window,append in
                guard let mono = VoiceSamples.readWAV(directory.appendingPathComponent(source.fileName),sampleRate:48_000)
                else { throw DirectionFailure("test dry stem missing") }
                try append(mono[window].flatMap { [$0,$0] })
            }
        }
        var muted = mix
        try muted.editBus(.update(bus.id,.muted(true)))
        let ordinary = try render(prior), isolatedMute = try render(muted), full = try render(mix)
        check(ordinary.samples == isolatedMute.samples && full.scale == 1 && ordinary.scale == 1,
              "mute just Foley in the existing mixer, revealing the exact original entire mix")
        let support = expected.map { ($0*2000)..<($0*2000+11_520) }
        var changed = 0
        for f in 0..<full.frames {
            let i = f*2
            if full.samples[i] != ordinary.samples[i] || full.samples[i+1] != ordinary.samples[i+1] {
                guard support.contains(where:{ $0.contains(f) }) else { throw DirectionFailure("altered original mix at sample \(f)") }
                changed += 1
            }
        }
        check(changed > 20_000,"wave differences confined to the two requested exact-frame cues")
        if let target {
            try ordinary.write(to:target.appendingPathComponent("OriginalMix.wav"))
            try JSONSerialization.data(withJSONObject:witness,options:[.prettyPrinted,.sortedKeys])
                .write(to:target.appendingPathComponent("foley-witness.json"))
        }
        var off = p
        off.camera.x.setKey(time:foley[0].start,value:-2000,easing:.segmentStep)
        check((try? FilmPropFoley.plan(board,seconds:10,in:off)) == nil,"refuse contact outside the final framing")
        var forged = p
        let q = forged.layerIndex(layer.id)!
        forged.layers[q].tags.removeAll { $0.hasPrefix("film-catch:") }
        forged.layers[q].tags.append(FilmPropFoley.tag(shot:1,frame:expected[0]-3,giver:0,receiver:1,grip:.layer(hands[0].id)))
        check((try? FilmPropFoley.plan(board,seconds:10,in:forged)) == nil,"reject a fake earlier frame without the native contact anchor")
        var moved = p
        let arm = moved.layerIndex(hands[0].id)!
        moved.layers[arm].anim.x.setKey(time:foley[0].start,value:81,easing:.segmentStep)
        check((try? FilmPropFoley.plan(board,seconds:10,in:moved)) == nil,"a well-timed prop without continued grip ownership fails closed")
        let quiet = try await run("剧情成片：6秒，接住拟音，静音，固定机位小狐狸把星星抛给小兔。固定机位小兔点头。")
        check(quiet.commits == 0 && quiet.filmAgent.failure?.contains("冲突") == true,"silent request rejects sound before rendering")
        let noTransfer = try await run("剧情成片：6秒，接住拟音，【暮色竹林】固定机位小狐狸点头。固定机位小狐狸回望。")
        check(noTransfer.commits == 0 && noTransfer.filmAgent.failure?.contains("抛接") == true,
              "no estimated sound or false success when there is no handoff")
        let existing = Set(try FileManager.default.contentsOfDirectory(atPath:directory.path))
        let preview = try await run(marked,preview:true)
        let failSave = try await run(marked,failSave:true)
        let after = Set(try FileManager.default.contentsOfDirectory(atPath:directory.path))
        check(preview.commits == 0 && preview.filmAgent.steps.contains(where:{ $0.contains("仅预演，不写音轨") }) &&
              failSave.commits == 0 && failSave.filmAgent.failure?.contains("保存失败") == true &&
              // Both runs reach the storyboard and artwork turns on the cloud
              // pipeline; neither may leave a file behind.
              after == existing,
              "preview stays silent; failed save removes every staged take without changing the prior project (preview commits \(preview.commits) failSave \(String(describing: failSave.filmAgent.failure)) leftovers \(after.subtracting(existing)) preview only \(preview.filmAgent.steps.contains(where:{ $0.contains("仅预演，不写音轨") }))): \(preview.filmAgent.steps.suffix(6))")
        print("PASS prop catch foley · \(changed) changed stereo sample positions only in cues \(expected) · pan \(foley.map(\.pan))")
    }
}
