import Foundation

func fill(_ color: String, _ path: [PathCommand]) -> VectorShape { VectorShape(fillHex: color, commands: path) }
func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ hex: String, r: Double = 0) -> VectorShape {
    fill(hex, Shapes.roundedRect(Rect(minX: x, minY: y, maxX: x+w, maxY: y+h), radius: r))
}
func disk(_ x: Double, _ y: Double, _ r: Double, _ hex: String) -> VectorShape {
    fill(hex, Shapes.circle(center: Vec2(x,y), r: r))
}
func stroked(_ path: [PathCommand], width: Double, color: String) -> VectorShape {
    VectorShape(fillHex: "#00000000", strokeHex: color, strokeWidth: width, commands: path)
}
func layer(_ name: String, _ shapes: [VectorShape], _ order: Int) -> Layer {
    let art = VectorArt(shapes: shapes)
    return Layer(name: name, kind: .vector, order: order, art: art, bounds: art.bounds)
}

guard CommandLine.arguments.count == 2 else { fatalError("Provide output directory") }
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
var p = Project(name: "风标工作台")
p.canvasWidth = 960; p.canvasHeight = 540; p.fps = 24; p.duration = 4; p.transparentBackground = false
p.backgroundHex = "#111E34"
var night = rect(0,0,960,540,"#111E34")
night.gradient = Gradient(stops: [GradientStop(offset: 0, hex: "#13243E"),
                                 GradientStop(offset: 0.76, hex: "#253B58"),
                                 GradientStop(offset: 1, hex: "#34405B")],
                          start: Vec2(0,0), end: Vec2(0.2,1))
let plate = layer("夜空布景", [night, disk(820,108,43,"#F3BE8C"),disk(837,95,36,"#C18D80"),rect(0,393,960,147,"#172541")], 0)
p.layers.append(plate)
var lines: [VectorShape] = [
    rect(302,198,12,218,"#141C30",r: 6), rect(302,193,12,211,"#AAB5A9",r: 6),
    rect(267,407,84,10,"#394864",r: 5), rect(290,393,38,14,"#59677D",r: 6),disk(307,194,8,"#F5CE98")
]
for x in stride(from: -90.0, to: 1090, by: 68) {
    lines.append(stroked(Shapes.line(Vec2(480+(x-480)*0.74,399),Vec2(x,550)),width: 1,color: "#293651"))
}
for y in [415.0, 431, 452, 480, 516] {
    lines.append(stroked(Shapes.line(Vec2(-11,y),Vec2(971,y)),width: 1,color: "#2D3953"))
}
p.layers.append(layer("台座与地面网格",lines,10))

func banner(_ y: Double) -> VectorArt {
    let points: [PathCommand] = [
        .move(Vec2(315, 213)), .cubic(c1: Vec2(366,201), c2: Vec2(390,y+55), to: Vec2(442,y+33)),
        .cubic(c1: Vec2(482,y+16), c2: Vec2(533,y-31), to: Vec2(620,y)),
        .line(Vec2(589,y+24)), .line(Vec2(620,y+52)),
        .cubic(c1: Vec2(533,y+21), c2: Vec2(486,y+64), to: Vec2(442,y+78)),
        .cubic(c1: Vec2(390,y+94), c2: Vec2(366,245), to: Vec2(315,263)),
        .close
    ]
    return VectorArt(shapes: [fill("#F0A45E",points),
        stroked([.move(Vec2(320,224)), .cubic(c1:Vec2(370,211),c2:Vec2(393,y+69),to:Vec2(445,y+46)),
                 .cubic(c1:Vec2(486,y+30),c2:Vec2(532,y-14),to:Vec2(604,y+8))],width:3,color:"#FFF0BD")])
}
var flag = layer("风袋 · 真实逐点变形", banner(215).shapes, 20)
try flag.keyVectorArt(banner(215), at: 0)
try flag.keyVectorArt(banner(162), at: 1)
try flag.keyVectorArt(banner(258), at: 2.1)
try flag.keyVectorArt(banner(215), at: 4)
p.layers.append(flag)

