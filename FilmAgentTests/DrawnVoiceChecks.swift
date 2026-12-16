import Foundation

extension FilmAgentTests {
    static func drawnVoiceChecks() async throws {
        typealias Fixture = DrawnVoiceFixture
        typealias Plan = FilmAgentStory.VoicePlan
        typealias Drawing = DirectorDrawing.Speaking
        let harbor = ProcessInfo.processInfo.environment["ANIMUSE_CINEMA_HARBOR"] == "1"
        let control = Fixture.prompt.replacingOccurrences(of:"12秒，",with:"12秒，电影布景，")
        guard let brief = DirectorRequest.agentFilmBrief(harbor ? control : Fixture.prompt) else { throw DirectionFailure("Agent route") }
        let plan = try Plan.parse(brief)
        let board = plan.paced(Fixture.board), cuts = board.cuts(12)
        let slots = try plan.scheduled(for:board,seconds:12).slots(seconds:12)
        check(DirectorRequest.routes(Fixture.prompt) && !DirectorRequest.requestsLocalOnly(Fixture.prompt) &&
              slots.map(\.actor) == ["林舟","阿洛","林舟","阿洛"] && slots.map(\.text) == Fixture.lines &&
              slots.map(\.acting) == ["担心地","惊喜地","微笑着","笑着"] &&
              slots.map(\.frames) == Array(cuts[1...4]),"strict speaker, delivery and shot assignment")

        func identity(_ raw:String,_ names:[String]) throws -> (Int,String) {
            let sample = try Plan.parse("剧情成片："+raw+"说：“林舟担心地说，大声笑。”")
            var fixture = Fixture.board
            fixture.cast = names.map { .init(name:$0,design:"原画") }
            fixture.shots = Array(fixture.shots.prefix(3))
            let cue = try sample.scheduled(for:fixture,seconds:6).cues[0]
            return (try Plan.actorIndex(cue.actor!,in:fixture.cast),cue.acting)
        }
        let exact = try identity("阿笑",["阿","阿笑"])
        let protected = try identity("阿微笑着",["阿","阿微笑着"])
        let custom = try identity("猫头鹰难过地",["小猫","猫头鹰"])
        check(exact == (1,"") && protected == (1,"") && custom == (1,"难过地"),
              "quoted acting words cannot direct the face; the entire credited name wins")
        check((try? identity("阿微笑着",["阿","阿微"])) == nil &&
              (try? identity("林舟笑",["林舟"])) == nil &&
              (try? identity("猫头鹰担心地",["猫"])) == nil &&
              (try? identity("阿洛惊喜地",["阿洛","阿 洛"])) == nil,
              "ambiguous, incomplete, duplicate or unknown speaker must not move another jaw")
        for hint:Any? in [nil,"bad",[6,1],[0,0],[1,Int.max],[5,2],[2,1,1]] {
            let value = try JSONDecoder().decode(Drawing.self,from:Fixture.drawing(left:false,guide:hint)).checked()
            check(value.guide == nil && value.parts.first { $0.joint == "头" }?.art.shapes.count == 17 &&
                  value.poses.map(\.count) == [1,1,2,3],"bad eye hint does not corrupt or discard legacy artwork")
        }
        let vm = AppModel()
        func configure(_ model:AppModel) {
            FilmFixture.reset(); MiMoOfflineProtocol.reset()
            model.plannerKind = .cloud
            model.cloudBaseURL = "https://example.invalid/drawn-acting"
        }
        configure(vm)
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_DRAWN_DIALOGUE_EXPORT"], !path.isEmpty {
            if FileManager.default.fileExists(atPath:path), !(try FileManager.default.contentsOfDirectory(atPath:path)).isEmpty {
                throw DirectionFailure("请选择空白样片目录。")
            }
            vm.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
        let calls = FilmFixture.calls
        check(vm.commits == 1 && calls.count == 3 && calls.filter { $0.contains("faceInk") }.count == 2 &&
              calls.allSatisfy { body in !Fixture.lines.contains(where:body.contains) } && MiMoOfflineProtocol.calls == 0 &&
              vm.filmAgent.steps.contains("原画口型 2 位 · 可编辑眼眉 2 位") &&
              (vm.outputFolder == nil || vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil),
              "board + two intercepted drawings, no spoken text, charge or stock substitution: \(vm.notes) \(vm.filmAgent.steps)")
        let p = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        if harbor {
            check(vm.filmAgent.steps.contains(where:{ $0.contains("灯塔湾电影布景") }) &&
                  p.layers.filter { $0.tags.contains("cinema-harbor") }.count == 7,
                  "explicit cinematic setting is available through the same controller")
            let proof = try StandaloneSVG.encode(p,time:2)
            print("PASS paragraph cinema set: \(proof.count) bytes per SVG, \(p.layers.count) editable layers")
        } else {
            check(!p.layers.contains(where:{ $0.tags.contains("cinema-harbor") }),"default composition unchanged")
        }
        let clips = p.audioArrangement?.fileClips ?? []
        check(p == vm.project && clips.count == 4 && p.markersList.count == 6 &&
              p.layers.filter { $0.tags.contains("film-mouth-expression") }.count == 8 &&
              p.layers.filter { $0.tags.contains("mouth") }.count == 2,
              "reopen with eight point tracks, two switches and four separately editable takes")
        var selected = Array(repeating:[Int](repeating:0,count:288),count:2)
        for (i,slot) in slots.enumerated() {
            let clip = clips[i]
            check(clip.source.displayName == "本机"+slot.actor!+"台词 · 镜\(i+2)" &&
                  abs(clip.start*24-Double(slot.frames.lowerBound)) < 1e-7,"editable take ID with shot and speaker")
            let wav = ProjectStore.audioDirectory.appendingPathComponent(clip.source.fileName)
            let pcm = VoiceSamples.readWAV(wav,sampleRate:48_000)!
            var envelope = AudioEnvelope(sampleCount:slot.frames.count*2000,sampleRate:48_000,fps:24)!
            for (j,x) in pcm.enumerated() { envelope.add(power:Double(x)*Double(x),at:j) }
            selected[i%2].replaceSubrange(slot.frames,with:AudioEnvelope.levels(envelope.rms(smoothing:true)))
        }
        let widths = [[1.0,0.86,1,1.15,1,1],[1.0,1,0.64,1,1.15,1]]
        for (i,name) in Fixture.cast.enumerated() {
            let original = try JSONDecoder().decode(Drawing.self,from:Fixture.drawing(left:i==1)).checked()
            let face = p.layers.first { $0.name == name+" · 面部" }!
            let parts = face.childIDs.compactMap { p.layer($0) }
            check(parts.count == 4 && parts.map(\.name) == ["头","眼神","眉毛","口型"].map { name+" · "+$0 } &&
                  parts.prefix(3).compactMap(\.art).flatMap(\.shapes) == original.parts.first { $0.joint == "头" }!.art.shapes,
                  "exact eye, glint, brow and remaining head ink, in original paint order")
            let eye = parts[1], brow = parts[2], mouth = parts[3]
            check(eye.anim.scaleY.keys.contains { $0.value < 0.6 } &&
                  brow.anim.y.keys.contains { $0.value < 0 } && mouth.childIDs.count == 4,
                  "an independently editable brow beat and eye squint")
            for (level,id) in mouth.childIDs.enumerated() {
                let cel = p.layer(id)!, base = cel.art!, bank = cel.pointAnimation!
                check(base.shapes == original.poses[level] && bank.keys.count == 6 && bank.keys.allSatisfy(\.hold) &&
                      Set(bank.keys.map(\.positions)).count == 3,"no flattening, extra mouth, recolouring or substitution")
                for (k,cut) in cuts.enumerated() {
                    let time = Double(cut.lowerBound)/24
                    let art = cel.vectorArt(at:time)!
                    let ratio = Rect.bounding(points:bank.keys[k].positions).width / Rect.bounding(points:bank.keys[0].positions).width
                    check(abs(ratio-widths[i][k]) < 1e-7 && art.pointTopology == base.pointTopology &&
                          (widths[i][k] != 1 || art == base) &&
                          cel.vectorArt(at:(Double(cut.upperBound)-0.1)/24) == art,
                          "held, cast-specific contours with no cut interpolation at actor \(i) cel \(level) shot \(k)")
                }
            }
            for f in 0..<288 {
                let pose = Pose(project:p,time:p.frameClock.seconds(f))
                check(pose.activeSwitchChild(mouth)?.id == mouth.childIDs[selected[i][f]],"dry voice controls exposure \(f) actor \(i)")
            }
        }
        try await preserveImportedFace(control,configure:configure)
        try harborSetChecks()
        print("PASS drawn dialogue · intercepted board + 2 original drawings, 4 private takes, 576 switch samples, 48 held point keys, independent eyes/brows; mixed import preserved and missing rig rejected")
    }

