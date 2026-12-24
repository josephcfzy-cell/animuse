import Foundation

/// A drawing vocabulary for the text director. Expand once into normal editable
/// paths so saved takes do not depend on a seed, future brush changes or a model.
enum DirectorSetDrawing {
    typealias Piece = DirectorScenery.Piece
    static let instructions = """

    OPTIONAL PERSPECTIVE PAINT for original sets. For architecture or landscapes prefer a shared layout and compose individual planes with paint. Keep bespoke story silhouettes in paths. Choose only elements actually in this location. Example top-level field:
    "layout":{"vanish":1350,"horizon":600,"shadow":"101A38","air":"568BC4","light":"FFF4D2","accent":"FF914C","seed":28}
    Match the palette to this beat. Vanish x 0..1920, horizon y 380..680, optional integer seed. Set layout.lightX (integer -100..2020) to the horizontal position of the distant light. If omitted, the largest far glow sets the light, otherwise the sky is lit from the centre. Set layout.wetness (0 matte to 100 rain-slick) to control paving reflections. The engine casts character shadows on paving in directional light and reflects boots on wet paving. Leave actors, their shadows and shoe reflections out of the background. Without it rain or a reflected arcade implies wet stone. For dry ground omit reflection and shimmer. On any named piece replace paths with e.g. "paint":{"kind":"arcade","x":2020,"y":800,"size":720}. May add paths over it (lights index your paths). Painter order, exact landmark and depths still apply. With layout use 3–16 pieces, max 40 contours per piece and 320 total after expansion. Approximate costs:
    far: sky (21, optional size for the height of cloud banks, rise for wind shear: negative drifts left, positive right, 0 holds still, omit to follow a rain brush), ridge (8, y crest baseline, size relief), town (35, y base, size tower height).
    Landscape brushes for any depth: pine (33, x,y root, size height, rise signed sideways lean), pagoda (up to 39, x,y base, size height, tiers 2..7), lake (35, y waterline, reflects the last ridge by default or name a previous ridge in source). A wash, sun or other custom shape can be its own paths piece. Set field:"vertical" on a light to span the exact contour height.
    mid: paving (37, horizon<y<840), arcade (36, x,y near outside foot, y>horizon, x at least 320 from vanish on either side, size height), rail (24, y base, size height), eave (26, y lower edge at left, rise signed change at right), clock (22, x,y centre, size radius, minute 0..719 since twelve), lamp (14, x,y lit centre, size half-width), glow (1, x,y centre, size radius, own layer opacity 20–65).
    near: shimmer (20, moving glints, x aligned to light, y start on paving or water, size width), rain (32, one animated curtain, opacity 25–50, rise horizontal drift per 100 down, optional y first wet ground for splashes), or custom framing paths. For wet surfaces add {"name":"wet stone","depth":"mid","opacity":45,"paint":{"kind":"reflection","source":"exact earlier arcade name"}} (13 paths) after the arcade. Rain breaks the window reflections into moving ripples. glow and shimmer can take source naming an earlier lamp to align automatically. Integers x -100..2020, y 0..1080, size 8..1100, rise -500..500. Optional paint.tint overrides local colour. Omit layout for fully freehand sets.
    """

    private enum Keys:String,CodingKey { case layout, pieces }
    private struct Layout:Decodable {
        let vanish,horizon:Int
        let shadow,air,light,accent:String
        var seed,lightX,wetness:Int?
    }
    private struct Brush:Decodable {
        enum Kind:String,Decodable { case sky,ridge,pine,pagoda,lake,town,paving,arcade,reflection,rail,eave,clock,lamp,glow,shimmer,rain }
        let kind:Kind
        var x,y,size,rise,minute,tiers:Int?
        var tint,source:String?
    }
    private struct Plane:Decodable {
        let piece:Piece
        let paint:Brush?
        private enum Keys:String,CodingKey { case paint }
        init(from decoder:Decoder) throws {
            piece=try Piece(from:decoder)
            paint=try decoder.container(keyedBy:Keys.self).decodeIfPresent(Brush.self,forKey:.paint)
        }
    }
    static func expand(_ decoder:Decoder) throws -> [Piece]? {
        let box=try decoder.container(keyedBy:Keys.self)
        guard var layout=try box.decodeIfPresent(Layout.self,forKey:.layout) else { return nil }
        func pigment(_ v:String) -> Bool { v.utf8.count==6 && DirectorCelPaint.rgb(v) != nil }
        guard (-100...2020).contains(layout.lightX ?? 960),(0...1920).contains(layout.vanish),(380...680).contains(layout.horizon),
              [layout.shadow,layout.air,layout.light,layout.accent].allSatisfy(pigment) else {
            throw DirectionFailure("布景消失点应在 x 0–1920、y 380–680，远景光源 lightX 为 -100–2020，色板使用六位十六进制")
        }
        guard (0...100).contains(layout.wetness ?? 0) else {
            throw DirectionFailure("布景 layout.wetness 需要 0 到 100 的整数")
        }
        var rows=try box.nestedUnkeyedContainer(forKey:.pieces)
        // The sky glow may follow a brush in painter order. Collect only
        // the bounded input before painting. Lamps illuminate their own
        // pools and must not steer the mountains or the entire skyline.
        var planes=[Plane]()
        while !rows.isAtEnd {
            guard planes.count<16 else { throw DirectionFailure("透视布景最多 16 层") }
            planes.append(try rows.decode(Plane.self))
        }
        if layout.lightX==nil {
            let suns=planes.compactMap { row -> Brush? in
                guard row.piece.depth == .far,let b=row.paint,b.kind == .glow,
                      b.source==nil,(-100...2020).contains(b.x ?? 1400) else { return nil }
                return b
            }
            if let sun=suns.max(by:{ ($0.size ?? 176)<($1.size ?? 176) }) {
                layout.lightX=sun.x ?? 1400
            }
        }
        let rain=planes.first { $0.paint?.kind == .rain }?.paint
        let wind=rain.map { $0.rise ?? -28 }
        if layout.wetness==nil {
            let water=planes.contains { $0.paint?.kind == .reflection }
            layout.wetness=rain != nil ? 94 : water ? 76 : 0
        }
        var result=[Piece](),sources=[String:Brush](),total=0
        var ridges=[String:MountainRange]()
        var distantShore:MountainRange?
        for row in planes {
            var piece=row.piece
            if var b=row.paint {
                if b.kind == .sky,b.rise==nil { b.rise=wind }
                guard (-100...2020).contains(b.x ?? 0),(0...1080).contains(b.y ?? 0),
                      (8...1100).contains(b.size ?? 80),(-500...500).contains(b.rise ?? 0),
                      (0...719).contains(b.minute ?? 0),
                      (2...7).contains(b.tiers ?? 4),
                      pigment(b.tint ?? layout.air) else { throw DirectionFailure("布景 \(piece.name) 的位置、大小、斜率或色值越界") }
                if b.kind == .reflection || b.source != nil {
                    guard let name=b.source,let original=sources[name] else {
                        throw DirectionFailure("\(piece.name) 须引用前面已绘制的景物名称")
                    }
                    switch (b.kind,original.kind) {
                    case (.lake,.ridge):
                        guard ridges[name] != nil else { throw DirectionFailure("湖面只能映照已绘制的远山") }
                    case (.reflection,.arcade):
                        b.x=original.x
                        b.y=original.y
                        b.size=original.size
                    case (.glow,.lamp),(.shimmer,.lamp):
                        b.x=original.x
                        if b.kind == .glow { b.y=original.y }
                    default: throw DirectionFailure("倒影需引用拱廊，光晕或碎光需引用灯具")
                    }
                    if b.kind != .lake { b.tint=b.tint ?? original.tint }
                }
                // The footprint of the colonnade is the projection of its
                // lower rail. A reflection must start below it, even when
                // the director supplies the lamp's height as the waterline.
                if b.kind == .shimmer || b.kind == .rain {
                    let centre=b.x ?? 1400, half=(b.size ?? 160)/2
                    let horizon=layout.horizon, v=layout.vanish
                    var floorY=b.y ?? (b.kind == .rain ? 832 : 790)
                    for plane in sources.values {
                        switch plane.kind {
                        case .paving: floorY=max(floorY,plane.y ?? horizon+114)
                        case .lake: floorY=max(floorY,plane.y ?? horizon+40)
                        case .arcade:
                            let x=plane.x ?? (v>960 ? 0 : 1920)
                            let far=v+(x-v)*1000/6250
                            let reach=b.kind == .rain ? x : min(centre+half,max(centre-half,x))
                            guard x != v, (min(x,far)...max(x,far)).contains(reach) else { continue }
                            let elevation=(plane.y ?? 805)-horizon + (plane.size ?? 620)*48/1000
                            floorY=max(floorY,horizon+elevation*(reach-v)/(x-v)+5)
                        default: break
                        }
                    }
                    b.y=min(1080,floorY)
                }
                sources[piece.name]=b
                let pen=Pen(layout,b)
                if b.kind == .paving || b.kind == .reflection || b.kind == .arcade || b.kind == .clock || b.kind == .lamp {
                    pen.lightBudget=8-(piece.lights?.count ?? 0)
                }
                if b.kind == .lake {
                    pen.shore=b.source.flatMap { ridges[$0] } ?? distantShore
                    pen.lightBudget=8-(piece.lights?.count ?? 0)
                }
                try pen.draw()
                if b.kind == .ridge,let profile=pen.shore {
                    ridges[piece.name]=profile
                    if piece.foreground != true { distantShore=profile }
                }
                let count=pen.paths.count
                guard b.kind != .glow || piece.paths.isEmpty,
                      count+piece.paths.count<=40,pen.lights.count+(piece.lights?.count ?? 0)<=8 else {
                    throw DirectionFailure("布景 \(piece.name) 分层过密，请拆分绘制，光晕独占一层")
                }
                for light in piece.lights ?? [] where piece.paths.indices.contains(light.path) {
                    pen.lights.append(.init(path:light.path+count,to:light.to,angle:light.angle,field:light.field))
                }
                piece=Piece(name:piece.name,paths:pen.paths+piece.paths,foreground:piece.foreground,
                            lights:pen.lights.isEmpty ? nil : pen.lights,cutouts:piece.cutouts,opacity:piece.opacity,depth:piece.depth)
                if b.kind == .paving { piece.pavingWetness=pen.wetness }
                if b.kind == .sky,let drift=b.rise,drift != 0 {
                    piece.motion=drift<0 ? .cloudsLeft : .cloudsRight
                }
                if b.kind == .rain { piece.motion = .rain }
                if b.kind == .reflection,rain != nil { piece.motion = .rainGlass }
                if b.kind == .shimmer { piece.motion = .shimmer }
            }
            total += piece.paths.count
            guard total<=320 else { throw DirectionFailure("透视布景超过 320 条路径，合并重复景物") }
            result.append(piece)
        }
        return result
    }

