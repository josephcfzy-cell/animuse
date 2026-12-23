import Foundation

/// Locally expands *an artist's* two cubic boundaries, not a face library. The same geometry
/// supports asymmetric, squinting, tilted or foreshortened features. No face/pose inference.
enum NativeFacialDetails {
    enum Kind:String,Codable {case eyePlanes,lipPlanes}
    struct Issue:LocalizedError {let reason:String;init(_ reason:String){self.reason=reason};var errorDescription:String?{reason}}
    struct Key:CodingKey {let stringValue:String;init?(stringValue:String){self.stringValue=stringValue};var intValue:Int?{nil};init?(intValue:Int){return nil}}
    struct Recipe:Codable,Equatable {
        let id,target:String,kind:Kind,guide:[[Double]],palette:[String],inkWidth:Double,light:[Double],iris:[Double]?,parting:[Double]?
        enum CodingKeys:String,CodingKey {case id,target,kind,guide,palette,inkWidth,light,iris,parting}
        init(from decoder:Decoder)throws {
            let all=try decoder.container(keyedBy:Key.self), c=try decoder.container(keyedBy:CodingKeys.self)
            kind=try c.decode(Kind.self,forKey:.kind)
            let keys:Set<String>=["id","target","kind","guide","palette","inkWidth","light",kind == .eyePlanes ? "iris":"parting"]
            guard Set(all.allKeys.map(\.stringValue))==keys else {throw Issue("未知、缺失或混用眼/唇参数。")}
            func array<T:Decodable>(_ field:CodingKeys,_ count:Int,_ t:T.Type)throws->[T] {
                var box=try c.nestedUnkeyedContainer(forKey:field),a=[T]()
                guard box.count.map({$0==count}) ?? true else {throw Issue("面部参数的数组长度不正确。")}
                for _ in 0..<count {guard !box.isAtEnd else {throw Issue("面部参数缺值。")};a.append(try box.decode(t))}
                guard box.isAtEnd else {throw Issue("面部参数超出上限。")};return a
            }
            id=try c.decode(String.self,forKey:.id);target=try c.decode(String.self,forKey:.target)
            inkWidth=try c.decode(Double.self,forKey:.inkWidth);light=try array(.light,2,Double.self)
            palette=try array(.palette,5,String.self)
            var box=try c.nestedUnkeyedContainer(forKey:.guide),g=[[Double]]()
            guard box.count.map({$0==6}) ?? true else {throw Issue("眼唇共用六个轮廓控制点。")}
            for _ in 0..<6 {
                var pt=try box.nestedUnkeyedContainer()
                g.append([try pt.decode(Double.self),try pt.decode(Double.self)])
                guard pt.isAtEnd else {throw Issue("每个眼唇控制点只有 x、y。")}
            }
            guard box.isAtEnd else {throw Issue("眼唇轮廓只接受六个控制点。")}
            guide=g
            iris=kind == .eyePlanes ? try array(.iris,4,Double.self):nil
            parting=kind == .lipPlanes ? try array(.parting,3,Double.self):nil
        }
    }
    static let instructions="""
    facialDetails: optional array of compact NATIVE eyePlanes or lipPlanes recipes. One per visible feature, not a face template or an automatic symmetry/mirror. Each targets the actual authored opaque face/facial surface in this group; DON'T also bind via surfaceBindings. Software fits ink, colour, iris/crease and glints to YOUR six canvas control points; no outside drawing/scripts. For each near/far feature choose its own pose, asymmetry and foreshortening. Give a 3/4 head a narrower far eye; a hidden eye is omitted. Stack face, features, then foreground locks/glasses. Same light direction across a face.
    Example eye: {"id":"gaze-near","kind":"eyePlanes","target":"face","guide":[[225,300],[241,280],[269,278],[288,295],[273,310],[242,314]],"palette":["#312F45","#D8DFDC","#617C75","#899598","#FFEDBF"],"inkWidth":2.1,"light":[-0.8,-0.6],"iris":[0.55,0.52,0.21,0.42]}. Guide=[LEFT corner, 2 upper cubic controls left→right, RIGHT corner, 2 lower cubic controls right→left]. From left toward right projected control x must be ordered, control points on opposite sides of the corner chord, upper above/lower below; chord >=8 px, within 66 degrees of horizontal. InkWidth in pixels .35..16 and <=15% chord. Light is the toward-key canvas direction (components -1..1, length >=0.1). Eye palette=[lash/pupil,sclera,iris mid,cast shadow,glint]. iris=[horizontal fraction .05..95, depth between upper/lower at that x .05..95, globe radius .06..45 of chord, pupil/iris radius .12..75]. The native iris is actually cut by the specified lids. No second eye is guessed.
    Example lip: {"id":"mouth-turn","kind":"lipPlanes","target":"face","guide":[[231,371],[245,364],[260,361],[273,368],[263,384],[243,384]],"palette":["#532F3E","#AF6571","#C78181","#76464F","#F1AEA0"],"inkWidth":1.2,"light":[-0.8,-0.6],"parting":[0.48,0.52,0.12]}. Same six controls but for lip silhouette. Palette=[contact ink,upper lip,lower lip,turn shadow,shine]. parting=[seam fraction near left, seam fraction near right, open gap fraction]; fractions .15..85 and gap 0..0.45. Mix facialDetails with continuousForm on the forehead/cheek as needed; eyePlanes/lipPlanes don't infer nostrils, ears, or a whole face. Omit facialDetails in retake to keep the old set; [] clears it. Eligible IDs and budgets follow surfaceLights.
    """
    private struct P {let x,y:Double;init(_ x:Double,_ y:Double){self.x=x;self.y=y}}
    private static func number(_ x:Double)->String {
        let i=Int((x*100).rounded()),m=abs(i),f=m%100
        return (i<0 ? "-":"")+String(m/100)+(f==0 ? "" : (f%10==0 ? "."+String(f/10):String(format:".%02d",f)))
    }
    static func expand(_ r:Recipe,canvasWidth:Int,canvasHeight:Int,record:((String,String,Double)->Void)?=nil)throws->String {
        let fail=Issue("眼/唇轮廓或色阶参数无效：请按提示指定左右角、上/下弧与允许的宽度。")
        func validID(_ s:String)->Bool {let b=s.utf8;return (1...40).contains(b.count) && b.first.map{(97...122).contains($0)}==true && b.allSatisfy{(97...122).contains($0)||(48...57).contains($0)||$0==45}}
        guard validID(r.id), validID(r.target),r.id != r.target,r.guide.count==6,
              (16...16384).contains(canvasWidth),(16...16384).contains(canvasHeight),
              r.guide.allSatisfy({$0.count==2 && $0[0].isFinite && $0[1].isFinite && (0...Double(canvasWidth)).contains($0[0]) && (0...Double(canvasHeight)).contains($0[1])}),
              r.inkWidth.isFinite,(0.35...16).contains(r.inkWidth),r.light.count==2,r.light.allSatisfy({$0.isFinite && (-1...1).contains($0)}),
              hypot(r.light[0],r.light[1])>=0.1,r.palette.count==5,r.palette.allSatisfy({color in let z=color.utf8;return z.count==7 && z.first==35 && z.dropFirst().allSatisfy{(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)}}) else {throw fail}
        let p=r.guide.map{P($0[0],$0[1])},a=p[0],b=p[3],dx=b.x-a.x,dy=b.y-a.y,w=hypot(dx,dy)
        guard w>=8,dx>w*0.4,r.inkWidth<=0.15*w else {throw fail}
        let ux=dx/w,uy=dy/w,iw=r.inkWidth/w,mag=hypot(r.light[0],r.light[1])
        let lx=(r.light[0]*ux+r.light[1]*uy)/mag,ly=(-r.light[0]*uy+r.light[1]*ux)/mag
        let q=p.map{P((($0.x-a.x)*ux+($0.y-a.y)*uy)/w,(-($0.x-a.x)*uy+($0.y-a.y)*ux)/w)}
        let u1=q[1],u2=q[2],l1=q[5],l2=q[4]
        guard [u1,u2,l1,l2].allSatisfy({(0.005...0.995).contains($0.x) && abs($0.y)<1}),
              u1.x<=u2.x,l1.x<=l2.x,u1.y < 0,u2.y < 0,l1.y > 0,l2.y > 0,
              (l1.y+l2.y-u1.y-u2.y)*w>=2.2 else {throw fail}
        func cubic(_ t:Double,_ p1:Double,_ p2:Double,_ end:Double)->Double {
            let s=1-t;return 3*s*s*t*p1+3*s*t*t*p2+t*t*t*end
        }
        func ordinate(_ x:Double,_ c1:P,_ c2:P)->Double {
            if x<=0 || x>=1 {return 0};var lo=0.0,hi=1.0
            for _ in 0..<19 {let mid=(lo+hi)/2;if cubic(mid,c1.x,c2.x,1)<x {lo=mid}else{hi=mid}}
            return cubic((lo+hi)/2,c1.y,c2.y,0)
        }
        func bounds(_ x:Double)->(Double,Double) {(ordinate(x,u1,u2),ordinate(x,l1,l2))}
        func world(_ u:Double,_ v:Double)->P {P(a.x+w*(ux*u-uy*v),a.y+w*(uy*u+ux*v))}
        func coords(_ v:P)->String {number(v.x)+" "+number(v.y)}
        var marks=[String](),total=0
        func emit(_ d:String,_ i:Int,_ alpha:Double)throws {
            let elem="<path d=\""+d+"\" fill=\""+r.palette[i]+"\" fill-opacity=\""+number(alpha)+"\"/>"
            total+=elem.utf8.count;guard total<=42*1024,marks.count<24 else {throw fail};marks.append(elem);record?(d,r.palette[i],(alpha*100).rounded()/100)
        }
        // The outer silhouette retains the author's literal cubic controls; secondary planes use
        // bounded slices fitted to the same two cubics, never arc/box intersections outside them.
        try emit("M"+coords(a)+"C"+coords(p[1])+" "+coords(p[2])+" "+coords(b)+"C"+coords(p[4])+" "+coords(p[5])+" "+coords(a)+"Z",r.kind == .eyePlanes ? 1:2,1)
        /// A positive vertical section in chord space. Separate components rather than linking
        /// disconnected samples, including when a moving iris grazes an eyelid.
        func slices(_ x0:Double,_ x1:Double,_ color:Int,_ alpha:Double,_ field:(Double,Double,Double)->(Double,Double)?)throws {
            let first=max(0,x0),last=min(1,x1);guard last>first else {return}
            var upper=[P](),lower=[P]()
            func flush()throws {
                if upper.count>=2 {
                    let pts=upper+lower.reversed()
                    let uniq=Set(pts.map{coords($0)})
                    if uniq.count>=3 {
                        let d="M"+pts.map(coords).joined(separator:"L")+"Z";try emit(d,color,alpha)
                    }
                }
                upper.removeAll(keepingCapacity:true);lower.removeAll(keepingCapacity:true)
            }
            for index in 0...44 {
                let u=Double(index)/44,x=first+(last-first)*0.5*(1-cos(Double.pi*u)),(top,bot)=bounds(x)
                guard let span=field(x,top,bot) else {try flush();continue}
                guard span.1 >= span.0 else {try flush();continue}
                let pt=world(x,span.0),pb=world(x,span.1)
                guard [pt,pb].allSatisfy({$0.x >= -0.001 && $0.y >= -0.001 && $0.x <= Double(canvasWidth)+0.001 && $0.y<=Double(canvasHeight)+0.001}) else {throw Issue("眼唇墨线超出画布，请缩小线宽或移入画布。")}
                upper.append(pt);lower.append(pb)
            }
            try flush()
        }
        if r.kind == .eyePlanes {
            guard let ir=r.iris,r.parting==nil,ir.count==4,ir.allSatisfy(\.isFinite),(0.05...0.95).contains(ir[0]),(0.05...0.95).contains(ir[1]),(0.06...0.45).contains(ir[2]),(0.12...0.75).contains(ir[3]) else {throw fail}
            let x=ir[0],(t,d)=bounds(x),y=t+(d-t)*ir[1],rr=ir[2]
            func disk(_ x:Double,_ y:Double,_ rad:Double,_ color:Int,_ alpha:Double)throws {
                try slices(x-rad,x+rad,color,alpha) {v,up,down in
                    let dy=sqrt(max(0,rad*rad-(v-x)*(v-x)))
                    return (max(up,y-dy),min(down,y+dy))
                }
            }
            try disk(x,y,rr,0,1) // limbal edge
            try disk(x,y,rr*0.88,2,1)
            // A narrow return of reflected light on the side opposite the key. The crescent
            // follows the globe, and its sections are still cut against the eyelids.
            try slices(x-rr*0.81,x+rr*0.81,4,0.35){v,up,down in
                let h=sqrt(max(0,rr*rr*0.81*0.81-(v-x)*(v-x))),s=(v-x)/rr
                let taper=max(0,1-pow((s+0.16*lx)/0.84,2));guard taper>0 else{return nil}
                if ly<=0 {return (max(up,y+h-rr*0.17*taper),min(down,y+h))}
                return (max(up,y-h),min(down,y-h+rr*0.17*taper))
            }
            try disk(x,y,rr*ir[3],0,1)
            // Actual top-lid cast overlaps the iris, not only the sclera.
            try slices(0,1,3,0.49){v,up,down in (up,up+min((down-up)*0.40,iw*(1.0+1.8*sin(.pi*v))+(down-up)*0.08))}
            try disk(x+lx*rr*0.36,y+ly*rr*0.36,rr*0.15,4,0.99)
            try disk(x-lx*rr*0.42,y-ly*rr*0.42,rr*0.07,4,0.74)
            try slices(0,1,0,1){v,up,_ in let width=iw*pow(max(0,sin(.pi*v)),0.60)*(0.75+0.65*v);return (up-width*0.66,up+width*0.34)}
            try slices(0.10,0.98,0,0.75){v,_,down in let width=iw*0.44*sin(.pi*(v-0.1)/0.88);return (down-width*0.55,down+width*0.45)}
            try slices(0.15,0.85,3,0.53){v,up,down in let z=sin(.pi*(v-0.15)/0.7),center=up-iw*1.0-(down-up)*0.16;return (center-iw*0.20*z,center+iw*0.20*z)}
        } else {
            guard let part=r.parting,r.iris==nil,part.count==3,part.allSatisfy(\.isFinite),(0.15...0.85).contains(part[0]),(0.15...0.85).contains(part[1]),(0...0.45).contains(part[2]) else {throw fail}
            func seam(_ x:Double,_ up:Double,_ down:Double)->(Double,Double) {
                let mix=x*x*(3-2*x),h=down-up,fac=part[0]+mix*(part[1]-part[0])
                let z=up+h*fac,gap=min(z-up,down-z)*part[2]*sin(.pi*x)
                return (z-gap,z+gap)
            }
            try slices(0,1,1,1){v,up,down in (up,seam(v,up,down).0)}
            try slices(0,1,3,0.47){v,up,down in let s=seam(v,up,down).0;return (s-(s-up)*(0.15+0.16*(0.5-lx*(v-0.5))),s)}
            try slices(0,1,0,0.96){v,up,down in let s=seam(v,up,down),k=iw*0.38*sin(.pi*v);return (max(up,s.0-k),min(down,s.1+k))}
            try slices(0.08,0.94,3,0.36){v,up,down in let bot=seam(v,up,down).1,z=sin(.pi*(v-0.08)/0.86);return (down-(down-bot)*0.22*z,down)}
            let focus=0.5+0.19*lx,span=0.25,first=focus-span
            try slices(first,focus+span,4,0.68){v,up,down in let s=seam(v,up,down).1,z=sin(.pi*(v-first)/(2*span)),h=down-s,center=s+h*(0.44+0.08*ly);return (center-h*0.14*z,center+h*0.06*z)}
        }
        return marks.joined()
    }
}
