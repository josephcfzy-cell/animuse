import Foundation

private var checked = 0
func verify(_ condition: Bool,_ label: String) {
    precondition(condition,label)
    checked += 1
}
func rejects(_ label:String,_ body:() throws -> Void) {
    do { try body(); verify(false,label) } catch { checked += 1 }
}
func guide(_ commands:[PathCommand]) -> VectorArt {
    VectorArt(shapes:[VectorShape(fillHex:"#00000000",strokeHex:"#888888",strokeWidth:1,commands:commands)])
}
func drawing(_ name:String,_ order:Int,_ art:VectorArt) -> Layer {
    Layer(name:name,kind:.vector,order:order,visible:false,art:art,pivot:art.bounds.center,bounds:art.bounds)
}
func point(_ p:Project,_ frame:Int) -> [Vec2] {
    let pose = Pose(project:p,time:p.frameClock.seconds(frame))
    var out = [Int:Vec2]()
    for l in p.layers where l.particle?.curve != nil {
        let slots = l.particle!.curve!.slots
        let a = pose.particleTransforms[l.id]!
        verify(slots.count == a.count,"stable per-source count")
        for (i,j) in slots.enumerated() {
            let pos = (pose.layerTransform[l.id]! * a[i].transform).apply(l.pivot)
            verify(out[j] == nil,"one picture per ordinal")
            out[j] = pos
        }
    }
    return out.keys.sorted().map { out[$0]! }
}

let url = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
var p = Project(name:"Curve")
p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 1
let commands: [PathCommand] = [.move(Vec2(40,78)),.quad(control:Vec2(160,22),to:Vec2(280,78))]
let arc = guide(commands)
var rail = drawing("轨迹",1,arc)
try rail.keyVectorArt(arc,at:0,easing:.linear)
try rail.keyVectorArt(arc.transformed(by:.translation(Vec2(0,48))),at:1,easing:.linear)
func chip(_ colour:String) -> VectorArt {
    VectorArt(shapes:[VectorShape(fillHex:colour,strokeHex:nil,commands:Shapes.rect(Rect(center:Vec2(17,11),size:Vec2(12,10))))])
}
var red = drawing("花",2,chip("#FF0011"))
var blue = drawing("叶",3,chip("#0033FF"))
for i in [0,1] {
    red.anim.y.setKey(time:Double(i),value:Double(i*24),easing:.linear)
    blue.anim.y.setKey(time:Double(i),value:Double(i*24),easing:.linear)
    red.anim.opacity.setKey(time:Double(i),value:1-Double(i)*0.4,easing:.linear)
}
p.layers = [blue,rail,red] // storage order is deliberately not painter order
let base = p
let spec = CurveParticles.Recipe(total:5,ordered:true,shift:2,interval:3,tangent:false)
let bank = try CurveParticles.create(guide:rail.id,artwork:[blue.id,red.id],recipe:spec,in:&p)
verify(bank == "轨迹·粒子" && p.layers.prefix(3).elementsEqual(base.layers),"non-destructive independent source bank")
verify(p.layers[5].particle?.curve?.slots == [0,2,4] && p.layers[6].particle?.curve?.slots == [1,3],"document layer order")
verify(p.layers[4].pointAnimation?.keys.first?.id != rail.pointAnimation?.keys.first?.id &&
       p.layers[5].anim.y.keys.first?.id != red.anim.y.keys.first?.id,"fresh keys")