    /// Uniform horizontal samples let the shoreline cast a reflection
    /// without reparsing a path, re-rolling a seed or copying manual ink.
    private struct MountainRange {
        static let span=43
        static let panels=4
        static func x(_ i:Int) -> Int { -244+i*14 }
        let crest:[Int]
        let pigment:String
        let base:Int
        static func indices(_ panel:Int) -> ClosedRange<Int> {
            let start=panel*span
            return start...min(start+span+1,panels*span)
        }
    }

    private final class Pen {
        var shore:MountainRange?
        var lightBudget=8
        let b:Brush
        let v,h,keyX,wetness:Int
        let dark,air,lit,fire:String
        var paths=[String](),lights=[Piece.Light]()
        var seed:UInt64
        init(_ layout:Layout,_ brush:Brush) {
            b=brush
            v=layout.vanish
            h=layout.horizon
            keyX=layout.lightX ?? 960
            wetness=layout.wetness ?? 0
            dark=layout.shadow
            air=layout.air
            lit=layout.light
            fire=layout.accent
            seed=UInt64(truncatingIfNeeded:layout.seed ?? 17) &+ UInt64(b.y ?? 0)
        }
        func pick(_ range:ClosedRange<Int>) -> Int {
            seed=seed &* 6364136223846793005 &+ 1442695040888963407
            return range.lowerBound+Int(seed>>32)%range.count
        }
        func mix(_ a:String,_ b:String,_ amount:Int) -> String {
            String(HexColor.mix(a,b,Double(amount)/100).dropFirst())
        }
        func point(_ x:Int,_ y:Int) -> String {
            "\(max(-300,min(2220,x))) \(max(-300,min(1380,y)))"
        }
        func path(_ c:String,_ line:String) { paths.append("\(c) M \(line) Z") }
        func poly(_ c:String,_ coords:Int...) {
            path(c,stride(from:0,to:coords.count,by:2).map { point(coords[$0],coords[$0+1]) }.joined(separator:" L "))
        }
        func bar(_ c:String,_ x:Int,_ y:Int,_ w:Int,_ height:Int) {
            poly(c,x,y,x+w,y,x+w,y+height,x,y+height)
        }
        func fade(_ c:String,_ angle:Int=90) { lights.append(.init(path:paths.count-1,to:c,angle:angle,field:angle==90 ? .vertical : nil)) }
        func oval(_ c:String,_ x:Int,_ y:Int,_ a:Int,_ r:Int) {
            let dx=a*55/100,dy=r*55/100
            path(c,"\(point(x-a,y)) C \(point(x-a,y-dy)) \(point(x-dx,y-r)) \(point(x,y-r)) C \(point(x+dx,y-r)) \(point(x+a,y-dy)) \(point(x+a,y)) C \(point(x+a,y+dy)) \(point(x+dx,y+r)) \(point(x,y+r)) C \(point(x-dx,y+r)) \(point(x-a,y+dy)) \(point(x-a,y))")
        }

        func draw() throws {
            switch b.kind {
            case .sky: sky()
            case .ridge: ridge(b.y ?? h,b.size ?? 150)
            case .pine: pine(b.x ?? 1800,b.y ?? 980,b.size ?? 820,b.rise ?? -190)
            case .pagoda: pagoda(b.x ?? 440,b.y ?? 774,b.size ?? 510,b.tiers ?? 4)
            case .lake: lake(b.y ?? h+40)
            case .town: town(b.y ?? h+90,b.size ?? 100)
            case .rail: rail(b.y ?? h+110,b.size ?? 100)
            case .paving: try paving(b.y ?? h+114)
            case .arcade,.reflection: try arcade(b.x ?? (v>960 ? 0 : 1920),b.y ?? 805,b.size ?? 620)
            case .eave: eave(b.y ?? 240,b.rise ?? -130)
            case .clock: clock(b.x ?? 300,b.y ?? 300,b.size ?? 96)
            case .lamp: lamp(b.x ?? 1400,b.y ?? 320,b.size ?? 42)
            case .glow:
                let r=b.size ?? 176
                oval(b.tint ?? fire,b.x ?? 1400,b.y ?? 320,r,r)
                lights.append(.init(path:0,to:b.tint ?? fire,angle:0,field:.glow))
            case .shimmer: shimmer(b.x ?? 1400,b.y ?? 790,b.size ?? 160)
            case .rain: rain()
            }
        }

        // The sunlit band stays on the horizon as the director moves it.
        func sky() {
            let top=b.tint ?? air
            let edge=mix(fire,lit,66)
            let violet=mix(top,fire,44)
            // Overlap adjacent bands by two pixels to keep antialiasing
            // from exposing the backing sky at fractional camera zoom.
            bar(dark,-280,-280,2480,h+22)
            fade(top)
            bar(top,-280,h-260,2480,99)
            fade(violet)
            bar(violet,-280,h-163,2480,85)
            fade(mix(fire,lit,24))
            bar(mix(fire,lit,24),-280,h-80,2480,84)
            fade(edge)
            bar(edge,-280,h+2,2480,660)
            // Build up banks of increasing apparent size away from the
            // horizon. Let sunlit edges break before they reach the shadow
            // side. Wind shears the crown, leaving the lower shelf level.
            let depth=min(150,max(16,b.size ?? 81))
            let shear=min(125,max(-125,b.rise ?? -36))
            for i in 0..<4 {
                let z=h-[94,128,194,264][i]+pick(-19...19)
                let w=pick(500...780)+i*61
                let x=[363,1500,582,1420][i]+pick(-186...186)
                let amp=depth*[26,48,96,133][i]/100
                let dir=i.isMultiple(of:2) ? 1 : -1
                let heat=max(0,100-abs(keyX-x)/13)
                let shade=mix(top,dark,pick(6...28))
                let dusk=mix(top,fire,57-i*9)
                let body=mix(shade,dusk,81-i*22)
                let rim=mix(fire,lit,37+heat/3)
                let glow=mix(dusk,rim,36+heat/3)
                func p(_ u:Int,_ a:Int) -> String {
                    let dy=amp*a/100
                    return point(x+dir*(u-500)*w/1000+dy*shear/100,z-dy)
                }
                // The summit and its smaller lobes share tangent arcs.
                // Reuse them on the underpainting for a tapering silver edge.
                let height=pick(88...123),shoulder=pick(29...57)
                let crest=pick(502...642)
                func bank(_ offset:Int) -> String {
                    func q(_ u:Int,_ a:Int) -> String {
                        let facing=(keyX-x)*dir>0 ? u : 1000-u
                        return p(u,a+offset*max(0,min(100,(facing-188)/3))/100)
                    }
                    if i==0 || i==3 {
                        return q(-36,5)+" L "+q(204,12)+" Q "+q(253,30)+" "+q(369,29) +
                            " Q "+q(417,55)+" "+q(463,41)+" L "+q(520,44) +
                            " C "+q(539,69)+" "+q(584,49)+" "+q(603,58) +
                            " C "+q(661,height+7)+" "+q(722,height)+" "+q(759,67) +
                            " Q "+q(820,79)+" "+q(846,49)+" Q "+q(886,57)+" "+q(907,27) +
                            " Q "+q(946,6)+" "+q(1058,3)+" L "+q(863,2) +
                            " Q "+q(832,-7)+" "+q(709,-3)+" L "+q(752,2)+" L "+q(343,0)
                    }
                    return q(0,0)+" Q "+q(80,3)+" "+q(152,12) +
                        " C "+q(191,31)+" "+q(238,16)+" "+q(277,26) +
                        " Q "+q(crest-182,shoulder+17)+" "+q(crest-137,shoulder) +
                        " C "+q(crest-124,height-19)+" "+q(crest-70,height-4)+" "+q(crest-44,height-18) +
                        " C "+q(crest-5,height+21)+" "+q(crest+87,height)+" "+q(crest+91,height-40) +
                        " Q "+q(crest+146,height-34)+" "+q(crest+156,32) +
                        " C "+q(837,49)+" "+q(852,25)+" "+q(917,12) +
                        " L "+q(996,4)+" Q "+q(662,-8)+" "+q(294,0)
                }
                path(glow,bank(7))
                path(body,bank(0))
                fade(mix(dusk,glow,49))
                let plane:String
                if i==0 || i==3 {
                    plane=p(163,9)+" Q "+p(295,18)+" "+p(462,22) +
                        " Q "+p(502,37)+" "+p(541,31)+" Q "+p(594,60)+" "+p(651,41) +
                        " C "+p(716,49)+" "+p(716,74)+" "+p(785,53) +
                        " Q "+p(819,56)+" "+p(848,24)+" L "+p(807,28)+" Q "+p(705,7)+" "+p(408,11)
                } else {
                    plane=p(126,5)+" Q "+p(284,12)+" "+p(355,28) +
                    " Q "+p(423,52)+" "+p(crest-38,40) +
                    " C "+p(crest+39,64)+" "+p(crest+84,43)+" "+p(crest+101,27) +
                    " Q "+p(crest+136,33)+" "+p(809,18) +
                    " L "+p(949,8)+" L "+p(677,10)+" L "+p(760,5)+" L "+p(431,4)
                }
                path(mix(body,shade,36),plane)
                path(mix(glow,lit,17),p(515,-6)+" Q "+p(753,0)+" "+p(933,0) +
                     " L "+p(1124,-2)+" L "+p(916,-4)+" L "+p(971,-7) +
                     " Q "+p(745,-4)+" "+p(703,-10)+" L "+p(797,-5))
            }
        }

