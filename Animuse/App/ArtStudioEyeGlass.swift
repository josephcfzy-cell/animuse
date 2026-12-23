import Foundation

extension ArtStudio {
    struct OpticalPaint:Decodable {
        struct Iris:Decodable {
            let crown:[Double],root:[Double],collar:Double,inner:String,depth:Int
            var tear:[Int]?=nil // start/end (% left-to-right lid), thickness (% eye height)
        }
        let left:Iris?,right:Iris?
        var window:[[Double]]?=nil // shared convex emitter polygon, not prepainted glints
        var size:Int?=nil,density:Int?=nil
        var alae:[HeadDrawing.Pen]?=nil,lip:[Int]?=nil // lip palette anchor, amount, crest height %
        func side(_ role:String)->Iris? {role=="leftEye" ? left:right}
        static let contract="""
        For head.optics only, return extra "glass":{"left":Iris,"right":Iris,"window":[[-72,-35],[70,-50],[56,42],[-48,55]],"size":21,"density":74,"alae":[Pen],"lip":[paletteIndex,amount,crestY]}. Include Iris ONLY for planned open sides. Iris={"crown":[.71,.83,.68,.87,.72],"root":[.83,.70,.90,.71,.85],"collar":.80,"inner":"#496C77","depth":45,"tear":[16,75,6]}. Five independently drawn contour heights per half (0.62…0.98), collarette radius 0.67…0.94 of iris, depth 15…80. Use original eye colours as the actual sclera/limbus/pupil/line pigments. Choose an individual collarette and hue, not identical stickers. If that eye has a tear meniscus, author its partial interval and width: [start,end,thickness] 2…98%, span 12…75%, thickness 3…12% of eye height. Otherwise omit tear. If any catch is planned supply one ORIGINAL strictly convex 3–8 corner emitter polygon (coords -100…100 relative to its own centre; must surround origin), size 10…38% of iris radius, density 25…95%; never paint separate or mirrored lights on the eyes. Omit emitter fields when catches are not planned. Lighting and exact clipping are native operations; a hidden reflection may disappear. Supply exactly wings optional alar accents as short open variable-pressure Pen curves, same local nose square, not a second nose. When lipTone is true supply lip=[palette index,15…65 colour strength,25…78 crest height] on your existing lip fill, not a replacement mouth. For eyeStyle=asDrawn omit glass altogether.
        """
        func check(_ h:HeadChart,_ plan:Plan)throws {
            guard let d=h.optics,(d.left==nil)==(left==nil),(d.right==nil)==(right==nil),
                  (alae ?? []).count==(d.wings ?? 0),(lip != nil)==(d.lipTone==true) else {throw Problem("五官精绘的部位与计划不匹配。")}
            if let lip {guard lip.count==3,plan.palette.indices.contains(lip[0]),(15...65).contains(lip[1]),(25...78).contains(lip[2]) else {throw Problem("唇部原色或色阶无效。")}}
            for (role,s) in [("leftEye",left),("rightEye",right)] {
                guard let s else {continue}
                guard s.crown.count==5,s.root.count==5,(s.crown+s.root).allSatisfy({(0.62...0.98).contains($0)}),
                      (0.67...0.94).contains(s.collar),HeadDrawing.rgb(s.inner),(15...80).contains(s.depth),(s.tear != nil)==(d.side(role)?.tear==true) else {throw Problem("虹膜内圈或下睑约定无效。")}
                if let t=s.tear {guard t.count==3,(2...98).contains(t[0]),(2...98).contains(t[1]),(12...75).contains(t[1]-t[0]),(3...12).contains(t[2]) else {throw Problem("泪线范围过大或无效。")}}
            }
            guard d.left?.catchlight==true || d.right?.catchlight==true else {
                guard window==nil,size==nil,density==nil else {throw Problem("不为无反光的眼睛追加亮点。")};return
            }
            guard let window,(3...8).contains(window.count),let size,(10...38).contains(size),let density,(25...95).contains(density),
                  window.allSatisfy({$0.count==2 && $0.allSatisfy({(-100...100).contains($0)})}) else {throw Problem("共用角膜光源形状无效。")}
            let ps=window.map{Vec2($0[0],$0[1])}
            func cross(_ a:Vec2,_ b:Vec2,_ c:Vec2)->Double {(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)}
            let sign=cross(ps[0],ps[1],ps[2])>0 ? 1.0 : -1.0
            for i in ps.indices {let j=(i+1)%ps.count
                guard cross(ps[i],ps[j],.zero)*sign>12,ps.indices.filter({$0 != i && $0 != j}).allSatisfy({cross(ps[i],ps[j],ps[$0])*sign>12}) else {throw Problem("光源需单一凸形，不接收自交或偏置的双重眼神光。")}
            }
        }
    }

