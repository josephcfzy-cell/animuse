import Foundation

/// Text-only replies for the injected provider. Share the approved board
/// and location across two independently drawn character tests.
enum TurnaroundFixture {
    static let story="剧情成片：6秒，【雨站】检票员在檐下等车。检票员挥手。检票员放下手。"
    static let look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
        light:"#FFF4CE",accent:"#E2804F",air:"#91ABBF",motif:"雨丝与铜扣")
    static var board:DirectorBoard {
        var b=DirectorBoard(title:"檐下检票员",setting:"雨站",cast:[
            .init(name:"检票员",design:"冷蓝雨衣，暖铜袖扣和立体侧脸")
        ],shots:[
            .init(beat:"检票员在檐下等车",lens:"全景",moves:["静候"],end:[53],weight:1),
            .init(beat:"检票员挥手",lens:"全景",moves:["挥手"],end:[53],weight:1),
            .init(beat:"检票员放下手",lens:"全景",moves:["静候"],end:[53],weight:1)
        ],lockedShotFrames:[48,48,48])
        b.originalLook=look
        return b
    }

    static func setReply(_ name:String) throws -> String {
        let dir=URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("sets")
        return try String(contentsOf:dir.appendingPathComponent(name+".json"),encoding:.utf8)
    }

    static func reply(_ text:String,fullFigure:Bool=false) throws -> String {
        if text.contains("Location: ") {
            return fullFigure && text.contains("PERSPECTIVE PAINT") ? try setReply("platform") : OriginalArtAcceptanceFixture.scenery
        }
        if !text.contains("pieces") {
            return FilmFixture.amendedBoard(String(decoding:try JSONEncoder().encode(board),as:UTF8.self))
        }
        if fullFigure && text.contains("FULL HUMAN FIGURE") {
            return text.contains("threeQuarter") ? quarterReply(.anime) : figureReply(.anime)
        }
        let front=text.contains("true front view"),back=text.contains("true rear view")
        let drawing=try VectorCharacterFixture.drawing(front:front,back:back)
        if text.contains("HUMAN PORTRAIT") || text.contains("approved portrait for this view") {
            return try portraitReply(drawing,style:.anime,inherit:front || back)
        }
        return drawing
    }

    static func figureReply(_ style:DirectorBoard.OriginalLook.Style) -> String {
        let portrait:String
        switch style {
        case .anime:
            portrait = #"{"size":79,"skin":"F9D3BD","hair":"273555","iris":"248EA9","features":[-6,7,4,-1,5,-6,4],"figure":{"cut":"tailored","coat":"324D70","trousers":"263551","accent":"AC3037","metal":"DCA451","build":-4,"stance":6,"hem":-1,"emblem":"star"}}"#
        case .comic:
            portrait = #"{"size":80,"skin":"DDA081","hair":"36314A","iris":"87612A","features":[7,0,5,-1,-8,5,-3],"figure":{"cut":"flight","coat":"803A35","trousers":"2E344A","accent":"24586E","metal":"ECC573","build":7,"stance":-7,"hem":1,"emblem":"leaf"}}"#
        case .ink:
            portrait = #"{"size":81,"skin":"FFE3CD","hair":"182F3F","iris":"207475","features":[-2,5,6,3,9,-4,1],"figure":{"cut":"wrap","coat":"307075","trousers":"283449","accent":"8D2735","metal":"D6AA5F","build":-6,"stance":4,"hem":7,"emblem":"crescent"}}"#
        }
        return #"{"pieces":[{"part":"头","x":0,"y":-416,"portrait":\#(portrait)}]}"#
    }

    static func quarterReply(_ style:DirectorBoard.OriginalLook.Style) -> String {
        let construction:String
        switch style {
        case .anime: construction = #"{"degrees":30,"bridge":-5,"chin":-4,"fringe":"curtain"}"#
        case .comic: construction = #"{"degrees":34,"bridge":8,"chin":9,"fringe":"sweep"}"#
        case .ink: construction = #"{"degrees":24,"bridge":2,"chin":-1,"fringe":"wisps"}"#
        }
        return figureReply(style).replacingOccurrences(of:#""figure":"#,with:#""threeQuarter":\#(construction),"figure":"#)
    }

    // The provider supplies exactly the same portrait and costume for
    // all three styles. No style name or alternate palette in the reply.
    static let pinnedReply=figureReply(.ink).replacingOccurrences(of:#""figure":"#,
        with:#""threeQuarter":{"degrees":28,"bridge":1,"chin":-1,"fringe":"wisps","cheek":5,"midface":4,"volume":4,"hairpin":"E5B54A"},"figure":"#)

    static func portraitReply(_ drawing:String,style:DirectorBoard.OriginalLook.Style,inherit:Bool) throws -> String {
        let doc=try JSONSerialization.jsonObject(with:Data(drawing.utf8)) as? [String:Any]
        guard var pieces=doc?["pieces"] as? [[String:Any]] else { throw DirectionFailure("no pieces") }
        pieces.removeAll { $0["part"] as? String == "头饰" }
        guard let i=pieces.firstIndex(where:{ $0["part"] as? String=="头" }) else { throw DirectionFailure("no head") }
        var head:[String:Any]=["part":"头","x":0,"y":-359]
        if inherit { head["paths"]=[String]() }
        else {
            let parameters:([String],[Int])
            switch style {
            case .anime: parameters=(["F9D3BD","273555","248EA9"],[-6,7,4,-1,5,-6,4])
            case .comic: parameters=(["DDA081","36314A","87612A"],[7,0,5,-1,-8,5,-3])
            case .ink: parameters=(["FFE3CD","182F3F","207475"],[-2,5,6,3,9,-4,1])
            }
            head["portrait"]=["skin":parameters.0[0],"hair":parameters.0[1],"iris":parameters.0[2],
                              "features":parameters.1,"size":102] as [String:Any]
        }
        pieces[i]=head
        return String(decoding:try JSONSerialization.data(withJSONObject:["pieces":pieces]),as:UTF8.self)
    }
}

extension FilmAgentTests {
    static func pressureChecks() throws {
        let names:[DirectorPen.Nib]=[.cel,.marker,.wash]
        let profiles=names.map { $0.stroke(4,2,42,97,110,2,8) }
        check(Set(profiles).count==3,"one centreline gives distinct pressure profiles")
        for nib in names {
            let path=nib.stroke(4,2,42,97,110,2,8)
            let art=DirectorPart("头",0,0,"203044 M "+path+" Z").art
            check(art.pointTopology==[nib == .wash ? "MCCCCCCCCZ" : "MCCCCZ"],"dry brush preserves a single editable contour")
        }
        for peak in [0.25,0.44,0.75] {
            for y in [-110.0,-25,0,68,140] {
                let a=Vec2(-32,-360),b=Vec2(0,y-360),c=Vec2(32,-360)
                let stroke=DirectorPen.ribbon(a,b,c,width:6,peak:peak,lift:0.2)
                let across=stroke[3]-stroke[9]
                let along=(b-a).lerp(c-b,peak)
                check(stroke[0]==a && stroke[6]==c && stroke.last==a &&
                      abs(across.length-6)<1e-7 && abs(across.dot(along))<1e-7,"true width at the pressure maximum")
                for i in [3,9] {
                    let before=stroke[i]-stroke[i-1],after=stroke[i+1]-stroke[i]
                    check(before.normalized.dot(after.normalized)>0.99999,"continuous edges at heavy pressure")
                }
            }
        }
        let prefix="132235 P -40 -415 0 -446 37 -412 4 "
        let fine=try DirectorPen.expand(prefix+"28 1"),heavy=try DirectorPen.expand(prefix+"65 10")
        check(fine != heavy && DirectorPart("",0,0,fine).art.pointTopology==["MCCCCZ"],"model can set pressure and release")
        for bad in ["24 2","30 -1","50 11","76 0","45","65 0 1"] {
            check((try? DirectorPen.expand(prefix+bad))==nil,"bad pen pressure must be corrected")
        }
    }

    static func styledFilmChecks() async throws {
        let prose="屋檐下，旅人回头。她看见了那盏灯。"
        for style in FilmAgentStory.FilmStyle.allCases {
            guard let request=ChatStoryAction.styledMovie(prose,style:style) else { throw DirectorPortrait.invalid }
            let controls=FilmAgentStory.productionControls(request)
            check(controls.story=="小说成片："+prose && controls.style==style && controls.originalArt &&
                  !controls.turnaround && !DirectorVisualConsent.split(request).enabled,"one action preserves the prose and selects the art engine")
        }
        for rejected in ["","仅本机，"+prose,"预演："+prose,prose+"先不导出",
                         prose+"\n"+FilmAgentStory.reuseCastMarker,prose+"\n"+FilmAgentStory.turnaroundMarker,
                         prose+"\n"+DirectorVisualConsent.marker] {
            check(ChatStoryAction.styledMovie(rejected,style:.ink)==nil,"never override draft scope")
        }
        let special=try DirectorPortrait.Request.figureDocument(Data(#"{"custom":true}"#.utf8))
        check(special==nil,"custom silhouette falls back to the complete art request")
        let previous=Data(TurnaroundFixture.figureReply(.ink).utf8)
        let unchanged=try DirectorPortrait.Request.figureDocument(previous)
        check(previous==unchanged,"legacy drawings do not enter shorthand conversion")
        let incomplete=Data(#"{"size":82,"skin":"DEA58D","hair":"172537","iris":"273A31","features":[1,1,1,1,1,1,1]}"#.utf8)
        do {
            _=try DirectorPortrait.Request.figureDocument(incomplete)
            check(false,"incomplete body record must fail")
        } catch is DirectionFailure { check(true,"incomplete body record rejected") }
        let data=Data(try TurnaroundFixture.setReply("glm54-rain").utf8)
        struct Source:Decodable { let brief:String }
        let story=try JSONDecoder().decode(Source.self,from:data)
        guard let text=ChatStoryAction.styledMovie(story.brief,style:.anime) else { throw DirectorPortrait.invalid }
        let vm=AppModel()
        vm.plannerKind = .cloud
        vm.cloudProvider = .anthropic
        vm.cloudBaseURL=CloudWire.GLM54Messages.address
        vm.cloudModel=CloudWire.GLM54Messages.model
        FilmFixture.reset()
        defer { FilmFixture.reset() }
        // URLProtocol returns recorded text only. Stop before media export.
        await vm.runConversationFilm(.init(brief:text),assets:.init(previewOnly:true),protocolClass:FilmFixture.self)
        if let error=vm.filmAgent.failure { throw DirectionFailure("styled story: "+error) }
        let calls=FilmFixture.calls
        check(calls.filter { $0.contains("FULL HUMAN FIGURE") }.count==1 &&
              calls.filter { $0.contains("PERSPECTIVE PAINT") }.count==1,"single model pass each for character and set")
        check(calls.contains { $0.contains("PERSPECTIVE PAINT") && $0.contains("paint.clouds") &&
                                $0.contains("Location: ") && $0.contains("Shots staging here:") &&
                                !$0.contains("No SVG markup") && !$0.contains("OPTIONAL PERSPECTIVE PAINT") &&
                                $0.contains("cumulus") && $0.contains("storm") && $0.contains("veil") && $0.contains("clear") },
              "the location request gives the story director all four sky treatments")
        check(calls.contains { $0.contains("ONE JSON measurement record") && $0.contains("anatomy") && !$0.contains("HUMAN PORTRAIT") &&
                                !$0.contains("arch the upper lid") },"measurement route never asks for path construction")
        check(vm.previews.count>6 && vm.commits==0 && vm.exportTask==nil,"software generates distinct poses before delivery")

        // Give two actors the same uniform. The second request gets only
        // the first silhouette alongside its own role and shared direction.
        struct Storyboard:Decodable { let board:DirectorBoard }
        var board=try JSONDecoder().decode(Storyboard.self,from:data).board
        board.cast[0].design="成年检票员，纯侧脸，长脸细眉，长腿平肩，深蓝合身制服长裤黑靴"
        board.cast.append(.init(name:"站长",design:"年长的站长，圆脸浓眉，束高马尾，身材紧凑，深蓝制服宽松外套长裤黑靴"))
        board.shots=[board.shots[0],board.shots[2],board.shots[4]]
        for i in board.shots.indices {
            board.shots[i].moves.append("静候")
            board.shots[i].end.append(72)
        }
        guard let prompt=ChatStoryAction.styledMovie("6秒，【雨站】检票员和年长的站长穿同款制服，检票员的制服合身，站长的外套宽松。长脸细眉的检票员以纯侧脸入镜，向车窗挥别，圆脸浓眉、束高马尾的站长静静目送。无对白。",
                                                     style:.anime) else { throw DirectorPortrait.invalid }
        FilmFixture.reset(boards:[board])
        let pair=AppModel()
        pair.plannerKind = .cloud
        pair.cloudProvider = .anthropic
        pair.cloudBaseURL=CloudWire.GLM54Messages.address
        pair.cloudModel=CloudWire.GLM54Messages.model
        await pair.runConversationFilm(.init(brief:prompt),assets:.init(previewOnly:true),protocolClass:FilmFixture.self)
        if let failure=pair.filmAgent.failure { throw DirectionFailure("styled cast: "+failure) }
        let figures=FilmFixture.calls.filter { $0.contains("ONE JSON measurement record") }
        guard figures.count==2 else { throw DirectionFailure("expected one drawing per actor, got \(figures.count)") }
        check(FilmFixture.calls.contains { $0.contains("cast[].design") && $0.contains("body silhouette") && $0.contains("explicit age cues") },
              "storyboard request preserves body and face cues")
        check(FilmFixture.calls.contains { $0.contains("cast[].design") && $0.contains("retain that one-eye profile") } &&
              figures[0].contains("纯侧脸") && figures[0].contains("one visible eye") && !figures[1].contains("纯侧脸"),
              "pass a requested strict profile from the novel to the correct actor's measurements")
        check(figures[0].contains("长脸细眉") && !figures[0].contains("Earlier cast silhouettes") &&
              figures[1].contains("圆脸浓眉") && figures[1].contains("束高马尾") && figures[1].contains("longHair") &&
              figures[1].contains("Earlier cast silhouettes") && figures[1].contains("年长") &&
              figures[1].contains("maturity=0") && figures[1].contains("threeQuarter.maturity") &&
              !figures[1].contains("长脸细眉"),"only the second artist gets the previous silhouette measurements")
        check(FilmFixture.calls.contains { $0.contains("strength controls both arm sweep and palm turn") },
              "the story model can time and attenuate a farewell")
        check(FilmFixture.calls.contains { $0.contains("clothing fit separately from body build") } &&
              figures.allSatisfy { $0.contains("figure.ease") } && figures[0].contains("合身制服") &&
              figures[1].contains("宽松外套") && figures[1].contains("ease=-6"),
              "carry fit separately from anatomy through the two costume commissions")
        check(figures.allSatisfy { $0.contains("-10 high nape to -6 low nape") },
              "both actors get the short hair measurements on the text-only route")
        check(pair.commits==0 && pair.exportTask==nil,"cast review stops before delivery")
    }

    // Replay only the model's JSON. The board and set came from one
    // run. The actor was requested separately for the same excerpt.
    static func rainPortraitChecks() throws {
        struct Rain:Decodable {
            let brief:String
            var board:DirectorBoard
            let scene:DirectorScenery
            var actor:DirectorDrawing.Speaking
            let malformedActor:String
        }
        let text=try TurnaroundFixture.setReply("glm54-rain")
        var rain=try JSONDecoder().decode(Rain.self,from:Data(text.utf8))
        rain.board.originalLook?.style = .anime
        let board=rain.board
        guard let request=DirectorPortrait.Request(board,actor:0) else { throw DirectorPortrait.invalid }
        check(request.figureTrial,"standing uniformed lead qualifies for a figure pass")
        var alternate=board
        alternate.cast[0].design+="，面具和斗篷"
        check(DirectorPortrait.Request(alternate,actor:0)?.figureTrial==false,
              "custom silhouettes keep the complete drawing instructions")
        // The second GLM design lacked just the closing brace of the
        // head piece. Require byte preservation everywhere else.
        let raw=rain.malformedActor
        guard let repaired=DirectorDrawing.correctedJSON(Data(raw.utf8)) else { throw DirectorPortrait.invalid }
        check(String(decoding:repaired,as:UTF8.self)==String(raw.dropLast(2))+"}]}",
              "recover a closed portrait without changing a single measurement")
        for reject in [String(raw.dropLast()),raw+raw,raw.replacingOccurrences(of:"tailored",with:"unknown"),
                       raw.replacingOccurrences(of:"portrait",with:"other"),#"{"pieces":[{"part":"头","extra":{}]}"#] {
            check(DirectorDrawing.correctedJSON(Data(reject.utf8))==nil,
                  "never complete a truncated, invalid, unrelated or joined drawing")
        }
        var second=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:repaired)
        try request.apply(to:&second.pieces)
        let revised=try second.checked().parts
        _=try DirectorDrawing.requireOriginalArtQuality(revised)
        try board.requirePerformanceArt(0,parts:revised,checkTurn:true)
        try request.apply(to:&rain.actor.pieces)
        let speech=try rain.actor.checked()
        let parts=speech.parts
        try DirectorDrawing.requireHandDeclarations(rain.actor.pieces,in:parts)
        _=try DirectorDrawing.requireOriginalArtQuality(parts)
        try board.requirePerformanceArt(0,parts:parts,checkTurn:true)
        let scene=rain.scene.settled().scene
        let planes=try scene.layers()
        guard let sky=planes[1].art,var look=board.originalLook else { throw DirectorFigure.invalid }
        for style in DirectorBoard.OriginalLook.Style.allCases {
            look.style=style
            let graded=DirectorScenery.lightSet(planes,look:look,marks:[34])
            guard let clouds=graded[1].art else { throw DirectorFigure.invalid }
            check(clouds.pointTopology==sky.pointTopology && clouds.shapes.count==21,
                  "rain cloud grading preserves the recorded GLM geometry")
            let pigment=clouds.shapes[5..<21]
            switch style {
            case .anime:
                check(clouds.shapes[19].gradient==sky.shapes[19].gradient && clouds.shapes[19].gradient != nil,
                      "cel sky keeps the directional break in the cloud")
            case .comic:
                check(pigment.allSatisfy { $0.gradient==nil && $0.opacity==1 } && clouds.shapes[18].fillHex != sky.shapes[18].fillHex,
                      "graphic sky separates flat light and ink")
            case .ink:
                check(pigment.allSatisfy { $0.gradient?.stops?.count==2 } && clouds.shapes[6].opacity<clouds.shapes[18].opacity,
                      "ink lets more air show through distant clouds")
            }
        }
        var film=try DirectorStage.compile(board,brief:rain.brief,seconds:6,sources:[.drawing(parts)],
                                           original:Project(),originalSets:[board.setting:scene])
        let cuts=board.cuts(6),name=board.cast[0].name
        let target=try FilmAgentStory.prepareSpeaker(name,drawnMouths:speech.poses,in:&film)
        guard let face=parts.first(where:{ $0.joint=="头" }),let model=face.portrait else { throw DirectorPortrait.invalid }
        _=try FilmAgentStory.performDrawing(target,for:0,name:name,guide:speech.guide,cuts:cuts,slots:[],
                                           roles:[:],shots:board.shots,refined:true,measuredHead:face,look:board.originalLook,in:&film)
        let saved=try ProjectFile.decode(JSONEncoder().encode(film))
        let camera=saved.camera
        guard let storm=saved.layers.first(where:{ $0.tags.contains("film-weather:rain") }),
              let drops=storm.pointAnimation,
              let wet=saved.layers.first(where:{ $0.tags.contains("film-weather:shimmer") }),
              let pool=wet.pointAnimation else { throw DirectorPortrait.invalid }
        guard let sky=saved.layers.first(where:{ $0.tags.contains("film-weather:cloudsLeft") }),
              let clouds=sky.pointAnimation else { throw DirectorFigure.invalid }
        check(clouds.keys.count==2 && clouds.positions(at:0) != clouds.positions(at:1),
              "the rainy story bakes a continuous wind across all cuts")
        check(drops.keys.count==144 && drops.keys.allSatisfy(\.hold) && pool.keys.count==48,
              "native rain exposures and interpolated glints survive project decoding")
        check(wet.bounds.minY>810 && wet.art?.shapes.first?.gradient?.isRadial==true,
              "move the reflection below the projected arcade foot")
        check(drops.positions(at:0) != drops.positions(at:1.0/24) &&
              drops.positions(at:0)==drops.positions(at:0.9/24),"one exposure never sweeps a recycled drop back up")
        check(pool.positions(at:0) != pool.positions(at:1) &&
              pool.positions(at:0)?.prefix(13)==pool.positions(at:1)?.prefix(13),"stationary pool under changing glints")
        check(saved.layer(target)?.tags.contains("director:face-phrases:2")==true,"silent reaction carries both mouth gestures")
        guard let phrase=FilmAgentStory.FacePhrase(actor:0,shot:board.shots[1],cut:cuts[1],cue:""),
              let owner=saved.layer(target),let cel=saved.layer(owner.childIDs[0]) else { throw DirectorPortrait.invalid }
        let surprise=try model.speech(at:face.pivot,mood:.surprised,silent:true)
        check(cel.vectorArt(at:saved.frameClock.seconds(phrase.peak))?.shapes==surprise[0] &&
              owner.anim.switchIndex.keys.isEmpty,"silent surprise parts the lips without inventing dialogue")
        guard let head=saved.layers.first(where:{ $0.name=="检票员 · 头" }) else { throw DirectorPortrait.invalid }
        let opening=Pose(project:saved,time:saved.frameClock.seconds(10))
        let shadows=saved.layers.filter { $0.tags.contains("director:cast-of:"+head.id.uuidString) }
        check(shadows.count==1 && opening.effectiveOpacity(shadows[0])>0 &&
              saved.layers.filter { $0.tags.contains("director:paving-reflection") }.count==2,
              "the recorded GLM rain shot keeps the cast silhouette and both reflections through dialogue staging")
        check(head.tags.contains("film-portrait-expression"),"the GLM rain close-up opens the actual jaw on a silent gasp")
        for i in [1,3] {
            let cut=cuts[i]
            let start=camera.zoom.value(at:Double(cut.lowerBound)/24)
            let end=camera.zoom.value(at:Double(cut.upperBound-1)/24)
            check(start>2 && end>start && camera.zoom.value(at:(Double(cut.upperBound)-0.25)/24)==end,
                  "single reaction pushes in and holds up to the cut")
            for frame in cut {
                let pose=Pose(project:saved,time:Double(frame)/24)
                guard let box=EvaluatedFraming.bounds(head.id,pose:pose) else { throw DirectorPortrait.invalid }
                check(box.height*pose.camera.zoom>240 &&
                      DirectorStage.ensembleFits(box,centre:pose.camera.center,zoom:pose.camera.zoom,
                                                 width:1920,height:1080,safeFraction:0.91),
                      "each acting frame keeps the face legible and the whole head in the safe area")
            }
        }
        let timed=try DirectorStage.timedLensNotes(board,brief:rain.brief,seconds:6,in:saved)
        check(timed.count==1 && camera.zoom.value(at:0)==1,"preserve opening wide and explicitly timed push")
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
            let dir=URL(fileURLWithPath:path,isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            for frame in [10,30,34,63] {
                try StandaloneSVG.encode(saved,time:Double(frame)/24).write(to:dir.appendingPathComponent("rain-\(frame).svg"))
            }
        }
    }

    static func stylePortraitChecks() throws {
        var eyes=[[PathCommand]](),nape=[[PathCommand]]()
        let reply=Data(TurnaroundFixture.pinnedReply.utf8)
        for style in DirectorBoard.OriginalLook.Style.allCases {
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            var actor=try JSONDecoder().decode(DirectorDrawing.self,from:reply)
            guard let request=DirectorPortrait.Request(board,actor:0),let look=board.originalLook else {
                throw DirectorPortrait.invalid
            }
            try request.apply(to:&actor.pieces)
            let primary=try actor.parts()
            guard let face=primary.first(where:{ $0.joint=="头" }),let model=face.portrait,
                  let q=model.threeQuarter,let group=face.eyeGroups?.first else { throw DirectorPortrait.invalid }
            let lid=face.art.shapes[group.first].commands
            check(!eyes.contains(lid),"style changes the lid silhouette at fixed measurements")
            eyes.append(lid)
            check(request.instructions.contains("hairpin") && q.hairpin=="E5B54A" && q.volume==4 && q.cheek==5 && q.midface==4,
                  "text controls for cheek, lower face, hair silhouette and pin")
            let original=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(primary))
            var plates=[primary]
            for angle in [DirectorBoard.ActorAngle.front,.back] {
                guard let inherited=DirectorPortrait.Request(board,actor:0,angle:angle,previous:original) else {
                    throw DirectorPortrait.invalid
                }
                var next=DirectorDrawing(pieces:[.init(part:"头",x:0,y:-416,paths:[])])
                try inherited.apply(to:&next.pieces)
                plates.append(try next.parts())
            }
            for (i,plate) in plates.enumerated() {
                guard let part=plate.first(where:{ $0.joint=="头" }),let measured=part.portrait else { throw DirectorPortrait.invalid }
                let pin=part.art.shapes.filter { $0.fillHex.uppercased()=="#E5B54A" }
                check(measured.threeQuarter==q && pin.count>=3 && part.art.shapes.count<=128,
                      "all three plates preserve the ornament and bounded head")
                if i<2 {
                    let angle:DirectorBoard.ActorAngle?=i==1 ? .front : nil
                    let lit=try DirectorDrawing.finishFaceVolume(plate,look:look,angle:angle)
                    _=try DirectorDrawing.requireOriginalArtQuality(lit.parts,angle:angle)
                    check(lit.planes==1,"a pinned updo keeps the visible planes after lighting")
                    check(part.eyeGroups?.map(\.pupil)==[3,3] && (part.hair?.count ?? 0)>=2,
                          "detached locks and pupil travel survive the volume change")
                } else {
                    let outline=part.art.shapes.flatMap(\.commands)
                    check(!nape.contains(outline),"the rear drawing follows the selected hair construction")
                    nape.append(outline)
                }
            }
            let sheet=try DirectorStage.turnaround(name:"渡客",primary:primary,front:plates[1],back:plates[2],
                                                    look:look,allowOverlays:true)
            let saved=try ProjectFile.decode(JSONEncoder().encode(sheet))
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
                let dir=URL(fileURLWithPath:path,isDirectory:true)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                try StandaloneSVG.encode(saved,time:0).write(to:dir.appendingPathComponent(style.rawValue+"渡客.svg"))
            }
            var sleek=model
            sleek.threeQuarter?.volume = -8
            let other=try sleek.head(at:face.pivot,speaking:false)
            check(other.art.bounds.width<face.art.bounds.width && other.art.shapes[group.first]==face.art.shapes[group.first],
                  "hair volume leaves the eye in place")
            var long=model
            long.threeQuarter?.midface = -8
            let closed=try model.speech(at:face.pivot)
            let raised=try long.speech(at:face.pivot)
            check(zip(closed,raised).allSatisfy { VectorArt(shapes:$0).bounds.center.y>VectorArt(shapes:$1).bounds.center.y },
                  "all mouth cels follow the lower face")
            var speaking=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:reply)
            try request.apply(to:&speaking.pieces)
            let talk=try speaking.checked()
            guard let speaker=talk.parts.first(where:{ $0.joint=="头" }) else { throw DirectorPortrait.invalid }
            board.shots[0].moves=["表情"]
            board.shots[0].faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",blink:true)
            try pairedSpeechChecks(talk.parts,head:speaker,mouths:talk.poses,board:board)
        }
    }

    static func fingerBoard() throws -> DirectorBoard {
        let response="""
        {"actor":0,"curves":[
          {"joint":"nearShoulder","phrasing":"fluid","keys":[
            {"at":0,"degrees":0},{"at":36,"degrees":-60},{"at":64,"degrees":-54},{"at":100,"degrees":0}]},
          {"joint":"nearWrist","keys":[
            {"at":0,"degrees":0},{"at":30,"degrees":-14,"fingers":[68,0,95,98,100,0]},
            {"at":46,"degrees":-10},{"at":58,"degrees":-9,"fingers":[68,0,95,98,100,0]},
            {"at":78,"degrees":18,"fingers":[78,0,0,95,98,88]},{"at":100,"degrees":0}]},
          {"joint":"farWrist","keys":[
            {"at":0,"degrees":0},{"at":50,"degrees":0,"fingers":[88,90,95,96,100,0]},{"at":100,"degrees":0}]}]}
        """
        let gesture=try JSONDecoder().decode(DirectorBoard.OriginalPerformance.self,from:Data(response.utf8))
        var board=TurnaroundFixture.board
        board.originalLook?.style = .anime
        board.artDirection="黄昏雨站，冷蓝雨衣和暖金檐灯，雨丝从侧后方落下。"
        board.shots[0].location=board.setting
        board.cast[0].design="成年检票员，长脸细眉，深蓝制服长裤黑靴"
        board.shots[1].moves=["表情"]
        board.shots[1].beat="检票员先伸出食指指向站台，再竖起两根手指，另一只手握拳"
        board.shots[1].originalPerformance=[gesture]
        return board
    }

    static func directedStoryChecks() async throws {
        let board=try fingerBoard()
        let text="6秒，【雨站】检票员在檐下等车。"+board.shots[1].beat+"。检票员放下手。"
        guard let prompt=ChatStoryAction.styledMovie(text,style:.anime) else { throw DirectorFigure.invalid }
        FilmFixture.reset(boards:[board])
        defer { FilmFixture.reset() }
        let vm=AppModel()
        vm.plannerKind = .cloud
        vm.cloudProvider = .anthropic
        vm.cloudBaseURL=CloudWire.GLM54Messages.address
        vm.cloudModel=CloudWire.GLM54Messages.model
        await vm.runConversationFilm(.init(brief:prompt),assets:.init(previewOnly:true),protocolClass:FilmFixture.self)
        if let error=vm.filmAgent.failure { throw DirectionFailure("gesture story: "+error) }
        let notes=vm.filmAgent.steps
        check(FilmFixture.calls.filter { $0.contains("FULL HUMAN FIGURE") }.count==1 &&
              notes.contains { $0.contains("近臂五指表演 · 5") } && notes.contains { $0.contains("远臂五指表演 · 3") },
              "the story route keeps both gestures through the text-only drawing pass")
        check(vm.previews.count>6 && vm.commits==0 && vm.exportTask==nil,"gesture check never delivers media")
    }

    static func directedFingerChecks() throws {
        typealias Perf=DirectorBoard.OriginalPerformance
        let board=try fingerBoard()
        guard let gesture=board.shots[1].originalPerformance?.first else { throw DirectorFigure.invalid }
        let brief=TurnaroundFixture.story.replacingOccurrences(of:"6秒，",with:"")
            .replacingOccurrences(of:"检票员挥手",with:board.shots[1].beat)
        let data=Data(TurnaroundFixture.quarterReply(.anime).utf8)
        var actor=try JSONDecoder().decode(DirectorDrawing.self,from:data)
        guard let request=DirectorPortrait.Request(board,actor:0) else { throw DirectorFigure.invalid }
        try request.apply(to:&actor.pieces)
        let source=try actor.parts()
        let roundTrip=try JSONDecoder().decode(Perf.self,from:JSONEncoder().encode(gesture))
        check(roundTrip==gesture && gesture.valid && !gesture.curves[0].directsFingers &&
              gesture.curves[2].keys.allSatisfy({ $0.degrees==0 }),"legacy shoulder and finger-only wrist coexist")
        check(board.fingerJoints(0)==Set(["近臂","远臂"]) && board.performanceArtInstruction(0).contains("five-digit")
              && DirectorBoard.instructions.contains("fingers"),"director and original artist agree on fingers")
        let earlier=try gesture.revised(.earlier)
        let stronger=try gesture.revised(.armsStronger)
        for changed in [earlier,stronger] {
            check(zip(changed.curves,gesture.curves).allSatisfy { $0.keys.map(\.fingers)==$1.keys.map(\.fingers) },
                  "timing and amplitude repairs preserve all hand shapes")
        }
        let far=gesture.curves[2]
        for invalid in [[0,1,2],[-1,0,0,0,0,0],[0,0,0,0,0,101],[1,2,3,4,5,6,7],[0,0,0,0,0,0]] {
            var keys=far.keys
            keys[1].fingers=invalid
            check(!far.replacingKeys(keys).valid,"invalid or empty finger-only motion rejected")
        }
        var keys=far.keys
        keys[0].fingers=keys[1].fingers
        check(!far.replacingKeys(keys).valid && !Perf.Curve(joint:.head,keys:far.keys).valid,
              "finger keys require a wrist and neutral seams")
        try board.requirePerformanceArt(0,parts:source)
        do {
            try board.requirePerformanceArt(0,parts:source.map { $0.joint=="远臂" ? $0.withFingers(nil) : $0 })
            check(false,"missing far hand slipped through the drawing check")
        } catch is DirectionFailure { check(true,"require every directed hand") }
        try longFingerChecks(board,parts:source)
        let repair=DirectorShotRepair(gestures:[1:[0:.earlier]])
        let film=try DirectorStage.compile(board,brief:brief,seconds:6,sources:[.drawing(source)],original:Project(),
                                           includeScenery:false,shotRepair:repair)
        let saved=try ProjectFile.decode(JSONEncoder().encode(film))
        let notes=try DirectorStage.originalPerformanceNotes(board,in:saved)
        check(notes.filter { $0.contains("五指表演") }.count==2,"both hands accounted for after reopening")
        let cut=board.cuts(6)[1]
        for curve in earlier.curves where curve.directsFingers {
            let label=curve.joint.part
            guard let slot=saved.layers.firstIndex(where:{ $0.tags.contains(LiveCloth.anatomy+label) }),
                  let arm=source.first(where:{ $0.joint==label }),let digits=arm.fingers,
                  let track=saved.layers[slot].pointAnimation,let art=saved.layers[slot].art else { throw DirectorFigure.invalid }
            let points=PointEditing.points(in:art),rest=points.map(\.position)
            guard let fist=DirectorFigure.foldedHand(arm,head:source.first { $0.joint=="头" }?.portrait),
                  let little=digits[4].slots(in:art) else { throw DirectorFigure.invalid }
            let frames=try curve.frames(cut)
            let time=saved.frameClock.seconds(frames[1].frame)
            guard let pose=track.key(at:time) else { throw DirectorFigure.invalid }
            func moved(_ digit:Int,_ key:VectorPointKey) -> Bool {
                guard let slots=digits[digit].slots(in:art) else { return false }
                return points.indices.contains { slots.contains(points[$0].ref.shape) && key.positions[$0].distance(to:rest[$0])>0.05 }
            }
            check(points.indices.filter { little.contains(points[$0].ref.shape) }.allSatisfy {
                pose.positions[$0].distance(to:fist[$0])<1e-6
            },"the saved story drew the folded little finger on both arms")
            let live=VectorPointPose(layer:saved.layers[slot],pose:Pose(project:saved,time:time))?.canvas
            check(live?.isEmpty==false && moved(0,pose) && moved(4,pose),"visible thumb and little finger articulation")
            if curve.joint == .farWrist {
                check(moved(1,pose) && moved(2,pose) && moved(3,pose),"independent far fist at zero wrist rotation")
                continue
            }
            check(!moved(1,pose) && moved(2,pose),"only index stays extended when pointing")
            for f in frames[1].frame...frames[3].frame {
                check(track.positions(at:saved.frameClock.seconds(f))==pose.positions,"pointing holds while the wrist turns")
            }
            guard let pair=track.key(at:saved.frameClock.seconds(frames[4].frame)) else { throw DirectorFigure.invalid }
            check(moved(1,pair) && !moved(2,pair) && moved(3,pair),"spread index, extend middle and fold ring")
            var broken=saved
            broken.layers[slot].pointAnimation?.keys.removeAll { $0.id==pose.id }
            do {
                _=try DirectorStage.originalPerformanceNotes(board,in:broken)
                check(false,"a missing authored pose needs to fail readback")
            } catch is DirectionFailure { check(true,"a surviving layer tag cannot replace a hand pose") }
        }
    }

    static func longFingerChecks(_ board:DirectorBoard,parts:[DirectorPart]) throws {
        var long=board
        long.shots=[board.shots[1]]
        let cut=0..<1440
        var film=Project(name:"手势")
        film.fps=24
        film.duration=60
        let rig=try DirectorStage.install(.drawing(parts),name:"演员",index:0,original:Project(),into:&film)
        guard let curve=long.shots[0].originalPerformance?.first?.curves.first(where:{ $0.joint == .nearWrist }),
              let index=rig.joints["近臂"],let arm=parts.first(where:{ $0.joint=="近臂" }),
              let digits=arm.fingers,let palm=arm.limb?.end,let reflected=arm.lookingLeft().fingers else {
            throw DirectorFigure.invalid
        }
        guard let head=parts.first(where:{ $0.joint=="头" })?.portrait,
              let fist=DirectorFigure.foldedHand(arm,head:head) else { throw DirectorFigure.invalid }
        let clock=film.frameClock,unposed=film.layers[index]
        try DirectorStage.bakeFingers(arm,layer:&film.layers[index],board:long,actor:0,cuts:[cut],owners:[[:]],
                                      carryRun:nil,matches:[:],walks:[],clock:clock,head:head)
        guard let track=film.layers[index].pointAnimation else { throw DirectorFigure.invalid }
        let script=try DirectorStage.FingerScript(curve,cut:cut)
        let points=PointEditing.points(in:arm.art)
        check(track.keys.count*points.count<=240_000 && track.keys.last?.hold==true,"one minute fits the hand budget")
        check(script.stops.allSatisfy { track.key(at:clock.seconds($0.frame)) != nil },"exact keys survive simplification")
        let ranges=digits.compactMap { $0.slots(in:arm.art) }
        guard ranges.count==5 else { throw DirectorFigure.invalid }
        let slots=points.map { point in ranges.firstIndex { $0.contains(point.ref.shape) } }
        var error=0.0
        for frame in cut {
            let hand=script.pose(at:frame)
            guard let baked=track.positions(at:clock.seconds(frame)) else { throw DirectorFigure.invalid }
            for i in slots.indices {
                let point=points[i].position
                guard let digit=slots[i] else {
                    if point != baked[i] { throw DirectorFigure.invalid }
                    continue
                }
                let expected=DirectorStage.fingerPoint(point,index:digit,digits:digits,palm:palm,pose:hand,folded:fist[i])
                error=max(error,expected.distance(to:baked[i]))
                if frame==script.stops[3].frame {
                    let mirror=DirectorStage.fingerPoint(Vec2(-point.x,point.y),index:digit,digits:reflected,
                                                       palm:Vec2(-palm.x,palm.y),pose:hand,
                                                       folded:Vec2(-fist[i].x,fist[i].y))
                    check(mirror.distance(to:Vec2(-expected.x,expected.y))<1e-6,"the mirrored hand retains its anatomy")
                }
            }
        }
        check(error<=0.080001,"bounded finger error at every exposure and every control point")

        // A minute of short cuts used to exceed the arm budget, even
        // when one in three shots was a rest. Exercise the file reader
        // and native playback clock as well as the simplifier.
        let cuts=(0..<24).map { ($0*60)..<(($0+1)*60) }
        let sequence=[board.shots[0],board.shots[1],TurnaroundFixture.board.shots[1]]
        long.shots=cuts.indices.map { sequence[$0%3] }
        film.layers[index]=unposed
        try DirectorStage.bakeFingers(arm,layer:&film.layers[index],board:long,actor:0,cuts:cuts,
                                      owners:try long.propHolders(),carryRun:nil,matches:[:],walks:[],clock:clock,head:head)
        let saved=try ProjectFile.decode(JSONEncoder().encode(film))
        guard let mixed=saved.layers[index].pointAnimation else { throw DirectorFigure.invalid }
        check(mixed.keys.count*points.count<=240_000 && mixed.keys.contains { $0.curveWindow != nil },
              "mixed gestures fit using editable portions of the native easing curves")
        let rest=points.map(\.position)
        // Bake one full-resolution reference wave. The extra depth and
        // nail positions are independent of the five joint rotations.
        var reference=board,full=unposed
        reference.shots=[sequence[2]]
        try DirectorStage.bakeFingers(arm,layer:&full,board:reference,actor:0,cuts:[0..<60],owners:[[:]],
                                      carryRun:nil,matches:[:],walks:[],clock:clock,head:head)
        let tag=DirectorFigure.WristTurn.tag
        guard let exact=full.pointAnimation,exact.keys.count==60,full.tags.contains(tag),
              saved.layers[index].tags.contains(tag) else { throw DirectorFigure.invalid }
        func waveError(_ track:VectorPointAnimation,_ span:Range<Int>) throws -> Double {
            var difference=0.0
            for frame in span {
                guard let pose=track.positions(at:clock.seconds(frame)),
                      let original=exact.positions(at:clock.seconds(frame-span.lowerBound)),
                      pose.count==original.count else { throw DirectorFigure.invalid }
                for (a,b) in zip(pose,original) { difference=max(difference,a.distance(to:b)) }
            }
            return difference
        }
        var mixedError=0.0,waveDrift=0.0
        for (i,span) in cuts.enumerated() {
            let last=mixed.key(at:clock.seconds(span.upperBound-1))
            check(mixed.key(at:clock.seconds(span.lowerBound))?.positions==rest && last?.positions==rest && last?.hold==true,
                  "hand settles at both sides of every cut")
            if i%3==2 {
                waveDrift=max(waveDrift,try waveError(mixed,span))
                continue
            }
            let short=try DirectorStage.FingerScript(curve,cut:span)
            if i%3==1 {
                check(short.stops.allSatisfy { mixed.key(at:clock.seconds($0.frame)) != nil },
                      "every authored finger stop remains explicit next to automatic waves")
            }
            for f in span {
                let pose:DirectorStage.HandPose=i%3==1 ? short.pose(at:f) : .init()
                guard let baked=mixed.positions(at:clock.seconds(f)) else { throw DirectorFigure.invalid }
                for j in slots.indices {
                    guard let digit=slots[j] else { continue }
                    let q=DirectorStage.fingerPoint(rest[j],index:digit,digits:digits,palm:palm,pose:pose,folded:fist[j])
                    mixedError=max(mixedError,q.distance(to:baked[j]))
                }
            }
        }
        check(mixedError<=0.080001,"reopened 24-cut authored hand tracks retain the same point tolerance")
        check(waveDrift<0.32,"automatic waves remain subpixel next to authored signs \(waveDrift)")
        if head.style == .comic {
            long.shots=Array(repeating:sequence[2],count:cuts.count)
            var dense=unposed
            try DirectorStage.bakeFingers(arm,layer:&dense,board:long,actor:0,cuts:cuts,
                                          owners:Array(repeating:[:],count:cuts.count),carryRun:nil,
                                          matches:[:],walks:[],clock:clock,head:head)
            guard let all=dense.pointAnimation,dense.tags.contains(tag) else { throw DirectorFigure.invalid }
            check(all.keys.count*points.count<=240_000,"all 24 waves fit the arm budget")
            var maximum=0.0
            for span in cuts {
                let last=all.key(at:clock.seconds(span.upperBound-1))
                check(last?.hold==true && last?.positions==rest && all.key(at:clock.seconds(span.lowerBound))?.positions==rest,
                      "repeated waves keep exact cut boundaries")
                maximum=max(maximum,try waveError(all,span))
            }
            check(maximum<0.32,"all 1,440 hand exposures track the unsimplified poses \(maximum)")
        }
    }

    /// Exercise the shortest registration length with both extreme partings.
    static func sweepChecks() throws {
        let pivot=Vec2(0,-350)
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let json=Data(TurnaroundFixture.quarterReply(style).utf8)
            let drawing=try JSONDecoder().decode(DirectorDrawing.self,from:json)
            guard var model=drawing.pieces.first?.portrait else { throw DirectorPortrait.invalid }
            model.style=style
            model.size=76
            model.features=Array(model.features.prefix(7))+[0,0,0,3,10]
            model.features[1]=10
            model.features[4]=2
            var look=TurnaroundFixture.look
            look.style=style
            for view in [DirectorPortrait.View.left,.right] {
                model.view=view
                for wave in [-10,10] {
                    model.features[5]=wave
                    for part in [-10,10] {
                        model.features[3]=part
                        for angle in [18,30,42] {
                            model.threeQuarter = .init(degrees:angle,fringe:.sweep,volume:wave,hairWave:wave)
                            let raw=try model.head(at:pivot,speaking:false)
                            guard let face=try model.relit(raw,look:look),
                                  let ink=face.hair?.first(where:{ $0.count==4 && $0.flex==(style == .comic ? 15 : 22) }),
                                  let slots=ink.slots(in:face.art),let eye=face.eyeGroups?.first else {
                                throw DirectionFailure("侧分发束未注册 \(style) \(view) \(wave) \(angle) \(part)")
                            }
                            let shapes=Array(face.art.shapes[slots])
                            let lock=VectorArt(shapes:shapes)
                            let lash=VectorArt(shapes:[face.art.shapes[eye.first]])
                            check(lock.pointTopology==Array(repeating:"MCCZ",count:4) &&
                                  ink.tip.y+1<lash.bounds.minY && shapes[2].gradient?.stops?.count==6,
                                  "light, curl and split respect the upper lid and the four registered strokes")
                            let outline=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[shapes[0]]),tolerance:0.02)
                            check(shapes[1...2].allSatisfy { LiveCloth.polygon($0).allSatisfy(outline) },
                                  "colour and reflection are inset on the same strand \(style) \(view) \(wave) \(angle) \(part)")
                        }
                    }
                }
            }
        }
    }

    /// Check the generated head and the two different uses of its moving
    /// silhouette after decoding. Do not reuse the drawing to pose the test.
    private static func sweepMotionChecks(_ head:DirectorPart,actor:String,in film:Project) throws {
        guard let locks=head.hair,let strand=locks.first(where:{ $0.count==4 && $0.flex==22 }),
              let lash=head.eyeGroups?.first?.first,
              let layer=film.layers.first(where:{ $0.name==actor+" · 头" }),
              let art=layer.art,let track=layer.pointAnimation,
              let shade=film.layers.first(where:{ $0.name==layer.name+" · 发束投影" }),
              let plate=shade.art,let copy=shade.pointAnimation,
              let mask=shade.maskStencils.last,let matte=film.layer(mask.source),
              let solid=matte.art else { throw DirectionFailure("重开后缺少刘海、发束投影或遮片") }
        let start=locks.filter { $0.first<strand.first }.reduce(0) { $0+$1.count }
        guard plate.shapes.count>=start+4 else { throw DirectorPortrait.invalid }
        let group=plate.shapes[start..<(start+4)]
        check(group[start].gradient?.stops?.prefix(2).allSatisfy { $0.hex.hasSuffix("00") }==true &&
              group[start+1].opacity==0 && group[start+2].opacity==0 && group[start+3].gradient != nil &&
              solid.shapes.allSatisfy { $0.gradient==nil && $0.opacity==1 } &&
              mask.operation == .subtract && !matte.visible && matte.pointAnimation==copy,
              "the cap hides the cast root, only the two outside strokes cast, the matte stays opaque")
        let sites=PointEditing.points(in:art)
        let near=sites.indices.filter { sites[$0].ref.shape==lash }
        let outer=sites.indices.filter { sites[$0].ref.shape==strand.first }
        guard let root=outer.first,let tip=outer.first(where:{ sites[$0].position.distance(to:strand.tip)<1e-6 }),
              !near.isEmpty else { throw DirectorPortrait.invalid }
        var reach=0.0
        var dense=track
        dense.keys=[]
        for (i,key) in track.keys.enumerated() {
            dense.keys.append(key)
            if !key.hold,i+1<track.keys.count {
                let t=(key.time+track.keys[i+1].time)*0.5
                guard let points=track.positions(at:t) else { throw DirectorPortrait.invalid }
                dense.keys.append(VectorPointKey(time:t,positions:points,easing:.linear))
            }
        }
        let moving=Set(locks.flatMap { Array($0.first..<($0.first+$0.count)) })
        let indices=sites.indices.filter { moving.contains(sites[$0].ref.shape) }
        var longer=layer
        longer.pointAnimation=dense
        guard let reduced=DirectorStage.lockPlate(locks,head:longer,tint:"#304060")?.pointAnimation else {
            throw DirectionFailure("密集表演轨道丢失发束投影")
        }
        check(dense.keys.count*indices.count>30_000 && reduced.keys.count*indices.count<=30_000 &&
              copy.keys.count==track.keys.count,"only the over-budget shadow copy is thinned")
        for (i,key) in dense.keys.enumerated() {
            let row=key.positions
            reach=max(reach,row[tip].distance(to:strand.tip))
            guard let shadow=copy.positions(at:key.time),let compact=reduced.positions(at:key.time),
                  shadow.count==indices.count,compact.count==indices.count else { throw DirectorPortrait.invalid }
            check(row[root].distance(to:strand.root)<1e-6 && near.allSatisfy { row[$0].y>row[tip].y+1 } &&
                  indices.indices.allSatisfy { j in
                      let p=row[indices[j]]
                      return shadow[j].distance(to:p)<1e-6 && compact[j].distance(to:p)<=0.080001
                  },"lock pinned, lash clear and both shadows registered through key \(i)")
            if key.hold || (i>0 && dense.keys[i-1].hold) {
                check(reduced.keys.contains { $0.time==key.time && $0.hold==key.hold },
                      "both sides of a held pose survive reduction")
            }
        }
        check(reach>0.01,"the new sweep responds to the actor's movement in still air")
    }

    /// Sample the frontmost paint above the hairline. A bright path
    /// hidden under a coil must not count as a change in illumination.
    static func crownLightChecks() throws {
        let pivot=Vec2(0,-350)
        func sample(_ art:VectorArt) throws -> (Vec2)->Int {
            let plates=try art.shapes.reversed().compactMap { shape -> (Rect,(Vec2)->Bool,Int)? in
                let piece=VectorArt(shapes:[shape]),b=piece.bounds
                guard b.minY<pivot.y-54 else { return nil }
                guard let c=DirectorCelPaint.rgb(shape.fillHex) else { throw DirectorPortrait.invalid }
                let value=(21*c[0]+72*c[1]+7*c[2])/100
                return (b,DirectorDrawing.Retouch.paintCoverage(piece,tolerance:0),value)
            }
            return { p in plates.first { $0.0.contains(p) && $0.1(p) }?.2 ?? -1 }
        }
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let data=Data(TurnaroundFixture.quarterReply(style).utf8)
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:data)
            guard var spec=source.pieces.first?.portrait else { throw DirectorPortrait.invalid }
            spec.style=style
            spec.size=80
            var lamp=TurnaroundFixture.look
            lamp.style=style
            for view:DirectorPortrait.View in [.front,.left,.right] {
                spec.view=view
                for (i,length) in [-9,2,9].enumerated() {
                    spec.features[3]=[-6,3,-2][i]
                    spec.features[4]=length
                    let pin=length>7 ? "CF9244" : nil
                    spec.threeQuarter = .init(degrees:35,fringe:[.sweep,.curtain,.wisps][i],hairpin:pin)
                    let rest=try spec.head(at:pivot,speaking:false)
                    lamp.key = .upperLeft
                    guard let a=try spec.relit(rest,look:lamp) else { throw DirectorPortrait.invalid }
                    lamp.key = .upperRight
                    guard let b=try spec.relit(rest,look:lamp) else { throw DirectorPortrait.invalid }
                    check(a.art.shapes.count<=128 && a.art.bounds==b.art.bounds && a.hair==b.hair &&
                          a.eyeGroups==b.eyeGroups,"crown paint preserves the rig and head budget")
                    let left=try sample(a.art),right=try sample(b.art)
                    var west=0,east=0
                    for y in stride(from:20,through:120,by:3) {
                        for x in stride(from:60,through:340,by:3) {
                            let p=pivot+Vec2(Double(x-200),Double(y-400))*0.2
                            let l=left(p),r=right(p)
                            if l<0 || r<0 { continue }
                            if x<200 { west+=l-r } else { east+=r-l }
                        }
                    }
                    check(west>100 && east>100,"visible sheen follows both lamps \(style) \(view) \(length) \(west) \(east)")
                }
            }
        }
        // Dark hair needs a broad connected reflection even after the
        // part moves. Verify the same production proof before and after
        // lighting, including the fringe most likely to split the cap.
        var board=TurnaroundFixture.board
        board.originalLook?.style = .anime
        let json=Data(TurnaroundFixture.quarterReply(.anime).utf8)
        let drawing=try JSONDecoder().decode(DirectorDrawing.self,from:json)
        guard var model=drawing.pieces.first?.portrait,let request=DirectorPortrait.Request(board,actor:0),
              let look=board.originalLook else { throw DirectorPortrait.invalid }
        model.features=Array(model.features.prefix(7))+[2,-4,0,10,-10]
        guard let q=model.threeQuarter else { throw DirectorPortrait.invalid }
        let cases=[(-4,0,q.degrees),(-1,0,q.degrees),(10,-10,q.degrees),(-10,10,q.degrees),
                   (-4,0,21),(-4,0,23),(-4,0,28),(-10,10,24),(-1,0,18),(10,-10,42)]
        for (part,wave,angle) in cases {
            model.features[3]=part
            model.threeQuarter = .init(degrees:angle,bridge:q.bridge,chin:q.chin,fringe:q.fringe,
                                        cheek:q.cheek,midface:q.midface,volume:q.volume,hairpin:q.hairpin,
                                        hairWave:wave,maturity:q.maturity)
            guard let data=try DirectorPortrait.Request.figureDocument(JSONEncoder().encode(model)) else {
                throw DirectorPortrait.invalid
            }
            var actor=try JSONDecoder().decode(DirectorDrawing.self,from:data)
            try request.apply(to:&actor.pieces)
            var parts=try actor.parts()
            _=try DirectorDrawing.requireOriginalArtQuality(parts)
            guard let h=parts.firstIndex(where:{ $0.joint=="头" }),
                  let lit=try parts[h].portrait?.relit(parts[h],look:look) else { throw DirectorPortrait.invalid }
            // The cheek shadow changes contour with the light. The
            // animated eyes, brows and all following hair must stay bound.
            guard let first=parts[h].eyeGroups?.first?.first else { throw DirectorPortrait.invalid }
            let before=parts[h].art.pointTopology,after=lit.art.pointTopology
            check(after.count<=128 && before.count==after.count && before.dropFirst(first)==after.dropFirst(first) &&
                  lit.eyeGroups==parts[h].eyeGroups && lit.hair==parts[h].hair,
                  "relighting preserves the animated eye and hair contours")
            parts[h]=lit
            _=try DirectorDrawing.requireOriginalArtQuality(parts)
        }
    }

    /// Exercise the exposed ends at both extremes of the pen and wind.
    /// Check the closed outline, inset, shading and filament individually.
    static func cutEndChecks(_ source:DirectorPortrait) throws {
        func simple(_ shape:VectorShape) -> Bool {
            let ring=LiveCloth.polygon(shape)
            guard ring.count>=3 else { return false }
            func cross(_ a:Vec2,_ b:Vec2) -> Double { a.x*b.y-a.y*b.x }
            for i in ring.indices {
                let a=ring[i],b=ring[(i+1)%ring.count]
                for j in ring.indices where j>i+1 {
                    let c=ring[j],d=ring[(j+1)%ring.count]
                    if cross(b-a,c-a)*cross(b-a,d-a) < -1e-10 &&
                        cross(d-c,a-c)*cross(d-c,b-c) < -1e-10 { return false }
                }
            }
            return true
        }
        var head=source
        head.view = .front
        for wave in [-10,-5,-1,1,5,10] {
            head.threeQuarter = .init(degrees:30,fringe:.wisps,volume:wave,hairWave:wave)
            for length in [-5,0,7] {
                for wind in [-10,0,10] {
                    head.features[3]=wind
                    head.features[4]=length
                    head.features[5]=wind
                    let art=try head.head(at:Vec2(0,-350),speaking:false).art
                    // Two backing shapes, followed by the seven components
                    // on each side. Inspect both fill and ink at the split.
                    let slots=art.pointTopology
                    check((16...128).contains(slots.count) && [2,3,9,10].allSatisfy {
                        slots[$0].contains("QQCQQQ")
                    },"both temples have separate tips within the portrait budget")
                    check(art.shapes[2..<16].allSatisfy(simple),
                          "no self-crossings at a curled tip \(String(describing:head.style)) \(wave) \(length) \(wind)")
                }
            }
        }
    }

    static func curlChecks() throws {
        try curlMinuteChecks()
        let pivot=Vec2(0,-350)
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let data=Data(TurnaroundFixture.quarterReply(style).utf8)
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            guard let request=DirectorPortrait.Request(board,actor:0),let look=board.originalLook else {
                throw DirectorPortrait.invalid
            }
            var input=try JSONDecoder().decode(DirectorDrawing.self,from:data)
            try request.apply(to:&input.pieces)
            guard var model=input.pieces.first?.portrait,model.threeQuarter != nil else { throw DirectorPortrait.invalid }
            try cutEndChecks(model)
            check(request.instructions.contains("hairWave") &&
                  DirectorPortrait.Request.figureDirections.contains("hairWave"),"both drawing routes accept curl independent of wind")
            for bad in [-11,11] {
                model.threeQuarter?.hairWave=bad
                check((try? model.check())==nil,"reject a hair wave beyond the construction range")
            }
            // A tight turn used to pull the inner curl too far back for
            // the short lock to bind. Test the limiting pose on both sides.
            var turn=model
            turn.size=76
            turn.features[3]=10
            turn.features[4] = -5
            turn.features[5]=10
            turn.threeQuarter = .init(degrees:42,fringe:.wisps,volume:10,hairWave:-10)
            for view:DirectorPortrait.View in [.left,.right] {
                turn.view=view
                let head=try turn.head(at:pivot,speaking:false)
                check(head.hair?.count==3 && head.hair?.contains(where:{ $0.count==4 && $0.flex==26 })==true,
                      "the two short locks and broken fringe stay attached in strong wind")
            }
            // Test the composed frame. The moving contours are above
            // both eyes, so comparing the two eye rigs alone misses occlusion.
            var project=Project()
            project.fps=24
            let body=Layer(name:"人物",kind:.group)
            for facing:DirectorPortrait.View in [.left,.right] {
                model.view=facing
                model.features[4]=4
                model.features[5]=10
                model.threeQuarter?.hairWave=10
                let face=try model.head(at:pivot,speaking:true)
                var layer=DirectorStage.vector("头",face.art.shapes,1)
                let clock=project.frameClock
                try DirectorStage.bakeHair(face,body:body,head:&layer,cuts:[0..<24,24..<48],clock:clock)
                guard let locks=face.hair,let eyes=face.eyeGroups,let track=layer.pointAnimation,
                      let end=eyes.last?.range(in:face.art)?.upperBound else { throw DirectorPortrait.invalid }
                let original=PointEditing.points(in:face.art)
                let base=original.map(\.position)
                check([0,23,24,47].allSatisfy { track.positions(at:clock.seconds($0))==base },
                      "cuts restore the drawn wave without flattening the hair")
                let sockets=eyes.flatMap { group -> [Vec2] in
                    let i=group.first+group.eye-group.pupil
                    let b=VectorArt(shapes:[face.art.shapes[i]]).bounds
                    return [-0.22,0,0.22].map { b.center+Vec2($0*b.width,0) }
                }
                for frame in [0,4,11,17,20,32,40] {
                    guard let art=layer.vectorArt(at:clock.seconds(frame)) else { throw DirectorPortrait.invalid }
                    let top=VectorArt(shapes:Array(art.shapes.dropFirst(end)))
                    let obscures=DirectorDrawing.Retouch.paintCoverage(top,tolerance:0)
                    check(!sockets.contains(where:obscures),"eye centres remain legible after the locks move")
                }
                for lock in locks {
                    guard let rows=lock.slots(in:face.art) else { throw DirectorPortrait.invalid }
                    let ids=original.indices.filter { rows.contains(original[$0].ref.shape) }
                    check(ids.contains { i in track.keys.contains { $0.positions[i].distance(to:base[i])>0.035 } },
                          "the gust reaches each registered lock")
                }
            }
            model.view = .right
            model.features[4]=4
            model.features[5]=0
            model.threeQuarter?.hairWave=10
            let guide=DirectorPortrait.Request.castGuide([model])
            check(guide.contains("hairWave=10") && !guide.contains(model.hair),"cast guide shares the texture but no palette")
            input.pieces[0].portrait=model
            let actor=try input.parts()
            try DirectorDrawing.requireOriginalArtQuality(actor)
            let reopened=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(actor))
            let anchor=try DirectorIdentityAnchor(parts:reopened)
            for angle in [DirectorBoard.ActorAngle.front,.back] {
                guard let next=DirectorPortrait.Request(board,actor:0,angle:angle,previous:reopened) else {
                    throw DirectorPortrait.invalid
                }
                var view=try JSONDecoder().decode(DirectorDrawing.self,from:data)
                try next.apply(to:&view.pieces)
                let drawing=try view.parts()
                try anchor.validateAngle(drawing,against:reopened)
                check(drawing.first(where:{ $0.joint=="头" })?.portrait?.threeQuarter?.hairWave==10,
                      "the angle inherits its silhouette from the saved actor")
            }
            for view:DirectorPortrait.View in [.front,.left,.right,.back] {
                model.view=view
                for length in [-9,-5,5,10] {
                    model.features[4]=length
                    model.threeQuarter?.hairWave=nil
                    let old=try model.head(at:pivot,speaking:false)
                    model.threeQuarter?.hairWave=0
                    let plain=try model.head(at:pivot,speaking:false)
                    check(plain.art==old.art && plain.hair==old.hair,"the zero texture preserves the drawing and rig")
                    model.threeQuarter?.hairWave = -10
                    let tucked=try model.head(at:pivot,speaking:false)
                    model.threeQuarter?.hairWave=10
                    let wave=try model.head(at:pivot,speaking:false)
                    check(wave.art != tucked.art && tucked.art != plain.art,"three different contour constructions")
                    if length>=(-5) {
                        check(wave.art.bounds.width>tucked.art.bounds.width+3,"the crest changes the outer silhouette")
                    }
                    for head in [tucked,wave] {
                        check(head.art.shapes.count<=128 && PointEditing.points(in:head.art).count<=4096,
                              "head remains within the pose and drafting budgets")
                        if length>=(-5) {
                            check((head.hair?.count ?? 0)>=2 && head.hair?.allSatisfy { $0.slots(in:head.art) != nil }==true,
                                  "the tapered strands keep their bindings")
                        }
                        if view != .back {
                            guard let style=head.portrait,let lit=try style.relit(head,look:look) else { throw DirectorPortrait.invalid }
                            check(lit.hair==head.hair && lit.eyeGroups==head.eyeGroups,
                                  "light follows the same curves without shifting the eyes")
                            let eyes=head.eyeGroups ?? [],other=old.eyeGroups ?? []
                            for (a,b) in zip(eyes,other) {
                                guard let x=a.range(in:head.art),let y=b.range(in:old.art) else { throw DirectorPortrait.invalid }
                                check(head.art.shapes[x].elementsEqual(old.art.shapes[y]),"haircut preserves the original eye artwork")
                            }
                        }
                    }
                }
            }
        }
    }

    static func curlMinuteChecks() throws {
        let source=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.quarterReply(.anime).utf8))
        var board=TurnaroundFixture.board
        board.originalLook?.style = .anime
        guard var model=source.pieces.first?.portrait,let look=board.originalLook else { throw DirectorPortrait.invalid }
        model.style = .anime
        model.view = .right
        model.features[4]=6
        model.features[5]=9
        model.threeQuarter?.hairWave=10
        let draft=try model.head(at:Vec2(0,-350),speaking:false)
        guard let face=try model.relit(draft,look:look),let eyes=face.eyeGroups,let locks=face.hair else {
            throw DirectorPortrait.invalid
        }
        var film=Project()
        film.duration=60
        film.fps=24
        let clock=film.frameClock
        let body=Layer(name:"演员",kind:.group)
        var shot=board.shots[0]
        shot.moves=["表情"]
        shot.faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",blink:true)
        let points=PointEditing.points(in:face.art)
        let rest=points.map(\.position)
        let count=rest.count
        let strand=points.indices.filter { i in locks.contains { ($0.first..<($0.first+$0.count)).contains(points[i].ref.shape) } }
        let montage=(0..<16).map { i in (90*i)..<(90*i+90) }
        for cuts in [[0..<1440],[0..<360,360..<900,900..<1440],montage] {
            board.shots=Array(repeating:shot,count:cuts.count)
            var layer=DirectorStage.vector("头",face.art.shapes,1)
            try DirectorStage.bakeHair(face,body:body,head:&layer,cuts:cuts,clock:clock)
            guard let movement=layer.pointAnimation else { throw DirectorPortrait.invalid }
            check(count*movement.keys.count<=240_000,"a minute of curls stays inside the hair budget")
            try DirectorStage.bakeEyes(face,body:body,head:&layer,actor:0,board:board,cuts:cuts,clock:clock)
            film.layers=[layer]
            let saved=try ProjectFile.decode(JSONEncoder().encode(film))
            guard let head=saved.layers.first,let track=head.pointAnimation else { throw DirectorPortrait.invalid }
            check(head.tags.contains(DirectorStage.hairTag) && head.tags.contains(DirectorStage.eyeTag) &&
                  head.tags.contains("film-portrait-expression") &&
                  count*track.keys.count<=360_000,"a minute of expressions and wind survives project reload")
            for span in cuts {
                guard let phrase=FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:span,cue:""),let blink=phrase.blinkFrame,
                      let closed=head.vectorArt(at:clock.seconds(blink)) else { throw DirectorPortrait.invalid }
                let start=track.key(at:clock.seconds(span.lowerBound))
                let end=track.key(at:clock.seconds(span.upperBound-1))
                check(end?.hold==true && strand.allSatisfy { start?.positions[$0]==rest[$0] && end?.positions[$0]==rest[$0] },
                      "the first and last pose of each cut keep their roots and tips")
                for eye in eyes {
                    // Measure the white itself. Curved lashes retain ink on a closed eye.
                    func box(_ art:VectorArt) -> Rect {
                        let white=VectorArt(shapes:[art.shapes[eye.first+1]])
                        return Rect.bounding(points:PointEditing.points(in:white).map(\.position))
                    }
                    let open=box(face.art),shut=box(closed)
                    check(open.height>1 && shut.height<open.height*0.10,"the short blink survives a long held expression")
                }
                for mark in phrase.mouthFrames {
                    check(track.key(at:clock.seconds(mark)) != nil,"preserve mouth beats over long cuts")
                }
            }
            for start in stride(from:0,to:1440,by:120) {
                let burst=track.keys.filter { $0.time>=clock.seconds(start) && $0.time<clock.seconds(start+120) }
                check(burst.contains { key in strand.contains { key.positions[$0].distance(to:rest[$0])>0.10 } },
                      "wind still moves the locks throughout the minute")
            }
        }
    }

    static func templeWindChecks() throws {
        let data=Data(TurnaroundFixture.quarterReply(.anime).utf8)
        let source=try JSONDecoder().decode(DirectorDrawing.self,from:data)
        guard var spec=source.pieces.first?.portrait else { throw DirectorPortrait.invalid }
        spec.style = .anime
        spec.features[4]=5
        spec.figure=nil
        let body=Layer(name:"演员",kind:.group)
        var project=Project()
        project.fps=24
        func pose(_ face:DirectorPart) throws -> Layer {
            var head=DirectorStage.vector("头",face.art.shapes,1)
            try DirectorStage.bakeHair(face,body:body,head:&head,cuts:[0..<24,24..<48],clock:project.frameClock)
            return head
        }
        for view:DirectorPortrait.View in [.right,.left] {
            spec.view=view
            spec.features[5]=0
            let still=try pose(spec.head(at:Vec2(0,-350),speaking:false))
            check(still.pointAnimation==nil,"a stationary actor in still air needs no hair track")
            spec.features[5]=10
            let face=try spec.head(at:Vec2(0,-350),speaking:false)
            let layer=try pose(face)
            guard let locks=face.hair,let track=layer.pointAnimation,track.keys.count==48,
                  let lock=locks.last else { throw DirectorPortrait.invalid }
            try track.validate(for:face.art)
            let points=PointEditing.points(in:face.art)
            let base=points.map(\.position)
            check([0,23,24,47].allSatisfy { track.keys[$0].positions==base } &&
                  track.keys[23].hold && track.keys[47].hold,"reset both arcs at every cut")
            let fixed=points.indices.filter { i in
                !locks.contains { l in
                    let delta=l.tip-l.root
                    return (l.first..<(l.first+l.count)).contains(points[i].ref.shape) &&
                        (base[i]-l.root).dot(delta)>0.15*delta.dot(delta)
                }
            }
            check(track.keys.allSatisfy { k in fixed.allSatisfy { k.positions[$0]==base[$0] } },
                  "roots and unregistered paint stay still")
            let sign = view == .left ? -1.0 : 1.0
            for slot in lock.first..<(lock.first+lock.count) {
                let indices=points.indices.filter { points[$0].ref.shape==slot }
                check(indices.contains { (track.keys[17].positions[$0].x-base[$0].x)*sign>0.04 },
                      "a gust reaches both reflected drawings, including the lock highlight")
            }
            let axis=lock.tip-lock.root
            let middle=lock.root+axis*0.5
            func bent(_ p:Vec2,_ tip:Double) -> Vec2 {
                DirectorStage.bendHair(p,lock:lock,angle:0.16,trailingAngle:tip)
            }
            check(bent(middle,-0.18)==bent(middle,0.16) &&
                  bent(lock.tip,-0.18).distance(to:bent(lock.tip,0.16))>0.2,
                  "the distal bend can trail without displacing the upper arc")
            let joint=lock.root+axis*0.575,step=axis.normalized*0.001
            let incoming=bent(joint,-0.18)-bent(joint-step,-0.18)
            let outgoing=bent(joint+step,-0.18)-bent(joint,-0.18)
            check(incoming.distance(to:outgoing)<1e-6,"tangents agree at the joint")
        }
    }

    static func longHairChecks() throws {
        try crownLightChecks()
        try sweepChecks()
        try templeWindChecks()
        try curlChecks()
        let matrix=ProcessInfo.processInfo.environment["ANIMUSE_PORTRAIT_MATRIX"]=="1"
        hairContactChecks()
        let shapes:[DirectorFigure.LongHair.Shape]=[.loose,.ponytail,.braid]
        for (i,style) in DirectorBoard.OriginalLook.Style.allCases.enumerated() {
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            let record=Data(TurnaroundFixture.quarterReply(style).utf8)
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:record)
            guard let request=DirectorPortrait.Request(board,actor:0),var model=source.pieces.first?.portrait,
                  let figure=model.figure else { throw DirectorFigure.invalid }
            check(figure.longHair==nil && request.instructions.contains("longHair"),"short cuts remain valid")
            model.figure?.longHair = .init(shape:.braid,wave:11)
            do {
                _=try DirectorPortrait.Request.figureDocument(JSONEncoder().encode(model))
                check(false,"reject unsafe hair amplitudes")
            } catch is DirectionFailure { check(true,"bad hair measurements refused") }

            if matrix {
                // Include intermediate winds where a highlight across the
                // knot once split the reflected band on the ink portrait.
                let winds=style == .ink ? Array(-10...10) : [-10,10]
                for wind in winds {
                    var draft=model,coat=figure
                    draft.style=style
                    draft.size=wind<0 ? 76 : 88
                    draft.anatomy = .init(faceWidth:wind,legs:wind,hips:wind)
                    draft.features[5]=wind
                    coat.longHair = .init(shape:.loose,length:wind,volume:wind,wave:wind)
                    draft.figure=coat
                    for view in [DirectorPortrait.View.right,.front] {
                        draft.view=view
                        let parts=try coat.parts(draft,speaking:false)
                        _=try DirectorDrawing.requireOriginalArtQuality(parts,angle:view == .front ? .front : nil)
                        check(!parts.isEmpty,"continuous planes across wind and face width")
                    }
                }
            }

            for shape in matrix ? shapes : [shapes[i]] {
                let styleSpec=DirectorFigure.LongHair(shape:shape,length:6,volume:0,wave:4)
                model.figure?.longHair=styleSpec
                model.features[5]=9
                guard let reply=try DirectorPortrait.Request.figureDocument(JSONEncoder().encode(model)) else { throw DirectorFigure.invalid }
                var actor=try JSONDecoder().decode(DirectorDrawing.self,from:reply)
                try request.apply(to:&actor.pieces)
                let primary=try actor.parts()
                guard let head=primary.first(where:{ $0.joint=="头" }),var spec=head.portrait,
                      let fall=primary.first(where:{ $0.joint=="后发" }) else { throw DirectorFigure.invalid }
                check(fall.art.bounds.height>90 && fall.art.bounds.maxY>head.pivot.y+90 &&
                      fall.art.shapes.contains { $0.gradient != nil },"separate long contours and reflected light")
                let anchor=try DirectorIdentityAnchor(parts:primary)
                try DirectorDrawing.requireOriginalArtQuality(primary)
                spec.view = .left
                check(spec.longHair(at:head.pivot)?.art==fall.lookingLeft().art,"reflect the entire fall and its highlights")
                let reopened=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(primary))
                for angle in [DirectorBoard.ActorAngle.front,.back] {
                    guard let next=DirectorPortrait.Request(board,actor:0,angle:angle,previous:reopened) else { throw DirectorFigure.invalid }
                    var view=DirectorDrawing(pieces:[.init(part:"头",x:0,y:-416,paths:[])])
                    try next.apply(to:&view.pieces)
                    let turned=try view.parts()
                    try anchor.validateAngle(turned,against:primary)
                    try DirectorDrawing.requireOriginalViewIdentity(turned,against:primary,angle:angle)
                    let stack=DirectorPartLayout.dressed(turned,rear:angle == .back).map(\.joint)
                    guard let scalp=stack.firstIndex(of:"头"),let hair=stack.firstIndex(of:"后发") else { throw DirectorFigure.invalid }
                    check(next.source?.figure?.longHair==styleSpec && (hair>scalp)==(angle == .back),
                          "rear hair changes depth without changing the approved cut")
                }
                try hairMotionChecks(primary)
                if matrix && style == .anime && shape == .braid { try hairDurationChecks(primary) }
            }
        }
    }

    static func hairMotionChecks(_ parts:[DirectorPart]) throws {
        var project=Project(name:"束发")
        project.fps=24
        project.duration=1
        let rig=try DirectorStage.install(.drawing(parts),name:"演员",index:0,original:Project(),into:&project)
        guard let i=rig.joints["后发"],let h=rig.joints["头"],var spec=parts.first(where:{ $0.joint=="头" })?.portrait,
              let art=project.layers[i].art else { throw DirectorFigure.invalid }
        check(project.layers[i].order<project.layers[h].order &&
              project.layers[i].boundBoneIDs==project.layers[h].boundBoneIDs,"the fall is driven by the head bone")
        let rest=PointEditing.points(in:art).map(\.position)
        let cuts=[0..<12,12..<24]
        var idle=project
        var calm=spec
        calm.features[5]=0
        idle.camera.x.setKey(time:0,value:60)
        idle.camera.x.setKey(time:0.8,value:380)
        try DirectorStage.bakeDrapes(rig,actor:0,cuts:cuts,in:&idle,portrait:calm)
        check(idle.layers[i].pointAnimation?.keys.allSatisfy { $0.positions==rest }==true,
              "a camera move cannot create wind")
        let wind=DirectorStage.Drape.breeze(spec,time:0.7)
        spec.view = .left
        check(abs(wind)>0.01 && abs(wind+DirectorStage.Drape.breeze(spec,time:0.7))<1e-8,
              "hair pressure follows the local drawing under reflection")
        spec.view = .right
        for frame in [0,4,8,12,16,20,23] {
            DirectorStage.act(rig,"摇头",0,40+Double(frame)*0.5,Double(frame)/24,Double(frame)/24,&project)
        }
        try DirectorStage.bakeDrapes(rig,actor:0,cuts:cuts,in:&project,portrait:spec)
        let saved=try ProjectFile.decode(JSONEncoder().encode(project))
        let notes=try DirectorStage.drapeNotes(in:saved)
        guard let track=saved.layers[i].pointAnimation,track.keys.count==24 else { throw DirectorFigure.invalid }
        check(notes.count==1 && saved.layers[i].art==art && [0,11,12,23].allSatisfy { track.keys[$0].positions==rest },
              "long hair swings, keeps its painted channels, and rests on both sides of a cut")
        let top=art.bounds.minY+art.bounds.height*0.36
        let bottom=art.bounds.maxY-art.bounds.height*0.18
        let roots=rest.indices.filter { rest[$0].y<top }
        let tips=rest.indices.filter { rest[$0].y>bottom }
        check(!roots.isEmpty && track.keys.allSatisfy { key in roots.allSatisfy { key.positions[$0]==rest[$0] } },
              "scalp anchors never slide")
        check(track.keys.contains { key in tips.contains { key.positions[$0].distance(to:rest[$0])>0.05 } },
              "a visible tip responds after the actor moves")
    }

    static func hairDurationChecks(_ parts:[DirectorPart]) throws {
        let cuts=(0..<24).map { ($0*60)..<(($0+1)*60) }
        var film=Project(name:"长发随动")
        film.fps=24
        film.duration=60
        let rig=try DirectorStage.install(.drawing(parts),name:"演员",index:0,original:Project(),into:&film)
        guard let index=rig.joints["后发"],let art=film.layers[index].art,
              let spec=parts.first(where:{ $0.joint=="头" })?.portrait else { throw DirectorFigure.invalid }
        let rest=PointEditing.points(in:art).map(\.position)
        guard let plan=DirectorStage.Drape.sampling(cuts,points:rest.count),plan.step>1 else { throw DirectorFigure.invalid }
        try DirectorStage.bakeDrapes(rig,actor:0,cuts:cuts,in:&film,portrait:spec)
        let saved=try ProjectFile.decode(JSONEncoder().encode(film))
        let notes=try DirectorStage.drapeNotes(in:saved)
        guard let track=saved.layers[index].pointAnimation else { throw DirectorFigure.invalid }
        check(notes.count==1 && track.keys.count==plan.count && track.keys.count*rest.count<=240_000,
              "one minute of wind fits within the original point budget")
        let clock=saved.frameClock
        for cut in cuts {
            let first=track.key(at:clock.seconds(cut.lowerBound))
            let end=track.key(at:clock.seconds(cut.upperBound-1))
            check(first?.positions==rest && end?.positions==rest && end?.hold==true,"preserve both sides of every cut")
        }
        let frame=clock.seconds(7)
        let pose=Pose(project:saved,time:frame)
        let live=VectorPointPose(layer:saved.layers[index],pose:pose)?.canvas
        check(track.key(at:frame)==nil && track.positions(at:frame) != rest && live?.isEmpty==false,
              "intervening exposures evaluate the live drawing between stored samples")
        var broken=saved
        broken.layers[index].pointAnimation?.keys.remove(at:2)
        do {
            _=try DirectorStage.drapeNotes(in:broken)
            check(false,"a missing interior sample must not silently pass")
        } catch is DirectionFailure { check(true,"readback checks the declared cadence") }
    }

    static func hairContactChecks() {
        // The left edge of the notch is the closing edge of the ring.
        // The second ribbon can cross it and emerge on the other side
        // with both end poses disjoint. Test both painter orders.
        let notch=[Vec2(8,40),Vec2(0,40),Vec2(0,0),Vec2(40,0),Vec2(40,40),Vec2(32,40),Vec2(32,8),Vec2(8,8)]
        let tab=[Vec2(14,18),Vec2(22,18),Vec2(22,25),Vec2(14,25)]
        func shape(_ points:[Vec2]) -> VectorShape {
            VectorShape(fillHex:"#203552",commands:[.move(points[0])]+points.dropFirst().map { .line($0) }+[.close])
        }
        let left=shape(tab.map { $0-Vec2(40,0) })
        for reverse in [false,true] {
            let base=VectorArt(shapes:reverse ? [shape(tab),shape(notch)] : [shape(notch),shape(tab)])
            let next=VectorArt(shapes:reverse ? [left,shape(notch)] : [shape(notch),left])
            let gain=LiveCloth.surfaceLimit(base,next,matrix:.identity,obstacles:[])
            check(gain>0 && gain<6.0/40,"swept edge groups catch crossings between exposures")
        }
    }

    static func anatomyChecks() throws {
        for style in DirectorBoard.OriginalLook.Style.allCases {
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            let data=Data(TurnaroundFixture.quarterReply(style).utf8)
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:data)
            guard var model=source.pieces.first?.portrait,let request=DirectorPortrait.Request(board,actor:0) else {
                throw DirectorPortrait.invalid
            }
            check(request.instructions.contains("anatomy") && DirectorPortrait.Request.castGuide([]).isEmpty,
                  "custom drawing prompts also offer facial proportions, without inventing a cast")
            model.anatomy = .init(legs:11)
            do {
                _=try DirectorPortrait.Request.figureDocument(JSONEncoder().encode(model))
                check(false,"reject unsafe proportions in the short request")
            } catch is DirectionFailure { check(DirectorPortrait.Request.castGuide([model]).isEmpty,"ignore invalid references") }

            // Change construction alone. Hold the costume, palette, pose,
            // head size and facial performance constant for both actors.
            func draw(_ k:Int) throws -> (face:Double,eye:Double,mouth:Double,hip:Vec2,shoulder:Double,reach:Double,ankle:Vec2) {
                model.anatomy = .init(faceWidth:k,eyeWidth:k,browWeight:k,mouthWidth:k,legs:k,reach:k,hips:k,shoulderSlope:k)
                guard let reply=try DirectorPortrait.Request.figureDocument(JSONEncoder().encode(model)) else { throw DirectorFigure.invalid }
                var actor=try JSONDecoder().decode(DirectorDrawing.self,from:reply)
                try request.apply(to:&actor.pieces)
                let parts=try actor.parts()
                try DirectorDrawing.requireOriginalArtQuality(parts)
                try DirectorBoard.requirePairLegs(parts)
                try DirectorStage.requireHandshakeArm(true,in:parts)
                try figureWaveChecks(parts,actor:0)
                let reopened=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(parts))
                guard let face=reopened.first(where:{ $0.joint=="头" }),let spec=face.portrait,
                      let eye=face.eyeGroups?.first?.boxes(in:face.art)?.eye,
                      let arm=reopened.first(where:{ $0.joint=="近臂" }),let wrist=arm.limb?.tip,
                      let leg=reopened.first(where:{ $0.joint=="近腿" }),let foot=leg.limb,
                      let toe=foot.end else { throw DirectorFigure.invalid }
                let guide=DirectorPortrait.Request.castGuide([spec])
                check(guide.contains("[\(spec.size), \(spec.features[0]), \(k), \(k),") && !guide.contains(spec.skin) &&
                      !guide.contains(spec.hair),"cast guide carries measurements alone")
                check(spec.anatomy==model.anatomy && abs(toe.y)<0.001 && DirectorPart.fingerArms(reopened)==["近臂","远臂"],
                      "saved body retains construction, planted shoe and both registered hands")
                let anchor=try DirectorIdentityAnchor(parts:parts)
                for angle in [DirectorBoard.ActorAngle.front,.back] {
                    guard let next=DirectorPortrait.Request(board,actor:0,angle:angle,previous:reopened) else { throw DirectorFigure.invalid }
                    var view=DirectorDrawing(pieces:[.init(part:"头",x:0,y:-416,paths:[])])
                    try next.apply(to:&view.pieces)
                    let turned=try view.parts()
                    try anchor.validateAngle(turned,against:parts)
                    try DirectorDrawing.requireOriginalViewIdentity(turned,against:parts,angle:angle)
                    check(turned.first { $0.joint=="头" }?.portrait?.anatomy==model.anatomy,"turn keeps the approved proportions")
                }
                if ProcessInfo.processInfo.environment["ANIMUSE_PORTRAIT_MATRIX"]=="1" {
                    var dialogue=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:reply)
                    try request.apply(to:&dialogue.pieces)
                    let talk=try dialogue.checked()
                    let fit=try DirectorIdentityAnchor.fittingSpeech(talk.parts,mouths:talk.poses,onto:reopened)
                    guard let head=fit.parts.first(where:{ $0.joint=="头" }),head.portrait?.anatomy==model.anatomy else {
                        throw DirectorPortrait.invalid
                    }
                    var acting=board
                    acting.shots[0].faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",blink:true)
                    try pairedSpeechChecks(fit.parts,head:head,mouths:fit.mouths,board:acting)
                }
                let poses=try spec.speech(at:face.pivot)
                return (face.art.bounds.width,eye.width,VectorArt(shapes:poses[0]).bounds.width,
                        leg.pivot,arm.pivot.y,wrist.y-arm.pivot.y,foot.tip)
            }
            let a=try draw(-10),b=try draw(10)
            check(b.face>1.2*a.face && b.eye>1.35*a.eye && b.mouth>1.5*a.mouth,"distinct skull, eye and lip silhouettes")
            check(a.hip.y-b.hip.y>39 && b.hip.x-a.hip.x>3 && b.shoulder-a.shoulder>14 &&
                  b.reach-a.reach>29 && a.ankle==b.ankle,"independent torso, leg and arm lengths leave the boot fixed")
        }
    }

    // Scan the final editable paint. A straight stripe down the nose
    // can satisfy a palette test even though it cuts through the lips.
    static func cheekChecks(_ head:DirectorPart) throws {
        guard let model=head.portrait,model.threeQuarter != nil else { throw DirectorPortrait.invalid }
        let shapes=head.art.shapes
        let unit=Double(model.size)/400
        guard let skin=shapes.indices.first(where:{ i in
            shapes[i].fillHex.uppercased()=="#"+model.skin.uppercased() &&
                VectorArt(shapes:[shapes[i]]).bounds.height>unit*225
        }),skin+1<shapes.count else { throw DirectorPortrait.invalid }
        let shadow=shapes[skin+1]
        let scale=AffineTransform.scale(1/unit,1/unit)*AffineTransform.translation(-head.pivot)
        let outline=VectorArt.transformed(shadow.commands,by:scale)
        guard let ring=HTMExport.flatten(outline).first else { throw DirectorPortrait.invalid }
        func edge(_ h:Double) throws -> Double {
            let y=h-400
            var hits=[Double]()
            for (p,q) in zip(ring,ring.dropFirst()) where (p.y<=y) != (q.y<=y) {
                hits.append(p.x+(q.x-p.x)*(y-p.y)/(q.y-p.y))
            }
            guard let x=hits.max(),hits.count==2 else { throw DirectorPortrait.invalid }
            return x
        }
        let socket=try edge(201),cheek=try edge(238),chin=try edge(281)
        check(socket-cheek>12 && chin>cheek,"shadow bends around the cheek and rejoins the jaw")
        let mouths=try model.speech(at:head.pivot)
        let lips=VectorArt(shapes:mouths.flatMap { $0 }).bounds
        check(head.pivot.x+chin*unit<lips.minX,"cheek light clears all speech cels")
        if model.style == .comic {
            check(shadow.gradient==nil,"graphic ink keeps a single solid plane")
        } else {
            guard let wash=shadow.gradient,let stops=wash.stops,stops.count==5 else { throw DirectorPortrait.invalid }
            check(stops.first?.hex==stops.last?.hex && stops[2].hex != stops[0].hex,
                  "reflected light stays between hairline and jaw")
        }
    }

    static func faceLightChecks(_ model:DirectorPortrait,look:DirectorBoard.OriginalLook) throws {
        guard let figure=model.figure else { throw DirectorPortrait.invalid }
        func value(_ hex:String) throws -> Int {
            guard let rgb=DirectorCelPaint.rgb(hex) else { throw DirectorPortrait.invalid }
            return 2126*rgb[0]+7152*rgb[1]+722*rgb[2]
        }
        for skin in ["F9D3BD","955A36","6E4534","422118","2E1913"] {
            var design=model
            design.skin=skin
            let original=try design.head(at:Vec2(0,-410),speaking:false)
            let skinValue=try value(skin)
            for key in [DirectorBoard.OriginalLook.Key.upperRight,.diffuse] {
                var lamp=look
                lamp.key=key
                guard let head=try design.relit(original,look:lamp),
                      let plate=head.art.shapes.firstIndex(where:{ $0.fillHex=="#"+skin &&
                          VectorArt(shapes:[$0]).bounds.height>Double(design.size)*0.56 }) else { throw DirectorPortrait.invalid }
                let shadow=head.art.shapes[plate+1]
                let dark=try value(shadow.fillHex)
                check(dark<skinValue,"shadow value follows the individual complexion")
                if design.style != .comic {
                    guard let stops=shadow.gradient?.stops,stops.count==5 else { throw DirectorPortrait.invalid }
                    let reflected=try value(stops[2].hex)
                    check(dark<reflected && reflected<skinValue,"bounce stays between light and dark")
                }
            }
        }
        for view:DirectorPortrait.View in [.right,.left,.front] {
            var spec=model
            spec.view=view
            let source=try figure.parts(spec,speaking:false)
            guard let raw=source.first(where:{ $0.joint=="头" }),let eyes=raw.eyeGroups,
                  let skin=raw.art.shapes.firstIndex(where:{ shape in
                      shape.fillHex.uppercased()=="#"+spec.skin.uppercased() &&
                          VectorArt(shapes:[shape]).bounds.height>Double(spec.size)*0.56
                  }),let base=DirectorCelPaint.rgb(spec.skin) else { throw DirectorPortrait.invalid }
            let angle:DirectorBoard.ActorAngle? = view == .front ? .front : nil
            var edges=[Double](),contrast=[Int]()
            for key in [DirectorBoard.OriginalLook.Key.upperLeft,.upperRight,.overhead,.diffuse] {
                var scene=look
                scene.key=key
                let result=try DirectorDrawing.finishFaceVolume(source,look:scene,angle:angle)
                guard let head=result.parts.first(where:{ $0.joint=="头" }),result.planes==1,
                      let shade=DirectorCelPaint.rgb(head.art.shapes[skin+1].fillHex) else { throw DirectorPortrait.invalid }
                check(head.art.shapes[skin]==raw.art.shapes[skin] && head.eyeGroups==eyes &&
                      head.hair==raw.hair && head.portrait==raw.portrait,"lighting keeps facial identity and motion slots")
                contrast.append(zip(base,shade).reduce(0) { $0+abs($1.0-$1.1) })
                for eye in eyes {
                    let i=eye.first+eye.eye-eye.pupil
                    let pupil=VectorArt(shapes:[head.art.shapes[i]]).bounds
                    let glint=VectorArt(shapes:[head.art.shapes[i+2]]).bounds
                    let dx=(glint.center.x-pupil.center.x)/pupil.width
                    let correct=key == .upperLeft ? dx < -0.12 : key == .upperRight ? dx>0.12 : abs(dx)<0.08
                    check(correct,"corneal glints follow the screen lamp after a head turn")
                }
                if key == .upperLeft || key == .upperRight {
                    let paint=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[head.art.shapes[skin+1]]),tolerance:0)
                    let y=head.pivot.y-Double(spec.size)*0.47
                    let xs=(0..<200).map { head.art.bounds.minX+head.art.bounds.width*Double($0)/200 }
                        .filter { paint(Vec2($0,y)) }
                    guard !xs.isEmpty else { throw DirectorPortrait.invalid }
                    edges.append(xs.reduce(0,+)/Double(xs.count))
                }
                let again=try DirectorDrawing.finishFaceVolume(result.parts,look:scene,angle:angle)
                check(again.planes==0,"reopening an already finished face does not stack shadow passes")
                if ProcessInfo.processInfo.environment["ANIMUSE_PORTRAIT_MATRIX"]=="1" {
                    try DirectorDrawing.requireOriginalArtQuality(result.parts,angle:angle)
                }
            }
            check(edges[0]>edges[1] && contrast[3]<contrast[2],"opposite cheek shading and softer diffuse light")
            let locked=try DirectorDrawing.finishFaceVolume(source,look:look,angle:angle,previous:source)
            check(locked.planes==0,"keep previously approved artwork")
            var touched=raw.art
            touched.shapes[skin].fillHex="#B5805E"
            let manual=raw.withArt(touched)
            let protected=try DirectorDrawing.finishFaceVolume([manual],look:look,angle:angle)
            check(protected.planes==0 && protected.parts[0].art==touched,"preserve a hand-painted correction")
        }
    }

    /// Export a fixed-light contact sheet of the native paths so artists
    /// can check overlap, silhouette and graphic weight at the same scale.
    private static func portraitProof(in directory:URL,profile:Bool) throws {
        var doc=Project()
        doc.canvasWidth=1920
        doc.canvasHeight=1080
        let rect=Rect(minX:0,minY:0,maxX:1920,maxY:1080)
        let paper=VectorShape(fillHex:profile ? "#E8E8F1" : "#F1EFEA",commands:Shapes.rect(rect))
        doc.layers.append(DirectorStage.vector("校样",[paper],1))
        let views:[(DirectorPortrait.View,Int?)]=profile ?
            [(.right,nil),(.left,nil),(.right,nil),(.left,nil),(.right,nil),(.left,nil)] :
            [(.front,30),(.right,18),(.right,30),(.right,42),(.back,30)]
        let spacing=1920/views.count
        for (row,style) in DirectorBoard.OriginalLook.Style.allCases.enumerated() {
            let data=Data(TurnaroundFixture.quarterReply(style).utf8)
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:data)
            guard var model=source.pieces.first?.portrait else { throw DirectorPortrait.invalid }
            model.style=style
            model.features[3...5]=[3,-8,0]
            var light=TurnaroundFixture.look
            light.style=style
            light.key = .upperLeft
            for (col,view) in views.enumerated() {
                model.view=view.0
                if profile { model.features[4]=[-10,0,9][col/2] }
                model.threeQuarter=view.1.map {
                    .init(degrees:$0,bridge:1,chin:-2,fringe:.curtain,cheek:1,midface:-1,hairWave:3,maturity:0)
                }
                let draft=try model.head(at:Vec2(0,-362),speaking:false)
                guard let head=try model.relit(draft,look:light) else { throw DirectorPortrait.invalid }
                let centre=head.pivot+Vec2(0,-Double(model.size)/2)
                let scale=(profile ? 270.0 : 299.0)/Double(model.size)
                let cell=Vec2(Double(spacing/2+col*spacing),Double((profile ? 176 : 172)+row*360))
                let map=AffineTransform.translation(cell)*AffineTransform.scale(scale,scale)*AffineTransform.translation(-centre)
                doc.layers.append(DirectorStage.vector("头",head.art.transformed(by:map).shapes,30+col+8*row))
            }
        }
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        try StandaloneSVG.encode(doc,time:0).write(to:directory.appendingPathComponent(profile ? "纯侧脸.svg" : "短发转面.svg"))
    }

    /// Check the exposed contours in the posed drawing, after the hair
    /// and local colours are resolved. An ear hidden under a solid block
    /// of hair must not pass merely because the paths are in the file.
    static func earChecks() throws {
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
            try portraitProof(in:URL(fileURLWithPath:path,isDirectory:true),profile:false)
        }
        let pivot=Vec2(0,-416)
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.quarterReply(style).utf8))
            guard var model=source.pieces.first?.portrait else { throw DirectorPortrait.invalid }
            model.style=style
            model.features[4] = -8
            var light=TurnaroundFixture.look
            light.style=style
            let unit=Double(model.size)/400
            func shells(_ art:VectorArt) -> [Int] {
                let topology=art.pointTopology
                return topology.indices.dropLast().filter { i in
                    guard topology[i]=="MCCQCQZ",topology[i+1]==topology[i] else { return false }
                    let box=VectorArt(shapes:[art.shapes[i]]).bounds
                    return (60...102).contains(box.height/unit) && abs(box.center.x)>unit*75
                }
            }
            for amount in [-10,10] {
                model.anatomy = .init(faceWidth:amount)
                var previous=0.0
                for view:DirectorPortrait.View in [.front,.back,.right,.left] {
                    for angle in view == .right || view == .left ? [18,30,42] : [30] {
                        model.view=view
                        model.threeQuarter = .init(degrees:angle,fringe:.sweep,cheek:amount,volume:amount,hairWave:amount)
                        let original=try model.head(at:pivot,speaking:false)
                        let slots=shells(original.art)
                        let pair=view == .front || view == .back || angle==18
                        check(slots.count==(pair ? 2 : 1),"ear count follows the skull turn \(style) \(view) \(angle)")
                        var pigments=[String]()
                        for key in [DirectorBoard.OriginalLook.Key.upperLeft,.upperRight] {
                            light.key=key
                            let shot:DirectorBoard.ActorAngle?=view == .back ? .back : view == .front ? .front : nil
                            let pass=try DirectorDrawing.finishFaceVolume([original],look:light,angle:shot)
                            guard pass.planes==1,let head=pass.parts.first else { throw DirectorPortrait.invalid }
                            let art=head.art
                            let i=slots.max { a,b in
                                VectorArt(shapes:[art.shapes[a]]).bounds.height<VectorArt(shapes:[art.shapes[b]]).bounds.height
                            }!
                            let shell=VectorArt(shapes:[art.shapes[i]])
                            let box=shell.bounds
                            check(art.shapes[i].commands==original.art.shapes[i].commands &&
                                  art.shapes.count<=128 && PointEditing.points(in:art).count<=4096,
                                  "relighting never moves the rim or exhausts the head budget")
                            pigments.append(art.shapes[i+1].fillHex)
                            if view == .back {
                                func paint(_ y:Double) -> String? {
                                    let point=pivot+Vec2(0,(y-400)*unit)
                                    return art.shapes.last { shape in
                                        DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[shape]),tolerance:0)(point)
                                    }?.fillHex
                                }
                                let nape=paint(345)
                                check(nape != nil && nape==paint(370),"the nape shadow meets the neck without a colour seam")
                            }
                            if key == .upperRight { continue }
                            if view == .right {
                                check(box.minX<0 && box.width>previous,"near rim opens with the turn")
                                previous=box.width
                            } else if view == .left {
                                check(box.minX>0,"attach the ear on the correct side of a mirrored head")
                            }
                            for slot in slots where angle != 18 || slot==i {
                                let area=VectorArt(shapes:[art.shapes[slot]])
                                let rect=area.bounds
                                let inside=DirectorDrawing.Retouch.paintCoverage(area,tolerance:0)
                                let later=VectorArt(shapes:Array(art.shapes.dropFirst(slot+(view == .back ? 3 : 5))))
                                let covered=DirectorDrawing.Retouch.paintCoverage(later,tolerance:0)
                                let seen=(1..<10).contains { row in
                                    (1..<10).contains { col in
                                        let q=rect.center+Vec2(Double(col-5)*rect.width*0.1,Double(row-5)*rect.height*0.1)
                                        return inside(q) && !covered(q)
                                    }
                                }
                                check(seen,"the ear remains exposed \(style) \(view) \(amount) \(angle)")
                            }
                        }
                        check(pigments[0] != pigments[1],"the ear follows the lamp")
                    }
                }
            }
            model.view = .back
            model.features[4] = -10
            let close=try model.head(at:pivot,speaking:false)
            model.features[4] = -6
            let soft=try model.head(at:pivot,speaking:false)
            check(close.art != soft.art && shells(close.art)==shells(soft.art),
                  "the exposed nape responds to length without changing the ears")
            let held=try DirectorDrawing.finishFaceVolume([soft],look:light,angle:.back,previous:[soft])
            var edited=soft.art
            edited.shapes[0].fillHex="#90CAFE"
            let revised=try DirectorDrawing.finishFaceVolume([soft.withArt(edited)],look:light,angle:.back)
            check(held.planes==0 && revised.planes==0 && held.parts.first?.art==soft.art &&
                  revised.parts.first?.art==edited,"preserve approved and retouched back views")
            model.features[4]=2
            let bob=try model.head(at:pivot,speaking:false)
            let kept=try DirectorDrawing.finishFaceVolume([bob],look:light,angle:.back)
            check(kept.planes==0 && kept.parts.first?.art==bob.art,"keep the covered nape intact")
            model.view = .front
            let covered=try model.head(at:pivot,speaking:false)
            check(shells(covered.art).isEmpty,"a closed bob never sprouts a pair of ears over the hair")
        }
    }

    // Isolate age from palette, hairstyle and facial acting. Check
    // the actual outlines in addition to the measurement record.
    static func maturityChecks() throws {
        if ProcessInfo.processInfo.environment["ANIMUSE_PORTRAIT_MATRIX"]=="1" {
            for age in [3,6,10] { try pairedGazeChecks(maturity:age) }
        }
        for style in DirectorBoard.OriginalLook.Style.allCases {
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            board.cast[0].design="年长的检票员，深蓝制服"
            board.shots=[board.shots[0]]
            board.shots[0].moves=["鞠躬"]
            guard let spec=DirectorPortrait.Request(board,actor:0),let look=board.originalLook else { throw DirectorPortrait.invalid }
            check(spec.figureTrial && spec.instructions.contains("threeQuarter.maturity") &&
                  DirectorPortrait.Request.figureDirections.contains("threeQuarter.maturity"),
                  "an adult bow can take the measured route and both routes preserve age cues")
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.quarterReply(style).utf8))
            guard var model=source.pieces.first?.portrait else { throw DirectorPortrait.invalid }
            model.view = .right
            model.style=style
            let pivot=Vec2(0,-416)
            let original=try model.head(at:pivot,speaking:false)
            for value in [-1,11] {
                model.threeQuarter?.maturity=value
                check((try? model.check())==nil && DirectorPortrait.Request.castGuide([model]).isEmpty,
                      "an invalid maturity cannot enter the next cast prompt")
            }
            model.threeQuarter?.maturity=0
            let baseline=try model.head(at:pivot,speaking:false)
            check(baseline.art==original.art && baseline.eyeGroups==original.eyeGroups,
                  "unspecified age and zero retain identical original ink")
            model.threeQuarter?.maturity=9
            var record=model
            record.view=nil
            record.style=nil
            guard let json=try DirectorPortrait.Request.figureDocument(JSONEncoder().encode(record)) else {
                throw DirectorPortrait.invalid
            }
            var drawing=try JSONDecoder().decode(DirectorDrawing.self,from:json)
            try spec.apply(to:&drawing.pieces)
            let primary=try drawing.parts()
            let restored=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(primary))
            guard let saved=restored.first(where:{ $0.joint=="头" }),let eyes=saved.eyeGroups,eyes.count==2,
                  let first=original.eyeGroups?.first?.boxes(in:original.art),
                  let near=eyes[0].boxes(in:saved.art),let far=eyes[1].boxes(in:saved.art) else { throw DirectorPortrait.invalid }
            check(saved.portrait==model && near.eye.width<first.eye.width && near.eye.height<first.eye.height &&
                  far.eye.width<near.eye.width,"a measured elder keeps two projected eyes after save and reopen")
            check(DirectorPortrait.Request.castGuide([model]).contains("maturity=9"),"age follows cast continuity")
            var mirror=model
            mirror.view = .left
            let left=try mirror.head(at:pivot,speaking:false)
            check(left.art==saved.lookingLeft().art,"the cheek planes reverse together with the portrait")
            let speech=try model.head(at:pivot,speaking:true)
            guard let lit=try model.relit(speech,look:look),let jaw=model.jawRig(lit,look:look) else { throw DirectorPortrait.invalid }
            check(!jaw.sites.isEmpty && lit.eyeGroups?.count==2,"mature cheek and chin remain available to dialogue")
            var acting=TurnaroundFixture.board
            acting.originalLook=look
            acting.shots[0].faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",blink:true)
            var talk=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:json)
            try spec.apply(to:&talk.pieces)
            let cels=try talk.checked()
            let fit=try DirectorIdentityAnchor.fittingSpeech(cels.parts,mouths:cels.poses,onto:restored)
            let light=try DirectorDrawing.finishFaceVolume(fit.parts,look:look)
            guard let active=light.parts.first(where:{ $0.joint=="头" }),active.portrait==model else { throw DirectorPortrait.invalid }
            try pairedSpeechChecks(light.parts,head:active,mouths:fit.mouths,board:acting)
            for angle in [DirectorBoard.ActorAngle.front,.back] {
                guard let request=DirectorPortrait.Request(board,actor:0,angle:angle,previous:restored) else { throw DirectorPortrait.invalid }
                var view=DirectorDrawing(pieces:[.init(part:"头",x:0,y:-416,paths:[])])
                try request.apply(to:&view.pieces)
                let parts=try view.parts()
                _=try DirectorDrawing.requireOriginalArtQuality(parts,angle:angle)
                let head=parts.first(where:{ $0.joint=="头" })
                check(head?.portrait?.threeQuarter?.maturity==9 && (head?.eyeGroups?.count ?? 0) == (angle == .front ? 2 : 0),
                      "age travels with approved measurements into each additional view")
            }
            if ProcessInfo.processInfo.environment["ANIMUSE_PORTRAIT_MATRIX"]=="1" {
                for extreme in [-10,10] {
                    model.size=76
                    model.features=Array(repeating:extreme,count:12)
                    model.anatomy = .init(faceWidth:-10,eyeWidth:extreme,browWeight:extreme,mouthWidth:10)
                    for turn in [18,42] {
                        for age in [3,6,10] {
                            model.threeQuarter = .init(degrees:turn,bridge:extreme,chin:-10,fringe:.wisps,
                                cheek:extreme,midface:extreme,volume:extreme,hairpin:extreme>0 ? "DB9957" : nil,
                                hairWave:extreme,maturity:age)
                            for view in [DirectorPortrait.View.right,.front] {
                                model.view=view
                                let part=try model.head(at:pivot,speaking:false)
                                let mouths=try model.speech(at:pivot)
                                let heights=mouths.map { VectorArt(shapes:$0).bounds.height }
                                guard let skin=part.art.shapes.first(where:{
                                    $0.fillHex.uppercased()=="#"+model.skin.uppercased() &&
                                    VectorArt(shapes:[$0]).bounds.height>Double(model.size)*0.56
                                }) else { throw DirectorPortrait.invalid }
                                let inside=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[skin]),tolerance:0)
                                let lips=VectorArt(shapes:mouths.flatMap { $0 })
                                check(PointEditing.points(in:lips).allSatisfy { inside($0.position) },
                                      "age \(age), \(style), \(turn), \(view), \(extreme) keeps the mouth inside the jaw")
                                check(part.eyeGroups?.map(\.pupil)==[3,3] && part.art.shapes.count<=128 &&
                                      PointEditing.points(in:part.art).count<=4096 && heights.count==4 &&
                                      zip(heights,heights.dropFirst()).allSatisfy({ $0<$1 }),
                                      "age \(age), \(style), \(turn), \(view), \(extreme) preserves mouth order and ink limits")
                            }
                        }
                    }
                }
            }
        }
    }

    static func quarterChecks() throws {
        try earChecks()
        try maturityChecks()
        for style in DirectorBoard.OriginalLook.Style.allCases {
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            let reply=TurnaroundFixture.quarterReply(style)
            let data=Data(reply.utf8)
            var actor=try JSONDecoder().decode(DirectorDrawing.self,from:data)
            guard let request=DirectorPortrait.Request(board,actor:0),let look=board.originalLook else {
                throw DirectorPortrait.invalid
            }
            try request.apply(to:&actor.pieces)
            let primary=try actor.parts()
            guard let face=primary.first(where:{ $0.joint=="头" }),var model=face.portrait,
                  let q=model.threeQuarter,let eyes=face.eyeGroups,eyes.count==2,
                  let near=eyes[0].boxes(in:face.art),let far=eyes[1].boxes(in:face.art) else { throw DirectorPortrait.invalid }
            check(request.instructions.contains("threeQuarter") && far.eye.width<near.eye.width &&
                  far.eye.minX>near.eye.maxX && eyes.map(\.pupil)==[3,3],"two projected eyes with independent moving pupils")
            for eye in eyes {
                let slot=eye.first+eye.eye-eye.pupil
                let iris=face.art.shapes[slot+1],glint=face.art.shapes[slot+2]
                guard let ramp=iris.gradient,let stops=ramp.stops,stops.count==8 else { throw DirectorPortrait.invalid }
                check(ramp.isRadial && ramp.start==ramp.end && ramp.start==DirectorPortrait.irisCenter &&
                      stops[2].hex==iris.fillHex && stops[0].hex != stops[2].hex && stops[4].hex != stops[2].hex,
                      "lower reflection follows the curved iris while retaining its base pigment")
                let transition=stops[4].offset-stops[3].offset
                check((transition<0.02)==(style == .comic) && !glint.commands.isEmpty,
                      "hard graphic edge or a soft painted transition and a separate glint")
            }
            try cheekChecks(face)
            try faceLightChecks(model,look:look)
            var reversed=model
            reversed.view = .left
            let mirrored=try reversed.head(at:face.pivot,speaking:false)
            check(mirrored.art==face.lookingLeft().art && mirrored.eyeGroups==eyes,"turn retains lights and eyelids in reverse")
            let reopened=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(primary))
            var views=[[DirectorPart]]()
            for angle in [DirectorBoard.ActorAngle.front,.back] {
                guard let inherit=DirectorPortrait.Request(board,actor:0,angle:angle,previous:reopened) else {
                    throw DirectorPortrait.invalid
                }
                var view=DirectorDrawing(pieces:[.init(part:"头",x:0,y:-416,paths:[])])
                try inherit.apply(to:&view.pieces)
                let parts=try view.parts()
                let head=parts.first { $0.joint=="头" }
                check(head?.portrait?.threeQuarter==q && (head?.eyeGroups?.count ?? 0)==(angle == .front ? 2 : 0),
                      "the saved head controls front and back views")
                if angle == .front,let head { try cheekChecks(head) }
                views.append(parts)
            }
            let sheet=try DirectorStage.turnaround(name:"检票员",primary:primary,front:views[0],
                                                    back:views[1],look:look,allowOverlays:true)
            let saved=try ProjectFile.decode(JSONEncoder().encode(sheet))
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
                let dir=URL(fileURLWithPath:path,isDirectory:true)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                let file=dir.appendingPathComponent(style.rawValue+"斜侧.svg")
                try StandaloneSVG.encode(saved,time:0).write(to:file)
            }
            if style == .anime,let path=ProcessInfo.processInfo.environment["ANIMUSE_SET_EXPORT"] {
                let dir=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("主角")
                var close=board
                close.shots[1].lens="主角"
                let platform=try TurnaroundFixture.setReply("platform")
                var profile=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.figureReply(style).utf8))
                try request.apply(to:&profile.pieces)
                for (name,parts) in [("侧脸",try profile.parts()),("斜侧",primary)] {
                    try exportFigureWave(parts,board:close,into:dir.appendingPathComponent(name),
                                         setting:platform,frames:68..<69)
                }
            }
            var speech=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:data)
            try request.apply(to:&speech.pieces)
            let talk=try speech.checked()
            check(talk.guide==nil && talk.poses.count==4,"paired eyes stay on the head during speech")
            let fitted=try DirectorIdentityAnchor.fittingSpeech(talk.parts,mouths:talk.poses,onto:primary)
            guard let speaking=fitted.parts.first(where:{ $0.joint=="头" }),speaking.eyeGroups?.count==2,
                  speaking.portrait==model else { throw DirectorPortrait.invalid }
            let lit=try DirectorDrawing.finishFaceVolume(fitted.parts,look:look)
            guard let active=lit.parts.first(where:{ $0.joint=="头" }) else { throw DirectorPortrait.invalid }
            check(lit.planes==1 && active.eyeGroups==speaking.eyeGroups,"fitted speech head receives the same key light")
            try pairedSpeechChecks(lit.parts,head:active,mouths:fitted.mouths,board:board)
            if ProcessInfo.processInfo.environment["ANIMUSE_PORTRAIT_MATRIX"]=="1" {
                try quarterMatrix(model)
            }

            for (i,degrees) in [18,30,42].enumerated() {
                model.threeQuarter = .init(degrees:degrees,bridge:i*10-10,chin:10-i*10,fringe:[.wisps,.curtain,.sweep][i])
                for extreme in [-10,10] {
                    model.features=Array(repeating:extreme,count:10)
                    model.size=76
                    let head=try model.head(at:Vec2(0,-416),speaking:false)
                    check(head.eyeGroups?.map(\.pupil)==[3,3] && head.art.shapes.count<=128,
                          "small heads preserve clearance at both limits of the brow and eye controls")
                }
            }
            model.features[4]=7
            model.threeQuarter = .init(degrees:30,hairpin:"FFB442")
            check((try? model.check())==nil,"a pin needs a gathered anchor")
            model.features[4]=8
            for invalid in [DirectorPortrait.ThreeQuarter(degrees:17),.init(degrees:43),
                            .init(degrees:30,bridge:11),.init(degrees:30,chin:-11),
                            .init(degrees:30,cheek:11),.init(degrees:30,midface:-11),
                            .init(degrees:30,volume:11),.init(degrees:30,hairpin:"HHHHHH")] {
                model.threeQuarter=invalid
                check((try? model.check())==nil,"reject unbounded turn or facial measurements")
            }
        }
    }

    static func quarterMatrix(_ source:DirectorPortrait) throws {
        guard let q=source.threeQuarter,let figure=source.figure else { throw DirectorPortrait.invalid }
        let poses:[(DirectorBoard.ActorAngle?,Bool)]=[(nil,false),(nil,true),(.front,false),(.front,true),(.back,false)]
        for degrees in [18,24,30,34,42] {
            // Front and rear views don't depend on the angle of the primary drawing.
            for (angle,talk) in poses where angle==nil || degrees==18 {
                var model=source
                model.threeQuarter = .init(degrees:degrees,bridge:q.bridge,chin:q.chin,fringe:q.fringe)
                if angle == .front { model.view = .front }
                if angle == .back { model.view = .back }
                let parts=try figure.parts(model,speaking:talk)
                _=try DirectorDrawing.requireOriginalArtQuality(parts,angle:angle)
                check(!parts.isEmpty,"full figure passes the original shading and silhouette checks")
            }
        }
        // Cover both endpoints, then vary facial measurements independently of the turn.
        let pivot=Vec2(0,-350)
        for k in 0..<21 {
            var model=source
            let f=(0..<10).map { j in k==0 ? 10 : k==1 ? -10 : (j*3+k*(j+2)*5)%21-10 }
            model.features=f
            model.size=[76,132,80][k%3]
            for (i,degrees) in [18,30,42].enumerated() {
                model.threeQuarter = .init(degrees:degrees,bridge:f[1],chin:f[2],fringe:[.sweep,.wisps,.curtain][(k+i)%3],
                                           cheek:f[2],midface:f[3],volume:f[1],hairpin:f[4]>7 ? "DAB264" : nil)
                for view in [DirectorPortrait.View.right,.front] {
                    model.view=view
                    let head=try model.head(at:pivot,speaking:false)
                    let heights=try model.speech(at:pivot).map { VectorArt(shapes:$0).bounds.height }
                    check(head.art.shapes.count<=128 && head.eyeGroups?.map(\.pupil)==[3,3] &&
                          heights.count==4 && zip(heights,heights.dropFirst()).allSatisfy({ $0<$1 }),
                          "paired gaze and ordered mouths at size \(model.size), turn \(degrees), sample \(k), view \(view)")
                }
            }
        }
        // Short heads leave the least room for a far iris. Include
        // the single-eye profile as well as paired projected eyes.
        for i in 0..<16 {
            var model=source
            let a=i&1==0 ? -10:10,b=i&2==0 ? -10:10,c=i&4==0 ? -10:10,d=i&8==0 ? -10:10
            model.anatomy = .init(faceWidth:a,eyeWidth:b,browWeight:c,mouthWidth:d)
            model.size=76
            model.features=[d,c,b,a,d,d,b,a,c,a]
            for degrees in [0,18,30,42] {
                model.threeQuarter = degrees==0 ? nil : .init(degrees:degrees,bridge:a,chin:b,fringe:.sweep,
                                                              cheek:a,midface:b,volume:c)
                for view in [DirectorPortrait.View.right,.front] {
                    model.view=view
                    let head=try model.head(at:pivot,speaking:false)
                    let heights=try model.speech(at:pivot).map { VectorArt(shapes:$0).bounds.height }
                    let pupils=(degrees==0 && view == .right) ? [3] : [3,3]
                    check(head.eyeGroups?.map(\.pupil)==pupils && heights.count==4 &&
                          zip(heights,heights.dropFirst()).allSatisfy({ $0<$1 }),
                          "movable irises and distinct speech cels at face sample \(i), turn \(degrees), view \(view)")
                }
            }
        }
    }

    /// Measure the white itself. Padded art bounds include the lash,
    /// which is wider on the temple side and differs by pen style.
    static func pairedGazeChecks(maturity:Int?=nil) throws {
        func box(_ art:VectorArt,_ index:Int) -> Rect {
            let shape=VectorArt(shapes:[art.shapes[index]])
            return Rect.bounding(points:PointEditing.points(in:shape).map(\.position))
        }
        func aim(_ art:VectorArt,_ eye:DirectorPart.EyeGroup) -> Double {
            let white=box(art,eye.first+1),iris=box(art,eye.first+2)
            return (iris.center.x-white.center.x)/white.width
        }
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let json=TurnaroundFixture.quarterReply(style)
            let drawing=try JSONDecoder().decode(DirectorDrawing.self,from:Data(json.utf8))
            guard var model=drawing.pieces.first?.portrait else { throw DirectorPortrait.invalid }
            model.style=style
            model.threeQuarter?.maturity=maturity
            model.features += [0,0,0]
            for view in [DirectorPortrait.View.right,.front,.left] {
                model.view=view
                func face(_ direction:Int) throws -> DirectorPart {
                    var pose=model
                    pose.features[9]=direction
                    return try pose.head(at:Vec2(0,-360),speaking:false)
                }
                if style == .comic,view == .front,let figure=model.figure {
                    // A narrow graphic face can lose the connection between
                    // the cheek and jaw as the lids open. Check actual paint.
                    var narrow=model
                    narrow.features=[1,10,-10,1,0,1,0,0,0,10]
                    narrow.size=76
                    narrow.anatomy = .init(faceWidth:-10,eyeWidth:-10)
                    narrow.threeQuarter = .init(degrees:42,fringe:.sweep,maturity:maturity)
                    let raw=try figure.parts(narrow,speaking:false)
                    try DirectorDrawing.requireOriginalArtQuality(raw,angle:.front)
                    var look=TurnaroundFixture.look
                    look.style=style
                    for key in [DirectorBoard.OriginalLook.Key.upperLeft,.upperRight,.overhead,.diffuse] {
                        look.key=key
                        let lit=try DirectorDrawing.finishFaceVolume(raw,look:look,angle:.front)
                        check(lit.planes==1,"graphic jaw retains a connected plane with each lamp")
                        try DirectorDrawing.requireOriginalArtQuality(lit.parts,angle:.front)
                    }
                }
                let back=try face(-10),ahead=try face(10)
                guard let eyes=back.eyeGroups,eyes.count==2,ahead.eyeGroups==eyes else { throw DirectorPortrait.invalid }
                let delta=eyes.map { aim(ahead.art,$0)-aim(back.art,$0) }
                check(delta[0]*(view == .left ? -1 : 1)>0.10 && abs(delta[1]-delta[0])<1e-6,
                      "the two projected whites share a readable, signed gaze range")
                for eye in eyes {
                    let a=box(back.art,eye.first+2),b=box(ahead.art,eye.first+2)
                    check(abs(a.width-b.width)+abs(a.height-b.height)<1e-6,
                          "looking across the frame does not resize the iris")
                }

                // Put the listener across from the original gaze. Test the
                // actor's own facing and an independently mirrored root.
                for sign in [-1.0,1.0] {
                    let head=sign>0 ? ahead : back
                    let target=aim(head.art,eyes[0])>0 ? -1.0 : 1.0
                    var board=TurnaroundFixture.board
                    board.originalLook?.style=style
                    board.shots[0].moves=["表情","静候"]
                    board.shots[0].end=[50,50+Int(25*target*sign)]
                    board.shots[0].faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",toward:1,blink:true)
                    var body=Layer(name:"角色",kind:.group)
                    body.anim.scaleX=Track(defaultValue:sign)
                    var layer=DirectorStage.vector("头",head.art.shapes,1)
                    let clock=Project().frameClock,cuts=[0..<48,48..<96,96..<144]
                    try DirectorStage.bakeEyes(head,body:body,head:&layer,actor:0,board:board,cuts:cuts,clock:clock)
                    guard let phrase=FilmAgentStory.FacePhrase(actor:0,shot:board.shots[0],cut:cuts[0],cue:""),
                          let blink=phrase.blinkFrame,let track=layer.pointAnimation else { throw DirectorPortrait.invalid }
                    for frame in [phrase.peak,phrase.settle] {
                        guard let art=layer.vectorArt(at:clock.seconds(frame)) else { throw DirectorPortrait.invalid }
                        let offsets=eyes.map { aim(art,$0)-aim(head.art,$0) }
                        check(abs(offsets[0]-offsets[1])<1e-6 && eyes.allSatisfy { aim(art,$0)*target>0.025 },
                              "both eyes reacquire the partner before and after a blink")
                    }
                    for half in [-3,-1,1,3] {
                        let time=clock.seconds(blink)+Double(half)*0.5*clock.seconds(1)
                        guard let ink=track.positions(at:time),let art=head.art.replacingPositions(ink) else { throw DirectorPortrait.invalid }
                        for eye in eyes {
                            let white=VectorArt(shapes:[art.shapes[eye.first+1]])
                            let visible=DirectorDrawing.Retouch.paintCoverage(white,tolerance:0)
                            let pupils=VectorArt(shapes:Array(art.shapes[(eye.first+2)..<(eye.first+5)]))
                            check(PointEditing.points(in:pupils).allSatisfy { visible($0.position) },
                                  "all iris handles including catchlights stay inside an interpolated blink")
                        }
                    }
                }
            }
        }
    }

    static func pairedSpeechChecks(_ parts:[DirectorPart],head:DirectorPart,mouths:[[VectorShape]],board:DirectorBoard) throws {
        var p=Project(name:"双眼对白")
        p.duration=6
        p.fps=24
        let rig=try DirectorStage.install(.drawing(parts),name:"检票员",index:0,original:Project(),into:&p)
        guard let index=rig.joints["头"] else { throw DirectorPortrait.invalid }
        let body=p.layers[rig.base],cuts=[0..<48,48..<96,96..<144],clock=p.frameClock
        try DirectorStage.bakeHair(head,body:body,head:&p.layers[index],cuts:cuts,clock:clock)
        try DirectorStage.bakeEyes(head,body:body,head:&p.layers[index],actor:0,board:board,cuts:cuts,clock:clock)
        let drawn=p.layers[index]
        guard let track=drawn.pointAnimation,drawn.tags.contains("director:eyes:2") else { throw DirectorPortrait.invalid }
        let target=try FilmAgentStory.prepareSpeaker("检票员",drawnMouths:mouths,in:&p)
        _=try FilmAgentStory.performDrawing(target,for:0,name:"检票员",guide:nil,cuts:cuts,
            slots:[.init(frames:48..<96,actor:"检票员",text:"再见。")],roles:[0:0],shots:board.shots,refined:true,
            measuredHead:head,in:&p)
        try FilmAgentStory.applySpeech([0,1,2,3,2,1,0],target:target,startFrame:55,to:&p)
        let film=try ProjectFile.decode(JSONEncoder().encode(p))
        guard let saved=film.layer(drawn.id),let mouth=film.layer(target),let groups=head.eyeGroups,
              let keys=saved.pointAnimation?.keys else { throw DirectorPortrait.invalid }
        check(keys.map(\.positions)==track.keys.map(\.positions) && saved.art==head.art,
              "dialogue switch leaves both eyelid tracks and hair intact")
        let points=PointEditing.points(in:head.art)
        for eye in groups {
            let pupil=eye.first+eye.eye-eye.pupil
            let moved=points.indices.filter { points[$0].ref.shape==pupil }.contains { i in
                keys.contains { ($0.positions[i]-points[i].position).length>0.001 }
            }
            check(moved,"each projected iris participates in the shot")
        }
        if board.shots[0].faceBeat?.blink==true {
            guard let frame=FilmAgentStory.FacePhrase(actor:0,shot:board.shots[0],cut:cuts[0],cue:"")?.blinkFrame,
                  let closed=track.positions(at:clock.seconds(frame)),
                  let end=track.positions(at:clock.seconds(cuts[0].upperBound-1)) else { throw DirectorPortrait.invalid }
            for group in groups {
                guard let (box,_)=group.boxes(in:head.art) else { throw DirectorPortrait.invalid }
                let lid=points.indices.filter { points[$0].ref.shape==group.first }
                let fills=points.indices.filter { (group.first+1..<group.first+group.eye).contains(points[$0].ref.shape) }
                let upper=points.indices.filter { points[$0].ref.shape==group.first-2 }
                let lower=points.indices.filter { points[$0].ref.shape==group.first-1 }
                check(upper.contains { closed[$0].y>points[$0].position.y+0.01 } &&
                      lower.contains { closed[$0].y<points[$0].position.y-0.01 },
                      "skin folds follow both lids into the blink")
                check((upper+lower).allSatisfy { end[$0]==points[$0].position },"skin resets with the eyes")
                let ys=lid.map { closed[$0].y }
                check((ys.max() ?? 0)-(ys.min() ?? 0)>box.height*0.15,
                      "closed lash keeps brush weight and curvature")
                check(!fills.isEmpty && fills.allSatisfy { abs(closed[$0].y-closed[fills[0]].y)<0.00001 },
                      "no visible eye white, glint or iris in the closed frame")
                check((lid+fills).allSatisfy { end[$0].distance(to:points[$0].position)<0.00001 },
                      "eyes return to the drawing at the cut")
            }
        }
        let pose=Pose(project:film,time:clock.seconds(58))
        check(pose.activeSwitchChild(mouth)?.id==mouth.childIDs[3],"open mouth survives paired-eye performance")
    }

    static func bootReflectionChecks() throws {
        let text=try TurnaroundFixture.setReply("platform")
        let rain=try JSONDecoder().decode(DirectorScenery.self,from:Data(text.utf8)).settled().scene
        let wet=try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(rain)).settled().scene
        check(wet.pieces.compactMap(\.pavingWetness)==[94],"rain register survives expansion and reload")
        let dry=text.replacingOccurrences(of:"\"seed\":131",with:"\"seed\":131,\"wetness\":0")
        let matte=try JSONDecoder().decode(DirectorScenery.self,from:Data(dry.utf8)).settled().scene
        let source=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.quarterReply(.anime).utf8))
        guard var head=source.pieces.first?.portrait,let figure=head.figure else { throw DirectorFigure.invalid }
        head.style = .anime
        head.view = .right
        let parts=try figure.parts(head,speaking:false)
        var film=Project()
        film.fps=24
        film.duration=6
        film.canvasWidth=1920
        film.canvasHeight=1080
        let rig=try DirectorStage.install(.drawing(parts),name:"行人",index:0,original:Project(),into:&film)
        let base=rig.base,floor=869.0
        film.layers[base].anim.x.setKey(time:0,value:960)
        film.layers[base].anim.y.setKey(time:0,value:floor)
        film.layers[base].anim.y.setKey(time:1,value:floor-68)
        film.layers[base].anim.rotation.setKey(time:1,value:8)
        film.layers[base].anim.scaleX.setKey(time:0,value:1,easing:.segmentStep)
        film.layers[base].anim.scaleX.setKey(time:4,value:-1)
        film.layers[rig.shadow].anim.y.setKey(time:0,value:floor)
        let original=film
        let cuts=[0..<48,48..<96,96..<144]
        let quiet=DirectorScenery(background:wet.background,pieces:wet.pieces.filter { $0.motion != .rain })
        var legacy=wet.pieces
        for i in legacy.indices { legacy[i].pavingWetness=nil }
        let historic=DirectorScenery(background:wet.background,pieces:legacy)
        let sets=["雨":wet,"干":matte,"旧":historic,"雨后":quiet]
        func paint(_ places:[String],into p:inout Project) throws {
            try DirectorStage.installPavingReflections([rig],look:TurnaroundFixture.look,cuts:cuts,
                                                     locations:places,sets:sets,in:&p)
        }
        try paint(["干","旧","干"],into:&film)
        check(film.layers.count==original.layers.count,"no reflected feet on dry ground")
        let places=["雨","干","雨后"]
        try paint(places,into:&film)
        try paint(places,into:&film)
        check(Array(film.layers.prefix(original.layers.count))==original.layers && film.bones==original.bones,
              "the character and its original linework are intact")
        var saved=try ProjectFile.decode(JSONEncoder().encode(film))
        let images=saved.layers.filter { $0.tags.contains("director:paving-reflection") }
        check(images.count==2 && saved.bones.count==original.bones.count,"one reflected pair shares the rig")
        let clock=saved.frameClock
        guard let mask=saved.layers.first(where:{ $0.tags.contains("director:paving-ripples") }),
              let rest=mask.art,let track=mask.pointAnimation,
              let fade=saved.layers.first(where:{ $0.tags.contains("director:paving-fade") }) else { throw DirectorFigure.invalid }
        check(!mask.visible && !fade.visible && fade.art?.shapes.first?.gradient?.toHex=="#FFFFFF00",
              "stencils affect the reflection alone, fading away from the contact")
        check(track.key(at:clock.seconds(47))?.hold==true && track.key(at:clock.seconds(48))==nil &&
              track.positions(at:clock.seconds(96))==PointEditing.points(in:rest).map(\.position) &&
              track.positions(at:0) != track.positions(at:clock.seconds(24)),"rain stops at the cut and calm water resets")
        guard let id=images.first?.boundBoneIDs.last,let foot=saved.bones.firstIndex(where:{ $0.id==id }) else { throw DirectorFigure.invalid }
        saved.bones[foot].anim.rotation.setKey(time:0,value:0)
        saved.bones[foot].anim.rotation.setKey(time:1,value:32)
        for image in images {
            guard let leg=saved.layers.first(where:{ image.tags.contains("director:mirror-of:"+$0.id.uuidString) }) else {
                throw DirectorFigure.invalid
            }
            check(image.boundBoneIDs==leg.boundBoneIDs && image.weightOverrides==leg.weightOverrides &&
                  image.maskStencils.map(\.operation)==[.add,.subtract],"soft skin preserved, mask only the reflection")
            for frame in [0,24,47,48,95,96,135] {
                let pose=Pose(project:saved,time:clock.seconds(frame))
                let opacity=pose.effectiveOpacity(image)
                check((48..<96).contains(frame) ? opacity==0 : opacity>0.5,"water response switches without cross-fading")
                guard let a=VectorPointPose(layer:leg,pose:pose)?.canvas,
                      let b=VectorPointPose(layer:image,pose:pose)?.canvas else { throw DirectorFigure.invalid }
                let left=PointEditing.points(in:a),right=PointEditing.points(in:b)
                check(!left.isEmpty && left.count==right.count && zip(left,right).allSatisfy { x,y in
                    abs(x.position.x-y.position.x)<0.001 && abs(x.position.y+y.position.y-2*floor)<0.001
                },"the reflected contour follows every skinned point after a foot edit")
            }
        }
        var minute=original
        minute.duration=60
        let spans=[0..<1,1..<960,960..<1440]
        try DirectorStage.installPavingReflections([rig],look:TurnaroundFixture.look,cuts:spans,
                                                 locations:["雨","雨","雨"],sets:sets,in:&minute)
        guard let ripples=minute.layers.first(where:{ $0.tags.contains("director:paving-ripples") })?.pointAnimation,
              let first=ripples.keys.first else { throw DirectorFigure.invalid }
        check(first.hold && ripples.keys.last?.time==clock.seconds(1439) && first.positions.count*ripples.keys.count<=56_000,
              "a single-frame exposure and a full minute fit the ripple budget")

        let reloaded=try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(matte)).settled().scene
        check(reloaded.pieces.compactMap(\.pavingWetness)==[0],"dry stone retains an explicit receiver after reopening")
        func cast(_ key:DirectorBoard.OriginalLook.Key,_ places:[String],into p:inout Project,
                  angles:[DirectorBoard.ActorView:[DirectorPart]] = [:]) throws {
            var look=TurnaroundFixture.look
            look.key=key
            try DirectorStage.installPavingShadows(rig,actor:0,parts:parts,angles:angles,look:look,cuts:cuts,
                                                  locations:places,sets:sets,in:&p)
        }
        var empty=original
        try cast(.diffuse,places,into:&empty)
        try cast(.overhead,places,into:&empty)
        try cast(.upperLeft,["旧","旧","旧"],into:&empty)
        check(empty.layers==original.layers,"no directional shadow without a side light and verified paving")
        for key in [DirectorBoard.OriginalLook.Key.upperLeft,.upperRight] {
            var draft=original
            let cutsWithGap=["干","旧","雨"]
            try cast(key,cutsWithGap,into:&draft)
            try cast(key,cutsWithGap,into:&draft)
            let result=try ProjectFile.decode(JSONEncoder().encode(draft))
            let owner="director:cast-owner:"+result.layers[base].id.uuidString
            let groups=result.layers.filter { $0.tags.contains(owner) }
            guard groups.count==1,let cast=groups.first,let stencil=cast.maskStencils.first,
                  let wash=result.layer(stencil.source) else { throw DirectorFigure.invalid }
            check(cast.isolatedGroup==true && cast.order<result.layers[rig.shadow].order &&
                  cast.holdOpacityShutter==true && !wash.visible &&
                  wash.art?.shapes.first?.gradient?.toHex=="#FFFFFF00",
                  "one fading silhouette under both feet, independent of the number of overlapping shapes")
            check(result.bones==original.bones && result.layers.prefix(original.layers.count).elementsEqual(original.layers),
                  "ground pass never edits the figure or duplicates its skeleton")
            for frame in [0.0,24.5,47.99,48,95.99,96,135] {
                let pose=Pose(project:result,time:frame/24)
                let opacity=pose.effectiveOpacity(cast)
                check(frame<48 ? opacity>0.6 : frame<96 ? opacity==0 : opacity>0 && opacity<0.6,
                      "matte, missing and wet surfaces switch without a blend")
                if opacity==0 { continue }
                for part in ["远腿","近腿","近臂","躯干"] {
                    guard let source=result.layers.first(where:{ $0.name=="行人 · "+part }),
                          let image=result.layers.first(where:{ $0.tags.contains("director:cast-of:"+source.id.uuidString) }),
                          let ink=VectorPointPose(layer:source,pose:pose)?.canvas,
                          let shade=VectorPointPose(layer:image,pose:pose)?.canvas else { throw DirectorFigure.invalid }
                    let a=PointEditing.points(in:ink),b=PointEditing.points(in:shade)
                    let offset=Vec2(key == .upperLeft ? 0.74 : -0.74,0.25)
                    check(!a.isEmpty && a.count==b.count && zip(a,b).allSatisfy { x,y in
                        let expected=Vec2(x.position.x,floor)+offset*(floor-x.position.y)
                        return expected.distance(to:y.position)<0.001
                    },"project each posed control point across the same baseline even after a mirror or tilt")
                }
            }
        }

        // A bent wrist exposes any digit accidentally sent through the soft
        // sleeve mesh instead of its own terminal binding.
        var waving=original
        guard let index=rig.joints["近臂"],let arm=parts.first(where:{ $0.joint=="近臂" }),
              let bones=rig.drawnLimbs["近臂"],bones.count==3 else { throw DirectorFigure.invalid }
        let board=TurnaroundFixture.board
        try DirectorStage.bakeFingers(arm,layer:&waving.layers[index],board:board,actor:0,cuts:cuts,
                                      owners:try board.propHolders(),carryRun:nil,matches:[:],walks:[],clock:clock,head:head)
        try cast(.upperLeft,places,into:&waving)
        waving.bones[bones[1]].anim.rotation.setKey(time:0,value:61)
        waving.bones[bones[2]].anim.rotation.setKey(time:0,value:-47)
        let handFilm=try ProjectFile.decode(JSONEncoder().encode(waving)),sourceArm=handFilm.layers[index]
        guard let upper=handFilm.layers.first(where:{ $0.tags.contains("director:cast-of:"+sourceArm.id.uuidString) }),
              let tips=handFilm.layers.first(where:{ $0.tags.contains("director:cast-fingers:"+sourceArm.id.uuidString) }),
              let full=sourceArm.pointAnimation,let keys=tips.pointAnimation else { throw DirectorFigure.invalid }
        check(upper.pointAnimation==nil && keys.keys.count==full.keys.count &&
              (keys.keys.first?.positions.count ?? 0)<(full.keys.first?.positions.count ?? 0),
              "the shadow retains finger timing without storing coat geometry on each key")
        for frame in [48.0,56.5,70,86.25,95] {
            let pose=Pose(project:handFilm,time:frame/24)
            guard let a=VectorPointPose(layer:sourceArm,pose:pose)?.canvas,
                  let b=VectorPointPose(layer:upper,pose:pose)?.canvas,
                  let c=VectorPointPose(layer:tips,pose:pose)?.canvas else { throw DirectorFigure.invalid }
            let src=PointEditing.points(in:a),dst=PointEditing.points(in:b)+PointEditing.points(in:c)
            check(src.count==dst.count && zip(src,dst).allSatisfy { x,y in
                let expected=Vec2(x.position.x,floor)+Vec2(0.74,0.25)*(floor-x.position.y)
                return expected.distance(to:y.position)<0.001
            },"all sleeve and digit controls follow the final wrist and elbow edits, including subframes")
        }

        // The alternate view has its own pivot, bones and cut gates.
        var views=original,front=head
        front.view = .front
        let facing=try figure.parts(front,speaking:false)
        let second=try DirectorStage.install(.drawing(facing),name:"行人 · 正面",index:0,original:Project(),
                                            into:&views,reusingShadow:rig.shadow,angle:.front)
        let angle="director:angle-owner:"+views.layers[base].id.uuidString
        views.layers[second.base].tags.append(angle)
        let bottom=views.layers[second.base].bounds.maxY
        views.layers[second.base].pivot=Vec2(0,bottom)
        views.layers[second.base].anim.x.setKey(time:0,value:855)
        views.layers[second.base].anim.y.setKey(time:0,value:floor-bottom)
        for i in cuts.indices {
            let start=clock.seconds(cuts[i].lowerBound)
            views.layers[base].anim.opacity.setKey(time:start,value:i==1 ? 0:1,easing:.segmentStep)
            views.layers[second.base].anim.opacity.setKey(time:start,value:i==1 ? 1:0,easing:.segmentStep)
        }
        views.layers[second.base].tags.append("director:angle:"+DirectorBoard.ActorAngle.front.rawValue)
        try paint(["雨","雨","雨"],into:&views)
        try cast(.upperRight,["干","雨","干"],into:&views,angles:[.init(actor:0,angle:.front):facing])
        let pairs=views.layers.filter { $0.tags.contains("director:paving-reflection") }
        check(pairs.count==4,"one pair per angle")
        for frame in [0,47,48,95,96,143] {
            let pose=Pose(project:views,time:clock.seconds(frame))
            let active=pairs.filter { pose.effectiveOpacity($0)>0 }
            let actor=(48..<96).contains(frame) ? second.base : base
            let ids=views.layers[actor].childIDs.map { "director:mirror-of:"+$0.uuidString }
            check(active.count==2 && active.allSatisfy { row in row.tags.contains(where:ids.contains) },
                  "show exactly the current view's feet at a cut")
            let heads=views.layers.filter { $0.name.hasSuffix(" · 头") && $0.name.hasPrefix("影形 · ") }
            let activeHeads=heads.filter { pose.effectiveOpacity($0)>0 }
            check(heads.count==2 && activeHeads.map(\.name)==["影形 · "+views.layers[actor].name+" · 头"],
                  "only the live angle may cast a silhouette")
        }
    }

    static func wetPavingChecks() throws {
        try bootReflectionChecks()
        let text=try TurnaroundFixture.setReply("platform")
        func read(_ source:String) throws -> DirectorScenery {
            let result=try JSONDecoder().decode(DirectorScenery.self,from:Data(source.utf8)).settled()
            check(result.report.isEmpty,"wet architecture expands without discarding authored contours")
            return result.scene
        }
        func ground(_ n:Int) -> String {
            text.replacingOccurrences(of:"\"seed\":131",with:"\"seed\":131,\"wetness\":"+String(n))
        }
        for n in [-1,101] {
            check((try? read(ground(n)))==nil,"reject wetness outside the paint range")
        }
        let rain=try read(text),matte=try read(ground(0)),wet=try read(ground(100))
        func ink(_ scene:DirectorScenery,_ name:String) -> [String]? {
            scene.pieces.first(where:{ $0.name==name })?.paths
        }
        check(ink(wet,"石砖") != ink(matte,"石砖") && ink(matte,"风灯")==ink(wet,"风灯") &&
              ink(wet,"暮色玻璃拱廊")==ink(rain,"暮色玻璃拱廊"),"surface finish does not recolour the source")
        let still=try read(text.replacingOccurrences(of:#""kind":"rain""#,with:#""kind":"rail""#))
        check(still.pieces.first(where:{ $0.name=="窗影" })?.motion==nil,"no rain ripple on still glass reflections")
        let stone=try wet.layers().first(where:{ $0.name=="石砖" })?.art
        let base=try matte.layers().first(where:{ $0.name=="石砖" })?.art
        check(stone?.shapes.contains(where:{ $0.gradient?.isRadial==true })==true &&
              base?.shapes.contains(where:{ $0.gradient?.isRadial==true })==false,"wet sky wash leaves dry stone alone")
        let other=try read(text.replacingOccurrences(of:"1350",with:"570").replacingOccurrences(of:"2012",with:"-92"))
        for scene in [rain,other] {
            let native=try scene.layers()
            guard let wall=native.first(where:{ $0.name=="暮色玻璃拱廊" })?.art,
                  let mirror=native.first(where:{ $0.name=="窗影" })?.art else { throw DirectorFigure.invalid }
            let windows=PointEditing.points(in:wall),images=PointEditing.points(in:mirror)
            for i in 0..<4 {
                let pane=9+7*i,reflected=1+3*i
                guard let a=windows.first(where:{ $0.ref.shape==pane })?.position,
                      let b=images.first(where:{ $0.ref.shape==reflected })?.position else { throw DirectorFigure.invalid }
                let scale=Double(1000+(260*i+32)*5)
                let ground=587.0+((816-587)*1000.0+714*48)/scale
                check(a.x==b.x && abs((a.y+b.y)*0.5-ground)<=1,"project the lower corner through the actual plinth")
                let glass=wall.shapes[pane].gradient,light=mirror.shapes[reflected].gradient
                check(glass?.stops?.count==5 && light?.stops?.count==4 && light?.toHex.hasSuffix("00")==true,
                      "window shade and transparent tail stay editable on both vanishing sides")
            }
        }
        // Give a reflected plane three personal touches with their own
        // light fields. The automatic lighting must yield the three slots.
        let extra=#""name":"窗影","paths":["533D4F M 40 903 L 142 899 L 90 910 Z","F3CD7F M 44 907 L 133 904 L 85 908 Z","885046 M 70 922 L 135 916 L 88 927 Z"],"lights":[{"path":0,"angle":60,"to":"DEF2CC"},{"path":1,"angle":100,"to":"FEC2DD"},{"path":2,"angle":270,"to":"FFAABB"}]"#
        let custom=try read(text.replacingOccurrences(of:#""name":"窗影""#,with:extra))
        let saved=try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(custom))
        let pool=saved.pieces.first { $0.name=="窗影" }
        check(pool?.lights?.map(\.path).suffix(3)==[13,14,15] && pool?.motion == .rainGlass,"authored lamps and ripples reopen")
        var film=Project(name:"窗口")
        film.fps=24
        film.duration=5
        let clock=film.frameClock
        var layers=try saved.layers()
        let spans=[0..<15,15..<30,60..<77,88..<89]
        try DirectorSetDrawing.animate(saved,in:&layers,exposures:spans,clock:clock)
        film.layers=layers
        let reopened=try ProjectFile.decode(JSONEncoder().encode(film))
        guard let layer=reopened.layers.first(where:{ $0.tags.contains("film-weather:rainGlass") }),
              let track=layer.pointAnimation,let first=track.keys.first else { throw DirectorFigure.invalid }
        check(track.keys.count*first.positions.count<=56_000 && track.key(at:clock.seconds(29))?.hold==true &&
              track.key(at:clock.seconds(88))?.hold==true && track.key(at:clock.seconds(44))==nil,
              "ripples fit the weather budget and stop across unexposed cuts")
        check(track.keys.contains(where:{ $0.positions != first.positions }) && track.keys.allSatisfy {
            $0.positions.prefix(4)==first.positions.prefix(4) && $0.positions.suffix(9)==first.positions.suffix(9)
        },"the rain moves the image but neither the plinth nor hand-added paths")
        var isolated=try saved.layers()
        try DirectorSetDrawing.animate(saved,in:&isolated,exposures:[60..<77],clock:clock)
        let cropped=isolated.first { $0.name=="窗影" }?.pointAnimation
        check(cropped?.keys.first?.positions==track.key(at:clock.seconds(60))?.positions,"ripples keep time through a cut")
        for rate in [24,30] {
            film.fps=rate
            let end=60*rate
            var minute=try rain.layers()
            try DirectorSetDrawing.animate(rain,in:&minute,exposures:[0..<(end/2),(end/2)..<end],clock:film.frameClock)
            let weather=minute.compactMap(\.pointAnimation)
            let cost=weather.reduce(0) { $0+$1.keys.count*($1.keys.first?.positions.count ?? 0) }
            check(weather.count==4 && cost<=360_000,"a minute retains rain, clouds, glints and reflected light together")
            guard let wet=minute.first(where:{ $0.name=="窗影" })?.pointAnimation else { throw DirectorFigure.invalid }
            check(wet.keys.last?.time==film.frameClock.seconds(end-1) &&
                  zip(wet.keys,wet.keys.dropFirst()).allSatisfy { $1.time-$0.time<=0.50001 },
                  "the reflected image continues through the full minute without temporal aliasing")
        }
    }

    static func setDrawingChecks() throws {
        try wetPavingChecks()
        let source=try TurnaroundFixture.setReply("platform")
        func read(_ text:String) throws -> DirectorScenery {
            try JSONDecoder().decode(DirectorScenery.self,from:Data(text.utf8))
        }
        let (scene,report)=try read(source).settled()
        let count=scene.pieces.reduce(0){ $0+$1.paths.count }
        check(report.isEmpty && count>250 && count<=320,"layout needs no contour repair")
        let encoder=JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let saved=try encoder.encode(scene)
        let reopened=try JSONDecoder().decode(DirectorScenery.self,from:saved)
        let rebuilt=try encoder.encode(read(source).settled().scene)
        check(saved==rebuilt && !String(decoding:saved,as:UTF8.self).contains("\"paint\""),
              "stable geometry across runs, no brush dependency when reopening")
        let native=try reopened.layers()
        let original=try scene.layers()
        var augmented=reopened
        let extra="1755A2 M 202 15 L 275 10 L 221 200 Z"
        var planes=augmented.pieces
        guard let id=planes.firstIndex(where:{ $0.motion == .rain }) else { throw DirectorFigure.invalid }
        let storm=planes[id]
        planes[id] = .init(name:storm.name,paths:storm.paths+[extra],opacity:storm.opacity,depth:storm.depth,motion:storm.motion)
        augmented=DirectorScenery(background:scene.background,pieces:planes,landmark:scene.landmark)
        var moving=try augmented.layers()
        try DirectorSetDrawing.animate(augmented,in:&moving,exposures:[0..<31,61..<93],clock:Project().frameClock)
        guard let track=moving.first(where:{ $0.name==storm.name })?.pointAnimation,
              let start=track.keys.first?.positions else { throw DirectorFigure.invalid }
        check(track.keys.count==63 && track.keys.allSatisfy({ $0.positions.suffix(3)==start.suffix(3) }),
              "skip unexposed cuts and keep hand-authored shapes still")
        var second=try augmented.layers()
        try DirectorSetDrawing.animate(augmented,in:&second,exposures:[61..<93],clock:Project().frameClock)
        check(track.keys.last?.positions==second.first(where:{ $0.name==storm.name })?.pointAnimation?.keys.last?.positions,
              "absolute timing survives extracted cuts")

        check(native.map(\.art)==original.map(\.art),"set pigments and fields survive reopening")
        let glow=native.first { $0.name=="余晖" }?.art?.shapes.first?.gradient
        check(glow?.isRadial==true && glow?.toHex.hasSuffix("00")==true,"transparent lamp falloff")
        let marks=[34,43,53]
        var board=TurnaroundFixture.board
        func directions() -> String {
            DirectorScenery.input(name:"雨站",brief:TurnaroundFixture.story,board:board,marks:marks)
        }
        check(!directions().contains("PERSPECTIVE PAINT"),"preserve the ordinary set route")
        for style in DirectorBoard.OriginalLook.Style.allCases {
            board.originalLook?.style=style
            guard let look=board.originalLook else { throw DirectorFigure.invalid }
            let graded=DirectorScenery.lightSet(native,look:look,marks:marks)
            let evidence=try reopened.measureProduction(graded,marks:marks)
            check(directions().contains("PERSPECTIVE PAINT") && evidence.markCount==3 && evidence.landmark>=12,
                  "local brief, depth, landmark and three foot marks in \(style)")
        }
        func paths(_ name:String,in set:DirectorScenery) -> [String]? {
            set.pieces.first { $0.name==name }?.paths
        }
        let moved=try read(source.replacingOccurrences(of:"1237",with:"1340")
            .replacingOccurrences(of:"613",with:"165"))
        for name in ["铜钟","风灯","余晖","碎金"] {
            check(paths(name,in:scene) != paths(name,in:moved),"story time and lamp registration for \(name)")
        }
        check(paths("窗影",in:scene)==paths("窗影",in:moved),"unrelated planes keep their registration")
        let mirrored=try read(source.replacingOccurrences(of:"1350",with:"570")
            .replacingOccurrences(of:"2012",with:"-92"))
        for name in ["暮色玻璃拱廊","窗影","石砖"] {
            check(paths(name,in:scene) != paths(name,in:mirrored),"vanish on opposite side updates \(name)")
        }
        let mixed=try read(source
            .replacingOccurrences(of:#""name":"沿线铁栏""#,
                                  with:#""name":"沿线铁栏","lights":[{"path":0,"angle":20,"to":"CBFFCC"}]"#))
        let rail=mixed.pieces.first { $0.name=="沿线铁栏" }
        check(rail?.lights?.last?.path==24 && rail?.paths[24].hasPrefix("20284D")==true,
              "hand-drawn paths retain their own light indices")
        let bad=[("1350","9223372036854775807"),("2012","1351"),("613","720"),("FF873B","zzzzzz"),
                 (#""source":"风灯""#,#""source":"碎金""#),(#""source":"暮色玻璃拱廊""#,#""source":"铜钟""#),
                 (#""kind":"clock""#,#""kind":"town""#),(#""kind":"lamp""#,#""kind":"unknown""#)]
        for (old,replacement) in bad {
            check((try? read(source.replacingOccurrences(of:old,with:replacement)))==nil,
                  "reject unsafe, unbound or over-budget layout \(replacement)")
        }

        let lakeSource=try TurnaroundFixture.setReply("lake")
        let (lake,cleanup)=try read(lakeSource).settled()
        let tower=try read(lakeSource.replacingOccurrences(of:#""tiers":5"#,with:#""tiers":7"#))
        check(cleanup.isEmpty && paths("寒钟塔",in:tower)?.count==39 && paths("寒钟塔",in:lake)?.count==29,
              "tier count changes silhouette and keeps seven tiers within budget")
        check((try? read(lakeSource.replacingOccurrences(of:#""tiers":5"#,with:#""tiers":100"#)))==nil,
              "reject excessive architectural repeats before expansion")
        let (city,repair)=try read(TurnaroundFixture.setReply("city")).settled()
        check(repair.isEmpty,"city contours need no cleanup")
        for (name,setting,style) in [("lake",lake,DirectorBoard.OriginalLook.Style.ink),("city",city,.comic)] {
            var ink=TurnaroundFixture.look
            ink.style=style
            let background=try setting.layers()
            let washed=DirectorScenery.lightSet(background,look:ink,marks:marks)
            _=try setting.measureProduction(background,marks:marks)
            _=try setting.measureProduction(washed,marks:marks)
            var p=Project(name:name)
            p.canvasWidth=1920
            p.canvasHeight=1080
            p.fps=24
            p.layers=washed
            let stored=try ProjectFile.decode(JSONEncoder().encode(p))
            let svg=try StandaloneSVG.encode(stored,time:0)
            let xml=String(decoding:svg,as:UTF8.self)
            check(xml.contains("radialGradient") && xml.contains("stop-opacity") && !xml.contains("<image"),
                  "portable landscape keeps the mist and carries no external images")
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_SET_EXPORT"] {
                let directory=URL(fileURLWithPath:path,isDirectory:true)
                try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                try svg.write(to:directory.appendingPathComponent(name+".svg"))
            }
        }
    }

    /// Measure the posed ink, including the skin blend. Testing the local
    /// offsets alone misses a crease flattened by the second rotation.
    static func sleeveChecks(_ parts:[DirectorPart],rig:DirectorStage.Rig,project:Project) throws {
        let head=parts.first { $0.joint=="头" }?.portrait
        var p=project
        for name in ["近臂","远臂"] {
            guard let arm=parts.first(where:{ $0.joint==name }),let chain=rig.drawnLimbs[name],
                  let index=rig.joints[name],let draft=DirectorFigure.Sleeve(arm,head:head),
                  let driver=p.layers[index].smartShapes?.first,draft.shapeCount<arm.art.shapes.count else { throw DirectorFigure.invalid }
            let layer=p.layers[index]
            let points=PointEditing.points(in:arm.art)
            check(driver.driver==p.bones[chain[1]].id && driver.stops.allSatisfy { stop in
                stop.indices.allSatisfy { points[$0].ref.shape<draft.shapeCount }
            },"sleeve follows the elbow without writing into palm or finger keys")
            var edited=arm.art
            edited.shapes[0].commands[0] = .move(points[0].position+Vec2(0.1,0))
            check(DirectorFigure.Sleeve(arm.withArt(edited),head:head)==nil,
                  "an artist's edited sleeve keeps the generic hinge")
            func spans(_ degrees:Double) throws -> [Double] {
                p.bones[chain[1]].anim.rotation.setKey(time:0,value:degrees,easing:.linear)
                let pose=Pose(project:p,time:0)
                var plain=layer
                plain.smartShapes=nil
                guard let art=VectorPointPose(layer:layer,pose:pose)?.canvas,
                      let base=VectorPointPose(layer:plain,pose:pose)?.canvas else { throw DirectorFigure.invalid }
                check(art.shapes[draft.shapeCount...]==base.shapes[draft.shapeCount...] && (degrees != 0 || art==base),
                      "neutral arm, palm and finger skinning agree with the uncorrected rig")
                let shell=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[art.shapes[0]]),tolerance:0)
                let inside=draft.folds.joined().allSatisfy { slot in
                    HTMExport.flatten(art.shapes[slot].commands).joined().allSatisfy(shell)
                }
                check(inside,"paint and highlights stay inside the posed sleeve")
                return draft.folds.map { range in
                    let ink=VectorArt(shapes:[art.shapes[range.lowerBound]])
                    let pts=PointEditing.points(in:ink).map(\.position)
                    return pts.flatMap { a in pts.map { a.distance(to:$0) } }.max() ?? 0
                }
            }
            let rest=try spans(0)
            for sign in [-1.0,1.0] {
                let inside=draft.roots[0].dot(draft.axis.perpendicular)*sign>0 ? 0 : 1
                let outside=1-inside
                let half=try spans(45*sign),full=try spans(90*sign)
                _=try spans(120*sign)
                check(full[inside]>half[inside] && half[inside]>rest[inside] && full[inside]>1.5*rest[inside] &&
                      full[outside]<half[outside] && half[outside]<rest[outside] && full[outside]<0.4*rest[outside],
                      "a bent sleeve bunches inside the elbow and pulls taut on the outside")
            }
        }
    }

    /// Inspect the posed skeleton in canvas space. A matching set of angle
    /// keys alone cannot tell whether a hand waves or points at the horizon.
    static func figureWaveChecks(_ parts:[DirectorPart],actor:Int) throws {
        var p=Project(name:"招手")
        let rig=try DirectorStage.install(.drawing(parts),name:"旅客",index:actor,original:Project(),into:&p)
        guard let arm=rig.joints["近臂"],let collar=rig.joints["衣领"],let head=rig.joints["头"],
              let chain=rig.drawnLimbs["近臂"],chain.count==3 else { throw DirectorFigure.invalid }
        check(p.layers[head].order<p.layers[collar].order && p.layers[collar].order<p.layers[arm].order,
              "the collar overlaps the neck, never the foreground arm")
        try sleeveChecks(parts,rig:rig,project:p)
        var palms=[Double](),elbows=[Double]()
        for frame in [0,18,20,22,24,26,28,30,32,48] {
            let time=Double(frame)/24
            DirectorStage.act(rig,"挥手",actor,50,Double(frame)/48,time,&p)
            if frame==0 || frame==48 {
                check(chain.allSatisfy { abs(p.bones[$0].anim.rotation.value(at:time))<1e-7 },"wave returns to rest")
                continue
            }
            let pose=Pose(project:p,time:time)
            guard let place=pose.layerTransform[p.layers[arm].id],
                  let face=VectorPointPose(layer:p.layers[head],pose:pose)?.canvas.bounds else { throw DirectorFigure.invalid }
            let elbow=place.apply(pose.boneTail(p.bones[chain[0]]))
            let wrist=place.apply(pose.boneTail(p.bones[chain[1]]))
            let palm=place.apply(pose.boneTail(p.bones[chain[2]]))
            check(palm.y<wrist.y && elbow.y-wrist.y>0.7*p.bones[chain[1]].length,"a raised forearm and upright palm")
            check(actor==0 ? palm.x>face.maxX : palm.x<face.minX,"palm clears the face on both profiles")
            palms.append(palm.x)
            elbows.append(elbow.x)
        }
        func span(_ x:[Double]) -> Double { (x.max() ?? 0)-(x.min() ?? 0) }
        check(span(palms)>18 && span(palms)>3*span(elbows),"the wrist leads the lateral sweep")

        // Read back an attenuated retake and then damage just the wrist.
        // Both immutable rests and every generated channel matter here.
        let bones=chain.map { p.bones[$0] },root=p.layers[rig.base]
        var channels=Array(repeating:Track(defaultValue:0),count:3)
        for frame in 0...48 {
            let beat=DirectorFigure.Wave(phase:Double(frame)/48,gain:0.7)
            for (index,angle) in beat.rotations(bones,actor:actor).enumerated() {
                channels[index].setKey(time:Double(frame)/24,value:angle,easing:.linear)
            }
        }
        func readBack() throws {
            try DirectorStage.verifyVisualGesture("挥手",actor:actor,gain:0.7,cut:0..<49,channels:channels,
                                                  constraints:bones,root:root)
        }
        try readBack()
        channels[2].setKey(time:1,value:90,easing:.linear)
        check((try? readBack())==nil,"wrist edits cannot pass the original wave audit")
    }

    /// Exercise the same material, rig, scene and export path as a film.
    /// Reopening is intentional: the test must catch lost point and bone keys.
    static func exportFigureWave(_ source:[DirectorPart],board:DirectorBoard,into directory:URL,
                                 setting:String=OriginalArtAcceptanceFixture.scenery,frames:Range<Int>=48..<96) throws {
        var timed=board
        timed.shots[1].gestureTiming=[.init(actor:0,start:0,end:100,strength:100)]
        guard let look=board.originalLook else { throw DirectorFigure.invalid }
        let scenery=try JSONDecoder().decode(DirectorScenery.self,from:Data(setting.utf8)).settled().scene
        let material=try DirectorDrawing.finishMaterials(source,look:look)
        let volume=try DirectorDrawing.finishFaceVolume(material.parts,look:look)
        let portrait=try DirectorDrawing.finishPortrait(volume.parts,look:look)
        let accents=try DirectorDrawing.finishHighlights(portrait.parts,look:look,angle:nil,previous:nil,freshLids:portrait.eyes)
        let final=try DirectorDrawing.finishLinework(accents.parts,look:look)
        let film=try DirectorStage.compile(timed,brief:TurnaroundFixture.story,seconds:6,sources:[.drawing(final.parts)],
                                           original:Project(),originalSets:["雨站":scenery])
        let saved=try ProjectFile.decode(JSONEncoder().encode(film))
        let notes=try DirectorStage.gestureNotes(timed,seconds:6,in:saved)
        check(notes.count==1 && notes[0].contains("F48→F95"),"timed figure wave survives reopening")
        guard let head=saved.layers.first(where:{ $0.name=="检票员 · 头" }),
              let arm=saved.layers.first(where:{ $0.name=="检票员 · 近臂" }) else { throw DirectorFigure.invalid }
        check(head.tags.contains(DirectorStage.eyeTag) && head.tags.contains(DirectorStage.hairTag) &&
              arm.tags.contains("director:finger-motion"),"gaze, hair and hand motion coexist")
        guard let group=final.parts.first(where:{ $0.joint=="头" })?.eyeGroups?.first,let ink=head.art,
              let eye=group.range(in:ink),let track=head.pointAnimation else { throw DirectorFigure.invalid }
        let points=PointEditing.points(in:ink)
        func eyeDelta(_ frame:Int) -> Double {
            guard let positions=track.positions(at:Double(frame)/24) else { return .infinity }
            return points.indices.filter { eye.contains(points[$0].ref.shape) }.map {
                (positions[$0]-points[$0].position).length
            }.max() ?? 0
        }
        check(eyeDelta(48)<1e-6 && eyeDelta(51)>0.01 && eyeDelta(95)<1e-6,
              "eyes engage during anticipation and reset at the cut")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        for frame in frames {
            let data=try StandaloneSVG.encode(saved,time:Double(frame)/24)
            try data.write(to:directory.appendingPathComponent("f\(frame).svg"))
        }
    }

    // Opt-in sweep through real artwork validators, including partial
    // occlusion of sleeves and the two extremes of cloth brightness.
    static func figureMatrix(_ styles:[DirectorBoard.OriginalLook.Style]) throws {
        let samples=[(-10,-10,-10,76),(10,10,10,88),(0,0,0,86),(7,-7,-2,81),(-6,8,7,84),(-8,-3,-4,78)]
        var count=0
        for style in styles {
            let data=Data(TurnaroundFixture.figureReply(style).utf8)
            let drawing=try JSONDecoder().decode(DirectorDrawing.self,from:data)
            guard var head=drawing.pieces.first?.portrait,let base=head.figure else { throw DirectorFigure.invalid }
            head.style=style
            func measure(_ sample:(Int,Int,Int,Int),_ cut:DirectorFigure.Cut,_ colour:String) throws {
                let (build,stance,hem,size)=sample
                let figure=DirectorFigure(cut:cut,coat:colour,trousers:base.trousers,accent:base.accent,
                    metal:base.metal,build:build,stance:stance,hem:hem,emblem:base.emblem)
                head.figure=figure
                head.size=size
                head.view = .right
                do {
                    let primary=try figure.parts(head,speaking:false)
                    try DirectorBoard.requirePairLegs(primary)
                    try DirectorDrawing.requireOriginalArtQuality(primary)
                    let anchor=try DirectorIdentityAnchor(parts:primary)
                    for angle in [DirectorBoard.ActorAngle.front,.back] {
                        head.view=angle == .front ? .front : .back
                        let parts=try figure.parts(head,speaking:false)
                        try anchor.validateAngle(parts,against:primary)
                        try DirectorDrawing.requireOriginalViewIdentity(parts,against:primary,angle:angle)
                    }
                    count += 3
                } catch {
                    print("Figure failure",style,cut,colour,sample,head.view as Any)
                    throw error
                }
            }
            for sample in samples { try measure(sample,base.cut,base.coat) }
            for cut in [DirectorFigure.Cut.tailored,.flight,.wrap] {
                for (sample,colour) in zip(samples,["080818","F1EBE1",base.coat]) {
                    try measure(sample,cut,colour)
                }
            }
        }
        print("PASS full figure matrix: \(count) views")
    }

    /// Check the native transformed landmarks, including mirrored roots.
    /// The arm is skinned, the neck and hip use torso-local scale.
    static func bowLandmarks(_ rig:DirectorStage.Rig,in saved:Project,facing:Double) throws {
        guard let body=rig.joints["躯干"],let head=rig.joints["头"],
              let a=rig.joints["近腿"],let b=rig.joints["远腿"] else { throw DirectorFigure.invalid }
        let hips=saved.layers[a].pivot.lerp(saved.layers[b].pivot,0.5)
        let neck=saved.layers[head].pivot
        let rest=hips.distance(to:neck)
        for frame in [0,7,13,19,26] {
            let pose=Pose(project:saved,time:Double(frame)/24)
            func world(_ i:Int) throws -> AffineTransform {
                guard let transform=pose.layerTransform[saved.layers[i].id] else { throw DirectorFigure.invalid }
                return transform
            }
            let torso=try world(body),collar=try world(head).apply(neck)
            let waist=torso.apply(hips)
            check(collar.distance(to:torso.apply(neck))<1e-6,"neck stays in the collar throughout a bow")
            if frame==13 {
                check((0.80...0.93).contains(waist.distance(to:collar)/rest),"a forward lean shortens the projected spine")
            } else if frame==0 || frame==26 {
                check(abs(waist.distance(to:collar)-rest)<1e-6,"the upright torso recovers its original proportions")
            }
            for label in ["近臂","远臂"] {
                guard let layer=rig.joints[label],let arm=rig.drawnLimbs[label],arm.count==3 else { throw DirectorFigure.invalid }
                let place=try world(layer)
                let shoulder=place.apply(pose.boneHead(saved.bones[arm[0]]))
                let elbow=place.apply(pose.boneTail(saved.bones[arm[0]]))
                let wrist=place.apply(pose.boneTail(saved.bones[arm[1]]))
                let palm=place.apply(pose.boneTail(saved.bones[arm[2]]))
                check(shoulder.distance(to:torso.apply(saved.layers[layer].pivot))<1e-6,"the sleeve meets the shoulder seam")
                check(abs(shoulder.distance(to:elbow)-saved.bones[arm[0]].length)<1e-6 &&
                      abs(elbow.distance(to:wrist)-saved.bones[arm[1]].length)<1e-6,"arm links keep their length")
                if frame==13 {
                    let reach=(wrist.x-waist.x)*facing
                    let corridor:ClosedRange<Double> = label=="近臂" ? -26 ... -6 : 35 ... 56
                    check(corridor.contains(reach) && palm.y>wrist.y && abs(palm.x-wrist.x)<3,
                          "a relaxed palm falls alongside the thigh, even on a mirrored actor")
                }
            }
        }
    }

    static func supportChecks() throws {
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let reply=Data(TurnaroundFixture.quarterReply(style).utf8)
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:reply)
            guard var model=source.pieces.first?.portrait,let base=model.figure else { throw DirectorFigure.invalid }
            model.style=style
            for stance in [-10,0,10] {
                let figure=DirectorFigure(cut:base.cut,coat:base.coat,trousers:base.trousers,accent:base.accent,
                    metal:base.metal,build:base.build,stance:stance,hem:base.hem,emblem:base.emblem)
                model.figure=figure
                for view in [DirectorPortrait.View.right,.front,.left,.back] {
                    model.view=view
                    let parts=try figure.parts(model,speaking:false)
                    guard let near=parts.first(where:{ $0.joint=="近腿" }),let far=parts.first(where:{ $0.joint=="远腿" }),
                          let a=parts.first(where:{ $0.joint=="近臂" }),let b=parts.first(where:{ $0.joint=="远臂" }),
                          let n=near.limb,let f=far.limb else { throw DirectorFigure.invalid }
                    let mid=near.pivot.lerp(far.pivot,0.5)
                    let shoulder=(a.pivot.y-b.pivot.y)/(a.pivot.x-b.pivot.x)
                    let hips=(near.pivot.y-far.pivot.y)/(near.pivot.x-far.pivot.x)
                    check(n.end?.y==0 && f.end?.y==0,"each weight shift leaves both soles planted")
                    if stance==0 {
                        check(abs(mid.x)<1e-7 && abs(hips)+abs(shoulder)<1e-7,"neutral stance has level shoulders and pelvis")
                        continue
                    }
                    let direction:Double = view == .left || view == .back ? -1 : 1
                    check(mid.x*direction*Double(stance)>100 && hips*shoulder < -0.008,
                          "the pelvis leads the weight shift and opposes the shoulder slope in every view")
                    let nearBend=n.hinge.distance(to:near.pivot.lerp(n.tip,0.5))
                    let farBend=f.hinge.distance(to:far.pivot.lerp(f.tip,0.5))
                    check(stance>0 ? nearBend*3<farBend : farBend*3<nearBend,
                          "the carrying knee straightens while the free knee relaxes")
                }
            }

            model.figure=base
            model.view = style == .ink ? .left : .right
            let parts=try base.parts(model,speaking:false)
            let actor=style == .ink ? 1 : 0
            let facing:Double = style == .anime ? 1 : -1
            var p=Project(name:"行礼")
            p.fps=24
            p.duration=2
            let rig=try DirectorStage.install(.drawing(parts),name:"旅客",index:actor,original:Project(),into:&p)
            DirectorStage.act(rig,"静候",actor,50,0,0,&p,screenFacing:facing)
            for frame in 0...24 {
                DirectorStage.act(rig,"鞠躬",actor,50,Double(frame)/24,Double(frame+1)/24,&p,screenFacing:facing)
            }
            DirectorStage.act(rig,"静候",actor,50,0,26.0/24,&p,screenFacing:facing)
            let saved=try ProjectFile.decode(JSONEncoder().encode(p))
            try bowLandmarks(rig,in:saved,facing:facing)
            guard let closed=parts.first(where:{ $0.joint=="头" }) else { throw DirectorFigure.invalid }
            let open=try model.head(at:closed.pivot,speaking:true)
            for raising in [false,true] {
                check(model.inclinationRelief(closed,look:nil,raising:raising) != nil &&
                      model.inclinationRelief(open,look:nil,raising:raising)==nil,
                      "a dialogue mouth stays registered on a speaking head")
            }
            guard let head=rig.joints["头"],let arm=rig.joints["近臂"] else { throw DirectorFigure.invalid }
            func ink(_ i:Int,_ frame:Double) throws -> VectorArt {
                let pose=Pose(project:saved,time:frame/24)
                guard let art=VectorPointPose(layer:saved.layers[i],pose:pose)?.canvas else { throw DirectorFigure.invalid }
                return art
            }
            let rest=try ink(head,0).bounds.center,low=try ink(head,13).bounds.center
            check((low.x-rest.x)*facing>45 && low.y>rest.y+4,"the head travels forward and down about the hips")
            let down=try ink(arm,7).bounds.center,up=try ink(arm,19).bounds.center
            check(down.distance(to:up)>3,"hands trail the torso through equal angles on the return")
            for label in ["近腿","远腿"] {
                guard let i=rig.joints[label] else { throw DirectorFigure.invalid }
                let reference=PointEditing.points(in:try ink(i,0)).map(\.position)
                var peak=0.0,between=0.0
                for tick in 1...52 {
                    let points=PointEditing.points(in:try ink(i,Double(tick)/2))
                    guard points.count==reference.count else { throw DirectorFigure.invalid }
                    let delta=points.indices.map { reference[$0].distance(to:points[$0].position) }.max() ?? .infinity
                    if tick.isMultiple(of:2) { peak=max(peak,delta) } else { between=max(between,delta) }
                }
                check(peak<1e-6 && between<0.18,"full leg stays planted through the cut, including subframes \(peak), \(between)")
            }
        }
        try bowFilmChecks()
    }

    static func bowFilmChecks() throws {
        var board=TurnaroundFixture.board
        board.originalLook?.style = .ink
        board.shots[1].moves=["鞠躬"]
        board.shots[1].beat="检票员向旅客鞠躬"
        board.shots[1].gestureTiming=[.init(actor:0,start:10,end:90,strength:80)]
        let source=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.quarterReply(.ink).utf8))
        guard var model=source.pieces.first?.portrait,let figure=model.figure else { throw DirectorFigure.invalid }
        model.style = .ink
        model.view = .right
        let parts=try figure.parts(model,speaking:false)
        let scene=try JSONDecoder().decode(DirectorScenery.self,from:Data(TurnaroundFixture.setReply("platform").utf8)).settled().scene
        let film=try DirectorStage.compile(board,brief:"雨站。检票员向旅客鞠躬，起身静候。全身入镜。",seconds:6,
            sources:[.drawing(parts)],original:Project(),originalSets:["雨站":scene])
        let saved=try ProjectFile.decode(JSONEncoder().encode(film))
        let notes=try DirectorStage.gestureNotes(board,seconds:6,in:saved)
        check(saved.layers.filter { $0.tags.contains("director:paving-reflection") }.count==2,
              "the staged wet location receives the bowing figure after stance correction")
        guard let projected=saved.layers.first(where:{ $0.name=="影形 · 检票员 · 躯干" }),
              let crown=saved.layers.first(where:{ $0.name=="影形 · 检票员 · 头" }),
              let strands=saved.layers.first(where:{ $0.tags.contains("director:cast-locks") }) else {
            throw DirectorFigure.invalid
        }
        check(crown.pointAnimation==nil && strands.hasPointKeys,
              "wind moves the projected locks without duplicating eye keys")
        check(notes.count==1 && notes[0].contains("鞠躬"),"the staged bow retains the director's timing and gain")
        guard let head=saved.layers.first(where:{ $0.name=="检票员 · 头" }),let rest=head.art,
              let eyes=parts.first(where:{ $0.joint=="头" })?.eyeGroups,eyes.count==2,
              let motion=head.pointAnimation else { throw DirectorFigure.invalid }
        for eye in eyes {
            func read(_ frame:Int) throws -> (height:Double,aim:Double) {
                guard let points=motion.positions(at:Double(frame)/24),
                      let ink=rest.replacingPositions(points) else { throw DirectorFigure.invalid }
                func box(_ i:Int) -> Rect {
                    let shape=VectorArt(shapes:[ink.shapes[eye.first+i]])
                    return Rect.bounding(points:PointEditing.points(in:shape).map(\.position))
                }
                let white=box(1),iris=box(2)
                return (white.height,(iris.center.y-white.center.y)/white.height)
            }
            let start=try read(49),early=try read(58),low=try read(72),late=try read(85),end=try read(94)
            check(start==end && low.height<start.height*0.65 && low.height>start.height*0.4,
                  "both eyes lower with the bow, staying open and returning to rest within the cue")
            check(early.aim>late.aim && early.height>low.height,
                  "the glance leads the torso at matching angles on descent and recovery")
        }
        guard let peak=motion.positions(at:72.0/24),let ink=rest.replacingPositions(peak) else {
            throw DirectorFigure.invalid
        }
        for eye in eyes {
            guard let a=eye.boxes(in:rest),let b=eye.boxes(in:ink) else { throw DirectorFigure.invalid }
            check(b.eye.center.y>a.eye.center.y+2 && b.brow.maxY<b.eye.minY,
                  "the tilted sockets drop while the eyebrow remains clear of the lid")
        }
        guard let torso=saved.layers.first(where:{ $0.name=="检票员 · 躯干" }),let art=torso.art,let track=torso.pointAnimation,
              let apex=track.positions(at:72.0/24),let before=track.positions(at:47.0/24),let after=track.positions(at:96.0/24)
              else { throw DirectorFigure.invalid }
        let base=PointEditing.points(in:art).map(\.position)
        check(projected.pointAnimation==track && projected.boundBoneIDs==torso.boundBoneIDs,
              "the projected coat carries the final animated hem and torso binding")
        let drop=base.indices.filter { base[$0].y>art.bounds.maxY-20 }.map { base[$0].distance(to:apex[$0]) }
        check(before==base && after==base && (drop.max() ?? 0)>15,"the long hem hangs below the hip and resets outside the bow")
        check(base.indices.filter { base[$0].y<=torso.pivot.y }.allSatisfy { apex[$0]==base[$0] },
              "the coat bend cannot distort a collar or lapel")
    }

    static func shoulderChecks() throws {
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let record=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.quarterReply(style).utf8))
            guard var head=record.pieces.first?.portrait,let spec=head.figure else { throw DirectorFigure.invalid }
            check(spec.ease==nil && DirectorFigure.instructions.contains("figure.ease") &&
                  DirectorPortrait.Request.figureDirections.contains("figure.ease"),
                  "old figures omit garment ease and both model routes can request it")
            head.figure?.ease=11
            let invalid=try JSONEncoder().encode(head)
            do {
                _=try DirectorPortrait.Request.figureDocument(invalid)
                check(false,"reject invalid garment ease")
            } catch let failure as DirectionFailure {
                check(failure.message.contains("ease"),"measurement request checks garment ease")
            }
            head.style=style
            for view:DirectorPortrait.View in [.right,.left,.front,.back] {
                head.view=view
                var sizes=[Double](),widths=[Double]()
                var base=[DirectorPart]()
                for ease in [-10,0,10] {
                    head.figure?.ease=ease
                    guard let outfit=head.figure else { throw DirectorFigure.invalid }
                    let parts=try outfit.parts(head,speaking:false)
                    if base.isEmpty { base=parts }
                    let same=zip(base,parts).allSatisfy { a,b in
                        guard a.joint==b.joint,a.pivot==b.pivot,a.fingers==b.fingers else { return false }
                        return a.limb?.hinge==b.limb?.hinge && a.limb?.tip==b.limb?.tip && a.limb?.end==b.limb?.end
                    }
                    check(same,"fit never changes bone lengths, knuckles or registration between garments")
                    guard let arm=parts.first(where:{ $0.joint=="近臂" }),
                          let body=parts.first(where:{ $0.joint=="躯干" }) else { throw DirectorFigure.invalid }
                    // Measure horizontal sections through the ink, not the
                    // flare of the coat or the width of a waving hand.
                    func span(_ piece:DirectorPart,_ y:Double) -> Double {
                        let ring=Array(HTMExport.flatten(piece.art.shapes[0].commands).joined())
                        let xs=zip(ring,ring.dropFirst()).compactMap { a,b -> Double? in
                            guard (a.y<y) != (b.y<y) else { return nil }
                            return a.x+(b.x-a.x)*((y-a.y)/(b.y-a.y))
                        }
                        return (xs.max() ?? 0)-(xs.min() ?? 0)
                    }
                    sizes.append(span(arm,arm.pivot.y+20))
                    widths.append(span(body,arm.pivot.y+34))
                    if ease==0 {
                        var legacy=head
                        legacy.figure=spec
                        let prior=try spec.parts(legacy,speaking:false)
                        check(prior.map(\.art)==parts.map(\.art),"zero ease and the missing field draw the same contours")
                    }
                }
                check(sizes[2]>sizes[1]+3 && sizes[1]>sizes[0]+3 &&
                      widths[2]>widths[1]+2 && widths[1]>widths[0]+2,
                      "a looser cut adds sleeve and chest room in \(view) \(style) \(sizes) \(widths)")
                try shoulderMotion(base)
            }
            // A tight sleeve on a narrow, sloped shoulder has the least
            // fabric left to cover the socket when reaching overhead.
            var narrow=head
            narrow.size=76
            narrow.anatomy = .init(legs:-10,reach:-10,hips:10,shoulderSlope:-10)
            let coat=DirectorFigure(cut:spec.cut,coat:spec.coat,trousers:spec.trousers,accent:spec.accent,
                                    metal:spec.metal,build:-10,stance:-10,hem:-10,emblem:spec.emblem,ease:-10)
            narrow.figure=coat
            for view:DirectorPortrait.View in [.front,.right] {
                narrow.view=view
                try shoulderMotion(coat.parts(narrow,speaking:false))
            }
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
                try exportShoulders(style,to:URL(fileURLWithPath:path,isDirectory:true))
            }
        }
    }

    static func shoulderMotion(_ parts:[DirectorPart]) throws {
        var p=Project(name:"提肩")
        let rig=try DirectorStage.install(.drawing(parts),name:"演员",index:0,original:Project(),into:&p)
        guard let body=rig.joints["躯干"],let head=rig.joints["头"],
              let spec=parts.first(where:{ $0.joint=="头" })?.portrait,
              let ink=p.layers[body].art else { throw DirectorFigure.invalid }
        guard let mark=DirectorFigure.Shoulder.registration(spec,p.layers[body]),!mark.badge.isEmpty else {
            throw DirectorFigure.invalid
        }
        var edited=p.layers[body]
        edited.art?.shapes[0].commands[0] = .move(edited.pivot)
        check(DirectorFigure.Shoulder.registration(spec,edited)==nil,"an edited bodice keeps its own pose")
        if spec.view == .right {
            var lit=p,look=TurnaroundFixture.look
            lit.fps=24
            lit.duration=1
            look.style=spec.style
            look.key = .upperRight
            lit.layers[rig.base].anim.scaleX.setKey(time:0,value:-1)
            try DirectorStage.installCharacterLight(look,rig:rig,actor:0,parts:parts,angles:[:],
                                                    cuts:[0..<24],allowOverlays:true,in:&lit)
            let saved=try ProjectFile.decode(JSONEncoder().encode(lit))
            let mask=saved.layers.first { $0.name==p.layers[body].name+" · 轮廓光遮片" }
            check(mask?.smartShapes==p.layers[body].smartShapes,"the displaced light stencil pulls with the shoulder")
            if spec.style == .anime {
                guard let glow=saved.layers.first(where:{ $0.parentID==p.layers[head].id && $0.tags.contains("director:edge-light") }),
                      let center=glow.art?.shapes.first?.gradient?.start,let mask else { throw DirectorFigure.invalid }
                check(center.x<0.5 && mask.anim.x.value(at:0)>0,
                      "the local falloff and shoulder shift mirror together under a right-hand stage key")
            }
        }
        for name in ["近臂","远臂"] {
            guard let index=rig.joints[name],let chain=rig.drawnLimbs[name],
                  let arm=parts.first(where:{ $0.joint==name }),let limb=arm.limb,
                  let sleeve=DirectorFigure.Sleeve(arm,head:spec) else { throw DirectorFigure.invalid }
            let driver=p.bones[chain[0]].id
            let layer=p.layers[index]
            guard let shoulder=layer.smartShapes?.first(where:{ $0.driver==driver }),
                  let shirt=p.layers[body].smartShapes?.first(where:{ $0.driver==driver }) else { throw DirectorFigure.invalid }
            let points=PointEditing.points(in:arm.art),cloth=PointEditing.points(in:ink)
            if spec.view == .right,let digits=arm.fingers {
                // Simulate a saved drawing with fewer sleeve contours
                // before the palm and the original registered digits.
                var previous=arm.art
                previous.shapes.remove(at:5)
                let shifted=digits.map { DirectorPart.Finger(first:$0.first-1,count:$0.count,base:$0.base,tip:$0.tip) }
                let old=arm.withArt(previous).withFingers(shifted)
                check(DirectorFigure.Sleeve(old,head:spec)==nil && DirectorFigure.foldedHand(old,head:spec) != nil,
                      "a legacy sleeve does not disable the matched hand or inherit a new armhole")
            }
            check(shoulder.stops.allSatisfy({ stop in stop.indices.allSatisfy {
                points[$0].ref.shape<sleeve.shapeCount && points[$0].position.y<limb.hinge.y-15
            } }) && shirt.stops.allSatisfy({ stop in stop.indices.allSatisfy {
                cloth[$0].position.y<p.layers[body].pivot.y
            } }),"correction stops clear of elbow, hand, waist and coattails")
            var film=p
            for (frame,degrees) in [0.0,-90,0,90,0,-135,0,135,0].enumerated() {
                let time=Double(frame)/24
                film.bones[chain[0]].anim.rotation.setKey(time:time,value:degrees,easing:.linear)
                film.bones[chain[1]].anim.rotation.setKey(time:time,value:degrees*0.87,easing:.linear)
            }
            let saved=try ProjectFile.decode(JSONEncoder().encode(film))
            let active=saved.layers[index],coat=saved.layers[body]
            var rigid=active
            rigid.smartShapes?.removeAll { $0.driver==driver }
            let neck=saved.layers[head].pivot
            for frame in [0.0,0.5,1,2,3,3.5,4,5,7,8] {
                let pose=Pose.unprojected(project:saved,time:frame/24)
                guard let art=VectorPointPose(layer:active,pose:pose)?.canvas,
                      let original=VectorPointPose(layer:rigid,pose:pose)?.canvas,
                      let jacket=VectorPointPose(layer:coat,pose:pose)?.canvas else { throw DirectorFigure.invalid }
                let cap=VectorArt(shapes:[art.shapes[0]])
                let seam=DirectorDrawing.Retouch.paintCoverage(cap,tolerance:0)
                let shirt=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[jacket.shapes[0]]),tolerance:0)
                check((0...12).allSatisfy { i in
                    let position=neck.lerp(arm.pivot,Double(i)/12)
                    return seam(position) || shirt(position)
                },"no hole between neck and shoulder during the lift")
                check(art.shapes[sleeve.shapeCount...]==original.shapes[sleeve.shapeCount...],
                      "the upper arm correction never changes a single hand control")
                if frame.truncatingRemainder(dividingBy:2) != 0 {
                    let moved=PointEditing.points(in:jacket)
                    let badge=cloth.indices.filter { mark.badge.contains(cloth[$0].ref.shape) }
                    guard let first=badge.first else { throw DirectorFigure.invalid }
                    let shift=moved[first].position-cloth[first].position
                    check(badge.allSatisfy { (cloth[$0].position+shift).distance(to:moved[$0].position)<1e-6 },
                          "the pinned emblem can shift with the cloth but never distort")
                    let a=PointEditing.points(in:cap)
                    let b=PointEditing.points(in:VectorArt(shapes:[original.shapes[0]]))
                    let raised=zip(a,b).contains { $1.position.y-$0.position.y>1 }
                    let pulled=zip(PointEditing.points(in:jacket),cloth).contains { $1.position.y-$0.position.y>1 }
                    check(raised && pulled,"sleeve cap and armhole rise together at integer and half exposures")
                    check(HTMExport.flatten(art.shapes[5].commands).joined().allSatisfy(seam),
                          "the moving shoulder glint stays within the outline")
                } else {
                    check(art==original && jacket==ink,"sleeve and jacket both settle to rest on neutral keys")
                }
            }
        }
    }

    /// Use evaluated points after a native project round trip. Arrange
    /// three still poses on paper, without any rendered image layers.
    static func exportShoulders(_ style:DirectorBoard.OriginalLook.Style,to folder:URL) throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        for fit in [false,true] {
            var sheet=Project(name:"肩线")
            sheet.canvasWidth=1920
            sheet.canvasHeight=1080
            let paper=Shapes.rect(Rect(minX:0,minY:0,maxX:1920,maxY:1080))
            sheet.layers.append(DirectorStage.vector("纸",[VectorShape(fillHex:"#F5F2ED",commands:paper)],-1))
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.quarterReply(style).utf8))
            guard var head=source.pieces.first?.portrait,head.figure != nil else { throw DirectorFigure.invalid }
            head.style=style
            var look=TurnaroundFixture.look
            look.style=style
            for col in 0..<3 {
                if fit { head.figure?.ease=(col-1)*10 }
                guard let figure=head.figure else { throw DirectorFigure.invalid }
                head.view=fit || col==0 ? .front : .right
                let parts=try DirectorDrawing.finishFaceVolume(figure.parts(head,speaking:false),look:look,angle:fit || col==0 ? .front : nil).parts
                var p=Project(name:"招手")
                p.fps=24
                p.duration=2
                let rig=try DirectorStage.install(.drawing(parts),name:"旅客",index:0,original:Project(),into:&p)
                DirectorStage.act(rig,"挥手",0,50,!fit && col==2 ? 0.47 : 0,0,&p)
                let saved=try ProjectFile.decode(JSONEncoder().encode(p))
                let pose=Pose.unprojected(project:saved,time:0)
                guard let socket=rig.joints["头"],let root=pose.layerTransform[saved.layers[rig.base].id] else { throw DirectorFigure.invalid }
                let center=Vec2(Double(fit ? 320+col*640 : [315,918,1490][col]),310)
                let place=AffineTransform.translation(center)*AffineTransform.scale(3,3)*AffineTransform.translation(-root.apply(saved.layers[socket].pivot))
                for layer in saved.layers.filter({ $0.parentID==saved.layers[rig.base].id }).sorted(by:{ $0.order<$1.order }) {
                    guard let art=VectorPointPose(layer:layer,pose:pose)?.canvas else { throw DirectorFigure.invalid }
                    let posed=art.transformed(by:place)
                    if layer.name.hasSuffix("臂") {
                        let box=posed.bounds
                        check(box.minX>0 && box.maxX<1920 && box.minY>0 && box.maxY<1080,
                              "the comparison keeps both hands in frame")
                    }
                    sheet.layers.append(DirectorStage.vector(layer.name,posed.shapes,sheet.layers.count))
                }
            }
            let name=style.rawValue+(fit ? "松量.svg" : "肩线.svg")
            try StandaloneSVG.encode(sheet,time:0).write(to:folder.appendingPathComponent(name))
        }
    }

    /// Compare the same baked wave with and without a registered palm.
    /// Show the wrist upright so its outline can be compared independently
    /// of the arm's planar rotation. Both rows include the actual cuff.
    static func wristSheet(_ flat:Project,_ turned:Project,rig:DirectorStage.Rig,
                           handStart:Int,style:DirectorBoard.OriginalLook.Style,to folder:URL) throws {
        guard let arm=rig.joints["近臂"],let sleeve=rig.joints["近袖口"],
              let bones=rig.drawnLimbs["近臂"],bones.count==3 else { throw DirectorFigure.invalid }
        var sheet=Project(name:"转腕")
        sheet.canvasWidth=1920
        sheet.canvasHeight=1080
        let paper=Shapes.rect(Rect(minX:0,minY:0,maxX:1920,maxY:1080))
        sheet.layers.append(DirectorStage.vector("纸",[VectorShape(fillHex:"#F4EFE5",commands:paper)],-1))
        for (row,saved) in [flat,turned].enumerated() {
            for (i,frame) in [0,10,16,21,39].enumerated() {
                let pose=Pose.unprojected(project:saved,time:saved.frameClock.seconds(frame))
                let layer=saved.layers[arm]
                guard let a=VectorPointPose(layer:layer,pose:pose)?.canvas,
                      let b=VectorPointPose(layer:saved.layers[sleeve],pose:pose)?.canvas,
                      let place=pose.layerTransform[layer.id] else { throw DirectorFigure.invalid }
                let hand=VectorArt(shapes:Array(a.shapes[handStart...])+b.shapes)
                let wrist=place.apply(pose.boneTail(saved.bones[bones[1]]))
                let axis=place.apply(pose.boneTail(saved.bones[bones[2]]))-wrist
                let center=Vec2(Double(192+i*384),Double(302+row*540))
                let rotation=AffineTransform.rotation(radians:-Double.pi/2-atan2(axis.y,axis.x))
                let scale=style == .ink ? 6.7 : 7.5
                let map=AffineTransform.translation(center)*AffineTransform.scale(scale,scale)*rotation*AffineTransform.translation(-wrist)
                let ink=hand.transformed(by:map)
                sheet.layers.append(DirectorStage.vector("手",ink.shapes,row*5+i))
            }
        }
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try StandaloneSVG.encode(sheet,time:0).write(to:folder.appendingPathComponent(style.rawValue+"转腕.svg"))
    }

    static func wristTurnChecks() throws {
        for style in DirectorBoard.OriginalLook.Style.allCases {
            var board=TurnaroundFixture.board
            board.shots=[board.shots[1]]
            guard var look=board.originalLook else { throw DirectorFigure.invalid }
            look.style=style
            let record=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.quarterReply(style).utf8))
            guard var head=record.pieces.first?.portrait,let figure=head.figure else { throw DirectorFigure.invalid }
            head.view = .right
            head.style=style
            let parts=try DirectorDrawing.finishLinework(figure.parts(head,speaking:false),look:look).parts
            var p=Project(name:"转腕")
            p.fps=24
            p.duration=2
            let rig=try DirectorStage.install(.drawing(parts),name:"检票员",index:0,original:Project(),into:&p)
            guard let index=rig.joints["近臂"],let arm=parts.first(where:{ $0.joint=="近臂" }),
                  let turn=DirectorFigure.WristTurn(arm,head:head) else { throw DirectorFigure.invalid }
            let clock=p.frameClock
            for frame in 0..<48 { DirectorStage.act(rig,"挥手",0,50,Double(frame)/47,clock.seconds(frame),&p) }
            func bake(_ script:DirectorBoard,measure:Bool=true,hold:Bool=false,
                      matches:[Int:FilmActionMatch.Pair]=[:],walks:[FilmWalkMatch.Run]=[]) throws -> Layer {
                var layer=p.layers[index]
                let cuts=script.shots.count==1 ? [0..<48] : [0..<24,24..<48]
                let owners=Array(repeating:hold ? ["伞":0] : [:],count:cuts.count)
                try DirectorStage.bakeFingers(arm,layer:&layer,board:script,actor:0,cuts:cuts,owners:owners,
                                              carryRun:nil,matches:matches,walks:walks,clock:clock,head:measure ? head : nil)
                return layer
            }
            var film=p,plain=p
            film.layers[index]=try bake(board)
            plain.layers[index]=try bake(board,measure:false)
            let saved=try ProjectFile.decode(JSONEncoder().encode(film))
            let control=try ProjectFile.decode(JSONEncoder().encode(plain))
            let layer=saved.layers[index],reference=control.layers[index]
            guard let track=layer.pointAnimation,let original=reference.pointAnimation else { throw DirectorFigure.invalid }
            let tag=DirectorFigure.WristTurn.tag
            check(layer.tags.contains(tag) && !reference.tags.contains(tag) &&
                  layer.boundBoneIDs==reference.boundBoneIDs && layer.smartShapes==reference.smartShapes &&
                  layer.art==reference.art,"only the registered palm gets depth, with identical bones, ink and shoulder")
            let points=PointEditing.points(in:arm.art)
            let rest=points.map(\.position)
            let body=points.indices.filter { points[$0].ref.shape<turn.palmShapes.lowerBound }
            // Intersect the ink of the palm contour, not its control
            // handles or the unchanged heel hidden inside the cuff.
            func width(_ ink:[Vec2]) -> Double {
                guard let art=arm.art.replacingPositions(ink) else { return 0 }
                let shape=art.shapes[turn.palmShapes.lowerBound]
                let ring=Array(HTMExport.flatten(shape.commands).joined())
                let center=turn.wrist+turn.along*(0.74*turn.length)
                let x=zip(ring,ring.dropFirst()).compactMap { a,b -> Double? in
                    let start=(a-center).dot(turn.along),end=(b-center).dot(turn.along)
                    guard (start<0) != (end<0) else { return nil }
                    return a.lerp(b,start/(start-end)).dot(turn.across)
                }
                return (x.max() ?? 0)-(x.min() ?? 0)
            }
            func positions(_ animation:VectorPointAnimation,_ frame:Int) throws -> [Vec2] {
                guard let ink=animation.positions(at:clock.seconds(frame)) else { throw DirectorFigure.invalid }
                return ink
            }
            let restWidth=width(rest)
            let edge=try positions(track,10),open=try positions(track,21)
            check(width(edge)>0.52*restWidth && width(edge)<0.8*restWidth && width(open)>0.93*restWidth,
                  "lift then expose the broad plane in \(style) \(width(edge)), \(width(open)), rest \(restWidth)")
            var mirrored=head
            mirrored.view = .left
            let reflection=arm.lookingLeft()
            var opposite=p.layers[index]
            opposite.art=reflection.art
            try DirectorStage.bakeFingers(reflection,layer:&opposite,board:board,actor:0,cuts:[0..<48],owners:[[:]],
                                          carryRun:nil,matches:[:],walks:[],clock:clock,head:mirrored)
            guard let mirror=opposite.pointAnimation,opposite.tags.contains(tag) else { throw DirectorFigure.invalid }
            for frame in 0..<48 {
                let pose=try positions(track,frame)
                let other=try positions(mirror,frame)
                check(zip(pose,other).allSatisfy { Vec2(-$0.x,$0.y).distance(to:$1)<1e-6 },
                      "each reflected palm and fingernail follows the same clock")
                guard let ink=arm.art.replacingPositions(pose) else { throw DirectorFigure.invalid }
                func covers(_ i:Int) -> (Vec2)->Bool {
                    DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[ink.shapes[i]]),tolerance:0)
                }
                let base=covers(turn.palmShapes.lowerBound)
                for (d,finger) in turn.digits.enumerated() {
                    let edge=HTMExport.flatten(ink.shapes[finger.first].commands).joined()
                    check(edge.contains(where:base),"finger base keeps overlapping the palm")
                    if d==0 { continue }
                    let nail=HTMExport.flatten(ink.shapes[finger.first+2].commands).joined()
                    check(nail.allSatisfy(covers(finger.first)),"the nail stays inside digit \(d) at \(frame) in \(style)")
                }
                check(body.allSatisfy { pose[$0]==rest[$0] },"turn leaves sleeve, elbow and shoulder in place")
                if frame==0 || frame==47 { check(pose==rest,"exact hand reset on each end of the cut") }
            }
            let edited=turn.palmShapes.lowerBound
            var changed=arm.art
            changed.shapes[edited].commands[0] = .move(arm.pivot)
            check(DirectorFigure.WristTurn(arm.withArt(changed),head:head)==nil,"preserve a repainted palm")
            let loaded=try bake(board,hold:true)
            check(!loaded.tags.contains(tag),"no roll during a grip")
            var pair=board
            pair.shots+=board.shots
            let match=FilmActionMatch.Pair(incoming:1,actor:0,gesture:.wave,start:0,last:47)
            let across=try bake(pair,matches:[0:match,1:match])
            for i in pair.shots.indices { pair.shots[i].moves[0]="前行挥手" }
            let run=FilmWalkMatch.Run(actor:0,shots:0...1,times:[0,24,47],travel:[0,60,120],tangents:[2,2,2],
                                      firstX:0,direction:1,alternateCadence:false)
            let walk=try bake(pair,walks:[run])
            guard let a=across.pointAnimation,let b=walk.pointAnimation else { throw DirectorFigure.invalid }
            for frame in [0,10,18,23,24,25,33,39,47] {
                let continuous=try positions(track,frame),cut=try positions(a,frame),walking=try positions(b,frame)
                check(continuous==cut && continuous==walking,"match and walk use the same wrist clock on both sides of a cut")
            }
            var quiet=board
            quiet.shots[0].gestureTiming=[.init(actor:0,start:20,end:80,strength:45)]
            guard let timed=try bake(quiet).pointAnimation else { throw DirectorFigure.invalid }
            let before=try positions(timed,8),after=try positions(timed,40)
            let widths=try (0..<48).map { width(try positions(timed,$0)) }
            check(before==rest && after==rest && widths.min()!>width(edge) && widths.min()!<restWidth*0.98,
                  "a quiet timed farewell rolls less and stays within its cue")
            let flat=try positions(original,10)
            let theta=DirectorFigure.Wave(phase:10.0/47,gain:1).wristRoll
            for d in 1...4 {
                let nail=turn.digits[d].first+2
                let slots=points.indices.filter { points[$0].ref.shape==nail }
                let base=slots.map { turn.project(flat[$0],digit:d,angle:theta).dot(turn.across) }
                let shifted=slots.map { edge[$0].dot(turn.across) }
                func span(_ a:[Double]) -> Double { (a.max() ?? 0)-(a.min() ?? 0) }
                check(!base.isEmpty && span(shifted)<0.8*span(base) &&
                      base.reduce(0,+)-shifted.reduce(0,+)>0.2*Double(slots.count),
                      "a glint sits above the finger axis and narrows before reaching the edge")
            }
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
                try wristSheet(control,saved,rig:rig,handStart:turn.palmShapes.lowerBound,style:style,
                               to:URL(fileURLWithPath:path,isDirectory:true))
            }
        }
    }

    static func figureChecks() throws {
        try wristTurnChecks()
        try shoulderChecks()
        try armShadowStyleChecks()
        try supportChecks()
        if ProcessInfo.processInfo.environment["ANIMUSE_FIGURE_MATRIX"]=="1" {
            try figureMatrix(DirectorBoard.OriginalLook.Style.allCases)
        }
        for style in DirectorBoard.OriginalLook.Style.allCases {
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            let data=Data(TurnaroundFixture.figureReply(style).utf8)
            var partsByAngle=[[DirectorPart]]()
            for angle in [nil,DirectorBoard.ActorAngle.front,.back] {
                guard let request=DirectorPortrait.Request(board,actor:0,angle:angle,previous:partsByAngle.first)
                    else { throw DirectorFigure.invalid }
                var actor=try JSONDecoder().decode(DirectorDrawing.self,from:data)
                if angle != nil { actor.pieces=[.init(part:"头",x:0,y:-416,paths:[])] }
                try request.apply(to:&actor.pieces)
                let drawn=try actor.parts()
                let saved=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(drawn))
                check(DirectorPart.fingerArms(saved)==["近臂","远臂"],"five registered fingers on each hand survive saving")
                try DirectorStage.requireHandshakeArm(true,in:saved)
                try DirectorDrawing.requireArm(true,in:saved)
                try DirectorBoard.requirePairLegs(saved)
                try DirectorDrawing.requireOriginalArtQuality(saved,angle:angle)
                guard var head=saved.first(where:{ $0.joint=="头" })?.portrait,let figure=head.figure else { throw DirectorFigure.invalid }
                if let angle,let primary=partsByAngle.first {
                    check(figure==request.source?.figure,"approved costume and measurements drive each angle")
                    try DirectorDrawing.requireOriginalViewIdentity(saved,against:primary,angle:angle)
                } else {
                    head.view = .left
                    let left=try figure.parts(head,speaking:false)
                    try figureWaveChecks(saved,actor:0)
                    try figureWaveChecks(left,actor:1)
                    let arm=saved.first { $0.joint=="近臂" }
                    check(left.first { $0.joint=="近臂" }?.art==arm?.lookingLeft().art &&
                          DirectorPart.fingerArms(left)==["近臂","远臂"],"left-facing arm and knuckle registration")
                    var mixed=actor.pieces+[DirectorDrawing.Piece(part:"躯干",x:0,y:-300,paths:[])]
                    check((try? request.apply(to:&mixed))==nil,"reject an ambiguous second torso")
                }
                if angle != .back {
                    var speech=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:data)
                    speech.pieces=actor.pieces
                    if angle == .front {
                        let front=try speech.checkedFrontAngleParts()
                        check(front.first(where:{ $0.joint=="头" })?.frontMouths?.count==4,"full figure front dialogue")
                    } else {
                        let talking=try speech.checked()
                        check(talking.poses.count==4 && talking.guide?.pupilInk==3,"full figure profile dialogue")
                    }
                }
                partsByAngle.append(saved)
            }
            guard let look=board.originalLook else { throw DirectorFigure.invalid }
            if style == .anime,let path=ProcessInfo.processInfo.environment["ANIMUSE_WAVE_EXPORT"] {
                try exportFigureWave(partsByAngle[0],board:board,into:URL(fileURLWithPath:path,isDirectory:true))
            }
            if style == .anime,let path=ProcessInfo.processInfo.environment["ANIMUSE_SET_EXPORT"] {
                try exportFigureWave(partsByAngle[0],board:board,into:URL(fileURLWithPath:path,isDirectory:true),
                                     setting:TurnaroundFixture.setReply("platform"),frames:68..<69)
            }
            let project=try DirectorStage.turnaround(name:"检票员",primary:partsByAngle[0],front:partsByAngle[1],
                back:partsByAngle[2],look:look,allowOverlays:true)
            let reopened=try ProjectFile.decode(JSONEncoder().encode(project))
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
                let dir=URL(fileURLWithPath:path,isDirectory:true)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                try StandaloneSVG.encode(reopened,time:0).write(to:dir.appendingPathComponent(style.rawValue+"全身.svg"))
            }
        }
        let reply=TurnaroundFixture.figureReply(.anime)
        for wire in [reply.replacingOccurrences(of:"324D70",with:"12GG00"),reply.replacingOccurrences(of:"-4,",with:"-11,")] {
            check((try? JSONDecoder().decode(DirectorDrawing.self,from:Data(wire.utf8)))==nil,"invalid garment controls")
        }
    }

    /// Verify the geometry in a profile's own coordinate system. The
    /// pointed temporal corner, iris and nose change sides together.
    static func profileChecks() throws {
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
            try portraitProof(in:URL(fileURLWithPath:path,isDirectory:true),profile:true)
        }
        let pivot=Vec2(0,-350)
        for style in DirectorBoard.OriginalLook.Style.allCases {
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            let data=Data(TurnaroundFixture.figureReply(style).utf8)
            var drawing=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:data)
            guard let request=DirectorPortrait.Request(board,actor:0) else { throw DirectorPortrait.invalid }
            try request.apply(to:&drawing.pieces)
            let speech=try drawing.checked()
            guard let look=board.originalLook else { throw DirectorPortrait.invalid }
            let lit=try DirectorDrawing.finishFaceVolume(speech.parts,look:look)
            guard lit.planes==1,let head=lit.parts.first(where:{ $0.joint=="头" }),var model=head.portrait,
                  let guide=speech.guide,guide.eyes==5,guide.pupilInk==3,
                  DirectorPortrait.ProfileEye(head) != nil else { throw DirectorPortrait.invalid }
            let old=model.features
            check([request.instructions,DirectorPortrait.Request.figureDirections].allSatisfy {
                $0.contains("one visible eye") && $0.contains("Do not reverse the number")
            },"gaze stays actor-relative on both planning routes")
            for view:DirectorPortrait.View in [.right,.left] {
                let facing=view == .right ? 1.0 : -1.0
                model.view=view
                model.size=76
                model.features=old
                let clean=try model.head(at:pivot,speaking:false)
                var lamp=look
                for key in [DirectorBoard.OriginalLook.Key.upperLeft,.upperRight] {
                    lamp.key=key
                    let result=try DirectorDrawing.finishFaceVolume([clean],look:lamp)
                    guard result.planes==1,let face=result.parts.first,let group=face.eyeGroups?.first else {
                        throw DirectorPortrait.invalid
                    }
                    let disk=VectorArt(shapes:[face.art.shapes[group.first+2]]).bounds
                    let light=VectorArt(shapes:[face.art.shapes[group.first+4]]).bounds
                    check((key == .upperLeft ? light.center.x<disk.center.x : light.center.x>disk.center.x) &&
                          face.eyeGroups==clean.eyeGroups,"profile catchlight follows screen light across both facings")
                    let protected=try DirectorDrawing.finishFaceVolume(result.parts,look:lamp)
                    check(protected.planes==0 && protected.parts.first?.art==face.art,"never relight finished profile paths")
                }
                for size in [-10,10] {
                    var previous=0.0
                    var reference=0.0
                    for gaze in [-10,0,10] {
                        model.features=Array(old.prefix(7))+[-10,0,gaze,size,size]
                        let plate=try model.head(at:pivot,speaking:false)
                        guard let group=plate.eyeGroups?.first,group.pupil==3,
                              let range=group.range(in:plate.art) else { throw DirectorPortrait.invalid }
                        let eye=VectorArt(shapes:Array(plate.art.shapes[range].prefix(5)))
                        guard let socket=DirectorDrawing.Speaking.PupilTravel.Aperture(art:eye,count:3),
                              case .move(let corner)=eye.shapes[1].commands.first else { throw DirectorPortrait.invalid }
                        let iris=VectorArt(shapes:[eye.shapes[2]])
                        let disk=Rect.bounding(points:PointEditing.points(in:iris).map(\.position))
                        let offset=facing*(disk.center.x-socket.bounds.center.x)
                        check((corner.x-socket.bounds.center.x)*facing < -socket.bounds.width*0.45 &&
                              disk.width<disk.height*0.78 && offset>previous,
                              "profile looks out of the broad end of the opening \(view) \(gaze)")
                        if gaze == -10 { reference=disk.height }
                        check(abs(reference-disk.height)<0.00001,"turning the eye never resizes its pigment")
                        previous=offset
                    }
                }
            }
            board.shots[0].moves=["表情"]
            board.shots[0].faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",blink:true)
            let cuts=[0..<48,48..<96,96..<144]
            let name=board.cast[0].name
            var doc=Project()
            doc.fps=24
            doc.duration=6
            let clock=doc.frameClock
            let rig=try DirectorStage.install(.drawing(lit.parts),name:name,index:0,original:Project(),into:&doc)
            guard let index=rig.joints["头"],let blink=FilmAgentStory.FacePhrase(actor:0,shot:board.shots[0],cut:cuts[0],cue:"")?.blinkFrame else {
                throw DirectorPortrait.invalid
            }
            let body=doc.layers[rig.base]
            try DirectorStage.bakeHair(head,body:body,head:&doc.layers[index],cuts:cuts,clock:clock)
            let mouth=try FilmAgentStory.prepareSpeaker(name,drawnMouths:speech.poses,in:&doc)
            _=try FilmAgentStory.performDrawing(mouth,for:0,name:name,guide:guide,cuts:cuts,
                slots:[.init(frames:48..<96,actor:name,text:"请慢走。")],roles:[0:0],shots:board.shots,refined:true,
                measuredHead:head,look:board.originalLook,in:&doc)
            try FilmAgentStory.applySpeech([0,1,2,3,2,1,0],target:mouth,startFrame:55,to:&doc)
            let saved=try ProjectFile.decode(JSONEncoder().encode(doc))
            guard let talk=saved.layers.first(where:{ $0.tags.contains("film-eyes") }),
                  let bank=saved.layer(mouth) else { throw DirectorPortrait.invalid }
            check(Pose(project:saved,time:clock.seconds(58)).activeSwitchChild(bank)?.id==bank.childIDs[3],
                  "profile blink keys preserve the mouth switch")
            guard let source=head.portrait else { throw DirectorPortrait.invalid }
            let silent=try source.head(at:head.pivot,speaking:false)
            guard let group=silent.eyeGroups?.first else { throw DirectorPortrait.invalid }
            var layer=DirectorStage.vector("侧脸",silent.art.shapes,1)
            try DirectorStage.bakeEyes(silent,body:body,head:&layer,actor:0,board:board,cuts:cuts,clock:clock)
            for (track,start) in [(layer,group.first),(talk,0)] {
                func sample(_ f:Int,_ range:Range<Int>) throws -> Rect {
                    guard let art=track.vectorArt(at:clock.seconds(f)) else { throw DirectorPortrait.invalid }
                    let piece=VectorArt(shapes:Array(art.shapes[(start+range.lowerBound)..<(start+range.upperBound)]))
                    return Rect.bounding(points:PointEditing.points(in:piece).map(\.position))
                }
                let open=try sample(0,4..<5),fade=try sample(blink-1,4..<5)
                let stop=try sample(blink,1..<5),ink=try sample(blink,0..<1)
                let rest=try sample(47,4..<5)
                check(open.width>0 && fade.width<open.width*0.2 && ink.height>0.1 && stop.height<0.00001,
                      "side lashes retain ink while the reflection and all eye paint disappear")
                check(rest==open,"restore the side reflection before the cut")
                let height=try sample(0,0..<1).height
                let scale=track.anim.scaleY.value(at:clock.seconds(blink))
                check(ink.height*scale>height*0.16,"closed side lash retains a readable arc")
                // Check the fractional poses between full blink keys too.
                for f in (blink-3)...(blink+3) {
                    guard let art=track.vectorArt(at:(Double(f)+0.5)/24) else { throw DirectorPortrait.invalid }
                    let visible=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[art.shapes[start+1]]),tolerance:0)
                    let iris=VectorArt(shapes:Array(art.shapes[(start+2)...(start+4)]))
                    let disk=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[art.shapes[start+2]]),tolerance:0)
                    let light=VectorArt(shapes:[art.shapes[start+4]])
                    check(PointEditing.points(in:iris).allSatisfy { visible($0.position) } &&
                          PointEditing.points(in:light).allSatisfy { disk($0.position) },
                          "profile pigment remains inside the blink on interpolated frames")
                }
            }
            guard let profile=DirectorPortrait.ProfileEye(head),let art=talk.art,let registered=head.profileEye else { throw DirectorPortrait.invalid }
            var still=DirectorStage.vector("无转眼",art.shapes,1)
            try profile.blink(&still,closures:[46:1,47:1],cuts:cuts,clock:clock)
            check(still.vectorArt(at:clock.seconds(47)) != art && still.vectorArt(at:clock.seconds(48))==art,
                  "a held profile blink on a static gaze cannot carry into another cut")
            var legacy=head.art
            legacy.shapes[registered.first+1].gradient=nil
            check(DirectorPortrait.ProfileEye(head.withArt(legacy))==nil,
                  "a hand-altered socket never assumes the new pressure-lash topology")
        }
    }

    static func portraitChecks() throws {
        try profileChecks()
        let manual=TurnaroundFixture.board
        check(DirectorPortrait.Request(manual,actor:0)==nil,"a manual design never opts into the portrait constructor")
        var design=DirectorPortrait(view:.front,style:.anime,size:96,skin:"F0C3B0",hair:"192047",iris:"4495A5",features:[0])
        check((try? design.head(at:Vec2(0,-360),speaking:false))==nil,"reject incomplete measurements")
        design.features=Array(repeating:0,count:7)
        check((try? design.head(at:Vec2(0,-499),speaking:false))==nil,"reject a cropped crown")
        for values in [[0,1],[1,2,11],[1,2,3,4]] {
            design.features=Array(repeating:0,count:7)+values
            check((try? design.check())==nil,"reject partial, out of range or trailing acting controls")
        }
        for sign in [-1,1] {
            design.features=Array(repeating:sign*10,count:7)
            design.size=sign<0 ? 76 : 132
            let face=try design.head(at:Vec2(0,-350),speaking:false)
            check(face.eyeGroups?.map(\.pupil)==[3,3],"gaze survives the bounds of the design controls")
        }
        for style in DirectorBoard.OriginalLook.Style.allCases {
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            // Exercise the actual socket fitter at both extremes, then
            // vary the ten controls independently of scale and direction.
            for sample in 0..<24 {
                var controls=[Int]()
                for n in 0..<10 {
                    let mixed=(sample*(n+7)*13+5*n)%21-10
                    controls.append(sample<2 ? (sample==0 ? -10 : 10) : mixed)
                }
                let sizes=[76,132,86]
                for view in [DirectorPortrait.View.front,.right] {
                    let model=DirectorPortrait(view:view,style:style,size:sizes[sample%3],skin:"F4C6AE",
                        hair:"1A2643",iris:"286EAD",features:controls)
                    let head=try model.head(at:Vec2(0,-350),speaking:false)
                    let expected=view == .front ? 2 : 1
                    check(head.eyeGroups?.map(\.pupil)==Array(repeating:3,count:expected) &&
                          head.art.shapes.count<=128,"acting controls retain every movable iris within budget")
                }
            }
            var original:[DirectorPart]?
            var plates=[[DirectorPart]]()
            for angle in [nil,DirectorBoard.ActorAngle.front,.back] {
                let drawing=try VectorCharacterFixture.drawing(front:angle == .front,back:angle == .back)
                let wire=try TurnaroundFixture.portraitReply(drawing,style:style,inherit:angle != nil)
                let data=Data(wire.utf8)
                guard let request=DirectorPortrait.Request(board,actor:0,angle:angle,previous:original)
                    else { throw DirectionFailure("portrait not configured") }
                var actor=try JSONDecoder().decode(DirectorDrawing.self,from:data)
                try request.apply(to:&actor.pieces)
                let parts=try actor.parts()
                guard let head=parts.first(where:{ $0.joint=="头" }) else { throw DirectionFailure("no portrait") }
                let eyes=head.eyeGroups ?? []
                check(eyes.count==(angle == .back ? 0 : angle == .front ? 2 : 1),"visible eyes in each view")
                check(eyes.allSatisfy { $0.pupil==3 && head.art.shapes[$0.first+1].gradient != nil },"articulated, shaded eyes")
                check(eyes.allSatisfy { head.art.shapes[$0.first+1].gradient?.isRadial==true },
                      "the upper lid curves inside the blinking socket")
                if style != .comic && angle != .back {
                    check(head.hair?.count==(angle == .front ? 3 : 2) &&
                          head.hair?.allSatisfy { $0.slots(in:head.art) != nil }==true,
                          "movable temple and outer locks registered independently of eye slots")
                }
                let limit=DirectorDrawing.contourLimit(parts)
                check(parts.reduce(0){ $0+$1.art.shapes.count }<=limit && limit<=192 &&
                      DirectorDrawing.contourLimit(parts.filter { $0.joint != "头" })==144,
                      "local detail budget follows the constructed head only")
                check(head.portrait?.style==style && head.portrait?.view==(angle == .back ? .back : angle == .front ? .front : .right),
                      "the approved design drives each requested view")
                let layers=DirectorPartLayout.stack(parts,angle:angle).map(\.name)
                if let h=layers.firstIndex(of:"头"),let c=layers.firstIndex(of:"衣领") {
                    check(c>h,"high collar covers the lower neck")
                } else { throw DirectionFailure("missing head or collar") }
                try DirectorDrawing.requireOriginalArtQuality(parts,angle:angle)
                if let angle,let original {
                    try DirectorDrawing.requireOriginalViewIdentity(parts,against:original,angle:angle)
                } else {
                    original=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(parts))
                }
                if angle != .back {
                    var speech=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:data)
                    try request.apply(to:&speech.pieces)
                    if angle == .front {
                        let front=try speech.checkedFrontAngleParts()
                        check(front.first(where:{ $0.joint=="头" })?.frontMouths?.count==4,"front dialogue")
                    } else {
                        let talking=try speech.checked()
                        check(talking.poses.count==4 && talking.guide?.pupilInk==3,"profile dialogue")
                        var left=head.portrait
                        left?.view = .left
                        let mirrored=try left?.head(at:head.pivot,speaking:false)
                        check(mirrored?.art==head.lookingLeft().art,"left-facing pupil, light and contours stay together")
                    }
                }
                plates.append(parts)
            }
            guard let look=board.originalLook else { throw DirectionFailure("missing design") }
            let p=try DirectorStage.turnaround(name:"检票员",primary:plates[0],front:plates[1],back:plates[2],look:look,allowOverlays:true)
            let saved=try ProjectFile.decode(JSONEncoder().encode(p))
            let washes=saved.layers.filter { $0.name.hasSuffix(" · 受光与背光") }
            let rims=saved.layers.filter { $0.tags.contains("director:edge-light") }
            check(washes.count==6 && rims.count==6,"three detailed heads and garments retain lights on reopen")
            check(washes.allSatisfy { layer in
                guard let owner=saved.layer(layer.parentID) else { return false }
                return layer.maskStencils==[MaskStencil(source:owner.id,excludeStrokes:true)] &&
                    layer.boundBoneIDs==owner.boundBoneIDs
            },"lighting follows the source bones and stays inside the painted surface")
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
                let dir=URL(fileURLWithPath:path,isDirectory:true)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                let url=dir.appendingPathComponent(style.rawValue+"人设.svg")
                try StandaloneSVG.encode(saved,time:0).write(to:url)
            }
        }
    }
    static func turnaroundFilmChecks() async throws {
        try await styledFilmChecks()
        try await directedStoryChecks()
        try await turnaroundFilmChecks(fullFigure:true)
        try await turnaroundFilmChecks(fullFigure:false)
    }
    static func turnaroundFilmChecks(fullFigure:Bool) async throws {
        let vm=AppModel()
        vm.plannerKind = .cloud
        vm.cloudBaseURL = fullFigure ? "https://example.invalid/vector-turnaround-figure/v1" : "https://example.invalid/vector-turnaround/v1"
        let draft=[TurnaroundFixture.story,FilmAgentStory.FilmStyle.anime.marker,
                   FilmAgentStory.turnaroundMarker].joined(separator:"\n")
        FilmFixture.reset()
        defer { FilmFixture.reset() }
        let previous=vm.project
        await vm.runConversationFilm(.init(brief:draft),assets:.init(previewOnly:true),protocolClass:FilmFixture.self)
        if let error=vm.filmAgent.failure {
            print(vm.filmAgent.steps.suffix(3))
            throw DirectionFailure("turnaround film: "+error)
        }
        let calls=FilmFixture.calls
        if fullFigure {
            check(calls.filter { $0.contains("PERSPECTIVE PAINT") }.count==1,"one layout reply stages the full figure")
            check(calls.filter { $0.contains("FULL HUMAN FIGURE") && $0.contains("threeQuarter") }.count==1 &&
                  !calls.contains { $0.contains("true front view") || $0.contains("true rear view") },
                  "one text design supplies the entire measured turnaround")
        } else {
            check(calls.filter { $0.contains("true front view") }.count==1 &&
                  calls.filter { $0.contains("true rear view") }.count==1,"one additional text request per missing view")
        }
        check(vm.project==previous && vm.commits==0,"three-view preview leaves the document intact")
        check(vm.filmAgent.turnarounds.count==1 && vm.filmAgent.turnarounds.first?.name=="检票员","one sheet per actor")
        let sheet=vm.filmAgent.turnarounds[0]
        check(!sheet.preview.isEmpty && String(decoding:sheet.svg,as:UTF8.self).contains("<path"),"shareable vector result")
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
            let dir=URL(fileURLWithPath:path,isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            try sheet.svg.write(to:dir.appendingPathComponent(fullFigure ? "全身三视图.svg" : "三视图.svg"))
        }
    }

    static func turnaroundChecks() throws {
        try pressureChecks()
        try longHairChecks()
        try directedFingerChecks()
        try knuckleChecks()
        try anatomyChecks()
        try facialStructureChecks()
        try pairedGazeChecks()
        try portraitEyeChecks()
        try lipActingChecks()
        try jawChecks()
        try quarterChecks()
        try stylePortraitChecks()
        try rainPortraitChecks()
        try setDrawingChecks()
        try skylineChecks()
        try figureChecks()
        try portraitChecks()
        let style=FilmAgentStory.FilmStyle.anime
        let marker=FilmAgentStory.turnaroundMarker
        let story=TurnaroundFixture.story
        let draft=FilmAgentStory.addingProductionControl(marker,to:story+"\n"+style.marker)
        let controls=FilmAgentStory.productionControls(draft)
        check(controls.originalArt && controls.turnaround && controls.style==style && controls.story==story,"three views preserve style")
        check(!DirectorVisualConsent.split(draft).enabled,"a drawing request never authorizes image review")
        check(!FilmAgentStory.productionControls(story+marker+"。").turnaround,"story prose is not an instruction")
        check(!FilmAgentStory.productionControls(FilmAgentStory.addingProductionControl(style.marker,to:draft)).turnaround,
              "regular art removes the extra text requests")
        check(TurnaroundFixture.board.drawingViews(turnaround:true).count==2 &&
              TurnaroundFixture.board.drawingViews(turnaround:false).isEmpty,"no added timeline views")
        for bad in ["112233 B 1 2 3 4 5 6 0","112233 E 239 -10 4 3","112233 E 0 0 -2 3",
                    "112233 S 2 3 3 4 3 4 6 7","112233 A 9 -6 2 -6 5 2","112233 S 1 2 3 4 5 6 7 8","112233 B 0 0 -9 -17 40 0 8","112233 S 1 2 3 4 5"] {
            check((try? DirectorPen.expand(bad))==nil,"refuse malformed brush \(bad)")
        }
        let polygon="AABBCC M 12 -33 L 31 -40 L 15 -70 Z"
        check((try? DirectorPen.expand(polygon))==polygon,"preserve legacy path")
        func art(_ angle:String) throws -> [DirectorPart] {
            let json=try TurnaroundFixture.reply("pieces "+angle)
            let drawing=try JSONDecoder().decode(DirectorDrawing.self,from:Data(json.utf8))
            let result=try drawing.parts()
            check(result.reduce(0){ $0+$1.art.shapes.count }==drawing.pieces.reduce(0){ $0+$1.paths.count },"one editable shape per brush")
            return result
        }
        var look=TurnaroundFixture.look
        look.style=style
        let main=try art("profile"),front=try art("true front view"),rear=try art("true rear view")
        let eyes=try DirectorDrawing.finishPortrait(front,look:look,angle:.front)
        let lights=try DirectorDrawing.finishHighlights(eyes.parts,look:look,angle:.front,previous:nil,freshLids:eyes.eyes)
        check(eyes.eyes==2 && lights.glints==2,"native almond and ellipse brushes accept paired eyelid ink and highlights")
        for (angle,parts) in [(DirectorBoard.ActorAngle.front,front),(.back,rear)] {
            do {
                let proof=try DirectorDrawing.requireOriginalArtQuality(parts,angle:angle)
                check(proof.articulatedSites==16,"each view keeps four joint chains")
            } catch { throw DirectionFailure(angle.label+" · \(error)") }
        }
        check(front.first(where:{ $0.joint=="头" })?.eyeGroups?.count==2,"eyes remain bound after expanding brush commands")
        let sheet=try DirectorStage.turnaround(name:"检票员",primary:main,front:front,back:rear,look:look,allowOverlays:true)
        let saved=try ProjectFile.decode(JSONEncoder().encode(sheet))
        check(saved.layers.filter { $0.tags.contains("director:edge-light") }.count==6,"rigged head and coat light per view")
        var scales=Set<Double>()
        for (i,drawing) in [main,front,rear].enumerated() {
            guard let bone=saved.bones.first(where:{
                $0.tags.contains("director:drawn-root") && $0.tags.contains("director:actor:\(i)")
            }),let parent=saved.layers.first(where:{ $0.boundBoneIDs.contains(bone.id) })?.parentID,
                  let root=saved.layer(parent),root.tags.contains("director:drawn-rig")
            else { throw DirectionFailure("missing registered rig") }
            let bounds=VectorArt(shapes:drawing.flatMap { $0.art.shapes }).bounds
            let scale=root.anim.scaleY.value(at:0)
            scales.insert(scale)
            check(abs(root.anim.y.value(at:0)+bounds.maxY*scale-978)<0.001,"shared ground line")
            check(abs(root.anim.x.value(at:0)+bounds.center.x*scale-Double(320+640*i))<0.001,"registered column")
        }
        check(scales.count==1,"identical scale across the three drawings")
        check((try? DirectorStage.turnaround(name:"重复",primary:main,front:main,back:rear,look:look,allowOverlays:true))==nil,
              "a repeated drawing cannot substitute for a view")
        let svg=try StandaloneSVG.encode(saved,time:0)
        check(!svg.isEmpty,"sheet exports after reopening")
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
            let dir=URL(fileURLWithPath:path,isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            try svg.write(to:dir.appendingPathComponent("原稿.svg"))
        }
    }

    /// Exercise the same drawing, ink, stage, persistence and SVG paths as
    /// production. Fixture art is hand-authored and never shipped in the app.
    static func keyArtChecks() throws {
        let brief=TurnaroundFixture.story
        var board=TurnaroundFixture.board
        board.originalLook=nil
        let role=board.cast[0]
        var look=TurnaroundFixture.look
        let scenery=try JSONDecoder().decode(DirectorScenery.self,from:Data(OriginalArtAcceptanceFixture.scenery.utf8))
        let layers=try scenery.layers()
        var drawing=try JSONDecoder().decode(DirectorDrawing.self,from:Data(OriginalArtAcceptanceFixture.character.utf8))
        let unmarked=try drawing.parts()
        check(!DirectorDrawing.detailNotes(unmarked,style:role.design,closeUp:true).isEmpty,"close-up asks for editable eyes")
        check(DirectorDrawing.detailNotes(unmarked,style:"戴面具",closeUp:true).isEmpty,"masked portrait is intentional")
        check(DirectorDrawing.detailNotes(unmarked,style:role.design).isEmpty,"wide shot is not retried for missing eye marks")
        // Give the same test drawing a registered socket, a clear brow gap
        // and a moving iris. This exercises the actual portrait finishes.
        guard let h=drawing.pieces.firstIndex(where:{ $0.part=="头" }) else { throw DirectionFailure("missing face") }
        let head=drawing.pieces[h]
        var paths=head.paths
        paths.replaceSubrange(4...6,with:[
            "F9DFBD M 31 -400 Q 43 -410 56 -400 L 53 -391 L 35 -391 Z",
            "1A273B M 44 -402 Q 48 -403 50 -400 Q 51 -394 47 -393 Q 43 -393 43 -397 Z",
            "492E38 M 29 -417 Q 43 -423 57 -416 L 53 -415 L 32 -416 Z"
        ])
        drawing.pieces[h] = .init(part:head.part,x:head.x,y:head.y,paths:paths,eyeGroups:[[4,2,1,1]])
        let source=try drawing.parts()
        check(DirectorDrawing.detailNotes(source,style:role.design,closeUp:true).isEmpty,"registered eye needs no retry")
        var crowded=drawing
        paths[6]="492E38 M 29 -415 Q 43 -421 57 -414 L 53 -413 L 32 -414 Z"
        crowded.pieces[h] = .init(part:head.part,x:head.x,y:head.y,paths:paths,eyeGroups:[[4,2,1,1]])
        let notes=DirectorDrawing.detailNotes(try crowded.parts(),style:role.design,closeUp:true)
        check(notes.contains { $0.contains("眉眼过近") },"close-up feedback accounts for control points")
        check(source.allSatisfy { $0.art.shapes.allSatisfy { $0.strokeHex==nil && $0.strokeWidth==0 } },
              "fill-only wire paths are eligible for the local finishing passes")
        try DirectorDrawing.requireOriginalArtQuality(source)
        // The coat has two large faces joined by a thin midtone. Neither
        // a hole, a bright stripe nor one flat colour should qualify.
        guard let coat=source.firstIndex(where:{ $0.joint=="躯干" }) else { throw DirectionFailure("missing coat") }
        for defect in ["gap","stripe","flat"] {
            var candidate=source,shapes=source[coat].art.shapes
            shapes[0].gradient=nil
            switch defect {
            case "gap": shapes.removeFirst()
            case "stripe": shapes[0].fillHex="#FF20AA"
            default:
                for i in shapes.indices { shapes[i].fillHex="#324A66" }
            }
            candidate[coat]=source[coat].withArt(VectorArt(shapes:shapes))
            check((try? DirectorDrawing.requireOriginalArtQuality(candidate))==nil,"reject \(defect) on coat")
        }
        check(!DirectorDrawing.omitsLinework("A clear silhouette with a readable profile"),"silhouette design keeps ink")
        check(DirectorDrawing.omitsLinework("纯剪影动画") && DirectorDrawing.omitsLinework("no outlines"),"intentional flat drawing")
        check(board.figureBrief(0).isEmpty && board.figureBrief(-1).isEmpty,"ordinary drawing unchanged")
        var pens=Set<[InkProfile]>()
        var glints=Set<Double>()
        for style in DirectorBoard.OriginalLook.Style.allCases {
            look.style=style
            board.originalLook=look
            let figure=board.figureBrief(0)
            check(figure.contains(style.figure) && figure.contains("检票员挥手"),"actor gets the approved action")
            var close=board
            close.shots.append(.init(beat:"看见故人",lens:"主角",moves:["表情"],end:[53],weight:1))
            let context=close.figureBrief(0)
            check(context.contains("看见故人") && !context.contains("检票员放下手"),"late close shot takes priority")
            close.shots[3].actorView = .init(actor:0,angle:.back)
            check(!close.needsPortraitDetail(0),"rear close-up does not force a face")
            check(DirectorScenery.input(name:"雨站",brief:brief,board:board).contains(style.setting),"layout reaches set painter")
            let places=Array(repeating:board.setting,count:board.shots.count)
            let marks=try DirectorScenery.productionMarks(board:board,places:places,brief:brief)[board.setting] ?? []
            check(marks.contains(34) && marks.contains(53),"protect both start and end of blocking")
            let graded=DirectorScenery.lightSet(layers,look:look,marks:marks)
            _=try scenery.measureProduction(graded,marks:marks)
            check(layers.map(\.art) != graded.map(\.art),"visible depth treatment")
            for (a,b) in zip(layers,graded) {
                check(a.id==b.id && a.maskStencils==b.maskStencils && a.art?.pointTopology==b.art?.pointTopology,"registered set contours")
                if a.tags.contains("film-set-cutout") { check(a.art==b.art,"untouched foreground holes") }
            }
            let base=try DirectorDrawing.finishMaterials(source,look:look)
            let volume=try DirectorDrawing.finishFaceVolume(base.parts,look:look)
            let face=try DirectorDrawing.finishPortrait(volume.parts,look:look)
            let detail=try DirectorDrawing.finishHighlights(face.parts,look:look,angle:nil,previous:nil,freshLids:face.eyes)
            check(face.eyes==1,"\(style.rawValue) has a tapered lid")
            check(detail.glints==1,"\(style.rawValue) has an iris highlight")
            if let face=detail.parts.first(where:{ $0.joint=="头" }),let eye=face.eyeGroups?.first,
               let radius=face.art.shapes[eye.first+1].gradient?.radius { glints.insert(radius) }
            let line=try DirectorDrawing.finishLinework(detail.parts,look:look)
            try DirectorDrawing.requireOriginalArtQuality(line.parts)
            check(line.rims>0 && line.parts.map(\.art.pointTopology)==source.map(\.art.pointTopology),"ink preserves paths")
            pens.insert(line.parts.flatMap { $0.art.shapes.compactMap(\.ink) })
            let compiled=try DirectorStage.compile(board,brief:brief,seconds:6,sources:[.drawing(line.parts)],
                                                    original:Project(),originalSets:["雨站":scenery])
            let saved=try ProjectFile.decode(JSONEncoder().encode(compiled))
            let edges=saved.layers.filter { $0.tags.contains("director:edge-light") }
            check(edges.count==2,"head and coat have separate lights after reopening")
            for edge in edges {
                guard let owner=saved.layer(edge.parentID),edge.maskStencils.count==2,
                      let matte=saved.layer(edge.maskStencils[1].source) else { throw DirectionFailure("missing edge masks") }
                check(!matte.visible && matte.parentID==owner.id && matte.boundBoneIDs==owner.boundBoneIDs &&
                      matte.art?.pointTopology==owner.art?.pointTopology &&
                      edge.maskStencils==[MaskStencil(source:owner.id,excludeStrokes:true),
                                          MaskStencil(source:matte.id,operation:.subtract)],"clipped to animated parent")
                check(matte.anim.x.keys.count==144 && matte.anim.x.keys[47].easing == .segmentStep,"cut-safe track")
                let dx=matte.anim.x.value(at:0)
                check(style == .anime ? dx>0 : dx<0,"key rim versus opposing shade")
            }
            let svg=try StandaloneSVG.encode(saved,time:0)
            check(!svg.isEmpty,"native SVG exports")
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
                let dir=URL(fileURLWithPath:path,isDirectory:true)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                try svg.write(to:dir.appendingPathComponent(style.rawValue+".svg"),options:.withoutOverwriting)
            }
        }
        check(pens.count==3,"distinct editable pressure or ink for every style")
        check(glints.count==3,"iris highlights use the selected art direction")
        check(layers.map(\.art)==(try? scenery.layers().map(\.art)),"source paint unchanged")
        try edgeLightChecks(source,look:look)
    }

    private static func edgeLightChecks(_ parts:[DirectorPart],look:DirectorBoard.OriginalLook) throws {
        var project=Project()
        project.duration=2
        project.fps=24
        let rig=try DirectorStage.install(.drawing(parts),name:"检票员",index:0,original:Project(),into:&project)
        guard let h=rig.joints["头"] else { throw DirectionFailure("missing head") }
        project.layers[rig.base].anim.scaleX.setKey(time:0,value:-1.2)
        project.layers[h].anim.rotation.setKey(time:0,value:-18)
        project.layers[h].anim.rotation.setKey(time:1,value:23)
        func lit(_ design:DirectorBoard.OriginalLook,_ enabled:Bool) throws -> Project {
            var p=project
            for _ in 0..<2 {
                try DirectorStage.installCharacterLight(design,rig:rig,actor:0,parts:parts,angles:[:],
                    cuts:[0..<24,24..<48],allowOverlays:enabled,in:&p)
            }
            return p
        }
        var legacy=look,diffuse=look
        legacy.style=nil
        diffuse.key = .diffuse
        for p in [try lit(legacy,true),try lit(diffuse,true),try lit(look,false)] {
            check(!p.layers.contains { $0.tags.contains("director:edge-light") },"skip legacy, diffuse or protected turns")
        }
        let p=try lit(look,true)
        let overlays=p.layers.filter { $0.tags.contains("director:edge-light") }
        check(overlays.count==2,"idempotent light installation")
        guard let light=overlays.first(where:{ $0.parentID==p.layers[h].id }),
              let source=light.maskStencils.last?.source else { throw DirectionFailure("missing head light") }
        for frame in [0,12,23,24,47] {
            let pose=Pose.unprojected(project:p,time:p.frameClock.seconds(frame))
            guard let a=pose.layerTransform[p.layers[h].id],let b=pose.layerTransform[source] else {
                throw DirectionFailure("missing projected layers")
            }
            let delta=b.apply(.zero)-a.apply(.zero)
            check(delta.normalized.distance(to:Vec2(-0.65,-0.76).normalized)<0.00001,"ink follows stage light through nod and reflection")
        }
    }

    /// Isolate the two hands from the native arm art for visual review.
    /// The wrist and five palm shapes precede the finger groups.
    static func exportHands(_ head:DirectorPortrait,_ left:[DirectorPart],_ right:[DirectorPart],to folder:URL) throws {
        guard let style=head.style else { throw DirectorFigure.invalid }
        var sheet=Project(name:"手势检查")
        sheet.canvasWidth=1536
        sheet.canvasHeight=864
        let paper=Shapes.rect(Rect(minX:0,minY:0,maxX:1536,maxY:864))
        sheet.layers.append(DirectorStage.vector("纸",[VectorShape(fillHex:"#EADFCF",commands:paper)],-1))
        let poses=[[0,0,0,0,0,0],[66,0,95,98,100,0],[75,0,0,94,100,90],[90,96,100,100,100,0],[0,0,0,0,0,92]]
        for (row,parts) in [left,right].enumerated() {
            let joint=row==0 ? "近臂" : "远臂"
            guard let arm=parts.first(where:{ $0.joint==joint }),let digits=arm.fingers,
                  let first=digits.map(\.first).min(),first>=5,let palm=arm.limb?.end,
                  let closed=DirectorFigure.foldedHand(arm,head:head) else { throw DirectorFigure.invalid }
            let points=PointEditing.points(in:arm.art)
            let groups=digits.compactMap { $0.slots(in:arm.art) }
            guard groups.count==5 else { throw DirectorFigure.invalid }
            for (column,values) in poses.enumerated() {
                let gesture=DirectorStage.HandPose(spread:Double(values[5])/100,bends:values.prefix(5).map { Double($0)/100 })
                var ink=points.map(\.position)
                for i in ink.indices {
                    guard let d=groups.firstIndex(where:{ $0.contains(points[i].ref.shape) }) else { continue }
                    ink[i]=DirectorStage.fingerPoint(ink[i],index:d,digits:digits,palm:palm,pose:gesture,folded:closed[i])
                }
                guard let drawing=arm.art.replacingPositions(ink) else { throw DirectorFigure.invalid }
                let hand=VectorArt(shapes:Array(drawing.shapes[(first-5)...]))
                let center=Vec2(Double(145+column*308),Double(258+row*419))
                let place=AffineTransform.translation(center)*AffineTransform.scale(7.8,7.8)*AffineTransform.translation(-palm)
                sheet.layers.append(DirectorStage.vector(joint,hand.transformed(by:place).shapes,column+row*5))
            }
        }
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try StandaloneSVG.encode(sheet,time:0).write(to:folder.appendingPathComponent(style.rawValue+"手势.svg"))
    }

    /// Test the actual paint under different lamps, then the saved
    /// five-digit performance with the same ink and hand topology.
    static func handPaintChecks(_ model:DirectorPortrait) throws {
        guard let figure=model.figure,let style=model.style else { throw DirectorFigure.invalid }
        var h=model
        h.view = .right
        let source=try figure.parts(h,speaking:false)
        func finish(_ parts:[DirectorPart],_ key:DirectorBoard.OriginalLook.Key,contact:Bool=false) throws -> [DirectorPart] {
            var light=TurnaroundFixture.look
            light.style=style
            light.key=key
            return try DirectorDrawing.finishLinework(parts,look:light,protectContact:contact).parts
        }
        let left=try finish(source,.upperLeft),right=try finish(source,.upperRight)
        let soft=try finish(source,.diffuse),contact=try finish(source,.upperLeft,contact:true)
        let second=try finish(left,.upperRight)
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
            try exportHands(h,left,right,to:URL(fileURLWithPath:path,isDirectory:true))
        }
        try DirectorDrawing.requireOriginalArtQuality(left)
        for i in source.indices {
            let arm=source[i]
            guard let digits=arm.fingers else { continue }
            let pads=digits.enumerated().map { n,finger in finger.first+(n==0 ? 2 : 1) }
            let a=left[i],b=right[i]
            check(a.fingers==digits && b.fingers==digits && a.art.shapes.map(\.commands)==arm.art.shapes.map(\.commands),
                  "lighting preserves the editable contours and five original axes")
            check(contact[i].art==arm.art && second[i].art==a.art,"contact and a second finish preserve approved hands")
            check(pads.allSatisfy { soft[i].art.shapes[$0].gradient==nil },"diffuse light adds no hard finger plane")
            for slot in pads {
                guard let one=a.art.shapes[slot].gradient,let two=b.art.shapes[slot].gradient,
                      let start=one.start,let end=one.end,let next=two.start,let last=two.end else { throw DirectorFigure.invalid }
                check(one.stops?.first?.hex==arm.art.shapes[slot].fillHex && one.stops==two.stops,
                      "each pad retains its local skin colour when relit")
                if slot != pads.first {
                    check(end.x>start.x && last.x<next.x,"the shadow changes sides with the lamp")
                }
            }
            guard let closed=DirectorFigure.foldedHand(a,head:h),let fist=a.art.replacingPositions(closed) else {
                throw DirectorFigure.invalid
            }
            check(pads.allSatisfy { fist.shapes[$0].gradient==a.art.shapes[$0].gradient },
                  "folded fingers keep the same cel paint")
            let axis=(digits[4].base-digits[1].base).normalized
            let tips=digits.map { $0.tip.dot(axis) }
            check(tips[3]-tips[2]<tips[2]-tips[1] && tips[3]-tips[2]<tips[4]-tips[3],
                  "middle and ring read as a group without touching")
            var glove=source,custom=arm.art
            custom.shapes[pads[2]].fillHex="#203660"
            glove[i]=arm.withArt(custom)
            let protected=try finish(glove,.upperLeft)[i]
            check(pads.allSatisfy { protected.art.shapes[$0].gradient==nil } &&
                  protected.art.shapes[pads[2]].fillHex=="#203660","preserve an artist's glove colour")
        }
        // The comic hatch and ink sleeve have different point counts.
        // Exercise both with a full minute of intercut gestures.
        if style != .anime { try longFingerChecks(fingerBoard(),parts:left) }
    }

    static func knuckleChecks() throws {
        func fan(_ at:Double) -> DirectorFigure.Wave { .init(phase:at,gain:1) }
        guard let gather=fan(0.10).bends,let open=fan(0.235).bends,let returning=fan(0.74).bends else {
            throw DirectorFigure.invalid
        }
        check(fan(0).bends==nil && fan(1).bends==nil && open[1]/gather[1]<open[4]/gather[4] && returning[4]>returning[1],
              "the index opens before the little finger and hand motion stops at both cuts")
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let data=Data(TurnaroundFixture.quarterReply(style).utf8)
            let drawing=try JSONDecoder().decode(DirectorDrawing.self,from:data)
            guard var model=drawing.pieces.first?.portrait,let spec=model.figure else { throw DirectorFigure.invalid }
            model.style=style
            try handPaintChecks(model)
            model.anatomy = .init(fingerLength:11)
            do {
                try model.check()
                check(false,"reject impossible finger lengths")
            } catch is DirectionFailure { check(true,"bound hand measurements") }
            var sizes=[Double]()
            for length in [-10,10] {
                model.anatomy = .init(fingerLength:length)
                // The provider supplies measurements. Style and view are
                // selected by the shot and never sent on this response.
                var record=model
                record.view=nil
                record.style=nil
                let payload=try JSONEncoder().encode(record)
                guard let reply=try DirectorPortrait.Request.figureDocument(payload) else { throw DirectorFigure.invalid }
                let restored=try JSONDecoder().decode(DirectorDrawing.self,from:reply)
                check(restored.pieces.first?.portrait?.anatomy?.fingerLength==length,
                      "a measured drawing round trip preserves finger length")
                model.view = .right
                let base=try spec.parts(model,speaking:false)
                guard let digits=base.first(where:{ $0.joint=="近臂" })?.fingers else { throw DirectorFigure.invalid }
                sizes.append(digits[2].tip.y-digits[2].base.y)
                for cut in [DirectorFigure.Cut.flight,.tailored,.wrap] {
                    let suit=DirectorFigure(cut:cut,coat:spec.coat,trousers:spec.trousers,accent:spec.accent,
                                        metal:spec.metal,build:spec.build,stance:spec.stance,hem:spec.hem,emblem:spec.emblem)
                    var actor=model
                    actor.figure=suit
                    let parts=try suit.parts(actor,speaking:false)
                    for name in ["近臂","远臂"] {
                        guard let arm=parts.first(where:{ $0.joint==name }),let hand=arm.fingers,
                              let palm=arm.limb?.end,let folded=DirectorFigure.foldedHand(arm,head:actor),
                              let fist=arm.art.replacingPositions(folded) else { throw DirectorFigure.invalid }
                        try DirectorDrawing.requireOpenHand(arm)
                        check(zip(digits,hand).allSatisfy { abs(($0.tip.y-$0.base.y)-($1.tip.y-$1.base.y))<1e-6 },
                              "costume and hand depth preserve each finger's longitudinal measurement")
                        var mirrored=actor
                        mirrored.view = .left
                        guard let other=DirectorFigure.foldedHand(arm.lookingLeft(),head:mirrored) else { throw DirectorFigure.invalid }
                        check(zip(folded,other).allSatisfy { Vec2(-$0.x,$0.y).distance(to:$1)<1e-6 },
                              "both folded hand drawings follow the mirrored wrist")
                        func extent(_ art:VectorArt,_ first:Int) -> Double? {
                            let fingers=VectorArt(shapes:Array(art.shapes[first...]))
                            return PointEditing.points(in:fingers).map(\.position.y).max()
                        }
                        guard let first=hand.map(\.first).min(),
                              let openY=extent(arm.art,first),let closedY=extent(fist,first) else { throw DirectorFigure.invalid }
                        check(closedY>palm.y && closedY-palm.y < 0.45*(openY-palm.y),
                              "the closed silhouette ends at the knuckles")
                        let thumb=hand[0],middle=hand[2]
                        let cover=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[fist.shapes[thumb.first]]),tolerance:0)
                        if thumb.first>middle.first {
                            check(cover(middle.base),"the palm view lays the thumb over the folded middle finger")
                        } else {
                            check(!cover(middle.base),"the back view hides the thumb behind the curled index finger")
                        }
                        let points=PointEditing.points(in:arm.art)
                        let slots=points.map { point in
                            hand.firstIndex { ($0.first..<($0.first+$0.count)).contains(point.ref.shape) }
                        }
                        func projected(_ pose:DirectorStage.HandPose,useFist:Bool=true) -> [Vec2] {
                            points.indices.map { i in
                                let p=points[i].position
                                guard let digit=slots[i] else { return p }
                                return DirectorStage.fingerPoint(p,index:digit,digits:hand,palm:palm,pose:pose,
                                                                 folded:useFist ? folded[i] : nil)
                            }
                        }
                        check(projected(.grip)==projected(.grip,useFist:false),"a loaded grip retains its contact points")
                        if cut == .tailored {
                            var edited=points.map(\.position)
                            guard let nail=points.firstIndex(where:{ $0.ref.shape==middle.first+2 }) else {
                                throw DirectorFigure.invalid
                            }
                            edited[nail].x+=0.05
                            guard let ink=arm.art.replacingPositions(edited) else { throw DirectorFigure.invalid }
                            let custom=arm.withArt(ink).withFingers(hand)
                            check(custom.fingers==hand && DirectorFigure.foldedHand(custom,head:actor)==nil,
                                  "a repainted finger keeps its joints and bypasses the measured fist")
                            var previous=Double.infinity
                            for frame in 0...20 {
                                let curl=Double(frame)/20
                                let pose=DirectorStage.HandPose(spread:1-curl,bends:Array(repeating:curl,count:5))
                                guard let art=arm.art.replacingPositions(projected(pose)),
                                      let tip=LiveCloth.polygon(art.shapes[middle.first]).map(\.y).max() else {
                                    throw DirectorFigure.invalid
                                }
                                check(tip<=previous+0.02,"the middle fingertip never jumps back out during a close")
                                previous=tip
                            }
                        }
                    }
                }
            }
            check(sizes[1]-sizes[0]>4,"finger length responds to character design")
        }
    }

    /// Check the actual four local gradients in canvas coordinates.
    /// The shared elevation may not be the same fraction of each box.
    private static func valleyLightChecks(_ layers:[Layer],style:DirectorBoard.OriginalLook.Style) throws {
        let ranges=layers.filter { $0.tags.contains("film-design-mountain") }
        guard ranges.count==2,let back=ranges[0].art,let front=ranges[1].art else { throw DirectorFigure.invalid }
        check(zip(back.shapes.dropFirst(4),front.shapes.dropFirst(4)).allSatisfy { $0.opacity<$1.opacity },
              "distant ridge breaks stay quieter than the foreground rock")
        for art in [back,front] {
            let panels=art.shapes.prefix(4)
            let boxes=panels.map { VectorArt.computeBounds([$0]) }
            guard let high=boxes.map(\.minY).min(),let floor=boxes.map(\.maxY).max() else { throw DirectorFigure.invalid }
            let gradient=try panels.map { shape -> Gradient in
                guard let g=shape.gradient else { throw DirectorFigure.invalid }
                try PaintStyle.check(g)
                return g
            }
            if style == .comic {
                check(gradient.allSatisfy { $0.stops?.count==2 },"graphic planes retain the two-tone wash")
                continue
            }
            check(gradient.contains { $0.stops?.count==5 },"light gathers at the foot of the range")
            func channels(_ i:Int,_ y:Double) throws -> [Int] {
                let u=(y-boxes[i].minY)/boxes[i].height
                guard let stops=gradient[i].stops,
                      let j=stops.indices.dropFirst().first(where:{ stops[$0].offset>=u }) else { throw DirectorFigure.invalid }
                let a=stops[j-1],b=stops[j]
                let t=(u-a.offset)/(b.offset-a.offset)
                guard let rgb=DirectorCelPaint.rgb(HexColor.mix(a.hex,b.hex,t)) else { throw DirectorFigure.invalid }
                return rgb
            }
            var error=0
            for i in 1...3 {
                let top=max(boxes[i-1].minY,boxes[i].minY)
                for step in 0...30 {
                    let y=top+(floor-top)*Double(step)/30
                    let a=try channels(i-1,y),b=try channels(i,y)
                    for j in 0...2 { error=max(error,abs(a[j]-b[j])) }
                }
            }
            check(error<=1 && high<floor-212,"no colour step larger than rounding at any adjacent panels")
        }
    }

    static func landscapeBrushChecks(_ scene:DirectorScenery,board:DirectorBoard,layers:[Layer]) throws {
        guard let sky=layers.first(where:{ $0.name=="鎏金积云天" })?.art,
              let town=layers.first(where:{ $0.name=="谷底小镇" })?.art,
              let stone=layers.first(where:{ $0.name=="站台地面" })?.art,
              var look=board.originalLook else { throw DirectorFigure.invalid }
        let cloud=PointEditing.points(in:sky).filter { $0.ref.shape>=13 }
        check(cloud.allSatisfy { $0.position.y>=200+$0.position.x*46/1920 } &&
              cloud.contains { $0.ref.shape==19 && $0.position.y<275 },
              "sunlit cumulus controls fit below the sloping eave and above the horizon")
        let peaks=layers.filter { $0.tags.contains("film-design-mountain") }
        check(peaks.count==2 && peaks.allSatisfy { $0.art?.shapes.count==20 } && town.shapes.count==35,
              "the two ranges share the spare detail budget without dropping a street")
        for layer in peaks {
            guard let hill=layer.art else { throw DirectorFigure.invalid }
            check(hill.pointTopology.prefix(4).allSatisfy { $0.contains("C") && $0.contains("L") },
                  "some shoulders turn over softly while ledges keep a broken line")
            let inside=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:Array(hill.shapes.prefix(4))),tolerance:0.1)
            check(hill.shapes.dropFirst(4).allSatisfy { LiveCloth.polygon($0).allSatisfy(inside) },
                  "each lit and shaded slope stays inside its own mountain silhouette")
        }
        for i in stride(from:19,to:34,by:3) {
            let wall=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[town.shapes[i]]),tolerance:0.02)
            check(LiveCloth.polygon(town.shapes[i+2]).allSatisfy(wall),
                  "grouped window lights do not spill off their own row of houses")
        }
        guard stone.shapes.count==37 else { throw DirectorFigure.invalid }
        let post=Array(LiveCloth.polygon(stone.shapes[9]).prefix(4))
        check(post.count==4 && post[0].y==840 && post[3].y==867 && post[3].x-post[0].x == -78,
              "a rail listed after the paving projects from its foot away from the right-hand sun")
        var windows=Set<String>()
        for style in DirectorBoard.OriginalLook.Style.allCases {
            look.style=style
            let styled=DirectorScenery.lightSet(layers,look:look,marks:[34])
            try valleyLightChecks(styled,style:style)
            _=try scene.measureProduction(styled,marks:[34])
            guard let houses=styled.first(where:{ $0.name=="谷底小镇" })?.art else { throw DirectorFigure.invalid }
            check(houses.pointTopology==town.pointTopology && (houses.shapes[20].gradient != nil)==(style == .anime),
                  "style-specific tiled roofs retain the director's editable topology")
            guard let weather=styled.first(where:{ $0.name=="鎏金积云天" })?.art,
                  let sun=weather.shapes[4].gradient else { throw DirectorFigure.invalid }
            let position=VectorArt.computeBounds([weather.shapes[4]]).center
            check(sun.isRadial && position.x==1560 && HexColor.parse(sun.toHex).a==0 &&
                  weather.shapes[2].gradient?.toHex==weather.shapes[3].fillHex,
                  "the glow stays on the authored bearing and the final sky wash meets the horizon")
            if style == .anime {
                let ranges=styled.filter { $0.tags.contains("film-design-mountain") }
                check(ranges.count==2 && ranges.allSatisfy { layer in
                    guard let art=layer.art else { return false }
                    return art.shapes.dropFirst(4).allSatisfy {
                        guard let g=$0.gradient else { return false }
                        return HexColor.parse(g.fromHex).a==1 && HexColor.parse(g.toHex).a==0
                    }
                },"the ridge crest keeps its pigment as the lower ribs dissolve into valley haze")
                var invisible=styled
                guard let icon=invisible.firstIndex(where:{ $0.name==scene.landmark }),
                      var art=invisible[icon].art else { throw DirectorFigure.invalid }
                for j in art.shapes.indices { art.shapes[j].opacity=0 }
                invisible[icon].art=art
                check((try? scene.measureProduction(invisible,marks:[34]))==nil,
                      "a clock with fully transparent strokes cannot qualify as a visible landmark")
                let trail=weather.shapes[5].gradient
                check(trail?.stops?.count==4 && trail?.toHex.suffix(2)=="00",
                      "distant streaks fade out instead of cutting across the close-up")
            }
            windows.insert(houses.shapes[21].fillHex)
        }
        check(windows.count==3,"window pigments respond to all three art directions")
    }

    static func cloudLiftChecks(_ scene:DirectorScenery,in project:Project) throws {
        guard let sky=project.layers.first(where:{ $0.tags.contains("film-weather:cloudsRight") }),
              let art=sky.art,let track=sky.pointAnimation,let first=track.keys.first,let last=track.keys.last else {
            throw DirectorFigure.invalid
        }
        let points=PointEditing.points(in:art)
        let clock=project.frameClock
        check(track.keys.map(\.time)==[0,48,96,143].map(clock.seconds) &&
              first.positions==points.map(\.position),"the cumulus starts on its ink and spans the three cuts")
        var low=0.0,high=0.0,shared=0
        for key in track.keys {
            var joined=true,stationary=true,clear=true
            var mapped=[Int:[Vec2:Vec2]]()
            for j in points.indices {
                let shape=points[j].ref.shape
                let p=points[j].position,q=key.positions[j]
                if shape<5 { stationary = stationary && p==q }
                if (5..<13).contains(shape) { stationary = stationary && p.y==q.y }
                guard (13..<21).contains(shape) else { continue }
                let bank=(shape-5)/4
                if let other=mapped[bank,default:[:]].updateValue(q,forKey:p) {
                    joined = joined && other==q
                    shared+=1
                }
                clear = clear && q.y>=200+q.x*46/1920
                low=min(low,q.y-p.y)
                high=max(high,q.y-p.y)
            }
            check(stationary && clear && joined,"fixed skylight, level high streaks and registered moving cloud edges")
        }
        check(shared>0 && low < -2 && high>2 && max(-low,high)<16,
              "different parts of the same sky rise and settle within the lift envelope")
        var layers=try scene.layers()
        try DirectorSetDrawing.animate(scene,in:&layers,exposures:[0..<25,96..<144],clock:clock)
        let returning=layers.first { $0.tags.contains("film-weather:cloudsRight") }?.pointAnimation
        check(returning?.keys.last?.positions==last.positions &&
              returning?.positions(at:clock.seconds(96))==track.positions(at:clock.seconds(96)),
              "leaving the station and returning does not reset the updraft")
    }

    private static func pineMotionChecks(_ scene:DirectorScenery,in project:Project) throws {
        guard let layer=project.layers.first(where:{ $0.tags.contains("film-weather:pineRight") }),
              let art=layer.art,let track=layer.pointAnimation,let first=track.keys.first,
              let last=track.keys.last else { throw DirectorFigure.invalid }
        let clock=project.frameClock
        let points=PointEditing.points(in:art)
        let rest=points.map(\.position)
        check(art.shapes.count==33 && first.positions==rest && last.time==clock.seconds(143) &&
              track.keys.filter(\.hold).count==1 && last.hold,
              "the rooted tree keeps its path budget and one wind interval across the station cuts")
        let times=Set(track.keys.map(\.time))
        check(track.keys.count<37 && (0..<6).allSatisfy { times.contains(Double($0)) },
              "thin repeated tree positions without shifting the whole-second wind samples")
        for j in 6..<15 {
            let twig=art.shapes[j].commands
            let inside=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[art.shapes[15+2*(j-6)]]),tolerance:0.1)
            check([2,4].allSatisfy { twig[$0].endPoint.map(inside)==true },
                  "both fork tips support the needle pad on bough \(j)")
        }
        var shared=0,peak=0.0,still=true,registered=true
        for key in track.keys {
            var mapped=[Vec2:Vec2]()
            for j in points.indices {
                let p=rest[j],q=key.positions[j]
                if points[j].ref.shape<4 || p.y>=830 { still = still && p==q }
                if let match=mapped.updateValue(q,forKey:p) {
                    registered = registered && match==q
                    if p != q { shared+=1 }
                }
                peak=max(peak,q.x-p.x)
            }
        }
        check(still && registered && shared>100 && peak>4 && peak<9,
              "the socket stays planted and the lit needle edges flex with the crown")
        var layers=try scene.layers()
        try DirectorSetDrawing.animate(scene,in:&layers,exposures:[0..<25,96..<144],clock:clock)
        let returning=layers.first { $0.tags.contains("film-weather:pineRight") }?.pointAnimation
        check(returning?.keys.last?.positions==last.positions &&
              returning?.positions(at:clock.seconds(96))==track.positions(at:clock.seconds(96)) &&
              returning?.keys.filter(\.hold).map(\.time)==[24,143].map(clock.seconds),
              "use absolute wind time after leaving the station and hold through only the hidden gap")
    }

    static func pineWeatherChecks() throws {
        // Synthetic geometry checks only. Keep the archived responses
        // untouched for stationLandmarkChecks and the application replay.
        func testSet(_ drift:Int,_ lean:Int,_ extra:String="") throws -> DirectorScenery {
            let text=#"""
            {"background":"626178","layout":{"vanish":900,"horizon":620,"shadow":"212337","air":"979CB2",
             "light":"FFE6AD","accent":"FCB042","lightX":1150,"seed":27},
             "pieces":[{"name":"空","depth":"far","paint":{"kind":"sky","rise":\#(drift)}},
              {"name":"山","depth":"far","paint":{"kind":"ridge"}},
              {"name":"树","depth":"near","paint":{"kind":"pine","x":414,"y":920,"size":652,"rise":\#(lean)}\#(extra)}]}
            """#
            let scene=try JSONDecoder().decode(DirectorScenery.self,from:Data(text.utf8))
            let (saved,repairs)=scene.settled()
            check(repairs.isEmpty,"the pine conforms to the contour and light grammar")
            return try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(saved))
        }
        let still=try testSet(0,260),left=try testSet(-12,260),right=try testSet(15,-185)
        let marked=try testSet(12,170,#","paths":["353452 M 410 910 L 422 917 L 416 876 Z"]"#)
        check(still.pieces.last?.motion==nil && left.pieces.last?.motion == .pineLeft &&
              right.pieces.last?.motion == .pineRight && left.pieces.last?.paths==still.pieces.last?.paths,
              "wind direction and persistent trunk lean are independent")
        check(marked.pieces.last?.motion==nil && marked.pieces.last?.paths.count==34,
              "custom paint keeps the original static brush and the artist's last contour")
        let clock=Project().frameClock
        guard let frames=clock.count(seconds:60) else { throw DirectorFigure.invalid }
        let minute=0..<frames
        for (scene,sign) in [(left,-1.0),(right,1.0)] {
            var layers=try scene.layers()
            try DirectorSetDrawing.animate(scene,in:&layers,exposures:[minute],clock:clock)
            guard let layer=layers.first(where:{ $0.name=="树" }),let track=layer.pointAnimation,
                  let first=track.keys.first,let last=track.keys.last else { throw DirectorFigure.invalid }
            let cost=layers.compactMap(\.pointAnimation).reduce(0) { total,track in
                total+track.keys.count*(track.keys.first?.positions.count ?? 0)
            }
            let offsets=zip(first.positions,last.positions).map { ($1.x-$0.x)*sign }
            check(cost<=360_000 && offsets.min()==0 && (offsets.max() ?? 0)>0.5 &&
                  last.time==clock.seconds(minute.upperBound-1) && last.hold,
                  "a minute preserves anchored roots and the downwind canopy within the weather budget")
        }
    }

    static func timedPortraitChecks(_ board:DirectorBoard,brief:String,in p:Project) throws {
        let cuts=board.cuts(6),cut=cuts[1],camera=p.camera
        guard let head=p.layers.first(where:{ $0.tags.contains("director:body:头") }) else {
            throw DirectorFigure.invalid
        }
        let notes=try DirectorStage.timedLensNotes(board,brief:brief,seconds:6,in:p)
        check(notes==["镜 2 · 推进 · F41→F66 · 缓入缓出","镜 4 · 拉远 · F115→F140 · 渐慢"],
              "the original GLM timing survives a portrait and a separate wide pull")
        for channel in [camera.x,camera.y,camera.zoom] {
            let keys=channel.keys.filter { $0.time>=36.0/24 && $0.time<72.0/24 }
            check(keys.map(\.time)==[36,41,66,71].map { Double($0)/24 } &&
                  keys.map(\.easing)==[.segmentStep,.easeInOut,.segmentStep,.segmentStep],
                  "hold, timed travel, hold with no intermediate camera keys")
        }
        func zoom(_ frame:Double) -> Double { camera.zoom.value(at:frame/24) }
        let start=zoom(41),end=zoom(66)
        check(start>2 && start==zoom(36) && end>start && end==zoom(71.75) &&
              abs(zoom(53.5)-(start+end)*0.5)<1e-8 && zoom(35.75)==1 && zoom(72)==1,
              "the second lens changes scale only during the authored ramp")
        check(zoom(108)==zoom(115) && zoom(115)>1 && zoom(115)<=1.24 && zoom(140)==1 && zoom(143)==1,
              "leave the landmark pull on its original staging")
        let centre=Pose(project:p,time:36.0/24).camera.center
        for frame in cut {
            let pose=Pose(project:p,time:p.frameClock.seconds(frame))
            guard let box=EvaluatedFraming.bounds(head.id,pose:pose) else { throw DirectorFigure.invalid }
            check(centre.distance(to:pose.camera.center)<1e-8 && box.height*pose.camera.zoom>240 &&
                  DirectorStage.ensembleFits(box,centre:centre,zoom:pose.camera.zoom,width:1920,height:1080,safeFraction:0.91),
                  "the moving head stays clear of the frame on a fixed portrait axis")
        }
        var grouped=p
        var alternate=Layer(name:"另一角度",kind:.group)
        alternate.tags=["director:drawn-rig","director:angle:back"]
        grouped.layers.append(alternate)
        let reread=try DirectorStage.timedLensNotes(board,brief:brief,seconds:6,in:grouped)
        check(reread==notes,"an unused view rig cannot change the measured portrait")
        guard let index=grouped.layers.firstIndex(where:{ $0.id==head.id }) else { throw DirectorFigure.invalid }
        grouped.layers[index].parentID=nil
        check((try? DirectorStage.timedLensNotes(board,brief:brief,seconds:6,in:grouped))==nil,
              "a detached head cannot certify a push on another rig")
        var shifted=p
        for i in shifted.camera.x.keys.indices where (1.5..<3.0).contains(shifted.camera.x.keys[i].time) {
            shifted.camera.x.keys[i].value+=5
        }
        check((try? DirectorStage.timedLensNotes(board,brief:brief,seconds:6,in:shifted))==nil,
              "reject a displaced axis even when every timing key survived")
        var dense=p
        dense.camera.zoom.setKey(time:50.0/24,value:zoom(50))
        check((try? DirectorStage.timedLensNotes(board,brief:brief,seconds:6,in:dense))==nil,
              "reject hidden camera keys inside a portrait push")
    }

    static func smileLidChecks(_ part:DirectorPart,in p:Project) throws {
        guard let eyes=part.eyeGroups,eyes.count==2,
              let layer=p.layers.first(where:{ $0.tags.contains("director:body:头") }) else {
            throw DirectorFigure.invalid
        }
        // Measure signed depth from the two corners, so a simple
        // translation, tilt or vertical squeeze cannot pass as a smile.
        func depth(_ shape:VectorShape) throws -> Double {
            let c=shape.commands
            guard c.count==6,case .move(let a)=c[0],case .cubic(_,_,let top)=c[1],
                  case .cubic(_,_,let b)=c[2],case .cubic(_,_,let base)=c[3] else {
                throw DirectorFigure.invalid
            }
            let n=(b-a).perpendicular
            return (base-a).dot(n)/(a-top).dot(n)
        }
        func sample(_ frame:Int) throws -> [Double] {
            guard let art=layer.vectorArt(at:p.frameClock.seconds(frame)) else { throw DirectorFigure.invalid }
            return try eyes.map { group in
                let i=group.first
                let white=VectorArt(shapes:[art.shapes[i+1]])
                let visible=DirectorDrawing.Retouch.paintCoverage(white,tolerance:0)
                let pigment=VectorArt(shapes:Array(art.shapes[(i+2)...(i+4)]))
                check(PointEditing.points(in:pigment).allSatisfy { visible($0.position) },
                      "the summit actor's gaze and glint stay between the lids at frame \(frame)")
                return try depth(art.shapes[i+1])
            }
        }
        let rest=try sample(36),onset=try sample(46),peak=try sample(50),held=try sample(63)
        // Measure the actual ring, without paint padding. The smile
        // must leave the circular section readable in both projections.
        func disk(_ frame:Int,_ group:DirectorPart.EyeGroup) throws -> Rect {
            guard let art=layer.vectorArt(at:p.frameClock.seconds(frame)) else { throw DirectorFigure.invalid }
            let i=group.first+2
            let ring=VectorArt(shapes:[art.shapes[i]])
            let box=Rect.bounding(points:PointEditing.points(in:ring).map(\.position))
            // Bound the dark rim on the actual curves. Control handles
            // can extend below the point where the two arcs turn back.
            func bottom(_ index:Int) throws -> Double {
                guard let y=art.shapes[index].commands.compactMap({ $0.endPoint?.y }).max() else {
                    throw DirectorFigure.invalid
                }
                return y
            }
            let thickness=try bottom(i)-bottom(i+1)
            check(thickness>box.height*0.012,"the lower rim remains visible at frame \(frame)")
            return box
        }
        for eye in eyes {
            let before=try disk(36,eye),atPeak=try disk(50,eye),after=try disk(63,eye)
            check(abs(before.width-atPeak.width)<1e-6 && atPeak.height>before.height*0.75 &&
                  after.height>atPeak.height && after.height<before.height,
                  "the iris holds its width and most of its depth while the cheek rises")
        }
        for i in eyes.indices {
            check(rest[i]>onset[i] && onset[i]>peak[i] && peak[i]>0 &&
                  peak[i]<held[i] && held[i]<rest[i]*0.75,
                  "each cheek raises the lower arch, then releases part of the smile")
        }
        for frame in [71,72,108] {
            let next=try sample(frame)
            check(zip(held,next).allSatisfy { abs($0-$1)<1e-6 },
                  "the settled lower arch survives the cut at frame \(frame)")
        }
    }

    private static func armShadowChecks(_ film:Project,actor:String,part:DirectorPart,
                                        ray:Vec2,frames:[Double]) throws {
        let tag="director:arm-shadow"
        guard let arm=film.layers.first(where:{ $0.name==actor+" · 近臂" }),
              let digits=part.fingers,let first=digits.map(\.first).min(),
              let copy=film.layers.first(where:{ $0.parentID==arm.id && $0.tags.contains(tag) }),
              let art=copy.art else { throw DirectionFailure("缺少近臂的衣上投影") }
        let slots=Set([0,first-5]+digits.map(\.first))
        check(arm.childIDs.contains(copy.id) && copy.order<0 && art.shapes.count==7 &&
              copy.bounds==arm.bounds && copy.weightOverrides==arm.weightOverrides &&
              copy.boundBoneIDs==arm.boundBoneIDs && copy.bindingMode == .smooth &&
              copy.smartShapes?.map(\.driver)==arm.smartShapes?.map(\.driver),
              "seven silhouettes share the exact grid, palette, elbow and shoulder corrections")
        let receivers=copy.maskStencils.compactMap { film.layer($0.source)?.name }
        check(receivers==["远腿","近腿","远臂","远袖口","躯干","腰封","头","衣领"].map { actor+" · "+$0 } &&
              copy.maskStencils.map(\.operation)==[.add,.add,.add,.add,.add,.add,.subtract,.add] &&
              copy.maskStencils.allSatisfy { $0.excludeStrokes==true },
              "use the clothing outlines in visual order, with the face and neck occluding the torso")
        let offset=ray*min(14,max(5,arm.bounds.height*0.052))*(ray.x==0 ? 0.65 : 1)
        for frame in frames {
            let pose=Pose.unprojected(project:film,time:frame/24)
            guard let source=VectorPointPose(layer:arm,pose:pose)?.canvas,
                  let plate=VectorPointPose(layer:copy,pose:pose)?.canvas else {
                throw DirectionFailure("衣上投影无法求姿势")
            }
            let a=PointEditing.points(in:source).filter { slots.contains($0.ref.shape) }
            let b=PointEditing.points(in:plate)
            check(pose.isVisible(copy) && a.count==b.count && zip(a,b).allSatisfy {
                ($0.position+offset).distance(to:$1.position)<0.001
            },"posed sleeve, palm and each fingertip cast in the same stage direction at \(frame)")
        }
        if let keys=arm.pointAnimation?.keys {
            guard let motion=copy.pointAnimation,let first=keys.first,let reduced=motion.keys.first else {
                throw DirectionFailure("转腕时衣上投影没有保留手掌动画")
            }
            check(motion.keys.map(\.time)==keys.map(\.time) && motion.keys.map(\.hold)==keys.map(\.hold) &&
                  2*reduced.positions.count<first.positions.count && art.shapes.suffix(5).allSatisfy {
                      $0.pointRig==Array(repeating:2,count:$0.commands.count)
                  },"pin all five digits to the palm without storing the interior costume strokes")
        }
    }

    static func armShadowStyleChecks() throws {
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let text=TurnaroundFixture.quarterReply(style)
            let reply=try JSONDecoder().decode(DirectorDrawing.self,from:Data(text.utf8))
            guard var head=reply.pieces.first?.portrait,let outfit=head.figure else { throw DirectorFigure.invalid }
            head.view=style == .ink ? .left : .right
            head.style=style
            let parts=try outfit.parts(head,speaking:false)
            var film=Project(name:"布料投影")
            film.duration=2
            film.fps=24
            let rig=try DirectorStage.install(.drawing(parts),name:"演员",index:0,original:Project(),into:&film)
            guard let part=parts.first(where:{ $0.joint=="近臂" }),let index=rig.joints[part.joint],
                  let bones=rig.drawnLimbs[part.joint] else { throw DirectorFigure.invalid }
            var look=TurnaroundFixture.look
            look.style=style
            let top=style == .comic
            look.key=top ? .overhead : .upperLeft
            let root=rig.base
            film.layers[root].anim.scaleX.setKey(time:0,value:-1.12)
            film.layers[root].anim.rotation.setKey(time:0,value:19)
            film.bones[bones[0]].anim.rotation.setKey(time:0,value:42)
            film.bones[bones[1]].anim.rotation.setKey(time:0,value:-70)
            func lit(_ key:DirectorBoard.OriginalLook,_ enabled:Bool) throws -> Project {
                var p=film
                try DirectorStage.installCharacterLight(key,rig:rig,actor:0,parts:parts,angles:[:],
                    cuts:[0..<24,24..<48],allowOverlays:enabled,in:&p)
                return p
            }
            let saved=try ProjectFile.decode(JSONEncoder().encode(lit(look,true)))
            try armShadowChecks(saved,actor:"演员",part:part,ray:top ? Vec2(0,1) : Vec2(0.65,0.76),frames:[0,23.5,47])
            var edited=film.layers[index]
            edited.art?.shapes[0].commands[1] = .line(Vec2(0,-200))
            let altered=try DirectorFigure.armShadow(part,head:head,arm:edited,tint:look.shadow)
            check(altered==nil,"redrawn sleeve is never interpreted as the figure pattern")
            var diffuse=look
            diffuse.key = .diffuse
            for quiet in [try lit(diffuse,true),try lit(look,false)] {
                check(!quiet.layers.contains { $0.tags.contains("director:arm-shadow") },
                      "no extra directional shadow on diffuse or protected shots")
            }
        }
    }

    static func edgeExposureChecks(_ name:String,in project:Project) throws {
        for piece in ["头","躯干"] {
            guard let surface=project.layers.first(where:{ $0.name==name+" · "+piece }),
                  let rim=project.layers.first(where:{ $0.parentID==surface.id && $0.tags.contains("director:edge-light") }),
                  let last=rim.maskStencils.last,let plate=project.layer(last.source) else {
                throw DirectionFailure("missing contour on "+piece)
            }
            check(!plate.visible && plate.parentID==surface.id && plate.boundBoneIDs==surface.boundBoneIDs &&
                  plate.art?.pointTopology==surface.art?.pointTopology && plate.smartShapes==surface.smartShapes &&
                  rim.maskStencils.first==MaskStencil(source:surface.id,excludeStrokes:true) &&
                  last==MaskStencil(source:plate.id,operation:.subtract),
                  "the GLM portrait and tailored coat retain native animated silhouettes")
            if piece=="躯干" {
                let masks=rim.maskStencils
                guard masks.count==4,let arm=project.layer(masks[1].source),let copy=project.layer(masks[2].source) else {
                    throw DirectionFailure("missing shoulder stencils")
                }
                check(arm.name==name+" · 远臂" && masks[1]==MaskStencil(source:arm.id,excludeStrokes:true) &&
                      masks[2]==MaskStencil(source:copy.id,operation:.subtract) && copy.parentID==arm.id &&
                      !copy.visible && copy.bindingMode == .smooth && copy.boundBoneIDs==arm.boundBoneIDs &&
                      copy.smartShapes==arm.smartShapes && copy.weightOverrides==arm.weightOverrides,
                      "subtract both displaced shapes after joining the coat and rear sleeve")
                for f in [0,35,36,71,72,89,107,108,130,143] {
                    let pose=Pose.unprojected(project:project,time:project.frameClock.seconds(f))
                    func offset(_ layer:Layer,_ matte:Layer) throws -> Vec2 {
                        guard let a=VectorPointPose(layer:layer,pose:pose)?.canvas,
                              let b=VectorPointPose(layer:matte,pose:pose)?.canvas else { throw DirectorFigure.invalid }
                        let points=PointEditing.points(in:a),moved=PointEditing.points(in:b)
                        guard points.count==moved.count,!points.isEmpty else { throw DirectorFigure.invalid }
                        let ray=moved[0].position-points[0].position
                        check(points.indices.allSatisfy {
                            (moved[$0].position-points[$0].position).distance(to:ray)<1e-6
                        },"every displaced handle follows the skinned shoulder")
                        return ray
                    }
                    let a=try offset(arm,copy),b=try offset(surface,plate)
                    check(a.distance(to:b)<1e-6 && a.x<0 && a.y>0,"no change of key direction at a cut or wave")
                }
                continue
            }
            check(rim.maskStencils.count==2,"the head keeps a separate key light")
            guard let full=surface.pointAnimation,let reduced=plate.pointAnimation,
                  let first=full.keys.first,let last=full.keys.last else { throw DirectorPortrait.invalid }
            let slots=first.positions.count
            check(full.keys.count*slots>30_000 && reduced.keys.count*slots<=30_000 &&
                  plate.tags.contains(DirectorStage.compactEdgeTag) &&
                  reduced.keys.first==first && reduced.keys.last==last && reduced.keys.allSatisfy(full.keys.contains),
                  "only the hidden stencil takes a subset of the original acting keys")
            var peak=0.0
            for i in full.keys.indices.dropLast() {
                let key=full.keys[i],next=full.keys[i+1]
                if key.hold {
                    check(reduced.key(at:key.time)==key && reduced.key(at:next.time)==next,"pin both sides of a cut")
                }
                for t in [key.time,(key.time+next.time)/2] {
                    guard let a=full.positions(at:t),let b=reduced.positions(at:t),a.count==b.count else {
                        throw DirectorPortrait.invalid
                    }
                    for j in a.indices { peak=max(peak,a[j].distance(to:b[j])) }
                }
            }
            check(peak<=0.080001,"all moving locks, brows and lids stay registered through half exposures")
            var curved=full
            curved.keys[1].easing = .easeInOut
            let unsupported=try DirectorStage.edgeMotion(curved,compact:true)
            let freehand=try DirectorStage.edgeMotion(full,compact:false)
            check(unsupported==nil && freehand==nil,"no linear shortcut on authored curves or imported drawings")
            var rapid=full
            for i in rapid.keys.indices {
                rapid.keys[i].positions[0].x=first.positions[0].x+(i.isMultiple(of:2) ? 1 : -1)
            }
            let rejected=try DirectorStage.edgeMotion(rapid,compact:true)
            check(rejected==nil,"a second attempt cannot discard rapid turns to make the stencil fit")
        }
    }

    static func clockBrushChecks() throws {
        // Synthetic dial measurements. No new artwork is substituted
        // into the archived story or its application preview.
        func dial(_ time:Int,_ light:Int,_ weather:String="cumulus",_ radius:Int=106) throws -> (DirectorScenery,VectorArt) {
            let text=#"""
            {"background":"26301E","landmark":"钟",
            "layout":{"vanish":740,"horizon":560,"shadow":"35344C","air":"969BCA","light":"FFE3A2","accent":"B78631","lightX":\#(light)},
            "pieces":[{"name":"天","depth":"far","paint":{"kind":"sky","clouds":"\#(weather)","rise":-20}},
                      {"name":"钟","depth":"mid","paint":{"kind":"clock","x":990,"y":520,"size":\#(radius),"minute":\#(time)}},
                      {"name":"檐","depth":"near","paint":{"kind":"eave","y":174}}]}
            """#
            let input=try JSONDecoder().decode(DirectorScenery.self,from:Data(text.utf8))
            let (scene,report)=input.settled()
            guard let art=try scene.layers().first(where:{ $0.name=="钟" })?.art else { throw DirectionFailure("缺少钟面原画") }
            check(report.isEmpty && art.shapes.count<=40,"clock contours and finishes stay in the set grammar")
            return (scene,art)
        }
        let axle=Vec2(990,520)
        for minute in [0,15,180,380,613,719] {
            let (_,left)=try dial(minute,150)
            let (_,right)=try dial(minute,1750)
            guard left.shapes.count==40,right.shapes.count==40,
                  let a=left.shapes[1].gradient,let b=right.shapes[1].gradient else { throw DirectionFailure("铜钟的轮廓或材质缺失") }
            check(a.start==Vec2(1,0) && b.start==Vec2(0,0) && a.stops==b.stops &&
                  left.shapes[8] != right.shapes[8] && left.shapes[9...24]==right.shapes[9...24],
                  "turning the light reverses the brass sheen and glass catch without turning the hands")
            let marks=right.shapes[9...20]
            check(marks.allSatisfy { $0.commands.count==26 },"twelve hours each carry four minute divisions")
            for (index,period) in [(21,720.0),(22,60.0)] {
                let angle=Double(minute)*2*Double.pi/period
                let direction=Vec2(sin(angle),-cos(angle))
                guard let tip=right.shapes[index].commands[4].endPoint else { throw DirectionFailure("缺少指针尖端") }
                let delta=tip-axle
                check(abs(delta.dot(direction.perpendicular))<0.8 && delta.dot(direction)>44 &&
                      delta.length<65,"the indicated time is preserved with clearance to the hour marks")
            }
        }
        let (clear,clock)=try dial(180,1750,"clear")
        check(clock.shapes.count==37 && clear.pieces[1].lights?.contains(where:{ $0.field == .skyMirror })==false,
              "a clear sky cannot add a phantom cloud to the dial")
        let (_,small)=try dial(719,230,"veil",62)
        check(small.shapes.count==36 && small.shapes[6].commands.count==5,
              "small clocks retain the simple hour marks")
        let (overcast,_)=try dial(33,150,"storm")
        let reopened=try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(overcast))
        var project=Project()
        project.fps=24
        project.duration=60
        let rate=project.frameClock
        var layers=try reopened.layers()
        try DirectorSetDrawing.animate(reopened,in:&layers,exposures:[0..<48,96..<1440],clock:rate)
        guard let glass=layers.first(where:{ $0.name=="钟" }),let ink=glass.art,let track=glass.pointAnimation,
              let start=track.keys.first,let end=track.keys.last else { throw DirectionFailure("雨天钟面缺少反射动画") }
        let points=PointEditing.points(in:ink)
        let ids=points.indices.filter { (6...7).contains(points[$0].ref.shape) }
        check(track.keys.filter(\.hold).map(\.time)==[47,1439].map(rate.seconds) &&
              ids.contains { end.positions[$0].x<start.positions[$0].x-1 } &&
              ids.allSatisfy { end.positions[$0].distance(to:axle)<85 },
              "the reflected storm follows leftward weather and stays within the glass for a minute")
    }

    private static func clockReflectionChecks(_ project:Project) throws {
        guard let dial=project.layers.first(where:{ $0.tags.contains("film-weather:clockGlass") }),
              let art=dial.art,let echo=dial.pointAnimation,
              let sky=project.layers.first(where:{ $0.tags.contains("film-weather:cloudsRight") }),
              let clouds=sky.pointAnimation else { throw DirectionFailure("山站原画缺少天空或钟面反射轨道") }
        let points=PointEditing.points(in:art)
        let rest=points.map(\.position)
        check(art.shapes.count==40 && echo.keys.map(\.time)==clouds.keys.map(\.time) &&
              echo.keys.map(\.hold)==clouds.keys.map(\.hold) && echo.keys.first?.positions==rest,
              "the two reflected cloud strokes inherit the real sky timing across cuts")
        var peak=0.0
        for key in echo.keys {
            var aligned=true,stationary=true
            var contacts=[Vec2:Vec2]()
            for j in points.indices {
                let p=rest[j],q=key.positions[j]
                if (6...7).contains(points[j].ref.shape) {
                    if let shared=contacts.updateValue(q,forKey:p) {
                        // Several subpixel details can round to one stage coordinate.
                        aligned = aligned && shared.distance(to:q)<1
                    }
                    aligned = aligned && q.distance(to:Vec2(1280,560))<87
                    peak=max(peak,q.x-p.x)
                } else { stationary = stationary && p==q }
            }
            check(aligned && stationary,"wind changes the cloud image alone inside the stationary watch glass")
        }
        check(peak>2 && peak<12,"the miniature cloud follows the rightward sunset drift")
    }

    static func stationLandmarkChecks() throws {
        struct Summit:Decodable {
            let brief:String
            var board:DirectorBoard
            let actor:DirectorPortrait
            let scene:DirectorScenery
        }
        let document=try TurnaroundFixture.setReply("glm54-summit")
        var take=try JSONDecoder().decode(Summit.self,from:Data(document.utf8))
        take.board.originalLook?.style = .anime
        let board=take.board
        let scene=take.scene.settled().scene
        let sets=[board.setting:scene]
        let places=try FilmAgentStory.locations(take.brief,board:board)
        let marks=try DirectorScenery.productionMarks(board:board,places:places,brief:take.brief)
        guard let x=marks[board.setting],let prop=board.shots[0].prop,
              let dial=scene.pieces.first(where:{ $0.name==scene.landmark }) else { throw DirectorFigure.invalid }
        let proof=try scene.productionEvidence(marks:x)
        check(proof.landmark>=12 && (23...40).contains(dial.paths.count) && scene.pieces[0].motion == .cloudsRight,
              "the GLM station clock reads at the requested radius and the cumulus drifts right")
        check(scene.pieces.first(where:{ $0.name=="落日光晕" })?.opacity==40,
              "translucent paint honors the opacity next to tint")
        check(scene.showsLandmark(prop) && !scene.showsLandmark("钟") && !scene.showsLandmark("火车"),
              "only the qualified fixture name identifies a set prop")
        let ridges=scene.pieces.filter { $0.name.contains("山脊") }
        check(ridges.count==2 && ridges[0].paths[0].dropFirst(6) != ridges[1].paths[0].dropFirst(6),
              "two ranges with no hand-positioned baseline do not share a silhouette")
        let layers=try scene.layers()
        check(take.scene.settled().report.isEmpty,"retain the complete summit brush reply")
        try landscapeBrushChecks(scene,board:board,layers:layers)
        guard let town=layers.first(where:{ $0.name=="谷底小镇" })?.art else { throw DirectorFigure.invalid }
        check(town.bounds.maxY>=838,"the valley wash reaches the paving under the rail")
        let fixed=DirectorPropDrawing.fixedLandmark(prop,board:board,brief:take.brief,sets:sets)
        check(fixed?.paths.count==dial.paths.count,"reuse every contour from the real clock")
        check(DirectorPortrait.Request(board,actor:0)?.figureTrial==true,"a set reveal leaves the hand free")
        var carried=board
        carried.shots[0].carry=0
        check(DirectorPropDrawing.fixedLandmark(prop,board:carried,brief:take.brief,sets:sets)==nil &&
              DirectorPortrait.Request(carried,actor:0)?.figureTrial==false,"never bind a held item to the background")
        guard let request=DirectorPortrait.Request(board,actor:0),let fixed,
              let payload=try DirectorPortrait.Request.figureDocument(JSONEncoder().encode(take.actor)) else {
            throw DirectorFigure.invalid
        }
        var actor=try JSONDecoder().decode(DirectorDrawing.self,from:payload)
        try request.apply(to:&actor.pieces)
        let parts=try actor.parts()
        let film=try DirectorStage.compile(board,brief:take.brief,seconds:6,sources:[.drawing(parts)],
                    original:Project(),originalSets:sets,originalProps:[prop:fixed])
        let saved=try ProjectFile.decode(JSONEncoder().encode(film))
        try cloudLiftChecks(scene,in:saved)
        try clockReflectionChecks(saved)
        try clockBrushChecks()
        try pineMotionChecks(scene,in:saved)
        try pineWeatherChecks()
        try edgeExposureChecks(board.cast[0].name,in:saved)
        guard let arm=parts.first(where:{ $0.joint=="近臂" }) else { throw DirectionFailure("实测山站缺少近臂") }
        try armShadowChecks(saved,actor:board.cast[0].name,part:arm,ray:Vec2(-0.65,0.76),
                            frames:[0,50,75,78.5,89,102,107,107.5,108,122.25,143])
        try timedPortraitChecks(board,brief:take.brief,in:saved)
        try waveRecoveryChecks(board,brief:take.brief,in:saved)
        guard let head=parts.first(where:{ $0.joint=="头" }),let portrait=head.portrait,
              let bank=portrait.restingLips(head,moods:[.happy]),
              let track=saved.layers.first(where:{ $0.name==board.cast[0].name+" · 头" })?.pointAnimation else {
            throw DirectorFigure.invalid
        }
        try sweepMotionChecks(head,actor:board.cast[0].name,in:saved)
        try smileLidChecks(head,in:saved)
        let sites=PointEditing.points(in:head.art)
        func lips(_ frame:Int) throws -> [Vec2] {
            guard let row=track.positions(at:saved.frameClock.seconds(frame)) else { throw DirectorFigure.invalid }
            return sites.indices.filter { bank.range.contains(sites[$0].ref.shape) }.map { row[$0] }
        }
        let neutral=try lips(36),peak=try lips(50),smile=try lips(63)
        check(neutral != smile && peak != smile,"keep the settled smile instead of the peak")
        for f in [71,72,89,107,108,143] {
            let shape=try lips(f)
            check(shape==smile,"the embedded lip contours keep the smile through frame \(f)")
        }

        var talk=try JSONDecoder().decode(DirectorDrawing.Speaking.self,from:payload)
        try request.apply(to:&talk.pieces)
        let speech=try talk.checked(),name=board.cast[0].name
        let cuts=board.cuts(6)
        guard let active=speech.parts.first(where:{ $0.joint=="头" }) else { throw DirectorFigure.invalid }
        var p=Project()
        p.fps=24
        p.duration=6
        _=try DirectorStage.install(.drawing(speech.parts),name:name,index:0,original:Project(),into:&p)
        let target=try FilmAgentStory.prepareSpeaker(name,drawnMouths:speech.poses,in:&p)
        _=try FilmAgentStory.performDrawing(target,for:0,name:name,guide:nil,cuts:cuts,slots:[],roles:[:],
              shots:board.shots,refined:true,measuredHead:active,look:board.originalLook,in:&p)
        guard let mouth=p.layer(target),mouth.childIDs.count==4 else { throw DirectorFigure.invalid }
        for id in mouth.childIDs {
            guard let keys=p.layer(id)?.pointAnimation,let landed=keys.positions(at:63.0/24) else {
                throw DirectorFigure.invalid
            }
            check(landed != keys.positions(at:36.0/24) && landed==keys.positions(at:71.0/24) &&
                  landed==keys.positions(at:72.0/24) && landed==keys.positions(at:143.0/24),
                  "each switch drawing carries its own settled smile")
        }
        guard let phrase=FilmAgentStory.FacePhrase(actor:0,shot:board.shots[1],cut:cuts[1],cue:"") else {
            throw DirectorFigure.invalid
        }
        let blocked=FilmAgentStory.SmileHold.plan(board.shots,cuts:cuts,phrases:[1:phrase],blocked:[2])
        check(blocked.isEmpty,"the silent smile cannot override a speaking shot")
        var neutralCut=board.shots
        neutralCut[2].beat="笑意消失，她挥别。"
        check(FilmAgentStory.SmileHold.plan(neutralCut,cuts:cuts,phrases:[1:phrase]).isEmpty,
              "a fading smile is not a continuation")
    }

    /// Use the original actor, clock and adjacent picture beats. Measure
    /// the articulated wrist before the camera pulls back on the last shot.
    private static func waveRecoveryChecks(_ board:DirectorBoard,brief:String,in film:Project) throws {
        let notes=try DirectorStage.gestureNotes(board,brief:brief,seconds:6,in:film)
        check(notes.count==2 && notes[0].contains("F75→F103") && notes[0].contains("50%") &&
              notes[1].contains("落手 F108→F130"),"the GLM lift keeps its window and the hand settles in the next shot")
        guard let arm=film.layers.first(where:{ $0.kind == .vector && $0.tags.contains(DirectorFigure.Wave.tag) }),
              let hand=arm.pointAnimation,arm.boundBoneIDs.count==3,
              let elbow=film.bone(arm.boundBoneIDs[1]),
              let palm=film.bones.firstIndex(where:{ $0.id==arm.boundBoneIDs[2] }) else { throw DirectorFigure.invalid }
        func wrist(_ frame:Int) throws -> Vec2 {
            let pose=Pose.unprojected(project:film,time:film.frameClock.seconds(frame))
            guard let space=pose.layerTransform[arm.id] else { throw DirectorFigure.invalid }
            return space.apply(pose.boneTail(elbow))
        }
        let rest=try wrist(75),hold=try wrist(103),outgoing=try wrist(107),incoming=try wrist(108)
        let end=try wrist(130),last=try wrist(143)
        check(rest.y-hold.y>90 && (outgoing-hold).length<0.01 && (incoming-hold).length<0.01,
              "keep the lifted wrist through the cut, without a one-frame pop")
        let fall=try (108...130).map(wrist)
        let distances=zip(fall,fall.dropFirst()).map { ($1-$0).length }
        check((distances.max() ?? 100)<22 && distances.filter({ $0>1 }).count>=12 &&
              (end-rest).length<0.01 && (last-end).length<0.01,"one gradual recovery and a quiet final pose")
        func positions(_ frame:Int) throws -> [Vec2] {
            guard let points=hand.positions(at:film.frameClock.seconds(frame)) else { throw DirectorFigure.invalid }
            return points
        }
        let raised=try positions(107),matched=try positions(108),relaxed=try positions(143)
        let initial=try positions(75)
        check(raised==matched && raised != relaxed && initial==relaxed,"the open fingers follow the same cut and close")
        var edited=film
        edited.bones[palm].anim.rotation.setKey(time:117.0/24,value:47,easing:.linear)
        check((try? DirectorStage.gestureNotes(board,brief:brief,seconds:6,in:edited))==nil,
              "audit the wrist during recovery after the cut")

        func joins(_ script:DirectorBoard,_ text:String) -> Bool {
            (try? FilmWaveRelease.plan(script,brief:text,cuts:script.cuts(6),repair:nil,in:film)) != nil
        }
        for text in ["她挥手，挥完保持不动。","她挥手，没放下手。","她挥手，放下手机。","她挥手，右手放下手机。",
                     "她说：“挥手，放下手。”",
                     "她放下手，又挥手。","她挥手，她放下手里的书。"] {
            check(!joins(board,text),"a model beat cannot invent a second action: \(text)")
        }
        var other=board
        other.shots[3].beat="她没有放下手。"
        check(!joins(other,brief),"require agreement with the incoming beat")
        other.shots[3].beat="她放下左手。"
        check(!joins(other,brief),"a different hand cannot finish the wave")
        other=board
        other.shots[3].location="山谷"
        check(!joins(other,brief),"do not bridge a change of location")
        other=board
        other.shots[0].carry=0
        check(!joins(other,brief),"a hold from an earlier shot owns the hand")
        other=board
        other.shots[2].gestureTiming=nil
        check(joins(other,"她挥了挥手，手臂缓缓垂下。") && joins(other,"她挥别后轻轻放下手。"),
              "a full-shot greeting can have its own recovery")
    }

    static func cloudBrushChecks() throws {
        let source=try TurnaroundFixture.setReply("platform")
        func read(_ variant:String,_ input:String) throws -> DirectorScenery {
            let text=input.replacingOccurrences(of:#""kind":"sky""#,with:#""kind":"sky","clouds":"\#(variant)""#)
            return try JSONDecoder().decode(DirectorScenery.self,from:Data(text.utf8))
        }
        let system=DirectorScenery.instructions+"\n"+DirectorScenery.productionInstructions
        let location="Location: 雨站\nStory data: 檐下的风灯"
        let request=location+DirectorSetDrawing.instructions
        check(DirectorSetDrawing.brushBrief(system:system,input:request)==location &&
              DirectorSetDrawing.brushBrief(system:system,input:location)==nil &&
              DirectorSetDrawing.brushBrief(system:system+DirectorScenery.focusInstructions,input:request)==nil,
              "only replace the optional brush suffix on a regular refined set")
        let inferred=try JSONDecoder().decode(DirectorScenery.self,from:Data(source.utf8))
        let dry=source.replacingOccurrences(of:#""kind":"rain""#,with:#""kind":"shimmer""#)
        let fair=try JSONDecoder().decode(DirectorScenery.self,from:Data(dry.utf8))
        let sun=try read("cumulus",dry)
        check(fair.pieces[0].paths==sun.pieces[0].paths && fair.pieces[0].motion==nil,
              "a dry sky defaults to still cumulus")
        check((try? read("unknown",source))==nil,"reject unsupported cloud profiles")
        var film=Project(name:"云隙")
        film.canvasWidth=1920
        film.canvasHeight=1080
        film.duration=60
        film.fps=24
        let cuts=(0..<24).map { i in (i*60)..<(i*60+30) }
        var topologies=Set<[String]>()
        var speeds=[String:Double]()
        for mode in ["cumulus","storm","veil","clear"] {
            let scene=try read(mode,source)
            let piece=scene.pieces[0]
            let open=mode=="clear"
            check(piece.paths.count==(open ? 5 : 21) && (piece.lights?.count ?? 0)<=8 &&
                  scene.settled().report.isEmpty,"all sky strokes survive set validation for "+mode)
            if mode=="storm" {
                check(piece.paths==inferred.pieces[0].paths,"unspecified rainy sky selects the same storm")
            }
            let layers=try scene.layers()
            guard let sky=layers[1].art else { throw DirectorFigure.invalid }
            topologies.insert(sky.pointTopology)
            film.layers=Array(layers.prefix(4))
            try DirectorSetDrawing.animate(scene,in:&film.layers,exposures:cuts,clock:film.frameClock)
            let reopened=try ProjectFile.decode(JSONEncoder().encode(film))
            let layer=reopened.layers[1]
            if open {
                check(piece.motion==nil && layer.pointAnimation==nil,"clear sky holds even under a rain brush")
                continue
            }
            guard let track=layer.pointAnimation,let first=track.keys.first,let last=track.keys.last,
                  let foot=PointEditing.points(in:sky).firstIndex(where:{ $0.ref.shape==5 }) else { throw DirectorFigure.invalid }
            check(track.keys.count==48 && track.keys.count*first.positions.count<=24_000 &&
                  last.time==film.frameClock.seconds(1409),"24 visits to "+mode+" fit a minute and reopen")
            speeds[mode]=(first.positions[foot].x-last.positions[foot].x)/last.time
            let near=VectorArt.computeBounds([sky.shapes[18]])
            let far=VectorArt.computeBounds([sky.shapes[6]])
            check(near.height>far.height && near.maxY<far.maxY,"near clouds project higher and larger in "+mode)
        }
        check(topologies.count==4,"weather changes the contours, not just the palette")
        guard let veil=speeds["veil"],let bank=speeds["cumulus"],let rain=speeds["storm"] else { throw DirectorFigure.invalid }
        check(0<veil && veil<bank && bank<rain,"thin streaks drift more slowly than the storm ceiling")

        let legacy=try TurnaroundFixture.setReply("legacy-sky")
        let old=try JSONDecoder().decode(DirectorScenery.Piece.self,from:Data(legacy.utf8))
        let previous=DirectorScenery(background:inferred.background,pieces:[old]+Array(inferred.pieces.dropFirst().prefix(2)))
        var layers=try previous.layers()
        try DirectorSetDrawing.animate(previous,in:&layers,exposures:[0..<48],clock:film.frameClock)
        guard let archived=layers[1].art else { throw DirectorFigure.invalid }
        check(layers[1].pointAnimation?.keys.count==2 && PointEditing.points(in:archived).count==298,
              "previously expanded skies keep the original ink and wind")
        let custom=source.replacingOccurrences(of:#""name":"晚霞云隙""#,
            with:#""name":"晚霞云隙","paths":["AABDCE M 20 10 L 45 54 L 48 72 Z"],"lights":[{"path":0,"to":"CCEEFF","angle":30}]"#)
        let annotated=try read("cumulus",custom)
        check(annotated.pieces[0].lights?.last?.path==21 && annotated.settled().report.isEmpty,
              "hand painted sky light gets its own slot after the generated ink")
    }

    static func skylineChecks() throws {
        try stationLandmarkChecks()
        try cloudBrushChecks()
        func read(_ text:String) throws -> DirectorScenery {
            try JSONDecoder().decode(DirectorScenery.self,from:Data(text.utf8))
        }
        let source=try TurnaroundFixture.setReply("platform")
        let lake=try TurnaroundFixture.setReply("lake")
        let left=try read(source.replacingOccurrences(of:#""seed":131"#,with:#""seed":131,"lightX":0"#))
        let right=try read(source.replacingOccurrences(of:#""seed":131"#,with:#""seed":131,"lightX":1920"#))
        let original=try read(source)
        let sky="晚霞云隙"
        func paths(_ scene:DirectorScenery,_ name:String) -> [String] {
            scene.pieces.first { $0.name==name }?.paths ?? []
        }
        check(paths(original,"云岭").count==8 && paths(original,"江岸").count==8,
              "never spend the last four slots on an incomplete set of lit faces")
        let gables=try read(source.replacingOccurrences(of:#""kind":"town""#,with:#""kind":"town","roofs":"gables""#))
        let towers=try read(source.replacingOccurrences(of:#""kind":"town""#,with:#""kind":"town","roofs":"towers""#))
        check(paths(original,"城南灯火")==paths(gables,"城南灯火") &&
              paths(gables,"城南灯火") != paths(towers,"城南灯火") && paths(towers,"城南灯火").count==35,
              "choose gables at village scale but respect an explicit tower commission")
        for (key,value) in [(#""rise":-116"#,#""rise":9223372036854775807"#),
                            (#""y":652"#,#""y":-9223372036854775808"#),
                            (#""kind":"sky""#,#""kind":"sky","roofs":"gables""#)] {
            check((try? read(source.replacingOccurrences(of:key,with:value)))==nil,
                  "validate later brushes before projecting earlier pieces")
        }
        let glow=try read(source.replacingOccurrences(of:#""x":925"#,with:#""x":1920"#))
        for name in [sky,"云岭","江岸","城南灯火"] {
            check(paths(left,name) != paths(right,name) && paths(right,name)==paths(glow,name),
                  "far glow and explicit light place the same key on "+name)
        }
        let westPaving=paths(left,"石砖"),eastPaving=paths(right,"石砖")
        check(paths(left,"云岭").prefix(4)==paths(right,"云岭").prefix(4) &&
              westPaving.count==37 && eastPaving.count==37 && westPaving.prefix(4)==eastPaving.prefix(4) && westPaving.suffix(24)==eastPaving.suffix(24),
              "relighting keeps the mountain crest, paving outline and every perspective joint")
        check(westPaving[4] != eastPaving[4] && westPaving[5..<13].map { $0.dropFirst(6) }==eastPaving[5..<13].map { $0.dropFirst(6) } &&
              eastPaving==paths(glow,"石砖"),"distant sky light follows the sun across fixed puddle contours")
        check(paths(left,sky)[6]==paths(right,sky)[6],"sunlight changes the cloud rim without moving the cloud")
        check((try? read(source.replacingOccurrences(of:#""seed":131"#,with:#""seed":131,"lightX":2021"#)))==nil,
              "unbounded distant lighting is rejected")
        let city=try read(TurnaroundFixture.setReply("city"))
        let town=try city.layers()
        for name in ["港区","远城","街区"] {
            guard let art=town.first(where:{ $0.name==name })?.art,art.shapes.count==35 else { throw DirectorFigure.invalid }
            for i in stride(from:0,to:35,by:5) {
                let wall=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[art.shapes[i]]),tolerance:0.02)
                check((i+2...i+4).allSatisfy { LiveCloth.polygon(art.shapes[$0]).allSatisfy(wall) },
                      "each window stays on its own building mass")
            }
        }
        let baseLake=try read(lake)
        let specific=lake.replacingOccurrences(of:#""kind":"lake""#,with:#""kind":"lake","source":"墨岭""#)
        let bound=try read(specific)
        let moved=try read(specific.replacingOccurrences(of:#""size":170"#,with:#""size":99"#))
        let other=try read(specific.replacingOccurrences(of:#""size":198"#,with:#""size":140"#))
        check(paths(bound,"湖面")==paths(baseLake,"湖面") && paths(bound,"湖面")==paths(other,"湖面") &&
              paths(bound,"湖面") != paths(moved,"湖面"),"the reflection follows just the selected ridge")
        check((try? read(specific.replacingOccurrences(of:#""source":"墨岭""#,with:#""source":"寒钟塔""#)))==nil,
              "water needs a previously drawn mountain")
        let landscape=try bound.layers()
        guard let water=landscape.first(where:{ $0.name=="湖面" })?.art,
              let hills=landscape.first(where:{ $0.name=="墨岭" })?.art else { throw DirectorFigure.invalid }
        for i in 0..<4 {
            let upper=LiveCloth.polygon(hills.shapes[i]).dropFirst().dropLast()
            let lower=LiveCloth.polygon(water.shapes[i+1]).dropFirst().dropLast()
            check(upper.count==lower.count && upper.count>40 && hills.pointTopology[i].contains("C") &&
                  hills.pointTopology[i]==water.pointTopology[i+1] && zip(upper,lower).allSatisfy { a,b in
                abs(a.x-b.x)<1e-6 && b.y>673 && b.y-673 <= (673-a.y)*0.64
            },"mountain reflection stays at its horizontal bearing beneath the waterline")
        }

        let clock=Project().frameClock
        func clouds(_ input:DirectorScenery,_ spans:[Range<Int>]) throws -> Layer {
            var layers=try input.layers()
            try DirectorSetDrawing.animate(input,in:&layers,exposures:spans,clock:clock)
            guard let layer=layers.first(where:{ $0.name==sky }) else { throw DirectorFigure.invalid }
            return layer
        }
        let extra="BFA899 M 100 20 L 350 10 L 220 163 Z"
        let annotated=try read(source.replacingOccurrences(of:#""name":"晚霞云隙""#,
            with:#""name":"晚霞云隙","paths":["\#(extra)"],"opacity":85"#))
        let archive=try JSONEncoder().encode(annotated)
        let reopened=try JSONDecoder().decode(DirectorScenery.self,from:archive)
        let cloud=try clouds(reopened,[0..<12,12..<24,70..<95])
        let sub=try clouds(reopened,[70..<95])
        guard let art=cloud.art,let motion=cloud.pointAnimation,let first=motion.positions(at:0),
              let last=motion.positions(at:clock.seconds(94)) else { throw DirectorFigure.invalid }
        check(motion.keys.count==4 && motion.keys.map(\.hold)==[false,true,false,true],
              "contiguous cuts share a single wind interval")
        check(sub.pointAnimation?.keys.last?.positions==last && motion.keys[2].positions==sub.pointAnimation?.keys.first?.positions,
              "clouds use absolute time even when leaving and returning to a set")
        let controls=PointEditing.points(in:art)
        check(controls.indices.allSatisfy { i in
            (5..<21).contains(controls[i].ref.shape) ? (last[i].x<first[i].x && first[i].y==last[i].y) : first[i]==last[i]
        } && controls.last?.ref.shape==21,"follow the rain but preserve custom ink and sky gradients")
        let still=try read(source.replacingOccurrences(of:#""kind":"sky""#,with:#""kind":"sky","rise":0"#))
        let frozen=try clouds(still,[0..<96])
        check(frozen.pointAnimation==nil,"an explicit still sky overrides the rain")
        let breeze=try read(source.replacingOccurrences(of:#""kind":"sky""#,with:#""kind":"sky","rise":31"#))
        let reversed=try clouds(breeze,[0..<96])
        guard let track=reversed.pointAnimation,let a=track.positions(at:0),let b=track.positions(at:clock.seconds(40)),
              let near=controls.firstIndex(where:{ $0.ref.shape==17 }),let far=controls.firstIndex(where:{ $0.ref.shape==5 })
        else { throw DirectorFigure.invalid }
        check(b[near].x-a[near].x>b[far].x-a[far].x && b[far].x>a[far].x,"the nearer bank moves faster downwind")
        check(original.pieces.reduce(0){ $0+$1.paths.count }==316,"the busy platform scene keeps its existing contour budget")
    }

    /// Inspect the final curves, including the reflected far side. Hair,
    /// eyes and the mouth use separate inks, so a head bounding box alone
    /// would also accept an eye painted in empty space over the hair.
    static func facialStructureChecks() throws {
        let pivot=Vec2(0,-350)
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let json=Data(TurnaroundFixture.quarterReply(style).utf8)
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:json)
            guard var model=source.pieces.first?.portrait else { throw DirectorPortrait.invalid }
            model.style=style
            model.size=80
            model.features=[-10,9,10,2,4,1,0,3,10,2,9,-4]
            model.anatomy = .init(faceWidth:-10,eyeWidth:10,mouthWidth:10)
            model.threeQuarter = .init(degrees:42,bridge:6,chin:-7,cheek:2,midface:9)
            let guide=DirectorPortrait.Request.castGuide([model])
            check(guide.contains("cheek,chin,midface,bridge") && guide.contains(", 2, -7, 9, 6]"),
                  "cast planning retains bone structure independently of expressions")
            func plate(_ face:DirectorPart) throws -> Int {
                guard let i=face.art.shapes.firstIndex(where:{
                    $0.fillHex=="#"+model.skin && VectorArt(shapes:[$0]).bounds.height>45
                }) else { throw DirectorPortrait.invalid }
                return i
            }
            func width(_ head:DirectorPart,at height:Double) throws -> Double {
                let skin=try plate(head)
                let contour=head.art.shapes[skin].commands
                guard let ring=HTMExport.flatten(contour).first else { throw DirectorPortrait.invalid }
                let y=pivot.y+0.2*(height-400)
                var hits=[Double]()
                for (a,b) in zip(ring,ring.dropFirst()) where (a.y<=y) != (b.y<=y) {
                    hits.append(a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y))
                }
                guard hits.count==2 else { throw DirectorPortrait.invalid }
                return abs(hits[1]-hits[0])
            }
            for view in [DirectorPortrait.View.front,.right,.left] {
                model.view=view
                for degrees in [18,30,42] where degrees==42 || view != .front {
                    for k in [-10,10] {
                        model.threeQuarter = .init(degrees:degrees,bridge:10,chin:k,cheek:-10,midface:k)
                        let slim=try model.head(at:pivot,speaking:true)
                        let i=try plate(slim)
                        let art=slim.art
                        func contains(_ index:Int) -> (Vec2)->Bool {
                            DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[art.shapes[index]]),tolerance:0)
                        }
                        let skin=contains(i),line=contains(i-1)
                        func contour(_ index:Int) -> [Vec2] {
                            HTMExport.flatten(art.shapes[index].commands).flatMap { $0 }
                        }
                        guard let eyes=slim.eyeGroups,eyes.count==2 else { throw DirectorPortrait.invalid }
                        check(eyes.allSatisfy { contour($0.first+1).allSatisfy(skin) },
                              "the cheek turn leaves room for both wide eyes on a fine jaw")
                        check(contour(i).allSatisfy(line) && contour(i+1).allSatisfy(line),
                              "skin and the shaded plane stay inside the outline")
                        if style != .comic {
                            let path=art.shapes[i].commands
                            func flows(_ j:Int) -> Bool {
                                guard path.indices.contains(j+1),case .cubic(_,let a,let b)=path[j],
                                      case .cubic(let c,_,_)=path[j+1] else { return false }
                                return (b-a).normalized.dot((c-b).normalized)>0.99999
                            }
                            check((3...7).allSatisfy(flows),
                                  "the projected jaw meets both cheeks and the chin without a kink")
                        }
                        if degrees==18 || view == .front {
                            var lamp=TurnaroundFixture.look
                            lamp.style=style
                            var depth=[Double]()
                            for key in [DirectorBoard.OriginalLook.Key.overhead,.diffuse] {
                                lamp.key=key
                                guard let head=try model.relit(slim,look:lamp) else { throw DirectorPortrait.invalid }
                                func curve(_ index:Int) -> [Vec2] {
                                    HTMExport.flatten(head.art.shapes[index].commands).flatMap { $0 }
                                }
                                let neck=contains(i-5)
                                let cast=curve(i-3)
                                check(curve(i+1).allSatisfy(line) && cast.allSatisfy(neck) && curve(i-2).allSatisfy(neck),
                                      "the high-key graphic bevel and both neck fills stay on the actor")
                                depth.append(Rect.bounding(points:cast).maxY)
                            }
                            check(depth[0]>depth[1],"a high key casts the jaw farther down the neck than diffuse light")
                        }
                        let lip=try model.speech(at:pivot,mood:.happy,silent:false,levels:3...3)
                        check(lip[0].allSatisfy { HTMExport.flatten($0.commands).joined().allSatisfy(skin) },
                              "the widest laughing vowel clears the turned chin")
                        var square=model
                        square.features[0]=10
                        let wide=try square.head(at:pivot,speaking:true)
                        let a=try width(slim,at:292),b=try width(wide,at:292)
                        check(b>a+1 && eyes.allSatisfy { art.shapes[$0.first+1]==wide.art.shapes[$0.first+1] },
                              "jaw angle changes the lower silhouette independently of the eyes")
                        var flat=model
                        flat.threeQuarter?.bridge = -10
                        let low=try flat.head(at:pivot,speaking:true)
                        let short=Rect.bounding(points:HTMExport.flatten(low.art.shapes[i+2].commands).flatMap { $0 })
                        let tall=Rect.bounding(points:contour(i+2))
                        check(art.shapes[i]==low.art.shapes[i] && tall.height>short.height &&
                              (view == .front || tall.width>short.width),
                              "bridge depth projects the tip without reshaping the entire skull")
                    }
                }
            }
        }
    }

    static func portraitEyeChecks() throws {
        typealias Travel=DirectorDrawing.Speaking.PupilTravel
        let pivot=Vec2(0,-350)
        var project=Project()
        project.fps=24
        let clock=project.frameClock
        func box(_ art:VectorArt,_ index:Int) -> Rect {
            Rect.bounding(points:PointEditing.points(in:VectorArt(shapes:[art.shapes[index]])).map(\.position))
        }
        for style in DirectorBoard.OriginalLook.Style.allCases {
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            let json=Data(TurnaroundFixture.quarterReply(style).utf8)
            let drawing=try JSONDecoder().decode(DirectorDrawing.self,from:json)
            guard var model=drawing.pieces.first?.portrait,let request=DirectorPortrait.Request(board,actor:0) else {
                throw DirectorPortrait.invalid
            }
            check([request.instructions,DirectorPortrait.Request.figureDirections].allSatisfy {
                $0.contains("irisSize") && $0.contains("lashWeight")
            },"both text planning paths request independent iris and lash measurements")
            check([request.instructions,DirectorPortrait.Request.figureDirections].allSatisfy {
                $0.contains("-10 high nape to -6 low nape")
            },"both planning prompts describe the cropped hair range")
            try browChecks(model,board:board,clock:clock)
            let old=Array(model.features.prefix(7))+[2,-4,0]
            model.features=old+[10,-10]
            guard let data=try DirectorPortrait.Request.figureDocument(JSONEncoder().encode(model)) else {
                throw DirectorPortrait.invalid
            }
            var actor=try JSONDecoder().decode(DirectorDrawing.self,from:data)
            try request.apply(to:&actor.pieces)
            let parts=try actor.parts()
            try DirectorDrawing.requireOriginalArtQuality(parts)
            let saved=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(parts))
            guard let retained=saved.first(where:{ $0.joint=="头" })?.portrait,
                  let next=DirectorPortrait.Request(board,actor:0,angle:.front,previous:saved) else {
                throw DirectorPortrait.invalid
            }
            var view=DirectorDrawing(pieces:[.init(part:"头",x:0,y:-416,paths:[])])
            try next.apply(to:&view.pieces)
            check(retained.features==model.features && view.pieces.first?.portrait?.features==model.features &&
                  DirectorPortrait.Request.castGuide([retained]).contains("irisSize,lashWeight"),
                  "the approved eye design survives a saved actor and a new angle")
            for extra in [[0],[0,11],[-11,0],[0,0,0]] {
                model.features=old+extra
                check((try? model.check())==nil,"reject partial and out-of-range design controls")
            }
            model.style=style
            model.threeQuarter = .init(degrees:42,chin:-6,cheek:-6,midface:8)
            model.size=76
            model.anatomy = .init(faceWidth:-10,eyeWidth:-10)
            for view in [DirectorPortrait.View.right,.left,.front] {
                model.view=view
                func draw(_ controls:[Int]) throws -> DirectorPart {
                    var spec=model
                    spec.features=old+controls
                    return try spec.head(at:pivot,speaking:true)
                }
                let small=try draw([-10,-10]),large=try draw([10,-10]),bold=try draw([10,10])
                let legacy=try draw([]),neutral=try draw([0,0])
                check(legacy.art==neutral.art,"ten measurements default to a neutral iris and lash")
                guard let eyes=bold.eyeGroups,eyes.count==2,let pair=DirectorStage.PairedGaze(bold) else {
                    throw DirectorPortrait.invalid
                }
                for eye in eyes {
                    let i=eye.first,slot=i+2
                    let dark=box(bold.art,slot),light=box(small.art,slot)
                    let white=bold.art.shapes[i+1]
                    check(white==small.art.shapes[i+1] && dark.width>light.width*1.14 &&
                          dark.height>light.height*1.14 && bold.art.shapes[slot]==large.art.shapes[slot],
                          "both projected irises keep the specified size contrast independently of the lash")
                    check(box(bold.art,i).minY<box(large.art,i).minY &&
                          white.commands.filter { if case .cubic = $0 { return true }; return false }.count==4,
                          "a curved upper arch gains weight around the same opening")
                    let ink=VectorArt(shapes:Array(bold.art.shapes[i..<(i+5)]))
                    guard let opening=Travel.Aperture(art:ink,count:3),let sweep=pair.travel(eye) else {
                        throw DirectorPortrait.invalid
                    }
                    check(opening.edges.allSatisfy { e in
                        let horizontal=e.inward.x>0 ? sweep.left : sweep.right
                        return e.room-abs(e.inward.x)*horizontal-abs(e.inward.y)*sweep.dy>=0.5-1e-7
                    },"even the far eye retains half a stage unit of paper in diagonal gaze")
                }
                var shot=board.shots[0]
                shot.moves=["表情","静候"]
                shot.end=[55,25]
                shot.faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",toward:1,blink:true)
                board.shots=[shot]
                let cut=0..<48
                var layer=DirectorStage.vector("头",bold.art.shapes,1)
                try DirectorStage.bakeEyes(bold,body:Layer(name:"角色",kind:.group),head:&layer,
                                           actor:0,board:board,cuts:[cut],clock:clock)
                guard let phrase=FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:cut,cue:""),
                      let peak=layer.vectorArt(at:clock.seconds(phrase.peak)) else { throw DirectorPortrait.invalid }
                for eye in eyes {
                    let slot=eye.first+2
                    let iris=box(peak,slot).center.x-box(bold.art,slot).center.x
                    let glint=box(peak,slot+2).center.x-box(bold.art,slot+2).center.x
                    check(iris<glint && glint<0,"the corneal reflection moves less than the pupil under a fixed lamp")
                }
                guard let blink=phrase.blinkFrame,
                      let half=layer.vectorArt(at:clock.seconds(blink-1)),
                      let opening=layer.vectorArt(at:clock.seconds(blink+1)) else { throw DirectorPortrait.invalid }
                for eye in eyes {
                    let i=eye.first+2
                    let disk=box(half,i),rest=box(bold.art,i)
                    let light=box(half,i+2),lit=box(bold.art,i+2)
                    check(disk.width>rest.width*0.97 && disk.height>rest.height*0.25 &&
                          light.width<lit.width*0.4 && box(opening,i+2).width<light.width,
                          "the descending lid covers the glint before the iris, and opens more slowly")
                }
                func containsEyePaint(_ source:Layer,frames:Range<Int>,eyes:[DirectorPart.EyeGroup]) throws {
                    var count=0
                    for half in stride(from:0.5,through:Double(frames.count)-1.5,by:1.0) {
                        guard let art=source.vectorArt(at:half/24) else { throw DirectorPortrait.invalid }
                        for eye in eyes {
                            let i=eye.first
                            let white=VectorArt(shapes:[art.shapes[i+1]])
                            let visible=DirectorDrawing.Retouch.paintCoverage(white,tolerance:0)
                            let pupil=VectorArt(shapes:Array(art.shapes[(i+2)...(i+4)]))
                            let disk=VectorArt(shapes:[art.shapes[i+2]])
                            let inside=DirectorDrawing.Retouch.paintCoverage(disk,tolerance:0)
                            let glint=VectorArt(shapes:[art.shapes[i+4]])
                            let colour=HTMExport.flatten(art.shapes[i+3].commands).joined()
                            guard PointEditing.points(in:pupil).allSatisfy({ visible($0.position) }),
                                  colour.allSatisfy(inside),
                                  PointEditing.points(in:glint).allSatisfy({ inside($0.position) }) else {
                                throw DirectionFailure("虹膜或反光越界 \(style) \(view) \(half)")
                            }
                            count+=1
                        }
                    }
                    check(count==(frames.count-1)*2,"pigment and reflection stay on both irises between blink frames")
                }
                try containsEyePaint(layer,frames:cut,eyes:eyes)
                // Regression for the padded bounds of a narrow far eye.
                // The upper-left glint is at its limit on a rightward look.
                var narrow=model
                narrow.features=[-3,-10,-10,1,2,-6,-5,4,0,-10,-10,10]
                let draft=try narrow.head(at:pivot,speaking:true)
                // A different haircut exposes different ear contours beneath the eyes.
                // Check shape counts across cuts and exact indices within each cut.
                guard let side=try narrow.relit(draft,look:board.originalLook!),
                      let narrowEyes=side.eyeGroups,narrowEyes==draft.eyeGroups,narrowEyes.count==eyes.count,
                      zip(narrowEyes,eyes).allSatisfy({ a,b in a.eye==b.eye && a.pupil==b.pupil && a.brow==b.brow }) else {
                    throw DirectorPortrait.invalid
                }
                var alternate=board
                alternate.shots[0].end=[50,82]
                var second=DirectorStage.vector("窄眼",side.art.shapes,1)
                try DirectorStage.bakeEyes(side,body:Layer(name:"演员",kind:.group),head:&second,
                                           actor:0,board:alternate,cuts:[0..<32],clock:clock)
                try containsEyePaint(second,frames:0..<32,eyes:narrowEyes)
                // Cross a raised lower lid with the shutter at the
                // opposite end of the gaze range on both head turns.
                alternate.shots[0].faceBeat = .init(actor:0,mood:"开心",settle:"开心",toward:1,blink:true)
                var smiling=DirectorStage.vector("笑眼",bold.art.shapes,1)
                try DirectorStage.bakeEyes(bold,body:Layer(name:"演员",kind:.group),head:&smiling,
                                           actor:0,board:alternate,cuts:[cut],clock:clock)
                try containsEyePaint(smiling,frames:cut,eyes:eyes)
                check(layer.vectorArt(at:clock.seconds(47))==bold.art,
                      "the blink and the displaced reflection return to their exact rest ink")
            }
        }
    }

    private static func browChecks(_ source:DirectorPortrait,board input:DirectorBoard,clock:FrameClock) throws {
        var board=input,model=source
        guard let look=board.originalLook else { throw DirectorPortrait.invalid }
        model.style=look.style
        model.view = .right
        model.features=Array(model.features.prefix(7))+[0,0,0,6,-3]
        let draft=try model.head(at:Vec2(0,-350),speaking:true)
        guard let head=try model.relit(draft,look:look),let eyes=head.eyeGroups,eyes.count==2 else {
            throw DirectorPortrait.invalid
        }
        let cut=0..<48
        var shot=board.shots[0]
        shot.moves=["表情","静候"]
        shot.end=[56,26]
        shot.faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",toward:1,blink:true)
        board.shots=[shot]
        var layer=DirectorStage.vector("头",head.art.shapes,1)
        try DirectorStage.bakeEyes(head,body:Layer(name:"演员",kind:.group),head:&layer,
                                   actor:0,board:board,cuts:[cut],clock:clock)
        guard let phrase=FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:cut,cue:""),
              let peak=layer.vectorArt(at:clock.seconds(phrase.peak)) else { throw DirectorPortrait.invalid }
        // Check the actual ink against all later paint, independently of
        // the centreline and rest-state estimate used for the motion.
        func exposure(_ art:VectorArt,_ i:Int) -> (fraction:Double,y:Double) {
            let brow=VectorArt(shapes:[art.shapes[i]])
            let stroke=DirectorDrawing.Retouch.paintCoverage(brow,tolerance:0)
            let later=VectorArt(shapes:Array(art.shapes[(i+1)...]))
            let covered=DirectorDrawing.Retouch.paintCoverage(later,tolerance:0)
            let box=Rect.bounding(points:PointEditing.points(in:brow).map(\.position))
            var total=0,visible=0
            for y in 0..<14 {
                for x in 0..<24 {
                    let p=Vec2(box.minX+box.width*(Double(x)+0.5)/24,box.minY+box.height*(Double(y)+0.5)/14)
                    if stroke(p) {
                        total+=1
                        if !covered(p) { visible+=1 }
                    }
                }
            }
            return (Double(visible)/Double(max(1,total)),box.center.y)
        }
        for eye in eyes {
            let i=eye.first+eye.eye
            let rest=exposure(head.art,i),lift=exposure(peak,i)
            check(rest.fraction>0.4 && lift.fraction>=rest.fraction*0.5 && lift.y<rest.y,
                  "surprise lifts each brow without losing its visible stroke under the fringe")
        }
    }

    static func jawChecks() throws {
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.quarterReply(style).utf8))
            guard var model=source.pieces.first?.portrait,let fig=model.figure else { throw DirectorPortrait.invalid }
            model.style=style
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            board.shots=Array(repeating:board.shots[0],count:3)
            board.shots[0].faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",blink:true)
            let cuts=board.cuts(6)
            guard let look=board.originalLook,
                  let phrase=FilmAgentStory.FacePhrase(actor:0,shot:board.shots[0],cut:cuts[0],cue:"") else {
                throw DirectorPortrait.invalid
            }
            for view in [DirectorPortrait.View.right,.left,.front] {
                model.view=view
                let part=try model.head(at:Vec2(0,-365),speaking:true)
                guard let head=try model.relit(part,look:look),let jaw=model.jawRig(head,look:look) else {
                    throw DirectorPortrait.invalid
                }
                var layer=DirectorStage.vector("头",head.art.shapes,1)
                let ink=PointEditing.points(in:head.art)
                let unit=Double(model.size)/400
                let slots=jaw.sites.filter { $0.drop>=unit*15.9 }.map(\.slot)
                guard let chin=jaw.sites.max(by:{ $0.drop<$1.drop })?.slot else { throw DirectorPortrait.invalid }
                var edit=head.art
                edit.shapes[ink[chin].ref.shape].fillHex="#ABCDEF"
                check(model.jawRig(head.withArt(edit),look:look)==nil,"an artist's corrected contour is not a jaw template")
                var p=Project()
                p.fps=24
                let clock=p.frameClock
                try jaw.bake([0:.zero,1:Vec2(0.3,0),2:Vec2(1,0),3:Vec2(0,1),4:.zero],
                             head:&layer,clock:clock,tag:"test")
                guard let track=layer.pointAnimation,
                      let small=track.positions(at:clock.seconds(1)),let wide=track.positions(at:clock.seconds(2)),
                      let smile=track.positions(at:clock.seconds(3)) else { throw DirectorPortrait.invalid }
                let side:Double = view == .front ? 0 : view == .left ? -1 : 1
                let a=small[chin]-ink[chin].position,b=wide[chin]-ink[chin].position
                check(abs(b.y-16*unit)<1e-6 && (side==0 ? (a.x==0 && b.x==0) : (a.x*side>0 && b.x*side<0)),
                      "jaw glides then arcs under its own projection")
                check(Set(slots.map { ink[$0].ref.shape }).count>=3 &&
                      slots.allSatisfy { (wide[$0]-ink[$0].position).distance(to:b)<unit*0.02 },
                      "outline, skin and shadow drop together")
                let pairs=Dictionary(grouping:ink.indices,by:{ ink[$0].position }).values.filter {
                    Set($0.map { ink[$0].ref.shape }).count>1 && $0.contains { wide[$0] != ink[$0].position }
                }
                check(!pairs.isEmpty && pairs.allSatisfy { row in
                    row.allSatisfy { wide[$0]==wide[row[0]] && small[$0]==small[row[0]] }
                },"shared skin and shadow points never split")
                check(smile[chin]==ink[chin].position && ink.indices.contains { smile[$0].y<ink[$0].position.y-0.4*unit },
                      "smile lifts the cheek without moving the chin")
                let fixed=ink.indices.filter { ink[$0].position.y<=head.pivot.y-170*unit || ink[$0].position.y>=head.pivot.y+15*unit }
                check(fixed.allSatisfy { wide[$0]==ink[$0].position },"forehead and neck base stay anchored")
            }

            model.view = .right
            let parts=try DirectorDrawing.finishFaceVolume(fig.parts(model,speaking:true),look:look,angle:nil).parts
            guard let head=parts.first(where:{ $0.joint=="头" }),let jaw=model.jawRig(head,look:look),
                  let chin=jaw.sites.max(by:{ $0.drop<$1.drop }) else { throw DirectorPortrait.invalid }
            let cels=try model.speech(at:head.pivot)
            var p=Project(name:"下颌表演")
            p.duration=6
            p.fps=24
            let clock=p.frameClock
            let rig=try DirectorStage.install(.drawing(parts),name:"检票员",index:0,original:Project(),into:&p)
            guard let h=rig.joints["头"] else { throw DirectorPortrait.invalid }
            var light=p
            try DirectorStage.installCharacterLight(look,rig:rig,actor:0,parts:parts,angles:[:],cuts:cuts,
                                                     allowOverlays:true,in:&light)
            guard let mask=light.layers.firstIndex(where:{ $0.parentID==light.layers[h].id && $0.name.hasSuffix(" · 轮廓光遮片") }) else {
                throw DirectorPortrait.invalid
            }
            let blink=[0:Vec2.zero,12:Vec2(1,0),23:Vec2.zero]
            var corrected=light
            corrected.layers[mask].art?.shapes[0].commands=[.move(.zero),.close]
            let skipped=try jaw.install(blink,head:h,tag:"test",in:&corrected)
            check(!skipped && corrected.layers[h].pointAnimation==nil,"a corrected stencil protects both layers")
            let lit=try jaw.install(blink,head:h,tag:"test",in:&light)
            check(lit && light.layers[h].pointAnimation==light.layers[mask].pointAnimation,
                  "the edge light follows the mouth without a second clock")
            var dense=p
            var track=VectorPointAnimation(art:head.art)
            let restPose=PointEditing.points(in:head.art).map(\.position)
            for f in 0..<48 {
                track.keys.append(.init(time:clock.seconds(f),positions:restPose,easing:.linear))
            }
            dense.layers[h].pointAnimation=track
            try DirectorStage.installCharacterLight(look,rig:rig,actor:0,parts:parts,angles:[:],cuts:cuts,
                                                    allowOverlays:true,in:&dense)
            guard let compact=dense.layers.firstIndex(where:{ $0.parentID==dense.layers[h].id &&
                $0.tags.contains(DirectorStage.compactEdgeTag) }) else { throw DirectorPortrait.invalid }
            var altered=dense
            altered.layers[compact].pointAnimation?.keys[0].positions[0].x+=1
            let replaced=try jaw.install(blink,head:h,tag:"test",in:&altered)
            check(!replaced && altered.layers[h].pointAnimation==track,"an edited compact stencil is protected")
            let voiced=try jaw.install(blink,head:h,tag:"test",in:&dense)
            guard let litChin=dense.layers[compact].pointAnimation,let acting=dense.layers[h].pointAnimation else {
                throw DirectorPortrait.invalid
            }
            check(voiced && litChin.keys.count<acting.keys.count && acting.keys.allSatisfy {
                litChin.positions(at:$0.time)?[chin.slot]==$0.positions[chin.slot]
            },"late speech updates the compact silhouette in every style")
            var long=p.layers[h]
            var minute=[Int:Vec2]()
            for f in 0..<1440 {
                let u=Double(f%48)/47
                minute[f]=Vec2(4*u*(1-u),0)
            }
            try jaw.bake(minute,head:&long,clock:clock,tag:"test")
            guard let sparse=long.pointAnimation else { throw DirectorPortrait.invalid }
            check(sparse.keys.count<720 && sparse.keys.count*sparse.keys[0].positions.count<=360_000 &&
                  sparse.positions(at:clock.seconds(1439))==sparse.positions(at:0),
                  "a minute of phrases fits the head budget and returns to rest")
            let root=p.layers[rig.base]
            try DirectorStage.bakeHair(head,body:root,head:&p.layers[h],cuts:cuts,clock:clock)
            try DirectorStage.bakeEyes(head,body:root,head:&p.layers[h],actor:0,board:board,cuts:cuts,clock:clock)
            guard let before=p.layers[h].pointAnimation else { throw DirectorPortrait.invalid }
            let target=try FilmAgentStory.prepareSpeaker("检票员",drawnMouths:cels,in:&p)
            _=try FilmAgentStory.performDrawing(target,for:0,name:"检票员",guide:nil,cuts:cuts,
                slots:[.init(frames:cuts[0],actor:"检票员",text:"我在这里。")],roles:[0:0],
                shots:board.shots,refined:true,measuredHead:head,look:look,in:&p)
            let base=PointEditing.points(in:head.art).map(\.position)
            let peak=clock.seconds(phrase.peak)
            check(p.layers[h].pointAnimation?.positions(at:peak)?[chin.slot]==base[chin.slot],
                  "a spoken surprise leaves opening to the voice track")
            let levels=try FilmAgentStory.exposures([0,1,2,3,3,3,0,0,4,4,4,1,0],target:target,generated:true,in:&p)
            guard let mouth=p.layer(target),mouth.childIDs.count==5,let open=p.layer(mouth.childIDs[2]),
                  let round=p.layer(mouth.childIDs[4]),let vowel=round.art,
                  let keyed=round.pointAnimation,let normal=open.pointAnimation else { throw DirectorPortrait.invalid }
            check(keyed.keys.map(\.time)==normal.keys.map(\.time) && keyed.keys.map(\.hold)==normal.keys.map(\.hold) &&
                  vowel.bounds.width<open.bounds.width,"rounded ring follows the same acting keys")
            for key in keyed.keys {
                guard let pose=vowel.replacingPositions(key.positions),let contour=pose.shapes.first,
                      case .move(let left)=contour.commands[0],case .cubic(let a,_,_)=contour.commands[1],
                      case .cubic(_,let b,_)=contour.commands[4] else { throw DirectorPortrait.invalid }
                check(left.x==a.x && a.x==b.x && a.y<left.y && b.y>left.y,
                      "pursed lips turn through a smooth vertical tangent instead of a pointed corner")
                let outer=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[contour]),tolerance:0.002)
                let inside=pose.shapes.dropFirst().flatMap { HTMExport.flatten($0.commands).flatMap { $0 } }
                check(!inside.isEmpty && inside.allSatisfy(outer),"teeth, tongue and cavity stay inside the rounded lip")
            }
            let takes:[FilmAgentStory.Phonation]=[
                .init(target:target,frame:8,levels:levels,active:1..<12),
                .init(target:target,frame:45,levels:Array(repeating:3,count:6)),
                .init(target:target,frame:78,levels:[3])]
            for t in takes {
                try FilmAgentStory.applySpeech(t.levels,target:target,startFrame:t.frame,active:t.active,to:&p)
            }
            func animate(_ p:inout Project) throws -> Int {
                try FilmAgentStory.voiceJaw(takes,actors:[0:target],sources:[.drawing(parts)],board:board,in:&p)
            }
            let count=try animate(&p),again=try animate(&p)
            check(count==1 && again==0,"multiple lines merge exactly once on their own speaker")
            let saved=try ProjectFile.decode(JSONEncoder().encode(p))
            guard let layer=saved.layer(p.layers[h].id),let after=layer.pointAnimation else { throw DirectorPortrait.invalid }
            func amount(_ f:Int) -> Double {
                guard let v=after.positions(at:clock.seconds(f)) else { return -1 }
                return (v[chin.slot].y-base[chin.slot].y)/chin.drop
            }
            check(amount(12)>0.98 && (0.45...0.51).contains(amount(17)) && (0.5...0.6).contains(amount(78)),
                  "open, rounded and one-frame vowels have distinct amplitudes")
            check((0.26...0.30).contains(amount(14)) && amount(15)<0.10,
                  "the lips can meet before the jaw comes to rest")
            check([0,8,20,47,48,51,77,79,143].allSatisfy { abs(amount($0))<1e-8 } && amount(46)>0.9 && amount(49)>0.9,
                  "cut, take and active range boundaries isolate the speech")
            let moving=Set(jaw.sites.map(\.slot))
            check(before.keys.allSatisfy { old in
                guard let key=after.key(at:old.time),key.id==old.id,key.hold==old.hold else { return false }
                return base.indices.allSatisfy { moving.contains($0) || key.positions[$0]==old.positions[$0] }
            },"existing eye and hair exposures survive both merges")
            check(after.keys.count*base.count<=360_000 && layer.art==head.art,"bounded editable jaw motion retains rest ink")
        }
    }

    static func lipActingChecks() throws {
        typealias Mood=FilmAgentStory.DrawnMood
        let pivot=Vec2(0,-362)
        var timing=Project()
        timing.fps=24
        let clock=timing.frameClock,cut=0..<48
        for style in DirectorBoard.OriginalLook.Style.allCases {
            let source=try JSONDecoder().decode(DirectorDrawing.self,from:Data(TurnaroundFixture.quarterReply(style).utf8))
            guard var model=source.pieces.first?.portrait,let fig=model.figure else { throw DirectorPortrait.invalid }
            model.style=style
            var board=TurnaroundFixture.board
            board.originalLook?.style=style
            board.shots=[board.shots[0]]
            board.shots[0].faceBeat = .init(actor:0,mood:"惊讶",settle:"开心",blink:true)
            guard let phrase=FilmAgentStory.FacePhrase(actor:0,shot:board.shots[0],cut:cut,cue:"") else {
                throw DirectorPortrait.invalid
            }
            for view in [DirectorPortrait.View.front,.right,.left] {
                var slim=model
                slim.view=view
                slim.anatomy = .init(mouthWidth:10)
                slim.features[0] = -10
                slim.features[6] = -10
                slim.threeQuarter = .init(degrees:42,chin:-10,cheek:-10,midface:10)
                let face=try slim.head(at:pivot,speaking:false)
                guard let skin=face.art.shapes.first(where:{
                    $0.fillHex.uppercased()=="#"+slim.skin && VectorArt(shapes:[$0]).bounds.height>40
                }) else { throw DirectorPortrait.invalid }
                let painted=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[skin]),tolerance:0.01)
                let rest=try slim.speech(at:pivot)
                for mood in [Mood.neutral,.happy,.angry,.surprised,.worried] {
                    let chart=try slim.speech(at:pivot,mood:mood,silent:false)
                    let heights=chart.map { VectorArt(shapes:$0).bounds.height }
                    check(zip(heights,heights.dropFirst()).allSatisfy { $0<$1 } &&
                          zip(chart,rest).allSatisfy { VectorArt(shapes:$0).pointTopology==VectorArt(shapes:$1).pointTopology },
                          "speech levels stay ordered and interpolable across moods")
                    check(PointEditing.points(in:VectorArt(shapes:chart.flatMap { $0 })).allSatisfy { painted($0.position) },
                          "even a wide vowel stays inside the cheek, ignoring hair and neck paint")
                    for cel in chart.dropFirst() {
                        // All four cubics share a horizontal parameter. Compare
                        // their handles to prove nesting along every segment.
                        let bands=cel.map { shape -> [Vec2] in
                            var points=[Vec2]()
                            for command in shape.commands {
                                switch command {
                                case .move(let p): points.append(p)
                                case .cubic(let a,let b,let p): points += [a,b,p]
                                default: break
                                }
                            }
                            return points
                        }
                        guard bands.count==4,bands.allSatisfy({ $0.count==13 }) else { throw DirectorPortrait.invalid }
                        check((0...6).allSatisfy { i in
                            let rows=[bands[0][i],bands[1][i],bands[2][i],bands[2][12-i],
                                      bands[3][i],bands[3][12-i],bands[1][12-i],bands[0][12-i]]
                            return zip(rows,rows.dropFirst()).allSatisfy { abs($0.x-$1.x)<1e-5 && $0.y<=$1.y+1e-6 }
                        },"teeth and tongue remain inside the cavity and clear of one another")
                    }
                }

                var acting=board
                if view == .front { acting.shots[0].actorView = .init(actor:0,angle:.front) }
                var head=DirectorStage.vector("头",face.art.shapes,1)
                try DirectorStage.bakeEyes(face,body:Layer(name:"角色",kind:.group),head:&head,actor:0,
                                           board:acting,cuts:[cut],clock:clock)
                guard let bank=slim.restingLips(face,moods:[.surprised]),let points=bank.poses[.surprised],
                      let peak=head.vectorArt(at:clock.seconds(phrase.peak)),let groups=face.eyeGroups else {
                    throw DirectorPortrait.invalid
                }
                let actual=PointEditing.points(in:VectorArt(shapes:Array(peak.shapes[bank.range]))).map(\.position)
                check(actual.count==points.count && zip(actual,points).allSatisfy { $0.distance(to:$1)<1e-6 } &&
                      head.vectorArt(at:clock.seconds(47))==face.art,"a silent mouth joins the brow track and resets")
                check(head.tags.contains("film-portrait-expression"),"embedded mouth shares the chin and cheek performance")
                var edited=face.art
                edited.shapes[bank.range.lowerBound].fillHex="#FFE199"
                check(slim.restingLips(face.withArt(edited),moods:[.happy])==nil,"hand corrections disable lip reconstruction")
                for frame in stride(from:0.5,through:46.5,by:1.0) {
                    guard let art=head.vectorArt(at:frame/24) else { throw DirectorPortrait.invalid }
                    for group in groups {
                        let start=group.first+1
                        let cover=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[art.shapes[start]]),tolerance:0)
                        let iris=VectorArt(shapes:Array(art.shapes[(start+1)...(start+3)]))
                        guard PointEditing.points(in:iris).allSatisfy({ cover($0.position) }) else { throw DirectorPortrait.invalid }
                    }
                }
                check(true,"angled eyelids retain the iris and glint on every half frame")
            }

            model.view = .right
            let parts=try fig.parts(model,speaking:true)
            guard let face=parts.first(where:{ $0.joint=="头" }) else { throw DirectorPortrait.invalid }
            let rest=try model.speech(at:face.pivot)
            let spoken=try model.speech(at:face.pivot,mood:.surprised,silent:false)
            var p=Project(name:"原画口型")
            p.duration=2
            p.fps=24
            _=try DirectorStage.install(.drawing(parts),name:"检票员",index:0,original:Project(),into:&p)
            let target=try FilmAgentStory.prepareSpeaker("检票员",drawnMouths:rest,in:&p)
            _=try FilmAgentStory.performDrawing(target,for:0,name:"检票员",guide:nil,cuts:[cut],
                slots:[.init(frames:cut,actor:"检票员",text:"别走。")],roles:[0:0],shots:board.shots,refined:true,
                measuredHead:face,in:&p)
            let levels=try FilmAgentStory.exposures([0,1,3,4,2,0],target:target,generated:true,in:&p)
            try FilmAgentStory.applySpeech(levels,target:target,startFrame:phrase.peak,to:&p)
            let film=try ProjectFile.decode(JSONEncoder().encode(p))
            guard let owner=film.layer(target),owner.childIDs.count==5 else { throw DirectorPortrait.invalid }
            let peak=film.frameClock.seconds(phrase.peak)
            for (i,cel) in spoken.enumerated() {
                check(film.layer(owner.childIDs[i])?.vectorArt(at:peak)?.shapes==cel,
                      "redrawn dialogue retains lip contact on a closed consonant and all three vowels")
            }
            for (i,level) in levels.enumerated() {
                let pose=Pose(project:film,time:film.frameClock.seconds(phrase.peak+i))
                check(pose.activeSwitchChild(owner)?.id==owner.childIDs[level],"acting does not change vowel timing")
            }
        }
    }
}
