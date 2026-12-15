import Foundation

// A compound closed operand is one editable shape, not a flattened image.
do {
    let outer = VectorShape(fillHex:"#FFCC00",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:160,maxY:160)))
    let source = VectorArt(shapes:[outer])
    var l = Layer(name:"Compound",kind:.vector,art:source,bounds:source.bounds)
    let path = "M10,10 L140,10 L140,140 L10,140 Z M50,50 L50,100 L100,100 L100,50 Z"
    try l.appendLiquidPath(path,fill:"#0000FF",operation:.clip)
    precondition(l.art?.shapes[1].commands.count == 10)
    let result = try l.art!.resolvingLiquidShapes()
    precondition(!result.shapes[1].commands.isEmpty)
    let saved = l
    for bad in ["M0,0 L10,10","M0,0 L20,20 Z","M0,0 L10,10 Z extra","Mnan,0 L20,0 L20,20 Z"] {
        do { try l.appendLiquidPath(bad,fill:"#112233",operation:.clip); preconditionFailure("accepted malformed compound path") }
        catch {}
        precondition(l == saved)
    }
    try l.appendLiquidPath("M10,40 C40,0,100,100,150,40",fill:"#00000000",stroke:"#FF0000",width:4,operation:.clipInk)
    precondition(l.art?.shapes.last?.commands.count == 2)
    var project = Project(name:"Compound clip")
    project.layers = [l]
    try ProjectFile.validate(project)
    let decoded = try ProjectFile.decode(JSONEncoder().encode(project))
    precondition(decoded == project)
}
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func emit(_ p: Project, _ file: String) throws {
    let html = HTMExport.encode(project: p, audio: nil, options: .init(fps: p.fps))
    precondition(!html.isEmpty, "Rejected fixture: \(file)")
    try html.write(to: out.appendingPathComponent(file + ".html"), atomically: true, encoding: .utf8)
}
func reject(_ block: () throws -> Void) {
    do { try block(); fatalError("Invalid input was accepted") } catch {}
}
func rect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ hex: String = "#FF0000") -> VectorShape {
    VectorShape(fillHex: hex, commands: Shapes.rect(Rect(minX: x0, minY: y0, maxX: x1, maxY: y1)))
}
func circle(_ x: Double, _ y: Double, _ r: Double, _ hex: String = "#FF0000") -> VectorShape {
    VectorShape(fillHex: hex, commands: Shapes.circle(center: Vec2(x,y), r: r))
}
func layer(_ shapes: [VectorShape]) -> Layer {
    let art = VectorArt(shapes: shapes)
    return Layer(name: "光轮", kind: .vector, art: art, pivot: art.bounds.center, bounds: art.bounds)
}
func project(_ l: Layer) -> Project {
    var p = Project(name: "月蚀 · 液态形状")
    p.canvasWidth = 128; p.canvasHeight = 96; p.fps = 24; p.duration = 1.25
    p.layers = [l]
    return p
}
func area(_ shape: VectorShape) -> Double {
    HTMExport.flatten(shape.commands).reduce(0.0) { sum, ring in
        sum + zip(ring, ring.dropFirst()).reduce(0.0) { $0 + $1.0.x * $1.1.y - $1.0.y * $1.1.x } * 0.5
    }
}

let a = rect(10,10,80,86), b = rect(50,20,115,76,"#0000FF")
let original = layer([a,b])
let old = try JSONEncoder().encode(project(original))
precondition(!String(decoding: old, as: UTF8.self).contains("liquid"))
let legacy = try ProjectFile.decode(old)
precondition(legacy.layers[0] == original)
let modes: [LiquidOperation] = [.add, .subtract, .intersect, .clip]
for mode in modes {
    var value = original
    try value.setLiquidShape(at: 1, operation: mode)
    let draw = try value.art!.resolvingLiquidShapes()
    let again = try draw.resolvingLiquidShapes()
    precondition(!draw.hasLiquidShapes && draw == again && draw.bounds == original.bounds)
    precondition(value.art!.shapes[1].commands == b.commands)
    let first = area(draw.shapes[0]), upper = area(draw.shapes[1])
    switch mode {
    case .add: precondition(first == 7280 && upper == 0)
    case .subtract: precondition(first == 3640 && upper == 0)
    case .intersect: precondition(first == 1680 && upper == 0)
    case .clip: precondition(first == 5320 && upper == 1680)
    default: break
    }
    try emit(project(value), mode.rawValue)
    try value.setLiquidShape(at: 1, operation: .normal)
    precondition(value == original)
}
var donut = layer([circle(64,48,40), circle(64,48,20), rect(64,5,128,90,"#0000FF")])
try donut.setLiquidShape(at: 1, operation: .subtract)
try donut.setLiquidShape(at: 2, operation: .clip)
let donutDraw = try donut.art!.resolvingLiquidShapes()
precondition(abs(area(donutDraw.shapes[0]) - Double.pi * 1200) < 15)
precondition(abs(area(donutDraw.shapes[2]) - Double.pi * 600) < 8)
try emit(project(donut), "donut")
var outline = original
try outline.setLiquidShape(at: 1, operation: .add)
try outline.setLiquidShape(at: 0, operation: .normal, hollow: true)
try emit(project(outline), "outline")
var rounded = original
try rounded.setLiquidShape(at: 1, operation: .add, rounding: 16)
let smooth = try rounded.art!.resolvingLiquidShapes()
precondition(smooth.shapes[0].commands.filter { if case .quad = $0 { return true }; return false }.count == 2)
try emit(project(rounded), "round")

