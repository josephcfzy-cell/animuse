let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory:true)
var checks = 0
func check(_ ok: Bool, _ message: String = "", line: Int = #line) {
    if !ok { fatalError("Curver \(line): \(message)") }
    checks += 1
}
func reject(_ edit: () throws -> Void, line: Int = #line) {
    do { try edit(); fatalError("unexpected success \(line)") } catch { checks += 1 }
}
func close(_ x: Vec2, _ y: Vec2, _ tolerance: Double = 0.001, line: Int = #line) {
    check(x.distance(to:y) < tolerance, "\(x) not \(y)",line:line)
}
func send(_ p: Project, _ name: String, frames: [Int] = []) throws {
    let url = out.appendingPathComponent(name + ".animuse-pack")
    try ProjectPack.save(p, audioURL:nil, to:url)
    let read = try ProjectPack.load(Data(contentsOf:url)).0
    check(read == p)
    let page = HTMExport.encode(project:read,audio:nil,options:.init(fps:p.fps))
    check(page.contains("ANIMUSE-RUNTIME-END"), name)
    try Data(page.utf8).write(to:out.appendingPathComponent(name + ".html"))
    for f in frames {
        let data = try StandaloneSVG.encode(read,time:Double(f)/Double(p.fps))
        try data.write(to:out.appendingPathComponent("\(name)-\(f).svg"))
    }
}
func blank() -> Project {
    var p = Project(name:"Sail")
    p.canvasWidth = 320; p.canvasHeight = 192; p.fps = 24; p.duration = 1.5
    p.transparentBackground = false; p.backgroundHex = "#0B1530"
    return p
}
func layer(_ shapes: [VectorShape], name: String = "Sail", order: Int = 0) -> Layer {
    let art = VectorArt(shapes:shapes)
    return Layer(name:name,kind:.vector,order:order,art:art,pivot:art.bounds.center,bounds:art.bounds)
}
func strip(_ hex: String, _ y:Double, _ h:Double, _ left:Double = 32, _ right:Double = 288) -> VectorShape {
    VectorShape(fillHex:hex,commands:Shapes.polygon([Vec2(left,y-h),Vec2(right,y-h),Vec2(right,y+h),Vec2(left,y+h)]))
}
let vm = AppModel()
vm.project = blank()
let shape = layer([strip("#F4C759",110,8)])
vm.project.layers.append(shape)
let legacy = vm.project, id = shape.id
let a = Vec2(32,110), b = Vec2(288,110)
let straight = [a,Vec2(160,110),b]
let arc = [a,Vec2(160,48),b]
let widths = [1.0,1.75,1]
let old = try JSONEncoder().encode(legacy)
check(!String(decoding:old,as:UTF8.self).contains("curvers"))
check(try ProjectFile.decode(old) == legacy)
func put(_ points:[Vec2] = arc, _ scales:[Double] = widths, _ time: Double = 1,
         at index:Int = 0, radius:Double = 0, compress:Bool = true, bones:[UUID?] = []) throws {
    try vm.setCurver(layerID:id,index:index,start:a,end:b,controls:points,widths:scales,compress:compress,time:time,easing:.linear,bones:bones,radius:radius)
}
reject { try put([],[]) }
reject { try put([a,a],[1,1]) }
reject { try put(arc,[1,1]) }
reject { try put(arc,[1,.nan,1]) }
reject { try put(arc,[1,0.049,1]) }
reject { try put(arc,[1,8.01,1]) }
reject { try put(arc,widths,-0.1) }
reject { try put(arc,widths,1.501) }
reject { try put(at:1) }
reject { try put(at:-1) }
reject { try put(radius:-1) }
reject { try put(bones:[nil,UUID(),nil]) }
reject { try put([a,Vec2(.nan,12),b]) }
check(vm.project == legacy && !vm.paused && vm.history.undoStack.isEmpty)
try put()
let arch = vm.project
check(vm.revised == 1 && vm.paused)
check(arch.layers[0].art == shape.art && !arch.layers[0].hasPointKeys)
check(arch.layers[0].curvers?.count == 1 && arch.layers[0].curvers?[0].keys.count == 2)
try put()
check(vm.revised == 1 && vm.history.undoStack.count == 1)
let undone = vm.history.undo(current:arch,time:1)!
check(undone.0 == legacy)
check(vm.history.redo(current:undone.0,time:0)?.0 == arch)
check(AnimatedLayerIndex(arch).authored.contains(id))
let ghosts = TraceSettings(mode:.selectedKeys).samples(in:arch,at:0.5,count:2,layerID:id)
check(ghosts.map(\.time).sorted() == [0,1])
for i in 0...24 {
    let t = Double(i)/24, pose = Pose(project:arch,time:t)
    let field = try CurverField(layer:arch.layers[0],pose:pose)
    close(field.apply(a),a); close(field.apply(b),b)
    close(field.apply(Vec2(160,110)),Vec2(160,110-62*t))
    close(field.apply(Vec2(160,118)),Vec2(160,118-56*t))
    let art = RenderInputs.pointFrame(layer:arch.layers[0],pose:pose)!.art!
    let sample = VectorPointPose(layer:arch.layers[0],pose:pose)!
    check(try sample.renderedArt(layer:arch.layers[0],pose:pose) == art)
    if i > 0 { check(art.shapes[0].commands.count > 10 && art.bounds.minY <= 102-68*t) }
    let ref = PointEditing.points(in:sample.posed)[0]
    let dest = ref.position + Vec2(0.75,0.25)
    close(sample.localTarget(field.apply(dest),for:ref.ref)!,dest)
}
try send(arch,"vector",frames:[0,12,24])
var matte = arch
matte.layers[0].visible = false
var paper = layer([strip("#46ECC1",96,96,0,320)],name:"Mask Paper",order:1)
paper.maskLayerID = id; matte.layers.append(paper)
try send(matte,"stencil",frames:[0,12,24])
var broken = arch
broken.layers[0].curvers![0].keys[1].time = 0
reject { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
broken = arch
broken.layers[0].curvers![0].keys[1].controls.removeLast()
reject { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
broken = arch
broken.layers[0].curvers![0].bones = [nil,UUID(),nil]
reject { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
var held = arch
held.layers[0].curvers![0].keys[0].hold = true
check(held.layers[0].curvers![0].sample(at:0.9999)!.controls == straight)
check(held.layers[0].curvers![0].sample(at:1)!.controls == arc)
try vm.removeCurver(layerID:id,index:0,time:1)
check(vm.project.layers[0].curvers![0].keys.count == 1)
try vm.removeCurver(layerID:id,index:0)
check(vm.project == legacy)
try put([a,Vec2(160,110)],[1,2],0)
var field = try CurverField(layer:vm.project.layers[0],pose:Pose(project:vm.project,time:0))
close(field.apply(b),Vec2(160,110)); close(field.apply(Vec2(288,120)),Vec2(160,130))
try put([a,Vec2(160,110)],[1,2],0,compress:false)
field = try CurverField(layer:vm.project.layers[0],pose:Pose(project:vm.project,time:0))
close(field.apply(b),b)
reject { try put() }
vm.project = legacy
try put([a + Vec2(0,-10),b + Vec2(0,-10)],[1,1],0,radius:20)
field = try CurverField(layer:vm.project.layers[0],pose:Pose(project:vm.project,time:0))
close(field.apply(Vec2(60,110)),Vec2(60,100))
close(field.apply(Vec2(60,120)),Vec2(60,115))
close(field.apply(Vec2(60,132)),Vec2(60,132))
for i in 1...3 { try put([a + Vec2(1,0),b + Vec2(1,0)],[1,1],0,at:i) }
try put([a + Vec2(1,0),b + Vec2(1,0)],[1,1],0,at:4)
check(vm.project.layers[0].curvers?.count == 5)
// The per-layer limit is CurverTrack.capacity (raised from 5 for Moho parity):
// fill to the limit, refuse one more, then step back to the five-track scene.
for i in 5..<CurverTrack.capacity { try put([a + Vec2(1,0),b + Vec2(1,0)],[1,1],0,at:i) }
check(vm.project.layers[0].curvers?.count == CurverTrack.capacity)
reject { try put(at:CurverTrack.capacity) }
for i in stride(from:CurverTrack.capacity - 1,through:5,by:-1) { try vm.removeCurver(layerID:id,index:i) }
check(vm.project.layers[0].curvers?.count == 5)
let five = try ProjectFile.decode(JSONEncoder().encode(vm.project))
close(try CurverField(layer:five.layers[0],pose:Pose(project:five,time:0)).apply(Vec2(60,110)),Vec2(64,100))
try vm.removeCurver(layerID:id,index:4)
field = try CurverField(layer:vm.project.layers[0],pose:Pose(project:vm.project,time:0))
close(field.apply(Vec2(60,110)),Vec2(63,100))
// Smart driver on a separate root rotates the last control, not the base artwork.
vm.project = legacy
var driver = Bone(name:"Lever")
driver.anim.rotation.setKey(time:0,value:45)
let tip = Bone(name:"Fin",head:Vec2(260,110))
vm.project.bones = [driver,tip]
vm.project.smartBones = [SmartBone(name:"Tail",boneID:driver.id,targets:[SmartBoneTarget(kind:.boneRotation,targetID:tip.id,from:0,to:90)])]
try put(straight,[1,1,1],0,bones:[nil,nil,tip.id])
let rig = vm.project
field = try CurverField(layer:rig.layers[0],pose:Pose(project:rig,time:0))
close(field.apply(b),Vec2(260,138))
var clone = Project()
_ = Clipboard.paste(Clipboard.copyLayer(id,from:rig,includeBones:true),into:&clone,layerOffset:.zero,boneOffset:.zero)
check(clone.bones.count == 1 && clone.layers[0].curverBoneIDs == [clone.bones[0].id] && clone.bones[0].id != tip.id)
try ProjectFile.validate(clone)
var host = Project()
let link = try LinkedScenes.attach(source:rig,sourceID:"wind",sourceLayerID:id,hostID:"host",to:&host)
check(host.bones.count == 2)
let mapped = host.linkedSceneList[0].layers[id]!
let linked = host.layer(mapped)!
close(try CurverField(layer:linked,pose:Pose(project:host,time:0)).apply(b),Vec2(260,138))
reject { try host.removeCurver(layerID:mapped,index:0) }
vm.project.removeBone(tip.id)
check(vm.project.layers[0].curverBoneIDs.isEmpty)
try ProjectFile.validate(vm.project)
try LinkedScenes.refresh(link,source:legacy,hostID:"host",in:&host)
check(host.layer(mapped)?.hasCurvers == false)
var pixels = [UInt8]()
for y in 0..<16 {
    for x in 0..<256 {
        let color:[UInt8] = x<80 ? [245,102,64,255] : x<176 ? [246,199,89,255] : [70,236,193,255]
        pixels += y == 0 || y == 15 ? [255,255,255,255] : color
    }
}
let bitmap = APNGEncoder.encode(frames:[.init(rgba:pixels,width:256,height:16,delayNum:1,delayDen:24)])
let asset = Asset(name:"Strip",pngBase64:bitmap.base64EncodedString())
var imageProject = blank()
imageProject.assets = [asset]
imageProject.layers = [Layer(name:"Streamer",kind:.image,assetID:asset.id,bounds:Rect(minX:32,minY:102,maxX:288,maxY:118))]
let imageID = imageProject.layers[0].id
try imageProject.setCurver(layerID:imageID,index:0,start:a,end:b,controls:arc,widths:widths,compress:true,time:1,easing:.linear)
for frame in 0...24 {
    let pose = Pose(project:imageProject,time:Double(frame)/24)
    let mesh = try CurverImageGrid(layer:imageProject.layers[0],pose:pose)
    check(mesh.vertices.count == mesh.source.count && mesh.indices.count == 432)
    for (i,m) in mesh.transforms().enumerated() {
        for j in 0..<3 {
            let k = Int(mesh.indices[i*3+j])
            close(m.apply(mesh.source[k]),mesh.vertices[k],1e-6)
        }
    }
}
try send(imageProject,"image",frames:[0,12,24])
print("PASS \(checks) checks: commands, history, curved vector + PNG UVs, knots, falloff, compression, links, pack and HTML/SVG")

// Original animation "Night Wind": two separate live, keyed carp streamers.
// All artwork is editable native vector paths, not pre-rendered frames.
func nightWind() throws -> Project {
    var scene = blank()
    scene.name = "风过月湾 · Night Wind"; scene.duration = 3
    scene.canvasWidth = 800; scene.canvasHeight = 450
    scene.backgroundGradient = Gradient(stops:[
        GradientStop(offset:0,hex:"#071B38"),GradientStop(offset:0.65,hex:"#154E68"),
        GradientStop(offset:1,hex:"#42767C")],start:Vec2(0,0),end:Vec2(0,1))
    func stroke(_ color:String,_ width:Double,_ path:[PathCommand]) -> VectorShape {
        VectorShape(fillHex:"#00000000",strokeHex:color,strokeWidth:width,commands:path)
    }
    func circle(_ c:Vec2,_ r:Double,_ color:String) -> VectorShape {
        VectorShape(fillHex:color,commands:Shapes.circle(center:c,r:r))
    }
    var sky = [VectorShape]()
    let moon = Vec2(650,119)
    for i in (0...12).reversed() { sky.append(circle(moon,76+Double(i*i)*0.57,"#FCD99807")) }
    sky.append(circle(moon,75,"#FFE4A8"))
    sky.append(circle(moon+Vec2(2,-2),70,"#FFEFBE"))
    var rng = SeededRandom(seed:7)
    for i in 0..<135 {
        let c = Vec2(rng.range(0,800),rng.range(0,306))
        if c.distance(to:moon) < 90 { continue }
        if i % 14 == 0 {
            sky.append(VectorShape(fillHex:"#FFDE9B",commands:Shapes.polygon([
                c+Vec2(0,-4),c+Vec2(0.9,-1),c+Vec2(3.1,0),c+Vec2(0.9,1),
                c+Vec2(0,4),c+Vec2(-0.9,1),c+Vec2(-3.1,0),c+Vec2(-0.9,-1)])))
        } else { sky.append(circle(c,rng.range(0.35,1.25),i%2==0 ? "#A1E9EC98" : "#FFEABBBD")) }
    }
    scene.layers = [layer(sky,name:"月晕和星尘",order:1)]
    var bank = [VectorShape]()
    for j in 0..<3 {
        var ridge = [Vec2(0,455)]
        for i in 0...80 {
            let x = Double(i)*10, d = Double(j)
            let y = 310 + d*38 + 36*sin(x/83+2*d) + 10*sin(x/26+1.3*d) + 3*sin(x*0.48)
            ridge.append(Vec2(x,y))
        }
        ridge.append(Vec2(800,455))
        bank.append(VectorShape(fillHex:["#245368","#153D58","#0F2845"][j],commands:Shapes.polygon(ridge)))
    }
    for i in 0..<34 {
        let x = 544+Double(i)*9, y = 382 + 8*sin(x*0.06)
        let h = rng.range(5,35)
        bank.append(VectorShape(fillHex:"#10263C",commands:Shapes.polygon([
            Vec2(x-5,y+18),Vec2(x-5,y-h),Vec2(x,y-h-7),Vec2(x+6,y-h),Vec2(x+6,y+18)])))
        if i%4 != 0 { bank.append(strip("#FEC780",y-h+5,1.5,x-2,x+1)) }
    }
    bank.append(strip("#0B2038",424,36,-2,803))
    for i in 0..<75 {
        let y = rng.range(390,450)
        let x = rng.range(0,800)
        bank.append(strip((560...770).contains(x) && i%3==1 ? "#FFC5788A" : "#235069",y,0.7,x,x+rng.range(6,40)))
    }
    scene.layers.append(layer(bank,name:"远山与灯火",order:2))
    let pole = Vec2(83,37)
    var mast = [strip("#091828",246,209,78,88),strip("#B99262",246,209,85,87),circle(pole,11,"#101F31"),circle(pole,9,"#E9B572"),circle(pole+Vec2(3,-3),3,"#FFEAB4")]
    for i in 0..<6 { mast.append(strip("#DAC385",72+62*Double(i),2,75,91)) }
    for (y,x,h) in [(148.0,163.0,43.0),(278,146,29.24)] {
        mast.append(stroke("#F9DB9A",1.3,[.move(Vec2(x,y-h)),.line(Vec2(87,y)),.line(Vec2(x,y+h))]))
        mast.append(circle(Vec2(83,y),5.5,"#F8CF88"))
    }
    scene.layers.append(layer(mast,name:"风绳",order:3))
    for fish in 0...1 {
        let orange = fish == 0
        let x0:Double = orange ? 163:146, y0:Double = orange ? 148:278
        let scale:Double = orange ? 1:0.68
        let deep = orange ? "#A42C36" : "#145779", core = orange ? "#EE5D42" : "#23B6B2"
        let flash = orange ? "#FF9E55" : "#65E8CA", pale = orange ? "#FFE09E" : "#FFF0BD"
        var pieces = [VectorShape]()
        let body: [PathCommand] = [
            .move(Vec2(0,-43)),.cubic(c1:Vec2(104,-73),c2:Vec2(249,-48),to:Vec2(373,-23)),
            .quad(control:Vec2(437,-34),to:Vec2(503,-73)),.quad(control:Vec2(488,-24),to:Vec2(461,-2)),
            .quad(control:Vec2(490,24),to:Vec2(503,70)),.quad(control:Vec2(436,35),to:Vec2(373,23)),
            .cubic(c1:Vec2(254,54),c2:Vec2(98,65),to:Vec2(0,43)),.close]
        pieces.append(VectorShape(fillHex:core,commands:body))
        pieces.append(VectorShape(fillHex:deep,commands:[.move(Vec2(0,18)),
            .cubic(c1:Vec2(124,59),c2:Vec2(203,31),to:Vec2(373,16)),
            .line(Vec2(503,70)),.quad(control:Vec2(436,35),to:Vec2(373,23)),
            .cubic(c1:Vec2(254,54),c2:Vec2(98,65),to:Vec2(0,43)),.close]))
        pieces.append(VectorShape(fillHex:flash,commands:[.move(Vec2(0,-43)),
            .cubic(c1:Vec2(104,-73),c2:Vec2(249,-48),to:Vec2(373,-23)),
            .quad(control:Vec2(437,-34),to:Vec2(503,-73)),
            .line(Vec2(420,-15)),.quad(control:Vec2(190,-35),to:Vec2(0,-28)),.close]))
        for j in -1...1 {
            for i in 0..<7 {
                let u = 107+Double(i)*35+(j==0 ? 19:0)
                let h = 15.5 - 0.9*Double(i)
                let y = Double(j)*h*1.7
                let line:[PathCommand] = [.move(Vec2(u,y-h)),.quad(control:Vec2(u+34,y),to:Vec2(u,y+h))]
                pieces.append(stroke(i%3 == 1 ? pale : flash,4,line))
                pieces.append(circle(Vec2(u+4,y),2.5+(i%2==0 ? 1:0),deep))
            }
        }
        pieces.append(stroke(pale,5,[.move(Vec2(82,-49)),.quad(control:Vec2(133,2),to:Vec2(80,48))]))
        pieces.append(stroke(deep,6,[.move(Vec2(78,-48)),.quad(control:Vec2(124,2),to:Vec2(76,49))]))
        for dir in [-1.0,1.0] {
            for j in 0...2 {
                let n = Double(j)
                pieces.append(stroke(j==1 ? pale:deep,3,[.move(Vec2(386,dir*(2+6*n))),.line(Vec2(457+n*12,dir*(5+21*n)))]))
            }
        }
        let eye = Vec2(49,-8)
        pieces += [circle(eye,31,deep),circle(eye,27,pale),circle(eye,17,core),circle(eye+Vec2(-2,0),13,"#0B233A"),circle(eye+Vec2(2,-6),4.4,"#FFFEDE")]
        pieces.append(VectorShape(fillHex:pale,commands:[.move(Vec2(0,-43)),.line(Vec2(10,-46)),.line(Vec2(10,45)),.line(Vec2(0,43)),.close]))
        pieces.append(stroke("#091B33",2,[.move(Vec2(0,-42)),.line(Vec2(0,43))]))
        let art = VectorArt(shapes:pieces).transformed(by:.translation(Vec2(x0,y0)) * .scale(scale,scale))
        let ribbon = layer(art.shapes,name:orange ? "赤鲤 · 弧长压缩" : "青鲤 · 宽度起伏",order:10+fish)
        scene.layers.append(ribbon)
        let length = 503*scale
        for tick in 0...12 {
            let phase = 2*Double.pi*Double(tick)/12 + Double(fish)*1.2
            let u = 0.94 + 0.047*sin(phase)
            var keys = [Vec2](), widths = [Double]()
            for j in 0...6 {
                let s = Double(j)/6
                let offset = j < 2 ? 0 : scale * s * (48*sin(2*phase-6*s)+22*sin(phase-3*s))
                keys.append(Vec2(x0+s*length*u,y0+offset))
                widths.append(1+s*(0.11*cos(phase-6*s)))
            }
            try scene.setCurver(layerID:ribbon.id,index:0,start:Vec2(x0,y0),end:Vec2(x0+length,y0),
                                controls:keys,widths:widths,compress:true,time:Double(tick)/4,easing:.linear)
        }
    }
    return scene
}
try send(nightWind(),"Night-Wind",frames:[0,18,36,54])
print("PASS Night-Wind: 800×450 / 24 fps / two editable 7-handle streamer profiles with 26 pose keys")

// R11: the original ribbon is already curved. Neutral must leave *that*
// drawing alone; a positive and negative corrective adjust thickness and
// position directly, with no throwaway bones or baking of the source image.
let originalChecks = checks
let rest = [a,Vec2(160,70),b], unit = [1.0,1,1]
let arm = Bone(name:"摆幅")
let zero = Vec2.zero
let lower = [zero,Vec2(0,36),zero], upper = [zero,Vec2(0,-24),zero]
let broad = [1.0,1.5,1], fine = [1.0,0.75,1]
func arcStrip(_ x:Double) -> Double {
    let t = abs((x-160)/128)
    return 70 + 40*t*t
}
func fixture(bitmap:Bool) throws -> Project {
    var p = blank()
    var bone = arm
    bone.anim.rotation.keys = [Keyframe(time:0,value:-60,easing:.linear),Keyframe(time:0.5,value:0,easing:.linear),
                               Keyframe(time:1,value:60,easing:.linear)]
    p.bones = [bone]
    if bitmap {
        var rgba = [UInt8]()
        for y in 0..<72 {
            for x in 0..<256 {
                let center = arcStrip(Double(x)+32.5)
                let color:[UInt8] = abs(Double(y)+56.5-center)<8 ? [70,236,193,255] : [0,0,0,0]
                rgba += color
            }
        }
        let png = APNGEncoder.encode(frames:[.init(rgba:rgba,width:256,height:72,delayNum:1,delayDen:24)])
        let asset = Asset(name:"飘带",pngBase64:png.base64EncodedString())
        p.assets = [asset]
        p.layers = [Layer(name:"碧带",kind:.image,assetID:asset.id,bounds:Rect(minX:32,minY:56,maxX:288,maxY:128))]
    } else {
        let xs = stride(from:32.0,through:288.0,by:4.0).map { $0 }
        let line = xs.map { Vec2($0,arcStrip($0)-8) } + xs.reversed().map { Vec2($0,arcStrip($0)+8) }
        p.layers = [layer([VectorShape(fillHex:"#F4C759",commands:Shapes.polygon(line))],name:"金带")]
    }
    return p
}
for useImage in [false,true] {
    let app = AppModel()
    let source = try fixture(bitmap:useImage)
    let lid = source.layers[0].id
    app.project = source
    try app.setCurver(layerID:lid,index:0,start:a,end:b,controls:rest,widths:unit,compress:true,time:0,
                      easing:.linear,restPath:rest)
    let bound = app.project
    check(try CurverField(layer:bound.layers[0],pose:Pose(project:bound,time:0)).isIdentity)
    check(bound.layers[0].curvers?[0].restPath == rest)
    try app.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:60,offsets:lower,factors:broad)
    try app.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:-60,offsets:upper,factors:fine)
    let keyed = app.project
    check(app.history.undoStack.count == 3 && keyed.layers[0].curvers?[0].keys == bound.layers[0].curvers?[0].keys)
    check(keyed.assets == source.assets && keyed.layers[0].art == source.layers[0].art && keyed.bones == source.bones)
    check(keyed.layers[0].curvers?[0].dials?.first?.stops.map(\.angle) == [-60,60])
    check(keyed.layers[0].rigDriverIDs == [arm.id] && AnimatedLayerIndex(keyed).authored.contains(lid))
    reject { try app.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:0,offsets:lower,factors:broad) }
    reject { try app.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:30,offsets:lower,factors:[1,1]) }
    reject { try app.editCurverDial(layerID:lid,index:0,driver:UUID(),angle:30,offsets:lower,factors:broad) }
    reject { try app.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:30,offsets:lower,factors:[1,8.01,1]) }
    reject { try app.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:30,offsets:[a,Vec2(.nan,0),b],factors:broad) }
    reject { try app.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:30) }
    reject { try app.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:-60,offsets:lower) }
    reject { try app.setCurver(layerID:lid,index:0,start:a,end:b,controls:rest,widths:unit,compress:true,time:0,restPath:[a,a,b]) }
    reject { try app.setCurver(layerID:lid,index:0,start:a,end:b,controls:rest,widths:unit,compress:true,time:0,
                               restPath:[a,Vec2(500,110),b]) }
    check(keyed == app.project && app.history.undoStack.count == 3)
    print("PASS R11 EDIT \(useImage ? "PNG":"vector"): curved original axis, ±60° stop pair, 9 invalid writes refused and 3 distinct undo steps; art and keys preserved")
    let name = useImage ? "Rest-Image" : "Rest-Vector"
    try send(keyed,name,frames:[0,6,12,18,24])
    let reopened = try ProjectPack.load(Data(contentsOf:out.appendingPathComponent(name+".animuse-pack"))).0
    check(reopened == keyed)
    for i in 0...24 {
        let time = Double(i)/24, phase = Double(i-12)/12
        let pose = Pose(project:reopened,time:time)
        let field = try CurverField(layer:reopened.layers[0],pose:pose)
        let y = 70 + phase*(phase<0 ? 24 : 36), gain = 1 + phase*(phase<0 ? 0.25 : 0.5)
        check(abs((pose.dialRotations[arm.id] ?? 999)-phase*60) < 1e-6)
        close(field.apply(rest[1]),Vec2(160,y))
        close(field.apply(a),a); close(field.apply(b),b)
        let sample = field.apply(Vec2(160,78))
        close(sample, Vec2(160,y+8*gain),0.012)
        guard let inverted = field.inverse(sample,near:Vec2(159.75,78.2)) else {
            throw NSError(domain:"R11.inverse.\(name)",code:i)
        }
        close(inverted,Vec2(160,78),0.001)
        if useImage {
            let mesh = try CurverImageGrid(layer:reopened.layers[0],pose:pose)
            check(mesh.vertices.count == mesh.source.count && mesh.vertices.allSatisfy(VectorPointAnimation.valid))
        } else {
            guard let art = RenderInputs.pointFrame(layer:reopened.layers[0],pose:pose)?.art else {
                throw NSError(domain:"R11.vector",code:i)
            }
            let contacts = PointEditing.points(in:art).map(\.position).filter { abs($0.x-160) < 0.001 }
            check(contacts.contains(where:{abs($0.y-(y-8*gain)) < 0.01}) &&
                  contacts.contains(where:{abs($0.y-(y+8*gain)) < 0.01}), "center contact, not global extremum")
        }
    }
    var work = reopened
    try work.setCurver(layerID:lid,index:0,start:a,end:b,controls:rest.map { $0 + Vec2(5,-7) },
                       widths:[1,1.25,1],compress:true,time:1)
    let f = try CurverField(layer:work.layers[0],pose:Pose(project:work,time:1))
    close(f.apply(rest[1]),Vec2(165,99))
    close(f.apply(Vec2(160,78)),Vec2(165,114),0.015)
    check(work.layers[0].curvers?[0].restPath == rest)
    try work.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:60)
    let translated = try CurverField(layer:work.layers[0],pose:Pose(project:work,time:1))
    close(translated.apply(rest[1]),Vec2(165,63))
    try work.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:-60)
    check(work.layers[0].curvers?[0].dials == nil)
    try work.setCurver(layerID:lid,index:0,start:a,end:b,controls:rest,widths:unit,compress:true,time:0,straightRest:true)
    check(work.layers[0].curvers?[0].restPath == nil)
    print("PASS R11 REOPEN \(name): 25 source poses and inversions, edit after pack reload, 1.25×1.5 compound width, separated stop removal and straight-axis restore")
    var c = Project()
    _ = Clipboard.paste(Clipboard.copyLayer(lid,from:reopened,includeBones:true),into:&c,layerOffset:.zero,boneOffset:.zero)
    check(c.layers[0].curverBoneIDs == [c.bones[0].id] && c.bones[0].id != arm.id)
    try ProjectFile.validate(c)
    c.removeBone(c.bones[0].id)
    try ProjectFile.validate(c)
    check(c.layers[0].curvers?[0].dials == nil && c.layers[0].curvers?[0].restPath == rest)
    var invalid = keyed
    invalid.layers[0].curvers?[0].dials?[0].stops[0].factors[0] = 12
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(invalid)) }
    invalid = keyed
    invalid.layers[0].curvers?[0].restPath = [b,a,b]
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(invalid)) }
    try app.editCurverDial(layerID:lid,index:0,driver:arm.id,angle:60)
    check(app.project.layers[0].curvers?[0].dials?.first?.stops.map(\.angle) == [-60])
    let single = app.project
    check(app.history.undo(current:single,time:0)?.0 == keyed)
    check(app.history.redo(current:keyed,time:0)?.0 == single)
}
check(!CurverTrack.validRest([a,Vec2(270,40),Vec2(50,40),b],start:a,end:b,count:4))
let sRest = [a,Vec2(80,78),Vec2(150,95),Vec2(230,155),b]
for compress in [false,true] {
    var board = legacy
    let delta = Vec2(40,-21)
    try board.setCurver(layerID:id,index:0,start:a,end:b,controls:sRest.map { $0 + delta },
                        widths:Array(repeating:1,count:5),compress:compress,time:1,restPath:sRest)
    check(board.layers[0].curvers?.first?.keys.first?.controls == sRest)
    let translated = try CurverField(layer:board.layers[0],pose:Pose(project:board,time:1))
    for x in stride(from:0.0,through:320.0,by:8.0) {
        for y in stride(from:0.0,through:192.0,by:8.0) {
            let sample = Vec2(x,y)
            close(translated.apply(sample),sample+delta,0.0000001)
        }
    }
    try board.setCurver(layerID:id,index:0,start:a,end:b,controls:sRest.map { $0 + delta },
                        widths:Array(repeating:1,count:5),compress:compress,time:1,radius:12,restPath:sRest)
    let local = try CurverField(layer:board.layers[0],pose:Pose(project:board,time:1))
    close(local.apply(sRest[3]),sRest[3]+delta)
    close(local.apply(Vec2(230,110)),Vec2(230,110))
}
print("PASS R11 CORE \(checks-originalChecks) new assertions; 2050 off-axis translation probes in ordinary/compressible modes, curved radius falloff and inverse editing")