    /// A finite target in the unrolled camera frame. Both pupil vectors terminate
    /// at this SAME point, rather than adding the same fraction of two different
    /// eyelid widths. Axis positions are derived from this actor's skull.
    struct EyeFixation {
        let origin:FaceVector,target:FaceVector,ray:FaceVector,dx:Double,dy:Double,globeScale:Double
        init(_ h:HeadChart,_ role:String) {
            let side=role=="leftEye" ? -1.0:1.0
            let half=Double(h.gap)/200,zt=h.hTurn,pt=h.vTurn
            let z = -side*half*sin(zt)
            origin=FaceVector(side*half*cos(zt),-z*sin(pt),z*cos(pt))
            let pan=max(-70,min(70,Double(h.yaw)*0.32+Double(h.gazeX)*0.52))*Double.pi/180
            let tilt=max(-58,min(58,-Double(h.pitch)*0.34+Double(h.gazeY)*0.46))*Double.pi/180
            let depth=Double(h.gazeDepth ?? 9)
            target=FaceVector(depth*tan(pan),depth*tan(tilt),depth)
            ray=FaceVector(target.x-origin.x,target.y-origin.y,target.z-origin.z).unit
            let w=Double(h.width)*Double(h.eyeWidth)/100
            globeScale=1/(1-origin.z/3.2) // mild camera size change, not lid compression
            dx=w*0.36*globeScale*ray.x;dy=w*0.36*globeScale*ray.y
        }
    }

