var checks = 0
func check(_ test: Bool, _ note: String = "", line: Int = #line) {
    guard test else { fatalError("Point group \(line): \(note)") }
    checks += 1
}
func equal(_ p: Vec2, _ q: Vec2, line: Int = #line) {
    check(p.distance(to:q) < 1e-7, "\(p) != \(q)", line: line)
}
func reject(_ block: () throws -> Void, line: Int = #line) {
    do { try block(); fatalError("Expected refusal at \(line)") }
    catch { checks += 1 }
}
func pos(_ art: VectorArt, _ shape: Int, _ command: Int, _ role: PointRef.Role = .anchor) -> Vec2 {
    PointEditing.points(in: art).first { $0.ref == PointRef(shape: shape, command: command, role: role) }!.position
}
let rectangle = VectorShape(fillHex: "#82E6CF", commands: Shapes.rect(Rect(minX: 64,minY: 80,maxX: 200,maxY: 160)))
let outline = VectorShape(fillHex: "#F5AD68", commands: Shapes.circle(center: Vec2(320,120),r:32))
let witness = VectorShape(fillHex: "#D86898", commands: Shapes.circle(center: Vec2(410,200),r:12))
let art = VectorArt(shapes:[rectangle,outline,witness])
let layer = Layer(name:"测量画稿",kind:.vector,art:art,pivot:Vec2(100,100),bounds:art.bounds)
var project = Project(name: "折纸点群")
project.canvasWidth = 480; project.canvasHeight = 272; project.duration = 2
project.layers = [layer]; project.backgroundHex = "#132A38"; project.fps = 30
let vm = AppModel()
vm.project = project
let affine = PointGroupEdit.Operation.affine(scale: Vec2(1,1), rotation: 90, shear: .zero, offset: Vec2(10,5))
check(try vm.editPointGroup(layerID: layer.id, shape: 0, anchors:[0,1], op:affine,time:0,keyed:false) == 2)
let keyless = vm.project.layer(layer.id)!
let newArt = keyless.art!
equal(pos(newArt,0,0),Vec2(142,17))
equal(pos(newArt,0,1),Vec2(142,153))
equal(pos(newArt,0,2),pos(art,0,2)); equal(pos(newArt,0,3),pos(art,0,3))
check(newArt.shapes[1] == outline && newArt.shapes[2] == witness)
check(keyless.pivot == layer.pivot && keyless.bounds == newArt.bounds)
check(vm.paused && vm.changes == 1 && vm.history.undoStack.count == 1)
check(vm.history.undo(current: vm.project,time:0)?.0 == project)
vm.project = project
let dest = [Vec2(86,64),Vec2(244,94),Vec2(223,204),Vec2(70,167)]
check(try vm.editPointGroup(layerID: layer.id, shape: 0, anchors:[],
                            op:.perspective(corners:dest),time:1,keyed:true) == 4)
let keyed = vm.project.layer(layer.id)!
check(keyed.art == art && keyed.bounds == layer.bounds && keyed.pointAnimation?.keys.count == 2)
for i in rectangle.commands.indices where i < 4 {
    equal(pos(keyed.vectorArt(at:1)!,0,i),dest[i])
    equal(pos(keyed.vectorArt(at:0.5)!,0,i),pos(art,0,i).lerp(dest[i],0.5))
}
let t = 1.5
let results = try vm.editPointGroup(layerID: layer.id, shape: 0, anchors:[],
    op:.restore(center:dest[0],radius:25,strength:1),time:t,keyed:true)
check(results == 1)
let recovered = vm.project.layer(layer.id)!.vectorArt(at:t)!
equal(pos(recovered,0,0),pos(art,0,0))
for i in 1..<4 { equal(pos(recovered,0,i),dest[i]) }

