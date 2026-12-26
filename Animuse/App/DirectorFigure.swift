import Foundation

/// Measurements for an optional standing human figure. Stored with the
/// portrait so that changing view never resamples a costume or a skeleton.
struct DirectorFigure: Codable, Equatable {
    enum Cut: String, Codable { case tailored, flight, wrap }
    enum Emblem: String, Codable { case star, leaf, crescent }
    let cut:Cut
    let coat:String
    let trousers:String
    let accent:String
    let metal:String
    let build:Int
    let stance:Int
    let hem:Int
    let emblem:Emblem?
    /// Extra cloth at the armhole and rib cage, independent of build.
    var ease:Int? = nil
    /// A saved costume can be turned without changing its armhole seam.
    var sleeveRevision:Int? = nil
    var liningRevision:Int? = nil
    var zipRevision:Int? = nil
    /// A blank footwear entry on earlier sheets denotes the original
    /// costume boot. Preserve that pattern when the sheet is turned.
    var bootRevision:Int? = nil
    var shoeKind:String? {
        if let shoe=garment?.footwear { return shoe.kind.rawValue }
        return bootRevision==1 ? "boot" : nil
    }
    /// Minimum knee bend in drafting units, selected from the approved
    /// planted body motion when commissioning a new standing figure.
    var kneeReserve:Int? = nil
    /// Omitted on earlier sheets, where both knees shared the
    /// larger requirement. Zero here means an ordinary far knee.
    var farKneeReserve:Int? = nil

    /// The model sheet separates the shoulder girdle, soft tissue and
    /// distribution of weight from the cut or thickness of the costume.
    /// Old drawings keep their original sockets when form is absent.
    struct Form:Codable,Equatable {
        let turn:Int?
        let taper:Int?
        let upperArm:Int?
        let lean:Int?

        static let directions="""

        Include "form" INSIDE "figure" for a human figure. Use the prose and acting to choose these integers independently. turn is the torso yaw in degrees, 0 (square to us) to 60 (strong turn), unsigned. For a threeQuarter head the chest can face a different direction from the face. Omit turn on a one-eye walking profile. The other three run from -10 to 10. taper describes the waist relative to the ribs (-10 full and straight, +10 strongly tapered). upperArm describes the actual arm (-10 wiry, +10 heavily muscled). lean describes where the upper body rests over the hips (-10 drawn back, 0 centred, +10 leaning into the facing direction). Derive shoulder breadth from figure.build, not muscle or jacket size. Keep the actor's measurements consistent. Do not copy the sample or assign a physique by art style.
        """
    }
    var form:Form? = nil

    /// Long locks are painted on their own depth plane. Short cuts keep
    /// the existing head-only construction and its local fringe controls.
    struct LongHair:Codable,Equatable {
        enum Shape:String,Codable { case loose, ponytail, braid }
        var shape:Shape
        var length,volume,wave:Int?
        static let directions="""

        When the story gives this figure hair past the shoulders, include "longHair" INSIDE "figure", e.g. "longHair":{"shape":"loose","length":3,"volume":2,"wave":-4}. Choose loose (falling curtains), ponytail (high gathered tail) or braid (interwoven plait). Optional integers -10..10 set length from shoulder blades to waist, volume from fine to full and wave from straight to undulating. The fifth features value now controls the shorter framing strands, use 0 for a natural length. The sixth steers the wind and the motion of the ends. Use 0 for still air. Use fringe and part as usual. Omit hairpin for ponytail and braid. Omit longHair for short hair or a bun without trailing lengths.
        """
    }
    var longHair:LongHair? = nil

    /// Construction is part of the model sheet. Keep older drawings
    /// without these measurements on their original contour layout.
    struct Garment:Codable,Equatable {
        enum Collar:String,Codable { case spread, rib, stand, lapel, hood }
        enum Closure:String,Codable { case zip, buttons, open }
        enum Fabric:String,Codable { case denim, canvas, wool, leather, nylon, cotton }
        let fabric:Fabric
        let collar:Collar?
        let closure:Closure?
        let wear:Int?

        /// A singled-out sewn button on the front placket. Positions
        /// refer to the row on the pattern, never to the screen.
        struct Button:Codable,Equatable {
            enum Position:String,Codable { case upper, middle, lower }
            let position:Position
            let face,thread:String
        }
        var button:Button? = nil

        /// Local colour is independent of the coat dye and the shirt.
        /// The pattern follows the opening and the projected front seam.
        struct Neckwear:Codable,Equatable {
            enum Kind:String,Codable { case tie,kerchief,scarf }
            let kind:Kind
            let tint:String
            // Old model sheets retain their original collar geometry.
            var knitRevision:Int? = nil
            var dye:String { tint.hasPrefix("#") ? String(tint.dropFirst()) : tint }
        }
        var neckwear:Neckwear? = nil

        /// Footwear shares the existing ankle and toe chain. Keep both
        /// material choices on the model sheet across cuts and views.
        struct Footwear:Codable,Equatable {
            enum Kind:String,Codable {
                case sneaker,canvas,oxford,boot,workboot
                var high:Bool { self == .boot || self == .workboot }
            }
            let kind:Kind
            let upper,sole:String
            var trim:String?
            var laceRevision:Int? = nil
            func rgb(_ swatch:String) -> String {
                swatch.hasPrefix("#") ? String(swatch.dropFirst()) : swatch
            }
            func check() throws {
                for value in [upper,sole,trim].compactMap({ $0 }) {
                    let hex=rgb(value)
                    guard hex.utf8.count==6,hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
                        throw DirectionFailure("衣着 figure.garment.footwear 的 upper、sole 和可选 trim 需要六位 RGB。")
                    }
                }
            }
        }
        var footwear:Footwear? = nil

        var matte:Bool { fabric != .nylon && fabric != .leather }

        // Relative bend of the painted folds. Also used for the
        // response to a gust, so the elbow and skirt agree on weight.
        var compliance:Double {
            switch fabric {
            case .leather: return 0.61
            case .denim: return 0.74
            case .canvas: return 0.83
            case .wool: return 0.88
            case .cotton: return 1.04
            case .nylon: return 1.19
            }
        }

        static let directions="""

        Design the clothing for this individual. Include a "garment" object INSIDE "figure". Match the stated neckline, visible underlayers, condition and fastening before inventing any details. A worn-open jacket exposes the shirt. A lowered hood belongs on the shoulders. Choose fabric (denim, canvas, wool, leather, nylon, cotton) and wear (0..10 integer, new to heavily abraded edges) from the story, occupation and era. For tailored and flight also choose collar (spread for folded shirt points, rib for knitted bomber trim, stand for an upright band, lapel for a notched coat, hood for a lowered hood) and closure (zip, buttons, open). The accent colour appears in the underlying shirt or trim. A wrap already has a crossed binding, omit collar and closure. Keep all these choices across angles. Do not give every character a uniform, scarf or metal trim.
        For tailored or flight, if the person wears something tied at the neck, add neckwear INSIDE garment. Give it kind (tie for a necktie, kerchief for a knotted silk square, scarf for a folded winter scarf) and tint (its own six-digit RGB, independent of the shirt). Match each character separately. A necktie normally goes with lapel or spread. Omit neckwear on a bare neckline and on wrap.
        For a character with specific shoes or boots include "footwear" INSIDE garment. Use kind "sneaker" for low sports shoes, "canvas" for low plimsolls, "oxford" for lace-up dress shoes, "boot" for tall boots or "workboot" for ankle-high work boots. Set upper and sole as separate six-digit RGB strings, plus optional trim for the laces and side panels. Use the source's colours. Omit footwear for ordinary costume boots when their details are unspecified. A specific sole or lace colour belongs here, never in trousers.
        Only when a particular sewn button on the closed front of the coat matters, use closure "buttons" and add "button" INSIDE garment. It has position (upper for the chest, middle, or lower near the waist), face (the button's own six hex RGB digits) and thread (sewing thread, six hex RGB digits). Match the prose, including a replacement button that differs from the others. Use a dark cloth-relative colour for ordinary horn if the thread alone is the focus. Omit button for generic rows of buttons, cuffs, pins, zippers or an open coat.
        """
    }
    var garment:Garment? = nil

    static let invalid=DirectionFailure("全身绘制需单独交回带 portrait.figure 的头部。cut 为 tailored、flight 或 wrap，四色为六位 RGB，build、stance、hem 各取 -10 到 10。")
    func check() throws {
        if let form {
            guard (0...60).contains(form.turn ?? 0),
                  [form.taper,form.upperArm,form.lean].allSatisfy({ (-10...10).contains($0 ?? 0) }) else {
                throw DirectionFailure("figure.form 的 turn 为 0 到 60 度，taper、upperArm、lean 取 −10 到 10 的整数。")
            }
        }
        guard (0...KneeFit.limit).contains(kneeReserve ?? 0),
              (0...KneeFit.limit).contains(farKneeReserve ?? 0) else { throw Self.invalid }
        guard (-10...10).contains(ease ?? 0) else {
            throw DirectionFailure("上衣的宽松量 ease 取 −10 至 10 的整数。")
        }
        if let garment {
            try garment.footwear?.check()
            if let accessory=garment.neckwear {
                guard cut != .wrap,accessory.dye.utf8.count==6,
                      accessory.dye.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
                    throw DirectionFailure("衣领配饰 garment.neckwear 只用于 tailored 或 flight。kind 为 tie、kerchief 或 scarf，tint 使用六位 RGB。")
                }
            }
            if let button=garment.button {
                guard cut != .wrap,garment.closure == .buttons,
                      [button.face,button.thread].allSatisfy({ $0.utf8.count==6 && $0.allSatisfy { $0.isASCII && $0.isHexDigit } })
                else { throw DirectionFailure("衣襟纽扣需要 tailored 或 flight，closure 选 buttons。garment.button 需要 position 为 upper、middle 或 lower，face 与 thread 为六位 RGB。") }
            }
            guard (0...10).contains(garment.wear ?? 0),
                  cut == .wrap || (garment.collar != nil && garment.closure != nil) else {
                throw DirectionFailure("figure.garment 的 wear 取 0 至 10 的整数，夹克和外套需同时选择 collar 与 closure。")
            }
        }
        if let flow=longHair {
            guard [flow.length,flow.volume,flow.wave].allSatisfy({ (-10...10).contains($0 ?? 0) }) else {
                throw DirectionFailure("长发的 length、volume 和 wave 取 −10 至 10 的整数。")
            }
        }
        guard [build,stance,hem].allSatisfy({ (-10...10).contains($0) }),
              [coat,trousers,accent,metal].allSatisfy({ $0.utf8.count==6 && $0.allSatisfy { $0.isASCII && $0.isHexDigit } })
        else { throw Self.invalid }
    }

    static let easeDirections="""

    Choose figure.ease for the amount of spare cloth. Integer -10..10, default 0. Use negative for fitted sleeves and a close chest, positive for a roomy jacket over layers or billowing robes. Keep the same person's build and shoulderSlope independent of clothing. Reuse ease across angles and actions.
    """

    static let instructions="""

    FULL HUMAN FIGURE. For an upright adult in trousers with boots or low lace-up shoes, prefer this option when the design calls for a tailored uniform or coat, short flight jacket or crossed wrap tunic. In this case the ENTIRE pieces array has just the portrait head. Add "figure" INSIDE portrait. This replaces the manual body/limb, hand, layered garment and mouth instructions. Use x=0 y=-416, head size 76–88. The figure object contains cut, coat, trousers, accent, metal, build, stance, hem, form, garment and ease. The four colours coat, trousers, accent, metal each use six RGB hex digits without #.
    Select the silhouette from the person’s trade, daily life, era and stance in the passage. Clothing and grooming are independent of the painting style.
    Choose cut ("tailored", "flight", "wrap"), four six-digit RGB colours, build (slender to broad shoulders), stance (-10 braced wide with weight back, 0 balanced, +10 narrow with weight forward) and hem (short to long within that cut). The three measurements are integers from -10 to 10. Optional emblem is star, leaf or crescent, only if appropriate. Choose stance for the resting beat: negative for holding ground, zero for standing at attention, positive for leaning into an approach. The shoulders, belt and supporting leg follow this choice. Use the story, palette, era and occupation. No extra pieces. The engine constructs both fully articulated arms with five independent fingers, legs, footwear, cuffs and the whole outfit in every view. For other silhouettes, custom props worn on the body, complex outfits, concealed hands or nonhuman anatomy, omit figure and draw separate pieces as instructed.
    """ + easeDirections + Form.directions + Garment.directions + LongHair.directions

    func parts(_ portrait:DirectorPortrait,speaking:Bool) throws -> [DirectorPart] {
        try portrait.check()
        guard portrait.figure==self,portrait.view != nil,portrait.style != nil else { throw Self.invalid }
        let draft=FigureDraft(self,portrait)
        let head=try portrait.head(at:Vec2(0,-draft.height),speaking:speaking)
        var body=try [draft.leg(false),draft.leg(true)]
        body += try draft.arm(false)
        body += try draft.costume()
        let near=try draft.arm(true)
        if portrait.view == .left { body=body.map { $0.lookingLeft() } }
        if let fall=portrait.longHair(at:head.pivot) { body.append(fall) }
        // The high collar must wrap the neck, but a hand passing in front
        // of the chest must occlude both the lapel and the scarf.
        let parts=body+[head]+(portrait.view == .left ? near.map { $0.lookingLeft() } : near)
        try DirectorPartLayout.check(parts)
        guard parts.reduce(0,{ $0+$1.art.shapes.count })<=DirectorDrawing.contourLimit(parts),
              parts.allSatisfy({ part in
                  let box=part.art.bounds
                  return !box.isEmpty && box.contains(part.pivot) &&
                      box.minX >= -241 && box.maxX <= 241 && box.minY >= -521 && box.maxY <= 1
              }) else { throw Self.invalid }
        return parts
    }
}

extension DirectorFigure {
    /// At commission time we already know every half-frame of a
    /// weight shift. Select the shallowest natural flex that allows
    /// the whole action, before paying for a second actor drawing.
    /// Never stretch a bone, move a goal, change a body key, or modify
    /// an approved actor. Standard post-bind IK checks still apply.
    struct KneeFit {
        let trial:DirectorStage.SupportTrial
        let actor:Int
        let takes:[(Int,DirectorBoard.Shot)]

        init?(_ board:DirectorBoard,actor:Int,trial:DirectorStage.SupportTrial) {
            guard trial.allowsFit,!trial.pairedWalk,trial.cuts.count==board.shots.count else { return nil }
            var list=[(Int,DirectorBoard.Shot)]()
            for (i,shot) in board.shots.enumerated() {
                guard let motion=shot.originalPerformance?.first(where:{ $0.actor==actor }),
                      motion.requiresLegs else { continue }
                guard !motion.automaticWalk,motion.body != nil,motion.steps?.isEmpty != false,
                      (motion.travel ?? 0)==0,motion.valid else { return nil }
                list.append((i,shot))
            }
            guard !list.isEmpty else { return nil }
            self.actor=actor
            self.trial=trial
            takes=list
        }

        // On a 928-unit inseam this is less than one sixth of
        // its length for the resting forward displacement.
        static let limit=152

        func reserve(_ head:DirectorPortrait) throws -> (near:Int,far:Int)? {
            guard let figure=head.figure,head.view == .left || head.view == .right else { return nil }
            var drafts=[Int:DirectorPart]()
            func leg(_ near:Bool,_ bend:Int) throws -> DirectorPart {
                let index=2*bend+(near ? 0 : 1)
                if let cached=drafts[index] { return cached }
                var candidate=figure
                candidate.kneeReserve=bend
                candidate.farKneeReserve=nil
                let part=try FigureDraft(candidate,head).leg(near)
                let projected=head.view == .left ? part.lookingLeft() : part
                drafts[index]=projected
                return projected
            }
            func reaches(_ front:Int,_ rear:Int) throws -> Bool {
                try Task.checkCancellation()
                do {
                    let legs=try [leg(false,rear),leg(true,front)]
                    for (index,shot) in takes {
                        try trial.check(shot,index:index,actor:actor,parts:legs)
                    }
                    return true
                } catch is DirectionFailure { return false }
            }
            guard try !reaches(0,0) else { return nil }
            guard try reaches(Self.limit,Self.limit) else {
                #if ANIMUSE_FILM_HOST
                if GLM54LiveTest.enabled { print("Online knee reach · both at limit · \(takes.count) actions") }
                #endif
                return nil
            }
            // The two legs see the very same authored pelvis path.
            // A lateral shift may need additional travel in just one
            // of them. Reduce each independently against both chains,
            // never moving either toe or choosing separate root fits.
            func minimum(_ near:Bool,_ other:Int) throws -> Int {
                func valid(_ bend:Int) throws -> Bool {
                    try reaches(near ? bend : other,near ? other : bend)
                }
                if try valid(0) { return 0 }
                var low=0,high=Self.limit
                while high-low>1 {
                    let half=(low+high)/2
                    if try valid(half) { high=half } else { low=half }
                }
                // Retain a small bend at maximal reach to avoid
                // approaching a straight-leg angular singularity.
                let safe=min(Self.limit,high+6)
                return try valid(safe) ? safe : high
            }
            let front=try minimum(true,Self.limit)
            let rear=try minimum(false,front)
            guard try reaches(front,rear) else { return nil }
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled {
                print("Online knee reserve · actor \(actor) · \(takes.count) actions · near \(front) · far \(rear) · \(drafts.count) drafts")
            }
            #endif
            return (front,rear)
        }
    }

    /// A three-quarter bow has a component towards the viewer. Keep
    /// the director's screen lean, shorten the projected hip-to-neck
    /// distance, and use the very same map for the shoulder sockets.
    struct Bow {
        let hips:Vec2
        let degrees:Double
        var projection:Projection? = nil
        var radians:Double { degrees*Angle.deg2rad }
        var depth:Double { projection?.shortening ?? min(0.22,1.40*(1-cos(radians))) }

        /// Resolve a forward bend into screen inclination and apparent
        /// spine length. A square chest faces more towards the viewer
        /// than the same actor in profile. Retain a little of the head's
        /// direction when the body turns towards the recipient.
        struct Projection {
            static let prefix="director:bow-axis:"
            static let full=42.0*Angle.deg2rad
            let amount,angle,shortening,phase:Double

            static func tag(_ portrait:DirectorPortrait) -> String? {
                guard (portrait.paintRevision ?? 0)>=5,
                      let turn=portrait.threeQuarter?.degrees,(18...42).contains(turn),
                      let figure=portrait.figure else { return nil }
                let chest=figure.form?.turn ?? turn
                return prefix+String(3*chest+turn)
            }

            static func axis(_ root:Layer) -> Double? {
                guard let value=root.tags.first(where:{ $0.hasPrefix(prefix) }),
                      let number=Int(value.dropFirst(prefix.count)),(18...222).contains(number) else { return nil }
                return sin(Double(number)*0.25*Angle.deg2rad)
            }

            init(axis:Double,phase u:Double,gain:Double) {
                // Descend for three counts, suspend for one, rise for
                // four. Zero angular velocity at both edges of the hold.
                let t=min(1,max(0,u))
                phase=t<0.375 ? t*(4.0/3.0) : max(0.5,t)
                let pulse=sin(Double.pi*phase)
                amount=pulse*pulse*gain
                let inclination=Self.full*amount
                let x=axis*sin(inclination),y=cos(inclination)
                angle=atan2(x,y)*Angle.rad2deg
                shortening=max(0,1-hypot(x,y))
            }

            static func progress(_ yaw:Double,degrees:Double) -> Double {
                let a=abs(degrees)*Angle.deg2rad
                return min(1,atan2(sin(a),yaw*cos(a))/full)
            }

            // Treat the nape as the hinge, the round skull above it as
            // the uncompressed part. Shortening the visible neck carries
            // the crown and the whole speech stack closer to the collar.
            var headHeight:Double { 1-0.43*min(0.30,shortening) }

            /// Remove the in-plane roll already keyed on the parent.
            /// Only the component towards the camera moves the sockets
            /// below the ears. A diminishing return at the bottom keeps
            /// the nasal tip clear of the lip. One relief unit is 23°.
            static func pitch(_ yaw:Double,progress:Double) -> Double {
                let z=sin(full*progress)*sqrt(max(0,1-yaw*yaw))
                let projected=asin(min(1,max(0,z)))
                return projected*(1-0.30*z*z)/(23*Angle.deg2rad)
            }
        }
        func drop(_ point:Vec2) -> Double { (hips.y-point.y)*depth }

        /// Aim in the unreflected drawing. The wrist slides along the
        /// thigh, free in y. Solve for shoulder rotation after choosing
        /// the elbow shape, then turn the palm separately. This keeps
        /// the two arm lengths and the authored hand drawing intact.
        func arm(_ bones:[Bone],at socket:Vec2,near:Bool,follow:Double) -> [Double] {
            guard abs(degrees)>1e-7 else { return [0,0,0] }
            let sign:Double=degrees<0 ? -1 : 1
            let a=bones[0],b=bones[1],hand=bones[2]
            let mix=min(1,projection?.amount ?? (abs(degrees)/24))
            let elbow=(sign*(near ? -20 : -10)-b.restAngle)*mix
            let flex=(b.restAngle+elbow)*Angle.deg2rad
            let reach=Vec2(a.length+b.length*cos(flex),b.length*sin(flex))
            let shoulder=socket+Vec2(0,drop(socket))-hips
            let shift=shoulder.rotated(by:radians).x
            let rest=(socket-hips).x+a.length*cos(a.restAngle*Angle.deg2rad)
                + b.length*cos((a.restAngle+b.restAngle)*Angle.deg2rad)
            // Preserve some of the air around a wide sleeve. At the
            // apex the near hand crosses onto the front of the thigh.
            let clearance=near ? -16 : 43+min(12,max(0,(sign*rest-50)*0.55))
            let target=rest+(sign*clearance-rest)*mix
            let ratio=min(0.90,max(-0.90,(target-shift)/max(1,reach.length)))
            let upright=(acos(ratio)-atan2(reach.y,reach.x))*Angle.rad2deg
            let upper=upright-a.restAngle-degrees+follow
            let palm=a.restAngle+b.restAngle+hand.restAngle
            let wrist=(90+sign*(near ? 4 : -3)-palm)*mix-degrees-upper-elbow+0.35*follow
            return [upper,elbow,wrist]
        }
    }

    /// A hand event has one clock for the upper arm, wrist and five
    /// digits. The exit pose is the next cut's entry pose. Do not
    /// inherit a gesture from another location, a walk or a busy hand.
    struct HandAct {
        typealias Event=DirectorBoard.Shot.HandBeat
        let start,end:Event
        let cut:Range<Int>
        let pace:DirectorBoard.Shot.HandPace?
        var keepGrip=false
        var pullsSlider:Bool { start == .release && end == .zipUp }
        var holdsSlider:Bool { start == .zipUp && end == .zipUp }
        var dropsSlider:Bool { start == .zipUp && end == .release }

        static func plan(_ board:DirectorBoard,_ cuts:[Range<Int>]) -> [Int:Self] {
            guard board.shots.count==cuts.count else { return [:] }
            var result=[Int:Self]()
            let changes=board.handTransitions
            for (i,gesture) in changes where !cuts[i].isEmpty {
                let carried=gesture.end == .zipUp && changes[i+1]?.start == .zipUp &&
                    cuts.indices.contains(i+1) && !cuts[i+1].isEmpty && cuts[i].upperBound==cuts[i+1].lowerBound
                result[i]=Self(start:gesture.start,end:gesture.end,cut:cuts[i],pace:board.shots[i].handPace,keepGrip:carried)
            }
            return result
        }

        struct Sample {
            let lift,fold,press,clench,follow,lead:Double
            let bends:[Double]?
            var fastened:Double? = nil
            var hand:DirectorStage.HandPose {
                if fastened != nil {
                    // Index and thumb meet first. The remaining digits wrap
                    // around the back of the tab without flattening on cloth.
                    return .init(curl:clench,spread:0.08*lift,pressure:0.2*press,bends:bends,pinch:press)
                }
                let gather=0.22*lead
                return .init(curl:max(clench,gather),spread:0.42*press+0.15*lift,pressure:0.28*press,bends:bends)
            }
        }

        /// Exact grips on the last fully open and first fully shut
        /// exposure. The editor and the clothing bake use the same pair.
        var travel:ClosedRange<Int>? {
            guard pullsSlider,
                  let first=cut.first(where:{ (sample($0).fastened ?? 0)>0 }),
                  let last=cut.first(where:{ sample($0).fastened==1 }),
                  first>cut.lowerBound,last>first else { return nil }
            return (first-1)...last
        }

        /// Preserve three distinct phases even when frame readback
        /// runs behind. The pose clock, including a hesitation, sets
        /// the landmarks. A very short cut may have no separate phases.
        var releaseFrames:[Int]? {
            guard dropsSlider,let lift=cut.first(where:{ sample($0).press<1 }),
                  let free=cut.first(where:{ sample($0).press==0 }),
                  let away=cut.first(where:{ sample($0).lift<=0.48 }),
                  lift>cut.lowerBound,lift<=free,free<away else { return nil }
            return [lift-1,free,away]
        }

