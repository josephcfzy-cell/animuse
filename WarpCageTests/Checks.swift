let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
var checks = 0
func check(_ ok:Bool, _ note:String = "", line:Int = #line) {
    if !ok { fatalError("WarpCage \(line) \(note)") }
    checks += 1
}
func close(_ a:Vec2,_ b:Vec2,line:Int = #line) {
    check(a.distance(to:b) < 1e-5,"\(a) != \(b)",line:line)
}
func reject(_ block:() throws -> Void,line:Int = #line) {
    do { try block(); fatalError("Accepted invalid edit at \(line)") }
    catch { checks += 1 }
}
let rect = Rect(minX:16,minY:24,maxX:304,maxY:168)
let center = rect.center
let travel = Vec2(36,-20)
let binding = Bone(name:"风向",head:center)
func panel(image:Bool) -> Project {
    var p = Project(name:image ? "风帆 · PNG" : "风帆 · 矢量")
    p.canvasWidth = 320; p.canvasHeight = 192; p.duration = 1.125; p.fps = 24
    p.transparentBackground = false; p.backgroundHex = "#0B1327"
    let a = rect.minX, b = rect.minY, w = Int(rect.width), h = Int(rect.height)
    if image {
        var rgba = [UInt8]()
        for y in 0..<h { for x in 0..<w {
            let point = Vec2(a+Double(x)+0.5,b+Double(y)+0.5)
            var color:[UInt8] = y < 72 ? [46,91,135,255] : [16,56,82,255]
            if (x+2*y)%48 < 2 { color = [61,134,165,255] }
            if min(x,w-1-x,y,h-1-y) <= 2 { color = [110,233,225,255] }
            if point.distance(to:center)<17 { color = [255,169,67,255] }
            if point.distance(to:Vec2(78,53))<7 { color = [228,66,132,255] }
            rgba += color
        }}
        let png = APNGEncoder.encode(frames:[.init(rgba:rgba,width:w,height:h,delayNum:1,delayDen:24)])
        let asset = Asset(name:"纹理",pngBase64:png.base64EncodedString())
        p.assets = [asset]
        p.layers = [Layer(name:"网格 PNG",kind:.image,assetID:asset.id,pivot:center,bounds:rect)]
    } else {
        func box(_ lo:Vec2,_ hi:Vec2,_ hex:String) -> VectorShape {
            VectorShape(fillHex:hex,commands:Shapes.polygon([lo,Vec2(hi.x,lo.y),hi,Vec2(lo.x,hi.y)]))
        }
        var shapes = [box(Vec2(16,24),Vec2(304,168),"#6EE9E1"),box(Vec2(19,27),Vec2(301,165),"#2E5B87"),
                      box(Vec2(19,96),Vec2(301,165),"#103852")]
        for i in 1..<12 {
            let x = 16+Double(i)*24
            shapes.append(box(Vec2(x-1,27),Vec2(x+1,165),"#3D86A5"))
        }
        for i in 1..<6 {
            let y = 24+Double(i)*24
            shapes.append(box(Vec2(19,y-1),Vec2(301,y+1),"#3D86A5"))
        }
        shapes.append(VectorShape(fillHex:"#FFA943",commands:Shapes.circle(center:center,r:17)))
        shapes.append(VectorShape(fillHex:"#E44284",commands:Shapes.circle(center:Vec2(78,53),r:7)))
        p.layers = [Layer(name:"矢量网格",kind:.vector,art:VectorArt(shapes:shapes),pivot:center,bounds:rect)]
    }
    return p
}
func output(_ p:Project,_ name:String) throws {
    let url = out.appendingPathComponent(name+".animuse-pack")
    try ProjectPack.save(p,audioURL:nil,to:url)
    let read = try ProjectPack.load(Data(contentsOf:url)).0
    check(read == p)
    let page = HTMExport.encode(project:read,audio:nil,options:.init(fps:p.fps))
    check(page.contains("ANIMUSE-RUNTIME-END"), name)
    try Data(page.utf8).write(to:out.appendingPathComponent(name+".html"))
    for f in [0,12,24] {
        let svg = try StandaloneSVG.encode(read,time:Double(f)/24)
        try svg.write(to:out.appendingPathComponent("\(name)-\(f).svg"))
    }
}
func test(_ image:Bool) throws -> Project {
    var p = panel(image:image)
    let old = p, layer = p.layers[0], id = layer.id
    check(!String(decoding:try JSONEncoder().encode(p),as:UTF8.self).contains("warpCage"))
    func key(_ i:Int,_ delta:Vec2,_ t:Double = 1,_ b:UUID? = nil) throws {
        try p.setWarpCage(layerID:id,columns:2,rows:2,vertex:i,offset:delta,time:t,easing:.linear,bone:b)
    }
    reject { try key(9,.zero) }; reject { try key(-1,.zero) }
    reject { try key(4,.zero,-1) }; reject { try key(4,.zero,2) }
    reject { try key(4,Vec2(.nan,0)) }; reject { try key(4,Vec2(144,0)) }
    reject { try key(4,Vec2(-260,-200)) }; reject { try key(4,.zero,0,UUID()) }
    reject { try p.setWarpCage(layerID:id,columns:Int.max,rows:1,vertex:0,offset:.zero,time:0) }
    check(p == old)
    try key(4,travel)
    let basic = p
    check(p.layers[0].warpCage!.keys.count == 2)
    check(p.layers[0].hasCurvers && AnimatedLayerIndex(p).authored.contains(id))
    let ghosts = TraceSettings(mode:.selectedKeys).samples(in:p,at:0.5,count:2,layerID:id)
    check(ghosts.map(\.time).sorted() == [0,1])
    reject { try p.setWarpCage(layerID:id,columns:3,rows:2,vertex:0,offset:.zero,time:0) }
    reject { try p.splitWarpCage(layerID:id,face:0,u:0.5,v:0.5) }
    reject { try p.splitWarpCage(layerID:id,face:Int.max,u:0.25,v:0.25) }
    reject { try p.flipWarpEdge(layerID:id,vertex:0,other:1) }
    reject { try p.rebindWarpPin(layerID:id,vertex:0,local:Vec2(18,27)) }
    reject { try p.rebindWarpPin(layerID:id,vertex:4,local:Vec2(16,24)) }
    check(p == basic)
    try p.splitWarpCage(layerID:id,face:0,u:0.33,v:0.33)
    let mesh0 = p.layers[0].warpCage!
    check(mesh0.rest.count == 10 && mesh0.triangles.count == 30 && mesh0.keys.allSatisfy({$0.controls.count == 10}))
    for t in [0.0,0.25,0.5,1] {
        let before = try CurverField(layer:basic.layers[0],pose:Pose(project:basic,time:t))
        let after = try CurverField(layer:p.layers[0],pose:Pose(project:p,time:t))
        for x in stride(from:16,through:304,by:12) {
            for y in stride(from:24,through:168,by:12) {
                close(before.apply(Vec2(Double(x),Double(y))),after.apply(Vec2(Double(x),Double(y))))
            }
        }
    }
    try key(9,Vec2(-9,8))
    try p.rebindWarpPin(layerID:id,vertex:9,local:Vec2(78,53))
    let rebound = p.layers[0].warpCage!
    close(rebound.keys.last!.controls[9],Vec2(69,61)); close(rebound.keys[0].controls[9],Vec2(78,53))
    try p.flipWarpEdge(layerID:id,vertex:2,other:4)
    check(rebound.triangles != p.layers[0].warpCage!.triangles)
    try key(1,Vec2(2,-10)); try key(7,Vec2(-2,9))
    check(p.layers[0].warpCage!.keys.count == 2)
    check(p.layers[0].art == old.layers[0].art && p.assets == old.assets)
    try ProjectFile.validate(p)
    let mesh = p.layers[0].warpCage!
    for i in 0...24 {
        let t = Double(i)/24, pose = Pose(project:p,time:t), l = p.layers[0]
        let field = try CurverField(layer:l,pose:pose)
        let pin = center+travel*t
        close(field.apply(center),pin)
        close(field.inverse(pin,near:center)!,center)
        close(field.apply(Vec2(78,53)), Vec2(78-9*t,53+8*t))
        if image {
            let grid = try CurverImageGrid(layer:l,pose:pose)
            check(grid.indices.map(Int.init) == mesh.triangles && grid.source == mesh.rest)
            close(grid.vertices[4],pin); close(grid.uv[4],Vec2(0.5,0.5)); close(grid.uv[9],Vec2(62.0/288.0,29.0/144.0))
            for (i,m) in grid.transforms().enumerated() {
                for j in 0..<3 {
                    let k = Int(grid.indices[i*3+j])
                    close(m.apply(grid.source[k]),grid.vertices[k])
                }
            }
            let padded = try CurverImageGrid(layer:l,pose:pose,padded:rect.insetBy(-4,-4))
            check(padded.indices.count == grid.indices.count+6*mesh.perimeter.count)
            close(padded.vertices[4],pin); close(padded.uv[4],Vec2(0.5,0.5))
        } else {
            let sample = VectorPointPose(layer:l,pose:pose)!
            let output = try sample.renderedArt(layer:l,pose:pose)
            check(RenderInputs.pointFrame(layer:l,pose:pose)?.art == output)
            check(output.shapes.count == l.art!.shapes.count)
            if i>0 { check(output.shapes[0].commands.count > 5) }
        }
    }
    let vm = AppModel()
    vm.project = old
    try vm.installWarpCage(layerID:id,mesh:mesh,at:1)
    check(vm.project == p && vm.paused && vm.revised == 1)
    try vm.installWarpCage(layerID:id,mesh:mesh,at:1)
    check(vm.revised == 1 && vm.history.undoStack.count == 1)
    check(vm.history.undo(current:p,time:1)?.0 == old)
    check(vm.history.redo(current:old,time:0)?.0 == p)
    try vm.removeWarpCage(layerID:id,time:1)
    check(vm.project.layers[0].warpCage?.keys.count == 1)
    try vm.removeWarpCage(layerID:id)
    check(vm.project == old)
    var malformed = p
    malformed.layers[0].warpCage?.triangles[2] = Int.max
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
    malformed = p; malformed.layers[0].warpCage?.keys[1].controls.removeLast()
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
    malformed = p; malformed.layers[0].warpCage?.triangles.replaceSubrange(0..<3,with:Array(mesh.triangles[3..<6]))
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
    malformed = p; malformed.layers[0].warpCage?.keys[1].time = 0
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
    malformed = p; malformed.layers[0].warpCage?.bones[9] = UUID()
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
    malformed = p; malformed.layers[0].warpCage?.keys[1].controls = mesh.rest.map { center*2-$0 }
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
    var rig = basic; var driver = binding
    driver.anim.x.setKey(time:0,value:8)
    rig.bones = [driver]
    try rig.setWarpCage(layerID:id,columns:2,rows:2,vertex:4,offset:travel,time:1,bone:driver.id)
    close(try CurverField(layer:rig.layers[0],pose:Pose(project:rig,time:1)).apply(center),center+travel+Vec2(8,0))
    var host = Project()
    let link = try LinkedScenes.attach(source:rig,sourceID:"sail",sourceLayerID:id,hostID:"host",to:&host)
    let mapped = host.linkedSceneList[0].layers[id]!
    check(host.layer(mapped)!.warpCage!.bones[4] == host.bones[0].id && host.bones[0].id != driver.id)
    reject { try host.removeWarpCage(layerID:mapped) }
    try LinkedScenes.refresh(link,source:old,hostID:"host",in:&host)
    check(host.layer(mapped)?.warpCage == nil)
    var clone = Project()
    _ = Clipboard.paste(Clipboard.copyLayer(id,from:rig,includeBones:true),into:&clone,layerOffset:.zero,boneOffset:.zero)
    check(clone.bones.count == 1 && clone.layers[0].warpCage!.bones[4] == clone.bones[0].id)
    rig.removeBone(driver.id)
    check(rig.layers[0].warpCage!.bones[4] == nil)
    var ripple = p
    try TimelineRipple.apply(atFrame:12,frames:6,in:&ripple)
    for f in 0...30 {
        let t = Double(f)/24, original = f<=12 ? f : max(12,f-6)
        close(ripple.layers[0].warpCage!.sample(at:t)!.controls[4],center+travel*(Double(original)/24))
    }
    try output(p,image ? "Cage-image" : "Cage-vector")
    return p
}
let vector = try test(false), image = try test(true)
var duo = vector
duo.name = "光帆 · Vector + UV"
duo.canvasWidth = 640
var right = image.layers[0]
right.order = 1; right.anim.x.setKey(time:0,value:320)
duo.layers.append(right); duo.assets = image.assets
try output(duo,"Tidal-Sails")
print("PASS \(checks) checks: cage transactions, insert/flip/repin, animated controls, analytic fold rejection, bone remap, ripple, UV and shared frames")
for imageKind in [false,true] {
    var p = panel(image:imageKind)
    let id = p.layers[0].id
    // Top width 144, bottom 288. The projected midpoint must land on
    // the two diagonals at y=72, not the affine interpolation y=96.
    for i in 0..<2 {
        try p.setWarpCage(layerID:id,columns:1,rows:1,vertex:i,offset:Vec2(i == 0 ? 72 : -72,0),time:1,easing:.linear)
    }
    let first = p
    reject { try p.setWarpCage(layerID:id,columns:1,rows:1,vertex:1,offset:Vec2(-240,60),time:1,easing:.linear) }
    check(p == first)
    for f in 0...24 {
        let t = Double(f)/24, pose = Pose(project:p,time:t)
        let top = 288-144*t
        let target = Vec2(160,24+144*top/(top+288))
        let field = try CurverField(layer:p.layers[0],pose:pose)
        close(field.apply(center),target)
        close(field.inverse(target,near:center)!,center)
        for x in stride(from:16,through:304,by:24) {
            for y in stride(from:24,through:168,by:24) {
                let point = Vec2(Double(x),Double(y))
                close(field.inverse(field.apply(point),near:point)!,point)
            }
        }
        if imageKind {
            let grid = try CurverImageGrid(layer:p.layers[0],pose:pose)
            check(grid.indices.count == 512*3)
            let i = grid.source.firstIndex(of:center)!
            close(grid.uv[i],Vec2(0.5,0.5)); close(grid.vertices[i],target)
        } else {
            check(RenderInputs.pointFrame(layer:p.layers[0],pose:pose)?.art != nil)
        }
    }
    let name = imageKind ? "Quad-image" : "Quad-vector"
    try output(p,name)
    let field = try CurverField(layer:p.layers[0],pose:Pose(project:p,time:1))
    try p.splitWarpCage(layerID:id,face:0,u:0.25,v:0.25)
    let mesh = p.layers[0].warpCage!
    check(!mesh.isPerspectiveQuad)
    close(mesh.keys[1].controls[4],field.apply(mesh.rest[4]))
}
print("PASS \(checks) cumulative: live four-pin perspective, inverse UV map, convexity guard, topology conversion")
