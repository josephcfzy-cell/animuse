import Foundation

func check(_ ok: Bool,_ text: String) {
    guard ok else { fatalError(text) }
    print("PASS",text)
}
let folder = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
var p = Project(name:"Pin and polylines")
p.canvasWidth = 300; p.canvasHeight = 180
p.duration = 2; p.fps = 24; p.transparentBackground = true
let local = Shapes.circle(center:Vec2(72,80),r:17)
let far = Shapes.circle(center:Vec2(240,78),r:18)
let art = VectorArt(shapes:[VectorShape(fillHex:"#52DCBE",commands:local),VectorShape(fillHex:"#B180EF",commands:far)])
let l = Layer(name:"Two independent accents",kind:.vector,art:art,bounds:art.bounds)
p.layers = [l]
let ref = p
do {
    _ = try LocalRigTools.apply(.pin(layer:l.id,name:"Invisible",center:Vec2(163,77),radius:16),in:&p)
    fatalError("subgrid pin on empty geometry")
} catch { check(p == ref,"a non-influential pin fails atomically") }
let pair = try LocalRigTools.apply(.pin(layer:l.id,name:"Near accent",center:Vec2(72,80),radius:82),in:&p)
let pin = pair[0], anchor = pair[1]
check(p.layer(l.id)?.boundBoneIDs == pair && p.bone(pin)?.length == 0 && p.bone(anchor)?.length == 0,"genuine point bone plus identity base")
check(p.layer(l.id)?.art == art && p.layer(l.id)?.samplesVectorGeometry == true,"editable master retained; real posed vector is evaluated")
let original = VectorPointPose(layer:p.layer(l.id)!,pose:Pose(project:p,time:0))!
let move = try LocalRigTools.apply(.movePin(id:pin,time:1,position:Vec2(72,119)),in:&p)
check(move == [pin] && p.bone(pin)?.anim.y.value(at:1) == 39,"exact position key on pin")
let moved = VectorPointPose(layer:p.layer(l.id)!,pose:Pose(project:p,time:1))!
check(moved.posed.shapes[0] != original.posed.shapes[0],"near Béziers follow pin")
check(moved.posed.shapes[1] == original.posed.shapes[1],"distant shape is byte-identical")
let outline = [Vec2(15,18),Vec2(40,21),Vec2(53,35),Vec2(67,9),Vec2(93,18)]
let chain = try LocalRigTools.apply(.chain(name:"Live chain",points:outline),in:&p)
let rest = Pose(project:p,time:0)
for (i,id) in chain.enumerated() {
    let b = p.bone(id)!
    check(rest.restHead(b).distance(to:outline[i]) < 1e-8 && rest.restTail(b).distance(to:outline[i+1]) < 1e-8,"segment \(i+1) agrees with authored polyline")
}
let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
check(reopened == p,"reopening preserves position keys, compact weights and bone connections")
let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
try encoder.encode(p).write(to:folder.appendingPathComponent("Local-Pin.animuse"))
try HTMExport.encode(project:p,audio:nil).write(to:folder.appendingPathComponent("Local-Pin.html"), atomically:true, encoding:.utf8)