// Test tangency, touching vertices, containment, partial/full edge sharing,
// opposite winding and disjoint shapes. Compare to independent rectangle area.
var cases = 0
for x in [-15.0,0,10,15,25,55,60,80,90] {
    for y in [-15.0,0,10,19,45,61,74,86,91] {
        for mode in modes {
            for flip in [false, true] {
                var shape = rect(x,y,x+25,y+25)
                if flip { shape.commands = Shapes.polygon([Vec2(x,y),Vec2(x,y+25),Vec2(x+25,y+25),Vec2(x+25,y)]) }
                var v = layer([a,shape])
                try v.setLiquidShape(at: 1, operation: mode)
                let sample = try v.art!.resolvingLiquidShapes()
                let common = max(0,min(80,x+25) - max(10,x)) * max(0,min(86,y+25) - max(10,y))
                let expected = mode == .add ? 5320 + 625 - common : (mode == .subtract ? 5320 - common : common)
                let actual = area(sample.shapes[mode == .clip ? 1 : 0])
                precondition(abs(actual - expected) < 1e-5, "area: \(x) \(y) \(mode) \(flip) \(actual) \(expected)")
                cases += 1
            }
        }
    }
}
for mode in modes {
    var same = layer([a,a])
    try same.setLiquidShape(at: 1, operation: mode)
    let r = try same.art!.resolvingLiquidShapes()
    precondition(area(r.shapes[0]) == (mode == .subtract ? 0 : 5320))
    var flat = layer([a,rect(20,20,20,45)])
    try flat.setLiquidShape(at: 1, operation: mode)
    let rd = try flat.art!.resolvingLiquidShapes()
    precondition(area(rd.shapes[0]) == (mode == .intersect ? 0 : 5320))
}
print("PASS \(cases) independent CSG area cases + coincident/degenerate, holes, clips, rounded seams and hollow")

var bad = original
reject { try bad.setLiquidShape(at: -1, operation: .subtract) }
reject { try bad.setLiquidShape(at: 0, operation: .add) }
reject { try bad.setLiquidShape(at: 1, operation: .subtract, rounding: .nan) }
reject { try bad.setLiquidShape(at: 1, operation: .clip, rounding: 1) }
reject { try bad.setLiquidShape(at: 1, operation: .add, hollow: true) }
reject { try bad.appendLiquidShape(points: [.zero,.unitX,.unitY], fillHex:"#00Z000", operation: .add) }
reject { try bad.appendLiquidShape(points: [.zero,.unitX,.unitX], fillHex:"#00FF00", operation: .add) }
reject { try bad.moveLiquidShape(at: 0, by: Vec2(.infinity, 0)) }
reject { try bad.moveLiquidShape(at: 1, by: .unitX, time: -.infinity) }
precondition(bad == original)
var malformed = legacy
malformed.layers[0].art!.shapes[0].liquidOperation = .subtract
reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
malformed = legacy
malformed.layers[0].art!.shapes[1].liquidOperation = .add
malformed.layers[0].art!.shapes[0].commands.removeLast()
reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
malformed = legacy
malformed.layers[0].art!.shapes[1].liquidRounding = 999
reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformed)) }
var many = layer(Array(repeating: a, count: 34))
for i in 1..<34 { many.art!.shapes[i].liquidOperation = .clip }
reject { try ProjectFile.validate(project(many)) }
var polygon = layer([a])
try polygon.appendLiquidShape(points: [Vec2(12,12),Vec2(18,65),Vec2(66,45)], fillHex:"#F88420", operation:.subtract)
let extended = try polygon.art!.resolvingLiquidShapes()
precondition(polygon.art?.shapes.count == 2 && area(extended.shapes[0]) < 5320)
print("PASS v1 missing keys; import validation, atomic failure, shape limits, closed polygon creation")

