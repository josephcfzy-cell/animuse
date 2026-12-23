import Foundation

extension ArtStudio {
    /// One model-authored face, assembled in its own projected coordinate systems.
    /// A closed form is an editable fill; an open ink line retains its Bézier nodes
    /// and variable width. The host never places guide marks or bitmaps in the art.
    struct HeadDrawing:Decodable {
        struct Pen:Decodable {
            let curve:[[Double]],color:String,width:Double?,pressure:[[Double]]?
        }
        struct Eye:Decodable {
            let corners:[Double],top:[Double],bottom:[Double],colors:[String],radius:Double,pupil:Double,weight:Double
        }
        struct Side:Decodable {let brow:Pen,open:Eye?,closed:Pen?}
        let skin:Pen,planes:[Pen],left:Side?,right:Side?,nose:Pen,lip:Pen,seam:Pen
        var surfaces:[FacePatch]?=nil,edges:[Edge]?=nil,lock:Pen?=nil,glass:OpticalPaint?=nil
        static let contract="""
        Return ONE editable head, not a block or an SVG. {"skin":Pen,"planes":[0–3 Pen as locked in chart],"left":{"brow":Pen,"open":Eye},"right":...,"nose":Pen,"lip":Pen,"seam":Pen}. Left/right are screen sides. Omit a hidden side entirely. For a closed eye use {"brow":Pen,"closed":Pen}, no open eye. Pen={"curve":[[x,y],[qx,qy,x,y],[c1x,c1y,c2x,c2y,x,y],...],"color":"#RRGGBB","width":OPTIONAL native px,"pressure":OPTIONAL rows}. First pair = move; next 2/4/6 numbers = line/quadratic/cubic segment. Without width draw closed coloured plane; with width draw open ink (0.35–12px) and optionally native pressure rows. Every role has its OWN 0–100 square, mapped by the host to this character's actual pose. No canvas coordinates. Start with one individual closed head/jaw contour in the entire head square, then the exact requested number of deliberate cheek/temple/skin planes in that same square, not additional eyes. Brows use their own expressive tracks; nose spans bridge-to-tip; lip and open seam share one mouth square. Make the contour, facial planes, brows, mouth tension, expression and palette specific to the actual person. Do not draw a generic symmetrical mask. Skin and lip must be closed fills, seam open ink. Never insert anatomy belonging to a different role.
        Eye={"corners":[leftY,rightY],"top":[x1,y1,x2,y2],"bottom":[x1,y1,x2,y2],"colors":["sclera","iris","pupil","lash"],"radius":0.20,"pupil":0.45,"weight":1.8}. Four actual hex colours; upper/lower cubic controls run LEFT→RIGHT with 3<x1<=x2<97, endpoints x=3/97 and y 18…82. Keep upper controls above and lower below the corner chord at their x; open height at centre must be visible. Author the near and far lid shapes independently (heavy, restrained, smiling, tired etc). Radius 0.08…0.34 of projected eye width, pupil 0.20…0.76 of iris. Shared gaze, projected far-eye compression and iris clipping are host operations. No mandatory shine. Hair, glasses, neck and ears outside this silhouette belong in their allocated parts, not here.
        """ + "\n" + FacePatch.contract + "\n" + actingContract + "\n" + OpticalPaint.contract
        static func number(_ v:Double)->String {String(format:"%.3f",locale:Locale(identifier:"en_US_POSIX"),v)}
        static func path(_ p:Vec2)->String {number(p.x)+" "+number(p.y)}
        static func rgb(_ s:String)->Bool {s.range(of:"^#[a-fA-F0-9]{6}$",options:.regularExpression) != nil}
        static func mark(_ d:String,_ c:String,_ w:Double?=nil,_ pressure:[[Double]]?=nil)->NativeArtMaster.Mark {
            .init(path:d,fill:w==nil ? c:nil,stroke:w==nil ? nil:c,width:w,opacity:1,gradient:nil,brush:nil,points:nil,pressure:nil,pathPressure:pressure,spacing:nil,angle:nil,seed:nil)
        }
        func block(_ chart:HeadChart,plan:Plan)throws->NativeArtMaster.Block {
            let h=try resolvedGlass(chart,plan:plan)
            let err=Problem("脸部构形配方或笔迹不适用；不以失真的五官代替。")
            var marks=[NativeArtMaster.Mark]()
            func pen(_ p:Pen,_ role:String)throws {
                guard Self.rgb(p.color),(2...18).contains(p.curve.count),p.curve[0].count==2,p.width.map({$0.isFinite && (0.35...12).contains($0)}) != false,
                      p.width != nil || (p.curve.count>=3 && p.pressure==nil) else {throw err}
                var cmd=[String]()
                for (i,row) in p.curve.enumerated() {
                    guard [2,4,6].contains(row.count),row.allSatisfy({$0.isFinite && (0...100).contains($0)}) else {throw err}
                    let op=i==0 ? "M":(row.count==2 ? "L":(row.count==4 ? "Q":"C"))
                    cmd.append(op+" "+stride(from:0,to:row.count,by:2).map{j in let v=h.actingPoint(role,row[j],row[j+1]);return Self.path(h.point(role,v.x,v.y))}.joined(separator:" "))
                }
                if p.width==nil {cmd.append("Z")}
                marks.append(Self.mark(cmd.joined(separator:" "),p.color,p.width,p.pressure))
            }
            guard skin.width==nil,lip.width==nil,seam.width != nil,planes.count==h.planes else {throw err}
            try pen(skin,"head")
            // Reject a self-crossing or unsupported skull before accepting a base
            // response. This samples the artist's actual quadratic/cubic outline;
            // it is not a prescribed jaw shape or a screen-horizontal face ratio.
            var outline=[Vec2](),last=h.point("head",skin.curve[0][0],skin.curve[0][1]);outline.append(last)
            for row in skin.curve.dropFirst() {
                let a=last,points=stride(from:0,to:row.count,by:2).map{h.point("head",row[$0],row[$0+1])}
                let end=points[points.count-1],steps=points.count==1 ? 1:14
                for i in 1...steps {
                    let t=Double(i)/Double(steps),s=1-t,q:Vec2
                    if points.count==1 {q=end} else if points.count==2 {q=a*(s*s)+points[0]*(2*s*t)+end*(t*t)}
                    else {q=a*(s*s*s)+points[0]*(3*s*s*t)+points[1]*(3*s*t*t)+end*(t*t*t)}
                    if q.distance(to:outline.last!)>0.01 {outline.append(q)}
                }
                last=end
            }
            if outline.count>2,outline[0].distance(to:outline[outline.count-1])<0.01 {outline.removeLast()}
            guard outline.count>=3 else {throw err}
            func cross(_ a:Vec2,_ b:Vec2,_ c:Vec2)->Double {(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)}
            func inside(_ p:Vec2)->Bool {
                var yes=false
                for i in outline.indices {let a=outline[i],b=outline[(i+1)%outline.count]
                    if (a.y>p.y) != (b.y>p.y),p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x {yes.toggle()}
                };return yes
            }
            for i in outline.indices {for j in outline.indices where j>i+1 && !(i==0 && j==outline.count-1) {
                let a=outline[i],b=outline[(i+1)%outline.count],c=outline[j],d=outline[(j+1)%outline.count]
                if cross(a,b,c)*cross(a,b,d)<0 && cross(c,d,a)*cross(c,d,b)<0 {throw Problem("下颌或颅面轮廓自交，请保留人物特征并整理同一条外轮廓。")}
            }}
            guard h.bands.filter({$0.role != "head"}).allSatisfy({inside(h.axis($0.role).0)}) else {throw Problem("实际颅面轮廓承托不了已投影的五官，请修正该头的轮廓或锁定不适用的遮挡。")}
            for p in planes {try pen(p,"head")}
            if let light=h.relief {
                guard let surfaces,surfaces.map(\.site)==light.sites else {throw Problem("构图约定的面部体积面与首稿不对应。")}
                marks[0]=try light.underpaint(marks[0],h,plan,outline:outline)
                for patch in surfaces {marks.append(try light.surface(patch,h,base:skin.color,plan:plan))}
            } else if !(surfaces ?? []).isEmpty {throw Problem("平涂／自由画法不擅自叠加照明。")}
            guard (edges ?? []).count==(h.rimCount ?? 0) else {throw Problem("原轮廓的线权区间与计划不一致。")}
            marks.append(contentsOf:try contourInk(edges ?? [],h))
            if let cast=try fringePair(h,plan:plan) {marks.append(contentsOf:cast.1)}
            for (name,mode,s) in [("left",h.left,left),("right",h.right,right)] {
                if mode == .hidden {guard s==nil else {throw err};continue}
                guard let s else {throw err};try pen(s.brow,name+"Brow")
                let role=name+"Eye"
                if mode == .closed {guard let line=s.closed,line.width != nil,s.open==nil else {throw err};try pen(line,role);continue}
                guard let rest=s.open,s.closed==nil,rest.corners.count==2,rest.top.count==4,rest.bottom.count==4,rest.colors.count==4,rest.colors.allSatisfy(Self.rgb),
                      (0.08...0.34).contains(rest.radius),(0.2...0.76).contains(rest.pupil),(0.35...10).contains(rest.weight),
                      rest.corners.allSatisfy({(18...82).contains($0)}),[rest.top,rest.bottom].allSatisfy({v in v.allSatisfy({$0.isFinite && (0...100).contains($0)}) && v[0]>3 && v[2]<97 && v[0]<=v[2]}) else {throw err}
                let e=h.actedEye(rest,left:name=="left")
                let y0=e.corners[0],y1=e.corners[1]
                func chord(_ x:Double)->Double {y0+(y1-y0)*(x-3)/94}
                for j in [0,2] {guard e.top[j+1]<chord(e.top[j]),e.bottom[j+1]>chord(e.bottom[j]) else {throw err}}
                func xy(_ x:Double,_ y:Double)->String {Self.path(h.point(role,x,y))}
                let d="M "+xy(3,y0)+" C "+xy(e.top[0],e.top[1])+" "+xy(e.top[2],e.top[3])+" "+xy(97,y1)
                let aperture=d+" C "+xy(e.bottom[2],e.bottom[3])+" "+xy(e.bottom[0],e.bottom[1])+" "+xy(3,y0)+" Z"
                if let glass,let design=glass.side(role) {
                    let orb=try OpticalEye(h,role,rest,design)
                    marks.append(contentsOf:try orb.render(glass,plan:plan,aperture:aperture,lash:d));continue
                }
                marks.append(Self.mark(aperture,e.colors[0]))
                func value(_ x:Double,_ ctrl:[Double],_ ends:[Double]?=nil)->Double {
                    var lo=0.0,hi=1.0
                    func cubic(_ t:Double,_ a:Double,_ b:Double,_ c:Double,_ d:Double)->Double {let s=1-t;return s*s*s*a+3*s*s*t*b+3*s*t*t*c+t*t*t*d}
                    for _ in 0..<16 {let t=(lo+hi)*0.5;if cubic(t,3,ctrl[0],ctrl[2],97)<x {lo=t}else{hi=t}}
                    return cubic((lo+hi)*0.5,ends?[0] ?? y0,ctrl[1],ctrl[3],ends?[1] ?? y1)
                }
                let gx=50+Double(h.gazeX)*0.39,up=value(gx,e.top),low=value(gx,e.bottom)
                let restUp=value(gx,rest.top,rest.corners),restLow=value(gx,rest.bottom,rest.corners)
                let gy=restUp+(restLow-restUp)*(0.5+Double(h.gazeY)*0.0045),(_,w,hh)=h.axis(role)
                guard (low-up)*hh/100>=2.5 else {throw err}
                func disk(_ rad:Double,_ color:String)throws {
                    let r=rad*100,ry=r*w/hh,lo=max(3,gx-r),hi=min(97,gx+r)
                    var upper=[String](),lower=[String]()
                    for j in 0...32 {
                        let x=lo+(hi-lo)*(1-cos(.pi*Double(j)/32))*0.5
                        let span=ry*sqrt(max(0,1-pow((x-gx)/r,2)))
                        let top=max(value(x,e.top),gy-span),bottom=min(value(x,e.bottom),gy+span)
                        if bottom>=top {upper.append(xy(x,top));lower.append(xy(x,bottom))}
                    }
                    guard upper.count>=5 else {throw err}
                    marks.append(Self.mark("M "+(upper+lower.reversed()).joined(separator:" L ")+" Z",color))
                }
                try disk(e.radius,e.colors[1]);try disk(e.radius*e.pupil,e.colors[2])
                let strain=h.beat.map{Double((name=="left" ? $0.left:$0.right).lid)/100} ?? 0
                marks.append(Self.mark(d,e.colors[3],min(e.weight*(1+0.14*strain),w*0.12),[[0.12],[0.58,1,0.88,0.1]]))
            }
            try pen(nose,"nose")
            var nosePaths=Set([marks.last!.path ?? ""])
            for a in glass?.alae ?? [] {
                guard let w=a.width,w<=5,(2...6).contains(a.curve.count),a.pressure != nil,
                      a.curve.allSatisfy({row in stride(from:1,to:row.count,by:2).allSatisfy{row[$0]>=46}}) else {throw Problem("鼻翼只能是原鼻下半部的短压感线。")}
                try pen(a,"nose")
                guard let path=marks.last?.path,nosePaths.insert(path).inserted else {throw Problem("鼻翼不能重复原鼻线。")}
            }
            try pen(lip,"mouth")
            if let grade=glass?.lip {marks[marks.count-1]=try lipPaint(marks[marks.count-1],h,grade,plan:plan)}
            try pen(seam,"mouth")
            guard marks.count==h.count,let part=plan.parts.first(where:{$0.id==h.part}) else {throw err}
            let seams=(plan.seams ?? []).filter{$0.behind==h.part || $0.front==h.part}
            let anchors=seams.isEmpty ? nil:Dictionary(uniqueKeysWithValues:seams.map{($0.id,[$0.x,$0.y])})
            return .init(id:h.part,name:part.name,marks:marks,clip:marks[0].path,pivot:[Double(h.cx),Double(h.cy)],anchors:anchors)
        }
    }
}

