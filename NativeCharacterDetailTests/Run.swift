import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Numerical contract checks for a brush, not authored artwork or a quality score.
private final class Marks:NSObject,XMLParserDelegate {
    var values=[[Double]](),alpha=[Double](),colors=[String](),bad=false
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes a:[String:String]=[:]) {
        guard name != "g" else{return}
        guard name=="path",Set(a.keys)==["d","fill","fill-opacity"],let color=a["fill"],let opacity=Double(a["fill-opacity"] ?? ""),let d=a["d"],d.hasPrefix("M"),d.hasSuffix("Z") else {bad=true;return}
        let words=d.split(whereSeparator:{$0==" " || "MLQZ".contains($0)})
        let v=words.compactMap{Double($0)}
        guard v.count==words.count,v.count>=12,v.count.isMultiple(of:2) else {bad=true;return}
        values.append(v);alpha.append(opacity);colors.append(color)
    }
    static func read(_ xml:String)throws->Marks {
        let p=XMLParser(data:Data(("<g>"+xml+"</g>").utf8)),h=Marks();p.delegate=h
        guard p.parse(),p.parserError==nil,!h.bad,!h.values.isEmpty else {throw NativeCharacterDetails.Invalid("Invalid test XML.")}
        return h
    }
}
@main private enum Check {
    typealias D=NativeCharacterDetails
    static let json=##"{"id":"wet-fringe","kind":"hairLock","guide":[[151,112],[155,138],[136,182],[141,207]],"widths":[4,17,1],"region":[112,83,76,150],"palette":["#263547","#566B78","#A6B8BE"],"density":7,"seed":23}"##
    static func main()throws {
        let dec=JSONDecoder()
        func read(_ s:String)throws->D.Recipe {try dec.decode(D.Recipe.self,from:Data(s.utf8))}
        let base=try read(json)
        var checks=0,delta=0.0,maxBytes=0,touched=0
        func check(_ b:Bool,_ m:String)throws {guard b else {throw D.Invalid("Regression: "+m)}; checks+=1}
        func no(_ body:()throws->Void,_ m:String)throws {do {try body()}catch {checks+=1;return};throw D.Invalid("Expected rejection: "+m)}
        func expanded(_ v:D.Recipe)throws->String {try D.expand(v,canvasWidth:400,canvasHeight:400)}
        func reject(_ f:(inout D.Recipe)->Void,_ m:String)throws {var v=base;f(&v);try no({_ = try expanded(v)},m)}
        for key in ["script","expanded","svg","unknown"] {try no({_ = try read(json.replacingOccurrences(of:"{\"id\"",with:"{\""+key+"\":0,\"id\""))},key)}
        for (old,new) in [("23}","23,\"opacity\":null}"),("23}","23,\"lightSide\":null}"),("23}","-1}"),("23}","4294967296}"),("[151,112]","[151,112,0]"),("[4,17,1]","[4,17]"),("hairLock","not-a-brush")] {
            try no({_ = try read(json.replacingOccurrences(of:old,with:new))},"invalid wire shape "+new)
        }
        try reject({$0.palette[0]="url(#x)"},"nonliteral color")
        try reject({$0.id="q'><bad"},"non-key id")
        try reject({$0.guide[1][0] = .nan},"nonfinite guide")
        try reject({$0.guide[1]=[]}, "missing coordinate")
        try reject({$0.widths[0] = .infinity},"nonfinite width")
        try reject({$0.opacity = .nan},"nonfinite opacity")
        try reject({$0.lightSide=0},"missing light direction")
        try reject({$0.density=33},"over density")
        try reject({$0.region=[112,83,600,150]},"outside canvas")
        try reject({$0.guide[1]=$0.guide[0]},"undefined endpoint tangent")
        try reject({$0.guide=[[120,120],[121,120],[122,120],[123,120]]},"subminimum length")
        try reject({$0.guide=[[120,120],[180,120],[120,120],[180,120]]},"cusp")
        try reject({$0.guide=[[120,120],[120,121],[121,121],[150,120]];$0.widths=[180,180,180]},"inverted offset curve")
        try reject({$0.guide=[[130,132],[140,132],[151,132],[178,132]];$0.widths=[10,20,10];$0.region=[112,130,76,12]},"centreline inside but actual ink outside")
        try reject({$0.region=[112,83,0,50]},"empty region")
        try no({_ = try D.expand(base,canvasWidth:Int.max,canvasHeight:400)},"canvas hard cap")
        try check(try read(String(decoding:JSONEncoder().encode(base),as:UTF8.self))==base,"wire roundtrip")
        for k in [D.Kind.hairLock,.clothFold,.stitchedSeam,.fabricWeave] {
            for density in [2,7,16,32] {
                var r=base;r.kind=k;r.density=density
                let svg=try expanded(r),marks=try Marks.read(svg)
                maxBytes=max(maxBytes,svg.utf8.count)
                try check(try expanded(r)==svg,"exact deterministic source")
                try check(marks.values.count<=128 && svg.utf8.count<=52*1024,"path & byte ceilings")
                try check(marks.values.count>=4 && Set(marks.colors)==Set(r.palette),"three named pigment families")
                try check(marks.alpha.allSatisfy({$0>0 && $0<=1}),"valid local opacity")
                var other=r;other.seed=UInt32.max
                try check(try expanded(other) != svg,"distinct guide variation")
                var transparent=r;transparent.opacity=0.4
                let half=try Marks.read(expanded(transparent))
                try check(half.values==marks.values && zip(half.alpha,marks.alpha).allSatisfy({$0<$1}),"opacity changes no geometry")
                let coords=marks.values.flatMap{$0},xs=stride(from:0,to:coords.count,by:2).map{coords[$0]},ys=stride(from:1,to:coords.count,by:2).map{coords[$0]}
                try check(xs.allSatisfy({112...188 ~= $0}) && ys.allSatisfy({83...233 ~= $0}),"every serialized spline control & endpoint is confined")
                // Rotate the same guide 90° about a known point and use translated region.
                // Geometry has to rotate with the guide; screen-space texture noise would fail.
                var rotated=r;rotated.guide=r.guide.map{[300-$0[1],$0[0]]};rotated.region=[67,112,150,76]
                let moved=try Marks.read(expanded(rotated))
                try check(moved.values.map(\.count)==marks.values.map(\.count),"rotation preserves topology")
                for (u,v) in zip(marks.values,moved.values) {for i in stride(from:0,to:u.count,by:2) {
                    delta=max(delta,abs(v[i]-(300-u[i+1])),abs(v[i+1]-u[i]));touched+=1
                }}
                if k == .stitchedSeam {try check(marks.values.count==3+2*density,"density yields exactly individually editable stitch shadow/light pairs")}
                if k == .fabricWeave {
                    try check(marks.values.count==3+min(3,density/8)+2*density,"distinct warp and interrupted weft paths")
                    var flipped=r;flipped.lightSide=1
                    let reverse=try Marks.read(expanded(flipped))
                    try check(reverse.values==marks.values && reverse.colors != marks.colors && reverse.alpha != marks.alpha,"relight weave without moving its threads")
                }
                if k == .hairLock {
                    // Broad first mark, nested lanes stay narrow and are not parallel straight lines.
                    try check(Set(marks.values.dropFirst(2).map{$0.first!}).count>1,"hair clumps not duplicates")
                    var flipped=r;flipped.lightSide=1
                    try check(try Marks.read(expanded(flipped)).values[1] != marks.values[1],"lit body changes side without altering silhouette")
                }
                if k == .clothFold {
                    var flipped=r;flipped.lightSide=1
                    let reverse=try Marks.read(expanded(flipped))
                    try check(reverse.values[0]==marks.values[0] && reverse.values[1] != marks.values[1],"lit ridge flips, base stays fixed")
                }
            }
        }
        try check(delta<=0.010001,"coordinate system covariance")
        // An independently sampled native paint profile on a straight guide: widths mean
        // 4/18/2 FULL pixels, not signed radii. Exact Q control(s) near segment midpoint.
        var line=base;line.guide=[[120,150],[133,150],[154,150],[180,150]];line.widths=[4,18,2]
        let shape=try Marks.read(expanded(line)).values[0]
        let ys=stride(from:1,to:shape.count,by:2).map{shape[$0]}
        try check(abs(ys.max()!-159)<0.02 && abs(ys.min()!-141)<0.02 && abs(shape[1]-148)<0.02,"declared full physical grip widths")
        print("PASS \(checks) native character-detail assertions; \(touched) rotated control/endpoint pairs, max error \(delta) px, largest tested recipe \(maxBytes) bytes. No live model, image fixture, or IPA.")
    }
}
