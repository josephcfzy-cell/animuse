import Foundation

let out = URL(fileURLWithPath: CommandLine.arguments[1],isDirectory: true)
try FileManager.default.createDirectory(at: out,withIntermediateDirectories: true)

func base() -> Project {
    var result = Project(name: "共享深度 · 透视面片")
    result.canvasWidth = 480; result.canvasHeight = 480
    result.fps = 24; result.duration = 1
    result.transparentBackground = false; result.backgroundHex = "#11172D"
    return result
}
func check(_ value: @autoclosure () throws -> Bool, _ line: Int = #line) rethrows {
    let ok = try value(); precondition(ok,"line \(line)")
}


func rejects(_ op: () throws -> Void, line: Int = #line) {
    do { try op(); fatalError("unexpected success at \(line)") } catch {}
}

func render(_ model: MeshStage,_ frame: Int = 0, side: Int = 192) throws -> [UInt8] {
    var budget = 40_000_000
    return try model.rgba(frame: frame,side: side,remaining: &budget)
}

func save(_ mesh: MeshStage,_ name: String) throws {
    var p = base()
    let id = try mesh.bake(name: name,in: &p)
    let url = out.appendingPathComponent(name+".animuse-pack")
    try ProjectPack.save(p,audioURL: nil,to: url)
    let decoded = try ProjectPack.load(Data(contentsOf: url)).0
    precondition(decoded == p)
    let html = HTMExport.encode(project: decoded,audio: nil,options: .init(fps: p.fps))
    try html.write(to: out.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
    for i in 0..<mesh.frames {
        let child = decoded.layer(id)!.childIDs[i]
        let data = decoded.assets.first { $0.id == decoded.layer(child)!.assetID }!
        try Data(base64Encoded: data.pngBase64)!.write(to: out.appendingPathComponent("\(name)-\(i).png"))
    }
}

typealias P = MeshStage.Point
let red = "#F53326", blue = "#2B97FF"
func intersect(_ reverse: Bool) throws -> MeshStage {
    var card = try MeshStage.make(shape: "quad",in: base())
    card.side = 192; card.color = reverse ? blue : red
    var other = card
    other.color = reverse ? red : blue
    try card.appendObject(other)
    for key in ["sx","sy","sz"] { try card.setSceneValue(object: 1,channel: key,value: 1) }
    try card.setSceneValue(object: 1,channel: "x",value: 0)
    try card.setSceneValue(object: 0,channel: "yaw",value: reverse ? -40 : 40)
    try card.setSceneValue(object: 1,channel: "yaw",value: reverse ? 40 : -40)
    return card
}

let crossed = try intersect(false)
let hit = try render(crossed), reversed = try render(intersect(true))
precondition(hit == reversed)
func pixel(_ data: [UInt8], _ x: Int,_ y: Int) -> [UInt8] {
    let start = (192*y+x)*4
    return Array(data[start..<(start+4)])
}
func area(_ data: [UInt8]) -> Int { stride(from: 3,to: data.count,by: 4).reduce(0) { $0 + Int(data[$1]) } }
let left = pixel(hit,82,96), right = pixel(hit,110,96)
precondition(left[0] > left[2] && right[2] > right[0] && left[3] == 255 && right[3] == 255)
try save(crossed,"cross")
var sliced = crossed
try sliced.setSceneValue(object: -1,channel: "near",value: 3.09)
let cut = try render(sliced)
precondition(pixel(cut,96,96)[3] == 0 && pixel(cut,82,96)[2] > pixel(cut,82,96)[0])
precondition(pixel(cut,110,96)[0] > pixel(cut,110,96)[2] && area(cut) < area(hit))
try save(sliced,"near")
try sliced.setSceneValue(object: -1,channel: "far",value: 3.2)
let band = try render(sliced)
precondition(area(band) > 0 && area(band) < area(cut))
try save(sliced,"band")
try sliced.setSceneValue(object: -1,channel: "z",value: 5)
try check(area(render(sliced)) == 0)
var behind = crossed
try behind.setSceneValue(object: -1,channel: "z",value: 2.8)
try behind.setSceneValue(object: -1,channel: "focal",value: 0.21)
let wide = try render(behind)
precondition(area(wide) > 0)
try save(behind,"eye")
var tinyBudget = 50
rejects { _ = try crossed.rgba(frame: 0,side: 96,remaining: &tinyBudget) }
print("PASS reciprocal Z between two objects, reversed order bit-identical; L/R",left,right,
      "near/far crop coverage",area(hit),area(cut),area(band),"behind-eye and full clipping; bounded budget")

var p = base()
var a = try MeshStage.make(shape: "cube",in: p)
a.frames = 3; a.side = 192
var b = try MeshStage.make(shape: "prism",in: p)
b.color = red; b.side = 192
let first = try a.bake(name: "A",in: &p)
let second = try b.bake(name: "B",in: &p)
let source = p.layer(second)!, orig = p, host = p.layer(first)!
var history = History()
history.record(current: p,time: 0,label: "Scene")
try MeshStage.addObject(id: first,source: second,in: &p)
try MeshStage.editScene(id: first,object: 1,channel: "dx",value: -1.1,in: &p)
try MeshStage.editScene(id: first,object: -1,channel: "dy",value: 0.08,in: &p)
try MeshStage.tintObject(id: first,object: 1,color: "#39CDA1",in: &p)
try MeshStage.keyVertex(id: first,object: 1,vertex: 1,frame: 2,offset: P(0.2,0.8,0.1),in: &p)
let edited = p.layer(first)!.meshStage!
precondition(edited.objectCount == 2 && p.layer(second)! == source && p.layer(first)!.childIDs == host.childIDs)
try check(edited.sceneValue(object: 1,channel: "dx") == -1.1)
try check(edited.objectColor(1) == "#39CDA1")
try check(edited.vertexOffset(object: 1,vertex: 1,frame: 1) == P(0.1,0.4,0.05))
try check(edited.vertexOffset(object: 1,vertex: 2,frame: 1) == .zero)
precondition(Set(edited.checksums).count == 3)
try check(ProjectFile.decode(JSONEncoder().encode(p)) == p)
precondition(history.undo(current: p,time: 0)?.0 == orig && history.redo(current: orig,time: 0)?.0 == p)
let good = p
for (i,key,value) in [(0,"remove",1.0),(1,"remove",0.0),(-1,"sx",1.0),(-1,"far",0.01),
                      (-1,"focal",Double.nan),(-1,"near",12.0),(1,"sy",-0.5),(1,"noop",1.0),
                      (0,"x",Double.infinity),(Int.min,"x",1.0),(Int.max,"x",1.0)] {
    rejects { try MeshStage.editScene(id: first,object: i,channel: key,value: value,in: &p) }
}
rejects { try MeshStage.change(id: first,channel: "frames",value: 2,in: &p) }
rejects { try MeshStage.addObject(id: first,source: first,in: &p) }
rejects { try MeshStage.addObject(id: second,source: first,in: &p) }
rejects { try MeshStage.tintObject(id: first,object: 1,color: "#FF11FF33",in: &p) }
rejects { try MeshStage.keyVertex(id: first,object: 1,vertex: 9999,frame: 1,offset: .zero,in: &p) }
rejects { try MeshStage.keyVertex(id: first,object: 1,vertex: 1,frame: 3,offset: .zero,in: &p) }
precondition(p == good)
var bad = p
bad.layers[0].meshStage?.scene?.objects[0].triangles[0].y = Int.max
rejects { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
bad = p
bad.layers[0].meshStage?.scene?.objects[0].pose.keys.append(.init(vertex: 1,frame: 2,offset: .zero))
rejects { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
try MeshStage.keyVertex(id: first,object: 1,vertex: 1,frame: 2,offset: nil,in: &p)
try MeshStage.editScene(id: first,object: 1,channel: "remove",value: 1,in: &p)
precondition(p.layer(first)!.meshStage!.objectCount == 1 && p.layer(second) == source)
var many = a
for _ in 1...15 { try many.appendObject(b) }
rejects { try many.appendObject(b) }
var broken = good
let replacement = broken.assets.firstIndex(where: { $0.id == broken.layer(host.childIDs[0])?.assetID })!
broken.assets[replacement].pngBase64 = "AQ=="
let snapshot = broken
rejects { try MeshStage.editScene(id: first,object: 1,channel: "roll",value: 31,in: &broken) }
precondition(broken == snapshot)
print("PASS scene append/animate/tint/key/remove, source/IDs/undo/redo/round-trip, corrupt topology/keys, conflicts, indices, 16-object cap")

// Real project asset -> quad material, perspective-correct keyed corner.
var texture = [UInt8]()
for y in 0..<64 {
    for x in 0..<64 {
        texture += [UInt8(4*x),UInt8(4*y),UInt8((x/8+y/8)%2 == 0 ? 240 : 35),255]
    }
}
let png = try SequencePNG.encodeStraight(texture,width: 64,height: 64,color: .linearSRGB)
let asset = Asset(name: "UV",pngBase64: png.base64EncodedString())
let image = Layer(name: "Map",kind: .image,visible: false,assetID: asset.id)
var q = base()
q.assets = [asset]; q.layers = [image]
var card = try MeshStage.make(shape: "quad",in: q)
card.frames = 5; card.side = 192
let quad = try card.bake(name: "透视面片",in: &q)
try MeshStage.mapQuad(id: quad,object: 0,source: image.id,in: &q)
let mapped = q.layer(quad)!.meshStage!
try check(mapped.hasSurface(0))
precondition(mapped.scene?.primary.map?.rgba == Data(texture))
try MeshStage.mapQuad(id: quad,object: 0,source: nil,in: &q)
try check(!q.layer(quad)!.meshStage!.hasSurface(0))
var warp = mapped
try warp.dragVertex(object: 0,vertex: 0,frame: 4,target: Vec2(0.36,0.15))
try warp.dragVertex(object: 0,vertex: 1,frame: 4,target: Vec2(0.60,0.15))
try warp.dragVertex(object: 0,vertex: 2,frame: 4,target: Vec2(0.90,0.85))
try warp.dragVertex(object: 0,vertex: 3,frame: 4,target: Vec2(0.10,0.85))
let handles = try warp.handles(object: 0,vertex: 0,frame: 4)
precondition(handles[0]!.distance(to: Vec2(0.36,0.15)) < 1e-8)
try save(warp,"warp")
let f0 = try render(warp), f4 = try render(warp,4)
precondition(f0 != f4 && pixel(f0,60,60)[0] < pixel(f0,130,60)[0] && pixel(f0,60,60)[1] < pixel(f0,60,130)[1])
let center = pixel(f4,93,59)
precondition(abs(Int(center[0])-126) <= 5 && abs(Int(center[1])-126) <= 5)
var tilted = warp
tilted.yaw = 10; tilted.pitch = 15; tilted.roll = -12; tilted.spin = 20
for (i,ch,v) in [(0,"sx",0.74),(0,"yaw",24.0),(-1,"spin",-2.0),(-1,"pitch",2.0),(-1,"roll",5.0),(-1,"dz",-0.1)] {
    try tilted.setSceneValue(object: i,channel: ch,value: v)
}
try tilted.dragVertex(object: 0,vertex: 1,frame: 3,target: Vec2(0.65,0.25))
try check(tilted.handles(object: 0,vertex: 1,frame: 3)[1]!.distance(to: Vec2(0.65,0.25)) < 1e-8)
var invalid = warp
invalid.scene?.primary.map = .init(width: Int.max,height: 3,rgba: Data())
rejects { try invalid.validate() }
var corrupted = q
corrupted.assets[0].pngBase64 = Data(png.dropLast(8)).base64EncodedString()
rejects { try MeshStage.mapQuad(id: quad,object: 0,source: image.id,in: &corrupted) }
let unposed = try MeshStage.obj(edited.exportSceneOBJ(frame: 0))
let posed = try MeshStage.obj(edited.exportSceneOBJ(frame: 2))
precondition(posed.vertices.count == a.vertices.count+b.vertices.count && posed.vertices != unposed.vertices)
print("PASS embedded PNG projective quad, UV midpoint",center,"drag unprojection, nested rotations, world-space OBJ export")

// Fully transparent texels do not win the depth test. A half-alpha
// foreground occupies exactly two of four subsamples.
var holes = try MeshStage.make(shape: "quad",in: base())
try holes.setSurface(.init(width: 1,height: 1,rgba: Data([128,0,0,128])),on: 0)
try check(pixel(render(holes),96,96) == [255,0,0,128])
var rear = try MeshStage.make(shape: "quad",in: base())
rear.color = blue
try holes.appendObject(rear)
try holes.setSceneValue(object: 1,channel: "x",value: 0)
try holes.setSceneValue(object: 1,channel: "z",value: -0.2)
try holes.setSurface(.init(width: 1,height: 1,rgba: Data([0,0,0,0])),on: 0)
try check(pixel(render(holes),96,96) == pixel(render(rear),96,96))
var clippedMap = mapped
try clippedMap.setSceneValue(object: 0,channel: "yaw",value: 65)
try clippedMap.setSceneValue(object: -1,channel: "z",value: 2.8)
try clippedMap.setSceneValue(object: -1,channel: "focal",value: 0.22)
try check(area(render(clippedMap)) > 0)
print("PASS texture behind eye, half coverage, transparent texels do not occlude")
var scene = warp
scene.frames = 12; scene.side = 384
try scene.setSceneValue(object: 0,channel: "z",value: -0.55)
try scene.setSceneValue(object: 0,channel: "yaw",value: 20)
try scene.setSceneValue(object: 0,channel: "roll",value: 13)
try scene.setSceneValue(object: 0,channel: "spin",value: -38)
try scene.appendObject(b)
try scene.appendObject(a)
try scene.setObjectColor(1,color: "#FE8958")
try scene.setObjectColor(2,color: "#34EACE")
for (i,k,v) in [(1,"x",-0.7),(1,"dx",1.4),(1,"z",0.15),(1,"yaw",25.0),(1,"spin",95.0),
                (2,"x",0.67),(2,"dx",-1.4),(2,"z",-0.12),(2,"dz",0.62),(2,"spin",-100.0),
                (-1,"dx",0.09),(-1,"dy",-0.12),(-1,"focal",1.13)] {
    try scene.setSceneValue(object: i,channel: k,value: v)
}
try save(scene,"scene")
print("PASS 12-frame scene, three independent objects, moving camera, world-depth crossing and animated texture; pack + HTML emitted")

// OBJ UV seams, full per-sample transparency and independent retained edits.
do {
    var p = try StudioUVFixture.source()
    let old = p, id = p.layers[1].id
    var host = try StudioUVFixture.edited(p)
    let atlas = host.scene!.primary.atlas!
    precondition(atlas.points.count == 6 && atlas.faces == [.init(0,1,2),.init(3,4,5)])
    let exported = try host.exportOBJ()
    let copy = try MeshStage.obj(exported)
    precondition(copy.vertices == host.vertices && copy.triangles == host.triangles &&
                 copy.scene?.primary.atlas?.faces == atlas.faces && copy.scene?.primary.atlas?.points == atlas.transformed())
    precondition(!String(decoding:exported,as:UTF8.self).contains("PRIVATE"))
    try exported.write(to:out.appendingPathComponent("islands.obj"))
    var undo = History()
    undo.record(current:p,time:0,label:"UV")
    try host.bake(name:"风帆",replacing:id,in:&p)
    let updated = p.layers[1].meshStage!
    precondition(updated.checksums != old.layers[1].meshStage!.checksums && Set(updated.checksums).count == 7)
    precondition(old.layers[1].childIDs == p.layers[1].childIDs && old.layers[0] == p.layers[0])
    print("PASS C07 edit: OBJ positive/negative face-corner indices, separate UV islands on shared deformed v3, transformed vt round trip and retained 7 frame IDs.")
    let reopened = try StudioUVFixture.write(p,out,"islands")
    precondition(reopened == p && undo.undo(current:reopened,time:0)?.0 == old && undo.redo(current:old,time:0)?.0 == p)
    var rebaked = reopened
    try MeshStage.change(id:id,channel:"light",value:18,in:&rebaked)
    precondition(rebaked.layers[1].meshStage?.checksums == updated.checksums)
    try MeshStage.editScene(id:id,object:0,channel:"uvy",value:-0.21,in:&rebaked)
    precondition(rebaked.layers[1].meshStage?.checksums != updated.checksums)
    try MeshStage.mapQuad(id:id,object:0,source:nil,in:&rebaked)
    precondition(rebaked.layers[1].meshStage?.scene?.primary.atlas?.offset.y == -0.21)
    print("PASS C07 reopen: native project pack equality, one undo + redo, rebake stable, post-reopen UV edit changes pixels, unmap retains chart.")
    var cube = try MeshStage.make(shape:"cube",in:p)
    cube.side = 192; cube.yaw = 0; cube.pitch = 0
    let surface = host.scene!.primary.map!
    try cube.setSurface(surface,on:0)
    precondition(cube.scene?.primary.atlas?.automatic == true && cube.scene?.primary.atlas?.faces.count == 12)
    try cube.appendObject(host)
    try cube.setSceneValue(object:1,channel:"z",value:0.85)
    precondition(cube.scene?.objects[0].pose.atlas == atlas && cube.scene?.objects[0].pose.blendAlpha == 0.65)
    let combined = try cube.exportSceneOBJ(frame:0)
    try combined.write(to:out.appendingPathComponent("combined.obj"))
    let combinedReopen = try MeshStage.obj(combined)
    precondition(combinedReopen.scene!.primary.atlas!.points.count == 10)
    precondition(combinedReopen.scene!.primary.atlas!.faces.last == .init(7,8,9))
    let beforeChild = try render(cube)
    try cube.setSceneValue(object:1,channel:"uvturn",value:90)
    try check(beforeChild != render(cube))
    try cube.setSceneValue(object:1,channel:"blend",value:0)
    precondition(cube.scene?.objects[0].pose.blendAlpha == nil)
    try save(cube,"box")
    let concave = "v 0 0 0\nv 2 0 0\nv 2 2 0\nv 1 1 0\nv 0 2 0\nvt 0 0\nvt 1 0\nvt 1 1\nvt 0.5 0.5\nvt 0 1\n"
    let split = try MeshStage.obj(Data((concave+"f 1/1 2/2 3/3 4/4 5/5\nf 1 2 3").utf8))
    precondition(split.scene?.primary.atlas?.faces == Array(split.triangles.prefix(3)) + [.init(repeating:-1)])
    for bad in ["f 1/1 2/2 3/6","f 1/-6 2/2 3/1","f 1/1 2/2 3","f 1/1 2/2 1/3",
                "vt nan 0","vt 0 1 2","vt inf 0","vt 0 80000","f 1/0 2/1 3/2",
                "f 1/-9223372036854775808 2/1 3/2"] {
        rejects { _ = try MeshStage.obj(Data((concave+bad).utf8)) }
    }
    for (i,k,v) in [(0,"uvturn",361.0),(-1,"tile",1),(0,"uscale",0),(0,"uvx",Double.nan),(0,"uvy",65),
                    (0,"vscale",33),(0,"tile",0.5),(0,"opacity",1.0001),(0,"blend",-1),(-1,"opacity",0)] {
        rejects { try MeshStage.editScene(id:id,object:i,channel:k,value:v,in:&p) }
        precondition(reopened == p)
    }
    for face in [MeshStage.Triangle(0,1,-1),.init(Int.max,0,1),.init(Int.min,0,0)] {
        var broken = p
        broken.layers[1].meshStage?.scene?.primary.atlas?.faces[0] = face
        rejects { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
    }
    var malformed = p
    malformed.layers[1].meshStage?.scene?.primary.atlas?.faces.removeLast()
    rejects { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
    malformed = p
    malformed.layers[1].meshStage?.scene?.camera.blendAlpha = 1
    rejects { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
    print("PASS C07 constraints: box mapping, concave polygon, mixed UV, transformed child UV, 25 malformed OBJ / document / unsafe edits refused.")
    try host.setSceneValue(object:-1,channel:"near",value:3.05)
    try save(host,"clipuv")
}

func crossedGlass(_ reversed: Bool, backing: Bool = false) throws -> MeshStage {
    var a = try MeshStage.make(shape:"quad",in:base()); a.side = 192
    var b = a
    try a.setSurface(.init(width:1,height:1,rgba:Data([157,0,0,157])),on:0)
    try b.setSurface(.init(width:1,height:1,rgba:Data([0,0,219,219])),on:0)
    var m = reversed ? b : a
    try m.appendObject(reversed ? a : b)
    for k in ["sx","sy","sz"] { try m.setSceneValue(object:1,channel:k,value:1) }
    try m.setSceneValue(object:1,channel:"x",value:0)
    for i in 0...1 {
        let red = (i == 0) != reversed
        try m.setSceneValue(object:i,channel:"yaw",value:red ? 36 : -36)
        try m.setSceneValue(object:i,channel:"opacity",value:red ? 0.61 : 0.72)
    }
    if backing {
        var middle = try MeshStage.make(shape:"quad",in:base())
        try middle.setSurface(.init(width:1,height:1,rgba:Data([0,255,0,255])),on:0)
        try m.appendObject(middle)
        try m.setSceneValue(object:2,channel:"x",value:0)
    }
    return m
}
let glass = try crossedGlass(false)
let sheet = try render(glass)
try check(sheet == render(crossedGlass(true)))
try save(glass,"glass")
let stopped = try crossedGlass(false,backing:true)
try check(render(stopped) == render(crossedGlass(true,backing:true)))
try save(stopped,"backed")
var frontPane = try MeshStage.make(shape:"quad",in:base())
try frontPane.setSceneValue(object:0,channel:"opacity",value:0.37)
let transparent = try render(frontPane)
for j in 50...141 { precondition(pixel(transparent,j,j)[3] == 94) }
try frontPane.setSceneValue(object:0,channel:"opacity",value:0)
try check(area(render(frontPane)) == 0)
print("PASS C07 blend: intersecting textured surfaces, order invariant with and without a late opaque occluder; all 92 diagonal samples single-covered.")

try await projectCameraNative(folder:out.appendingPathComponent("C02-Camera",isDirectory:true))
try await meshDepthNative(folder:out.appendingPathComponent("C06-Depth",isDirectory:true))
