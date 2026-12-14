var checks = 0
func check(_ value: Bool, _ note: String = "", line: Int = #line) {
    guard value else { fatalError("Brush \(line) \(note)") }; checks += 1
}
func reject(_ body: () throws -> Void, line: Int = #line) {
    do { try body(); fatalError("expected brush rejection \(line)") } catch { checks += 1 }
}
func blank() -> Project {
    var p = Project(name:"笔触与擦除")
    p.canvasWidth = 512; p.canvasHeight = 384
    p.duration = 2; p.fps = 24; p.transparentBackground = true
    return p
}
let dir = URL(fileURLWithPath: CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
func save(_ name:String,_ p:Project) throws {
    check(try ProjectFile.decode(JSONEncoder().encode(p)) == p)
    let url = dir.appendingPathComponent(name + ".animuse-pack")
    try ProjectPack.save(p,audioURL:nil,to:url)
    check(try ProjectPack.load(Data(contentsOf:url)).0 == p)
    let html = HTMExport.encode(project:p,audio:nil,options:.init(fps:24))
    check(html.contains("id=\"stage\""))
    try html.write(to:dir.appendingPathComponent(name + ".html"),atomically:true,encoding:.utf8)
}

let vm = AppModel()
vm.project = blank()
let empty = vm.project
vm.useVectorBrush = true
vm.vectorBrush.width = 48
vm.vectorBrush.color = "#D04832"
vm.toolBegan(at:Vec2(80,108),size:.zero,force:0.2)
vm.toolChanged(at:Vec2(480,108),size:.zero,force:1)
vm.toolChanged(at:Vec2(944,108),size:.zero,force:0.35)
vm.toolEnded()
let firstID = vm.selection.layerID!
let first = vm.project.layer(firstID)!
check(vm.paused && vm.changes == 1 && vm.history.undoStack.count == 1)
check(!vm.inputActive && vm.vectorTouch == nil && vm.strokeForces.isEmpty && vm.strokePoints.isEmpty)
check(first.art!.shapes.count == 1)
check(abs(first.bounds.minY-29) < 1 && abs(first.bounds.maxY-79) < 1, "pressure peak \(first.bounds)")
let base = vm.project
try save("Brush-Pressure",base)
vm.brushOnSelection = true
vm.toolBegan(at:Vec2(480,56),size:.zero)
vm.toolChanged(at:Vec2(480,166),size:.zero)
vm.toolEnded()
check(vm.changes == 2 && vm.history.undoStack.count == 2)
check(vm.project.layers.count == 1 && vm.project.layers[0].art!.shapes.count == 1)
check(vm.project.layers[0].bounds.minY < 5)
vm.vectorBrush.tip = .eraser
vm.vectorBrush.width = 28
vm.toolBegan(at:Vec2(480,108),size:.zero)
vm.toolEnded()
check(vm.changes == 3,"hole must be committed")
let erased = vm.project
let old = vm.history.undo(current:erased,time:0)!
check(vm.history.redo(current:old.0,time:0)!.0 == erased)
check(vm.history.undo(current:erased,time:0)!.0 == old.0)
check(vm.history.undo(current:old.0,time:0)!.0 == base)
check(vm.history.undo(current:base,time:0)!.0 == empty)
try save("Brush-Before",old.0)
vm.toolBegan(at:Vec2(5,700),size:.zero); vm.toolEnded()
check(vm.project == erased && vm.changes == 3)
vm.toolBegan(at:Vec2(100,100),size:.zero); vm.cancelVectorStroke()
check(vm.project == erased && !vm.inputActive)
vm.toolBegan(at:Vec2(100,100),size:.zero); vm.revision += 1; vm.toolEnded()
check(vm.project == erased && vm.changes == 3)
var panel = erased
let yvals: [Double] = [121,165,215,257,302,350]
let treatments: [VectorBrush.Tip] = [.chisel,.chalk,.bristle,.leaf,.star,.stamp]
let colors = ["#9964E6","#E6A44E","#C34D72","#239C79","#4068DF","#2EB0B1"]
for (i,tip) in treatments.enumerated() {
    let points = [Vec2(40,yvals[i]), Vec2(470,yvals[i])]
    let id = try VectorBrush.apply(layerID:nil,tip:tip,points:points,pressure:[0.7,1],
             width:30,color:colors[i],spacing:1,seed:20,texture:tip == .stamp ? VectorBrush.sampleTexture : nil,in:&panel)
    let shape = panel.layer(id)!.art!
    check(!shape.shapes.isEmpty && !PointEditing.points(in:shape).isEmpty)
    check(shape.shapes.allSatisfy { $0.commands.last == .close && $0.strokeHex == nil && $0.fillHex == colors[i] })
    var copy = panel
    try VectorBrush.apply(layerID:id,tip:.eraser,points:[Vec2(28,yvals[i]),Vec2(54,yvals[i])],width:25,in:&copy)
    check(copy.layer(id)?.art != shape, "missed \(tip)")
    check(copy.layers.filter { $0.id != id } == panel.layers.filter { $0.id != id })
}
try save("Brush-Gallery",panel)
for tip in [VectorBrush.Tip.chalk,.bristle,.star,.leaf,.stamp,.blob,.eraser,.chisel] {
    func shape(_ seed: Int, spacing:Double = 1, angle:Double = 0) throws -> VectorArt {
        try VectorBrush.footprint(tip:tip,points:[Vec2(40,36),Vec2(204,64),Vec2(316,18)],width:27,
            color:"#82F040",spacing:spacing,angle:angle,seed:seed,texture:tip == .stamp ? VectorBrush.sampleTexture : nil)
    }
    let a = try shape(77), b = try shape(77)
    check(a == b, "determinism \(tip)")
    if tip.usesSeed { check(try shape(78) != a) }
    if tip.usesSpace { check(try shape(77,spacing:2).shapes.count < a.shapes.count) }
    if tip.usesAngle { check(try shape(77,angle:38) != a) }
}
let reversed = try VectorBrush.footprint(tip:.blob,points:[.zero,Vec2(10,0),.zero],width:20,color:"#123456")
check(!reversed.isEmpty)
var strokes = blank()
let clean = VectorShape(fillHex:"#00000000",strokeHex:"#1A637D",strokeWidth:20,commands:Shapes.line(Vec2(24,60),Vec2(460,60)))
let box = VectorShape(fillHex:"#F99059",strokeHex:"#5D289C",strokeWidth:8,commands:Shapes.rect(Rect(minX:30,minY:110,maxX:460,maxY:260)))
let witness = VectorShape(fillHex:"#148B46",commands:Shapes.circle(center:Vec2(350,326),r:19))
let art = VectorArt(shapes:[clean,box,witness])
let strokesLayer = Layer(name:"手绘线",kind:.vector,art:art,bounds:art.bounds)
strokes.layers = [strokesLayer]
try VectorBrush.apply(layerID:strokesLayer.id,tip:.eraser,points:[Vec2(196,30),Vec2(196,275)],width:36,in:&strokes)
check(strokes.layers[0].art?.shapes.last == witness)
check(strokes.layers[0].art!.shapes.dropLast().allSatisfy { $0.strokeHex == nil })
check(strokes.layers[0].art!.shapes.count == 4)
try save("Brush-Erase",strokes)
let preMiss = strokes
reject { try VectorBrush.apply(layerID:strokesLayer.id,tip:.eraser,points:[Vec2(196,150)],width:20,in:&strokes) }
check(strokes == preMiss)
var complex = blank()
let id = try VectorBrush.apply(layerID:nil,tip:.blob,points:[Vec2(20,162),Vec2(180,162),Vec2(198,180),Vec2(298,280)],width:48,in:&complex)
try VectorBrush.apply(layerID:id,tip:.eraser,points:[Vec2(100,168),Vec2(120,142),Vec2(158,138),Vec2(182,164)],width:18,in:&complex)
try save("Brush-Turn",complex)
var panel2 = blank()
let group = Layer(name:"Group",kind:.group)
panel2.layers = [group,strokesLayer]
panel2.layers[0].anim.x.keys = [.init(time:0,value:44)]
panel2.layers[0].anim.rotation.keys = [.init(time:0,value:8)]
panel2.layers[1].anim.scaleY.keys = [.init(time:0,value:2)]
panel2.layers[1].parentID = group.id
try VectorBrush.apply(layerID:strokesLayer.id,tip:.star,points:[Vec2(145,80)],width:28,in:&panel2)
let mapped = Pose(project:panel2,time:0).layerTransform[strokesLayer.id]!.apply(panel2.layers[1].art!.shapes.last!.commands[0].endPoint!)
check(mapped.distance(to:Vec2(145,66)) < 1e-6, "nested transform")
let root = try CelExposure.create(name:"小轮",in:&panel2)
let draftA = try VectorBrush.apply(layerID:root,tip:.blob,points:[Vec2(120,110)],width:36,in:&panel2)
let frozen = panel2
let draftB = try VectorBrush.apply(layerID:root,tip:.eraser,points:[Vec2(120,110)],width:15,time:1,in:&panel2)
check(draftA != draftB && panel2.layer(draftA) == frozen.layer(draftA))
check(CelExposure.rows(rootID:root,in:panel2).count == 2)
check(CelExposure.active(rootID:root,at:0.5,in:panel2)?.id == draftA)
check(CelExposure.active(rootID:root,at:1,in:panel2)?.id == draftB)
let held = panel2
reject { try VectorBrush.apply(layerID:root,tip:.eraser,points:[Vec2(250,194)],width:25,time:1.5,in:&panel2) }
reject { try VectorBrush.apply(layerID:draftA,tip:.blob,points:[.zero],width:10,time:1.5,in:&panel2) }
check(panel2 == held,"no unwanted hold split")
var failing = base
for tip in VectorBrush.Tip.allCases {
    reject { try VectorBrush.apply(layerID:nil,tip:tip,points:[.zero],pressure:[0.4,0.6],width:18,in:&failing) }
    reject { try VectorBrush.apply(layerID:nil,tip:tip,points:[],width:18,in:&failing) }
    reject { try VectorBrush.apply(layerID:nil,tip:tip,points:[Vec2(.nan,0)],width:18,in:&failing) }
    reject { try VectorBrush.apply(layerID:nil,tip:tip,points:[.zero],width:18,color:"url(x)",in:&failing) }
    reject { try VectorBrush.apply(layerID:nil,tip:tip,points:[.zero],width:18,seed:-1,in:&failing) }
}
reject { try VectorBrush.apply(layerID:nil,tip:.eraser,points:[.zero],width:12,in:&failing) }
reject { try VectorBrush.apply(layerID:nil,tip:.stamp,points:[.zero],width:12,texture:String(repeating:"0",count:64),in:&failing) }
reject { try VectorBrush.apply(layerID:nil,tip:.stamp,points:[.zero],width:12,texture:String(repeating:"X",count:64),in:&failing) }
reject { try VectorBrush.apply(layerID:nil,tip:.chalk,points:[.zero,Vec2(920000,0)],width:1,in:&failing) }
check(failing == base)
func protected(_ change:(inout Layer) throws -> Void) throws {
    var p = base
    try change(&p.layers[0])
    let before = p
    reject { try VectorBrush.apply(layerID:firstID,tip:.eraser,points:[Vec2(200,54)],width:12,in:&p) }
    check(p == before)
}
try protected { $0.visible = false }
try protected { $0.boundBoneIDs = [UUID()] }
try protected { $0.tags.append("animuse:linked:test") }
try protected { $0.anim.scaleX.keys = [.init(time:0,value:0)] }
try protected { try $0.capturePointKey(at:0,easing:.linear) }
try protected { $0.art?.shapes[0].ink = InkProfile() }
var recipe = VectorBrush.Recipe(); recipe.tip = .stamp
let preset = VectorBrush.Preset(id:UUID(),folder:"道具",name:"印章 A",recipe:recipe)
check(VectorBrush.Preset.load(try JSONEncoder().encode([preset])) == [preset])
check(VectorBrush.Preset.load(try JSONEncoder().encode([preset,preset])).isEmpty)
check(VectorBrush.Preset.load(Data("[]".utf8)).isEmpty)
check(!VectorBrush.Preset.validName(" 额外 空格"))
print("PASS brush: \(checks) tests including pressure, eight tips, texture library, turn, compound fill/stroke cuts, active cel, true tool gesture commits, Undo/Redo and pack round-trip")
