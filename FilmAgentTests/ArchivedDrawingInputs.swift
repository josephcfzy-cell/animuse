import Foundation

// Input contracts for the historic decoder checks in KeyArtChecks only.
// Excluded from the iOS target and the live GLM host. Archived projects
// contain their own art and never need to commission measurements again.

extension DirectorPortrait.Anatomy {
    static let directions="""

    Inside the portrait measurement record design an "anatomy" object for this individual. Optional integers -10..10, 0 neutral. faceWidth (long/narrow to broad), eyeWidth (short to wide lids), browWeight (fine to heavy), mouthWidth (small to wide). With figure also choose legs (short legs / long trunk to long legs / short trunk), reach (short to long arms), hips (narrow to broad pelvis), shoulderSlope (square to sloping), fingerLength (short to long fingers on both hands, independent of clothing). Draw from the occupation, posture, age and description. Keep identity separate from emotion and acting.
    """
}

extension DirectorPortrait {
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
                    + "\n"+board.sharedAssetDirection+board.archivedFigureBrief(actor)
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

extension DirectorFigure.Form {
    static let directions="""

    Include "form" INSIDE "figure" for a human figure. Use the prose and acting to choose these integers independently. turn is the torso yaw in degrees, 0 (square to us) to 60 (strong turn), unsigned. For a threeQuarter head the chest can face a different direction from the face. Omit turn on a one-eye walking profile. The other three run from -10 to 10. taper describes the waist relative to the ribs (-10 full and straight, +10 strongly tapered). upperArm describes the actual arm (-10 wiry, +10 heavily muscled). lean describes where the upper body rests over the hips (-10 drawn back, 0 centred, +10 leaning into the facing direction). Derive shoulder breadth from figure.build, not muscle or jacket size. Keep the actor's measurements consistent. Do not copy the sample or assign a physique by art style.
    """
}

extension DirectorFigure.LongHair {
    static let directions="""

    When the story gives this figure hair past the shoulders, include "longHair" INSIDE "figure", e.g. "longHair":{"shape":"loose","length":3,"volume":2,"wave":-4}. Choose loose (falling curtains), ponytail (high gathered tail) or braid (interwoven plait). Optional integers -10..10 set length from shoulder blades to waist, volume from fine to full and wave from straight to undulating. The fifth features value now controls the shorter framing strands, use 0 for a natural length. The sixth steers the wind and the motion of the ends. Use 0 for still air. Use fringe and part as usual. Omit hairpin for ponytail and braid. Omit longHair for short hair or a bun without trailing lengths.
    """
}

extension DirectorFigure.Garment {
    static let directions="""

    Design the clothing for this individual. Include a "garment" object INSIDE "figure". Match the stated neckline, visible underlayers, condition and fastening before inventing any details. A worn-open jacket exposes the shirt. A lowered hood belongs on the shoulders. Choose fabric (denim, canvas, wool, leather, nylon, cotton) and wear (0..10 integer, new to heavily abraded edges) from the story, occupation and era. For tailored and flight also choose collar (spread for folded shirt points, rib for knitted bomber trim, stand for an upright band, lapel for a notched coat, hood for a lowered hood) and closure (zip, buttons, open). The accent colour appears in the underlying shirt or trim. A wrap already has a crossed binding, omit collar and closure. Keep all these choices across angles. Do not give every character a uniform, scarf or metal trim.
    For tailored or flight, if the person wears something tied at the neck, add neckwear INSIDE garment. Give it kind (tie for a necktie, kerchief for a knotted silk square, scarf for a folded winter scarf) and tint (its own six-digit RGB, independent of the shirt). Match each character separately. A necktie normally goes with lapel or spread. Omit neckwear on a bare neckline and on wrap.
    For a character with specific shoes or boots include "footwear" INSIDE garment. Use kind "sneaker" for low sports shoes, "canvas" for low plimsolls, "oxford" for lace-up dress shoes, "boot" for tall boots or "workboot" for ankle-high work boots. Set upper and sole as separate six-digit RGB strings, plus optional trim for the laces and side panels. Use the source's colours. Omit footwear for ordinary costume boots when their details are unspecified. A specific sole or lace colour belongs here, never in trousers.
    Only when a particular sewn button on the closed front of the coat matters, use closure "buttons" and add "button" INSIDE garment. It has position (upper for the chest, middle, or lower near the waist), face (the button's own six hex RGB digits) and thread (sewing thread, six hex RGB digits). Match the prose, including a replacement button that differs from the others. Use a dark cloth-relative colour for ordinary horn if the thread alone is the focus. Omit button for generic rows of buttons, cuffs, pins, zippers or an open coat.
    """
}

extension DirectorFigure {
    static let easeDirections="""

    Choose figure.ease for the amount of spare cloth. Integer -10..10, default 0. Use negative for fitted sleeves and a close chest, positive for a roomy jacket over layers or billowing robes. Keep the same person's build and shoulderSlope independent of clothing. Reuse ease across angles and actions.
    """

