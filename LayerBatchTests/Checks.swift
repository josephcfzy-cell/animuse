var checks = 0
func check(_ test: Bool, _ note: String = "", line: Int = #line) {
    guard test else { fatalError("Layer batch \(line): \(note)") }
    checks += 1
}
func reject(_ body: () throws -> Void, line: Int = #line) {
    do { try body(); fatalError("Expected a refusal on \(line)") }
    catch { checks += 1 }
}
func near(_ a: Vec2, _ b: Vec2, line: Int = #line) {
    check(a.distance(to:b)<1e-6, "\(a) != \(b)",line:line)
}
func square(_ title:String,_ center:Vec2,_ color:String,_ parent:UUID? = nil) -> Layer {
    let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(Rect(center:center,size:Vec2(48,48))))])
    return Layer(name:title, kind:.vector, parentID:parent, art:art, pivot:center,bounds:art.bounds)
}
var p = Project(name:"多选舞台")
p.duration = 3; p.fps = 120; p.transparentBackground = true
p.canvasWidth = 640; p.canvasHeight = 360
let parent = Layer(name:"一组",kind:.group,pivot:Vec2(72,100))
let mint = square("指针", Vec2(140,100), "#82E6CF",parent.id)
let red = square("第二块", Vec2(240,100), "#F19C58")
let unaffected = square("舞台参照", Vec2(480,210), "#AC92E6")
let sibling = square("同行", Vec2(120,190), "#4880F0",parent.id)
p.layers = [sibling, unaffected, parent, mint, red]
let ids = [parent.id,mint.id,red.id]
let vm = AppModel(); vm.project = p
let moved = Vec2(20,36); let rot = 20.0; let magnify = 1.25; let t = 1.0
let result = try vm.transformSelectedLayers(ids:ids,primary:mint.id,delta:moved,rotation:rot,scale:magnify,time:t)
check(result == 2,"selected child must not receive second transform")
check(vm.project.layer(mint.id) == mint && vm.project.layer(sibling.id) == sibling && vm.project.layer(unaffected.id) == unaffected)
check(vm.history.undoStack.count == 1 && vm.pauses == 1 && vm.writes == 1)
let made = vm.project
let pose = Pose(project:made,time:1)
let origin = Pose(project:p,time:1)
let bias = mint.pivot
let transform = AffineTransform.translation(bias+moved) * .rotation(radians:rot*Angle.deg2rad) * .scale(magnify,magnify) * .translation(-bias)
for l in [parent,mint,red,sibling,unaffected] {
    for v in [l.pivot, .zero, Vec2(179,154),Vec2(-48,20)] {
        let was = origin.layerTransform[l.id]!.apply(v)
        near(pose.layerTransform[l.id]!.apply(v),l.id == unaffected.id ? was : transform.apply(was))
        near(Pose(project:made,time:0).layerTransform[l.id]!.apply(v),was)
    }
}
let undo = vm.history.undo(current:made,time:t)!
check(undo.0 == p)
check(vm.history.redo(current:p,time:t)!.0 == made)
let pick = [red.id,unaffected.id]
check(try vm.setSelectedLayersVisible(ids:pick,visible:false) == 2)
check(vm.project.layer(red.id)?.visible == false && vm.project.layer(unaffected.id)?.visible == false && vm.project.layer(mint.id)?.visible == true)
vm.project = p
let when = 25.0/120
try vm.transformSelectedLayers(ids:pick,primary:red.id,delta:Vec2(12,0),rotation:0,scale:1,time:when)
try vm.transformSelectedLayers(ids:pick,primary:red.id,delta:Vec2(12,0),rotation:0,scale:1,time:26.0/120)
check(vm.project.layer(red.id)?.anim.x.keys.map(\.time) == [0,25.0/120,26.0/120])
check(vm.project.layer(red.id)?.anim.x.keys.map(\.value) == [0,12,24])
vm.project = p
try vm.transformSelectedLayers(ids:pick,primary:red.id,delta:.zero,rotation:360,scale:1,time:1)
check(vm.project.layer(red.id)?.anim.rotation.keys.last?.value == 360,"must retain a full revolution")
vm.project = p
vm.project.layers[2].anim.scaleX.defaultValue = 2
vm.project.layers[2].anim.scaleX.keys = [Keyframe(time:0,value:2)]
let anisotropic = vm.project
reject { _ = try vm.transformSelectedLayers(ids:[mint.id,red.id],primary:red.id,delta:.zero,rotation:24,scale:1,time:1) }
check(vm.project == anisotropic,"shear refusal is atomic even after first analyzed layer")
try vm.transformSelectedLayers(ids:[mint.id,red.id],primary:red.id,delta:Vec2(24,8),rotation:0,scale:1,time:1)
near(Pose(project:vm.project,time:1).layerTransform[mint.id]!.apply(mint.pivot),
     Pose(project:anisotropic,time:1).layerTransform[mint.id]!.apply(mint.pivot)+Vec2(24,8))