        func ridge(_ y:Int,_ relief:Int) {
            let c=b.tint ?? mix(dark,air,60)
            let floor=min(1320,y+212),mist=mix(air,lit,67)
            let height=min(y+284,relief)
            // One silhouette shared by all four washes. Vary the spacing
            // between spurs, then break each shoulder into finer planes.
            let count=MountainRange.span*MountainRange.panels
            var ridge=[Int](repeating:y,count:count+1)
            let x=MountainRange.x
            func breakSlope(_ l:Int,_ r:Int,_ amplitude:Int) {
                guard r>l+1 else { return }
                let m=(l+r)/2
                let line=(ridge[l]*(r-m)+ridge[r]*(m-l))/(r-l)
                let offset=pick(-amplitude...amplitude)
                ridge[m]=min(y,max(y-height,line+offset))
                let next=amplitude*2/3
                breakSlope(l,m,next)
                breakSlope(m,r,next)
            }
            var left=0
            ridge[0]=y-height/4
            var summits=[Int]()
            while left<count {
                let next=min(count,left+pick(16...39))
                ridge[next]=y-height*pick(7...32)/100
                if next-left>=6 {
                    let top=left+(next-left)*pick(28...76)/100
                    summits.append(top)
                    ridge[top]=y-height*pick(63...100)/100
                    breakSlope(left,top,height/3)
                    breakSlope(top,next,height/3)
                } else { breakSlope(left,next,height/10) }
                left=next
            }
            // Match the stops at every join, even when one wash contains
            // a much taller summit than its neighbour.
            shore=MountainRange(crest:ridge,pigment:c,base:y)
            let high=ridge.min() ?? y
            func haze(_ z:Int) -> String {
                mix(c,mist,(z-high)*100/(floor-high))
            }
            for i in 0..<MountainRange.panels {
                let indices=MountainRange.indices(i)
                let a=indices.lowerBound,end=indices.upperBound
                var line=point(x(a),floor)
                for j in a...end { line+=" L "+point(x(j),ridge[j]) }
                let top=ridge[a...end].min() ?? y
                path(haze(top),line+" L "+point(x(end),floor))
                fade(mist)
            }
            // Rank the visible summits, rather than darkening every peak
            // uniformly. Trace the unlit slope, then return along the
            // broken ends of narrow descending rock faces.
            let ranked=summits.sorted { a,b in
                func score(_ i:Int) -> Int {
                    let margin=max(0,-x(i),x(i)-1920)
                    return ridge[i]+margin
                }
                return score(a)<score(b)
            }
            for peak in ranked.prefix(4) {
                let away=x(peak)<keyX ? -1 : 1
                let n=min(pick(6...12),away<0 ? peak : count-peak)
                var line=point(x(peak),ridge[peak])
                var edges=[(Int,Int)]()
                var wash=pick(46...84)
                for step in 1...n {
                    let k=peak+step*away
                    let z=ridge[k]
                    line+=" L "+point(x(k),z)
                    wash=min(94,max(14,wash+pick(-32...27)))
                    let reach=max(3,(y-z+height/5)*wash/100)
                    edges.append((x(k),min(floor,z+reach)))
                }
                for j in edges.indices.reversed() {
                    let (u,z)=edges[j]
                    let top=ridge[peak+(j+1)*away]
                    // Alternate broad, sloping planes with slender dry
                    // brush marks. Anchor the splits within each slope.
                    if j<n-1,j>0,z-top>=10 {
                        let outer=ridge[peak+(j+2)*away]
                        let inner=ridge[peak+j*away]
                        let start=max(top,outer)+3
                        if edges[j+1].1>start {
                            line+=" L "+point(u+away*3,start)
                        }
                        let tip=max(z,top,max(inner,outer)+6)
                        line+=" Q "+point(u+away*4,(tip+top)/2)+" "+point(u,tip)
                        line+=" L "+point(u-away*5,max(top,inner)+(tip-max(top,inner))/3)
                    } else {
                        line+=" L "+point(u,z)
                    }
                }
                let bottom=edges.map { $0.1 }.max() ?? y
                path(mix(haze(ridge[peak]),dark,44),line)
                fade(haze(bottom))
            }
        }

        func lake(_ y:Int) {
            let c=b.tint ?? air
            let surface=mix(c,lit,63)
            bar(surface,-260,y,2440,1360-y)
            fade(c)
            if let shore,shore.base<=y,y-shore.base<=212 {
                // Preserve the horizontal bearing of each mountain. Small
                // waves shorten and fragment the reflected silhouette.
                let reflection=mix(surface,shore.pigment,47)
                let x=MountainRange.x
                let spans=shore.crest.map { z in
                    max(2,min(1320-y,(y-z)*pick(48...63)/100))
                }
                let extent=spans.max() ?? 2
                let water=mix(surface,c,extent*100/(1360-y))
                for i in 0..<MountainRange.panels {
                    let indices=MountainRange.indices(i)
                    var line=point(x(indices.lowerBound),y)
                    for j in indices { line+=" L "+point(x(j),y+spans[j]) }
                    line+=" L "+point(x(indices.upperBound),y)
                    let bottom=indices.map { spans[$0] }.max() ?? 2
                    if lightBudget>MountainRange.panels {
                        path(reflection,line)
                        fade(mix(reflection,water,bottom*100/extent))
                    } else {
                        path(mix(reflection,water,65),line)
                    }
                }
            }
            // Blades of light get wider and less frequent towards the
            // camera. Keep their upper tips below the shore at any zoom.
            let remaining=35-paths.count
            for i in 0..<remaining {
                let t=i*100/remaining
                let z=y+4+max(0,1075-y)*t*t/10000
                let x=i%4==1 ? min(1760,max(-45,keyX+pick(-271...171))) : pick(-55...1860)
                let w=pick(98...246)*(105+t)/100
                let d=min(z-y,2+pick(1...6)*t/75)
                let base=mix(surface,c,min(100,(z-y)*100/(1360-y)))
                let hot=abs(x+w/2-keyX)<w
                let hue=i%4==0 ? mix(base,c,54) : mix(base,lit,hot ? 93 : pick(36...73))
                poly(hue,x,z,x+w/4,z-1,x+w/3,z-d,x+w,z,x+w*3/5,z+1,x+w*2/3,z+d,x+w/6,z+1)
            }
        }

        func pagoda(_ x:Int,_ y:Int,_ scale:Int,_ tiers:Int) {
            let c=b.tint ?? dark,edge=mix(c,air,48)
            let step=max(8,scale*84/(100*tiers))
            let spire=y-step*tiers
            let base=scale*18/100
            poly(c,x-base,y,x+base,y,x+base*6/5,y+step/3,x-base*6/5,y+step/3)
            for i in 0..<tiers {
                let z=y-step*(i+1),e=z+step/3
                let w=scale*(30-15*i/tiers)/100
                let a=w*51/100
                let ledge=z+step*9/10,lip=max(2,step/14)
                let side=a+a/5
                poly(c,x-a,e,x+a,e,x+a,ledge,x+side,ledge,x+side,ledge+lip,x+a,ledge+lip,
                     x+a,z+step+step/3,x-a,z+step+step/3,x-a,ledge+lip,x-side,ledge+lip,x-side,ledge,x-a,ledge)
                poly(mix(c,air,18),x,e,x+a,e,x+a,ledge,x+side,ledge,x+side,ledge+lip/2,
                     x-side,ledge+lip/2,x-side,ledge,x,ledge)
                let window=max(2,a/7)
                let glow=mix(fire,lit,pick(10...60))
                var line=point(x-a,e+step/5)
                for j in [-4,-2,0,2,4] {
                    let u=x+j*a/6,base=e+step/5
                    let sill=base+step/4
                    line += " L \(point(u,base)) L \(point(u,sill)) L \(point(u+window/3,sill)) L \(point(u+window/3,base+1))"
                    line += " L \(point(u+window*2/3,base+1)) L \(point(u+window*2/3,sill)) L \(point(u+window,sill)) L \(point(u+window,base))"
                }
                path(glow,line)
                // Alternating convex ridges and lifted corners of the eaves.
                let tip=z-step/12
                let crest=i==tiers-1 ? z-step/2 : z-step/8
                path(c,"\(point(x-w,tip)) Q \(point(x-a,e)) \(point(x,crest)) Q \(point(x+a,e)) \(point(x+w,tip)) Q \(point(x+w*4/5,e)) \(point(x,e+step/8)) Q \(point(x-w*4/5,e)) \(point(x-w,tip))")
                fade(mix(c,air,27))
                path(edge,"\(point(x-w,tip)) Q \(point(x-a,e)) \(point(x,crest)) L \(point(x,crest+step/14)) Q \(point(x-a,e+step/7)) \(point(x-w,tip))")
            }
            poly(c,x-scale/30,spire,x,y-scale,x+scale/30,spire)
            oval(c,x,spire-scale/12,max(1,scale/49),max(1,scale/49))
            bar(edge,x-base,y,base*2,max(1,step/16))
        }

        func pine(_ x:Int,_ y:Int,_ scale:Int,_ lean:Int) {
            let c=b.tint ?? dark
            // Branches and tapering bark share a bent spine. Offsets in
            // thousandths keep small distant trees in the same proportions.
            func spine(_ t:Int) -> Int {
                x+lean*t/1000+Int(sin(Double(t)/104)*Double(scale)*0.057)
            }
            func p(_ t:Int,_ d:Int) -> String {
                point(spine(t)+d*scale/1000,y-scale*t/1000)
            }
            var trunk=p(0,-42),bark=p(0,18)
            for n in 1...10 {
                trunk += " L "+p(n*100,4*n-42)
                bark += " L "+p(n*100,(10-n)*2)
            }
            for n in (0..<10).reversed() {
                trunk += " L "+p(n*100,42-4*n)
                bark += " L "+p(n*100,34-3*n)
            }
            path(c,trunk)
            path(mix(c,air,22),bark)
            func foliage(_ centre:Int,_ z:Int,_ w:Int,_ r:Int) {
                var tuft=point(centre-w,z)
                for k in -8...8 {
                    let rise=(82-k*k)*r/100
                    let u=centre+w*k/9
                    let top=z-rise*pick(72...120)/100
                    tuft += " Q \(point(u-w/16,top)) \(point(u,top))"
                    tuft += " L "+point(u+w/24,top+pick(0...max(1,r/4)))
                }
                tuft += " L "+point(centre+w,z)
                for k in (1...11).reversed() { tuft += " L "+point(centre-w+w*k/6,z+pick(0...max(1,r/3))) }
                path(mix(c,air,pick(0...15)),tuft)
            }
            for i in 0..<10 {
                let t=292+i*71+pick(-28...25),side=i%2==0 ? -1 : 1
                let reach=pick(225...423)*(13-i)*side/13
                let branch=t+pick(22...108)
                let fork=reach*6/10
                path(c,"\(p(t-21,0)) Q \(p(branch-65,reach/3)) \(p(branch-48,fork)) L \(p(branch-5,reach)) L \(p(branch-37,fork)) L \(p(branch+2,reach/2)) L \(p(branch-40,fork-12*side)) Q \(p(branch-55,reach/3)) \(p(t+15,0))")
                for j in 0...1 {
                    let centre=spine(branch)+scale*reach*(j+1)/2000
                    let z=y-scale*(branch-pick(5...17))/1000
                    let w=max(12,scale*pick(95...170)/1000)
                    let r=max(4,scale*pick(24...59)/1000)
                    foliage(centre,z,w,r)
                }
            }
            let crown=spine(1000),top=y-scale
            let r=max(4,scale/10)
            foliage(crown,top+r/5,r,max(4,r/2))
        }

