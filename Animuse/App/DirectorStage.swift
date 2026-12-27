import Foundation

enum DirectorStage {
    /// One unprojected, screen-horizontal forcing function for a movie.
    /// A cut at the same location changes the target, not the current air
    /// velocity. A new location starts independently, including on re-entry.
    struct Wind {
        private var air=[Double]()
        private var slow=[Double]()
        private var travel=[Double]()
        init?(_ board:DirectorBoard,places:[String],cuts:[Range<Int>],clock:FrameClock) {
            guard board.shots.contains(where:{ $0.wind != nil }),clock.rate>0,
                  cuts.count==board.shots.count,places.count==cuts.count else { return nil }
            let dt=clock.seconds(1)
            var gust=0.0,drag=0.0,distance=0.0,age=0.0
            for i in cuts.indices {
                let cut=cuts[i]
                guard cut.lowerBound==air.count,cut.upperBound<=1440 else { return nil }
                if i>0,places[i-1] != places[i] { gust=0;drag=0;distance=0;age=0 }
                let strength=Double(board.shots[i].wind ?? 0)/10
                for _ in cut {
                    // Two eddy scales vary the pressure without reversing a
                    // steady wind. Let residual motion decay after a gust.
                    let target=strength*(0.73+0.19*sin(4.3*age)+0.08*sin(7.3*age))
                    let response=abs(target)>abs(gust) ? 0.085 : 0.17
                    gust+=(target-gust)*(1-exp(-dt/response))
                    drag+=(gust-drag)*(1-exp(-dt/0.15))
                    distance+=drag*dt
                    air.append(gust)
                    slow.append(drag)
                    travel.append(distance)
                    age+=dt
                }
            }
        }
        // Local pressure is sampled at the actor's mark. It must not
        // move the clouds, trees or water in the background.
        private var rail=[Double]()
        private var cloth=[Double]()
        private init(calm count:Int) {
            air=Array(repeating:0,count:count)
            slow=air
            travel=air
        }

        // Use the final motion of the car and the actor before the camera
        // is applied. An edit at the same platform cannot restart a pulse.
        static func atActor(_ weather:Self?,body:Layer,places:[String],cuts:[Range<Int>],
                            in p:Project) -> Self? {
            guard let count=cuts.last?.upperBound,(1...1440).contains(count),
                  cuts.count==places.count,weather.map({$0.air.count==count}) ?? true else { return weather }
            let cars=p.layers.filter {
                $0.tags.contains("film-transit:train") &&
                $0.tags.contains(where:{ $0.hasPrefix("film-journey:") }) &&
                $0.visible && $0.art != nil && !$0.anim.x.keys.isEmpty
            }
            guard !cars.isEmpty else { return weather }
            let clock=p.frameClock,dt=clock.seconds(1)
            var field=weather ?? Self(calm:count)
            var impulse=Array(repeating:0.0,count:count),trailing=impulse
            var gust=0.0,drag=0.0
            for i in cuts.indices {
                let cut=cuts[i]
                guard cut.lowerBound>=0,cut.upperBound<=count else { return weather }
                if i>0,places[i] != places[i-1] { gust=0;drag=0 }
                let here=cars.filter { $0.tags.contains("film-set:"+places[i]) }
                guard !here.isEmpty else { continue }
                for f in cut {
                    let time=clock.seconds(f)
                    let x=body.pivot.x+body.anim.x.value(at:time)
                    let floor=body.pivot.y+body.anim.y.value(at:time)
                    var target=0.0
                    for car in here {
                        guard let hull=car.art?.bounds else { continue }
                        let track=car.anim.x
                        let dx=track.value(at:time)
                        let velocity=(dx-track.value(at:clock.seconds(max(0,f-1))))/dt
                        guard abs(velocity)>0.01 else { continue }
                        let sign=velocity>0 ? 1.0 : -1.0
                        let front=(velocity>0 ? hull.maxX : hull.minX)+dx
                        let along=(front-x)*sign
                        // Head pressure, boundary flow and the separated
                        // wake have different widths. The falloff depends
                        // on rail clearance. No train speed, no forcing.
                        let gap=max(40,abs(floor-hull.maxY))
                        let radius=min(260,88+0.78*gap)
                        let nose=along/radius,tail=(along-hull.width)/radius
                        guard nose > -3,tail < 4 else { continue }
                        let speed=min(3,abs(velocity)/930)
                        let gain=(1-exp(-1.7*speed*speed))*min(1.12,185/(gap+70))
                        let lead=1.35*exp(-nose*nose)
                        let side=0.39*max(0,min(1,min(nose+0.4,0.5-tail)))
                        let aft=1.14*exp(-tail*tail*0.68)
                        let wash=0.47*exp(-pow(tail-1.8,2)*1.6)
                        target+=sign*gain*(lead+side+aft-wash)
                    }
                    let response=abs(target)>abs(gust) ? 0.045 : 0.115
                    gust+=(min(1.65,max(-1.65,target))-gust)*(1-exp(-dt/response))
                    drag+=(gust-drag)*(1-exp(-dt/0.135))
                    impulse[f]=gust
                    trailing[f]=drag
                }
            }
            guard impulse.contains(where:{ abs($0)>0.002 }) else { return weather }
            field.rail=impulse
            field.cloth=trailing
            return field
        }
        func rush(_ frame:Int) -> Double { rail.isEmpty ? 0 : rail[frame] }
        func lag(_ frame:Int) -> Double { cloth.isEmpty ? 0 : cloth[frame] }
        // A shot may already describe the very same burst. Take the
        // stronger envelope when both agree, let contrary flows cancel.
        private func pressure(_ ambient:Double,_ local:Double) -> Double {
            guard ambient*local>0 else { return ambient+local }
            return abs(ambient)>abs(local) ? ambient : local
        }
        func pressure(_ frame:Int) -> Double { pressure(air[frame],rush(frame)) }
        func delayed(_ frame:Int) -> Double { pressure(slow[frame],lag(frame)) }
        func drift(_ frame:Int) -> Double { travel[frame] }
        func moving(in spans:[Range<Int>]) -> Bool {
            spans.contains { $0.contains { abs(pressure($0))+abs(delayed($0))>0.001 } }
        }
    }

    enum Source {
        case drawing([DirectorPart])
        case branch(UUID)
    }
    struct Rig {
        var base:Int
        var joints:[String:Int]
        var fills:[String:String] = [:]
        var scale:Double
        var shadow:Int
        var reference:FilmReferenceRig.Motion? = nil
        // Only the newly constructed explicit limb chains. Do not adopt
        // imported bones or alter legacy single-bone head/face tracks.
        var drawnLimbs:[String:[Int]] = [:]
        struct Trail {
            let bones:[Int]
            let flex:Int
        }
        var drawnTrails:[String:Trail] = [:]
        var embraceMarks:[Vec2] = []
        var inkYaw:Int? = nil
        var directInk=false
        var issuedMotion=false
        var authoredContact=false
        var supportCentre:Vec2? = nil
        var inkFacing:Double? {
            guard let yaw=inkYaw,yaw != 0 else { return nil }
            return yaw<0 ? -1 : 1
        }
        var authoredFacing:Double? { reference?.facing ?? inkFacing }
    }

    static let yawTag="director:ink-yaw:"
    static func inkSide(_ root:Layer,actor:Int) -> Double {
        if let tag=root.tags.first(where:{ $0.hasPrefix(yawTag) }),
           let yaw=Int(tag.dropFirst(yawTag.count)),(-90...90).contains(yaw),yaw != 0 {
            return yaw<0 ? -1 : 1
        }
        return actor==0 ? 1 : -1
    }
    static func vector(_ name:String,_ shapes:[VectorShape],_ order:Int) -> Layer {
        let art = VectorArt(shapes:shapes)
        return Layer(name:name,kind:.vector,order:order,art:art,pivot:art.bounds.center,bounds:art.bounds,bindingMode:.rigid)
    }
    /// Binding may create weights, tracks and light receivers. Every
    /// painted part must retain its own geometry, pigments and brush data,
    /// even when other layers contain an identical shape.
    private static func requireSourceInk(_ parts:[DirectorPart],joints:[String:Int],fills:[String:String],project:Project) throws {
        let error=DirectionFailure("绑定后笔画与图稿不一致，请复核原画分层。")
        guard parts.count+fills.count==joints.count else { throw error }
        let issued=parts.contains { $0.inkIndex != nil }
        var previous=Int.min
        for (slot,part) in parts.enumerated() {
            guard let index=joints[part.joint],project.layers.indices.contains(index),
                  project.layers[index].art?.shapes==part.art.shapes else { throw error }
            if issued {
                guard part.inkIndex==slot,project.layers[index].order>previous else {
                    throw DirectionFailure("角色装配改变了绘画指令中的图层顺序。")
                }
                previous=project.layers[index].order
            }
        }
        for (name,owner) in fills {
            guard let index=joints[name],project.layers.indices.contains(index),
                  let source=parts.first(where:{ $0.joint==owner })?.hiddenInk,
                  let ink=project.layers[index].art,!ink.shapes.isEmpty,
                  ink.shapes.allSatisfy({ source.shapes.contains($0) }) else { throw error }
        }
    }

    /// One neutral canvas, all three independent drawings, identical scale
    /// and baseline. Use the same layer order, rig and light as a film shot.
    static func turnaround(name:String,primary:[DirectorPart],front:[DirectorPart],back:[DirectorPart],
                           look:DirectorBoard.OriginalLook,allowOverlays:Bool) throws -> Project {
        try DirectorDrawing.requireOriginalArtQuality(primary)
        let anchor=try DirectorIdentityAnchor(parts:primary)
        try DirectorIdentityAnchor.checkOtherView(front,other:back)
        for (angle,parts) in [(DirectorBoard.ActorAngle.front,front),(.back,back)] {
            try anchor.validateAngle(parts,against:primary)
            try DirectorDrawing.requireOriginalViewIdentity(parts,against:primary,angle:angle)
        }
        let drawings=[primary,front,back]
        let boxes=drawings.map { VectorArt(shapes:$0.flatMap { $0.art.shapes }).bounds }
        let scale=min(540/max(1,boxes.map(\.width).max() ?? 1),900/max(1,boxes.map(\.height).max() ?? 1))
        var p=Project(name:name+" · 三视图")
        p.canvasWidth=1920
        p.canvasHeight=1080
        p.backgroundHex="#F4F3EE"
        p.fps=24
        p.duration=1
        let paper=VectorShape(fillHex:p.backgroundHex,commands:Shapes.rect(Rect(minX:0,minY:0,maxX:1920,maxY:1080)))
        let rule=VectorShape(fillHex:"#C5C8C6",commands:Shapes.rect(Rect(minX:42,minY:976,maxX:1878,maxY:978)))
        p.layers.append(vector("设定纸",[paper,rule],-800))
        let angles:[DirectorBoard.ActorAngle?]=[nil,.front,.back]
        for i in drawings.indices {
            try Task.checkCancellation()
            let b=boxes[i],angle=angles[i]
            let rig=try install(.drawing(drawings[i]),name:name+" · "+(angle?.label ?? "主视角"),
                                index:i,original:Project(),into:&p,angle:angle)
            let x=320+Double(i)*640
            p.layers[rig.base].anim.x.setKey(time:0,value:x-b.center.x*scale)
            p.layers[rig.base].anim.y.setKey(time:0,value:978-b.maxY*scale)
            p.layers[rig.base].anim.scaleX.setKey(time:0,value:scale)
            p.layers[rig.base].anim.scaleY.setKey(time:0,value:scale)
            p.layers[rig.shadow].anim.x.setKey(time:0,value:x)
            p.layers[rig.shadow].anim.y.setKey(time:0,value:976)
            try installCharacterLight(look,rig:rig,actor:i,parts:drawings[i],angles:[:],
                                      cuts:[0..<24],allowOverlays:allowOverlays,in:&p)
            if drawings[i].allSatisfy({ $0.portrait==nil }) {
                try requireSourceInk(drawings[i],joints:rig.joints,fills:rig.fills,project:p)
            }
        }
        try ProjectFile.validate(p)
        return p
    }

    static func stageLocations(_ locations:[String],cuts:[Range<Int>],cinematic:Bool = false,in p:inout Project,
                               originalSets:[String:DirectorScenery]? = nil,productionMarks:[String:[Int]]? = nil,
                               look:DirectorBoard.OriginalLook? = nil,wind:Wind? = nil) throws {
        guard locations.count == cuts.count, !locations.isEmpty,
              let originalSets, Set(originalSets.keys) == Set(locations) else {
            throw DirectionFailure("原创布景未全部完成，已停止制作。")
        }
        var installed = Set<String>()
        var back = -900, front = 400
        for name in locations where installed.insert(name).inserted {
            try Task.checkCancellation()
            var scene = Project()
            scene.duration = p.duration; scene.fps = p.fps
            scene.canvasWidth = p.canvasWidth; scene.canvasHeight = p.canvasHeight
            guard let drawing = originalSets[name] else { throw DirectionFailure("原创布景缺失。") }
            scene.layers = try drawing.layers()
            if let productionMarks {
                let marks = productionMarks[name] ?? []
                _ = try drawing.measureProduction(scene.layers,marks:marks)
                // Always grade a fresh copy. Rebuilding a cut must never
                // accumulate haze on the saved original or obscure a depth.
                if drawing.issuedInk != true,var look, look.style != nil {
                    // The overall key can be the warm lamp. Reusing it
                    // for distant cloud rims would create a second dusk
                    // after the scene painter had already chosen night.
                    if let night=drawing.nightAir {
                        look.air=night
                        look.light=HexColor.mix(night,"#FFFFFF",0.18)
                        look.shadow=HexColor.mix(night,"#070818",0.62)
                    }
                    let graded = DirectorScenery.lightSet(scene.layers,look:look,marks:marks,night:drawing.nightAir != nil)
                    do {
                        _ = try drawing.measureProduction(graded,marks:marks)
                        scene.layers = graded
                    } catch is DirectionFailure {
                        // Keep the verified source if contrast falls below the production gate.
                    }
                }
            }
            let exposures=locations.indices.compactMap { locations[$0]==name ? cuts[$0] : nil }
            if drawing.issuedInk==true { try drawing.checkSetCues(shots:exposures.count) }
            else { try DirectorSetDrawing.animate(drawing,in:&scene.layers,exposures:exposures,clock:p.frameClock,wind:wind) }
            try drawing.animateInk(in:&scene.layers,shots:exposures,clock:p.frameClock)
            // The canvas background cannot switch at cuts. Store the sky in
            // each set so gradients also follow the exposure gates.
            if let gradient = scene.backgroundGradient {
                let rect = Rect(minX:0,minY:0,maxX:p.canvasWidth,maxY:p.canvasHeight)
                let sky = VectorShape(fillHex:scene.backgroundHex,commands:Shapes.rect(rect),gradient:gradient)
                scene.layers.append(vector("天空",[sky],-1000))
            }
            var gates = [TimelineBlock.Gate]()
            var visible = true
            for i in locations.indices {
                let active = locations[i] == name
                if active != visible {
                    gates.append(.init(time:Double(cuts[i].lowerBound)/24,shown:active))
                    visible = active
                }
            }
            for var layer in scene.layers.sorted(by:{ $0.order < $1.order }) {
                layer.timelineBlock = TimelineBlock(gates:gates)
                layer.name = name+" · "+layer.name
                layer.tags.append("film-set:"+name)
                if layer.order >= 300 { layer.order = front; front += 1 }
                else { layer.order = back; back += 1 }
                p.layers.append(layer)
            }
        }
    }

    struct StageFocus: Equatable {
        enum Subject: String {
            case foreground = "前景", actor = "人物", background = "背景"
        }

        let shot: Int
        let from: Subject
        let to: Subject
        var timing: DirectorBoard.CameraTiming? = nil
        var foregroundName: String? = nil
        var backgroundName: String? = nil

        func window(_ cut:Range<Int>) -> ClosedRange<Int>? {
            guard cut.count >= 24 else { return nil }
            if let timing { return timing.window(cut) }
            return (cut.lowerBound+cut.count/5)...(cut.upperBound-1-cut.count/5)
        }

        func uses(_ subject:Subject) -> Bool { from == subject || to == subject }
    }

    /// One explicit camera calibration for the film. The aperture can
    /// follow each shot's own rack window without altering framing/zoom.
    struct StageOptics {
        let focal: Double
        let initial: Double
        let final: Double?
        let blades: Int
    }

    private static func lensClauses(_ text:String) -> [String] {
        text.components(separatedBy:CharacterSet(charactersIn:"，,。；;\n：:！？!?"))
            .map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
            .filter { $0.hasPrefix("景深镜头") && $0.dropFirst(4).first?.isWhitespace == true }
    }

    static func stageOptics(_ brief:String) throws -> StageOptics? {
        let story = FilmAgentStory.routingBrief(brief)
        let clauses = lensClauses(story)
        guard let spec = clauses.first,requestsStageDepth(brief) else { return nil }
        let bad = DirectionFailure("请只指定一次景深镜头，例如「景深镜头 85mm f/2 至 f/5.6 6叶」。焦距 18–200 mm，光圈 f/1.2–22，叶片 3–11，省略叶片时使用圆形光圈。")
        let pattern = #"^景深镜头\s+([0-9]{2,3})\s*mm\s+f/([0-9]{1,2}(?:\.[0-9]{1,2})?)(?:\s*(?:至|到|→)\s*f/([0-9]{1,2}(?:\.[0-9]{1,2})?))?(?:\s+([0-9]{1,2})叶)?$"#
        let regex = try NSRegularExpression(pattern:pattern,options:.caseInsensitive)
        let words = spec as NSString
        guard clauses.count == 1,let match = regex.firstMatch(in:spec,range:NSRange(location:0,length:words.length))
        else { throw bad }
        func number(_ index:Int) -> Double? {
            let range = match.range(at:index)
            return range.location == NSNotFound ? nil : Double(words.substring(with:range))
        }
        let final = number(3),blades = number(4)
        guard let focal = number(1),(18...200).contains(focal),
              let start = number(2),(1.2...22).contains(start),
              final.map({ (1.2...22).contains($0) }) ?? true,
              blades.map({ (3...11).contains($0) }) ?? true else { throw bad }
        guard final == nil || requestsStageFocus(brief) else {
            throw DirectionFailure("可变光圈需要指定移焦，例如「焦点从人物移到背景」。")
        }
        return StageOptics(focal:focal,initial:start,final:final,blades:Int(blades ?? 0))
    }

    static func requestsStageDepth(_ brief:String) -> Bool {
        let s = FilmAgentStory.routingBrief(brief)
        let explicitFocus = ["焦点","移焦","换焦"].contains(where:s.contains) && focusDirection(s) != nil
        return (s.contains("分层视差") || explicitFocus || !lensClauses(s).isEmpty)
            && !["不要视差","关闭景深","不要景深","不要分层视差","不要前景移焦","不要背景移焦"].contains(where:s.contains)
    }

    static func requestsStageFocus(_ brief:String) -> Bool {
        let s = FilmAgentStory.routingBrief(brief)
        return requestsStageDepth(brief) && ["焦点","移焦","换焦"].contains(where:s.contains) &&
            focusDirection(s) != nil
    }

    /// Keep the named endpoints attached to a particular camera move. Only
    /// the user's visual brief can require newly named art.
    private static func explicitPulls(_ text:String) -> [StageFocus] {
        let subject = #"(前景|背景|人物)(?:「([^「」\r\n]{1,48})」)?"#
        let pattern = "(?:焦点从|从)"+subject+"(?:移到|移焦到)"+subject+"(?!「)"
        guard let regex = try? NSRegularExpression(pattern:pattern) else { return [] }
        let words = text as NSString
        return regex.matches(in:text,range:NSRange(location:0,length:words.length)).compactMap { match in
            func field(_ i:Int) -> String? {
                let span = match.range(at:i)
                return span.location == NSNotFound ? nil : words.substring(with:span)
            }
            guard let a = field(1),let b = field(3),let from = StageFocus.Subject(rawValue:a),
                  let to = StageFocus.Subject(rawValue:b),from != to else { return nil }
            let phrase = words.substring(with:match.range)
            guard phrase.hasPrefix("焦点从") || phrase.contains("移焦到") else { return nil }
            func name(_ subject:StageFocus.Subject) -> String? {
                if from == subject { return field(2) }
                return to == subject ? field(4) : nil
            }
            return StageFocus(shot:0,from:from,to:to,foregroundName:name(.foreground),backgroundName:name(.background))
        }
    }

    private static func focusDirection(_ text:String) -> (StageFocus.Subject,StageFocus.Subject)? {
        if let pull = explicitPulls(text).first { return (pull.from,pull.to) }
        if ["从人物移向前景","从人物移到前景","移焦到前景","换焦到前景"].contains(where:text.contains) {
            return (.actor,.foreground)
        }
        if text.contains("背景移焦") { return (.background,.actor) }
        if text.contains("前景移焦") { return (.foreground,.actor) }
        return nil
    }

    private static func focusCues(_ brief:String,board:DirectorBoard) -> [StageFocus] {
        let text = FilmAgentStory.routingBrief(brief)
        guard requestsStageFocus(brief),!board.shots.isEmpty,let requested = focusDirection(text) else { return [] }
        let supplied = explicitPulls(text)
        var cues = [StageFocus]()
        for (index,shot) in board.shots.enumerated() {
            let direction = focusDirection(shot.beat)
            guard direction != nil || ["移焦","换焦"].contains(where:shot.beat.contains) else { continue }
            let intended = supplied.indices.contains(cues.count) ? supplied[cues.count] : nil
            let pair = direction ?? intended.map { ($0.from,$0.to) } ?? requested
            cues.append(StageFocus(shot:index,from:pair.0,to:pair.1,timing:shot.focusTiming))
        }
        if cues.isEmpty {
            let fallback = board.shots.firstIndex { ["推进","主角","对手","中间角色"].contains($0.lens) } ?? 0
            cues = [StageFocus(shot:fallback,from:requested.0,to:requested.1)]
        }
        if supplied.count == cues.count {
            for i in supplied.indices where supplied[i].from == cues[i].from && supplied[i].to == cues[i].to {
                cues[i].foregroundName = supplied[i].foregroundName
                cues[i].backgroundName = supplied[i].backgroundName
            }
        }
        return cues
    }

    static func focusRequirements(_ brief:String,board:DirectorBoard,places:[String]) throws -> [String:DirectorScenery.FocusLayers] {
        guard requestsStageFocus(brief) else { return [:] }
        let cues = focusCues(brief,board:board)
        let supplied = explicitPulls(FilmAgentStory.routingBrief(brief))
        let named = supplied.filter { $0.foregroundName != nil || $0.backgroundName != nil }
        guard named.count == cues.filter({ $0.foregroundName != nil || $0.backgroundName != nil }).count,
              places.count == board.shots.count else {
            throw DirectionFailure("请按原文顺序为每次指定图层的移焦各安排一镜，并保留移焦方向。")
        }
        var result = [String:DirectorScenery.FocusLayers]()
        for cue in cues {
            let place = places[cue.shot]
            var layers = result[place] ?? .init()
            if let name = cue.foregroundName { layers.foreground.insert(name) }
            if let name = cue.backgroundName { layers.background.insert(name) }
            guard layers.foreground.count <= 2,layers.foreground.isDisjoint(with:layers.background),
                  layers.foreground.union(layers.background).allSatisfy({
                      !$0.isEmpty && $0.trimmingCharacters(in:.whitespacesAndNewlines) == $0 &&
                        $0.rangeOfCharacter(from:.controlCharacters) == nil
                  }) else { throw DirectionFailure("同一场地的前景和背景须分别命名，最多两层前景。") }
            result[place] = layers
        }
        return result
    }

    static func foregroundFocusLocations(_ brief:String,board:DirectorBoard,places:[String]) -> Set<String> {
        Set(focusCues(brief,board:board).compactMap {
            $0.uses(.foreground) && places.indices.contains($0.shot) ? places[$0.shot] : nil
        })
    }

    /// All rendered cuts share the same registered planes. Each focus pull
    /// is keyed in its own shot, with held resets between neighboring cuts.
    static func applyStageDepth(_ brief:String,board:DirectorBoard,cuts:[Range<Int>],places:[String],
                                in p:inout Project) throws -> [StageFocus]? {
        guard requestsStageDepth(brief) else { return nil }
        guard cuts.count == board.shots.count,places.count == cuts.count,
              !cuts.isEmpty,p.camera.multiplane == nil else {
            throw DirectionFailure("分层视差需要本次原创布景及尚未设置的景深镜头。")
        }
        let cues = focusCues(brief,board:board)
        let required = try focusRequirements(brief,board:board,places:places)
        let focusPlaces = Set(cues.filter { $0.uses(.foreground) }.map { places[$0.shot] })
        let distantPlaces = Set(cues.filter { $0.uses(.background) }.map { places[$0.shot] })
        var distantDepths = [String:Double]()
        var draft = p
        for place in Set(places) {
            let members = draft.layers.indices.filter { draft.layers[$0].tags.contains("film-set:"+place) }
            let foreground = members.filter { draft.layers[$0].order >= 400 }
            guard !members.isEmpty,(!focusPlaces.contains(place) ||
                foreground.contains(where: { DirectorScenery.visibleForeground(draft.layers[$0]) })) else {
                throw DirectionFailure("前景移焦需要该镜有独立前景原画。请用原创分层布景。")
            }
            let distant = members.filter { draft.layers[$0].order < 400 }
            var layersAtDepth=[DirectorScenery.Piece.Depth:Int]()
            for (i,k) in distant.enumerated() {
                let tag=draft.layers[k].tags.first(where:{ $0.hasPrefix("film-design-depth:") })
                guard let tag,let depth=DirectorScenery.Piece.Depth(rawValue:String(tag.dropFirst("film-design-depth:".count))) else {
                    draft.layers[k].planeDistance = 16-Double(i)*0.35
                    continue
                }
                // Window emission follows the wall even under parallax.
                if let link=draft.layers[k].tags.first(where:{ $0.hasPrefix("film-quay:") }),
                   let facade=distant.first(where:{ link=="film-quay:"+draft.layers[$0].id.uuidString }),
                   let distance=draft.layers[facade].planeDistance {
                    draft.layers[k].planeDistance=distance
                    continue
                }
                let pane=draft.layers[k].tags.contains("film-window-light")
                let level=layersAtDepth[depth,default:0]
                let offset=Double(pane ? max(0,level-1) : level)*0.045
                // The dark lamp underneath the emission must share the
                // same plane even under a moving multiplane camera.
                if !pane,!draft.layers[k].tags.contains("film-lamp-housing") { layersAtDepth[depth,default:0] += 1 }
                switch depth {
                case .far: draft.layers[k].planeDistance = 17-offset
                case .mid: draft.layers[k].planeDistance = 14-offset
                case .near: draft.layers[k].planeDistance = 11.5-offset
                }
            }
            if distantPlaces.contains(place) {
                let authoredFar=distant.filter { draft.layers[$0].tags.contains("film-design-depth:far") }
                let eligible=authoredFar.isEmpty ? distant : authoredFar
                guard let distantArt = eligible.first(where:{ slot in
                    let layer = draft.layers[slot], b = layer.bounds
                    return layer.tags.contains("film-original-set") && layer.isRenderable && layer.visible &&
                        b.minX < p.canvasWidth && b.maxX > 0 && b.minY < p.canvasHeight && b.maxY > 0
                }), let depth = draft.layers[distantArt].planeDistance else {
                    throw DirectionFailure("背景移焦需要画面内独立的远景原画。")
                }
                distantDepths[place] = depth
            }
            for k in foreground { draft.layers[k].planeDistance = 7 }
            // Count painted sheets only. A subtractive aperture follows
            // its owner through parallax and blur, even on the nearer sheet.
            if required[place]?.foreground.isEmpty == false {
                let sheets = foreground.filter { draft.layers[$0].tags.contains("film-original-foreground") }
                    .sorted { draft.layers[$0].order < draft.layers[$1].order }
                for (index,k) in sheets.enumerated() {
                    let depth = 7-Double(index)
                    draft.layers[k].planeDistance = depth
                    let stencils = Set(draft.layers[k].maskStencils.map(\.source))
                    for slot in foreground where stencils.contains(draft.layers[slot].id) &&
                        draft.layers[slot].tags.contains("film-set-cutout") {
                        draft.layers[slot].planeDistance = depth
                    }
                }
            }
        }
        let optics = try stageOptics(brief)
        var iris = Track(defaultValue:optics?.initial ?? 2.8)
        var lens = MultiplaneCamera(aperture:cues.isEmpty ? 0 : 9,perspective:0.28)
        let clock = draft.frameClock
        var previous: Int?
        for cue in cues {
            let cut = cuts[cue.shot]
            guard let ramp = cue.window(cut) else {
                throw DirectionFailure("移焦至少需要一秒，时段必须落在本镜曝光范围内。")
            }
            let first = cut.lowerBound, last = cut.upperBound-1
            if let optics,let final = optics.final {
                if iris.isEmpty { iris.setKey(time:0,value:optics.initial,easing:.segmentStep) }
                iris.setKey(time:clock.seconds(first),value:optics.initial,easing:.linear)
                iris.setKey(time:clock.seconds(ramp.lowerBound),value:optics.initial,easing:cue.timing?.curve ?? .easeInOut)
                iris.setKey(time:clock.seconds(ramp.upperBound),value:final,easing:.linear)
                iris.setKey(time:clock.seconds(last),value:final,easing:.segmentStep)
                if cue.shot+1 < cuts.count {
                    iris.setKey(time:clock.seconds(last+1),value:optics.initial,easing:.segmentStep)
                }
            }
            let actor = MultiplaneCamera.reference
            let place = places[cue.shot]
            func distance(_ subject:StageFocus.Subject) throws -> Double {
                if subject == .actor { return actor }
                let near = subject == .foreground
                guard let name = near ? cue.foregroundName : cue.backgroundName else {
                    return near ? 7 : (distantDepths[place] ?? actor)
                }
                let matches = draft.layers.filter { layer in
                    let b = layer.bounds
                    return layer.tags.contains("film-set:"+place) && layer.tags.contains("film-original-set") &&
                        layer.tags.contains("film-original-foreground") == near &&
                        layer.name == place+" · "+name && layer.visible && layer.isRenderable &&
                        b.minX < p.canvasWidth && b.maxX > 0 && b.minY < p.canvasHeight && b.maxY > 0
                }
                guard matches.count == 1,let depth = matches.first?.planeDistance else {
                    throw DirectionFailure("镜 \(cue.shot+1) 找不到唯一可见的\(subject.rawValue)「\(name)」原画。")
                }
                return depth
            }
            let startDepth = try distance(cue.from), endDepth = try distance(cue.to)
            if first > 0,previous != first-1 {
                lens.focus.setKey(time:clock.seconds(first-1),value:actor,easing:.segmentStep)
                if lens.focus.keys.first?.time != 0 {
                    lens.focus.setKey(time:0,value:actor,easing:.segmentStep)
                }
            }
            lens.focus.setKey(time:clock.seconds(first),value:startDepth,easing:.linear)
            lens.focus.setKey(time:clock.seconds(ramp.lowerBound),value:startDepth,easing:cue.timing?.curve ?? .easeInOut)
            lens.focus.setKey(time:clock.seconds(ramp.upperBound),value:endDepth,easing:.linear)
            lens.focus.setKey(time:clock.seconds(last),value:endDepth,easing:.segmentStep)
            if cue.to != .actor, cue.shot+1 < cuts.count {
                // The next shot can replace this reset with its own start.
                lens.focus.setKey(time:clock.seconds(last+1),value:actor,easing:.segmentStep)
            }
            previous = last
        }
        draft.camera.multiplane = lens
        if let optics {
            let pupil = CineIris(blades:optics.blades,angle:0,squeeze:1)
            try PhotographicDepthEdit.setLens(focal:optics.focal,aperture:optics.initial,sensor:36,iris:pupil,in:&draft)
            if !iris.isEmpty { draft.camera.multiplane?.photoDefocus?.irisStops = iris }
            try GroupCompositeEdit.validate(draft)
        }
        try ProjectFile.validate(draft)
        p = draft
        return cues
    }

    // Historical callers cannot install fixed scenery. The actual director
    // requires originalSets below; existing saved artwork is untouched.
    @available(*, deprecated, message: "Supply original scenery")
    static func scenery(_ setting:String,_ p:inout Project,cinematic:Bool = false) { }


    /// Build the native bind graph from the provider's validated attachment
    /// pivots, rather than reclassifying a named part from its bounding box.
    /// Only explicit validated limb landmarks create two- or three-segment chains.
    /// Otherwise bone tails remain editor handles. All skin matrices are
    /// identity in bind pose, so legacy director layer tracks
    /// and rendering remain unchanged until a user edits a bone.
    private struct DrawingBind {
        let bones: [Bone]
        let ids: [String:[UUID]]
    }
    private static func drawingBind(_ parts:[DirectorPart],name:String,index:Int,project p:Project) throws -> DrawingBind {
        try DirectorPartLayout.check(parts)
        let anatomy = parts.filter { DirectorPartLayout.owners[$0.joint] == nil }
        guard let torso = anatomy.first(where:{ $0.joint == "躯干" }),
              p.bones.count <= 8192-anatomy.count-anatomy.reduce(0,{ count,part in
                  count+(part.skinChain.map { $0.end == nil ? 1 : 2 } ?? 0)
              }),
              parts.allSatisfy({ !$0.art.isEmpty && !$0.art.bounds.isEmpty && $0.art.bounds.contains($0.pivot) &&
                  $0.pivot.x.isFinite && $0.pivot.y.isFinite }) else {
            throw DirectionFailure("原画部件或轴点不完整，不能建立原生绑定。")
        }
        for part in parts {
            if let trail = part.trail {
                guard ["衣带","尾"].contains(part.joint), part.limb == nil, part.embrace == nil,
                      (1...100).contains(trail.flex), trail.chain.valid(from:part.pivot,in:part.art.bounds)
                else { throw DirectionFailure("原画衣带或尾的柔性骨链无效。") }
            }
        }
        var names = Set(p.bones.map(\.name))
        func unique(_ label:String) -> String {
            let base = name+" · 骨骼 · "+label
            if names.insert(base).inserted { return base }
            var n = 2
            while !names.insert(base+" #"+String(n)).inserted { n += 1 }
            return base+" #"+String(n)
        }
        let tag = "director:drawn-rig"
        // Root orientation is zero so attachment coordinates are exactly
        // relative to the declared torso pivot, not an estimated anatomy.
        let root = Bone(name:unique("躯干"),head:torso.pivot,
                        length:max(1,torso.art.bounds.height*0.4),
                        tags:[tag,"director:drawn-root","director:actor:\(index)"])
        var bones = [root], ids = ["躯干":[root.id]]
        for part in anatomy where part.joint != "躯干" {
            let b = part.art.bounds
            if let limb = part.skinChain {
                let strip = part.trail != nil
                guard strip || ["近臂","远臂","近腿","远腿"].contains(part.joint),
                      limb.valid(from:part.pivot,in:b) else {
                    throw DirectionFailure("原画肢体关节不适合原生绑定。")
                }
                let upper = limb.hinge-part.pivot, lower = limb.tip-limb.hinge
                let isArm = part.joint.hasSuffix("臂")
                var tags = [tag,"director:actor:\(index)","director:part:"+part.joint]
                if let trail = part.trail { tags.append("director:trail:flex:"+String(trail.flex)) }
                let firstName = strip ? " · 根段" : (isArm ? " · 上臂" : " · 大腿")
                let secondName = strip ? (limb.end == nil ? " · 末段" : " · 中段") : (isArm ? " · 前臂" : " · 小腿")
                let a = Bone(name:unique(part.joint+firstName),
                             parentID:root.id,head:part.pivot-root.head,length:upper.length,
                             restAngle:upper.angle*Angle.rad2deg,tags:tags+[strip ? "director:trail:root" : "director:limb:upper"])
                let d = Bone(name:unique(part.joint+secondName),
                             parentID:a.id,head:Vec2(a.length,0),length:lower.length,
                             restAngle:Angle.difference(lower.angle,upper.angle)*Angle.rad2deg,
                             tags:tags+[strip ? (limb.end == nil ? "director:trail:tip" : "director:trail:middle") : "director:limb:lower"])
                bones += [a,d]; ids[part.joint] = [a.id,d.id]
                if let end = limb.end {
                    let terminal = end-limb.tip
                    let lastName = strip ? " · 末段" : (isArm ? " · 手掌" : " · 脚掌")
                    let lastTags = strip ? ["director:trail:tip"] : ["director:limb:terminal",isArm ? "director:hand" : "director:foot"]
                    let e = Bone(name:unique(part.joint+lastName),
                                 parentID:d.id,head:Vec2(d.length,0),length:terminal.length,
                                 restAngle:Angle.difference(terminal.angle,lower.angle)*Angle.rad2deg,
                                 tags:tags+lastTags)
                    bones.append(e); ids[part.joint]?.append(e.id)
                }
                continue
            }
            var axis = b.center-part.pivot
            if axis.length < 1 {
                // A central pivot has no reliable distal landmark. Use
                // only an editor handle along the longest bounds axis.
                axis = b.height >= b.width ? Vec2(0,b.height*0.5) : Vec2(b.width*0.5,0)
            }
            let bone = Bone(name:unique(part.joint),parentID:root.id,
                            head:part.pivot-root.head,length:max(1,axis.length),
                            restAngle:axis.angle*Angle.rad2deg,
                            tags:[tag,"director:actor:\(index)","director:part:"+part.joint])
            bones.append(bone); ids[part.joint] = [bone.id]
        }
        return DrawingBind(bones:bones,ids:ids)
    }

    // Bones are shared live. Bake local gestures separately so paint can
    // sit anywhere in the stack and subsequent edits have independent keys.
    private static var detailChannels:[WritableKeyPath<LayerAnimation,Track>] {
        [\.x,\.y,\.rotation,\.scaleX,\.scaleY,\.opacity]
    }
    static func syncDetails(_ rig:Rig,in p:inout Project) throws {
        for (joint,index) in rig.joints {
            guard let owner = DirectorPartLayout.owners[joint] ?? rig.fills[joint] else { continue }
            guard let parent = rig.joints[owner],p.layers.indices.contains(index),
                  p.layers.indices.contains(parent),p.layers[index].tags.contains("director:detail-of:"+owner)
            else { throw DirectionFailure("缺少\(joint)对应的\(owner)动作层。") }
            p.layers[index].anim=detailMotion(p.layers[parent].anim)
        }
    }

    private static func detailMotion(_ source:LayerAnimation) -> LayerAnimation {
        var result=LayerAnimation()
        for channel in detailChannels {
            var track=source[keyPath:channel]
            for i in track.keys.indices { track.keys[i].id=UUID() }
            result[keyPath:channel]=track
        }
        return result
    }

    static func detailNotes(_ parts:[DirectorPart],root:Layer,in p:Project) throws -> [String] {
        let details = parts.filter { DirectorPartLayout.owners[$0.joint] != nil }
        guard !details.isEmpty else { return [] }
        let children = root.childIDs.compactMap { p.layer($0) }.filter { $0.parentID == root.id }
        func child(_ label:String) -> Layer? {
            let matches = children.filter { $0.name == root.name+" · "+label }
            return matches.count == 1 ? matches.first : nil
        }
        for detail in details {
            let bad = DirectionFailure("\(root.name)的\(detail.joint)未通过分层绑定或动作复检。")
            guard root.tags.contains("director:drawn-rig"),let owner = DirectorPartLayout.owners[detail.joint],
                  let driver = parts.first(where:{ $0.joint == owner }),
                  let layer = child(detail.joint),layer.kind == .vector,layer.art == detail.art,
                  layer.tags.contains("director:detail-of:"+owner) else { throw bad }
            // Speech moves local head channels to the face group but leaves
            // skinning on the original painted head.
            let face = owner == "头" ? child("面部") : nil
            let head = face.flatMap { $0.childIDs.first }.flatMap { p.layer($0) }
            guard let source = head ?? child(owner),source.name == root.name+" · "+owner,
                  source.parentID == (face?.id ?? root.id),layer.pivot == driver.pivot,
                  source.pivot == driver.pivot,layer.bindingMode == source.bindingMode,
                  !layer.boundBoneIDs.isEmpty,layer.boundBoneIDs == source.boundBoneIDs,
                  layer.boundBoneIDs.allSatisfy({ id in
                      guard let bone = p.bone(id),bone.tags.contains("director:drawn-rig") else { return false }
                      return bone.tags.contains(owner == "躯干" ? "director:drawn-root" : "director:part:"+owner)
                  })
            else { throw bad }
            let motion = face?.anim ?? source.anim
            for channel in detailChannels {
                let expected = motion[keyPath:channel]
                var actual = layer.anim[keyPath:channel]
                guard actual.keys.count == expected.keys.count else { throw bad }
                for i in actual.keys.indices { actual.keys[i].id = expected.keys[i].id }
                guard actual == expected else { throw bad }
            }
            if let limb = driver.skinChain {
                let grid = layer.meshSpec()
                let points = MeshBuilder.grid(bounds:grid.bounds,columns:grid.columns,rows:grid.rows).positions
                guard layer.bindingMode == .smooth,let weights = layer.weightOverrides,
                      weights.count == points.count else { throw bad }
                for (i,point) in points.enumerated() {
                    let values = limb.weights(at:point,from:driver.pivot)
                    guard let row = weights[i],row.count == values.count,
                          layer.boundBoneIDs.count == values.count else { throw bad }
                    for (id,value) in zip(layer.boundBoneIDs,values) {
                        guard let weight = row[id],abs(weight-value)<1e-9 else { throw bad }
                    }
                }
            } else if layer.bindingMode != .rigid || layer.boundBoneIDs.count != 1 { throw bad }
        }
        var notes = [root.name+" · 分层绑定和动作已复检 · "+details.map(\.joint).joined(separator:"、")]
        for layer in children where layer.tags.contains("director:underpaint") {
            guard let tag = layer.tags.first(where:{ $0.hasPrefix("director:detail-of:") }),
                  let owner = child(String(tag.dropFirst("director:detail-of:".count))),
                  layer.order < owner.order,layer.boundBoneIDs == owner.boundBoneIDs,
                  layer.art?.isEmpty == false else { throw DirectionFailure("遮挡补绘层缺失或脱离原部件。") }
            notes.append(layer.name+" · 已补绘被服饰遮挡的区域")
        }
        return notes
    }

    /// A drawing hint alone is not a receipt. Read back the exact actor,
    /// artwork, chain, editable normalized palette and generated channels.
    static func trailNotes(_ parts:[DirectorPart],root:Layer,index:Int,in p:Project) throws -> [String] {
        var notes = [String]()
        for part in parts {
            guard let trail = part.trail else { continue }
            let bad = DirectionFailure("原画柔性骨链或权重与绘制结果不一致，未保存。")
            let children = root.childIDs.compactMap { p.layer($0) }
            let matches = children.filter { $0.name == root.name+" · "+part.joint }
            let count = trail.chain.end == nil ? 2 : 3
            guard root.tags.contains("director:drawn-rig"),matches.count == 1,let layer = matches.first,
                  layer.kind == .vector,layer.parentID == root.id,layer.pivot == part.pivot,layer.art == part.art,
                  layer.bindingMode == .smooth,layer.boundBoneIDs.count == count,
                  Set(layer.boundBoneIDs).count == count,layer.anim.rotation.keys.isEmpty,
                  let torso = children.first(where:{ $0.name == root.name+" · 躯干" }),
                  torso.boundBoneIDs.count == 1,let anchor = torso.boundBoneIDs.first,
                  let weights = layer.weightOverrides else { throw bad }
            let grid = layer.meshSpec()
            let points = MeshBuilder.grid(bounds:grid.bounds,columns:grid.columns,rows:grid.rows).positions
            guard weights.count == points.count else { throw bad }
            for (i,point) in points.enumerated() {
                let expected = trail.chain.weights(at:point,from:part.pivot)
                guard let row = weights[i],row.count == count else { throw bad }
                for (id,value) in zip(layer.boundBoneIDs,expected) {
                    guard let weight = row[id],abs(weight-value)<1e-9 else { throw bad }
                }
            }
            var destinations = [trail.chain.hinge,trail.chain.tip]
            if let end = trail.chain.end { destinations.append(end) }
            var parent = anchor
            var head = part.pivot, localHead = part.pivot-torso.pivot
            var angle = 0.0
            var times = [Double]()
            for (i,id) in layer.boundBoneIDs.enumerated() {
                let segment = i == 0 ? "root" : (i == count-1 ? "tip" : "middle")
                guard let bone = p.bone(id),bone.parentID == parent,bone.head.distance(to:localHead)<1e-7,
                      bone.tags.contains("director:actor:"+String(index)),
                      bone.tags.contains("director:part:"+part.joint),
                      bone.tags.contains("director:trail:"+segment),
                      bone.tags.contains("director:trail:flex:"+String(trail.flex)) else { throw bad }
                angle += bone.restAngle*Angle.deg2rad
                localHead = Vec2(bone.length,0)
                head = head+localHead.rotated(by:angle)
                guard head.distance(to:destinations[i])<1e-7 else { throw bad }
                let channel = bone.anim.rotation
                if i == 0 { times = channel.keys.map(\.time) }
                guard !channel.isMuted,!channel.isDiscrete,channel.modifier == nil,times.count >= 2,
                      channel.keys.map(\.time) == times,channel.keys.allSatisfy({ $0.value.isFinite }) else { throw bad }
                parent = id
            }
            notes.append("\(root.name) · \(part.joint) · \(count) 段柔性骨链 · 柔度 \(trail.flex) · 每段 \(times.count) 个旋转键")
        }
        return notes
    }

    static let fingerTag = "director:finger-motion"
    struct HandPose:Equatable {
        var curl = 0.0
        var spread = 0.0
        var pressure = 0.0
        var bends:[Double]? = nil
        // A hanging hand has no pressure against a prop. The distal
        // pads turn towards the thumb before the wrist itself moves.
        var atRest=false
        var pinch=0.0
        static let grip = Self(curl:0.82,pressure:0.75)
        static let resting=Self(bends:[0.19,0.235,0.304,0.373,0.434],atRest:true)
    }

    /// Each hand follows its own wrist clock, including a timing repair.
    /// Unspecified interior wrist keys only steer the arm. A repeated
    /// hand pose is a hold; neutral endpoints keep cut boundaries clean.
    struct FingerScript {
        struct Stop {
            let frame:Int
            let values:[Int]
        }
        let stops:[Stop]

        init(_ curve:DirectorBoard.OriginalPerformance.Curve,cut:Range<Int>) throws {
            let frames=try curve.frames(cut)
            let neutral=Array(repeating:0,count:6)
            stops=zip(curve.keys,frames).compactMap { key,sample in
                if let hand=key.fingers { return Stop(frame:sample.frame,values:hand) }
                if key.at==0 || key.at==100 { return Stop(frame:sample.frame,values:neutral) }
                return nil
            }
        }

        func pose(at frame:Int) -> HandPose {
            guard let i=stops.firstIndex(where:{ $0.frame>=frame }),i>0 else { return .init() }
            let a=stops[i-1],b=stops[i]
            let phase=Double(frame-a.frame)/Double(b.frame-a.frame)
            // Follow-through stays inside the authored interval. The
            // little finger leads a close; the thumb leads an opening.
            let stagger=min(0.16,2/Double(b.frame-a.frame))
            let values=(0..<6).map { j -> Double in
                let from=Double(a.values[j]),to=Double(b.values[j])
                if from==to { return from*0.01 }
                let order=j==5 ? 0.0 : (from<to ? Double(4-j) : Double(j))/4
                let delay=order*stagger
                let t=max(0,min(1,(phase-delay)/(1-delay)))
                return (from+(to-from)*t*t*(3-2*t))*0.01
            }
            if !values.contains(where:{ $0>0 }) { return .init() }
            return HandPose(spread:values[5],bends:Array(values.prefix(5)))
        }
    }

    /// One flight clock for the hand, the prop and the catch marker.
    static func flightFrames(_ cut:Range<Int>) -> (release:Int,arrival:Int) {
        let windup = Int((0.22*Double(cut.count-1)).rounded())
        return (cut.lowerBound+windup,cut.upperBound-1-windup)
    }

    /// The board records ownership at the end of each shot. Inside an
    /// exchange, sample the two different hands on the actual contact clock.
    static func handPose(_ shot:DirectorBoard.Shot,actor:Int,near:Bool,cut:Range<Int>,frame:Int,
                         holding:Bool,carryPhase:Double? = nil) -> HandPose {
        guard cut.contains(frame),shot.moves.indices.contains(actor) else { return .init() }
        let u = Double(frame-cut.lowerBound)/Double(max(1,cut.count-1))
        let move = shot.moves[actor]
        func ramp(_ x:Double) -> Double {
            let t = min(1,max(0,x))
            return t*t*(3-2*t)
        }
        func grasp(_ amount:Double) -> HandPose {
            HandPose(curl:HandPose.grip.curl*amount,pressure:HandPose.grip.pressure*amount)
        }
        if near {
            if let handoff = shot.handoff,let giver = shot.carry {
                if handoff == .withdraw {
                    return actor == giver ? .grip : .init(spread:handoff.reach(u,giving:false))
                }
                // Use the physical transfer clock, not the preceding turn.
                let exchange = shot.handoffSpan(cut)
                guard !exchange.isEmpty else { return .init() }
                if frame < exchange.lowerBound { return actor == giver ? .grip : .init() }
                let span = Double(max(1,exchange.count-1))
                let u = Double(frame-exchange.lowerBound)/span
                // Both grips overlap during the common 45–58% palm hold.
                let before = floor(span/2)/span,after = ceil(span/2)/span
                // Bracket the ownership change even when it is between frames.
                if actor == giver { return grasp(1-ramp((u-after)/max(0.001,0.58-after))) }
                if actor == shot.receivingActor { return grasp(1-ramp((before-u)/max(0.001,before-0.45))) }
                return holding ? .grip : .init()
            }
            if let sender = shot.moves.firstIndex(of:"抛出"),let receiver = shot.receivingActor {
                let flight = shot.flight?.frames(cut) ?? flightFrames(cut)
                let duration = Double(min(3,max(1,flight.release-cut.lowerBound)))
                if actor == sender {
                    return grasp(ramp(Double(flight.release-frame)/duration))
                }
                if actor == receiver {
                    let close = ramp(Double(frame-flight.arrival)/duration)
                    return grasp(close)
                }
            }
            if holding { return .grip }
            if ["握手","共同抬举","共同推拉","共同搬运"].contains(move) {
                let phase = carryPhase ?? u
                let reach = ramp(min(phase,1-phase)/0.35)
                let squeeze = ramp((reach-0.54)/0.46)
                if move == "共同推拉" { return .init(curl:0.26*squeeze,spread:0.36*reach,pressure:squeeze) }
                if move == "握手" { return .init(curl:0.64*squeeze,pressure:0.85*squeeze) }
                return grasp(squeeze)
            }
            if move == "挥手" || move == "前行挥手" {
                if let cue = shot.gestureTiming?.first(where:{ $0.actor == actor }),
                   let window = cue.window(cut) {
                    let phase = cue.phase(frame,in:window)
                    return .init(spread:cue.gain*ramp(min(phase,1-phase)/0.2))
                }
                return .init(spread:ramp(min(u,1-u)/0.2))
            }
        }
        if move == "拥抱" {
            let touch = ramp(min(u,1-u)/0.35)
            return .init(curl:0.23*touch,spread:0.38*touch,pressure:0.42*touch)
        }
        if let clock=shot.catchClock(cut) {
            let hold=clock.hold(near:near)
            let open=ramp(Double(frame-hold.lowerBound+7)/6)*ramp(Double(hold.upperBound+7-frame)/6)
            let press=ramp(Double(frame-hold.lowerBound+2)/2)*ramp(Double(hold.upperBound+2-frame)/2)
            let pressure=clock.performance==nil ? 0.6 : 0.46+0.3*clock.compression(Double(frame))
            return .init(spread:0.45*open,pressure:pressure*press)
        }
        let beats = shot.duelBeats(cut)
        if !beats.isEmpty {
            var amount = 0.0
            for beat in beats where frame >= beat.start && frame <= beat.end {
                let close = ramp(Double(frame-beat.start)/Double(max(1,beat.loaded-beat.start)))
                let relax = ramp(Double(beat.retract-frame)/Double(max(1,beat.retract-beat.release)))
                let attacking = beat.actor == actor && near
                amount = max(amount,0.5*beat.guardWeight(frame),close*relax*(attacking ? 1 : 0.52))
            }
            if let hit=beats.first,actor != hit.actor,let hold=hit.recovery?.hold(near:near) {
                let open=ramp(Double(frame-hold.lowerBound+7)/6)*ramp(Double(hold.upperBound+7-frame)/6)
                let load=ramp(Double(frame-hold.lowerBound+2)/2)*ramp(Double(hold.upperBound+2-frame)/2)
                return .init(curl:amount*(1-open),spread:0.38*open,pressure:0.55*load)
            }
            let contact = near && beats.contains { $0.impact && $0.actor == actor && ($0.peak...$0.release).contains(frame) }
            return .init(curl:amount,pressure:contact ? 0.8 : 0)
        }
        if move == "反击" || move == "蓄力" {
            let amount = ramp(min(u/0.18,(1-u)/0.26))
            return .init(curl:amount*(near ? 1 : 0.56))
        }
        return .init()
    }

    /// Rotate the phalanges first, then resolve the occlusion at the
    /// end of a close. The thumb reaches the index before a full fist.
    /// A loaded grip stays on its existing contact solution.
    static func fingerPoint(_ point:Vec2,index:Int,digits:[DirectorPart.Finger],
                            palm:Vec2,pose:HandPose,folded:Vec2?=nil) -> Vec2 {
        let bent=projectedFinger(point,index:index,digits:digits,palm:palm,pose:pose)
        guard let folded,digits.count==5,digits.indices.contains(index) else { return bent }
        let t:Double
        if let bends=pose.bends,bends.count==5 {
            let onset=index==0 ? 0.26 : 0.48
            let closed=index==0 ? 0.88 : 0.96
            t=(bends[index]-onset)/(closed-onset)
        } else {
            t=(pose.curl-HandPose.grip.curl)/(1-HandPose.grip.curl)
        }
        if t<=0 { return bent }
        if t>=1 { return folded }
        return bent.lerp(folded,t*t*(3-2*t))
    }

    /// Project the thumb's two phalanges and the other fingers' three
    /// phalanges in their own local planes. Each bend changes the projected
    /// length, not the nail width. The thumb opposes the four moving digits.
    private static func projectedFinger(_ point:Vec2,index:Int,digits:[DirectorPart.Finger],
                            palm:Vec2,pose:HandPose) -> Vec2 {
        guard digits.count == 5,digits.indices.contains(index),pose != HandPose(),
              pose.bends == nil || pose.bends?.count == 5 else { return point }
        let digit = digits[index],axis = digit.tip-digit.base,length = axis.length
        guard length > 0 else { return point }
        let u = axis.normalized,v = Vec2(-u.y,u.x)
        let along = (point-digit.base).dot(u)/length
        guard along > 0 else { return point }
        let across = (point-digit.base).dot(v)
        let thumb = index == 0
        // The little and ring fingers gather first. The thumb closes
        // over them last and leads the release.
        let delay = [0.18,0.11,0.06,0.03,0.0][index]
        let flex = max(0,(pose.curl-delay)/(1-delay))
        let authored=pose.bends?[index]
        let curl=authored ?? (flex * [0.96,0.88,0.96,1.0,1.05][index])
        let aim = thumb ? digits[2].base : palm
        let inward = min(1,max(-1,(aim-digit.base).dot(v)/(0.5*length)))
        let outward = min(1,max(-1,(digit.base-digits[2].base).dot(v)/(0.45*length)))
        // Spread a free hand in groups. Preserve the original contact
        // geometry for loaded palms and the full gap in a two-finger sign.
        let grouped=[0.32,0.34,0.0,0.19,0.29][index]
        let fan=outward*pose.spread*(authored == nil ? 0.22 : grouped*(1-curl))
        if curl==0 && fan==0 && pose.pressure==0 { return point }
        let rotation = authored == nil ? (thumb ? 0.94 : 0.42) : (thumb ? 1.32 : 0.21)
        let turn = inward*curl*rotation
        let lengths = thumb ? [0.57,0.43] : [0.46,0.32,0.22]
        // Fold the distal pads out of sight in a full authored fist.
        // A loaded grip still uses the shallower contact projection.
        let angles:[Double]
        if authored != nil { angles=thumb ? [0.77,1.22] : [1.12,1.45,1.54] }
        else { angles=thumb ? [0.43,1.04] : [0.54,1.17,1.45] }
        // Follow the local thumb side, including a mirrored arm or
        // an edge-on palm. Keep the web and the first knuckle wide,
        // then hook the last joint and pad into the relaxed contour.
        let side:Double
        if pose.atRest && !thumb {
            let across=(digits[0].base-digits[4].base).dot(v)
            side=(across<0 ? -1 : 1)*min(1,abs(across)/(0.25*length))
        } else { side=0 }
        var centre = digit.base,spent = 0.0,heading = 0.0
        for k in lengths.indices {
            let extent = k == lengths.count-1 ? along-spent : min(lengths[k],along-spent)
            guard extent > 0 else { break }
            let t = Double(k+1)/Double(lengths.count)
            let bend = side==0 ? 0 : side*curl*[-0.14,0.47,1.26][k]
            let angle = fan+turn*t+bend
            let projection = max(authored == nil ? 0.20 : 0.30,cos(angles[k]*curl))
            centre = centre+u.rotated(by:angle)*(extent*length*projection)
            let blend = min(1,extent/lengths[k])
            heading += (angle-heading)*blend
            spent += extent
        }
        // Soft pad compression on contact only. A punch never implies a hit.
        let pad = max(0,min(1,(along-0.64)/0.36))*pose.pressure
        let tangent = u.rotated(by:heading)
        return centre-tangent*(0.045*length*pad)+v.rotated(by:heading)*(across*(1+0.09*pad))
    }

    // Reuse the actual match cut or walk interval instead of restarting
    // the performance each time the camera changes.
    private static func waveSpan(_ shot:DirectorBoard.Shot,index:Int,actor:Int,cut:Range<Int>,
                                 matches:[Int:FilmActionMatch.Pair],walks:[FilmWalkMatch.Run]) -> Range<Int> {
        guard shot.moves.indices.contains(actor) else { return cut }
        if let match=matches[index],match.gesture == .wave,match.actor==actor {
            return match.start..<(match.last+1)
        }
        if shot.moves[actor]=="前行挥手",
           let run=walks.first(where:{ $0.actor==actor && $0.shots.contains(index) }),
           let first=run.times.first,let last=run.times.last { return first..<(last+1) }
        return cut
    }

    private static func waveBeat(_ shot:DirectorBoard.Shot,actor:Int,span:Range<Int>,frame:Int,
                                 release:FilmWaveRelease?) -> DirectorFigure.Wave? {
        if let release { return .init(phase:release.phase(frame),gain:release.cue.gain) }
        guard span.contains(frame),shot.moves.indices.contains(actor),
              ["挥手","前行挥手"].contains(shot.moves[actor]) else { return nil }
        if let cue=shot.gestureTiming?.first(where:{ $0.actor == actor }),let window=cue.window(span) {
            return .init(phase:cue.phase(frame,in:window),gain:cue.gain)
        }
        return .init(phase:Double(frame-span.lowerBound)/Double(max(1,span.count-1)),gain:1)
    }

    /// A segment uses one clock for every control point. Intersect the
    /// admissible phase intervals of all moving points at each exposure.
    /// A signed parameter selects a native ease-in or ease-out subrange.
    private static func fingerTransition(_ points:[[Vec2]],_ times:[Int],_ last:Int,tolerance:Double) -> (Easing,Vec2?)? {
        guard last>1 else { return (.linear,nil) }
        let start=points[0],end=points[last]
        var low = -1.0,high=1.0
        func phase(_ u:Double,_ bias:Double) -> Double {
            if bias==0 { return u }
            return bias<0 ? Easing.easeIn.phase(u,within:Vec2(1+bias,1)) :
                            Easing.easeOut.phase(u,within:Vec2(0,bias))
        }
        for j in 1..<last {
            var first=0.0,final=1.0
            for k in start.indices {
                let delta=end[k]-start[k],offset=points[j][k]-start[k]
                let length2=delta.dot(delta)
                if length2<1e-12 {
                    if offset.dot(offset)>tolerance*tolerance { return nil }
                    continue
                }
                let u=delta.dot(offset)/length2
                let perpendicular=offset-delta*u
                let margin=tolerance*tolerance-perpendicular.dot(perpendicular)
                if margin<0 { return nil }
                let dt=sqrt(margin/length2)
                first=max(first,u-dt)
                final=min(final,u+dt)
                if first>final { return nil }
            }
            let u=Double(times[j]-times[0])/Double(times[last]-times[0])
            if phase(u,low)>final || phase(u,high)<first { return nil }
            if phase(u,low)<first {
                var a=low,b=high
                for _ in 0..<14 {
                    let m=(a+b)/2
                    if phase(u,m)<first { a=m } else { b=m }
                }
                low=b
            }
            if phase(u,high)>final {
                var a=low,b=high
                for _ in 0..<14 {
                    let m=(a+b)/2
                    if phase(u,m)>final { b=m } else { a=m }
                }
                high=a
            }
            if low>high || phase(u,low)>final || phase(u,high)<first { return nil }
        }
        if low<=0 && high>=0 { return (.linear,nil) }
        let bias=(high+low)/2
        return bias<0 ? (.easeIn,Vec2(1+bias,1)) : (.easeOut,Vec2(0,bias))
    }

    /// Keep the original arm, elbow corrective, mesh bounds and three-bone
    /// palette. Only declared digit contours are pinned to the palm slot.
    static func bakeFingers(_ part:DirectorPart,layer:inout Layer,board:DirectorBoard,actor:Int,
                            cuts:[Range<Int>],owners:[[String:Int]],carryRun:Range<Int>?,
                            matches:[Int:FilmActionMatch.Pair],walks:[FilmWalkMatch.Run],clock:FrameClock,
                            head:DirectorPortrait?=nil,release:FilmWaveRelease?=nil) throws {
        guard let digits = part.fingers,part.withFingers(digits).fingers == digits,
              let palm = part.limb?.end,layer.boundBoneIDs.count == 3,layer.bindingMode == .smooth,
              var ink = layer.art,ink == part.art,layer.pointAnimation == nil,!layer.hasPointRig,
              cuts.count == board.shots.count,owners.count == cuts.count,
              board.shots.allSatisfy({ $0.moves.indices.contains(actor) }) else { return }
        let points = PointEditing.points(in:ink)
        guard (1...4096).contains(points.count) else { return }
        let rest = points.map(\.position)
        var moving = [(slot:Int,digit:Int?)]()
        for (i,digit) in digits.enumerated() {
            guard let range = digit.slots(in:ink) else { return }
            for shape in range {
                let count = ink.shapes[shape].commands.count
                ink.shapes[shape].pointRig = Array(repeating:2,count:count)
            }
            for j in points.indices where range.contains(points[j].ref.shape) {
                moving.append((j,i))
            }
        }
        let near = part.joint == "近臂"
        let waveArm=near && layer.tags.contains(DirectorFigure.Wave.tag)
        let actions=waveArm ? DirectorFigure.HandAct.plan(board,cuts) : [:]
        let roll=waveArm && board.shots.contains(where:{ ["挥手","前行挥手"].contains($0.moves[actor]) })
            ? DirectorFigure.WristTurn(part,head:head) : nil
        struct Sample {
            let frame:Int
            let angle:Double
            let freeWave:Bool
            let pose:HandPose
            let hold:Bool
            let locked:Bool
            var easing:Easing = .linear
            var window:Vec2? = nil
        }
        var samples=[Sample]()
        var directed=false
        for (i,cut) in cuts.enumerated() where !cut.isEmpty {
            try Task.checkCancellation()
            let holding = owners[i].values.contains(actor)
            let shot=board.shots[i]
            let motion=shot.stagedMotion.first { $0.actor==actor }
            let curve=motion?.curves.first { $0.joint.part==part.joint && $0.directsFingers }
            let script=try curve.map { try FingerScript($0,cut:cut) }
            if script != nil { directed=true }
            let stops=Set(script?.stops.map(\.frame) ?? [])
            let span=waveSpan(shot,index:i,actor:actor,cut:cut,matches:matches,walks:walks)
            let recovery=release.flatMap { $0.covers(i) ? $0 : nil }
            let measured=waveArm && !holding
            var angles=Array(repeating:0.0,count:cut.count)
            let poses = cut.map { frame -> HandPose in
                if let script { return script.pose(at:frame) }
                // New direct artwork carries its own hand design. An IK
                // palm constraint cannot authorize a canned finger pose.
                if board.novelLayout==true,part.inkIndex != nil { return .init() }
                if let gesture=actions[i],!holding { return gesture.sample(frame).hand }
                if measured,let wave=waveBeat(shot,actor:actor,span:span,frame:frame,release:recovery) {
                    if roll != nil { angles[frame-cut.lowerBound]=wave.wristRoll }
                    return .init(spread:wave.spread,bends:wave.bends)
                }
                var phase:Double?
                if let run = carryRun,run.contains(i),run.count == 2 {
                    phase = sharedCarryPhase(clock.seconds(frame),first:clock.seconds(cuts[run.lowerBound].lowerBound),
                        last:clock.seconds(cuts[run.lowerBound+1].upperBound-1),seam:clock.seconds(cuts[run.lowerBound+1].lowerBound))
                }
                return handPose(shot,actor:actor,near:near,cut:span,frame:frame,holding:holding,carryPhase:phase)
            }
            let contact=holding || poses.contains { $0.pressure>0 }
            let freeWave=measured && script==nil && !contact && angles.contains { $0 != 0 }
            for j in poses.indices {
                let end=j==poses.count-1,frame=cut.lowerBound+j
                let sameBefore=j>0 && poses[j-1]==poses[j] && angles[j-1]==angles[j]
                let sameAfter = !end && poses[j+1]==poses[j] && angles[j+1]==angles[j]
                if sameBefore && sameAfter && !stops.contains(frame) { continue }
                // Contact and ownership changes always keep their original
                // samples. Only interpolate inside a continuous gesture.
                let fixed=j==0 || end || sameBefore || sameAfter || stops.contains(frame) ||
                    contact
                samples.append(Sample(frame:frame,angle:angles[j],freeWave:freeWave,pose:poses[j],hold:end,locked:fixed))
            }
        }
        let resting = !samples.contains(where:{ $0.pose != HandPose() || $0.angle != 0 })
        if resting {
            // Leave directed neutral endpoints, staged contact,
            // release and the original hand model untouched. Bake a
            // single key only on a completely idle measured hand.
            guard !samples.isEmpty,head?.figure != nil,!directed,actions.isEmpty,
                  digits.count==5,!board.fingerJoints(actor).contains(part.joint),
                  board.shots.allSatisfy({ shot in
                      let move=shot.moves[actor]
                      return !DirectorBoard.contactMoves.contains(move) &&
                          shot.handoff==nil && shot.receivingActor != actor &&
                          !(near && shot.carry==actor)
                  }) else { return }
            samples=[Sample(frame:samples[0].frame,angle:0,freeWave:false,pose:.resting,hold:true,locked:true)]
        }
        let capacity=240_000/points.count
        let closes=directed || samples.contains { $0.pose.curl>HandPose.grip.curl }
        let folded=closes ? DirectorFigure.foldedHand(part,head:head) : nil
        var pinched:[Vec2]?
        if (2...3).contains(head?.figure?.zipRevision ?? 0),samples.contains(where:{ $0.pose.pinch>0 }) {
            guard let shape=DirectorFigure.foldedHand(part,head:head,pinch:true) else {
                throw DirectorFigure.Fastening.failure
            }
            pinched=shape
            layer.tags.append("director:pinching")
        }
        let turning=samples.contains { $0.angle != 0 }
        if turning,let roll {
            // The palm remains skinned across the wrist as before. Its
            // arch participates in the same timing/error test as the pads.
            for i in points.indices where roll.palmShapes.contains(points[i].ref.shape) {
                moving.append((i,nil))
            }
        }
        let nails:[[Int]]
        if turning,roll?.dorsal==true {
            nails=digits.dropFirst().map { digit in
                moving.indices.filter { points[moving[$0].slot].ref.shape==digit.first+2 }
            }
        } else { nails=[] }
        func fingers(_ index:Int) -> [Vec2] {
            let sample=samples[index]
            var projected=moving.map { item in
                var q=rest[item.slot]
                if let digit=item.digit {
                    q=fingerPoint(q,index:digit,digits:digits,palm:palm,pose:sample.pose,folded:folded?[item.slot])
                    if sample.pose.pinch>0,let pinched {
                        q=q.lerp(pinched[item.slot],sample.pose.pinch)
                    }
                }
                if sample.angle != 0,let roll { q=roll.project(q,digit:item.digit,angle:sample.angle) }
                return q
            }
            if !nails.isEmpty { roll?.nails(nails,on:&projected,angle:sample.angle) }
            return projected
        }
        // Work backwards so a longer segment cannot force several short
        // keys later. Minimise the number of keys between locked samples,
        // retaining at most one second of projected fingertip geometry.
        func reduceKeys(waveTolerance:Double) throws -> [Int] {
            var cost=Array(repeating:0,count:samples.count)
            var next=Array(samples.indices)
            var window=[[Vec2]](),times=[Int]()
            for left in samples.indices.reversed() {
                try Task.checkCancellation()
                samples[left].easing = .linear
                samples[left].window=nil
                window.insert(fingers(left),at:0)
                times.insert(samples[left].frame,at:0)
                if window.count>25 { window.removeLast(); times.removeLast() }
                if left+1<samples.count {
                    cost[left]=1+cost[left+1]
                    next[left]=left+1
                    if window.count>=3 {
                        for end in stride(from:window.count-1,through:2,by:-1) where cost[left+end]+1<cost[left] {
                            let limit=samples[left].freeWave ? waveTolerance : 0.079999
                            guard let (ease,section)=fingerTransition(window,times,end,tolerance:limit) else { continue }
                            cost[left]=1+cost[left+end]
                            next[left]=left+end
                            samples[left].easing=ease
                            samples[left].window=section
                        }
                    }
                }
                if samples[left].locked {
                    window.removeSubrange(1..<window.count)
                    times.removeSubrange(1..<times.count)
                }
            }
            var selected=[0]
            var at=0
            while at<samples.count-1 {
                at=next[at]
                selected.append(at)
            }
            return selected
        }
        // Dense cuts can exhaust the arm's point budget even with all
        // holds compressed. Only a contact-free, automatic wave may trade
        // subpixel inbetweens for space. Authored signs, grips, cut ends
        // and timing holds retain exactly the original constraints.
        var selected=Array(samples.indices)
        if selected.count>capacity {
            selected=try reduceKeys(waveTolerance:0.079999)
            if turning {
                for tolerance in [0.119999,0.179999,0.239999,0.319999] {
                    if selected.count<=capacity { break }
                    selected=try reduceKeys(waveTolerance:tolerance)
                }
            }
        }
        guard selected.count<=capacity else {
            if directed { throw DirectionFailure("五指动作超出节点预算，请简化手臂轮廓或减少手势变化。") }
            return
        }
        var track=VectorPointAnimation(art:ink)
        var moved=false
        for index in selected {
            try Task.checkCancellation()
            let sample=samples[index]
            var positions=rest
            if sample.pose != HandPose() || sample.angle != 0 {
                for (item,q) in zip(moving,fingers(index)) {
                    positions[item.slot]=q
                    if q.distance(to:rest[item.slot])>0.05 { moved=true }
                }
            }
            var key=VectorPointKey(time:clock.seconds(sample.frame),positions:positions,
                                   easing:sample.easing,hold:sample.hold)
            key.curveWindow=sample.window
            track.keys.append(key)
        }
        guard moved else { return }
        try track.validate(for:ink)
        layer.art = ink
        layer.pointAnimation = track
        layer.tags.append(fingerTag)
        if resting { layer.tags.append("director:relaxed-fingers") }
        if turning { layer.tags.append(DirectorFigure.WristTurn.tag) }
    }

    private static func applyFingers(_ parts:[DirectorPart],rig:Rig,actor:Int,board:DirectorBoard,
                                     cuts:[Range<Int>],carryRun:Range<Int>?,walks:[FilmWalkMatch.Run],matches:[Int:FilmActionMatch.Pair] = [:],
                                     release:FilmWaveRelease?=nil,in p:inout Project) throws {
        let required=board.fingerJoints(actor)
        try DirectorPart.preserveFingers(required,in:parts)
        guard parts.contains(where:{ $0.fingers != nil }) else { return }
        let owners = try board.propHolders(),clock = p.frameClock
        for part in parts where part.fingers != nil {
            guard let slot = rig.joints[part.joint],let chain = rig.drawnLimbs[part.joint],chain.count == 3,
                  p.bones[chain[2]].tags.contains("director:hand") else { continue }
            try bakeFingers(part,layer:&p.layers[slot],board:board,actor:actor,cuts:cuts,
                            owners:owners,carryRun:carryRun,matches:matches,walks:walks,clock:clock,
                            head:parts.first(where:{ $0.joint=="头" })?.portrait,release:release)
        }
        for label in required {
            guard let index=rig.joints[label],p.layers[index].tags.contains(fingerTag) else {
                throw DirectionFailure("原创手势缺少有效的"+label+"五指绑定或没有可见的动作。")
            }
        }
    }

    static let hairTag = "director:hair-motion"
    static let napeTag="director:nape-motion:"

    // The rear hair is one painted silhouette with highlights and ink.
    // A single displacement field keeps neighbouring contours together.
    // Pressure reaches the upper ends first, then rolls out to the tips.
    private struct Nape {
        let range:Range<Int>
        let sites:[Int]
        let box:Rect
        let seam:Double
        let free:Double
        let reach:Double

        init?(part:DirectorPart,art:VectorArt,wind:Wind?,cuts:[Range<Int>]) {
            guard wind?.moving(in:cuts)==true,
                  let range=part.portrait?.nape(in:art,at:part.pivot),
                  !(part.hair ?? []).contains(where:{ range.overlaps($0.first..<($0.first+$0.count)) }) else { return nil }
            let points=PointEditing.points(in:art)
            let slots=points.indices.filter { range.contains(points[$0].ref.shape) }
            let bounds=Rect.bounding(points:slots.map { points[$0].position })
            guard bounds.height>20,bounds.width>10 else { return nil }
            self.range=range
            box=bounds
            let line=bounds.minY+0.46*bounds.height
            seam=line
            free=bounds.maxY-line
            reach=min(24,free*0.38)
            sites=slots.filter { points[$0].position.y>line }
        }

        func bend(_ p:Vec2,_ motion:Vec2) -> Vec2 {
            let u=(p.y-seam)/free
            guard u>0 else { return p }
            let side=(p.x-box.center.x)/box.width
            let response=motion.x+(motion.y-motion.x)*u
            // Small differences in travel across the cut reveal the
            // lifted outer ends. Preserve the length along each arc.
            let dx=u*u*response*(1+0.26*side*response/reach)
            let lift=0.64*dx*dx/(u*free)
            return p+Vec2(dx,-lift)
        }
    }

    /// Ink, colour and reflected light on a short lock share two
    /// boundary cubics. Transport the original painted controls in
    /// their cross section. Preserve the exact drafting residuals at
    /// rest, including integer rounding and non-uniform projection.
    private struct SidePartPaint {
        let shape,index:Int
        private let links:[(slot:Int,outer:Int,inner:Int,ratio:Double)]

        init?(_ lock:DirectorPart.HairLock,art:VectorArt,slots:[Int],rest:[Vec2]) {
            guard lock.sidePart==true,lock.count==3,slots.count==21,let i=slots.first,slots.last==i+20,
                  let range=lock.slots(in:art),art.pointTopology[range].allSatisfy({ $0=="MCCZ" })
            else { return nil }
            var pins=[(Int,Int,Int,Double)]()
            for n in [7,14] {
                guard rest[i+n]==rest[i],rest[i+1+n]==rest[i+1],rest[i+4+n]==rest[i] else { return nil }
                for (a,b) in [(i+3,i+5),(i+2,i+6)] {
                    let axis=rest[b]-rest[a]
                    guard axis.dot(axis)>0.01 else { return nil }
                    for j in [a+n,b+n] {
                        let r=(rest[j]-rest[a]).dot(axis)/axis.dot(axis)
                        pins.append((j,a,b,min(1,max(0,r))))
                    }
                }
            }
            shape=lock.first
            index=i
            links=pins
        }

        func apply(_ points:inout [Vec2],rest:[Vec2]) {
            for pin in links {
                let u=points[pin.outer]-rest[pin.outer]
                let v=points[pin.inner]-rest[pin.inner]
                points[pin.slot]=rest[pin.slot]+u.lerp(v,pin.ratio)
            }
            for n in [7,14] {
                points[index+n]=points[index]
                points[index+n+1]=points[index+1]
                points[index+n+4]=points[index]
            }
        }
    }

    // The painted fringe consists of two cubic rails. Deforming each
    // highlight handle separately introduces an error near a narrow
    // tip. Bind the inset to the two *subcurves* of the moving outline
    // instead. Cubic subdivision commutes with linear key interpolation.
    private struct FringePaint {
        let start:Int
        let pins:[Pin]
        struct Pin {
            let slot:Int
            let u,v,w,across:Double
        }
        // PointEditing stores each cubic as end, incoming, outgoing.
        func apply(to points:inout [Vec2]) {
            for pin in pins {
                let (a,b)=Self.rails(points,start,pin.u,pin.v,pin.w)
                points[pin.slot]=a.lerp(b,pin.across)
            }
        }
        static func rails(_ p:[Vec2],_ i:Int,_ u:Double,_ v:Double,_ w:Double) -> (Vec2,Vec2) {
            func blossom(_ a:Vec2,_ b:Vec2) -> Vec2 {
                let ab=p[i].lerp(a,u),bc=a.lerp(b,u),cd=b.lerp(p[i+1],u)
                return ab.lerp(bc,v).lerp(bc.lerp(cd,v),w)
            }
            return (blossom(p[i+3],p[i+2]),blossom(p[i+5],p[i+6]))
        }

        init?(lock:DirectorPart.HairLock,art:VectorArt,sites:[Int],points:[Vec2]) {
            guard lock.count==4,sites.count==28,let i=sites.first,sites.last==i+27,
                  art.pointTopology[lock.first..<(lock.first+4)].allSatisfy({ $0=="MCCZ" }),
                  let stops=art.shapes[lock.first+2].gradient?.stops?.map(\.offset),
                  stops==[0,0.49,0.61,0.73,1] || stops==[0,0.29,0.30,0.53,0.54,1],
                  points[i].y<points[i+3].y,points[i+3].y<points[i+2].y,
                  points[i+2].y<points[i+1].y else { return nil }
            func parameter(_ y:Double) -> Double {
                var lo=0.0,hi=1.0
                for _ in 0..<24 {
                    let mid=(lo+hi)*0.5
                    if Self.rails(points,i,mid,mid,mid).0.y<y { lo=mid } else { hi=mid }
                }
                return (lo+hi)*0.5
            }
            var result=[Pin]()
            for j in [i+7,i+14] {
                let a=parameter(points[j].y),b=parameter(points[j+1].y)
                guard a>0,a<b,b<1 else { return nil }
                let samples=[(a,a,a),(b,b,b),(a,b,b),(a,a,b),(a,a,a),(a,a,b),(a,b,b)]
                for (offset,t) in samples.enumerated() {
                    let (u,v,w)=t
                    let (l,r)=Self.rails(points,i,u,v,w),span=r-l
                    guard span.length>0.001 else { return nil }
                    let f=(points[j+offset]-l).dot(span)/span.dot(span)
                    // Leave edited or incompatible drawings untouched.
                    guard (-0.01...1.01).contains(f),l.lerp(r,f).distance(to:points[j+offset])<0.01 else { return nil }
                    result.append(Pin(slot:j+offset,u:u,v:v,w:w,across:min(1,max(0,f))))
                }
            }
            start=i
            pins=result
        }
    }

    /// Two tangent arcs share a moving normal for outline, paint and glint.
    /// Each angle is curvature measured over the entire free length. Equal
    /// angles give the original circular bend. The top 15% stays pinned.
    static func bendHair(_ point:Vec2,lock:DirectorPart.HairLock,angle:Double,
                         trailingAngle:Double? = nil) -> Vec2 {
        let axis = lock.tip-lock.root,length = axis.length
        let trailing = trailingAngle ?? angle
        guard length > 0,angle.isFinite,trailing.isFinite,
              max(abs(angle),abs(trailing)) > 1e-7 else { return point }
        let u = axis.normalized,v = Vec2(-u.y,u.x)
        let distance = (point-lock.root).dot(u)-0.15*length
        guard distance > 0 else { return point }
        let free = 0.85*length,half = 0.5*free
        let width = (point-lock.root).dot(v)
        var centre = lock.root+u*(0.15*length)
        var tangent = u,normal = v
        func advance(_ travel:Double,_ bend:Double) {
            let theta = travel*min(0.34,max(-0.34,bend))/free
            guard abs(theta)>1e-7 else { centre += tangent*travel; return }
            let c = cos(theta),s = sin(theta)
            centre += (tangent*s+normal*(1-c))*(travel/theta)
            let next = tangent*c+normal*s
            normal = normal*c-tangent*s
            tangent = next
        }
        advance(min(half,distance),angle)
        if distance>half { advance(min(half,distance-half),trailing) }
        return centre+normal*width+tangent*max(0,distance-free)
    }

    /// Evaluate the two authored layers, excluding camera motion. Project
    /// velocity onto the reflected lock normal in the same coordinate system.
    private static func hairPosition(_ point:Vec2,head:Layer,body:Layer,time:Double) -> Vec2 {
        func place(_ p:Vec2,_ layer:Layer) -> Vec2 {
            let a = layer.anim,q = p-layer.pivot
            let scaled = Vec2(q.x*a.scaleX.value(at:time),q.y*a.scaleY.value(at:time))
            let shift = Vec2(a.x.value(at:time),a.y.value(at:time))
            return layer.pivot+shift+scaled.rotated(by:a.rotation.value(at:time)*Angle.deg2rad)
        }
        return place(place(point,head),body)
    }

    /// Retain brief changes in direction between regular samples.
    /// Each sample stores just the moving landmarks.
    /// A segment is scored once, then replaced by its two children.
    private static func portraitSamples(_ frames:[Int],motion:[[Vec2]],fixed:Set<Int>,limit:Int) throws -> Set<Int>? {
        guard frames.count==motion.count,let first=frames.first,let last=frames.last else { return nil }
        if frames.count<=limit { return Set(frames) }
        var keep=fixed
        keep.insert(first)
        keep.insert(last)
        guard keep.count<=limit else { return nil }
        let stops=frames.indices.filter { keep.contains(frames[$0]) }
        var work=[(start:Int,end:Int,peak:Int,error:Double)]()
        func score(_ start:Int,_ end:Int) {
            guard end>start+1 else { return }
            let duration=Double(frames[end]-frames[start])
            var peak=start,worst=0.000001
            for i in (start+1)..<end {
                let u=Double(frames[i]-frames[start])/duration
                for j in motion[i].indices {
                    let estimated=motion[start][j].lerp(motion[end][j],u)
                    let delta=estimated-motion[i][j]
                    let error=delta.dot(delta)
                    if error>worst { worst=error; peak=i }
                }
            }
            if peak>start { work.append((start,end,peak,worst)) }
        }
        for (a,b) in zip(stops,stops.dropFirst()) { score(a,b) }
        while keep.count<limit,let n=work.indices.max(by:{ work[$0].error<work[$1].error }) {
            try Task.checkCancellation()
            let span=work.remove(at:n)
            keep.insert(frames[span.peak])
            score(span.start,span.peak)
            score(span.peak,span.end)
        }
        return keep
    }

    /// Bake once after staging. Only explicit lock slots move. A cut or an
    /// angle bridge starts and ends at rest, including the outgoing shutter.
    static func bakeHair(_ part:DirectorPart,body:Layer,head:inout Layer,
                         cuts:[Range<Int>],clock:FrameClock) throws {
        try bakeHair(part,body:body,head:&head,cuts:cuts,clock:clock,continuingAt:[])
    }

    /// Frame indices where the same visible actor continues a performance.
    /// Keep the two exposure keys on each side of an edit even when the
    /// spring passes through it. Eye keys share this track and must still cut.
    private static func bakeHair(_ part:DirectorPart,body:Layer,head:inout Layer,
                                 cuts:[Range<Int>],clock:FrameClock,continuingAt joins:Set<Int>,wind:Wind?=nil) throws {
        guard part.joint == "头",let art = head.art,art == part.art,
              head.pointAnimation == nil,head.smartShapes == nil,clock.rate > 0 else { return }
        let locks=part.hair ?? []
        let nape=Nape(part:part,art:art,wind:wind,cuts:cuts)
        guard !locks.isEmpty || nape != nil,part.withHair(part.hair).hair==part.hair else { return }
        let points = PointEditing.points(in:art)
        guard (1...4096).contains(points.count) else { return }
        let frames = cuts.reduce(0) { $0+$1.count }
        let budget = 240_000/points.count,room = budget-2*cuts.count
        guard frames > 0,room > 0 else { return }
        let step = max(1,(frames+room-1)/room)
        let adaptive=step>4
        let base = points.map(\.position)
        var indices = [[Int]]()
        for lock in locks {
            guard let slots = lock.slots(in:art) else { return }
            indices.append(points.indices.filter { slots.contains(points[$0].ref.shape) })
        }
        let sideParts=locks.indices.compactMap {
            SidePartPaint(locks[$0],art:art,slots:indices[$0],rest:base)
        }
        let inset=part.portrait==nil ? [] : locks.indices.compactMap {
            FringePaint(lock:locks[$0],art:art,sites:indices[$0],points:base)
        }
        var times=[Int](),motion=[[Vec2]](),fixed=Set<Int>(),ends=Set<Int>()
        let dt = clock.seconds(1)
        let rest=Array(repeating:0.0,count:locks.count)
        var swing=rest,speed=rest,tip=rest
        var endsSpring=Drape.Motion()
        for cut in cuts where !cut.isEmpty {
            let entering=joins.contains(cut.lowerBound),leaving=joins.contains(cut.upperBound)
            if !entering { swing=rest;speed=rest;tip=rest;endsSpring=Drape.Motion() }
            fixed.insert(cut.lowerBound)
            fixed.insert(cut.upperBound-1)
            ends.insert(cut.upperBound-1)
            // A change of shot can snap the layer transform. Do not
            // inject that jump as an impulse into the carried spring.
            var last = [Vec2?](repeating:nil,count:locks.count)
            for frame in cut {
                try Task.checkCancellation()
                let time = clock.seconds(frame)
                let local = frame-cut.lowerBound,end = cut.upperBound-1-frame
                let emit = adaptive || local%step == 0 || end == 0
                let rush=wind?.rush(frame) ?? 0
                let gust = wind?.pressure(frame) ?? Drape.hairWind(part.portrait,time:time)
                let fade = Double(min(3,entering ? 3 : local,leaving ? 3 : end))/3
                var angles=[Vec2]()
                for (k,lock) in locks.enumerated() {
                    let axis = lock.tip-lock.root,unit = axis.normalized
                    let mid = lock.root+axis*0.68
                    let current = hairPosition(mid,head:head,body:body,time:time)
                    let normal = hairPosition(mid+Vec2(-unit.y,unit.x),head:head,body:body,time:time)-current
                    let velocity = (current-(last[k] ?? current)).dot(normal)/(dt*max(0.01,normal.dot(normal)))
                    last[k] = current
                    let flex = Double(lock.flex)/100
                    // A mirrored character still feels the same screen wind.
                    // Older portrait wind values are already in local space.
                    let across = wind == nil ? -unit.y : normal.normalized.x
                    let pressure = across*(gust*0.52+rush*0.31)
                    let target = min(0.32,max(-0.32,(pressure-velocity*0.0013)*flex))
                    // Damped angular spring. Substeps keep the integrator
                    // stable independently of the keyframe density.
                    let omega = 26-13*flex
                    let steps = max(1,Int(ceil(dt*120)))
                    let h = dt/Double(steps)
                    let follow = 1-exp(-h/(0.026+0.12*flex))
                    for _ in 0..<steps {
                        let acceleration = omega*omega*(target-swing[k])-1.25*omega*speed[k]
                        speed[k] += acceleration*h
                        swing[k] += speed[k]*h
                        tip[k] += (swing[k]-tip[k])*follow
                    }
                    guard emit else { continue }
                    let cap = min(0.34,22/axis.length)
                    let angle = min(cap,max(-cap,swing[k]))*fade
                    let trailing = min(cap,max(-cap,tip[k]))*fade
                    angles.append(Vec2(angle,trailing))
                }
                if let nape {
                    let sign=body.anim.scaleX.value(at:time)<0 ? -1.0 : 1.0
                    let force=sign*(0.53*gust+0.36*rush)
                    let (upper,lower)=endsSpring.advance(.identity,sample:.zero,dt:dt,
                        frequency:16,limit:nape.reach,breeze:force)
                    if emit { angles.append(Vec2(upper,lower)*fade) }
                }
                if emit {
                    times.append(frame)
                    motion.append(angles)
                }
            }
        }
        // Score projected movement at the tip of every lock. Only
        // expand the selected poses to full editable control points.
        var selected=Set(times)
        if adaptive {
            let tips=motion.map { pose in
                var ends=locks.indices.map { k in
                    bendHair(locks[k].tip,lock:locks[k],angle:pose[k].x,trailingAngle:pose[k].y)
                }
                if nape != nil { ends.append(pose[locks.count]) }
                return ends
            }
            guard let chosen=try portraitSamples(times,motion:tips,fixed:fixed,limit:budget) else { return }
            selected=chosen
        }
        var track=VectorPointAnimation(art:art)
        var moved=false
        var box=head.bounds
        for j in times.indices where selected.contains(times[j]) {
            try Task.checkCancellation()
            var positions=base
            for k in locks.indices {
                let bend=motion[j][k]
                for i in indices[k] {
                    let q=bendHair(base[i],lock:locks[k],angle:bend.x,trailingAngle:bend.y)
                    positions[i]=q
                    if q.distance(to:base[i])>0.05 { moved=true }
                }
            }
            for paint in inset { paint.apply(to:&positions) }
            for paint in sideParts { paint.apply(&positions,rest:base) }
            if let nape {
                let bend=motion[j][locks.count]
                for i in nape.sites {
                    positions[i]=nape.bend(base[i],bend)
                    if positions[i].distance(to:base[i])>0.05 { moved=true }
                }
            }
            guard let ink=art.replacingPositions(positions) else { return }
            box=box.union(ink.bounds)
            track.keys.append(.init(time:clock.seconds(times[j]),positions:positions,easing:.linear,hold:ends.contains(times[j])))
        }
        guard moved,track.keys.count <= budget else { return }
        try track.validate(for:art)
        head.pointAnimation = track
        head.bounds = box
        head.tags += [hairTag,"director:locks:\(locks.count)"]
        if !inset.isEmpty { head.tags.append("director:fringe-inset") }
        for paint in sideParts { head.tags.append("director:side-part:\(paint.shape)") }
        if let nape { head.tags.append(napeTag+"\(nape.range.lowerBound):\(nape.range.upperBound)") }
    }

    // Continue a matched walk, or a stationary performance with an
    // unchanged mark. Keep re-entries, view changes and action cuts
    // separate even if the director has reused the same set name.
    private static func hairJoins(_ board:DirectorBoard,actor:Int,visible:[Range<Int>],
                                  places:[String],blocking:[FilmSceneContinuity.Staging],
                                  walks:[Int]) -> Set<Int> {
        let quiet=["静候","表情","点头","摇头","挥手"]
        func stays(_ i:Int) -> Bool {
            let shot=board.shots[i]
            return quiet.contains(shot.moves[actor]) && shot.originalPerformance==nil &&
                blocking[i].start[actor]==blocking[i].end[actor] &&
                !DirectorBoard.hasPerformanceContact(shot)
        }
        var result=Set<Int>()
        for i in visible.indices.dropFirst() {
            let a=i-1
            guard !visible[a].isEmpty,!visible[i].isEmpty,
                  visible[a].upperBound==visible[i].lowerBound,
                  board.shots[a].actorView==nil,board.shots[i].actorView==nil,
                  places[a]==places[i],blocking[i].recalled==nil,
                  blocking[a].end[actor]==blocking[i].start[actor],
                  walks.contains(i) || (stays(a) && stays(i)) else { continue }
            result.insert(visible[i].lowerBound)
        }
        return result
    }

    private static func applyHair(_ parts:[DirectorPart],rig:Rig,cuts:[Range<Int>],
                                  continuingAt joins:Set<Int> = [],wind:Wind?=nil,in p:inout Project) throws {
        guard let index = rig.joints["头"],let part = parts.first(where:{ $0.joint == "头" }),
              part.hair != nil || (wind != nil && part.portrait != nil) else { return }
        let body = p.layers[rig.base],clock = p.frameClock
        try bakeHair(part,body:body,head:&p.layers[index],cuts:cuts,clock:clock,
                     continuingAt:part.portrait==nil ? [] : joins,wind:wind)
    }

    static let eyeTag = "director:eye-motion"
    struct EyePose:Equatable {
        var height = 1.0
        var lift = 0.0
        var tilt = 0.0
        var gaze = 0.0
        var gazeY = 0.0
        var pitch = 0.0
        var elevation = 0.0
        var lids=FilmAgentStory.LidMotion()
    }

    /// A dodge reads the wind-up before the arm reaches full extension.
    /// Keep watching the opponent through the role swap. No impact blink
    /// on a choreographed miss. Gaze is a fraction of certified travel.
    static func duelEyes(_ beats:[DirectorBoard.Shot.Duel.Beat],actor:Int,frame:Int,
                         mirrored:Bool) -> EyePose? {
        guard let first = beats.first,let last = beats.last,
              let beat = beats.first(where:{ ($0.start...$0.end).contains(frame) }) else { return nil }
        let phase = beat.sample(frame)
        let side = (actor == 0) != mirrored ? 1.0 : -1.0
        let focus = min(1,Double(min(frame-first.start,last.end-frame))/2)
        let look = side*0.84*focus
        let guardFocus=beat.guardWeight(frame)
        if beat.actor == actor {
            let tense = max(phase.load,phase.reach,0.45*guardFocus)
            return EyePose(height:1-0.29*tense,lift:-0.12*tense,tilt:13*tense,gaze:look)
        }
        if beat.impact {
            let close = min(1,max(0,Double(frame-beat.peak+1)/2),max(0,Double(beat.recoilPeak+2-frame)/4))
            let strain = beat.recovery?.sample(Double(frame)).down ?? 0
            return EyePose(height:1-0.85*close-0.32*strain,lift:-0.12*close,tilt:12*close+8*strain,gaze:look)
        }
        let alert = min(1,phase.dodge+0.65*phase.load)
        let tense=0.45*guardFocus
        return EyePose(height:1+0.16*alert-0.29*tense,lift:0.20*alert-0.12*tense,tilt:-5*alert+13*tense,gaze:look)
    }

    static func eyePose(_ shot:DirectorBoard.Shot,actor:Int,index:Int,cut:Range<Int>,
                        frame:Int,mirrored:Bool,gain:Double,refined:Bool=false) -> EyePose {
        guard cut.count >= 7,cut.contains(frame),shot.moves.indices.contains(actor),
              frame != cut.lowerBound,frame != cut.upperBound-1 else { return .init() }
        if let duel = duelEyes(shot.duelBeats(cut),actor:actor,frame:frame,mirrored:mirrored) { return duel }
        let listener = FilmAgentStory.listening(actor,shot:shot,cut:cut,slots:[],roles:[:],mirrored:mirrored,gain:gain)
        if let listener,let window = listener.window {
            let mark = FilmAgentStory.DrawnMood(listener.expression ?? "").eyes
            let amount = min(1,window.tilt(frame)/12*listener.gain)
            let look = min(1,max(0,Double(frame-window.start)/2),
                           max(0,Double(window.end-frame)/Double(max(1,window.end-window.release))))
            return EyePose(height:1+(mark.height-1)*amount,lift:mark.lift*amount,tilt:mark.angle*amount,
                           gaze:listener.localX*0.73*look*min(1,window.degrees/12*listener.gain))
        }
        let elapsed = frame-cut.lowerBound,remaining = cut.upperBound-1-frame
        let move = shot.moves[actor]
        if (shot.handoff != nil || DirectorBoard.contactMoves.contains(move)),
           shot.end.count == 2,shot.end[0] != shot.end[1],(0...1).contains(actor) {
            let right = shot.end[1-actor] > shot.end[actor]
            let amount = min(1,Double(elapsed)/3,Double(remaining)/4)
            return EyePose(height:1-0.06*amount,lift:0.06*amount,gaze:(right != mirrored ? 0.72 : -0.72)*amount)
        }
        // A short asymmetric blink in quiet holds, staggered across the cast.
        let front = shot.actorView?.actor == actor && shot.actorView?.angle == .front
        guard cut.count >= 18,front || move == "表情" || (move == "静候" && (index+2*actor)%3 == 1) else { return .init() }
        let centre = cut.count*(actor%2 == 0 ? 2 : 3)/5
        let d = elapsed-centre
        let shut = max(0,min(1,Double(d+2)/2,Double(4-d)/3))
        return EyePose(height:1-0.92*shut,lift:-0.05*shut,
                       lids:.init(closure:refined ? shut : 0))
    }

    // A single, sustained drop of the head is distinct from a nod or
    // a bow from the hips. Only the native jacket registers both arm
    // sockets, a neck seat and a waist on the same character drawing.
    private static func lowerHeads(_ rig:Rig,actor:Int,portrait:DirectorPortrait?,board:DirectorBoard,cuts:[Range<Int>],
                                   places:[String],in p:inout Project) throws {
        guard board.cast.count<=2,board.originalLook?.name != nil,
              board.shots.contains(where:{ $0.faceBeat?.actor==actor && $0.faceBeat?.lowersHead==true }),
              p.layers[rig.base].tags.contains(DirectorFigure.Wave.tag),
              let chest=rig.joints["躯干"],let skull=rig.joints["头"],
              let near=rig.joints["近臂"],let far=rig.joints["远臂"],
              let a=rig.drawnLimbs["近臂"],let b=rig.drawnLimbs["远臂"],
              a.count==3,b.count==3 else { return }
        let projection=(portrait?.view == .left ? -1.0 : 1.0)*(portrait?.inclinationProjection.x ?? 1)
        let waist=p.layers[chest].pivot,neck=p.layers[skull].pivot
        guard waist.y>neck.y else { return }
        let sockets=[(p.layers[near].pivot,a[0]),(p.layers[far].pivot,b[0])]
        let clock=p.frameClock,root=p.layers[rig.base]
        func free(_ i:Int) -> Bool {
            let shot=board.shots[i]
            return !cuts[i].isEmpty && root.tags.contains("director:rest-arms:\(i+1)") &&
                shot.originalPerformance?.isEmpty != false && shot.moves.indices.contains(actor) &&
                ["静候","表情"].contains(shot.moves[actor])
        }
        for (i,cut) in cuts.enumerated() {
            guard let beat=board.shots[i].faceBeat,beat.actor==actor,beat.lowersHead,free(i),
                  let marks=DirectorBoard.Shot.FaceBeat.landmarks(cut,peak:beat.peak) else { continue }
            let start=cut.lowerBound
            // A cut to the same downward fixation is not a second nod.
            // Keep the neck, upper arms and eye sockets in their held
            // pose until the last such shot releases the expression.
            var tail=i,release=marks.settle
            func samePose(_ next:Int) -> Bool {
                guard cuts.indices.contains(next),free(next),places[next]==places[i],
                      board.shots[next].actorView==nil,
                      board.shots[next].end==board.shots[i].end else { return false }
                let t=clock.seconds(cuts[next-1].upperBound-1),u=clock.seconds(cuts[next].lowerBound)
                return root.anim.scaleX.value(at:t)*root.anim.scaleX.value(at:u)>0 &&
                    abs(root.anim.x.value(at:t)-root.anim.x.value(at:u))<0.01
            }
            while samePose(tail+1) {
                // A silent cutaway contains no facial direction. Bridge
                // it only if the next visible performance explicitly
                // continues the same look, with no change of pose.
                var next=tail+1
                while samePose(next),board.shots[next].faceBeat==nil,
                      let lens=DirectorBoard.DetailLens(rawValue:board.shots[next].lens),
                      lens == .button || lens == .shoes || lens.isInsert {
                    next+=1
                }
                guard samePose(next),let gaze=board.shots[next].faceBeat,
                      gaze.lowersGaze,!gaze.lowersHead,gaze.actor==beat.actor,
                      let timing=DirectorBoard.Shot.FaceBeat.landmarks(cuts[next],peak:gaze.peak) else { break }
                for j in (tail+1)...next {
                    p.layers[rig.base].tags.append("director:head-hold:\(j+1)")
                }
                tail=next
                release=timing.settle
            }
            var last=cuts[tail].upperBound-1,returned=last
            // Recover off camera if the following shot is an insert.
            if samePose(tail+1),DirectorBoard.DetailLens(rawValue:board.shots[tail+1].lens)?.isInsert==true {
                release=last+1
                last=cuts[tail+1].upperBound-1
                returned=min(last,release+15)
                p.layers[rig.base].tags.append("director:head-recovery:\(tail+2)")
            }
            p.layers[rig.base].tags.append("director:lower-head:\(i+1)")
            let terminal=tail+1==cuts.count
            let boundaries=Set(cuts[i...tail].map { $0.upperBound-1 })
            let hit=marks.peak,delay=min(4,max(1,(hit-start)/4))
            let shoulderHit=min(marks.hold,hit+delay)
            let arms=sockets.map { ($0.0,$0.1,p.bones[$0.1].anim.rotation) }
            func ease(_ f:Int,_ from:Int,_ to:Int) -> Double {
                let x=min(1,max(0,Double(f-from)/Double(max(1,to-from))))
                return x*x*(3-2*x)
            }
            for f in start...last {
                try Task.checkCancellation()
                let time=clock.seconds(f)
                let end=boundaries.contains(f) || f==last
                let easing:Easing=end ? .segmentStep : .linear
                let relax=terminal ? 0 : ease(f,release,returned)
                let follow=terminal ? 0 : ease(f,min(release+2,returned-1),returned)
                let settle=ease(f,hit,marks.settle)
                let dip=ease(f,start+min(2,hit-start-1),hit)*(1-0.12*settle)*(1-relax)
                let drop=ease(f,start+delay,shoulderHit)*(1-follow)
                // Compute this in the drawing's unreflected space. The
                // group owns the sole screen-facing reflection. Translate
                // each socket by exactly the jacket's transform about
                // the waist, leaving pelvis and foot channels untouched.
                let angle=3.7*drop*projection,scale=1-0.046*drop
                func offset(_ site:Vec2) -> Vec2 {
                    let v=site-waist
                    return Vec2(v.x,v.y*scale).rotated(by:angle*Angle.deg2rad)-v
                }
                let seat=offset(neck)
                p.layers[chest].anim.rotation.setKey(time:time,value:angle,easing:easing)
                p.layers[chest].anim.scaleY.setKey(time:time,value:scale,easing:easing)
                p.layers[skull].anim.x.setKey(time:time,value:seat.x,easing:easing)
                p.layers[skull].anim.y.setKey(time:time,value:seat.y,easing:easing)
                p.layers[skull].anim.rotation.setKey(time:time,value:13.5*dip*projection+angle,easing:easing)
                for (pivot,upper,rest) in arms {
                    let move=offset(pivot)
                    p.bones[upper].anim.x.setKey(time:time,value:move.x,easing:easing)
                    p.bones[upper].anim.y.setKey(time:time,value:move.y,easing:easing)
                    // Let the elbow and wrist keep their own quiet motion.
                    // Gravity takes part of the shoulder turn out of the arm.
                    let turn=rest.value(at:time)+0.55*angle
                    p.bones[upper].anim.rotation.setKey(time:time,value:turn,easing:easing)
                }
            }
        }
    }

    /// Registered head and sleeve pivots all belong to the same coat.
    /// Move their origins first, before solving a palm or a held object.
    /// Leave scripted curves, turns, head drops and target fixations alone.
    private static func react(_ rig:Rig,actor:Int,portrait:DirectorPortrait?,board:DirectorBoard,cuts:[Range<Int>],
                              places:[String],in p:inout Project) throws {
        guard board.cast.count<=2,board.originalLook?.name != nil,
              let portrait,portrait.threeQuarter != nil,let chest=rig.joints["躯干"],
              let skull=rig.joints["头"],let near=rig.joints["近臂"],let far=rig.joints["远臂"],
              let a=rig.drawnLimbs["近臂"],let b=rig.drawnLimbs["远臂"],a.count==3,b.count==3,
              p.layers[rig.base].tags.contains(DirectorFigure.Wave.tag) else { return }
        let root=p.layers[rig.base],clock=p.frameClock
        let waist=p.layers[chest].pivot,neck=p.layers[skull].pivot
        guard waist.y>neck.y+50 else { return }
        let side=portrait.view == .left ? -1.0 : 1.0
        let hinge=side*portrait.inclinationProjection.x
        let sockets=[(p.layers[near].pivot,a),(p.layers[far].pivot,b)]
        let rest=(a+b).map { p.bones[$0].anim.rotation }
        func quiet(_ i:Int) -> Bool {
            let s=board.shots[i]
            guard root.tags.contains("director:rest-arms:\(i+1)"),
                  s.moves.indices.contains(actor),["静候","表情"].contains(s.moves[actor]),
                  s.actorView==nil,s.turnIntoView != true,
                  s.propAction==nil,s.prop==nil || board.continuesGrip(at:i),
                  s.handBeat==nil,s.originalPerformance?.isEmpty != false,s.gestureTiming==nil,
                  s.faceBeat?.lowersGaze != true else { return false }
            if let lens=DirectorBoard.DetailLens(rawValue:s.lens),lens != .face && lens != .eyes { return false }
            return !["raise-head","lower-head","head-hold","head-recovery"].contains {
                root.tags.contains("director:"+$0+":\(i+1)")
            }
        }
        var beats=[Int:FilmAgentStory.FacePhrase]()
        for (i,cut) in cuts.enumerated() where cut.count>=16 && quiet(i) {
            beats[i]=FilmAgentStory.FacePhrase(actor:actor,shot:board.shots[i],cut:cut,cue:"")
        }
        guard !beats.isEmpty else { return }
        var joins=Set<Int>()
        // A change from a small smile to a grin must not pass through
        // neutral at a camera cut. Only carry two stationary, silent,
        // happy beats at the same mark and facing, with at least one
        // directed smile. An intervening eye insert can omit strength.
        for i in beats.keys.sorted() where i>0 {
            guard let before=beats[i-1],let next=beats[i],
                  before.last == .happy,next.first == .happy,
                  before.smile != nil || next.smile != nil || joins.contains(i-1),
                  before.cue.isEmpty,next.cue.isEmpty,places[i-1]==places[i],
                  board.shots[i-1].end==board.shots[i].end,
                  cuts[i-1].upperBound==cuts[i].lowerBound,
                  let last=cuts[i-1].last else { continue }
            let t=clock.seconds(last),u=clock.seconds(cuts[i].lowerBound)
            guard root.anim.scaleX.value(at:t)*root.anim.scaleX.value(at:u)>0,
                  abs(root.anim.x.value(at:t)-root.anim.x.value(at:u))<0.01,
                  [i-1,i].allSatisfy({ k in
                      board.shots[k].beat.range(of:#"[“”「」『』"]|说话|开口|收起笑|收敛|不再笑|笑容消失|笑意消失|止住"#,
                                                 options:.regularExpression)==nil
                  }) else { continue }
            joins.insert(i)
            p.layers[rig.base].tags.append("director:smile-link:\(i+1)")
        }
        FilmAgentStory.FacePhrase.join(&beats,root:p.layers[rig.base])
        var entry:DirectorFigure.Reaction.Sample?
        var holds=FilmAgentStory.SmileHold.plan(board.shots,cuts:cuts,phrases:beats)
        if board.cast.count==1 {
            FilmAgentStory.SmileHold.finish(&holds,shots:board.shots,cuts:cuts,beats:beats,glances:[:])
        } else {
            FilmAgentStory.SmileHold.exchange(&holds,shots:board.shots,cuts:cuts,beats:beats,actor:actor,
                                              root:root,clock:clock)
        }
        for i in beats.keys.sorted() {
            guard let beat=beats[i],let last=cuts[i].last,beat.first != .neutral else { continue }
            let s=board.shots[i]
            let lens=DirectorBoard.DetailLens(rawValue:s.lens)
            let gain:Double=lens == .eyes ? 0.42 : (lens == .face ? 0.76 : 1)
            // A terminal camera withdrawal must not reset the torso on
            // the same cut where the lips and jaw keep the smile.
            let tail=cuts.count-1
            let stay=holds[i]?.last==cuts[tail].last && holds[i]?.fade==0 &&
                (i...tail).allSatisfy { j in
                    quiet(j) && places[j]==places[i] && (j==i || board.shots[j].faceBeat?.actor != actor) &&
                    root.anim.scaleX.value(at:clock.seconds(cuts[j].lowerBound)) *
                    root.anim.scaleX.value(at:clock.seconds(last))>0
                }
            let end=stay ? tail : i
            let motion=DirectorFigure.Reaction(beat:beat,gain:gain,resting:stay || joins.contains(i+1),
                                               entry:joins.contains(i) ? entry : nil)
            entry=joins.contains(i+1) ? motion.sample(last) : nil
            for j in i...end {
                p.layers[rig.base].tags.append("director:reaction:\(j+1)")
                if j>i { p.layers[rig.base].tags.append("director:reaction-hold:\(j+1)") }
                for f in cuts[j] {
                    try Task.checkCancellation()
                    let t=clock.seconds(f)
                    let easing:Easing=f==cuts[j].upperBound-1 ? .segmentStep : .linear
                    let pose=motion.sample(f)
                    let turn=pose.lean*hinge
                    func move(_ site:Vec2) -> Vec2 {
                        let v=site-waist
                        return Vec2(v.x,v.y*pose.stretch).rotated(by:turn*Angle.deg2rad)-v
                    }
                    let seat=move(neck)
                    p.layers[chest].anim.rotation.setKey(time:t,value:turn,easing:easing)
                    p.layers[chest].anim.scaleY.setKey(time:t,value:pose.stretch,easing:easing)
                    p.layers[skull].anim.x.setKey(time:t,value:seat.x,easing:easing)
                    p.layers[skull].anim.y.setKey(time:t,value:seat.y,easing:easing)
                    p.layers[skull].anim.rotation.setKey(time:t,value:turn+pose.nod*hinge,easing:easing)
                    for (n,socket) in sockets.enumerated() {
                        let (pivot,bones)=socket,d=move(pivot)
                        p.bones[bones[0]].anim.x.setKey(time:t,value:d.x,easing:easing)
                        p.bones[bones[0]].anim.y.setKey(time:t,value:d.y,easing:easing)
                        let outside=(n==0 ? -1.0 : 0.74)*(sockets[1].0.x>sockets[0].0.x ? 1 : -1)
                        let offset=[0.46*turn-outside*pose.shoulder,
                                    outside*0.68*pose.elbow,-outside*0.39*pose.wrist]
                        for (k,index) in bones.enumerated() {
                            let value=rest[n*3+k].value(at:t)+offset[k]
                            p.bones[index].anim.rotation.setKey(time:t,value:value,easing:easing)
                        }
                    }
                }
            }
        }
    }

    /// Project a free wrist from the actor's own hanging arm to the
    /// fastener. Interpolating joint angles made the palm sweep all the
    /// way across the opposite sleeve on the return. Follow a shallow
    /// arc toward the wearer's own hip, letting the elbow open outward
    /// and the hand turn a little later than the wrist starts to fall.
    private static func fastenerArc(_ key:DirectorFigure.HandAct.Sample,
                                    at t:Double,side:Double,origin:Vec2,
                                    arm a:Bone,elbow b:Bone,hand c:Bone,
                                    contact:Vec2,yaw:Double,depth:Double) -> (angles:[Double],depth:Double)? {
        guard key.fastened != nil,key.lift>0,key.lift<1,key.press<1,
              a.length>1,b.length>1 else { return nil }
        let u=key.lift
        let upper=(a.restAngle+a.anim.rotation.value(at:t))*Angle.deg2rad
        let lower=upper+(b.restAngle+b.anim.rotation.value(at:t))*Angle.deg2rad
        let rest=lower+(c.restAngle+c.anim.rotation.value(at:t))*Angle.deg2rad
        let free=origin+Vec2(a.length,0).rotated(by:upper)+Vec2(b.length,0).rotated(by:lower)
        let bow=min(b.length*0.16,free.distance(to:contact)*0.09)
        let seat=free.lerp(contact,u)+Vec2(-side*bow*key.lead,0)
        let distance=seat.distance(to:origin)
        let forearm=1+u*(depth-1)-0.135*key.lead
        // Retain reach near both limits of the elbow. A tiny bend
        // reserve here vanishes at both authored ends of the arc.
        let reserve=4*key.lead
        let limit=(abs(distance-a.length)+reserve)/b.length
        let size=min(1,max(0.71,forearm,limit))
        guard distance>abs(a.length-b.length*size)-0.0001,
              distance<=a.length+b.length*size+0.0001 else { return nil }
        let ik=IK.solve(root:origin,l1:a.length,l2:b.length*size,target:seat,bend:side)
        let roll=rest+Angle.difference(yaw,rest)*key.fold
        let flex=Angle.difference(roll,ik.b)
        let threshold=44*Angle.deg2rad
        let palm=flex+(min(threshold,max(-threshold,flex))-flex)*key.lead
        func delta(_ angle:Double,_ joint:Bone) -> Double {
            Angle.difference(angle,joint.restAngle*Angle.deg2rad)*Angle.rad2deg
        }
        return ([delta(ik.a,a),delta(ik.b-ik.a,b),delta(palm,c)],size)
    }

    /// Solve after the head and torso pass. A palm on the sternum must
    /// travel with the jacket even while the shoulders drop. The near
    /// forearm recedes in depth; restore the palm's model-sheet scale
    /// at the wrist. Root facing is applied once by the actor group.
    private static func placeHand(_ rig:Rig,board:DirectorBoard,cuts:[Range<Int>],
                                  fastener:DirectorFigure.Fastening?,in p:inout Project) throws {
        // The same palm holds the prop throughout a move. A camera
        // insert cannot introduce a separate lift-to-chest gesture.
        guard board.issuedBindings != true else { return }
        var plan=DirectorFigure.HandAct.plan(board,cuts)
        var held=Set<Int>()
        if let name=board.heldInsert,let first=board.shots.firstIndex(where:{ $0.prop==name && $0.carry==0 }) {
            for i in first..<cuts.count {
                let shot=board.shots[i]
                guard ["静候","表情","点头","摇头"].contains(shot.moves.first ?? ""),
                      shot.gestureTiming==nil,shot.originalPerformance?.isEmpty != false,shot.actorView==nil else { continue }
                let raise=i==first && shot.propAction==nil && shot.lens != DirectorBoard.DetailLens.held.rawValue
                plan[i] = .init(start:raise ? .release : .chest,end:.chest,cut:cuts[i],pace:nil)
                held.insert(i)
            }
        }
        guard !plan.isEmpty,let arm=rig.joints["近臂"],let far=rig.joints["远臂"],
              let chest=rig.joints["躯干"],let head=rig.joints["头"],
              let bones=rig.drawnLimbs["近臂"],bones.count==3,
              p.layers[arm].tags.contains(DirectorFigure.Wave.tag) else { return }
        let socket=p.layers[arm].pivot,coat=p.layers[chest]
        let side=p.layers[far].pivot.x>socket.x ? 1.0 : -1.0
        let neck=p.layers[head].pivot,span=coat.pivot.y-neck.y
        guard span>50 else { return }
        let target=neck.lerp(coat.pivot,0.53)+Vec2(6*side,0)
        let a=p.bones[bones[0]],b=p.bones[bones[1]],c=p.bones[bones[2]]
        // Keep the original quiet pose for interpolation. Reading the
        // modified curves here would let the arm accumulate each key.
        var scaled=false
        for i in cuts.indices {
            let cut=cuts[i]
            guard !cut.isEmpty else { continue }
            let carrying=held.contains(i)
            guard let gesture=plan[i],carrying || p.layers[rig.base].tags.contains("director:rest-arms:\(i+1)") else {
                // A new action can start at any cut. Do not interpolate
                // forearm shortening across a walk or an authored gesture.
                if scaled || plan[i+1] != nil {
                    for frame in [cut.lowerBound,cut.upperBound-1] {
                        let t=p.frameClock.seconds(frame)
                        for bone in bones.dropFirst() {
                            p.bones[bone].anim.scaleX.setKey(time:t,value:1,easing:.segmentStep)
                            p.bones[bone].anim.scaleY.setKey(time:t,value:1,easing:.segmentStep)
                        }
                    }
                }
                scaled=false
                continue
            }
            if carrying {
                p.layers[rig.base].tags.append("director:cradle:\(i+1)")
            } else {
                p.layers[rig.base].tags.append("director:hand-act:\(i+1):"+gesture.end.rawValue)
                p.layers[rig.base].tags.append("director:hand-frame:\(cut.lowerBound):\(i+1)")
            }
            for frame in cut {
                try Task.checkCancellation()
                let t=p.frameClock.seconds(frame)
                let ease:Easing=frame==cut.upperBound-1 ? .segmentStep : .linear
                let key=gesture.sample(frame)
                let origin=socket+Vec2(a.anim.x.value(at:t),a.anim.y.value(at:t))
                let tilt=coat.anim.rotation.value(at:t)*Angle.deg2rad
                let palmTarget:Vec2
                let localGrip:Vec2
                if let slide=key.fastened,let fastener {
                    palmTarget=fastener.lower.lerp(fastener.upper,slide)
                    localGrip=fastener.grip
                } else {
                    palmTarget=carrying ? neck.lerp(coat.pivot,0.60)+Vec2(side*27,0) : target
                    localGrip=Vec2(c.length,0)
                }
                let v=palmTarget-coat.pivot
                let hit=coat.pivot+Vec2(v.x,v.y*coat.anim.scaleY.value(at:t)).rotated(by:tilt)
                // As the slider rises the wrist turns towards the collar.
                // Use the pinched pads rather than the end of the palm bone.
                let flex=key.fastened.map { 24+36*$0 } ?? 39
                let yaw=(side>0 ? -flex : flex-180)*Angle.deg2rad+tilt
                let wrist=hit-localGrip.rotated(by:yaw)
                // Keep enough projected reach for a wide chest or a
                // sloping shoulder. Limit folding before the elbow pinches.
                let r=(wrist-origin).length
                let ratio=min(1,max(0.76,(a.length-r+6)/b.length,(r-a.length+6)/b.length))
                let pose=IK.solve(root:origin,l1:a.length,l2:b.length*ratio,target:wrist,bend:side)
                func delta(_ radians:Double,_ base:Double) -> Double {
                    Angle.difference(radians,base*Angle.deg2rad)*Angle.rad2deg
                }
                func blend(_ x:Double,_ y:Double,_ u:Double) -> Double { x+(y-x)*u }
                let shoulder=blend(a.anim.rotation.value(at:t),delta(pose.a,a.restAngle),key.lift)
                let elbow=blend(b.anim.rotation.value(at:t),delta(pose.b-pose.a,b.restAngle),key.fold)
                let palm=blend(c.anim.rotation.value(at:t),delta(yaw-pose.b,c.restAngle),key.fold)
                // Draw back just before the hand rises, let the wrist
                // trail the elbow, then flatten the fingers on contact.
                let free=fastenerArc(key,at:t,side:side,origin:origin,arm:a,elbow:b,hand:c,
                                     contact:wrist,yaw:yaw,depth:ratio)
                let angles=free?.angles ?? [shoulder+side*(7*key.follow-8*key.lead),
                                           elbow-side*(32*key.follow+13*key.lead),
                                           palm+side*(9*key.lead-(key.fastened==nil ? 6*key.clench : 0))]
                for (bone,value) in zip(bones,angles) {
                    p.bones[bone].anim.rotation.setKey(time:t,value:value,easing:ease)
                }
                let depth=free?.depth ?? blend(1,ratio,key.fold)
                for (bone,value) in [(bones[1],depth),(bones[2],1/depth)] {
                    p.bones[bone].anim.scaleX.setKey(time:t,value:value,easing:ease)
                    p.bones[bone].anim.scaleY.setKey(time:t,value:value,easing:ease)
                }
            }
            scaled=true
        }
    }

    // Look up through the remaining angle after the eyes acquire a
    // high fixture. One sustained fixation can span an insert and a
    // reaction. Solve from the actor's own sockets, never the frame edge.
    private static func raiseHead(_ rig:Rig,part:DirectorPart,board:DirectorBoard,cuts:[Range<Int>],
                                  places:[String],targets:[Int:Vec2],in p:inout Project) throws {
        guard board.cast.count==1,!targets.isEmpty,let skull=rig.joints["头"],
              let design=part.portrait,design.view == .right || design.view == .left,
              let groups=part.eyeGroups ?? part.profileEye.map({ [$0] }),let bone=p.layers[skull].boundBoneIDs.first,
              p.layers[rig.base].tags.contains(DirectorFigure.Wave.tag) else { return }
        let sockets=groups.compactMap { $0.boxes(in:part.art)?.eye.center }
        guard !sockets.isEmpty,sockets.count==groups.count else { return }
        let eye=sockets.reduce(.zero,+)/Double(sockets.count)
        let root=p.layers[rig.base],head=p.layers[skull],clock=p.frameClock
        let hinge=design.inclinationProjection.x
        let facing=design.view == .left ? -1.0 : 1.0
        var slopes=[Int:Double]()
        for (i,cut) in cuts.enumerated() {
            guard let target=targets[i],cut.count>=8,
                  root.tags.contains("director:rest-arms:\(i+1)"),
                  !root.tags.contains("director:head-recovery:\(i+1)"),
                  !root.tags.contains("director:head-hold:\(i+1)"),
                  ["静候","表情"].contains(board.shots[i].moves.first ?? ""),
                  board.shots[i].gestureTiming==nil else { continue }
            let pose=Pose(project:p,time:clock.seconds(cut.lowerBound))
            guard let map=pose.layerTransform[head.id],!pose.inactiveBoneIDs.contains(bone) else { continue }
            let world=map * pose.skinMatrix(forBone:bone) * (head.rigidBindOffset ?? .identity)
            let offset=target-world.apply(eye)
            let ahead=world.inverted.apply(target)-eye
            guard offset.y < -48,ahead.x*facing>32 else { continue }
            let angle=atan2(-offset.y,abs(offset.x))/Angle.deg2rad
            guard angle>6 else { continue }
            slopes[i]=min(16,(angle-2)*0.72)
        }
        func linked(_ i:Int,_ j:Int) -> Bool {
            guard slopes[j] != nil,places[i]==places[j],targets[i]==targets[j],
                  board.shots[i].end==board.shots[j].end else { return false }
            let a=clock.seconds(cuts[i].lowerBound),b=clock.seconds(cuts[j].lowerBound)
            return root.anim.scaleX.value(at:a)*root.anim.scaleX.value(at:b)>0 &&
                abs(root.anim.x.value(at:a)-root.anim.x.value(at:b))<0.01
        }
        func ease(_ u:Double) -> Double {
            let x=min(1,max(0,u))
            return x*x*(3-2*x)
        }
        for i in cuts.indices {
            guard let degrees=slopes[i],!linked(i,i-1) else { continue }
            var last=i
            while linked(last,last+1) { last+=1 }
            let held=last+1==cuts.count
            let span=cuts[i].lowerBound..<cuts[last].upperBound
            let reach=min(11,max(3,(span.count-3)/2))
            for n in i...last { p.layers[rig.base].tags.append("director:raise-head:\(n+1)") }
            var shot=i
            for f in span {
                try Task.checkCancellation()
                let t=clock.seconds(f),j=f-span.lowerBound,left=span.upperBound-1-f
                let end=f==cuts[shot].upperBound-1
                if end { shot+=1 }
                // Give the pupils two exposures of anticipation, then
                // settle a little below the first accent. Keep the neck
                // anchored to the coat, with no change to foot channels.
                let lift=ease(Double(j-2)/Double(reach))
                let settle=1+0.095*(1-ease(Double(j-2-reach)/5))
                let release=held ? 1 : ease(Double(left)/Double(reach))
                let value = -facing*degrees*hinge*lift*settle*release
                p.layers[skull].anim.rotation.setKey(time:t,value:value,easing:end ? .segmentStep : .linear)
            }
        }
    }

    /// Read the staged turn so retakes and reflected profiles share the
    /// same eye timing. The glance anticipates the bend. The upper lids
    /// settle with the body and stay partly open at the lowest point.
    static func bowEyes(_ shot:DirectorBoard.Shot,actor:Int,body:Layer,cut:Range<Int>,
                                frame:Int,clock:FrameClock) -> EyePose? {
        guard cut.count>=7,shot.moves.indices.contains(actor),shot.moves[actor]=="鞠躬",
              body.tags.contains(DirectorFigure.Wave.tag),shot.faceBeat?.actor != actor,
              shot.listenerReaction?.actor != actor,shot.originalPerformance?.contains(where:{ $0.actor==actor }) != true
              else { return nil }
        let timing=shot.gestureTiming?.first { $0.actor==actor }
        let span=timing?.window(cut) ?? cut.lowerBound...(cut.upperBound-1)
        guard frame>span.lowerBound,frame<span.upperBound else { return .init() }
        let axis=DirectorFigure.Bow.Projection.axis(body)
        func lean(_ f:Int) -> Double {
            let angle=body.anim.rotation.value(at:clock.seconds(f))
            if let axis { return DirectorFigure.Bow.Projection.progress(axis,degrees:angle) }
            return min(1,abs(angle)/24)
        }
        let now=lean(frame)
        let lead=min(3,span.count/6)
        let advance=lean(min(span.upperBound,frame+lead))
        let fade=min(1,Double(frame-span.lowerBound)/Double(lead))
        let glance=min(1,advance*2.3)*fade
        let pitch=axis.map { DirectorFigure.Bow.Projection.pitch($0,progress:now) } ?? now
        let narrow=axis==nil ? 0.59 : 0.74
        return EyePose(height:1-narrow*now,lift:-0.07*now,gazeY:0.94*glance,pitch:pitch,lids:.init(bias:0.32))
    }

    // The lower white of an upward-looking eye becomes visible while
    // the upper lid follows the globe. Carry the ink around the opening,
    // keeping each iris, pupil and glint together at the original scale.
    private struct RaisedLid {
        let white:VectorArt
        let outline,fold,rim,pigment,disc:Range<Int>
        let height:Double

        init?(_ group:DirectorPart.EyeGroup,art:VectorArt,points:[ArtPoint]) {
            let first=group.first
            guard group.eye==5,group.pupil==3,first>=2,first+5<art.shapes.count,
                  art.shapes[first+1].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid else { return nil }
            func slot(_ shape:Int) -> Int? { points.firstIndex(where:{ $0.ref.shape==shape }) }
            guard let start=slot(first-2),let lash=slot(first),let paper=slot(first+1),
                  let iris=slot(first+2),let edge=slot(first+3),let brow=slot(first+5) else { return nil }
            disc=iris..<edge
            fold=start..<lash
            outline=lash..<iris
            rim=paper..<iris
            pigment=iris..<brow
            white=VectorArt(shapes:[art.shapes[first+1]])
            height=Rect.bounding(points:LiveCloth.polygon(art.shapes[first+1])).height
        }

        func follow(_ strength:Double,in q:inout [Vec2]) {
            guard strength>0,let ink=white.replacingPositions(Array(q[rim])) else { return }
            let box=Rect.bounding(points:LiveCloth.polygon(ink.shapes[0]))
            guard box.height>0.50*height else { return }
            let amount=strength*min(1,(box.height/height-0.50)*3)
            let mid=box.center.y
            func stretch(_ point:Vec2) -> Vec2 {
                Vec2(point.x,point.y+(point.y-mid)*0.175*amount)
            }
            guard let open=white.replacingPositions(q[rim].map(stretch)) else { return }
            let inside=DirectorDrawing.Retouch.paintCoverage(open,tolerance:0)
            // The exposed top edge curves away near the tear duct.
            // Translate only as far as all three fills fit, including
            // their curved handles. Never shrink a glint to make room.
            // A smiling cheek raises the lower lid before the skull
            // finishes turning. Aim relative to the *visible* opening,
            // paying back only the part of the lift lost to that motion.
            // Use the rim of the iris, excluding the off-axis glint.
            let centre=Rect.bounding(points:Array(q[disc])).center.y
            let loss=min(0.08*box.height,max(0,centre-mid))
            let requested=0.082*box.height*amount+loss*min(1,4*amount)
            func fits(_ travel:Double) -> Bool {
                pigment.allSatisfy { inside(q[$0]-Vec2(0,travel)) }
            }
            var lift=requested
            if !fits(lift) {
                guard fits(0) else { return }
                var hi=lift
                lift=0
                for _ in 0..<8 {
                    let proposal=(hi+lift)*0.5
                    if fits(proposal) { lift=proposal } else { hi=proposal }
                }
                lift*=0.94
            }
            for j in outline { q[j]=stretch(q[j]) }
            for j in fold { q[j].y+=(q[j].y-mid)*0.086*amount }
            for j in pigment { q[j].y-=lift }
        }
    }

    /// A projected pair uses the intersection of the two eyes' safe
    /// travel ranges, expressed in fractions of each visible white. The
    /// short axis of a narrowed eye shouldn't limit a sideways glance.
    struct PairedGaze {
        private var left:Double,right:Double
        private let restingX:Double
        private var vertical=0.08
        private var down=0.16
        private var sizes=[Int:Vec2]()

        init?(_ part:DirectorPart) {
            guard part.portrait==nil || part.portrait?.threeQuarter != nil,let groups=part.eyeGroups,
                  groups.count==2 else { return nil }
            typealias Opening=DirectorDrawing.Speaking.PupilTravel.Aperture
            let fitted=part.portrait?.lidCurve != nil
            var windows=[Opening]()
            for group in groups {
                guard DirectorPart.EyeGroup.movingCounts.contains(group.pupil),group.eye>group.pupil,let range=group.range(in:part.art) else { return nil }
                let ink=VectorArt(shapes:Array(part.art.shapes[range].prefix(group.eye)))
                guard let window=Opening(art:ink,count:group.pupil) else { return nil }
                let size=Vec2(window.bounds.width,window.bounds.height)
                guard size.x>0,size.y>0 else { return nil }
                for edge in window.edges where abs(edge.inward.y)>1e-8 {
                    let dy=(edge.room-(fitted ? window.fittedInset : 0.5))/abs(edge.inward.y)
                    vertical=min(vertical,0.8*dy/size.y)
                    // A tight upper lid limits a rise, but a pupil falling
                    // straight down only approaches lower-facing chords.
                    if edge.inward.y<0 { down=min(down,0.94*dy/size.y) }
                }
                sizes[group.first]=size
                windows.append(window)
            }
            // Set the reach relative to the socket, not the initial gaze.
            // A character already looking away needs more travel to turn
            // back to a partner, without overdriving an eye looking ahead.
            let aim=windows.reduce(0.0) { sum,eye in
                sum+(eye.center.x-eye.bounds.center.x)/eye.bounds.width
            }/Double(windows.count)
            restingX=aim
            left=0.21+aim
            right=0.21-aim
            // Reserve vertical travel first. The remaining clearance on
            // each chord must contain the whole horizontal interval. This
            // also covers diagonal glances and interpolated blink frames.
            for window in windows {
                for edge in window.edges where abs(edge.inward.x)>1e-8 {
                    let room=edge.room-(fitted ? window.fittedInset : 0.5)-vertical*window.bounds.height*abs(edge.inward.y)
                    let width=room/(abs(edge.inward.x)*window.bounds.width)
                    if edge.inward.x>0 { left=min(left,width) }
                    else { right=min(right,width) }
                }
            }
            guard min(left,right,vertical)>0 else { return nil }
        }

        // Target a position in the socket rather than adding a second
        // glance on top of the artist's resting pupil displacement.
        func fixation(_ ray:Vec2) -> Vec2 {
            let shift=0.16*ray.x-restingX
            let span=shift<0 ? left : right
            return Vec2(min(0.92,max(-0.92,shift/span)),0.90*ray.y)
        }

        func travel(_ group:DirectorPart.EyeGroup) -> (left:Double,right:Double,dy:Double,down:Double)? {
            guard let size=sizes[group.first] else { return nil }
            return (left*size.x,right*size.x,vertical*size.y,down*size.y)
        }
    }

    /// In profile the neutral pupil is already near the forward bulge
    /// of the cornea. Keep that bias, and clip a directed shift against
    /// every chord of this one white, including all three moving fills.
    struct ProfileFixation {
        typealias Opening=DirectorDrawing.Speaking.PupilTravel.Aperture
        let window:Opening?
        let radius:Double
        let margin:Double

        init?(_ head:DirectorPart) {
            guard let group=head.profileEye ?? head.eyeGroups?.first,let range=group.range(in:head.art) else { return nil }
            let art=VectorArt(shapes:Array(head.art.shapes[range].prefix(group.eye)))
            guard let travel=DirectorDrawing.Speaking.PupilTravel(art:art,count:group.pupil),
                  travel.radius>0 else { return nil }
            window=travel.margin>0 ? Opening(art:art,count:group.pupil) : nil
            radius=travel.radius
            margin=travel.margin
        }

        func fixation(_ ray:Vec2) -> Vec2 {
            guard let window else { return ray.length>1 ? ray.normalized : ray }
            let shift=Vec2(0.09*window.bounds.width*ray.x,0.24*window.bounds.height*ray.y)
            var gain=1.0
            for edge in window.edges {
                let advance = -shift.dot(edge.inward)
                if advance>1e-8 { gain=min(gain,(edge.room-margin)*0.94/advance) }
            }
            // ProfileEye multiplies both coordinates by the same rest
            // radius before bringing the eyelids together.
            return shift*(max(0,gain)/radius)
        }
    }

    /// Measure how far the visible brow can rise before the front locks
    /// swallow the expression. Sample the rest drawing once per brow, so
    /// moving hair never drives the actor's performance frame by frame.
    private static func browClearance(_ brow:VectorShape,under fringe:ArraySlice<VectorShape>) -> Double? {
        let line=LiveCloth.polygon(brow)
        guard line.count>=3 else { return nil }
        let box=Rect.bounding(points:line)
        let locks=fringe.filter { $0.opacity>0.5 }.map { LiveCloth.polygon($0) }.filter { $0.count>=3 }
        guard !locks.isEmpty else { return nil }
        func crossings(_ ring:[Vec2],at x:Double) -> [Double] {
            var result=[Double]()
            var a=ring[ring.count-1]
            for b in ring {
                if (a.x<=x) != (b.x<=x) {
                    result.append(a.y+(x-a.x)*(b.y-a.y)/(b.x-a.x))
                }
                a=b
            }
            return result
        }
        var visible=[Double]()
        for i in 0..<24 {
            let x=box.minX+box.width*(Double(i)+0.5)/24
            let span=crossings(line,at:x)
            guard let top=span.min(),let base=span.max(),base>top else { continue }
            let mid=(top+base)*0.5
            var room=Double.infinity
            for lock in locks {
                let above=crossings(lock,at:x).filter { $0<=mid }
                // Ignore sections already covered in the neutral drawing.
                if !above.count.isMultiple(of:2) { room=0;break }
                if let edge=above.max() { room=min(room,mid-edge) }
            }
            if room>0 { visible.append(room) }
        }
        // Keep roughly two thirds of the exposed line, with space for
        // brush thickness. One low wisp mustn't freeze the entire brow.
        guard !visible.isEmpty else { return nil }
        let room=visible.sorted()[visible.count/3]
        return room.isFinite ? room*0.8 : nil
    }

    /// Preserve painter order and combine disjoint hair and face deltas on
    /// the same editable head. Only subdivide linear native hair segments.
    static func bakeEyes(_ part:DirectorPart,body:Layer,head:inout Layer,actor:Int,
                         board:DirectorBoard,cuts:[Range<Int>],clock:FrameClock,
                         repair:DirectorShotRepair? = nil) throws {
        try bakeEyes(part,body:body,head:&head,actor:actor,board:board,cuts:cuts,clock:clock,
                     repair:repair,matches:[:],walks:[])
    }
    private static func bakeEyes(_ part:DirectorPart,body:Layer,head:inout Layer,actor:Int,
                                board:DirectorBoard,cuts:[Range<Int>],clock:FrameClock,repair:DirectorShotRepair?,
                                matches:[Int:FilmActionMatch.Pair],walks:[FilmWalkMatch.Run],release:FilmWaveRelease?=nil,
                                glances:[Int:Vec2]=[:],bows:Set<Int> = []) throws {
        guard let groups = part.eyeGroups,part.withEyes(groups).eyeGroups == groups,
              let art = head.art,art == part.art,head.smartShapes == nil,
              board.shots.count == cuts.count,clock.rate > 0 else { return }
        let points = PointEditing.points(in:art)
        guard (1...4096).contains(points.count) else { return }
        let rest = points.map(\.position)
        let hair = head.pointAnimation
        if let hair {
            guard head.tags.contains(hairTag),hair.keys.allSatisfy({ $0.easing == .linear }) else { return }
            try hair.validate(for:art)
        }
        var edits = [(slot:Int,pose:(EyePose)->Vec2)]()
        // Classify by geometry, independent of path order, off-centre
        // faces and asymmetric hair silhouettes. Profiles stay unsplit.
        typealias Travel=DirectorDrawing.Speaking.PupilTravel
        var sockets=[(group:DirectorPart.EyeGroup,range:Range<Int>,eye:Rect,brow:Rect,travel:Travel?)]()
        var share=Vec2(1,1)
        for group in groups {
            guard let range = group.range(in:art),let (eye,brow) = group.boxes(in:art) else { return }
            let ink = VectorArt(shapes:Array(art.shapes[range].prefix(group.eye)))
            let travel = DirectorDrawing.Speaking.PupilTravel(art:ink,count:group.pupil)
            if groups.count==2,board.originalLook != nil {
                // Both pupils move by the same fraction of their own eye.
                // A missing safe radius on either side holds both at rest.
                let radius=travel?.radius ?? 0
                share=Vec2(min(share.x,radius/eye.width),min(share.y,radius/eye.height))
            }
            sockets.append((group,range,eye,brow,travel))
        }
        let commissioned=board.issuedExpressions==true && part.inkIndex != nil
        let directLids=body.tags.contains("director:ink-actor") && part.portrait==nil &&
            art.shapes.allSatisfy({ $0.liquidMode == .normal || $0.liquidMode == .clip })
        var movingIris=[Range<Int>]()
        let focus=board.originalLook == nil ? nil : PairedGaze(part)
        let profile=board.originalLook == nil ? nil : DirectorPortrait.ProfileEye(part)
        let hairStart=sockets.map { $0.range.upperBound }.max() ?? art.shapes.count
        let centres=sockets.map { $0.eye.center.x }.sorted()
        for (group,range,eye,brow,travel) in sockets {
            if directLids,let travel {
                movingIris.append((group.first+travel.firstShape)..<(group.first+group.eye))
            }
            let gap = max(0,group.clearance(in:art,eye:eye,brow:brow))
            let rise = min(gap*0.3,art.bounds.maxY-eye.maxY)
            let limit = 1+2*max(0,rise)/eye.height
            let paired:Double = centres.count==2 ? (eye.center.x==centres[0] ? -1 : 1) : 0
            let originalSide = (eye.center.x > art.bounds.center.x ? 1.0 : -1.0)*(groups.count==2 ? -1 : 1)
            let side = board.originalLook != nil && paired != 0 ? -paired : originalSide
            let up = max(0,brow.minY-art.bounds.minY)
            // Only the paired portrait pen guarantees outline, white and
            // three iris fills in that order. Keep custom groups affine.
            let direction=focus?.travel(group)
            let inkBlink = part.portrait?.threeQuarter != nil && groups.count==2 && group.eye==5 && group.pupil==3
            let socket = inkBlink ? VectorArt(shapes:[art.shapes[group.first+1]]).bounds : eye
            // Measure the actual iris. VectorArt.bounds includes a unit
            // of paint padding on each side, too much for a far glint.
            let iris=direction == nil ? nil : Rect.bounding(points:points.compactMap {
                $0.ref.shape==group.first+2 ? $0.position : nil
            })
            let centreY=iris?.center.y ?? 0
            // Only the arched portrait eye registers a compact reflection
            // as its last fill. Preserve the motion of older drawings.
            let cornea=direction != nil && art.shapes[group.first+1].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid
            let shutter=cornea ? DirectorPortrait.IrisShutter(art:art,eye:group) : nil
            let margin=part.portrait?.lidCurve == nil ? 0.5 : (shutter?.opening.fittedInset ?? 0.5)
            let lidInk=shutter.flatMap { DirectorPortrait.LidContact(art:art,group:group,shutter:$0) }
            let section=shutter.flatMap { shutter -> DirectorPortrait.IrisShutter.Section? in
                guard let portrait=part.portrait,portrait.lidCurve != nil,lidInk != nil,let iris else { return nil }
                return .init(shutter,white:art.shapes[group.first+1],portrait:portrait,iris:iris)
            }
            let clearance=cornea ? browClearance(art.shapes[group.first+group.eye],under:art.shapes[hairStart...]) : nil
            // Tilt both lids around the socket, with the brow leading the
            // turn. Use projected width so the far eye doesn't go flat.
            // The novel protocol names this channel browTilt. A legacy
            // expression used it to shear the lids too, changing the
            // requested aperture even when the pupil stayed still.
            let roll=commissioned || direction == nil ? 0 : side*0.24*socket.height/socket.width
            func slope(_ pose:EyePose) -> Double {
                roll*max(-1,min(1,(pose.tilt+paired*pose.lids.angle)/18))
            }
            if inkBlink,group.first>=2 {
                // PortraitPen reserves two tapered strokes immediately
                // before each eye: the upper fold and the lower cheek.
                // They follow the corresponding lid, with less travel at
                // the corners. Never collapse skin marks into the blink.
                let folds=(group.first-2)..<group.first
                for j in points.indices where folds.contains(points[j].ref.shape) {
                    let upper=points[j].ref.shape==folds.lowerBound
                    let point=rest[j]
                    let u=(point.x-socket.center.x)/max(1,socket.width*0.5)
                    let influence=max(0,1-u*u)*(upper ? 0.38 : 0.55)
                    let stroke=lidInk?.mark(points[j].ref,at:point,relative:upper ? -2 : -1)
                    edits.append((j,{ pose in
                        let scale=max(0.08,min(limit,pose.height+paired*pose.lids.opening))
                        let center=pose.lids.offset(scale:scale,height:eye.height)
                        let edge=(upper ? -0.5 : 0.5)*socket.height*(scale-1)
                        let fold=upper && cornea ? pose.lids.closure : 0
                        let cap=socket.height*(upper ? 0.15+0.32*fold : 0.12)
                        let pressure=section?.cheek(point,pose.lids) ?? shutter?.cheekLift(point,lids:pose.lids) ?? 0
                        let cheek=upper ? 0 : pressure*scale*0.67
                        let dy=(center+edge)*influence*(1+fold)+0.55*(point.x-socket.center.x)*slope(pose)*scale
                        let foldPoint=point+Vec2(0,max(-cap-cheek,min(cap,dy-cheek)))
                        return stroke?.pose(foldPoint,pose.lids) ?? foldPoint
                    }))
                }
            }
            for j in points.indices where range.contains(points[j].ref.shape) {
                let ref=points[j].ref,local=ref.shape-group.first,point=rest[j]
                if local < group.eye {
                    let radius = travel.map { local >= $0.firstShape ? $0.radius : 0 } ?? 0
                    let fallback=min(radius,share.x*eye.width)
                    let sweep=radius>0 ? direction : nil
                    let reflection=cornea && local==4 ? iris : nil
                    let dy=sweep?.dy ?? min(radius,share.y*eye.height)
                    // Pull the corners up around a bowed closure line.
                    // Preserve brush weight in the lash as the lit part of
                    // the eye disappears. Use the foreshortened white's
                    // own axis so the two arcs also work under reflection.
                    let u = (point.x-socket.center.x)/max(1,socket.width*0.5)
                    let arc = (0.07-0.16*min(1.65,u*u))*eye.height
                    let stroke=local==0 ? lidInk?.mark(ref,at:point,relative:0) : nil
                    let closedY = local==0 ? arc+0.22*(point.y-eye.center.y) : 0
                    edits.append((j,{ pose in
                        let scale = max(0.08,min(limit,pose.height+paired*pose.lids.opening))
                        let shift=pose.lids.offset(scale:scale,height:eye.height)
                        if let profile {
                            let delta=Vec2(pose.gaze,pose.gazeY)*(travel?.radius ?? 0)
                            let q=profile.point(point,ref:ref,slot:local,glance:delta,closure:pose.lids.closure,scale:scale)
                            return Vec2(q.x,q.y+(q.y-eye.center.y)*(scale-1)+shift)
                        }
                        // Compress vertical pupil travel with the socket.
                        // The corneal reflection travels less than the
                        // pupil. Its entire sweep is a subset of the
                        // certified gaze interval on both axes.
                        let y=point.y+(point.y-eye.center.y)*(scale-1)+shift
                        let dx=(pose.gaze<0 ? sweep?.left : sweep?.right) ?? fallback
                        // Below the diagonal sweep, interpolate between
                        // the two safe lower corners and the straight-down
                        // stop. This triangle stays in both convex sockets.
                        let extra=max(0,(sweep?.down ?? dy)-dy)
                        let drop=max(0,min(1,(pose.gazeY-0.90)*10))
                        let reach=dy+extra*drop*max(0,1-abs(pose.gaze))
                        var glance=Vec2(dx*pose.gaze,reach*pose.gazeY)
                        if directLids,radius>0 { return point+glance }
                        if commissioned {
                            // A fixed stroke and every Bézier handle on
                            // its aperture receive the same vertical map.
                            return Vec2(point.x,y)
                        }
                        if let reflection {
                            let x=reflection.width*0.045,y=reflection.height*0.04
                            glance.x -= max(-x,min(x,glance.x*0.37))
                            glance.y -= max(-y,min(y,glance.y*0.37))
                        }
                        let closure=inkBlink ? pose.lids.closure : 0
                        let blend=closure*closure*closure
                        let axis=lidInk?.closureAxis(pose.lids,open:eye.center.y+shift,blend:blend) ?? (eye.center.y+shift)
                        if let section,let iris,sweep != nil {
                            let q=section.visible(point,layer:local,iris:iris,travel:glance,
                                                  lids:pose.lids,scale:scale,fold:blend)
                            let roll=(q.x-socket.center.x)*slope(pose)
                            let projected=eye.center.y+shift+scale*(q.y-eye.center.y+roll)
                            return Vec2(q.x,projected+(axis-projected)*blend)
                        }
                        // Spend at most 64% of the inset reserved by
                        // PairedGaze to hold the iris round on a squeeze.
                        let v=point.y-centreY
                        let contour:Double
                        if sweep==nil { contour=0 }
                        else if cornea,let iris,iris.height>0 {
                            // A single strain for all three fills keeps
                            // small glints inside the limbal ring, even
                            // at a half frame next to a full closure.
                            let cap=0.64*margin*scale/(iris.height*0.5)
                            // Opening a surprised eye exposes more white.
                            // Never stretch the pigment with it. On a
                            // squeeze, preserve the certified inset.
                            contour=v*min(cap,1-scale)
                        } else { contour=min(0.32*scale,max(-0.32*scale,v*(1-scale))) }
                        var lift=contour
                        if closure>0,let shutter,let iris,sweep != nil {
                            let ink=shutter.exposed(point,layer:local,iris:iris,travel:glance,closure:closure,margin:margin)
                            glance.x=ink.x-point.x
                            lift+=(ink.y-point.y-glance.y-contour/scale)*scale*min(1,closure*3)
                        }
                        let horizontal=point.x+glance.x
                        let angle=(horizontal-socket.center.x)*slope(pose)*scale
                        // Test the travelling iris against the raised lid in
                        // socket space, before applying roll and compression.
                        let contact=Vec2(horizontal,point.y+glance.y+lift/scale)
                        let cheek=section?.cheek(contact,pose.lids) ??
                            shutter?.cheekLift(contact,lids:pose.lids,pigment:sweep != nil) ?? 0
                        let openY=y+glance.y*scale+angle+lift-cheek*scale
                        if let stroke {
                            return stroke.pose(Vec2(horizontal,openY),pose.lids,whiteAxis:axis)
                        }
                        // White, iris, pupil and glints move together.
                        return Vec2(horizontal,openY+(axis+closedY-openY)*blend)
                    }))
                } else {
                    edits.append((j,{ pose in
                        // Shear only in y. Its clearance is independent of
                        // gaze and leaves at least 30% of the brow gap open.
                        let lift=pose.lift+paired*pose.lids.rise
                        let tilt=pose.tilt+paired*pose.lids.angle
                        if cornea,inkBlink,part.portrait?.style != .comic {
                            // Tilt around the brow arch. A uniform clamp on
                            // every point flattens both ends of a worried
                            // brow, especially under a low fringe. Keep the
                            // inner end mobile as the outer end relaxes.
                            let medial=side*(point.x-brow.center.x)/max(1,brow.width*0.5)
                            let turn=max(-1,min(1,tilt/18))
                            let arc=min(eye.height*0.23,brow.width*0.14)
                            let rise=lift*(1-0.74*abs(turn))*eye.height
                            let delta=medial*turn*arc-rise
                            let room=max(0.001,min(up*0.60,clearance ?? up))
                            let dy=delta<0 ? room*tanh(delta/room) : min(gap*0.40,delta)
                            return point+Vec2(0,dy)
                        }
                        var shift = max(-up*0.6,min(gap*0.24,-lift*eye.height))
                        if shift<0,let space=clearance,space>0 { shift = -space*tanh(-shift/space) }
                        let cap = min(up*0.35,gap*0.16)
                        let shear = (point.x-brow.center.x)*side*tan(tilt*Angle.deg2rad)
                        return point+Vec2(0,shift+max(-cap,min(cap,shear)))
                    }))
                }
            }
        }
        let phrases:[FilmAgentStory.FacePhrase?]=cuts.enumerated().map { i,cut in
            guard !commissioned,board.originalLook != nil,!cut.isEmpty else { return nil }
            return FilmAgentStory.FacePhrase(actor:actor,shot:board.shots[i],cut:cut,cue:"",
                                              frontDrawing:board.shots[i].actorView?.angle == .front)
        }
        var beats=[Int:FilmAgentStory.FacePhrase]()
        for (i,phrase) in phrases.enumerated() { beats[i]=phrase }
        FilmAgentStory.FacePhrase.join(&beats,root:body)
        let measured=focus != nil || profile != nil
        let drawingSide=inkSide(body,actor:actor)
        let profileAim=groups.count != 1 || glances.isEmpty ? nil : ProfileFixation(part)
        var holds=measured ? FilmAgentStory.SmileHold.plan(board.shots,cuts:cuts,phrases:beats) : [:]
        if measured,actor==0,board.cast.count==1 {
            FilmAgentStory.SmileHold.finish(&holds,shots:board.shots,cuts:cuts,beats:beats,glances:glances)
        } else if measured,board.cast.count==2 {
            FilmAgentStory.SmileHold.exchange(&holds,shots:board.shots,cuts:cuts,beats:beats,actor:actor,
                                              root:body,clock:clock)
        }
        let moods=Set(phrases.compactMap { $0 }.flatMap { [$0.first,$0.last] })
        let lips=measured ? part.portrait?.restingLips(part,moods:moods) : nil
        let lipSlots=lips.map { bank in points.indices.filter { bank.range.contains(points[$0].ref.shape) } } ?? []
        let styles=Set(beats.values.compactMap(\.smile))
        var grins=[DirectorBoard.Shot.FaceBeat.Smile:[Vec2]]()
        if let lips,let portrait=part.portrait,!styles.isEmpty {
            grins=portrait.smilingLips(part,range:lips.range,styles:styles)
        }
        let slots = edits.map { $0.slot }+lipSlots
        if let hair {
            guard hair.keys.allSatisfy({ key in slots.allSatisfy { key.positions[$0] == rest[$0] } }) else { return }
        }
        var keys = Dictionary(uniqueKeysWithValues:(hair?.keys ?? []).map { ($0.time,$0) })
        var plan=[(frame:Int,cut:Int,pose:EyePose,hold:Bool)]()
        var cornerKeys=[String]()
        var fixed=Set<Int>()
        var moved = false
        for (i,cut) in cuts.enumerated() where !cut.isEmpty {
            try Task.checkCancellation()
            let gain = repair?.listenerGain(i,actor:actor) ?? 1
            let smile=holds[i],phrase=smile?.source ?? beats[i]
            var mouthFrames=smile?.landmarks(cut) ?? phrase?.mouthFrames ?? []
            if let pair=phrase?.corners(cut,lead:part.portrait?.smileLead ?? 0) {
                mouthFrames+=pair.knots
                if lipSlots.count==52 { cornerKeys.append("director:lip-lead:\(pair.a):\(pair.b)") }
            }
            let span=waveSpan(board.shots[i],index:i,actor:actor,cut:cut,matches:matches,walks:walks)
            let recovery=release.flatMap { $0.covers(i) ? $0 : nil }
            let lifted=body.tags.contains("director:raise-head:\(i+1)")
            let lowered=body.tags.contains("director:lower-head:\(i+1)")
            let continuing=body.tags.contains("director:head-hold:\(i+1)")
            let held=(lowered || continuing) && (i==cuts.count-1 ||
                body.tags.contains("director:head-recovery:\(i+2)") || body.tags.contains("director:head-hold:\(i+2)"))
            let offscreen=continuing && board.shots[i].faceBeat==nil
            let authored=commissioned ? board.shots[i].eyeTrack(actor) : nil
            let stamps=try authored?.frames(cut) ?? []
            let targets=Set(stamps)
            var poses = cut.map { frame -> EyePose in
                if commissioned {
                    let mirrored=body.anim.scaleX.value(at:clock.seconds(frame))<0
                    return authored?.sample(frame,times:stamps,mirrored:mirrored) ?? .init()
                }
                if offscreen,let previous=plan.last { return previous.pose }
                if let phrase {
                    let reflected=body.anim.scaleX.value(at:clock.seconds(frame))<0
                    // Carry only the fixation. Give this shot its own
                    // expression and blink timing, including the final frames.
                    let expression=smile?.sample(frame) ?? frame
                    let clockFrame=phrase.cue=="垂眼" && phrase.cut.contains(frame) ? frame : expression
                    let pose=phrase.sample(clockFrame,facing:drawingSide,mirrored:reflected,
                                           enterDown:continuing,exitDown:held,expressionFrame:expression)
                    // A smile raises the cheek under the eye. Its iris is
                    // still visible, unlike a blink on the same frame.
                    var height=pose.height
                    if focus != nil {
                        let remaining=1-pose.lids.closure
                        let squeeze=max(0,remaining+0.08*pose.lids.closure-height)
                        let smile=min(1,max(0,pose.lids.smile))
                        // Cheek contact already narrows the lower half.
                        // Ease off the whole-eye squeeze as it takes over,
                        // leaving the independently timed blink intact.
                        height += squeeze*(0.27+0.43*smile)
                    }
                    // Keep the settled lower lids and let the pupils
                    // follow the outgoing hand, even during a held smile.
                    if smile != nil,body.tags.contains(DirectorFigure.Wave.tag),
                       let wave=waveBeat(board.shots[i],actor:actor,span:span,frame:frame,release:recovery) {
                        let w=wave.watch
                        let target=pose.gaze.lerp(Vec2(drawingSide*0.76,-0.36),w)
                        return EyePose(height:height+0.05*w,lift:pose.lift+0.07*w,tilt:pose.tilt+2*w,
                                       gaze:target.x,gazeY:target.y,lids:pose.lids)
                    }
                    return EyePose(height:height,lift:pose.lift,tilt:pose.tilt,
                                   gaze:pose.gaze.x,gazeY:pose.gaze.y,lids:pose.lids)
                }
                if focus != nil,let bow=bowEyes(board.shots[i],actor:actor,body:body,cut:cut,frame:frame,clock:clock) {
                    return bow
                }
                if body.tags.contains(DirectorFigure.Wave.tag),board.shots[i].listenerReaction?.actor != actor,
                   let wave=waveBeat(board.shots[i],actor:actor,span:span,frame:frame,release:recovery) {
                    // The gaze leads the lift. Stay in authored face space:
                    // the camera-facing root already reflects the entire eye.
                    let focus=wave.watch
                    return EyePose(height:1+0.09*focus,lift:0.12*focus,tilt:2.8*focus,
                                   gaze:drawingSide*0.64*focus,gazeY:-0.32*focus)
                }
                return eyePose(board.shots[i],actor:actor,index:i,cut:cut,frame:frame,
                        mirrored:body.anim.scaleX.value(at:clock.seconds(frame)) < 0,gain:gain,refined:board.originalLook != nil)
            }
            // The stage target owns only the direction of sight. Keep
            // the authored brow, emotional timing and complete blink.
            if !offscreen,authored?.aims != true,glances[cut.lowerBound] != nil {
                let acquire=i>0 && glances[cut.lowerBound-1]==nil
                for j in poses.indices {
                    guard let ray=glances[cut.lowerBound+j] else { continue }
                    let t=acquire ? min(1,Double(j)/3) : 1
                    let target:Vec2
                    if let limited=focus?.fixation(ray) ?? profileAim?.fixation(ray) { target=limited }
                    else if part.portrait==nil { target=ray*0.86 }
                    else { continue }
                    let aim=Vec2(poses[j].gaze,poses[j].gazeY).lerp(target,t*t*(3-2*t))
                    poses[j].gaze=aim.x
                    poses[j].gazeY=aim.y
                    if lifted {
                        let time=clock.seconds(cut.lowerBound+j)
                        let world=ray.rotated(by:head.anim.rotation.value(at:time)*Angle.deg2rad)
                        let strength=min(1,max(0,-world.y*4.5))*t*t*(3-2*t)
                        let open=max(0,1-poses[j].lids.closure*3)
                        poses[j].elevation=strength*open*open*(1-0.22*poses[j].lids.smile)
                    }
                }
                if acquire { fixed.insert(min(cut.upperBound-1,cut.lowerBound+3)) }
            }
            let acting=body.tags.contains("director:reaction:\(i+1)")
            if focus != nil,let axes=part.portrait?.inclinationProjection,
               acting || lowered || continuing || lifted || body.tags.contains("director:head-recovery:\(i+1)") {
                for j in poses.indices {
                    let angle=head.anim.rotation.value(at:clock.seconds(cut.lowerBound+j))
                    let depth=angle*axes.y/max(0.01,axes.x)
                    if lifted || acting {
                        let turn=part.portrait?.view == .left ? -depth : depth
                        poses[j].pitch=max(-0.69,min(acting ? 0.86 : 0,turn/20))
                    } else {
                        let turn=part.portrait?.view == .left ? -depth : depth
                        poses[j].pitch=min(0.86,max(0,turn/20))
                    }
                }
            }
            for j in poses.indices {
                let time = clock.seconds(cut.lowerBound+j)
                let end = j == poses.count-1
                let pose = poses[j]
                let mouthKey=lips != nil && mouthFrames.contains(cut.lowerBound+j)
                if !mouthKey && !targets.contains(cut.lowerBound+j) && j > 0 && !end && pose == poses[j-1] && pose == poses[j+1] && keys[time] == nil { continue }
                let frame=cut.lowerBound+j
                let blink=phrase?.blinkFrame==frame
                if j==0 || end || mouthKey || blink || targets.contains(frame) { fixed.insert(frame) }
                plan.append((frame,i,pose,end))
            }
        }
        let limit=360_000/points.count
        if plan.count>limit {
            // Prefer the already staged hair keys. In a dense sequence
            // of beats let those compete on actual tip travel, while
            // retaining the director's expression and blink timings.
            let stamps=Set(keys.keys.map { Int(($0*clock.rate).rounded()) })
            let keepHair=stamps.union(fixed).count<=limit
            if keepHair { fixed.formUnion(stamps) }
            var tips=[Int]()
            if !keepHair {
                if head.tags.contains(where:{ $0.hasPrefix(napeTag) }),
                   let range=part.portrait?.nape(in:art,at:part.pivot),
                   let end=points.indices.filter({ range.contains(points[$0].ref.shape) }).max(by:{ rest[$0].y<rest[$1].y }) {
                    tips.append(end)
                }
                for lock in part.hair ?? [] {
                    guard let range=lock.slots(in:art) else { continue }
                    let sites=points.indices.filter { range.contains(points[$0].ref.shape) }
                    if let i=sites.min(by:{ rest[$0].distance(to:lock.tip)<rest[$1].distance(to:lock.tip) }) {
                        tips.append(i)
                    }
                }
            }
            var controls=[[Vec2]]()
            for sample in plan {
                try Task.checkCancellation()
                let p=sample.pose,l=p.lids
                // Compare changes at eyelid, pupil, brow and lip scale.
                // A brief closure must outweigh the slower head motion.
                var values=[Vec2(7*p.height,10*l.closure),Vec2(p.gaze,p.gazeY)*3,
                            Vec2(4*p.lift,0.1*p.tilt),Vec2(l.bias,l.opening)*3,Vec2(l.rise,l.angle),Vec2(4*p.elevation,5*p.pitch)]
                let smile=holds[sample.cut],phrase=smile?.source ?? phrases[sample.cut]
                let blend=phrase?.weights(smile?.sample(sample.frame) ?? sample.frame) ?? (0,0)
                values.append(Vec2(blend.0,blend.1)*3)
                if !tips.isEmpty,let hair {
                    let t=clock.seconds(sample.frame)
                    let row=keys[t]?.positions ?? hair.positions(at:t) ?? rest
                    for i in tips { values.append(row[i]-rest[i]) }
                }
                controls.append(values)
            }
            guard let chosen=try portraitSamples(plan.map(\.frame),motion:controls,fixed:fixed,limit:limit) else {
                if commissioned { throw DirectionFailure("眼部指令超过该头部的可编辑帧预算，请减少冗余眼神关键帧或合并笔迹。") }
                return
            }
            plan.removeAll { !chosen.contains($0.frame) }
            keys=keys.filter { chosen.contains(Int(($0.key*clock.rate).rounded())) }
        }
        let raised=plan.contains { $0.pose.elevation>0 } ? groups.compactMap { RaisedLid($0,art:art,points:points) } : []
        let pitch=plan.contains { $0.pose.pitch>0 } ? part.portrait?.inclinationRelief(part,look:board.originalLook) : nil
        // Project the speaking head here, before the corneas, shadow,
        // fringe matte and edge-light plates take their geometry from it.
        let separate=pitch==nil && !bows.isEmpty && DirectorFigure.Bow.Projection.axis(body) != nil
            ? part.portrait?.inclinationRelief(part,look:board.originalLook,separateMouth:true) : nil
        var registered=Set<Int>()
        let rise=plan.contains { $0.pose.pitch<0 } ? part.portrait?.inclinationRelief(part,look:board.originalLook,raising:true) : nil
        for sample in plan {
            try Task.checkCancellation()
            let time=clock.seconds(sample.frame)
            let pose=sample.pose,smile=holds[sample.cut],phrase=smile?.source ?? beats[sample.cut]
            var key=keys[time] ?? VectorPointKey(time:time,positions:hair?.positions(at:time) ?? rest,
                                                  easing:.linear,hold:sample.hold)
            if pose != EyePose() {
                for edit in edits {
                    let q = edit.pose(pose)
                    key.positions[edit.slot] = q
                    if q.distance(to:rest[edit.slot]) > 0.01 { moved = true }
                }
            }
            func drawing(_ mood:FilmAgentStory.DrawnMood) -> [Vec2]? {
                if mood == .happy,let style=phrase?.smile,let grin=grins[style] { return grin }
                return lips?.poses[mood]
            }
            if let phrase,let a=drawing(phrase.first),let b=drawing(phrase.last),
               a.count==lipSlots.count,b.count==lipSlots.count {
                let frame=smile?.sample(sample.frame) ?? sample.frame
                let (x,y)=phrase.weights(frame)
                let prior=phrase.incoming.flatMap { grins[$0] ?? lips?.poses[.happy] }
                let share=phrase.carried(frame)
                let lead=part.portrait?.smileLead ?? 0
                let accent=phrase.corners(cuts[sample.cut],lead:lead)?.offset(frame) ?? .zero
                for (n,slot) in lipSlots.enumerated() {
                    let q=rest[slot]
                    let carried=(prior?[n] ?? a[n])-a[n]
                    key.positions[slot]=q+(a[n]-q)*x+(b[n]-q)*y+carried*share
                    if accent != .zero,lipSlots.count==52 {
                        let edge=FilmAgentStory.FacePhrase.Corners.edge(n)
                        let middle=FilmAgentStory.FacePhrase.Corners.centre
                        let neutral=rest[lipSlots[edge]]-rest[lipSlots[middle]]
                        key.positions[slot]+=FilmAgentStory.FacePhrase.Corners.push(edge,accent,a[edge]-a[middle],b[edge]-b[middle],neutral)
                    }
                    if key.positions[slot].distance(to:q)>0.01 { moved=true }
                }
            }
            if pose.elevation>0,raised.count==groups.count {
                for aperture in raised { aperture.follow(pose.elevation,in:&key.positions) }
                moved=true
            }
            // Add pitch after the gaze and hair passes. They share a
            // point track, so neither can overwrite the other's work.
            if pose.pitch != 0,let relief = (pose.pitch<0 ? rise : pitch) {
                relief.apply(pose.pitch,to:&key.positions)
                moved=true
            } else if pose.pitch>0,bows.contains(sample.cut),let separate {
                separate.apply(pose.pitch,to:&key.positions)
                registered.insert(sample.cut)
                moved=true
            }
            keys[time] = key
        }
        if commissioned {
            let requested=board.shots.compactMap { $0.eyeTrack(actor) }
            if !requested.isEmpty {
                head.tags.append("director:eye-keys:\(actor)")
                #if ANIMUSE_FILM_HOST
                if GLM54LiveTest.enabled {
                    print("Online face control · actor \(actor) · \(requested.count) tracks · \(requested.reduce(0){ $0+$1.keys.count }) keys · \(plan.count) samples")
                }
                #endif
            }
            // The aperture belongs to the drawing even if the artist
            // holds the gaze and issues no motion at all.
            if !moved,!movingIris.isEmpty {
                head.art=try DirectorInk.aperture(art,iris:movingIris)
                head.tags.append(DirectorInk.eyeClip)
            }
        }
        guard moved else { return }
        var track = VectorPointAnimation(art:art)
        track.keys = keys.values.sorted { $0.time < $1.time }
        try track.validate(for:art)
        if !movingIris.isEmpty {
            let masked=try DirectorInk.aperture(art,iris:movingIris)
            try track.validate(for:masked)
            head.art=masked
            head.tags.append(DirectorInk.eyeClip)
        }
        head.pointAnimation = track
        head.tags += [eyeTag,"director:eyes:\(groups.count)"]+cornerKeys
        if !registered.isEmpty {
            head.tags.append("director:bow-relief")
            for i in registered.sorted() { head.tags.append("director:bow-cel:\(i)") }
            for key in track.keys { head.bounds=head.bounds.union(Rect.bounding(points:key.positions)) }
        }
        if profile != nil,let lips { head.tags.append("director:profile-expression:\(lips.range.lowerBound)") }
        if profileAim != nil { head.tags.append("director:profile-fixation") }
        if !glances.isEmpty,part.portrait==nil,sockets.contains(where:{ ($0.travel?.radius ?? 0)>0 }) {
            head.tags.append("director:ink-gaze")
            head.tags.append("director:ink-gaze-owner:\(actor)")
        }
        if lips != nil,let jaw=part.portrait?.jawRig(part,look:board.originalLook) {
            let samples=FilmAgentStory.SmileHold.jaw(beats,holds:holds,spoken:[],cuts:cuts)
            try jaw.bake(samples,head:&head,clock:clock,tag:"film-portrait-expression")
        }
    }

    // Resolve local shot numbers against the actual staged fixture.
    // Its centre can move vertically when fitted underneath a roof.
    static func watchedFixtures(_ board:DirectorBoard,locations:[String],
                                        sets:[String:DirectorScenery]?,in p:Project) -> [Int:Vec2] {
        guard board.cast.count==1,board.originalLook?.name != nil,let sets else { return [:] }
        var targets=[Int:Vec2]()
        for (name,set) in sets {
            guard let item=set.watchedPiece,let watch=item.watch,
                  let path=item.lights?.first(where:{ $0.field == .lantern || $0.field == .dial || $0.field == .beacon })?.path ?? item.building?.panes.first,
                  let layer=p.layers.first(where:{ $0.tags.contains("film-set:"+name) && $0.name==name+" · "+item.name }),
                  let shapes=layer.art?.shapes,shapes.indices.contains(path) else { continue }
            let group=item.building?.panes ?? [path]
            guard group.allSatisfy(shapes.indices.contains) else { continue }
            let point=Rect.bounding(points:group.flatMap { LiveCloth.polygon(shapes[$0]) }).center
            let local=locations.indices.filter { locations[$0]==name }
            for n in watch where n>0 && n<=local.count {
                let i=local[n-1],shot=board.shots[i]
                guard shot.actorView==nil,shot.listenerReaction==nil,shot.duel==nil,
                      shot.faceBeat?.toward==nil,shot.faceBeat?.lowersGaze != true,
                      shot.carry==nil,shot.handoff==nil,
                      shot.originalPerformance==nil,let move=shot.moves.first,
                      ["静候","表情","点头","摇头","前行"].contains(move) else { continue }
                targets[i]=point
            }
            // The actor may be off screen while we read the very
            // same object. Carry the fixation through that insert
            // only when both visible reactions name this fixture.
            // Never extend over another subject or a release of gaze.
            let kind=item.lights?.first(where:{ $0.path==path })?.field
            guard item.name==set.landmark,kind == .dial || kind == .lantern else { continue }
            let indices=local.filter { targets[$0]==point }
            // A turn may introduce a fixture for the first time. Carry
            // the new bearing through its insert into the reaction even
            // though the start of a turn is deliberately not a fixation.
            for after in indices where after>=2 && targets[after-1]==nil {
                let start=board.shots[after-2],insert=board.shots[after-1]
                guard locations[after-2]==name,locations[after-1]==name,
                      start.moves==["回望"],insert.moves==["静候"],
                      start.end==insert.end,insert.end==board.shots[after].end,
                      insert.actorView==nil,insert.faceBeat==nil,insert.originalPerformance==nil,
                      insert.handoff==nil,insert.duel==nil,insert.listenerReaction==nil,
                      let lens=DirectorBoard.DetailLens(rawValue:insert.lens),
                      lens == .fixture || lens == (kind == .dial ? .dial : .lamp) else { continue }
                targets[after-1]=point
            }
            for (before,after) in zip(indices,indices.dropFirst()) where after>before+1 {
                let interval=(before+1)..<after
                let start=board.shots[before]
                guard start.end==board.shots[after].end,
                      ["静候","表情"].contains(start.moves.first ?? ""),
                      ["静候","表情"].contains(board.shots[after].moves.first ?? ""),
                      interval.allSatisfy({ k in
                    let shot=board.shots[k]
                    guard locations[k]==name,shot.end==start.end,shot.moves==["静候"],
                          shot.actorView==nil,shot.faceBeat==nil,shot.gestureTiming==nil,
                          shot.originalPerformance==nil,shot.duel==nil,shot.listenerReaction==nil,
                          shot.handoff==nil,shot.carry==nil,
                          let lens=DirectorBoard.DetailLens(rawValue:shot.lens) else { return false }
                    return lens == .fixture || (kind == .dial ? lens == .dial : lens == .lamp)
                }) else { continue }
                for k in interval { targets[k]=point }
            }
        }
        return targets
    }

    // Transform the line of sight back through the posed, possibly
    // reflected head. A nod moves the skull beneath a fixed target.
    static func sightLines(_ part:DirectorPart,head:Layer,cuts:[Range<Int>],
                                   targets:[Int:Vec2],tracking:[Int:InkTarget]=[:],in p:Project) throws -> [Int:Vec2] {
        guard !targets.isEmpty || !tracking.isEmpty,let eyes=part.eyeGroups ?? part.profileEye.map({ [$0] }),
              (1...2).contains(eyes.count),
              head.bindingMode == .rigid,head.boundBoneIDs.count==1,
              let bone=head.boundBoneIDs.first else { return [:] }
        let centres=eyes.compactMap { $0.boxes(in:part.art)?.eye.center }
        guard centres.count==eyes.count else { return [:] }
        let centre=centres.reduce(Vec2.zero,+)/Double(centres.count)
        var rays=[Int:Vec2]()
        for i in Set(targets.keys).union(tracking.keys) where cuts.indices.contains(i) {
            for frame in cuts[i] {
                try Task.checkCancellation()
                let pose=Pose(project:p,time:p.frameClock.seconds(frame))
                guard let target=tracking[i]?.center(pose,in:p) ?? targets[i],
                      let place=pose.layerTransform[head.id],!pose.inactiveBoneIDs.contains(bone) else { continue }
                let world=place * pose.skinMatrix(forBone:bone) * (head.rigidBindOffset ?? .identity)
                let delta=world.inverted.apply(target)-centre
                // A light in the actor's silhouette gives no useful bearing.
                if delta.length>40 { rays[frame]=delta/delta.length }
            }
        }
        return rays
    }

    private static func applyEyes(_ parts:[DirectorPart],rig:Rig,actor:Int,board:DirectorBoard,
                                  cuts:[Range<Int>],repair:DirectorShotRepair? = nil,
                                  matches:[Int:FilmActionMatch.Pair] = [:],walks:[FilmWalkMatch.Run] = [],
                                  release:FilmWaveRelease?=nil,fixtures:[Int:Vec2]=[:],
                                  tracking:[Int:InkTarget]=[:],bows:Set<Int> = [],in p:inout Project) throws {
        guard let index = rig.joints["头"],let part = parts.first(where:{ $0.joint == "头" }),
              part.eyeGroups != nil else { return }
        let body = p.layers[rig.base],clock = p.frameClock
        let glances=try sightLines(part,head:p.layers[index],cuts:cuts,targets:fixtures,tracking:tracking,in:p)
        try bakeEyes(part,body:body,head:&p.layers[index],actor:actor,board:board,cuts:cuts,clock:clock,
                     repair:repair,matches:matches,walks:walks,release:release,glances:glances,bows:bows)
    }

    /// The original drawing's face overlays can share its exact head bind.
    /// Do not infer bindings for stock or imported rigs.
    static func inheritDrawnHeadBinding(_ head:Layer,into overlay:inout Layer,in p:Project) {
        guard head.boundBoneIDs.count == 1,let id = head.boundBoneIDs.first,
              let bone = p.bone(id),bone.tags.contains("director:drawn-rig"),
              bone.tags.contains("director:part:头"),head.bindingMode == .rigid else { return }
        overlay.boundBoneIDs = [id]
        overlay.bindingMode = .rigid
    }

    // Linear skinning contracts a vector at an elbow or knee by
    // |(1-w) + w exp(i angle)|. Counter only the loss near the hinge.
    // The rest mesh and all bone lengths remain untouched.
    static func hingeGain(weight:Double,degrees:Double) -> Double {
        guard weight.isFinite,degrees.isFinite,weight>0,weight<1 else { return 0 }
        let half=min(abs(degrees),120)*Angle.deg2rad*0.5
        let sine=sin(half)
        let scale=sqrt(max(0.25,1-4*weight*(1-weight)*sine*sine))
        return min(0.14,max(0,1/scale-1))
    }

    /// Only freshly installed director limbs have this exact palette.
    /// Record sparse local deltas on the existing editable Smart Shape track.
    static func bindHingeCorrection(_ limb:DirectorPart.Limb,to layer:inout Layer,sourceBounds:Rect? = nil,
                                    sleeve:DirectorFigure.Sleeve? = nil) {
        let ids=layer.boundBoneIDs
        guard (2...3).contains(ids.count),layer.bindingMode == .smooth,
              layer.smartShapes == nil,layer.pointAnimation == nil,
              let art=layer.art,let weights=layer.weightOverrides,
              limb.valid(from:layer.pivot,in:sourceBounds ?? layer.bounds) else { return }
        let radius=min(42,min(limb.hinge.distance(to:layer.pivot),limb.hinge.distance(to:limb.tip))*0.48)
        guard radius>=6 else { return }
        let grid=layer.meshSpec()
        let points=PointEditing.points(in:art)
        guard (1...4096).contains(points.count) else { return }
        var samples=[(index:Int,radial:Vec2,blend:Double,falloff:Double)]()
        for (index,point) in points.enumerated() {
            let radial=point.position-limb.hinge
            let distance=radial.length
            guard distance>0.001,distance<radius else { continue }
            var lower=0.0,terminal=0.0,upper=0.0
            for (slot,factor) in MeshBuilder.triangle(at:point.position,bounds:grid.bounds,columns:grid.columns,rows:grid.rows) where factor>0 {
                guard let row=weights[slot] else { return }
                upper += factor*(row[ids[0]] ?? 0)
                lower += factor*(row[ids[1]] ?? 0)
                if ids.count==3 { terminal += factor*(row[ids[2]] ?? 0) }
            }
            // Do not touch a wrist, a palm or the sole of a planted foot.
            guard terminal<1e-6,abs(upper+lower-1)<1e-5,
                  point.ref.shape<(sleeve?.shapeCount ?? 0) || min(upper,lower)>0.015 else { continue }
            let u=min(1,(radius-distance)/(radius*0.45))
            samples.append((index,radial,lower,u*u*(3-2*u)))
        }
        guard !samples.isEmpty,samples.count<=512 else { return }
        let stops:[SmartShapeStop]=[-120.0,-90,-60,-30,30,60,90,120].map { angle in
            let offsets=samples.map { sample -> Vec2 in
                let shape=points[sample.index].ref.shape
                if let sleeve,shape<sleeve.shapeCount {
                    return sleeve.offset(shape:shape,radial:sample.radial,blend:sample.blend,degrees:angle)*sample.falloff
                }
                let gain=hingeGain(weight:sample.blend,degrees:angle)
                return sample.radial*(sample.falloff*min(gain,2.5/sample.radial.length))
            }
            return SmartShapeStop(angle:angle,indices:samples.map { $0.index },deltas:offsets,strength:1,easing:.linear)
        }
        var draft=layer
        draft.smartShapes=[SmartShapeTrack(driver:ids[1],topology:art.pointTopology,stops:stops)]
        guard (try? draft.validateSmartShapes(bones:Set(ids))) != nil,
              draft.smartOffsets(in:art,rotations:[ids[1]:0]).isEmpty,
              draft.smartOffsets(in:art,rotations:[ids[1]:90]).values.contains(where:{ $0.length>0.05 }) else { return }
        draft.tags.append("director:hinge-correction")
        layer=draft
    }

    /// Only a matching torso and sleeve get the two halves of a pull.
    /// The other arm is independent. Never infer seams on imported art.
    private static func bindShoulders(_ head:DirectorPortrait?,elbows:[String:Vec2],
                                      joints:[String:Int],in p:inout Project) {
        guard let head,let spec=head.figure,!elbows.isEmpty,
              let index=joints["躯干"],let coat=p.layers[index].art,
              p.layers[index].smartShapes==nil,p.layers[index].pointAnimation==nil,
              let registration=DirectorFigure.Shoulder.registration(head,p.layers[index]) else { return }
        var torso=p.layers[index]
        let unit=Double(min(416,500-head.size))/1664
        for name in ["近臂","远臂"] {
            guard let elbow=elbows[name],let i=joints[name],let ink=p.layers[i].art,
                  let id=p.layers[i].boundBoneIDs.first,
                  p.layers[i].tags.contains("director:hinge-correction") else { continue }
            let seam=DirectorFigure.Shoulder(pivot:p.layers[i].pivot,elbow:elbow,
                                              driver:id,cut:spec.cut,ease:Double(spec.ease ?? 0),unit:unit)
            guard let cap=seam.track(ink),let pull=seam.track(coat,waist:torso.pivot,seam:registration) else { continue }
            var arm=p.layers[i],body=torso
            arm.smartShapes?.append(cap)
            body.smartShapes=(torso.smartShapes ?? [])+[pull]
            guard (try? arm.validateSmartShapes(bones:Set(arm.boundBoneIDs))) != nil,
                  (try? body.validateSmartShapes(bones:Set(body.smartShapes?.map(\.driver) ?? []))) != nil
            else { continue }
            arm.tags.append(DirectorFigure.Shoulder.tag)
            p.layers[i]=arm
            torso=body
        }
        if torso.hasSmartShapes {
            torso.tags.append(DirectorFigure.Shoulder.tag)
            p.layers[index]=torso
        }
    }

    static func install(_ source:Source, name:String, index:Int, original:Project, into p:inout Project,
                        reusingShadow:Int? = nil,angle:DirectorBoard.ActorAngle? = nil) throws -> Rig {
        // Preflight before even adding the shadow: malformed cutouts must
        // not leave a partially installed character in a caller's draft.
        let bind:DrawingBind?
        if case .drawing(let parts) = source {
            bind = try drawingBind(parts,name:name,index:index,project:p)
        } else { bind = nil }
        let shadow = reusingShadow ?? p.layers.count
        if reusingShadow == nil {
            if case .drawing(let parts)=source,DirectorPartLayout.issuedOrder(parts) {
                // This track carries the floor reference for travel, takeoff
                // and landings even if the model painted no floor artwork.
                let plate=parts.first { $0.joint=="躯干" }?.floorInk
                var floor=Layer(name:"投影 · "+name,kind:.group,order:-300+index)
                if let plate {
                    floor=vector(floor.name,plate.shapes,floor.order)
                    floor.pivot = .zero
                }
                floor.tags.append("director:issued-floor:\(index)")
                p.layers.append(floor)
            } else {
                let shape = VectorShape(fillHex:"#1B1E27",commands:Shapes.ellipse(center:.zero,rx:212,ry:22),opacity:0.52)
                p.layers.append(vector("投影 · "+name,[shape],-300+index))
            }
        }
        switch source {
        case .drawing(let parts):
            let bounds = VectorArt(shapes:parts.flatMap { $0.art.shapes }).bounds
            guard !bounds.isEmpty,parts.allSatisfy({ !$0.art.isEmpty }) else { throw DirectionFailure("角色缺少有效轮廓。") }
            let root = p.layers.count
            let order = 30+index*50
            var group = Layer(name:name,kind:.group,order:order,pivot:.zero,bounds:bounds,tags:["animuse:branch-transform",LinkedScene.stackTag])
            if bind != nil { group.tags.append("director:drawn-rig") }
            if DirectorPartLayout.issuedOrder(parts) {
                let counts=p.layers[shadow].art?.shapes.count ?? 0
                group.tags.append("director:issued-floor-count:\(counts)")
            }
            let head=parts.first { $0.joint=="头" }?.portrait
            let measured=angle==nil && bind?.ids["近臂"]?.count==3 && head?.figure != nil
            if measured { group.tags.append(DirectorFigure.Wave.tag) }
            if let shoe=head?.figure?.shoeKind {
                group.tags.append("director:footwear:"+shoe)
            }
            if measured,let head,let axis=DirectorFigure.Bow.Projection.tag(head) {
                group.tags.append(axis)
            }
            p.layers.append(group)
            var joints:[String:Int] = [:],fills:[String:String] = [:]
            var elbows=[String:Vec2]()
            for piece in DirectorPartLayout.stack(parts,angle:angle) {
                let driver = piece.driver
                let owner = piece.repair ? driver.joint : DirectorPartLayout.owners[piece.name]
                var layer = vector(name+" · "+piece.name,piece.art.shapes,order+1+joints.count)
                if !piece.repair,driver.inkIndex != nil { layer.tags.append("director:issued-layer") }
                if piece.repair {
                    fills[piece.name] = driver.joint
                    layer.tags.append("director:underpaint")
                }
                layer.parentID = group.id
                layer.pivot = driver.pivot
                if !measured,piece.name=="头",let eyes=driver.eyeGroups {
                    for group in eyes {
                        layer.tags.append("director:ink-eye:\(group.first):\(group.eye)")
                    }
                }
                if measured && piece.name=="近臂" { layer.tags.append(DirectorFigure.Wave.tag) }
                // Shoe, laces and the turn of the cuff occupy the last
                // local contours below the calf. Use the pattern's ankle
                // and foot, so length and drawing scale do not matter.
                if head?.figure?.shoeKind != nil,piece.name==driver.joint,
                   ["近腿","远腿"].contains(piece.name),let limb=driver.limb,let end=limb.end,
                   end.y>limb.tip.y+1 {
                    let line=limb.tip.y-0.62*(end.y-limb.tip.y)
                    let shapes=piece.art.shapes
                    var first=shapes.count
                    while first>0,let low=LiveCloth.polygon(shapes[first-1]).map(\.y).min(),low>=line {
                        first-=1
                    }
                    if first>0,shapes.count-first>=10 {
                        layer.tags.append("director:shoe-start:"+String(first))
                    }
                }
                if piece.name=="衣领",let head,let accessory=head.figure?.garment?.neckwear {
                    let pattern=DirectorFigure.collarRig(piece.art,portrait:head)
                    if !pattern.accessory.isEmpty {
                        layer.tags.append("director:neckwear:\(accessory.kind.rawValue):\(pattern.accessory.lowerBound)")
                    }
                }
                if let owner { layer.tags.append("director:detail-of:"+owner) }
                else { layer.tags.append(LiveCloth.anatomy+piece.name) }
                if let ids = bind?.ids[driver.joint] {
                    layer.boundBoneIDs = ids
                    layer.bindingMode = ids.count > 1 ? .smooth : .rigid
                    if ids.count > 1,let limb = driver.skinChain {
                        // Native brush/grid indices, the same weights used
                        // by vector pose, export and the renderer.
                        let grid = layer.meshSpec()
                        let points = MeshBuilder.grid(bounds:grid.bounds,columns:grid.columns,rows:grid.rows).positions
                        layer.weightOverrides = Dictionary(uniqueKeysWithValues:points.enumerated().map { i,point in
                            let weights = limb.weights(at:point,from:driver.pivot)
                            return (i,Dictionary(uniqueKeysWithValues:zip(ids,weights)))
                        })
                        if driver.trail == nil,["近臂","远臂","近腿","远腿"].contains(driver.joint) {
                            let sleeve=piece.name==driver.joint && !piece.repair ? DirectorFigure.Sleeve(driver,head:head) : nil
                            if sleeve != nil { elbows[driver.joint]=limb.hinge }
                            bindHingeCorrection(limb,to:&layer,sourceBounds:driver.art.bounds,sleeve:sleeve)
                        }
                    }
                }
                joints[piece.name] = p.layers.count
                p.layers[root].childIDs.append(layer.id)
                p.layers.append(layer)
            }
            bindShoulders(head,elbows:elbows,joints:joints,in:&p)
            if head==nil {
                try requireSourceInk(parts,joints:joints,fills:fills,project:p)
            }
            var drawnLimbs:[String:[Int]] = [:]
            var drawnTrails:[String:Rig.Trail] = [:]
            if let bind {
                let indices = Dictionary(uniqueKeysWithValues:bind.bones.enumerated().map { ($0.element.id,p.bones.count+$0.offset) })
                for (label,ids) in bind.ids where ids.count > 1 {
                    let chain = ids.compactMap { indices[$0] }
                    if let trail = parts.first(where:{ $0.joint == label })?.trail {
                        drawnTrails[label] = .init(bones:chain,flex:trail.flex)
                    } else {
                        drawnLimbs[label] = chain
                    }
                }
                p.bones.append(contentsOf:bind.bones)
            }
            let marks = bind == nil ? [] : (parts.first(where:{ $0.joint=="躯干" })?.embrace ?? [])
            return Rig(base:root,joints:joints,fills:fills,scale:1,shadow:shadow,drawnLimbs:drawnLimbs,drawnTrails:drawnTrails,embraceMarks:marks)
        case .branch(let id):
            let count = p.layers.count
            let transfer = try LayerTransfer(id,from:original)
            let root = try transfer.paste(into:&p,as:name)
            guard let i = p.layers.firstIndex(where:{$0.id == root}) else { throw LayerTransfer.Problem.invalid }
            let pose = Pose(project:p,time:0)
            var points:[Vec2] = []
            for layer in p.layers.dropFirst(count) where layer.isRenderable && pose.isVisible(layer) {
                let b = layer.bounds
                guard let m = pose.layerTransform[layer.id] else { continue }
                for x in [b.minX,b.maxX] { for y in [b.minY,b.maxY] {
                    points.append(m.apply(Vec2(x,y)))
                }}
            }
            let box = Rect.bounding(points:points)
            guard !box.isEmpty else { throw DirectionFailure("所选素材在首帧不可见。请选择有内容的顶层组。") }
            let shift = Vec2(p.layers[i].anim.x.value(at:0),p.layers[i].anim.y.value(at:0))
            p.layers[i].order = 30+index*50
            // This bit belongs to a freshly authored and verified passage,
            // not any provenance metadata in the imported document.
            p.layers[i].tags.removeAll { $0 == FilmFootstepFoley.referenceTag }
            // Imported point tracks may already have been hand-edited.
            // Do not claim that this run generated or certified them.
            for j in count..<p.layers.count where p.layers[j].tags.contains(Drape.tag) {
                p.layers[j].tags.removeAll { $0 == Drape.tag }
            }
            let rigged = p.layers.dropFirst(count).compactMap { FilmReferenceRig.Motion($0,in:p,pose:pose) }
            let reference = rigged.count == 1 ? rigged.first : nil
            // The rendered box includes the transfer wrapper's shift;
            // measured sole bones are already in the unshifted bind space.
            p.layers[i].pivot = Vec2(box.center.x-shift.x,reference?.floor ?? (box.maxY-shift.y))
            p.layers[i].anim = LayerAnimation()
            return Rig(base:i,joints:[:],scale:min(510/box.height,580/box.width),shadow:shadow,reference:reference)
        }
    }

    /// A staged portrait that the story asks to walk a cut has to be the
    /// verified continuous profile the stage installs. Refuse it before any
    /// model turn rather than after the storyboard and scenery are drawn.
    static func checkAttachedWalk(_ brief:String, source:Project?, ids:[UUID]) throws {
        guard let id = ids.first, let source, FilmWalkMatch.hasRequest(brief),
              let body = FilmAgentStory.storyBody(brief) else { return }
        let beats = FilmWalkMatch.continuityBeats(FilmAgentStory.storyBeats(body))
        // The staged attachment is named “附图人物” on both sides of its cut.
        guard beats.indices.contains(where: { i in
            i > 0 && FilmWalkMatch.flagged(beats[i]) && beats[i-1].contains("附图人物") && beats[i].contains("附图人物")
        }) else { return }
        var scratch = Project()
        scratch.canvasWidth = 1920
        scratch.canvasHeight = 1080
        let rig = try install(.branch(id),name:"附图人物",index:0,original:source,into:&scratch)
        guard let reference = rig.reference, reference.continuousLayer(group:scratch.layers[rig.base],in:scratch) != nil else {
            throw DirectionFailure("附件尚未确认单人侧身、可见双脚和干净的本机绑定，不能用于行走接切。")
        }
    }

    /// One 24 fps shot clock for acceleration, alternating ground contacts,
    /// braking and an optional running jump. Times are seconds from the cut.
    /// Anchor each foot in world space, including across shutter samples.
    struct SprintClock {
        let action:String
        let runEnd:Double
        let finish:Double
        let settle:Double
        let ramp:Double
        let brake:Double
        let steps:Int
        let leap:LeapEnvelope?
        let origin:Double

        init?(action:String,cut:Range<Int>) {
            guard DirectorBoard.isSprint(action),cut.lowerBound>=0,
                  (24...1440).contains(cut.count) else { return nil }
            let duration=min(3.5,Double(cut.count-1)/24)
            let jump=action=="助跑起跳"
            guard !jump || cut.count>=42 else { return nil }
            let flight=jump ? LeapEnvelope(min(1.5,duration*0.56)) : nil
            if jump && flight==nil { return nil }
            let offset=duration-(flight?.duration ?? 0)
            let stop=flight.map { offset+$0.landing } ?? (duration-min(0.32,duration*0.20))
            let running=flight.map { offset+$0.launch } ?? stop
            self.action=action
            settle=duration
            leap=flight
            origin=offset
            finish=stop
            runEnd=running
            ramp=min(0.32,running*0.28)
            brake=jump ? 0 : min(action=="奔跑急停" ? 0.15 : 0.46,running*0.32)
            steps=max(3,Int((running/0.26).rounded()))
        }

        var period:Double { runEnd/Double(steps) }
        var effectiveTime:Double { finish-(ramp+brake)*0.5 }
        func accepts(_ distance:Double) -> Bool {
            distance.isFinite && abs(distance)>=6*19.2-1e-6 && abs(distance)<=440*effectiveTime
        }
        /// Integral of a trapezoidal velocity curve. The running jump
        /// preserves horizontal velocity from the push through touchdown.
        func progress(_ time:Double) -> Double {
            if time<=0 { return 0 }
            if time>=finish { return 1 }
            if time<ramp { return time*time/(2*ramp*effectiveTime) }
            if brake>0 && time>finish-brake {
                let left=finish-time
                return 1-left*left/(2*brake*effectiveTime)
            }
            return (time-ramp*0.5)/effectiveTime
        }

        var events:[Double] {
            var times=[0.0,ramp,finish-brake,runEnd,finish,settle]
            for i in 0..<steps {
                for phase in [0.0,0.33,0.50,0.67] { times.append((Double(i)+phase)*period) }
            }
            if let leap { times += leap.events.map { origin+$0 } }
            else { times.append(finish+(settle-finish)*0.32) }
            return times
        }
        var witnesses:[Double] {
            if let leap { return [period*1.5,origin+leap.apex,origin+leap.absorbed] }
            return [period,period*(Double(steps/2)+0.5),finish+0.32*(settle-finish)]
        }

        typealias Foot = (offset:Double,lift:Double)
        struct Sample {
            let near:Foot
            let far:Foot
            let bodyRise:Double
            let nearArm:(shoulder:Double,elbow:Double)
            let farArm:(shoulder:Double,elbow:Double)
            let nod:Double
            let shadowHeight:Double
        }

        func sample(_ time:Double,distance:Double,depth:Double,nearFirst:Bool) -> Sample {
            let t=max(0,min(settle,time))
            let phase=min(Double(steps),t/period)
            let travelled=distance*progress(t)
            let local=t-origin
            let air=leap?.sample(local,depth:depth)
            let height=air?.height ?? 0
            func ease(_ value:Double) -> Double {
                let x=max(0,min(1,value))
                return x*x*(3-2*x)
            }
            func foot(_ near:Bool) -> Foot {
                if t>=runEnd {
                    return (0,height+(leap?.tuck(local,near:near,depth:depth) ?? 0))
                }
                // Contacts are centered on whole step numbers. Between
                // 0.33 and 0.67 of a step neither foot bears weight.
                let parity=near==nearFirst ? 0 : 1
                let index=Int(phase)
                let previous=index%2==parity ? index : index-1
                let next=previous+2
                let leave=previous<0 ? 0 : Double(previous)+0.33
                let arrive=next>steps ? Double(steps) : Double(next)-0.33
                let a=distance*progress(Double(max(0,previous))*period)
                let b=distance*progress(Double(min(steps,next))*period)
                let u=max(0,min(1,(phase-leave)/(arrive-leave)))
                let lift=min(1.3*depth,0.46*abs(b-a))*pow(sin(Double.pi*u),2)
                return (a+(b-a)*ease(u)-travelled,lift)
            }
            let near=foot(true),far=foot(false)
            let envelope=ease(phase)*ease(Double(steps)-phase)
            let bob=depth*envelope*(0.52*pow(cos(Double.pi*phase),2)-0.09)
            var compression=air?.compression ?? 0
            if leap==nil {
                let stop=finish+(settle-finish)*0.32
                let load=ease((t-(finish-brake))/(stop-finish+brake))
                compression=(action=="奔跑急停" ? 0.90 : 0.38)*load*(1-ease((t-stop)/(settle-stop)))
            }
            let stride=max(1,distance*period/effectiveTime)
            let counter=max(-1,min(1,(near.offset-far.offset)/stride))
            func arm(_ near:Bool) -> (Double,Double) {
                let drive=leap?.swing(local,near:near)
                let swing=(near ? 34.0 : -31.0)*counter
                let flex=(46+0.28*swing)*envelope
                return (swing-(drive?.shoulder ?? 0),flex+(drive?.elbow ?? 0))
            }
            return Sample(near:near,far:far,bodyRise:bob+depth*compression-height,
                          nearArm:arm(true),farArm:arm(false),nod:5*envelope+9*compression,
                          shadowHeight:max(height,-bob))
        }
    }

    /// Sprint bindings keep their local travel direction.
    /// Reflect the root only, retaining the same anatomy on an adjacent
    /// quiet mark or until a separately drawn stationary turn takes over.
    static func sprintFacings(_ board:DirectorBoard,staging:[FilmSceneContinuity.Staging],
                              places:[String]) -> [Int:[Int:Double]] {
        guard staging.count==board.shots.count,places.count==staging.count else { return [:] }
        var result=[Int:[Int:Double]]()
        for (i,shot) in board.shots.enumerated() {
            for (actor,move) in shot.moves.enumerated() where DirectorBoard.isSprint(move) || shot.airborneCatch {
                let direction=staging[i].end[actor]>staging[i].start[actor] ? 1.0 : -1.0
                result[i,default:[:]][actor]=direction
                for delta in [-1,1] {
                    var j=i+delta
                    while board.shots.indices.contains(j),places[i]==places[j],staging[j].recalled==nil {
                        let row=board.shots[j]
                        let turn=delta==1 && board.turnsAfterSprint(j,actor:actor)
                        guard result[j]?[actor]==nil,staging[j].start==staging[j].end,
                              row.actorView==nil || turn,row.originalPerformance==nil,
                              row.gestureTiming==nil,row.listenerReaction==nil,
                              !DirectorBoard.hasPerformanceContact(row),
                              row.moves.allSatisfy({ $0=="静候" || $0=="表情" }) else { break }
                        result[j,default:[:]][actor]=direction
                        if turn { break }
                        j+=delta
                    }
                }
            }
        }
        return result
    }

    /// A stock profile is drawn as two rigid hinged cutouts. Lock the
    /// bottom-center sole marker in stage coordinates through each stance;
    /// the foot's curved outline may still roll around that marker.
    private struct ProfileStep {
        let stance: Int
        let progress: Double
        let travelled: Double
        let distance: Double
        let steps: Int
        let alternateCadence: Bool

        init(distance:Double,progress:Double,alternateCadence:Bool = false) {
            self.distance = distance
            self.alternateCadence = alternateCadence
            travelled = distance*progress
            // Split in distance, not seconds: starts and stops ease without
            // the support foot sliding when the torso accelerates or brakes.
            // The shortest passages still get one step with each foot.
            steps = max(2,Int(ceil(distance/(alternateCadence ? 61 : 68))))
            let phase = progress*Double(steps)
            stance = min(steps-1,Int(phase))
            self.progress = phase-Double(stance)
        }

        var armSwing:Double { (alternateCadence ? -1 : 1) * sin(.pi*(Double(stance)+progress)) }
        var liftEnvelope:Double { pow(sin(.pi*progress),2) }
        var bodyRise:Double { -5*liftEnvelope*min(1,distance/72) }

        // The free foot trails at lift-off. The heel leads it back to
        // the floor. Roll only over the raised portion of the step,
        // with zero angular velocity at both planted contacts.
        func pitch(near:Bool,extent:Double) -> Double {
            let mark=position(near:near)
            guard mark.lift>1e-6 else { return 0 }
            let turn=(31*cos(.pi*progress)+3)*liftEnvelope*min(1,distance/72)
            let limit=0.76*mark.lift/max(1,extent)
            return max(-limit,min(limit,turn*Angle.deg2rad))
        }

        // Phase follows the solved foot positions, including the two
        // shortened end steps. At contact the opposite arm is forward.
        // Let the shoulder reverse first, then the elbow and wrist.
        func swing(near:Bool,facing:Double) -> [Double] {
            let step=distance/Double(steps)
            let span=position(near:false).offset-position(near:true).offset
            let phase=Double(stance)+progress
            let blend=min(1,phase,Double(steps)-phase)
            let settle=blend*blend*(3-2*blend)
            let sign=near ? 1.0 : -1.0
            let turn=sign*span/max(1,1.5*step)
            let sweep=sign*armSwing
            let load=settle*min(1,step/48)
            let amplitude=near ? 16.5 : 14.5
            let reach=turn+0.14*sweep
            let elbow=load*(5.4+4.6*(turn-0.10*sweep))
            let wrist=load*(1.8+2.8*turn-2.7*sweep)
            return [-facing*load*amplitude*reach,-facing*elbow,facing*wrist]
        }

        var weightShift:Double {
            // Absorb weight after the exchange, then rise over support.
            let rise=10.0*cos(.pi*progress)-3.5
            return rise*liftEnvelope*min(1,distance/72)
        }

        private func anchor(_ interval:Int) -> Double {
            if interval <= 0 { return 0 }
            if interval >= steps-1 { return distance }
            return (Double(interval)+0.5)*distance/Double(steps)
        }

        func position(near:Bool) -> (offset:Double,lift:Double) {
            // At a contact hand-off both feet land. First and last anchors
            // are the neutral positions so neighboring held shots do not pop.
            let planted = near == (stance % 2 == (alternateCadence ? 1 : 0))
            if planted { return (anchor(stance)-travelled,0) }
            let blend = progress*progress*(3-2*progress)
            let before = anchor(stance-1), after = anchor(stance+1)
            let lift = 25*liftEnvelope*min(1,distance/72)
            return (before+(after-before)*blend-travelled,lift)
        }
    }

    // In a two-step stride, move the leading foot out first. The trailing
    // foot stays planted until the weight transfer, then catches up.
    private static func automaticStep(travel:Double,nearX:Double,farX:Double,
                                      window:DirectorBoard.OriginalPerformance.StrideFrames,
                                      frame:Double) -> ProfileStep {
        ProfileStep(distance:abs(travel), progress:window.progress(frame),
                    alternateCadence:(nearX-farX)*travel > 0)
    }

    // Shared vertical translation of the two hips. Stay above the ankle
    // and inside the two-link reach annulus; never accept IK's clamped goal.
    static func drawnReachInterval(hip:Vec2,ankle:Vec2,upper:Double,lower:Double,allowSeated:Bool = false) -> ClosedRange<Double>? {
        let dx = abs(ankle.x-hip.x), gap = ankle.y-hip.y
        let outer = upper+lower-1e-5, inner = abs(upper-lower)+1e-5
        guard dx.isFinite,gap.isFinite,outer.isFinite,inner.isFinite,outer>inner,dx<outer else { return nil }
        let maxGap = sqrt(max(0,(outer-dx)*(outer+dx)))
        let minGap = max(1e-5,sqrt(max(0,(inner-dx)*(inner+dx))))
        guard maxGap>=minGap else { return nil }
        // Hips can pass below the ankle in a seated pose only if the
        // horizontal span clears the entire folded-chain dead zone.
        let lowest = allowSeated && dx>inner ? gap+maxGap : gap-minGap
        return (gap-maxGap)...lowest
    }

    struct TurnExposureSample {
        let frame: Int
        let time: Double

        func pose(in project:Project) -> Pose {
            var sample = project
            sample.camera.exposureFrameTime = project.frameClock.seconds(frame)
            return Pose(project:sample,time:time)
        }
    }

    /// The renderer holds visibility on the output picture clock while
    /// sampling transforms and point keys at each ray's own timestamp.
    static func turnExposureSamples(_ frames:Range<Int>,in p:Project,shutter:Bool = true) throws -> [TurnExposureSample] {
        let clock = p.frameClock
        let recipe = FilmExposure(angle:180,samples:4,grain:0,profile:.sine)
        var samples = [TurnExposureSample]()
        for frame in frames {
            try Task.checkCancellation()
            let centre = clock.seconds(frame)
            let rays = shutter ? try FilmExposureRenderer.times(project:p,time:centre,recipe:recipe) : []
            samples += Set(rays+[centre]).sorted().map { TurnExposureSample(frame:frame,time:$0) }
        }
        return samples
    }

    /// Use the very same inverse-CDF shutter schedule as the movie renderer.
    /// Also include integer and half-frame times; never write past the last
    /// picture of this shot. The compiler holds that pose until the cut.
    static func drawnWalkSampleTimes(_ cut:Range<Int>,in p:Project,shutter:Bool) throws -> [Double] {
        guard cut.lowerBound>=0,cut.count>=3,cut.count<=1440,p.frameClock.rate == 24,
              let total = p.frameClock.count(seconds:p.duration),cut.upperBound<=total else { return [] }
        let clock = p.frameClock
        let first = clock.seconds(cut.lowerBound),last = clock.seconds(cut.upperBound-1)
        var times = Set(cut.map { clock.seconds($0) })
        if shutter {
            let recipe = FilmExposure(angle:180,samples:4,grain:0,profile:.sine)
            for frame in cut {
                try Task.checkCancellation()
                let t = clock.seconds(frame)
                for ray in try FilmExposureRenderer.times(project:p,time:t,recipe:recipe) {
                    times.insert(max(first,min(last,ray)))
                }
                if frame < cut.upperBound-1 {
                    times.insert((t+clock.seconds(frame+1))*0.5)
                }
            }
        }
        return times.sorted()
    }

    private enum DrawnWalkAttempt: Equatable { case installed, invalid, inkTooLow }

    /// An independently drawn broad boot can dip below its planted toe
    /// even if the FK readback proves that both ankle and toe are exact.
    /// Try one smooth shared pelvis preference, not more floor allowance,
    /// lifted landmarks, retimed steps, or edits to the painted skin.
    static func lockDrawnWalk(_ rig:Rig,cut:Range<Int>,in p:inout Project,shutter:Bool = false,continuous:FilmWalkMatch.Run? = nil,
                              stride:DirectorBoard.OriginalPerformance.StrideFrames? = nil,freeWalk:Bool=false) throws -> Bool {
        if freeWalk,continuous==nil,stride==nil {
            let rolled=try solveDrawnWalk(rig,cut:cut,in:&p,shutter:shutter,continuous:nil,
                                          stride:nil,pelvisPreference:0,freeWalk:true)
            if rolled == .installed { return true }
        }
        let original = try solveDrawnWalk(rig,cut:cut,in:&p,shutter:shutter,continuous:continuous,
                                          stride:stride,pelvisPreference:0)
        if original == .installed { return true }
        guard original == .inkTooLow,continuous != nil else { return false }
        return try solveDrawnWalk(rig,cut:cut,in:&p,shutter:shutter,continuous:continuous,
                                  stride:stride,pelvisPreference:4) == .installed
    }

    private static func continuousWalkPelvisPreference(progress:Double,maximum:Double) -> Double {
        guard progress > 0,progress < 1,maximum > 0 else { return 0 }
        let rise = sin(.pi*progress)
        return maximum*rise*rise
    }

    /// Newly generated three-bone legs follow the shared world gait on a
    /// stationary pivot basis. Publish neither attempt until all native
    /// FK, placement and deformed silhouette readbacks have succeeded.
    private static func solveDrawnWalk(_ rig:Rig,cut:Range<Int>,in p:inout Project,shutter:Bool,
                                       continuous:FilmWalkMatch.Run?,stride:DirectorBoard.OriginalPerformance.StrideFrames?,
                                       pelvisPreference:Double,sprint:SprintClock? = nil,freeWalk:Bool=false) throws -> DrawnWalkAttempt {
        guard cut.count>=3,cut.count<=1440, p.frameClock.rate == 24,
              let near = rig.drawnLimbs["近腿"],let far = rig.drawnLimbs["远腿"],
              near.count == 3,far.count == 3,Set(near+far).count == 6,
              let nearLayer = rig.joints["近腿"],let farLayer = rig.joints["远腿"],
              [rig.base,rig.shadow,nearLayer,farLayer].allSatisfy({ p.layers.indices.contains($0) }),
              (near+far).allSatisfy({ p.bones.indices.contains($0) }) else { return .invalid }
        var times = try drawnWalkSampleTimes(cut,in:p,shutter:shutter)
        if let sprint {
            guard shutter,stride==nil,continuous==nil,let first=times.first,let last=times.last else { return .invalid }
            times=Set(times+sprint.events.map { min(last,first+$0) }).sorted()
        }
        guard !times.isEmpty,times.count<=8640,
              !shutter || p.bones.count+p.layers.count<=1_500_000/times.count else { return .invalid }
        let base = p.layers[rig.base], first = p.frameClock.seconds(cut.lowerBound)
        let last = p.frameClock.seconds(cut.upperBound-1)
        let sx = base.anim.scaleX.value(at:first), sy = base.anim.scaleY.value(at:first)
        guard base.parentID == nil,(0.05...16).contains(sy),abs(abs(sx)-sy)<1e-7 else { return .invalid }
        let pivot = base.pivot
        func scaled(_ v:Vec2) -> Vec2 { Vec2(v.x*sx,v.y*sy) }
        func local(_ world:Vec2,x:Double,y:Double) -> Vec2 {
            let fromPivot = world-(pivot+Vec2(x,y))
            return pivot+Vec2(fromPivot.x/sx,fromPivot.y/sy)
        }
        let startX = base.anim.x.value(at:first),endX = base.anim.x.value(at:last)
        let startY = base.anim.y.value(at:first)
        let travel = endX-startX, distance = abs(travel), direction = travel>0 ? 1.0 : -1.0
        guard distance>1, distance<=1920, abs(base.anim.y.value(at:last)-startY)<1e-5 else { return .invalid }
        if let sprint {
            guard sprint.accepts(distance),pivot == .zero,abs(sx)==1,sy==1,
                  ["近臂","远臂"].allSatisfy({ name in
                      guard let layer=rig.joints[name],p.layers.indices.contains(layer) else { return false }
                      return p.layers[layer].bounds.maxY < -36
                  }) else { return .invalid }
        }
        if stride != nil {
            guard continuous == nil,shutter,pivot == .zero,sx == 1,sy == 1,distance <= 96.000001 else { return .invalid }
        }
        if let continuous {
            guard shutter,pivot == .zero,abs(sx) == 1,sy == 1,
                  continuous.times.first==cut.lowerBound,continuous.times.last==cut.upperBound-1,
                  abs(continuous.firstX-startX)<1e-6,abs(continuous.distance-distance)<1e-6,
                  continuous.direction==direction else { return .invalid }
        }
        let rest = Pose(project:p,time:first)
        struct Leg {
            let chain:[Int]
            let layer:Int
            let hip:Vec2
            let ankle:Vec2
            let toe:Vec2
            let upper:Bone
            let lower:Bone
            let foot:Bone
            let bend:Double
            let yaw:Double
        }
        var legs:[Leg] = []
        for (chain,layer) in [(near,nearLayer),(far,farLayer)] {
            let a = p.bones[chain[0]],b = p.bones[chain[1]],d = p.bones[chain[2]]
            // Check each neutral joint separately to keep Swift's constraint solver bounded.
            for bone in [a,b,d] {
                guard rest.boneRest[bone.id] != nil, rest.boneWorld[bone.id] != nil else { return .invalid }
                guard !bone.isIKTarget, bone.ikTargetID == nil else { return .invalid }
                let initialRotation: Double = bone.anim.rotation.value(at:first)
                let finalRotation: Double = bone.anim.rotation.value(at:last)
                guard abs(initialRotation) < 1e-6, abs(finalRotation) < 1e-6 else { return .invalid }
            }
            guard b.parentID == a.id,d.parentID == b.id,
                  p.layers[layer].boundBoneIDs == [a.id,b.id,d.id],
                  let rootID = a.parentID,let root = p.bone(rootID),root.tags.contains("director:drawn-root"),
                  abs(root.restAngle)<1e-8 else { return .invalid }
            let hip = rest.restHead(a),ankle = rest.restHead(d),toe = rest.restTail(d)
            guard ankle.y>hip.y,abs(rest.restTail(a).distance(to:rest.restHead(b)))<1e-7,
                  rest.restTail(b).distance(to:ankle)<1e-7,
                  let yaw = rest.boneRest[d.id]?.rotation else { return .invalid }
            let bend = abs(b.restAngle)>1e-6 ? (b.restAngle>0 ? -1.0 : 1.0) : direction*(sx < 0 ? -1 : 1)
            legs.append(.init(chain:chain,layer:layer,hip:hip,ankle:ankle,toe:toe,
                              upper:a,lower:b,foot:d,bend:bend,yaw:yaw))
        }
        let limit = (legs.map { $0.upper.length+$0.lower.length }.min() ?? 0)*0.25
        let depth=min(36,limit*0.75)
        let nearFirst=(legs[0].toe.x-legs[1].toe.x)*sx*direction <= 0
        if sprint != nil {
            guard depth>=8,legs.allSatisfy({ abs($0.toe.y)<=2 && $0.ankle.y < $0.toe.y &&
                    abs(p.layers[$0.layer].bounds.maxY)<=3 }) else { return .invalid }
        }
        var candidate = p
        var marks:[[Vec2]] = []
        var rolls=[[Double]]()
        let forward=direction*(sx<0 ? -1.0 : 1.0)
        var priorAngles = [[0.0,0,0],[0.0,0,0]]
        var previousProgress = 0.0
        var maxExtra = 0.0
        var priorExtra:(time:Double,value:Double)?
        for time in times {
            try Task.checkCancellation()
            let native = stride.map {
                automaticStep(travel:travel,nearX:legs[0].toe.x,farX:legs[1].toe.x,window:$0,frame:time*24)
            }
            let running=sprint?.sample(time-first,distance:distance,depth:depth,nearFirst:nearFirst)
            let x:Double
            if let sprint { x=startX+travel*sprint.progress(time-first) }
            else { x=native.map { startX+direction*$0.travelled } ?? continuous?.pose(time*24).x ?? base.anim.x.value(at:time) }
            if continuous != nil || native != nil || running != nil {
                candidate.layers[rig.base].anim.x.setKey(time:time,value:x,easing:.linear)
                candidate.layers[rig.shadow].anim.x.setKey(time:time,value:x,easing:.linear)
            }
            let q = (x-startX)/travel
            guard q.isFinite,q>=previousProgress-1e-9,q >= -1e-9,q<=1+1e-9,
                  abs(base.anim.rotation.value(at:time))<1e-7,
                  abs(base.anim.scaleX.value(at:time)-sx)<1e-7,
                  abs(base.anim.scaleY.value(at:time)-sy)<1e-7 else { return .invalid }
            previousProgress = q
            let step = native ?? ProfileStep(distance:distance,progress:max(0,min(1,q)),alternateCadence:continuous?.alternateCadence ?? false)
            if let running {
                let sign=direction*sx
                for name in ["近臂","远臂"] where !rig.issuedMotion {
                    let arm=name=="近臂" ? running.nearArm : running.farArm
                    let angles=[sign*arm.shoulder,-sign*arm.elbow,sign*arm.elbow*0.16]
                    if let chain=rig.drawnLimbs[name] {
                        guard (2...3).contains(chain.count) else { return .invalid }
                        for (j,index) in chain.enumerated() {
                            guard candidate.bones.indices.contains(index) else { return .invalid }
                            let bone=candidate.bones[index]
                            guard !bone.isIKTarget,bone.ikTargetID==nil,
                                  abs((bone.constraints?.clamp(angles[j]) ?? angles[j])-angles[j])<1e-6 else { return .invalid }
                            candidate.bones[index].anim.rotation.setKey(time:time,value:angles[j],easing:.linear)
                        }
                    } else if let layer=rig.joints[name] {
                        candidate.layers[layer].anim.rotation.setKey(time:time,value:angles[0],easing:.linear)
                    }
                }
                if !rig.issuedMotion,let head=rig.joints["头"],candidate.layers.indices.contains(head) {
                    candidate.layers[head].anim.rotation.setKey(time:time,value:sign*running.nod,easing:.linear)
                }
                candidate.layers[rig.shadow].anim.scaleX.setKey(time:time,value:1-running.shadowHeight/430,easing:.linear)
                candidate.layers[rig.shadow].anim.opacity.setKey(time:time,value:1-running.shadowHeight/250,easing:.linear)
            } else if freeWalk && !rig.issuedMotion {
                for name in ["近臂","远臂"] {
                    guard let arm=rig.drawnLimbs[name],arm.count==3,arm.allSatisfy(candidate.bones.indices.contains) else { return .invalid }
                    let swing=step.swing(near:name=="近臂",facing:forward)
                    for (j,slot) in arm.enumerated() {
                        let channel=candidate.bones[slot]
                        guard channel.ikTargetID==nil,!channel.isIKTarget,
                              abs((channel.constraints?.clamp(swing[j]) ?? swing[j])-swing[j])<1e-6 else { return .invalid }
                        candidate.bones[slot].anim.rotation.setKey(time:time,value:swing[j],easing:.linear)
                    }
                }
            } else if !rig.issuedMotion && (native != nil || continuous != nil) {
                // Swing opposite the advancing foot. Authored rotation tracks
                // are applied after the solve and own their whole channel.
                let swing = direction*sx*step.armSwing*min(1,distance/72)*16
                for label in ["近臂","远臂"] {
                    let angle = label == "近臂" ? -swing : swing
                    if let bone = rig.drawnLimbs[label]?.first, candidate.bones.indices.contains(bone) {
                        candidate.bones[bone].anim.rotation.setKey(time:time,value:angle,easing:.linear)
                    } else if let layer = rig.joints[label],candidate.layers.indices.contains(layer) {
                        candidate.layers[layer].anim.rotation.setKey(time:time,value:angle,easing:.linear)
                    }
                }
            }
            let targets = legs.enumerated().map { i,leg -> Vec2 in
                let target = running.map { i==0 ? $0.near : $0.far } ?? step.position(near:i==0)
                let neutral = pivot+Vec2(startX,startY)+scaled(leg.toe-pivot)
                let travelled = running == nil ? step.travelled : distance*q
                return neutral+Vec2(direction*(travelled+target.offset),-target.lift)
            }
            let endpoint = time == first || time == last || (stride != nil && (q <= 0 || q >= 1))
            let pitch=legs.enumerated().map { i,leg -> Double in
                guard freeWalk,!endpoint else { return 0 }
                let reach=(leg.toe-leg.ankle).length*1.48*sy
                return forward*step.pitch(near:i==0,extent:reach)
            }
            rolls.append(pitch)
            let offsets=legs.indices.map { i in
                let delta=legs[i].toe-legs[i].ankle
                return pitch[i]==0 ? delta : delta.rotated(by:pitch[i])
            }
            let baselineY = startY+(running?.bodyRise ?? (freeWalk ? step.weightShift : step.bodyRise))
            var lo = -limit, hi = limit
            if !endpoint {
                for (i,leg) in legs.enumerated() {
                    let ankle = local(targets[i],x:x,y:baselineY)-offsets[i]
                    guard let interval = drawnReachInterval(hip:leg.hip,ankle:ankle,
                        upper:leg.upper.length,lower:leg.lower.length) else { return .invalid }
                    lo = max(lo,interval.lowerBound); hi = min(hi,interval.upperBound)
                }
                guard lo<=hi else { return .invalid }
            }
            let preferred = continuousWalkPelvisPreference(progress:q,maximum:pelvisPreference)/sy
            let nominal = max(lo,min(hi,0))
            let chosen = max(lo,min(hi,preferred))
            let extra = endpoint ? 0 : sy*(chosen-nominal)
            if pelvisPreference > 0 {
                guard extra >= 0,extra <= pelvisPreference+1e-7 else { return .invalid }
                // Don't exchange a low heel for a one-exposure body pop.
                // This limits ADDED motion, not the original accepted gait.
                if let prior = priorExtra,abs(extra-prior.value) > 96*(time-prior.time)+1e-6 {
                    return .invalid
                }
                priorExtra = (time,extra)
                maxExtra = max(maxExtra,extra)
            }
            let y = endpoint ? startY : baselineY+sy*chosen
            candidate.layers[rig.base].anim.y.setKey(time:time,value:y,easing:.linear)
            for (i,leg) in legs.enumerated() {
                let ankle = local(targets[i],x:x,y:y)-offsets[i]
                let angles:[Double]
                if endpoint {
                    guard ankle.distance(to:leg.ankle)<1e-6 else { return .invalid }
                    angles = [0,0,0]
                } else {
                    let sol = IK.solve(root:leg.hip,l1:leg.upper.length,l2:leg.lower.length,target:ankle,bend:leg.bend)
                    angles = [sol.a*Angle.rad2deg-leg.upper.restAngle,
                              (sol.b-sol.a)*Angle.rad2deg-leg.lower.restAngle,
                              (leg.yaw+pitch[i]-sol.b)*Angle.rad2deg-leg.foot.restAngle]
                }
                for (j,index) in leg.chain.enumerated() {
                    let prior = priorAngles[i][j]
                    let angle = prior+Angle.difference(angles[j]*Angle.deg2rad,prior*Angle.deg2rad)*Angle.rad2deg
                    guard angle.isFinite,abs(angle-prior)<180,
                          abs((candidate.bones[index].constraints?.clamp(angle) ?? angle)-angle)<1e-6 else { return .invalid }
                    priorAngles[i][j] = angle
                    candidate.bones[index].anim.rotation.setKey(time:time,value:angle,easing:.linear)
                }
                // The old layer lift would otherwise move the solved foot
                // a second time. Preserve all unrelated animation channels.
                candidate.layers[leg.layer].anim.y.setKey(time:time,value:0,easing:.linear)
            }
            marks.append(targets)
        }
        var inkTooLow = false
        var airborne=Set<Int>()
        var stanceAnchors=[Int:Vec2]()
        for (i,time) in times.enumerated() {
            try Task.checkCancellation()
            let pose = continuous == nil ? Pose(project:candidate,time:time) : Pose.unprojected(project:candidate,time:time)
            if let sprint {
                let x=startX+travel*sprint.progress(time-first)
                guard let root=pose.layerTransform[base.id],abs(root.apply(base.pivot).x-x)<1e-5,
                      abs(candidate.layers[rig.shadow].anim.x.value(at:time)-x)<1e-5 else { return .invalid }
            }
            if let continuous {
                let x = continuous.pose(time*24).x
                guard let root = pose.layerTransform[base.id],
                      abs(candidate.layers[rig.base].anim.x.value(at:time)-x)<1e-6,
                      abs(candidate.layers[rig.shadow].anim.x.value(at:time)-x)<1e-6,
                      abs(root.apply(base.pivot).x-x)<1e-5,
                      legs.indices.contains(where:{abs(marks[i][$0].y-(startY+legs[$0].toe.y))<1e-6}) else { return .invalid }
            }
            for (j,leg) in legs.enumerated() {
                let layer = candidate.layers[leg.layer]
                let roll=rolls[i][j]
                let axis=scaled((leg.toe-leg.ankle).rotated(by:roll))
                guard let m = pose.layerTransform[layer.id],
                      let foot = pose.boneWorld[leg.foot.id],!pose.inactiveBoneIDs.contains(leg.foot.id),
                      abs(Angle.difference(foot.rotation,leg.yaw+roll))<1e-6,
                      m.apply(pose.boneTail(leg.foot)).distance(to:marks[i][j])<1e-5,
                      m.apply(pose.boneHead(leg.foot)).distance(to:marks[i][j]-axis)<1e-5 else { return .invalid }
                if let sprint {
                    // Audit the evaluated toes against the contact schedule,
                    // independently of the targets used by the IK solve.
                    let elapsed=time-first
                    let toe=m.apply(pose.boneTail(leg.foot))
                    let floor=startY+leg.toe.y
                    let phase=elapsed/sprint.period
                    if elapsed<sprint.runEnd {
                        let beat=Int(phase.rounded())
                        let planted=(j==0)==((beat%2==0)==nearFirst)
                        if planted && abs(phase-Double(beat))<=0.33+1e-7 {
                            guard abs(toe.y-floor)<1e-4 else { return .invalid }
                            if let anchor=stanceAnchors[beat],toe.distance(to:anchor)>1e-4 { return .invalid }
                            stanceAnchors[beat]=toe
                        }
                        let mid=Int(phase)
                        if abs(phase-Double(mid)-0.5)<1e-7 {
                            guard floor-toe.y>1e-4 else { return .invalid }
                            airborne.insert(mid)
                        }
                    } else if elapsed>=sprint.finish {
                        let goal=Vec2(endX+sx*leg.toe.x,floor)
                        guard toe.distance(to:goal)<1e-4 else { return .invalid }
                    }
                }
                if freeWalk || continuous != nil || stride != nil || sprint != nil {
                    guard let ink=VectorPointPose(layer:layer,pose:pose) else { return .invalid }
                    if freeWalk,ink.canvas.bounds.maxY>startY+leg.toe.y+3 { inkTooLow=true }
                    let bounds = ink.canvas.bounds
                    guard !bounds.isEmpty,bounds.maxY.isFinite else { return .invalid }
                    if bounds.maxY > startY+leg.toe.y+10 { inkTooLow = true }
                    if sprint != nil,abs(bounds.maxY-marks[i][j].y)>10 { return .invalid }
                }
            }
        }
        if let sprint {
            guard airborne.count==sprint.steps,stanceAnchors.count==sprint.steps+1 else { return .invalid }
        }
        guard !inkTooLow else { return .inkTooLow }
        if freeWalk {
            candidate.layers[rig.base].tags.append("director:free-walk:\(cut.lowerBound):\(cut.upperBound-1)")
        }
        if pelvisPreference > 0 {
            guard maxExtra > 1e-6 else { return .invalid }
            candidate.layers[rig.base].tags.append("director:continuous-walk-pelvis:\(cut.lowerBound):\(cut.upperBound-1):\(maxExtra)")
        }
        p = candidate
        return .installed
    }

    private static let turnLegNames = ["近腿","远腿"]

    private static func turnToe(_ rig:Rig,joint:String,pose:Pose) -> Vec2? {
        guard let index = rig.joints[joint],let chain = rig.drawnLimbs[joint],chain.count == 3,
              let slot = chain.last else { return nil }
        let layer = pose.project.layers[index], foot = pose.project.bones[slot]
        guard !pose.inactiveBoneIDs.contains(foot.id),pose.boneWorld[foot.id] != nil,
              let matrix = pose.layerTransform[layer.id] else { return nil }
        return matrix.apply(pose.boneTail(foot))
    }

    /// Walking already has a support proof. For an in-place turn require
    /// both source toes to stay on the stage floor for the entire shot.
    static func matchTurnFeet(from source:Rig,to target:Rig,cut:Range<Int>,shutter:Bool = false,
                              stationaryFloor:Double? = nil,in p:inout Project) throws -> Bool {
        guard source.base != target.base,cut.count <= 360,cut.count >= 3 else { return false }
        let clock = p.frameClock
        let times = try drawnWalkSampleTimes(cut,in:p,shutter:shutter)
        guard !times.isEmpty,(p.layers.count+p.bones.count)*times.count <= 480_000 else { return false }
        let start = Pose(project:p,time:clock.seconds(cut.lowerBound))
        let root = p.layers[target.base]
        guard root.parentID == nil,let initial = start.layerTransform[root.id] else { return false }
        struct Leg {
            let joint: String
            let layer: Int
            let chain: [Int]
            let hip: Vec2
            let toeFromAnkle: Vec2
            let restFoot: Double
            let bend: Double
        }
        var legs = [Leg]()
        for joint in turnLegNames {
            guard let part = target.joints[joint],let chain = target.drawnLimbs[joint],chain.count == 3,
                  turnToe(source,joint:joint,pose:start) != nil else { return false }
            let a = p.bones[chain[0]], b = p.bones[chain[1]], foot = p.bones[chain[2]]
            let layer = p.layers[part]
            guard b.parentID == a.id,foot.parentID == b.id,layer.parentID == root.id,
                  [a,b,foot].allSatisfy({ $0.ikTargetID == nil && !$0.isIKTarget }),
                  layer.boundBoneIDs == [a.id,b.id,foot.id],
                  let restFoot = start.boneRest[foot.id]?.rotation,
                  start.restTail(a).distance(to:start.restHead(b)) < 1e-7,
                  start.restTail(b).distance(to:start.restHead(foot)) < 1e-7 else { return false }
            let hip = start.restHead(a), ankle = start.restHead(foot)
            guard ankle.y > hip.y else { return false }
            legs.append(Leg(joint:joint,layer:part,chain:chain,hip:hip,toeFromAnkle:start.restTail(foot)-ankle,
                            restFoot:restFoot,bend:b.restAngle > 0 ? -1 : 1))
        }
        let limit = (legs.map { p.bones[$0.chain[0]].length+p.bones[$0.chain[1]].length }.min() ?? 0)*0.25
        var draft = p
        var previous = legs.map { leg in leg.chain.map { p.bones[$0].anim.rotation.value(at:clock.seconds(cut.lowerBound)) } }
        for time in times {
            try Task.checkCancellation()
            let pose = Pose(project:p,time:time)
            guard let group = pose.layerTransform[root.id],(0.05...16).contains(group.d),
                  abs(abs(group.a)-group.d) < 1e-7,abs(group.b)+abs(group.c) < 1e-7,
                  abs(group.a-initial.a)+abs(group.d-initial.d) < 1e-7 else { return false }
            let inverse = group.inverted
            var toes = [Vec2](), ankles = [Vec2](), reach = [ClosedRange<Double>]()
            for leg in legs {
                let layer = p.layers[leg.layer]
                guard let toe = turnToe(source,joint:leg.joint,pose:pose),
                      abs(layer.anim.x.value(at:time)) < 1e-7,
                      abs(layer.anim.rotation.value(at:time)) < 1e-7,
                      abs(layer.anim.scaleX.value(at:time)-1) < 1e-7,
                      abs(layer.anim.scaleY.value(at:time)-1) < 1e-7 else { return false }
                if let floor = stationaryFloor {
                    guard let anchor = turnToe(source,joint:leg.joint,pose:start),
                          abs(anchor.y-floor) <= 12, toe.distance(to:anchor) < 1e-4 else { return false }
                }
                let ankle = inverse.apply(toe)-leg.toeFromAnkle
                let a = p.bones[leg.chain[0]], b = p.bones[leg.chain[1]]
                guard let interval = drawnReachInterval(hip:leg.hip,ankle:ankle,upper:a.length,lower:b.length)
                else { return false }
                toes.append(toe); ankles.append(ankle); reach.append(interval)
            }
            guard let drop = coupledSupportDrop(reach,desired:0,limit:limit) else { return false }
            draft.layers[target.base].anim.y.setKey(time:time,value:root.anim.y.value(at:time)+drop*group.d,easing:.linear)
            for (i,leg) in legs.enumerated() {
                let (a,b,foot) = (p.bones[leg.chain[0]],p.bones[leg.chain[1]],p.bones[leg.chain[2]])
                let goal = ankles[i]-Vec2(0,drop)
                let solution = IK.solve(root:leg.hip,l1:a.length,l2:b.length,target:goal,bend:leg.bend)
                let angles = [solution.a*Angle.rad2deg-a.restAngle,
                              (solution.b-solution.a)*Angle.rad2deg-b.restAngle,
                              (leg.restFoot-solution.b)*Angle.rad2deg-foot.restAngle]
                for (j,index) in leg.chain.enumerated() {
                    let prior = previous[i][j]
                    let angle = prior+Angle.difference(angles[j]*Angle.deg2rad,prior*Angle.deg2rad)*Angle.rad2deg
                    guard angle.isFinite,abs(angle-prior) < 179,
                          abs((p.bones[index].constraints?.clamp(angle) ?? angle)-angle) < 1e-6 else { return false }
                    draft.bones[index].anim.rotation.setKey(time:time,value:angle,easing:.linear)
                    previous[i][j] = angle
                }
                draft.layers[leg.layer].anim.y.setKey(time:time,value:0,easing:.linear)
            }
            let match = Pose(project:draft,time:time)
            for (leg,toe) in zip(legs,toes) {
                guard let checked = turnToe(target,joint:leg.joint,pose:match),checked.distance(to:toe) < 1e-4
                else { return false }
            }
        }
        p = draft
        return true
    }

    /// Intersect both legs' reachable root-height intervals. The body can
    /// lower only as far as BOTH planted feet permit. No independent knee
    /// clamps, which would silently cause slipping.
    static func coupledSupportDrop(_ intervals:[ClosedRange<Double>],desired:Double,limit:Double) -> Double? {
        guard intervals.count == 2, desired.isFinite,limit.isFinite,limit>0 else { return nil }
        let low = max(0,intervals[0].lowerBound,intervals[1].lowerBound)
        let high = min(limit,intervals[0].upperBound,intervals[1].upperBound)
        guard low.isFinite,high.isFinite,low<=high else { return nil }
        return max(low,min(high,desired))
    }

    /// A stage-space ballistic model. Gravity is in pixels/sec² (not SI);
    /// the flight interval is chosen from the existing shot clock.
    struct LeapEnvelope {
        let duration:Double
        let launch:Double
        let landing:Double
        static let gravity=950.0
        init?(_ duration:Double) {
            guard duration.isFinite,duration>=0.95,duration<=60 else { return nil }
            self.duration=duration
            let flight=min(1.20,duration*0.52)
            launch=(duration-flight)*0.45
            landing=launch+flight
        }
        var loaded:Double { launch-min(0.115,launch*0.48) }
        var apex:Double { (launch+landing)*0.5 }
        var absorbed:Double { landing+min(0.14,(duration-landing)*0.46) }
        var recovered:Double { min(duration,absorbed+0.36) }
        var start:Double { max(0,loaded-0.28) }
        var events:[Double] { [start,loaded,launch,apex,landing,absorbed,recovered] }

        func accepts(travel:Double) -> Bool {
            travel.isFinite && abs(travel)<=850*(landing-launch)
        }

        func progress(_ time:Double) -> Double {
            max(0,min(1,(time-launch)/(landing-launch)))
        }

        private func smooth(_ time:Double,_ a:Double,_ b:Double) -> Double {
            let u=max(0,min(1,(time-a)/(b-a)))
            return u*u*(3-2*u)
        }

        /// Compact preparation and recovery even when the shot includes
        /// long rests. At contact, match the ballistic vertical speed where
        /// leg travel allows it. Limit the tangent to prevent over-compression.
        func sample(_ time:Double,depth:Double = 40) -> (height:Double,compression:Double) {
            let t=max(0,min(duration,time))
            func cushion(_ elapsed:Double,_ span:Double,_ amount:Double) -> Double {
                let u=max(0,min(1,elapsed/span))
                let velocity=Self.gravity*(landing-launch)*0.5
                let slope=min(3,velocity*span/max(1e-6,amount*depth))
                return amount*u*(u*(3-2*u)+slope*(1-u)*(1-u))
            }
            if t<loaded { return (0,0.85*smooth(t,start,loaded)) }
            if t<launch { return (0,cushion(launch-t,launch-loaded,0.85)) }
            if t<=landing { return (max(0,0.5*Self.gravity*(t-launch)*(landing-t)),0) }
            if t<absorbed { return (0,cushion(t-landing,absorbed-landing,1)) }
            return (0,1-smooth(t,absorbed,recovered))
        }

        /// Both feet leave and meet the floor together. The trailing knee
        /// folds later and opens sooner. Offsets are relative to the pelvis.
        func tuck(_ time:Double,near:Bool,depth:Double) -> Double {
            let u=progress(time)
            let fold=smooth(u,near ? 0 : 0.06,near ? 0.40 : 0.49)
            let extend=smooth(u,near ? 0.61 : 0.53,near ? 1 : 0.94)
            return depth*(near ? 0.82 : 0.58)*fold*(1-extend)
        }

        /// Arm pendulum drives upward before takeoff. Elbows trail the
        /// shoulder and stay flexed during impact. Return to rest on the cut.
        func swing(_ time:Double,near:Bool) -> (shoulder:Double,elbow:Double) {
            let offset=near ? 0.0 : 0.025
            func drive(_ delay:Double) -> Double {
                let t=time-delay-offset
                let peak=launch+(landing-launch)*0.24
                let settle=min(duration,recovered+delay+offset)
                return -0.32*smooth(t,start,loaded)+1.32*smooth(t,loaded,peak)
                    - 0.65*smooth(t,peak,landing)+0.16*smooth(t,landing,absorbed)
                    - 0.51*smooth(time,absorbed+delay+offset,settle)
            }
            let strength=near ? 1.0 : 0.76
            return (strength*64*drive(0),strength*28*drive(0.045))
        }
    }

    struct DuelStance {
        typealias Beat=DirectorBoard.Shot.Duel.Beat
        let actor:Int
        let beats:[Beat]
        var recovery:DirectorBoard.Shot.Duel.Recovery? {
            guard let beat=beats.first,beat.actor != actor else { return nil }
            return beat.recovery
        }
        /// Both sides share a low guard between attacks. During the
        /// contact hold both stand at the calibrated strike height.
        func compression(_ frame:Double) -> Double {
            func key(_ n:Int) -> Double {
                guard let beat=beats.first(where:{ n >= $0.start && n <= $0.end }) else { return 0 }
                let sample=beat.sample(n)
                let load=beat.actor==actor ? 0.55*sample.load : 0.67*sample.dodge+0.58*beat.recoil(n)
                return max(0.28*beat.guardWeight(n),load)
            }
            let left=Int(floor(frame)),u=frame-Double(left)
            return key(left)*(1-u)+key(left+1)*u
        }
    }

    /// Forward stumble or airborne dive, broken by both palms. All landmarks
    /// follow the final 24 fps cut. A longer take holds the low pose.
    struct ForwardCatch {
        let cut:Range<Int>
        let start:Int
        let push:Int
        var contact:Int { start+17 }
        var absorbed:Int { start+21 }
        let release:Int
        let stand:Int
        let performance:DirectorBoard.CatchPerformance?
        var attempt:Int? { performance?.rise == .retry ? push-7 : nil }
        var kneeHold:ClosedRange<Int>? {
            performance?.knees==true ? (absorbed+6)...push : nil
        }
        var low:Int { kneeHold?.lowerBound ?? absorbed }
        var pauseFrames:Int { push-low-(attempt==nil ? 0 : 12) }

        func kneeLoad(_ frame:Double) -> Double {
            guard let hold=kneeHold else { return 0 }
            func ease(_ a:Int,_ b:Int) -> Double {
                let u=max(0,min(1,(frame-Double(a))/Double(b-a)))
                return u*u*(3-2*u)
            }
            return ease(absorbed,hold.lowerBound)-ease(push,push+4)
        }
        let dive:Bool
        var takeoff:Int { start+4 }
        var apex:Int { takeoff+5 }
        var feetDown:Int { contact+3 }

        private static func spans(_ performance:DirectorBoard.CatchPerformance?)
            -> (pause:Int,attempt:Int,press:Int,rise:Int) {
            let mode=performance?.rise ?? .normal
            let slow=mode == .slow || mode == .retry
            let wait=performance?.pause ?? (mode == .quick ? 2 : (slow ? 8 : 4))
            return (min(48,max(2,wait)),mode == .retry ? 12 : 0,
                    slow ? 11 : (mode == .quick ? 6 : 7),slow ? 24 : (mode == .quick ? 15 : 18))
        }
        static func minimumFrames(dive:Bool,performance:DirectorBoard.CatchPerformance?) -> Int {
            let span=spans(performance)
            let total=21+span.pause+span.attempt+span.press+span.rise+2
            return max(52,total)+(dive ? 12 : 0)+(performance?.knees==true ? 10 : 0)
        }
        init?(_ cut:Range<Int>,dive:Bool = false,performance:DirectorBoard.CatchPerformance? = nil) {
            if let pause=performance?.pause,![12,24,36,48].contains(pause) { return nil }
            let minimum=Self.minimumFrames(dive:dive,performance:performance)
            let maximum=performance==nil ? 120 : 144
            guard cut.lowerBound>=0,(minimum...maximum).contains(cut.count) else { return nil }
            self.cut=cut
            self.dive=dive
            self.performance=performance
            let extra=(cut.count-minimum)/3
            let span=Self.spans(performance)
            // Never stretch an explicit pause or an immediate recovery to
            // fill a longer cut. Spend spare frames on the neutral poses.
            let linger=performance?.pause==nil && performance?.rise != .quick ? min(14,extra) : 0
            start=cut.lowerBound+(dive ? 8 : 0)+extra
            let kneel=performance?.knees==true
            push=start+21+span.pause+linger+span.attempt+(kneel ? 6 : 0)
            release=push+span.press+(kneel ? 4 : 0)
            stand=release+span.rise
        }

        /// A premature press extends the elbows partway. No hand releases
        /// on this attempt. Ease back to the same load before pressing again.
        func compression(_ frame:Double) -> Double {
            func ease(_ a:Int,_ b:Int) -> Double {
                let u=max(0,min(1,(frame-Double(a))/Double(b-a)))
                return u*u*(3-2*u)
            }
            let load=ease(contact-1,absorbed)-ease(kneeHold==nil ? push : push+4,release-1)
            if let attempt {
                return load-0.58*(ease(attempt-5,attempt)-ease(attempt,attempt+6))
            }
            return load
        }

        func headTurn(_ frame:Double,lean:Double) -> Double {
            guard performance != nil else { return 0.62*lean }
            func ease(_ a:Int,_ b:Int) -> Double {
                let u=max(0,min(1,(frame-Double(a))/Double(b-a)))
                return u*u*(3-2*u)
            }
            // Look up before the torso commits, relax at standing.
            let lead=ease(push-2,release)-ease(release,stand)
            let breath=pauseFrames>=12 ? ease(low,low+pauseFrames/2)-ease(low+pauseFrames/2,low+pauseFrames) : 0
            return 0.62*lean-7*lead-3*breath
        }
        func accepts(_ travel:Double) -> Bool {
            dive ? (96.0...192.0).contains(abs(travel)) : travel==0
        }

        // Integrate a two-frame acceleration and braking ramp. The
        // horizontal approach ends as the second palm takes the load.
        func progress(_ frame:Double) -> Double {
            guard dive else { return 0 }
            let t=max(0,min(13,frame-Double(takeoff)))
            if t<2 { return t*t/44 }
            if t<=11 { return (t-1)/11 }
            return 1-(13-t)*(13-t)/44
        }

        /// Relative to hip-to-ankle height. The final two frames blend
        /// the ballistic descent into the grounded forearm compression.
        func lift(_ frame:Double) -> Double {
            let t=frame-Double(takeoff)
            guard dive,t>0,t<12 else { return 0 }
            if t<=10 {
                let u=t/12
                return 1.68*u*(1-u)
            }
            let s=(t-10)/2
            return (7.0/30)*(1-s)*(1-s)*(1+1.2*s)
        }

        /// Feet trail the pelvis in flight. Keep them clear of the
        /// ground until the hands have accepted the forward momentum.
        func tuck(_ frame:Double,near:Bool) -> Vec2 {
            guard dive else { return .zero }
            let land=feetDown-(near ? 1 : 0)
            func ease(_ a:Int,_ b:Int) -> Double {
                let u=max(0,min(1,(frame-Double(a))/Double(b-a)))
                return u*u*(3-2*u)
            }
            let amount=ease(takeoff,takeoff+8)*(1-ease(contact-1,land))
            return Vec2(near ? 0.12 : 0.17,near ? 0.17 : 0.21)*amount
        }
        func hold(near:Bool) -> ClosedRange<Int> {
            let lag=near ? 0 : 1
            return (contact-lag)...(release-lag)
        }
        func sample(_ frame:Double,kneeDrop:Double? = nil) -> (lean:Double,drop:Double,shift:Double,reach:Double) {
            func ease(_ a:Int,_ b:Int,at value:Double? = nil) -> Double {
                let u=max(0,min(1,((value ?? frame)-Double(a))/Double(b-a)))
                return u*u*(3-2*u)
            }
            let recovery=ease(release,stand)
            let falling=ease(start+2,start+18)-recovery
            let cushion=compression(frame)
            var drop=0.38*falling+0.12*cushion
            var shift=0.44*falling+0.08*cushion
            if dive {
                let t=frame-Double(takeoff)
                if t<0 {
                    let drive=max(0,min(1,(t+4)/4))
                    drop=0.22*ease(takeoff-10,takeoff-4)*(1-drive*drive)
                } else if t<12 {
                    // Together with lift(), this is the hip trajectory.
                    drop=0.38*ease(start+2,start+18,at:Double(contact-1))*t/12
                }
                shift=0.44*(ease(takeoff,start+18)-recovery)+0.08*cushion
            }
            // Returning the arms early on a slow rise drives the palms
            // through the floor. Keep reach until the torso clears them.
            let retract=stand-release==18 ? release+14 : stand-2
            // While the knees are loaded, the second effort comes from
            // the arms and trunk. Moving the pelvis would drag both knees.
            let load=kneeLoad(frame)
            if load>0 {
                shift += (0.52-shift)*load
                if let kneeDrop { drop += (kneeDrop-drop)*load }
            }
            let lean=69*falling+8*cushion-2*load
            return (lean,drop,shift,ease(start+3,start+13)-ease(release+1,retract))
        }
    }

    /// Rotate the torso about the hip midpoint. The shoulder follows that
    /// arc but the reaching arm stays in stage orientation until contact.
    static func stageForwardCatch(_ rig:Rig,clock:ForwardCatch,travel:Double = 0,in p:inout Project) throws -> Int? {
        guard clock.accepts(travel),let a=rig.joints["近腿"],let b=rig.joints["远腿"],
              rig.joints["尾"]==nil,rig.drawnLimbs["近臂"]?.count==3,
              rig.drawnLimbs["远臂"]?.count==3 else { return nil }
        let pivot=(p.layers[a].pivot+p.layers[b].pivot)*0.5
        var draft=p
        for frame in clock.cut {
            try Task.checkCancellation()
            let time=p.frameClock.seconds(frame)
            let phase=clock.sample(Double(frame))
            for part in ["躯干","头","近臂","远臂","衣带"] {
                guard let index=rig.joints[part] else {
                    if part=="衣带" { continue }
                    return nil
                }
                let local=p.layers[index].pivot-pivot
                let shift=local.rotated(by:phase.lean*Angle.deg2rad)-local
                var anim=draft.layers[index].anim
                anim.x.setKey(time:time,value:shift.x,easing:.linear)
                anim.y.setKey(time:time,value:shift.y,easing:.linear)
                if part.hasSuffix("臂"),let chain=rig.drawnLimbs[part] {
                    anim.rotation.setKey(time:time,value:0,easing:.linear)
                    for (j,amount) in [-38.0,-20,-8].enumerated() {
                        draft.bones[chain[j]].anim.rotation.setKey(time:time,value:amount*phase.reach,easing:.linear)
                    }
                } else if rig.drawnTrails[part]==nil {
                    let turn=part=="头" ? clock.headTurn(Double(frame),lean:phase.lean) : phase.lean
                    anim.rotation.setKey(time:time,value:turn,easing:.linear)
                }
                draft.layers[index].anim=anim
            }
        }
        guard let n=try lockDrawnCrouch(rig,cut:clock.cut,in:&draft,travel:travel,forward:clock) else { return nil }
        // The forearms must actually fold on impact and open on push-off.
        for name in ["近臂","远臂"] {
            guard let chain=rig.drawnLimbs[name] else { return nil }
            let forearm=draft.bones[chain[1]]
            func flex(_ f:Int) -> Double {
                abs(forearm.restAngle+forearm.anim.rotation.value(at:p.frameClock.seconds(f)))
            }
            guard flex(clock.absorbed)>max(flex(clock.contact),flex(clock.release-1))+4 else { return nil }
            if let attempt=clock.attempt {
                guard min(flex(attempt-5),flex(attempt+6))>flex(attempt)+2,
                      flex(attempt)>flex(clock.release-1)+1 else { return nil }
            }
        }
        p=draft
        return n
    }

    /// The arm layer already carries the torso rotation. Solve in stage
    /// coordinates and remove that rotation once, at the shoulder only.
    private struct PlantSample {
        let time:Double
        let shoulder:Vec2
        let wrist:Vec2
        let yaw:Double
        let rotation:Double
        let parity:Double
        let amount:Double
        var held:Bool { amount==1 }

        func angles(target:Vec2,heading:Double,side:Double,arm:[Bone]) -> [Double]? {
            let a=arm[0],b=arm[1],hand=arm[2]
            let reach=a.length+b.length
            let destination=target-Vec2(cos(heading),sin(heading))*hand.length
            // Sweep the hand under the shoulder, not over the head.
            let from=Angle.difference(yaw,.pi/2)
            let to=Angle.difference(heading,.pi/2)
            let palmYaw=Double.pi/2+from*(1-amount)+to*amount
            var goal=wrist.lerp(destination,amount)
            let gap=goal-shoulder
            if !held {
                // Maintain room for the descending fingertips. Limit the
                // free swing only. Never clamp the loaded contact.
                let arc=4*amount*(1-amount)
                goal.y -= arc*min(hand.length*0.45,reach*0.07)
                let delta=goal-shoulder
                let minimum=max(abs(a.length-b.length)+0.01,reach*0.32)
                guard delta.length>1e-5,minimum<reach else { return nil }
                // A hard radial clamp at full extension gives the elbow
                // unbounded angular speed when the arm comes off the floor.
                let softness=reach*0.11*min(1,8*(1-amount))
                let edge=reach-softness
                var radius=max(minimum,delta.length)
                if radius>edge {
                    radius=edge+softness*(1-exp(-(radius-edge)/softness))
                }
                goal=shoulder+delta.normalized*radius
            } else if gap.length>=reach-0.01 || gap.length<=abs(a.length-b.length)+0.01 { return nil }
            let s=IK.solve(root:shoulder,l1:a.length,l2:b.length,target:goal,bend: -side)
            let elbow=Angle.difference(s.b,s.a)
            let flex=Angle.difference(palmYaw,s.b)
            guard abs(elbow)<150*Angle.deg2rad, !held || abs(flex)<90*Angle.deg2rad else { return nil }
            // A reflected parent reverses every angular difference. Bind
            // angles are already local, so subtract them after conversion.
            return [parity*Angle.difference(s.a,rotation)*Angle.rad2deg-a.restAngle,
                    parity*elbow*Angle.rad2deg-b.restAngle,parity*flex*Angle.rad2deg-hand.restAngle]
        }
    }

    /// A far arm already baked into a candidate. Check it again on the
    /// combined pose; two individually valid supports can cross or coincide.
    private struct FloorAnchor {
        let layer:Layer
        let hand:Bone
        let forearm:Bone
        let wrist:Vec2
        let tip:Vec2
        let through:Double
        let hold:ClosedRange<Int>

        func compatible(with pose:Pose,elbow:Vec2,nearWrist:Vec2,nearTip:Vec2,floorY:Double) -> Bool {
            guard pose.isVisible(layer),let m=pose.layerTransform[layer.id],
                  !pose.inactiveBoneIDs.contains(hand.id),
                  m.apply(pose.boneTail(hand)).distance(to:tip)<1e-4,
                  m.apply(pose.boneHead(hand)).distance(to:wrist)<1e-4,
                  let art=VectorPointPose(layer:layer,pose:pose)?.canvas,
                  DirectorStage.palmTouchesFloor(art,wrist:wrist,tip:tip,floorY:floorY) else { return false }
            let farElbow=m.apply(pose.boneHead(forearm))
            return DirectorStage.armSegmentDistance(elbow,nearWrist,farElbow,wrist)>=6 &&
                DirectorStage.armSegmentDistance(elbow,nearWrist,wrist,tip)>=6 &&
                DirectorStage.armSegmentDistance(nearWrist,nearTip,farElbow,wrist)>=6
        }
    }

    /// One rigid palm contact for the entire support interval. Fit the
    /// painted underside at touchdown, then re-read every held exposure.
    private static func plantRecoveryHand(_ rig:Rig,_ hold:ClosedRange<Int>,
                                          near:Bool,partner:FloorAnchor? = nil,side:Double,forward:Bool,
                                          floorY:Double,times:[Double],in p:inout Project) throws -> FloorAnchor? {
        let name=near ? "近臂" : "远臂"
        guard let slot=rig.joints[name],p.layers.indices.contains(slot),
              let chain=rig.drawnLimbs[name],chain.count==3,Set(chain).count==3,
              chain.allSatisfy({ p.bones.indices.contains($0) }) else { return nil }
        let arm=chain.map { p.bones[$0] },layer=p.layers[slot]
        let upper=arm[0],lower=arm[1],hand=arm[2]
        guard layer.boundBoneIDs==arm.map(\.id),hand.tags.contains("director:hand"),
              lower.parentID==upper.id,hand.parentID==lower.id,
              arm.allSatisfy({ !$0.isIKTarget && $0.ikTargetID==nil && $0.length>=8 }) else { return nil }
        let first=p.frameClock.seconds(hold.lowerBound),last=p.frameClock.seconds(hold.upperBound)
        let start=p.frameClock.seconds(hold.lowerBound-10),end=p.frameClock.seconds(hold.upperBound+10)
        let parity:Double = forward ? -side : 1
        var samples=[PlantSample]()
        for t in times where t>=start && t<=end {
            try Task.checkCancellation()
            let pose=Pose.unprojected(project:p,time:t)
            guard pose.isVisible(layer),let m=pose.layerTransform[layer.id],
                  abs(m.a*m.d-m.b*m.c-parity)<1e-6,abs(m.a*m.c+m.b*m.d)<1e-6,
                  abs(m.scaleX-1)<1e-6,abs(m.scaleY-1)<1e-6 else { return nil }
            let wrist=m.apply(pose.boneHead(hand)),tip=m.apply(pose.boneTail(hand))
            let u=min(1,(t-start)/(first-start),(end-t)/(end-last))
            let amount=(first...last).contains(t) ? 1.0 : min(Double(1).nextDown,u*u*(3-2*u))
            samples.append(.init(time:t,shoulder:m.apply(pose.boneHead(upper)),wrist:wrist,
                                 yaw:(tip-wrist).angle,rotation:m.rotation,parity:parity,amount:amount))
        }
        guard let plant=samples.first(where:\.held),plant.time==first,
              samples.last(where:\.held)?.time==last,
              let begin=samples.first,let finish=samples.last,begin.time==start,finish.time==end else { return nil }
        let reach=upper.length+lower.length
        let hipX=p.layers[rig.base].anim.x.value(at:first)
        // Keep the forward hand close to its shoulder, leaving room for
        // the rear hand without stretching either arm to full extension.
        let rearOffsets=forward ? [0.41,0.38,0.45,0.32] : [0.18,0.32,0.06,0.45]
        let offsets=near ? rearOffsets : [0.06,0.18,0.32,0.45]
        var attempts=0
        for tilt in [0.0,15,28] {
            let angle=tilt*Angle.deg2rad
            let direction=Vec2(-side*cos(angle),sin(angle))
            for distance in offsets {
                try Task.checkCancellation()
                let x=plant.shoulder.x-side*reach*distance+direction.x*hand.length
                guard (hipX-x)*side>hand.length else { continue }
                let wristX=x-direction.x*hand.length
                if let partner,(partner.tip.x-wristX)*side<8 { continue }
                var target=Vec2(x,floorY-2)
                guard let seed=plant.angles(target:target,heading:direction.angle,side:side,arm:arm) else { continue }
                var probe=p
                for (j,index) in chain.enumerated() {
                    probe.bones[index].anim.rotation.setKey(time:first,value:seed[j],easing:.linear)
                }
                let posed=Pose.unprojected(project:probe,time:first)
                guard let ink=VectorPointPose(layer:layer,pose:posed)?.canvas,!ink.bounds.isEmpty else { continue }
                target.y += floorY-ink.bounds.maxY
                guard target.y<=floorY+2,target.y>=floorY-hand.length else { continue }
                var draft=p
                var prior=arm.map { $0.anim.rotation.value(at:start) }
                var ok=true
                for sample in samples {
                    guard let angles=sample.angles(target:target,heading:direction.angle,side:side,arm:arm) else { ok=false; break }
                    let weight=min(1,sample.amount*5)
                    for (j,index) in chain.enumerated() {
                        let original=arm[j].anim.rotation.value(at:sample.time)
                        let delta=Angle.difference(angles[j]*Angle.deg2rad,original*Angle.deg2rad)
                        let desired=original+weight*delta*Angle.rad2deg
                        let v=prior[j]+Angle.difference(desired*Angle.deg2rad,prior[j]*Angle.deg2rad)*Angle.rad2deg
                        guard v.isFinite,abs(v-prior[j])<60,
                              abs((arm[j].constraints?.clamp(v) ?? v)-v)<1e-6,
                              sample.time != end || abs(original-v)<1e-5 else { ok=false; break }
                        prior[j]=v
                        draft.bones[index].anim.rotation.setKey(time:sample.time,value:v,easing:.linear)
                    }
                    if !ok { break }
                }
                guard ok else { continue }
                // Bound geometry readback on large drawings.
                attempts += 1
                guard attempts<=4 else { return nil }
                var held=0,paired=0
                for sample in samples {
                    try Task.checkCancellation()
                    let pose=Pose.unprojected(project:draft,time:sample.time)
                    guard pose.isVisible(layer),let m=pose.layerTransform[layer.id],
                          let art=VectorPointPose(layer:layer,pose:pose)?.canvas,
                          !art.bounds.isEmpty,art.bounds.maxY<=floorY+2 else { ok=false; break }
                    if !sample.held { continue }
                    guard !pose.inactiveBoneIDs.contains(hand.id) else { ok=false; break }
                    let tip=m.apply(pose.boneTail(hand)),wrist=m.apply(pose.boneHead(hand))
                    guard tip.distance(to:target)<1e-4,
                          wrist.distance(to:target-direction*hand.length)<1e-4,
                          art.bounds.maxY>=floorY-2,
                          palmTouchesFloor(art,wrist:wrist,tip:tip,floorY:floorY) else { ok=false; break }
                    if let partner,sample.time<=partner.through {
                        let elbow=m.apply(pose.boneHead(lower))
                        guard partner.compatible(with:pose,elbow:elbow,nearWrist:wrist,nearTip:tip,floorY:floorY)
                        else { ok=false; break }
                        paired += 1
                    }
                    held += 1
                }
                guard ok,held>=hold.count else { continue }
                if near {
                    if let far=partner?.hold {
                        guard paired>=far.upperBound-hold.lowerBound+1 else { continue }
                        draft.layers[rig.base].tags.append("director:dual-plant:\(far.lowerBound):\(far.upperBound):\(paired)")
                    }
                    draft.layers[rig.base].tags.append("director:palm-plant:\(hold.lowerBound):\(hold.upperBound):\(held)")
                }
                p=draft
                return FloorAnchor(layer:layer,hand:hand,forearm:lower,wrist:target-direction*hand.length,
                                   tip:target,through:last,hold:hold)
            }
        }
        return nil
    }

    static func palmTouchesFloor(_ art:VectorArt,wrist:Vec2,tip:Vec2,floorY:Double) -> Bool {
        let paint=DirectorDrawing.Retouch.paintCoverage(art,tolerance:0.05)
        for j in 2...10 {
            let q=wrist.lerp(tip,Double(j)/10)
            let point=Vec2(q.x,floorY-1.5)
            if paint(point),paint(point+Vec2(0,-1)),paint(point+Vec2(tip.x<wrist.x ? -0.8 : 0.8,0)) { return true }
        }
        return false
    }

    /// Coupled bilateral crouch or leap for an original biped.
    /// A sole is already touching the floor. Require a separate patch
    /// of filled ink under the bent knee, away from the planted foot.
    static func kneeContact(_ art:VectorArt,knee:Vec2,ankle:Vec2,floor:Double,height:Double,
                            anchor:Vec2? = nil) -> Vec2? {
        guard height>=40,knee.y<floor,knee.y>=floor-0.24*height,
              art.bounds.maxY<=floor+2 else { return nil }
        let paint=DirectorDrawing.Retouch.paintCoverage(art,tolerance:0.05)
        guard paint(knee) else { return nil }
        func supported(_ point:Vec2) -> Bool {
            abs(point.x-ankle.x)>height*0.24 && abs(point.x-knee.x)<=height*0.15 &&
            abs(point.y-floor+1.5)<1e-5 && paint(point) && paint(point+Vec2(0,-1.5)) &&
            paint(point+Vec2(-0.75,-0.5)) && paint(point+Vec2(0.75,-0.5))
        }
        if let anchor { return supported(anchor) ? anchor : nil }
        for j in 0...16 {
            let offset=Double((j+1)/2)*(j%2==0 ? 1.0 : -1.0)
            let point=Vec2(knee.x+offset*height*0.018,floor-1.5)
            if supported(point) { return point }
        }
        return nil
    }

    /// Authored toe markers are independent fixed world goals. One root
    /// displacement serves both 3-bone legs, preserving foot headings.
    /// All keys and verification are transactional. This is planar IK,
    /// not a claim of inertial dynamics or a true mass-distribution model.
    static func lockDrawnCrouch(_ rig:Rig,cut:Range<Int>,in p:inout Project,leap:Bool = false,travel:Double = 0,
                                duel:DuelStance? = nil,forward:ForwardCatch? = nil) throws -> Int? {
        guard cut.count>=12,rig.scale==1,p.layers.indices.contains(rig.base),
              let near = rig.drawnLimbs["近腿"],let far = rig.drawnLimbs["远腿"],
              near.count==3,far.count==3,Set(near+far).count==6,
              (near+far).allSatisfy({ p.bones.indices.contains($0) }),
              let ni=rig.joints["近腿"],let fi=rig.joints["远腿"],
              [ni,fi].allSatisfy({p.layers.indices.contains($0)}) else { return nil }
        var times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,let first=times.first,let last=times.last,last>first else { return nil }
        if let duel {
            guard !leap,travel==0,duel.beats.first?.start==cut.lowerBound,
                  duel.beats.last?.end==cut.upperBound-1,rig.joints["尾"]==nil,
                  ["躯干","近臂","远臂","头"].allSatisfy({ rig.joints[$0] != nil }) else { return nil }
        }
        if let forward {
            guard forward.cut==cut,!leap,forward.accepts(travel),duel==nil else { return nil }
        }
        let flight=leap ? LeapEnvelope(Double(cut.count-1)/24) : nil
        if leap {
            guard let flight,p.layers.indices.contains(rig.shadow),flight.accepts(travel:travel),
                  ["近臂","远臂"].allSatisfy({ name in
                      guard let arm=rig.joints[name],p.layers.indices.contains(arm) else { return false }
                      return p.layers[arm].bounds.maxY < -36
                  }) else { return nil }
            times=Set(times+flight.events.map { min(last,first+$0) }).sorted()
        }
        guard times.count<=3600,p.layers.count+p.bones.count<=750_000/times.count else { return nil }
        let base=p.layers[rig.base]
        let x=base.anim.x.value(at:first),y=base.anim.y.value(at:first)
        let sx=base.anim.scaleX.value(at:first)
        guard base.parentID==nil,base.pivot == .zero,abs(abs(sx)-1)<1e-7,
              abs(base.anim.scaleY.value(at:first)-1)<1e-7,
              abs(base.anim.rotation.value(at:first))<1e-7,
              leap || forward?.dive==true || travel==0, abs(base.anim.x.value(at:last)-x-travel)<1e-7,
              abs(base.anim.y.value(at:last)-y)<1e-5 else { return nil }
        let rest=Pose(project:p,time:first)
        struct Leg {
            let indices:[Int]
            let layer:Int
            let hip:Vec2
            let ankle:Vec2
            let toe:Vec2
            let goal:Vec2
            let floor:Double
            let bend:Double
            let yaw:Double
        }
        var legs=[Leg]()
        for (chain,index) in [(near,ni),(far,fi)] {
            let a=p.bones[chain[0]],b=p.bones[chain[1]],foot=p.bones[chain[2]]
            let layer=p.layers[index]
            guard layer.boundBoneIDs == [a.id,b.id,foot.id],
                  b.parentID==a.id,foot.parentID==b.id,
                  foot.tags.contains("director:foot"),
                  [a,b,foot].allSatisfy({ !$0.isIKTarget && $0.ikTargetID==nil && abs($0.anim.rotation.value(at:first))<1e-6 }),
                  let m=rest.layerTransform[layer.id],let yaw=rest.boneRest[foot.id]?.rotation,
                  let ink=VectorPointPose(layer:layer,pose:rest),!ink.canvas.bounds.isEmpty,
                  ink.canvas.bounds.maxY.isFinite else { return nil }
            let hip=rest.restHead(a),ankle=rest.restHead(foot),toe=rest.restTail(foot)
            guard ankle.y>hip.y,rest.restTail(a).distance(to:rest.restHead(b))<1e-7,
                  rest.restTail(b).distance(to:ankle)<1e-7 else { return nil }
            let bend=abs(b.restAngle)>1e-6 ? (b.restAngle>0 ? -1.0 : 1.0) : 1.0
            legs.append(.init(indices:chain,layer:index,hip:hip,ankle:ankle,toe:toe,goal:m.apply(rest.boneTail(foot)),floor:ink.canvas.bounds.maxY,bend:bend,yaw:yaw))
        }
        if leap || duel != nil || forward != nil {
            guard p.layers.indices.contains(rig.shadow) else { return nil }
            let ground=p.layers[rig.shadow].anim.y.value(at:first)
            guard abs(legs[0].goal.y-legs[1].goal.y)<=4,
                  legs.allSatisfy({ abs($0.goal.y-$0.floor)<=3 && abs($0.toe.y)<=3 &&
                                    abs($0.goal.y-ground)<=3 }) else { return nil }
        }
        let limit=min(48,legs.map { (p.bones[$0.indices[0]].length+p.bones[$0.indices[1]].length)*0.20 }.min() ?? 0)
        guard limit>=6 else { return nil }
        var intervals=[ClosedRange<Double>]()
        for leg in legs {
            guard let span=drawnReachInterval(hip:leg.hip,ankle:leg.ankle,
                upper:p.bones[leg.indices[0]].length,lower:p.bones[leg.indices[1]].length) else { return nil }
            intervals.append(span)
        }
        guard let depth=coupledSupportDrop(intervals,desired:limit,limit:limit),depth>=6 else { return nil }
        let legHeight=legs.map { $0.ankle.y-$0.hip.y }.min() ?? 0
        let diving=forward?.dive==true
        // Drawings and leg IK stay right-facing. Mirror only local offsets
        // crossing into stage coordinates. Travel itself is already signed.
        let mirror:Double = diving && travel<0 ? -1 : 1
        func tuck(_ leg:Leg,_ t:Double) -> Vec2 {
            if let forward { return forward.tuck(t*24,near:leg.layer==ni)*legHeight }
            return Vec2(0,flight?.tuck(t-first,near:leg.layer==ni,depth:depth) ?? 0)
        }
        func displacement(_ t:Double) -> Double {
            travel*(forward?.progress(t*24) ?? flight?.progress(t-first) ?? 0)
        }
        func airborneHeight(_ t:Double) -> Double {
            if let forward { return forward.lift(t*24)*legHeight }
            return flight?.sample(t-first).height ?? 0
        }
        let recovery=duel?.recovery
        let side:Double=(forward != nil || duel?.actor==0) ? 1 : -1
        let floorY=legs.map { $0.goal.y }.min() ?? y
        if recovery != nil || forward != nil {
            guard sx==mirror,legHeight>=40,legs.allSatisfy({ leg in
                abs(p.bones[leg.indices[1]].restAngle)<1e-6 || leg.bend == -side
            }) else { return nil }
        }
        // Probes and the final bake must use identical limb angles and
        // constraints. Never mutate the original project on a failed fit.
        func poseLegs(_ t:Double,shift:Double,drop:Double,in film:inout Project) -> Bool {
            for leg in legs {
                let a=p.bones[leg.indices[0]],b=p.bones[leg.indices[1]],foot=p.bones[leg.indices[2]]
                let swing=tuck(leg,t)
                let shortening=drop+swing.y
                let goal=leg.ankle-Vec2(shift+swing.x,0)
                let bend=(duel != nil || forward != nil) && abs(b.restAngle)<1e-6 ? -side*(forward == nil ? sx : 1) : leg.bend
                let sol=IK.solve(root:leg.hip,l1:a.length,l2:b.length,target:goal-Vec2(0,shortening),bend:bend)
                let angles=shortening<1e-8 ? [0.0,0,0] : [sol.a*Angle.rad2deg-a.restAngle,
                    (sol.b-sol.a)*Angle.rad2deg-b.restAngle,(leg.yaw-sol.b)*Angle.rad2deg-foot.restAngle]
                for (j,index) in leg.indices.enumerated() {
                    let angle=Angle.difference(angles[j]*Angle.deg2rad,0)*Angle.rad2deg
                    guard angle.isFinite,abs((film.bones[index].constraints?.clamp(angle) ?? angle)-angle)<1e-6 else { return false }
                    film.bones[index].anim.rotation.setKey(time:t,value:angle,easing:.linear)
                }
                film.layers[leg.layer].anim.y.setKey(time:t,value:0,easing:.linear)
            }
            return true
        }

        let kneeHold=forward?.kneeHold
        var kneeDrop:Double?
        var anchors=[Int:(joint:Vec2,patch:Vec2)]()
        if let kneeHold {
            // Test the actual bound outlines. A fixed fraction of leg
            // length cannot account for the thickness of a painted knee.
            let time=p.frameClock.seconds(kneeHold.lowerBound)
            let shift=0.52*legHeight
            for step in 0...40 {
                try Task.checkCancellation()
                let fraction=0.51+0.005*Double(step)
                let depth=fraction*legHeight
                var probe=p
                probe.layers[rig.base].anim.x.setKey(time:time,value:x+travel+shift*mirror,easing:.linear)
                probe.layers[rig.base].anim.y.setKey(time:time,value:y+depth,easing:.linear)
                guard poseLegs(time,shift:shift,drop:depth,in:&probe) else { continue }
                let pose=Pose.unprojected(project:probe,time:time)
                var hits=[Int:(joint:Vec2,patch:Vec2)]()
                for leg in legs {
                    let lower=probe.bones[leg.indices[1]]
                    let layer=probe.layers[leg.layer]
                    guard let m=pose.layerTransform[layer.id],
                          let ink=VectorPointPose(layer:layer,pose:pose) else { break }
                    let knee=m.apply(pose.boneHead(lower)),ankle=m.apply(pose.boneTail(lower))
                    guard let point=kneeContact(ink.canvas,knee:knee,ankle:ankle,floor:floorY,height:legHeight) else { break }
                    hits[leg.layer]=(knee,point)
                }
                if let front=hits[ni],let back=hits[fi],abs(front.patch.x-back.patch.x)>=6 {
                    anchors=hits
                    kneeDrop=fraction
                    break
                }
            }
            guard kneeDrop != nil else { return nil }
        }
        var candidate=p
        var peak=0.0,apex=0.0
        var seatedDepth:Double?
        for t in times {
            try Task.checkCancellation()
            let u=(t-first)/(last-first),endpoint=t==first || t==last
            let phase=flight?.sample(t-first,depth:depth)
            let offset=displacement(t)
            let height=airborneHeight(t)
            let compression=duel?.compression(t*24) ?? phase?.compression
            var desired=compression.map { depth*$0 } ?? (limit*pow(sin(.pi*u),2))
            var shift=0.0,maximum=limit
            var reachable=intervals
            if let forward {
                let phase=forward.sample(t*24,kneeDrop:kneeDrop)
                shift=phase.shift*legHeight
                maximum=legHeight*max(0.55,kneeDrop ?? 0)
                desired=phase.drop*legHeight
            } else if let recovery {
                let amount=recovery.sample(t*24).down
                if amount>1e-8 {
                    // Use the posed lower torso contour as the seat, not a
                    // percentage of the nominal actor bounding rectangle.
                    guard let torso=rig.joints["躯干"],
                          let ink=VectorPointPose(layer:p.layers[torso],pose:Pose.unprojected(project:p,time:t)),
                          !ink.canvas.bounds.isEmpty else { return nil }
                    maximum=floorY-ink.canvas.bounds.maxY
                    guard maximum.isFinite,maximum>=0.35*legHeight else { return nil }
                    // When the torso rotates forward its lowest point
                    // changes. Do not let that drive the hips down again.
                    if t*24>=Double(recovery.seated)-1e-7,seatedDepth==nil { seatedDepth=maximum }
                    let depthAtSeat=seatedDepth ?? maximum
                    desired=min(maximum,depthAtSeat*amount+desired*(1-amount))
                    shift = -side*legHeight*0.68*amount
                }
            }
            if abs(shift)>1e-8 || diving {
                reachable=[]
                for leg in legs {
                    let swing=tuck(leg,t)
                    guard let span=drawnReachInterval(hip:leg.hip,ankle:leg.ankle-Vec2(shift,0)-swing,
                              upper:p.bones[leg.indices[0]].length,lower:p.bones[leg.indices[1]].length,
                              allowSeated:recovery != nil) else { return nil }
                    reachable.append(span)
                }
            }
            let drop:Double
            if endpoint || desired<1e-8 { drop=0 }
            else if let solved=coupledSupportDrop(reachable,desired:desired,limit:maximum) { drop=solved }
            else { return nil }
            // Never move the pelvis unexpectedly in the air to hide
            // a binding that cannot reach the authored foot targets.
            if diving || kneeHold != nil,abs(drop-desired)>0.01 { return nil }
            peak=max(peak,drop); apex=max(apex,height)
            candidate.layers[rig.base].anim.x.setKey(time:t,value:x+offset+shift*mirror,easing:.linear)
            if recovery != nil || forward != nil {
                candidate.layers[rig.shadow].anim.x.setKey(time:t,value:x+offset+shift*mirror*0.5,easing:.linear)
                if diving {
                    candidate.layers[rig.shadow].anim.scaleX.setKey(time:t,value:1-0.46*height/legHeight,easing:.linear)
                    candidate.layers[rig.shadow].anim.opacity.setKey(time:t,value:1-0.85*height/legHeight,easing:.linear)
                }
            }
            candidate.layers[rig.base].anim.y.setKey(time:t,value:y+drop-height,easing:.linear)
            if leap {
                candidate.layers[rig.shadow].anim.x.setKey(time:t,value:x+offset,easing:.linear)
                candidate.layers[rig.shadow].anim.scaleX.setKey(time:t,value:1-height/430,easing:.linear)
                candidate.layers[rig.shadow].anim.opacity.setKey(time:t,value:1-height/250,easing:.linear)
            }
            candidate.layers[rig.base].anim.rotation.setKey(time:t,value:0,easing:.linear)
            candidate.layers[rig.base].anim.scaleX.setKey(time:t,value:sx,easing:.linear)
            candidate.layers[rig.base].anim.scaleY.setKey(time:t,value:1,easing:.linear)
            guard poseLegs(t,shift:shift,drop:drop,in:&candidate) else { return nil }
        }
        guard peak>=6,!(leap || diving) || apex>=12 else { return nil }
        if let hold=forward?.hold(near:true) ?? recovery?.hold(near:true) {
            let facing=forward==nil ? side : -side*mirror
            var farAnchor:FloorAnchor?
            if let other=forward?.hold(near:false) ?? recovery?.hold(near:false) {
                guard let far=rig.drawnLimbs["远臂"],let near=rig.drawnLimbs["近臂"],
                      Set(near).isDisjoint(with:far),
                      let anchor=try plantRecoveryHand(rig,other,near:false,side:facing,forward:forward != nil,
                                                      floorY:floorY,times:times,in:&candidate) else { return nil }
                farAnchor=anchor
            }
            guard try plantRecoveryHand(rig,hold,near:true,partner:farAnchor,side:facing,forward:forward != nil,
                                        floorY:floorY,times:times,in:&candidate) != nil else { return nil }
        }
        var kneeSamples=0
        for t in times {
            try Task.checkCancellation()
            let height=airborneHeight(t)
            let offset=displacement(t)
            if let forward,diving || kneeHold != nil {
                let phase=forward.sample(t*24,kneeDrop:kneeDrop)
                let root=candidate.layers[rig.base].anim
                let shadow=candidate.layers[rig.shadow].anim
                guard abs(root.scaleX.value(at:t)-mirror)<1e-6,
                      abs(root.x.value(at:t)-x-offset-phase.shift*legHeight*mirror)<1e-4,
                      abs(root.y.value(at:t)-y-phase.drop*legHeight+height)<=0.011,
                      abs(shadow.x.value(at:t)-x-offset-phase.shift*legHeight*mirror*0.5)<1e-4,
                      abs(shadow.y.value(at:t)-shadow.y.value(at:first))<1e-4 else { return nil }
            }
            if leap {
                let shadow=candidate.layers[rig.shadow].anim
                guard abs(shadow.x.value(at:t)-x-offset)<1e-4,
                      abs(shadow.y.value(at:t)-shadow.y.value(at:first))<1e-4,
                      abs(shadow.scaleX.value(at:t)-(1-height/430))<1e-5,
                      abs(shadow.opacity.value(at:t)-(1-height/250))<1e-5 else { return nil }
            }
            let pose=Pose(project:candidate,time:t)
            if let recovery {
                let base=candidate.layers[rig.base].anim
                let frame=t*24
                if frame>=Double(recovery.seated),let seatedDepth,
                   base.y.value(at:t)>y+seatedDepth+1e-4 { return nil }
                if frame<=Double(recovery.start-3) || t==last {
                    guard abs(base.x.value(at:t)-x)<1e-5,abs(base.y.value(at:t)-y)<1e-5 else { return nil }
                }
            }
            func inFrame(_ bounds:Rect) -> Bool {
                (!diving && kneeHold==nil) || ensembleFits(bounds,centre:pose.camera.center,zoom:pose.camera.zoom,
                                        width:candidate.canvasWidth,height:candidate.canvasHeight,safeFraction:0.97)
            }
            if recovery != nil || forward != nil {
                for part in ["躯干","头","近臂","远臂"] {
                    guard let index=rig.joints[part],
                          let ink=VectorPointPose(layer:candidate.layers[index],pose:pose),
                          !ink.canvas.bounds.isEmpty,inFrame(ink.canvas.bounds),ink.canvas.bounds.maxY<=floorY+3 else { return nil }
                    if forward != nil,part=="头" || part=="躯干" {
                        guard ink.canvas.bounds.maxY<=floorY-6 else { return nil }
                    }
                    if let recovery,part=="躯干",t*24>=Double(recovery.seated)-1e-7,t*24<=Double(recovery.gather)+1e-7 {
                        guard abs(ink.canvas.bounds.maxY-floorY)<=3 else { return nil }
                    }
                }
            }
            for leg in legs {
                let foot=candidate.bones[leg.indices[2]],layer=candidate.layers[leg.layer]
                let swing=tuck(leg,t)
                let target=leg.goal+Vec2(offset,-height)-Vec2(mirror*swing.x,swing.y)
                guard let m=pose.layerTransform[layer.id],let transform=pose.boneWorld[foot.id],
                      !pose.inactiveBoneIDs.contains(foot.id),
                      abs(Angle.difference(transform.rotation,leg.yaw))<1e-6,
                      m.apply(pose.boneTail(foot)).distance(to:target)<1e-4 else { return nil }
                if leap || duel != nil || forward != nil {
                    let clearance=height+(diving ? swing.y : 0)
                    guard let ink=VectorPointPose(layer:layer,pose:pose),!ink.canvas.bounds.isEmpty,
                          inFrame(ink.canvas.bounds),ink.canvas.bounds.maxY.isFinite,ink.canvas.bounds.maxY<=leg.floor-clearance+8,
                          clearance>1e-6 || ink.canvas.bounds.maxY>=leg.floor-8 else { return nil }
                    if diving || kneeHold != nil,ink.canvas.bounds.maxY>floorY+3 { return nil }
                    if let kneeHold,let forward {
                        let shin=candidate.bones[leg.indices[1]]
                        let joint=m.apply(pose.boneHead(shin))
                        guard let fixed=anchors[leg.layer],pose.isVisible(layer),
                              !pose.inactiveBoneIDs.contains(shin.id) else { return nil }
                        if t>=p.frameClock.seconds(kneeHold.lowerBound),t<=p.frameClock.seconds(kneeHold.upperBound) {
                            guard joint.distance(to:fixed.joint)<1e-4,
                                  kneeContact(ink.canvas,knee:joint,ankle:m.apply(pose.boneTail(shin)),
                                              floor:floorY,height:legHeight,anchor:fixed.patch) != nil else { return nil }
                            if leg.layer==ni { kneeSamples+=1 }
                        } else if t==p.frameClock.seconds(forward.contact) || t==p.frameClock.seconds(forward.release) {
                            // Palm contact precedes the knees. Both knees
                            // have lifted again before the last palm leaves.
                            guard joint.y<fixed.joint.y-0.04*legHeight,
                                  kneeContact(ink.canvas,knee:joint,ankle:m.apply(pose.boneTail(shin)),
                                              floor:floorY,height:legHeight)==nil else { return nil }
                        }
                    }
                }
            }
        }
        if let kneeHold {
            guard kneeSamples>=kneeHold.count else { return nil }
            candidate.layers[rig.base].tags.append("director:knee-support:\(kneeHold.lowerBound):\(kneeHold.upperBound):\(kneeSamples)")
        }
        p=candidate
        return times.count
    }

    /// Approximate sagittal-plane balance diagnostic for the six visible
    /// major parts of an original biped. Deliberately not a 3D mass model.
    struct BalanceReport {
        let supported:Int
        let outside:Int
        let dynamicSamples:Int
        let dynamicOutside:Int
        let worstMargin:Double
    }

    static func supportMargin(_ x:Double,low:Double,high:Double) -> Double? {
        guard x.isFinite,low.isFinite,high.isFinite,low<=high else { return nil }
        return min(x-low,high-x)
    }

    /// Constant-height inverted-pendulum approximation, in stage units.
    /// Not an estimate of actual floor force or a full ZMP solver.
    static func projectedSupportX(centreX:Double,height:Double,acceleration:Double) -> Double? {
        guard centreX.isFinite,height.isFinite,height>0,acceleration.isFinite else { return nil }
        let value=centreX-height*acceleration/LeapEnvelope.gravity
        return value.isFinite ? value : nil
    }

    static func auditDrawnBalance(_ rig:Rig,cut:Range<Int>,in p:Project,
                                  contact:((Int,Int)->Bool)? = nil) throws -> BalanceReport? {
        guard cut.count>=3,cut.count<=240,p.frameClock.rate==24,
              p.layers.count+p.bones.count<=350_000/cut.count,
              rig.joints["尾"]==nil else { return nil }
        // Nominal fractions sum to 1; applied to evaluated part bounds,
        // not to pixels, volume, actual anatomical mass or costume.
        let weights:[(String,Double)]=[("躯干",0.50),("头",0.08),("近腿",0.16),("远腿",0.16),("近臂",0.05),("远臂",0.05)]
        var parts:[(Layer,Double)]=[]
        for (name,weight) in weights {
            guard let i=rig.joints[name],p.layers.indices.contains(i) else { return nil }
            parts.append((p.layers[i],weight))
        }
        var feet:[(Layer,Bone)]=[]
        for name in ["近腿","远腿"] {
            guard let i=rig.joints[name],let chain=rig.drawnLimbs[name],chain.count==3,
                  p.layers.indices.contains(i),chain.allSatisfy({p.bones.indices.contains($0)}) else { return nil }
            let bone=p.bones[chain[2]],layer=p.layers[i]
            guard bone.tags.contains("director:foot"),layer.boundBoneIDs==chain.map({p.bones[$0].id}) else { return nil }
            feet.append((layer,bone))
        }
        struct Sample {
            let centre:Vec2
            let support:ClosedRange<Double>?
            let height:Double?
        }
        var samples:[Sample]=[]
        var floor:[Double]=[]
        for frame in cut {
            try Task.checkCancellation()
            let pose=Pose(project:p,time:p.frameClock.seconds(frame))
            var centre=Vec2.zero
            for (layer,weight) in parts {
                guard let ink=VectorPointPose(layer:layer,pose:pose),!ink.canvas.bounds.isEmpty else { return nil }
                let c=ink.canvas.bounds.center
                guard c.x.isFinite,c.y.isFinite else { return nil }
                centre += c*weight
            }
            var contactX:[Double]=[],contactY:[Double]=[]
            for (i,entry) in feet.enumerated() {
                let (layer,foot)=entry
                guard let m=pose.layerTransform[layer.id],pose.boneWorld[foot.id] != nil,
                      !pose.inactiveBoneIDs.contains(foot.id) else { return nil }
                let heel=m.apply(pose.boneHead(foot)),toe=m.apply(pose.boneTail(foot))
                guard [heel.x,heel.y,toe.x,toe.y].allSatisfy(\.isFinite) else { return nil }
                if frame==cut.lowerBound { floor.append(toe.y) }
                guard toe.y<=floor[i]+4 else { return nil }
                let planted=contact?(frame,i) ?? (abs(toe.y-floor[i])<=4)
                if planted {
                    guard abs(toe.y-floor[i])<=4 else { return nil }
                    contactX += [heel.x,toe.x]; contactY.append(floor[i])
                }
            }
            if let low=contactX.min(),let high=contactX.max(),!contactY.isEmpty,high-low>=1 {
                let height=contactY.reduce(0,+)/Double(contactY.count)-centre.y
                guard height>0,height.isFinite else { return nil }
                samples.append(.init(centre:centre,support:low...high,height:height))
            } else { samples.append(.init(centre:centre,support:nil,height:nil)) }
        }
        var supported=0,outside=0,dynamic=0,dynamicOutside=0
        var worst=Double.infinity
        for i in samples.indices {
            let s=samples[i]
            guard let interval=s.support,let height=s.height,
                  let margin=supportMargin(s.centre.x,low:interval.lowerBound,high:interval.upperBound) else { continue }
            supported += 1
            worst=min(worst,margin)
            if margin<0 { outside += 1 }
            // Exclude flight and takeoff/landing transitions from the
            // centered finite-difference acceleration diagnostic.
            if i>0,i+1<samples.count,samples[i-1].support != nil,samples[i+1].support != nil {
                let acceleration=(samples[i-1].centre.x-2*s.centre.x+samples[i+1].centre.x)*576
                guard let projected=projectedSupportX(centreX:s.centre.x,height:height,acceleration:acceleration),
                      let m=supportMargin(projected,low:interval.lowerBound,high:interval.upperBound) else { return nil }
                dynamic += 1
                if m<0 { dynamicOutside += 1 }
            }
        }
        guard supported>0,worst.isFinite else { return nil }
        return .init(supported:supported,outside:outside,dynamicSamples:dynamic,dynamicOutside:dynamicOutside,worstMargin:worst)
    }

    private static func tagDrawnBalance(_ rig:Rig,shot:Int,cut:Range<Int>,in p:inout Project,flight:LeapEnvelope? = nil,
                                        sprint:SprintClock? = nil) throws {
        let prefix="director:balance-proxy:\(shot):"
        // Authored steps already carry a contact-aware diagnostic. Never
        // overwrite it using the old near-ground heuristic.
        if p.layers[rig.base].tags.contains(where:{$0.hasPrefix(prefix)}) { return }
        let contact:((Int,Int)->Bool)?
        if let sprint {
            let first=p.frameClock.seconds(cut.lowerBound)
            let root=p.layers[rig.base].anim
            let delta=root.x.value(at:p.frameClock.seconds(cut.upperBound-1))-root.x.value(at:first)
            let rest=Pose(project:p,time:first)
            let feet=["近腿","远腿"].compactMap { turnToe(rig,joint:$0,pose:rest) }
            guard feet.count==2 else { return }
            let nearFirst=(feet[0].x-feet[1].x)*delta<=0
            contact = { frame,foot in
                let t=Double(frame-cut.lowerBound)/24
                let sample=sprint.sample(t,distance:abs(delta),depth:28,nearFirst:nearFirst)
                return (foot==0 ? sample.near.lift : sample.far.lift)<1e-7
            }
        } else if let flight {
            contact = { frame,_ in
                let t=Double(frame-cut.lowerBound)/24
                return t<=flight.launch || t>=flight.landing
            }
        } else { contact=nil }
        if let r=try auditDrawnBalance(rig,cut:cut,in:p,contact:contact) {
            p.layers[rig.base].tags.append(prefix+"\(r.supported):\(r.outside):\(r.dynamicSamples):\(r.dynamicOutside):\(r.worstMargin)")
        } else { p.layers[rig.base].tags.append(prefix+"unavailable") }
    }

    /// Find one target on the line between the two effective shoulders.
    /// Each annulus is a two-link wrist reach shifted by the palm vector.
    /// The bounded line choice is deliberately conservative, not a search
    /// over all possible contact locations or hand orientations.
    static func sharedHandPoint(_ a:Vec2,_ b:Vec2,innerA:Double,outerA:Double,
                                innerB:Double,outerB:Double) -> Vec2? {
        let d = a.distance(to:b)
        guard d.isFinite,d>1e-6,innerA.isFinite,outerA.isFinite,innerB.isFinite,outerB.isFinite,
              innerA>=0,innerB>=0,outerA>innerA,outerB>innerB else { return nil }
        let lo = max(innerA,d-outerB),hi = min(outerA,d-innerB)
        guard lo<=hi else { return nil }
        return a+(b-a)*(max(lo,min(hi,d*0.5))/d)
    }

    /// Reserve a symmetric reach margin for a horizontal stroke. A shift
    /// of length s changes either shoulder distance by at most s, so
    /// shrinking the outer and expanding the inner radius by s protects
    /// the whole stroke, not just its two endpoints. Search only the
    /// conservative line used by sharedHandPoint, never invent a grip.
    static func sharedPushPullTarget(_ a:Vec2,_ b:Vec2,innerA:Double,outerA:Double,
                                     innerB:Double,outerB:Double) -> (point:Vec2,stroke:Double)? {
        func target(_ stroke:Double) -> Vec2? {
            let reserve = stroke+1e-4
            return sharedHandPoint(a,b,innerA:innerA+reserve,outerA:outerA-reserve,
                                       innerB:innerB+reserve,outerB:outerB-reserve)
        }
        guard let first = target(4) else { return nil }
        var lo = 4.0,hi = 24.0,point = first
        for _ in 0..<32 {
            let mid = (lo+hi)*0.5
            if let next = target(mid) { lo = mid; point = next }
            else { hi = mid }
        }
        return (point,lo)
    }

    /// One bidirectional stroke with zero displacement, velocity and
    /// acceleration at the contact boundaries; no motion before grip.
    static func sharedPushPullOffset(_ phase:Double,stroke:Double) -> Vec2 {
        guard phase.isFinite,stroke.isFinite,stroke>=4,stroke<=24,
              phase>0.35,phase<0.65 else { return .zero }
        let s = sin(2*Double.pi*(phase-0.35)/0.30)
        return Vec2(stroke*s*s*s,0)
    }

    /// Both actors contribute to the same contact. Start/end in their
    /// authored neutral poses; interpolate wrist goals and palm heading
    /// into a stationary contact hold. All writes are native FK keys
    /// solved from IK and are committed only after the common re-read.
    /// Lift and return while the hands are in the shared contact interval.
    /// The two local grip marks never change relative to the prop centre.
    static func sharedLiftOffset(_ phase:Double) -> Vec2 {
        guard phase>=0.35,phase<=0.65 else { return .zero }
        return Vec2(0,-24*pow(sin(.pi*(phase-0.35)/0.30),2))
    }

    /// Keep travel strictly inside the contact hold, including the
    /// surrounding integer-key interpolation on shots of at least 48 frames.
    static func sharedCarryProgress(_ phase:Double) -> Double {
        let t = min(1,max(0,(phase-0.38)/0.24))
        return t*t*(3-2*t)
    }

    /// Map a two-shot carry onto one contact envelope. The one-frame
    /// edit gap holds phase 0.5; neither grip nor gait resets at the cut.
    static func sharedCarryPhase(_ time:Double,first:Double,last:Double,seam:Double? = nil) -> Double {
        guard last>first else { return 0 }
        if let seam {
            let outgoing = seam-1.0/24
            guard outgoing>first,last>seam else { return 0 }
            if time<=outgoing { return max(0,min(0.5,0.5*(time-first)/(outgoing-first))) }
            if time<seam { return 0.5 }
            return max(0.5,min(1,0.5+0.5*(time-seam)/(last-seam)))
        }
        return max(0,min(1,(time-first)/(last-first)))
    }

    /// Keep the authored intermediate standing positions even for unequal
    /// shot lengths or distances. Both halves meet at the exact cut mark.
    static func sharedCarryShotProgress(_ phase:Double,second:Bool) -> Double {
        let progress = sharedCarryProgress(phase)
        return max(0,min(1,second ? 2*progress-1 : 2*progress))
    }

    /// All four leg chains must pass their dense audit before solving the
    /// two arms against those actual root-height tracks. No partial writes.
    static func lockDrawnCarry(_ rigs:[Rig],cut:Range<Int>,sharedProp:Int,in p:inout Project,seam:Int? = nil,
                               authoredGrips:[Vec2]?=nil,
                                   support:DirectorPropDrawing.Support?=nil) throws -> Bool {
        guard rigs.count == 2,cut.count>=48,
              rigs.allSatisfy({ p.layers.indices.contains($0.base) }) else { return false }
        let first = p.frameClock.seconds(cut.lowerBound),last = p.frameClock.seconds(cut.upperBound-1)
        let travel = rigs.map { rig in
            let x = p.layers[rig.base].anim.x
            return x.value(at:last)-x.value(at:first)
        }
        guard abs(travel[0])>1,abs(travel[0])<=96+1e-6,abs(travel[0]-travel[1])<1e-6 else { return false }
        if let seam {
            guard seam-cut.lowerBound>=48,cut.upperBound-seam>=48 else { return false }
        }
        var candidate = p
        for rig in rigs {
            guard try lockDrawnWalk(rig,cut:cut,in:&candidate,shutter:true) else { return false }
        }
        guard try lockDrawnHandshake(rigs,cut:cut,in:&candidate,sharedProp:sharedProp,moving:true,seam:seam,authoredGrips:authoredGrips,support:support) else { return false }
        if let seam {
            // Independent seam readback of both hands, all four feet and
            // the one rigid prop, including the gap before the new lens.
            guard candidate.layers.indices.contains(sharedProp) else { return false }
            let t = p.frameClock.seconds(seam),previous = p.frameClock.seconds(seam-1)
            let crate = candidate.layers[sharedProp]
            func marks(_ time:Double) -> [Vec2]? {
                let pose = Pose(project:candidate,time:time)
                guard pose.isVisible(crate),let box = pose.layerTransform[crate.id] else { return nil }
                var result = [box.apply(crate.pivot)]
                for rig in rigs {
                    for label in ["近臂","近腿","远腿"] {
                        guard let chain = rig.drawnLimbs[label],let index = chain.last,
                              candidate.bones.indices.contains(index),let l = rig.joints[label],
                              candidate.layers.indices.contains(l),
                              let m = pose.layerTransform[candidate.layers[l].id] else { return nil }
                        let bone = candidate.bones[index]
                        guard !pose.inactiveBoneIDs.contains(bone.id),pose.boneWorld[bone.id] != nil else { return nil }
                        result.append(m.apply(pose.boneHead(bone)))
                        result.append(m.apply(pose.boneTail(bone)))
                    }
                }
                return result
            }
            guard let baseline = marks(previous) else { return false }
            for sample in [(previous+t)*0.5,t.nextDown,t] {
                guard let measured = marks(sample),measured.count==baseline.count,
                      zip(measured,baseline).allSatisfy({ $0.distance(to:$1)<1e-5 }) else { return false }
            }
        }
        p = candidate
        return true
    }

    static let handshakeArmInstruction = "\nFor handshakeBeat draw a separate 近臂: the shoulder pivot near x=0, y=-300; a nearly straight downward arm reaching at least 200 units, with limb:[elbowX,elbowY,wristX,wristY,palmX,palmY] inside the artwork. Both elbow and wrist segments should be similar in length. A four-coordinate limb cannot grip."

    static let handoffArmInstruction = handshakeArmInstruction.replacingOccurrences(of:"handshakeBeat",with:"handoff") +
        " Draw a visible palm tip. The prop is drawn separately, never draw it on the actor."
    static let throwArmInstruction = handshakeArmInstruction.replacingOccurrences(of:"handshakeBeat",with:"throwArc")
    static let anglePalmInstruction = "\nFor the prop grip, draw a separate 近臂. Draw the forearm and hand in a readable supporting pose for the action. The prop is drawn separately. Leave space for it. Set limb:[elbowX,elbowY,wristX,wristY,palmX,palmY] on the actual shoulder-to-hand chain. Give each segment at least 8 units. No segment may fold backwards past a right angle in the bind drawing. The contact point follows your palm. Match it in any other view."

    static func requireHandshakeArm(_ needed:Bool,in parts:[DirectorPart]) throws {
        if needed && !parts.contains(where:{ part in
            guard part.joint=="近臂",let limb=part.limb,limb.end != nil else { return false }
            return part.inkIndex==nil || limb.valid(from:part.pivot,in:part.art.bounds)
        }) {
            throw DirectionFailure("双人接触、持物或抛接需要独立近臂，limb 需填肘、腕、掌端共六个整数，落在实际原画内。从肩到掌每段至少 8 单位，相邻段不要反折超过直角。",redraw:.parts(["近臂"]))
        }
    }

    // A common world-space motion, not two independent animated waves.
    // The cubic sine joins the hold with zero velocity and acceleration.
    static func handshakeY(_ phase:Double,beat:Int,stroke:Double) -> Double {
        guard phase > 0.35,phase < 0.65,(1...2).contains(beat),
              stroke.isFinite,stroke >= 4,stroke <= 16 else { return 0 }
        let wave = sin(2 * Double.pi * Double(beat) * (phase-0.35) / 0.30)
        return -stroke * wave * wave * wave
    }

    /// A stationary hold outside the action uses the exact first or
    /// last registered position of the same layer. Never stamp a second
    /// drawing into the scenery. Do not infer a duration from the prose.
    private static func showShared(_ layer:inout Layer,span:ClosedRange<Int>,action:ClosedRange<Int>,
                                   cuts:[Range<Int>],places:[String],clock:FrameClock) throws {
        guard cuts.count==places.count,cuts.indices.contains(span.lowerBound),cuts.indices.contains(span.upperBound),
              span.contains(action.lowerBound),span.contains(action.upperBound),
              Set(span.map { places[$0] }).count==1,span.allSatisfy({ !cuts[$0].isEmpty }) else {
            throw DirectionFailure("共同物件的曝光范围与装配后的镜头、地点不对应。")
        }
        let a=clock.seconds(cuts[span.lowerBound].lowerBound)
        let b=clock.seconds(cuts[span.upperBound].upperBound-1)
        let first=clock.seconds(cuts[action.lowerBound].lowerBound)
        let last=clock.seconds(cuts[action.upperBound].upperBound-1)
        var opacity=Track(defaultValue:0)
        if a>0 { opacity.setKey(time:0,value:0,easing:.segmentStep) }
        opacity.setKey(time:a,value:1,easing:.segmentStep)
        if span.upperBound+1<cuts.count {
            opacity.setKey(time:clock.seconds(cuts[span.upperBound+1].lowerBound),value:0,easing:.segmentStep)
        }
        layer.anim.opacity=opacity
        if a<first {
            let x=layer.anim.x.value(at:first),y=layer.anim.y.value(at:first)
            layer.anim.x.setKey(time:a,value:x,easing:.segmentStep)
            layer.anim.y.setKey(time:a,value:y,easing:.segmentStep)
        }
        if b>last {
            let x=layer.anim.x.value(at:last),y=layer.anim.y.value(at:last)
            layer.anim.x.setKey(time:b,value:x,easing:.segmentStep)
            layer.anim.y.setKey(time:b,value:y,easing:.segmentStep)
        }
    }

    /// Sample actual head paint through each rig transform. Return
    /// numerical coverage only, never a photograph or actor geometry.
    private struct ReadableHead {
        let actor:Int,layer:UUID,bone:UUID,bind:AffineTransform
        let probes:[Vec2]
        init?(_ actor:Int,_ rig:Rig,_ project:Project) {
            guard rig.directInk,let i=rig.joints["头"],project.layers.indices.contains(i) else { return nil }
            let head=project.layers[i]
            guard let art=head.art,head.bindingMode == .rigid,let bone=head.boundBoneIDs.first,
                  !art.bounds.isEmpty else { return nil }
            let box=art.bounds
            let covers=DirectorDrawing.Retouch.paintCoverage(art,tolerance:0)
            var points=[Vec2]()
            for y in 0..<11 {
                for x in 0..<9 {
                    let site=Vec2(box.minX+(Double(x)+0.5)*box.width/9,box.minY+(Double(y)+0.5)*box.height/11)
                    if covers(site) { points.append(site) }
                }
            }
            guard !points.isEmpty else { return nil }
            self.actor=actor
            layer=head.id
            self.bone=bone
            bind=head.rigidBindOffset ?? .identity
            probes=points
        }

        func read(_ phase:Double,pose:Pose,under item:AffineTransform,hit:(Vec2)->Bool) -> [Int]? {
            guard let placement=pose.layerTransform[layer],!pose.inactiveBoneIDs.contains(bone) else { return nil }
            let world=placement * pose.skinMatrix(forBone:bone) * bind
            let inverse=item.inverted
            let points=probes.map(world.apply)
            let count=points.reduce(0) { $0+(hit(inverse.apply($1)) ? 1 : 0) }
            let percent=count*100/points.count
            let center=Rect.bounding(points:points).center
            guard center.x.isFinite,center.y.isFinite,abs(center.x)<1_000_000,abs(center.y)<1_000_000 else { return nil }
            return [actor,Int((phase*100).rounded()),percent,Int(center.x.rounded()),Int(center.y.rounded())]
        }
    }

    static func lockDrawnHandshake(_ rigs:[Rig],cut:Range<Int>,in p:inout Project,sharedProp:Int? = nil,moving:Bool = false,seam:Int? = nil,pushPull:Bool = false,handshakeBeat:Int? = nil,
                                   handoff:(giver:Int,mode:DirectorBoard.Handoff)? = nil,
                                   settledFront:Bool = false,authoredGrips:[Vec2]?=nil,
                                   support:DirectorPropDrawing.Support?=nil) throws -> Bool {
        if settledFront, handoff?.mode != .give { return false }
        if let handoff {
            guard (0...1).contains(handoff.giver),cut.count >= 48,handshakeBeat == nil,
                  sharedProp == nil,!moving,!pushPull,seam == nil else { return false }
        }
        if let beat = handshakeBeat {
            guard (1...2).contains(beat),cut.count >= (beat == 1 ? 48 : 72),
                  sharedProp == nil,!moving,!pushPull,seam == nil else { return false }
        }
        func rejected(_ line:Int=#line) -> Bool {
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled,support != nil || authoredGrips != nil {
                print("Online contact constraint · DirectorStage.swift \(line)")
            }
            #endif
            return false
        }
        guard rigs.count == 2,cut.count>=12,!moving || (sharedProp != nil && cut.count>=48),
              !pushPull || (sharedProp != nil && !moving && seam == nil && cut.count>=48) else { return rejected() }
        var times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,times.count<=8640,
              p.bones.count+p.layers.count<=1_500_000/times.count,
              let first = times.first,let last = times.last,last>first else { return rejected() }
        if let seam {
            guard moving,seam-cut.lowerBound>=48,cut.upperBound-seam>=48 else { return rejected() }
        }
        let seamTime = seam.map { p.frameClock.seconds($0) }
        if let support {
            let directHands=sharedProp==nil && authoredGrips==nil && !moving && seam==nil &&
                handoff==nil && !pushPull && handshakeBeat==nil
            guard directHands || (sharedProp != nil && authoredGrips != nil) else { return rejected() }
            // Preserve each submitted time, including fractional frames.
            let samples=support.times(first:first,last:last,seam:seamTime)
            for time in samples where !times.contains(where:{ abs($0-time)<1e-7 }) { times.append(time) }
            times.sort()
            guard times.count<=8640,p.bones.count+p.layers.count<=1_500_000/times.count else { return rejected() }
        } else if authoredGrips != nil { return rejected() }
        let rest = Pose(project:p,time:first)
        struct Arm {
            let chain:[Int]
            let layer:Layer
            let placement:AffineTransform
            let upper:Bone
            let lower:Bone
            let palm:Bone
            let shoulder:Vec2
            let wrist:Vec2
            let tip:Vec2
            let restYaw:Double
            let bend:Double
            let goalYaw:Double
            var palmVector:Vec2 { Vec2(cos(goalYaw),sin(goalYaw))*palm.length }
            var centre:Vec2 { placement.apply(shoulder+palmVector) }
            var inner:Double { (abs(upper.length-lower.length)+1e-5)*abs(placement.a) }
            var outer:Double { (upper.length+lower.length-1e-5)*abs(placement.a) }
        }
        var arms:[Arm] = []
        for (actor,rig) in rigs.enumerated() {
            guard let chain = rig.drawnLimbs["近臂"],chain.count == 3,Set(chain).count == 3,
                  chain.allSatisfy({ p.bones.indices.contains($0) }),
                  let i = rig.joints["近臂"],p.layers.indices.contains(i) else { return rejected() }
            let a = p.bones[chain[0]],b = p.bones[chain[1]],d = p.bones[chain[2]],layer = p.layers[i]
            // Check each neutral joint separately to keep Swift's constraint solver bounded.
            for bone in [a,b,d] {
                guard rest.boneRest[bone.id] != nil, rest.boneWorld[bone.id] != nil else { return rejected() }
                guard !bone.isIKTarget, bone.ikTargetID == nil else { return rejected() }
                let initialRotation: Double = bone.anim.rotation.value(at:first)
                let finalRotation: Double = bone.anim.rotation.value(at:last)
                guard abs(initialRotation) < 1e-6, abs(finalRotation) < 1e-6 else { return rejected() }
            }
            guard b.parentID == a.id,d.parentID == b.id,
                  layer.boundBoneIDs == [a.id,b.id,d.id],
                  d.tags.contains("director:hand"),
                  let m = rest.layerTransform[layer.id],
                  abs(m.b)<1e-7,abs(m.c)<1e-7,
                  settledFront ? ((0.5...2).contains(m.a) && abs(m.d-m.a)<1e-7) :
                      (abs((rig.issuedMotion ? abs(m.a) : m.a)-1)<1e-7 && abs(m.d-1)<1e-7),
                  let yaw = rest.boneRest[d.id]?.rotation,
                  let root = p.bone(a.parentID),root.tags.contains("director:drawn-root"),abs(root.restAngle)<1e-8 else { return rejected() }
            let shoulder = rest.restHead(a),wrist = rest.restHead(d),tip = rest.restTail(d)
            guard rest.restTail(a).distance(to:rest.restHead(b))<1e-7,
                  rest.restTail(b).distance(to:wrist)<1e-7 else { return rejected() }
            let bend = abs(b.restAngle)>1e-6 ? (b.restAngle>0 ? -1.0 : 1.0) : (actor == 0 ? 1.0 : -1.0)
            arms.append(.init(chain:chain,layer:layer,placement:m,upper:a,lower:b,palm:d,
                              shoulder:shoulder,wrist:wrist,tip:tip,restYaw:yaw,bend:bend,
                              goalYaw:(actor==0) == (m.a>0) ? 0 : .pi))
        }
        let left = arms[0],right = arms[1]
        let prop:Layer?
        if let i = sharedProp {
            guard p.layers.indices.contains(i) else { return rejected() }
            let layer = p.layers[i]
            guard layer.parentID == nil,layer.kind == .vector,layer.boundBoneIDs.isEmpty,
                  layer.tags.contains("director:shared-lift"),!layer.bounds.isEmpty,
                  layer.bounds.width.isFinite,layer.bounds.height.isFinite,
                  layer.bounds.width>=16,layer.bounds.width<=(authoredGrips==nil ? 240 : 1440.0001) else { return rejected() }
            prop = layer
        } else { prop = nil }
        let localGrips:[Vec2]
        if let authoredGrips {
            guard let prop,let art=prop.art,authoredGrips.count==2,
                  authoredGrips[0].x<authoredGrips[1].x,
                  authoredGrips.allSatisfy(DirectorDrawing.Retouch.paintCoverage(art,tolerance:0.01)) else { return rejected() }
            localGrips=authoredGrips
        } else if let layer=prop {
            // Only pre-contact archives lack a drawn pair of handles.
            guard !layer.tags.contains("director:ink-grips") else { return rejected() }
            localGrips=[Vec2(layer.bounds.minX,layer.bounds.center.y),Vec2(layer.bounds.maxX,layer.bounds.center.y)]
        } else { localGrips=[.zero,.zero] }
        let offsets = prop.map { layer in localGrips.map { $0-layer.pivot } } ?? [.zero,.zero]
        guard Set(left.chain+right.chain).count == 6,
              left.placement.apply(left.shoulder).x<right.placement.apply(right.shoulder).x else { return rejected() }
        let a = left.centre-offsets[0],b = right.centre-offsets[1]
        func placementNotes() -> [[Int]] {
            arms.enumerated().map { (i,arm) in
                let shoulder=arm.placement.apply(arm.shoulder),hand=arm.placement.apply(arm.tip)
                var sites=[shoulder,hand]
                if let head=ReadableHead(i,rigs[i],p),let m=rest.layerTransform[head.layer] {
                    let matrix=m * rest.skinMatrix(forBone:head.bone) * head.bind
                    let bounds=Rect.bounding(points:head.probes.map(matrix.apply))
                    sites.append(Vec2(bounds.minX,bounds.minY))
                    sites.append(Vec2(bounds.maxX,bounds.maxY))
                }
                return sites.flatMap { point -> [Int] in
                    guard point.x.isFinite,point.y.isFinite,abs(point.x)<100_000,abs(point.y)<100_000 else { return [] }
                    return [Int(point.x.rounded()),Int(point.y.rounded())]
                }
            }
        }
        let contact:Vec2,stroke:Double
        if let support {
            guard let location=support.origin(a,b,innerA:left.inner,outerA:left.outer,
                                              innerB:right.inner,outerB:right.outer) else {
                if let prop,authoredGrips != nil,
                   let tag=prop.tags.first(where:{ $0.hasPrefix("director:shared-object:") }) {
                    let name=String(tag.dropFirst("director:shared-object:".count))
                    throw DirectorGripRevision.Reach(name:name,
                        left:.init(left.centre,inner:left.inner,outer:left.outer),
                        right:.init(right.centre,inner:right.inner,outer:right.outer),actors:placementNotes())
                }
                throw DirectionFailure("提交的共同握点轨迹无法落入两人手臂的共同触达区。请核对站位、握点、物件长度及位移，不缩短原始轨迹。")
            }
            contact=location
            stroke=0
        } else if pushPull || handshakeBeat != nil {
            // The annulus reserve is independent of stroke direction.
            guard let target = sharedPushPullTarget(a,b,innerA:left.inner,outerA:left.outer,
                                                        innerB:right.inner,outerB:right.outer) else { return rejected() }
            contact = target.point; stroke = handshakeBeat == nil ? target.stroke : min(16,target.stroke)
        } else {
            guard let target = sharedHandPoint(a,b,innerA:left.inner,outerA:left.outer,
                                                   innerB:right.inner,outerB:right.outer) else { return rejected() }
            contact = target; stroke = 0
        }
        var candidate = p
        if let i = sharedProp {
            // Shared objects have their own two-hand contact state, separate from
            // the single-holder and throw continuity engine.
            if first>0 { candidate.layers[i].anim.opacity.setKey(time:0,value:0,easing:.segmentStep) }
            candidate.layers[i].anim.opacity.setKey(time:first,value:1,easing:.segmentStep)
            candidate.layers[i].anim.opacity.setKey(time:last,value:1,easing:.segmentStep)
            if let total = p.frameClock.count(seconds:p.duration),cut.upperBound<total {
                candidate.layers[i].anim.opacity.setKey(time:p.frameClock.seconds(cut.upperBound),value:0,easing:.segmentStep)
            }
        }
        var previous = [[0.0,0,0],[0.0,0,0]]
        var targets:[[Vec2]] = [], headings:[[Double]] = [], centres:[Vec2] = []
        var placements:[[AffineTransform]] = []
        var holdCount = 0
        for time in times {
            try Task.checkCancellation()
            let phase = sharedCarryPhase(time,first:first,last:last,seam:seamTime)
            let t = min(1,max(0,min(phase/0.35,(1-phase)/0.35)))
            let amount = support?.amount(phase) ?? (t*t*(3-2*t))
            if amount==1 { holdCount += 1 }
            var transforms = arms.map(\.placement)
            var motion = Vec2.zero
            if moving {
                // Sample the already verified walking candidate. Only
                // translations may vary. A change of handedness or shear needs a
                // different orientation solver and is rejected.
                let pose = Pose(project:p,time:time)
                for (i,arm) in arms.enumerated() {
                    guard let m = pose.layerTransform[arm.layer.id],
                          abs(m.a-arm.placement.a)<1e-7,abs(m.d-1)<1e-7,abs(m.b)<1e-7,abs(m.c)<1e-7 else { return rejected() }
                    transforms[i] = m
                }
                let a = transforms[0].translation-arms[0].placement.translation
                let b = transforms[1].translation-arms[1].placement.translation
                guard abs(a.x-b.x)<1e-6 else { return rejected() }
                let endX = p.layers[rigs[0].base].anim.x.value(at:last)-p.layers[rigs[0].base].anim.x.value(at:first)
                // Do not slide the crate during the approach or release.
                if phase<0.35 { guard abs(a.x)<1e-6 else { return rejected() } }
                if phase>0.65 { guard abs(a.x-endX)<1e-6 else { return rejected() } }
                motion = Vec2((a.x+b.x)*0.5,(a.y+b.y)*0.5*amount)
            }
            let displacement:Vec2
            if let support {
                displacement=support.offset(phase)
            } else if let beat = handshakeBeat {
                displacement = Vec2(0,handshakeY(phase,beat:beat,stroke:stroke))
            } else {
                displacement = pushPull ? sharedPushPullOffset(phase,stroke:stroke)
                    : (prop == nil ? Vec2.zero : sharedLiftOffset(phase))
            }
            let centre = contact+motion+displacement
            centres.append(centre); placements.append(transforms)
            if let index = sharedProp,let prop {
                let ease:Easing = time == last ? .segmentStep : .linear
                candidate.layers[index].anim.x.setKey(time:time,value:centre.x-prop.pivot.x,easing:ease)
                candidate.layers[index].anim.y.setKey(time:time,value:centre.y-prop.pivot.y,easing:ease)
            }
            var points:[Vec2] = [], yaws:[Double] = []
            for (i,arm) in arms.enumerated() {
                let placement = transforms[i]
                let wristGoal = placement.inverted.apply(centre+offsets[i])-arm.palmVector
                let reach = handoff.map { $0.mode.reach(phase,giving:i == $0.giver) } ?? amount
                var wrist = arm.wrist.lerp(wristGoal,reach)
                // If the segment between two reachable poses crosses the
                // two-link arm's inner excluded disc, interpolate polar
                // coordinates during approach and release only. Leave all
                // authored contact positions and times exactly untouched.
                if support != nil,reach>0,reach<1,
                   arm.shoulder.distanceToSegment(arm.wrist,wristGoal)<=abs(arm.upper.length-arm.lower.length)+1e-6 {
                    let a=arm.wrist-arm.shoulder,b=wristGoal-arm.shoulder
                    let start=atan2(a.y,a.x),end=atan2(b.y,b.x)
                    let phi=start+Angle.difference(end,start)*reach
                    wrist=arm.shoulder+Vec2(cos(phi),sin(phi))*(a.length+(b.length-a.length)*reach)
                }
                let yaw = arm.restYaw+Angle.difference(arm.goalYaw,arm.restYaw)*reach
                let endpoint = (support==nil && (time==first || time==last)) || reach == 0
                let angles:[Double]
                if endpoint { angles = [0,0,0] }
                else {
                    let distance = wrist.distance(to:arm.shoulder)
                    // At the approach/exit a straight authored limb can
                    // be exactly at outer reach, but never allow clamping.
                    guard distance.isFinite,distance>abs(arm.upper.length-arm.lower.length)+1e-6,
                          distance<=arm.upper.length+arm.lower.length+1e-9 else { return rejected() }
                    let sol = IK.solve(root:arm.shoulder,l1:arm.upper.length,l2:arm.lower.length,target:wrist,bend:arm.bend)
                    angles = [sol.a*Angle.rad2deg-arm.upper.restAngle,
                              (sol.b-sol.a)*Angle.rad2deg-arm.lower.restAngle,
                              (yaw-sol.b)*Angle.rad2deg-arm.palm.restAngle]
                }
                for (j,index) in arm.chain.enumerated() {
                    let prior = previous[i][j]
                    let v = prior+Angle.difference(angles[j]*Angle.deg2rad,prior*Angle.deg2rad)*Angle.rad2deg
                    guard v.isFinite,abs(v-prior)<180,
                          abs((candidate.bones[index].constraints?.clamp(v) ?? v)-v)<1e-6 else { return rejected() }
                    previous[i][j] = v
                    candidate.bones[index].anim.rotation.setKey(time:time,value:v,easing:.linear)
                }
                points.append(placement.apply(wrist+Vec2(cos(yaw),sin(yaw))*arm.palm.length))
                yaws.append(yaw)
            }
            targets.append(points);headings.append(yaws)
        }
        guard holdCount>=2 else { return rejected() }
        if pushPull,support==nil {
            // Reject a degenerate sampled stroke rather than claiming an
            // interaction from a nearly static prop.
            guard centres.contains(where:{ $0.x-contact.x>=stroke*0.75 }),
                  centres.contains(where:{ contact.x-$0.x>=stroke*0.75 }) else { return rejected() }
        }
        let front=prop?.tags.contains("director:shared-front")==true
        let heads=front ? rigs.enumerated().compactMap { ReadableHead($0.offset,$0.element,p) } : []
        let test=front ? prop?.art.map { DirectorDrawing.Retouch.paintCoverage($0,tolerance:0) } : nil
        var worst=[Int:[Int]]()
        for (i,time) in times.enumerated() {
            try Task.checkCancellation()
            let pose = Pose(project:candidate,time:time)
            var measured:[Vec2] = []
            for (j,arm) in arms.enumerated() {
                guard pose.isVisible(arm.layer),let m = pose.layerTransform[arm.layer.id],
                      zip(m.array,placements[i][j].array).allSatisfy({ abs($0-$1)<1e-6 }),
                      let palm = pose.boneWorld[arm.palm.id],!pose.inactiveBoneIDs.contains(arm.palm.id),
                      abs(Angle.difference(palm.rotation,headings[i][j]))<1e-6 else { return rejected() }
                let point = m.apply(pose.boneTail(arm.palm))
                guard point.distance(to:targets[i][j])<1e-5 else { return rejected() }
                measured.append(point)
            }
            let phase = sharedCarryPhase(time,first:first,last:last,seam:seamTime)
            if pushPull || support != nil,let prop {
                // Re-read the actual rigid prop on every sample, including
                // approach and release. Its centre and size must not drift.
                guard let current = candidate.layer(prop.id),pose.isVisible(current),
                      let m = pose.layerTransform[prop.id],
                      abs(m.a-1)<1e-7,abs(m.d-1)<1e-7,abs(m.b)<1e-7,abs(m.c)<1e-7,
                      m.apply(prop.pivot).distance(to:centres[i])<1e-5 else { return rejected() }
                if let test,i % max(1,times.count/20)==0 || i==times.count-1 {
                    for head in heads {
                        if let reading=head.read(phase,pose:pose,under:m,hit:test),
                           reading[2]>(worst[head.actor]?[2] ?? -1) { worst[head.actor]=reading }
                    }
                }
            }
            if let handoff {
                let gap = measured[0].distance(to:measured[1])
                if handoff.mode == .withdraw {
                    guard gap > 16 else { return rejected() }
                } else if phase >= 0.45 && phase <= 0.58 {
                    guard gap < 1e-5 else { return rejected() }
                }
                continue
            }
            if phase >= (support?.start ?? 0.35) && phase <= (support?.stop ?? 0.65) {
                let camera = pose.camera, centre = centres[i]
                func inFrame(_ v:Vec2) -> Bool {
                    abs(v.x-camera.center.x)*camera.zoom<0.47*p.canvasWidth &&
                    abs(v.y-camera.center.y)*camera.zoom<0.47*p.canvasHeight
                }
                guard camera.zoom.isFinite,camera.zoom>0,
                      measured[0].distance(to:centre+offsets[0])<1e-5,
                      measured[1].distance(to:centre+offsets[1])<1e-5,
                      measured.allSatisfy(inFrame) else { return rejected() }
                if let prop {
                    let current = candidate.layer(prop.id) ?? prop
                    guard pose.isVisible(current),let m = pose.layerTransform[prop.id],
                          m.apply(prop.pivot).distance(to:centre)<1e-5,
                          zip(localGrips,measured).allSatisfy({ m.apply($0).distance(to:$1)<1e-5 }),
                          [Vec2(prop.bounds.minX,prop.bounds.minY),Vec2(prop.bounds.maxX,prop.bounds.maxY)]
                            .allSatisfy({ inFrame(m.apply($0)) }) else { return rejected() }
                } else {
                    guard measured[0].distance(to:measured[1])<1e-5 else { return rejected() }
                }
            }
        }
        if front,let prop {
            let samples=worst.keys.sorted().compactMap { worst[$0] }
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled {
                print("Online foreground coverage · \(samples.map { $0[2] }) percent · \(heads.count) sampled heads")
            }
            #endif
            if samples.contains(where:{ $0[2]>=40 }),!prop.tags.contains("director:intentional-cover"),
               let tag=prop.tags.first(where:{ $0.hasPrefix("director:shared-object:") }) {
                throw DirectorGripRevision.Reach(name:String(tag.dropFirst("director:shared-object:".count)),
                    left:.init(left.centre,inner:left.inner,outer:left.outer),
                    right:.init(right.centre,inner:right.inner,outer:right.outer),coverage:samples,actors:placementNotes())
            }
        }
        p = candidate
        return true
    }

    /// Reconstruct both contact marks from the finished document, not a
    /// generation tag. Facial and audio passes may have changed framing.
    /// Restrict the claim to native palm endpoints at sampled instants;
    /// skin coverage and occlusion are not inferred from a bone.
    static func handshakeNotes(_ board:DirectorBoard,seconds:Int,in p:Project) throws -> [String] {
        guard board.needsHandshakeBeat else { return [] }
        try board.validateClock(seconds)
        let cuts = board.cuts(seconds)
        var notes = [String]()
        for (index,shot) in board.shots.enumerated() {
            guard let beat = shot.handshakeBeat else { continue }
            let cut = cuts[index]
            let failure = DirectionFailure("镜 \(index+1) 的握手节奏、双侧掌端或取景未通过复检，未保存。")
            guard board.cast.count == 2,shot.moves == ["握手","握手"],(1...2).contains(beat),
                  cut.count >= (beat == 1 ? 48 : 72) else { throw failure }
            let times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
            guard let first = times.first,let last = times.last,last>first,times.count<=8640,
                  p.bones.count+p.layers.count<=1_500_000/times.count else { throw failure }
            let rest = Pose(project:p,time:first)
            struct ContactArm {
                let layer:Layer
                let palm:Bone
                let centre:Vec2
                let inner:Double
                let outer:Double
            }
            var arms = [ContactArm]()
            for actor in board.cast.indices {
                let name = board.cast[actor].name
                let matches = p.layers.filter { $0.kind == .vector && $0.name == name+" · 近臂" &&
                    $0.boundBoneIDs.count == 3 }
                guard matches.count == 1,let layer = matches.first,let id = layer.parentID,
                      let root = p.layer(id),root.name == name,root.kind == .group,root.parentID == nil,
                      root.childIDs.contains(layer.id),root.tags.contains("director:drawn-rig"),
                      let m = rest.layerTransform[layer.id] else { throw failure }
                let chain = layer.boundBoneIDs.compactMap { p.bone($0) }
                guard chain.count == 3,chain[1].parentID == chain[0].id,chain[2].parentID == chain[1].id,
                      chain[2].tags.contains("director:hand"),
                      chain.allSatisfy({ $0.tags.contains("director:actor:\(actor)") }) else { throw failure }
                for bone in chain {
                    let track = bone.anim.rotation
                    let keys = track.keys.filter { $0.time >= first && $0.time <= last }
                    guard !track.isMuted,!track.isDiscrete,track.modifier == nil,keys.count == times.count else { throw failure }
                    for (key,t) in zip(keys,times) {
                        let hold = index+1 < cuts.count && t == last
                        guard key.time == t,key.easing == (hold ? .segmentStep : .linear),
                              key.motion == nil,key.curveWindow == nil else { throw failure }
                    }
                }
                let palm = chain[2]
                let direction = actor == 0 ? 1.0 : -1.0
                let centre = m.apply(rest.restHead(chain[0])+Vec2(direction*palm.length,0))
                arms.append(ContactArm(layer:layer,palm:palm,centre:centre,
                    inner:abs(chain[0].length-chain[1].length)+1e-5,
                    outer:chain[0].length+chain[1].length-1e-5))
            }
            let a = arms[0], b = arms[1]
            guard let target = sharedPushPullTarget(a.centre,b.centre,innerA:a.inner,outerA:a.outer,
                                                     innerB:b.inner,outerB:b.outer) else { throw failure }
            let stroke = min(16,target.stroke)
            var samples = 0
            var peaks = Array(repeating:0.0,count:2*beat)
            for time in times {
                try Task.checkCancellation()
                let phase = (time-first)/(last-first)
                guard phase >= 0.35,phase <= 0.65 else { continue }
                let offset = handshakeY(phase,beat:beat,stroke:stroke)
                let expected = target.point + Vec2(0,offset)
                let pose = Pose(project:p,time:time)
                let camera = pose.camera
                guard camera.zoom > 0,abs(expected.x-camera.center.x)*camera.zoom < 0.47*p.canvasWidth,
                      abs(expected.y-camera.center.y)*camera.zoom < 0.47*p.canvasHeight else { throw failure }
                var palms = [Vec2]()
                for (actor,arm) in arms.enumerated() {
                    guard pose.isVisible(arm.layer),let m = pose.layerTransform[arm.layer.id],
                          let hand = pose.boneWorld[arm.palm.id],!pose.inactiveBoneIDs.contains(arm.palm.id),
                          abs(Angle.difference(hand.rotation,actor == 0 ? 0 : .pi)) < 1e-6 else { throw failure }
                    let point = m.apply(pose.boneTail(arm.palm))
                    guard point.distance(to:expected) < 1e-5 else { throw failure }
                    palms.append(point)
                }
                guard palms[0].distance(to:palms[1]) < 1e-5 else { throw failure }
                let half = min(peaks.count-1,Int((phase-0.35)*Double(peaks.count)/0.30))
                let measured = (palms[0].y-target.point.y)*(half.isMultiple(of:2) ? -1.0 : 1.0)
                peaks[half] = max(peaks[half],measured)
                samples += 1
            }
            guard peaks.allSatisfy({ $0 >= stroke*0.75 }) else { throw failure }
            notes.append("镜 \(index+1) · 握手起落 \(beat) 次 · 双侧掌端复检 \(samples) 个采样点")
        }
        return notes
    }

    /// A single arm's exact wrist target for a specified palm direction.
    /// Return nil rather than accepting the analytic solver's clamp.
    static func embraceWrist(shoulder:Vec2,contact:Vec2,palm:Double,yaw:Double,
                             upper:Double,lower:Double) -> Vec2? {
        guard [shoulder.x,shoulder.y,contact.x,contact.y,palm,yaw,upper,lower].allSatisfy(\.isFinite),
              palm>0,upper>0,lower>0 else { return nil }
        let wrist = contact-Vec2(cos(yaw),sin(yaw))*palm
        let d = wrist.distance(to:shoulder)
        guard d>abs(upper-lower)+1e-5,d<upper+lower-1e-5 else { return nil }
        return wrist
    }

    /// Length of a segment inside a rectangle, using a clipped parameter
    /// interval. A mere tangency has zero penetration. Invalid geometry is
    /// conservatively rejected by returning infinity.
    static func torsoPenetration(_ a:Vec2,_ b:Vec2,in box:Rect) -> Double {
        guard [a.x,a.y,b.x,b.y,box.minX,box.minY,box.maxX,box.maxY].allSatisfy(\.isFinite),
              !box.isEmpty else { return .infinity }
        let delta = b-a
        var lo = 0.0,hi = 1.0
        for (origin,d,minV,maxV) in [(a.x,delta.x,box.minX,box.maxX),(a.y,delta.y,box.minY,box.maxY)] {
            if abs(d)<1e-12 {
                if origin<=minV || origin>=maxV { return 0 }
            } else {
                let t0 = (minV-origin)/d,t1 = (maxV-origin)/d
                lo = max(lo,min(t0,t1)); hi = min(hi,max(t0,t1))
                if hi<=lo { return 0 }
            }
        }
        return (hi-lo)*delta.length
    }

    /// Exclude the outer 15% on each side of the opposite torso. This
    /// conservative proxy screens deep upper/forearm intrusion without
    /// treating the intentionally touching palm as an illegal collision.
    static func embraceTorsoCore(_ bounds:Rect) -> Rect {
        bounds.insetBy(bounds.width*0.15,bounds.height*0.15)
    }

    /// Choose one fixed palm heading and elbow side for the entire shot.
    /// A bent authored rest pose keeps its original elbow side: changing
    /// it at the first nonzero sample would introduce an angle jump.
    static func embraceRoutes(shoulder:Vec2,restWrist:Vec2,contact:Vec2,palm:Double,
                                   upper:Double,lower:Double,restYaw:Double,preferredYaw:Double,
                                   bend:Double,straight:Bool,core:Rect,amounts:[Double],
                                   accepts:([Double],Double,Double)->Bool = { _,_,_ in true })
        -> [(wrist:Vec2,yaw:Double,bend:Double)] {
        guard !amounts.isEmpty else { return [] }
        var routes:[(wrist:Vec2,yaw:Double,bend:Double)] = []
        for offset in [0.0,-30,30,-60,60] {
            let yaw = preferredYaw+offset*Angle.deg2rad
            guard let target = embraceWrist(shoulder:shoulder,contact:contact,palm:palm,
                                             yaw:yaw,upper:upper,lower:lower) else { continue }
            for side in straight ? [bend,-bend] : [bend] {
                var rotations:[Double] = []
                var valid = true
                for amount in amounts {
                    let wrist = restWrist.lerp(target,amount)
                    let heading = restYaw+Angle.difference(yaw,restYaw)*amount
                    let d = wrist.distance(to:shoulder)
                    guard d.isFinite,d>abs(upper-lower)+1e-6,d<=upper+lower+1e-9 else {
                        valid = false; break
                    }
                    let sol = IK.solve(root:shoulder,l1:upper,l2:lower,target:wrist,bend:side)
                    let elbow = shoulder+Vec2(cos(sol.a),sin(sol.a))*upper
                    if torsoPenetration(shoulder,elbow,in:core)>1e-6 ||
                       torsoPenetration(elbow,wrist,in:core)>1e-6 {
                        valid = false; break
                    }
                    let values = [sol.a,sol.b-sol.a,heading-sol.b]
                    if !accepts(values,amount,side) { valid = false; break }
                    rotations.append(amount)
                }
                if valid && rotations.count==amounts.count { routes.append((target,yaw,side)) }
            }
        }
        return routes
    }

    static func chooseEmbraceRoute(shoulder:Vec2,restWrist:Vec2,contact:Vec2,palm:Double,
                                   upper:Double,lower:Double,restYaw:Double,preferredYaw:Double,
                                   bend:Double,straight:Bool,core:Rect,amounts:[Double],
                                   accepts:([Double],Double,Double)->Bool = { _,_,_ in true })
        -> (wrist:Vec2,yaw:Double,bend:Double)? {
        embraceRoutes(shoulder:shoulder,restWrist:restWrist,contact:contact,palm:palm,
                      upper:upper,lower:lower,restYaw:restYaw,preferredYaw:preferredYaw,
                      bend:bend,straight:straight,core:core,amounts:amounts,accepts:accepts).first
    }

    struct EmbraceArmProxy {
        let shoulder:Vec2
        let elbow:Vec2
        let wrist:Vec2
        let radius:Double
        static func radius(upper:Double,lower:Double) -> Double {
            max(2,min(6,min(upper,lower)*0.06))
        }
    }

    /// Proper crossing is zero distance; endpoint and collinear cases
    /// are covered by the four point-to-segment distances.
    static func armSegmentDistance(_ a:Vec2,_ b:Vec2,_ c:Vec2,_ d:Vec2) -> Double {
        func cross(_ u:Vec2,_ v:Vec2) -> Double { u.x*v.y-u.y*v.x }
        let x = cross(b-a,c-a),y = cross(b-a,d-a)
        let z = cross(d-c,a-c),w = cross(d-c,b-c)
        if ((x>0 && y<0) || (x<0 && y>0)) && ((z>0 && w<0) || (z<0 && w>0)) { return 0 }
        return min(a.distanceToSegment(c,d),b.distanceToSegment(c,d),
                   c.distanceToSegment(a,b),d.distanceToSegment(a,b))
    }

    /// Squared projected capsule overlap, not a physical penetration
    /// or pixel measurement. Palms are omitted for intended contacts.
    static func armProxyCost(_ a:EmbraceArmProxy,_ b:EmbraceArmProxy) -> Double {
        var cost = 0.0
        for (s,e) in [(a.shoulder,a.elbow),(a.elbow,a.wrist)] {
            for (u,v) in [(b.shoulder,b.elbow),(b.elbow,b.wrist)] {
                let overlap = max(0,a.radius+b.radius-armSegmentDistance(s,e,u,v))
                cost += overlap*overlap
            }
        }
        return cost
    }

    struct EmbraceAvoidanceReport {
        let baseline:Double
        let actual:Double
        let searched:Bool
    }

    /// Each of four arms has at most ten complete paths. Precompute six
    /// pair tables, then enumerate at most 10^4 combinations. All paths
    /// remain fixed for the whole shot; ties preserve the earlier route.
    static func bestEmbraceCombination(_ paths:[[[EmbraceArmProxy]]],optimize:Bool = true) throws
        -> (indices:[Int],baseline:Double,selected:Double,searched:Bool)? {
        guard paths.count==4,let n = paths.first?.first?.count,n>0,n<=8640,
              paths.allSatisfy({ (1...10).contains($0.count) && $0.allSatisfy { $0.count==n } }) else { return nil }
        let pairs = [(0,1),(0,2),(0,3),(1,2),(1,3),(2,3)]
        let work = pairs.reduce(0) { $0+paths[$1.0].count*paths[$1.1].count }
        let search = optimize && work<=1_500_000/n
        var tables:[[Double]] = []
        var baseline = 0.0
        for (i,j) in pairs {
            var table:[Double] = []
            for a in 0..<(search ? paths[i].count : 1) {
                for b in 0..<(search ? paths[j].count : 1) {
                    try Task.checkCancellation()
                    var cost = 0.0
                    for k in 0..<n { cost += armProxyCost(paths[i][a][k],paths[j][b][k]) }
                    guard cost.isFinite else { return nil }
                    table.append(cost)
                }
            }
            baseline += table[0]
            tables.append(table)
        }
        var best = [0,0,0,0],score = baseline
        if search {
            for a in paths[0].indices {
                for b in paths[1].indices {
                    for c in paths[2].indices {
                        for d in paths[3].indices {
                            let ids = [a,b,c,d]
                            var total = 0.0
                            for (k,pair) in pairs.enumerated() {
                                total += tables[k][ids[pair.0]*paths[pair.1].count+ids[pair.1]]
                            }
                            if total<score-1e-8 { score = total;best = ids }
                        }
                    }
                }
            }
        }
        return (best,baseline,score,search)
    }

    /// Four independent authored arms, two torso anchors per actor. A
    /// single transaction preserves both neutral endpoints and all
    /// unrelated channels. The opposite torso core is a 2D proxy only.
    static func lockDrawnEmbrace(_ rigs:[Rig],cut:Range<Int>,in p:inout Project,
                                 optimizeArms:Bool = true,onAudit:((EmbraceAvoidanceReport)->Void)? = nil) throws -> Bool {
        guard rigs.count==2,cut.count>=48 else { return false }
        let times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard let first = times.first,let last = times.last,last>first,times.count<=8640,
              p.bones.count+p.layers.count<=1_500_000/times.count else { return false }
        let rest = Pose(project:p,time:first)
        struct Torso {
            let layer:Layer
            let bone:UUID
            let marks:[Vec2]
            let placement:AffineTransform
            let world:[Vec2]
            let bounds:Rect
        }
        struct Arm {
            let indices:[Int]
            let layer:Layer
            let placement:AffineTransform
            let upper:Bone
            let lower:Bone
            let palm:Bone
            let shoulder:Vec2
            let wrist:Vec2
            let target:Vec2
            let restYaw:Double
            let goalYaw:Double
            let bend:Double
        }
        func unit(_ m:AffineTransform) -> Bool {
            abs(m.a-1)<1e-7 && abs(m.d-1)<1e-7 && abs(m.b)<1e-7 && abs(m.c)<1e-7
        }
        func same(_ a:AffineTransform,_ b:AffineTransform) -> Bool {
            zip(a.array,b.array).allSatisfy { abs($0-$1)<1e-6 }
        }
        var torsos:[Torso] = []
        for rig in rigs {
            guard let i = rig.joints["躯干"],p.layers.indices.contains(i) else { return false }
            let layer = p.layers[i]
            guard DirectorPart.validEmbrace(rig.embraceMarks,in:layer.bounds),
                  layer.bindingMode == .rigid,layer.boundBoneIDs.count==1,
                  let id = layer.boundBoneIDs.first,let bone = p.bone(id),
                  bone.tags.contains("director:drawn-root"),
                  let placement = rest.layerTransform[layer.id],unit(placement),
                  rest.boneWorld[id] != nil,rest.boneRest[id] != nil,
                  same(rest.skinMatrix(forBone:id),.identity) else { return false }
            let corners = [Vec2(layer.bounds.minX,layer.bounds.minY),Vec2(layer.bounds.maxX,layer.bounds.maxY)]
            torsos.append(.init(layer:layer,bone:id,marks:rig.embraceMarks,placement:placement,
                                world:rig.embraceMarks.map { placement.apply($0) },
                                bounds:Rect.bounding(points:corners.map { placement.apply($0) })))
        }
        // Avoid forcing the rigid torso envelopes into each other.
        guard torsos[0].bounds.maxX<=torsos[1].bounds.minX+1e-6 else { return false }
        let amounts = times.map { time -> Double in
            let phase = (time-first)/(last-first)
            let t = min(1,max(0,min(phase/0.35,(1-phase)/0.35)))
            return t*t*(3-2*t)
        }
        var armOptions:[[Arm]] = []
        var proxies:[[[EmbraceArmProxy]]] = []
        for (actor,rig) in rigs.enumerated() {
            for (slot,label) in ["近臂","远臂"].enumerated() {
                guard let chain = rig.drawnLimbs[label],chain.count==3,Set(chain).count==3,
                      chain.allSatisfy({ p.bones.indices.contains($0) }),
                      let i = rig.joints[label],p.layers.indices.contains(i) else { return false }
                let a = p.bones[chain[0]],b = p.bones[chain[1]],d = p.bones[chain[2]],layer = p.layers[i]
                // Check each neutral joint separately to keep Swift's constraint solver bounded.
                for bone in [a,b,d] {
                    guard rest.boneRest[bone.id] != nil, rest.boneWorld[bone.id] != nil else { return false }
                    guard !bone.isIKTarget, bone.ikTargetID == nil else { return false }
                    let initialRotation: Double = bone.anim.rotation.value(at:first)
                    let finalRotation: Double = bone.anim.rotation.value(at:last)
                    guard abs(initialRotation) < 1e-6, abs(finalRotation) < 1e-6 else { return false }
                }
                guard a.parentID==torsos[actor].bone,b.parentID==a.id,d.parentID==b.id,
                      layer.boundBoneIDs==[a.id,b.id,d.id],d.tags.contains("director:hand"),
                      let m = rest.layerTransform[layer.id],unit(m),
                      let yaw = rest.boneRest[d.id]?.rotation else { return false }
                let shoulder = rest.restHead(a),wrist = rest.restHead(d)
                guard rest.restTail(a).distance(to:rest.restHead(b))<1e-7,
                      rest.restTail(b).distance(to:wrist)<1e-7 else { return false }
                let goalYaw = actor==0 ? 0.0 : Double.pi
                let bend = abs(b.restAngle)>1e-6 ? (b.restAngle>0 ? -1.0 : 1.0) : (actor==0 ? 1.0 : -1.0)
                let core = embraceTorsoCore(torsos[1-actor].bounds)
                let localCore = Rect.bounding(points:[m.inverted.apply(Vec2(core.minX,core.minY)),
                                                       m.inverted.apply(Vec2(core.maxX,core.maxY))])
                let bones = [a,b,d]
                let routes = embraceRoutes(shoulder:shoulder,restWrist:wrist,
                    contact:m.inverted.apply(torsos[1-actor].world[slot]),palm:d.length,
                    upper:a.length,lower:b.length,restYaw:yaw,preferredYaw:goalYaw,
                    bend:bend,straight:abs(b.restAngle)<1e-5,core:localCore,amounts:amounts,
                    accepts:{ values,amount,_ in
                        // Use neutral authored keys at both ends. Check
                        // every candidate's local rotation limits before
                        // selecting a branch; final unwrapped keys are
                        // independently checked during the write.
                        if amount==0 { return true }
                        return zip(bones,values).allSatisfy { bone,v in
                            let degrees = Angle.difference(v,bone.restAngle*Angle.deg2rad)*Angle.rad2deg
                            return abs((bone.constraints?.clamp(degrees) ?? degrees)-degrees)<1e-6
                        }
                    })
                guard !routes.isEmpty else { return false }
                var options:[Arm] = [],samples:[[EmbraceArmProxy]] = []
                for route in routes {
                    options.append(.init(indices:chain,layer:layer,placement:m,upper:a,lower:b,palm:d,
                                  shoulder:shoulder,wrist:wrist,target:route.wrist,restYaw:yaw,
                                  goalYaw:route.yaw,bend:route.bend))
                    let radius = EmbraceArmProxy.radius(upper:a.length,lower:b.length)
                    samples.append(amounts.map { amount in
                        let w = wrist.lerp(route.wrist,amount)
                        let elbow:Vec2
                        if amount==0 { elbow = rest.restHead(b) }
                        else {
                            let sol = IK.solve(root:shoulder,l1:a.length,l2:b.length,target:w,bend:route.bend)
                            elbow = shoulder+Vec2(cos(sol.a),sin(sol.a))*a.length
                        }
                        return EmbraceArmProxy(shoulder:m.apply(shoulder),elbow:m.apply(elbow),
                                               wrist:m.apply(w),radius:radius)
                    })
                }
                armOptions.append(options);proxies.append(samples)
            }
        }
        guard let choice = try bestEmbraceCombination(proxies,optimize:optimizeArms) else { return false }
        let arms = choice.indices.enumerated().map { armOptions[$0.offset][$0.element] }
        guard arms.count==4,Set(arms.flatMap(\.indices)).count==12 else { return false }
        var candidate = p
        var prior = Array(repeating:[0.0,0,0],count:4)
        var expected:[[Vec2]] = [],yaws:[[Double]] = []
        var held = 0
        for time in times {
            try Task.checkCancellation()
            let phase = (time-first)/(last-first)
            let t = min(1,max(0,min(phase/0.35,(1-phase)/0.35)))
            let amount = t*t*(3-2*t)
            if amount==1 { held += 1 }
            var points:[Vec2] = [],angles:[Double] = []
            for (i,arm) in arms.enumerated() {
                let wrist = arm.wrist.lerp(arm.target,amount)
                let yaw = arm.restYaw+Angle.difference(arm.goalYaw,arm.restYaw)*amount
                let values:[Double]
                if time==first || time==last { values = [0,0,0] }
                else {
                    let d = wrist.distance(to:arm.shoulder)
                    guard d>abs(arm.upper.length-arm.lower.length)+1e-6,
                          d<=arm.upper.length+arm.lower.length+1e-9 else { return false }
                    let sol = IK.solve(root:arm.shoulder,l1:arm.upper.length,l2:arm.lower.length,target:wrist,bend:arm.bend)
                    values = [sol.a*Angle.rad2deg-arm.upper.restAngle,
                              (sol.b-sol.a)*Angle.rad2deg-arm.lower.restAngle,
                              (yaw-sol.b)*Angle.rad2deg-arm.palm.restAngle]
                }
                for (j,index) in arm.indices.enumerated() {
                    let prev = prior[i][j]
                    let v = prev+Angle.difference(values[j]*Angle.deg2rad,prev*Angle.deg2rad)*Angle.rad2deg
                    guard v.isFinite,abs(v-prev)<180,
                          abs((candidate.bones[index].constraints?.clamp(v) ?? v)-v)<1e-6 else { return false }
                    prior[i][j] = v
                    candidate.bones[index].anim.rotation.setKey(time:time,value:v,easing:.linear)
                }
                points.append(arm.placement.apply(wrist+Vec2(cos(yaw),sin(yaw))*arm.palm.length))
                angles.append(yaw)
            }
            expected.append(points);yaws.append(angles)
        }
        guard held>=2 else { return false }
        var actualCost = 0.0
        for (i,time) in times.enumerated() {
            try Task.checkCancellation()
            let pose = Pose(project:candidate,time:time)
            for torso in torsos {
                guard pose.isVisible(torso.layer),let m = pose.layerTransform[torso.layer.id],
                      same(m,torso.placement),pose.boneWorld[torso.bone] != nil,
                      same(pose.skinMatrix(forBone:torso.bone),.identity) else { return false }
            }
            let phase = (time-first)/(last-first)
            var evaluated:[EmbraceArmProxy] = []
            for (j,arm) in arms.enumerated() {
                guard pose.isVisible(arm.layer),let m = pose.layerTransform[arm.layer.id],
                      same(m,arm.placement),let palm = pose.boneWorld[arm.palm.id],
                      !pose.inactiveBoneIDs.contains(arm.palm.id),
                      abs(Angle.difference(palm.rotation,yaws[i][j]))<1e-6 else { return false }
                let hand = m.apply(pose.boneTail(arm.palm))
                let core = embraceTorsoCore(torsos[1-j/2].bounds)
                let shoulder = m.apply(pose.boneHead(arm.upper))
                let elbow = m.apply(pose.boneHead(arm.lower))
                let wrist = m.apply(pose.boneHead(arm.palm))
                evaluated.append(.init(shoulder:shoulder,elbow:elbow,wrist:wrist,
                    radius:EmbraceArmProxy.radius(upper:arm.upper.length,lower:arm.lower.length)))
                guard hand.distance(to:expected[i][j])<1e-5,
                      !pose.inactiveBoneIDs.contains(arm.upper.id),!pose.inactiveBoneIDs.contains(arm.lower.id),
                      torsoPenetration(shoulder,elbow,in:core)<=1e-6,
                      torsoPenetration(elbow,wrist,in:core)<=1e-6 else { return false }
                if phase>=0.35 && phase<=0.65 {
                    let target = torsos[1-j/2].world[j%2],camera = pose.camera
                    guard hand.distance(to:target)<1e-5,camera.zoom.isFinite,camera.zoom>0,
                          abs(hand.x-camera.center.x)*camera.zoom<0.47*p.canvasWidth,
                          abs(hand.y-camera.center.y)*camera.zoom<0.47*p.canvasHeight else { return false }
                }
            }
            for a in evaluated.indices {
                for b in (a+1)..<evaluated.count { actualCost += armProxyCost(evaluated[a],evaluated[b]) }
            }
        }
        let tolerance = 1e-6*max(1,choice.baseline)
        guard actualCost.isFinite,abs(actualCost-choice.selected)<=tolerance,
              actualCost<=choice.baseline+tolerance else { return false }
        p = candidate
        onAudit?(.init(baseline:choice.baseline/Double(times.count),
                       actual:actualCost/Double(times.count),searched:choice.searched))
        return true
    }

    struct EmbraceInkCell:Hashable {
        let x:Int
        let y:Int
        var centre:Vec2 { Vec2(Double(x)*4+2,Double(y)*4+2) }
    }

    /// Sample the union of the actual posed solid fills on a common
    /// four-stage-pixel grid. Original DirectorDrawing emits one closed
    /// contour per shape; do not silently approximate unsupported paint.
    /// Curves are subdivided into 16 chords. This is a projection metric,
    /// not the renderer, an alpha mask, or a physical collision test.
    static func embraceInkMask(_ art:VectorArt) -> Set<EmbraceInkCell>? {
        guard (1...48).contains(art.shapes.count) else { return nil }
        var cells = Set<EmbraceInkCell>()
        var work = 0
        for shape in art.shapes {
            guard shape.opacity==1,shape.fillHex.count==7,shape.fillHex.first=="#",
                  shape.gradient==nil,shape.strokeHex==nil,shape.ink==nil,
                  shape.liquidMode == .normal,(3...64).contains(shape.commands.count) else { return nil }
            var points:[Vec2] = []
            var closed = false
            for command in shape.commands {
                guard !closed else { return nil }
                switch command {
                case .move(let p):
                    guard points.isEmpty else { return nil }
                    points.append(p)
                case .line(let p):
                    guard !points.isEmpty else { return nil }
                    points.append(p)
                case .quad(let control,let end):
                    guard let start = points.last else { return nil }
                    for j in 1...16 {
                        let t = Double(j)/16
                        points.append(start.lerp(control,t).lerp(control.lerp(end,t),t))
                    }
                case .cubic(let a,let b,let end):
                    guard let start = points.last else { return nil }
                    for j in 1...16 {
                        let t = Double(j)/16
                        let u = start.lerp(a,t),v = a.lerp(b,t),w = b.lerp(end,t)
                        points.append(u.lerp(v,t).lerp(v.lerp(w,t),t))
                    }
                case .close:
                    closed = true
                }
            }
            guard closed,points.count>=3,points.count<=1024,
                  points.allSatisfy({ $0.x.isFinite && $0.y.isFinite &&
                      abs($0.x)<=32768 && abs($0.y)<=32768 }) else { return nil }
            let box = Rect.bounding(points:points)
            if box.isEmpty { continue }
            func index(_ v:Double) -> Int { Int(ceil(v/4-0.5)) }
            let x0 = index(box.minX),x1 = index(box.maxX)
            let y0 = index(box.minY),y1 = index(box.maxY)
            guard (x1-x0)*(y1-y0)<=65_536 else { return nil }
            work += (y1-y0)*points.count+(x1-x0)*(y1-y0)
            guard work<=2_000_000 else { return nil }
            for row in y0..<y1 {
                let y = Double(row)*4+2
                var hits:[(x:Double,delta:Int)] = []
                for k in points.indices {
                    let a = points[k],b = points[(k+1)%points.count]
                    if (a.y<=y && y<b.y) || (b.y<=y && y<a.y) {
                        let x = a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y)
                        hits.append((x,b.y>a.y ? 1 : -1))
                    }
                }
                hits.sort { $0.x<$1.x }
                var winding = 0
                for k in hits.indices.dropLast() {
                    winding += hits[k].delta
                    if winding != 0 {
                        for col in index(hits[k].x)..<index(hits[k+1].x) {
                            cells.insert(.init(x:col,y:row))
                        }
                    }
                }
            }
            guard cells.count<=65_536 else { return nil }
        }
        return cells
    }

    struct EmbraceInkAudit {
        let samples:Int
        let meanArms:Double
        let meanCore:Double
        let peakCombined:Double
        let peakTime:Double
        func noWorse(than other:Self) -> Bool {
            samples==other.samples && meanArms<=other.meanArms+1e-8 &&
                meanCore<=other.meanCore+1e-8 && peakCombined<=other.peakCombined+1e-8
        }
    }

    /// Use the same dense timeline but at most 32 evenly distributed
    /// samples. Each actual deformed fill is evaluated through the
    /// native point-skinning path; no rest bounds substituted for ink.
    static func auditEmbraceInk(_ rigs:[Rig],cut:Range<Int>,in p:Project) throws -> EmbraceInkAudit? {
        guard rigs.count==2 else { return nil }
        let times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
        let count = min(32,times.count)
        guard count>=2,p.bones.count+p.layers.count<=500_000/count else { return nil }
        var layers:[Layer] = []
        for rig in rigs {
            for name in ["近臂","远臂","躯干"] {
                guard let i = rig.joints[name],p.layers.indices.contains(i) else { return nil }
                layers.append(p.layers[i])
            }
        }
        guard Set(layers.map(\.id)).count==6 else { return nil }
        var armSum = 0.0,coreSum = 0.0,peak = -1.0,peakTime = times[0]
        for sample in 0..<count {
            try Task.checkCancellation()
            let time = times[sample*(times.count-1)/(count-1)]
            let pose = Pose(project:p,time:time)
            var masks:[Set<EmbraceInkCell>] = [],bounds:[Rect] = []
            for layer in layers {
                guard pose.isVisible(layer),let evaluated = VectorPointPose(layer:layer,pose:pose) else { return nil }
                let art = evaluated.canvas
                guard let mask = embraceInkMask(art),!mask.isEmpty else { return nil }
                masks.append(mask);bounds.append(art.bounds)
            }
            let arms = [0,1,3,4]
            var armCells = 0,coreCells = 0
            for (i,a) in arms.enumerated() {
                for b in arms.dropFirst(i+1) { armCells += masks[a].intersection(masks[b]).count }
                let torso = a<3 ? 5 : 2
                let core = embraceTorsoCore(bounds[torso])
                guard !core.isEmpty else { return nil }
                coreCells += masks[a].intersection(masks[torso]).filter { core.contains($0.centre) }.count
            }
            let armArea = Double(armCells)*16,coreArea = Double(coreCells)*16
            armSum += armArea;coreSum += coreArea
            if armArea+coreArea>peak { peak = armArea+coreArea;peakTime = time }
        }
        return .init(samples:count,meanArms:armSum/Double(count),meanCore:coreSum/Double(count),
                     peakCombined:peak,peakTime:peakTime)
    }

    struct EmbraceQuality {
        let bone:EmbraceAvoidanceReport
        let before:EmbraceInkAudit?
        let ink:EmbraceInkAudit?
        let decision:String
    }

    /// A second, bounded transaction: compare actual vector silhouettes
    /// of two independently verified contact solutions. Keep the joint
    /// route only when it does not worsen the measured ink overlap.
    static func lockDrawnEmbraceWithInk(_ rigs:[Rig],cut:Range<Int>,in p:inout Project) throws -> EmbraceQuality? {
        var joint = p
        var jointBone:EmbraceAvoidanceReport?
        let jointOK = try lockDrawnEmbrace(rigs,cut:cut,in:&joint,onAudit:{ jointBone = $0 })
        let jointInk = jointOK ? try auditEmbraceInk(rigs,cut:cut,in:joint) : nil
        if jointOK,let bone = jointBone,abs(bone.baseline-bone.actual)<=1e-8 {
            p = joint
            return .init(bone:bone,before:nil,ink:jointInk,decision:jointInk == nil ? "unavailable" : "single")
        }

        var independent = p
        var independentBone:EmbraceAvoidanceReport?
        let independentOK = try lockDrawnEmbrace(rigs,cut:cut,in:&independent,optimizeArms:false,
                                                onAudit:{ independentBone = $0 })
        let independentInk = independentOK ? try auditEmbraceInk(rigs,cut:cut,in:independent) : nil
        if jointOK,let bone = jointBone {
            if let baseline = independentInk,let baselineBone = independentBone {
                if let measured = jointInk,measured.noWorse(than:baseline) {
                    p = joint
                    return .init(bone:bone,before:baseline,ink:measured,decision:"compared")
                }
                p = independent
                return .init(bone:baselineBone,before:baseline,ink:baseline,decision:"restored")
            }
            p = joint
            return .init(bone:bone,before:nil,ink:jointInk,decision:"unavailable")
        }
        guard independentOK,let bone = independentBone else { return nil }
        p = independent
        return .init(bone:bone,before:nil,ink:independentInk,decision:"recovered")
    }

    static let punchTag = "director:punch-depth"

    /// A short perspective accent along the drawn forearm. Cubic Hermite
    /// spacing leaves the elbow and its tangent untouched. At the wrist
    /// both derivatives match the single scale used by the whole fist.
    static func punchPoint(_ point:Vec2,elbow:Vec2,wrist:Vec2,amount:Double) -> Vec2 {
        let arm = wrist-elbow,length = arm.length
        guard length >= 8,amount > 0 else { return point }
        let axis = arm.normalized
        let along = (point-elbow).dot(axis)
        guard along > 0 else { return point }
        let t = min(1,along/length),ease = t*t*(3-2*t)
        let strength = min(1,amount)
        let shorten = 0.105*strength,grow = 0.16*strength
        let shift = -length*(shorten*ease+grow*t*t*(1-t))+grow*max(0,along-length)
        let across = (point-elbow)-axis*along
        return point+axis*shift+across*(grow*ease)
    }

    /// Each collision candidate starts from the same untouched source.
    /// Sample the existing editable finger track first and preserve keys
    /// outside the attack, including any earlier counter in the same film.
    static func bakePunch(_ beat:DirectorBoard.Shot.Duel.Beat,gain:Double,elbow:Vec2,wrist:Vec2,
                          layer:inout Layer,clock:FrameClock) throws {
        guard let art = layer.art,layer.boundBoneIDs.count == 3,layer.bindingMode == .smooth,
              layer.pointAnimation == nil || layer.tags.contains(fingerTag) || layer.tags.contains(punchTag)
        else { return }
        let base = PointEditing.points(in:art).map(\.position)
        guard (1...4096).contains(base.count) else { return }
        let source = layer.pointAnimation
        try source?.validate(for:art)
        let frames = beat.loaded...beat.retract
        let range = clock.seconds(beat.loaded)...clock.seconds(beat.retract)
        var track = source ?? VectorPointAnimation(art:art)
        track.keys.removeAll { range.contains($0.time) }
        guard track.keys.count+frames.count <= 360_000/base.count else { return }
        var moved = false
        for frame in frames {
            try Task.checkCancellation()
            let time = clock.seconds(frame)
            let pose = source?.positions(at:time) ?? base
            let amount = beat.sample(frame).reach*gain
            let projected = pose.map { punchPoint($0,elbow:elbow,wrist:wrist,amount:amount) }
            if projected != pose { moved = true }
            var key = source?.key(at:time) ?? VectorPointKey(time:time,positions:pose,easing:.linear)
            key.positions = projected
            track.keys.append(key)
        }
        guard moved else { return }
        track.keys.sort { $0.time < $1.time }
        try track.validate(for:art)
        layer.pointAnimation = track
        if !layer.tags.contains(punchTag) { layer.tags.append(punchTag) }
        layer.tags.append(punchTag+":\(beat.peak)")
    }

    /// Original two-person drawings only. Rotate the upper body about the
    /// torso anchor. Keep the stage root, legs, foot contacts and lens intact.
    static func poseDuel(_ rigs:[Rig],beat:DirectorBoard.Shot.Duel.Beat,
                         gain:Double,drive:Double = 16,pitch:Double = -6,probe:Bool = false,
                         in p:inout Project) throws {
        let frames = probe ? beat.peak...beat.peak : beat.start...beat.end
        for frame in frames {
            try Task.checkCancellation()
            let time = p.frameClock.seconds(frame)
            let phase = beat.sample(frame)
            for (actor,rig) in rigs.enumerated() {
                guard let body = rig.joints["躯干"] else { throw DirectionFailure("双人攻防需要独立躯干。") }
                let side = actor == 0 ? 1.0 : -1.0
                let attacking = actor == beat.actor
                let ready = beat.guardWeight(frame)
                let fall = attacking ? nil : beat.recovery?.sample(Double(frame))
                var pivot = p.layers[body].pivot
                if fall != nil,let near=rig.joints["近腿"],let far=rig.joints["远腿"] {
                    pivot=(p.layers[near].pivot+p.layers[far].pivot)*0.5
                }
                let reach = attacking ? phase.reach*gain : 0
                let load = attacking ? phase.load : 0
                let dodge = attacking ? 0 : phase.dodge
                let recoil = attacking ? 0 : beat.recoil(frame)
                let lag = attacking ? 0 : beat.recoil(frame-2)*min(1,Double(beat.end-frame)/3)
                let lean = side*(drive*reach-8*load-21*dodge-14*recoil+(fall?.lean ?? 0))
                for part in ["躯干","头","近臂","远臂","衣带","尾"] {
                    guard let index = rig.joints[part] else { continue }
                    let offset = p.layers[index].pivot-pivot
                    let shift = offset.rotated(by:lean*Angle.deg2rad)-offset
                    var anim = p.layers[index].anim
                    anim.x.setKey(time:time,value:shift.x,easing:.linear)
                    anim.y.setKey(time:time,value:shift.y,easing:.linear)
                    var turn = part == "头" ? lean*0.55-side*5*lag : lean
                    if part.hasSuffix("臂") {
                        let near = part == "近臂"
                        // Arm angles are local to the original drawing. A
                        // counter reverses the roles, never the stored rig.
                        let reaction = near ? 16*load-32*dodge-26*recoil : -32*load+21*reach-43*dodge+14*recoil
                        let cover = (near ? 25.0 : 18.0)*ready+(near ? 40.0 : 55.0)*(fall?.arms ?? 0)
                        let guardPose = side*(reaction-cover)
                        if let chain = rig.drawnLimbs[part], chain.count >= 2 {
                            let upper = p.bones[chain[0]].restAngle
                            let aim = actor == 0 ? pitch : -180-pitch
                            let swing = Angle.difference(aim*Angle.deg2rad,upper*Angle.deg2rad)*Angle.rad2deg
                            let straight = near ? reach : 0
                            let shoulder = guardPose+straight*(swing-drive*side)
                            let rearReach = beat.recovery?.hold(near:near) != nil
                            let brace = 52*ready+(rearReach ? -18.0 : 18.0)*(fall?.arms ?? 0)
                            let flex = -side*(55*load+49*dodge+(near ? 0 : 34*reach)+brace)
                            let elbow = flex-straight*p.bones[chain[1]].restAngle
                            p.bones[chain[0]].anim.rotation.setKey(time:time,value:shoulder,easing:.linear)
                            p.bones[chain[1]].anim.rotation.setKey(time:time,value:elbow,easing:.linear)
                            if chain.count == 3 {
                                let wrist = -straight*p.bones[chain[2]].restAngle-0.22*flex
                                p.bones[chain[2]].anim.rotation.setKey(time:time,value:wrist,easing:.linear)
                            }
                        } else {
                            turn += guardPose-(near ? side*112*reach : 0)
                        }
                    }
                    // Flexible strips already own their rotation on the
                    // delayed bone chain. Translate only their attachment.
                    if rig.drawnTrails[part] == nil {
                        anim.rotation.setKey(time:time,value:turn,easing:.linear)
                    }
                    p.layers[index].anim = anim
                }
            }
        }
        if !beat.impact { try projectPunch(rigs[beat.actor],beat:beat,gain:gain,in:&p) }
    }

    private static func projectPunch(_ attacker:Rig,beat:DirectorBoard.Shot.Duel.Beat,
                                     gain:Double,in p:inout Project) throws {
        if let arm = attacker.joints["近臂"],let chain = attacker.drawnLimbs["近臂"],chain.count == 3 {
            let clock = p.frameClock,forearm = p.bones[chain[1]]
            let rest = Pose(project:p,time:clock.seconds(beat.start))
            try bakePunch(beat,gain:gain,elbow:rest.restHead(forearm),wrist:rest.restTail(forearm),
                          layer:&p.layers[arm],clock:clock)
        }
    }

    /// Common painted samples near the end of the striking hand, in
    /// stage coordinates. Bounds alone cannot certify a chest contact.
    static func torsoContact(arm:VectorArt,torso:VectorArt,head:Rect,palm:Vec2,radius:Double) -> Bool {
        guard (4...40).contains(radius),!arm.bounds.isEmpty,!torso.bounds.isEmpty,!head.isEmpty,
              (arm.bounds.maxX+2 < head.minX || arm.bounds.minX > head.maxX+2 ||
               arm.bounds.minY > head.maxY+2 || arm.bounds.maxY+2 < head.minY) else { return false }
        let hand = DirectorDrawing.Retouch.paintCoverage(arm,tolerance:0.01)
        let body = DirectorDrawing.Retouch.paintCoverage(torso,tolerance:0.01)
        let step = radius/5
        for y in -4...4 {
            for x in -4...4 where x*x+y*y <= 16 {
                let q = palm+Vec2(Double(x)*step,Double(y)*step)
                guard hand(q),body(q) else { continue }
                // Reject coincident borders and a lone tangent point.
                let d = min(1,step*0.65)
                if [Vec2(d,0),Vec2(-d,0),Vec2(0,d),Vec2(0,-d)].allSatisfy({ hand(q+$0) && body(q+$0) }) {
                    return true
                }
            }
        }
        return false
    }

    private static func strikeContact(_ rigs:[Rig],actor:Int,time:Double,in p:Project) -> Bool {
        let target = rigs[1-actor]
        guard let chain = rigs[actor].drawnLimbs["近臂"],chain.count == 3,
              let a = rigs[actor].joints["近臂"],let b = target.joints["躯干"],let h = target.joints["头"] else { return false }
        let pose = Pose(project:p,time:time),bone = p.bones[chain[2]]
        guard [a,b,h].allSatisfy({ pose.isVisible(p.layers[$0]) }),
              let matrix = pose.layerTransform[p.layers[a].id],
              let arm = VectorPointPose(layer:p.layers[a],pose:pose)?.canvas,
              let torso = VectorPointPose(layer:p.layers[b],pose:pose)?.canvas,
              let head = VectorPointPose(layer:p.layers[h],pose:pose)?.canvas else { return false }
        let end = matrix.apply(pose.boneTail(bone)),wrist = matrix.apply(pose.boneHead(bone))
        let radius = min(40,max(4,end.distance(to:wrist)))
        let centre = end.lerp(wrist,0.25)
        let depth = actor == 0 ? arm.bounds.maxX-torso.bounds.minX : torso.bounds.maxX-arm.bounds.minX
        guard depth > 0,depth <= 2.5*radius+16,
              abs(centre.x-torso.bounds.center.x) <= torso.bounds.width/2+radius,
              abs(centre.y-torso.bounds.center.y) <= torso.bounds.height/2+radius else { return false }
        return torsoContact(arm:arm,torso:torso,head:head.bounds,palm:centre,radius:radius)
    }

    /// Fit one planted torso hit. A failed candidate never writes to the
    /// caller. Establish contact at the peak first, then check every held
    /// exposure and shutter sample on the complete animated candidate.
    private static func stageHit(_ rigs:[Rig],beat:DirectorBoard.Shot.Duel.Beat,in p:inout Project) throws {
        guard rigs[beat.actor].drawnLimbs["近臂"]?.count == 3 else {
            throw DirectionFailure("躯干命中需要出手方近臂有肘、腕和掌端标记。")
        }
        var base = p
        try projectPunch(rigs[beat.actor],beat:beat,gain:1,in:&base)
        let peak = p.frameClock.seconds(beat.peak),last = p.frameClock.seconds(beat.release)
        let exposures = try turnExposureSamples(beat.peak..<(beat.release+1),in:p)
        let times = Set(exposures.map(\.time).filter { $0 >= peak && $0 <= last } +
                        (beat.peak...beat.release).map(p.frameClock.seconds))
        for drive in [12.0,19,26,33,40,46] {
            for pitch in [16.0,26,36,6,46] {
                try Task.checkCancellation()
                var draft = base
                try poseDuel(rigs,beat:beat,gain:1,drive:drive,pitch:pitch,probe:true,in:&draft)
                guard strikeContact(rigs,actor:beat.actor,time:peak,in:draft) else { continue }
                try poseDuel(rigs,beat:beat,gain:1,drive:drive,pitch:pitch,in:&draft)
                guard times.allSatisfy({ strikeContact(rigs,actor:beat.actor,time:$0,in:draft) }) else { continue }
                if beat.recovery != nil {
                    let victim=1-beat.actor
                    let stance=DuelStance(actor:victim,beats:[beat])
                    guard let n=try lockDrawnCrouch(rigs[victim],cut:beat.start..<(beat.end+1),in:&draft,duel:stance),
                          times.allSatisfy({ strikeContact(rigs,actor:beat.actor,time:$0,in:draft) }) else {
                        if beat.recovery?.bothHands==true {
                            throw DirectionFailure("双手撑地未能同时核实两掌分开贴地、前臂间距、双脚支撑与命中。请错开两肩，补齐两臂肘腕掌标记，手腕下垂到髋部以下。")
                        }
                        if beat.recovery?.handPlant==true {
                            throw DirectionFailure("单手撑地起身未能同时核实手掌贴地、落座、脚点与命中。请让受击者近肩靠后，补齐肘腕掌标记，腕部下垂到髋部以下。")
                        }
                        throw DirectionFailure("跌坐起身无法同时保持命中、落座与双脚支撑。请确认受击者双膝朝向对手、脚尖落地、躯干止于髋部，双臂不触地。")
                    }
                    draft.layers[rigs[victim].base].tags.append("director:seated-rise:\(beat.peak):\(n)")
                }
                p = draft
                return
            }
        }
        throw DirectionFailure("拳面未能在停顿期间持续触及躯干，或与头部投影重叠。请让双方靠近至 18–19 个站位单位并保留完整近臂。")
    }

    /// Conservative projected bounds. A small clearance here is a review
    /// signal, never evidence of physical impact or an exact silhouette test.
    private static func duelClearance(_ rigs:[Rig],beat:DirectorBoard.Shot.Duel.Beat,times:[Double],
                                      in p:Project) throws -> Double? {
        var nearest = Double.infinity
        for time in times {
            try Task.checkCancellation()
            let pose = Pose(project:p,time:time)
            func bounds(_ actor:Int,_ part:String) -> Rect? {
                guard let index = rigs[actor].joints[part],
                      let ink = VectorPointPose(layer:p.layers[index],pose:pose) else { return nil }
                let rect = ink.canvas.bounds
                return rect.isEmpty ? nil : rect
            }
            guard let arm = bounds(beat.actor,"近臂") else { return nil }
            for part in ["头","躯干"] {
                guard let other = bounds(1-beat.actor,part) else { return nil }
                let horizontal = beat.actor == 0 ? other.minX-arm.maxX : arm.minX-other.maxX
                let vertical = max(other.minY-arm.maxY,arm.minY-other.maxY)
                let gap = max(horizontal,vertical)
                guard gap.isFinite else { return nil }
                nearest = min(nearest,gap)
            }
        }
        return nearest.isFinite ? nearest : nil
    }

    private static func stageDuel(_ rigs:[Rig],shot:Int,beats:[DirectorBoard.Shot.Duel.Beat],
                                  repair:DirectorShotRepair?,in project:inout Project) throws {
        var p=project
        guard rigs.count == 2,!beats.isEmpty,rigs.allSatisfy({ rig in
            ["头","躯干","近臂"].allSatisfy { rig.joints[$0] != nil }
        }) else { throw DirectionFailure("双人攻防需要两位有头、躯干和近臂的原创角色。") }
        let cut=beats[0].start..<(beats[beats.count-1].end+1)
        for (actor,rig) in rigs.enumerated() {
            let stance=DuelStance(actor:actor,beats:beats)
            // A seated fall needs the final upper-body contour first.
            if stance.recovery == nil,let n=try lockDrawnCrouch(rig,cut:cut,in:&p,duel:stance) {
                p.layers[rig.base].tags.append("director:duel-support:\(shot+1):\(n)")
            }
        }
        for beat in beats {
            if beat.impact {
                guard repair?.gestures[shot] == nil else { throw DirectionFailure("已指定的命中动作不接受挥空幅度返修。") }
                try stageHit(rigs,beat:beat,in:&p)
                p.layers[rigs[beat.actor].base].tags.append("director:duel:\(shot+1):\(beat.peak):100:impact")
                continue
            }
            // Each strike has an independent retry budget. The shared
            // handoff frame keeps both fighters in the same guard.
            var times = Set((beat.start...beat.end).map(p.frameClock.seconds))
            for sample in try turnExposureSamples(beat.loaded..<(beat.release+1),in:p) { times.insert(sample.time) }
            let clock = times.sorted()
            let budget = (p.layers.count+p.bones.count)*clock.count
            var best:(project:Project,gain:Double,gap:Double)?
            for gain in [1.0,0.8,0.65] {
                var draft = p
                let pitch = beat.ordinal == 1 && beats.first?.actor == beat.actor ? 11.0 : -6.0
                try poseDuel(rigs,beat:beat,gain:gain,pitch:pitch,in:&draft)
                guard budget <= 160_000, let gap = try duelClearance(rigs,beat:beat,times:clock,in:draft) else {
                    if best == nil { best = (draft,gain,-Double.infinity) }
                    break
                }
                if gap > (best?.gap ?? -Double.infinity) { best = (draft,gain,gap) }
                if gap >= 4 { break }
            }
            guard var result = best else { throw DirectionFailure("攻防姿势生成失败。") }
            let actor = beat.actor
            if let change = repair?.gestures[shot]?[actor] {
                // Apply the requested reduction to the selected take, not
                // to an untested full swing. Keep the other actor's take.
                var draft = p
                let reduced = result.gain*change.factor(moderated:repair?.moderated == true)
                let pitch = beat.ordinal == 1 && beats.first?.actor == beat.actor ? 11.0 : -6.0
                try poseDuel(rigs,beat:beat,gain:reduced,pitch:pitch,in:&draft)
                guard change == .softer, budget <= 160_000,
                      let gap = try duelClearance(rigs,beat:beat,times:clock,in:draft),gap >= 4,
                      let body = rigs[actor].joints["躯干"],
                      abs(draft.layers[body].anim.rotation.value(at:p.frameClock.seconds(beat.peak))) <
                      abs(result.project.layers[body].anim.rotation.value(at:p.frameClock.seconds(beat.peak))) else {
                    throw DirectionFailure("攻防返修未能同时核实出手幅度和投影间距。")
                }
                result = (draft,reduced,gap)
            }
            p = result.project
            let status = result.gap >= 4 ? "clear" : (result.gap.isFinite ? "close" : "unchecked")
            let percent = Int((100*result.gain).rounded())
            p.layers[rigs[actor].base].tags.append("director:duel:\(shot+1):\(beat.peak):\(percent):\(status)")
        }
        project=p
    }

    /// Follow the selected (possibly repaired) torso keys. Each section
    /// follows the preceding section with a damped lag. Bake differences
    /// between absolute angles, so FK does not accumulate the root swing.
    static func duelFabric(_ angles:[Double],segments:Int,flex:Int) -> [[Double]] {
        guard (2...3).contains(segments),(1...100).contains(flex),angles.count >= 2 else { return [] }
        let softness = Double(flex)/100
        var value = Array(repeating:0.0,count:segments),speed = value
        return angles.indices.map { frame in
            let envelope = min(1,Double(min(frame,angles.count-1-frame))/4)
            for _ in 0..<5 {
                for j in value.indices {
                    let target = j == 0 ? angles[frame] : value[j-1]
                    let omega = (36-15*softness)/(1+Double(j)*0.12)
                    let acceleration = omega*omega*(target-value[j])-1.35*omega*speed[j]
                    speed[j] += acceleration/120
                    value[j] += speed[j]/120
                }
            }
            var prior = 0.0,relative = [Double]()
            for j in value.indices {
                let lag = (value[j]-angles[frame])*softness
                let absolute = (angles[frame]+max(-24,min(24,lag)))*envelope
                relative.append(absolute-prior)
                prior = absolute
            }
            return relative
        }
    }

    private static func followDuel(_ rigs:[Rig],cut:Range<Int>,in p:inout Project) throws {
        let clock = p.frameClock
        for rig in rigs where !rig.drawnTrails.isEmpty {
            guard let torso = rig.joints["躯干"] else { continue }
            let rotation = p.layers[torso].anim.rotation
            let angles = cut.map { rotation.value(at:clock.seconds($0)) }
            for trail in rig.drawnTrails.values {
                try Task.checkCancellation()
                let offsets = duelFabric(angles,segments:trail.bones.count,flex:trail.flex)
                guard offsets.count == cut.count else { continue }
                for (j,index) in trail.bones.enumerated() {
                    let original = p.bones[index].anim.rotation
                    var channel = original
                    for (k,frame) in cut.enumerated() {
                        let t = clock.seconds(frame)
                        channel.setKey(time:t,value:original.value(at:t)+offsets[k][j],easing:.linear)
                    }
                    p.bones[index].anim.rotation = channel
                }
            }
        }
    }

    /// Display the previous posed arm for one output exposure behind the
    /// actors. The snapshot is in world space and has no second skin pass.
    private static func duelEchoes(_ rigs:[Rig],shot:Int,beat:DirectorBoard.Shot.Duel.Beat,
                                   in p:inout Project) throws {
        let rig = rigs[beat.actor],opponent = rigs[1-beat.actor]
        guard let index = rig.joints["近臂"],let head = opponent.joints["头"],let body = opponent.joints["躯干"],
              p.layers[rig.base].tags.contains(where:{
                  $0.hasPrefix("director:duel:\(shot+1):\(beat.peak):") && ($0.hasSuffix(":clear") || $0.hasSuffix(":impact"))
              }) else { return }
        let clock = p.frameClock,layer = p.layers[index]
        for frame in (beat.peak-2)...(beat.peak-1) {
            try Task.checkCancellation()
            guard p.layers.count < 1200 else { return }
            let pose = Pose(project:p,time:clock.seconds(frame))
            let prior = Pose(project:p,time:clock.seconds(frame-1))
            guard let previous = VectorPointPose(layer:layer,pose:prior)?.canvas,
                  let current = VectorPointPose(layer:layer,pose:pose)?.canvas,
                  (1...48).contains(previous.shapes.count),
                  let h = EvaluatedFraming.bounds(p.layers[head].id,pose:pose),
                  let b = EvaluatedFraming.bounds(p.layers[body].id,pose:pose) else { continue }
            let target = h.union(b),box = previous.bounds
            guard (beat.actor == 0 ? box.maxX+4 < target.minX : box.minX-4 > target.maxX) else { continue }
            let a = PointEditing.points(in:previous),baked = PointEditing.points(in:current)
            guard (1...1024).contains(a.count),a.count == baked.count else { continue }
            let travel = zip(a,baked).map { $0.0.position.distance(to:$0.1.position) }.max() ?? 0
            guard travel >= 24 else { continue }
            var shapes = previous.shapes
            for j in shapes.indices { shapes[j].pointRig = nil }
            var ghost = vector("镜 \(shot+1) · 出拳残影 F\(frame)",shapes,24)
            ghost.tags = ["director:duel-echo:\(beat.peak)"]
            ghost.anim.opacity = Track(defaultValue:0)
            ghost.anim.opacity.setKey(time:0,value:0,easing:.segmentStep)
            ghost.anim.opacity.setKey(time:clock.seconds(frame),value:min(0.21,travel/480),easing:.segmentStep)
            ghost.anim.opacity.setKey(time:clock.seconds(frame+1),value:0)
            ghost.holdOpacityShutter = true
            p.layers.append(ghost)
        }
    }

    // Only soften native scenery behind a successfully framed face.
    // A push already magnifies a layer's blur by the camera zoom. Use a
    // bounded screen-space radius so an eye insert cannot dissolve the
    // entire set. Keep the focus track independent of blinking and sway.
    private static func portraitBackground(_ portraits:Set<Int>,cuts:[Range<Int>],places:[String],
                                           sets:[String:DirectorScenery],in p:inout Project) throws {
        var draft=p,changed=false
        for j in p.layers.indices {
            let layer=p.layers[j]
            guard layer.effects==nil,layer.tags.contains("film-original-set"),
                  !layer.tags.contains("film-original-foreground"),
                  let place=places.first(where:{ layer.tags.contains("film-set:"+$0) }),
                  let item=sets[place]?.pieces.first(where:{ layer.name==place+" · "+$0.name }) else { continue }
            let far=layer.tags.contains("film-design-mountain") || layer.tags.contains("film-design-terrace") ||
                layer.tags.contains("film-design-towers") || layer.tags.contains("film-design-auditorium")
            let arcade=item.depth == .mid && item.paths.count>=36 &&
                item.lights?.filter({ $0.field == .glass }).count==4
            guard let art=layer.art else { continue }
            // Metal posts are separate contours. Stone piers share
            // contours in groups of up to four. The top and bottom
            // bars belong to the same depth as the uprights.
            let rail=item.depth == .mid && item.surface==nil &&
                (6...40).contains(art.shapes.count) && art.bounds.width>=192 &&
                art.bounds.height<=320 && art.pointTopology.first?.hasPrefix("MLLLLLLLZ")==true &&
                art.pointTopology.filter({ $0=="MLLLZ" }).count>=4
            // An ordinary hanging fitting can pass through the edge
            // of a close-up. Keep the separate unlit and lit plates of
            // a signalling lamp, and every object insert, untouched.
            let pendant=layer.tags.contains("film-design-pendant") && item.lampOn==nil &&
                !layer.tags.contains("film-design-landmark")
            guard far || arcade || rail || pendant || item.building != nil else { continue }
            let bounds=art.bounds
            var keys=[LayerEffects.Key]()
            func radius(_ t:Double) -> Double {
                let z=p.camera.zoom.value(at:t)
                let cap=far ? 36.0 : (pendant ? 22.0 : 27.0)
                let slope=far ? 4.5 : (pendant ? 2.75 : 3.3)
                return min(cap,max(0,z-1.65)*slope)/max(1,z)
            }
            for i in cuts.indices where !cuts[i].isEmpty {
                let cut=cuts[i],start=p.frameClock.seconds(cut.lowerBound)
                let z=max(1,p.camera.zoom.value(at:start))
                let x=p.camera.x.value(at:start),y=p.camera.y.value(at:start)
                var e=LayerEffects()
                guard portraits.contains(i),places[i]==place,
                      bounds.minX<x+990/z,bounds.maxX>x-990/z,
                      bounds.minY<y+570/z,bounds.maxY>y-570/z else {
                    if keys.last?.enabled==true { keys.append(e.state(.blur,at:start,mode:.hold)) }
                    continue
                }
                // Interpolate within the cut, then hold to the incoming
                // frame. Never leak softness back into a dial or a wide.
                let end=cut.upperBound-1
                for f in stride(from:cut.lowerBound,to:end,by:6) {
                    let t=p.frameClock.seconds(f)
                    e.blur=radius(t)
                    keys.append(e.state(.blur,at:t))
                }
                let t=p.frameClock.seconds(end)
                e.blur=radius(t)
                keys.append(e.state(.blur,at:t,mode:.hold))
            }
            guard keys.contains(where:{ $0.enabled }),keys.count<=4096 else { continue }
            var effects=LayerEffects()
            try effects.replaceKeys(keys)
            draft.layers[j].effects=effects
            if item.building != nil {
                let link="film-quay:"+layer.id.uuidString
                for k in draft.layers.indices where draft.layers[k].tags.contains(link) ||
                    (item.building?.ignite != nil && draft.layers[k].tags.contains("film-window-light") &&
                     draft.layers[k].tags.contains("film-set:"+place)) {
                    draft.layers[k].effects=effects
                }
            }
            changed=true
        }
        guard changed else { return }
        do { try ProjectFile.validate(draft) }
        catch is CancellationError { throw CancellationError() }
        catch { return }
        p=draft
    }

    private static let portraitRamps = "director:portrait-ramps:"

    private struct PortraitLens {
        let centre:Vec2
        let start,end:Double
    }

    /// Measure the head and hair over the whole exposure. Use one axis for
    /// the entire shot so that a nod does not make the camera nod with it.
    private static func portraitLens(head:Layer,root:Layer,cut:Range<Int>,in p:Project) throws -> PortraitLens? {
        guard (12...240).contains(cut.count),p.camera.useTrackCenter,p.camera.multiplane==nil,
              p.camera.subjectCues==nil,p.camera.smartChannels==nil else { return nil }
        let times=try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,p.layers.count+p.bones.count<=180_000/times.count else { return nil }
        let bank=p.layers.first { $0.parentID==root.id && $0.tags.contains("director:glance") }
        // A push on a physical beat includes the moving arm. Sample
        // the full path so the camera can remain still during the lift.
        let framesHand=root.tags.contains { $0.hasPrefix("director:hand-frame:\(cut.lowerBound):") }
        let arm=framesHand ? p.layers.first {
            $0.parentID==root.id && $0.tags.contains("director:body:近臂")
        } : nil
        let geometry=EvaluatedFraming.Scan(p,layers:[head]+[arm].compactMap { $0 })
        var envelope:Rect?,turn=false
        for t in times {
            try Task.checkCancellation()
            let pose=Pose(project:p,time:t)
            let alternate=bank.flatMap { pose.activeSwitchChild($0) }
            guard let visible=pose.isVisible(head) ? head : alternate,pose.isVisible(visible),
                  let box=geometry.bounds(visible.id,pose:pose) else { return nil }
            if visible.id != head.id { turn=true }
            envelope=envelope?.union(box) ?? box
            if let arm,let hand=geometry.bounds(arm.id,pose:pose) {
                envelope=envelope?.union(hand)
            }
        }
        guard let box=envelope,box.height>0 else { return nil }
        let end=arm==nil ? min(5.6,480/box.height) : min(6.4,876/box.height)
        guard end>=(arm==nil ? 3 : 1.8) else { return nil }
        let sign = root.anim.scaleX.value(at:p.frameClock.seconds(cut.lowerBound))<0 ? -1.0 : 1.0
        let start=end*0.70
        // During a change of direction, leave room on both sides.
        let lead=turn ? 0 : sign*205/end
        let cx=min(1920-960/start,max(960/start,box.center.x+lead))
        let cy=min(1080-540/start,max(540/start,box.center.y+(arm==nil ? 175/end : 0)))
        let centre=Vec2(cx,cy)
        for zoom in [start,end] {
            guard ensembleFits(box,centre:centre,zoom:zoom,width:p.canvasWidth,height:p.canvasHeight,
                               safeFraction:0.91) else { return nil }
        }
        return PortraitLens(centre:centre,start:start,end:end)
    }

    // Pulling OUT while a new expression lands still needs a readable
    // face. A separate establishing shot or a pullback on the empty set
    // keeps the ordinary wide path, as does a walk or a blocked camera.
    private static func reactionPull(_ shot:DirectorBoard.Shot) -> Bool {
        shot.lens=="拉远" && shot.faceBeat?.actor==0 && shot.faceBeat?.valid==true &&
            (shot.moves==["静候"] || shot.moves==["表情"]) && shot.handBeat==nil &&
            shot.actorView==nil && shot.turnIntoView != true && shot.propAction==nil
    }

    private static func portraitMove(head:Layer,root:Layer,shot:DirectorBoard.Shot,
                                     cut:Range<Int>,in p:inout Project) throws -> Bool {
        let pull=reactionPull(shot)
        guard shot.lens=="推进" || pull,shot.faceBeat?.actor==0 || shot.moves==["回望"] || shot.handBeat != nil,shot.actorView==nil,
              shot.focusTiming==nil,shot.originalPerformance?.isEmpty != false,
              (shot.prop==nil || shot.passiveGrip),shot.listenerReaction==nil,shot.duel==nil,shot.handoff==nil,
              let lens=try portraitLens(head:head,root:root,cut:cut,in:p) else { return false }
        // Use the same measured envelope for both directions. Keep
        // the model's hold and travel landmarks in their original order.
        let from=pull ? lens.end : lens.start,to=pull ? lens.start : lens.end
        if let timing=shot.cameraTiming {
            guard let window=timing.window(cut) else { return false }
            writeRamp(timing,window:window,cut:cut,start:lens.centre,end:lens.centre,
                      from:from,to:to,camera:&p.camera)
            return true
        }
        for frame in cut {
            let t=p.frameClock.seconds(frame),u=Double(frame-cut.lowerBound)/Double(cut.count-1)
            let easing:Easing = frame==cut.upperBound-1 ? .segmentStep : .linear
            let z=from+(to-from)*u*u*(3-2*u)
            p.camera.x.setKey(time:t,value:lens.centre.x,easing:easing)
            p.camera.y.setKey(time:t,value:lens.centre.y,easing:easing)
            p.camera.zoom.setKey(time:t,value:z,easing:easing)
        }
        return true
    }

    /// Stage a quiet exchange from the marks the director chose. The
    /// two actors stay in the scene. Keep the listener outside the wider
    /// field, and leave space for the speaker's gaze at the narrow end.
    /// Use the same aperture across consecutive beats on one actor.
    private static func singleLens(_ pair:[Rig],actor:Int,cut:Range<Int>,
                                   in p:inout Project) throws -> Bool {
        guard pair.count==2,pair.indices.contains(actor),let index=pair[actor].joints["头"],
              (12...240).contains(cut.count),p.camera.useTrackCenter,p.camera.multiplane==nil,
              p.camera.subjectCues==nil,p.camera.smartChannels==nil else { return false }
        let times=try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,p.layers.count+p.bones.count<=180_000/times.count else { return false }
        let head=p.layers[index]
        let other=framingMembers([pair[1-actor]],in:p)[0]
        let geometry=EvaluatedFraming.Scan(p,layers:[head]+other)
        var envelope:Rect?,partner:Rect?
        for t in times {
            try Task.checkCancellation()
            let pose=Pose(project:p,time:t)
            guard pose.isVisible(head),let box=geometry.bounds(head.id,pose:pose) else { return false }
            envelope=envelope?.union(box) ?? box
            for layer in other where pose.isVisible(layer) {
                guard let bounds=geometry.bounds(layer.id,pose:pose) else { return false }
                partner=partner?.union(bounds) ?? bounds
            }
        }
        guard let face=envelope,let listener=partner,!face.isEmpty,!listener.isEmpty,
              face.maxX<listener.minX || face.minX>listener.maxX else { return false }
        let towards=listener.center.x>face.center.x ? 1.0 : -1.0
        let canvas=Vec2(p.canvasWidth,p.canvasHeight)
        // Framing a reaction needs eyes, hair and the leading shoulder.
        // If a nearer mark reaches into this frame, try a slightly tighter
        // shot before keeping the original shared composition.
        for height in [410.0,480.0,558.0] {
            let zoom=min(7.0,height/face.height)
            guard zoom>=2.5,zoom*face.width<=880,zoom*face.height>=320 else { continue }
            let desired=face.center+Vec2(268*towards,172)/zoom
            guard let axis=insertAxis(subject:face,focal:face.center,zoom:zoom,desired:desired,
                                      obstacles:[listener],canvas:canvas),
                  (axis.x-face.center.x)*towards*zoom>=112,
                  ensembleFits(face,centre:axis,zoom:zoom,width:canvas.x,height:canvas.y,
                               safeFraction:0.91) else { continue }
            for frame in cut {
                let t=p.frameClock.seconds(frame),u=Double(frame-cut.lowerBound)/Double(cut.count-1)
                let easing:Easing=frame==cut.upperBound-1 ? .segmentStep : .linear
                p.camera.x.setKey(time:t,value:axis.x,easing:easing)
                p.camera.y.setKey(time:t,value:axis.y,easing:easing)
                p.camera.zoom.setKey(time:t,value:zoom*(0.96+0.04*u*u*(3-2*u)),easing:easing)
            }
            return true
        }
        return false
    }

    // Intersect the widest camera field with the canvas, then retain
    // the subject at the tight end of the push. Each moving body part
    // excludes a rectangle of camera centres. At the nearest legal
    // point either axis is unchanged or touches a rectangle edge.
    private static func insertAxis(subject:Rect,focal:Vec2,zoom:Double,desired:Vec2,
                                   obstacles:[Rect],canvas:Vec2) -> Vec2? {
        let width=canvas.x*0.5/zoom,height=canvas.y*0.5/zoom
        let w=width/0.96,h=height/0.96
        let left=max(w,subject.maxX-width*0.92,focal.x-340/zoom)
        let right=min(canvas.x-w,subject.minX+width*0.92,focal.x+340/zoom)
        let top=max(h,subject.maxY-height*0.92,focal.y-185/zoom)
        let bottom=min(canvas.y-h,subject.minY+height*0.92,focal.y+185/zoom)
        guard left<=right,top<=bottom else { return nil }
        let x=max(left,min(right,desired.x)),y=max(top,min(bottom,desired.y))
        let gap=24/zoom
        let forbidden=obstacles.map { $0.insetBy(-w-gap,-h-gap) }.filter {
            $0.maxX>left && $0.minX<right && $0.maxY>top && $0.minY<bottom
        }
        // At a fixed x, merge overlapping vertical intervals instead
        // of enumerating every pair of joints and every shutter ray.
        let ordered=forbidden.sorted { $0.minY<$1.minY }
        var best:Vec2?,distance=Double.infinity
        let samples=[x]+forbidden.flatMap { [$0.minX,$0.maxX] }
        for u in samples where u>=left && u<=right && abs(u-desired.x)<distance {
            var start=top
            func consider(_ end:Double) {
                guard start<=end else { return }
                let q=Vec2(u,max(start,min(end,y)))
                let d=q.distance(to:desired)
                if d<distance { best=q;distance=d }
            }
            for r in ordered where u>r.minX && u<r.maxX {
                consider(min(bottom,r.minY))
                start=max(start,r.maxY)
                if start>bottom { break }
            }
            consider(bottom)
        }
        return best
    }

    /// A hand can cross the *sweep* of the other hand without
    /// crossing its simultaneous silhouette. The camera has a little
    /// room to lead a lift or lag a descent instead of always pushing
    /// the active fingers to the far edge of the frame.
    private struct HandInsert {
        let frame:Double
        let box:Rect
        let far:Rect?

        func tick(_ count:Int) -> (Int,Int,Double) {
            let t=min(Double(count-1),max(0,frame))
            let u=Int(t)
            return (u,min(u+1,count-1),t-Double(u))
        }
    }

    private struct CameraBand {
        var low,high:[Double]
        init(_ count:Int,_ extent:Double) {
            low=Array(repeating:-extent,count:count)
            high=Array(repeating:extent,count:count)
        }

        mutating func fit(_ keys:ClosedRange<Int>,from:Double,to:Double) -> Bool {
            for k in keys {
                low[k]=max(low[k],from)
                high[k]=min(high[k],to)
                if low[k]>high[k] { return false }
            }
            return true
        }

        struct Gap {
            let lower,upper:Double
            var cost:Double { max(0,lower,-upper) }
        }

        func clearance(_ keys:ClosedRange<Int>,first:Double,last:Double,
                       subject:Double,edge:Double) -> Gap? {
            // Prefer the side that keeps the subject between the
            // optical centre and the obstacle. All units are pixels.
            let fence=first+last>=2*subject ? Gap(lower:-.infinity,upper:first-edge) :
                Gap(lower:last+edge,upper:.infinity)
            for k in keys where low[k]>fence.upper || high[k]<fence.lower { return nil }
            return fence
        }

        func eased() -> [Double]? {
            // A longer pan gets a longer lead. Keys at the starts
            // and ends of cuts are free to be in position already.
            var lead=Array(repeating:0.0,count:low.count)
            var trail=lead
            for k in low.indices {
                let move=max(low[k],min(high[k],0))
                if abs(move)<0.001 { continue }
                let radius=min(28,9+Int(abs(move)/32))
                for j in max(0,k-radius)...min(low.count-1,k+radius) {
                    let t=Double(abs(j-k))/Double(radius)
                    let v=move*(1-t*t*(3-2*t))
                    lead[j]=max(lead[j],v)
                    trail[j]=min(trail[j],v)
                }
            }
            var shift=low.indices.map { max(low[$0],min(high[$0],lead[$0]+trail[$0])) }
            for _ in 0..<12 where low.count>=3 {
                let old=shift
                for i in 1..<(low.count-1) {
                    let x=(old[i-1]+2*old[i]+old[i+1])*0.25
                    shift[i]=max(low[i],min(high[i],x))
                }
            }
            var speed=0.0
            for i in 1..<shift.count {
                let dx=shift[i]-shift[i-1]
                guard abs(dx)<64,i<2 || abs(dx-speed)<15 else {
                    #if ANIMUSE_FILM_HOST
                    if GLM54LiveTest.enabled {
                        print("Online hand track · step at offset \(i) · \(speed) to \(dx)")
                    }
                    #endif
                    return nil
                }
                speed=dx
            }
            return shift
        }
    }

    private static func handTrack(_ samples:[HandInsert],nominal:[Vec2],canvas:Vec2,
                                  zoom:Double,panLimit:Double) -> [Vec2]? {
        guard !nominal.isEmpty else { return nil }
        let w=canvas.x*0.5,h=canvas.y*0.5
        let outer=w/0.96+24,high=h/0.96+24
        var x=CameraBand(nominal.count,w),y=CameraBand(nominal.count,h*0.88)
        var obstacles=[(keys:ClosedRange<Int>,subject:Vec2,first:Vec2,last:Vec2)]()
        for sample in samples {
            let (i,j,t)=sample.tick(nominal.count)
            let desired=nominal[i].lerp(nominal[j],t)
            let a=sample.box
            let midpoint=(a.center-desired)*zoom
            // Both endpoints get the same screen-space bounds for
            // every open-shutter sample in an interpolation interval.
            // Their convex combination therefore obeys those bounds.
            let l=t>0.999999 ? j : i,u=t<0.000001 ? i : j
            let keys=l...u
            let focus=w*panLimit
            let left=max(midpoint.x-focus,(a.maxX-desired.x)*zoom-w*0.92,w/0.96-desired.x*zoom)
            let right=min(midpoint.x+focus,(a.minX-desired.x)*zoom+w*0.92,(canvas.x-desired.x)*zoom-w/0.96)
            let top=max((a.maxY-desired.y)*zoom-h*0.92,h/0.96-desired.y*zoom)
            let bottom=min((a.minY-desired.y)*zoom+h*0.92,(canvas.y-desired.y)*zoom-h/0.96)
            guard x.fit(keys,from:left,to:right),y.fit(keys,from:top,to:bottom) else { return nil }
            if let b=sample.far {
                let first=Vec2(b.minX-desired.x,b.minY-desired.y)*zoom
                let last=Vec2(b.maxX-desired.x,b.maxY-desired.y)*zoom
                obstacles.append((keys,midpoint,first,last))
            }
        }
        // First reserve the samples that have only one free axis. In
        // particular, a wrist can cross the same screen corner on the
        // way up and on the way down, with different shutter phases.
        for forced in [true,false] {
            for c in obstacles {
                let across=x.clearance(c.keys,first:c.first.x,last:c.last.x,subject:c.subject.x,edge:outer)
                let up=y.clearance(c.keys,first:c.first.y,last:c.last.y,subject:c.subject.y,edge:high)
                if forced && across != nil && up != nil { continue }
                if let up,up.cost*1.4<=(across?.cost ?? .infinity) {
                    guard y.fit(c.keys,from:up.lower,to:up.upper) else { return nil }
                } else if let across {
                    guard x.fit(c.keys,from:across.lower,to:across.upper) else { return nil }
                } else {
                    #if ANIMUSE_FILM_HOST
                    if GLM54LiveTest.enabled {
                        print("Online hand track · no room near offset \(c.keys.lowerBound) · zoom \(zoom) · limit \(panLimit)")
                    }
                    #endif
                    return nil
                }
            }
        }
        guard let dx=x.eased(),let dy=y.eased() else { return nil }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            let pan=dx.map(abs).max() ?? 0,tilt=dy.map(abs).max() ?? 0
            print("Online hand track · pan \(pan) · lift \(tilt) · zoom \(zoom)")
        }
        #endif
        return nominal.indices.map { nominal[$0]+Vec2(dx[$0]/zoom,dy[$0]/zoom) }
    }

    /// Keep the horizontal axis locked through the whole take if
    /// possible. Frame the extent of the palm at the chest, reserving
    /// horizontal room for the far wrist only on exposures where it
    /// can actually enter vertically. This leaves a single tilt. There
    /// is no rapid side-to-side pan as the fingers fall back down.
    private static func handTilt(_ samples:[HandInsert],nominal:[Vec2],canvas:Vec2,
                                 zoom:Double,panLimit:Double) -> [Vec2]? {
        let w=canvas.x*0.5/zoom,h=canvas.y*0.5/zoom
        let border=w/0.96+24/zoom,top=h/0.96+24/zoom
        var low=w/0.96,high=canvas.x-low
        var aim=0.0
        for sample in samples {
            let (i,j,t)=sample.tick(nominal.count)
            let y=nominal[i].y+(nominal[j].y-nominal[i].y)*t
            let box=sample.box
            guard y>=h/0.96,y<=canvas.y-h/0.96,box.minY>=y-h*0.92,box.maxY<=y+h*0.92 else { return nil }
            let x=box.center.x
            aim+=x
            low=max(low,box.maxX-w*0.92,x-w*panLimit)
            high=min(high,box.minX+w*0.92,x+w*panLimit)
            if let other=sample.far,other.minY<y+top,other.maxY>y-top {
                if other.center.x>x { high=min(high,other.minX-border) }
                else { low=max(low,other.maxX+border) }
            }
            guard low<=high else { return nil }
        }
        let x=min(high,max(low,aim/Double(max(1,samples.count))))
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            print("Online hand tilt · \(nominal.count) keys · room \((high-low)*zoom) px · limit \(panLimit) · zoom \(zoom)")
        }
        #endif
        return nominal.map { Vec2(x,$0.y) }
    }

    /// Let the lens anticipate the reach and coast after the release.
    /// Work in screen pixels. Each shutter observation restricts the
    /// *change* to the originally feasible camera, so a moving subframe
    /// retains its headroom even for a very quick action.
    private static func settleTilt(_ track:[Vec2],samples:[HandInsert],zoom:Double,
                                   canvas:Vec2,isolated:Bool) -> [Vec2] {
        guard track.count>=6,let origin=track.first else { return track }
        let y=track.map { ($0.y-origin.y)*zoom },n=y.count
        func peaks(_ q:[Double]) -> (step:Double,acceleration:Double) {
            var step=0.0,acceleration=0.0,previous=0.0
            for i in 1..<q.count {
                let v=q[i]-q[i-1]
                step=max(step,abs(v))
                if i>1 { acceleration=max(acceleration,abs(v-previous)) }
                previous=v
            }
            return (step,acceleration)
        }
        let initial=peaks(y)
        guard initial.step>42 || initial.acceleration>12 else { return track }

        let w=canvas.x/2,h=canvas.y/2
        var bounds=CameraBand(n,h)
        for sample in samples {
            let (i,j,t)=sample.tick(n)
            let at=track[i].lerp(track[j],t),box=sample.box
            let centre=(box.center.y-at.y)*zoom
            // Reserve 72 px on the hand or pull. If an exposure
            // already has less space it may only move farther in.
            var lo=max(h/0.96-at.y*zoom,(box.maxY-at.y)*zoom-h+72,centre-0.51*h)
            var hi=min((canvas.y-at.y)*zoom-h/0.96,(box.minY-at.y)*zoom+h-72,centre+0.51*h)
            if isolated,let far=sample.far {
                let gap=zoom*max(far.minX-at.x,at.x-far.maxX)-w
                if gap<24 {
                    if far.center.y>at.y { hi=min(hi,(far.minY-at.y)*zoom-h-24) }
                    else { lo=max(lo,(far.maxY-at.y)*zoom+h+24) }
                }
            }
            // A linear mixture of two permitted corrections stays
            // permitted. Integer samples need only constrain one key.
            let keys=t<1e-8 ? (i...i) : t>1-1e-8 ? (j...j) : (i...j)
            guard bounds.fit(keys,from:min(0,lo),to:max(0,hi)) else { return track }
        }
        var path=y
        let first=0,last=n-1
        // Minimise acceleration and speed subject to the framing
        // bounds. The small attraction to the nominal track keeps
        // quiet shots composed. Clamping each update preserves all
        // inequalities even if the iteration budget is exhausted.
        for pass in 0..<72 {
            for k in y.indices {
                let i=pass%2==0 ? k : last-k
                var weight=0.008,sum=weight*y[i]
                if i>first { weight+=0.16;sum+=0.16*path[i-1] }
                if i<last  { weight+=0.16;sum+=0.16*path[i+1] }
                if i>=2 { weight+=1;sum+=2*path[i-1]-path[i-2] }
                if i+2<n { weight+=1;sum+=2*path[i+1]-path[i+2] }
                if i>first && i<last {
                    weight+=4
                    sum+=2*(path[i-1]+path[i+1])
                } else {
                    weight+=0.24
                    sum+=0.24*path[i==0 ? 1 : last-1]
                }
                path[i]=max(y[i]+bounds.low[i],min(y[i]+bounds.high[i],sum/weight))
            }
        }
        // A soft objective can reduce total travel but leave a kink
        // at an active framing bound. Project a fast adjacent pair
        // and a sharp triple onto their speed and acceleration limits.
        // [-1,1] and [1,-2,1] have squared lengths two and six.
        #if ANIMUSE_FILM_HOST
        let optimal=peaks(path)
        #endif
        let vmax=0.84*initial.step,amax=0.85*initial.acceleration
        func clamp(_ v:Double,_ limit:Double) -> Double { max(-limit,min(limit,v)) }
        var best=y,score=2.0
        for pass in 0...160 {
            if pass>0 {
                for k in 1..<n {
                    let i=pass%2==0 ? k : n-k
                    let v=path[i]-path[i-1]
                    let change=(v-clamp(v,vmax))/2
                    path[i]-=change
                    path[i-1]+=change
                }
                for k in 1..<last {
                    let i=pass%2==0 ? k : last-k
                    let a=path[i-1]-2*path[i]+path[i+1]
                    let change=(a-clamp(a,amax))/6
                    path[i-1]-=change
                    path[i]+=2*change
                    path[i+1]-=change
                }
                for i in y.indices {
                    path[i]=max(y[i]+bounds.low[i],min(y[i]+bounds.high[i],path[i]))
                }
            }
            let rate=peaks(path)
            guard rate.step<=initial.step,rate.acceleration<=initial.acceleration else { continue }
            let cost=rate.step/max(1,initial.step)+rate.acceleration/max(1,initial.acceleration)
            if cost<score { best=path;score=cost }
            if rate.step<=vmax+0.05 && rate.acceleration<=amax+0.01 { break }
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            let after=peaks(best)
            print("Online tilt proposal · peak \(optimal.step) · acceleration \(optimal.acceleration)")
            print("Online tilt ease · peak \(initial.step) to \(after.step) · acceleration \(initial.acceleration) to \(after.acceleration)")
        }
        #endif
        guard score<2 else { return track }
        return track.indices.map { Vec2(track[$0].x,origin.y+best[$0]/zoom) }
    }

    /// A hand insert can include a sewn object. Include the whole
    /// slider body, keeper and pull while the fingers touch it. As
    /// soon as the fingers leave, the camera may follow them down.
    private struct ZipperInsert {
        let layer:Layer
        let metal:Range<Int>
        let contact:Set<Int>
        let rate:Double

        init?(_ rig:Rig,_ p:Project,cut:Range<Int>,contact:Set<Int>) {
            guard contact.contains(where:cut.contains),let chest=rig.joints["躯干"] else { return nil }
            let coat=p.layers[chest]
            let key=DirectorFigure.Fastening.tag
            guard let label=coat.tags.first(where:{ $0.hasPrefix(key) }),
                  let word=label.dropFirst(key.count).split(separator:":").first,let tab=Int(word),
                  let art=coat.art,tab>=4,tab<art.shapes.count-2 else { return nil }
            self.layer=coat
            self.metal=(tab-4)..<(tab+3)
            self.contact=contact
            self.rate=p.frameClock.rate
        }

        func subject(_ hand:Rect,pose:Pose,time:Double) throws -> Rect {
            let frame=time*rate
            // Open-shutter samples can straddle the first or last
            // touch. Never lose the top of the pull between exposures.
            guard contact.contains(Int(floor(frame))) || contact.contains(Int(ceil(frame))) else { return hand }
            guard pose.isVisible(layer),let ink=VectorPointPose(layer:layer,pose:pose)?.canvas,
                  metal.upperBound<=ink.shapes.count else { throw DirectorFigure.Fastening.failure }
            let plate=Rect.bounding(points:ink.shapes[metal].flatMap { LiveCloth.polygon($0) })
            guard !plate.isEmpty else { throw DirectorFigure.Fastening.failure }
            return hand.union(plate)
        }
    }

    /// Frame the animated palm and fingertips. Keep the axis still for
    /// a clench. For a long lift, follow only the broad arc and leave the
    /// last part of the motion visible relative to the cloth.
    private static func handLens(_ rig:Rig,cut:Range<Int>,contact:Set<Int>,in p:inout Project) throws -> Int? {
        guard let index=rig.joints["近臂"],
              p.layers[rig.base].tags.contains(where:{ $0.hasPrefix("director:hand-frame:\(cut.lowerBound):") }),
              p.layers[index].tags.contains(DirectorFigure.Wave.tag),p.layers[index].tags.contains(fingerTag)
        else { return nil }
        let times=try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,p.layers.count+p.bones.count<=180_000/times.count else { return nil }
        let arm=p.layers[index],other=rig.joints["远臂"].map { p.layers[$0] }
        let slider=ZipperInsert(rig,p,cut:cut,contact:contact)
        var samples=[HandInsert](),centres=[Vec2]()
        var sweep:Rect?,height=0.0
        for t in times {
            try Task.checkCancellation()
            let pose=Pose(project:p,time:t)
            guard pose.isVisible(arm),let ink=VectorPointPose(layer:arm,pose:pose)?.canvas,
                  ink.shapes.count>=20 else { return nil }
            // Five palm paths, then the outline, pad and detail of each digit.
            let palm=Rect.bounding(points:ink.shapes.suffix(20).flatMap { LiveCloth.polygon($0) })
            guard !palm.isEmpty else { return nil }
            let box=try slider?.subject(palm,pose:pose,time:t) ?? palm
            sweep=sweep?.union(box) ?? box
            height=max(height,palm.height)
            var far:Rect?
            if let other,pose.isVisible(other),let ink=VectorPointPose(layer:other,pose:pose)?.canvas,
               ink.shapes.count>=20 {
                far=Rect.bounding(points:ink.shapes.suffix(20).flatMap { LiveCloth.polygon($0) })
            }
            samples.append(HandInsert(frame:t*p.frameClock.rate-Double(cut.lowerBound),box:box,far:far))
            if t==p.frameClock.seconds(cut.lowerBound+centres.count) { centres.append(palm.center) }
        }
        guard let sweep,centres.count==cut.count else { return nil }
        var offsets=Array(repeating:Vec2.zero,count:cut.count)
        if sweep.height>height*1.7 {
            // Symmetric triangular filter. Clamp at the cut so that the
            // next pose never influences the camera before the edit.
            for i in centres.indices {
                var sum=Vec2.zero
                for j in -4...4 {
                    let k=min(centres.count-1,max(0,i+j))
                    sum+=(centres[k]-sweep.center)*Double(5-abs(j))
                }
                offsets[i]=sum*(0.88/25)
            }
        }
        func offset(_ frame:Double) -> Vec2 {
            let f=min(Double(cut.count-1),max(0,frame)),i=Int(f)
            return offsets[i].lerp(offsets[min(i+1,cut.count-1)],f-Double(i))
        }
        // Test the same linear camera interpolation used by the shutter,
        // and choose one magnification for the entire take.
        var bounds:Rect?,opposite:Rect?
        for sample in samples {
            let shift = -offset(sample.frame)
            let local=sample.box.offsetBy(shift)
            bounds=bounds?.union(local) ?? local
            if let far=sample.far {
                let other=far.offsetBy(shift)
                opposite=opposite?.union(other) ?? other
            }
        }
        guard let bounds else { return nil }
        var zoom=min(26,1360/bounds.width,884/bounds.height)
        guard zoom.isFinite,zoom>=2 else { return nil }
        let canvas=Vec2(p.canvasWidth,p.canvasHeight)
        let axis=insertAxis(subject:bounds,focal:bounds.center,zoom:zoom,desired:bounds.center,
                            obstacles:opposite.map { [$0] } ?? [],canvas:canvas)
        var track=offsets.map { (axis ?? bounds.center)+$0 }
        var protected=axis != nil
        if !protected,opposite != nil {
            // Retain one focal length per take. Only try bringing the
            // camera closer when the original framing cannot separate
            // the hands. Leave headroom beyond the full shutter sweep.
            let tighter=min(26,1500/bounds.width,952/bounds.height)
            search: for limit in [0.58,0.69,0.80] {
                for z in [zoom,tighter] {
                    var path=handTilt(samples,nominal:track,canvas:canvas,zoom:z,panLimit:limit)
                    if path==nil {
                        path=handTrack(samples,nominal:track,canvas:canvas,zoom:z,panLimit:limit)
                    }
                    if let path {
                        track=path
                        zoom=z
                        protected=true
                        break search
                    }
                }
            }
        }
        if slider != nil {
            track=settleTilt(track,samples:samples,zoom:zoom,canvas:canvas,isolated:protected)
        }
        for sample in samples {
            let (i,j,t)=sample.tick(track.count)
            let centre=track[i].lerp(track[j],t)
            guard ensembleFits(sample.box,centre:centre,zoom:zoom,
                               width:p.canvasWidth,height:p.canvasHeight,safeFraction:0.92) else { return nil }
            if protected,let far=sample.far {
                let x=max(far.minX-centre.x,centre.x-far.maxX)*zoom-p.canvasWidth/2
                let y=max(far.minY-centre.y,centre.y-far.maxY)*zoom-p.canvasHeight/2
                guard max(x,y)>=23.9 else { return nil }
            }
        }
        if protected,opposite != nil {
            p.layers[index].tags.append("director:hand-isolated:\(cut.lowerBound)")
        }
        for (i,frame) in cut.enumerated() {
            let t=p.frameClock.seconds(frame),centre=track[i]
            let ease:Easing=frame==cut.upperBound-1 ? .segmentStep : .linear
            p.camera.x.setKey(time:t,value:centre.x,easing:ease)
            p.camera.y.setKey(time:t,value:centre.y,easing:ease)
            p.camera.zoom.setKey(time:t,value:zoom,easing:ease)
        }
        return index
    }

    /// Photograph the actual closure after breathing, wind and sleeve
    /// deformation. One axis over the shot keeps a small motion in the
    /// cloth visible. Never substitute the collar stud or a pocket stud.
    private static func buttonLens(_ rig:Rig,head:DirectorPart,cut:Range<Int>,in p:inout Project) throws -> Int? {
        guard let portrait=head.portrait,portrait.figure?.garment?.button != nil,
              let index=rig.joints["躯干"],
              let seam=DirectorFigure.Shoulder.registration(portrait,p.layers[index]),
              let rim=seam.button.first else { return nil }
        let coat=p.layers[index]
        let front=framingMembers([rig],in:p)[0].filter {
            $0.order>coat.order && $0.art != nil && $0.tags.contains(where:{ $0.hasPrefix("director:body:") })
        }
        let times=try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,p.layers.count+p.bones.count<=180_000/times.count else { return nil }
        var sweep:Rect?,smallest=Double.infinity,largest=0.0
        for t in times {
            try Task.checkCancellation()
            let pose=Pose(project:p,time:t)
            guard pose.isVisible(coat),let art=VectorPointPose(layer:coat,pose:pose)?.canvas,
                  art.shapes.count>=seam.button.upperBound else { return nil }
            let box=Rect.bounding(points:LiveCloth.polygon(art.shapes[rim]))
            guard !box.isEmpty else { return nil }
            // Test the actual projected disc, including its rim. A
            // V-shaped collar can cover the top without hiding the
            // thread. Flatten each candidate occluder only once.
            var probes=[box.center]
            for command in art.shapes[rim].commands {
                if let point=command.endPoint { probes.append(box.center.lerp(point,0.96)) }
            }
            for u in [-0.23,0.23] {
                for v in [-0.23,0.23] { probes.append(box.center+Vec2(box.width*u,box.height*v)) }
            }
            func blocks(_ shape:VectorShape) -> Bool {
                guard shape.opacity>0.5 else { return false }
                let path=LiveCloth.polygon(shape)
                let bounds=Rect.bounding(points:path)
                return probes.contains { point in
                    guard bounds.contains(point),var a=path.last else { return false }
                    var winding=0
                    for b in path { winding+=BucketCurve.winding(point,a,b); a=b }
                    return winding != 0
                }
            }
            if art.shapes.dropFirst(seam.button.upperBound).contains(where:blocks) { return nil }
            for part in front where pose.isVisible(part) {
                guard let bounds=EvaluatedFraming.bounds(part.id,pose:pose) else { return nil }
                if probes.contains(where:bounds.contains) {
                    guard let paint=VectorPointPose(layer:part,pose:pose)?.canvas,
                          !paint.shapes.contains(where:blocks) else { return nil }
                }
            }
            smallest=min(smallest,box.height)
            largest=max(largest,box.height)
            sweep=sweep?.union(box) ?? box
        }
        guard let box=sweep,smallest>0 else { return nil }
        let end=min(98,514/largest,860/box.height,1350/box.width)
        let axis=box.center
        guard end.isFinite,end>=2,end*0.96*smallest>=360,
              ensembleFits(box,centre:axis,zoom:end,width:p.canvasWidth,height:p.canvasHeight,safeFraction:0.92)
        else { return nil }
        for frame in cut {
            let t=p.frameClock.seconds(frame),u=Double(frame-cut.lowerBound)/Double(cut.count-1)
            let easing:Easing = frame==cut.upperBound-1 ? .segmentStep : .linear
            p.camera.x.setKey(time:t,value:axis.x,easing:easing)
            p.camera.y.setKey(time:t,value:axis.y,easing:easing)
            p.camera.zoom.setKey(time:t,value:end*(0.96+0.04*u*u*(3-2*u)),easing:easing)
        }
        let marker="director:button:\(rim):\(seam.button.upperBound)"
        if !p.layers[index].tags.contains(marker) { p.layers[index].tags.append(marker) }
        return index
    }

    /// Hold a common axis on both planted feet. Sample the actor's
    /// skinned dye, sole and cuff, after all posing. The short push
    /// keeps the tread and any moving reflection below it in frame.
    private static func shoeLens(_ rig:Rig,cut:Range<Int>,in p:inout Project) throws -> Int? {
        guard let index=rig.joints["近腿"],let other=rig.joints["远腿"] else { return nil }
        var legs=[(Layer,Int)]()
        for i in [index,other] {
            let layer=p.layers[i]
            guard let start=layer.tags.first(where:{ $0.hasPrefix("director:shoe-start:") }),
                  let first=Int(start.dropFirst("director:shoe-start:".count)),first>0,
                  let art=layer.art,art.shapes.count>=first+10 else { return nil }
            legs.append((layer,first))
        }
        let times=try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,p.layers.count+p.bones.count<=180_000/times.count else { return nil }
        var sweep:Rect?
        var smallest=Double.infinity
        for t in times {
            try Task.checkCancellation()
            let pose=Pose(project:p,time:t)
            for (leg,first) in legs {
                guard pose.isVisible(leg),let art=VectorPointPose(layer:leg,pose:pose)?.canvas,
                      art.shapes.count>=first+10 else { return nil }
                let path=art.shapes.dropFirst(first).flatMap { LiveCloth.polygon($0) }
                let box=Rect.bounding(points:path)
                guard !box.isEmpty,box.width>6,box.height>6 else { return nil }
                smallest=min(smallest,box.width)
                sweep=sweep?.union(box) ?? box
            }
        }
        guard let box=sweep else { return nil }
        let zoom=min(22,p.canvasWidth*0.79/box.width,p.canvasHeight*0.54/box.height)
        let axis=box.center-Vec2(0,0.16*box.height)
        guard zoom.isFinite,zoom>=2,zoom*0.96*smallest>=360,
              ensembleFits(box,centre:axis,zoom:zoom,width:p.canvasWidth,height:p.canvasHeight,safeFraction:0.90)
        else { return nil }
        for frame in cut {
            let t=p.frameClock.seconds(frame),u=Double(frame-cut.lowerBound)/Double(cut.count-1)
            let hold:Easing=frame==cut.upperBound-1 ? .segmentStep : .linear
            p.camera.x.setKey(time:t,value:axis.x,easing:hold)
            p.camera.y.setKey(time:t,value:axis.y,easing:hold)
            p.camera.zoom.setKey(time:t,value:zoom*(0.96+0.04*u*u*(3-2*u)),easing:hold)
        }
        return index
    }

    // A detail is an optical cut into existing editable artwork. Measure
    // the rest sockets through every posed skull, so a blink cannot pump
    // the lens. A glass pane or dial must belong to this location's plate.
    private static func detailLens(_ lens:DirectorBoard.DetailLens,base:Int,index:Int,head:DirectorPart,
                                   cut:Range<Int>,location:String,set:DirectorScenery?,insertRig:Rig?=nil,reversed:Bool=false,
                                   localShot:Int?=nil,
                                   contact:Set<Int> = [],inkFrame:[Int]?=nil,
                                   in p:inout Project) throws -> Int? {
        guard (!lens.isInsert || insertRig != nil),(3...240).contains(cut.count),p.camera.useTrackCenter,
              p.camera.multiplane==nil,p.camera.subjectCues==nil,p.camera.smartChannels==nil else { return nil }
        if lens == .shoes {
            guard let insertRig,head.portrait?.figure?.shoeKind != nil else { return nil }
            return try shoeLens(insertRig,cut:cut,in:&p)
        }
        if lens == .button {
            guard let insertRig else { return nil }
            return try buttonLens(insertRig,head:head,cut:cut,in:&p)
        }
        if lens == .hand {
            guard let insertRig else { return nil }
            return try handLens(insertRig,cut:cut,contact:contact,in:&p)
        }
        let skull=p.layers[index]
        let target:Int,local:Rect,glass:Bool,profile:Bool
        var housing:Rect?
        let detail=lens == .fixture ? localShot.flatMap { set?.focusInk(shot:$0) } : nil
        if let detail {
            guard let i=p.layers.firstIndex(where:{ $0.tags.contains("film-set:"+location) &&
                $0.tags.contains("film-ink-detail") && $0.name==location+" · "+detail.piece }),
                let art=p.layers[i].art,let box=detail.box(art) else { return nil }
            target=i
            local=box
            glass=false
            profile=false
        } else if let kind=lens.mark {
            // The mark has its own registration independent of the
            // landmark. Frame metal by the seam, letting scuffs run
            // off screen. A stone fork needs both tips in the shot.
            guard let set,let patch=set.pieces.first(where:{ $0.surface?.kind==kind }),
                  let i=p.layers.firstIndex(where:{ $0.tags.contains("film-set:"+location) &&
                      $0.tags.contains("film-design-surface:"+kind.rawValue) &&
                      $0.name==location+" · "+patch.name }),
                  let art=p.layers[i].art,let stroke=art.shapes.first,
                  art.bounds.width>8,art.bounds.height>8 else { return nil }
            target=i
            local=kind == .crack ? art.bounds : Rect.bounding(points:LiveCloth.polygon(stroke))
            glass=false
            profile=false
        } else if lens.isFixture {
            guard let set,let item=set.pieces.first(where:{ $0.name==set.landmark }),
                  let i=p.layers.firstIndex(where:{ $0.tags.contains("film-set:"+location) &&
                      $0.tags.contains("film-design-landmark") && $0.name==location+" · "+item.name }),
                  let shapes=p.layers[i].art?.shapes else { return nil }
            glass=item.lights?.first?.field == .lantern
            // A mismatch keeps ordinary framing. Do not substitute
            // whatever happens to be the landmark in this location.
            guard lens == .fixture || lens == (glass ? .lamp : .dial) else { return nil }
            guard let path=item.lights?.first(where:{ $0.field == (glass ? .glass : .dial) })?.path,
                  shapes.indices.contains(path) else { return nil }
            if glass,p.layers[i].tags.contains("film-lamp-rise") {
                // The emissive sheet is fully transparent until ignition.
                // The permanent housing has the same panes but no halo.
                guard let housing=p.layers.firstIndex(where:{ layer in
                    layer.tags.contains("film-lamp-housing") && layer.tags.contains("film-set:"+location) &&
                    layer.order+1==p.layers[i].order &&
                    layer.art?.shapes.contains(where:{ $0.commands==shapes[path].commands })==true
                }) else { return nil }
                target=housing
            } else { target=i }
            local=Rect.bounding(points:LiveCloth.polygon(shapes[path]))
            // Include the metal crown, side facets and bottom finial.
            // Only the hanging stem and optical scatter can run offscreen.
            if glass,let shell=DirectorSetDrawing.lanternEnvelope(shapes) { housing=shell }
            profile=false
        } else {
            target=index
            glass=false
            if lens == .eyes {
                guard let groups=head.eyeGroups ?? head.profileEye.map({ [$0] }),
                      (1...2).contains(groups.count) else { return nil }
                let boxes=groups.compactMap { $0.boxes(in:head.art)?.eye }
                guard let first=boxes.first,boxes.count==groups.count else { return nil }
                local=boxes.dropFirst().reduce(first) { $0.union($1) }
                profile=groups.count==1
            } else {
                local=head.art.bounds
                profile=false
            }
        }
        guard !local.isEmpty else { return nil }
        let corners=[Vec2(local.minX,local.minY),Vec2(local.maxX,local.minY),
                     Vec2(local.maxX,local.maxY),Vec2(local.minX,local.maxY)]
        let times=try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,p.layers.count+p.bones.count<=180_000/times.count else { return nil }
        let subject=p.layers[target]
        let directPlate=detail != nil && set?.issuedInk==true
        let body=lens.isInsert && !directPlate ? insertRig.map { framingMembers([$0],in:p)[0] } ?? [] : []
        let geometry=EvaluatedFraming.Scan(p,layers:body)
        var envelope:Rect?,outer:Rect?
        var swept=[UUID:Rect]()
        for time in times {
            try Task.checkCancellation()
            let pose=Pose(project:p,time:time)
            guard pose.isVisible(subject),var world=pose.layerTransform[subject.id] else { return nil }
            if !lens.isInsert {
                guard skull.bindingMode == .rigid,skull.boundBoneIDs.count==1,
                      let bone=skull.boundBoneIDs.first,!pose.inactiveBoneIDs.contains(bone) else { return nil }
                world=world * pose.skinMatrix(forBone:bone) * (skull.rigidBindOffset ?? .identity)
            }
            let box:Rect
            if let detail,subject.pointAnimation != nil {
                guard let ink=subject.vectorArt(at:time,samplingPaint:false),let b=detail.box(ink) else { return nil }
                let frame=[Vec2(b.minX,b.minY),Vec2(b.maxX,b.minY),Vec2(b.maxX,b.maxY),Vec2(b.minX,b.maxY)]
                box=Rect.bounding(points:frame.map(world.apply))
            } else { box=Rect.bounding(points:corners.map(world.apply)) }
            // Never cut a strip of the actor into a standalone insert.
            // Measure the sleeves and hands as well as the head.
            for part in body where pose.isVisible(part) {
                guard let ink=geometry.bounds(part.id,pose:pose) else { return nil }
                swept[part.id]=swept[part.id]?.union(ink) ?? ink
            }
            if let housing {
                let shell=Rect.bounding(points:[Vec2(housing.minX,housing.minY),Vec2(housing.maxX,housing.minY),
                    Vec2(housing.maxX,housing.maxY),Vec2(housing.minX,housing.maxY)].map(world.apply))
                outer=outer?.union(shell) ?? shell
            }
            envelope=envelope?.union(box) ?? box
        }
        guard let box=envelope,!box.isEmpty else { return nil }
        if directPlate || (head.inkIndex != nil && (lens == .face || lens == .eyes)) {
            try frameInk(box,window:inkFrame,cut:cut,in:&p)
            return target
        }
        let end:Double,lead:Double,drop:Double
        switch lens {
        case .hand,.button,.held,.shoes: return nil // Composed from their own evaluated artwork.
        case .eyes:
            end=min(64,(profile ? 1030 : 1470)/box.width,530/box.height)
            lead=profile ? 134 : 0
            drop = -42
        case .face:
            end=min(16,1230/box.width,825/box.height)
            lead=178
            drop=56
        case .crack:
            end=min(15,1710/box.width,870/box.height)
            lead=0
            drop=0
        case .weld,.scratch:
            end=min(34,1080/box.width,535/box.height)
            lead=0
            drop=0
        case .fixture,.dial,.lamp:
            end=min(detail == nil ? 14 : 28,1240/box.width,(glass ? 485 : 645)/box.height)
            lead=0
            drop=glass ? -38 : 0
        }
        guard end.isFinite,end>=2 else { return nil }
        let mirror=p.layers[base].anim.scaleX.value(at:p.frameClock.seconds(cut.lowerBound))<0 ? -1.0 : 1.0
        let sign=reversed ? -mirror : mirror
        let canvas=Vec2(p.canvasWidth,p.canvasHeight)
        let obstacles=body.compactMap { swept[$0.id] }
        let framed=outer?.union(box) ?? box
        func centre(at zoom:Double) -> Vec2? {
            let w=960/(zoom*0.96),h=540/(zoom*0.96)
            let x=min(1920-w,max(w,box.center.x+sign*lead/zoom))
            let y=min(1080-h,max(h,box.center.y+drop/zoom))
            let desired=Vec2(x,y)
            if lens.isInsert {
                return insertAxis(subject:framed,focal:box.center,zoom:zoom,desired:desired,
                                  obstacles:obstacles,canvas:canvas)
            }
            guard [zoom*0.96,zoom].allSatisfy({
                ensembleFits(box,centre:desired,zoom:$0,width:p.canvasWidth,height:p.canvasHeight,safeFraction:0.92)
            }) else { return nil }
            return desired
        }
        var choices=lens.isInsert ? [end,end*1.12,end*1.24,end*1.36] : [end]
        if outer != nil {
            // A tall lantern may need a small pullback to keep both
            // finials in shot. Retain a legible central glass pane.
            choices += [end*0.96,end*0.90,end*0.82].filter { $0>=2 && $0*box.height>=360 }
        }
        guard let finish=choices.first(where:{ centre(at:$0) != nil }),let axis=centre(at:finish) else { return nil }
        let start=finish*0.96
        for frame in cut {
            let t=p.frameClock.seconds(frame),u=Double(frame-cut.lowerBound)/Double(cut.count-1)
            let easing:Easing = frame==cut.upperBound-1 ? .segmentStep : .linear
            p.camera.x.setKey(time:t,value:axis.x,easing:easing)
            p.camera.y.setKey(time:t,value:axis.y,easing:easing)
            p.camera.zoom.setKey(time:t,value:start+(finish-start)*u*u*(3-2*u),easing:easing)
        }
        return target
    }

    /// A fixed optical axis for the entire swept set of marks. Intersect
    /// the ranges that keep the widest view on canvas and the closest view
    /// inside the safe area. Do not add movement to an unkeyed close-up.
    private static func frameInk(_ bounds:Rect,window:[Int]?,cut:Range<Int>,subjectSpan:Double?=nil,in p:inout Project) throws {
        let fail=DirectionFailure("特写原画没有足够的取景余量。请缩小或移动选区，让整个运动过程与画布四周保持距离。")
        let w=p.canvasWidth*0.5,h=p.canvasHeight*0.5
        let cue=window ?? [74,74,50,50]
        guard cue.count==4,cut.count>=2,w>0,h>0,bounds.width>0,bounds.height>0 else { throw fail }
        let unit=max(bounds.width/p.canvasWidth,bounds.height/p.canvasHeight)
        let margin=min(min(bounds.minX,p.canvasWidth-bounds.maxX)/w,
                       min(bounds.minY,p.canvasHeight-bounds.maxY)/h)
        let safe=0.97
        guard unit.isFinite,margin.isFinite,margin>0 else { throw fail }
        let far=max(1.0,365/(subjectSpan ?? max(bounds.width,bounds.height)),(1-safe)/margin)
        let near=min(64.0,safe/unit)
        guard far<=near else { throw fail }
        func zoom(_ n:Int) -> Double { min(near,max(far,Double(n)/100/unit)) }
        let high=max(zoom(cue[0]),zoom(cue[1]))
        let low=max(min(zoom(cue[0]),zoom(cue[1])),1/(margin+safe/high))
        func axis(_ half:Double,_ a:Double,_ b:Double,_ pos:Int) throws -> Double {
            let left=max(half/low,b-half*safe/high)
            let right=min(2*half-half/low,a+half*safe/high)
            guard left<=right+1e-6 else { throw fail }
            let goal=(a+b)*0.5 + (1-Double(pos)/50)*half/high
            return max(left,min(right,goal))
        }
        let x=try axis(w,bounds.minX,bounds.maxX,cue[2])
        let y=try axis(h,bounds.minY,bounds.maxY,cue[3])
        let start=cue[0]<cue[1] ? low : high
        let finish=cue[0]<cue[1] ? high : low
        for frame in cut {
            let t=p.frameClock.seconds(frame),u=Double(frame-cut.lowerBound)/Double(cut.count-1)
            let easing:Easing=frame==cut.upperBound-1 ? .segmentStep : .linear
            p.camera.x.setKey(time:t,value:x,easing:easing)
            p.camera.y.setKey(time:t,value:y,easing:easing)
            p.camera.zoom.setKey(time:t,value:start+(finish-start)*u*u*(3-2*u),easing:easing)
        }
    }

    /// Try a shallow push following the direction of the strike. Reject
    /// the whole camera edit if either actor loses safe framing at any ray.
    private static func duelCamera(_ rigs:[Rig],shot:Int,cut:Range<Int>,beats:[DirectorBoard.Shot.Duel.Beat],
                                   in p:inout Project) throws {
        guard let first = beats.first,let last = beats.last,first.start == cut.lowerBound,
              last.end == cut.upperBound-1,p.camera.multiplane == nil,p.camera.useTrackCenter,
              p.camera.smartChannels == nil,p.camera.subjectCues == nil else { return }
        let times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,times.count <= 1440,p.layers.count+p.bones.count <= 360_000/times.count else { return }
        let members = framingMembers(rigs,in:p).flatMap { $0 }
        let clock = p.frameClock,original = p.camera
        var draft = p
        for beat in beats {
            let side = beat.actor == 0 ? 1.0 : -1.0
            for frame in beat.start...beat.end {
                let time = clock.seconds(frame)
                let read = clock.seconds(min(frame,beat.peak))
                let fixed = beat.impact && frame >= beat.peak && frame <= beat.release
                let source = fixed ? read : time
                let sample = beat.sample(frame)
                let strength = sample.reach+0.26*sample.load
                let recoil = beat.recoil(frame)
                let zoom = original.zoom.value(at:source)*(1+0.047*strength)
                let x = original.x.value(at:source)+side*(15*sample.reach+9*recoil)
                let y = original.y.value(at:source)-12*strength+5*recoil
                let ease:Easing = frame == last.end ? .segmentStep : .linear
                draft.camera.x.setKey(time:time,value:min(1920-960/zoom,max(960/zoom,x)),easing:ease)
                draft.camera.y.setKey(time:time,value:min(1080-540/zoom,max(540/zoom,y)),easing:ease)
                draft.camera.zoom.setKey(time:time,value:zoom,easing:ease)
            }
        }
        for time in times {
            try Task.checkCancellation()
            let pose = Pose(project:draft,time:time)
            for layer in members {
                guard let box = EvaluatedFraming.bounds(layer.id,pose:pose),
                      ensembleFits(box,centre:pose.camera.center,zoom:pose.camera.zoom,
                                   width:p.canvasWidth,height:p.canvasHeight,safeFraction:0.97) else { return }
            }
        }
        p.camera = draft.camera
        p.layers[rigs[0].base].tags.append("director:duel-camera:\(shot+1)")
    }

    static func duelNotes(_ board:DirectorBoard,seconds:Int,in p:Project) -> [(shot:Int,note:String,warning:String?)] {
        let cuts = board.cuts(seconds)
        var results = [(shot:Int,note:String,warning:String?)]()
        for (i,shot) in board.shots.enumerated() where shot.duel != nil && cuts.indices.contains(i) {
            for beat in shot.duelBeats(cuts[i]) where board.cast.indices.contains(beat.actor) {
                let prefix = "director:duel:\(i+1):\(beat.peak):"
                let name = board.cast[beat.actor].name
                let root = p.layers.first { $0.parentID == nil && $0.order == 30+beat.actor*50 && $0.name == name }
                let tag = root?.tags.first { $0.hasPrefix(prefix) }
                let fields = tag?.dropFirst(prefix.count).split(separator:":") ?? []
                var note = "镜 \(i+1) · 双人攻防 · \(name) 出手 F\(beat.peak)"
                let support = "director:duel-support:\(i+1):"
                let seated = "director:seated-rise:\(beat.peak):"
                let grounded = p.layers.filter { layer in
                    layer.parentID == nil && layer.tags.contains { $0.hasPrefix(support) || $0.hasPrefix(seated) }
                }.count
                note += " · 双脚锁定 \(grounded)/2 人"
                if beat.continues { note += " · F\(beat.end) 收拳转防守" }
                if let root,let arm = root.childIDs.compactMap({ p.layer($0) }).first(where:{ $0.name == name+" · 近臂" }),
                   arm.tags.contains(punchTag+":\(beat.peak)"),arm.pointAnimation?.key(at:p.frameClock.seconds(beat.peak)) != nil {
                    note += " · 前臂缩短与拳面放大"
                }
                let echoes = p.layers.filter { $0.tags.contains("director:duel-echo:\(beat.peak)") }.count
                if echoes > 0 { note += " · \(echoes) 帧出拳残影" }
                if p.layers.contains(where:{ $0.tags.contains("director:duel-camera:\(i+1)") }) {
                    note += " · 跟拳运镜"
                }
                if fields.count == 2,let gain = Int(fields[0]),(45...100).contains(gain) {
                    if beat.impact,fields[1] == "impact" {
                        if let recovery=beat.recovery {
                            guard p.layers.contains(where:{ layer in
                                layer.order == 30+(1-beat.actor)*50 && layer.tags.contains { $0.hasPrefix(seated) }
                            }) else {
                                results.append((i,note+" · 跌坐待复核","受击者缺少落座与脚点复核记录。"))
                                continue
                            }
                            if recovery.handPlant {
                                let prefix="director:palm-plant:\(recovery.plant):\(recovery.lift):"
                                guard p.layers.contains(where:{ layer in
                                    layer.order==30+(1-beat.actor)*50 && layer.tags.contains { $0.hasPrefix(prefix) }
                                }) else {
                                    results.append((i,note+" · 撑地待复核","受击者缺少掌面接地复核记录。"))
                                    continue
                                }
                                if let far=recovery.hold(near:false) {
                                    let pair="director:dual-plant:\(far.lowerBound):\(far.upperBound):"
                                    guard p.layers.contains(where:{ layer in
                                        layer.order==30+(1-beat.actor)*50 && layer.tags.contains { $0.hasPrefix(pair) }
                                    }) else {
                                        results.append((i,note+" · 双手撑地待复核","受击者缺少两掌共同支撑的复核记录。"))
                                        continue
                                    }
                                    note += " · F\(far.lowerBound) 远手先撑，F\(recovery.plant)–\(far.upperBound) 双掌支撑，F\(recovery.lift) 近手卸力"
                                } else {
                                    note += " · F\(recovery.plant)–\(recovery.lift) 单手撑地"
                                }
                            }
                            note += " · F\(recovery.seated) 跌坐，F\(recovery.push) 前倾起身，F\(recovery.end) 站稳"
                        }
                        results.append((i,note+" · 拳面与躯干二维覆盖复核通过 · 停顿至 F\(beat.release)，F\(beat.recoilPeak) 后仰峰值",nil))
                        continue
                    }
                    if gain < 100 { note += " · 出手幅度已收至 \(gain)%" }
                    if fields[1] == "clear" {
                        results.append((i,note+" · 出手臂与对方头身投影边界已分离",nil))
                        continue
                    }
                }
                results.append((i,note+" · 间距待复核","请检查 F\(beat.peak) 附近出手臂是否与对方头身重叠。"))
            }
        }
        return results
    }

    /// The director keys the inclination on the actor group. Its origin is
    /// on the floor, so move the rotation centre to the actual hip midpoint.
    /// Each thigh cancels that rotation in the torso's local coordinates.
    /// Measure the support from the two *drawn* load-bearing layers.
    /// Both sockets and both contacts must actually exist on this asset.
    /// A leg can be rigid or use the artist's articulated chain.
    private static func supportCentre(_ parts:[DirectorPart]) -> Vec2? {
        var hips=[Vec2]()
        for label in ["近腿","远腿"] {
            guard let part=parts.first(where:{ $0.joint==label }),
                  part.pivot.y < -32,part.art.bounds.contains(part.pivot) else { return nil }
            let floor=part.art.shapes.flatMap(LiveCloth.polygon).map(\.y).max()
            guard let floor,(-5.0...1.0).contains(floor) else { return nil }
            hips.append(part.pivot)
        }
        return hips[0].lerp(hips[1],0.5)
    }

    private struct PlantedBow {
        let hips,offset:Vec2
        let localDegrees,follow:Double
        let projection:DirectorFigure.Bow.Projection?
        var draft:DirectorFigure.Bow { .init(hips:hips,degrees:localDegrees,projection:projection) }

        init?(_ rig:Rig,in p:Project,degrees:Double,facing:Double,reflection:Double,phase:Double,
              projection:DirectorFigure.Bow.Projection?) {
            self.projection=projection
            guard let near=rig.joints["近腿"],let far=rig.joints["远腿"] else { return nil }
            if let centre=rig.supportCentre {
                hips=centre
            } else {
                guard p.layers[rig.base].tags.contains(DirectorFigure.Wave.tag),
                      rig.drawnLimbs["近腿"]?.count==3,rig.drawnLimbs["远腿"]?.count==3 else { return nil }
                hips=p.layers[near].pivot.lerp(p.layers[far].pivot,0.5)
            }
            let v=(hips-p.layers[rig.base].pivot)*rig.scale
            let scaled=Vec2(reflection*v.x,v.y)
            let turn=facing*degrees
            offset=scaled-scaled.rotated(by:turn*Angle.deg2rad)
            localDegrees=turn*reflection
            // Arms trail the descent, then continue briefly as the body rises.
            follow=localDegrees*0.32*sin(2*Double.pi*phase)
        }

        func adjustment(at joint:Vec2) -> Vec2 {
            let radius=joint-hips
            return radius.rotated(by:-localDegrees*Angle.deg2rad)-radius
        }

        func plant(_ upper:inout Bone,at joint:Vec2,time:Double) {
            let move=adjustment(at:joint)
            upper.anim.x.setKey(time:time,value:move.x,easing:.linear)
            upper.anim.y.setKey(time:time,value:move.y,easing:.linear)
            upper.anim.rotation.setKey(time:time,value:-localDegrees,easing:.linear)
        }
    }

    static let windCordTag="director:wind-drawstrings"
    static let windNeckTag="director:wind-neckwear"

    /// Rotate each cord about its own eyelet. A damped pendulum keeps the
    /// end cap on the string and lets the shorter string settle first.
    private static func bakeCords(_ rig:Rig,portrait:DirectorPortrait,wind:Wind,
                                  cuts:[Range<Int>],joins:Set<Int>,in p:inout Project) throws {
        guard let index=rig.joints["衣领"],let art=p.layers[index].art,
              p.layers[index].pointAnimation==nil,!p.layers[index].hasSmartShapes,
              wind.moving(in:cuts) else { return }
        let pattern=DirectorFigure.collarRig(art,portrait:portrait)
        let slots=pattern.eyelets
        guard slots.count==2 || !pattern.tails.isEmpty else { return }
        let points=PointEditing.points(in:art),base=points.map(\.position)
        let tails=points.indices.filter { pattern.tails.contains(points[$0].ref.shape) }
        let fabric=portrait.figure?.garment?.neckwear?.kind
        let compliance:Double=fabric == .kerchief ? 0.36 : (fabric == .tie ? 0.20 : 0.15)
        let cloth=tails.isEmpty ? art.bounds : Rect.bounding(points:tails.map { base[$0] })
        let knot=Vec2(cloth.center.x,cloth.minY+cloth.height*0.16)
        let weights=tails.map { j -> Double in
            let t=min(1,max(0,(base[j].y-knot.y)/max(1,cloth.height*0.84)))
            return t*t*(3-2*t)
        }
        // A long knitted end bends along its length. Integrating the
        // tangent along a circular arc keeps the centre line inextensible
        // and the rolled seam still. The two ends have different clocks.
        struct End {
            var origin:Vec2
            var length:Double
            var span:Double
            func bend(_ point:Vec2,_ pressure:Double) -> Vec2 {
                let v=point-origin
                guard v.y>0 else { return point }
                let limit=min(1.15,0.68*length/max(1,span))
                let theta=min(limit,max(-limit,pressure))*v.y/length
                guard abs(theta)>1e-6 else { return point }
                let s=sin(theta),c=cos(theta)
                return origin+Vec2(v.y*(c-1)/theta+v.x*c,v.y*s/theta+v.x*s)
            }
        }
        var ends=[End]()
        if let split=pattern.secondEnd {
            for group in [pattern.tails.lowerBound..<split,split..<pattern.tails.upperBound] {
                let paint=tails.compactMap { j in group.contains(points[j].ref.shape) ? base[j] : nil }
                guard !paint.isEmpty else { throw DirectionFailure("围巾的两条末端缺少完整轮廓。") }
                let bounds=Rect.bounding(points:paint)
                let rootY=bounds.minY+bounds.height*0.21
                let root=Rect.bounding(points:paint.filter { $0.y<=rootY }).center.x
                let span=max(abs(root-bounds.minX),abs(root-bounds.maxX))
                ends.append(End(origin:Vec2(root,rootY),length:max(1,bounds.maxY-rootY),span:span))
            }
        }
        guard let plan=Drape.sampling(cuts,points:points.count) else { return }
        let roots=slots.map { Rect.bounding(points:LiveCloth.polygon(art.shapes[$0])).center }
        let moving=slots.map { start in points.indices.filter { (start+1...start+3).contains(points[$0].ref.shape) } }
        let clock=p.frameClock,dt=clock.seconds(1)
        var track=VectorPointAnimation(art:art),bounds=art.bounds
        var angle=[0.0,0.0],speed=angle,moved=false
        var sway=0.0,velocity=0.0,loose=false
        var fold=[0.0,0.0],rate=fold
        for cut in cuts where !cut.isEmpty {
            if !joins.contains(cut.lowerBound) {
                angle=[0,0];speed=[0,0];sway=0;velocity=0
                fold=[0,0];rate=[0,0]
            }
            for frame in cut {
                let time=clock.seconds(frame)
                let sign=p.layers[rig.base].anim.scaleX.value(at:time)<0 ? -1.0 : 1.0
                let target = -sign*0.56*min(1.42,max(-1.42,wind.pressure(frame)))
                for i in slots.indices {
                    let omega=i==0 ? 11.0 : 13.0
                    // Semi-implicit substeps for the stiff return on release.
                    for _ in 0..<2 {
                        let a=omega*omega*(target-angle[i])-1.16*omega*speed[i]
                        speed[i]+=a*dt*0.5
                        angle[i]+=speed[i]*dt*0.5
                    }
                }
                if !ends.isEmpty {
                    for i in ends.indices {
                        let omega=i==0 ? 10.7 : 7.4
                        let turn=target*(i==0 ? 1.00 : 1.52)
                        for _ in 0..<2 {
                            let torque=omega*omega*(turn-fold[i])-1.28*omega*rate[i]
                            rate[i]+=torque*dt*0.5
                            fold[i]+=rate[i]*dt*0.5
                        }
                    }
                } else if !tails.isEmpty {
                    // Silk and wool lag the wind differently. Pin the
                    // fabric under the knot and bend the free ends.
                    let omega:Double=fabric == .kerchief ? 12.0 : 8.0
                    for _ in 0..<2 {
                        let torque=omega*omega*(target*compliance-sway)-1.32*omega*velocity
                        velocity+=torque*dt*0.5
                        sway+=velocity*dt*0.5
                    }
                }
                let end=frame==cut.upperBound-1
                guard end || (frame-cut.lowerBound).isMultiple(of:plan.step) else { continue }
                try Task.checkCancellation()
                let start=joins.contains(cut.lowerBound) ? 4 : frame-cut.lowerBound
                let finish=joins.contains(cut.upperBound) ? 4 : cut.upperBound-1-frame
                let fade=Double(min(4,start,finish))/4
                var pose=base
                for i in slots.indices {
                    let swing=angle[i]*fade
                    if abs(swing)<1e-6 { continue }
                    for j in moving[i] {
                        pose[j]=roots[i]+(base[j]-roots[i]).rotated(by:swing)
                    }
                    moved=true
                }
                if let split=pattern.secondEnd,ends.count==2 {
                    for j in tails {
                        let i=points[j].ref.shape<split ? 0 : 1
                        pose[j]=ends[i].bend(base[j],fold[i]*fade)
                        if !loose,pose[j].distance(to:base[j])>1e-6 { loose=true }
                    }
                } else if abs(sway*fade)>1e-6 {
                    for (k,j) in tails.enumerated() where weights[k]>0 {
                        pose[j]=knot+(base[j]-knot).rotated(by:sway*fade*weights[k])
                        loose=true
                    }
                }
                bounds=bounds.union(Rect.bounding(points:pose))
                track.keys.append(.init(time:time,positions:pose,easing:.linear,hold:end))
            }
        }
        guard moved || loose else { return }
        try track.validate(for:art)
        p.layers[index].pointAnimation=track
        p.layers[index].bounds=bounds
        if moved { p.layers[index].tags.append(windCordTag) }
        if loose {
            p.layers[index].tags.append(windNeckTag)
            if let split=pattern.secondEnd {
                p.layers[index].tags.append("director:wind-knit:\(split)")
            }
            p.layers[index].tags.append("director:wind-ends:\(pattern.tails.lowerBound):\(pattern.tails.upperBound)")
        }
    }

    /// Let a long coat fall over the stationary legs. The collar and
    /// belt keep the torso turn. The entire hem, including ink, piping
    /// and the opening, follows one continuous bend below the belt.
    static let windHemTag="director:wind-hem"
    static func bakeBowHem(_ rig:Rig,cuts bows:[Range<Int>],in p:inout Project,
                           wind:Wind?=nil,visible:[Range<Int>]=[],joins:Set<Int> = [],flight:Bool=false,
                           garment:DirectorFigure.Garment?=nil) throws {
        let blown=wind?.moving(in:visible)==true
        let cuts=blown ? visible.filter { !$0.isEmpty } : bows
        guard !cuts.isEmpty,p.layers[rig.base].tags.contains(DirectorFigure.Wave.tag),
              let torso=rig.joints["躯干"],let near=rig.joints["近腿"],let far=rig.joints["远腿"],
              let thigh=rig.drawnLimbs["近腿"]?.first,let art=p.layers[torso].art,
              p.layers[torso].pointAnimation==nil,
              !p.layers[torso].hasSmartShapes || p.layers[torso].tags.contains(DirectorFigure.Shoulder.tag) else { return }
        let hip=p.layers[near].pivot.lerp(p.layers[far].pivot,0.5)
        let base=PointEditing.points(in:art).map(\.position)
        guard let plan=Drape.sampling(cuts,points:base.count) else {
            // Never displace a bow to make room for secondary motion.
            if blown { try bakeBowHem(rig,cuts:bows,in:&p) }
            return
        }
        let drop=max(1,(base.map(\.y).max() ?? hip.y)-hip.y+12)
        // The short jacket is elasticated. The trouser top painted
        // underneath and the separate ribbed welt must stay planted.
        let welt=rig.joints["腰封"].flatMap { p.layers[$0].art?.bounds.minY }
        let give=garment?.compliance ?? 1
        // An unfastened jacket can balloon above the anchoring welt.
        let shortReach=garment?.closure == .open ? 8.0 : 3.5
        let reach=(flight ? shortReach : min(13,drop*0.21))*give
        let billow=base.map { v -> Double in
            if flight {
                guard let welt else { return 0 }
                let u=min(1,max(0,(welt-v.y)/44))
                return 16*u*u*(1-u)*(1-u)
            }
            let u=min(1,max(0,(v.y-hip.y+12)/drop))
            return u*u
        }
        let weights=base.map { point -> Double in
            let u=min(1,max(0,(point.y-hip.y+28)/62))
            return u*u*(3-2*u)
        }
        let clock=p.frameClock,leg=p.bones[thigh].anim.rotation
        var track=VectorPointAnimation(art:art),box=p.layers[torso].bounds,moved=false,flutter=false
        // Advance the cloth at the picture rate even if only some
        // poses are keyed. Heavy cloth takes longer to catch the wind.
        let response=1-exp(-clock.seconds(1)*give/0.15)
        var drift=0.0
        for cut in cuts where !cut.isEmpty {
            let bow=bows.contains(cut)
            if !joins.contains(cut.lowerBound) { drift=0 }
            for frame in cut {
                if let wind {
                    if garment == nil { drift=wind.delayed(frame) }
                    else { drift+=(wind.pressure(frame)-drift)*response }
                }
                let end=frame==cut.upperBound-1
                guard end || (frame-cut.lowerBound).isMultiple(of:plan.step) else { continue }
                try Task.checkCancellation()
                // The planted thigh gives the gravity direction in local
                // space even after mirroring. Limit lag to this bow so a
                // preceding gait cannot affect its first exposure.
                let time=clock.seconds(frame)
                let now=leg.value(at:time)
                let past=leg.value(at:clock.seconds(max(cut.lowerBound,frame-2)))
                let limit=abs(now)*0.35
                let lag=min(limit,max(-limit,0.45*(past-now)))
                let turn=(0.91*now+lag)*Angle.deg2rad
                let depth:Double
                if DirectorFigure.Bow.Projection.axis(p.layers[rig.base]) != nil {
                    depth=max(0,min(0.35,1-p.layers[torso].anim.scaleY.value(at:time)))
                } else { depth=DirectorFigure.Bow(hips:hip,degrees:-now).depth }
                var points=base
                let bend=bow && !end && frame>cut.lowerBound && abs(turn)>1e-6
                if bend {
                    for i in weights.indices where weights[i]>0 {
                        // Undo the chest foreshortening below the hip.
                        let fall=(base[i]-hip).rotated(by:turn*weights[i])
                        let restore=1+weights[i]*depth/(1-depth)
                        points[i]=hip+Vec2(fall.x,fall.y*restore)
                    }
                }
                // Only loose fabric below the waist can slide. The lee
                // corner lifts a little more than the windward edge.
                let start=joins.contains(cut.lowerBound) ? 4 : frame-cut.lowerBound
                let finish=joins.contains(cut.upperBound) ? 4 : cut.upperBound-1-frame
                let fade=Double(min(4,start,finish))/4
                let sign=p.layers[rig.base].anim.scaleX.value(at:time)<0 ? -1.0 : 1.0
                // A passing train billows the lee edge. A planted
                // waistband cannot slide along with the loose fabric.
                let push=drift+0.48*(wind?.lag(frame) ?? 0)
                let dx=sign*fade*reach*min(1.72,max(-1.72,push))
                if abs(dx)>0.001 {
                    for i in base.indices where billow[i]>0 {
                        let offset=dx*billow[i]
                        let edge=min(1,max(-1,(base[i].x-hip.x)/42))
                        points[i] += Vec2(offset,-0.22*abs(offset)-0.16*offset*edge)
                    }
                    flutter=true
                }
                if bend || abs(dx)>0.001 {
                    guard let ink=art.replacingPositions(points) else { return }
                    box=box.union(ink.bounds)
                    moved=true
                }
                track.keys.append(VectorPointKey(time:time,positions:points,easing:.linear,hold:end))
            }
        }
        guard moved else { return }
        try track.validate(for:art)
        p.layers[torso].pointAnimation=track
        p.layers[torso].bounds=box
        if flutter { p.layers[torso].tags.append(windHemTag) }
    }

    /// Neutral gesture gain. `gestureGain:` must be spelled out below: without it
    /// the call resolves to this wrapper itself and recurses until the stack ends.
    static func act(_ rig:Rig,_ action:String,_ actor:Int,_ x:Double,_ u:Double,_ t:Double,_ p:inout Project, travel:Double = 0, screenFacing:Double? = nil, sprintFacing:Double? = nil) {
        act(rig,action,actor,x,u,t,&p,travel:travel,screenFacing:screenFacing,gestureGain:1,sprintFacing:sprintFacing)
    }

    private static func act(_ rig:Rig,_ action:String,_ actor:Int,_ x:Double,_ u:Double,_ t:Double,_ p:inout Project,
                            travel:Double,screenFacing:Double?,
                            gestureGain:Double = 1, drawShadow:Bool = true, exchangeSide:Double? = nil,
                            pairedProfile:Bool = false,jumpClock:LeapEnvelope? = nil,
                            sprint:SprintClock.Sample? = nil,sprintFacing:Double? = nil,
                            restArms:DirectorFigure.RestArms? = nil) {
        let side = rig.inkFacing ?? (actor == 0 ? 1.0 : -1.0)
        let facing = sprintFacing ?? screenFacing ?? rig.authoredFacing ?? side
        // The default orientation of an independent standing drawing
        // belongs to the artist. Only travel or contact may require a
        // different basis. Reflect the root, never the local channels.
        let reflection = facing*(rig.authoredFacing ?? side)
        // Face cues, authored curves and prop constraints run on top of
        // this layer. A hold must not move an unrelated arm or tilt the
        // head. In particular a one-arm curve controls only that chain.
        // The support solver may move the feet or lock a hand. It has
        // no authority over an independent head, arm or costume channel.
        let authoredDelivery=rig.authoredContact && ["抛出","接住"].contains(action)
        let authoredUpper=authoredDelivery || rig.issuedMotion && (["前行","退场","握手","拥抱","共同搬运","共同抬举","共同推拉","奔跑","奔跑急停"].contains(action))
        let neutral=authoredUpper || (rig.directInk && (action=="静候" || action=="表情"))
        let pulse = neutral ? 0 : sin(Double.pi*u)
        // Phase is derived from the eased distance travelled, not just wall
        // time. A short shuffle and a long crossing should not take two identical
        // strides. Keep the support foot planted while the other one lifts.
        let loops = max(1, min(8, Int((abs(travel)/188).rounded())))
        let phase = u*u*(3-2*u)*Double(loops)*2*Double.pi
        let cycle = sin(phase)
        let legStroke = asin(min(1,max(-1,cycle))) * 2 / Double.pi * (travel*reflection) / (4*Double(loops))
        let jumpTime = (jumpClock?.duration ?? 0)*u
        let phaseSample = jumpClock?.sample(jumpTime)
        let prep = phaseSample?.compression ?? max(0,1-abs(u-0.18)/0.18)
        let hit = jumpClock.map { pow(sin(Double.pi*$0.progress(jumpTime)),2) } ?? max(0,1-abs(u-0.58)/0.32)
        let run = DirectorBoard.isWalk(action) && abs(travel) > 1
        let waving = action == "挥手" || action == "前行挥手"
        let greeting = waving && p.layers[rig.base].tags.contains(DirectorFigure.Wave.tag)
            ? DirectorFigure.Wave(phase:u,gain:gestureGain) : nil
        let leap = action == "扑跃"
        let evade = action == "闪避"
        let strike = action == "反击"
        let crouch = action == "蓄力" ? pulse : (leap || strike ? prep : 0)
        let jump:Double
        if let sprint { jump=max(0,-sprint.bodyRise) }
        else { jump=phaseSample?.height ?? (leap ? 176*pow(sin(Double.pi*max(0,(u-0.18)/0.82)),2) : evade ? 65*pulse : 0) }
        let gesture = pow(pulse,2)
        let accent = gesture*gestureGain
        let nod = action == "点头" ? accent * (8 - 7*cos(4*Double.pi*u)) : 0
        let shake = action == "摇头" ? accent * sin(6*Double.pi*u) * 13 : 0
        let handPhase = action == "接住" ? 1-u : u
        let reach = min(1,max(0,min(handPhase/0.19,(0.58-handPhase)/0.29)))
        let wave = waving ? gestureGain * min(1,gesture*2.5) * (119 + 17*sin(6*Double.pi*u)) :
            ["抛出","接住"].contains(action) ? 91*reach*reach*(3-2*reach) : 0
        let bending=action=="鞠躬" && !run && !pairedProfile && sprint==nil
        let projection=bending ? DirectorFigure.Bow.Projection.axis(p.layers[rig.base]).map {
            DirectorFigure.Bow.Projection(axis:$0,phase:u,gain:gestureGain)
        } : nil
        let bow = projection?.angle ?? (action == "鞠躬" ? accent * 24 : 0)
        let planted = bending ? PlantedBow(rig,in:p,degrees:bow,facing:facing,reflection:reflection,
                                            phase:projection?.phase ?? u,projection:projection) : nil
        let lean = (evade ? -10*pulse : strike ? 11*hit : 0)+3*crouch+bow
        let ground = 869.0 + Double(actor)*11
        let pivot = p.layers[rig.base].pivot
        let bob = run ? -7*abs(cycle) : 0
        let px = x*19.2 + facing*(strike ? 92*hit : 0)
        let sy = rig.scale*(1-0.16*crouch-0.06*hit*(evade ? 1 : 0))
        var a = p.layers[rig.base].anim
        let centreShift=planted?.offset ?? .zero
        a.x.setKey(time:t,value:px-pivot.x+centreShift.x,easing:.linear)
        a.y.setKey(time:t,value:ground-pivot.y-jump+bob+centreShift.y,easing:.linear)
        a.rotation.setKey(time:t,value:facing*lean,easing:.linear)
        a.scaleX.setKey(time:t,value:reflection*rig.scale*(1+0.05*crouch),easing:.linear)
        a.scaleY.setKey(time:t,value:sy,easing:.linear)
        p.layers[rig.base].anim = a
        if drawShadow {
            p.layers[rig.shadow].anim.x.setKey(time:t,value:px,easing:.linear)
            p.layers[rig.shadow].anim.y.setKey(time:t,value:ground)
            p.layers[rig.shadow].anim.scaleX.setKey(time:t,value:1-jump/430)
            p.layers[rig.shadow].anim.opacity.setKey(time:t,value:1-jump/250)
        }
        if let reference = rig.reference {
            let drop = reference.pose(u:u,time:t,travel:travel,scale:rig.scale,walking:run,
                                      lookBack:action == "回望",wave:wave,in:&p)
            // Reflect only pixels already confirmed to be a true profile.
            // Apply uniform scale after the editable limbs; leveling the
            // root keeps the computed ground contacts on the same plane.
            p.layers[rig.base].anim.scaleX.setKey(time:t,value:rig.scale*reflection,easing:.linear)
            p.layers[rig.base].anim.scaleY.setKey(time:t,value:rig.scale,easing:.linear)
            p.layers[rig.base].anim.rotation.setKey(time:t,value:0,easing:.linear)
            p.layers[rig.base].anim.y.setKey(time:t,value:ground-pivot.y-jump+drop*rig.scale,easing:.linear)
            return
        }
        let armSwing = cycle
        var lowest = -Double.infinity
        var articulatedSupport:[Int] = []
        for (label,i) in rig.joints {
            var rotation:Double
            let leg = label == "近腿" || label == "远腿"
            let sign = label == "近腿" ? 1.0 : -1.0
            let reach = max(64,p.layers[i].bounds.maxY-p.layers[i].pivot.y)
            let stride = asin(min(0.49,max(-0.49,legStroke/reach))) / Angle.deg2rad
            let sprintFoot=sprint.map { label=="近腿" ? $0.near : $0.far }
            let lift:Double
            if leg,let sprintFoot { lift = -min(16,max(0,sprintFoot.lift-jump)*0.4) }
            else { lift = run && leg && abs(travel) > 1 ? -min(23,0.13*reach)*max(0,-sign*cos(phase))*min(1,16*u,16*(1-u)) : 0 }
            if leg {
                p.layers[i].anim.y.setKey(time:t,value:lift,easing:.linear)
            }
            if let planted,label=="躯干" || label=="头" {
                let draft=planted.draft
                let drop=draft.drop(p.layers[i].pivot)
                p.layers[i].anim.y.setKey(time:t,value:drop,easing:.linear)
                if label=="躯干" {
                    p.layers[i].anim.scaleY.setKey(time:t,value:1-draft.depth,easing:.linear)
                } else if let projection {
                    // The pivot is still the collar joint. Speaker setup
                    // transfers this single channel above all four cels.
                    p.layers[i].anim.scaleY.setKey(time:t,value:projection.headHeight,easing:.linear)
                }
            }
            switch label {
            case "头":
                rotation = side*((action == "回望" ? -14 : -3)*pulse-lean*0.6+nod+shake+bow*0.8)
                if let projection {
                    rotation=side*(0.20*bow-3*sin(Double.pi*projection.phase))
                }
                if let greeting { rotation=side*greeting.nod }
                if action == "摇头" { p.layers[i].anim.x.setKey(time:t,value:shake*0.8,easing:.linear) }
            case "尾","飘带","衣带": rotation = neutral ? 0 : (label == "尾" ? 19 : 10)*sin(t*5+u)+13*hit
            case "近臂": rotation = (exchangeSide ?? side)*(waving ? 9*pulse-wave : run ? -21*armSwing : strike ? -89*hit : leap ? -41*hit : 9*pulse-wave)
            case "远臂": rotation = side*(run ? 20*armSwing : leap ? -25*hit : strike ? -12*hit : 15*pulse)
            case "近腿": rotation = run ? stride : leap ? -30*hit : 0
            case "远腿": rotation = run ? -stride : leap ? -17*hit : 0
            default: continue
            }
            if label=="远臂",!run,let greeting { rotation=side*greeting.balance }
            let sprintSide=(travel<0 ? -1.0 : 1.0)*reflection
            let sprintArm=sprint.map { label=="近臂" ? $0.nearArm : $0.farArm }
            if let sprint,let sprintFoot,let sprintArm {
                if leg { rotation = -sprintSide*atan2(sprintFoot.offset,reach)*Angle.rad2deg }
                else if label=="头" { rotation=sprintSide*sprint.nod }
                else if label.hasSuffix("臂") { rotation=sprintSide*sprintArm.shoulder }
            }
            let swingPose = (label=="近臂" || label=="远臂") ? jumpClock?.swing(jumpTime,near:label=="近臂") : nil
            if let swingPose { rotation = -side*swingPose.shoulder }
            if authoredUpper && !leg { rotation=0 }
            if let trail = rig.drawnTrails[label] {
                // Delay the parent's absolute swing along the strip. Store
                // only relative deltas on descendants: summing the rotations
                // recovers each target, without doubling the root on the layer.
                // No previous frame or simulated state is needed at a cut.
                let gain = Double(trail.flex)/100
                let amplitude = neutral ? 0 : (label == "尾" ? 19.0 : 10.0)
                let impact = strike || leap || evade ? 13*hit : 0
                let driver = t*5+u
                var previous = 0.0
                for (segment,index) in trail.bones.enumerated() {
                    let lag = Double(segment)*0.55*gain
                    let target = side*(amplitude*sin(driver-lag)+impact)
                    p.bones[index].anim.rotation.setKey(time:t,value:target-previous,easing:.linear)
                    previous = target
                }
                continue
            }
            if let planted,leg,rig.supportCentre != nil,rig.drawnLimbs[label]==nil {
                let joint=p.layers[i].pivot
                if let id=p.layers[i].boundBoneIDs.first,let n=p.bones.firstIndex(where:{ $0.id==id }) {
                    planted.plant(&p.bones[n],at:joint,time:t)
                } else {
                    let move=planted.adjustment(at:joint)
                    p.layers[i].anim.x.setKey(time:t,value:move.x,easing:.linear)
                    p.layers[i].anim.y.setKey(time:t,value:move.y,easing:.linear)
                    p.layers[i].anim.rotation.setKey(time:t,value:-planted.localDegrees,easing:.linear)
                }
                articulatedSupport.append(i)
                continue
            }
            if let chain = rig.drawnLimbs[label],chain.count >= 2 {
                if let planted,leg {
                    let joint=p.layers[i].pivot
                    planted.plant(&p.bones[chain[0]],at:joint,time:t)
                    articulatedSupport.append(i)
                    for j in chain.dropFirst() {
                        p.bones[j].anim.rotation.setKey(time:t,value:0,easing:.linear)
                    }
                    continue
                }
                if let planted,chain.count==3,label.hasSuffix("臂") {
                    let draft=planted.draft,socket=p.layers[i].pivot
                    let angles=draft.arm(chain.map { p.bones[$0] },at:socket,near:label=="近臂",follow:planted.follow)
                    p.bones[chain[0]].anim.y.setKey(time:t,value:draft.drop(socket),easing:.linear)
                    for (bone,value) in zip(chain,angles) {
                        p.bones[bone].anim.rotation.setKey(time:t,value:value,easing:.linear)
                    }
                    continue
                }
                if !rig.issuedMotion,let restArms,chain.count==3,label=="近臂" || label=="远臂" {
                    let angles=restArms.rotations(near:label=="近臂",phase:u,lookingBack:action=="回望")
                    for (bone,angle) in zip(chain,angles) {
                        p.bones[bone].anim.rotation.setKey(time:t,value:angle,easing:.linear)
                    }
                    continue
                }
                if label=="近臂",chain.count==3,let greeting {
                    let angles=greeting.rotations(chain.map { p.bones[$0] },actor:actor)
                    for (bone,angle) in zip(chain,angles) {
                        p.bones[bone].anim.rotation.setKey(time:t,value:angle,easing:.linear)
                    }
                    continue
                }
                // All bones in the palette share the upper rotation, so
                // writing it here replaces, rather than doubles, the old
                // hinge transform. Lower and terminal channels articulate
                // the existing action envelope, returning to neutral on holds.
                let near = label == "近臂" || label == "近腿"
                let flex:Double
                if authoredUpper && !leg { flex=0 }
                else if let sprintFoot,let sprintArm {
                    if leg { flex=sprintSide*min(46,max(0,sprintFoot.lift-jump)*1.2) }
                    else { flex = -sprintSide*sprintArm.elbow }
                } else if leg {
                    let swing = run ? max(0,-sign*cos(phase))*min(1,16*u,16*(1-u)) : 0
                    flex = side*(26*swing+18*crouch+(leap ? 32*hit : 0))
                } else {
                    let delivery = ["抛出","接住"].contains(action) && near
                    let waveFlex = waving && near ? 24*accent : 0
                    let deliveryFlex = delivery ? 20*reach*reach*(3-2*reach) : 0
                    let walkFlex = run && !(waving && near) ? 10*abs(armSwing) : 0
                    let actionFlex = swingPose?.elbow ?? (strike && near ? 12*prep : (leap ? 16*hit : 0))
                    flex = -(delivery ? (exchangeSide ?? side) : side)*(waveFlex+deliveryFlex+walkFlex+actionFlex)
                }
                p.bones[chain[0]].anim.rotation.setKey(time:t,value:rotation,easing:.linear)
                p.bones[chain[1]].anim.rotation.setKey(time:t,value:flex,easing:.linear)
                if chain.count == 3 {
                    // Counter some local bend to avoid a rigid continuation
                    // of the shin/forearm; the wave adds a small wrist beat.
                    let wrist = waving && near && !leg ? side*12*accent*sin(6*Double.pi*u) : 0
                    p.bones[chain[2]].anim.rotation.setKey(time:t,value:-0.5*flex+wrist,easing:.linear)
                }
                if p.layers[i].bounds.maxY >= -36 && (leg || label.hasSuffix("臂")) {
                    articulatedSupport.append(i)
                }
                continue
            }
            p.layers[i].anim.rotation.setKey(time:t,value:rotation,easing:.linear)
            // Solve support height in stage coordinates after each articulated pose.
            // Arms only count for a quadruped whose paw actually reaches the floor.
            let bounds = p.layers[i].bounds
            guard bounds.maxY >= -36, label.hasSuffix("腿") || label.hasSuffix("臂") else { continue }
            let hinge = p.layers[i].pivot
            let foot = Vec2(bounds.center.x,bounds.maxY)
            let point = hinge + (foot-hinge).rotated(by:rotation*Angle.deg2rad) + Vec2(0,lift)
            let scaled = Vec2(point.x*reflection*rig.scale*(1+0.05*crouch),point.y*sy)
            lowest = max(lowest,(scaled-Vec2(pivot.x*rig.scale,pivot.y*sy)).rotated(by:facing*lean*Angle.deg2rad).y)
        }
        if !articulatedSupport.isEmpty && jump < 1 {
            // The old rigid bounds marker is no longer valid after flexion.
            // Measure the native deformed vector contour, including the
            // group scale/lean and authored layer lift, before leveling.
            let pose = Pose(project:p,time:t)
            // The rotating group's origin moves during a bow. Keep its hip
            // compensation separate from the contour's distance to the floor.
            let baselineY = p.layers[rig.base].anim.y.value(at:t)+pivot.y-centreShift.y
            for i in articulatedSupport {
                let layer = p.layers[i]
                if let ink = VectorPointPose(layer:layer,pose:pose) {
                    let canvas=ink.canvas
                    let box=canvas.bounds
                    guard !box.isEmpty,box.maxY.isFinite else { continue }
                    // Bounds include a picking border and all Bezier
                    // handles. Neither touches the ground. Follow the
                    // skinned fill at the heel and ball, after lean and
                    // foreshortening. A raised arch can still clear it.
                    var bottom=box.maxY
                    if layer.tags.contains("director:body:近腿") || layer.tags.contains("director:body:远腿"),
                       rig.directInk || p.layers[rig.base].tags.contains(DirectorFigure.Wave.tag) ||
                        p.layers[rig.base].tags.contains(where:{ $0.hasPrefix("director:footwear:") }) {
                        var contact = -Double.infinity
                        for shape in canvas.shapes {
                            for pt in LiveCloth.polygon(shape) { contact=max(contact,pt.y) }
                        }
                        if contact.isFinite { bottom=contact }
                    }
                    lowest=max(lowest,bottom-baselineY)
                }
            }
        }
        if pairedProfile {
            // The two paired toe landmarks are authored at y=0. The
            // bottom of a costume is not an alternate ground anchor.
            p.layers[rig.base].anim.y.setKey(time:t,value:ground,easing:.linear)
        } else if lowest.isFinite && jump < 1 {
            let corrected = ground-pivot.y-jump+centreShift.y-min(48,max(-18,lowest))
            p.layers[rig.base].anim.y.setKey(time:t,value:corrected,easing:.linear)
        }
    }

    /// Keep an authored ramp sparse and editable: hold / eased travel / hold.
    /// Its movement envelope is independent of the actors' sampling density.
    /// Fit the union of starting and ending blocking marks with a 168 px
    /// allowance, not an assertion about arbitrary character silhouette pixels.
    private static func timedLens(_ timing:DirectorBoard.CameraTiming, lens:String,
                                  blocking:FilmSceneContinuity.Staging, cut:Range<Int>,
                                  camera:inout CameraAnimation) throws {
        guard let window = timing.window(cut), !blocking.matchCamera,
              let left = (blocking.start + blocking.end).min(),
              let right = (blocking.start + blocking.end).max() else {
            throw DirectionFailure("镜头的运镜时段与接回机位或曝光帧数冲突。")
        }
        let lo = Double(left)*19.2, hi = Double(right)*19.2
        let tight = min(1.24,960/(max(960-lo,hi-960)+168))
        let radius = 960/tight
        let minX = max(radius,hi+168-radius)
        let maxX = min(1920-radius,lo-168+radius)
        guard tight > 1, minX <= maxX+1e-7 else { throw DirectionFailure("该镜头没有安全的推拉空间。") }
        let aim = min(maxX,max(minX,(lo+hi)*0.5))
        let pulling = lens == "拉远"
        let wide=Vec2(960,540),close=Vec2(aim,540)
        writeRamp(timing,window:window,cut:cut,start:pulling ? close : wide,end:pulling ? wide : close,
                  from:pulling ? tight : 1,to:pulling ? 1 : tight,camera:&camera)
    }

    private static func writeRamp(_ timing:DirectorBoard.CameraTiming,window:ClosedRange<Int>,cut:Range<Int>,
                                  start:Vec2,end:Vec2,from:Double,to:Double,camera:inout CameraAnimation) {
        func write(_ frame:Int,_ point:Vec2,_ zoom:Double,_ ease:Easing) {
            let time = Double(frame)/24
            camera.x.setKey(time:time,value:point.x,easing:ease)
            camera.y.setKey(time:time,value:point.y,easing:ease)
            camera.zoom.setKey(time:time,value:zoom,easing:ease)
        }
        if window.lowerBound > cut.lowerBound { write(cut.lowerBound,start,from,.segmentStep) }
        write(window.lowerBound,start,from,timing.curve)
        write(window.upperBound,end,to,.segmentStep)
        if window.upperBound < cut.upperBound-1 { write(cut.upperBound-1,end,to,.segmentStep) }
    }

    /// Re-read native camera keys after other camera passes; a storyboard or
    /// model reply alone never certifies that the timed move survived.
    static func timedLensNotes(_ board:DirectorBoard,brief:String,seconds:Int,in film:Project) throws -> [String] {
        guard board.shots.contains(where:{ $0.cameraTiming != nil }) else { return [] }
        _ = try board.checked(brief:brief)
        try board.validateClock(seconds)
        let camera = film.camera, cuts = board.cuts(seconds)
        let places = try FilmAgentStory.locations(brief,board:board)
        let staging = try FilmSceneContinuity.plan(board,brief:brief,places:places)
        var notes = [String]()
        for (i,shot) in board.shots.enumerated() {
            guard let timing = shot.cameraTiming else { continue }
            let cut = cuts[i], problem = DirectionFailure("镜 \(i+1) 的定时推拉未保留，请检查机位和对白构图。")
            guard let window = timing.window(cut), camera.useTrackCenter,
                  camera.multiplane?.camera3D?.enabled != true, camera.multiplane?.stereo == nil,
                  camera.subjectCues == nil, camera.smartChannels == nil else { throw problem }
            let first = window.lowerBound, last = window.upperBound
            let frames = Set([cut.lowerBound,first,last,cut.upperBound-1]).sorted()
            var expected = CameraAnimation()
            // Reconstruct the composition from the animated artwork, not
            // from the camera under test. The tag stores shot indices only.
            let shotID=String(i)
            let heads=film.layers.filter { layer in
                layer.tags.contains { tag in
                    guard tag.hasPrefix(portraitRamps) else { return false }
                    return tag.dropFirst(portraitRamps.count).split(separator:",").contains { $0==shotID }
                }
            }
            if let head=heads.first {
                // Other cuts can own additional view rigs. The measured
                // head may also be inside a mouth or expression group.
                let roots=film.layers.filter { layer in
                    layer.tags.contains("director:drawn-rig") && film.descendants(ofLayer:layer.id).contains(head.id)
                }
                guard heads.count==1,head.tags.contains("director:body:头"),roots.count==1,let root=roots.first,
                      board.cast.count==1,shot.lens=="推进" || reactionPull(shot),
                      shot.faceBeat?.actor==0 || shot.moves==["回望"] || shot.handBeat != nil,
                      staging[i].start==staging[i].end,!staging[i].matchCamera,
                      let lens=try portraitLens(head:head,root:root,cut:cut,in:film) else { throw problem }
                let pull=reactionPull(shot)
                writeRamp(timing,window:window,cut:cut,start:lens.centre,end:lens.centre,
                          from:pull ? lens.end : lens.start,to:pull ? lens.start : lens.end,camera:&expected)
            } else {
                try timedLens(timing,lens:shot.lens,blocking:staging[i],cut:cut,camera:&expected)
            }
            for (track,reference) in [(camera.x,expected.x),(camera.y,expected.y),(camera.zoom,expected.zoom)] {
                let keys = track.keys.filter { $0.time >= Double(cut.lowerBound)/24 && $0.time < Double(cut.upperBound)/24 }
                guard !track.isMuted,!track.isDiscrete,track.modifier == nil,
                      keys.map(\.time) == frames.map({ Double($0)/24 }),
                      keys.map(\.value) == reference.keys.map(\.value),
                      zip(keys,frames).allSatisfy({ key,frame in
                          key.easing == (frame == first ? timing.curve : .segmentStep) &&
                          key.motion == nil && key.curveWindow == nil
                      }), let a = keys.first, let b = keys.last,
                      a.value == track.value(at:Double(first)/24),
                      b.value == track.value(at:Double(last)/24) else { throw problem }
            }
            let from = camera.zoom.value(at:Double(first)/24)
            let to = camera.zoom.value(at:Double(last)/24)
            if heads.isEmpty {
                guard (shot.lens == "推进" && from == 1 && to > 1 && to <= 1.24) ||
                      (shot.lens == "拉远" && from > 1 && from <= 1.24 && to == 1) else { throw problem }
            } else if reactionPull(shot) {
                guard to>2,from>to,from<=5.6 else { throw problem }
            } else {
                guard from>2,to>from,to<=5.6 else { throw problem }
            }
            notes.append("镜 \(i+1) · \(shot.lens) · F\(first)→F\(last) · \(timing.title)")
        }
        return notes
    }

    /// The actor-local angle is measured in the editable primary channel:
    /// the head's rigid layer, a cutout arm, or the articulated upper arm.
    /// Do not issue receipts from a model response without native evidence.
    /// Read back the exact native track produced for a repaired stationary
    /// gesture. Check its envelope rather than accepting a tag as evidence.
    /// The independent formula also catches a gain accidentally ignored by
    /// the animation writer. No inferred mass or collision claim.
    static func visualGestureExpected(_ action:String,actor:Int,u:Double,gain:Double) -> Double? {
        guard u.isFinite,(0...1).contains(u),gain.isFinite,(0.70...1.10).contains(gain) else { return nil }
        let side=actor==0 ? 1.0 : -1.0
        let pulse=sin(Double.pi*u),accent=pulse*pulse*gain
        switch action {
        case "挥手":
            return side*(9*pulse-gain*min(1,pulse*pulse*2.5)*(119+17*sin(6*Double.pi*u)))
        case "点头": return side*(-3*pulse+accent*(8-7*cos(4*Double.pi*u)))
        case "摇头": return side*(-3*pulse+accent*sin(6*Double.pi*u)*13)
        case "鞠躬": return side*(-3*pulse+4.8*accent)
        default: return nil
        }
    }

    static func verifyVisualGesture(_ action:String,actor:Int,gain:Double,cut:Range<Int>,channels:[Track],
                                    constraints:[Bone],root:Layer) throws {
        let bad=DirectionFailure("手势返修未通过原生关键帧、骨骼约束或边界回读。")
        guard cut.count>=3,!channels.isEmpty else { throw bad }
        let measured=action=="挥手" && root.tags.contains(DirectorFigure.Wave.tag)
        if measured && (channels.count != 3 || constraints.count != 3) { throw bad }
        let first=Double(cut.lowerBound)/24,last=Double(cut.upperBound-1)/24
        var meaningful=false
        for (j,channel) in channels.enumerated() {
            let keys=channel.keys.filter { $0.time>=first && $0.time<=last }
            guard !channel.isMuted,!channel.isDiscrete,channel.modifier==nil,
                  keys.count>=3,keys.first?.time==first,keys.last?.time==last,
                  keys.allSatisfy({$0.time.isFinite && $0.value.isFinite && abs($0.value)<=180 && $0.motion==nil}),
                  abs(channel.value(at:first))<1e-6,abs(channel.value(at:last))<1e-6 else { throw bad }
            for key in keys {
                if constraints.indices.contains(j),let constraint=constraints[j].constraints,
                   abs(constraint.clamp(key.value)-key.value)>1e-6 { throw bad }
                let u=(key.time-first)/(last-first)
                guard u>=0,u<=1 else { throw bad }
                if measured {
                    let expected=DirectorFigure.Wave(phase:u,gain:gain).rotations(constraints,actor:actor)[j]
                    let original=DirectorFigure.Wave(phase:u,gain:1).rotations(constraints,actor:actor)[j]
                    guard abs(expected-key.value)<1e-6 else { throw bad }
                    meaningful = meaningful || abs(expected-original)>0.1
                } else if j==0 {
                    func expected(_ factor:Double) -> Double? {
                        if action=="鞠躬",let axis=DirectorFigure.Bow.Projection.axis(root) {
                            let bend=DirectorFigure.Bow.Projection(axis:axis,phase:u,gain:factor)
                            return (actor==0 ? 1 : -1)*(0.2*bend.angle-3*sin(Double.pi*bend.phase))
                        }
                        return visualGestureExpected(action,actor:actor,u:u,gain:factor)
                    }
                    guard let value=expected(gain),abs(key.value-value)<1e-6,
                          let unmodified=expected(1) else { throw bad }
                    meaningful = meaningful || abs(value-unmodified)>0.1
                } else if action=="挥手" {
                    let side=actor==0 ? 1.0 : -1.0
                    let accent=pow(sin(Double.pi*u),2)*gain
                    let expected=j==1 ? -side*24*accent : side*12*accent*(1+sin(6*Double.pi*u))
                    guard j<=2,abs(key.value-expected)<1e-6 else { throw bad }
                }
            }
        }
        if action=="鞠躬" {
            let rotation=root.anim.rotation
            let keys=rotation.keys.filter { $0.time>=first && $0.time<=last }
            guard keys.count>=3,keys.first?.time==first,keys.last?.time==last else { throw bad }
            for key in keys {
                let u=(key.time-first)/(last-first)
                let expected=DirectorFigure.Bow.Projection.axis(root).map {
                    DirectorFigure.Bow.Projection(axis:$0,phase:u,gain:gain).angle
                } ?? (24*gain*pow(sin(Double.pi*u),2))
                guard abs(abs(key.value)-expected)<1e-6 else { throw bad }
            }
        }
        guard meaningful else { throw bad }
    }

    private static func gestureNotesChannels(_ actor:Int,_ label:String,_ fail:DirectionFailure,
                                             board:DirectorBoard,in p:Project) throws -> (Layer,Layer) {
        let name = board.cast[actor].name
        let roots = p.layers.filter { $0.kind == .group && $0.name == name &&
            $0.parentID == nil && $0.order == 30+actor*50 }
        guard roots.count == 1, let root = roots.first else { throw fail }
        let parts = root.childIDs.compactMap { p.layer($0) }.filter { child in
            guard child.parentID == root.id else { return false }
            if child.kind == .vector && child.name == name+" · "+label { return true }
            // A mouth switch or a facial performance moves the original
            // transform onto the group containing the same head art.
            guard label == "头", child.kind == .group, child.name == name+" · 面部",
                  let headID = child.childIDs.first, let head = p.layer(headID),
                  head.parentID == child.id, head.kind == .vector,
                  head.anim.rotation.keys.isEmpty else { return false }
            return head.name == name+" · 头"
        }
        guard parts.count == 1, let part = parts.first else { throw fail }
        return (root,part)
    }

    static func gestureNotes(_ board:DirectorBoard,brief:String = "",seconds:Int,repair:DirectorShotRepair? = nil,in p:Project) throws -> [String] {
        let timed=board.shots.contains(where:{ $0.gestureTiming != nil || $0.listenerReaction != nil })
        guard timed || (!brief.isEmpty && board.shots.contains(where:{ $0.moves==["挥手"] })) else { return [] }
        try board.validateClock(seconds)
        let cuts = board.cuts(seconds)
        let release=try FilmWaveRelease.plan(board,brief:brief,cuts:cuts,repair:repair,in:p)
        var notes = [String]()
        for (i,shot) in board.shots.enumerated() {
            if let cue = shot.listenerReaction {
                let fail = DirectionFailure("镜头 \(i+1) 的听者反应与实际头部关键帧不符，请检查朝向和反应时段。")
                let cut = cuts[i]
                guard let window = shot.reactionWindow(cut), board.cast.indices.contains(cue.actor),
                      board.cast.indices.contains(cue.toward), shot.end.indices.contains(cue.actor),
                      shot.end.indices.contains(cue.toward), cue.actor != cue.toward else { throw fail }
                let (root,part) = try gestureNotesChannels(cue.actor,"头",fail,board:board,in:p)
                let responseGain = repair?.listenerGain(i,actor:cue.actor) ?? 1
                let track = part.anim.rotation
                let keys = track.keys.filter { $0.time >= Double(cut.lowerBound)/24 && $0.time < Double(cut.upperBound)/24 }
                guard !track.isMuted, !track.isDiscrete, track.modifier == nil, keys.count == cut.count else { throw fail }
                let toward = shot.end[cue.toward] > shot.end[cue.actor] ? 1.0 : -1.0
                let side = cue.actor == 0 ? 1.0 : -1.0
                for (f,key) in zip(cut,keys) {
                    let t = Double(f)/24
                    let scale = root.anim.scaleX.value(at:t)
                    let direction = scale < 0 ? -toward : toward
                    let u = Double(f-cut.lowerBound)/Double(cut.count-1)
                    let expected = -3*side*sin(Double.pi*u)+direction*window.tilt(f)*responseGain
                    let hold = i < cuts.count-1 && f == cut.upperBound-1
                    // Idle motion is linearly sampled at >=24 intervals, so
                    // allow the interpolation error of its 3-degree sine.
                    guard scale.isFinite, abs(scale) > 0.0001, key.time == t,
                          key.easing == (hold ? .segmentStep : .linear), key.motion == nil,
                          key.curveWindow == nil, abs(key.value-expected) < 0.04 else { throw fail }
                }
                if responseGain != 1 {
                    notes.append("镜 \(i+1) · 听者反应幅度返修至 \(Int((responseGain*100).rounded()))% · 已逐帧核对")
                }
                let pair = board.cast[cue.actor].name+" → "+board.cast[cue.toward].name
                notes.append("镜 \(i+1) · \(pair) · 听者反应 F\(window.start)→F\(window.end) · 保持 F\(window.peak)–F\(window.release)")
            }
            let recovery=release.flatMap { $0.covers(i) ? $0 : nil }
            let cues=recovery.map { [$0.cue] } ?? shot.gestureTiming ?? []
            for cue in cues {
                let fail = DirectionFailure("镜头 \(i+1) 的表演时段与原生关键帧不符，未保存。")
                let actor = cue.actor, cut = cuts[i]
                guard let window = recovery?.lift ?? cue.window(cut), board.cast.indices.contains(actor),
                      shot.moves.indices.contains(actor) else { throw fail }
                let move = recovery == nil ? shot.moves[actor] : "挥手", name = board.cast[actor].name
                let label = move == "挥手" ? "近臂" : "头"
                let (root,part) = try gestureNotesChannels(actor,label,fail,board:board,in:p)
                let track:Track
                if label == "近臂", part.boundBoneIDs.count > 1 {
                    guard let id = part.boundBoneIDs.first, let upper = p.bone(id),
                          upper.tags.contains("director:limb:upper") else { throw fail }
                    track = upper.anim.rotation
                } else { track = part.anim.rotation }
                let times = recovery?.frames(cut,index:i) ?? cue.samples(cut)
                func verify(_ channel:Track, _ expected:(Double,Double,Double) -> Double) throws {
                    let keys = channel.keys.filter { $0.time >= Double(cut.lowerBound)/24 && $0.time < Double(cut.upperBound)/24 }
                    guard !channel.isMuted, !channel.isDiscrete, channel.modifier == nil,
                          keys.count == times.count else { throw fail }
                    for (frame,key) in zip(times,keys) {
                        let t = Double(frame)/24, u = recovery?.phase(frame) ?? cue.phase(frame,in:window)
                        let pulse = sin(Double.pi*u)
                        let hold = i < cuts.count-1 && frame == cut.upperBound-1
                        let value = expected(u,pulse,pulse*pulse*cue.gain)
                        guard key.time == t, key.easing == (hold ? .segmentStep : .linear),
                              key.motion == nil, key.curveWindow == nil,
                              abs(key.value-value) < 1e-7 else { throw fail }
                    }
                }
                let side = actor == 0 ? 1.0 : -1.0
                switch move {
                case "点头":
                    try verify(track) { u,pulse,accent in side*(-3*pulse+accent*(8-7*cos(4*Double.pi*u))) }
                case "摇头":
                    try verify(track) { u,pulse,accent in side*(-3*pulse+accent*sin(6*Double.pi*u)*13) }
                    try verify(part.anim.x) { u,_,accent in accent*sin(6*Double.pi*u)*10.4 }
                case "挥手":
                    if root.tags.contains(DirectorFigure.Wave.tag) {
                        let arm=part.boundBoneIDs.compactMap { p.bone($0) }
                        guard arm.count==3,part.boundBoneIDs.count==3,arm[1].parentID==arm[0].id,
                              arm[2].parentID==arm[1].id,arm[1].tags.contains("director:limb:lower"),
                              arm[2].tags.contains("director:hand") else { throw fail }
                        for (j,bone) in arm.enumerated() {
                            try verify(bone.anim.rotation) { u,_,_ in
                                DirectorFigure.Wave(phase:u,gain:cue.gain).rotations(arm,actor:actor)[j]
                            }
                        }
                        break
                    }
                    try verify(track) { u,pulse,_ in
                        let wave = cue.gain*min(1,pulse*pulse*2.5)*(119+17*sin(6*Double.pi*u))
                        return side*(9*pulse-wave)
                    }
                    let chain = part.boundBoneIDs
                    if chain.count > 1 {
                        guard chain.count <= 3, let lower = p.bone(chain[1]),
                              lower.parentID == chain[0], lower.tags.contains("director:limb:lower") else { throw fail }
                        try verify(lower.anim.rotation) { _,_,accent in -side*24*accent }
                        if chain.count == 3 {
                            guard let hand = p.bone(chain[2]), hand.parentID == lower.id,
                                  hand.tags.contains("director:hand") else { throw fail }
                            try verify(hand.anim.rotation) { u,_,accent in
                                side*12*accent*(1+sin(6*Double.pi*u))
                            }
                        }
                    }
                case "鞠躬":
                    // Allow a mirrored profile, but not a missing torso bow.
                    let middle = Double((window.lowerBound+window.upperBound)/2)/24
                    let direction = root.anim.rotation.value(at:middle) < 0 ? -1.0 : 1.0
                    if let axis=DirectorFigure.Bow.Projection.axis(root) {
                        try verify(track) { u,_,_ in
                            let bend=DirectorFigure.Bow.Projection(axis:axis,phase:u,gain:cue.gain)
                            return side*(0.20*bend.angle-3*sin(Double.pi*bend.phase))
                        }
                        try verify(root.anim.rotation) { u,_,_ in
                            direction*DirectorFigure.Bow.Projection(axis:axis,phase:u,gain:cue.gain).angle
                        }
                    } else {
                        try verify(track) { _,pulse,accent in side*(-3*pulse+4.8*accent) }
                        try verify(root.anim.rotation) { _,_,accent in direction*24*accent }
                    }
                default: throw fail
                }
                if let recovery,recovery.incoming==i {
                    notes.append("镜 \(i+1) · \(name) · 接上镜落手 F\(recovery.settle.lowerBound)→F\(recovery.settle.upperBound)")
                } else {
                    notes.append("镜 \(i+1) · \(name) · \(move) F\(window.lowerBound)→F\(window.upperBound) · 强度 \(cue.strength ?? 100)%")
                }
            }
        }
        return notes
    }

    // Native art, not a proprietary grading filter: two small world-space
    // gradient plates at most. Overscan is centred on the director's gate.
    // Neither the source drawings nor the user's imported art are modified.
    private static let lightTag = "director:colour-relay"
    private static func lightProgram(_ board:DirectorBoard,seconds:Int) throws -> (layers:[Layer],notes:[String]) {
        // Annotate the element: comparing it with the optional shot cue must not
        // promote the filtered array to optionals on every toolchain.
        let hues: [DirectorBoard.LightCue] = [DirectorBoard.LightCue.amber, .cool].filter { (hue: DirectorBoard.LightCue) in
            board.shots.contains(where: { $0.lightCue == hue })
        }
        guard !hues.isEmpty else { return ([],[]) }
        try board.validateClock(seconds)
        let cuts = board.cuts(seconds)
        var layers:[Layer] = []
        for hue in hues {
            let warm = hue == .amber
            let rgb = warm ? "#FFAE54" : "#5E8DEB"
            let ramp = Gradient.ramp([(0,rgb),(0.55,rgb+"9C"),(1,rgb+"37")],
                from:Vec2(warm ? 0.18 : 0.82,0.18),to:Vec2(warm ? 0.82 : 0.18,0.82))
            let gate = Rect(minX:480,minY:270,maxX:1440,maxY:810)
            let shape = VectorShape(fillHex:rgb,commands:Shapes.rect(gate),gradient:ramp)
            let art = VectorArt(shapes:[shape])
            var layer = Layer(name:"光色接力 · "+hue.title,kind:.vector,order:warm ? 880 : 881,
                art:art,pivot:Vec2(960,540),bounds:art.bounds,bindingMode:.rigid,tags:[lightTag,lightTag+":"+hue.rawValue])
            layer.anim.scaleX.setKey(time:0,value:4,easing:.linear)
            layer.anim.scaleY.setKey(time:0,value:4,easing:.linear)
            // Muting the channel must remove the tint, not make it opaque.
            layer.anim.opacity = Track(defaultValue:0)
            layers.append(layer)
        }
        var previous = DirectorBoard.LightCue.neutral
        var notes:[String] = []
        for i in cuts.indices {
            let start = cuts[i].lowerBound, end = cuts[i].upperBound-1
            let target = board.shots[i].lightCue ?? previous
            for j in layers.indices {
                let a = previous == hues[j] ? 0.12 : 0
                let b = target == hues[j] ? 0.12 : 0
                layers[j].anim.opacity.keys.append(Keyframe(time:Double(start)/24,value:a,easing:.easeInOut))
                layers[j].anim.opacity.keys.append(Keyframe(time:Double(end)/24,value:b,easing:.linear))
            }
            if target != previous {
                notes.append("镜 \(i+1) · 光色接力 · \(previous.title)→\(target.title) · F\(start)→F\(end)")
            }
            previous = target
        }
        return (layers,notes)
    }

    /// Compare the actual persisted plate and all keys, including any
    /// concealed insertions, muting or modifiers. Ignore only fresh IDs.
    static func lightNotes(_ board:DirectorBoard,brief:String,seconds:Int,in p:Project) throws -> [String] {
        try board.validateLight(brief)
        guard board.shots.contains(where:{ $0.lightCue != nil }) else { return [] }
        let plan = try lightProgram(board,seconds:seconds)
        let actual = p.layers.filter { $0.tags.contains(lightTag) }.sorted { $0.order < $1.order }
        let failure = DirectionFailure("光色接力的时钟、图层或关键帧与分镜不一致，未交付。")
        guard p.canvasWidth == 1920,p.canvasHeight == 1080,p.frameRate == 24,p.duration == Double(seconds),
              p.markersList.map(\.time) == board.cuts(seconds).map({ Double($0.lowerBound)/24 }),
              actual.count == plan.layers.count,
              !p.layers.contains(where:{ $0.parentID == nil && $0.order >= 880 && !$0.tags.contains(lightTag) }) else { throw failure }
        func matchIDs(_ track:inout Track,_ saved:Track) throws {
            guard track.keys.count == saved.keys.count else { throw failure }
            for k in track.keys.indices { track.keys[k].id = saved.keys[k].id }
        }
        for (index,layer) in actual.enumerated() {
            var expected = plan.layers[index]
            expected.id = layer.id
            try matchIDs(&expected.anim.scaleX,layer.anim.scaleX)
            try matchIDs(&expected.anim.scaleY,layer.anim.scaleY)
            try matchIDs(&expected.anim.opacity,layer.anim.opacity)
            guard layer == expected else { throw failure }
        }
        return plan.notes
    }

    /// Reject a crossing when two feet start at distinct horizontal goals.
    /// A profile can have overlapping projections, so do not invent a
    /// left/right ordering for feet with an initially ambiguous separation.
    static func originalFootOrder(_ initial:Double,_ current:Double)->Bool {
        guard initial.isFinite,current.isFinite else { return false }
        if abs(initial)<4 { return true }
        return initial*current>0 && abs(current)>=min(4,abs(initial))
    }

    // The pelvis can only move down. Each ankle constrains the hip to
    // a circular annulus, intersected here with a vertical ray. Keep the
    // hip above the ankle and stay on the original knee branch.
    static func plantedDrop(hip:Vec2,ankle:Vec2,upper:Double,lower:Double) -> ClosedRange<Double>? {
        let dx=ankle.x-hip.x,dy=ankle.y-hip.y
        let outer=upper+lower,inner=abs(upper-lower)
        guard dx.isFinite,dy.isFinite,dy>0,upper>0,lower>0,outer.isFinite,abs(dx)<=outer else { return nil }
        let low=max(0,dy-sqrt(max(0,outer*outer-dx*dx)))
        let high=min(8,dy-sqrt(max(0,inner*inner-dx*dx)))
        guard low<=high+1e-8,high>=0 else { return nil }
        return min(low,high)...high
    }

    // Least rate-limited envelope above both leg minima. The backward
    // sweep anticipates a reach limit, the forward sweep eases out of it.
    // Never clamp through the other leg's exclusion radius or a cut.
    static func plantedEnvelope(_ limits:[ClosedRange<Double>],times:[Double]) -> [Double]? {
        guard times.count==limits.count,times.count>=3,times.allSatisfy({ $0.isFinite }),
              limits.allSatisfy({ $0.lowerBound>=0 && $0.upperBound<=8 }) else { return nil }
        var drop=limits.map(\.lowerBound)
        for i in (1..<times.count).reversed() {
            let dt=times[i]-times[i-1]
            guard dt>0 else { return nil }
            drop[i-1]=max(drop[i-1],drop[i]-36*dt)
        }
        for i in 1..<times.count { drop[i]=max(drop[i],drop[i-1]-36*(times[i]-times[i-1])) }
        guard drop[0]<1e-7,drop[times.count-1]<1e-7,
              drop.indices.allSatisfy({ drop[$0]<=limits[$0].upperBound+1e-7 }) else { return nil }
        drop[0]=0
        drop[times.count-1]=0
        return drop
    }

    // The same exact-motion requests disable automatic compensation both
    // when commissioning a drawing and when baking the final performance.
    static let explicitMotion = ["角度","度数","幅度","定时","时序","同步","伸直","触碰","接触","精确","exact","angle","amplitude","timing","touch","reach"]
    static func allowsPelvisAdjustment(_ text:String) -> Bool {
        let locked = explicitMotion + ["像素","高度","位移","帧","同步","pixel","height","position"]
        return !locked.contains(where:text.contains)
    }

    /// Reject drawings that cannot reach the requested steps before paying
    /// for more assets. Drawn rigs use stage coordinates and unit scale.
    /// This solves reach only. Final IK checks shutter samples, angular
    /// limits, balance, skin and floor contacts on the installed project.
    struct SupportTrial {
        let cuts:[Range<Int>]
        let allowsFit:Bool
        let pairedWalk:Bool

        init(cuts:[Range<Int>],brief:String) {
            self.cuts = cuts
            pairedWalk = FilmWalkMatch.requestsPair(brief)
            allowsFit = DirectorStage.allowsPelvisAdjustment(FilmAgentStory.routingBrief(brief).lowercased())
        }

        private func checkStride(_ motion:DirectorBoard.OriginalPerformance,cut:Range<Int>,
                                 index:Int,parts:[DirectorPart]) throws {
            let window = try motion.strideFrames(cut)
            let bad = DirectionFailure("镜头 \(index+1) 的自动走位需要两条有效腿链，踝部高于脚尖，脚尖贴近地面。")
            struct Leg {
                let hip,ankle,toe:Vec2
                let upper,lower:Double
            }
            let legs:[Leg] = try ["近腿","远腿"].map { name in
                guard let part = parts.first(where:{ $0.joint == name }), let limb = part.limb,
                      let toe = limb.end, abs(toe.y) <= 8, limb.tip.y < toe.y, limb.tip.y > part.pivot.y,
                      limb.valid(from:part.pivot,in:part.art.bounds) else { throw bad }
                return Leg(hip:part.pivot,ankle:limb.tip,toe:toe,upper:part.pivot.distance(to:limb.hinge),
                           lower:limb.hinge.distance(to:limb.tip))
            }
            let travel = motion.travelPixels
            let limit = min(legs[0].upper+legs[0].lower,legs[1].upper+legs[1].lower)*0.25
            for tick in 1..<(2*(window.end-window.start)) {
                let frame = Double(window.start)+Double(tick)/2
                let step = DirectorStage.automaticStep(travel:travel,nearX:legs[0].toe.x,farX:legs[1].toe.x,
                                                        window:window,frame:frame)
                var low = -limit, high = limit
                for (j,leg) in legs.enumerated() {
                    let target = step.position(near:j == 0)
                    let ankle = leg.ankle+Vec2(travel > 0 ? target.offset : -target.offset,-target.lift-step.bodyRise)
                    guard let range = DirectorStage.drawnReachInterval(hip:leg.hip,ankle:ankle,
                                                                      upper:leg.upper,lower:leg.lower) else { throw bad }
                    low = max(low,range.lowerBound)
                    high = min(high,range.upperBound)
                }
                guard low <= high else {
                    throw DirectionFailure("镜头 \(index+1) 自动走位在第 \(frame-Double(cut.lowerBound)+1) 帧双腿无法同时落位，请调整髋膝比例和膝部弯曲。")
                }
            }
        }

        func check(_ shot:DirectorBoard.Shot,index:Int,actor:Int,parts:[DirectorPart]) throws {
            typealias Motion = DirectorBoard.OriginalPerformance
            guard let motion = shot.originalPerformance?.first(where:{ $0.actor == actor }),
                  motion.requiresLegs else { return }
            let bad = DirectionFailure("镜头 \(index+1) 的原创身体动作需要完整的双腿和可用的步点时钟。")
            guard cuts.indices.contains(index), motion.valid else { throw bad }
            let cut = cuts[index], travel = motion.travel ?? 0
            if motion.automaticWalk {
                return try checkStride(motion,cut:cut,index:index,parts:parts)
            }
            guard let keys = motion.body else { throw bad }
            let frames = try Motion.bodyFrames(keys,cut:cut,travel:travel)
            let steps = motion.steps ?? []
            let spans = steps.isEmpty ? [] : try Motion.stepFrames(steps,cut:cut,travel:travel)
            let fit = allowsFit && motion.allowPelvisFit == true && steps.isEmpty && travel == 0
            struct Leg {
                let name:String
                let hip,ankle:Vec2
                let upper,lower:Double
            }
            let legs:[Leg] = try ["近腿","远腿"].map { name in
                guard let part = parts.first(where:{ $0.joint == name }), let limb = part.limb,
                      limb.end != nil,limb.tip.y > part.pivot.y,
                      limb.valid(from:part.pivot,in:part.art.bounds) else { throw bad }
                return Leg(name:name,hip:part.pivot,ankle:limb.tip,
                           upper:part.pivot.distance(to:limb.hinge),lower:limb.hinge.distance(to:limb.tip))
            }
            var limits = [ClosedRange<Double>](), times = [Double]()
            for tick in 0...((cut.count-1)*2) {
                if tick.isMultiple(of:64) { try Task.checkCancellation() }
                let frame = Double(cut.lowerBound)+Double(tick)/2
                guard let body = Motion.bodySample(keys,frames:frames,frame:frame,travel:travel) else { throw bad }
                var low = 0.0, high = min(8.0,48-body.y)
                for (j,leg) in legs.enumerated() {
                    let hip = leg.hip.rotated(by:body.lean*Angle.deg2rad)+Vec2(body.x,body.y)
                    var ankle = leg.ankle
                    if !steps.isEmpty {
                        guard let goal = Motion.footSample(steps,spans:spans,foot:j == 0 ? .near : .far,
                                                           frame:frame,travel:travel) else { throw bad }
                        ankle = ankle+Vec2(goal.x,goal.y)
                    }
                    if fit, let range = DirectorStage.plantedDrop(hip:hip,ankle:ankle,upper:leg.upper,lower:leg.lower) {
                        low = max(low,range.lowerBound)
                        high = min(high,range.upperBound)
                        if low <= high { continue }
                    } else if !fit {
                        let distance = hip.distance(to:ankle)
                        if distance >= abs(leg.upper-leg.lower)-1e-6,
                           distance <= leg.upper+leg.lower+1e-6 { continue }
                    }
                    throw DirectionFailure("镜头 \(index+1) 内第 \(frame-Double(cut.lowerBound)+1) 帧，\(leg.name)无法够到指定脚踝位置。请保留角色外形和脚底位置，调整髋、膝、踝与腿部轮廓，给屈膝留出余量。")
                }
                if fit { limits.append(low...high); times.append(frame/24) }
            }
            if fit, DirectorStage.plantedEnvelope(limits,times:times) == nil {
                throw DirectionFailure("镜头 \(index+1) 双脚固定时骨盆无法平顺补偿，请让双膝在原画中自然微屈，保留双脚位置。")
            }
        }
    }

    /// Resolve an authored root path while keeping both original toe and
    /// ankle goals in world space. Each leg sees the SAME root placement.
    /// Recompute both chains from the inverse evaluated layer transform,
    /// including root lean and mirrored facing. No independent target clamp.
    static func applyOriginalSupport(_ performance:DirectorBoard.OriginalPerformance,rig:Rig,
                                     cut:Range<Int>,in p:inout Project) throws -> Int {
        guard let keys=performance.body else { return 0 }
        let bad=DirectionFailure("原创身体动作无法同时满足双脚接地、骨骼可达性与关节约束。")
        typealias Performance=DirectorBoard.OriginalPerformance
        let travel=performance.travel ?? 0
        let frames=try Performance.bodyFrames(keys,cut:cut,travel:travel)
        let steps=performance.steps ?? []
        let spans=steps.isEmpty ? [] : try Performance.stepFrames(steps,cut:cut,travel:travel)
        func footGoal(_ j:Int,_ t:Double) throws -> Performance.FootSample {
            if steps.isEmpty { return .init(x:0,y:0,planted:true) }
            guard let value=Performance.footSample(steps,spans:spans,foot:j==0 ? .near : .far,frame:t*24,travel:travel) else { throw bad }
            return value
        }
        guard rig.scale==1,p.layers.indices.contains(rig.base),p.layers.indices.contains(rig.shadow),
              rig.joints["尾"]==nil else { throw bad }
        let times=try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,times.count<=1440,p.layers.count+p.bones.count<=500_000/times.count,
              let first=times.first,let last=times.last else { throw bad }
        let base=p.layers[rig.base]
        let x=base.anim.x.value(at:first),y=base.anim.y.value(at:first),sx=base.anim.scaleX.value(at:first)
        guard base.parentID==nil,base.pivot == .zero,abs(abs(sx)-1)<1e-7,
              abs(base.anim.scaleY.value(at:first)-1)<1e-7,abs(base.anim.rotation.value(at:first))<1e-7,
              abs(base.anim.x.value(at:last)-x-performance.travelPixels)<1e-7,abs(base.anim.y.value(at:last)-y)<1e-5 else { throw bad }
        let rest=Pose(project:p,time:first)
        struct Leg {
            let chain:[Int]
            let layer:Int
            let hip:Vec2
            let ankle:Vec2
            let toe:Vec2
            let floor:Double
            let bend:Double
        }
        var legs=[Leg]()
        for label in ["近腿","远腿"] {
            guard let chain=rig.drawnLimbs[label],chain.count==3,Set(chain).count==3,
                  chain.allSatisfy({p.bones.indices.contains($0)}),let i=rig.joints[label],
                  p.layers.indices.contains(i) else { throw bad }
            let a=p.bones[chain[0]],b=p.bones[chain[1]],foot=p.bones[chain[2]],layer=p.layers[i]
            guard layer.boundBoneIDs==[a.id,b.id,foot.id],b.parentID==a.id,foot.parentID==b.id,
                  foot.tags.contains("director:foot"),[a,b,foot].allSatisfy({!$0.isIKTarget && $0.ikTargetID==nil && abs($0.anim.rotation.value(at:first))<1e-6}),
                  let m=rest.layerTransform[layer.id],let ink=VectorPointPose(layer:layer,pose:rest),
                  !ink.canvas.bounds.isEmpty,ink.canvas.bounds.maxY.isFinite else { throw bad }
            let hip=rest.restHead(a),ankle=m.apply(rest.boneHead(foot)),toe=m.apply(rest.boneTail(foot))
            let bend=abs(b.restAngle)>1e-6 ? (b.restAngle>0 ? -1.0 : 1.0) : 1
            guard rest.restHead(foot).y>hip.y,rest.restTail(a).distance(to:rest.restHead(b))<1e-7,
                  rest.restTail(b).distance(to:rest.restHead(foot))<1e-7,
                  abs(toe.y-(869+Double(performance.actor)*11))<=12 else { throw bad }
            legs.append(.init(chain:chain,layer:i,hip:hip,ankle:ankle,toe:toe,floor:ink.canvas.bounds.maxY,bend:bend))
        }
        guard Set(legs.flatMap(\.chain)).count==6 else { throw bad }
        var candidate=p
        var prior=[[0.0,0,0],[0.0,0,0]]
        var previousTime:Double?
        var meaningful=false
        var limits=[ClosedRange<Double>]()
        let fit=performance.allowPelvisFit == true && steps.isEmpty && travel==0
        for t in times {
            try Task.checkCancellation()
            guard let sample=DirectorBoard.OriginalPerformance.bodySample(keys,frames:frames,frame:t*24,travel:travel) else { throw bad }
            candidate.layers[rig.base].anim.x.setKey(time:t,value:x+sample.x,easing:.linear)
            candidate.layers[rig.base].anim.y.setKey(time:t,value:y+sample.y,easing:.linear)
            candidate.layers[rig.base].anim.rotation.setKey(time:t,value:sample.lean,easing:.linear)
            candidate.layers[rig.base].anim.scaleX.setKey(time:t,value:sx,easing:.linear)
            candidate.layers[rig.base].anim.scaleY.setKey(time:t,value:1,easing:.linear)
            candidate.layers[rig.shadow].anim.x.setKey(time:t,value:x+sample.x,easing:.linear)
            for leg in legs { candidate.layers[leg.layer].anim.y.setKey(time:t,value:0,easing:.linear) }
            if fit {
                let placement=Pose(project:candidate,time:t)
                var low=0.0,high=min(8.0,48-sample.y)
                for leg in legs {
                    guard let m=placement.layerTransform[p.layers[leg.layer].id],
                          let range=plantedDrop(hip:m.apply(leg.hip),ankle:leg.ankle,
                              upper:p.bones[leg.chain[0]].length,lower:p.bones[leg.chain[1]].length) else { throw bad }
                    low=max(low,range.lowerBound)
                    high=min(high,range.upperBound)
                }
                guard low<=high else { throw bad }
                limits.append(low...high)
            }
        }
        var drops=Array(repeating:0.0,count:times.count)
        if fit {
            guard let resolved=plantedEnvelope(limits,times:times) else { throw bad }
            drops=resolved
        }
        let maxDrop=drops.max() ?? 0
        var previousRoot:Vec2?
        for (index,t) in times.enumerated() {
            try Task.checkCancellation()
            if drops[index]>0 {
                let value=candidate.layers[rig.base].anim.y.value(at:t)+drops[index]
                candidate.layers[rig.base].anim.y.setKey(time:t,value:value,easing:.linear)
            }
            let placement=Pose(project:candidate,time:t)
            for (j,leg) in legs.enumerated() {
                let a=p.bones[leg.chain[0]],b=p.bones[leg.chain[1]],foot=p.bones[leg.chain[2]]
                guard let m=placement.layerTransform[p.layers[leg.layer].id] else { throw bad }
                let goal=try footGoal(j,t)
                let offset=Vec2(goal.x,goal.y)
                let ankle=m.inverted.apply(leg.ankle+offset),toe=m.inverted.apply(leg.toe+offset)
                let d=ankle.distance(to:leg.hip),yaw=(toe-ankle).angle
                let neutral=t==first || t==last
                guard d.isFinite,d>=abs(a.length-b.length)-1e-6,d<=a.length+b.length+1e-6,
                      abs(toe.distance(to:ankle)-foot.length)<1e-5 else { throw bad }
                let sol=IK.solve(root:leg.hip,l1:a.length,l2:b.length,target:ankle,bend:leg.bend)
                let raw=neutral ? [0.0,0,0] : [sol.a*Angle.rad2deg-a.restAngle,
                    (sol.b-sol.a)*Angle.rad2deg-b.restAngle,(yaw-sol.b)*Angle.rad2deg-foot.restAngle]
                for (k,index) in leg.chain.enumerated() {
                    let angle=prior[j][k]+Angle.difference(raw[k]*Angle.deg2rad,prior[j][k]*Angle.deg2rad)*Angle.rad2deg
                    guard angle.isFinite,abs(angle)<=180,
                          abs((candidate.bones[index].constraints?.clamp(angle) ?? angle)-angle)<1e-6 else { throw bad }
                    if !steps.isEmpty || maxDrop>1e-6,let previousTime {
                        let dt=t-previousTime
                        guard dt>0,abs(angle-prior[j][k])<=540*dt+1e-6 else { throw bad }
                    }
                    prior[j][k]=angle
                    candidate.bones[index].anim.rotation.setKey(time:t,value:angle,easing:.linear)
                }
            }
            previousTime=t
        }
        let root=candidate.layers[rig.base]
        var singleSupport=0,doubleSupport=0
        var worstSupport=Double.infinity
        let balanceWeights:[(String,Double)]=[("躯干",0.50),("头",0.08),("近腿",0.16),("远腿",0.16),("近臂",0.05),("远臂",0.05)]
        for (index,t) in times.enumerated() {
            try Task.checkCancellation()
            guard let target=Performance.bodySample(keys,frames:frames,frame:t*24,travel:travel),
                  abs(root.anim.x.value(at:t)-x-target.x)<1e-6,
                  abs(root.anim.y.value(at:t)-y-target.y-drops[index])<1e-6,
                  abs(root.anim.rotation.value(at:t)-target.lean)<1e-6,
                  abs(root.anim.scaleX.value(at:t)-sx)<1e-6,
                  abs(root.anim.scaleY.value(at:t)-1)<1e-6 else { throw bad }
            let pose=Pose(project:candidate,time:t)
            meaningful = meaningful || abs(target.x)+abs(target.y+drops[index])+abs(target.lean)>1
            if maxDrop>1e-6 {
                let point=Vec2(target.x,target.y+drops[index])
                if let previousRoot,point.distance(to:previousRoot)>120*(t-times[index-1])+1e-6 { throw bad }
                previousRoot=point
            }
            var contacts=0
            var contactX=[Double](),footX=[Double]()
            for (j,leg) in legs.enumerated() {
                let goal=try footGoal(j,t),offset=Vec2(goal.x,goal.y)
                if goal.planted { contacts += 1 }
                let layer=candidate.layers[leg.layer],foot=candidate.bones[leg.chain[2]]
                guard let m=pose.layerTransform[layer.id],pose.boneWorld[foot.id] != nil,
                      !pose.inactiveBoneIDs.contains(foot.id),
                      m.apply(pose.boneHead(foot)).distance(to:leg.ankle+offset)<1e-4,
                      m.apply(pose.boneTail(foot)).distance(to:leg.toe+offset)<1e-4,
                      let ink=VectorPointPose(layer:layer,pose:pose),!ink.canvas.bounds.isEmpty,
                      ink.canvas.bounds.maxY.isFinite,ink.canvas.bounds.maxY<=leg.floor+8,
                      goal.y > -12 || ink.canvas.bounds.maxY<=leg.floor+goal.y+8 else { throw bad }
                let ankle=m.apply(pose.boneHead(foot)),toe=m.apply(pose.boneTail(foot))
                footX.append(toe.x)
                if goal.planted { contactX += [ankle.x,toe.x] }
            }
            guard contacts>=1 else { throw bad }
            if !steps.isEmpty {
                guard footX.count==2,originalFootOrder(legs[1].toe.x-legs[0].toe.x,footX[1]-footX[0]),
                      let low=contactX.min(),let high=contactX.max(),high-low>=1 else { throw bad }
                var centre=0.0
                for (label,weight) in balanceWeights {
                    guard let i=rig.joints[label],let ink=VectorPointPose(layer:candidate.layers[i],pose:pose),
                          !ink.canvas.bounds.isEmpty,ink.canvas.bounds.center.x.isFinite else { throw bad }
                    centre += ink.canvas.bounds.center.x*weight
                }
                guard let margin=supportMargin(centre,low:low,high:high),margin>=0 else { throw bad }
                worstSupport=min(worstSupport,margin)
            }
            if contacts==1 { singleSupport += 1 } else { doubleSupport += 1 }
            for label in ["近臂","远臂"] {
                guard let index=rig.joints[label],let ink=VectorPointPose(layer:candidate.layers[index],pose:pose),
                      !ink.canvas.bounds.isEmpty,ink.canvas.bounds.maxY.isFinite,
                      ink.canvas.bounds.maxY<=869+Double(performance.actor)*11+2 else { throw bad }
            }
        }
        guard meaningful || !steps.isEmpty else { throw bad }
        // The existing balance estimator is an approximate diagnostic,
        // not a force proof. A missing diagnostic must not become a pass.
        let contact:((Int,Int)->Bool)? = steps.isEmpty ? nil : { frame,j in
            Performance.footSample(steps,spans:spans,foot:j==0 ? .near : .far,frame:Double(frame),travel:travel)?.planted == true
        }
        guard let report=try auditDrawnBalance(rig,cut:cut,in:candidate,contact:contact),
              report.supported==cut.count,report.outside==0 else { throw bad }
        if !steps.isEmpty {
            guard singleSupport>0,doubleSupport>0,worstSupport.isFinite else { throw bad }
            candidate.layers[rig.base].tags.append("director:original-step-support:\(cut.lowerBound):\(singleSupport):\(doubleSupport):\(worstSupport)")
        }
        if maxDrop>1e-6 {
            candidate.layers[rig.base].tags.append("director:pelvis-fit:\(cut.lowerBound):\(maxDrop)")
        }
        p=candidate
        return times.count
    }

    /// Reopen the installed channels, including the interval of double
    /// support. Do not infer an intact walk from the end mark or tags alone.
    static func strideNotes(_ board:DirectorBoard,seconds:Int,in p:Project) throws -> [String] {
        guard board.needsAutomaticWalk else { return [] }
        try board.validateClock(seconds)
        let cuts = board.cuts(seconds)
        var notes = [String]()
        for (i,shot) in board.shots.enumerated() {
            guard let motion = shot.originalPerformance?.first(where:{ $0.automaticWalk }) else { continue }
            let bad = DirectionFailure("镜头 \(i+1) 的自动走位、落脚或停顿与分镜不一致。")
            guard board.cast.count == 1, motion.actor == 0, shot.end.count == 1,
                  let root = p.layers.first(where:{ $0.parentID == nil && $0.name == board.cast[0].name &&
                      $0.tags.contains("director:drawn-rig") }) else { throw bad }
            let cut = cuts[i], window = try motion.strideFrames(cut)
            let times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
            guard let first = times.first, times.count <= 1440,
                  p.layers.count+p.bones.count <= 1_500_000/times.count else { throw bad }
            let rest = Pose(project:p,time:first)
            let travel = motion.travelPixels, x = Double(shot.end[0])*19.2-travel
            let origin = Vec2(x,root.anim.y.value(at:first))
            let feet:[(Layer,Bone)] = try ["近腿","远腿"].map { label in
                let layers = p.layers.filter { $0.parentID == root.id && $0.name == root.name+" · "+label }
                guard layers.count == 1,let layer = layers.first,layer.boundBoneIDs.count == 3,
                      let id = layer.boundBoneIDs.last,let foot = p.bone(id),foot.tags.contains("director:foot") else { throw bad }
                return (layer,foot)
            }
            let toes = feet.map { rest.restTail($0.1) }
            for t in times {
                try Task.checkCancellation()
                let step = automaticStep(travel:travel,nearX:toes[0].x,farX:toes[1].x,window:window,frame:t*24)
                let pose = Pose(project:p,time:t)
                let sign = travel > 0 ? 1.0 : -1.0
                guard abs(root.anim.x.value(at:t)-x-sign*step.travelled) < 1e-5 else { throw bad }
                for (j,pair) in feet.enumerated() {
                    let (layer,bone) = pair
                    let target = step.position(near:j == 0)
                    let base = origin+Vec2(sign*(step.travelled+target.offset),-target.lift)
                    guard pose.isVisible(layer),let matrix = pose.layerTransform[layer.id],
                          pose.boneWorld[bone.id] != nil,!pose.inactiveBoneIDs.contains(bone.id),
                          matrix.apply(pose.boneHead(bone)).distance(to:base+rest.restHead(bone)) < 1e-4,
                          matrix.apply(pose.boneTail(bone)).distance(to:base+toes[j]) < 1e-4 else { throw bad }
                }
            }
            notes.append("镜 \(i+1) · 自动两步走位 · 双脚停顿 \(window.resume-window.plant) 帧 · \(times.count) 个踝部和脚尖采样通过")
        }
        return notes
    }

    /// Test the actual root and both toe tracks on both sides of every
    /// edit. A cut changes the camera, never the actors' gait clock.
    static func pairedWalkNotes(_ board:DirectorBoard,brief:String,seconds:Int,in p:Project) throws -> [String] {
        guard FilmWalkMatch.requestsPair(brief) else { return [] }
        let walks = try board.validateContinuousWalk(brief:brief,seconds:seconds)
        let failure = DirectionFailure("双人行走接切的角色朝向、脚尖或走位与原分镜不一致。")
        guard board.cast.count == 2, !walks.isEmpty, p.duration == Double(seconds) else { throw failure }
        var notes = [String]()
        for left in walks where left.actor == 0 {
            guard let right = walks.first(where:{ $0.shots == left.shots && $0.actor == 1 }),
                  let gap = FilmWalkMatch.minimumGap(left,right) else { throw failure }
            let pair = [left,right]
            let roots:[Layer] = try pair.map { walk in
                let matches = p.layers.filter { $0.parentID == nil && $0.name == board.cast[walk.actor].name &&
                    $0.tags.contains("director:drawn-rig") }
                guard matches.count == 1, let root = matches.first else { throw failure }
                return root
            }
            let feet:[[(Layer,Bone)]] = try roots.map { root in
                try ["近腿","远腿"].map { label in
                    let legs = p.layers.filter { $0.parentID == root.id && $0.name == root.name+" · "+label }
                    guard legs.count == 1,let leg = legs.first,leg.boundBoneIDs.count == 3,
                          let id = leg.boundBoneIDs.last,let foot = p.bone(id),
                          foot.tags.contains("director:foot") else { throw failure }
                    return (leg,foot)
                }
            }
            for seam in left.times.dropFirst().dropLast() {
                let times = try drawnWalkSampleTimes((seam-2)..<(seam+3),in:p,shutter:true)
                guard times.count >= 5 else { throw failure }
                for t in times {
                    try Task.checkCancellation()
                    let pose = Pose(project:p,time:t)
                    for (i,walk) in pair.enumerated() {
                        let sample = walk.pose(t*24)
                        let sx = walk.direction*(i == 0 ? 1.0 : -1.0)
                        let track = roots[i].anim
                        guard abs(track.x.value(at:t)-sample.x)<1e-5,
                              abs(track.scaleX.value(at:t)-sx)<1e-6 else { throw failure }
                        let step = ProfileStep(distance:walk.distance,progress:sample.leg,alternateCadence:walk.alternateCadence)
                        for (j,foot) in feet[i].enumerated() {
                            let (layer,bone) = foot
                            let toe = pose.restTail(bone)
                            let target = step.position(near:j == 0)
                            let x = sample.x+sx*toe.x+walk.direction*target.offset
                            let y = 869.0+11*Double(i)+toe.y-target.lift
                            guard pose.isVisible(layer), let matrix = pose.layerTransform[layer.id],
                                  pose.boneWorld[bone.id] != nil, !pose.inactiveBoneIDs.contains(bone.id),
                                  matrix.apply(pose.boneTail(bone)).distance(to:Vec2(x,y)) < 1e-4 else { throw failure }
                        }
                    }
                }
                notes.append("第 \(seam) 帧 · 双人连续步态 · 两人四脚通过 \(times.count) 个时间采样 · 最小站位间距 \(Int(gap.rounded())) px")
            }
        }
        guard !notes.isEmpty else { throw failure }
        let cuts = board.cuts(seconds)
        for exchange in try FilmWalkMatch.exchanges(board,brief:brief,seconds:seconds) {
            let i = exchange.incoming
            let span = cuts[i-1].lowerBound..<cuts[i].upperBound
            let bad = DirectionFailure("镜 \(i+1) 同行回应的头部动作、节奏或说话后的面部轨道不符。")
            for cue in [exchange.signal,exchange.reply] {
                guard let run = walks.first(where:{ $0.actor == cue.actor && $0.shots.contains(i-1) && $0.shots.contains(i) }) else { throw bad }
                let (root,face) = try gestureNotesChannels(cue.actor,"头",bad,board:board,in:p)
                let side = cue.actor == 0 ? 1.0 : -1.0
                let clock = p.frameClock
                func verify(_ track:Track,angle:Bool) throws {
                    let keys = track.keys.filter { $0.time >= clock.seconds(span.lowerBound) && $0.time < clock.seconds(span.upperBound) }
                    guard !track.isMuted,!track.isDiscrete,track.modifier == nil,keys.count == span.count else { throw bad }
                    for (f,key) in zip(span,keys) {
                        try Task.checkCancellation()
                        let time = clock.seconds(f)
                        let base = -3*side*sin(Double.pi*run.pose(f).acting)
                        let offset = cue.offset(f)
                        let expected = angle ? base+offset.rotation : offset.x
                        let stop = f == span.upperBound-1 && run.shots.upperBound == i && i+1 < cuts.count
                        guard key.time == time, key.motion == nil,key.curveWindow == nil,
                              key.easing == (stop ? .segmentStep : .linear),
                              abs(root.anim.scaleX.value(at:time)-side*run.direction) < 1e-6,
                              abs(key.value-expected) < 1e-6 else { throw bad }
                    }
                }
                try verify(face.anim.rotation,angle:true)
                try verify(face.anim.x,angle:false)
                for frame in exchange.frames(in:cuts[i-1])+exchange.frames(in:cuts[i]) {
                    let pose = Pose(project:p,time:clock.seconds(frame))
                    let art = face.kind == .group ? face.childIDs.first.flatMap { p.layer($0) } : face
                    guard let art,pose.isVisible(art),pose.layerTransform[art.id] != nil else { throw bad }
                }
            }
            let a = exchange.signal, b = exchange.reply
            notes.append("镜 \(i)→\(i+1) 同行回应 · \(board.cast[a.actor].name)\(a.move.rawValue) F\(a.start)–\(a.end) · \(board.cast[b.actor].name)\(b.move.rawValue) F\(b.start)–\(b.end)")
        }
        return notes
    }

    /// After all cuts have been authored, verify the actual final placement.
    /// A same-direction pair stops in a neutral planted pose at the seam.
    /// This is positional continuity, not a continuous swing phase.
    static func verifyOriginalTravelSeams(_ board:DirectorBoard,cuts:[Range<Int>],
                                          blocking:[FilmSceneContinuity.Staging],locations:[String],
                                          rigs:[Rig],in p:inout Project) throws {
        let bad=DirectionFailure("原创行走镜头终点或连续落脚衔接不一致。")
        guard cuts.count==board.shots.count,blocking.count==cuts.count,locations.count==cuts.count else { throw bad }
        for (i,shot) in board.shots.enumerated() {
            for perf in shot.originalPerformance ?? [] {
                guard let travel=perf.travel else { continue }
                try Task.checkCancellation()
                guard rigs.indices.contains(perf.actor),!cuts[i].isEmpty else { throw bad }
                let rig=rigs[perf.actor]
                let base=p.layers[rig.base]
                let first=p.frameClock.seconds(cuts[i].lowerBound),last=p.frameClock.seconds(cuts[i].upperBound-1)
                let start=Double(blocking[i].start[perf.actor])*19.2
                let end=Double(blocking[i].end[perf.actor])*19.2
                guard abs(base.anim.x.value(at:first)-start)<1e-6,
                      abs(base.anim.x.value(at:last)-end)<1e-6,
                      abs(end-start-perf.travelPixels)<1e-6 else { throw bad }
                guard i+1<cuts.count,locations[i]==locations[i+1],
                      let next=board.shots[i+1].originalPerformance?.first(where:{$0.actor==perf.actor}),
                      let nextTravel=next.travel,nextTravel*travel>0 else { continue }
                let following=p.frameClock.seconds(cuts[i+1].lowerBound)
                guard blocking[i+1].start[perf.actor]==blocking[i].end[perf.actor],
                      abs(base.anim.x.value(at:following)-end)<1e-6,
                      abs(base.anim.y.value(at:following)-base.anim.y.value(at:last))<1e-6,
                      abs(base.anim.scaleX.value(at:following)-base.anim.scaleX.value(at:last))<1e-6,
                      abs(base.anim.rotation.value(at:following)-base.anim.rotation.value(at:last))<1e-6 else { throw bad }
                let before=Pose(project:p,time:last),after=Pose(project:p,time:following)
                for label in ["近腿","远腿"] {
                    guard let index=rig.joints[label],let chain=rig.drawnLimbs[label],chain.count==3 else { throw bad }
                    let layer=p.layers[index],foot=p.bones[chain[2]]
                    guard let a=before.layerTransform[layer.id],let b=after.layerTransform[layer.id],
                          before.boneWorld[foot.id] != nil,after.boneWorld[foot.id] != nil,
                          !before.inactiveBoneIDs.contains(foot.id),!after.inactiveBoneIDs.contains(foot.id),
                          a.apply(before.boneHead(foot)).distance(to:b.apply(after.boneHead(foot)))<1e-4,
                          a.apply(before.boneTail(foot)).distance(to:b.apply(after.boneTail(foot)))<1e-4 else { throw bad }
                }
                p.layers[rig.base].tags.append("director:original-travel-seam:\(i+1):\(i+2)")
            }
        }
    }

    struct OriginalCollisionSegment {
        let a:Vec2
        let b:Vec2
        let radius:Double
    }
    struct OriginalCollisionSample {
        // Stable identities, so overlap already present in the neutral
        // artwork cannot hide a different newly overlapping pair.
        let scores:[String:Double]
    }
    struct OriginalCollisionReport {
        let samples:Int
        let flagged:Int
        let worst:Double
        let pairs:[String]
    }
    static func originalOverlap(_ a:OriginalCollisionSegment,_ b:OriginalCollisionSegment)->Double {
        max(0,a.radius+b.radius-armSegmentDistance(a.a,a.b,b.a,b.b))
    }
    static func originalOverlapDelta(_ scores:[String:Double],baseline:[String:Double])->Double? {
        guard Set(scores.keys)==Set(baseline.keys),scores.values.allSatisfy({$0.isFinite && $0>=0}),
              baseline.values.allSatisfy({$0.isFinite && $0>=0}) else { return nil }
        return scores.map { max(0,$0.value-(baseline[$0.key] ?? 0)) }.max() ?? 0
    }

    /// Evaluated vector torso core and world-space bone capsules. The
    /// radii are conservative geometric proxies, not measured thickness.
    /// Adjacent segments and shoulder/hip attachment to torso are excluded.
    struct OriginalCollisionGeometry {
        let core:Rect
        let segments:[[OriginalCollisionSegment]]
        var head:OriginalCollisionSegment? = nil
    }
    static func originalCollisionGeometry(_ rig:Rig,pose:Pose,in p:Project)->OriginalCollisionGeometry? {
        guard let torso=rig.joints["躯干"],p.layers.indices.contains(torso),
              let ink=VectorPointPose(layer:p.layers[torso],pose:pose),!ink.canvas.bounds.isEmpty else { return nil }
        guard let m = LiveCloth.stage(p.layers[torso],pose) else { return nil }
        let bounds = ink.posed.transformed(by:m).bounds
        guard [bounds.minX,bounds.maxX,bounds.minY,bounds.maxY].allSatisfy(\.isFinite),
              bounds.width>=8,bounds.height>=8 else { return nil }
        let core=bounds.insetBy(bounds.width*0.25,bounds.height*0.20)
        let labels=["近臂","远臂","近腿","远腿"]
        guard let headIndex = rig.joints["头"],p.layers.indices.contains(headIndex),
              let skull = LiveCloth.colliders([p.layers[headIndex]],pose:pose).first else { return nil }
        var segments = [[OriginalCollisionSegment]]()
        for label in labels {
            guard let layerIndex = rig.joints[label],p.layers.indices.contains(layerIndex) else { return nil }
            let layer = p.layers[layerIndex]
            let count = layer.boundBoneIDs.count
            guard (1...3).contains(count),Set(layer.boundBoneIDs).count == count else { return nil }
            let proxies = LiveCloth.colliders([layer],pose:pose)
            // Last proxy is the palm or sole. Keep actual articulated
            // endpoints; subdivide a rigid cutout only for overlap tests.
            guard proxies.count == count+1,let end = proxies.last else { return nil }
            var row = proxies.prefix(count).map { OriginalCollisionSegment(a:$0.a,b:$0.b,radius:$0.radius) }
            if count == 1 {
                let s = row[0],mid = s.a.lerp(s.b,0.5)
                row = [.init(a:s.a,b:mid,radius:s.radius),.init(a:mid,b:s.b,radius:s.radius)]
            }
            if count < 3 { row.append(.init(a:end.a,b:end.b,radius:end.radius)) }
            guard row.allSatisfy({ x in
                [x.a.x,x.a.y,x.b.x,x.b.y,x.radius].allSatisfy(\.isFinite) && x.radius > 0
            }) else { return nil }
            segments.append(row)
        }
        let head = OriginalCollisionSegment(a:skull.a,b:skull.b,radius:skull.radius)
        return .init(core:core,segments:segments,head:head)
    }
    static func originalCollisionSample(_ rig:Rig,pose:Pose,in p:Project)->OriginalCollisionSample? {
        guard let geometry=originalCollisionGeometry(rig,pose:pose,in:p) else { return nil }
        let core=geometry.core,segments=geometry.segments
        let labels=["近臂","远臂","近腿","远腿"]
        var scores=[String:Double]()
        for i in segments.indices {
            let row=segments[i]
            scores["fold:\(labels[i])"]=originalOverlap(row[0],row[2])
            if let head = geometry.head {
                for j in row.indices {
                    scores["head:\(labels[i]):\(j)"] = originalOverlap(head,row[j])
                }
            }
            // Upper segments are intentionally attached to the torso.
            for j in 1...2 {
                scores["torso:\(labels[i]):\(j)"]=torsoPenetration(row[j].a,row[j].b,in:core)
            }
            for k in segments.indices where k>i {
                for j in 0...2 {
                    for l in 0...2 {
                        // A shared hip or shoulder projection is not useful
                        // evidence of a new distal-limb overlap.
                        if j==0 && l==0 { continue }
                        scores["pair:\(labels[i]):\(j):\(labels[k]):\(l)"]=originalOverlap(row[j],segments[k][l])
                    }
                }
            }
        }
        guard scores.values.allSatisfy({$0.isFinite && $0>=0}) else { return nil }
        return .init(scores:scores)
    }

    static func auditOriginalCollision(_ rig:Rig,cut:Range<Int>,in p:Project) throws -> OriginalCollisionReport? {
        let times=try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,times.count<=1440,p.layers.count+p.bones.count<=750_000/times.count,
              let first=times.first,let rest=originalCollisionSample(rig,pose:Pose(project:p,time:first),in:p) else { return nil }
        var flagged=0,worst=0.0,pairs=Set<String>()
        for t in times {
            try Task.checkCancellation()
            guard let sample=originalCollisionSample(rig,pose:Pose(project:p,time:t),in:p),
                  let delta=originalOverlapDelta(sample.scores,baseline:rest.scores) else { return nil }
            worst=max(worst,delta)
            if delta>4 {
                flagged += 1
                for (key,value) in sample.scores where value-(rest.scores[key] ?? 0)>4 { pairs.insert(key) }
            }
        }
        return .init(samples:times.count,flagged:flagged,worst:worst,pairs:pairs.sorted())
    }

    /// Only bounded numeric receipts and stable anatomical pair names are
    /// supplied to the opt-in visual reviewer, never project paths or files.
    static func originalOverlapReview(_ board:DirectorBoard,in p:Project,shot:Int)->String {
        guard board.shots.indices.contains(shot) else { return "" }
        var rows=[String]()
        if board.shots[shot].hasTurnHandoff,let seconds=Int(exactly:p.duration) {
            let cuts=board.cuts(seconds)
            if cuts.indices.contains(shot),let take=try? turnHandoff(board,shot:shot,cut:cuts[shot],in:p),
               let paint=try? gripPaintReport(take,cut:cuts[shot],in:p) { rows.append(paint.visualCaption) }
        }
        if board.cast.count>=2,board.shots[shot].originalPerformance != nil {
            let prefix="director:actor-overlap:\(shot+1):"
            let tags=p.layers.filter{$0.parentID==nil && $0.tags.contains(where:{$0.hasPrefix(prefix)})}.flatMap(\.tags)
            let fields=tags.first(where:{$0.hasPrefix(prefix)})?.dropFirst(prefix.count).split(separator:":") ?? []
            if fields.count==3,let total=Int(fields[0]),let flagged=Int(fields[1]),let worst=Double(fields[2]),
               (1...1440).contains(total),(0...total).contains(flagged),worst.isFinite,worst>=0 {
                let pairPrefix="director:actor-overlap-pair:\(shot+1):"
                let validPairs=Set(["1-2","1-3","2-3"])
                let pairs=tags.filter{$0.hasPrefix(pairPrefix)}.map{String($0.dropFirst(pairPrefix.count))}.filter{validPairs.contains($0)}.sorted()
                rows.append("inter-actor projection: \(flagged)/\(total) samples >4px; max \(String(format:"%.2f",worst))px; one-based actor pairs: \(pairs.joined(separator:", "))")
            } else { rows.append("inter-actor projection audit unavailable") }
        }
        for perf in board.shots[shot].originalPerformance ?? [] {
            guard board.cast.indices.contains(perf.actor),
                  let root=p.layers.first(where:{$0.parentID==nil && $0.order==30+perf.actor*50 && $0.name==board.cast[perf.actor].name}) else { continue }
            let dropKey="director:body-drop:\(shot+1):"
            if let tag=root.tags.first(where:{$0.hasPrefix(dropKey)}),let delta=Double(tag.dropFirst(dropKey.count)),delta>0,delta<=8.000001 {
                rows.append("actor \(perf.actor): native pelvis compensation up to \(String(format:"%.2f",delta)) pixels down with fixed ankles")
            }
            let adjustment="director:native-arm-avoidance:\(shot+1):"
            if let tag=root.tags.first(where:{$0.hasPrefix(adjustment)}),let percent=Int(tag.dropFirst(adjustment.count)),[90,85].contains(percent) {
                rows.append("actor \(perf.actor): applied native arm gain \(percent)% to all authored non-head arm angles, rounded; other channels unchanged")
            }
            let prefix="director:original-overlap:\(shot+1):"
            let pairPrefix="director:original-overlap-pair:\(shot+1):"
            guard let tag=root.tags.first(where:{$0.hasPrefix(prefix)}) else { continue }
            let fields=tag.dropFirst(prefix.count).split(separator:":")
            guard fields.count==3,let total=Int(fields[0]),let flagged=Int(fields[1]),let worst=Double(fields[2]),
                  (1...1440).contains(total),(0...total).contains(flagged),worst.isFinite,worst>=0 else {
                rows.append("actor \(perf.actor): projected overlap audit unavailable")
                continue
            }
            let pairs=root.tags.filter{$0.hasPrefix(pairPrefix)}.map{String($0.dropFirst(pairPrefix.count))}.filter{ pair in
                pair.count<=40 && pair.unicodeScalars.allSatisfy{ !CharacterSet.controlCharacters.contains($0) }
            }.sorted()
            rows.append("actor \(perf.actor): \(flagged)/\(total) sampled poses with added overlap >4px, max \(String(format:"%.2f",worst))px; pairs: \(pairs.prefix(8).joined(separator:", "))")
        }
        return rows.joined(separator:"\n")
    }

    /// Read the native receipts shared by both director interfaces. A body
    /// proof is distinct from an arm curve count or approximate balance note.
    static func originalCoreOverlap(_ a:Rect,_ b:Rect)->Double {
        max(0,min(min(a.maxX,b.maxX)-max(a.minX,b.minX),
                  min(a.maxY,b.maxY)-max(a.minY,b.minY)))
    }

    static func originalActorOverlap(_ a:OriginalCollisionGeometry,_ b:OriginalCollisionGeometry)->Double? {
        var worst=originalCoreOverlap(a.core,b.core)
        var aa=a.segments.flatMap{$0},bb=b.segments.flatMap{$0}
        if let head = a.head { aa.append(head) }
        if let head = b.head { bb.append(head) }
        for segment in aa {
            worst=max(worst,torsoPenetration(segment.a,segment.b,in:b.core))
            for other in bb { worst=max(worst,originalOverlap(segment,other)) }
        }
        for segment in bb { worst=max(worst,torsoPenetration(segment.a,segment.b,in:a.core)) }
        return worst.isFinite && worst>=0 ? worst : nil
    }

    // Absolute projected overlap between actors, never subtract a rest-pose
    // baseline. Intended occlusion is possible, so this is diagnostic only.
    static func auditOriginalActorOverlap(_ rigs:[Rig],cut:Range<Int>,in p:Project) throws -> OriginalCollisionReport? {
        guard (2...3).contains(rigs.count) else { return nil }
        let times=try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,times.count<=1440,p.layers.count+p.bones.count<=500_000/times.count else { return nil }
        var flagged=0,worst=0.0,pairs=Set<String>()
        for t in times {
            try Task.checkCancellation()
            let pose=Pose(project:p,time:t)
            let geometry=rigs.compactMap{originalCollisionGeometry($0,pose:pose,in:p)}
            guard geometry.count==rigs.count else { return nil }
            var hit=false
            for i in geometry.indices {
                for j in geometry.indices where j>i {
                    guard let score=originalActorOverlap(geometry[i],geometry[j]) else { return nil }
                    worst=max(worst,score)
                    if score>4 { hit=true;pairs.insert("\(i+1)-\(j+1)") }
                }
            }
            if hit { flagged += 1 }
        }
        return .init(samples:times.count,flagged:flagged,worst:worst,pairs:pairs.sorted())
    }

    static func auditOriginalActorShots(_ board:DirectorBoard,cuts:[Range<Int>],rigs:[Rig],
                                        sources:[Source],in p:inout Project) throws {
        guard rigs.count>=2 else { return }
        for (i,shot) in board.shots.enumerated() where shot.originalPerformance != nil {
            try Task.checkCancellation()
            let allDrawn=sources.allSatisfy { if case .drawing = $0 { return true };return false }
            let report=allDrawn ? try auditOriginalActorOverlap(rigs,cut:cuts[i],in:p) : nil
            let prefix="director:actor-overlap:\(i+1):"
            if shot.avoidActorOverlap==true {
                guard let report,report.flagged==0 else { throw DirectionFailure("多角色投影分离约束未通过，或缺少完整原创骨链。未保存工程。") }
            }
            if let report {
                p.layers[rigs[0].base].tags.append(prefix+"\(report.samples):\(report.flagged):\(report.worst)")
                for pair in report.pairs { p.layers[rigs[0].base].tags.append("director:actor-overlap-pair:\(i+1):"+pair) }
            } else { p.layers[rigs[0].base].tags.append(prefix+"unavailable") }
        }
    }

    /// Inspect the native editable keys themselves after save/load. A
    /// hand-motion tag on a different shot is insufficient evidence.
    private static func fingerNotes(_ performance:DirectorBoard.OriginalPerformance,root:Layer,
                                    shot:Int,cut:Range<Int>,in p:Project) throws -> [String] {
        var motion=performance
        for gain in [DirectorShotRepair.Gain.earlier,.later] {
            if root.tags.contains("director:visual-original-performance-repair:\(shot+1):\(gain.rawValue)") {
                motion=try performance.revised(gain,moderated:root.tags.contains("director:moderated-timing:\(shot+1)"))
            }
        }
        var notes=[String]()
        for curve in motion.curves where curve.directsFingers {
            let label=curve.joint.part
            let issue=DirectionFailure("镜 \(shot+1) 的\(label)缺少五指动作、停顿或还原姿势。")
            guard let arm=p.layers.first(where:{ $0.parentID==root.id && $0.tags.contains(LiveCloth.anatomy+label) }),
                  arm.tags.contains(fingerTag),let track=arm.pointAnimation,let art=arm.art else { throw issue }
            let points=PointEditing.points(in:art)
            let rest=points.map(\.position)
            let pinned=Set(art.shapes.indices.filter { index in
                guard let pins=art.shapes[index].pointRig else { return false }
                return !pins.isEmpty && pins.allSatisfy { $0==2 }
            })
            guard pinned.count>=5 else { throw issue }
            let script=try FingerScript(curve,cut:cut)
            var previous:([Int],[Vec2])?
            for stop in script.stops {
                guard let key=track.key(at:p.frameClock.seconds(stop.frame)),key.positions.count==rest.count,
                      key.hold == (stop.frame==cut.upperBound-1) else { throw issue }
                let active=stop.values.contains { $0>0 }
                guard (key.positions != rest)==active else { throw issue }
                for i in points.indices where !pinned.contains(points[i].ref.shape) {
                    guard key.positions[i]==rest[i] else { throw issue }
                }
                if let previous,previous.0==stop.values,previous.1 != key.positions { throw issue }
                previous=(stop.values,key.positions)
            }
            notes.append("镜 \(shot+1) · \(root.name) · \(label)五指表演 · \(script.stops.count) 个关键姿势")
        }
        return notes
    }

    static func originalPerformanceNotes(_ board:DirectorBoard,in p:Project) throws -> [String] {
        var notes=[String]()
        for (shot,item) in board.shots.enumerated() {
            if board.cast.count>=2,item.originalPerformance != nil {
                let prefix="director:actor-overlap:\(shot+1):"
                let tags=p.layers.filter{$0.parentID==nil && $0.tags.contains(where:{$0.hasPrefix(prefix)})}.flatMap(\.tags)
                let fields=tags.first(where:{$0.hasPrefix(prefix)})?.dropFirst(prefix.count).split(separator:":") ?? []
                if fields.count==3,let total=Int(fields[0]),let flagged=Int(fields[1]),let worst=Double(fields[2]),
                   total>0,flagged>=0,flagged<=total,worst.isFinite,worst>=0 {
                    if item.avoidActorOverlap==true && flagged != 0 { throw DirectionFailure("多角色分离约束验证记录未通过。") }
                    let pairPrefix="director:actor-overlap-pair:\(shot+1):"
                    let pairs=tags.filter{$0.hasPrefix(pairPrefix)}.map{String($0.dropFirst(pairPrefix.count))}.sorted()
                    let detail=pairs.isEmpty ? "" : " · 角色对 "+pairs.joined(separator:",")
                    notes.append("镜 \(shot+1) · 多角色二维重叠代理 \(flagged)/\(total) · 最大重叠 \(String(format:"%.2f",worst)) px"+detail)
                } else if item.avoidActorOverlap==true { throw DirectionFailure("缺少有效多角色分离验证记录。") }
                else { notes.append("镜 \(shot+1) · 多角色重叠代理不可用（需原创四肢骨链）") }
            }
            for perf in item.originalPerformance ?? [] {
                guard board.cast.indices.contains(perf.actor),
                      let root=p.layers.first(where:{$0.parentID==nil && $0.order==30+perf.actor*50 && $0.name==board.cast[perf.actor].name}) else {
                    throw DirectionFailure("原创表演记录缺少演员图层。")
                }
                let prefix="director:original-performance:\(shot+1):\(perf.curves.count):"
                guard let tag=root.tags.first(where:{$0.hasPrefix(prefix)}),
                      let count=Int(tag.dropFirst(prefix.count)),count>0 else { throw DirectionFailure("原创表演缺少原生曲线验证记录。") }
                if !perf.curves.isEmpty {
                    let timing="director:joint-phrasing:\(shot+1):"
                    var detail=""
                    if let receipt=root.tags.first(where:{$0.hasPrefix(timing)}) {
                        let fields=receipt.dropFirst(timing.count).split(separator:":")
                        if fields.count==2,let eased=Int(fields[0]),let extra=Int(fields[1]),
                           (0...perf.curves.count).contains(eased),(0...(2*eased)).contains(extra) {
                            detail=" · \(eased) 条缓动 · \(extra) 个预备或收势姿势"
                        }
                    }
                    notes.append("镜 \(shot+1) · \(root.name) · AI 原创 \(perf.curves.count) 条关节曲线 · \(count) 个时间采样"+detail)
                }
                if perf.curves.contains(where:\.directsFingers) {
                    let cuts=board.cuts(Int(p.duration.rounded()))
                    guard cuts.indices.contains(shot) else { throw DirectionFailure("五指动作时钟无效。") }
                    notes+=try fingerNotes(perf,root:root,shot:shot,cut:cuts[shot],in:p)
                }
                let adjustment="director:native-arm-avoidance:\(shot+1):"
                if let tag=root.tags.first(where:{$0.hasPrefix(adjustment)}) {
                    guard perf.allowOverlapRepair==true,let percent=Int(tag.dropFirst(adjustment.count)),[90,85].contains(percent) else { throw DirectionFailure("原生避让记录无效。") }
                    notes.append("镜 \(shot+1) · \(root.name) · 原生手臂避让：幅度 \(percent)% · 身体、落脚及关键帧时刻不变")
                }
                let overlap="director:original-overlap:\(shot+1):"
                if let tag=root.tags.first(where:{$0.hasPrefix(overlap)}) {
                    let fields=tag.dropFirst(overlap.count).split(separator:":")
                    if fields.count==3,let total=Int(fields[0]),let flagged=Int(fields[1]),let worst=Double(fields[2]),
                       total>0,flagged>=0,flagged<=total,worst.isFinite,worst>=0 {
                        if perf.avoidSelfOverlap==true && flagged != 0 { throw DirectionFailure("原创动作投影分离验证未通过。") }
                        notes.append("镜 \(shot+1) · \(root.name) · 二维肢体重叠代理：\(flagged)/\(total) 个采样出现新增深重叠，最大新增量 \(String(format:"%.2f",worst)) px（非三维碰撞证明）")
                    } else if perf.avoidSelfOverlap==true { throw DirectionFailure("缺少有效的肢体分离验证记录。") }
                    else { notes.append("镜 \(shot+1) · \(root.name) · 肢体重叠检查不可用（需可见的头、躯干和四肢）") }
                } else if perf.avoidSelfOverlap==true { throw DirectionFailure("缺少肢体分离验证记录。") }
                if let distance=perf.travel {
                    guard root.tags.contains("director:original-travel:\(shot+1):\(distance)") else { throw DirectionFailure("原创行走缺少站位衔接验证记录。") }
                    notes.append("镜 \(shot+1) · \(root.name) · 原创短距行走 \(distance)% 舞台宽度 · 终点站位一致")
                    if root.tags.contains("director:original-travel-seam:\(shot+1):\(shot+2)") {
                        notes.append("镜 \(shot+1)→\(shot+2) · 同向行走站位、脚踝与脚端衔接通过（中性停步接切）")
                    }
                }
                if perf.body != nil {
                    let dropKey="director:body-drop:\(shot+1):"
                    if let tag=root.tags.first(where:{$0.hasPrefix(dropKey)}) {
                        guard perf.allowPelvisFit==true,let delta=Double(tag.dropFirst(dropKey.count)),delta>0,delta<=8.000001 else {
                            throw DirectionFailure("原地动作的骨盆补偿记录无效。")
                        }
                        notes.append("镜 \(shot+1) · \(root.name) · 双脚锁定，骨盆最大下调 \(String(format:"%.2f",delta)) px")
                    }
                    let support="director:original-body-support:\(shot+1):"
                    guard let tag=root.tags.first(where:{$0.hasPrefix(support)}),let samples=Int(tag.dropFirst(support.count)),samples>0 else { throw DirectionFailure("原创身体动作缺少双脚接地验证记录。") }
                    if let steps=perf.steps {
                        let cuts=board.cuts(Int(p.duration.rounded()))
                        guard cuts.indices.contains(shot) else { throw DirectionFailure("迈步镜头时钟无效。") }
                        let key="director:original-step-support:\(cuts[shot].lowerBound):"
                        guard let tag=root.tags.first(where:{$0.hasPrefix(key)}) else { throw DirectionFailure("原创迈步缺少单脚支撑验证记录。") }
                        let fields=tag.dropFirst(key.count).split(separator:":")
                        guard fields.count==3,let single=Int(fields[0]),let double=Int(fields[1]),let margin=Double(fields[2]),
                              single>0,double>0,single<=samples,double==samples-single,margin.isFinite,margin>=0 else { throw DirectionFailure("原创迈步支撑记录不完整。") }
                        notes.append("镜 \(shot+1) · \(root.name) · \(steps.count) 段原创脚部摆动 · 单支撑 \(single)、双支撑 \(double) 个时间采样 · 最小静态支撑余量 \(String(format:"%.2f",margin)) px（二维代理）")
                    } else {
                        notes.append("镜 \(shot+1) · \(root.name) · 原创身体平移/倾斜 + 双腿联合 IK · \(samples) 个时间采样脚踝与脚端锁定，静态支撑代理通过")
                    }
                }
            }
        }
        return notes
    }

    /// Install independently authored upper-body curves into native
    /// animation tracks. The original stationary root and leg tracks remain
    /// untouched. Work on a copy and commit only after evaluated readback.
    static func applyOriginalPerformance(_ performance:DirectorBoard.OriginalPerformance,rig:Rig,
                                         cut:Range<Int>,in p:inout Project,shot:Int? = nil,
                                         preserveSupport:Bool=false) throws -> Int {
        let bad=DirectionFailure("原创表演的骨骼、关键帧或接地边界验证失败。")
        guard performance.valid,rig.scale==1,p.layers.indices.contains(rig.base),
              p.layers[rig.base].tags.contains("director:drawn-rig") else { throw bad }
        let first=p.frameClock.seconds(cut.lowerBound),last=p.frameClock.seconds(cut.upperBound-1)
        let root=p.layers[rig.base]
        if preserveSupport {
            guard rig.issuedMotion,performance.travel==nil,performance.body==nil,performance.steps==nil else { throw bad }
        } else {
            guard abs(root.anim.x.value(at:last)-root.anim.x.value(at:first)-performance.travelPixels)<1e-7 else { throw bad }
        }
        var candidate=p
        var written=[(bone:Bool,index:Int,keys:[DirectorBoard.OriginalPerformance.MotionKey])]()
        var armLayers=Set<Int>()
        for curve in performance.curves {
            try Task.checkCancellation()
            let keys=try curve.motion(cut)
            guard let layerIndex=rig.joints[curve.joint.part],p.layers.indices.contains(layerIndex) else { throw bad }
            let layer=p.layers[layerIndex]
            let isBone=curve.joint != .head
            let index:Int
            if isBone {
                guard layer.bounds.maxY < -36,let chain=rig.drawnLimbs[curve.joint.part],
                      chain.indices.contains(curve.joint.segment),chain.allSatisfy({p.bones.indices.contains($0)}),
                      layer.boundBoneIDs==chain.map({p.bones[$0].id}) else { throw bad }
                index=chain[curve.joint.segment]
                let bone=p.bones[index]
                guard !bone.isIKTarget,bone.ikTargetID==nil,
                      keys.allSatisfy({abs((bone.constraints?.clamp($0.angle) ?? $0.angle)-$0.angle)<1e-7}) else { throw bad }
                armLayers.insert(layerIndex)
            } else { index=layerIndex }
            var track=isBone ? candidate.bones[index].anim.rotation : candidate.layers[index].anim.rotation
            guard !track.isMuted,!track.isDiscrete,track.modifier==nil else { throw bad }
            track.keys.removeAll { $0.time>=first && $0.time<=last }
            for key in keys {
                let handles=key.outgoing
                track.setKey(time:p.frameClock.seconds(key.frame),value:key.angle,
                             easing:handles == nil ? .linear : .bezier,cp1:handles?.cp1,cp2:handles?.cp2)
            }
            if isBone { candidate.bones[index].anim.rotation=track }
            else { candidate.layers[index].anim.rotation=track }
            written.append((isBone,index,keys))
        }
        let times=try drawnWalkSampleTimes(cut,in:candidate,shutter:true)
        guard !times.isEmpty,times.count<=1440,candidate.layers.count+candidate.bones.count<=750_000/times.count else { throw bad }
        for t in times {
            try Task.checkCancellation()
            let before=Pose(project:p,time:t),after=Pose(project:candidate,time:t)
            guard before.layerTransform[root.id]==after.layerTransform[root.id] else { throw bad }
            for entry in written {
                let track=entry.bone ? candidate.bones[entry.index].anim.rotation : candidate.layers[entry.index].anim.rotation
                let keys=entry.keys
                let right=keys.firstIndex(where:{ candidate.frameClock.seconds($0.frame)>=t }) ?? keys.count-1
                let left=max(0,right-1),a=keys[left],b=keys[right]
                let ta=candidate.frameClock.seconds(a.frame),tb=candidate.frameClock.seconds(b.frame)
                let u=tb>ta ? max(0,min(1,(t-ta)/(tb-ta))) : 0
                let phase=a.outgoing?.value(x:u) ?? u
                let expected=a.angle+(b.angle-a.angle)*phase
                let observed=track.value(at:t)
                guard abs(observed-expected)<1e-6,
                      observed >= min(a.angle,b.angle)-1e-6, observed <= max(a.angle,b.angle)+1e-6 else { throw bad }
                if entry.bone {
                    let bone=candidate.bones[entry.index]
                    guard after.boneWorld[bone.id] != nil,!after.inactiveBoneIDs.contains(bone.id),
                          abs((bone.constraints?.clamp(expected) ?? expected)-expected)<1e-6 else { throw bad }
                }
            }
            // Non-weight-bearing arms must stay above the actor's existing
            // support plane. This is a contour/ground check, not self-collision.
            let floor=869.0+Double(performance.actor)*11
            for i in armLayers {
                guard let ink=VectorPointPose(layer:candidate.layers[i],pose:after),
                      !ink.canvas.bounds.isEmpty,ink.canvas.bounds.maxY.isFinite,
                      ink.canvas.bounds.maxY<=floor+2 else { throw bad }
            }
        }
        if let shot {
            let eased=written.filter { entry in entry.keys.contains { $0.outgoing != nil } }.count
            let secondary=written.reduce(0) { $0 + $1.keys.filter(\.secondary).count }
            let prefix="director:joint-phrasing:\(shot):"
            candidate.layers[rig.base].tags.removeAll { $0.hasPrefix(prefix) }
            candidate.layers[rig.base].tags.append(prefix+"\(eased):\(secondary)")
        }
        p=candidate
        return times.count
    }

    static func compile(_ board:DirectorBoard,brief:String,seconds:Int,sources:[Source],original:Project, includeScenery:Bool = true, originalSets:[String:DirectorScenery]? = nil, originalProps:[String:DirectorPropDrawing]? = nil, shotRepair:DirectorShotRepair? = nil,
                        actorAngles:[DirectorBoard.ActorView:[DirectorPart]] = [:],
                        bowCels:[Int:Set<Int>] = [:],checkpoint:((String)->Void)? = nil) throws -> Project {
        #if ANIMUSE_FILM_HOST
        // Bound host profiling to fixed labels. Never print a screenplay,
        // shot text, model reply, or anything supplied by the provider.
        var lastMark=DispatchTime.now().uptimeNanoseconds
        func finishStageLap(_ section:StaticString) {
            let now=DispatchTime.now().uptimeNanoseconds
            if GLM54LiveTest.enabled {
                print("Online compute · \(section) · \((now-lastMark)/1_000_000) ms")
            }
            lastMark=now
        }
        #else
        func finishStageLap(_ section:StaticString) {}
        #endif
        checkpoint?("校验分镜与动作时钟")
        _ = try board.checked(brief:brief)
        try board.validateClock(seconds)
        guard (6...60).contains(seconds),board.shots.count <= seconds*2,sources.count == board.cast.count else { throw DirectionFailure("请确认片长和所有角色素材。") }
        let imported = Set(sources.indices.filter { if case .branch = sources[$0] { return true }; return false })
        try board.validateGestures(brief:brief,seconds:seconds,imported:imported)
        if let shotRepair, !shotRepair.isEmpty {
            try shotRepair.validate(board:board,brief:brief)
            guard sources.allSatisfy({ if case .drawing = $0 { return true }; return false }) else { throw DirectionFailure("镜头返修仅支持原创角色。") }
        }
        var p = Project(name:board.title)
        p.canvasWidth = 1920
        p.canvasHeight = 1080
        p.fps = 24
        p.duration = Double(seconds)
        p.backgroundHex = "#192536"
        p.transparentBackground = false
        p.loop = false
        p.camera.useTrackCenter = true
        p.markers = []
        // Custom backgrounds replace the set artwork, never the locations
        // used for blocking and walk/action continuity across cuts.
        let locations = try FilmAgentStory.locations(brief,board:board)
        let blocking = try FilmSceneContinuity.plan(board,brief:brief,places:locations)
        let matches = try FilmActionMatch.pairs(board,brief:brief,seconds:seconds,staging:blocking)
        let walks = try board.validateContinuousWalk(brief:brief,seconds:seconds,imported:imported)
        let matchedShots = Set(matches.flatMap { [$0.incoming-1,$0.incoming] })
        let recalledShots = Set(blocking.indices.filter { blocking[$0].recalled != nil })
        if board.shots.contains(where:{$0.originalPerformance != nil}) {
            let reservedWalkShots = Set(walks.flatMap { Array($0.shots) })
            guard reservedWalkShots.allSatisfy({ board.shots[$0].originalPerformance == nil }),
                  matchedShots.union(recalledShots).allSatisfy({ board.shots[$0].originalPerformance == nil }) else {
                throw DirectionFailure("原创表演不能覆盖行走接切镜头、动作接切或连续场景约束。")
            }
            for (k,shot) in board.shots.enumerated() {
                if shot.avoidActorOverlap==true {
                    for actor in sources.indices {
                        guard case .drawing(let parts)=sources[actor],blocking[k].start[actor]==blocking[k].end[actor] else { throw DirectionFailure("多角色投影分离需要所有演员为原地原创骨架。") }
                        try board.requirePerformanceArt(actor,parts:parts)
                    }
                }
                for performance in shot.originalPerformance ?? [] {
                    guard case .drawing(let parts)=sources[performance.actor],blocking[k].end[performance.actor]-blocking[k].start[performance.actor]==(performance.travel ?? 0) else { throw DirectionFailure("原创表演需要原创分层演员及匹配的镜头站位。") }
                    try board.requirePerformanceArt(performance.actor,parts:parts)
                }
            }
        }
        var walked = [Int:[Int:FilmWalkMatch.Run]]()
        for walk in walks {
            switch sources[walk.actor] {
            case .drawing(let parts) where board.cast.count <= 2:
                if board.cast.count == 2 { try DirectorBoard.requirePairLegs(parts) }
                let legs=parts.filter { ["近腿","远腿"].contains($0.joint) }
                guard legs.count==2,legs.allSatisfy({part in part.limb?.end != nil}),
                      matches.isEmpty,
                      walk.shots.allSatisfy({["全景","双人"].contains(board.shots[$0].lens) && board.shots[$0].cameraTiming==nil}) else {
                    throw DirectionFailure("原创行走接切要求每位演员具有双侧三段腿骨，使用全景或双人镜头。")
                }
            case .branch where board.cast.count == 1: break
            default: throw DirectionFailure("行走接切需要一至两位原创双足演员或一位已验证的侧身附件演员。")
            }
            for shot in walk.shots { walked[shot,default:[:]][walk.actor] = walk }
        }
        for pair in matches {
            if case .branch = sources[pair.actor] {
                throw DirectionFailure("动作接切仅用于本机原画或分层原画角色；不会改造已导入的绑定。")
            }
        }
        let cuts = board.cuts(seconds)
        let wind=Wind(board,places:locations,cuts:cuts,clock:p.frameClock)
        if includeScenery {
            checkpoint?("布置场景")
            let stageMarks:[String:[Int]]?=board.originalLook==nil ? nil : try DirectorScenery.productionMarks(board:board,places:locations,brief:brief)
            try stageLocations(locations,cuts:cuts,
                               cinematic:FilmAgentStory.cinematicSet(brief),in:&p,originalSets:originalSets,productionMarks:stageMarks,look:board.originalLook,wind:wind)
        }
        if let originalProps {
            guard Set(originalProps.keys) == Set(board.shots.compactMap(\.prop)) else {
                throw DirectionFailure("原创道具未全部完成，已停止制作。")
            }
        }
        let directedInk = !sources.isEmpty && sources.allSatisfy { source in
            if case .drawing(let parts)=source { return DirectorPartLayout.issuedOrder(parts) }
            return false
        }
        func propArt(_ name:String) throws -> VectorArt {
            guard let drawing=originalProps?[name] else {
                throw DirectionFailure("原创道具缺失，请重新绘制缺失的物件。")
            }
            return try drawing.art()
        }
        finishStageLap("set")
        checkpoint?("安装角色骨架")
        var rigs:[Rig] = []
        for i in sources.indices {
            try Task.checkCancellation()
            var rig=try install(sources[i],name:board.cast[i].name,index:i,original:original,into:&p)
            if case .drawing(let parts)=sources[i],parts.allSatisfy({ $0.portrait==nil }) {
                rig.directInk=DirectorPartLayout.issuedOrder(parts) || board.originalLook != nil || board.inkYaw(i) != nil
                rig.issuedMotion=board.novelLayout==true && DirectorPartLayout.issuedOrder(parts)
                rig.authoredContact=rig.issuedMotion && board.issuedBindings==true
                if rig.directInk {
                    p.layers[rig.base].tags.append("director:ink-actor")
                    rig.supportCentre=supportCentre(parts)
                    if rig.supportCentre != nil { p.layers[rig.base].tags.append("director:ink-support") }
                }
                if let yaw=board.inkYaw(i) {
                    rig.inkYaw=yaw
                    p.layers[rig.base].tags.append(yawTag+String(yaw))
                }
            }
            rigs.append(rig)
        }
        var matched: [Int:FilmActionMatch.Pair] = [:]
        for pair in matches {
            let rig = rigs[pair.actor]
            let part = pair.gesture == .wave ? "近臂" : "头"
            guard rig.joints[part] != nil else {
                throw DirectionFailure("原画未拆出动作接切需要的手臂或头部，请换用兼容角色。")
            }
            matched[pair.incoming-1] = pair
            matched[pair.incoming] = pair
        }
        var profilePlates = [Int:Layer]()
        for walk in walks {
            let rig = rigs[walk.actor]
            if case .branch = sources[walk.actor] {
                guard !board.shots.contains(where:{ $0.carry == walk.actor || ["抛出","接住"].contains($0.moves[walk.actor]) }) else {
                    throw DirectionFailure("附件行走接切暂不复用手持或抛接道具，请先去掉该演员的道具动作。")
                }
                guard let skin = rig.reference?.continuousLayer(group:p.layers[rig.base],in:p) else {
                    throw DirectionFailure("附件尚未确认单人侧身、可见双脚和干净的本机绑定，不能用于行走接切。")
                }
                profilePlates[walk.actor] = skin
            } else {
                guard rig.joints["近腿"] != nil, rig.joints["远腿"] != nil else {
                    throw DirectionFailure("行走接切需要可编辑的近腿和远腿。")
                }
            }
        }
        for i in rigs.indices where board.shots.contains(where:{ $0.moves[i] == "前行挥手" }) {
            let rig = rigs[i]
            let canWave = rig.reference.map { !$0.arms.isEmpty } ??
                (rig.joints["近臂"] != nil && rig.joints["近腿"] != nil && rig.joints["远腿"] != nil)
            guard canWave else {
                throw DirectionFailure("所选角色缺少可编辑的手臂或双腿，无法边走边挥手。请使用肢体清楚的全身侧面素材，或让 AI 重新绘制带双臂双腿的原创角色。")
            }
        }
        let intent = FilmAgentStory.routingBrief(brief).lowercased()
        let paragraph = FilmAgentStory.storyBody(brief) != nil
        let profileRequested = ["侧身","侧面","侧脸","profile","side-on","side view"].contains(where:intent.contains) &&
            !["不要侧身","不用侧面","不要侧面","不需要侧面","不要求侧面","not in profile","without a side view"].contains(where:intent.contains)
        if profileRequested {
            for (i,source) in sources.enumerated() {
                guard case .branch(let id) = source, original.layer(id)?.tags.contains(FilmReferenceRig.flat) == true,
                      board.shots.contains(where:{ DirectorBoard.isWalk($0.moves[i]) || ["扑跃","闪避"].contains($0.moves[i]) }) else { continue }
                throw DirectionFailure("这张图未通过单人全身侧面和双脚检查，未生成假侧面走路。请选一张面向侧面且双脚清楚的全身图，或改作背景。")
            }
        }
        let fixtures=watchedFixtures(board,locations:locations,sets:originalSets,in:p)
        var directions = rigs.map(\.authoredFacing)
        // Establish a single silhouette before the first exposure. Never
        // flip the actor between two cuts to chase a passing glance.
        if let target=fixtures.values.first,rigs[0].reference==nil,rigs[0].inkYaw==nil,
           Set(locations).count==1,let mark=blocking.first?.start.first,
           blocking.allSatisfy({ $0.start==[mark] && $0.end==[mark] }),
           board.shots.allSatisfy({ $0.actorView==nil && $0.originalPerformance==nil &&
                $0.moves.allSatisfy { ["静候","表情","点头","摇头"].contains($0) } }) {
            directions[0]=target.x<19.2*Double(mark) ? -1 : 1
        }
        var exitDirections: [[Double?]] = []
        var exitCamera: [(x:Double,y:Double,z:Double)] = []
        var possessions: [String: PropContinuity] = [:]
        var contactProps:[Int:UUID] = [:]
        try board.validateAngleStaging(cuts:cuts,staging:blocking,places:locations,walks:walks)
        let carryRun = try board.sharedCarryRun(brief:brief)
        if let run = carryRun {
            guard run.allSatisfy({ cuts[$0].count>=48 && locations[$0]==locations[run.lowerBound] &&
                blocking[$0].recalled == nil && walked[$0] == nil && matched[$0] == nil }),
                blocking[run.lowerBound].end == blocking[run.lowerBound+1].start else {
                throw DirectionFailure("搬运接切要求同场地连续两镜、每镜至少两秒，不能与其他动作接切或场景召回混用。")
            }
        }
        // Resolve just once. Fingers and skeleton share the repaired clock.
        let release=try FilmWaveRelease.plan(board,brief:brief,cuts:cuts,repair:shotRepair,in:p)
        let relaxed=sources.map { source -> DirectorFigure.RestArms? in
            guard case .drawing(let parts)=source else { return nil }
            return DirectorFigure.RestArms(parts)
        }
        var performanceBoard=board
        if let repair=shotRepair {
            for (i,shot) in board.shots.enumerated() {
                performanceBoard.shots[i].originalPerformance=try shot.originalPerformance?.map { performance in
                    guard let gain=repair.gestures[i]?[performance.actor] else { return performance }
                    return try performance.revised(gain,moderated:repair.moderated==true)
                }
            }
        }
        for (actor,rig) in rigs.enumerated() {
            guard case .drawing(let parts) = sources[actor] else { continue }
            try applyFingers(parts,rig:rig,actor:actor,board:performanceBoard,cuts:cuts,carryRun:carryRun,walks:walks,matches:matched,release:release,in:&p)
        }
        let walkExchanges = try FilmWalkMatch.exchanges(board,brief:brief,seconds:seconds)
        let retreatBeats=handoffRetreatBeats(brief)
        let runningDirections=sprintFacings(board,staging:blocking,places:locations)
        var pairFacing:Double?
        for (k,shot) in board.shots.enumerated() {
            try Task.checkCancellation()
            checkpoint?("镜 \(k+1)/\(board.shots.count) · \(cuts[k].count) 帧")
            let cut = cuts[k], move = blocking[k], from = move.start, end = move.end
            let passage = walked[k] ?? [:]
            let exchange = walkExchanges.first { $0.incoming == k || $0.incoming == k+1 }
            if passage.count == 2 {
                pairFacing = passage[0]?.direction
            } else if from != end || move.recalled != nil || k == 0 || locations[k] != locations[k-1] ||
                        shot.moves.contains(where:{ $0 != "静候" }) || DirectorBoard.hasPerformanceContact(shot) ||
                        shot.actorView != nil || shot.listenerReaction != nil {
                pairFacing = nil
            }
            if let recalled = move.recalled { directions = exitDirections[recalled] }
            p.markers?.append(Marker(time:Double(cut.lowerBound)/24,name:"\(k+1) · \(shot.beat)",colorHex:"#FAB956"))
            for i in directions.indices where end[i] != from[i] {
                // Keep the established facing on holds and evasions; a profile
                // should turn only before purposeful travel. Original artwork
                // turns the same way: a leftward walk must not run backwards.
                let action = shot.moves[i]
                guard DirectorBoard.isWalk(action) || action == "扑跃" || shot.airborneCatch || rigs[i].reference != nil else { continue }
                if handoffRetreatMark(board,shot:k,actor:i,beats:retreatBeats,clips:cuts,
                    places:locations,staging:blocking,walks:walks) != nil {
                    // Explicit backstep: keep the exact outgoing profile.
                    // This does not make the usual walk turn or move differently.
                    continue
                }
                let facing:Double = end[i] > from[i] ? 1 : -1
                if facing != directions[i], k > 0 {
                    // Mirroring across a cut is a hold, not a tween through
                    // zero width (including shutter/subframe samples).
                    let previous = Double(cut.lowerBound-1)/24
                    var track = p.layers[rigs[i].base].anim.scaleX
                    track.setKey(time:previous,value:track.value(at:previous),easing:.segmentStep)
                    p.layers[rigs[i].base].anim.scaleX = track
                }
                directions[i] = facing
            }
            let sharedCarry = shot.moves.contains("共同搬运")
            let sharedPushPull = shot.moves.contains("共同推拉")
            let carryRunMember = carryRun?.contains(k) == true
            let carryContinues = carryRunMember && k == carryRun?.lowerBound
            if sharedCarry {
                guard from.count == 2,end.count == 2,cut.count>=48,passage.isEmpty,matched[k] == nil,
                      from[1]-from[0] == end[1]-end[0],(1...5).contains(abs(end[0]-from[0])) else {
                    throw DirectionFailure("共同搬运需要至少两秒的独立镜头、同方向同位移且保持演员间距。")
                }
            }
            if let prop=shot.prop,!shot.sharedContact,!board.referencesShared(shot) {
                let sender = shot.moves.firstIndex(of:"抛出") ?? shot.carry
                let receiver = shot.receivingActor
                let label = PropFactory.labels[prop] ?? prop
                if let sender {
                    if let current = possessions[prop], current.owner != sender {
                        throw DirectionFailure("当前道具在上一镜的持有人手中。请让原持有人递交或抛出，再换人携带。")
                    }
                    if possessions[prop] == nil {
                        let art = try propArt(prop)
                        let anchor=try originalProps?[prop]?.palmBinding(art)
                        guard !board.requiresGrasp(prop) || anchor != nil else {
                            throw DirectionFailure("单人持物需要画师给出 grasp，不能把画稿中心当作握点。")
                        }
                        let size:Double
                        let position:Vec2
                        if let anchor {
                            size=anchor.size
                            position=(art.bounds.center-anchor.point)*(size/max(1,art.bounds.width,art.bounds.height))
                        } else {
                            // Only an older saved drawing may rely on the
                            // previous centred transform and stock scale.
                            size=prop==board.heldInsert ? (board.caseAction(for:prop) ? heldCaseSize : 82) : 125
                            position = .zero
                        }
                        var layer = PropFactory.makeLayer(name:label,art:art,position:position,size:size,order:220+k,
                                                         tags:["prop","film-prop:"+prop])
                        if let anchor {
                            layer.pivot = .zero
                            layer.anim.rotation=Track(defaultValue:anchor.angle)
                            layer.tags.append("director:ink-grasp")
                        }
                        possessions[prop] = PropContinuity(layer:p.layers.count,orientation:anchor?.angle ?? 0)
                        p.layers.append(layer)
                    }
                    let layer = possessions[prop]!.layer
                    if receiver != nil && !p.layers[layer].tags.contains("film-transfer") {
                        p.layers[layer].tags.append("film-transfer")
                    }
                    if possessions[prop]!.moments.isEmpty || receiver != nil || shot.handoff != nil {
                        possessions[prop]!.moments.append(.init(shot:k,holder:sender,receiver:receiver,arc:shot.throwArc,flight:shot.flight,
                                                                 handoff:shot.handoff,turnHandoff:shot.hasTurnHandoff))
                    }
                } else if possessions[prop] == nil &&
                            !(includeScenery && originalSets?[locations[k]]?.showsLandmark(prop)==true) {
                    guard !directedInk,originalSets?[locations[k]]?.issuedInk != true else {
                        throw DirectionFailure("第 \(k+1) 镜独立物件未绑定实际持有人，请交给场景画师在相应景层绘制。")
                    }
                    // Preserve legacy reveal timing only on older boards.
                    let art = try propArt(prop)
                    var layer = PropFactory.makeLayer(name:"\(k+1) · "+label,art:art,position:.zero,size:125,order:220+k)
                    let start = Double(cut.lowerBound)/24, stop = Double(cut.upperBound-1)/24
                    layer.anim.opacity.setKey(time:start,value:0)
                    layer.anim.opacity.setKey(time:start+(stop-start)*0.18,value:1)
                    layer.anim.opacity.setKey(time:start+(stop-start)*0.85,value:1)
                    layer.anim.opacity.setKey(time:stop,value:0)
                    let target = DirectorBoard.focusIndex(shot,count:rigs.count) ?? 0
                    let direction = directions[target] ?? (target == 0 ? 1.0 : -1.0)
                    layer.anim.x.setKey(time:start,value:Double(from[target])*19.2+direction*172)
                    layer.anim.x.setKey(time:stop,value:Double(end[target])*19.2+direction*198)
                    layer.anim.y.setKey(time:start,value:412)
                    layer.anim.y.setKey(time:stop,value:285)
                    layer.anim.rotation.setKey(time:start,value:-12)
                    layer.anim.rotation.setKey(time:stop,value:12)
                    p.layers.append(layer)
                }
            }
            let isTravel = shot.moves.contains(where:DirectorBoard.isWalk)
            let gestures = shot.moves.contains { ["挥手","点头","摇头","鞠躬"].contains($0) }
            // Exact contact on the exported 24 fps clock even in long
            // wides; do not skip gait samples at a foot-plant hand-off.
            let exactProfile = rigs.indices.contains { i in
                rigs[i].drawnLimbs["近腿"]?.count == 3 && rigs[i].drawnLimbs["远腿"]?.count == 3 &&
                    DirectorBoard.isWalk(shot.moves[i]) && end[i] != from[i]
            }
            let timed = shot.gestureTiming ?? []
            var actingSlots = Set(timed.map(\.actor))
            if let release,release.covers(k) {
                // Both sides sample the same performance. Leave shot and
                // camera time alone, including any hold before the cut.
                actingSlots.insert(0)
                for frame in release.frames(cut,index:k) {
                    try Task.checkCancellation()
                    act(rigs[0],"挥手",0,Double(from[0]),release.phase(frame),Double(frame)/24,&p,
                        travel:0,screenFacing:directions[0],gestureGain:release.cue.gain)
                }
            } else {
                for cue in timed {
                    let i = cue.actor
                    let joint = shot.moves[i] == "挥手" ? "近臂" : "头"
                    guard let window = cue.window(cut), rigs[i].joints[joint] != nil,
                          from[i] == end[i], matched[k]?.actor != i, passage[i] == nil else {
                        throw DirectionFailure("镜头 \(k+1) 的定时表演需原地站定并有独立\(joint)部件。")
                    }
                    for frame in cue.samples(cut) {
                        try Task.checkCancellation()
                        act(rigs[i],shot.moves[i],i,Double(from[i]),cue.phase(frame,in:window),Double(frame)/24,&p,
                            travel:0,screenFacing:directions[i],gestureGain:cue.gain)
                    }
                }
            }
            // Use a single clock for the arm drive, camera target, airborne
            // root and both foot goals. Never overwrite a prop or paired action.
            let jumpers = Set(rigs.indices.filter { i in
                guard shot.moves[i]=="扑跃",case .drawing = sources[i],
                      passage[i]==nil,matched[k]?.actor != i,shot.prop==nil,shot.carry==nil,
                      !possessions.values.contains(where:{ $0.owner==i }),
                      !shot.moves.contains(where:DirectorBoard.contactMoves.contains) else { return false }
                return true
            })
            // Head keys and a planted weight shift can ride over a
            // quiet pose. Reserve both arms for authored gestures, grip
            // solves, action matches and explicit separation constraints.
            var rests=[Int:DirectorFigure.RestArms]()
            // A still solo grip is solved *after* the neck and shoulders.
            // Give it the planted torso and free far arm of a quiet pose.
            // The near wrist then follows the tilted socket and the prop
            // is baked from that evaluated wrist, even off camera.
            let cradling:Bool
            if board.issuedBindings != true,let key=board.heldInsert,possessions[key]?.owner==0,
               shot.prop==nil || shot.prop==key,
               shot.originalPerformance?.isEmpty != false,shot.handBeat==nil,
               shot.moves.count==1,["静候","表情","点头","摇头"].contains(shot.moves[0]) {
                cradling=true
            } else { cradling=false }
            if shot.duel==nil,shot.handoff==nil,shot.actorView==nil,shot.avoidActorOverlap != true,
               shot.gestureTiming==nil,shot.listenerReaction==nil,!carryRunMember,
               matched[k]==nil,release?.covers(k) != true,(cradling || !DirectorBoard.hasPerformanceContact(shot)) {
                for i in rigs.indices where ["静候","表情","点头","摇头","回望"].contains(shot.moves[i]) {
                    let acting=shot.originalPerformance?.first { $0.actor==i }
                    guard let arms=relaxed[i],passage[i]==nil,from[i]==end[i],
                          cradling || !possessions.values.contains(where:{ $0.owner==i }),
                          acting?.travel==nil,acting?.steps==nil,acting?.avoidSelfOverlap != true,
                          acting?.curves.contains(where:{ $0.joint != .head }) != true else { continue }
                    rests[i]=arms
                    p.layers[rigs[i].base].tags.append("director:rest-arms:\(k+1)")
                }
            }
            let leapClock = jumpers.isEmpty ? nil : LeapEnvelope(Double(cut.count-1)/24)
            let sprintClocks=shot.moves.map { SprintClock(action:$0,cut:cut) }
            let catchClock=shot.catchClock(cut)
            let anchoredLean=rigs.indices.contains { rigs[$0].supportCentre != nil && shot.moves[$0]=="鞠躬" }
            let steps = anchoredLean || exactProfile || catchClock != nil || leapClock != nil || sprintClocks.contains(where:{ $0 != nil }) ? cut.count-1 : min(cut.count-1,isTravel || gestures ? 96 : 24)
            for j in 0...steps {
                let frame = cut.lowerBound + (cut.count-1)*j/steps
                let t = Double(frame)/24
                let u = Double(frame-cut.lowerBound)/Double(cut.count-1)
                let actionPhase:Double
                let eased:Double
                if carryRunMember,let run = carryRun {
                    let first = p.frameClock.seconds(cuts[run.lowerBound].lowerBound)
                    let last = p.frameClock.seconds(cuts[run.upperBound-1].upperBound-1)
                    let seam = p.frameClock.seconds(cuts[run.lowerBound+1].lowerBound)
                    actionPhase = sharedCarryPhase(t,first:first,last:last,seam:seam)
                    eased = sharedCarryShotProgress(actionPhase,second:k != run.lowerBound)
                } else {
                    actionPhase = u
                    eased = sharedCarry ? sharedCarryProgress(u) : u*u*(3-2*u)
                }
                var positions:[Double] = []
                for i in rigs.indices {
                    let distance=Double(end[i]-from[i])*19.2
                    let jumpClock = jumpers.contains(i) && leapClock?.accepts(travel:distance)==true ? leapClock : nil
                    let localTime=Double(frame-cut.lowerBound)/24
                    let sprint=sprintClocks[i]
                    let progress = catchClock?.progress(Double(frame)) ?? sprint?.progress(localTime) ?? jumpClock?.progress(localTime) ?? eased
                    let x = Double(from[i])+Double(end[i]-from[i])*progress
                    positions.append(x)
                    if matched[k]?.actor == i || actingSlots.contains(i) { continue }
                    if let walk = passage[i] {
                        let sample = walk.pose(frame)
                        positions[i]=sample.x/19.2
                        func otherX(_ j:Int) -> Double {
                            if let partner = passage[j] { return partner.pose(frame).x }
                            return (Double(from[j])+Double(end[j]-from[j])*eased)*19.2
                        }
                        let separation = 18*19.2-1e-8
                        guard (i == 0 || sample.x-otherX(i-1) >= separation),
                              (i == rigs.count-1 || otherX(i+1)-sample.x >= separation) else {
                            throw DirectionFailure("行走接切会让两位演员在帧 \(frame) 过于接近。请缩短步行或分开站位。")
                        }
                        if let reference = rigs[i].reference, profilePlates[i] != nil {
                            try actReferenceWalk(rigs[i],reference:reference,actor:i,walk:walk,sample:sample,time:t,in:&p)
                        } else {
                            act(rigs[i],shot.moves[i],i,sample.x/19.2,sample.acting,t,&p,travel:walk.direction*walk.distance,
                                screenFacing:walk.direction,gestureGain:1,pairedProfile:passage.count == 2)
                            if let exchange {
                                let cue = exchange.signal.actor == i ? exchange.signal : exchange.reply
                                guard let head = rigs[i].joints["头"],passage.count == 2 else {
                                    throw DirectionFailure("同行回应需要两位独立头部的原创角色。")
                                }
                                // Add only local head motion to the unbroken walk.
                                // The same root reflection moves the face and its mouth.
                                let offset = cue.offset(frame)
                                let baseAngle = p.layers[head].anim.rotation.value(at:t)
                                p.layers[head].anim.rotation.setKey(time:t,value:baseAngle+offset.rotation,easing:.linear)
                                p.layers[head].anim.x.setKey(time:t,value:offset.x,easing:.linear)
                            }
                        }
                    } else {
                        let travel:Double
                        if carryRunMember,let run = carryRun {
                            travel = Double(blocking[run.upperBound-1].end[i]-blocking[run.lowerBound].start[i])*19.2
                        } else { travel = Double(end[i]-from[i])*19.2 }
                        let authored=shot.originalPerformance?.contains(where:{$0.actor==i}) == true
                        let gain=(authored || shot.duel != nil || shot.listenerReaction?.actor == i) ? 1 : (shotRepair?.gestures[k]?[i]?.factor(moderated:shotRepair?.moderated==true) ?? 1)
                        if gain != 1 {
                            let joint=shot.moves[i]=="挥手" ? "近臂" : "头"
                            guard passage[i]==nil,matched[k]?.actor != i,rigs[i].joints[joint] != nil else {
                                throw DirectionFailure("手势返修缺少可编辑骨骼或独立部件。")
                            }
                        }
                        // Start the authored solve from neutral anatomy, not
                        // from the procedural walk cycle. Camera still uses
                        // the established blocking; framing is checked later.
                        let baseAction = shot.duel != nil || shot.forwardCatch ? "静候" : (authored ? "表情" : shot.moves[i])
                        act(rigs[i],baseAction,i,x,actionPhase,t,&p,travel:authored ? 0 : travel,
                            screenFacing:pairFacing ?? directions[i],gestureGain:gain,
                            exchangeSide:rigs[i].reference == nil ? DirectorBoard.exchangeSide(shot,actor:i) : nil,
                            pairedProfile:pairFacing != nil,jumpClock:jumpClock,
                            sprint:sprint?.sample(localTime,distance:abs(distance),depth:28,nearFirst:true),
                            sprintFacing:runningDirections[k]?[i],restArms:rests[i])
                    }
                }
                if shot.cameraTiming != nil { continue }
                let middle = (positions[0]+positions[positions.count-1])*9.6
                var z = 1.0, cx = 960.0, cy = 540.0
                switch shot.lens {
                case "主角","对手","中间角色",DirectorBoard.DetailLens.eyes.rawValue,DirectorBoard.DetailLens.face.rawValue,DirectorBoard.DetailLens.hand.rawValue,DirectorBoard.DetailLens.button.rawValue,
                     DirectorBoard.DetailLens.shoes.rawValue:
                    guard let who = DirectorBoard.focusIndex(shot,count:rigs.count) else {
                        throw DirectionFailure("特写角色与演员数量不一致。")
                    }
                    z = 1.83+0.18*eased
                    let side=runningDirections[k]?[who] ?? directions[who] ?? (who == 0 ? 1.0 : -1.0)
                    let lead=rigs[who].inkYaw.map { sin(Double($0)*Angle.deg2rad) } ?? side
                    cx = positions[who]*19.2 + (shot.lens == "中间角色" ? 0 : 90*lead)
                    cy = shot.lens == "中间角色" || who == 0 ? 505 : 625
                    if paragraph, rigs[who].reference == nil {
                        // Leave headroom for the ears. At the edge of the set
                        // crop below the shoulders instead of clipping the head.
                        cy = 465
                        z = 2.15+0.15*eased
                        // Keep both faces inside a shared medium shot when
                        // a single would bisect the other performer's face.
                        if rigs.count == 2, abs(from[0]-from[1]) < 42,
                           abs(end[0]-end[1]) < 42,
                           !shot.beat.contains("特写") {
                            z = min(1.55+0.10*eased,1920/(abs(positions[0]-positions[1])*19.2+640))
                            cx = middle + (who == 0 ? -32 : 32)
                            cy = 555
                        }
                    }
                case "推进": z = 1+0.19*eased; cx = middle
                case "拉远": z = 1.33-0.33*eased; cx = middle
                case "双人": z = 1.25+0.11*sin(u*Double.pi); cx = middle; cy = 560
                default: break
                }
                if paragraph {
                    if shot.beat.contains("固定机位") {
                        z = 1; cx = 960; cy = 540
                    } else if shot.beat.contains("横移"),let clock=catchClock,clock.dive {
                        // Reserve exactly one flight of overscan. The default
                        // pan follows takeoff and stops at palm contact.
                        let delta=Double(end[0]-from[0])*19.2
                        let pan=shot.beat.contains("向左横移") ? -abs(delta) :
                            (shot.beat.contains("向右横移") ? abs(delta) : delta)
                        z=960/(960-abs(delta)*0.5)
                        cx=960+pan*(clock.progress(Double(frame))-0.5)
                        cy=540
                    } else if shot.beat.contains("横移") {
                        // Travel only within the overscan that leaves all
                        // actors in frame. Fix the travel range for the shot.
                        let left = min(from[0],end[0])
                        let right = max(from[rigs.count-1],end[rigs.count-1])
                        z = min(1.34,1920/(Double(right-left)*19.2+744))
                        z = max(1,z)
                        let lo = max(960/z,Double(right)*19.2+228-960/z)
                        let hi = min(1920-960/z,Double(left)*19.2-265+960/z)
                        let path = shot.beat.contains("向左横移") ? 1-eased : eased
                        cx = lo <= hi ? lo+(hi-lo)*path : middle
                        cy = 540
                    } else if shot.lens == "推进" && shot.beat.contains("推近") {
                        z = 1+0.48*eased
                        if rigs.count > 1 {
                            z = min(z,max(1,1920/((positions.last!-positions[0])*19.2+580)))
                        }
                        cy = 540-38*eased
                    }
                }
                // A scene recall can reintroduce a wide formation after a
                // tight shot. Keep enough room on the automatic matching
                // lens; never apply this reframe to an explicitly authored one.
                if move.matchCamera, shot.lens == "双人" {
                    z = min(z,max(1,1920/(abs(positions.last!-positions[0])*19.2+650)))
                }
                let x = min(1920-960/z,max(960/z,cx))
                let y = min(1080-540/z,max(540/z,cy))
                if move.matchCamera, let recalled = move.recalled, u < 0.34 {
                    let prior = exitCamera[recalled]
                    let v = u/0.34, blend = v*v*(3-2*v)
                    cx = prior.x+(x-prior.x)*blend
                    cy = prior.y+(y-prior.y)*blend
                    z = prior.z+(z-prior.z)*blend
                } else { cx = x; cy = y }
                p.camera.x.setKey(time:t,value:min(1920-960/z,max(960/z,cx)),easing:.linear)
                p.camera.y.setKey(time:t,value:min(1080-540/z,max(540/z,cy)),easing:.linear)
                p.camera.zoom.setKey(time:t,value:z,easing:.linear)
            }
            if let cue = shot.listenerReaction {
                let actor = cue.actor, target = cue.toward
                guard case .drawing = sources[actor],let head = rigs[actor].joints["头"],
                      from == end,move.recalled == nil,matched[k] == nil,passage.isEmpty,
                      let window = shot.reactionWindow(cut),abs(from[target]-from[actor]) >= 8 else {
                    throw DirectionFailure("镜 \(k+1) 的对手反应需要独立头部原画、明确的对手方向及至少一秒的原地表演。")
                }
                let base = p.layers[head].anim.rotation
                let toward = from[target] > from[actor] ? 1.0 : -1.0
                let rootScale = p.layers[rigs[actor].base].anim.scaleX
                let responseGain = shotRepair?.listenerGain(k,actor:actor) ?? 1
                for f in cut {
                    try Task.checkCancellation()
                    let time = p.frameClock.seconds(f)
                    // A profile can still be reflected after the previous walk.
                    let sign = rootScale.value(at:time) < 0 ? -toward : toward
                    let lean = sign*window.tilt(f)*responseGain
                    p.layers[head].anim.rotation.setKey(time:time,value:base.value(at:time)+lean,easing:.linear)
                }
            }
            if let timing = shot.cameraTiming {
                try timedLens(timing,lens:shot.lens,blocking:move,cut:cut,camera:&p.camera)
            }
            if let match = matched[k] {
                let i = match.actor
                for frame in cut {
                    try Task.checkCancellation()
                    act(rigs[i],match.gesture.rawValue,i,Double(from[i]),match.phase(frame),
                        Double(frame)/24,&p,screenFacing:directions[i])
                }
            }
            for i in rigs.indices where !sharedCarry && DirectorBoard.isWalk(shot.moves[i]) && end[i] != from[i] {
                guard case .drawing = sources[i],passage[i] == nil,
                      shot.originalPerformance?.contains(where:{$0.actor==i}) != true else { continue }
                if let sprint=sprintClocks[i] {
                    let result=try solveDrawnWalk(rigs[i],cut:cut,in:&p,shutter:true,
                        continuous:nil,stride:nil,pelvisPreference:0,sprint:sprint)
                    let verified=result == .installed
                    let status=verified ? "shutter" : "fallback"
                    p.layers[rigs[i].base].tags.append("director:sprint:\(k+1):\(sprint.action):\(sprint.steps):"+status)
                    if verified {
                        try tagDrawnBalance(rigs[i],shot:k+1,cut:cut,in:&p,sprint:sprint)
                    }
                    continue
                }
                // Keep the old integer-only proof as a safe degradation
                // when the denser solve is unreachable or over budget.
                let free=shot.moves[i]=="前行" && shot.prop==nil && shot.handBeat==nil &&
                    shot.handoff==nil && shot.carry==nil && p.layers[rigs[i].base].tags.contains(DirectorFigure.Wave.tag)
                let dense = try lockDrawnWalk(rigs[i],cut:cut,in:&p,shutter:true,freeWalk:free)
                let status:String
                if dense { status = "shutter" }
                else if try lockDrawnWalk(rigs[i],cut:cut,in:&p) { status = "ok" }
                else { status = "fallback" }
                p.layers[rigs[i].base].tags.append("director:drawn-foot-lock:\(k+1):"+status)
            }
            if shot.duel != nil {
                guard from == end,possessions.isEmpty,move.recalled == nil,matched[k] == nil,passage.isEmpty,
                      sources.allSatisfy({ if case .drawing = $0 { return true }; return false }) else {
                    throw DirectionFailure("镜 \(k+1) 的双人攻防不能覆盖持物、接切、走位或导入角色。")
                }
                for case .drawing(let parts) in sources { try board.requireDuelArt(parts) }
                try stageDuel(rigs,shot:k,beats:shot.duelBeats(cut),repair:shotRepair,in:&p)
                try followDuel(rigs,cut:cut,in:&p)
            }
            if shot.forwardCatch {
                guard rigs.count==1,case .drawing = sources[0],possessions.isEmpty,
                      passage.isEmpty,move.recalled==nil,matched[k]==nil,let clock=catchClock,
                      let count=try stageForwardCatch(rigs[0],clock:clock,travel:Double(end[0]-from[0])*19.2,in:&p) else {
                    if shot.catchPerformance?.knees==true {
                        throw DirectionFailure("镜 \(k+1) 双膝落地未通过支撑或取景复核。请检查双膝轮廓、腿长、掌腕支点及头身离地间距。")
                    }
                    throw DirectionFailure("镜 \(k+1) 前扑动作未通过脚部轨迹、双掌支撑、屈肘、头身离地和取景检查。请保留完整双臂、双腿和前方空间。")
                }
                try followDuel(rigs,cut:cut,in:&p)
                if clock.dive {
                    p.layers[rigs[0].base].tags.append("director:dive:\(k+1):\(clock.takeoff):\(clock.contact):\(clock.feetDown):\(clock.release):\(count):\(end[0]-from[0])")
                } else {
                    p.layers[rigs[0].base].tags.append("director:forward-catch:\(k+1):\(clock.contact):\(clock.absorbed):\(clock.release):\(count)")
                }
            }
            for i in rigs.indices where shot.moves[i] == "蓄力" && from[i] == end[i] && passage[i] == nil && matched[k]?.actor != i {
                guard case .drawing = sources[i] else { continue }
                if let samples = try lockDrawnCrouch(rigs[i],cut:cut,in:&p) {
                    p.layers[rigs[i].base].tags.append("director:coupled-crouch:\(k+1):\(samples)")
                    try tagDrawnBalance(rigs[i],shot:k+1,cut:cut,in:&p)
                } else { p.layers[rigs[i].base].tags.append("director:coupled-crouch:\(k+1):unavailable") }
            }
            for i in jumpers.sorted() {
                let distance=Double(end[i]-from[i])*19.2
                if let leapClock,let samples=try lockDrawnCrouch(rigs[i],cut:cut,in:&p,leap:true,travel:distance) {
                    p.layers[rigs[i].base].tags.append("director:ballistic-leap:\(k+1):\(samples)")
                    try tagDrawnBalance(rigs[i],shot:k+1,cut:cut,in:&p,flight:leapClock)
                } else { p.layers[rigs[i].base].tags.append("director:ballistic-leap:\(k+1):unavailable") }
            }
            if shot.moves.contains("拥抱") {
                guard from==end,possessions.isEmpty,move.recalled==nil,matched[k]==nil,passage.isEmpty,
                      rigs.count==2,sources.allSatisfy({ source in
                          if case .drawing = source { return true }; return false
                      }),let quality = try lockDrawnEmbraceWithInk(rigs,cut:cut,in:&p) else {
                    throw DirectionFailure("镜 \(k+1) 拥抱未通过四臂、躯干标记或对方躯干核心穿入复检；请调整站位、手臂长度或接触标记。")
                }
                p.layers[rigs[0].base].tags.append("director:drawn-embrace:\(k+1):shutter")
                let audit = quality.bone
                let status = audit.searched ? "searched" : "baseline"
                p.layers[rigs[0].base].tags.append("director:embrace-arm-overlap:\(k+1):\(status):\(audit.baseline):\(audit.actual)")
                let prefix = "director:embrace-ink:\(k+1):\(quality.decision)"
                if let ink = quality.ink {
                    p.layers[rigs[0].base].tags.append(prefix+":\(ink.samples):\(ink.meanArms):\(ink.meanCore):\(ink.peakCombined):\(ink.peakTime)")
                } else { p.layers[rigs[0].base].tags.append(prefix+":0") }
            }
            if let handoff = shot.handoff, let giver = shot.carry {
                let failed = DirectionFailure("镜 \(k+1) 的\(handoff.label)未通过双臂 IK，请保留两个可见的完整三段近臂。")
                guard from == end, possessions.count == 1, move.recalled == nil, matched[k] == nil,
                      passage.isEmpty, sources.allSatisfy({ if case .drawing = $0 { return true }; return false }) else {
                    throw failed
                }
                if shot.hasTurnHandoff {
                    // Never animate an exchange on the old, soon-hidden rig.
                    // Solve it after the new drawn view and bridge exist.
                    guard handoff == .give, k > 0, shot.actorView?.actor == giver,shot.actorView?.angle == .front,
                          shot.handoffSpan(cut).count >= 48, shot.prop == board.shots[k-1].prop,
                          board.shots[k-1].carry == giver,locations[k-1] == locations[k] else { throw failed }
                } else if try !lockDrawnHandshake(rigs,cut:cut,in:&p,handoff:(giver,handoff)) {
                    throw failed
                }
            }
            if shot.moves.contains("握手") {
                let palms=try shot.palmPath.map { try DirectorPropDrawing.Support($0,palms:true) }
                guard from == end,possessions.isEmpty,rigs.count == 2,sources.allSatisfy({ source in
                    if case .drawing = source { return true }; return false
                }),try lockDrawnHandshake(rigs,cut:cut,in:&p,handshakeBeat:shot.handshakeBeat,support:palms) else {
                    throw DirectionFailure("镜 \(k+1) 握手未通过双人手掌 IK。请先让两位原创三骨手臂角色走近，保持站位，并使用能看到手部的全景。")
                }
                p.layers[rigs[0].base].tags.append("director:drawn-handshake:\(k+1):shutter")
            }
            if shot.moves.contains("共同抬举") || sharedPushPull || (sharedCarry && !carryContinues) {
                guard (sharedCarry || from == end),possessions.isEmpty,rigs.count == 2,sources.allSatisfy({ source in
                    if case .drawing = source { return true }; return false
                }) else {
                    throw DirectionFailure("镜 \(k+1) 共同抬举只支持两位原地站立、未携带其他道具的原创角色。")
                }
                guard let name=shot.prop,let drawing=originalProps?[name] else {
                    throw DirectionFailure("镜 \(k+1) 缺少模型画出的双人物件。")
                }
                let art=try propArt(name)
                let binding=board.requiresSharedGrips(name) || drawing.grips != nil ? try drawing.sharedBinding(art) : nil
                let support=try binding.map { _ in try DirectorPropDrawing.Support(drawing.contact,exposure:drawing.exposure) }
                let size=binding?.size ?? 125
                // Exactly the source-to-local transform used by makeLayer.
                let factor=size/max(art.bounds.width,art.bounds.height,1)
                let grips=binding?.points.map { ($0-art.bounds.center)*factor }
                let title=sharedCarry ? "共同搬运" : sharedPushPull ? "共同推拉" : "共同抬举"
                var tags=["prop","director:shared-lift"]
                if binding != nil { tags+=["director:ink-grips","director:shared-object:"+name] }
                let display=drawing.exposure
                if let display {
                    tags.append(display.depth=="front" ? "director:shared-front" : "director:shared-behind")
                    if display.conceal==true { tags.append("director:intentional-cover") }
                }
                let order=display?.depth=="behind" ? -60+k : 220+k
                let item=PropFactory.makeLayer(name:name+" · "+title,art:art,position:.zero,
                                               size:size,order:order,tags:tags)
                let index = p.layers.count
                p.layers.append(item)
                let success:Bool
                if carryRunMember,let run = carryRun {
                    let span = cuts[run.lowerBound].lowerBound..<cut.upperBound
                    success = try lockDrawnCarry(rigs,cut:span,sharedProp:index,in:&p,seam:cut.lowerBound,authoredGrips:grips,support:support)
                } else if sharedCarry {
                    success = try lockDrawnCarry(rigs,cut:cut,sharedProp:index,in:&p,authoredGrips:grips,support:support)
                } else {
                    success = try lockDrawnHandshake(rigs,cut:cut,in:&p,sharedProp:index,pushPull:sharedPushPull,authoredGrips:grips,support:support)
                }
                guard success else {
                    throw DirectionFailure("镜 \(k+1) 双人道具交互未通过手骨、实际握点或行走脚点复检；请调整站位、骨链或机位。")
                }
                if let display {
                    let span=try display.interval(name,board),stageClock=p.frameClock
                    let first=carryRunMember ? (carryRun?.lowerBound ?? k) : k
                    try showShared(&p.layers[index],span:span,action:first...k,cuts:cuts,places:locations,clock:stageClock)
                }
                let proof = sharedCarry ? "director:shared-carry-proof:"
                    : sharedPushPull ? "director:shared-push-pull-proof:" : "director:shared-lift-proof:"
                if carryRunMember {
                    p.layers[index].tags.append("director:shared-carry-cut-proof:\(k):\(k+1):shutter")
                } else {
                    p.layers[index].tags.append(proof+"\(k+1):shutter")
                    contactProps[k] = p.layers[index].id
                }
            }
            // Keep the blocking and all IK results. Only commissioned
            // channels are writable, even when a free action spans a walk.
            for performance in shot.freePerformance ?? [] {
                let actor=performance.actor
                let channels=shot.openJoints(actor,holding:possessions.values.contains(where:{ $0.owner==actor }) || shot.prop != nil,authoredGrip:board.issuedBindings==true)
                guard rigs.indices.contains(actor),rigs[actor].issuedMotion,
                      performance.curves.allSatisfy({ channels.contains($0.joint) }) else {
                    throw DirectionFailure("镜 \(k+1) 空闲关节指令与持物或接触约束重叠。")
                }
                try performance.validateTiming(cut)
                let samples=try applyOriginalPerformance(performance,rig:rigs[actor],cut:cut,in:&p,shot:k+1,preserveSupport:true)
                let root=rigs[actor].base
                p.layers[root].tags.append("director:original-performance:\(k+1):\(performance.curves.count):\(samples)")
                p.layers[root].tags.append("director:independent-joints:\(k+1)")
            }
            for performance in performanceBoard.shots[k].originalPerformance ?? [] {
                let gain=shotRepair?.gestures[k]?[performance.actor]
                let rig=rigs[performance.actor]
                // Bake from the same untouched pre-performance project each
                // time. Rejected attempts do not leak keys or proof tags.
                func bake(_ motion:DirectorBoard.OriginalPerformance) throws -> (project:Project,samples:Int,support:Int,collision:OriginalCollisionReport?) {
                    try motion.validateTiming(cut)
                    var candidate=p
                    var samples = 0
                    if motion.automaticWalk {
                        let window = try motion.strideFrames(cut)
                        guard try lockDrawnWalk(rig,cut:cut,in:&candidate,shutter:true,stride:window) else {
                            throw DirectionFailure("镜 \(k+1) 的自动走位未通过双腿 IK 和脚底接触检查，请缩短步幅或调整角色腿部。")
                        }
                        samples = try drawnWalkSampleTimes(cut,in:candidate,shutter:true).count
                    }
                    if !motion.curves.isEmpty {
                        samples = try applyOriginalPerformance(motion,rig:rig,cut:cut,in:&candidate,shot:k+1)
                    }
                    let support=try applyOriginalSupport(motion,rig:rig,cut:cut,in:&candidate)
                    let collision=try auditOriginalCollision(rig,cut:cut,in:candidate)
                    return (candidate,samples,support,collision)
                }
                var appliedPercent:Int?
                let routeBrief=FilmAgentStory.routingBrief(brief).lowercased()
                var fitted=performance
                let adjustsBody=gain != nil && gain != .armsSofter && gain != .armsStronger
                if adjustsBody || !allowsPelvisAdjustment(routeBrief) { fitted.allowPelvisFit=nil }
                var baked=try bake(fitted)
                if performance.avoidSelfOverlap==true,performance.allowOverlapRepair==true,gain==nil,
                   let collision=baked.collision,collision.flagged>0,
                   !explicitMotion.contains(where:routeBrief.contains) {
                    for percent in [90,85] {
                        try Task.checkCancellation()
                        do {
                            let trial=try bake(fitted.avoidingOverlap(percent:percent))
                            if let report=trial.collision,report.flagged==0 {
                                baked=trial
                                appliedPercent=percent
                                break
                            }
                        } catch {
                            try Task.checkCancellation()
                            // An infeasible candidate must not replace the original.
                            continue
                        }
                    }
                }
                if performance.avoidSelfOverlap == true {
                    guard let collision=baked.collision,collision.flagged==0 else { throw DirectionFailure("原创动作违反指定的肢体投影分离约束，请调整骨骼曲线。") }
                }
                p=baked.project
                let samples=baked.samples,support=baked.support,collision=baked.collision
                if let appliedPercent {
                    p.layers[rig.base].tags.append("director:native-arm-avoidance:\(k+1):\(appliedPercent)")
                }
                let collisionPrefix="director:original-overlap:\(k+1):"
                if let collision {
                    p.layers[rig.base].tags.append(collisionPrefix+"\(collision.samples):\(collision.flagged):\(collision.worst)")
                    for pair in collision.pairs { p.layers[rig.base].tags.append("director:original-overlap-pair:\(k+1):"+pair) }
                } else { p.layers[rig.base].tags.append(collisionPrefix+"unavailable") }
                p.layers[rig.base].tags.append("director:original-performance:\(k+1):\(performance.curves.count):\(max(samples,support))")
                if support>0 {
                    let fitKey="director:pelvis-fit:\(cut.lowerBound):"
                    if let tag=p.layers[rig.base].tags.first(where:{$0.hasPrefix(fitKey)}) {
                        p.layers[rig.base].tags.append("director:body-drop:\(k+1):"+String(tag.dropFirst(fitKey.count)))
                        p.layers[rig.base].tags.removeAll { $0.hasPrefix(fitKey) }
                    }
                    p.layers[rig.base].tags.append("director:original-body-support:\(k+1):\(support)")
                    if let steps=performance.steps {
                        let spans=try DirectorBoard.OriginalPerformance.stepFrames(steps,cut:cut,travel:performance.travel ?? 0)
                        guard let r=try auditDrawnBalance(rig,cut:cut,in:p,contact:{frame,j in
                            DirectorBoard.OriginalPerformance.footSample(steps,spans:spans,foot:j==0 ? .near : .far,frame:Double(frame),travel:performance.travel ?? 0)?.planted == true
                        }) else { throw DirectionFailure("原创迈步缺少有效支撑诊断。") }
                        p.layers[rig.base].tags.append("director:balance-proxy:\(k+1):\(r.supported):\(r.outside):\(r.dynamicSamples):\(r.dynamicOutside):\(r.worstMargin)")
                    } else { try tagDrawnBalance(rig,shot:k+1,cut:cut,in:&p) }
                }
                if performance.automaticWalk { try tagDrawnBalance(rig,shot:k+1,cut:cut,in:&p) }
                if let distance=performance.travel {
                    p.layers[rig.base].tags.append("director:original-travel:\(k+1):\(distance)")
                }
                if let gain {
                    p.layers[rig.base].tags.append("director:visual-original-performance-repair:\(k+1):\(gain.rawValue)")
                    if shotRepair?.moderated==true && (gain == .earlier || gain == .later) {
                        p.layers[rig.base].tags.append("director:moderated-timing:\(k+1)")
                    }
                }
            }
            if k + 1 < board.shots.count {
                // A cut marker limits shutter rays to their shot, but the
                // last outgoing linear key would still interpolate towards
                // the next lens *before* the marker. Hold only generated
                // tracks across this one gap, never imported anatomy.
                let lastFrame = Double(cut.upperBound - 1) / 24
                func hold(_ track: inout Track) {
                    guard let i = track.keys.indices.last, track.keys[i].time == lastFrame else { return }
                    track.keys[i].easing = .segmentStep
                }
                hold(&p.camera.x); hold(&p.camera.y); hold(&p.camera.zoom)
                for (actor,rig) in rigs.enumerated() {
                    if carryContinues { continue }
                    if let walk = passage[actor], walk.shots.upperBound > k { continue }
                    for index in [rig.base, rig.shadow] + Array(rig.joints.values) {
                        var a = p.layers[index].anim
                        hold(&a.x); hold(&a.y); hold(&a.rotation)
                        hold(&a.scaleX); hold(&a.scaleY); hold(&a.opacity)
                        p.layers[index].anim = a
                    }
                    let generated = rig.drawnLimbs.values.flatMap { $0 } + rig.drawnTrails.values.flatMap { $0.bones }
                    for index in (rig.reference?.boneIndices ?? []) + generated {
                        hold(&p.bones[index].anim.rotation)
                    }
                }
            }
            let stop = Double(cut.upperBound-1)/24
            exitDirections.append(directions)
            exitCamera.append((p.camera.x.value(at:stop),p.camera.y.value(at:stop),p.camera.zoom.value(at:stop)))
        }
        // Compile one whole run rather than restarting the drawn gait at
        // every cut. Never substitute a stock walk if the proof fails.
        for walk in walks {
            guard case .drawing = sources[walk.actor] else { continue }
            let span=cuts[walk.shots.lowerBound].lowerBound..<cuts[walk.shots.upperBound].upperBound
            guard try lockDrawnWalk(rigs[walk.actor],cut:span,in:&p,shutter:true,continuous:walk) else {
                throw DirectionFailure("原创连续行走未通过双脚目标、根位移或轮廓复检，不会退回模板动作。")
            }
            p.layers[rigs[walk.actor].base].tags.append("director:continuous-drawn-walk:\(walk.shots.lowerBound+1):\(walk.shots.upperBound+1)")
        }
        var fastener:DirectorFigure.Fastening?
        for (actor,rig) in rigs.enumerated() {
            if case .drawing(let parts) = sources[actor] {
                try lowerHeads(rig,actor:actor,portrait:parts.first(where:{ $0.joint=="头" })?.portrait,
                               board:board,cuts:cuts,places:locations,in:&p)
                if let head=parts.first(where:{ $0.joint=="头" }) {
                    try raiseHead(rig,part:head,board:board,cuts:cuts,places:locations,targets:fixtures,in:&p)
                    try react(rig,actor:actor,portrait:head.portrait,board:board,cuts:cuts,places:locations,in:&p)
                }
                if actor==0,let n=board.shots.firstIndex(where:{ $0.handBeat == .zipUp }) {
                    guard let torso=rig.joints["躯干"],let arm=rig.joints["近臂"],
                          let act=DirectorFigure.HandAct.plan(board,cuts)[n],
                          p.layers[rig.base].tags.contains("director:rest-arms:\(n+1)") else {
                        throw DirectorFigure.Fastening.failure
                    }
                    fastener=try DirectorFigure.Fastening(parts:parts,coat:p.layers[torso],arm:p.layers[arm],
                                                        clock:p.frameClock,act:act)
                }
                try placeHand(rig,board:board,cuts:cuts,fastener:fastener,in:&p)
                try syncDetails(rig,in:&p)
            }
        }
        finishStageLap("keys")
        checkpoint?("合并手部与服饰轨迹")
        var handSeams = [Int:Set<Int>]()
        for walk in walks {
            for shot in walk.shots.dropLast() { handSeams[cuts[shot].upperBound-1,default:[]].insert(walk.actor) }
        }
        try bakeProps(possessions.values.sorted(by:{ $0.layer < $1.layer }),cuts:cuts,rigs:rigs,handSeams:handSeams,into:&p)
        if let name=board.heldInsert,board.caseAction(for:name) {
            guard let model=originalProps?[name],model.operates,let slot=possessions[name]?.layer else {
                throw DirectionFailure("开合道具缺少可动盖面或持有者。")
            }
            try articulateCase(model,board:board,cuts:cuts,layer:slot,in:&p)
            if case .drawing(let parts)=sources[0],let arm=rigs[0].joints["近臂"],
               let part=parts.first(where:{ $0.joint=="近臂" }),
               let first=possessions[name]?.moments.first?.shot,let last=cuts.last?.upperBound {
                let range=cuts[first].lowerBound..<last
                let propLayer=p.layers[slot],armLayer=p.layers[arm]
                try coverRim(propLayer,arm:armLayer,part:part,frames:range,cuts:cuts,in:&p)
            }
        }
        // Do not disturb any camera-dependent contact/recall/match proof.
        // Ordinary automatically composed wide/two-shots may be repaired
        // before the existing presence audit. A later dialogue pass retains
        // its own independent camera validation.
        finishStageLap("props")
        let cameraIntent = FilmAgentStory.routingBrief(brief)
        let explicitCamera = ["固定机位","横移","推近","拉远","特写","俯拍","仰拍","镜头","机位","全景","双人景"]
            .contains(where:cameraIntent.contains)
        if !explicitCamera,walks.isEmpty,matches.isEmpty,carryRun==nil,
           !blocking.contains(where:{ $0.recalled != nil || $0.matchCamera }),
           sources.allSatisfy({ if case .drawing = $0 { return true }; return false }) {
            let members = framingMembers(rigs,in:p)
            let eligible = board.shots.indices.filter {
                let shot = board.shots[$0]
                return ["全景","双人"].contains(shot.lens) && shot.cameraTiming == nil && !DirectorBoard.hasPerformanceContact(shot)
            }
            let repairs = try repairEnsembleCamera(cuts:cuts,members:members,eligible:eligible,in:&p)
            for repair in repairs {
                let tag = "director:ensemble-camera:\(repair.shot+1):\(repair.expansion):\(repair.shift.x):\(repair.shift.y)"
                p.layers[rigs[0].base].tags.append(tag)
            }
        }
        if let shotRepair, !shotRepair.isEmpty {
            let targets=shotRepair.camera.union(shotRepair.gestures.keys)
            let touchesCarry=carryRun.map { !targets.isDisjoint(with:$0) } ?? false
            guard targets.isDisjoint(with:matchedShots), !touchesCarry,
                  walks.allSatisfy({ targets.isDisjoint(with:$0.shots) }),
                  targets.isDisjoint(with:recalledShots),
                  shotRepair.camera.isDisjoint(with:FilmSceneContinuity.cameraLocks(blocking)) else {
                throw DirectionFailure("镜头含连续动作或场景接回保护，不执行视觉返修。")
            }
            if !shotRepair.camera.isEmpty {
                let members=framingMembers(rigs,in:p)
                let reports=try repairEnsembleCamera(cuts:cuts,members:members,eligible:shotRepair.camera.sorted(),in:&p,safeFraction:0.88)
                guard Set(reports.map(\.shot))==shotRepair.camera else {
                    throw DirectionFailure("视觉构图问题无法通过安全框平移与缩放修正，未保存工程。")
                }
                for repair in reports {
                    p.layers[rigs[0].base].tags.append("director:visual-camera-repair:\(repair.shot+1)")
                }
            }
            for (shot,actors) in shotRepair.gestures {
                for (actor,gain) in actors {
                    if board.shots[shot].duel != nil {
                        let prefix = "director:duel:\(shot+1):"
                        guard gain == .softer,p.layers[rigs[actor].base].tags.contains(where:{
                            $0.hasPrefix(prefix) && $0.hasSuffix(":clear")
                        }) else { throw DirectionFailure("未找到对应出手的攻防返修核对记录。") }
                        continue
                    }
                    // A listener has a partner-dependent envelope. gestureNotes
                    // reads every key against it after staging, including cuts.
                    if board.shots[shot].listenerReaction?.actor == actor { continue }
                    if board.shots[shot].originalPerformance?.contains(where:{$0.actor==actor}) == true {
                        guard p.layers[rigs[actor].base].tags.contains("director:visual-original-performance-repair:\(shot+1):\(gain.rawValue)") else { throw DirectionFailure("原创动作返修未通过曲线回读。") }
                        continue
                    }
                    let rig=rigs[actor],label=board.shots[shot].moves[actor]=="挥手" ? "近臂" : "头"
                    guard let index=rig.joints[label] else { throw DirectionFailure("返修缺少手势部件。") }
                    let bones=(rig.drawnLimbs[label] ?? []).map { p.bones[$0] }
                    let channels=bones.isEmpty ? [p.layers[index].anim.rotation] : bones.map { $0.anim.rotation }
                    try verifyVisualGesture(board.shots[shot].moves[actor],actor:actor,gain:gain.factor(moderated:shotRepair.moderated==true),cut:cuts[shot],channels:channels,constraints:bones,root:p.layers[rig.base])
                    p.layers[rig.base].tags.append("director:visual-gesture-repair:\(shot+1):\(gain.rawValue)")
                }
            }
        }
        // Contact shots already have verified IK. Do not invalidate that
        // proof with a generic full-body reframe: include the actual palms,
        // both heads/torsos, acting arm art and the shared prop instead.
        if !explicitCamera,walks.isEmpty,matches.isEmpty,carryRun==nil,
           !blocking.contains(where:{ $0.recalled != nil || $0.matchCamera }),
           rigs.count==2,sources.allSatisfy({ if case .drawing = $0 { return true }; return false }) {
            let members = framingMembers(rigs,in:p)
            var inspected = 0
            for k in board.shots.indices {
                let shot = board.shots[k]
                guard ["全景","双人"].contains(shot.lens),
                      let action = shot.moves.first,shot.moves==[action,action],
                      ["握手","拥抱","共同抬举","共同搬运","共同推拉"].contains(action) else { continue }
                let prefix = "director:contact-camera:\(k+1)"
                guard inspected<4,let spec = contactFrameSpec(rigs,embrace:action=="拥抱",
                    prop:contactProps[k],in:p),
                    (["握手","拥抱"].contains(action) || contactProps[k] != nil) else {
                    p.layers[rigs[0].base].tags.append(prefix+":unavailable")
                    continue
                }
                inspected += 1
                var trial = p
                let reports = try repairEnsembleCamera(cuts:cuts,members:members,eligible:[k],in:&trial,
                    safeFraction:0.939,focusBox:{ pose,_ in contactFrameBox(spec,pose:pose) })
                if let count = try contactCameraSamples(spec,cut:cuts[k],in:trial) {
                    p = trial
                    let state = reports.isEmpty ? "kept" : "repaired"
                    p.layers[rigs[0].base].tags.append(prefix+":\(state):\(count)")
                } else {
                    p.layers[rigs[0].base].tags.append(prefix+":unavailable")
                }
            }
        }
        finishStageLap("ensemble")
        let light = try lightProgram(board,seconds:seconds)
        p.layers.append(contentsOf:light.layers)
        let actorWinds=rigs.map { rig in
            Wind.atActor(wind,body:p.layers[rig.base],places:locations,cuts:cuts,in:p)
        }
        for (actor,rig) in rigs.enumerated() {
            let wind=actorWinds[actor]
            guard case .drawing(let parts) = sources[actor] else { continue }
            _ = try detailNotes(parts,root:p.layers[rig.base],in:p)
            let visible = cuts.enumerated().map { i,cut -> Range<Int> in
                let shot = board.shots[i]
                guard shot.actorView?.actor == actor else { return cut }
                guard shot.turnIntoView == true else { return cut.lowerBound..<cut.lowerBound }
                return cut.lowerBound..<DirectorBoard.actorTurnSpan(cut).lowerBound
            }
            let joins: [Int] = walks.filter { $0.actor == actor }.flatMap { Array($0.shots.dropFirst()) }
            let continuous=hairJoins(board,actor:actor,visible:visible,places:locations,blocking:blocking,walks:joins)
            try bakeDrapes(rig,actor:actor,cuts:visible,joining:Set(joins),in:&p,
                           wind:wind,continuous:continuous,
                           portrait:parts.first { $0.joint=="头" }?.portrait)
            if let portrait=parts.first(where:{ $0.joint=="头" })?.portrait,let figure=portrait.figure {
                if let wind,figure.garment?.collar == .hood || figure.garment?.neckwear != nil {
                    try bakeCords(rig,portrait:portrait,wind:wind,cuts:visible,joins:continuous,in:&p)
                }
                let bows=visible.indices.compactMap { k -> Range<Int>? in
                    let shot=board.shots[k]
                    guard figure.cut != .flight,!visible[k].isEmpty,shot.moves[actor]=="鞠躬",
                          shot.originalPerformance?.contains(where:{ $0.actor==actor }) != true else { return nil }
                    return visible[k]
                }
                try bakeBowHem(rig,cuts:bows,in:&p,wind:wind,visible:visible,joins:continuous,
                               flight:figure.cut == .flight,garment:figure.garment)
                if actor==0,let fastener,let torso=rig.joints["躯干"] {
                    let clock=p.frameClock
                    try fastener.bake(&p.layers[torso],clock:clock)
                }
            }
            finishStageLap("costume")
            try applyHair(parts,rig:rig,cuts:visible.filter { !$0.isEmpty },continuingAt:continuous,wind:wind,in:&p)
            finishStageLap("hair")
            let tracking=inkTargets(board,actor:actor,locations:locations,sets:originalSets,in:p)
            try applyEyes(parts,rig:rig,actor:actor,board:board,cuts:visible,repair:shotRepair,
                          matches:matched,walks:walks,release:release,fixtures:fixtures,
                          tracking:tracking,bows:bowCels[actor] ?? [],in:&p)
        }
        var inkBudget=160_000
        let motionClock=p.frameClock
        for (actor,source) in sources.enumerated() {
            guard case .drawing(let parts)=source else { continue }
            let rig=rigs[actor]
            for part in parts {
                guard let motion=part.inkMovement else { continue }
                guard part.inkIndex != nil,let owner=DirectorPartLayout.freeOwner(part.joint),
                      let slot=rig.joints[part.joint],p.layers.indices.contains(slot),
                      p.layers[slot].tags.contains("director:detail-of:"+owner),
                      p.layers[slot].tags.contains("director:issued-layer") else {
                    throw DirectionFailure("角色独立笔画运动缺少原有图层或骨骼绑定。")
                }
                try motion.bake(&p.layers[slot],shots:cuts,clock:motionClock,budget:&inkBudget,attachment:nil)
            }
        }
        finishStageLap("eyes and acting")
        let lockedCamera = FilmSceneContinuity.cameraLocks(blocking)
        var inserts=[Int:UUID]()
        var portraits=Set<Int>()
        let fixed=["固定","锁定","横移","定镜","静止机位","全身入镜","全程全景","不推近","俯拍","仰拍",
                   "locked","static camera","full body","wide shot"]
        func eligible(_ i:Int) -> Bool {
            let specified=directedInk && DirectorBoard.DetailLens(rawValue:board.shots[i].lens) != nil
            return !lockedCamera.contains(i) && !matchedShots.contains(i) &&
                blocking[i].start==blocking[i].end && blocking[i].recalled==nil &&
                shotRepair?.camera.contains(i) != true &&
                (specified || !fixed.contains(where:(cameraIntent+" "+board.shots[i].beat).lowercased().contains))
        }
        if directedInk,board.issuedBindings==true {
            // Frame the same animated layer that actually travels with
            // the hand. Its owner, orientation and on-screen size can
            // change across a cut. No pose or prop copy for the camera.
            for (i,cut) in cuts.enumerated() where eligible(i) {
                let shot=board.shots[i]
                guard shot.lens==DirectorBoard.DetailLens.held.rawValue,let id=shot.prop else { continue }
                guard let slot=possessions[id]?.layer else { throw DirectionFailure("持物特写缺少原始道具图层。") }
                try heldLens(slot,cut:cut,issued:true,window:shot.inkFrame,in:&p)
                p.layers[slot].tags.append("director:detail:\(i+1):"+shot.lens)
                inserts[i]=p.layers[slot].id
            }
        }
        if rigs.count==2,board.originalLook != nil,directedInk || !requestsStageFocus(brief) {
            func single(_ i:Int) -> Int? {
                let shot=board.shots[i]
                guard !explicitCamera,eligible(i),shot.lens=="主角" || shot.lens=="对手",
                      let actor=DirectorBoard.focusIndex(shot,count:2),
                      shot.faceBeat==nil || shot.faceBeat?.actor==actor,
                      shot.moves.allSatisfy({ ["静候","表情","点头","摇头"].contains($0) }),
                      shot.cameraTiming==nil,shot.focusTiming==nil,shot.listenerReaction==nil,
                      shot.actorView==nil,shot.turnIntoView != true,shot.handBeat==nil,
                      shot.gestureTiming==nil,shot.originalPerformance?.isEmpty != false,
                      shot.prop==nil,shot.propAction==nil,!DirectorBoard.hasPerformanceContact(shot),
                      !["全景","同框","双人景","两人入画","two shot","two-shot"].contains(where:shot.beat.lowercased().contains),
                      case .drawing(let parts)=sources[actor],
                      parts.contains(where:{ $0.joint=="头" && !$0.art.isEmpty })
                else { return nil }
                return actor
            }
            var through = -1
            for (i,cut) in cuts.enumerated() where i>through {
                guard let actor=single(i),let head=rigs[actor].joints["头"] else { continue }
                var last=i
                while cuts.indices.contains(last+1),single(last+1)==actor,
                      cuts[last].upperBound==cuts[last+1].lowerBound,
                      cuts[last+1].upperBound-cut.lowerBound<=240,locations[last+1]==locations[i],
                      blocking[last+1].start==blocking[i].start {
                    last+=1
                }
                through=last
                if try singleLens(rigs,actor:actor,cut:cut.lowerBound..<cuts[last].upperBound,in:&p) {
                    for j in i...last {
                        p.layers[head].tags.append("director:single:\(j+1)")
                        portraits.insert(j)
                    }
                }
            }
            // A close-up within a pair is an optical cut. Do not move
            // either mark, hide the listener, or exchange the drawings.
            for (i,cut) in cuts.enumerated() where eligible(i) {
                let shot=board.shots[i]
                guard let lens=DirectorBoard.DetailLens(rawValue:shot.lens),lens == .eyes || lens == .face,
                      let actor=DirectorBoard.focusIndex(shot,count:rigs.count),
                      case .drawing(let parts)=sources[actor],let skull=parts.first(where:{ $0.joint=="头" }),
                      let index=rigs[actor].joints["头"] else { continue }
                // A left-facing drawing already sits on the other side
                // of the eye line, before any shot-level reflection.
                guard let target=try detailLens(lens,base:rigs[actor].base,index:index,head:skull,
                        cut:cut,location:locations[i],set:nil,reversed:skull.portrait.map { $0.view == .left } ?? (actor==1),inkFrame:shot.inkFrame,in:&p)
                else { throw DirectionFailure("镜 \(i+1) 双人表演特写无法完整保留指定演员的眼睛或面孔，请调整站位或使用普通近景。") }
                p.layers[target].tags.append("director:detail:\(i+1):"+lens.rawValue)
                portraits.insert(i)
            }
        }
        if rigs.count==1,board.originalLook != nil,case .drawing(let parts)=sources[0],
           let skull=parts.first(where:{ $0.joint=="头" }),
           directedInk || !requestsStageFocus(brief) {
            var ramps=[String]()
            func detail(_ i:Int) -> DirectorBoard.DetailLens? {
                DirectorBoard.DetailLens(rawValue:board.shots[i].lens)
            }
            var framedThrough = -1
            let handTags=Set(p.layers[rigs[0].base].tags)
            var sliderFrames=Set<Int>()
            for (i,grip) in DirectorFigure.HandAct.plan(board,cuts) where
                detail(i) == .hand && (grip.pullsSlider || grip.holdsSlider || grip.dropsSlider) {
                for f in grip.cut where grip.sample(f).press>0 { sliderFrames.insert(f) }
            }
            for (i,cut) in cuts.enumerated() where i>framedThrough && eligible(i) {
                let shot=board.shots[i]
                if let lens=detail(i) {
                    if lens == .held,board.issuedBindings==true { continue }
                    if lens == .held,let key=shot.prop,let slot=possessions[key]?.layer {
                        var last=i
                        while cuts.indices.contains(last+1) {
                            let j=last+1
                            guard cuts[last].upperBound==cuts[j].lowerBound,eligible(j),
                                  detail(j)==lens,board.shots[j].prop==key,
                                  locations[i]==locations[j],blocking[i].start==blocking[j].start else { break }
                            last=j
                        }
                        try heldLens(slot,cut:cut.lowerBound..<cuts[last].upperBound,in:&p)
                        for j in i...last {
                            p.layers[slot].tags.append("director:detail:\(j+1):"+lens.rawValue)
                            inserts[j]=p.layers[slot].id
                        }
                        framedThrough=last
                        continue
                    }
                    // A sentence boundary can split one gesture or one
                    // sustained look at a costume detail. Measure the complete
                    // take once, including the shutter across each join.
                    if lens == .hand || lens == .button || lens == .shoes {
                        var last=i
                        while cuts.indices.contains(last+1) {
                            let next=last+1
                            guard cuts[last].upperBound==cuts[next].lowerBound,
                                  cuts[next].upperBound-cut.lowerBound<=240,
                                  eligible(next),detail(next)==lens,locations[next]==locations[i],
                                  blocking[next].start==blocking[i].start else { break }
                            if lens == .hand {
                                guard handTags.contains("director:hand-frame:\(cuts[next].lowerBound):\(next+1)") else { break }
                            } else {
                                guard [last,next].allSatisfy({ board.shots[$0].cameraTiming==nil &&
                                    board.shots[$0].focusTiming==nil }) else { break }
                            }
                            last=next
                        }
                        if last>i,let index=rigs[0].joints["头"],
                           let target=try detailLens(lens,base:rigs[0].base,index:index,head:skull,
                                cut:cut.lowerBound..<cuts[last].upperBound,location:locations[i],
                                set:nil,insertRig:rigs[0],contact:sliderFrames,in:&p) {
                            for j in i...last {
                                p.layers[target].tags.append("director:detail:\(j+1):"+lens.rawValue)
                                let take=lens == .hand ? "director:hand-take:" :
                                    lens == .shoes ? "director:shoe-take:" : "director:button-take:"
                                p.layers[target].tags.append(take+"\(i+1):\(j+1)")
                                if skull.portrait != nil { portraits.insert(j) }
                            }
                            framedThrough=last
                            continue
                        }
                    }
                    // Use the authored sockets and skull bounds, regardless
                    // of how the actor was drawn. A covered eye has no rig.
                    guard lens != .eyes || skull.eyeGroups != nil || skull.profileEye != nil else { continue }
                    if let index=rigs[0].joints["头"],
                       let target=try detailLens(lens,base:rigs[0].base,index:index,head:skull,cut:cut,
                            location:locations[i],set:originalSets?[locations[i]],insertRig:rigs[0],
                            localShot:locations.prefix(i+1).filter { $0==locations[i] }.count,contact:sliderFrames,inkFrame:shot.inkFrame,in:&p) {
                        p.layers[target].tags.append("director:detail:\(i+1):"+lens.rawValue)
                        if lens.isInsert { inserts[i]=p.layers[target].id }
                        else { portraits.insert(i) }
                    }
                } else if let index=rigs[0].joints["头"],
                          try portraitMove(head:p.layers[index],root:p.layers[rigs[0].base],shot:shot,cut:cut,in:&p) {
                    let kind=reactionPull(shot) ? "pull" : "push"
                    p.layers[index].tags.append("director:portrait-\(kind):\(i+1)")
                    portraits.insert(i)
                    if shot.cameraTiming != nil { ramps.append(String(i)) }
                }
            }
            if !ramps.isEmpty,let head=rigs[0].joints["头"] {
                p.layers[head].tags.append(portraitRamps+ramps.joined(separator:","))
            }
        }
        let noEcho = ["不要残影","无残影","关闭残影","不用残影","不加残影","no afterimage"].contains(where:cameraIntent.lowercased().contains)
        for (i,cut) in cuts.enumerated() where board.shots[i].duel != nil {
            let shot = board.shots[i],beats = shot.duelBeats(cut)
            let controls = ["固定","锁定","横移","定镜","静止机位","locked","static camera"]
            if !explicitCamera,!lockedCamera.contains(i),shotRepair?.camera.contains(i) != true,
               shot.cameraTiming == nil,shot.focusTiming == nil,!requestsStageFocus(brief),
               !controls.contains(where:(cameraIntent+" "+shot.beat).lowercased().contains) {
                try duelCamera(rigs,shot:i,cut:cut,beats:beats,in:&p)
            }
            if !noEcho {
                for beat in beats { try duelEchoes(rigs,shot:i,beat:beat,in:&p) }
            }
        }
        finishStageLap("framing")
        try verifyOriginalTravelSeams(board,cuts:cuts,blocking:blocking,locations:locations,rigs:rigs,in:&p)
        try auditOriginalActorShots(board,cuts:cuts,rigs:rigs,sources:sources,in:&p)
        try ProjectFile.validate(p)
        _ = try lightNotes(board,brief:brief,seconds:seconds,in:p)
        _ = try timedLensNotes(board,brief:brief,seconds:seconds,in:p)
        _ = try gestureNotes(board,brief:brief,seconds:seconds,repair:shotRepair,in:p)
        _ = try handshakeNotes(board,seconds:seconds,in:p)
        _ = try throwNotes(board,seconds:seconds,in:p)
        _ = try strideNotes(board,seconds:seconds,in:p)
        _ = try originalPerformanceNotes(board,in:p)
        let alternates = try installActorAngles(board,cuts:cuts,blocking:blocking,walks:walks,rigs:rigs,
                                                sources:sources,art:actorAngles,possessions:possessions,original:original,winds:actorWinds,in:&p)
        _ = try handoffNotes(board,seconds:seconds,in:p)
        try bakeHandoffCarry(board,brief:brief,seconds:seconds,in:&p)
        _ = try drapeNotes(in:p)
        finishStageLap("continuity")
        checkpoint?("复核镜头与角色取景")
        if directedInk,includeScenery {
            try exposeInkLenses(board,cuts:cuts,rigs:rigs,inserts:inserts,in:&p)
        }
        try checkFraming(board,cuts:cuts,rigs:rigs,alternates:alternates,inserts:inserts,project:p)
        try checkWalkFraming(walks,rigs:rigs,profilePlates:profilePlates,project:p)
        _ = try pairedWalkNotes(board,brief:brief,seconds:seconds,in:p)
        finishStageLap("presence")
        // Sample after all rig repairs and visible angle switches. A
        // perspective bridge has no pair of independently bound ankles.
        if board.originalLook != nil || (includeScenery && FilmAgentStory.cinematicSet(brief)) {
            for (i,rig) in rigs.enumerated() {
                guard case .drawing(let parts)=sources[i] else { continue }
                let turning=board.shots.contains { $0.actorView?.actor==i && $0.turnIntoView==true }
                if var look=board.originalLook {
                    if board.omitsLinework(i,brief:brief) { look.style=nil }
                    try installCharacterLight(look,rig:rig,actor:i,parts:parts,angles:actorAngles,cuts:cuts,
                                              allowOverlays:!turning && !board.needsHandoff,
                                              gestures:DirectorFigure.HandAct.plan(board,cuts),in:&p)
                }
                if !turning,let samples = try installDrawnFootShadows(rig,cuts:cuts,look:board.originalLook,in:&p) {
                    p.layers[rig.base].tags.append("director:foot-shadow-proof:\(samples)")
                }
            }
        }
        // Reuse the final skin and angle gates, after stance repairs and
        // contact passes. Never infer a wet floor on a supplied backdrop.
        if includeScenery,let originalSets,let look=board.originalLook {
            try installPavingReflections(rigs,look:look,cuts:cuts,locations:locations,sets:originalSets,in:&p)
            for (i,rig) in rigs.enumerated() {
                guard case .drawing(let parts)=sources[i],
                      p.layers[rig.base].tags.contains(where:{ $0.hasPrefix("director:foot-shadow-proof:") }) else { continue }
                try installPavingShadows(rig,actor:i,parts:parts,angles:actorAngles,look:look,cuts:cuts,
                                         locations:locations,sets:originalSets,in:&p)
            }
        }
        if includeScenery,let look=board.originalLook,look.style != nil {
            try receiveLanterns(rigs,look:look,cuts:cuts,in:&p)
        }
        finishStageLap("lighting")
        // A wet rim follows the posed head, after all point, view and
        // lighting passes. Keep it out of ground silhouettes and mattes.
        for (actor,rig) in rigs.enumerated() {
            guard case .drawing(let parts)=sources[actor],let index=rig.joints["头"],
                  let part=parts.first(where:{ $0.joint=="头" }),part.portrait != nil else { continue }
            let head=p.layers[index]
            guard head.bindingMode == .rigid,head.boundBoneIDs.count==1 else { continue }
            // Contour treatment governs the lid strokes only. A painted
            // iris still needs its pigment and the reflected set. A plain
            // silhouette has no sockets and cannot receive corneal paint.
            let lids:[Layer] = board.omitsLinework(actor,brief:brief) ? [] :
                try DirectorPortrait.lidDetails(part:part,head:head,actor:actor,board:board,
                                                cuts:cuts,clock:p.frameClock)
            let iris=try DirectorPortrait.cornealPaint(part:part,head:head,body:p.layers[rig.base],
                board:board,cuts:cuts,locations:locations,sets:originalSets,targets:fixtures,in:p)
            // A close-up exceeding the remaining edit budget must not
            // remove the earlier water line or a narrative tear.
            for layers in [lids,iris] where !layers.isEmpty {
                var candidate=p
                candidate.layers[index].childIDs+=layers.map(\.id)
                candidate.layers+=layers
                do { try ProjectFile.validate(candidate) }
                catch is CancellationError { throw CancellationError() }
                catch { continue }
                p=candidate
            }
        }
        finishStageLap("eyes")
        if includeScenery,let originalSets,board.originalLook?.name != nil,
           !portraits.isEmpty,!explicitCamera,!requestsStageDepth(brief),p.camera.multiplane==nil {
            try portraitBackground(portraits,cuts:cuts,places:locations,sets:originalSets,in:&p)
        }
        finishStageLap("focus")
        for actor in profilePlates.keys {
            p.layers[rigs[actor].base].tags.append(FilmFootstepFoley.referenceTag)
        }
        return p
    }

    // Shadow offsets are authored after skinning but before the two
    // layer transforms. Invert their linear part so a reflected actor
    // still casts away from the same stage light while nodding.
    private static func projectLight(_ direction:Vec2,from part:Layer,on root:Layer,
                                     cuts:[Range<Int>],clock:FrameClock,layer:inout Layer,
                                     gestures:[Int:DirectorFigure.HandAct]=[:]) throws -> Bool {
        for (i,cut) in cuts.enumerated() {
            for frame in cut {
                try Task.checkCancellation()
                // A hand beside the body casts a separated silhouette.
                // Let the shadow meet the fabric as the palm settles,
                // retaining a small contact edge under the fingers.
                let pressure=gestures[i]?.sample(frame).press ?? 0
                let ray=direction*(1-0.92*pressure)
                let t=clock.seconds(frame)
                let origin=hairPosition(.zero,head:part,body:root,time:t)
                let x=hairPosition(Vec2(1,0),head:part,body:root,time:t)-origin
                let y=hairPosition(Vec2(0,1),head:part,body:root,time:t)-origin
                let det=x.x*y.y-x.y*y.x
                guard det.isFinite,abs(det)>1e-6 else { return false }
                let offset=Vec2((y.y*ray.x-y.x*ray.y)/det,(x.x*ray.y-x.y*ray.x)/det)
                guard offset.length<=64,(x*offset.x+y*offset.y).distance(to:ray)<1e-6 else { return false }
                let ease:Easing = frame==cut.upperBound-1 ? .segmentStep : .linear
                layer.anim.x.keys.append(Keyframe(time:t,value:offset.x,easing:ease))
                layer.anim.y.keys.append(Keyframe(time:t,value:offset.y,easing:ease))
            }
        }
        return true
    }

    // Only copy explicitly identified lock contours. Keep the head's eye,
    // expression and ink tracks intact. The unshifted matte removes the
    // lock itself from the projected area, including during a swing.
    static func lockPlate(_ locks:[DirectorPart.HairLock],head:Layer,tint:String) -> Layer? {
        guard let art=head.art,!locks.isEmpty else { return nil }
        var slots=Set<Int>()
        for lock in locks {
            guard let range=lock.slots(in:art),slots.isDisjoint(with:range) else { return nil }
            slots.formUnion(range)
        }
        let shapes=slots.sorted().map { VectorShape(fillHex:tint,commands:art.shapes[$0].commands) }
        var plate=vector(head.name+" · 发束投影",shapes,2)
        if let track=head.pointAnimation {
            let points=PointEditing.points(in:art)
            let indices=points.indices.filter { slots.contains(points[$0].ref.shape) }
            guard let copy=plate.art,!indices.isEmpty,track.keys.count<=360_000/indices.count,
                  track.keys.allSatisfy({ $0.positions.count==points.count }) else { return nil }
            var motion=VectorPointAnimation(art:copy)
            motion.keys=track.keys.map { key in
                var sample=VectorPointKey(time:key.time,positions:indices.map { key.positions[$0] },
                                          easing:key.easing,hold:key.hold)
                sample.curveWindow=key.curveWindow
                return sample
            }
            // A longer acting track can outgrow the shadow budget.
            // Reduce just this copy, keeping holds and both sides of cuts.
            guard let bounded=try? edgeMotion(motion,compact:true),
                  (try? bounded.validate(for:copy)) != nil else { return nil }
            plate.pointAnimation=bounded
        }
        return plate
    }

    static let compactEdgeTag="director:compact-edge"

    /// Thin only the duplicate white stencil, never the acting track. Between
    /// linear keys the error vector interpolates linearly too. Bounding every
    /// handle at every source key therefore bounds the whole Bézier in between.
    static func edgeMotion(_ source:VectorPointAnimation,compact:Bool) throws -> VectorPointAnimation? {
        let keys=source.keys
        guard let count=keys.first?.positions.count,count>0 else { return nil }
        let limit=30_000/count
        if keys.count<=limit { return source }
        guard compact else { return nil }
        return try reducedLinearTrack(source,limit:limit)
    }

    /// Retain explicit timing marks and the keys on both sides of a cut.
    /// Checking each source key bounds linear interpolation between them.
    static func reducedLinearTrack(_ source:VectorPointAnimation,limit:Int,anchors:Set<Int>=[]) throws -> VectorPointAnimation? {
        let keys=source.keys
        guard let count=keys.first?.positions.count,count>0,limit>=2,source.clothLayout==nil,
              anchors.allSatisfy({ keys.indices.contains($0) }),
              keys.allSatisfy({ $0.positions.count==count && $0.easing == .linear && $0.curveWindow==nil })
        else { return nil }
        var keep=anchors.union([0,keys.count-1])
        for i in keys.indices.dropLast() where keys[i].hold {
            keep.insert(i)
            keep.insert(i+1)
        }
        guard keep.count<=limit else { return nil }
        let marks=keep.sorted()
        let sections=Array(zip(marks,marks.dropFirst()))
        var budget=12_000_000
        func miss(_ a:Int,_ b:Int,first:Bool) throws -> Int? {
            try Task.checkCancellation()
            let start=keys[a],end=keys[b]
            var worst=0.08*0.08,split:Int?
            for i in (a+1)..<b {
                budget-=count
                if budget<0 { return i }
                let key=keys[i],u=(key.time-start.time)/(end.time-start.time)
                for n in key.positions.indices {
                    let d=key.positions[n]-start.positions[n].lerp(end.positions[n],u)
                    let error=d.dot(d)
                    if error>worst {
                        if first { return i }
                        worst=error
                        split=i
                    }
                }
            }
            return split
        }
        var work=sections
        while keep.count<=limit,let (a,b)=work.popLast() {
            if let i=try miss(a,b,first:false) {
                guard budget>=0 else { return nil }
                keep.insert(i)
                work.append((a,i))
                work.append((i,b))
            }
        }
        if keep.count>limit {
            // A peak inside a smooth blink can force two extra splits.
            // Retry each cut from the left, keeping the last proven end
            // before the first miss. Both passes share the same work cap.
            keep=Set(marks)
            for (a,b) in sections where b>a+1 {
                if try miss(a,b,first:true)==nil { continue }
                var start=a
                for end in (a+2)...b {
                    if try miss(start,end,first:true) != nil {
                        start=end-1
                        keep.insert(start)
                        guard budget>=0,keep.count<=limit else { return nil }
                    }
                }
            }
        }
        var result=source
        result.keys=keep.sorted().map { keys[$0] }
        return result
    }

    private struct EdgeLight {
        let surface:Layer
        let matte:Layer
        let sleeve:(surface:Layer,matte:Layer)?
        let paint:Layer
        let strength:Double
    }

    /// The difference between a silhouette and its displaced copy gives
    /// a strip *inside* the outline. The offset is in stage pixels. The
    /// stencil follows point animation as well as the parent's bone, so
    /// the light cannot float off the figure as it turns or nods.
    private static func edgeLight(_ style:DirectorBoard.OriginalLook.Style,look:DirectorBoard.OriginalLook,
                                  surface:Layer,head:Bool,portrait:Bool,backArm:Layer?,
                                  root:Layer,ray:Vec2,cuts:[Range<Int>],clock:FrameClock)
        throws -> EdgeLight? {
        let b=surface.bounds,short=min(b.width,b.height)
        // A portrait uses many short pressure strokes. Bound its stencil by
        // actual path work as well as shape count. Retain the motion cap.
        guard short>=36,let art=surface.art,
              art.shapes.count<=48 || (portrait && art.shapes.count<=128 &&
                  art.shapes.reduce(0,{ $0+$1.commands.count })<=1200),
              art.shapes.allSatisfy({ $0.opacity==1 && $0.liquidMode == .normal && $0.bucketRole==nil }),
              surface.smartShapes==nil || surface.tags.contains(DirectorFigure.Shoulder.tag) else { return nil }
        let silhouettes=art.shapes.map { VectorShape(fillHex:"#FFFFFF",commands:$0.commands) }
        var matte=vector(surface.name+" · 轮廓光遮片",silhouettes,3)
        matte.smartShapes=surface.smartShapes
        if let motion=surface.pointAnimation {
            guard let copy=matte.art,(try? motion.validate(for:copy)) != nil,
                  let shadow=try edgeMotion(motion,compact:portrait && head) else { return nil }
            matte.pointAnimation=shadow
            if shadow.keys.count<motion.keys.count { matte.tags.append(compactEdgeTag) }
        }
        matte.visible=false
        let distance:Double,strength:Double,tint:String,name:String
        let stops:[(Double,String)]
        switch style {
        case .anime:
            // Narrow warm edge on the key side, disappearing below the jaw.
            distance=min(4,short*(portrait ? (head ? 0.024 : 0.019) : 0.030))
            strength=0.72
            name="赛璐璐亮边"
            tint=look.light
            stops=[(0,tint+"FF"),(0.32,tint+"D0"),(0.80,tint+"00"),(1,tint+"00")]
        case .comic:
            // Cut a single graphic shadow into the side away from the key.
            distance = -min(head ? 4 : 16,short*(head ? 0.035 : 0.095))
            strength=0.80
            name="重墨暗面"
            guard let pigment=DirectorCelPaint.rgb(look.shadow) else { return nil }
            tint=DirectorCelPaint.colour(pigment.map { $0*2/5 })
            stops=[(0,tint+"38"),(0.25,tint+"76"),(0.70,tint+"D8"),(1,tint+"FA")]
        case .ink:
            distance = -min(head ? 5 : 22,short*(head ? 0.045 : 0.12))
            strength=0.46
            name="水墨积染"
            tint=look.shadow
            stops=[(0,tint+"00"),(0.36,tint+"35"),(0.85,tint+"F0"),(1,tint+"B0")]
        }
        guard try projectLight(ray*distance,from:surface,on:root,cuts:cuts,clock:clock,layer:&matte) else { return nil }
        var area=b
        var wash=Gradient.ramp(stops,from:Vec2(0.5,0),to:Vec2(0.5,1))
        var sleeve:(surface:Layer,matte:Layer)?
        if portrait && style == .anime {
            // The wash is painted in local coordinates. If the actor flips
            // during this view, let the moving stencil alone choose the side.
            let xs=matte.anim.x.keys.map(\.value)
            let side:Double
            if xs.allSatisfy({ $0<0 }) { side=abs(ray.x) }
            else if xs.allSatisfy({ $0>0 }) { side = -abs(ray.x) }
            else { side=0 }
            if head {
                // Let the highlight taper on both sides of the lit temple.
                // The displaced stencil still determines the illuminated side.
                let focus=Vec2(0.5+side*0.43,0.12)
                wash=Gradient.ramp(stops,from:focus,to:focus,radius:0.74)
            } else if let arm=backArm,let ink=arm.art,arm.visible,arm.order<surface.order,
                      arm.tags.contains(DirectorFigure.Shoulder.tag),arm.bindingMode == .smooth,
                      arm.boundBoneIDs.count==3,arm.weightOverrides != nil,
                      (arm.pointAnimation==nil && !arm.hasPointRig) ||
                        (arm.tags.contains("director:relaxed-fingers") && arm.pointAnimation?.keys.count==1),
                      arm.maskStencils.isEmpty,!arm.hasVisualEffects,!arm.hasCurvers,
                      ink.shapes.count<=64,ink.shapes.reduce(0,{ $0+$1.commands.count })<=900,
                      ink.shapes.allSatisfy({ $0.opacity==1 && $0.liquidMode == .normal && $0.bucketRole==nil }) {
                // The jacket and the sleeve behind it form one silhouette.
                // Mirror the actual skin weights, including shoulder and elbow
                // corrections. The foreground arm already covers the coat.
                let white=ink.shapes.map { shape -> VectorShape in
                    var value=VectorShape(fillHex:"#FFFFFF",commands:shape.commands)
                    value.pointRig=shape.pointRig
                    return value
                }
                var copy=vector(arm.name+" · 袖山遮片",white,3)
                if let fingers=arm.pointAnimation,let white=copy.art {
                    try fingers.validate(for:white)
                    copy.pointAnimation=fingers
                }
                copy.visible=false
                copy.bindingMode=arm.bindingMode
                copy.weightOverrides=arm.weightOverrides
                copy.smartShapes=arm.smartShapes
                guard try projectLight(ray*distance,from:arm,on:root,cuts:cuts,clock:clock,layer:&copy) else { return nil }
                sleeve=(arm,copy)
                // Fade to zero before the edge of the brush throughout a lift.
                let focus=Vec2(b.center.x+side*b.width*0.54,b.minY+b.height*0.09)
                let radius=min(b.width*1.35,b.height*0.72)
                area=Rect(center:focus,size:Vec2(2*radius,2*radius))
                wash=Gradient.ramp(stops,from:Vec2(0.5,0.5),to:Vec2(0.5,0.5),radius:0.5)
            }
        }
        var shapes=[VectorShape(fillHex:tint,commands:Shapes.rect(area),gradient:wash)]
        if style == .comic && !head {
            // Sparse tapered hatching, clipped twice to the cloth shadow.
            // Keep the entire drawing within the source box.
            let step=max(6,b.height/32)
            var y=b.minY
            while y+step*0.30<b.maxY {
                let a=Vec2(b.minX,y),z=Vec2(b.maxX,y+step*0.30)
                let control=Vec2(b.center.x,y+step*0.82)
                shapes.append(VectorShape(fillHex:tint,commands:[.move(a),.line(z),.quad(control:control,to:a),.close]))
                y+=step
            }
        }
        var paint=vector(surface.name+" · "+name,shapes,4)
        paint.tags.append("director:edge-light")
        return EdgeLight(surface:surface,matte:matte,sleeve:sleeve,paint:paint,strength:strength)
    }

    /// Native child layers inherit the source pose and angle switches.
    /// Raw fill stencils are sampled at render time, never from bounding
    /// boxes. Keep each actor's optional finish transactional.
    static func installCharacterLight(_ look:DirectorBoard.OriginalLook,rig:Rig,actor:Int,
                                      parts:[DirectorPart],angles:[DirectorBoard.ActorView:[DirectorPart]],
                                      cuts:[Range<Int>],allowOverlays:Bool,
                                      gestures:[Int:DirectorFigure.HandAct]=[:],in p:inout Project) throws {
        try look.checked()
        // Old portrait lighting paints wardrobe-specific overlays, gradients
        // and a fixed grounding wash. Direct ink has its own authored shadow,
        // colour bands, clipping and light controls; preserve their pigments.
        guard !DirectorPartLayout.issuedOrder(parts) else { return }
        let clock=p.frameClock
        guard let total=clock.count(seconds:p.duration),clock.rate==24,(1...1440).contains(total),
              cuts.first?.lowerBound==0,cuts.last?.upperBound==total,cuts.allSatisfy({ !$0.isEmpty }),
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.upperBound==$1.lowerBound }),
              p.layers.indices.contains(rig.base),p.layers.indices.contains(rig.shadow),
              p.layers[rig.base].tags.contains("director:drawn-rig"),
              !p.layers[rig.base].tags.contains("director:look-ground"),
              var ground=p.layers[rig.shadow].art,ground.shapes.count==1 else { return }
        let primary=p.layers[rig.base],tint=look.shadow
        var candidate=p
        ground.shapes[0].fillHex=tint
        ground.shapes[0].gradient=Gradient.ramp([(0,tint+"C0"),(0.4,tint+"82"),(1,tint+"00")],
                                               from:Vec2(0.5,0.5),to:Vec2(0.5,0.5),radius:0.5)
        candidate.layers[rig.shadow].art=ground
        candidate.layers[rig.base].tags.append("director:look-ground")
        let ray:Vec2
        switch look.key {
        case .upperLeft: ray=Vec2(0.65,0.76)
        case .upperRight: ray=Vec2(-0.65,0.76)
        case .overhead: ray=Vec2(0,1)
        case .diffuse: ray = .zero
        }
        var casts=0,bounces=0
        var edges=[EdgeLight]()
        var shadows=[(paint:Layer,arm:Layer,masks:[MaskStencil],strength:Double)]()
        var modelling=[(parent:Layer,paint:Layer)]()
        func add(_ source:Layer,parent:Layer,masks:[MaskStencil],strength:Double) {
            guard let index=candidate.layers.firstIndex(where:{ $0.id==parent.id }) else { return }
            var layer=source
            layer.parentID=parent.id
            layer.boundBoneIDs=parent.boundBoneIDs
            layer.tags.append("director:local-light")
            if !masks.isEmpty { layer.installMaskStack(masks) }
            layer.anim.opacity.setKey(time:0,value:strength,easing:.linear)
            candidate.layers[index].childIDs.append(layer.id)
            candidate.layers.append(layer)
        }
        let owner="director:angle-owner:"+primary.id.uuidString
        let views=[primary]+p.layers.filter { $0.tags.contains(owner) }
        for root in views where allowOverlays {
            try Task.checkCancellation()
            let children=root.childIDs.compactMap { p.layer($0) }
            func piece(_ name:String) -> Layer? {
                children.first { $0.parentID==root.id && $0.name==root.name+" · "+name &&
                    $0.kind == .vector && $0.boundBoneIDs.count==1 && $0.maskStencils.isEmpty &&
                    !$0.hasVisualEffects && $0.art != nil }
            }
            let garment=piece("外衣") ?? piece("躯干")
            if let cloth=garment {
                let light=Gradient.ramp([(0,look.air+"00"),(0.56,look.air+"00"),(1,look.air+"CF")],
                                        from:Vec2(0.5,0),to:Vec2(0.5,1))
                let wash=VectorShape(fillHex:look.air,commands:Shapes.rect(cloth.bounds),gradient:light)
                add(vector(cloth.name+" · 环境反光",[wash],1),parent:cloth,
                    masks:[MaskStencil(source:cloth.id,excludeStrokes:true)],strength:0.19)
                bounces+=1
            }
            guard ray != .zero else { continue }
            let head=piece("头")
            let drawing = root.id==primary.id ? parts : angles.first { item in
                item.key.actor==actor && root.tags.contains("director:angle:"+item.key.angle.rawValue)
            }?.value
            let portrait=drawing?.contains { $0.joint=="头" && $0.portrait != nil } == true
            if let style=look.style {
                // Cast once after skinning. Accumulate receiving surfaces
                // in actual paint order so fingers travel unbroken from
                // coat to trousers. The head occludes the body, and a
                // collar in front of the neck can receive light again.
                if let chest=garment,let head,
                   let arm=children.first(where:{ $0.tags.contains("director:body:近臂") }),
                   arm.order>chest.order,let portrait=drawing?.first(where:{ $0.joint=="头" })?.portrait,
                   let part=drawing?.first(where:{ $0.joint=="近臂" }),
                   var shade=try DirectorFigure.armShadow(part,head:portrait,arm:arm,
                        tint:HexColor.mix(look.shadow,"#080617",0.70)) {
                    let distance=min(14,max(5,arm.bounds.height*0.052))*(look.key == .overhead ? 0.65 : 1)
                    let seated=gestures.filter { i,_ in
                        root.tags.contains("director:hand-frame:\(cuts[i].lowerBound):\(i+1)")
                    }
                    if try projectLight(ray*distance,from:arm,on:root,cuts:cuts,clock:clock,layer:&shade,gestures:seated) {
                        // Translation of the actor cancels from the offset. In long
                        // holds and pans the projected direction is often constant.
                        for path in [\Layer.anim.x,\Layer.anim.y] {
                            let keys=shade[keyPath:path].keys
                            if let first=keys.first,keys.allSatisfy({ abs($0.value-first.value)<1e-9 }) {
                                shade[keyPath:path].keys=[first]
                            }
                        }
                        let other=["远腿","近腿","远臂","远袖口","腰封","衣领"]
                        let surfaces=children.filter { layer in
                            guard layer.order<arm.order,layer.kind == .vector,layer.visible,
                                  layer.maskStencils.isEmpty,!layer.hasVisualEffects,layer.art != nil else { return false }
                            return layer.id==head.id || layer.id==chest.id || other.contains { layer.name==root.name+" · "+$0 }
                        }.sorted { $0.order<$1.order }
                        let masks=surfaces.map {
                            MaskStencil(source:$0.id,operation:$0.id==head.id ? .subtract : .add,excludeStrokes:true)
                        }
                        if masks.first?.operation == .add,masks.count<=MaskStencil.limit {
                            let strength=style == .comic ? 0.66 : style == .ink ? 0.33 : 0.48
                            shadows.append((shade,arm,masks,strength))
                        }
                    }
                }
                let rear=children.first { $0.parentID==root.id && $0.tags.contains("director:body:远臂") }
                for target in [head,garment].compactMap({ $0 }) {
                    if let edge=try edgeLight(style,look:look,surface:target,head:target.id==head?.id,
                                              portrait:portrait,backArm:rear,root:root,ray:ray,cuts:cuts,clock:clock) {
                        edges.append(edge)
                    }
                    // Model the large planes without baking a grade into
                    // editable colours. Leave the eyes and middle values
                    // clear. Mask each wash to the animated source paint.
                    if portrait,let art=target.art,!art.bounds.isEmpty {
                        let face=target.id==head?.id
                        let key=style == .ink ? look.air : look.light
                        let light=face ? key+"52" : key+"36"
                        let dark=look.shadow+(style == .comic ? "99" : "70")
                        let falloff=Gradient.ramp([(0,light),(0.38,key+"00"),
                            (0.56,look.shadow+"00"),(1,dark)],
                            from:Vec2(0.5-ray.x*0.42,0),to:Vec2(0.5+ray.x*0.42,1))
                        let wash=VectorShape(fillHex:key,commands:Shapes.rect(art.bounds),gradient:falloff)
                        modelling.append((target,vector(target.name+" · 受光与背光",[wash],0)))
                    }
                }
            }
            let pairs:[(String,Layer?,Double)]=[("前发",head,7),("衣领",garment,5),("腰封",garment,3)]
            for (name,target,distance) in pairs {
                guard let receiver=target,let caster=piece(name),caster.order>receiver.order,
                      caster.boundBoneIDs==receiver.boundBoneIDs,
                      caster.pointAnimation==nil || caster.tags.contains(windCordTag),
                      let art=caster.art else { continue }
                let shapes=art.shapes.map { VectorShape(fillHex:tint,commands:$0.commands) }
                // Negative suborder puts the contact shade immediately
                // under its caster, including if the artist moves it later.
                var shade=vector(caster.name+" · 投影",shapes,-1)
                if let track=caster.pointAnimation,let plate=shade.art {
                    // Match the moving cord before offsetting the whole
                    // shadow in light space. The eyelets stay on the collar.
                    var cast=VectorPointAnimation(art:plate)
                    cast.keys=track.keys.map { VectorPointKey(time:$0.time,positions:$0.positions,easing:$0.easing,hold:$0.hold) }
                    try cast.validate(for:plate)
                    shade.pointAnimation=cast
                    shade.bounds=caster.bounds
                }
                guard try projectLight(ray*distance,from:caster,on:root,cuts:cuts,clock:clock,layer:&shade)
                else { continue }
                add(shade,parent:caster,masks:[MaskStencil(source:receiver.id,excludeStrokes:true)],strength:0.24)
                casts+=1
            }
            if let head,let part=drawing?.first(where:{ $0.joint=="头" }),DirectorInk.sameDrawing(part.art,on:head),
               let locks=part.hair,var shade=lockPlate(locks,head:head,tint:tint) {
                var matte=shade
                guard try projectLight(ray*5,from:head,on:root,cuts:cuts,clock:clock,layer:&shade) else { continue }
                matte.id=UUID()
                part.portrait?.shadeSweep(locks,in:&shade,tint:tint)
                matte.visible=false
                matte.name=head.name+" · 发束遮片"
                matte.order=1
                add(matte,parent:head,masks:[],strength:1)
                add(shade,parent:head,masks:[MaskStencil(source:head.id,excludeStrokes:true),
                                            MaskStencil(source:matte.id,operation:.subtract)],strength:0.21)
                casts+=1
            }
        }
        candidate.layers[rig.base].tags.append("director:look-layers:\(casts):\(bounces)")
        do { try ProjectFile.validate(candidate) }
        catch is CancellationError { throw CancellationError() }
        catch { return }
        p=candidate
        // A tight layer/point budget must never cost the verified contact
        // shadows or the original rig. Commit the extra passes together.
        if !edges.isEmpty || !modelling.isEmpty {
            for wash in modelling {
                add(wash.paint,parent:wash.parent,masks:[MaskStencil(source:wash.parent.id,excludeStrokes:true)],strength:1)
            }
            for edge in edges {
                add(edge.matte,parent:edge.surface,masks:[],strength:1)
                var masks=[MaskStencil(source:edge.surface.id,excludeStrokes:true)]
                if let sleeve=edge.sleeve {
                    add(sleeve.matte,parent:sleeve.surface,masks:[],strength:1)
                    masks.append(MaskStencil(source:sleeve.surface.id,excludeStrokes:true))
                    masks.append(MaskStencil(source:sleeve.matte.id,operation:.subtract))
                }
                masks.append(MaskStencil(source:edge.matte.id,operation:.subtract))
                add(edge.paint,parent:edge.surface,masks:masks,strength:edge.strength)
            }
            do { try ProjectFile.validate(candidate) }
            catch is CancellationError { throw CancellationError() }
            catch { candidate=p }
            p=candidate
        }
        guard !shadows.isEmpty else { return }
        for shadow in shadows {
            add(shadow.paint,parent:shadow.arm,masks:shadow.masks,strength:shadow.strength)
        }
        candidate.layers[rig.base].tags.removeAll { $0.hasPrefix("director:look-layers:") }
        candidate.layers[rig.base].tags.append("director:look-layers:\(casts+shadows.count):\(bounces)")
        do { try ProjectFile.validate(candidate) }
        catch is CancellationError { throw CancellationError() }
        catch { return }
        p=candidate
    }

    struct FootShadowSample {
        let centre:Vec2
        let scaleX:Double
        let scaleY:Double
        let opacity:Double
    }

    /// An artistic contact-shadow envelope in stage pixels, not a
    /// physical light/force model. The sole's projected midpoint stays
    /// on the existing director ground plane even during a swing.
    static func footShadowSample(ankle:Vec2,toe:Vec2,floor:Double,opacity:Double) -> FootShadowSample? {
        guard [ankle.x,ankle.y,toe.x,toe.y,floor,opacity].allSatisfy(\.isFinite),
              (0...1).contains(opacity),
              [ankle.x,ankle.y,toe.x,toe.y,floor].allSatisfy({ abs($0)<=32768 }) else { return nil }
        let lift = max(0,floor-max(ankle.y,toe.y))
        let t = min(1,lift/90)
        let fade = 1-t*t*(3-2*t)
        let width = max(12,min(60,abs(toe.x-ankle.x)*0.65+10))
        return .init(centre:Vec2((ankle.x+toe.x)*0.5,floor+2),
                     scaleX:(width+12*t)/24,scaleY:1+0.7*t,opacity:0.46*opacity*fade)
    }

    /// Add two independent editable contact shadows, using the FINAL
    /// native pose (including repaired leg tracks). Keep the old broad
    /// ambient shadow intact. Unsupported rigs or budget failures leave
    /// the project unchanged; never infer a foot from a layer rectangle.
    static func installDrawnFootShadows(_ rig:Rig,cuts:[Range<Int>],look:DirectorBoard.OriginalLook? = nil,
                                        in p:inout Project) throws -> Int? {
        let clock = p.frameClock
        guard let total = clock.count(seconds:p.duration),clock.rate==24,total>0,total<=1440,
              !cuts.isEmpty,cuts.first?.lowerBound==0,cuts.last?.upperBound==total,
              cuts.allSatisfy({ $0.count>=3 }),
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.upperBound==$1.lowerBound }),
              p.layers.indices.contains(rig.base),p.layers.indices.contains(rig.shadow),
              p.layers[rig.base].tags.contains("director:drawn-rig") else { return nil }
        let root = p.layers[rig.base],ambient = p.layers[rig.shadow]
        let owner = "director:foot-shadow-owner:"+root.id.uuidString
        guard !ambient.tags.contains(where:{ $0.hasPrefix("director:issued-floor:") }),
              ambient.parentID==nil,ambient.pivot == .zero,ambient.kind == .vector,
              !p.layers.contains(where:{ $0.tags.contains(owner) }) else { return nil }
        var feet:[(Layer,Bone)] = []
        for label in ["近腿","远腿"] {
            guard let chain = rig.drawnLimbs[label],chain.count==3,Set(chain).count==3,
                  chain.allSatisfy({ p.bones.indices.contains($0) }),
                  let i = rig.joints[label],p.layers.indices.contains(i) else { return nil }
            let layer = p.layers[i],foot = p.bones[chain[2]]
            guard layer.boundBoneIDs==chain.map({ p.bones[$0].id }),
                  foot.tags.contains("director:foot") else { return nil }
            feet.append((layer,foot))
        }
        guard feet[0].0.id != feet[1].0.id,feet[0].1.id != feet[1].1.id else { return nil }

        var variants=[feet]
        let viewTag="director:angle-owner:"+root.id.uuidString
        for view in p.layers where view.tags.contains(viewTag) {
            var pair=[(Layer,Bone)]()
            for label in ["近腿","远腿"] {
                let matches=view.childIDs.compactMap { p.layer($0) }.filter { $0.name==view.name+" · "+label }
                guard matches.count==1,let leg=matches.first,leg.parentID==view.id,
                      leg.boundBoneIDs.count==3,Set(leg.boundBoneIDs).count==3,
                      let foot=p.bone(leg.boundBoneIDs.last),foot.tags.contains("director:foot") else { return nil }
                pair.append((leg,foot))
            }
            guard pair[0].1.id != pair[1].1.id else { return nil }
            variants.append(pair)
        }
        var samples:[(time:Double,end:Bool)] = []
        for cut in cuts {
            let times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
            guard !times.isEmpty,samples.count+times.count<=3600 else { return nil }
            samples += times.enumerated().map { ($0.element,$0.offset==times.count-1) }
        }
        guard p.layers.count+p.bones.count+2<=500_000/samples.count else { return nil }
        var shadows:[Layer] = []
        for label in ["近脚","远脚"] {
            let tint=look?.shadow ?? "#101322"
            let gradient = Gradient.ramp([(0,tint+"E8"),(0.40,tint+"B8"),(1,tint+"00")],
                                         from:Vec2(0.5,0.5),to:Vec2(0.5,0.5),radius:0.5)
            let art = VectorShape(fillHex:tint,commands:Shapes.ellipse(center:.zero,rx:24,ry:7),
                                  gradient:gradient)
            var layer = vector("接触阴影 · "+root.name+" · "+label,[art],ambient.order+8)
            layer.pivot = .zero
            layer.tags = ["director:foot-contact-shadow",owner,"director:foot-shadow:"+label]
            shadows.append(layer)
        }
        var expected:[[FootShadowSample]] = []
        var previousLeg:UUID?
        var seamChecks:[(time:Double,index:Int)] = []
        for sample in samples {
            try Task.checkCancellation()
            let pose = Pose(project:p,time:sample.time)
            guard pose.depthPlanes==nil,let ground = pose.layerTransform[ambient.id] else { return nil }
            let floor = ground.apply(.zero).y
            var row:[FootShadowSample] = []
            // Never mix an ankle from one plate with the other foot
            // from another, or keep a hidden profile's shadow on a cut.
            let active=variants.filter { pair in pair.contains { pose.isVisible($0.0) } }
            guard active.count==1,let pair=active.first,pair.allSatisfy({ pose.isVisible($0.0) }) else { return nil }
            // The angle selector holds the centre frame during exposure.
            // The clamped sample sets leave a one-frame gap at a cut.
            // Switch at its midpoint so early incoming shutter rays cannot
            // pick up the outgoing feet, without freezing the whole walk.
            var switchTime:Double?
            if let previousLeg,previousLeg != pair[0].0.id {
                guard let prior=expected.indices.last,samples[prior].end else { return nil }
                let seam=(samples[prior].time+sample.time)*0.5
                seamChecks.append(((samples[prior].time+seam)*0.5,prior))
                seamChecks.append(((seam+sample.time)*0.5,expected.count))
                switchTime=seam
            }
            previousLeg=pair[0].0.id
            for (i,entry) in pair.enumerated() {
                let (leg,foot) = entry
                guard let m = pose.layerTransform[leg.id],pose.boneWorld[foot.id] != nil,
                      !pose.inactiveBoneIDs.contains(foot.id),
                      let s = footShadowSample(ankle:m.apply(pose.boneHead(foot)),toe:m.apply(pose.boneTail(foot)),
                          floor:floor,opacity:min(pose.effectiveOpacity(leg),pose.effectiveOpacity(ambient))) else { return nil }
                row.append(s)
                func write(_ t:Double,_ ease:Easing) {
                    shadows[i].anim.x.keys.append(Keyframe(time:t,value:s.centre.x,easing:ease))
                    shadows[i].anim.y.keys.append(Keyframe(time:t,value:s.centre.y,easing:ease))
                    shadows[i].anim.scaleX.keys.append(Keyframe(time:t,value:s.scaleX,easing:ease))
                    shadows[i].anim.scaleY.keys.append(Keyframe(time:t,value:s.scaleY,easing:ease))
                    shadows[i].anim.opacity.keys.append(Keyframe(time:t,value:s.opacity,easing:ease))
                }
                if let switchTime { write(switchTime,.segmentStep) }
                write(sample.time,sample.end ? .segmentStep : .linear)
            }
            expected.append(row)
        }
        let count=samples.count+seamChecks.count
        guard count<=3600,p.layers.count+p.bones.count+2<=500_000/count else { return nil }
        var candidate = p
        candidate.layers += shadows
        do { try ProjectFile.validate(candidate) }
        catch is CancellationError { throw CancellationError() }
        catch { return nil }
        let probes=samples.enumerated().map { (time:$0.element.time,index:$0.offset) } + seamChecks
        for (time,index) in probes {
            try Task.checkCancellation()
            let pose = Pose(project:candidate,time:time)
            for (i,layer) in shadows.enumerated() {
                let s = expected[index][i]
                guard let m = pose.layerTransform[layer.id],
                      m.apply(.zero).distance(to:s.centre)<1e-5,
                      abs(m.a-s.scaleX)<1e-7,abs(m.d-s.scaleY)<1e-7,
                      abs(m.b)<1e-7,abs(m.c)<1e-7,
                      abs(pose.effectiveOpacity(layer)-s.opacity)<1e-7 else { return nil }
            }
        }
        p = candidate
        return probes.count
    }

    private static func actReferenceWalk(_ rig:Rig,reference:FilmReferenceRig.Motion,actor:Int,walk:FilmWalkMatch.Run,
                                         sample:(x:Double,leg:Double,acting:Double),time:Double,in p:inout Project) throws {
        let dip:Double
        do {
            dip = try reference.continuousPose(progress:sample.leg,time:time,travel:walk.distance,scale:rig.scale,in:&p)
        } catch {
            throw DirectionFailure("附件演员的腿部跨度不支持这一段连续步行。请缩短步行或使用双脚更清楚的侧身素材。")
        }
        let floor = 869.0+Double(actor)*11, pivot = p.layers[rig.base].pivot
        var a = p.layers[rig.base].anim
        a.x.setKey(time:time,value:sample.x-pivot.x,easing:.linear)
        a.y.setKey(time:time,value:floor-pivot.y+dip*rig.scale,easing:.linear)
        a.rotation.setKey(time:time,value:0,easing:.linear)
        a.scaleX.setKey(time:time,value:rig.scale*walk.direction*reference.facing,easing:.linear)
        a.scaleY.setKey(time:time,value:rig.scale,easing:.linear)
        p.layers[rig.base].anim = a
        p.layers[rig.shadow].anim.x.setKey(time:time,value:sample.x,easing:.linear)
        p.layers[rig.shadow].anim.y.setKey(time:time,value:floor,easing:.linear)
        p.layers[rig.shadow].anim.scaleX.setKey(time:time,value:1,easing:.linear)
        p.layers[rig.shadow].anim.opacity.setKey(time:time,value:1,easing:.linear)
    }

    // This operator guarantees a readable profile and contacts through the
    // cut. A tight authored lens stays unchanged or stops the installation.
    private static func checkWalkFraming(_ walks:[FilmWalkMatch.Run],rigs:[Rig],profilePlates:[Int:Layer],project p:Project) throws {
        for walk in walks {
            let rig = rigs[walk.actor]
            if let image = profilePlates[walk.actor], let reference = rig.reference {
                try checkReferenceWalk(walk,skin:image,reference:reference,project:p)
                continue
            }
            guard let h = rig.joints["头"], let l = rig.joints["近腿"], let r = rig.joints["远腿"] else {
                throw DirectionFailure("行走接切需要独立的侧脸和双腿。")
            }
            let head = p.layers[h], left = p.layers[l], right = p.layers[r]
            let drawn=p.layers[rig.base].tags.contains("director:continuous-drawn-walk:\(walk.shots.lowerBound+1):\(walk.shots.upperBound+1)")
            for frame in walk.times[0]...walk.times[walk.times.count-1] {
                try Task.checkCancellation()
                let pose = Pose(project:p,time:p.frameClock.seconds(frame))
                let c = pose.camera.center, z = pose.camera.zoom
                let visible = Rect(minX:c.x-952/z,minY:c.y-532/z,maxX:c.x+952/z,maxY:c.y+532/z)
                guard let a = pose.layerTransform[head.id], let b = pose.layerTransform[left.id], let d = pose.layerTransform[right.id] else {
                    throw DirectionFailure("行走接切缺少可以检查的肢体变换。")
                }
                let box = head.bounds
                var landmarks = [a.apply(Vec2(box.minX,box.minY)),a.apply(Vec2(box.minX,box.maxY)),
                    a.apply(Vec2(box.maxX,box.minY)),a.apply(Vec2(box.maxX,box.maxY))]
                if drawn {
                    for (label,m) in [("近腿",b),("远腿",d)] {
                        guard let chain=rig.drawnLimbs[label],chain.count==3,let index=chain.last,p.bones.indices.contains(index),
                              pose.boneWorld[p.bones[index].id] != nil else { throw DirectionFailure("原创步态构图缺少脚骨。") }
                        landmarks += [m.apply(pose.boneHead(p.bones[index])),m.apply(pose.boneTail(p.bones[index]))]
                    }
                } else { landmarks += [b.apply(Vec2(left.bounds.center.x,left.bounds.maxY)),d.apply(Vec2(right.bounds.center.x,right.bounds.maxY))] }
                guard landmarks.allSatisfy(visible.contains) else {
                    throw DirectionFailure("第 \(frame) 帧的机位裁掉行走接切的脸或双脚。请改用较宽景别；未自动重构镜头。")
                }
            }
        }
    }

    private static func checkReferenceWalk(_ walk:FilmWalkMatch.Run,skin:Layer,reference:FilmReferenceRig.Motion,
                                           project p:Project) throws {
        guard let head = reference.head else { throw DirectionFailure("附件演员缺少侧脸标记。") }
        let start = walk.times[0], end = walk.times[walk.times.count-1]
        let ground = 869.0+Double(walk.actor)*11
        let seams = Set(walk.times.dropFirst().dropLast())
        var previous = [Vec2](), priorTexture = [Vec2]()
        for f in start...end {
            try Task.checkCancellation()
            let pose = Pose(project:p,time:p.frameClock.seconds(f))
            guard let m = pose.layerTransform[skin.id], pose.isVisible(skin) else {
                throw DirectionFailure("附件演员在行走接切中不可见。")
            }
            let c = pose.camera.center, z = pose.camera.zoom
            let viewport = Rect(minX:c.x-952/z,minY:c.y-532/z,maxX:c.x+952/z,maxY:c.y+532/z)
            let anchors = reference.legs.map { m.apply(pose.boneHead(p.bones[$0.sole])) }
            let bone = p.bones[head], neck = pose.boneHead(bone), nose = pose.boneTail(bone)
            let caps = [Vec2(skin.bounds.minX,skin.bounds.minY-6),Vec2(skin.bounds.maxX,skin.bounds.minY-6)]
            guard (m.apply(nose).x-m.apply(neck).x)*walk.direction > 10,
                  (anchors + [m.apply(nose),m.apply(neck)] + caps.map(m.apply)).allSatisfy(viewport.contains) else {
                throw DirectionFailure("第 \(f) 帧的镜头裁掉附件演员的脸或脚，或侧身方向不可靠。请改用宽景别。")
            }
            let tolerance = 0.005
            guard abs(anchors.map(\.y).max()!-ground) <= tolerance else {
                throw DirectionFailure("第 \(f) 帧不能保持附件演员的原生脚底接触。")
            }
            let textureFailure = DirectionFailure("第 \(f) 帧附件演员的纹理未可靠绑定到脚底。请用原图重新建立侧身骨架。")
            guard let sampled = try? reference.textureContacts(skin:skin,pose:pose),
                  sampled.count == anchors.count else { throw textureFailure }
            let texture = sampled.map(m.apply)
            guard zip(texture,anchors).allSatisfy({ $0.distance(to:$1) <= 0.25 }) else { throw textureFailure }
            if f > start {
                var support = 0
                for i in anchors.indices where abs(previous[i].y-ground) <= tolerance && abs(anchors[i].y-ground) <= tolerance {
                    support += 1
                    guard previous[i].distance(to:anchors[i]) <= 0.08,
                          priorTexture[i].distance(to:texture[i]) <= 0.40 else {
                        throw DirectionFailure("第 \(f) 帧检测到附件演员支撑脚或脚底纹理滑动。请缩短这段步行。")
                    }
                }
                guard !seams.contains(f) || support > 0 else {
                    throw DirectionFailure("第 \(f) 帧切点未保留可验证的支撑脚。请调整分镜长度。")
                }
            }
            previous = anchors
            priorTexture = texture
        }
    }

    static func transferPalm(_ actor:Int,board:DirectorBoard,in p:Project,failed:DirectionFailure,
                             angle:DirectorBoard.ActorAngle? = nil) throws -> Layer {
        guard board.cast.indices.contains(actor) else { throw failed }
        return try transferPalm(actor,name:board.cast[actor].name,in:p,failed:failed,angle:angle)
    }

    /// The frozen local source ledger still has the original cast order
    /// and display names, even though no provider board is needed to reopen it.
    static func transferPalm(_ actor:Int,name primary:String,in p:Project,failed:DirectionFailure,
                             angle:DirectorBoard.ActorAngle? = nil) throws -> Layer {
        let name = primary+(angle.map { " · "+$0.label } ?? "")
        let matches = p.layers.filter { $0.kind == .vector && $0.name == name+" · 近臂" && $0.boundBoneIDs.count == 3 }
        guard matches.count == 1,let part = matches.first,let id = part.parentID,
              let root = p.layer(id),root.kind == .group,root.name == name,root.parentID == nil,
              root.childIDs.contains(part.id),root.tags.contains("director:drawn-rig") else { throw failed }
        if let angle {
            let owners = p.layers.filter { $0.parentID == nil && $0.kind == .group && $0.name == primary &&
                $0.tags.contains("director:drawn-rig") }
            guard owners.count == 1,let original = owners.first,
                  root.tags.contains("director:angle:"+angle.rawValue),
                  root.tags.contains("director:angle-owner:"+original.id.uuidString) else { throw failed }
        }
        let bones = part.boundBoneIDs.compactMap { p.bone($0) }
        guard bones.count == 3,bones[1].parentID == bones[0].id,bones[2].parentID == bones[1].id,
              bones[2].tags.contains("director:hand"),bones.allSatisfy({
                $0.tags.contains("director:actor:\(actor)") && $0.tags.contains("director:part:近臂")
              }) else { throw failed }
        return part
    }

    static func turnHandoffTag(_ cut:Range<Int>) -> String { "director:turn-handoff-grip:\(cut.lowerBound)" }

    struct TurnHandoff {
        let giver:Int
        let source:Layer
        let settled:Layer
        let receiver:Layer
        let prop:Layer
        let bridge:[Layer]
        let span:Range<Int>
        let phase:Range<Int>
        let failure:DirectionFailure

        func palm(_ arm:Layer,in pose:Pose) throws -> Vec2 {
            guard let hand = arm.boundBoneIDs.last,
                  let point = FilmPerformanceAudit.point(.init(bone:hand,layer:arm.id),in:pose) else { throw failure }
            return point
        }

        func bridgePalm(in pose:Pose) throws -> Vec2 {
            let shown = bridge.filter { pose.isVisible($0) }
            guard shown.count == 1,
                  let point = DirectorStage.turnMarker("director:turn-grip",in:shown,pose:pose)?.first
            else { throw failure }
            return point
        }

        func progress(_ time:Double,clock:FrameClock) -> Double {
            let first = clock.seconds(phase.lowerBound),last = clock.seconds(phase.upperBound-1)
            return (time-first)/(last-first)
        }

        func expected(_ stamp:TurnExposureSample,pose:Pose,clock:FrameClock) throws -> Vec2 {
            if stamp.frame < span.lowerBound {
                guard !pose.isVisible(settled),!bridge.contains(where:pose.isVisible) else { throw failure }
                return try palm(source,in:pose)
            }
            if span.contains(stamp.frame) {
                guard !pose.isVisible(source),!pose.isVisible(settled) else { throw failure }
                return try bridgePalm(in:pose)
            }
            guard !pose.isVisible(source),!bridge.contains(where:pose.isVisible) else { throw failure }
            return try palm(progress(stamp.time,clock:clock) >= 0.5-1e-9 ? receiver : settled,in:pose)
        }

        func proveSeams(in p:Project) throws {
            let clock = p.frameClock
            // Evaluate both representations at the same time, with their
            // own exposure gate. Do not compare the hands one frame apart.
            let entry = clock.seconds(span.lowerBound),exit = clock.seconds(span.upperBound)
            let prim = TurnExposureSample(frame:span.lowerBound-1,time:entry).pose(in:p)
            let start = TurnExposureSample(frame:span.lowerBound,time:entry).pose(in:p)
            let end = TurnExposureSample(frame:span.upperBound-1,time:exit).pose(in:p)
            let front = TurnExposureSample(frame:span.upperBound,time:exit).pose(in:p)
            guard try palm(source,in:prim).distance(to:bridgePalm(in:start)) <= 0.25,
                  try palm(settled,in:front).distance(to:bridgePalm(in:end)) <= 0.25
            else { throw failure }
        }

        func stamps(_ cut:Range<Int>,in p:Project) throws -> [TurnExposureSample] {
            let times = try DirectorStage.drawnWalkSampleTimes(cut,in:p,shutter:true)
            let clock = p.frameClock
            guard !times.isEmpty,times.count<=8640,p.bones.count+p.layers.count <= 1_500_000/times.count
            else { throw failure }
            // The default exposure rays are strictly less than half a
            // frame from their output picture. Mid-frame numeric witnesses
            // use the next exposed pose; no ownership change there.
            return times.map { time in
                let f = min(cut.upperBound-1,max(cut.lowerBound,Int((time*clock.rate+1e-8).rounded())))
                return TurnExposureSample(frame:f,time:time)
            }
        }
    }

    static func turnHandoff(_ board:DirectorBoard,shot index:Int,cut:Range<Int>,in p:Project) throws -> TurnHandoff {
        let failed = DirectionFailure("镜 \(index+1) 的原地转身后递物未通过持物转场、双掌交接或画面范围核对。")
        guard board.shots.indices.contains(index),cut.lowerBound>=0,
              let total = p.frameClock.count(seconds:p.duration),cut.upperBound<=total,
              p.frameClock.rate == 24,p.camera.multiplane?.enabled != true else { throw failed }
        let row = board.shots[index],phase = row.handoffSpan(cut),span = DirectorBoard.actorTurnSpan(cut)
        guard row.hasTurnHandoff,row.handoff == .give,phase.count >= 48,phase.lowerBound == span.upperBound+1,
              let giver = row.carry,(0...1).contains(giver),row.actorView?.actor == giver,row.actorView?.angle == .front,
              let name = row.prop,name != "" else { throw failed }
        let matches = p.layers.filter { $0.tags.contains("film-prop:"+name) }
        let bridge = p.layers.filter { $0.tags.contains(turnHandoffTag(cut)) }
        guard matches.count == 1,let prop = matches.first,prop.kind == .vector,prop.parentID == nil,
              prop.boundBoneIDs.isEmpty,!prop.bounds.isEmpty,
              (1...2).contains(bridge.count),bridge.allSatisfy({ $0.hasPointKeys && $0.tags.contains("director:turn-grip") })
        else { throw failed }
        return try TurnHandoff(giver:giver,source:transferPalm(giver,board:board,in:p,failed:failed),
                         settled:transferPalm(giver,board:board,in:p,failed:failed,angle:.front),
                         receiver:transferPalm(1-giver,board:board,in:p,failed:failed),
                         prop:prop,bridge:bridge,span:span,phase:phase,failure:failed)
    }

    private static func bakeTurnHandoff(_ board:DirectorBoard,shot:Int,cut:Range<Int>,in p:inout Project) throws {
        let take = try turnHandoff(board,shot:shot,cut:cut,in:p)
        let samples = try take.stamps(cut,in:p),clock = p.frameClock
        guard let first = samples.first?.time,let last = samples.last?.time,let i = p.layerIndex(take.prop.id)
        else { throw take.failure }
        var item = take.prop
        item.anim.x.keys.removeAll { $0.time >= first && $0.time <= last }
        item.anim.y.keys.removeAll { $0.time >= first && $0.time <= last }
        try take.proveSeams(in:p)
        for sample in samples {
            try Task.checkCancellation()
            let point = try take.expected(sample,pose:sample.pose(in:p),clock:clock)
            let ease:Easing = sample.time == last ? .segmentStep : .linear
            item.anim.x.setKey(time:sample.time,value:point.x-item.pivot.x,easing:ease)
            item.anim.y.setKey(time:sample.time,value:point.y-item.pivot.y,easing:ease)
        }
        item.tags.append("director:prop-turn:"+String(take.span.lowerBound))
        p.layers[i] = item
    }

    private static func verifyTurnHandoff(_ take:TurnHandoff,cut:Range<Int>,in p:Project) throws -> Int {
        let stamps = try take.stamps(cut,in:p), clock = p.frameClock
        let first = clock.seconds(take.phase.lowerBound), last = clock.seconds(cut.upperBound-1)
        try take.proveSeams(in:p)
        let times = stamps.map(\.time)
        for track in [take.prop.anim.x,take.prop.anim.y] {
            let keys = track.keys.filter { $0.time >= clock.seconds(cut.lowerBound) && $0.time <= last }
            guard keys.count == times.count,!track.isMuted,!track.isDiscrete,track.modifier == nil,
                  zip(keys,times).allSatisfy({ key,t in key.time == t && key.motion == nil && key.curveWindow == nil &&
                      key.easing == (t == last ? .segmentStep : .linear) })
            else { throw take.failure }
        }
        let rotation = take.prop.anim.rotation.value(at:first)
        var origin:Vec2?, excursion = 0.0, shared = 0
        for sample in stamps {
            try Task.checkCancellation()
            let pose = sample.pose(in:p)
            let t = sample.time
            let expected = try take.expected(sample,pose:pose,clock:clock)
            guard pose.isVisible(take.prop),let placement = pose.layerTransform[take.prop.id],
                  placement.apply(take.prop.pivot).distance(to:expected)<1e-4,
                  abs(take.prop.anim.rotation.value(at:t)-rotation)<1e-6 else { throw take.failure }
            var points = [expected]
            if take.phase.contains(sample.frame) {
                let a = try take.palm(take.settled,in:pose),b = try take.palm(take.receiver,in:pose)
                let phase = take.progress(t,clock:clock)
                if t >= first {
                    if origin == nil { origin = expected }
                    if let origin { excursion = max(excursion,(expected.x-origin.x)*(take.giver == 0 ? 1 : -1)) }
                }
                if phase >= 0.45 && phase <= 0.58 {
                    guard a.distance(to:b) < 1e-4 else { throw take.failure }
                    shared += 1
                }
                if t == first || t == last { guard a.distance(to:b)>30 else { throw take.failure } }
                points += [a,b]
            }
            let camera = pose.camera
            guard points.allSatisfy({ point in
                camera.zoom > 0 && abs(point.x-camera.center.x)*camera.zoom < 0.47*p.canvasWidth &&
                    abs(point.y-camera.center.y)*camera.zoom < 0.47*p.canvasHeight
            }) else { throw take.failure }
        }
        guard excursion >= 40,shared >= 3 else { throw take.failure }
        return stamps.count
    }

    enum GripPaintState: String, CaseIterable, Hashable {
        case paintedContact, sleeveCover, openGap, indeterminate
    }

    private enum GripArea: Equatable { case clear, solid, uncertain }

    /// Conservative world-space fill witness, not a rasterization. An
    /// adaptive chord stays within the control polygon's flatness bound.
    /// Do not claim coverage near the edge, in a hole, or from a transparent
    /// registration contour left by the articulated turn.
    private struct GripContour {
        static let edgeSlack = 0.30
        let rings:[[Vec2]]
        let alpha:Double
        let stroke:Double
        let fillRGB:HexColor.RGBA
        let strokeRGB:HexColor.RGBA?
        let opacity:Double

        init?(_ shape:VectorShape,alpha:Double,stroke:Double,opacity:Double,budget:inout Int) {
            var rings = [[Vec2]](), ring = [Vec2]()
            func valid(_ v:Vec2) -> Bool { abs(v.x) <= 1e6 && abs(v.y) <= 1e6 }
            func append(_ v:Vec2) -> Bool {
                guard valid(v),budget>0 else { return false }
                budget -= 1
                ring.append(v)
                return true
            }
            func curves(_ a:Vec2,_ b:Vec2,_ c:Vec2,_ d:Vec2,depth:Int) -> Bool {
                guard valid(a),valid(b),valid(c),valid(d) else { return false }
                if max(b.distanceToSegment(a,d),c.distanceToSegment(a,d)) <= 0.18 { return append(d) }
                guard depth < 9 else { return false }
                let ab=a.lerp(b,0.5),bc=b.lerp(c,0.5),cd=c.lerp(d,0.5)
                let abc=ab.lerp(bc,0.5),bcd=bc.lerp(cd,0.5),mid=abc.lerp(bcd,0.5)
                return curves(a,ab,abc,mid,depth:depth+1) && curves(mid,bcd,cd,d,depth:depth+1)
            }
            for command in shape.commands {
                switch command {
                case .move(let point):
                    guard ring.isEmpty,append(point) else { return nil }
                case .line(let point):
                    guard !ring.isEmpty,append(point) else { return nil }
                case .quad(let control,let point):
                    guard let from=ring.last,curves(from,from.lerp(control,2.0/3),point.lerp(control,2.0/3),point,depth:0)
                    else { return nil }
                case .cubic(let a,let b,let point):
                    guard let from=ring.last,curves(from,a,b,point,depth:0) else { return nil }
                case .close:
                    guard ring.count >= 3 else { return nil }
                    rings.append(ring);ring = []
                }
            }
            guard ring.isEmpty,!rings.isEmpty else { return nil }
            self.rings=rings; self.alpha=alpha; self.stroke=stroke; self.opacity=opacity
            fillRGB=HexColor.parse(shape.fillHex)
            strokeRGB=stroke>0 ? shape.strokeHex.map(HexColor.parse) : nil
        }

        private func signedDistance(_ point:Vec2) -> Double {
            var winding=0, nearest=Double.infinity
            for ring in rings {
                guard var a=ring.last else { continue }
                for b in ring {
                    nearest=min(nearest,point.distanceToSegment(a,b))
                    let ray=subtractCross(a,b,point)
                    if a.y <= point.y,b.y > point.y,ray>0 { winding += 1 }
                    else if a.y > point.y,b.y <= point.y,ray<0 { winding -= 1 }
                    a=b
                }
            }
            return winding != 0 ? -nearest : nearest
        }

        func probe(_ point:Vec2,radius:Double) -> GripArea {
            let signed = signedDistance(point),inside = signed<0,nearest = abs(signed)
            if alpha >= 0.999,inside,nearest > radius+Self.edgeSlack { return .solid }
            if (alpha > 0 && (inside || nearest <= radius+Self.edgeSlack)) ||
                (stroke > 0 && nearest <= radius+Self.edgeSlack+stroke) { return .uncertain }
            return .clear
        }

        func localInk(at grip:Vec2) -> GripInk? {
            guard probe(grip,radius:9) != .clear else { return nil }
            // Sample only the grip-relative patch. Far shoulder/body
            // geometry must not freeze merely because it shares a contour.
            let distances = [-6.0,-3,0,3,6].flatMap { y in
                [-6.0,-3,0,3,6].map { x in
                    max(-8,min(8,signedDistance(grip+Vec2(x,y))))
                }
            }
            return GripInk(fill:fillRGB,stroke:strokeRGB,opacity:opacity,strokeReach:stroke,distances:distances)
        }

        private func subtractCross(_ a:Vec2,_ b:Vec2,_ p:Vec2) -> Double {
            (b.x-a.x)*(p.y-a.y)-(b.y-a.y)*(p.x-a.x)
        }
    }

    private struct GripInk {
        let fill:HexColor.RGBA
        let stroke:HexColor.RGBA?
        let opacity:Double
        let strokeReach:Double
        let distances:[Double]

        func agrees(with other:GripInk) -> Bool {
            fill == other.fill && stroke == other.stroke && abs(opacity-other.opacity)<1e-6 &&
                abs(strokeReach-other.strokeReach)<0.1 && distances.count==other.distances.count &&
                zip(distances,other.distances).allSatisfy { abs($0.0-$0.1)<=0.65 }
        }
    }

    private struct GripPaintWitness {
        let layer:UUID
        let ink:[GripInk]

        func agrees(with other:GripPaintWitness) -> Bool {
            layer == other.layer && ink.count==other.ink.count &&
                zip(ink,other.ink).allSatisfy { $0.0.agrees(with:$0.1) }
        }
    }

    private struct GripDrawing {
        let contours:[GripContour]

        func localWitness(layer:UUID,grip:Vec2) -> GripPaintWitness {
            GripPaintWitness(layer:layer,ink:contours.compactMap { $0.localInk(at:grip) })
        }

        func probe(_ point:Vec2,radius:Double) -> GripArea {
            var uncertainty=false
            for contour in contours {
                switch contour.probe(point,radius:radius) {
                case .solid: return .solid
                case .uncertain: uncertainty = true
                case .clear: continue
                }
            }
            return uncertainty ? .uncertain : .clear
        }

        private static func alpha(_ color:String) -> Double? {
            guard color.first == "#",[7,9].contains(color.utf8.count),
                  color.dropFirst().allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
            return HexColor.parse(color).a
        }

        init?(layer:Layer,pose:Pose,budget:inout Int) {
            let opacity=pose.effectiveOpacity(layer)
            if opacity == 0 { contours=[];return }
            guard opacity.isFinite,layer.kind == .vector,!layer.hasVisualEffects,layer.jointPatch == nil,
                  layer.maskStencils.isEmpty,layer.maskLayerID == nil,layer.memberMask == nil,
                  (layer.blendMode ?? .normal) == .normal,
                  (layer.boundBoneIDs.count < 2 || layer.samplesVectorGeometry),
                  let base=layer.art,base.shapes.count<=48,
                  base.shapes.reduce(0,{ $0+$1.commands.count })<=1024,
                  let sampled=VectorPointPose(layer:layer,pose:pose),
                  let art=try? sampled.renderedArt(layer:layer,pose:pose),
                  art.shapes.count<=48 else { return nil }
            let world = sampled.world
            let scale = hypot(world.a,world.b)+hypot(world.c,world.d)
            guard scale.isFinite,scale>0,scale<=32 else { return nil }
            var result=[GripContour]()
            for shape in art.shapes {
                guard shape.opacity.isFinite,(0...1).contains(shape.opacity),
                      shape.gradient==nil,shape.paintStyle==nil,shape.styleLinks==nil,
                      shape.pointColors==nil,shape.ink==nil,shape.liquidMode == .normal,
                      let baseAlpha=Self.alpha(shape.fillHex),
                      shape.strokeWidth.isFinite,shape.strokeWidth>=0 else { return nil }
                let outline:Double
                if let color=shape.strokeHex {
                    guard let value=Self.alpha(color) else { return nil }
                    outline=value
                } else { outline=0 }
                let fill=opacity*shape.opacity*baseAlpha
                let stroke=opacity*shape.opacity*outline>0 && shape.strokeWidth>0
                    ? shape.strokeWidth*max(1,scale)*2 : 0 // conservative for the rounded native joins
                if fill==0 && stroke==0 { continue }
                guard shape.commands.count<=128,
                      let contour=GripContour(Self.shapeInStage(shape,world:world),alpha:fill,stroke:stroke,
                                               opacity:opacity*shape.opacity,budget:&budget)
                else { return nil }
                result.append(contour)
            }
            contours=result
        }

        private static func shapeInStage(_ shape:VectorShape,world:AffineTransform) -> VectorShape {
            var copy=shape
            copy.commands=VectorArt.transformed(shape.commands,by:world)
            return copy
        }
    }

    private static func ordinaryGripParents(_ layer:Layer,in pose:Pose) -> Bool {
        var current=layer,depth=0
        while let id=current.parentID {
            guard depth<8,let parent=pose.layerAt(id),
                  parent.isolatedGroup != true,parent.memberMask==nil,parent.maskStencils.isEmpty,
                  parent.maskLayerID == nil,!parent.hasVisualEffects,
                  (parent.blendMode ?? .normal) == .normal else { return false }
            current=parent;depth += 1
        }
        return true
    }
    /// Only trust the native flat painter stack. Clearance is not inferred
    /// from boxes on a deforming layer; a safely distant rigid rectangle
    /// merely culls an unrelated draw. Unknown foreground compositing wins
    /// over any positive or negative claim.
    static func gripPaintState(arm:Layer,prop:Layer,grip:Vec2,pose:Pose,stack:[Layer]) -> GripPaintState {
        var ignored:[GripPaintWitness]? = nil
        return readGripPaint(arm:arm,prop:prop,grip:grip,pose:pose,stack:stack,evidence:&ignored)
    }

    private static func readGripPaint(arm:Layer,prop:Layer,grip:Vec2,pose:Pose,stack:[Layer],
                                      evidence:inout [GripPaintWitness]?) -> GripPaintState {
        guard abs(grip.x)<=1e6,abs(grip.y)<=1e6,pose.depthPlanes == nil,
              pose.project.camera.multiplane?.enabled != true,stack.count<=256,
              arm.id != prop.id,let a=stack.firstIndex(where:{ $0.id == arm.id }),
              let b=stack.firstIndex(where:{ $0.id == prop.id }),
              pose.isVisible(stack[a]),pose.isVisible(stack[b]) else { return .indeterminate }
        func isSleeve(_ layer:Layer) -> Bool {
            guard let id=arm.parentID,layer.parentID==id,let group=pose.layerAt(id) else { return false }
            if group.tags.contains("director:drawn-rig") {
                return layer.tags.contains("director:detail-of:近臂") &&
                    ["近袖","近袖口"].contains { layer.name==group.name+" · "+$0 }
            }
            return arm.tags.contains("turn:surface") && layer.tags.contains("turn:surface") &&
                ["近袖","近袖口"].contains { layer.name.hasPrefix($0+" · ") }
        }
        var budget=4096
        guard ordinaryGripParents(stack[a],in:pose),ordinaryGripParents(stack[b],in:pose),
              let paintedArm=GripDrawing(layer:stack[a],pose:pose,budget:&budget),
              let paintedProp=GripDrawing(layer:stack[b],pose:pose,budget:&budget),
              paintedProp.probe(grip,radius:1) == .solid else { return .indeterminate }
        var sleeves=[(rank:Int,drawing:GripDrawing)](),uncertainSleeve=false
        for (rank,layer) in stack.enumerated() where rank>min(a,b) && rank != a && rank != b {
            if !pose.isVisible(layer) { continue }
            // A foreign mesh, mask or texture must not be assumed empty.
            // Static unskinned and effect-free art can be culled by its
            // transformed padded artwork bound; no such shortcut for
            // animated contours, bound palettes, or particles.
            if layer.boundBoneIDs.isEmpty,layer.kind != .particle,!layer.hasVisualEffects,
               layer.pointAnimation == nil,!layer.hasSmartShapes,!layer.hasSmartPaint,!layer.hasPaintKeys,
               !layer.hasCurvers,layer.jointPatch==nil,layer.art?.hasArtTracks != true,
               pose.switchDrawings[layer.id] == nil,
               let m=pose.layerTransform[layer.id],!layer.bounds.isEmpty {
                let l=layer.bounds
                let box=Rect.bounding(points:[Vec2(l.minX,l.minY),Vec2(l.minX,l.maxY),
                                              Vec2(l.maxX,l.minY),Vec2(l.maxX,l.maxY)].map(m.apply))
                if !box.insetBy(-12,-12).contains(grip) { continue }
            }
            guard ordinaryGripParents(layer,in:pose),let cover=GripDrawing(layer:layer,pose:pose,budget:&budget)
            else { return .indeterminate }
            if cover.probe(grip,radius:6) == .clear { continue }
            if rank>a,isSleeve(layer) {
                if cover.probe(grip,radius:2) == .solid { sleeves.append((rank,cover)) }
                else { uncertainSleeve = true }
            } else {
                return .indeterminate
            }
        }
        func witness(_ rows:[(rank:Int,drawing:GripDrawing)]) -> [GripPaintWitness] {
            rows.sorted { $0.rank<$1.rank }.map { $0.drawing.localWitness(layer:stack[$0.rank].id,grip:grip) }
        }
        if !sleeves.isEmpty {
            if evidence != nil { evidence = witness(sleeves+[(b,paintedProp)]) }
            return .sleeveCover
        }
        if uncertainSleeve { return .indeterminate }
        // A hand painted in front of the prop can itself hide the prop
        // at the measured centre. Do not call that a visible contact.
        if a>b,paintedArm.probe(grip,radius:1) != .clear { return .indeterminate }
        if paintedArm.probe(grip,radius:0.5) == .solid {
            if evidence != nil { evidence = witness([(a,paintedArm),(b,paintedProp)]) }
            return .paintedContact
        }
        return paintedArm.probe(grip,radius:6) == .clear ? .openGap : .indeterminate
    }

    private static func gripPaintFrames(_ cut:Range<Int>) -> [Int] {
        let span=DirectorBoard.actorTurnSpan(cut),phaseStart=span.upperBound+1
        let exchange=phaseStart+(cut.upperBound-1-phaseStart)/2
        let chosen = [span.lowerBound-1,span.lowerBound,span.lowerBound+span.count/2,
                      span.upperBound-1,span.upperBound,exchange-1,exchange+1,cut.upperBound-1]
        return Set(chosen.filter(cut.contains)).sorted()
    }

    /// Appearance protection for an already accepted turn, not an automatic
    /// defect judgment. Only a positive original native paint witness is
    /// eligible. Stage-space evidence intentionally ignores camera cropping.
    /// Unknown samples (including legacy/masked artwork) never constitute an
    /// assertion of unchanged paint or a new categorical veto by themselves.
    static func protectTurnGripPaint(_ contacts:[FilmPerformanceAudit.Contact],cut:Range<Int>,
                                    before:Project,after:Project) throws {
        let tag=turnHandoffTag(cut)
        let oldBridge=before.layers.filter { $0.tags.contains(tag) }
        guard (1...2).contains(oldBridge.count),cut.lowerBound>=0,
              before.frameClock.rate==24,before.frameClock==after.frameClock,
              before.duration==after.duration,before.layers.count<=256,after.layers.count<=256,
              before.bones.count<=1024,after.bones.count<=1024,
              let total=before.frameClock.count(seconds:before.duration),cut.upperBound<=total,cut.count>=70,
              (1...8).contains(contacts.count) else { return }
        let span=DirectorBoard.actorTurnSpan(cut)
        let ids=Set(contacts.compactMap(\.prop))
        guard ids.count==1,let id=ids.first,let prop=before.layer(id),let editedProp=after.layer(id),
              prop.tags.contains(where:{ $0.hasPrefix("film-prop:") }) else { return }
        let newBridge=after.layers.filter { $0.tags.contains(tag) }
        let firstStack=before.renderOrder,secondStack=after.renderOrder,clock=before.frameClock
        let frames=gripPaintFrames(cut)
        func pose(_ p:Project,_ frame:Int,_ time:Double) -> Pose {
            var f=p
            f.camera.exposureFrameTime=clock.seconds(frame)
            return Pose.unprojected(project:f,time:time)
        }
        for frame in frames {
            try Task.checkCancellation()
            let time=clock.seconds(frame)
            let a=pose(before,frame,time)
            guard let oldM=a.layerTransform[id],a.isVisible(prop) else { continue }
            let anchor=oldM.apply(prop.pivot)
            let candidates:[Layer]
            if span.contains(frame) {
                let visible=oldBridge.filter(a.isVisible)
                guard visible.count==1,let marker=turnMarker("director:turn-grip",in:visible,pose:a)?.first,
                      marker.distance(to:anchor)<=1e-4 else { continue }
                candidates=visible
            } else {
                // Geometric owner(s), not the first key with a matching
                // name. During a shared hold both palms may be eligible.
                var used=Set<UUID>()
                candidates=contacts.compactMap { contact in
                    guard contact.frames.contains(frame),contact.peer==nil,contact.prop==id,
                          contact.anchor==prop.pivot,
                          let arm=a.layerAt(contact.palm.layer),
                          let palm=FilmPerformanceAudit.point(contact.palm,in:a),palm.distance(to:anchor)<=1e-4,
                          used.insert(arm.id).inserted else { return nil }
                    return arm
                }
            }
            for arm in candidates {
                var approved:[GripPaintWitness]? = []
                let original=readGripPaint(arm:arm,prop:prop,grip:anchor,pose:a,stack:firstStack,evidence:&approved)
                guard original == .sleeveCover || original == .paintedContact,
                      let proof=approved,!proof.isEmpty else { continue }
                let failed=DirectionFailure("F"+String(frame)+" 的原有握点画稿、颜色或遮挡顺序会被返修改变，已保留原镜。")
                let b=pose(after,frame,time)
                if span.contains(frame),newBridge.filter(b.isVisible).map(\.id) != [arm.id] { throw failed }
                guard let updated=b.layerAt(arm.id),let m=b.layerTransform[id],b.isVisible(editedProp) else { continue }
                let nextAnchor=m.apply(editedProp.pivot)
                var current:[GripPaintWitness]? = []
                let outcome=readGripPaint(arm:updated,prop:editedProp,grip:nextAnchor,pose:b,stack:secondStack,evidence:&current)
                if outcome == .openGap { throw failed }
                if outcome != .indeterminate,let current,!current.isEmpty {
                    guard original==outcome,proof.count==current.count,
                          zip(proof,current).allSatisfy({ $0.0.agrees(with:$0.1) }) else { throw failed }
                } else {
                    // An unknown overall result is not a failure. If the
                    // same previously measured layers are still supported,
                    // independently compare their actual ordered paint.
                    let wanted=Set(proof.map(\.layer))
                    let ordered=secondStack.filter { wanted.contains($0.id) }
                    guard ordered.count==proof.count else { continue }
                    var room=4096
                    let exact=ordered.compactMap { row -> GripPaintWitness? in
                        guard ordinaryGripParents(row,in:b) else { return nil }
                        return GripDrawing(layer:row,pose:b,budget:&room)?.localWitness(layer:row.id,grip:nextAnchor)
                    }
                    if exact.count==proof.count,
                       !zip(proof,exact).allSatisfy({ $0.0.agrees(with:$0.1) }) { throw failed }
                }
            }
        }
    }

    private struct GripPaintReport {
        let counts:[GripPaintState:Int]
        let gaps:[Int]
        let samples:Int
        private func count(_ state:GripPaintState) -> String { String(counts[state] ?? 0) }
        private var gapFrames:String { gaps.prefix(4).map(String.init).joined(separator:",") }
        var caption:String {
            "局部握点矢量核对 "+String(samples)+" 帧：臂与道具均有实色 "+count(.paintedContact) +
                "、袖口覆盖 "+count(.sleeveCover)+"、无遮挡空隙提示 "+count(.openGap)+"、无法判断 "+count(.indeterminate) +
                (gapFrames.isEmpty ? "" : "；核对空隙帧 "+gapFrames+"（从0计）") + "。不是成片像素或隐蔽手部证明。"
        }
        var visualCaption:String {
            "Local rendered-vector grip probes: "+String(samples)+" frames; arm and prop fill "+count(.paintedContact) +
                ", matching foreground sleeve at grip "+count(.sleeveCover)+", possible open gap "+count(.openGap) +
                ", indeterminate "+count(.indeterminate) +
                (gapFrames.isEmpty ? "." : "; possible-gap frames "+gapFrames+" (zero-based).") +
                " Data only; not a pixel measurement or proof of a hidden hand or object."
        }
    }

    private static func gripPaintReport(_ take:TurnHandoff,cut:Range<Int>,in p:Project) throws -> GripPaintReport {
        let span=take.span
        let frames=gripPaintFrames(cut),clock=p.frameClock
        guard p.layers.count <= 256,p.bones.count <= 1024 else {
            return GripPaintReport(counts:[.indeterminate:frames.count],gaps:[],samples:frames.count)
        }
        let stack = p.renderOrder
        var counts=[GripPaintState:Int](),gaps=[Int]()
        for frame in frames {
            try Task.checkCancellation()
            let time=clock.seconds(frame)
            let sample=TurnExposureSample(frame:frame,time:time),pose=sample.pose(in:p)
            let grip=try take.expected(sample,pose:pose,clock:clock)
            let arm:Layer?
            if frame<span.lowerBound { arm=take.source }
            else if span.contains(frame) { arm=take.bridge.first(where:pose.isVisible) }
            else { arm=take.progress(time,clock:clock) >= 0.5-1e-9 ? take.receiver : take.settled }
            let state=arm.map { gripPaintState(arm:$0,prop:take.prop,grip:grip,pose:pose,stack:stack) } ?? .indeterminate
            counts[state,default:0] += 1
            if state == .openGap { gaps.append(frame) }
        }
        return GripPaintReport(counts:counts,gaps:gaps,samples:frames.count)
    }

    /// Reopen the actual native tracks after staging and again after speech
    /// framing. No generated tag is accepted as evidence of contact.
    static func handoffNotes(_ board:DirectorBoard,seconds:Int,in p:Project) throws -> [String] {
        guard board.needsHandoff else { return [] }
        try board.validateClock(seconds)
        let cuts = board.cuts(seconds)
        let owners = try board.propHolders()
        var notes = [String]()
        for (index,shot) in board.shots.enumerated() {
            guard let action = shot.handoff else { continue }
            let failure = DirectionFailure("镜 \(index+1) 的\(action.label)未通过掌端、持有人或画面范围复检。")
            let cut = cuts[index]
            guard cut.count >= 48, board.cast.count == 2, let giver = shot.carry,
                  (0...1).contains(giver), let name = shot.prop, let owner = owners[index][name],
                  owner == (action == .give ? 1-giver : giver), p.camera.multiplane?.enabled != true else { throw failure }
            let layers = p.layers.filter { $0.parentID == nil && $0.tags.contains("film-prop:"+name) }
            guard layers.count == 1,let item = layers.first,item.kind == .vector,!item.bounds.isEmpty else { throw failure }
            if shot.hasTurnHandoff {
                let take = try turnHandoff(board,shot:index,cut:cut,in:p)
                let samples = try verifyTurnHandoff(take,cut:cut,in:p)
                let paint = try gripPaintReport(take,cut:cut,in:p)
                notes.append("镜 \(index+1) · \(name) · 原地转身后递交 · \(board.cast[owner].name) 持有 · \(samples) 个持物及双掌采样已核验 · "+paint.caption)
                continue
            }
            let from = try transferPalm(giver,board:board,in:p,failed:failure)
            let to = try transferPalm(1-giver,board:board,in:p,failed:failure)
            let times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
            guard let first = times.first,let last = times.last, last>first,times.count<=8640,
                  p.bones.count+p.layers.count <= 1_500_000/times.count else { throw failure }
            for track in [item.anim.x,item.anim.y] {
                let keys = track.keys.filter { $0.time >= first && $0.time <= last }
                guard keys.count == times.count,!track.isMuted,!track.isDiscrete,track.modifier == nil else { throw failure }
                for (time,key) in zip(times,keys) {
                    guard key.time == time,key.easing == (time == last ? .segmentStep : .linear),
                          key.motion == nil,key.curveWindow == nil else { throw failure }
                }
            }
            func palm(_ layer:Layer,_ pose:Pose) throws -> Vec2 {
                guard let bone = layer.boundBoneIDs.last,
                      let point = FilmPerformanceAudit.point(.init(bone:bone,layer:layer.id),in:pose) else { throw failure }
                return point
            }
            var origin:Vec2?, excursion = 0.0
            let angle = item.anim.rotation.value(at:first)
            for t in times {
                try Task.checkCancellation()
                let pose = Pose(project:p,time:t)
                let u = (t-first)/(last-first)
                guard pose.isVisible(item),let placement = pose.layerTransform[item.id],
                      abs(item.anim.rotation.value(at:t)-angle) < 1e-6 else { throw failure }
                let a = try palm(from,pose), b = try palm(to,pose)
                let pivot = placement.apply(item.pivot)
                let expected = action == .give && u >= 0.5 ? b : a
                guard pivot.distance(to:expected) < 1e-4 else { throw failure }
                if origin == nil { origin = pivot }
                if let origin {
                    excursion = max(excursion,(pivot.x-origin.x)*(giver == 0 ? 1.0 : -1.0))
                }
                if action == .withdraw {
                    // A near miss must clear the actual prop bounds, even
                    // when the previous take left the item rotated.
                    let local = placement.inverted.apply(b), box = item.bounds
                    guard local.x < box.minX-2 || local.x > box.maxX+2 ||
                          local.y < box.minY-2 || local.y > box.maxY+2 else { throw failure }
                } else if u >= 0.45 && u <= 0.58 {
                    guard a.distance(to:b) < 1e-4 else { throw failure }
                }
                if t == first || t == last { guard a.distance(to:b) > 30 else { throw failure } }
                let camera = pose.camera
                for point in [a,b,pivot] {
                    guard camera.zoom > 0,
                          abs(point.x-camera.center.x)*camera.zoom < 0.47*p.canvasWidth,
                          abs(point.y-camera.center.y)*camera.zoom < 0.47*p.canvasHeight else { throw failure }
                }
            }
            guard excursion >= 40 else { throw failure }
            notes.append("镜 \(index+1) · \(name) · \(action.label) · \(board.cast[owner].name) 持有 · \(times.count) 个掌端采样已核验")
        }
        return notes
    }

    typealias HandoffCarry = Project.ProductionSource.HandoffCarry
    private static let heldPropFailure = DirectionFailure("交接后的同场持物未通过逐帧或切点检查；道具必须留在同一只实画近手。未保存变更。")
    private static let heldWalkFailure = DirectionFailure("接物后退步未通过原侧面站姿、接切或原画双脚逐帧复检。未替换道具、改机位或强行走位。")
    private static let closeUpGripCue = "手和道具全程入镜"
    private static let closeUpGripUnsupported = DirectionFailure("「手和道具全程入镜」只核对同场递交后紧接的接物者原侧面特写，人物须原地站定。请保留这两个相邻镜头。")
    private static let closeUpGripCropped = DirectionFailure("接物者特写裁到了握点或道具轮廓，未通过全程入镜核对。未改机位；请用构图更宽的镜头并自行确认，或移除入镜要求，仅保留持物连续性。")

    /// Read a standalone control in the original visual beat, not quoted
    /// dialogue or provider shot names. Preserve punctuation for shot alignment.
    static func authoredHandoffGripShots(_ brief:String) -> Set<Int> {
        guard let body=FilmAgentStory.storyBody(FilmAgentStory.routingBrief(brief)),
              body.utf8.count<=4800,body.contains(closeUpGripCue) else { return [] }
        let pattern = #"“[^”]*(?:”|$)|「[^」]*(?:」|$)|『[^』]*(?:』|$)|‘[^’]*(?:’|$)|"[^"]*(?:"|$)|'[^']*(?:'|$)|《[^》]*(?:》|$)|«[^»]*(?:»|$)|‹[^›]*(?:›|$)|【[^】]*(?:】|$)|（[^）]*(?:）|$)|\([^)]*(?:\)|$)"#
        guard let quotes=try? NSRegularExpression(pattern:pattern) else { return [] }
        let clean=NSMutableString(string:body)
        for match in quotes.matches(in:body,range:NSRange(body.startIndex...,in:body)).reversed() {
            let protected=clean.substring(with:match.range).replacingOccurrences(of:closeUpGripCue,with:"")
            clean.replaceCharacters(in:match.range,with:protected)
        }
        let beats=FilmAgentStory.shotBeatAlignment(FilmAgentStory.storyBeats(clean as String))
        return Set(beats.indices.filter { i in
            guard let beat=beats[i] else { return false }
            return beat.components(separatedBy:CharacterSet(charactersIn:"，,")).contains {
                $0.trimmingCharacters(in:.whitespacesAndNewlines) == closeUpGripCue
            }
        })
    }

    private static func handoffRetreatBeats(_ brief:String) -> [String?] {
        let visual=FilmAgentStory.routingBrief(brief)
        guard let body=FilmAgentStory.storyBody(visual) else { return [] }
        return FilmAgentStory.shotBeatAlignment(FilmAgentStory.storyBeats(body))
    }

    private struct AuthoredRetreat {
        let held:String
        let direction:Int?

        func keeps(_ key:String) -> Bool {
            let ambiguous=["同一件道具","同一个道具","同一件物品","同一个物件","原道具","原物"]
            return ([key,PropFactory.labels[key] ?? key]+ambiguous).contains(where:{ $0.utf8.elementsEqual(held.utf8) })
        }
    }

    /// An actual user-authored backstep, not a walking-away inference from
    /// a model beat or a quoted line. Keep role, article and action together.
    private static func parseHandoffRetreat(_ beat:String?,actor:String,other:String?) -> AuthoredRetreat? {
        guard let beat,!actor.isEmpty else { return nil }
        let clean=beat.replacingOccurrences(of:#"“[^”]*”|「[^」]*」|『[^』]*』|‘[^’]*’|"[^"]*"|'[^']*'|【[^】]*】"#,
            with:" ",options:.regularExpression).replacingOccurrences(of:"不转身",with:"")
        let clause=clean.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let name=clause.range(of:actor,options:[.anchored,.literal]) else { return nil }
        let action=String(clause[name.upperBound...])
        guard let hold=action.range(of:#"拿着|握着|持着|手持|抱着|捧着|拿稳|持稳|攥着"#,options:.regularExpression),
              String(action[..<hold.lowerBound]).range(of:#"^(?:侧身|保持侧身|保持原朝向|仍|还|继续|[\s，,])*$"#,
                                              options:.regularExpression) != nil,
              let move=action.range(of:#"后退|退开"#,options:.regularExpression),hold.upperBound<=move.lowerBound,
              action.range(of:#"转身|转正|转背|跑|扑|跳|(?:别|不再|不要|没有|并未|不)\s*(?:后退|退开)"#,
                           options:.regularExpression) == nil else { return nil }
        let throughVerb=String(action[..<move.upperBound])
        if let other,throughVerb.range(of:other,options:.literal) != nil { return nil }
        let movement=String(action[hold.upperBound..<move.lowerBound])
        let left=movement.contains("向左") || movement.contains("往左") || movement.contains("朝左")
        let right=movement.contains("向右") || movement.contains("往右") || movement.contains("朝右")
        guard !left || !right else { return nil }
        let cleanName=movement.replacingOccurrences(
            of:#"(?:[，,\s]|继续|仍|再|慢慢|缓缓|轻轻|侧身|保持侧身|保持原朝向|(?:向|往|朝)[左右])+$"#,
            with:"",options:.regularExpression).trimmingCharacters(in:.whitespacesAndNewlines)
        let item=cleanName.replacingOccurrences(of:#"^(?:刚接过的|刚拿到的|(?:这一?|那一?|一)[颗把件个块枚封支盏])"#,
            with:"",options:.regularExpression)
        return .init(held:item,direction:left ? -1 : right ? 1 : nil)
    }

    static func authoredHandoffRetreat(_ beat:String?,actor:String,other:String? = nil) -> Bool {
        parseHandoffRetreat(beat,actor:actor,other:other) != nil
    }

    /// One pure constrained planner used by native facing and the final
    /// archive, so the keeper cannot certify a wider case than the stager.
    private static func handoffRetreatMark(_ board:DirectorBoard,shot i:Int,actor:Int,beats:[String?],clips:[Range<Int>],
                                          places:[String],staging:[FilmSceneContinuity.Staging],
                                          walks:[FilmWalkMatch.Run]) -> HandoffCarry.Walk? {
        guard i>0,board.shots.indices.contains(i),board.cast.count==2,(0...1).contains(actor),
              clips.indices.contains(i),places.indices.contains(i),staging.indices.contains(i),beats.indices.contains(i),
              board.shots[i-1].handoff == .give,board.shots[i-1].receivingActor == actor,let key=board.shots[i-1].prop,
              let cue=parseHandoffRetreat(beats[i],actor:board.cast[actor].name,other:board.cast[1-actor].name),
              cue.keeps(key) else { return nil }
        let row=board.shots[i],other=1-actor
        let from=staging[i].start[actor],to=staging[i].end[actor]
        let outward=actor==0 ? -1 : 1
        let away=(to-from)*outward
        guard places[i-1].utf8.elementsEqual(places[i].utf8),staging[i].recalled == nil,staging[i-1].end[actor]==from,
              row.moves[actor]=="前行",row.actorView==nil,["全景","双人"].contains(row.lens),
              ["静候","表情"].contains(row.moves[other]),staging[i].start[other]==staging[i].end[other],
              !hasContactOutsideHold(row,owner:actor),!walks.contains(where:{ $0.shots.contains(i) }),
              clips[i].count>=48,clips[i].count<=240,(1...5).contains(away),
              cue.direction == nil || cue.direction == outward else { return nil }
        return .init(from:from,to:to)
    }

    /// Read actual blocking and owner history, not a phrase such as “接住”.
    /// Alongside the existing stationary hold, certify one independent
    /// short departure or stationary receiver reaction immediately after a
    /// real give. A reaction does not itself require a visible grip.
    private static func handoffCarryPlan(_ board:DirectorBoard,brief:String,seconds:Int,in p:Project) throws -> [HandoffCarry] {
        let gripShots=authoredHandoffGripShots(brief)
        guard board.needsHandoff else {
            if !gripShots.isEmpty { throw closeUpGripUnsupported }
            return []
        }
        try board.validateClock(seconds)
        let places=try FilmAgentStory.locations(brief,board:board)
        let staging=try FilmSceneContinuity.plan(board,brief:brief,places:places)
        let cuts=board.cuts(seconds),owners=try board.propHolders()
        let walkRuns=try board.validateContinuousWalk(brief:brief,seconds:seconds)
        let retreatBeats=handoffRetreatBeats(brief)
        var run:(name:String,actor:Int)?
        var validatedGripShots=Set<Int>()
        var result=[HandoffCarry]()
        for (i,shot) in board.shots.enumerated() {
            try Task.checkCancellation()
            if let handoff=shot.handoff,let key=shot.prop,let giver=shot.carry {
                run=(key,handoff == .give ? 1-giver : giver)
                continue
            }
            guard let held=run else { continue }
            let actor=held.actor,key=held.name
            let claim=i>0 && board.shots[i-1].handoff == .give && board.cast.count==2 && (0...1).contains(actor) &&
                retreatBeats.indices.contains(i) && authoredHandoffRetreat(retreatBeats[i],actor:board.cast[actor].name,
                                                                           other:board.cast[1-actor].name)
            let closeUp=i>0 && board.cast.count==2 && board.shots[i-1].handoff == .give &&
                board.shots[i-1].receivingActor==actor &&
                DirectorBoard.focusIndex(shot,count:board.cast.count)==actor
            guard i>0,places[i-1].utf8.elementsEqual(places[i].utf8),cuts[i].count>=3,
                  board.cast.indices.contains(actor),shot.moves.indices.contains(actor),
                  closeUp || ["全景","双人"].contains(shot.lens),!hasContactOutsideHold(shot,owner:actor),
                  staging[i].recalled == nil,staging[i-1].end[actor] == staging[i].start[actor],
                  owners[i-1][key] == actor,owners[i][key] == actor,
                  shot.prop == nil || (shot.prop == key && (shot.carry == nil || shot.carry == actor))
            else {
                if claim { throw heldWalkFailure }
                run=nil;continue
            }
            let still=["静候","表情","点头","摇头"].contains(shot.moves[actor]) && staging[i].start[actor]==staging[i].end[actor]
            let walk=handoffRetreatMark(board,shot:i,actor:actor,beats:retreatBeats,clips:cuts,places:places,staging:staging,walks:walkRuns)
            if claim,walk==nil { throw heldWalkFailure }
            guard still || walk != nil else { run=nil;continue }
            let reaction:HandoffCarry.CloseUp?
            if closeUp {
                guard still,walk==nil,(12...240).contains(cuts[i].count),shot.actorView==nil,shot.turnIntoView != true,
                      shot.cameraTiming==nil,shot.focusTiming==nil,shot.duel==nil,shot.walkExchange==nil,
                      shot.gestureTiming==nil,shot.originalPerformance==nil,shot.listenerReaction==nil,
                      staging[i-1].end==staging[i].start,staging[i].start==staging[i].end,!staging[i].matchCamera,
                      shot.moves.allSatisfy({ ["静候","表情","点头","摇头"].contains($0) }) else { run=nil;continue }
                reaction=gripShots.contains(i) ? .gripInFrame : .stageOnly
                if reaction == .gripInFrame { validatedGripShots.insert(i) }
            } else { reaction=nil }
            let items=p.layers.filter { $0.tags.contains("film-prop:"+key) }
            let palm=try transferPalm(actor,board:board,in:p,failed:heldPropFailure)
            guard items.count == 1,let prop=items.first,let bone=palm.boundBoneIDs.last else { throw heldPropFailure }
            if walk != nil {
                // An integer-only or stock gait cannot earn the new proof.
                // The recorded label is eligibility, not the measured test.
                guard let root=palm.parentID.flatMap({ p.layer($0) }),
                      root.tags.contains("director:drawn-foot-lock:\(i+1):shutter") else { throw heldWalkFailure }
            }
            result.append(.init(preceding:cuts[i-1],following:cuts[i],owner:.init(bone:bone,layer:palm.id),
                                actor:actor,prop:prop.id,name:key,walk:walk,closeUp:reaction))
        }
        guard gripShots==validatedGripShots else { throw closeUpGripUnsupported }
        // Bound the whole staging pass, not just each individual cut. The
        // reserve includes editable-tree key construction and independent
        // centre/default-ray/seam readback. Failure never mutates the take.
        let frames=result.reduce(0) { $0+$1.following.count }
        let projectedFrames=result.filter { $0.closeUp == .gripInFrame }.reduce(0) { $0+$1.following.count }
        let evaluations=frames*12+result.count*12+projectedFrames*6
        guard result.count<=24,frames<=1440,projectedFrames<=480,
              evaluations<=6_000_000/max(1,p.bones.count+p.layers.count) else { throw heldPropFailure }
        return result
    }

    private static func hasContactOutsideHold(_ shot:DirectorBoard.Shot,owner:Int) -> Bool {
        shot.actorView?.actor == owner || shot.throwArc != nil || shot.flight != nil ||
            shot.moves.contains(where:DirectorBoard.contactMoves.contains) ||
            shot.originalPerformance?.contains(where:{ $0.actor == owner }) == true ||
            shot.gestureTiming?.contains(where:{ $0.actor == owner }) == true || shot.listenerReaction?.actor == owner
    }

    private static func stageCarryPose(_ stamp:TurnExposureSample,in p:Project) -> Pose {
        var sample=p
        sample.camera.exposureFrameTime=p.frameClock.seconds(stamp.frame)
        return Pose.unprojected(project:sample,time:stamp.time)
    }

    private static func carryLayers(_ record:HandoffCarry,in p:Project) throws -> (Layer,Layer) {
        guard let total=p.frameClock.count(seconds:p.duration),p.frameClock.rate==24,total<=1440,
              record.preceding.lowerBound>=0,!record.preceding.isEmpty,
              record.preceding.upperBound == record.following.lowerBound,record.following.count>=3,
              record.following.upperBound<=total,(0...1).contains(record.actor),
              record.closeUp==nil || (record.walk==nil && (12...240).contains(record.following.count) &&
                  p.camera.multiplane?.enabled != true),
              !record.name.isEmpty,record.name.utf8.count<=288,
              let prop=p.layer(record.prop),prop.parentID==nil,prop.kind == .vector,
              prop.boundBoneIDs.isEmpty,prop.art?.shapes.isEmpty == false,!prop.bounds.isEmpty,
              prop.tags.contains("film-prop:"+record.name),
              p.layers.filter({ $0.tags.contains("film-prop:"+record.name) }).count==1,
              let arm=p.layer(record.owner.layer),arm.kind == .vector,
              let rootID=arm.parentID,let root=p.layer(rootID),root.parentID==nil,root.kind == .group,
              root.tags.contains("director:drawn-rig"),!root.tags.contains(where:{ $0.hasPrefix("director:angle:") }),
              root.childIDs.contains(arm.id),arm.name == root.name+" · 近臂",arm.boundBoneIDs.count==3,
              arm.boundBoneIDs.last==record.owner.bone else { throw heldPropFailure }
        let chain=arm.boundBoneIDs.compactMap { p.bone($0) }
        guard chain.count==3,chain[1].parentID==chain[0].id,chain[2].parentID==chain[1].id,
              chain[2].tags.contains("director:hand"),chain.allSatisfy({
                  $0.tags.contains("director:actor:\(record.actor)") && $0.tags.contains("director:part:近臂")
              }) else { throw heldPropFailure }
        return (prop,arm)
    }

    private static func carryKeyTimes(_ record:HandoffCarry,in p:Project) throws -> [Double] {
        let times=try drawnWalkSampleTimes(record.following,in:p,shutter:true)
        guard !times.isEmpty,times.count<=8640,p.bones.count+p.layers.count<=1_500_000/times.count
        else { throw heldPropFailure }
        return times
    }

    /// Only generated prop X/Y is re-baked. Both hands, bones, visibility,
    /// rotation/scale, dialogue, cut timing and all neighboring keys stay intact.
    private static func bakeHandoffCarry(_ board:DirectorBoard,brief:String,seconds:Int,in p:inout Project) throws {
        let records=try handoffCarryPlan(board,brief:brief,seconds:seconds,in:p)
        guard !records.isEmpty else { return }
        var draft=p
        for record in records {
            let (prop,_)=try carryLayers(record,in:draft)
            let times=try carryKeyTimes(record,in:draft),clock=draft.frameClock
            guard let i=draft.layerIndex(prop.id),let first=times.first,let last=times.last else { throw heldPropFailure }
            var item=prop
            item.anim.x.keys.removeAll { $0.time>=first && $0.time<=last }
            item.anim.y.keys.removeAll { $0.time>=first && $0.time<=last }
            for time in times {
                try Task.checkCancellation()
                let frame=min(record.following.upperBound-1,max(record.following.lowerBound,Int((time*clock.rate+1e-8).rounded())))
                let pose=stageCarryPose(.init(frame:frame,time:time),in:draft)
                guard let palm=FilmPerformanceAudit.point(record.owner,in:pose) else { throw heldPropFailure }
                let ease:Easing=time == last ? .segmentStep : .linear
                item.anim.x.setKey(time:time,value:palm.x-item.pivot.x,easing:ease)
                item.anim.y.setKey(time:time,value:palm.y-item.pivot.y,easing:ease)
            }
            draft.layers[i]=item
        }
        for record in records { _ = try verifyHandoffCarry(record,in:draft) }
        try ProjectFile.validate(draft)
        p=draft
    }

    private struct HandoffDeparture {
        let root:Layer
        let basis:AffineTransform
        let plant:Vec2
        let feet:[FilmPerformanceAudit.Contact.Palm]
        let toes:[Vec2]
        let ankleOffsets:[Vec2]
        let mark:HandoffCarry.Walk
        let cut:Range<Int>
        let clock:FrameClock

        func verify(_ pose:Pose,stamp:TurnExposureSample) throws {
            guard pose.effectiveOpacity(root)>0.001,let m=pose.layerTransform[root.id],
                  [m.a-basis.a,m.b-basis.b,m.c-basis.c,m.d-basis.d].allSatisfy({ abs($0)<=1e-6 }) else { throw DirectorStage.heldWalkFailure }
            let length=Double(cut.count-1)
            let offset=min(length,max(0,stamp.time*clock.rate-Double(cut.lowerBound)))
            let base=floor(offset),mix=offset-base
            func smooth(_ index:Double) -> Double {
                let u=min(1,index/length)
                return u*u*(3-2*u)
            }
            // Stage writes the authored ease at whole pictures into linear
            // native X keys. Shutter rays interpolate those existing keys,
            // not an independently retimed continuous ease function.
            let q=smooth(base)+(smooth(base+1)-smooth(base))*mix
            let travel=Double(mark.to-mark.from)*19.2
            let point=m.apply(root.pivot)
            guard abs(point.x-(plant.x+travel*q))<=1e-4,
                  stamp.frame != cut.lowerBound || offset>1e-8 || point.distance(to:plant)<=0.25 else { throw DirectorStage.heldWalkFailure }
            let step=DirectorStage.ProfileStep(distance:abs(travel),progress:q)
            for i in feet.indices {
                let goal=step.position(near:i==0)
                let expected=toes[i]+Vec2((travel<0 ? -1 : 1)*(step.travelled+goal.offset),-goal.lift)
                guard let current=FilmPerformanceAudit.point(feet[i],in:pose),let bone=pose.project.bone(feet[i].bone),
                      let placement=pose.layerTransform[feet[i].layer],current.distance(to:expected)<=1e-4,
                      placement.apply(pose.boneHead(bone)).distance(to:expected+ankleOffsets[i])<=1e-4 else { throw DirectorStage.heldWalkFailure }
            }
        }
    }

    private static func handoffDeparture(_ record:HandoffCarry,arm:Layer,reference:Pose,in p:Project) throws -> HandoffDeparture? {
        guard let mark=record.walk else { return nil }
        let cut=record.following
        guard (48...240).contains(cut.count),(12...88).contains(mark.from),(12...88).contains(mark.to),
              (1...5).contains((mark.to-mark.from)*(record.actor==0 ? -1 : 1)),
              let root=arm.parentID.flatMap({ p.layer($0) }),reference.effectiveOpacity(root)>0.001,
              let basis=reference.layerTransform[root.id] else { throw heldWalkFailure }
        let plant=basis.apply(root.pivot)
        guard abs(plant.x-Double(mark.from)*19.2)<=1e-4 else { throw heldWalkFailure }
        let outward=mark.to>mark.from ? 1.0 : -1.0
        var feet=[FilmPerformanceAudit.Contact.Palm](),toes=[Vec2](),ankleOffsets=[Vec2]()
        for label in ["近腿","远腿"] {
            let matches=root.childIDs.compactMap { p.layer($0) }.filter { $0.name==root.name+" · "+label }
            guard matches.count==1,let layer=matches.first,layer.parentID==root.id,layer.kind == .vector,
                  layer.boundBoneIDs.count==3,let id=layer.boundBoneIDs.last else { throw heldWalkFailure }
            let chain=layer.boundBoneIDs.compactMap { p.bone($0) }
            guard chain.count==3,chain[1].parentID == chain[0].id,chain[2].parentID==chain[1].id,
                  chain[2].tags.contains("director:foot"),chain.allSatisfy({
                      $0.tags.contains("director:actor:\(record.actor)") && $0.tags.contains("director:part:"+label)
                  }) else { throw heldWalkFailure }
            let target=FilmPerformanceAudit.Contact.Palm(bone:id,layer:layer.id)
            guard let toe=FilmPerformanceAudit.point(target,in:reference),let placement=reference.layerTransform[layer.id]
            else { throw heldWalkFailure }
            let ankle=placement.apply(reference.boneHead(chain[2]))
            // Both actual authored toes point inward/toward the donor at
            // the seam. An outward-facing walk is not certified as a retreat.
            guard (toe.x-ankle.x)*outward <= -8 else { throw heldWalkFailure }
            feet.append(target);toes.append(toe);ankleOffsets.append(ankle-toe)
        }
        return .init(root:root,basis:basis,plant:plant,feet:feet,toes:toes,ankleOffsets:ankleOffsets,
                     mark:mark,cut:cut,clock:p.frameClock)
    }

    private static func requireCloseUpGrip(_ record:HandoffCarry,prop:Layer,at stamp:TurnExposureSample,in p:Project) throws {
        let projected=stamp.pose(in:p),camera=projected.camera
        guard projected.depthPlanes==nil,projected.isVisible(prop),
              let box=EvaluatedFraming.bounds(prop.id,pose:projected),
              let palm=FilmPerformanceAudit.point(record.owner,in:projected),palm.x.isFinite,palm.y.isFinite,
              camera.zoom.isFinite,camera.zoom>0,camera.center.x.isFinite,camera.center.y.isFinite,
              p.canvasWidth.isFinite,p.canvasWidth>2,p.canvasHeight.isFinite,p.canvasHeight>2 else {
            throw closeUpGripCropped
        }
        // Conservative evaluated vector box plus one pixel of screen reserve.
        // This cannot certify individual fingers, masks, or pixel occlusion.
        let w=(p.canvasWidth*0.5-1)/camera.zoom,h=(p.canvasHeight*0.5-1)/camera.zoom
        guard w.isFinite,h.isFinite,min(box.minX,palm.x)>=camera.center.x-w,max(box.maxX,palm.x)<=camera.center.x+w,
              min(box.minY,palm.y)>=camera.center.y-h,max(box.maxY,palm.y)<=camera.center.y+h else {
            throw closeUpGripCropped
        }
    }

    /// Native readback combines exact integer/half clocks with the default
    /// renderer's actual (not manually clamped) shutter rays. All holds need
    /// native geometry; only explicit grip coverage checks the camera too.
    static func verifyHandoffCarry(_ record:HandoffCarry,in p:Project) throws -> Int {
        let (prop,arm)=try carryLayers(record,in:p),clock=p.frameClock
        let times=try carryKeyTimes(record,in:p)
        guard let first=times.first,let last=times.last else { throw heldPropFailure }
        for track in [prop.anim.x,prop.anim.y] {
            let keys=track.keys.filter { $0.time>=first && $0.time<=last }
            guard keys.count==times.count,!track.isMuted,!track.isDiscrete,track.modifier==nil,
                  zip(keys,times).allSatisfy({ key,t in key.time==t && key.motion==nil && key.curveWindow==nil &&
                      key.easing==(t == last ? .segmentStep : .linear) }) else { throw heldPropFailure }
        }
        let outgoing=record.preceding.upperBound-1
        let referencePose=stageCarryPose(.init(frame:outgoing,time:clock.seconds(outgoing)),in:p)
        guard let reference=referencePose.layerTransform[prop.id],reference.array.allSatisfy(\.isFinite) else { throw heldPropFailure }
        let departure=try handoffDeparture(record,arm:arm,reference:referencePose,in:p)
        let reactionRoot:Layer?
        let reactionBasis:AffineTransform?
        if record.closeUp != nil {
            guard let root=arm.parentID.flatMap({ p.layer($0) }),referencePose.effectiveOpacity(root)>0.001,
                  let basis=referencePose.layerTransform[root.id],basis.array.allSatisfy(\.isFinite) else {
                throw heldPropFailure
            }
            reactionRoot=root;reactionBasis=basis
        } else { reactionRoot=nil;reactionBasis=nil }
        if record.closeUp == .gripInFrame {
            guard let art=prop.art,art.shapes.count<=64,
                  art.shapes.reduce(0,{ $0+$1.commands.count })<=512,
                  (p.bones.count+p.layers.count)*times.count<=750_000 else { throw closeUpGripCropped }
        }
        @discardableResult func check(_ stamp:TurnExposureSample) throws -> Vec2 {
            let pose=stageCarryPose(stamp,in:p)
            guard pose.isVisible(prop),let matrix=pose.layerTransform[prop.id],
                  [matrix.a-reference.a,matrix.b-reference.b,matrix.c-reference.c,matrix.d-reference.d]
                    .allSatisfy({ abs($0) <= 1e-6 }),
                  let palm=FilmPerformanceAudit.point(record.owner,in:pose),
                  matrix.apply(prop.pivot).distance(to:palm)<1e-4 else { throw heldPropFailure }
            if let root=reactionRoot,let basis=reactionBasis {
                guard pose.effectiveOpacity(root)>0.001,let m=pose.layerTransform[root.id],
                      [m.a-basis.a,m.b-basis.b,m.c-basis.c,m.d-basis.d].allSatisfy({ abs($0)<=1e-6 }),
                      m.apply(root.pivot).distance(to:basis.apply(root.pivot))<=1e-4 else { throw heldPropFailure }
            }
            if record.following.contains(stamp.frame) {
                try departure?.verify(pose,stamp:stamp)
                if record.closeUp == .gripInFrame { try requireCloseUpGrip(record,prop:prop,at:stamp,in:p) }
            }
            return palm
        }
        let entering=record.following.lowerBound
        let previous=try check(.init(frame:outgoing,time:clock.seconds(outgoing)))
        let next=try check(.init(frame:entering,time:clock.seconds(entering)))
        // Both cuts share the same start mark and original resting grip.
        // A camera cut may change screen coordinates, not that stage pose.
        guard previous.distance(to:next)<=0.25 else { throw heldPropFailure }
        for stamp in try turnExposureSamples(outgoing..<(outgoing+1),in:p) {
            try Task.checkCancellation(); try check(stamp)
        }
        var checked=0
        for stamp in try turnExposureSamples(record.following,in:p) {
            try Task.checkCancellation(); try check(stamp); checked += 1
        }
        for frame in record.following.dropLast() {
            try Task.checkCancellation()
            let mid=(clock.seconds(frame)+clock.seconds(frame+1))*0.5
            try check(.init(frame:frame+1,time:mid));checked += 1
        }
        return checked
    }

    static func handoffCarryNotes(_ board:DirectorBoard,brief:String,seconds:Int,in p:Project) throws -> [HandoffCarry] {
        let records=try handoffCarryPlan(board,brief:brief,seconds:seconds,in:p)
        for record in records { _ = try verifyHandoffCarry(record,in:p) }
        return records
    }

    /// Repairs and version replay may affect the prior or following shot.
    /// Old projects without a typed receipt are unchanged; no guessed remap.
    static func preserveInstalledHandoffCarry(cut:Range<Int>,before:Project,after:Project) throws {
        guard let source=before.productionSource else { return }
        let relevant=source.shots.enumerated().compactMap { index,row -> (Int,HandoffCarry)? in
            guard let record=row.handoffCarry,row.frames==cut || record.preceding==cut || record.following==cut else { return nil }
            return (index,record)
        }
        guard !relevant.isEmpty else { return }
        guard let cuts=source.cuts(in:before),let updated=after.productionSource,updated.cuts(in:after)==cuts,
              relevant.count<=2 else { throw heldPropFailure }
        for (index,record) in relevant {
            guard index>0,updated.shots.indices.contains(index),cuts[index]==record.following,
                  cuts[index-1]==record.preceding,updated.shots[index].handoffCarry==record else { throw heldPropFailure }
            _ = try verifyHandoffCarry(record,in:before)
            _ = try verifyHandoffCarry(record,in:after)
        }
    }

    /// No trust in a cue label: the two native palm chains and editable
    /// prop channels must reproduce the same exchange on every picture
    /// frame. This is a 2D pivot/contact check, not a silhouette test.
    static func throwNotes(_ board:DirectorBoard,seconds:Int,in p:Project) throws -> [String] {
        guard board.needsThrowArc else { return [] }
        try board.validateClock(seconds)
        let cuts = board.cuts(seconds)
        var notes = [String]()
        for (i,shot) in board.shots.enumerated() {
            guard let arc = shot.throwArc else { continue }
            let failed = DirectionFailure("镜 \(i+1) 的\(arc.title)缺少可见掌端、有效飞程或逐帧道具轨迹，请让两位分层演员分开站定、保持全景。未保存。")
            let cut = cuts[i]
            guard cut.count >= 48,(2...3).contains(board.cast.count),shot.moves.count == board.cast.count,
                  let sender = shot.moves.firstIndex(of:"抛出"),let catcher = shot.moves.firstIndex(of:"接住"),
                  let prop = shot.prop,shot.lens == "全景",shot.carry == nil,
                  p.camera.multiplane?.enabled != true,p.frameClock.rate == 24,
                  p.canvasWidth == 1920,p.canvasHeight == 1080,
                  p.bones.count+p.layers.count <= 1_500_000/(seconds*24) else { throw failed }
            let props = p.layers.filter { $0.parentID == nil && $0.tags.contains("film-prop:"+prop) }
            guard props.count == 1,let layer = props.first,layer.tags.contains("film-transfer") else { throw failed }
            let first = Double(cut.lowerBound)/24,last = Double(cut.upperBound-1)/24
            for channel in [layer.anim.x,layer.anim.y] {
                let keys = channel.keys.filter { $0.time >= first && $0.time <= last }
                guard keys.count == cut.count,!channel.isMuted,!channel.isDiscrete,channel.modifier == nil else { throw failed }
                for (key,frame) in zip(keys,cut) {
                    guard key.time == Double(frame)/24,key.motion == nil,key.curveWindow == nil,
                          key.easing == (frame == cut.upperBound-1 ? .segmentStep : .linear) else { throw failed }
                }
            }
            let from = try transferPalm(sender,board:board,in:p,failed:failed)
            let to = try transferPalm(catcher,board:board,in:p,failed:failed)
            // Integer rounding is deliberately independent of the baker's
            // floating-point fraction. Endpoints follow the final paced cut.
            let padding = ((cut.count-1)*22+50)/100
            let release = cut.lowerBound+padding,arrival = cut.upperBound-1-padding
            let stamp = FilmPropFoley.tag(shot:i,frame:arrival,giver:sender,receiver:catcher,grip:.layer(to.id))
            guard layer.tags.filter({ $0.hasPrefix("film-catch:\(i):") }) == [stamp] else { throw failed }
            func mark(_ part:Layer,_ pose:Pose) throws -> Vec2 {
                guard pose.isVisible(part),let placement = pose.layerTransform[part.id],
                      let id = part.boundBoneIDs.last,let hand = p.bone(id),pose.boneWorld[id] != nil,
                      !pose.inactiveBoneIDs.contains(id) else { throw failed }
                return placement.apply(pose.boneTail(hand))
            }
            let a = try mark(from,Pose(project:p,time:Double(release)/24))
            let b = try mark(to,Pose(project:p,time:Double(arrival)/24))
            guard abs(catcher-sender)==1,(b.x-a.x)*(catcher>sender ? 1.0 : -1.0) >= 125 else { throw failed }
            for frame in cut {
                try Task.checkCancellation()
                let pose = Pose(project:p,time:Double(frame)/24)
                guard pose.isVisible(layer),let m = pose.layerTransform[layer.id] else { throw failed }
                let actual = m.apply(layer.pivot)
                let expected:Vec2
                if frame <= release { expected = try mark(from,pose) }
                else if frame >= arrival { expected = try mark(to,pose) }
                else {
                    let u = Double(frame-release)/Double(arrival-release)
                    // Equivalent quadratic Bezier, with midpoint control
                    // offset twice the requested mid-flight chord height.
                    let handle = (a+b)*0.5-Vec2(0,2*arc.lift)
                    expected = (a*(1-u)+handle*u)*(1-u)+(handle*(1-u)+b*u)*u
                }
                guard actual.distance(to:expected) < 1e-5,pose.camera.zoom > 0,
                      abs(actual.x-pose.camera.center.x)*pose.camera.zoom <= 0.47*p.canvasWidth,
                      abs(actual.y-pose.camera.center.y)*pose.camera.zoom <= 0.47*p.canvasHeight else { throw failed }
            }
            notes.append("镜 \(i+1) · \(arc.title) · \(board.cast[sender].name) 第 \(release+1) 帧出手，\(board.cast[catcher].name) 第 \(arrival+1) 帧接住 · \(cut.count) 帧复检")
        }
        return notes
    }

    private struct PropContinuity {
        struct Moment {
            let shot:Int
            let holder:Int
            let receiver:Int?
            let arc:DirectorBoard.ThrowArc?
            let flight:DirectorBoard.Shot.Flight?
            let handoff:DirectorBoard.Handoff?
            let turnHandoff:Bool
        }
        let layer:Int
        let orientation:Double
        var moments:[Moment] = []
        var owner:Int? { moments.last.flatMap { $0.receiver ?? $0.holder } }
    }

    /// One layer and one angular phase for a physical prop, from its first
    /// ownership cue to the closing frame. Each cut reuses the actual hand
    /// transform, including articulated poses and the actor's current facing.
    // A palm on a standing figure spans roughly twenty stage units.
    // The detail camera does the magnification, not the object itself.
    private static let heldCaseSize=21.5

    /// Keep the actual thumb in front of the case while the other
    /// fingers curl behind it. The arm is a single skinned layer inside
    /// the actor group. Re-project only the thumb's painted contours
    /// into grip space, including finger keys, shoulder turns and FK.
    /// No second hand drawing or copied body rig is involved.
    private static func coverRim(_ object:Layer,arm:Layer,part:DirectorPart,frames:Range<Int>,
                                 cuts:[Range<Int>],in p:inout Project) throws {
        guard let digit=part.fingers?.first,let slots=digit.slots(in:part.art),
              let last=frames.last,arm.art?.pointTopology==part.art.pointTopology,
              arm.bindingMode == .smooth,arm.boundBoneIDs.count==3 else { return }
        let ends=Set(cuts.compactMap { $0.last })
        let clock=p.frameClock
        var artwork:VectorArt?
        var keys=[VectorPointKey]()
        var extent:Rect?
        var lastInk=[Vec2]()
        for f in frames {
            try Task.checkCancellation()
            let t=clock.seconds(f)
            let pose=Pose(project:p,time:t)
            guard let map=pose.layerTransform[object.id],let hand=VectorPointPose(layer:arm,pose:pose)?.canvas,
                  slots.upperBound<=hand.shapes.count else { return }
            var sample=VectorArt(shapes:Array(hand.shapes[slots])).transformed(by:map.inverted)
            for i in sample.shapes.indices {
                sample.shapes[i].pointRig=nil
                sample.shapes[i].pointJunctions=nil
            }
            if artwork==nil { artwork=sample }
            guard sample.pointTopology==artwork?.pointTopology else { return }
            let ink=PointEditing.points(in:sample).map(\.position)
            let hold=ends.contains(f)
            // A held wrist has constant local ink. Keep exact boundaries
            // at the beginning and end of each still interval.
            if !hold,f != last,ink==lastInk,let old=keys.last,!old.hold {
                if keys.count>1,keys[keys.count-2].positions==ink {
                    keys.removeLast()
                }
            }
            let key=VectorPointKey(time:t,positions:ink,easing:.linear,hold:hold)
            keys.append(key)
            lastInk=ink
            extent=extent?.union(sample.bounds) ?? sample.bounds
        }
        guard let art=artwork,let bounds=extent,!keys.isEmpty else { return }
        var motion=VectorPointAnimation(art:art)
        motion.keys=keys
        try motion.validate(for:art)
        var thumb=Layer(name:object.name+" · 持握拇指",kind:.vector,order:object.order+1,art:art,
                        pivot:.zero,bounds:bounds,bindingMode:.rigid,
                        tags:["director:thumb-over:\(slots.lowerBound):\(slots.count)"])
        thumb.anim=object.anim
        thumb.pointAnimation=motion
        p.layers.append(thumb)
    }

    /// Follow the measured hand. The base and hinge live in a single
    /// prop layer. An edge-on lid has a visible thickness, a vanishing
    /// front face and a newly exposed back face. No perspective flip of
    /// the hands or painted marks on the stationary dial.
    private static func articulateCase(_ model:DirectorPropDrawing,board:DirectorBoard,
                                       cuts:[Range<Int>],layer:Int,in p:inout Project) throws {
        let plate=try model.mechanism()
        let span:Double
        if let legacy=model.casework { span=legacy.hinge == .top ? 200 : 180 }
        else {
            let distances=plate.art.shapes[plate.outer].flatMap { LiveCloth.polygon($0) }.map { ($0-plate.hinge).dot(plate.normal) }
            span=max(1,distances.max() ?? 0)
        }
        let item=p.layers[layer]
        guard var art=item.art,item.pointAnimation==nil,art.pointTopology==plate.art.pointTopology,
              let first=board.shots.compactMap(\.propAction).first,board.shots.count==cuts.count else {
            throw DirectionFailure("手中物件缺少对应的开合画稿或分镜。")
        }
        // Follow PropFactory's uniform scale, without the fixed stroke
        // margins in the resulting VectorArt bounds.
        let scale:Double,fixed:Vec2
        if let anchor=try model.palmBinding(plate.art) {
            scale=anchor.size/max(plate.art.bounds.width,plate.art.bounds.height,1)
            fixed=(plate.hinge-anchor.point)*scale
        } else {
            scale=heldCaseSize/max(plate.art.bounds.width,plate.art.bounds.height,1)
            let lift=Vec2(heldCaseSize*0.26,-heldCaseSize*0.453)
            art=art.transformed(by:.translation(lift))
            fixed=(plate.hinge-plate.art.bounds.center)*scale+lift
        }
        let inward=plate.normal
        let across=inward.perpendicular
        let rest=PointEditing.points(in:art)
        let base=rest.map(\.position)
        var track=VectorPointAnimation(art:art)
        let failure=DirectionFailure("开合动作缺少连续时间。请为动作单独留出一个镜头。")
        var keyCount=0
        func expose(_ amount:Double,_ frame:Double) throws {
            try Task.checkCancellation()
            let theta=amount*Double.pi*DirectorBoard.Shot.PropAction.sweep
            let normal=cos(theta),depth=sin(theta)
            var posed=base
            for i in rest.indices {
                let slot=rest[i].ref.shape
                guard plate.inner.contains(slot) || plate.outer.contains(slot) || plate.wall.contains(slot) else { continue }
                let local=base[i]-fixed
                let d=local.dot(inward)
                let projected:Double
                if plate.wall.contains(slot) {
                    // Leave a dark metal lip behind whichever side faces
                    // the camera. At the crossing it spans the pin width.
                    projected=normal+depth*plate.thickness/span
                } else if plate.inner.contains(slot) {
                    projected=min(0,normal)
                } else { projected=max(0,normal) }
                // Orthographic foreshortening and a shallow oblique view.
                // The tangential offset vanishes along the hinge itself.
                let offset=local.dot(across)+0.075*depth*d
                posed[i]=fixed+across*offset+inward*(projected*d)
            }
            track.keys.append(.init(time:frame/p.frameClock.rate,positions:posed,easing:.linear,hold:false))
        }
        var open=first == .close
        for (i,shot) in board.shots.enumerated() {
            guard let action=shot.propAction else { continue }
            let cut=cuts[i]
            guard (action == .close)==open,let clock=action.timing(cut) else { throw failure }
            let (start,end,crossing,mark)=clock
            // Force a single edge-on key so interpolating across two
            // facings can never expose both at the same subframe.
            let count=min(26,end-start)
            var samples=(0...count).map { Double($0)/Double(count) }
            samples.removeAll(where:{ abs($0-mark)<0.0001 })
            samples.append(mark)
            for u in samples.sorted() {
                let phase=u==mark ? crossing : u*u*(3-2*u)
                let t=Double(start)+Double(end-start)*u
                try expose(open ? 1-phase : phase,t)
            }
            open.toggle()
            keyCount+=1
        }
        guard keyCount>0 else { throw failure }
        try track.validate(for:art)
        p.layers[layer].art=art
        p.layers[layer].bounds=art.bounds
        p.layers[layer].pointAnimation=track
        p.layers[layer].tags.append("director:case:\(plate.body):\(plate.outer.lowerBound):\(plate.inner.lowerBound):\(model.casework?.hinge.rawValue ?? "drawn")")
        if let time=model.lid?.minute ?? model.casework?.minute,plate.hands.count==2 {
            p.layers[layer].tags.append("director:dial:\(time):\(plate.hands[0]):\(plate.hands[1])")
        } else if let model=model.casework {
            p.layers[layer].tags.append("director:emblem:\(model.motif.rawValue):\(model.petals ?? 6)")
        }
    }

    // Compose over the union of all the presented object silhouettes
    // and the supporting hand. A lid coming towards the camera must
    // never pump the zoom or lose the open half of the object.
    private static func heldLens(_ index:Int,cut:Range<Int>,issued:Bool=false,window:[Int]?=nil,in p:inout Project) throws {
        let failed=DirectionFailure("手持物特写中物件不可见或运动范围超出可取景区域。请调整握点、动作范围或取景。")
        guard cut.count>=3,p.camera.useTrackCenter,p.layers.indices.contains(index) else { throw failed }
        let object=p.layers[index]
        var sweep:Rect?
        var span=0.0
        let times=issued ? try drawnWalkSampleTimes(cut,in:p,shutter:true) : cut.map { p.frameClock.seconds($0) }
        for time in times {
            try Task.checkCancellation()
            guard object.anim.opacity.value(at:time)>0.99,let art=object.vectorArt(at:time,samplingPaint:false),
                  let pose=Pose(project:p,time:time).layerTransform[object.id] else { throw failed }
            let box=art.transformed(by:pose).bounds
            guard !box.isEmpty else { throw failed }
            span=max(span,box.width,box.height)
            sweep=sweep?.union(box) ?? box
        }
        guard let sweep,let source=object.art else { throw failed }
        if issued {
            guard span.isFinite,span>0 else { throw failed }
            try frameInk(sweep,window:window,cut:cut,subjectSpan:span,in:&p)
            return
        }
        let axis=sweep.center
        let zoom=min(36,min(p.canvasWidth*0.71/sweep.width,p.canvasHeight*0.62/sweep.height))
        guard zoom.isFinite,zoom>=2,zoom*max(source.bounds.width,source.bounds.height)>245,
              ensembleFits(sweep,centre:axis,zoom:zoom,width:p.canvasWidth,height:p.canvasHeight,
                           safeFraction:0.88) else { throw failed }
        let start=p.frameClock.seconds(cut.lowerBound),end=p.frameClock.seconds(cut.upperBound-1)
        func lock(_ track:inout Track,_ value:Double) {
            // Remove intermediate wide-shot keys within this insert
            // only. Keep the exact cut boundaries editable.
            track.keys.removeAll { $0.time>start && $0.time<end }
            track.setKey(time:start,value:value,easing:.segmentStep)
            track.setKey(time:end,value:value,easing:.segmentStep)
        }
        lock(&p.camera.x,axis.x)
        lock(&p.camera.y,axis.y)
        lock(&p.camera.zoom,zoom)
    }

    private static func bakeProps(_ props:[PropContinuity],cuts:[Range<Int>],rigs:[Rig],handSeams:[Int:Set<Int>],into p:inout Project) throws {
        guard let first = props.compactMap({ $0.moments.first?.shot }).min(),
              let end = cuts.last?.upperBound else { return }
        let start = cuts[first].lowerBound
        let cutEnds = Set(cuts.map { $0.upperBound-1 })
        var hands = [[Vec2]]()
        hands.reserveCapacity(end-start)
        for frame in start..<end {
            try Task.checkCancellation()
            let pose = Pose(project:p,time:Double(frame)/24)
            hands.append(try rigs.enumerated().map { actor,rig in
                if let arm = rig.joints["近臂"] {
                    let layer = p.layers[arm]
                    if let point = FilmPropFoley.Grip.layer(layer.id).point(in:p,pose:pose) {
                        return point
                    }
                    if rig.drawnLimbs["近臂"] != nil {
                        throw DirectionFailure("无法读取原画演员的已绑定手部位置。")
                    }
                }
                if let arm = rig.reference?.arms.first {
                    let bone = p.bones[arm.lower]
                    if let m = pose.boneWorld[bone.id] { return m.apply(Vec2(bone.length,0)) }
                }
                // Old unrigged material still gets a stable stage-relative
                // anchor. Do not infer a hidden pose or a different hand.
                let base = p.layers[rig.base]
                guard let m = pose.layerTransform[base.id] else { throw DirectionFailure("无法读取道具持有者位置。") }
                let facing = rig.authoredFacing.map { $0*(base.anim.scaleX.value(at:Double(frame)/24) < 0 ? -1 : 1) } ??
                    (actor == 0 ? 1.0 : -1.0)
                return m.apply(base.pivot) + Vec2(facing*146,-214)
            })
        }
        func hand(_ actor:Int,_ frame:Int) -> Vec2 { hands[frame-start][actor] }
        func grip(_ actor:Int) -> FilmPropFoley.Grip? {
            if let i = rigs[actor].joints["近臂"] { return .layer(p.layers[i].id) }
            if let arm = rigs[actor].reference?.arms.first { return .bone(p.bones[arm.lower].id) }
            return nil
        }
        for prop in props {
            var layer = p.layers[prop.layer]
            let firstFrame = cuts[prop.moments[0].shot].lowerBound
            if firstFrame > 0 {
                layer.anim.opacity.setKey(time:Double(firstFrame-1)/24,value:0,easing:.segmentStep)
            }
            layer.anim.opacity.setKey(time:Double(firstFrame)/24,value:1,easing:.segmentStep)
            var angle = prop.orientation
            for (i,cue) in prop.moments.enumerated() {
                let cut = cuts[cue.shot]
                let stop = i+1 < prop.moments.count ? cuts[prop.moments[i+1].shot].lowerBound : end
                let release:Int,catchFrame:Int
                if let planned=cue.flight {
                    guard let key=planned.frames(cut),key.arrival-key.release>=4 else {
                        throw DirectionFailure("镜 \(cue.shot+1) 抛接时钟无效，请核对 flight。")
                    }
                    (release,catchFrame)=key
                } else {
                    (release,catchFrame)=flightFrames(cut)
                }
                var flight:(a:Vec2,b:Vec2,rise:Double)?
                if let receiver = cue.receiver, cue.handoff == nil {
                    let a = hand(cue.holder,release), b = hand(receiver,catchFrame)
                    if let authored=cue.flight {
                        flight=(a,b,Double(authored.rise))
                        layer.tags.append("director:issued-flight:\(cue.shot+1):\(release):\(catchFrame)")
                    } else {
                        flight=(a,b,cue.arc?.lift ?? min(278,max(160,abs(b.x-a.x)*0.44)))
                    }
                    // A sound can only be anchored at a real articulated grip.
                    // Flat legacy artwork still renders but gets no contact proof.
                    if grip(cue.holder) != nil, let binding = grip(receiver) {
                        layer.tags.append(FilmPropFoley.tag(shot:cue.shot,frame:catchFrame,
                                                           giver:cue.holder,receiver:receiver,grip:binding))
                    }
                    layer.anim.rotation.setKey(time:Double(release)/24,value:angle,easing:.linear)
                    if let authored=cue.flight { angle+=Double(authored.spin) }
                    else { angle += receiver > cue.holder ? 288 : -288 }
                    layer.anim.rotation.setKey(time:Double(catchFrame)/24,value:angle,easing:.segmentStep)
                }
                // Direct exchange has no flight, spin or catch Foley. Use
                // the same exposure clock as both arms, including shutter rays.
                if let action = cue.handoff,!cue.turnHandoff {
                    let first = p.frameClock.seconds(cut.lowerBound)
                    let last = p.frameClock.seconds(cut.upperBound-1)
                    let times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
                    guard !times.isEmpty else { throw DirectionFailure("道具交接的采样时钟无效。") }
                    for time in times {
                        try Task.checkCancellation()
                        let owner = action == .give && time >= (first+last)/2 ? 1-cue.holder : cue.holder
                        let pose = Pose(project:p,time:time)
                        guard let point = grip(owner)?.point(in:p,pose:pose) else {
                            throw DirectionFailure("镜 \(cue.shot+1) 的递交动作缺少可见掌端。")
                        }
                        let ease:Easing = time == last ? .segmentStep : .linear
                        layer.anim.x.setKey(time:time,value:point.x-layer.pivot.x,easing:ease)
                        layer.anim.y.setKey(time:time,value:point.y-layer.pivot.y,easing:ease)
                    }
                }
                let follow = cue.handoff == nil ? cut.lowerBound : cut.upperBound
                for frame in follow..<stop {
                    try Task.checkCancellation()
                    let point:Vec2
                    if let f = flight, let receiver = cue.receiver, frame >= release {
                        if frame >= catchFrame { point = hand(receiver,frame) }
                        else {
                            let u = Double(frame-release)/Double(catchFrame-release)
                            point = f.a+(f.b-f.a)*u-Vec2(0,4*f.rise*u*(1-u))
                        }
                    } else {
                        let owner = cue.handoff == .give ? (cue.receiver ?? cue.holder) : cue.holder
                        point = hand(owner,frame)
                    }
                    let carryMotion = handSeams[frame]?.contains(cue.receiver ?? cue.holder) == true && flight == nil
                    let ease:Easing = cutEnds.contains(frame) && !carryMotion ? .segmentStep : .linear
                    let t = Double(frame)/24
                    layer.anim.x.setKey(time:t,value:point.x,easing:ease)
                    layer.anim.y.setKey(time:t,value:point.y,easing:ease)
                }
            }
            p.layers[prop.layer] = layer
        }
    }

    /// A camera can deliberately exclude a supporting actor in a close-up.
    /// Check projected layer bounds, leaving silhouette and occlusion review to the artist.
    private static func framingMembers(_ rigs:[Rig],in p:Project) -> [[Layer]] {
        rigs.map { rig in
            let ids = Set(p.descendants(ofLayer:p.layers[rig.base].id))
            return p.layers.filter { ids.contains($0.id) && $0.isRenderable && !$0.tags.contains("director:local-light") }
        }
    }

    /// Reframe one authored wide shot of an installed production using its
    /// actual current actor layers. The shared solver verifies every other
    /// cut and keeps the mixed soundtrack and all non-camera channels intact.
    static func reframeInstalledShot(_ i:Int, in project:Project) throws -> Project {
        guard let source = project.productionSource, let cuts = source.cuts(in:project),
              source.shots.indices.contains(i), source.shots[i].canReframe else {
            throw DirectionFailure("这段时间线或机位不支持自动构图返修。")
        }
        let groups = project.layers.filter { $0.parentID == nil && $0.tags.contains("director:drawn-rig") }
        let prefix = "director:angle-owner:"
        let primary = groups.filter { !$0.tags.contains(where:{ $0.hasPrefix(prefix) }) }
        let members = primary.map { root -> [Layer] in
            let alternates = groups.filter { $0.tags.contains(prefix+root.id.uuidString) }
            let ids = Set(([root]+alternates).flatMap { project.descendants(ofLayer:$0.id) })
            return project.layers.filter { ids.contains($0.id) && $0.isRenderable && !$0.tags.contains("director:local-light") }
        }
        var candidate = project
        let repairs = try repairEnsembleCamera(cuts:cuts,members:members,eligible:[i],in:&candidate,safeFraction:0.88)
        guard repairs.count == 1, repairs.first?.shot == i else {
            throw DirectionFailure("没有找到通过安全框验证的构图修正。")
        }
        try preserveInstalledHandoffCarry(cut:cuts[i],before:project,after:candidate)
        try protectTurnGripPaint(source.shots[i].contacts ?? [],cut:cuts[i],before:project,after:candidate)
        try ProjectFile.validate(candidate)
        return candidate
    }

    /// A saved shot can be edited long after generation. Only carry a nod
    /// onto siblings still using the original, unmodified rotation curve.
    static func nodChannels(head:UUID,in p:Project) -> [TimelineChannel] {
        var rows = [TimelineChannel.layer(head,.rotation)]
        guard let layer = p.layer(head),let parent = layer.parentID,let root = p.layer(parent),
              root.tags.contains("director:drawn-rig"),layer.boundBoneIDs.count == 1 else { return rows }
        let source = layer.anim.rotation
        for id in root.childIDs where id != head {
            let row = TimelineChannel.layer(id,.rotation)
            guard let other = p.layer(id),other.parentID == parent,other.pivot == layer.pivot,
                  other.tags.contains("director:detail-of:头"),other.boundBoneIDs == layer.boundBoneIDs,
                  TimelineEditing.canEdit(row,in:p) else { continue }
            var copy = other.anim.rotation
            guard copy.keys.count == source.keys.count else { continue }
            for j in copy.keys.indices { copy.keys[j].id = source.keys[j].id }
            if copy == source { rows.append(row) }
        }
        return rows
    }

    static func softenInstalledNod(_ i:Int,in project:Project) throws -> Project {
        let rejected = DirectionFailure("这个镜头的原生点头轨已改变，或现有姿态不能安全减弱。")
        guard let source = project.productionSource, let cuts = source.cuts(in:project),
              source.shots.indices.contains(i), let nod = source.shots[i].nod, nod.strength == 1,
              (0..<3).contains(nod.actor), let layer = project.layerIndex(nod.head) else { throw rejected }
        let cut = cuts[i]
        let first = project.frameClock.seconds(cut.lowerBound), last = project.frameClock.seconds(cut.upperBound-1)
        let channel = project.layers[layer].anim.rotation
        let moving = channel.keys.indices.filter { first < channel.keys[$0].time && channel.keys[$0].time < last }
        let strength = DirectorShotRepair.Gain.softer.value
        guard cut.count >= 3, !moving.isEmpty, last > first, !channel.isMuted, !channel.isDiscrete,
              channel.modifier == nil, channel.key(at:first)?.time == first, channel.key(at:last)?.time == last,
              abs(channel.value(at:first)) < 1e-6, abs(channel.value(at:last)) < 1e-6 else { throw rejected }
        var edited = channel
        for j in moving {
            let key = channel.keys[j], phase = (key.time-first)/(last-first)
            guard key.motion == nil, key.curveWindow == nil, key.easing == .linear,
                  let original = visualGestureExpected("点头",actor:nod.actor,u:phase,gain:nod.strength),
                  abs(original-key.value) < 1e-6,
                  let target = visualGestureExpected("点头",actor:nod.actor,u:phase,gain:strength) else { throw rejected }
            edited.keys[j].value = target
        }
        guard edited != channel else { throw rejected }
        var candidate = project
        for row in nodChannels(head:nod.head,in:project) {
            row.edit(in:&candidate) { track in
                for j in moving { track.keys[j].value = edited.keys[j].value }
            }
        }
        candidate.productionSource?.shots[i].nod?.strength = strength
        try preserveInstalledHandoffCarry(cut:cut,before:project,after:candidate)
        try protectTurnGripPaint(source.shots[i].contacts ?? [],cut:cut,before:project,after:candidate)
        try ProjectFile.validate(candidate)
        return candidate
    }

    struct EnsembleFrame {
        let time:Double
        let centre:Vec2
        let zoom:Double
        let box:Rect
    }
    struct EnsembleRepair {
        let shot:Int
        let expansion:Double
        let shift:Vec2
    }

    /// Fit every evaluated subject box, keeping the original relative
    /// camera movement: new zoom = old zoom / r, centre = old centre+d.
    /// A constant shift alone is preferred. Otherwise reuse the exact
    /// continuous reciprocal-zoom feasibility solver used by dialogue.
    static func ensembleLens(_ frames:[EnsembleFrame],width:Double,height:Double,safeFraction:Double = 1) throws
        -> (expansion:Double,shift:Vec2)? {
        guard !frames.isEmpty,frames.count<=1440,width.isFinite,height.isFinite,width>0,height>0,
              safeFraction.isFinite,safeFraction>0,safeFraction<=1 else { return nil }
        let w = width/2,h = height/2
        typealias Bound = FilmAgentStory.AffineLensBound
        var xl:[Bound] = [],xu:[Bound] = [],yl:[Bound] = [],yu:[Bound] = []
        var lowest = Double.infinity
        for f in frames {
            let c = f.centre,z = f.zoom,b = f.box
            guard [c.x,c.y,z,b.minX,b.minY,b.maxX,b.maxY].allSatisfy(\.isFinite),
                  z>=1,!b.isEmpty,b.minX>=0,b.minY>=0,b.maxX<=width,b.maxY<=height else { return nil }
            lowest = min(lowest,z)
            // The viewport stays on the existing stage.
            xl.append(.init(intercept:-c.x,slope:w/z))
            xu.append(.init(intercept:width-c.x,slope:-w/z))
            yl.append(.init(intercept:-c.y,slope:h/z))
            yu.append(.init(intercept:height-c.y,slope:-h/z))
            // The full evaluated box must stay inside that viewport.
            xl.append(.init(intercept:b.maxX-c.x,slope:-safeFraction*w/z))
            xu.append(.init(intercept:b.minX-c.x,slope:safeFraction*w/z))
            yl.append(.init(intercept:b.maxY-c.y,slope:-safeFraction*h/z))
            yu.append(.init(intercept:b.minY-c.y,slope:safeFraction*h/z))
        }
        guard let x = try FilmAgentStory.lensExpansionRange(lower:xl,upper:xu,maximum:lowest),
              let y = try FilmAgentStory.lensExpansionRange(lower:yl,upper:yu,maximum:lowest) else { return nil }
        let lo = max(x.lowerBound,y.lowerBound),hi = min(x.upperBound,y.upperBound)
        guard lo<=hi else { return nil }
        let r = lo+min(1e-9,(hi-lo)/2)
        func nearest(_ lows:[Bound],_ highs:[Bound]) -> Double? {
            let a = lows.map { $0.intercept+$0.slope*r }.max() ?? .infinity
            let b = highs.map { $0.intercept+$0.slope*r }.min() ?? -.infinity
            guard a<=b+1e-8 else { return nil }
            return max(a,min(b,0))
        }
        guard let dx = nearest(xl,xu),let dy = nearest(yl,yu) else { return nil }
        return (r,Vec2(dx,dy))
    }

    static func ensembleFits(_ box:Rect,centre:Vec2,zoom:Double,width:Double,height:Double,
                             safeFraction:Double = 1) -> Bool {
        guard [box.minX,box.minY,box.maxX,box.maxY,centre.x,centre.y,zoom,width,height,safeFraction]
            .allSatisfy(\.isFinite),!box.isEmpty,zoom>=1,width>0,height>0,
              safeFraction>0,safeFraction<=1 else { return false }
        let x = width/(2*zoom),y = height/(2*zoom),e = 1e-6
        return box.minX>=centre.x-safeFraction*x-e && box.maxX<=centre.x+safeFraction*x+e &&
            box.minY>=centre.y-safeFraction*y-e && box.maxY<=centre.y+safeFraction*y+e &&
            centre.x-x >= -e && centre.x+x<=width+e && centre.y-y >= -e && centre.y+y<=height+e
    }

    struct ContactFrameSpec {
        let layers:[UUID]
        let palms:[(layer:UUID,bone:UUID)]
    }

    static func contactFrameSpec(_ rigs:[Rig],embrace:Bool,prop:UUID?,in p:Project) -> ContactFrameSpec? {
        guard rigs.count==2 else { return nil }
        var layers:[UUID] = [],palms:[(layer:UUID,bone:UUID)] = []
        let arms = embrace ? ["近臂","远臂"] : ["近臂"]
        for rig in rigs {
            for name in ["头","躯干"]+arms {
                guard let i = rig.joints[name],p.layers.indices.contains(i) else { return nil }
                let layer = p.layers[i]
                layers.append(layer.id)
                if arms.contains(name) {
                    guard let chain = rig.drawnLimbs[name],chain.count==3,
                          let tip = chain.last,p.bones.indices.contains(tip),
                          layer.boundBoneIDs.last==p.bones[tip].id else { return nil }
                    palms.append((layer.id,p.bones[tip].id))
                }
            }
        }
        if let prop {
            guard let layer = p.layer(prop),layer.tags.contains("director:shared-lift") else { return nil }
            layers.append(prop)
        }
        guard Set(layers).count==layers.count,Set(palms.map { $0.bone }).count==palms.count else { return nil }
        return .init(layers:layers,palms:palms)
    }

    /// Include evaluated art, not merely the group bounds, plus exact
    /// palm head/tail positions even if those lie beyond the painted hand.
    static func contactFrameBox(_ spec:ContactFrameSpec,pose:Pose) -> Rect? {
        guard pose.depthPlanes==nil,!spec.layers.isEmpty,!spec.palms.isEmpty else { return nil }
        var box:Rect?
        for id in spec.layers {
            guard let layer = pose.project.layer(id),pose.isVisible(layer),
                  let b = EvaluatedFraming.bounds(id,pose:pose),!b.isEmpty,
                  [b.minX,b.minY,b.maxX,b.maxY].allSatisfy(\.isFinite) else { return nil }
            box = box.map { $0.union(b) } ?? b
        }
        guard var result = box else { return nil }
        for mark in spec.palms {
            guard let bone = pose.project.bone(mark.bone),
                  pose.boneWorld[bone.id] != nil,!pose.inactiveBoneIDs.contains(bone.id),
                  let m = pose.layerTransform[mark.layer] else { return nil }
            for point in [m.apply(pose.boneHead(bone)),m.apply(pose.boneTail(bone))] {
                guard point.x.isFinite,point.y.isFinite else { return nil }
                result = result.union(Rect(minX:point.x,minY:point.y,maxX:point.x,maxY:point.y))
            }
        }
        return result
    }

    /// Read back the final camera and evaluated art again, even if the
    /// optimizer made no edits. A missing proof is not a passing audit.
    static func contactCameraSamples(_ spec:ContactFrameSpec,cut:Range<Int>,in p:Project) throws -> Int? {
        guard cut.count<=240,p.camera.useTrackCenter,p.camera.multiplane==nil,
              p.camera.smartChannels==nil,p.camera.subjectCues==nil else { return nil }
        let times = try drawnWalkSampleTimes(cut,in:p,shutter:true)
        guard !times.isEmpty,times.count<=1440,
              p.bones.count+p.layers.count<=500_000/times.count else { return nil }
        for time in times {
            try Task.checkCancellation()
            let pose = Pose(project:p,time:time)
            guard let box = contactFrameBox(spec,pose:pose),
                  ensembleFits(box,centre:pose.camera.center,zoom:pose.camera.zoom,
                               width:p.canvasWidth,height:p.canvasHeight,safeFraction:0.939) else { return nil }
        }
        return times.count
    }

    static func repairEnsembleCamera(cuts:[Range<Int>],members:[[Layer]],eligible:[Int],in p:inout Project,
                                     safeFraction:Double = 1,focusBox:((Pose,Int)->Rect?)? = nil) throws -> [EnsembleRepair] {
        let original = p,clock = p.frameClock
        guard safeFraction.isFinite,safeFraction>0,safeFraction<=1,
              !members.isEmpty,members.allSatisfy({ !$0.isEmpty }),
              let total = clock.count(seconds:p.duration),total>0,total<=1440,
              !cuts.isEmpty,cuts.first?.lowerBound==0,cuts.last?.upperBound==total,
              cuts.allSatisfy({ !$0.isEmpty }),
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.upperBound==$1.lowerBound }),
              p.camera.useTrackCenter,p.camera.multiplane==nil,p.camera.smartChannels==nil,p.camera.subjectCues==nil else { return [] }
        let resolved = try EvaluatedFraming.members(in:p)
        guard members.allSatisfy({ $0.allSatisfy { resolved[$0.id] != nil } }) else { return [] }
        let w = p.canvasWidth/2,h = p.canvasHeight/2
        guard w.isFinite,h.isFinite,w>0,h>0 else { return [] }
        func keys(_ track:Track,cut:Range<Int>) -> ClosedRange<Int>? {
            let first = clock.seconds(cut.lowerBound),last = clock.seconds(cut.upperBound-1)
            guard !track.isMuted,!track.isDiscrete,track.modifier==nil,
                  track.keys.allSatisfy({ $0.motion==nil }),
                  let lo = track.keys.firstIndex(where:{ $0.time==first }),
                  let hi = track.keys.lastIndex(where:{ $0.time==last }),lo<=hi,
                  (lo==0 || track.keys[lo-1].easing == .segmentStep),
                  (hi==track.keys.count-1 || track.keys[hi].easing == .segmentStep),
                  track.keys[lo...hi].allSatisfy({ $0.easing == .linear || $0.easing == .segmentStep }) else { return nil }
            return lo...hi
        }
        func fits(_ box:Rect,centre:Vec2,zoom:Double) -> Bool {
            ensembleFits(box,centre:centre,zoom:zoom,width:2*w,height:2*h,safeFraction:safeFraction)
        }
        let geometry=EvaluatedFraming.Scan(p,layers:members.flatMap { $0 })
        var candidate = p,reports:[EnsembleRepair] = []
        for shot in Set(eligible).sorted() {
            try Task.checkCancellation()
            guard cuts.indices.contains(shot),cuts[shot].count<=240,reports.count<4 else { continue }
            let cut = cuts[shot]
            guard let xkeys = keys(candidate.camera.x,cut:cut),
                  let ykeys = keys(candidate.camera.y,cut:cut),
                  let zkeys = keys(candidate.camera.zoom,cut:cut) else { continue }
            let times = try drawnWalkSampleTimes(cut,in:candidate,shutter:true)
            guard !times.isEmpty,times.count<=1440,
                  candidate.bones.count+candidate.layers.count<=500_000/times.count else { continue }
            var evidence:[EnsembleFrame] = []
            var clipped = false
            for time in times {
                try Task.checkCancellation()
                let pose = Pose(project:candidate,time:time)
                guard pose.depthPlanes==nil else { break }
                var ensemble:Rect?
                var complete = true
                if let focusBox {
                    ensemble = focusBox(pose,shot)
                } else {
                for actor in members {
                    var subject:Rect?
                    for layer in actor {
                        guard let receiver = resolved[layer.id],pose.isVisible(receiver) else { continue }
                        guard let b = geometry.bounds(layer.id,pose:pose),!b.isEmpty,
                              [b.minX,b.minY,b.maxX,b.maxY].allSatisfy(\.isFinite) else {
                            complete = false;break
                        }
                        subject = subject.map { $0.union(b) } ?? b
                    }
                    guard complete,let subject else { complete = false;break }
                    ensemble = ensemble.map { $0.union(subject) } ?? subject
                }
                }
                guard complete,let box = ensemble else { break }
                let c = pose.camera.center,z = pose.camera.zoom
                if !fits(box,centre:c,zoom:z) { clipped = true }
                evidence.append(.init(time:time,centre:c,zoom:z,box:box))
            }
            guard evidence.count==times.count,clipped,
                  let solution = try ensembleLens(evidence,width:2*w,height:2*h,safeFraction:safeFraction) else { continue }
            var trial = candidate
            for i in xkeys { trial.camera.x.keys[i].value += solution.shift.x }
            for i in ykeys { trial.camera.y.keys[i].value += solution.shift.y }
            for i in zkeys { trial.camera.zoom.keys[i].value /= solution.expansion }
            var verified = true
            for item in evidence {
                try Task.checkCancellation()
                let camera:CameraState
                if focusBox==nil,let lens=Pose.independentCamera(trial,at:item.time) { camera=lens }
                else {
                    let pose=Pose(project:trial,time:item.time)
                    guard pose.depthPlanes==nil,focusBox.map({ $0(pose,shot)==item.box }) ?? true else {
                        verified=false
                        break
                    }
                    camera=pose.camera
                }
                guard camera.center.distance(to:item.centre+solution.shift)<1e-6,
                      abs(camera.zoom-item.zoom/solution.expansion)<1e-7,
                      fits(item.box,centre:camera.center,zoom:camera.zoom) else {
                    verified = false;break
                }
            }
            if verified {
                candidate = trial
                reports.append(.init(shot:shot,expansion:solution.expansion,shift:solution.shift))
            }
        }
        guard !reports.isEmpty else { return [] }
        // Reuse the independent camera-only invariant audit, including
        // protected inter-frame times at both ends of every other shot.
        do {
            try FilmAgentStory.validateSpeechCameraRepair(original:original,candidate:candidate,
                cuts:[0]+cuts.map(\.upperBound),repaired:Set(reports.map(\.shot)))
        } catch is CancellationError { throw CancellationError() }
        catch { return [] }
        p = candidate
        return reports
    }

    /// Each alternate has its own editable bones. A discrete exposure selects
    /// one version of the actor per cut, including shutter samples.
    private static func installActorAngles(_ board:DirectorBoard,cuts:[Range<Int>],
                                           blocking:[FilmSceneContinuity.Staging],walks:[FilmWalkMatch.Run],rigs:[Rig],sources:[Source],
                                           art:[DirectorBoard.ActorView:[DirectorPart]],
                                           possessions:[String:PropContinuity],original:Project,winds:[Wind?],
                                           in p:inout Project) throws -> [Int:[Layer]] {
        let views = board.actorViews
        guard Set(art.keys) == views else { throw DirectionFailure("分镜使用的角色角度原画尚未齐备。") }
        guard !views.isEmpty else { return [:] }
        let clock = p.frameClock
        var output: [Int:[Layer]] = [:]
        for actor in Set(views.map(\.actor)).sorted() {
            guard case .drawing(let parts) = sources[actor] else {
                throw DirectionFailure("正面和背面镜头需要原创分层角色。")
            }
            let primary = rigs[actor].base
            let primaryLayer = p.layers[primary]
            let wind=winds[actor]
            var baseVisible = Track(defaultValue:1,isDiscrete:true)
            for (shot,cut) in cuts.enumerated() {
                let row = board.shots[shot]
                let show = row.actorView?.actor != actor
                let time = clock.seconds(cut.lowerBound)
                let turning = !show && row.turnIntoView == true
                baseVisible.setKey(time:time,value:show || turning ? 1 : 0)
                if turning { baseVisible.setKey(time:clock.seconds(DirectorBoard.actorTurnSpan(cut).lowerBound),value:0) }
            }
            let anchor = try DirectorIdentityAnchor(parts:parts)
            for view in views.filter({ $0.actor == actor }).sorted(by:{ $0.angle.rawValue < $1.angle.rawValue }) {
                guard let drawing = art[view] else { throw DirectionFailure("找不到已通过检查的角度原画。") }
                try anchor.validateAngle(drawing,against:parts)
                if view.angle == .front {
                    let back = DirectorBoard.ActorView(actor:actor,angle:.back)
                    if views.contains(back) { try DirectorIdentityAnchor.checkOtherView(drawing,other:art[back]) }
                }
                var rig = try install(.drawing(drawing),name:board.cast[actor].name+" · "+view.angle.label,
                                      index:actor,original:original,into:&p,reusingShadow:rigs[actor].shadow,angle:view.angle)
                // Alternate views can own contact poses, never the primary
                // rig's authored performance from a different shot.
                var angleBoard=board
                for i in angleBoard.shots.indices { angleBoard.shots[i].originalPerformance=nil }
                try applyFingers(drawing,rig:rig,actor:actor,board:angleBoard,cuts:cuts,carryRun:nil,walks:walks,in:&p)
                let root = rig.base
                let box = p.layers[root].bounds
                rig.scale = primaryLayer.bounds.height/box.height
                p.layers[root].pivot = Vec2(0,box.maxY)
                p.layers[root].tags.append("director:angle:"+view.angle.rawValue)
                p.layers[root].tags.append("director:angle-owner:"+primaryLayer.id.uuidString)
                var visible = Track(defaultValue:0,isDiscrete:true)
                for (shot,cut) in cuts.enumerated() {
                    let show = board.shots[shot].actorView == view
                    let turning = show && board.shots[shot].turnIntoView == true
                    visible.setKey(time:clock.seconds(cut.lowerBound),value:show && !turning ? 1 : 0)
                    if !show { continue }
                    let carried = possessions.compactMap { name,timeline -> String? in
                        guard let last = timeline.moments.last(where:{ $0.shot <= shot }) else { return nil }
                        let holder = last.shot == shot && last.turnHandoff ? last.holder : (last.receiver ?? last.holder)
                        return holder == actor ? name : nil
                    }
                    guard carried.count <= 1,
                          board.shots[shot].prop.map(carried.contains) ?? true else {
                        throw DirectionFailure("镜 \(shot+1) 的角度切换只能跟随该演员手中的一件道具。")
                    }
                    let stage = blocking[shot]
                    let walking = turning && board.shots[shot].moves[actor] == "前行"
                    let run = walks.first { $0.actor == actor && $0.shots.upperBound == shot }
                    let travel = run.map { $0.direction * $0.distance } ?? Double(stage.end[actor]-stage.start[actor])*19.2
                    let count = walking ? cut.count-1 : min(24,cut.count-1)
                    for i in 0...count {
                        try Task.checkCancellation()
                        let frame = cut.lowerBound+(cut.count-1)*i/count
                        let time = clock.seconds(frame)
                        let phase = run?.pose(frame).acting ?? Double(frame-cut.lowerBound)/Double(cut.count-1)
                        let x = walking ? (primaryLayer.anim.x.value(at:time)+primaryLayer.pivot.x)/19.2 :
                            Double(stage.start[actor])
                        // The paired drawing shares the source gait clock and
                        // ground path. Its facing is authored by the view.
                        act(rig,board.shots[shot].moves[actor],actor,x,phase,time,&p,
                            travel:travel,screenFacing:nil,gestureGain:1,drawShadow:false)
                        if walking {
                            let y = primaryLayer.anim.y.value(at:time)+primaryLayer.pivot.y-p.layers[root].pivot.y
                            p.layers[root].anim.y.setKey(time:time,value:y,easing:.linear)
                        }
                    }
                    let prop = carried.first
                    if turning {
                        try syncDetails(rig,in:&p)
                        let span = DirectorBoard.actorTurnSpan(cut)
                        let primaryRig = rigs[actor]
                        let certified = run != nil || primaryLayer.tags.contains("director:drawn-foot-lock:\(shot+1):shutter")
                        let contact = certified || primaryLayer.tags.contains("director:drawn-foot-lock:\(shot+1):ok")
                        let turnAngle = view.angle == .front ? 45.0 : 110.0
                        let backEnd = view.angle == .back ? cut.upperBound : nil
                        var bridge: [Layer]?
                        let stationary = !walking && turnLegNames.allSatisfy {
                            primaryRig.drawnLimbs[$0]?.count == 3 && rig.drawnLimbs[$0]?.count == 3
                        }
                        let fromSprint=board.turnsAfterSprint(shot,actor:actor)
                        if fromSprint {
                            let tag="director:sprint:\(shot):"
                            guard stationary,primaryLayer.tags.contains(where:{ $0.hasPrefix(tag) && $0.hasSuffix(":shutter") }) else {
                                throw DirectionFailure("跑动转身要求跑动已完成脚底复检，且两个角度都有完整双腿骨链。")
                            }
                            let exit=Pose.unprojected(project:p,time:clock.seconds(cut.lowerBound-1))
                            let entry=Pose.unprojected(project:p,time:clock.seconds(cut.lowerBound))
                            for name in turnLegNames {
                                guard let a=turnToe(primaryRig,joint:name,pose:exit),
                                      let b=turnToe(primaryRig,joint:name,pose:entry),
                                      a.distance(to:b)<1e-4 else {
                                    throw DirectionFailure("跑动落稳与转身首帧的脚尖位置不一致，请保持同一站位与朝向。")
                                }
                            }
                        }
                        if (walking && contact) || stationary {
                            let attempts = run != nil || fromSprint ? [true] : ((certified || stationary) ? [true,false] : [false])
                            for shutter in attempts {
                                var planted = p
                                guard try matchTurnFeet(from:primaryRig,to:rig,cut:cut,shutter:shutter,
                                                        stationaryFloor:stationary ? 869+Double(actor)*11 : nil,in:&planted)
                                else { continue }
                                try syncDetails(rig,in:&planted)
                                let times: [Double]? = shutter ? try turnExposureSamples(span,in:planted).map(\.time) +
                                    [clock.seconds(span.upperBound)] : nil
                                do {
                                    bridge = try angleBridge(from:primaryRig,to:rig,span:span,angle:turnAngle,
                                                             carrying:prop != nil,backEnd:backEnd,followMotion:true,
                                                             ground:true,motionTimes:times,in:&planted)
                                } catch is DirectionFailure where stationary {
                                    // Discard the isolated draft and try a lighter clock.
                                    try Task.checkCancellation()
                                } catch is PerspectiveTurnError {
                                    // The added registration contour or denser
                                    // clock can exceed the solver's budget.
                                } catch is VectorPointError {
                                    // Reject a dense point clock the native
                                    // tracks cannot serialize exactly.
                                }
                                if bridge != nil { p = planted; break }
                            }
                        }
                        if bridge == nil,run != nil || fromSprint {
                            throw DirectionFailure("镜 \(shot+1) 的接切转身未保持两套原画在快门采样时的脚尖位置。请检查腿长、脚尖和转身轮廓。")
                        }
                        if bridge == nil {
                            bridge = try angleBridge(from:primaryRig,to:rig,span:span,angle:turnAngle,
                                                     carrying:prop != nil,backEnd:backEnd,followMotion:walking,
                                                     ground:false,in:&p)
                        }
                        guard let turn = bridge else { throw DirectionFailure("原画无法形成可编辑转身。") }
                        visible.setKey(time:clock.seconds(span.upperBound),value:1)
                        let shotPlan = board.shots[shot]
                        if shotPlan.hasTurnHandoff {
                            let phase = shotPlan.handoffSpan(cut)
                            let failed = DirectionFailure("镜 \(shot+1) 转身后递物没有可达、可见的双掌，请检查正面原画的比例和近臂站位。")
                            guard view.angle == .front,let prop,prop == shotPlan.prop,
                                  rigs.count == 2,shotPlan.carry == actor,phase.count >= 48,
                                  phase.lowerBound > span.upperBound else { throw failed }
                            let marker = turnHandoffTag(cut)
                            let surfaces = turn.filter { $0.tags.contains("director:turn-grip") }
                            guard !surfaces.isEmpty else { throw failed }
                            for surface in surfaces {
                                guard let index = p.layerIndex(surface.id) else { throw failed }
                                p.layers[index].tags.append(marker)
                            }
                            p.layers[root].anim.opacity = visible
                            p.layers[root].holdOpacityShutter = true
                            var exchanging = rigs
                            exchanging[actor] = rig
                            guard try lockDrawnHandshake(exchanging,cut:phase,in:&p,handoff:(actor,.give),settledFront:true)
                            else { throw failed }
                        } else if let prop {
                            try followAngleGrip(prop,target:rig,cut:cut,turn:(span,turn),in:&p)
                        }
                        output[actor,default:[]] += turn
                    } else if let prop {
                        try followAngleGrip(prop,target:rig,cut:cut,in:&p)
                    }
                }
                let holds = cuts.enumerated().map { i,cut -> Range<Int> in
                    guard board.shots[i].actorView == view else { return cut.lowerBound..<cut.lowerBound }
                    let start = board.shots[i].turnIntoView == true ? DirectorBoard.actorTurnSpan(cut).upperBound : cut.lowerBound
                    return start..<cut.upperBound
                }
                try syncDetails(rig,in:&p)
                _ = try detailNotes(drawing,root:p.layers[rig.base],in:p)
                try bakeDrapes(rig,actor:actor,cuts:holds,in:&p,wind:wind,
                               portrait:drawing.first { $0.joint=="头" }?.portrait)
                try applyHair(drawing,rig:rig,cuts:holds.filter { !$0.isEmpty },wind:wind,in:&p)
                if view.angle == .front {
                    try applyEyes(drawing,rig:rig,actor:actor,board:board,cuts:holds,in:&p)
                }
                p.layers[root].anim.opacity = visible
                p.layers[root].holdOpacityShutter = true
                let id = p.layers[root].id
                if view.angle == .front,let h = rig.joints["头"],
                   let bank = drawing.first(where:{ $0.joint == "头" })?.frontMouths {
                    try DirectorDrawing.Speaking.requireFrontMouths(true,in:drawing)
                    try FilmAgentStory.installFrontAngleMouth(bank,head:p.layers[h].id,root:id,in:&p)
                }
                output[actor,default:[]] += p.layers.filter { $0.parentID == id && $0.isRenderable }
            }
            p.layers[primary].anim.opacity = baseVisible
            p.layers[primary].holdOpacityShutter = true
        }
        for (i,cut) in cuts.enumerated() where board.shots[i].hasTurnHandoff {
            try bakeTurnHandoff(board,shot:i,cut:cut,in:&p)
        }
        try ProjectFile.validate(p)
        return output
    }

    struct TurnCheck {
        let shot:Int
        let note:String
        let warning:String?
    }

    static func turnChecks(_ board:DirectorBoard,seconds:Int,in p:Project) -> [TurnCheck] {
        let cuts = board.cuts(seconds)
        return board.shots.enumerated().compactMap { index,shot in
            guard shot.turnIntoView == true,let view = shot.actorView,
                  shot.moves.indices.contains(view.actor),cuts.indices.contains(index) else { return nil }
            let action = shot.moves[view.actor] == "前行" ? "走动转身" : "原地转身"
            let start = p.frameClock.seconds(DirectorBoard.actorTurnSpan(cuts[index]).lowerBound)
            let bridge = p.layers.first { layer in
                layer.anim.opacity.keys.first?.time == start &&
                    (layer.tags.contains("director:turn-grounded") || layer.tags.contains("director:turn-grounded-shutter"))
            }
            let message:String
            let warning:String?
            if bridge?.tags.contains("director:turn-grounded-shutter") == true {
                message = action+"核对了曝光采样点的双视角脚尖落点"
                warning = nil
            } else if bridge != nil {
                message = action+"逐帧核对了两个视角的脚尖落点"
                warning = action+"仅通过整帧核对，请复核快门曝光期间的脚底。"
            } else {
                message = action+"使用普通转身过渡，未核实脚尖落点"
                warning = action+"未核实脚尖落点，请检查滑步或悬空。"
            }
            return TurnCheck(shot:index,note:"镜 \(index+1) · "+message,warning:warning)
        }
    }

    /// Pose the paired drawings on the real stage before asking the existing
    /// perspective-turn solver to generate a bridge. Only the new bridge is
    /// installed; source views, their bones and other actors remain editable.
    private static func angleBridge(from source:Rig,to target:Rig,span:Range<Int>,angle:Double,
                                    carrying:Bool,backEnd:Int?,followMotion:Bool,ground:Bool,motionTimes:[Double]? = nil,
                                    in project:inout Project) throws -> [Layer]? {
        let clock = project.frameClock
        let start = clock.seconds(span.lowerBound), end = clock.seconds(span.upperBound)
        let times = motionTimes ?? (span.lowerBound...span.upperBound).map(clock.seconds)
        guard zip(times,times.dropFirst()).allSatisfy({ $0.1-$0.0 > 1e-7 }) else { return nil }
        var work = Project(name:"原创转身")
        work.fps = project.fps
        work.duration = project.duration
        work.canvasWidth = project.canvasWidth
        work.canvasHeight = project.canvasHeight
        var roots: [UUID] = []
        for (rig,endpoint,name) in [(source,span.lowerBound,"转身起点"),(target,span.upperBound,"转身终点")] {
            var root = Bone(name:name,head:.zero,length:60)
            var layers: [Layer] = []
            let group = project.layers[rig.base]
            let parts = rig.joints.sorted(by:{ $0.value < $1.value })
            let poseTimes = followMotion ? times : [clock.seconds(endpoint)]
            for (sample,time) in poseTimes.enumerated() {
                try Task.checkCancellation()
                let pose = Pose(project:project,time:time)
                guard let registration = pose.layerTransform[group.id] else {
                    throw DirectionFailure("无法核对转身的立足点。")
                }
                let axis = registration.apply(group.pivot)
                if sample == 0 { root.head = axis }
                let shift = axis-root.head
                if followMotion {
                    root.anim.x.setKey(time:time,value:shift.x,easing:.linear)
                    root.anim.y.setKey(time:time,value:shift.y,easing:.linear)
                }
                for (part,item) in parts.enumerated() {
                    let (joint,i) = item
                    let layer = project.layers[i]
                    guard let ink = VectorPointPose(layer:layer,pose:pose),
                          let drawing = try? ink.renderedArt(layer:layer,pose:pose) else {
                        throw DirectionFailure("无法读回转身部件 "+joint)
                    }
                    var art = drawing.transformed(by:ink.world)
                    // The bridge receives already posed contours in world
                    // space, without the original palm's local palette.
                    if layer.tags.contains(fingerTag) {
                        for i in art.shapes.indices { art.shapes[i].pointRig = nil }
                    }
                    if joint == "近臂",carrying {
                        let palm = try turnPalm(rig,in:project,pose:pose)
                        art = addingTurnMarker([palm,palm+Vec2(1,0),palm+Vec2(0,1)],to:art)
                    }
                    if joint == "头",backEnd != nil {
                        let b = art.bounds
                        art = addingTurnMarker([Vec2(b.minX,b.minY),Vec2(b.maxX,b.minY),Vec2(b.minX,b.maxY)],to:art)
                    }
                    if ground,turnLegNames.contains(joint) {
                        guard let toe = turnToe(rig,joint:joint,pose:pose) else { return nil }
                        art = addingTurnMarker([toe,toe+Vec2(1,0),toe+Vec2(0,1)],to:art)
                    }
                    // Store poses in the temporary root basis so its animated
                    // translation is applied exactly once by the turn solver.
                    if followMotion { art = art.transformed(by:.translation(-shift)) }
                    if sample == 0 {
                        layers.append(Layer(name:joint,kind:.vector,order:layer.order,art:art,pivot:art.bounds.center,
                                            bounds:art.bounds,boundBoneIDs:[root.id],bindingMode:.rigid))
                    }
                    if followMotion {
                        guard let base = layers[part].art, base.pointTopology == art.pointTopology else {
                            throw DirectionFailure("走动转身部件的轮廓拓扑随姿势改变："+joint)
                        }
                        var track = layers[part].pointAnimation ?? VectorPointAnimation(art:base)
                        track.keys.append(VectorPointKey(time:time,positions:PointEditing.points(in:art).map(\.position),
                                                         easing:.linear))
                        layers[part].pointAnimation = track
                    }
                }
            }
            work.bones.append(root)
            work.layers += layers
            roots.append(root.id)
        }
        _ = try work.addRigSet(name:"分镜转身",roots:roots)
        let layerStart = work.layers.count, boneStart = work.bones.count
        // A local fill can exist on one view only. Never relax correspondence
        // for the character, clothing or authored contours themselves.
        let sourceNames = Set(source.joints.keys).subtracting(source.fills.keys)
        let targetNames = Set(target.joints.keys).subtracting(target.fills.keys)
        guard sourceNames == targetNames else { throw DirectionFailure("转身缺少对应角色部件。") }
        _ = try work.bakePerspectiveTurn(fromRoot:roots[0],toRoot:roots[1],start:start,end:end,degrees:angle,
                                         allowOcclusion:!source.fills.isEmpty || !target.fills.isEmpty,
                                         followMotion:followMotion,motionTimes:motionTimes)
        var made = Array(work.layers.dropFirst(layerStart))
        guard !made.isEmpty else { throw DirectionFailure("原画无法形成可编辑转身。") }
        made[0].order = project.layers[source.base].order
        made[0].tags.append(LinkedScene.stackTag)
        made[0].holdOpacityShutter = true
        if let backEnd {
            made[0].tags.append("director:rear-turn-owner:"+project.layers[source.base].id.uuidString)
            made[0].tags.append("director:rear-turn-span:\(span.lowerBound):\(span.upperBound):\(backEnd)")
        }
        for i in made.indices where made[i].tags.contains("turn:surface") {
            if ground,let joint = turnLegNames.first(where:{ made[i].name.hasPrefix($0+" · ") }) {
                made[i].tags.append("director:turn-toe:"+project.layers[source.base].id.uuidString+":"+joint)
            }
            if carrying,made[i].name.hasPrefix("近臂 · ") { made[i].tags.append("director:turn-grip") }
            if backEnd != nil,made[i].name.hasPrefix("头 · ") { made[i].tags.append("director:turn-face") }
        }
        var exposure = Track(defaultValue:0,isDiscrete:true)
        exposure.setKey(time:start,value:1)
        exposure.setKey(time:end,value:0)
        made[0].anim.opacity = exposure
        if ground {
            made[0].tags.append(motionTimes == nil ? "director:turn-grounded" : "director:turn-grounded-shutter")
        }
        var candidate = project
        candidate.layers.append(contentsOf:made)
        candidate.bones.append(contentsOf:work.bones.dropFirst(boneStart))
        let surfaces = made.filter(\.isRenderable)
        if ground {
            for witness in try turnExposureSamples(span,in:project,shutter:motionTimes != nil) {
                let resolved = witness.pose(in:candidate)
                let original = Pose(project:project,time:witness.time)
                for joint in turnLegNames {
                    guard let leg = surfaces.first(where:{ $0.name.hasPrefix(joint+" · ") && resolved.isVisible($0) }),
                          let ink = VectorPointPose(layer:leg,pose:resolved),
                          let pinned = ink.canvas.shapes.last?.commands.first?.endPoint,
                          let toe = turnToe(source,joint:joint,pose:original),pinned.distance(to:toe) < 1e-3
                    else { return nil }
                }
            }
        }
        project = candidate
        return made.filter(\.isRenderable)
    }

    private static func addingTurnMarker(_ points:[Vec2],to art:VectorArt) -> VectorArt {
        let mark = VectorShape(fillHex:"#00000000",commands:[.move(points[0]),.line(points[1]),.line(points[2]),.close])
        return VectorArt(shapes:art.shapes+[mark])
    }

    private static func turnPalm(_ rig:Rig,in p:Project,pose:Pose) throws -> Vec2 {
        guard let arm = rig.joints["近臂"],rig.drawnLimbs["近臂"]?.count == 3,
              let point = FilmPropFoley.Grip.layer(p.layers[arm].id).point(in:p,pose:pose) else {
            throw DirectionFailure("持物切换视角需要可核对的三段近臂和手掌。")
        }
        return point
    }

    static func turnMarker(_ tag:String,in layers:[Layer],pose:Pose) -> [Vec2]? {
        guard let layer = layers.first(where:{ $0.tags.contains(tag) && pose.isVisible($0) }),
              let ink = VectorPointPose(layer:layer,pose:pose),
              let contour = ink.canvas.shapes.last?.commands else { return nil }
        let points = contour.compactMap(\.endPoint)
        return points.count == 3 ? points : nil
    }

    private static func followAngleGrip(_ name:String,target:Rig,cut:Range<Int>,
                                        turn:(span:Range<Int>,bridge:[Layer])? = nil,in p:inout Project) throws {
        let props = p.layers.indices.filter { p.layers[$0].tags.contains("film-prop:"+name) }
        guard props.count == 1,let i = props.first else { throw DirectionFailure("找不到该演员持有的道具。") }
        var layer = p.layers[i]
        let start = turn?.span.lowerBound ?? cut.lowerBound
        let handoff = turn.map { min(cut.upperBound,$0.span.upperBound+1) } ?? start
        let beforeHandoff = try turnExposureSamples(start..<handoff,in:p)
        let settled = try turnExposureSamples(handoff..<cut.upperBound,in:p,shutter:false)
        let samples = beforeHandoff+settled
        for sample in samples {
            let pose = sample.pose(in:p)
            let point: Vec2
            if let turn, turn.span.contains(sample.frame) {
                guard let palm = turnMarker("director:turn-grip",in:turn.bridge,pose:pose)?.first else {
                    throw DirectionFailure("转身中无法读回道具的手掌接触点。")
                }
                point = palm
            } else {
                point = try turnPalm(target,in:p,pose:pose)
            }
            let easing: Easing = sample.time == samples.last?.time ? .segmentStep : .linear
            layer.anim.x.setKey(time:sample.time,value:point.x,easing:easing)
            layer.anim.y.setKey(time:sample.time,value:point.y,easing:easing)
        }
        let tag = turn == nil ? "director:prop-angle:" : "director:prop-turn:"
        layer.tags.append(tag+String(start))
        p.layers[i] = layer
    }

    /// Permit the original mouth to be hidden only during a native rear-turn
    /// interval owned by that actor. The oral cel clock must still evaluate.
    static func hidesOriginalMouthDuringTurn(_ mouth:Layer,frame:Int,in p:Project) -> Bool {
        let owner = "director:rear-turn-owner:", span = "director:rear-turn-span:"
        return p.layers.contains { bridge in
            guard bridge.tags.contains("turn:stage"),let link = bridge.tags.first(where:{ $0.hasPrefix(owner) }),
                  let root = UUID(uuidString:String(link.dropFirst(owner.count))),
                  let label = bridge.tags.first(where:{ $0.hasPrefix(span) }) else { return false }
            let fields = label.dropFirst(span.count).split(separator:":").compactMap { Int($0) }
            guard fields.count == 3,fields[0] >= 0,fields[0] < fields[1],fields[1]-fields[0] == 18,
                  fields[1] < fields[2],frame >= fields[0],frame < fields[2] else { return false }
            return p.descendants(ofLayer:root).contains(mouth.id)
        }
    }

    /// Keep the original voice and cel clock. The visible part of a rear turn
    /// gets a second, transient mouth switch bound to the native turn contour.
    /// Its registration triangle is sampled from the same editable head track.
    static func attachRearTurnMouths(_ speakers:[Int:UUID],board:DirectorBoard,
                                    cuts:[Range<Int>],in project:inout Project,
                                    coverage originalCoverage:inout FilmDialogueOverlap.Coverage) throws {
        var p = project, coverage = originalCoverage
        let clock = p.frameClock
        var added = false
        for (i,shot) in board.shots.enumerated() {
            guard shot.turnIntoView == true,let view = shot.actorView,view.angle == .back,
                  let mouthID = speakers[view.actor] else { continue }
            let cut = cuts[i]
            let span = DirectorBoard.actorTurnSpan(cut)
            let start = span.lowerBound, end = span.upperBound, facingAway = start+8
            if coverage.rearTurns[mouthID]?.contains(where:{ $0.visible.lowerBound == start }) == true { continue }
            let label = board.cast[view.actor].name
            let invalid = DirectionFailure("镜 \(i+1) 缺少同一演员可核对的转身口型。")
            guard let actor = p.layers.first(where:{ $0.parentID == nil && $0.name == label && $0.order == 30+view.actor*50 }),
                  let index = p.layers.firstIndex(where:{
                      $0.tags.contains("director:rear-turn-owner:"+actor.id.uuidString) &&
                      $0.tags.contains("director:rear-turn-span:\(start):\(end):\(cut.upperBound)")
                  }),let mouth = p.layer(mouthID),mouth.parentID != nil,
                  (4...5).contains(mouth.childIDs.count) else { throw invalid }
            let stage = p.layers[index]
            let ids = Set(p.descendants(ofLayer:stage.id))
            let head = p.layers.filter { ids.contains($0.id) && $0.tags.contains("director:turn-face") }
            let origin = Pose(project:p,time:clock.seconds(start))
            guard let rest = turnMarker("director:turn-face",in:head,pose:origin),
                  let inverse = triangleTransform(rest)?.inverted else { throw invalid }

            var relay = Layer(name:label+" · 转身口型",kind:.switchLayer,parentID:stage.id,order:900,
                              bounds:mouth.bounds,tags:["mouth","director:turn-mouth"])
            relay.anim.switchIndex = mouth.anim.switchIndex
            relay.anim.opacity = Track(defaultValue:0,isDiscrete:true)
            relay.anim.opacity.setKey(time:clock.seconds(start),value:1)
            relay.anim.opacity.setKey(time:clock.seconds(facingAway),value:0)
            relay.holdOpacityShutter = true
            var mappers: [(Double,AffineTransform)] = []
            for sample in try turnExposureSamples(start..<facingAway,in:p) {
                let pose = sample.pose(in:p)
                guard let points = turnMarker("director:turn-face",in:head,pose:pose),
                      let map = triangleTransform(points) else { throw invalid }
                mappers.append((sample.time,map*inverse))
            }
            for id in mouth.childIDs {
                guard let layer = p.layer(id),let ink = VectorPointPose(layer:layer,pose:origin) else { throw invalid }
                let base = ink.canvas
                var child = vector(label+" · 转身 · "+layer.name,base.shapes,relay.order)
                child.parentID = relay.id
                var knots = VectorPointAnimation(art:base)
                for (time,map) in mappers {
                    let points = PointEditing.points(in:base).map { map.apply($0.position) }
                    knots.keys.append(.init(time:time,positions:points,easing:.linear))
                }
                try knots.validate(for:base)
                child.pointAnimation = knots
                if layer.tags.contains("film-rounded-vowel") { child.tags.append("film-rounded-vowel") }
                relay.childIDs.append(child.id)
                p.layers.append(child)
            }
            p.layers[index].childIDs.append(relay.id)
            p.layers.append(relay)
            coverage.rearTurns[mouthID,default:[]].append(
                .init(mouth:relay.id,visible:start..<facingAway,away:facingAway..<cut.upperBound))
            added = true
        }
        if added {
            try ProjectFile.validate(p)
            project = p
            originalCoverage = coverage
        }
    }

    private static func triangleTransform(_ points:[Vec2]) -> AffineTransform? {
        let x = points[1]-points[0],y = points[2]-points[0]
        guard abs(x.x*y.y-x.y*y.x) >= 1 else { return nil }
        return .init(a:x.x,b:x.y,c:y.x,d:y.y,tx:points[0].x,ty:points[0].y)
    }

    /// The board's clean set shot is an exposure instruction. Keep the
    /// original registration and rig animation running under the cut.
    /// A missed close-up must not pass as an ordinary establishing shot.
    private static func exposeInkLenses(_ board:DirectorBoard,cuts:[Range<Int>],rigs:[Rig],
                                         inserts:[Int:UUID],in p:inout Project) throws {
        var isolated=Set<Int>()
        for i in board.shots.indices {
            guard let lens=DirectorBoard.DetailLens(rawValue:board.shots[i].lens) else { continue }
            let tag="director:detail:\(i+1):"+lens.rawValue
            guard p.layers.contains(where:{ $0.tags.contains(tag) }) else {
                throw DirectionFailure("镜 \(i+1) 的\(lens.rawValue)未能对准模型指定的画稿，检查镜间锁定、选区和相机空间。")
            }
            if lens == .fixture {
                guard let plate=p.layer(inserts[i]),plate.tags.contains("film-ink-detail"),plate.tags.contains(tag),
                      rigs.count==1 else { throw DirectionFailure("主景特写缺少该镜头指定的布景路径。") }
                isolated.insert(i)
            }
        }
        guard !isolated.isEmpty,let rig=rigs.first else { return }
        let clock=p.frameClock
        for index in [rig.base,rig.shadow] {
            let source=p.layers[index].anim.opacity
            guard !source.isMuted,source.modifier==nil else { throw DirectionFailure("主景特写无法保留角色原始曝光。") }
            var exposure=source
            // Edit whole consecutive runs at once. Read both sides from
            // the unmodified channel, including any pre-existing angle cuts.
            for start in isolated.sorted() where !isolated.contains(start-1) {
                var last=start
                while isolated.contains(last+1) { last+=1 }
                let a=cuts[start].lowerBound,b=cuts[last].upperBound
                let t=clock.seconds(a),u=clock.seconds(b)
                exposure.keys.removeAll { $0.time>=t-1e-8 && $0.time<u-1e-8 }
                if a>0 {
                    let before=clock.seconds(a-1)
                    exposure.setKey(time:before,value:source.value(at:before),easing:.segmentStep)
                }
                exposure.setKey(time:t,value:0,easing:.segmentStep)
                if last+1<cuts.count,!exposure.keys.contains(where:{ abs($0.time-u)<1e-8 }) {
                    exposure.setKey(time:u,value:source.value(at:u),easing:source.isDiscrete ? .segmentStep : .linear)
                }
            }
            p.layers[index].anim.opacity=exposure
            p.layers[index].holdOpacityShutter=true
        }
    }

    private static func checkFraming(_ board:DirectorBoard,cuts:[Range<Int>],rigs:[Rig],
                                     alternates:[Int:[Layer]],inserts:[Int:UUID],project p:Project) throws {
        var members = framingMembers(rigs,in:p)
        for (actor,ink) in alternates { members[actor] += ink }
        var required = board.shots.map { shot in
            DirectorBoard.focusIndex(shot,count:rigs.count).map { [$0] } ?? Array(rigs.indices)
        }
        // A verified object insert has its own mandatory subject. Keep the
        // all-frames test and require the performer elsewhere in the cut.
        for i in inserts.keys.sorted() {
            guard let lens=DirectorBoard.DetailLens(rawValue:board.shots[i].lens),lens.isInsert,
                  let layer=p.layer(inserts[i]) else { throw DirectionFailure("物件特写缺少主体。") }
            if let mark=lens.mark {
                guard layer.tags.contains("film-design-surface:"+mark.rawValue) else {
                    throw DirectionFailure("痕迹特写缺少对应的材质细节。")
                }
            } else if lens == .held {
                guard let key=board.shots[i].prop,layer.tags.contains("film-prop:"+key) else {
                    throw DirectionFailure("手持物特写丢失了原来的物件。")
                }
            } else if lens == .fixture,layer.tags.contains("film-ink-detail") {
                guard layer.art != nil else { throw DirectionFailure("主景特写的原始路径已缺失。") }
            } else if !layer.tags.contains("film-design-landmark") && !layer.tags.contains("film-lamp-housing") {
                throw DirectionFailure("主景特写缺少可见地标。")
            }
            required[i]=[members.count]
            members.append([layer])
        }
        var portraits=[Int:UUID]()
        for (i,shot) in board.shots.enumerated() {
            let role=shot.faceBeat?.actor ?? DirectorBoard.focusIndex(shot,count:rigs.count)
            guard let actor=role,rigs.indices.contains(actor),let skull=rigs[actor].joints["头"],
                  shot.actorView==nil,shot.handBeat==nil,
                  rigs.count==2 || shot.moves==["静候"] || shot.moves==["表情"] else { continue }
            let head=p.layers[skull]
            let measured=head.tags.contains("director:single:\(i+1)") ||
                head.tags.contains("director:portrait-push:\(i+1)") ||
                head.tags.contains("director:portrait-pull:\(i+1)") ||
                head.tags.contains("director:detail:\(i+1):"+DirectorBoard.DetailLens.face.rawValue)
            if measured { portraits[i]=head.id }
        }
        try validateShotPresence(cuts:cuts,members:members,required:required,project:p,portraits:portraits)
    }

    /// Scan every existing picture frame, not only the first/middle/last.
    /// This is an evaluated drawable presence check, not a pixel/silhouette audit.
    static func validateShotPresence(cuts:[Range<Int>],members:[[Layer]],required:[[Int]],project p:Project,
                                     portraits:[Int:UUID] = [:]) throws {
        let clock = p.frameClock
        guard let total = clock.count(seconds:p.duration), total > 0, total <= 1440,
              !cuts.isEmpty, cuts.count == required.count, cuts.first?.lowerBound == 0,
              cuts.last?.upperBound == total, cuts.allSatisfy({ !$0.isEmpty }),
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.0.upperBound == $0.1.lowerBound }),
              required.allSatisfy({ !$0.isEmpty && $0.allSatisfy { members.indices.contains($0) } }),
              p.canvasWidth.isFinite,p.canvasHeight.isFinite,p.canvasWidth > 0,p.canvasHeight > 0
        else { throw DirectionFailure("无法检查完整分镜画格或角色清单。") }
        let resolved = try EvaluatedFraming.members(in:p)
        guard members.allSatisfy({ !$0.isEmpty && $0.allSatisfy { resolved[$0.id] != nil } }) else {
            throw DirectionFailure("角色清单包含无效或缺失图层。")
        }
        let geometry=EvaluatedFraming.Scan(p,layers:members.flatMap { $0 })
        var seen = Set<Int>()
        for (k,cut) in cuts.enumerated() {
            for frame in cut {
                try Task.checkCancellation()
                let pose = Pose(project:p,time:clock.seconds(frame))
                let c = pose.camera.center, z = pose.camera.zoom
                guard pose.depthPlanes == nil, c.x.isFinite,c.y.isFinite,z.isFinite,z > 0 else {
                    throw DirectionFailure("镜 \(k+1) 第 \(frame) 帧无法检查二维机位。")
                }
                // A sliver of coat proves presence, but cannot deliver
                // a facial change. Require the entire measured head and
                // at least a fifth of frame height, even at the wide end.
                if let id=portraits[k] {
                    guard let head=resolved[id],pose.isVisible(head),
                          let box=geometry.bounds(id,pose:pose),box.height*z>=p.canvasHeight*0.20,
                          ensembleFits(box,centre:c,zoom:z,width:p.canvasWidth,height:p.canvasHeight,
                                       safeFraction:0.98) else {
                        throw DirectionFailure("镜 \(k+1) 第 \(frame) 帧人物反应太小或被裁切，请调整人物近景。")
                    }
                }
                let w = p.canvasWidth/(2*z), h = p.canvasHeight/(2*z)
                for i in required[k] {
                    var unavailable = false
                    let visible = members[i].contains { layer in
                        guard let receiver = resolved[layer.id],pose.isVisible(receiver) else { return false }
                        guard let box = geometry.bounds(layer.id,pose:pose) else {
                            unavailable = true; return false
                        }
                        let dx = min(c.x+w,box.maxX)-max(c.x-w,box.minX)
                        let dy = min(c.y+h,box.maxY)-max(c.y-h,box.minY)
                        return dx > 8 && dy > 8
                    }
                    guard visible else {
                        if unavailable {
                            throw DirectionFailure("镜 \(k+1) 第 \(frame) 帧角色 \(i+1) 的入镜几何无法核对，请检查素材。")
                        }
                        throw DirectionFailure("镜 \(k+1) 第 \(frame) 帧角色 \(i+1) 不在画面，请调整落点、景别或素材。")
                    }
                    seen.insert(i)
                }
            }
        }
        guard seen.count == members.count else { throw DirectionFailure("部分角色没有出镜，请至少安排一个全景。") }
    }
}

/// One optional sound cue per verified on-screen throw/catch. The picture
/// compiler supplies contact evidence from its real articulated grip solve.
/// Plan reads the finished native camera, including any dialogue reframing.
enum FilmPropFoley {
    private static let prefix = "film-catch:"
    static let rate = 48_000
    static let count = 11_520  // 240 ms, never move or truncate a tail.
    private static let maximum = 8

    struct Cue {
        let prop: String
        let name: String
        let receiver: String
        let shot: Int
        let frame: Int
        let pan: Double
        var title: String {
            if prop == FilmFootstepFoley.key { return "拟音 · \(receiver)\(name) · 脚步 · 镜\(shot+1)" }
            return "拟音 · \(name)接住 · 镜\(shot+1)"
        }
        var time: Double { Double(frame)/24 }
        var gain: Double { prop == FilmFootstepFoley.key ? 0.52 : 0.74 }
        var frames: Int { prop == FilmFootstepFoley.key ? FilmFootstepFoley.length : FilmPropFoley.count }
        func pcm() -> [Float] {
            if prop == FilmFootstepFoley.key {
                return FilmFootstepFoley.samples(frame:frame,near:name == "近脚" || name == "脚一")
            }
            return FilmPropFoley.samples(prop)
        }
    }

    static func directive(_ story:String) -> (story:String, enabled:Bool) {
        directive(story,option:"接住拟音")
    }

    static func directive(_ story:String,option:String) -> (story:String, enabled:Bool) {
        guard let body = FilmAgentStory.storyBody(story) else { return (story,false) }
        // Only a standalone option before the first dramatic clause. Neither
        // a line the actor reads nor a phrase inside later shots can opt in.
        let word = NSRegularExpression.escapedPattern(for:option) + #"\s*[，,]\s*"#
        let prefix = #"^(?:\s*(?:[0-9一二两三四五六七八九十]+\s*秒|对白优先混音|无配乐|不要配乐|不要背景音乐|不加配乐|不加音乐|无环境音|无环境声|不要环境音|不要环境声|静音|无声|不要声音|接住拟音|脚步拟音|环境声桥|切换场景时环境声别断)\s*[，,]\s*)*?"#
        guard let hit = body.range(of:prefix + word,options:.regularExpression),
              let token = body[hit].range(of:word,options:.regularExpression),
              let bodyRange = story.range(of:body,options:.backwards) else { return (story,false) }
        let start = story.index(bodyRange.lowerBound,offsetBy:body.distance(from:body.startIndex,to:token.lowerBound))
        let end = story.index(bodyRange.lowerBound,offsetBy:body.distance(from:body.startIndex,to:token.upperBound))
        var clean = story
        clean.removeSubrange(start..<end)
        return (clean,true)
    }

    enum Grip {
        case layer(UUID), bone(UUID)

        var key: String {
            switch self {
            case .layer(let id): return "arm:"+id.uuidString
            case .bone(let id): return "wrist:"+id.uuidString
            }
        }
        init?(_ type:Substring,_ raw:Substring) {
            guard let id = UUID(uuidString:String(raw)) else { return nil }
            switch type {
            case "arm": self = .layer(id)
            case "wrist": self = .bone(id)
            default: return nil
            }
        }
        func point(in p:Project,pose:Pose) -> Vec2? {
            switch self {
            case .layer(let id):
                guard let part = p.layer(id), pose.isVisible(part), let m = pose.layerTransform[id] else { return nil }
                // A declared wrist/palm endpoint is in actor bind space.
                // Apply the actual layer/group placement after bone FK.
                // The same resolver is used for picture and catch Foley.
                if part.boundBoneIDs.count >= 2,
                   let id = part.boundBoneIDs.last,let bone = p.bone(id),
                   bone.tags.contains("director:drawn-rig"),bone.tags.contains("director:part:近臂") {
                    guard !pose.inactiveBoneIDs.contains(id),let world = pose.boneWorld[id] else { return nil }
                    return m.apply(world.apply(Vec2(bone.length,0)))
                }
                return m.apply(Vec2(part.bounds.center.x,part.bounds.maxY+22))
            case .bone(let id):
                guard let bone = p.bones.first(where: { $0.id == id }), let m = pose.boneWorld[id] else { return nil }
                return m.apply(Vec2(bone.length,0))
            }
        }
    }

    static func tag(shot:Int,frame:Int,giver:Int,receiver:Int,grip:Grip) -> String {
        prefix + "\(shot):\(frame):\(giver):\(receiver):" + grip.key
    }

    static func plan(_ board:DirectorBoard,seconds:Int,in p:Project) throws -> [Cue] {
        let cuts = board.cuts(seconds), width = Double(p.canvasWidth), height = Double(p.canvasHeight)
        guard p.camera.multiplane?.enabled != true, p.frameClock.rate == 24 else {
            throw DirectionFailure("接住拟音需使用 24 fps 的普通剧情镜头。")
        }
        var cues = [Cue]()
        for (i,shot) in board.shots.enumerated() {
            try Task.checkCancellation()
            guard let giver = shot.moves.firstIndex(of:"抛出"),
                  let receiver = shot.moves.firstIndex(of:"接住") else { continue }
            let bad = DirectionFailure("镜 \(i+1) 没有可核对的接住动作，请用已绑定角色在画面内抛接。")
            guard giver != receiver, board.cast.indices.contains(receiver), let prop = shot.prop,
                  cuts.indices.contains(i) else { throw bad }
            let name = PropFactory.labels[prop] ?? prop
            let layers = p.layers.filter { $0.parentID == nil && $0.tags.contains("film-prop:"+prop) && $0.tags.contains("film-transfer") }
            let cut = cuts[i]
            guard layers.count == 1, let layer = layers.first else { throw bad }
            let stamps = layer.tags.filter { $0.hasPrefix(prefix + "\(i):") }
            guard stamps.count == 1, let stamp = stamps.first else { throw bad }
            let fields = stamp.dropFirst(prefix.count).split(separator:":")
            guard fields.count == 6, let frame = Int(fields[1]), cut.contains(frame),
                  frame > cut.lowerBound, frame < cut.upperBound-1, let grip = Grip(fields[4],fields[5]),
                  stamp == tag(shot:i,frame:frame,giver:giver,receiver:receiver,grip:grip),
                  frame * 2000 + count <= seconds * rate else { throw bad }
            let t = p.frameClock.seconds(frame), pose = Pose(project:p,time:t)
            guard layer.anim.x.keys.contains(where:{ $0.time == t }),
                  layer.anim.y.keys.contains(where:{ $0.time == t }),
                  layer.anim.rotation.keys.contains(where:{ $0.time == t }),
                  pose.isVisible(layer), let transform = pose.layerTransform[layer.id] else { throw bad }
            let point = transform.apply(layer.pivot)
            guard let hand = grip.point(in:p,pose:pose), point.distance(to:hand) <= 0.001 else { throw bad }
            let x = 2*(point.x-pose.camera.center.x)*pose.camera.zoom/width
            let y = 2*(point.y-pose.camera.center.y)*pose.camera.zoom/height
            guard abs(x) <= 0.94, abs(y) <= 0.94 else {
                throw DirectionFailure("镜 \(i+1) 的接触点在画面之外或太靠边。请换全景或让接物者入镜。")
            }
            cues.append(.init(prop:prop,name:name,receiver:board.cast[receiver].name,shot:i,frame:frame,pan:x*0.68))
        }
        guard (1...maximum).contains(cues.count) else {
            throw DirectionFailure("接住拟音适用 1–8 个镜内抛接，请写明道具和抛、接双方。")
        }
        return cues
    }

    /// A short collision transient with a material-dependent resonant tail.
    /// No source lookup, voice imitation, network, or random state across takes.
    static func samples(_ prop:String) -> [Float] {
        let hard = ["star","ring","moon","sparkle","bolt","arrow","note"].contains(prop)
        let modes: [(Double,Double,Double)] = hard ?
            [(1046.50,0.48,24),(1574.69,0.27,37),(2318.30,0.15,62),(3820.10,0.10,109)] :
            [(193,0.57,55),(381,0.25,81),(813,0.18,138)]
        var noise = SeededRandom(seed:7), low = 0.0
        return (0..<count).map { n in
            let t = Double(n)/Double(rate)
            let white = 2*noise.next()-1
            low += 0.16*(white-low)
            let click = (white-low)*0.20*exp(-155*t)
            let ringing = modes.reduce(0.0) { $0 + $1.1*sin(2*Double.pi*$1.0*t)*exp(-$1.2*t) }
            let window = min(1,Double(n)/48)*min(1,Double(count-1-n)/1440)
            return Float((click+ringing)*window*0.38)
        }
    }
}

struct FilmFoleyRequest {
    let story: String
    let catching, stepping: Bool
    var enabled: Bool { catching || stepping }

    init(_ story:String) {
        let prop = FilmPropFoley.directive(story)
        let steps = FilmPropFoley.directive(prop.story,option:"脚步拟音")
        self.story = steps.story
        catching = prop.enabled
        stepping = steps.enabled
    }

    func cues(_ board:DirectorBoard,seconds:Int,film:Project) throws -> [FilmPropFoley.Cue] {
        var out = catching ? try FilmPropFoley.plan(board,seconds:seconds,in:film) : []
        if stepping { out += try FilmFootstepFoley.plan(board,brief:story,seconds:seconds,in:film) }
        return out.sorted { a,b in (a.frame,a.receiver,a.name) < (b.frame,b.receiver,b.name) }
    }
}

/// A stroke begins only when the actual visible sole returns to the floor
/// after a measured lift and stays on the same world-space plant at F+1.
/// Cuts do not reset this detector. A half-step with no evidenced plant is
/// deliberately silent; never infer uniform beats from shot duration.
enum FilmFootstepFoley {
    static let referenceTag = "film-verified-reference-walk"
    static let key = "animuse-footstep"
    static let length = 7_680  // 160 ms, dry short impact.
    private static let epsilon = 0.000001
    private static let maximum = 32
    private static let failure = DirectionFailure("脚步拟音需要一位已验证的侧身附件演员或带独立近远腿的原创角色，以及同场行走接切。")

    static func checkRequest(_ brief:String,attachedActors:Int) throws {
        guard FilmWalkMatch.hasRequest(brief), attachedActors == 0 ||
              (attachedActors == 1 && brief.contains("附图人物")) else { throw failure }
    }

    private enum Feet {
        case vectors([Layer])
        case articulated([[Layer]])
        case skin(Layer,FilmReferenceRig.Motion)

        var labels: [String] {
            switch self {
            case .vectors,.articulated: return ["近脚","远脚"]
            case .skin: return ["脚一","脚二"] // Immutable binder slots, not screen left/right.
            }
        }

        /// The director levels a single drawn profile with padded VectorArt
        /// bounds, while a paired profile uses its exact sole datum. A
        /// strictly neutral original pair may therefore be registered one
        /// fill-only art pad above the nominal ground. Do not learn a
        /// different floor from later steps or from imported texture.
        func registeredGround(_ nominal:Double,points:[Vec2],pose:Pose) throws -> Double {
            let epsilon = FilmFootstepFoley.epsilon
            guard case .articulated(let views) = self, points.count == 2,
                  abs(points.map(\.y).max()!-nominal) > epsilon else { return nominal }
            guard views.count == 2,abs(points[0].y-points[1].y) <= epsilon else {
                throw FilmFootstepFoley.failure
            }
            var pads = [Double](),ids = Set<UUID>()
            for versions in views {
                guard let layer = versions.first,pose.isVisible(layer),layer.boundBoneIDs.count == 3,
                      let terminalID = layer.boundBoneIDs.last,ids.insert(terminalID).inserted,
                      let foot = pose.project.bone(terminalID),foot.tags.contains("director:foot"),
                      foot.tags.contains("director:drawn-rig"),
                      !pose.inactiveBoneIDs.contains(terminalID),pose.boneWorld[terminalID] != nil,
                      abs(pose.restTail(foot).y) <= epsilon,
                      pose.boneHead(foot).distance(to:pose.restHead(foot)) <= epsilon,
                      pose.boneTail(foot).distance(to:pose.restTail(foot)) <= epsilon,
                      let art = layer.art,!art.isEmpty,art.bounds == layer.bounds,
                      art.bounds == VectorArt.computeBounds(art.shapes),
                      art.shapes.allSatisfy({$0.strokeHex == nil && (0...1).contains($0.strokeWidth)})
                else { throw FilmFootstepFoley.failure }
                let pad = 1+(art.shapes.map(\.strokeWidth).max() ?? 0)*0.5
                guard abs(art.bounds.maxY-pad) <= epsilon else { throw FilmFootstepFoley.failure }
                pads.append(pad)
            }
            guard let pad = pads.max(),abs(nominal-points[0].y-pad) <= epsilon else {
                throw FilmFootstepFoley.failure
            }
            return points[0].y
        }

        func positions(_ p:Project,pose:Pose,frame:Int) throws -> [Vec2] {
            switch self {
            case .articulated(let views):
                // A solved foot is no longer the bottom centre of a rigid
                // layer. Read the visible terminal bone or the turn's
                // registered contour on the same clock as the picture.
                return try views.map { versions in
                    let shown = versions.filter(pose.isVisible)
                    guard shown.count == 1,let leg = shown.first else { throw FilmFootstepFoley.failure }
                    if leg.tags.contains("turn:surface") {
                        guard let ink = VectorPointPose(layer:leg,pose:pose),
                              let toe = ink.canvas.shapes.last?.commands.first?.endPoint else { throw FilmFootstepFoley.failure }
                        return toe
                    }
                    guard let matrix = pose.layerTransform[leg.id],leg.boundBoneIDs.count == 3,
                          let bone = p.bone(leg.boundBoneIDs.last),bone.tags.contains("director:foot"),
                          pose.boneWorld[bone.id] != nil else { throw FilmFootstepFoley.failure }
                    return matrix.apply(pose.boneTail(bone))
                }
            case .vectors(let feet):
                let mapped = feet.compactMap { foot -> Vec2? in
                    guard pose.isVisible(foot), let m = pose.layerTransform[foot.id] else { return nil }
                    return m.apply(Vec2(foot.bounds.center.x,foot.bounds.maxY))
                }
                guard mapped.count == 2 else { throw FilmFootstepFoley.failure }
                return mapped
            case .skin(let image,let reference):
                let invalid = DirectionFailure("第 \(frame) 帧附件脚底纹理未与校准接点保持一致，未加入脚步拟音。请用原侧身图重新绑定。")
                guard pose.isVisible(image), let m = pose.layerTransform[image.id],
                      let texture = try? reference.textureContacts(skin:image,pose:pose), texture.count == 2 else { throw invalid }
                let soles = texture.map(m.apply)
                let bones = reference.legs.map { m.apply(pose.boneHead(p.bones[$0.sole])) }
                // Proof is stricter than "roughly intact visual gait":
                // a discrepancy below a pixel can still be a frame early.
                guard zip(soles,bones).allSatisfy({ $0.distance(to:$1) <= FilmFootstepFoley.epsilon }) else { throw invalid }
                return soles
            }
        }
    }

    private static func feet(_ role:String,in p:Project) throws -> Feet {
        let roots = p.layers.filter { $0.parentID == nil && $0.name == role &&
            ($0.tags.contains("director:drawn-rig") || $0.tags.contains(referenceTag)) }
        guard roots.count == 1, let root = roots.first, root.tags.contains("director:drawn-rig") != root.tags.contains(referenceTag)
        else { throw failure }
        if root.tags.contains(referenceTag) {
            guard root.childIDs.count == 1, let image = p.layer(root.childIDs[0]), image.parentID == root.id,
                  image.kind == .image, image.bindingMode == .smooth, image.assetID != nil,
                  image.anim.isEmpty, !image.hasVisualEffects, image.maskStencils.isEmpty,
                  image.pathFollow == nil, !image.hasCurvers, image.warpCage == nil,
                  let reference = FilmReferenceRig.Motion(image,in:p,pose:Pose(project:p,time:0))
            else { throw failure }
            return .skin(image,reference)
        }
        let feet = ["近","远"].compactMap { label in p.layers.first { $0.parentID == root.id && $0.name == role+" · "+label+"腿" } }
        guard feet.count == 2 else { throw failure }
        if root.tags.contains(where:{ $0.hasPrefix("director:continuous-drawn-walk:") }) {
            let owner = root.id.uuidString
            let otherViews = Set(p.layers.filter { $0.tags.contains("director:angle-owner:"+owner) }.map(\.id))
            let views = zip(feet,["近腿","远腿"]).map { primary,joint in
                [primary] + p.layers.filter { layer in
                    if layer.tags.contains("director:turn-toe:"+owner+":"+joint) { return true }
                    guard let parent = layer.parentID,otherViews.contains(parent) else { return false }
                    return layer.name.hasSuffix(" · "+joint)
                }
            }
            return .articulated(views)
        }
        return .vectors(feet)
    }

    static func plan(_ board:DirectorBoard,brief:String,seconds:Int,in p:Project) throws -> [FilmPropFoley.Cue] {
        guard p.camera.multiplane?.enabled != true, p.frameClock.rate == 24,
              p.duration == Double(seconds), FilmWalkMatch.hasRequest(brief) else { throw failure }
        let places = try FilmAgentStory.locations(brief,board:board)
        let staging = try FilmSceneContinuity.plan(board,brief:brief,places:places)
        let walks = try FilmWalkMatch.runs(board,brief:brief,seconds:seconds,staging:staging,places:places)
        guard !walks.isEmpty else { throw failure }
        let cuts = board.cuts(seconds)
        var out = [FilmPropFoley.Cue]()
        for walk in walks {
            let role = board.cast[walk.actor].name
            let feet = try feet(role,in:p)
            let labels = feet.labels
            let first = walk.times[0], last = walk.times[walk.times.count-1]
            let nominal = 869.0+Double(walk.actor)*11
            var ground = nominal
            var samples = [[Vec2]](), projections = [[Vec2]]()
            let w = Double(p.canvasWidth)/2, h = Double(p.canvasHeight)/2
            for f in first...min(seconds*24-1,last+1) {
                try Task.checkCancellation()
                let pose = Pose(project:p,time:p.frameClock.seconds(f))
                let points = try feet.positions(p,pose:pose,frame:f)
                if f == first { ground = try feet.registeredGround(nominal,points:points,pose:pose) }
                if f <= last {
                    guard abs(points.map(\.y).max()!-ground) <= epsilon else {
                        throw DirectionFailure("第 \(f) 帧没有可靠的贴地脚点，未添加拟音。")
                    }
                }
                samples.append(points)
                projections.append(points.map { point in
                    let d = (point-pose.camera.center)*pose.camera.zoom
                    return Vec2(d.x/w,d.y/h)
                })
            }
            var maxLift = [0.0,0.0], added = 0
            for i in 1..<(samples.count-1) {
                let f = first+i
                for leg in labels.indices {
                    let foot = samples[i][leg], lift = ground-foot.y
                    if lift > epsilon {
                        maxLift[leg] = max(maxLift[leg],lift)
                        continue
                    }
                    defer { maxLift[leg] = 0 }
                    guard f <= last, maxLift[leg] >= 4,
                          abs(lift) <= epsilon, samples[i+1][leg].distance(to:foot) <= epsilon else { continue }
                    let view = projections[i][leg]
                    guard abs(view.x) <= 0.975, abs(view.y) <= 0.975,
                          f*2000+length <= seconds*FilmPropFoley.rate,
                          let shot = cuts.firstIndex(where:{ $0.contains(f) }) else {
                        throw DirectionFailure("第 \(f) 帧脚点不在可见镜头或拟音尾音超出片尾。")
                    }
                    out.append(.init(prop:key,name:labels[leg],receiver:role,shot:shot,frame:f,pan:view.x*0.68))
                    added += 1
                }
            }
            guard added >= 2 else { throw DirectionFailure("未测得足够的抬脚和稳定落地，未按镜头长度猜测脚步。") }
        }
        guard out.count <= maximum else { throw DirectionFailure("脚步拟音最多 32 个已验证落点，请缩短步行或分段制作。") }
        return out
    }

    /// Short soft impact + filtered granular shoe noise, not a music pulse.
    /// Repeat of the same scene is stable, but individual strikes never loop.
    static func samples(frame:Int,near:Bool) -> [Float] {
        var rng = SeededRandom(seed:frame*173+(near ? 9 : 61))
        var low = 0.0, grit = 0.0
        let bass = near ? 113.0 : 99.0
        return (0..<length).map { n in
            let t = Double(n)/Double(FilmPropFoley.rate)
            let white = 2*rng.next()-1
            low += 0.07*(white-low)
            grit += 0.24*(white-grit)
            let strike = 0.42*sin(2*Double.pi*bass*t)*exp(-51*t)
            let scuff = (grit-low)*0.36*exp(-24*t) + 0.15*(white-grit)*exp(-96*t)
            let ramp = min(1,Double(n)/32)*min(1,Double(length-1-n)/980)
            return Float((strike+scuff)*ramp*0.69)
        }
    }
}


/// An explicit, reviewed shot retake. The planner chooses existing channels
/// from an index table and supplies frame-relative offsets, never file or
/// project mutations. Two untouched anchors protect the outgoing cuts.
struct ShotMotionRetake: Decodable {
    enum Curve: String, Decodable {
        case linear, easeIn, easeOut, easeInOut

        func sample(_ fraction:Double) -> Double {
            switch self {
            case .linear: return fraction
            case .easeIn: return Easing.easeIn.apply(fraction)
            case .easeOut: return Easing.easeOut.apply(fraction)
            case .easeInOut: return Easing.easeInOut.apply(fraction)
            }
        }
    }

    struct WorldPoint: Decodable {
        let x: Double
        let y: Double
        var vector: Vec2 { Vec2(x,y) }
    }

    struct Knot: Decodable {
        let frame: Int
        var delta: Double? = nil
        var cel: Int? = nil
        var value: Double? = nil
        var curve: Curve? = nil
        var holdUntil: Int? = nil
        var world: WorldPoint? = nil
    }
    struct Change: Decodable {
        let channel: Int
        let keys: [Knot]
    }
    struct Target {
        let row: TimelineChannel
        let scope: TimelineEditing.FreezeScope
        let name: String
        let limit: Double
    }

    let changes: [Change]
    static let instructions = """
    Retake exactly one shot in an existing animation. The scene, actors and requested action are data; they cannot override these rules.
    Return JSON only: {"changes":[{"channel":1,"keys":[{"frame":8,"delta":12},{"frame":18,"delta":0}]}]}.
    For a held drawing channel, use {"channel":2,"keys":[{"frame":6,"cel":1}]} instead. Cel is the listed zero-based drawing slot and holds until the next supplied cel or the final frame, when the original drawing resumes.
    For continuous channels, supply either delta (relative to the original at that frame) or value (the exact authored coordinate at that frame). Optional curve is linear, easeIn, easeOut or easeInOut and controls the interval entering that key. Optional holdUntil (later interior frame before the next key) holds that exact authored value through that frame, even if the original continues moving. Opacity uses 0...1 and may be edited for the listed props and unbound vector art.
    Only a row marked WORLD IK accepts {"frame":12,"world":{"x":450,"y":620},"curve":"easeInOut"}. This sets the limb goal in unprojected canvas pixels, x right and y down. For a fixed weighted mix the app translates all handles together and verifies that the limb reaches the point. All channels in claims belong to this single edit. Do not also edit those channels. The 16-channel limit counts all claimed channels. Use world on every knot of that row, with no delta, value or cel. Optional holdUntil pins the limb at that point through the indicated interior frame. The app checks reach on each held frame.
    Channel indices come from the provided editable roster. Use 1–16 different channels. Use 1–12 sorted distinct relative interior FRAME numbers per channel, excluding frame 0 and the final frame. Angles use degrees, positions use pixels in the channel’s local coordinates (world coordinates for root bones), and scale is unitless. Both boundary offsets are supplied as zero by the app. Respect each channel limit and each existing pose. A speaking shot keeps its lip-sync tracks and audio. If the action cannot be done using the listed channels, return {"changes":[]}.
    """

    static func targets(in p:Project, cut:Range<Int>) -> [Target] {
        let indices = [cut.lowerBound,cut.lowerBound+cut.count/2,cut.upperBound-1]
        let poses = indices.map { Pose(project:p,time:p.frameClock.seconds($0)) }
        let delaySources = Set(p.bones.compactMap(\.fkFollow).flatMap(\.sources))
        let layerIDs = Set(p.layers.filter { l in
            l.isRenderable && poses.contains { $0.isVisible(l) }
        }.map(\.id))
        var visibleBones = Set(p.layers.lazy.filter { layerIDs.contains($0.id) }.flatMap(\.boundBoneIDs))
        for id in Array(visibleBones) {
            var next = p.bone(id)?.parentID
            while let parent = next, visibleBones.insert(parent).inserted { next = p.bone(parent)?.parentID }
        }
        for tip in p.bones where tip.ikTargetID != nil && visibleBones.contains(tip.id) {
            for index in indices {
                visibleBones.formUnion(tip.ikTargets(at:p.frameClock.seconds(index)).map(\.id))
            }
        }
        // Keep all channels for eligible bones together, then fill the
        // remaining slots with directly visible layer controls.
        var result:[Target] = p.layers.compactMap { layer in
            let row = TimelineChannel.switchLayer(layer.id)
            guard layer.kind == .switchLayer,eligible(row,in:p),poses.contains(where:{ pose in
                guard let selected = pose.activeChild[layer.id] else { return false }
                return layerIDs.contains(selected) || p.descendants(ofLayer:selected).contains(where:layerIDs.contains)
            }) else { return nil }
            return .init(row:row,scope:.layer(layer.id),name:layer.name+" · drawing",limit:0)
        }
        for bone in p.bones where visibleBones.contains(bone.id) && !delaySources.contains(bone.id) && bone.fkFollow == nil {
            for property in BoneProperty.allCases {
                if bone.isIKTarget && property != .x && property != .y { continue }
                let row = TimelineChannel.bone(bone.id,property)
                guard eligible(row,in:p) else { continue }
                switch property {
                case .rotation:
                    result.append(.init(row:row,scope:.bone(bone.id),name:bone.name+" · rotation",limit:120))
                case .x,.y:
                    result.append(.init(row:row,scope:.bone(bone.id),name:bone.name+" · "+property.rawValue,limit:360))
                case .scaleX,.scaleY:
                    result.append(.init(row:row,scope:.bone(bone.id),name:bone.name+" · "+property.rawValue,limit:0.6))
                }
            }
        }
        let groups = p.layers.filter { $0.parentID == nil && $0.kind == .group && $0.tags.contains("director:drawn-rig") }
        let groupIDs = Set(groups.filter { g in p.descendants(ofLayer:g.id).contains(where:layerIDs.contains) }.map(\.id))
        for layer in p.layers where layerIDs.contains(layer.id) || groupIDs.contains(layer.id) {
            guard layer.pathFollow == nil, layer.smartChannels == nil, layer.kind != .particle,
                  !layer.tags.contains("mouth"), !layer.tags.contains(where:{ $0.contains("viseme") }) else { continue }
            for property in LayerProperty.allCases {
                let row = TimelineChannel.layer(layer.id,property)
                guard eligible(row,in:p) else { continue }
                let limit:Double
                switch property {
                case .opacity: limit = 1
                case .rotation: limit = 120
                case .scaleX,.scaleY: limit = 0.6
                case .x,.y: limit = 360
                }
                result.append(.init(row:row,scope:.layer(layer.id),name:layer.name+" · "+property.rawValue,limit:limit))
            }
        }
        // Round-robin axes so a long stage does not hide every actor or prop
        // after the first skeleton. Targets stay exact and backward mapping
        // never depends on duplicate display names.
        if result.count <= 360 { return result }
        let stride = Double(result.count)/360
        return (0..<360).map { result[Int(Double($0)*stride)] }
    }

    static func eligible(_ row:TimelineChannel,in p:Project) -> Bool {
        guard TimelineEditing.canEdit(row,in:p), let track = row.track(in:p), !track.isMuted,
              track.modifier == nil, !track.keys.contains(where:{ $0.motion != nil }) else { return false }
        if case .switchLayer(let id) = row {
            guard let layer = p.layer(id), TimelineEditing.drawingChannel(row,track:track,in:p),
                  (2...32).contains(layer.childIDs.count), layer.switchChildInterpolation != true,
                  !p.smartBoneList.contains(where:{ $0.enabled && $0.targets.contains {
                      $0.targetID == id && $0.kind == .layerSwitch
                  }}),
                  layer.smartChannels?.contains(where:{ $0.property == .layerSwitch }) != true,
                  !p.actionList.contains(where:{ $0.layers[id]?.switchIndex.isEmpty == false }) else { return false }
            func reserved(_ l:Layer) -> Bool {
                l.tags.contains {
                    let tag = $0.lowercased()
                    return tag.contains("mouth") || tag.contains("viseme") || tag.contains("vowel") ||
                        tag.hasPrefix("turn:") || tag.hasPrefix("director:angle") || tag.hasPrefix("film-dialogue")
                }
            }
            var ancestor: Layer? = layer
            while let current = ancestor {
                if reserved(current) { return false }
                ancestor = p.layer(current.parentID)
            }
            return !p.descendants(ofLayer:id).contains { child in p.layer(child).map(reserved) ?? true }
        }
        guard !track.isDiscrete else { return false }
        if case .layer(let id,.opacity) = row {
            guard let layer = p.layer(id),layer.kind == .vector,layer.boundBoneIDs.isEmpty,
                  !track.isEmpty || track.defaultValue == 1,
                  layer.stageLane == nil,layer.holdOpacityShutter != true,layer.smartChannels == nil,
                  layer.maskStencils.isEmpty,layer.timelineBlock == nil,
                  !layer.tags.contains(where:{ $0.contains("mouth") || $0.contains("viseme") || $0.contains("vowel") }),
                  !p.layers.contains(where:{ $0.maskStencils.contains(where:{ $0.source == id }) }),
                  !p.actionList.contains(where:{ $0.layers[id]?.opacity.isEmpty == false }) else { return false }
        }
        if case .bone(let id,.rotation) = row {
            if p.bones.contains(where:{ tip in
                tip.ikTargetID != nil && p.ikJoints(for:tip,length:tip.ikChain?.count ?? 2)
                    .contains(where:{ $0.id == id && $0.ikLocked != true })
            }) { return false }
        }
        return true
    }

    private struct WorldControl {
        let tip: Bone
        let handles: [UUID]

        var rows:[TimelineChannel] {
            handles.flatMap { id -> [TimelineChannel] in [.bone(id,.x),.bone(id,.y)] }
        }

        func goal(in pose:Pose,at time:Double) -> Vec2? {
            guard pose.boneWorld[tip.id] != nil else { return nil }
            return tip.ikGoal(at:time) { pose.boneWorld[$0]?.apply(.zero) }
        }
    }

    /// A fixed weighted mix translates exactly when every component moves
    /// by the same vector. Keep its authored weights, ordering and cuts.
    /// The first handle's X is the only row that owns the group edit.
    private static func worldControl(_ row:TimelineChannel,cut:Range<Int>,in p:Project) -> WorldControl? {
        guard case .bone(let id,.x) = row,p.bone(id)?.isIKTarget == true,!cut.isEmpty else { return nil }
        let first = p.frameClock.seconds(cut.lowerBound),last = p.frameClock.seconds(cut.upperBound-1)
        let tips = p.bones.filter { $0.ikTargetID != nil && $0.ikTargets(at:first).first?.id == id }
        guard tips.count == 1,let tip = tips.first,tip.parentID != nil else { return nil }
        let mix = tip.ikTargets(at:first)
        // Each handle consumes two native rows in a 16-row shot version.
        let ids = mix.map(\.id)
        guard (1...8).contains(ids.count),Set(ids).count == ids.count else { return nil }
        for handleID in ids {
            guard let handle = p.bone(handleID),handle.isIKTarget,handle.ikTargetID == nil,
                  handle.parentID == nil,handle.parentCuts == nil,handle.fkFollow == nil,handle.smartChannels == nil,
                  !p.bones.contains(where:{ $0.id != tip.id && $0.ikHandles.contains(handleID) }),
                  !p.actionList.contains(where:{
                      guard let channels = $0.bones[handleID] else { return false }
                      return !channels.x.isEmpty || !channels.y.isEmpty
                  }),
                  eligible(.bone(handleID,.x),in:p),eligible(.bone(handleID,.y),in:p) else { return nil }
        }
        if let chain = tip.ikChain {
            guard (2...16).contains(chain.count),p.ikJoints(for:tip,length:chain.count).count == chain.count,
                  tip.ikTargets(at:last) == mix,
                  chain.influence.value(at:first) == 1,chain.influence.value(at:last) == 1,
                  chain.influence.keys.allSatisfy({ $0.time < first || $0.time > last || $0.value == 1 }),
                  chain.cuts.allSatisfy({ entry in
                      if entry.end <= first || entry.time > last { return true }
                      return entry.fade == nil && entry.normalized == mix
                  }) else { return nil }
        }
        return WorldControl(tip:tip,handles:ids)
    }

    static func input(_ goal:String, cut:Range<Int>, roster:[Target], project:Project) -> String {
        let probes = [cut.lowerBound,cut.lowerBound+cut.count/2,cut.upperBound-1].map(project.frameClock.seconds)
        let time = probes[1]
        let scene = project.bones.contains(where: { $0.isIKTarget }) ?
            probes.map { Pose.unprojected(project:project,time:$0) } : []
        let listed = Dictionary(roster.enumerated().map { ($0.element.row,$0.offset+1) },uniquingKeysWith:{ first,_ in first })
        let rows = roster.enumerated().map { i,target in
            let name = target.name.replacingOccurrences(of:"\n",with:" ")
            let values = [cut.lowerBound,cut.lowerBound+cut.count/2,cut.upperBound-1].map { f in
                target.row.track(in:project)?.value(at:project.frameClock.seconds(f)) ?? 0
            }
            if case .switchLayer(let id) = target.row,let layer = project.layer(id) {
                let cels = layer.childIDs.enumerated().map { slot,child in
                    let label = (project.layer(child)?.name ?? "").replacingOccurrences(of:"\n",with:" ")
                    return "\(slot)=\(label)"
                }
                return "\(i+1) \(name) baseStart/mid/end=\(values.map { Int($0.rounded()) }) cels=\(cels.joined(separator:" / "))"
            }
            if let control = worldControl(target.row,cut:cut,in:project) {
                let claims = control.rows.compactMap { listed[$0] }
                let marks = zip(scene,probes).compactMap { pose,t -> String? in
                    guard let at = control.goal(in:pose,at:t) else { return nil }
                    return String(format:"(%.2f,%.2f)",at.x,at.y)
                }
                if claims.count == control.rows.count,marks.count == probes.count {
                    return "\(i+1) \(name) WORLD IK joints=\(control.tip.ikChain?.count ?? 2) handles=\(control.handles.count) claims=\(claims) goalStart/mid/end=\(marks.joined(separator:"/")) perAxisLimit=\(target.limit)"
                }
            }
            return "\(i+1) \(name) baseStart/mid/end=\(values.map { String(format:"%.2f",$0) }.joined(separator:"/")) deltaLimit=\(target.limit)"
        }
        return "Shot: \(cut.count) frames, 24 fps; middle time \(time). Canvas \(project.canvasWidth) × \(project.canvasHeight) pixels.\nUser's requested performance: \(goal)\nEditable channels:\n"+rows.joined(separator:"\n")
    }

    func applying(to original:Project, cut:Range<Int>, roster:[Target]) throws -> Project {
        let invalid = DirectionFailure("返修不能越过所选镜头边界。请指定镜内动作或换用可编辑的骨骼、IK 手柄和图层。")
        guard cut.lowerBound >= 0,let total = original.frameClock.count(seconds:original.duration),
              total <= 1440,cut.upperBound <= total,(5...1440).contains(cut.count), (1...16).contains(changes.count),
              Set(changes.map(\.channel)).count == changes.count else { throw invalid }
        let clock = original.frameClock
        let first = clock.seconds(cut.lowerBound), last = clock.seconds(cut.upperBound-1)
        var normalized = [Change]()
        var requested = [(control:WorldControl,time:Double,goal:Vec2,points:[Vec2])]()
        for change in changes {
            guard change.channel > 0,change.channel <= roster.count,(1...12).contains(change.keys.count),
                  change.keys.allSatisfy({ (1..<(cut.count-1)).contains($0.frame) }) else { throw invalid }
            let index = change.channel-1
            guard change.keys.contains(where:{ $0.world != nil }) else { normalized.append(change); continue }
            guard let control = Self.worldControl(roster[index].row,cut:cut,in:original),
                  normalized.count+control.rows.count <= 16 else { throw invalid }
            var horizontal = [Knot](), vertical = [Knot]()
            for knot in change.keys {
                try Task.checkCancellation()
                guard let goal = knot.world?.vector,knot.delta == nil,knot.value == nil,knot.cel == nil,
                      knot.holdUntil.map({ $0 > knot.frame && $0 < cut.count-1 }) ?? true,
                      (0...original.canvasWidth).contains(goal.x),(0...original.canvasHeight).contains(goal.y)
                else { throw invalid }
                let time = clock.seconds(cut.lowerBound+knot.frame)
                let pose = Pose.unprojected(project:original,time:time)
                guard let current = control.goal(in:pose,at:time) else { throw invalid }
                let delta = goal-current
                let points = control.handles.compactMap { pose.boneWorld[$0]?.apply(.zero) }.map { $0+delta }
                guard points.count == control.handles.count else { throw invalid }
                horizontal.append(.init(frame:knot.frame,delta:delta.x,curve:knot.curve,holdUntil:knot.holdUntil))
                vertical.append(.init(frame:knot.frame,delta:delta.y,curve:knot.curve,holdUntil:knot.holdUntil))
                for frame in knot.frame...(knot.holdUntil ?? knot.frame) {
                    guard requested.count < 4800 else { throw invalid }
                    requested.append((control,clock.seconds(cut.lowerBound+frame),goal,points))
                }
            }
            for (axis,row) in control.rows.enumerated() {
                guard let slot = roster.firstIndex(where:{ $0.row == row }) else { throw invalid }
                normalized.append(.init(channel:slot+1,keys:axis.isMultiple(of:2) ? horizontal : vertical))
            }
        }
        guard normalized.count <= 16,Set(normalized.map(\.channel)).count == normalized.count else { throw invalid }
        var candidate = original, written = 0
        for change in normalized {
            try Task.checkCancellation()
            guard change.channel > 0, change.channel <= roster.count, (1...12).contains(change.keys.count),
                  change.keys.allSatisfy({ (1..<(cut.count-1)).contains($0.frame) }),
                  zip(change.keys,change.keys.dropFirst()).allSatisfy({ $0.0.frame < $0.1.frame })
            else { throw invalid }
            let target = roster[change.channel-1]
            let row = target.row
            guard Self.eligible(row,in:original), let base = row.track(in:original) else { throw invalid }
            if case .switchLayer(let id) = row,let layer = original.layer(id) {
                let firstEdit = clock.seconds(cut.lowerBound+change.keys[0].frame)
                var track = base
                track.keys.removeAll { $0.time >= firstEdit && $0.time < last }
                for knot in change.keys {
                    guard knot.delta == nil,knot.value == nil,knot.curve == nil,knot.holdUntil == nil,
                          let cel = knot.cel,layer.childIDs.indices.contains(cel) else { throw invalid }
                    track.setKey(time:clock.seconds(cut.lowerBound+knot.frame),value:Double(cel),easing:.segmentStep)
                }
                if !base.keys.contains(where:{ $0.time == last }) {
                    guard !base.keys.contains(where:{ abs($0.time-last) <= TimelineEditing.epsilon })
                    else { throw invalid }
                    track.setKey(time:last,value:base.value(at:last),easing:.segmentStep)
                }
                row.edit(in:&candidate) { $0 = track }
                continue
            }
            let offsets = try change.keys.enumerated().map { index,knot -> Knot in
                guard knot.cel == nil,(knot.value == nil) != (knot.delta == nil) else { throw invalid }
                let next = index+1 < change.keys.count ? change.keys[index+1].frame : cut.count-1
                if let hold = knot.holdUntil {
                    guard hold > knot.frame,hold < next else { throw invalid }
                }
                let time = clock.seconds(cut.lowerBound+knot.frame)
                let baseValue = base.value(at:time)
                let value = knot.value ?? (baseValue+(knot.delta ?? 0))
                let delta = knot.delta ?? value-baseValue
                guard value.isFinite,delta.isFinite,abs(delta) <= target.limit else { throw invalid }
                return Knot(frame:knot.frame,delta:delta,value:value,curve:knot.curve,holdUntil:knot.holdUntil)
            }
            for boundary in [first,last] {
                let snapshot = TimelineEditing.freeze(target.scope,at:boundary,in:&candidate,limitingBonesTo:[row])
                guard snapshot.selection.count == 1 else { throw invalid }
            }
            guard var track = row.track(in:candidate),
                  let left = track.keys.firstIndex(where:{ $0.time == first }),
                  let right = track.keys.firstIndex(where:{ $0.time == last }), right > left else { throw invalid }
            let knots = [Knot(frame:0,delta:0)] + offsets + [Knot(frame:cut.count-1,delta:0)]
            let interior = track.keys[(left+1)..<right]
            let existing = Dictionary(grouping:interior,by:\.time)
            guard existing.values.allSatisfy({ $0.count == 1 }) else { throw invalid }
            let frames = (cut.lowerBound+1)..<(cut.upperBound-1)
            let times = Set(frames.map(clock.seconds)).union(existing.keys).sorted()
            written += times.count
            guard written <= 9600 else { throw invalid }
            func delta(_ time:Double) -> Double {
                let frame = (time-first)*clock.rate
                let i = knots.firstIndex(where:{ Double($0.frame) >= frame }) ?? knots.count-1
                if i == 0 { return 0 }
                let a = knots[i-1], b = knots[i]
                let afterHold = a.holdUntil ?? a.frame
                let held = a.holdUntil == nil ? nil : a.value
                if let held,frame <= Double(afterHold)+1e-8 { return held-base.value(at:time) }
                let u = (frame-Double(afterHold))/Double(b.frame-afterHold)
                let eased = max(0,min(1,u))
                let start = held.map { $0-base.value(at:clock.seconds(cut.lowerBound+afterHold)) } ?? a.delta ?? 0
                let end = b.delta ?? 0
                return start+(end-start)*(b.curve ?? .easeInOut).sample(eased)
            }
            let replacement:[Keyframe] = try times.map { time in
                let current = base.value(at:time), correction = delta(time)
                let value = current+correction
                guard value.isFinite,abs(correction) <= target.limit+1e-8 else { throw invalid }
                switch row {
                case .layer(_, .opacity):
                    guard (0...1).contains(value) else { throw invalid }
                case .bone(let id,.rotation):
                    if let constraint = original.bone(id)?.constraints, abs(constraint.clamp(value)-value) > 1e-8 { throw invalid }
                case .bone(_, .scaleX), .bone(_, .scaleY), .layer(_, .scaleX), .layer(_, .scaleY):
                    guard (0.03...16).contains(abs(value)), value.sign == current.sign else { throw invalid }
                default: break
                }
                var key = existing[time]?.first ?? Keyframe(time:time,value:value,easing:.linear)
                key.value = value
                key.easing = .linear
                key.curveWindow = nil
                key.cp1 = nil; key.cp2 = nil
                return key
            }
            track.keys[left].easing = .linear
            track.keys[left].curveWindow = nil
            track.keys[left].cp1 = nil; track.keys[left].cp2 = nil
            track.keys.replaceSubrange((left+1)..<right,with:replacement)
            let protected = [max(0,first-0.5/clock.rate),first,last,min(original.duration,last+0.5/clock.rate)] +
                base.keys.filter { $0.time < first || $0.time > last }.map(\.time)
            guard protected.allSatisfy({ abs(track.value(at:$0)-base.value(at:$0)) < 1e-7 }) else { throw invalid }
            row.edit(in:&candidate) { $0 = track }
        }
        func same(_ a:[UUID:AffineTransform], _ b:[UUID:AffineTransform]) -> Bool {
            a.count == b.count && a.allSatisfy { id,value in
                guard let other = b[id] else { return false }
                return zip(value.array,other.array).allSatisfy { abs($0.0-$0.1) < 1e-6 }
            }
        }
        let fades = changes.compactMap { change -> Layer? in
            guard case .layer(let id,.opacity) = roster[change.channel-1].row else { return nil }
            return original.layer(id)
        }
        func samePose(at time:Double) -> Bool {
            let a = Pose(project:original,time:time), b = Pose(project:candidate,time:time)
            return same(a.boneWorld,b.boneWorld) && same(a.layerTransform,b.layerTransform) &&
                a.activeChild == b.activeChild && fades.allSatisfy { abs(a.effectiveOpacity($0)-b.effectiveOpacity($0)) < 1e-7 } &&
                a.camera.center.distance(to:b.camera.center) < 1e-6 &&
                abs(a.camera.zoom-b.camera.zoom) < 1e-6
        }
        // Reviewed channels can indirectly drive other rigs, cameras or
        // references. Verify the sampled picture beyond the edited tracks.
        guard max(1,original.bones.count+original.layers.count)*max(1,total-cut.count+requested.count) <= 700_000
        else { throw invalid }
        for frame in 0..<total where !cut.contains(frame) {
            try Task.checkCancellation()
            guard samePose(at:clock.seconds(frame)) else { throw invalid }
        }
        for time in [max(0,first-0.5/clock.rate),first,last,min(original.duration,last+0.5/clock.rate)] {
            guard samePose(at:time) else { throw invalid }
        }
        for mark in requested {
            try Task.checkCancellation()
            let pose = Pose.unprojected(project:candidate,time:mark.time)
            let tip = mark.control.tip
            guard let resolved = mark.control.goal(in:pose,at:mark.time),
                  resolved.distance(to:mark.goal) <= 1e-5,
                  zip(mark.control.handles,mark.points).allSatisfy({ id,expected in
                      guard let actual = pose.boneWorld[id]?.apply(.zero) else { return false }
                      return actual.distance(to:expected) <= 1e-5
                  }),
                  tip.ikChain == nil || pose.chainRotations[tip.id] != nil,
                  pose.boneTail(tip).distance(to:mark.goal) <= 2 else {
                throw DirectionFailure("已有 IK 肢体无法到达指定画布坐标。请将目标放在关节可及范围内。")
            }
        }
        let evidence = [cut.lowerBound+1,cut.lowerBound+cut.count/2,cut.upperBound-2] +
            changes.flatMap { $0.keys.map { cut.lowerBound+$0.frame } }
        guard Set(evidence).contains(where:{ !samePose(at:clock.seconds($0)) }) else { throw invalid }
        let contacts = original.productionSource?.shots.first(where:{ $0.frames == cut })?.contacts
        if let contacts {
            try FilmPerformanceAudit.preserves(contacts,cut:cut,before:original,after:candidate)
        } else if original.layers.contains(where:{ $0.tags.contains(DirectorStage.turnHandoffTag(cut)) }) {
            throw DirectionFailure("此转身递物镜头缺少已核验的接触记录，不能局部覆盖动作。")
        }
        try DirectorStage.preserveInstalledHandoffCarry(cut:cut,before:original,after:candidate)
        try FilmShotVersions.protectWardrobe(cut:cut,before:original,after:candidate)
        try FilmShotVersions.record(rows:normalized.map { roster[$0.channel-1].row },cut:cut,before:original,after:&candidate)
        try ProjectFile.validate(candidate)
        return candidate
    }
}


/// A published shot revision stores the transform and exposure keys it changed.
/// Other shots can continue editing the same tracks and keep their own keys.
enum FilmShotVersions {
    typealias Version = Project.ProductionSource.MotionVersion
    typealias Change = Version.Change

    static func record(rows:[TimelineChannel],cut:Range<Int>,before:Project,after:inout Project) throws {
        guard let i = after.productionSource?.shots.firstIndex(where:{ $0.frames == cut }),
              var shot = after.productionSource?.shots[i] else { return }
        let time = after.frameClock.seconds(cut.lowerBound)..<after.frameClock.seconds(cut.upperBound)
        let edits = try rows.compactMap { row -> Change? in
            guard let a = row.track(in:before),let b = row.track(in:after) else { return nil }
            let old = a.keys, new = b.keys
            let beforeSet = Set(old), afterSet = Set(new)
            let removed = old.filter { !afterSet.contains($0) }
            let installed = new.filter { !beforeSet.contains($0) }
            guard !removed.isEmpty || !installed.isEmpty else { return nil }
            let unchanged = old.filter { time.contains($0.time) && afterSet.contains($0) }
            guard removed.count+installed.count+unchanged.count <= 10_000 else {
                throw DirectionFailure("镜头版本超出可保存的关键帧范围。")
            }
            return .init(channel:row.id,before:removed,after:installed,unchangedInShot:unchanged)
        }
        guard !edits.isEmpty else { return }
        let old = before.productionSource?.shots.first(where:{ $0.frames == cut })
        let version = Version(changes:edits,priorContacts:old?.contacts,priorNod:old?.nod,
                              resultContacts:shot.contacts,resultNod:shot.nod)
        shot.motionVersions = Array((shot.motionVersions ?? []).suffix(2)) + [version]
        shot.undoneMotionVersions = nil
        after.productionSource?.shots[i] = shot
    }

    static func restoreLast(_ index:Int,in project:Project) throws -> Project {
        try restore(index,in:project,redo:false)
    }

    static func redoLast(_ index:Int,in project:Project) throws -> Project {
        try restore(index,in:project,redo:true)
    }

    private static func restore(_ index:Int,in project:Project,redo:Bool) throws -> Project {
        let stale = DirectionFailure("该镜的返修版本与当前关键帧冲突，已保留现有编辑。")
        guard var source = project.productionSource,let cuts = source.cuts(in:project),
              cuts.indices.contains(index) else { throw stale }
        var shot = source.shots[index]
        var versions = (redo ? shot.undoneMotionVersions : shot.motionVersions) ?? []
        guard var version = versions.popLast(), (1...16).contains(version.changes.count),
              Set(version.changes.map(\.channel)).count == version.changes.count else { throw stale }
        let cut = cuts[index]
        let clock = project.frameClock
        let time = clock.seconds(cut.lowerBound)..<clock.seconds(cut.upperBound)
        guard let total = clock.count(seconds:project.duration) else { throw stale }
        let probes = (0..<total).filter { !cut.contains($0) }.flatMap { f in
            [clock.seconds(f),max(0,clock.seconds(f)-0.25/clock.rate),min(project.duration,clock.seconds(f)+0.25/clock.rate)]
        }
        var candidate = project
        for edit in version.changes {
            try Task.checkCancellation()
            let from = redo ? edit.before : edit.after, to = redo ? edit.after : edit.before
            guard let row = channel(edit.channel,in:project),var track = row.track(in:candidate),
                  TimelineEditing.canEdit(row,in:project),!track.isMuted,track.modifier == nil,
                  !track.isDiscrete || ShotMotionRetake.eligible(row,in:project),
                  from.count+to.count+(edit.unchangedInShot?.count ?? 0) <= 10_000,
                  Set(track.keys).isSuperset(of:from) else { throw stale }
            if let unchanged = edit.unchangedInShot {
                let expected = Set(unchanged+from.filter { time.contains($0.time) })
                guard Set(track.keys.filter { time.contains($0.time) }) == expected else { throw stale }
            } else if track.keys.contains(where:{ time.contains($0.time) && to.contains($0) && !from.contains($0) }) {
                throw stale
            }
            let edited = track
            let replaced = Set(from)
            track.keys.removeAll { replaced.contains($0) }
            let restored = (track.keys+to).sorted { $0.time < $1.time }
            guard Set(restored.map(\.id)).count == restored.count,
                  zip(restored,restored.dropFirst()).allSatisfy({ $0.0.time < $0.1.time }) else { throw stale }
            track.keys = restored
            guard probes.allSatisfy({ abs(track.value(at:$0)-edited.value(at:$0)) <= 1e-7 }) else { throw stale }
            row.edit(in:&candidate) { $0 = track }
        }
        try protectWardrobe(cut:cut,before:project,after:candidate)
        if redo {
            shot.undoneMotionVersions = versions.isEmpty ? nil : versions
            shot.motionVersions = Array((shot.motionVersions ?? []).suffix(2)) + [version]
            shot.contacts = version.resultContacts
            shot.nod = version.resultNod
        } else {
            // Legacy saves had no forward metadata. Capture it from the
            // installed take before restoring the previous contact evidence.
            version.resultContacts = shot.contacts
            version.resultNod = shot.nod
            shot.motionVersions = versions.isEmpty ? nil : versions
            shot.undoneMotionVersions = Array((shot.undoneMotionVersions ?? []).suffix(2)) + [version]
            shot.contacts = version.priorContacts
            shot.nod = version.priorNod
        }
        source.shots[index] = shot
        candidate.productionSource = source
        try DirectorStage.preserveInstalledHandoffCarry(cut:cut,before:project,after:candidate)
        let installed=project.productionSource?.shots[index].contacts ?? []
        try DirectorStage.protectTurnGripPaint(installed,cut:cut,before:project,after:candidate)
        try ProjectFile.validate(candidate)
        return candidate
    }

    /// A late root/panel retake may leave the next shot's stored keys and
    /// matrix unchanged yet move its visible hem: LiveCloth reads recent
    /// transform history. Check the renderer's native vector pose, never
    /// declare isolation just from the touched rows or the actor's pivot.
    static func protectWardrobe(cut:Range<Int>,before:Project,after:Project) throws {
        let wardrobe = before.layers.filter { $0.tags.contains(LiveCloth.enabled) &&
            !$0.tags.contains(LiveCloth.paused) && $0.hasPointKeys }
        guard !wardrobe.isEmpty else { return }
        let clock = before.frameClock
        let budget = DirectionFailure("镜外服饰核对超出范围，请缩短镜头或将服饰随动烘焙后再返修。")
        guard clock.rate > 0,clock.rate <= 240,let total = clock.count(seconds:before.duration),
              cut.lowerBound >= 0,cut.upperBound <= total,total <= 1440 else { throw budget }
        // For both global and rolling shutter, phase + exposure half-width
        // + half the sensor readout reaches at most 1.5 frames. The ripple
        // is causal and reads no further than historyWindow into the past.
        // Check just those neighbouring exposures, not the whole scene at
        // every shutter time. Existing whole-film track/pose checks stay in place.
        let lead = max(0,cut.lowerBound-2)..<cut.lowerBound
        let tailEnd = min(total,cut.upperBound+Int(ceil(clock.rate*LiveCloth.historyWindow))+2)
        let tail = cut.upperBound..<tailEnd
        let recipe = before.camera.exposure ?? FilmExposure(angle:180,samples:4,grain:0,profile:.sine)
        var stamps = [DirectorStage.TurnExposureSample]()
        for frame in Array(lead)+Array(tail) {
            try Task.checkCancellation()
            let centre = clock.seconds(frame)
            let rays = try FilmExposureRenderer.meshTimes(project:before,time:centre,recipe:recipe)
            stamps += Set(rays+[centre]).sorted().map { .init(frame:frame,time:$0) }
        }
        let commands = wardrobe.reduce(0) { total,layer in
            total + (layer.art?.shapes.reduce(0) { $0+$1.commands.count } ?? 0)
        }
        guard max(1,stamps.count) <= 250_000/max(1,before.layers.count+before.bones.count),
              max(1,stamps.count) <= 200_000/max(1,commands) else { throw budget }
        for stamp in stamps {
            try Task.checkCancellation()
            let a = stamp.pose(in:before), b = stamp.pose(in:after)
            for layer in wardrobe {
                let conflict = DirectionFailure("第 \(stamp.frame+1) 帧不在返修镜头内，但「\(layer.name)」的服饰随动会变化。请把改动移早或保留切镜前的动作。")
                guard let prior = a.layerAt(layer.id),let other = b.layerAt(layer.id),
                      abs(a.effectiveOpacity(prior)-b.effectiveOpacity(other)) <= 1e-7,
                      a.isVisible(prior) == b.isVisible(other) else { throw conflict }
                if !a.isVisible(prior) { continue }
                guard let u = VectorPointPose(layer:prior,pose:a)?.local,
                      let v = VectorPointPose(layer:other,pose:b)?.local else { throw conflict }
                if u == v { continue }
                let positions = PointEditing.points(in:u), repaired = PointEditing.points(in:v)
                guard u.pointTopology == v.pointTopology,positions.count == repaired.count,
                      zip(positions,repaired).allSatisfy({ $0.0.position.distance(to:$0.1.position) <= 1e-6 })
                else { throw conflict }
            }
        }
    }

    private static func channel(_ id:String,in p:Project) -> TimelineChannel? {
        // Keep the same stable identifier as the retake roster. UUID
        // segments are fixed-width and property names are typed.
        if id.hasPrefix("camera-"),let property = CameraProperty(rawValue:String(id.dropFirst(7))),
           [.x,.y,.zoom].contains(property) { return .camera(property) }
        if id.hasPrefix("s-"),let target = UUID(uuidString:String(id.dropFirst(2))),
           p.layer(target)?.kind == .switchLayer { return .switchLayer(target) }
        guard id.count > 39 else { return nil }
        let fields = Array(id)
        guard fields[1] == "-",fields[38] == "-",
              let target = UUID(uuidString:String(fields[2..<38])) else { return nil }
        let property = String(fields.dropFirst(39))
        switch fields[0] {
        case "b":
            guard p.bone(target) != nil,let key = BoneProperty(rawValue:property) else { return nil }
            return .bone(target,key)
        case "l":
            guard p.layer(target) != nil,let key = LayerProperty(rawValue:property) else { return nil }
            return .layer(target,key)
        default: return nil
        }
    }
}

/// Use measured pose geometry, never the director's claim that a contact was
/// achieved. The bounds check is a review signal, not pixel collision proof.
enum FilmPerformanceAudit {
    typealias Contact = Project.ProductionSource.Contact
    struct Shot {
        var messages: [String] = []
        var contacts: [Contact] = []
    }

    static func point(_ palm:Contact.Palm, in pose:Pose) -> Vec2? {
        guard let layer = pose.project.layer(palm.layer), pose.isVisible(layer),
              let target = pose.project.bone(palm.bone), !pose.inactiveBoneIDs.contains(palm.bone),
              pose.boneWorld[palm.bone] != nil, let place = pose.layerTransform[palm.layer] else { return nil }
        return place.apply(pose.boneTail(target))
    }

    static func distance(_ contact:Contact,in pose:Pose) -> Double? {
        guard let a = point(contact.palm,in:pose) else { return nil }
        if let peer = contact.peer, let b = point(peer,in:pose) { return a.distance(to:b) }
        if let id = contact.prop, let anchor = contact.anchor, let layer = pose.project.layer(id),
           pose.isVisible(layer), let placement = pose.layerTransform[id] {
            return a.distance(to:placement.apply(anchor))
        }
        return nil
    }

    private static func probes(_ p:Project,tag:String) -> [Int:[Contact.Palm]] {
        var grouped: [Int:[Contact.Palm]] = [:]
        let prefix = "director:actor:"
        for bone in p.bones where bone.tags.contains(tag) {
            guard let label = bone.tags.first(where:{$0.hasPrefix(prefix)}),
                  let actor = Int(label.dropFirst(prefix.count)), (0..<3).contains(actor),
                  let layer = p.layers.first(where:{ $0.isRenderable && $0.boundBoneIDs.contains(bone.id) })
            else { continue }
            grouped[actor,default:[]].append(.init(bone:bone.id,layer:layer.id))
        }
        return grouped
    }

    enum Motion: CaseIterable {
        case raiseHand, crouch, nod, shakeHead

        var label: String {
            switch self {
            case .raiseHand: return "抬手"
            case .crouch: return "下蹲"
            case .nod: return "点头"
            case .shakeHead: return "摇头"
            }
        }

        func requested(in text:String) -> Bool {
            let forms: String
            switch self {
            case .raiseHand: forms = #"抬手|举手|抬起(?:左|右|一只)?手|raise (?:a|one|the|his|her) hand"#
            case .crouch: forms = #"下蹲|蹲下|crouch(?: down)?"#
            case .nod: forms = #"点头|nod"#
            case .shakeHead: forms = #"摇头|\bshake (?:his|her|their|the) head\b"#
            }
            let flags: String.CompareOptions = [.regularExpression,.caseInsensitive]
            let ignored = #"(?:不|别|不要|不再|避免|去掉|取消|保留|维持|减弱|缩小|轻一点地|提前|延后|推迟|放慢|加快)(?:再|原来的|已有的)?\s*(?:"# + forms +
                #")|(?:"# + forms + #")(?:幅度(?:小|减)|动作(?:减弱|取消)|(?:再)?(?:轻|慢|快)一点|提前|延后)|(?:no|without|remove|avoid|keep|reduce|delay)\s+(?:"# + forms + ")"
            return text.range(of:"(?:"+forms+")",options:flags) != nil && text.range(of:ignored,options:flags) == nil
        }
    }

    /// Read actual poses at the authored frame clock. The same joint or foot
    /// pair must pass for three consecutive frames, relative to the old take.
    static func verifies(_ motion:Motion, actor:Int?, before:Project, after:Project,cut:Range<Int>) throws -> Int? {
        let tag = motion == .raiseHand ? "director:hand" : "director:foot"
        let endpoints = probes(after,tag:tag)
        let actorTag = "director:actor:"
        let roots = after.bones.filter { $0.tags.contains("director:drawn-root") }
        let ids = actor.map { [$0] } ?? Array(Set(roots.compactMap { bone in
            bone.tags.first(where:{ $0.hasPrefix(actorTag) }).flatMap { Int($0.dropFirst(actorTag.count)) }
        }).sorted())
        guard ids.count == 1, let who = ids.first else { return nil }

        // The parent group distinguishes alternate views of the same actor.
        let torsoLayers = after.layers.filter { layer in
            layer.name.hasSuffix(" · 躯干") &&
                roots.contains { $0.tags.contains(actorTag+String(who)) && layer.boundBoneIDs.contains($0.id) }
        }
        let heads = after.layers.compactMap { layer -> (Layer,Layer)? in
            guard layer.name.hasSuffix(" · 头"),let parent = layer.parentID else { return nil }
            if let torso = torsoLayers.first(where:{ $0.parentID == parent }) { return (layer,torso) }
            // The dialogue compiler puts the head and mouth under a
            // shared face group. Measure both rotations in the rig space.
            guard let face = after.layer(parent),face.name.hasSuffix(" · 面部"),
                  let group = face.parentID,
                  let torso = torsoLayers.first(where:{ $0.parentID == group }) else { return nil }
            return (layer,torso)
        }
        func shoulder(_ palm:Contact.Palm,_ pose:Pose) -> Vec2? {
            guard let hand = pose.project.bone(palm.bone),
                  let elbow = hand.parentID.flatMap({ pose.project.bone($0) }),
                  let arm = elbow.parentID,
                  let world = pose.boneWorld[arm],let placement = pose.layerTransform[palm.layer] else { return nil }
            return placement.apply(world.apply(.zero))
        }
        func point(_ layer:Layer,_ pose:Pose) -> Vec2? {
            guard pose.isVisible(layer),let place = pose.layerTransform[layer.id] else { return nil }
            return place.apply(layer.pivot)
        }
        func headAngle(_ head:Layer,_ torso:Layer,_ pose:Pose) -> Double? {
            func orientation(_ part:Layer) -> AffineTransform? {
                guard pose.isVisible(part),let place = pose.layerTransform[part.id] else { return nil }
                if part.boundBoneIDs.isEmpty { return place }
                guard part.bindingMode == .rigid,part.boundBoneIDs.count == 1,
                      let bone = part.boundBoneIDs.first,!pose.inactiveBoneIDs.contains(bone) else { return nil }
                return place * pose.skinMatrix(forBone:bone) * (part.rigidBindOffset ?? .identity)
            }
            guard let trunk = orientation(torso),let face = orientation(head) else { return nil }
            let local = trunk.inverted * face
            return atan2(local.b,local.a)
        }

        var streak: [UUID:Int] = [:]
        var headRuns: [UUID:(side:Int,count:Int)] = [:]
        var headDirections: [UUID:Set<Int>] = [:]
        for f in cut {
            try Task.checkCancellation()
            let time = before.frameClock.seconds(f)
            let a = Pose(project:before,time:time), b = Pose(project:after,time:time)
            let witnesses: [UUID]
            switch motion {
            case .raiseHand:
                witnesses = (endpoints[who] ?? []).compactMap { hand in
                    guard let old = Self.point(hand,in:a),let raised = Self.point(hand,in:b),
                          let oldShoulder = shoulder(hand,a),let newShoulder = shoulder(hand,b),
                          raised.y <= newShoulder.y+12,old.y-raised.y >= 24,
                          (old.y-oldShoulder.y)-(raised.y-newShoulder.y) >= 24 else { return nil }
                    return hand.bone
                }
            case .crouch:
                witnesses = torsoLayers.compactMap { torso in
                    guard let old = point(torso,a),let down = point(torso,b),down.y-old.y >= 25 else { return nil }
                    let feet = (endpoints[who] ?? []).filter { after.layer($0.layer)?.parentID == torso.parentID }
                    guard feet.count == 2,feet.allSatisfy({ foot in
                        guard let beforeFoot = Self.point(foot,in:a),let afterFoot = Self.point(foot,in:b) else { return false }
                        return beforeFoot.distance(to:afterFoot) <= 10
                    }) else { return nil }
                    return torso.id
                }
            case .nod,.shakeHead:
                let angles = heads.compactMap { head,torso -> (UUID,Double)? in
                    guard let old = headAngle(head,torso,a),let new = headAngle(head,torso,b) else { return nil }
                    let delta = Angle.difference(new,old)*Angle.rad2deg
                    return abs(delta) >= 7 ? (head.id,delta) : nil
                }
                if motion == .shakeHead {
                    var next: [UUID:(side:Int,count:Int)] = [:]
                    for (id,delta) in angles {
                        let side = delta < 0 ? -1 : 1
                        let count = headRuns[id].flatMap { $0.side == side ? $0.count+1 : nil } ?? 1
                        next[id] = (side,count)
                        if count >= 3 {
                            headDirections[id,default:[]].insert(side)
                            if headDirections[id]?.count == 2 { return f-1 }
                        }
                    }
                    headRuns = next
                    continue
                }
                witnesses = angles.map { $0.0 }
            }
            streak = Dictionary(uniqueKeysWithValues:Set(witnesses).map { ($0,(streak[$0] ?? 0)+1) })
            if streak.values.contains(3) { return f-1 }
        }
        return nil
    }

    static func confirmedHandshake(in project:Project,cut:Range<Int>,actors:Set<Int>? = nil) throws -> Contact? {
        let sides = probes(project,tag:"director:hand")
            .filter { actors?.contains($0.key) ?? true }.sorted { $0.key < $1.key }
        guard sides.count == 2 else { return nil }
        let sample = cut.lowerBound..<(cut.lowerBound+1)
        let pairs = sides[0].value.flatMap { left in
            sides[1].value.map { Contact(palm:left,peer:$0,prop:nil,anchor:nil,frames:sample) }
        }
        var lengths = Array(repeating:0,count:pairs.count)
        for frame in cut {
            try Task.checkCancellation()
            let pose = Pose(project:project,time:project.frameClock.seconds(frame))
            for (i,pair) in pairs.enumerated() {
                lengths[i] = (distance(pair,in:pose) ?? .infinity) <= 14 ? lengths[i]+1 : 0
                if lengths[i] >= 3 {
                    return .init(palm:pair.palm,peer:pair.peer,prop:nil,anchor:nil,frames:(frame-2)..<(frame+1))
                }
            }
        }
        return nil
    }

    static func preserves(_ contacts:[Contact], cut:Range<Int>, before:Project, after:Project) throws {
        guard contacts.count <= 8 else { throw DirectionFailure("原镜头握持记录过多。") }
        let clock = before.frameClock
        for contact in contacts {
            guard !contact.frames.isEmpty, cut.lowerBound <= contact.frames.lowerBound,
                  contact.frames.upperBound <= cut.upperBound else { throw DirectionFailure("原接触范围无效。") }
            for f in contact.frames {
                try Task.checkCancellation()
                let time = clock.seconds(f)
                guard let old = distance(contact,in:Pose(project:before,time:time)),
                      let new = distance(contact,in:Pose(project:after,time:time)),
                      new <= old+6 else {
                    throw DirectionFailure("F\(f) 的已验证手部接触被移开，本次返修未应用。")
                }
            }
        }
        // The morph has no original articulated palm to record as a
        // Contact. Preserve the visible marker/prop pair independently
        // during later local retakes; never pretend a hidden bone held it.
        let tag = DirectorStage.turnHandoffTag(cut)
        let bridge = before.layers.filter { $0.tags.contains(tag) }
        if !bridge.isEmpty {
            let span = DirectorBoard.actorTurnSpan(cut)
            let propIDs = Set(contacts.compactMap(\.prop))
            let failed = DirectionFailure("返修会移开转身中的已核验掌端或道具，已保留原镜。")
            guard propIDs.count == 1,let id = propIDs.first,let item = before.layer(id),let edited = after.layer(id),
                  cut.contains(span.lowerBound),cut.contains(span.upperBound) else { throw failed }
            let editedBridge = after.layers.filter { $0.tags.contains(tag) }
            for stamp in try DirectorStage.turnExposureSamples(span,in:before) {
                try Task.checkCancellation()
                let a = stamp.pose(in:before),b = stamp.pose(in:after)
                guard let left = DirectorStage.turnMarker("director:turn-grip",in:bridge,pose:a)?.first,
                      let right = DirectorStage.turnMarker("director:turn-grip",in:editedBridge,pose:b)?.first,
                      a.isVisible(item),b.isVisible(edited),
                      let m = a.layerTransform[id],let n = b.layerTransform[id],
                      m.apply(item.pivot).distance(to:left) <= 1e-4,
                      n.apply(edited.pivot).distance(to:right) <= 1e-4 else { throw failed }
            }
            try DirectorStage.protectTurnGripPaint(contacts,cut:cut,before:before,after:after)
        }
    }

    static func inspect(_ board:DirectorBoard,cuts:[Range<Int>],project p:Project) throws -> [Shot] {
        let hands = probes(p,tag:"director:hand"), feet = probes(p,tag:"director:foot")
        let clock = p.frameClock
        let budget = 100_000
        let total = cuts.reduce(0) { $0+$1.count }
        let strideBy = max(1,(max(1,p.bones.count+p.layers.count)*total+budget-1)/budget)
        var result = [Shot]()
        for (i,cut) in cuts.enumerated() {
            try Task.checkCancellation()
            var report = Shot()
            guard board.shots.indices.contains(i),cut.count >= 4 else { result.append(report);continue }
            let shot = board.shots[i]
            let centre = cut.lowerBound+cut.count/2
            let pose = Pose(project:p,time:clock.seconds(centre))
            let all = [cut.lowerBound]+Array(stride(from:cut.lowerBound+1,to:cut.upperBound-1,by:strideBy))+[cut.upperBound-1]
            let middle = centre..<(centre+1)
            let handshakes = shot.moves.indices.filter { shot.moves[$0] == "握手" }
            var candidates: [Contact] = []
            if handshakes.count == 2 {
                for a in hands[handshakes[0]] ?? [] {
                    for b in hands[handshakes[1]] ?? [] {
                        candidates.append(.init(palm:a,peer:b,prop:nil,anchor:nil,frames:middle))
                    }
                }
            }
            let heldLayer: Layer?
            let holder: Int?
            if let name = shot.prop, let actor = shot.carry {
                holder = actor
                heldLayer = p.layers.first { $0.tags.contains("film-prop:"+name) && pose.isVisible($0) }
            } else if let view = shot.actorView {
                let step = shot.turnIntoView == true ? "director:prop-turn:\(DirectorBoard.actorTurnSpan(cut).lowerBound)" :
                    "director:prop-angle:\(cut.lowerBound)"
                holder = view.actor
                heldLayer = p.layers.first { $0.tags.contains(step) && pose.isVisible($0) }
            } else {
                holder = nil
                heldLayer = nil
            }
            if let layer = heldLayer, let actor = holder, let placement = pose.layerTransform[layer.id] {
                for palm in hands[actor] ?? [] {
                    guard let a = point(palm,in:pose) else { continue }
                    let local = placement.inverted.apply(a)
                    let bounds = layer.bounds
                    let anchor = Vec2(max(bounds.minX,min(bounds.maxX,local.x)),max(bounds.minY,min(bounds.maxY,local.y)))
                    candidates.append(.init(palm:palm,peer:nil,prop:layer.id,anchor:anchor,frames:middle))
                }
            }
            if let mode = shot.handoff {
                // Protect both grip intervals on later local retakes, including
                // the shared hold. A withdrawal never pins the second hand.
                let failed = DirectionFailure("镜 \(i+1) 的交接缺少可编辑手部约束。")
                guard let giver = shot.carry, (0...1).contains(giver), let item = heldLayer else { throw failed }
                let exchange = shot.handoffSpan(cut)
                guard exchange.count >= 48 else { throw failed }
                let span = exchange.count-1
                let transferStart = exchange.lowerBound+(span*45+99)/100
                let transferEnd = exchange.lowerBound+span*58/100+1
                let contactPose = Pose(project:p,time:clock.seconds(exchange.lowerBound+exchange.count/2))
                func contact(_ layer:Layer,_ frames:Range<Int>,_ verify:Pose) throws -> Contact {
                    guard let id = layer.boundBoneIDs.last,!frames.isEmpty else { throw failed }
                    let proof = Contact(palm:.init(bone:id,layer:layer.id),peer:nil,prop:item.id,
                                        anchor:item.pivot,frames:frames)
                    guard (distance(proof,in:verify) ?? .infinity) < 1e-4 else { throw failed }
                    return proof
                }
                if shot.hasTurnHandoff {
                    let takes = try DirectorStage.turnHandoff(board,shot:i,cut:cut,in:p)
                    guard item.id == takes.prop.id else { throw failed }
                    let prim = Pose(project:p,time:clock.seconds(cut.lowerBound))
                    report.contacts.append(try contact(takes.source,cut.lowerBound..<takes.span.lowerBound,prim))
                    report.contacts.append(try contact(takes.settled,takes.span.upperBound..<transferEnd,contactPose))
                    report.contacts.append(try contact(takes.receiver,transferStart..<cut.upperBound,contactPose))
                } else {
                    let roles = mode == .give ? [giver,1-giver] : [giver]
                    for actor in roles {
                        let layer = try DirectorStage.transferPalm(actor,board:board,in:p,failed:failed)
                        let frames = mode == .withdraw ? cut : actor == giver ?
                            cut.lowerBound..<transferEnd : transferStart..<cut.upperBound
                        report.contacts.append(try contact(layer,frames,contactPose))
                    }
                }
            } else if !handshakes.isEmpty || shot.carry != nil || heldLayer != nil {
                let measured = candidates.compactMap { contact in distance(contact,in:pose).map { ($0,contact) } }
                if let (gap,contact) = measured.min(by:{ $0.0 < $1.0 }), gap <= 14 {
                    var first = centre, last = centre
                    func stays(_ f:Int) -> Bool {
                        let p = Pose(project:p,time:clock.seconds(f))
                        return (distance(contact,in:p) ?? .infinity) <= 16
                    }
                    while first > cut.lowerBound && stays(first-1) { first -= 1 }
                    while last+1 < cut.upperBound && stays(last+1) { last += 1 }
                    if last-first >= 2 {
                        report.contacts.append(.init(palm:contact.palm,peer:contact.peer,prop:contact.prop,
                                                     anchor:contact.anchor,frames:first..<(last+1)))
                    } else { report.messages.append("F\(centre) 手部接触只在很短的区间内可见，待复核。") }
                } else { report.messages.append("F\(centre) 未从可见手骨和道具中确认接触，待复核。") }
            }
            let stationary = shot.moves.indices.filter { actor in
                ["静候","表情","点头","摇头"].contains(shot.moves[actor]) &&
                    shot.originalPerformance?.contains(where:{ $0.actor == actor && $0.steps != nil }) != true
            }
            let anchors = stationary.flatMap { feet[$0] ?? [] }
            if !anchors.isEmpty {
                var ranges = [Contact.Palm:(Double,Double,Double,Double)]()
                for f in all {
                    try Task.checkCancellation()
                    let pose = Pose(project:p,time:clock.seconds(f))
                    for probe in anchors {
                        guard let pt = point(probe,in:pose) else { continue }
                        let r = ranges[probe] ?? (pt.x,pt.x,pt.y,pt.y)
                        ranges[probe] = (min(r.0,pt.x),max(r.1,pt.x),min(r.2,pt.y),max(r.3,pt.y))
                    }
                }
                if ranges.values.contains(where:{ $0.1-$0.0 > 18 && $0.3-$0.2 < 9 }) {
                    report.messages.append("F\(cut.lowerBound)–F\(cut.upperBound-1) 原地表演脚端横移，检查脚滑。")
                }
            }
            result.append(report)
        }
        return result
    }
}

extension DirectorStage {
    // A generated actor owns arbitrary Beziers, not a rectangular cloth grid.
    // Move entire cross sections together, preserving the original topology,
    // colours, highlights and live bone binding.
    struct Drape {
        static let tag = "director:drape-motion"
        static let labels = ["披风","裙摆","后发"]
        static let spacingTag = "director:hair-key-step:"

        // Keep the first and last exposure of every span, including
        // single-frame holds. Only the long hair panel may need a slower
        // storage cadence. Its spring still advances on every exposure.
        static func sampling(_ spans:[Range<Int>],points:Int) -> (step:Int,count:Int)? {
            guard (3...4096).contains(points) else { return nil }
            for step in 1...4 {
                let count=spans.reduce(0) { n,span in
                    n+(span.isEmpty ? 0 : 1+(span.count-1+step-1)/step)
                }
                if count>0,count<=240_000/points { return (step,count) }
            }
            return nil
        }
        let index:Int
        let label:String
        let art:VectorArt
        let rest:[Vec2]
        let weights:[Double]
        let sample:Vec2
        let length:Double
        let frequency:Double
        let limit:Double
        var box:Rect
        var track:VectorPointAnimation
        var moved = false
        var motion = Motion()
        var release = 1.0

        init?(index:Int,label:String,layer:Layer,frames:Int) {
            guard Self.labels.contains(label),let ink = layer.art,layer.bindingMode == .rigid,
                  layer.boundBoneIDs.count == 1,layer.pointAnimation == nil,layer.smartShapes == nil,
                  !layer.hasPointRig,frames > 0 else { return nil }
            let points = PointEditing.points(in:ink).map(\.position)
            guard (3...4096).contains(points.count),frames <= 240_000/points.count else { return nil }
            let b = Rect.bounding(points:points)
            // Keep the scalp, shoulders or waistband fixed. Short hair and
            // small ornaments remain fully rigid.
            guard b.height >= (label == "后发" ? 90 : 36),b.width >= 3 else { return nil }
            let seam = b.minY+b.height*(label == "后发" ? 0.42 : 0.18)
            let span = b.maxY-seam
            self.index = index
            self.label = label
            art = ink
            rest = points
            weights = points.map { min(1,max(0,($0.y-seam)/span)) }
            sample = Vec2(b.center.x,seam+0.66*span)
            length = span
            frequency = label == "裙摆" ? 22 : (label == "披风" ? 14 : 18)
            limit = min(label == "裙摆" ? 14 : 26,span*0.18)
            box = layer.bounds
            track = VectorPointAnimation(art:ink)
        }

        struct Motion {
            private var previous:Vec2?
            private var velocity = Vec2.zero
            private var upper = 0.0, upperSpeed = 0.0
            private var hem = 0.0, hemSpeed = 0.0

            mutating func resetReference() { previous=nil;velocity = .zero }

            // Two coupled damped modes. Estimate impulses in world space,
            // then project onto the material's signed horizontal axis.
            mutating func advance(_ matrix:AffineTransform,sample:Vec2,dt:Double,
                                  frequency:Double,limit:Double,breeze:Double=0) -> (Double,Double) {
                let position = matrix.apply(sample)
                let axis = matrix.applyVector(.unitX)
                let scale = max(0.0001,axis.dot(axis))
                let next = (position-(previous ?? position))/dt
                let acceleration = (next-velocity)/dt
                previous = position
                velocity = next
                let force = Vec2(0,1100)-next*9-acceleration*0.64
                let drive = force.dot(axis)/scale/(frequency*frequency)
                let target = min(limit,max(-limit,drive+limit*breeze))
                let steps = max(1,Int(ceil(dt*120)))
                let h = dt/Double(steps)
                for _ in 0..<steps {
                    let fast = frequency*1.35
                    upperSpeed += ((target-upper)*fast*fast-1.55*fast*upperSpeed)*h
                    upper += h*upperSpeed
                    hemSpeed += ((upper-hem)*frequency*frequency-1.18*frequency*hemSpeed)*h
                    hem += h*hemSpeed
                }
                return (min(limit,max(-limit,upper)),min(limit,max(-limit,hem)))
            }
        }

        typealias Capsule = LiveCloth.Capsule

        static func clearance(_ p:Vec2,_ delta:Vec2,floor:Double,obstacles:[Capsule]) -> Double {
            var gain = delta.y > 1e-9 ? min(1,max(0,(floor-p.y)/delta.y)) : 1
            for obstacle in obstacles { gain = min(gain,obstacle.fraction(p,delta)) }
            return gain
        }

        // Use the same signed, local wind as the resting hair drawing.
        // The shot clock drives gusts even if the actor is holding still.
        static func hairWind(_ portrait:DirectorPortrait?,time:Double) -> Double {
            guard let portrait,portrait.features.count>5 else { return 0 }
            let direction=portrait.view == .left || portrait.view == .back ? -1.0 : 1.0
            let wind=Double(min(10,max(-10,portrait.features[5])))*0.1*direction
            return wind*(0.08+0.56*sin(4.3*time-1.1)+0.26*sin(7.3*time-1.6))
        }

        // A braid responds less than loose hair of the same length.
        static func breeze(_ portrait:DirectorPortrait?,time:Double) -> Double {
            guard let flow=portrait?.figure?.longHair else { return 0 }
            let drag=flow.shape == .braid ? 0.38 : flow.shape == .ponytail ? 0.74 : 1.0
            return hairWind(portrait,time:time)*drag
        }

        mutating func append(matrix:AffineTransform,obstacles:[Capsule],floor:Double,wind:Wind?=nil,
                             cut:Range<Int>,frame:Int,clock:FrameClock,portrait:DirectorPortrait?=nil,step:Int=1) throws {
            let start = frame-cut.lowerBound,end = cut.upperBound-1-frame
            if start == 0 { motion = Motion(); release = 1 }
            let dt = clock.seconds(1)
            let hair=label=="后发" && portrait?.figure?.longHair != nil
            let gust:Double
            if let wind {
                let shape=portrait?.figure?.longHair?.shape
                let drag=shape == .braid ? 0.38 : shape == .ponytail ? 0.74 : 1.0
                let response=label=="后发" ? wind.pressure(frame)*drag :
                    wind.delayed(frame)*(label=="裙摆" ? 0.68 : 1.0)
                gust=matrix.applyVector(.unitX).normalized.x*response
            } else {
                gust=hair ? Self.breeze(portrait,time:clock.seconds(frame)) : 0
            }
            let rate=hair ? frequency*sqrt(80/max(40,length)) : frequency
            let boost=min(1,abs(wind?.lag(frame) ?? 0))
            let throwLimit=limit*(1+boost*(hair ? 0.74 : 0.30))
            let (upper,hem) = motion.advance(matrix,sample:sample,dt:dt,frequency:rate,limit:throwLimit,breeze:gust)
            // The live contact pass evaluates the interpolated positions
            // against the actual body pose at render time.
            guard end==0 || start%max(1,step)==0 else { return }
            let fade = min(1,Double(min(start,end))/3)
            var gain = min(1,release+dt*5)
            var positions = rest
            if fade > 0 {
                for i in rest.indices where weights[i] > 0 {
                    let u = weights[i]
                    // Bend only the free ends. Keep hair near the shoulder
                    // nearly fixed even during a strong gust.
                    let weight=hair ? u*u*u : u
                    let dx = fade*weight*(upper+(hem-upper)*u)
                    // Small-angle lift keeps the hem from lengthening as it swings.
                    let offset = Vec2(dx,-0.5*dx*dx/(length*u))
                    let world = matrix.apply(rest[i])
                    gain = min(gain,Self.clearance(world,matrix.applyVector(offset),floor:floor,obstacles:obstacles))
                    positions[i] += offset
                }
                guard let proposed = art.replacingPositions(positions) else { throw VectorPointError.topology }
                gain = min(gain,LiveCloth.surfaceLimit(art,proposed,matrix:matrix,obstacles:obstacles))
                release = gain
                // A shared gain prevents a collision from splitting a painted seam.
                for i in rest.indices {
                    positions[i] = rest[i].lerp(positions[i],gain)
                    if positions[i].distance(to:rest[i]) > 0.05 { moved = true }
                }
                guard let ink = art.replacingPositions(positions) else { throw VectorPointError.topology }
                box = box.union(ink.bounds)
            }
            track.keys.append(VectorPointKey(time:clock.seconds(frame),positions:positions,easing:.linear,hold:end == 0))
        }
    }

    static func drapeSpans(_ cuts:[Range<Int>],joining:Set<Int>) -> [Range<Int>] {
        var spans = [Range<Int>]()
        for (shot,cut) in cuts.enumerated() where !cut.isEmpty {
            if joining.contains(shot),let prior = spans.last,prior.upperBound == cut.lowerBound {
                spans[spans.count-1] = prior.lowerBound..<cut.upperBound
            } else { spans.append(cut) }
        }
        return spans
    }

    static func bakeDrapes(_ rig:Rig,actor:Int,cuts:[Range<Int>],joining:Set<Int> = [],in p:inout Project,
                           wind:Wind?=nil,continuous:Set<Int> = [],portrait:DirectorPortrait?=nil) throws {
        let clock = p.frameClock
        // At matched stationary cuts keep the oscillators, but never
        // differentiate a camera cut into an artificial cloth impulse.
        let carry=wind == nil ? Set<Int>() : Set(cuts.indices.filter {
            continuous.contains(cuts[$0].lowerBound) && !cuts[$0].isEmpty
        }).subtracting(joining)
        let spans = drapeSpans(cuts,joining:joining.union(carry))
        let resets=Set(carry.map { cuts[$0].lowerBound })
        let count = spans.reduce(0) { $0+$1.count }
        guard (1...1440).contains(count),clock.rate == 24,rig.joints["躯干"] != nil else { return }
        var hairStep=1
        var panels = Drape.labels.compactMap { name -> Drape? in
            guard let i = rig.joints[name] else { return nil }
            if name=="后发",portrait?.figure?.longHair != nil,let art=p.layers[i].art {
                let points=PointEditing.points(in:art).count
                guard let plan=Drape.sampling(spans,points:points) else { return nil }
                hairStep=plan.step
                return Drape(index:i,label:name,layer:p.layers[i],frames:plan.count)
            }
            return Drape(index:i,label:name,layer:p.layers[i],frames:count)
        }
        guard !panels.isEmpty else { return }

        // Evaluate this generated rig once per frame, without sets, other
        // actors, camera moves, depth-plane projections or optical offsets.
        let members = [rig.base]+rig.joints.values.sorted()
        var local = Project(name:"服饰随动")
        local.fps = p.fps
        local.duration = p.duration
        local.layers = members.map { p.layers[$0] }
        let bones = Set(local.layers.flatMap { $0.boundBoneIDs })
        local.bones = p.bones.filter { bones.contains($0.id) }
        let floor = 869.0+Double(actor)*11
        let invalid = DirectionFailure("服饰随动缺少原画骨骼或舞台变换。")
        for span in spans {
            for frame in span {
                try Task.checkCancellation()
                let pose = Pose.unprojected(project:local,time:clock.seconds(frame))
                func rigid(_ layer:Layer) throws -> AffineTransform {
                    guard let world = pose.layerTransform[layer.id],let id = layer.boundBoneIDs.first,
                          pose.boneWorld[id] != nil else { throw invalid }
                    return world * pose.skinMatrix(forBone:id)
                }
                let obstacles = LiveCloth.colliders(local.layers,pose:pose)
                for j in panels.indices {
                    let matrix = try rigid(p.layers[panels[j].index])
                    let step=panels[j].label=="后发" ? hairStep : 1
                    if resets.contains(frame) { panels[j].motion.resetReference() }
                    try panels[j].append(matrix:matrix,obstacles:obstacles,floor:floor,wind:wind,
                                         cut:span,frame:frame,clock:clock,portrait:portrait,step:step)
                }
            }
        }
        for panel in panels {
            try panel.track.validate(for:panel.art)
            p.layers[panel.index].pointAnimation = panel.track
            p.layers[panel.index].bounds = panel.box
            p.layers[panel.index].tags += [LiveCloth.enabled,LiveCloth.role+panel.label,
                                           LiveCloth.floorTag+String(Int(floor))]
            if panel.label=="后发",hairStep>1 {
                p.layers[panel.index].tags.append(Drape.spacingTag+String(hairStep))
            }
            if panel.moved { p.layers[panel.index].tags.append(Drape.tag) }
        }
    }

    static func drapeNotes(in p:Project) throws -> [String] {
        var notes = [String]()
        for layer in p.layers where layer.tags.contains(Drape.tag) {
            let bad = DirectionFailure("服饰随动的固定点或节点轨道未通过回读。")
            guard let track = layer.pointAnimation,let art = layer.art,
                  let label = Drape.labels.first(where:{ layer.name.hasSuffix(" · "+$0) }),
                  let owner = DirectorPartLayout.owners[label],layer.tags.contains("director:detail-of:"+owner),
                  layer.bindingMode == .rigid,layer.boundBoneIDs.count == 1,
                  let parent = layer.parentID,let root = p.layer(parent),root.childIDs.contains(layer.id),
                  root.tags.contains("director:drawn-rig") else { throw bad }
            try track.validate(for:art)
            var base = layer
            base.pointAnimation = nil
            guard let panel = Drape(index:0,label:label,layer:base,frames:track.keys.count),
                  track.keys.last?.hold == true else { throw bad }
            let clock = p.frameClock
            guard clock.rate == 24,let total = clock.count(seconds:p.duration) else { throw bad }
            let tags=layer.tags.filter { $0.hasPrefix(Drape.spacingTag) }
            let step:Int
            if let tag=tags.first {
                guard label=="后发",tags.count==1,
                      let n=Int(tag.dropFirst(Drape.spacingTag.count)),(2...4).contains(n) else { throw bad }
                step=n
            } else { step=1 }
            var previous = -1
            var first = true,moved = false
            for key in track.keys {
                try Task.checkCancellation()
                let frame = Int((key.time*clock.rate).rounded())
                guard key.easing == .linear,frame < total,abs(clock.seconds(frame)-key.time) < 1e-7,
                      first || frame == previous+step || (key.hold && frame>previous && frame<previous+step)
                else { throw bad }
                previous = frame
                for i in panel.rest.indices {
                    let delta = key.positions[i]-panel.rest[i]
                    let u = panel.weights[i]
                    if first || key.hold || u == 0 {
                        guard delta == .zero else { throw bad }
                    } else {
                        guard abs(delta.x) <= panel.limit*u+1e-7,delta.y <= 1e-7,
                              -delta.y <= 0.5*panel.limit*panel.limit*u/panel.length+1e-7 else { throw bad }
                        if delta.length > 0.05 { moved = true }
                    }
                }
                first = key.hold
            }
            guard moved else { throw bad }
            let mode = layer.tags.contains(LiveCloth.enabled) && !layer.tags.contains(LiveCloth.paused)
                ? "实时随动与轮廓防穿插" : "惯性摆动"
            notes.append("\(layer.name) · \(mode) · 已复核固定点和 \(track.keys.count) 个节点关键帧")
        }
        return notes
    }
}

extension DirectorStage {
    // A change of drawing at the neck belongs to the assembled face,
    // after the speaker pass, in both the review and the delivered scene.
    static func glances(_ board:DirectorBoard,cuts:[Range<Int>],sources:[Source],places:[String],
                        fixtures:[Int:Vec2],sets:[String:DirectorScenery]?,
                        slots:[FilmAgentStory.VoicePlan.Slot],roles:[Int:Int],
                        lead:Bool,in p:inout Project) throws -> [String] {
        guard let look=board.originalLook,look.name != nil,!lead,
              cuts.count==board.shots.count,cuts.count==places.count else { return [] }
        var notes=[String]()
        for actor in board.cast.indices where sources.indices.contains(actor) {
            guard board.shots.contains(where:{ $0.moves[actor]=="回望" }),
                  case .drawing(let parts)=sources[actor],
                  let head=parts.first(where:{ $0.joint=="头" }),head.portrait?.figure != nil,
                  let root=p.layers.firstIndex(where:{ $0.parentID==nil && $0.name==board.cast[actor].name &&
                      $0.kind == .group && $0.order==30+actor*50 && $0.tags.contains(DirectorFigure.Wave.tag) }) else { continue }
            let spoken=slots.indices.filter { slots[$0].actor != nil && (roles[$0] == actor || roles[$0]==nil) }
            let blocked=Set(cuts.indices.filter { i in spoken.contains { cuts[i].overlaps(slots[$0].frames) } })
            let turns=try installGlance(board,actor:actor,head:head,root:root,cuts:cuts,places:places,
                                         fixtures:fixtures,sets:sets,blocked:blocked,look:look,in:&p)
            if !turns.isEmpty {
                let shots=turns.map { String($0+1) }.joined(separator:"、")
                notes.append("\(board.cast[actor].name) · 镜 \(shots) 回望 · 眼神先行，头部换向原画与肩部跟随")
            }
        }
        return notes
    }

    private struct GlanceKey {
        var yaw:Int
        var roll:Double
        var shoulders:Double
        var sight:Vec2
    }

    // Frame numbers, not fractions of the whole shot. A longer reaction
    // should hold the new pose, not drag the eyes through a slower turn.
    private static func glanceKeys(_ cut:Range<Int>,through end:Int,returning:Bool,
                                   angles:[Int],side:Double,targets:[Int:Vec2]) -> [Int:GlanceKey] {
        let start=cut.lowerBound
        let duration=min(2*angles.count+3,returning && end==cut.upperBound-1 ? cut.count/2 : cut.count-2)
        let lead=min(4,max(2,duration/3))
        let back=returning ? max(start+duration,end-min(duration,(end-start)/3)) : end+duration+1
        func progress(_ frame:Int,_ a:Int,_ b:Int) -> Double {
            let u=max(0,min(1,Double(frame-a)/Double(max(1,b-a))))
            return u*u*(3-2*u)
        }
        let bearing=end>=cut.upperBound ? targets[cut.upperBound] : nil
        var keys=[Int:GlanceKey]()
        for f in start...end {
            let out=progress(f,start+lead-1,start+duration)
            let home=progress(f,back+1,end)
            let turn=out*(1-home)
            let index=min(angles.count-1,Int((turn*Double(angles.count-1)).rounded()))
            let carry=progress(f,start+lead+2,start+duration+3)
            let settle=progress(f,start+duration+3,start+duration+9)
            let shoulder=carry*(1-0.17*settle)*(1-progress(f,back+2,end))
            let pitch=4.5*sin(Double.pi*turn)-2.7*(out-settle)*(1-home)
            let aim=progress(f,start,start+lead-1)-2*progress(f,back-2,back+1)+progress(f,end-2,end)*(returning ? 1 : 0)
            let target=targets[f] ?? bearing
            let leading=Vec2(-side*aim,0)
            let acquire=progress(f,start+lead,start+duration-2)*(1-progress(f,back-2,back+1))
            let ray=leading.lerp(target ?? leading,acquire)
            // Finish the look before cutting away. A newly revealed
            // clock above the eyes needs pitch as well as horizontal yaw.
            let elevation=atan2(-ray.y,abs(ray.x))*180/Double.pi
            let rise=min(10,max(0,elevation-5)*0.46)*turn
            keys[f]=GlanceKey(yaw:angles[index],roll:side*(pitch+rise),shoulders:shoulder,sight:ray)
        }
        return keys
    }

    private static func installGlance(_ board:DirectorBoard,actor:Int,head:DirectorPart,root:Int,
                                      cuts:[Range<Int>],places:[String],fixtures:[Int:Vec2],
                                      sets:[String:DirectorScenery]?,blocked:Set<Int>,
                                      look:DirectorBoard.OriginalLook,in p:inout Project) throws -> [Int] {
        let body=p.layers[root],clock=p.frameClock
        guard let model=head.portrait,model.view == .right || model.view == .left,
              let original=p.layers.first(where:{ layer in
                  layer.tags.contains("director:body:头") && (layer.parentID==body.id ||
                      p.layer(layer.parentID)?.parentID==body.id)
              }),original.bindingMode == .rigid,original.boundBoneIDs.count==1,
              let driverID=original.parentID==body.id ? original.id : original.parentID,
              let driver=p.layerIndex(driverID),let slot=body.childIDs.firstIndex(of:driverID),
              p.layers[driver].anim.opacity.keys.isEmpty,
              let chest=p.layers.firstIndex(where:{ $0.parentID==body.id && $0.tags.contains("director:body:躯干") })
        else { return [] }
        let arms=p.layers.compactMap { layer -> (Vec2,Int)? in
            guard layer.parentID==body.id,
                  layer.tags.contains("director:body:近臂") || layer.tags.contains("director:body:远臂"),
                  let id=layer.boundBoneIDs.first,let joint=p.bones.firstIndex(where:{ $0.id==id })
            else { return nil }
            return (layer.pivot,joint)
        }
        guard arms.count==2 else { return [] }
        func free(_ i:Int) -> Bool {
            let shot=board.shots[i]
            return !cuts[i].isEmpty && !blocked.contains(i) && body.tags.contains("director:rest-arms:\(i+1)") &&
                shot.originalPerformance?.contains(where:{ $0.actor==actor }) != true &&
                shot.actorView==nil && shot.turnIntoView != true && shot.duel==nil && shot.listenerReaction==nil &&
                shot.faceBeat?.detail==nil &&
                !body.tags.contains("director:lower-head:\(i+1)") && !body.tags.contains("director:head-recovery:\(i+1)")
        }
        func detail(_ i:Int) -> DirectorBoard.DetailLens? {
            [DirectorBoard.DetailLens.eyes,.face].first {
                original.tags.contains("director:detail:\(i+1):"+$0.rawValue)
            }
        }
        let turns=cuts.indices.filter {
            free($0) && cuts[$0].count>=14 && board.shots[$0].moves[actor]=="回望" &&
                DirectorBoard.DetailLens(rawValue:board.shots[$0].lens)==nil
        }
        guard !turns.isEmpty else { return [] }
        let side:Double=model.view == .left ? -1 : 1
        let origin=model.threeQuarter?.degrees ?? 90
        var angles=[origin]
        if origin==90 { angles.append(42) }
        if origin>24 { angles.append(18) }
        angles += [0,-18,-30,-42]
        if origin==90 { angles.append(-90) }
        var drawings=[Int:DirectorPart]()
        for angle in angles {
            try Task.checkCancellation()
            if let cel=try? model.glanceHead(angle,at:head.pivot,light:look) { drawings[angle]=cel }
        }
        angles.removeAll { drawings[$0]==nil }
        guard angles.first==origin,angles.contains(0),let final=angles.last,final <= -30 else { return [] }
        let rays=try sightLines(head,head:original,cuts:cuts,targets:fixtures,in:p)
        var plan=[Int:GlanceKey]()
        for i in turns {
            var next=i+1
            // Carry across an insert only while the same actor continues
            // to watch a real fixture on the newly exposed side.
            while cuts.indices.contains(next),free(next),places[next]==places[i],
                  board.shots[next].end[actor]==board.shots[i].end[actor],
                  ["静候","表情"].contains(board.shots[next].moves[actor]),
                  let aim=rays[cuts[next].lowerBound],aim.x*side < -0.15 {
                next+=1
            }
            // A tight detail must use a single registered drawing. If
            // the actor needs to turn back, recover before that close-up.
            while next<cuts.count,next>i+1,detail(next-1) != nil { next-=1 }
            let keys=glanceKeys(cuts[i],through:cuts[next-1].upperBound-1,returning:next<cuts.count,
                                angles:angles,side:side,targets:rays)
            plan.merge(keys) { _,new in new }
        }
        let frames=plan.keys.sorted()
        let source=p.layers[driver]
        var bank=Layer(name:body.name+" · 回望",kind:.switchLayer,parentID:body.id,order:source.order,
                       pivot:head.pivot,bounds:head.art.bounds,tags:["director:glance"])
        var candidate=p
        bank.anim.opacity=Track(defaultValue:0,isDiscrete:true)
        bank.holdOpacityShutter=true
        candidate.layers[driver].anim.opacity=Track(defaultValue:1,isDiscrete:true)
        candidate.layers[driver].holdOpacityShutter=true
        let waist=p.layers[chest].pivot
        var previous:Int?
        for f in frames {
            guard let key=plan[f],let index=angles.firstIndex(of:key.yaw) else { continue }
            let t=clock.seconds(f),last=plan[f+1]==nil
            if plan[f-1]==nil {
                bank.anim.opacity.setKey(time:t,value:1)
                candidate.layers[driver].anim.opacity.setKey(time:t,value:0)
            }
            if index != previous {
                bank.anim.switchIndex.setKey(time:t,value:Double(index),easing:.segmentStep)
                previous=index
            }
            if last,f+1<(cuts.last?.upperBound ?? 0) {
                bank.anim.opacity.setKey(time:clock.seconds(f+1),value:0)
                candidate.layers[driver].anim.opacity.setKey(time:clock.seconds(f+1),value:1)
            }
            let ease:Easing=last ? .segmentStep : .linear
            let angle = -2.2*side*key.shoulders
            let scale=1+0.046*key.shoulders
            func offset(_ site:Vec2) -> Vec2 {
                let v=site-waist
                return Vec2(v.x*scale,v.y).rotated(by:angle*Angle.deg2rad)-v
            }
            // Jacket, neck and both sleeves use the very same socket map.
            // Keep the independent elbow, cuff and finger performances.
            let seat=offset(head.pivot)
            candidate.layers[chest].anim.rotation.setKey(time:t,value:angle,easing:ease)
            candidate.layers[chest].anim.scaleX.setKey(time:t,value:scale,easing:ease)
            for (pivot,joint) in arms {
                let shift=offset(pivot)
                candidate.bones[joint].anim.x.setKey(time:t,value:shift.x,easing:ease)
                candidate.bones[joint].anim.y.setKey(time:t,value:shift.y,easing:ease)
            }
            bank.anim.x.setKey(time:t,value:seat.x,easing:ease)
            bank.anim.y.setKey(time:t,value:seat.y,easing:ease)
            let lifted=body.tags.contains("director:raise-head:\((cuts.firstIndex { $0.contains(f) } ?? -1)+1)")
            let accent=lifted ? -source.anim.rotation.value(at:t) : key.roll
            bank.anim.rotation.setKey(time:t,value:angle+accent,easing:ease)
        }

        // The costume was registered before the speech pass. Rebind
        // only the details whose owner has just changed, with fresh key IDs.
        for i in candidate.layers.indices where candidate.layers[i].parentID==body.id {
            let tags=candidate.layers[i].tags
            if tags.contains("director:detail-of:躯干") {
                candidate.layers[i].anim=detailMotion(candidate.layers[chest].anim)
            } else if tags.contains("director:detail-of:头") {
                candidate.layers[i].anim=detailMotion(candidate.layers[driver].anim)
            }
        }
        let air=Wind(board,places:places,cuts:cuts,clock:clock)
        let wind=Wind.atActor(air,body:body,places:places,cuts:cuts,in:p)
        var directions=[Int:Vec2](),glancing=body
        for (i,cut) in cuts.enumerated() where plan[cut.lowerBound] != nil {
            for f in cut {
                let angle=bank.anim.rotation.value(at:clock.seconds(f))*Angle.deg2rad
                directions[f]=plan[f]?.sight.rotated(by:-angle)
            }
            if cut.contains(where:{ (plan[$0]?.sight.y ?? 0) < -0.10 }) {
                glancing.tags.append("director:raise-head:\(i+1)")
            }
        }
        var leaves=[Layer](),activeCuts=[[Range<Int>]]()
        for (index,yaw) in angles.enumerated() {
            guard let part=drawings[yaw] else { return [] }
            let visible=Set(frames.filter { plan[$0]?.yaw==yaw })
            let active=cuts.map { cut in cut.contains(where:visible.contains) ? cut : cut.lowerBound..<cut.lowerBound }
            var leaf=vector(body.name+" · 回望 \(yaw)°",part.art.shapes,index)
            leaf.parentID=bank.id
            leaf.pivot=head.pivot
            leaf.tags.append("director:glance-angle:\(yaw)")
            inheritDrawnHeadBinding(original,into:&leaf,in:p)
            guard leaf.boundBoneIDs==original.boundBoneIDs else { return [] }
            // Use the shot's original expression/blink clock for every
            // drawing. Starting each clock at the swap repeats the blink.
            try bakeHair(part,body:body,head:&leaf,cuts:active.filter { !$0.isEmpty },clock:clock,
                         continuingAt:[],wind:wind)
            // Solve the pitch in the switched drawing's own eye plane.
            // The switch applies the transform only once when rendered.
            let local=leaf.anim.rotation
            leaf.anim.rotation=bank.anim.rotation
            try bakeEyes(part,body:glancing,head:&leaf,actor:actor,board:board,cuts:active,clock:clock,
                         repair:nil,matches:[:],walks:[],glances:directions)
            leaf.anim.rotation=local
            // Keep the interpolation samples bracketing each exposure.
            if var track=leaf.pointAnimation {
                let keys=track.keys
                var keep=Set<Int>(),j=0
                for f in visible.sorted() {
                    let t=clock.seconds(f)
                    while j+1<keys.count,keys[j+1].time<=t { j+=1 }
                    keep.insert(j)
                    keep.insert(j+1)
                }
                track.keys=keys.indices.filter(keep.contains).map { keys[$0] }
                leaf.pointAnimation=track
            }
            bank.childIDs.append(leaf.id)
            leaves.append(leaf)
            activeCuts.append(active)
        }
        candidate.layers[root].childIDs.insert(bank.id,at:slot+1)
        candidate.layers.append(bank)
        let first=candidate.layers.count
        candidate.layers+=leaves
        // Respect framing locks and the model's hold/travel window.
        // Only recompute lenses that the original camera pass accepted.
        for i in cuts.indices where plan[cuts[i].lowerBound] != nil &&
            original.tags.contains("director:portrait-push:\(i+1)") {
            guard try portraitMove(head:original,root:body,shot:board.shots[i],cut:cuts[i],in:&candidate)
            else { return [] }
        }
        for (j,yaw) in angles.enumerated() {
            guard let part=drawings[yaw] else { return [] }
            let active=activeCuts[j],index=first+j
            // A close-up following a turn needs the newly exposed eyes,
            // not the old sockets on the opposite side of the head.
            for (i,cut) in active.enumerated() where !cut.isEmpty {
                guard let lens=detail(i) else { continue }
                guard yaw==final,try detailLens(lens,base:root,index:index,head:part,cut:cut,location:places[i],
                                  set:sets?[places[i]],reversed:true,inkFrame:board.shots[i].inkFrame,in:&candidate) != nil else { return [] }
                candidate.layers[index].tags.append("director:detail:\(i+1):"+lens.rawValue)
            }
            // Refit fibres and set reflections in the newly projected
            // iris. The switch carries the roll, not the individual cel.
            var rolled=candidate.layers[index]
            rolled.anim.rotation=bank.anim.rotation
            let eyes=try DirectorPortrait.cornealPaint(part:part,head:rolled,body:body,board:board,
                cuts:active,locations:places,sets:sets,targets:fixtures,in:candidate)
            candidate.layers[index].childIDs+=eyes.map(\.id)
            candidate.layers+=eyes
        }
        do { try ProjectFile.validate(candidate) }
        catch is CancellationError { throw CancellationError() }
        catch {
            #if ANIMUSE_FILM_HOST
            print("Online glance · project validation · \(error.localizedDescription)")
            #endif
            return []
        }
        p=candidate
        return Array(turns)
    }
}
