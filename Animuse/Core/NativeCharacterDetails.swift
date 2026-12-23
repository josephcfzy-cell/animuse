import Foundation

/// Bounded native paint operations on an artist-supplied cubic guide. This has no character,
/// garment, source artwork, image dependency, or code-evaluation facility.
enum NativeCharacterDetails {
    enum Kind: String, Codable, Equatable { case hairLock, clothFold, stitchedSeam, fabricWeave }

    struct Recipe: Codable, Equatable {
        var id: String
        var kind: Kind
        var guide: [[Double]]       // four [x,y] cubic control points, in canvas pixels
        var widths: [Double]       // full width at start, half arc length, end
        var region: [Double]       // [x,y,w,h]; a hard bound, NEVER a crop
        var palette: [String]      // shadow, body, light
        var density: Int
        var seed: UInt32
        var lightSide: Int? = nil  // -1 or +1, signed unit normal of the guide
        var opacity: Double? = nil
    }

    struct Invalid: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    static let instructions = """
    Native character detail recipe (optional; geometric brush, not a character template): {"id":"wet-fringe","kind":"hairLock","guide":[[151,112],[155,138],[136,182],[141,207]],"widths":[4,17,1],"region":[112,83,76,150],"palette":["#263547","#566B78","#A6B8BE"],"density":7,"seed":23}. All shown keys required; only optional keys: lightSide (-1 default or 1; relative to left normal [-dy,dx]), opacity (0.05...1, default 1). kind: hairLock (colored lock + nested tapering bundles), clothFold (volume + a compression ridge), stitchedSeam (piped seam & distinct stitches), fabricWeave (transparent curved warp/weft). Artist places one cubic from root to tip: four [x,y] control points in absolute canvas px. widths are FULL band widths at start, half traveled length and end; 0...192, midpoint >=2. region is [x,y,width,height] inside canvas, containing guide AND expanded ink; allow a margin of half the largest width. Keep guides regular, at least 8px long; no cusps/tight turns. Supply 3 literal #RRGGBB colors (dark, body, light), density 2...32, UInt32 seed 0...4294967295, unique id [a-z][a-z0-9-]{0,39}. Reversing the guide changes both taper and normal. Prefer a few intentional guides placed on a designed silhouette, not area-filling noise.
    """

    private struct P {
        var x,y:Double
        init(_ x:Double,_ y:Double) { self.x=x; self.y=y }
        static func +(p:P,q:P)->P {P(p.x+q.x,p.y+q.y)}
        static func -(p:P,q:P)->P {P(p.x-q.x,p.y-q.y)}
        static func *(p:P,k:Double)->P {P(p.x*k,p.y*k)}
        var norm:Double { hypot(x,y) }
        func dot(_ q:P)->Double { x*q.x+y*q.y }
    }
    private struct Box {
        let x,y,w,h:Double
        func has(_ p:P)->Bool { p.x.isFinite && p.y.isFinite && p.x>=x && p.y>=y && p.x<=x+w && p.y<=y+h }
    }
    /// Exact integer mixing; don't use Swift's process-randomized hashValue.
    private struct Variation {
        var state:UInt32
        mutating func unit()->Double {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Double(state >> 8) / 16_777_216
        }
    }
    private static func validate(_ r:Recipe,_ cw:Int,_ ch:Int)throws->Box {
        guard (1...16384).contains(cw),(1...16384).contains(ch) else { throw Invalid("Invalid character-detail canvas size.") }
        let id=r.id.utf8
        guard (1...40).contains(id.count),let first=id.first,(97...122).contains(first),
              id.allSatisfy({(97...122).contains($0)||(48...57).contains($0)||$0==45})
        else { throw Invalid("Character-detail ID must be a short lowercase local key.") }
        guard r.region.count==4,r.region.allSatisfy(\.isFinite) else { throw Invalid("region needs four finite pixel coordinates: [x,y,width,height].") }
        let b=Box(x:r.region[0],y:r.region[1],w:r.region[2],h:r.region[3])
        guard b.x>=0,b.y>=0,b.w>=1,b.h>=1,b.x+b.w<=Double(cw),b.y+b.h<=Double(ch) else { throw Invalid("Character-detail region must be inside canvas.") }
        guard r.guide.count==4,r.guide.allSatisfy({$0.count==2 && b.has(P($0[0],$0[1]))}) else { throw Invalid("Use exactly four [x,y] guide controls, all inside region.") }
        guard r.widths.count==3,r.widths.allSatisfy({$0.isFinite && (0...192).contains($0)}),r.widths[1]>=2 else { throw Invalid("Full widths must be in 0...192px; middle width must be >=2px.") }
        guard r.palette.count==3,r.palette.allSatisfy({ s in
            let a=s.utf8;return a.count==7 && a.first==35 && a.dropFirst().allSatisfy{(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)}
        }) else { throw Invalid("Palette must consist of three literal #RRGGBB colors, shadow/body/light.") }
        guard (2...32).contains(r.density),[-1,1].contains(r.lightSide ?? -1),
              (0.05...1).contains(r.opacity ?? 1) else { throw Invalid("Invalid detail density, opacity or light side.") }
        return b
    }

