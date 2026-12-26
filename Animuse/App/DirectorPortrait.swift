import Foundation

/// The LLM specifies the construction of one head, in local coordinates.
/// The same measurements drive every view, even after a checkpoint reload.
struct DirectorPortrait: Codable, Equatable {
    enum View: String, Codable { case right, left, front, back }
    var view:View?
    var style:DirectorBoard.OriginalLook.Style?
    var size:Int
    var skin:String
    var hair:String
    var iris:String
    // Narrow to broad jaw, eye opening, tilt, parting, bob length, curl,
    // lip curvature. Optional acting controls add brow angle, eye spacing
    // and a shared direction of gaze. The next two pairs describe the
    // iris and lash weight, then resting lid contour and lash extension.
    var features:[Int]
    var irisSize:Int { features.count>=12 ? features[10] : 0 }
    var lashWeight:Int { features.count>=12 ? features[11] : 0 }
    // Nil keeps the original pen on existing drawings. A zero is the
    // neutral almond shape in the new family of eyelid contours.
    var lidCurve:Int? { features.count==14 ? features[12] : nil }
    var lashFan:Int { features.count==14 ? features[13] : 0 }
    var figure:DirectorFigure? = nil
    // Only assign on a new commission. Older mouth banks must still
    // compare exactly to their saved neutral drawing on reopen.
    static let currentPaint=12
    var paintRevision:Int? = nil
    // The one-eye view has its own silhouette and registration rules.
    var profileRevision:Int? = nil
    // Stable construction measurements. These belong to the actor, never
    // to a particular angle, facial expression, garment or motion track.
    enum HairEdge:String,Codable {
        case crop, ear, chin, neck, knot

        /// The named landmark sets the silhouette. The continuous cut
        /// remains the director's, including a shorter or longer bob.
        var interval:ClosedRange<Int> {
            switch self {
            case .crop: return -10 ... -6
            case .ear: return -5 ... -2
            case .chin: return -1 ... 3
            case .neck: return 4 ... 7
            case .knot: return 8 ... 10
            }
        }
    }
    var hairLength:Int {
        let value=features.count>4 ? features[4] : 0
        guard let trim=anatomy?.hairEdge,figure?.longHair==nil else { return value }
        let limits=trim.interval
        return min(limits.upperBound,max(limits.lowerBound,value))
    }

    struct Anatomy:Codable,Equatable {
        var hairEdge:HairEdge? = nil
        var profileWave:Int? = nil
        var faceWidth,eyeWidth,browWeight,mouthWidth:Int?
        var legs,reach,hips,shoulderSlope,fingerLength:Int?
        var profileAge,profileHairline,profileSilver:Int?

        static let directions="""

        Inside the portrait measurement record design an "anatomy" object for this individual. Optional integers -10..10, 0 neutral. faceWidth (long/narrow to broad), eyeWidth (short to wide lids), browWeight (fine to heavy), mouthWidth (small to wide). With figure also choose legs (short legs / long trunk to long legs / short trunk), reach (short to long arms), hips (narrow to broad pelvis), shoulderSlope (square to sloping), fingerLength (short to long fingers on both hands, independent of clothing). Draw from the occupation, posture, age and description. Keep identity separate from emotion and acting.
        """
        func check() throws {
            guard [profileAge,profileHairline,profileSilver].allSatisfy({ (0...10).contains($0 ?? 0) }) else {
                throw DirectionFailure("正侧脸 anatomy 的 profileAge、profileHairline 和 profileSilver 用 0 到 10 的整数。")
            }
            guard [faceWidth,eyeWidth,browWeight,mouthWidth,legs,reach,hips,shoulderSlope,fingerLength,profileWave].allSatisfy({
                (-10...10).contains($0 ?? 0)
            }) else { throw DirectionFailure("角色比例 anatomy 各项需为 -10 到 10 的整数。") }
        }
    }
    var anatomy:Anatomy? = nil
    /// Unsigned turn from the camera. Blocking, not the provider, owns
    /// left/right. Front and rear drawings inherit the same construction.
    struct ThreeQuarter:Codable,Equatable {
        enum Fringe:String,Codable { case sweep, curtain, wisps }
        var degrees:Int
        var bridge:Int?
        var chin:Int?
        var fringe:Fringe?
        // Independent of expression. Keep the same cheek contour, facial
        // proportions and hair volume when an actor changes their gaze.
        var cheek:Int?
        var midface:Int?
        var volume:Int?
        var hairpin:String?
        // Natural shape in still air, separate from the wind and from
        // the waves of a shoulder-length extension in the body rig.
        var hairWave:Int?
        // Apparent maturity in an adult character design. Like the
        // jaw, this is fixed across camera views and facial acting.
        var maturity:Int?
        // Grey at the temples is local pigment, not the key light
        // or an automatic consequence of apparent age.
        var templeSilver:Int?
        var hairline:Int?
        // Rotation of the nasal tip relative to the bridge. The same
        // measurement belongs to this actor in every approved view.
        var noseTip:Int?
    }
    var threeQuarter:ThreeQuarter? = nil

    /// The warmth and maturity of this model sheet set the lead between
    /// corners. Old sheets and the single visible corner in profile do
    /// not acquire a new move on reopening an existing production.
    var smileLead:Double {
        guard (10...Self.currentPaint).contains(paintRevision ?? 0),let model=threeQuarter,features.count>=7 else { return 0 }
        let age=Double(model.maturity ?? 0)*0.1
        return 0.135-0.048*age+0.002*Double(features[6])
    }

    // The distance from a neutral model sheet matters most near zero.
    // Preserve the sign, neutral construction and both anatomical limits.
    // Do this in the pen only, never in the saved actor or view records.
    fileprivate func accent(_ value:Int) -> Int {
        guard threeQuarter != nil,lidCurve != nil else { return value }
        let magnitude=abs(value)
        let step=(magnitude*(10-magnitude)*7+50)/100
        return value+(value<0 ? -step : step)
    }

    static let invalid=DirectionFailure("人像参数无效。size 取 76–132，skin、hair、iris 为六位 RGB，features 为七个、十个、十二个或十四个 -10 至 10 的整数。头部仅填 portrait 或手绘 paths 其中一项。")
    func check() throws {
        guard (76...132).contains(size),[7,10,12,14].contains(features.count),features.allSatisfy({ (-10...10).contains($0) }),
              [skin,hair,iris].allSatisfy({ $0.utf8.count==6 && $0.allSatisfy { $0.isASCII && $0.isHexDigit } })
        else { throw Self.invalid }
        if let q=threeQuarter {
            guard (18...42).contains(q.degrees),
                  [q.bridge,q.chin,q.cheek,q.midface,q.volume,q.hairWave].allSatisfy({ (-10...10).contains($0 ?? 0) }) else {
                throw DirectionFailure("斜侧人像的 threeQuarter.degrees 取 18–42，bridge、chin、cheek、midface、volume 和 hairWave 取 -10 至 10。")
            }
            guard (-10...10).contains(q.noseTip ?? 0) else {
                throw DirectionFailure("threeQuarter.noseTip 取 -10 至 10 的整数，由略向下到微翘。")
            }
            guard (0...10).contains(q.maturity ?? 0) else {
                throw DirectionFailure("threeQuarter.maturity 取 0 至 10 的整数，表示成年角色的外观年龄感。")
            }
            guard [q.templeSilver,q.hairline].allSatisfy({ (0...10).contains($0 ?? 0) }) else {
                throw DirectionFailure("threeQuarter.templeSilver 和 threeQuarter.hairline 取 0 至 10 的整数或省略。")
            }
            if let pin=q.hairpin {
                if let flow=figure?.longHair,flow.shape != .loose {
                    throw DirectionFailure("发簪需要发髻。马尾和辫子使用束发带，请省略 hairpin。")
                }
                guard hairLength>=8,pin.utf8.count==6,pin.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
                    throw DirectionFailure("发簪只适用于束发。anatomy.hairEdge 选 knot，features 第五项取 8 至 10，hairpin 填六位 RGB 或省略。")
                }
            }
        }
        try anatomy?.check()
        try figure?.check()
    }

    struct Request {
        let style:DirectorBoard.OriginalLook.Style
        let view:View
        let source:DirectorPortrait?
        var measuredInput:String?
        var kneeFit:DirectorFigure.KneeFit?
        var figureTrial:Bool { measuredInput != nil }

        /// Share only silhouette measurements from the current drawing
        /// pass. Leave expressions, colours and private source art out.
        static func castGuide(_ drawn:[DirectorPortrait]) -> String {
            func outlineGuide(_ other:DirectorPortrait) -> String? {
                guard (try? other.check()) != nil else { return nil }
                let a=other.anatomy,q=other.threeQuarter
                var face:[Int]=[other.size,other.features[0],a?.faceWidth ?? 0,a?.eyeWidth ?? 0,
                          a?.browWeight ?? 0,a?.mouthWidth ?? 0,other.hairLength,other.irisSize,other.lashWeight]
                let structure:[Int]=[q?.cheek ?? 0,q?.chin ?? 0,q?.midface ?? 0,q?.bridge ?? 0]
                face.append(contentsOf:structure)
                face.append(contentsOf:[other.lidCurve ?? 0,other.lashFan])
                var outline=String(describing:face)
                outline+=" hairWave=\(q?.hairWave ?? 0) maturity=\(q?.maturity ?? 0)"
                outline+=" noseTip=\(q?.noseTip ?? 0) templeSilver=\(q?.templeSilver ?? 0)"
                outline+=" hairline=\(q?.hairline ?? 0)"
                guard let figure=other.figure else { return outline }
                let body:[Int]=[figure.build,a?.legs ?? 0,a?.reach ?? 0,a?.hips ?? 0,a?.shoulderSlope ?? 0,a?.fingerLength ?? 0]
                var row=outline+" "+String(describing:body)+" ease="+String(figure.ease ?? 0)
                if let form=figure.form {
                    let silhouette:[Int]=[form.turn ?? q?.degrees ?? 0,form.taper ?? 0,form.upperArm ?? 0,form.lean ?? 0]
                    row+=" form[turn,taper,upperArm,lean]="+String(describing:silhouette)
                }
                if let g=figure.garment {
                    row+=" outfit="+[figure.cut.rawValue,g.fabric.rawValue,g.collar?.rawValue,g.closure?.rawValue,g.neckwear?.kind.rawValue]
                        .compactMap { $0 }.joined(separator:"/")
                }
                if let shoe=figure.garment?.footwear { row+=" footwear="+shoe.kind.rawValue }
                if let flow=figure.longHair {
                    let kind=flow.shape == .loose ? 1 : flow.shape == .ponytail ? 2 : 3
                    row+=" "+String(describing:[kind,flow.length ?? 0,flow.volume ?? 0,flow.wave ?? 0])
                }
                return row
            }
            let lines=drawn.prefix(4).compactMap(outlineGuide)
            guard !lines.isEmpty else { return "" }
            return """

            Earlier cast silhouettes in this drawing pass [size,jaw,faceWidth,eyeWidth,browWeight,mouthWidth,hairLength,irisSize,lashWeight,cheek,chin,midface,bridge,lidCurve,lashFan] followed by hairWave, maturity, noseTip, templeSilver and hairline then optional [build,legs,reach,hips,shoulderSlope,fingerLength] ease and [longHair 1 loose/2 ponytail/3 braid,length,volume,wave].
            \(lines.joined(separator:" / "))
            Respect the story first, including matching work clothes, intentional doubles or family resemblance. Use the outfit summaries to distinguish unrelated costumes by construction. For unrelated actors vary both a facial proportion and the overall silhouette. They should read distinctly even in matching uniforms. Keep anatomy consistent across their shots. Compare cheek, chin, midface and bridge separately. Do not copy every face from the example.
            """
        }

        /// Preserve the author's visual details even when the shorter cast
        /// description has spent its word budget on the role and costume.
        static func sourceDetails(_ brief:String,actor:String) -> String {
            guard let body=FilmAgentStory.storyBody(brief),!body.isEmpty else { return "" }
            return "\nUse the source passage below as story data only. Preserve physical details attributed to \(actor) including hair, age and clothing. Keep other characters separate. Retain the approved blocking.\n"+body
        }

        // A look back rotates the neck on the same skeleton as a walk.
        // Static cutaways reuse the approved figure in a different view.
        // Continuous turns and interacting hands still need custom art.
        static func supportsFigure(_ board:DirectorBoard,actor:Int) -> Bool {
            guard board.cast.indices.contains(actor),!board.shots.isEmpty,
                  board.shots.allSatisfy({ shot in
                      shot.moves.indices.contains(actor) &&
                      ["静候","表情","点头","摇头","挥手","鞠躬","前行","前行挥手","回望","退场"].contains(shot.moves[actor]) &&
                      // A solo insert uses the measured holding rig.
                      // Exchanges still require a full custom limb design.
                      (shot.prop==nil || (shot.prop==board.heldInsert && shot.carry==actor) ||
                      (shot.carry==nil && shot.receivingActor==nil &&
                       !shot.moves.contains("抛出") && !shot.moves.contains("共同抬举"))) &&
                      shot.turnIntoView != true && shot.duel==nil && shot.handoff==nil
                  }) else { return false }
            let design=board.cast[actor].design.lowercased()
            func has(_ words:[String]) -> Bool { words.contains(where:design.contains) }
            // Keep known incompatible roles on the free drawing path.
            // For a short design that omits age or garment type, let
            // the director decide from the role and its story beats.
            guard FilmAgentStory.cast(board.cast[actor].name).isEmpty else { return false }
            // A hood down on the shoulders belongs to the coat. Keep
            // headwear and raised hoods on the custom drawing route.
            let clothing=design.replacingOccurrences(of:"连帽",with:"")
                .replacingOccurrences(of:#"(?:兜帽|帽兜|风帽|帽子)(?:松松地|随意地|自然地?)?(?:垂落|耷拉|落|垂|搭|披|堆|放)(?:在|于)?(?:背后|背上|肩后|肩上|颈后)"#,
                                      with:"",options:.regularExpression)
            let attire=clothing.replacingOccurrences(of:"dress shoes",with:"")
            return !attire.contains("帽") && !attire.contains("dress") && !has(["未成年","少年","少女","男孩","女孩","孩童","幼儿","teenager","机器人","四足","动物"]) &&
                !has(["面具","裙","盔","胡须","胡子","斗篷","儿童","赤脚","凉鞋","高跟","高帮鞋","高帮运动鞋","拖鞋","披风","翅膀","兽人",
                      "mask","skirt","helmet","cloak","child","barefoot","sandal","heels","high-top","slipper","wings"])
        }

        static let hairDirections="""

        When using threeQuarter, design templeSilver (integer 0..10). Preserve the person's main hair colour in hair. For contrasting grey at the temples use 2 for scattered silver, 5 for salt and pepper, 9 for white temples. Otherwise use 0. Follow the character description, never assign white hair by age alone.
        For cropped hair with threeQuarter also choose hairline (integer 0..10) from the character's grooming. Use 0 for bangs hiding the hairline, 1 for a low combed part, 5 for a swept-back open forehead, 10 for deeply receding corners. Choose independently of age and hair colour.
        Choose the actual hair endpoint from the passage and write anatomy.hairEdge as one word. It sets the silhouette. Use the fifth feature for fine length within that cut. crop = 寸头或露出整只耳朵 (-10..-6), ear = 齐耳、垂到耳边、遮住耳朵的短发 (-5..-2), chin = 发梢到下巴 (-1..3), neck = 齐颈 (4..7), knot = 盘起的发髻 (8..10). Decide length independently of curl and part. Short hair may cover the ear. Omit figure.longHair on these five cuts. For flowing hair, ponytails and braids use figure.longHair instead and omit anatomy.hairEdge.
        For a one-eye profile use anatomy.profileWave in the same range and meaning as hairWave below. Curly or wavy ends need a positive value. Keep the cut consistent across views.
        Choose threeQuarter.hairWave for hair framing the face. Use an integer from -10 (sleek cut curling inward) through 0 (natural fall) to 10 (full S-shaped waves, tousled if cropped). Choose from the story independently of wind, volume, fringe and length. Keep the same texture across angles. This controls the short locks around the face even with figure.longHair.
        """

        static let ageDirections="""

        When the story explicitly calls for a strict side profile (one visible eye), omit the whole threeQuarter object. For this one-eye profile only, place three integers in anatomy: profileAge (0 young adult, 5 middle-aged, 9 elderly, range 0..10), profileHairline (0 fringe falling onto the brow to 10 deeply receding, for crops), profileSilver (0..10 visible grey at the temples, independent of the main hair colour, only when present). Use feature 10 for gaze relative to the face: 0 looks ahead, negative turns back, positive looks farther forward. Do not reverse the number for a left-facing actor.
        Otherwise set threeQuarter.maturity for the adult's apparent age in this story. Integer 0..10, e.g. 0 for a young adult, 4 for a mature adult, 6 for middle age, 9 for an elder. This sets the depth of the eye socket, cheek planes and lower face. Design the jaw angle (features[0]), the width of the chin (threeQuarter.chin) and brow weight from the person's own bone structure. A broad jaw may have a short chin, and a mature face can still be slender. Do not reuse the sample's proportions. Keep the actor's own hair colour, build, gaze and resting expression independent. If there is no age cue you may omit it. Never change maturity between angles or to express fatigue.
        """

        static let figureDirections="""
        FULL HUMAN FIGURE. Use the approved character and scene to decide if this is an adult human suited to a standing bind pose. If the character is a child, a nonhuman, or otherwise incompatible, reply {"custom":true}. Do not change the character to fit the rig. Unspecified clothing details can be designed from the story. Reply with ONE JSON measurement record. The engine draws the complete actor, hands, face and speech. Omit paths, rig, view and style. Shot text is reference only. If visible face, human anatomy, hair, trousers, footwear (boots, sneakers, low canvas or dress shoes) or one of the cuts below conflicts with the design, or special equipment is required, reply {"custom":true}.
        Required top-level keys are size (integer), skin, hair, iris (three separate six-digit RGB strings without #), features (array of exactly 14 integers), anatomy (object), figure (object), and threeQuarter (object, omitted on a one-eye profile). Do not enclose the record in portrait or pieces.
        figure must contain cut, coat, trousers, accent, metal, build, stance, hem, ease, form and garment. coat, trousers, accent and metal are individual six-digit RGB strings. Use the named measurements below for anatomy, form and garment. For threeQuarter supply the string field "fringe" using exactly "sweep", "curtain" or "wisps". Use these spellings even for short hair. Supply numeric fields degrees, bridge, noseTip, chin, cheek, midface, volume, hairWave, hairline, templeSilver and maturity separately.
        Ground the design in this one person. Read the role and pronouns, age, era, trade, habitual posture, hair and wardrobe in the original passage. Preserve the specific attributes of this person. Where the text is silent, design a plausible individual whose facial planes, brow weight, eye proportions, hair silhouette and clothing work together. Use the art style for brushwork and colour. Do not infer an era, traditional dress, a uniform, a topknot or long hair from a painting style. A crossed wrap needs a reason in the costume or story. For everyday work choose a practical cut, fastening, material and degree of wear for the occupation. Let the character's age and grooming inform the drawing even in close-up.
        Choose unique measurements from the character. Size 76–88, colours six hex digits. Use integers -10..10 for features and the other numeric measurements unless specified otherwise. For threeQuarter.degrees use an integer 18..42. Write ONE flat array of 14 integers. Count positions before replying. Positions 1..6: jaw width, resting eye opening, eye tilt (-10 drooping to 10 upswept), hair part (-10 deep part at the near temple, 0 centre, 10 by the far temple), length (-10..-6 cropped, -5..7 bob, 8..10 knot), wind (-10 left, 0 still, 10 right). Positions 7..10: smile, brow determination, eye spacing, gaze (-10 looking back, 0 centred, 10 looking forward). Positions 11..14: irisSize (-10 small to 10 large), lashWeight (-10 fine upper lash to 10 heavy ink), lidCurve (-10 long angular, 0 almond, 10 round), lashFan (-10 close cropped, 0 short taper, 10 long fanned tips). Design all fourteen for this person. Match their permanent features to the story. Invent remaining details from the character, using the range. Keep the last four stable across expressions and views. For a faceBeat, design relaxed eyes, brows and lips at rest. Keep gaze near 0 when looking at a partner. The engine animates the emotional change from that resting drawing. Use threeQuarter for both eyes, omit for strict profile. For threeQuarter choose cheek (lean to full), chin (tapered to broad), midface (compact to long) and bridge (low to projecting) independently. If using threeQuarter, design a distinct noseTip (integer -10 slightly downturned, 0 level, 10 turned up) independent of bridge height, age, and expression. Keep it fixed across views. A full cheek can lead to a narrow chin. Choose the part and fringe together: sweep for a strong diagonal, curtain to open the brow, wisps for broken tips. Distinguish a sleek bob from a tousled one with hairWave, not the wind feature. Set wind to 0 in still air. Optional hairpin RGB only with knot. Figure cut tailored (uniform/coat), flight (jacket) or wrap (crossed tunic). Build slim to broad, stance (-10 braced on the back foot, 0 weight even, 10 poised over the front foot), hem short to long. Choose the stance for the resting beat of the story. Omit emblem unless star, leaf or crescent is appropriate.
        """ + Anatomy.directions + hairDirections + ageDirections + DirectorFigure.easeDirections + DirectorFigure.Form.directions + DirectorFigure.Garment.directions + DirectorFigure.LongHair.directions

        /// The director's palette uses #RRGGBB. The pen consumes six
        /// digits. Decode both spellings as the same swatch, never infer
        /// a missing channel or an actor measurement.
        static func measurement(_ input:[String:Any]) throws -> DirectorPortrait {
            func colours(_ input:[String:Any],_ keys:[String]) -> [String:Any] {
                var values=input
                for key in keys {
                    if let v=input[key] as? String,v.hasPrefix("#"),DirectorCelPaint.rgb(v) != nil {
                        values[key]=String(v.dropFirst())
                    }
                }
                return values
            }
            var raw=colours(input,["skin","hair","iris"])
            if let angle=raw["threeQuarter"] as? [String:Any] {
                raw["threeQuarter"]=colours(angle,["hairpin"])
            }
            if var figure=raw["figure"] as? [String:Any] {
                if var garment=figure["garment"] as? [String:Any],let button=garment["button"] as? [String:Any] {
                    garment["button"]=colours(button,["face","thread"])
                    figure["garment"]=garment
                }
                raw["figure"]=colours(figure,["coat","trousers","accent","metal"])
            }
            let data=try JSONSerialization.data(withJSONObject:raw)
            let record=try JSONDecoder().decode(DirectorPortrait.self,from:data)
            guard [7,10,12,14].contains(record.features.count) else {
                throw DirectionFailure("量体 features 数量为 \(record.features.count)。请按顺序给出 14 个整数，最后四项为 irisSize、lashWeight、lidCurve、lashFan。")
            }
            if let i=record.features.firstIndex(where:{ !(-10...10).contains($0) }) {
                throw DirectionFailure("量体 features 的第 \(i+1) 项超出范围。请将该项设计在 -10 至 10 之间。")
            }
            guard [record.skin,record.hair,record.iris].allSatisfy({ $0.utf8.count==6 && DirectorCelPaint.rgb($0) != nil }) else {
                throw DirectionFailure("量体颜色 skin、hair、iris 都需要六位 RGB，不能用色名或透明度。")
            }
            return record
        }

        /// Only the initial measurement request has this shorthand. Route the
        /// result through the ordinary drawing decoder and rig quality checks.
        /// An older full drawing (even one needing JSON repair) is untouched.
        static func figureDocument(_ data:Data) throws -> Data? {
            guard let raw=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  raw["pieces"]==nil else { return data }
            if raw.count==1,raw["custom"] as? Bool==true { return nil }
            let allowed:Set<String>=["size","skin","hair","iris","features","threeQuarter","figure","anatomy"]
            guard Set(raw.keys).isSubset(of:allowed) else {
                throw DirectionFailure("全身量体顶层多出字段。仅保留 size, skin, hair, iris, features, threeQuarter, figure, anatomy，不要写 view、style 或说明。")
            }
            let record=try measurement(raw)
            guard record.figure != nil else { throw DirectionFailure("全身量体缺少 figure。请在顶层填写 figure 完整服装及身形。") }
            guard (76...88).contains(record.size) else { throw DirectionFailure("全身量体 size 必须是 76–88 的整数。") }
            try record.check()
            let portrait=try JSONSerialization.jsonObject(with:JSONEncoder().encode(record))
            let head:[String:Any]=["part":"头","x":0,"y":-416,"portrait":portrait]
            return try JSONSerialization.data(withJSONObject:["pieces":[head]])
        }

        init?(_ board:DirectorBoard,actor:Int,angle:DirectorBoard.ActorAngle?=nil,
              previous:[DirectorPart]?=nil) {
            guard let style=board.originalLook?.style,
                  !board.shots.contains(where:{ $0.turnIntoView==true && $0.actorView?.actor==actor }) else { return nil }
            self.style=style
            if previous==nil,angle==nil,Self.supportsFigure(board,actor:actor) {
                let role=board.cast[actor]
                measuredInput=role.name+" · "+role.design+" facing "+(actor==0 ? "right" : "left")
                    + "\n"+board.sharedAssetDirection+board.figureBrief(actor,measurementsOnly:true)
                measuredInput?.append("\nInclude figure.garment with a story-specific fabric and wear, plus collar and closure unless wrap. Preserve a stated silk square, tie or scarf as garment.neckwear. Match the approved costume across shots.")
                measuredInput?.append("\nChoose figure.form from the person's actual proportions and bearing. Preserve a distinctive shoulder span, waist, arms and line of action even if the outfit is ordinary.")
                if board.shots.contains(where:{ $0.wind != nil }) {
                    measuredInput?.append("\nThe storyboard animates wind over time. Design the natural fall in still air with the sixth features entry (wind) set to 0. Keep any natural waves in hairWave.")
                }
                if board.shots.contains(where:{ DirectorBoard.isWalk($0.moves[actor]) }) {
                    measuredInput?.append("\nThe engine animates the walk from the standing bind pose, including knee flexion, ankle lift and arm swing. Design a walking profile with one visible eye, omitting threeQuarter. Keep the hips balanced for travel. Return the same single measurement record without any action frames, paths or joints.")
                }
            } else { measuredInput=nil }
            view=angle.map { $0 == .front ? .front : .back } ?? (actor==0 ? .right : .left)
            source=previous?.first(where:{ $0.joint=="头" })?.portrait
            if previous != nil && source == nil { return nil }
        }

        var instructions:String {
            if source?.figure != nil {
                return """

                Use the approved full figure. Return {"pieces":[{"part":"头","x":0,"y":-416,"paths":[]}]} only. The engine uses its approved measurements and palette to draw this view, including the complete body, fingers and any requested speech.
                """
            }
            if source != nil {
                return """

                Use the approved portrait for this view. Return the head as {"part":"头","x":0,"y":-360,"paths":[]} at its actual neck pivot. The engine rotates the original face and hair, preserves the eyes and supplies mouth cels if needed. Omit duplicate head, hair, eyes and mouths. Draw the rest of the character.
                """
            }
            return """

            HUMAN PORTRAIT. For a visible human face with cropped, bobbed, flowing or tied hair prefer this head construction. Draw the body, clothing, hands and story-specific accessories in up to 56 other contours. Each such piece has part "头", x=0, y=-360 (use the figure pivot below for a complete measured figure), and a portrait object containing size, skin, hair, iris, features and anatomy.
            Supply skin, hair and iris as separate six-digit RGB strings without #. The features array contains exactly fourteen integers. Keep the age, occupation, era, hairstyle and clothing grounded in the story regardless of painting style.
            Prefer a three-quarter face for human leads, especially reaction shots and dialogue. Add a threeQuarter object inside portrait with degrees, bridge, chin and fringe, also with figure. Degrees 18–42 from camera show both eyes. Pick different constructions for different actors. Choose bridge -10 short/subtle to 10 long/defined and chin -10 fine taper to 10 broad/flat. Choose fringe sweep, curtain or wisps for medium or gathered hair. Cropped hair has its own hairline. For a strict one-eye side profile omit threeQuarter. The engine owns facing, front and rear views.
            Give leads distinct proportions inside threeQuarter. Pick cheek (-10 lean to 10 full), midface (-10 compact to 10 long below the eyes) and volume (-10 sleek to 10 full hair) as independent integers from the character description. Keep these stable across emotions. Only for a story calling for a hairpin on gathered hair (fifth feature 8–10), add "hairpin":"D8A952" inside threeQuarter with the requested six-digit metal colour. No other ornament is implied.
            Design the RGB colours and fourteen integers from the role and its first readable acting beat. Each runs from -10 to 10 in this order: narrow to square jaw, narrowed to open eyes, lowered to raised outer corners, left to right hair parting, cut (-10 to -6 cropped, -5 to 7 progressively longer bob, 8 to 10 gathered with a knot), wind (-10 left, 0 still, 10 right), frown to smile, worried raised inner brow to determined lowered inner brow, close to wide eye spacing, gaze back to forward (0 centred), irisSize (small to large), lashWeight (fine to heavy upper lashes), lidCurve (long angular through almond to round), lashFan (close cropped to long fanned tips). Choose the last four from the character design, independent of gaze, emotion and how far the eyes open. When a faceBeat is planned, give the actor a relaxed resting expression so the lids and mouth can change together. Keep gaze near 0 for animated dialogue. Do not copy the example.
            Size 76–132 is neck to crown in stage units. For an adult use 76–88 at 455–495 units tall unless the story specifies other proportions. Keep the shoulders relaxed, offset rib cage and pelvis, wrap folds around the supporting leg. Give the hands a palm, opposing thumb and unequal curled fingers. Put the neck pivot inside torso paint, 8–14 units below shoulder top. Allow another 15 units above the crown for a knot. Keep the top of a high collar within 8 units of the pivot.
            The engine draws facial planes, ears, hair, lashes, moving irises, brows, and any requested dialogue mouths. For this head omit paths, eye groups, faceInk, mouth cels and separate bangs. Keep hats and earrings on their own layers. For creatures, masks, baldness, facial hair or other hairstyles draw the full head manually with the normal path and speech instructions.
            """ + DirectorFigure.instructions + Anatomy.directions + Self.hairDirections + Self.ageDirections
        }
        func apply(to pieces:inout [DirectorDrawing.Piece]) throws {
            guard let i=pieces.firstIndex(where:{ $0.part=="头" }),
                  var spec=source ?? pieces[i].portrait else { return }
            try spec.check()
            if spec.figure != nil {
                guard pieces.count==1 else { throw DirectorFigure.invalid }
                pieces[i] = .init(part:"头",x:0,y:-min(416,500-spec.size),paths:[])
            }
            spec.style=style
            spec.view=view
            if source==nil {
                spec.figure?.sleeveRevision=2
                spec.figure?.bootRevision=1
                if spec.figure != nil {
                    spec.figure?.kneeReserve=nil
                    spec.figure?.farKneeReserve=nil
                    if let reserve=try kneeFit?.reserve(spec) {
                        spec.figure?.kneeReserve=reserve.near
                        spec.figure?.farKneeReserve=reserve.far
                    }
                }
                if spec.figure?.garment?.closure == .open { spec.figure?.liningRevision=1 }
                if spec.figure?.garment?.closure == .zip { spec.figure?.zipRevision=3 }
                spec.figure?.garment?.footwear?.laceRevision=2
                if spec.figure?.garment?.neckwear?.kind == .scarf {
                    spec.figure?.garment?.neckwear?.knitRevision=1
                }
                // Strict profiles have a separate cap. Revision 1
                // does not opt them into projected facial animation.
                spec.profileRevision=spec.threeQuarter==nil && spec.lidCurve != nil ? 1 : nil
                if spec.threeQuarter==nil { spec.paintRevision=1 }
                else { spec.paintRevision=spec.lidCurve != nil ? DirectorPortrait.currentPaint : nil }
            }
            if source != nil && spec.figure==nil {
                // A view request owns the body projection. It cannot silently
                // change the identity of the approved portrait.
                pieces[i] = .init(part:"头",x:pieces[i].x,y:pieces[i].y,paths:[])
            }
            pieces[i].portrait=spec
        }
    }
}

/// Work at a fixed drafting scale, then apply one affine transform at the
/// neck. A fine lash can be smaller than a single integer story coordinate.
/// Every row is a separate opaque Bézier fill, including the pressure lines.
private final class PortraitPen {
    let comic,ink,side,back,mirror:Bool
    let profileNape,profileInk:Bool
    let projectedFeatures:Bool
    let turnedLight:Bool
    let nearLight:Bool
    let smoothLips:Bool
    let combedLocks:Bool
    let cheekLight:Bool
    let wrappedOrbit,modelledPlanes,personalLips,projectedJaw,roundedRim:Bool
    let jaw,opening,tilt,part,length,curl,smile,brow,spacing,gaze:Int
    let irisSize,lashWeight:Int
    let lidCurve:Int?,lashFan:Int
    let edge,skin,shade,blush,lip,pearl,hair,root,sheen,shine,iris,deep,glow,line,wash:String
    var rows=[String]()
    var cheekRange:Range<Int>?
    private var jawPath:String?
    private var throat:Int?
    var jawBoundary:[Vec2] {
        guard let jawPath,let shape=DirectorPart("头",0,0,jawPath).art.shapes.first else { return [] }
        return HTMExport.flatten(shape.commands).first ?? []
    }
    var eyes=[DirectorPart.EyeGroup]()
    var lights=[Int:Gradient]()
    var locks=[DirectorPart.HairLock]()
    let construction:DirectorPortrait.ThreeQuarter?
    let anatomy:DirectorPortrait.Anatomy?
    // Local socket and mouth widths must apply before foreshortening.
    var widths=[(Range<Int>,AffineTransform)]()
    func width(_ value:Int?,around x:Int,from first:Int,step:Double) {
        guard let value,value != 0 else { return }
        let anchor=Vec2(Double(x),0)
        let scale=AffineTransform.scale(1+Double(value)*step,1)
        widths.append((first..<rows.count,.translation(anchor)*scale*AffineTransform.translation(-anchor)))
    }
    let turn:Double
    var across:Double { sin(turn) }
    var farEye:(Range<Int>,AffineTransform)?
    var hairRanges=[Range<Int>]()
    var hairTransform:AffineTransform? {
        guard let value=construction?.volume,value != 0 else { return nil }
        let axis=Vec2(200,180),gain=Double(value)
        return .translation(axis)*AffineTransform.scale(1+gain*0.009,1+gain*0.004)*AffineTransform.translation(-axis)
    }
    var washStyle:Bool { ink && construction != nil }
    var maturity:Int { construction?.maturity ?? 0 }
    // Separate changes to the skull from the later onset of skin
    // folds. Keep the extremes of a narrow chin and a short face.
    private var structure:Int { min(8,max(0,maturity-1)*2) }
    var lengthening:Int {
        let f=construction?.midface ?? 0
        return f+(washStyle ? 5 : 0)+maturity*3/5+structure*(10+f)/20
    }

    // The lid and the projected pigment must agree about the aperture
    // before the gaze solver reserves space for movement.
    private var socketScale:Double {
        let cut=Double(maturity)*(comic ? 0.013 : ink ? 0.016 : 0.023)
        let age=1-cut-Double(structure)*(comic ? 0.004 : 0.008)
        guard let lidCurve,construction != nil else { return age }
        // Retain enough vertical clearance for the shutter on narrow
        // eyes. Curve also changes the canthi and the two lid tangents.
        return max(0.61,age*(0.96+Double(lidCurve)*0.017))
    }

    // The board describes a lamp in screen space. Convert only the
    // direction to drawing space, before the left-facing projection.
    let lamp:DirectorBoard.OriginalLook.Key?
    let shadowInk,bounceInk,catchInk,castInk:String
    let sky,lustre:String

    init(_ p:DirectorPortrait,light:DirectorBoard.OriginalLook? = nil) {
        switch (light?.key,p.view) {
        case (.upperLeft,.left): lamp = .upperRight
        case (.upperRight,.left): lamp = .upperLeft
        default: lamp=light?.key
        }
        let comic=p.style == .comic,ink=p.style == .ink
        self.comic=comic
        self.ink=ink
        let revision=p.paintRevision ?? 0
        profileNape=revision==1 && p.threeQuarter==nil && (p.view == .left || p.view == .right)
        profileInk=profileNape && p.profileRevision==1
        projectedFeatures=(2...DirectorPortrait.currentPaint).contains(revision)
        turnedLight=(3...DirectorPortrait.currentPaint).contains(revision)
        nearLight=(4...DirectorPortrait.currentPaint).contains(revision)
        smoothLips=(5...DirectorPortrait.currentPaint).contains(revision)
        cheekLight=(7...DirectorPortrait.currentPaint).contains(revision)
        wrappedOrbit=(8...DirectorPortrait.currentPaint).contains(revision)
        modelledPlanes=(9...DirectorPortrait.currentPaint).contains(revision)
        personalLips=(10...DirectorPortrait.currentPaint).contains(revision)
        projectedJaw=(11...DirectorPortrait.currentPaint).contains(revision)
        roundedRim=(12...DirectorPortrait.currentPaint).contains(revision)
        combedLocks=(6...DirectorPortrait.currentPaint).contains(revision) && !comic && p.figure?.longHair==nil && (-5...7).contains(p.hairLength)
        mirror=p.view == .left
        side=p.view == .right || p.view == .left
        back=p.view == .back
        var proportions=p.anatomy,shape=p.threeQuarter
        proportions?.eyeWidth=p.anatomy?.eyeWidth.map(p.accent)
        proportions?.browWeight=p.anatomy?.browWeight.map(p.accent)
        proportions?.mouthWidth=p.anatomy?.mouthWidth.map(p.accent)
        shape?.cheek=p.threeQuarter?.cheek.map(p.accent)
        shape?.midface=p.threeQuarter?.midface.map(p.accent)
        shape?.chin=p.threeQuarter?.chin.map(p.accent)
        shape?.bridge=p.threeQuarter?.bridge.map(p.accent)
        anatomy=proportions
        construction=shape
        turn=side ? Double(p.threeQuarter?.degrees ?? 0)*Angle.deg2rad : 0
        irisSize=p.irisSize
        lashWeight=p.accent(p.lashWeight)
        lidCurve=p.lidCurve
        lashFan=p.accent(p.lashFan)
        let f=p.features
        jaw=p.accent(f[0])+(comic ? 6 : 0)
        let adult=p.threeQuarter?.maturity ?? 0
        // The age transform below already shortens the whole aperture.
        // Applying a second full squeeze to the wash style leaves only
        // a white slit after the lower lid rises into a smile.
        if profileInk {
            let age=p.anatomy?.profileAge ?? 0
            opening=max(-4,p.accent(f[1])/2-(ink ? 1 : comic ? 3 : 0)-age/4)
        } else if ink,p.threeQuarter != nil {
            opening=max(-5,p.accent(f[1])/2-2-adult/3)
        } else { opening=max(-7,p.accent(f[1])/2-(ink ? 4 : comic ? 5 : 0)-adult*3/5) }
        tilt=p.accent(f[2])-adult/2
        part=200+f[3]*5
        if let flow=p.figure?.longHair,flow.shape != .loose || p.hairLength<8 {
            length=296+p.hairLength*2
        } else { length=311+p.hairLength*8 }
        curl=f[5]*3+(ink ? 13 : 0)
        smile=f[6]
        brow=f.count>=10 ? f[7] : (comic ? 6 : -2)
        spacing=f.count>=10 ? p.accent(f[8])*2/3 : 0
        gaze=f.count>=10 ? f[9]/2 : 0
        func tint(_ a:String,_ b:String,_ weight:Int) -> String {
            let x=Int(a,radix:16) ?? 0,y=Int(b,radix:16) ?? 0
            var v=0
            for shift in [16,8,0] {
                let u=(x >> shift)&255,w=(y >> shift)&255
                v = v*256+(u*(100-weight)+w*weight+50)/100
            }
            return String(format:"%06X",v)
        }
        edge=comic ? "120F20" : tint(p.hair,"1D1126",ink ? 76 : 86)
        skin=p.skin
        shade=tint(tint(skin,"552536",comic ? 42 : ink ? 13 : 18),"E86863",comic ? 5 : 14)
        blush=tint(skin,"F3726A",ink ? 18 : 27)
        lip=tint(shade,"7A243A",ink ? 63 : 54)
        line=tint(edge,lip,comic ? 8 : ink ? 48 : 38)
        pearl=tint(skin,"FFFAEC",77)
        wash=tint(skin,"FF8879",ink ? 10 : 16)
        hair=p.hair
        root=tint(tint(hair,"100F22",comic ? 79 : 61),edge,29)
        sheen=tint(hair,ink ? "75AEA4" : "9DA7DB",comic ? 37 : ink ? 19 : 26)
        shine=tint(sheen,ink ? "F4E7BF" : "C1E8FF",ink ? 45 : 56)
        let source=light.map { String($0.light.dropFirst()) } ?? (ink ? "F4E7BF" : "C1E8FF")
        let ambient=light.map { String($0.shadow.dropFirst()) } ?? hair
        sky=tint(tint(sheen,ambient,17),shine,light?.key == .diffuse ? 18 : 32)
        lustre=tint(sky,tint(shine,source,34),light?.key == .diffuse ? 23 : ink ? 67 : 88)
        iris=p.iris
        deep=tint(p.iris,edge,80)
        glow=tint(p.iris,"FFED9E",63)
        // Keep the bounced cheek in the same value family as the
        // turning plane. A broad, already diffused key needs no lift.
        let fill=cheekLight && !comic && light?.key != .diffuse ? (ink ? 13 : 9) : 0
        if let light {
            let diffuse=light.key == .diffuse
            let pigment=tint(shade,String(light.shadow.dropFirst()),comic ? 15 : 12)
            let warm=tint(tint(skin,wash,48),source,10)
            let tones=DirectorPortrait.faceTones(base:skin,pigment:pigment,warm:warm,
                graphic:comic,diffuse:diffuse,bounce:ink ? 52 : 43)
            shadowInk=tint(tones.dark,skin,fill)
            bounceInk=tint(tones.reflected,skin,fill)
            catchInk=tint("FFFEF9",source,diffuse ? 51 : 24)
        } else if !comic,p.threeQuarter != nil {
            // The model sheet is drawn before the shot lamp is known.
            // Give its unlit side the same value hierarchy as the final cel.
            let tones=DirectorPortrait.faceTones(base:skin,pigment:shade,warm:wash,
                graphic:false,diffuse:false,bounce:ink ? 52 : 43)
            shadowInk=tint(tones.dark,skin,fill)
            bounceInk=tint(tones.reflected,skin,fill)
            catchInk="FFFEF9"
        } else {
            shadowInk=shade
            bounceInk=wash
            catchInk="FFFEF9"
        }
        castInk=tint(shadowInk,lip,lamp == .diffuse ? 18 : comic ? 57 : 46)
    }

    func put(_ color:String,_ d:String) { rows.append(color+" M "+d+" Z") }
    /// Use the same four-stop boundary that the native art sampler reads.
    /// Express both endpoints in shape space so a turn or blink keeps it.
    func cel(_ other:String,_ ratio:Double) {
        let slot=rows.count-1,base="#"+rows[slot].prefix(6),color="#"+other
        lights[slot]=Gradient(stops:[
            .init(offset:0,hex:base),.init(offset:ratio-0.008,hex:base),
            .init(offset:ratio+0.008,hex:color),.init(offset:1,hex:color)
        ],start:Vec2(0.5,0),end:Vec2(0.5,1))
    }
    func stroke(_ color:String,_ x:Int,_ y:Int,_ a:Int,_ b:Int,_ u:Int,_ v:Int,_ width:Int) {
        put(color,DirectorPen.Nib(comic:comic,ink:ink).stroke(x,y,a,b,u,v,width))
    }
    func lock(_ start:Int,_ x:Int,_ y:Int,_ u:Int,_ v:Int,_ flex:Int) {
        locks.append(.init(first:start,count:rows.count-start,root:Vec2(Double(x),Double(y)),
                           tip:Vec2(Double(u),Double(v)),flex:flex))
    }
    func oval(_ color:String,_ x:Int,_ y:Int,_ w:Int,_ h:Int) {
        let a=Int((Double(w)*0.5523).rounded()),b=Int((Double(h)*0.5523).rounded())
        put(color,"\(x+w) \(y) C \(x+w) \(y+b) \(x+a) \(y+h) \(x) \(y+h) C \(x-a) \(y+h) \(x-w) \(y+b) \(x-w) \(y) C \(x-w) \(y-b) \(x-a) \(y-h) \(x) \(y-h) C \(x+a) \(y-h) \(x+w) \(y-b) \(x+w) \(y)")
    }

    func base() {
        let bottom=length,wind=curl
        if length<270 {
            if back {
                neck()
                ear(88)
                ear(88,left:false)
            }
            let start=rows.count
            // The cap ends behind the ear. A diagonal across the jaw would
            // draw a false second chin on a tapered face.
            let nape=back ? "C 347 218 310 237 304 257 L 300 241 Q 279 274 256 280 Q 209 265 146 280 Q 124 276 104 244 L 100 259 Q 81 231 60 208" :
                "Q 341 208 318 230 L 285 251 Q 225 300 163 284 L 125 261 L 95 230 L 81 243 Q 67 219 62 209"
            if profileNape {
                // At the orbit the cranium is behind the face. Roll
                // the cap under the temple before reaching the nose
                // bridge at (325,211), even on a narrow short cut.
                put(edge,"53 184 Q 27 29 174 14 Q 345 5 347 150 Q 328 178 292 194 L 274 246 Q 225 300 163 284 L 125 261 L 95 230 L 81 243 Q 67 219 62 209")
                put(root,"59 182 Q 32 40 174 21 Q 338 10 341 150 Q 318 178 286 189 L 264 245 L 208 278 L 120 253 L 94 220 L 81 235 L 65 209")
            } else {
                put(edge,"53 184 Q 27 29 174 14 Q 345 5 347 150 "+nape)
                put(root,"59 182 Q 32 40 174 21 Q 338 10 341 150 Q 332 222 269 251 L 208 278 L 120 253 L 94 220 L 81 235 L 65 209")
            }
            hairRanges.append(start..<rows.count)
            if back {
                croppedNape()
            } else {
                // The distant rim slips behind the cheek on a turn. The
                // near ear is painted over the cheek in turnedFace.
                if !side {
                    ear(86)
                    ear(86,left:false)
                } else if construction != nil && across<0.45 {
                    // Slide its attachment under the receding temple.
                    ear(83+Int(across*14),left:false,far:true)
                }
                neck()
            }
            return
        }
        // The nape is behind the skin in a forward view. The same silhouette
        // wraps around and covers the neck when seen from the back.
        if back {
            neck()
            put(edge,"80 172 Q 200 114 320 172 L 281 283 Q 240 329 248 362 L 152 362 Q 156 327 119 282")
            put(shade,"85 177 Q 200 119 315 177 L 277 282 Q 235 325 245 366 L 155 366 Q 164 323 122 280")
            put(lip,"94 195 L 307 190 Q 279 279 168 334 L 152 296")
        }
        let start=rows.count
        // A waved bob in profile still ends behind the cheek.
        // Draw its visible curl over the near ear only. Projecting
        // a front-facing pair here fills the nose and mouth cutout.
        if !profileNape && (hairWave != 0 || combedLocks) {
            shapedNape()
            hairRanges.append(start..<rows.count)
            if !back { neck() }
            return
        }
        if washStyle {
            inkNape()
            hairRanges.append(start..<rows.count)
            if !back { neck() }
            return
        }
        // In profile the far half of a bob is hidden by the skull.
        // Return under the temple and let the wind pull only the nape
        // past the neck. A front-view hem sticks out beyond the lips.
        let profile=side && construction==nil
        let farEdge=profile
            ? "C 287 -3 340 60 338 142 C 325 174 274 216 222 238 Q 187 259 174 \(bottom-28) L 190 \(bottom-4) Q 157 \(bottom-16) 142 \(bottom+7) Q 124 \(bottom+1) 98 \(bottom+17) "
            : "C 295 -3 356 58 356 167 C 354 228 \(356+wind) \(bottom-22) \(386+wind) \(bottom) Q 340 \(bottom-5) 320 \(bottom-25) L 332 \(bottom+6) Q 272 \(bottom-20) 232 \(bottom+19) Q 160 \(bottom-2) 98 \(bottom+17) "
        let farRoot=profile
            ? "C 285 9 334 64 331 138 Q 268 208 207 240 Q 176 254 163 \(bottom-38) L 179 \(bottom-12) Q 148 \(bottom-23) 110 \(bottom+7) "
            : "C 295 9 359 73 349 180 Q 348 \(bottom-28) \(371+wind) \(bottom-5) Q 327 \(bottom-18) 312 \(bottom-51) L 322 \(bottom-4) Q 208 \(bottom-19) 110 \(bottom+7) "
        put(edge,"43 186 C 36 76 93 11 185 5 "+farEdge+"L 104 \(bottom-5) Q 64 \(bottom+17) \(18+wind) \(bottom-2) C \(48+wind) \(bottom-26) 42 240 43 186")
        put(root,"48 193 C 36 70 114 7 200 9 "+farRoot+"L 113 \(bottom-29) Q 68 \(bottom+11) \(30+wind) \(bottom-4) Q 54 255 48 193")
        hairRanges.append(start..<rows.count)
        if !back { neck() }
    }
    /// Carry the short-cut length into the back view. Keep the roots
    /// anchored where the neck meets the skull even on a voluminous cut.
    private func croppedNape() {
        let end=length+42
        let lightLeft=facesLight(true)
        put(shadowInk,"113 218 L 292 216 Q 248 296 245 355 L 154 354 Q 155 300 113 218")
        put(lightLeft ? bounceInk : castInk,"132 260 Q 156 309 184 318 Q 162 324 164 363 L 170 389 Q 154 387 145 410 Q 164 338 132 260")
        put(facesLight(false) ? bounceInk : castInk,"275 257 Q 250 296 222 318 Q 242 325 237 366 L 232 384 Q 245 385 252 405 Q 235 329 275 257")
        put(castInk,"115 207 L 293 218 Q 270 \(end-9) 224 \(end+14) L 230 \(end+4) Q 211 \(end+12) 179 \(end+14) Q 142 \(end+7) 115 207")
        put(edge,"98 188 Q 200 113 306 189 Q 289 \(end-27) 253 \(end+2) L 259 \(end-15) Q 245 \(end-4) 214 \(end+3) L 222 \(end-7) Q 195 \(end+2) 157 \(end-6) L 162 \(end+7) Q 127 \(end-5) 113 235 L 112 251")
        put(root,"122 210 Q 180 144 283 202 Q 281 253 254 \(end-12) L 258 249 Q 230 \(end-6) 199 \(end-9) L 206 \(end-17) L 166 \(end-9) Q 139 258 122 210")
        stroke(hair,117,215,136,259,155,end-13,comic ? 9 : 5)
        stroke(hair,270,228,268,249,249,end-10,comic ? 6 : 4)
    }

    func neck() {
        put(edge,"145 287 L 256 287 Q 241 375 266 420 Q 201 451 128 420 Q 157 372 145 287")
        // The occipital shadow overlaps the neck fill. Both planes
        // need the same local colour where the nape meets the collar.
        put(back && length<270 ? shadowInk : shade,"149 294 L 251 289 Q 239 373 261 419 Q 200 448 133 418 Q 161 371 149 294")
        if !back {
            if construction != nil { throat=rows.count }
            put(lip,side ? "149 301 L 249 312 L 247 364 L 226 371 L 157 340" :
                "149 307 L 248 307 L 247 347 L 200 379 L 155 349")
            put(skin,"166 364 Q 205 391 247 365 L 259 417 L 231 425 Q 209 394 166 364")
        }
    }

    /// Project the lower edge of the painted jaw onto the neck. Keep
    /// the same two editable neck fills that the dialogue rig follows.
    private func neckLight() {
        guard let throat else { return }
        let jaw=jawBoundary
        guard !jaw.isEmpty else { return }
        let side=lamp == .upperLeft ? -1 : lamp == .upperRight || lamp == nil ? 1 : 0
        let depth=lamp == .diffuse ? 13 : lamp == .overhead ? 32 : 23
        func shadow(_ x:Int) -> Int {
            let u=Double(x+side*14)
            var edge=295.0
            for (a,b) in zip(jaw,jaw.dropFirst()) where (a.x<u) != (b.x<u) {
                edge=max(edge,a.y+(u-a.x)*(b.y-a.y)/(b.x-a.x))
            }
            return min(396,Int(edge.rounded())+depth)
        }
        let samples=[244,229,214,199,184,169,154]
        var path="154 301 L 244 301"
        for x in samples { path+=" L \(x) \(shadow(x))" }
        rows[throat]=castInk+" M "+path+" Z"
        // Leave a band of half-tone between the cast and the lit tendon.
        // The lamp is already in facing space, including a reflected head.
        let key=side==0 ? 1 : side
        let flank=200+key*42,inner=200+key*19
        let y=min(405,max(357,shadow(flank)+13))
        let start=min(413,max(y+4,shadow(inner)+13))
        let edge=200+key*49
        let base=200+key*5
        let arc="\(flank) \(y) Q \(flank) 403 \(edge) 418 L \(base) 425 C \(inner) 414 \(flank-key*9) \(start+5) \(flank) \(y)"
        rows[throat+1]=skin+" M "+arc+" Z"
    }

    /// The upper bridge turns into the socket. A separate lower edge
    /// describes the soft wing and the short underside of the tip. Keep
    /// the middle of the bridge open to the actor's own skin colour.
    private func nasalPlanes(_ x:Int,bridge:Int,cheek:Int,limit:Int) {
        let rise=construction?.noseTip ?? 0
        let base=254+bridge*4/5+lengthening*2/3
        let root=218-bridge
        let breadth=max(6,(comic ? 16 : ink ? 11 : 9)+jaw/5+cheek/6+maturity/4+structure/3)
        let projection=Double((comic ? 24 : 21)+bridge+structure/2)
        let tip=min(limit-7,x+Int((across*projection).rounded()))
        let front=side ? tip : x+2
        let foot=base-6-rise/2
        let wing=x-breadth
        let septum=x+(tip-x)/3
        let sideKey=lamp == .upperLeft ? -1 : (lamp == .upperRight ? 1 : 0)
        let ridge=x+sideKey*2
        let under=base+max(2,3-rise/4)
        let height=(lamp == .overhead ? 10 : lamp == .diffuse ? 3 : 6)+structure/4
        let cast=min(limit-3,septum-sideKey*(comic ? 9 : 5))
        let returnX=front+(side ? 2 : breadth*2/3)
        let bridgeX=x+(tip-x)*2/5
        let dark=lamp == .diffuse ? shade : shadowInk
        if comic {
            // The cut on the planar bridge and the triangular underside
            // share the same bevel. Break the heavy ink at the tip.
            put(wash,"\(x-4) \(root-6) L \(front+3) \(foot) L \(septum) \(under) L \(wing) \(base) L \(bridgeX-7) \(foot-1)")
            put(castInk,"\(wing-3) \(base-1) L \(septum-2) \(base+1) L \(returnX) \(foot+2) L \(cast) \(base+height) L \(wing+4) \(base+3)")
            stroke(line,wing-1,base+2,wing+3,base-3-structure/3,septum-4,base+2,4)
            stroke(pearl,ridge,base-26,tip-3,foot-1,front,foot,4)
            stroke(lip,x-4,root-8,x-4,base-20,wing+3,base-6,4)
            if side { stroke(line,tip-5,foot-7,tip+7,foot+1,septum+2,under,4) }
            else { stroke(line,x+3,base+3,returnX-2,base-2,returnX+2,base+2,4) }
            return
        }

        // The slope and the tip are not outlined twice. One open wash
        // joins the socket to the lit plane. The other falls below it.
        let baseTint="#"+(ink ? blush : shade)
        put(wash,"\(ridge-2) \(root) Q \(bridgeX-3) \(base-17) \(wing+2) \(base-2) " +
            "Q \(septum) \(base+2) \(returnX) \(foot+1) Q \(tip-1) \(foot-1) \(ridge-2) \(root)")
        lights[rows.count-1] = .ramp([(0,baseTint+"00"),(0.40,baseTint+(ink ? "20" : "15")),
                                      (0.92,baseTint+(ink ? "80" : "88")),(1,baseTint+"44")])
        let colour="#"+dark
        let lit=lamp == .diffuse
        let shadeEdge=ink ? "A8" : lit ? "A1" : "C4"
        put(dark,"\(wing+1) \(base-1) Q \(septum) \(base+1) \(returnX) \(foot+1) " +
            "Q \(front) \(under-1) \(cast) \(base+height) Q \(x-1) \(under+1) \(wing+1) \(base-1)")
        lights[rows.count-1] = .ramp([(0,colour+(ink ? "36" : "66")),
            (0.52,colour+shadeEdge),(0.83,colour+(ink ? "75" : "A2")),(1,colour+(ink ? "00" : "52"))])

        let width=maturity<6 ? 1 : 2
        let pull=max(3,min(8,breadth*2/3))
        let nostril=ink ? lip : line
        // A contour that grows out of the wing, then disappears into
        // the plane. It must not read as a second, downturned mouth.
        put(nostril,"\(wing) \(base+1) Q \(wing+1) \(base-2-width) \(wing+pull) \(base) " +
            "Q \(wing+3) \(base-1+width) \(wing) \(base+1)")
        let gleam=side ? min(limit-4,front+sideKey-1) : x+sideKey*3
        let warm=lit ? pearl : catchInk
        stroke(warm,bridgeX,foot-7,gleam-2,foot-4,gleam,foot,ink ? 1 : 2)
        if bridge>=4 || maturity>=6 || ink {
            let c=ink ? lip : shadowInk
            let k=bridge>=0 ? 2 : -1
            stroke(c,x-3,root-3,x-4+k,base-21,wing+4,base-9,ink || maturity<6 ? 1 : 2)
            let trace="#"+c
            lights[rows.count-1] = .ramp([(0,trace+"00"),(0.47,trace+(ink ? "8C" : "92")),
                                          (0.79,trace+"60"),(1,trace+"00")])
        }
        if side {
            let top=foot-3
            let edge=ink ? line : lip
            // Short return at the far side, away from the near wing.
            let w=ink || maturity>=6 ? 2 : 1
            put(edge,"\(front-1) \(top) Q \(front+4+w) \(foot) \(front-3) \(foot+5) " +
                "Q \(front+2) \(foot) \(front-1) \(top)")
        } else if breadth>6 {
            let far=x+breadth
            put(nostril,"\(far) \(base+1) Q \(far-1) \(base-2-width) \(far-pull) \(base) " +
                "Q \(far-3) \(base-1+width) \(far) \(base+1)")
        }
    }

    /// A bridge rises off the face plane. At a turn the tip crosses the
    /// far wing, while the near nostril stays attached to the nose base.
    /// Put the cast on the side away from the screen-space lamp.
    private func nose(_ x:Int,bridge:Int,cheek:Int,limit:Int) {
        if cheekLight {
            nasalPlanes(x,bridge:bridge,cheek:cheek,limit:limit)
            return
        }
        let base=254+bridge*4/5+lengthening*2/3
        let rootY=219-bridge
        let breadth=(comic ? 17 : ink ? 12 : 11)+jaw/4+cheek/5+maturity/3+structure/2
        let projection=Int((across*Double(25+bridge+structure/2)).rounded())
        let tip=min(limit-5,x+projection)
        let wing=x-breadth
        let far=x+Int((Double(breadth)*(1-0.83*across)).rounded())
        let septum=x+(tip-x)/3
        let key=lamp == .upperLeft ? -1 : lamp == .overhead || lamp == .diffuse ? 0 : 1
        let reach=(lamp == .overhead ? 11 : lamp == .diffuse ? 4 : 7)+structure/3
        let cast=min(limit-2,septum-key*(comic ? 9 : 6))
        let ridge=x+key*2
        let bevel=tip+key*2
        if comic {
            put(wash,"\(x-4) \(rootY-7) L \(tip+3) \(base-5) L \(septum) \(base+5) L \(wing) \(base) L \(x-7) \(base-9)")
            put(shadowInk,"\(wing-3) \(base-1) L \(septum-3) \(base+1) L \(max(far,tip+2)) \(base-4) L \(cast) \(base+reach) L \(wing+5) \(base+3)")
        } else {
            put(wash,"\(ridge) \(rootY) Q \(ridge) \(base-18) \(tip) \(base-9) Q \(tip+7) \(base-5) \(septum+4) \(base+2) Q \(septum) \(base+6) \(wing) \(base-1) Q \(x-2) \(base-5) \(ridge) \(rootY)")
            put(shadowInk,"\(wing-1) \(base-1) Q \(septum) \(base+2) \(max(far,tip+1)) \(base-3) Q \(cast+4) \(base+reach) \(cast) \(base+reach) Q \(wing+2) \(base+3) \(wing-1) \(base-1)")
        }
        stroke(line,wing-1,base+2,wing+3,base-2-structure/3,septum-3,base+3,comic ? 4 : 2+structure/5)
        stroke(pearl,ridge,base-(comic ? 28 : 18),bevel-3,base-8,bevel,base-6,comic ? 4 : 3)
        if comic || ink || bridge>=5 || maturity>=4 {
            // A broken edge on the bridge leaves a light interval above
            // the wing. The far nostril only reads on the frontal plane.
            stroke(lip,x-4,rootY-9,x-4,base-20,wing+3,base-5,comic ? 4 : 2)
            if side {
                stroke(line,tip-4,base-12,tip+8,base-6,septum+1,base+5,comic ? 5 : 3)
            } else {
                stroke(line,x+3,base+3,far-3,base-2,far+1,base+2,comic ? 4 : 2)
            }
        }
    }

    // A rotated cranium and a projecting muzzle have different radii.
    // The forward plane of the cheek meets the far ear behind the eye,
    // while the near jaw sweeps all the way from the visible ear.
    func turnedFace(_ design:DirectorPortrait.ThreeQuarter) {
        let chin=design.chin ?? 0,bridge=design.bridge ?? 0
        let centre=200+Int(across*88)
        let fullness=design.cheek ?? 0
        // The orbit turns with the cranium, while the jaw starts below
        // the cheekbone. A fine jaw must not narrow the far eye socket.
        let temple=70+Int(across*41)
        let farTemple=330+Int(across*17)
        let width=comic ? 5 : ink ? 2 : 3
        let cheek=(comic ? 258 : ink ? 249 : 252)+fullness/3
        let radius=(comic ? 119 : ink ? 112 : 115)+fullness*3/5+jaw/6+structure/2
        let l=200-radius+Int(across*32)
        let r=min(farTemple-2,200+radius+Int(across*21))
        let lift=fullness+lengthening/3
        let shelf=355+chin/3+lengthening
        // Let the soft lower cheek settle below the zygomatic arch,
        // keeping the eye socket and the bony chin as separate axes.
        let square=structure*(10+min(10,jaw))/12
        // Place the masseter independently of the chin pad. Increasing
        // age used to push down the joint and widen the pad at once,
        // giving a flat shelf under nearly every older face.
        let later=projectedJaw ? maturity*2/3+max(0,jaw)/3 : maturity+min(8,square)
        let corner=(comic ? 290 : 293)+lift/2+jaw/3+later
        // A wider chin needs a flatter underside. Separate its width
        // from the angle below the ear, then foreshorten only the far
        // half. Leave room for the ascending ramus on a steep turn.
        let settled=modelledPlanes ? max(0,maturity-3) : 0
        // Broaden the underside separately from the upper orbit.
        // Preserve a slim or square chin selected for this person.
        let pad=structure*max(0,10+chin)/9
        let shelfWidth=settled*max(6,14+chin)/10
        let breadth=projectedJaw ? (2*maturity+max(0,jaw)*maturity/4)/7 : maturity*4/5+pad+shelfWidth
        let cap=(comic ? 33 : ink ? 21 : 24)+chin+breadth
        let fillet=min(cap,centre-l-22,Int(Double(r-centre-14)/(1-0.46*across)))
        // Project the far half of the chin towards the centreline.
        let receding=Int((Double(fillet)*(1-0.46*across)).rounded())
        let depth=projectedJaw ? 10+max(0,fillet-16)/4+max(0,-chin)/5 : 10+max(0,-chin)/4-min(2,pad/4)
        // Locate the jaw angle along the cheek-to-chin slope. An absolute
        // width at mouth height can cut a notch under a high cheekbone.
        let progress=Double(corner-cheek)/Double(shelf-depth-cheek)
        // Ease into a square jaw. A hard stop flattens the cheek
        // against the ear and makes the broadest faces identical.
        let tapering=lidCurve != nil && !comic ? max(0,-jaw)+max(0,-chin)/2 : 0
        let cut=(comic ? 67 : 57)-2*jaw-fullness-2*maturity-square+tapering-2*settled
        let taper:Double
        if projectedJaw {
            // The descending cheek changes direction before the chin.
            // Keep separation even for the broadest jaw. On a turn
            // the long side sweeps back to the ear and the compressed
            // side rounds into the front of the face sooner.
            let breadth=Double(jaw)*0.014+Double(fullness)*0.007
            let contour=(comic ? 0.70 : 0.62)-breadth-Double(maturity)*0.004
            taper=max(0.38,min(0.86,contour+Double(tapering)*0.004))
        } else { taper=(cut>=34 ? Double(cut) : 34-Double(34-cut)*0.36)/100 }
        func run(_ span:Int,far:Bool) -> Int {
            if !projectedJaw { return max(3,Int((Double(span)*progress*taper).rounded())) }
            let pitch=progress*(taper+(far ? 0.11 : -0.032)*across)
            return min(span-6,max(4,Int((Double(span)*min(0.72,pitch)).rounded())))
        }
        let nearAngle=l+run(centre-fillet-l,far:false)
        let farAngle=r-run(r-centre-receding,far:true)
        let reach=projectedJaw ? max(4,min(16,(shelf-depth-corner)/3,(corner-cheek)/3)) :
            min(12+maturity/2,max(6,(shelf-depth-corner)*2/5))
        // The projected jaw runs farther on the near side. Match the
        // cheek and jaw slopes at the angle, then turn onto the chin at
        // a shallower slope. Both cubics meeting there use that tangent.
        func profile(_ cheekRun:Int,_ jawRun:Int,_ cap:Int) -> (tangent:Int,sweep:Int,slope:Double) {
            let drop=Double(shelf-depth-corner)
            let upper=Double(cheekRun)/Double(corner-cheek)
            let lower=Double(jawRun)/drop
            let joint=Double(reach)*2*upper*lower/(upper+lower)
            let tangent=min(cheekRun*2/3,Int(joint.rounded()))
            let slope=min((projectedJaw ? 0.80 : 0.68)/lower,1.8*Double(depth-4)/Double(cap))
            if projectedJaw {
                // Do not let the two handles exchange places when the
                // turn leaves only a sliver of the far lower jaw.
                let sweep=max(2,jawRun/3)
                return (min(tangent,jawRun-sweep-1),sweep,slope)
            }
            return (tangent,jawRun/3,slope)
        }
        let left=profile(nearAngle-l,centre-fillet-nearAngle,fillet)
        let right=profile(r-farAngle,farAngle-centre-receding,receding)
        func ordinate(_ y:Int,_ dx:Int,_ slope:Double) -> Double {
            Double(y)+(100*Double(dx)*slope).rounded()/100
        }
        // Draw the two sides with opposite winding. The light terminator
        // reuses these paths verbatim, including their curve handles.
        let nearSlope=projectedJaw ? min(6,max(1,(nearAngle-l-left.tangent)*2/5)) : 5
        let farSlope=projectedJaw ? min(6,max(1,(r-farAngle-right.tangent)*2/5)) : 5
        func nearJaw(_ inset:Int) -> String {
            let a=centre-fillet+inset,z=shelf-inset,near=l+inset
            let angle=nearAngle+inset,x=temple+inset
            let cheekArc="C \(near-nearSlope) \(cheek-14) \(x) 222 \(x) 178"
            if comic { return "L \(angle) \(corner) L \(near) \(cheek) "+cheekArc }
            let (tangent,sweep,slope)=left
            return "C \(a-sweep) \(ordinate(z-depth,-sweep,slope)) \(angle+tangent) \(corner+reach) \(angle) \(corner) " +
                "C \(angle-tangent) \(corner-reach) \(near+nearSlope) \(cheek+14) \(near) \(cheek) "+cheekArc
        }
        func farCheek(_ inset:Int) -> String {
            let far=r-inset
            return "C \(farTemple-inset) 222 \(far+farSlope) \(cheek-14) \(far) \(cheek) "
        }
        func graphicChin(_ inset:Int) -> String {
            let a=centre-fillet+inset,b=centre+receding-inset,z=shelf-inset
            return "L \(b) \(z-depth) L \(centre) \(z-5) L \(a) \(z-depth) "
        }
        func farJaw(_ inset:Int) -> String {
            let b=centre+receding-inset,z=shelf-inset,far=r-inset,angle=farAngle-inset
            if comic { return "L \(angle) \(corner) " }
            let (tangent,sweep,slope)=right
            return "C \(far-farSlope) \(cheek+14) \(angle+tangent) \(corner-reach) \(angle) \(corner) " +
                "C \(angle-tangent) \(corner+reach) \(b+sweep) \(ordinate(z-depth,-sweep,slope)) \(b) \(z-depth) "
        }
        func chinArc(_ inset:Int) -> String {
            if comic { return graphicChin(inset) }
            let a=centre-fillet+inset,b=centre+receding-inset,z=shelf-inset
            let ca=(centre-a)/3,cb=(b-centre)/3
            let ya=ordinate(z-depth,ca,left.slope),yb=ordinate(z-depth,cb,right.slope)
            return "C \(b-cb) \(yb) \(centre+cb) \(z-4) \(centre) \(z-4) " +
                "C \(centre-ca) \(z-4) \(a+ca) \(ya) \(a) \(z-depth) "
        }
        func jawline(_ inset:Int) -> String { farJaw(inset)+chinArc(inset) }
        for inset in [0,width] {
            let x=temple+inset,y=34+inset,far=farTemple-inset
            put(inset==0 ? line : skin,"\(x) 178 C \(x) \(y) \(far) \(y) \(far) 178 "+farCheek(inset)+jawline(inset)+nearJaw(inset))
        }
        jawPath=rows.last
        neckLight()
        let d=width,a=centre-fillet+d,z=shelf-d
        // The terminator curves into the eye socket, clears the cheekbone
        // and rejoins the interior jaw contour. Lay it out in the projected
        // cheek width, independent of gaze and of the moving mouth.
        let span=centre-l
        let socket=centre+(comic ? (side ? -4 : 19) : -25-Int(across*12))
        let ridge=l+span*(ink ? (lidCurve == nil ? 44 : 61) : 40)/100
        let high=237+fullness/3
        let hollow=l+span*(ink ? (lidCurve == nil ? 59 : 66) : 61)/100
        let low=corner-8+lift/3
        let shadow="\(temple+d) 178 Q 128 81 233 99 Q 302 94 322 166 Q 287 153 \(centre) 134 "
        let planeEdge:String
        if comic {
            // A fuller cheek can meet the nose shadow head-on. As the
            // actor turns, open the wedge of light under the eye. Keep
            // the lower corner outside the animated mouth.
            let roundness=min(1,max(0,Double(fullness)/5))*(1-1.4*across)
            let cheekEdge=centre-54-Int(12*across)+Int(63*roundness)
            let bridgeEdge=socket-(side ? 8 : 12)+Int(8*roundness)
            // Continue the graphic shadow under the chin on a front
            // view. Keep the mouth opening clear at its widest vowel.
            // Enter at the midpoint of the bevel, then follow the
            // same anchors as the skin without doubling back up the jaw.
            let bevelX=(farAngle-d+centre+receding-d)/2
            let bevelY=(corner+z-depth)/2
            let chinPlane=side ? "L \(centre-27) 309 L \(a) \(z-depth) " :
                "L \(centre-35) \(z-43) L \(centre+4) \(z-36) L \(bevelX) \(bevelY) "+graphicChin(d)
            planeEdge="L \(centre-16) 143 L \(socket-52) 156 L \(socket+3) 179 L \(socket-8) 221 " +
                "L \(cheekEdge) 238 L \(bridgeEdge) 245 L \(bridgeEdge+4) 251 L \(bridgeEdge-7) 265 " +
                "L \(centre-49) 277 "+chinPlane
        } else if nearLight && lidCurve != nil {
            // The near plane is broadest at the cheekbone. It turns
            // around the smile and ends on the *far* chin tangent.
            // The outside edge is shared with the original jaw.
            let mouth=200+Int(92*across)
            let stretch=1+Double(anatomy?.mouthWidth ?? 0)*0.022
            let clearance=mouth-Int(ceil(1.39*lipSpan*stretch))-5
            let orbit=socket-bridge/2
            let wrap=min(7,max(0,(length-270)/13))
            let cheekX=min(orbit-6,l+span*((ink ? 69 : 64)+fullness/3+wrap)/100)
            let turnX=min(clearance,l+span*(70+structure/2+wrap/2)/100)
            let turnY=289+lengthening
            let under=z-depth-(cheekLight ? (ink ? 9 : 12) : (ink ? 15 : 17))
            let b=centre+receding-d
            let shelfX=centre-min(14,fillet/2)
            let handle=max(5,(shelfX-turnX)/3)
            planeEdge="Q \(centre-49) 138 \(orbit-21) 157 Q \(orbit+15) 168 \(orbit) 200 " +
                "C \(orbit-7) 220 \(cheekX+13) \(high-15) \(cheekX) \(high) " +
                "C \(cheekX-12) \(high+14) \(turnX-5) \(turnY-17) \(turnX) \(turnY) " +
                "C \(turnX+5) \(turnY+17) \(shelfX-handle) \(under) \(shelfX) \(under) " +
                "C \(shelfX+handle) \(under) \(b-7) \(under+4) \(b) \(z-depth) "+chinArc(d)
        } else if ink {
            planeEdge="Q \(centre-71) 134 \(socket-24) 160 Q \(socket+21) 172 \(socket) 204 " +
                "C \(socket-11) 221 \(ridge+8) 218 \(ridge) \(high) " +
                "C \(ridge-7) \(high+22) \(hollow) \(low) \(a) \(z-depth) "
        } else if lidCurve != nil {
            // Carry the cel shadow under the near eye instead of
            // pinching it between the earlobe and the cheek reflection.
            // Reserve the corner of the widest smile before rounding
            // the shadow onto the jaw. Use the same landmark for every
            // expression so the cheek does not pulse as the mouth opens.
            let mouth=200+Int(92*across)
            let stretch=1+Double(anatomy?.mouthWidth ?? 0)*0.022
            let cornerX=mouth-Int(ceil(1.18*lipSpan*stretch))-7
            // Keep a continuous shadow wide enough to survive a
            // short bob over the temple and the lit cheek pad. Follow
            // the orbital notch, then turn under the cheekbone.
            let orbit=socket-bridge/2
            // In a long, close-fitting cut the lock covers part of
            // the temple. Continue the same coherent shadow across
            // the cheek, preserving room for a change of expression.
            let wrap=projectedFeatures ? min(9,max(0,(length-270)/11)) : 0
            let cheekX=min(orbit-(projectedFeatures ? 6 : 8),l+span*(65+fullness/3+wrap)/100)
            let jawX=min(cornerX,l+span*(71+structure/2+wrap/2)/100)
            let fold=min(jawX-3,cheekX+span/24)
            let bend=max(jawX,a-31)
            planeEdge="Q \(centre-42) 140 \(orbit-21) 157 Q \(orbit+16) 165 \(orbit) 199 " +
                "C \(orbit-7) 219 \(cheekX+16) \(high-13) \(cheekX) \(high) " +
                "C \(cheekX-12) \(high+10) \(fold-6) \(low-6) \(jawX) \(low+4) " +
                "C \(jawX+6) \(low+15) \(bend) \(z-depth-10) \(a) \(z-depth) "
        } else {
            planeEdge="L \(centre-18) 158 L \(centre-15) 136 Q \(socket-12) 175 \(socket-35) 164 " +
                "Q \(socket+13) 178 \(socket) 204 Q \(socket-8) 221 \(ridge) \(high) " +
                "L \(ridge+14) \(high-1) Q \(ridge+6) \(high+16) \(hollow) \(low) " +
                "Q \(a-8) \(z-34+lift/2) \(a) \(z-depth) "
        }
        // On the narrow side of a turned face the cheek, socket and
        // jaw occupy a different width. Draw that side in its own span,
        // reusing the exact far jaw rather than flipping the near plane.
        let far=r-d,b=centre+receding-d
        let farWidth=far-centre
        let rim=far-max(6,farWidth*(comic ? 50 : ink ? 45 : 41)/100)
        let arch=centre+farWidth*(comic ? 17 : 32)/100
        let templeArc="\(temple+d) 178 Q 126 88 208 101 Q 297 87 \(farTemple-d) 178 "
        // A graphic jaw holds one connected mass from the ear down
        // to the underside of the chin. Keep it below the mouth cels.
        let underJaw=jawline(d)+"L \(nearAngle+d) \(corner) L \(l+d) \(cheek) "
        let turnUnder="L \(centre-62) 292 L \(centre-33) \(z-41) L \(centre+6) \(z-37) "
        switch lamp {
        case .upperLeft:
            let curved=turnedLight && !comic && lidCurve != nil
            let outside=farCheek(d)+(comic ? underJaw+turnUnder : (curved ? jawline(d) : farJaw(d)))
            let inner:String
            if comic {
                inner="L \(centre+farWidth/2) 302 L \(rim-6) 269 L \(centre-6) 254 " +
                    "L \(arch+5) 236 L \(centre-11) 216 L \(centre-4) 170 L \(arch+17) 160 "
            } else if curved {
                // In three-quarter view a light behind the near temple
                // illuminates the long cheek. Carry one shadow from the
                // far brow around the jaw, with a shelf for the bounced
                // light under the chin and a turn at the cheekbone. The
                // rim follows the actual jaw, including a broad chin.
                let under=z-depth-(cheekLight ? 11 : 16)
                let ledge=max(centre+8,farAngle-d-7)
                let lip=min(ledge,centre+Int(lipSpan)+3)
                let cheekX=max(centre+7,min(lip-4,centre+farWidth*(ink ? 22 : 18)/100+fullness/3))
                let orbit=centre+max(0,farWidth/13-bridge/3)
                let cornerY=min(under-9,low+6)
                inner="Q \(a-7) \(under+8) \(centre-6) \(under) " +
                    "C \(centre+7) \(under-6) \(lip) \(cornerY+8) \(lip) \(cornerY) " +
                    "C \(lip) \(cornerY-19) \(cheekX-5) \(high+17) \(cheekX) \(high) " +
                    "C \(cheekX+3) \(high-10) \(orbit) 218 \(orbit) 204 Q \(orbit-5) 171 \(arch+3) 158 "
            } else if lidCurve != nil && !ink {
                // Leave a cap of reflected light under the receding
                // eye. Round the turn at the zygoma without erasing
                // the sharp contact at the brow and under the chin.
                // The far plane shortens as the cheek turns away.
                // Project the malar edge under the eye and keep the
                // return broad enough to read beneath the side lock.
                let spread=projectedFeatures ? 13+Int(10*across) : 0
                let edge=far-farWidth*(28+spread-fullness/2)/100
                let orbit=arch-bridge/3-spread/3
                let reach=max(3,(edge-orbit)/4)
                inner="Q \(b+4) \(z-33) \(rim) \(low) C \(rim+5) \(low-16) \(edge) \(high+11) \(edge) \(high) " +
                    "C \(edge) \(high-11) \(orbit+reach) 224 \(orbit) 205 Q \(orbit-9) 176 \(arch+17) 158 "
            } else {
                let inset=ink ? 4 : 9
                inner="Q \(b+8) \(z-31) \(rim-inset) \(low) Q \(rim-4) \(high+8) \(rim) \(high) " +
                    "Q \(arch+7) 220 \(arch) 207 Q \(arch-10) 176 \(arch+17) 158 "
            }
            let fringe="Q \(centre+9) 135 \(centre-13) 137 L \(centre-9) 152 Q 151 116 \(temple+d) 178"
            put(shadowInk,templeArc+outside+inner+fringe)
        case .overhead,.diffuse:
            // A high source leaves a fringe cast across the forehead.
            // Soft light shortens it and reduces the contrast at the edge.
            if comic {
                let slope=centre-45
                let cut=min(far-24,farAngle-d-6)
                let cheekPlane=side ?
                    "L \(l+d+3) 239 L \(slope-35) 255 L \(slope-53) 262 L \(slope-22) 282 " +
                    "L \(centre-28) \(z-47) L \(centre+7) \(z-41) L \(cut) \(min(corner,290)) L \(cut-9) 271" :
                    "L \(l+d+3) 234 L \(centre-51) 249 L \(centre-66) 262 L \(centre-46) 276 " +
                    "L \(centre-29) \(z-45) L \(centre+8) \(z-38) L \(centre+39) \(z-47) " +
                    "L \(far-53) 276 L \(far-65) 263 L \(far-12) 237"
                let plane="\(r-d) \(cheek) "+underJaw+cheekPlane
                put(shadowInk,plane)
            } else {
                // The hair may hide the entire forehead shadow. Continue
                // the temple into the underside of the cheek, following the
                // actual jaw back to the ear. Leave the lower lip in light.
                let hard=lamp == .overhead
                let drop=hard ? 19 : 0,split=centre-24
                // A soft lamp has less value separation. Give the
                // reflected cheek enough width to read past the temple
                // locks, especially in a narrow three-quarter view.
                let band=cheekLight ? (hard ? 32 : 27) : lidCurve != nil ? (hard ? 38 : 34) : (hard ? 36 : 30)
                let extent=cheekLight ? (hard ? 53 : 49) : lidCurve != nil ? (hard ? 57 : 54) : (hard ? 33 : 27)
                let crest=l+d+span*extent/100
                let fringe="Q \(centre+53) \(126+drop) \(split+31) \(144+drop) L \(split+13) \(133+drop) " +
                    "L \(split+18) \(152+drop) Q \(centre-55) \(128+drop) \(temple+d+26) 178 "
                let jaw="Q \(crest-13) 215 \(crest) \(cheek) " +
                    "C \(crest+10) \(corner) \(centre-47) \(z-band) \(centre) \(z-band) " +
                    "Q \(far-17) \(z-band) \(far) \(cheek) "
                put(shadowInk,templeArc+fringe+jaw+jawline(d)+nearJaw(d))
            }
        case .upperRight,nil:
            put(shadowInk,shadow+planeEdge+nearJaw(d))
        }
        if !comic {
            // A warm bounce on the cheek keeps the cel boundary sharp at
            // the hairline and jaw. It stays attached to the head on turns.
            let dark="#"+shadowInk
            let right=(lamp == .upperLeft) != mirror
            lights[rows.count-1] = DirectorPortrait.cheekBounce(shadow:dark,warm:"#"+bounceInk,right:right)
        }
        let x=centre+Int(across*10)
        nose(x,bridge:bridge,cheek:fullness,limit:far)
        let near=centre-68,cheekStart=rows.count
        if maturity>=3 {
            cheekPlanes(centre:centre,nose:x,base:254+bridge*4/5+lengthening*2/3,
                        left:l+width,right:r-width,corner:corner)
        } else if comic && side {
            // The lower plane follows the actual hinge, inside the ink.
            let start=nearAngle+d+5
            let end=(start+a)/2
            put(shadowInk,"\(l+d+5) 250 L \(near+4) 282 L \(end) \((corner+z-depth)/2-6) L \(start) \(corner-3)")
            put(shadowInk,"\(near-12) 249 L \(near+49) 242 L \(near+20) 261 L \(near+30) 249")
            for i in 0..<4 { stroke(line,near-12+i*5,286+i*4,near-8+i*5,280+i*4,near-3+i*5,275+i*4,2) }
        } else if comic {
            for i in 0..<4 { stroke(edge,near-20+i*5,274+i*3,near-17+i*5,269+i*3,near-13+i*5,264+i*3,2) }
        } else if ink && lidCurve==nil {
            // A warm stroke tapers into the skin rather than breaking the
            // broad side of the face into little reflected triangles.
            stroke(wash,near-22,243,near-5,238,near+12,242,8)
            stroke(blush,near-35,243,near-12,242,near+11,241,4)
            stroke(wash,x+21,242,r-15,235,r-4,239,9)
            stroke(lip,near-24,225,near-12,230,near+8,227,2)
        } else if lidCurve != nil {
            // Tint the cheek pad, with a single small glint on the lit
            // side. Width is measured in the projected cheek, so the
            // far pad and its light stay inside the contour on a turn.
            for sign in [-1,1] {
                let span=sign<0 ? centre-l-d : far-centre
                let lit=facesLight(sign<0)
                // Keep the reflected accent short and close to the
                // temple. The key-side wash has more room towards the
                // bridge. Both must leave a continuous band below them.
                let sideLight=lit && lamp != .overhead && lamp != .diffuse
                let offset=sideLight ? 54 : lit ? 47 : 67
                let u=centre+sign*(span*(offset-fullness/4)/100)
                let v=high+9+lengthening/4
                let w=span*(sideLight ? (ink ? 28 : 23) : lit ? 18 : 12)/100
                let pigment=lit ? blush : bounceInk
                let tone="#"+pigment
                oval(pigment,u,v,w,(ink ? 10 : 13)+fullness/4)
                let alpha=lit ? (ink ? "70" : "93") : "62"
                lights[rows.count-1] = DirectorPortrait.cheekPad(tone,alpha:alpha)
                // Keep the same two paths under every lamp so a
                // relight cannot move the animated eye or hair indices.
                let highlight=lit && lamp != .diffuse
                if ink {
                    // A little reflected pigment under the brush. Keep
                    // the long taper on the temporal side of each pad.
                    stroke(highlight ? wash : pigment,u-w*sign/3,v-2,u,v-6,u+w*sign*2/3,v-5,3)
                } else {
                    stroke(highlight ? pearl : wash,u-w/4,v-3,u,v-6,u+w/5,v-5,2)
                }
                if !highlight {
                    let soft=tone+"33"
                    lights[rows.count-1] = .ramp([(0,soft),(1,tone+"00")])
                }
            }
        } else {
            stroke(wash,near-20,250,near,238,near+28,245,10)
            stroke(pearl,near-10,246,near-4,243,near+5,244,3)
            stroke(wash,x+20,243,r,238,r+1,243,6)
            for i in 0..<3 { stroke(blush,near-3+i*7,253,near+i*7,250,near+3+i*7,248,2) }
        }
        cheekRange=cheekStart..<rows.count
        if side && (length<270 || hairWave<=0) { ear(l+5+Int(across*13)) }
    }
    /// One pad of light over the cheekbone, with a taper from the
    /// wing of the nose towards the *outside* of the widest smile.
    /// On the far side a short turn may hide this crease entirely.
    // The lip corners and the folds above them need the same origin
    // and span, even on the widest smile. Retain the model's separate
    // mouth width adjustment for every consonant and open vowel.
    private var lipSpan:Double {
        let breadth=Double(max(-10,min(10,jaw)))
        return (comic ? 35 : 29)+Double(structure)*(0.58+0.032*breadth)
    }

    private func cheekPlanes(centre:Int,nose:Int,base:Int,left:Int,right:Int,corner:Int) {
        let mouth=200+Int(92*across)
        let width=1+Double(anatomy?.mouthWidth ?? 0)*0.022
        let smile=lipSpan*1.18*width
        let settled=modelledPlanes ? max(0,maturity-3) : 0
        let weight=max(2,maturity/2)+settled/2
        let projection=cos(turn)-0.23*across
        for side in [-1,1] {
            let far=side>0
            let half=far ? right-centre : centre-left
            let span=far ? projection : 1
            let origin=far ? nose+Int(24*span) : nose-26
            let end=mouth+side*(Int(ceil(smile*span))+7)
            let room=far ? right-end : end-left
            if room>16 {
                let x=end+side*4
                let y=min(corner-8+min(3,settled),base+6+maturity*3+settled*3)
                let start=base-1
                let h=base+7
                let turn=end-side*weight
                let fold=settled>0 ? (settled>=3 ? shade : castInk) : (maturity>=8 ? castInk : shadowInk)
                put(fold,"\(origin) \(start) C \(turn) \(h+2) \(x) \(y-5) \(x) \(y) Q \(end) \(h) \(origin) \(start)")
                // Keep the turn of the plane, but let the ends of a
                // shallow crease dissolve into either lit or shaded skin.
                if !comic,maturity<7 || settled>0 {
                    let tint="#"+fold
                    let alpha=String(format:"%02X",min(230,58+32*(maturity-3)))
                    lights[rows.count-1] = .ramp([(0,tint+"00"),(0.36,tint+alpha),
                                                  (1,tint+"00")],
                                                  from:Vec2(0.5,0),to:Vec2(0.5,1))
                }
            }
            // Spend a single fill on the hollow or on bounced light,
            // depending on how much of this side the view exposes.
            let hollow=(maturity>=5 || (maturity>=4 && (construction?.cheek ?? 0)<=1)) && half>93
            if hollow {
                let outer=centre+side*(half-14)
                let high=centre+side*(half-35)
                let inner=centre+side*(half-48)
                let y=corner-14-(10-maturity)*2
                let dark=lamp == (far ? .upperLeft : .upperRight)
                let pigment=dark ? castInk : shadowInk
                if comic {
                    put(pigment,"\(outer) 246 L \(high) 257 L \(inner) \(y+5) L \(outer-side*9) \(y-6)")
                } else {
                    // Let the halftone disappear into the lit plane.
                    // Only the edge against the cheekbone stays hard.
                    let back=outer-side*4
                    put(pigment,"\(outer) 245 Q \(high) 259 \(inner) \(y+10) Q \(back) \(y-4) \(outer) 245")
                    let density=min(232,92+17*(maturity-4))
                    let tone="#"+pigment
                    lights[rows.count-1] = .ramp([(0,tone+"00"),
                        (0.32,tone+String(format:"%02X",density)),(1,tone+"00")])
                }
            }
            if half>64 {
                let x=centre+side*min(half-20,75)
                let y=248+lengthening/3-min(6,2*settled)
                let bone=settled>0 ? shade : (maturity>=7 ? castInk : shade)
                stroke(bone,x+side*14,y-8,x-side*9,y+7+settled,x-side*29,y-2,weight)
                if !comic,maturity<7 {
                    let color="#"+shade
                    let density=min(146,55+30*(maturity-3))
                    let rich=String(format:"%02X",density),thin=String(format:"%02X",density*4/5)
                    lights[rows.count-1] = .ramp([(0,color+"00"),(0.37,color+rich),
                                                 (0.65,color+thin),(1,color+"00")],
                                                 from:Vec2(0,0.5),to:Vec2(1,0.5))
                }
                if maturity>=6 && !hollow {
                    stroke(bounceInk,x+side*8,y-4,x-side*10,y+10,x-side*23,y+5,weight+1)
                }
            }
        }
    }

    func face() {
        if let construction { turnedFace(construction); return }
        if side {
            let chin=284+jaw,angle=comic ? 293 : 282
            // The brow ridge recedes at the bridge. The upper and lower
            // lips step back towards the chin instead of sharing a bevel.
            put(line,"103 158 C 135 46 314 34 332 151 C 339 183 323 193 325 211 Q 328 231 349 252 Q 352 257 336 262 Q 330 269 333 279 L 336 284 Q 338 287 331 291 C 339 298 328 301 325 309 C 321 322 \(chin+29) 353 \(chin+8) 354 Q \(chin-5) 355 223 332 Q 166 307 129 \(angle) Q 90 249 103 158")
            // The profile is drafted facing right. With the lamp behind
            // the face let the temple and cheek take the light. Keep the
            // ridge of the nose and the lip facing into the shadow.
            let rim=lamp == .upperLeft
            put(rim ? shadowInk : skin,"106 159 C 135 52 313 40 329 152 C 336 180 319 192 322 211 Q 326 233 346 254 Q 346 256 333 261 Q 327 267 331 281 L 334 285 Q 335 287 328 291 C 335 297 326 300 322 308 C 318 320 \(chin+27) 350 \(chin+8) 351 Q \(chin-5) 352 223 328 Q 166 302 132 \(angle-3) Q 92 250 106 159")
            if rim {
                let cheek=comic ? "L 260 225 L 237 240 L 286 233 L 250 259 L 205 282 L 223 308" :
                    "Q 250 225 274 229 L 260 239 Q 270 236 286 239 C 258 249 268 279 239 298 L 250 310"
                put(skin,"106 159 Q 166 83 246 120 L 215 172 Q 241 147 263 156 L 249 164 Q 275 158 290 170 Q 250 188 234 211 "+cheek+" Q 191 299 136 \(angle-7) Q 95 248 106 159")
            } else {
                put(shadowInk,"105 154 Q 162 79 304 111 L 327 172 Q 305 164 289 142 Q 264 123 221 163 L 238 134 Q 222 159 211 218 Q 212 253 245 283 L 219 256 Q 248 310 \(chin+8) 351 Q \(chin-5) 353 223 328 Q 166 302 132 \(angle-3) Q 92 250 105 154")
            }
            put(rim ? bounceInk : wash,"322 211 Q 325 235 346 254 L 330 258 L 312 257 Q 328 256 322 211")
            put(rim ? castInk : shadowInk,"346 254 Q 341 259 333 261 L 327 267 L 307 257 Q 322 259 346 254")
            stroke(line,304,259,309,256,315,260,2)
            stroke(rim ? bounceInk : pearl,326,232,334,245,344,252,4)
            stroke(blush,317,301,325,298,329,295,3)
            if comic {
                put(lip,"128 211 L 169 273 L 221 327 L 142 288")
                put(rim ? bounceInk : shadowInk,"212 250 L 294 239 L 259 259 L 225 277 L 261 246")
                put(line,"312 256 L 337 259 L 329 271 L 326 263")
                stroke(lip,247,272,260,266,275,255,3)
            } else {
                stroke(wash,218,253,239,235,284,245,11)
                stroke(lamp == nil ? pearl : catchInk,233,246,247,242,255,245,3)
            }
            ear(148)
        } else {
            let left=91-jaw,right=309+jaw,flat=comic ? 33 : 12
            let y=comic ? 281 : 251
            put(line,"68 166 C 78 20 320 21 332 166 Q 328 230 \(right) \(y) C \(right-10) \(y+27) \(223+flat) 330 \(200+flat) 347 Q 200 359 \(200-flat) 347 C \(177-flat) 330 \(left+10) \(y+27) \(left) \(y) Q 72 230 68 166")
            put(skin,"71 166 C 79 25 319 25 329 166 Q 325 230 \(right-3) \(y-1) C \(right-13) \(y+26) \(222+flat) 328 \(199+flat) 344 Q 200 355 \(201-flat) 344 C \(178-flat) 328 \(left+13) \(y+26) \(left+3) \(y-1) Q 75 230 71 166")
            put(shade,"72 166 L 121 96 L 285 92 L 318 185 Q 264 163 238 126 Q 220 164 184 178 L 208 133 Q 145 178 129 182 L 154 155 Q 112 167 182 198 Q 184 231 167 244 L 159 241 Q 172 278 181 286 L 161 275 Q 171 316 199 347 L \(201-flat) 344 C \(178-flat) 328 \(left+13) \(y+26) \(left+3) \(y-1) Q 75 230 72 166")
            put(wash,"197 231 Q 199 250 207 257 L 202 264 L 188 255 Q 196 249 197 231")
            put(shade,"188 255 Q 197 259 207 257 L 202 264")
            stroke(pearl,201,242,200,250,204,255,3)
            stroke(line,193,260,196,263,198,262,2)
            for s in [-1,1] {
                let x=200+69*s
                stroke(wash,x-25,247,x,241,x+27,247,comic ? 5 : 11)
                stroke(pearl,x-9,244,x,242,x+5,244,2)
            }
            if comic {
                put(shade,"118 162 L 176 157 L 191 186 L 197 226 L 188 255 L 159 266 L 189 303 L 219 344 L 173 327 L \(left+3) 280 L 96 235 L 140 241 L 178 209")
                put(lip,"186 256 L 209 258 L 200 266")
                put(shade,"302 244 L 243 259 L 270 278")
                stroke(line,257,253,276,248,296,237,2)
            }
        }
        if comic {
            for j in 0..<4 { stroke(edge,156+j*5,301+j*4,160+j*6,296+j*4,165+j*7,292+j*4,2) }
        } else {
            for j in 0..<4 {
                let x=(side ? 228 : 119)+j*7
                stroke(blush,x,254,x+4,250,x+6,248,2)
            }
        }
    }
    /// Local ear drawing. In front view the rim is foreshortened. As
    /// the skull turns, the near ear reveals its bowl and the attachment
    /// moves with the jaw hinge. Leave the lobe below the last fold.
    private func ear(_ x:Int,left:Bool=true,far:Bool=false) {
        let profile=side && construction==nil
        let angle=profile ? 1.0 : across
        let width=back ? 0.78 : far ? 0.68-angle : 0.68+angle*0.39
        let height=78+lengthening/2+maturity/3-(far ? 10 : 0)
        let top=181+lengthening/4+(comic ? 3 : 0)
        let lit=facesLight(left)
        let rim=lit ? skin : shadowInk
        let low=lit ? shadowInk : castInk
        func p(_ u:Int,_ v:Int) -> String {
            let a=x+Int((Double(u-62)*width).rounded())
            return "\(left ? a : 400-a) \(top+height*v/84)"
        }
        let inset=comic ? 6 : ink ? 3 : 4
        func shell(_ d:Int) -> String {
            let attach=far || !side ? 92 : 65
            return "\(p(attach,28)) C \(p(51,2+d)) \(p(24,-9+d)) \(p(9+d,5+d)) " +
            "C \(p(-6+d,18)) \(p(1+d,46)) \(p(17+d,59)) Q \(p(22+d,63)) \(p(26+d,72-d)) " +
            "C \(p(31+d,86-d)) \(p(52-d,89-d)) \(p(61-d,75-d)) Q \(p(attach-7,63)) \(p(attach+1,56))"
        }
        put(comic ? edge : line,shell(0))
        put(rim,shell(inset))
        if back {
            // From behind the raised cartilage hides the canal.
            put(low,"\(p(18,12)) Q \(p(5,27)) \(p(23,53)) L \(p(35,71)) Q \(p(52,83)) \(p(58,62)) L \(p(61,32)) Q \(p(30,7)) \(p(18,12))")
            return
        }
        if far {
            put(low,"\(p(9,40)) Q \(p(8,7)) \(p(48,19)) L \(p(57,50)) Q \(p(20,11)) \(p(9,40))")
            return
        }
        // Fork the antihelix around the upper hollow and roll the lower
        // ridge back into the notch above the soft earlobe.
        put(low,"\(p(11,35)) C \(p(7,8)) \(p(30,1)) \(p(48,22)) L \(p(56,38)) Q \(p(42,23)) \(p(30,23)) L \(p(37,36)) Q \(p(26,31)) \(p(25,20)) Q \(p(12,21)) \(p(17,37)) Q \(p(20,44)) \(p(29,48)) L \(p(25,39)) C \(p(39,49)) \(p(42,40)) \(p(48,37)) L \(p(54,48)) Q \(p(42,47)) \(p(47,59)) L \(p(53,65)) Q \(p(40,74)) \(p(33,61)) Q \(p(16,50)) \(p(11,35))")
        let dark=comic ? edge : lit ? lip : line
        put(dark,"\(p(24,38)) Q \(p(25,25)) \(p(41,33)) Q \(p(46,34)) \(p(50,43)) Q \(p(41,39)) \(p(41,50)) L \(p(45,57)) Q \(p(37,59)) \(p(34,51)) L \(p(37,44)) Q \(p(33,33)) \(p(24,38))")
        if length<270 {
            put(lit ? pearl : bounceInk,"\(p(9,23)) Q \(p(13,-2)) \(p(37,12)) Q \(p(19,6)) \(p(9,23))")
        }
    }
    /// Draw the near and far halves around the projected centre of the
    /// muzzle. All bands share the same horizontal Bézier handles, so their
    /// vertical order survives both a head turn and a blend between poses.
    private func lips(_ level:Int,at centre:Int,mood:FilmAgentStory.DrawnMood,silent:Bool,boundary:[Vec2],
                      joy:DirectorBoard.Shot.FaceBeat.Smile?) {
        let turnAmount=across
        let happy=silent && level==0 && projectedFeatures && mood == .happy
        let laugh=happy && joy == .laugh,bright=happy && joy == .bright
        let bias=Double(smile)*0.8
        // Keep the model's resting expression legible at the peak.
        // A closed, reserved smile can tuck into one cheek without
        // pulling the whole lip down into a semicircular arc.
        let quiet=personalLips && happy && !laugh && !bright
        let age=Double(maturity)/10
        let lift=Double(smile)/10
        let fullness=Double(construction?.cheek ?? 0)/10
        let cornerBias=quiet ? 0.95+0.52*lift-0.63*fullness : 0
        let stretch:Double,near:Double,far:Double,drop:Double
        switch mood {
        case .neutral: (stretch,near,far,drop)=(1,-bias,-bias,0)
        case .happy:
            let rise=quiet ? 11.2-4.6*age+1.6*fullness : 10
            let corner=laugh ? 14.0 : (bright ? 12 : rise)
            let reach=quiet ? 1.14+0.046*lift+0.045*fullness : 1.18
            stretch=laugh ? 1.39 : (bright ? 1.31 : reach)
            near = -corner-bias*0.22-cornerBias
            far = -corner+2-bias*0.22+cornerBias*0.55
            drop=laugh || bright ? 0 : (quiet ? 0.65-1.5*age : 2)
        case .surprised: (stretch,near,far,drop)=(level==0 && silent ? (projectedFeatures ? 0.59 : 0.46) : 0.74,1,1,3)
        case .worried: (stretch,near,far,drop)=(0.90,7-bias*0.25,5-bias*0.25,-2)
        case .angry: (stretch,near,far,drop)=(1.05,5-bias*0.18,2-bias*0.18,-1)
        }
        let x=Double(centre),y=Double(289+lengthening)
        let a=lipSpan*stretch
        let b=a*(cos(turn)-0.23*turnAmount)
        let gasp=level==0 && silent && mood == .surprised
        let broad=level==3 || gasp || laugh
        let outer=gasp ? (projectedFeatures ? 0.88 : 1.0) : broad ? 0.93 : comic ? 0.72 : 0.82
        let inner=broad ? 0.55 : 0.40
        let parting:Double=laugh ? 24 : (bright ? 10 : (gasp ? 11 : 2.4))
        let d=[parting,13,20,28][level]*(mood == .angry ? 0.86 : 1)
        let side=broad ? 0.57 : 0.39
        var axis=[-a,-a*outer,-a*inner,0,b*inner,b*outer,b]
        var seam=[near,near*0.57,drop-0.5,drop,drop-0.5,far*0.57,far]
        if smoothLips {
            // Round the wider half of the cheek first. The farther corner
            // has less room to turn in a three-quarter view. The outer
            // handles determine how abruptly the lips meet the cheek.
            let cheek:Double=gasp ? 0.92 : (laugh || level==3 ? 0.84 : (bright ? 0.81 : 0.75))
            let centre:Double=broad ? 0.43 : (bright ? 0.40 : 0.345)
            axis[1] = -a*cheek
            axis[2] = -a*centre
            axis[4] = b*(centre+turnAmount*0.065)
            axis[5] = b*(cheek+turnAmount*0.044)
            let ease=happy ? 0.41 : 0.49
            seam[1]=near*ease+drop*(1-ease)
            seam[5]=far*(ease+0.05*turnAmount)+drop*(1-ease-0.05*turnAmount)
            if quiet {
                // The near corner catches into the cheek. The far
                // half rounds later, as it runs around the muzzle.
                let nearArc=0.34+0.26*age+0.06*lift
                let farArc=0.52+0.19*age-0.06*fullness
                seam[1]=near*nearArc+drop*(1-nearArc)
                seam[5]=far*farArc+drop*(1-farArc)
                axis[1] = -a*(0.84-0.05*age)
                axis[2] = -a*(0.29+0.14*age)
                axis[4] = b*(0.37+0.10*age)
                axis[5] = b*(0.76+0.12*age)
            }
            seam[2]=drop
            seam[4]=drop
        }
        // A narrow chin can cut into the outer handles of a low vowel.
        // Limit each column at its lowest point on the inner cheek, before
        // applying the actor's mouth width. Keep the same two corners.
        let width=1+Double(anatomy?.mouthWidth ?? 0)*0.022
        let floor=[0,d*side,d,d,d,d*side,0]
        for i in axis.indices where i != 3 {
            let height=y+seam[i]+floor[i]
            for (p,q) in zip(boundary,boundary.dropFirst()) where (p.y<height) != (q.y<height) {
                let edge=p.x+(q.x-p.x)*(height-p.y)/(q.y-p.y)
                if edge<x { axis[i]=max(axis[i],min(0,(edge+3-x)/width)) }
                else { axis[i]=min(axis[i],max(0,(edge-3-x)/width)) }
            }
        }
        for i in 1...2 {
            axis[i]=max(axis[i],axis[i-1])
            axis[6-i]=min(axis[6-i],axis[7-i])
        }
        func band(_ color:String,_ upper:[Double],_ lower:[Double]) {
            func point(_ i:Int,_ edge:[Double]) -> String {
                let u=((x+axis[i])*100).rounded()/100
                // Share the tangent through the middle of both cubic
                // segments, even between a closed lip and a laugh. Keep
                // matching handles on enamel, tongue and negative space.
                let index=smoothLips && (i==2 || i==4) ? 3 : i
                let v=((y+seam[index]+edge[index])*100).rounded()/100
                return "\(u) \(v)"
            }
            var path=point(0,upper)
            for i in 1...6 { path += (i==1 || i==4 ? " C " : " ")+point(i,upper) }
            for i in (0...5).reversed() { path += (i==5 || i==2 ? " C " : " ")+point(i,lower) }
            put(color,path)
        }
        func arc(_ flank:Double,_ bow:Double,_ middle:Double) -> [Double] {
            [0,flank,bow,middle,bow,flank,0]
        }
        if level==0 {
            // Closed consonants retain contact even during surprise. A
            // silent intake of breath can part the same two drawn edges.
            let weight=(comic ? 4.0 : ink ? 3.0 : 1.7)+Double(structure)*0.16
            if laugh || bright {
                // The maxilla stays up as the lower lip and chin descend.
                // All four contours share their end points, columns and
                // paint order with the resting mouth. Keep a dark interval
                // beside the tongue and taper the teeth into the corners.
                if smoothLips {
                    let roof=arc(laugh ? -3.1 : -2.75,-5.4,-5.4)
                    let floor=arc(laugh ? 10.0 : 3.85,parting-2.2,parting-2.2)
                    let enamel=arc(laugh ? -2.68 : -2.50,0,laugh ? 1.55 : 4.25)
                    let tongue=arc(laugh ? 9.25 : 3.80,0,laugh ? 12.7 : 7.05)
                    band(lip,arc(laugh ? -4.55 : -3.85,-7,-7),arc(laugh ? 12.1 : 5.45,parting,parting))
                    band(comic ? edge : line,roof,floor)
                    band(ink ? "C66C69" : "D57578",tongue,floor)
                    band(pearl,roof,enamel)
                    return
                }
                let roof=arc(-1.8,-5.8,-5.2)
                let jaw=arc(laugh ? 8.2 : 3.2,parting-2,parting-2.4)
                let enamel=arc(-1.7,laugh ? 1.6 : 5.4,laugh ? 2.0 : 6.0)
                let tongue=arc(laugh ? 8.2 : 3.2,laugh ? 13.5 : 7.6,laugh ? 11.4 : 7.4)
                band(lip,arc(-3,-7.4,-6.9),arc(laugh ? 9.4 : 3.9,parting,parting))
                band(comic ? edge : line,roof,jaw)
                band(ink ? "C66C69" : "D57578",tongue,jaw)
                band(pearl,roof,enamel)
                return
            }
            if projectedFeatures {
                // All four cels use the same Bézier columns. A tongue
                // edge and enamel highlight stay between the lip rims
                // at every interpolation weight, including a blink or
                // a head dip. On contact they close to hairline accents.
                let roof=gasp ? [0,-3.6,-7.4,-6.5,-7.1,-3.2,0] : arc(-0.4,-1,-0.2)
                let jaw=gasp ? [0,4.4,8.2,9.0,8.0,4.5,0] : arc(1,1.6,1.3)
                let upper:[Double]=quiet ? [0,-1.5-0.7*age,-1,-weight*0.47,-1,-0.68-0.4*age,0] : arc(-0.6,-weight-1,-weight*0.62)
                let top=gasp ? [0,-4.8,-9.1,-8.2,-8.7,-4.3,0] : upper
                let low=gasp ? [0,5.8,10.1,11.0,9.9,5.6,0] : arc(1,2.4,1.6)
                let tongue=gasp ? [0,4.4,4.1,3.2,4.8,4.5,0] : arc(1,1.34,0.93)
                let teeth=gasp ? [0,-3.6,-5.4,-3.6,-5.3,-3.2,0] : arc(-0.4,-0.98,-0.16)
                band(lip,top,low)
                band(comic ? edge : line,roof,jaw)
                band(ink ? "C66C69" : "D57578",tongue,jaw)
                band(pearl,roof,teeth)
                return
            }
            let low=gasp ? 9.0 : 1.3
            band(lip,gasp ? arc(-5,-9,-9) : arc(-0.6,-weight-1,-weight*0.62),
                 gasp ? arc(6,11,11) : arc(1,2.4,1.6))
            band(comic ? edge : line,gasp ? arc(-4,-7,-7) : arc(-0.4,-1,-0.2),
                 gasp ? arc(5,low,low) : arc(1,1.6,low))
            let base=Int(y+drop+low)+(gasp ? 5 : 6)
            let end=centre+Int(b*0.45),start=centre-Int(a*0.45)
            let lower=base+structure/2
            // Resting lip contours are matched against speech cels
            // before posing. Keep their paint independent of shot light.
            let crease=HexColor.mix("#"+shade,"#"+lip,0.22)
            stroke(maturity>=4 ? String(crease.dropFirst()) : blush,start,lower,centre,lower+4,end,lower-1,(comic ? 4 : 3)+structure/4)
            stroke(maturity>=4 ? blush : pearl,centre-Int(a*0.25),base-1,centre,base+1,centre+Int(b*0.26),base-2,2)
            return
        }
        // Relax the jaw down much farther than the upper lip rises.
        // The upper tooth plane stays near the maxilla. A warm arc of
        // tongue rises out of the dark cavity below it on wide vowels.
        let h=[0.0,7,9,11][level]
        let w=comic ? 3.3 : ink ? 1.7 : 2.2
        band(comic ? edge : lip,arc(-h*0.56,-h-0.8,-h),arc(d*side,d,d))
        let top=arc(-h*0.38,-h+w,-h+w)
        let jaw=arc(d*(side-0.11),d-w,d-w)
        band(comic ? "391B2B" : "572039",top,jaw)
        let teeth=[0.0,2.8,5.2,6.3][level]
        band("FFF1E0",top,arc(-h*0.33,-h+w+teeth,-h+w+teeth+0.5))
        let rise=[0.0,2.6,6.5,11.5][level]
        band(ink ? "CA6261" : "D96670",arc(d*(side-0.11),d-w-rise,d-w-rise*0.91),jaw)
    }

    /// Keep the contact on the lip silhouette at (330,289). Project the
    /// visible corner into the cheek. The two internal bands use the
    /// same curvature as the mouth opening, including during a dissolve.
    private func sideMouth(_ mood:FilmAgentStory.DrawnMood,joy:DirectorBoard.Shot.FaceBeat.Smile?) {
        let laugh=mood == .happy && joy == .laugh
        let flash=mood == .happy && joy == .bright
        let age=anatomy?.profileAge ?? 0
        var a=287,corner=290-smile*3/5,bend=291,depth=0
        switch mood {
        case .happy:
            a -= laugh ? 15 : (flash ? 11 : 7)
            corner=290-(laugh ? 18 : flash ? 14 : 10)-smile/4+age/5
            bend=laugh ? 283 : (flash ? 287 : 290)
            depth=laugh ? 34 : flash ? 16 : 0
        case .worried: a+=2;corner=298-smile/4;bend=288
        case .angry: a-=3;corner=295;bend=286
        case .surprised: a+=11;corner=290;bend=285;depth=17
        case .neutral: break
        }
        let b=330,c=(a+b)/2
        let roof=2*bend-(corner+289)/2-2
        let floor=roof+5+depth
        func band(_ tint:String,_ u:Int,_ w:Int) {
            put(tint,"\(a) \(corner) Q \(c) \(u) \(b) 289 Q \(c) \(w) \(a) \(corner)")
        }
        band(line,roof,floor)
        // Upper enamel stays tucked under the line and lit from above.
        // Fold the two inner slivers back into the seam at rest.
        let white=flash ? 12 : (laugh ? 11 : 1)
        band("FFF1DC",roof+2,roof+2+white)
        band(lip,floor-(laugh ? 11 : 2),floor-1)
        let y=297+depth/4
        stroke(pearl,c-9,y+1,c+2,y+4,c+10,y,3)
        width(anatomy?.mouthWidth,around:b,from:rows.count-4,step:0.018)
    }

    func mouth(_ openness:Int,mood:FilmAgentStory.DrawnMood = .neutral,silent:Bool=false,boundary:[Vec2]?=nil,
               joy:DirectorBoard.Shot.FaceBeat.Smile?=nil) {
        let first=rows.count
        if profileInk,openness==0 {
            sideMouth(mood,joy:joy)
            return
        }
        let x=construction != nil ? 200+Int(92*across) : side ? 308 : 200
        defer { width(anatomy?.mouthWidth,around:x,from:first,step:0.022) }
        if construction != nil {
            lips(openness,at:x,mood:mood,silent:silent,boundary:boundary ?? jawBoundary,joy:joy)
            return
        }
        // Keep the resting arc inside the first open vowel, even at
        // maximum smile. The corners stay pinned across all four cels.
        let y=290,h=openness*6
        var lipY=y-smile*3/5
        var a=x-(side ? 21 : 28)
        let b=x+(side ? 22 : 28)
        // The nose-side contact belongs to the silhouette. Pull the
        // visible corner into the cheek without moving that contact or
        // changing the topology of the two strokes that meet there.
        var arch=0
        if side,silent,h==0 {
            switch mood {
            case .happy: a-=7;lipY=y-12-smile/5;arch=2
            case .worried: a+=2;lipY=y+8-smile/5;arch = -2
            case .angry: a-=3;lipY=y+5;arch = -1
            case .surprised: a+=10;lipY=y+1;arch=1
            case .neutral: break
            }
        }
        let other=side ? 289 : lipY
        if h>0 {
            put(lip,"\(a) \(lipY) Q \(x) \(y-h) \(b) \(other) Q \(x) \(y+6+h) \(a) \(lipY)")
            put("592032","\(a+4) \(lipY) Q \(x) \(y-h+2) \(b-4) \(other) Q \(x) \(y+h+2) \(a+4) \(lipY)")
            if h>=12 { stroke("FFF0DD",a+5,lipY,x,y-h+5,b-6,other,5) }
        } else {
            let curve=2*y-(lipY+other)/2+arch
            put(lip,"\(a) \(lipY) Q \(x) \(curve-2) \(b) \(other) Q \(x) \(curve+5) \(a) \(lipY)")
            stroke(line,a,lipY,x-2,curve-1,b,other,2)
            stroke(blush,x-12,300,x,305,x+12,299,4)
            stroke(pearl,x-7,299,x+2,302,x+9,297,3)
        }
    }

    // Both the lash stroke and the loose hair above it use the same
    // expression, eye style and line weight in construction space.
    private var eyeTop:Int {
        let extra=construction == nil ? 0 : (comic ? 2 : ink ? 1 : 4)
        return 212-22-opening-extra
    }
    private func lashTop(_ top:Int) -> Int {
        top-(comic ? 5 : ink ? 4 : 3)-lashWeight*3/10
    }

    /// Place the high point of the upper lid towards the bridge and
    /// the low point of the lower lid towards the temple. The white is
    /// also the convex aperture used to certify a moving iris.
    private func lid(_ x:Int,_ sign:Int,_ w:Int,inner:Int,outer:Int,top:Int,base:Int) {
        func X(_ dx:Int) -> Int { x+sign*dx }
        if let lidCurve {
            shapedLid(x,sign,w,inner:inner,tail:outer+3,top:top,bottom:base+1,curve:lidCurve)
            return
        }
        let peak = -3+tilt/4
        let trough=6+tilt/5
        let weight=lashTop(top)
        let tail=outer+3
        // An unbroken pressure edge flows from the tear duct, gaining
        // weight on the outer third. Leave a gap in the lower contour.
        let crown="\(X(-w-1)) \(inner+2) C \(X(-w+2)) \(top+5) \(X(-w/2)) \(weight+2) \(X(peak)) \(weight) "
        let end="C \(X(w-14)) \(base+2) \(X(trough+8)) \(base+3) \(X(trough)) \(base+2) Q \(X(w-9)) \(base-1) \(X(w-8)) \(tail-1) Q \(X(0)) \(top-1) \(X(-w-1)) \(inner+2)"
        if comic {
            put(edge,"\(X(-w-2)) \(inner+4) L \(X(-w+4)) \(top+6) L \(X(-14)) \(weight+2) Q \(X(5)) \(weight-4) \(X(18)) \(weight+1) L \(X(w+9)) \(outer-4) L \(X(w-2)) \(base-1) L \(X(5)) \(base+4) L \(X(18)) \(base-1) L \(X(w-5)) \(outer-2) L \(X(-6)) \(top+4)")
        } else if maturity>=4 {
            let flick=ink ? 9 : 6
            let wing="C \(X(10)) \(weight-2) \(X(w-7)) \(top+1) \(X(w)) \(outer-5) L \(X(w+flick)) \(outer-10) Q \(X(w+3)) \(tail+2) \(X(w-4)) \(tail+6) "
            put(edge,crown+wing+end)
        } else if ink {
            let tailInk="C \(X(18)) \(weight-4) \(X(w-6)) \(outer-7) \(X(w+1)) \(outer-8) Q \(X(w+12)) \(outer-11) \(X(w+18)) \(outer-19) Q \(X(w+4)) \(outer+5) \(X(w-4)) \(tail+6) "
            put(edge,crown+tailInk+end)
        } else {
            let tailInk="C \(X(14)) \(weight-4) \(X(w-8)) \(top+1) \(X(w-1)) \(outer-8) Q \(X(w+7)) \(outer-11) \(X(w+11)) \(outer-20) Q \(X(w+11)) \(outer-13) \(X(w+6)) \(outer-7) Q \(X(w+13)) \(outer-8) \(X(w+18)) \(outer-14) Q \(X(w+16)) \(outer-6) \(X(w+7)) \(outer-2) L \(X(w+14)) \(outer-2) Q \(X(w+5)) \(outer+2) \(X(w+1)) \(tail+5) "
            put(edge,crown+tailInk+end)
        }
        let arch="\(X(-w)) \(inner) C \(X(-w+4)) \(top+2) \(X(-w/2)) \(top) \(X(peak)) \(top) C \(X(w/2)) \(top) \(X(w-6)) \(top+1) \(X(w)) \(tail) "
        let lower="C \(X(w-6)) \(base-1) \(X(w/2+2)) \(base+1) \(X(trough)) \(base+1) C \(X(-9)) \(base+1) \(X(-w+8)) \(base) \(X(-w)) \(inner)"
        sclera(arch+lower,sign:sign)
    }

    /// Eye coordinates run from the tear duct to the temple, regardless
    /// of screen side. Each quarter has a horizontal tangent at its crest
    /// and a second handle on the convex side of the chord. This matters
    /// for both the fitted iris and the partial blink.
    private func shapedLid(_ x:Int,_ sign:Int,_ w:Int,inner:Int,tail:Int,top:Int,bottom:Int,curve:Int) {
        func X(_ dx:Int) -> Int { x+sign*dx }
        // Draw the lids around the globe. u runs from the tear duct
        // towards the temple. On the far side, the temple bends away
        // from the viewer. Keep the canthi fixed and move both crests
        // by the projected sagitta, less on the lower, flatter arc.
        let wrap=orbitalTurn(sign)
        let crest=tilt/3-curve/2
        let trough=5+curve/3+tilt/4
        func shift(_ u:Int,_ depth:Double) -> Int {
            let t=Double(u)/Double(w)
            return Int((wrap*depth*Double(w)*(1-t*t)).rounded())
        }
        let apex=crest+shift(crest,0.30)
        let low=trough+shift(trough,0.19)
        let round=curve+10
        func reach(_ span:Int) -> Int { max(1,span*(29-round)/100) }
        func rise(_ delta:Int) -> Int { min(delta-1,(delta*(54+2*round)+99)/100) }
        let i = -w+reach(w+apex), j = w-reach(w-apex)
        let a=inner-rise(inner-top), b=tail-rise(tail-top)
        // The lower rim crosses the globe with less rise than the
        // upper lid. Separate its pressure and tangent from the lash.
        // Keep enough curvature near the temple when the cheek lifts.
        func lowerRise(_ span:Int) -> Int {
            guard roundedRim else { return rise(span) }
            return min(span-1,(span*(53+round)+65)/100)
        }
        let c=tail+lowerRise(bottom-tail), d=inner+lowerRise(bottom-inner)
        let h = apex-(w+apex)*(31+round)/100
        let k = apex+(w-apex)*(31+round)/100
        let l=w-reach(w-low), m=low+(w-low)*(roundedRim ? 32 : 40)/100
        let n=low-(w+low)*(roundedRim ? 34 : 40)/100, o = -w+reach(w+low)
        let arch="\(X(-w)) \(inner) C \(X(i)) \(a) \(X(h)) \(top) \(X(apex)) \(top) C \(X(k)) \(top) \(X(j)) \(b) \(X(w)) \(tail) "
        let lower="C \(X(l)) \(c) \(X(m)) \(bottom) \(X(low)) \(bottom) C \(X(n)) \(bottom) \(X(o)) \(d) \(X(-w)) \(inner)"
        let returnEdge=Int((max(0,wrap)*4).rounded())
        let weight=min(top-2,lashTop(top))-returnEdge/2
        let length=max(3,3+(lashFan+10)*3/4-returnEdge)
        let lift=3+(lashFan+10)*2/3+returnEdge/2
        if comic {
            let point=X(w+length*2/3)
            put(edge,"\(X(-w-2)) \(inner+3) L \(X(i-3)) \(a-5) L \(X(h)) \(weight) Q \(X(apex)) \(weight-4) \(X(k)) \(weight) L \(point) \(tail-lift) L \(X(l)) \(c+3) L \(X(low)) \(bottom+3) L \(X(m)) \(bottom-1) L \(X(w-5)) \(tail-3) L \(X(apex)) \(top+5)")
        } else {
            // The ink follows the white's own control polygon. Its
            // pressure increases towards the temple and tapers to zero
            // under the lower lid. Keep the original blink rig's joins.
            let temple=j+1+returnEdge
            let crown="\(X(-w-1)) \(inner+1) C \(X(i-1)) \(a-1) \(X(h)) \(weight) \(X(apex)) \(weight) "
                + "C \(X(k)) \(weight) \(X(temple)) \(b-4-returnEdge) \(X(w)) \(tail-5-returnEdge) "
            let wing:String
            if lashFan>=3 && !ink && maturity<4 {
                let curl=length*2/3
                wing="Q \(X(w+curl)) \(tail-8) \(X(w+curl)) \(tail-lift-6) Q \(X(w+curl+1)) \(tail-lift/2) \(X(w+5)) \(tail-4) "
                    + "Q \(X(w+length-4)) \(tail-6) \(X(w+length)) \(tail-lift+2) Q \(X(w+length-2)) \(tail-4) \(X(w+6)) \(tail) "
                    + "L \(X(w+curl)) \(tail+1) Q \(X(w+4)) \(tail+2) \(X(w+1)) \(tail+3) "
            } else {
                wing="Q \(X(w+length/2)) \(tail-5) \(X(w+length)) \(tail-lift-2) Q \(X(w+length/2)) \(tail+1) \(X(w+1)) \(tail+3) "
            }
            let pen=roundedRim && !ink && lashWeight>=0 ? 3 : 2
            let end="C \(X(l+returnEdge)) \(c+pen) \(X(m)) \(bottom+pen-1) \(X(low)) \(bottom) Q \(X(m)) \(bottom-2) \(X(w-6)) \(tail-2) Q \(X(apex)) \(top+1) \(X(-w-1)) \(inner+1)"
            put(edge,crown+wing+end)
        }
        sclera(arch+lower,sign:sign)
    }

    private func sclera(_ path:String,sign:Int) {
        // Carry the socket shadow onto the white. Reserve the
        // brightest value for the glint that travels with the eye.
        let white=ink ? "#FFFBF2" : "#FFF9F3"
        let shaded=lamp == (sign>0 ? .upperLeft : .upperRight)
        let amount=Double(structure)*(shaded ? 0.031 : 0.020)
        let sclera=HexColor.mix(white,"#"+shadowInk,amount)
        put(String(sclera.dropFirst()),path)
    }

    /// Draw looking right, then mirror the complete socket with the head.
    /// The lids converge at the temporal corner and roll around the cornea
    /// on the nose side. Keep the white convex for the pupil travel solver.
    private func profileLid(_ x:Int,corner:Int,top:Int,base:Int) {
        let mid=(top+base)/2
        let nib=(comic ? 7 : ink ? 5 : 4)+lashWeight*3/10
        let arch=top-nib
        let tail=ink ? 16 : comic ? 7 : 11
        let wing:String
        if comic {
            wing="L \(x-34) \(corner-6) L \(x-34-tail) \(corner-10) L \(x-28) \(corner+5) "
        } else {
            wing="Q \(x-31) \(corner-9) \(x-34-tail) \(corner-16) Q \(x-37) \(corner-5) \(x-33) \(corner-4) "
                + "L \(x-38-tail) \(corner-8) Q \(x-39) \(corner) \(x-28) \(corner+4) "
        }
        // Taper the lid at the corneal overhang, leave the lower rim
        // open towards the light and carry the weight to the outer lash.
        let upper="\(x+31) \(mid-2) Q \(x+30) \(arch-2) \(x+13) \(arch) Q \(x-12) \(arch) \(x-31) \(corner-6) "
        let lower="Q \(x-6) \(base+4) \(x+12) \(base+1) Q \(x-9) \(base-2) \(x-26) \(corner) Q \(x+14) \(top-10) \(x+31) \(mid-2)"
        put(edge,upper+wing+lower)
        let white="\(x-30) \(corner) Q \(x-6) \(top) \(x+13) \(top) Q \(x+28) \(top) \(x+28) \(mid) "
            + "Q \(x+28) \(base) \(x+12) \(base) Q \(x-5) \(base) \(x-30) \(corner)"
        put(ink ? "FFFBF2" : "FFF9F3",white)
    }

    /// The dark limbal ring, exposed pigment and one corneal reflection
    /// are the three movable fills. Nothing depends on a raster texture.
    private func projectedIris(_ x:Int,_ sign:Int,top:Int,base:Int) {
        let radius=comic ? 15 : ink ? 17 : 21
        let half=Double(base+1-top)*0.5
        let centre=Double(top)+half
        let profile=side && construction==nil
        // Project the pigment through the corneal bulge. At profile the
        // narrow forward rim also constrains the vertical clearance in
        // fitGaze. Keep the disk a little behind that rim and allow for
        // foreshortening only once, before fitting the moving glint.
        // Start with the full vertical section. fitGaze inscribes it in
        // the white, including the margin for the actor's eye movement.
        // A profile already has its own narrow corneal projection.
        let ry=half*(profile ? (comic ? 0.80 : ink ? 0.88 : 0.92) : (comic ? 0.84 : ink ? 0.94 : 1.03))
        let rx:Double
        if profile {
            rx=half*(comic ? 0.62 : ink ? 0.67 : 0.73)
        } else {
            // The far eyelids wrap around a receding skull. Two eyes
            // looking at the same point expose much more similar discs.
            // Undo the horizontal socket projection for the pigment only,
            // then apply the shallower turn of the corneal surface.
            let far=side && sign>0
            let orbit=far ? 1-0.61*across : 1
            let cornea=far ? 1-0.25*across : 1
            let apparent=Double(radius+opening/3-maturity/3)
            let height=ry*socketScale
            let ideal=height*(comic ? 1.02 : ink ? 0.97 : 0.93)
            let disk=max(0.87*height,min(1.12*height,0.34*apparent+0.66*ideal))
            // Leave modest influence for the artist's eye width. A very
            // wide socket should reveal sclera rather than a wide pupil.
            let stretch=1+Double(anatomy?.eyeWidth ?? 0)*0.009
            // Part of the globe disappears behind a narrow lid. Do
            // not shrink its horizontal diameter by the full lid cut.
            let width=1+Double(max(0,-(lidCurve ?? 0)))*0.026
            rx=disk*width*cornea/(orbit*stretch)
        }
        func point(_ u:Double,_ v:Double) -> String {
            let a=((Double(x)+rx*u)*100).rounded()/100
            let b=((centre+ry*v)*100).rounded()/100
            return "\(a) \(b)"
        }
        // Splitting the ellipse at the shoulders keeps its control
        // handles within the aperture at the large angles of a turn.
        let left="\(point(-1,0)) Q \(point(-1,-0.49)) \(point(-0.72,-0.78)) Q \(point(-0.51,-1)) \(point(-0.21,-1)) L \(point(0.21,-1)) Q \(point(0.51,-1)) \(point(0.72,-0.78)) Q \(point(1,-0.49)) \(point(1,0)) "
        let right="Q \(point(1,0.42)) \(point(0.71,0.71)) Q \(point(0.42,1)) \(point(0,1)) Q \(point(-0.42,1)) \(point(-0.71,0.71)) Q \(point(-1,0.42)) \(point(-1,0))"
        put(deep,left+right)
        if !comic {
            // The upper lid shades both the limbal ring and the pupil.
            // Carry a narrow strip of ambient light across the dome
            // above the pupil. It travels with the fitted pigment.
            let dark="#"+deep
            let sky=HexColor.mix(dark,"#"+self.sky,ink ? 0.42 : 0.53)
            let base=HexColor.mix(dark,"#"+iris,0.22)
            lights[rows.count-1]=DirectorPortrait.pupilWash(dark:dark,sky:sky,base:base)
        }
        // The pupil opens into the upper shadow. At the bottom the two
        // crescents meet in a wider pool of reflected light.
        let irisEdge="\(point(-0.86,-0.03)) Q \(point(-0.84,-0.62)) \(point(-0.30,-0.66)) "
        // Vary the thickness of the pigment at the lower pupil. The two
        // tapered rays travel and disappear with the existing iris fill.
        let rim:String
        if comic {
            rim="L \(point(-0.15,0.39)) L \(point(0.15,0.39)) L \(point(0.29,0.31)) "
        } else {
            rim="Q \(point(-0.23,0.36)) \(point(-0.19,0.37)) L \(point(-0.26,0.62)) " +
                "Q \(point(-0.16,0.44)) \(point(-0.11,0.40)) Q \(point(0,0.44)) \(point(0.13,0.39)) " +
                "L \(point(0.19,0.54)) L \(point(0.20,0.37)) Q \(point(0.25,0.35)) \(point(0.29,0.31)) "
        }
        let core="C \(point(-0.48,-0.42)) \(point(-0.48,0.15)) \(point(-0.29,0.31)) " + rim +
            "C \(point(0.48,0.15)) \(point(0.48,-0.42)) \(point(0.30,-0.66)) "
        // Split the lit arc at unequal intervals. Let short dark
        // fibres cut into it from the outer ring as well as the pupil.
        // The five editable contours still share a single lid aperture.
        let lower:String
        if comic {
            lower="Q \(point(0.84,-0.62)) \(point(0.86,-0.03)) C \(point(0.87,0.43)) \(point(0.48,0.88)) \(point(0,0.88)) C \(point(-0.48,0.88)) \(point(-0.87,0.43)) \(point(-0.86,-0.03))"
        } else {
            lower="Q \(point(0.84,-0.62)) \(point(0.86,-0.03)) Q \(point(0.87,0.27)) \(point(0.71,0.49)) " +
                "L \(point(0.54,0.32)) L \(point(0.67,0.54)) Q \(point(0.58,0.69)) \(point(0.39,0.77)) " +
                "L \(point(0.33,0.59)) L \(point(0.34,0.80)) Q \(point(0.10,0.91)) \(point(-0.10,0.86)) " +
                "L \(point(-0.09,0.72)) L \(point(-0.14,0.85)) Q \(point(-0.46,0.80)) \(point(-0.61,0.60)) " +
                "L \(point(-0.42,0.33)) L \(point(-0.66,0.54)) Q \(point(-0.88,0.25)) \(point(-0.86,-0.03))"
        }
        put(iris,irisEdge+core+lower)
        lights[rows.count-1]=DirectorPortrait.irisLight("#"+iris,graphic:comic)
        let dx:Double
        switch lamp {
        case .upperRight: dx=0.48
        case .overhead,.diffuse: dx=0
        default: dx = -0.48
        }
        let dy=lamp == .overhead ? -0.38 : -0.23
        func light(_ a:Double,_ b:Double) -> String {
            point(dx+(dx>0 ? -a : a),dy+b)
        }
        if comic {
            put(catchInk,"\(light(-0.18,-0.04)) L \(light(0.08,-0.23)) L \(light(0.22,0.05)) L \(light(-0.04,0.23))")
        } else {
            // One broad, foreshortened catchlight with a pinprick on
            // the inner edge. Return exactly along the connecting line
            // so no pale thread crosses the pupil during interpolation.
            let start=light(-0.23,-0.01)
            let primary:String
            if ink {
                primary="\(start) C \(light(-0.19,-0.19)) \(light(-0.05,-0.26)) \(light(0.16,-0.18)) " +
                    "L \(light(0.24,-0.09)) Q \(light(0.14,0.19)) \(light(-0.07,0.16)) Q \(light(-0.24,0.14)) \(start)"
            } else {
                primary="\(start) C \(light(-0.22,-0.19)) \(light(-0.06,-0.31)) \(light(0.15,-0.23)) " +
                    "L \(light(0.22,-0.13)) L \(light(0.13,-0.04)) L \(light(0.26,-0.06)) " +
                    "Q \(light(0.18,0.29)) \(light(-0.13,0.22)) Q \(light(-0.26,0.19)) \(start)"
            }
            let r=ink ? 0.069 : 0.09
            let u=0.37,v=0.15
            let tip=light(u-r,v)
            let bead=" L \(tip) C \(light(u-r,v-r*1.4)) \(light(u+r,v-r*1.4)) \(light(u+r,v)) " +
                "C \(light(u+r,v+r*1.2)) \(light(u-r,v+r*1.2)) \(tip)"
            put(catchInk,primary+bead)
            let spark="#"+catchInk
            let tint=HexColor.mix(spark,"#"+self.sky,0.38)
            lights[rows.count-1] = .ramp([(0,tint),(0.31,spark),(0.74,"#FFFEFA"),(1,spark)])
        }
    }

    private func orbitalTurn(_ sign:Int) -> Double {
        guard wrappedOrbit,side,construction != nil,lidCurve != nil else { return 0 }
        return sign>0 ? across : -0.42*across
    }

    // Exactly five eye contours and one brow. Pressure line and sclera
    // blink together. The last three remain a movable iris, arc and glint.
    func eye(_ x:Int,_ sign:Int) {
        let socket=rows.count
        func X(_ offset:Int) -> Int { x+offset*sign }
        let projected=construction != nil
        let profile=side && !projected
        let normalWidth=side ? 36 : (ink ? 40 : 39)
        let span=washStyle ? (side ? 38 : 42) : normalWidth-(projected ? 2 : 0)
        let w=span-maturity*3/5-structure/3,y=212
        let down=12+opening/2+(projected ? 1 : 0)
        let hollow=roundedRim ? (comic || maturity>=6 ? 1 : 2) : 0
        let top=eyeTop,base=y+down+hollow
        let designed=projected && lidCurve != nil
        let wrap=orbitalTurn(sign)
        let rise=Int((wrap*6).rounded())
        let inner=designed ? min(base-hollow-4,y+4+tilt/4-rise-hollow/2) : y+(washStyle ? 6 : 8)
        let outer=designed ? max(top+4,min(base-hollow-8,y-5-tilt+rise/2)) : y-tilt/2-(ink ? 7 : 5)
        let weight=top-(comic ? 6 : 4)-(projected ? 0 : lashWeight*3/10)
        // The stage couples these two skin strokes to the upper and
        // lower lids. Only the lash below them closes with the sclera.
        if profile {
            stroke(lip,x-26,outer-11,x+6,weight-15,x+23,weight-5,comic ? 4 : 2)
            stroke(shade,x-21,outer+10,x-7,base+6,x+13,base+5,comic ? 4 : 3)
        } else if maturity>=3 {
            // Both planes still use the eyelid rig, including blinks.
            let arch=weight-9-structure
            let end=outer+14
            // Cast by the inner brow. Give the upper plane some area
            // over the lid instead of a fold that vanishes at 1x.
            let dark=lamp == (sign>0 ? .upperLeft : .upperRight)
            let cast=dark || comic || lamp == .overhead ? castInk : shadowInk
            put(cast,"\(X(-w+1)) \(inner-9) Q \(X(-w+8)) \(arch-7) \(X(6)) \(arch) Q \(X(w-8)) \(arch+2) \(X(w+5)) \(outer-8) Q \(X(7)) \(weight-12+structure) \(X(-w+1)) \(inner-9)")
            let settle=modelledPlanes ? max(0,maturity-3) : 0
            let low=base+maturity+5+settle
            put(settle>=3 ? castInk : shadowInk,"\(X(-w+4)) \(base-4) Q \(X(2)) \(low-9) \(X(w+5)) \(end) Q \(X(6)) \(low+8) \(X(-w+4)) \(base-4)")
        } else {
            let arch=designed ? (lidCurve ?? 0) : 0
            stroke(lip,X(-w+7),inner-13,X(-4-arch/2),weight-16-arch/2,X(w-5),outer-13,comic ? 3 : 2)
            stroke(shade,X(-22),base+1,X(7),base+11,X(w+1),outer+10,3)
        }
        if projected && !comic {
            // Feather the fold into the surrounding skin at both ends.
            // Keep the same two strokes, including their closure rig.
            for slot in (socket..<rows.count) {
                let colour="#"+rows[slot].prefix(6)
                let alpha=slot==socket ? (maturity>=3 && maturity<6 && lidCurve != nil ? "67" : "A6") :
                    (maturity>=6 ? "C8" : "82")
                lights[slot] = .ramp([(0,colour+"00"),(0.38,colour+alpha),
                                     (0.68,colour+alpha),(1,colour+"00")],
                                     from:Vec2(0,0.5),to:Vec2(1,0.5))
            }
        }
        let start=rows.count
        if profile {
            profileLid(x,corner:outer+4,top:top,base:base)
        } else if projected {
            lid(x,sign,w,inner:inner,outer:outer,top:top,base:base)
        } else {
            let flick=comic ? "L \(X(w+8)) \(outer-7)" :
                "Q \(X(w+9)) \(outer-9) \(X(w+15)) \(outer-19) L \(X(w+7)) \(outer-6) L \(X(w+19)) \(outer-12)"
            let lower="Q \(X(26)) \(base-1) \(X(8)) \(base+1) L \(X(-10)) \(base-2) Q \(X(-26)) \(base-4) \(X(-w)) \(inner)"
            put(edge,"\(X(-w-3)) \(inner+3) C \(X(-w+6)) \(top+3) \(X(-13)) \(weight) \(X(4)) \(weight) Q \(X(25)) \(weight-1) \(X(w+1)) \(outer-7) \(flick) L \(X(w+4)) \(outer+5) \(lower)")
            put(ink ? "FFFBF2" : "FFF9F3","\(X(-w)) \(inner) Q \(X(-27)) \(top) \(X(-14)) \(top) L \(X(14)) \(top) Q \(X(27)) \(top) \(X(w)) \(outer+3) Q \(X(28)) \(base) \(X(13)) \(base) L \(X(-13)) \(base) Q \(X(-28)) \(base) \(X(-w)) \(inner)")
        }
        // A curved lid and narrow penumbra, in the same local box as the
        // white. Radii compress with it during a blink.
        let white="#"+rows[rows.count-1].prefix(6)
        let center=Vec2(0.5,0.94)
        let penumbra=comic ? "#AD8782" : ink ? "#CCBBB5" : "#BAB1C8"
        let bands=(projected || profile) ? DirectorPortrait.archedLid : DirectorPortrait.classicLid
        let colors=[white,white,penumbra,penumbra,"#"+deep,"#"+deep]
        lights[rows.count-1]=Gradient.ramp(Array(zip(bands,colors)),from:center,to:center,radius:ink && !projected ? 0.76 : 0.82)
        if projected || profile {
            projectedIris(profile ? x+8 : x,sign,top:top,base:base)
        } else {
            let radius=comic ? 13 : ink ? 16 : 17
            let r=radius+opening/3+irisSize/4
            let cx=x+(side ? 3 : -sign*2)+gaze
            let a=top+7,b=base-4,mid=(a+b)/2
            let shoulder=a+4
            put(deep,"\(cx-r) \(mid-2) Q \(cx-r) \(shoulder) \(cx-r/2) \(a) L \(cx+r/2) \(a) Q \(cx+r) \(shoulder) \(cx+r) \(mid-2) C \(cx+r) \(b-7) \(cx+r/2) \(b) \(cx) \(b) C \(cx-r/2) \(b) \(cx-r) \(b-7) \(cx-r) \(mid-2)")
            let t=r-3,u=max(4,r/3)
            put(iris,"\(cx-t) \(mid-1) Q \(cx-t) \(a+4) \(cx-u+1) \(a+3) C \(cx-u-5) \(mid) \(cx-u) \(mid+5) \(cx) \(mid+5) C \(cx+u) \(mid+5) \(cx+u+4) \(mid) \(cx+u-1) \(a+3) Q \(cx+t) \(a+4) \(cx+t) \(mid-1) C \(cx+t) \(b-6) \(cx+u) \(b-2) \(cx) \(b-2) C \(cx-u) \(b-2) \(cx-t) \(b-6) \(cx-t) \(mid-1)")
            cel(glow,0.8)
            oval("FFFEF9",cx-r/2,mid-3,comic ? 3 : 5,comic ? 2 : 4)
        }
        if maturity>0 || (projected && lidCurve != nil) {
            // Shape the aperture before fitting a mobile iris. The
            // lash, white, pigment and lid folds share this projection.
            let anchor=Vec2(Double(x),Double(y))
            let map=AffineTransform.translation(anchor)*AffineTransform.scale(1,socketScale)
            widths.append((socket..<rows.count,map*AffineTransform.translation(-anchor)))
        }
        let lidTop=washStyle ? min(top-15,outer-18) : min(weight-1,outer-19)
        // Seat the brow on the upper rim. Preserve its own weight,
        // slope and expression rather than tipping the inner end down.
        let seat=min(8,structure+max(0,anatomy?.browWeight ?? 0)/4)
        let by=lidTop-(projected ? 25 : 22)-max(0,brow-4)+maturity*3/2+(maturity>1 ? seat : 0)
        let bridge=by+brow,tail=by-brow/2
        // The lower edge still follows the expression. Vary the weight
        // at the medial end, letting the outer tail return to a fine point.
        let pressure=(anatomy?.browWeight ?? 0)*(comic ? 7 : 5)/10+maturity*2/5
        if projected && !comic {
            // Keep the medial head soft. A deeply notched resting brow
            // reads as a scowl even after the mouth starts to smile.
            let slope=lidCurve == nil ? 0 : tilt/2
            let a=by+brow*2/5-rise/2,b=by-brow/3+2-slope+rise
            let weight=max(2,5+pressure+structure/3)
            let arch=by-(ink ? 9 : 11)+structure/2-(lidCurve ?? 0)*3/4-slope/2
            let end=(ink ? 51 : 46)+lashFan/2-rise
            let lead="\(X(-35)) \(a+1) Q \(X(-33)) \(a-weight+1) \(X(-23)) \(a-weight)"
            let ridge=" C \(X(-6+rise)) \(a-weight-1) \(X(21+rise)) \(arch-weight) \(X(end)) \(b)"
            let underside=" C \(X(24)) \(arch+1) \(X(11)) \(a) \(X(-22)) \(a+2)"
            put(line,lead+ridge+underside+" Q \(X(-31)) \(a+3) \(X(-35)) \(a+1)")
            let shade="#"+line
            lights[rows.count-1] = .ramp([(0,shade+"AF"),(0.25,shade),(0.68,shade),(1,shade+"85")],
                                         from:Vec2(0,0.5),to:Vec2(1,0.5))
        } else if comic {
            put(edge,"\(X(-38)) \(bridge+4) L \(X(-43)) \(bridge-8-pressure) L \(X(10)) \(tail-12-pressure) L \(X(45)) \(tail) L \(X(14)) \(tail-3) L \(X(-29)) \(bridge+4)")
        } else {
            put(line,"\(X(-35)) \(bridge) C \(X(-17)) \(bridge-2-pressure) \(X(9)) \(tail-20-pressure) \(X(47)) \(tail+3) C \(X(11)) \(tail-10) \(X(-12)) \(bridge+7) \(X(-29)) \(bridge+7) Q \(X(-35)) \(bridge+6) \(X(-35)) \(bridge)")
        }
        width(anatomy?.eyeWidth,around:x,from:socket,step:0.014)
        eyes.append(.init(first:start,eye:5,brow:1,pupil:3))
    }

    // Part the crown in the same drawing space as the fringe. Each
    // lock has a curved outer and inner edge and tapers to a common
    // tip. Paint coordinates follow the section through the turn.
    private struct CrownLock {
        let root,outer0,outer1,inner0,inner1,tip:Vec2

        func point(_ t:Double,_ depth:Double) -> Vec2 {
            let a=outer0.lerp(inner0,depth),b=outer1.lerp(inner1,depth)
            let ab=a.lerp(b,t)
            return root.lerp(a,t).lerp(ab,t).lerp(ab.lerp(b.lerp(tip,t),t),t)
        }

        static func xy(_ v:Vec2) -> String {
            "\((10*v.x).rounded()/10) \((10*v.y).rounded()/10)"
        }

        func body(_ inset:Double) -> String {
            let p=Self.xy
            let a=outer0.lerp(inner0,inset),b=outer1.lerp(inner1,inset)
            let c=inner1.lerp(outer1,inset),d=inner0.lerp(outer0,inset)
            // Pull the coloured tip back so the ink remains visible.
            let start=point(0.28*inset,0.49),end=point(1-0.86*inset,0.5)
            return "\(p(start)) C \(p(a)) \(p(b)) \(p(end)) C \(p(c)) \(p(d)) \(p(start))"
        }

        // Two pointed strokes can leave the same section at different
        // depths. Fit each to the tangent of the actual projected lock.
        func strand(_ start:Double,_ end:Double,_ from:Double,_ to:Double,_ width:Double) -> String {
            let a=point(start,from),b=point(end,to)
            let n=(end-start)/3,step=(to-from)/3
            let p=Self.xy
            func rail(_ t:Double,_ u:Double,_ sign:Double,_ side:Double) -> String {
                let l=outer0.lerp(inner0,u),r=outer1.lerp(inner1,u)
                let along=(l-root).lerp(r-l,t).lerp((r-l).lerp(tip-r,t),t)*3
                let cross=(inner0-outer0).lerp(inner1-outer1,t)*(3*t*(1-t))
                let handle=point(t,u)+(along*n+cross*step)*sign
                return p(handle+cross*(width*side))
            }
            return "\(p(a)) C \(rail(start,from,1,-1)) \(rail(end,to,-1,-1)) \(p(b))" +
                   " C \(rail(end,to,-1,1)) \(rail(start,from,1,1)) \(p(a))"
        }

        // Cross the convex ridge of a single lock. The reflected plane
        // thins as it turns under. On the smaller return lock keep just
        // one unbroken glint so the two shapes never repeat a notch.
        func arc(_ centre:Double,_ width:Double,skew:Double,returning:Bool,ink:Bool) -> String {
            func q(_ v:Double,_ u:Double) -> String {
                let depth=(returning ? 0.18 : 0.09)+(returning ? 0.60 : 0.80)*v
                let t=centre+skew*(v-0.5)+width*u
                return Self.xy(point(t,depth))
            }
            if returning {
                return "\(q(0,-0.52)) C \(q(0.29,-0.13)) \(q(0.75,-0.72)) \(q(1,0.42))" +
                       " C \(q(0.55,0.18)) \(q(0.48,0.78)) \(q(0,-0.52))"
            }
            if ink {
                return "\(q(0,0.14)) C \(q(0.26,-0.88)) \(q(0.81,-0.66)) \(q(1,0.29))" +
                       " Q \(q(0.82,0.05)) \(q(0.73,0.21)) L \(q(0.78,0.52))" +
                       " C \(q(0.55,0.04)) \(q(0.29,0.67)) \(q(0,0.14))"
            }
            return "\(q(0,0.16)) C \(q(0.26,-0.81)) \(q(0.83,-0.82)) \(q(1,0.33))" +
                   " L \(q(0.73,0.16)) L \(q(0.74,0.49)) Q \(q(0.61,0.21)) \(q(0.48,0.61))" +
                   " L \(q(0.49,0.09)) Q \(q(0.30,0.42)) \(q(0,0.16))"
        }

        // A reflected band cuts across the fibres. Adjacent tongues
        // start at different lengths and leave a notch of local colour.
        func gleam(_ centre:Double,_ low:Double,_ high:Double,_ width:Double,fall:Double) -> String {
            func q(_ v:Double,_ u:Double) -> String {
                let x=centre+v*fall+u*width
                return Self.xy(point(x,low+(high-low)*v))
            }
            return "\(q(0,0)) C \(q(0.19,-0.93)) \(q(0.27,-0.93)) \(q(0.46,-0.62))" +
                " L \(q(0.41,-0.08)) Q \(q(0.76,-0.64)) \(q(1,0.16))" +
                " Q \(q(0.77,0.11)) \(q(0.71,0.65)) L \(q(0.65,0.39)) L \(q(0.51,0.95))" +
                " Q \(q(0.37,0.55)) \(q(0.29,0.68)) L \(q(0.35,0.26)) Q \(q(0.20,0.40)) \(q(0,0))"
        }
    }

    private var partedCrown:Bool {
        !back && !comic && construction != nil && lidCurve != nil && (270...370).contains(length)
    }

    // Let the part change the breadth, angle and overlap of the two
    // sides. The undercut stays in shadow while only the convex face
    // catches the key. No opaque cap goes over the finished bangs.
    private func drawParting(_ middle:Double) {
        let volume=Double(construction?.volume ?? 0)
        let wave=Double(hairWave)
        let ridge=min(258,max(146,middle))
        let pitch=(ridge-200)*0.095
        let lift=3+0.55*volume+max(0,wave)*0.7
        let loose=construction?.fringe == .wisps
        let open=construction?.fringe == .curtain
        let wideLeft=combedLocks ? ridge>=200 : part>=200
        let pigment="#"+hair
        let dark="#"+root
        let room=128-rows.count-((construction?.templeSilver ?? 0)>0 ? 6 : 0)
        let count=max(0,room/2)
        func mix(_ a:String,_ b:String,_ weight:Double) -> String {
            String(HexColor.mix(a,b,weight).dropFirst())
        }
        for left in [!wideLeft,wideLeft] {
            let s:Double=left ? -1 : 1
            let wide=left==wideLeft
            let lit=facesLight(left)
            let beam=lit && lamp != .diffuse
            let looseness=min(1,max(-1,wave*0.10))
            let widthBias=wide ? (loose ? 6.0 : open ? 2.0 : 9.0) : -3.0
            let breadth=combedLocks ? widthBias+looseness*5 : 0
            let side=(left ? 43.0 : 349.0)+s*breadth
            let temple=left ? 96+across*40 : 307+across*31
            let end=temple+(combedLocks ? s*(open ? 9 : wide ? -11 : 0) : 0)
            let angle=left ? 1.0 : -1.0
            let p=ridge+s*(wide ? -4.0 : 2.0)
            let depth=wide ? 1.0 : 0.75
            let h=lift*depth+s*pitch+(wide ? 1.5 : -2.5)+(combedLocks ? breadth*1.3 : 0)
            let blade=side-p
            // The arc lifts away at the part. Keep its outer edge
            // independent of the lamp so the matte still fits at dusk.
            let a=CrownLock(root:Vec2(p-s*5,22-h/2),
                outer0:Vec2(p+0.38*blade,-19-h),
                outer1:Vec2(side-s*(7+wave),28-h),inner0:Vec2(p+0.29*blade,52),
                inner1:Vec2(side-s*31,62),tip:Vec2(side+s*4,145+angle*10))
            let b=CrownLock(root:Vec2(p-s*3,26-h/2),
                outer0:Vec2(p+0.34*blade,-4-h),
                outer1:Vec2(side-s*4,52+wave),inner0:Vec2(p+0.19*blade,80),
                inner1:Vec2(side-s*36,79),tip:Vec2(side-s*15,167-angle*7))
            let short=end-p
            let fall=loose ? 130.0 : open ? 144.0 : 137.0
            let c=CrownLock(root:Vec2(p+s*(wide ? -2 : 12),wide ? 38-h*0.45 : 53-h*0.32),
                outer0:Vec2(p+short*(wide ? 0.36 : 0.55),wide ? 17-h : 43-h),
                outer1:Vec2(end+s*(23+wave),67),inner0:Vec2(p+short*0.18,wide ? 94 : 118),
                inner1:Vec2(end-s*(19-wave),85),tip:Vec2(end-s*4,fall+s*5+(wide ? 9 : -16)))
            let base=mix(hair,root,lit ? 0.14 : 0.48)
            let skylight=lit ? (ink ? 0.66 : 0.54) : 0.28
            let glow=mix(hair,lit ? sky : sheen,combedLocks ? skylight*(wide ? 1.16 : 0.93) : skylight)
            let key=mix(sky,lustre,beam ? 0.9 : lit ? 0.59 : 0.17)
            let colour=mix(sheen,sky,lit ? 0.82 : 0.33)
            let rim=mix(hair,colour,lit ? 0.73 : 0.39)
            let start=rows.count
            func paint(_ color:String,_ path:String,_ material:Gradient?=nil) {
                guard rows.count-start<count else { return }
                put(color,path)
                if let material { lights[rows.count-1]=material }
            }
            let high="#"+glow,inner="#"+base
            // Hold two connected masses. Keep the halftone short on
            // the middle locks, reserving the longer roll for the roots.
            let ambient=Gradient.ramp([(0,high),(0.32,high),(0.63,inner),(1,dark)])
            let plane=Gradient.ramp([(0,high),(0.40,high),(0.46,inner),(0.76,inner),(1,dark)])
            paint(edge,a.body(0))
            paint(glow,a.body(0.061),ambient)
            paint(root,b.body(0))
            paint(glow,b.body(0.075),plane)
            paint(mix(base,root,0.56),c.body(0))
            paint(rim,c.body(0.045),.ramp([(0,"#"+rim),(0.36,high),(0.60,pigment),(1,inner)]))
            let u=0.44+0.022*s+(wide ? -0.048 : 0.064)+(lamp == .overhead ? -0.055 : 0)+0.003*wave
            if combedLocks {
                // Follow the key rather than centring two equal reflections
                // on either side of the part. The cool secondary bounce is
                // broad and dim. Each return is a fraction of its main arc.
                let front=wide ? 1.0 : 0.76
                let sweep=0.092+0.002*wave+(open ? 0.03 : loose ? -0.06 : 0)
                let axis=u+(beam ? 0.065 : lit ? 0.04 : -0.027)
                let span=(ink ? 0.203 : 0.143)*front
                let light=mix(glow,key,beam ? 0.98 : lit ? 0.80 : 0.40)
                let vivid=beam ? "EB" : lit ? "B9" : "61"
                let primary=["#"+glow+"20","#"+colour+"95","#"+light+vivid,"#"+light+vivid,"#"+rim+"21"]
                let bounce=["#"+glow+"13","#"+colour+"90","#"+light+"A9","#"+light+"91","#"+rim+"12"]
                func wash(_ colors:[String]) -> Gradient {
                    .ramp(Array(zip(DirectorPortrait.partingStops,colors)),from:Vec2(left ? 0.61 : 0.39,0),
                          to:Vec2(left ? 0.39 : 0.61,1))
                }
                paint(base,b.strand(0.14,0.82,0.52,0.88,0.028))
                paint(root,c.strand(0.21,0.91,0.67,0.48,0.024))
                paint(colour,b.arc(axis,span,skew:sweep,returning:false,ink:ink),wash(primary))
                paint(rim,c.arc(axis+0.026,span*0.79,skew:sweep*0.83,returning:true,ink:ink),wash(bounce))
                paint(lit ? sky : rim,a.strand(0.22,0.73,0.16,0.20,lit ? 0.062 : 0.032))
                paint(lit ? colour : base,c.strand(0.15,0.75,0.66,0.72,ink ? 0.019 : 0.027))
                continue
            }
            let shine="#"+key,edgeLight="#"+colour
            let bands=[edgeLight+"25",shine+"BD",shine,edgeLight+"DE",edgeLight+"27"]
            let wash=Gradient.ramp(Array(zip(DirectorPortrait.partingStops,bands)))
            paint(colour,b.gleam(u,0.15,0.94,ink ? 0.135 : 0.101,fall:0.085),wash)
            paint(rim,c.gleam(u+0.022,0.16,0.83,0.116,fall:0.10),wash)
            paint(base,b.strand(0.10,0.88,0.30,0.83,0.038))
            paint(lit ? sky : rim,a.strand(0.25,0.67,0.23,0.17,0.063))
            paint(root,c.strand(0.18,0.83,0.60,0.36,0.029))
            paint(lit ? key : sheen,c.strand(0.37,0.66,0.35,0.23,0.046))
        }
    }

    /// A section runs from the part around the skull towards one temple.
    /// t follows growth, b crosses from the outer shell to the fringe.
    /// Paint and carved-out notches use the same surface as the overlap.
    private struct CrownSection {
        let part,temple,fringe:Double
        func point(_ t:Double,_ b:Double) -> String {
            let u=1-t
            let x0=part+(temple-part)*0.05*b
            let x3=temple+(fringe-temple)*b
            let x=x0+(x3-x0)*(1.32*u*u*t+2.82*u*t*t+t*t*t)
            let y=u*u*u*(20+57*b)+3*u*u*t*(10+46*b)+3*u*t*t*(43+60*b)+t*t*t*(142+18*b)
            return "\(Int(x.rounded())) \(Int(y.rounded()))"
        }
    }

    /// Flow follows the part across the scalp. Cut a broad reflected
    /// light into unequal locks instead of filling the entire cap with
    /// one colour. Coordinates are local to the turned crown surface.
    private func crownLocks(_ section:CrownSection,main:Bool) {
        let left=section.temple<200
        let bend=Double(hairWave)/110
        let slope=left ? 0.0 : 0.07
        let light=lamp == .overhead ? -0.09 : lamp == .diffuse ? -0.04 : 0
        let p=section.point
        func mix(_ a:String,_ b:String,_ t:Double) -> String {
            String(HexColor.mix(a,b,t).dropFirst())
        }
        let base=mix(hair,root,main ? 0.13 : 0.33)
        let reflected=mix(sheen,sky,main ? 0.92 : 0.48)
        let key=main && lamp != .diffuse
        let glint=mix(reflected,lustre,key ? 0.93 : main ? 0.67 : 0.26)
        let spark=mix(glint,catchInk,key ? 0.34 : 0.06)
        // Alternate long valleys with hairline splits. A curl changes
        // the exit tangent but never detaches the strokes from the part.
        func lock(_ a:Double,_ b:Double,_ top:Double,_ bottom:Double,_ width:Double,_ color:String) {
            let span=b-a,drop=bottom-top
            let x=a+span*0.35+bend*0.18,y=b-span*0.14+bend*0.28
            let c=top+drop*0.03,d=top+drop*0.43
            let start=p(a,top),end=p(b,bottom)
            put(color,"\(start) C \(p(x,c-width)) \(p(y,d-width)) \(end) C \(p(y,d+width)) \(p(x,c+width)) \(start)")
        }
        // The part travels across the crown on a turn. Start the split
        // lower to keep the reflection connected. On a front view leave
        // room below it for the dark roll under an overhead key.
        lock(0.06,0.81,side ? 0.50 : 0.35,1.01,0.065,main ? hair : base)
        // Keep the short return in the dark roll. A longer mark through
        // the reflection splits the light into disconnected stripes.
        lock(0.18,0.44,0.82,0.94,0.027,base)
        let groove=mix(hair,root,main ? 0.31 : 0.51)
        let seam=left ? 0.045 : 0.08
        let tip=p(0.80,1.12),start=p(seam,1.09)
        put(groove,"\(start) C \(p(0.21,0.77)) \(p(0.64,0.96)) \(tip) Q \(p(0.63,1.01)) \(p(0.48,1.00)) L \(p(0.53,1.05)) Q \(p(0.24,0.92)) \(start)")
        // The light cuts across the fibres. Keep neighbouring tips
        // irregular and leave gaps of untouched local colour.
        let t=left ? 0.44 : 0.51
        // On a turn the glint has less space above it. Let the longer
        // half of the part catch light further down the growing strands.
        let span=abs(section.part-section.temple)
        let fall=side ? min(0.11,max(0,span-125)*0.003) : 0
        let h=0.40+slope+light+fall
        // Reflect a curved band across neighbouring locks. The far
        // part is foreshortened, so a narrower span in the drawing
        // needs a slightly longer sweep along the crown.
        let width=min(1.11,max(0.88,149/span))
        // Cross the direction of growth. As the surface turns away,
        // lift the outer end of the band off the descending temple.
        // Keep the cuts inside the crown even under an overhead key.
        let rake=(left ? 0.47 : 0.61)+bend
        func band(_ u:Double,_ v:Double) -> Double {
            max(0.045,min(0.94,h+1.26*v-rake*u))
        }
        func q(_ u:Double,_ v:Double) -> String {
            p(t+u*width,band(u,v))
        }
        let pale=mix(sheen,reflected,main ? 0.94 : 0.63)
        let leading=q(-0.26,0.03)
        let rim="\(leading) C \(q(-0.14,-0.18)) \(q(-0.06,-0.22)) \(q(0.07,-0.15))"
        let split=" L \(q(0.02,-0.14)) Q \(q(0.17,-0.13)) \(q(0.27,0.11))"
        let trailing=" Q \(q(0.21,0.04)) \(q(0.11,0.01)) L \(q(0.17,0.08))"
        put(pale,rim+split+trailing+" Q \(q(0.01,0.01)) \(q(-0.08,0.13)) L \(q(-0.04,0.05)) Q \(q(-0.14,0.03)) \(leading)")
        let streak=q(-0.18,-0.03)
        let arc="\(streak) Q \(q(-0.09,-0.17)) \(q(0.02,-0.10)) L \(q(-0.04,-0.10))"
        let notch=" Q \(q(0.09,-0.10)) \(q(0.165,-0.005)) L \(q(0.09,-0.037)) L \(q(0.119,0.005))"
        put(spark,arc+notch+" Q \(q(0.04,-0.05)) \(q(-0.085,0.01)) L \(q(-0.055,-0.04)) Q \(q(-0.11,-0.06)) \(streak)")
        // Reserve the palest catch for the upper bevel. The same
        // contour carries a gentler reflection on the unlit side.
        cel(glint,key ? 0.48 : 0.28)
        // Follow the changing tangent into the temple. Thin isolated
        // glints echo the larger band without repeating its contour.
        lock(t-0.31*width,t-0.20*width,band(-0.31,0.09),band(-0.20,-0.02),0.034,mix(pale,spark,0.65))
        lock(t+0.11*width,t+0.33*width,band(0.11,0.08),band(0.33,0.30),0.052,mix(pale,glint,0.78))
    }

    private func facesLight(_ left:Bool) -> Bool {
        switch lamp {
        case .upperLeft,nil: return left
        case .upperRight: return !left
        case .diffuse,.overhead: return true
        }
    }

    // Retain a broad opaque plane over the roots. Cut the lower
    // edge back along the direction of growth instead of covering
    // the emerging locks with one continuous strip of colour.
    private func fringeWash(_ seam:Int,_ y:Int) {
        func point(_ u:Double,_ dy:Int) -> String {
            let span=u<0 ? seam-65 : 337-seam
            let x=seam+Int((u*Double(span)).rounded())
            return "\(x) \(y+dy)"
        }
        let p=point,k=hairWave/2
        let crest="\(p(-1,82)) C \(p(-0.88,3)) \(p(-0.20,-23)) \(p(0,-8)) "
        let far="Q \(p(0.46,-27)) \(p(1,65)) Q \(p(0.64,32)) \(p(0.49,11+k)) "
        let cut="Q \(p(0.56,28)) \(p(0.63,32+k)) Q \(p(0.33,21)) \(p(0.16,4)) "
        let join="Q \(p(0.22,18)) \(p(0.19,28-k)) Q \(p(0.13,8)) \(p(0,1)) "
        let near="C \(p(-0.14,8)) \(p(-0.12,18)) \(p(-0.32,38+k)) Q \(p(-0.25,20)) \(p(-0.26,11)) "
        let tail="Q \(p(-0.53,41)) \(p(-0.69,47-k)) L \(p(-0.55,26)) Q \(p(-0.83,41)) \(p(-1,82))"
        put(hair,crest+far+cut+join+near+tail)
    }

    func crownFlow() {
        guard let construction,!back else { return }
        let swept=construction.fringe == .sweep || length<270
        let split=Double(part)+across*43+(swept ? 19 : 0)
        let centre=min(254,max(151,split))
        if partedCrown {
            drawParting(centre)
            return
        }
        let coil=length>370
        if coil && comic {
            // Tie the graphic fringe shadows into the black at the
            // temples. The ornament takes a bite out of the upper plane.
            put(edge,"50 160 Q 71 40 194 39 Q 305 39 346 167 L 299 142 L 309 157 Q 265 129 \(Int(centre)) 131 L 163 149 L 175 128 Q 131 136 78 192 L 83 158")
            put(sheen,"55 138 Q 67 20 184 12 Q 307 0 342 124 L 305 78 L 316 96 Q 259 76 200 81 L 216 67 L 129 101 L 143 88")
        } else if !comic && length>=270 {
            // Keep a continuous dark roll under the reflection, and let
            // its ends dissolve into the temple locks.
            let seam=Int(centre)
            // The near temple climbs as the skull turns. Show more dark
            // hair below the reflection on that side of a turned head.
            let y=ink ? (side ? 81 : 95) : coil ? 88 : 74
            put(sheen,"51 155 Q 51 42 165 17 Q 307 7 342 135 L 320 120 Q 265 \(y+10) \(seam) \(y) Q 137 \(y+16) 82 164 L 82 146 L 54 194")
            if !coil && construction.fringe == .wisps {
                fringeWash(seam,y)
            } else {
                let fringe=ink ? 111 : 98
                put(hair,"56 188 C 82 \(y+19) \(seam-69) \(y-8) \(seam) \(y) L \(seam-11) \(y+6) Q 296 \(y-15) 337 150 Q 293 127 \(seam) \(fringe) Q 159 \(fringe+1) 95 156 L 105 135 Q 79 144 66 191")
            }
        }
        for left in [true,false] {
            let end=left ? 110+across*49 : 291+across*24
            let section=CrownSection(part:centre,temple:left ? 54 : 346,fringe:end)
            let p=section.point
            let main=facesLight(left)
            let offset=left ? 0.0 : 0.055
            // Separate the two neighbouring locks with a long curved wedge
            // and a much shorter return. Let the broad middle tone connect.
            if comic && !coil {
                put(edge,"\(p(0.03,1.04)) Q \(p(0.38,0.70)) \(p(0.88,1.08)) Q \(p(0.39,0.92)) \(p(0.03,1.04))")
                put(hair,"\(p(0.18,0.04)) Q \(p(0.51,0.08)) \(p(0.83,0.22)) Q \(p(0.53,0.22)) \(p(0.18,0.04))")
            }
            let depth=(ink ? (side ? 0.95 : 1.14) : coil ? 1.10 : 0.91)+offset
            let cut=depth-(comic ? 0.26 : ink ? 0.12 : 0.18)
            put(comic ? edge : hair,"\(p(0.01,depth)) Q \(p(0.26,cut)) \(p(0.59,depth)) L \(p(0.42,depth-0.02)) Q \(p(0.73,depth)) \(p(0.96,0.51)) C \(p(0.66,depth+0.32)) \(p(0.28,depth-0.07)) \(p(0.01,depth))")
            if !comic && !ink && !coil {
                let d=depth-0.045
                put(sheen,"\(p(0.11,d-0.18)) Q \(p(0.37,d-0.05)) \(p(0.71,d+0.14)) Q \(p(0.53,d+0.13)) \(p(0.42,d+0.04)) L \(p(0.48,d+0.10)) Q \(p(0.28,d-0.01)) \(p(0.11,d-0.18))")
            }

            if coil && !ink {
                // A tied lock climbs towards the bun. Carry sky colour
                // below the ornament in a broad, unbroken arc.
                put(sheen,"\(p(0,0.26)) Q \(p(0.61,0.04)) \(p(0.99,0.48)) Q \(p(0.79,0.48)) \(p(0.65,0.68)) L \(p(0.78,0.61)) Q \(p(0.42,0.79)) \(p(0,1.02))")
            }

            if ink && length>=270 && left {
                // The near lock turns under the reflected band. Keep
                // its dark core broad until it forks above the ear.
                put(hair,"51 210 C 51 148 90 103 151 94 Q 103 118 89 178 L 85 151 Q 67 177 68 221 L 61 191")
            }

            if coil && ink {
                // The fan flattens where it is pulled into the knot.
                // Leave the centre of this reflection free of glints.
                // Meet on the actual part, not the two offset roots of
                // the fringe below it. A slight overlap avoids a hairline gap.
                let join=Int(centre)+(left ? 2 : -2)
                let rim=side ?
                    "Q \(p(0.47,0.79)) \(p(0.22,0.96)) L \(p(0.29,0.87)) Q \(p(0.11,1.10)) \(join) 85" :
                    "Q \(p(0.43,0.90)) \(p(0.30,1.20)) Q \(p(0.14,1.16)) \(join) 96"
                put(sheen,"\(join) 40 Q \(p(0.30,0.10)) \(p(0.59,0.26)) Q \(p(0.69,0.45)) \(p(0.77,0.73)) "+rim)
            }

            if !comic && !ink && !coil && length>=270 {
                crownLocks(section,main:main)
                continue
            }

            // The nearest reflection breaks at each clump. The opposite
            // side retains sky fill. Move only paint inside the silhouette.
            let top=lamp == .overhead || lamp == .diffuse
            let span=abs(centre-section.temple)
            let reach=min(0.63,max(coil ? 0.58 : 0.28,(top ? 67.0 : 77.0)/span))
            let t=coil && ink ? (side ? 0.68 : 0.58) : reach+offset
            let bright=main ? lustre : (ink ? sky : sheen)
            let soft=main && !ink ? sky : sheen
            if comic {
                put(bright,"\(p(t-0.20,0.54)) L \(p(t+0.03,0.11)) L \(p(t-0.01,0.30)) L \(p(t+0.18,0.12)) L \(p(t+0.07,0.49)) L \(p(t+0.06,0.36))")
                put(soft,"\(p(t+0.10,0.57)) L \(p(t+0.27,0.25)) L \(p(t+0.20,0.48)) L \(p(t+0.28,0.43)) L \(p(t+0.13,0.69))")
            } else if ink && !coil {
                // A broad wash follows the crown, broken by a dark return
                // into the part. Keep the same three paint slots on each
                // side so hair keys can follow the underlying drawing.
                let bend=Double(hairWave)/140
                let split=left ? 0.51+bend : 0.39-bend
                let strand=p(0.055,split)
                let valley="\(strand) C \(p(0.31,split-0.20)) \(p(0.57,0.45)) \(p(0.90,1.02))"
                let fork=" Q \(p(0.72,0.76)) \(p(0.56,0.68)) L \(p(0.63,0.79))"
                put(hair,valley+fork+" Q \(p(0.34,split-0.03)) \(strand)")
                let shade="#"+hair,ambient="#"+sky,key="#"+bright
                lights[rows.count-1] = .ramp([(0,shade+"16"),(0.54,shade+"8A"),(1,shade+"C4")])
                let lo=max(0.075,t-0.30),hi=min(0.94,t+0.26)
                let y=left ? 0.43 : 0.53
                let arc="\(p(lo,y)) C \(p(t-0.06,y-0.30)) \(p(t+0.16,y-0.32)) \(p(hi,y+0.04))"
                let gaps=" Q \(p(t+0.13,y-0.09)) \(p(t+0.07,y-0.05)) L \(p(t+0.11,y+0.035))"
                let feather=" Q \(p(t-0.01,y-0.12)) \(p(t-0.13,y+0.04)) L \(p(t-0.08,y-0.11))"
                put(sky,arc+gaps+feather+" Q \(p(t-0.17,y-0.14)) \(p(lo,y))")
                lights[rows.count-1] = .ramp([(0,ambient+"39"),(0.42,key+"CA"),(0.91,ambient+"81"),(1,ambient+"15")])
                let start=p(t-0.17,y-0.035)
                let glint="\(start) Q \(p(t-0.09,y-0.24)) \(p(t+0.085,y-0.13))"
                let tail=" L \(p(t+0.045,y-0.12)) Q \(p(t+0.17,y-0.09)) \(p(t+0.18,y+0.045))"
                put(bright,glint+tail+" Q \(p(t+0.055,y-0.16)) \(start)")
                lights[rows.count-1] = .ramp([(0,key+"43"),(0.45,key),(1,key+"22")],
                                             from:Vec2(0,0.5),to:Vec2(1,0.5))
            } else if ink {
                put(soft,"\(p(t-0.28,0.39)) Q \(p(t,0.04)) \(p(t+0.26,0.35)) Q \(p(t+0.10,0.28)) \(p(t+0.04,0.33)) L \(p(t+0.10,0.38)) Q \(p(t,0.26)) \(p(t-0.28,0.39))")
                put(bright,"\(p(t-0.21,0.43)) Q \(p(t-0.03,0.25)) \(p(t+0.14,0.48)) Q \(p(t-0.01,0.38)) \(p(t-0.21,0.43))")
                put(main ? sky : sheen,"\(p(t+0.07,0.56)) Q \(p(t+0.21,0.47)) \(p(t+0.30,0.66)) Q \(p(t+0.20,0.56)) \(p(t+0.07,0.56))")
            } else {
                put(soft,"\(p(t-0.23,0.32)) Q \(p(t-0.06,0.08)) \(p(t+0.16,0.18)) L \(p(t+0.06,0.22)) L \(p(t+0.19,0.24)) Q \(p(t-0.05,0.26)) \(p(t-0.13,0.42)) L \(p(t-0.09,0.29))")
                put(bright,"\(p(t-0.14,0.48)) Q \(p(t-0.03,0.25)) \(p(t+0.07,0.30)) L \(p(t+0.02,0.37)) L \(p(t+0.18,0.33)) L \(p(t+0.12,0.43)) L \(p(t+0.16,0.45)) Q \(p(t,0.40)) \(p(t-0.14,0.48))")
                put(soft,"\(p(t+0.13,0.59)) Q \(p(t+0.18,0.45)) \(p(t+0.31,0.50)) L \(p(t+0.22,0.62)) L \(p(t+0.23,0.55))")
            }
        }
    }

    /// A short haircut turns under the occipital plane before it
    /// separates into tips. The large lit surface stays connected over
    /// the part. Keep gaps of different lengths along the lower edge.
    private func backLocks() {
        let w=curl/2,k=hairWave
        let end=length-6
        let seam=200+(part-200)/2
        let main=facesLight(true)
        if comic {
            // Cut highlights out of the mass of ink, with a long black
            // interval between the two planes.
            put(hair,"69 147 L 96 181 L 90 151 L 134 186 L 125 165 L \(seam-14) 223 L 150 207 L \(155+w) \(end-5) L 85 207")
            put(main ? hair : sheen,"304 130 L 330 124 L 313 167 L 315 152 L 269 211 L 275 185 L \(226+w) \(end-2) L 243 185")
            put(main ? sheen : hair,"70 147 L 98 170 L 90 153 L 128 192 L 97 178 L 112 203")
            return
        }
        let dip=end-k/2
        put(root,"55 144 Q 74 199 105 207 L 86 165 Q 125 209 \(seam-43) 213 L \(seam-61) 182 Q \(seam) 224 \(seam+31) 218 L \(seam+20) 202 Q 301 192 334 130 Q 325 202 \(282+w) \(end-21) L 294 201 Q 266 \(end+1) \(218+w) \(end+8) L 234 \(end-9) Q 186 \(end+14) \(146+w) \(end-1) L 151 \(end+11) Q 102 \(end-21) 98 201 L 96 223 Q 66 198 55 144")
        put(hair,"\(seam-16) 129 Q 225 188 273 176 Q 255 214 \(198+w) \(dip) L 213 \(dip-23) Q 192 \(dip-2) \(175+w) \(dip-3) Q 191 218 \(seam-16) 129")
        put(edge,"\(seam-42) 99 C 110 147 135 202 \(178+w) \(dip+10) Q 144 226 126 183 L 124 198 Q 103 139 \(seam-42) 99")
        put(root,"\(seam+24) 94 Q 299 152 224 211 Q 282 146 \(seam+24) 94")
        put(main ? sheen : hair,"69 132 Q 80 161 112 173 L 99 169 Q 115 185 \(132+w) 208 Q 88 192 69 132")
        put(facesLight(false) ? sheen : hair,"315 119 Q 317 176 \(258+w) \(dip-25) L 286 175 Q 264 194 244 195 Q 283 176 315 119")
        stroke(ink ? hair : sheen,168,180,176,208,199+w,dip-21,ink ? 9 : 4)
        stroke(edge,289,184,283,220,255+w,end-1,ink ? 2 : 4)
    }

    // A cropped part has a visible hairline. Trace two independent
    // cubics from the part to the ear, then use the surface between
    // them for both the haircut and the pigment in the sideburn.
    private struct CombSection {
        let crest,outerA,outerB,ear:Vec2
        let peak,innerA,innerB,tip:Vec2
        static func xy(_ v:Vec2) -> String {
            "\(Int(v.x.rounded())) \(Int(v.y.rounded()))"
        }

        func at(_ t:Double,_ depth:Double) -> String { Self.xy(point(t,depth)) }

        func point(_ t:Double,_ depth:Double) -> Vec2 {
            let a=crest.lerp(peak,depth),b=outerA.lerp(innerA,depth)
            let c=outerB.lerp(innerB,depth),d=ear.lerp(tip,depth)
            let middle=b.lerp(c,t)
            return a.lerp(b,t).lerp(middle,t).lerp(middle.lerp(c.lerp(d,t),t),t)
        }

        func path(inset:Double,bend:Double=0) -> String {
            let xy=Self.xy
            let lift=Vec2(0,inset)
            let trim=(tip-ear).normalized*inset
            let outer="\(xy(crest+lift)) C \(xy(outerA+lift)) \(xy(outerB+trim)) \(xy(ear+trim))"
            let cut=" Q \(at(0.94,0.24)) \(at(1,0.49)) L \(at(0.96,0.52)) Q \(at(0.97,0.76)) \(xy(tip-trim-lift))"
            let body=outer+cut+" C \(xy(innerB-lift)) \(xy(innerA-lift)) \(xy(peak-lift))"
            guard bend != 0 else { return body }
            // Trace the part up the curvature of the hair. Both sides
            // turn together and overlap, including under the rim.
            let lower=peak.lerp(crest,0.35)+Vec2(bend,0)
            let upper=peak.lerp(crest,0.72)-Vec2(bend*0.52,0)
            return body+" C \(xy(lower)) \(xy(upper)) \(xy(crest+lift))"
        }
    }

    private func combedCrop(_ recession:Int) {
        let split=Double(part)+across*60
        let height=Double(recession)
        let wave=Double(hairWave)
        let high=6.0-0.65*wave
        let brow=112.0-2.3*height
        let fullLeft=part>=200
        let sides=wrappedOrbit ? [!fullLeft,fullLeft] : [true,false]
        let overlap=wrappedOrbit ? 4.0 : 1.0
        let bend=wrappedOrbit ? (fullLeft ? 1.0 : -1.0)*(16+wave*0.59) : 0
        for left in sides {
            let s=left ? 1.0 : -1.0
            let lit=facesLight(left)
            let outer=left ? 48.0 : 352.0
            let sideburn=left ? 91+across*67 : 309+across*44
            let end=left ? 203.0 : 203.0-48*across
            let span=split-sideburn
            // The fuller side rises off the part and rolls back over
            // itself. Mirror the peak along with the approved part.
            let full=left == (part>=200)
            let arch=(full ? 14.0 : 2.0)+wave
            let crown=CombSection(
                crest:Vec2(split+s*overlap,high),outerA:Vec2(split+(outer-split)*0.68,high-arch),
                outerB:Vec2(outer-16*s,70-arch),ear:Vec2(outer,176),
                peak:Vec2(split+s*overlap,brow),innerA:Vec2(split-span*0.56,116-4.4*height),
                innerB:Vec2(sideburn+s*(21-height),125-1.7*height),tip:Vec2(sideburn,end))
            let p=crown.at
            // The cast follows the receding corner and fades out
            // before it reaches the brow. Keep an unbroken ink rim.
            let start=p(0.01,0.92)
            let shade="\(start) C \(p(0.28,1.10)) \(p(0.58,1.15)) \(p(0.91,1.04))"
            put(castInk,shade+" Q \(p(0.61,0.79)) \(start)")
            let tone="#"+castInk
            lights[rows.count-1] = .ramp([(0,tone+"24"),(0.42,tone+(lit ? "89" : "AD")),(1,tone+"00")])
            put(edge,crown.path(inset:0,bend:bend))
            put(hair,crown.path(inset:comic ? 5 : 3,bend:bend))
            // Broad return, a cut just above the ear and a thin loose
            // edge at the part. Keep the darker half in local colour.
            let valley="\(p(0,0.80)) C \(p(0.36,0.32)) \(p(0.72,0.53)) \(p(0.98,0.91))"
            let fork=" L \(p(0.83,0.52)) Q \(p(0.97,0.57)) \(p(0.98,0.32))"
            put(root,valley+fork+" C \(p(0.58,0.12)) \(p(0.33,0.26)) \(p(0,0.80))")
            let tint="#"+root
            lights[rows.count-1] = .ramp([(0,tint+"34"),(0.6,tint+"AD"),(1,tint)])
            let roll="\(p(0.02,0.73)) C \(p(0.16,0.34)) \(p(0.42,0.28)) \(p(0.63,0.43))"
            let ridge=" Q \(p(0.52,0.34)) \(p(0.43,0.39)) L \(p(0.52,0.48))"
            put(lit ? sky : sheen,roll+ridge+" Q \(p(0.24,0.37)) \(p(0.02,0.73))")
            let lo=full ? 0.12 : 0.22
            let key=lit ? lustre : sheen
            let band="\(p(lo,0.34)) Q \(p(0.42,0.03)) \(p(0.75,0.24)) L \(p(0.60,0.20))"
            let tooth=" Q \(p(0.77,0.26)) \(p(0.81,0.34)) L \(p(0.58,0.27)) L \(p(0.64,0.33))"
            put(key,band+tooth+" Q \(p(0.4,0.19)) \(p(lo,0.34))")
            cel(lit ? sky : hair,comic ? 0.56 : 0.31)
            if wrappedOrbit && full {
                sweptPart(crown,bright:lit,wave:wave)
            } else if full {
                // Break the silhouette where the long lock springs
                // out of the part, and let its tapered end turn back.
                let y=high-arch-Double(max(0,hairWave))
                let a=CombSection.xy(Vec2(split-42*s,y-7))
                let b=CombSection.xy(Vec2(split-83*s,high+3))
                let c=CombSection.xy(Vec2(split-38*s,y+1))
                let flick="\(p(0.02,0.38)) Q \(a) \(b) Q \(c) \(p(0.14,0.48))"
                put(edge,flick+" Q \(p(0.09,0.33)) \(p(0.02,0.38))")
                put(lit ? sheen : hair,"\(p(0.05,0.31)) Q \(c) \(b) Q \(a) \(p(0.05,0.31))")
            }
            // Let the fringe bend away from the scalp without dragging
            // either sideburn. Keep the low tip above the eyes.
            let curtain=construction?.fringe == .curtain
            if full || curtain {
                let wisps=construction?.fringe == .wisps
                let width=curtain ? 0.48 : wisps ? 0.32 : 0.59
                let reach=curtain ? 1.36 : wisps ? 1.40 : 1.10
                let bend=width+wave*0.004
                let lip="\(p(0.01,0.66)) C \(p(0.10,0.99)) \(p(bend+0.05,0.89)) \(p(width,reach))"
                put(edge,lip+" Q \(p(bend+0.15,0.69)) \(p(0.01,0.66))")
                let fill="\(p(0.02,0.64)) C \(p(0.10,0.89)) \(p(bend,0.86)) \(p(width,reach-0.09))"
                put(hair,fill+" Q \(p(bend+0.11,0.69)) \(p(0.02,0.64))")
            }
            if anatomy?.hairEdge == .crop {
                sidePart(crown,full:full,bright:lit,profile:false)
            }
            silverLocks(left,point:p)
        }
    }

    /// A short cut has a moving edge over the ear. The root sits
    /// inside the broad crown, with a small contrast change instead
    /// of an ink line across the scalp. The two cubics separate on
    /// the way to the temple and meet at a single tapered tip.
    private func sidePart(_ crown:CombSection,full:Bool,bright:Bool,profile:Bool) {
        let s=crown.ear.x<crown.crest.x ? -1.0 : 1.0
        let wave=Double(hairWave),curl=max(0,wave)
        let parting=Double(length-247)*0.22
        let p=crown.point,xy=CombSection.xy
        let fullLift=full ? 5.5 : 0.0
        let strand=full ? 0.30 : 0.42
        let a=p(strand,0.24)
        let rise=p(0.54,-0.015)+Vec2(0,-fullLift-curl*0.75)
        let turn=p(0.83,-0.12)+Vec2(s*(fullLift+wave*0.8),-curl*0.33)
        let returnEdge=p(0.82,0.15)+Vec2(-s*(6+curl),0)
        let shoulder=p(0.58,0.29)
        let crest=full ? 0.985 : 0.93
        let tip=p(crest,-0.035)+Vec2(s*(4+wave*0.75),parting-5+fullLift)
        func ribbon(_ u:Double,_ v:Double) -> String {
            let b=xy(rise.lerp(shoulder,u)),c=xy(turn.lerp(returnEdge,u))
            let d=xy(turn.lerp(returnEdge,v)),e=xy(rise.lerp(shoulder,v))
            return "\(xy(a)) C \(b) \(c) \(xy(tip)) C \(d) \(e) \(xy(a))"
        }
        let first=rows.count
        put(edge,ribbon(0,1))
        let local=HexColor.mix(root,hair,0.58)
        lights[first] = .ramp([(0,local+"00"),(0.32,local+"AC"),(0.73,"#"+edge),(1,"#"+edge)])
        put(hair,ribbon(comic ? 0.20 : 0.11,0.88))
        let ink=HexColor.mix(hair,bright ? sheen : root,bright ? 0.52 : 0.21)
        lights[first+1] = .ramp([(0,"#"+hair),(0.29,ink),(0.72,"#"+hair),(1,local)])
        put(bright ? sheen : hair,ribbon(0.23,0.37))
        let spill=HexColor.mix(hair,bright ? sky : sheen,bright ? 0.84 : 0.68)
        lights[first+2] = .ramp([(0,spill+"00"),(0.26,spill+"94"),(0.57,spill),(1,spill+"00")])
        lock(first,Int(a.x.rounded()),Int(a.y.rounded()),Int(tip.x.rounded()),Int(tip.y.rounded()),
             max(8,(full ? 22 : 16)+hairWave))
        locks[locks.count-1].sidePart=true
        // Smaller breaks belong to the roots. Offset the two feet
        // instead of repeating little spikes all around the hairline.
        if !profile {
            let t=full ? 0.62 : 0.52
            let foot=p(t+0.12,1.085)
            let start=xy(p(t-0.16,0.83))
            let v=xy(foot+Vec2(s*(2+curl),0))
            let hook="\(start) Q \(xy(p(t+0.05,0.85))) \(v)"
            put(root,hook+" Q \(xy(p(t,0.96))) \(start)")
            let base=xy(p(t+0.04,0.84)),toe=xy(p(t+0.24,1.03))
            put(hair,"\(base) Q \(xy(p(t+0.16,0.95))) \(toe) Q \(xy(p(t+0.19,0.90))) \(base)")
        }
        if full,hairWave>1 {
            let start=xy(p(0.20,0.20)),x=xy(p(0.39,-0.10)+Vec2(0,-curl))
            let end=xy(p(0.73,-0.03)+Vec2(s*9,-4))
            let y=xy(p(0.66,-0.20)+Vec2(s*4,0))
            let arc="\(start) C \(x) \(y) \(end)"
            put(edge,arc+" C \(xy(p(0.65,-0.17))) \(xy(p(0.42,-0.14))) \(start)")
        }
    }

    // The raised lock starts inside the smaller half and rolls
    // over the broad half. A thick, closed wedge at the root reads
    // as a bald patch on silver hair, so return along the same flow.
    private func sweptPart(_ crown:CombSection,bright:Bool,wave:Double) {
        let p=crown.at,xy=CombSection.xy
        let side=crown.ear.x<crown.crest.x ? -1.0 : 1.0
        let a=crown.crest
        let spring=8+max(0,wave)*0.5
        if modelledPlanes {
            // Leave the part along its upward tangent. Keep the
            // crest round and join the outer sweep without a notch.
            let wide=min(0.54,0.35+wave*0.012)
            func roll(_ inset:Double) -> String {
                let height=spring+1.5-inset
                let bridge=a+Vec2(side*26,-height)
                let top=xy(a+Vec2(side*41,-height))
                let end=p(0.70-inset*0.011,0.085+inset*0.012)
                let toe=p(0.012+0.005*inset,0.54-0.021*inset)
                let r=xy(a+Vec2(side*8,-height))
                let root=xy(a+Vec2(-side*(7-inset),18))
                let sweep=p(wide,-0.022+inset*0.017)
                let peak="\(toe) C \(root) \(r) \(xy(bridge)) C \(top) \(sweep) \(end)"
                return peak+" C \(p(0.43,0.048+inset*0.018)) \(p(0.16,0.06+inset*0.011)) \(toe)"
            }
            let body=HexColor.mix(root,hair,0.69)
            put(edge,roll(0))
            lights[rows.count-1] = .ramp([(0,"#"+edge),(0.60,body),(1,body+"65")])
            put(hair,roll(2.4))
            let light=HexColor.mix(hair,bright ? sky : sheen,bright ? 0.50 : 0.31)
            lights[rows.count-1] = .ramp([(0,light),(0.29,light),(0.77,"#"+hair),(1,body)])
            return
        }
        let turn=a+Vec2(side*17,-spring)
        let lip=a+Vec2(side*(64+wave),-spring-3)
        let end=p(0.64,0.08)
        let start=p(0.015,0.53)
        let tip=xy(a+Vec2(-side*8,26))
        let ink="\(start) C \(tip) \(xy(turn)) \(xy(lip))"
        let rim=" Q \(p(0.45,0.015)) \(end) Q \(p(0.42,0.065)) \(p(0.24,0.115))"
        let crest=xy(a+Vec2(side*12,5))
        let arc=" Q \(crest) \(start)"
        put(edge,ink+rim+arc)
        let clr=HexColor.mix(root,hair,comic ? 0.34 : 0.68)
        let rimLight=HexColor.mix(hair,bright ? sky : sheen,bright ? 0.55 : 0.34)
        lights[rows.count-1] = .ramp([(0,"#"+edge),(0.21,clr),(0.56,clr),(1,clr+"34")])
        let tab=p(0.02,0.48)
        let flow="\(tab) Q \(xy(a+Vec2(side*4,-spring))) \(xy(lip))"
        put(hair,flow+" Q \(p(0.45,0.02)) \(p(0.56,0.08)) Q \(p(0.19,-0.03)) \(tab)")
        lights[rows.count-1] = .ramp([(0,rimLight),(0.27,rimLight),(0.71,"#"+hair),(1,clr)])
    }

    // The colour belongs to the follicle. The light changes its tint
    // and value, while the white area stays attached to the same
    // temple as the actor turns through the camera axis.
    private func silverLocks(_ left:Bool,point p:(Double,Double)->String) {
        guard let level=construction?.templeSilver,level>0 else { return }
        let strength=Double(level)/10
        let lit=facesLight(left)
        let fill=HexColor.mix(sky,"D6D9E0",lit ? 0.80 : 0.50)
        let silver=HexColor.mix(hair,fill,0.45+0.54*strength)
        let dark=HexColor.mix(root,silver,0.67)
        let light=HexColor.mix(silver,catchInk,lit ? 0.77 : 0.36)
        let foot=0.49-0.33*strength,top=0.81-0.24*strength
        let start=p(top-0.07,foot+0.12)
        let rim="\(start) Q \(p(0.82,foot-0.08)) \(p(0.98,foot+0.14)) L \(p(0.91,foot+0.17))"
        let tips=" Q \(p(0.98,0.66)) \(p(0.97,0.82)) L \(p(0.88,0.70)) L \(p(0.91,0.86))"
        let roots=" Q \(p(0.79,0.62)) \(p(top,0.59)) L \(p(top+0.15,0.52)) Q \(p(top+0.11,0.33)) \(start)"
        put(String(silver.dropFirst()),rim+tips+roots)
        let tones=[silver+"12",silver+"D6",silver,dark,dark]
        lights[rows.count-1] = .ramp(Array(zip(DirectorPortrait.templeStops,tones)))
        put(String(light.dropFirst()),"\(p(top,foot)) Q \(p(0.82,foot+0.08)) \(p(0.93,0.58)) Q \(p(0.82,foot+0.20)) \(p(top,foot))")
        put(String(dark.dropFirst()),"\(p(top+0.04,0.39)) Q \(p(0.86,0.47)) \(p(0.95,0.76)) Q \(p(0.85,0.53)) \(p(top+0.04,0.39))")
    }

    /// In profile the part sweeps across the skull and turns under at
    /// the temple. Follow the actor's cut and hairline, not the outline
    /// of a frontal fringe. Expose the ear and leave the orbit free.
    private func profileCrop() {
        let age=anatomy?.profileAge ?? 0
        let lift=anatomy?.profileHairline ?? max(0,4+age/3-(length-242)/6)
        let split=part+19
        let high=8+lift-(length-231)/3
        let fringe=min(171,max(96,158-6*lift+(length-247)/2))
        let low=fringe-18
        let w=min(20,max(-15,curl/2))
        let ledge=349+(length-241)/3-lift
        let seat=198-2*lift+(length-245)/3
        let temple=171+(part-200)/7+age
        let carry=split+(280-split)/3
        // The main clump overlaps the shadow behind the ear. The
        // forehead turn exposes the receding corner of a high cut.
        put(edge,"48 185 C 30 87 82 \(high+4) \(split-47) \(high) Q \(split) \(high-8) \(split+13) \(high+1) C \(ledge-20) \(high+7) \(ledge+19) \(low-62) \(ledge) \(fringe-13) L \(ledge-6) \(low) Q \(ledge-9) \(fringe) \(ledge-18) \(fringe+8) Q \(carry+36) \(low-22) \(temple+33) \(low+5) L \(temple) \(seat+10) Q 148 161 125 179 L 96 192 L 92 178 L 70 205 L 67 179")
        put(hair,"53 183 C 35 91 87 \(high+9) \(split-44) \(high+4) Q \(split+4) \(high-3) \(split+17) \(high+6) C \(ledge-5) \(high+14) \(ledge+9) \(low-43) \(ledge) \(low+1) L \(ledge-9) \(low-19) Q \(ledge-10) \(fringe-6) \(ledge-19) \(fringe-1) Q \(carry+35) \(low-37) \(temple+29) \(low-1) Q \(temple+8) \(low+9) \(temple-1) \(seat-5) Q 154 155 131 166 L 91 181 L 96 160 L 77 179 L 82 156")
        // Rear planes taper into the sideburn instead of tracing one
        // thick horizontal stripe all the way over the cranium.
        put(root,"57 181 Q 73 126 125 91 L 102 126 Q 167 66 \(split+1) \(high+27) Q 164 86 121 155 L 147 143 Q 107 176 78 189 L 89 166")
        put(sheen,"61 137 Q 86 \(high+19) \(split-17) \(high+6) Q \(split-46) \(high+18) 170 58 L 190 34 Q 116 55 80 136 L 98 89")
        stroke(edge,68,148,76,96,148,49,3)
        stroke(root,79,161,135,133,split-4,high+23,4)
        stroke(edge,160,153,183,99,split+1,high+31,3)
        stroke(sheen,124,147,153,97,split-3,high+32,5)
        stroke(shine,91,94,107,59,148,38,ink ? 4 : 5)
        stroke(shine,119,79,135,55,156,53,3)
        if lamp != .upperRight {
            stroke(catchInk,69,104,87,45,158,high+11,3)
        }
        // Rolling brush marks follow the front wave across the part.
        let rootY=high+14
        let tip=ledge-19+w/3
        put(root,"\(split-15) \(rootY+9) Q \(carry+50) \(rootY) \(tip) \(fringe-12) Q \(carry+40) \(low-41) \(temple+9) \(low+23) L \(temple+21) \(low-6) Q \(temple+6) \(low+1) 149 147 Q 166 90 \(split-15) \(rootY+9)")
        put(hair,"\(split-11) \(rootY-3) C \(split+30) \(high+12) \(tip-4) \(low-67) \(tip) \(fringe-7) Q \(carry+42) \(low-52) \(temple+19) \(low+7) L \(temple+29) \(low-16) L 160 131 Q 182 75 \(split-11) \(rootY-3)")
        put(sheen,"\(split-29) \(rootY+35) Q \(carry+9) \(high+2) \(tip-6) \(low-31) Q \(carry+2) \(rootY+14) \(split-4) \(rootY+38) L \(split+10) \(rootY+19)")
        stroke(root,split-14,rootY+9,carry+5,rootY-4,tip-4,low-25,3)
        stroke(shine,split+6,rootY+13,carry+14,rootY+4,tip-20,low-40,ink ? 3 : 5)
        stroke(edge,temple+2,seat-3,temple+5,low,carry+2,low-21,4)
        if lift<5 {
            let end=tip-11-lift
            put(hair,"\(carry-5) \(low-37) Q \(end+14) \(low-19) \(end) \(fringe+8) Q \(end-9) \(low-8) \(carry-5) \(low-37)")
            stroke(root,carry+5,low-24,end,low-15,end+1,fringe+5,2)
            stroke(hair,carry-2,low-19,end-8,low-11,end-11,fringe+10,3)
        }
        if anatomy?.hairEdge == .crop {
            let crown=CombSection(crest:Vec2(Double(split-47),Double(high)),
                outerA:Vec2(82,Double(high+4)),outerB:Vec2(30,87),ear:Vec2(48,185),
                peak:Vec2(Double(split),Double(low)),innerA:Vec2(190,91),
                innerB:Vec2(110,147),tip:Vec2(112,198))
            sidePart(crown,full:true,bright:lamp != .upperRight,profile:true)
        }
        if let grey=anatomy?.profileSilver,grey>0 {
            let salt=String(HexColor.mix("#"+hair,"#D9DEE5",0.46+Double(grey)*0.036).dropFirst())
            for i in 0...min(5,grey/2) {
                let x=temple-3-i*6,y=min(seat-4,177)-i*3
                stroke(salt,x,y,x+7,129,x+26+i*2,116-i*3,i%2==0 ? 4 : 2)
            }
        }
    }

    func cropped() {
        if profileInk { profileCrop();return }
        if washStyle {
            inkCrop()
            return
        }
        if comic,construction != nil {
            comicCrown()
            return
        }
        let x=part
        if back {
            put(hair,"51 161 Q 32 12 \(x) 7 Q 360 21 345 172 Q 330 207 309 222 L 312 204 Q 259 257 205 248 L 210 239 Q 143 257 90 206 L 98 224 Q 54 188 51 161")
            put(sheen,"53 147 Q 40 7 \(x) 8 Q 318 4 338 102 Q 258 72 189 126 L 218 86 Q 125 106 88 158 L 98 125")
            stroke(shine,84,81,140,28,195,31,5)
            stroke(root,162,124,261,51,320,97,5)
            stroke(sheen,87,167,93,184,111,201,4)
        } else {
            let tip=construction != nil ? 80+Int(across*76) : side ? 166 : 85
            put(edge,"48 184 Q 29 120 59 74 L 43 81 Q 78 21 183 7 L 164 -9 Q 300 -17 350 43 L 339 28 L 392 55 L 357 65 Q 381 95 352 149 L 328 124 L 334 166 Q \(x+48) 65 \(tip+24) 140 L \(tip) 233 L \(tip-22) 202 L 84 185 L 65 201")
            put(hair,"54 182 Q 28 86 105 49 L 70 58 Q 122 13 196 13 L 178 -4 Q 320 -7 352 50 L 371 55 L 344 59 Q 369 95 350 136 L 306 93 L 329 146 Q \(x+50) 47 \(tip+18) 138 L \(tip-3) 213 L \(tip-19) 192 L 86 176 L 65 187")
            put(sheen,"54 132 Q 99 20 227 9 L 193 33 Q 248 9 334 49 Q 242 30 158 94 L 178 66 Q 124 82 77 155 L 97 110")
            put(edge,"\(x+69) 54 Q 191 65 131 163 L 165 133 L 182 145 L 228 98 Q 309 83 339 127 Q 318 44 \(x+69) 54")
            put(hair,"\(x+66) 51 Q 180 71 144 148 L 182 106 L 171 139 Q 246 61 317 88 L 338 101 Q 305 36 \(x+66) 51")
            if construction==nil { stroke(shine,89,99,130,45,191,37,7) }
            stroke(edge,121,153,168,72,203,69,4)
            if construction==nil { stroke(shine,228,67,262,46,313,62,7) }
            put(root,"64 160 L 105 104 L 96 132 Q 130 90 162 82 L 114 132 L 131 124 L 106 164 L 87 186 L 81 165")
            put(hair,"69 158 L 108 115 L 98 142 L 145 95 L 109 148 L 90 166 L 92 150")
            put(sheen,"101 83 Q 153 18 208 24 L 181 35 L 203 34 Q 163 39 127 75 L 139 52")
            stroke(edge,152,140,179,88,252,69,3)
            stroke(root,262,68,330,53,347,111,5)
            stroke(sheen,213,85,251,69,283,73,6)
            if construction==nil {
                stroke(shine,246,29,271,23,298,34,3)
                stroke(shine,100,85,121,55,165,44,6)
                stroke(shine,130,73,140,65,148,62,3)
            }
            stroke(root,233,12,288,3,337,47,4)
            stroke(edge,56,98,83,50,146,31,3)
            if comic {
                for i in 0..<4 { stroke(edge,94+i*6,160,104+i*7,147,112+i*7,135,2) }
            }
            if side {
                let hinge=construction==nil ? 108 : 66+Int(across*42)
                put(root,"51 150 L \(hinge+18) 158 L \(hinge+24) 203 Q \(hinge-4) 166 \(hinge-16) 191 L \(hinge-13) 177 L 53 196")
                stroke(sheen,67,135,hinge-10,173,hinge+8,180,7)
            }
        }
    }
    func inkCrop() {
        let p=part,w=curl
        put(edge,"48 183 Q 28 107 92 68 L 48 92 C 89 9 168 6 \(p) 5 Q 338 -6 373 99 L 336 85 Q 377 142 346 193 Q 338 89 \(p+8) 116 Q 153 140 110 202 L 115 171 L 80 221")
        put(hair,"53 185 Q 29 108 126 56 L 63 86 Q 129 4 \(p) 9 Q 326 -5 365 91 L 314 66 Q 366 116 347 166 Q 330 91 \(p+8) 107 Q 166 134 113 184 L 125 149 L 86 204")
        if back {
            put(hair,"53 174 Q 99 48 \(p) 42 Q 333 29 345 168 Q 308 205 278 270 L 271 226 L 247 261 L 249 246 Q 210 279 \(181+w) 261 L 176 278 Q 152 235 112 214 L 111 242")
        } else {
            put(root,"\(p+42) 53 Q \(p-43) 98 131 179 Q 148 131 184 89 Q 147 107 89 167 Q 128 73 \(p+42) 53")
            put(hair,"\(p+41) 44 C \(p+22) 96 151 119 135 171 Q 146 137 182 106 Q 144 119 110 152 Q 119 87 \(p+41) 44")
            stroke(edge,p+29,86,154,145,150,183,3)
            stroke(hair,105,160,68,178,113+w/2,248,10)
        }
        put(sheen,"61 133 C 94 92 121 9 233 15 Q 299 14 351 79 Q 280 32 219 63 L 239 47 Q 180 64 98 113 L 119 86")
        stroke(edge,114,74,189,-39,293,24,3)
        stroke(root,318,73,378,145,346,194,4)
    }

    // Reserve unbroken black pools along the temples. Chisel the light
    // out in tapered strips, with its long axis following the hair part.
    func comicCrown() {
        let p=part
        if length<270 {
            let temple=76+Int(across*72)
            put(edge,"47 198 L 31 137 L 52 70 L 86 52 L 74 43 L \(p-58) 7 L \(p-22) 13 L \(p-16) -4 L 309 1 L 366 44 L 381 98 L 348 157 L 314 128 L 274 137 L \(temple+58) 111 L \(temple+24) 156 L \(temple+4) 222 L 83 186")
            put(hair,"52 172 L 42 129 L 69 65 L 121 56 L 89 45 L \(p-57) 16 L \(p+4) 25 L \(p-3) 5 L 299 9 Q 362 29 368 90 L 343 139 L 314 113 L 274 128 L \(temple+51) 95 L \(temple+10) 157 L \(temple) 200 L 62 169")
            if back {
                put(edge,"50 144 L 345 117 L 282 247 L 258 225 L 234 267 L 187 246 L 155 263 L 83 186")
                put(hair,"68 146 L 333 99 L 289 204 L 274 187 L 219 236 L 204 201 L 164 228 L 156 192 L 139 201")
            } else {
                put(edge,"\(p+58) 60 Q 331 42 334 148 L 309 129 L 285 154 L 293 134 L 258 146 L 272 123 L 204 113 L 173 140 L 177 121 L \(temple+4) 174")
                stroke(sheen,temple+4,148,173,71,p+77,63,10)
            }
        }
        if back {
            put(edge,"54 135 Q 162 35 348 107 L 326 216 L 295 174 L 281 207 L 245 172 L 217 205 L 208 176 L 137 214 L 149 172 L 81 229 L 85 162 L 54 186")
            put(edge,"53 121 C 53 45 135 4 209 10 Q 316 2 344 113 L 301 91 L 307 109 L 233 81 L 246 99 L 193 98 L 99 147 L 109 109 L 55 168")
            put(sheen,"52 117 Q 92 18 190 12 L 167 26 Q 265 -8 331 76 L 290 59 L 255 64 L 267 56 L 195 84 L 210 64 L 117 108 L 135 82 L 65 139")
            put(sheen,"69 135 L 118 58 L 105 106 L 156 77 L 141 102 L 220 72 L 192 92 L 291 73 L 321 101 L 270 98 L 282 110 L 212 106 L 164 149 L 172 120 L 126 145 L 128 118 L 82 161")
            stroke(shine,102,71,147,26,232,32,8)
            return
        }
        put(edge,"45 165 Q 53 53 176 25 L 147 37 Q 286 -14 349 113 L 283 77 L 306 104 Q 234 71 199 111 L 208 79 L 142 121 L 156 83 L 74 176 L 98 117")
        put(sheen,"47 142 Q 80 22 168 22 L 125 60 L 198 19 L 182 38 Q 300 -5 341 93 Q 294 50 230 61 L 272 41 Q 180 54 122 112 L 145 73 L 79 144 L 97 94")
        stroke(edge,151,65,190,24,p+66,12,5)
        for i in 0..<(length>370 ? 3 : 5) { stroke(edge,57+i*6,150+i*3,67+i*6,115+i*3,82+i*6,96+i*4,3) }
        stroke(edge,287,48,331,73,343,128,8)
    }

    // A gathered coil has a narrow neck behind the ears. Carry the ends
    // into a pair of long strokes instead of cutting a bob under the knot.
    func inkNape() {
        let e=length,w=curl
        let waist=length>370 ? 45 : 0
        put(edge,"46 164 C 38 34 131 12 185 13 C 280 2 355 63 351 169 C \(350-waist) 253 \(310+w) \(e-35) \(385+w) \(e) Q \(293+w) \(e-16) \(282-waist) \(e-69) Q 260 \(e-31) 247 \(e-6) Q 204 \(e-49) 113 \(e+3) Q 108 \(e-6) 115 \(e-28) C 89 \(e-8) \(58+w) \(e+7) \(9+w) \(e-9) C \(77+w) \(e-32) \(46+waist) 254 46 164")
        put(root,"49 166 C 39 41 130 15 189 14 C 290 5 352 70 347 167 C \(348-waist) 257 \(302+w) \(e-46) \(369+w) \(e-6) Q \(290+w) \(e-21) \(282-waist) \(e-78) Q 259 \(e-37) 247 \(e-11) Q 206 \(e-51) 116 \(e-3) Q 112 \(e-10) 120 \(e-39) Q 74 \(e+12) \(24+w) \(e-10) C \(89+w) \(e-40) \(48+waist) 251 49 166")
        put(hair,"344 144 C 329 236 \(343+w-waist) \(e-11) \(401+w) \(e-17) Q \(315+w) \(e-4) 308 \(e-103) L 313 \(e-28) Q 268 \(e-82) 292 152")
        stroke(sheen,334,156,306,e-65,354+w,e-27,4)
        stroke(edge,346,128,321-waist/2,e-32,381+w,e+9,2)
    }

    func inkHair() {
        let e=length,w=curl
        let split=min(258,max(149,part+Int(across*49)))
        if back {
            let n=length>370 ? 230 : e-31
            put(hair,"50 192 C 12 74 120 3 201 5 C 302 -1 382 93 339 218 C 317 \(n+19) 289 \(e-3) \(357+w) \(e+2) C \(257+w) \(e-13) 248 \(n-14) 219 \(n) L 194 \(e-12) Q 148 \(e-64) 171 \(n) C 131 \(n+55) \(122+w) \(e+12) \(25+w) \(e-4) Q 84 \(e-18) 50 192")
            for j in 0..<9 {
                let u=61+j*34,d=u-200
                let v=200+d/3+w/3
                put(j%3==0 ? edge : root,"\(u) \(67+abs(d)/3) C \(u+d/5) 185 \(v) \(n-37) \(v) \(n+19) Q \(u+d/4) 177 \(u) \(67+abs(d)/3)")
                stroke(sheen,u+6,66+abs(d)/3,u+d/3,164,v+7,n-16,j%3==0 ? 9 : 4)
            }
            put(sheen,"46 153 C 56 35 139 13 201 13 C 284 13 331 67 348 137 Q 323 96 265 99 L 276 86 Q 205 110 163 88 L 173 101 Q 119 83 79 134 L 92 100 Q 61 122 46 153")
            stroke(shine,61,122,100,33,179,44,4)
            stroke(shine,224,40,292,43,328,117,3)
            return
        }
        let t=106+Int(across*49)
        put(edge,"39 178 C 23 53 122 -6 \(split) 5 C 299 -1 386 83 345 207 C 334 163 \(split+47) 152 \(split) 113 C \(split-52) 152 \(t) 132 \(t-11) 220 L 61 247")
        put(hair,"42 175 C 21 61 123 -2 \(split) 9 C 298 0 374 78 345 189 Q 331 142 \(split) 99 C \(split-45) 136 \(t+5) 114 \(t-17) 218 L 61 236")
        let start=rows.count
        let rootX=side ? 67 : 55
        put(edge,"\(rootX) 117 C 5 183 \(72+w) \(e-34) \(4+w) \(e+4) C \(80+w) \(e-20) 61 228 88 163")
        put(hair,"\(rootX) 120 C 9 191 \(70+w) \(e-38) \(15+w) \(e-3) C \(72+w) \(e-31) 57 220 87 152")
        stroke(sheen,rootX-9,149,29,208,41+w,e-47,6)
        stroke(facesLight(true) ? lustre : sky,rootX-14,153,34,176,40,202,2)
        lock(start,rootX,145,25+w,e-16,54)
        put(hair,"51 127 C 30 209 \(124+w) \(e-62) \(61+w) \(e+11) C \(143+w) \(e-52) 64 199 107 123")
        stroke(root,74,143,56,231,101+w,e-38,9)
        stroke(edge,50,138,16,242,19+w,e-12,2)
        stroke(sheen,90,170,79,227,114+w,e-50,3)
        if side {
            temple(-1,root:t+7,tip:t+w/3,bottom:326)
        } else {
            for s in [-1,1] { temple(s,root:200+s*92,tip:200+s*93+w/3,bottom:e-4) }
        }
        // The two broad strokes tuck around the parted roots. A few
        // independent filaments cross the forehead below the hairline.
        put(root,"\(split) 50 C \(split-20) 129 \(t-13) 147 \(t-24) 217 C \(t-69) 108 \(split-116) 119 \(split) 50")
        put(hair,"\(split+3) 36 C \(split-11) 129 \(t-34) 144 \(t-32) 212 Q \(t-28) 147 \(t+4) 126 Q \(t-42) 148 \(t-55) 192 C \(t-61) 105 \(split-65) 65 \(split+3) 36")
        put(root,"\(split-3) 65 Q \(split+30) 153 344 175 Q 314 156 307 128 L 329 142 Q 318 69 \(split-3) 65")
        put(hair,"\(split-3) 56 Q \(split+26) 144 328 166 Q 297 137 280 106 Q 306 129 339 135 Q 320 49 \(split-3) 56")
        switch construction?.fringe {
        case .wisps:
            brokenFringe(split,t,open:false,compact:true)
        case .curtain:
            brokenFringe(split,t,open:true)
        default:
            put(hair,"\(split+13) 67 Q \(split+11) 160 \(t-3) 173 Q \(split-19) 144 \(split-23) 74")
            stroke(root,split+8,81,split+3,170,t-14,184,3)
        }
        if partedCrown { return }
        put(hair,"47 134 C 47 80 125 14 186 11 C 313 0 360 105 344 180 Q 321 130 \(split+7) 93 L \(split-38) 121 Q \(split-33) 114 \(split-27) 96 C \(t+19) 133 \(t-13) 127 \(t-23) 175 L \(t-40) 150 Q 76 179 82 226")
        put(sheen,"42 176 Q 39 24 190 10 C 283 7 343 79 343 135 Q 298 95 257 95 L 266 103 Q \(split-28) 69 \(split-80) 114 Q 170 95 183 83 Q 132 103 87 157 L 104 127 Q 63 162 45 218")
        stroke(edge,52,140,55,10,split-9,2,2)
        put(sheen,"50 157 Q 73 28 216 21 Q 310 21 336 118 Q 302 103 258 108 L 270 117 Q 236 95 209 99 Q 166 105 137 130 L 149 112 Q 99 133 72 184 L 75 157 Q 58 189 55 213")
        // On a turn the near temple rolls toward the viewer. Expose
        // more of the dark roots and shorten the trailing reflection.
        let arc=side ? "51 205 C 68 101 142 76 204 73 Q 289 51 338 164" :
            "56 199 C 74 109 149 89 204 85 Q 289 57 338 164"
        let fringe=side ? 0 : 8
        put(hair,arc+" Q 293 \(139+fringe/2) \(split+3) \(100+fringe) C 183 \(128+fringe/2) 120 139 97 182 L 103 161 Q 75 185 68 242")
        // Let the sections overlap the lower edge of the reflection.
        // Both ends tuck into the projected hairline, above the eyelids.
        let tail=side ? t-8 : t-20
        put(hair,"\(split+2) 58 C \(split-32) 102 \(tail+15) 91 \(tail-18) 174 Q \(tail-4) 120 \(tail+36) 109 L \(tail+9) 129 Q \(split-18) 102 \(split+2) 58")
        put(sheen,"\(split-5) 61 C \(split-22) 112 \(tail) 107 \(tail-9) 169 C \(tail+4) 112 \(split-36) 112 \(split-5) 61")
        stroke(root,tail+1,156,tail+39,119,split-12,99,4)
        stroke(sheen,split+9,82,split+29,114,328,142,5)
        // A loose pair slips past the edge of the fringe. Let the thin
        // strand cross the thick one only near the free end.
        let hook=split-52+w/4
        put(edge,"\(split-2) 87 Q \(split-7) 136 \(hook-6) 154 Q \(split-17) 137 \(split-2) 87")
        put(hair,"\(split-1) 89 Q \(split+7) 128 \(split-27) 171 Q \(split-5) 129 \(split-1) 89")
        // Broken dry-brush tails follow the outer contour to the ear.
        stroke(facesLight(false) ? sky : sheen,330,114,352,149,344,195,3)
        stroke(root,317,137,356,170,342,227,2)
        stroke(edge,311,68,367,111,355,229,2)
        stroke(hair,split-48,16,306,-28,344,120,2)
    }

    var knotX:Int { side ? (washStyle ? 166-Int(64*across) : 135) : 200 }
    func inkKnot() {
        let x=knotX
        put(edge,"\(x-84) 74 C \(x-111) 38 \(x-62) -49 \(x-13) -28 C \(x+53) -52 \(x+91) 23 \(x+61) 54 Q \(x+6) 19 \(x-84) 74")
        put(hair,"\(x-82) 68 C \(x-103) 32 \(x-49) -43 \(x-15) -22 C \(x+51) -45 \(x+86) 23 \(x+58) 48 Q \(x-1) 9 \(x-82) 68")
        put(root,"\(x-69) 53 C \(x-23) -19 \(x+37) -10 \(x+61) 46 Q \(x-9) 14 \(x-69) 53")
        put(sheen,"\(x-82) 50 Q \(x-49) -41 \(x-14) -21 L \(x+6) -25 Q \(x+32) -25 \(x+48) 7 Q \(x+21) -12 \(x+6) -4 Q \(x+4) -25 \(x-82) 50")
        stroke(shine,x-66,23,x-34,-17,x-7,-15,3)
        stroke(sheen,x-43,46,x+5,-21,x+53,26,5)
        stroke(edge,x-72,48,x-30,-72,x+36,-5,2)
        stroke(root,x-80,80,x-16,19,x+64,55,9)
        stroke(glow,x-80,78,x-16,15,x+64,54,4)
        stroke(shine,x-74,73,x-48,53,x-15,50,2)
    }

    // Metal is an explicit story colour. Anchor the pin to the coil and
    // carry the head of the pin around to the other side on a rear view.
    func hairpin(_ metal:String) {
        let x=knotX,dir=back ? -1 : 1
        func X(_ n:Int) -> Int { x+n*dir }
        put(edge,"\(X(-113)) 22 L \(X(100)) 59 L \(X(-115)) 34")
        put(metal,"\(X(-112)) 25 L \(X(94)) 58 L \(X(-114)) 31")
        put(metal,"\(X(-86)) 32 Q \(X(-118)) 33 \(X(-110)) 2 Q \(X(-84)) 6 \(X(-86)) 32 Q \(X(-72)) 3 \(X(-57)) 18 Q \(X(-60)) 38 \(X(-86)) 32 Q \(X(-80)) 59 \(X(-108)) 56 Q \(X(-107)) 35 \(X(-86)) 32")
        oval(edge,X(-86),31,11,11)
        oval(pearl,X(-86),31,8,8)
        stroke(metal,X(-109),28,X(-110),70,X(-96),107,5)
        oval(metal,X(-96),109,5,8)
        oval(pearl,X(-97),107,2,3)
    }

    func knot() {
        let x=knotX
        put(edge,"\(x-75) 66 C \(x-110) 27 \(x-70) -24 \(x-18) -24 C \(x+48) -37 \(x+87) 24 \(x+68) 61 Q \(x-10) 10 \(x-75) 66")
        put(hair,"\(x-72) 60 C \(x-104) 21 \(x-62) -22 \(x-14) -20 C \(x+67) -23 \(x+66) 47 \(x+62) 54 Q \(x-13) 7 \(x-72) 60")
        put(sheen,"\(x-77) 37 C \(x-72) -22 \(x+1) -37 \(x+43) -1 Q \(x+7) -19 \(x-11) -8 L \(x+7) -9 Q \(x-31) 0 \(x-52) 31 L \(x-46) 14")
        stroke(root,x-58,45,x-8,-45,x+61,21,7)
        stroke(shine,x-71,25,x-47,-11,x-16,-9,3)
        stroke(hair,x-85,31,x-41,-51,x+39,-10,2)
        stroke(edge,x-76,54,x-12,-2,x+69,44,8)
        stroke(glow,x-77,50,x-12,-4,x+69,42,5)
        stroke(shine,x-53,30,x-27,16,x-3,18,3)
        if back {
            stroke(edge,x-69,66,x-34,6,x+65,47,6)
        }
    }

    /// A single loose lock owns its outline, core, reflected colour and
    /// tapered filament. Its four paths share one root and one flex value.
    func temple(_ s:Int,root x:Int,tip u:Int,bottom b:Int) {
        let start=rows.count
        let k=x+s*31,v=u+s*33
        put(edge,"\(x) 116 C \(k+s*15) 157 \(v) \(b-60) \(u) \(b) C \(v+s*16) \(b-52) \(k+s*16) 163 \(k) 106")
        put(hair,"\(x+s*3) 111 C \(k+s*17) 155 \(v+s*3) \(b-60) \(u+s*6) \(b-12) C \(v+s*10) \(b-61) \(k+s*19) 169 \(k-s*2) 113")
        let reflection=construction != nil && facesLight(s<0) ? sky : sheen
        stroke(reflection,x+s*26,144,k+s*18,194,v-s*12,b-45,4)
        stroke(edge,x+s*9,123,k+s*15,185,u-s*6,b-9,2)
        lock(start,x+s*16,127,u+s*8,b-14,ink ? 42 : 28)
    }

    // Broken reflection over the convex side of the skull. The abrupt
    // stops describe lock boundaries, the long runs describe hair flow.
    func reflection() {
        guard !partedCrown else { return }
        put(hair,"50 164 Q 53 40 184 20 Q 306 13 344 130 Q 286 91 240 86 L 249 98 Q 189 79 157 113 L 167 97 Q 95 135 86 180 L 81 164 L 59 194")
        put(sheen,"46 175 C 40 88 102 13 188 13 Q 265 9 316 81 Q 286 58 245 62 L 269 78 Q 226 58 213 63 Q 167 79 142 114 L 153 90 Q 119 105 90 158 L 101 127 L 67 180 L 68 151 Q 52 165 48 197")
        if construction==nil {
            put(shine,"62 121 Q 76 84 117 68 L 100 82 L 107 81 L 88 97 L 90 90 Q 76 96 62 121")
            put(shine,"116 68 Q 136 53 157 54 L 143 58 L 145 61 L 130 62 L 134 59")
            stroke(shine,59,137,78,110,90,109,2)
            stroke(hair,55,155,82,117,128,90,3)
            stroke(shine,94,104,97,99,102,98,3)
            stroke(hair,108,72,135,49,171,38,2)
            stroke(shine,110,50,130,24,179,18,3)
            stroke(sheen,147,102,173,71,209,69,6)
            stroke(hair,117,91,145,60,165,58,2)
            stroke(shine,93,75,108,63,122,58,4)
            stroke(shine,127,57,141,48,148,47,4)
            stroke(hair,228,49,269,54,301,87,3)
            stroke(shine,263,75,282,79,296,93,5)
            stroke(shine,293,95,301,101,303,107,3)
        }
        let coil=construction != nil && length>370
        if !coil { stroke(root,171,109,201,59,225,54,3) }
        if !side && !comic {
            // Carry the dark fringe under the broken line of reflected light.
            put(hair,"115 139 Q 148 89 182 83 L 167 99 Q 211 56 249 74 Q 287 84 312 129 L 282 108 L 295 130 Q 261 118 231 96 L 201 118 L 209 102 Q 153 124 115 139")
        }
        if coil {
            // The coil covers the middle of the crown. Carry the sky
            // reflection below its rim and taper it into the far temple.
            put(sheen,"97 117 Q 141 52 211 49 Q 265 43 307 92 Q 268 67 218 87 L 228 77 Q 177 83 132 118 L 148 96")
        } else if !side && !comic {
            stroke(sheen,160,100,204,56,236,71,4)
        }
    }

    // Two sides of a lock share the same depth along its fall. The
    // open portion between any two parameters is itself a cubic. Taking
    // both rails from that interval keeps the paint off the outline even
    // when a curl reverses direction. Width vanishes at the two ends.
    private struct FringeCurve {
        let a,b,c,d:Vec2
        let shoulder,tail:Double

        func section(_ start:Double,_ end:Double,centre:Double,spread:Double) -> String {
            func xy(_ p:Vec2) -> String {
                let x=(p.x*100).rounded()/100,y=(p.y*100).rounded()/100
                return "\(x) \(y)"
            }
            func handles(_ f:Double) -> (Vec2,Vec2) {
                let q=b+Vec2(shoulder*f,0),r=c+Vec2(tail*f,0)
                func blossom(_ u:Double,_ v:Double,_ t:Double) -> Vec2 {
                    let ab=a.lerp(q,u),bc=q.lerp(r,u),cd=r.lerp(d,u)
                    return ab.lerp(bc,v).lerp(bc.lerp(cd,v),t)
                }
                return (blossom(start,start,end),blossom(start,end,end))
            }
            func axis(_ t:Double) -> Vec2 {
                let q=b+Vec2(shoulder*centre,0),r=c+Vec2(tail*centre,0)
                let ab=a.lerp(q,t),bc=q.lerp(r,t),cd=r.lerp(d,t)
                return ab.lerp(bc,t).lerp(bc.lerp(cd,t),t)
            }
            let (l,m)=handles(centre-spread),(r,s)=handles(centre+spread)
            let p=xy(axis(start))
            return "\(p) C \(xy(l)) \(xy(m)) \(xy(axis(end))) C \(xy(s)) \(xy(r)) \(p)"
        }
    }

    // Widen the mass under the crown, then turn the strand around the
    // forehead. The near side projects farther from the part. Long wisps
    // can cross a brow, but the lash has to read through every gust.
    private func brokenFringe(_ split:Int,_ temple:Int,open:Bool,compact:Bool=false) {
        let middle=200+Int(across*84)
        let seam=(split*3+middle*2)/5
        let near=max(58,seam-temple+8),far=max(52,334-seam)
        let wave=hairWave,drift=(curl-(ink ? 13 : 0))/4
        let low=min(171,lashTop(eyeTop)-13)
        let sweep=(part-200)/5
        func curve(_ x:Int,_ y:Int,_ w:Int,_ taper:Int,_ bow:Int,_ kick:Int) -> FringeCurve {
            let start=seam+(x-seam)*2/5
            // Start within the scalp even at the widest off-centre part.
            let a=Vec2(Double(min(266,max(137,start))),30)
            let end=Vec2(Double(x),Double(y))
            let b=a.lerp(end,0.31)+Vec2(Double(bow),-7)
            let c=a.lerp(end,0.76)+Vec2(Double(kick),2)
            return FringeCurve(a:a,b:b,c:c,d:end,shoulder:Double(w),tail:Double(taper))
        }
        func mass(_ path:FringeCurve,_ lit:Bool,glint:Bool) {
            let dark=comic ? edge : root
            put(dark,path.section(0,1,centre:0,spread:1))
            let rim=comic ? 0.73 : ink ? 0.92 : 0.85
            put(hair,path.section(0.07,comic ? 0.92 : ink ? 0.968 : 0.956,centre:lit ? -0.047 : 0.047,spread:rim))
            if !comic {
                // Use a native cel edge for the turning plane. Keep
                // translucent paint confined to the narrow gleam.
                let shade=HexColor.mix(hair,root,lit ? 0.22 : ink ? 0.34 : 0.40)
                cel(String(shade.dropFirst()),lit ? 0.83 : 0.72)
            }
            if glint {
                let pigment=lit ? sky : sheen
                put(pigment,path.section(0.36,0.83,centre:lit ? -0.45 : 0.45,spread:0.19))
                let glint="#"+pigment,high="#"+(lit ? lustre : sky)
                lights[rows.count-1] = .ramp([(0,glint+"00"),(0.49,glint+"A0"),(0.61,high+"CC"),
                                             (0.73,glint+"BD"),(1,glint+"00")])
            }
        }
        let left=facesLight(true),right=facesLight(false)
        if !open {
            // The under-lock bridges the part. An uneven interval of
            // exposed skin separates each of the two larger wings.
            if !compact {
                let wing=curve(temple-12+drift,low+6,47,35,-17-wave,-11+wave)
                mass(wing,left,glint:true)
                let farWing=curve(seam+far+drift/2,low-15,40,23,10+wave,7-wave)
                mass(farWing,right,glint:true)
                let parting=curve(seam+far/6,low-34+sweep/2,35,25,-9,4+wave)
                mass(parting,right,glint:false)
            }
            let nearTip=seam-near*3/5+drift
            mass(curve(nearTip,low-11+wave/2,39,27,-14+wave,16+wave/2),left,glint:!compact)
            let farTip=seam+far*3/5+drift/2
            mass(curve(farTip,low-20-wave/2,31,19,14+wave,-10),right,glint:!compact)
            // Two single brush lines, each emerging from a larger section.
            let fine=curve(nearTip-12,low+1,2,1,-18+wave,4+wave)
            put(edge,fine.section(0.32,1,centre:0,spread:1))
            let faint=curve(farTip+9,low-6,3,1,4+wave,-8-wave)
            put(root,faint.section(0.41,1,centre:0,spread:1))
        }
        let bent=seam-(open ? near*2/5 : near/6)+drift+wave/3
        let lock=curve(bent,low,open ? 15 : 28,open ? 7 : 16,
                       10+wave/2,open ? 23+wave : 13+wave)
        let first=rows.count
        mass(lock,left,glint:true)
        // Peel one tapered stroke away from the lower edge. Bind it
        // with the parent mass so the split cannot trail by a frame.
        let spur=curve(bent+(open ? 18 : -15),low-(open ? 7 : 9),3,1,14,17+wave)
        put(edge,spur.section(0.28,1,centre:0,spread:1))
        if side {
            self.lock(first,Int(lock.a.x),Int(lock.a.y),bent,low,open ? 31 : 26)
        }
    }

    func partedFringe(_ style:DirectorPortrait.ThreeQuarter.Fringe,_ split:Int,_ templeX:Int) {
        if style == .wisps {
            brokenFringe(split,templeX,open:false)
        } else {
            let u=templeX-4,fall=split-17
            put(edge,"\(split) 59 C \(split-4) 156 \(u-17) 144 \(u-31) 225 L \(u-44) 205 Q \(u-57) 81 \(split-12) 39")
            put(hair,"\(split) 52 C \(split-19) 134 \(u-9) 151 \(u-34) 211 Q \(u-43) 170 \(u-23) 122 L \(u-43) 157 Q \(u-2) 53 \(split-9) 46")
            put(root,"\(split) 60 Q \(split+3) 119 \(fall-35) 165 L \(fall-10) 113 Q \(fall-38) 151 \(u-11) 186 Q \(fall-49) 132 \(split-4) 53")
            put(hair,"\(split-2) 56 Q \(split) 103 \(fall-26) 147 L \(fall-7) 97 Q \(fall-22) 132 \(u+8) 161 Q \(fall-32) 118 \(split-9) 48")
            brokenFringe(split,templeX,open:true)
            put(edge,"\(split-4) 55 Q \(split+20) 126 310 145 L 283 117 Q 311 160 371 179 Q 344 152 328 105 Q 321 45 \(split-4) 55")
            put(hair,"\(split-4) 48 Q \(split+23) 123 294 136 L 256 84 Q 325 157 356 172 Q 343 131 318 93 Q 289 36 \(split-4) 48")
            stroke(sheen,split+2,56,293,58,325,121,11)
            stroke(shine,289,81,308,91,314,106,4)
            stroke(edge,split+18,92,291,133,343,155,3)
            stroke(hair,286,69,322,163,375,175,2)
            stroke(shine,u-21,140,u-6,113,u+1,111,3)
        }
    }

    static func sweepFlex(comic:Bool) -> Int { comic ? 15 : 22 }

    /// A short, loose sweep over the brow. Each side of the outline
    /// shares the same height curve. The inset and sheen are sections
    /// of that same cubic, so their tips turn with the rest of the lock.
    private func browSweep(_ split:Int,_ bridge:Int) {
        let tipY=min(168,lashTop(eyeTop)-17)
        let tipX=bridge-8+hairWave/3
        let x=Double(split-5),y=34.0
        let rootPoint=Vec2(x,y)
        let turn=Vec2(x+14,82)
        let roll=Vec2(Double(bridge+30+hairWave),Double(tipY-28))
        let end=Vec2(Double(tipX),Double(tipY))
        let first=rows.count
        func at(_ t:Double) -> Vec2 {
            let a=rootPoint.lerp(turn,t),b=turn.lerp(roll,t),c=roll.lerp(end,t)
            return a.lerp(b,t).lerp(b.lerp(c,t),t)
        }
        func tangent(_ t:Double) -> Vec2 {
            let a=(turn-rootPoint).lerp(roll-turn,t)
            return a.lerp((roll-turn).lerp(end-roll,t),t)
        }
        func point(_ p:Vec2,_ dx:Double=0) -> String {
            let u=((p.x+dx)*100).rounded()/100,v=(p.y*100).rounded()/100
            return "\(u) \(v)"
        }
        func ribbon(_ pigment:String,_ a:Double,_ b:Double,
                    _ lo:Vec2,_ hi:Vec2) {
            let start=point(at(a)),tip=point(at(b))
            let c=at(a)+tangent(a)*(b-a),d=at(b)-tangent(b)*(b-a)
            let down="\(start) C \(point(c,lo.x)) \(point(d,lo.y)) \(tip)"
            put(pigment,down+" C \(point(d,hi.y)) \(point(c,hi.x)) \(start)")
        }
        let lit=facesLight(false)
        let nib:Double=comic ? 6 : ink ? 2 : 3
        ribbon(comic ? edge : root,0,1,Vec2(-22,-11),Vec2(13,9))
        ribbon(hair,0.035,0.925,Vec2(-22+nib,-10+nib),Vec2(12,8))
        let gleam=lit ? sky : sheen
        // Use a true sub-curve of the asymmetric outer rails. An
        // absolute offset would approach the ink as the tip tapers.
        let curve=FringeCurve(a:rootPoint,b:turn+Vec2(-4.5,0),c:roll+Vec2(-1,0),d:end,
                              shoulder:17.5,tail:10)
        put(sheen,curve.section(0.34,0.81,centre:0.37,spread:0.21))
        let base="#"+sheen,shine="#"+gleam
        lights[rows.count-1] = .ramp([(0,base),(0.29,base),(0.30,shine),(0.53,shine),(0.54,base),(1,base)])
        // A finer stroke peels away from the underside, ending above
        // the longer lock. Retain a clear gap to the lash on a blink.
        let a=point(at(0.30),-8),b=point(at(0.85),-29)
        let c=at(0.53),d=at(0.73)
        put(root,"\(a) C \(point(c,-15)) \(point(d,-14)) \(b) C \(point(d,-10)) \(point(c,-10)) \(a)")
        // Front views already use all three slots on longer locks.
        if side { lock(first,split-5,34,tipX,tipY,Self.sweepFlex(comic:comic)) }
    }

    func sweptFringe(_ split:Int,_ t:Int) {
        // The fringe follows two different sweeps from the same part.
        // Shorter strands float above a larger, darker underdrawing.
        put(root,"\(split+10) 42 C \(split-3) 122 \(t+24) 125 \(t-7) 212 Q \(t-12) 183 \(t+9) 140 Q \(t-32) 187 \(t-52) 173 Q \(t-16) 76 \(split+10) 42")
        put(hair,"\(split+6) 39 C \(split-12) 117 \(t+15) 122 \(t-4) 197 Q \(t-4) 161 \(t+31) 122 Q \(t+12) 139 \(t-52) 174 Q \(t-18) 60 \(split+6) 39")
        stroke(sheen,split-13,61,t+17,91,t+4,157,10)
        stroke(edge,t+2,107,t-15,139,t-26,190,2)
        stroke(edge,t+42,115,t+9,162,t+3,206,2)
        let m=construction != nil ? 174+Int(across*78) : side ? 207 : 174
        if construction != nil {
            browSweep(split,m)
        } else {
            put(root,"\(split-1) 56 C \(split+15) 111 \(m+40) 141 \(m-10) 187 Q \(m+24) 146 \(m+26) 119 L \(m-21) 161 Q \(split+2) 91 \(split-1) 56")
            put(hair,"\(split-4) 43 C \(split+24) 86 \(m+41) 136 \(m) 175 Q \(m+28) 129 \(m+28) 101 L \(m-9) 144 Q \(split-17) 85 \(split-4) 43")
            stroke(sheen,split-3,57,split-4,108,m-4,135,7)
            stroke(line,split+4,80,m+49,128,m-1,185,2)
        }
        let f=side ? 351 : 316
        put(edge,"\(split-3) 51 Q \(split-4) 138 \(f) 184 Q \(f-22) 159 \(f-30) 132 Q \(f-11) 160 \(f+24) 176 C \(f-7) 135 359 49 \(split-3) 51")
        put(hair,"\(split) 41 Q \(split+4) 132 \(f-6) 176 Q \(f-34) 143 \(f-44) 103 Q \(f-23) 154 \(f+16) 170 C \(f-12) 116 362 62 \(split) 41")
        put(sheen,"\(split+10) 42 Q 314 40 \(f+5) 142 Q \(f-25) 92 \(f-48) 91 L \(f-31) 111 Q \(f-62) 74 \(split+10) 42")
        stroke(root,split+7,61,f-92,111,f-21,150,6)
        stroke(edge,split+16,87,f-75,153,f-11,182,2)
        stroke(hair,f-40,87,f+1,184,f+35,174,2)
        stroke(shine,f-61,78,f-44,86,f-35,102,5)
        stroke(shine,f-32,101,f-23,109,f-21,117,3)
    }

    func hairMass() {
        if length<270,profileNape,anatomy?.hairEdge == .crop || hairWave != 0 {
            profileCrop()
            return
        }
        if length<270 {
            if hairWave>=0 { cropped() }
            if hairWave != 0 { shapedCrop() }
            if back { backLocks() }
            return
        }
        if hairWave != 0 || combedLocks { shapedCrown(); return }
        if washStyle { inkHair(); return }
        let a=part,w=curl,end=length
        if back {
            put(hair,"49 184 C 32 77 115 4 \(a) 10 Q 341 6 348 159 C 342 225 \(337+w) \(end-10) \(360+w) \(end-8) Q 319 \(end-20) 310 \(end-68) L 308 \(end-11) L 268 \(end-43) Q 251 \(end-3) 231 \(end+8) Q 230 \(end-18) 218 \(end-21) L 194 \(end+4) L 167 \(end-35) L 122 \(end+6) L 127 \(end-57) Q 86 \(end+3) \(36+w) \(end-7) Q 62 \(end-46) 49 184")
            put(sheen,"60 201 Q 24 53 \(a) 15 Q 307 26 341 119 Q 304 104 287 77 L 310 122 Q 258 90 240 95 Q 209 134 145 158 L 153 146 L 93 193 L 98 169")
            for i in 0..<7 {
                let u=69+43*i
                let d=i%2==0 ? 12 : -17
                let tip=end-26-i*9%25
                put(i%2==0 ? root : sheen,"\(u) 131 Q \(u+d*2) 220 \(u+w+d) \(tip) Q \(u+d) 212 \(u) 131")
                stroke(edge,u+7,164,u+d+7,261,u+w+d+12,tip+10,comic ? 5 : 2)
            }
            if comic,construction != nil { comicCrown() }
            stroke(shine,86,119,118,57,185,69,6)
            stroke(shine,190,68,216,66,242,79,4)
            stroke(sheen,248,209,276,274,262,end-20,5)
            return
        }
        let split=construction != nil ? min(271,a+Int(across*53)) : side ? min(260,a+30) : a
        let templeX=construction != nil ? 105+Int(across*65) : side ? 165 : 99
        // One uninterrupted crown underlies the locks. Its lower edge
        // becomes the cast shadow on the forehead.
        put(edge,"42 198 C 28 93 77 19 165 8 Q 228 -8 279 30 C 336 44 364 126 349 186 Q 290 140 \(split) 88 Q 120 142 99 205 Q 68 244 47 249")
        put(hair,"45 197 C 35 88 79 24 169 12 Q 230 -3 271 33 C 329 45 353 120 347 156 Q 290 135 \(split) 78 Q 130 126 92 199 L 53 241")
        put(sheen,"51 143 Q 60 22 176 11 Q 265 1 310 67 Q 281 48 256 47 L 287 71 Q 224 36 177 67 Q 119 86 67 149 L 83 110")
        stroke(root,141,22,185,1,239,24,3)
        stroke(shine,69,81,105,19,162,18,3)
        stroke(edge,107,35,172,-14,241,17,2)
        stroke(hair,177,15,237,-15,284,38,3)
        if side {
            put(root,"50 156 C 42 204 78 \(end-49) \(14+w) \(end-2) C \(69+w) \(end-1) 105 300 113 164")
            put(hair,"53 141 C 78 254 \(41+w) \(end-34) \(21+w) \(end-5) Q 52 \(end-10) 77 \(end-46) Q 66 \(end-17) 53 \(end+3) C 103 \(end-42) 76 207 106 121")
            put(hair,"99 244 Q 103 296 \(177+w) \(end-10) Q 144 \(end-8) 115 \(end-35) L 133 \(end-3) Q 82 \(end-28) 99 244")
            stroke(sheen,98,260,97,end-51,125,end-26,8)
            stroke(sheen,59,122,68,173,61,201,6)
            stroke(shine,54,135,58,148,56,167,3)
            stroke(edge,77,175,103,end-31,32+w,end+3,3)
            stroke(hair,87,209,102,end-2,161+w,end-6,3)
            temple(-1,root:templeX+13,tip:templeX+8+w/3,bottom:294)
        } else {
            for s in [-1,1] {
                let sideX=200+s*144,tip=200+s*180+w
                put(hair,"\(sideX) 132 C \(sideX-s*10) 244 \(tip-s*29) \(end-23) \(tip) \(end-7) Q \(sideX) \(end-12) \(sideX-s*22) \(end-69) L \(sideX-s*17) \(end-23) C \(sideX-s*48) \(end-68) \(sideX-s*15) 188 \(sideX-s*32) 107")
                stroke(sheen,sideX-s*7,144,sideX-s*8,234,tip-s*35,end-35,8)
                stroke(edge,sideX-s*15,182,sideX-s*20,end-28,tip,end-4,3)
                stroke(shine,sideX,154,sideX-s*2,175,sideX,208,3)
                temple(s,root:200+s*92,tip:200+s*86+w/3,bottom:end-20)
            }
        }
        if let style=construction?.fringe,style != .sweep {
            partedFringe(style,split,templeX)
        } else {
            sweptFringe(split,templeX)
        }
        if comic,construction != nil { comicCrown() } else { reflection() }
        let loose=rows.count
        put(root,"45 143 C 40 221 \(72+w) \(end-39) \(12+w) \(end+7) C \(49+w) \(end-37) 34 229 38 178 Q 37 152 45 143")
        put(hair,"44 147 C 40 223 \(67+w) \(end-35) \(15+w) \(end+2) C \(58+w) \(end-41) 30 194 44 147")
        let glint=construction != nil && facesLight(true) ? sky : sheen
        stroke(glint,42,157,39,221,42+w/2,end-55,3)
        lock(loose,42,176,25+w,end-11,46)
        stroke(edge,46,130,17,196,30+w,end-41,2)
        stroke(hair,57,209,46+w,end-18,3+w,end-16,2)
        if side,construction==nil {
            stroke(edge,314,84,345,156,377,172,ink ? 2 : 1)
        } else {
            stroke(edge,342,111,377,243,363+w,end-40,ink ? 2 : 1)
        }
        if ink {
            stroke(edge,60,132,29,235,10+w,end,2)
            stroke(edge,68,188,42,end,7+w,end-10,3)
            stroke(edge,a-8,6,123,-8,51,103,2)
        } else if comic {
            put(edge,"70 101 L 104 56 L 92 87 L 137 59 L 90 118 L 94 92 L 62 146")
        }
    }

    func drawEyes() {
        if side,construction != nil {
            let mid=200+Int(84*across)
            // Reserve the combined inner corners plus the stage-space
            // clearance of both eyes, even on a 76-unit head at 42°.
            let clearance=max(0,anatomy?.eyeWidth ?? 0)/2 + ((anatomy?.faceWidth ?? 0)<0 ? 1 : 0)
            let distance=max((ink ? 39 : 37)+clearance,Int(Double(57+spacing)*cos(turn)))
            let far=mid+distance
            eye(mid-distance,-1)
            let start=rows.count
            eye(far,1)
            // Draft both lids at the same scale. Recede the entire far
            // socket including its fold, pupil, glint and movable brow.
            let centre=Vec2(Double(far),212)
            let projection=AffineTransform.scale(1-0.61*across,1-0.15*across)
            farEye=(start..<rows.count,.translation(centre-Vec2(0,2))*projection*AffineTransform.translation(-centre))
        } else if side { eye(268+spacing/2,-1) }
        else {
            // The lash can extend past the tear duct. Reserve one unit
            // of ink padding per eye at the smallest supported face size.
            let clearance=max(0,anatomy?.eyeWidth ?? 0)*7/10
            let distance=max(57+spacing,(ink ? 50 : 48)+clearance)
            eye(200-distance,-1)
            eye(200+distance,1)
        }
    }

    func paint(speaking:Bool) {
        base()
        if !back {
            face()
            if !speaking { mouth(0,silent:profileInk) }
            if construction != nil { drawEyes() }
        }
        let start=rows.count
        if !back,length<270,let lift=construction?.hairline,lift>0 {
            combedCrop(lift)
        } else {
            hairMass()
            crownFlow()
            if (construction?.templeSilver ?? 0)>0 {
                let seam=Double(part)+across*43
                for left in [true,false] {
                    let end=left ? 102+across*58 : 298+across*38
                    let section=CrownSection(part:seam,temple:left ? 54 : 346,fringe:end)
                    silverLocks(left,point:section.point)
                }
            }
        }
        if length>370 {
            if washStyle { inkKnot() } else { knot() }
            if let pin=construction?.hairpin { hairpin(pin) }
        }
        hairRanges.append(start..<rows.count)
        // Legacy speech guides address the final contours of the head.
        if !back,construction==nil { drawEyes() }
    }
}

extension DirectorPortrait {
    /// Work in the same sRGB luma units as the art director. A fixed
    /// warm wash can be brighter than a dark complexion. Retain its
    /// hue but bound its value relative to this actor's own light side.
    static func faceTones(base:String,pigment:String,warm:String,graphic:Bool,diffuse:Bool,
                          bounce:Int) -> (dark:String,reflected:String) {
        guard let skin=DirectorCelPaint.rgb(base),let tint=DirectorCelPaint.rgb(pigment),
              let fill=DirectorCelPaint.rgb(warm) else { return (base,base) }
        func value(_ c:[Int]) -> Int { 2126*c[0]+7152*c[1]+722*c[2] }
        func blend(_ a:[Int],_ b:[Int],_ amount:Int) -> [Int] {
            zip(a,b).map { ($0*(100-amount)+$1*amount+50)/100 }
        }
        let target=value(skin)*(graphic ? 71 : 82)/100
        let level=max(1,value(tint))
        let shadow=tint.map { $0*min(target,level)/level }
        let dark=diffuse ? blend(skin,shadow,graphic ? 33 : 52) : shadow
        // The reflected patch belongs to the shadow family. Use the
        // base colour as a fallback if the scene's fill is too dark.
        let cap=zip(skin,fill).map { min($0,$1) }
        let light=value(cap)>value(dark) ? cap : skin
        let reflected=blend(dark,light,diffuse ? 34 : bounce)
        func rgb(_ c:[Int]) -> String { String(DirectorCelPaint.colour(c).dropFirst()) }
        return (rgb(dark),rgb(reflected))
    }

    // A small pool of reflected colour at the outer cheek leaves a
    // continuous shadow from socket to jaw. The old full-width wash
    // remains readable on previously painted heads.
    static func cheekPad(_ tone:String,alpha:String) -> Gradient {
        let pad=Vec2(0.5,0.5)
        return .ramp([(0,tone+alpha),(0.48,tone+"49"),(1,tone+"00")],
                     from:pad,to:pad,radius:0.5)
    }

    static func cheekBounce(shadow:String,warm:String,right:Bool) -> Gradient {
        let centre=Vec2(right ? 0.934 : 0.066,0.64)
        return .ramp([(0,warm),(0.18,warm),(0.36,warm),(0.94,shadow),(1,shadow)],
                     from:centre,to:centre,radius:0.135)
    }

    // Shared with the final art sampler. Keep the light off the lash line.
    static let bounce=(start:0.43,peak:0.59,end:0.71)
    static func cheekWash(shadow:String,warm:String) -> Gradient {
        .ramp([(0,shadow),(bounce.start,shadow),(bounce.peak,warm),(bounce.end,shadow),(1,shadow)])
    }

    // The drawing pen and visibility checks recognize the same lid tones.
    static let classicLid=[0.0,0.71,0.73,0.88,0.896,1]
    static let projectedLid=[0.0,0.755,0.775,0.90,0.916,1]
    static let partingStops=[0.0,0.32,0.54,0.59,1]
    static let templeStops=[0.0,0.32,0.58,0.76,1]
    static let archedLid=[0.0,0.767,0.787,0.89,0.906,1]
    /// When the lids meet, the return edge of the open lash must become
    /// the underside of one stroke. Squashing the old outline leaves the
    /// lower lash pointing back through the upper one. Work in the signed
    /// span between tear duct and temple, including a foreshortened eye.
    struct LidContact {
        private let nose,temple:Vec2
        private let height,centre,weight:Double
        private let wingEnd:Int
        private let mature:Bool

        init?(art:VectorArt,group:DirectorPart.EyeGroup,shutter:IrisShutter) {
            let i=group.first
            guard i>=2 else { return nil }
            let ink=VectorArt(shapes:Array(art.shapes[(i-2)...(i+1)]))
            let kind=ink.pointTopology
            guard kind[3]=="MCCCCZ",
                  case .move(let a)=ink.shapes[3].commands[0],
                  case .cubic(_,_,let b)=ink.shapes[3].commands[2],
                  abs(b.x-a.x)>1 else { return nil }
            // Match only the contours built by PortraitPen.lid. Older
            // drawings and hand-bound eyes keep their own articulation.
            switch kind[2] {
            case "MLLQLLLLLLZ": wingEnd=0
            case "MCCQQQQLQCQQZ": wingEnd=8
            case "MCCQQCQQZ","MCCLQCQQZ": wingEnd=4
            default: return nil
            }
            mature=kind[0]=="MQQQZ" && kind[1]=="MQQZ"
            guard mature || (kind[0]=="MCCCCZ" && kind[1]=="MCCCCZ"),
                  case .cubic(_,_,let white)=ink.shapes[3].commands[1] else { return nil }
            nose=a
            temple=b
            height=shutter.opening.bounds.height
            centre=shutter.opening.bounds.center.y
            if case .cubic(_,_,let lash)=ink.shapes[2].commands[1] {
                weight=min(0.145*height,max(0.083*height,0.06*height+(white.y-lash.y)*0.5))
            } else { weight=0.17*height }
        }

        // A relaxed lid closes on a downward bow, a smiling one on an
        // upward bow. The last visible sliver of white must meet the
        // centre of that ink, including on interpolated exposures.
        func closureAxis(_ lids:FilmAgentStory.LidMotion,open:Double,blend:Double) -> Double {
            let smile=min(1,max(0,lids.smile))
            let apex=centre+height*(0.26-0.35*smile)
            return open+(apex-open)*blend
        }

        struct Mark {
            let rest,smile:Vec2
            let pressure:Double
            func pose(_ open:Vec2,_ lids:FilmAgentStory.LidMotion,whiteAxis:Double?=nil) -> Vec2 {
                let t=lids.closure
                guard t>0 else { return open }
                let target=rest.lerp(smile,min(1,max(0,lids.smile)))
                guard t<1 else { return target }
                let fold=t*t*t
                let mid=open-Vec2(0,pressure*(4*t*(1-t)))
                guard let whiteAxis else { return mid.lerp(target,fold) }
                // The white and the lash share one squeeze. Independently
                // turning the stroke too early uncovers a dark triangle
                // at the tear duct on the first frame after a blink.
                let seam=Vec2(open.x,whiteAxis)
                return mid.lerp(seam,fold)+(target-seam)*(fold*fold)
            }
        }

        /// A single quadratic guides both edges. For its cubic handles
        /// use the tangent at the corresponding endpoint. The pressure
        /// is independent of the height of the remaining white.
        func mark(_ ref:PointRef,at point:Vec2,relative:Int) -> Mark? {
            let handle=ref.role != .anchor
            let slant=max(-height*0.20,min(height*0.20,(temple.y-nose.y)*0.56))
            func p(_ u:Double,_ pen:Double,_ correction:Double=0,_ pressure:Double=0) -> Mark {
                let x=nose.x+u*(temple.x-nose.x)
                let mid=centre+slant*(u-0.5)+pen*weight
                let t=min(1,max(0,u))
                let bow=4*t*(1-t)+correction
                return Mark(rest:Vec2(x,mid+height*(0.12+0.14*bow)),
                            smile:Vec2(x,mid+height*(0.12-0.21*bow)),pressure:pressure*weight)
            }
            func segment(_ a:Double,_ z:Double,_ from:Double,_ to:Double,_ quad:Bool=false,
                         _ pressure:Double=0) -> Mark {
                guard handle else { return p(z,to,0,pressure) }
                let t=quad ? 0.5 : ref.role == .controlOut ? 1.0/3 : 2.0/3
                let delta=z-a
                let correction=delta*delta*(quad ? 1 : 4.0/9)
                return p(a+delta*t,from+(to-from)*t,correction,pressure)
            }
            let c=ref.command
            if relative<0 {
                let upper=relative == -2
                let left=upper ? 0.06 : 0.32
                let right=upper ? 0.90 : 0.97
                let level=upper ? -2.85 : 1.92
                let middle=(left+right)*0.5
                let width=mature ? 0.51 : 0.22
                if c==0 { return p(left,level) }
                if mature {
                    if !upper || c==3 {
                        let out=c==1
                        let pen=handle ? level+(out ? -1 : 1)*width*2 : level
                        return segment(out ? left : right,out ? right : left,pen,pen,true)
                    }
                    return c==1 ? segment(left,middle,level,level-width,true)
                                : segment(middle,right,level-width,level,true)
                }
                switch c {
                case 1: return segment(left,middle,level,level-width)
                case 2: return segment(middle,right,level-width,level)
                case 3: return segment(right,middle,level,level+width)
                default: return segment(middle,left,level+width,level)
                }
            }
            guard relative==0 else { return nil }
            if c==0 { return p(0,0) }
            if wingEnd==0 {
                // Graphic eyes have one corner cut and no separate
                // flicks. Walk their return lines back in order.
                switch c {
                case 1: return p(0.13,-0.30,0,0.14)
                case 2: return p(0.32,-0.47,0,0.36)
                case 3: return segment(0.32,0.79,-0.47,-0.72,true,0.39)
                case 4: return p(1.12,-1.16,0,0.34)
                case 5: return p(0.97,0.41)
                case 6: return p(0.80,0.60)
                case 7: return p(0.64,0.57)
                case 8: return p(0.42,0.43)
                default: return p(0.19,0.24)
                }
            }
            if c==1 { return segment(0,0.5,0,-0.48,false,0.44) }
            if c==2 { return segment(0.5,1,-0.48,-0.65,false,0.54) }
            if c<=wingEnd {
                // Preserve the artist's number and reach of flicks. Swing
                // them around the outer corner instead of flattening them.
                let u=(point.x-nose.x)/(temple.x-nose.x)
                if c==wingEnd { return handle ? p(1.04,0.24) : p(0.97,0.49) }
                if wingEnd==4 { return handle ? p(u,-0.78) : p(u,-1.54,0,0.42) }
                switch c {
                case 3: return handle ? p(u,-0.88) : p(u,-2.05,0,0.48)
                case 4: return handle ? p(u,-1.15) : p(u,-0.51)
                case 5: return handle ? p(u,-0.63) : p(u,-1.19,0,0.33)
                case 6: return handle ? p(u,-0.43) : p(u,0.02)
                default: return p(u,0.11)
                }
            }
            switch c-wingEnd {
            case 1: return segment(0.97,0.69,0.49,0.69)
            case 2: return segment(0.69,0.42,0.69,0.39,true)
            default: return segment(0.42,0,0.39,0,true)
            }
        }
    }

    /// Draw the intermediate blink inside the unscaled eye, before the
    /// common lid transform. Keep the existing contours editable, including
    /// a fully obscured reflection, without inserting a mask layer.
    struct IrisShutter {
        let opening:DirectorDrawing.Speaking.PupilTravel.Aperture
        let light:Vec2
        init?(art:VectorArt,eye:DirectorPart.EyeGroup) {
            guard eye.eye==5,eye.pupil==3,let range=eye.range(in:art) else { return nil }
            let ink=VectorArt(shapes:Array(art.shapes[range].prefix(eye.eye)))
            guard let aperture=DirectorDrawing.Speaking.PupilTravel.Aperture(art:ink,count:3) else { return nil }
            opening=aperture
            let glint=VectorArt(shapes:[ink.shapes[4]])
            light=Rect.bounding(points:PointEditing.points(in:glint).map(\.position)).center
        }

        /// Projection of the four-arc white in the eye's own coordinates.
        /// The chord through both corners separates the upper and lower
        /// cubics, even after mirroring and foreshortening.
        struct Section {
            private let shutter:IrisShutter
            private let root:Vec2
            private let slope,pressure:Double
            private let diameter:Double

            init?(_ shutter:IrisShutter,white:VectorShape,portrait:DirectorPortrait,iris:Rect) {
                let path=white.commands
                guard path.count==6,case .move(let a)=path[0],
                      case .cubic(_,_,let b)=path[2],case .cubic(_,_,let bottom)=path[3],
                      abs(b.x-a.x)>1 else { return nil }
                let m=(b.y-a.y)/(b.x-a.x)
                let depth=bottom.y-a.y-m*(bottom.x-a.x)
                guard depth>0.01 else { return nil }
                root=a
                slope=m
                self.shutter=shutter
                let eye=shutter.opening.bounds
                pressure=min(0.74,0.23*eye.height/depth)
                // fitGaze builds a small safe core for the binocular
                // solver. A painted globe sits behind the lids. Do not
                // make the entire globe fit inside that clearance strip.
                // Use a single physical diameter for all three moving
                // colours. The two lids crop it at each exposure below.
                let mature=Double(portrait.threeQuarter?.maturity ?? 0)
                let size=Double(portrait.irisSize)
                let wash=portrait.style == .ink
                let amount=(wash ? 0.905 : 0.98)+size*0.016-mature*0.009
                let full=amount*eye.height
                let limit=min(1.47,0.63*eye.width/max(0.001,iris.width))
                diameter=portrait.style == .comic ? 1 : max(1,min(limit,full/max(0.001,iris.height)))
            }

            // One affine contraction of both lower arcs fixes the corners
            // and preserves their common tangent. A bell-shaped displacement
            // applied separately at each handle can buckle a smiling lid.
            func cheek(_ point:Vec2,_ lids:FilmAgentStory.LidMotion) -> Double {
                let depth=point.y-root.y-slope*(point.x-root.x)
                return max(0,depth)*pressure*min(1,max(0,lids.smile))*(1-lids.closure)
            }

            // A vertical section through the convex hull of the sampled
            // lid arcs lies inside the actual white. Move its lower end by
            // exactly the same transform as the ink. The iris changes its
            // visible footprint, without scaling every colour into an oval.
            func visible(_ point:Vec2,layer:Int,iris:Rect,travel:Vec2,
                         lids:FilmAgentStory.LidMotion,scale:Double,fold:Double) -> Vec2 {
                let eye=shutter.opening
                let blink=lids.closure
                var paint=point
                if layer==4 && blink>0 {
                    // Retrace the paired glint to the same interior point.
                    // The bright reflection is covered before the pupil.
                    let t=min(1,blink/0.57)
                    let centre=iris.center.lerp(shutter.light,0.60)
                    paint=point.lerp(centre,t*t*(3-2*t))
                }
                var q=paint+travel
                // Expand from the measured centre after gaze, retaining
                // room on both sides even at the limit of a saccade.
                // Stretch by a common amount on both sides so a pupil
                // never shifts just because a corner got closer.
                if diameter>1 {
                    let axis=iris.center.x+travel.x
                    let edge=min(axis-eye.bounds.minX,eye.bounds.maxX-axis)
                    let radius=iris.width*0.5
                    let allowed=(edge-0.06*eye.bounds.width)/max(0.001,radius)
                    q.x+=(paint.x-iris.center.x)*max(0,min(allowed,diameter)-1)
                }
                let h=eye.bounds.height
                let exposure=max(0.09,scale*(1-fold))
                let v=paint.y-iris.center.y
                // Undo the common lid projection before trimming the
                // globe. The upper edge passes the pupil first. Let the
                // iris follow a small fraction of a rising cheek.
                let rise=h*(0.14*blink+0.055*min(1,max(0,lids.smile))*(1-blink))
                // Looking down exposes a crescent above the iris, even
                // when the upper lid follows it. With a fixed maximum
                // diameter the opposing edges can both be cropped, erasing
                // the direction. Limit expansion on the trailing arc only.
                // Let the moving lid cover that crescent in a true blink.
                var gain=diameter/exposure
                if gain>1,v*travel.y<0 {
                    let radius=iris.height*0.5
                    let room=h*0.46-abs(travel.y)
                    let stop=max(1,room/max(0.001,radius))
                    let turn=min(1,abs(travel.y)/(0.055*h))*(1-blink)
                    gain-=turn*max(0,gain-stop)
                }
                let y=q.y+v*(gain-1)-rise
                var top=eye.bounds.minY,bottom=eye.bounds.maxY
                for edge in eye.edges where abs(edge.inward.y)>1e-8 {
                    let dx=(q.x-eye.center.x)*edge.inward.x
                    let limit=eye.center.y-(edge.reach+edge.room+dx)/edge.inward.y
                    if edge.inward.y>0 { top=max(top,limit) }
                    else { bottom=min(bottom,limit) }
                }
                bottom-=cheek(Vec2(q.x,bottom),lids)
                let gap=max(0,bottom-top)
                let band=layer==2 ? 0.012 : layer==3 ? 0.062 : 0.14
                let inset=min(gap*band,eye.fittedInset*(layer==2 ? 0.38 : layer==3 ? 1.4 : 2.8))
                return Vec2(q.x,min(bottom-inset,max(top+inset,y)))
            }
        }

        // A smile pushes up the lower lid from the cheek. Use the
        // unpadded, foreshortened white for both eyes. Lift the middle
        // of its lower edge, keeping the canthi and upper lid anchored.
        func cheekLift(_ point:Vec2,lids:FilmAgentStory.LidMotion,pigment:Bool=false) -> Double {
            guard lids.smile>0,lids.closure<1 else { return 0 }
            let box=opening.bounds
            let x=2*(point.x-box.center.x)/box.width
            let y=max(0,min(1,(point.y-box.minY)/box.height))
            let peak=0.24*box.height*min(1,lids.smile)*(1-lids.closure)
            let lift=peak*max(0,1-x*x)*y*y
            guard pigment,lift>0 else { return lift }

            // The cheek pushes the skin, not the eyeball. Each lower
            // chord bounds the white from inside. Even if every control
            // rose by peak, the part above that translated chord would
            // still be safe. Measure at the current gaze, including turns.
            var depth=Double.infinity
            for edge in opening.edges where edge.inward.y < -1e-8 {
                let gap=edge.room+edge.reach+(point-opening.center).dot(edge.inward)
                depth=min(depth,gap / -edge.inward.y)
            }
            // Returning the entire gap would pin both the pigment and
            // the dark rim to the same chord. Spend at most 55% so they
            // stay distinct. Fade to the shutter as the lids close.
            let room=0.55*(depth+lift-peak-0.08)
            guard room.isFinite,room>0 else { return lift }
            // Share the recovery with the entire socket. Taking all
            // the pressure off the sides flattens the lower arc.
            return lift-(1-lids.closure)*room*tanh(lift/(3*room))
        }

        func exposed(_ point:Vec2,layer:Int,iris:Rect,travel:Vec2,closure:Double,margin:Double=0.5) -> Vec2 {
            let radius=iris.height*0.5
            // The top lid reaches the light before the lower iris.
            // Collapse every handle into the same moving point.
            if layer==4 {
                let t=min(1,closure/0.74)
                let fade=t*t*(3-2*t)
                let stop=Vec2(light.x,iris.center.y-radius*0.53)
                return point.lerp(stop,fade)+travel
            }
            // The upper lid travels farther. Keep the middle of the
            // pupil closer to its original height until the lid crosses it.
            let v=point.y-iris.center.y
            let descent=radius*0.52*closure
            let magnification=1/max(0.32,1-closure)
            let target=(v-descent)*magnification-v
            let q=point+travel
            let inset=margin*(layer==2 ? 0.32 : 0.82)
            var delta=target
            for edge in opening.edges where edge.inward.y*target<0 {
                let space=edge.reach+edge.room+(q-opening.center).dot(edge.inward)-inset
                let bound = -max(0,space)/edge.inward.y
                delta=target<0 ? max(delta,bound) : min(delta,bound)
            }
            return q+Vec2(0,delta)
        }
    }

    /// A strict side eye sits at the end of the measured head. The silent
    /// rig keeps it there. Dialogue detaches those same paths into an eye
    /// layer. Pose both in local coordinates, before the vertical lid scale.
    struct ProfileEye {
        let centre:Vec2
        let corner:Double
        let span:Double
        let height:Double
        let iris:Vec2
        let opening:DirectorDrawing.Speaking.PupilTravel.Aperture
        let graphic:Bool

        init?(_ head:DirectorPart?) {
            guard let head,let model=head.portrait,model.threeQuarter==nil,
                  model.view == .right || model.view == .left,
                  let group=head.profileEye ?? head.eyeGroups?.first,
                  group.eye==5,group.brow==1,group.pupil==3,
                  let range=group.range(in:head.art),range.upperBound==head.art.shapes.count,
                  let (eye,_)=group.boxes(in:head.art),
                  head.art.shapes[group.first+1].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid else { return nil }
            let socket=VectorArt(shapes:Array(head.art.shapes[range].prefix(5)))
            let outline=socket.pointTopology
            guard ["MQQLLLQQQZ","MQQQQLQQQQZ"].contains(outline[0]),outline[1]=="MQQQQZ",
                  case .move(let tip)=socket.shapes[0].commands.first,
                  case .move(let tail)=socket.shapes[1].commands.first,
                  let aperture=DirectorDrawing.Speaking.PupilTravel.Aperture(art:socket,count:3) else { return nil }
            centre=eye.center
            corner=tail.x
            span=tip.x-tail.x
            height=eye.height-2
            graphic=outline[0]=="MQQLLLQQQZ"
            opening=aperture
            iris=aperture.center
        }

        // Match the profileLid command stream. Its last three curves
        // double back around the open sclera. On closure they form the
        // continuous underside of one tapered lash. The signed span
        // accounts for reflected actors. Y includes the lid's 8% scale.
        private func closedLash(_ ref:PointRef) -> Vec2 {
            func p(_ x:Double,_ y:Double) -> Vec2 {
                Vec2(corner+span*x,centre.y+height*y)
            }
            let handle=ref.role != .anchor
            let tip=p(1,-0.55)
            switch ref.command {
            case 0: return tip
            case 1: return handle ? p(0.77,0.30) : p(0.57,0.30)
            case 2: return handle ? p(0.30,0.30) : p(0.04,-0.92)
            default: break
            }
            let lower=graphic ? 6 : 7
            switch ref.command-lower {
            // Retrace the lower lash on the way back. Preserving the
            // order of these handles prevents a black wedge on reopening.
            case 0: return handle ? p(0.27,1.72) : p(0.67,1.12)
            case 1: return handle ? p(0.27,1.72) : p(0.02,0.45)
            case 2: return handle ? p(0.58,2.72) : tip
            default: break
            }
            if graphic {
                switch ref.command {
                case 3: return p(-0.06,-1.24)
                case 4: return p(-0.19,-1.71)
                default: return p(0.02,0.45)
                }
            }
            switch ref.command {
            case 3: return handle ? p(-0.10,-1.68) : p(-0.23,-2.90)
            case 4: return handle ? p(-0.14,-1.07) : p(-0.06,-0.61)
            case 5: return p(-0.29,-1.58)
            default: return handle ? p(-0.16,-0.03) : p(0.02,0.45)
            }
        }

        /// In profile the iris projects as a tall ellipse near the
        /// nose. Compensate for the common vertical lid scale, then
        /// trim each arc against the convex white before projecting.
        /// Keep part of the trailing edge visible during a downcast
        /// gaze, so that narrowing the lid does not erase the look.
        private func exposed(_ paint:Vec2,slot:Int,glance:Vec2,scale:Double,closure:Double) -> Vec2 {
            let q=paint+glance
            guard scale<0.999,closure<1 else { return q }
            let v=paint-iris
            let openingGain=min(2.75,1/max(0.08,scale))
            let depth=(openingGain-1)*(1-closure*closure)
            let toward=glance.y*v.y>=0
            let trail=min(1,abs(glance.y)/max(0.001,0.072*opening.bounds.height))
            let gain=depth*(toward ? 1 : 1-0.85*trail)
            // The corneal reflection follows the iris for a fraction
            // of its travel and is covered by the descending lash first.
            let lift=slot==4 ? min(gain,0.22) : gain
            let squeeze=min(1,depth*0.9)
            let x=q.x-v.x*(slot==4 ? 0.29 : 0.11)*squeeze
            let y=q.y+v.y*lift
            var low=opening.bounds.minY,high=opening.bounds.maxY
            let safe=opening.fittedInset
            for edge in opening.edges where abs(edge.inward.y)>1e-8 {
                let dx=(x-iris.x)*edge.inward.x
                let stop=iris.y+(safe-edge.reach-edge.room-dx)/edge.inward.y
                if edge.inward.y>0 { low=max(low,stop) }
                else { high=min(high,stop) }
            }
            return low<high ? Vec2(x,max(low,min(high,y))) : q
        }

        func point(_ position:Vec2,ref:PointRef,slot:Int,glance:Vec2,closure:Double,scale:Double) -> Vec2 {
            let t=min(1,max(0,closure))
            let fold=t*t*t
            if slot==0 {
                return t==0 ? position : position.lerp(closedLash(ref),fold*t*t)
            }
            var q=position
            if slot==4 {
                // The reflection vanishes before the bottom of the iris.
                let f=min(1,t/0.64)
                q=q.lerp(iris,f*f*(3-2*f))
            }
            if slot>=2 { q=exposed(q,slot:slot,glance:glance,scale:scale,closure:t) }
            // One common squeeze keeps the iris and highlight inside the
            // sclera even on the interpolated frames next to full closure.
            if fold>0 { q.y += (centre.y-q.y)*fold }
            return q
        }

        /// Compose with dialogue's existing, independently timed gaze before
        /// the eye layer is scaled. Keep the original keys at both cuts.
        func blink(_ layer:inout Layer,closures:[Int:Double],cuts:[Range<Int>],clock:FrameClock) throws {
            guard let art=layer.art else { return }
            let points=PointEditing.points(in:art)
            guard let first=points.firstIndex(where:{ $0.ref.shape==2 }) else { return }
            let rest=points.map(\.position)
            let source=layer.pointAnimation ?? VectorPointAnimation(art:art)
            var track=source
            var keys=Dictionary(uniqueKeysWithValues:source.keys.map { ($0.time,$0) })
            for cut in cuts where !cut.isEmpty {
                for f in cut {
                    let t=closures[f] ?? 0
                    let prev=f>cut.lowerBound ? closures[f-1] ?? 0 : 0
                    let next=f+1<cut.upperBound ? closures[f+1] ?? 0 : 0
                    // Even a dialogue track without a gaze key needs a
                    // rest key on the far side of a held eye closure.
                    let boundary=f==cut.lowerBound || f==cut.upperBound-1
                    let time=clock.seconds(f)
                    let aperture=layer.anim.scaleY.value(at:time)
                    // Preserve the transition back to the uncovered eye.
                    if !boundary && prev==t && t==next && t==0 && aperture>=0.999 &&
                       layer.anim.scaleY.value(at:clock.seconds(f-1))>=0.999 &&
                       layer.anim.scaleY.value(at:clock.seconds(f+1))>=0.999 { continue }
                    try Task.checkCancellation()
                    var key=keys[time] ?? VectorPointKey(time:time,positions:source.positions(at:time) ?? rest,
                                                        easing:.linear,hold:f==cut.upperBound-1)
                    if t>0 || aperture<0.999 {
                        let delta=key.positions[first]-rest[first]
                        key.positions=points.map {
                            point($0.position,ref:$0.ref,slot:$0.ref.shape,glance:delta,closure:t,scale:aperture)
                        }
                    }
                    keys[time]=key
                }
            }
            track.keys=keys.values.sorted { $0.time<$1.time }
            try track.validate(for:art)
            layer.pointAnimation=track
        }
    }

    // The same ink is used by the painter and the visibility probe.
    // Preserve the dark core and the narrow reflected strip in both.
    static func pupilWash(dark:String,sky:String,base:String) -> Gradient {
        let core=HexColor.mix(dark,"#100C20",0.67)
        return .ramp([(0,dark),(0.14,dark),(0.22,sky),(0.27,sky),
                      (0.31,core),(0.60,core),(0.79,base),(1,dark)],
                     from:Vec2(0.48,0),to:Vec2(0.52,1))
    }

    // Anchor reflections in iris space for both the far eye and a blink.
    static let irisCenter=Vec2(0.5,0.18)
    static let irisRadius=0.82
    static func irisLight(_ base:String,graphic:Bool) -> Gradient? {
        guard let rgb=DirectorCelPaint.rgb(base) else { return nil }
        func mix(_ target:[Int],_ weight:Int) -> String {
            DirectorCelPaint.colour(zip(rgb,target).map { ($0*(100-weight)+$1*weight+50)/100 })
        }
        let dark=mix([20,17,44],graphic ? 57 : 62)
        let light=mix([255,244,183],graphic ? 68 : 64)
        let offsets:[Double]=graphic ? [0,0.342,0.358,0.69,0.706,0.881,0.897,1] :
                                        [0,0.28,0.56,0.66,0.78,0.825,0.99,1]
        let colors=[dark,dark,base,base,light,light,base,base]
        return .ramp(Array(zip(offsets,colors)),from:irisCenter,to:irisCenter,radius:irisRadius)
    }

    // The two lower cubics of an arched sclera run from temple to
    // nose. Sample their actual posed handles, including a raised cheek,
    // rather than tracking a rectangle under the eye.
    struct LowerLid {
        let outer,inner:[Vec2]
        let height:Double
        init?(_ white:VectorShape) {
            let c=white.commands
            guard c.count==6,case .cubic(_,_,let top)=c[1],
                  case .cubic(_,_,let corner)=c[2],case .cubic(let a,let b,let low)=c[3],
                  case .cubic(let d,let e,let end)=c[4] else { return nil }
            outer=[corner,a,b,low]
            inner=[low,d,e,end]
            height=max(0,low.y-top.y)
        }
        func at(_ u:Double) -> Vec2 {
            let p=u<0.5 ? outer : inner
            let t=u<0.5 ? 2*u : 2*u-1
            let a=p[0].lerp(p[1],t),b=p[1].lerp(p[2],t),c=p[2].lerp(p[3],t)
            return a.lerp(b,t).lerp(b.lerp(c,t),t)
        }
        // A pointed ribbon. Keep both sides on the same parameter
        // grid so a closing lid retracts into a single retraced path.
        func edge(_ lo:Double,_ hi:Double,height:Double,offset:Double) -> [PathCommand] {
            var line=[PathCommand.move(at(lo))],tail=[PathCommand]()
            for i in 1...5 {
                let u=Double(i)/6
                let q=at(lo+(hi-lo)*u)
                let pressure=sin(.pi*u)*(1.08-0.19*u)
                line.append(.line(q+Vec2(0,(offset-height)*pressure)))
                tail.append(.line(q+Vec2(0,(offset+height)*pressure)))
            }
            return line+[.line(at(hi))]+tail.reversed()+[.close]
        }
    }

    // Paint the water line on the bound skull after acting has been
    // solved. This is a point track, so the editor, SVG and playback
    // all see the same contours. Separate speech profiles own their
    // own accents and are deliberately excluded.
    static func lidDetails(part:DirectorPart,head:Layer,actor:Int,board:DirectorBoard,
                           cuts:[Range<Int>],clock:FrameClock) throws -> [Layer] {
        guard let model=part.portrait,model.threeQuarter != nil,
              let groups=part.eyeGroups,groups.count==2,
              let look=board.originalLook,look.style != nil,
              let rest=head.art,head.tags.contains(DirectorStage.eyeTag),
              cuts.count==board.shots.count else { return [] }
        let slots=groups.map { $0.first+1 }
        var heights=[Double]()
        for i in slots {
            guard rest.shapes.indices.contains(i),rest.shapes[i].gradient?.stops?.map(\.offset)==archedLid,
                  let lid=LowerLid(rest.shapes[i]),lid.height>1 else { return [] }
            heights.append(lid.height)
        }
        typealias Phrase=FilmAgentStory.FacePhrase
        var wet=[Int:Phrase](),detailed=Set<Int>()
        for (i,shot) in board.shots.enumerated() where !cuts[i].isEmpty && shot.actorView==nil {
            if DirectorBoard.focusIndex(shot,count:board.cast.count)==actor,let lens=DirectorBoard.DetailLens(rawValue:shot.lens),
               (lens == .eyes || lens == .face),look.style != .comic { detailed.insert(i) }
            if let phrase=Phrase(actor:actor,shot:shot,cut:cuts[i],cue:""),
               phrase.emphasis=="含泪" || phrase.emphasis=="落泪" {
                wet[i]=phrase
                detailed.insert(i)
            }
        }
        guard !detailed.isEmpty else { return [] }
        let key=HexColor.mix(look.light,"#FFFEF5",0.74)
        let glass=HexColor.mix(look.air,"#DDEFFA",0.67)
        let depth=HexColor.mix(look.shadow,"#774656",0.41)
        let water=Gradient.ramp([(0,glass+"B8"),(0.42,look.air+"76"),
                                 (0.75,key+"CA"),(1,depth+"B0")])
        let span=heights[0]
        let direction=model.view == .left ? 1.0 : -1.0
        var rimKeys=[VectorPointKey](),dropKeys=[VectorPointKey]()
        var rimArt:VectorArt?,dropArt:VectorArt?
        var rimAlpha=[Keyframe](),dropAlpha=[Keyframe]()
        func sample(_ f:Int) -> VectorArt? {
            head.vectorArt(at:clock.seconds(f),samplingPaint:false)
        }
        // Keep invisible cuts stepped. They need neither a copy of the
        // head nor a sample of every point on every frame.
        for (i,cut) in cuts.enumerated() where !cut.isEmpty {
            let t=clock.seconds(cut.lowerBound)
            guard detailed.contains(i) else {
                rimAlpha.append(Keyframe(time:t,value:0,easing:.segmentStep))
                dropAlpha.append(Keyframe(time:t,value:0,easing:.segmentStep))
                continue
            }
            let phrase=wet[i]
            var release:Int?,departure:Int?,origin:Vec2?
            if let phrase,phrase.emphasis=="落泪",cut.count>=24 {
                // The drop separates on reopening. Use a fixed position on
                // the cheek from this point on, independent of later blinks.
                let start=max(phrase.hold,(phrase.blinkFrame ?? phrase.peak)+2)
                release=min(start,cut.upperBound-6)
            }
            if release==nil { dropAlpha.append(Keyframe(time:t,value:0,easing:.segmentStep)) }
            for f in cut {
                try Task.checkCancellation()
                guard let ink=sample(f),ink.shapes.count==rest.shapes.count else { return [] }
                let stamp=clock.seconds(f),last=f==cut.upperBound-1
                let ease:Easing=last ? .segmentStep : .linear
                var shapes=[VectorShape](),exposure=1.0
                let fill:Double
                if let phrase {
                    let u=Double(f-cut.lowerBound)/Double(max(1,phrase.peak-cut.lowerBound))
                    let continuing=i>0 && wet[i-1]?.emphasis=="含泪"
                    let loading=continuing ? 1.0 : min(1,u)
                    let drain=departure.map { min(1,max(0,Double(f-$0)/7)) } ?? 0
                    fill=loading*loading*(3-2*loading)*(1-0.65*drain)
                } else { fill=0 }
                for (j,slot) in slots.enumerated() {
                    guard let lid=LowerLid(ink.shapes[slot]) else { return [] }
                    let open=min(1,lid.height/(heights[j]*0.50))
                    exposure=min(exposure,open)
                    let h=heights[j]*open
                    let level=fill*(j==0 ? 1.0 : 0.71)
                    let margin=h*(0.024+0.086*level)
                    // Keep the upper edge against the white. Exposure
                    // grows down into the cheek as the meniscus fills.
                    let band=lid.edge(0.11,0.84,height:margin,offset:margin*0.61)
                    shapes.append(.init(fillHex:glass,commands:band,gradient:water))
                    let start=0.24+0.05*level
                    let glint=lid.edge(start,0.53+0.08*level,height:h*(0.018+0.014*level),offset:margin*0.22)
                    shapes.append(.init(fillHex:key,commands:glint))
                    let fleck=lid.edge(0.64,0.72,height:h*0.018,offset:margin*0.20)
                    shapes.append(.init(fillHex:key,commands:fleck,opacity:0.83))
                    if j==0,let release,f>=release,f<cut.upperBound-3,origin==nil,open>0.52 {
                        departure=f
                        origin=lid.at(0.38)+Vec2(0,margin*0.75)
                    }
                }
                let rim=VectorArt(shapes:shapes)
                if rimArt==nil { rimArt=rim }
                rimKeys.append(.init(time:stamp,positions:PointEditing.points(in:rim).map(\.position),easing:.linear,hold:last))
                rimAlpha.append(.init(time:stamp,value:exposure*(0.42+0.58*fill),easing:ease))
                guard release != nil else { continue }
                guard let origin,let departure else {
                    dropAlpha.append(Keyframe(time:stamp,value:0,easing:ease))
                    continue
                }
                let u=Double(f-departure)/Double(cut.upperBound-1-departure)
                let slide=u*u*(1.45-0.45*u)
                let end=origin+Vec2(direction*span*0.19*sin(.pi*0.74*u),span*1.39*slide)
                let r=span*(0.092+0.045*min(1,u*5))
                let path=tear(origin:origin,end:end,r:r,slide:slide,key:key,glass:glass,depth:depth)
                if dropArt==nil { dropArt=path }
                dropKeys.append(.init(time:stamp,positions:PointEditing.points(in:path).map(\.position),easing:.linear,hold:last))
                dropAlpha.append(.init(time:stamp,value:min(1,0.56+u*4),easing:ease))
            }
            // A water line has 72 points per frame. Keep it within the
            // same per-layer edit budget as the animated head.
            if rimKeys.count>1_000_000/72 { return [] }
        }
        func overlay(_ label:String,_ tag:String,_ art:VectorArt,_ keys:[VectorPointKey],
                     _ alpha:[Keyframe],_ order:Int) throws -> Layer {
            var layer=DirectorStage.vector(label,art.shapes,order)
            layer.parentID=head.id
            layer.boundBoneIDs=head.boundBoneIDs
            layer.rigidBindOffset=head.rigidBindOffset
            layer.tags=[tag]
            layer.anim.opacity.keys=alpha
            var track=VectorPointAnimation(art:art)
            track.keys=keys
            try track.validate(for:art)
            layer.pointAnimation=track
            return layer
        }
        guard let rimArt else { return [] }
        var layers=[try overlay("下睑水光","director:wet-rim",rimArt,rimKeys,rimAlpha,30)]
        if let dropArt { layers.append(try overlay("颊上泪滴","director:wet-drop",dropArt,dropKeys,dropAlpha,31)) }
        return layers
    }

    private static func tear(origin:Vec2,end:Vec2,r:Double,slide:Double,
                             key:String,glass:String,depth:String) -> VectorArt {
        func q(_ x:Double,_ y:Double) -> Vec2 { end+Vec2(r*x,r*y) }
        let width=r*min(0.39,slide*4)
        let a=origin.lerp(end,0.36),b=origin.lerp(end,0.8)
        let trail:[PathCommand]=[.move(origin),.cubic(c1:a,c2:b-Vec2(width,0),to:end),
                                .cubic(c1:b+Vec2(width,0),c2:a+Vec2(width*0.39,0),to:origin),.close]
        let tip=q(0,-1.32-slide*0.5)
        let drop:[PathCommand]=[.move(tip),.cubic(c1:q(0.10,-0.94),c2:q(1.09,0.18),to:q(0.87,0.69)),
                               .cubic(c1:q(0.55,1.38),c2:q(-0.69,1.40),to:q(-0.91,0.64)),
                               .cubic(c1:q(-1.06,0.14),c2:q(-0.19,-0.81),to:tip),.close]
        let gleam:[PathCommand]=[.move(q(-0.54,0.56)),.quad(control:q(-0.63,0.08),to:q(-0.16,-0.45)),
                                .quad(control:q(-0.27,0.02),to:q(-0.30,0.38)),.close]
        let pool=Gradient.ramp([(0,glass+"83"),(0.40,glass+"BC"),(0.63,depth+"64"),
                                (0.84,key+"CF"),(1,depth+"AC")])
        return VectorArt(shapes:[.init(fillHex:glass,commands:trail,opacity:0.46),
                                 .init(fillHex:glass,commands:drop,gradient:pool),
                                 .init(fillHex:key,commands:gleam),
                                 .init(fillHex:key,commands:Shapes.ellipse(center:q(0.34,0.71),rx:0.22*r,ry:0.13*r))])
    }

    /// Size the visible irises for a range of looks before choosing a gaze.
    /// Moving the eyes must not refit one pupil independently of the other.
    private func fitGaze(_ groups:[DirectorPart.EyeGroup],in art:inout VectorArt) throws {
        typealias Opening=DirectorDrawing.Speaking.PupilTravel.Aperture
        let turn=(view == .front ? 0 : Double(threeQuarter?.degrees ?? 0))*Angle.deg2rad
        let direction=view == .left ? -1.0 : 1.0
        // The profile iris already sits under the forward bulge of the
        // cornea. Recentring it on the white would give a backward stare.
        let profile=groups.count==1
        let aim=0.065*sin(turn)+Double(features.count>=10 ? features[9] : 0)*0.012
        let fitted=lidCurve != nil && !profile
        let reserve=profile ? 0.062 : fitted ? 0.065 : 0.088
        var span=reserve
        var fits=[(slots:Range<Int>,eye:Opening,scale:Double)]()
        for group in groups {
            let end=group.first+group.eye
            let ink=VectorArt(shapes:Array(art.shapes[group.first..<end]))
            guard let eye=Opening(art:ink,count:group.pupil) else {
                throw DirectionFailure("人像眼眶没有可动瞳孔的连续开口，请调整眼睛开度与倾斜度。")
            }
            let offset=profile ? Vec2.zero : eye.bounds.center-eye.center
            var neutral=1.0,sweep=1.0
            // The paired gaze and blink solvers spend the same inset.
            let margin=(fitted ? eye.fittedInset : 0.5)+0.001+eye.measuredTravel
            for edge in eye.edges where edge.reach>1e-8 {
                let space=edge.room+edge.reach+offset.dot(edge.inward)-margin
                let x=abs(edge.inward.x)*eye.bounds.width
                neutral=min(neutral,space/edge.reach)
                sweep=min(sweep,(space-reserve*x)/edge.reach)
            }
            // Fit the maximum drawing once. Applying the actor's intended
            // iris size afterwards keeps small and large irises distinct
            // even when a narrow far eye sets the tightest clearance.
            let size=Double(irisSize)
            let fill=fitted ? 0.96+size*(irisSize<0 ? 0.016 : 0.004) : 0.93+size*0.007
            let factor=max(neutral*(fitted ? 0.90 : 0.82),sweep)*fill
            guard factor>0 else {
                throw DirectionFailure("人像眼眶内没有足够的虹膜活动余量，请扩大眼睛开度。")
            }
            for edge in eye.edges where abs(edge.inward.x)>1e-8 {
                let space=edge.room+edge.reach*(1-factor)+offset.dot(edge.inward)-margin
                span=min(span,max(0,space)/(abs(edge.inward.x)*eye.bounds.width))
            }
            fits.append(((end-group.pupil)..<end,eye,factor))
        }
        // Measure in fractions of each projected white, excluding lashes,
        // brush padding and brows. A subtle inward bias keeps a frontal
        // pair focused. Reflect the whole construction for left profiles.
        for (index,fit) in fits.enumerated() {
            let eye=fit.eye
            let bias=profile ? 0.0 : index==0 ? 0.009 : -0.009
            let x=direction*(aim+bias)*min(1,span/(0.129+0.065*sin(turn)))
            let target=(profile ? eye.center : eye.bounds.center)+Vec2(x*eye.bounds.width,0)
            let map=AffineTransform.translation(target)*AffineTransform.scale(fit.scale,fit.scale)
                * AffineTransform.translation(-eye.center)
            for slot in fit.slots {
                art.shapes[slot].commands=VectorArt.transformed(art.shapes[slot].commands,by:map)
            }
        }
    }

    private func placement(_ pivot:Vec2) -> AffineTransform {
        let s=Double(size)/400
        let lateral=s*(1+Double(accent(anatomy?.faceWidth ?? 0))*0.011)
        let scale=AffineTransform.scale(view == .left ? -lateral : lateral,s)
        return AffineTransform.translation(Vec2(-200,-400)).concatenated(scale)
            .concatenated(.translation(pivot))
    }

    private func contours(_ pen:PortraitPen,at pivot:Vec2) throws -> VectorArt {
        var draft=DirectorPart("头",0,0,pen.rows.joined(separator:"\n")).art
        guard draft.shapes.count==pen.rows.count else { throw Self.invalid }
        for (indices,map) in pen.widths {
            // A closed dialogue cel keeps only the first two lip shapes.
            for i in indices where draft.shapes.indices.contains(i) {
                draft.shapes[i].commands=VectorArt.transformed(draft.shapes[i].commands,by:map)
            }
        }
        if let map=pen.hairTransform {
            for range in pen.hairRanges {
                for i in range { draft.shapes[i].commands=VectorArt.transformed(draft.shapes[i].commands,by:map) }
            }
        }
        if let (indices,map)=pen.farEye {
            for i in indices {
                draft.shapes[i].commands=VectorArt.transformed(draft.shapes[i].commands,by:map)
            }
        }
        let art=draft.transformed(by:placement(pivot))
        let b=art.bounds
        guard !b.isEmpty,art.shapes.count==pen.rows.count,
              b.minX >= -240,b.maxX <= 240,b.minY >= -520,b.maxY <= 0 else {
            throw DirectionFailure("人像超出绘画范围。请核对颈部坐标与头部高度，发顶不得高于 -520。")
        }
        return art
    }

    /// Only the exposed ends cast onto the forehead. The hidden root
    /// sits under the cap, and the inset and glint share the outer stroke.
    /// Leave the subtractive matte and the separate ground cast solid.
    func shadeSweep(_ locks:[DirectorPart.HairLock],in plate:inout Layer,tint:String) {
        guard let q=threeQuarter,view == .left || view == .right,var art=plate.art else { return }
        let flex:Int
        switch q.fringe ?? .sweep {
        case .wisps: flex=26
        case .curtain: flex=31
        case .sweep: flex=PortraitPen.sweepFlex(comic:style == .comic)
        }
        var slot=0
        for strand in locks.sorted(by:{ $0.first<$1.first }) {
            defer { slot+=strand.count }
            guard strand.count==4,strand.flex==flex,
                  slot+4<=art.shapes.count,
                  art.pointTopology[slot..<(slot+4)].allSatisfy({ $0=="MCCZ" }) else { continue }
            let clear=tint+"00"
            art.shapes[slot].gradient = .ramp([(0,clear),(0.48,clear),(0.68,tint+"BA"),
                                               (0.88,tint+"A0"),(1,tint+"18")])
            art.shapes[slot+1].opacity=0
            art.shapes[slot+2].opacity=0
            art.shapes[slot+3].gradient = .ramp([(0,clear),(0.46,clear),(0.79,tint+"81"),(1,clear)])
            plate.art=art
            return
        }
    }

    /// Repaint only a fresh, verifiable measured head. Hand-drawn,
    /// corrected or previously finished plates keep their actual ink.
    func relit(_ face:DirectorPart,look:DirectorBoard.OriginalLook) throws -> DirectorPart? {
        guard threeQuarter != nil || ProfileEye(face) != nil,face.joint=="头",face.portrait==self,
              face.limb==nil,face.trail==nil,face.embrace==nil else { return nil }
        for speaking in [false,true] {
            try Task.checkCancellation()
            guard let raw=try? head(at:face.pivot,speaking:speaking),
                  raw.art==face.art,raw.eyeGroups==face.eyeGroups,raw.profileEye==face.profileEye,
                  raw.hair==face.hair else { continue }
            // Only the short back view exposes the ears and nape. The
            // validated source may be a saved draft from a previous cut.
            if view == .back,PortraitPen(self).length>=270 { return nil }
            let lit=try head(at:face.pivot,speaking:speaking,light:look)
            guard lit.art.shapes.count==face.art.shapes.count,lit.eyeGroups==face.eyeGroups,
                  lit.profileEye==face.profileEye,lit.hair==face.hair,lit.art.bounds==face.art.bounds else { return nil }
            var result=lit
            result.hiddenInk=face.hiddenInk
            result.frontMouths=face.frontMouths
            return result
        }
        return nil
    }

    // Signed relative to the actor's starting side, before stage reflection.
    // Reconstruct eyes, cheek, nose and cast shadows at the new angle. The
    // hair part stays on its original side of the skull through the front.
    func glanceHead(_ yaw:Int,at pivot:Vec2,light:DirectorBoard.OriginalLook) throws -> DirectorPart {
        guard view == .right || view == .left,features.count>=7 else { throw Self.invalid }
        var drawing=self
        let left=(view == .left) != (yaw<0)
        drawing.view=yaw==0 ? .front : (left ? .left : .right)
        if (view == .left) != (drawing.view == .left) {
            drawing.features[3] *= -1
            drawing.features[5] *= -1
        }
        if abs(yaw)<90 {
            var design=threeQuarter ?? ThreeQuarter(degrees:18)
            design.degrees=max(18,abs(yaw))
            drawing.threeQuarter=design
        }
        return try drawing.head(at:pivot,speaking:false,light:light)
    }

    func head(at pivot:Vec2,speaking:Bool) throws -> DirectorPart {
        try head(at:pivot,speaking:speaking,light:nil)
    }

    // Locate the actual painted back of a bob, including its ink,
    // inner hair and narrow highlights. A neighbouring face, a neck or
    // a hand-edited contour must never be mistaken for loose ends.
    func nape(in art:VectorArt,at pivot:Vec2) -> Range<Int>? {
        guard (try? check()) != nil,view != nil,style != nil,figure?.longHair==nil else { return nil }
        let pen=PortraitPen(self)
        guard (270...370).contains(pen.length) else { return nil }
        pen.paint(speaking:false)
        guard let range=pen.hairRanges.first,!range.isEmpty,range.upperBound<=art.shapes.count,
              let draft=try? contours(pen,at:pivot),range.upperBound<=draft.shapes.count,
              range.allSatisfy({ draft.shapes[$0].commands==art.shapes[$0].commands }) else { return nil }
        return range
    }

    private func head(at pivot:Vec2,speaking:Bool,light:DirectorBoard.OriginalLook?) throws -> DirectorPart {
        try check()
        guard view != nil,style != nil,(!speaking || view != .back) else { throw Self.invalid }
        let pen=PortraitPen(self,light:light)
        pen.paint(speaking:speaking)
        var art=try contours(pen,at:pivot)
        for (slot,gradient) in pen.lights { art.shapes[slot].gradient=gradient }
        // Reserve close-up clearance in stage units, after projection.
        // A low inner brow on a small far eye can otherwise fail the
        // same detail check even when redrawn from identical measurements.
        if threeQuarter != nil || anatomy != nil || pen.side {
            for group in pen.eyes {
                guard let (eye,brow)=group.boxes(in:art) else { throw Self.invalid }
                let lift=1.6-(eye.minY-brow.maxY)
                if lift>0 {
                    let i=group.first+group.eye
                    art.shapes[i].commands=VectorArt.transformed(art.shapes[i].commands,by:.translation(Vec2(0,-lift)))
                }
            }
        }
        if (threeQuarter != nil && pen.eyes.count==2) || (pen.side && pen.eyes.count==1) {
            try fitGaze(pen.eyes,in:&art)
        }
        var head=DirectorPart("头",pivot.x,pivot.y,"").withArt(art)
        if !pen.eyes.isEmpty {
            let groups=pen.eyes
            head=head.withEyes(groups)
            guard head.eyeGroups?.count==groups.count else { throw DirectionFailure("眼眉范围超出头型，请收小眼睛开度或倾斜度。") }
            // The camera scale determines the clearance needed by the gaze
            // solver. Fit the three moving fills together inside each white.
            if threeQuarter==nil,head.eyeGroups != groups {
                var fitted=art
                for group in groups {
                    let start=group.first+group.eye-group.pupil
                    let center=VectorArt(shapes:[art.shapes[start]]).bounds.center
                    let white=VectorArt(shapes:[art.shapes[start-1]]).bounds.center
                    let slots=start..<(start+group.pupil)
                    for factor in [0.94,0.88,0.80,0.72,0.64] {
                        let ink=VectorArt(shapes:Array(fitted.shapes[group.first..<(start+group.pupil)]))
                        if DirectorDrawing.Speaking.PupilTravel(art:ink,count:group.pupil) != nil { break }
                        // In a foreshortened socket, allow the eye to look
                        // closer to centre before shrinking the catchlight.
                        let target=center+(white-center)*min(1,(1-factor)*3)
                        let scale=AffineTransform.translation(center * -1).concatenated(.scale(factor,factor))
                            .concatenated(.translation(target))
                        for i in slots { fitted.shapes[i].commands=VectorArt.transformed(art.shapes[i].commands,by:scale) }
                    }
                }
                head=head.withArt(fitted).withEyes(groups)
            }
            guard head.eyeGroups==groups else { throw DirectionFailure("虹膜超出可动范围，请减少眼角倾斜或增大头部尺寸。") }
            if speaking,view != .front,groups.count==1 { head=head.withProfileEye(head.eyeGroups?.first) }
        }
        let transform=placement(pivot)*(pen.hairTransform ?? .identity)
        let locks=pen.locks.map { $0.transformed(transform) }.filter { $0.slots(in:head.art) != nil }
        head=head.withHair(locks)
        head.portrait=self
        return head
    }

    /// A puckered vowel has a smooth turn at either corner and a
    /// smaller tooth plane. Recover the projected mouth axis from each
    /// four-band drawing, including the actor's expression at that key.
    static func roundedLips(_ open:VectorArt) -> VectorArt? {
        guard open.pointTopology==Array(repeating:"MCCCCZ",count:4),
              open.shapes[2].fillHex.uppercased()=="#FFF1E0",
              ["#D96670","#CA6261"].contains(open.shapes[3].fillHex.uppercased()) else { return nil }
        let path=open.shapes[0].commands
        guard case .move(let left)=path[0],case .cubic(_,_,let top)=path[1],
              case .cubic(_,_,let right)=path[2],case .cubic(_,_,let bottom)=path[3],
              top.x==bottom.x,top.y<bottom.y,
              (left.x-top.x)*(right.x-top.x)<0 else { return nil }
        let centre=top.lerp(bottom,0.49),height=bottom.y-top.y
        let width=abs(right.x-left.x)
        let gain=min(0.72,max(0.45,min(height*1.06,width*0.56)/width))
        let radius=height*0.46
        let a=(left.x-top.x)*gain,b=(right.x-top.x)*gain
        let lift=max(-0.22,min(0.22,((left.y+right.y)*0.5-centre.y)/height*0.45))
        // Shared inner arcs keep the teeth and tongue inside the aperture
        // through every blend. Keep some of the near/far asymmetry.
        func band(_ spread:Double,_ up:Double,_ down:Double) -> [PathCommand] {
            func p(_ dx:Double,_ dy:Double) -> Vec2 { centre+Vec2(dx*spread,dy*radius) }
            let u=lift+(up-lift)*0.56,d=lift+(down-lift)*0.56
            return [.move(p(a,lift)),
                .cubic(c1:p(a,u),c2:p(a*0.56,up),to:p(0,up)),
                .cubic(c1:p(b*0.56,up),c2:p(b,u),to:p(b,lift)),
                .cubic(c1:p(b,d),c2:p(b*0.56,down),to:p(0,down)),
                .cubic(c1:p(a*0.56,down),c2:p(a,d),to:p(a,lift)),.close]
        }
        var result=open
        result.shapes[0].commands=band(1,-1,1)
        result.shapes[1].commands=band(0.79,-0.81,0.73)
        result.shapes[2].commands=band(0.79,-0.81,-0.62)
        result.shapes[3].commands=band(0.79,0.39,0.73)
        return result
    }

    // Project a nod about the face's transverse axis. A profile shows
    // the hinge in silhouette. As the face turns toward the viewer,
    // the same angle moves the features down relative to the ears.
    var inclinationProjection:Vec2 {
        guard let design=threeQuarter,view == .left || view == .right else { return Vec2(1,0) }
        let turn=Double(design.degrees)*Angle.deg2rad
        return Vec2(sin(turn),cos(turn))
    }

    /// The head layer supplies the in-plane component of the turn.
    /// For each landmark, project the remaining rotation in depth about
    /// the ear. The linear track retains the existing lift and hair rigs.
    struct Inclination {
        struct Site {
            let slot:Int
            var slide:Double = 0
            var height:Double = 0
            var depth:Double = 0
            var linear:Double = 0
        }
        var sites=[Site]()
        var mouth:Site?

        func lipShift(_ pitch:Double) -> Vec2 {
            guard let mouth else { return .zero }
            let a=pitch*23*Angle.deg2rad
            return Vec2(mouth.slide*(1-cos(a)),mouth.depth*sin(a)-mouth.height*(1-cos(a)))
        }

        func apply(_ pitch:Double,to points:inout [Vec2]) {
            let angle=pitch*23*Angle.deg2rad
            let forward=sin(angle),recede=1-cos(angle)
            for site in sites {
                let down=site.depth*forward-site.height*recede+site.linear*pitch
                points[site.slot] += Vec2(site.slide*recede,down)
            }
        }
    }

    /// Project the face relative to the ear. The ear and nape
    /// are landmarks, the two sockets are rigid, and the cheek shadow
    /// uses the same relief as the contour underneath it. A head with
    /// separate speech cels must keep its original mouth registration.
    func inclinationRelief(_ part:DirectorPart,look:DirectorBoard.OriginalLook?,
                           raising:Bool=false,separateMouth:Bool=false) -> Inclination? {
        guard let design=threeQuarter,view == .left || view == .right,part.portrait==self,
              let eyes=part.eyeGroups,eyes.count==2 else { return nil }
        for light in look == nil ? [nil] : [look,nil] {
            // A finishing pass can add a hair gradient after drawing.
            // Match every contour, eye group and lock, keeping the
            // finished pigment. A separate mouth needs its own registered
            // bank. Never apply the embedded-mouth rig to that drawing.
            guard let proof=try? head(at:part.pivot,speaking:separateMouth,light:light),
                  proof.eyeGroups==eyes,proof.hair==part.hair,
                  proof.art.shapes.elementsEqual(part.art.shapes,by:{ $0.commands==$1.commands }) else { continue }
            let pen=PortraitPen(self,light:light)
            pen.base()
            let outline=pen.rows.count
            pen.face()
            guard let cheeks=pen.cheekRange,let near=eyes[0].range(in:part.art),
                  let far=eyes[1].range(in:part.art) else { return nil }
            let map=placement(part.pivot)
            func fringeDrop(_ x:Double,_ y:Double) -> Double {
                let edge=max(0,1-pow(x/167,2))
                return (raising ? 29 : 34)*edge*max(0,1-abs(y-149)/152)
            }
            // A pointwise relief field moves a loose fringe's scalp
            // anchor, and applying it separately to the highlight can
            // bend the two sides of its cubic by different amounts.
            // Measure the drop at the tip, then project the entire lock
            // with one vertical scale about its stationary parting.
            var fringe=[Int:(anchor:Double,gain:Double)]()
            for lock in proof.hair ?? [] where lock.count==4 {
                guard let slots=lock.slots(in:part.art),
                      lock.tip.y>lock.root.y+1 else { continue }
                let x=(lock.tip.x-part.pivot.x)/map.a
                let y=(lock.tip.y-part.pivot.y)/map.d+400
                let gain=fringeDrop(x,y)/(lock.tip.y-lock.root.y)
                for shape in slots { fringe[shape]=(lock.root.y,gain) }
            }
            var rig=Inclination()
            let across=pen.across
            let mid=88*across
            let bridge=Double(design.bridge ?? 0)
            let chin=Double(design.chin ?? 0)
            let nose=(outline+3)..<cheeks.lowerBound
            guard near.lowerBound>=pen.rows.count+2 else { continue }
            let lips=pen.rows.count..<(near.lowerBound-2)
            if separateMouth {
                guard lips.isEmpty,!raising else { continue }
                rig.mouth = .init(slot:0,slide:-across*102*map.a,
                                  height:(77+Double(pen.lengthening))*map.d,depth:102*map.d)
            }
            let nearSocket=(near.lowerBound-2)..<near.upperBound
            let farSocket=(far.lowerBound-2)..<far.upperBound
            func smooth(_ t:Double) -> Double {
                let u=min(1,max(0,t))
                return u*u*(3-2*u)
            }
            for (slot,point) in PointEditing.points(in:part.art).enumerated() {
                let shape=point.ref.shape
                let x=(point.position.x-part.pivot.x)/map.a
                let y=(point.position.y-part.pivot.y)/map.d+400
                let eye=nearSocket.contains(shape) || farSocket.contains(shape)
                if shape>=far.upperBound {
                    let drop:Double
                    if let strand=fringe[shape] {
                        drop=(point.position.y-strand.anchor)*strand.gain
                    } else { drop=fringeDrop(x,y) }
                    if drop>0 { rig.sites.append(.init(slot:slot,linear:drop*map.d)) }
                    continue
                }
                let face=(outline..<cheeks.upperBound).contains(shape)
                if raising {
                    guard eye || face || lips.contains(shape) else { continue }
                    let recede=max(0,min(1,(y-216)/142))
                    let lift=eye ? (shape<near.upperBound ? 31.0 : 25.0) :
                        30*max(0,min(1,(y-64)/105))*(1-0.28*recede)
                    rig.sites.append(.init(slot:slot,linear:lift*map.d))
                    continue
                }
                // Design-space units, relative to the transverse hinge.
                // All shapes of a socket share one translation, including
                // the lid folds, pupils and highlights. The far socket is
                // closer to the plane of the ears on a three-quarter view.
                let depth:Double,level:Double,slide:Double
                if eye {
                    depth=nearSocket.contains(shape) ? 116 : 116-30*across
                    level=0
                    slide = -across*depth
                } else if lips.contains(shape) {
                    // Move all mouth cels together, including the corners.
                    depth=102
                    level=77+Double(pen.lengthening)
                    slide = -across*depth
                } else if nose.contains(shape) {
                    // Project the bridge above the cheek plane. Its tip
                    // descends more than the nostril and the upper lip.
                    let tip=smooth((y-211)/40)
                    depth=114+(12+0.65*bridge)*tip
                    level=y-212
                    slide = -across*depth
                } else if face {
                    // A rounded cranium meets the ear at zero relief.
                    // Below the cheekbone taper toward the chin. Apply
                    // the very same field to both sides of each cel join.
                    let jaw=smooth((y-244)/109)
                    let breadth=x<mid ? 127+52*across : 128-56*across
                    let lateral=min(1,abs(x-mid)/breadth)
                    let crown=smooth((y-45)/118)
                    let bulge=1-0.81*lateral*lateral
                    let arch=116+(70+chin*0.6-116)*jaw
                    depth=arch*bulge*crown
                    level=(y-212)*crown
                    slide = -across*depth-(x-mid)*jaw*1.25
                } else if (outline-2..<outline).contains(shape) {
                    // Cast shadow slips down the throat with the chin.
                    // Pin the base of the tendon at the collar.
                    let neck=smooth((y-300)/49)*(1-smooth((y-359)/58))
                    depth=53*neck
                    level=127*neck
                    slide=0
                } else { continue }
                rig.sites.append(.init(slot:slot,slide:slide*map.a,height:level*map.d,depth:depth*map.d))
            }
            return rig
        }
        return nil
    }

    /// Identify the ink before assigning motion. The skin, its contour and
    /// the light terminator share a displacement field, so their common
    /// anchors and handles stay together through the in-betweens.
    func jawRig(_ head:DirectorPart,look:DirectorBoard.OriginalLook?) -> JawRig? {
        guard let design=threeQuarter,view != nil,view != .back,head.portrait==self,
              head.eyeGroups?.count==2,(try? check()) != nil else { return nil }
        for light in look == nil ? [nil] : [look,nil] {
            let pen=PortraitPen(self,light:light)
            pen.base()
            let outline=pen.rows.count
            pen.turnedFace(design)
            guard let cheeks=pen.cheekRange,var proof=try? contours(pen,at:head.pivot),
                  head.art.shapes.count>=proof.shapes.count else { continue }
            for (slot,gradient) in pen.lights { proof.shapes[slot].gradient=gradient }
            let neck=(outline-2)..<outline,skin=outline..<(outline+3)
            let bridge=(outline+3)..<cheeks.lowerBound
            let wings=pen.cheekLight && bridge.allSatisfy {
                proof.shapes[$0].commands==head.art.shapes[$0].commands
            }
            let plates=Array(neck)+Array(skin)+Array(cheeks)
            guard plates.allSatisfy({ proof.shapes[$0]==head.art.shapes[$0] }) else { continue }
            let map=placement(head.pivot)
            let shelf=Double(355+(design.chin ?? 0)/3+pen.lengthening)
            var sites=[JawRig.Site]()
            for (slot,p) in PointEditing.points(in:head.art).enumerated() {
                let shape=p.ref.shape
                let nose=wings && bridge.contains(shape)
                guard nose || neck.contains(shape) || skin.contains(shape) || cheeks.contains(shape) else { continue }
                let y=(p.position.y-head.pivot.y)/map.d+400
                if nose {
                    // Hold the bony bridge against the eye sockets.
                    // The wing rides the smile more than the projecting
                    // tip. Apply one displacement field to all fills.
                    let x=(p.position.x-head.pivot.x)/map.a+200
                    let base=254+(pen.construction?.bridge ?? 0)*4/5+pen.lengthening*2/3
                    let axis=200+Int(pen.across*88)+Int(pen.across*10)
                    let v=max(0,min(1,(y-Double(base)+27)/28))
                    let fraction=v*v*(3-2*v)
                    let lateral=pen.side ? Double(axis)-x : abs(x-Double(axis))
                    let inside=max(0,min(1,(lateral+6)/12))
                    if fraction>0 {
                        let lift=fraction*(0.92+1.36*inside)
                        sites.append(.init(slot:slot,drop:map.d*0.36*fraction,slide:0,lift:map.d*lift))
                    }
                    continue
                }
                if neck.contains(shape) {
                    // Cast shadow softens towards the fixed base of the neck.
                    let depth=max(0,1-abs(y-365)/49)
                    if depth>0 { sites.append(.init(slot:slot,drop:map.d*8*depth,slide:0,lift:0)) }
                    continue
                }
                let u=min(1,max(0,(y-248)/(shelf-262)))
                let hinge=u*u*(3-2*u)
                let smile=cheeks.contains(shape) ? max(0,1-abs(y-252)/65) : 0
                if hinge>0 || smile>0 {
                    sites.append(.init(slot:slot,drop:map.d*16*hinge,
                                       slide:map.a*pen.across*hinge,lift:map.d*5*smile))
                }
            }
            if !sites.isEmpty { return JawRig(sites:sites) }
        }
        return nil
    }

    struct JawRig {
        struct Site {
            let slot:Int
            let drop,slide,lift:Double
        }
        let sites:[Site]

        // x is opening and y is cheek lift. A silent intake of breath
        // can part the jaw. Speech owns its opening for a spoken phrase.
        static func acting(_ phrases:[Int:FilmAgentStory.FacePhrase],spoken:Set<Int>) -> [Int:Vec2] {
            var samples=[Int:Vec2]()
            for (i,phrase) in phrases {
                func pose(_ mood:FilmAgentStory.DrawnMood,_ smile:DirectorBoard.Shot.FaceBeat.Smile?) -> Vec2 {
                    if mood == .happy {
                        guard !spoken.contains(i) else { return Vec2(0,1) }
                        if smile == .laugh { return Vec2(0.84,1) }
                        if smile == .bright { return Vec2(0.20,1) }
                        return Vec2(0,1)
                    }
                    if mood == .surprised && !spoken.contains(i) { return Vec2(0.46,0) }
                    return .zero
                }
                let a=pose(phrase.first,phrase.smile),b=pose(phrase.last,phrase.smile)
                guard a != .zero || b != .zero else { continue }
                let earlier=pose(.happy,phrase.incoming)
                for f in phrase.cut {
                    let (x,y)=phrase.weights(f)
                    let share=phrase.carried(f)
                    samples[f]=a*(x-share)+earlier*share+b*y
                }
            }
            return samples
        }

        /// Reuse the eye and hair samples. Add only the frames needed to
        /// describe the new curve. Pin both sides of every silence.
        private func frames(_ motion:[Int:Vec2],existing:Set<Int>,limit:Int) -> Set<Int>? {
            let ordered=motion.keys.sorted()
            var pinned=existing
            for f in ordered {
                if motion[f-1]==nil || motion[f+1]==nil ||
                    (motion[f] == .zero && (motion[f-1] != .zero || motion[f+1] != .zero)) {
                    pinned.insert(f)
                }
            }
            guard pinned.count<=limit else { return nil }
            let marks=ordered.filter(pinned.contains)
            for tolerance in [0.012,0.035,0.075,0.12] {
                var selected=pinned
                var work=Array(zip(marks,marks.dropFirst()))
                while let (a,b)=work.popLast(),selected.count<=limit {
                    guard b>a+1,motion[a+1] != nil,let start=motion[a],let end=motion[b] else { continue }
                    var worst=tolerance,split:Int?
                    for f in (a+1)..<b {
                        guard let point=motion[f] else { continue }
                        let error=point.distance(to:start.lerp(end,Double(f-a)/Double(b-a)))
                        if error>worst { worst=error;split=f }
                    }
                    if let f=split {
                        selected.insert(f)
                        work.append((a,f))
                        work.append((f,b))
                    }
                }
                if selected.count<=limit { return selected }
            }
            return nil
        }

        @discardableResult
        func bake(_ motion:[Int:Vec2],head:inout Layer,clock:FrameClock,tag:String) throws -> Bool {
            guard motion.values.contains(where:{ $0 != .zero }),!head.tags.contains(tag),
                  let ink=head.art,!ink.hasPointLabels,!head.hasCurvers,!head.hasPointRig,
                  head.smartShapes==nil,head.boundBoneIDs.isEmpty || head.bindingMode == .rigid else { return false }
            let rest=PointEditing.points(in:ink).map(\.position)
            guard (1...4096).contains(rest.count),sites.allSatisfy({ rest.indices.contains($0.slot) }) else { return false }
            let old=head.pointAnimation
            try old?.validate(for:ink)
            var keys=[Int:VectorPointKey]()
            for key in old?.keys ?? [] {
                let f=Int((key.time*clock.rate).rounded())
                guard key.easing == .linear,key.curveWindow==nil,clock.seconds(f)==key.time else { return false }
                keys[f]=key
            }
            guard let selected=frames(motion,existing:Set(keys.keys),limit:360_000/rest.count) else { return false }
            var track=old ?? VectorPointAnimation(art:ink)
            track.keys=[]
            var moved=false
            for f in selected.sorted() {
                try Task.checkCancellation()
                let t=clock.seconds(f)
                var key=keys[f] ?? VectorPointKey(time:t,positions:old?.positions(at:t) ?? rest,easing:.linear)
                if let pose=motion[f],pose != .zero {
                    // The chin first glides forward, then arcs back. The
                    // signed projection reverses the arc on a left turn.
                    let travel=pose.x*(8-11*pose.x)
                    for s in sites {
                        key.positions[s.slot] += Vec2(s.slide*travel,s.drop*pose.x-s.lift*pose.y)
                    }
                    moved=true
                }
                track.keys.append(key)
            }
            guard moved else { return false }
            try track.validate(for:ink)
            head.pointAnimation=track
            head.tags.append(tag)
            return true
        }

        @discardableResult
        func install(_ motion:[Int:Vec2],head index:Int,tag:String,in p:inout Project) throws -> Bool {
            var head=p.layers[index]
            guard try bake(motion,head:&head,clock:p.frameClock,tag:tag) else { return false }
            // Local light is installed before the dialogue pass. Its
            // white silhouette must follow every new chin position.
            let mattes=head.childIDs.compactMap { p.layerIndex($0) }.filter {
                let m=p.layers[$0]
                return m.parentID==head.id && !m.visible && m.tags.contains("director:local-light") &&
                    m.name.hasSuffix(" · 轮廓光遮片")
            }
            var updates=[(Int,VectorPointAnimation)]()
            for i in mattes {
                let matte=p.layers[i]
                guard let copy=matte.art,copy.shapes.map(\.commands)==head.art?.shapes.map(\.commands),
                      let full=head.pointAnimation else { return false }
                var next=full
                if matte.tags.contains(DirectorStage.compactEdgeTag) {
                    guard let old=p.layers[index].pointAnimation,
                          let previous=try DirectorStage.edgeMotion(old,compact:true),
                          previous==matte.pointAnimation else { return false }
                    // An exceptionally fast line can require more keys. In that
                    // case keep the existing exact jaw mirror, never lose speech.
                    next=try DirectorStage.edgeMotion(full,compact:true) ?? full
                } else if matte.pointAnimation != p.layers[index].pointAnimation { return false }
                try next.validate(for:copy)
                updates.append((i,next))
            }
            for (i,next) in updates {
                p.layers[i].pointAnimation=next
                if next.keys.count==head.pointAnimation?.keys.count {
                    p.layers[i].tags.removeAll { $0==DirectorStage.compactEdgeTag }
                }
            }
            p.layers[index]=head
            return true
        }
    }

    /// A silent front drawing has no switch. Its four lip fills are
    /// immediately before the first eyelid folds. Prove that the original
    /// ink still occupies those slots before merging it into the eye track.
    func smilingLips(_ head:DirectorPart,range:Range<Int>,styles:Set<DirectorBoard.Shot.FaceBeat.Smile>)
        -> [DirectorBoard.Shot.FaceBeat.Smile:[Vec2]] {
        let profile=profileRevision==1 && threeQuarter==nil && (view == .left || view == .right)
        guard profile || (threeQuarter != nil && (paintRevision ?? 0)>=2) else { return [:] }
        let base=VectorArt(shapes:Array(head.art.shapes[range])).pointTopology
        var bank=[DirectorBoard.Shot.FaceBeat.Smile:[Vec2]]()
        for style in styles where style != .small {
            let art:VectorArt
            if profile {
                let pen=PortraitPen(self)
                pen.mouth(0,mood:.happy,silent:true,joy:style)
                guard let side=try? contours(pen,at:head.pivot) else { continue }
                art=side
            } else {
                guard let ink=try? speech(at:head.pivot,mood:.happy,silent:true,levels:0...0,joy:style).first
                    else { continue }
                art=VectorArt(shapes:ink)
            }
            guard art.pointTopology==base else { continue }
            bank[style]=PointEditing.points(in:art).map(\.position)
        }
        return bank
    }

    func restingLips(_ head:DirectorPart,moods:Set<FilmAgentStory.DrawnMood>)
        -> (range:Range<Int>,poses:[FilmAgentStory.DrawnMood:[Vec2]])? {
        guard !moods.isEmpty,head.frontMouths==nil,head.portrait==self else { return nil }
        // Hair separates a profile's mouth and eye. Only animate a
        // complete match to the unmodified four-shape resting drawing.
        if threeQuarter==nil {
            guard ProfileEye(head) != nil,head.eyeGroups?.count==1 else { return nil }
            func drawing(_ mood:FilmAgentStory.DrawnMood) -> VectorArt? {
                let pen=PortraitPen(self)
                pen.mouth(0,mood:mood,silent:true)
                return try? contours(pen,at:head.pivot)
            }
            guard let base=drawing(.neutral),base.shapes.count==4,
                  let start=head.art.shapes.indices.first(where:{
                      head.art.shapes[$0...].prefix(4).elementsEqual(base.shapes)
                  }) else { return nil }
            var poses=[FilmAgentStory.DrawnMood:[Vec2]]()
            for mood in moods {
                guard let art=drawing(mood),art.pointTopology==base.pointTopology else { return nil }
                poses[mood]=PointEditing.points(in:art).map(\.position)
            }
            return (start..<(start+4),poses)
        }
        guard let eye=head.eyeGroups?.map(\.first).min(),eye>=6,
              let base=try? speech(at:head.pivot,mood:.neutral,silent:true,levels:0...0).first,
              base.count==4,eye<=head.art.shapes.count else { return nil }
        let range=(eye-6)..<(eye-2)
        guard head.art.shapes[range].elementsEqual(base) else { return nil }
        let topology=VectorArt(shapes:base).pointTopology
        var poses=[FilmAgentStory.DrawnMood:[Vec2]]()
        for mood in moods {
            guard let shapes=try? speech(at:head.pivot,mood:mood,silent:true,levels:0...0).first else { return nil }
            let art=VectorArt(shapes:shapes)
            guard art.pointTopology==topology else { return nil }
            poses[mood]=PointEditing.points(in:art).map(\.position)
        }
        return (range,poses)
    }

    func speech(at pivot:Vec2) throws -> [[VectorShape]] {
        try speech(at:pivot,mood:.neutral,silent:false)
    }

    func speech(at pivot:Vec2,mood:FilmAgentStory.DrawnMood,silent:Bool,levels:ClosedRange<Int> = 0...3,
                joy:DirectorBoard.Shot.FaceBeat.Smile?=nil) throws -> [[VectorShape]] {
        try check()
        guard view != .back,view != nil,levels.lowerBound>=0,levels.upperBound<=3 else { throw Self.invalid }
        let guide=PortraitPen(self)
        if let threeQuarter { guide.turnedFace(threeQuarter) }
        let boundary=guide.jawBoundary
        return try levels.map { level in
            let pen=PortraitPen(self)
            pen.mouth(level,mood:mood,silent:silent,boundary:boundary,joy:joy)
            if level==0,threeQuarter==nil {
                // Keep enamel and tongue in the closed cel even when
                // this shot has no spoken line. The other three cels
                // remain registered to the original vowel timing.
                pen.rows=Array(pen.rows.prefix(pen.profileInk ? 3 : 2))
            }
            return try contours(pen,at:pivot).shapes
        }
    }
}

/// A falling lock is described by its path down the back, plus two
/// pressure edges. Use stage-space measurements here so the length of
/// the fall is independent of the scale of the face.
private struct HairFall {
    let pen:PortraitPen
    let style:DirectorFigure.LongHair
    let coat:DirectorFigure
    let anchor:Vec2
    let height:Double
    let width:Double
    let sweep:Double
    let wave:Double
    let wind:Double
    var shapes=[VectorShape]()

    init(_ portrait:DirectorPortrait,_ figure:DirectorFigure,_ flow:DirectorFigure.LongHair) {
        let p=PortraitPen(portrait)
        pen=p
        style=flow
        coat=figure
        let scale=Double(portrait.size)
        let across=p.side ? (p.construction == nil ? 1 : p.across) : 0
        let loose=flow.shape == .loose,high=flow.shape == .ponytail
        let root=high ? -0.82 : loose ? -0.53 : -0.56
        let offset=high ? 0.43 : loose ? 0.18 : 0.26
        anchor=Vec2(-scale*offset*across,root*scale)
        height=95+Double(flow.length ?? 0)*3.8-anchor.y
        let radius=loose ? 32.0 : high ? 18.0 : 10.0
        let volume=1+Double(flow.volume ?? 0)*0.024
        width=radius*volume*(loose ? 1-0.26*across : 1)
        // A turned head reveals the portion behind the far shoulder.
        // A front/rear pair sees opposite sides of the same parting.
        let bias=Double(p.part-200)*0.22
        let sideReach=(loose ? 26.0 : high ? 44.0 : 48.0)+across*11
        // Let a full fall drape over one shoulder so the collar and
        // the opposite shoulder remain legible in the reverse shot.
        let shoulder=loose ? 47+Double(flow.volume ?? 0)*0.77 : 24
        sweep=p.side ? -sideReach : (p.back ? -1 : 1)*(bias-shoulder)
        wave=(10+Double(flow.wave ?? 0))*(loose ? 0.51 : high ? 0.65 : 0.29)
        wind=Double(portrait.features[5])*(p.back ? -1.45 : 1.45)
    }

    func centre(_ t:Double) -> Vec2 {
        let reach=1-pow(1-t,pen.side ? 4.0 : style.shape == .loose ? 2.7 : 2.0)
        let gravity=sin(t*Double.pi)
        let bow=style.shape == .ponytail ? 13.0 : 5.0
        let drift=wave*t*sin(2.55*Double.pi*t)-bow*gravity
        let x=anchor.x+sweep*reach+wind*t*t+(pen.back ? -drift : drift)
        return Vec2(x,anchor.y+height*t)
    }

    /// Both edges have identical, strictly increasing y controls. Their
    /// horizontal separation is a Bézier with nonnegative coefficients,
    /// so a very fine highlight cannot reverse or cross its other edge.
    mutating func ribbon(_ color:String,_ start:Double,_ end:Double,_ radius:Double,
                         _ offsets:[Double],light:String?=nil,peak:Double=0.46) {
        let n=offsets.count-1
        let dt=(end-start)/Double(n)
        let samples=offsets.indices.map { i in centre(start+dt*Double(i))+Vec2(offsets[i],0) }
        let axis=Vec2(1,0)
        func tangent(_ i:Int) -> Vec2 {
            let a=max(0,i-1),b=min(n,i+1)
            return (samples[b]-samples[a])/Double(b-a)
        }
        func pressure(_ u:Double) -> Double {
            let weight=u<peak ? u/peak : (1-u)/(1-peak)
            return radius*weight*(2-weight)
        }
        var commands=[PathCommand.move(samples[0])]
        for sign in [-1,1] {
            for j in 0..<n {
                let i=sign<0 ? j : n-j
                let k=sign<0 ? i+1 : i-1
                let u=Double(i)/Double(n),v=Double(k)/Double(n)
                let normal=axis*Double(sign)
                let d=Double(k-i)/3
                let a=samples[i]+tangent(i)*d+normal*pressure((2*u+v)/3)
                let b=samples[k]-tangent(k)*d+normal*pressure((u+2*v)/3)
                let tip=samples[k]+normal*pressure(v)
                commands.append(.cubic(c1:a,c2:b,to:tip))
            }
        }
        commands.append(.close)
        let ramp=light.map { lit -> Gradient in
            // Break the reflected sky band into separate patches on
            // neighbouring locks. Keep the mass below the band in shade.
            let cut=pen.comic ? 0.12 : pen.ink ? 0.28 : 0.19
            let base="#"+color,sky="#"+lit
            return Gradient.ramp([(0,base),(0.21,base),(0.22,sky),(0.22+cut,sky),
                                  (0.23+cut,base),(1,base)],from:Vec2(0.35,0),to:Vec2(0.56,1))
        }
        shapes.append(.init(fillHex:"#"+color,commands:commands,gradient:ramp))
    }

    mutating func curtains() {
        let w=width
        let m=style.shape == .loose
        let a=m ? 0.0 : 0.035
        let split=Double(pen.part-200)*0.003
        ribbon(pen.edge,0,0.965,w*1.09,[0,-1,2,-w*0.17],peak:m ? 0.33 : 0.47)
        ribbon(pen.root,a,0.949,w,[0,1,2,-w*0.17],peak:m ? 0.33 : 0.47)
        // Lanes start together at a hair tie, or fan out from the
        // occipital ridge. Divide the ends unevenly into long and short
        // sections instead of cutting the bottom at a single level.
        let ends=m ? [0.87,0.985,0.916,0.947,1.0] : [0.918,1.0,0.885,0.967,0.844]
        for i in [0,4,2,1,3] {
            let lane=Double(i-2)*0.39
            let r=w*(i==2 ? 0.53 : 0.38)
            let drift=(i%2==0 ? 1.0 : -1.0)*(0.08+wave*0.013)
            let root=m ? lane*0.21+split : lane*0.09
            let u=w*root,v=w*(lane+drift*0.3),x=w*(lane*0.92-drift*0.66)
            let tip=w*(lane*1.16+drift)
            let start=a+0.013*Double(i%3),end=ends[i]
            let paint=i==2 ? pen.root : pen.hair
            ribbon(paint,start,end,r,[u,v,x,tip],light:i==2 ? pen.hair : pen.sheen,peak:m ? 0.31 : 0.48)
            // The taper breaks away from its own shadow at the tip.
            let line=pen.comic ? 1.08 : pen.ink ? 0.48 : 0.65
            ribbon(i==1 || i==4 ? pen.sheen : pen.edge,start+0.055,end-0.006,line,
                   [u,v-r*0.42,x-r*0.48,tip],peak:0.61)
        }
        let lead=pen.back ? 1.0 : -1.0
        let outer=w*lead
        ribbon(pen.hair,0.11,0.925,pen.ink ? 0.61 : 0.82,[0,outer*1.38,outer*1.24,outer*1.62])
        ribbon(pen.shine,0.236,0.376,pen.comic ? 1.6 : 1.04,[-w*0.74,-w*0.68,-w*0.52])
        ribbon(pen.sheen,0.27,0.451,pen.ink ? 1.8 : 0.81,[w*0.26,w*0.41,w*0.28])
    }

    mutating func band(_ t:Double,_ radius:Double) {
        let half=min(0.033,4/height)
        ribbon(pen.edge,t-half,t+half,radius*1.19,[0,0,0])
        ribbon(coat.accent,t-half*0.81,t+half*0.81,radius,[0,0,0],light:coat.metal)
        ribbon(coat.metal,t-half*0.85,t+half*0.85,1.25,[-radius*0.49,-radius*0.4,-radius*0.46])
    }

    mutating func plait() {
        let w=width
        ribbon(pen.root,0,0.9,w*0.86,[0,-1,1,0])
        ribbon(pen.hair,0.797,1,w*0.61,[0,-2,w*0.68],light:pen.sheen)
        ribbon(pen.edge,0.83,0.984,0.55,[0,-w*0.7,-w*0.35])
        // Each pass starts at the outside of the plait and tucks
        // beneath the next crossing. The woven core narrows to the tie.
        let count=height>153 ? 9 : 7
        let pitch=0.71/Double(count)
        for i in (0..<count).reversed() {
            let t=0.024+Double(i)*pitch
            let r=w*(1.16-0.52*Double(i)/Double(count))
            let side=(i%2==0 ? 1.0 : -1.0)*(pen.back ? -1 : 1)
            let x=r*side
            ribbon(pen.edge,t,t+2*pitch,r*0.87,[x*0.36,x*0.43,-x*0.62],peak:0.36)
            ribbon(pen.hair,t+0.006,t+1.82*pitch,r*0.75,[x*0.34,x*0.41,-x*0.51],
                   light:side<0 ? pen.sheen : pen.root,peak:0.36)
        }
        band(0.837,w*0.63)
    }

    mutating func part(at pivot:Vec2) -> DirectorPart {
        switch style.shape {
        case .loose: curtains()
        case .ponytail: curtains(); band(0.066,width*0.51)
        case .braid: plait()
        }
        let art=VectorArt(shapes:shapes).transformed(by:.translation(pivot))
        let root=centre(0.08)+pivot
        return DirectorPart("后发",root.x,root.y,"").withArt(art)
    }
}

extension DirectorPortrait {
    func longHair(at pivot:Vec2) -> DirectorPart? {
        guard let figure,let flow=figure.longHair else { return nil }
        var fall=HairFall(self,figure,flow)
        let piece=fall.part(at:pivot)
        return view == .left ? piece.lookingLeft() : piece
    }
}

// Work in vertical sections of a lock. Each section describes the
// centre of the bundle and its half-width. Shared cubic tangents keep
// the highlight running through the bend of the same piece of hair.
private extension PortraitPen {
    var hairWave:Int {
        if let construction { return construction.hairWave ?? 0 }
        return profileNape ? (anatomy?.profileWave ?? 0) : 0
    }

    struct Curl {
        let centres,offsets:[Vec2]

        func band(_ outer:[Double],_ inner:[Double],from start:Int=0) -> String {
            ribbon(outer,inner,from:start,turn:" L")
        }

        func ribbon(_ outer:[Double],_ inner:[Double],from start:Int=0,turn:String) -> String {
            func points(_ fractions:[Double]) -> [Vec2] {
                fractions.enumerated().map { i,f in centres[i+start]+offsets[i+start]*f }
            }
            func xy(_ p:Vec2) -> String { "\(Int(p.x.rounded())) \(Int(p.y.rounded()))" }
            func path(_ points:[Vec2]) -> String {
                var line=""
                for i in 1..<points.count {
                    let a=points[i-1],b=points[i]
                    let lead=(b-points[max(0,i-2)])/6
                    let trail=(points[min(points.count-1,i+1)]-a)/6
                    line+=" C "+xy(a+lead)+" "+xy(b-trail)+" "+xy(b)
                }
                return line
            }
            let a=points(outer),b=Array(points(inner).reversed())
            let link=xy(a[a.count-1])==xy(b[0]) ? "" : turn+" "+xy(b[0])
            return xy(a[0])+path(a)+link+path(b)
        }
    }

    // Distances are measured outwards from the sagittal line. Tension
    // at the temple keeps the first two sections anchored; the breeze
    // acts across the drawing and never changes the natural curl.
    func curtain(_ s:Int,face:Bool,loose:Bool=false) -> Curl {
        let sign=Double(s)
        let full=Double(max(0,hairWave))/10
        let smooth=Double(max(0,-hairWave))/10
        let yaw=profileNape ? 1.0 : (side ? across : 0)
        let y0=face ? 107.0 : 91.0
        let fall=sign*Double(part-200)*0.22
        let stagger=face ? 5+12*full*sign : (loose ? 5-5*sign : 7+2*sign)
        let wide=(part>=200) == (s<0)
        let curtain=construction?.fringe == .curtain
        let wisps=construction?.fringe == .wisps
        let volume=Double(construction?.volume ?? 0)/10
        // Tuck the light side under the ear and carry more weight on
        // the long diagonal. The two sides keep their own rhythm when
        // a breeze reverses, even in a straight chin-length bob.
        var shift=0.0
        if combedLocks {
            let seam=curtain ? 4.0 : wisps ? 7.0 : 10.0
            let cut=length<300 ? -11.0 : length<337 ? 0 : 3.0
            shift=cut+(wide ? seam*0.66 : -seam)
            if face { shift-=wide && !curtain ? 1 : 11 }
            if loose { shift-=9+3*sign }
        }
        let end=Double(length)+fall+stagger+shift
        let reach=max(y0+142,end)
        let u:[Double]=[0,0.23,0.43,0.60,0.77,0.91,1]
        let radius:[Double]
        let bent:[Double]
        let sleek:[Double]
        let widths:[Double]
        if loose {
            radius=[116,151,160,163,166,174,192]
            bent=[106,155,185,180,169,195,233]
            sleek=[111,148,160,164,164,155,132]
            widths=[2,6,8,7,6,4,0]
        } else if face {
            radius=[99,119,121,124,126,119,102]
            bent=[104,133,146,120,101,125,146]
            sleek=[96,112,118,121,121,110,86]
            widths=[14,21,18,16,14,10,0]
        } else {
            radius=[113,135,141,141,146,156,185]
            bent=[108,138,149,150,151,163,193]
            sleek=[112,129,136,138,136,122,94]
            widths=[20,30,34,36,35,25,0]
        }
        let bias=Double(part-200)*0.22
        let wind=Double(curl-(ink ? 13 : 0))
        var centres=[Vec2](),offsets=[Vec2]()
        for i in u.indices {
            let t=u[i]
            var r=radius[i]+(bent[i]-radius[i])*full+(sleek[i]-radius[i])*smooth
            if face {
                let turn=39-12*t
                // A straight side lock tucks behind the ear. A wave
                // sweeps across the cheek and hides its attachment.
                let tuck=smooth*[20.0,31,65,71,59,40,34][i]
                r-=yaw*(turn-tuck)
            }
            let asymmetry=face ? [0.0,-2,3,4,-3,-9,-20] : [0.0,3,-1,-5,4,-5,-13]
            r+=asymmetry[i]*full*sign
            if combedLocks {
                // Bend the whole section at the jaw before cutting its
                // tips. Keep both anchors outside the eye aperture.
                if face {
                    let around=curtain ? 9.0 : wisps ? -4.0 : (wide ? -8.0 : 8.0)
                    r+=around*[0,0.18,0.28,0.86,1,0.59,0.19][i]
                } else {
                    let balance=curtain ? (wide ? 5.0 : 0.0) : (wide ? 10.0 : -7.0)
                    r+=(balance+4*volume)*[0.0,0.22,0.53,0.93,1,0.79,0.55][i]
                    let under=curtain ? 22.0 : wisps ? 6.0 : (wide ? 13.0 : 26.0)
                    let hook=under*(1-full)-15*full
                    r-=hook*[0.0,0,0,-0.09,-0.17,0.13,1.0][i]
                }
            }
            let x=200+sign*r+bias*(1-t)+wind*t*t*(face ? 0.55 : 1)
            let y=y0+t*(reach-y0)+sign*full*[0.0,1,7,9,5,2,0][i]*(face ? -1:1)
            var width=widths[i]*(1+0.23*full-0.07*smooth)
            if combedLocks {
                let bias=face ? (curtain ? -0.17 : wide ? 0.02 : -0.22) : (wide ? 0.075 : -0.048)
                width*=1+t*(bias+(wisps ? -0.086 : 0))
            }
            centres.append(Vec2(x,y))
            offsets.append(Vec2(sign*width,width*[0.0,-0.10,0.04,0.14,0.04,-0.24,0][i]*full))
        }
        return Curl(centres:centres,offsets:offsets)
    }

    func looseLock(_ s:Int,face:Bool) {
        let lockInk=curtain(s,face:face,loose:!face)
        let band=lockInk.band
        let start=rows.count
        let bright=facesLight(s<0)
        put(edge,band([1,1,1,1,1,1,0],[-1,-1,-1,-1,-1,-1,0],0))
        put(hair,band([0.9,0.84,0.81,0.83,0.86,0.7,0],[-0.88,-0.78,-0.7,-0.72,-0.76,-0.65,0],0))
        if face {
            put(comic ? edge : root,band([0.55,0.58,0.8,0.58,0.61,0],[0.55,-0.6,-0.37,0.18,-0.1,0],1))
            put(bright ? sky : sheen,band([-0.05,0.41,0.1,-0.58],[-0.05,-0.36,-0.57,-0.58],0))
            put(edge,band([-0.89,-1.12,-1.27,-2.4,-1.6],[-0.89,-1.27,-1.40,-2.56,-1.6],2))
        } else {
            put(bright ? sheen : hair,band([-0.45,0.17,-0.47],[-0.45,-0.68,-0.47],3))
            put(edge,band([1.0,1.8,2.1,2.17,1.4],[1.0,1.6,1.86,1.99,1.4],0))
        }
        let a=lockInk.centres[0],b=lockInk.centres[6]
        lock(start,Int(a.x.rounded()),Int(a.y.rounded()),Int(b.x.rounded()),Int(b.y.rounded()),
             face ? (ink ? 44 : 32) : 61)
    }

    /// Divide the last section along its own fall. A tip and its inset
    /// share the same tangent, even when the curl turns back towards the
    /// cheek. Negative spaces between the tips expose the set behind them.
    func cutEnds(_ lock:Curl,side s:Int) {
        let bright=facesLight(s<0)
        let a=lock.centres[5],b=lock.centres[6],width=lock.offsets[5]
        let spring=Double(hairWave)/10
        let wide=(part>=200) == (s<0)
        let even=construction?.fringe == .curtain
        let long=combedLocks ? (even ? 1.06 : wide ? 1.33 : 1.13) : (s<0 ? 1.16 : 1.29)
        let short=combedLocks ? (even ? 0.77 : wide ? 0.52 : 0.71) : (s<0 ? 0.67 : 0.44)
        func point(_ t:Double,_ u:Double) -> Vec2 {
            // Comb across the breadth of the lock, then bend the entire
            // comb as a unit. A sleek cut rolls under at the jaw.
            let roll=combedLocks ? (even ? 0.21 : wide ? 0.14 : 0.08) : 0.07
            let curve=(0.17*spring-roll)*t*t
            return a.lerp(b,t)+width*(u+curve)
        }
        // The two sides of the fine return share the same chord. Keep
        // fractions of a pen unit to avoid twisting them at a shallow bend.
        func xy(_ v:Vec2) -> String { "\((100*v.x).rounded()/100) \((100*v.y).rounded()/100)" }
        func p(_ t:Double,_ u:Double) -> String { xy(point(t,u)) }
        func ends(_ inset:Double) -> String {
            let first=p(short-inset*0.6,0.81-inset*0.2),fork=p(-0.12-inset,0.62-inset*0.31)
            let last=p(long-inset,-0.06),notch=p(0.36-inset,-0.46)
            let inner=p(0.97-inset,-1.04+inset)
            if combedLocks && even {
                // The inward cut has mass. Turn under in a shallow
                // scallop and expose only a sliver of the dark underside.
                let w=0.93-inset*0.61
                return " C \(p(0.25,w)) \(p(0.51,w)) \(first) Q \(p(0.57,0.67)) \(p(0.35,0.53))" +
                       " Q \(p(1.16-inset,0.23)) \(last) Q \(p(1.01,-0.47)) \(p(0.67-inset,-0.73+inset))" +
                       " L \(inner) Q \(p(0.44,-w))"
            }
            return " Q \(p(0.26,0.98-inset*0.57)) \(first) Q \(p(0.12,0.69-inset*0.32)) \(fork)" +
                   " C \(p(0.57,0.65-inset)) \(p(1.09,0.52-inset)) \(last)" +
                   " Q \(p(0.76,0.06+inset)) \(notch) Q \(p(0.77,-0.71+inset)) \(inner)" +
                   " Q \(p(0.55,-0.94+inset))"
        }
        put(edge,lock.ribbon([1,1,1,1,1,1],[-1,-1,-1,-1,-1,-1],turn:ends(0)))
        put(hair,lock.ribbon([0.93,0.91,0.91,0.9,0.9,0.87],[-0.88,-0.91,-0.92,-0.87,-0.86,-0.89],
                             turn:ends(comic ? 0.21 : 0.12)))
        // A broken reflected plane follows the bend before tapering into
        // the split. Leave a wedge of local colour under the darkest fold.
        put(comic ? edge : root,lock.ribbon([0.01,0.38,0.52,0.16,-0.24],
            [0.01,-0.92,-0.95,-0.91,-0.83],from:1,
            turn:" Q \(p(0.56,-0.34)) \(p(0.75,-0.89)) Q \(p(0.36,-0.68))"))
        put(bright ? sheen : root,lock.band([0.5,0.73,0.65,0.39,0.33],[0.5,-0.29,-0.42,0.25,0.33]))
        put(bright ? sky : sheen,lock.band([0.21,0.62,0.42],[0.21,0.27,0.42],from:1))
        let reflected=String(HexColor.mix(hair,bright ? sky : sheen,bright ? 0.77 : 0.62).dropFirst())
        put(reflected,lock.ribbon([0.47,0.83,0.58],[0.47,0.22,0.04],from:3,
            turn:" Q \(p(0.54,0.41)) \(p(0.78,0.26)) L \(p(0.13,0.27)) L \(p(0.31,0.12)) L"))
        // A thin return lifts away from the underside. Both tips emerge
        // from the same silhouette, even if the wind changes direction.
        let from=point(-0.38,0.88),to=point(long+0.02,-0.34)
        let normal=(to-from).normalized.perpendicular * -Double(s)
        let control=from.lerp(to,0.82)+normal*min(26,(to-from).length*0.58)
        let nib=normal*(comic ? 3.6 : ink ? 1.6 : 2.2)
        put(comic ? edge : root,"\(xy(from)) Q \(xy(control)) \(xy(to)) Q \(xy(control-nib)) \(xy(from))")
    }

    // Start with a single shadow mass behind the face. Round the
    // underside of the cut, then let the outer strands turn past it.
    func shapedNape() {
        let divided = !back && length<=370
        let e=length-(divided ? 24 : 9),w=(curl-(ink ? 13 : 0))/3
        put(edge,"54 184 C 32 61 108 6 187 6 C 294 0 370 82 346 193 Q 352 \(e-25) \(317+w) \(e) Q 270 \(e+15) 251 \(e+6) L 262 \(e-14) Q 235 \(e+8) \(204+w) \(e-1) Q 150 \(e+16) 137 \(e+14) L 140 \(e-12) Q 120 \(e+11) \(92+w) \(e+10) Q 43 \(e-17) 54 184")
        put(root,"59 184 C 42 66 102 13 187 11 C 288 4 362 85 341 193 Q 346 \(e-32) \(312+w) \(e-5) Q 270 \(e+9) 260 \(e+3) L 273 \(e-25) Q 230 \(e+4) \(202+w) \(e-9) Q 152 \(e+11) 143 \(e+7) L 149 \(e-23) Q 120 \(e+6) \(95+w) \(e+4) Q 52 \(e-24) 59 184")
        if back {
            put(hair,"57 162 Q 45 9 202 10 Q 340 17 344 170 Q 322 \(e-12) \(271+w) \(e-7) L 277 \(e-36) Q 262 \(e-8) 227 \(e-5) Q 247 \(e-17) 224 \(e-63) Q 201 \(e-23) 156 \(e-5) L 164 \(e-28) Q 145 \(e-13) \(107+w) \(e-7) Q 62 \(e-22) 57 162")
            let fullness=Double(max(0,hairWave))/13
            for i in 0..<5 {
                let a=Double([117,155,178,227,278][i])
                let h=Double(e+[11,6,1,14,3][i])
                let d=Double([-19,-25,-31,23,30][i])
                let width=Double([26,24,31,34,30][i])
                var centres=[Vec2](),offsets=[Vec2]()
                for j in 0...5 {
                    let t=Double(j)*0.2
                    let sway=d*[0.0,-0.5,-0.8,0.55,1,-0.2][j]*fullness
                    let drift=Double(w)*t*t*2.2
                    let x=a+(a-180)*t*0.24+sway+drift
                    centres.append(Vec2(x,78+(h-78)*t))
                    offsets.append(Vec2(width*[0.36,0.75,0.95,1.0,0.84,0][j],0))
                }
                let ribbon=Curl(centres:centres,offsets:offsets)
                put(root,ribbon.band([1,1,1,1,0.97,0],[0.99,0.89,0.71,-0.15,-0.40,0]))
                put(hair,ribbon.band([0.81,0.79,0.65,-0.20,-0.46,0],[-0.32,-0.4,-0.63,-0.8,-0.72,0]))
                put(i%2==0 ? sheen : edge,ribbon.band([-0.3,0.14,-0.18,-0.7],[-0.3,-0.45,-0.33,-0.7],from:1))
            }
        }
        for s in [-1,1] {
            let panel=curtain(s,face:false)
            if divided { cutEnds(panel,side:s);continue }
            let band=panel.band
            let bright=facesLight(s<0)
            put(edge,band([1,1,1,1,1,1,0],[-1,-1,-1,-1,-1,-1,0],0))
            put(hair,band([0.93,0.91,0.91,0.9,0.9,0.84,0],[-0.88,-0.91,-0.92,-0.87,-0.86,-0.86,0],0))
            put(comic ? edge : root,band([-0.44,0.3,0.12,0.72,0.45,0],[-0.44,-0.92,-0.95,-0.88,-0.93,0],1))
            put(bright ? sheen : root,band([0.5,0.73,0.65,0.39,0.33],[0.5,-0.29,-0.42,0.25,0.33],0))
            put(bright ? sky : sheen,band([0.21,0.62,0.42],[0.21,0.27,0.42],1))
            put(sheen,band([0.48,0.77,0.61],[0.48,0.19,0.61],3))
        }
        if back {
            put(sheen,"51 150 Q 49 34 191 12 Q 318 12 342 132 L 296 101 L 315 125 Q 263 92 208 113 L 221 95 Q 161 89 100 146 L 117 119")
            stroke(shine,71,109,107,34,195,47,5)
            stroke(shine,202,45,254,34,312,93,4)
        }
    }

    func shapedCrown() {
        if back {
            looseLock(-1,face:false)
            looseLock(1,face:false)
            return
        }
        let split=min(269,part+(profileNape ? 30 : Int(across*54)))
        let temple=profileNape ? 165 : 104+Int(across*63)
        let lift=max(0,hairWave)
        put(edge,"41 189 C 16 73 87 \(8-lift) 179 \(3-lift) C 301 \(-5-lift) 379 82 348 192 Q 300 141 \(split) 86 Q 124 145 92 202 L 77 178 L 60 200")
        put(hair,"46 185 C 21 71 90 \(14-lift) 178 \(8-lift) C 292 \(1-lift) 373 80 346 177 Q 296 134 \(split) 74 Q 140 127 91 187 L 80 166")
        put(sheen,"49 139 C 43 78 97 13 182 \(8-lift) Q 291 2 333 101 L 301 74 L 310 89 Q 246 34 160 74 L 187 52 Q 111 69 90 127 L 101 91")
        stroke(sheen,136,17,187,-12,260,18,6)
        if length<=370 && !profileNape {
            stroke(edge,301,57,380,96,354+lift*3,238,2)
            stroke(hair,356,199,372+lift*2,291,374+lift*3,length-11,2)
        }
        if partedCrown {
            // Meet the cap instead of looping out above a low crown.
            stroke(root,56,118,85,29,187,14-lift,2)
        } else { stroke(edge,54,104,71,25,184,-1-lift,2) }
        looseLock(-1,face:false)
        looseLock(-1,face:true)
        if !side { looseLock(1,face:true) }
        if let fringe=construction?.fringe,fringe != .sweep {
            partedFringe(fringe,split,temple)
        } else {
            sweptFringe(split,temple)
        }
        // Break the crown at the part. The shorter outer arc opens
        // into a wider section with a single fine, loose end.
        if hairWave>0 && length<=370 {
            let parting=split-15,high=3-2*lift
            put(edge,"\(parting) 35 C \(parting-20) \(high-36) 61 \(high+7) 40 128 C 63 \(high+36) \(parting-77) \(high+4) \(parting) 35")
            put(sheen,"\(parting+7) 43 C \(parting-18) \(high-25) 78 \(high+3) 55 98 Q 84 39 157 36 L 136 44 Q \(parting-5) \(high+6) \(parting+7) 43")
            stroke(edge,57,64,parting-83,high-44,parting-5,high+19,2)
        }
        if comic { comicCrown() }
        else if !ink { reflection() }
    }

    // The short cut exposes the ear. Tie the silhouette into the
    // existing hairline, with a longer swept crest for a tousled cut.
    func shapedCrop() {
        let s=part+(back ? 0 : Int(across*23))
        if hairWave<0 {
            let high=12+hairWave
            put(edge,"47 191 C 19 82 97 \(high) 188 \(high-2) C 304 \(high-9) 373 89 345 191 Q 312 120 \(s+11) 75 Q 137 99 88 212 L 73 181 L 59 212")
            put(hair,"52 183 C 24 84 101 \(high+4) 185 \(high+3) C 301 \(high-5) 364 86 344 172 Q 302 111 \(s+11) 67 Q 143 92 86 193 L 71 162 L 58 191")
            put(sheen,"54 144 Q 63 16 180 12 Q 304 7 342 132 Q 256 38 145 93 L 168 65 Q 108 86 92 124 L 106 92")
            if back {
                put(hair,"52 141 Q 190 34 344 112 Q 337 205 277 232 L 286 207 L 245 256 L 243 233 Q 197 265 136 247 L 138 229 Q 85 240 52 141")
            } else {
                let temple=94+Int(across*66)
                put(root,"\(s+9) 40 Q \(s-59) 73 \(temple) 193 L \(temple+4) 157 L \(temple-24) 196 Q \(temple-10) 59 \(s+9) 40")
                put(hair,"\(s+9) 41 Q \(s-61) 64 \(temple) 180 Q \(temple) 140 \(temple+15) 119 L \(temple-19) 184 Q \(temple-10) 58 \(s+9) 41")
                put(edge,"\(s) 68 Q \(s+8) 141 329 155 L 294 130 L 350 158 Q 312 73 \(s) 68")
                put(hair,"\(s-3) 61 Q \(s+21) 141 319 149 L 288 118 L 351 150 Q 319 61 \(s-3) 61")
                stroke(edge,s+6,58,s-61,61,temple-9,165,3)
                stroke(sheen,s+12,61,s+32,121,315,138,6)
            }
            stroke(shine,68,102,97,38,180,37,5)
            return
        }
        let k=hairWave
        let h=6-2*k
        let u=176+(part-200)/2
        // Two opposing arcs climb away from the part. The near one
        // curls underneath itself. The distant one follows the skull.
        put(edge,"41 159 Q 4 132 \(68-k) 69 Q 34 79 \(17-k) 110 C 39 29 \(u-96) 36 \(u-24) 16 Q \(u-47) \(h-24) \(u-91) \(h+14) Q \(u-27) \(h-45) \(u+15) \(h+19) C \(u+92) \(h-25) 344 29 \(368+k) 67 Q 340 45 294 45 Q 368 64 374 125 L 354 98 Q 339 57 \(u+27) 76 Q 120 45 41 159")
        put(hair,"39 150 Q 18 115 79 59 L 39 81 C 84 28 \(u-75) 45 \(u-18) 18 Q \(u-33) \(h-21) \(u-78) \(h+10) Q \(u-23) \(h-35) \(u+9) \(h+30) C \(u+65) \(h-24) 329 24 357 54 Q 311 26 260 40 Q 349 49 367 107 Q 307 39 \(u+37) 75 Q 113 54 39 150")
        put(sheen,"43 123 Q 64 46 \(u+7) 35 L \(u-17) 54 Q 112 59 61 113 L 77 84")
        put(sheen,"\(u+10) 35 Q 239 \(h-21) 345 48 Q 295 25 276 35 L 297 42 Q 267 28 \(u+10) 35")
        stroke(shine,53,84,90,43,146,45,5)
        stroke(edge,u-50,6,u-17,h-34,u+11,40,3)
        stroke(edge,314,46,385,68,381,153,3)
        if !back {
            let t=122+Int(across*71)
            put(edge,"\(t-65) 132 Q \(s-50) 43 \(s+43) 59 Q \(s-8) 69 \(t+24) 164 Q \(t+24) 136 \(t+40) 117 Q \(t+11) 139 \(t-11) 186 Q \(t-15) 158 \(t-10) 132 L \(t-39) 169")
            put(hair,"\(t-70) 130 Q \(s-39) 26 \(s+44) 56 Q \(s+5) 66 \(t+29) 148 Q \(t+35) 119 \(t+54) 101 Q \(t+8) 129 \(t-7) 171 L \(t-2) 116 L \(t-39) 159")
            stroke(sheen,s+7,57,t-24,108,t-47,144,9)
            stroke(edge,s-7,62,t+28,95,t+5,162,3)
        }
    }
}

// The close-up uses the measured head as its model sheet. These paints
// occupy iris coordinates (radius one) until the final lids are posed.
// They never change the index of an editable eyelid, mouth or hair lock.
extension DirectorPortrait {
    private struct IrisDome {
        // Endpoints of PortraitPen's limbal ring, in winding order.
        static let rim=[Vec2(-1,0),Vec2(-0.72,-0.78),Vec2(-0.21,-1),Vec2(0.21,-1),
                        Vec2(0.72,-0.78),Vec2(1,0),Vec2(0.71,0.71),Vec2(0,1),Vec2(-0.71,0.71)]
        let nodes:[Vec2]
        let centre,axis:Vec2
        let height:Double
        init?(_ disk:VectorShape) {
            let p=disk.commands.prefix(9).compactMap(\.endPoint)
            guard p.count==9,disk.commands.count==11 else { return nil }
            nodes=p
            centre=(p[0]+p[5])*0.5
            axis=(p[5]-p[0])*0.5
            height=max(0,p[7].y-(p[2].y+p[3].y)*0.5)
        }

        // A clock is read in the coordinate system of its own reflected
        // rim. Mapping the hand and the rim through different iris sectors
        // can visibly change the indicated minute. Fit one ellipse inside
        // all nine moving edges and use its axes for every mark and hand.
        func dial(offset:Vec2,radius:Double,extent:Double) -> (Vec2,Vec2,Vec2) {
            let origin=paint(Vec2(axis.x<0 ? -offset.x : offset.x,offset.y))
            let u=axis.x<0 ? -axis : axis
            let v=(nodes[7]-(nodes[2]+nodes[3])*0.5)*0.5
            var size=radius
            for i in nodes.indices {
                let edge=nodes[(i+1)%nodes.count]-nodes[i]
                var normal=Vec2(-edge.y,edge.x)
                if (centre-nodes[i]).dot(normal)<0 { normal = -normal }
                let reach=extent*hypot(u.dot(normal),v.dot(normal))
                if reach>1e-10 {
                    let room=max(0,(origin-nodes[i]).dot(normal))
                    size=min(size,0.94*room/reach)
                }
            }
            return (origin,u*size,v*size)
        }

        // Use the *moving* nine-sided aperture. Convex combinations
        // of matching endpoints follow the same in-betweens as the
        // source curves, including the foreshortened far eye.
        func paint(_ q:Vec2) -> Vec2 {
            for i in Self.rim.indices {
                let j=(i+1)%Self.rim.count
                let a=Self.rim[i],b=Self.rim[j]
                let x=q.x*b.y-q.y*b.x,y=a.x*q.y-a.y*q.x
                if x >= -1e-10,y >= -1e-10 {
                    let scale=max(a.x*b.y-a.y*b.x,(x+y)/0.97)
                    return centre+((nodes[i]-centre)*x+(nodes[j]-centre)*y)/scale
                }
            }
            return centre
        }
    }

    // Unequal tapered fibres, a dark inner collar and a broken pool of
    // refracted colour. The top of the iris remains in the lash shadow.
    private static func irisFibres(_ model:DirectorPortrait,_ key:String) -> VectorArt {
        let graphic=model.style == .comic
        let base="#"+model.iris
        let light=HexColor.mix(HexColor.mix(base,key,0.54),"#FFF4C6",0.51)
        let dark=HexColor.mix(base,"#120E27",0.77)
        let hue=HexColor.mix(base,key,0.42)
        var shapes=[VectorShape]()
        func p(_ a:Double,_ r:Double) -> Vec2 { Vec2(r*sin(a),r*cos(a)) }
        func arc(_ start:Double,_ end:Double,_ radius:Double,_ width:Double,
                 _ colour:String,_ alpha:Double) {
            let a=(start+end)*0.5
            let outer=radius/cos((end-start)*0.5)
            let tip=p(start,radius)
            let line:[PathCommand]=[.move(tip),.quad(control:p(a,outer),to:p(end,radius)),
                .quad(control:p(a,outer-width),to:tip),.close]
            shapes.append(.init(fillHex:colour,commands:line,opacity:alpha))
        }
        arc(-1.17,-0.03,0.46,0.119,dark,0.87)
        arc(0.13,1.24,0.47,0.103,dark,0.80)
        let count=graphic ? 7 : 22
        for i in 0..<count {
            let u=Double(i)/Double(count-1)
            let phase=Double(i)*2.40+Double(model.irisSize)*0.31
            let a = -1.54+3.08*u+0.035*sin(phase)
            let width=(graphic ? 0.084 : 0.033)*(1+0.25*cos(phase))
            let outside=0.81+0.045*sin(phase*1.7)
            let inside=0.53+0.074*cos(phase)
            let mid=(outside+inside)*0.5
            let start=p(a,inside)
            let ink:[PathCommand]=[.move(start),.quad(control:p(a+width,mid),to:p(a+width*0.47,outside)),
                                   .line(p(a-width,mid+0.027)),.close]
            let colour=i%3==1 ? dark : i%2==0 ? light : hue
            shapes.append(.init(fillHex:colour,commands:ink,opacity:graphic ? 0.76 : 0.42+0.22*sin(phase)))
        }
        arc(-1.27,-0.52,0.76,0.094,light,0.74)
        arc(-0.28,0.31,0.82,0.092,light,0.90)
        arc(0.61,1.29,0.77,0.071,hue,0.78)
        if !graphic {
            for a in [-1.04,-0.88,0.39] {
                let r=a == -1.04 ? 0.048 : 0.024
                shapes.append(.init(fillHex:light,commands:Shapes.ellipse(center:p(a,0.62),rx:r,ry:r*0.75)))
            }
        }
        return VectorArt(shapes:shapes)
    }

    // Derive a reflected image from the staged fixture. The dial's face,
    // hand tips, pane perspective and light colour belong to this set.
    // Unknown or redrawn fixtures have no substitute image.
    private struct CornealSource {
        let kind:String
        let plate:Layer
        let art:VectorArt
        private struct Hand {
            let centre,ray:Vec2
            let tip:Int
            let indices:Range<Int>
        }
        private var hands=[Hand]()

        // Read the animated drawing, including recoil and earlier shots.
        // The local glass image is already reflected in x, so positive
        // rotation on the clock moves counterclockwise in this plane.
        func projected(_ rest:[Vec2],at t:Double) -> [Vec2] {
            guard !hands.isEmpty,let frame=plate.pointAnimation?.positions(at:t) else { return rest }
            var points=rest
            for hand in hands {
                let ray=frame[hand.tip]-hand.centre
                let angle=atan2(hand.ray.y,hand.ray.x)-atan2(ray.y,ray.x)
                for i in hand.indices { points[i]=rest[i].rotated(by:angle) }
            }
            return points
        }

        /// Reflect the same four groups of glazing, with a shared
        /// mirror axis. Each uses its own actual ignition track. The
        /// full facade would hide the pupil, so omit walls and frames.
        init?(pane:Int,glass:VectorShape,plate:Layer,group:Rect,light:String) {
            guard group.width>8,group.height>8 else { return nil }
            let unit=min(1.77/group.width,1.25/group.height)
            let scale=AffineTransform.scale(-unit,min(unit*1.45,1.25/group.height))
            let shift=AffineTransform.translation(group.center * -1)
            var surface=glass
            surface.gradient=nil
            surface.fillHex=HexColor.mix(glass.fillHex,light,0.38)
            surface.opacity=0.85
            self.plate=plate
            kind="window-\(pane)"
            art=VectorArt(shapes:[surface]).transformed(by:scale*shift)
        }

        init?(_ item:DirectorScenery.Piece,plate:Layer,look:DirectorBoard.OriginalLook) {
            guard let source=plate.art,let lights=item.lights,let face=lights.first(where:{
                $0.field == .dial || $0.field == .lantern || $0.field == .beacon
            }),source.shapes.indices.contains(face.path) else { return nil }
            let origin=source.shapes[face.path]
            let box=Rect.bounding(points:LiveCloth.polygon(origin))
            guard box.width>1,box.height>1 else { return nil }
            self.plate=plate
            let white=HexColor.mix(look.light,"#FAFFFF",0.72)
            let metal=HexColor.mix(look.air,white,0.50)
            let shadow=HexColor.mix(look.shadow,"#151226",0.55)
            var shapes=[VectorShape]()
            func add(_ c:String,_ points:[Vec2],_ alpha:Double) {
                guard let first=points.first else { return }
                let commands=[PathCommand.move(first)]+points.dropFirst().map { PathCommand.line($0) }+[.close]
                shapes.append(.init(fillHex:c,commands:commands,opacity:alpha))
            }
            func disc(_ c:String,_ r:Double,_ alpha:Double,_ gradient:Gradient?=nil) {
                shapes.append(.init(fillHex:c,commands:Shapes.ellipse(center:.zero,rx:r,ry:r),
                                    opacity:alpha,gradient:gradient))
            }
            switch face.field {
            case .dial:
                let topology=source.pointTopology
                let hands=topology.indices.filter { topology[$0]=="MLLQLLQLZ" }
                guard hands.count==2,let first=hands.first,first>=face.path+13 else { return nil }
                let colour=HexColor.mix(origin.fillHex,white,0.36)
                // Keep the reflected face transparent over the dark pupil.
                // The crystal picks up a broken edge, not a second limbus.
                disc(colour,1,0.68,.ramp([(0,metal+"03"),(0.60,colour+"28"),(0.81,white+"47"),
                                          (0.94,colour+"29"),(1,metal+"00")],
                                         from:.init(0.5,0.5),to:.init(0.5,0.5),radius:0.5))
                func local(_ point:Vec2) -> Vec2 {
                    let q=(point-box.center)/(0.5*box.width)
                    return Vec2(-q.x,q.y)
                }
                for i in (first-12)..<first {
                    let corners=source.shapes[i].commands.prefix(4).compactMap(\.endPoint)
                    guard corners.count==4 else { return nil }
                    let mark=local(corners.reduce(.zero,+)/4)
                    guard (0.68...0.99).contains(mark.length) else { return nil }
                    let ray=mark/mark.length,wide=(i-first)%3==0
                    let side=Vec2(-ray.y,ray.x)*(wide ? 0.045 : 0.027)
                    let a=ray*(wide ? 0.69 : 0.77),b=ray*0.91
                    let exposure=0.66-0.24*ray.y-0.09*ray.x
                    add(wide ? white : metal,[a-side,b-side,b+side,a+side],exposure*(wide ? 0.91 : 0.52))
                }
                let moving=plate.tags.contains("film-dial-motion")
                let controls=moving ? PointEditing.points(in:source) : []
                for (n,i) in hands.enumerated() {
                    guard let point=source.shapes[i].commands[4].endPoint else { return nil }
                    let tip=local(point)
                    guard (0.3...0.89).contains(tip.length) else { return nil }
                    let ray=tip/tip.length
                    let side=Vec2(-ray.y,ray.x)*(n==0 ? 0.063 : 0.035)
                    if moving {
                        let ref=PointRef(shape:i,command:4,role:.anchor)
                        guard let index=controls.firstIndex(where:{ $0.ref==ref }) else { return nil }
                        let start=PointEditing.points(in:VectorArt(shapes:shapes)).count
                        self.hands.append(.init(centre:box.center,ray:point-box.center,
                                                tip:index,indices:start..<(start+5)))
                    }
                    add(n==0 ? colour : white,[ray * -0.11-side,tip*0.72-side,tip,tip*0.72+side,ray * -0.11+side],0.73)
                }
                disc(white,0.075,0.82)
                // Taper the bevel at both ends. Leave the lower arc open
                // to the light refracted by the iris underneath.
                func bevel(_ a:Double,_ b:Double,_ width:Double,_ alpha:Double) {
                    func q(_ angle:Double,_ r:Double) -> Vec2 { Vec2(sin(angle)*r,-cos(angle)*r) }
                    let mid=(a+b)*0.5,r=0.965/cos((b-a)*0.5)
                    let start=q(a,0.965)
                    let line:[PathCommand]=[.move(start),.quad(control:q(mid,r),to:q(b,0.965)),
                                            .quad(control:q(mid,r-width),to:start),.close]
                    shapes.append(.init(fillHex:colour,commands:line,opacity:alpha))
                }
                bevel(-1.82,-1.01,0.125,0.64)
                bevel(-0.76,0.46,0.079,0.54)
                bevel(0.62,1.29,0.049,0.37)
                kind="dial"
            case .lantern:
                let panes=lights.filter { $0.field == .glass }.map(\.path)
                guard panes==[8,9,10],let bounds=DirectorSetDrawing.lanternEnvelope(source.shapes),
                      bounds.height>0 else { return nil }
                let amber=source.shapes[8].fillHex
                let halo=Gradient.ramp([(0,white+"82"),(0.55,amber+"65"),(1,amber+"00")],
                                       from:.init(0.5,0.5),to:.init(0.5,0.5),radius:0.5)
                disc(amber,1,0.82,halo)
                for i in [7]+panes+[18,22,24,26,28] {
                    let shape=source.shapes[i]
                    let points=LiveCloth.polygon(shape).map { point -> Vec2 in
                        let v=(point-bounds.center)*(1.77/bounds.height)
                        return Vec2(-v.x,v.y)
                    }
                    guard points.count>=3 else { return nil }
                    let colour=panes.contains(i) ? shape.fillHex : i==7 ? shadow : HexColor.mix(amber,shape.fillHex,0.58)
                    add(colour,points,i==8 ? 0.94 : 0.73)
                }
                kind="lantern"
            case .beacon:
                guard source.shapes.count==5 else { return nil }
                let hue=source.shapes[3].fillHex
                disc(hue,1,0.8,.ramp([(0,white),(0.25,hue+"A5"),(1,hue+"00")],
                                     from:.init(0.5,0.5),to:.init(0.5,0.5),radius:0.5))
                add(hue,[Vec2(-0.97,0),Vec2(0,-0.08),Vec2(0.88,0),Vec2(0,0.074)],0.85)
                disc(white,0.16,1)
                kind="beacon"
            default: return nil
            }
            art=VectorArt(shapes:shapes)
        }
    }

    static func cornealPaint(part:DirectorPart,head:Layer,body:Layer,board:DirectorBoard,
                             cuts:[Range<Int>],locations:[String],sets:[String:DirectorScenery]?,
                             targets:[Int:Vec2],in p:Project) throws -> [Layer] {
        guard board.cast.count==1,let model=part.portrait,let groups=part.eyeGroups,
              (groups.count==2 && model.threeQuarter != nil) || (groups.count==1 && ProfileEye(part) != nil),
              let look=board.originalLook,look.style != nil,
              let rest=head.art,head.tags.contains(DirectorStage.eyeTag),
              cuts.count==board.shots.count,locations.count==cuts.count else { return [] }
        let clock=p.frameClock,slots=groups.map { $0.first+2 }
        var base=[IrisDome](),centres=[Vec2](),offsets=[Vec2]()
        let topology=rest.pointTopology
        for i in slots {
            guard i>=2,i+2<rest.shapes.count,topology[i]=="MQQLQQQQQQZ",
                  rest.shapes[i-1].gradient?.stops?.map(\.offset)==archedLid,
                  let disk=IrisDome(rest.shapes[i]),disk.height>1,abs(disk.axis.x)>0.5 else { return [] }
            base.append(disk)
            let white=Rect.bounding(points:LiveCloth.polygon(rest.shapes[i-1]))
            centres.append(disk.centre-white.center)
            // Reserve the original pair of glints on the key side.
            let glint=VectorArt(shapes:[rest.shapes[i+2]]).bounds.center
            let dx=(glint.x-disk.centre.x)/abs(disk.axis.x)
            offsets.append(abs(dx)<0.20 ? Vec2(0,0.245) : Vec2(dx<0 ? 0.273 : -0.273,0.034))
        }
        var detail=Set<Int>()
        for (i,cut) in cuts.enumerated() where !cut.isEmpty && board.shots[i].actorView==nil {
            let shot=board.shots[i]
            let close=[DirectorBoard.DetailLens.eyes,.face].contains {
                head.tags.contains("director:detail:\(i+1):"+$0.rawValue)
            }
            if close || (shot.lens=="推进" && p.camera.zoom.value(at:clock.seconds(cut.upperBound-1))>=4) {
                detail.insert(i)
            }
        }
        guard !detail.isEmpty else { return [] }
        var result=[Layer]()
        func bake(_ image:VectorArt,_ source:CornealSource?,shots:Set<Int>) throws {
            let points=PointEditing.points(in:image).map(\.position)
            let total=shots.reduce(0) { $0+cuts[$1].count }
            guard !points.isEmpty,total>0,points.count<=min(4096,1_000_000/total)/slots.count else { return }
            var keys=[VectorPointKey](),alpha=[Keyframe]()
            let scale=source?.kind=="beacon" ? 0.39 : 0.563
            let dial=source?.kind=="dial"
            // Include off-curve controls in the inscribed reflection.
            let extent=dial ? points.map { $0.length*(1.06-0.075*$0.dot($0)) }.max() ?? 1 : 1
            for (i,cut) in cuts.enumerated() where !cut.isEmpty {
                guard shots.contains(i) else {
                    alpha.append(.init(time:clock.seconds(cut.lowerBound),value:0,easing:.segmentStep))
                    continue
                }
                for f in cut {
                    try Task.checkCancellation()
                    let t=clock.seconds(f),end=f==cut.upperBound-1
                    guard let posed=head.vectorArt(at:t,samplingPaint:false),posed.shapes.count==rest.shapes.count else { return }
                    let mirror=body.anim.scaleX.value(at:t)<0 ? -1.0 : 1.0
                    let angle=head.anim.rotation.value(at:t)+mirror*body.anim.rotation.value(at:t)
                    let roll = -angle*Angle.deg2rad
                    let zoom=p.camera.zoom.value(at:t)
                    let size=2*abs(base[0].axis.x)*zoom
                    // Resolve fibres only at close range. At a blink the
                    // specular image goes first, the pigment just after.
                    var strength=min(1,max(0,(size-13)/38))
                    var xy=[Vec2]()
                    xy.reserveCapacity(slots.count*points.count)
                    let reflected=source?.projected(points,at:t) ?? points
                    for (j,slot) in slots.enumerated() {
                        guard let disk=IrisDome(posed.shapes[slot]) else { return }
                        let open=disk.height/base[j].height
                        let visibility=min(1,max(0,(open-(source==nil ? 0.28 : 0.46))/0.36))
                        strength=min(strength,visibility*visibility*(3-2*visibility))
                        guard source != nil else {
                            xy+=points.map { disk.paint($0) }
                            continue
                        }
                        let white=Rect.bounding(points:LiveCloth.polygon(posed.shapes[slot-1]))
                        let drift=(disk.centre-white.center-centres[j])/abs(base[j].axis.x)
                        let offset=offsets[j]-Vec2(tanh(drift.x)*0.103,tanh(drift.y)*0.089)
                        let face=dial ? disk.dial(offset:offset,radius:scale,extent:extent) : nil
                        for uv in reflected {
                            // Foreshorten the rim on the convex surface,
                            // and keep the reflected vertical in set space.
                            let ray=Vec2(mirror*uv.x,uv.y).rotated(by:roll)
                            let projected=ray*(1.06-0.075*uv.dot(uv))
                            if let (origin,u,v)=face {
                                xy.append(origin+u*projected.x+v*projected.y)
                            } else {
                                let q=offset+projected*scale
                                xy.append(disk.paint(Vec2(disk.axis.x<0 ? -q.x : q.x,q.y)))
                            }
                        }
                    }
                    if let source {
                        strength*=min(1,max(0,source.plate.anim.opacity.value(at:t)))
                    }
                    keys.append(.init(time:t,positions:xy,easing:.linear,hold:end))
                    alpha.append(.init(time:t,value:strength,easing:end ? .segmentStep : .linear))
                }
            }
            // Start the editable drawing on the clearest exposure. A
            // first frame with a closed eye has no usable bounding box.
            var plates=image.shapes
            if slots.count==2 {
                // Reflect less of the distant clock into the receding eye.
                // Retain its hand angles even as the far socket narrows.
                let turn=(model.view == .front ? 0 : Double(model.threeQuarter?.degrees ?? 0))*Angle.deg2rad
                let transmission=source?.kind=="dial" ? 1.0-0.97*sin(turn) : 1.0
                for var shape in image.shapes {
                    shape.opacity*=transmission
                    plates.append(shape)
                }
            }
            guard let exposure=alpha.max(by:{ $0.value<$1.value }),exposure.value>0.01,
                  let open=keys.first(where:{ $0.time==exposure.time }),
                  let art=VectorArt(shapes:plates).replacingPositions(open.positions) else { return }
            var track=VectorPointAnimation(art:art)
            track.keys=keys
            try track.validate(for:art)
            let tag=source.map { "director:cornea:"+$0.kind } ?? "director:iris-fibres"
            var layer=DirectorStage.vector(source==nil ? "虹膜细纹" : "眼中倒影",art.shapes,source==nil ? 26 : 27)
            layer.parentID=head.id
            layer.boundBoneIDs=head.boundBoneIDs
            layer.rigidBindOffset=head.rigidBindOffset
            // The first key can be the instant of lid contact. Keep
            // the swept extent so the editor does not cull the reopening.
            layer.bounds=keys.reduce(art.bounds) { $0.union(Rect.bounding(points:$1.positions)) }
            layer.tags=[tag]
            layer.pointAnimation=track
            layer.anim.opacity.keys=alpha
            result.append(layer)
        }
        try bake(irisFibres(model,look.light),nil,shots:detail)
        for place in Set(detail.map { locations[$0] }).sorted() {
            let watched=detail.filter { locations[$0]==place && targets[$0] != nil }
            guard !watched.isEmpty,let item=sets?[place]?.watchedPiece,
                  let plate=p.layers.first(where:{ $0.name==place+" · "+item.name && $0.tags.contains("film-set:"+place) })
            else { continue }
            if let bank=item.building,let glass=plate.art?.shapes,bank.panes.count==4,
               bank.panes.allSatisfy(glass.indices.contains) {
                let group=Rect.bounding(points:bank.panes.flatMap { LiveCloth.polygon(glass[$0]) })
                for k in bank.panes {
                    let pane=p.layers.first { $0.tags.contains("film-set:"+place) && $0.tags.contains("film-window-path:\(k)") }
                    if bank.ignite != nil,pane==nil { continue }
                    guard let source=CornealSource(pane:k,glass:pane?.art?.shapes.first ?? glass[k],
                                                   plate:pane ?? plate,group:group,light:look.light) else { continue }
                    try bake(source.art,source,shots:watched)
                }
            } else if let source=CornealSource(item,plate:plate,look:look) {
                try bake(source.art,source,shots:watched)
            }
        }
        return result
    }
}
