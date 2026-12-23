import Foundation

extension ArtStudio {
    /// One horizontal freshwater plane and three editable, LLM-authored terrain layers.
    /// Fixed level camera; depth is in decimetres and native drawing coordinates are 1600×900.
    struct Lake:Codable,Equatable {
        typealias RGB=Street.RGB
        struct Camera:Codable,Equatable {let eye:Int,focal:Int,center:Int,horizon:Int}
        struct Ridge:Codable,Equatable {let part:String,z:Int,xs:[Int],ys:[Int],lit:String,shade:String}
        struct Water:Codable,Equatable {let left:Int,right:Int,near:Int,far:Int,color:String,mix:Int}
        let camera:Camera,far:Ridge,middle:Ridge,bank:Ridge,water:Water,haze:String
        var wind:Wind? = nil // Absent in every previous calm-water master.
        enum Beyond {case air,underlay,bank,water}
        enum Domain {case air,openWater,terrain(Int),reflection(Int)}
        struct Probe {
            let key:String,part:String,ink:String,label:String,p:Vec2,normal:Vec2?,beyond:Beyond?,issue:Defect,domain:Domain
            var native:Street.Probe {.init(part:part,ink:ink,label:label,p:p,normal:normal)}
        }
        static let contract="""
        Original calm-lake mountain key art. Return a staged 1600x900 plan with exactly three editable semantic parts ordered far, middle, bank/water. Also return top-level lake: {"camera":{"eye":16,"focal":750,"center":800,"horizon":340},"haze":"#C9DCE0","far":{"part":"far","z":500,"xs":[-270,-210,-130,-62,-12],"ys":[0,48,103,55,0],"lit":"#A7C1C4","shade":"#9DB5BA"},"middle":{"part":"middle","z":260,"xs":[12,43,84,128,162],"ys":[0,30,63,33,0],"lit":"#789C8B","shade":"#52776C"},"bank":{"part":"bank","z":130,"xs":[-130,-119,-100,-89,-77],"ys":[0,23,43,22,0],"lit":"#798851","shade":"#354936"},"water":{"left":-290,"right":290,"near":24,"far":620,"color":"#284855","mix":32}}. Example only: author the composition, palette, irregular silhouettes and materials for the brief. Camera at (0,eye,0), looking along +Z; X,Z and elevation Y in decimetres. Each ridge has five increasing X landmarks, with highest at the centre and the feet on the lake level (Y=0). Register real coloured silhouette segments and lit/shade planes, left face lit from the same side for all three; not measuring dots or vector triangles as finished art. Keep the far ridge closer in value/colour to air and less contrasted than middle and bank. The bank part contains the still water and its two reflections FIRST, then the near bank; water must not paint over the visible source ridges. mix is water-base percentage of reflected pigment. Use separable visible sampled crests and reflections. The host projects, don't supply proof/seams/street. No arbitrary source pictures.
        """
        func project(_ x:Double,_ y:Double,_ z:Int,mirror:Bool=false)->Vec2 {
            let f=Double(camera.focal)/Double(z)
            return Vec2(Double(camera.center)+f*x,Double(camera.horizon)+f*(Double(camera.eye)-(mirror ? -y:y)))
        }
        /// A reflected ray through the virtual point (X,-Y,Z) must meet this particular lake.
        func onWater(_ p:Vec2)->Bool {
            let dy=p.y-Double(camera.horizon);guard dy>0 else{return false}
            let z=Double(camera.focal)*Double(camera.eye)/dy,x=(p.x-Double(camera.center))*z/Double(camera.focal)
            return (Double(water.near)...Double(water.far)).contains(z) && (Double(water.left)...Double(water.right)).contains(x)
        }
        func line(_ r:Ridge,_ mirror:Bool=false)->[Vec2] {zip(r.xs,r.ys).map{project(Double($0.0),Double($0.1),r.z,mirror:mirror)}}
        func blended(_ a:RGB,_ b:RGB)->RGB {
            func m(_ x:Int,_ y:Int)->Int {(x*(100-water.mix)+y*water.mix+50)/100}
            return .init(r:m(a.r,b.r),g:m(a.g,b.g),b:m(a.b,b.b))
        }
        func tone(_ ink:String)->String {
            guard let a=RGB.parse(ink),let b=RGB.parse(water.color) else{return ""}
            let c=blended(a,b);return String(format:"#%02X%02X%02X",c.r,c.g,c.b)
        }
        var sets:[Ridge] {[far,middle,bank]}
        var route:StudyGuide {
            let ns=[bank,middle,far].map{r->StudyGuide.Anchor in
                let v=line(r),p=(v[1]+v[2])*0.5
                return .init(part:r.part,ink:r.lit,x:Int((p.x/1.6).rounded()),y:Int((p.y/0.9).rounded()))
            }
            return .init(track:"route",nodes:ns)
        }
        var probes:[Probe] {baseProbes+windProbes}
        var baseProbes:[Probe] {
            var out=[Probe]()
            func patch(_ key:String,_ owner:String,_ ink:String,_ p:Vec2,_ label:String,_ issue:Defect,_ domain:Domain) {
                out.append(.init(key:key,part:owner,ink:ink,label:label,p:p,normal:nil,beyond:nil,issue:issue,domain:domain))
            }
            let top=sets.flatMap{line($0)}.map(\.y).min()!-30
            let bottom=max(line(far,true)[2].y,line(middle,true)[2].y)+38
            for (k,r) in [far,middle].enumerated() {
                let x=line(r)[2].x
                patch("air\(k)",far.part,haze,Vec2(x,top),"开阔雾天空",.contrast,.air)
                patch("water\(k)",bank.part,water.color,Vec2(x,bottom),"无倒影水面基色",.material,.openWater)
            }
            for (k,r) in sets.enumerated() {
                for mirrored in (k<2 ? [false,true]:[false]) {
                    let v=line(r,mirrored),owner=mirrored ? bank.part:r.part
                    let base="\(k)"+(mirrored ? "m":"s")
                    let domain:Domain=mirrored ? .reflection(k):.terrain(k)
                    for i in 0..<4 {
                        let ink=i<2 ? r.lit:r.shade,pigment=mirrored ? tone(ink):ink
                        let u=v[i+1]-v[i],dir=(mirrored ? -1.0:1.0)/max(0.001,hypot(u.x,u.y))
                        let n=Vec2(-u.y,u.x)*dir // points INTO the material, reversed for a reflection
                        for (j,t) in [0.33,0.67].enumerated() {
                            let outside:Beyond=mirrored ? .water:(k==0 ? .air:(k==1 ? .underlay:.bank))
                            out.append(.init(key:base+"e\(i)\(j)",part:owner,ink:pigment,label:mirrored ? "水中倒置的山脊边界":"山脊剪影内外",p:v[i]+u*t,normal:n,beyond:outside,issue:mirrored ? .registration:.silhouette,domain:domain))
                        }
                        let x=(Double(r.xs[i])+Double(r.xs[i+1]))/2,y=(Double(r.ys[i])+Double(r.ys[i+1]))*0.31
                        patch(base+"p\(i)",owner,pigment,project(x,y,r.z,mirror:mirrored),mirrored ? "对应山体色面的水中倒影":"山面统一受光与空气色",mirrored ? .material:.light,domain)
                    }
                }
            }
            return out
        }
        static func inside(_ p:Vec2,_ poly:[Vec2],margin:Double)->Bool {
            var odd=false
            for i in poly.indices {let a=poly[i],b=poly[(i+1)%poly.count]
                if p.distanceToSegment(a,b)<=margin {return true}
                if (a.y>p.y) != (b.y>p.y) && p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x {odd.toggle()}
            }
            return odd
        }
        func validate(_ plan:Plan)throws {
            let c=camera
            guard (8...40).contains(c.eye),(480...1250).contains(c.focal),(320...1280).contains(c.center),(180...620).contains(c.horizon),
                  plan.parts.map(\.id)==sets.map(\.part),Set(sets.map(\.part)).count==3,plan.street==nil,plan.seams?.isEmpty != false,
                  let air=RGB.parse(haze),let w=RGB.parse(water.color),(8...150).contains(water.near),(200...1800).contains(water.far),water.near<water.far,
                  (-950...850).contains(water.left),(-850...950).contains(water.right),water.left+30<water.right,(20...65).contains(water.mix) else {throw Problem("湖山稿需要独立远山、中山、近岸水面三层及有界水平湖面。")}
            var prevAir = -100.0,prevContrast = -10
            for (i,r) in sets.enumerated() {
                guard (50...1500).contains(r.z),r.xs.count==5,r.ys.count==5,r.xs.allSatisfy({(-1200...1200).contains($0)}),r.ys.allSatisfy({(0...360).contains($0)}),
                      zip(r.xs,r.xs.dropFirst()).allSatisfy({$0.1-$0.0>=3}),r.ys[0]==0,r.ys[4]==0,r.ys[1]>=8,r.ys[3]>=8,r.ys[2]>=max(r.ys[1],r.ys[3])+4,
                      let lit=RGB.parse(r.lit),let shade=RGB.parse(r.shade) else {throw Problem("每个地貌深度面须有五个有序高程点及可辨认的明暗面。")}
                let dist=Self.distance(lit,air),contrast=lit.value-shade.value
                guard contrast>=7,contrast>=prevContrast+5,dist>=prevAir+12 else {throw Problem("远山应更接近雾色且面内对比更低；近岸不能反而更灰平。")}
                prevAir=dist;prevContrast=contrast
                let v=line(r)
                guard v.allSatisfy({(16...1584).contains($0.x) && (16...884).contains($0.y)}),zip(v,v.dropFirst()).allSatisfy({$0.1.x-$0.0.x>=18}) else {throw Problem("山势超出画幅或色面窄到无法核验。")}
                if i<2 {for ink in [lit,shade] {let t=blended(ink,w);guard max(abs(t.r-w.r),max(abs(t.g-w.g),abs(t.b-w.b)))>=25 else {throw Problem("计划倒影和水色无法分辨，请重选水色或衰减。")}}}
            }
            guard far.z-middle.z>=30,middle.z-bank.z>=20 else {throw Problem("三层地貌缺少可分辨的真实深度。")}
            let base=baseProbes
            if let wind {try validateWind(wind,base:base)}
            let all=base+windProbes
            func visible(_ p:Vec2)->Bool {(16...1584).contains(p.x) && (16...884).contains(p.y)}
            for q in all {
                let checks=[q.p]+(q.normal.map{[q.p+$0*12,q.p-$0*12]} ?? [])
                guard checks.allSatisfy(visible) else {throw Problem("计划测点超出可测画幅："+q.label)}
                switch q.domain {
                case .openWater,.reflection:
                    guard checks.allSatisfy(onWater),!checks.contains(where:{Self.inside($0,line(bank),margin:4)}) else {throw Problem("倒影光线没有落到有效湖面，或被近岸遮住。")}
                    // A source mass above water or a closer virtual ridge cannot be seen THROUGH.
                    var occluders=[line(far),line(middle)]
                    if case .reflection(0)=q.domain {occluders.append(line(middle,true))}
                    if case .openWater=q.domain {occluders += [line(far,true),line(middle,true)]}
                    guard !occluders.contains(where:{poly in checks.contains(where:{Self.inside($0,poly,margin:3)})}) else {throw Problem("已登记倒影或水色样本被陆地/近处倒影遮住，请重新构图。")}
                case .air,.terrain:
                    let blockers:[Ridge]
                    switch q.domain {case .terrain(0):blockers=[middle,bank];case .terrain(1):blockers=[bank];case .air:blockers=sets;default:blockers=[]}
                    guard !blockers.contains(where:{r in checks.contains(where:{Self.inside($0,line(r),margin:3)})}) else {throw Problem("较近山脊挡住了需要可见的地貌或天空样本。")}
                }
            }
            try route.validate(.environment,plan.parts)
        }
        static func distance(_ a:RGB,_ b:RGB)->Double {hypot(hypot(Double(a.r-b.r),Double(a.g-b.g)),Double(a.b-b.b))}
        func sheet(_ id:String)->String {
            func fmt(_ p:Vec2)->String {"("+String(Int(p.x.rounded()))+","+String(Int(p.y.rounded()))+")"}
            var s="Native canvas, level horizon "+String(camera.horizon)+". Screen-space painted ridge guides (no dots/diagram): "
            for r in sets {s+=r.part+" "+line(r).map(fmt).joined(separator:" ")+"; "}
            if id==far.part {s+="Paint the full air backdrop within this layer; light from screen left."}
            if id==bank.part {
                s+="Paint lake only over the projected water extent, behind source ridge silhouettes, BEFORE adding bank. Exclude their above-water outlines from this frontmost water fill. Mirrored ridge outlines have DIFFERENT waterlines, NOT a flip about the sky horizon. "
                let shore=[project(Double(water.left),0,water.far),project(Double(water.right),0,water.far),project(Double(water.right),0,water.near),project(Double(water.left),0,water.near)]
                s+=" Water boundary polygon before canvas clipping "+shore.map(fmt).joined(separator:" ")+". Clip to the canvas before emitting paths. "
                for r in [far,middle] {s+=r.part+" water-contact y "+String(Int(project(0,0,r.z).y.rounded()))+"; mirror: "+line(r,true).map(fmt).joined(separator:" ")+"; left/right reflection pigments "+tone(r.lit)+"/"+tone(r.shade)+". "}
            }
            var areas=[String]()
            for probe in baseProbes where probe.part==id && probe.normal==nil {
                areas.append([probe.label,fmt(probe.p),probe.ink].joined(separator:" "))
            }
            s+="Selected actual tonal areas for this part (native pixels): "+areas.joined(separator:"; ")+". Build observed rock strata, uneven edges and surface detail around these witnesses, never draw a test chart."
            return s+windSheet(id)
        }
    }
}