extension ArtStudio {
    /// Repair the original artist's entire feature(s), not a fresh generic face. An
    /// approved controller can coordinate eyes, brows, nose and mouth in one transaction.
    struct HeadAdjustment:Decodable {
        struct Move:Decodable {let role:String,dx:Int,dy:Int,sx:Int,sy:Int}
        struct Tone:Decodable {let site:FaceLight.Site,gain:Int,edge:Int}
        struct OpticalGrade:Decodable {let material:String,gain:Int}
        let moves:[Move],observation:String
        var optical:[OpticalGrade]?=nil
        var tones:[Tone]?=nil
        static let contract="""
        Return {"observation":"specific relation to fix","moves":[{"role":"leftEye|rightEye|leftBrow|rightBrow|nose|mouth","dx":-2,"dy":1,"sx":96,"sy":103}]}. Coordinate ONE to SIX linked original groups, no redraw, no extra eyes. dx/dy are integer percentages of head width/height on its rolled axes, each ±8. Scale 82…118 percent about that feature's original projected centre. Choose only groups fitting the supplied 384px window. Preserve intended face tilt, expression, skin/head contour, pigment, pressure, gaze, occlusion, profile and identifying asymmetry. If evidence does not support a safe adjustment return an empty moves array; original will be retained, not approved. No absolute canvas coords. If a socket, bridge or under-lip lighting surface is linked to a group you select, use equal sx and sy; its original editable paint travels with the feature. Do not move anatomy as a substitute for lighting. To adjust an existing visible lighting surface, instead return "moves":[] and "tones":[{"site":"bridge","gain":114,"edge":-4}]. One or two actually visible and entirely local surfaces only; gain=65…145 percent of original opacity, edge=-10…10 percentage points on interior gradient stops (+ expands core, - softens it). No geometry, palette, temperature flip, replacement light or new paint. Never mix repair types. For a proven eye/lip material return moves:[] and optical:[{"material":"leftEye:iris","gain":112}], ONLY from the visible-material list. One or two materials; gain 65…140 excluding 100. For catch/tear it changes opacity; for sclera/iris/lip it changes the breadth of original colour stops without new pigments. No geometry or changing the gaze. Omit optical otherwise.
        """
        func apply(_ old:Draft,focus:Part)throws->Draft {
            var next=try applyToBlock(old,focus:focus)
            if let ref=old.faceSource?.neutral {
                var control=old
                try control.master.apply(ref,expectedID:ref.id,replacing:true)
                let moved=try applyToBlock(control,focus:focus)
                next.faceSource = .init(neutral:moved.master.block(for:ref.id),fringe:old.faceSource?.fringe,opticalMask:old.faceSource?.opticalMask)
            };return next
        }
        private func applyToBlock(_ old:Draft,focus:Part)throws->Draft {
            guard let h=old.headChart,h.part==focus.id else {throw Problem("没有属于本人物的构形记录。")};try h.check(old.plan)
            guard let block=old.master.block(for:h.part),block.marks.count==h.count,
                  AutomaticPortrait.note(observation),moves.count<=6,Set(moves.map(\.role)).count==moves.count,
                  [!moves.isEmpty,!(tones ?? []).isEmpty,!(optical ?? []).isEmpty].filter({$0}).count==1,
                  (tones ?? []).count<=2,(optical ?? []).count<=2 else {throw Problem("没有足够依据做安全的成组脸部修型。")}
            let roi=StudyWindow(focus:focus,width:old.kind.width,height:old.kind.height)
            var marks=block.marks;let theta=Double(h.roll)*Double.pi/180,co=cos(theta),si=sin(theta)
            let grades=optical ?? []
            guard Set(grades.map(\.material)).count==grades.count else {throw Problem("不能重复调同一个眼唇材质。")}
            for e in grades {
                guard let ids=h.opticalSlots[e.material],(65...140).contains(e.gain),e.gain != 100 else {throw Problem("眼唇局部色阶超出约定。")}
                for i in ids {
                    let m=marks[i];guard let path=m.path else {throw Problem("无法隔离原生眼唇笔迹。")}
                    let coords=path.split(separator:" ").compactMap{Double($0)}
                    guard coords.count>=6,coords.count%2==0,stride(from:0,to:coords.count,by:2).allSatisfy({j in
                        coords[j]>=Double(roi.x+1) && coords[j]<=Double(roi.x+roi.w-1) && coords[j+1]>=Double(roi.y+1) && coords[j+1]<=Double(roi.y+roi.h-1)
                    }) else {throw Problem("整块眼唇材质必须位于当前授权窗口。")}
                    if let ramp=m.gradient {
                        let stops=ramp.stops.map{NativeArtMaster.Stop(at:pow($0.at,100/Double(e.gain)),color:$0.color)}
                        marks[i] = .init(path:path,fill:m.fill,stroke:nil,width:nil,opacity:m.opacity,gradient:.init(kind:ramp.kind,from:ramp.from,to:ramp.to,radius:ramp.radius,stops:stops),brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
                    } else {
                        guard e.material.hasSuffix(":catch") || e.material.hasSuffix(":tear"),let alpha=m.opacity else {throw Problem("未找到实际的反射颜料。")}
                        marks[i] = .init(path:path,fill:m.fill,stroke:nil,width:nil,opacity:min(0.98,max(0.08,alpha*Double(e.gain)/100)),gradient:nil,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
                    }
                }
            }
            for t in tones ?? [] {
                guard let ix=h.relief?.sites.firstIndex(of:t.site),Set((tones ?? []).map(\.site)).count==tones?.count,
                      (65...145).contains(t.gain),(-10...10).contains(t.edge),t.gain != 100 || t.edge != 0 else {throw Problem("面部调光只能使用已存在的局部体积面。")}
                let i=h.reliefStart+ix,ink=marks[i]
                guard let source=ink.path,let g=ink.gradient,let opacity=ink.opacity,g.kind=="radial",g.stops.count==4 else {throw Problem("原面部体积笔迹不可可靠分离。")}
                let coords=source.split(separator:" ").compactMap{Double($0)}
                guard coords.count>=6,coords.count%2==0,stride(from:0,to:coords.count,by:2).allSatisfy({j in
                    coords[j]>=Double(roi.x+1) && coords[j]<=Double(roi.x+roi.w-1) && coords[j+1]>=Double(roi.y+1) && coords[j+1]<=Double(roi.y+roi.h-1)
                }) else {throw Problem("整个面部调光笔迹没有落进获准的局部窗口。")}
                let v=min(0.90,max(0.005,opacity*Double(t.gain)/100))
                var stops=g.stops
                for k in 1...2 {stops[k] = .init(at:stops[k].at+Double(t.edge)/100,color:stops[k].color)}
                guard stops[1].at>=0.05,stops[2].at<=0.95,(v != opacity || stops != g.stops) else {throw Problem("调光幅度超出原始渐变可用范围。")}
                marks[i] = .init(path:source,fill:ink.fill,stroke:nil,width:nil,opacity:v,gradient:.init(kind:g.kind,from:g.from,to:g.to,radius:g.radius,stops:stops),brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
            }
            for m in moves {
                guard m.role != "head",let slot=h.bands.first(where:{$0.role==m.role}),(-8...8).contains(m.dx),(-8...8).contains(m.dy),(82...118).contains(m.sx),(82...118).contains(m.sy),
                      m.dx != 0 || m.dy != 0 || m.sx != 100 || m.sy != 100 else {throw Problem("所选脸部笔组或改动幅度越界。")}
                let c=h.axis(m.role).0,tx=Double(m.dx*h.width)/100,ty=Double(m.dy*h.height)/100
                let relief=h.linkedRelief(m.role)
                let optical=h.optics?.side(m.role) != nil || (h.optics?.lipTone==true && m.role=="mouth")
                guard (relief.isEmpty && !optical) || m.sx==m.sy else {throw Problem("带眼窝、鼻梁或唇下体积的笔组只允许平移与等比缩放，以保留原光向。")}
                for i in Array(slot.range)+relief {
                    let ink=marks[i]
                    guard let src=ink.path,ink.brush==nil,ink.gradient==nil || relief.contains(i) || (optical && slot.range.contains(i)) else {throw Problem("无法可靠映射原始脸部笔迹。")}
                    let tokens=src.split(separator:" ");var j=0,out=[String]()
                    while j<tokens.count {
                        let op=String(tokens[j]);j+=1
                        guard let count=["M":1,"Q":2,"C":3,"L":1,"Z":0][op],j+count*2<=tokens.count else {throw Problem("非本机生成的脸部路径。")}
                        out.append(op)
                        for _ in 0..<count {
                            guard let x=Double(tokens[j]),let y=Double(tokens[j+1]),x.isFinite,y.isFinite else {throw Problem("脸部坐标无效。")};j+=2
                            let a=((x-c.x)*co+(y-c.y)*si)*Double(m.sx)/100+tx,b=(-(x-c.x)*si+(y-c.y)*co)*Double(m.sy)/100+ty
                            let p=Vec2(c.x+a*co-b*si,c.y+a*si+b*co),pad=max(1,(ink.width ?? 0)/2)
                            for v in [Vec2(x,y),p] {
                                guard v.x>=Double(roi.x)+pad,v.x<=Double(roi.x+roi.w)-pad,v.y>=Double(roi.y)+pad,v.y<=Double(roi.y+roi.h)-pad else {throw Problem("不能在获准的原尺寸窗口内完整改动这一组五官。")}
                            }
                            out.append(HeadDrawing.path(p))
                        }
                    }
                    let path=out.joined(separator:" ")
                    marks[i] = .init(path:path,fill:ink.fill,stroke:ink.stroke,width:ink.width,opacity:ink.opacity,gradient:ink.gradient,brush:nil,points:nil,pressure:nil,pathPressure:ink.pathPressure,spacing:nil,angle:nil,seed:nil)
                }
            }
            var next=old
            let changed=NativeArtMaster.Block(id:block.id,name:block.name,marks:marks,clip:block.clip,pivot:block.pivot,anchors:block.anchors)
            try next.master.apply(changed,expectedID:block.id,replacing:true)
            guard next.master.block(for:h.part)?.clip==block.clip,next.master.partIDs==old.master.partIDs,
                  next.master.partIDs.filter({$0 != h.part}).allSatisfy({next.master.block(for:$0)==old.master.block(for:$0)})
            else {throw Problem("修型不再只属于授权的脸部，无更改。")}
            return next
        }
    }

    /// Actual visible mark contribution, not a search for 'typical' anatomy by colour.
    /// Coordinates are measured from the current composite versus group ablation.
    struct HeadHit {let n:Int,x:Double,y:Double}
    static func headHit(_ all:[UInt8],_ off:[UInt8],w:Int,h:Int,chart:HeadChart)throws->HeadHit? {
        guard w>0,h>0,w<=1200,h<=1600,all.count==4*w*h,off.count==all.count else {throw Problem("面部实画对照尺寸不一致。")}
        let extent=hypot(Double(chart.width),Double(chart.height))*0.58+8
        let x0=max(0,Int((Double(chart.cx)-extent)*Double(w)/1200)),x1=min(w-1,Int((Double(chart.cx)+extent)*Double(w)/1200))
        let y0=max(0,Int((Double(chart.cy)-extent)*Double(h)/1600)),y1=min(h-1,Int((Double(chart.cy)+extent)*Double(h)/1600))
        guard x1>=x0,y1>=y0 else {return nil}
        var n=0,sx=0,sy=0
        for y in y0...y1 {if y%32==0 {try Task.checkCancellation()};for x in x0...x1 {
            let i=(y*w+x)*4
            if all[i+3]>80 && (0..<4).contains(where:{abs(Int(all[i+$0])-Int(off[i+$0]))>4}) {n+=1;sx+=x;sy+=y}
        }}
        guard n>=3 else {return nil}
        return .init(n:n,x:(Double(sx)/Double(n)+0.5)*1200/Double(w),y:(Double(sy)/Double(n)+0.5)*1600/Double(h))
    }
    static func headFaults(_ h:HeadChart,hits:[String:HeadHit])->[Int] {
        var bad=Set<Int>(),pupils=[(index:Int,u:Double,v:Double)]()
        let theta=Double(h.roll)*Double.pi/180,co=cos(theta),si=sin(theta)
        func local(_ x:Double,_ y:Double)->Vec2 {Vec2(x*co+y*si,-x*si+y*co)}
        for (i,b) in h.bands.enumerated() {
            let code=100+i,role=b.role
            guard let hit=hits[role] else {bad.insert(code);continue}
            if role=="head" {if hit.n<24 {bad.insert(code)};continue}
            let (c,w,height)=h.axis(role),p=local(hit.x-c.x,hit.y-c.y)
            guard abs(p.x)<w*0.59,abs(p.y)<height*0.63 else {bad.insert(code);continue}
            if role.hasSuffix("Eye"),(role=="leftEye" ? h.left:h.right) == .open {
                guard let pupil=hits[role+"Pupil"] else {bad.insert(code);continue}
                let v=local(pupil.x-c.x,pupil.y-c.y),u=v.x/w
                if abs(u-Double(h.gazeX)*0.0039)>0.19 || abs(v.y)>height*0.58 {bad.insert(code)}
                pupils.append((code,u,local(pupil.x-hit.x,pupil.y-hit.y).y/height))
            }
        }
        if pupils.count==2,(abs(pupils[0].u-pupils[1].u)>0.24 || abs(pupils[0].v-pupils[1].v)>0.35) {bad.formUnion(pupils.map(\.index))}
        if let l=hits["leftEye"],let r=hits["rightEye"] {
            let a=h.axis("leftEye").0,b=h.axis("rightEye").0,expected=local(b.x-a.x,b.y-a.y).x
            if local(r.x-l.x,r.y-l.y).x<0.50*expected {
                for (i,b) in h.bands.enumerated() where b.role.hasSuffix("Eye") {bad.insert(100+i)}
            }
        }
        // Straight-on, tilted and asymmetric faces keep the authored station order
        // along head Y, NOT screen Y. Never require brows or eyes to be mirror images.
        if let n=hits["nose"],let m=hits["mouth"],local(m.x-n.x,m.y-n.y).y < Double(h.height)*0.014,
           let k=h.bands.firstIndex(where:{$0.role=="mouth"}) {bad.insert(100+k)}
        for side in ["left","right"] {
            guard let eye=hits[side+"Eye"],let brow=hits[side+"Brow"],let k=h.bands.firstIndex(where:{$0.role==side+"Brow"}) else {continue}
            if let m=hits["mouth"],let i=h.bands.firstIndex(where:{$0.role=="mouth"}),local(m.x-eye.x,m.y-eye.y).y<Double(h.height)*0.055 {bad.insert(100+i)}
            if local(eye.x-brow.x,eye.y-brow.y).y < Double(h.height)*0.004 {bad.insert(100+k)}
        }
        return bad.sorted()
    }
}

extension ArtStudio {
    static func supportsHead(_ h:HeadChart,surface:[UInt8],w:Int,h height:Int)->Bool {
        guard (1...1200).contains(w),(1...1600).contains(height),surface.count==w*height*4 else {return false}
        func skin(_ p:Vec2)->Bool {
            let x=Int((p.x*Double(w)/1200).rounded()),y=Int((p.y*Double(height)/1600).rounded())
            return (0..<w).contains(x) && (0..<height).contains(y) && surface[(y*w+x)*4+3]>=210
        }
        // Broad crown, cheek and jaw stations without imposing any fixed chin taper.
        for v in [0.22,0.46,0.68,0.82] {
            let row=(-10...10).map{skin(h.skull(Double($0)/10,v))}
            if row.filter({$0}).count<5 {return false}
        }
        for b in h.bands where b.role != "head" {
            if !skin(h.axis(b.role).0) {return false}
        }
        return true
    }
}
