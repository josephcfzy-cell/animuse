import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// All provider traffic stays in this injected URLProtocol. Throw on any
/// disclosure of the original document or reference media names.
final class FilmFixture: URLProtocol {
    private static let lock = NSLock()
    private static var recorded:[String] = []
    private static var boards:[String] = []
    static var calls: [String] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }
    static func reset(boards values:[DirectorBoard] = []) {
        lock.lock(); defer { lock.unlock() }
        recorded.removeAll()
        boards = values.map { String(decoding:try! JSONEncoder().encode($0),as:UTF8.self) }
    }
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let anthropic = request.url?.absoluteString == "https://example.invalid/board-fixture/v1/messages"
        let validKey = anthropic ? request.value(forHTTPHeaderField:"x-api-key") == "token-test-only"
            : request.value(forHTTPHeaderField:"Authorization") == "Bearer token-test-only"
        guard let url = request.url, let client, url.host == "example.invalid", request.httpMethod == "POST", validKey else {
            fatalError("unexpected network access")
        }
        let bytes: Data
        if let body = request.httpBody { bytes = body }
        else if let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating:0,count:4096), collected = Data()
            while true {
                let n = stream.read(&buffer,maxLength:buffer.count)
                guard n >= 0, collected.count+n <= 512*1024 else {
                    fatalError("fixture request stream invalid or oversized")
                }
                if n == 0 { break }
                collected.append(contentsOf:buffer.prefix(n))
            }
            bytes = collected
        } else { fatalError("fixture request has no HTTP body or stream") }
        let body = String(decoding:bytes,as:UTF8.self)
        precondition(!body.isEmpty,"fixture request body is empty")
        precondition(!body.contains("secret-project") && !body.contains("secret-actor"),
                     "fixture detected forbidden project or actor identifier")
        Self.lock.lock()
        Self.recorded.append(body)
        let boardRoute = anthropic || url.absoluteString == "https://example.invalid/board-fixture/v1/chat/completions"
        let scripted = boardRoute && !body.contains("pieces") && !Self.boards.isEmpty ? Self.boards.removeFirst() : nil
        Self.lock.unlock()
        let board = """
        {"title":"小河灯","setting":"月夜山谷","cast":[{"name":"小狐","design":"披风和铜铃"},{"name":"海獭","design":"棕色绒毛"}],"shots":[
          {"beat":"遇见","lens":"全景","moves":["前行","静候"],"end":[30,70],"weight":3},
          {"beat":"等候","lens":"主角","moves":["回望","蓄力"],"end":[33,70],"weight":2},
          {"beat":"结伴","lens":"拉远","moves":["前行","前行"],"end":[39,64],"weight":3}]}
        """
        let parts: [[String:Any]] = ["远腿","躯干","头","近腿"].enumerated().map { i, label in
            let y = [0,-100,-280,0][i]
            let x = [0,-57,-70,-40][i]
            let paths = (0..<4).map { t in
                "FD1133 M \(x+t) \(y) L \(x+110-t) \(y-70) L \(x) \(y-131) Z"
            }
            return ["part":label,"x":x,"y":y-60,"paths":paths]
        }
        var art: [String:Any] = ["pieces":parts]
        if body.contains("For handshakeBeat draw") || body.contains("For throwArc draw") {
            let arm:[String:Any] = ["part":"近臂","x":0,"y":-265,"limb":[0,-165,0,-65,0,-45],
                "paths":["FA5511 M -12 -274 L 12 -274 L 12 -42 L -12 -42 Z",
                         "FEAB91 M -11 -69 L 11 -69 L 11 -42 L -11 -42 Z"]]
            art["pieces"] = parts + [arm]
        }
        if body.contains("mouths") {
            let positions = url.path.contains("bad-mouth") ? [1,1,1,1] : [1,3,5,8]
            art["mouths"] = positions.map { radius in
                ["752637 M -30 -350 L -18 \(-350-radius) L -5 -350 L -18 \(-350+radius) Z"]
            }
        }
        let drawing = String(decoding:try! JSONSerialization.data(withJSONObject:art),as:UTF8.self)
        let content: String
        if url.path.contains("drawn-acting-trail") && body.contains("pieces") {
            content = String(decoding:try! DrawnTrailFixture.data(left:body.contains("facing left")),as:UTF8.self)
        } else if url.path.contains("drawn-acting-pupil") && body.contains("pieces") {
            content = String(decoding:try! DrawnPupilFixture.data(left:body.contains("facing left")),as:UTF8.self)
        } else if url.path.contains("drawn-acting") {
            content = DrawnVoiceFixture.reply(body)
        } else if url.path.contains("reverse-shot") {
            content = ReverseShotFixture.reply(body,wrongAxis:url.path.contains("wrong-axis"))
        } else {
            content = url.path.contains("bad-board") ? "{}" : (body.contains("pieces") ? drawing : (scripted ?? board))
        }
        let payload:[String:Any]
        if anthropic {
            precondition(body.contains("glm-5.4"))
            payload = ["content":[["type":"text","text":content]]]
        } else {
            payload = ["choices":[["message":["content":content]]]]
        }
        let data = try! JSONSerialization.data(withJSONObject:payload)
        let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",headerFields:["Content-Length":String(data.count)])!
        client.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client.urlProtocol(self,didLoad:data)
        client.urlProtocolDidFinishLoading(self)
    }
}

@main @MainActor
enum FilmAgentTests {
    static var checks = 0
    static func check(_ condition: @autoclosure () -> Bool,_ detail:String) {
        guard condition() else { fatalError("FAILED FilmAgent: " + detail) }
        checks += 1
    }

    static func authoredShotAlignmentChecks() throws {
        let a = FilmAgentStory.shotBeatAlignment(["【雨夜街道】小狐狸挥手"])
        check(a.count == 3 && a[0] == nil && a[1] == "【雨夜街道】小狐狸挥手" && a[2] == nil,
              "single authored beat owns the middle shot only")
        let b = FilmAgentStory.shotBeatAlignment(["【森林】小狐狸点头","【海边日落】小狐狸挥手"])
        check(b.count == 3 && b[0] != nil && b[1] != nil && b[2] == nil,"two beats only add closing coverage")
        let one = "剧情成片：【雨夜街道】小狐狸说：“走吧。”"
        let voice = try FilmAgentStory.VoicePlan.parse(one)
        let script = try FilmAgentStory.local(voice.story,actorIDs:[],hasBackdrop:false)
        let places = try FilmAgentStory.locations(voice.story,board:script.board)
        check(places == Array(repeating:"雨夜街道",count:3),"synthetic coverage inherits authored place")
        let scheduled = try voice.scheduled(for:script.board,seconds:8)
        check(scheduled.cues.first?.startFrame == script.board.cuts(8)[1].lowerBound,"dialogue aligns to real middle shot")
        let two = "剧情成片：【森林】小狐狸点头。【海边日落】小狐狸挥手。"
        let pair = try FilmAgentStory.local(two,actorIDs:[],hasBackdrop:false)
        let pairPlaces = try FilmAgentStory.locations(two,board:pair.board)
        check(pairPlaces == ["森林","海边日落","海边日落"],
              "closing coverage inherits last authored place")
        let invalid = "剧情成片：切回【雨夜街道】小狐狸挥手。"
        do {
            let bad = try FilmAgentStory.local(invalid,actorIDs:[],hasBackdrop:false)
            _ = try FilmSceneContinuity.plan(bad.board,brief:invalid,places:FilmAgentStory.locations(invalid,board:bad.board))
            check(false,"synthetic coverage cannot create a prior visit")
        } catch is DirectionFailure { check(true,"first authored recall rejected") }
    }

    static func directionalFilmChecks() async throws {
        let cases:[(String,String,Int,Bool)] = [
            ("left","做一段 8 秒动画，小狐狸向左走",-1,false),
            ("right","做一段 8 秒动画，小狐狸向右走",1,false),
            ("profile","剧情成片：8秒，固定机位小狐狸侧身从右往左走。",-1,false),
            ("wave","剧情成片：8秒，固定机位小狐狸向左走，挥手。",-1,true),
            ("conjunction","剧情成片：8秒，固定机位小狐狸向左走并挥手。",-1,true),
            ("simpleWave","做一段8秒动画，小狐狸向左走并挥手",-1,true),
            ("sequence","剧情成片：8秒，小狐狸向左走，然后挥手。",-1,false)
        ]
        let folder = ProcessInfo.processInfo.environment["ANIMUSE_FILM_DIRECTION_EXPORT"]
        let exportCase = ProcessInfo.processInfo.environment["ANIMUSE_FILM_DIRECTION_EXPORT_CASE"]
        var control:[String:[Double]] = [:]
        for (id,brief,sign,waves) in cases {
            let raw = "只用本机，"+brief
            let local = DirectorRequest.requestsLocalOnly(raw)
            check(local && DirectorRequest.routes(DirectorRequest.withoutLocalPrefix(raw)),"\(id) routes as a local film")
            FilmFixture.reset()
            let vm = AppModel()
            vm.plannerKind = .cloud
            if let folder, ["left","right","profile","wave"].contains(id), exportCase == nil || exportCase == id {
                vm.outputFolder = URL(fileURLWithPath:folder,isDirectory:true).appendingPathComponent(id,isDirectory:true)
            }
            await vm.runConversationFilm(.init(brief:DirectorRequest.withoutLocalPrefix(raw),localOnly:local),protocolClass:FilmFixture.self)
            check(vm.commits == 1 && FilmFixture.calls.isEmpty,"\(id) native offline film installed")
            if vm.outputFolder != nil {
                check(vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil,"\(id) real reopened film and verified MP4")
            }
            let saved = vm.project
            let p = try ProjectFile.decode(JSONEncoder().encode(saved))
            check(p == saved && p.duration == 8 && p.fps == 24 && p.audioArrangement?.isPublished(in:p) == true,"\(id) native project and soundtrack survive reopening")
            let body = p.layers.first{$0.name == "小狐狸"}!
            let head = p.layers.first{$0.name == "小狐狸 · 头"}!
            let leg = p.layers.first{$0.name == "小狐狸 · 近腿"}!
            let farLeg = p.layers.first{$0.name == "小狐狸 · 远腿"}!
            let arm = p.layers.first{$0.name == "小狐狸 · 近臂"}!
            var x:[Double] = []
            var both = 0, active = 0, waveOnHold = 0
            let last = 191
            for frame in 0...last {
                let t = Double(frame)/24
                let pose = Pose(project:p,time:t)
                let base = pose.layerTransform[body.id]!.apply(body.pivot).x
                x.append(base)
                let wave = abs(arm.anim.rotation.value(at:t)) > 45
                if frame > 0 && abs(base-x[frame-1]) > 0.25 {
                    active += 1
                    let h = pose.layerTransform[head.id]!
                    let nose = h.apply(Vec2(142,-359)).x, eye = h.apply(Vec2(57,-389)).x
                    check(Double(sign)*(base-x[frame-1]) > 0 && Double(sign)*(nose-eye) > 65,
                          "\(id) direction and rendered head transform at frame \(frame)")
                    let heelMotion = max(abs(leg.anim.rotation.value(at:t)),abs(farLeg.anim.rotation.value(at:t)))
                    let lift = min(leg.anim.y.value(at:t),farLeg.anim.y.value(at:t))
                    if heelMotion > 3 && lift < -1 && wave { both += 1 }
                } else if wave { waveOnHold += 1 }
            }
            check(active > 35 && Double(sign)*(x[last]-x[0]) > 250,"\(id) actual displacement")
            check(waves ? both > 10 : both == 0,"\(id) simultaneous gait, lift and gesture only if requested")
            if id == "sequence" { check(waveOnHold > 12,"explicit sequence still stops before waving") }
            control[id] = x
        }
        check(abs(control["left"]!.last!-268.8) < 0.001 &&
              abs(control["right"]!.last!-1209.6) < 0.001,"ordinary left and right hit signed endpoints; preserve existing right composition")

        let reversal = "剧情成片：8秒，固定机位小狐狸向左走。固定机位小狐狸向右走。固定机位小狐狸向左走。"
        let script = try FilmAgentStory.local(reversal,actorIDs:[],hasBackdrop:false)
        let p = try DirectorStage.compile(script.board,brief:reversal,seconds:8,sources:script.sources,original:Project())
        let track = p.layers.first{$0.name == "小狐狸"}!.anim.scaleX
        for cut in script.board.cuts(8).dropFirst() {
            let after = Double(cut.lowerBound)/24
            let before = after-1/24
            let middle = after-1/48
            check(abs(track.value(at:middle)) > 0.9 &&
                  track.value(at:middle) == track.value(at:before) &&
                  track.value(at:before)*track.value(at:after) < 0,"direction cut holds silhouette between frames")
        }
        print("Film direction · 7 offline stories, signed screen nose, simultaneous gait/wave, independent cuts and reopened audio")
    }