    private struct Guide {
        let a,b,c,d:P
        let widths:[Double]
        var lengths:[Double]=[0]
        var total:Double=0
        func point(_ t:Double)->P {
            let u=1-t
            return a*(u*u*u)+b*(3*u*u*t)+c*(3*u*t*t)+d*(t*t*t)
        }
        func tangent(_ t:Double)->P {
            let u=1-t
            return (b-a)*(3*u*u)+(c-b)*(6*u*t)+(d-c)*(3*t*t)
        }
        init(_ r:Recipe)throws {
            func p(_ i:Int)->P {P(r.guide[i][0],r.guide[i][1])}
            a=p(0); b=p(1); c=p(2); d=p(3); widths=r.widths
            var previous=a, direction=tangent(0)
            guard direction.norm>0.01 else { throw Invalid("Guide start has no direction; separate its first two controls.") }
            // Bounded, monotonic arc-length table. Guard against offset-path inversion and
            // one-sample normal reversals instead of drawing spikes at a cusp.
            for i in 1...128 {
                let t=Double(i)/128,q=point(t),v=tangent(t),speed=v.norm
                guard speed>0.01, direction.dot(v)>0 else { throw Invalid("Character-detail guide has a cusp or reverses direction.") }
                total += (q-previous).norm; lengths.append(total); previous=q; direction=v
            }
            guard total>=8 else {throw Invalid("Character-detail guide needs at least 8px of arc length.")}
            for i in 0...128 {
                let t=Double(i)/128,v=tangent(t),acc=(c-b*2+a)*(6*(1-t))+(d-c*2+b)*(6*t)
                let k=abs(v.x*acc.y-v.y*acc.x)/pow(v.norm,3)
                guard k*half(lengths[i]/total)<0.88 else {throw Invalid("Detail band too wide for this bend; reduce width or soften the guide.")}
            }
        }
        func half(_ s:Double)->Double {
            let i=s<0.5 ? 0 : 1,u=min(1,max(0,s*2-Double(i))),v=u*u*(3-2*u)
            return (widths[i]*(1-v)+widths[i+1]*v)*0.5
        }
        func tAtLength(_ s:Double)->Double {
            let l=max(0,min(total,s*total))
            if l<=0 {return 0}; if l>=total {return 1}
            var lo=0,hi=lengths.count-1
            while hi-lo>1 {let m=(lo+hi)/2;if lengths[m]<=l {lo=m} else {hi=m}}
            let v=(l-lengths[lo])/(lengths[hi]-lengths[lo])
            return (Double(lo)+v)/128
        }
        func sample(_ s:Double, _ lateral:Double)->P {
            let t=tAtLength(s),q=point(t),v=tangent(t)
            return q+P(-v.y,v.x)*(lateral*half(s)/v.norm)
        }
    }