var multiple = p
let added = try LocalRigTools.apply(.pin(layer:l.id,name:"Far accent",center:Vec2(240,78),radius:80),in:&multiple)
check(added.count == 1 && multiple.layer(l.id)?.boundBoneIDs == [pin,added[0],anchor],"second pin shares one stable anchor")
let second = added[0]
try LocalRigTools.apply(.movePin(id:second,time:1,position:Vec2(240,43)),in:&multiple)
let posedBoth = VectorPointPose(layer:multiple.layer(l.id)!,pose:Pose(project:multiple,time:1))!
check(posedBoth.posed.shapes[0] == moved.posed.shapes[0] && posedBoth.posed.shapes[1] != moved.posed.shapes[1],"two independent distant pins move as authored")
try LocalRigTools.apply(.resizePin(layer:l.id,id:second,radius:108),in:&multiple)
check(LocalRigTools.radius(of:multiple.bone(second)!) == 108 && multiple.bone(second)?.anim.y.value(at:1) == -35,"resizing recomputes weights without destroying pin key")
let extra = try LocalRigTools.apply(.pin(layer:l.id,name:"Rim",center:Vec2(55,80),radius:132),in:&multiple)
check(extra.count == 1 && multiple.layer(l.id)?.weightOverrides?.values.allSatisfy {
    abs($0.values.reduce(0,+)-1) < 1e-10 && $0.count == 4 && $0.values.allSatisfy { (0...1).contains($0) }
} == true,"overlap normalized across three pins and neutral base")
let withAll = multiple
do {
    _ = try LocalRigTools.apply(.pin(layer:l.id,name:"Too many",center:Vec2(72,80),radius:40),in:&multiple)
    fatalError("too many pins")
} catch { check(multiple == withAll,"capacity reject has no partial write") }
multiple.removeBone(extra[0])
check(multiple.layer(l.id)?.boundBoneIDs == [pin,second,anchor],"deleting one controller preserves the remaining pins")
let preHide = Pose(project:multiple,time:1)
try RigVisibility.apply(bones:[pin,chain[0]],hidden:true,in:&multiple)
let afterHide = Pose(project:multiple,time:1)
check(preHide.boneWorld == afterHide.boneWorld && preHide.layerTransform == afterHide.layerTransform,"visibility does not change bone pose or picture")
check(afterHide.hitBone(at:afterHide.boneHead(multiple.bone(pin)!),tolerance:2)?.id != pin,"hidden controller is not picked on canvas")
let actualBranch = try RigVisibility.branch(chain[0],in:multiple)
check(actualBranch == chain,"whole branch selection is exact")
do {
    var labelled = multiple
    let n = try RigVisibility.annotate(bones:actualBranch,label:"右手",color:"#ee45cc",in:&labelled)
    let roundTrip = try ProjectFile.decode(JSONEncoder().encode(labelled))
    check(roundTrip == labelled && n == actualBranch.count &&
          actualBranch.allSatisfy { roundTrip.bone($0)?.colorHex == "#EE45CC" && roundTrip.bone($0)?.controlLabel == "右手" },
          "R07 exact branch label and RGB persist")
    let revised = Pose(project:roundTrip,time:1)
    check(revised.layerTransform == afterHide.layerTransform && revised.boneWorld == afterHide.boneWorld &&
          roundTrip.bones.map(\.name) == multiple.bones.map(\.name) &&
          roundTrip.bones.map(\.tags) == multiple.bones.map(\.tags),"R07 rig identity, visibility and pose preserved")
    for (ids,title,hex) in [([pin,anchor],"OK","#123ABC"),([pin,pin],"OK","#123ABC"),
                             ([pin],"line\nbreak","#123ABC"),([pin],"OK","#ffaa"),
                             ([pin],String(repeating:"太",count:41),"#ff0000")] {
        do {
            try RigVisibility.annotate(bones:ids,label:title,color:hex,in:&labelled)
            check(false,"R07 invalid batch accepted")
        } catch { check(labelled == roundTrip,"R07 invalid batch rejected atomically") }
    }
    try RigVisibility.annotate(bones:actualBranch,label:nil,color:"#EE45CC",in:&labelled)
    check(actualBranch.allSatisfy { labelled.bone($0)?.controlLabel == nil && labelled.bone($0)?.colorHex == "#EE45CC" },
          "R07 label-only removal preserves chosen RGB")
    labelled.bones[0].controlLabel = "/malformed"
    do { try ProjectFile.validate(labelled); check(false,"invalid custom label archive accepted") }
    catch ProjectFile.ReadError.invalidControlLabel { check(true,"invalid custom label import rejected") }
}
let linked = try ProjectFile.decode(JSONEncoder().encode(multiple))
check(linked.bone(pin)?.tags.contains(RigVisibility.tag) == true && linked.layer(l.id)?.boundBoneIDs.count == 3,"multiple pins, key and display metadata persist")
try encoder.encode(multiple).write(to:folder.appendingPathComponent("Three-Witnesses.animuse"))
try HTMExport.encode(project:multiple,audio:nil).write(to:folder.appendingPathComponent("Three-Witnesses.html"),atomically:true,encoding:.utf8)
let stroke = [Vec2(10,10),Vec2(15,10),Vec2(30,10),Vec2(31,10),Vec2(32,25),Vec2(30,50)]
let simplified = try LocalRigTools.points(fromStroke:stroke,tolerance:2)
check(simplified == [Vec2(10,10),Vec2(30,10),Vec2(30,50)],"freehand preserves its dominant corner and deduplicates")
var q = Project(name:"Posed rigid attachment")
q.canvasWidth = 300; q.canvasHeight = 180
q.duration = 2; q.fps = 24; q.transparentBackground = true
let badge = VectorArt(shapes:[VectorShape(fillHex:"#E67745",commands:Shapes.circle(center:Vec2(146,92),r:13))])
let badgeLayer = Layer(name:"Badge",kind:.vector,art:badge,bounds:badge.bounds)
var steam = Bone(name:"Arm",head:Vec2(80,80),length:60)
steam.anim.x.setKey(time:0,value:0)
steam.anim.y.setKey(time:0,value:0)
steam.anim.rotation.setKey(time:0,value:0)
steam.anim.x.setKey(time:1,value:35)
steam.anim.y.setKey(time:1,value:20)
steam.anim.rotation.setKey(time:1,value:27)
q.bones = [steam]; q.layers = [badgeLayer]
let q0 = q
let t = 1.0
try RigidBindEdit.apply(.capture(layer:badgeLayer.id,bone:steam.id,time:t),in:&q)
let bind = VectorPointPose(layer:q.layer(badgeLayer.id)!,pose:Pose(project:q,time:t))!
let otherPose = VectorPointPose(layer:q.layer(badgeLayer.id)!,pose:Pose(project:q,time:0))!
let originalPts = PointEditing.points(in:badge).map(\.position)
let boundPts = PointEditing.points(in:bind.posed).map(\.position)
check(zip(originalPts,boundPts).allSatisfy { $0.0.distance(to:$0.1) < 1e-8 } && q.layer(badgeLayer.id)?.art == badge,"current posed bind has no visual jump and keeps original Béziers")
check(otherPose.posed != badge && q.layer(badgeLayer.id)?.bindingMode == .rigid,"another time is animated relative to captured pose")
let decoded = try ProjectFile.decode(JSONEncoder().encode(q))
check(decoded == q,"inverse skin capture survives reopening")
let exported = q
try RigidBindEdit.apply(.clear(layer:badgeLayer.id),in:&q)
check(q == q0,"clear returns exact unbound art")
try encoder.encode(exported).write(to:folder.appendingPathComponent("Offset-Binding.animuse"))
try HTMExport.encode(project:exported,audio:nil).write(to:folder.appendingPathComponent("Offset-Binding.html"),atomically:true,encoding:.utf8)