    private static func harborSetChecks() throws {
        check(FilmAgentStory.cinematicSet("剧情成片：6秒，电影布景，【灯塔湾】小兔挥手。") &&
              !FilmAgentStory.cinematicSet("剧情成片：6秒，不用电影布景，【灯塔湾】小兔挥手。") &&
              !FilmAgentStory.cinematicSet("剧情成片：【灯塔湾】小兔说：“电影布景，灯光变亮。”"),
              "the caller, not the quoted dialogue, chooses the richer set")
        var p = Project()
        p.duration = 6; p.fps = 24; p.canvasWidth = 1920; p.canvasHeight = 1080
        let localBrief = "剧情成片：6秒，电影布景，【灯塔湾】小狐狸站在栈桥。小狐狸挥手。【森林】小狐狸点头。【灯塔湾】固定机位小狐狸鞠躬。"
        let script = try FilmAgentStory.local(localBrief,actorIDs:[],hasBackdrop:false)
        let locations = try FilmAgentStory.locations(localBrief,board:script.board)
        check(locations == ["灯塔湾","灯塔湾","森林","灯塔湾"],
              "one local paragraph can revisit the same location")
        try DirectorStage.stageLocations(["灯塔湾","森林","灯塔湾"],cuts:[0..<48,48..<96,96..<144],cinematic:true,in:&p)
        try ProjectFile.validate(p)
        let ferries = p.layers.filter { $0.tags.contains("harbor-ferry") }
        check(ferries.count == 1 && p.layers.filter { $0.tags.contains("cinema-harbor") }.count == 7,
              "one reusable harbor for both visits")
        let ferry = ferries[0]
        for f in 0..<144 {
            let t = p.frameClock.seconds(f)
            let u = max(0,min(1,(t/6-0.08)/0.92))
            let position = 978*pow(1-u,1.64)
            check(abs(ferry.anim.x.value(at:t)-position) < 1e-7 &&
                  Pose(project:p,time:t).isVisible(ferry) == (f<48 || f>=96),
                  "the ferry keeps travelling while offstage, frame \(f)")
        }
        var occupied = Project()
        occupied.duration = 6; occupied.fps = 24; occupied.canvasWidth = 1920; occupied.canvasHeight = 1080
        occupied.layers = [DirectorStage.vector("existing",[.init(fillHex:"#101010",
            commands:Shapes.circle(center:Vec2(100,100),r:60))],2)]
        let old = occupied
        check(!CinemaLighting.installHarborSet(in:&occupied) && occupied == old,"never overwrite a staged reference")
    }

