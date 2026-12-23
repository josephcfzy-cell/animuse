import Foundation

// Bounded art direction for one static wind patch, not a fluid or vegetation simulator.
// Coordinates of named material accents live on the same world-space near ridge as the source.
extension ArtStudio.Lake {
    struct Wind:Codable,Equatable {
        struct Accent:Codable,Equatable {let x:Int,y:Int,lit:String,shade:String}
        let reach:Int,rock:Accent,crown:Accent
        static let contract="""
        Also supply lake.wind, e.g. {"reach":30,"rock":{"x":-111,"y":9,"lit":"#AD906C","shade":"#57463D"},"crown":{"x":-96,"y":9,"lit":"#ABC378","shade":"#344D43"}}. These are model-authored choices, not mandatory placements: choose two well-separated anchors inside the visible bank polygon, sufficiently far from crest, water and other sampling areas. x/y are world X/elevation on the near bank at its locked Z, NOT pixels. Keep this bank big enough. Show a diagonal bedding seam in a real rock and a rounded mass of vegetation lit from upper left with a soft halftone (not icons). Leave room for the host's 3x3 rock and 3x5 canopy footprint. Middle reflected lit/shade facets need a pronounced hue/value separation even after mixing with water. Model the two wind bands on the MIDDLE reflection as opposite lateral offsets of its actual pigment boundary, not horizontal white dashes or moving the ridge. reach=24..36 native pixels. Outside these two narrow belts the calm reflection anchors still apply. Still frame, no wave simulation, no new parts or supplied proof.
        """
    }
    // Two short bands move the internal reflection seam in opposite directions. Keep their
    // wings inside this reflected mass; the source ridge, shore and outer envelope stay locked.
    func windCenters()->[Vec2] {
        let p=line(middle,true)[2],waterline=project(0,0,middle.z).y
        return [0.30,0.58].map{Vec2(p.x,waterline+(p.y-waterline)*$0)}
    }
    func accentCenter(_ a:Wind.Accent)->Vec2 {project(Double(a.x),Double(a.y),bank.z)}
    func windTone(_ a:Wind.Accent,_ t:Double)->String {
        guard let l=RGB.parse(a.lit),let s=RGB.parse(a.shade) else{return ""}
        func c(_ x:Int,_ y:Int)->Int {Int((Double(x)+(Double(y)-Double(x))*t).rounded())}
        return String(format:"#%02X%02X%02X",c(l.r,s.r),c(l.g,s.g),c(l.b,s.b))
    }
    var windProbes:[Probe] {
        guard let w=wind else{return []}
        var list=[Probe]()
        func add(_ key:String,_ p:Vec2,_ pigment:String,_ label:String,_ issue:ArtStudio.Defect,_ domain:Domain) {
            list.append(.init(key:key,part:bank.part,ink:pigment,label:label,p:p,normal:nil,beyond:nil,issue:issue,domain:domain))
        }
        for (i,p) in windCenters().enumerated() {
            let d=Double(w.reach),shift=i==0 ? d : -d
            for (row,dy) in [-18.0,0,18].enumerated() {
                // Four stations, including both undisturbed flanks. The neighbouring rows must
                // still split at the original junction; moving the entire reflection fails.
                for (j,x) in [-d-10,-d*0.5,d*0.5,d+10].enumerated() {
                    let lit=x<(row==1 ? shift:0)
                    add("gust\(i)\(row)\(j)",p+Vec2(x,dy),tone(lit ? middle.lit:middle.shade),lit ? "风带倒影·承接亮面":"风带倒影·承接暗面",.registration,.reflection(1))
                }
            }
        }
        let stone=accentCenter(w.rock),leaves=accentCenter(w.crown)
        for (i,x) in [-22.0,0,22].enumerated() {for (j,y) in [-14.0,0,14].enumerated() {
            let p=stone+Vec2(x,-x*0.45+y)
            add("rock\(i)\(j)",p,j==1 ? w.rock.shade:w.rock.lit,"斜向岩层暗缝与相邻石面",.material,.terrain(2))
        }}
        // Sample across a curved terminator rather than accepting a hard division or flat fill.
        for (i,y) in [-12.0,0,12].enumerated() {for (j,x) in [-20.0,-10,0,10,20].enumerated() {
            let bow=5*(1-y*y/144)
            add("crown\(i)\(j)",leaves+Vec2(x+bow-y*0.25,y),windTone(w.crown,Double(j)/4),"树冠弧形柔光转面",.light,.terrain(2))
        }}
        return list
    }
    func validateWind(_ w:Wind,base:[Probe])throws {
        func accent(_ a:Wind.Accent,_ span:Int)->Bool {
            guard (-1200...1200).contains(a.x),(0...360).contains(a.y),let l=RGB.parse(a.lit),let s=RGB.parse(a.shade) else{return false}
            return l.value-s.value>=span
        }
        guard (24...36).contains(w.reach),accent(w.rock,36),accent(w.crown,64),
              let l=RGB.parse(tone(middle.lit)),let s=RGB.parse(tone(middle.shade)),l.value-s.value>=22,
              (windCenters()[1].y-windCenters()[0].y)>=50 else {
            throw ArtStudio.Problem("两条风带需足够高的中景倒影和可辨的实画明暗；岩面与树冠需要可测的色阶。")
        }
        let land=line(bank),waterShape=line(middle,true)
        let fixed=base.flatMap{q->[Vec2] in guard let n=q.normal else{return [q.p]};return [q.p,q.p+n*12,q.p-n*12]}
        func interior(_ p:Vec2,_ polygon:[Vec2])->Bool {
            Self.inside(p,polygon,margin:0) && polygon.indices.allSatisfy{i in p.distanceToSegment(polygon[i],polygon[(i+1)%polygon.count])>9}
        }
        let probes=windProbes,rocks=probes.filter{$0.key.hasPrefix("rock")},crowns=probes.filter{$0.key.hasPrefix("crown")}
        guard rocks.allSatisfy({a in crowns.allSatisfy({b in hypot(a.p.x-b.p.x,a.p.y-b.p.y)>22})}) else {throw ArtStudio.Problem("两处近岸材质面积重叠。")}
        for q in probes {
            let p=q.p
            guard (16...1584).contains(p.x),(16...884).contains(p.y),fixed.allSatisfy({hypot($0.x-p.x,$0.y-p.y)>13}) else {throw ArtStudio.Problem("风带或近岸材质与保留测点重叠。")}
            if case .reflection=q.domain {
                guard interior(p,waterShape),[-7.0,7].allSatisfy({dx in [-7.0,7].allSatisfy{dy in onWater(p+Vec2(dx,dy))}}) else {throw ArtStudio.Problem("风带不完全位于中山倒影与有限湖面内。")}
            } else if !interior(p,land) {throw ArtStudio.Problem("材质色阶超出近岸可见范围。")}
        }
    }
    func windSheet(_ id:String)->String {
        guard id==bank.part,let w=wind else{return ""}
        func at(_ p:Vec2)->String {"("+String(Int(p.x.rounded()))+","+String(Int(p.y.rounded()))+")"}
        let centers=windCenters()
        return " Paint two local horizontal wind lanes INSIDE the middle reflection. Ordinary wet lit/shaded junction is x="+String(Int(centers[0].x.rounded()))+"; at "+at(centers[0])+" push that colour boundary RIGHT "+String(w.reach)+"px; at "+at(centers[1])+" pull it LEFT the same amount. The full displaced colour remains visible at y ±5px; taper back to the original split by y ±13px. Never translate the outline, the whole reflection, or the shore. Keep wing pigments. Do not overlay formulaic white lines. At "+at(accentCenter(w.rock))+" embed a real rock bedding seam (rises about 10px to the right over 22px; band about 12px thick); at "+at(accentCenter(w.crown))+" turn a clump of vegetation from lit LEFT to shade RIGHT through rounded soft halftones over 40px; vary the rest of the canopy/rock organically, not a calibration patch."
    }
    // Use MEASURED calm reflection hues as references. A q.ink tolerance on its own could
    // accept the neighbouring pigment on a low-contrast lake or a uniformly painted patch.
    func windFaults(_ colors:[Int:RGB],probes ps:[Probe])->[Int] {
        guard wind != nil else{return []}
        let ids=Dictionary(uniqueKeysWithValues:ps.enumerated().map{($0.element.key,$0.offset)})
        func c(_ k:String)->RGB? {ids[k].flatMap{colors[$0]}}
        var bad=Set<Int>()
        func miss(_ key:String){if let i=ids[key]{bad.insert(i+3)}}
        if let lit=c("1mp1"),let shade=c("1mp2") {
            for q in ps where q.key.hasPrefix("gust") {
                guard let actual=c(q.key) else{continue} // missing samples already fail in measurement
                let bright=q.ink==tone(middle.lit),right=bright ? lit:shade,wrong=bright ? shade:lit
                if lit.value-shade.value<17 || Self.distance(actual,right)+8>=Self.distance(actual,wrong) {miss(q.key)}
            }
        }
        for i in 0..<3 {
            let st=(0..<3).map{c("rock\(i)\($0)")},s=(0..<5).map{c("crown\(i)\($0)")}
            if let a=st[0],let b=st[1],let d=st[2],min(a.value,d.value)-b.value<24 {miss("rock\(i)1")}
            for j in 1..<5 {
                if let a=s[j-1],let b=s[j],a.value-b.value<6 {miss("crown\(i)\(j)")}
            }
            if let a=s[0],let b=s[4],a.value-b.value<46 {miss("crown\(i)2")}
        }
        return bad.sorted()
    }
}

extension ArtStudio.Command {
    func acceptsLake(_ value:ArtStudio.Lake)->Bool {
        switch self {
        case .lake:return value.wind==nil
        case .windLake:return value.wind != nil
        default:return false
        }
    }
}
