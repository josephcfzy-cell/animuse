import Foundation

// Native illustration, not photometric reconstruction. The artist supplies the
// footprint and inclination of each surface. No fixed eye sockets or face decals.
extension ArtStudio {
    struct FacePatch:Decodable {
        let site:FaceLight.Site,curve:[[Double]],normal:[Int],shelter:Int
        static let contract="""
        If (and only if) the head has relief, add "surfaces" to this SAME answer. One record per planned site, in chart order: {"site":"bridge","curve":[[x,y],[cx,cy,x,y],...],"normal":[25,-15,85],"shelter":12}. Curve is your ORIGINAL closed boundary: start pair then 2…11 line/quad/cubic rows, all coords 0…100 in the site's own square. Do not draw full rectangles, repeated disks, extra eyes or an outline stroke. Model the actual individual's asymmetric orbital shelf, bent nose ridge, cheek turn or under-lip/mental plane as appropriate. A socket square covers the socket around that eye, cheek spans malar to lower cheek, bridge follows the nose, underLip lies beneath the mouth, chin between mouth and jaw. Normal is the facet facing direction in HEAD space before yaw/pitch/roll (+X right, +Y down, +Z out of the face), each lateral component -100…100, z 8…100. Shelter 0…70 is authored local occlusion (e.g. socket recess or under-lip), not RGB or a skin-colour rule. Use the same light as the shot; vary plane shape, facing and shelter to tell the story of THIS expression. Soft/cel edges and chromatic response are compiled as editable native paint. No surfaces for flat/free/legacy. Keep existing free skin planes as deliberate pigment shapes rather than painting a second competing lamp.
        """
    }

    struct FaceVector {
        let x:Double,y:Double,z:Double
        init(_ x:Double,_ y:Double,_ z:Double) {self.x=x;self.y=y;self.z=z}
        var unit:Self {let l=max(0.000001,sqrt(x*x+y*y+z*z));return .init(x/l,y/l,z/l)}
        func dot(_ n:Self)->Double {x*n.x+y*n.y+z*n.z}
    }
}

extension ArtStudio.HeadChart {
    func facing(_ n:ArtStudio.FaceVector)->ArtStudio.FaceVector {
        let a=n.x*cos(hTurn)+n.z*sin(hTurn),b=n.z*cos(hTurn)-n.x*sin(hTurn)
        let v=n.y*cos(vTurn)-b*sin(vTurn),z=n.y*sin(vTurn)+b*cos(vTurn),r=Double(roll)*Double.pi/180
        return ArtStudio.FaceVector(a*cos(r)-v*sin(r),a*sin(r)+v*cos(r),z).unit
    }
    func surfacePoint(_ s:ArtStudio.FaceLight.Site,_ x:Double,_ y:Double)->Vec2 {
        let c:Vec2,w:Double,d:Double,side=(s == .leftCheek || s == .leftSocket) ? -1.0:1.0
        let ey=Double(eyeY)/100,ny=Double(noseY)/100,my=Double(mouthY)/100
        switch s {
        case .leftSocket,.rightSocket:
            let (a,b,k)=axis(side<0 ? "leftEye":"rightEye")
            c=a;w=b*1.5;d=k*1.62
        case .bridge:
            let (a,b,k)=axis("nose");c=a;w=b*max(0.52,cos(hTurn));d=k*1.17
        case .leftCheek,.rightCheek:
            c=anchor(side*(Double(gap)/100+0.11),ey+(my-ey)*0.55,0.52)
            w=Double(width)*0.40*max(0.26,cos(hTurn)-0.45*side*sin(hTurn));d=Double(height)*(my-ey)*0.80
        case .underLip:
            let (_,b,_)=axis("mouth");c=anchor(0,my+(1-my)*0.23,0.63);w=b*1.10;d=Double(height)*min(0.17,(1-my)*0.70)
        case .chin:
            c=anchor(0,my+(1-my)*0.53,0.51);w=Double(width)*0.48*max(0.45,cos(hTurn));d=Double(height)*min(0.24,(1-ny)*0.52)
        }
        let v=surfaceActing(s,x,y),q=rotate((v.x-50)*w/100,(v.y-50)*d/100)
        return Vec2(c.x+q.x-Double(cx),c.y+q.y-Double(cy))
    }
}

extension ArtStudio.FaceLight {
    private var lamp:ArtStudio.FaceVector {ArtStudio.FaceVector(Double(key[0]),Double(key[1]),Double(key[2])).unit}