let woven = PointGroupEdit.Operation.affine(scale: Vec2(1,1), rotation: 0, shear: .zero, offset: Vec2(6,-9))
check(try vm.editPointGroup(layerID: layer.id, shape:1, anchors:[0], op:woven,time:t,keyed:true) == 2)
let shifted = vm.project.layer(layer.id)!.vectorArt(at:t)!
equal(pos(shifted,1,0),pos(shifted,1,4),line:#line)
equal(pos(shifted,1,4,.controlIn),pos(art,1,4,.controlIn)+Vec2(6,-9))
equal(pos(shifted,1,1,.controlOut),pos(art,1,1,.controlOut)+Vec2(6,-9))
equal(pos(shifted,1,1,.controlIn),pos(art,1,1,.controlIn))
check(shifted.shapes[2] == witness)
let saved = vm.project
reject { _ = try vm.editPointGroup(layerID:layer.id, shape:0, anchors:[],op:woven,time:1,keyed:false) }
reject { _ = try vm.editPointGroup(layerID:layer.id, shape:0, anchors:[1,1],op:woven,time:1,keyed:true) }
reject { _ = try vm.editPointGroup(layerID:layer.id, shape:0, anchors:[4],op:woven,time:1,keyed:true) }
reject { _ = try vm.editPointGroup(layerID:layer.id, shape:0, anchors:[],op:woven,time:.infinity,keyed:true) }
reject { _ = try vm.editPointGroup(layerID:layer.id, shape:0, anchors:[0],op:.perspective(corners:dest),time:1,keyed:true) }
reject { _ = try vm.editPointGroup(layerID:layer.id, shape:0, anchors:[],op:.perspective(corners:[dest[0],dest[2],dest[1],dest[3]]),time:1,keyed:true) }
check(vm.project == saved)
check(try ProjectFile.decode(JSONEncoder().encode(vm.project)) == vm.project)
check(try vm.editPointGroup(layerID: layer.id, shape: 0, anchors:[],
    op:.affine(scale:Vec2(1,1),rotation:0,shear:.zero,offset:.zero),time:1,keyed:true) == 0)
check(vm.project == saved)
// Cross-shape affine must use a single pivot; separate per-shape
// rotations would leave the distance between their centers unchanged.
var multi = project
let groupOp = PointGroupEdit.Operation.affine(scale:Vec2(2,2),rotation:0,shear:.zero,offset:.zero,pivot:Vec2(0,0))
check(try PointGroupEdit.apply(layerID:layer.id,shape:-1,anchors:[0,1],operation:groupOp,time:1,keyed:true,in:&multi) > 0)
let groupArt = multi.layer(layer.id)!.vectorArt(at:1)!
equal(pos(groupArt,0,0),pos(art,0,0)*2)
equal(pos(groupArt,1,1,.controlOut),pos(art,1,1,.controlOut)*2)
check(groupArt.shapes[2] == witness)
check(multi.layer(layer.id)!.art == art)
let groupSaved = multi
reject { _ = try PointGroupEdit.apply(layerID:layer.id,shape:-1,anchors:[0,0],operation:groupOp,time:1,keyed:true,in:&multi) }
reject { _ = try PointGroupEdit.apply(layerID:layer.id,shape:-1,anchors:[999],operation:groupOp,time:1,keyed:true,in:&multi) }
check(multi == groupSaved)
check(try ProjectFile.decode(JSONEncoder().encode(multi)) == multi)
// A single non-affine homography across two separated outlines. The third
// shape is untouched, while original curves and historical keys are refined.
var perspectiveGroup = project
let groupCorners = [Vec2(30,30),Vec2(400,50),Vec2(350,200),Vec2(60,180)]
let groupPerspective = PointGroupEdit.Operation.perspective(corners:groupCorners)
let layerID = layer.id
check(try PointGroupEdit.apply(layerID:layerID,shape:-1,anchors:[0,1],operation:groupPerspective,time:1,keyed:true,in:&perspectiveGroup) > 0)
let groupLayer = perspectiveGroup.layer(layerID)!
let projectedGroup = groupLayer.vectorArt(at:1)!
check(projectedGroup.shapes[2] == witness)
check(projectedGroup.shapes[1].commands.count > outline.commands.count)
check(groupLayer.pointAnimation?.keys.count == 2)
check(groupLayer.pointAnimation?.keys.allSatisfy { $0.positions.count == PointEditing.points(in:groupLayer.art!).count } == true)
let groupBefore = groupLayer.vectorArt(at:0)!
equal(pos(groupBefore,0,0),pos(art,0,0))
check(groupBefore.shapes[2] == witness)
let perspectiveSaved = perspectiveGroup
reject { _ = try PointGroupEdit.apply(layerID:layerID,shape:-1,anchors:[0,1],operation:.perspective(corners:[groupCorners[0],groupCorners[2],groupCorners[1],groupCorners[3]]),time:1,keyed:true,in:&perspectiveGroup) }
check(perspectiveGroup == perspectiveSaved)
check(try ProjectFile.decode(JSONEncoder().encode(perspectiveGroup)) == perspectiveGroup)
// Partial cross-shape selection: a corner and a cubic seam, with its
// duplicate closing point and outgoing handle. Other nodes stay fixed.
var mixedAnchors = project
let partialIDs = [PointGroupEdit.anchorCode(shape:0,command:1)!,PointGroupEdit.anchorCode(shape:1,command:0)!]
let partialMove = PointGroupEdit.Operation.affine(scale:Vec2(1,1),rotation:0,shear:.zero,offset:Vec2(12,-8))
check(try PointGroupEdit.apply(layerID:layer.id,shape:-2,anchors:partialIDs,operation:partialMove,time:1,keyed:true,in:&mixedAnchors) > 0)
let mixedArt = mixedAnchors.layer(layer.id)!.vectorArt(at:1)!
equal(pos(mixedArt,0,1),pos(art,0,1)+Vec2(12,-8))
equal(pos(mixedArt,0,0),pos(art,0,0))
equal(pos(mixedArt,1,0),pos(art,1,0)+Vec2(12,-8))
equal(pos(mixedArt,1,4),pos(mixedArt,1,0))
equal(pos(mixedArt,1,1,.controlOut),pos(art,1,1,.controlOut)+Vec2(12,-8))
equal(pos(mixedArt,1,1,.controlIn),pos(art,1,1,.controlIn))
check(mixedArt.shapes[2] == witness)
let mixedSaved = mixedAnchors
reject { _ = try PointGroupEdit.apply(layerID:layer.id,shape:-2,anchors:[Int.max],operation:partialMove,time:1,keyed:true,in:&mixedAnchors) }
check(mixedAnchors == mixedSaved)
check(try ProjectFile.decode(JSONEncoder().encode(mixedAnchors)) == mixedAnchors)
// Explicitly welded anchors in different source shapes must stay exact.
// Selecting only one member also transforms the other member and its handles.
var welded = project
var a = VectorShape(fillHex:"#00000000",strokeHex:"#FFFFFF",strokeWidth:2,commands:[.move(Vec2(80,80)),.line(Vec2(120,80))])
var b = VectorShape(fillHex:"#00000000",strokeHex:"#FFFFFF",strokeWidth:2,commands:[.move(Vec2(80,80)),.cubic(c1:Vec2(80,100),c2:Vec2(90,120),to:Vec2(110,140))])
a.pointJunctions = [0:1]; b.pointJunctions = [0:1]
let weldedArt = VectorArt(shapes:[a,b])
welded.layers[0].art = weldedArt
welded.layers[0].bounds = weldedArt.bounds
try ProjectFile.validate(welded)
let oneWeld = PointGroupEdit.anchorCode(shape:0,command:0)!
check(try PointGroupEdit.apply(layerID:layer.id,shape:-2,anchors:[oneWeld],operation:partialMove,time:1,keyed:true,in:&welded) == 2)
let weldedSample = welded.layers[0].vectorArt(at:1)!
equal(pos(weldedSample,0,0),Vec2(92,72))
equal(pos(weldedSample,1,0),Vec2(92,72))
equal(pos(weldedSample,1,1,.controlOut),Vec2(92,92))
equal(pos(weldedSample,1,1,.controlIn),Vec2(90,120))
equal(pos(weldedSample,0,1),Vec2(120,80))
check(try ProjectFile.decode(JSONEncoder().encode(welded)) == welded)
let out = URL(fileURLWithPath: CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
let pack = out.appendingPathComponent("Point-Group.animuse-pack")
try ProjectPack.save(saved,audioURL:nil,to:pack)
check(try ProjectPack.load(Data(contentsOf:pack)).0 == saved)
try HTMExport.encode(project:saved,audio:nil,options:.init(fps:30)).write(
    to:out.appendingPathComponent("Point-Group.html"), atomically:true, encoding:.utf8)
print("PASS PointGroup: \(checks) controller / geometry / transaction / authored export checks")

let pen = AppModel()
pen.drawingGuide = .gridAngle45
pen.toolBegan(at: Vec2(35,36),size:CGSize(width:830,height:600))
pen.toolChanged(at: Vec2(72,124),size:CGSize(width:830,height:600))
pen.toolChanged(at: Vec2(127,111),size:CGSize(width:830,height:600))
let previewLine = pen.strokePoints
check(previewLine == [Vec2(16,16),Vec2(64,64)], "grid preview")
pen.toolEnded()
let savedLine = pen.project.layers.last!.art!.shapes[0]
check(savedLine.commands == Shapes.line(previewLine[0],previewLine[1]), "saved stroke matches snapped preview")
check(savedLine.fillHex == "#00000000" && savedLine.strokeWidth == 10 && !pen.inputActive)
pen.drawingGuide = .angle15
pen.toolBegan(at: .zero,size:.zero)
pen.toolChanged(at: Vec2(100,27),size:.zero)
let projected = pen.strokePoints[1]
check(abs(atan2(projected.y,projected.x)-Double.pi/12) < 1e-12)
pen.toolEnded()
pen.drawingGuide = .grid32
let prior = pen.project
pen.toolBegan(at: Vec2(12,8),size:.zero)
pen.toolChanged(at: Vec2(15,12),size:.zero)
pen.toolEnded()
check(prior == pen.project, "grid drag below a cell writes no layer")
let lineID = try DrawingGuide.addLine(from: Vec2(60,64),to:Vec2(15,25),guide:.gridAngle45,name:"Guide",
                                     color:"#82E6CF",width:8,in:&pen.project)
check(pen.project.layer(lineID)!.art!.shapes[0].commands == Shapes.line(Vec2(64,64),Vec2(16,16)))
reject { _ = try DrawingGuide.addLine(from:.zero,to:Vec2(1,1),guide:.grid32,name:"Lost",color:"#123456",width:9,in:&pen.project) }
reject { _ = try DrawingGuide.addLine(from:.zero,to:Vec2(10,10),guide:.straight,name:"guide",color:"#123456",width:9,in:&pen.project) }
print("PASS DrawingGuide: actual gesture dispatch, 15° direction, exact grid intersections, preview/export equality and invalid guards")