        func sample(_ frame:Int) -> Sample {
            let rate,cap:Double
            switch pace {
            case .hesitant: (rate,cap)=(0.84,48)
            case .gradual: (rate,cap)=(0.81,43)
            case .swift: (rate,cap)=(0.32,end == .fist ? 8 : 12)
            case .sequential: (rate,cap)=(0.85,48)
            case nil: (rate,cap)=end == .fist ? (0.44,14) : (0.61,23)
            }
            let length=min(cap,max(1,Double(cut.count-1)*rate))
            let phase=min(1,max(0,Double(frame-cut.lowerBound)/length))
            func smooth(_ at:Double,_ a:Double,_ b:Double) -> Double {
                let u=min(1,max(0,(at-a)/(b-a)))
                return u*u*(3-2*u)
            }
            // Shared endpoint of the pull, hold and release. A silent
            // cut must not replay the reach or open the slider again.
            func pinch(_ grasp:Double,_ touch:Double,_ reach:Double,_ fold:Double,_ slide:Double) -> Sample {
                // The short fingers keep a loose hook through a reach.
                // Preserve the pinched and fully lowered shapes exactly.
                let open=[0.10,0.13,0.21,0.29,0.37]
                let arc=4*reach*(1-reach)
                let grip=[0.89,0.82,0.72,0.77,0.83]
                let bends=grip.indices.map { grip[$0]*grasp+open[$0]*arc*(1-grasp) }
                return Sample(lift:reach,fold:fold,press:touch,clench:0.79*grasp,follow:0,
                              lead:arc,bends:bends,fastened:slide)
            }
            if holdsSlider { return pinch(1,1,1,1,1) }
            if dropsSlider {
                // Start with exactly the same pad pressure, finger curls
                // and projected forearm as the closing exposure. Lift
                // the pads before drawing the wrist away from the tab.
                let span=min(length,pace == .swift ? 9 : pace == .gradual ? 29 : pace == .hesitant ? 36 : 19)
                let u=min(1,max(0,Double(frame-cut.lowerBound)/span))
                let wait=pace == .hesitant ? 0.28 : 0.08
                let touch=1-smooth(u,wait,wait+0.16)
                let curl=1-smooth(u,wait,wait+0.29)
                let reach=1-smooth(u,wait+0.13,1)
                let fold=1-smooth(u,wait+0.17,1)
                return pinch(curl,touch,reach,fold,1)
            }
            if pullsSlider {
                // One reversible reach, then a one-way change to the coat.
                // Pausing at the initial grip must not reopen the teeth.
                let duration:Double
                switch pace {
                case .swift: duration=24
                case .gradual,.hesitant: duration=67
                default: duration=43
                }
                let elapsed=Double(frame-cut.lowerBound)
                let span=max(1,min(duration,Double(cut.count-1)))
                // Bringing the hand down from collar to hip is a longer
                // journey than lifting it to the open tab. Give it about
                // a third of a single-shot gesture. Do not accelerate an
                // authored hesitation, swift tug or hold across the cut.
                let stretch:Double = keepGrip || pace == .hesitant || span<30 ? 1 : 0.862
                let clock=min(1,max(0,elapsed/span))
                let free=0.796
                let leave=free*stretch
                let u=clock<=leave ? clock/stretch : free+(clock-leave)*(1-free)/(1-leave)
                let engage=smooth(u,0.015,0.318),drop=keepGrip ? 0 : smooth(u,free,1)
                var reach=engage-drop
                var fold=smooth(u,0.054,0.312)-(keepGrip ? 0 : smooth(u,0.817,0.998))
                if pace == .hesitant {
                    let check=smooth(u,0.095,0.161)-smooth(u,0.202,0.308)
                    reach-=0.26*check
                    fold-=0.18*check
                }
                let touch=smooth(u,0.27,0.354)-(keepGrip ? 0 : smooth(u,0.744,0.828))
                let grasp=smooth(u,0.25,0.362)-(keepGrip ? 0 : smooth(u,0.742,0.84))
                let travel=smooth(elapsed,ceil(span*stretch*0.37),floor(span*stretch*0.733))
                return pinch(grasp,touch,reach,fold,travel)
            }
            // Put a small recoil between two voluntary pushes. The
            // wrist, elbow, fingers and contact shadow share this clock.
            let t:Double
            if pace == .hesitant,phase<1 {
                t=0.46*smooth(phase,0,0.26)-0.13*smooth(phase,0.28,0.42)
                    + 0.67*smooth(phase,0.51,1)
            } else { t=phase }
            // A sequential release finishes before raising the palm.
            // Reverse the two stages when closing from the chest.
            let chestT,gripT:Double
            if pace == .sequential,end == .chest {
                gripT=min(1,t/0.52)
                chestT=max(0,(t-0.52)/0.48)
            } else if pace == .sequential,start == .chest {
                chestT=min(1,t/0.48)
                gripT=max(0,(t-0.48)/0.52)
            } else { chestT=t;gripT=t }
            func amount(_ state:Event,_ up:Double,_ down:Double) -> Double {
                if start==end { return end==state ? 1 : 0 }
                if end==state { return up }
                return start==state ? 1-down : 0
            }
            let reach=amount(.chest,smooth(chestT,0.06,0.92),smooth(chestT,0.06,0.98))
            let elbow=amount(.chest,smooth(chestT,0.12,0.92),smooth(chestT,0.15,1))
            let palm=amount(.chest,smooth(chestT,0.56,1),smooth(chestT,0,0.33))
            let fist=amount(.fist,smooth(gripT,0,0.78),smooth(gripT,0.03,0.86))
            let settle=amount(.fist,smooth(gripT,0.19,1),smooth(gripT,0.12,1))
            let transient=4*reach*(1-reach)
            // Thumb unlocks first. The four fingers leave the palm
            // in sequence; a close runs from the little finger back
            // towards the thumb. Keep the exact authored cut endpoints.
            var bends:[Double]?
            if pace == .sequential,gripT>0,gripT<1 {
                let closing=end == .fist
                bends=(0..<5).map { index in
                    let delay=Double(closing ? 4-index : index)*0.16
                    let bend=smooth(gripT,delay,delay+0.36)
                    return closing ? bend : 1-bend
                }
            }
            return Sample(lift:reach,fold:elbow,press:palm,clench:fist,follow:settle,lead:transient,bends:bends)
        }
    }

    /// A fastener belongs to the measured jacket. Register both stops
    /// against the actual layer before touching a point or a joint.
    struct Fastening {
        static let failure=DirectionFailure("拉上拉链需要同一件可见的拉链外套、独立手腕和五指。请保留完整正面或侧前方原画。")
        static let tag="director:zip-up:"
        let act:HandAct
        let tab:Int
        let lower,upper,grip:Vec2
        let offsets:[(index:Int,delta:Vec2)]
        let gears:Range<Int>

        /// Two facing pad edges. Their endpoints follow the actual
        /// projected thumb and index, including in a mirrored drawing.
        static func pads(_ ink:VectorArt) -> (thumb:Vec2,index:Vec2)? {
            let i=ink.shapes.count-15
            guard i>=0 else { return nil }
            let a=ink.shapes[i].commands,b=ink.shapes[i+3].commands
            guard a.count==10,(12...13).contains(b.count),
                  case .quad(_,let u)=a[6],case .quad(_,let v)=b[b.count-5],u.distance(to:v)>0.1
            else { return nil }
            return (u,v)
        }

        /// Measure both stops before any wind, arm or torso key is applied.
        /// A saved pose can be checked against the same costume drawing.
        static func register(_ head:DirectorPortrait,rest:VectorArt) throws
        -> (tab:Int,lower:Vec2,upper:Vec2,offsets:[(index:Int,delta:Vec2)],gears:Range<Int>) {
            guard let spec=head.figure,spec.garment?.closure == .zip,(1...3).contains(spec.zipRevision ?? 0)
            else { throw Self.failure }
            let draft=FigureDraft(spec,head)
            func panel(_ open:Bool) throws -> (art:VectorArt,tab:Int,seam:Range<Int>,gears:Range<Int>) {
                let panel=draft.jacket(unfastened:open)
                let torso=try panel.part("躯干",0,402)
                let art=(head.view == .left ? torso.lookingLeft() : torso).art
                guard let tab=panel.pullTab,art.shapes.indices.contains(tab),
                      art.pointTopology==rest.pointTopology else { throw Self.failure }
                return (art,tab,panel.seam.fastener,panel.interlock)
            }
            let shut=try panel(false),unzip=try panel(true)
            guard shut.tab==unzip.tab,shut.seam==unzip.seam,shut.gears==unzip.gears,
                  shut.art.shapes.elementsEqual(rest.shapes,by:{ $0.commands==$1.commands })
            else { throw Self.failure }
            let original=PointEditing.points(in:rest),open=PointEditing.points(in:unzip.art)
            var deltas=[(Int,Vec2)]()
            for (i,p) in original.enumerated() where p.position != open[i].position {
                guard shut.seam.contains(p.ref.shape),!shut.gears.contains(p.ref.shape) else { throw Self.failure }
                deltas.append((i,open[i].position-p.position))
            }
            let path=LiveCloth.polygon(shut.art.shapes[shut.tab])
            let opened=LiveCloth.polygon(unzip.art.shapes[unzip.tab])
            guard !deltas.isEmpty,!path.isEmpty,!opened.isEmpty else { throw Self.failure }
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled {
                print("Online zip binding · \(deltas.count) points on \(shut.seam.count) seam shapes · \(rest.shapes.count-shut.seam.count) fixed")
            }
            #endif
            return (shut.tab,Rect.bounding(points:opened).center,Rect.bounding(points:path).center,deltas,shut.gears)
        }

        init(parts:[DirectorPart],coat:Layer,arm:Layer,clock:FrameClock,act:HandAct) throws {
            guard let head=parts.first(where:{ $0.joint=="头" })?.portrait,
                  let rest=coat.art,let chain=parts.first(where:{ $0.joint=="近臂" })?.limb,
                  let end=chain.end,let locked=act.cut.first(where:{ (act.sample($0).fastened ?? 0)>=0.35 }),
                  let fingers=arm.vectorArt(at:clock.seconds(locked)),fingers.shapes.count>=15 else { throw Self.failure }
            let seam=try Self.register(head,rest:rest)
            let first=fingers.shapes.count-15
            let thumb=Rect.bounding(points:LiveCloth.polygon(fingers.shapes[first+1]))
            let index=Rect.bounding(points:LiveCloth.polygon(fingers.shapes[first+4]))
            guard !thumb.isEmpty,!index.isEmpty else { throw Self.failure }
            let pad:Vec2
            if (2...3).contains(head.figure?.zipRevision ?? 0) {
                guard arm.tags.contains("director:pinching"),let pads=Self.pads(fingers) else { throw Self.failure }
                pad=pads.thumb.lerp(pads.index,0.5)
            } else { pad=thumb.center.lerp(index.center,0.60) }
            let axis=(end-chain.tip).normalized
            let vector=pad-chain.tip
            grip=Vec2(vector.dot(axis),vector.dot(Vec2(-axis.y,axis.x)))
            upper=seam.upper
            lower=seam.lower
            guard grip.x>3,lower.y-upper.y>16 else { throw Self.failure }
            self.act=act
            tab=seam.tab
            offsets=seam.offsets
            gears=seam.gears
        }

        /// Only insert keys while the slider is moving. Existing holds on
        /// the hem and every sampled key of the wind or bow are retained.
        func bake(_ layer:inout Layer,clock:FrameClock) throws {
            guard let base=layer.art else { throw Self.failure }
            let old=layer.pointAnimation,rest=PointEditing.points(in:base).map(\.position)
            guard let travel=act.travel else { throw Self.failure }
            let first=travel.lowerBound+1,last=travel.upperBound
            var times=Set(old?.keys.map(\.time) ?? [])
            for f in travel { times.insert(clock.seconds(f)) }
            guard !rest.isEmpty,times.count<=1_000_000/rest.count else { throw Self.failure }
            var track=VectorPointAnimation(art:base),bounds=layer.bounds
            var previous=0
            for t in times.sorted() {
                try Task.checkCancellation()
                let frame=Int((t*clock.rate).rounded())
                var key:VectorPointKey
                if let old,old.keys.indices.contains(previous),old.keys[previous].time==t {
                    key=old.keys[previous]
                    previous+=1
                } else {
                    let positions=old?.positions(at:t) ?? rest
                    let still=previous==0 || old?.keys[previous-1].hold != false
                    key=VectorPointKey(time:t,positions:positions,easing:.linear,hold:frame>=last && still)
                }
                if frame>=first-1 && frame<last { key.hold=false }
                if frame<last {
                    guard let z=act.sample(frame).fastened else { throw Self.failure }
                    for (i,delta) in offsets { key.positions[i]+=delta*(1-z) }
                    if frame==first-1 {
                        guard let open=base.replacingPositions(key.positions) else { throw Self.failure }
                        bounds=bounds.union(open.bounds)
                    }
                }
                track.keys.append(key)
            }
            try track.validate(for:base)
            layer.pointAnimation=track
            layer.bounds=bounds
            layer.tags.append(Self.tag+"\(tab):\(first-1):\(last)")
            if !gears.isEmpty { layer.tags.append("director:teeth:\(gears.lowerBound):\(gears.upperBound)") }
        }
    }

    /// Sample from the director's expression landmarks. The gaze acquires
    /// its target first. The head answers, the rib cage catches up, and
    /// the weight of the arm arrives at the wrist last. No phase is
    /// integrated from a previous render, so seeking is deterministic.
    struct Reaction {
        typealias Mood=FilmAgentStory.DrawnMood
        let beat:FilmAgentStory.FacePhrase
        let gain:Double
        let resting:Bool
        let entry:Sample?

        struct Accent {
            let nod,lean,breath,open:Double
            init(_ mood:Mood,smile:DirectorBoard.Shot.FaceBeat.Smile?) {
                switch mood {
                case .neutral:   (nod,lean,breath,open) = (0,0,0,0)
                case .surprised: (nod,lean,breath,open) = (-6.8,-2.8,0.026,2.8)
                case .worried:   (nod,lean,breath,open) = (6.0,1.7,-0.024,0.5)
                case .happy:
                    switch smile {
                    case .laugh: (nod,lean,breath,open) = (-8.6,-1.9,-0.033,3.1)
                    case .bright: (nod,lean,breath,open) = (-5.3,0.8,-0.026,2.1)
                    default: (nod,lean,breath,open) = (-3.6,1.1,-0.020,1.3)
                    }
                case .angry:     (nod,lean,breath,open) = (3.1,3.2,0.015,2.2)
                }
            }
        }
        struct Sample {
            let nod,lean,stretch,shoulder,elbow,wrist:Double
        }
        func sample(_ f:Int) -> Sample {
            let start=beat.cut.lowerBound,end=beat.cut.upperBound-1
            let length=beat.peak-start
            let delay=min(4,max(1,length/4))
            let lead=min(4,max(0,length/3))
            let a=Accent(beat.first,smile:beat.smile),b=Accent(beat.last,smile:beat.smile)
            func ease(_ l:Int,_ r:Int) -> Double {
                let x=min(1,max(0,Double(f-l)/Double(max(1,r-l))))
                return x*x*(3-2*x)
            }
            func channel(_ first:Double,_ last:Double,_ lag:Int,_ prep:Double,_ previous:Double?) -> Double {
                let hit=min(beat.settle-2,beat.peak+lag)
                let lift=min(hit-1,start+lead+lag)
                let wait=min(beat.settle-2,max(hit,beat.hold+lag))
                // On a held smile the mouth, jaw and projected pitch
                // share a settle frame. Stagger the start and the peak
                // without dragging the lips after their final drawing.
                let rest=min(end-1,beat.settle+(resting ? 0 : lag))
                let load=previous==nil && lead>=3 ? prep*ease(start+lag,lift) : 0
                let target=ease(lift,hit)
                let answer=ease(wait,rest)
                let release=resting ? 1 : 1-ease(rest,end)
                let intensity=beat.first==beat.last ? 0.52 : 0.77
                let arrive=first*(target-load*(1-target))
                // The previous drawing already includes the previous
                // lens gain. Preserve it in character space on the cut.
                let retained=(previous ?? 0)*(1-target)
                return retained+gain*release*(arrive*(1-answer)+last*intensity*answer)
            }
            let nod=channel(a.nod,b.nod,0,0.14,entry?.nod)
            let lean=channel(a.lean,b.lean,delay,0.08,entry?.lean)
            let rise=channel(a.breath,b.breath,delay,0.08,entry.map { $0.stretch-1 })
            let arm=channel(a.open,b.open,delay+1,0,entry?.shoulder)
            let elbow=channel(a.open,b.open,delay+2,0,entry?.elbow)
            let wrist=channel(a.open,b.open,delay+3,0,entry?.wrist)
            return Sample(nod:nod,lean:lean,stretch:1+rise,
                          shoulder:arm,elbow:elbow,wrist:wrist)
        }
    }

    /// The far sleeve passes behind the coat. Measure the exposed edge
    /// over the wrist and cuff, in the same coordinates as the bind pose.
    /// A wider hem needs a slightly more open resting shoulder.
    struct RestArms {
        let side,open:Double
        let flex:Double
        init?(_ parts:[DirectorPart]) {
            guard let face=parts.first(where:{ $0.joint=="头" })?.portrait,let person=face.figure,
                  let far=parts.first(where:{ $0.joint=="远臂" }),let limb=far.limb,
                  let near=parts.first(where:{ $0.joint=="近臂" }),let leading=near.limb,
                  let cuff=parts.first(where:{ $0.joint=="远袖口" })?.art.bounds,
                  abs(far.pivot.x-near.pivot.x)>10 else { return nil }
            let outward=far.pivot.x>near.pivot.x ? 1.0 : -1.0
            let ray=limb.tip-far.pivot
            guard ray.y>60,cuff.width>0 else { return nil }
            let low=min(cuff.center.y,limb.tip.y)-3,high=max(cuff.maxY,limb.tip.y)+4
            var edge = -Double.infinity
            for layer in parts where layer.joint=="躯干" || layer.joint=="腰封" {
                for shape in layer.art.shapes {
                    let line=LiveCloth.polygon(shape)
                    guard var a=line.last else { continue }
                    for b in line {
                        defer { a=b }
                        if (low...high).contains(b.y) { edge=max(edge,b.x*outward) }
                        for y in [low,high] where (a.y<y) != (b.y<y) {
                            let x=a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y)
                            edge=max(edge,x*outward)
                        }
                    }
                }
            }
            // The sleeve can overlap the silhouette, but the centre
            // of the wrist must still read above the emerging fingers.
            let gap=min(7,max(3,cuff.width*0.20))
            let goal=max(0,edge+gap-min(limb.tip.x*outward,cuff.center.x*outward))
            let angle=atan2(ray.x*outward,ray.y)
            let target=asin(min(1,max(-1,(ray.x*outward+goal)/ray.length)))
            side=outward
            open=min(9,max(0,(target-angle)*Angle.rad2deg))

            // Measure the flexion that the artist has already drawn.
            // Rotate the near elbow away from the jacket, letting the
            // palm overlap the near thigh. Leave the far cuff exposed.
            let upper=leading.hinge-near.pivot,lower=leading.tip-leading.hinge
            if face.threeQuarter != nil,let form=person.form,upper.y>20,lower.y>20 {
                let a=atan2(outward*upper.x,upper.y),b=atan2(outward*lower.x,lower.y)
                let weight=Double(abs(person.stance)),tilt=Double(abs(form.lean ?? 0))
                let bend=(person.stance==0 ? 18.0 : 31.0)+min(11,1.1*weight+0.7*tilt)
                let slack=person.cut == .wrap ? 15.0 : 31.0
                flex=min(slack,max(0,bend-(b-a)*Angle.rad2deg))
            } else { flex=0 }
        }

