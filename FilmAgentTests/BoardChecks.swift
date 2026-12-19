import Foundation

extension FilmAgentTests {
    /// Independent integer oracle. For three actors, fix the middle actor and
    /// choose each outside actor independently. No pooling or rounding formula.
    private static func verifyAllPlacements() {
        var pair = DirectorBoard.legend
        var triple = pair
        triple.cast.append(.init(name:"旅人",design:"白衣"))
        for i in triple.shots.indices {
            triple.shots[i].moves.append("静候")
            triple.shots[i].end = [20,50,80]
        }
        var count = 0
        func square(_ x:Int) -> Int { x*x }
        for a in 12...88 {
            for b in a...88 {
                pair.shots[0].end = [a,b]
                let p = pair.spacingForGeneration().board.shots[0].end
                var cost = Int.max
                for left in 12...70 {
                    cost = min(cost,square(a-left) + square(b-max(b,left+18)))
                }
                precondition(p.count == 2 && p[0] >= 12 && p[1] <= 88 && p[1]-p[0] >= 18 &&
                    cost == square(a-p[0])+square(b-p[1]),"nonoptimal pair \(a),\(b) → \(p)")
                count += 1
                for c in b...88 {
                    triple.shots[0].end = [a,b,c]
                    let q = triple.spacingForGeneration().board.shots[0].end
                    var best = Int.max
                    for middle in 30...70 {
                        let edge = square(a-min(a,middle-18)) + square(c-max(c,middle+18))
                        best = min(best,edge+square(b-middle))
                    }
                    precondition(q.count == 3 && q[0] >= 12 && q[2] <= 88 && q[1]-q[0] >= 18 &&
                        q[2]-q[1] >= 18 && best == square(a-q[0])+square(b-q[1])+square(c-q[2]),
                        "nonoptimal triple \(a),\(b),\(c) → \(q)")
                    count += 1
                }
            }
        }
        check(count == 82_082,"all bounded pairs and triples including ties")
        print("Board spacing · \(count) ordered placements against independent least-movement oracle")
    }

    /// Only the HTTP response bytes are scripted. Use the production model
    /// contracts, board validation, local compiler and stereo synthesis.
    private static func directedScoreChecks() async throws {
        let brief = "生成6秒武松打虎短片，第一镜只留底乐，第二镜过半时加入低频脉冲，第三镜后段柔音琴，第四镜弦乐"
        check(DirectorRequest.agentFilmBrief("Agent："+brief) == brief,"agent routes a new film with music direction")
        var board = DirectorBoard.legend
        board.shots[0].cue = .bed
        board.shots[1].cue = .pulse
        board.shots[1].cueAt = 50
        board.shots[2].cue = .felt
        board.shots[2].cueAt = 75
        board.shots[3].cue = .strings
        let legacy = try DirectorBoard.legend.musicPlan(6)
        check(legacy.notes.isEmpty && legacy.mix.clips.count == 7 &&
              legacy.mix.clips[3].score?.kind == .pulse,"absent fields keep action-based scoring")
        for percent in [Int.min,-1,76,Int.max] {
            var bad = board
            bad.shots[1].cueAt = percent
            check((try? bad.checked(brief:brief)) == nil && (try? bad.music(6)) == nil,"out-of-range cue rejected before arithmetic")
        }
        var bad = board
        bad.shots[0].cueAt = 0
        check((try? bad.checked(brief:brief)) == nil,"bed alone has no accent offset")
        bad.shots[0].cue = nil
        check((try? bad.music(6)) == nil,"orphan cueAt is not an automatic cue")
        let unknown = Data(#""untrusted-not-a-sound-path""#.utf8)
        check((try? JSONDecoder().decode(DirectorBoard.MusicCue.self,from:unknown)) == nil,"no arbitrary instrument or resource")
        let endpoint = "https://example.invalid/board-fixture/v1"
        func run(_ provider:CloudProvider,_ text:String) async -> AppModel {
            let vm = AppModel()
            vm.plannerKind = .cloud; vm.cloudProvider = provider
            vm.cloudBaseURL = endpoint; vm.cloudModel = "glm-5.4"
            await vm.runConversationFilm(.init(brief:text),protocolClass:FilmFixture.self)
            return vm
        }
        for provider in [CloudProvider.anthropic,.openAI] {
            FilmFixture.reset(boards:[bad,board])
            let vm = await run(provider,brief)
            let calls = FilmFixture.calls
            check(calls.count == 4 && calls[0].contains("cueAt") && calls[1].contains("镜头 1 的 cueAt") &&
                  calls.dropFirst(2).allSatisfy({ $0.contains("pieces") }),"one board retry then two artwork requests")
            check(vm.commits == 1 && vm.optionsUsed?.includeAudio == true,"directed music installation \(vm.notes)")
            let again = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(vm.project))
            try ProjectFile.validate(again)
            guard let mix = again.audioArrangement else { fatalError("missing editable music") }
            check(mix.isPublished(in:again) && mix.fileClips.isEmpty && mix.clips.count == 6,
                  "one bed and five accents without files or TTS")
            check(mix.clips.compactMap { $0.score?.kind } == [.strings,.pulse,.felt,.strings,.pulse,.felt],
                  "explicit cues override action, automatic shots remain")
            // Weight 4:3:3:2:3:5 allocates [26,23,23,19,23,30] frames.
            check(mix.clips.map { Int(($0.start*48_000).rounded()) } == [0,76000,132000,144000,182000,228000] &&
                  mix.clips.map(\.playbackFrames) == [288000,22000,12000,38000,46000,60000],
                  "rounded onsets and exact cut ends survive reopening")
            check(vm.filmAgent.steps.contains("镜 2 · 配乐重音 · 低频脉冲 · F38") &&
                  vm.filmAgent.steps.contains("镜 1 · 只留底乐"),"staged native score receipt")
            let isolate = AudioArrangement(clips:[mix.clips[1]])
            let stem = try AudioMixEngine.render(isolate,duration:6) { _,_,_ in fatalError("must not access a file") }
            check(stem.samples[..<152000].allSatisfy({ $0 == 0 }) &&
                  stem.samples[152000..<196000].contains(where:{ abs($0)>0.001 }) &&
                  stem.samples[196000...].allSatisfy({ $0 == 0 }),"pulse only spans second half of shot two")
        }
        FilmFixture.reset(boards:[board])
        let muted = await run(.anthropic,"生成6秒武松打虎短片，不要配乐")
        check(muted.commits == 1 && muted.project.audio == nil && muted.project.audioArrangement == nil &&
              !muted.filmAgent.steps.contains(where:{ $0.contains("配乐重音") }),"provider cannot enable music")
        FilmFixture.reset()
    }