    /// Centipixel quantization with a locale-independent decimal dot. Check quantized points
    /// again so that serialization cannot move an accepted fractional edge outside its box.
    private static func decimal(_ n:Int)->String {
        let s=n<0 ? "-" : "",m=abs(n),f=m%100
        return s+String(m/100)+(f==0 ? "" : (f%10==0 ? "."+String(f/10) : (f<10 ? ".0" : ".")+String(f)))
    }
    private struct Ink {
        let box:Box, palette:[String], opacity:Double
        var svg="",count=0
        var record:((String,String,Double)->Void)?=nil
        func quantized(_ p:P)throws->P {
            guard box.has(p) else {throw Invalid("Expanded character-detail ink crosses region; enlarge the region or reduce its width.")}
            let x=Int((100*p.x).rounded()),y=Int((100*p.y).rounded())
            guard box.has(P(Double(x)/100,Double(y)/100)) else {throw Invalid("Character-detail quantization crosses region; add a 0.01px margin.")}
            return P(Double(x),Double(y))
        }
        /// The quadratic midpoint spline lies in the convex hull of its samples, so the entire
        /// fill, not just knots, is bounded by the named rectangle. No outward SVG stroke.
        mutating func fill(_ left:[P],_ right:[P],_ color:Int,_ alpha:Double)throws {
            let back=Array(right.reversed()),origin=try quantized(left[0])
            func coordinates(_ p:P)->String { decimal(Int(p.x))+" "+decimal(Int(p.y)) }
            func cross(_ a:P,_ b:P)->Double { let u=a-origin,v=b-origin;return u.x*v.y-u.y*v.x }
            var previous=origin,d="M"+coordinates(origin),area6:Double=0
            func line(_ p:P)throws {
                let q=try quantized(p);area6+=3*cross(previous,q)
                d+="L"+coordinates(q);previous=q
            }
            func side(_ a:[P])throws {
                for i in 1..<(a.count-1) {
                    let c=try quantized(a[i]),q=try quantized((a[i]+a[i+1])*0.5)
                    // Six times signed area swept by the *serialized* quadratic segment.
                    area6+=2*cross(previous,c)+cross(previous,q)+2*cross(c,q)
                    d+="Q"+coordinates(c)+" "+coordinates(q);previous=q
                }
                try line(a[a.count-1])
            }
            try side(left);try line(back[0]);try side(back);area6+=3*cross(previous,origin);d+="Z"
            let pct=Int((max(0,min(1,alpha*opacity))*100).rounded())
            // Coordinates are in hundredths of a pixel. Reject actual zero/sub-centipixel²
            // fills or transparency after serialization rather than accepting invisible marks.
            guard abs(area6)>=6,pct>0 else {throw Invalid("Detail mark collapses at native precision; enlarge its band or reduce density.")}
            let path="<path fill=\""+palette[color]+"\" fill-opacity=\""+decimal(pct)+"\" d=\""+d+"\"/>"
            guard count<128,svg.utf8.count+path.utf8.count<=52*1024 else {throw Invalid("Character-detail output budget exceeded; lower density or split the guide.")}
            count+=1;svg+=path;record?(d,palette[color],Double(pct)/100)
        }

        mutating func band(_ g:Guide,_ start:Double,_ end:Double,_ spine:(Double)->Double,
                           _ radius:(Double)->Double,_ color:Int,_ alpha:Double,_ steps:Int=10)throws {
            var l=[P](),r=[P]()
            for i in 0...steps {
                let u=Double(i)/Double(steps),s=start+(end-start)*u,m=spine(u),w=radius(u)
                l.append(g.sample(s,m-w));r.append(g.sample(s,m+w))
            }
            try fill(l,r,color,alpha)
        }
        /// A weft pick traverses the surface from side to side, with its centre sagging
        /// along the local warp. Vary its length/thickness in arc space, not screen axes.
        mutating func cross(_ g:Guide,_ s:Double,_ lo:Double,_ hi:Double,_ pitch:Double,_ tint:Int,_ alpha:Double)throws {
            var l=[P](),r=[P]()
            for i in 0...5 {
                let u=Double(i)/5,x=lo+(hi-lo)*u
                let y=s+pitch*(0.19*(1-x*x)+0.12*x),w=pitch*0.064*(0.18+0.82*sin(Double.pi*u))
                l.append(g.sample(y-w,x));r.append(g.sample(y+w,x))
            }
            try fill(l,r,tint,alpha)
        }
    }

