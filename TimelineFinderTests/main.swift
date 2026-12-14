import Foundation

let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
var p = Project(name:"晨光")
p.canvasWidth = 192; p.canvasHeight = 96; p.duration = 2; p.fps = 24
var eye = Layer(name:"眼神",kind:.switchLayer,order:1)
func art(_ name:String,_ value:String,_ order:Int) -> Layer {
    let ink = VectorArt(shapes:[VectorShape(fillHex:value,commands:Shapes.circle(center:Vec2(48,48),r:23))])
    return Layer(name:name,kind:.vector,parentID:eye.id,order:order,art:ink,bounds:ink.bounds)
}
let open = art("睁眼","#FF0000",1), close = art("闭眼","#00FF00",2)
eye.childIDs = [open.id,close.id]
eye.anim.switchIndex.keys = [.init(time:0,value:1),.init(time:0.5,value:0),.init(time:1.5,value:1)]
p.layers = [eye,open,close]
p.bones = [Bone(name:"左翼"),Bone(name:"右翼")]
for i in p.bones.indices {
    p.bones[i].anim.rotation.keys = [.init(time:0,value:4),.init(time:1.205,value:8),.init(time:1.206,value:10)]
}
p.bones[1].anim.rotation.muted = true
p.bones[0].anim.rotation.keys[1].editorialLabel = .blue
p.markers = [.init(time:1.5,name:"末次闭眼"), .init(time:0.5,name:"抬头")]
p.camera.zoom.keys = [Keyframe(time:0,value:1)]
typealias F = TimelineFinder
func find(_ p: Project, _ family:F.Family = .all, _ text:String = "") -> F.Result {
    F.search(in:p,query:.init(family:family,text:text))
}
let initial = p
let a = find(p,.exposure,"眼神")
precondition(a.rows.count == 1 && a.rows[0].events.map(\.start) == [0,0.5,1.5])
precondition(find(p,.exposure,"眼神 睁眼").rows[0].events == [.init(0.5,"睁眼",end:1.5)])
precondition(find(p,.bone,"左翼 旋转 blue").rows[0].events.map(\.start) == [1.205])
precondition(find(p,.bone,"rotation 静音").rows.count == 1)
precondition(find(p,.bone,"左翼").rows[0].nearest(1.2052) == 2)
precondition(find(p,.bone,"左翼").rows[0].nearest(1.2058) == 3)
precondition(find(p,.bone,"左翼").rows[0].event(3)?.start == 1.206)
precondition(find(p,.marker).rows[0].event(1)?.start == 0.5)
precondition(find(p,.marker,"闭眼").rows[0].event(1)?.start == 1.5)
precondition(find(p,.camera).rows.count == 1)
precondition(find(p,.layer,"不存在").rows.isEmpty)
precondition(a.row(0) == nil && a.row(2) == nil && a.row(1)?.event(0) == nil)
precondition(a.summary(2,project:p) == nil && p == initial)
var x = p
let src = AudioTrack(fileName:"do-not-send.wav",displayName:"/never/read.wav",duration:2)
var clip = AudioArrangement.Clip(source:src,start:0.125,muted:true,trimIn:0.25,length:1)
clip.stretchedSamples = 72000
clip.automation = .init(gain:[.init(sample:0,value:0,curve:.linear),.init(sample:24000,value:1,curve:.smooth),.init(sample:60000,value:0,curve:.hold)])
x.audioArrangement = AudioArrangement(clips:[clip])
var paired = Layer(name:"屋檐雨",kind:.group)
paired.stageLane = .audio(clip:clip.id); x.layers.append(paired)
var note = Layer(name:"打板",kind:.group)
note.stageLane = .note(span:.init(start:0.5,end:0.75),text:"SECRET"); x.layers.append(note)
x.voiceCues = [.init(voice:.mimo,at:0.5,text:"TRANSCRIPT")]
x.layers[1].timelineBlock = .init(start:0.1,gates:[.init(time:0.25,shown:false)])
let audio = find(x,.audio,"雨 静音")
precondition(audio.rows.count == 2 && audio.row(1)?.event(1)?.end == 1.625)
precondition(audio.row(2)?.events == [.init(0.5,"平滑")])
precondition(find(x,.audio,"mimo").row(1)?.event(1)?.start == 0.5)
precondition(find(x,.note).row(1)?.event(1)?.end == 0.75)
precondition(find(x,.block,"隐藏").row(1)?.event(1)?.start == 0.25)
for term in ["SECRET","TRANSCRIPT","read.wav","do-not-send"] { precondition(find(x,.all,term).rows.isEmpty) }
for _ in 0..<21 {
    var l = Layer(name:"重复名",kind:.group)
    l.anim.x.keys = [.init(time:0.25,value:5)]
    x.layers.append(l)
}
let many = find(x,.layer,"重复名")
precondition(many.pages == 3 && many.indices(3) == 16..<21 && many.indices(4).isEmpty)
precondition(Set(many.rows.map(\.id)).count == 21 && many.row(21)?.id == TimelineChannel.layer(x.layers.last!.id,.x).id)
var rational = p
try rational.setFrameRate(numerator:24000,denominator:1001)
rational.bones[0].anim.x.keys = [.init(time:rational.frameClock.seconds(23),value:2)]
precondition(find(rational,.bone,"左翼 X").row(1)?.event(1)?.position(in:rational) == "23 帧")
print("PASS T02 EDIT: precise timeline search, exposure holds, stretched audio, trimmed automation, notes, gates, markers, mute/label filters, duplicate names and fractional frames.")
let pack = root.appendingPathComponent("Finder.animuse-pack")
try ProjectPack.save(p,audioURL:nil,to:pack)
let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
precondition(p == reopened && find(reopened).rows == find(initial).rows)
let result = find(reopened,.exposure)
let changes = result.rows[0].events.map { Int(($0.start*24).rounded()) }
precondition(changes == [0,12,36])
try JSONEncoder().encode(changes).write(to:root.appendingPathComponent("events.json"))
try find(reopened).summary(1,project:reopened)!.write(to:root.appendingPathComponent("tracks.txt"),atomically:true,encoding:.utf8)
for (label,source) in [("initial",initial),("reopened",reopened)] {
    let page = HTMExport.encode(project:source,audio:nil,options:.init(fps:24,everySourceFrame:true))
    try page.write(to:root.appendingPathComponent(label+".html"),atomically:true,encoding:.utf8)
}
print("PASS T02 REOPEN: editable pack reload preserves track identities, event times and query output. No transient query serialized.")