        /// A small change of weight reaches the elbow and then the hand.
        /// All channels settle to the same pose on both sides of a cut.
        func rotations(near:Bool,phase:Double,lookingBack:Bool=false) -> [Double] {
            func ease(_ delay:Double) -> Double {
                guard phase>delay,phase<1 else { return 0 }
                let a=sin(Double.pi*(phase-delay)/(1-delay))
                return a*a
            }
            let outward=near ? -side : side
            // During a glance behind, counter the head with the near
            // arm. The trailing wrist must clear the hem as it settles.
            let shoulder=(lookingBack ? (near ? 6.4 : 2.9) : (near ? 0.82 : 0.68))*ease(0)
            let elbow=(lookingBack ? (near ? 7.2 : 2.2) : (near ? 0.97 : 0.62))*ease(0.10)
            let wrist=(lookingBack ? 2.3 : 0.47)*ease(0.21)
            if near,flex>0 {
                let bias=lookingBack ? 0 : min(1,flex/9)
                let carry=0.32*flex+shoulder+0.7*bias*ease(0)
                let forearm=flex+elbow+2.1*bias*ease(0.10)
                let hand=0.46*flex+wrist+1.4*bias*ease(0.21)
                return [side*carry,-side*forearm,side*hand]
            }
            return [-outward*((near ? 0 : open)+shoulder),outward*elbow,-outward*wrist]
        }
    }

    // Recognize only the original projected pattern. A repaired or
    // user-edited collar must not pick up the wrong moving stitches.
    struct CollarRig {
        var eyelets=[Int]()
        var tails:Range<Int> = 0..<0
        var accessory:Range<Int> = 0..<0
        var secondEnd:Int?
    }
    static func collarRig(_ art:VectorArt,portrait:DirectorPortrait) -> CollarRig {
        guard let figure=portrait.figure,figure.cut != .wrap,let g=figure.garment,
              g.collar == .hood || g.neckwear != nil,let style=g.collar,
              portrait.view != .back else { return CollarRig() }
        let draft=FigureDraft(figure,portrait)
        let panel=FigurePanel(draft.nib,draft.spine)
        let rig=draft.dress(panel,g,style)
        guard let part=try? panel.part("衣领",0,7) else { return CollarRig() }
        let expected=portrait.view == .left ? part.lookingLeft().art : part.art
        guard art.shapes.elementsEqual(expected.shapes,by:{ $0.commands==$1.commands }) else { return CollarRig() }
        return rig
    }

    /// Return the contact-free fist drawn in the same wrist space as
    /// the open hand. Match both the declared axes and individual brush
    /// paths. A recolour may use the drawing, a retouched finger may not.
    static func foldedHand(_ arm:DirectorPart,head:DirectorPortrait?,pinch:Bool=false) -> [Vec2]? {
        guard let head,let figure=head.figure,head.style != nil,head.view != nil,
              (try? head.check()) != nil,let digits=arm.fingers,
              arm.joint=="近臂" || arm.joint=="远臂" else { return nil }
        let near=arm.joint=="近臂"
        let draft=FigureDraft(figure,head)
        // Locate the hand from its own suffix. Older cuffs and sleeve
        // patterns have different numbers of contours before the palm.
        let project=draft.sleeve(near).panel.project
        let open=FigurePanel(draft.nib,project)
        let closed=FigurePanel(draft.nib,project)
        let dorsal=near != draft.back
        let axes=draft.fingers(open,dorsal:dorsal,folded:false)
        if pinch && (!dorsal || !near || !(2...3).contains(figure.zipRevision ?? 0)) { return nil }
        _=draft.fingers(closed,dorsal:dorsal,folded:true,pinch:pinch)
        let flip=head.view == .left
        let first=arm.art.shapes.count-open.rows.count
        guard first>=0,open.rows.count==closed.rows.count,
              digits==axes.map({ a in
                  let axis=flip ? a.mirrored : a
                  return DirectorPart.Finger(first:axis.first+first,count:axis.count,base:axis.base,tip:axis.tip)
              }),
              let expected=try? open.part(arm.joint,0,72),
              let bent=try? closed.part(arm.joint,0,72) else { return nil }
        let model=flip ? expected.lookingLeft() : expected
        guard arm.art.shapes[first...].elementsEqual(model.art.shapes,
                  by:{ $0.commands==$1.commands }) else { return nil }
        var pose=arm.art
        pose.shapes.replaceSubrange(first...,with:(flip ? bent.lookingLeft() : bent).art.shapes)
        let points=PointEditing.points(in:pose)
        guard points.map(\.ref)==PointEditing.points(in:arm.art).map(\.ref) else { return nil }
        return points.map(\.position)
    }

    /// The sleeve outline, palm and five outer finger contours are enough
    /// to cast a single silhouette. Use only the original figure pattern.
    /// An edited hand or a custom arm may have quite different paint order.
    static func armShadow(_ part:DirectorPart,head:DirectorPortrait,arm:Layer,tint:String) throws -> Layer? {
        guard part.joint=="近臂",let figure=head.figure,head.style != nil,head.view != nil,
              arm.kind == .vector,arm.visible,arm.maskStencils.isEmpty,!arm.hasVisualEffects,
              arm.boundBoneIDs.count==3,arm.bindingMode == .smooth,arm.weightOverrides != nil,
              !arm.hasCurvers,!arm.hasPoseOffsets,arm.flexibleBoneCount==nil,arm.pinOverlayCount==nil,
              let ink=arm.art,let fingers=part.fingers,fingers.count==5,
              let first=fingers.map(\.first).min(),first>5,(try? head.check()) != nil,
              let drawn=try? FigureDraft(figure,head).arm(true).first else { return nil }
        let pattern=head.view == .left ? drawn.lookingLeft() : drawn
        guard pattern.pivot==part.pivot,pattern.fingers==fingers,
              pattern.art.shapes.elementsEqual(ink.shapes,by:{ $0.commands==$1.commands }),
              ink.shapes.allSatisfy({ $0.opacity==1 && $0.liquidMode == .normal && $0.bucketRole==nil }) else { return nil }
        let keep=Set([0,first-5]+fingers.map(\.first))
        let silhouettes=ink.shapes.indices.filter(keep.contains).map { i -> VectorShape in
            var solid=VectorShape(fillHex:tint,commands:ink.shapes[i].commands)
            solid.pointRig=ink.shapes[i].pointRig
            return solid
        }
        let art=VectorArt(shapes:silhouettes)
        // Skinning samples the *original* mesh, even though most internal
        // marks (nails, highlights and folds) have been removed.
        var shade=DirectorStage.vector(arm.name+" · 衣上投影",[], -1)
        shade.bindingMode=arm.bindingMode
        shade.boundBoneIDs=arm.boundBoneIDs
        shade.weightOverrides=arm.weightOverrides
        shade.pivot=arm.pivot
        shade.bounds=arm.bounds
        shade.art=art
        shade.tags=["director:arm-shadow"]
        let points=PointEditing.points(in:ink)
        let slots=points.indices.filter { keep.contains(points[$0].ref.shape) }
        guard slots.count==PointEditing.points(in:art).count else { return nil }
        if let tracks=arm.smartShapes {
            let index=Dictionary(uniqueKeysWithValues:slots.enumerated().map { ($1,$0) })
            var curves=[SmartShapeTrack]()
            for track in tracks {
                var stops=[SmartShapeStop]()
                for stop in track.stops {
                    var next=stop
                    next.indices=[]
                    next.deltas=[]
                    for (j,delta) in zip(stop.indices,stop.deltas) {
                        if let slot=index[j] { next.indices.append(slot);next.deltas.append(delta) }
                    }
                    // Dropping one stop would change the neighbouring
                    // interpolation. Preserve a zero sample at its angle.
                    if next.indices.isEmpty { next.indices=[0];next.deltas=[.zero] }
                    stops.append(next)
                }
                curves.append(.init(driver:track.driver,topology:art.pointTopology,stops:stops))
            }
            shade.smartShapes=curves
        }
        if let motion=arm.pointAnimation {
            guard motion.clothLayout==nil else { return nil }
            var copy=VectorPointAnimation(art:art)
            for key in motion.keys {
                try Task.checkCancellation()
                guard key.positions.count==points.count else { return nil }
                var reduced=key
                reduced.positions=slots.map { key.positions[$0] }
                copy.keys.append(reduced)
            }
            guard let bounded=try DirectorStage.edgeMotion(copy,compact:true),
                  (try? bounded.validate(for:art)) != nil else { return nil }
            shade.pointAnimation=bounded
        }
        return shade
    }

    /// A sleeve is only eligible while its construction lines still match
    /// the draft. Recolours are fine. Redrawn arms keep ordinary skinning.
    struct Sleeve {
        let axis:Vec2
        let shapeCount:Int
        let folds:[Range<Int>]
        let roots:[Vec2]
        let fullness:Double

        init?(_ piece:DirectorPart,head:DirectorPortrait?) {
            guard ["近臂","远臂"].contains(piece.joint),let limb=piece.limb,
                  let head,head.view != nil,head.style != nil,let spec=head.figure,
                  (try? head.check()) != nil else { return nil }
            let (panel,groups)=FigureDraft(spec,head).sleeve(piece.joint=="近臂")
            guard let draft=try? panel.part(piece.joint,0,72) else { return nil }
            let flip=head.view == .left
            let model=flip ? draft.lookingLeft() : draft
            func at(_ x:Int,_ y:Int) -> Vec2 {
                let p=panel.at(x,y)
                return flip ? Vec2(-p.x,p.y) : p
            }
            let prefix=piece.art.shapes.prefix(model.art.shapes.count)
            guard model.pivot==piece.pivot,limb.hinge==at(0,371),limb.tip==at(0,681),
                  prefix.elementsEqual(model.art.shapes,by:{ $0.pointRig==nil && $0.commands==$1.commands })
            else { return nil }
            axis=((limb.hinge-piece.pivot).normalized+(limb.tip-limb.hinge).normalized).normalized
            shapeCount=prefix.count
            folds=groups
            let outward=panel.reverseCloth.isEmpty ? 46 : -46
            roots=[at(outward,360)-limb.hinge,at(-outward,385)-limb.hinge]
            let slack:Double=spec.cut == .wrap ? 1.25 : spec.cut == .flight ? 1.1 : 1
            fullness=slack*(spec.garment?.compliance ?? 1)
        }

        /// Design in the frame halfway between upper arm and forearm.
        /// x is positive on the compressed side, regardless of facing.
        func offset(shape:Int,radial:Vec2,blend:Double,degrees:Double) -> Vec2 {
            let half=min(120,max(-120,degrees))*Angle.deg2rad*0.5
            let c=cos(half),s=abs(sin(half))
            let across=axis.perpendicular*(degrees>0 ? 1 : -1)
            let x=radial.dot(across),y=radial.dot(axis)
            let distance=abs(y)
            let turn=min(1,abs(degrees)/90)
            let pressure=turn*turn*(3-2*turn)
            let target:Vec2
            if let slot=folds.firstIndex(where:{ $0.contains(shape) }) {
                let root=roots[slot]
                let edge=root.dot(across),rise=root.dot(axis)
                // Keep the loop open on the inside. On the stretched
                // side taper the trace almost to a point.
                let depth=edge>0 ? 1+pressure*fullness : 1-0.97*pressure
                let width=edge>0 ? 1+pressure*0.16 : 1-0.95*pressure
                let start=edge*(1+(edge>0 ? 0.24 : 0.05)*pressure)
                let u=start+(x-edge)*depth
                let v=rise*(1-0.6*pressure)+(y-rise)*width
                target=across*u+axis*v
            } else {
                // Cross-sections on the inside would pass through each
                // other at y = x tan(half). Ease into the meeting point
                // instead. On the outside roll over a rounded elbow.
                let meet=max(0,x)*s/c
                let span=max(distance,meet+7)
                let v=y*(c-s*x/span)
                let q=min(1,distance/17)
                let round=q*q*(3-2*q)
                let u=x>0 ? c*x+s*(distance+0.78*max(0,meet-distance))
                    : x+round*((c-1)*x+s*distance)
                target=across*u+axis*v
            }
            // In this frame the mesh blends rotations -half and +half.
            // Invert that blend so the renderer applies skinning once.
            let b=(2*blend-1)*sin(half)
            return (target*c-target.perpendicular*b)/(c*c+b*b)-radial
        }
    }

    /// The clavicle rises with the arm. One turn drives two sets of
    /// editable points, on opposite sides of the sleeve seam. Neither
    /// moves the skeleton (which may already be solving a hand contact).
    struct Shoulder {
        static let tag="director:shoulder-drape"
        let pivot,elbow:Vec2
        let driver:UUID
        let cut:Cut
        let ease,unit:Double
        var side:Double { pivot.x<0 ? -1 : 1 }

        struct Seam {
            var fastener:Range<Int> = 0..<0
            var button:Range<Int> = 0..<0
            var buttonPin:Vec2 = .zero
            var badge:Range<Int> = 0..<0
            var pin:Vec2 = .zero
        }

        static func registration(_ head:DirectorPortrait,_ layer:Layer) -> Seam? {
            guard let spec=head.figure,let art=layer.art else { return nil }
            let panel=FigureDraft(spec,head).jacket()
            guard let draft=try? panel.part("躯干",0,402) else { return nil }
            let torso=head.view == .left ? draft.lookingLeft() : draft
            guard torso.pivot==layer.pivot,art.shapes.elementsEqual(torso.art.shapes,by:{
                $0.pointRig==nil && $0.commands==$1.commands
            }) else { return nil }
            var seam=panel.seam
            if head.view == .left {
                seam.pin.x = -seam.pin.x
                seam.buttonPin.x = -seam.buttonPin.x
            }
            return seam
        }

        // Smooth start so idle arm swing does not pump the neckline.
        // A lateral raise opens the armhole more than a forward reach.
        private func pull(_ angle:Double) -> (lift:Double,slide:Double,fold:Double) {
            let turn=angle*Angle.deg2rad
            let opening=max(0,-sin(turn)*side)
            let t=min(1,abs(angle)/108)
            let amount=t*t*(3-2*t)
            let loose:Double=cut == .wrap ? 22 : cut == .flight ? 16 : 10
            return ((31+opening*10)*amount,side*(13*opening-5)*amount,(loose+ease*0.65)*amount)
        }

        /// Pre-rotate the pull into the upper bone's rest space. Its
        /// seam and outer plane rise first. The slack on the underside
        /// trails them, even when the arm crosses to the other side.
        private func cap(_ point:Vec2,_ angle:Double) -> Vec2 {
            let radial=point-pivot
            let arm=elbow-pivot
            let height=radial.dot(arm)/arm.dot(arm)
            let t=max(0,min(1,(0.56-height)/0.39))
            guard t>0 else { return .zero }
            let turn=angle*Angle.deg2rad
            let q=radial.rotated(by:turn)
            let delta=pull(angle)
            let underside=max(0,min(1,0.35+q.y/(unit*105)))
            // A fitted sleeve has less material below the joint. In
            // abduction let its lower seam follow the socket instead
            // of lifting the entire narrow cross-section clear of it.
            let lateral=max(0,-sin(turn)*side)
            let fitted=max(0,-ease*0.1)
            let retain=0.52*lateral*fitted*underside
            let y = -delta.lift*(1-retain)+delta.fold*underside
            let shift=Vec2(delta.slide,y)*unit
            return shift.rotated(by:-turn)*(t*t*(3-2*t))
        }

        /// Carry the pull from the armhole diagonally down to the ribs.
        /// Taper to zero before reaching the centre fastening, neck or
        /// belt so both arms and a separately animated hem can coexist.
        private func chest(_ point:Vec2,_ angle:Double,waist:Vec2) -> Vec2 {
            let depth=(point.y-pivot.y)/(waist.y-pivot.y)
            guard depth<0.95 else { return .zero }
            let across=(point.x-waist.x*max(0,depth))*side/abs(pivot.x)
            let u=max(0,min(1,(across-0.27)/0.68))
            let v=max(0,min(1,(0.95-depth)/0.62))
            let neckline=max(0,min(1,(0.42+depth)*5))
            let w=u*u*(3-2*u)*v*v*(3-2*v)*neckline
            let delta=pull(angle)
            let tension=max(0,min(1,depth*3))
            let dx=delta.slide+side*delta.fold*tension
            let dy = -delta.lift*(1+0.75*tension)
            let amount:Double=unit*w
            return Vec2(dx*amount,dy*amount)
        }

        func track(_ art:VectorArt,waist:Vec2?=nil,seam:Seam=Seam()) -> SmartShapeTrack? {
            let points=PointEditing.points(in:art)
            let angles:[Double]=[-180,-150,-120,-90,-60,-30,30,60,90,120,150,180]
            var stops=[SmartShapeStop]()
            for angle in angles {
                var indices=[Int](),offsets=[Vec2]()
                for (i,p) in points.enumerated() {
                    let d:Vec2
                    if let waist {
                        let anchor:Vec2
                        // A travelling slider is attached to both sides of
                        // the placket. Shoulder ease stops at its taped edges.
                        if seam.fastener.contains(p.ref.shape) { continue }
                        if seam.button.contains(p.ref.shape) { anchor=seam.buttonPin }
                        else if seam.badge.contains(p.ref.shape) { anchor=seam.pin }
                        else { anchor=p.position }
                        d=chest(anchor,angle,waist:waist)
                    }
                    else { d=cap(p.position,angle) }
                    if d.length<0.0001 { continue }
                    indices.append(i)
                    offsets.append(d)
                }
                guard !indices.isEmpty else { return nil }
                stops.append(.init(angle:angle,indices:indices,deltas:offsets,strength:1,easing:.linear))
            }
            return .init(driver:driver,topology:art.pointTopology,stops:stops)
        }
    }

    /// The middle metacarpal stands proud of the outside knuckles.
    /// Project that arch around the wrist-to-palm axis during a free wave.
    /// Handedness comes from the ink so a reflected view uses the same roll.
    struct WristTurn {
        static let tag="director:wrist-turn"
        let palmShapes:Range<Int>
        let wrist,along,across:Vec2
        let length,radius:Double
        let dorsal:Bool
        let digits:[DirectorPart.Finger]

        init?(_ arm:DirectorPart,head:DirectorPortrait?) {
            guard arm.joint=="近臂",let limb=arm.limb,let palm=limb.end,
                  let head,head.style != nil,let view=head.view,let figure=head.figure,
                  (try? head.check()) != nil,let fingers=arm.fingers,fingers.count==5 else { return nil }
            let draft=FigureDraft(figure,head)
            let panel=FigurePanel(draft.nib,draft.sleeve(true).panel.project)
            let axes=draft.hand(panel,near:true)
            let first=arm.art.shapes.count-panel.rows.count
            guard first>=0,let start=axes.map(\.first).min(),start>0,
                  let part=try? panel.part(arm.joint,0,72) else { return nil }
            let flip=view == .left
            let model=flip ? part.lookingLeft() : part
            func spot(_ y:Int) -> Vec2 {
                let p=panel.at(0,y)
                return flip ? Vec2(-p.x,p.y) : p
            }
            // Match the entire painted hand, including the thumb web and
            // palm. Keep a user's edits and allow recolouring or a new cuff.
            guard limb.tip==spot(681),palm==spot(742),
                  arm.art.shapes[first...].elementsEqual(model.art.shapes,by:{
                      $0.pointRig==nil && $0.commands==$1.commands
                  }),
                  fingers==axes.map({ f in
                      let a=flip ? f.mirrored : f
                      return DirectorPart.Finger(first:a.first+first,count:a.count,base:a.base,tip:a.tip)
                  }) else { return nil }
            let span=fingers[4].base-fingers[1].base
            let axis=palm-limb.tip
            let side=axis.normalized.perpendicular
            let width=span.dot(side)
            guard axis.length>1,abs(width)>1 else { return nil }
            wrist=limb.tip
            along=axis.normalized
            across=width>0 ? side : side*(-1)
            radius=abs(width)*0.5
            length=axis.length
            palmShapes=first..<(first+start)
            dorsal = !draft.back
            digits=fingers
        }

        /// At the seam the palm and the finger root use one continuous
        /// surface. Further along each digit its centre turns in depth,
        /// while the cylindrical pad retains most of its thickness.
        func project(_ p:Vec2,digit:Int?,angle:Double) -> Vec2 {
            guard angle != 0 else { return p }
            let local=p-wrist
            let y=local.dot(along)/length
            guard y>0 else { return p }
            let t=min(1,y/0.83)
            let weight=t*t*(3-2*t)
            let x=local.dot(across)/radius
            var center=x,depth=0.0
            if let digit {
                let finger=digits[digit]
                let axis=finger.tip-finger.base
                let u=max(0,min(1,(p-finger.base).dot(axis)/axis.dot(axis)))
                let s=min(1,u*3)
                let round=s*s*(3-2*s)
                let core=(finger.base+axis*u-wrist).dot(across)/radius
                center+=(core-x)*0.78*round
                // The thumb lies on the volar side. Let it pass behind
                // the index on a dorsal turn and in front on a palm view.
                depth=(digit==0 ? -0.34 : -0.08)*round
            }
            let offset=max(-1.45,min(1.45,center+0.24))
            let arch=(0.26-0.16*offset*offset+depth)*(dorsal ? 1 : -1)
            let projected=center*(cos(angle)-1)-arch*sin(angle)
            return p+across*(radius*weight*projected)
        }

        /// A nail sits on the outer surface of the last phalanx. Its
        /// glint moves toward the turning edge and narrows with the plane.
        /// Measure each one after the fingers have spread and curled.
        func nails(_ groups:[[Int]],on ink:inout [Vec2],angle:Double) {
            guard dorsal,angle != 0 else { return }
            let slide = -0.078*radius*sin(angle)
            let narrow=cos(angle)-1
            for indices in groups where !indices.isEmpty {
                let center=indices.reduce(0.0) { $0+ink[$1].dot(across) }/Double(indices.count)
                for i in indices {
                    let x=ink[i].dot(across)-center
                    ink[i]=ink[i]+across*(slide+narrow*x)
                }
            }
        }
    }

    /// Normalized acting time shared by the three arm channels, the gaze
    /// and the finger fan. A held key never depends on playback history.
    struct Wave {
        static let tag="director:figure-wave-v1"
        let phase:Double
        let gain:Double

        private func ease(_ start:Double,_ end:Double) -> Double {
            let t=max(0,min(1,(phase-start)/(end-start)))
            return t*t*(3-2*t)
        }
        private func window(_ a:Double,_ b:Double,_ c:Double,_ d:Double) -> Double {
            ease(a,b)*(1-ease(c,d))
        }
        private var lift:Double { window(0.07,0.34,0.72,0.96) }
        private var bend:Double { window(0.11,0.37,0.68,0.92) }
        private var beat:Double { window(0.28,0.39,0.67,0.80) }
        private var rhythm:Double { (phase-0.33)*8*Double.pi }
        // Turn edge-on during the lift, open at the greeting, then
        // reverse the roll on each change of direction. A lighter cue
        // attenuates both the arm swing and the turn of the palm.
        var wristRoll:Double {
            let lift=49*window(0.035,0.205,0.24,0.385)
            let swing=beat*(12+24*cos(rhythm-0.48))
            let release=42*window(0.69,0.815,0.845,0.99)
            return (lift+swing+release)*gain*Angle.deg2rad
        }
        var watch:Double { window(0,0.14,0.76,1)*gain }
        var nod:Double { (2.2*window(0,0.07,0.08,0.2)-4.8*window(0.1,0.32,0.52,0.9))*gain }
        var balance:Double { (2*window(0,0.08,0.1,0.23)-4.5*window(0.14,0.38,0.63,1))*gain }
        var spread:Double { gain*window(0.16,0.37,0.68,0.94)*(0.88+0.12*beat*sin(rhythm-0.8)) }

        // The index opens first. Ring and little fingers release later,
        // catch up to the swing and close first on the way down. Keep
        // every pad below the onset of the folded drawing during a wave.
        var bends:[Double]? {
            guard gain>0,phase>0,phase<1 else { return nil }
            func bend(_ offset:Double,_ gather:Double,_ loose:Double) -> Double {
                let up=window(0,0.10,0.12+offset,0.27+offset)
                let down=window(0.76-offset,0.88-offset,0.90,1)
                let open=window(0.15+offset,0.34+offset,0.67-offset,0.82-offset)
                let follow=1+0.32*beat*sin(rhythm-0.74-offset*10)
                return gain*(gather*(0.91*up+down)+loose*open*follow)
            }
            return [bend(0.025,0.20,0.065),bend(0,0.21,0.036),bend(0.027,0.28,0.078),
                    bend(0.050,0.35,0.125),bend(0.083,0.43,0.195)]
        }

        /// Aim in the actor's local sagittal plane. Rest angles differ
        /// with stance and facing. Convert back to relative rotations so
        /// a change in shoulder slope cannot double the wrist swing.
        func rotations(_ arm:[Bone],actor:Int) -> [Double] {
            guard arm.count==3,phase>0,phase<1 else { return [0,0,0] }
            let side=actor==0 ? 1.0 : -1.0
            let shoulder=actor==0 ? arm[0].restAngle : 180-arm[0].restAngle
            let elbow=side*arm[1].restAngle
            let wrist=side*arm[2].restAngle
            let upper=25+42*(1-gain)+2.2*beat*sin(rhythm+0.4)*gain
            let lower = -61+68*(1-gain)+10*beat*sin(rhythm)*gain
            let palm = -84+73*(1-gain)+26*beat*sin(rhythm-0.62)*gain
            let drawBack=5.5*window(0,0.07,0.08,0.18)*gain
            let follow=12*window(0.08,0.2,0.21,0.33)-8*window(0.76,0.87,0.89,1)
            return [side*((upper-shoulder)*lift+drawBack),
                    side*(lower-upper-elbow)*bend,
                    side*((palm-lower-wrist)*window(0.19,0.38,0.72,0.95)+follow*gain)]
        }
    }
}

/// Draft garment patterns at four times stage resolution. A panel and all
/// of its seams, joints and digit landmarks use exactly the same mapping.
private final class FigurePanel {
    let project:(Vec2)->Vec2
    var rows=[String]()
    var seam=DirectorFigure.Shoulder.Seam()
    var pullTab:Int?
    var interlock=0..<0
    /// Draft the outside of each sleeve on the outside of its own
    /// arm. Fingers use the hand projection and remain opposable.
    var reverseCloth=0..<0
    func cloth(_ v:Vec2) -> Vec2 {
        project(reverseCloth.isEmpty ? v : Vec2(-v.x,v.y))
    }
    var badgeMap:((Vec2)->Vec2)?
    var stitchMap:((Vec2)->Vec2)?
    var stitches:Range<Int> = 0..<0
    var buttonMap:((Vec2)->Vec2)?
    let nib:DirectorPen.Nib
    init(_ nib:DirectorPen.Nib,_ project:@escaping (Vec2)->Vec2) { self.nib=nib; self.project=project }
    func at(_ x:Int,_ y:Int) -> Vec2 { project(Vec2(Double(x),Double(y))) }
    func fill(_ hex:String,_ path:String) {
        rows.append(hex+" M "+path+" Z")
    }
    func line(_ hex:String,_ x:Int,_ y:Int,_ a:Int,_ b:Int,_ u:Int,_ v:Int,_ width:Int) {
        fill(hex,nib.stroke(x,y,a,b,u,v,width))
    }
    func accent(_ hex:String,_ x:Int,_ y:Int,_ a:Int,_ b:Int,_ u:Int,_ v:Int,_ width:Int) {
        fill(hex,nib.accent(x,y,a,b,u,v,width))
    }
    func dot(_ hex:String,_ x:Int,_ y:Int,_ r:Int) {
        let h=r*5/9
        fill(hex,"\(x-r) \(y) C \(x-r) \(y-h) \(x-h) \(y-r) \(x) \(y-r) C \(x+h) \(y-r) \(x+r) \(y-h) \(x+r) \(y) C \(x+r) \(y+h) \(x+h) \(y+r) \(x) \(y+r) C \(x-h) \(y+r) \(x-r) \(y+h) \(x-r) \(y)")
    }
    func part(_ name:String,_ x:Int,_ y:Int,limb:DirectorPart.Limb?=nil) throws -> DirectorPart {
        let art=DirectorPart(name,0,0,rows.joined(separator:"\n")).art
        guard !rows.isEmpty,art.shapes.count==rows.count else { throw DirectorFigure.invalid }
        let projected=VectorArt(shapes:art.shapes.enumerated().map { i,shape in
            let project:(Vec2)->Vec2
            if reverseCloth.contains(i) { project=self.cloth }
            else if seam.button.contains(i),let buttonMap { project=buttonMap }
            else if stitches.contains(i),let stitchMap { project=stitchMap }
            else if seam.badge.contains(i),let badgeMap { project=badgeMap }
            else { project=self.project }
            var copy=shape
            copy.commands=shape.commands.map { command in
                switch command {
                case .move(let p): return .move(project(p))
                case .line(let p): return .line(project(p))
                case .quad(let a,let p): return .quad(control:project(a),to:project(p))
                case .cubic(let a,let b,let p): return .cubic(c1:project(a),c2:project(b),to:project(p))
                case .close: return .close
                }
            }
            return copy
        })
        let pivot=at(x,y)
        let result=DirectorPart(name,pivot.x,pivot.y,"").withArt(projected)
        guard let limb else { return result }
        guard limb.valid(from:pivot,in:projected.bounds) else {
            throw DirectionFailure("全身原画 · \(name)弯折或端点超出绑定范围。")
        }
        return result.withLimb(limb)
    }
}

private struct FigureDraft {
    let spec:DirectorFigure
    var nib:DirectorPen.Nib { .init(comic:comic,ink:ink) }
    let height:Double
    let side,back,comic,ink:Bool
    let coat,shade,light,glint,edge,deep,cloth,clothLight,boot,leather:String
    let trouserTurn,trouserFold,trouserRim:String
    let metal,gold,bronze,accent,accentDark,accentLight,skin,skinShade,skinLight,skinLine:String
    let build,fingerLength:Int
    let load:Double
    let hipLift,reach,hipScale,shoulderDrop:Double
    let chestTurn:Double?
    let chestScale:Double
    let shoulderRadius:Double
    let balance:Double

    init(_ spec:DirectorFigure,_ head:DirectorPortrait) {
        self.spec=spec
        height=Double(min(416,500-head.size))
        side=head.view == .left || head.view == .right
        back=head.view == .back
        comic=head.style == .comic
        ink=head.style == .ink
        load=Double(spec.stance)*(back ? -0.1 : 0.1)
        build=spec.build*3
        // The head and shoulder girdle can turn independently. Project
        // an elliptical rib section and the narrower line between the
        // humeral heads. A profile drawn for travel keeps its gait rig.
        if let form=spec.form,side,let headTurn=head.threeQuarter?.degrees {
            let theta=Double(form.turn ?? headTurn)*Angle.deg2rad
            let breadth=cos(theta),depth=0.58*sin(theta)
            chestTurn=theta
            chestScale=hypot(breadth,depth)
            shoulderRadius=(144+Double(build))*(0.72*breadth+0.28*chestScale)
            balance=Double(form.lean ?? 0)*5.2
        } else {
            chestTurn=nil
            chestScale=side ? 0.79 : 1
            shoulderRadius=Double((spec.form == nil ? 172 : 144)+build)
            balance=0
        }
        fingerLength=head.anatomy?.fingerLength ?? 0
        hipLift=Double(head.anatomy?.legs ?? 0)*8
        reach=Double(head.anatomy?.reach ?? 0)*6
        hipScale=Double(head.anatomy?.hips ?? 0)*0.013
        shoulderDrop=Double(head.anatomy?.shoulderSlope ?? 0)*3
        func mix(_ a:String,_ b:String,_ weight:Int) -> String {
            let u=Int(a,radix:16) ?? 0,v=Int(b,radix:16) ?? 0
            var result=0
            for shift in [16,8,0] {
                let x=(u>>shift)&255,y=(v>>shift)&255
                result=result*256+(x*(100-weight)+y*weight+50)/100
            }
            return String(format:"%06X",result)
        }
        // On a near-black coat preserve the requested dye on the unlit
        // side, lifting the broad lit plane with cool reflected skylight.
        let rgb=Int(spec.coat,radix:16) ?? 0
        let dark=21*(rgb>>16)+72*((rgb>>8)&255)+7*(rgb&255)<4800
        coat=dark ? mix(spec.coat,"9DB4D2",20) : spec.coat
        // Keep the edge dyed on matte cloth. A black edge and a row
        // of polished studs read as armour even on a washed work shirt.
        let matte=spec.garment?.matte == true && spec.cut != .wrap
        edge=mix(coat,"0C091D",comic ? 96 : matte ? 73 : 80)
        // Keep saturated dyes chromatic through the turn. Adding too
        // much indigo to a vivid shell makes the shade look like a stripe.
        let channels=[rgb>>16,(rgb>>8)&255,rgb&255]
        let chroma=(channels.max() ?? 0)-(channels.min() ?? 0)
        let depth=comic ? 72 : ink ? 48 : 55
        let limit=spec.garment == nil ? depth : min(depth,6900/max(1,chroma))
        shade=dark ? spec.coat : mix(coat,edge,limit)
        // Cloth keeps the same dye across panels. Vary the size and
        // contrast of the light family with the finish of the surface.
        let diffuse:Int,shine:Int
        switch spec.garment?.fabric {
        case .leather: (diffuse,shine)=(28,76)
        case .nylon: (diffuse,shine)=(31,64)
        case .denim: (diffuse,shine)=(23,43)
        case .canvas: (diffuse,shine)=(19,35)
        case .cotton: (diffuse,shine)=(18,32)
        case .wool: (diffuse,shine)=(15,28)
        case nil: (diffuse,shine)=(ink ? 20 : 24,ink ? 45 : 62)
        }
        light=mix(coat,"ABC9E5",spec.garment == nil ? diffuse : min(diffuse,5200/max(1,chroma)))
        glint=mix(coat,"FFF1CF",shine)
        cloth=spec.trousers
        deep=mix(cloth,"0C0B22",comic ? 88 : 64)
        // A receding thigh stays in the same value family. Reserve the
        // dark hardware colour for boots and deep occlusion. A pale dye
        // can be lighter than the sky, even on the side facing the light.
        let dye=Int(cloth,radix:16) ?? 0
        let value=(21*(dye>>16)+72*((dye>>8)&255)+7*(dye&255))/100
        let pool=mix("9FBED2","FFFCF4",min(100,max(0,value-136)))
        trouserTurn=mix(cloth,"202039",comic ? 14 : 10)
        let fold=(comic ? 49 : ink ? 33 : 38)-min(16,value/13)
        trouserFold=mix(cloth,"101027",fold)
        clothLight=mix(cloth,pool,comic ? 27 : ink ? 17 : 21)
        trouserRim=mix(cloth,"FFF2D9",comic ? 49 : 35)
        boot=mix(deep,"231828",41)
        leather=mix(boot,"BC9690",30)
        metal=spec.metal
        bronze=mix(metal,"471D2E",50)
        gold=mix(metal,"FFFADE",70)
        let lining=spec.garment?.closure == .open && spec.cut != .wrap
        if lining,spec.liningRevision==1 {
            // The lightness of a shirt is independent of the jacket.
            // On dark dyes keep the chosen colour in shadow and turn
            // the chest into skylight. On pale or already lit dyes,
            // retain the light colour and roll it into a cool fold.
            let base=spec.accent
            let raw=Int(base,radix:16) ?? 0
            let r=raw>>16,g=(raw>>8)&255,b=raw&255
            let value=(21*r+72*g+7*b)/100
            let saturation=max(r,g,b)-min(r,g,b)
            let amount=min(comic ? 50 : ink ? 34 : 40,5300/max(1,saturation))
            if value<92 {
                accentDark=base
                accent=mix(base,"C4CDD6",min(amount,comic ? 32 : 24))
            } else {
                accentDark=mix(base,"171529",amount)
                accent=base
            }
        } else {
            accent=spec.accent
            accentDark=mix(accent,lining ? mix(edge,"222139",60) : edge,45)
        }
        accentLight=mix(accent,"FFCE92",42)
        skin=head.skin
        skinShade=mix(skin,"AF4950",33)
        skinLight=mix(skin,"FFF1DA",60)
        skinLine=mix(skin,"48202C",65)
    }

