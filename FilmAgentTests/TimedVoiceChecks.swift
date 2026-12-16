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

extension FilmAgentTests {
    /// One switch per actor survives the whole sequence. The geometry of
    /// each exposure and the amplitude of each take can be edited separately.
    static func dialoguePerformanceChecks() async throws {
        typealias Plan = FilmAgentStory.VoicePlan
        let prompt = "仅本机，Agent：剧情成片：12秒，对白不跨镜，【海边日落】小狐狸挥手。小兔点头。小狐狸担心地问：“当前工程的灯，别熄灭。”【灯塔湾】小兔惊讶地回答：“海风在路上。”小狐狸惊讶地抬眼。小兔难过地低声说：“不要导出？这句只是台词。”小狐狸笑着说：“海风在路上。”两人一起鞠躬。"
        guard let brief = DirectorRequest.agentFilmBrief(prompt) else { throw DirectionFailure("Missing Agent film route") }
        let plan = try Plan.parse(brief)
        let script = try FilmAgentStory.local(plan.story,actorIDs:[],hasBackdrop:false)
        let board = plan.paced(script.board), cuts = board.cuts(12)
        let slots = try plan.scheduled(for:board,seconds:12).slots(seconds:12)
        let actors = ["小狐狸","小兔"]
        let dialogue = [2,3,5,6]
        check(DirectorRequest.routes(prompt) && DirectorRequest.requestsLocalOnly(prompt) &&
              !DirectorRequest.requestsPreviewOnly(brief) && !plan.story.contains("当前工程") &&
              !plan.story.contains("不要导出") && !plan.story.contains("海风在路上") &&
              plan.story.contains("【灯塔湾】小兔惊讶地开口"),"keep visual direction, isolate private spoken words")
        check(board.cast.map(\.name) == actors && cuts.count == 8 &&
              slots.map(\.actor) == ["小狐狸","小兔","小兔","小狐狸"] &&
              slots.map(\.frames) == dialogue.map { cuts[$0] },"expressive actor identities and optional dialogue shot lock")
        let continued = try Plan.parse(brief.replacingOccurrences(of:"对白不跨镜，",with:""))
        let old = try continued.scheduled(for:board,seconds:12).slots(seconds:12)
        check(old[1].frames.upperBound == cuts[5].lowerBound && old.last?.frames.upperBound == 288,
              "intentional L-cuts still supported without the shot lock")
        let gaze = try Plan.parse("剧情成片：小狐狸看向小兔，担心地说：“海风在路上。”")
        check(gaze.cues.first?.actor == actors[0],"gaze recipient never steals a line")
        check((try? Plan.parse("剧情成片：小兔和小狐狸挥手，轻声说：“海风在路上。”")) == nil,
              "ambiguous ensemble will not speak as the last actor")
        let walking = try Plan.parse("剧情成片：小兔跑来挥手说：“海风在路上。”")
        check(walking.cues.first?.actor == "小兔","motion before a gesture does not change identity")
        let explicitLead = try Plan.parse("剧情成片：小狐狸挥手。小兔点头。主角惊讶地说：“海风在路上。”")
        let lead = try FilmAgentStory.local(explicitLead.story,actorIDs:[],hasBackdrop:false).board
        check(explicitLead.cues.first?.actor == "主角" && lead.shots[2].moves == ["点头","静候"],
              "lead speech, gaze and acting cannot inherit the previous actor")
        let unusual = try Plan.parse("剧情成片：猫头鹰惊讶地说：“海风在路上。”")
        check(unusual.cues.first?.actor != "小猫","never infer a stock speaker from a name fragment")
        let quotedLock = try Plan.parse("剧情成片：小狐狸说：“台词不跨镜。”小兔挥手。")
        let quotedBoard = try FilmAgentStory.local(quotedLock.story,actorIDs:[],hasBackdrop:false).board
        let quotedSlot = try quotedLock.scheduled(for:quotedBoard,seconds:8).slots(seconds:8)[0]
        check(quotedSlot.frames.upperBound == 192,"spoken commands never control shot locking")

        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        let vm = AppModel()
        vm.plannerKind = .cloud
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_DIALOGUE_PERFORMANCE_EXPORT"], !path.isEmpty {
            if FileManager.default.fileExists(atPath:path), !(try FileManager.default.contentsOfDirectory(atPath:path)).isEmpty {
                throw DirectionFailure("请选择空白样片目录。")
            }
            vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        await vm.runConversationFilm(.init(brief:brief,localOnly:true),protocolClass:FilmFixture.self)
        check(vm.commits == 1 && FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0 &&
              vm.filmAgent.steps.contains(where:{ $0.contains("与对白开合分轨") }) &&
              (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
              "real Agent film entry uses stock drawings, local voice fixture and no remote requests: \(vm.notes)")
        let p = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        check(p == vm.project && p.layers.filter { $0.tags.contains("film-mouth-expression") }.count == 8 &&
              p.layers.filter { $0.tags.contains("mouth") }.count == 2 &&
              p.layers.allSatisfy { !$0.tags.contains("film-expression") },"eight native keyed cels, no doubled lips after reopening")
        let clips = p.audioArrangement?.fileClips ?? []
        let labels = ["本机小狐狸台词 · 镜3","本机小兔台词 · 镜4","本机小兔台词 · 镜6","本机小狐狸台词 · 镜7"]
        check(clips.map { $0.source.displayName } == labels && Set(clips.map(\.id)).count == 4,
              "each take can be found by actor and shot, never by the private words")
        var expected = Array(repeating:[Int](repeating:0,count:288),count:2)
        for (i,slot) in slots.enumerated() {
            let clip = clips[i]
            let actor = actors.firstIndex(of:slot.actor!)!
            let source = ProjectStore.audioDirectory.appendingPathComponent(clip.source.fileName)
            let pcm = VoiceSamples.readWAV(source,sampleRate:48_000)!
            check(abs(clip.start*24 - Double(slot.frames.lowerBound)) < 1e-7 &&
                  pcm.count <= slot.frames.count*2000,"dry take kept inside the requested shot")
            var envelope = AudioEnvelope(sampleCount:slot.frames.count*2000,sampleRate:48_000,fps:24)!
            for (k,x) in pcm.enumerated() { envelope.add(power:Double(x)*Double(x),at:k) }
            expected[actor].replaceSubrange(slot.frames,with:AudioEnvelope.levels(envelope.rms(smoothing:true)))
        }
        let moods = [[0,0,1,0,2,0,0,0],[0,0,0,2,0,1,0,0]]
        for (actor,name) in actors.enumerated() {
            let face = p.layers.first { $0.name == name+" · 面部" }!
            let mouth = p.layers.first { $0.name == name+" · 口型" }!
            check(mouth.parentID == face.id && mouth.childIDs.count == 4 &&
                  Set(expected[actor]).count >= 3,"one expressive mouth per actor")
            for (index,id) in mouth.childIDs.enumerated() {
                let cel = p.layer(id)!
                let sign = actor == 0 ? 1.0 : -1.0
                let keys = cel.pointAnimation!.keys
                let anchors = [[81.0,83,82,80],[84.0,84,83,82],[98.0,97,96,95]]
                check(keys.map{ Int(($0.time*24).rounded()) } == cuts.map(\.lowerBound) &&
                      keys.allSatisfy(\.hold) && Set(keys.map(\.positions)).count == 3,
                      "every level retains three distinct shot-keyed artworks")
                for (shot,cut) in cuts.enumerated() {
                    let anchor = anchors[moods[actor][shot]][index] * sign
                    let frame = Double(cut.upperBound)-0.5
                    check(keys[shot].positions.first?.x == anchor &&
                          cel.pointAnimation?.positions(at:frame/24)?.first?.x == anchor,
                          "actor \(actor) level \(index) no expression bleed at shot \(shot)")
                }
            }
            for frame in 0..<288 {
                let pose = Pose(project:p,time:p.frameClock.seconds(frame))
                let selected = pose.activeSwitchChild(mouth)!
                check(selected.id == mouth.childIDs[expected[actor][frame]] && pose.isVisible(selected),
                      "dry audio owns the switch, not the expression: actor \(actor) F\(frame)")
            }
        }
        let closed = p.layers.first { $0.name == "小狐狸 · 闭合" }!
        var correction = closed
        let time = p.frameClock.seconds(cuts[2].lowerBound)
        let pt = PointRef(shape:0,command:0,role:.anchor)
        try correction.keyPoint(pt,to:Vec2(86,-320),at:time)
        check(correction.vectorArt(at:time) != closed.vectorArt(at:time) &&
              correction.vectorArt(at:time-1/48) == closed.vectorArt(at:time-1/48) &&
              correction.vectorArt(at:p.frameClock.seconds(cuts[3].lowerBound)) == closed.vectorArt(at:p.frameClock.seconds(cuts[3].lowerBound)),
              "a one-shot retake remains editable without modifying other shots")
        let rejected = AppModel(), prior = rejected.project
        await rejected.runConversationFilm(.init(brief:"剧情成片：6秒，对白不跨镜，小猫担心地说：“长句放不进去”小兔点头。小兔走来。小猫挥手。小兔鞠躬。",localOnly:true),
                                           protocolClass:FilmFixture.self)
        check(rejected.commits == 0 && rejected.project == prior && rejected.filmAgent.failure?.contains("未截断") == true &&
              FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0,"locked overrun aborts before saving, truncation or remote fallback")
        print("PASS paragraph acting · two speakers, eight shots, four dry takes, 576 verified switches, 64 held geometry keys; test tones, no remote call")
    }
}