var flow = Project(name:"Live FK lag")
flow.canvasWidth=300;flow.canvasHeight=180;flow.duration=3;flow.fps=24;flow.transparentBackground=true
var srcRot = Bone(name:"Driver",head:Vec2(40,75),length:52)
srcRot.anim.rotation.setKey(time:0,value:0,easing:.linear)
srcRot.anim.rotation.setKey(time:1,value:80,easing:.linear)
let follower = Bone(name:"Follower",head:Vec2(140,90),length:58)
let ownKey = follower.anim.rotation
let tail = Bone(name:"Echo",head:Vec2(235,85),length:48)
flow.bones=[srcRot,follower,tail]
let chip = VectorArt(shapes:[VectorShape(fillHex:"#67D8BF",commands:Shapes.circle(center:Vec2(174,90),r:11))])
flow.layers=[Layer(name:"Lag witness",kind:.vector,art:chip,bounds:chip.bounds,boundBoneIDs:[follower.id],bindingMode:.rigid)]
try FKFollowEdit.apply(.set(follower:follower.id,source:srcRot.id,frames:6,mix:0.5),in:&flow)
try FKFollowEdit.apply(.set(follower:tail.id,source:follower.id,frames:6,mix:1),in:&flow)
func angle(_ p:Project,_ bone:Bone,_ t:Double)->Double { Pose(project:p,time:t).boneWorldAngle(bone)/Angle.deg2rad }
check(abs(angle(flow,follower,1)-30)<1e-8 && abs(angle(flow,tail,1)-20)<1e-8,"live six-frame FK delay and nested follower sample direct tracks")
let originalFlow = flow
do {
    try FKFollowEdit.apply(.set(follower:srcRot.id,source:tail.id,frames:-3,mix:1),in:&flow)
    fatalError("cycle accepted")
} catch { check(flow == originalFlow,"cycle rejection does not rewrite unrelated keys") }
flow.bones[0].anim.rotation.setKey(time:1,value:120,easing:.linear)
check(abs(angle(flow,follower,1)-45)<1e-8 && flow.bone(follower.id)?.anim.rotation == ownKey,"source timing edits propagate without rebaking follower")
try FKFollowEdit.apply(.set(follower:follower.id,source:srcRot.id,frames:-6,mix:1),in:&flow)
check(abs(angle(flow,follower,0.5)-90)<1e-8,"signed offset supports anticipation")
let future = flow
var candidate = try ProjectFile.decode(JSONEncoder().encode(flow))
check(candidate==flow,"saved realtime FK graph round-trips")
candidate.removeBone(srcRot.id)
check(candidate.bone(follower.id)?.fkFollow == nil && abs(angle(candidate,follower,1))<1e-8,"deleting a driver recovers the follower's authored rotation")
try encoder.encode(future).write(to:folder.appendingPathComponent("Live-FK-Lag.animuse"))
try HTMExport.encode(project:future,audio:nil).write(to:folder.appendingPathComponent("Live-FK-Lag.html"),atomically:true,encoding:.utf8)

try runDelayChecks(folder)

