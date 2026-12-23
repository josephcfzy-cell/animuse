import Foundation

extension FilmAgentTests {
    static func dialogueOverlapChecks() async throws {
        let text = "剧情成片：12秒，【暮色竹林】固定机位小狐狸挥手，小兔点头。小兔反应特写。对白提前8帧，小狐狸问：“听见了”。小狐狸反应特写。对白提前8帧，小兔说：“听见了”。固定机位两人鞠躬。"
        let regular = text.replacingOccurrences(of:"对白提前8帧，",with:"")
        func board(_ plan:FilmAgentStory.VoicePlan) throws -> DirectorBoard {
            try plan.paced(StockStory.script(plan.story,actorIDs:[],hasBackdrop:false).board)
        }
        let plan = try FilmAgentStory.VoicePlan.parse(text)
        let shots = try board(plan), cuts = shots.cuts(12)
        let marked = try FilmDialogueOverlap.edits(plan,board:shots,seconds:12)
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

        // The offline install route was removed upstream (5c10e5e). The same
        // authored board is now served by the cloud fixture and validated by
        // the production pipeline: board, one scenery turn, two drawings.
        let vm = AppModel()
        vm.plannerKind = .cloud
        vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try board(plan)]); MiMoOfflineProtocol.reset()
        if let folder = ProcessInfo.processInfo.environment["ANIMUSE_J_CUT_EXPORT"] {
            vm.outputFolder = URL(fileURLWithPath:folder,isDirectory:true)
        }
        FileHandle.standardError.write(Data("overlap: run text\n".utf8))
        await vm.runConversationFilm(.init(brief:text),protocolClass:FilmFixture.self)
        FileHandle.standardError.write(Data("overlap: run done\n".utf8))
        check(vm.commits == 1 && FilmFixture.calls.count == 5 && MiMoOfflineProtocol.calls == 0 &&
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
            check(stem.start == p.frameClock.seconds(stage.window.lowerBound) &&
                  p.markersList[stage.shot].time == p.frameClock.seconds(stage.cut) &&
                  stem.start+stem.length > p.frameClock.seconds(stage.cut),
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
            do { _ = try FilmDialogueOverlap.place(stage,dry:synthetic); fatalError("credited a silent lead") }
            catch is DirectionFailure { check(true,"silence does not become an editorial overlap") }
            let beforeOnly = [Float](repeating:0.22,count:sample) + [Float](repeating:0,count:4000)
            try VoiceSamples.writeWAV(synthetic,samples:beforeOnly,sampleRate:48_000)
            do { _ = try FilmDialogueOverlap.place(stage,dry:synthetic); fatalError("credited no speech after cut") }
            catch is DirectionFailure { check(true,"a line wholly offscreen is not a dialogue lead") }
        }
        let old = try FilmAgentStory.VoicePlan.parse(regular)
        let baseline = AppModel()
        baseline.plannerKind = .cloud
        baseline.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try board(old)]); MiMoOfflineProtocol.reset()
        await baseline.runConversationFilm(.init(brief:regular),protocolClass:FilmFixture.self)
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
        invalidVM.plannerKind = .cloud
        invalidVM.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try board(try FilmAgentStory.VoicePlan.parse(invalidGeometry))]); MiMoOfflineProtocol.reset()
        await invalidVM.runConversationFilm(.init(brief:invalidGeometry),protocolClass:FilmFixture.self)
        check(invalidVM.commits == 0 && invalidVM.filmAgent.failure?.contains("把说话者完整留在画外") == true,
              "keep authored camera rather than secretly adjusting an incompatible reaction picture")
        print("PASS six-shot J cuts · sources and camera preserved · starts \(takes.map { $0.frames.lowerBound }), visible speakers at \(marked.values.sorted(by:{ $0.take < $1.take }).map(\.cut))")
    }
}

