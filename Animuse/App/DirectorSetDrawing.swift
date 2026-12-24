import Foundation

/// A drawing vocabulary for the text director. Expand once into normal editable
/// paths so saved takes do not depend on a seed, future brush changes or a model.
enum DirectorSetDrawing {
    typealias Piece = DirectorScenery.Piece
    static let instructions = """

    OPTIONAL PERSPECTIVE PAINT for original sets. For architecture or landscapes prefer a shared layout and compose individual planes with paint. Keep bespoke story silhouettes in paths. Choose only elements actually in this location. Example top-level field:
    "layout":{"vanish":1350,"horizon":600,"shadow":"101A38","air":"568BC4","light":"FFF4D2","accent":"FF914C","seed":28}
    Match the palette to this beat. Vanish x 0..1920, horizon y 380..680, optional integer seed. On any named piece replace paths with e.g. "paint":{"kind":"arcade","x":2020,"y":800,"size":720}. May add paths over it (lights index your paths). Painter order, exact landmark and depths still apply. With layout use 3–16 pieces, max 40 contours per piece and 320 total after expansion. Approximate costs:
    far: sky (21), ridge (8, y crest baseline, size relief), town (35, y base, size tower height).
    Landscape brushes for any depth: pine (33, x,y root, size height, rise signed sideways lean), pagoda (up to 39, x,y base, size height, tiers 2..7), lake (35, y waterline). A wash, sun or other custom shape can be its own paths piece. Set field:"vertical" on a light to span the exact contour height.
    mid: paving (37, horizon<y<840), arcade (36, x,y near outside foot, y>horizon, x at least 320 from vanish on either side, size height), rail (24, y base, size height), eave (26, y lower edge at left, rise signed change at right), clock (22, x,y centre, size radius, minute 0..719 since twelve), lamp (14, x,y lit centre, size half-width), glow (1, x,y centre, size radius, own layer opacity 20–65).
    near: shimmer (20, moving glints, x aligned to light, y start on paving or water, size width), rain (32, one animated curtain, opacity 25–50, rise horizontal drift per 100 down, optional y first wet ground for splashes), or custom framing paths. For wet surfaces add {"name":"wet stone","depth":"mid","opacity":45,"paint":{"kind":"reflection","source":"exact earlier arcade name"}} (13 paths) after the arcade. glow and shimmer can take source naming an earlier lamp to align automatically. Integers x -100..2020, y 0..1080, size 8..1100, rise -500..500. Optional paint.tint overrides local colour. Omit layout for fully freehand sets.
    """