    /// Interpolate in linear light, then encode back to sRGB. Pigments belong to
    /// this actual drawing and project palette; no hard-coded skin or white light.
    static func pigment(_ base:String,_ ink:String,_ amount:Double)throws->String {
        guard ArtStudio.HeadDrawing.rgb(base),ArtStudio.HeadDrawing.rgb(ink) else {throw ArtStudio.Problem("面部光色缺少原始色板。")}
        func channels(_ s:String)->[Int] {let b=Array(s.utf8);return [1,3,5].map{Int(String(decoding:b[$0..<$0+2],as:UTF8.self),radix:16)!}}
        func decode(_ v:Int)->Double {let s=Double(v)/255;return s<=0.04045 ? s/12.92:pow((s+0.055)/1.055,2.4)}
        func encode(_ x:Double)->Int {Int((255*(x<=0.0031308 ? 12.92*x:1.055*pow(x,1/2.4)-0.055)).rounded())}
        let a=channels(base),b=channels(ink),t=min(1,max(0,amount))
        return "#"+(0..<3).map{String(format:"%02X",max(0,min(255,encode(decode(a[$0])*(1-t)+decode(b[$0])*t))))}.joined()
    }

    /// Replace only the solid skin fill with an opaque ramp on the very same
    /// Bézier path. Base RGB is kept on the mark for editing and local A/B ablation.
    func underpaint(_ skin:NativeArtMaster.Mark,_ h:ArtStudio.HeadChart,_ p:ArtStudio.Plan,outline:[Vec2])throws->NativeArtMaster.Mark {
        guard let base=skin.fill,let path=skin.path,let minX=outline.map(\.x).min(),let maxX=outline.map(\.x).max(),
              let minY=outline.map(\.y).min(),let maxY=outline.map(\.y).max(),maxX>minX,maxY>minY else {throw ArtStudio.Problem("无可编辑的面部底色。")}
        let l=lamp,n=h.facing(.init(0,0,1)),gain=Double(strength)/100
        let a=try Self.pigment(base,p.palette[light],gain*(0.27+0.39*max(0,n.dot(l))))
        let b=try Self.pigment(base,p.palette[shade],gain*(0.56+0.22*max(0,-n.dot(l))))
        let ramp:NativeArtMaster.Ramp,soft=finish == .soft
        let stops:[NativeArtMaster.Stop]=[.init(at:0,color:a),.init(at:soft ? 0.38:0.55,color:try Self.pigment(base,a,0.28)),
            .init(at:soft ? 0.68:0.59,color:try Self.pigment(base,b,0.39)),.init(at:1,color:b)]
        if hypot(l.x,l.y)<0.23 {
            // Near-frontal light is not an arbitrary left/right gradient. A turn
            // displaces the crest; backlighting uses a darker center and lighter rim.
            let c=[0.5+0.18*n.x,0.5+0.18*n.y]
            let colors=l.z<0 ? stops.indices.map{NativeArtMaster.Stop(at:stops[$0].at,color:stops[stops.count-1-$0].color)}:stops
            ramp = .init(kind:"radial",from:c,to:c,radius:0.72,stops:colors)
        } else if soft {
            // One continuous facial turn, in the skin's own silhouette. Locate
            // the light mass between this person's brow and malar shelf; unlike
            // independent spotlights it continues through the cheek into the jaw.
            // Use rest stations so an eyelid beat never changes the base pigment.
            let side=l.x < 0 ? -1.0:1.0
            let eye=h.axis(side<0 ? "leftEye":"rightEye").0
            let y=(Double(h.eyeY)*0.58+Double(h.mouthY)*0.42)/100
            let malar=h.anchor(side*(Double(h.gap)/100+0.10),y,0.53)
            let mass=eye*0.27+malar*0.73
            let u=min(0.90,max(0.10,(mass.x-minX)/(maxX-minX)+0.15*l.x))
            let v=min(0.90,max(0.10,(mass.y-minY)/(maxY-minY)+0.23*l.y))
            ramp = .init(kind:"radial",from:[u,v],to:[u,v],radius:0.86,stops:stops)
        } else {
            // A single camera-space light, not one that spins with a tilted face.
            let x=l.x*(maxX-minX),y=l.y*(maxY-minY),m=max(abs(x),abs(y))
            let dx=0.47*x/m,dy=0.47*y/m
            ramp = .init(kind:"linear",from:[0.5+dx,0.5+dy],to:[0.5-dx,0.5-dy],radius:nil,stops:stops)
        }
        return .init(path:path,fill:base,stroke:nil,width:nil,opacity:skin.opacity,gradient:ramp,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
    }

    func surface(_ patch:ArtStudio.FacePatch,_ h:ArtStudio.HeadChart,base:String,plan:ArtStudio.Plan)throws->NativeArtMaster.Mark {
        let err=ArtStudio.Problem("面部体积面缺少有效的可编辑轮廓或朝向。"),curve=patch.curve,v=patch.normal
        guard (3...12).contains(curve.count),curve[0].count==2,v.count==3,v.allSatisfy({(-100...100).contains($0)}),(8...100).contains(v[2]),(0...70).contains(patch.shelter) else {throw err}
        var cmds=[String](),points=[Vec2](),outline=[Vec2](),rows=[[Vec2]]()
        for (i,row) in curve.enumerated() {
            guard [2,4,6].contains(row.count),row.allSatisfy({$0.isFinite && (0...100).contains($0)}) else {throw err}
            let op=i==0 ? "M":(row.count==2 ? "L":(row.count==4 ? "Q":"C"))
            let q=stride(from:0,to:row.count,by:2).map{h.surfacePoint(patch.site,row[$0],row[$0+1])}
            cmds.append(op+" "+q.map(ArtStudio.HeadDrawing.path).joined(separator:" "));points.append(contentsOf:q);rows.append(q)
            if i==0 {outline.append(q[0]);continue}
            let start=outline[outline.count-1],end=q[q.count-1],steps=q.count==1 ? 1:10
            for j in 1...steps {
                let t=Double(j)/Double(steps),k=1-t,v:Vec2
                if q.count==1 {v=end} else if q.count==2 {v=start*(k*k)+q[0]*(2*k*t)+end*(t*t)}
                else {v=start*(k*k*k)+q[0]*(3*k*k*t)+q[1]*(3*k*t*t)+end*(t*t*t)}
                if v.distance(to:outline[outline.count-1])>0.01 {outline.append(v)}
            }
        }
        guard let x0=points.map(\.x).min(),let x1=points.map(\.x).max(),let y0=points.map(\.y).min(),let y1=points.map(\.y).max(),x1-x0>=2,y1-y0>=2 else {throw err}
        if outline.count>2,outline[0].distance(to:outline[outline.count-1])<0.01 {outline.removeLast()}
        guard outline.count>=3 else {throw err}
        func cross(_ a:Vec2,_ b:Vec2,_ c:Vec2)->Double {(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)}
        var twiceArea=0.0
        for i in outline.indices {
            let a=outline[i],b=outline[(i+1)%outline.count];twiceArea+=a.x*b.y-a.y*b.x
            for j in outline.indices where j>i+1 && !(i==0 && j==outline.count-1) {
                let c=outline[j],d=outline[(j+1)%outline.count]
                if cross(a,b,c)*cross(a,b,d)<0 && cross(c,d,a)*cross(c,d,b)<0 {throw err}
            }
        }
        guard abs(twiceArea)>=max(6,(x1-x0)*(y1-y0)*0.015) else {throw err}
        let n=h.facing(.init(Double(v[0]),Double(v[1]),Double(v[2]))),front=h.facing(.init(0,0,1)),l=lamp
        let d=n.dot(l),flat=front.dot(l)
        let response=0.78*(max(0,d)-max(0,flat))+0.22*(d-flat)-0.72*Double(patch.shelter)/100
        let ink=try Self.pigment(base,plan.palette[response>=0 ? light:shade],0.74)
        let opacity=max(0.005,min(0.86,abs(response)*Double(strength)*0.020))
        let sign=response>=0 ? 1.0 : -1.0
        let c=[0.5+0.16*sign*l.x+0.08*n.x,0.5+0.16*sign*l.y+0.08*n.y],soft=finish == .soft
        if soft {
            // Find an interior falloff which actually reaches zero BEFORE the
            // Bézier edge. A conventional bbox ramp on a pointed/concave patch
            // leaves a hard coloured seam inside the cheek. Retain the model's
            // editable control polygon, with a wider painting envelope.
            let lo=Vec2(outline.map(\.x).min()!,outline.map(\.y).min()!)
            let hi=Vec2(outline.map(\.x).max()!,outline.map(\.y).max()!)
            let span=hi-lo
            guard span.x>1,span.y>1 else {throw err}
            let loop=outline.map{Vec2(($0.x-lo.x)/span.x,($0.y-lo.y)/span.y)}
            func clearance(_ q:Vec2)->Double {
                var inside=false,distance=2.0
                for i in loop.indices {let a=loop[i],b=loop[(i+1)%loop.count]
                    if (a.y>q.y) != (b.y>q.y),q.x<(b.x-a.x)*(q.y-a.y)/(b.y-a.y)+a.x {inside.toggle()}
                    distance=min(distance,q.distanceToSegment(a,b))
                };return inside ? distance:0
            }
            var at=Vec2(0.5,0.5),radius=0.0,best = -Double.infinity
            let wish=Vec2(c[0],c[1])
            for iy in 1...17 {for ix in 1...17 {
                let q=Vec2(Double(ix)/18,Double(iy)/18),room=clearance(q),score=room-0.17*q.distance(to:wish)
                if room>0.025,score>best {at=q;radius=room;best=score}
            }}
            guard radius>0.025 else {throw ArtStudio.Problem("细长的软光面没有可靠的内部渐隐空间；请改用适合的色面或线。")}
            let anchor=Vec2(lo.x+span.x*at.x,lo.y+span.y*at.y)
            let spread:Double
            switch patch.site {case .leftSocket,.rightSocket:spread=1.72;case .bridge:spread=1.95;case .underLip:spread=1.50;default:spread=2.05}
            let curve=rows.enumerated().map{i,row -> String in
                let op=i==0 ? "M":(row.count==1 ? "L":(row.count==2 ? "Q":"C"))
                return op+" "+row.map{ArtStudio.HeadDrawing.path(anchor+($0-anchor)*spread)}.joined(separator:" ")
            }.joined(separator:" ")+" Z"
            let tone=NativeArtMaster.Ramp(kind:"radial",from:[at.x,at.y],to:[at.x,at.y],radius:max(0.012,radius*0.92),stops:[
                .init(at:0,color:ink+"E6"),.init(at:0.25,color:ink+"C8"),.init(at:0.62,color:ink+"5C"),.init(at:1,color:ink+"00")])
            return .init(path:curve,fill:nil,stroke:nil,width:nil,opacity:opacity*0.90,gradient:tone,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
        }
        let ramp=NativeArtMaster.Ramp(kind:"radial",from:c,to:c,radius:0.86,stops:[
            .init(at:0,color:ink+"FF"),.init(at:0.62,color:ink+"F4"),
            .init(at:0.70,color:ink+"B4"),.init(at:1,color:ink+"73")])
        return .init(path:cmds.joined(separator:" ")+" Z",fill:nil,stroke:nil,width:nil,opacity:opacity,gradient:ramp,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
    }
}

extension ArtStudio {
    /// This is evidence that this *specific native paint* affected the rendered
    /// face, not a beauty score. Ignore anti-aliased outline and isolated specks.
    static func visibleFaceTone(_ picture:[UInt8],_ off:[UInt8],w:Int,h:Int,chart:HeadChart)throws->Bool {
        guard (1...1200).contains(w),(1...1600).contains(h),picture.count==w*h*4,picture.count==off.count else {throw Problem("面部光色对照尺寸无效。")}
        let extent=hypot(Double(chart.width),Double(chart.height))*0.62+7
        let x0=max(0,Int((Double(chart.cx)-extent)*Double(w)/1200)),x1=min(w-1,Int((Double(chart.cx)+extent)*Double(w)/1200))
        let y0=max(0,Int((Double(chart.cy)-extent)*Double(h)/1600)),y1=min(h-1,Int((Double(chart.cy)+extent)*Double(h)/1600))
        guard x0<=x1,y0<=y1 else {return false}
        // Require a small contiguous 2D patch; distant antialias pixels alone
        // do not establish an actual relief contribution in the composite.
        var last=Array(repeating:false,count:x1-x0+1),quads=0
        for y in y0...y1 {
            if y%24==0 {try Task.checkCancellation()}
            var row=Array(repeating:false,count:last.count)
            for x in x0...x1 {
                let k=x-x0,i=(y*w+x)*4
                guard picture[i+3]>220,picture[i+3]==off[i+3],
                      (0..<3).contains(where:{abs(Int(picture[i+$0])-Int(off[i+$0]))>=3}) else {continue}
                row[k]=true
                if k>0,row[k-1],last[k],last[k-1] {quads+=1;if quads==3 {return true}}
            }
            last=row
        }
        return false
    }
}