    // A signed stance selects the support side in drawing coordinates.
    // The rib cage counters the pelvis. Keep the neck socket fixed, then
    // carry the displacement through the belt and the coat tails.
    // Anchor the throat under the head. A forward lean places the
    // pelvis behind that anchor. Keep the support inside the ankles.
    var hipShift:Double { min(92,max(-92,load*56-balance)) }
    func settle(_ y:Double,_ start:Double,_ end:Double) -> Double {
        let t=min(1,max(0,(y-start)/(end-start)))
        return t*t*(3-2*t)
    }
    func centre(_ y:Double) -> Double {
        let down=settle(y,118,634)
        let spine=settle(y,0,173)*(1-down)
        return hipShift*down-(load*16+0.18*balance)*spine
    }
    func roll(_ y:Double) -> Double {
        let tilt=0.102-0.246*settle(y,130,524)
        return load*tilt*(1-0.62*settle(y,640,1020))
    }

    func stage(_ x:Double,_ y:Double) -> Vec2 {
        Vec2(x,y-1664)*(height/1664)
    }
    // Move the pelvis between two fixed landmarks. The lower leg takes
    // its share of the change above the ankle, leaving the boot and toe
    // contact intact. Seams, hinges and paint go through this same map.
    func stature(_ y:Double) -> Double {
        let span=y<634 ? (y-72)/562 : (1562-y)/928
        return y-hipLift*max(0,span)
    }
    func pelvis(_ y:Double) -> Double {
        let t=min(1,max(0,(y-225)/385))
        return 1+hipScale*t*t*(3-2*t)
    }
    func spine(_ v:Vec2) -> Vec2 {
        // Distribute ease mainly at the side seam. Keep the collar,
        // fastening, hip and belt at their measured construction lines.
        let rib=settle(v.y,18,139)*(1-settle(v.y,265,415))
        let seam=settle(abs(v.x),72,167)
        let allowance=Double(spec.ease ?? 0)*1.45*rib*seam
        let chest=v.x+(v.x>0 ? allowance : -allowance)
        // Bend the side seams towards the waist without squeezing the
        // collar or zipper. Return to the measured pelvis at the hips.
        let waist=settle(v.y,173,410)*(1-settle(v.y,415,634))
        let contour=1-Double(spec.form?.taper ?? 0)*0.013*waist*settle(abs(chest),35,128)
        let x=chest*chestScale*contour*pelvis(v.y)+centre(v.y)
        // The collar occupies the first 113 drafting units on either side.
        // Slope begins at its outside edge, never under the chin.
        let shoulder=min(1,max(0,(abs(v.x)-113)/Double(59+build)))
        let drop=shoulderDrop*shoulder*min(1,max(0,(318-v.y)/220))
        let y=stature(v.y)+drop+roll(v.y)*v.x
        return stage(x,y)
    }
    func leg(_ near:Bool) throws -> DirectorPart {
        let sign:Double=near != back ? 1 : -1
        let joint=sign*(side ? (chestTurn == nil ? 52 : 74*chestScale) : 77)
        let hip=hipShift+joint*pelvis(634)
        let spread=Double(10-spec.stance)
        // The supporting knee stays close to the hip-to-ankle line.
        // Let the free knee soften forward in profile and turn inward in
        // a frontal view. Preserve clearance between the two boot soles.
        let ankle=sign*((side ? 126 : 86)+spread*3.5)-load*16.5
        let carrying=max(0,sign*load),free=max(0,-sign*load)
        let axis=(hip+ankle)*0.5
        let bend=side ? 27+spread*0.55+free*45 : -sign*(13+free*22)
        let relaxed=bend*(1-0.84*carrying)
        let reserve=near ? spec.kneeReserve : (spec.farKneeReserve ?? spec.kneeReserve)
        let room=Double(reserve ?? 0)
        // Preserve the original support asymmetry and shoe registration.
        let flex=side ? max(relaxed,room+min(12,relaxed*0.15)) : relaxed
        let knee=axis+(room>0 ? flex : relaxed)
        let panel=FigurePanel(nib) { v in
            let y=v.y
            let center=y<1100 ? hip+(knee-hip)*max(0,(y-634)/466)
                : knee+(ankle-knee)*min(1,(y-1100)/462)
            let thigh=1+hipScale*min(1,max(0,(1100-y)/466))
            let rise=roll(634)*joint*min(1,max(0,(1562-y)/928))
            return stage(center+v.x*(side ? 1 : sign)*thigh,stature(y)+rise)
        }
        let wide=83+build/4+(spec.cut == .flight ? 8 : 0)
        let fill=side && !near ? trouserTurn : cloth
        panel.fill(edge,"-\(wide) 610 Q -77 555 18 579 Q \(wide) 576 \(wide+4) 682 C \(wide+14) 825 59 982 51 1040 L 64 1078 L 56 1116 C 67 1215 50 1250 39 1338 L 35 1579 L -41 1576 L -45 1348 Q -76 1190 -54 1102 L -61 1062 Q -81 934 -\(wide) 610")
        panel.fill(fill,"-\(wide-6) 623 Q -53 571 18 586 Q \(wide) 584 \(wide-2) 693 Q \(wide+7) 831 45 1041 L 57 1077 L 49 1116 Q 67 1172 30 1350 L -40 1364 Q -68 1188 -46 1102 L -55 1061 Q -73 887 -\(wide-6) 623")
        panel.fill(trouserFold,"-\(wide-6) 644 Q -36 696 50 719 Q 9 728 -24 719 L -5 784 Q -29 770 -40 753 Q -49 925 -18 1026 L -37 1076 L 33 1051 L -29 1106 Q -52 1193 -8 1284 L -27 1333 L -46 1311 L -58 1190 L -45 1104 L -53 1071")
        if near || !side {
            panel.fill(clothLight,"\(wide-14) 698 Q \(wide+8) 824 38 1012 L 21 1039 L 0 1003 L 16 1014 Q 41 884 20 778 L 53 815")
            panel.line(trouserRim,wide-9,737,wide+12,819,45,982,5)
            panel.fill(clothLight,"43 1094 Q 56 1147 39 1271 L 14 1238 L 18 1190 L -4 1153 L 25 1170")
        }
        panel.fill(trouserFold,"-47 1030 L 17 1056 L 42 1039 L 22 1065 L -43 1086 L 17 1086 L -6 1109 L -38 1114 L 18 1147 L -53 1123")
        panel.line(clothLight,-41,1086,-13,1071,34,1071,7)
        panel.line(edge,45,1100,26,1117,-34,1114,4)
        // Compression above the knee, tension down the outside of the calf.
        if comic {
            for i in 0..<4 { panel.line(edge,-33+9*i,1021+4*i,-23+9*i,1015+5*i,-7+7*i,985+9*i,5-i) }
        } else if ink {
            panel.line(clothLight,35,1160,55,1212,-8,1281,12)
            panel.line(trouserFold,-38,1011,-17,1035,18,1047,8)
        } else {
            panel.line(trouserRim,29,1091,16,1094,-1,1106,3)
            panel.line(clothLight,-32,1140,-39,1172,-30,1230,5)
        }
        panel.line(trouserFold,-48,1246,-16,1293,40,1304,8)
        let chain=DirectorPart.Limb(hinge:panel.at(0,1100),tip:panel.at(0,1562),
                                    end:panel.at(side ? 114 : back ? 19 : 63,1664))
        let pair=spec.garment?.footwear
        if pair?.kind.high == true || (spec.bootRevision==1 && pair==nil) {
            raisedBoot(pair,on:panel,near:near,fabric:fill)
            return try panel.part(near ? "近腿" : "远腿",0,634,limb:chain)
        }
        if let shoe=pair {
            lowShoe(shoe,on:panel,near:near,fabric:fill)
            return try panel.part(near ? "近腿" : "远腿",0,634,limb:chain)
        }
        // A side shoe has a heel, toe and arch. In a rear view the ankle
        // hides the toe, leaving only the heel counter and sole visible.
        if side {
            panel.fill(edge,"-51 1290 Q -13 1303 52 1281 L 47 1333 L 43 1501 L 36 1544 L 66 1580 Q 99 1605 143 1617 Q 162 1626 151 1664 L 39 1664 L 1 1645 L -4 1664 L -54 1664 L -58 1613 L -47 1560 L -42 1493")
            panel.fill(boot,"-43 1296 L 44 1292 L 29 1549 Q 69 1602 136 1623 L 146 1638 L 81 1644 Q 21 1643 -2 1629 L -51 1635 L -45 1570")
            panel.fill(leather,"18 1319 L 42 1308 L 26 1531 L 4 1549 L 16 1470")
            panel.line(leather,30,1572,80,1617,141,1628,12)
            panel.line(glint,103,1618,119,1622,132,1626,4)
            panel.line(leather,-50,1640,18,1634,64,1657,6)
        } else {
            let toe=back ? 58 : 100
            panel.fill(edge,"-53 1284 Q 0 1303 53 1282 L 47 1354 L 36 1519 L 45 1569 L \(toe) 1622 Q \(toe+9) 1638 \(toe-1) 1664 L -38 1664 Q -53 1640 -46 1609 L -38 1549 L -52 1495")
            panel.fill(boot,"-46 1294 Q 0 1307 46 1292 L 31 1522 L 39 1573 L \(toe-3) 1628 L \(toe-6) 1645 Q 20 1658 -41 1641 L -33 1556")
            panel.fill(leather,"19 1310 L 43 1300 L 25 1516 L 33 1556 L 6 1574 Q 23 1436 19 1310")
            panel.line(leather,-38,1638,5,back ? 1580 : 1600,toe-6,1635,14)
            panel.line(clothLight,0,1618,19,1602,toe-18,1624,4)
            panel.line(edge,-38,1642,0,1656,toe-4,1642,7)
        }
        switch spec.cut {
        case .tailored:
            panel.fill(bronze,"-51 1292 Q -8 1301 52 1286 L 50 1301 Q -8 1314 -51 1306")
            panel.line(metal,-35,1298,9,1303,48,1291,5)
            panel.fill(leather,"-42 1526 L -15 1544 L 36 1528 L 37 1547 L -13 1561 L -42 1543")
            panel.fill(metal,"15 1536 L 33 1530 L 36 1547 L 16 1553")
            panel.fill(boot,"20 1538 L 30 1535 L 32 1544 L 20 1548")
        case .flight:
            // Bloused trouser leg gathered into a short, reinforced boot.
            panel.fill(edge,"-63 1176 Q -92 1281 -58 1365 L -69 1390 L -47 1447 L 47 1444 L 66 1394 L 57 1353 Q 80 1286 54 1152")
            panel.fill(fill,"-58 1160 Q -82 1296 -51 1367 L -62 1388 L -42 1437 L 44 1436 L 59 1394 L 51 1352 Q 78 1289 50 1150")
            panel.fill(trouserFold,"-60 1197 L -39 1329 L -11 1301 L -32 1360 L 35 1337 L -32 1389 L 41 1378 L -39 1420 L -56 1386 L -48 1357")
            panel.fill(side && !near ? cloth : clothLight,"26 1185 Q 72 1256 42 1341 L 40 1308 L 17 1343 L 31 1286")
            panel.fill(leather,"-47 1436 L 44 1424 L 42 1459 L -47 1467")
            panel.fill(edge,"-47 1489 L 40 1504 L 37 1539 L -46 1521")
            panel.fill(metal,"18 1431 L 41 1428 L 39 1455 L 17 1458")
            panel.fill(boot,"23 1436 L 36 1434 L 35 1450 L 22 1452")
            panel.line(leather,-40,1503,7,1509,33,1523,11)
        case .wrap:
            panel.fill(accentDark,"-53 1281 Q -29 1299 53 1280 L 50 1334 L -21 1359 L -52 1341")
            panel.line(metal,-51,1290,4,1310,51,1285,6)
            for y in [1348,1413,1478] {
                panel.line(leather,-43,y+49,7,y+26,42,y,21)
                panel.line(accentDark,-43,y,8,y+31,37,y+49,17)
            }
            panel.line(metal,-40,1534,-8,1554,38,1526,5)
        }
        return try panel.part(near ? "近腿" : "远腿",0,634,limb:chain)
    }

    private struct BootDyes {
        let base,turn,inkLine,bounce,crown,sheen,sole,lip,trim:String
    }

    /// The shaft follows the calf. Below the ankle the heel counter,
    /// quarter and vamp turn together into the welt. Leave a real gap
    /// under the arch between two separate patches on the ground.
    private func raisedBoot(_ shoe:DirectorFigure.Garment.Footwear?,on p:FigurePanel,near:Bool,fabric:String) {
        let work=shoe?.kind == .workboot
        let short=work || (shoe==nil && spec.cut == .flight)
        let worn=(spec.garment?.wear ?? 0)>=5
        func dye(_ a:String,_ b:String,_ amount:Double) -> String {
            String(HexColor.mix(a,b,amount).dropFirst())
        }
        func local(_ a:String) -> String { side && !near ? dye(a,deep,0.17) : a }
        let base=local(shoe.map { $0.rgb($0.upper) } ?? boot)
        let sole=local(shoe.map { $0.rgb($0.sole) } ?? dye(boot,"171121",0.65))
        let inkLine=dye(base,"0D0818",comic ? 0.93 : 0.74)
        let turn=dye(base,inkLine,comic ? 0.69 : 0.52)
        let bounce=dye(base,"8D7181",0.27)
        let crown=dye(base,"F1E1C6",work ? 0.23 : 0.32)
        let sheen=dye(base,"FFF0D7",worn ? 0.29 : 0.53)
        let lip=dye(sole,"E2CFB2",0.28)
        let trim=local(shoe.flatMap { b in b.trim.map(b.rgb) } ?? (spec.cut == .wrap ? accentDark : bronze))
        let top=short ? 1431 : 1285
        if short {
            // A gathered opening above the ankle instead of a band
            // drawn on the trouser seam. Let one fold cover the collar.
            p.fill(edge,"-62 1207 Q -77 1297 -52 1364 L -65 1388 L -51 1451 Q 4 1471 51 1442 L 62 1401 L 55 1361 Q 68 1285 51 1182")
            p.fill(fabric,"-56 1204 Q -73 1270 -47 1367 L -57 1385 L -45 1446 Q 3 1457 46 1433 L 56 1400 L 49 1362 Q 64 1281 47 1177")
            p.fill(trouserFold,"-55 1260 L -33 1351 L -17 1325 L -30 1374 L 24 1355 Q -8 1384 -41 1395 L 10 1393 L -23 1431 L -49 1436 L -57 1386 L -46 1366")
            p.fill(side && !near ? fabric : clothLight,"28 1262 Q 61 1295 40 1363 L 46 1395 L 14 1406 L 27 1390 Q 42 1337 28 1262")
        }
        p.fill(inkLine,"-54 \(top) Q -13 \(top+12) 54 \(top-5) L 53 \(top+27) Q 44 1489 43 1511 L 50 1527 L 42 1568 L -49 1568 L -53 1538 L -47 1512 Q -43 1489 -54 \(top)")
        p.fill(base,"-48 \(top+8) Q -13 \(top+20) 48 \(top+4) Q 42 1467 36 1513 L 42 1531 L 35 1563 L -41 1564 L -44 1537 L -40 1512")
        p.fill(turn,"-46 \(top+11) L -11 \(top+15) Q -26 1493 -15 1505 L 18 1496 Q -12 1516 -31 1516 L -41 1551 L -46 1532 L -40 1513")
        p.fill(crown,"28 \(top+13) L 46 \(top+7) Q 40 1479 35 1495 L 10 1506 L 23 1489")
        p.fill(trim,"-51 \(top+3) Q -10 \(top+16) 51 \(top-1) L 49 \(top+15) Q -10 \(top+32) -51 \(top+18)")
        p.line(lip,-38,top+8,13,top+15,43,top+2,4)
        if work {
            p.fill(turn,"-41 1461 Q 4 1470 45 1450 L 41 1476 L 13 1488 L -41 1480")
            p.line(crown,-39,1463,-2,1473,43,1454,6)
        } else if !short,spec.cut == .wrap {
            for y in [1320,1376,1432] {
                p.line(bounce,-46,y+48,-7,y+19,43,y,17)
                p.line(trim,-47,y,8,y+32,42,y+49,18)
            }
        }

        let palette=BootDyes(base:base,turn:turn,inkLine:inkLine,bounce:bounce,crown:crown,
                             sheen:sheen,sole:sole,lip:lip,trim:trim)
        if side { profileBoot(p,palette,work:work,worn:worn) }
        else { facingBoot(p,palette,work:work) }
    }

    private func profileBoot(_ p:FigurePanel,_ dye:BootDyes,work:Bool,worn:Bool) {
        let base=dye.base,turn=dye.turn,inkLine=dye.inkLine,bounce=dye.bounce
        let crown=dye.crown,sheen=dye.sheen,sole=dye.sole,lip=dye.lip,trim=dye.trim
        // The toe rises beyond the metatarsal contact at (114,1664).
        // Keep the heel in front of the back seam to show its rake.
        p.fill(inkLine,"-48 1519 Q -16 1534 37 1513 L 53 1556 C 81 1588 100 1593 130 1599 Q 159 1605 160 1640 Q 159 1663 114 1664 L 68 1664 Q 49 1662 30 1654 Q 14 1646 4 1653 L 1 1664 L -53 1664 L -59 1633 Q -65 1603 -50 1569")
        p.fill(base,"-43 1521 Q -15 1534 33 1515 L 45 1558 Q 78 1598 127 1605 Q 150 1608 153 1629 Q 94 1642 43 1633 Q -1 1620 -52 1632 Q -56 1603 -45 1572")
        // The welt has a turning edge distinct from the tread blocks.
        p.fill(sole,"-54 1636 Q -12 1627 39 1639 Q 102 1648 155 1633 Q 146 1659 109 1659 L 72 1659 C 55 1659 31 1634 0 1649 L -4 1659 L -48 1659")
        p.fill(lip,"-54 1633 Q -14 1623 43 1635 Q 98 1645 155 1630 L 152 1636 Q 95 1650 40 1640 Q -19 1628 -54 1639")
        p.line(bounce,-51,1646,-31,1642,-5,1646,5)
        p.line(lip,80,1650,107,1654,134,1645,3)
        // A reinforced heel counter with a turning stitch. Roll the
        // toe cap around the end, leaving a satin strip on the crown.
        p.fill(turn,"-43 1532 Q -31 1545 -20 1547 C -29 1581 8 1599 73 1614 L 44 1614 L 73 1635 Q 19 1622 -51 1629 L -47 1599 L -39 1574")
        p.fill(bounce,"-49 1589 Q -1 1579 28 1627 Q -13 1616 -54 1628 Q -55 1608 -49 1589")
        p.line(inkLine,-49,1585,7,1578,30,1629,5)
        p.line(crown,-51,1593,-24,1587,1,1602,4)
        p.line(bounce,-15,1551,-4,1575,53,1599,9)
        p.fill(crown,"31 1557 Q 52 1589 103 1603 L 70 1603 L 85 1611 Q 38 1602 17 1575 L 37 1589")
        p.fill(bounce,"86 1606 Q 145 1600 153 1626 Q 132 1635 103 1634 Q 102 1617 86 1606")
        p.line(inkLine,84,1596,100,1611,102,1636,4)
        p.fill(crown,"92 1603 Q 148 1604 151 1625 Q 143 1613 126 1616 L 102 1619")
        p.accent(sheen,108,1609,121,1607,138,1613,5)
        p.accent(sheen,-48,1602,-49,1615,-46,1620,4)
        p.fill(turn,"-38 1540 Q -6 1550 17 1533 L 47 1539 L 36 1546 L 4 1544 L -10 1554")
        if work {
            // Eyelets recede into the tongue. The lacing stays on the
            // instep, clear of the rising toe cap and the dirty welt.
            p.fill(turn,"7 1525 L 38 1517 Q 49 1565 90 1590 L 63 1603 Q 23 1575 7 1525")
            let hooks=[(15,1535,42,1527),(23,1554,50,1544),(39,1572,60,1560),(56,1586,73,1574)]
            for (x,y,a,b) in hooks {
                p.dot(lip,x,y,6)
                p.dot(inkLine,x,y,4)
                p.line(trim,x,y,x+11,y-7,a,b,5)
                p.line(sheen,x+4,y-3,x+11,y-8,a-2,b-1,2)
            }
            for x in [-38,-19,68,86,105,125] {
                p.fill(inkLine,"\(x-4) 1650 L \(x+2) 1651 L \(x+7) 1661 L \(x-1) 1661")
            }
        } else {
            p.fill(turn,"-48 1531 Q -5 1549 37 1520 L 47 1542 Q 0 1572 -49 1549")
            p.fill(trim,"-46 1534 Q -5 1552 37 1524 L 42 1539 Q 3 1565 -48 1546")
            p.fill(lip,"4 1536 L 29 1528 L 34 1545 L 8 1554")
            p.fill(turn,"9 1539 L 26 1533 L 29 1542 L 11 1549")
            p.line(sheen,14,1543,23,1540,31,1539,4)
        }
        if worn {
            p.accent(lip,131,1623,135,1627,143,1622,3)
            p.line(lip,126,1627,129,1629,132,1626,2)
        }
    }

    private func facingBoot(_ p:FigurePanel,_ dye:BootDyes,work:Bool) {
        let base=dye.base,turn=dye.turn,inkLine=dye.inkLine,bounce=dye.bounce
        let crown=dye.crown,sheen=dye.sheen,sole=dye.sole,lip=dye.lip,trim=dye.trim
        let toe=back ? 56 : 104
        let ball=back ? 19 : 63
        p.fill(inkLine,"-48 1520 Q -8 1533 43 1514 L 46 1560 Q 46 1574 \(toe-10) 1607 Q \(toe+16) 1638 \(toe-6) 1656 Q \(toe-15) 1664 \(ball) 1664 L -32 1664 Q -53 1660 -52 1639")
        p.fill(base,"-43 1521 Q -3 1532 39 1518 L 41 1561 Q 46 1583 \(toe-14) 1610 Q \(toe+2) 1626 \(toe-3) 1638 Q 23 1655 -45 1633")
        p.fill(turn,"-43 1526 Q -33 1539 -10 1535 Q -28 1589 30 1613 Q -13 1611 -7 1640 L -46 1632")
        p.fill(sole,"-46 1639 Q 5 1657 \(toe-3) 1642 Q \(toe-7) 1660 \(ball) 1659 L -27 1659 Q -48 1659 -46 1639")
        p.line(lip,-49,1634,17,1653,toe-1,1639,6)
        p.line(crown,-32,1554,8,1565,32,1546,6)
        if back {
            p.fill(turn,"-45 1593 Q -4 1571 42 1593 L 50 1633 Q 8 1646 -44 1631")
            p.line(crown,-43,1592,2,1574,42,1595,8)
            p.fill(bounce,"-10 1542 L 3 1541 L 9 1639 L -8 1635")
            p.line(lip,4,1541,1,1596,8,1637,4)
        } else {
            p.fill(bounce,"19 1600 Q 89 1593 98 1635 Q 73 1644 27 1640 Q 39 1614 19 1600")
            p.line(inkLine,14,1599,34,1611,25,1641,5)
            p.fill(crown,"25 1608 Q 70 1592 93 1626 Q 75 1615 36 1628")
            p.line(sheen,41,1611,55,1606,76,1613,5)
        }
        if !back && work {
            for j in 0..<4 {
                let a=j*6,b=1537+16*j
                p.dot(lip,-13+a,b,6)
                p.dot(inkLine,-13+a,b,4)
                p.dot(lip,28+a,b-4,6)
                p.dot(inkLine,28+a,b-4,4)
                p.line(trim,-13+a,b,6+a,b-6,28+a,b-4,6)
            }
        } else {
            p.fill(trim,"-45 1527 Q -11 1547 42 1520 L 44 1538 Q 3 1560 -46 1544")
            p.line(lip,-37,1533,-5,1544,31,1528,4)
        }
    }

    /// Low shoes leave the calf to the trouser pattern. The little
    /// break over the tongue belongs to the cuff. Shoe, outsole and
    /// stitching all use the same ankle map and planted ball of the foot.
    private func tieShoe(on p:FigurePanel,binding:String,eyelet:String,shade:String,fine:Bool,tape:Bool) {
        // Socket centres lie on two converging quarters. The farther
        // set of rings slips behind the tongue in profile. Leave the
        // top run light where it passes over a darker return.
        let near=side ? [(26,1570),(41,1581),(56,1590),(72,1597)]
                      : [(1,1574),(7,1586),(13,1598),(20,1609)]
        let far=side ? [(48,1556),(60,1566),(75,1576),(90,1587)]
                     : [(44,1570),(50,1582),(56,1594),(62,1605)]
        let lower=String(HexColor.mix(binding,shade,0.38).dropFirst())
        let rim=String(HexColor.mix(binding,"FFF7DD",0.36).dropFirst())
        let width=fine ? 4 : 6
        // A lace is a ribbon of woven cloth. Reserve tapered brush
        // strokes for the small glints, and roll both tape edges
        // back through the eyelets with round, inked ends.
        func strand(_ dye:String,_ x:Int,_ y:Int,_ u:Int,_ v:Int,_ h:Int,_ k:Int,_ breadth:Int) {
            guard tape else { p.line(dye,x,y,u,v,h,k,breadth);return }
            let a=Vec2(Double(x),Double(y)),b=Vec2(Double(u),Double(v))
            let c=Vec2(Double(h),Double(k))
            let first=(b-a).normalized,last=(c-b).normalized
            let rise=Double(breadth)*0.46
            let left=first.perpendicular*rise,right=last.perpendicular*rise
            let middle=(left+right).normalized*rise
            func point(_ v:Vec2) -> String { "\(Int(v.x.rounded())) \(Int(v.y.rounded()))" }
            let arc="\(point(a+left)) Q \(point(b+middle)) \(point(c+right))"
            let cap=" Q \(point(c+last*rise*1.4)) \(point(c-right))"
            let back=" Q \(point(b-middle)) \(point(a-left)) Q \(point(a-first*rise*1.4)) \(point(a+left))"
            p.fill(dye,arc+cap+back)
        }
        for (x,y) in near+(side ? [] : far) {
            p.dot(eyelet,x,y,5)
            p.dot(shade,x,y,4)
        }
        for i in 0..<3 {
            let (a,b)=near[i],(c,d)=far[i+1]
            let (e,f)=near[i+1],(g,h)=far[i]
            strand(lower,a,b,(a+c)/2,(b+d)/2+3,c,d,width)
            strand(shade,e-1,f+2,(e+g)/2,(f+h)/2+1,g,h+2,width+1)
            strand(binding,e,f,(e+g)/2,(f+h)/2-1,g,h,width)
        }
        let (u,v)=near[3],(w,z)=far[3]
        strand(binding,u,v,(u+w)/2,(v+z)/2+2,w,z,width)
        // Loops fold onto the quarters and pass under the trouser
        // break. Keep the knot offset towards the visible eyelets.
        let x=side ? 35 : 20,y=side ? 1564 : 1572
        strand(lower,near[0].0,near[0].1,x,y+1,far[0].0,far[0].1,width)
        p.fill(lower,"\(x) \(y+1) C \(x+22) \(y-25) \(x+34) \(y-3) \(x+4) \(y+4) L \(x+6) \(y) C \(x+28) \(y-10) \(x+13) \(y-10) \(x+1) \(y+5)")
        strand(lower,x,y,x-16,y+7,x-9,y+30,width)
        p.fill(binding,"\(x) \(y) C \(x-33) \(y-14) \(x-35) \(y+16) \(x) \(y+5) L \(x) \(y+1) C \(x-24) \(y+10) \(x-24) \(y-4) \(x) \(y+5)")
        strand(binding,x,y+1,x-16,y+18,x-32,y+14,width)
        p.dot(binding,x,y+2,fine ? 4 : 6)
        p.line(rim,x-3,y+1,x-4,y-4,x+3,y,3)
    }