try BitmapRigFixture.exercise(check)
let r06=folder.appendingPathComponent("R06")
try FileManager.default.createDirectory(at:r06,withIntermediateDirectories:true)
let pngScene=BitmapRigFixture.make()
let pngEdit=try BitmapRigFixture.makeEdit(pngScene)
_ = try BitmapRigFixture.save(pngScene,"Before",at:r06)
let reopenedPNG=try BitmapRigFixture.save(pngEdit,"Editor",at:r06)
check(try BitmapRigFixture.same(pngEdit,reopenedPNG),"R06 REOPEN: exact mixed skin across all 18 samples")
print("PASS R06 EDIT: PNG, vector, two offsets, overlapping pins, custom paint retained, active cleanup and malformed refusal")

// Exercise an ordinary, untagged authored-weight vector, not LocalRigTools'
// already-sampled special path. One anchor sees six influences from three
// edited grid vertices; flattening first or retaining the four strongest
// combined weights cannot match the analytic values.
func paintedHTMLCheck() throws {
    var draft = Project(name:"Authored HTML skin")
    draft.canvasWidth = 96; draft.canvasHeight = 72; draft.duration = 1; draft.fps = 24
    draft.bones = (0..<6).map { i in
        let id = UUID(uuidString:String(format:"35000000-1200-4001-8000-%012d",i))!
        var bone = Bone(id:id,name:"Influence \(i)",head:Vec2(20,20),length:8)
        bone.anim.x.keys = [.init(time:0,value:0,easing:.linear),
                            .init(time:1,value:Double(8*i),easing:.linear)]
        return bone
    }
    let commands: [PathCommand] = [.move(Vec2(25,25)),
        .cubic(c1:Vec2(30,30),c2:Vec2(35,35),to:Vec2(40,40)),
        .line(Vec2(20,20)),.close]
    let drawing = VectorArt(shapes:[VectorShape(fillHex:"#3B70E8",commands:commands)])
    let ids = draft.bones.map(\.id), bounds = Rect(minX:0,minY:0,maxX:60,maxY:60)
    var layer = Layer(id:UUID(uuidString:"35000000-1201-4001-8000-000000000000")!,
                      name:"Painted",kind:.vector,art:drawing,bounds:bounds,boundBoneIDs:ids)
    layer.weightOverrides = [5:[ids[0]:0.125,ids[1]:0.875],
                             6:[ids[2]:0.25,ids[3]:0.75],
                             9:[ids[4]:0.5,ids[5]:0.5],
                             10:[ids[0]:1]]
    draft.layers = [layer]
    check(!layer.samplesVectorGeometry && layer.tags.isEmpty,"painted HTML witness uses ordinary vector binding")
    let reopened = try ProjectFile.decode(JSONEncoder().encode(draft))
    check(reopened == draft,"authored HTML skin data survives document reopen")
    let opts = HTMExport.Options(fps:24,everySourceFrame:true)
    func payload(_ p:Project) throws -> ([String:Any],String) {
        let page = HTMExport.encode(project:p,audio:nil,options:opts)
        let start = page.range(of:"<script type=\"application/json\" id=\"animuse-data\">")!.upperBound
        let end = page[start...].range(of:"</script>")!.lowerBound
        let doc = try JSONSerialization.jsonObject(with:Data(page[start..<end].utf8)) as! [String:Any]
        let payload = (doc["layers"] as! [[String:Any]])[0]
        return (payload,page)
    }
    let (data,_) = try payload(reopened)
    let rows = data["pt"] as! [[String]], lookup = data["ptf"] as! [Int]
    check(data["sp"] == nil && data["w"] == nil && lookup.count == 25,
          "authored HTML geometry bypasses old distance-weight runtime")
    let nativeAnimations = [0:"M25 25C30 30 35 35 40 40L20 20Z",
                            12:"M34 25C44.5 30 42.25 35 40 40L23.5 20Z",
                            24:"M43 25C59 30 49.5 35 40 40L27 20Z"]
    for (f,exact) in nativeAnimations.sorted(by: { $0.key < $1.key }) {
        let pose = Pose(project:reopened,time:Double(f)/24)
        let sample = VectorPointPose(layer:layer,pose:pose)!
        let native = HTMExport.pointPath(sample.posed.shapes[0].commands)
        check(rows[lookup[f]] == [exact] && native == exact,
              "authored HTML anchor and Bézier handles have six-influence native pose, frame \(f)")
    }
    var unpainted = reopened; unpainted.layers[0].weightOverrides = nil
    let (plain,originalHTML) = try payload(unpainted)
    check(plain["w"] != nil && plain["pt"] == nil,"unpainted vector retains legacy live JS binding")
    unpainted.layers[0].weightOverrides = [:]
    let (_,emptyHTML) = try payload(unpainted)
    check(emptyHTML == originalHTML,"no author-painted weights retain identical HTML bytes")
}
try paintedHTMLCheck()