vm.project = p
var driven = ActionClip(name:"测试受控元素",duration:2,bones:[:],layers:[:])
var a = LayerAnimation()
a.x.keys = [Keyframe(time:0,value:4)]
driven.layers[red.id] = a
try vm.project.storeAction(driven)
try vm.project.linkAction(clipID:driven.id,name:"活引用",start:0,duration:2,weight:1,repeats:1)
let active = vm.project
reject { _ = try vm.transformSelectedLayers(ids:[unaffected.id,red.id],primary:red.id,delta:Vec2(10,0),rotation:0,scale:1,time:1) }
check(vm.project == active)
reject { _ = try vm.transformSelectedLayers(ids:[red.id,red.id],primary:red.id,delta:.zero,rotation:0,scale:1,time:1) }
reject { _ = try vm.setSelectedLayersVisible(ids:[red.id,UUID()],visible:false) }
check(vm.project == active)
check(try ProjectFile.decode(JSONEncoder().encode(made)) == made)
let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
let dest = out.appendingPathComponent("Layer-Batch.animuse-pack")
try ProjectPack.save(made,audioURL:nil,to:dest)
check(try ProjectPack.load(Data(contentsOf:dest)).0 == made)
try HTMExport.encode(project:made,audio:nil,options:.init(fps:24)).write(to:out.appendingPathComponent("Layer-Batch.html"),atomically:true,encoding:.utf8)
print("PASS LayerBatch: \(checks) assertions incl hierarchy, world transforms, exact 120 fps keys, undo, atomic refusals and pack")

var ink = Project(name:"有缺口的杯托")
ink.canvasWidth = 200; ink.canvasHeight = 160; ink.duration = 1
ink.transparentBackground = true
let outline = VectorShape(fillHex:"#00000000",strokeHex:"#7CDEF5",strokeWidth:4,commands:[
    .move(Vec2(118,18)),.line(Vec2(174,18)),.line(Vec2(174,142)),.line(Vec2(24,142)),
    .line(Vec2(24,18)),.line(Vec2(108,18))
])
let hole = VectorShape(fillHex:"#00000000",strokeHex:"#7CDEF5",strokeWidth:4,commands:Shapes.circle(center:Vec2(128,87),r:22))
let strokes = VectorArt(shapes:[outline,hole])
let paper = Layer(name:"线稿",kind:.vector,art:strokes,pivot:strokes.bounds.center,bounds:strokes.bounds)
ink.layers = [paper]
vm.project = ink
let count0 = vm.writes
reject { _ = try vm.fillVectorRegion(layerID:paper.id,seed:Vec2(65,70),gap:0,color:"#FF962E") }
reject { _ = try vm.fillVectorRegion(layerID:paper.id,seed:Vec2(24,70),gap:12,color:"#FF962E") }
reject { _ = try vm.fillVectorRegion(layerID:paper.id,seed:Vec2(12,8),gap:12,color:"#FF962E") }
check(vm.project == ink && count0 == vm.writes)
let cmds = try vm.fillVectorRegion(layerID:paper.id,seed:Vec2(65,70),gap:12,color:"#FF962E")
let patch = vm.project.layer(paper.id)!.art!.shapes
check(patch.count == 3 && patch[1] == outline && patch[2] == hole)
check(patch[0].commands.filter({ if case .close = $0 { return true } else { return false } }).count >= 2)
check(cmds > 8 && vm.writes == count0 + 1)
let savedBucket = vm.project
check(vm.history.undo(current:savedBucket,time:0)!.0 == ink)
check(vm.history.redo(current:ink,time:0)!.0 == savedBucket)
let fillPacket = out.appendingPathComponent("Vector-Bucket.animuse-pack")
try ProjectPack.save(savedBucket,audioURL:nil,to:fillPacket)
check(try ProjectPack.load(Data(contentsOf:fillPacket)).0 == savedBucket)
try HTMExport.encode(project:savedBucket,audio:nil,options:.init(fps:24)).write(
    to:out.appendingPathComponent("Vector-Bucket.html"),atomically:true,encoding:.utf8)
print("PASS editable VectorBucket: open-contour refusal, gap closure, hole winding, no changed source strokes, atomic undo and pack.")

