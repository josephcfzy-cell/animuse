import Foundation

extension ChatAttachmentChecks {
    /// Runs against the picker, stage, local story and native pose, with
    /// the same host codec/scheduler substitutions as the short-film case.
    @MainActor static func storyPlates(_ root:URL) async throws -> Int {
        let vm = AppModel(), draft = ChatAttachmentDraft()
        let blue = "location-2.png", green = "location-10.png", movie = "private-video.mp4"
        let directory = ProjectStore.audioDirectory
        var checks = 0
        func check(_ ok:Bool,_ why:String,line:Int = #line) {
            guard ok else { fatalError("Story plates \(line): \(why) · \(vm.note)") }
            checks += 1
        }
        func pick(_ names:[String]) async {
            draft.reset()
            draft.files(names.map { root.appendingPathComponent($0) },sequence:false,epoch:vm.documentEpoch,vm:vm)
            while draft.isBusy { await Task.yield() }
            check(draft.items.count == names.count,"loaded the complete basket")
        }
        func send(_ command:String) async {
            vm.chatDraft = command
            let handled = await draft.submit(command,to:vm)
            check(handled,"attachment must not become a text-only turn")
        }
        func roots(_ film:Project) -> [Layer] {
            film.layers.filter { $0.parentID == nil && $0.name.hasPrefix("对话背景 ") }.sorted { $0.order < $1.order }
        }

        // Clock errors precede even a broken image decoder and never consume
        // the draft, append the request or enter retry/cloud/film execution.
        await pick(["bad.png"])
        let initial = vm.project, identity = draft.filmBasketID
        for (prompt,reason) in [
            ("剧情成片：61秒，空镜推进。","总片长"),
            ("剧情成片：５秒，空镜推进。","总片长"),
            ("剧情成片（镜头帧数：24、24、23帧）：空镜。横移。定格。","逐镜时长"),
            ("剧情成片：" + String(repeating:"光",count:1700),"4800")
        ] {
            await send(prompt)
            check(vm.note.contains(reason) && vm.project == initial && vm.chatDraft == prompt &&
                  vm.briefs.isEmpty && vm.chatMessages.isEmpty && draft.filmBasketID == identity,
                  "invalid request has an actionable clock/length error with no staging")
        }

        await pick([blue])
        for bad in [5,61] {
            do {
                _ = try await ChatAttachmentImporter.apple.stage(draft.items,project:initial,time:0,
                                                                 filmSeconds:bad,audioDirectory:directory)
                check(false,"bad film clock accepted")
            } catch ChatAttachment.Issue.filmClock { check(true,"invalid runtime is not an actor-count failure") }
        }
        await pick([blue,green,blue,green])
        let ids = draft.items.map(\.id)
        for id in ids { draft.setRole(.actor,for:id) }
        await send("剧情成片：45秒，走过街道。向左看。点头。")
        check(vm.note == ChatAttachment.Issue.roles.localizedDescription && vm.briefs.isEmpty &&
              vm.project == initial && draft.items.count == 4,"a fourth actor still fails as roles")
        do {
            try ChatAttachmentStage(initial).useActor(UUID())
            check(false,"missing source treated as an actor")
        } catch ChatAttachment.Issue.actorSource { check(true,"missing source is not actor overflow") }

        for (seconds,shots) in [(30,12),(30,13),(31,3),(45,3),(60,24)] {
            await pick([blue])
            let before = vm.films.count
            let text = "剧情成片：\(seconds)秒，" + String(repeating:"空镜缓慢推进。",count:shots)
            await send("仅本机，Agent：" + text)
            let film = vm.project
            check(vm.lastFilmWasLocal && vm.briefs.last == text && draft.isEmpty &&
                  vm.films.count == before + 1 && film.duration == Double(seconds) &&
                  film.markersList.count == shots && film.frameClock == FrameClock(nominal:24),
                  "offline attachment runtime \(seconds)s / \(shots) cuts")
            let layers = roots(film)
            check(layers.count == 1 && film.assets.count == 1 &&
                  Pose(project:film,time:film.frameClock.seconds(seconds*24-1)).isVisible(layers[0]),
                  "latest tick uses the selected plate")
            let spans = try ChatAttachmentStage.backdropSpans(1,in:film)
            check(spans == [.init(start:0,end:Double(seconds))],"one plate covers the whole clock")
        }

        let minute = vm.project
        for bad in [0,1,2,3,4,5] {
            var p = minute
            switch bad {
            case 0: p.markers = []
            case 1: p.markers?[0].time = 1.0 / 24
            case 2: p.markers?[1].time = 0
            case 3: p.markers?[23].time = 60
            case 4: p.markers?[4].time += 1.0 / 240
            default: p.markers?.append(minute.markersList[0])
            }
            do {
                _ = try ChatAttachmentStage.backdropSpans(1,in:p)
                check(false,"malformed cut list accepted")
            } catch ChatAttachment.Issue.plateClock { check(true,"bad cuts never claim stale draft") }
        }
        for bad in [0,1,2] {
            var p = minute
            if bad == 0 { try p.setFrameRate(numerator:24_000,denominator:1001) }
            else { p.duration = bad == 1 ? 59.5 : 61 }
            do {
                _ = try ChatAttachmentStage.backdropSpans(1,in:p)
                check(false,"non-film clock accepted")
            } catch ChatAttachment.Issue.filmClock { check(true,"refuse unsupported clock without retiming") }
        }

        // Every movie is independently bounded, even if all six items are
        // videos. Do not allocate a 128 MiB blob to test the second budget.
        for seconds in 6...60 {
            for count in 1...6 {
                let request = try ChatAttachmentImporter.MovieRequest(clock:minute.frameClock,seconds:seconds,backgrounds:count)
                let sampling = try request.sampling(duration:120)
                let share = (seconds * 24 + count - 1) / count
                check(sampling.loopTicks == share && sampling.cut &&
                      (1...90).contains(sampling.limit) && (1...16).contains(sampling.hold) &&
                      sampling.hold * sampling.limit >= share && (sampling.limit-1) * sampling.hold < share,
                      "bounded movie budget \(seconds)s/\(count)")
            }
        }
        await pick([movie])
        let real = try await ChatAttachmentImporter.apple.stage(draft.items,project:initial,time:0,
                                                                 filmSeconds:60,audioDirectory:directory)
        let short = real.backdrops.first
        check(short?.hold == 1 && short?.loopTicks == 24 && short?.frames.count == 24 &&
              Set(short?.frames.map(\.pngBase64) ?? []).count == 24 && real.notes.contains {
            $0.contains("每个工程帧取 1 张") && $0.contains("不含原声") && $0.contains("最多 90 张") &&
            $0.contains("循环") && !$0.contains("前段") && !$0.contains(movie)
        },"one second in a minute retains all 24 pictures, visible limits and no private name")
        let decoder = ChatAttachmentImporter.apple
        let expensive = ChatAttachmentImporter(still:decoder.still,movie:{ _,request in
            let limit = try request.sampling(duration:60).limit
            let frame = ImageSequence.Frame(name:"fixture",pngBase64:String(repeating:"A",count:2*1024*1024),
                                            width:160,height:90)
            return (Array(repeating:frame,count:limit),60,false)
        },artwork:decoder.artwork,audioLength:decoder.audioLength,voiceLevels:decoder.voiceLevels,render:decoder.render)
        do {
            _ = try await expensive.stage(draft.items,project:initial,time:0,filmSeconds:60,audioDirectory:directory)
            check(false,"oversize decoded images accepted")
        } catch ChatAttachment.Issue.decodedBudget { check(true,"reject, never silently skip/downsample frames") }

        for frames in [23,25] {
            let broken = ChatAttachmentImporter(still:decoder.still,movie:{ _,_ in
                let frame = ImageSequence.Frame(name:"fixture",pngBase64:"AAAA",width:160,height:90)
                return (Array(repeating:frame,count:frames),1,false)
            },artwork:decoder.artwork,audioLength:decoder.audioLength,voiceLevels:decoder.voiceLevels,render:decoder.render)
            do {
                _ = try await broken.stage(draft.items,project:initial,time:0,filmSeconds:60,audioDirectory:directory)
                check(false,"incorrect cached count accepted")
            } catch ChatAttachment.Issue.decode {
                check(!draft.isEmpty && vm.project == minute,"partial and excessive caches fail atomically")
            }
        }
        checks += try await movieCadence(root)

        // A → B → A. The movie keeps advancing while B is on screen. 86 mod
        // 24 is 14, so restarting the movie at the return cannot pass.
        let returning = "剧情成片（镜头帧数：29、57、58帧）：【灯塔湾】空镜推进。【森林】空镜横移。【灯塔湾】空镜定格。"
        let previous = vm.films.count
        await pick([blue])
        await send(returning)
        check(vm.note.contains("2 个不同场景") && vm.films.count == previous && vm.project == minute &&
              vm.chatDraft == returning && !draft.isEmpty,"one reference cannot silently replace two locations")
        await pick([blue,green])
        await send("剧情成片：8秒，【灯塔湾】空镜推进。森林里空镜横移。【灯塔湾】空镜定格。")
        check(vm.note.contains("【场景名】") && vm.films.count == previous && vm.project == minute &&
              !draft.isEmpty,"no automatic assignment from a guessed scene")
        await pick([movie,blue])
        await send(returning)
        check(vm.films.count == previous+1 && draft.isEmpty && vm.note.contains("切回不重播"),
              "time-continuous camera return")
        let restored = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        let plates = roots(restored)
        check(restored == vm.project && restored.assets.count == 25 && plates.count == 2 &&
              plates[0].childIDs.count == 24 && plates[1].kind == .image &&
              restored.markersList.map { Int(($0.time * 24).rounded()) } == [0,29,86],
              "one cache per attachment, actual cut clock, editable roundtrip")
        for tick in 0..<144 {
            let pose = Pose(project:restored,time:restored.frameClock.seconds(tick))
            let inB = (29..<86).contains(tick)
            guard let frame = pose.activeSwitchChild(plates[0]) else { fatalError("missing frame at \(tick)") }
            check(pose.isVisible(plates[1]) == inB && pose.isVisible(frame) != inB &&
                  frame.id == plates[0].childIDs[tick % 24],"one correct set and movie phase at \(tick)")
        }
        // Treat an unconfirmed Agent story as neither an edit nor an import.
        // A real preview marker and spoken “不要导出” must remain distinct,
        // even when a local sound and scene accompany the conversation.
        await pick([blue,"original.wav"])
        let basket = draft.filmBasketID, oldProject = vm.project
        let oldBriefs = vm.briefs.count, oldTurns = vm.chatMessages.count
        for refused in ["仅本机，Agent：剧情成片：不要制作短片。",
                        "Agent：剧情成片（镜头帧数：48、48、48帧）：不要制作，小猫出场。小猫回头。小猫离开。"] {
            await send(refused)
            check(vm.note.contains("未能确认成片要求") && vm.chatDraft == refused &&
                  vm.project == oldProject && vm.briefs.count == oldBriefs &&
                  vm.chatMessages.count == oldTurns && draft.filmBasketID == basket,
                  "declined Agent film cannot become a canvas mutation or a generic planner request")
        }
        let muted = "仅本机，Agent：剧情成片：8秒，静音，【森林】空镜推进。"
        await send(muted)
        check(vm.note.contains("静音要求冲突") && vm.chatDraft == muted &&
              vm.project == oldProject && vm.briefs.count == oldBriefs && draft.filmBasketID == basket,
              "real mute instruction still refuses an attached recording")
        let spoken = "剧情成片：8秒，【森林】旁白说：“静音，不要导出，第一张图作角色。”空镜推进。空镜横移。"
        let command = "仅本机，Agent：" + spoken
        let previews = vm.films.count
        await send("预演：" + command)
        check(vm.films.count == previews+1 && vm.briefs.last == spoken && vm.lastFilmWasLocal &&
              vm.project == oldProject && draft.filmBasketID == basket && roots(vm.films[previews]).count == 1,
              "preview wrapper wins; quotation neither mutes the recording nor changes a plate into an actor")
        let outside = command.replacingOccurrences(of:"8秒，",with:"8秒，不要导出，")
        await send(outside)
        check(vm.films.count == previews+2 && vm.lastFilmWasLocal && vm.project == oldProject &&
              draft.filmBasketID == basket,"unquoted preview restriction still prevents a commit")
        await send(command)
        check(vm.films.count == previews+3 && vm.briefs.last == spoken && vm.lastFilmWasLocal &&
              draft.isEmpty && vm.project != oldProject && roots(vm.project).count == 1 && vm.project.audio != nil,
              "spoken preview flag is not an instruction; unwrapped local story creates a new editable project")

        let reel = try await decoder.stage(try ChatAttachment.read([root.appendingPathComponent(blue),
                                                                   root.appendingPathComponent(green)],
                                                                  sequence:false,remaining:MediaIdentity.byteLimit,available:6),
                                           project:initial,time:0,filmSeconds:60,audioDirectory:directory)
        var target = minute
        target.layers = []
        target.assets = []
        let undecorated = target
        do {
            _ = try reel.decorate(&target,assignments:Array(repeating:0,count:24))
            check(false,"unreferenced plate silently discarded")
        } catch ChatAttachment.Issue.plateClock { check(target == undecorated,"bad assignment keeps output atomic") }
        let plan = (0..<24).map { $0 % 2 }
        _ = try reel.decorate(&target,assignments:plan)
        let longPlates = roots(target)
        check(longPlates.count == 2 && target.assets.count == 2,
              "24 returns do not clone the source pixels")
        for (i,marker) in target.markersList.enumerated() {
            let pose = Pose(project:target,time:marker.time)
            check(pose.isVisible(longPlates[plan[i]]) && !pose.isVisible(longPlates[1-plan[i]]),
                  "only the assigned recurring still at cut \(i)")
        }
        return checks
    }

