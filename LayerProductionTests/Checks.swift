import Foundation

var checks = 0
func verify(_ yes: Bool, _ message: String) {
    guard yes else { print("FAIL", message); exit(1) }
    checks += 1
}
func reject(_ label: String, _ body: () throws -> Void) {
    do { try body(); verify(false, label) }
    catch { verify(true, label) }
}
let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
let portrait = VectorArt(shapes:[
    VectorShape(fillHex:"#F74B81",commands:Shapes.circle(center:Vec2(60,55),r:24)),
    VectorShape(fillHex:"#FDE4AE",commands:Shapes.circle(center:Vec2(69,48),r:9))])
let leaf = VectorArt(shapes:[VectorShape(fillHex:"#5FCBA2",commands:Shapes.rect(Rect(minX:114,minY:18,maxX:205,maxY:108)))])
var p = Project(name:"制作标注 · 暮色花园")
p.fps = 24; p.duration = 2; p.canvasWidth = 232; p.canvasHeight = 132
p.transparentBackground = true
let branch = Layer(name:"隐藏前景",kind:.group,order:2,visible:false)
var art = Layer(name:"Café 花台",kind:.vector,order:4,art:portrait,pivot:portrait.bounds.center,bounds:portrait.bounds,tags:["render:authority"])
art.anim.x.setKey(time:0,value:0)
art.anim.x.setKey(time:1,value:13)
let visible = Layer(name:"绿叶",kind:.vector,order:5,art:leaf,bounds:leaf.bounds)
let hidden = Layer(name:"花台副本",kind:.vector,parentID:branch.id,order:3,art:portrait,bounds:portrait.bounds)
p.layers = [branch,art,visible,hidden]
let original = p
let c = LayerProduction.Color.pink
let x = try LayerMetadataEdit.apply(.replace(ids:[art.id,hidden.id],
    tags:[" DéCOR ", "decor", "花园"],note:"  审片 bell\r\n2026  ",color:c), in:&p)
verify(x == 2,"batch edits both")
verify(p.layer(art.id)?.production == .init(tags:["DéCOR","花园"],note:"审片 bell\n2026",color:c),"canonical data")
verify(p.layer(art.id)?.tags == ["render:authority"],"protected internal tags")
verify(p.layer(visible.id)?.production == nil,"unselected row unchanged")
let change = try LayerMetadataEdit.apply(.replace(ids:[visible.id], tags:["叶片"],note:"测试素材",color:.cyan),in:&p)
verify(change == 1,"single edit")
let marked = p
func result(_ q: LayerMetadataEdit.Query, _ project: Project = marked) throws -> [UUID] {
    try LayerMetadataEdit.search(q,in:project).map(\.id)
}
verify(try result(.init(text:"cafe BELL",tags:["ＤＥＣＯＲ","花园"],color:c,kind:.vector,visibility:.visible)) == [art.id],"folding and all predicates")
verify(try Set(result(.init(tags:["ＤＥＣＯＲ","叶片"],matchAll:false))) == Set([art.id,hidden.id,visible.id]),"any tag")
verify(try result(.init(tags:["ＤＥＣＯＲ","叶片"])).isEmpty,"all across distinct layers")
verify(try result(.init(tags:["花园"],visibility:.hidden)) == [hidden.id],"hidden ancestor")
verify(try result(.init(color:.pink,kind:.image)).isEmpty,"mismatched kind")
verify(try result(.init(text:"render:authority")).isEmpty,"internal tags not searchable")
verify(try result(.init(text:"审片 '")).isEmpty,"literal search not commands")
verify(try result(.init(text:"花台")).count == 2,"Chinese substring")
verify(try result(.init(text:"绿叶",color:.cyan)) == [visible.id],"color and name")
reject("unknown layer makes full batch atomic") {
    try LayerMetadataEdit.apply(.clear(ids:[art.id,UUID()]),in:&p)
}
reject("duplicate ID") { try LayerMetadataEdit.apply(.clear(ids:[art.id,art.id]),in:&p) }
reject("control character") {
    try LayerMetadataEdit.apply(.replace(ids:[art.id],tags:["a\u{001b}"],note:"",color:nil),in:&p)
}
reject("note too long") {
    try LayerMetadataEdit.apply(.replace(ids:[art.id],tags:[],note:String(repeating:"片",count:1001),color:nil),in:&p)
}
reject("tag count bound") {
    try LayerMetadataEdit.apply(.replace(ids:[art.id],tags:(0..<33).map(String.init),note:"",color:nil),in:&p)
}
verify(p == marked,"all refusals preserved data")
let unchanged = try LayerMetadataEdit.apply(.replace(ids:[art.id,hidden.id], tags:["DéCOR","花园"],note:"审片 bell\n2026",color:c),in:&p)
verify(unchanged == 0, "same values counted as no-op")
let before = HTMExport.encode(project:original,audio:nil)
let after = HTMExport.encode(project:marked,audio:nil)
verify(!before.isEmpty && before == after,"render bytes unchanged by editor metadata")
verify(!after.contains("2026") && !after.contains("DéCOR"),"no letterbox labels or note in HTML")
try ProjectPack.save(marked,audioURL:nil,to:out.appendingPathComponent("Production-Labels.animuse-pack"))
let restored = try ProjectPack.load(Data(contentsOf:out.appendingPathComponent("Production-Labels.animuse-pack"))).0
verify(restored == marked,"native pack reopens exactly")
let older = try ProjectFile.decode(JSONEncoder().encode(original))
verify(older.layers.allSatisfy { $0.production == nil },"old-format defaults")
var invalid = marked
invalid.layers[1].production?.tags = ["", "bad"]
reject("reject invalid imported metadata") { _ = try ProjectFile.decode(JSONEncoder().encode(invalid)) }
let sourceID = try LinkedScenes.attach(source:marked,sourceID:"garden-source.animuse",hostID:"garden-host.animuse",to:&p)
let link = p.linkedSceneList.first(where:{ $0.id == sourceID })!
let sourceArt = link.layers[art.id]!
verify(p.layer(sourceArt)?.production == marked.layer(art.id)?.production,"linked snapshot keeps metadata")
let beforeReject = p
reject("refuse mixed local and source-owned write") {
    try LayerMetadataEdit.apply(.clear(ids:[art.id,sourceArt]),in:&p)
}
verify(p == beforeReject,"no accidental external access or partial local write")
let hostCount = try LayerMetadataEdit.apply(.replace(ids:[link.groupID],tags:["引用"],note:"仅宿主标注",color:.blue),in:&p)
verify(hostCount == 1 && p.layer(link.groupID)?.production?.tags == ["引用"],"host placement remains annotatable")
let app = AppModel()
app.project = restored
let rev = app.revision
try app.editLayerProduction(.clear(ids:[art.id,hidden.id]),epoch:app.documentEpoch,revision:rev)
verify(app.project.layer(art.id)?.production == nil && app.revision != rev && app.history.undoStack.count == 1,"manual AppModel commits once")
reject("stale editor dialog refuses after project edit") {
    try app.editLayerProduction(.clear(ids:[art.id]),epoch:app.documentEpoch,revision:rev)
}
verify(app.history.undo(current:app.project,time:0)?.0 == restored,"manual editor undo restores original project")
verify(app.history.redo(current:restored,time:0)?.0 == app.project,"manual editor redo")
try after.write(to:out.appendingPathComponent("Production-Labels.html"),atomically:true,encoding:.utf8)
print("PASS LayerProduction \(checks) assertions: search, privacy boundary, real unchanged HTML, reopen, linked ownership, AppModel undo/redo")