    static func expand(_ recipe:Recipe,canvasWidth:Int,canvasHeight:Int,record:((String,String,Double)->Void)?=nil)throws->String {
        let r=recipe,b=try validate(r,canvasWidth,canvasHeight),g=try Guide(r),side=Double(r.lightSide ?? -1),n=r.density
        var ink=Ink(box:b,palette:r.palette,opacity:r.opacity ?? 1,record:record),rng=Variation(state:r.seed)
        func taper(_ u:Double)->Double {sin(Double.pi*u)}
        switch r.kind {
        case .hairLock:
            // One continuous root-to-tip mass. Subordinate lanes gather into several clumps;
            // nested highlights follow the same lane rather than unrelated or isotropic scatter.
            try ink.band(g,0,1,{_ in 0},{_ in 1},0,1,18)
            try ink.band(g,0.012,0.992,{u in side*(0.13+0.13*taper(u))},{u in 0.61*pow(taper(u),0.53)},1,0.88,18)
            let clumps=max(2,min(6,(n+2)/3)),shift=rng.unit()*0.06-0.03
            for i in 0..<n {
                let cluster=i%clumps, rank=i/clumps, ranks=(n-1-cluster)/clumps+1
                let center = -0.72+1.44*(Double(cluster)+0.5)/Double(clumps)
                let separation=(Double(rank)+0.5)/Double(ranks)-0.5
                let lane=center+separation*(1.2/Double(clumps)),drift=rng.unit()*0.10-0.05
                let start=0.015+rng.unit()*0.19,end=0.79+rng.unit()*0.195,weight=(0.52+rng.unit()*0.65)/Double(n+7)
                func spine(_ u:Double)->Double {lane*(0.68+0.32*taper(u))+shift+drift*sin(2*Double.pi*u)}
                try ink.band(g,start,end,spine,{u in weight*pow(taper(u),0.73)},cluster%2==0 ? 1 : 0,0.65+0.18*rng.unit(),11)
                if rank==0 || (i%4==1 && lane*side>0) {
                    let ls=max(start,0.20+0.18*rng.unit()),le=min(end,ls+0.15+0.17*rng.unit())
                    try ink.band(g,ls,le,{u in spine((ls+(le-ls)*u-start)/(end-start))+side*weight*0.32},{u in weight*(rank==0 ? 0.65 : 0.38)*taper(u)},2,0.54+0.31*rng.unit(),8)
                }
            }
        case .clothFold:
            let ridge=0.24+0.12*rng.unit()
            try ink.band(g,0,1,{_ in 0},{_ in 1},1,0.93,18)
            try ink.band(g,0.01,0.985,{u in -side*(0.35+0.12*taper(u))},{u in 0.43*pow(taper(u),0.64)},0,0.79,16)
            try ink.band(g,0.035,0.94,{u in side*(ridge+0.14*sin(1.4*Double.pi*u))},{u in 0.27*pow(taper(u),0.75)},2,0.47,15)
            try ink.band(g,0.12,0.70,{u in side*(ridge+0.19*taper(u))},{u in 0.095*taper(u)},2,0.63,12)
            // Short asymmetric compression ridges fan *out of* a fold, never across the canvas.
            let folds=2+(n-2)/5
            for i in 0..<folds {
                let s=0.13+0.64*(Double(i)+0.3*rng.unit())/Double(folds),e=min(0.97,s+0.08+0.06*rng.unit())
                let h=0.18+0.14*rng.unit()
                try ink.band(g,s,e,{u in -side*(0.67-(0.37+h)*u*u)},{u in 0.058*taper(u)},0,0.53,6)
                try ink.band(g,s+0.012,e,{u in -side*(0.71-(0.37+h)*u*u)},{u in 0.031*taper(u)},2,0.35,6)
            }
        case .stitchedSeam:
            try ink.band(g,0,1,{_ in 0},{u in 0.58*(0.72+0.28*taper(u))},0,0.80,18)
            try ink.band(g,0,1,{_ in side*0.23},{u in 0.37*(0.64+0.36*taper(u))},1,0.94,18)
            try ink.band(g,0.01,0.99,{_ in side*0.52},{u in 0.065*(0.30+0.70*taper(u))},2,0.46,16)
            for i in 0..<n {
                let pitch=1/Double(n),s=(Double(i)+0.16+rng.unit()*0.12)*pitch,e=s+pitch*(0.45+rng.unit()*0.12)
                let lean=0.09+0.1*rng.unit()
                try ink.band(g,s,e,{u in side*(-0.22+lean*u)},{u in 0.18*(0.12+0.88*taper(u))},0,0.90,5)
                try ink.band(g,s+0.035*pitch,e,{u in side*(-0.18+lean*u)},{u in 0.114*(0.08+0.92*taper(u))},2,0.89,5)
            }
        case .fabricWeave:
            // Open textile overlay. Longitudinal yarns survive throughout; alternating
            // weft intervals deliberately leave the crossing warp on top every other pick.
            let lanes=3+min(3,n/8),pitch=0.88/Double(n)
            for j in 0..<lanes {
                let lane = -0.76+1.52*Double(j)/Double(lanes-1),delta=(rng.unit()-0.5)*0.06
                try ink.band(g,0.03,0.97,{u in lane+delta*taper(u)},{u in 0.043*(0.17+0.83*taper(u))},lane*side>=0 ? 1 : 0,0.72,10)
            }
            for i in 0..<n {
                let s=0.06+(Double(i)+0.25+0.16*rng.unit())*pitch
                let at = -0.76+1.52*Double(i%lanes)/Double(lanes-1)
                let tint=i.isMultiple(of:2) ? 2 : 1
                try ink.cross(g,s,-0.96,at-0.075,pitch,tint,side<0 ? 0.72 : 0.50)
                try ink.cross(g,s,at+0.075,0.96,pitch,tint,side>0 ? 0.72 : 0.50)
            }
        }
        return ink.svg
    }
}