var stack = Project(name:"矢量叠序")
stack.canvasWidth = 180; stack.canvasHeight = 120; stack.transparentBackground = true; stack.duration = 2
let aMint = square("A",Vec2(75,55),"#25DCA0").art!.shapes[0]
let bRed = square("B",Vec2(86,58),"#EB4167").art!.shapes[0]
let cViolet = square("C",Vec2(142,80),"#8176DF").art!.shapes[0]
let container = VectorArt(shapes:[aMint,bRed,cViolet])
var stackLayer = Layer(name:"同层三形", kind:.vector,art:container,pivot:container.bounds.center,bounds:container.bounds)
var targetB = bRed
targetB.commands = Shapes.translated(bRed.commands,by:Vec2(12,4))
try stackLayer.keyVectorArt(VectorArt(shapes:[aMint,targetB,cViolet]),at:1)
stack.layers = [stackLayer]
vm.project = stack
let toFront = try vm.reorderVectorShapes(layerID:stackLayer.id,selection:[0],move:.front)
check(toFront == [2] && vm.project.layers[0].art?.shapes == [bRed,cViolet,aMint])
let newStack = vm.project
let keyIDs = newStack.layers[0].pointAnimation!.keys.map(\.id)
check(keyIDs == stackLayer.pointAnimation!.keys.map(\.id))
for time in [0.0,0.25,0.5,0.75,1.0] {
    let beforeStack = stackLayer.vectorArt(at:time)!.shapes
    let after = newStack.layers[0].vectorArt(at:time)!.shapes
    check(after == [beforeStack[1],beforeStack[2],beforeStack[0]])
}
check(try vm.reorderVectorShapes(layerID:stackLayer.id,selection:[2],move:.front) == [2])
check(vm.project == newStack && vm.history.undo(current:newStack,time:0)?.0 == stack)
reject { _ = try vm.reorderVectorShapes(layerID:stackLayer.id,selection:[1,1],move:.front) }
let file = out.appendingPathComponent("Shape-Stack.animuse-pack")
try ProjectPack.save(newStack,audioURL:nil,to:file)
check(try ProjectPack.load(Data(contentsOf:file)).0 == newStack)
for (name,p) in [("Stack-Before",stack),("Stack-After",newStack)] {
    try HTMExport.encode(project:p,audio:nil,options:.init(fps:24)).write(
        to:out.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
}
print("PASS ShapeStack: paint order with exact remapped animated shapes and unchanged key identities, reversible edit.")
vm.project = stack
let shapePath = try ShapePathSelection(container)
let seeds:Set<PointRef> = [PointRef(shape:0,command:0,role:.anchor),PointRef(shape:2,command:1,role:.anchor)]
let allPicked = try shapePath.exactShapes(Array(shapePath.expanding(seeds)))
let sortedByPoints = try vm.reorderVectorShapes(layerID:stackLayer.id,selection:allPicked,move:.neighbors,time:0.5)
check(sortedByPoints == [0,2] && vm.project.layers[0].art?.drawOrder(at:0.5) == [0,2,1])
let keyedDoc = vm.project
let keyFile = out.appendingPathComponent("Anchors.animuse-pack")
try ProjectPack.save(keyedDoc,audioURL:nil,to:keyFile)
let reopened = try ProjectPack.load(Data(contentsOf:keyFile)).0
check(reopened == keyedDoc && reopened.layers[0].art?.drawOrder(at:0.25) == [0,1,2])
try HTMExport.encode(project:reopened,audio:nil,options:.init(fps:24)).write(to:out.appendingPathComponent("Anchors.html"),atomically:true,encoding:.utf8)
try vm.removeShapeOrderKey(layerID:stackLayer.id,at:0.5)
check(vm.project == stack && vm.history.undo(current:stack,time:0.5)?.0 == keyedDoc)
vm.project = stack
let liquidIndex = try vm.arrangeLiquidShape(layerID:stackLayer.id,index:1,operation:.clip,rounding:0,hollow:false)
let cutIndex = try vm.arrangeLiquidShape(layerID:stackLayer.id,index:2,operation:.subtract,rounding:0,hollow:false)
check(liquidIndex == 1 && cutIndex == 1 && vm.project.layers[0].art?.shapes.map(\.liquidMode) == [.normal,.subtract,.clip])
check(vm.project.layers[0].pointAnimation?.keys.map(\.id) == keyIDs)
print("PASS AppModel: connected path selection → held neighbors → pack → HTML, undo and automatic liquid arrangement.")