extension FilmAgentTests {
    static func dialogueTailChecks() async throws {
        let text = "剧情成片：12秒，【暮色竹林】固定机位小狐狸挥手，小兔点头。对白延续8帧，小狐狸问：“听见了”。小兔反应特写。对白延续8帧，小兔说：“听见了”。小狐狸反应特写。固定机位两人鞠躬。"
        let regular = text.replacingOccurrences(of:"对白延续8帧，",with:"")
        func board(_ plan:FilmAgentStory.VoicePlan) throws -> DirectorBoard {
            try plan.paced(StockStory.script(plan.story,actorIDs:[],hasBackdrop:false).board)
        }
        let plan = try FilmAgentStory.VoicePlan.parse(text)
        let shots = try board(plan), cuts = shots.cuts(12)
        let edits = try FilmDialogueOverlap.edits(plan,board:shots,seconds:12)
        let slots = try plan.scheduled(for:shots,seconds:12).slots(seconds:12)
        check(slots.count == 2 && edits.count == 2 && edits.values.allSatisfy(\.trailing) &&
              slots[0].frames == cuts[1].lowerBound..<(cuts[1].upperBound+8) &&
              slots[1].frames == cuts[3].lowerBound..<(cuts[3].upperBound+8),
              "reserve L-cut windows, with the original speaker and eight reaction frames")
        let quoted = try FilmAgentStory.VoicePlan.parse(regular.replacingOccurrences(of:"听见了",with:"对白延续8帧"))
        check(!FilmDialogueOverlap.hasRequest(quoted.story),"quoted tail direction is inert")
        for invalid in [
            text.replacingOccurrences(of:"12秒，",with:"12秒，台词不跨镜，"),
            text.replacingOccurrences(of:"对白延续8帧",with:"对白延续19帧"),
            text.replacingOccurrences(of:"对白延续8帧",with:"对白延续3帧"),
            text.replacingOccurrences(of:"对白延续8帧",with:"对白延续8帧，对白提前4帧"),
            text.replacingOccurrences(of:"对白延续8帧",with:"对白延续8.1帧"),
            text.replacingOccurrences(of:"小兔反应特写",with:"小狐狸反应特写"),
            text.replacingOccurrences(of:"小兔反应特写",with:"【灯塔湾】小兔反应特写"),
            text.replacingOccurrences(of:"小兔反应特写",with:"小兔反应特写，小兔问：“听见了”"),
            text.replacingOccurrences(of:"小狐狸问",with:"旁白说"),
            "剧情成片：8秒，小狐狸点头。小兔挥手。对白延续8帧，小狐狸说：“听见了”。"
        ] {
            let bad = try FilmAgentStory.VoicePlan.parse(invalid)
            do {
                _ = try bad.scheduled(for:board(bad),seconds:12).slots(seconds:12)
                fatalError("accepted bad tail direction: \(invalid)")
            } catch is DirectionFailure { check(true,"reject unsafe or contradictory L cut") }
        }
        let vm = AppModel()
        vm.plannerKind = .cloud
        vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try board(plan)]); MiMoOfflineProtocol.reset()
        if let folder = ProcessInfo.processInfo.environment["ANIMUSE_L_CUT_EXPORT"] {
            vm.outputFolder = URL(fileURLWithPath:folder,isDirectory:true)
        }
        await vm.runConversationFilm(.init(brief:text),protocolClass:FilmFixture.self)
        check(vm.commits == 1 && FilmFixture.calls.count == 5 && MiMoOfflineProtocol.calls == 0 &&
              vm.filmAgent.steps.filter { $0.contains("切到听者") }.count == 2 &&
              !vm.filmAgent.steps.contains { $0.contains("调整为全景") } &&
              (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
              "L cuts failed: \(vm.notes) \(vm.filmAgent.steps)")
        let saved = vm.project, folder = ProjectStore.audioDirectory
        let pack = folder.appendingPathComponent("dialogue-tail-roundtrip.animuse-pack")
        FileHandle.standardError.write(Data("tail: before save\n".utf8))
        try ProjectPack.save(saved,audioURL:folder.appendingPathComponent(saved.audio!.fileName),to:pack,sourceDirectory:folder)
        FileHandle.standardError.write(Data("tail: after save\n".utf8))
        let reopened = try ProjectPack.loadSources(Data(contentsOf:pack))
        FileHandle.standardError.write(Data("tail: after load\n".utf8))
        let p = reopened.project, stems = p.audioArrangement!.fileClips
        check(p == saved && p.markersList.count == 6 && stems.count == 2 && reopened.sources.count == 2 &&
              stems.map(\.source.displayName) == ["本机小狐狸台词 · 镜2","本机小兔台词 · 镜4"],
              "L cuts keep original picture labels on independently editable stems through reopen")
        let baseline = AppModel()
        baseline.plannerKind = .cloud
        baseline.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        let oldPlan = try FilmAgentStory.VoicePlan.parse(regular)
        FilmFixture.reset(boards:[try board(oldPlan)]); MiMoOfflineProtocol.reset()
        await baseline.runConversationFilm(.init(brief:regular),protocolClass:FilmFixture.self)
        let stock = baseline.project
        func same(_ a:Track,_ b:Track) -> Bool {
            a.keys.count == b.keys.count && zip(a.keys,b.keys).allSatisfy {
                $0.time == $1.time && $0.value == $1.value && $0.easing == $1.easing
            }
        }
        check(baseline.commits == 1 && stock.markersList.map(\.time) == p.markersList.map(\.time) &&
              same(stock.camera.x,p.camera.x) && same(stock.camera.y,p.camera.y) && same(stock.camera.zoom,p.camera.zoom),
              "L cut never moves camera or recuts picture")
        for (i,stem) in stems.enumerated() {
            let edit = edits[i]!, start = Int((stem.start*24).rounded())
            let original = stock.audioArrangement!.fileClips[i]
            let raw = try Data(contentsOf:folder.appendingPathComponent(stem.source.fileName))
            let originalRaw = try Data(contentsOf:folder.appendingPathComponent(original.source.fileName))
            check(raw == originalRaw && start == edit.cut-6 && abs(stem.start+stem.length-p.frameClock.seconds(edit.cut+8)) < 1e-8,
                  "whole compact 14-frame take slides without changing a sample")
            let who = shots.cast[i].name+" · 口型"
            let after = p.layers.first { $0.name == who }!.anim.switchIndex
            let before = stock.layers.first { $0.name == who }!.anim.switchIndex
            for f in 0..<14 {
                check(after.value(at:p.frameClock.seconds(start+f)) == before.value(at:p.frameClock.seconds(edit.picture.lowerBound+f)),
                      "mouth follows every moved frame")
            }
            check(after.value(at:p.frameClock.seconds(edit.cut-1)) > 0 && after.value(at:p.frameClock.seconds(edit.cut)) > 0 &&
                  after.value(at:p.frameClock.seconds(edit.cut+8)) == 0,"switch open across cut, restored after actual dry take")
        }
        let dry = folder.appendingPathComponent("lcut-silence.wav")
        let edit = edits[0]!
        for f in [5,6,13] {
            var pcm = [Float](repeating:0.2,count:14*2000)
            for j in f*2000..<(f+1)*2000 { pcm[j] = 0 }
            try VoiceSamples.writeWAV(dry,samples:pcm,sampleRate:48_000)
            do { _ = try FilmDialogueOverlap.place(edit,dry:dry); fatalError("accepted silent L-cut seam") }
            catch is DirectionFailure { check(true,"reject silence across the cut and on the last requested frame") }
        }
        for bad in [text.replacingOccurrences(of:"小兔反应特写",with:"固定机位小兔反应特写"),
                    text.replacingOccurrences(of:"对白延续8帧",with:"对白延续18帧")] {
            let blocked = AppModel()
            blocked.plannerKind = .cloud
            blocked.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            // The bad variant must be authored from its own brief: the fault
            // (fixed listener lens / overlong tail) lives in the board the
            // pipeline validates, not just in the prose.
            FilmFixture.reset(boards:[try board(try FilmAgentStory.VoicePlan.parse(bad))]); MiMoOfflineProtocol.reset()
            await blocked.runConversationFilm(.init(brief:bad),protocolClass:FilmFixture.self)
            check(blocked.commits == 0 && blocked.filmAgent.failure != nil,"unsafe lens or an all-offscreen take must not install")
        }
        // A single drawn performer can finish a line over a reaction
        // and begin the next one before the return cut. Acting belongs to
        // the two *picture* shots even though neither dry take starts there.
        let mixed = "剧情成片：12秒，【灯塔湾】林舟和阿洛站在栈桥边。对白延续8帧，林舟担心地问：“听见了”。阿洛反应特写。对白提前8帧，林舟微笑着回答：“听见了”。阿洛笑着说：“听见了”。两人一起挥手，镜头拉远。"
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        let drawn = AppModel()
        drawn.plannerKind = .cloud
        drawn.cloudBaseURL = "https://example.invalid/drawn-acting"
        await drawn.runConversationFilm(.init(brief:mixed),protocolClass:FilmFixture.self)
        let messages = FilmFixture.calls
        check(drawn.commits == 1 && messages.count == 5 && !messages.contains { $0.contains("听见了") } &&
              MiMoOfflineProtocol.calls == 0 && drawn.filmAgent.steps.contains { $0.contains("先听声") } &&
              drawn.filmAgent.steps.contains { $0.contains("切到听者") } &&
              drawn.project.layers.filter { $0.tags.contains("film-mouth-expression") }.count == 8,
              "intercepted drawn performer crosses both sides of a reaction without sharing dialogue: \(drawn.notes) \(drawn.filmAgent.steps)")
        let stemList = drawn.project.audioArrangement!.fileClips
        let close = drawn.project.markersList.map { Int(($0.time*24).rounded()) }
        check(stemList.count == 3 && stemList.map { Int(($0.start*24).rounded()) } == [close[2]-6,close[3]-8,close[4]] &&
              stemList.map(\.source.displayName) == ["本机林舟台词 · 镜2","本机林舟台词 · 镜4","本机阿洛台词 · 镜5"],
              "same actor stays on two distinct picture credits and the other actor remains on the default clock")
        let crowded = try FilmAgentStory.VoicePlan.parse(mixed.replacingOccurrences(of:"8帧",with:"18帧"))
        do {
            _ = try crowded.scheduled(for:crowded.paced(DrawnVoiceFixture.board),seconds:6)
            fatalError("accepted overlapping L/J takes on one reaction")
        } catch is DirectionFailure { check(true,"shared insert must leave a reaction gap") }
        print("PASS six-shot L cuts · windows \(cuts) · stem starts \(stems.map { Int(($0.start*24).rounded()) }) · unaltered stem bytes, camera, edits and co-timed mouth")
    }
}