// Circle cutter moves 48 px across the same base. Point positions are keyed,
// transforms stay static and the source path remains identical after pack I/O.
var moving = layer([rect(8,8,120,88), circle(40,48,13,"#0000FF")])
try moving.setLiquidShape(at: 1, operation: .subtract)
let source = moving
let startProject = project(source)
var history = History()
history.record(current: startProject, time: 1, label: "移动液态形状")
try moving.moveLiquidShape(at: 1, by: Vec2(48,0), time: 1)
precondition(moving.art == source.art && moving.pointAnimation?.keys.count == 2 && moving.anim.isEmpty)
let p = project(moving)
let undo = history.undo(current:p,time:1)!.0
precondition(undo == startProject)
let redo = history.redo(current:undo,time:1)!.0
precondition(redo == p)
let keyed = moving
reject { try moving.appendLiquidShape(points: [.zero,.unitX,.unitY], fillHex:"#00FF00", operation: .clip) }
reject { try moving.moveLiquidShape(at: 1, by: .unitX) }
precondition(keyed == moving)
let url = out.appendingPathComponent("Cutter.animuse-pack")
try ProjectPack.save(p, audioURL: nil, to: url)
let restored = try ProjectPack.load(Data(contentsOf: url)).0
precondition(restored == p)
for n in 0...24 {
    let t = Double(n) / 24
    let data = RenderInputs.pointFrame(layer: keyed, pose: Pose(project: p, time: t))!
    let sample = try keyed.vectorArt(at: t)!.resolvingLiquidShapes()
    precondition(data.art == sample && sample.bounds == data.bounds && data.boneIDs.isEmpty)
}
try emit(restored, "motion")

// Mask belongs in its own transform and keeps its alpha even if hidden.
var stencil = layer([rect(8,8,72,88,"#FFFFFF80")])
stencil.visible = false
stencil.anim.x.setKey(time: 0, value: 0)
stencil.anim.x.setKey(time: 1, value: 48)
var plate = layer([rect(-200,-100,400,400,"#4477FF")]); plate.order = 1
plate.maskLayerID = stencil.id
plate.anim.x.setKey(time: 0, value: 18)
var matte = project(stencil)
matte.layers.append(plate)
try emit(matte, "matte")
var mask = p
mask.layers[0].visible = false
plate.maskLayerID = moving.id
mask.layers.append(plate)
try emit(mask, "cutMask")
var rigid = project(source)
var bone = Bone(name: "右移", head: Vec2(40,48), length: 20)
bone.anim.x.setKey(time: 0, value: 8)
rigid.bones = [bone]
rigid.layers[0].boundBoneIDs = [bone.id]
rigid.layers[0].anim.x.setKey(time: 0, value: 4)
precondition(rigid.layers[0].samplesVectorGeometry && !rigid.layers[0].hasPointKeys)
let posed = RenderInputs.pointFrame(layer:rigid.layers[0],pose: Pose(project:rigid,time:0))!
precondition(posed.boneIDs.isEmpty && posed.bounds.minX == source.bounds.minX + 8)
try emit(rigid, "rig")
print("PASS move/undo/redo, pack, 25 production render inputs, hidden stencil, bone and layer motion")

// The contours do not overlap. A sufficiently broad signed-distance blend
// must still produce a bridge; a mere corner fillet would leave two islands.
var blobs = layer([circle(41,48,20),circle(87,48,20)])
try blobs.setLiquidShape(at: 1, operation: .blend, rounding: 8)
let separated = try blobs.art!.resolvingLiquidShapes()
precondition(separated.shapes[0].commands.filter { $0 == .close }.count == 2)
try emit(project(blobs), "separate")
try blobs.setLiquidShape(at: 1, operation: .blend, rounding: 24)
let merged = try blobs.art!.resolvingLiquidShapes()
precondition(merged.shapes[0].commands.filter { $0 == .close }.count == 1)
precondition(area(merged.shapes[0]) > area(separated.shapes[0]))
try emit(project(blobs), "bridge")
var concentric = layer([circle(64,48,20),circle(64,48,20)])
try concentric.setLiquidShape(at: 1, operation: .blend, rounding: 20)
let formed = try concentric.art!.resolvingLiquidShapes()
precondition(formed.bounds.center == concentric.bounds.center && formed.bounds.width > concentric.bounds.width + 8)
precondition(abs(area(formed.shapes[0]) - Double.pi * 625) < 20)
print("PASS signed-distance soft union: 6px gap, k=8 two islands, k=24 one bridge, coincident radius 20→25")

// Editable visual acceptance plate: no imported bitmaps or external effects.
// The eclipse is a real cutter in the illuminated disc, with five strips
// independently clipped to the changing silhouette and a second hollow orbit.
var night = Project(name: "月蚀 · 余辉")
night.canvasWidth = 640; night.canvasHeight = 360; night.duration = 4; night.fps = 24
night.transparentBackground = false
night.backgroundGradient = Gradient(fromHex: "#071524", toHex: "#204556", angleDeg: 90)
func addLayer(_ title: String, _ source: Layer) {
    var artwork = source
    artwork.name = title; artwork.order = night.layers.count * 10
    night.layers.append(artwork)
}
var sky: [VectorShape] = []
for i in 0...158 {
    let x = Double((i * i * 19 + i * 29 + 79) % 639)
    let y = Double((i * i * 37 + i * 41 + 59) % 278)
    let r = i.isMultiple(of: 7) ? 1.2 : 0.55
    sky.append(circle(x,y,r,i.isMultiple(of: 11) ? "#FFD39E" : "#C1DEED99"))
}
func ring(_ radius: Double, _ color: String) -> VectorShape {
    VectorShape(fillHex:"#00000000", strokeHex:color, strokeWidth:0.7,
                commands:Shapes.circle(center:Vec2(320,151),r:radius))
}
sky += [ring(112,"#E6D5A877"), ring(116,"#E6D5A855"), ring(154,"#90CDC955")]
for i in 0..<60 {
    let ray = Vec2.unitX.rotated(by: Double(i) * Double.pi / 30)
    sky.append(VectorShape(fillHex:"#00000000",strokeHex:"#EDD4A48F",strokeWidth:0.85,
                           commands:[.move(Vec2(320,151) + ray * 118),.line(Vec2(320,151) + ray * (i % 5 == 0 ? 125 : 121))]))
}
addLayer("星图刻度",layer(sky))
var disc = circle(320,151,93,"#FFE3AA")
disc.gradient = Gradient(fromHex:"#FFF2BD",toHex:"#FFA274",angleDeg:95)
var sun = layer([disc,circle(163,138,87,"#091128"),
                 rect(220,151,427,156,"#F9976C"),rect(220,168,427,176,"#F58F66"),
                 rect(220,190,427,202,"#EF745B"),rect(220,216,427,235,"#EF6455"),
                 circle(347,101,16,"#FFF4D688")])
