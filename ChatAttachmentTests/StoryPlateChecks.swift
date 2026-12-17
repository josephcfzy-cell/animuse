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
                let sampling = try ChatAttachmentImporter.movieSampling(seconds:seconds,backgrounds:count)
                let share = (seconds * 24 + count - 1) / count
                check((1...90).contains(sampling.limit) && (1...16).contains(sampling.hold) &&
                      sampling.hold * sampling.limit >= share && (sampling.limit-1) * sampling.hold < share,
                      "bounded movie budget \(seconds)s/\(count)")
            }
        }
        await pick([movie])
        let real = try await ChatAttachmentImporter.apple.stage(draft.items,project:initial,time:0,
                                                                 filmSeconds:60,audioDirectory:directory)
        check(real.backdrops.first?.hold == 16 && real.notes.contains {
            $0.contains("每 16 个工程帧") && $0.contains("不含原声") && $0.contains("循环")
        },"reference sampling and audio policy are visible")
        let decoder = ChatAttachmentImporter.apple
        let expensive = ChatAttachmentImporter(still:decoder.still,movie:{ _,_,_,limit in
            let frame = ImageSequence.Frame(name:"fixture",pngBase64:String(repeating:"A",count:2*1024*1024),
                                            width:160,height:90)
            return (Array(repeating:frame,count:limit),false)
        },artwork:decoder.artwork,audioLength:decoder.audioLength,voiceLevels:decoder.voiceLevels,render:decoder.render)
        do {
            _ = try await expensive.stage(draft.items,project:initial,time:0,filmSeconds:60,audioDirectory:directory)
            check(false,"oversize decoded images accepted")
        } catch ChatAttachment.Issue.decodedBudget { check(true,"reject, never silently skip/downsample frames") }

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
}
