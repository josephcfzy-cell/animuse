import Foundation

extension ArtStudio.HeadChart {
    /// Screen sides retain the actor's separate authored curves. Coupling is a
    /// bounded strain field, not a lookup table from an emotion to a "good" face.
    func actingPoint(_ role:String,_ x:Double,_ y:Double)->Vec2 {
        guard let beat else {return Vec2(x,y)}
        if role.hasSuffix("Brow") || role.hasSuffix("Eye") {
            let left=role.hasPrefix("left"),s=left ? beat.left:beat.right
            let inward=left ? x/100:1-x/100
            if role.hasSuffix("Brow") {
                return Vec2(x+(left ? 1.0 : -1.0)*Double(s.lid)*0.025*inward,
                    y-Double(s.brow)*(0.04+0.22*inward)+Double(s.lid)*0.055*(0.25+inward))
            }
            // A closed line follows cheek rise without being reopened.
            return Vec2(x,y-Double(s.pull)*0.055*(1-inward)-Double(s.lid)*0.035)
        }
        if role=="mouth" {
            let u=min(1,max(0,x/100)),a=pow(max(0,1-2*u),1.4),b=pow(max(0,2*u-1),1.4)
            return Vec2(x-Double(beat.left.pull)*0.072*a+Double(beat.right.pull)*0.072*b,
                        y-Double(beat.left.pull)*0.22*a-Double(beat.right.pull)*0.22*b)
        }
        return Vec2(x,y)
    }
    /// Leave eye centres and the intended look vector fixed. Bend only the two
    /// control rows about their original corner chord. The curved aperture is
    /// used again to truly clip the unchanged eyeball and iris.
    func actedEye(_ original:ArtStudio.HeadDrawing.Eye,left:Bool)->ArtStudio.HeadDrawing.Eye {
        var e=original
        if gazeRevision==1,optics?.side(left ? "leftEye":"rightEye") != nil {
            // The far orbital rim covers a little more globe without erasing the
            // artist's two curves. Its material itself does NOT shrink with the lid.
            let k=1-0.34*max(0,(left ? -1.0:1.0)*sin(hTurn))
            func cover(_ v:[Double])->[Double] {
                var q=v
                for i in [0,2] {let u=(v[i]-3)/94,c=original.corners[0]*(1-u)+original.corners[1]*u;q[i+1]=c+(v[i+1]-c)*k}
                return q
            }
            e = .init(corners:original.corners,top:cover(original.top),bottom:cover(original.bottom),colors:original.colors,radius:original.radius,pupil:original.pupil,weight:original.weight)
        }
        guard let beat else {return e}
        let s=left ? beat.left:beat.right
        let rise=Double(s.pull)*0.058,upper=Double(s.lid)*0.0048,lower=Double(s.lid)*0.0034+Double(s.pull)*0.0015
        let ends=e.corners.enumerated().map{idx,v in v-rise*(left ? Double(1-idx):Double(idx))}
        func bend(_ xs:[Double],_ amount:Double)->[Double] {
            var out=xs
            for i in [0,2] {let u=(xs[i]-3)/94,base=e.corners[0]+(e.corners[1]-e.corners[0])*u,c=ends[0]+(ends[1]-ends[0])*u
                out[i+1]=c+(xs[i+1]-base)*(1-amount)
            };return out
        }
        return .init(corners:ends,top:bend(e.top,upper),bottom:bend(e.bottom,lower),colors:e.colors,radius:e.radius,pupil:e.pupil,weight:e.weight)
    }

    func surfaceActing(_ site:ArtStudio.FaceLight.Site,_ x:Double,_ y:Double)->Vec2 {
        guard let beat else {return Vec2(x,y)}
        switch site {
        case .leftSocket,.rightSocket,.leftCheek,.rightCheek:
            let left=site == .leftSocket || site == .leftCheek,s=left ? beat.left:beat.right
            let socket=site == .leftSocket || site == .rightSocket
            let weight=0.28+0.72*(1-abs(x-50)/50)
            let lift=socket ? Double(s.brow)*0.055+Double(s.pull)*0.038:Double(s.pull)*0.125+Double(s.lid)*0.028
            return Vec2(x+(left ? -1.0:1.0)*Double(s.pull)*0.025*weight,y-lift*weight)
        case .underLip:return actingPoint("mouth",x,y)
        case .bridge,.chin:return Vec2(x,y)
        }
    }
}