var overlap = p
overlap.markers = [.init(time:0.75,name:"音乐点"),.init(time:0.75,name:"镜头切换")]
let together = find(overlap,.marker).rows[0]
precondition(together.nearest(0.75,keeping:2) == 2 && together.nearest(0.75) == 1)
overlap.bones[0].parentCuts = [.init(time:0.75,parentID:nil)]
overlap.layers[1].art!.shapes[0].paintOrderTrack = Track(isDiscrete:true,keys:[.init(time:0.25,value:2)])
overlap.layers[1].art!.shapes[0].liquidRadiusTrack = Track(keys:[.init(time:0.5,value:12)])
var ink = InkProfile()
ink.keys = [.init(time:0.25,start:0,end:1,widthScale:1)]
ink.stops = [.init(command:0,width:1,hex:"#FF0000",time:0.75)]
overlap.layers[1].art!.shapes[0].ink = ink
precondition(find(overlap,.paint).rows.count == 4)
precondition(find(overlap,.bone,"父级 释放").rows.count == 1)
precondition(Set(F.Family.allCases.map(\.id)).count == F.Family.allCases.count)
precondition(Set(StudioViewport.modes).count == StudioViewport.modes.count)
func decoded(_ text:String) -> StudioViewport.Request? {
    StudioViewport.command(text).flatMap(StudioViewport.decode)
}
for family in F.Family.allCases {
    let t = family.rawValue
    precondition(decoded("检索轨道 \(t) 第1页") == .tracks(.init(family:family),page:1,inspect:true))
    precondition(decoded("筛选轨道 \(t) 风声 第2页") == .tracks(.init(family:family,text:"风声"),page:2,inspect:false))
    precondition(decoded("定位轨道 \(t) 第1轨 第3处") == .locate(.init(family:family),row:1,event:3))
}
precondition(decoded("检索轨道 全部") == .tracks(.init(),page:1,inspect:true))
precondition(decoded("定位轨道 图层 晨星 X 第1轨 第2处") == .locate(.init(family:.layer,text:"晨星 X"),row:1,event:2))
precondition(decoded("关闭轨道筛选") == .closeTracks)
for invalid in ["检索轨道 全部 第0页","定位轨道 图层 晨星 第0轨 第2处","筛选轨道 未知","定位轨道 相机 第1轨 第1.5处","检索轨道 全部 \u{202E}"] {
    precondition(decoded(invalid) == nil,invalid)
}
var tampered = StudioViewport.command("检索轨道 全部")!
tampered.moveX = 1
precondition(StudioViewport.decode(tampered) == nil)
print("PASS T02 CONTROLS: \(F.Family.allCases.count) distinct families; all parser/decoder pairs; disjoint control modes; concurrent markers and authored paint channels.")