    static let instructions="""

    FULL HUMAN FIGURE. For an upright adult in trousers with boots or low lace-up shoes, prefer this option when the design calls for a tailored uniform or coat, short flight jacket or crossed wrap tunic. In this case the ENTIRE pieces array has just the portrait head. Add "figure" INSIDE portrait. This replaces the manual body/limb, hand, layered garment and mouth instructions. Use x=0 y=-416, head size 76–88. The figure object contains cut, coat, trousers, accent, metal, build, stance, hem, form, garment and ease. The four colours coat, trousers, accent, metal each use six RGB hex digits without #.
    Select the silhouette from the person’s trade, daily life, era and stance in the passage. Clothing and grooming are independent of the painting style.
    Choose cut ("tailored", "flight", "wrap"), four six-digit RGB colours, build (slender to broad shoulders), stance (-10 braced wide with weight back, 0 balanced, +10 narrow with weight forward) and hem (short to long within that cut). The three measurements are integers from -10 to 10. Optional emblem is star, leaf or crescent, only if appropriate. Choose stance for the resting beat: negative for holding ground, zero for standing at attention, positive for leaning into an approach. The shoulders, belt and supporting leg follow this choice. Use the story, palette, era and occupation. No extra pieces. The engine constructs both fully articulated arms with five independent fingers, legs, footwear, cuffs and the whole outfit in every view. For other silhouettes, custom props worn on the body, complex outfits, concealed hands or nonhuman anatomy, omit figure and draw separate pieces as instructed.
    """ + easeDirections + Form.directions + Garment.directions + LongHair.directions
}

extension DirectorSetDrawing {
    static let instructions = """

    OPTIONAL PERSPECTIVE PAINT for original sets. For architecture or landscapes prefer a shared layout and compose individual planes with paint. Keep bespoke story silhouettes in paths. Choose only elements actually in this location. Example top-level field:
    "layout":{"vanish":1350,"horizon":600,"shadow":"101A38","air":"568BC4","light":"FFF4D2","accent":"FF914C","seed":28}
    Match the palette to this beat. Vanish x 0..1920, horizon y 380..680, optional integer seed. Set layout.lightX (integer -100..2020) to the horizontal position of the distant light. If omitted, the largest far glow sets the light, otherwise the sky is lit from the centre. Set layout.wetness (0 matte to 100 rain-slick) to control paving reflections. The engine casts character shadows on paving in directional light and reflects boots on wet paving. Leave actors, their shadows and shoe reflections out of the background. Without it rain or a reflected arcade implies wet stone. For dry ground omit reflection and shimmer. On any named piece replace paths with e.g. "paint":{"kind":"arcade","x":2020,"y":800,"size":720}. May add paths over it (lights index your paths). Painter order, exact landmark and depths still apply. With layout use 3–16 pieces, max 40 contours per piece and 320 total after expansion. Approximate costs:
    far: sky (21, clear costs 5), ridge (8, y crest baseline, size relief), town (35, y base, size building height, roofs "gables" for receding tiled streets or "towers" for a tall skyline).
    Choose paint.clouds on sky for the story, e.g. "paint":{"kind":"sky","clouds":"veil","rise":24}. Use "cumulus" for sunlit billows, "storm" for a dark ceiling, "veil" for high thin streaks or "clear" for open sky. Omit clouds to infer storm with rain or cumulus otherwise. Use layout.accent for the horizon hue. Optional size controls cloud height, rise for wind shear (negative drifts left, positive right, 0 holds still, omit to follow rain).
    Landscape brushes for any depth: pine (33, x,y root, size height, rise signed sideways lean), pagoda (up to 39, x,y base, size height, tiers 2..7), lake (35, y waterline, reflects the last ridge by default or name a previous ridge in source). Mid and near pines of size 160+ sway with rain drift or, in dry weather, cloud drift. Set rise on the pine for its resting lean. A wash, sun or other custom shape can be its own paths piece. Set field:"vertical" on a light to span the exact contour height.
    mid: paving (37, horizon<y<840), arcade (36, x,y near outside foot, y>horizon, x at least 320 from vanish on either side, size height), rail (y base, size height, metal by default, use stone:true for a stone balustrade, size 48..240), eave (26, y from top to lower edge at left, usually 90..275, rise signed change at right), clock (22, x,y centre, size radius, minute 0..719 since twelve), lamp (14–18, x,y lit centre, size half-width 20..34 for an ordinary background pendant, 62..84 for a landmark), beacon (5, distant light point near horizon, x,y centre, size 8..24 diameter, independent of landmark, optional watch and ignite), glow (1, x,y centre, size radius, own layer opacity 20–65).
    For a view into an indoor theatre use a single far auditorium (40 paths, x aisle, tint seat upholstery, trim brass details, no sky or town). Its balcony already includes a curved brass rail. For lit wall sconces set "sconces":true inside auditorium.paint. Keep this rail above the seats. A separate rail crosses the stalls. A lamp hangs from a long overhead cord, use it only for a real pendant. For actual stages, halls and prosceniums use curtain (mid or near, 38 paths, two gathered wings and a valance, x opening centre, y hem height, size 420–840 half opening, tint the cloth, trim the cord). Open-air stages can show distant scenery between the wings. For a wooden deck use boards:true on paving and tint the wood. Use neither for ordinary stone.
    For railway platforms, place mid tracks (rails and overhead line, optional x for first pole) before paving. Only for an actual visible car add mid train after tracks and before paving. For a visible ferry add mid ferry after lake and before paving. train and ferry take x (centre at rest), size (560..1100, half the length of a train car or full length of a ferry), tint (body colour), optional trim (train stripe or ferry funnel colour), optional travel with action arrive, depart or pass, direction left or right, first and optional last (one-based local shot numbers). Omit travel if stationary.
    near: shimmer (20, moving glints, x aligned to light, y start on paving or water, size width), rain (32, one animated curtain, opacity 25–50, rise horizontal drift per 100 down, optional y first wet ground for splashes), or custom framing paths. For wet surfaces add {"name":"wet stone","depth":"mid","opacity":45,"paint":{"kind":"reflection","source":"exact earlier arcade name"}} (13 paths) after the arcade. Rain breaks the window reflections into moving ripples. glow and shimmer can take source naming an earlier lamp to align automatically. Integers x -100..2020, y 0..1080, size 8..1100, rise -500..500. Optional paint.tint overrides local colour. Only train, ferry, curtain and auditorium use trim. Omit it on all other brushes. Only town takes roofs ("gables" or "towers"). Omit layout for fully freehand sets.
    """


