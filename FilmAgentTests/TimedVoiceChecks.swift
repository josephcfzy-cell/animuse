import Foundation

extension FilmAgentTests {
    static func timedVoiceChecks() async throws {
        try await localCastingChecks()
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
            "，旁白：“甲”；3秒 小兔台词：“乙”", "，不用小米配音，0秒 旁白：“甲”",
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
        let refused = AppModel()
        refused.plannerKind = .cloud
        let unsupported = film + "，小兔说：“别传给画师。”"
        await refused.runConversationFilm(.init(brief:unsupported),assets:.init(previewOnly:true,draft:unsupported),
                                          protocolClass:FilmFixture.self)
        check(refused.commits == 0 && refused.filmAgent.failure != nil && refused.chatDraft == unsupported &&
              FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0,
              "unparsed direct speech remains in draft: no visual, drawing or speech request")
        let vm = AppModel()
        vm.plannerKind = .cloud
        vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(film,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_FILM_TIMED_EXPORT"], !path.isEmpty {
            vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        await vm.runConversationFilm(.init(brief:film+timed),protocolClass:FilmFixture.self)
        let p = vm.project
        let mouths = p.layers.filter { $0.kind == .switchLayer && $0.tags.contains("mouth") }
        let clips = p.audioArrangement?.fileClips ?? []
        check(vm.commits == 1 && clips.count == 3 && mouths.count == 2 &&
              p.audioArrangement?.isPublished(in:p) == true && p.duration == 6 &&
              vm.filmAgent.voiceReview == nil && FilmFixture.calls.count == 5 && MiMoOfflineProtocol.calls == 0 &&
              FilmFixture.calls.allSatisfy { !$0.contains(first) && !$0.contains(second) && !$0.contains(last) },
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
        var leadingMouths = [Layer]()
        for (i,actor) in ["小狐狸","小兔"].enumerated() {
            let mouth = mouths.first(where:{ $0.name == actor+" · 口型" })!
            check(mouth.childIDs.count == 4 && Set(expected[i]).count >= 3,"each actor owns its four cels and expressive levels")
            for frame in 0..<144 {
                let pose = Pose(project:p,time:Double(frame)/24)
                check(pose.activeSwitchChild(mouth)?.id == mouth.childIDs[expected[i][frame]],"actor \(i) F\(frame)")
            }
            let shapes = mouth.childIDs.compactMap { p.layer($0) }
            if i == 0 {
                leadingMouths = shapes
                // Which side of the face carries the mouth is the drawn
                // artwork's; the stock sheet's nose-side placement is gone.
                check(shapes.count == 4,"the first actor owns four mouth cels")
            } else {
                // The second actor faces the other way: the same four cels
                // mirrored about the head axis, each on its own level.
                check(shapes.count == 4 && leadingMouths.count == 4 && zip(leadingMouths, shapes).allSatisfy { a,b in
                    a.bounds.minX == -b.bounds.maxX && a.bounds.maxX == -b.bounds.minX &&
                        a.bounds.minY == b.bounds.minY && a.bounds.maxY == b.bounds.maxY
                },"mouth art mirrors to the other actor's visible profile: \(leadingMouths.map { $0.bounds }) vs \(shapes.map { $0.bounds })")
            }
        }
        let pack = folder.appendingPathComponent("timed-dialogue.animuse-pack")
        try ProjectPack.save(p,audioURL:masterURL,to:pack,sourceDirectory:folder)
        let bytes = try Data(contentsOf:pack), opened = try ProjectPack.loadSources(bytes)
        // The story text lives in the saved production source for shot repair;
        // the dry stems and their clip names never carry a spoken line.
        let stems = opened.sources.values.reduce(into:Data()) { $0.append($1) }
        check(opened.project == p && opened.audio == mixed &&
              Set(opened.sources.keys) == Set(clips.map(\.source.fileName)) &&
              slots.allSatisfy { slot in stems.range(of:Data(slot.text.utf8)) == nil } &&
              !clips.contains { clip in slots.contains { slot in clip.source.displayName.contains(slot.text) } },
              "pack carries exact reusable dry audio, frame switches, no plain-text lines in stems or clip names")
        print("Timed dialogue proof · 288 actor-frame cels and 576000 stereo PCM samples · 3 dry stems · local synthesis fixtures")

        for (request,reason) in [
            (film+"，0秒 旁白：“"+first+"”；5秒 旁白：“长句放不进去”","第 2 句"),
            (film+"，0秒 乌龟台词：“"+first+"”","角色未在"),
            (film+"，4秒 旁白：“"+first+"”；3秒 旁白：“"+last+"”","重叠")
        ] {
            let broken = AppModel(), prior = broken.project
            broken.plannerKind = .cloud
            broken.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            FilmFixture.reset(boards:[try StockStory.script(film,actorIDs:[],hasBackdrop:false).board])
            MiMoOfflineProtocol.reset()
            let before = try Set(FileManager.default.contentsOfDirectory(atPath:folder.path))
            var finished: [Bool] = []
            await broken.runConversationFilm(.init(brief:request),assets:.init(finish:{ finished.append($0) }),protocolClass:FilmFixture.self)
            let after = try Set(FileManager.default.contentsOfDirectory(atPath:folder.path))
            check(before == after && broken.project == prior && broken.commits == 0 && broken.optionsUsed == nil &&
                  finished == [false] && broken.filmAgent.failure?.contains(reason) == true,
                  "any bad cue rolls back the first WAV and project \(broken.notes)")
        }
        let pending = AppModel(), original = pending.project
        pending.plannerKind = .cloud
        pending.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(film,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        let before = try Set(FileManager.default.contentsOfDirectory(atPath:folder.path))
        let cancel = Task { await pending.runConversationFilm(.init(brief:film+"，0秒 旁白：“"+first+"”；2秒 旁白：“等待取消”"),protocolClass:FilmFixture.self) }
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
              FilmFixture.calls.count == 5 && FilmFixture.calls.filter { $0.contains("mouths") }.count == 2 &&
              FilmFixture.calls.allSatisfy { !$0.contains(first) && !$0.contains(second) } &&
              MiMoOfflineProtocol.calls == 0,"mock visual planner gets speaking artwork only; no dialogue leaves local synthesis \(cloud.notes)")
        // A speaker outside a tight lens is brought back by repairing the
        // shot's composition, not by forcing the wide lens; the three cuts
        // stay where the storyboard put them.
        let framed = cloud.project, otterHead = framed.layers.first { $0.name == "海獭 · 头" }!
        let seen = Pose(project:framed,time:2.5)
        let headWorld = seen.layerTransform[otterHead.id]!.apply(otterHead.bounds.center)
        let screen = Vec2(960+(headWorld.x-seen.camera.center.x)*seen.camera.zoom,
                          540+(headWorld.y-seen.camera.center.y)*seen.camera.zoom)
        check(cloud.filmAgent.steps.contains(where:{ $0.contains("返修对白构图") }) &&
              (24...1896).contains(screen.x) && (24...1056).contains(screen.y) &&
              framed.markersList.count == 3,
              "dialogue brings the speaker back into an excluding lens without moving cuts (head at \(screen) zoom \(framed.camera.zoom.value(at:2.5)) markers \(framed.markersList.map { Int(($0.time*24).rounded()) })): \(cloud.filmAgent.steps)")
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
        let script = try StockStory.script(plan.story,actorIDs:[],hasBackdrop:false)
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
        let lead = try StockStory.script(explicitLead.story,actorIDs:[],hasBackdrop:false).board
        check(explicitLead.cues.first?.actor == "主角" && lead.shots[2].moves == ["点头","静候"],
              "lead speech, gaze and acting cannot inherit the previous actor")
        let unusual = try Plan.parse("剧情成片：猫头鹰惊讶地说：“海风在路上。”")
        check(unusual.cues.first?.actor != "小猫","never infer a stock speaker from a name fragment")
        let quotedLock = try Plan.parse("剧情成片：小狐狸说：“台词不跨镜。”小兔挥手。")
        let quotedBoard = try StockStory.script(quotedLock.story,actorIDs:[],hasBackdrop:false).board
        let quotedSlot = try quotedLock.scheduled(for:quotedBoard,seconds:8).slots(seconds:8)[0]
        check(quotedSlot.frames.upperBound == 192,"spoken commands never control shot locking")

        FilmFixture.reset(boards:[script.board]); MiMoOfflineProtocol.reset()
        let vm = AppModel()
        vm.plannerKind = .cloud
        vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_DIALOGUE_PERFORMANCE_EXPORT"], !path.isEmpty {
            if FileManager.default.fileExists(atPath:path), !(try FileManager.default.contentsOfDirectory(atPath:path)).isEmpty {
                throw DirectionFailure("请选择空白样片目录。")
            }
            vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
        check(vm.commits == 1 && FilmFixture.calls.count == 6 && MiMoOfflineProtocol.calls == 0 &&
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
        // A speaking shot wears the mood of its own line: 担心 and 难过 narrow
        // the mouth, 惊讶 rounds it, 笑 widens it. A silent 抬眼 and every
        // listener keep the resting mouth. 0 resting, 1 worried, 2
        // surprised, 3 happy; the factors are the drawn mouth transforms.
        let moods = [[0,0,1,0,0,0,3,0],[0,0,0,2,0,1,0,0]]
        let width = [1.0, 0.86, 0.64, 1.15]
        for (actor,name) in actors.enumerated() {
            let face = p.layers.first { $0.name == name+" · 面部" }!
            let mouth = p.layers.first { $0.name == name+" · 口型" }!
            check(mouth.parentID == face.id && mouth.childIDs.count == 4 &&
                  Set(expected[actor]).count >= 3,"one expressive mouth per actor")
            for (index,id) in mouth.childIDs.enumerated() {
                let cel = p.layer(id)!
                let sign = actor == 0 ? 1.0 : -1.0
                let keys = cel.pointAnimation!.keys
                check(keys.map{ Int(($0.time*24).rounded()) } == cuts.map(\.lowerBound) &&
                      keys.allSatisfy(\.hold) && Set(keys.map(\.positions)).count == 3,
                      "every level retains three distinct shot-keyed artworks")
                // The stock sheet's fixed anchors are gone; the artwork is the
                // fixture's mouth, whose first lip point sits at x -30 of a
                // cel spanning -30…-5. A mood scales it about that centre, and
                // the last half frame of a shot still shows the shot's key in
                // full.
                for (shot,cut) in cuts.enumerated() {
                    let anchor = (-17.5-12.5*width[moods[actor][shot]])*sign
                    let frame = Double(cut.upperBound)-0.5
                    check(keys[shot].positions.first?.x == anchor &&
                          cel.pointAnimation?.positions(at:frame/24) == keys[shot].positions,
                          "actor \(actor) level \(index) no expression bleed at shot \(shot): \(String(describing: keys[shot].positions.first?.x)) vs \(anchor)")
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
        rejected.plannerKind = .cloud
        rejected.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        let overrun = "剧情成片：6秒，对白不跨镜，小猫担心地说：“长句放不进去”小兔点头。小兔走来。小猫挥手。小兔鞠躬。"
        let overrunPlan = try FilmAgentStory.VoicePlan.parse(overrun)
        FilmFixture.reset(boards:[try StockStory.script(StockStory.directedStory(overrunPlan),actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        await rejected.runConversationFilm(.init(brief:overrun),
                                           protocolClass:FilmFixture.self)
        // The overrun is measured on the synthesized take, so the storyboard
        // and the two drawings have been commissioned before it is known.
        check(rejected.commits == 0 && rejected.project == prior && rejected.filmAgent.failure?.contains("未截断") == true &&
              FilmFixture.calls.count <= 5 && MiMoOfflineProtocol.calls == 0,
              "locked overrun aborts before saving, truncation or remote fallback (commits \(rejected.commits) calls \(FilmFixture.calls.count) failure \(String(describing: rejected.filmAgent.failure))): \(rejected.notes) \(rejected.filmAgent.steps)")
        print("PASS paragraph acting · two speakers, eight shots, four dry takes, 576 verified switches, 64 held geometry keys; test tones, no remote call")
    }
}

extension FilmAgentTests {
    /// Same short text in every take. The Linux host generates tones solely
    /// from the assigned voice/pitch and deliberately requires a fast retry.
    /// This tests the binding and actual rendered stems, not Apple acoustics.
    static func localCastingChecks() async throws {
        typealias Cast = FilmVoiceCasting
        typealias Inventory = HostVoiceInventory
        let count = checks
        let a = Inventory.a, b = Inventory.b, english = Inventory.english
        let compact = Cast.Voice(id:"compact",name:" 甲（精简）",language:.mandarin,quality:1)
        let languages = ["zh-CN","zh_Hans_CN","cmn-Hans-CN","en-US","zh-HK","yue-HK","zh-TW"].map { Cast.Language(locale:$0) }
        check(languages == [.mandarin,.mandarin,.mandarin,.english,nil,nil,nil] &&
              Cast.Language.forLine("A。") == .english && Cast.Language.forLine("A字") == .mandarin,
              "only supported matching voice locales, not punctuation or Cantonese")
        let brief = "生成一段 6 秒动画，小狐狸和小兔在月下相遇，不要配乐"
        let prompts = [brief + "，0秒 兔子台词：“听见了”；1.5秒 主角台词：“听见了”；3秒 小兔台词：“听见了”；4.5秒 旁白：“听见了”",
                       "剧情成片：10秒，对白不跨镜，【海边日落】小狐狸挥手。小兔低声说：“听见了”小狐狸担心地问：“听见了”小兔大声回答：“听见了”小狐狸挥手。"]
        let slots = try FilmAgentStory.VoicePlan.parse(prompts[0]).slots(seconds:6)
        let roles = [0:1,1:0,2:1]
        let expected = try Cast.assign(slots,roles:roles,voices:[b,compact,a,english])
        check(expected.map(\.voice.id) == ["b","a","b","a"] && expected.map(\.actor) == [1,0,1,nil] &&
              expected.map(\.pitch) == [1,1,1,1.12],
              "deduplicate quality variants, prefer actors over narration, allocate by resolved cast order")
        for inventory in [[english,a,b,compact],[a,compact,english,b],[b,b,a,a]] {
            let reordered = try Cast.assign(slots,roles:roles,voices:inventory)
            check(reordered == expected,"inventory order and duplicate voices do not change casting")
        }
        check((try? Cast.assign(slots,roles:[0:1],voices:[a])) == nil,"unmapped actors never recast as narration")
        let solo = try Cast.assign(slots,roles:roles,voices:[a,compact])
        check(solo.map(\.pitch) == [1.12,1,1.12,0.89] && Cast.note(solo).contains("3 个角色共用 1 种系统音色"),
              "a pitch change is not a new voice")
        let directed = expected[0]
        for (cue,pace,gain) in [("轻声",0.93,0.66),("大声",1.06,1.0),("伤心",0.94,0.81),("惊喜",1.05,0.96),("挥手",1.0,0.9)] {
            let take = directed.directed(cue)
            check(take.voice == directed.voice && take.pitch == directed.pitch &&
                  take.pace == Float(pace) && take.volume == Float(gain),"delivery never changes identity: "+cue)
        }
        let privateCue = try FilmAgentStory.VoicePlan.parse(brief + "，0秒 小狐狸台词：“大声喊，低声说。”").slots(seconds:6)
        let neutral = try Cast.assign(privateCue,roles:[0:0],voices:[a])
        check(neutral.first?.pace == 1 && neutral.first?.volume == 0.9,"quoted commands cannot direct a voice")
        let four = try Cast.assign(slots,roles:[0:0,1:1,2:2],voices:[a])
        check(Set(four.map(\.pitch)).count == 4 && four.last?.pitch == 1.2,"three cast members and narrator stay distinct")
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        for i in prompts.indices {
            let vm = AppModel()
            vm.plannerKind = .cloud
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
            FilmFixture.reset(boards:[try StockStory.script(try FilmAgentStory.VoicePlan.parse(prompts[i]).story,actorIDs:[],hasBackdrop:false).board])
            MiMoOfflineProtocol.reset()
            let request = DirectorRequest(brief:prompts[i])
            let inventory = i == 0 ? [a,b] : [compact,a]
            await Inventory.available.withValue(inventory) { await vm.runConversationFilm(request,protocolClass:FilmFixture.self) }
            check(vm.commits == 1 && vm.project.audioArrangement?.isPublished(in:vm.project) == true &&
                  FilmFixture.calls.count == 5 && MiMoOfflineProtocol.calls == 0 && Cast.current.get() == nil,
                  "local casting survives fast retry and does not escape its scope \(i): \(vm.notes)")
            let p = vm.project, clips = p.audioArrangement?.fileClips ?? []
            let expectedHz:[Double] = i == 0 ? [600,400,600,448] : [448,400,448]
            let steps = vm.filmAgent.steps
            check(steps.contains { $0.contains(i == 0 ? "3 个角色共用 2 种系统音色" : "2 个角色共用 1 种系统音色") } &&
                  clips.count == expectedHz.count && !steps.contains { $0.contains("听见了") },
                  "shared voice fallback is visible, dialogue does not leak into steps: \(steps)")
            guard clips.count == expectedHz.count, let master = p.audio else { throw DirectionFailure("Missing cast fixture") }
            let folder = ProjectStore.audioDirectory
            let pack = folder.appendingPathComponent("cast-\(i).animuse-pack")
            try ProjectPack.save(p,audioURL:folder.appendingPathComponent(master.fileName),to:pack,sourceDirectory:folder)
            let archive = try Data(contentsOf:pack), opened = try ProjectPack.loadSources(archive)
            // The story text lives in the saved production source for shot
            // repair; the stems and clip names never carry the spoken line.
            let stems = opened.sources.values.reduce(into:Data()) { $0.append($1) }
            check(opened.project == p && stems.range(of:Data("听见了".utf8)) == nil && opened.sources.count == clips.count &&
                  !clips.contains { $0.source.displayName.contains("听见了") },
                  "reopened score has all native stems without a dialogue transcript (sources \(opened.sources.count) stems \(stems.count) names \(clips.map { $0.source.displayName }))")
            for (j,clip) in clips.enumerated() {
                let url = folder.appendingPathComponent(clip.source.fileName)
                guard let pcm = VoiceSamples.readWAV(url,sampleRate:48_000), let data = opened.sources[clip.source.fileName]
                    else { throw DirectionFailure("Missing dry voice") }
                let exact = try Data(contentsOf:url)
                let crossings = zip(pcm,pcm.dropFirst()).filter { $0 <= 0 && $1 > 0 }.count
                let level = pcm.map { abs(Double($0)) }.max() ?? 0
                let gain = i == 0 ? 0.9 : [0.66,0.81,1.0][j]
                check(abs(level - gain/3) < 0.001,"directed gain after a fast retry: slot \(j)")
                check(data == exact && abs(Double(crossings)*2-expectedHz[j]) < 2.1,
                      "same words, correct voice by role/same alias after pack reopen \(i), slot \(j)")
            }
        }
        let missing = AppModel(), original = missing.project
        missing.plannerKind = .cloud
        missing.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        await Inventory.available.withValue([english]) {
            await missing.runConversationFilm(.init(brief:prompts[0]),protocolClass:FilmFixture.self)
        }
        check(missing.filmAgent.failure?.contains("普通话") == true && missing.commits == 0 && missing.project == original &&
              FilmFixture.calls.isEmpty && MiMoOfflineProtocol.calls == 0,"missing Mandarin stops before even a visual request")
        let preview = AppModel()
        preview.plannerKind = .cloud
        preview.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(try FilmAgentStory.VoicePlan.parse(prompts[1]).story,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        await Inventory.available.withValue([]) {
            await preview.runConversationFilm(.init(brief:prompts[1]),assets:.init(previewOnly:true),protocolClass:FilmFixture.self)
        }
        check(preview.filmAgent.failure == nil && preview.commits == 0 &&
              !preview.filmAgent.steps.contains { $0.contains("系统音色") },"preview needs no voice and reports no casting")
        print("PASS local casting · \(checks-count) checks · same-line tone sentinels on 7 reopened stems, not native voice playback")
    }
}