        /// Each district has a high point, lower neighbours and a shared
        /// street plane. Ink the roofline first. Facets and lit floors are
        /// inset from the very same parapets, including on short buildings.
        func town(_ y:Int,_ scale:Int) {
            let walls=b.tint ?? mix(dark,air,32)
            let glow=mix(fire,lit,32)
            let height=min(scale,y+220)
            let bays=height<120 ? 7 : 5
            for i in 0..<7 {
                let start = -94+i*305
                let tower=pick(1...(bays-2))
                let widths=(0..<bays).map { $0==tower ? pick(46...68) : pick(21...54) }
                let span=widths.reduce(0,+)
                let prominence=pick(72...109)
                var blocks=[(x:Int,roof:Int,width:Int)]()
                var line=point(start,y+160),used=0
                for j in 0..<bays {
                    let x=start+used*307/span
                    used+=widths[j]
                    let right=start+used*307/span,w=right-x
                    let peak=j==tower
                    let percent=peak ? prominence : pick(24...max(34,prominence-9))
                    let z=y-max(9,height*percent/100)
                    let step=min(26,max(3,w/5))
                    blocks.append((x,z,w))
                    line+=" L "+point(x,z)
                    switch peak ? pick(1...3) : pick(0...2) {
                    case 0: break
                    case 1:
                        line+=" L "+point(x+w/5,z)+" L "+point(x+w/5,z-step)
                        line+=" L "+point(x+w/2,z-step)+" L "+point(x+w/2,z)
                    case 2:
                        let lip=right-w/4
                        line+=" L "+point(x,z-step)+" L "+point(lip,z-step)+" L "+point(lip,z)
                    default:
                        let mid=x+w/2
                        line+=" L "+point(x+w/5,z)+" L "+point(x+w/5,z-step)
                        line+=" L "+point(mid-2,z-step)+" L "+point(mid,z-3*step)
                        line+=" L "+point(mid+2,z-step)+" L "+point(right-w/5,z-step)
                        line+=" L "+point(right-w/5,z)
                    }
                    line+=" L "+point(right,z)
                }
                let wall=mix(walls,air,pick(1...14))
                path(wall,line+" L "+point(start+307,y+160))
                fade(mix(walls,air,76))

                let hero=blocks[tower]
                let sign=hero.x+hero.width/2>keyX ? 1 : -1
                let edge=sign>0 ? hero.x : hero.x+hero.width
                let base=hero.roof
                let facet=max(4,hero.width*pick(18...35)/100)
                let foot=base+(y-base)*4/5
                // Break the side plane into a parapet and two vertical
                // strips. Only the face toward the sky catches this light.
                poly(mix(wall,glow,height>125 ? 23 : 14),
                     edge,base,edge+sign*(hero.width-3),base,
                     edge+sign*(hero.width-3),base+2,edge+sign*facet,base+2,
                     edge+sign*facet,foot,edge+sign*(facet-3),base+(foot-base)/3,
                     edge+sign*3,base+(foot-base)/4,edge+sign*2,y,edge,y)
                for j in [tower,tower-1,tower+1] {
                    let block=blocks[j]
                    let available=y-block.roof
                    let width=min(8,max(2,block.width/9))
                    let pitch=width+max(3,width/2)
                    let cols=min(available>=88 ? 3 : 4,max(2,(block.width-5)/pitch))
                    let rows=available>=88 ? pick(2...3) : 1
                    let size=min(6,max(2,available/18))
                    let gap=min(18,max(6,available/10))
                    let top=block.roof+pick(3...max(3,available-(rows-1)*gap-size-2))
                    let margin=max(2,(block.width-(cols-1)*pitch-width)/2)
                    let left=block.x+margin
                    var windows=point(left,top)
                    // Retrace the sill between panes so separate windows
                    // remain one editable fill with a transparent gap.
                    for row in 0..<rows {
                        let z=top+row*gap
                        let omit=pick(0...cols)
                        windows+=" L "+point(left,z)
                        for k in 0..<cols where k != omit {
                            let x=left+k*pitch
                            windows+=" L "+point(x,z)+" L "+point(x,z+size)
                            windows+=" L "+point(x+width,z+size)+" L "+point(x+width,z)
                        }
                        windows+=" L "+point(left,z)
                    }
                    let lamp=pick(0...3)==0 ? mix(air,lit,51) : mix(fire,lit,pick(6...80))
                    path(mix(wall,lamp,pick(44...87)),windows)
                }
            }
        }

        func rail(_ y:Int,_ height:Int) {
            let c=b.tint ?? mix(dark,air,22),top=y-height
            let rim=mix(air,lit,48)
            for n in 0..<16 {
                let x=n*144-100
                bar(c,x,top,10,height+14)
                if n%4==0 { bar(rim,x+8,top,2,height) }
            }
            bar(c,-200,top,2320,12)
            fade(dark)
            bar(rim,-200,top,2320,3)
            bar(c,-200,top+height*3/5,2320,5)
            bar(dark,-200,y-9,2320,12)
        }

        func paving(_ y:Int) throws {
            guard y>h else { throw DirectionFailure("铺装的远端必须低于地平线") }
            let c=b.tint ?? air
            let ink=mix(c,dark,85)
            let horizon=mix(c,lit,wetness/5)
            let toe=mix(dark,c,4)
            let back=y+16,front=1190
            let spread=max(1,front-back)
            func ground(_ z:Int) -> String {
                mix(horizon,toe,min(100,max(0,100*(z-y)/max(1,1170-y))))
            }
            bar(horizon,-260,y,2440,max(180,1170-y))
            fade(toe)
            bar(toe,-260,max(y+178,1168),2440,160)
            bar(ink,-250,y,2420,14)
            bar(mix(c,lit,16+wetness/4),-250,y+12,2420,4)

            // Paint the sky light underneath the joints. A broken patch of
            // water can pick up the sky, but cannot erase the tile edges.
            if wetness>0,lights.count<lightBudget {
                let z=back+spread/4
                let wash=mix(ground(z),mix(fire,lit,65),wetness*9/10)
                oval(wash,keyX,z,390+wetness*3,max(35,spread/4))
                lights.append(.init(path:paths.count-1,to:mix(c,lit,wetness/2),angle:0,field:.pool))
            }
            // Distribute uneven facets in depth. Avoid a screen full of
            // identical white dashes, in particular on a dry rooftop.
            for i in paths.count..<13 {
                let z=back+spread*(i-3)*pick(69...93)/1000
                let depth=max(0,z-back)
                let x=pick(13...1900)
                let width=pick(58...143)+depth/2
                let d=max(1,(depth+29)/32)
                let u=x+pick(-width...width)/3
                let distance=min(100,abs(x-keyX)/8)
                let reflected=mix(mix(lit,fire,28),mix(air,lit,44),distance)
                let base=ground(z)
                let paint=i%3==0 ? mix(base,dark,11) : mix(base,reflected,5+wetness*pick(16...45)/100)
                let a=point(x-width,z),b=point(x+width,z-d/3)
                path(paint,"\(a) L \(point(x-width/2,z-d/3)) L \(point(u-24,z-d)) Q \(point(u,z-d*2)) \(point(u+36,z-d)) L \(point(x+width/2,z-d/2)) L \(b) L \(point(x+width/3,z+1)) L \(point(u+29,z+d)) L \(point(u-16,z+d/2)) L \(point(x-width/3,z+d/3))")
                if lights.count<lightBudget { fade(mix(base,paint,32)) }
            }

            // Equal intervals in reciprocal depth. A chipped highlight
            // follows only part of a bevel, never the entire width.
            for n in -5...6 {
                let x=960+350*n
                let start=v+(x-v)*(back-h)/(front-h)
                let t=pick(2...4)
                poly(mix(ground(back),dark,51),start,back,x,front,x+t,front,start+1,back)
                if lights.count<lightBudget { fade(ink) }
            }
            for row in 1...6 {
                let depth=max(1048,back+78)-h
                let z=h+(back-h)*depth*6/(depth*(6-row)+(back-h)*row)
                let t=max(1,(z-back+86)/88)
                let x=pick(240...1680)
                let base=ground(z)
                poly(mix(base,dark,33),-225,z,x-75,z,x-50,z+1,x+27,z,2145,z,
                     2145,z+t,x+22,z+t,x-49,z+t+1,x-83,z+t,-225,z+t)
                let w=pick(82...329)+row*17
                let a=x-w,b=x+w,d=max(1,t-1)
                poly(mix(base,lit,10+wetness/4),a,z+t+1,x+14,z+t+1,b,z+t,
                     x+w/2,z+t+d,x+31,z+t+d,x,z+t+2*d,x-w/2,z+t+d)
            }
        }

