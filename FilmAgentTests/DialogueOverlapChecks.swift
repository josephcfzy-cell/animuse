import Foundation

extension FilmAgentTests {
    static func dialogueOverlapChecks() async throws {
        let text = "剧情成片：12秒，【暮色竹林】固定机位小狐狸挥手，小兔点头。小兔反应特写。对白提前8帧，小狐狸问：“听见了”。小狐狸反应特写。对白提前8帧，小兔说：“听见了”。固定机位两人鞠躬。"
        let regular = text.replacingOccurrences(of:"对白提前8帧，",with:"")
        func board(_ plan:FilmAgentStory.VoicePlan) throws -> DirectorBoard {
            try plan.paced(FilmAgentStory.local(plan.story,actorIDs:[],hasBackdrop:false).board)
        }
        let plan = try FilmAgentStory.VoicePlan.parse(text)
        let shots = try board(plan), cuts = shots.cuts(12)
        let marked = try FilmDialogueOverlap.leads(plan,board:shots,seconds:12)
        let takes = try plan.scheduled(for:shots,seconds:12).slots(seconds:12)
        check(takes.count == 2 && marked.keys.sorted() == [0,1] && takes[0].frames.lowerBound+8 == cuts[2].lowerBound &&
              takes[1].frames.lowerBound+8 == cuts[4].lowerBound &&
              takes[0].frames.upperBound == cuts[2].upperBound && takes[1].frames.upperBound == cuts[4].upperBound &&
              takes[0].frames.upperBound < takes[1].frames.lowerBound,
              "real take starts move on the picture clock without overlapping stems")
        let quoted = try FilmAgentStory.VoicePlan.parse(regular.replacingOccurrences(of:"听见了",with:"对白提前8帧"))
        check(!FilmDialogueOverlap.hasRequest(quoted.story),"spoken words cannot change timing")
        for invalid in [
            text.replacingOccurrences(of:"12秒，",with:"12秒，台词不跨镜，"),
            text.replacingOccurrences(of:"对白提前8帧",with:"对白提前999帧"),
            text.replacingOccurrences(of:"对白提前8帧",with:"对白提前帧"),
            text.replacingOccurrences(of:"小兔反应特写",with:"小狐狸反应特写"),
            text.replacingOccurrences(of:"对白提前8帧，小狐狸",with:"【灯塔湾】对白提前8帧，小狐狸"),
            "剧情成片：8秒，对白提前8帧，小狐狸说：“听见了”。小兔点头。小狐狸挥手。"
        ] {
            let bad = try FilmAgentStory.VoicePlan.parse(invalid)
            do {
                _ = try bad.scheduled(for:board(bad),seconds:12).slots(seconds:12)
                fatalError("accepted invalid authored dialogue overlap")
            } catch is DirectionFailure { check(true,"illegal timing, forbidden crossing, absent named listener or new scene rejected") }
        }

        let vm = AppModel()
        vm.plannerKind = .cloud
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        if let folder = ProcessInfo.processInfo.environment["ANIMUSE_J_CUT_EXPORT"] {
            vm.outputFolder = URL(fileURLWithPath:folder,isDirectory:true)
        }
        await vm.runConversationFilm(.init(brief:text,localOnly:true),protocolClass:FilmFixture.self)
        check(vm.commits == 1 && FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0 &&
              vm.filmAgent.steps.filter { $0.contains("先听声") }.count == 2 &&
              !vm.filmAgent.steps.contains { $0.contains("调整为全景") } &&
              (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
              "J-cut succeeds with two deliberately retained offscreen reaction pictures: \(vm.notes) \(vm.filmAgent.steps)")

        let saved = vm.project
        let folder = ProjectStore.audioDirectory
        let pack = folder.appendingPathComponent("dialogue-overlap-roundtrip.animuse-pack")
        let mix = folder.appendingPathComponent(saved.audio!.fileName)
        try ProjectPack.save(saved,audioURL:mix,to:pack,sourceDirectory:folder)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:pack))
        let p = reopened.project
        let stems = p.audioArrangement!.fileClips
        check(p == saved && p.markersList.count == 6 && stems.count == 2 && reopened.sources.count == 2 &&
              stems.map(\.source.displayName) == ["本机小狐狸台词 · 镜3","本机小兔台词 · 镜5"],
              "the package retains the two editable takes and the speaking picture labels")
        for (i,stem) in stems.enumerated() {
            let stage = marked[i]!
            check(stem.start == p.frameClock.seconds(stage.audioStart) &&
                  p.markersList[stage.shot].time == p.frameClock.seconds(stage.pictureStart) &&
                  stem.start+stem.length > p.frameClock.seconds(stage.pictureStart),
                  "actual editable take crosses the correct cut")
            let dryURL = folder.appendingPathComponent(stem.source.fileName)
            let all = VoiceSamples.readWAV(dryURL,sampleRate:48_000)!
            let sample = stage.offscreen.count*2_000
            func rms(_ values:ArraySlice<Float>) -> Double {
                sqrt(values.reduce(0.0) { $0+Double($1)*Double($1) }/Double(values.count))
            }
            check(rms(all[(sample-2_000)..<sample]) > 0.10 && rms(all[sample..<(sample+2_000)]) > 0.10,
                  "separate high-energy dry intervals immediately before and after picture cut")
            let synthetic = folder.appendingPathComponent("j-cut-already-silent-\(i).wav")
            let noLead = [Float](repeating:0,count:sample*2) + [Float](repeating:0.22,count:4000)
            try VoiceSamples.writeWAV(synthetic,samples:noLead,sampleRate:48_000)
            do { _ = try FilmDialogueOverlap.audibleStart(stage,dry:synthetic); fatalError("credited a silent lead") }
            catch is DirectionFailure { check(true,"silence does not become an editorial overlap") }
            let beforeOnly = [Float](repeating:0.22,count:sample) + [Float](repeating:0,count:4000)
            try VoiceSamples.writeWAV(synthetic,samples:beforeOnly,sampleRate:48_000)
            do { _ = try FilmDialogueOverlap.audibleStart(stage,dry:synthetic); fatalError("credited no speech after cut") }
            catch is DirectionFailure { check(true,"a line wholly offscreen is not a dialogue lead") }
        }
        let old = try FilmAgentStory.VoicePlan.parse(regular)
        let baseline = AppModel()
        await baseline.runConversationFilm(.init(brief:regular,localOnly:true),protocolClass:FilmFixture.self)
        let stock = baseline.project
        func same(_ a:Track,_ b:Track) -> Bool {
            a.keys.count == b.keys.count && zip(a.keys,b.keys).allSatisfy {
                $0.time == $1.time && $0.value == $1.value && $0.easing == $1.easing
            }
        }
        check(baseline.commits == 1 && stock.markersList.map(\.time) == p.markersList.map(\.time) &&
              same(stock.camera.x,p.camera.x) && same(stock.camera.y,p.camera.y) && same(stock.camera.zoom,p.camera.zoom),
              "camera and cuts exactly match the ordinary version, not just similar pictures")
        let normal = try old.scheduled(for:board(old),seconds:12).slots(seconds:12)
        check(normal.map { $0.frames.lowerBound } == [cuts[2].lowerBound,cuts[4].lowerBound],
              "unmarked takes retain old audio timing")
        let invalidGeometry = text.replacingOccurrences(of:"小兔反应特写",with:"固定机位小兔反应特写")
        let invalidVM = AppModel()
        await invalidVM.runConversationFilm(.init(brief:invalidGeometry,localOnly:true),protocolClass:FilmFixture.self)
        check(invalidVM.commits == 0 && invalidVM.filmAgent.failure?.contains("把说话者完整留在画外") == true,
              "keep authored camera rather than secretly adjusting an incompatible reaction picture")
        print("PASS six-shot J cuts · sources and camera preserved · starts \(takes.map { $0.frames.lowerBound }), visible speakers at \(marked.values.sorted(by:{ $0.take < $1.take }).map(\.pictureStart))")
    }
}