try sun.setLiquidShape(at: 1, operation:.subtract)
for i in 2...6 { try sun.setLiquidShape(at: i, operation:.clip) }
try sun.moveLiquidShape(at: 1, by:Vec2(314,0), time:4)
addLayer("日轮",sun)
var orbit = layer([circle(320,151,102,"#FFDC8B"),circle(320,151,100,"#FFFFFF")])
try orbit.setLiquidShape(at: 1, operation:.subtract)
addLayer("星环",orbit)
var marker = layer([circle(320,49,4,"#FBCE89"),circle(320,49,2,"#FFF7DF")])
marker.pivot = Vec2(320,151)
marker.anim.rotation.setKey(time:0,value:-65)
marker.anim.rotation.setKey(time:4,value:65)
addLayer("刻度针",marker)
let slopes: [[Vec2]] = [
    [Vec2(0,210),Vec2(82,183),Vec2(195,249),Vec2(248,215),Vec2(333,261),Vec2(483,176),Vec2(564,215),Vec2(640,171)],
    [Vec2(0,196),Vec2(100,226),Vec2(195,270),Vec2(268,249),Vec2(418,289),Vec2(542,207),Vec2(640,237)],
    [Vec2(0,231),Vec2(142,249),Vec2(281,316),Vec2(395,288),Vec2(480,306),Vec2(640,229)]
]
for (i, slope) in slopes.enumerated() {
    let line = slope + [Vec2(640,360),Vec2(0,360)]
    let fill = ["#315163","#18394E","#0B2234"][i]
    var ridge = [VectorShape(fillHex:fill, commands:Shapes.polygon(line))]
    ridge.append(VectorShape(fillHex:"#00000000",strokeHex:"#DECAA077",strokeWidth:0.8,commands:PathBuilder.polygonPath(slope,closed:false)))
    addLayer("山影 " + String(i + 1),layer(ridge))
}
let clockURL = out.appendingPathComponent("Eclipse.animuse-pack")
try ProjectPack.save(night, audioURL:nil, to:clockURL)
let roundtrip = try ProjectPack.load(Data(contentsOf:clockURL)).0
precondition(roundtrip == night)
try emit(roundtrip, "Eclipse")
print("PASS Eclipse.animuse-pack → reload → 4.0 s, 24 fps HTML with moving subtraction, five live clips and orbital dial")

// MARK: Shape order and animated liquid-radius integration
func packAndRender(_ p: Project, _ name: String) throws -> Project {
    let dest = out.appendingPathComponent(name + ".animuse-pack")
    try ProjectPack.save(p, audioURL: nil, to: dest)
    let copy = try ProjectPack.load(Data(contentsOf: dest)).0
    precondition(p == copy)
    try emit(copy, name)
    return copy
}

