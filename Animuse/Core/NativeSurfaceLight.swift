import Foundation

/// Artist-directed 2D lighting for an authored local plane. This primitive makes paint,
/// not an asset: the caller must bind its result to the named visible source silhouette.
/// The normal field is an analytic form proxy, not inferred anatomy or scene lighting.
enum NativeSurfaceLight {
    enum Kind: String, Codable, Equatable { case formWash, celPlanes, edgeSheen }
    struct Recipe: Codable, Equatable {
        var id: String, kind: Kind, target: String
        var region, key: [Double]
        var palette: [String]
        var strength, softness: Double
        enum CodingKeys: String, CodingKey, CaseIterable { case id,kind,target,region,key,palette,strength,softness }
        init(id:String,kind:Kind,target:String,region:[Double],key:[Double],palette:[String],strength:Double,softness:Double) {
            self.id=id;self.kind=kind;self.target=target;self.region=region;self.key=key
            self.palette=palette;self.strength=strength;self.softness=softness
        }
        private struct AnyKey: CodingKey {
            let stringValue:String; var intValue:Int? {nil}
            init?(stringValue:String){self.stringValue=stringValue};init?(intValue:Int){return nil}
        }
        init(from decoder: Decoder)throws {
            let all=try decoder.container(keyedBy:AnyKey.self)
            let expected=Set(CodingKeys.allCases.map(\.rawValue))
            guard Set(all.allKeys.map(\.stringValue))==expected else {throw Issue("Unknown or missing surface light field.")}
            let c=try decoder.container(keyedBy:CodingKeys.self)
            func array<T:Decodable>(_ k:CodingKeys,_ type:T.Type,_ n:Int)throws->[T] {
                var b=try c.nestedUnkeyedContainer(forKey:k)
                if let count=b.count,count != n {throw Issue("Wrong surface light array size.")}
                var a=[T]()
                for _ in 0..<n {
                    guard !b.isAtEnd else {throw Issue("Incomplete surface light array.")}
                    a.append(try b.decode(T.self))
                }
                guard b.isAtEnd else {throw Issue("Extra surface light array values.")};return a
            }
            let id=try c.decode(String.self,forKey:.id),target=try c.decode(String.self,forKey:.target)
            let palette=try array(.palette,String.self,3)
            guard NativeSurfaceLight.localKey(id), NativeSurfaceLight.localKey(target),id != target,
                  palette.allSatisfy(NativeSurfaceLight.hexInk) else {throw Issue("Invalid local light ID, target ID or palette.")}
            self.init(id:id,kind:try c.decode(Kind.self,forKey:.kind),target:target,
                      region:try array(.region,Double.self,4),key:try array(.key,Double.self,2),palette:palette,
                      strength:try c.decode(Double.self,forKey:.strength),softness:try c.decode(Double.self,forKey:.softness))
        }
    }
    struct Issue:LocalizedError {let message:String;init(_ s:String){message=s};var errorDescription:String?{message}}
    static let instructions = """
    surfaceLights (optional group array): an authored surface receives locally calculated native shading, NOT an image or an automatic character. Example: {"id":"cheek-key","kind":"formWash","target":"face-plane","region":[260,270,320,430],"key":[-0.8,-0.6],"palette":["#563F57","#CE8580","#FBD7AB"],"strength":0.82,"softness":0.75}. All eight fields required. target is a direct named, untransformed opaque filled path/rect/ellipse/circle/polygon in this SAME neutral group, with literal #RRGGBB fill, no stroke; never a nested shape, recipe, group or ID in another group. No separate surfaceBindings entry for a light. Region is the in-canvas [x,y,width,height] of the desired rounded lighting plane; both dimensions >=12px. key=[dx,dy] points TOWARD the projected light in canvas coordinates (negative y = above); each component -1...1, length >=0.1, software normalizes. palette=three literal #RRGGBB inks [shadow tint, reflected/bounce tint, key/specular tint]; strength 0.05...1, softness 0...1. formWash produces a broad rounded shadow/key transition and cooler/warm return; celPlanes makes a few hard-edged planes with a controlled terminator and bounce; edgeSheen places a tapered specular crescent on the light-facing edge of the region's elliptic form, NOT a silhouette outline. Choose the region as carefully as the lamp; a misaligned region cannot infer anatomical form. Avoid glazing eyes, seams or near objects: author them later in the same stack. Reuse the same key across touching planes where light should agree. Do not send generated polygons. IDs start lowercase a-z then lowercase letters, digits or hyphens (1...40 chars).
    """
    private static func localKey(_ s:String)->Bool {
        let b=s.utf8
        return (1...40).contains(b.count) && b.first.map{(97...122).contains($0)}==true &&
        b.allSatisfy{(97...122).contains($0)||(48...57).contains($0)||$0==45}
    }
    private static func hexInk(_ s:String)->Bool {
        let b=s.utf8
        return b.count==7 && b.first==35 && b.dropFirst().allSatisfy{(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)}
    }
    private struct P:Equatable { let x,y:Double;init(_ x:Double,_ y:Double){self.x=x;self.y=y} }
    private struct Q:Equatable {let x,y:Int}
    private static func decimal(_ n:Int,_ places:Int)->String {
        let d=places==2 ? 100:1000, r=n%d
        if r==0{return String(n/d)}
        var s=String(r);s=String(repeating:"0",count:places-s.count)+s
        while s.last=="0" {s.removeLast()};return "\(n/d)."+s
    }
    static func expand(_ r:Recipe,canvasWidth:Int,canvasHeight:Int)throws->String {
        guard (16...16384).contains(canvasWidth),(16...16384).contains(canvasHeight),
              localKey(r.id),localKey(r.target),r.id != r.target,
              r.palette.count==3,r.palette.allSatisfy(hexInk),r.region.count==4,r.region.allSatisfy(\.isFinite),
              r.key.count==2,r.key.allSatisfy({$0.isFinite && (-1...1).contains($0)}),
              r.strength.isFinite,(0.05...1).contains(r.strength),r.softness.isFinite,(0...1).contains(r.softness)
        else {throw Issue("Invalid surface light parameters.")}
        let x=r.region[0],y=r.region[1],w=r.region[2],h=r.region[3]
        guard x>=0,y>=0,w>=12,h>=12,x+w<=Double(canvasWidth),y+h<=Double(canvasHeight),hypot(r.key[0],r.key[1])>=0.1
        else {throw Issue("Surface light needs an in-canvas region >=12px on both axes and a nonzero light direction.")}
        // Transform the direction into ellipse coordinates; after scaling back the
        // projected specular-axis displacement is parallel to the artist's camera-space key.
        let px=r.key[0]/w,py=r.key[1]/h,m=hypot(px,py),kx=px/m,ky=py/m
        let soft=r.softness, cx=x+w/2,cy=y+h/2
        let qxMin=Int(ceil(x*100)),qxMax=Int(floor((x+w)*100)),qyMin=Int(ceil(y*100)),qyMax=Int(floor((y+h)*100))
        var pieces=[String](),bytes=0
        func fill(_ input:[P],_ ink:Int,_ opacity:Double)throws {
            var polygon=input
            // Rectangular clipping of the analytic field is separate from the mandatory
            // authored target clip; intersect edges, never clamp vertices to manufacture corners.
            for axis in 0..<4 {
                if polygon.isEmpty {return}
                func distance(_ p:P)->Double {switch axis {case 0:return p.x-x;case 1:return x+w-p.x;case 2:return p.y-y;default:return y+h-p.y}}
                var next=[P](),a=polygon.last!,da=distance(a)
                for b in polygon {
                    let db=distance(b)
                    if (da<0) != (db<0) {
                        let t=da/(da-db)
                        next.append(P(a.x+t*(b.x-a.x),a.y+t*(b.y-a.y)))
                    }
                    if db>=0{next.append(b)};a=b;da=db
                }
                polygon=next
            }
            var v=[Q]()
            for p in polygon {
                let q=Q(x:min(qxMax,max(qxMin,Int((p.x*100).rounded()))),y:min(qyMax,max(qyMin,Int((p.y*100).rounded()))))
                if q != v.last {v.append(q)}
            }
            if v.last==v.first && !v.isEmpty {v.removeLast()}
            guard v.count>=3 else{return}
            var area:Int64=0
            for i in v.indices {
                let a=v[i],b=v[(i+1)%v.count]
                area+=Int64(a.x)*Int64(b.y)-Int64(b.x)*Int64(a.y)
            }
            let a=Int((max(0,min(1,opacity))*1000).rounded())
            guard abs(area)>=2,a>0 else{return}
            var d=""
            for (i,p) in v.enumerated() {d+=(i==0 ? "M":"L")+decimal(p.x,2)+" "+decimal(p.y,2)};d+="Z"
            let piece="<path d=\""+d+"\" fill=\""+r.palette[ink]+"\" fill-opacity=\""+decimal(a,3)+"\"/>"
            bytes+=piece.utf8.count
            guard pieces.count<40,bytes<=48*1024 else{throw Issue("Surface light's bounded native path budget exceeded.")}
            pieces.append(piece)
        }
        func point(_ u:Double,_ v:Double,_ ax:Double,_ ay:Double,_ radius:Double)->P {
            P(cx+(u*ax-v*ay)*w*radius/2,cy+(u*ay+v*ax)*h*radius/2)
        }
        // Isolines of max(0,N·L) on the upper hemisphere. For a fixed transverse
        // coordinate v, solve s*u+c*sqrt(1-u²-v²)>=level analytically as an angular
        // interval. The two projected branches meet at their exact tips and never cross.
        func cap(_ level:Double,_ elevation:Double,_ ax:Double,_ ay:Double,_ radius:Double)->[P] {
            let vMax=sqrt(1-level*level),angle=acos(elevation),halfPi=Double.pi/2
            var lo=[P](),hi=[P]()
            for i in 0...24 {
                let v=vMax*sin(halfPi*(Double(i)/12-1)), rr=sqrt(max(0,1-v*v))
                let spread=acos(min(1,max(-1,level/max(1e-12,rr))))
                let left=rr*sin(max(-halfPi,angle-spread)),right=rr*sin(min(halfPi,angle+spread))
                lo.append(point(left,v,ax,ay,radius));hi.append(point(right,v,ax,ay,radius))
            }
            return lo+hi.reversed()
        }
        // Multiple nested translucent contours of one colour should converge to the
        // intended absolute glaze, not multiply to white as contour resolution changes.
        func ramp(_ n:Int,_ low:Double,_ high:Double,_ maxAlpha:Double,_ ink:Int,
                  _ elevation:Double,_ ax:Double,_ ay:Double,_ radius:Double)throws {
            var previous=0.0
            for i in 0..<n {
                let t=(Double(i)+0.5)/Double(n),u=Double(i+1)/Double(n)
                let alpha=maxAlpha*r.strength*(u*u*(3-2*u))
                try fill(cap(low+(high-low)*t,elevation,ax,ay,radius),ink,(alpha-previous)/(1-previous))
                previous=alpha
            }
        }
        switch r.kind {
        case .formWash,.celPlanes:
            let wash=r.kind == .formWash
            let corners=[P(x,y),P(x+w,y),P(x+w,y+h),P(x,y+h)]
            try fill(corners,0,(wash ? 0.49:0.53)*r.strength)
            let n=wash ? 9+Int((soft*6).rounded()):3
            // Opposite, low-angle bounce is quieter and more grazing than the principal key.
            try ramp(wash ? 5:2,0.30,0.96,0.35,1,0.35,-kx,-ky,1.16)
            let spread=wash ? (0.23+0.64*soft):(0.13+0.43*soft)
            try ramp(n,0.5-0.49*spread,0.5+0.49*spread,wash ? 0.80:0.76,2,0.57,kx,ky,sqrt(2))
            // Smaller reflected specular core on the lit shoulder of the projected dome.
            try ramp(wash ? 4:1,0.91-0.10*soft,0.985,0.23,2,0.77,kx,ky,1.0)
        case .edgeSheen:
            // Analytic shrinking/tapering crescent around an artist-fitted elliptical edge.
            // A brighter, tighter ribbon rides a broad bounce glaze, not a graphic outline.
            func ribbon(_ center:Double,_ width:Double,_ arc:Double,_ phase:Double)->[P] {
                var outer=[P](),inner=[P]()
                for i in 0...32 {
                    let t=Double(i)/16-1,a=t*arc+phase,weight=pow(max(0,cos(t*Double.pi/2)),1.45)
                    let ru=center+0.5*width*weight,rl=center-0.5*width*weight
                    outer.append(point(ru*cos(a),ru*sin(a),kx,ky,1))
                    inner.append(point(rl*cos(a),rl*sin(a),kx,ky,1))
                }
                return outer+inner.reversed()
            }
            try fill(ribbon(0.795,0.25+0.10*soft,1.18,0.02),0,0.15*r.strength)
            try fill(ribbon(0.819,0.18+0.07*soft,1.11,0.015),1,0.40*r.strength)
            var previous=0.0
            for i in 0..<6 {
                let t=Double(i)/5,alpha=(0.14+0.72*t)*r.strength
                try fill(ribbon(0.841+0.013*t,(0.105+0.075*soft)*(1-0.82*t),1.0-0.48*t,0.02+0.035*t),2,(alpha-previous)/(1-previous))
                previous=alpha
            }
        }
        guard !pieces.isEmpty else{throw Issue("Projected light has no editable coverage in its region.")}
        return pieces.joined()
    }
}