// Three independent source drawings and transforms. The middle receiver is a
// real PNG with an unrelated curve in front of the shared source.
func exerciseSharedCurves() throws {
    let start = checks
    var p = try fixture(bitmap:false)
    let image = try fixture(bitmap:true)
    var last = p.layers[0]
    last.id = UUID(); last.name = "星带"; last.order = 2
    last.art?.shapes[0].fillHex = "#EF77AC"
    p.canvasHeight = 384
    p.assets = image.assets
    p.layers += [image.layers[0],last]
    p.layers[1].order = 1
    for i in 1...2 { p.layers[i].anim.y.setKey(time:0,value:Double(i*128)) }
    let ids = p.layers.map(\.id)
    try p.setCurver(layerID:ids[1],index:0,start:a,end:b,controls:straight,widths:unit,compress:true,time:0)
    try p.setCurver(layerID:ids[0],index:0,start:a,end:b,controls:rest,widths:unit,compress:true,time:0,easing:.linear,restPath:rest)
    let localImage = p.layers[1].curvers?.first
    let app = AppModel()
    app.project = p
    reject { try app.shareCurver(layerID:ids[0],index:0,with:ids[0]) }
    reject { try app.shareCurver(layerID:ids[0],index:1,with:ids[1]) }
    reject { try app.releaseCurver(layerID:ids[0],index:0) }
    reject { try app.shareCurver(layerID:ids[0],index:0,with:UUID()) }
    check(app.project == p && !app.history.canUndo)
    try app.shareCurver(layerID:ids[0],index:0,with:ids[1])
    let pair = app.project
    reject { try app.shareCurver(layerID:ids[0],index:0,with:ids[1]) }
    reject { try app.shareCurver(layerID:ids[1],index:1,with:ids[0]) }
    reject { try app.removeCurver(layerID:ids[1],index:1,time:0) }
    check(app.project == pair && app.history.undoStack.count == 1)
    try app.shareCurver(layerID:ids[1],index:1,with:ids[2])
    let trio = app.project
    guard let group = trio.layers[0].curvers?.first?.sharedID else { throw CurverError.sharing }
    check(trio.sharedCurverSlots(group).map { $0.curve } == [0,1,0])
    check(app.history.undo(current:trio,time:0)?.0 == pair && app.history.redo(current:pair,time:0)?.0 == trio)
    try app.editCurverDial(layerID:ids[1],index:1,driver:arm.id,angle:60,offsets:lower,factors:broad)
    try app.editCurverDial(layerID:ids[2],index:0,driver:arm.id,angle:-60,offsets:upper,factors:fine)
    let shared = app.project
    check(shared.layers[1].curvers?.first == localImage && shared.layers[1].curvers?.last == shared.layers[2].curvers?.last)
    check(shared.layers[0].curvers?.first?.dials?.first?.stops.map(\.angle) == [-60,60])
    check(shared.layers.map(\.art) == p.layers.map(\.art) && shared.assets == p.assets && shared.layers.map(\.anim) == p.layers.map(\.anim))
    try send(shared,"Shared",frames:[0,6,12,18,24])
    let reopened = try ProjectPack.load(Data(contentsOf:out.appendingPathComponent("Shared.animuse-pack"))).0
    check(reopened == shared)
    app.project = reopened
    try app.setCurver(layerID:ids[2],index:0,start:a,end:b,controls:rest.map { $0 + Vec2(0,-8) },
                      widths:unit,compress:true,time:1,easing:.linear)
    for i in 0...24 {
        let pose = Pose(project:app.project,time:Double(i)/24), phase = Double(i-12)/12
        let center = Vec2(160,70 + (phase < 0 ? 24 : 36)*phase - Double(i)/3)
        for l in app.project.layers {
            let field = try CurverField(layer:l,pose:pose)
            close(field.apply(rest[1]),center)
            check(l.curvers?.last?.keys.count == 2)
        }
    }
    let twoKeys = app.project
    try app.removeCurver(layerID:ids[1],index:1,time:1)
    check(app.project == shared && app.history.undo(current:shared,time:0)?.0 == twoKeys)
    check(app.history.redo(current:twoKeys,time:0)?.0 == shared)
    try app.releaseCurver(layerID:ids[2],index:0)
    let independent = app.project
    check(independent.layers[2].curvers?.first?.sharedID == nil && independent.sharedCurverSlots(group).count == 2)
    try app.editCurverDial(layerID:ids[1],index:1,driver:arm.id,angle:60)
    check(app.project.layers[0].curvers?.first?.dials?.first?.stops.map(\.angle) == [-60])
    check(app.project.layers[2].curvers?.first?.dials?.first?.stops.map(\.angle) == [-60,60])
    try send(app.project,"Local",frames:[0,6,12,18,24])
    try app.releaseCurver(layerID:ids[1],index:1)
    check(app.project.layers.allSatisfy { $0.curvers?.last?.sharedID == nil })
    try ProjectFile.validate(app.project)
    app.project = shared
    try app.releaseCurver(layerID:ids[1],index:1,eraseGroup:true)
    check(app.project.layers.map { $0.curvers?.count ?? 0 } == [0,1,0] && app.project.layers[1].curvers?.first == localImage)
    check(app.history.undo(current:app.project,time:0)?.0 == shared)
    var shifted = shared
    try shifted.removeCurver(layerID:ids[1],index:0)
    try shifted.removeCurver(layerID:ids[0],index:0)
    check(shifted.sharedCurverSlots(group).map { $0.curve } == [0,0])
    try shifted.editCurverDial(layerID:ids[1],index:0,driver:arm.id,angle:-60)
    check(shifted.layers[2].curvers?.first?.dials?.first?.stops.map(\.angle) == [60])
    shifted.removeLayer(ids[2])
    check(shifted.layers[1].curvers?.first?.sharedID == nil)
    try ProjectFile.validate(shifted)
    var timing = shared
    reject { try LayerSequencer.apply(.layer,layer:ids[0],frame:3,in:&timing) }
    check(timing == shared)
    let summary = try LayerSequencer.apply(.linked,layer:ids[0],frame:3,in:&timing)
    check(summary.contains("碧带") && summary.contains("星带"))
    check(timing.layers.allSatisfy { $0.curvers?.last?.keys.first?.time == 0.125 })
    try LayerSequencer.apply(.linked,layer:ids[1],frame:0,in:&timing)
    check(timing == shared)
    var swap = shared
    swap.removeLayer(ids[0])
    swap.removeLayer(ids[2])
    check(swap.layer(ids[1])?.curvers?.last?.sharedID == nil)
    try ProjectFile.validate(swap)
    var unbound = shared
    unbound.removeBone(arm.id)
    check(unbound.sharedCurverSlots(group).count == 3 && unbound.layers.allSatisfy { $0.curvers?.last?.dials == nil })
    try ProjectFile.validate(unbound)
    var clone = Project()
    _ = Clipboard.paste(Clipboard.copyLayer(ids[1],from:shared,includeBones:true),into:&clone,layerOffset:.zero,boneOffset:.zero)
    check(clone.layers[0].curvers?.last?.sharedID == nil && clone.layers[0].curverBoneIDs == [clone.bones[0].id])
    try ProjectFile.validate(clone)
    var grouped = shared
    var folder = Layer(name:"飘带组",kind:.group)
    folder.childIDs = ids
    for i in grouped.layers.indices { grouped.layers[i].parentID = folder.id }
    grouped.layers.append(folder)
    let fresh = Clipboard.paste(Clipboard.copyLayer(folder.id,from:grouped,includeBones:true),into:&grouped,layerOffset:.zero,boneOffset:.zero)
    let remap = fresh.compactMap { grouped.layer($0)?.curvers?.last?.sharedID }
    check(remap.count == 3 && Set(remap).count == 1 && remap.first != group && grouped.sharedCurverSlots(group).count == 3)
    try ProjectFile.validate(grouped)
    var reference = Project()
    _ = try LinkedScenes.attach(source:shared,sourceID:"ribbon",sourceLayerID:ids[0],hostID:"ref",to:&reference)
    let remote = reference.linkedSceneList[0].layers[ids[0]]!
    check(reference.layer(remote)?.curvers?.first?.sharedID == nil)
    reference.layers.append(last)
    reject { try reference.shareCurver(layerID:remote,index:0,with:last.id) }
    for failure in 0...3 {
        var broken = shared
        switch failure {
        case 0: broken.layers[1].curvers?[1].radius = 163
        case 1: broken.layers[0].curvers?[0].sharedID = UUID()
        case 2: broken.layers[1].curvers?[0] = shared.layers[1].curvers![1]
        default: broken.layers[2].curvers?[0].dials?[0].stops[0].offsets[0] = Vec2(0,7)
        }
        reject { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
        let original = broken
        reject { try broken.editCurverDial(layerID:ids[2],index:0,driver:arm.id,angle:60) }
        check(original == broken)
    }
    var badPeer = shared
    badPeer.assets[0].pngBase64 = "!!"
    let prior = badPeer
    reject { try badPeer.editCurverDial(layerID:ids[0],index:0,driver:arm.id,angle:-60) }
    check(prior == badPeer)
    var full = p
    full.layers[2].curvers = Array(repeating:localImage!,count:CurverTrack.capacity)
    reject { try full.shareCurver(layerID:ids[0],index:0,with:ids[2]) }
    var maximum = shared
    for i in 3..<CurverTrack.maxSharedLayers {
        var next = shared.layers[2]
        next.name = "成员 \(i)"; next.id = UUID(); maximum.layers.append(next)
    }
    try ProjectFile.validate(maximum)
    var extra = last; extra.id = UUID(); maximum.layers.append(extra)
    let all = maximum
    reject { try maximum.shareCurver(layerID:ids[0],index:0,with:extra.id) }
    check(maximum == all)
    print("PASS R11 SHARED \(checks-start) assertions: 3 artwork layers incl. PNG, reordered slots, bidirectional signed and timing edits, pack reopen, localize/delete/undo/redo, clones, 32-layer cap, bad-peer rollback")
}
try exerciseSharedCurves()

// The source path has a clock of its own. No driver rotation or control
// translation is required to animate a source knot and tangent profile.
func exerciseSourceAxis() throws {
    let start = checks
    var p = try fixture(bitmap:false)
    p.bones = []
    p.canvasHeight = 256
    let image = try fixture(bitmap:true)
    p.assets = image.assets
    p.layers.append(image.layers[0]); p.layers[1].order = 1
    p.layers[1].anim.y.setKey(time:0,value:128)
    let top = p.layers[0].id, lower = p.layers[1].id
    try p.setCurver(layerID:top,index:0,start:a,end:b,controls:rest,widths:unit,compress:true,time:0,restPath:rest)
    try p.shareCurver(layerID:top,index:0,with:lower)
    let model = AppModel(); model.project = p
    let path = [a,Vec2(160,96),b], tension = [0.6,1.65,0.6]
    try model.editCurverAxis(layerID:lower,index:0,time:1,points:path,tensions:tension)
    let keyed = model.project
    check(model.history.undo(current:keyed,time:1)?.0 == p)
    check(model.history.redo(current:p,time:0)?.0 == keyed)
    check(keyed.layers[1].curvers == keyed.layers[0].curvers &&
          keyed.layers[0].curvers?[0].axisKeys?.map(\.time) == [0,1] &&
          keyed.layers[0].curvers?[0].keys == p.layers[0].curvers?[0].keys)
    try send(keyed,"Animated-Axis",frames:[0,6,12,18,24])
    let read = try ProjectPack.load(Data(contentsOf:out.appendingPathComponent("Animated-Axis.animuse-pack"))).0
    check(read == keyed)
    check(try CurverField(layer:read.layers[0],pose:Pose(project:read,time:0)).isIdentity)
    for i in 0...24 {
        let u = Double(i)/24, pose = Pose(project:read,time:u)
        for layer in read.layers {
            let sample = try CurverField(layer:layer,pose:pose)
            close(sample.apply(rest[1]),Vec2(160,70-26*u),0.01)
            let point = Vec2(176,72)
            guard let inverse = sample.inverse(sample.apply(point),near:Vec2(175.9,72.2)) else { throw CurverError.axisKey }
            close(inverse,point,0.01)
        }
    }
    var solelyTangent = p
    try solelyTangent.editCurverAxis(layerID:top,index:0,time:1,points:rest,tensions:[0.2,1.9,0.2])
    let ref = try CurverField(layer:solelyTangent.layers[1],pose:Pose(project:solelyTangent,time:1))
    check(abs(ref.apply(Vec2(96,80)).y-80)>1, "a curvature key must change real geometry without moving the controls")
    try send(solelyTangent,"Animated-Tangent",frames:[0,6,12,18,24])
    // Fractional endpoints must not lose a bit when the neutral key is
    // inserted. A reversed (right-to-left) source is still a valid axis.
    var reversed = p
    try reversed.removeCurver(layerID:top,index:0)
    let left = Vec2(0.1,110.1), right = Vec2(288.7,110.1), middle = Vec2(160,110.1)
    try reversed.setCurver(layerID:top,index:0,start:right,end:left,controls:[right,middle,left],widths:unit,compress:false,time:0)
    try reversed.editCurverAxis(layerID:top,index:0,time:1,points:[right,Vec2(160,75),left],tensions:[0.75,1.75,0.75])
    let reversedTrack = reversed.layers[0].curvers![0]
    check(reversedTrack.axisKeys?.first?.points.last == left,"neutral key preserves both endpoint bits")
    for f in 0...24 {
        let t = Double(f)/24
        let sampled = reversedTrack.sourceAxis(at:t)!
        check(sampled.valid(start:right,end:left,count:3))
        let spline = CurverSpline(reversedTrack,pose:Pose(project:reversed,time:t))!
        check(spline.apply(middle).x.isFinite && spline.apply(middle).y.isFinite)
    }
    var corrupt = keyed
    corrupt.layers[1].curvers?[0].axisKeys?[1].tensions[0] = 0.5
    let damaged = corrupt
    reject { try corrupt.editCurverAxis(layerID:top,index:0,time:1,points:rest,tensions:unit) }
    check(corrupt == damaged,"broken peer must roll back even if a new key could mask the inconsistency")
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(corrupt)) }
    for invalid in [Double.nan, -Double.infinity, 0, 2.000001] {
        reject { try model.editCurverAxis(layerID:lower,index:0,time:0,points:rest,tensions:[1,invalid,1]) }
    }
    for invalid in [Double.nan, -Double.infinity, -1.0] {
        reject { try model.editCurverAxis(layerID:lower,index:0,time:invalid,points:rest,tensions:unit) }
    }
    reject { try model.editCurverAxis(layerID:top,index:0,time:0,tensions:unit) }
    reject { try model.editCurverAxis(layerID:top,index:0,time:1,points:rest) }
    // Reproduce the controller chart via native edits, keeping the original
    // three drawings separate. The oracle later compares *all* output frames.
    var trio = try fixture(bitmap:false)
    trio.canvasHeight = 384; trio.assets = image.assets
    var last = trio.layers[0]
    last.name = "星带"; last.id = UUID(); last.order = 2
    last.art?.shapes[0].fillHex = "#EF77AC"
    trio.layers += [image.layers[0],last]; trio.layers[1].order = 1
    for n in 1...2 { trio.layers[n].anim.y.setKey(time:0,value:Double(n*128)) }
    let ids = trio.layers.map(\.id)
    let triptych = AppModel(); triptych.project = trio
    try triptych.setCurver(layerID:ids[0],index:0,start:a,end:b,controls:rest,widths:unit,compress:true,time:0,easing:.linear,restPath:rest)
    try triptych.shareCurver(layerID:ids[0],index:0,with:ids[1])
    try triptych.shareCurver(layerID:ids[1],index:0,with:ids[2])
    try triptych.editCurverDial(layerID:ids[1],index:0,driver:arm.id,angle:60,offsets:[.zero,Vec2(0,36),.zero],factors:broad)
    try triptych.editCurverDial(layerID:ids[2],index:0,driver:arm.id,angle:-60,offsets:upper,factors:fine)
    let prior = triptych.project
    try triptych.editCurverAxis(layerID:ids[0],index:0,time:0.5,points:[a,Vec2(160,82),b],tensions:[1,1.3,1])
    let portrait = triptych.project
    try send(portrait,"Animated-DialAxis",frames:[0,6,12,18,24])
    check(triptych.history.undo(current:portrait,time:0)?.0 == prior)
    for f in 0...24 {
        let t = Double(f)/24, phase = Double(f-12)/12
        let gain = 1 + (phase < 0 ? 0.25 : 0.5) * phase
        let expected = 70 + (phase < 0 ? 24.0 : 36.0)*phase - min(12,Double(f))*gain
        let pose = Pose(project:portrait,time:t)
        for layer in portrait.layers {
            let field = try CurverField(layer:layer,pose:pose)
            close(field.apply(rest[1]),Vec2(160,expected),0.01)
            close(field.apply(Vec2(160,78)),Vec2(160,expected+gain*8),0.02)
        }
    }
    var cut = keyed
    try cut.editCurverAxis(layerID:lower,index:0,time:0,points:rest,tensions:unit,easing:.easeInOut)
    let original = cut.layers[0].curvers![0]
    try TimelineRipple.apply(atFrame:9,frames:3,in:&cut)
    for i in 0...24 {
        let phase = Double(i)/24, shifted = Double(i<9 ? i : i+3)/24
        let expected = original.sourceAxis(at:phase)!
        for layer in cut.layers {
            let got = layer.curvers![0].sourceAxis(at:shifted)!
            close(got.points[1],expected.points[1],1e-7)
            check(abs(got.tensions[1]-expected.tensions[1])<1e-7)
        }
    }
    var linked = keyed
    try LayerSequencer.apply(.linked,layer:top,frame:3,in:&linked)
    check(linked.layers[1].curvers?[0].axisKeys?.map(\.time) == [0.125,1.125])
    try LayerSequencer.apply(.linked,layer:lower,frame:0,in:&linked)
    check(linked == keyed)
    var held = keyed
    try held.editCurverAxis(layerID:lower,index:0,time:0,points:rest,tensions:unit,hold:true)
    check(held.layers[0].curvers?[0].sourceAxis(at:0.99)?.points == rest)
    reject { try model.editCurverAxis(layerID:lower,index:0,time:0,points:[a,a,b],tensions:unit) }
    reject { try model.editCurverAxis(layerID:lower,index:0,time:0,points:rest,tensions:[1,2.01,1]) }
    reject { try model.editCurverAxis(layerID:lower,index:0,time:0,points:rest,tensions:[1,1]) }
    reject { try model.editCurverAxis(layerID:lower,index:0,time:0,points:rest,tensions:unit,easing:.easeInBack) }
    reject { try model.editCurverAxis(layerID:lower,index:0,time:2,points:rest,tensions:unit) }
    reject { try model.editCurverAxis(layerID:lower,index:0,time:0.1) }
    reject { try model.setCurver(layerID:top,index:0,start:a,end:b,controls:rest,widths:unit,compress:true,time:0,straightRest:true) }
    check(model.project == keyed)
    try model.editCurverAxis(layerID:top,index:0,time:1)
    try model.editCurverAxis(layerID:lower,index:0,time:0)
    check(model.project == p)
    print("PASS R11 INDEPENDENT AXIS \(checks-start) assertions: off-key axis movement, isolated tangent change, PNG/vector, linked shift, hold, non-linear ripple, fractional reversed axis, rollback and 75 three-layer dial+source width/position pairs")
}
try exerciseSourceAxis()