    static func stockGaitChecks() throws {
        var total = 0, worstDrift = 0.0, highestLift = 0.0
        for (direction,sign,seconds) in [("左",-1.0,8),("右",1.0,8),("左",-1.0,36)] {
            let brief = "剧情成片：\(seconds)秒，固定机位小狐狸向\(direction)走并挥手。固定机位小狐狸点头。固定机位小狐狸定格。"
            let script = try FilmAgentStory.local(brief,actorIDs:[],hasBackdrop:false)
            let p = try DirectorStage.compile(script.board,brief:brief,seconds:seconds,sources:script.sources,original:Project())
            let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
            check(p == reopened,"stock contact channels survive project reopen")
            let audit = try DirectorStage.auditStockGait(script.board,brief:brief,seconds:seconds,stockActors:[0],project:reopened)
            check(audit.actorFrames == script.board.cuts(seconds)[0].count && audit.plantedSamples >= audit.actorFrames &&
                  audit.maxMarkerError <= 0.005,"production stock gait audit uses actual frame clock and both foot markers")
            var tampered = reopened
            let foot = tampered.layers.firstIndex { $0.name == "小狐狸 · 近腿" }!
            tampered.layers[foot].anim.x.setKey(time:0,value:10,easing:.linear)
            do {
                _ = try DirectorStage.auditStockGait(script.board,brief:brief,seconds:seconds,stockActors:[0],project:tampered)
                check(false,"offset foot must not pass the production gait audit")
            } catch is DirectionFailure { check(true,"tampered foot rejected") }
            let lead = p.layers.first{$0.name == "小狐狸"}!
            let feet = ["近腿","远腿"].map{ label in p.layers.first{$0.name == "小狐狸 · "+label}! }
            let arm = p.layers.first{$0.name == "小狐狸 · 近臂"}!
            let farArm = p.layers.first{$0.name == "小狐狸 · 远臂"}!
            let cuts = script.board.cuts(seconds)
            let ground = 869.0, tolerance = 1e-6
            var previous:[Vec2] = [], planted = [0,0], lifted = [0,0], leadX = 0.0
            var composed = 0
            func points(_ pose:Pose) -> [Vec2] {
                feet.map { f in pose.layerTransform[f.id]!.apply(Vec2(f.bounds.center.x,f.bounds.maxY)) }
            }
            for frame in cuts[0] {
                let time = Double(frame)/24
                let pose = Pose(project:reopened,time:time)
                let current = points(pose)
                let x = pose.layerTransform[lead.id]!.apply(lead.pivot).x
                check(abs(current.map(\.y).max()!-ground) < tolerance,"one sole marker is always on the floor")
                check(pose.camera.zoom == 1 && pose.camera.center == Vec2(960,540),"fixed lens continuity")
                for i in feet.indices {
                    let lift = ground-current[i].y
                    highestLift = max(highestLift,lift)
                    if lift > 5 { lifted[i] += 1 }
                    if !previous.isEmpty, lift < tolerance, abs(previous[i].y-ground) < tolerance {
                        let drift = abs(current[i].x-previous[i].x)
                        worstDrift = max(worstDrift,drift)
                        check(drift < tolerance,"signed stock stance is world locked")
                        planted[i] += 1
                    }
                }
                let swing = farArm.anim.rotation.value(at:time)
                if current[1].y < ground-5 { check(swing > 0,"far arm opposes the advancing far leg") }
                if current[0].y < ground-5 { check(swing < 0,"far arm swings opposite the advancing near leg") }
                if !previous.isEmpty, sign*(x-leadX) > 0.25,
                   current.map(\.y).min()! < ground-5, abs(arm.anim.rotation.value(at:time)) > 45 { composed += 1 }
                leadX = x
                previous = current
            }
            check(planted.allSatisfy{$0 > 12} && lifted.allSatisfy{$0 > 10} &&
                  composed > 12,"both contacts alternate while torso moves and arm waves")
            if seconds == 36 { check(cuts[0].count > 96,"long-shot regression exceeds old sparse key cap") }
            let firstStill = Pose(project:p,time:Double(cuts[1].lowerBound)/24)
            let lastWalk = Pose(project:p,time:Double(cuts[0].upperBound-1)/24)
            check(zip(points(firstStill),points(lastWalk)).allSatisfy{ $0.distance(to:$1) < tolerance },
                  "walk to held gesture cuts preserve world sole positions")
            check(firstStill.layerTransform[lead.id] == lastWalk.layerTransform[lead.id],"walk to hold has no torso jump")
            total += planted.reduce(0,+)
        }
        print("Stock profile contact · \(total) planted pairs, max drift \(worstDrift) px, max swing \(highestLift) px · 3 fixed-camera walk/hold seams")
    }