    private func lowShoe(_ shoe:DirectorFigure.Garment.Footwear,on p:FigurePanel,
                         near:Bool,fabric:String) {
        func dye(_ a:String,_ b:String,_ value:Double) -> String {
            String(HexColor.mix(a,b,value).dropFirst())
        }
        let sport=shoe.kind == .sneaker,leather=shoe.kind == .oxford
        let laced=(1...2).contains(shoe.laceRevision ?? 0)
        let raw=shoe.rgb(shoe.upper),rubber=shoe.rgb(shoe.sole)
        let laces=shoe.trim.map(shoe.rgb) ?? (leather ? dye(raw,"EBD9C6",0.3) : rubber)
        let away=side && !near
        func local(_ a:String) -> String { away ? dye(a,deep,0.17) : a }
        let upper=local(raw),sole=local(rubber),trim=local(laces)
        let fold=dye(upper,deep,comic ? 0.56 : 0.39)
        let shine=dye(upper,"FFF9E7",leather ? 0.46 : ink ? 0.21 : 0.32)
        let bevel=dye(sole,deep,leather ? 0.51 : 0.29)
        let contour=comic ? edge : dye(deep,upper,0.13)

        p.fill(edge,"-55 1251 Q -53 1290 -55 1380 L -47 1473 L -60 1507 L -48 1524 L -51 1560 L 50 1563 L 45 1535 L 60 1516 L 51 1478 L 49 1275 L 21 1298")
        p.fill(fabric,"-47 1244 Q -51 1367 -41 1485 L -54 1506 L -38 1529 L 42 1539 L 52 1514 L 44 1473 Q 41 1302 47 1221 L 19 1287")
        p.fill(trouserFold,"-47 1278 Q -41 1436 -42 1486 L 6 1472 L -33 1495 L -47 1506 L 14 1520 L -40 1526 Q -5 1547 42 1525 L 14 1525 L 35 1513 L -27 1507 L -9 1490 L -20 1296")
        p.fill(away ? cloth : clothLight,"17 1288 L 42 1262 L 37 1472 L 46 1503 L 11 1498 L 29 1486 L 13 1476 Q 31 1403 17 1288")

        if side {
            // Keep the contact patch under x=114. The toe can turn up
            // and the inner arch can lift without moving this landmark.
            p.fill(contour,"-51 1547 L -25 1533 L 21 1556 L 45 1541 Q 61 1576 115 1594 Q 161 1605 157 1645 Q 151 1664 114 1664 L 66 1664 Q 31 1653 12 1664 L -53 1664 L -59 1636 Q -60 1586 -51 1547")
            p.fill(upper,"-45 1556 Q -1 1579 41 1551 Q 70 1591 112 1601 Q 148 1607 151 1632 Q 84 1648 -52 1634 L -52 1590")
            p.fill(fold,"-50 1583 L -23 1571 Q -13 1586 18 1592 L 10 1606 Q 39 1595 87 1604 Q 32 1606 37 1637 L -53 1630")
            if sport {
                p.fill(trim,"-35 1584 Q -10 1599 12 1597 L 35 1577 L 63 1599 Q 19 1603 0 1624 L -23 1610")
                p.fill(fold,"-25 1596 L 8 1602 L 2 1610 L -22 1605")
                p.fill(shine,"23 1628 Q 46 1599 97 1604 L 84 1614 Q 42 1615 23 1628")
            } else if leather {
                p.line(shine,-32,1616,-6,1592,13,1589,5)
                p.line(fold,63,1634,85,1594,109,1598,5)
            } else {
                p.fill(laced ? sole : trim,"81 1633 Q 95 1604 116 1604 Q 147 1609 150 1632")
                p.line(fold,64,1629,76,1610,108,1600,5)
            }
            p.line(shine,74,1600,114,1599,137,1615,6)
            p.fill(bevel,"-52 1624 Q 41 1637 152 1623 L 151 1643 Q 143 1660 114 1658 L 66 1659 Q 32 1648 11 1658 L -49 1657")
            if leather {
                p.fill(contour,"-52 1645 L 11 1647 L 4 1664 L -50 1664")
            } else {
                p.fill(sole,"-52 1627 Q 43 1642 151 1628 Q 149 1644 123 1646 L 74 1648 Q 44 1641 13 1645 L -51 1641")
                p.line(dye(sole,"FFF8E8",0.48),59,1639,95,1640,140,1634,4)
            }
            if laced {
                p.fill(fold,"22 1564 Q 38 1562 49 1553 Q 72 1583 106 1597 L 83 1607 Q 46 1592 22 1564")
                p.line(shine,15,1561,44,1597,78,1606,4)
                p.line(fold,76,1612,88,1608,99,1605,3)
                tieShoe(on:p,binding:trim,eyelet:dye(upper,"E6DFD6",0.66),shade:contour,fine:leather,tape:shoe.laceRevision==2)
            } else {
                for i in 0..<4 {
                    let x=34+i*13,y=1566+i*8
                    p.line(trim,x+18,y-4,x+9,y-6,x-2,y+12,leather ? 4 : 7)
                }
            }
        } else {
            // The heel view conceals the tongue. From the front the
            // centre of the lacing rolls outwards towards the toe.
            let toe=back ? 58 : 100
            let contact=back ? 19 : 63
            let tongue=back ? 49 : 61
            p.fill(contour,"-49 1551 Q -10 1576 \(tongue-15) 1545 L \(tongue) 1579 Q \(toe+8) 1610 \(toe) 1650 Q \(toe-8) 1664 \(contact) 1664 L -30 1664 Q -67 1656 -58 1613")
            p.fill(upper,"-43 1561 Q -6 1582 \(tongue-18) 1556 L \(tongue-5) 1582 Q \(toe+1) 1614 \(toe-5) 1643 Q 12 1659 -52 1640 L -50 1617")
            p.fill(fold,"-45 1576 L -5 1585 Q -24 1619 -17 1648 L -51 1637 L -50 1615")
            if back {
                p.fill(leather ? upper : trim,"-44 1592 Q 0 1603 49 1584 L 50 1607 Q 8 1624 -50 1611")
                p.fill(fold,"-13 1567 L 11 1565 L 17 1608 L -9 1609")
                p.line(shine,-6,1574,3,1572,5,1598,4)
            } else {
                p.fill(fold,"-2 1556 L 45 1554 L 78 1609 L 14 1616")
                p.fill(leather ? upper : (laced && !sport ? sole : trim),"19 1630 Q 42 1597 71 1605 L 91 1624 Q 68 1610 19 1630")
                p.line(shine,27,1635,57,1616,85,1632,6)
                if laced {
                    tieShoe(on:p,binding:trim,eyelet:dye(upper,"E6DFD6",0.66),shade:contour,fine:leather,tape:shoe.laceRevision==2)
                } else {
                    for i in 0..<3 {
                        let x=5+6*i,y=1573+11*i
                        p.line(trim,x,y+2,x+14,y,x+45,y+8,leather ? 4 : 6)
                        p.line(trim,x+3,y+10,x+35,y+1,x+40,y-3,leather ? 4 : 6)
                    }
                }
            }
            p.fill(bevel,"-52 1630 Q 12 1650 \(toe-4) 1630 L \(toe-5) 1646 Q \(contact+13) 1659 \(contact) 1659 L -29 1659 Q -52 1652 -52 1630")
            p.line(sole,-49,1639,18,1660,toe-6,1639,leather ? 6 : 12)
        }
        // The break over the instep throws a narrow shadow into the shoe.
        p.fill(deep,"-51 1536 Q 0 1548 47 1531 L 49 1555 Q 19 1568 -50 1560")
        p.fill(fabric,"-48 1525 Q -7 1537 43 1521 L 45 1546 Q 5 1558 -46 1551")
        p.line(trouserRim,-32,1542,10,1547,43,1535,5)
    }

    /// Start from a relaxed hand. A common palm lies behind the knuckles.
    /// Finger geometry and rig intervals follow the same wrist pose.
    func hand(_ panel:FigurePanel,near:Bool) -> [DirectorPart.Finger] {
        // Round the hypothenar edge into the little finger and pick up
        // the webbing at three different heights along the knuckle arc.
        let dorsal=near != back
        // Follow the narrowing wrist into the two distinct masses of the
        // palm. Avoid a straight transverse band across the knuckles.
        let edge=comic ? "34 701 L 37 718 L 33 742" : "33 700 Q 40 718 33 742"
        panel.fill(skinLine,"-29 646 L 28 647 Q 22 678 "+edge+" L 20 743 L 12 749 L 1 747 L -8 752 L -19 746 L -25 748 L -34 745 Q -38 721 -34 704 Q -27 678 -29 646")
        panel.fill(skin,"-26 651 L 25 653 Q 20 679 30 702 Q 37 720 30 740 L 19 741 L 10 746 L 1 745 L -8 749 L -16 744 L -24 746 L -31 743 Q -35 721 -31 705 Q -23 676 -26 651")
        panel.fill(skinShade,"-27 651 L 25 651 L 24 682 Q 14 690 1 688 L 9 685 Q -18 688 -23 708 L -20 725 L -30 741 Q -35 724 -31 703 Q -24 678 -27 651")
        if dorsal {
            panel.fill(skinLight,"8 690 Q 22 704 26 731 L 21 727 L 17 734 Q 17 718 8 690")
            panel.fill(skinShade,"-8 693 Q 1 712 -5 735 L -7 725 L -15 740 Q -5 711 -8 693")
        } else {
            panel.fill(skinShade,"15 695 Q 35 708 29 733 L 24 728 L 10 726 Q 26 720 15 695")
            panel.fill(skinShade,"-20 710 Q -3 728 23 716 L 19 721 L 1 724 L 6 725 Q -10 726 -20 710")
        }
        return fingers(panel,dorsal:dorsal,folded:false)
    }

    /// The thumb turns out from its thenar mass. The index hooks
    /// across from the other side, leaving a narrow gap to see the tab.
    /// Preserve the rest drawing's control count and order. The final
    /// return of each distal pad is its point of contact.
    private func opposablePair(_ panel:FigurePanel) {
        let t=774+fingerLength/3
        panel.fill(skinLine,"-18 702 Q -42 705 -51 731 L -56 744 L -56 \(t-17) Q -55 \(t-6) -46 \(t+2) L -43 \(t+3) Q -38 \(t+4) -38 \(t) L -40 \(t-22) Q -36 744 -17 740")
        panel.fill(skinShade,"-18 706 Q -39 709 -48 731 L -53 745 L -53 \(t-16) Q -50 \(t-5) -45 \(t) L -43 \(t+1) Q -40 \(t+1) -40 \(t-4) L -39 730")
        panel.fill(skin,"-13 703 Q -38 711 -46 732 L -50 747 L -48 \(t-13) L -43 \(t-16) Q -40 \(t-18) -42 747 L -38 745 L -23 739 Q -10 731 -13 703")
        let sculpt=spec.form != nil && !comic
        let outer=sculpt
            ? "Q -32 \(t+12) -34 \(t+6) Q -36 \(t+3) -34 \(t)"
            : "Q -29 \(t+13) -31 \(t+10) L -35 \(t+5) Q -36 \(t+3) -34 \(t)"
        panel.fill(skinLine,"-33 740 Q -24 732 -15 739 L -9 \(t-19) Q -7 \(t-13) -10 \(t-7) L -17 \(t+8) L -24 \(t+11) "+outer+" L -26 \(t-12) L -31 754 L -33 740")
        let inner=sculpt
            ? "Q -30 \(t+10) -32 \(t+6) Q -34 \(t+3) -31 \(t)"
            : "Q -29 \(t+10) -31 \(t+6) L -31 \(t)"
        panel.fill(skin,"-31 737 Q -23 730 -17 738 L -11 \(t-19) Q -9 \(t-14) -12 \(t-8) L -19 \(t+6) L -24 \(t+9) "+inner+" L -23 \(t-12) L -29 752")
        if sculpt {
            panel.fill(skinShade,"-12 \(t-15) L -13 \(t-7) Q -18 \(t+4) -24 \(t+8) Q -30 \(t+10) -32 \(t+4) L -25 \(t+3) L -22 \(t-3) Q -17 \(t-7) -15 \(t-15)")
        } else {
            panel.fill(skinLight,"-27 \(t+1) L -24 \(t-5) Q -21 \(t-7) -18 \(t-3) L -22 \(t+3) L -26 \(t+3)")
        }
    }

    /// Two drawings with matching points. In a fist the dorsal view
    /// exposes the ridge of each knuckle, the palm view its folded pad.
    /// Only the open drawing declares the five rest axes.
    func fingers(_ panel:FigurePanel,dorsal:Bool,folded:Bool,pinch:Bool=false) -> [DirectorPart.Finger] {
        var digits=[DirectorPart.Finger]()
        let start=panel.rows.count
        if pinch {
            opposablePair(panel)
        } else if folded {
            if dorsal {
                panel.fill(skinLine,"-20 710 Q -41 702 -44 724 L -45 735 L -43 742 Q -39 750 -34 751 L -25 754 Q -19 755 -17 748 L -18 735 Q -17 723 -20 710")
                panel.fill(skinShade,"-20 710 Q -39 707 -41 725 L -42 734 L -40 741 Q -36 747 -33 748 L -25 751 Q -21 751 -19 747 L -20 735")
                panel.fill(skin,"-16 707 Q -35 705 -39 724 L -39 732 L -34 738 L -33 731 Q -30 736 -23 734 L -18 724 L -15 718 Q -13 712 -16 707")
            } else {
                panel.fill(skinLine,"-23 704 Q -43 711 -41 731 L -40 742 L -36 750 Q -26 758 -13 756 L 2 753 Q 15 745 5 737 L -16 729 Q -18 712 -23 704")
                panel.fill(skinShade,"-22 705 Q -40 713 -38 731 L -37 741 L -34 748 Q -25 755 -13 753 L 2 750 Q 11 745 4 739 L -16 732")
                panel.fill(skin,"-16 705 Q -36 708 -36 729 L -35 740 L -29 747 L -20 748 Q -10 744 -5 748 L 2 747 L 5 741 Q -3 733 -14 732")
            }
        } else {
            panel.fill(skinLine,"-18 702 Q -34 693 -41 720 L -47 734 L -54 742 Q -60 750 -61 759 L -58 765 Q -53 770 -46 763 L -34 750 Q -29 743 -17 740")
            panel.fill(skinShade,"-18 704 Q -32 698 -38 721 L -44 736 L -51 744 Q -57 752 -58 759 L -56 763 Q -52 767 -47 760 L -24 735")
            panel.fill(skin,"-13 701 Q -30 702 -36 722 L -41 736 L -48 745 L -43 743 Q -35 739 -31 743 L -26 746 L -12 736 Q -5 715 -13 701")
            digits.append(.init(first:start,count:3,base:panel.at(-26,713),tip:panel.at(-53,759)))
        }
        for i in (pinch ? 1 : 0)..<4 {
            let first=panel.rows.count,x=i*16-24
            let y=[745,749,746,740][i]
            let length=[58,65,59,46][i]+fingerLength*[8,9,8,6][i]/10
            let z=y+[17,18,16,13][i]+fingerLength/5+(pinch ? [0,10,6,4][i] : 0)
            // Index leads, middle and ring fall together, little finger
            // turns in sooner. The pad flattens at the distal joint.
            let t=folded ? z : y+length
            let u=x+(folded ? [1,0,-2,-4] : [-12,-4,-4,1])[i]
            let m=x+(folded ? 0 : [-3,1,2,3][i])
            let d=x+(folded ? (u-x)/2 : [-7,-1,-1,3][i])
            let a=folded ? y+(pinch ? 6 : 2) : y+length*44/100
            let b=folded ? z-7 : y+length*75/100
            let w=i==3 ? 7 : 8
            let h=folded ? w : w-2
            let r=w-(ink ? 1 : 2),tip=h-(comic ? 3 : 2)
            // Palm-facing curled pads overlap the palm. From the back
            // only the knuckle ridge and the first foreshortened plane show.
            let root=folded && !dorsal ? y-[19,23,20,13][i] : y-5
            // Viewed from the back, the turning plane of each knuckle
            // has a flatter edge than a fingertip. Offset the high
            // points across the arc instead of repeating four domes.
            let ridge=folded && dorsal
            let rise=ridge ? [1,0,-1,-2][i] : 0
            let corner=ridge ? min(h-2,5) : (comic ? 4 : 2)
            let sculpt=dorsal && spec.form != nil && !comic
            // Carry the outer tangent around the pad instead of cutting
            // off the tip. Use the same slots for its foreshortened ridge.
            let outlineTip=sculpt
                ? "Q \(u+h) \(t+1+rise) \(u+1) \(t+1) Q \(u-h) \(t+1-rise) \(u-h) \(t-5)"
                : "Q \(u+h) \(t-1) \(u+corner) \(t+1+rise) L \(u-corner) \(t+1-rise) Q \(u-h-1) \(t-1) \(u-h) \(t-5)"
            let edge="\(x-9) \(root) Q \(x-2) \(root-6) \(x+9) \(root-1) L \(m+w) \(a-4) " +
                "Q \(m+w+1) \(a-1) \(m+w-1) \(a+3) L \(d+h) \(b) L \(u+h) \(t-4) " +
                outlineTip+" L \(d-h) \(b-1) L \(m-w) \(a+1) L \(x-9) \(root)"
            panel.fill(skinLine,edge)
            let join=folded && !dorsal ? root+3 : root-3
            let innerTip=sculpt
                ? "Q \(u+tip) \(t-1) \(u) \(t-1) Q \(u-tip) \(t-1) \(u-tip) \(t-5)"
                : "Q \(u+tip-1) \(t+rise) \(u-1) \(t-1) L \(u-tip) \(t-4-rise)"
            let pad="\(x-7) \(join) Q \(x-1) \(join-6) \(x+7) \(join) L \(m+r) \(a-3) " +
                "Q \(m+r+1) \(a) \(m+r-1) \(a+3) L \(d+tip) \(b) L \(u+tip) \(t-4) " +
                innerTip+" L \(d-tip) \(b) L \(m-r) \(a-1)"
            panel.fill(skin,pad)
            if sculpt {
                // The plane turning away from the light grows from a
                // narrow facet beside the nail to a broad knuckle shadow.
                // Keep one contour per digit, including during the fold.
                let top=folded ? a-2 : b-3
                let startX=folded ? m+r-1 : d+tip
                let inside=folded ? u-tip+1 : u+1
                let base=folded ? u-2 : u
                let bend=folded ? t-8 : t-5
                panel.fill(skinShade,"\(startX) \(top) L \(u+tip) \(t-4) Q \(u+tip) \(t-1) \(u) \(t-1) " +
                    "Q \(u-tip) \(t-1) \(u-tip) \(t-5) L \(base) \(bend) L \(inside) \(bend-2) " +
                    "Q \(startX) \(bend+1) \(startX-1) \(top+4)")
            } else if dorsal {
                if folded {
                    // The nail has turned behind the knuckle. A short,
                    // transverse highlight now describes its bony ridge.
                    let light=x+[2,1,0,-2][i]
                    panel.fill(skinLight,"\(light-5) \(z-13) L \(light-2) \(z-18) Q \(light) \(z-19) \(light+4) \(z-15) L \(light+1) \(z-16) L \(light-4) \(z-10)")
                } else {
                    panel.fill(skinLight,"\(u-3) \(t-6) L \(d-3) \(t-11) Q \(d) \(t-14) \(d+2) \(t-11) L \(u+2) \(t-5) L \(u-1) \(t-4)")
                }
            } else {
                let fold=folded ? root+7 : a-2
                panel.fill(skinShade,"\(m-r) \(fold-4) L \(m-1) \(fold-1) Q \(m+2) \(fold-3) \(m+r) \(fold) L \(m-1) \(fold+1) L \(m-r+1) \(fold+5)")
            }
            if !folded { digits.append(.init(first:first,count:3,base:panel.at(x,y),tip:panel.at(u,t-3))) }
        }
        if !dorsal {
            // On the palm side the thumb wraps in front of the other
            // fingers. Drawing order changes, anatomical order does not.
            let thumb=Array(panel.rows[start..<(start+3)])
            panel.rows.removeSubrange(start..<(start+3))
            let slot=panel.rows.count
            panel.rows+=thumb
            digits=digits.enumerated().map { i,d in
                .init(first:i==0 ? slot : d.first-3,count:d.count,base:d.base,tip:d.tip)
            }
        }
        return digits
    }