    /// Every clipping operation uses the actual authored and acted cubic lids.
    /// Only visible material is serialized; no white dots or invisible dummy marks.
    struct OpticalEye {
        let h:HeadChart,role:String,rest:HeadDrawing.Eye,lid:HeadDrawing.Eye,paint:OpticalPaint.Iris
        let w:Double,hh:Double,gx:Double,gy:Double,rx:Double,ry:Double
        init(_ h:HeadChart,_ role:String,_ rest:HeadDrawing.Eye,_ paint:OpticalPaint.Iris)throws {
            guard rest.corners.count==2,rest.top.count==4,rest.bottom.count==4,rest.colors.count==4,rest.colors.allSatisfy(HeadDrawing.rgb),
                  (0.08...0.34).contains(rest.radius),(0.20...0.76).contains(rest.pupil),
                  rest.corners.allSatisfy({(18...82).contains($0)}),[rest.top,rest.bottom].allSatisfy({v in v.allSatisfy({(0...100).contains($0)}) && v[0]>3 && v[0]<=v[2] && v[2]<97}) else {throw Problem("缺少有效的眼球／睑缘原线。")}
            self.h=h;self.role=role;self.rest=rest;self.paint=paint
            lid=h.actedEye(rest,left:role=="leftEye")
            let (_,width,height)=h.axis(role);w=width;hh=height
            let x:Double
            if h.gazeRevision==1 {
                let fix=EyeFixation(h,role),base=Double(h.width)*Double(h.eyeWidth)/100
                // The eye's rest centre belongs to the original globe, not to the
                // cropped/acted opening at the displaced pupil x.
                x=50+100*fix.dx/width
                let mid=(Self.row(50,rest,upper:true)+Self.row(50,rest,upper:false))/2
                gx=x;gy=mid+100*fix.dy/height
                // Honour the iris-to-opening ratio the artist actually supplied,
                // without scaling the entire globe down to the far slit.
                let radius=(0.68*base+0.32*width)*rest.radius*fix.globeScale
                rx=100*radius*sqrt(max(0.16,1-fix.ray.x*fix.ray.x))/width
                ry=100*radius*sqrt(max(0.30,1-fix.ray.y*fix.ray.y))/height
            } else {
                x=50+Double(h.gazeX)*0.39
                let top=Self.row(x,rest,upper:true),bottom=Self.row(x,rest,upper:false)
                gx=x;gy=top+(bottom-top)*(0.5+Double(h.gazeY)*0.0045)
                let yaw=Double(h.yaw)*0.44+Double(h.gazeX)*0.36,pitch=Double(h.pitch)*0.38+Double(h.gazeY)*0.25
                rx=100*rest.radius*max(0.49,cos(yaw*Double.pi/180));ry=100*rest.radius*width/height*max(0.68,cos(pitch*Double.pi/180))
            }
            guard (3...97).contains(x),(Self.row(x,lid,upper:false)-Self.row(x,lid,upper:true))*height/100>=2.5 else {throw ArtStudio.Problem("当前睑裂太窄，不能把不可见的眼球画成睁眼。")}
        }
        static func row(_ x:Double,_ e:HeadDrawing.Eye,upper:Bool)->Double {
            let v=upper ? e.top:e.bottom
            func cubic(_ t:Double,_ a:Double,_ b:Double,_ c:Double,_ d:Double)->Double {let s=1-t;return s*s*s*a+3*s*s*t*b+3*s*t*t*c+t*t*t*d}
            var a=0.0,b=1.0
            for _ in 0..<18 {let t=(a+b)/2;if cubic(t,3,v[0],v[2],97)<x {a=t} else {b=t}}
            return cubic((a+b)/2,e.corners[0],v[1],v[3],e.corners[1])
        }
        /// Intersect x-monotone material with the aperture, never join separated
        /// pieces across an eyelid. Coordinates returned in native canvas pixels.
        func cut(_ minX:Double,_ maxX:Double,_ bounds:(Double)->(Double,Double)?)->[[Vec2]] {
            let a=max(3,minX),b=min(97,maxX);guard b>a else {return []}
            var paths=[[Vec2]](),up=[Vec2](),lo=[Vec2]()
            func flush(){if up.count>=3 {paths.append(up+lo.reversed())};up=[];lo=[]}
            for j in 0...64 {
                let x=a+(b-a)*(1-cos(Double.pi*Double(j)/64))/2
                guard let v=bounds(x) else {flush();continue}
                let top=max(v.0,Self.row(x,lid,upper:true)),bottom=min(v.1,Self.row(x,lid,upper:false))
                if bottom>=top {up.append(h.point(role,x,top));lo.append(h.point(role,x,bottom))} else {flush()}
            };flush();return paths
        }
        func iris(_ scale:Double,collar:Bool=false)->[[Vec2]] {
            func crest(_ array:[Double],_ t:Double)->Double {
                let v=min(4,max(0,t*4)),i=min(3,Int(v)),u=v-Double(i),s=u*u*(3-2*u)
                return array[i]+(array[i+1]-array[i])*s
            }
            return cut(gx-rx*scale,gx+rx*scale){x in
                let u=(x-gx)/(rx*scale),z=ry*scale*sqrt(max(0,1-u*u)),t=(u+1)/2
                return (gy-z*(collar ? crest(paint.crown,t):1),gy+z*(collar ? crest(paint.root,t):1))
            }
        }
        static func path(_ contours:[[Vec2]])->String {
            contours.filter{$0.count>=3}.map{"M "+$0.map(HeadDrawing.path).joined(separator:" L ")+" Z"}.joined(separator:" ")
        }
        func highlight(_ spec:OpticalPaint,_ lamp:EyeDesign.Lamp)->[[Vec2]] {
            guard h.optics?.side(role)?.catchlight==true,let shape=spec.window,let size=spec.size,lamp.key[2]>0 else {return []}
            let ray=FaceVector(Double(lamp.key[0]),Double(lamp.key[1]),Double(lamp.key[2])).unit
            let half=FaceVector(ray.x,ray.y,ray.z+1).unit,theta=Double(h.roll)*Double.pi/180,co=cos(theta),si=sin(theta)
            // Canvas-relative emitter, NOT mirrored in the far eye. The corneal
            // reflection moves less than a rotating iris when the actor looks aside.
            let rr=h.gazeRevision==1 ? rest.radius*(0.68*Double(h.width)*Double(h.eyeWidth)/100+0.32*w)*EyeFixation(h,role).globeScale : rest.radius*w,px=(half.x*co+half.y*si)*rr,py=(-half.x*si+half.y*co)*rr
            let cx=50+0.18*(gx-50)+px*100/w,cy=(rest.corners[0]+rest.corners[1])/2+py*100/hh
            let emitter=shape.map{v->Vec2 in let x=v[0]*rr*Double(size)/10000,y=v[1]*rr*Double(size)/10000
                return Vec2(cx+(x*co+y*si)*100/w,cy+(-x*si+y*co)*100/hh)}
            guard let a=emitter.map(\.x).min(),let b=emitter.map(\.x).max() else {return []}
            let pieces=cut(a,b){x in var ys=[Double]()
                for i in emitter.indices {let p=emitter[i],q=emitter[(i+1)%emitter.count]
                    if x>=min(p.x,q.x)-0.000001,x<=max(p.x,q.x)+0.000001,abs(q.x-p.x)>0.000001 {ys.append(p.y+(q.y-p.y)*(x-p.x)/(q.x-p.x))}
                };guard let u=ys.min(),let l=ys.max() else {return nil};return (u,l)
            }
            let area=pieces.reduce(0.0){sum,c in sum+abs(c.indices.reduce(0.0){v,i in let a=c[i],b=c[(i+1)%c.count];return v+a.x*b.y-a.y*b.x})/2}
            return area>=1.0 ? pieces:[] // no invisible placeholder for a subpixel glint
        }
        func water(_ t:[Int])->[[Vec2]] {
            let a=3+0.94*Double(t[0]),b=3+0.94*Double(t[1])
            return cut(a,b){x in let u=(x-a)/(b-a),l=Self.row(x,lid,upper:false)
                return (l-Double(t[2])*sin(.pi*u),l)}
        }
    }
}