    static func propContinuityChecks() async throws {
        let brief = "剧情成片：14秒，【海边日落】固定机位小狐狸拿着星星向右走。固定机位小狐狸拿着星星点头。【灯塔湾】固定机位小狐狸把星星抛给小兔。固定机位小兔拿着星星向左走。【海边日落】固定机位小兔把星星抛给小狐狸。固定机位小狐狸拿着星星点头。"
        let script = try FilmAgentStory.local(brief,actorIDs:[],hasBackdrop:false)
        let board = script.board
        let readback = try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(board))
        check(readback == board && board.shots.map(\.carry) == [0,0,nil,1,nil,0],"explicit possession survives board serialization")
        var invalid = board
        invalid.shots[3].carry = 0
        check((try? DirectorStage.compile(invalid,brief:brief,seconds:14,sources:script.sources,original:Project())) == nil,"reject acquiring a prop that is held by the other actor")
        invalid.shots[3].carry = 2
        check((try? invalid.checked(brief:brief)) == nil,"reject out-of-range carrier")
        let vm = AppModel()
        vm.plannerKind = .cloud
        FilmFixture.reset()
        if let out = ProcessInfo.processInfo.environment["ANIMUSE_FILM_CARRY_EXPORT"] {
            vm.outputFolder = URL(fileURLWithPath:out,isDirectory:true)
        }
        await vm.runConversationFilm(.init(brief:brief,localOnly:true),protocolClass:FilmFixture.self)
        check(vm.commits == 1 && FilmFixture.calls.isEmpty,"offline carry film completes without a cloud call: \(vm.notes)")
        if vm.outputFolder != nil {
            check(vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil,"carry film verified from editable pack and real MP4")
        }
        let p = try ProjectFile.decode(JSONEncoder().encode(vm.project))
        check(p == vm.project && p.duration == 14 && p.audioArrangement?.isPublished(in:p) == true,"reopened editable film and soundtrack")
        let visibleProps = p.layers.filter { $0.tags.contains("prop") }
        let stars = visibleProps.filter{$0.tags.contains("film-prop:star")}
        check(visibleProps.count == 1 && stars.count == 1,"one physical star in the entire editable timeline")
        let star = stars[0]
        check(star.tags.contains("film-transfer") && star.anim.x.keys.count == 336,"complete native prop timeline")
        let arm = ["小狐狸","小兔"].map { name in p.layers.first{$0.name == name+" · 近臂"}! }
        let cuts = board.cuts(14)
        let settings = ["海边日落","海边日落","灯塔湾","灯塔湾","海边日落","海边日落"]
        var measured = 0, arc = 0, heldPosition:[Int:Vec2] = [:]
        for (i,cut) in cuts.enumerated() {
            let span = cut.count-1
            let release = cut.lowerBound+Int((0.22*Double(span)).rounded())
            let catchFrame = cut.upperBound-1-(release-cut.lowerBound)
            let flying = i == 2 || i == 4
            let ends = i < 2 ? (0,0) : i == 2 ? (0,1) : i == 3 ? (1,1) : i == 4 ? (1,0) : (0,0)
            for f in cut {
                let t = Double(f)/24, pose = Pose(project:p,time:Double(f)/24)
                check(pose.isVisible(star) && star.anim.opacity.value(at:t) == 1,"star is not dropped at frame \(f)")
                let point = pose.layerTransform[star.id]!.apply(star.pivot)
                heldPosition[f] = point
                if flying && f > release && f < catchFrame {
                    arc += 1
                    continue
                }
                let holder = !flying || f <= release ? ends.0 : ends.1
                let part = arm[holder]
                let hand = pose.layerTransform[part.id]!.apply(Vec2(part.bounds.center.x,part.bounds.maxY+22))
                check(point.distance(to:hand) < 1e-6,"carried star remains at the actual hand on frame \(f)")
                measured += 1
            }
            let pose = Pose(project:p,time:Double(cut.lowerBound)/24)
            let sets = Set(p.layers.filter{pose.isVisible($0)}.flatMap(\.tags).filter{$0.hasPrefix("film-set:")})
            check(sets == ["film-set:"+settings[i]],"correct set at cut \(i)")
            if i > 0 {
                let f = cut.lowerBound, t = Double(f)/24
                check(heldPosition[f]!.distance(to:heldPosition[f-1]!) < 1e-6,"hand-to-hand world position is continuous across cut \(i)")
                check(star.anim.rotation.value(at:t) == star.anim.rotation.value(at:t-1/24),"star keeps orientation across cut \(i)")
            }
        }
        check(measured > 250 && arc > 40,"checked actual grips and both animated flights")
        print("Prop continuity · \(measured) held frames, \(arc) flight frames, five exact cut seams, two set changes · one native prop")
    }

    static func fullFramePresenceChecks() throws {
        var p = Project(name:"Frame presence")
        p.canvasWidth = 480; p.canvasHeight = 270; p.fps = 24; p.duration = 1
        p.camera.useTrackCenter = true
        p.camera.x.setKey(time:0,value:240)
        p.camera.y.setKey(time:0,value:135)
        p.camera.zoom.setKey(time:0,value:1)
        let bounds = Rect(minX:30,minY:30,maxX:110,maxY:90)
        var actor = DirectorStage.vector("Actor",[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(bounds))],0)
        for (frame,x) in [(0,0.0),(4,0.0),(5,600.0),(6,0.0),(23,0.0)] {
            actor.anim.x.setKey(time:p.frameClock.seconds(frame),value:x)
        }
        p.layers = [actor]
        do {
            try DirectorStage.validateShotPresence(cuts:[0..<24],members:[[actor]],required:[[0]],project:p)
            fatalError("accepted an interior out-of-frame actor")
        } catch {
            check(error.localizedDescription.contains("第 5 帧"),"every-frame presence catches excursion missed by three samples")
        }
        actor.anim.x.setKey(time:p.frameClock.seconds(5),value:0)
        p.layers = [actor]
        try DirectorStage.validateShotPresence(cuts:[0..<24],members:[[actor]],required:[[0]],project:p)
        check(true,"every-frame presence accepts a visible actor")
        // Native camera-only repair preserves independent shot keys and
        // catches a body clipped by a tight lens, not just total absence.
        var ensembleCamera = p
        ensembleCamera.duration = 2
        ensembleCamera.camera.x.keys.removeAll()
        ensembleCamera.camera.y.keys.removeAll()
        ensembleCamera.camera.zoom.keys.removeAll()
        for f in 0..<48 {
            let t = p.frameClock.seconds(f),ease:Easing = f==23 || f==47 ? .segmentStep : .linear
            ensembleCamera.camera.x.setKey(time:t,value:f<24 ? 240 : 250,easing:ease)
            ensembleCamera.camera.y.setKey(time:t,value:135,easing:ease)
            ensembleCamera.camera.zoom.setKey(time:t,value:2,easing:ease)
        }
        ensembleCamera.layers = [actor]
        let originalCamera = ensembleCamera
        let repairs = try DirectorStage.repairEnsembleCamera(cuts:[0..<24,24..<48],members:[[actor]],eligible:[0],in:&ensembleCamera)
        check(repairs.count==1 && repairs[0].shot==0,"auto ensemble repair changes only the eligible clipped shot")
        check(ensembleCamera.layers==originalCamera.layers && ensembleCamera.bones==originalCamera.bones &&
              ensembleCamera.camera.x.keys.map(\.id)==originalCamera.camera.x.keys.map(\.id),
              "repair preserves actor animation and camera key identities")
        for frame in 0..<48 {
            let t = p.frameClock.seconds(frame)
            let pose = Pose(project:ensembleCamera,time:t)
            if frame<24 {
                let box = EvaluatedFraming.bounds(actor.id,pose:pose)!
                check(box.minX>=pose.camera.center.x-240/pose.camera.zoom-1e-6 &&
                      box.maxX<=pose.camera.center.x+240/pose.camera.zoom+1e-6,
                      "repaired shot contains actual vector body")
            } else {
                check(ensembleCamera.camera.x.value(at:t)==originalCamera.camera.x.value(at:t) &&
                      ensembleCamera.camera.zoom.value(at:t)==originalCamera.camera.zoom.value(at:t),
                      "protected next shot unchanged")
            }
        }
        let impossibleLens = try DirectorStage.ensembleLens([
            .init(time:0,centre:Vec2(240,135),zoom:2,box:Rect(minX:-20,minY:10,maxX:80,maxY:60))
        ],width:480,height:270)
        check(impossibleLens==nil,"camera never expands outside the stage to hide impossible geometry")
        // Subject margin is distinct from the stage viewport. With a
        // 93.9% safe box, an already edge-fitting subject needs pullback.
        let edgeBox = Rect(minX:120,minY:80,maxX:360,maxY:190)
        let edgeFrame = DirectorStage.EnsembleFrame(time:0,centre:Vec2(240,135),zoom:2,box:edgeBox)
        let edgeLens = try DirectorStage.ensembleLens([edgeFrame],width:480,height:270,safeFraction:0.939)
        check(edgeLens != nil && (edgeLens?.expansion ?? 0)>1 &&
              DirectorStage.ensembleFits(edgeBox,centre:edgeFrame.centre+(edgeLens?.shift ?? .zero),
                zoom:2/(edgeLens?.expansion ?? 1),width:480,height:270,safeFraction:0.939),
              "contact safe margin causes bounded pullback")
        check(!DirectorStage.ensembleFits(edgeBox,centre:edgeFrame.centre,zoom:2,width:480,height:270,safeFraction:0.939),
              "ordinary edge fit does not certify contact safe margin")
        let noMargin = try DirectorStage.ensembleLens([edgeFrame],width:480,height:270,safeFraction:1)
        check(abs((noMargin?.expansion ?? 0)-1)<1e-7,"old no-margin behavior preserved")
        let badFraction = try DirectorStage.ensembleLens([edgeFrame],width:480,height:270,safeFraction:0)
        check(badFraction==nil,"invalid safe fraction rejected")
        // An actual bone tail beyond the painted rectangle must participate
        // in the independent contact box and cannot be hidden by its art.
        var contactScene = originalCamera
        var contactBone = Bone(name:"Contact palm",head:Vec2(240,135),length:100)
        contactBone.restAngle = 0
        contactScene.bones = [contactBone]
        let contactSpec = DirectorStage.ContactFrameSpec(layers:[actor.id],palms:[(actor.id,contactBone.id)])
        let contactBox = DirectorStage.contactFrameBox(contactSpec,pose:Pose(project:contactScene,time:0))
        check((contactBox?.maxX ?? 0)>=340,"contact geometry includes palm tail outside art")
        let beforeContact = contactScene
        let contactReports = try DirectorStage.repairEnsembleCamera(cuts:[0..<24,24..<48],members:[[actor]],
            eligible:[0],in:&contactScene,safeFraction:0.939,
            focusBox:{ pose,_ in DirectorStage.contactFrameBox(contactSpec,pose:pose) })
        check(contactReports.count==1 && contactScene.bones==beforeContact.bones &&
              contactScene.layers==beforeContact.layers,"contact crop repair changes only camera")
        let contactSamples = try DirectorStage.contactCameraSamples(contactSpec,cut:0..<24,in:contactScene)
        check((contactSamples ?? 0)>24,"contact margin re-read at subframe samples")
        check(contactScene.camera.zoom.value(at:1)==beforeContact.camera.zoom.value(at:1),
              "contact reframe preserves next shot")
        // The contact-shadow envelope uses actual foot height, not a
        // fixed phase or the actor root's jump curve.
        let planted = DirectorStage.footShadowSample(ankle:Vec2(20,120),toe:Vec2(44,135),floor:135,opacity:1)!
        let lifted = DirectorStage.footShadowSample(ankle:Vec2(20,75),toe:Vec2(44,90),floor:135,opacity:1)!
        let airborne = DirectorStage.footShadowSample(ankle:Vec2(20,30),toe:Vec2(44,45),floor:135,opacity:1)!
        check(planted.centre==Vec2(32,137) && abs(planted.opacity-0.46)<1e-9,
              "ground shadow is centred under the actual sole")
        check(lifted.centre==planted.centre && abs(lifted.opacity-0.23)<1e-9 &&
              lifted.scaleX>planted.scaleX && lifted.scaleY>planted.scaleY && airborne.opacity==0,
              "lifted shadow softens, widens and disappears without rising with the foot")
        check(DirectorStage.footShadowSample(ankle:Vec2(.nan,0),toe:.zero,floor:0,opacity:1)==nil,
              "invalid shadow geometry cannot be baked")

        // Use native bones and two ordinary vector leg layers, without a
        // cloud drawing or a dependent director handshake fixture.
        var shadowScene = Project(name:"Foot shadow native proof")
        shadowScene.canvasWidth = 480;shadowScene.canvasHeight = 270
        shadowScene.duration = 2;shadowScene.fps = 24
        let ambientShape = VectorShape(fillHex:"#111111",commands:Shapes.ellipse(center:.zero,rx:60,ry:10))
        var ambient = DirectorStage.vector("Ambient",[ambientShape],-300)
        ambient.anim.y.setKey(time:0,value:200,easing:.linear)
        let shadowRoot = Layer(name:"Shadow actor",kind:.group,order:30,tags:["director:drawn-rig"])
        shadowScene.layers = [ambient,shadowRoot]
        var shadowRig = DirectorStage.Rig(base:1,joints:[:],scale:1,shadow:0)
        for (i,label) in ["近腿","远腿"].enumerated() {
            let x = 150.0+Double(i)*60
            let upper = Bone(name:label+" upper",head:Vec2(x,140),length:30,restAngle:90)
            let lower = Bone(name:label+" lower",parentID:upper.id,head:Vec2(30,0),length:30)
            var foot = Bone(name:label+" foot",parentID:lower.id,head:Vec2(30,0),length:24,restAngle:-90,tags:["director:foot"])
            // Move just this native foot during the first shot. The root
            // and old broad shadow are intentionally stationary.
            if i==0 {
                foot.anim.y.setKey(time:0,value:0,easing:.linear)
                foot.anim.y.setKey(time:0.5,value:-45,easing:.linear)
                foot.anim.y.setKey(time:23.0/24,value:0,easing:.segmentStep)
            }
            let base = shadowScene.bones.count
            shadowScene.bones += [upper,lower,foot]
            var leg = DirectorStage.vector(label,[VectorShape(fillHex:"#333333",
                commands:Shapes.rect(Rect(minX:x-10,minY:140,maxX:x+24,maxY:200)))],31+i)
            leg.parentID = shadowRoot.id;leg.boundBoneIDs = [upper.id,lower.id,foot.id];leg.bindingMode = .smooth
            shadowRig.joints[label] = shadowScene.layers.count
            shadowRig.drawnLimbs[label] = [base,base+1,base+2]
            shadowScene.layers[1].childIDs.append(leg.id);shadowScene.layers.append(leg)
        }
        let unlit = shadowScene
        let shadowSamples = try DirectorStage.installDrawnFootShadows(shadowRig,cuts:[0..<24,24..<48],in:&shadowScene)
        check((shadowSamples ?? 0)>48 && shadowScene.layers.count==unlit.layers.count+2,
              "two editable contact shadows baked at subframe times")
        check(Array(shadowScene.layers.prefix(unlit.layers.count))==unlit.layers &&
              shadowScene.bones==unlit.bones && shadowScene.camera==unlit.camera,
              "lighting pass preserves all preexisting picture tracks")
        let contactLayers = shadowScene.layers.suffix(2)
        if let near = contactLayers.first,let far = contactLayers.last {
            let start = Pose(project:shadowScene,time:0),swing = Pose(project:shadowScene,time:0.5)
            check(start.effectiveOpacity(near)>swing.effectiveOpacity(near) &&
                  abs(start.effectiveOpacity(far)-swing.effectiveOpacity(far))<1e-7,
                  "only the lifted native foot loses contact shadow")
            check(near.anim.opacity.keys.contains { $0.time==23.0/24 && $0.easing == .segmentStep },
                  "shadow keys hold at the camera cut")
        }
        let shadowRoundTrip = try ProjectFile.decode(JSONEncoder().encode(shadowScene))
        check(shadowRoundTrip==shadowScene,"editable shadow gradients and tracks reopen")
        let once = shadowScene
        let duplicateShadow = try DirectorStage.installDrawnFootShadows(shadowRig,cuts:[0..<24,24..<48],in:&shadowScene)
        check(duplicateShadow==nil && shadowScene==once,"repeat lighting does not duplicate foot shadows")
        var missingFoot = shadowRig;missingFoot.drawnLimbs["远腿"] = nil
        var fallback = unlit
        let unsupported = try DirectorStage.installDrawnFootShadows(missingFoot,cuts:[0..<24,24..<48],in:&fallback)
        check(unsupported==nil && fallback==unlit,"missing foot leaves existing ambient shadow untouched")
        // Layer coordinates remain unchanged; only evaluated skeletal art moves.
        var skinned = p
        var bone = Bone(name:"PresenceBone",head:bounds.center,length:40)
        for (frame,x) in [(0,0.0),(4,0.0),(5,600.0),(6,0.0),(23,0.0)] {
            bone.anim.x.setKey(time:p.frameClock.seconds(frame),value:x)
        }
        var bound = actor
        bound.bindingMode = .rigid; bound.boundBoneIDs = [bone.id]
        skinned.bones = [bone]; skinned.layers = [bound]
        let before = EvaluatedFraming.bounds(bound.id,pose:Pose(project:skinned,time:p.frameClock.seconds(4)))
        let after = EvaluatedFraming.bounds(bound.id,pose:Pose(project:skinned,time:p.frameClock.seconds(5)))
        check(before != nil && after != nil && (after?.minX ?? 0) > (before?.minX ?? 0)+500,
              "evaluated geometry tracks bone-only displacement")
        do {
            try DirectorStage.validateShotPresence(cuts:[0..<24],members:[[bound]],required:[[0]],project:skinned)
            fatalError("accepted an out-of-frame skinned actor")
        } catch {
            check(error.localizedDescription.contains("第 5 帧"),"director sees evaluated skeletal excursion")
        }
        // Rest mouth is inside a close-up, but the evaluated open cel is not.
        var dialogue = p
        let mouthBounds = Rect(minX:300,minY:100,maxX:330,maxY:120)
        var closed = DirectorStage.vector("Closed",[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(mouthBounds))],1)
        var open = DirectorStage.vector("Open",[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(mouthBounds))],2)
        var mouth = Layer(name:"Mouth",kind:.switchLayer,childIDs:[closed.id,open.id])
        closed.parentID = mouth.id; open.parentID = mouth.id
        mouth.anim.switchIndex.setKey(time:0,value:1)
        var mouthBone = Bone(name:"MouthBone",head:mouthBounds.center,length:20)
        mouthBone.anim.x.setKey(time:0,value:80)
        open.bindingMode = .rigid; open.boundBoneIDs = [mouthBone.id]
        dialogue.layers = [mouth,closed,open]; dialogue.bones = [mouthBone]
        dialogue.camera.zoom.setKey(time:0,value:2)
        let speech = FilmAgentStory.Phonation(target:mouth.id,frame:0,levels:[1])
        // An independent shot with linear zoom keys should retain its
        // composition and key identities when a modest pullback suffices.
        var localRepair = dialogue
        localRepair.camera.zoom.keys.removeAll()
        localRepair.camera.zoom.setKey(time:0,value:2,easing:.linear)
        localRepair.camera.zoom.setKey(time:p.frameClock.seconds(23),value:2.1,easing:.segmentStep)
        let originalLens = localRepair.camera
        let originalKeys = originalLens.zoom.keys
        let localShots = try FilmAgentStory.frameSpeech([speech],cuts:[0,24],in:&localRepair)
        let corrected = localRepair.camera.zoom.value(at:0)
        check(localShots == [0] && corrected > 1.3 && corrected < 1.5,
              "dialogue prefers a partial pullback instead of a full-stage reset")
        check(localRepair.camera.x == originalLens.x && localRepair.camera.y == originalLens.y &&
              localRepair.camera.zoom.keys.map(\.id) == originalKeys.map(\.id) &&
              localRepair.camera.zoom.keys.map(\.time) == originalKeys.map(\.time) &&
              localRepair.camera.zoom.keys.map(\.easing) == originalKeys.map(\.easing),
              "partial pullback preserves centre tracks and zoom key metadata")
        check(abs(localRepair.camera.zoom.value(at:p.frameClock.seconds(23))/corrected-1.05)<1e-8,
              "partial pullback preserves relative lens movement")
        // When the centre track has independent shot keys, a constant
        // translation can retain both the original magnification and pan.
        var panRepair = dialogue
        panRepair.camera.x.keys.removeAll()
        panRepair.camera.x.setKey(time:0,value:240,easing:.linear)
        panRepair.camera.x.setKey(time:p.frameClock.seconds(23),value:250,easing:.segmentStep)
        let panLens = panRepair.camera
        let beforePan = Pose(project:panRepair,time:0)
        guard let beforeMouth = EvaluatedFraming.bounds(open.id,pose:beforePan) else {
            fatalError("fixture must expose evaluated open-mouth bounds")
        }
        let halfWidth = Double(panRepair.canvasWidth)/2
        let expectedShift = beforeMouth.maxX - (beforePan.camera.center.x + halfWidth/beforePan.camera.zoom)
        // The evaluated framing envelope is conservative (including its
        // padding); the raw path's right edge would underestimate the shift.
        check(expectedShift > 50 && expectedShift < 52,"fixture includes the conservative mouth envelope")
        let panShots = try FilmAgentStory.frameSpeech([speech],cuts:[0,24],in:&panRepair)
        let shift = panRepair.camera.x.value(at:0)-240
        check(panShots == [0] && shift >= expectedShift && shift-expectedShift < 0.00001 &&
              panRepair.camera.zoom == panLens.zoom && panRepair.camera.y == panLens.y,
              "dialogue prefers minimal constant centre offset with original magnification: shots=\(panShots), shift=\(shift), required=\(expectedShift)")
        let afterPan = Pose(project:panRepair,time:0)
        guard let afterMouth = EvaluatedFraming.bounds(open.id,pose:afterPan) else {
            fatalError("repaired mouth geometry must still resolve")
        }
        let halfHeight = Double(panRepair.canvasHeight)/2
        let view = Rect(minX:afterPan.camera.center.x-halfWidth/afterPan.camera.zoom,
                        minY:afterPan.camera.center.y-halfHeight/afterPan.camera.zoom,
                        maxX:afterPan.camera.center.x+halfWidth/afterPan.camera.zoom,
                        maxY:afterPan.camera.center.y+halfHeight/afterPan.camera.zoom)
        check(afterMouth == beforeMouth && view.contains(Vec2(afterMouth.minX,afterMouth.minY)) &&
              view.contains(Vec2(afterMouth.maxX,afterMouth.maxY)),
              "camera repair contains the entire evaluated mouth without changing art")
        check(panRepair.camera.x.keys.map(\.id) == panLens.x.keys.map(\.id) &&
              abs(panRepair.camera.x.value(at:p.frameClock.seconds(23))-250-shift)<1e-7,
              "dialogue centre offset retains pan trajectory and key identities")
        // A silent performer on the opposite edge was visible before repair.
        // Protect that performer even though their mouth is not in takes.
        var ensemble = dialogue
        ensemble.camera = panLens
        ensemble.camera.zoom.keys.removeAll()
        ensemble.camera.zoom.setKey(time:0,value:2,easing:.linear)
        ensemble.camera.zoom.setKey(time:p.frameClock.seconds(23),value:2,easing:.segmentStep)
        let silentBounds = Rect(minX:125,minY:100,maxX:150,maxY:140)
        var silent = DirectorStage.vector("Silent body",[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(silentBounds))],4)
        let silentRoot = Layer(name:"Silent",kind:.group,order:3,childIDs:[silent.id])
        silent.parentID = silentRoot.id
        ensemble.layers += [silentRoot,silent]
        let ensembleLens = ensemble.camera
        let ensembleShots = try FilmAgentStory.frameSpeech([speech],cuts:[0,24],protectedRoots:[silentRoot.id],in:&ensemble)
        check(ensembleShots == [0] && ensemble.camera.x == ensembleLens.x &&
              ensemble.camera.zoom.value(at:0) > 1 && ensemble.camera.zoom.value(at:0) < 2,
              "silent cast presence rejects a pan that crops the other actor")
        check(ensemble.layers.contains(silent) && ensemble.layers.contains(silentRoot),
              "cast-aware repair does not edit the silent actor")
        // The next speaking frame is initially inside on the opposite edge.
        // Moving the camera to fix the first frame must not crop that frame.
        var competing = dialogue
        competing.camera = panLens
        competing.camera.zoom.keys.removeAll()
        competing.camera.zoom.setKey(time:0,value:2,easing:.linear)
        competing.camera.zoom.setKey(time:p.frameClock.seconds(23),value:2,easing:.segmentStep)
        competing.bones[0].anim.x.setKey(time:p.frameClock.seconds(1),value:-170)
        let both = FilmAgentStory.Phonation(target:mouth.id,frame:0,levels:[1,1])
        let competingLens = competing.camera
        let competingShots = try FilmAgentStory.frameSpeech([both],cuts:[0,24],in:&competing)
        check(competingShots == [0] && competing.camera.x == competingLens.x &&
              competing.camera.zoom.value(at:0) > 1 && competing.camera.zoom.value(at:0) < 2,
              "opposed speaking frames reject pan and fall back to pullback")
        // A narrow continuous expansion interval lies between former grid
        // candidates. Check lower and upper bounds and incompatible axes.
        typealias B = FilmAgentStory.AffineLensBound
        let narrow = try FilmAgentStory.lensExpansionRange(
            lower:[B(intercept:1.411,slope:-1),B(intercept:-1.412,slope:1)],
            upper:[B(intercept:0,slope:0)],maximum:2)
        check(narrow != nil && abs((narrow?.lowerBound ?? 0)-1.411)<1e-10 &&
              abs((narrow?.upperBound ?? 0)-1.412)<1e-10,
              "continuous framing finds narrow reciprocal zoom interval")
        let impossible = try FilmAgentStory.lensExpansionRange(
            lower:[B(intercept:2,slope:-1),B(intercept:-1.5,slope:1)],
            upper:[B(intercept:0,slope:0)],maximum:3)
        check(impossible == nil,"continuous framing rejects incompatible constraints")
        let parallel = try FilmAgentStory.lensExpansionRange(
            lower:[B(intercept:1,slope:2)],upper:[B(intercept:0,slope:2)],maximum:2)
        check(parallel == nil,"continuous framing rejects parallel infeasible constraints")
        // A right-biased original camera cannot pull back in place without
        // exposing the stage edge, and opposite mouths cannot fit by pan
        // alone. Joint translation and scaling should avoid a wide reset.
        var joint = dialogue
        joint.camera.x.keys.removeAll()
        joint.camera.x.setKey(time:0,value:320,easing:.linear)
        joint.camera.x.setKey(time:p.frameClock.seconds(23),value:330,easing:.segmentStep)
        joint.camera.zoom.keys.removeAll()
        joint.camera.zoom.setKey(time:0,value:2,easing:.linear)
        joint.camera.zoom.setKey(time:p.frameClock.seconds(23),value:2,easing:.segmentStep)
        joint.bones[0].anim.x.setKey(time:0,value:-200)
        joint.bones[0].anim.x.setKey(time:p.frameClock.seconds(1),value:80)
        let jointOriginal = joint.camera
        let jointShots = try FilmAgentStory.frameSpeech([both],cuts:[0,24],in:&joint)
        let jointZoom = joint.camera.zoom.value(at:0)
        let jointShift = joint.camera.x.value(at:0)-320
        check(jointShots == [0] && jointZoom > 1.2 && jointZoom < 1.6 && jointShift < -40,
              "combined dialogue pan and pullback avoids full-stage reset")
        check(joint.camera.x.keys.map(\.id) == jointOriginal.x.keys.map(\.id) &&
              joint.camera.zoom.keys.map(\.id) == jointOriginal.zoom.keys.map(\.id) &&
              abs(joint.camera.x.value(at:p.frameClock.seconds(23))-330-jointShift)<1e-7,
              "combined repair retains original camera key identities and pan movement")
        let widened = try FilmAgentStory.frameSpeech([speech],cuts:[0,24],in:&dialogue)
        check(widened == [0] && dialogue.camera.zoom.value(at:0) == 1,
              "speech reframing uses skinned open-mouth geometry")
        check(dialogue.layers == [mouth,closed,open] && dialogue.bones == [mouthBone],
              "speech geometry repair preserves authored rig and mouth cels")
        let original = p
        let invalid = FilmAgentStory.Phonation(target:actor.id,frame:0,levels:[-1])
        do {
            _ = try FilmAgentStory.frameSpeech([invalid],cuts:[0,24],in:&p)
            fatalError("accepted negative mouth exposure")
        } catch { check(p == original,"invalid exposure leaves project unchanged") }
        let take = FilmAgentStory.Phonation(target:actor.id,frame:0,levels:[1])
        do {
            _ = try FilmAgentStory.frameSpeech([take],cuts:[0,20,10,24],in:&p)
            fatalError("accepted descending shot cut")
        } catch { check(p == original,"invalid cut order leaves project unchanged") }
    }

    static func speechCameraAuditChecks() throws {
        var original = Project(name:"Speech camera audit")
        original.canvasWidth = 480; original.canvasHeight = 270
        original.fps = 24; original.duration = 2
        original.camera.useTrackCenter = true
        let clock = original.frameClock
        for frame in [0,23,24,47] {
            original.camera.x.setKey(time:clock.seconds(frame),value:240,easing:.linear)
            original.camera.y.setKey(time:clock.seconds(frame),value:135,easing:.segmentStep)
            original.camera.zoom.setKey(time:clock.seconds(frame),value:2,easing:.segmentStep)
        }
        func rejected(_ before:Project,_ after:Project,_ label:String) throws {
            do {
                try FilmAgentStory.validateSpeechCameraRepair(original:before,candidate:after,cuts:[0,24,48],repaired:[1])
                fatalError(label)
            } catch { check(true,label) }
        }
        var changed = original
        for i in 2...3 { changed.camera.x.keys[i].value = 250 }
        check(original.camera.x.value(at:clock.seconds(23)) == changed.camera.x.value(at:clock.seconds(23)),
              "integer sample alone cannot see outgoing cut interpolation change")
        try rejected(original,changed,"camera audit rejects outgoing subframe change")
        original.camera.x.keys[1].easing = .segmentStep
        changed.camera.x.keys[1].easing = .segmentStep
        try FilmAgentStory.validateSpeechCameraRepair(original:original,candidate:changed,cuts:[0,24,48],repaired:[1])
        check(true,"camera audit accepts isolated hard-cut repair")
        var invalid = changed
        invalid.camera.x.keys[2].value = 470
        try rejected(original,invalid,"camera audit rejects off-stage repaired viewport")
        invalid = changed
        invalid.camera.x.keys[0].id = UUID()
        try rejected(original,invalid,"camera audit rejects protected key identity change")
        invalid = changed
        invalid.name = "Unrelated mutation"
        try rejected(original,invalid,"camera audit rejects non-camera mutation")
        invalid = changed
        invalid.camera.zoom.keys[2].value = 2.1
        try rejected(original,invalid,"camera audit rejects unrequested zoom-in")
    }

    static func main() async throws {
        try await locationPreflightChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_LOCATION_PREFLIGHT_ONLY"] == "1" {
            print("PASS location preflight: \(checks) checks")
            return
        }
        try fullFramePresenceChecks()
        try speechCameraAuditChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_J_CUT_ONLY"] == "1" {
            try await dialogueOverlapChecks()
            print("PASS J cuts: \(checks) checks")
            return
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_DIALOGUE_MIX_ONLY"] == "1" {
            try await dialogueMixChecks()
            print("PASS Dialogue first: \(checks) checks")
            return
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_FOOTSTEP_FOLEY_ONLY"] == "1" {
            try await footstepFoleyChecks()
            print("PASS Footstep foley: \(checks) checks")
            return
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_PROP_FOLEY_ONLY"] == "1" {
            try await propFoleyChecks()
            print("PASS Prop foley: \(checks) checks")
            return
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_AMBIENCE_BRIDGE_ONLY"] == "1" {
            try await ambienceBridgeChecks()
            print("PASS Ambience bridge: \(checks) checks")
            return
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_REFERENCE_FOOTSTEP_ONLY"] == "1" {
            try await referenceFootstepChecks()
            print("PASS Reference footsteps: \(checks) checks")
            return
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_REFERENCE_WALK_ONLY"] == "1" {
            try await referenceWalkChecks()
            print("PASS Reference walking: \(checks) checks")
            return
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_DUET_WALK_ONLY"] == "1" {
            try await duetWalkChecks()
            print("PASS Duet walking: \(checks) checks")
            return
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_WALK_MATCH_ONLY"] == "1" {
            try await walkMatchChecks()
            print("PASS Walk match: \(checks) checks")
            return
        }
        try await dialogueTailChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_L_CUT_ONLY"] == "1" {
            print("PASS L cuts: \(checks) checks")
            return
        }
        try await dialogueOverlapChecks()
        try await dialogueMixChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_ACTION_MATCH_ONLY"] == "1" {
            try await actionMatchChecks()
            print("PASS Action match: \(checks) checks")
            return
        }
        try await actionMatchChecks()
        try await walkMatchChecks()
        try await duetWalkChecks()
        try await referenceWalkChecks()
        try await propFoleyChecks()
        try await footstepFoleyChecks()
        try await referenceFootstepChecks()
        try await ambienceBridgeChecks()
        try await sceneContinuityChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_SCENE_RECALL_ONLY"] == "1" {
            print("PASS Scene recall: \(checks) checks")
            return
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_AUDIO_READBACK_ONLY"] == "1" {
            try await audioDeliveryChecks()
            print("PASS Audio readback: \(checks) assertions")
            return
        }
        try await mandarinTimingChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_MANDARIN_TIMING_ONLY"] == "1" {
            print("PASS Mandarin timing: \(checks) assertions")
            return
        }
        try await dialogueCoverageChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_DIALOGUE_COVERAGE_ONLY"] == "1" {
            print("PASS Dialogue coverage: \(checks) assertions")
            return
        }
        try await drawnVoiceChecks()
        try await drawnTrailChecks()
        try await drawnPupilChecks()
        try await dialoguePerformanceChecks()
        try await propContinuityChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_FILM_CARRY_ONLY"] == "1" {
            print("PASS Film carry: \(checks) assertions")
            return
        }
        try authoredShotAlignmentChecks()
        try stockGaitChecks()
        try await directionalFilmChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_FILM_DIRECTION_ONLY"] == "1" {
            print("PASS Film direction: \(checks) assertions")
            return
        }
        await directorWireChecks()
        try await fullPictureChecks()
        try await audioDeliveryChecks()
        do {
            var audit = try FilmDeliveryAudit(duration:1)
            // B-frame decode ordering is not presentation ordering.
            for i in (0..<24).reversed() { try audit.record(Double(i)/24) }
            try audit.finish()
            let samples = try audit.samples(starts:[0,1,12,24])
            check(samples == [0,1,6,11,12,17,23],"unique shot boundary samples")
            do { try audit.record(0); fatalError("accepted duplicate") }
            catch FilmDeliveryAudit.Problem.duplicate(0) { check(true,"duplicate presentation sample") }
            var missing = try FilmDeliveryAudit(duration:1)
            for i in 0..<24 where i != 8 { try missing.record(Double(i)/24) }
            do { try missing.finish(); fatalError("accepted missing frame") }
            catch FilmDeliveryAudit.Problem.missing(8) { check(true,"missing presentation sample") }
            for stamp in [-1.0,0.020,1.0,Double.nan,Double.infinity] {
                var invalid = try FilmDeliveryAudit(duration:1)
                do { try invalid.record(stamp); fatalError("accepted invalid PTS") }
                catch FilmDeliveryAudit.Problem.timestamp { check(true,"invalid presentation sample") }
            }
            for cuts in [[0,12,12,24],[1,24],[0,23],[]] {
                do { _ = try audit.samples(starts:cuts); fatalError("accepted invalid cut range") }
                catch FilmDeliveryAudit.Problem.shots { check(true,"invalid editorial clock") }
            }
        }
        do {
            let audit = try FilmDeliveryAudit(duration:2)
            let starts = [0,12,24,36,48]
            let frames = try audit.samples(starts:starts)
            func solid(_ r:UInt8,_ g:UInt8,_ b:UInt8) -> [UInt8] {
                Array(repeating:[r,g,b,255],count:FilmShotPictureAudit.byteCount/4).flatMap { $0 }
            }
            var detailed = solid(60,80,100)
            for i in stride(from:0,to:detailed.count/2,by:4) { detailed[i] = 190 }
            var moving = detailed
            for i in stride(from:0,to:moving.count/2,by:4) { moving[i] = 10 }
            var pictures = [Int:[UInt8]]()
            for frame in frames {
                pictures[frame] = frame < 12 ? solid(0,0,0) : frame < 24 ? solid(100,80,60) :
                    frame < 36 ? detailed : frame == 36 ? detailed : moving
            }
            let findings = try FilmShotPictureAudit.review(audit:audit,starts:starts,pictures:pictures)
            check(findings.map(\.kind) == [.black,.flat,.still] && findings.map(\.shot) == [1,2,3],
                  "actual sampled pixel signals distinguish solid, detailed hold and motion")
            check(FilmShotPictureAudit.solid(solid(255,255,255)) == .white &&
                  FilmShotPictureAudit.solid([UInt8](repeating:0,count:FilmShotPictureAudit.byteCount)) == .clear,
                  "white and alpha signals")
            let longAudit = try FilmDeliveryAudit(duration:2)
            let longFrames = try longAudit.samples(starts:[0,48])
            check(longFrames == [0,11,23,35,47],"long shot quartile coverage")
            var longPictures = Dictionary(uniqueKeysWithValues:longFrames.map { ($0,detailed) })
            longPictures[11] = solid(0,0,0); longPictures[35] = solid(255,255,255)
            let outliers = try FilmShotPictureAudit.review(audit:longAudit,starts:[0,48],pictures:longPictures)
            check(outliers.map(\.first) == [11,35] && outliers.map(\.last) == [11,35] &&
                  outliers.map(\.kind) == [.black,.white],"interior solid sample outliers, no claim about unsampled frames")
            longPictures[11] = moving; longPictures[35] = detailed
            let excursion = try FilmShotPictureAudit.review(audit:longAudit,starts:[0,48],pictures:longPictures)
            check(excursion.isEmpty,"quartile motion avoids false static-shot finding")
            longPictures[11] = detailed
            let held = try FilmShotPictureAudit.review(audit:longAudit,starts:[0,48],pictures:longPictures)
            check(held.count == 1 && held[0].kind == .still,"five matching detailed samples indicate a hold")
            pictures[0] = nil
            do {
                _ = try FilmShotPictureAudit.review(audit:audit,starts:starts,pictures:pictures)
                fatalError("missing decoded image")
            } catch FilmDeliveryAudit.Problem.shots { check(true,"no skipped image samples") }
        }
        let story = "剧情成片：8秒，小狐狸跑到海边。小兔挥手。小狐狸说：“当前工程的灯，别熄灭。”。小兔说：“不要导出？这句只是台词。”。小狐狸鞠躬。"
        let visual = try FilmAgentStory.VoicePlan.parse(story)
        check(DirectorRequest.routes(story) && DirectorRequest.routes("Agent：" + story) &&
              !DirectorRequest.requestsPreviewOnly(story) && !visual.story.contains("工程的灯"),"paragraph isolates dialogue")
        let board = try FilmAgentStory.local(visual.story,actorIDs:[],hasBackdrop:false).board
        check(board.shots.count == 5 && board.shots[1].moves == ["静候","挥手"] &&
              board.shots[4].moves == ["鞠躬","静候"],"shot actions are assigned by subject")
        let groupStory = "剧情成片：小狐狸挥手。小兔点头。小猫走来。小狐狸和小兔鞠躬。小兔与小猫惊喜。小狐狸看向小兔。"
        let groupBoard = try FilmAgentStory.local(groupStory,actorIDs:[],hasBackdrop:false).board
        check(groupBoard.cast.map(\.name) == ["小狐狸","小兔","小猫"],"coordinated cast remains ordered")
        check(groupBoard.shots[3].moves == ["鞠躬","鞠躬","静候"],"explicit pair does not move third actor")
        check(groupBoard.shots[4].moves == ["静候","表情","表情"],"expressions follow named coordinated subjects")
        check(groupBoard.shots[5].moves == ["表情","静候","静候"],"gaze target is not a performer")
        let formationStory = "剧情成片：小狐狸向右走。小兔向左走。小狐狸和小兔向右走。小狐狸和小兔朝左散步。"
        let formation = try FilmAgentStory.local(formationStory,actorIDs:[],hasBackdrop:false).board
        let start = formation.shots[1].end, together = formation.shots[2].end, backAgain = formation.shots[3].end
        check(together[0] > start[0] && together[0]-start[0] == together[1]-start[1] &&
              backAgain[0] < together[0] && backAgain[0]-together[0] == backAgain[1]-together[1],
              "directed formation maintains spacing in both directions")
        check(formation.shots[2].lens == "双人","shared action stays in shared shot")
        let trioStory = "剧情成片：小狐狸挥手。小兔点头。小猫朝左走。小狐狸和小兔朝右走。小猫鞠躬。"
        let trio = try FilmAgentStory.local(trioStory,actorIDs:[],hasBackdrop:false).board
        let priorFormation = trio.shots[2].end, shifted = trio.shots[3].end
        check(shifted[2] == priorFormation[2] && shifted[0]-priorFormation[0] == shifted[1]-priorFormation[1] &&
              shifted[2]-shifted[1] >= 25 && trio.shots[3].lens == "全景",
              "formation respects stationary actor and ensemble framing")
        do {
            let gazeStory = "剧情成片：小狐狸挥手。小兔点头。小猫鞠躬。小兔看向小猫。小兔看向小狐狸。小狐狸和小兔看向小猫。小猫向左看。"
            let gazeScript = try FilmAgentStory.local(gazeStory,actorIDs:[],hasBackdrop:false)
            var gazeFilm = try DirectorStage.compile(gazeScript.board,brief:gazeStory,seconds:14,sources:gazeScript.sources,original:Project())
            try FilmAgentStory.performFaces(gazeScript.board,seconds:14,in:&gazeFilm)
            let gazeCuts = gazeScript.board.cuts(14)
            func x(_ name:String,_ shot:Int) -> Double {
                let cut = gazeCuts[shot], time = Double(cut.lowerBound+cut.count/2)/24
                return gazeFilm.layers.first{$0.name == name+" · 眼神"}!.anim.x.value(at:time)
            }
            check(x("小兔",3) > 5 && x("小兔",4) < -5,"middle actor tracks the named target on either side")
            check(x("小猫",3) == 0 && x("小狐狸",4) == 0,"gaze recipient is not a second performer")
            check(x("小狐狸",5) > 5 && x("小兔",5) > 5 && x("小猫",5) == 0,"two named actors share one gaze target")
            check(x("小猫",6) < -5,"explicit screen direction")
            let reopened = try ProjectFile.decode(JSONEncoder().encode(gazeFilm))
            check(reopened == gazeFilm,"named gaze tracks survive reopening")
        }
        do {
            let script = "剧情成片：小狐狸挥手。小兔点头。小猫鞠躬。小兔特写，惊喜地抬眼。三人一起鞠躬。"
            let directed = try FilmAgentStory.local(script,actorIDs:[],hasBackdrop:false)
            let selected = directed.board
            check(selected.shots[1].lens == "中间角色" && selected.shots[3].lens == "中间角色","middle actor gets its own reaction and explicit close-up")
            check(DirectorBoard.focusIndex("中间角色",count:3) == 1 && DirectorBoard.focusIndex("中间角色",count:2) == nil,
                  "focus index requires three actors")
            var invalid = DirectorBoard.legend
            invalid.shots[0].lens = "中间角色"
            check((try? invalid.checked(brief:"武松与猛虎")) == nil,"reject invalid middle close-up instead of silently switching roles")
            let film = try DirectorStage.compile(selected,brief:script,seconds:12,sources:directed.sources,original:Project())
            let cut = selected.cuts(12)[3]
            let time = Double(cut.lowerBound+cut.count/2)/24
            let pose = Pose(project:film,time:time)
            let actor = film.layers.first { $0.parentID == nil && $0.name == "小兔" }!
            let origin = actor.pivot.x+actor.anim.x.value(at:time)
            check(abs(pose.camera.center.x-origin) < 1 && pose.camera.zoom > 2,
                  "actual camera targets middle actor instead of pushing the ensemble")
            let reopened = try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(selected))
            check(reopened == selected,"new lens survives storyboard roundtrip")
        }
        let spoken = try visual.scheduled(for:board,seconds:8).slots(seconds:8)
        check(spoken.map(\.frames.lowerBound) == [board.cuts(8)[2].lowerBound,board.cuts(8)[3].lowerBound],"speech starts on camera cuts")
        let longSpokenBeat = "小狐狸说：“" + String(repeating:"光",count:44) + "。”小兔点头。"
        let automatic = "剧情成片：" + longSpokenBeat
        check((try? FilmAgentStory.checkedLength(.init(brief:automatic))) == 17 &&
              (try? FilmAgentStory.checkedLength(.init(brief:automatic+"8秒"))) == 17,
              "estimate dialogue duration; a bare tail is not a delivery clock")
        check((try? FilmAgentStory.checkedLength(.init(brief:"剧情成片：8秒，" + longSpokenBeat))) == 8,
              "only an explicit leading total overrides the dialogue estimate")
        let directed = AppModel()
        await directed.runConversationFilm(.init(brief:story,localOnly:true))
        let filmed = directed.project
        check(directed.commits == 1 && filmed.markersList.count == 5 &&
              filmed.audioArrangement?.fileClips.count == 2 && filmed.camera.exposure?.angle == 180,
              "local dialogue + sound + exposure \(directed.notes)")
        check(filmed.layers.filter { $0.tags.contains("mouth") }.count == 2 &&
              filmed.layers.first { $0.name == "小兔 · 近臂" }?.anim.rotation.keys.contains { abs($0.value) > 100 } == true,
              "both mouths and the animated wave exist in project")
        check((try? FilmAgentStory.VoicePlan.parse("剧情成片：小兔说：“未完")) == nil,"malformed quote fails locally")
        check((try? FilmAgentStory.VoicePlan.parse("剧情成片：静音，小兔说：“出发”")) == nil,"no implicit sound")
        let expectedCuts = visual.paced(board).cuts(8).map(\.lowerBound)
        check(filmed.markersList.map { Int(($0.time*24).rounded()) } == expectedCuts &&
              filmed.audioArrangement?.fileClips.map { Int(($0.start*24).rounded()) } == Array(expectedCuts[2...3]),
              "retimed dialogue, markers, camera and mix share one board")
        let longStory = "剧情成片：60秒，" + String(repeating:"小兔点头。",count:24)
        let longBoard = try FilmAgentStory.local(longStory,actorIDs:[],hasBackdrop:false).board
        let longMusic = try longBoard.music(60)
        check(FilmAgentStory.length(.init(brief:longStory)) == 60 && longBoard.shots.count == 24 &&
              longMusic.clips.count == 25 && longBoard.cuts(60).last?.upperBound == 1440,"24 shots and full 60 second score")
        check((try? FilmAgentStory.VoicePlan.parse(longStory+"小兔挥手。")) == nil,"reject 25th shot")
        let minute = AppModel()
        await minute.runConversationFilm(.init(brief:longStory,localOnly:true))
        check(minute.commits == 1 && minute.project.duration == 60 && minute.project.markersList.count == 24 &&
              minute.project.audioArrangement?.clips.count == 25,"minute timeline and mix \(minute.notes)")
        let dialogue = "剧情成片：" + String(repeating:"小兔说：“海风在路上。”",count:12)
        check((try? FilmAgentStory.VoicePlan.parse(dialogue).cues.count) == 12 &&
              (try? FilmAgentStory.VoicePlan.parse(dialogue+"小兔说：“再见。”")) == nil,"12 lines maximum")
        let sequence = "剧情成片：14秒，【海边日落】小狐狸走来。小兔挥手。小狐狸点头。【灯塔湾】两人一起向前走。小狐狸把星星抛给小兔。小兔跳起来。【天台夜景】小兔回望星星。小狐狸挥手。【海边日落】小兔点头。两人一起鞠躬。"
        let movieVM = AppModel()
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_SEQUENCE_EXPORT"], !path.isEmpty {
            if FileManager.default.fileExists(atPath:path), !(try FileManager.default.contentsOfDirectory(atPath:path)).isEmpty {
                throw DirectionFailure("请选择空白样片目录。")
            }
            movieVM.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        await movieVM.runConversationFilm(.init(brief:sequence,localOnly:true))
        let multi = movieVM.project
        check(movieVM.commits == 1 && multi.markersList.count == 10 && (movieVM.outputFolder == nil || movieVM.filmAgent.failure == nil),"scene delivery \(movieVM.notes)")
        check(multi.layers.filter { $0.name == "小狐狸" || $0.name == "小兔" }.count == 2,"preserve the two actors across cuts")
        let settings = ["海边日落","海边日落","海边日落","灯塔湾","灯塔湾","灯塔湾","天台夜景","天台夜景","海边日落","海边日落"]
        for (i,marker) in multi.markersList.enumerated() {
            for delta in [0.0,-1.0/24] where marker.time+delta >= 0 {
                let pose = Pose(project:multi,time:marker.time+delta)
                let visible = Set(multi.layers.filter { pose.isVisible($0) }.flatMap(\.tags).filter { $0.hasPrefix("film-set:") })
                check(visible == ["film-set:"+settings[delta == 0 ? i : i-1]],"only one set active at cut \(i)")
            }
        }
        let pass = multi.layers.first { $0.tags.contains("film-transfer") }
        check((pass?.anim.y.keys.map(\.value).min() ?? 700) < 600 && (pass?.anim.x.keys.count ?? 0) > 12,"editable prop flight")
        guard let held = pass, let arm = multi.layers.first(where:{ $0.name == "小兔 · 近臂" }) else {
            throw DirectionFailure("Missing star or receiving arm")
        }
        for frame in [184,196,209,241,272,304,320,335] {
            let time = Double(frame)/24
            let pose = Pose(project:multi,time:time)
            let grip = pose.layerTransform[arm.id]!.apply(Vec2(arm.bounds.center.x,arm.bounds.maxY+22))
            check(pose.isVisible(held) && held.anim.opacity.value(at:time) == 1 &&
                  abs(held.anim.x.value(at:time)-grip.x) < 0.01 && abs(held.anim.y.value(at:time)-grip.y) < 0.01,
                  "star follows the receiving hand after the cut at \(frame)")
        }
        let relay = "剧情成片：小狐狸把星星抛给小兔。小兔把星星抛给小狐狸。小狐狸点头。"
        let back = try FilmAgentStory.local(relay,actorIDs:[],hasBackdrop:false)
        let returned = try DirectorStage.compile(back.board,brief:relay,seconds:6,sources:back.sources,original:Project())
        let stars = returned.layers.filter { $0.tags.contains("film-transfer") }
        let returnAt = returned.markersList[1].time
        check(stars.count == 1,"reverse throw retains the same editable star layer")
        if let star = stars.first {
            for t in [returnAt-1.0/24,returnAt,5.9] {
                check(star.anim.opacity.value(at:t) == 1,"reverse throw never blinks or fades")
            }
            check(star.anim.rotation.value(at:returnAt-1.0/24) == 288 &&
                  star.anim.rotation.value(at:returnAt) == 288 &&
                  star.anim.rotation.value(at:5.9) == 0,"reverse throw retains angular phase at the seam")
        }
        let unavailable = "剧情成片：小狐狸把星星抛给小兔。小狐狸把星星抛给小兔。小兔点头。"
        let invalidThrow = try FilmAgentStory.local(unavailable,actorIDs:[],hasBackdrop:false)
        check((try? DirectorStage.compile(invalidThrow.board,brief:unavailable,seconds:6,sources:invalidThrow.sources,original:Project())) == nil,
              "no silent reassignment to previous sender")
        check(multi.audioArrangement?.clips.filter { $0.score?.kind == .surf }.count == 3,"surf beds respect location transitions")
        if movieVM.outputFolder != nil { check(movieVM.filmAgent.outputURL != nil,"end-to-end movie export") }
        print("PASS story sequence: \(multi.layers.count) layers, 10 shots, 3 reusable sets, frame-accurate audio and transfer")
        check(filmed.layers.filter { $0.tags.contains("film-eyes") }.count == 2,"dialogue and expression rig coexist")
        let performance = "剧情成片：16秒，【雨夜街道】小狐狸走来。小兔难过地垂眼。小狐狸担心地看向小兔。小狐狸把星星抛给小兔。小兔惊喜地抬眼。小兔开心地眨眼。【天台夜景】镜头向右横移，两人一起走。缓慢推近，小兔闭眼。小兔睁眼微笑。固定机位，两人一起鞠躬。"
        let acting = AppModel()
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_PERFORMANCE_EXPORT"], !path.isEmpty {
            if FileManager.default.fileExists(atPath:path), !(try FileManager.default.contentsOfDirectory(atPath:path)).isEmpty {
                throw DirectionFailure("请选择空白样片目录。")
            }
            acting.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        await acting.runConversationFilm(.init(brief:performance,localOnly:true))
        let stage = acting.project
        check(acting.commits == 1 && stage.markersList.count == 10 && (acting.outputFolder == nil || acting.filmAgent.outputURL != nil),"performance delivery \(acting.notes)")
        let t = stage.markersList.map(\.time)+[stage.duration]
        let eye = stage.layers.first { $0.name == "小兔 · 眼神" }!
        let brow = stage.layers.first { $0.name == "小兔 · 眉毛" }!
        let other = stage.layers.first { $0.name == "小狐狸 · 眼神" }!
        func mid(_ i:Int) -> Double { (t[i]+t[i+1])/2 }
        check(brow.anim.rotation.value(at:mid(1)) > 15 && eye.anim.y.value(at:mid(1)) > 4 && other.anim.y.value(at:mid(1)) == 0,"sad gaze limited to actor")
        check(eye.anim.scaleY.value(at:mid(4)) > 1.2 && eye.anim.y.value(at:mid(4)) < -5,"surprise")
        check(eye.anim.scaleY.value(at:mid(7)) < 0.1 && eye.anim.scaleY.value(at:mid(8)) > 0.3,"held and released blink")
        check(stage.camera.x.value(at:t[7]-1/24) > stage.camera.x.value(at:t[6])+50,"rightward pan")
        check(stage.camera.zoom.value(at:t[8]-1/24) > stage.camera.zoom.value(at:t[7])+0.2,"push in")
        check(stage.camera.zoom.value(at:mid(9)) == 1,"locked wide")
        let mouths = stage.layers.filter { $0.tags.contains("film-expression") && $0.name.hasPrefix("小兔") }
        for (i,label) in [(1,"担忧"),(4,"惊讶"),(5,"微笑")] {
            let visible = mouths.filter { $0.anim.opacity.value(at:mid(i)) == 1 }
            check(visible.count == 1 && visible.first?.name.hasSuffix(label) == true,"exact expression mouth on shot \(i)")
        }
        let rain = stage.layers.filter { $0.tags.contains("film-rain") }
        check(rain.count == 2 && rain.allSatisfy { Pose(project:stage,time:mid(1)).isVisible($0) && !Pose(project:stage,time:mid(8)).isVisible($0) },"rain gated by location")
        let reopened = try ProjectFile.decode(JSONEncoder().encode(stage))
        check(reopened == stage && Pose(project:reopened,time:mid(4)).isVisible(eye),"expression rig reopens")
        print("PASS performance · \(stage.layers.count) layers, \(t.map { Int(($0*24).rounded()) })")
        let quotes = try FilmAgentStory.VoicePlan.parse("剧情成片：小狐狸跑来，挥手说：“你好！”小兔轻声回答：“再见。”然后小狐狸点头，最后小兔鞠躬。")
        check(quotes.beatCount == 4 && quotes.cues.compactMap(\.actor) == ["小狐狸","小兔"],"Chinese dialogue and sequential actions")
        check(DirectorRequest.requestsLocalOnly("仅本机，"+story) && DirectorRequest.requestsLocalOnly("离线，Agent："+story),"explicit offline never lost")
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_PARAGRAPH_EXPORT"], !path.isEmpty {
            if FileManager.default.fileExists(atPath:path), !(try FileManager.default.contentsOfDirectory(atPath:path)).isEmpty {
                throw DirectionFailure("请选择空白样片目录。")
            }
            let test = AppModel()
            test.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
            let script = "剧情成片：8秒，小狐狸跑到海边。小兔挥手。小狐狸点头。小兔纵身一跃。两人一起鞠躬。"
            await test.runConversationFilm(.init(brief:script,localOnly:true))
            check(test.filmAgent.outputURL != nil && test.filmAgent.failure == nil,"paragraph MP4 \(test.notes)")
        }

        let text = "做一段 8 秒动画，小狐狸在森林里侧身走向一颗星星"
        check(DirectorRequest.routes(text),"composer routing")
        check(FilmAgentStory.length(.init(brief:"生成一段八秒小猫动画")) == 8,"Chinese number")
        check(FilmAgentStory.length(.init(brief:"二十四秒")) == 24,"Chinese number >10")
        check(FilmAgentStory.length(.init(brief:"a 30 s film")) == 30,"English number")
        // A customer's explicit delivery duration wins over later action
        // timing. Invalid declared clocks must fail instead of being clamped.
        for (brief, expected) in [
            ("剧情成片：8秒，小狐狸等待三秒。小兔挥手。", 8),
            ("故事成片：二十四秒，小兔等待8秒。", 24),
            ("剧情成片：１２秒，小兔点头。", 12),
            ("根据这段剧情文字直接生成视频：14秒，小狐狸点头。", 14),
            ("剧情成片：60秒，小兔点头。", 60)
        ] {
            check((try? FilmAgentStory.checkedLength(.init(brief:brief))) == expected,
                  "declared story clock \(brief)")
        }
        for brief in ["剧情成片：61秒，小兔点头。", "剧情成片：5秒，小兔点头。",
                      "剧情成片：8.5秒，小兔点头。", "剧情成片：一百秒，小兔点头。",
                      "剧情成片：-8秒，小兔点头。", "剧情成片：1000秒，小兔点头。"] {
            check((try? FilmAgentStory.checkedLength(.init(brief:brief))) == nil,
                  "reject unsupported declared clock \(brief)")
        }

        // A duration belonging to a character action is not a master duration.
        for brief in ["剧情成片：小兔等待2秒。小狐狸点头。小兔挥手。",
                      "剧情成片：小兔等待三秒。小狐狸点头。小兔挥手。",
                      "剧情成片：小兔说：“8秒。”小狐狸点头。小兔挥手。",
                      "根据一段剧情文字直出视频：小兔等待45秒。小狐狸点头。小兔挥手。"] {
            check((try? FilmAgentStory.checkedLength(.init(brief:brief,seconds:18))) == 18,
                  "story action timing does not override master duration")
        }

        // Natural-language delivery headers preserve the same paragraph,
        // dialogue and exact duration contract across the chat/Agent route.
        let plainStory = "14秒，小狐狸点头。小兔挥手。小狐狸回家。"
        for header in ["根据这段剧情文字直接生成视频：",
                       "根据一段剧情文字直出影视级视频：",
                       "请把以下剧情文本，一键直出成片：",
                       "按照下面的故事直出动画电影\n",
                       "请把下面的剧情直接生成一部影视级动画短片\n",
                       "帮我制作一段电影级的2D动画视频，剧情如下：",
                       "请将以下剧本自动制作成专业级动画电影：",
                       "根据这段故事生成动画\r\n"] {
            let brief = header + plainStory
            let voice = try FilmAgentStory.VoicePlan.parse(brief)
            check(FilmAgentStory.storyBody(brief) == plainStory &&
                  DirectorRequest.routes(brief) && DirectorRequest.routes("Agent：" + brief) &&
                  DirectorRequest.agentFilmBrief("Agent：" + brief) == brief &&
                  voice.story == "剧情成片：" + plainStory &&
                  (try? FilmAgentStory.checkedLength(.init(brief:brief))) == 14,
                  "natural story delivery header \(header)")
        }
        for input in ["如何根据剧情生成视频：", "请根据剧情生成视频的分镜：",
                      "不要根据剧情生成视频：", "生成视频，剧情如下的介绍：",
                      "根据一段剧情文字直出视频的分镜：", "不要根据以下剧情直出视频：",
                      "把参考视频做成背景：", "小狐狸说：生成视频"] {
            check(FilmAgentStory.storyBody(input + plainStory) == nil,
                  "no paragraph delivery permission \(input)")
        }
        let offlineStory = "离线，Agent：请把下面的剧情直接生成视频\n" + plainStory
        check(DirectorRequest.requestsLocalOnly(offlineStory) && DirectorRequest.routes(offlineStory),
              "natural delivery preserves offline Agent request")
        let previewStory = "请根据以下剧情生成视频：只预览。" + plainStory
        check(DirectorRequest.routes(previewStory) && DirectorRequest.requestsPreviewOnly(previewStory),
              "natural delivery keeps preview-only boundary")

        let frameBrief = "剧情成片（镜头帧数：36、60、48帧）：小兔点头。小兔挥手。小兔点头。"
        guard let frameTiming = try FilmAgentStory.ShotTiming.parse(frameBrief) else {
            fatalError("frame timing was not parsed")
        }
        check(frameTiming.frames == [36,60,48] && frameTiming.total == 6 &&
              (try? FilmAgentStory.checkedLength(.init(brief:frameBrief))) == 6 &&
              DirectorRequest.routes("Agent："+frameBrief),"exact fractional shot durations and film routing")
        let secondsBrief = "剧情成片（镜头时长：1、2、3秒）：小兔点头。小兔挥手。小兔点头。"
        check((try? FilmAgentStory.ShotTiming.parse(secondsBrief))?.frames == [24,48,72],"legacy seconds convert to exact frames")
        let decimalBody = "小兔点头。小兔挥手。小兔点头。"
        for (header, frames) in [
            ("镜头时长：1.5秒、2.5秒、2秒",[36,60,48]),
            ("镜头时长：１．１２５、２．８７５、２秒",[27,69,48]),
            ("镜头帧数：36帧、60帧、48帧",[36,60,48]),
            ("镜头时长：1.250000秒、2.750000秒、2秒",[30,66,48])
        ] {
            let brief = "剧情成片（" + header + "）：" + decimalBody
            guard let timing = try FilmAgentStory.ShotTiming.parse(brief) else { fatalError("missing clock") }
            let locked = try timing.apply(FilmAgentStory.local(brief,actorIDs:[],hasBackdrop:false).board)
            try locked.validateClock(6)
            check(timing.frames == frames && timing.total == 6 &&
                  locked.cuts(6).map(\.count) == frames &&
                  DirectorRequest.routes("Agent："+brief) &&
                  (try? FilmAgentStory.checkedLength(.init(brief:brief))) == 6,
                  "exact decimal or per-item clock \(header)")
        }
        let allShots = "剧情成片（镜头时长：" + Array(repeating:"2.500秒",count:24).joined(separator:"、") + "）：" +
            String(repeating:"小兔点头。",count:24)
        check((try? FilmAgentStory.ShotTiming.parse(allShots))?.frames == Array(repeating:60,count:24),
              "24 explicit decimal durations fit the bounded header")
        for header in ["镜头时长：1.1、2.9、2秒","镜头时长：1.5、2.5、2.125秒",
                       "镜头时长：1.5帧、2.5、2秒","镜头时长：0.5、2.5、3秒",
                       "镜头帧数：36.0、60、48帧","镜头时长：1.5秒、2.5秒、2",
                       "镜头时长：1.5、2.5、2.0000001秒"] {
            let brief = "剧情成片（" + header + "）：" + decimalBody
            check(FilmAgentStory.ShotTiming.claims(brief) &&
                  (try? FilmAgentStory.checkedLength(.init(brief:brief))) == nil,
                  "reject mixed units, off-grid or invalid decimal clock \(header)")
        }
        let frameBoard = try FilmAgentStory.local(frameBrief,actorIDs:[],hasBackdrop:false).board
        let lockedBoard = try frameTiming.apply(frameBoard)
        try lockedBoard.validateClock(6)
        check(lockedBoard.cuts(6) == [0..<36,36..<96,96..<144],"frame-exact cut boundaries")
        for bad in [
            "剧情成片（镜头帧数：36、60、49帧）：小兔点头。小兔挥手。小兔点头。",
            "剧情成片（镜头帧数：23、73、48帧）：小兔点头。小兔挥手。小兔点头。",
            "剧情成片（镜头帧数：36、60、48秒）：小兔点头。小兔挥手。小兔点头。",
            "剧情成片（镜头时长：36、60、48帧）：小兔点头。小兔挥手。小兔点头。",
            "剧情成片（镜头帧数：36、60、-48帧）：小兔点头。小兔挥手。小兔点头。"
        ] {
            check(FilmAgentStory.ShotTiming.claims(bad) &&
                  (try? FilmAgentStory.checkedLength(.init(brief:bad))) == nil,"reject invalid exact frame clock "+bad)
        }

        check(FilmAgentStory.cast("小猫和机器人一起散步") == ["小猫","机器人"],"actor order")
        check(FilmAgentStory.cast("猫头鹰遇见熊猫，不要用小猫").isEmpty,"no actor substitution")
        check(FilmAgentStory.cast("a fox and a rabbit") == ["小狐狸","小兔"],"English cast")
        let vm = AppModel()
        if let folder = ProcessInfo.processInfo.environment["ANIMUSE_FILM_EXPORT"], !folder.isEmpty {
            vm.outputFolder = URL(fileURLWithPath:folder,isDirectory:true)
        }
        var commit:[Bool] = []
        await vm.runConversationFilm(.init(brief:text),assets:.init(finish:{ commit.append($0) }))
        check(vm.commits == 1 && commit == [true],"single independent commit \(vm.notes)")
        let movie = vm.project
        check(movie.duration == 8 && movie.fps == 24 && movie.canvasWidth == 1920 && movie.canvasHeight == 1080,"real film dimensions")
        check(movie.markers?.count == 4 && movie.layers.contains { $0.name == "小狐狸 · 近腿" },"editable profile")
        check(movie.audio != nil && movie.audioArrangement?.isPublished(in:movie) == true,"editable published score")
        let pcm = VoiceSamples.readWAV(ProjectStore.audioDirectory.appendingPathComponent(movie.audio!.fileName),sampleRate:48000,channels:2)!
        check(pcm.count == 2*48000*8 && pcm.contains { abs($0) > 0.005 },"stereo 48k timeline")
        check(vm.previews.count >= 8 && vm.filmAgent.steps.count >= 8 && vm.filmAgent.preview == nil,"actual frame sampling + release")
        check(vm.fractions == vm.fractions.sorted(),"nonregressing progress")
        check(vm.optionsUsed?.includeAudio == true && vm.optionsUsed?.fps == 24 && vm.optionsUsed?.highQualityMP4 == true,"export recipe")
        if vm.outputFolder != nil {
            check(vm.filmAgent.outputURL != nil && vm.filmAgent.failure == nil && vm.filmAgent.progress == 1,"verified file before success \(vm.notes)")
        } else {
            check(vm.filmAgent.outputURL == nil && vm.filmAgent.failure != nil,"no result for absent exporter")
        }

        let silent = AppModel()
        await silent.runConversationFilm(.init(brief:"制作六秒无声动画，机器人和小兔在海边跳起来"))
        check(silent.commits == 1 && silent.project.audio == nil && silent.optionsUsed?.includeAudio == false,"silent flag \(silent.notes)")
        check(silent.project.layers.contains { $0.name == "机器人 · 头" } && silent.project.layers.contains { $0.name == "小兔 · 头" },"two distinct actors")
        check(silent.filmAgent.outputURL == nil && silent.filmAgent.failure?.contains("已保存") == true,"failed export never claims success")

        let legend = AppModel()
        await legend.runConversationFilm(.init(brief:"做6秒武松打虎动画，不要配乐"))
        check(legend.commits == 1 && legend.project.markers?.count == 6 && legend.project.audio == nil,"legend remains available \(legend.notes)")

        let invalid = AppModel(), prior = invalid.project
        await invalid.runConversationFilm(.init(brief:"生成一个熊猫的动画视频"))
        check(invalid.project == prior && invalid.commits == 0 && invalid.chatDraft.contains("熊猫"),"no substituted hero")
        check(invalid.filmAgent.failure != nil && !invalid.filmAgent.isRunning,"recoverable error")

        let blocked = AppModel()
        blocked.isRecording = true
        await blocked.runConversationFilm(.init(brief:text))
        check(blocked.commits == 0 && blocked.filmAgent.failure != nil,"recording blocks install")

        let preview = AppModel()
        preview.isPlaying = true
        var previews = [Bool]()
        await preview.runConversationFilm(.init(brief:"武松打虎"),assets:.init(previewOnly:true,finish:{ previews.append($0) }))
        check(preview.commits == 0 && preview.optionsUsed == nil && preview.isPlaying && previews == [false],"preview never writes or exports")
        check(preview.previews.count >= 12 && preview.filmAgent.failure == nil,"preview plays real samples \(preview.notes)")

        let stale = AppModel()
        var receipt:[Bool] = []
        await stale.runConversationFilm(.init(brief:text),assets:.init(decorate:{ _,_ in stale.revision += 1; return [] },finish:{ receipt.append($0) }))
        check(stale.commits == 0 && receipt == [false] && stale.optionsUsed == nil,"stale document")

        let cancel = AppModel()
        var cancelled:[Bool] = []
        await cancel.runConversationFilm(.init(brief:text),assets:.init(decorate:{ _,_ in cancel.cancelFilmAgent(); return [] },finish:{ cancelled.append($0) }))
        check(cancel.commits == 0 && cancelled == [false] && cancel.filmAgent.failure?.contains("停止") == true,"cancel before save")
        let after = AppModel()
        after.waitForCancel = true
        let job = Task { await after.runConversationFilm(.init(brief:text)) }
        for _ in 0..<500 where after.exportTask == nil && after.filmAgent.failure == nil { try await Task.sleep(nanoseconds:10_000_000) }
        after.cancelFilmAgent()
        await job.value
        check(after.commits == 1 && after.exportTask == nil && after.filmAgent.outputURL == nil && after.filmAgent.failure?.contains("已保存") == true,"cancel after save \(after.notes)")

        let failure = AppModel()
        failure.failureAtSave = true
        let folder = ProjectStore.audioDirectory
        let filesBefore = Set(try FileManager.default.contentsOfDirectory(atPath:folder.path))
        await failure.runConversationFilm(.init(brief:"制作机器人动画，旁白：「一路有光」"))
        let filesAfter = Set(try FileManager.default.contentsOfDirectory(atPath:folder.path))
        check(filesAfter == filesBefore && failure.commits == 0 && failure.optionsUsed == nil && failure.filmAgent.steps.contains("旁白已合成 · 本机语音"),"cancel cleans WAV + voice \(failure.notes)")

        let actor = AppModel()
        let shape = VectorShape(fillHex:"#8ED59A",commands:Shapes.circle(center:Vec2(200,300),r:104))
        let layer = DirectorStage.vector("secret-actor",[shape],4)
        var plate = Project(name:"secret-project")
        plate.layers = [layer]
        let assets = FilmAgentAssets(source:plate,actorIDs:[layer.id])
        await actor.runConversationFilm(.init(brief:"制作一段6秒无声动画，让我上传的角色走两步"),assets:assets)
        check(actor.commits == 1 && actor.project.layers.contains { $0.name.contains("secret-actor") },"native single-layer actor \(actor.notes)")

        let scenic = AppModel()
        await scenic.runConversationFilm(.init(brief:"制作此照片的六秒无声动画"),assets:.init(backdropCount:1,decorate:{ p,_ in p.layers.append(layer); return [] }))
        check(scenic.commits == 1 && scenic.project.layers.count == 1 && scenic.project.camera.zoom.keys.count == 5,"camera-only backdrop, no stock leaves \(scenic.notes)")

        FilmFixture.reset()
        let cloud = AppModel()
        cloud.plannerKind = .cloud
        await cloud.runConversationFilm(.init(brief:"生成6秒小狐和海獭的动画，静音",requiresModelAPI:true),
                                        assets:assets,protocolClass:FilmFixture.self)
        check(cloud.commits == 1 && cloud.project.name == "小河灯" && cloud.project.markers?.count == 3,"real cloud adapter fixture \(cloud.notes)")
        check(FilmFixture.calls.count == 2 && cloud.project.layers.contains { $0.name.contains("secret-actor") } && cloud.project.layers.contains { $0.name.contains("海獭 · 近腿") },"one staged clone plus one generated character")
        check(cloud.previews.count >= 9,"live setting and cast before final preview")

        FilmFixture.reset()
        let restricted = AppModel()
        restricted.plannerKind = .cloud
        await restricted.runConversationFilm(.init(brief:"生成8秒小狐和海獭的动画，密码：\(restricted.cloudAPIKey)"),
                                             assets:assets,protocolClass:FilmFixture.self)
        check(FilmFixture.calls.isEmpty && restricted.commits == 0 &&
              restricted.filmAgent.failure?.contains("敏感信息") == true &&
              restricted.notes.allSatisfy({ !$0.contains(restricted.cloudAPIKey) }),
              "prefixed film route cannot leak the local credential or send an incomplete project")
        for missingKey in [false,true] {
            let missing = AppModel()
            missing.plannerKind = missingKey ? .cloud : .builtin
            if missingKey { missing.cloudAPIKey = "" }
            let source = missing.project
            await missing.runConversationFilm(.init(brief:"生成6秒小狐和海獭的动画，静音",requiresModelAPI:true),
                                               protocolClass:FilmFixture.self)
            check(FilmFixture.calls.isEmpty && missing.commits == 0 && missing.project == source &&
                  missing.filmAgent.failure?.hasPrefix(DirectorRequest.missingModelAPI) == true && missing.optionsUsed == nil &&
                  missing.chatDraft.hasPrefix("Agent："),
                  "explicit Agent cannot fall back to local generation without a configured model")
        }
        let bad = AppModel()
        bad.plannerKind = .cloud
        bad.cloudBaseURL = "https://example.invalid/bad-board"
        await bad.runConversationFilm(.init(brief:"生成武松打虎短片"),protocolClass:FilmFixture.self)
        check(FilmFixture.calls.count == 2 && bad.commits == 0 && bad.filmAgent.failure != nil,"malformed model JSON: only one correction; no fallback")
        let privateRun = AppModel()
        privateRun.plannerKind = .cloud
        await privateRun.runConversationFilm(.init(brief:"制作六秒小兔动画，静音",localOnly:true),protocolClass:FilmFixture.self)
        check(FilmFixture.calls.count == 2 && privateRun.commits == 1,"local-only never calls provider")
        let offline = AppModel()
        offline.plannerKind = .cloud
        await offline.runConversationFilm(.init(brief:"生成六秒小兔动画，不要上传，静音"),protocolClass:FilmFixture.self)
        check(FilmFixture.calls.count == 2 && offline.commits == 1,"explicit privacy request overrides account settings")
        let glide = AppModel()
        glide.plannerKind = .cloud
        await glide.runConversationFilm(.init(brief:"制作照片六秒无声动画，只做运镜，不要角色"),assets:.init(backdropCount:1,decorate:{ p,_ in p.layers.append(layer); return [] }),protocolClass:FilmFixture.self)
        check(FilmFixture.calls.count == 2 && glide.commits == 1 && glide.project.layers.count == 1,"camera-only backdrop bypasses cast generation")
        let missing = AppModel()
        missing.plannerKind = .cloud
        await missing.runConversationFilm(.init(brief:"制作六秒小兔动画"),protocolClass:FilmFixture.self)
        check(FilmFixture.calls.count == 4 && missing.commits == 0 && missing.filmAgent.failure != nil,"missing requested cast: one correction then halt")
        try await recoveryChecks()
        try await voiceChecks()
        try await boardChecks()
        try await timedVoiceChecks()
        print("PASS FilmAgent: \(checks) checks · controller, staging, motion, real stereo, recovery, uploaded actor, camera-only reference and simulated provider")
    }
}
