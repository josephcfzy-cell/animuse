import Foundation

let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
func emit(_ p: Project, _ name: String) throws {
    let html = HTMExport.encode(project:p,audio:nil,options:.init(fps:p.fps))
    precondition(!html.isEmpty, "No HTML for \(name)")
    try html.write(to:out.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
    for f in [0,12,24] {
        let svg = try StandaloneSVG.encode(p,time:Double(f)/24)
        try svg.write(to:out.appendingPathComponent("\(name)-\(f).svg"))
    }
}
func reject(_ call: () throws -> Void) {
    do { try call(); fatalError("Invalid input accepted") } catch {}
}
func panel(_ x: Double) -> Layer {
    let r = Rect(minX:x+8,minY:8,maxX:x+120,maxY:120)
    let art = VectorArt(shapes:[VectorShape(fillHex:"#11224400",commands:Shapes.rect(r))])
    return Layer(name:"panel",kind:.vector,art:art,pivot:r.center,bounds:art.bounds)
}
func ramp(_ color:String, _ offset:Double = 0.5, vertical:Bool = false) -> Gradient {
    Gradient(stops:[GradientStop(offset:0,hex:"#FF0000"),GradientStop(offset:offset,hex:color),
                    GradientStop(offset:1,hex:"#0000FF")],start:.zero,end:vertical ? Vec2(0,1) : Vec2(1,0))
}
var doc = Project(name:"色标与共享样式")
doc.canvasWidth = 256; doc.canvasHeight = 128; doc.duration = 1.25; doc.fps = 24
doc.transparentBackground = true
doc.layers = [panel(0),panel(128)]
let a = doc.layers[0].id, b = doc.layers[1].id, style = "霞光"
let old = try JSONEncoder().encode(doc)
precondition(!String(decoding:old,as:UTF8.self).contains("paintStyle"))
let restoredOld = try ProjectFile.decode(old)
precondition(restoredOld == doc)
try doc.setPaintStyle(layerID:a,shape:0,name:" 霞光 ",gradient:ramp("#00FF00"))
precondition(!doc.layers[0].samplesVectorGeometry && doc.paintStyles.map(\.name) == [style])
reject { try doc.setPaintStyle(layerID:b,shape:0,name:style,gradient:ramp("#EE0000")) }
try doc.linkPaintStyle(layerID:b,shape:0,name:style)
let still = doc
try doc.setPaintStyle(layerID:b,shape:0,name:style,gradient:ramp("#F0F0F0"),time:1)
try doc.setPaintStyle(layerID:b,shape:0,name:style,gradient:ramp("#FFFFFF"),time:1)
precondition(doc.paintUseCount(style) == 2 && doc.paintStyles[0].keys.count == 2)
precondition(doc.paintStyles[0].sample(at:0.5).stops?[1].hex == "#80FF80")
let url = out.appendingPathComponent("LinkedGradient.animuse-pack")
try ProjectPack.save(doc,audioURL:nil,to:url)
let reloaded = try ProjectPack.load(Data(contentsOf:url)).0
precondition(reloaded == doc)
var history = History()
history.record(current:still,time:0,label:"色标帧")
let prior = history.undo(current:doc,time:1)!.0
precondition(prior == still && history.redo(current:prior,time:0)!.0 == doc)
for layer in doc.layers {
    precondition(AnimatedLayerIndex(doc).authored.contains(layer.id))
    let ghosts = TraceSettings(mode:.selectedKeys).samples(in:doc,at:0.5,count:2,layerID:layer.id)
    precondition(ghosts.map(\.time).sorted() == [0,1])
    for f in 0...24 {
        let t = Double(f) / 24
        let input = RenderInputs.pointFrame(layer:layer,pose:Pose(project:doc,time:t))
        let sampled = input?.art?.shapes.first?.gradient
        precondition(sampled == doc.paintStyles[0].sample(at:t) && input?.bounds == layer.bounds)
        precondition(sampled?.stops?[1].hex == HexColor.format(r:t,g:1,b:t))
    }
}
try emit(doc,"linked")
let original = doc
try doc.detachPaintStyle(layerID:b,shape:0)
try doc.setPaintStyle(layerID:a,shape:0,name:style,gradient:ramp("#FF00FF",0.25,vertical:true),time:1)
precondition(doc.paintUseCount(style) == 1 && doc.layers[1].hasPaintKeys)
precondition(doc.layer(b)?.vectorArt(at:1)?.shapes.first?.gradient == ramp("#FFFFFF"))
try emit(doc,"detached")
try doc.removePaintKey(layerID:a,shape:0,time:1)
try doc.removePaintKey(layerID:a,shape:0,time:0)
precondition(!doc.layers[0].hasPaintKeys)
try doc.clearPaintStyle(layerID:a,shape:0)
precondition(doc.layers[0] == restoredOld.layers[0])
print("PASS linked edit across two layers, detach without baking, undo/redo, .animuse-pack, frame replacement/deletion, 50 native render inputs, trace + animated selection")

doc = original
let invalid = [ramp("FFCC00"),ramp("#000000",-1),ramp("#0000GG"),ramp("#000000",.nan),
               Gradient(stops:[],start:.zero,end:Vec2(1,0)),Gradient.sky,
               Gradient(stops:ramp("#000000").stops!,start:.zero,end:.zero),
               Gradient(stops:ramp("#000000").stops!,start:.zero,end:Vec2(1,0),radial:true,radius:0.2),
               Gradient(stops:[GradientStop(offset:0,hex:"#000000"),GradientStop(offset:1,hex:"#FFFFFF")],start:.zero,end:Vec2(1,0))]
for g in invalid { reject { try doc.setPaintStyle(layerID:a,shape:0,name:style,gradient:g,time:0.5) } }
for t in [-1,Double.infinity,Double.nan,8] { reject { try doc.setPaintStyle(layerID:a,shape:0,name:style,gradient:ramp("#903344"),time:t) } }
reject { try doc.setPaintStyle(layerID:a,shape:0,name:" ",gradient:ramp("#903344")) }
reject { try doc.linkPaintStyle(layerID:a,shape:1,name:style) }
reject { try doc.linkPaintStyle(layerID:UUID(),shape:0,name:style) }
reject { try doc.removePaintKey(layerID:a,shape:0,time:0.2) }
precondition(doc == original)
var bad = doc
bad.layers[1].art!.shapes[0].paintStyle!.keys[1].time = 0.6
reject { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
bad.layers[1].art!.shapes[0].paintStyle!.keys[1].time = 0
reject { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
var ref = LinkedScene(sourceID:"foreign",sourceName:"foreign")
ref.layers[UUID()] = b
doc.linkedScenes = [ref]
let locked = doc.layers[1]
reject { try doc.clearPaintStyle(layerID:b,shape:0) }
try doc.setPaintStyle(layerID:a,shape:0,name:style,gradient:ramp("#EE0000"),time:1)
precondition(doc.layers[1] == locked)
try ProjectFile.validate(doc)
print("PASS invalid input and inconsistent import rejection, atomic failure, reference isolation")

func radial(_ t: Double) -> Gradient {
    let center = Vec2(0.5,0.5)
    return Gradient(stops:[GradientStop(offset:0,hex:"#FF4000"),GradientStop(offset:0.5,hex:"#00D060"),
                           GradientStop(offset:1,hex:"#00000000")],start:center,
                    end:Vec2(0.5+0.125*t,0.5),radial:true,radius:0.25+0.25*t)
}
var disk = restoredOld
disk.layers = [disk.layers[0]]
try disk.setPaintStyle(layerID:a,shape:0,name:"灯",gradient:radial(0))
try disk.setPaintStyle(layerID:a,shape:0,name:"灯",gradient:radial(1),time:1)
try emit(disk,"radial")
var matte = disk
var white = panel(0)
white.art?.shapes[0].fillHex = "#FFFFFF"
white.order = 1; white.maskLayerID = a
matte.layers[0].visible = false
matte.layers.append(white)
try emit(matte,"matte")
var stroke = original
stroke.layers = [original.layers[0]]
try stroke.layers[0].setInkStop(shape:0,command:0,width:4,hex:"#111111")
try stroke.layers[0].capturePointKey(at:0)
try stroke.layers[0].keyPoint(PointRef(shape:0,command:0,role:.anchor),to:Vec2(22,16),at:1)
let after = stroke.layers[0].vectorArt(at:0.5)!
precondition(after.shapes[0].gradient?.stops?[1].hex == "#80FF80")
try emit(stroke,"ink")
stroke.layers[0].bakePointShape(at:0.5)
try ProjectFile.validate(stroke)
precondition(stroke.layers[0].hasPaintKeys && !stroke.layers[0].hasPointKeys)
print("PASS focal radial and animated alpha mask, ink + point coexistence and geometry-only bake; production HTML and SVG delivered")

try StyleLibraryFixture.run(out)