let traveler = layer("信号 · 动作引用", [disk(641,276,28,"#264967"),disk(641,276,16,"#86FFF2"),
     stroked(Shapes.line(Vec2(632,276),Vec2(650,276)),width: 3,color: "#253E60")], 30)
p.layers.append(traveler)
var track = LayerAnimation()
track.x.keys = [Keyframe(time: 0,value: -35), Keyframe(time: 0.5,value: 54), Keyframe(time: 1,value: -35)]
let base = ActionClip(name: "信号滑动", duration: 1, bones: [:], layers: [traveler.id:track])
try p.storeAction(base)
try p.linkAction(clipID: base.id, name: "第一次", start: 0, duration: 1.5)
try p.linkAction(clipID: base.id, name: "第二次", start: 2, duration: 2)
let before = [0.75,3].map { Pose(project: p,time: $0).layerTransform[traveler.id]!.tx }
var updated = base
track.x.keys[1].value = 90
updated.layers[traveler.id] = track
try p.replaceActionSource(updated)
let after = [0.75,3].map { Pose(project: p,time: $0).layerTransform[traveler.id]!.tx }
precondition(zip(before,after).allSatisfy { pair in pair.1 > pair.0+15 } && p.layer(traveler.id)?.anim.x.isEmpty == true)

let cel = try CelExposure.create(name: "星火 · 逐帧画格", in: &p)
for step in 0..<8 {
    let t = Double(step*12) / 24
    let x = 450 + Double(step*24), y = 350 - Double(step)*4
    let r = Double((step % 3)+1)*5+4
    _ = try CelExposure.append(stroked(Shapes.circle(center: Vec2(x,y),r:r),width:2.5,color:"#F7D794"), rootID:cel,at:t,in:&p)
    _ = try CelExposure.append(disk(x,y,3,"#A0F2EB"),rootID:cel,at:t,in:&p)
}

let comp = try p.addLayerComp(name: "只检查风袋", isolating: [flag.id])
let originalEyes = p.layers.map(\.visible)
try p.applyLayerComp(id: comp)
precondition(p.layer(flag.id)?.visible == true && p.layer(plate.id)?.visible == false)
try p.restoreLayerComp()
precondition(p.layers.map(\.visible) == originalEyes)
let frozen = p
precondition(p.layer(flag.id)?.vectorArt(at: 0.5) != p.layer(flag.id)?.vectorArt(at: 0))
p.markers = [Marker(time:0,name:"风标验收")]

let wav = output.appendingPathComponent("WindBench.wav")
let samples = (0..<192_000).flatMap { i -> [Float] in
    let t = Double(i)/48_000, pulse = exp(-9*(t-0.5*floor(t*2)))
    let env = min(1,max(0,min(t,4-t)/0.15))
    let tone = (0.028*sin(t*2*Double.pi*110)+pulse*0.026*sin(t*2*Double.pi*659.25))*env
    return [Float(tone),Float(tone*0.9)]
}
try VoiceSamples.writeWAV(wav,samples:samples,sampleRate:48_000,channels:2)
p.audio = AudioTrack(fileName: wav.lastPathComponent, displayName: "验收原声 · 本地合成", duration: 4)
let pack = output.appendingPathComponent("WindBench.animuse-pack")
try ProjectPack.save(p,audioURL:wav,to:pack)
let (opened,raw,_) = try ProjectPack.load(Data(contentsOf:pack))
precondition(p==opened && raw == (try? Data(contentsOf:wav)))
precondition(opened.actionInstanceList.count==2 && opened.layerCompList.count==1 && CelExposure.rows(rootID:cel,in:opened).count==8)
precondition(frozen.layer(flag.id)?.pointAnimation == opened.layer(flag.id)?.pointAnimation)
let html = HTMExport.encode(project:opened,audio:raw,audioMime:"audio/wav",options:.init(fps:24,loops:false))
try html.write(to: output.appendingPathComponent("WindBench.preview.html"),atomically:true,encoding:.utf8)
print("PASS WindBench: authored exposure + path deformation + two source-linked actions + layer comp + packed stereo audio")
