import Foundation

let out = URL(fileURLWithPath: CommandLine.arguments[1],isDirectory: true)
try FileManager.default.createDirectory(at: out,withIntermediateDirectories: true)
func rejects(_ op: () throws -> Void, line: Int = #line) {
    do { try op(); fatalError("operation should fail: \(line)") } catch {}
}
func base() -> Project {
    var p = Project(name:"3D · 三维网格")
    p.canvasWidth = 480; p.canvasHeight = 480; p.fps = 24; p.duration = 1
    p.transparentBackground = false; p.backgroundHex = "#11152A"
    return p
}
@discardableResult func export(_ p: Project,_ name: String) throws -> Project {
    let url = out.appendingPathComponent(name+".animuse-pack")
    try ProjectPack.save(p,audioURL: nil,to: url)
    let decoded = try ProjectPack.load(Data(contentsOf: url)).0
    precondition(decoded == p)
    let html = HTMExport.encode(project: decoded,audio: nil,options: .init(fps: p.fps))
    precondition(html.contains("data:image/png;base64,"))
    try html.write(to: out.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
    return decoded
}
let before = try JSONEncoder().encode(base())
precondition(!String(decoding: before,as: UTF8.self).contains("meshStage"))
let legacy = try ProjectFile.decode(before)
precondition(legacy == base())

let two = """
# two crossing triangles, not a correctable ordering of faces
mtllib ignored.mtl
v -1 -1 0.8
v  1 -1 -0.8
v  0  1 0
v -1 -1 -0.8
v  1 -1 0.8
v  0  1 0
f 1/1/1 2/2/2 3/3/3
f -3//1 -2//1 -1//1
"""
var cross = try MeshStage.obj(Data(two.utf8))
cross.yaw = 0; cross.pitch = 0; cross.color = "#FFFFFF"
var reverse = cross
reverse.triangles.reverse()
var budget = 20_000_000
let front = try cross.rgba(frame: 0,side: 384,remaining: &budget)
let back = try reverse.rgba(frame: 0,side: 384,remaining: &budget)
precondition(front == back)
let left = Int(front[(192*384+165)*4]), right = Int(front[(192*384+219)*4])
precondition(left > 0 && right-left > 60)
precondition(front[3] == 0 && front[(192*384+165)*4+3] == 255)
precondition(stride(from:3,to:front.count,by:4).contains { front[$0] > 0 && front[$0] < 255 })
var occupied = base()
let imported = try cross.bake(name:"相交面",in:&occupied)
try export(occupied,"cross")
let bytes = try cross.exportOBJ()
let reimport = try MeshStage.obj(bytes)
precondition(reimport.vertices == cross.vertices && reimport.triangles == cross.triangles)
try bytes.write(to: out.appendingPathComponent("cross.obj"))
let concave = "v -1 -1 0\nv 1 -1 0\nv 1 1 0\nv 0 0 0\nv -1 1 0\n"
let clipped = try MeshStage.obj(Data((concave + "f 1 2 3 4 5").utf8))
precondition(clipped.triangles.count == 3)
for bad in ["f 0 2 3","f -6 2 3","f 1 2 1","f 1 3 2 5","v nan 0 0","v 1 2 inf","f 9223372036854775807 1 2","call bad.obj","f 1 2 3/abc","f 1 2 3/"] {
    rejects { _ = try MeshStage.obj(Data((concave+bad).utf8)) }
}
rejects { _ = try MeshStage.obj(Data(repeating:65,count:MeshStage.maximumBytes+1)) }
var corrupt = occupied
corrupt.layers[0].meshStage?.triangles[0] = .init(0,1,Int.max)
rejects { _ = try ProjectFile.decode(JSONEncoder().encode(corrupt)) }
var verySmall = 1
rejects { _ = try cross.rgba(frame:0,side:128,remaining:&verySmall) }
print("PASS OBJ: negative/slash indexing, n-gon concavity, bounded malformed input; reciprocal-Z crossing RGB \(left)/\(right), order invariant, alpha AA")

var p = base()
let root = try MeshStage.create(name:"旋转立方体",shape:"cube",yaw:0,pitch:0,spin:90,frames:9,in:&p)
let saved = try export(p,"cube")
let track = saved.layer(root)!
precondition(track.childIDs.count == 9 && saved.assets.count == 9)
for f in 0..<24 {
    let pose = Pose(project:saved,time:Double(f)/24)
    let visible = saved.renderOrder.filter(pose.isVisible).map(\.id)
    precondition(visible == [track.childIDs[min(f,8)]])
}
let r = try track.meshStage!.project(frame:4,pixels:384)
func vertical(_ i: Int,_ j: Int) -> Double { abs(r.projected[i].y-r.projected[j].y) }
precondition(vertical(0,3) - vertical(1,2) > 45)
var history = History()
history.record(current:p,time:0,label:"Move mesh")
try MeshStage.change(id:root,channel:"distance",value:4,in:&p)
precondition(p.layer(root)?.childIDs == track.childIDs && p.assets.count == 9)
precondition(p.assets != saved.assets && p.layer(root)?.meshStage?.distance == 4)
let undone = history.undo(current:p,time:0)
precondition(undone?.0 == saved)
let redone = history.redo(current:saved,time:0)
precondition(redone?.0 == p)
try export(p,"dolly")
try MeshStage.change(id:root,channel:"frames",value:3,in:&p)
precondition(p.assets.count == 3 && p.layers.count == 4)
let snapshot = p
for (channel,value) in [("distance",0.1),("light",181),("roll",Double.nan),("frames",2.5),("frames",25),("spin",1555),("frames",1)] {
    rejects { try MeshStage.change(id:root,channel:channel,value:value,in:&p) }
    precondition(p == snapshot)
}
p.layers[3].visible = false
let edited = p
rejects { try MeshStage.change(id:root,channel:"frames",value:2,in:&p) }
precondition(p == edited)
p.assets[0].pngBase64 = "AQ=="
let touched = p
rejects { try MeshStage.change(id:root,channel:"yaw",value:22,in:&p) }
precondition(touched == p)
print("PASS project pack, visibility 24/24, perspective, dolly, stable IDs, re-bake, undo/redo, atomic rejection of conflicting edits")

var artProject = base()
let outline = [Vec2(0,0),Vec2(0.52,0),Vec2(0.31,0.39),Vec2(0.76,0.39),Vec2(0.12,1),Vec2(0.29,0.57),Vec2(-0.1,0.57)]
let art = VectorArt(shapes: [VectorShape(fillHex:"#FFA500",commands:Shapes.polygon(outline))])
let original = Layer(name:"闪电",kind:.vector,visible:false,art:art,bounds:art.bounds)
artProject.layers = [original]
let bolt = try MeshStage.create(name:"闪电 · 挤出",shape:"extrude",vector:original.id,depth:0.22,
                                yaw:-34,pitch:14,spin:85,distance:3,color:"#FFB737",frames:24,in:&artProject)
precondition(artProject.layer(original.id) == original)
let shape = artProject.layer(bolt)!.meshStage!
precondition(shape.vertices.count == 2*outline.count && shape.triangles.count == 4*outline.count-4)
var photo = try export(artProject,"bolt")
let encoded = try shape.exportOBJ()
try encoded.write(to:out.appendingPathComponent("bolt.obj"))
var reshaped = shape
reshaped.vertices[0].x -= 0.22
try reshaped.bake(name:"闪电 · 挤出",replacing:bolt,in:&photo)
precondition(photo.layer(bolt)?.meshStage?.vertices == reshaped.vertices && photo.assets != artProject.assets)
var bezier = base()
let round = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.circle(center:Vec2.zero,r:20))])
let ring = Layer(name:"圆",kind:.vector,art:round)
bezier.layers = [ring]
let roundMesh = try MeshStage.make(shape:"extrude",vector:ring.id,in:bezier)
precondition(roundMesh.triangles.count > 20)
for cmds in [Shapes.line(.zero,.unitX),Shapes.polygon([.zero,Vec2(1,1),.unitX,.unitY]),Shapes.circle(center:.zero,r:10)+Shapes.circle(center:.zero,r:6)] {
    bezier.layers[0].art?.shapes[0].commands = cmds
    rejects { _ = try MeshStage.make(shape:"extrude",vector:ring.id,in:bezier) }
}
print("PASS concave + cubic extrusion, watertight triangle counts, OBJ roundtrip, retained source vertex edit and 24-frame native image switch track")

var solid = base()
let profile = Layer(name:"轮廓",kind:.vector,visible:false,art:VectorArt(shapes:[
    VectorShape(fillHex:"#ffffff",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:100,maxY:90)))]))
solid.layers = [profile]
for kind in ["lathe","inflate"] {
    var p = solid
    let lid = try MeshStage.create(name:kind,shape:kind,vector:profile.id,depth:0.4,in:&p)
    let source = p.layer(lid)!.meshStage!
    var edges = [SIMD2<Int>:Int]()
    for tri in source.triangles {
        for i in 0..<3 {
            let a = tri[i], b = tri[(i+1)%3]
            edges[SIMD2(min(a,b),max(a,b)),default:0] += 1
        }
    }
    precondition(edges.values.allSatisfy { $0 == 2 })
    let old = p.assets
    try MeshStage.change(id:lid,channel:"depth",value:0.75,in:&p)
    precondition(old != p.assets && p.layer(lid)?.meshStage?.depth == 0.75)
    try export(p,kind)
    print("PASS",kind,source.vertices.count,"vertices",source.triangles.count,"faces, welded manifold edges, depth edit")
}
try await AppModel.testPublication()