    func sleeve(_ near:Bool) -> (panel:FigurePanel,folds:[Range<Int>]) {
        let sign:Double=near != back ? 1 : -1
        let brace=Double(max(0,-spec.stance))
        let open=max(0,-sign*load)
        let clearance=spec.cut == .wrap ? 234.0 : 201.0
        let socket,elbow,wrist:Double
        if let turn=chestTurn {
            // The receding sleeve is behind the chest. Let the elbow
            // sweep out from its own socket and let the hand hang closer
            // to vertical than a line drawn straight to the shifted hip.
            let depth=sin(turn)
            let outside=near ? -1.0 : 1.0
            socket=outside*shoulderRadius+8*depth
            let room=Double(spec.form?.upperArm ?? 0)*1.6+Double(spec.ease ?? 0)
            let radius=max(0.80,chestScale)
            let bend=near ? 39+26*depth : 38+brace*3
            elbow=socket+outside*(bend+room)+centre(371)+balance*0.22
            let fall=hipShift+balance*0.42
            wrist=near ? fall-(198+Double(build)*0.64)*radius+depth*52+brace*2
                       : fall+max(clearance,(222+Double(build)*0.50)*radius)+brace*6
        } else {
            socket=side ? (near ? -106 : 117) : sign*shoulderRadius
            elbow=side ? (near ? -163 : 163+brace*3)+centre(371)
                       : sign*(Double(210+build)+open*34)+centre(371)
            wrist=side ? (near ? -139+brace*3 : clearance+brace*8)+hipShift
                       : sign*(Double(225+build)+brace*3)+hipShift*1.1
        }
        let shoulder=socket+centre(72)
        let tilt=roll(72)*(chestTurn == nil ? socket : socket/chestScale)+shoulderDrop
        // A distant palm hangs from the forearm, seen on its edge.
        // Reduce the spread towards the fingertips and let the pads
        // curl back in. The cuff and the wrist joint stay in place.
        let receding=chestTurn != nil && !near
        let narrowing=receding ? 0.10+0.18*sin(chestTurn ?? 0) : 0
        let rounded=spec.sleeveRevision==2
        let gathered=rounded || spec.sleeveRevision==1
        let lowerSlope=(wrist-elbow)/310
        let hang=receding ? min(0.12,max(-0.09,lowerSlope*0.40)) : (side ? (near ? 0.09 : 0.21) : -sign*0.08)
        let panel=FigurePanel(nib) { v in
            let y=v.y
            let center=y<371 ? shoulder+(elbow-shoulder)*max(0,(y-72)/299)
                : elbow+(wrist-elbow)*min(1,(y-371)/310)
            let curl=receding ? settle(y,743,819) : 0
            let turn=narrowing*settle(y,681,739)
            let handTilt=max(0,y-681)*hang-8*curl
            let drape=settle(y,16,106)*(1-settle(y,194,318))
            // Upper arm mass eases into the forearm. Keep cloth,
            // muscle and the width of the cuff independent.
            let mass=Double(spec.form?.upperArm ?? 0)*0.022
            let muscle=mass*(0.60+0.40*settle(y,74,185))*(1-settle(y,239,569))
            let width=1+Double(build)*0.004*min(1,max(0,(670-y)/128))+Double(spec.ease ?? 0)*0.020*drape+muscle
            // Arm length is independent of trunk length. Stop stretching
            // at the wrist so the palm and all five finger lengths agree.
            let extensionY=reach*min(1,max(0,(y-72)/609))
            let room=side && near ? 0 : (pelvis(y)-1)*(side ? 150 : sign*176)
            let across=v.x*(side ? -1 : sign)*width*(1-turn)
            // The shoulder rolls away from the throat. A transform
            // confined to the crown keeps the hinge, cuff and each
            // finger fixed, even when the far palm faces the camera.
            let outside=across*(socket<0 ? -1 : 1)
            let crown=gathered ? 1-settle(y,25,203) : 0
            let slant=rounded ? 0.11+0.003*Double(spec.form?.upperArm ?? 0) : 0.17
            let roll=outside*slant*crown
            return stage(center+across+handTilt+room,y+tilt+extensionY-6*curl+roll)
        }
        let wrap=spec.cut == .wrap
        let far=side && !near
        let tone=far ? shade : coat
        let hem=wrap ? 87 : 44
        // Vary the sleeve head independently of the hinge. A tailored
        // shoulder breaks over a short ridge. The jacket has room for
        // padding and the loose sleeve falls off a softer shoulder.
        let flight=spec.cut == .flight
        let top=flight ? 11 : wrap ? 27 : 18
        let cap=flight ? 74 : wrap ? 65 : 60
        let taper=flight ? 68 : wrap ? 65 : 55
        func shell(_ inset:Int) -> String {
            let w=cap-inset,t=taper-inset,h=top+inset
            let slope=wrap ? 23 : flight ? 16 : 10
            let crest=flight ? 31 : 21
            let sleeve=flight
                ? "Q \(w+4) 130 \(w-9) 175 L \(w-3) 207 Q \(w) 221 \(t) 260"
                : "C \(w+3) 141 \(t-5) 202 \(t) 260"
            if gathered {
                // Let the yoke continue into the sleeve. Keep the seam
                // finer than the ink around the outer silhouette. The
                // undersleeve retains its full weight from the elbow.
                let inside=53-(inset==0 ? 0 : comic ? 3 : 1)
                let tuck=flight ? 16 : wrap ? 14 : 9
                let head=top+(inset==0 ? 0 : comic ? 4 : 2)
                if rounded {
                    // Follow the upper deltoid into the outside line
                    // with a continuous tangent. Match the final arc
                    // to the upper arm just above the first crease.
                    let y=head+5
                    let dome=flight ? 4 : wrap ? 1 : 2
                    let bend=crest+tuck/3
                    let neck="-\(inside) 137 C -\(inside-1) 82 -49 \(y+dome) -30 \(y)"
                    let cap=" C -11 \(y-dome) \(bend-16) \(head+tuck-5) \(bend) \(head+tuck+3)"
                    let side=" C \(bend+16) \(head+tuck+11) \(w-2) 77 \(w) 106 "
                    return neck+cap+side+sleeve
                }
                let neck="-\(inside) 137 C -\(inside-1) 97 -\(inside-4) \(head+16) -29 \(head)"
                let shoulder=" Q 3 \(head+2) \(crest+3) \(head+tuck) C \(w-3) \(head+tuck+12) \(w-1) 78 \(w) 106 "
                return neck+shoulder+sleeve
            }
            return "-\(53-inset) 137 C -\(53-inset) 82 -\(48-inset) \(h-4) -19 \(h) Q 2 \(h+1) \(crest) \(h+slope) C \(w-7) \(h+slope+9) \(w) 75 \(w) 106 "+sleeve
        }
        panel.fill(edge,shell(0)+" Q 63 313 59 343 Q 59 356 59 371 Q 59 386 55 424 Q \(hem+12) 543 \(hem) 656 L 34 683 L -30 688 L -\(hem) 643 Q -\(hem+16) 525 -54 424 Q -57 386 -57 371 Q -57 356 -57 342 Q -61 311 -\(taper) 267 Q -50 199 -53 137")
        let soft=spec.garment?.matte == true && !wrap
        let inner=gathered ? (comic ? 50 : 52) : 48
        panel.fill(tone,shell(soft && !comic ? 3 : 5)+" Q 58 313 54 343 Q 54 356 54 371 Q 54 386 50 424 Q \(hem+7) 532 \(hem-4) 649 L 29 676 L -26 681 L -\(hem-5) 638 Q -\(hem+9) 525 -48 424 Q -51 386 -51 371 Q -51 356 -51 342 Q -55 311 -\(taper-5) 267 Q -\(inner-3) 199 -\(inner) 137")
        let underarm=rounded
            ? "-\(inner) 137 C -\(inner-1) 85 -46 \(top+18) -32 \(top+11) Q -41 \(top+35) -29 110 L -26 101 C -27 152 -10 186 5 204 Q -17 191 -32 170 C -20 214 -8 252 -24 276"
            : gathered
            ? "-\(inner) 137 C -\(inner-2) 85 -44 \(top+21) -30 \(top+5) Q -40 \(top+47) -30 121 L -25 107 C -27 169 1 179 7 207 Q -21 194 -30 179 C -17 216 -7 249 -24 276"
            : "-48 137 C -46 80 -39 \(top+15) -19 \(top+6) Q -31 \(top+46) -23 124 L -13 101 Q -17 168 9 203 L -16 185 Q -1 247 -24 276"
        panel.fill(far ? edge : shade,underarm+" L -13 240 Q -35 301 -3 332 L -26 313 Q -19 341 -9 355 Q -5 368 -7 380 L -19 398 Q -26 433 -17 482 L -3 455 L -30 650 L -\(hem-6) 637 Q -\(hem+7) 538 -48 424 Q -51 386 -51 371 Q -51 356 -51 342 Q -55 311 -\(taper-5) 267 Q -\(inner-3) 199 -\(inner) 137")
        let sun=far ? shade : light
        if soft {
            // The light rolls over a soft cap then breaks into a dry
            // fold. The sleeve head is turned away from the far light.
            if rounded {
                panel.fill(sun,"-21 \(top+11) C 20 \(top+10) \(cap-10) \(top+33) \(cap-7) 109 Q \(cap-22) 81 37 121 L 36 111 C 25 134 21 175 1 192 Q 12 161 1 125 L -1 136 C -19 105 -8 70 -21 \(top+11)")
            } else {
                panel.fill(sun,"-18 \(top+4) Q \(cap-9) \(top+17) \(cap-8) 109 Q \(cap-28) 84 39 152 L 34 136 Q 21 204 1 211 Q 12 188 4 159 L -1 167 C 17 92 -27 81 -18 \(top+4)")
            }
        } else {
            panel.fill(sun,"-18 \(top+6) Q 2 \(top+12) 23 \(top+(wrap ? 31 : 25)) Q \(cap-7) \(top+52) \(cap-10) 134 L \(cap-19) 112 Q 29 159 37 189 L 16 160 L 4 108 L -8 124 Q 10 \(top+29) -18 \(top+6)")
        }
        panel.fill(sun,"31 406 Q 45 427 43 462 Q \(hem+1) 523 \(hem-9) 596 L \(hem-20) 626 L 9 550 L 24 567 Q 21 506 8 437 L 28 456")
        if gathered {
            panel.accent(far ? tone : glint,-8,top+11,cap-22,top+(wrap ? 33 : 22),cap-14,99,ink ? 6 : 4)
        } else {
            panel.accent(far ? light : glint,-11,top+13,cap-19,top+(wrap ? 39 : 27),cap-14,106,ink ? 7 : 5)
        }
        // Folds break at the armpit and fan down into the upper arm.
        // Leave the longest plane unbroken on a crisp uniform sleeve.
        panel.fill(sun,"\(taper-14) 216 Q \(taper-4) 289 29 301 L 35 279 Q 23 310 7 317 L 24 271 L 7 285 Q 28 264 \(taper-14) 216")
        panel.fill(far ? edge : shade,"-33 141 Q -18 181 4 204 Q -24 186 -33 141")
        // A small hanging fold on either side. Record the ranges here
        // so different pen styles need not agree on a contour count.
        var folds=[Range<Int>]()
        for sign in [1,-1] {
            let start=panel.rows.count
            let y=sign>0 ? 360 : 385
            let depth=wrap ? 12 : 7
            panel.fill(sign>0 && !far ? shade : edge,"\(sign*48) \(y-15) Q \(sign*43) \(y-2) \(sign*12) \(y+depth) Q \(sign*34) \(y+depth-3) \(sign*42) \(y+13) L \(sign*38) \(y+5) Q \(sign*49) \(y+1) \(sign*48) \(y-15)")
            panel.accent(far ? tone : light,sign*45,y-24,sign*44,y-9,sign*16,y+depth-5,ink ? 8 : 5)
            if comic {
                // Short triangular hatches need just three anchors.
                // Every extra control travels through the hand animation.
                for i in 0..<2 {
                    let x=sign*(37-6*i),start=y-10+4*i
                    panel.fill(edge,"\(x) \(start) L \(x-sign*(5+i)) \(start+14) L \(x-sign*(5+i)) \(start+6)")
                }
            }
            folds.append(start..<panel.rows.count)
        }
        panel.accent(edge,40,455,36,477,24,516,3)
        panel.accent(light,-31,538,-39,597,3,610,6)
        if ink {
            panel.accent(far ? shade : light,-24,116,-47,193,-7,281,13)
            panel.accent(shade,-25,445,21,492,3,555,16)
        } else if !far {
            panel.accent(glint,34,425,41,448,42,474,4)
            panel.accent(light,-23,274,-20,307,1,325,4)
        }
        if wrap {
            panel.fill(shade,"-58 556 Q -28 581 51 542 L 17 573 L 74 550 Q 35 609 -53 608")
            panel.fill(metal,"-77 579 Q -22 619 80 569 Q -22 631 -77 579")
        } else if let g=spec.garment {
            let stitch=far ? shade : light
            if g.fabric == .leather || g.fabric == .nylon {
                // Two broken speculars follow the roll over the sleeve.
                panel.fill(far ? light : glint,"20 \(top+26) Q \(cap-4) 69 \(cap-15) 121 L \(cap-19) 95 L \(cap-22) 110 Q \(cap-23) 61 20 \(top+26)")
                panel.accent(stitch,29,182,44,200,49,247,7)
                panel.accent(far ? tone : glint,41,427,49,451,43,490,6)
            } else {
                // Turn the yoke seam over the sleeve head. Distressed
                // edges catch light in short, unequal lengths.
                panel.line(far ? edge : shade,-39,75,-4,49,cap-6,91,5)
                panel.accent(stitch,-34,78,1,56,cap-6,96,4)
                if wear>2 {
                    // A pale ridge, a gap and a short frayed edge rather
                    // than noise over the whole sleeve. All marks travel
                    // with the arm and therefore survive an elbow bend.
                    let end=16+wear*2
                    panel.fill(far ? tone : scour,"-16 62 Q 4 58 \(end) 69 L 21 69 L 27 73 L 8 68 L 13 71 Q 2 64 -16 62")
                    panel.accent(stitch,end+3,73,end+9,75,cap-9,89,4)
                    if !far && wear>4 {
                        panel.fill(faded,"9 77 Q 29 73 48 92 L 42 90 L 47 106 L 32 98 L 36 116 L 24 105 Q 24 144 8 159 L 13 124 L 6 130 Q 14 97 9 77")
                        panel.accent(scour,8,84,12,90,10,107,4)
                        panel.accent(faded,25,421,44,452,32,518,7+wear)
                    }
                }
            }
        } else if flight {
            // Bellows pocket, flap and zipper pull wrap round the arm.
            panel.fill(edge,"-1 134 Q 36 123 61 100 L 55 170 L 59 207 Q 45 229 2 233 L -5 222")
            panel.fill(shade,"4 146 Q 27 139 55 119 L 50 170 L 55 206 Q 34 223 3 226")
            panel.fill(coat,"5 144 Q 26 138 55 119 L 53 142 L 14 168 L 4 165")
            panel.fill(metal,"9 152 Q 31 143 50 133 Q 35 148 9 152")
            panel.fill(metal,"12 152 L 17 149 L 19 172 L 11 175")
        } else {
            panel.accent(far ? edge : shade,-22,33,8,49,37,49,7)
            panel.accent(far ? light : metal,-20,30,7,44,37,46,4)
            panel.accent(far ? shade : glint,25,182,41,198,38,237,3)
        }
        if rounded,far { panel.reverseCloth=0..<panel.rows.count }
        return (panel,folds)
    }

    func arm(_ near:Bool) throws -> [DirectorPart] {
        let panel=sleeve(near).panel
        let wrap=spec.cut == .wrap
        let hem=wrap ? 87 : 44
        let fingers=hand(panel,near:near)
        let chain=DirectorPart.Limb(hinge:panel.at(0,371),tip:panel.at(0,681),end:panel.at(0,742))
        let prefix=near ? "近" : "远"
        let arm=try panel.part(prefix+"臂",0,72,limb:chain).withFingers(fingers)
        guard arm.fingers?.count==5 else { throw DirectionFailure("全身原画 · 指根与掌面未对齐。") }
        let cuff=FigurePanel(nib,panel.cloth)
        let w=hem+5
        cuff.fill(edge,"-\(w) 598 Q 3 612 \(w) 594 L \(w-4) 678 Q -3 707 -\(w-4) 675")
        if spec.garment != nil && !wrap {
            let knit=spec.garment?.collar == .rib
            let thread=near ? light : coat
            cuff.fill(shade,"-44 604 Q 0 620 44 600 L 40 673 Q 0 695 -40 670")
            cuff.fill(near ? coat : shade,"-13 613 Q 12 616 42 604 L 39 668 Q 22 676 -4 677")
            cuff.line(thread,-43,607,-1,626,43,602,6)
            if knit {
                for x in stride(from:-22,through:32,by:13) {
                    cuff.accent(x<0 ? edge : shade,x,617,x+1,647,x-2,674,5)
                }
            } else {
                cuff.line(edge,7,619,14,643,9,675,5)
                if spec.garment?.matte==true {
                    button(cuff,21,641,matte:true)
                } else {
                    cuff.dot(edge,23,642,10)
                    cuff.dot(metal,23,641,7)
                    cuff.accent(gold,19,641,19,636,26,637,3)
                }
            }
            cuff.line(wear>1 && near ? scour : thread,-39,667,2,688,40,666,4+wear/2)
            if wear>4 {
                cuff.accent(near ? scour : coat,1,667,10,672,17+wear,666,5)
            }
            return [arm,try cuff.part(prefix+"袖口",0,640)]
        }
        cuff.fill(wrap ? accentDark : deep,"-\(w-5) 603 Q 0 617 \(w-4) 599 L \(w-8) 673 Q -2 700 -\(w-8) 670")
        cuff.fill(wrap ? accent : cloth,"-13 610 Q 8 615 \(w-9) 607 L \(w-11) 667 Q 22 677 -4 680")
        cuff.line(metal,-w+2,610,0,630,w-1,607,9)
        cuff.line(metal,-w+5,665,0,690,w-7,663,8)
        cuff.line(gold,-6,677,19,677,w-14,667,4)
        cuff.dot(bronze,w-20,638,10)
        cuff.dot(metal,w-21,636,8)
        cuff.dot(gold,w-19,633,3)
        return [arm,try cuff.part(prefix+"袖口",0,640)]
    }

    func badge(_ c:FigurePanel,_ x:Int,_ y:Int) {
        guard let motif=spec.emblem else { return }
        // Pin the rigid hardware to the coat. Neither the amount of
        // cloth nor the pull of the arm can stretch a metal medallion.
        let first=c.rows.count
        let centre=Vec2(Double(x),Double(y))
        let pin=spine(centre)
        let tilt=atan(roll(Double(y)))
        c.badgeMap={ point in
            let local=point-centre
            return pin+Vec2(local.x*chestScale,local.y).rotated(by:tilt)*(height/1664)
        }
        defer {
            c.seam.badge=first..<c.rows.count
            c.seam.pin=pin
        }
        c.dot(edge,x,y+3,26)
        c.dot(bronze,x,y,23)
        c.dot(metal,x,y-1,21)
        c.dot(deep,x,y,18)
        switch motif {
        case .star:
            c.fill(gold,"\(x) \(y-16) L \(x+4) \(y-5) L \(x+16) \(y-5) L \(x+6) \(y+2) L \(x+10) \(y+14) L \(x) \(y+6) L \(x-10) \(y+14) L \(x-6) \(y+2) L \(x-16) \(y-5) L \(x-4) \(y-5)")
        case .crescent:
            c.dot(gold,x-2,y,14)
            c.dot(deep,x+4,y-4,13)
            c.dot(metal,x+6,y,4)
        case .leaf:
            c.fill(gold,"\(x-8) \(y+13) C \(x-19) \(y-8) \(x) \(y-5) \(x+11) \(y-14) Q \(x+13) \(y+12) \(x-8) \(y+13)")
            c.line(deep,x-9,y+15,x+1,y-4,x+6,y-5,3)
        }
        c.line(gold,x-21,y-7,x-16,y-21,x+4,y-22,3)
    }

    var waist:Int { (spec.cut == .flight ? 151 : spec.cut == .wrap ? 132 : 123)+build/2 }

    func jacket(unfastened:Bool=false) -> FigurePanel {
        let c=FigurePanel(nib,spine)
        let wrap=spec.cut == .wrap,flight=spec.cut == .flight
        let shoulder=189+build,hip=170+build/3
        let stop=(flight ? 586 : wrap ? 901 : 727)+spec.hem*(wrap ? 16 : 6)
        let flare=(wrap ? 255 : flight ? 165 : 197)+build/3
        let seam=frontSeam
        // Continuous shoulder-to-pelvis underdrawing. The lower section
        // remains present under a long coat or a bloused flight jacket.
        let ridge=shoulder-(flight ? 35 : 29)
        let chest=shoulder-(flight ? 0 : 13)
        let waistEase=flight ? 21 : wrap ? 7 : 0
        func bodice(_ inset:Int) -> String {
            let r=ridge-inset,c=chest-inset,w=waist-inset,h=hip-inset
            // Trace the trapezius into the sleeve seam, then round the
            // rib cage before narrowing at the soft waist. No right angle
            // where a rotating sleeve uncovers the armhole.
            let top = -30+inset
            let seam=(flight ? 16 : 23)+inset
            let neck=wrap ? 11 : 22,high=wrap ? 25 : 15
            return "-57 \(top) C -86 \(top+neck) -111 \(seam-high) -\(r) \(seam) Q -\(r-24) 72 -\(c) 185 C -\(c+6) 262 -\(w+waistEase) 342 -\(w) 418 Q -\(w+17) 505 -\(h) 602 L -\(h) \(683-inset) Q 0 \(735-inset) \(h) \(680-inset) L \(h) 592 Q \(w+8) 482 \(w) 421 C \(w+waistEase) 359 \(c+15) 264 \(c) 174 Q \(r-23) 78 \(r) \(seam+3) C 107 \(seam-high+5) 91 \(top+neck+6) 55 \(top)"
        }
        c.fill(edge,bodice(0))
        c.fill(coat,bodice(6))
        c.fill(shade,"-56 -22 Q -140 128 -96 267 L -78 208 Q -99 324 3 407 L -46 397 L -5 427 L -39 540 L -36 642 L -\(hip-5) 649 L -\(waist-5) 418 C -\(waist+waistEase-5) 342 -\(chest+1) 262 -\(chest-5) 185 Q -\(ridge-29) 72 -\(ridge-7) \(wrap ? 37 : 29) C -104 15 -87 3 -56 -22")
        c.fill(light,"55 -22 C 92 16 103 19 \(ridge-10) \(wrap ? 43 : 35) Q \(ridge-25) 85 \(chest-10) 165 Q \(chest-1) 205 111 288 L 132 227 Q 87 279 50 263 L 73 195 L -24 114")
        c.fill(shade,"\(chest-7) 174 Q \(chest-11) 247 86 291 L 123 284 L 80 357 L 105 351 L 61 436 L \(waist-5) 419 C \(waist+waistEase-5) 359 \(chest+10) 264 \(chest-7) 174")
        c.fill(shade,"-117 275 Q -37 322 46 282 Q -9 326 -50 322 L -20 347")
        c.line(edge,-114,288,-53,334,-3,319,4)
        c.line(light,-32,395,49,392,110,313,8)
        c.line(glint,80,359,99,339,116,311,4)
        c.line(light,-85,348,-72,371,-63,384,5)
        c.line(edge,91,411,111,376,113,354,5)
        // Keep the turned-away rib cage in one contiguous plane, even
        // with the near sleeve overlapping the side of the jacket.
        if flight,chestTurn != nil,let garment=spec.garment,garment.closure != .open {
            closedJacket(c,placket:seam,ridge:ridge,chest:chest)
        } else if side,let garment=spec.garment,!wrap,garment.closure != .open {
            // The near arm screens most of the dark side. Carry the
            // turn of the rib cage down to the waistband in the exposed
            // strip between sleeve and placket, even on a narrow chest.
            let right=min(119,waist-6)
            c.fill(coat,"-84 72 Q -20 107 68 77 L \(right) 211 L \(right-9) 318 L 62 398 Q 21 422 -69 425 L -89 256")
            c.fill(shade,"-\(ridge-17) 75 L -55 86 Q -2 101 -6 171 Q -6 215 -24 248 L -8 231 Q -36 292 3 352 L -17 335 Q -7 387 -43 414 L -\(waist-5) 422 C -\(waist+waistEase-5) 342 -\(chest+1) 262 -\(chest-5) 185")
            c.fill(light,"55 78 Q 90 80 \(right) 62 L \(right+5) 178 Q \(right) 235 94 264 L 104 245 Q 77 260 54 295")
            c.accent(shade,-55,268,-28,310,9,321,10)
            c.accent(light,-28,336,3,354,27,348,6)
            c.accent(shade,18,401,56,386,92,346,9)
        } else if side {
            c.fill(shade,"-\(ridge-17) 75 L -48 88 Q -73 224 37 298 L 8 292 Q 48 341 35 372 L 3 361 L 49 445 L -\(waist-6) 447 L -\(waist-5) 418 C -\(waist+waistEase-5) 342 -\(chest+1) 262 -\(chest-5) 185")
            c.line(edge,-109,293,-47,322,-6,321,5)
            c.line(coat,-94,312,-31,348,2,350,6)
        }
        // Flared hem breaks at the fastening instead of flattening to a
        // rectangle. The opening follows the direction of the camera.
        if !flight {
            let tip=wrap ? 84 : 25
            c.fill(edge,"-\(waist+2) 438 Q -\(hip+8) 586 -\(flare) \(stop-31) Q -118 \(stop+18) \(seam-tip) \(stop) L \(seam+7) \(stop-76) L \(seam+tip) \(stop-8) Q 148 \(stop-12) \(flare) \(stop-55) L \(waist+4) 433")
            c.fill(coat,"-\(waist-3) 433 Q -\(hip) 589 -\(flare-7) \(stop-34) Q -99 \(stop+9) \(seam-tip-4) \(stop-7) L \(seam+7) \(stop-88) L \(seam+tip+4) \(stop-15) Q 135 \(stop-15) \(flare-6) \(stop-57) L \(waist-2) 434")
            // Let the pleat start under the sleeve. On a cropped coat
            // bring the fold forward as the hem rises, so the shadow
            // still wraps around the hip below the belt.
            let tailored=side && !wrap
            // The sleeve covers more of the turned plane when bracing.
            // Carry the pleat towards the fastening instead of crowding
            // the lit side with a second band of reflected light.
            let brace=max(0,-spec.stance)
            let fold:Int, rim:Int
            if tailored {
                fold = -20+max(0,-spec.hem)*2+brace*3
                rim = 19
            } else if side {
                fold = 22+brace*2
                rim = brace*2
            } else {
                fold = wrap ? -14 : (170-hip)*2
                rim = 0
            }
            c.fill(shade,"-\(waist-3) 434 L \(fold-20) 450 Q \(fold+9) 495 \(fold) 554 L \(fold+18) 523 Q \(fold) 625 \(fold-34) \(stop-10) Q -116 \(stop-10) -\(flare-7) \(stop-34) Q -\(hip) 589 -\(waist-3) 434")
            c.fill(light,"\(waist-33+rim) 475 L \(waist+2) 480 L \(flare-24) \(stop-59) L \(flare-64+rim) \(stop-49) L \(waist-12+rim/2) 560 L \(waist-37+rim) 603")
            c.line(deep,-91,497,-107,610,49-flare,stop-35,9)
            c.line(shade,67,475,98,543,66,stop-58,8)
            let binding=spec.garment==nil || wrap ? metal : wear>4 ? scour : light
            c.line(binding,-flare+5,stop-50,-109,stop-18,seam-tip-4,stop-26,6)
            c.line(binding,seam+tip+6,stop-34,150,stop-40,flare-5,stop-73,5)
            if wrap && !back {
                c.fill(accentDark,"-73 472 Q -133 614 -\(flare-29) \(stop-31) L -\(flare-56) \(stop-20) Q -100 604 -51 471")
                c.line(metal,-55,471,-109,604,-flare+49,stop-26,5)
            }
        } else {
            c.fill(deep,"-\(hip) 570 L \(hip) 565 L \(hip+2) 674 Q 13 721 -\(hip) 676")
            c.fill(cloth,"-83 573 L 117 578 L 148 667 L 17 646 L -8 688 L -115 675")
            // The inflated shell gathers over a short ribbed welt.
            // Locate all gathers from the welt, including cropped cuts.
            let fold=stop-41
            let puff=waist+24
            c.fill(edge,"-\(waist+1) 402 C -\(puff) 441 -\(puff+5) \(fold-18) -\(hip-8) \(fold) L -\(hip-9) \(stop) Q 0 \(stop+32) \(hip-9) \(stop) L \(hip-8) \(fold+4) Q \(puff+13) \(fold-29) \(waist+3) 397 Q 95 460 -\(waist+1) 402")
            c.fill(coat,"-\(waist-6) 394 Q -\(puff+7) \(fold-54) -\(hip-13) \(fold) Q 0 \(stop-21) \(hip-14) \(fold+5) Q \(puff+10) \(fold-32) \(waist-6) 388 Q 92 457 18 436 L 50 416 Q 5 441 -\(waist-6) 394")
            c.fill(shade,"-\(waist-5) 409 Q -112 422 -36 428 L -58 436 L -12 438 L -24 \(fold-23) L 63 \(fold-58) Q 44 \(fold-26) 1 \(fold-16) L 88 \(fold-25) Q 65 \(fold+17) -\(hip-13) \(fold) Q -\(puff+1) \(fold-37) -\(waist-5) 409")
            c.line(light,-116,fold-39,-48,fold-22,39,fold-51,10)
            c.fill(light,"108 \(fold-53) Q \(waist+26) \(fold-84) \(waist+2) \(fold-97) Q \(puff-4) \(fold-50) 137 \(fold-9) L 143 \(fold-40) L 92 \(fold-18)")
            c.accent(edge,-142,fold-38,-103,fold-12,-58,fold-9,6)
        }
        if back {
            c.fill(shade,"-\(ridge-13) 47 Q 4 112 \(ridge-13) 45 L 135 186 L 0 227 L -133 180")
            c.fill(coat,"-\(ridge-21) 46 Q 4 109 \(ridge-21) 45 L 123 154 L 4 197 L -123 154")
            c.line(spec.garment==nil || wrap ? metal : light,-129,147,0,243,129,144,8)
            c.line(edge,1,221,0,324,0,406,5)
            c.line(light,6,222,4,324,6,400,4)
            badge(c,0,133)
        } else if wrap {
            // In profile the far end wraps out of sight around the
            // rib cage. Keep a wedge of the coat dye above the sash.
            let cross=side ? 147+build/2 : 123
            c.fill(side ? coat : shade,"-125 21 Q -78 129 \(cross) 373 L \(cross+8) 283 L 37 81")
            c.fill(deep,"-112 8 Q -43 164 \(cross-29) 330 L \(cross-4) 254 L 60 43")
            c.fill(accent,"-98 11 Q -31 168 \(cross-7) 286 L \(cross-4) 271 L 53 34")
            c.fill(side ? coat : shade,"114 17 Q 54 185 -139 350 L -124 424 Q 100 244 138 80")
            if side {
                c.fill(deep,"104 12 Q 48 178 -140 346 L -131 381 Q 63 234 136 55")
            } else {
                c.fill(deep,"104 12 Q 48 178 -145 339 L -133 394 Q 56 248 142 60")
            }
            c.line(metal,126,42,64,206,-133,371,7)
            c.line(light,-100,401,25,319,88,238,8)
            badge(c,seam-106,319)
        } else if let garment=spec.garment {
            front(c,garment,stop:stop,unfastened:unfastened)
        } else {
            let lapel=flight ? 175 : 291
            c.fill(shade,"-113 13 L \(seam) \(lapel+47) L 158 75 L 96 5")
            c.fill(gold,"-70 12 L \(seam) \(lapel-56) L 96 12")
            c.fill(deep,"-91 14 L -137 92 L -88 99 L -122 126 L \(seam) \(lapel+30) L 150 122 L 119 104 L 156 90 L 91 10 L \(seam) \(lapel-42)")
            c.fill(coat,"-93 24 L -125 82 L -76 96 L -108 124 L \(seam-5) \(lapel+11)")
            c.fill(light,"92 18 L 142 85 L 106 100 L 136 124 L \(seam+5) \(lapel+12)")
            c.line(metal,-110,123,-53,lapel-64,seam,lapel+19,5)
            c.line(metal,136,122,129,lapel-86,seam,lapel+20,5)
            c.line(edge,seam,lapel,seam+3,401,seam,flight ? stop-27 : stop-82,6)
            if flight {
                c.line(metal,seam+4,lapel,seam+7,382,seam+4,stop-29,5)
                c.fill(metal,"\(seam-5) 178 L \(seam+8) 178 L \(seam+11) 214 L \(seam-11) 211")
                c.fill(deep,"-127 197 L -25 213 L -31 254 L -121 243")
                c.line(accentLight,-124,203,-82,216,-27,219,8)
            } else {
                for y in [348,409,545,615] where y<stop-79 {
                    c.dot(edge,seam-19,y+4,12)
                    c.dot(bronze,seam-19,y,10)
                    c.dot(metal,seam-20,y-2,8)
                    c.dot(gold,seam-22,y-5,3)
                }
            }
            badge(c,seam-109,flight ? 163 : 207)
        }
        if flight && !side {
            c.fill(shade,"-\(waist+2) 265 Q -27 285 -10 320 L -53 311 Q -19 362 -22 411 L -66 452 L -\(waist-4) 423")
            c.line(deep,-waist,310,-87,335,-62,333,6)
        }
        return c
    }