        // Map a rectified facade to a one-point perspective plane. Equal bays
        // have equal increments in reciprocal scale, including their arches.
        func arcade(_ x:Int,_ y:Int,_ height:Int) throws {
            guard abs(x-v)>=320,y>h else { throw DirectionFailure("拱廊近端要在地平线下，距消失点至少 320") }
            let c=b.tint ?? dark
            let edge=mix(c,air,56),trim=mix(c,fire,52)
            func project(_ u:Int,_ elevation:Int,_ dx:Int=0) -> String {
                let scale=1000+u*5
                let px=v+(x-v)*1000/scale
                let py=h+((y-h)*1000-height*elevation)/scale
                return point(px+dx,py)
            }
            func beam(_ color:String,_ u:Int,_ a:Int,_ w:Int,_ d:Int) {
                path(color,"\(project(u,a)) L \(project(u+w,a)) L \(project(u+w,a+d)) L \(project(u,a+d))")
            }
            // The same pane supplies the visible window and the broken
            // reflection on the paving. The second bay picks up cool sky.
            func pane(_ i:Int) -> (head:String,sill:String) {
                let head=i%2==0 ? fire : mix(fire,lit,44)
                let sill=i==1 ? air : lit
                return (mix(head,air,i*6),mix(sill,air,i*9))
            }
            if b.kind == .reflection {
                // Elevation -48 is the bottom of the projecting plinth.
                // Mirror about it in each bay before projecting to the
                // pavement. Shared screen x survives either vanishing side.
                func image(_ u:Int,_ elevation:Int) -> String { project(u,-96-elevation) }
                func wash(_ to:String) {
                    lights.append(.init(path:paths.count-1,to:to,angle:90,field:.reflection))
                }
                beam(c,0,-832,1050,784)
                wash(mix(air,c,48))
                for i in 0..<4 {
                    let u=i*260
                    let light=pane(i)
                    let glow=mix(light.sill,light.head,32)
                    // Ripples bend the edges across the screen. Changing
                    // facade depth here would also move the y coordinate
                    // and leave a row of diagonal saw teeth.
                    func broken(_ side:Int,_ e:Int,_ dx:Int) -> String {
                        let width=1000+(u+side)*5
                        let scale=min(28,abs(x-v)*130/width)
                        return project(u+side,-96-e,dx*scale/20)
                    }
                    var line=image(u+32,88)
                    for k in 1...10 {
                        let z=88+k*52-pick(2...31)
                        let step=pick(-3...8)+k/2
                        line += " L "+broken(32,z-8,step)+" L "+broken(32,z,pick(-3...4))
                    }
                    line += " Q "+image(u+129,794)+" "+image(u+228,608)
                    for k in (1...10).reversed() {
                        let z=88+k*52-pick(3...30)
                        let step=pick(-5...8)+k/2
                        line += " L "+broken(228,z,pick(-3...4))+" L "+broken(228,z-7,-step)
                    }
                    line += " L "+image(u+228,88)
                    path(glow,line)
                    wash(mix(light.head,c,38))
                    // The cross bar and the mullion meet in one contour.
                    path(mix(c,air,18),"\(image(u+122,88)) L \(image(u+122,225)) L \(image(u+32,225)) L \(image(u+32,248)) L \(image(u+122,248)) L \(image(u+119,438)) L \(image(u+127,492)) L \(image(u+124,608)) L \(image(u+134,608)) L \(image(u+140,432)) L \(image(u+134,248)) L \(image(u+228,248)) L \(image(u+228,225)) L \(image(u+134,225)) L \(image(u+134,88))")
                    if i<lightBudget-5 { wash(mix(air,c,48)) }
                    let z=pick(132...210)
                    path(mix(glow,lit,63),"\(broken(70,z,28)) L \(broken(70,z-6,4)) L \(broken(70,z-9,13)) L \(broken(70,z-7,-48)) L \(broken(70,z,-59)) L \(broken(70,z+1,-8)) L \(broken(70,z+8,4)) L \(broken(70,z+5,10))")
                }
                return
            }
            beam(c,0,-48,1050,52)
            beam(edge,0,0,1050,1000)
            fade(c,0)
            // Project recesses in the cornice on the same depth grid.
            var crown=project(0,1000)+" L "+project(1050,1000)+" L "+project(1050,900)
            for n in (0..<10).reversed() {
                let u=n*105
                crown+=" L "+project(u+61,900)+" L "+project(u+54,865)+" L "+project(u+34,865)+" L "+project(u+28,900)
            }
            path(c,crown+" L "+project(0,900))
            beam(trim,0,853,1050,8)
            beam(c,0,765,1050,92)
            beam(edge,0,775,1050,12)
            beam(c,0,0,1050,80)
            beam(trim,0,76,1050,8)
            for i in 0..<4 {
                let u=i*260,light=pane(i)
                func arch(_ color:String,_ a:Int,_ d:Int) {
                    let left=u+a,right=u+260-a
                    // Split the arch before projection. Its centre has
                    // the same depth as the central window mullion.
                    let mid=u+130,top=490+d*3/4
                    let shoulder=490+d/2
                    let crown="C \(project(left,shoulder)) \(project((left+mid)/2,top)) \(project(mid,top)) C \(project((right+mid)/2,top)) \(project(right,shoulder)) \(project(right,490))"
                    path(color,"\(project(left,88)) L \(project(left,490)) \(crown) L \(project(right,88))")
                }
                arch(trim,24,310)
                arch(light.head,32,282)
                lights.append(.init(path:paths.count-1,to:light.sill,angle:90,field:.glass))
                func p(_ x:Int,_ y:Int) -> String { project(u+x,y) }
                // Branch the tracery from the centre post to the spring
                // points. Keep the light well visible through the fan.
                // A soft, angled image of the sky catches one side of
                // the glass. Stop at the inner edge of the arched reveal.
                path(mix(light.head,light.sill,62),"\(p(34,246)) L \(p(86,588)) L \(p(100,618)) L \(p(64,291)) L \(p(128,651)) L \(p(151,652)) L \(p(70,210)) L \(p(42,170))")
                if i<lightBudget-5 { fade(light.sill) }
                path(c,"\(p(122,88)) L \(p(122,225)) L \(p(32,225)) L \(p(32,237)) L \(p(122,237)) L \(p(122,477)) Q \(p(98,546)) \(p(33,566)) L \(p(34,582)) Q \(p(91,573)) \(p(125,510)) L \(p(125,702)) L \(p(133,702)) L \(p(133,512)) Q \(p(165,573)) \(p(226,582)) L \(p(227,566)) Q \(p(161,546)) \(p(134,477)) L \(p(134,237)) L \(p(228,237)) L \(p(228,225)) L \(p(134,225)) L \(p(134,88))")
                beam(c,u+32,454,196,13)
                // A cast-iron pier has a broad foot and a flared capital.
                path(c,"\(p(0,6)) L \(p(25,6)) L \(p(25,68)) L \(p(19,83)) L \(p(15,112)) L \(p(15,556)) Q \(p(16,646)) \(p(54,712)) L \(p(54,732)) L \(p(29,732)) L \(p(29,763)) L \(p(0,763))")
                path(trim,"\(p(3,17)) L \(p(21,17)) L \(p(21,26)) L \(p(9,29)) L \(p(9,75)) L \(p(7,85)) L \(p(6,561)) Q \(p(7,686)) \(p(44,719)) L \(p(4,713))")
            }
        }

        func eave(_ y:Int,_ rise:Int) {
            let c=b.tint ?? dark,edge=mix(c,air,46)
            func p(_ x:Int,_ offset:Int) -> String { point(x,y+offset+x*rise/1920) }
            func band(_ ink:String,_ d:Int,_ t:Int) {
                path(ink,"\(p(-240,d)) L \(p(2160,d)) L \(p(2160,d+t)) L \(p(-240,d+t))")
            }
            path(edge,"-240 -300 L 2160 -300 L \(p(2160,0)) L \(p(-240,0))")
            fade(c)
            let trim=mix(c,fire,48)
            for i in -1...8 {
                let x=i*292-48
                let near=x+(x-v)*2/3
                path(c,"\(p(x,-42)) L \(point(near,-225)) L \(point(near+64,-225)) L \(p(x+26,-42))")
                path(edge,"\(p(x+26,-42)) L \(point(near+64,-225)) L \(point(near+70,-225)) L \(p(x+29,-42))")
            }
            band(c,-90,74)
            band(edge,-90,5)
            band(trim,-36,6)
            band(c,-24,24)
            band(mix(c,fire,70),-4,4)
        }

        func clock(_ x:Int,_ y:Int,_ r:Int) {
            let metal=b.tint ?? fire,edge=mix(dark,metal,48)
            bar(dark,x-r/8,-200,max(3,r/4),y+200)
            bar(edge,x-r/8,-200,max(1,r/22),y+200)
            let shell=mix(dark,air,32)
            oval(shell,x,y,r,r)
            if lights.count<lightBudget-2 { fade(dark) }
            oval(mix(metal,lit,60),x,y-r/40,r*93/100,r*93/100)
            fade(edge,120)
            oval(dark,x,y,r*89/100,r*89/100)
            oval(lit,x,y+r/40,r*81/100,r*81/100)
            fade(mix(metal,lit,26),105)
            func tick(_ a:Double,_ start:Int,_ end:Int,_ width:Int,hand:Bool=false) {
                func polar(_ distance:Int,_ offset:Int) -> String {
                    let dx=Double(distance)*sin(a)+Double(offset)*cos(a)
                    let dy=Double(offset)*sin(a)-Double(distance)*cos(a)
                    return point(x+Int(dx),y+Int(dy))
                }
                let w=max(1,width)
                if hand {
                    let t=end*3/4
                    path(dark,"\(polar(start,-2*w)) L \(polar(0,-w)) L \(polar(t,-w)) L \(polar(end,0)) L \(polar(t,w)) L \(polar(0,w)) L \(polar(start,2*w)) L \(polar(start-w,0))")
                } else {
                    let bevel=max(1,w/2)
                    path(dark,"\(polar(start,-bevel)) L \(polar(end,-w)) L \(polar(end,w)) L \(polar(start,bevel))")
                }
            }
            for i in 0..<12 { tick(Double(i)*Double.pi/6,r*(i%3==0 ? 56 : 65)/100,r*74/100,r/46) }
            let minute=Double(b.minute ?? 605)
            tick(minute*Double.pi/360,-r/10,r*44/100,r/19,hand:true)
            tick(minute*Double.pi/30,-r/6,r*70/100,r/34,hand:true)
            oval(dark,x,y,max(2,r/12),max(2,r/12))
            oval(metal,x,y,max(1,r/27),max(1,r/27))
        }

        func lamp(_ x:Int,_ y:Int,_ r:Int) {
            let hue=b.tint ?? fire,trim=mix(hue,dark,40)
            let thick=max(2,r/8)
            bar(dark,x-thick,-200,thick*2,y+200)
            bar(trim,x-thick,-200,max(1,r/17),y+200)
            oval(dark,x,y-r,r/2,r/2)
            oval(trim,x,y-r,r/3,r/3)
            poly(dark,x-r,y-r,x+r,y-r,x+3*r/4,y+r,x-3*r/4,y+r)
            poly(hue,x-r+thick,y-r,x+r-thick,y-r,x+2*r/3,y+r-thick,x-2*r/3,y+r-thick)
            fade(lit)
            // A white-hot core inside two amber bevels. Keep the
            // folded roof, sill and hanging finial in silhouette.
            func q(_ a:Int,_ d:Int) -> String { point(x+r*a/100,y+r*d/100) }
            path(mix(lit,"FFFFFF",54),"\(q(-44,-88)) L \(q(44,-88)) L \(q(32,72)) L \(q(-32,72))")
            if lights.count<lightBudget { fade(mix(lit,hue,49)) }
            for d in [-1,1] {
                path(trim,"\(q(d*59,-98)) L \(q(d*35,92)) L \(q(d*28,92)) L \(q(d*43,-98))")
                if lights.count<lightBudget { fade(mix(trim,hue,62)) }
            }
            path(dark,"\(q(-136,-96)) Q \(q(-57,-119)) \(q(-31,-153)) L \(q(31,-153)) Q \(q(57,-119)) \(q(136,-96)) L \(q(113,-88)) L \(q(-113,-88))")
            path(mix(trim,lit,19),"\(q(-126,-96)) L \(q(-29,-141)) L \(q(7,-142)) L \(q(32,-104)) L \(q(117,-97)) L \(q(116,-88)) L \(q(-121,-88))")
            path(dark,"\(q(-86,81)) L \(q(86,81)) L \(q(81,101)) Q \(q(0,134)) \(q(-81,101))")
            path(mix(hue,lit,47),"\(q(-79,82)) L \(q(73,82)) L \(q(22,90)) L \(q(-65,91))")
            oval(dark,x,y+r+thick,r/6,r/4)
        }

        func shimmer(_ x:Int,_ y:Int,_ width:Int) {
            let c=b.tint ?? fire
            let hot=mix(c,"FFFFFF",72)
            let length=max(72,min(370,1110-y))
            // The underpainting stays registered to the source. The narrow
            // highlights break into asymmetric facets toward the viewer.
            oval(c,x,y+length/2,max(18,width*2/3),length/2)
            lights.append(.init(path:0,to:c,angle:0,field:.pool))
            for n in 0..<19 {
                let band=n/3
                let centre=y+8+length*band*(band+8)/100
                let z=centre+(n%3)*(3+band)+pick(-1...1)
                let w=max(5,width*pick(27...89)*(35+3*n)/10000)
                let u=x+pick(-width...width)*(19+n)/160
                let t=pick(1...3)+n/8
                let hue=n%3==1 ? hot : mix(c,air,pick(3...38))
                let l=u-w, r=u+w, a=u+pick(-w...w)/2
                poly(hue,l,z,l+w/3,z-1,a,z-t,r-w/4,z-t/3,r,z-1,
                     u+w/5,z+1,u+w/3,z+t,a,z+1,l+w/5,z+2)
                if n%3==0 { fade(mix(c,dark,25)) }
            }
        }

        func rain() {
            let c=b.tint ?? lit
            // A plane stores 24 shutter streaks and eight contact arcs.
            // Their lengths, rake and positions seed the editable animation.
            for i in 0..<24 {
                let x=i*80+pick(0...79),y=pick(0...882)
                let l=pick(38...84)+(i%3)*26
                let drift=(b.rise ?? -28)*l/100
                let hue=mix(c,"FFFFFF",pick(10...52))
                poly(hue,x,y,x+drift,y+l,x+drift+(i%3==2 ? 3 : 2),y+l)
            }
            let ground=b.y ?? 832
            for i in 0..<8 {
                let x=i*240+pick(36...202),y=pick(ground...max(ground,1066))
                let a=pick(18...38),d=pick(3...6)
                path(mix(c,"FFFFFF",40),"\(point(x-a,y)) Q \(point(x-3,y-d)) \(point(x+a,y)) Q \(point(x,y+d+2)) \(point(x-a,y)) Q \(point(x,y+d-2)) \(point(x+a-3,y)) Q \(point(x,y-d+2)) \(point(x-a,y))")
            }
        }
    }
}

