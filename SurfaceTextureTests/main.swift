import Foundation

private struct TestFailure:Error { let reason:String }
private var checks=0
private func must(_ ok:Bool,_ why:String) throws { checks+=1; if !ok {throw TestFailure(reason:why)} }
private let out=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
typealias J=[String:Any]
func block(_ id:String,_ marks:[J]) throws -> NativeArtMaster.Block {
    try NativeArtMaster.decodeBlock(JSONSerialization.data(withJSONObject:["id":id,"name":id,"marks":marks]))
}
private let poly=[[20,40],[120,18],[188,33],[167,86],[58,98],[16,73]]
private let pts=poly.map{Vec2(Double($0[0]),Double($0[1]))}
private func texture(_ tip:String,_ variant:[String:Any]=[:]) -> J {
    var p:J=["brush":tip,"points":poly,"width":17,"spacing":1.35,"angle":-24,"stroke":"#2A5148","seed":44,"opacity":0.86]
    p.merge(variant){_ , new in new};return p
}
private func points(_ commands:[PathCommand])throws ->[Vec2] {
    try commands.compactMap{c in switch c{case .move(let p),.line(let p):return p;case .close:return nil;default:throw TestFailure(reason:"unexpected non-polygon stroke")}}
}
private func contains(_ q:Vec2)->Bool {
    for i in pts.indices {let e=pts[(i+1)%pts.count]-pts[i],v=q-pts[i];if e.x*v.y-e.y*v.x < -0.000001 {return false}}
    return true
}
private func export(_ p:Project,_ name:String) throws {
    let reopen=try ProjectFile.decode(JSONEncoder().encode(p));try must(reopen==p,"project reopen")
    try StandaloneSVG.encode(reopen,time:0).write(to:out.appendingPathComponent(name+".svg"))
}
let paper=try block("paper",[["path":"M 0 0 L 208 0 L 208 124 L 0 124 Z","fill":"#E8E5D4"]])
var fixture=try NativeArtMaster(name:"Surface probe",width:208,height:124)
try fixture.apply(paper,expectedID:"paper",replacing:false)
try export(fixture.project(),"paper")
for tip in ["stone-hatch","dry-rake","needle-spray"] {
    var m=fixture;let initial=texture(tip)
    try m.apply(block("marks",[initial]),expectedID:"marks",replacing:false)
    let f=try m.project(), archive=try m.archive(), copy=try NativeArtMaster.reopen(archive),again=try copy.project()
    guard let layer=f.layers.last,let shapes=layer.art?.shapes else {fatalError("no layer")}
    try must(copy==m && again.layers==f.layers,"independent recompilation")
    try must(shapes.count>8 && shapes.count<=256 && f.assets.isEmpty,"native editable shapes or work bound")
    try must(try shapes.flatMap{try points($0.commands)}.allSatisfy(contains),"vertex escaped authored convex polygon")
    try must(shapes.reduce(0){$0+$1.commands.count}<=8192,"command bound")
    try export(f,tip);try export(again,tip+"-reopen")
    for (suffix,settings) in [("seed",["seed":49] as J),("turn",["angle":60] as J),("sparse",["spacing":2.7] as J)] {
        var repaired=copy;try repaired.apply(block("marks",[texture(tip,settings)]),expectedID:"marks",replacing:true)
        let r=try repaired.project()
        try must(r.layers[0]==f.layers[0] && r.layers[1].id==layer.id && r.layers[1].art != layer.art,"retake lost scope/stale art")
        if suffix=="sparse" {try must(r.layers[1].art!.shapes.count < shapes.count,"density control")}
        try export(r,tip+"-"+suffix)
    }
    // This repeats the real acceptance + rollback path for mixed model proposals.
    for invalid:J in [["points":[[0,0],[100,0],[45,24],[100,90],[0,90]]],["points":[[5,5],[70,60],[0,60],[70,5]]],
                      ["points":[[4,4],[4,70],[4,80]]],["points":[[20,20],[55,20],[55,70],[20,20]]],
                      ["points":[[300,0],[310,0],[310,20]]],["width":3.99],["spacing":0.1],["seed":-1],
                      ["pressure":[1,1,1,1,1,1]],["fill":"#123456"],["path":"M 20 20 L 50 20"],["stroke":"#123456AA"],
                      ["width":4,"spacing":0.45]] {
        var bad=copy,refused=false
        do {try bad.apply(block("marks",[initial,texture(tip,invalid)]),expectedID:"marks",replacing:true)}catch {refused=true}
        try must(refused && bad==copy,"invalid composite proposal partially accepted: "+String(describing:invalid))
    }
    // Winding order is not part of the artist's material direction.
    let reverse=try block("marks",[texture(tip,["points":Array(poly.reversed())])])
    var backwards=copy;try backwards.apply(reverse,expectedID:"marks",replacing:true)
    let back=try backwards.project()
    try must(back.layers[1].art==layer.art,"reversed boundary changed texture")
}
print("PASS \(checks) native checks: deterministic scoped stroke fields, geometry containment, bounds, density, atomic refusals + project reopen.")