extension ArtStudio.Lake {
    func observe(_ q:Probe,full:[UInt8],without:[UInt8],w:Int,h:Int)->RGB? {
        guard let result=ArtStudio.Street.evidence(q.native,full:full,without:without,w:w,h:h) else{return nil}
        guard let n=q.normal,let outside=q.beyond else{return result}
        func patch(_ p:Vec2,_ ink:String)->RGB? {
            let box=ArtStudio.Street.Probe(part:q.part,ink:ink,label:q.label,p:p,normal:nil)
            return ArtStudio.Street.evidence(box,full:full,without:without,w:w,h:h)
        }
        let out=q.p-n*12
        guard patch(q.p+n*12,q.ink) != nil else{return nil}
        func unchanged()->Bool {
            let x=Int((out.x*0.5).rounded()),y=Int((out.y*0.5).rounded())
            guard x>=2,y>=2,x+2<w,y+2<h else{return false}
            var ok=0
            for dy in -2...2 {for dx in -2...2 {let i=((y+dy)*w+x+dx)*4
                if full[i+3]>=224,(0..<4).allSatisfy({abs(Int(full[i+$0])-Int(without[i+$0]))<=2}) {ok+=1}
            }}
            return ok>=20
        }
        switch outside {
        case .air:return patch(out,haze)==nil ? nil:result
        case .water:return patch(out,water.color)==nil ? nil:result
        case .underlay:return unchanged() ? result:nil
        case .bank:return unchanged() || (onWater(out) && patch(out,water.color) != nil) ? result:nil
        }
    }
    /// Compare measured air, illuminated/shaded terrain, clean water and mirrored counterparts.
    /// Geometry/palette declarations alone never produce passing evidence.
    func relations(_ colors:[Int:RGB],probes ps:[Probe])->[Int] {
        let byKey=Dictionary(uniqueKeysWithValues:ps.enumerated().map{($0.element.key,$0.offset)})
        func color(_ key:String)->RGB? {byKey[key].flatMap{colors[$0]}}
        var failed=Set<Int>()
        func fail(_ key:String) {if let id=byKey[key] {failed.insert(id+3)}}
        func average(_ a:[RGB])->RGB {.init(r:a.map(\.r).reduce(0,+)/a.count,g:a.map(\.g).reduce(0,+)/a.count,b:a.map(\.b).reduce(0,+)/a.count)}
        if let a=color("air0"),let b=color("air1"),!a.near(b,32) {fail("air1")}
        if let a=color("water0"),let b=color("water1"),!a.near(b,32) {fail("water1")}
        var prevDist:Double?,prevDelta:Int?
        for k in 0..<3 {
            let base="\(k)s",keys=(0..<4).map{base+"p\($0)"},s=keys.compactMap(color)
            if s.count==4,let a=color("air0"),let b=color("air1") {
                let delta=average(Array(s.prefix(2))).value-average(Array(s.suffix(2))).value,dist=Self.distance(average(Array(s.prefix(2))),average([a,b]))
                if delta<4 || (prevDelta.map{delta<$0+3} ?? false) {fail(keys[2])}
                if prevDist.map({dist<$0+8}) ?? false {fail(keys[0])}
                prevDist=dist;prevDelta=delta
            } else {prevDist=nil;prevDelta=nil}
            guard k<2,let waterSample=color("water\(k)") else{continue}
            for j in 0..<4 {
                let key="\(k)mp\(j)"
                if let source=color(keys[j]),let reflected=color(key),!blended(source,waterSample).near(reflected,24) {fail(key)}
            }
        }
        failed.formUnion(windFaults(colors,probes:ps))
        return failed.sorted()
    }
    func finding(_ id:Int)->ArtStudio.Verdict? {
        let p=probes;guard id>=3,p.indices.contains(id-3) else{return nil};let q=p[id-3]
        return .init(approved:false,target:q.part,issue:q.issue,x:Int((q.p.x/16).rounded()),y:Int((q.p.y/9).rounded()),observation:q.label+"的实际层归属、内外边界或实测色调关系与湖山约定不符；修对应局部而非添加标点。")
    }
}
