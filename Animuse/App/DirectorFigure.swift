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

    static let invalid=DirectionFailure("全身绘制需单独交回带 portrait.figure 的头部。cut 为 tailored、flight 或 wrap，四色为六位 RGB，build、stance、hem 各取 -10 到 10。")
    func check() throws {
        if let flow=longHair {
            guard [flow.length,flow.volume,flow.wave].allSatisfy({ (-10...10).contains($0 ?? 0) }) else {
                throw DirectionFailure("长发的 length、volume 和 wave 取 −10 至 10 的整数。")
            }
        }
        guard [build,stance,hem].allSatisfy({ (-10...10).contains($0) }),
              [coat,trousers,accent,metal].allSatisfy({ $0.utf8.count==6 && $0.allSatisfy { $0.isASCII && $0.isHexDigit } })
        else { throw Self.invalid }
    }

    static let instructions="""

    FULL HUMAN FIGURE. For an upright adult in trousers and boots, prefer this option when the design calls for a tailored uniform or coat, short flight jacket or crossed wrap tunic. In this case the ENTIRE pieces array has just the portrait head. Add "figure" INSIDE portrait. This replaces the manual body/limb, hand, layered garment and mouth instructions. Use x=0 y=-416, head size 76–88. Example complete response:
    {"pieces":[{"part":"头","x":0,"y":-416,"portrait":{"size":80,"skin":"F6CCB2","hair":"273556","iris":"288E94","features":[-4,3,2,-4,5,1,2,-3,1,0],"threeQuarter":{"degrees":28,"bridge":-4,"chin":-3,"fringe":"wisps"},"anatomy":{"faceWidth":-5,"eyeWidth":4,"browWeight":-3,"mouthWidth":2,"legs":5,"reach":1,"hips":-3,"shoulderSlope":4},"figure":{"cut":"tailored","coat":"294668","trousers":"26304A","accent":"BA4036","metal":"E6BA69","build":-4,"stance":3,"hem":-1,"emblem":"leaf"}}}]}
    Choose cut ("tailored", "flight", "wrap"), four six-digit RGB colours, build (slender to broad shoulders), stance (-10 braced wide with weight back, 0 balanced, +10 narrow with weight forward) and hem (short to long within that cut). The three measurements are integers from -10 to 10. Optional emblem is star, leaf or crescent, only if appropriate. Choose stance for the resting beat: negative for holding ground, zero for standing at attention, positive for leaning into an approach. The shoulders, belt and supporting leg follow this choice. Use the story, palette, era and occupation. No extra pieces. The engine constructs both fully articulated arms with five independent fingers, legs, boots, cuffs and the whole outfit in every view. For other silhouettes, custom props worn on the body, complex outfits, concealed hands or nonhuman anatomy, omit figure and draw separate pieces as instructed.
    """ + LongHair.directions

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
    /// Return the contact-free fist drawn in the same wrist space as
    /// the open hand. Match both the declared axes and individual brush
    /// paths. A recolour may use the drawing, a retouched finger may not.
    static func foldedHand(_ arm:DirectorPart,head:DirectorPortrait?) -> [Vec2]? {
        guard let head,let figure=head.figure,head.style != nil,head.view != nil,
              (try? head.check()) != nil,let digits=arm.fingers,
              arm.joint=="近臂" || arm.joint=="远臂" else { return nil }
        let near=arm.joint=="近臂"
        let draft=FigureDraft(figure,head)
        let open=draft.sleeve(near).panel
        let axes=draft.hand(open,near:near)
        let closed=FigurePanel(draft.nib,open.project)
        _=draft.fingers(closed,dorsal:near != draft.back,folded:true)
        let flip=head.view == .left
        guard digits==(flip ? axes.map(\.mirrored) : axes),
              let expected=try? open.part(arm.joint,0,72),
              let bent=try? closed.part(arm.joint,0,72),
              expected.art.shapes.count==arm.art.shapes.count,
              let first=digits.map(\.first).min(),first+closed.rows.count==open.rows.count else { return nil }
        let model=flip ? expected.lookingLeft() : expected
        guard arm.art.shapes[first...].elementsEqual(model.art.shapes[first...],
                  by:{ $0.commands==$1.commands }) else { return nil }
        var pose=arm.art
        pose.shapes.replaceSubrange(first...,with:(flip ? bent.lookingLeft() : bent).art.shapes)
        let points=PointEditing.points(in:pose)
        guard points.map(\.ref)==PointEditing.points(in:arm.art).map(\.ref) else { return nil }
        return points.map(\.position)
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
            roots=[at(46,360)-limb.hinge,at(-46,385)-limb.hinge]
            fullness=spec.cut == .wrap ? 1.25 : spec.cut == .flight ? 1.1 : 1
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
        var watch:Double { window(0,0.14,0.76,1)*gain }
        var nod:Double { (2.2*window(0,0.07,0.08,0.2)-4.8*window(0.1,0.32,0.52,0.9))*gain }
        var balance:Double { (2*window(0,0.08,0.1,0.23)-4.5*window(0.14,0.38,0.63,1))*gain }
        var spread:Double { gain*window(0.16,0.37,0.68,0.94)*(0.88+0.12*beat*sin(rhythm-0.8)) }
        var curl:Double { gain*(0.32*window(0,0.1,0.13,0.29)+0.38*window(0.7,0.85,0.87,1)) }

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
    let nib:DirectorPen.Nib
    init(_ nib:DirectorPen.Nib,_ project:@escaping (Vec2)->Vec2) { self.nib=nib; self.project=project }
    func at(_ x:Int,_ y:Int) -> Vec2 { project(Vec2(Double(x),Double(y))) }
    func fill(_ hex:String,_ path:String) {
        rows.append(hex+" M "+path+" Z")
    }
    func line(_ hex:String,_ x:Int,_ y:Int,_ a:Int,_ b:Int,_ u:Int,_ v:Int,_ width:Int) {
        fill(hex,nib.stroke(x,y,a,b,u,v,width))
    }
    func dot(_ hex:String,_ x:Int,_ y:Int,_ r:Int) {
        let h=r*5/9
        fill(hex,"\(x-r) \(y) C \(x-r) \(y-h) \(x-h) \(y-r) \(x) \(y-r) C \(x+h) \(y-r) \(x+r) \(y-h) \(x+r) \(y) C \(x+r) \(y+h) \(x+h) \(y+r) \(x) \(y+r) C \(x-h) \(y+r) \(x-r) \(y+h) \(x-r) \(y)")
    }
    func part(_ name:String,_ x:Int,_ y:Int,limb:DirectorPart.Limb?=nil) throws -> DirectorPart {
        let art=DirectorPart(name,0,0,rows.joined(separator:"\n")).art
        guard !rows.isEmpty,art.shapes.count==rows.count else { throw DirectorFigure.invalid }
        let projected=VectorArt(shapes:art.shapes.map { shape in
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
    let metal,gold,bronze,accent,accentDark,accentLight,skin,skinShade,skinLight,skinLine:String
    let build,fingerLength:Int
    let load:Double
    let hipLift,reach,hipScale,shoulderDrop:Double

    init(_ spec:DirectorFigure,_ head:DirectorPortrait) {
        self.spec=spec
        height=Double(min(416,500-head.size))
        side=head.view == .left || head.view == .right
        back=head.view == .back
        comic=head.style == .comic
        ink=head.style == .ink
        load=Double(spec.stance)*(back ? -0.1 : 0.1)
        build=spec.build*3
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
        edge=mix(coat,"0C091D",comic ? 96 : 80)
        shade=dark ? spec.coat : mix(coat,edge,comic ? 72 : ink ? 48 : 55)
        light=mix(coat,"ABC9E5",ink ? 20 : 24)
        glint=mix(coat,"FFF1CF",ink ? 45 : 62)
        cloth=spec.trousers
        deep=mix(cloth,"0C0B22",comic ? 88 : 64)
        clothLight=mix(cloth,"9FBED2",25)
        boot=mix(deep,"231828",41)
        leather=mix(boot,"BC9690",30)
        metal=spec.metal
        bronze=mix(metal,"471D2E",50)
        gold=mix(metal,"FFFADE",70)
        accent=spec.accent
        accentLight=mix(accent,"FFCE92",42)
        accentDark=mix(accent,edge,45)
        skin=head.skin
        skinShade=mix(skin,"AF4950",33)
        skinLight=mix(skin,"FFF1DA",60)
        skinLine=mix(skin,"48202C",65)
    }

    // A signed stance selects the support side in drawing coordinates.
    // The rib cage counters the pelvis. Keep the neck socket fixed, then
    // carry the displacement through the belt and the coat tails.
    var hipShift:Double { load*56 }
    func settle(_ y:Double,_ start:Double,_ end:Double) -> Double {
        let t=min(1,max(0,(y-start)/(end-start)))
        return t*t*(3-2*t)
    }
    func centre(_ y:Double) -> Double {
        let down=settle(y,118,634)
        return hipShift*down-load*16*settle(y,0,173)*(1-down)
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
        let x=v.x*(side ? 0.79 : 1)*pelvis(v.y)+centre(v.y)
        // The collar occupies the first 113 drafting units on either side.
        // Slope begins at its outside edge, never under the chin.
        let shoulder=min(1,max(0,(abs(v.x)-113)/Double(59+build)))
        let drop=shoulderDrop*shoulder*min(1,max(0,(318-v.y)/220))
        let y=stature(v.y)+drop+roll(v.y)*v.x
        return stage(x,y)
    }
    func leg(_ near:Bool) throws -> DirectorPart {
        let sign:Double=near != back ? 1 : -1
        let joint=sign*(side ? 52 : 77)
        let hip=hipShift+joint*pelvis(634)
        let spread=Double(10-spec.stance)
        // The supporting knee stays close to the hip-to-ankle line.
        // Let the free knee soften forward in profile and turn inward in
        // a frontal view. Preserve clearance between the two boot soles.
        let ankle=sign*((side ? 126 : 86)+spread*3.5)-load*16.5
        let carrying=max(0,sign*load),free=max(0,-sign*load)
        let axis=(hip+ankle)*0.5
        let bend=side ? 27+spread*0.55+free*45 : -sign*(13+free*22)
        let knee=axis+bend*(1-0.84*carrying)
        let panel=FigurePanel(nib) { v in
            let y=v.y
            let center=y<1100 ? hip+(knee-hip)*max(0,(y-634)/466)
                : knee+(ankle-knee)*min(1,(y-1100)/462)
            let thigh=1+hipScale*min(1,max(0,(1100-y)/466))
            let rise=roll(634)*joint*min(1,max(0,(1562-y)/928))
            return stage(center+v.x*(side ? 1 : sign)*thigh,stature(y)+rise)
        }
        let wide=83+build/4+(spec.cut == .flight ? 8 : 0)
        let fill=side && !near ? deep : cloth
        panel.fill(edge,"-\(wide) 610 Q -77 555 18 579 Q \(wide) 576 \(wide+4) 682 C \(wide+14) 825 59 982 51 1040 L 64 1078 L 56 1116 C 67 1215 50 1250 39 1338 L 35 1579 L -41 1576 L -45 1348 Q -76 1190 -54 1102 L -61 1062 Q -81 934 -\(wide) 610")
        panel.fill(fill,"-\(wide-6) 623 Q -53 571 18 586 Q \(wide) 584 \(wide-2) 693 Q \(wide+7) 831 45 1041 L 57 1077 L 49 1116 Q 67 1172 30 1350 L -40 1364 Q -68 1188 -46 1102 L -55 1061 Q -73 887 -\(wide-6) 623")
        panel.fill(deep,"-\(wide-6) 644 L 43 735 L -27 723 L -3 800 L -38 758 Q -58 907 -18 1026 L -37 1076 L 33 1051 L -29 1106 Q -58 1191 -8 1284 L -27 1333 L -46 1311 L -58 1190 L -45 1104 L -53 1071")
        if near || !side {
            panel.fill(clothLight,"\(wide-14) 698 Q \(wide+8) 824 38 1012 L 21 1039 L 0 1003 L 16 1014 Q 41 884 20 778 L 53 815")
            panel.line(light,wide-9,737,wide+12,819,45,982,5)
            panel.fill(clothLight,"43 1094 Q 56 1147 39 1271 L 14 1238 L 18 1190 L -4 1153 L 25 1170")
        }
        panel.fill(deep,"-47 1030 L 17 1056 L 42 1039 L 22 1065 L -43 1086 L 17 1086 L -6 1109 L -38 1114 L 18 1147 L -53 1123")
        panel.line(clothLight,-41,1086,-13,1071,34,1071,7)
        panel.line(edge,45,1100,26,1117,-34,1114,4)
        // Compression above the knee, tension down the outside of the calf.
        if comic {
            for i in 0..<4 { panel.line(edge,-33+9*i,1021+4*i,-23+9*i,1015+5*i,-7+7*i,985+9*i,5-i) }
        } else if ink {
            panel.line(clothLight,35,1160,55,1212,-8,1281,12)
            panel.line(deep,-38,1011,-17,1035,18,1047,8)
        } else {
            panel.line(light,29,1091,16,1094,-1,1106,3)
            panel.line(clothLight,-32,1140,-39,1172,-30,1230,5)
        }
        panel.line(deep,-48,1246,-16,1293,40,1304,8)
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
            panel.fill(deep,"-60 1197 L -39 1329 L -11 1301 L -32 1360 L 35 1337 L -32 1389 L 41 1378 L -39 1420 L -56 1386 L -48 1357")
            panel.fill(clothLight,"26 1185 Q 72 1256 42 1341 L 40 1308 L 17 1343 L 31 1286")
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
        let chain=DirectorPart.Limb(hinge:panel.at(0,1100),tip:panel.at(0,1562),
                                    end:panel.at(side ? 114 : back ? 19 : 63,1664))
        return try panel.part(near ? "近腿" : "远腿",0,634,limb:chain)
    }

    /// Start from a relaxed hand. A common palm lies behind the knuckles.
    /// Finger geometry and rig intervals follow the same wrist pose.
    func hand(_ panel:FigurePanel,near:Bool) -> [DirectorPart.Finger] {
        // Round the hypothenar edge into the little finger and pick up
        // the webbing at three different heights along the knuckle arc.
        let dorsal=near != back
        let edge=comic ? "35 706 L 36 725 L 32 743" : "35 706 Q 38 724 32 743"
        panel.fill(skinLine,"-30 646 L 28 647 Q 23 682 "+edge+" L 19 742 L 10 749 L 0 747 L -8 752 L -16 746 L -24 748 L -33 745 Q -39 725 -35 706 Q -27 676 -30 646")
        panel.fill(skin,"-27 651 L 25 653 Q 21 684 32 707 Q 35 726 30 742 L 19 740 L 10 746 L 0 745 L -8 749 L -16 744 L -24 746 L -30 743 Q -36 727 -32 705 Q -25 675 -27 651")
        panel.fill(skinShade,"-27 651 L 25 651 Q 24 670 27 684 L 7 690 L 14 685 Q -14 687 -20 704 L -16 723 L -31 741 Q -35 720 -32 705 Q -25 675 -27 651")
        if dorsal {
            // Light follows the ridge towards the ring knuckle.
            panel.fill(skinLight,"18 690 Q 29 707 25 731 L 20 719 L 15 738 Q 10 716 18 690")
            panel.fill(skinShade,"-6 694 Q 1 710 -4 736 L -5 724 L -11 739 Q -3 716 -6 694")
        } else {
            panel.fill(skinShade,"25 698 Q 38 728 23 738 L 19 730 L 11 728 Q 25 724 25 698")
            panel.fill(skinShade,"-19 715 Q -5 733 22 721 L 20 725 L 4 730 L 9 728 Q -8 734 -19 715")
        }
        return fingers(panel,dorsal:dorsal,folded:false)
    }

    /// Two drawings with matching points. In a fist the dorsal view
    /// exposes the ridge of each knuckle, the palm view its folded pad.
    /// Only the open drawing declares the five rest axes.
    func fingers(_ panel:FigurePanel,dorsal:Bool,folded:Bool) -> [DirectorPart.Finger] {
        var digits=[DirectorPart.Finger]()
        let start=panel.rows.count
        if folded {
            let x=dorsal ? -16 : 2
            let y=dorsal ? 749 : 753
            panel.fill(skinLine,"-20 711 Q -39 706 -42 728 L -42 742 L -36 750 Q -30 757 -20 757 L \(x-3) \(y+5) Q \(x+6) \(y+1) \(x) \(y-8) L -21 734 Q -22 727 -20 711")
            panel.fill(skinShade,"-20 711 Q -37 710 -39 727 L -39 741 L -34 748 Q -29 753 -21 754 L \(x-4) \(y+3) Q \(x+3) \(y) \(x-1) \(y-6) L -20 735")
            panel.fill(skin,"-17 707 Q -35 710 -36 726 L -35 737 L -28 744 L -25 741 Q -15 751 \(x-2) \(y-1) L \(x-3) \(y-6) L -19 734 Q -14 718 -17 707")
        } else {
            panel.fill(skinLine,"-20 711 Q -36 700 -42 726 L -48 743 L -51 747 Q -58 759 -56 767 L -53 772 Q -48 778 -42 771 L -30 752 Q -25 743 -16 738")
            panel.fill(skinShade,"-19 711 Q -35 706 -39 727 L -45 745 L -49 749 Q -55 761 -53 766 L -51 770 Q -47 774 -44 769 L -23 736")
            panel.fill(skin,"-15 707 Q -34 707 -37 727 L -39 738 L -44 747 L -41 746 Q -36 739 -29 744 L -22 749 L -14 734 Q -9 716 -15 707")
            digits.append(.init(first:start,count:3,base:panel.at(-27,721),tip:panel.at(-47,768)))
        }
        for i in 0..<4 {
            let first=panel.rows.count,x=i*16-24
            let y=[745,749,746,740][i]
            let length=[58,65,59,46][i]+fingerLength*[8,9,8,6][i]/10
            let u=x+[-8,-3,3,10][i],t=y+length
            let m=x+(u-x)*46/100+1,d=x+(u-x)*78/100
            let a=y+length*46/100,b=y+length*78/100
            let w=i==3 ? 6 : 7,h=i==3 ? 5 : 6
            let r=w-(ink ? 1 : 2)
            if folded {
                let z=y+[15,16,15,13][i]+fingerLength/5
                let cap=comic ? 2 : 4
                panel.fill(skinLine,"\(x-9) \(y-4) Q \(x) \(y-10) \(x+9) \(y-6) L \(x+9) \(z-7) Q \(x+9) \(z-4) \(x+7) \(z-2) L \(x+cap) \(z+1) Q \(x) \(z+3) \(x-5) \(z+1) L \(x-8) \(z-2) Q \(x-10) \(z-5) \(x-9) \(z-8) L \(x-9) \(y-4)")
                panel.fill(skin,"\(x-7) \(y-8) Q \(x) \(y-13) \(x+7) \(y-9) L \(x+7) \(z-8) Q \(x+7) \(z-4) \(x+4) \(z-2) L \(x+1) \(z-1) Q \(x-4) \(z-1) \(x-5) \(z-3) L \(x-7) \(z-6) L \(x-7) \(y-3)")
                if dorsal {
                    panel.fill(skinLight,"\(x-5) \(z-12) L \(x+2) \(z-17) Q \(x+5) \(z-16) \(x+5) \(z-9) L \(x+2) \(z-13) L \(x-2) \(z-12)")
                } else {
                    panel.fill(skinShade,"\(x-7) \(y-3) L \(x-5) \(y-10) Q \(x+5) \(y-15) \(x+7) \(y-5) L \(x+2) \(y-8) L \(x-4) \(y-6)")
                }
                continue
            }
            let corner=comic ? 4 : 2
            let edge="\(x-9) \(y-4) Q \(x) \(y-9) \(x+9) \(y-5) L \(m+w) \(a-6) " +
                "Q \(m+w+1) \(a) \(d+h) \(b) L \(u+h) \(t-5) Q \(u+h) \(t+2) \(u) \(t+2) " +
                "L \(u-corner) \(t+1) Q \(u-h-1) \(t-1) \(m-w) \(a-2) L \(x-9) \(y-4)"
            panel.fill(skinLine,edge)
            let pad="\(x-7) \(y-7) Q \(x) \(y-12) \(x+7) \(y-8) L \(m+r) \(a-5) " +
                "Q \(m+r+1) \(a+1) \(d+h-2) \(b) L \(u+h-2) \(t-5) Q \(u+2) \(t+1) \(u-2) \(t-1) " +
                "L \(u-h+2) \(t-5) L \(m-r) \(a-3)"
            panel.fill(skin,pad)
            if dorsal {
                panel.fill(skinLight,"\(u-3) \(t-6) L \(d-3) \(t-11) Q \(d) \(t-14) \(d+2) \(t-11) L \(u+2) \(t-5) L \(u-1) \(t-4)")
            } else {
                panel.fill(skinShade,"\(m-r) \(a-5) L \(m-1) \(a-3) Q \(m+2) \(a-4) \(m+r) \(a-2) L \(m-1) \(a-1) L \(m-r+1) \(a+4)")
            }
            digits.append(.init(first:first,count:3,base:panel.at(x,y),tip:panel.at(u,t-3)))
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
        let socket=side ? (near ? -106.0 : 117.0) : sign*Double(172+build)
        let shoulder=socket+centre(72)
        let brace=Double(max(0,-spec.stance))
        let open=max(0,-sign*load)
        let elbow=side ? (near ? -163.0 : 163.0+brace*3)+centre(371)
            : sign*(Double(210+build)+open*34)+centre(371)
        let clearance=spec.cut == .wrap ? 234.0 : 201.0
        let wrist=side ? (near ? -139.0+brace*3 : clearance+brace*8)+hipShift
            : sign*(Double(225+build)+brace*3)+hipShift*1.1
        let tilt=roll(72)*socket+shoulderDrop
        let panel=FigurePanel(nib) { v in
            let y=v.y
            let center=y<371 ? shoulder+(elbow-shoulder)*max(0,(y-72)/299)
                : elbow+(wrist-elbow)*min(1,(y-371)/310)
            let handTilt=max(0,y-681)*(side ? (near ? 0.09 : 0.21) : -sign*0.08)
            let width=1+Double(build)*0.004*min(1,max(0,(670-y)/128))
            // Arm length is independent of trunk length. Stop stretching
            // at the wrist so the palm and all five finger lengths agree.
            let extensionY=reach*min(1,max(0,(y-72)/609))
            let room=side && near ? 0 : (pelvis(y)-1)*(side ? 150 : sign*176)
            return stage(center+v.x*(side ? -1 : sign)*width+handTilt+room,y+tilt+extensionY)
        }
        let wrap=spec.cut == .wrap
        let far=side && !near
        let tone=far ? shade : coat
        let hem=wrap ? 87 : 44
        // Carry the long taper through the elbow. Use paired handles at
        // each change of plane so the outside of a bent arm can round over.
        panel.fill(edge,"-56 94 Q -45 14 -2 17 Q 53 19 62 104 Q 59 196 56 260 Q 63 313 59 343 Q 59 356 59 371 Q 59 386 55 424 Q \(hem+12) 543 \(hem) 656 L 34 683 L -30 688 L -\(hem) 643 Q -\(hem+16) 525 -54 424 Q -57 386 -57 371 Q -57 356 -57 342 Q -61 311 -55 267")
        panel.fill(tone,"-51 91 Q -44 22 -2 22 Q 48 24 57 106 Q 54 196 51 260 Q 58 313 54 343 Q 54 356 54 371 Q 54 386 50 424 Q \(hem+7) 532 \(hem-4) 649 L 29 676 L -26 681 L -\(hem-5) 638 Q -\(hem+9) 525 -48 424 Q -51 386 -51 371 Q -51 356 -51 342 Q -55 311 -49 267")
        panel.fill(far ? edge : shade,"-48 90 Q -23 40 -3 45 Q -35 132 -1 243 L -19 226 Q -18 282 -3 311 L -26 298 Q -19 340 -9 355 Q -5 368 -7 380 L -19 398 Q -26 433 -17 482 L -3 455 L -30 650 L -\(hem-6) 637 Q -\(hem+7) 538 -48 424 Q -51 386 -51 371 Q -51 356 -51 342 Q -55 311 -49 267")
        panel.fill(far ? shade : light,"6 30 Q 48 41 50 108 Q 36 190 45 249 Q 53 305 35 324 L 37 293 Q 31 315 10 337 Q 19 302 15 130 L 1 167 L 11 104 L -8 126")
        panel.fill(far ? shade : light,"31 406 Q 45 427 43 462 Q \(hem+1) 523 \(hem-9) 596 L \(hem-20) 626 L 9 550 L 24 567 Q 21 506 8 437 L 28 456")
        panel.line(glint,5,30,48,43,53,121,6)
        // A small hanging fold on either side. Record the ranges here
        // so different pen styles need not agree on a contour count.
        var folds=[Range<Int>]()
        for sign in [1,-1] {
            let start=panel.rows.count
            let y=sign>0 ? 360 : 385
            let depth=wrap ? 12 : 7
            panel.fill(sign>0 && !far ? shade : edge,"\(sign*48) \(y-15) Q \(sign*43) \(y-2) \(sign*12) \(y+depth) Q \(sign*34) \(y+depth-3) \(sign*42) \(y+13) L \(sign*38) \(y+5) Q \(sign*49) \(y+1) \(sign*48) \(y-15)")
            panel.line(far ? tone : light,sign*45,y-24,sign*44,y-9,sign*16,y+depth-5,ink ? 8 : 5)
            if comic {
                for i in 0..<2 { panel.line(edge,sign*(37-6*i),y-10+4*i,sign*(35-7*i),y-3+4*i,sign*(35-7*i),y+4+4*i,4-i) }
            }
            folds.append(start..<panel.rows.count)
        }
        panel.line(edge,40,455,36,477,24,516,3)
        panel.line(light,-31,538,-39,597,3,610,6)
        if ink {
            panel.line(far ? shade : light,-24,116,-47,193,-7,281,13)
            panel.line(shade,-25,445,21,492,3,555,16)
        } else if !far {
            panel.line(glint,34,425,41,448,42,474,4)
            panel.line(light,-23,274,-20,307,1,325,4)
        }
        if !wrap {
            panel.fill(shade,"-48 88 Q 2 113 57 86 L 57 103 Q 4 130 -49 107")
            panel.line(metal,-44,92,0,114,55,88,4)
            panel.line(glint,27,176,55,203,42,249,3)
        } else {
            panel.fill(shade,"-58 556 Q -28 581 51 542 L 17 573 L 74 550 Q 35 609 -53 608")
            panel.line(metal,-77,579,-22,625,80,569,6)
        }
        if spec.cut == .flight {
            panel.fill(edge,"3 133 L 54 117 L 56 207 L 4 231")
            panel.fill(shade,"8 141 L 49 123 L 51 202 L 7 223")
            panel.line(metal,10,159,35,152,49,142,6)
            panel.fill(metal,"12 158 L 18 155 L 19 179 L 11 182")
        }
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
        let cuff=FigurePanel(nib,panel.project)
        let w=hem+5
        cuff.fill(edge,"-\(w) 598 Q 3 612 \(w) 594 L \(w-4) 678 Q -3 707 -\(w-4) 675")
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

    func costume() throws -> [DirectorPart] {
        let c=FigurePanel(nib,spine)
        let wrap=spec.cut == .wrap,flight=spec.cut == .flight
        let shoulder=189+build,waist=123+build/2,hip=170+build/3
        let stop=(flight ? 586 : wrap ? 901 : 727)+spec.hem*(wrap ? 16 : 6)
        let flare=(wrap ? 255 : flight ? 165 : 197)+build/3
        let seam=side ? 80 : 0
        // Continuous shoulder-to-pelvis underdrawing. The lower section
        // remains present under a long coat or a bloused flight jacket.
        c.fill(edge,"-57 -30 Q -111 -6 -\(shoulder) 29 L -\(shoulder+8) 184 L -\(waist) 415 Q -\(waist+21) 491 -\(hip) 602 L -\(hip) 683 Q 0 735 \(hip) 680 L \(hip) 592 L \(waist) 421 L \(shoulder+10) 169 L \(shoulder) 38 Q 135 16 55 -30")
        c.fill(coat,"-57 -23 Q -107 -2 -\(shoulder-3) 35 L -\(shoulder+1) 172 L -\(waist-6) 422 Q -\(waist) 446 -\(hip-6) 599 L -\(hip-6) 680 Q 0 727 \(hip-5) 675 L \(hip-4) 597 L \(waist-6) 417 L \(shoulder+2) 168 L \(shoulder-4) 40 Q 145 26 54 -23")
        c.fill(shade,"-56 -22 Q -140 128 -96 267 L -78 208 Q -99 324 3 407 L -46 397 L -5 427 L -39 540 L -36 642 L -\(hip-4) 649 L -\(waist-4) 418 L -\(shoulder+4) 152 L -\(shoulder-2) 32")
        c.fill(light,"55 -22 Q 137 22 \(shoulder-8) 42 L \(shoulder-27) 165 Q 161 227 111 288 L 132 227 Q 87 279 50 263 L 73 195 L -24 114")
        c.fill(shade,"\(shoulder) 150 Q 161 257 86 291 L 123 284 L 80 357 L 105 351 L 61 436 L \(waist-3) 415")
        c.fill(shade,"-117 275 Q -37 322 46 282 Q -9 326 -50 322 L -20 347")
        c.line(edge,-114,288,-53,334,-3,319,4)
        c.line(light,-32,395,49,392,110,313,8)
        c.line(glint,80,359,99,339,116,311,4)
        c.line(light,-85,348,-72,371,-63,384,5)
        c.line(edge,91,411,111,376,113,354,5)
        // Keep the turned-away rib cage in one contiguous plane, even
        // with the near sleeve overlapping the side of the jacket.
        if side {
            c.fill(shade,"-\(shoulder-4) 75 L -48 88 Q -73 224 37 298 L 8 292 Q 48 341 35 372 L 3 361 L 49 445 L -\(waist-6) 447 L -\(waist-4) 403")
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
            c.line(metal,-flare+5,stop-50,-109,stop-18,seam-tip-4,stop-26,6)
            c.line(metal,seam+tip+6,stop-34,150,stop-40,flare-5,stop-73,5)
            if wrap && !back {
                c.fill(accentDark,"-73 472 Q -133 614 -\(flare-29) \(stop-31) L -\(flare-56) \(stop-20) Q -100 604 -51 471")
                c.line(metal,-55,471,-109,604,-flare+49,stop-26,5)
            }
        } else {
            c.fill(deep,"-\(hip) 570 L \(hip) 565 L \(hip+2) 674 Q 13 721 -\(hip) 676")
            c.fill(cloth,"-83 573 L 117 578 L 148 667 L 17 646 L -8 688 L -115 675")
            c.fill(edge,"-\(waist+2) 427 L -\(hip+14) 492 L -\(hip-5) \(stop) Q 0 \(stop+32) \(hip-6) \(stop) L \(hip+15) 502 L \(waist) 414")
            c.fill(coat,"-\(waist) 412 L -\(hip+6) 498 L -\(hip-19) \(stop-26) L \(hip-15) \(stop-25) L \(hip+9) 502 L \(waist) 409")
            c.fill(shade,"-\(waist-2) 409 L -32 361 L -12 438 L -24 472 L 49 445 L 9 486 L 136 472 Q 67 538 -\(hip-18) \(stop-29) L -\(hip+6) 498")
            c.line(light,-130,506,-56,507,38,478,10)
        }
        if back {
            c.fill(shade,"-\(shoulder) 47 Q 4 112 \(shoulder) 45 L 144 186 L 0 227 L -143 180")
            c.fill(coat,"-\(shoulder-12) 46 Q 4 109 \(shoulder-12) 45 L 135 154 L 4 197 L -135 154")
            c.line(metal,-151,147,0,243,150,144,8)
            c.line(edge,1,221,0,324,0,406,5)
            c.line(light,6,222,4,324,6,400,4)
            badge(c,0,133)
        } else if wrap {
            // In profile the far end wraps out of sight around the
            // rib cage. Keep a wedge of the coat dye above the sash.
            let cross=side ? waist+24 : 123
            c.fill(side ? coat : shade,"-125 21 Q -78 129 \(cross) 373 L \(cross+8) 283 L 37 81")
            c.fill(deep,"-112 8 Q -43 164 \(cross-29) 330 L \(cross-4) 254 L 60 43")
            c.fill(accent,"-98 11 Q -31 168 \(cross-7) 286 L \(cross-4) 271 L 53 34")
            c.fill(side ? coat : shade,"114 17 Q 54 185 -139 350 L -124 424 Q 100 244 138 80")
            c.fill(deep,"104 12 Q 48 178 -145 339 L -133 394 Q 56 248 142 60")
            c.line(metal,126,42,64,206,-133,371,7)
            c.line(light,-100,401,25,319,88,238,8)
            badge(c,seam-106,319)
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
            c.fill(shade,"-\(waist+18) 265 Q -27 285 -10 320 L -53 311 Q -19 362 -22 411 L -66 452 L -\(waist-4) 423")
            c.line(deep,-waist,310,-87,335,-62,333,6)
        }
        var result=[try c.part("躯干",0,402)]
        result.append(try collar(seam))
        result.append(try belt(seam,flight ? stop-22 : 456,waist:flight ? hip-10 : waist+9))
        return result
    }
    func collar(_ seam:Int) throws -> DirectorPart {
        let p=FigurePanel(nib,spine)
        let u=seam/2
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
