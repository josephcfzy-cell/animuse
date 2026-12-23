import Foundation
let args=CommandLine.arguments
let out=URL(fileURLWithPath:args[1],isDirectory:true)
func write(_ data:Data,_ file:String)throws {try data.write(to:out.appendingPathComponent(file))}
func save(_ master:NativeArtMaster,_ name:String)throws->Project {
    let data=try master.archive()
    try write(data,name+"-master.json")
    let re=try NativeArtMaster.reopen(data)
    let p=try re.project()
    let json=try JSONEncoder().encode(p);try write(json,name+".animuse")
    let opened=try ProjectFile.decode(json);precondition(p==opened)
    try write(StandaloneSVG.encode(opened,time:0),name+".svg")
    return opened
}
let blockText = ##"""
{"id":"ink","name":"Nib","marks":[
 {"path":"M 16 32 L 240 32","width":24,"stroke":"#26303D","pathPressure":[[0],[1,0]]},
 {"path":"M 16 84 Q 72 46 128 84 C 157 109 202 50 240 84","width":16,"stroke":"#91433B","pathPressure":[[0],[0.9,0.5],[0.1,0.75,0]]},
 {"path":"M 32 118 L 35 118 M 115 118 L 191 118","width":10,"stroke":"#714744","pathPressure":[[0],[1,0],[1],[0]]}
]}
"""##
func block(_ raw:String)throws->NativeArtMaster.Block {try NativeArtMaster.decodeBlock(Data(raw.utf8))}
var master=try NativeArtMaster(name:"Pressure",width:256,height:144)
try master.apply(block(blockText),expectedID:"ink",replacing:false)
let reopened=try save(master,"taper")
let layer=reopened.layers.first{$0.tags.contains("art-part:ink")}!
let art=layer.art!, ink=art.shapes[1].ink!
precondition(art.shapes[1].commands == [.move(Vec2(16,84)),.quad(control:Vec2(72,46),to:Vec2(128,84)),.cubic(c1:Vec2(157,109),c2:Vec2(202,50),to:Vec2(240,84))])
precondition(ink.stops.map(\.command) == [0,1,2] && ink.stops[1].segmentWidths == [14.4] && ink.stops[2].segmentWidths == [1.6,12])
var edited=layer;try edited.setInkSegmentWidths(shape:1,command:2,widths:[2,10,14])
try edited.setInkStop(shape:1,command:2,width:1.8,hex:"#91433B")
precondition(edited.art!.shapes[1].ink!.stops[2].segmentWidths == [2,10,14])
precondition(edited.art!.shapes[1].commands == art.shapes[1].commands && edited.id==layer.id)
let fresh=edited
do {try edited.setInkSegmentWidths(shape:1,command:0,widths:[4]);fatalError("move must reject")} catch {}
precondition(edited==fresh)
for (a,b) in [("[[0],[1,0]]","[[0]]"),("[[0],[1,0]]","[[0],[1.1,0]]"),("[[0],[1,0]]","[[0,1],[0]]"),
              ("[[0],[1,0]]","[[0],[]]"),("[[0],[1,0]]","[[0],[0,0]]"),("L 240 32","L 240 32 Z"),("L 240 32","L 240 32 M 241 32 L 242 33"),
              ("\"pathPressure\":[[0],[1,0]]","\"pathPressure\":[[0],[1,0]],\"fill\":\"#FFFFFF\""),
              ("\"pathPressure\":[[0],[1,0]]","\"pathPressure\":[[0],[1,0]],\"pressure\":[1,0]"),
              ("[[0],[1,0]]","[[0],[0,1,0,1,0,1,0,1,0,1]]")] {
    let bad=blockText.replacingOccurrences(of:a,with:b)
    let prior=try master.project()
    do {try master.apply(block(bad),expectedID:"ink",replacing:true); fatalError("unexpected acceptance: "+b)}catch{}
    let after=try master.project();precondition(after==prior)
}
print("PASS original M/Q/C handles + stable command indices, static interior widths, native editing and rollback; 10 invalid block refusals")
if args.count==4 {
    var demo=try NativeArtMaster.reopen(Data(contentsOf:URL(fileURLWithPath:args[2])))
    let before=try save(demo,"before")
    let replacement=try NativeArtMaster.decodeBlock(Data(contentsOf:URL(fileURLWithPath:args[3])))
    try demo.apply(replacement,expectedID:replacement.id,replacing:true)
    let after=try save(demo,"after")
    for (a,b) in zip(before.layers,after.layers) {
        precondition(a.id==b.id)
        if !a.tags.contains("art-part:"+replacement.id){precondition(a==b)}
    }
    let a=after.layers.first{$0.tags.contains("art-part:"+replacement.id)}!.art!
    print("PASS private editable art: unaffected layers identical; \(a.shapes.filter{$0.ink?.stops.contains{ $0.segmentWidths != nil }==true}.count) pressure curves")
}