extension NativeCharacterDetails.Recipe {
    /// Reject unknown keys instead of letting a misspelled brush field appear to have worked.
    /// Read bounded numeric collections element by element; a malformed oversized list need
    /// not be allocated as artist geometry before being rejected.
    private struct Key:CodingKey {
        let stringValue:String
        init(stringValue:String){self.stringValue=stringValue}
        var intValue:Int?{nil};init?(intValue:Int){nil}
    }
    init(from decoder:Decoder)throws {
        let raw=try decoder.container(keyedBy:Key.self)
        let names:Set<String>=["id","kind","guide","widths","region","palette","density","seed","lightSide","opacity"]
        guard raw.allKeys.allSatisfy({names.contains($0.stringValue)}) else {throw NativeCharacterDetails.Invalid("Unknown character-detail field.")}
        let c=try decoder.container(keyedBy:CodingKeys.self)
        func exact<T:Decodable>(_ input:inout UnkeyedDecodingContainer,_ n:Int,_ type:T.Type)throws->[T] {
            if let c=input.count,c != n {throw NativeCharacterDetails.Invalid("Wrong number of values in character-detail field.")}
            var a=[T]();for _ in 0..<n {a.append(try input.decode(T.self))}
            guard input.isAtEnd else {throw NativeCharacterDetails.Invalid("Too many values in character-detail field.")};return a
        }
        var curves=try c.nestedUnkeyedContainer(forKey:.guide)
        if let n=curves.count,n != 4 {throw NativeCharacterDetails.Invalid("guide must have four cubic controls.")}
        var points=[[Double]]()
        for _ in 0..<4 {var point=try curves.nestedUnkeyedContainer();points.append(try exact(&point,2,Double.self))}
        guard curves.isAtEnd else {throw NativeCharacterDetails.Invalid("Extra guide control.")}
        var w=try c.nestedUnkeyedContainer(forKey:.widths),b=try c.nestedUnkeyedContainer(forKey:.region),p=try c.nestedUnkeyedContainer(forKey:.palette)
        self.init(id:try c.decode(String.self,forKey:.id),kind:try c.decode(NativeCharacterDetails.Kind.self,forKey:.kind),
                  guide:points,widths:try exact(&w,3,Double.self),region:try exact(&b,4,Double.self),palette:try exact(&p,3,String.self),
                  density:try c.decode(Int.self,forKey:.density),seed:try c.decode(UInt32.self,forKey:.seed),
                  lightSide:c.contains(.lightSide) ? try c.decode(Int.self,forKey:.lightSide) : nil,
                  opacity:c.contains(.opacity) ? try c.decode(Double.self,forKey:.opacity) : nil)
    }
}