extension ArtStudio.OpticalEye {
    func render(_ spec:ArtStudio.OpticalPaint,plan:ArtStudio.Plan,aperture:String,lash:String)throws->[NativeArtMaster.Mark] {
        guard let shot=h.optics?.shot(h) else {throw ArtStudio.Problem("缺少已锁定眼球光源。")}
        let daylight=plan.palette[shot.light],shadow=plan.palette[shot.shade],body=rest.colors[0],outer=rest.colors[1]
        let light=ArtStudio.FaceVector(Double(shot.key[0]),Double(shot.key[1]),Double(shot.key[2])).unit
        let k=Double(paint.depth)/100,ink=ArtStudio.FaceLight.pigment
        let sclera=cut(3,97){_ in (-500,500)},ring=iris(1),inner=iris(paint.collar,collar:true),pupil=iris(rest.pupil)
        guard !sclera.isEmpty,!ring.isEmpty,!inner.isEmpty,!pupil.isEmpty else {throw ArtStudio.Problem("本次睑缘没有承托可见的虹膜或瞳孔，不挪动视线造假。")}
        func color(_ path:String,_ base:String,_ ramp:NativeArtMaster.Ramp?=nil,opacity:Double=1)->NativeArtMaster.Mark {
            .init(path:path,fill:base,stroke:nil,width:nil,opacity:opacity,gradient:ramp,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
        }
        // A real physical anchor on the unoccluded globe. If it has been cut out
        // of the new box, continue the pigment slope instead of pinning a shine
        // onto the freshly cut edge. the emitter itself is always geometry-clipped.
        func arc(_ poly:[[Vec2]],_ center:Vec2,_ radius:Double,_ stops:[NativeArtMaster.Stop])->NativeArtMaster.Ramp {
            let pts=poly.flatMap{$0},xx=pts.map(\.x),yy=pts.map(\.y)
            let x=xx.min()!,y=yy.min()!,width=max(0.01,xx.max()!-x),height=max(0.01,yy.max()!-y)
            let u=(center.x-x)/width,v=(center.y-y)/height
            if (0...1).contains(u),(0...1).contains(v) {
                return .init(kind:"radial",from:[u,v],to:[u,v],radius:min(4,max(0.02,radius/max(width,height))),stops:stops)
            }
            let a=(center.x-x-width/2)*width,b=(center.y-y-height/2)*height,m=max(0.001,max(abs(a),abs(b))),dx=0.48*a/m,dy=0.48*b/m
            return .init(kind:"linear",from:[0.5+dx,0.5+dy],to:[0.5-dx,0.5-dy],radius:nil,stops:stops)
        }
        let scleraCenter=h.point(role,50,(rest.corners[0]+rest.corners[1])/2)
        let core=h.point(role,gx,gy),radius=h.gazeRevision==1 ? rest.radius*(0.68*Double(h.width)*Double(h.eyeWidth)/100+0.32*w)*ArtStudio.EyeFixation(h,role).globeScale : rest.radius*w
        let volume=arc(sclera,scleraCenter+Vec2(light.x*w*0.19,light.y*hh*0.22),w*0.60,[
            .init(at:0,color:try ink(body,daylight,k*0.38)),.init(at:0.41,color:body),
            .init(at:0.76,color:try ink(body,shadow,k*0.28)),.init(at:1,color:try ink(body,shadow,k*0.68))])
        let limbus=arc(ring,core,radius,[.init(at:0,color:outer),.init(at:0.75,color:outer),
            .init(at:0.88,color:try ink(outer,shadow,k*0.30)),.init(at:1,color:try ink(outer,shadow,k*0.86))])
        // Colour blooming on the opposite iris side is intentionally weaker than
        // the actual corneal reflection. It is a paint decision, not ray tracing.
        let bloom=arc(inner,core-Vec2(light.x*radius*0.36,light.y*radius*0.36),radius*0.92,[
            .init(at:0,color:try ink(paint.inner,daylight,k*0.52)),.init(at:0.44,color:paint.inner),
            .init(at:0.80,color:try ink(paint.inner,outer,0.48)),.init(at:1,color:outer)])
        var out=[color(aperture,body,volume),color(Self.path(ring),outer,limbus),color(Self.path(inner),paint.inner,bloom),color(Self.path(pupil),rest.colors[2])]
        if h.catchVisible(role) {
            let pieces=highlight(spec,shot)
            guard !pieces.isEmpty,let density=spec.density else {throw ArtStudio.Problem("原先可见的反光已不在这一睑缘内，不画悬空白点。")}
            out.append(color(Self.path(pieces),try ink(daylight,body,0.12),opacity:Double(density)/100))
        }
        if let t=paint.tear {
            let wet=water(t);guard !wet.isEmpty else {throw ArtStudio.Problem("下睑不再容纳泪线。")}
            out.append(color(Self.path(wet),try ink(body,daylight,0.72),opacity:0.48+k*0.32))
        }
        let strain=h.beat.map{Double((role=="leftEye" ? $0.left:$0.right).lid)/100} ?? 0
        out.append(ArtStudio.HeadDrawing.mark(lash,rest.colors[3],min(rest.weight*(1+0.14*strain),w*0.12),[[0.12],[0.58,1,0.88,0.1]]))
        return out
    }
}

extension ArtStudio.HeadDrawing {
    func resolvedGlass(_ h:ArtStudio.HeadChart,plan:ArtStudio.Plan)throws->ArtStudio.HeadChart {
        try h.check(plan)
        guard let design=h.optics else {guard glass==nil else {throw ArtStudio.Problem("原眼色模式不擅自增亮。")};return h}
        guard let glass,let lamp=design.shot(h) else {throw ArtStudio.Problem("没有本角色的光源／虹膜控制。")}
        try glass.check(h,plan)
        if h.opticalMask != nil {return h}
        var result=h,mask=0;result.gazeRevision=1
        for (role,side,bit) in [("leftEye",left,1),("rightEye",right,2)] {
            guard design.side(role)?.catchlight==true else {continue}
            guard let e=side?.open,let paint=glass.side(role) else {throw ArtStudio.Problem("遮住的眼睛不可要求角膜反光。")}
            let live=try ArtStudio.OpticalEye(result,role,e,paint)
            var neutral=result;neutral.beat=nil
            // Do not change mark indices across the stored two acting states.
            // If a highlight would disappear, omit that optional glint in both;
            // never move it into view or reserve a transparent placeholder.
            let other=try ArtStudio.OpticalEye(neutral,role,e,paint)
            if !live.highlight(glass,lamp).isEmpty && !other.highlight(glass,lamp).isEmpty {mask |= bit}
        }
        result.opticalMask=mask;return result
    }
    func lipPaint(_ m:NativeArtMaster.Mark,_ h:ArtStudio.HeadChart,_ recipe:[Int],plan:ArtStudio.Plan)throws->NativeArtMaster.Mark {
        guard let b=m.fill,let path=m.path,let s=h.optics?.shot(h) else {throw ArtStudio.Problem("无法隔离已绘制的双唇。")}
        let v=ArtStudio.FaceVector(Double(s.key[0]),Double(s.key[1]),Double(s.key[2])).unit,k=Double(recipe[1])/100
        let r=Double(h.roll)*Double.pi/180,station=Double(recipe[2])/100-0.5
        let crest=Vec2(0.50-0.5*station*sin(r)+0.19*v.x,0.50+station*cos(r)+0.13*v.y),c=[crest.x,crest.y]
        let ramp=NativeArtMaster.Ramp(kind:"radial",from:c,to:c,radius:0.77,stops:[
            .init(at:0,color:try ArtStudio.FaceLight.pigment(b,plan.palette[recipe[0]],k)),
            .init(at:0.32,color:try ArtStudio.FaceLight.pigment(b,plan.palette[s.light],k*0.25)),
            .init(at:0.70,color:b),.init(at:1,color:try ArtStudio.FaceLight.pigment(b,plan.palette[s.shade],k*0.60))])
        return .init(path:path,fill:b,stroke:nil,width:nil,opacity:m.opacity,gradient:ramp,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
    }
}

extension ArtStudio {
    /// Counterfactual pixels belong to actual local native marks. No facial
    /// recognition, skin-colour rules, or reference-photo processing.
    static func visibleOpticalInk(_ live:[UInt8],_ off:[UInt8],bounds:Rect)throws->Int {
        let w=1200,h=1600
        guard live.count==w*h*4,off.count==live.count else {throw Problem("缺少原尺寸五官合成对照。")}
        let a=max(0,Int(floor(bounds.minX))-1),b=min(w-1,Int(ceil(bounds.maxX))+1)
        let c=max(0,Int(floor(bounds.minY))-1),d=min(h-1,Int(ceil(bounds.maxY))+1);guard a<=b,c<=d else {return 0}
        var n=0
        for y in c...d {if y%16==0 {try Task.checkCancellation()};for x in a...b {
            let i=4*(y*w+x);if live[i+3]>160,live[i+3]==off[i+3],(0..<3).contains(where:{abs(Int(live[i+$0])-Int(off[i+$0]))>=3}) {n+=1;if n>=4 {return n}}
        }};return n
    }
}