let mint = rect(15,12,80,78,"#00FF00")
let violet = rect(26,22,70,76,"#FF00FF")
let cyan = rect(50,20,115,76,"#00FFFF")
var org = project(layer([a,b,mint,violet,cyan]))
let artID = org.layers[0].id
try org.layers[0].moveLiquidShape(at: 3, by: Vec2(11,0), time: 1)
let keys = org.layers[0].pointAnimation!.keys.map(\.id)
let oldShapes = org.layers[0].vectorArt(at:0.5)!.shapes
let picked = try ShapeStackEdit.apply(layerID:artID, selection:[4,0,2], move:.neighbors, in:&org)
precondition(picked == [0,1,2])
precondition(org.layers[0].pointAnimation!.keys.map(\.id) == keys)
precondition(org.layers[0].vectorArt(at:0.5)!.shapes == [0,2,4,1,3].map { oldShapes[$0] })
try ShapeStackEdit.configure(layerID:artID,at:1,operation:.clip,in:&org)
let newSlot = try ShapeStackEdit.configure(layerID:artID,at:2,operation:.subtract,in:&org)
precondition(newSlot == 1 && org.layers[0].art!.shapes.map(\.liquidMode) == [.normal,.subtract,.clip,.normal,.normal])
precondition(org.layers[0].art!.shapes.map(\.fillHex) == [a,cyan,mint,b,violet].map(\.fillHex))
let brokenCluster = org
reject { try ShapeStackEdit.apply(layerID:artID,selection:[0],move:.front,in:&org) }
reject { try ShapeStackEdit.apply(layerID:artID,selection:[1,2],move:.back,time:0.5,in:&org) }
reject { try ShapeStackEdit.apply(layerID:artID,selection:[0,1,2],move:.front,time:2,in:&org) }
reject { try ShapeStackEdit.configure(layerID:artID,at:0,operation:.subtract,in:&org) }
reject { try ShapeStackEdit.configure(layerID:artID,at:1,operation:.clip,rounding:9,in:&org) }
precondition(org == brokenCluster)
let top = try ShapeStackEdit.configure(layerID:artID,at:1,operation:.normal,in:&org)
precondition(top == 2 && org.layers[0].art!.shapes.map(\.liquidMode) == [.normal,.clip,.normal,.normal,.normal])
let drawn = try ShapeStackEdit.apply(layerID:artID,selection:[0,1],move:.front,in:&org)
precondition(drawn == [3,4])
precondition(org.layers[0].art!.shapes.map(\.fillHex) == [cyan,b,violet,a,mint].map(\.fillHex))
precondition(org.layers[0].vectorArt(at:0.5)!.shapes[2].commands == oldShapes[3].commands)
print("PASS stable neighbors, constructive/clip/normal cluster priority, point key identity and transactional guard")

var stacks = project(layer([a,mint,b]))
let stackID = stacks.layers[0].id
try ShapeStackEdit.configure(layerID:stackID,at:1,operation:.clip,in:&stacks)
try stacks.layers[0].moveLiquidShape(at:1,by:Vec2(20,0),time:1)
let beforeOrder = stacks
var undoStack = History()
undoStack.record(current:stacks,time:0.5,label:"动画叠序")
try ShapeStackEdit.apply(layerID:stackID,selection:[0,1],move:.front,time:0.5,in:&stacks)
try ShapeStackEdit.apply(layerID:stackID,selection:[0,1],move:.back,time:1,in:&stacks)
precondition(stacks.layers[0].pointAnimation == beforeOrder.layers[0].pointAnimation)
precondition(stacks.layers[0].art!.drawOrder(at:0.5.nextDown) == [0,1,2])
precondition(stacks.layers[0].art!.drawOrder(at:0.5) == [2,0,1])
precondition(stacks.layers[0].art!.drawOrder(at:1) == [0,1,2])
precondition(undoStack.undo(current:stacks,time:0)?.0 == beforeOrder)
precondition(undoStack.redo(current:beforeOrder,time:0)?.0 == stacks)
let loadedStacks = try packAndRender(stacks,"HeldOrder")
for i in 0..<30 {
    let t = stacks.frameClock.seconds(i)
    let q = RenderInputs.pointFrame(layer:loadedStacks.layers[0],pose:Pose(project:loadedStacks,time:t))!
    let order = q.art!.shapes.map(\.fillHex)
    precondition(order == ((12..<24).contains(i) ? [b,a,mint] : [a,mint,b]).map(\.fillHex))
}
var again = loadedStacks
try ShapeStackEdit.removeKey(layerID:stackID,at:1,in:&again)
precondition(again.layers[0].art!.drawOrder(at:1) == [2,0,1])
try ShapeStackEdit.removeKey(layerID:stackID,at:0.5,in:&again)
precondition(again == beforeOrder)
reject { try ShapeStackEdit.removeKey(layerID:stackID,at:1,in:&again) }
var movedKeys = loadedStacks
_ = try TimelineRipple.apply(atFrame:6,frames:4,in:&movedKeys)
precondition(movedKeys.layers[0].art!.shapes[0].paintOrderTrack?.keys.map(\.time) == [16,28].map { movedKeys.frameClock.seconds($0) })
_ = try TimelineRipple.apply(atFrame:6,frames:-4,in:&movedKeys)
for i in 0..<30 {
    let t = loadedStacks.frameClock.seconds(i)
    precondition(movedKeys.layers[0].art!.drawOrder(at:t) == loadedStacks.layers[0].art!.drawOrder(at:t))
}
var malformedOrder = stacks
malformedOrder.layers[0].art!.shapes[0].paintOrderTrack?.keys[0].value = 0.5
reject { _ = try ProjectFile.decode(JSONEncoder().encode(malformedOrder)) }
print("PASS held shape order before/on/after exact key, 30 frame inputs, save/reopen, undo/redo, remove and ripple")