let group = p.layers[3].id
let pack = url.appendingPathComponent("particles.animuse-pack")
try ProjectPack.save(p,audioURL:nil,to:pack)
let restored = try ProjectPack.load(Data(contentsOf:pack)).0
verify(restored == p,"archive reopens without flattening")
for n in (0..<24).reversed() {
    let q = point(restored,n), k = n - n%3
    verify(q.count == 5,"total count")
    for j in [0,2,4] {
        let expected = Vec2(40+60*Double(j),(j == 2 ? 50.0 : 78.0)+Double(2*k+max(0,k-2*j)))
        verify(q[j].distance(to:expected) < 0.01,"arc midpoint, source clock and guide clock")
    }
    verify(q == point(p,k),"cadence and random seek")
    let svg = try StandaloneSVG.encode(restored,time:restored.frameClock.seconds(n))
    let txt = String(decoding:svg,as:UTF8.self)
    verify(txt.components(separatedBy:"<use ").count == 6,"vector copies use source artwork")
    try svg.write(to:url.appendingPathComponent(String(format:"%03d.svg",n)))
}
let html = HTMExport.encode(project:restored,audio:nil,options:.init(everySourceFrame:true))
verify(html.contains("\"pi\":3") && html.contains("\"pi\":2") && html.contains("\"po\":["),"matrix and alpha tracks in HTML")
try Data(html.utf8).write(to:url.appendingPathComponent("particles.html"))

var after = restored
after.layers[4].anim.x.setKey(time:0,value:13)
after.layers[3].anim.y.setKey(time:0,value:5)
verify(point(after,0)[0].distance(to:Vec2(53,83)) < 0.01,"live guide edit; group applied once")
try after.setFrameRate(numerator:30_000,denominator:1001)
verify(point(after,14) == point(after,12) && point(after,15) != point(after,14),"rational clock and holds")
var change = CurveParticles.Recipe(total:12,ordered:false,shift:-1,interval:5,tangent:true)
change.velocity = Vec2(0,20); change.gravity = Vec2(0,45); change.spin = 30; change.lifetime = 10
try CurveParticles.update(group:group,recipe:change,in:&after)
let a = point(after,0), b = point(after,9), c = point(after,10)
verify(a.count == 12 && b != a && c[0].distance(to:a[0]+Vec2(0,48*after.frameClock.seconds(10))) < 0.001,"recycling with moving guide")
let mixed = try change.partitions(2)
verify(after.layers[5].particle?.curve?.slots == mixed[0] && after.layers[6].particle?.curve?.slots == mixed[1],"stable seeded slots")
verify(mixed[0] != [0,2,4,6,8,10],"not ordered")
let i = mixed.firstIndex { $0.contains(0) }!
let before = Pose(project:after,time:0).particleTransforms[after.layers[i+5].id]![0]
verify(before.transform.b < -0.3,"follows the real tangent")
let changed = try ProjectFile.decode(JSONEncoder().encode(after))
verify(changed == after && point(changed,10) == c,"recipe persists")
var loop = base
loop.layers[1].pointAnimation = nil
loop.layers[1].art = guide(Shapes.rect(Rect(minX:10,minY:10,maxX:110,maxY:110)))
var square = spec; square.total = 4; square.shift = 0
try CurveParticles.create(guide:rail.id,artwork:[red.id],recipe:square,in:&loop)
verify(Set(point(loop,0)).count == 4,"no double instance at closed seam")
var folded = p
folded.layers[4].anim.scaleX.setKey(time:0,value:0)
folded.layers[4].anim.scaleY.setKey(time:0,value:0)
verify(Pose(project:folded,time:0).particleTransforms[folded.layers[5].id]?.map(\.opacity) == [0,0,0],"collapsed guide keeps blank slots")
let saved = after
change.interval = 0
rejects("invalid timing") { try CurveParticles.update(group:group,recipe:change,in:&after) }
rejects("duplicate sources") { try CurveParticles.create(guide:rail.id,artwork:[red.id,red.id],recipe:spec,in:&after) }
rejects("filled source") { try CurveParticles.create(guide:red.id,artwork:[blue.id],recipe:spec,in:&after) }
verify(after == saved,"no partial writes")
after.layers[5].particle?.curve?.slots = [0,0]
rejects("forged slots") { try ProjectFile.validate(after) }
let legacy = ParticleSettings.named("snow",canvas:Vec2(320,180))
let old = try JSONEncoder().encode(legacy)
let roundTrip = try JSONDecoder().decode(ParticleSettings.self,from:old)
verify(legacy == roundTrip && !String(decoding:old,as:UTF8.self).contains("curve"),"legacy schema unchanged")
print("Curve particles: \(checked) checks passed; 24 SVG frames and HTML.")