    private static func timedLensChecks() async throws {
        let story = "生成6秒武松打虎短片，第一镜先停20%再匀速推到80%，最后一镜渐慢拉远，不要配乐"
        check(DirectorRequest.agentFilmBrief("Agent："+story) == story,"timed lens film route")
        var board = DirectorBoard.legend
        board.shots[0].cameraTiming = .init(start:20,end:80,curve:.linear)
        board.shots[5].cameraTiming = .init(start:25,end:100,curve:.easeOut)
        var bad = board
        bad.shots[0].cameraTiming = .init(start:50,end:60,curve:.linear)
        for provider in [CloudProvider.openAI,.anthropic] {
            FilmFixture.reset(boards:[bad,board])
            let vm = AppModel()
            vm.plannerKind = .cloud; vm.cloudProvider = provider
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"; vm.cloudModel = "glm-5.4"
            await vm.runConversationFilm(.init(brief:story),protocolClass:FilmFixture.self)
            let calls = FilmFixture.calls
            check(calls.count == 4 && calls[0].contains("cameraTiming") && calls[1].contains("镜头 1 的 cameraTiming"),
                  "reject malformed lens timing before asking for art")
            check(vm.commits == 1 && vm.project.audio == nil && vm.project.audioArrangement == nil,
                  "timed shot installed without changing audio consent: \(vm.notes)")
            let p = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(vm.project))
            try ProjectFile.validate(p)
            let receipts = try DirectorStage.timedLensNotes(board,brief:story,seconds:6,in:p)
            check(receipts == ["镜 1 · 推进 · F5→F20 · 匀速","镜 6 · 拉远 · F121→F143 · 渐慢"] &&
                  receipts.allSatisfy({ vm.filmAgent.steps.contains($0) }),"exact shot-clock receipt after reopen")
            let track = p.camera.zoom
            func at(_ frame:Double) -> Double { track.value(at:frame/24) }
            let z = at(20)
            check((1.01...1.24).contains(z) && at(0)==1 && at(5)==1 && at(25.875)==z &&
                  abs(at(12.5)-(1+z)/2)<1e-9,"hold, ramp, hold and no next-lens bleed")
            let near = at(114)
            check(near > 1 && at(121)==near && abs(at(132)-(1+(near-1)/8))<1e-9 && at(143)==1,
                  "last shot ease-out follows local phase")
            var changed = p
            changed.camera.x.setKey(time:5.0/24,value:1000,easing:.linear)
            changed.camera.x.setKey(time:0,value:1000,easing:.segmentStep)
            check((try? DirectorStage.timedLensNotes(board,brief:story,seconds:6,in:changed)) == nil,"reject a shifted pan with the same window")
            changed = p
            changed.camera.zoom.setKey(time:9.0/24,value:1.1)
            check((try? DirectorStage.timedLensNotes(board,brief:story,seconds:6,in:changed)) == nil,"reject concealed key inside timed ramp")
        }
        FilmFixture.reset()
    }

    private static func timedGestureChecks() async throws {
        let story = "生成6秒武松打虎短片，第二镜武松先点头，猛虎随后摇头，不要配乐"
        var board = DirectorBoard.legend
        board.shots[1].lens = "双人"
        board.shots[1].moves = ["点头","摇头"]
        board.shots[1].end = [33,82]
        board.shots[1].gestureTiming = [.init(actor:0,start:0,end:50,strength:80),
                                        .init(actor:1,start:50,end:100,strength:65)]
        var bad = board
        bad.shots[1].gestureTiming = [.init(actor:0,start:10,end:15)]
        for provider in [CloudProvider.openAI,.anthropic] {
            FilmFixture.reset(boards:[bad,board])
            let vm = AppModel()
            vm.plannerKind = .cloud; vm.cloudProvider = provider
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"; vm.cloudModel = "glm-5.4"
            await vm.runConversationFilm(.init(brief:story,requiresModelAPI:true),protocolClass:FilmFixture.self)
            let calls = FilmFixture.calls
            check(calls.count == 4 && calls[0].contains("gestureTiming") && calls[1].contains("镜头 2 的 gestureTiming"),
                  "reject invalid actor timing before drawing")
            check(vm.commits == 1 && vm.project.audio == nil,"staggered gestures commit once: \(vm.notes)")
            let p = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(vm.project))
            try ProjectFile.validate(p)
            let notes = try DirectorStage.gestureNotes(board,seconds:6,in:p)
            check(notes == ["镜 2 · 武松 · 点头 F26→F37 · 强度 80%","镜 2 · 猛虎 · 摇头 F37→F48 · 强度 65%"] &&
                  notes.allSatisfy({ vm.filmAgent.steps.contains($0) }),"exact actor windows survive reopen")
            guard let i = p.layers.firstIndex(where:{ $0.name == "武松 · 头" }),
                  let j = p.layers.firstIndex(where:{ $0.name == "猛虎 · 头" }) else { throw DirectionFailure("原画缺头部") }
            let lead = p.layers[i].anim.rotation, other = p.layers[j].anim.rotation
            check(abs(lead.value(at:29.0/24)) > 2 && other.value(at:29.0/24) == 0 &&
                  abs(lead.value(at:42.0/24)) < 1e-7 && abs(other.value(at:42.0/24)) > 1,
                  "opposite hold and reaction on two actors")
            var changed = p
            changed.layers[i].anim.rotation.setKey(time:42.0/24,value:2,easing:.linear)
            check((try? DirectorStage.gestureNotes(board,seconds:6,in:changed)) == nil,"no concealed second nod")
            changed = p
            changed.layers[j].anim.x.setKey(time:42.0/24,value:0,easing:.linear)
            check((try? DirectorStage.gestureNotes(board,seconds:6,in:changed)) == nil,"reject missing lateral shake")
            // Mouth switch migration must retain the very same keyed readback.
            var speaking = p
            let pose = [VectorShape(fillHex:"#884433",commands:Shapes.ellipse(center:Vec2(0,-350),rx:6,ry:2))]
            _ = try FilmAgentStory.prepareSpeaker("武松",localLead:false,device:false,
                drawnMouths:Array(repeating:pose,count:4),in:&speaking)
            let migrated = try DirectorStage.gestureNotes(board,seconds:6,in:speaking)
            check(migrated == notes,"speech wrapper preserves actor timing")

            // The fixture intentionally lacks a separate near arm. Never
            // install a silent non-wave or overwrite the previous film.
            var wave = board
            wave.shots[1].moves[0] = "挥手"
            FilmFixture.reset(boards:[wave])
            let before = vm.project.layers.map(\.id)
            let waving = story.replacingOccurrences(of:"点头",with:"挥手")
            await vm.runConversationFilm(.init(brief:waving,requiresModelAPI:true),protocolClass:FilmFixture.self)
            let rejected = FilmFixture.calls
            check(rejected.count == 3 && rejected[1].contains("separate 近臂") &&
                  rejected[2].contains("定时挥手需要独立") && vm.commits == 1 &&
                  vm.project.layers.map(\.id) == before,"missing arm rejected inside drawing retry")
        }
        FilmFixture.reset()
    }

    private static func throwArcChecks() async throws {
        let story = "剧情成片：8秒，无配乐，林舟与阿洛各自就位。高弧抛接，林舟把星星抛给阿洛。低弧抛接，阿洛把星星抛回给林舟。两人点头。"
        let board = DirectorBoard(title:"一来一回",setting:DirectorBoard.settings[0],
            cast:[.init(name:"林舟",design:"蓝衣"),.init(name:"阿洛",design:"红衣")],
            shots:[.init(beat:"走到位置",lens:"全景",moves:["前行","前行"],end:[25,75],weight:1),
                   .init(beat:"高抛星星",lens:"全景",moves:["抛出","接住"],end:[25,75],weight:1,prop:"star",throwArc:.high),
                   .init(beat:"低弧回传",lens:"全景",moves:["接住","抛出"],end:[25,75],weight:1,prop:"star",throwArc:.low),
                   .init(beat:"两人点头",lens:"全景",moves:["点头","点头"],end:[25,75],weight:1)])
        try board.validateGestures(brief:story,seconds:8)
        check((try? board.validateGestures(brief:story,seconds:8,imported:[1])) == nil,"no fallback imported grip")
        var bad = board
        bad.shots[2].moves = ["抛出","接住"]
        check((try? bad.checked(brief:story)) == nil,"new owner must return the star")
        bad = board
        bad.lockedShotFrames = [49,47,48,48]
        check((try? bad.validateGestures(brief:story,seconds:8)) == nil,"reject short paced cut")
        bad = board
        bad.shots[2].throwArc = nil
        check((try? bad.checked(brief:story)) == nil,"no silent default for explicit low return")
        let unmarked = story.replacingOccurrences(of:"高弧抛接，",with:"").replacingOccurrences(of:"低弧抛接，",with:"")
        var old = bad
        old.shots[1].throwArc = nil
        _ = try old.checked(brief:unmarked)
        let legacy = try JSONEncoder().encode(old)
        check(!String(decoding:legacy,as:UTF8.self).contains("throwArc"),"no arc key on legacy board")
        let quoted = "生成8秒动画，台词是“高弧抛接，低弧抛接”，林舟挥手"
        check((try? board.checkThrowRequest(quoted,model:true)) == nil,"dialogue cannot request a new trajectory")
        try board.checkThrowRequest(unmarked) // Manual picker remains available.
        let unknown = Data(#""impossible""#.utf8)
        check((try? JSONDecoder().decode(DirectorBoard.ThrowArc.self,from:unknown)) == nil,"closed vocabulary")
        for provider in [CloudProvider.openAI,.anthropic] {
            FilmFixture.reset(boards:[bad,board])
            let vm = AppModel()
            vm.plannerKind = .cloud; vm.cloudProvider = provider
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"; vm.cloudModel = "glm-5.4"
            await vm.runConversationFilm(.init(brief:story,requiresModelAPI:true),protocolClass:FilmFixture.self)
            let calls = FilmFixture.calls
            check(calls.count == 4 && calls[0].contains("throwArc") && calls[1].contains("不能省略或调换") &&
                  calls.suffix(2).allSatisfy({ $0.contains("For throwArc draw") }),"repair then request palms")
            check(vm.commits == 1,"throw setup failed: \(vm.notes)")
            let p = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            let notes = try DirectorStage.throwNotes(board,seconds:8,in:p)
            check(notes.count == 2 && notes.allSatisfy({ vm.filmAgent.steps.contains($0) }),"post-audio readback after reopen")
            let cues = try FilmPropFoley.plan(board,seconds:8,in:p)
            check(cues.map(\.frame) == [85,133],"catch foley remains on the exact arrival frames")
            let props = p.layers.filter { $0.tags.contains("film-prop:star") }
            check(props.count == 1,"one physical star across both arcs")
            let star = props[0]
            let index = p.layers.firstIndex(where:{ $0.id == star.id })!
            func point(_ f:Int) -> Vec2 {
                let pose = Pose(project:p,time:Double(f)/24)
                return pose.layerTransform[star.id]!.apply(star.pivot)
            }
            for (start,lift) in [(58,304.0),(106,88.0)] {
                let a = point(start),b = point(start+27)
                check(start == 58 ? b.x>a.x : b.x<a.x,"opposing flights")
                for offset in 1..<27 {
                    let u = Double(offset)/27
                    let y = a.y+(b.y-a.y)*u-4*lift*u*(1-u)
                    check(abs(point(start+offset).y-y)<1e-5,"lift relative to the true endpoint chord")
                }
            }
            let arm = p.layers.first { $0.name == "林舟 · 近臂" }!
            let final = Pose(project:p,time:191.0/24)
            let hand = final.layerTransform[arm.id]!.apply(final.boneTail(p.bone(arm.boundBoneIDs[2])!))
            check(point(191).distance(to:hand)<1e-5,"return stays with the new owner in the next shot")
            for f in [48,58,71,85,95,106,120,133,143] {
                var changed = p
                changed.layers[index].anim.y.setKey(time:Double(f)/24,value:point(f).y+2,easing:.linear)
                check((try? DirectorStage.throwNotes(board,seconds:8,in:changed)) == nil,"reject corrupted prop keys, frame \(f)")
            }
            var cropped = p
            cropped.camera.x.setKey(time:71.0/24,value:3500,easing:.linear)
            check((try? DirectorStage.throwNotes(board,seconds:8,in:cropped)) == nil,"reject hidden apex")
            var wrong = board
            wrong.shots[1].throwArc = .low
            check((try? DirectorStage.throwNotes(wrong,seconds:8,in:p)) == nil,"cannot relabel a high arc")
        }
        FilmFixture.reset()
    }

    private static func handshakeBeatChecks() async throws {
        let story = "生成6秒动画短片，林舟和阿洛走近，两人握手上下摇两次，然后停下，不要配乐"
        let board = DirectorBoard(title:"重逢",setting:DirectorBoard.settings[0],
            cast:[.init(name:"林舟",design:"蓝衣"),.init(name:"阿洛",design:"红衣")],
            shots:[.init(beat:"两人走近",lens:"全景",moves:["前行","前行"],end:[41,59],weight:1),
                   .init(beat:"两人握手",lens:"双人",moves:["握手","握手"],end:[41,59],weight:4,handshakeBeat:2),
                   .init(beat:"松手停下",lens:"全景",moves:["静候","静候"],end:[41,59],weight:1)])
        let cut = board.cuts(6)[1]
        check(cut == 30..<114,"shared grip uses final weight clock")
        try board.validateGestures(brief:story,seconds:6)
        for invalid in [Int.min,0,3,Int.max] {
            var malformed = board
            malformed.shots[1].handshakeBeat = invalid
            check((try? malformed.checked(brief:story)) == nil,"reject uncontrolled count")
        }
        var bad = board
        bad.shots[1].weight = 1
        check((try? bad.validateGestures(brief:story,seconds:6)) == nil,"48 frames cannot show two measured cycles")
        var one = bad
        one.shots[1].handshakeBeat = 1
        let once = story.replacingOccurrences(of:"摇两次",with:"摇一次")
        try one.validateGestures(brief:once,seconds:6)
        check((try? one.validateGestures(brief:once,seconds:6,imported:[0])) == nil,"no guessed arm for an import")
        check((try? one.checked(brief:story)) == nil,"one pump cannot satisfy a two-pump request")
        var legacy = board
        legacy.shots[1].handshakeBeat = nil
        check((try? legacy.checked(brief:story)) == nil,"do not silently convert authored beats to a static grip")
        let still = story.replacingOccurrences(of:"上下摇两次",with:"")
        check((try? legacy.checked(brief:still)) != nil,"ordinary handshake remains compatible")
        var wrong = board
        wrong.shots[1].moves = ["静候","静候"]
        check((try? wrong.checked(brief:story)) == nil,"forbid orphan count")
        for provider in [CloudProvider.openAI,.anthropic] {
            FilmFixture.reset(boards:[bad,board])
            let vm = AppModel()
            vm.plannerKind = .cloud; vm.cloudProvider = provider
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"; vm.cloudModel = "glm-5.4"
            await vm.runConversationFilm(.init(brief:story,requiresModelAPI:true),protocolClass:FilmFixture.self)
            let calls = FilmFixture.calls
            check(calls.count == 4 && calls[0].contains("handshakeBeat") && calls[1].contains("至少 72 帧") &&
                  calls.suffix(2).allSatisfy({ $0.contains("For handshakeBeat draw") }),
                  "bad clock retried before requesting six-point arm data")
            check(vm.commits == 1,"animated handshake installs exactly once: \(vm.notes)")
            let reopened = try ProjectFile.decode(JSONEncoder().encode(vm.project))
            let notes = try DirectorStage.handshakeNotes(board,seconds:6,in:reopened)
            check(notes.count == 1 && notes[0].contains("握手起落 2 次") && vm.filmAgent.steps.contains(notes[0]),
                  "reopen reproduces two strokes and final audit")
            let layers = reopened.layers.filter { $0.name.hasSuffix(" · 近臂") }
            check(layers.count == 2,"two native hands")
            var peaks = Array(repeating:0.0,count:4)
            for f in cut {
                let u = Double(f-cut.lowerBound)/Double(cut.count-1)
                guard u>0.35,u<0.65 else { continue }
                let pose = Pose(project:reopened,time:Double(f)/24)
                let hands = layers.map { layer in
                    pose.layerTransform[layer.id]!.apply(pose.boneTail(reopened.bone(layer.boundBoneIDs[2])!))
                }
                check(hands[0].distance(to:hands[1]) < 1e-5,"palm contact through both beats")
                let half = Int(4*(u-0.35)/0.3)
                let y = hands[0].y - (869.0+5.5-265)
                peaks[half] = max(peaks[half],half.isMultiple(of:2) ? -y : y)
            }
            check(peaks.allSatisfy({ $0>12 }),"four alternating lobes on whole picture frames")
            var broken = reopened
            let palm = layers[1].boundBoneIDs[2]
            let i = broken.bones.firstIndex(where:{ $0.id == palm })!
            let t = Double(cut.lowerBound+cut.count/2)/24
            broken.bones[i].anim.rotation.setKey(time:t,value:45,easing:.linear)
            check((try? DirectorStage.handshakeNotes(board,seconds:6,in:broken)) == nil,
                  "reject a one-hand edit even if the stage tag survives")
            broken = reopened
            broken.camera.x.setKey(time:t,value:3000,easing:.linear)
            check((try? DirectorStage.handshakeNotes(board,seconds:6,in:broken)) == nil,"reject a late crop")
            var mismatched = board
            mismatched.shots[1].handshakeBeat = 1
            check((try? DirectorStage.handshakeNotes(mismatched,seconds:6,in:reopened)) == nil,
                  "a valid grip cannot pass as another requested cadence")
        }
        FilmFixture.reset()
    }

    private static func colourRelayChecks() async throws {
        let story = "生成6秒武松打虎短片，光色接力，首镜暖，第三镜冷，尾镜还原，不要配乐"
        check(DirectorRequest.agentFilmBrief("Agent："+story) == story,"relay follows normal delivery route")
        var board = DirectorBoard.legend
        board.shots[0].lightCue = .amber
        board.shots[2].lightCue = .cool
        board.shots[5].lightCue = .neutral
        for provider in [CloudProvider.openAI,.anthropic] {
            FilmFixture.reset(boards:[.legend,board])
            let vm = AppModel()
            vm.plannerKind = .cloud; vm.cloudProvider = provider
            vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"; vm.cloudModel = "glm-5.4"
            await vm.runConversationFilm(.init(brief:story,requiresModelAPI:true),protocolClass:FilmFixture.self)
            let calls = FilmFixture.calls
            check(calls.count == 4 && calls[0].contains("lightCue") && calls[1].contains("光色接力至少需要一镜"),
                  "repair omitted grading plan before any artwork request")
            check(vm.commits == 1 && vm.project.audio == nil && vm.project.audioArrangement == nil,
                  "relay has no audio permission: \(vm.notes)")
            let p = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(vm.project))
            try ProjectFile.validate(p)
            let notes = try DirectorStage.lightNotes(board,brief:story,seconds:6,in:p)
            check(notes == ["镜 1 · 光色接力 · 原色→暖琥珀 · F0→F25",
                            "镜 3 · 光色接力 · 暖琥珀→冷月蓝 · F49→F71",
                            "镜 6 · 光色接力 · 冷月蓝→原色 · F114→F143"] &&
                  notes.allSatisfy({ vm.filmAgent.steps.contains($0) }),"exact post-pacing gradient receipts")
            guard let i = p.layers.firstIndex(where:{ $0.tags.contains("director:colour-relay:amber") }),
                  let j = p.layers.firstIndex(where:{ $0.tags.contains("director:colour-relay:cool") }) else {
                throw DirectionFailure("光色接力图层缺失")
            }
            let a = p.layers[i].anim.opacity, b = p.layers[j].anim.opacity
            check(a.value(at:0)==0 && a.value(at:25.5/24)==0.12 && a.value(at:48.75/24)==0.12 &&
                  abs(a.value(at:60.0/24)-0.06)<1e-8 && abs(b.value(at:60.0/24)-0.06)<1e-8 &&
                  b.value(at:98.0/24)==0.12 && b.value(at:143.0/24)==0,"hold, crossfade, hold and restore")
            var damaged = p
            damaged.layers[i].anim.opacity.setKey(time:42.0/24,value:1)
            check((try? DirectorStage.lightNotes(board,brief:story,seconds:6,in:damaged)) == nil,
                  "reject hidden flash during hold")
            let before = vm.project.layers.map(\.id)
            FilmFixture.reset(boards:[board,board])
            let denied = story.replacingOccurrences(of:"光色接力",with:"不要光色接力")
            await vm.runConversationFilm(.init(brief:denied,requiresModelAPI:true),protocolClass:FilmFixture.self)
            let retries = FilmFixture.calls
            check(retries.count == 2 && !retries[0].contains("lightCue") && retries[1].contains("请省略 lightCue")
                  && vm.commits == 1 && vm.project.layers.map(\.id) == before,"provider cannot opt in or replace the film")
            FilmFixture.reset()
            await vm.runConversationFilm(.init(brief:story,localOnly:true),protocolClass:FilmFixture.self)
            check(FilmFixture.calls.isEmpty && vm.commits == 1,"offline never routes to provider")
        }
        FilmFixture.reset()
    }

    static func boardChecks() async throws {
        try await colourRelayChecks()
        try await timedGestureChecks()
        try await handshakeBeatChecks()
        try await throwArcChecks()
        try await timedLensChecks()
        try await directedScoreChecks()
        verifyAllPlacements()
        let brief = "生成6秒武松打虎动画"
        check(DirectorRequest.routes(brief),"film chat route")
        var crowded = DirectorBoard.legend
        crowded.shots[0].end = [45,51]
        crowded.shots[1].end = [12,12]
        crowded.shots[2].end = [88,88]
        var expected = DirectorBoard.legend
        expected.shots[0].end = [39,57]
        expected.shots[1].end = [12,30]
        expected.shots[2].end = [70,88]
        let placed = crowded.spacingForGeneration()
        check(placed.board == expected && placed.corrected == [1,2,3],"preserve cast, shots, action, framing and timing")
        check(expected.spacingForGeneration().corrected.isEmpty,"valid shots require no repair")
        check((try? crowded.checked(brief:brief)) == nil,"manual review is not silently rewritten")
        _ = try placed.board.checked(brief:brief)
        for illegal in [[66,30],[11,20],[87,89],[Int.min,Int.max],[20],[],[20,20,40]] {
            var board = DirectorBoard.legend
            board.shots[0].end = illegal
            check(board.spacingForGeneration().board == board && (try? board.checked(brief:brief)) == nil,
                  "ambiguous/range errors remain errors: \(illegal)")
        }
        func rejects(_ field:String, change:(inout DirectorBoard.Shot)->Void) {
            var draft = crowded
            change(&draft.shots[0])
            do {
                _ = try draft.spacingForGeneration().board.checked(brief:brief)
                fatalError("accepted invalid \(field)")
            } catch {
                let problem = (error as? DirectionFailure)?.message ?? ""
                check(problem.contains(field) && problem.contains("镜头 1") && !problem.contains("18%") &&
                      !problem.contains("DO_NOT_ECHO"),"field-specific, redacted failure \(problem)")
            }
        }
        rejects("beat") { $0.beat = "" }
        rejects("lens") { $0.lens = "DO_NOT_ECHO" }
        rejects("prop") { $0.prop = "DO_NOT_ECHO" }
        rejects("weight") { $0.weight = 9 }
        rejects("moves") { $0.moves = ["静候"] }
        rejects("moves") { $0.moves[1] = "DO_NOT_ECHO" }
        var still = crowded
        for i in still.shots.indices { still.shots[i].moves = ["静候","静候"] }
        check((try? still.spacingForGeneration().board.checked(brief:brief)) == nil,"no-action guard")
        var wrong = crowded
        wrong.cast[0].name = "小猫"
        check((try? wrong.spacingForGeneration().board.checked(brief:brief)) == nil,"cast substitution guard")

        // Shared lift is a real paired action, not a free-form beat or
        // an ordinary single-owner crate. Keep the old board schema intact.
        let liftBrief = "剧情成片：林舟与阿洛一起抬起箱子。"
        var liftBoard = DirectorBoard(title:"合力",setting:DirectorBoard.settings[0],
            cast:[.init(name:"林舟",design:"蓝衣"),.init(name:"阿洛",design:"红衣")],
            shots:[
                .init(beat:"两人就位",lens:"全景",moves:["静候","静候"],end:[41,59],weight:1),
                .init(beat:"共同抬起箱子",lens:"全景",moves:["共同抬举","共同抬举"],end:[41,59],weight:2,prop:"crate"),
                .init(beat:"松手",lens:"双人",moves:["静候","静候"],end:[41,59],weight:1)
            ])
        check((try? liftBoard.checked(brief:liftBrief)) != nil &&
              (try? liftBoard.checked(brief:"林舟与阿洛挥手。")) == nil &&
              (try? liftBoard.checked(brief:"林舟与阿洛不要一起抬起箱子。")) == nil,
              "shared lift requires explicit non-negated intent")
        let legalLift = liftBoard
        var movingLift = legalLift
        movingLift.shots[1].end = [42,60]
        check((try? movingLift.checked(brief:liftBrief)) == nil,"stationary lift cannot pass board then fail blocking")
        var handshakeBoard = legalLift
        handshakeBoard.shots[1].moves = ["握手","握手"]
        handshakeBoard.shots[1].prop = nil
        let handBrief = "剧情成片：小狐狸和小兔走近。两人互相握手。"
        check((try? handshakeBoard.checked(brief:handBrief)) != nil,"stationary handshake accepted")
        for text in ["两人不要握手","两人不互相握手","两人拒绝握手","两人禁止共同握手"] {
            check((try? handshakeBoard.checked(brief:"剧情成片："+text+"。")) == nil,
                  "negated handshake cannot authorize a paired action")
        }
        var movingHand = handshakeBoard
        movingHand.shots[1].end = [42,60]
        check((try? movingHand.checked(brief:handBrief)) == nil,"moving handshake rejected before compile")
        let firstHand = handshakeBoard.shots[1]
        movingHand = handshakeBoard
        movingHand.shots[0] = firstHand
        check((try? movingHand.checked(brief:handBrief)) == nil,"first shot cannot bypass staging")
        let pairNames = ["小狐狸","小兔"]
        for (action,beat,gap) in [("握手","两人互相握手",18),("共同抬举","两人一起抬起箱子",18),
                                  ("共同推拉","两人一起推拉箱子",18),("拥抱","两人互相拥抱",8)] {
            let text = "剧情成片：小狐狸和小兔走近。"+beat+"。"
            let parsed = try FilmAgentStory.paragraphShots(text,names:pairNames)
            check(parsed?.count==3 && parsed?[0].moves==["前行","前行"] &&
                  parsed?[1].moves==[action,action] && parsed?[0].end==parsed?[1].end &&
                  (parsed.map { $0[0].end[1]-$0[0].end[0] } ?? 0)==gap,
                  "explicit paired approach uses matching contact gap")
        }
        let ordinary = try FilmAgentStory.paragraphShots("剧情成片：小狐狸和小兔走近。两人点头。",names:pairNames)
        check((ordinary.map { $0[0].end[1]-$0[0].end[0] } ?? 0)>=25,
              "ordinary walking retains the existing gap")
        check(FilmAgentStory.contactApproachPositions([46,54],gap:8)==[46,54] &&
              FilmAgentStory.contactApproachPositions([12,88],gap:18)==[41,59] &&
              FilmAgentStory.contactApproachPositions([60,40],gap:18)==nil,
              "approach never swaps cast or forces already-close actors apart")
        liftBoard.shots[1].moves[1] = "静候"
        check((try? liftBoard.checked(brief:liftBrief)) == nil,"reject unpaired lift")
        liftBoard = legalLift; liftBoard.shots[1].carry = 0
        check((try? liftBoard.checked(brief:liftBrief)) == nil,"reject concurrent single ownership")
        liftBoard = legalLift; liftBoard.shots[2].prop = "crate"
        check((try? liftBoard.checked(brief:liftBrief)) == nil,"reject repeated shared object outside shot")
        liftBoard = legalLift; liftBoard.shots[1].prop = "dot"
        check((try? liftBoard.checked(brief:liftBrief)) == nil,"reject unsupported grip geometry")

        let carryBrief = "剧情成片：林舟与阿洛一起搬运箱子向右。"
        var carryBoard = legalLift
        carryBoard.shots[1].moves = ["共同搬运","共同搬运"]
        carryBoard.shots[1].end = [46,64]
        carryBoard.shots[2].end = [46,64]
        check((try? carryBoard.checked(brief:carryBrief)) != nil,"explicit equal short travel")
        let legalCarry = carryBoard
        carryBoard.shots[1].end = [46,65]
        check((try? carryBoard.checked(brief:carryBrief)) == nil,"reject unequal shared travel")
        carryBoard = legalCarry; carryBoard.shots[1].end = [35,53]
        check((try? carryBoard.checked(brief:carryBrief)) == nil,"reject excessive or reversed travel")
        check((try? legalCarry.checked(brief:"林舟与阿洛不要一起搬运箱子向右。")) == nil,"negated carry rejected")

        var cross = legalCarry
        cross.shots[1].end = [43,61]
        cross.shots[2] = .init(beat:"继续共同搬运箱子",lens:"双人",moves:["共同搬运","共同搬运"],end:[46,64],weight:2,prop:"crate")
        let crossBrief = carryBrief+"搬运接切。"
        check((try? cross.checked(brief:crossBrief)) != nil &&
              (try? cross.sharedCarryRun(brief:crossBrief)) == 1..<3,"explicit contiguous shared carry cut")
        check((try? cross.checked(brief:carryBrief)) == nil,"never infer shared carry across a cut")
        var wrongCross = cross
        wrongCross.shots[2].end = [42,60]
        check((try? wrongCross.checked(brief:crossBrief)) == nil,"reject reverse travel")
        wrongCross = cross; wrongCross.shots[2].lens = "全景"
        check((try? wrongCross.checked(brief:crossBrief)) == nil,"require distinct camera coverage")
        wrongCross = cross; wrongCross.shots[2].end = [47,65]
        check((try? wrongCross.checked(brief:crossBrief)) == nil,"bound total displacement across both shots")

        let pushBrief = "剧情成片：林舟与阿洛一起推拉箱子。"
        var pushBoard = legalLift
        pushBoard.shots[1].moves = ["共同推拉","共同推拉"]
        check((try? pushBoard.checked(brief:pushBrief)) != nil,"explicit stationary paired push-pull")
        check((try? pushBoard.checked(brief:"林舟与阿洛不要一起推拉箱子。")) == nil,"negated push-pull rejected")
        let legalPush = pushBoard
        pushBoard.shots[1].end = [42,60]
        check((try? pushBoard.checked(brief:pushBrief)) == nil,"reject travelling push-pull")
        pushBoard = legalPush; pushBoard.shots[1].moves[1] = "静候"
        check((try? pushBoard.checked(brief:pushBrief)) == nil,"reject unpaired push-pull")
        pushBoard = legalPush; pushBoard.shots[1].prop = "ring"
        check((try? pushBoard.checked(brief:pushBrief)) == nil,"reject unsupported prop")

        let embraceBrief = "剧情成片：林舟与阿洛走近。两人互相拥抱。"
        var embraceBoard = legalLift
        embraceBoard.shots[0].moves = ["前行","前行"]
        embraceBoard.shots[0].end = [46,54]
        embraceBoard.shots[1] = .init(beat:"互相拥抱",lens:"双人",moves:["拥抱","拥抱"],end:[46,54],weight:2)
        embraceBoard.shots[2].end = [46,54]
        check((try? embraceBoard.checked(brief:embraceBrief)) != nil &&
              embraceBoard.spacingForGeneration().corrected.isEmpty,"explicit close embrace staging survives normalization")
        check((try? embraceBoard.checked(brief:"林舟与阿洛不要拥抱。")) == nil,"negated embrace rejected")
        var wrongEmbrace = embraceBoard
        wrongEmbrace.shots[1].end = [45,55]
        check((try? wrongEmbrace.checked(brief:embraceBrief)) == nil,"moving embrace rejected")
        wrongEmbrace = embraceBoard;wrongEmbrace.shots[1].moves[1] = "静候"
        check((try? wrongEmbrace.checked(brief:embraceBrief)) == nil,"unpaired embrace rejected")

        let endpoint = "https://example.invalid/board-fixture/v1"
        var reports: [Int] = []
        let service = DirectorService(provider:.anthropic,url:endpoint,key:"token-test-only",model:"glm-5.4",
            trace:ProductionTrace(),generation:.init(requiredMaxTokens:64000),protocolClass:FilmFixture.self,boardRepair:{ reports.append($0) })
        func ask() async throws -> DirectorBoard {
            try await service.ask(DirectorBoard.self,system:DirectorBoard.instructions,input:brief) {
                _ = try $0.checked(brief:brief)
            }
        }
        var wrongLens = crowded
        wrongLens.shots[0].lens = "DO_NOT_ECHO"
        FilmFixture.reset(boards:[wrongLens,crowded])
        let result = try await ask()
        let attempts = FilmFixture.calls
        check(attempts.count == 2 && attempts[1].contains("镜头 1 的机位 lens") && !attempts[1].contains("DO_NOT_ECHO"),
              "correction hint points to actual field, no raw output")
        check(result == expected && reports == [3],"one report, only after valid retry")
        var providerClock = expected
        providerClock.lockedShotFrames = Array(repeating:24,count:providerClock.shots.count)
        FilmFixture.reset(boards:[providerClock])
        let sanitized = try await ask()
        check(sanitized.lockedShotFrames == nil && sanitized == expected,"provider cannot author locked clock")
        var reversed = crowded
        reversed.shots[0].end = [75,25]
        FilmFixture.reset(boards:[reversed,reversed])
        do { _ = try await ask(); fatalError("actor crossing accepted") } catch let problem as DirectionFailure {
            check(problem.message.contains("只修正该镜头的 end") && FilmFixture.calls.count == 2 &&
                  reports == [3],"no silent actor swap, no third request")
        }

        // Same URLSession + Anthropic decoding + native film controller as the
        // app. Only provider bytes, Apple renderer and exporter are substituted.
        FilmFixture.reset(boards:[crowded])
        let vm = AppModel()
        vm.plannerKind = .cloud; vm.cloudProvider = .anthropic
        vm.cloudModel = "glm-5.4"; vm.cloudBaseURL = endpoint
        if ProcessInfo.processInfo.environment["ANIMUSE_VERIFY_BOARD_VIDEO"] == "1" {
            vm.outputFolder = ProjectStore.audioDirectory.appendingPathComponent("board-video")
        }
        await vm.runConversationFilm(.init(brief:brief),protocolClass:FilmFixture.self)
        let calls = FilmFixture.calls
        check(calls.count == 3 && calls[0].contains("[20,50,80]") && calls[1].contains("pieces") &&
              calls[2].contains("pieces"),"one board, two drawings, no chargeable spacing retry")
        check(vm.commits == 1 && vm.project.markers?.count == 6 && vm.project.audio != nil &&
              vm.previews.count >= 9 && vm.optionsUsed?.includeAudio == true,"editable film with previews and audio \(vm.notes)")
        if vm.outputFolder != nil {
            check(vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil,"reopened, encoded, verified \(vm.notes)")
        }
        let again = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(vm.project))
        try ProjectFile.validate(again)
        for (j,role) in expected.cast.enumerated() {
            guard let group = again.layers.first(where:{ $0.kind == .group && $0.name == role.name }) else {
                fatalError("no editable role group")
            }
            for (i,cut) in expected.cuts(6).enumerated() {
                let last = Double(cut.upperBound-1)/24
                check(abs(group.anim.x.value(at:last) - Double(expected.shots[i].end[j])*19.2) < 0.0001,
                      "generated actor endpoint \(j) shot \(i) after reopen")
            }
        }
        FilmFixture.reset()
    }
}