extension DirectorSetDrawing {
    /// Bake on the same timeline as the actors. Only exposed ranges get keys.
    /// A cut to a different set neither resets the clock nor costs hidden frames.
    static func animate(_ scene:DirectorScenery,in layers:inout [Layer],exposures:[Range<Int>],clock:FrameClock) throws {
        // A camera cut within one location must not interrupt the water.
        var spans=[Range<Int>]()
        for span in exposures where !span.isEmpty {
            if let previous=spans.last,previous.upperBound==span.lowerBound {
                spans[spans.count-1]=previous.lowerBound..<span.upperBound
            } else { spans.append(span) }
        }
        guard let first=spans.first,first.lowerBound>=0,clock.rate>0 else { return }
        let frames=spans.reduce(0) { $0+$1.count }
        // Retain enough samples for a slow reflected wave before giving
        // the rain and lamp streaks the rest of the same scene budget.
        let windows=scene.pieces.filter { $0.motion == .rainGlass && $0.foreground != true }
        let slowest=max(1,min(60,Int(clock.rate/2)))
        let minimum=windowKeyCount(spans,step:slowest)
        var reserved=0
        for window in windows {
            guard let layer=layers.first(where:{ $0.name==window.name && $0.tags.contains("film-original-set") }),
                  let art=layer.art,layer.pointAnimation==nil,isWindowReflection(art) else { continue }
            let count=PointEditing.points(in:art).count
            guard (1...4096).contains(count),minimum<=(56_000-reserved)/count else { continue }
            reserved+=minimum*count
        }
        var budget=360_000-reserved
        let pieces=scene.pieces.filter { $0.motion != .rainGlass }+windows
        for piece in pieces {
            guard let motion=piece.motion,piece.foreground != true,
                  let slot=layers.firstIndex(where:{ $0.name==piece.name && $0.tags.contains("film-original-set") }),
                  var art=layers[slot].art,art.shapes.count>=motion.count else { continue }
            try Task.checkCancellation()
            if motion == .cloudsLeft || motion == .cloudsRight {
                try moveClouds(art,motion:motion,spans:spans,clock:clock,budget:&budget,layer:&layers[slot])
                continue
            }
            if motion == .rainGlass {
                guard layers[slot].pointAnimation==nil,isWindowReflection(art) else { continue }
                let points=PointEditing.points(in:art)
                guard (1...4096).contains(points.count) else { continue }
                let share=minimum<=(reserved/points.count) ? minimum*points.count : 0
                budget+=share
                reserved-=share
                try rippleWindows(art,points:points,spans:spans,clock:clock,budget:&budget,layer:&layers[slot])
                continue
            }
            let raining=motion == .rain
            let types=art.pointTopology
            if raining {
                guard types.prefix(24).allSatisfy({ $0=="MLLZ" }),
                      types[24..<32].allSatisfy({ $0=="MQQQQZ" }) else { continue }
                // Separate closed subpaths have no hairline bridges at high zoom.
                // A long take uses fewer simultaneous drops to preserve cadence.
                let streams=max(1,min(5,3000/frames))
                for i in 0..<24 {
                    let stroke=art.shapes[i].commands
                    for _ in 1..<streams { art.shapes[i].commands += stroke }
                }
            } else {
                guard types[0]=="MCCCCZ",types[1..<20].allSatisfy({ $0=="MLLLLLLLLZ" }) else { continue }
            }
            let points=PointEditing.points(in:art)
            guard (1...4096).contains(points.count) else { continue }
            let rest=points.map(\.position)
            let boxes=art.shapes.prefix(motion.count).map { VectorArt.computeBounds([$0]) }
            let maxKeys=min(budget,raining ? 288_000 : 72_000)/rest.count
            guard maxKeys>=2*spans.count else { continue }
            let spacing=max(raining ? 1 : 3,1+(frames-1)/(maxKeys-spans.count))
            var track=VectorPointAnimation(art:art)
            var bounds=art.bounds
            for span in spans {
                for frame in stride(from:span.lowerBound,to:span.upperBound,by:spacing) {
                    let t=clock.seconds(frame)
                    var pose=rest
                    if raining {
                        rainPose(&pose,boxes:boxes,time:t,streams:art.shapes[0].commands.count/4)
                    } else {
                        // Leave the diffuse pool fixed. Vary the lengths and
                        // local slopes of individual highlights across the water.
                        for i in 1..<20 {
                            let centre=boxes[i].center
                            let wave=t*(2.2+Double(i%5)*0.3)+centre.y*0.062
                            let scale=0.79+0.24*cos(wave+Double(i)*2.4)
                            let drift=sin(wave)*min(12,boxes[i].width*0.12)
                            let base=13+(i-1)*9
                            for j in base..<(base+9) {
                                let d=rest[j]-centre
                                pose[j]=centre+Vec2(d.x*scale+drift,d.y*scale+1.8*sin(wave+d.x*0.05))
                            }
                        }
                    }
                    bounds=bounds.union(Rect.bounding(points:pose))
                    // No interpolation across the jump from ground to sky.
                    track.keys.append(.init(time:t,positions:pose,easing:.linear,
                                            hold:raining || frame+spacing>=span.upperBound))
                }
            }
            try track.validate(for:art)
            budget -= track.keys.count*rest.count
            layers[slot].art=art
            layers[slot].bounds=bounds
            layers[slot].pointAnimation=track
            layers[slot].tags.append("film-weather:"+motion.rawValue)
        }
    }

    private static func isWindowReflection(_ art:VectorArt) -> Bool {
        let edge=String(repeating:"L",count:20)
        let bay=["M"+edge+"Q"+edge+"LZ","M"+String(repeating:"L",count:14)+"Z","MLLLLLLLZ"]
        return art.pointTopology.starts(with:["MLLLZ"]+Array(repeating:bay,count:4).flatMap { $0 })
    }

    // Include the terminal hold even for a span shorter than one step.
    private static func windowKeyCount(_ spans:[Range<Int>],step:Int) -> Int {
        spans.reduce(0) { $0+1+($1.count-1+step-1)/step }
    }

    // Reflected panes, mullions and fragments sample one travelling
    // disturbance. The plinth and manual paths are fixed. The scale is
    // local to each bay so distant windows are never swept away.
    private static func rippleWindows(_ art:VectorArt,points:[ArtPoint],spans:[Range<Int>],clock:FrameClock,
                                      budget:inout Int,layer:inout Layer) throws {
        let rest=points.map(\.position)
        let capacity=min(56_000,budget)/rest.count
        let slowest=max(1,min(60,Int(clock.rate/2)))
        guard let step=(min(2,slowest)...slowest).first(where:{ windowKeyCount(spans,step:$0)<=capacity }) else { return }
        let panes=(0..<4).map { VectorArt.computeBounds([art.shapes[1+$0*3]]) }
        let weights=points.map { point -> Double in
            let index=point.ref.shape
            guard (1..<13).contains(index) else { return 0 }
            let box=panes[(index-1)/3]
            return min(1,box.width/140)*min(1,max(0,(point.position.y-box.minY)/85))
        }
        var track=VectorPointAnimation(art:art)
        var bounds=art.bounds
        for span in spans {
            var frames=Array(stride(from:span.lowerBound,to:span.upperBound,by:step))
            if frames.last != span.upperBound-1 { frames.append(span.upperBound-1) }
            for frame in frames {
                try Task.checkCancellation()
                let time=clock.seconds(frame)
                var pose=rest
                for i in pose.indices where weights[i]>0 {
                    let p=rest[i]
                    // At least four samples per cycle even when the
                    // long-take interval reaches half a second.
                    let u=0.18*p.y+0.021*p.x-2.96*time
                    let v=0.061*p.y-0.012*p.x+1.64*time
                    let drift=Vec2(3.8*sin(u)+2.2*cos(v),0.9*cos(u)+0.45*sin(v))
                    pose[i]=p+drift*weights[i]
                }
                bounds=bounds.union(Rect.bounding(points:pose))
                track.keys.append(.init(time:time,positions:pose,easing:.linear,hold:frame==span.upperBound-1))
            }
        }
        try track.validate(for:art)
        budget-=points.count*track.keys.count
        layer.pointAnimation=track
        layer.bounds=bounds
        layer.tags.append("film-weather:rainGlass")
    }

    /// Advection in screen space. A bank's lit rim, underpainting and
    /// shelf follow the same wind field, even on interpolated exposures.
    /// The five sky bands and any added ink stay fixed. Linear motion
    /// needs just the first and last exposed frames in each location run.
    private static func moveClouds(_ art:VectorArt,motion:Piece.Motion,spans:[Range<Int>],clock:FrameClock,
                                   budget:inout Int,layer:inout Layer) throws {
        let bank=["MLQQLCCQQQLQLLZ","MLQQLCCQQQLQLLZ","MQQQCQLQZ","MQLLLQLZ"]
        let veil=["MQCQCCQCLQZ","MQCQCCQCLQZ","MQQCQLLLLZ","MQLLLQLZ"]
        let expected=Array(repeating:"MLLLZ",count:5)+bank+veil+veil+bank
        guard art.pointTopology.starts(with:expected),layer.pointAnimation==nil else { return }
        let points=PointEditing.points(in:art)
        let frames=spans.flatMap { $0.count==1 ? [$0.lowerBound] : [$0.lowerBound,$0.upperBound-1] }
        guard (1...4096).contains(points.count),frames.count<=min(24_000,budget)/points.count else { return }
        let sign=motion == .cloudsLeft ? -1.0 : 1.0
        let bases=(0..<4).map { VectorArt.computeBounds([art.shapes[6+4*$0]]).maxY }
        let velocity=points.map { point -> Double in
            let shape=point.ref.shape
            guard (5..<motion.count).contains(shape) else { return 0 }
            let i=(shape-5)/4
            let height=max(0,bases[i]-point.position.y)
            return sign*(1.2+0.9*Double(i)+height*0.003)
        }
        var track=VectorPointAnimation(art:art)
        var bounds=art.bounds
        let ends=Set(spans.map { $0.upperBound-1 })
        for frame in frames {
            let time=clock.seconds(frame)
            let pose=points.indices.map { points[$0].position+Vec2(time*velocity[$0],0) }
            bounds=bounds.union(Rect.bounding(points:pose))
            track.keys.append(.init(time:time,positions:pose,easing:.linear,hold:ends.contains(frame)))
        }
        try track.validate(for:art)
        budget-=points.count*frames.count
        layer.pointAnimation=track
        layer.bounds=bounds
        layer.tags.append("film-weather:"+motion.rawValue)
    }