    /// The near sleeve hides the side seam. Turn the chest light with
    /// the fastening and let the shadow wrap back under the ribs. On a
    /// square stance the far panel is wide, on a turn the pocket side
    /// takes more of the light. Keep the welt, pocket and trim on top.
    private func closedJacket(_ c:FigurePanel,placket x:Int,ridge:Int,chest:Int) {
        let rib=chest-7,hem=waist-6
        let roll=(x-104)/2
        let tuck=x+(hem-x)/2
        // The returning flank and the fold above the welt form one
        // continuous shadow. Use the bodice curves at both armholes.
        c.fill(shade,"-\(ridge-12) 68 Q -24 89 \(ridge-22) 62 Q \(ridge-24) 90 \(rib) 174 C \(chest+8) 264 \(hem+21) 359 \(hem) 420 Q 7 440 -\(hem) 417 C -\(hem+21) 342 -\(chest) 262 -\(rib) 185")
        // Keep the dye continuous across the breast. Turn the lower
        // edge up around the far ribs before the worn placket crosses
        // it. The pocket sits on the near plane, above the waist fold.
        c.fill(coat,"\(roll-51) 71 Q 5 89 \(ridge-23) 60 Q \(ridge-29) 97 \(rib-3) 172 Q \(rib-11) 230 \(tuck+9) 251 L \(tuck+35) 249 Q \(tuck+6) 277 \(x-9) 287 L \(x+7) 291 Q \(x-31) 309 \(roll) 355 L \(roll+3) 337 L \(roll-26) 368 Q \(roll-39) 311 \(roll-16) 246 L \(roll-36) 267 Q \(roll-10) 177 \(roll-51) 71")
        // Grazing light belongs on the shoulder and the outboard
        // fold. A second stripe down the whole front splits the dye
        // and visually doubles the width of the fastening.
        let crest=max(x+5,ridge-79)
        c.fill(light,"\(crest) 80 L \(ridge-25) 67 Q \(ridge-30) 100 \(rib-12) 168 L \(rib-32) 196 L \(rib-26) 169 Q \(ridge-55) 115 \(crest) 80")
        c.accent(shade,roll-31,262,roll-8,289,x-24,296,9)
        c.accent(light,roll-10,311,roll+4,312,x-26,304,6)
        c.accent(coat,x+17,389,tuck+6,367,hem-10,321,11)
    }

    func costume() throws -> [DirectorPart] {
        let seam=frontSeam
        let flight=spec.cut == .flight
        let stop=586+spec.hem*6,hip=170+build/3
        var result=[try jacket().part("躯干",0,402)]
        result.append(try collar(seam))
        result.append(try belt(seam,flight ? stop-22 : 456,waist:flight ? hip-10 : waist+9))
        return result
    }
    func collar(_ seam:Int) throws -> DirectorPart {
        let p=FigurePanel(nib,spine)
        let u=seam/2
        if spec.cut != .wrap,let garment=spec.garment,let style=garment.collar {
            _=dress(p,garment,style)
            return try p.part("衣领",0,7)
        }
        if spec.cut == .flight {
            // A padded standing collar with a split above the zip.
            p.fill(edge,"-102 -18 Q 0 3 91 -19 L 112 43 L \(u+4) 85 L -113 51")
            p.fill(accentDark,"-97 -13 Q -5 8 86 -14 L 105 39 L \(u) 76 L -106 46")
            p.fill(accent,"-98 -13 Q -10 7 86 -14 L 98 26 Q 17 60 -99 22")
            p.line(accentLight,-95,-7,8,15,88,-8,9)
            p.line(metal,-103,35,-8,73,99,30,5)
            if !back {
                p.fill(edge,"\(u-18) 0 L \(u+12) -1 L \(u+6) 78 L \(u-11) 74")
                p.fill(metal,"\(u-4) 37 L \(u+4) 35 L \(u+2) 69 L \(u-5) 69")
                p.fill(gold,"\(u-9) 32 L \(u+9) 31 L \(u+10) 47 L \(u-10) 49")
            }
            return try p.part("衣领",0,7)
        }
        if spec.cut == .wrap {
            // Two overlapping bindings turn into a continuous nape band.
            p.fill(edge,"-95 -17 Q 3 -8 89 -18 L 112 33 L \(u-10) 126 L -108 31")
            p.fill(accentDark,"-89 -13 L 85 -13 L 105 28 L \(u-9) 117 L -102 27")
            p.fill(accent,"-89 -13 Q -2 28 85 -13 L 102 22 Q 23 57 -97 19")
            p.line(gold,-85,-9,3,37,85,-9,8)
            if back {
                // Continue the coloured binding over both shoulders.
                // The far fold still reads when hair covers the centre.
                p.fill(accent,"-100 21 Q -24 54 99 18 L 102 28 Q 27 66 -9 93 Q -61 53 -100 26")
                p.line(gold,-97,26,-41,48,-10,89,7)
                p.line(metal,-10,89,29,58,94,28,6)
            } else {
                p.fill(gold,"-81 -8 Q -23 15 \(u+30) 72 L \(u-6) 95 Q -4 66 -85 3")
                p.fill(accent,"84 -12 Q 73 27 \(u-35) 90 L \(u-10) 121 Q 64 78 104 23")
                p.fill(gold,"84 -11 Q 79 17 \(u-38) 87 L \(u-22) 99 Q 85 31 89 -1")
                p.line(metal,95,20,75,57,u-5,115,5)
            }
            return try p.part("衣领",0,7)
        }
        p.fill(edge,"-94 -18 Q -57 -23 5 -15 L 89 -22 L 113 41 L \(u) 113 L -111 45")
        p.fill(accentDark,"-88 -13 Q -54 -22 4 -10 L 86 -17 L 105 38 L \(u) 105 L -105 41")
        p.fill(accent,"-89 -14 Q 0 30 86 -17 L 96 30 Q \(u+21) 107 \(u-35) 73 L -92 29")
        p.fill(accentLight,"-91 -12 Q -29 20 84 -10 Q 48 14 15 19 L 51 17 Q -7 45 -91 1")
        p.line(gold,-87,-9,-28,27,69,-6,5)
        p.line(accentDark,-76,23,u,65,94,9,8)
        p.line(metal,-83,42,u,99,97,17,5)
        if !back {
            p.fill(accentDark,"\(u-15) 57 L \(u+27) 49 L \(u+38) 104 L \(seam) 165 L \(u-27) 109")
            p.fill(accent,"\(u-11) 57 L \(u+20) 58 L \(seam+9) 110 L \(seam) 153 L \(u-8) 104")
            p.line(accentLight,u+10,67,seam+17,92,seam,132,7)
            p.dot(bronze,u,64,14)
            p.dot(metal,u-1,62,11)
            p.dot(gold,u-3,57,5)
        }
        return try p.part("衣领",0,7)
    }

    func belt(_ seam:Int,_ y:Int,waist w:Int) throws -> DirectorPart {
        let p=FigurePanel(nib) { v in spine(v+Vec2(0,Double(y))) }
        if let g=spec.garment,spec.cut != .wrap {
            waistFinish(p,g,w:w)
            return try p.part("腰封",0,0)
        }
        p.fill(edge,"-\(w) -27 Q 0 -11 \(w) -27 L \(w+4) 20 Q 0 49 -\(w+5) 21")
        p.fill(spec.cut == .wrap ? accentDark : boot,"-\(w-3) -22 Q 0 -7 \(w-3) -22 L \(w) 16 Q 0 41 -\(w) 17")
        p.line(spec.cut == .wrap ? accent : leather,-w+2,-16,-13,16,w-4,-14,14)
        p.line(metal,-w+1,11,12,35,w,12,4)
        if !back {
            let x=seam
            p.fill(bronze,"\(x-31) -18 L \(x+30) -17 L \(x+29) 31 L \(x-29) 36")
            p.fill(metal,"\(x-27) -16 L \(x+29) -16 L \(x+27) 25 L \(x-26) 31")
            p.fill(boot,"\(x-20) -8 L \(x+23) -8 L \(x+20) 20 L \(x-20) 23")
            p.line(gold,x-27,-11,x-7,-17,x+25,-12,5)
            p.fill(metal,"\(x-18) 3 L \(x+10) 0 L \(x+9) 10 L \(x-17) 11")
        }
        return try p.part("腰封",0,0)
    }
}

// The jacket, collar and waist remain independently editable. Share
// their centreline and the point where the two front edges meet.
private extension FigureDraft {
    var frontSeam:Int {
        guard side else { return 0 }
        if let turn=chestTurn {
            // Follow the front of the rib ellipse rather than the
            // midpoint of its projected silhouette. Leave room for
            // the far lapel and the seam allowance on an open coat.
            let limit=spec.garment?.closure == .open ? 58 : 80
            return min(limit,Int((104*sin(turn)/chestScale).rounded()))
        }
        return spec.garment != nil && spec.cut != .wrap ? 58 : 80
    }

    var wear:Int { spec.garment?.wear ?? 0 }
    var scour:String {
        String(HexColor.mix("#"+coat,"#E8E1CC",Double(20+wear*5)/100).dropFirst())
    }
    var faded:String {
        String(HexColor.mix("#"+light,"#DAD3C3",Double(wear*2)/100).dropFirst())
    }

    // A horn button set into a worn buttonhole. Keep the same three
    // contours as a stud, but lose the hard metallic rim and glint.
    func button(_ p:FigurePanel,_ x:Int,_ y:Int,matte:Bool) {
        if matte {
            p.fill(edge,"\(x-13) \(y+2) L \(x-7) \(y-1) Q \(x) \(y-16) \(x+9) \(y-3) L \(x+23) \(y-1) L \(x+10) \(y+2) Q \(x+4) \(y+16) \(x-6) \(y+8)")
            p.dot(shade,x,y,7)
            p.accent(wear>4 ? faded : light,x-3,y-3,x,y-1,x+3,y+2,4)
        } else {
            p.dot(edge,x,y+3,12)
            p.dot(bronze,x,y,9)
            p.accent(metal,x-7,y,x-1,y-9,x+7,y-3,6)
        }
    }

    /// Draw a sewn button at eight subdivisions per drafting unit.
    /// The welt and its stitches follow the pattern. The hard rim and
    /// the four holes share a tangent plane pinned at the thread knot.
    private func sewnButton(_ p:FigurePanel,_ x:Int,_ y:Int,_ b:DirectorFigure.Garment.Button) {
        func dye(_ a:String,_ b:String,_ weight:Double) -> String {
            String(HexColor.mix("#"+a,"#"+b,weight).dropFirst())
        }
        let base=Vec2(Double(x),Double(y))
        let pin=spine(base)
        let tilt=atan(roll(Double(y)))
        let scale=height/(1664*8)
        p.stitchMap={ v in spine(base+v*(1.0/8)) }
        p.buttonMap={ v in pin+Vec2(v.x*chestScale,v.y).rotated(by:tilt)*scale }

        let clothEdge=dye(shade,edge,0.55),ridge=dye(coat,faded,0.68)
        let thread=dye(b.thread,"FFF2D6",0.42),dark=dye(b.thread,"170E20",0.64)
        let first=p.rows.count
        // Tension and compression folds fan out from the two ends of
        // the buttonhole. Break the longer strokes where the dye wears.
        p.fill(clothEdge,"-110 -4 Q -194 -43 -348 -33 Q -241 -39 -197 -12 L -224 -15 Q -173 14 -112 20")
        p.fill(ridge,"-112 21 Q -210 22 -287 -23 L -254 6 L -271 5 Q -216 39 -112 30")
        p.fill(clothEdge,"127 -19 Q 210 -14 324 -86 L 269 -36 L 296 -43 Q 194 0 127 -1")
        p.fill(ridge,"131 5 Q 210 -10 257 -22 Q 206 6 133 13")
        p.fill(clothEdge,"-118 61 Q -194 105 -282 105 Q -165 113 -128 78 L -158 84")
        p.fill(ridge,"136 33 C 195 94 300 83 367 114 Q 265 84 247 77 L 269 76 Q 205 68 136 33")
        // Topstitching follows the folded placket. Gaps reveal the
        // puncture beneath each strand instead of a dashed outline.
        for j in -4...4 where abs(j)>1 {
            let a=j*48
            let u = -64 + (j%3)
            let v = 91 - j/2
            p.line(clothEdge,u,a-14,u+1,a+1,u,a+19,6)
            p.accent(ridge,u-1,a-13,u-3,a-3,u,a+15,4)
            p.line(clothEdge,v,a-13,v-2,a,v,a+21,5)
            p.accent(ridge,v,a-12,v-2,a+2,v,a+16,4)
        }
        p.fill(ridge,"-111 -6 Q 29 -24 153 -19 L 168 -9 Q 159 4 144 6 L -92 18")
        p.fill(edge,"-103 -2 Q -6 -12 142 -12 Q 161 -8 145 -2 L 13 7 L -94 12")
        p.line(clothEdge,144,-20,151,-11,156,4,6)
        if wear>3 {
            p.accent(faded,-119,-139,-133,-80,-122,-46,5)
            p.accent(ridge,137,-184,134,-135,138,-99,6)
            p.accent(faded,142,18,171,23,182,38,4)
            p.accent(clothEdge,142,24,173,26,185,47,3)
        }
        // Rim casts a short dark core and a wider bounce onto the cloth.
        p.fill(clothEdge,"-85 20 C -91 92 -8 138 63 102 C 118 72 112 14 83 -38 L 39 -58")
        p.dot(edge,7,14,94)
        p.stitches=first..<p.rows.count
        let start=p.rows.count
        let face=b.face,ink=dye(face,"150F20",0.83)
        let cut=dye(face,"382234",0.48),half=dye(face,"513B48",0.23)
        let crest=dye(face,"FFF7D7",0.60),shine=dye(face,"FFFDF2",0.91)
        p.dot(ink,0,0,96)
        p.dot(cut,0,0,91)
        p.dot(face,-2,-4,87)
        p.fill(crest,"-87 -20 C -76 -69 -19 -108 38 -78 L 23 -79 L 30 -75 Q -43 -86 -87 -20")
        p.fill(shine,"-74 -47 Q -62 -70 -35 -78 L -47 -69 Q -24 -77 -19 -75 Q -54 -65 -74 -47")
        p.fill(half,"-69 50 Q -21 103 54 62 L 35 76 Q -27 104 -69 50")
        // The bevel around the recessed centre is lit on the opposite
        // side to the rolled outer edge. A highlight skips its lower arc.
        p.dot(cut,-2,-4,70)
        p.dot(half,0,0,65)
        p.fill(face,"-63 -6 Q -46 -53 -7 -54 Q 52 -50 64 -8 Q 45 61 -41 47 Q -63 23 -63 -6")
        p.fill(crest,"-45 46 Q 39 83 67 4 C 66 61 1 96 -45 46")
        p.accent(shine,5,65,28,65,43,46,4)
        p.accent(crest,-78,5,-78,18,-68,32,3)
        p.accent(cut,60,-63,68,-52,78,-48,3)
        for (a,d) in [(-27,-18),(18,-27),(27,18),(-18,27)] {
            p.dot(crest,a,d+2,14)
            p.dot(ink,a,d,13)
        }
        // One stitch crosses over the other. The narrow light strokes
        // follow the twist of the thread and stop inside the holes.
        p.fill(ink,"-26 28 Q -5 -13 13 -32 Q 25 -38 26 -24 Q 9 -2 -12 34 Q -22 39 -26 28")
        p.fill(b.thread,"-24 28 Q -12 2 14 -31 Q 21 -36 24 -26 Q 3 -3 -14 32 Q -21 34 -24 28")
        p.accent(thread,-22,27,-9,0,17,-30,4)
        p.fill(ink,"-34 -13 Q -12 -8 22 27 Q 34 28 35 14 Q 10 -11 -22 -26 Q -35 -28 -34 -13")
        p.fill(dark,"-33 -17 Q -13 -10 24 25 Q 32 27 33 15 Q 8 -11 -24 -25 Q -34 -25 -33 -17")
        p.fill(b.thread,"-32 -19 Q -14 -13 26 22 Q 32 23 32 15 Q 8 -11 -25 -25 Q -31 -25 -32 -19")
        p.accent(thread,-28,-23,-3,-13,28,16,4)
        p.accent(thread,-15,-14,1,-6,17,10,3)
        p.seam.button=start..<p.rows.count
        p.seam.buttonPin=pin
    }

    var opening:Int {
        switch spec.garment?.collar {
        case .rib: return 64
        case .stand: return 59
        case .spread: return 126
        case .lapel: return 238
        case .hood: return 135
        case nil: return 0
        }
    }

    /// Closed zipper tape drawn in the jacket's material coordinates.
    /// The top layer conceals the unused teeth. Extending a single row
    /// from slider to waist would stretch the teeth during the pull.
    private func toothedTape(_ p:FigurePanel,x:Int,bottom:Int) {
        let first=opening,mid=(first+bottom)/2
        p.fill(edge,"\(x-10) \(first) L \(x+10) \(first) L \(x+10) \(bottom) L \(x-10) \(bottom)")
        p.fill(deep,"\(x-8) \(first) L \(x+8) \(first) L \(x+8) \(bottom) L \(x-8) \(bottom)")
        p.line(light,x+9,first+8,x+10,mid,x+9,bottom-4,2)
        p.line(shade,x-15,first+5,x-18,mid,x-13,bottom-1,6)
        // Lay the two rails half a pitch apart. Use short runs so
        // they follow the rib cage into the waist on a turned torso.
        let start=p.rows.count
        for side in [-1,1] {
            var y=first+(side<0 ? 2 : 8)
            let base=x+side*6,inset=x+side*3
            while y+6<bottom-4 {
                let foot=y
                var points=["\(base) \(foot)"]
                for _ in 0..<8 where y+6<bottom-4 {
                    points.append("\(inset) \(y)")
                    points.append("\(x-side) \(y+1)")
                    points.append("\(x-2*side) \(y+4)")
                    points.append("\(inset) \(y+5)")
                    y+=12
                }
                points.append("\(base) \(y-7)")
                p.fill(side<0 ? metal : bronze,points.joined(separator:" L "))
            }
        }
        p.interlock=start..<p.rows.count
        p.line(gold,x-5,first+6,x-6,mid,x-5,bottom-11,2)
        p.fill(bronze,"\(x-7) \(bottom-11) L \(x+7) \(bottom-11) L \(x+7) \(bottom) L \(x-7) \(bottom)")
        p.line(metal,x-5,bottom-9,x+1,bottom-10,x+5,bottom-8,3)
    }

    func front(_ p:FigurePanel,_ g:DirectorFigure.Garment,stop:Int,unfastened:Bool) {
        let x=frontSeam,top=unfastened ? 314 : opening
        let taped=g.closure == .zip && (1...3).contains(spec.zipRevision ?? 0)
        let bottom=stop-(spec.cut == .flight ? 26 : 86)
        let trim=wear>3 ? scour : light
        if g.closure == .open {
            // The open coat shows the shirt all the way to the waist.
            // Curve the near edge out at the rib cage and back at the hip.
            let a=x-(side ? 82 : 64),b=x+(side ? 43 : 64)
            let l=a-7,r=b+6
            p.fill(edge,"-81 8 Q \(a-34) \(top) \(a) 307 Q \(a+7) 403 \(l) \(bottom) L \(r) \(bottom) Q \(b-7) 440 \(b) 287 L 91 3")
            p.fill(accentDark,"-69 9 Q \(a-27) \(top) \(a+6) 307 Q \(a+15) 403 \(l+7) \(bottom-6) L \(r-6) \(bottom-6) Q \(b-13) 438 \(b-6) 285 L 84 7")
            // The undershirt turns with the body. Run the shadow from
            // the neck to the waist, breaking the curve at the rib cage.
            let rib=(a+b)/2
            if spec.liningRevision==1 {
                // Let the light turn in one sweep through the rib cage.
                // Keep the gathered lower fold on the dark side of the
                // same boundary instead of cutting the shirt into chips.
                let fold=rib-6,tension=rib+6
                p.fill(accent,"-21 36 C \(rib+8) 127 \(fold-9) 178 \(fold) 245 Q \(tension) 302 \(rib) 351 L \(rib+12) 334 Q \(fold-12) 390 \(rib-2) \(bottom-7) L \(r-7) \(bottom-7) Q \(b-14) 439 \(b-7) 285 L 75 45")
            } else {
                p.fill(accent,"-21 36 Q \(rib+10) 139 \(rib-12) 237 L \(rib+5) 219 Q \(rib-14) 273 \(rib-2) 313 L \(rib+14) 338 L \(rib) 330 Q \(rib+11) 407 \(rib-12) \(bottom-7) L \(r-7) \(bottom-7) Q \(b-14) 439 \(b-7) 285 L 75 45")
            }
            p.accent(accentLight,rib+6,372,rib+28,366,b-13,346,7)
            p.accent(accentDark,rib+18,308,rib+35,290,b-23,267,5)
            p.line(trim,-85,26,a-38,top,a-5,303,6)
            p.line(trim,a-5,303,a+1,416,l-6,bottom,5)
            p.line(light,b+4,286,b-3,443,r+6,bottom,6)
            p.fill(shade,"\(a-4) 311 Q \(a+1) 396 \(l-8) \(bottom) L \(l-29) \(bottom-6) Q \(a-9) 421 \(a-4) 311")
        } else {
            // Pull the bias of the tape in toward the chest seam.
            // Its outside edge must clear the pocket even at full travel.
            let bend=top/4
            let startTape=p.rows.count
            let teeth=taped && spec.zipRevision==3
            if teeth {
                toothedTape(p,x:x,bottom:bottom)
                // Opaque folded facing hides the unused centre teeth
                // behind the shirt, with a constant overlap at the slide.
                p.fill(coat,"\(x-22) \(opening-2) L \(x+15) \(opening-2) L \(x+13) \(top+5) L \(x-22) \(top+5)")
            }
            if taped {
                p.fill(edge,"-72 3 Q \(x-12) \(bend) \(x) \(top+8) Q \(x+13) \(bend) 85 4")
                p.fill(accentDark,"-62 6 Q \(x-7) \(bend) \(x) \(top-4) Q \(x+8) \(bend) 79 6")
                p.fill(accent,"-25 16 Q \(x-5) \(bend) \(x) \(top-8) Q \(x+5) \(bend+7) 72 22")
            } else {
                p.fill(edge,"-72 3 Q -33 \(top*2/3) \(x) \(top+8) Q 73 \(top*2/3) 85 4")
                p.fill(accentDark,"-62 6 Q -26 \(top*2/3) \(x) \(top-4) Q 70 \(top*2/3) 79 6")
                p.fill(accent,"-25 16 Q -4 \(top*2/3) \(x) \(top-8) L 72 22")
            }
            if g.closure == .zip {
                if (1...3).contains(spec.zipRevision ?? 0) {
                    // The live opening is drafted at both stops on the same
                    // chest. The shirt, tape, teeth and slider share one V.
                    let first=startTape
                    p.fill(deep,"-81 6 Q \(x-20) \(bend) \(x-9) \(top+10) L \(x) \(top+3) Q \(x-9) \(bend) -69 7")
                    p.fill(light,"87 8 Q \(x+21) \(bend) \(x+9) \(top+10) L \(x) \(top+3) Q \(x+10) \(bend) 79 5")
                    p.line(metal,-73,10,x-15,bend,x-4,top+4,4)
                    p.line(bronze,81,8,x+16,bend,x+4,top+3,4)
                    if !teeth {
                        let mid=(top+bottom)/2
                        p.fill(edge,"\(x-10) \(top) L \(x+10) \(top) Q \(x+6) \(mid) \(x+11) \(bottom) L \(x-9) \(bottom)")
                        p.fill(bronze,"\(x-4) \(top+3) L \(x+5) \(top+3) Q \(x+2) \(mid) \(x+6) \(bottom) L \(x-2) \(bottom)")
                        p.line(metal,x,top+4,x-3,mid,x+2,bottom,5)
                        p.line(trim,x-14,top+22,x-19,mid,x-12,bottom-14,4)
                    }
                    // The rim folds around a dark recessed slot. Keep the
                    // ring as part of the garment, under the pinching hand.
                    p.fill(edge,"\(x-13) \(top-3) L \(x+12) \(top-3) L \(x+8) \(top+23) L \(x-9) \(top+22)")
                    p.fill(metal,"\(x-9) \(top) L \(x+9) \(top) L \(x+6) \(top+18) L \(x-6) \(top+18)")
                    p.fill(bronze,"\(x-5) \(top+5) L \(x+5) \(top+5) L \(x+4) \(top+12) L \(x-5) \(top+12)")
                    p.fill(edge,"\(x-6) \(top+9) L \(x+7) \(top+11) L \(x-2) \(top+46) Q \(x-10) \(top+50) \(x-22) \(top+43)")
                    p.pullTab=p.rows.count
                    p.fill(metal,"\(x-4) \(top+11) L \(x+4) \(top+13) L \(x-4) \(top+43) Q \(x-11) \(top+46) \(x-18) \(top+41)")
                    p.fill(deep,"\(x-6) \(top+26) L \(x-3) \(top+27) L \(x-6) \(top+39) L \(x-12) \(top+38)")
                    p.accent(gold,x+2,top+13,x-2,top+27,x-5,top+36,4)
                    p.seam.fastener=first..<p.rows.count
                } else {
                    // A dark tape, a narrow line of teeth and a hinged pull.
                    p.fill(edge,"\(x-10) \(top-3) L \(x+10) \(top-3) Q \(x+6) 362 \(x+11) \(bottom) L \(x-9) \(bottom)")
                    p.line(metal,x,top,x-3,365,x+2,bottom,6)
                    p.line(trim,x-14,top+22,x-19,350,x-12,bottom-14,4)
                    p.fill(bronze,"\(x-8) \(top) L \(x+9) \(top) L \(x+6) \(top+19) L \(x-6) \(top+19)")
                    p.fill(metal,"\(x-5) \(top+6) L \(x+4) \(top+8) L \(x-3) \(top+41) L \(x-16) \(top+38)")
                    p.accent(gold,x+2,top+10,x-4,top+27,x-6,top+36,4)
                }
            } else {
                p.fill(shade,"\(x-8) \(top-5) L \(x+26) \(top-4) L \(x+23) \(bottom-5) L \(x-13) \(bottom)")
                p.line(edge,x-11,top,x-9,368,x-13,bottom,6)
                p.line(trim,x+16,top+11,x+14,346,x+15,bottom-7,5)
                let start=top+34
                let row=Array(stride(from:start,to:bottom-15,by:max(96,(bottom-start)/4)))
                // A high stand collar starts at the throat. Its chest
                // button is one row down, clear of both collar leaves.
                let upper=top<100 && row.count>3 ? 1 : 0
                let chosen:Int?
                switch g.button?.position {
                case .upper: chosen=upper
                case .middle: chosen=(upper+row.count-1)/2
                case .lower: chosen=row.count-1
                case nil: chosen=nil
                }
                // The lapel's return reaches 27 units below the
                // opening. Clear its point by the full radius (12)
                // plus 9 units of cloth, keeping the bottom stud and
                // the number of buttonholes unchanged.
                let inset=g.collar == .lapel && g.button != nil ? 27+12+9-34 : 0
                for (i,original) in row.enumerated() {
                    let y=original+inset*(row.count-1-i)/max(1,row.count-1)
                    if i==chosen,let design=g.button {
                        sewnButton(p,x+1,y,design)
                    } else { button(p,x+1,y,matte:g.matte) }
                }
            }
        }

        if g.matte && wear>3 {
            // Tension runs out from the placket across the ribs. Bleach
            // only the fold crests and the outside return of the facing.
            // The wear, breast pocket and pin belong to the cloth.
            // Register them to the cut neck, never the moving slider.
            let a=g.closure == .open ? (side ? -65 : -88) : x-(taped ? 46 : 17)
            let y=max(142,opening+18)
            p.fill(shade,"\(a) \(y) Q \(a-25) \(y+9) \(a-63) \(y-6) Q \(a-36) \(y+20) \(a) \(y+17)")
            p.accent(faded,a-57,y-9,a-29,y+8,a-5,y-4,7)
            p.fill(faded,"\(a-1) \(y+24) L \(a-4) \(y+49) L \(a-6) \(y+41) L \(a-10) \(y+62) L \(a-9) \(y+27)")
            let k=x+(g.closure == .open ? (side ? 47 : 69) : 19)
            let end=min(134,k+69)
            p.fill(faded,"\(k) 303 Q \(k+18) 295 \(end) 258 L \(end-12) 286 L \(end-4) 282 Q \(k+16) 310 \(k) 309")
            p.accent(scour,k,314,k+12,310,k+21,305,4)
        }

        // Keep a real breast pocket off the opening and the lapel.
        // A pinned emblem uses the same patch of cloth instead.
        let patch=g.fabric == .denim || g.fabric == .canvas
        let right=x-(g.closure == .open ? 123 : (taped ? 49 : 34))
        if spec.emblem != nil {
            badge(p,x-106,opening>180 ? 268 : 195)
        } else if patch && side && g.closure != .open {
            // Turn the pocket with the chest. Keep the shirt's light
            // and shadow on its face, with a short flap and stitched
            // return instead of covering the whole panel in flat dye.
            let y=max(145,opening+13),left=right-87
            p.fill(shade,"\(left) \(y) L \(right) \(y-7) L \(right-1) \(y+21) L \(left+43) \(y+36) L \(left) \(y+27)")
            p.fill(coat,"\(left) \(y-4) L \(right-3) \(y-10) L \(right-4) \(y+13) L \(left+43) \(y+27) L \(left) \(y+19)")
            p.line(trim,left,y-4,left+40,y-4,right-4,y-10,5)
            p.accent(light,right-6,y+26,right-3,y+60,right-8,y+82,4)
            p.accent(edge,left+9,y+81,left+33,y+106,right-8,y+82,5)
            p.dot(edge,left+44,y+14,6)
        } else if patch && right > -76 {
            let y=max(164,opening+19),left=max(-133,right-96),mid=(left+right)/2
            p.fill(edge,"\(left) \(y) L \(right) \(y+5) L \(right-2) \(y+92) L \(mid) \(y+112) L \(left+2) \(y+90)")
            p.fill(coat,"\(left+5) \(y+6) L \(right-5) \(y+9) L \(right-7) \(y+88) L \(mid) \(y+105) L \(left+6) \(y+87)")
            p.fill(shade,"\(left+4) \(y+12) L \(right-5) \(y+13) L \(right-6) \(y+34) L \(mid+8) \(y+54) L \(left+5) \(y+33)")
            p.fill(light,"\(left-2) \(y+1) L \(right+2) \(y+5) L \(right) \(y+26) L \(mid) \(y+42) L \(left) \(y+25)")
            p.line(trim,left+3,y+3,mid,y+8,right-3,y+7,4+wear/3)
            p.dot(bronze,mid,y+28,6)
            p.line(trim,mid,y+103,right-5,y+88,right-6,y+45,4)
        } else if g.closure != .open {
            p.line(edge,-111,243,-75,239,-22,218,10)
            p.line(trim,-105,247,-66,239,-25,226,6)
        }
    }

