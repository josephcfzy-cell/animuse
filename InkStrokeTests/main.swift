import Foundation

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
func layer(_ shapes: [VectorShape]) -> Layer {
    let art = VectorArt(shapes: shapes)
    return Layer(name: "墨线", kind: .vector, art: art, pivot: art.bounds.center, bounds: art.bounds)
}
func project(_ l: Layer) -> Project {
    var p = Project(name: "逐点墨线")
    p.canvasWidth = 128; p.canvasHeight = 96; p.fps = 24; p.duration = 1.25
    p.layers = [l]
    return p
}

func pen(_ commands: [PathCommand], color: String = "#FF0000", width: Double = 8) -> VectorShape {
    VectorShape(fillHex: "#00000000", strokeHex: color, strokeWidth: width, commands: commands)
}
let base = layer([pen([.move(Vec2(14,48)),.line(Vec2(64,48)),.line(Vec2(114,48))])])
let old = try JSONEncoder().encode(project(base))
precondition(!String(decoding: old,as: UTF8.self).contains("\"ink\""))
let legacy = try ProjectFile.decode(old)
precondition(legacy.layers == [base])
var taper = base
try taper.setInkStop(shape: 0, command: 0, width: 2, hex: "#FF0000")
try taper.setInkStop(shape: 0, command: 1, width: 30, hex: "#00FF00")
try taper.setInkStop(shape: 0, command: 2, width: 4, hex: "#0000FF")
let immutable = taper
precondition(taper.art!.hasInk && !taper.art!.hasAnimatedInk && taper.bounds == base.bounds)
precondition(taper.art!.shapes[0].commands == base.art!.shapes[0].commands)
precondition(!AnimatedLayerIndex(project(taper)).authored.contains(taper.id))
try emit(project(taper), "taper")
reject { try taper.setInkStop(shape: -1, command: 0, width: 2, hex: "#FF0000") }
reject { try taper.setInkStop(shape: 0, command: Int.max, width: 2, hex: "#FF0000") }
reject { try taper.setInkStop(shape: 0, command: 0, width: 2, hex: "#FFF\">") }
reject { try taper.setInkStop(shape: 0, command: 0, width: .nan, hex: "#FF0000") }
reject { try taper.setInkKey(shape: 0, time: -0.1) }
reject { try taper.setInkKey(shape: 0, time: .infinity) }
reject { try taper.setInkKey(shape: 0, time: 0.3, start: 0.9, end: 0.5) }
reject { try taper.setInkBrush(shape: 0, jitter: 0, widthNoise: .infinity) }
reject { try taper.setInkBrush(shape: 0, seed: Int.max) }
reject { try taper.setInkEdge(shape: 0, command: 0, hidden: true) }
reject { try taper.removeInkStop(shape: 0, command: 0, time: 0.75) }
reject { try taper.removeInkKey(shape: 0, time: 0.5) }
precondition(taper == immutable)
var split = layer([rect(10,10,90,80),rect(20,20,40,40)])
try split.setInkStop(shape: 0, command: 0, width: 3, hex: "#FF00FF")
let before = split
reject { try split.setLiquidShape(at: 1, operation: .subtract) }
precondition(split == before)
try split.clearInk(shape: 0)
try split.setLiquidShape(at: 1, operation: .add)
reject { try split.setInkStop(shape: 0, command: 0, width: 2, hex: "#FF0000") }
var broken = project(taper)
broken.layers[0].art?.shapes[0].ink?.hiddenEdges = [2,2]
reject { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
broken.layers[0].art?.shapes[0].ink?.hiddenEdges = []
broken.layers[0].art?.shapes[0].ink?.keys = [InkKey(time: 0.5,start: 0,end: 1,widthScale: 1),InkKey(time: 0.5,start: 0,end: 1,widthScale: 2)]
reject { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
try taper.clearInk(shape: 0)
precondition(taper == base)
print("PASS legacy, 16 invalid command/import cases, liquid rejection both directions, atomic edits + clear")

var painted = immutable
try painted.setInkKey(shape: 0, time: 1, end: 1)
try painted.setInkKey(shape: 0, time: 0, end: 0)
let p = project(painted)
let url = out.appendingPathComponent("Taper.animuse-pack")
try ProjectPack.save(p, audioURL: nil, to: url)
let restored = try ProjectPack.load(Data(contentsOf: url)).0
precondition(restored == p && AnimatedLayerIndex(p).authored.contains(painted.id))
let ghosts = TraceSettings(mode: .selectedKeys).samples(in: p, at: 0.5, count: 2, layerID: painted.id)
precondition(ghosts.map(\.time).sorted() == [0,1])
var history = History()
history.record(current: legacy, time: 0.1, label: "笔锋")
let undo = history.undo(current: p, time: 1)!.0
let redo = history.redo(current: undo, time: 0.1)!.0
precondition(undo == legacy && redo == p)
try emit(restored,"write")
for frame in 0...24 {
    let t = Double(frame)/24
    let renderer = RenderInputs.pointFrame(layer: painted, pose: Pose(project:p, time:t))!
    let art = try painted.art!.resolvingInk(at:t)
    precondition(renderer.art == art && renderer.bounds == art.bounds && !art.hasInk)
    precondition(painted.art!.shapes[0].ink!.sample(at:t).end == t)
    if frame == 0 { precondition(art.shapes.dropFirst().allSatisfy { $0.commands.isEmpty }) }
}
var plate = layer([rect(-100,-100,300,300,"#FFFFFF")]); plate.maskLayerID = painted.id; plate.order = 1
plate.anim.x.setKey(time: 0, value: 14)
var matte = p
matte.layers[0].visible = false
matte.layers.append(plate)
try emit(matte, "mask")
try painted.removeInkKey(shape: 0, time: 1)
try painted.removeInkKey(shape: 0, time: 0)
precondition(painted == immutable)
print("PASS 25 actual render inputs, independent mask, pack round-trip, undo/redo, onion keys + animated layer filter")

var pulsing = base
try pulsing.setInkStop(shape: 0, command: 1, width: 8, hex: "#0000FF", time: 1)
try pulsing.setInkStop(shape: 0, command: 1, width: 8, hex: "#FF0000", time: 0)
try emit(project(pulsing), "color")
try pulsing.setInkStop(shape: 0, command: 1, width: 24, hex: "#0000FF", time: 1)
let edited = pulsing.art!.shapes[0]
let mid = edited.ink!.stop(1,on:edited,at:0.5)
precondition(edited.ink!.stops.count == 2 && mid.width == 16 && mid.hex == "#800080")
try emit(project(pulsing), "pressure")
try pulsing.removeInkStop(shape: 0, command: 1, time: 1)
try pulsing.removeInkStop(shape: 0, command: 1, time: 0)
precondition(pulsing == base)
var trim = layer([pen([.move(Vec2(10,15)), .line(Vec2(20,15)), .line(Vec2(110,15)),
                       .move(Vec2(10,65)), .line(Vec2(110,65))])])
try trim.setInkKey(shape: 0,time: 0,start: 0.125,end: 0.75,widthScale: 1.5)
try emit(project(trim),"trim")
var box = layer([VectorShape(fillHex:"#00CC00",strokeHex:"#FF0000",strokeWidth:8,
                             commands:Shapes.polygon([Vec2(20,16),Vec2(108,16),Vec2(108,80),Vec2(20,80)]))])
try box.setInkEdge(shape: 0,command: 2,hidden:true)
try box.setInkEdge(shape: 0,command: 4,hidden:true)
precondition(box.art!.shapes[0].commands.count == 5)
try emit(project(box),"hiding")
try box.setInkEdge(shape: 0,command: 2,hidden:false)
try box.setInkEdge(shape: 0,command: 4,hidden:false)
precondition(!box.art!.hasInk)
try emit(project(box),"restored")
print("PASS unequal subpaths, trim and scale, hidden edges incl. close, animated stop replacement/removal")

let curve = layer([pen([.move(Vec2(15,48)), .quad(control: Vec2(40,4), to: Vec2(64,48)),
                        .cubic(c1: Vec2(75,85), c2: Vec2(99,85), to: Vec2(114,48))])])
var shaken = curve
try shaken.setInkBrush(shape:0,jitter:4,widthNoise:0.45,colorNoise:0.4,seed:810,fps:6)
let s0 = try shaken.art!.resolvingInk(at:0)
let sA = try shaken.art!.resolvingInk(at:1/8)
let sB = try shaken.art!.resolvingInk(at:1/6)
precondition(s0 == sA && s0 != sB)
precondition(s0.shapes.map(\.fillHex) != sB.shapes.map(\.fillHex))
precondition(s0.shapes.map(\.commands) != sB.shapes.map(\.commands))
try emit(project(shaken),"brush")
try shaken.setInkBrush(shape:0,jitter:4,widthNoise:0.45,colorNoise:0.4,seed:810,fps:0)
let still = try shaken.art!.resolvingInk(at:1234)
precondition(s0 == still)
var rig = project(immutable)
var bone = Bone(name:"水平平移",head: Vec2(14,48),length: 50)
bone.anim.x.setKey(time: 0, value: 4)
rig.bones = [bone]; rig.layers[0].boundBoneIDs = [bone.id]
rig.layers[0].anim.x.setKey(time: 0, value: 2)
try rig.layers[0].keyPoint(PointRef(shape:0, command:1, role:.anchor), to: Vec2(64,20), at:1)
let posed = RenderInputs.pointFrame(layer:rig.layers[0],pose:Pose(project:rig,time:1))!
precondition(posed.boneIDs.isEmpty && posed.art!.shapes[0].commands[1] == .line(Vec2(68,20)))
try emit(rig,"rig")
print("PASS deterministic random access, 6 Hz holds, zero-rate freeze, quadratic/cubic and skinned point keys")

// Editable acceptance plate. Everything below is Animuse vector source and
// source-level keys. No PNGs, precomputed animation frames or injected scripts.
var scene = Project(name: "鹤过千山 · Inkflight")
scene.canvasWidth = 800; scene.canvasHeight = 450; scene.fps = 24; scene.duration = 4
scene.transparentBackground = false
scene.backgroundGradient = Gradient(fromHex: "#ECD5AF",toHex:"#FCF5DB",angleDeg:90)
let charcoal = "#183231", ochre = "#AF6637", rice = "#FFF5D8"
func disc(_ x: Double, _ y: Double, _ r: Double, _ color: String) -> VectorShape {
    VectorShape(fillHex:color,commands:Shapes.circle(center:Vec2(x,y),r:r))
}
func poly(_ xy: [Vec2], _ hex: String) -> VectorShape { VectorShape(fillHex:hex,commands:Shapes.polygon(xy)) }
func curve(_ points: [Vec2], _ color: String, _ w: Double) -> VectorShape {
    pen(PathBuilder.smoothPath(points,closed:false,tension:0.66),color:color,width:w)
}
func put(_ item: Layer, _ title: String) {
    var l = item; l.order = scene.layers.count*10; l.name = title; scene.layers.append(l)
}
func glide(_ layer: inout Layer) {
    layer.anim.x.setKey(time:0,value:-40,easing:.linear)
    layer.anim.x.setKey(time:4,value:20)
    for (t,y) in [(0.0,6.0),(1.1,-6.0),(2.3,4.0),(3.4,-5.0),(4.0,-3.0)] {
        layer.anim.y.setKey(time:t,value:y)
    }
}
var sun = disc(566,168,112,"#D34A32")
sun.gradient = Gradient(fromHex:"#B72E22",toHex:"#EF864D",angleDeg:75)
var marks = [sun]
for r in [117.0,120,152] {
    marks.append(pen(Shapes.circle(center:Vec2(566,168),r:r),color:"#C88B5099",width:0.6))
}
for i in 0..<270 {
    let x = Double((i*147+33*i*i+11)%800), y = Double((i*91+7*i*i+23)%450)
    marks.append(disc(x,y,Double(3+i%9)/12.0,i%7 == 0 ? "#C27A4299" : "#F8E5B688"))
}
put(layer(marks),"朱日 · 金粉")
let heights = [[290,270,293,261,276,223,260,288,301,325,296,311,271,292,241,290,223,273],
               [233,281,278,309,290,313,287,320,341,320,342,306,328,313,294,241,264,210],
               [307,286,321,338,312,334,369,350,383,382,352,358,342,329,348,330,353,292],
               [368,325,343,371,390,358,383,398,427,409,377,389,375,358,372,340,319,332]]
for (j,line) in heights.enumerated() {
    let ridge = line.enumerated().map { Vec2(Double($0.offset)*50-22,Double($0.element)) }
    var crest = [Vec2]()
    for (i,pt) in ridge.dropLast().enumerated() {
        for k in 0..<16 {
            let wobble = sin(Double(i*17+k*5))*3 + cos(Double(k*3+i*2))*2.7
            crest.append(pt.lerp(ridge[i+1],Double(k)/16)+Vec2(0,wobble))
        }
    }
    let colors = ["#D5C5A3","#A4AE92","#567D71","#214D48"]
    var mountain = poly(crest+[Vec2(840,470),Vec2(-50,470)],colors[j])
    mountain.gradient = Gradient(fromHex:colors[j],toHex:["#F7EDD0","#ECE3C3","#C6D0AC","#073532"][j],angleDeg:90)
    var m = layer([mountain,pen(PathBuilder.polygonPath(crest,closed:false),color:"#E1BB7077",width:0.8)])
    m.anim.x.setKey(time:0,value:0,easing:.linear)
    m.anim.x.setKey(time:4,value: -Double(j + 1)*4)
    put(m,"叠嶂 · " + String(j+1))
}
for j in 0..<3 {
    let y = 53.0 + Double(j)*26
    let x = j == 0 ? 615.0 : (j == 1 ? 30 : 625)
    var mists = [VectorShape]()
    for k in 0..<3 {
        let r = 10.0 - Double(k)*2.5, a = x+Double(k)*10, h = y+Double(k)*4
        mists.append(curve([Vec2(a,h),Vec2(a+35,h),Vec2(a+45,h-r),Vec2(a+56,h-r*0.7),
                            Vec2(a+69,h-r*1.6),Vec2(a+87,h),Vec2(a+148,h)],"#FFF5CFBF",0.85))
    }
    var mist = layer(mists)
    mist.anim.x.setKey(time:0,value:12,easing:.linear); mist.anim.x.setKey(time:4,value:-18)
    put(mist,"云气 · " + String(j+1))
}
let gust = [Vec2(-16,286),Vec2(144,238),Vec2(238,266),Vec2(257,314),Vec2(170,318),
            Vec2(203,274),Vec2(369,306),Vec2(558,348),Vec2(709,298),Vec2(820,257)]
for j in 0...2 {
    let path = gust.enumerated().map { $0.element + Vec2(Double(j)*4,Double(j*7)*cos(Double($0.offset)*0.82)) }
    var stroke = layer([curve(path,ochre,1)])
    let widths = [0.25,3.0,7.0,1.2,5.0,1.4,0.6,6.2,1.0,0.1]
    let hues = ["#B87846","#B57033","#D88C42","#E9BB70","#FDDF92","#EFA948","#DF8F3B","#FED18B","#F4C065","#E99659"]
    for i in path.indices {
        try stroke.setInkStop(shape:0,command:i,width:j == 0 ? widths[i] : widths[i]*0.23,hex:j == 0 ? hues[i] : ochre)
    }
    let offset = Double(j)*0.13
    try stroke.setInkKey(shape:0,time:offset,end:0)
    try stroke.setInkKey(shape:0,time:2.5+offset,end:1)
    try stroke.setInkKey(shape:0,time:3.2+offset,start:0,end:1,widthScale:1.3)
    try stroke.setInkKey(shape:0,time:4,start:0.32,end:1,widthScale:0.6)
    if j == 0 {
        try stroke.setInkBrush(shape:0,jitter:0.25,widthNoise:0.17,colorNoise:0.03,seed:29,fps:8)
        try stroke.setInkStop(shape:0,command:7,width:9,hex:"#D84422",time:3.3)
    }
    put(stroke,"金风 · 逐点笔锋 " + String(j+1))
}
var legs = layer([
    curve([Vec2(349,202),Vec2(238,205),Vec2(139,218),Vec2(110,219)],charcoal,4),
    curve([Vec2(342,211),Vec2(242,220),Vec2(146,238),Vec2(112,241)],charcoal,4),
    curve([Vec2(158,215),Vec2(139,218),Vec2(115,225)],charcoal,1.6),
    curve([Vec2(162,235),Vec2(144,238),Vec2(117,248)],charcoal,1.6)
])
for i in 0...3 { try legs.setInkStop(shape:i,command:i<2 ? 3:2,width:0.1,hex:charcoal) }
glide(&legs); put(legs,"归鹤 · 双足")
func wing(_ back: Bool) throws -> Layer {
    let root = Vec2(405,197)
    var feathers = [VectorShape]()
    let baseColor = back ? "#44605A" : charcoal
    for i in 0..<12 {
        let k = Double(i)
        let p = Vec2(346+k*4.2,197-k*4)
        let a = Vec2(275+k*6,176-k*8.4)
        let b = Vec2(226+k*8,161-k*10)
        let c = Vec2(180+k*10,144-k*10.5)
        // Leave headroom at the top of the arc of the farther wing.
        let sweep = [p,a,b,c].map { root.lerp($0, back ? 0.80 : 1.0) }
        feathers.append(curve(sweep,i%3 == 0 ? "#33524D" : baseColor,18))
    }
    var l = layer(feathers)
    for i in 0..<12 {
        let color = feathers[i].strokeHex!
        try l.setInkStop(shape: i,command: 0,width: 26,hex: color)
        try l.setInkStop(shape: i,command: 1,width: 19,hex: color)
        try l.setInkStop(shape: i,command: 2,width: 11,hex: color)
        try l.setInkStop(shape: i,command: 3,width: 0,hex: color)
        try l.setInkBrush(shape:i,jitter:0.35,widthNoise:0.06,seed:i+15,fps:0)
    }
    l.pivot = root
    let offset = back ? 22.0 : -3
    for (t,r) in [(0.0,-9.0),(1.1,8.0),(2.3,-5.0),(3.4,4.0),(4.0,-2.0)] { l.anim.rotation.setKey(time:t,value:r+offset) }
    glide(&l)
    return l
}
try put(wing(true),"归鹤 · 远翼")
let belly: [PathCommand] = [
    .move(Vec2(245,187)),.cubic(c1:Vec2(308,167),c2:Vec2(348,154),to:Vec2(407,178)),
    .cubic(c1:Vec2(437,191),c2:Vec2(464,176),to:Vec2(539,146)),
    .cubic(c1:Vec2(562,138),c2:Vec2(570,141),to:Vec2(580,150)),
    .cubic(c1:Vec2(582,161),c2:Vec2(568,166),to:Vec2(551,165)),
    .cubic(c1:Vec2(488,178),c2:Vec2(466,218),to:Vec2(400,224)),
    .cubic(c1:Vec2(360,229),c2:Vec2(291,210),to:Vec2(269,216)),.line(Vec2(294,201)),.close]
var white = VectorShape(fillHex:rice,strokeHex:charcoal,strokeWidth:1.1,commands:belly)
white.gradient = Gradient(fromHex:rice,toHex:"#C8CBAC",angleDeg:86)
var bird = layer([white,
    poly([Vec2(577,148),Vec2(675,132),Vec2(578,158)],"#5A3E28"),
    poly([Vec2(577,148),Vec2(675,132),Vec2(577,153)],"#D39E58"),
    curve([Vec2(434,212),Vec2(485,188),Vec2(532,166),Vec2(561,159),Vec2(578,154)],charcoal,10),
    curve([Vec2(541,147),Vec2(560,141),Vec2(573,144)],"#BF2D1F",6),
    disc(565,151,5,charcoal),disc(565,151,3,"#F2AD54"),disc(566,151,2,"#0E2124"),disc(567,150,0.8,rice)])
try bird.setInkStop(shape:3,command:0,width:0.2,hex:charcoal)
try bird.setInkStop(shape:3,command:4,width:4,hex:charcoal)
try bird.setInkStop(shape:4,command:0,width:0,hex:"#BF2D1F")
glide(&bird); put(bird,"归鹤 · 丹顶")
try put(wing(false),"归鹤 · 近翼")
var cover: [VectorShape] = []
for i in 0..<13 {
    let k = Double(i)
    let tip = Vec2(263+6*k,196-9*k)
    let p = Vec2(407-2*k,208-2*k)
    cover.append(curve([p,Vec2(355+k*2,196-4*k),tip],i%3 == 0 ? "#E6DFC4" : rice,13))
}
var plume = layer(cover)
for i in cover.indices {
    try plume.setInkStop(shape:i,command:2,width:0.2,hex:cover[i].strokeHex!)
}
plume.pivot = Vec2(405,197)
for (t,r) in [(0.0,-12.0),(1.1,5.0),(2.3,-8.0),(3.4,1.0),(4.0,-5.0)] { plume.anim.rotation.setKey(time:t,value:r) }
glide(&plume); put(plume,"归鹤 · 白羽")
let sceneURL = out.appendingPathComponent("Inkflight.animuse-pack")
try ProjectPack.save(scene,audioURL:nil,to:sceneURL)
let proof = try ProjectPack.load(Data(contentsOf:sceneURL)).0
precondition(proof == scene)
try emit(proof,"Inkflight")
print("PASS Inkflight.animuse-pack → reloaded editable 800 × 450, 4 s / 24 fps calligraphic vector shot")

try InkFlowFixture.exercise(in:out.appendingPathComponent("D11-D18",isDirectory:true))