    private static func preserveImportedFace(_ prompt:String,configure:@MainActor (AppModel)->Void) async throws {
        guard let brief = DirectorRequest.agentFilmBrief(prompt) else { throw DirectionFailure("Agent route") }
        let drawing = try JSONDecoder().decode(DirectorDrawing.Speaking.self,
            from:DrawnVoiceFixture.drawing(left:false)).checked()
        var source = Project(name:"private artist")
        source.duration = 12; source.fps = 24
        let rig = try DirectorStage.install(.drawing(drawing.parts),name:"私人角色",index:0,original:Project(),into:&source)
        let actor = source.layers[rig.base].id
        let id = try FilmAgentStory.prepareSpeaker("私人角色",localLead:false,device:false,drawnMouths:drawing.poses,in:&source)
        let cel = source.layerIndex(source.layer(id)!.childIDs[0])!
        try source.layers[cel].keyPoint(.init(shape:0,command:0,role:.anchor),to:Vec2(44,-369),at:0)
        let expected = source.layers[cel]
        let mixed = AppModel()
        configure(mixed)
        let reference = DirectorStage.vector("本机参考布景",[.init(fillHex:"#482663",
            commands:Shapes.rect(Rect(minX:0,minY:0,maxX:1920,maxY:1080)))],-800)
        await mixed.runConversationFilm(.init(brief:brief),
            assets:.init(source:source,actorIDs:[actor],hasBackdrop:true,decorate:{ $0.layers.append(reference) }),
            protocolClass:FilmFixture.self)
        let retained = mixed.project.layers.first { $0.name.hasSuffix(expected.name) }
        check(mixed.commits == 1 && FilmFixture.calls.count == 2 &&
              FilmFixture.calls.allSatisfy { !$0.contains("私人角色") && !$0.contains("private artist") } &&
              retained?.art == expected.art && retained?.pointAnimation?.keys.map(\.positions) == expected.pointAnimation?.keys.map(\.positions) &&
              mixed.project.layers.filter { $0.tags.contains("film-mouth-expression") }.count == 4 &&
              mixed.project.layers.filter { $0.tags.contains("film-eyes") }.count == 1 &&
              mixed.project.layer(reference.id) == reference &&
              !mixed.project.layers.contains { $0.tags.contains("cinema-harbor") } &&
              !mixed.filmAgent.steps.contains { $0.contains("灯塔湾电影布景") },
              "preserve a supplied reference backdrop and imported mouth in cinema mode: \(mixed.notes)")
        source.layers[source.layerIndex(id)!].tags.removeAll { $0 == "mouth" }
        let blocked = AppModel(), before = blocked.project
        configure(blocked)
        await blocked.runConversationFilm(.init(brief:brief),assets:.init(source:source,actorIDs:[actor]),protocolClass:FilmFixture.self)
        check(blocked.commits == 0 && blocked.project == before && blocked.optionsUsed == nil &&
              blocked.filmAgent.failure?.contains("口型") == true && MiMoOfflineProtocol.calls == 0,
              "no guessed jaw, external speech call or replacement for an unsupported imported rig")
    }
}