    private static func rainPose(_ pose:inout [Vec2],boxes:[Rect],time:Double,streams:Int) {
        for i in 0..<24 {
            let first=i*streams*3, origin=pose[first]
            let delta=pose[first+1]-origin
            let rake=delta.x/max(1,delta.y)
            let impact=boxes[24+i%8].center
            for j in 0..<streams {
                let k=first+3*j
                let near=j==0 && i<8
                let depth=Double((i+3*j)%7)/7
                let length=min(160,max(16,delta.y*(0.38+0.64*depth)))
                let floorY=impact.y
                let speed=740+12*length
                let fall=(floorY+length)/speed
                let period=fall+(near ? 0.38 : 0)
                guard period>0 else { continue }
                let elapsed=time+(origin.y+Double(j*379))/speed
                let cycle=floor(elapsed/period)
                let age=elapsed-cycle*period
                // A new lane for each successive drop. Keep the splash on
                // its parent streak's actual contact point for the entire decay.
                let lane=(near ? impact.x : origin.x)+Double(j*487)+cycle*733
                let x=lane-floor(lane/1920)*1920
                let y=min(floorY,age*speed)
                let end=Vec2(x+(y-floorY)*rake,y)
                let width=age<fall ? 0.65+depth*1.5 : 0
                pose[k]=end-Vec2(rake,1)*max(0,min(length,(fall-age)*speed))
                pose[k+1]=end
                pose[k+2]=end+Vec2(width,0)
                if near {
                    let u=max(0,(age-fall)/0.38)
                    let start=24*streams*3+i*9
                    for n in start..<(start+9) {
                        let d=pose[n]-impact
                        pose[n]=Vec2(x+d.x*sqrt(u)*1.65,floorY+d.y*(u>0 ? 1-u*u : 0))
                    }
                }
            }
        }
    }
}

extension DirectorStage {
    /// The paint pass expands the slab to ordinary paths. Only a retained
    /// slab that actually crosses this actor's baseline can catch the boots.
    /// No inference from a location name, a rain cue or a backdrop colour.
    private static func pavingSurface(_ scene:DirectorScenery,floor:Double) -> (wet:Double,opacity:Double,rain:Bool)? {
        for piece in scene.pieces.reversed() {
            guard let wet=piece.pavingWetness,(0...100).contains(wet),
                  piece.depth != .far,piece.foreground != true,piece.paths.count>=37,
                  let slab=piece.paths.first else { continue }
            let plate=DirectorPart(piece.name,0,0,slab).art
            guard let shape=plate.shapes.first,shape.commands.count==5,
                  case .move(let corner)=shape.commands.first,
                  corner.y+16<=floor,1170>=floor else { continue }
            let bounds=Rect(minX:-260,minY:corner.y,maxX:2180,maxY:1170)
            guard shape.commands==Shapes.rect(bounds) else { continue }
            let opacity=min(1,max(0,Double(piece.opacity ?? 100)/100))
            let rain=scene.pieces.contains { $0.motion == .rain && $0.foreground != true }
            return (Double(wet)/100,opacity,rain)
        }
        return nil
    }

    /// A moving alpha break, drawn across the reflected image, never
    /// through the solid ankle. Both legs and both facing directions see
    /// the same water. Animate only these few strip ends, not the figure.
    private static func surfaceBreaks(_ name:String,order:Int,floor:Double,cuts:[Range<Int>],
                                      surfaces:[(strength:Double,rain:Bool)],clock:FrameClock) throws -> Layer {
        var strips=[VectorShape]()
        for (i,depth) in [13,29,37,62,84,89,114,148,176].enumerated() {
            let y=floor+Double(depth)
            let width=0.75+Double(depth)*0.015
            var top=[Vec2](),bottom=[Vec2]()
            for j in 0...12 {
                let phase=Double(i*7+j*11)
                let x = -120.0+Double(j)*180+23*sin(phase*1.21)
                let z=y+sin(phase*1.73)*2.1
                top.append(Vec2(x,z))
                bottom.append(Vec2(x,z+width*(1.15+cos(phase))))
            }
            let edge=top+bottom.reversed()
            let commands:[PathCommand]=[.move(edge[0])]+edge.dropFirst().map { .line($0) }+[.close]
            strips.append(VectorShape(fillHex:"#FFFFFF",commands:commands,opacity:i%3==1 ? 0.8 : 0.48))
        }
        var layer=vector("水纹遮片 · "+name,strips,order)
        layer.visible=false
        layer.tags=["director:paving-ripples"]
        guard let art=layer.art else { return layer }
        let wet=cuts.indices.filter { surfaces[$0].strength>0 }
        let rainy=wet.filter { surfaces[$0].rain }
        guard !rainy.isEmpty else { return layer }
        let points=PointEditing.points(in:art)
        let capacity=56_000/points.count
        let frames=rainy.reduce(0) { $0+cuts[$1].count }
        // Reserve the start of each wet exposure and the last sample
        // of each rain exposure. Never tween through a cut.
        let available=capacity-wet.count-rainy.count
        guard available>0 else { return layer }
        let step=max(4,1+(frames-1)/available)
        var track=VectorPointAnimation(art:art)
        var bounds=art.bounds
        for i in wet {
            let span=cuts[i]
            if !surfaces[i].rain {
                track.keys.append(.init(time:clock.seconds(span.lowerBound),positions:points.map(\.position),
                                        easing:.linear,hold:true))
                continue
            }
            var samples=Array(stride(from:span.lowerBound,to:span.upperBound,by:step))
            if samples.last != span.upperBound-1 { samples.append(span.upperBound-1) }
            for frame in samples {
                try Task.checkCancellation()
                let t=clock.seconds(frame)
                let pose=points.map { point -> Vec2 in
                    let p=point.position
                    let lane=Double(point.ref.shape)
                    let phase=p.x*0.013+lane*2.3-2.96*t
                    return p+Vec2(12*sin(phase),1.3*cos(phase)+0.9*cos(t*1.64+lane))
                }
                track.keys.append(.init(time:t,positions:pose,easing:.linear,hold:frame==span.upperBound-1))
                bounds=bounds.union(Rect.bounding(points:pose))
            }
        }
        try track.validate(for:art)
        layer.pointAnimation=track
        layer.bounds=bounds
        return layer
    }

    private static func pavingPose(_ view:Layer,parent:UUID,name:String,tag:String) -> Layer {
        var group=Layer(name:name+" · "+view.name,kind:.group,order:view.order,
                        pivot:view.pivot,bounds:view.bounds,tags:[LinkedScene.stackTag,tag])
        group.parentID=parent
        group.anim=view.anim
        group.holdOpacityShutter=view.holdOpacityShutter
        group.holdLocalShutter=view.holdLocalShutter
        group.timelineBlock=view.timelineBlock
        group.visible=view.visible
        return group
    }

    /// Keep the cloth and its elbow correction on the static prefix.
    /// A turned hand also animates the smoothly skinned palm immediately
    /// before the pinned digits. Split only on a whole contour.
    private static func castFingers(_ arm:inout Layer,source:UUID) -> Layer? {
        guard let ink=arm.art,let track=arm.pointAnimation,arm.boundBoneIDs.count==3,
              let pinned=ink.shapes.firstIndex(where:{ $0.pointRig != nil }),pinned>0,
              ink.shapes[pinned...].allSatisfy({ shape in
                  shape.pointRig==Array(repeating:2,count:shape.commands.count)
              }) else { return nil }
        let points=PointEditing.points(in:ink)
        guard var prefix=points.firstIndex(where:{ $0.ref.shape==pinned }) else { return nil }
        for key in track.keys {
            guard key.positions.count==points.count else { return nil }
            if let i=(0..<prefix).first(where:{ key.positions[$0] != points[$0].position }) { prefix=i }
        }
        let first=points[prefix].ref.shape
        guard first>0 else { return nil }
        let sleeve=VectorArt(shapes:Array(ink.shapes[..<first]))
        let rest=PointEditing.points(in:sleeve).map(\.position)
        guard !rest.isEmpty,track.keys.allSatisfy({ $0.positions.starts(with:rest) }),
              (arm.smartShapes ?? []).allSatisfy({ curve in
                  curve.stops.allSatisfy { stop in stop.indices.allSatisfy(rest.indices.contains) }
              }) else { return nil }
        let inkTips=VectorArt(shapes:Array(ink.shapes[first...]))
        var motion=VectorPointAnimation(art:inkTips)
        motion.keys=track.keys.map { sample in
            var key=sample
            key.positions=Array(sample.positions.dropFirst(rest.count))
            return key
        }
        guard (try? motion.validate(for:inkTips)) != nil else { return nil }
        var tips=arm
        tips.id=UUID()
        tips.name += first==pinned ? " · 五指" : " · 手掌与五指"
        tips.art=inkTips
        tips.tags=["director:cast-fingers:"+source.uuidString]
        tips.pointAnimation=motion
        tips.smartShapes=nil
        // Unpinned palm contours need the same wrist blend and grid
        // bounds as the source arm. Only a digit-only copy is rigid.
        if first==pinned { tips.weightOverrides=nil }
        arm.art=sleeve
        arm.pointAnimation=nil
        arm.smartShapes=arm.smartShapes?.map { curve in
            SmartShapeTrack(driver:curve.driver,topology:sleeve.pointTopology,stops:curve.stops)
        }
        return tips
    }