var fluid = project(layer([circle(41,48,20),circle(87,48,20)]))
let fluidID = fluid.layers[0].id
try ShapeStackEdit.configure(layerID:fluidID,at:1,operation:.blend,rounding:8,in:&fluid)
let unkeyed = fluid
try fluid.layers[0].keyLiquidRadius(at:1,radius:24,time:1,easing:.linear)
let saved = fluid
let firstIDs = fluid.layers[0].art!.shapes[1].liquidRadiusTrack!.keys.map(\.id)
try fluid.layers[0].keyLiquidRadius(at:1,radius:21,time:1,easing:.linear)
try fluid.layers[0].keyLiquidRadius(at:1,radius:24,time:1,easing:.linear)
precondition(fluid.layers[0].art!.shapes[1].liquidRadiusTrack!.keys.map(\.id) == firstIDs && fluid == saved)
precondition(fluid.layers[0].samplesVectorGeometry && !fluid.layers[0].hasPointKeys)
precondition(fluid.layers[0].vectorArt(at:0.5)!.shapes[1].liquidRounding == 16)
precondition(fluid.layers[0].art!.shapes[1].liquidRounding == 8)
reject { try fluid.layers[0].keyLiquidRadius(at:1,radius:0,time:1) }
reject { try fluid.layers[0].keyLiquidRadius(at:0,radius:24,time:1) }
reject { try fluid.layers[0].keyLiquidRadius(at:1,radius:129,time:1) }
reject { try fluid.layers[0].keyLiquidRadius(at:1,radius:12,time:1,easing:.easeOutBack) }
reject { try fluid.layers[0].keyLiquidRadius(at:1,radius:12,time:.infinity) }
reject { try ShapeStackEdit.configure(layerID:fluidID,at:1,operation:.clip,in:&fluid) }
precondition(fluid == saved)
let reloadFluid = try packAndRender(fluid,"LiquidPulse")
for i in 0..<30 {
    let t = fluid.frameClock.seconds(i)
    let f = RenderInputs.pointFrame(layer:reloadFluid.layers[0],pose:Pose(project:reloadFluid,time:t))!
    let independent = try reloadFluid.layers[0].vectorArt(at:t)!.resolvingLiquidShapes()
    precondition(f.art == independent)
    let closed = f.art!.shapes[0].commands.filter { $0 == .close }.count
    if i == 0 { precondition(closed == 2) }
    if i == 24 { precondition(closed == 1) }
}
try fluid.layers[0].removeLiquidRadius(at:1,time:1)
precondition(fluid.layers[0].art!.shapes[1].liquidRadiusTrack?.keys.count == 1)
try fluid.layers[0].removeLiquidRadius(at:1)
precondition(fluid == unkeyed)
var badRadius = reloadFluid
badRadius.layers[0].art!.shapes[1].liquidRadiusTrack?.keys[1].time = 0
reject { _ = try ProjectFile.decode(JSONEncoder().encode(badRadius)) }
var rippleFluid = reloadFluid
_ = try TimelineRipple.apply(atFrame:12,frames:4,in:&rippleFluid)
for f in 0..<34 {
    let t = reloadFluid.frameClock.seconds(f)
    let sourceTime = reloadFluid.frameClock.seconds(f < 12 ? f : max(12,f-4))
    let expected = reloadFluid.layers[0].vectorArt(at:sourceTime)!.shapes[1].liquidRounding!
    let result = rippleFluid.layers[0].vectorArt(at:t)!.shapes[1].liquidRounding!
    precondition(abs(expected-result) < 0.000001)
}
print("PASS keyed SDF radius 8→24, independent channel correction/identity, 30 render inputs, exact 34-sample ripple hold and bad file rejection")

// A three-segment pen is not an implicit closed polygon. It is rasterized
// through a closed ribbon operand, retaining hidden edges and keyed exposure.
let pen = VectorShape(fillHex:"#00000000",strokeHex:"#0000FF",strokeWidth:10,
                      commands:[.move(Vec2(4,48)),.line(Vec2(48,48)),.line(Vec2(76,48)),.line(Vec2(124,48))])
var inkClip = project(layer([rect(16,14,110,82),pen]))
try inkClip.layers[0].setLiquidShape(at:1,operation:.clip)
try inkClip.layers[0].setInkEdge(shape:1,command:2,hidden:true)
try inkClip.layers[0].setInkKey(shape:1,time:0,end:0)
try inkClip.layers[0].setInkKey(shape:1,time:1,end:1,widthScale:1.6)
let inkCopy = try packAndRender(inkClip,"StrokeClip")
precondition(inkCopy.layers[0].art!.shapes[1].commands == pen.commands)
let intro = try inkCopy.layers[0].art!.resolvingInk(at:0)
let middle = try inkCopy.layers[0].art!.resolvingInk(at:0.5)
let finish = try inkCopy.layers[0].art!.resolvingInk(at:1)
precondition(intro.shapes[1].commands.isEmpty)
precondition(!middle.shapes[1].commands.isEmpty && area(middle.shapes[1]) < area(finish.shapes[1]))
for i in 0..<30 {
    let t = inkCopy.frameClock.seconds(i)
    let frame = RenderInputs.pointFrame(layer:inkCopy.layers[0],pose:Pose(project:inkCopy,time:t))!
    let q = try inkCopy.layers[0].art!.resolvingLiquidShapes(at:t)
    precondition(frame.art!.shapes == q.shapes)
}
reject { try inkClip.layers[0].setInkStop(shape:1,command:1,width:15,hex:"#FF9900") }
reject { try inkClip.layers[0].setInkBrush(shape:1,jitter:0.1) }
precondition(inkClip == inkCopy)
var inkCut = inkCopy
try inkCut.layers[0].setLiquidShape(at:1,operation:.subtract)
_ = try packAndRender(inkCut,"StrokeCut")
var asBase = project(layer([pen,rect(24,20,72,85)]))
try asBase.layers[0].setLiquidShape(at:1,operation:.intersect)
_ = try packAndRender(asBase,"StrokeBase")
var spline = pen
spline.commands = [.move(Vec2(5,48)),.cubic(c1:Vec2(21,10),c2:Vec2(45,10),to:Vec2(64,48)),
                   .cubic(c1:Vec2(87,86),c2:Vec2(112,86),to:Vec2(124,48))]