extension ArtStudio.HeadDrawing {
    struct Edge:Decodable {let start:Int,end:Int,color:String,width:Double,forces:[Double]}
    static let actingContract="""
    For head.beat, draw relaxed STARTING eyelid, brow, lip and seam curves specific to this individual; let the declared act field create the final inflection. Do NOT double the requested expression. Iris gaze is anchored to the original eyeball and then clipped by the performing lids. For acting=asDrawn retain your desired finished expression.
    If rimCount>0 supply "edges":[{"start":18,"end":38,"color":"#503643","width":2.4,"forces":[0.06,0.68,0.92,0.04]}]. These are disjoint intervals of 2–55 percent of ARC LENGTH measured from the first node of YOUR closed skin contour, following YOUR node order. Pick only useful original silhouette stretches: for example let a short cheek line disappear into light, or give the jaw more weight at contact. No universal full outline. Four pressure samples in 0…1 across each interval. Do not add separate jaw geometry. Omit edges when no intervals requested.
    If fringe is planned, include one "lock": closed filled Pen, in the original head square (controls -25…125 are allowed). This exact authored curve forms an independent foreground strand and casts two small editable skin-only shadow steps in the opposite shot light direction. Draw a legible, specific fringe beside or partially over the performing face, without covering a declared visible pupil. No opaque helmet/second head. Do not redraw that silhouette in any other part. Otherwise omit lock.
    """
    struct Cubic {
        let a:Vec2,b:Vec2,c:Vec2,d:Vec2
        func split(_ t:Double)->(Self,Self) {
            func v(_ x:Vec2,_ y:Vec2)->Vec2 {x*(1-t)+y*t}
            let p=v(a,b),q=v(b,c),r=v(c,d),s=v(p,q),u=v(q,r),k=v(s,u)
            return (Self(a:a,b:p,c:s,d:k),Self(a:k,b:u,c:r,d:d))
        }
        func interval(_ x:Double,_ y:Double)->Self {split(y).0.split(x/max(0.000001,y)).1}
    }
    func contourInk(_ edges:[Edge],_ h:ArtStudio.HeadChart)throws->[NativeArtMaster.Mark] {
        guard !edges.isEmpty else {return []}
        let err=ArtStudio.Problem("轮廓线段、压感或弧长无效。")
        var curves=[Cubic](),p=h.point("head",skin.curve[0][0],skin.curve[0][1]);let first=p
        func append(_ v:[Vec2]) {let d=v[v.count-1],a:Vec2,b:Vec2
            if v.count==1 {a=p+(d-p)*(1.0/3);b=p+(d-p)*(2.0/3)}
            else if v.count==2 {a=p+(v[0]-p)*(2.0/3);b=d+(v[0]-d)*(2.0/3)}
            else {a=v[0];b=v[1]}
            curves.append(.init(a:p,b:a,c:b,d:d));p=d
        }
        for row in skin.curve.dropFirst(){append(stride(from:0,to:row.count,by:2).map{h.point("head",row[$0],row[$0+1])})}
        if p.distance(to:first)>0.01 {append([first])}
        var lengths=[[Double]](),total=0.0
        for c in curves {var row=[total],last=c.a
            for k in 1...24 {let q=c.split(Double(k)/24).0.d;total+=q.distance(to:last);row.append(total);last=q};lengths.append(row)
        }
        var marks=[NativeArtMaster.Mark](),previous = -1
        for e in edges {
            guard (0...99).contains(e.start),(1...100).contains(e.end),(2...55).contains(e.end-e.start),e.start>=previous,
                  Self.rgb(e.color),(0.35...9).contains(e.width),e.forces.count==4,e.forces.allSatisfy({(0...1).contains($0)}),e.forces.max()!>=0.22 else {throw err}
            previous=e.end;let lo=total*Double(e.start)/100,hi=total*Double(e.end)/100
            func pressure(_ pos:Double)->Double {let a=min(3,max(0,(pos-lo)/(hi-lo)*3)),i=min(2,Int(a));return e.forces[i]+(e.forces[i+1]-e.forces[i])*(a-Double(i))}
            var d=[String](),rows=[[Double]]()
            for (i,c) in curves.enumerated() {
                let tab=lengths[i],l=max(lo,tab[0]),r=min(hi,tab[24]);if r<=l+0.001 {continue}
                func at(_ pos:Double)->Double {
                    let j=(1...24).first(where:{tab[$0]>=pos}) ?? 24
                    return (Double(j-1)+(pos-tab[j-1])/max(0.000001,tab[j]-tab[j-1]))/24
                }
                let span=c.interval(at(l),at(r))
                if d.isEmpty {d.append("M "+Self.path(span.a));rows.append([pressure(l)])}
                d.append("C "+Self.path(span.b)+" "+Self.path(span.c)+" "+Self.path(span.d))
                rows.append((1...4).map{pressure(l+(r-l)*Double($0)/4)})
            }
            guard d.count>=2 else {throw err}
            marks.append(Self.mark(d.joined(separator:" "),e.color,e.width,rows))
        };return marks
    }