    func dress(_ p:FigurePanel,_ garment:DirectorFigure.Garment,
               _ style:DirectorFigure.Garment.Collar) -> DirectorFigure.CollarRig {
        let open=garment.closure == .open
        neckline(p,style,open:open)
        var rig=DirectorFigure.CollarRig()
        let start=p.rows.count
        if style == .hood,!back,start>=8 { rig.eyelets=[start-8,start-4] }
        guard let cloth=garment.neckwear else { return rig }
        // Paint over the original collar. Retain the opening, button
        // witness, and underpainting under both loose ends.
        let body=cloth.dye.uppercased()
        func mix(_ a:String,_ b:String,_ weight:Double) -> String {
            String(HexColor.mix("#"+a,"#"+b,weight).dropFirst())
        }
        let dark=mix(body,edge,0.71),fold=mix(body,"29162B",0.38)
        let light=mix(body,"FFF1C6",cloth.kind == .scarf ? 0.18 : 0.30)
        let glint=mix(light,"FFFBED",0.30)
        let x=frontSeam,u=x/2
        if back {
            if cloth.kind == .tie { return rig }
            let low=cloth.kind == .scarf ? 69 : 36
            p.fill(dark,"-87 -9 Q 4 6 86 -11 L 105 \(low-18) Q 15 \(low+25) -101 \(low-12)")
            p.fill(body,"-83 -4 Q 10 15 82 -6 L 96 \(low-22) Q -5 \(low+18) -94 \(low-18)")
            p.line(light,-83,1,-20,19,75,0,6)
            p.accent(fold,-87,10,-5,low-6,63,low-12,9)
            rig.accessory=start..<p.rows.count
            return rig
        }
        if cloth.kind == .scarf,cloth.knitRevision==1,garment.button==nil {
            // Wool turns over itself in two wide overlapping rolls.
            // Paint each hanging end as one cloth, fold and woven border,
            // then lock both upper seams behind the lower roll.
            let throat=u-24
            for long in [false,true] {
                if long { rig.secondEnd=p.rows.count }
                let cx=long ? throat-47 : throat+34
                let w=long ? 46 : 40,z=long ? 326 : 244
                let l=cx-w,r=cx+w,a=long ? -8 : 8
                let q=throat+(long ? -29 : 19)
                let fall=long ? 33 : -17
                let colour=long ? body : fold
                p.fill(dark,"\(q-37) 52 C \(l-16) 135 \(l+fall) \(z-83) \(l-5) \(z-9) Q \(cx+4) \(z+10) \(r+6) \(z-4) " +
                       "C \(r+12) \(z-72) \(r-fall) 136 \(q+42) 44")
                p.fill(colour,"\(q-33) 55 C \(l-9) 139 \(l+fall+5) \(z-78) \(l) \(z-13) Q \(cx-5) \(z+4) \(r) \(z-8) " +
                       "C \(r+5) \(z-72) \(r-fall-5) 136 \(q+36) 50")
                p.fill(long ? fold : dark,"\(q-29) 57 Q \(q-6) 99 \(cx+4) 128 C \(l+3) 177 \(cx+4) \(z-92) \(l+18) \(z-15) " +
                       "L \(l+1) \(z-13) C \(l+fall+6) \(z-79) \(l-9) 139 \(q-29) 57")
                p.fill(long ? light : body,"\(l+6) \(z-36) Q \(cx+a) \(z-21) \(r-3) \(z-32) L \(r-2) \(z-24) " +
                       "Q \(cx) \(z-10) \(l+5) \(z-29)")
            }
            rig.tails=start..<p.rows.count
            let w=116+max(-8,min(13,build/2))
            p.fill(dark,"-\(w) -19 Q -89 -40 -55 -26 Q -7 -12 \(w-13) -31 C \(w+9) -18 \(w+5) 21 \(w) 40 " +
                   "Q \(w-7) 79 \(throat+35) 99 C \(throat-23) 122 -\(w-3) 83 -\(w+3) 36 Q -\(w+12) -1 -\(w) -19")
            p.fill(fold,"-\(w-5) -15 Q -54 -1 \(w-6) -21 Q \(w+2) 16 \(w-9) 48 " +
                   "C \(throat+40) 114 \(throat-44) 110 -\(w-3) 42 Q -\(w+4) 4 -\(w-5) -15")
            p.fill(body,"-\(w-7) -14 Q -29 14 \(w-5) -22 Q \(w-23) 22 \(throat+28) 58 " +
                   "Q \(throat-48) 42 -\(w-4) 5")
            p.line(light,-w+12,-10,0,15,w-11,-17,7)
            p.accent(fold,-w+15,-4,throat,41,w-18,8,13)
            p.fill(body,"-\(w-5) 20 Q -40 69 \(throat+27) 62 Q \(w-39) 43 \(w-3) 5 " +
                   "Q \(w-19) 54 \(throat+61) 66 Q \(throat+21) 77 \(throat-7) 94 Q -91 76 -\(w-5) 20")
            p.accent(light,-w+8,31,throat,100,throat+60,60,9)
            p.accent(dark,throat+32,85,w-41,65,w-16,25,11)
            rig.accessory=start..<p.rows.count
            return rig
        }
        let wide=cloth.kind == .scarf
        let knot=wide ? u-39 : u
        let y=wide ? 67 : (cloth.kind == .tie ? 39 : 47)
        let last=garment.button == nil ? 420 : max(y+31,opening+5)
        let hand=cloth.kind == .tie ? 15 : (wide ? 27 : 19)
        if cloth.kind != .tie {
            let lift=wide ? -20 : -12,w=wide ? 95 : 80
            p.fill(dark,"-\(w) \(lift) Q -8 15 \(w) \(lift) L \(w+6) 31 Q 66 \(y+22) \(knot) \(y+14) " +
                   "Q -72 \(y+18) -\(w+7) 18")
            p.fill(fold,"-\(w-5) \(lift+6) Q -8 23 \(w-4) \(lift+7) L \(w) 28 Q 45 \(y+21) \(knot) \(y+6) Q -64 \(y+12) -\(w) 16")
            p.fill(body,"-\(w-5) \(lift+8) Q -3 27 \(w-5) \(lift+8) Q \(w-12) 21 \(knot+8) \(y) " +
                   "Q \(knot+32) \(y-25) \(knot-8) \(y-11) Q -61 28 -\(w-5) \(lift+8)")
            p.line(light,-w+9,lift+13,-19,27,w-8,lift+12,wide ? 8 : 5)
            p.accent(dark,knot+4,y-13,62,23,w-8,3,wide ? 11 : 6)
        }
        let first=p.rows.count
        // A tucked necktie disappears under the fastening. The knot
        // follows the throat, while the blade follows the shirt front.
        if cloth.kind == .tie {
            let end=min(last,open ? 345 : max(80,opening))
            let point=end-min(22,(end-y)/4)
            let at=x-(side && open ? 12 : 0),bend=(u+at)/2
            let reach=(y+end)/2
            p.fill(dark,"\(u-10) \(y+2) Q \(bend-16) \(reach) \(at-22) \(point) L \(at+2) \(end) " +
                   "L \(at+27) \(point-4) Q \(bend+11) \(reach) \(u+10) \(y+3)")
            p.fill(body,"\(u-7) \(y+8) Q \(bend-13) \(reach) \(at-17) \(point) L \(at+1) \(end-6) " +
                   "L \(at+20) \(point-3) Q \(bend+8) \(reach) \(u+7) \(y+9)")
            p.fill(fold,"\(u-7) \(y+8) L \(u+6) \(y+12) Q \(bend-6) \(reach) \(at+5) \(point) " +
                   "L \(at-17) \(point) Q \(bend-13) \(reach) \(u-7) \(y+8)")
            p.accent(light,u+7,y+14,bend+4,reach,at+14,point,5)
            if open { rig.tails=first..<p.rows.count }
        } else {
            // Two free ends cross beneath the knot. The near fold is
            // longer and catches the strongest grazing highlight.
            for side in [1,-1] {
                let long=side<0
                let length=wide ? (long ? 177 : 123) : (long ? 115 : 76)
                let lengthY=min(last-y,length)
                let b=knot+side*(wide ? 31 : (long ? 53 : 43))
                let z=y+lengthY,k=y+lengthY/2,w=wide ? 26 : 17
                let tip=b+side*w
                let angle=min(w,(lengthY-11)/3)
                p.fill(dark,"\(knot-9) \(y) Q \(b-w-5) \(k) \(b-w-5) \(z-angle) " +
                       "L \(tip) \(z+2) L \(b+w+4) \(z-angle-3) Q \(b+w+4) \(k+6) \(knot+12) \(y-4)")
                p.fill(long ? body : fold,"\(knot-6) \(y+2) Q \(b-w) \(k) \(b-w) \(z-angle-3) " +
                       "L \(tip-side*3) \(z-5) L \(b+w) \(z-angle-4) Q \(b+w) \(k) \(knot+8) \(y+2)")
                p.accent(long ? light : body,knot+side*6,y+7,b+side*6,k,b+side*(w-6),z-10,wide ? 11 : 7)
            }
            rig.tails=first..<p.rows.count
        }
        p.fill(dark,"\(knot-hand) \(y-17) Q \(knot-2) \(y-24) \(knot+hand) \(y-15) " +
               "L \(knot+hand-6) \(y+15) L \(knot-hand+5) \(y+18)")
        p.fill(body,"\(knot-hand+5) \(y-14) Q \(knot+5) \(y-19) \(knot+hand-4) \(y-12) " +
               "L \(knot+hand-9) \(y+10) Q \(knot) \(y+4) \(knot-hand+9) \(y+13)")
        p.line(glint,knot-hand+5,y-11,knot,y-18,knot+hand-5,y-11,4)
        p.accent(fold,knot-hand+6,y-9,knot,y-6,knot+hand-8,y+12,7)
        rig.accessory=start..<p.rows.count
        return rig
    }

    func neckline(_ p:FigurePanel,_ style:DirectorFigure.Garment.Collar,open:Bool) {
        let x=frontSeam,u=x/2
        let piping=wear>2 ? scour : light
        // Seat the top edge below the jaw. The lower edge is drawn
        // above the neck even when the head tilts independently.
        if back {
            if style == .hood {
                p.fill(edge,"-108 -14 Q 0 16 107 -13 C 159 102 101 212 3 254 Q -138 172 -108 -14")
                p.fill(shade,"-100 -9 Q 0 21 101 -7 C 144 103 78 211 2 246 Q -122 169 -100 -9")
                p.fill(coat,"-98 -6 Q 9 22 100 -6 Q 125 71 75 113 L 101 91 Q 79 178 4 225 Q -43 173 -62 110 L -19 147 Q -95 90 -98 -6")
                p.line(light,-93,2,-3,84,105,6,16)
                p.line(shade,3,61,18,155,1,232,6)
                p.line(piping,-67,106,-19,169,44,147,7)
            } else {
                let h=style == .stand ? 57 : style == .rib ? 34 : 78
                p.fill(edge,"-91 -11 Q 0 8 91 -11 L 110 \(h-21) Q 0 \(h+27) -109 \(h-19)")
                p.fill(coat,"-86 -5 Q 0 14 86 -5 L 102 \(h-25) Q 0 \(h+18) -100 \(h-24)")
                p.line(shade,-96,h-28,0,h+14,101,h-30,10)
                p.line(piping,-88,0,-14,17,83,1,5)
            }
            return
        }
        let top=opening
        switch style {
        case .spread,.lapel:
            let lapel=style == .lapel
            // Shirt ribbing and the cast shadow under the chin.
            p.fill(edge,"-73 -4 Q \(u) 23 72 -4 L 85 30 Q \(u+6) 88 -79 32")
            p.fill(accentDark,"-68 2 Q \(u+6) 30 69 1 L 72 28 Q \(u) 80 -70 26")
            p.line(accentLight,-62,11,u,42,69,8,6)
            // Both leaves spring from the neck. On a turn, the far
            // point shortens and the near roll shows its underside.
            for sign in [-1,1] {
                let far=side && sign>0
                let base=sign*72,wing=sign*(far ? 109 : 124)
                let tip=far ? 98 : sign*88
                let inner=u+sign*(far ? 9 : 18)
                let target=x+sign*(open ? (far ? 27 : 49) : 0)
                let turn=lapel ? 87 : (far ? 77 : 96)
                let dye=sign>0 ? light : coat
                let hem=sign>0 ? glint : piping
                if lapel {
                    let cut=sign*(far ? 94 : 101)
                    let peak=wing+sign*8
                    p.fill(shade,"\(base) 6 L \(peak) 79 L \(cut) 93 L \(peak) 108 Q \(wing) 147 \(target) \(top+27) L \(inner) 73")
                    p.fill(edge,"\(base) -8 L \(wing) 63 L \(cut) 78 L \(peak) 89 Q \(wing) 133 \(target) \(top+8) L \(inner) 78")
                    p.fill(dye,"\(base) 2 L \(wing-sign*7) 61 L \(cut-sign*11) 76 L \(peak-sign*6) 91 Q \(wing-sign*16) 135 \(target) \(top-9) L \(inner+sign*5) 75")
                    p.line(hem,peak-sign*6,91,wing-sign*24,146,target,top-7,5)
                } else {
                    p.fill(shade,"\(base) 0 L \(wing) 39 L \(tip+sign*4) \(turn+12) L \(inner-sign*5) 37 L \(target) \(top+5)")
                }
                let a=base-sign*8,b=wing-sign*7
                p.fill(edge,"\(base) -12 Q \(base+sign*37) 17 \(wing) 43 L \(tip) \(turn) Q \(inner) 50 \(inner) 36 Q \(base) 25 \(base) -12")
                p.fill(dye,"\(base+sign*3) -4 Q \(base+sign*25) 20 \(b) 42 L \(tip-sign*2) \(turn-10) Q \(inner+sign*12) 51 \(inner+sign*6) 39 Q \(a) 29 \(base+sign*3) -4")
                p.line(hem,base,1,base+sign*25,19,b,42,5+wear/3)
                p.accent(sign>0 ? coat : shade,inner+sign*8,39,tip-sign*21,53,tip,turn-6,7)
            }
        case .rib:
            // Flat rib-knit bomber collar. Both sides meet the slider
            // at the same position as the chest panel.
            let a=x-(open ? 48 : 7),b=x+(open ? (side ? 25 : 48) : 7)
            p.fill(edge,"-90 -6 Q \(u) 17 83 -7 L 102 31 Q \(u) 111 -108 32")
            p.fill(accentDark,"-84 -1 Q \(u) 21 79 -1 Q \(u) 68 -84 -1")
            p.fill(shade,"-87 -8 Q -65 20 \(a) 44 L \(a) 69 Q -87 57 -105 27")
            p.fill(coat,"82 -7 Q 70 26 \(b) 43 L \(b) 68 Q 89 58 100 25")
            p.line(piping,-85,-5,-63,23,a,46,6)
            p.line(glint,82,-3,77,26,b,44,5)
            for i in 1...5 {
                let k = -88+(a+88)*i/6
                let y=24+24*i/6
                p.accent(i%2==0 ? light : edge,k,y-8,k-3,y+4,k-9,y+13,4)
            }
            if !open { p.fill(edge,"\(a) 43 L \(b) 43 L \(x+7) 65 L \(x-7) 65") }
        case .stand where open:
            // An open band turns outwards on both sides. Leave a
            // continuous gap down the throat into the undershirt.
            let a=u-44,b=u+(side ? 29 : 44)
            p.fill(accentDark,"-80 -7 Q 0 17 77 -9 L 76 37 Q \(u) 73 -70 51")
            p.fill(accent,"-63 4 Q \(u) 24 66 3 L 61 34 Q \(u) 62 -53 36")
            p.line(accentLight,-63,5,u,28,65,4,6)
            p.fill(edge,"-91 -17 Q -57 0 \(a) 0 L \(a-12) 61 Q -76 53 -108 36")
            p.fill(coat,"-87 -10 Q -47 6 \(a-5) 5 L \(a-16) 53 Q -81 42 -101 32")
            p.fill(shade,"-103 30 Q -73 42 \(a-18) 33 L \(a-16) 54 Q -74 46 -103 30")
            p.line(piping,-86,-11,-62,1,a-5,4,5)
            p.fill(edge,"\(b) 0 L 90 -16 L 109 31 L \(b+10) 62")
            p.fill(light,"\(b+6) 3 L 86 -8 L 101 29 L \(b+14) 51")
            p.accent(glint,b+6,4,82,-5,87,-10,5)
        case .stand:
            p.fill(edge,"-90 -17 Q \(u) 1 87 -16 L 108 33 Q \(u) 88 -108 38")
            p.fill(shade,"-85 -11 Q \(u) 5 84 -10 L 100 31 Q \(u) 76 -101 36")
            let a=u-8,b=u+8
            p.fill(accentDark,"\(a) -4 L \(b) -6 L \(x) 53")
            p.fill(coat,"-86 -11 Q -29 0 \(a) -5 L \(x-10) 42 Q -66 42 -94 22")
            p.fill(light,"\(b) -6 L 84 -10 L 99 31 Q 87 47 \(x+8) 55")
            p.line(piping,-85,-9,-16,5,a,-3,6)
            p.line(glint,b,-2,68,-4,85,-9,4)
            if spec.garment?.matte == true && spec.garment?.closure == .buttons {
                // Cloth tab continuing from the placket without a
                // second rectangular metal clasp across the throat.
                p.fill(shade,"\(u-12) -7 Q \(u+7) -1 \(u+29) -8 L \(x+14) 48 Q \(x-12) 60 \(x-39) 51")
                p.line(edge,u-12,-5,u-13,29,x-39,51,4)
                p.accent(piping,u-10,-5,u+9,-2,u+27,-7,6)
                button(p,u+7,22,matte:true)
            } else {
                p.fill(edge,"\(u-39) 8 L \(u+29) 9 L \(u+36) 28 L \(u+22) 39 L \(u-34) 36")
                p.fill(coat,"\(u-36) 12 L \(u+25) 13 L \(u+30) 27 L \(u+19) 35 L \(u-35) 32")
                p.dot(bronze,u+12,24,9)
                p.dot(metal,u+12,22,6)
            }
        case .hood:
            p.fill(edge,"-106 -13 Q \(u) 14 101 -11 Q 127 9 137 63 Q 124 105 \(x) 144 Q -88 117 -149 49 Q -150 23 -106 -13")
            p.fill(accentDark,"-90 -7 Q \(u) 21 87 -5 Q 87 62 \(x-5) 114 Q -55 74 -90 -7")
            // Fold the hood lining away from the neck. A lit shirt
            // shows below the neckband, inside both rolled edges.
            p.fill(accent,"-67 14 Q \(u+4) 49 76 16 Q 72 68 \(x-6) 109 Q -41 73 -67 14")
            p.line(accentLight,-66,14,u+6,57,76,15,7)
            p.fill(accentDark,"-55 37 Q -15 80 \(x) 82 L \(x-8) 107 Q -38 72 -55 37")
            p.accent(accentDark,57,43,54,59,37,69,5)
            p.fill(coat,"-105 -8 Q -86 46 \(x-6) 125 Q -72 106 -143 50 Q -145 19 -105 -8")
            p.fill(light,"100 -6 Q 100 59 \(x) 127 Q 127 87 129 59 Q 124 15 100 -6")
            p.fill(shade,"-144 40 Q -95 70 -55 59 L -82 54 Q -12 93 \(x) 126 Q -98 103 -144 40")
            p.line(piping,-115,5,-56,71,x,117,9)
            p.line(glint,93,24,86,63,x+5,113,7)
            p.fill(shade,"113 19 Q 129 43 116 74 L 114 63 Q 112 71 89 85 Q 121 44 113 19")
            p.accent(light,-101,24,-90,56,-52,59,9)
            for s in [-1,1] {
                let a=x+s*(side && s>0 ? 28 : 49),b=a+s*9
                let end=s>0 ? 187 : 217
                p.dot(edge,a,98,10)
                p.line(edge,a,98,b,149,b,end,12)
                p.line(accentLight,a,98,b,149,b,end,7)
                p.fill(metal,"\(b-4) \(end-12) L \(b+4) \(end-10) L \(b+3) \(end+5) L \(b-4) \(end+5)")
            }
        }
    }

    // Keep the existing waist binding. A jacket gathers over a split
    // welt. A longer coat has two pocket mouths at the waist instead.
    func waistFinish(_ p:FigurePanel,_ g:DirectorFigure.Garment,w:Int) {
        let x=frontSeam,open=g.closure == .open && !back
        let trim=wear>3 ? scour : light
        if spec.cut == .flight {
            let a=x-(open ? (side ? 89 : 71) : 4),b=x+(open ? (side ? 49 : 70) : 4)
            p.fill(edge,"-\(w) -24 Q 0 -1 \(w) -25 L \(w-3) 22 Q 4 47 -\(w-1) 22")
            p.fill(shade,"-\(w-5) -17 Q 0 5 \(w-5) -18 L \(w-8) 16 Q 0 40 -\(w-7) 17")
            p.line(trim,-w+8,-15,-7,11,w-9,-15,5)
            if open {
                p.fill(accentDark,"\(a) -26 L \(b) -26 L \(b+1) 28 L \(a) 32")
                p.fill(accent,"\((a+b)/2-12) -32 L \(b-7) -29 L \(b-7) 23 L \((a+b)/2-24) 26")
            }
            if !back {
                p.fill(edge,"\(a-8) -18 L \(a+2) -15 L \(a+2) 33 L \(a-9) 24")
                p.fill(edge,"\(b-3) -16 L \(b+6) -17 L \(b+9) 27 L \(b-3) 33")
            }
            for i in 0..<4 {
                let k = -w+21+i*19
                p.accent(edge,k,-8+i*2,k-1,4,k+1,21+i,4)
            }
        } else if back {
            p.line(shade,-w+8,-12,0,26,w-8,-12,15)
            p.line(light,-w+11,-6,-8,32,w-11,-7,5)
        } else {
            for sign in [-1,1] {
                let outside=sign*(w-8)
                // Foreshorten the far pocket into the remaining panel.
                let gap=open ? (side && sign>0 ? 35 : 65) : 39
                let inner=sign>0 ? min(outside-30,x+gap) : max(outside+30,x-gap)
                let mid=(inner+outside)/2
                p.fill(edge,"\(outside) -12 L \(inner) 17 L \(inner-sign*4) 58 Q \(mid) 56 \(outside) 22")
                p.fill(shade,"\(outside-sign*4) -6 L \(inner+sign*3) 21 L \(inner) 52 Q \(mid) 48 \(outside-sign*3) 21")
                p.fill(coat,"\(outside-sign*2) -8 L \(inner+sign*3) 19 L \(inner) 41 Q \(mid) 38 \(outside-sign*3) 11")
                p.line(trim,outside-sign*3,-7,mid,7,inner+sign*4,18,4+wear/3)
            }
        }
    }
}
