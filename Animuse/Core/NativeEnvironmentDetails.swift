import Foundation

/// Local art direction, not a scene generator. A model places a small, bounded material
/// field and supplies three inks. The software constructs independently editable native
/// silhouettes through the ordinary strict SVG importer. There are no external resources.
enum NativeEnvironmentDetails {
    enum Kind:String,Codable,Equatable { case reflectionRuns, woodGrain, rainVeil }
    struct Recipe:Codable,Equatable {
        let id:String,kind:Kind,quad:[[Double]],guide:[Double],palette:[String],count:Int,seed:Int,spread:Double,strength:Double
        enum CodingKeys:String,CodingKey,CaseIterable {case id,kind,quad,guide,palette,count,seed,spread,strength}
        struct Key:CodingKey {let stringValue:String;var intValue:Int?{nil};init?(intValue:Int){return nil};init?(stringValue:String){self.stringValue=stringValue}}
        init(id:String,kind:Kind,quad:[[Double]],guide:[Double],palette:[String],count:Int,seed:Int,spread:Double,strength:Double) {
            self.id=id;self.kind=kind;self.quad=quad;self.guide=guide;self.palette=palette;self.count=count;self.seed=seed;self.spread=spread;self.strength=strength
        }
        init(from decoder:Decoder)throws {
            let any=try decoder.container(keyedBy:Key.self)
            guard Set(any.allKeys.map(\.stringValue))==Set(CodingKeys.allCases.map(\.rawValue)) else {throw Issue("Unknown or missing environment recipe field.")}
            let c=try decoder.container(keyedBy:CodingKeys.self)
            // Check unkeyed lengths before decoding/allocating the input. Streaming
            // decoders without a count are read at most limit+1 (JSONDecoder has count).
            func bounded<T:Decodable>(_ buffer:inout UnkeyedDecodingContainer,_ type:T.Type,_ min:Int,_ max:Int)throws->[T] {
                if let n=buffer.count, !(min...max).contains(n) {throw Issue("Environment array size outside budget.")}
                var result=[T]()
                while !buffer.isAtEnd {
                    guard result.count<max else {throw Issue("Environment array size outside budget.")}
                    result.append(try buffer.decode(T.self))
                }
                guard result.count>=min else {throw Issue("Incomplete environment recipe array.")};return result
            }
            var rows=try c.nestedUnkeyedContainer(forKey:.quad),guideValues=try c.nestedUnkeyedContainer(forKey:.guide),inks=try c.nestedUnkeyedContainer(forKey:.palette)
            if let n=rows.count,n != 4 {throw Issue("Expected four material corners.")}
            var quad=[[Double]]()
            while !rows.isAtEnd {
                guard quad.count<4 else {throw Issue("Too many material corners.")}
                var xy=try rows.nestedUnkeyedContainer();quad.append(try bounded(&xy,Double.self,2,2))
            }
            guard quad.count==4 else {throw Issue("Missing material corners.")}
            let palette=try bounded(&inks,String.self,3,3),id=try c.decode(String.self,forKey:.id)
            guard !id.isEmpty,id.utf8.count<=40,palette.allSatisfy({$0.utf8.count==7}) else {throw Issue("Invalid environment ID or colour length.")}
            self.init(id:id,kind:try c.decode(Kind.self,forKey:.kind),
                      quad:quad,guide:try bounded(&guideValues,Double.self,2,6),
                      palette:palette,count:try c.decode(Int.self,forKey:.count),
                      seed:try c.decode(Int.self,forKey:.seed),spread:try c.decode(Double.self,forKey:.spread),strength:try c.decode(Double.self,forKey:.strength))
        }
    }
    struct Issue:LocalizedError {let message:String;init(_ s:String){message=s};var errorDescription:String?{message}}
    static let instructions="""
    Optional bounded native environment detail, NOT stock scene art. Draw the solid/object/background yourself; the recipe adds only local editable paint. Exact JSON example:
    {"id":"ferry-water","kind":"reflectionRuns","quad":[[200,420],[700,420],[860,800],[80,800]],"guide":[0.50,0.46,0.55],"palette":["#284B59","#D08A56","#F6DDA0"],"count":28,"seed":17,"spread":0.55,"strength":0.8}
    All fields required. kind: reflectionRuns (broken light pools grow into foreground), woodGrain (long turned fibres and knot), rainVeil (tapered strokes with depth). Four in-canvas screen-coordinate points in clockwise painter order [far-left,far-right,near-right,near-left], strictly convex; edge >=8px, area >=128px². guide = 2–6 normalized transverse positions [0,1] along far→near rows (light spine/wood fibre direction/rain band); choose a tilted or narrowing quad for oblique planes or directional rain. palette = three #RRGGBB inks [shadow,body,highlight]. count 4–64; seed 0–1000000000; spread .05–1 controls transverse footprint; strength .05–1 controls opacity. id starts a lowercase letter; then lowercase letters, digits or hyphens, at most 40 characters. Do not put a full painting, geometry arrays, code or standalone SVG in this field.
    """
    // 53-bit deterministic uniform variates. The key only changes micro-placement;
    // shape, perspective, light path, palette and material belong to the model.
    private struct Stream {
        var state:UInt64
        mutating func next()->Double {
            state &+= 0x9e3779b97f4a7c15
            var z=state;z=(z^(z>>30)) &* 0xbf58476d1ce4e5b9;z=(z^(z>>27)) &* 0x94d049bb133111eb
            return Double((z^(z>>31))>>11) * (1.0/9007199254740992.0)
        }
    }
    static func expand(_ recipe:Recipe,canvasWidth:Int,canvasHeight:Int)throws->String {
        let r=recipe,q=r.quad
        let id=Array(r.id.utf8)
        guard (1...40).contains(id.count),let f=id.first,(97...122).contains(f),id.allSatisfy({(97...122).contains($0)||(48...57).contains($0)||$0==45}),
              (16...8192).contains(canvasWidth),(16...8192).contains(canvasHeight),
              (4...64).contains(r.count),(0...1_000_000_000).contains(r.seed),
              r.spread.isFinite,(0.05...1).contains(r.spread),r.strength.isFinite,(0.05...1).contains(r.strength),
              (2...6).contains(r.guide.count),r.guide.allSatisfy({$0.isFinite && (0...1).contains($0)}),q.count==4,
              q.allSatisfy({$0.count==2 && $0[0].isFinite && $0[1].isFinite && (0...Double(canvasWidth)).contains($0[0]) && (0...Double(canvasHeight)).contains($0[1])}),
              r.palette.count==3,r.palette.allSatisfy({let b=Array($0.utf8);return b.count==7 && b[0]==35 && b.dropFirst().allSatisfy({(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)})})
              else {throw Issue("Invalid environment recipe ID, palette, canvas, count, seed, guide, quad or intensity.")}
        var area=0.0
        for i in 0..<4 {
            let a=q[i],b=q[(i+1)%4],c=q[(i+2)%4],dx=b[0]-a[0],dy=b[1]-a[1]
            guard dx*dx+dy*dy>=64,dx*(c[1]-b[1])-dy*(c[0]-b[0])>0.01 else {throw Issue("Expected a clockwise strictly convex quad with edges >=8px.")}
            area+=a[0]*b[1]-a[1]*b[0]
        }
        guard area>=256 else {throw Issue("Material field smaller than 128px².")}
        func clamp(_ x:Double)->Double {min(1,max(0,x))}
        // Explicit integer quantisation; lexical output does not depend on a locale.
        func decimal(_ x:Double,_ scale:Int)->String {
            let n=Int((x*Double(scale)).rounded()),whole=n/scale,rem=n%scale
            if rem==0 {return String(whole)}
            let digits=scale==1000 ? 3:2
            var tail=String(rem)
            tail=String(repeating:"0",count:digits-tail.count)+tail
            while tail.last=="0" {tail.removeLast()}
            return String(whole)+"."+tail
        }
        // Bilinear image of the unit square lies in a convex quad. Every absolute
        // path endpoint AND Bézier handle goes through this mapper; the convex hull
        // rule therefore bounds the *entire* geometric fill without baking a mask.
        func p(_ u0:Double,_ v0:Double)->String {
            let u=clamp(u0),v=clamp(v0);let w0=(1-u)*(1-v),w1=u*(1-v),w2=u*v,w3=(1-u)*v
            return decimal(q[0][0]*w0+q[1][0]*w1+q[2][0]*w2+q[3][0]*w3,100)+" "+decimal(q[0][1]*w0+q[1][1]*w1+q[2][1]*w2+q[3][1]*w3,100)
        }
        func spine(_ v:Double)->Double {
            let x=clamp(v)*Double(r.guide.count-1),i=min(r.guide.count-2,Int(x)),u=x-Double(i)
            return (1-u)*r.guide[i]+u*r.guide[i+1]
        }
        var rng=Stream(state:UInt64(r.seed)),pieces=[String](),bytes=0
        func fill(_ path:String,_ ink:Int,_ alpha:Double)throws {
            let s="<path d=\""+path+"\" fill=\""+r.palette[ink]+"\" fill-opacity=\""+decimal(min(1,max(0.001,alpha*r.strength)),1000)+"\"/>"
            bytes+=s.utf8.count;guard bytes<=48*1024,pieces.count<200 else {throw Issue("Environment detail exceeds its local paint budget.")}
            pieces.append(s)
        }
        let n=Double(r.count),s=r.spread
        switch r.kind {
        case .reflectionRuns:
            // Horizontal broken wavelets: the far water compresses, the near water opens.
            // The narrow high-value fragment lives on a *single edge* of a warm/cold pool.
            for i in 0..<r.count {
                let row=(Double(i)+0.12+0.74*rng.next())/n
                let v=0.025+0.95*row*row
                let jitter=(rng.next()+rng.next()-1)*s*(0.16+0.45*v)
                let c=min(0.98,max(0.02,spine(v)+jitter)), len=(0.012+0.14*v)*(0.44+0.95*rng.next())*(0.5+0.5*s)
                let left=max(0.002,c-len*(0.55+0.44*rng.next())),right=min(0.998,c+len*(0.60+0.6*rng.next()))
                let band=max(0.0012,min(0.021,(0.16+0.90*v)/n))*(0.60+0.8*rng.next())
                let split=left+(right-left)*(0.38+0.23*rng.next()),gap=(right-left)*(0.04+0.15*rng.next())
                // Do not bridge every broken glint with a continuous ribbon.
                let a="M"+p(left,v)+"Q"+p((left+split)/2,v-band*0.5)+" "+p(split,v-band*0.2)+"L"+p(split-gap,v+band*0.65)+" "+p(left+(split-left)*0.3,v+band)+"Z"
                let middle=abs(jitter)<s*(0.075+0.13*v)
                try fill(a,middle ? 1:0,0.50+0.42*rng.next())
                let b="M"+p(split+gap,v+band*0.12)+"L"+p(right,v-band*0.28)+" "+p(right-(right-split)*0.21,v+band*0.38)+" "+p(split+gap*1.65,v+band*0.64)+"Z"
                try fill(b,middle ? 2:1,0.38+0.53*rng.next())
            }
        case .woodGrain:
            // Long fibres bend around a designated knot rather than being isotropic noise.
            let kv=0.36+0.23*rng.next(),ku=spine(kv),kr=0.05+0.08*s,kd=0.10+0.06*rng.next()
            for i in 0..<r.count {
                let shift=((Double(i)+rng.next())/n-0.5)*s
                let v0=0.02+0.47*rng.next(),v1=min(0.987,v0+0.22+0.71*rng.next())
                let a=0.002+0.0032*rng.next(),phase=rng.next()-0.5
                func strand(_ v:Double)->Double {
                    let d=(v-kv)/kd,weight=max(0,1-d*d)
                    let side=shift>=0 ? 1.0 : -1.0
                    let turn=side*kr*weight*max(0,1-abs(shift)/(kr*2.5))
                    return min(0.993,max(0.007,spine(v)+shift+turn+phase*0.025*(v-v0)))
                }
                let m=(v0+v1)/2,h0=(v0+m)/2,h1=(m+v1)/2
                let d="M"+p(strand(v0),v0)+"Q"+p(strand(h0)-a,h0)+" "+p(strand(m)-a,m)+"Q"+p(strand(h1)-a*0.5,h1)+" "+p(strand(v1),v1)+"Q"+p(strand(h1)+a,h1)+" "+p(strand(m)+a*0.48,m)+"Q"+p(strand(h0)+a*0.4,h0)+" "+p(strand(v0),v0)+"Z"
                try fill(d,i%5==1 ? 2:(i%4==0 ? 1:0),0.35+0.48*rng.next())
            }
            for (size,ink,opacity) in [(1.0,0,0.78),(0.72,1,0.92),(0.42,0,0.86),(0.16,2,0.67)] {
                let a=kr*size,b=kd*size
                let d="M"+p(ku,kv-b)+"Q"+p(ku+a*1.42,kv-b*0.09)+" "+p(ku+a*0.23,kv+b)+"Q"+p(ku-a*1.35,kv+b*0.13)+" "+p(ku,kv-b)+"Z"
                try fill(d,ink,opacity)
            }
        case .rainVeil:
            // Short, diffuse backplane streaks and longer sharper near drops. Direction
            // follows the placed quad AND its guide, rather than always raining screen-down.
            for i in 0..<r.count {
                let t=(Double(i)+0.12+0.7*rng.next())/n,near=0.18+0.82*rng.next()
                let v0=t*(1-0.15*near),v1=min(0.996,v0+0.016+0.117*near*near)
                let offset=(rng.next()+rng.next()-1)*0.72*s
                let a=min(0.994,max(0.006,spine(v0)+offset)),b=min(0.994,max(0.006,spine(v1)+offset-0.019*(v1-v0)))
                let vm=v0+0.64*(v1-v0),width=0.00065+0.0027*near*near
                let mid=a*0.36+b*0.64
                let d="M"+p(a,v0)+"Q"+p(mid-width,vm)+" "+p(b,v1)+"Q"+p(mid+width,vm)+" "+p(a,v0)+"Z"
                try fill(d,near>0.76 ? 2:(near>0.43 ? 1:0),0.23+near*0.69)
            }
        }
        return pieces.joined()
    }
}
