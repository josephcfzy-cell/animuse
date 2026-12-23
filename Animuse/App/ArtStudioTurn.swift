import Foundation

/// Character sheets are new drawings, not affine transforms or inferred 3D.
enum ArtTurn {
    enum Angle:String,Codable,Hashable,CaseIterable { case front,quarter,profile,back
        var label:String { switch self {case .front:return "正面";case .quarter:return "三分之四";case .profile:return "侧面";case .back:return "背面"} }
        static func read(_ s:Substring) -> Self? {allCases.first{$0.label==s}}
    }
    struct Row:Codable { let id:String,x:Int,y:Int,direction:String }
    struct EyeSpan:Codable {
        let group:String,ink:String,x0:Int,y0:Int,x1:Int,y1:Int
        var ends:[Vec2] {[Vec2(Double(x0),Double(y0)),Vec2(Double(x1),Double(y1))]}
        var mid:Vec2 {(ends[0]+ends[1])*0.5}
        var length:Double {hypot(Double(x1)-Double(x0),Double(y1)-Double(y0))}
    }
    /// Explicit projected, visible eye ink spans and a nose mark, not an inferred head pose.
    struct Quarter:Codable {
        let near:EyeSpan,far:EyeSpan,noseGroup:String,noseInk:String,noseX:Int,noseY:Int
        static let contract="""
        For quarter target only ALSO return "quarter":{"near":{"group":"target part id","ink":"#RRGGBB","x0":420,"y0":490,"x1":453,"y1":490},"far":{same fields for the distinctly FORESHORTENED eye},"noseGroup":"target part id","noseInk":"#RRGGBB","noseX":500,"noseY":525}. Replace ALL examples with the true target layout. Integer canvas pixels. Each eye span is a narrow horizontal or slanted transect through the existing visible opaque solid pigment of that eye feature (e.g. contiguous iris/sclera); start and end just INSIDE its two edges, matching ink across the middle but not just beyond either end. Near span longer than far; nose lies below eyes and shifted toward the far eye from their midpoint. Use real feature pigments and paint, not guide dots or hidden layers. Both eyes must be visibly supported by the head. All other views omit quarter.
        """
        func validate(_ ids:Set<String>)throws {
            let spans=[near,far]
            func ink(_ s:String)->Bool {s.range(of:"^#[0-9a-fA-F]{6}$",options:.regularExpression) != nil}
            guard spans.allSatisfy({e in ids.contains(e.group) && ink(e.ink) && [e.x0,e.x1].allSatisfy{(0..<1200).contains($0)} && [e.y0,e.y1].allSatisfy{(0..<1600).contains($0)}}),
                  ids.contains(noseGroup),ink(noseInk),(0..<1200).contains(noseX),(0..<1600).contains(noseY),
                  (3...180).contains(far.length),(1.10...2.8).contains(near.length/max(0.01,far.length)) else {throw ArtStudio.Problem("三分之四正斜面须规划可见的近、远眼透视宽度和鼻部位置。")}
            let a=near.mid,b=far.mid,n=Vec2(Double(noseX),Double(noseY)),d=b-a
            let d2=d.x*d.x+d.y*d.y,rx=n.x-(a.x+b.x)/2,ry=n.y-(a.y+b.y)/2
            guard d2>near.length*near.length,abs(d.x)>abs(d.y),ry>1,(0.035...0.70).contains((rx*d.x+ry*d.y)/d2) else {throw ArtStudio.Problem("双眼基线或鼻尖的近远侧倾向与三分之四构图不符。")}
        }
        func guide()throws->String {
            "Exact target-view eye cross-sections and nose in canvas pixels (keep their actual visible pigment; no guide dots): "+String(decoding:try JSONEncoder().encode(self),as:UTF8.self)
        }
        func verify(_ stack:Stack,head:String)throws {
            var budget=1_200_000
            func visible(_ p:Vec2,_ id:String,_ ink:String)throws->Bool {
                for row in stack.sheets.reversed() where row.bounds.contains(p) {
                    func covers(_ plane:Plane)throws->Bool {
                        guard plane.bounds.contains(p) else{return false}
                        budget-=plane.loops.reduce(1){$0+$1.count}
                        guard budget>=0 else {throw ArtStudio.Problem("眼部颜料遮挡核验超出本机预算。")}
                        return plane.covers(p)
                    }
                    if let clip=row.clip,try !clip.contains(where:covers) {continue}
                    if let plane=try row.ink.reversed().first(where:covers) {return row.id==id && plane.paint?.near(Paint(ink))==true}
                }
                return false
            }
            guard let box=stack.sheets.first(where:{$0.id==head})?.bounds else {throw ArtStudio.Problem("无目标头部外框。")}
            for e in [near,far] {
                let a=e.ends[0],b=e.ends[1],d=b-a
                for f in [0.0,0.25,0.5,0.75,1.0] {let point=a+d*f
                    guard box.contains(point),try visible(point,e.group,e.ink) else {throw Fault(id:e.group,note:"三分之四眼部横截线没有所声明的可见颜料；检查遮挡、透视与端点。")}
                }
                let beyond=max(2.0/e.length,0.15)
                guard try !visible(a-d*beyond,e.group,e.ink),try !visible(b+d*beyond,e.group,e.ink) else {throw Fault(id:e.group,note:"声明的眼宽落在一整块颜料内部，未核实真实近远眼边界。")}
            }
            let nose=Vec2(Double(noseX),Double(noseY))
            guard box.contains(nose),try visible(nose,noseGroup,noseInk) else {throw Fault(id:noseGroup,note:"目标头部的鼻尖偏移缺少可见颜料承托。")}
            let step=max(3.0,min(10.0,far.length*0.3))
            let offsets=[Vec2(step,0),Vec2(-step,0),Vec2(0,step),Vec2(0,-step)]
            let edge=try offsets.contains {offset in try !visible(nose+offset,noseGroup,noseInk)}
            guard edge else {throw Fault(id:noseGroup,note:"鼻尖检查点落在一片均匀颜料里，不能证明五官转折。")}
        }
    }
    struct Layout:Codable {
        let head:String,coat:String,rows:[Row]
        var seams:[NativeArtSeam]?=nil
        var quarter:Quarter?=nil
        var badgeLock:Bool?=nil // host opt-in only when the canonical source actually exposes a distinct garment badge
        static let contract="""
        Redesign this ORIGINAL CHARACTER at the specified angle, not by copying or flipping its paths. Return JSON only:
        {"head":"source head/hair part id","coat":"source main costume/torso id","rows":[{"id":"existing semantic id","x":50,"y":35,"direction":"target landmarks in pixels, visible shape, local registration and line of sight"}]}.
        Keep the two DISTINCT named identity anchors visible. Give each visible part once, back to front; omit hidden face features in a rear view. IDs and names identify existing parts; change depth order and redraw clothing seams, nose/ear/hair silhouette and costume folds for the angle. For previously unseen details only, one extra id is allowed: front-features, quarter-features, profile-features or back-details according to target. Preserve body proportions, key colours and costume design against the measurements. Do not repeat a front-facing pair of eyes in profile. For registered contacts between parts that are BOTH still visible, keep their existing seam id and partners, but solve new screen (x,y) and paint order for the target pose. Do not copy original coordinates. Report "seams":[{"id":"strap-grip","behind":"strap","front":"hand","x":545,"y":530,"radius":3}] in integer canvas pixels, radius 2–12, placed inside BOTH painted footprints; behind must come before front in rows. Omit an old seam only if a partner was hidden. Add genuinely new visible contacts if needed. No file references, code, rig duplication or claim that this transforms a 3D person.
        """
        func plan(_ source:ArtStudio.Draft,target:Angle)throws->ArtStudio.Plan {
            let ids=Set(source.master.partIDs), extra=Self.extra(target)
            guard (2...16).contains(rows.count),head != coat,ids.contains(head),ids.contains(coat),
                  rows.contains(where:{$0.id==head}),rows.contains(where:{$0.id==coat}),
                  Set(rows.map(\.id)).count==rows.count,
                  rows.allSatisfy({ids.contains($0.id) || $0.id==extra}) else {throw ArtStudio.Problem("转面没有保留可核对的头部、衣装，或添加了未经规划的部件。")}
            let headLabel=source.plan.parts.first{$0.id==head}.map{($0.id+" "+$0.name).lowercased()} ?? ""
            let coatLabel=source.plan.parts.first{$0.id==coat}.map{($0.id+" "+$0.name).lowercased()} ?? ""
            guard ["head","face","hair","fringe","头","面部","脸","发"].contains(where:headLabel.contains),
                  ["coat","jacket","torso","tunic","robe","suit","dress","shirt","outfit","vest","garment","uniform","衣","装","袍","裙","躯干","夹克","盔甲"].contains(where:coatLabel.contains)
            else {throw ArtStudio.Problem("母版缺少可辨认的头部/衣装分件名称；不把任意两个色块认作同一角色。")}
            let parts=try rows.map{ row->ArtStudio.Part in
                let old=source.plan.parts.first{$0.id==row.id}
                if target == .back && Self.faceDetail(row.id,old?.name ?? "") {throw ArtStudio.Problem("背面仍包含前脸独立五官，未发布。")}
                return .init(id:row.id,name:old?.name ?? target.label+"细节",direction:row.direction,x:row.x,y:row.y)
            }
            let kept=Set(rows.map(\.id)), proposed=seams ?? []
            if badgeLock==true {
                guard [.front,.quarter].contains(target),kept.contains("identity-mark"),ids.contains("identity-mark"),head != "identity-mark",coat != "identity-mark" else {throw ArtStudio.Problem("已核验的衣装身份标记必须保留原独立部件。")}
            }
            if target == .quarter {guard let quarter else {throw ArtStudio.Problem("三分之四转面缺少近远眼/鼻部实画核验计划。")};try quarter.validate(kept)}
            else if quarter != nil {throw ArtStudio.Problem("非三分之四目标不能附加该视角的眼鼻核验。")}
            for original in source.plan.seams ?? [] {
                let match=proposed.first(where:{$0.id==original.id})
                if kept.contains(original.behind),kept.contains(original.front) {
                    guard let match,Set([match.behind,match.front])==Set([original.behind,original.front]) else {throw ArtStudio.Problem("转面遗漏接点或更换接点的部件："+original.id)}
                } else if match != nil {throw ArtStudio.Problem("不能把被遮挡的接点 ID 用在另一对部件。")}
            }
            let p=ArtStudio.Plan(name:String(source.plan.name.prefix(16))+" · "+target.label,
                                 look:source.plan.look,palette:source.plan.palette,parts:parts,seams:seams)
            try p.validate(staged:true,canvas:(source.master.width,source.master.height)); return p
        }
        static func extra(_ a:Angle)->String {switch a {case .front:return "front-features";case .profile:return "profile-features";case .back:return "back-details";case .quarter:return "quarter-features"}}
        static func faceDetail(_ id:String,_ name:String)->Bool {
            let token=id.lowercased().split(separator:"-")
            return token.contains(where:{["eye","eyes","iris","irises","gaze","brow","brows","mouth","lips"].contains(String($0))}) ||
                ["五官","前脸细节","眼神","眼睛","眼线","眼眉","瞳孔","嘴唇"].contains(where:name.contains)
        }
    }