    static func brushBrief(system:String,input:String) -> String? {
        // Preserve focus instructions, correction requests and unstyled art.
        guard system==DirectorScenery.instructions+"\n"+DirectorScenery.productionInstructions,
              input.hasSuffix(instructions) else { return nil }
        return String(input.dropLast(instructions.count))
    }
}

extension DirectorBoard {
    func archivedFigureBrief(_ actor:Int) -> String {
        guard let style=originalLook?.style,cast.indices.contains(actor) else { return "" }
        let relevant=shots.indices.filter { shots[$0].moves.indices.contains(actor) }
        let close=portraitShots(actor)
        let active=relevant.filter { shots[$0].moves[actor] != "静候" }
        var selected=Set<Int>()
        let zipShot=relevant.first { shots[$0].handBeat == .zipUp }
        if let zipShot { selected.insert(zipShot) }
        let fastening=relevant.first { shots[$0].lens==DetailLens.button.rawValue }
        if let fastening { selected.insert(fastening) }
        let footwear=relevant.first { shots[$0].lens==DetailLens.shoes.rawValue }
        if let footwear { selected.insert(footwear) }
        for i in close+active+relevant where selected.count<3 { selected.insert(i) }
        let cues=selected.sorted().map { i in
            let s=shots[i]
            return "\(i+1) \(s.lens) · \(s.moves[actor]) · \(s.beat)"
        }
        var brief="\n"+style.rawValue+" · "+cues.joined(separator:" / ")
        if heldInsert != nil {
            brief+="\nThe engine will pose the measured arm, hand and separate prop. Provide a complete figure with two arms. Keep the garment and hands clear of the object itself."
        }
        if footwear != nil {
            brief+="\nThe audience sees the actor's own shoes or boots. Include footwear inside garment (boot for tall boots, workboot for short work boots), with the exact style, upper, sole and trim (laces or piping) from the text. Keep the complete body record."
        }
        if zipShot != nil {
            brief+="\nThe actor pulls their own jacket zip up. Include the complete figure and garment, closure \"zip\", collar stand, rib, spread or hood. Leave the placket clear of neckwear. Keep the measured arm at rest. The engine will pose the fingers and fasten the jacket."
        }
        if fastening != nil {
            brief+="""

            衣扣特写 photographs the actor's own placket. Return the full measurement record including all required figure fields. Use closure "buttons". Add this one nested object inside figure.garment alongside fabric, wear, collar and closure:
            "button":{"position":"<upper|middle|lower>","face":"<RGB>","thread":"<RGB>"}
            All three keys are required. Replace each placeholder with one choice from the story. RGB is a string of six hex digits without #. Do not drop coat, trousers, accent, metal, build, stance or hem from figure.
            """
        }
        let motions=shots.compactMap { $0.originalPerformance?.first { $0.actor==actor && $0.requiresLegs } }
        if !motions.isEmpty {
            // A moving actor is still drawn at rest. Supply only the
            // range, never the path list or performance keyframes.
            let poses=motions.flatMap { $0.body ?? [] }
            let rise=max(0,-(poses.map(\.y).min() ?? 0))
            let lift=motions.flatMap { $0.steps ?? [] }.map(\.lift).max() ?? 0
            brief+="\nKeep a balanced resting stance with knee flexion. The engine checks both leg chains against the motion (rise \(rise), foot lift \(lift) in stage units). Do not draw a step."
            if motions.contains(where:{ $0.automaticWalk || ($0.travel ?? 0) != 0 }) {
                brief+=" For travel choose a strict walking profile with one visible eye. Omit threeQuarter."
            }
        }
        return brief
    }
}