    private enum Keys:String,CodingKey { case layout, pieces }
    private struct Layout:Decodable {
        let vanish,horizon:Int
        let shadow,air,light,accent:String
        var seed:Int?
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
        guard let layout=try box.decodeIfPresent(Layout.self,forKey:.layout) else { return nil }
        func pigment(_ v:String) -> Bool { v.utf8.count==6 && DirectorCelPaint.rgb(v) != nil }
        guard (0...1920).contains(layout.vanish),(380...680).contains(layout.horizon),
              [layout.shadow,layout.air,layout.light,layout.accent].allSatisfy(pigment) else {
            throw DirectionFailure("布景消失点应在 x 0–1920、y 380–680，色板使用六位十六进制")
        }
        var rows=try box.nestedUnkeyedContainer(forKey:.pieces)
        var result=[Piece](),sources=[String:Brush](),total=0
        while !rows.isAtEnd {
            guard result.count<16 else { throw DirectionFailure("透视布景最多 16 层") }
            let row=try rows.decode(Plane.self)
            var piece=row.piece
            if var b=row.paint {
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
                    case (.reflection,.arcade):
                        b.x=original.x
                        b.y=original.y
                        b.size=original.size
                    case (.glow,.lamp),(.shimmer,.lamp):
                        b.x=original.x
                        if b.kind == .glow { b.y=original.y }
                    default: throw DirectionFailure("倒影需引用拱廊，光晕或碎光需引用灯具")
                    }
                    b.tint=b.tint ?? original.tint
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
                try pen.draw()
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
                if b.kind == .rain { piece.motion = .rain }
                if b.kind == .shimmer { piece.motion = .shimmer }
            }
            total += piece.paths.count
            guard total<=320 else { throw DirectionFailure("透视布景超过 320 条路径，合并重复景物") }
            result.append(piece)
        }
        return result
    }

    private final class Pen {
        let b:Brush
        let v,h:Int
        let dark,air,lit,fire:String
        var paths=[String](),lights=[Piece.Light]()
        var seed:UInt64
        init(_ layout:Layout,_ brush:Brush) {
            b=brush
            v=layout.vanish
            h=layout.horizon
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
            for i in 0..<8 {
                let x=pick(-180...1650), y=h-pick(55...325)
                let w=pick(190...630),a=pick(9...45)
                let base=mix(top,fire,i%2==0 ? 51 : 30)
                let cloud=i<4 ? mix(top,dark,pick(8...42)) : base
                path(cloud,"\(point(x,y)) Q \(point(x+w/6,y-5)) \(point(x+w/4,y-a/2)) Q \(point(x+w/3,y-a)) \(point(x+w/2,y-a*2/3)) C \(point(x+w*3/5,y-2*a)) \(point(x+w*2/3,y-a)) \(point(x+w*3/4,y-a/2)) L \(point(x+w,y-4)) Q \(point(x+w/2,y+6)) \(point(x,y))")
                if i<4 { fade(base) }
                poly(mix(edge,base,24),x-26,y+4,x+w*3/4,y-1,x+w/2,y+4,x+w/5,y+6)
            }
        }

        func ridge(_ y:Int,_ relief:Int) {
            let c=b.tint ?? mix(dark,air,60)
            let floor=min(1320,y+212),mist=mix(air,lit,67)
            var panels=[(line:String,top:Int)]()
            var x = -218, z=y
            for _ in 0..<8 {
                let right=x+300, summit=x+pick(62...239),peak=y-relief*pick(33...105)/100
                let end=y-relief*pick(2...42)/100
                var high=min(z,end)
                var line=point(x,floor)+" L "+point(x,z)
                for j in 1...36 {
                    let u=x+8*j
                    let slope = u<summit ? (z-peak)*(summit-u)/(summit-x) : (end-peak)*(u-summit)/(right-summit)
                    let noise=pick(-8...8)+Int(7*sin(Double(u)/24))
                    high=min(high,peak+slope+noise)
                    line += " L "+point(u,peak+slope+noise)
                }
                panels.append((line+" L "+point(right,end)+" L "+point(right,floor),max(-300,high)))
                x=right-1
                z=end
            }
            // One continuous air gradient across the entire range. Restarting
            // the same gradient at each summit leaves visible vertical seams.
            let top=panels.map(\.top).min() ?? y
            for panel in panels {
                let start=Double(panel.top-top)/Double(floor-top)
                path(String(HexColor.mix(c,mist,start).dropFirst()),panel.line)
                fade(mist)
            }
        }

        func lake(_ y:Int) {
            let c=b.tint ?? air
            bar(mix(c,lit,63),-260,y,2440,1360-y)
            fade(c)
            for i in 0..<34 {
                let x=pick(-120...1980),z=y+pick(0...max(1,1060-y))
                let w=pick(60...510),d=pick(1...5)
                let hue=i%3==0 ? mix(c,dark,13) : mix(c,lit,pick(52...92))
                poly(hue,x,z,x+w/3,z-d,x+w,z,x+w*3/4,z+d/2,x+w/5,z+1)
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

        func town(_ y:Int,_ scale:Int) {
            let walls=b.tint ?? mix(dark,air,32)
            for i in 0..<7 {
                let start = -85+i*305
                var x=start, line=point(x,y+160)
                for j in 0..<7 {
                    let roof=y-scale*pick(30...112)/100
                    let width=j==6 ? start+313-x : pick(26...48)
                    line += " L "+point(x,roof)+" L "+point(x+width/3,roof)
                    let peak=roof-pick(4...19)
                    line += " L "+point(x+width/3,peak)+" L "+point(x+2*width/3,peak)
                    line += " L "+point(x+2*width/3,roof)+" L "+point(x+width,roof)
                    x+=width
                }
                path(mix(walls,air,pick(2...22)),line+" L "+point(x,y+160))
                fade(air)
                for _ in 0..<4 {
                    let px=pick(start...start+298),py=y-pick(2...max(3,scale/3))
                    let glow=mix(fire,lit,pick(15...100))
                    let w=pick(3...7)
                    var lights=point(px,py)
                    for j in 0..<pick(2...5) {
                        let u=px+j*(w+5)
                        lights += " L \(point(u,py)) L \(point(u,py-5)) L \(point(u+w,py-5)) L \(point(u+w,py))"
                    }
                    path(glow,lights)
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
            let glaze=mix(lit,c,62)
            let ink=mix(c,dark,82)
            bar(c,-260,y,2440,max(180,1170-y))
            fade(dark)
            bar(dark,-260,max(y+178,1168),2440,160)
            bar(ink,-250,y,2420,14)
            bar(glaze,-250,y+12,2420,4)
            for n in -5...6 {
                let x=960+310*n
                let back=v+(x-v)*(y+16-h)/(1190-h)
                poly(ink,back,y+16,x,1190,x+5,1190,back+1,y+16)
            }
            for d in [24,48,87,151,252,413] where y+d<1310 {
                let t=2+d/108
                bar(ink,-225,y+d,2370,t)
                bar(mix(c,lit,20),-225,y+d+t,2370,max(1,t/2))
            }
            // Low, irregular sky reflections broken along the joints.
            for _ in 0..<9 {
                let x=pick(0...1880),z=y+pick(32...285)
                let length=pick(100...460)
                poly(mix(c,lit,pick(8...33)),x-length/2,z,x,z-3,x+length/3,z-2,x+length/2,z+1,x,z+3)
            }
        }

        // Map a rectified facade to a one-point perspective plane. Equal bays
        // have equal increments in reciprocal scale, including their arches.
        func arcade(_ x:Int,_ y:Int,_ height:Int) throws {
            guard abs(x-v)>=320,y>h else { throw DirectionFailure("拱廊近端要在地平线下，距消失点至少 320") }
            let c=b.tint ?? dark
            let edge=mix(c,air,56),trim=mix(c,fire,52)
            func project(_ u:Int,_ elevation:Int) -> String {
                let scale=1000+u*5
                let px=v+(x-v)*1000/scale
                let py=h+((y-h)*1000-height*elevation)/scale
                return point(px,py)
            }
            func beam(_ color:String,_ u:Int,_ a:Int,_ w:Int,_ d:Int) {
                path(color,"\(project(u,a)) L \(project(u+w,a)) L \(project(u+w,a+d)) L \(project(u,a+d))")
            }
            if b.kind == .reflection {
                // Reverse elevation across the foot, not the image centre.
                // Ripple edges break the reflected piers while joints show through.
                beam(c,0,-760,1050,760)
                fade(mix(air,c,48))
                for i in 0..<4 {
                    let u=i*260
                    let glow=i==1 ? air : mix(fire,lit,28)
                    var line=project(u+34,-82)
                    for k in 1...12 {
                        line += " L "+project(u+pick(12...55),-82-k*48)
                    }
                    for k in (0...12).reversed() {
                        line += " L "+project(u+pick(194...253),-82-k*48)
                    }
                    path(glow,line)
                    fade(mix(air,c,48))
                    beam(c,u+118,-640,15,560)
                    beam(mix(glow,lit,50),u+17,-185,231,16)
                }
                return
            }
            beam(c,0,-48,1050,52)
            beam(edge,0,0,1050,1000)
            fade(c,0)
            beam(c,0,895,1050,105)
            beam(trim,0,871,1050,15)
            beam(c,0,765,1050,92)
            beam(edge,0,775,1050,12)
            beam(c,0,0,1050,80)
            beam(trim,0,76,1050,8)
            for i in 0..<4 {
                let u=i*260
                func arch(_ color:String,_ a:Int,_ d:Int) {
                    let left=u+a,right=u+260-a
                    path(color,"\(project(left,88)) L \(project(left,490)) C \(project(left,490+d)) \(project(right,490+d)) \(project(right,490)) L \(project(right,88))")
                }
                arch(trim,24,310)
                arch(i%2==0 ? fire : mix(fire,lit,44),32,282)
                fade(i==1 ? air : lit)
                beam(c,u+122,88,12,620)
                beam(c,u+32,421,196,19)
                beam(c,u+28,225,208,23)
                beam(edge,u+8,74,11,690)
                beam(trim,u+1,32,6,730)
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
            oval(dark,x,y,r,r)
            oval(metal,x,y,r*92/100,r*92/100)
            fade(edge,120)
            oval(dark,x,y,r*88/100,r*88/100)
            oval(lit,x,y,r*81/100,r*81/100)
            fade(mix(metal,lit,26),105)
            func tick(_ a:Double,_ start:Int,_ end:Int,_ width:Int) {
                func polar(_ distance:Int,_ offset:Int) -> String {
                    let dx=Double(distance)*sin(a)+Double(offset)*cos(a)
                    let dy=Double(offset)*sin(a)-Double(distance)*cos(a)
                    return point(x+Int(dx),y+Int(dy))
                }
                let w=max(1,width)
                path(dark,"\(polar(start,-w)) L \(polar(end,-w)) L \(polar(end,w)) L \(polar(start,w))")
            }
            for i in 0..<12 { tick(Double(i)*Double.pi/6,r*(i%3==0 ? 56 : 65)/100,r*74/100,r/46) }
            let minute=Double(b.minute ?? 605)
            tick(minute*Double.pi/360,-r/10,r*43/100,r/22)
            tick(minute*Double.pi/30,-r/6,r*67/100,r/38)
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
            poly(lit,x-r/2,y-r,x+r/2,y-r,x+r/3,y+r-thick,x-r/3,y+r-thick)
            for d in [-1,1] {
                poly(trim,x+d*r/2,y-r,x+d*r/3,y+r,x+d*r/3+thick/2,y+r,x+d*r/2+thick/2,y-r)
            }
            poly(dark,x-r*4/3,y-r,x-r/3,y-7*r/5,x+r/3,y-7*r/5,x+4*r/3,y-r)
            bar(trim,x-4*r/3,y-r,8*r/3,thick)
            bar(dark,x-4*r/5,y+r-thick,8*r/5,thick*2)
            bar(hue,x-r/2,y+r-thick,r,thick/2)
            oval(dark,x,y+r+thick,r/6,r/4)
        }

        func shimmer(_ x:Int,_ y:Int,_ width:Int) {
            let c=b.tint ?? fire
            let hot=mix(c,"FFFFFF",56)
            let length=max(72,min(370,1110-y))
            // The underpainting stays registered to the source. The narrow
            // highlights break into asymmetric facets toward the viewer.
            oval(c,x,y+length/2,max(18,width*2/3),length/2)
            lights.append(.init(path:0,to:c,angle:0,field:.pool))
            for n in 0..<19 {
                let z=y+6+length*n*(n+12)/580+pick(-2...2)
                let w=max(5,width*pick(30...84)*(30+3*n)/10000)
                let u=x+pick(-width...width)*(22+n)/160
                let t=pick(1...3)+n/7
                let hue=n%4==0 ? hot : mix(c,air,pick(5...42))
                let l=u-w, r=u+w, a=u+pick(-w...w)/2
                poly(hue,l,z,l+w/3,z-1,a,z-t,r-w/4,z-t/3,r,z-1,
                     u+w/5,z+1,u+w/3,z+t,a,z+1,l+w/5,z+2)
                if n%3==0 { fade(mix(c,dark,34)) }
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
        var budget=360_000
        for piece in scene.pieces {
            guard let motion=piece.motion,piece.foreground != true,
                  let slot=layers.firstIndex(where:{ $0.name==piece.name && $0.tags.contains("film-original-set") }),
                  var art=layers[slot].art,art.shapes.count>=motion.count else { continue }
            try Task.checkCancellation()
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