    func fringePair(_ h:ArtStudio.HeadChart,plan:ArtStudio.Plan)throws->(NativeArtMaster.Block,[NativeArtMaster.Mark])? {
        guard let f=h.fringe else {if lock != nil {throw ArtStudio.Problem("未约定前发投影。")};return nil}
        let err=ArtStudio.Problem("缺少前景发束的同一条可编辑闭合轮廓。")
        guard let l=lock,l.width==nil,l.pressure==nil,Self.rgb(l.color),(3...14).contains(l.curve.count),l.curve[0].count==2,
              let light=h.relief,let part=plan.parts.first(where:{$0.id==f.part}) else {throw err}
        var ring=[Vec2]()
        for (i,row) in l.curve.enumerated() {
            guard [2,4,6].contains(row.count),row.allSatisfy({$0.isFinite && (-25...125).contains($0)}) else {throw err}
            let q=stride(from:0,to:row.count,by:2).map{h.point("head",row[$0],row[$0+1])},end=q[q.count-1]
            if i==0 {ring.append(end);continue}
            let prev=ring[ring.count-1]
            for j in 1...12 {let t=Double(j)/12,u=1-t,v:Vec2
                if q.count==1 {v=prev*u+end*t} else if q.count==2 {v=prev*(u*u)+q[0]*(2*u*t)+end*(t*t)}
                else {v=prev*(u*u*u)+q[0]*(3*u*u*t)+q[1]*(3*u*t*t)+end*(t*t*t)}
                if v.distance(to:ring[ring.count-1])>0.01 {ring.append(v)}
            }
        }
        if ring.count>2,ring[0].distance(to:ring[ring.count-1])<0.01 {ring.removeLast()}
        guard ring.count>=3 else {throw err}
        var area=0.0
        func cross(_ a:Vec2,_ b:Vec2,_ c:Vec2)->Double {(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)}
        for i in ring.indices {let a=ring[i],b=ring[(i+1)%ring.count];area+=a.x*b.y-a.y*b.x
            for j in ring.indices where j>i+1 && !(i==0 && j==ring.count-1) {
                let c=ring[j],d=ring[(j+1)%ring.count]
                if cross(a,b,c)*cross(a,b,d)<0 && cross(c,d,a)*cross(c,d,b)<0 {throw err}
            }
        }
        guard abs(area)>=8,abs(area)<=0.70*Double(h.width*h.height) else {throw err}
        func form(_ k:Double)->String {
            let shift=h.castOffset()*k
            return l.curve.enumerated().map{i,row in
                let op=i==0 ? "M":(row.count==2 ? "L":(row.count==4 ? "Q":"C"))
                return op+" "+stride(from:0,to:row.count,by:2).map{Self.path(h.point("head",row[$0],row[$0+1])+shift)}.joined(separator:" ")
            }.joined(separator:" ")+" Z"
        }
        let src=form(0),ink=Self.mark(src,l.color)
        let seams=(plan.seams ?? []).filter{$0.behind==f.part || $0.front==f.part}
        let block=NativeArtMaster.Block(id:f.part,name:part.name,marks:[ink],clip:src,pivot:[Double(h.cx),Double(h.cy)],anchors:seams.isEmpty ? nil:Dictionary(uniqueKeysWithValues:seams.map{($0.id,[$0.x,$0.y])}))
        let shades=[1.0,0.62].map{k in
            NativeArtMaster.Mark(path:form(k),fill:plan.palette[light.shade],stroke:nil,width:nil,opacity:Double(f.density)/100*(k==1 ? 0.32:0.70),gradient:nil,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
        }
        return (block,shades)
    }
    func source(_ h:ArtStudio.HeadChart,plan:ArtStudio.Plan)throws->ArtStudio.FaceSource? {
        guard h.hasSource else {return nil}
        let fixed=try resolvedGlass(h,plan:plan)
        var rest=fixed;rest.beat=nil;rest.acting="asDrawn"
        let neutral:NativeArtMaster.Block?
        if h.beat != nil {neutral=try block(rest,plan:plan)} else {neutral=nil}
        return .init(neutral:neutral,fringe:try fringePair(h,plan:plan)?.0,gazeRevision:fixed.gazeRevision,opticalMask:fixed.opticalMask)
    }
}

extension ArtStudio {
    /// Counterfactual cast AND real occluder. The source and drop remain distinct
    /// editable native leaves/marks; other dark hair is not evidence for this lock.
    static func fringeContact(_ full:[UInt8],_ shadowOff:[UInt8],hairOff:[UInt8],skin:[UInt8],w:Int,h:Int,head:HeadChart)throws->Bool {
        guard (1...1200).contains(w),(1...1600).contains(h),[full,shadowOff,hairOff,skin].allSatisfy({$0.count==4*w*h}) else {throw Problem("前发对照尺寸无效。")}
        let delta=head.castOffset(),dx=delta.x*Double(w)/1200,dy=delta.y*Double(h)/1600
        let extent=hypot(Double(head.width),Double(head.height))*0.62+8
        let x0=max(0,Int((Double(head.cx)-extent)*Double(w)/1200)),x1=min(w-1,Int((Double(head.cx)+extent)*Double(w)/1200))
        let y0=max(0,Int((Double(head.cy)-extent)*Double(h)/1600)),y1=min(h-1,Int((Double(head.cy)+extent)*Double(h)/1600))
        guard x0<=x1,y0<=y1 else {return false}
        func different(_ a:[UInt8],_ b:[UInt8],_ i:Int)->Bool {(0..<4).contains(where:{abs(Int(a[i+$0])-Int(b[i+$0]))>=3})}
        func occluder(_ x:Int,_ y:Int)->Bool {guard (0..<w).contains(x),(0..<h).contains(y) else {return false};let i=4*(y*w+x);return full[i+3]>100 && different(full,hairOff,i)}
        var touched=0,matching=0,covered=0,area=0
        for y in y0...y1 {if y%24==0 {try Task.checkCancellation()};for x in x0...x1 {
            let i=(y*w+x)*4
            guard skin[i+3]>220 else {continue};area+=1
            if occluder(x,y) {covered+=1}
            guard full[i+3]==shadowOff[i+3],different(full,shadowOff,i) else {continue};touched+=1
            // Test both editable offsets, with a pixel of reconstruction tolerance.
            var found=false
            for k in [1.0,0.62] {
                let a=Int((Double(x)-dx*k).rounded()),b=Int((Double(y)-dy*k).rounded())
                if occluder(a,b) || occluder(a-1,b) || occluder(a+1,b) || occluder(a,b-1) || occluder(a,b+1) {found=true;break}
            }
            if found {matching+=1}
        }}
        return covered>=6 && touched>=5 && matching*10>=touched*7 && touched*4<=area
    }
}
