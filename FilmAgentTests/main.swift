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
    private static var archive:[String:String]?
    /// Archive turns bypass the synthetic board, drawing and prop routes.
    static func replay(_ recording:String) throws -> String {
        let data=Data(try TurnaroundFixture.setReply(recording).utf8)
        guard let source=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let story=source["brief"] as? String else { throw DirectorFigure.invalid }
        var replies=[String:String]()
        for key in ["adaptation","board","review","scene","actor"] {
            guard let value=source[key] else { throw DirectorFigure.invalid }
            replies[key]=String(decoding:try JSONSerialization.data(withJSONObject:value),as:UTF8.self)
        }
        lock.lock(); defer { lock.unlock() }
        recorded.removeAll()
        boards.removeAll()
        archive=replies
        return story
    }
    static var calls: [String] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }
    static func reset(boards values:[DirectorBoard] = []) {
        lock.lock(); defer { lock.unlock() }
        recorded.removeAll()
        archive=nil
        boards = values.map { String(decoding:try! JSONEncoder().encode($0),as:UTF8.self) }
    }
    /// The shared native fixtures predate the reviewedBoard schema
    /// (unified artDirection plus an explicit first location). Amend served
    /// storyboard JSON to that contract; the shared fixture files stay untouched.
    static func amendedBoard(_ reply:String) -> String {
        guard var object = try? JSONSerialization.jsonObject(with:Data(reply.utf8)) as? [String:Any],
              object["shots"] != nil else { return reply }
        if object["artDirection"] == nil { object["artDirection"] = "统一的测试美术指导：扁平原画。" }
        if var shots = object["shots"] as? [[String:Any]], let setting = object["setting"] as? String,
           !shots.isEmpty, shots[0]["location"] == nil {
            shots[0]["location"] = setting
            object["shots"] = shots
        }
        guard let data = try? JSONSerialization.data(withJSONObject:object) else { return reply }
        return String(decoding:data,as:UTF8.self)
    }

    /// Neutral geometric prop for the separate model prop turn. A four-contour
    /// star/crate shape passes `DirectorPropDrawing.art()` unchanged.
    static let propReply = String(decoding:try! JSONEncoder().encode(DirectorPropDrawing(paths:[
        "FFDB73 M -95 20 L -28 -10 L 0 -80 L 34 -11 L 95 20 L 40 33 L 0 78 L -40 33 Z",
        "D28331 M -45 23 L 0 -48 L 45 23 L 0 51 Z",
        "FFE39F M -25 15 L -1 -17 L 22 15 L 0 34 Z",
        "A86133 M -18 31 L 18 31 L 0 61 Z"])),as:UTF8.self)
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let measurements=request.url?.absoluteString==CloudWire.GLM54Messages.address+"/messages"
        let anthropic = measurements || request.url?.absoluteString == "https://example.invalid/board-fixture/v1/messages"
        let validKey = anthropic ? request.value(forHTTPHeaderField:"x-api-key") == "token-test-only"
            : request.value(forHTTPHeaderField:"Authorization") == "Bearer token-test-only"
        guard let url = request.url, let client, (measurements || url.host == "example.invalid"), request.httpMethod == "POST", validKey else {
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
        let archive=Self.archive
        let boardRoute = anthropic || url.absoluteString == "https://example.invalid/board-fixture/v1/chat/completions"
        let reviewTurn = body.contains("You are a continuity editor")
        // The GLM story route can ask for sentence edits before the
        // storyboard. This request must not consume the queued board.
        let beats = measurements && body.contains("Adapt these ordered events into screen beats")
        let scripted = boardRoute && !reviewTurn && !beats && !body.contains("pieces") && !body.contains("Location: ") &&
            !body.contains("Object: ") && !Self.boards.isEmpty ? Self.boards.removeFirst() : nil
        Self.lock.unlock()
        let board = """
        {"title":"小河灯","setting":"月夜山谷","artDirection":"统一的测试美术指导：扁平原画与柔和夜色。","cast":[{"name":"小狐","design":"披风和铜铃"},{"name":"海獭","design":"棕色绒毛"}],"shots":[
          {"beat":"遇见","lens":"全景","moves":["前行","静候"],"end":[30,70],"weight":3},
          {"beat":"等候","lens":"主角","moves":["回望","蓄力"],"end":[33,70],"weight":2},
          {"beat":"结伴","lens":"拉远","moves":["前行","前行"],"end":[39,64],"weight":3}]}
        """
        // A full articulated original actor: two three-segment legs (toes on
        // y=0), two arms, torso and a strong side-profile head. The drawn walk
        // exchanges and the foot solvers require the leg chains (requested by
        // the walk art instruction only); the head carries an explicit nose
        // tip far ahead of the eye so the checks can verify the signed
        // profile without the removed stock plate. Mirrored contours keep one
        // source of truth for both facings.
        let sign = body.contains("facing left") ? -1 : 1
        func contour(_ hex:Int,_ points:[Int]) -> String {
            var text = String(format:"%06X", hex) + " M \(points[0]*sign) \(points[1])"
            var i = 2
            while i + 1 < points.count {
                text += " L \(points[i]*sign) \(points[i+1])"
                i += 2
            }
            return text + " Z"
        }
        func piece(_ part:String,_ x:Int,_ y:Int,_ shapes:[[Int]],_ limb:[Int]? = nil) -> [String:Any] {
            var row:[String:Any] = ["part":part,"x":x*sign,"y":y,
                                    "paths":shapes.map { contour($0[0],Array($0.dropFirst())) }]
            if let limb { row["limb"] = limb.enumerated().map { i,v in i.isMultiple(of:2) ? v*sign : v } }
            return row
        }
        // Leg chains are only drawn when the film actually asks for walk
        // exchanges ("six limb integers per leg"): the drawn crouch-lock
        // solve runs for any leg-chained rig and carries large stack frames
        // that the host build's cooperative threads cannot hold (the app's
        // own FilmStageExecutor is compiled out under ANIMUSE_FILM_HOST).
        // The single-actor instruction says "six limb integers per leg", the
        // pair instruction "Both legs need six limb integers".
        // A leap drawn without chains is asked for once more with the chain
        // instruction ("For BOTH 近腿 and 远腿 include limb").
        let limbLegs = body.contains("six limb integers per leg") || body.contains("Both legs need six limb integers") ||
            body.contains("For BOTH 近腿 and 远腿 include limb")
        let farLeg: [[Int]] = [[0x223344, -45,-120, -10,-120, -10,0, -45,0],
                               [0x38445A, -44,-12, -11,-12, -11,-1, -44,-1]]
        let nearLeg: [[Int]] = [[0x334455, 10,-120, 45,-120, 45,0, 10,0],
                                [0x485080, 11,-12, 44,-12, 44,-1, 11,-1]]
        let parts: [[String:Any]] = [
            piece("远腿",-25,-120,farLeg,limbLegs ? [-40,-70,-25,-20,-15,0] : nil),
            piece("远臂",-60,-288,[[0x445566, -58,-295, -100,-150, -80,-150, -47,-285],
                                   [0xB7845E, -98,-151, -80,-151, -78,-132, -95,-131]]),
            piece("躯干",0,-210,[[0x223344, -60,-300, 60,-300, 50,-120, -50,-120],
                                 [0x4477AA, -47,-275, 48,-275, 45,-135, -44,-135],
                                 [0x445566, -40,-200, 40,-200, 35,-177, -35,-177]]),
            piece("头",0,-310,[[0xFFCCAA, -66,-356, 34,-370, 92,-342, 100,-318, 60,-304, -60,-300, -68,-326],
                               [0xFFDDBB, 58,-334, 98,-328, 102,-310, 74,-300, 44,-306],
                               [0x421E23, -12,-350, 2,-348, 0,-336, -14,-338],
                               [0xA7695A, 30,-310, 40,-312, 40,-304]]),
            piece("近腿",25,-120,nearLeg,limbLegs ? [40,-70,25,-20,35,0] : nil),
        ]
        var art: [String:Any] = ["pieces":parts]
        // A separate near arm is required only by timed waves, palms and
        // grips. The timed-wave instruction deliberately keeps the fixture
        // arm-less so the app must reject the drawing; ordinary waves and
        // carrying get a plain editable arm. Palms and grips additionally
        // need the articulated limb.
        if body.contains("For handshakeBeat draw") || body.contains("For throwArc draw") {
            art["pieces"] = parts + [piece("近臂",0,-265,
                [[0xFA5511, -12,-274, 12,-274, 12,-42, -12,-42],
                 [0xFEAB91, -11,-69, 11,-69, 11,-42, -11,-42]],
                [0,-165,0,-65,0,-45])]
        } else if !body.contains("For this actor's wave") {
            art["pieces"] = parts + [piece("近臂",0,-265,
                [[0xFA5511, -12,-274, 12,-274, 12,-42, -12,-42],
                 [0xFEAB91, -11,-69, 11,-69, 11,-42, -11,-42]])]
        }
        // Speaking roles decode the four mouth cels from the top-level
        // "mouths" field; the bad-mouth route serves four identical cels.
        if body.contains("mouths") {
            let positions = url.path.contains("bad-mouth") ? [1,1,1,1] : [1,3,5,8]
            art["mouths"] = positions.map { radius in
                [contour(0x752637, [-30,-350, -18,-350-radius, -5,-350, -18,-350+radius])]
            }
        }
        let drawing = String(decoding:try! JSONSerialization.data(withJSONObject:art),as:UTF8.self)
        // The cloud pipeline now commissions original scenery and props as
        // separate model turns. Serve neutral geometric fixtures for both and
        // never spend a scripted board on them.
        let content: String
        // The semantic storyboard review always approves the scripted board;
        // scenery and prop commissions must be matched before the drawn
        // fixture routes because their instruction text also contains "pieces".
        if let archive {
            precondition(measurements && !body.contains("image_url") && !body.contains("base64"))
            let key=beats ? "adaptation" : reviewTurn ? "review" : body.contains("Location: ") ? "scene" :
                body.contains("FULL HUMAN FIGURE") ? "actor" : "board"
            content=archive[key]!
        } else if reviewTurn {
            content = "{\"issues\":[]}"
        } else if beats {
            content = #"{"edits":[]}"#
        } else if measurements {
            precondition(!body.contains("image_url") && !body.contains("base64"))
            let text=try! TurnaroundFixture.setReply("glm54-rain")
            let fixture=try! JSONSerialization.jsonObject(with:Data(text.utf8)) as! [String:Any]
            let reply:Any
            if body.contains("Location: ") {
                reply=fixture["scene"]!
            } else if body.contains("FULL HUMAN FIGURE") {
                let actor=fixture["actor"] as! [String:Any]
                let pieces=actor["pieces"] as! [[String:Any]]
                if body.contains("facing left") {
                    var stationMaster=pieces[0]["portrait"] as! [String:Any]
                    stationMaster["anatomy"]=["faceWidth":7,"browWeight":6,"legs":-5,"hips":4]
                    if body.contains("年长") {
                        var head=stationMaster["threeQuarter"] as! [String:Any]
                        head["maturity"]=9
                        stationMaster["threeQuarter"]=head
                    }
                    var outfit=stationMaster["figure"] as! [String:Any]
                    if body.contains("宽松外套") { outfit["ease"]=8 }
                    outfit["longHair"]=["shape":"ponytail","length":4,"volume":2,"wave":5]
                    stationMaster["figure"]=outfit
                    reply=stationMaster
                } else if body.contains("纯侧脸") {
                    // Vary only the construction in the recorded text.
                    // Keep the original GLM response on the unmarked route.
                    var profile=pieces[0]["portrait"] as! [String:Any]
                    if body.contains("合身制服") {
                        var uniform=profile["figure"] as! [String:Any]
                        uniform["ease"] = -6
                        profile["figure"]=uniform
                    }
                    profile.removeValue(forKey:"threeQuarter")
                    reply=profile
                } else { reply=pieces[0]["portrait"]! }
            } else if let scripted {
                reply=try! JSONSerialization.jsonObject(with:Data(scripted.utf8))
            } else { reply=fixture["board"]! }
            content=String(decoding:try! JSONSerialization.data(withJSONObject:reply),as:UTF8.self)
        } else if url.path.contains("vector-turnaround") {
            precondition(url.path.hasSuffix("/chat/completions") && !body.contains("image_url"))
            content = try! TurnaroundFixture.reply(body,fullFigure:url.path.contains("vector-turnaround-figure"))
        } else if let range = body.range(of:"Location: ") {
            let name = String(body[range.upperBound...].prefix(while:{ !$0.isNewline }))
            content = String(decoding:try! JSONEncoder().encode(StockStory.scenery(name.isEmpty ? "场地" : name)),as:UTF8.self)
        } else if body.contains("Object: ") {
            content = Self.propReply
        } else if url.path.contains("drawn-acting-trail") && body.contains("pieces") {
            content = String(decoding:try! DrawnTrailFixture.data(left:body.contains("facing left")),as:UTF8.self)
        } else if url.path.contains("drawn-acting-pupil") && body.contains("pieces") {
            content = String(decoding:try! DrawnPupilFixture.data(left:body.contains("facing left")),as:UTF8.self)
        } else if url.path.contains("drawn-acting") {
            content = Self.amendedBoard(DrawnVoiceFixture.reply(body))
        } else if url.path.contains("reverse-shot") {
            content = Self.amendedBoard(ReverseShotFixture.reply(body,wrongAxis:url.path.contains("wrong-axis")))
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
        let script = try StockStory.script(voice.story,actorIDs:[],hasBackdrop:false)
        let places = try FilmAgentStory.locations(voice.story,board:script.board)
        check(places == Array(repeating:"雨夜街道",count:3),"synthetic coverage inherits authored place")
        let scheduled = try voice.scheduled(for:script.board,seconds:8)
        check(scheduled.cues.first?.startFrame == script.board.cuts(8)[1].lowerBound,"dialogue aligns to real middle shot")
        let two = "剧情成片：【森林】小狐狸点头。【海边日落】小狐狸挥手。"
        let pair = try StockStory.script(two,actorIDs:[],hasBackdrop:false)
        let pairPlaces = try FilmAgentStory.locations(two,board:pair.board)
        check(pairPlaces == ["森林","海边日落","海边日落"],
              "closing coverage inherits last authored place")
        let invalid = "剧情成片：切回【雨夜街道】小狐狸挥手。"
        do {
            let bad = try StockStory.script(invalid,actorIDs:[],hasBackdrop:false)
            _ = try FilmSceneContinuity.plan(bad.board,brief:invalid,places:FilmAgentStory.locations(invalid,board:bad.board))
            check(false,"synthetic coverage cannot create a prior visit")
        } catch is DirectionFailure { check(true,"first authored recall rejected") }
    }

    static func propContinuityChecks() async throws {
        let brief = "剧情成片：14秒，【海边日落】固定机位小狐狸拿着星星向右走。固定机位小狐狸拿着星星点头。【灯塔湾】固定机位小狐狸把星星抛给小兔。固定机位小兔拿着星星向左走。【海边日落】固定机位小兔把星星抛给小狐狸。固定机位小狐狸拿着星星点头。"
        let script = try StockStory.script(brief,actorIDs:[],hasBackdrop:false)
        let board = script.board
        let readback = try JSONDecoder().decode(DirectorBoard.self,from:JSONEncoder().encode(board))
        check(readback == board && board.shots.map(\.carry) == [0,0,nil,1,nil,0],"explicit possession survives board serialization")
        var invalid = board
        invalid.shots[3].carry = 0
        check((try? StockStory.compile(invalid,brief:brief,seconds:14,sources:script.sources,original:Project())) == nil,"reject acquiring a prop that is held by the other actor")
        invalid.shots[3].carry = 2
        check((try? invalid.checked(brief:brief)) == nil,"reject out-of-range carrier")
        // The offline install path was removed upstream (5c10e5e). Compile the
        // same fixture board directly and keep every physical grip assertion.
        let compiled = try StockStory.compile(board,brief:brief,seconds:14,sources:script.sources)
        let p = try ProjectFile.decode(JSONEncoder().encode(compiled))
        check(p == compiled && p.duration == 14,"reopened editable film and soundtrack")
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
                // The picture and the catch foley both resolve the grip through
                // the same helper: the articulated palm of a drawn arm, or the
                // bounds marker of a plain one.
                guard let hand = FilmPropFoley.Grip.layer(part.id).point(in:p,pose:pose) else {
                    throw DirectionFailure("missing hand on frame \(f)")
                }
                check(point.distance(to:hand) < 1e-6,"carried star remains at the actual hand on frame \(f)")
                measured += 1
            }
            let pose = Pose(project:p,time:Double(cut.lowerBound)/24)
            let sets = Set(p.layers.filter{pose.isVisible($0)}.flatMap(\.tags).filter{$0.hasPrefix("film-set:")})
            check(sets == ["film-set:"+settings[i]],"correct set at cut \(i)")
            if i > 0 {
                let f = cut.lowerBound, t = Double(f)/24
                // A throw shot opens on its wind-up with the arm already
                // raised and closes on the catch, so the carried prop moves
                // with that arm across the cuts on both sides of a throw.
                // A cut between two holding shots keeps the world position.
                if i == 1 {
                    check(heldPosition[f]!.distance(to:heldPosition[f-1]!) < 1e-6,
                          "hand-to-hand world position is continuous across cut \(i): \(heldPosition[f-1]!) -> \(heldPosition[f]!) moves \(board.shots[i].moves) before \(board.shots[i-1].moves)")
                }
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

    /// Progress goes to stderr: a fatal exit loses stdout's buffered lines,
    /// which hid every check print in the earlier run logs.
    static func phase(_ name: String) {
        FileHandle.standardError.write(Data("phase: \(name)\n".utf8))
    }

    static func main() async {
        // Suite progress must stay visible when output is piped and a run ends early.
        setvbuf(stdout, nil, _IOLBF, 0)
        if GLM54LiveTest.enabled {
            do { try await GLM54LiveTest.run() }
            catch {
                // Do not echo provider text, request headers or the credential.
                print("FAIL online GLM-5.4 · no verified preview")
                exit(1)
            }
            return
        }
        do {
            try await runAll()
        } catch {
            FileHandle.standardError.write(Data("UNCAUGHT top-level: \(error)\n".utf8))
            fatalError("uncaught top-level error: \(error)")
        }
    }

    static func summitReplayChecks() async throws {
        check(!GLM54LiveTest.enabled && !GLM54LiveTest.confirmed(Data("{}".utf8)) &&
              !GLM54LiveTest.confirmed(Data(#"{"model":"other"}"#.utf8)) &&
              GLM54LiveTest.confirmed(Data(#"{"model":"glm-5.4"}"#.utf8)),
              "the live check needs the response model and stays disabled in replay")
        var locations=StockStory.legend
        locations.shots[0].location=nil
        locations.shots[1].location="山门"
        locations.nameFirstLocation()
        check(locations.shots[0].location==locations.setting && locations.shots[1].location=="山门",
              "the single opening scene name leaves a later location change intact")
        locations.shots[0].location="院内"
        locations.nameFirstLocation()
        check(locations.shots[0].location=="院内","an explicit first-shot conflict is left for validation")
        let prose=try FilmFixture.replay("glm54-summit")
        defer { FilmFixture.reset() }
        guard let text=ChatStoryAction.styledMovie(prose,style:.anime) else { throw DirectorFigure.invalid }
        let env=ProcessInfo.processInfo.environment
        let output=env["ANIMUSE_SUMMIT_ONLY"]=="1" ? env["ANIMUSE_SUMMIT_FRAME"] : nil
        if let output,!output.isEmpty {
            guard !FileManager.default.fileExists(atPath:output) else {
                throw DirectionFailure("请为山站预演指定尚不存在的 SVG 文件")
            }
        }
        let vm=AppModel()
        vm.plannerKind = .cloud
        vm.cloudProvider = .anthropic
        vm.cloudBaseURL=CloudWire.GLM54Messages.address
        vm.cloudModel=CloudWire.GLM54Messages.model
        await vm.runConversationFilm(.init(brief:text),assets:.init(previewOnly:true),protocolClass:FilmFixture.self)
        if let failure=vm.filmAgent.failure { throw DirectionFailure("summit replay: "+failure) }
        let calls=FilmFixture.calls
        check(calls.count==5 && calls[0].contains("Adapt these ordered events") && calls[2].contains("continuity editor") &&
              calls[3].contains("PERSPECTIVE PAINT") && calls[4].contains("FULL HUMAN FIGURE"),
              "only the five recorded GLM messages, with no separate prop or drawing fallback")
        check(vm.filmAgent.steps.contains { $0.contains("挥手 F75→F103") } &&
              vm.filmAgent.steps.contains { $0.contains("接上镜落手 F108→F130") },
              "the conversation pipeline reads back both halves of the greeting")
        check(vm.previews.count>6 && vm.commits==0 && vm.exportTask==nil,"preview only")
        if let output,!output.isEmpty {
            guard let data=try? Data(contentsOf:URL(fileURLWithPath:output)),vm.previews.contains(data) else {
                throw DirectionFailure("指定帧不在山站实测预演的采样中，请检查 ANIMUSE_SUMMIT_INDEX")
            }
        }
    }

    static func runAll() async throws {
        if ProcessInfo.processInfo.environment["ANIMUSE_SUMMIT_ONLY"] == "1" {
            try stationLandmarkChecks()
            try await summitReplayChecks()
            print("PASS GLM summit replay: \(checks) checks")
            return
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_ONLY"] == "1" {
            try turnaroundChecks()
            try await summitReplayChecks()
            try await turnaroundFilmChecks()
            try originalStyleChecks()
            try keyArtChecks()
            print("PASS original key art: \(checks) checks")
            return
        }
        phase("locationPreflight")
        try await locationPreflightChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_LOCATION_PREFLIGHT_ONLY"] == "1" {
            print("PASS location preflight: \(checks) checks")
            return
        }
        phase("fullFramePresence")
        try fullFramePresenceChecks()
        phase("speechCameraAudit")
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
        phase("dialogueTail")
        try await dialogueTailChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_L_CUT_ONLY"] == "1" {
            print("PASS L cuts: \(checks) checks")
            return
        }
        phase("dialogueOverlap")
        try await dialogueOverlapChecks()
        phase("dialogueMix")
        try await dialogueMixChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_ACTION_MATCH_ONLY"] == "1" {
            try await actionMatchChecks()
            print("PASS Action match: \(checks) checks")
            return
        }
        phase("actionMatch")
        try await actionMatchChecks()
        phase("walkMatch")
        try await walkMatchChecks()
        phase("duetWalk")
        try await duetWalkChecks()
        phase("referenceWalk")
        try await referenceWalkChecks()
        phase("propFoley")
        try await propFoleyChecks()
        phase("footstepFoley")
        try await footstepFoleyChecks()
        phase("referenceFootstep")
        try await referenceFootstepChecks()
        phase("ambienceBridge")
        try await ambienceBridgeChecks()
        phase("sceneContinuity")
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
        phase("mandarinTiming")
        try await mandarinTimingChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_MANDARIN_TIMING_ONLY"] == "1" {
            print("PASS Mandarin timing: \(checks) assertions")
            return
        }
        phase("dialogueCoverage")
        try await dialogueCoverageChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_DIALOGUE_COVERAGE_ONLY"] == "1" {
            print("PASS Dialogue coverage: \(checks) assertions")
            return
        }
        phase("drawnVoice")
        try await drawnVoiceChecks()
        phase("drawnTrail")
        try await drawnTrailChecks()
        phase("drawnPupil")
        try await drawnPupilChecks()
        phase("dialoguePerformance")
        try await dialoguePerformanceChecks()
        phase("propContinuity")
        try await propContinuityChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_FILM_CARRY_ONLY"] == "1" {
            print("PASS Film carry: \(checks) assertions")
            return
        }
        phase("authoredShotAlignment")
        try authoredShotAlignmentChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_FILM_DIRECTION_ONLY"] == "1" {
            print("PASS Film direction: \(checks) assertions")
            return
        }
        phase("directorWire")
        await directorWireChecks()
        phase("fullPicture")
        try await fullPictureChecks()
        phase("audioDelivery")
        try await audioDeliveryChecks()
        phase("storySequence")
        try await storySequenceChecks()
        phase("recovery")
        try await recoveryChecks()
        phase("voice")
        try await voiceChecks()
        phase("board")
        try await boardChecks()
        phase("timedVoice")
        try await timedVoiceChecks()
        print("PASS FilmAgent: \(checks) checks · controller, staging, motion, real stereo, recovery, uploaded actor, camera-only reference and simulated provider")
    }

    /// Story-sequence, timing, routing and delivery checks that close the
    /// suite before the recovery, voice, board and timed-voice phases.
    static func storySequenceChecks() async throws {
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
        // The fixture board keeps one shot per authored sentence; per-subject
        // move assignment moved to the model storyboard with 876f645/5c10e5e.
        let board = try StockStory.script(visual.story,actorIDs:[],hasBackdrop:false).board
        let groupStory = "剧情成片：小狐狸挥手。小兔点头。小猫走来。小狐狸和小兔鞠躬。小兔与小猫惊喜。小狐狸看向小兔。"
        let groupBoard = try StockStory.script(groupStory,actorIDs:[],hasBackdrop:false).board
        check(groupBoard.cast.map(\.name) == ["小狐狸","小兔","小猫"],"coordinated cast remains ordered")
        // Formation staging (positions, shared lens) was decided by the
        // removed local generator; staged spacing is now the model's job and
        // is validated by FilmSceneContinuity in the checks below.
        do {
            let script = "剧情成片：小狐狸挥手。小兔点头。小猫鞠躬。小兔特写，惊喜地抬眼。三人一起鞠躬。"
            let directed = try StockStory.script(script,actorIDs:[],hasBackdrop:false)
            let selected = directed.board
            check(selected.shots[1].lens == "中间角色" && selected.shots[3].lens == "中间角色","middle actor gets its own reaction and explicit close-up")
            check(DirectorBoard.focusIndex("中间角色",count:3) == 1 && DirectorBoard.focusIndex("中间角色",count:2) == nil,
                  "focus index requires three actors")
            var invalid = StockStory.legend
            invalid.shots[0].lens = "中间角色"
            check((try? invalid.checked(brief:"武松与猛虎")) == nil,"reject invalid middle close-up instead of silently switching roles")
            let film = try StockStory.compile(selected,brief:script,seconds:12,sources:directed.sources,original:Project())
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
        directed.plannerKind = .cloud
        directed.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[board]); MiMoOfflineProtocol.reset()
        await directed.runConversationFilm(.init(brief:story),protocolClass:FilmFixture.self)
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
        let longBoard = try StockStory.script(longStory,actorIDs:[],hasBackdrop:false).board
        let longMusic = try longBoard.music(60)
        check(FilmAgentStory.length(.init(brief:longStory)) == 60 && longBoard.shots.count == 24 &&
              longMusic.clips.count == 25 && longBoard.cuts(60).last?.upperBound == 1440,"24 shots and full 60 second score")
        check((try? FilmAgentStory.VoicePlan.parse(longStory+"小兔挥手。")) == nil,"reject 25th shot")
        let minute = AppModel()
        minute.plannerKind = .cloud
        minute.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[longBoard]); MiMoOfflineProtocol.reset()
        await minute.runConversationFilm(.init(brief:longStory),protocolClass:FilmFixture.self)
        check(minute.commits == 1 && minute.project.duration == 60 && minute.project.markersList.count == 24 &&
              minute.project.audioArrangement?.clips.count == 25,"minute timeline and mix \(minute.notes)")
        let dialogue = "剧情成片：" + String(repeating:"小兔说：“海风在路上。”",count:12)
        check((try? FilmAgentStory.VoicePlan.parse(dialogue).cues.count) == 12 &&
              (try? FilmAgentStory.VoicePlan.parse(dialogue+"小兔说：“再见。”")) == nil,"12 lines maximum")
        let sequence = "剧情成片：14秒，【海边日落】小狐狸走来。小兔挥手。小狐狸点头。【灯塔湾】两人一起向前走。小狐狸把星星抛给小兔。小兔跳起来。【天台夜景】小兔回望星星。小狐狸挥手。【海边日落】小兔点头。两人一起鞠躬。"
        let movieVM = AppModel()
        movieVM.plannerKind = .cloud
        movieVM.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        let sequenceBoard = try StockStory.script(sequence,actorIDs:[],hasBackdrop:false).board
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_SEQUENCE_EXPORT"], !path.isEmpty {
            if FileManager.default.fileExists(atPath:path), !(try FileManager.default.contentsOfDirectory(atPath:path)).isEmpty {
                throw DirectionFailure("请选择空白样片目录。")
            }
            movieVM.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        FilmFixture.reset(boards:[sequenceBoard]); MiMoOfflineProtocol.reset()
        await movieVM.runConversationFilm(.init(brief:sequence),protocolClass:FilmFixture.self)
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
        let back = try StockStory.script(relay,actorIDs:[],hasBackdrop:false)
        let returned = try StockStory.compile(back.board,brief:relay,seconds:6,sources:back.sources,original:Project())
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
        // The storyboard fixture validates its own board, so a second throw
        // by the earlier receiver is refused there or in the compile. Either
        // way it is never silently reassigned to the previous sender.
        func unavailableFilm() throws -> Project {
            let script = try StockStory.script(unavailable,actorIDs:[],hasBackdrop:false)
            return try StockStory.compile(script.board,brief:unavailable,seconds:6,sources:script.sources,original:Project())
        }
        check((try? unavailableFilm()) == nil,"no silent reassignment to previous sender")
        check(multi.audioArrangement?.clips.filter { $0.score?.kind == .surf }.count == 3,"surf beds respect location transitions")
        if movieVM.outputFolder != nil { check(movieVM.filmAgent.outputURL != nil,"end-to-end movie export") }
        print("PASS story sequence: \(multi.layers.count) layers, 10 shots, 3 reusable sets, frame-accurate audio and transfer")
        // Stock actors are gone (5c10e5e): the eye and brow rig is cut from
        // the model's face ink, so this unguided fixture art carries mouths
        // only and the stage says so. Mouths together with the rig are covered
        // by the drawn-acting dialogue film ("可编辑眼眉 2 位").
        check(filmed.layers.filter { $0.tags.contains("film-eyes") }.isEmpty &&
              directed.filmAgent.steps.contains("原画口型 2 位 · 可编辑眼眉 0 位"),
              "dialogue without face ink reports mouths and no expression rig (\(directed.filmAgent.steps.filter { $0.contains("口型") || $0.contains("眼眉") }))")
        let performance = "剧情成片：16秒，【雨夜街道】小狐狸走来。小兔难过地垂眼。小狐狸担心地看向小兔。小狐狸把星星抛给小兔。小兔惊喜地抬眼。小兔开心地眨眼。【天台夜景】镜头向右横移，两人一起走。缓慢推近，小兔闭眼。小兔睁眼微笑。固定机位，两人一起鞠躬。"
        let acting = AppModel()
        acting.plannerKind = .cloud
        acting.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        if let path = ProcessInfo.processInfo.environment["ANIMUSE_PERFORMANCE_EXPORT"], !path.isEmpty {
            if FileManager.default.fileExists(atPath:path), !(try FileManager.default.contentsOfDirectory(atPath:path)).isEmpty {
                throw DirectionFailure("请选择空白样片目录。")
            }
            acting.outputFolder = URL(fileURLWithPath:path,isDirectory:true)
        }
        FilmFixture.reset(boards:[try StockStory.script(performance,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        await acting.runConversationFilm(.init(brief:performance),protocolClass:FilmFixture.self)
        let stage = acting.project
        check(acting.commits == 1 && stage.markersList.count == 10 && (acting.outputFolder == nil || acting.filmAgent.outputURL != nil),"performance delivery \(acting.notes)")
        let t = stage.markersList.map(\.time)+[stage.duration]
        func mid(_ i:Int) -> Double { (t[i]+t[i+1])/2 }
        // Stock actors and their silent expression director are gone
        // (5c10e5e): on drawn actors the eye, brow and expression-mouth rig is
        // cut for a speaking role (covered by the drawn-acting films). A silent
        // performance keeps its scheduled beats, camera moves and weather.
        check([2,5,6,8,9].allSatisfy { shot in acting.filmAgent.steps.contains { $0.hasPrefix("镜 \(shot) · 第 \(shot) 句 · ") } },
              "every expression beat is scheduled on its own shot (\(acting.filmAgent.steps.filter { $0.contains("句 · ") }))")
        check(stage.camera.x.value(at:t[7]-1/24) > stage.camera.x.value(at:t[6])+50,"rightward pan")
        check(stage.camera.zoom.value(at:t[8]-1/24) > stage.camera.zoom.value(at:t[7])+0.2,"push in")
        check(stage.camera.zoom.value(at:mid(9)) == 1,"locked wide")
        // Stock rain layers are gone: weather named by the story now reaches
        // the film as ambience beds, laid only under the shots of that place.
        let beds = (stage.audioArrangement?.clips ?? []).filter { $0.score?.kind == .rain }
        check(!beds.isEmpty && beds.allSatisfy { $0.start < t[6] && $0.start+Double($0.playbackFrames)/48_000 <= t[6]+1e-6 },
              "rain beds gated by location (\(beds.map { "\($0.start)+\(Double($0.playbackFrames)/48_000)" }) until \(t[6]) kinds \((stage.audioArrangement?.clips ?? []).compactMap { $0.score?.kind }.map { String(describing: $0) })")
        let reopened = try ProjectFile.decode(JSONEncoder().encode(stage))
        check(reopened == stage,"performance reopens")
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
            let length = try? FilmAgentStory.checkedLength(.init(brief:brief))
            check(FilmAgentStory.storyBody(brief) == plainStory &&
                  DirectorRequest.routes(brief) && DirectorRequest.routes("Agent：" + brief) &&
                  DirectorRequest.agentFilmBrief("Agent：" + brief) == brief &&
                  voice.story == "剧情成片：" + plainStory &&
                  length == 14,
                  "natural story delivery header \(header.debugDescription) (body \(String(describing: FilmAgentStory.storyBody(brief)?.debugDescription)) routes \(DirectorRequest.routes(brief)) \(DirectorRequest.routes("Agent：" + brief)) agent \(DirectorRequest.agentFilmBrief("Agent：" + brief) == brief) story \(voice.story.debugDescription) length \(String(describing: length)))")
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
            let locked = try timing.apply(StockStory.script(brief,actorIDs:[],hasBackdrop:false).board)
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
        let frameBoard = try StockStory.script(frameBrief,actorIDs:[],hasBackdrop:false).board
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
        vm.plannerKind = .cloud
        vm.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        if let folder = ProcessInfo.processInfo.environment["ANIMUSE_FILM_EXPORT"], !folder.isEmpty {
            vm.outputFolder = URL(fileURLWithPath:folder,isDirectory:true)
        }
        FilmFixture.reset(boards:[try StockStory.script(text,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        var commit:[Bool] = []
        await vm.runConversationFilm(.init(brief:text),assets:.init(finish:{ commit.append($0) }),protocolClass:FilmFixture.self)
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

        let silentBrief = "制作六秒无声动画，机器人和小兔在海边跳起来"
        let silent = AppModel()
        silent.plannerKind = .cloud
        silent.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(silentBrief,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        await silent.runConversationFilm(.init(brief:silentBrief),protocolClass:FilmFixture.self)
        check(silent.commits == 1 && silent.project.audio == nil && silent.optionsUsed?.includeAudio == false,"silent flag \(silent.notes)")
        check(silent.project.layers.contains { $0.name == "机器人 · 头" } && silent.project.layers.contains { $0.name == "小兔 · 头" },"two distinct actors")
        check(silent.filmAgent.outputURL == nil && silent.filmAgent.failure?.contains("已保存") == true,"failed export never claims success")

        let legend = AppModel()
        legend.plannerKind = .cloud
        legend.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[StockStory.legend]); MiMoOfflineProtocol.reset()
        await legend.runConversationFilm(.init(brief:"做6秒武松打虎动画，不要配乐"),protocolClass:FilmFixture.self)
        check(legend.commits == 1 && legend.project.markers?.count == 6 && legend.project.audio == nil,"legend remains available \(legend.notes)")

        let invalid = AppModel(), prior = invalid.project
        await invalid.runConversationFilm(.init(brief:"生成一个熊猫的动画视频"))
        check(invalid.project == prior && invalid.commits == 0,"no substituted hero; the route stops without a film")
        check(invalid.filmAgent.failure != nil && !invalid.filmAgent.isRunning,"recoverable error")

        let blocked = AppModel()
        blocked.isRecording = true
        blocked.plannerKind = .cloud
        blocked.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(text,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        await blocked.runConversationFilm(.init(brief:text),protocolClass:FilmFixture.self)
        check(blocked.commits == 0 && blocked.filmAgent.failure != nil,"recording blocks install")

        let preview = AppModel()
        preview.isPlaying = true
        preview.plannerKind = .cloud
        preview.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        var previews = [Bool]()
        await preview.runConversationFilm(.init(brief:"武松打虎"),assets:.init(previewOnly:true,finish:{ previews.append($0) }),protocolClass:FilmFixture.self)
        check(preview.commits == 0 && preview.optionsUsed == nil && preview.isPlaying && previews == [false],"preview never writes or exports")
        check(preview.previews.count >= 12 && preview.filmAgent.failure == nil,"preview plays real samples \(preview.notes)")

        let stale = AppModel()
        stale.plannerKind = .cloud
        stale.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(text,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        var receipt:[Bool] = []
        await stale.runConversationFilm(.init(brief:text),assets:.init(decorate:{ _,_ in stale.revision += 1; return [] },finish:{ receipt.append($0) }),protocolClass:FilmFixture.self)
        check(stale.commits == 0 && receipt == [false] && stale.optionsUsed == nil,"stale document")

        let cancel = AppModel()
        cancel.plannerKind = .cloud
        cancel.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(text,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        var cancelled:[Bool] = []
        await cancel.runConversationFilm(.init(brief:text),assets:.init(decorate:{ _,_ in cancel.cancelFilmAgent(); return [] },finish:{ cancelled.append($0) }),protocolClass:FilmFixture.self)
        check(cancel.commits == 0 && cancelled == [false] && cancel.filmAgent.failure?.contains("停止") == true,"cancel before save")
        let after = AppModel()
        after.waitForCancel = true
        after.plannerKind = .cloud
        after.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(text,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        let job = Task { await after.runConversationFilm(.init(brief:text),protocolClass:FilmFixture.self) }
        for _ in 0..<500 where after.exportTask == nil && after.filmAgent.failure == nil { try await Task.sleep(nanoseconds:10_000_000) }
        after.cancelFilmAgent()
        await job.value
        check(after.commits == 1 && after.exportTask == nil && after.filmAgent.outputURL == nil && after.filmAgent.failure?.contains("已保存") == true,"cancel after save \(after.notes)")

        let failure = AppModel()
        failure.failureAtSave = true
        failure.plannerKind = .cloud
        failure.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        let narrationBrief = "制作机器人动画，旁白：「一路有光」"
        FilmFixture.reset(boards:[try StockStory.script(narrationBrief,actorIDs:[],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        let folder = ProjectStore.audioDirectory
        let filesBefore = Set(try FileManager.default.contentsOfDirectory(atPath:folder.path))
        await failure.runConversationFilm(.init(brief:narrationBrief),protocolClass:FilmFixture.self)
        let filesAfter = Set(try FileManager.default.contentsOfDirectory(atPath:folder.path))
        check(filesAfter == filesBefore && failure.commits == 0 && failure.optionsUsed == nil && failure.filmAgent.steps.contains("旁白已合成 · 本机语音"),"cancel cleans WAV + voice \(failure.notes)")

        let actor = AppModel()
        let shape = VectorShape(fillHex:"#8ED59A",commands:Shapes.circle(center:Vec2(200,300),r:104))
        let layer = DirectorStage.vector("secret-actor",[shape],4)
        var plate = Project(name:"secret-project")
        plate.layers = [layer]
        let assets = FilmAgentAssets(source:plate,actorIDs:[layer.id])
        let actorBrief = "制作一段6秒无声动画，让我上传的角色走两步"
        actor.plannerKind = .cloud
        actor.cloudBaseURL = "https://example.invalid/board-fixture/v1"
        FilmFixture.reset(boards:[try StockStory.script(actorBrief,actorIDs:[layer.id],hasBackdrop:false).board])
        MiMoOfflineProtocol.reset()
        await actor.runConversationFilm(.init(brief:actorBrief),assets:assets,protocolClass:FilmFixture.self)
        check(actor.commits == 1 && actor.project.layers.contains { $0.name.contains("secret-actor") },"native single-layer actor \(actor.notes)")

        // The camera-only offline scenic path (actor-free backdrop film built
        // on device) was removed with the offline generator (5c10e5e); the
        // cloud backdrop route is covered by the restricted/glide material.
        FilmFixture.reset()
        let cloud = AppModel()
        cloud.plannerKind = .cloud
        await cloud.runConversationFilm(.init(brief:"生成6秒小狐和海獭的动画，静音",requiresModelAPI:true),
                                        assets:assets,protocolClass:FilmFixture.self)
        check(cloud.commits == 1 && cloud.project.name == "小河灯" && cloud.project.markers?.count == 3,"real cloud adapter fixture \(cloud.notes)")
        let cloudKinds = requestKinds(FilmFixture.calls)
        check(cloudKinds == ["board","review","set","drawing"] &&
              cloud.project.layers.contains { $0.name.contains("secret-actor") } && cloud.project.layers.contains { $0.name.contains("海獭 · 近腿") },
              "one staged clone plus one generated character (\(cloudKinds) clone \(cloud.project.layers.contains { $0.name.contains("secret-actor") }) otter \(cloud.project.layers.contains { $0.name.contains("海獭 · 近腿") }) steps \(cloud.filmAgent.steps.suffix(4)))")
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
            let gate = missing.filmAgent.failure?.hasPrefix(DirectorRequest.missingModelAPI) == true ||
                missing.filmAgent.failure?.hasPrefix("原创成片需要在 AI 设置中配置模型 API") == true
            check(FilmFixture.calls.isEmpty && missing.commits == 0 && missing.project == source &&
                  gate && missing.optionsUsed == nil,
                  "explicit Agent cannot fall back to local generation without a configured model")
        }
        let bad = AppModel()
        bad.plannerKind = .cloud
        bad.cloudBaseURL = "https://example.invalid/bad-board"
        await bad.runConversationFilm(.init(brief:"生成武松打虎短片"),protocolClass:FilmFixture.self)
        check(requestKinds(FilmFixture.calls) == ["board","board","board"] && bad.commits == 0 && bad.filmAgent.failure != nil,
              "malformed model JSON: corrected up to the retry budget; no fallback (\(requestKinds(FilmFixture.calls)) failure \(String(describing: bad.filmAgent.failure)))")
        let privateRun = AppModel()
        privateRun.plannerKind = .cloud
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        await privateRun.runConversationFilm(.init(brief:"制作六秒小兔动画，静音",localOnly:true),protocolClass:FilmFixture.self)
        check(FilmFixture.calls.isEmpty && privateRun.commits == 0 &&
              privateRun.filmAgent.failure?.contains("已按仅本机要求停止") == true,
              "local-only request stops before any provider call or upload")
        let offline = AppModel()
        offline.plannerKind = .cloud
        FilmFixture.reset(); MiMoOfflineProtocol.reset()
        await offline.runConversationFilm(.init(brief:"生成六秒小兔动画，不要上传，静音"),protocolClass:FilmFixture.self)
        check(FilmFixture.calls.isEmpty && offline.commits == 0 &&
              offline.filmAgent.failure?.contains("已按仅本机要求停止") == true,
              "explicit privacy request stops before any provider call or upload")
        // The camera-only backdrop route without any cast is gone: every
        // storyboard requires at least one role and the model stages it.
        let missing = AppModel()
        missing.plannerKind = .cloud
        await missing.runConversationFilm(.init(brief:"制作六秒小兔动画"),protocolClass:FilmFixture.self)
        check(requestKinds(FilmFixture.calls) == ["board","board","board"] && missing.commits == 0 && missing.filmAgent.failure != nil,
              "missing requested cast: corrected up to the retry budget, then halt (\(requestKinds(FilmFixture.calls)) failure \(String(describing: missing.filmAgent.failure)))")
    }
}
