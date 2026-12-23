import Foundation

enum TestError: Error { case failed(String) }
var checks=0
func expect(_ value:Bool,_ message:String) throws {
    guard value else { throw TestError.failed(message) }
    checks += 1
}
func reject(_ message:String,_ work:() throws -> Void) throws {
    do { try work() } catch { checks += 1; return }
    throw TestError.failed(message)
}
func block(_ s:String)throws -> NativeArtMaster.Block {
    try NativeArtMaster.decodeBlock(Data(s.utf8))
}
let skin = """
{"id":"face","name":"面部","pivot":[64,64],"clip":"M 16 16 L 112 16 L 112 112 L 16 112 Z",
"marks":[{"path":"M 0 0 L 128 0 L 128 128 L 0 128 Z","fill":"#E9B6A2",
"gradient":{"kind":"linear","from":[0,0],"to":[1,0],"stops":[{"at":0,"color":"#803829"},{"at":1,"color":"#FDBAAC"}]}}]}
"""
let eyes = """
{"id":"eye","name":"眼线","marks":[{"path":"M12.5,42 Q 35 24 53 41","stroke":"#251D32","width":2.5},
{"brush":"freehand","points":[[20,40],[30,36],[41,36],[49,40]],"pressure":[0.1,0.8,1,0.25],"width":2,"stroke":"#241F2A"},
{"brush":"bristle","points":[[14,80],[34,83],[50,78]],"pressure":[0.2,1,0.2],"seed":9,"width":5,"stroke":"#5A3941","opacity":0.4},
{"brush":"chalk","points":[[52,90],[60,91]],"width":8,"stroke":"#A78979","seed":3}]}
"""
var master=try NativeArtMaster(name:"试墨",width:128,height:128)
try master.apply(block(skin),expectedID:"face",replacing:false)
try master.apply(block(eyes),expectedID:"eye",replacing:false)
let initial=try master.project()
try expect(initial.layers.count==3,"2 semantic layers and hidden editable clip source")
let face=initial.layers[1],eye=initial.layers[2]
try expect(face.maskLayerID==initial.layers[0].id && initial.layers[0].visible==false,"mask restores")
try expect(face.art?.shapes[0].gradient?.stops?.count==2 && face.pivot==Vec2(64,64),"editable gradient and pivot")
try expect(eye.art?.shapes.contains(where:{$0.ink?.stops.isEmpty==false})==true,"native editable pressure")
try expect((eye.art?.shapes.count ?? 0)>9,"bristle/chalk native expanded paint")
try expect(eye.art?.shapes[0].fillHex=="#00000000" && eye.art?.shapes[0].commands.last != .close,"editable open stroke")
let source=try master.archive()
var resumed=try NativeArtMaster.reopen(source)
try expect(resumed==master,"master roundtrip")
let reopened=try ProjectFile.decode(JSONEncoder().encode(initial))
try expect(reopened.layers==initial.layers,"native layer roundtrip")
try resumed.apply(block(eyes.replacingOccurrences(of:"#251D32",with:"#103253")),expectedID:"eye",replacing:true)
let revised=try resumed.project()
try expect(revised.layers.map(\.id)==initial.layers.map(\.id),"retake preserved every native layer ID")
try expect(Array(revised.layers.prefix(2))==Array(initial.layers.prefix(2)) && revised.layers[2] != initial.layers[2],"untargeted paint unchanged")
try expect(try resumed.project().layers==revised.layers,"deterministic seeded brush geometry")
let before=resumed
for bad in [
    eyes.replacingOccurrences(of:"\"width\":2.5",with:"\"width\":2.5,\"image\":\"old://asset\""),
    eyes.replacingOccurrences(of:"Q 35 24 53 41",with:"A 4 8 30 1 0 53 41"),
    eyes.replacingOccurrences(of:"Q 35 24 53 41",with:"L 999999 0"),
    eyes.replacingOccurrences(of:"Q 35 24 53 41",with:"L x 2"),
    eyes.replacingOccurrences(of:"[0.1,0.8,1,0.25]",with:"[1]"),
    eyes.replacingOccurrences(of:"\"bristle\"",with:"\"url(https://host/brush)\""),
    eyes.replacingOccurrences(of:"\"opacity\":0.4",with:"\"opacity\":-1"),
    eyes.replacingOccurrences(of:"\"eye\"",with:"\"user-existing-rig\""),
    eyes.replacingOccurrences(of:"\"width\":2.5",with:"\"width\":2.5,\"fill\":\"#000000\"")
] { try reject("invalid marks must fail") { try resumed.apply(block(bad),expectedID:"eye",replacing:true) } }
try reject("append duplicate") { try resumed.apply(block(eyes),expectedID:"eye",replacing:false) }
try reject("replace absent") { try resumed.apply(block(eyes.replacingOccurrences(of:"\"eye\"",with:"\"brow\"")),expectedID:"brow",replacing:true) }
try reject("unsupported archive version") { _=try NativeArtMaster.reopen(Data(String(decoding:source,as:UTF8.self).replacingOccurrences(of:"\"version\":1",with:"\"version\":2").utf8)) }
try reject("oversized input") { _=try NativeArtMaster.decodeBlock(Data(repeating:65,count:NativeArtMaster.maximumBlockBytes+1)) }
try expect(resumed==before,"all failed operations were atomic")
let radial=skin.replacingOccurrences(of:"\"linear\",\"from\":[0,0],\"to\":[1,0]",with:"\"radial\",\"from\":[0.5,0.5],\"to\":[0.55,0.45],\"radius\":0.5")
try resumed.apply(block(radial),expectedID:"face",replacing:true)
let radialProject=try resumed.project()
try expect(radialProject.layers[1].art?.shapes[0].gradient?.isRadial==true,"editable radial paint")
try reject("bad radius") { try resumed.apply(block(radial.replacingOccurrences(of:"\"radius\":0.5",with:"\"radius\":0.001")),expectedID:"face",replacing:true) }
try expect(try ProjectFile.decode(JSONEncoder().encode(radialProject)).layers==radialProject.layers,"native radial reopened")
print("PASS \(checks) native art-master checks: actual brushes, gradient, clipping, isolated replacement, persistence and refusals")