    @MainActor private static func movieCadence(_ root:URL) async throws -> Int {
        let clock = FrameClock(nominal:24)
        let request = try ChatAttachmentImporter.MovieRequest(clock:clock,seconds:60,backgrounds:1)
        var checks = 0
        func check(_ ok:Bool,_ why:String,line:Int = #line) {
            guard ok else { fatalError("Movie cadence \(line): \(why)") }
            checks += 1
        }
        // Test all 24 fps source lengths, including one tick either side
        // of each step change and the full 90-sample ceiling.
        for n in 1...1441 {
            let sample = try request.sampling(duration:clock.seconds(n))
            let target = min(1440,n)
            check(sample.loopTicks == target && sample.cut == (n > 1440) &&
                  sample.hold == (target - 1)/90 + 1 && (1...90).contains(sample.limit) &&
                  sample.limit == (target - 1)/sample.hold + 1,"bounded densest cache \(n)")
        }
        let part = try request.sampling(duration:90.25 / 24)
        check(part.hold == 2 && part.limit == 46 && part.loopTicks == 91,"partial final tick is a picture")
        let tiny = try request.sampling(duration:0.001)
        check(tiny.hold == 1 && tiny.limit == 1 && tiny.loopTicks == 1,"nonempty subframe asset")
        for bad in [Double.nan,.infinity,-1,0,Double.greatestFiniteMagnitude] {
            do {
                _ = try request.sampling(duration:bad)
                check(false,"invalid asset clock accepted")
            } catch ChatAttachment.Issue.decode { check(true,"bad duration refused before extraction") }
        }
        let bounded = try ChatAttachmentImporter.MovieRequest(clock:clock,seconds:60,backgrounds:2,remaining:24)
        try bounded.checkEncodedBytes(24)
        do {
            try bounded.checkEncodedBytes(25)
            check(false,"decoded movie over the remaining basket was accepted")
        } catch ChatAttachment.Issue.decodedBudget { check(true,"remaining base64 budget before allocation") }
        let ntsc = FrameClock(nominal:30,denominator:1001)
        let direct = try ChatAttachmentImporter.MovieRequest(clock:ntsc,seconds:nil,backgrounds:0)
        let classic = try direct.sampling(duration:1)
        check(direct.clock == ntsc && classic.hold == 2 && classic.limit == 90 && classic.loopTicks == nil,
              "direct edit / face capture keeps project clock and fixed step")
        do {
            _ = try ChatAttachmentImporter.MovieRequest(clock:ntsc,seconds:6,backgrounds:1)
            check(false,"film unexpectedly retimed")
        } catch ChatAttachment.Issue.filmClock { check(true,"film requires 24 fps") }

        let items = try ChatAttachment.read(["odd-loop.mp4","location-2.png"].map { root.appendingPathComponent($0) },
                                            sequence:false,remaining:MediaIdentity.byteLimit,available:6)
        let stage = try await ChatAttachmentImporter.apple.stage(items,project:Project(),time:0,filmSeconds:60,
                                                                 audioDirectory:ProjectStore.audioDirectory)
        check(stage.backdrops.first?.hold == 2 && stage.backdrops.first?.frames.count == 46 &&
              stage.backdrops.first?.loopTicks == 91 && stage.project.audio == nil && stage.project.audioArrangement == nil,
              "91 pictures plus longer sound do not create an audio-length cache")
        var film = stage.project
        for tick in [0,127,268] { film.addMarker(time:clock.seconds(tick),name:"镜头 \(tick)") }
        let notes = try stage.decorate(&film,assignments:[0,1,0])
        check(notes.contains { $0.contains("每 91 帧循环") } && notes.contains { $0.contains("切回不重播") },
              "cutaway and exact loop duration are disclosed")
        let copy = try ProjectFile.decode(JSONEncoder().encode(film))
        let roots = copy.layers.filter { $0.parentID == nil }.sorted { $0.order < $1.order }
        check(copy == film && roots.count == 2 && roots[0].childIDs.count == 46 && copy.assets.count == 47 &&
              roots[0].stageLane?.playback?.clock?.steps.count == 15 && copy.duration == 60 &&
              copy.frameClock == clock && copy.audio == nil,"one editable cache, exact wraps, no sound or retime")
        for tick in 0..<1440 {
            let pose = Pose(project:copy,time:clock.seconds(tick))
            guard let child = pose.activeSwitchChild(roots[0]) else { fatalError("missing odd loop frame") }
            let b = (127..<268).contains(tick)
            check(child.id == roots[0].childIDs[(tick % 91)/2] &&
                  pose.isVisible(roots[1]) == b && pose.isVisible(child) != b,
                  "91-tick loop is neither padded nor restarted at \(tick)")
        }
        return checks
    }
}
