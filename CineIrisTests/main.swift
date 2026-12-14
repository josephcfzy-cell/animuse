import Foundation

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
var checks = 0
func check(_ pass: Bool, _ reason: String) {
    checks += 1
    precondition(pass,reason)
}
func emit(_ p: Project, _ title:String, frames:[Int] = [0,12,24]) throws {
    let url = output.appendingPathComponent(title+".animuse-pack")
    try ProjectPack.save(p,audioURL:nil,to:url)
    let reopened = try ProjectPack.load(Data(contentsOf:url)).0
    check(reopened == p,"project pack differs")
    let html = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:24))
    check(!html.isEmpty,"HTML missing")
    try html.write(to:output.appendingPathComponent(title+".html"),atomically:true,encoding:.utf8)
    if !p.isPerspectiveCamera {
        for frame in frames {
            let svg = try StandaloneSVG.encode(reopened,time:Double(frame)/24)
            try svg.write(to:output.appendingPathComponent("\(title)-\(frame).svg"))
        }
    }
}
func rect(_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ ink:String) -> VectorShape {
    VectorShape(fillHex:ink,commands:Shapes.rect(Rect(center:Vec2(x,y),size:Vec2(w,h))))
}
func layer(_ name:String,_ distance:Double,_ shapes:[VectorShape],order:Int=0) -> Layer {
    let art = VectorArt(shapes:shapes)
    var l = Layer(name:name,kind:.vector,order:order,art:art,bounds:art.bounds)
    l.planeDistance = distance
    return l
}

var p = Project(name:"Aperture bench")
p.canvasWidth = 384; p.canvasHeight = 216; p.fps = 24; p.duration = 1.25; p.transparentBackground = true
p.layers = [
    layer("Near",2,[rect(96,108,16,16,"#FF0000")]),
    layer("Far",20,[rect(288,108,16,16,"#00FFFF")],order:1)
]
p.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0)
p.camera.multiplane?.focus.setKey(time:0,value:2,easing:.linear)
p.camera.multiplane?.focus.setKey(time:1,value:20,easing:.linear)
let original = p
func reject(_ edit: PhotographicDepthEdit.Edit) {
    let before=p
    do { try PhotographicDepthEdit.apply(edit,in:&p); fatalError("invalid input accepted") }
    catch { check(before == p,"changed on rejection") }
}
reject(.iris(blades:5,angle:0,squeeze:1))
reject(.gaussian)
let calibration = PhotographicDepthEdit.Edit.lens(focalMM:150,fNumber:2,sensorMM:36)
try PhotographicDepthEdit.apply(calibration,in:&p)
let gaussian = p
try emit(p,"Gaussian")
for n in [-1,1,2,12,Int.max] { reject(.iris(blades:n,angle:0,squeeze:1)) }
for a in [Double.nan,Double.infinity,181,-181] { reject(.iris(blades:6,angle:a,squeeze:1)) }
for x in [Double.nan,Double.infinity,0.49,2.01] { reject(.iris(blades:6,angle:0,squeeze:x)) }
for blades in [0]+Array(3...11) {
    for squeeze in [0.5,1,1.3,2] {
        for angle in stride(from:-180.0,through:180.0,by:15.0) {
            try PhotographicDepthEdit.apply(.iris(blades:blades,angle:angle,squeeze:squeeze),in:&p)
            let pupil = p.camera.multiplane!.photoDefocus!.iris!.footprint()
            check((20...44).contains(pupil.taps.count),"sample count")
            let centroid = pupil.taps.reduce(Vec2.zero,+)
            check(abs(centroid.x)<1e-10 && abs(centroid.y)<1e-10,"sampling moved centroid")
            check(pupil.support < 2 && pupil.support > 0.5,"unbounded pad")
            let t = angle * Double.pi / 180
            let variance = blades == 0 ? 0.25 : (2+cos(2*Double.pi/Double(blades)))/12
            let expected = variance
            var xx=0.0, yy=0.0
            for tap in pupil.taps {
                let x = cos(t)*tap.x+sin(t)*tap.y, y = -sin(t)*tap.x+cos(t)*tap.y
                xx += x*x; yy += y*y
            }
            let soft = pupil.prefilter*pupil.prefilter
            let count = Double(pupil.taps.count)
            check(abs((xx/count+soft)/squeeze-expected)<0.05,"horizontal second moment")
            check(abs((yy/count+soft)*squeeze-expected)<0.05,"vertical second moment")
            if squeeze == 1 {
                check(abs(xx/count+soft-expected)<1e-8 && abs(yy/count+soft-expected)<1e-8,"independent aperture integral")
            }
        }
    }
}
var broken=p
broken.camera.multiplane?.photoDefocus?.iris?.blades = 400
do {
    _ = try ProjectFile.decode(JSONEncoder().encode(broken))
    fatalError("invalid pupil survived project load")
} catch { check(true,"invalid document refused") }
for (name, blades, angle, ratio) in [("Disc",0,0.0,1.0),("Wide",0,0.0,2.0),("Upright",0,90.0,2.0),("Diagonal",6,45.0,2.0),("Triangle",3,0.0,1.0),("TriangleFlip",3,180.0,1.0)] {
    try PhotographicDepthEdit.apply(.iris(blades:blades,angle:angle,squeeze:ratio),in:&p)
    let before=p
    try PhotographicDepthEdit.apply(calibration,in:&p)
    check(p == before,"lens recalibration changed iris")
    try emit(p,name)
}
try PhotographicDepthEdit.apply(.gaussian,in:&p)
check(p == gaussian,"clearing shape did not restore calibrated Gaussian")
try PhotographicDepthEdit.apply(.legacy,in:&p)
check(p == original,"clearing lens changed timeline")
p=gaussian
try PhotographicDepthEdit.apply(.iris(blades:0,angle:0,squeeze:2),in:&p)
p.layers = [layer("Far",20,[rect(192,108,32,32,"#FFFFFF")])]
p.camera.multiplane?.camera3D = Camera3D()
try emit(p,"Projective")
p=gaussian
p.camera.multiplane?.focus = Track(defaultValue:2)
try PhotographicDepthEdit.apply(.iris(blades:6,angle:0,squeeze:1),in:&p)
let noStops=p
reject(.apertureKey(time:0,fNumber:0.1,ease:.linear))
reject(.apertureKey(time:-1,fNumber:5,ease:.linear))
reject(.apertureKey(time:0,fNumber:2,ease:.bezier))
try PhotographicDepthEdit.apply(.apertureKey(time:0,fNumber:2,ease:.linear),in:&p)
try PhotographicDepthEdit.apply(.apertureKey(time:1,fNumber:8,ease:.linear),in:&p)
check(p.camera.multiplane!.photoDefocus!.fNumber(at:0.5)==5,"live aperture not interpolated")
try emit(p,"AperturePull")
reject(.removeApertureKey(time:0.999))
try PhotographicDepthEdit.apply(.removeApertureKey(time:0),in:&p)
try PhotographicDepthEdit.apply(.removeApertureKey(time:1),in:&p)
check(p==noStops,"removing aperture keys failed to restore calibration")
p.fps=120
for i in 0..<120 {
    let value=Double(i%10)+2
    try PhotographicDepthEdit.apply(.apertureKey(time:Double(i)/120,fNumber:value,ease:.linear),in:&p)
    check(p.camera.multiplane!.photoDefocus!.irisStops!.keys.count==i+1,"adjacent 120 fps key lost")
}
try emit(try harbour(),"Lantern-Tide",frames:[0,24,48])
print("PASS finite iris: \(checks) geometry, persistence, invalid-input and renderer checks")
