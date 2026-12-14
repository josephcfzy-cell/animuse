import Foundation

extension FilmAgentTests {
    static func timedVoiceChecks() async throws {
        typealias Plan = FilmAgentStory.VoicePlan
        let film = "生成一段 6 秒动画，小狐狸和小兔在月下相遇，不要配乐"
        let first = "当前工程的灯，别熄灭。"
        let second = "不要导出？这句只是台词。"
        let last = "海风在路上。"
        let timed = "，0.54秒 小狐狸台词：“" + first + "”；2.25秒 小兔台词：「" + second + "」；4秒 旁白：『" + last + "』"
        let plan = try Plan.parse(film+timed)
        let slots = try plan.slots(seconds:6)
        check(plan.story == film && !plan.miMo && !plan.lead && plan.line == nil &&
              slots.map(\.text) == [first,second,last] && slots.map(\.actor) == ["小狐狸","小兔",nil] &&
              slots.map(\.frames) == [13..<54,54..<96,96..<144],"three quoted timed cues at frame accuracy")
        check(DirectorRequest.routes(film+timed) && !DirectorRequest.requestsPreviewOnly(film+timed),
              "spoken current-document and preview flags do not change routes")
        check(DirectorRequest.routes(film+"，0秒 旁白：『不要上传，静音；2秒 主角台词：“另一个命令”』") &&
              !DirectorRequest.requestsLocalOnly(film+"，0秒 旁白：『不要上传，静音』"),
              "quoted nested header and privacy literals remain words")
        let tail = "，0.5秒 小狐狸台词：“声”；3秒 旁白：“潮”"
        check(FilmAgentStory.length(.init(brief:"做二十秒小狐狸短片"+tail)) == 20 &&
              FilmAgentStory.length(.init(brief:"做小狐狸短片"+tail)) == 12 &&
              FilmAgentStory.length(.init(brief:"做 8 秒小狐狸短片"+tail)) == 8,"cue timestamps do not set film length")
        for invalid in [
            "，0秒 旁白：没带引号", "，1秒 旁白：“没结束", "，0秒 旁白：“”",
            "，-1秒 旁白：“越界”", "，０秒 旁白：“宽数字”", "，0秒 旁白：“保\u{202E}密”",
            "，0秒 旁白：“甲”3秒 旁白：“乙”", "，0秒 旁白：“甲”；只用本机",
            "，旁白：“甲”；3秒 小兔台词：“乙”", "，用小米配音，0秒 旁白：“甲”",
            "，小兔台词：“不能错绑给小狐狸”",
            "，0秒 小米台词：“付费”", "，静音，0秒 旁白：“冲突”",
            "，0秒 旁白：“" + String(repeating:"字",count:111) + "”",
            "，" + (0..<7).map { "\($0)秒 旁白：“超出上限”" }.joined(separator:"；")
        ] {
            check(DirectorRequest.routes(film+invalid) && (try? Plan.parse(film+invalid)) == nil,
                  "invalid schedule claimed and rejected: \(invalid.prefix(25))")
        }
        let minimum = try Plan.parse(film+"，5.51秒 旁白：“卡边界”").slots(seconds:6)
        check(minimum.map(\.frames) == [132..<144],"slot length is measured after snapping to the 24fps timeline")
        for invalid in [
            "，0秒 旁白：“甲”；0.1秒 旁白：“乙”", "，3秒 旁白：“甲”；1秒 旁白：“乙”",
            "，5.53秒 旁白：“太晚”", "，6秒 旁白：“片尾”", "，7秒 旁白：“超出片长”"
        ] {
            check((try? Plan.parse(film+invalid).slots(seconds:6)) == nil,"non-fitting schedule fails preflight: \(invalid)")
        }

        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        let vm = AppModel()
        vm.plannerKind = .cloud // A real privacy selection overrides a saved cloud model and MiMo key.
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_FILM_TIMED_EXPORT"], !path.isEmpty {
            vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        await vm.runConversationFilm(.init(brief:"本机，"+film+timed,localOnly:true),protocolClass:FilmFixture.self)
        let p = vm.project
        let mouths = p.layers.filter { $0.kind == .switchLayer && $0.tags.contains("mouth") }
        let clips = p.audioArrangement?.fileClips ?? []
        check(vm.commits == 1 && clips.count == 3 && mouths.count == 2 &&
              p.audioArrangement?.isPublished(in:p) == true && p.duration == 6 &&
              vm.filmAgent.voiceReview == nil && FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0,
              "a saved cloud/MiMo key cannot send this local-only dialogue \(vm.notes)")
        check(clips.map(\.start) == [13.0/24,54.0/24,4] &&
              clips.map(\.source.displayName) == ["本机小狐狸台词","本机小兔台词","本机旁白"] &&
              Set(clips.map(\.id)).count == 3 && Set(clips.map(\.source.fileName)).count == 3 &&
              clips.allSatisfy { $0.length < 0.7 },"three editable dry clips at exact starts, not one baked master")
        if vm.outputFolder != nil {
            check(vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil,"native editable project + MP4 preview \(vm.notes)")
        }

        let folder = ProjectStore.audioDirectory
        let masterURL = folder.appendingPathComponent(p.audio!.fileName)
        let mixed = try Data(contentsOf:masterURL)
        let master = VoiceSamples.readWAV(masterURL,sampleRate:48_000,channels:2)!
        var expected = [[Int]](repeating:[Int](repeating:0,count:144),count:2)
        var expectedMix = [Float](repeating:0,count:144*2*2000)
        for (i,slot) in slots.enumerated() {
            let clip = clips[i]
            let pcm = VoiceSamples.readWAV(folder.appendingPathComponent(clip.source.fileName),sampleRate:48_000)!
            let offset = slot.frames.lowerBound*2000
            check(pcm.count == Int(clip.length*48_000) && pcm.contains(where:{ abs($0) > 0.1 }),"real dry PCM clip \(i+1)")
            var envelope = AudioEnvelope(sampleCount:slot.frames.count*2000,sampleRate:48_000,fps:24)!
            for (n,value) in pcm.enumerated() {
                envelope.add(power:Double(value)*Double(value),at:n)
                expectedMix[2*(offset+n)] = value*Float(min(1,1-clip.pan))
                expectedMix[2*(offset+n)+1] = value*Float(min(1,1+clip.pan))
            }
            let levels = AudioEnvelope.levels(envelope.rms(smoothing:true))
            if i < expected.count { expected[i].replaceSubrange(slot.frames,with:levels) }
        }
        check(master.count == expectedMix.count && zip(master,expectedMix).allSatisfy {
            abs($0-$1) <= 1.01/32767
        },"all 576,000 stereo PCM samples align exactly without trim or bleed")
        for (i,actor) in ["小狐狸","小兔"].enumerated() {
            let mouth = mouths.first(where:{ $0.name == actor+" · 口型" })!
            check(mouth.childIDs.count == 4 && Set(expected[i]).count >= 3,"each actor owns its four cels and expressive levels")
            for frame in 0..<144 {
                let pose = Pose(project:p,time:Double(frame)/24)
                check(pose.activeSwitchChild(mouth)?.id == mouth.childIDs[expected[i][frame]],"actor \(i) F\(frame)")
            }
            let shapes = mouth.childIDs.compactMap { p.layer($0) }
            check(shapes.count == 4 && shapes.allSatisfy({ i == 0 ? $0.bounds.minX > 0 : $0.bounds.maxX < 0 }),
                  "mouth art mirrors to the actor's visible profile")
        }
        let pack = folder.appendingPathComponent("timed-dialogue.animuse-pack")
        try ProjectPack.save(p,audioURL:masterURL,to:pack,sourceDirectory:folder)
        let bytes = try Data(contentsOf:pack), opened = try ProjectPack.loadSources(bytes)
        check(opened.project == p && opened.audio == mixed &&
              Set(opened.sources.keys) == Set(clips.map(\.source.fileName)) &&
              slots.allSatisfy { bytes.range(of:Data($0.text.utf8)) == nil },
              "pack carries exact reusable dry audio, frame switches, no plain-text lines")
        print("Timed dialogue proof · 288 actor-frame cels and 576000 stereo PCM samples · 3 dry stems · local synthesis fixtures")

        for (request,reason) in [
            (film+"，0秒 旁白：“"+first+"”；5秒 旁白：“长句放不进去”","第 2 句"),
            (film+"，0秒 乌龟台词：“"+first+"”","角色未在"),
            (film+"，4秒 旁白：“"+first+"”；3秒 旁白：“"+last+"”","重叠")
        ] {
            let broken = AppModel(), prior = broken.project
            let before = try Set(FileManager.default.contentsOfDirectory(atPath:folder.path))
            var finished: [Bool] = []
            await broken.runConversationFilm(.init(brief:request),assets:.init(finish:{ finished.append($0) }))
            let after = try Set(FileManager.default.contentsOfDirectory(atPath:folder.path))
            check(before == after && broken.project == prior && broken.commits == 0 && broken.optionsUsed == nil &&
                  finished == [false] && broken.filmAgent.failure?.contains(reason) == true,
                  "any bad cue rolls back the first WAV and project \(broken.notes)")
        }
        let pending = AppModel(), original = pending.project
        let before = try Set(FileManager.default.contentsOfDirectory(atPath:folder.path))
        let cancel = Task { await pending.runConversationFilm(.init(brief:film+"，0秒 旁白：“"+first+"”；2秒 旁白：“等待取消”")) }
        for _ in 0..<900 where !pending.filmAgent.status.contains("2/2") && pending.filmAgent.failure == nil {
            try await Task.sleep(nanoseconds:5_000_000)
        }
        let playing = pending.filmAgent.status.contains("2/2")
        pending.cancelFilmAgent()
        await cancel.value
        let after = try Set(FileManager.default.contentsOfDirectory(atPath:folder.path))
        check(playing && before == after && pending.project == original && pending.filmAgent.failure?.contains("停止") == true,
              "cancel during second local voice removes earlier WAVs")

        FilmFixture.reset()
        let cloud = AppModel()
        cloud.plannerKind = .cloud
        await cloud.runConversationFilm(.init(brief:"生成6秒小狐和海獭的动画，不要配乐，0.5秒 小狐狸台词：“"+first+"”；2.35秒 海獭台词：“"+second+"”"),protocolClass:FilmFixture.self)
        check(cloud.commits == 1 && cloud.project.layers.filter { $0.tags.contains("mouth") }.count == 2 &&
              FilmFixture.calls.count == 3 && FilmFixture.calls.filter { $0.contains("mouths") }.count == 2 &&
              FilmFixture.calls.allSatisfy { !$0.contains(first) && !$0.contains(second) } &&
              MiMoOfflineProtocol.calls == 0,"mock visual planner gets speaking artwork only; no dialogue leaves local synthesis \(cloud.notes)")
        check(cloud.filmAgent.steps.contains(where:{ $0.contains("调整为全景") }) &&
              cloud.project.camera.zoom.value(at:2.5) == 1 && cloud.project.markers?.count == 3,
              "dialogue widens an excluding lens without moving cuts")
    }
}