var ribbon = project(layer([rect(10,7,118,88),spline]))
try ribbon.layers[0].setLiquidShape(at:1,operation:.clip)
try ribbon.layers[0].setInkEdge(shape:1,command:2,hidden:true)
_ = try packAndRender(ribbon,"StrokeCurve")
print("PASS open liquid pen as clip, subtraction or base; moving exposure/width, hidden line and cubic, 30 render samples, unsupported profiles reject")

// Closed filled shapes can hide individual original edges. The CSG closure
// remains intact. The newly created cutter contour must not be hidden.
var framed = rect(10,10,112,86)
framed.strokeHex = "#00FF00"; framed.strokeWidth = 6
var badge = project(layer([framed,rect(45,27,77,69)]))
try badge.layers[0].setLiquidShape(at:1,operation:.subtract)
try badge.layers[0].setInkEdge(shape:0,command:1,hidden:true)
try badge.layers[0].setInkEdge(shape:1,command:2,hidden:true)
try badge.layers[0].setInkKey(shape:0,time:0,end:0)
try badge.layers[0].setInkKey(shape:0,time:1,end:1)
let exposed = try packAndRender(badge,"Silhouette")
precondition(exposed.layers[0].art!.shapes.count == 2)
for t in [0.0,0.5,1.0] {
    let x = try exposed.layers[0].art!.resolvingInk(at:t)
    precondition(x.shapes.count == 3 && x.shapes[1].strokeHex == "#00FF00")
    precondition(abs(area(x.shapes[0]) - Double(102*76-32*42)) < 1e-7)
}
print("PASS independent edge hiding on liquid base and cutter, outline exposure leaves fill area unchanged")

// The first and fifth cubic commands are the same logical anchor; two
// coincident shapes still have distinct identities. Disjoint subpaths are
// not joined just because they belong to the same filled object.
let disk = VectorShape(fillHex:"#114477",commands:Shapes.circle(center:Vec2(60,48),r:12))
let rings = VectorShape(fillHex:"#6699CC",commands:disk.commands + Shapes.circle(center:Vec2(60,48),r:22))
let pointArt = VectorArt(shapes:[disk,rings,disk])
let pointPicker = try ShapePathSelection(pointArt)
func anchor(_ shape: Int,_ index: Int) -> PointRef { PointRef(shape:shape,command:index,role:.anchor) }
precondition(pointPicker.anchors.count == 16)
precondition(pointPicker.canonical(anchor(0,4)) == anchor(0,0))
precondition(pointPicker.canonical(anchor(0,5)) == nil)
let partialPoints = pointPicker.expanding([anchor(0,4),anchor(1,1),anchor(2,2)])
precondition(partialPoints.count == 12 && pointPicker.completeShapes(partialPoints) == [0,2])
reject { _ = try pointPicker.exactShapes(Array(partialPoints)) }
let everything = pointPicker.expanding(partialPoints.union([anchor(1,7)]))
let selectedAll = try pointPicker.exactShapes(Array(everything))
precondition(selectedAll == [0,1,2])
reject { _ = try pointPicker.exactShapes(Array(everything) + [anchor(0,4)]) }
reject { _ = try pointPicker.exactShapes(Array(everything) + [PointRef(shape:1,command:1,role:.controlIn)]) }
reject { _ = try pointPicker.exactShapes(Array(everything) + [anchor(3,9)]) }
var pickDoc = project(layer(pointArt.shapes))
let byPoint = try pointPicker.exactShapes(Array(pointPicker.expanding([anchor(2,1),anchor(0,2)])))
try ShapeStackEdit.apply(layerID:pickDoc.layers[0].id,selection:byPoint,move:.neighbors,time:0.5,in:&pickDoc)
precondition(pickDoc.layers[0].art?.drawOrder(at:0.5) == [0,2,1])
print("PASS whole-shape anchor selection, seam aliases, connected subpaths, coincident shapes, incomplete/duplicate/handle rejection and keyed neighbors")