    static func installPavingShadows(_ rig:Rig,actor:Int,parts:[DirectorPart],angles:[DirectorBoard.ActorView:[DirectorPart]],
                                     look:DirectorBoard.OriginalLook,cuts:[Range<Int>],
                                     locations:[String],sets:[String:DirectorScenery],in p:inout Project) throws {
        let clock=p.frameClock
        guard look.key == .upperLeft || look.key == .upperRight,
              let total=clock.count(seconds:p.duration),cuts.first?.lowerBound==0,cuts.last?.upperBound==total,
              locations.count==cuts.count,cuts.allSatisfy({ !$0.isEmpty }),
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.upperBound==$1.lowerBound }) else { return }

        // A parallel light over a level floor keeps every grounded point fixed.
        // Factor [1 -dx; 0 -dy] into rotation, signed scale, rotation. Both
        // groups turn around the same world-space baseline. Deform first,
        // project last, even when the character is mirrored or leaning.
        let dx=look.key == .upperLeft ? 0.74 : -0.74
        let dy=0.25
        let sum=atan2(dx,1-dy),difference=atan2(-dx,1+dy)
        let plus=hypot(1-dy,dx),minus=hypot(1+dy,dx)
        let density=look.style == .comic ? 0.76 : look.style == .ink ? 0.51 : 0.66
        let tint=HexColor.mix(look.shadow,"#0C1222",0.40)
        try Task.checkCancellation()
        guard p.layers.indices.contains(rig.base),p.layers.indices.contains(rig.shadow) else { return }
        let base=p.layers[rig.base],ambient=p.layers[rig.shadow]
        let owner="director:cast-owner:"+base.id.uuidString
        guard base.parentID==nil,base.tags.contains("director:drawn-rig"),base.tags.contains(DirectorFigure.Wave.tag),
              ambient.parentID==nil,ambient.pivot == .zero,
              !p.layers.contains(where:{ $0.tags.contains(owner) }) else { return }
        let floor=ambient.anim.y.value(at:0)
        guard floor.isFinite,floor>0,floor<p.canvasHeight,
              ambient.anim.y.keys.allSatisfy({ abs($0.value-floor)<0.001 }) else { return }
        let tones=sets.compactMapValues { scene -> Double? in
            guard let slab=pavingSurface(scene,floor:floor) else { return nil }
            return density*slab.opacity*(1-0.26*slab.wet)
        }
        guard locations.contains(where:{ (tones[$0] ?? 0)>0 }) else { return }
        let origin=Vec2(0,floor),order=ambient.order-5
        var cast=Layer(name:"地面投影 · "+base.name,kind:.group,order:order,pivot:origin,
                       bounds:base.bounds,tags:[LinkedScene.stackTag,owner])
        var axis=Layer(name:"投影方向 · "+base.name,kind:.group,order:order,pivot:origin,
                       bounds:base.bounds,tags:[LinkedScene.stackTag])
        cast.isolatedGroup=true
        cast.anim.rotation.setKey(time:0,value:(sum+difference)*0.5*Angle.rad2deg)
        cast.anim.scaleX.setKey(time:0,value:(plus+minus)*0.5)
        cast.anim.scaleY.setKey(time:0,value:(plus-minus)*0.5)
        axis.anim.rotation.setKey(time:0,value:(sum-difference)*0.5*Angle.rad2deg)
        axis.parentID=cast.id
        cast.childIDs=[axis.id]
        cast.holdOpacityShutter=true
        for (i,cut) in cuts.enumerated() {
            cast.anim.opacity.setKey(time:clock.seconds(cut.lowerBound),value:tones[locations[i]] ?? 0,easing:.segmentStep)
        }
        // Mask the composited silhouette once. The darks of crossing
        // arms, hair and coat must never stack at the seams.
        let region=Rect(minX:-260,minY:floor,maxX:2180,maxY:min(1170,floor+235))
        let falloff=Gradient.ramp([(0,"#FFFFFFFF"),(0.36,"#FFFFFFD8"),(0.72,"#FFFFFF87"),(1,"#FFFFFF00")])
        let wash=VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(region),gradient:falloff)
        var fade=vector("投影衰减 · "+base.name,[wash],order)
        fade.visible=false
        fade.tags=["director:cast-fade"]
        cast.installMaskStack([MaskStencil(source:fade.id)])

        let viewTag="director:angle-owner:"+base.id.uuidString
        let views=[base]+p.layers.filter { $0.tags.contains(viewTag) }
        var images=[Layer]()
        for view in views {
            try Task.checkCancellation()
            let drawing = view.id==base.id ? parts : angles.first { item in
                item.key.actor==actor && view.tags.contains("director:angle:"+item.key.angle.rawValue)
            }?.value
            guard view.parentID==nil,let drawing,
                  let head=drawing.first(where:{ $0.joint=="头" }),head.portrait?.figure != nil else { return }
            let children=view.childIDs.compactMap { p.layer($0) }
            var pose=pavingPose(view,parent:axis.id,name:"投影姿态",tag:"director:cast-view")
            let required:Set<String> = ["头","近腿","远腿","近臂","远臂","躯干"]
            guard required.isSubset(of:drawing.map(\.joint)) else { return }
            for part in drawing {
                guard let source=children.first(where:{ $0.name==view.name+" · "+part.joint }),
                      source.parentID==view.id,source.kind == .vector,source.maskStencils.isEmpty,
                      !source.boundBoneIDs.isEmpty,let art=source.art else { return }
                // The limbs keep their original mesh bounds, hinge corrections
                // and finger curves. No new bones or sampled pose keys.
                var image=source
                image.id=UUID()
                image.name="影形 · "+source.name
                image.parentID=pose.id
                image.childIDs=[]
                image.tags=["director:cast-of:"+source.id.uuidString]
                var shapes=art.shapes.map { original in
                    var solid=VectorShape(fillHex:tint,commands:original.commands)
                    solid.pointRig=original.pointRig
                    return solid
                }
                if part.joint=="头" {
                    // The rigid head needs no eye, lip or expression keys.
                    // Separate the moving locks to avoid leaving a second
                    // frozen fringe behind them when they sway.
                    guard art==part.art,source.boundBoneIDs.count==1 else { return }
                    image.pointAnimation=nil
                    if let hair=part.hair,let locks=lockPlate(hair,head:source,tint:tint),let strands=locks.art {
                        let slots=Set(hair.compactMap { $0.slots(in:art) }.joined())
                        shapes=shapes.indices.compactMap { slots.contains($0) ? nil : shapes[$0] }
                        var moving=image
                        moving.id=UUID()
                        moving.name="影形 · "+source.name+" · 发束"
                        moving.tags=["director:cast-locks"]
                        moving.art=strands
                        moving.pointAnimation=locks.pointAnimation
                        pose.childIDs.append(moving.id)
                        images.append(moving)
                    }
                }
                image.art=VectorArt(shapes:shapes)
                if source.tags.contains(fingerTag),let fingers=castFingers(&image,source:source.id) {
                    pose.childIDs.append(fingers.id)
                    images.append(fingers)
                }
                pose.childIDs.append(image.id)
                images.append(image)
            }
            axis.childIDs.append(pose.id)
            images.append(pose)
        }
        var candidate=p
        candidate.layers += [fade,cast,axis]+images
        do { try ProjectFile.validate(candidate) }
        catch is CancellationError { throw CancellationError() }
        catch { return }
        p=candidate
    }

    static func installPavingReflections(_ rigs:[Rig],look:DirectorBoard.OriginalLook,cuts:[Range<Int>],
                                         locations:[String],sets:[String:DirectorScenery],in p:inout Project) throws {
        let clock=p.frameClock
        guard let total=clock.count(seconds:p.duration),cuts.first?.lowerBound==0,cuts.last?.upperBound==total,
              locations.count==cuts.count,cuts.allSatisfy({ !$0.isEmpty }),
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.upperBound==$1.lowerBound }),
              sets.values.contains(where:{ $0.pieces.contains(where:{ $0.pavingWetness != nil }) }) else { return }
        for rig in rigs {
            try Task.checkCancellation()
            guard p.layers.indices.contains(rig.base),p.layers.indices.contains(rig.shadow) else { continue }
            let base=p.layers[rig.base],ambient=p.layers[rig.shadow]
            let owner="director:paving-owner:"+base.id.uuidString
            guard base.tags.contains("director:drawn-rig"),base.parentID==nil,
                  ambient.parentID==nil,ambient.pivot == .zero,
                  !p.layers.contains(where:{ $0.tags.contains(owner) }) else { continue }
            let floor=ambient.anim.y.value(at:0)
            guard floor.isFinite,floor>0,floor<p.canvasHeight,
                  ambient.anim.y.keys.allSatisfy({ abs($0.value-floor)<0.001 }) else { continue }
            let responses=sets.compactMapValues { scene -> (strength:Double,rain:Bool)? in
                guard let slab=pavingSurface(scene,floor:floor) else { return nil }
                return (slab.wet*slab.opacity,slab.rain)
            }
            let surfaces=locations.map { responses[$0] ?? (strength:0,rain:false) }
            guard surfaces.contains(where:{ $0.strength>0 }) else { continue }
            let order=ambient.order-12
            var mirror=Layer(name:"地面积水 · "+base.name,kind:.group,order:order,pivot:Vec2(0,floor),
                             bounds:base.bounds,tags:[LinkedScene.stackTag,owner])
            mirror.anim.scaleY.setKey(time:0,value:-1)
            mirror.holdOpacityShutter=true
            for (i,cut) in cuts.enumerated() {
                let amount=surfaces[i].strength
                mirror.anim.opacity.setKey(time:clock.seconds(cut.lowerBound),value:0.58*amount,easing:.segmentStep)
            }
            let rectangle=Rect(minX:-260,minY:floor,maxX:2180,maxY:floor+216)
            let falloff=Gradient.ramp([(0,"#FFFFFFFF"),(0.12,"#FFFFFFD4"),(0.38,"#FFFFFF82"),
                                      (0.71,"#FFFFFF34"),(1,"#FFFFFF00")])
            let wash=VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(rectangle),gradient:falloff)
            var fade=vector("湿地衰减 · "+base.name,[wash],order)
            fade.visible=false
            fade.tags=["director:paving-fade"]
            let gaps=try surfaceBreaks(base.name,order:order,floor:floor,cuts:cuts,surfaces:surfaces,clock:clock)
            let masks=[MaskStencil(source:fade.id),MaskStencil(source:gaps.id,operation:.subtract)]
            func tint(_ source:String) -> String {
                let ink=HexColor.mix(source,look.air,0.18)
                let shade=HexColor.parse(HexColor.mix(ink,look.shadow,0.23))
                return HexColor.format(r:shade.r,g:shade.g,b:shade.b,a:HexColor.parse(source).a)
            }
            let viewTag="director:angle-owner:"+base.id.uuidString
            let views=[base]+p.layers.filter { $0.tags.contains(viewTag) }
            var images=[Layer]()
            for view in views where view.parentID==nil {
                let children=view.childIDs.compactMap { p.layer($0) }
                var group=pavingPose(view,parent:mirror.id,name:"水中姿态",tag:"director:paving-view")
                var legs=[Layer]()
                for label in ["远腿","近腿"] {
                    guard let leg=children.first(where:{ $0.name==view.name+" · "+label }),
                          leg.parentID==view.id,leg.kind == .vector,leg.maskStencils.isEmpty,
                          leg.boundBoneIDs.count==3,leg.bindingMode == .smooth,
                          p.bone(leg.boundBoneIDs.last)?.tags.contains("director:foot")==true,
                          var art=leg.art else { continue }
                    // Share the three bone IDs, painted skin weights and knee
                    // correction. The group outside the pose reflects the
                    // fully posed outline. A rising heel leaves a real gap.
                    var image=leg
                    image.name="倒影 · "+leg.name
                    image.id=UUID()
                    image.parentID=group.id
                    image.childIDs=[]
                    image.tags=["director:paving-reflection","director:mirror-of:"+leg.id.uuidString]
                    for i in art.shapes.indices {
                        var shape=art.shapes[i]
                        shape.fillHex=tint(shape.fillHex)
                        shape.strokeHex=shape.strokeHex.map(tint)
                        shape.gradient=nil
                        art.shapes[i]=shape
                    }
                    image.art=art
                    image.installMaskStack(masks)
                    group.childIDs.append(image.id)
                    legs.append(image)
                }
                guard legs.count==2 else { continue }
                mirror.childIDs.append(group.id)
                images.append(group)
                images+=legs
            }
            guard !images.isEmpty else { continue }
            var candidate=p
            candidate.layers += [fade,gaps,mirror]+images
            do { try ProjectFile.validate(candidate) }
            catch is CancellationError { throw CancellationError() }
            catch { continue }
            p=candidate
        }
    }
}