    struct Paint:Hashable {let r:Int,g:Int,b:Int
        init(_ raw:String){let c=HexColor.parse(raw);r=Int((c.r*255).rounded());g=Int((c.g*255).rounded());b=Int((c.b*255).rounded())}
        var hex:String {String(format:"#%02X%02X%02X",r,g,b)}
        func near(_ o:Self)->Bool {let x=r-o.r,y=g-o.g,z=b-o.b;return x*x+y*y+z*z<=62*62}
    }
    /// Bounded native vector occupancy probes. Ignore hairline ink for identity anchors;
    /// use the topmost sufficiently opaque fill at actual sampled positions, including masks.
    /// This is NOT a semantic face recognizer or a substitute for the Metal/visual review.
    struct Plane {
        let bounds:Rect, loops:[[Vec2]],paint:Paint?,stroke:Double
        func covers(_ p:Vec2)->Bool {
            guard bounds.contains(p) else{return false}
            if stroke>0 {return loops.contains{loop in zip(loop,loop.dropFirst()).contains{p.distanceToSegment($0.0,$0.1)<=stroke/2}}}
            var w=0
            for loop in loops where loop.count>=3 {
                var a=loop.last!
                for b in loop {
                    if a.y<=p.y && b.y>p.y || a.y>p.y && b.y<=p.y {
                        let side=(b.x-a.x)*(p.y-a.y)-(b.y-a.y)*(p.x-a.x)
                        if a.y<=p.y && side>0 {w+=1};if a.y>p.y && side<0 {w-=1}
                    }
                    a=b
                }
            }
            return w != 0
        }
    }
    struct Stack {
        struct Sheet {let id:String,bounds:Rect,ink:[Plane],clip:[Plane]?}
        let sheets:[Sheet]
        init(_ master:NativeArtMaster)throws {
            let native=try master.project()
            var count=0
            func planes(_ layer:Layer)throws->[Plane] {
                var result=[Plane]()
                for sh in layer.art?.shapes ?? [] {
                    // Do not count a gradient's hidden fallback pigment as a visible local colour.
                    // Translucent/gradient appearances are deliberately not a positive identity.
                    guard sh.opacity>0.025 else {continue}
                    let loops=HTMExport.flatten(sh.commands);count += loops.reduce(0){$0+$1.count}
                    guard count <= 110_000 else {throw ArtStudio.Problem("当前画稿超出转面轮廓核验预算，未冒充核验通过。")}
                    let box=VectorArt.computeBounds([sh]),alpha=HexColor.parse(sh.fillHex).a*sh.opacity
                    if sh.commands.contains(.close), sh.gradient != nil || alpha>0.025 {
                        result.append(Plane(bounds:box,loops:loops,paint:sh.gradient==nil && alpha>=0.82 ? Paint(sh.fillHex) : nil,stroke:0))
                    }
                    if let color=sh.strokeHex,sh.strokeWidth>0,HexColor.parse(color).a*sh.opacity>0.025 {
                        // Ink can obscure an underlying colour but cannot alone certify a costume.
                        result.append(Plane(bounds:box.insetBy(-sh.strokeWidth/2,-sh.strokeWidth/2),loops:loops,paint:nil,stroke:sh.strokeWidth))
                    }
                }
                return result
            }
            var built=[Sheet]()
            for l in native.layers where l.visible {
                guard let tag=l.tags.first(where:{$0.hasPrefix("art-part:")}) else {continue}
                let clip=try l.maskLayerID.flatMap{id in try native.layers.first(where:{$0.id==id}).map{try planes($0)}}
                built.append(.init(id:String(tag.dropFirst(9)),bounds:l.bounds,ink:try planes(l),clip:clip))
            }
            sheets=built
        }
        struct Sample {let box:Rect,shape:[Bool],colors:[Paint:Int]
            var dominant:[Paint] {colors.sorted{a,b in a.value==b.value ? a.key.hex<b.key.hex : a.value>b.value}.prefix(4).map(\.key)}
            var count:Int {colors.values.reduce(0,+)}
            var edges:String {
                [2,5,8].map{ y in let cells=(0..<12).filter{shape[y*12+$0]};return "\(y):\(cells.first ?? -1)..\(cells.last ?? -1)" }.joined(separator:",")
            }
        }
        func sample(_ id:String)throws->Sample {
            guard let own=sheets.first(where:{$0.id==id}),own.bounds.width>=5,own.bounds.height>=5 else {throw ArtStudio.Problem("身份部件过小或不可见。")}
            let b=own.bounds;var bits=[Bool](),colors=[Paint:Int]()
            for y in 0..<12 {for x in 0..<12 {
                let p=Vec2(b.minX+b.width*(Double(x)+0.5)/12,b.minY+b.height*(Double(y)+0.5)/12)
                var hit=false
                for layer in sheets.reversed() where layer.bounds.contains(p) {
                    if let m=layer.clip,!m.contains(where:{$0.covers(p)}) {continue}
                    guard let plane=layer.ink.reversed().first(where:{$0.covers(p)}) else{continue}
                    if layer.id==id,let color=plane.paint {hit=true;colors[color,default:0]+=1}
                    break
                }
                bits.append(hit)
            }}
            guard colors.values.reduce(0,+)>=13 else {throw ArtStudio.Problem("无法从画面确认部件 \(id) 的可见颜料与轮廓（仅接受足够大的实色区域）。")}
            return .init(box:b,shape:bits,colors:colors)
        }
    }
    // Positive evidence from BOTH canonical and target documents. Count only the actual
    // topmost solid badge pixels that differ from the directly underlying garment paint;
    // a detached sticker, colour name, hidden mark, or bare rectangle bounds do not count.
    struct Badge {
        let x:Double,y:Double,area:Double,bits:[Bool],pigments:[Paint:Int]
        var swatches:[Paint] {pigments.keys.sorted{a,b in let i=pigments[a]!,j=pigments[b]!;return i==j ? a.hex<b.hex:i>j}}
        var guide:String {"Source identity-mark on coat: normalized horizontal offset from middle "+String(Int(x*100))+"%; height from top "+String(Int(y*100))+"%; visible contrast colours "+swatches.prefix(3).map(\.hex).joined(separator:",")+". Preserve its garment side, relative height, silhouette and dominant contrast. Do not mirror the mark or redraw it as a loose prop."}
        func agrees(_ b:Self)->Bool {
            guard bits.count==144,b.bits.count==144,x*b.x>0,abs(x)>=0.075,abs(b.x)>=0.035,abs(y-b.y)<=0.18,area>0,
                  (0.32...2.8).contains(b.area/area),let old=swatches.first,let now=b.swatches.first,old.near(now) else {return false}
            let intersection=zip(bits,b.bits).filter{$0.0 && $0.1}.count,union=zip(bits,b.bits).filter{$0.0 || $0.1}.count
            guard union>0,Double(intersection)/Double(union)>=0.46 else{return false}
            let total=pigments.values.reduce(0,+),newTotal=b.pigments.values.reduce(0,+)
            // An important secondary pigment cannot be replaced by one stray pixel.
            return swatches.prefix(3).allSatisfy {ink in
                (pigments[ink] ?? 0)*5<total || b.pigments.filter{ink.near($0.key)}.values.reduce(0,+)*10>=newTotal
            }
        }
    }
    static func measureBadge(_ stack:Stack,coat:String)throws->Badge {
        guard let row=stack.sheets.first(where:{$0.id=="identity-mark"}),let body=stack.sheets.first(where:{$0.id==coat}),row.id != body.id,
              row.bounds.width>=5,row.bounds.height>=5,body.bounds.width>=10,body.bounds.height>=10 else {throw ArtStudio.Problem("无足够大的独立衣装身份标记。")}
        var budget=1_200_000,bits=[Bool](),colors=[Paint:Int](),x=0.0,y=0.0,count=0
        for j in 0..<12 {for i in 0..<12 {
            let p=Vec2(row.bounds.minX+row.bounds.width*(Double(i)+0.5)/12,row.bounds.minY+row.bounds.height*(Double(j)+0.5)/12)
            func covers(_ plane:Plane)throws->Bool {
                guard plane.bounds.contains(p) else{return false}
                budget-=plane.loops.reduce(1){$0+$1.count}
                guard budget>=0 else {throw ArtStudio.Problem("身份标记对照超出本机几何预算。")}
                return plane.covers(p)
            }
            var top:Paint?,confirmed=false
            for layer in stack.sheets.reversed() where layer.bounds.contains(p) {
                if let clip=layer.clip,try !clip.contains(where:covers) {continue}
                guard let hit=try layer.ink.reversed().first(where:covers) else {continue}
                guard let color=hit.paint else {break}
                if let marker=top {
                    if layer.id==coat && !marker.near(color) {confirmed=true;colors[marker,default:0]+=1;x+=p.x;y+=p.y;count+=1}
                    break
                }
                guard layer.id==row.id else {break};top=color
            }
            bits.append(confirmed)
        }}
        guard count>=13 else {throw ArtStudio.Problem("身份标记没有足够可见且与实际衣料形成对比的像素。")}
        let cx=(x/Double(count)-body.bounds.center.x)/body.bounds.width,cy=(y/Double(count)-body.bounds.minY)/body.bounds.height
        guard abs(cx)>=0.035,abs(cx)<=0.55,(0...1).contains(cy) else {throw ArtStudio.Problem("身份标记缺少可辨认的衣装侧别或高度。")}
        return Badge(x:cx,y:cy,area:Double(count)/144*row.bounds.width*row.bounds.height/(body.bounds.width*body.bounds.height),bits:bits,pigments:colors)
    }
    static func inputs(_ source:ArtStudio.Draft,_ angle:Angle,stack:Stack,part:String?=nil)throws->String {
        var out=["Original \(angle.rawValue) model-authored sheet, canonical identity: "+source.plan.name,
                 "Art direction: "+source.plan.look,"Design palette: "+source.plan.palette.joined(separator:",")];
        for s in source.plan.seams ?? [] where part==nil || s.behind==part || s.front==part {
            out.append("Original registered contact \(s.id): \(s.behind) behind \(s.front); source-only pixel (\(s.x),\(s.y)), r=\(s.radius). Recompute from target anatomy and paint order; do not reuse the source pixel by default.")
        }
        for p in source.plan.parts where part==nil || p.id==part {
            guard let block=source.master.block(for:p.id),let native=stack.sheets.first(where:{$0.id==p.id}) else {continue}
            let b=native.bounds
            var row="\(p.id) \(p.name), measured bounds [\(Int(b.minX)),\(Int(b.minY)),\(Int(b.maxX)),\(Int(b.maxY))], original part intent: \(p.direction.prefix(230))."
            if let sample=try? stack.sample(p.id) {row+=" Visible pigments: "+sample.dominant.map(\.hex).joined(separator:",")+"; silhouette cross-sections in local 12x12 grid "+sample.edges+"."}
            let traces=block.marks.compactMap(\.path).prefix(part==nil ? 1 : 5).map{String($0.prefix(part==nil ? 110 : 360))}
            out.append(row+" Source contour excerpts (reconstruct, do not copy): "+traces.joined(separator:" | "))
        }
        return out.joined(separator:"\n")
    }
    struct Fault:LocalizedError {
        let id:String,note:String
        var errorDescription:String? {note}
    }
    static func approve(source:Stack,angle:Angle,target:Angle,layout:Layout,master:NativeArtMaster)throws {
        guard target != angle else {throw ArtStudio.Problem("相同视角不是转面。")}
        let other=try Stack(master)
        if target == .quarter {guard let q=layout.quarter else {throw ArtStudio.Problem("未取得三分之四眼鼻结构。")};try q.validate(Set(master.partIDs));try q.verify(other,head:layout.head)}
        if layout.badgeLock==true {
            guard [.front,.quarter].contains(angle),[.front,.quarter].contains(target) else {throw ArtStudio.Problem("该角度不能核验身份标记的同侧投影。")}
            let original=try measureBadge(source,coat:layout.coat)
            guard let current=try? measureBadge(other,coat:layout.coat),original.agrees(current) else {throw Fault(id:"identity-mark",note:"与原创母版相比，衣装标记的真实承托/侧别、颜色、局部形状、相对高度或面积不符。"+original.guide)}
        }
        let base=try [source.sample(layout.head),source.sample(layout.coat)]
        let made=try [layout.head,layout.coat].map{id in do{return try other.sample(id)} catch {throw Fault(id:id,note:"转面中的身份部件 "+id+" 没有足够可见原色与轮廓。")}}
        func ratio(_ a:Double,_ b:Double)->Double {a/max(0.001,b)}
        func silhouette(_ a:[Bool],_ b:[Bool],mirror:Bool)->Double {
            let distance=a.indices.filter{i in a[i] != b[mirror ? (i/12)*12+11-i%12 : i]}.count
            return Double(distance)/Double(a.count)
        }
        for (i,pair) in zip(base,made).enumerated() {
            let (a,b)=pair
            let old=a.dominant,now=b.colors
            let retained=now.filter{key,_ in old.contains(where:{$0.near(key)})}.values.reduce(0,+)
            guard Double(retained)/Double(b.count)>=0.48,
                  let dominant=old.first,b.dominant.contains(where:{$0.near(dominant)}) else {throw Fault(id:i==0 ? layout.head : layout.coat,note:"主要可见色样与对应母版部件不符，未另存为同一角色。")}
        }
        let reference=base[1].box,coat=made[1].box
        let refHeight=ratio(base[0].box.height,reference.height),newHeight=ratio(made[0].box.height,coat.height)
        let gap0=(reference.center.y-base[0].box.center.y)/reference.height,gap1=(coat.center.y-made[0].box.center.y)/coat.height
        guard gap0>0,gap1>0,(0.70...1.45).contains(ratio(newHeight,refHeight)),abs(gap0-gap1)<=0.37 else {throw Fault(id:layout.head,note:"头身相对比例或服装位置与母版冲突。")}
        // Reject identical drawings and horizontal flips. Normalization also rejects merely scaling/moving the same shapes.
        let diff=(0...1).map{i in min(silhouette(base[i].shape,made[i].shape,mirror:false),silhouette(base[i].shape,made[i].shape,mirror:true))}
        guard diff.max()!>=0.085 else {throw Fault(id:layout.head,note:"新视图只像是复制、缩放或翻转，缺少可核验的重新设计轮廓。")}
        if target == .profile && angle == .front || target == .front && angle == .profile {
            let w=ratio(ratio(coat.width,coat.height),ratio(reference.width,reference.height))
            guard target == .profile ? w<0.95 : w>1.05 else {throw Fault(id:layout.coat,note:"正侧转面没有可核验的肩身透视收放。")}
        }
    }
}