// A live moving hole and animated authored pressure, in the same real
// editable layer as the preserved closed-band outline.
let beforeClipInk = try ClipInkFixture26.base()
var clipped = beforeClipInk
try ClipInkFixture26.edit(&clipped)
precondition(clipped.layers[0].pointAnimation == beforeClipInk.layers[0].pointAnimation)
precondition(clipped.layers[0].art!.shapes.map(\.commands) == beforeClipInk.layers[0].art!.shapes.map(\.commands))
precondition(clipped.layers[0].art!.shapes.map(\.ink) == beforeClipInk.layers[0].art!.shapes.map(\.ink))
let clipLoaded = try packAndRender(clipped,"ClipInk")
let layer26 = clipLoaded.layers[0]
let clipShapeCount = try layer26.art!.drawingSlots(at:0).art.shapes.count
precondition(clipShapeCount > 28)
var clips = 0
for n in (0...24).reversed() {
    let t = Double(n)/24, pose = Pose(project:clipLoaded,time:t)
    let source = layer26.vectorArt(at:t)!
    let sample = VectorPointPose(layer:layer26,pose:pose)!
    let rendered = try sample.renderedSlots(layer:layer26,pose:pose)
    let native = RenderInputs.pointFrame(layer:layer26,pose:pose)
    precondition(native?.art == rendered.painted && rendered.art.shapes.count == clipShapeCount)
    let output = rendered.art.shapes
    let pressureIDs = output.indices.filter { rendered.paintSources?[$0] == 2 && rendered.inkSlots.contains($0) }
    let bandIDs = output.indices.filter { rendered.paintSources?[$0] == 3 && rendered.inkSlots.contains($0) }
    precondition(pressureIDs.count > 28 && bandIDs.count == 1)
    if n == 0 { precondition(pressureIDs.allSatisfy { output[$0].commands.isEmpty }) }
    if n >= 8 { precondition(pressureIDs.contains { !output[$0].commands.isEmpty }) }
    let overpaint = output[bandIDs[0]]
    precondition(overpaint.fillHex == "#E2FBFF" && !overpaint.commands.isEmpty && overpaint.strokeHex == nil)
    let penPoints = (pressureIDs+bandIDs).flatMap { output[$0].commands.compactMap(\.endPoint) }
    precondition(penPoints.allSatisfy { $0.x >= 12-1e-7 && $0.x <= 116+1e-7 && $0.y >= 14 && $0.y <= 83 })
    let fill = rendered.fillOnly().art
    precondition((pressureIDs+bandIDs).allSatisfy { fill.shapes[$0].opacity == 0 })
    precondition(source.shapes[2].commands.count == 5 && source.shapes[3].commands.count == 5)
    clips += 10
}
try emit(ClipInkFixture26.uncut(clipLoaded),"ClipInk-Uncut")
try emit(ClipInkFixture26.stencil(clipLoaded,excludingStrokes:true),"ClipInk-NoPen")
try emit(ClipInkFixture26.stencil(clipLoaded,excludingStrokes:false),"ClipInk-WithPen")

var invalidClip = beforeClipInk
reject { try ShapeStackEdit.configure(layerID:layer26.id,at:2,operation:.clip,in:&invalidClip) }
reject { try ShapeStackEdit.configure(layerID:layer26.id,at:2,operation:.clipInk,rounding:1,in:&invalidClip) }
reject { try ShapeStackEdit.configure(layerID:layer26.id,at:0,operation:.clipInk,in:&invalidClip) }
precondition(invalidClip == beforeClipInk)
var cleared = clipLoaded
try ShapeStackEdit.configure(layerID:layer26.id,at:3,operation:.normal,in:&cleared)
try ShapeStackEdit.configure(layerID:layer26.id,at:2,operation:.normal,in:&cleared)
// Normalizing the first clip leaves the already restored later drawing
// unchanged, and the untouched original drawing channels come back.
precondition(cleared.layers[0].art == beforeClipInk.layers[0].art)
precondition(cleared.layers[0].pointAnimation == beforeClipInk.layers[0].pointAnimation)
print("PASS \(clips) retained Clip paint geometry checks, authored animation/ink, pack and slot stability, native and fill-only render paths")

// A hidden ordinary pen must not fall back to the pressure brush's 2 px
// default just because the source carries a colour with a width of zero.
let mutedPen = VectorShape(fillHex:"#7646AD",strokeHex:"#FFEE30",strokeWidth:0,
                           commands:Shapes.rect(Rect(minX:5,minY:8,maxX:40,maxY:46)))
var zeroPen = layer([a,mutedPen])
try zeroPen.setLiquidShape(at:1,operation:.clipInk)
let zeroDrawing = try zeroPen.art!.drawingSlots(at:0)
precondition(zeroDrawing.art.shapes.count == 2 && zeroDrawing.inkSlots.isEmpty &&
             zeroDrawing.art.shapes[1].fillHex == "#7646AD" &&
             zeroDrawing.art.shapes[1].strokeHex == nil && !zeroDrawing.art.shapes[1].commands.isEmpty)
print("PASS D19 zero-width stroke stays hidden; clipped fill is kept")
