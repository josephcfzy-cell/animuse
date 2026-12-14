
let out = URL(fileURLWithPath:CommandLine.arguments[1], isDirectory:true)
var count = 0
func expect(_ yes: Bool, _ what: String = "", line: Int = #line) {
    guard yes else { fatalError("Nested rigs \(line) \(what)") }
    count += 1
}
func reject(_ work: () throws -> Void, line: Int = #line) {
    do { try work(); fatalError("expected rejection line \(line)") } catch { count += 1 }
}
func save(_ p: Project, _ name: String) throws {
    let pack = out.appendingPathComponent(name + ".animuse-pack")
    try ProjectPack.save(p, audioURL: nil, to: pack)
    let loaded = try ProjectPack.load(Data(contentsOf:pack)).0
    expect(loaded == p)
    let html = HTMExport.encode(project: loaded, audio:nil, options:.init(fps:p.fps))
    expect(!html.isEmpty)
    try html.write(to:out.appendingPathComponent(name + ".html"), atomically:true, encoding:.utf8)
}
var p = Project(name:"Nested angle + direction")
p.canvasWidth = 220; p.canvasHeight = 120; p.transparentBackground = true; p.fps = 24; p.duration = 3
var walk = Bone(name:"Root",head:Vec2(42,50),length:15)
for (f,x) in [(0,0),(24,120),(36,120),(60,0),(72,0)] {
    walk.anim.x.setKey(time:Double(f)/24, value:Double(x), easing:.linear)
}
let east = Bone(name:"East",parentID:walk.id)
let west = Bone(name:"West",parentID:walk.id)
let front = Bone(name:"Front",parentID:walk.id)
let a = Bone(name:"Face A",parentID:east.id)
let b = Bone(name:"Face B",parentID:east.id)
let earA = Bone(name:"Ear A",parentID:a.id)
let earB = Bone(name:"Ear B",parentID:a.id)
p.bones = [b,earB,east,walk,front,earA,a,west]
func disc(_ branch: Bone,_ name: String,_ color: String,_ offset: Vec2, _ r: Double = 9) -> Layer {
    let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.circle(center:walk.head+offset,r:r))])
    return Layer(name:name,kind:.vector,order:10,art:art,bounds:art.bounds,boundBoneIDs:[branch.id],bindingMode:.rigid)
}
p.layers = [disc(a,"Muzzle","#04EE24",.zero),disc(b,"Muzzle","#EC3188",.zero),
    disc(earA,"Ear","#F4CF2A",Vec2(0,25)),disc(earB,"Ear","#B76323",Vec2(0,25)),
    disc(west,"West","#163FEF",.zero),disc(front,"Front","#FF5512",.zero)]
let ears = try p.addRigSet(name:"Ears",roots:[earA.id,earB.id])
let body = try p.addRigSet(name:"Body",roots:[front.id,east.id,west.id])
let face = try p.addRigSet(name:"Face",roots:[a.id,b.id])
expect(try p.rigContainers(of:ears) == [east.id,a.id])
expect(try p.rigContainers(of:body) == [])
let vm = AppModel(); vm.project = p
try vm.applyRigEdit(.facing(group:body,root:east.id,value:.right))
try vm.applyRigEdit(.facing(group:body,root:west.id,value:.left))
try vm.applyRigEdit(.facing(group:body,root:front.id,value:.front))
let original = vm.project
reject { try vm.applyRigEdit(.facing(group:body,root:east.id,value:.left)) }
expect(vm.project == original && vm.revisions == 3)
try vm.applyRigEdit(.expose(group:ears,root:earB.id))
let exposed = vm.project
expect(vm.selected == earB.id && vm.revisions == 4)
expect(exposed.rigSetList.first(where: { $0.id == body })!.activeRoot(at:0) == east.id)
expect(Pose(project:exposed,time:0).isVisible(p.layers[3]))
expect(vm.history.undo(current:exposed,time:0)?.0 == original)
vm.project = original
let review = try RigTravelReview(project:original,group:body,driver:walk.id,first:0,last:2.5,threshold:0.1)
expect(review.added.map(\.rootID) == [east.id,west.id,front.id])
expect(review.added.map(\.time) == [0,1.5,2.5])
vm.project.name = "other"
reject { try vm.commitRigTravel(review) }
expect(vm.project.name == "other")
vm.project = original
try vm.commitRigTravel(review)
expect(vm.revisions == 5 && vm.selected == east.id)
let after = vm.project
expect(vm.history.undo(current:after,time:0)?.0 == original)
expect(vm.history.redo(current:original,time:0)?.0 == after)
let repeated = try RigTravelReview(project:after,group:body,driver:walk.id,first:0,last:2.5,threshold:0.1)
expect(repeated.added.isEmpty && repeated.result == after)
var animated = after
try animated.switchRig(id:ears,rootID:earB.id,at:0.25)
try animated.switchRig(id:face,rootID:b.id,at:0.5)
try animated.switchRig(id:face,rootID:a.id,at:0.75)
var shuffled = animated
shuffled.rigSets?.reverse(); shuffled.bones.reverse()
let mixed = Layer(name:"Mix",kind:.vector,boundBoneIDs:[west.id,earB.id,earA.id,b.id,front.id])
let partial = Layer(name:"Partial",kind:.vector,boundBoneIDs:[east.id,earB.id])
for f in 0...72 {
    let time = Double(f)/24, v = Pose(project:animated,time:time)
    let r = RigActivation(animated,at:time), other = RigActivation(shuffled,at:time)
    expect(r.inactive == other.inactive)
    expect(!r.hides(mixed) && !other.hides(mixed),"mixed mesh frame \(f)")
    expect(r.hides(partial) == (f < 6 || (12..<18).contains(f) || f >= 36))
    for (i,layer) in animated.layers.enumerated() {
        let expected: Bool
        switch i {
        case 0: expected = f < 12 || (18..<36).contains(f)
        case 1: expected = (12..<18).contains(f)
        case 2: expected = f < 6
        case 3: expected = (6..<12).contains(f) || (18..<36).contains(f)
        case 4: expected = (36..<60).contains(f)
        default: expected = f >= 60
        }
        expect(v.isVisible(layer) == expected, "layer \(i) frame \(f)")
        expect(PSDLayerVisibility.isVisible(layer,in:v) == expected)
    }
}
try save(animated,"Selector-Probe")
var clone = animated
let duplicate = try clone.duplicateRigAngle(rootID:east.id,name:"Three-quarter",groupName:"",at:0.25)
expect(clone.rigSetList.count == 5 && clone.bone(duplicate)?.rigFacing == nil)
let copiedEars = clone.rigSetList.first { $0.name.contains("Three-quarter") && $0.name.contains("Ears") }!
expect(try clone.rigContainers(of:copiedEars.id).first == duplicate)
expect(copiedEars.switches[0].id != animated.rigSetList[0].switches[0].id)
expect(clone.bone(copiedEars.activeRoot(at:0.35))?.name == "Three-quarter · Ear B")
let clonedActive = Pose(project:clone,time:0.35)
expect(clone.layers.filter { clonedActive.isVisible($0) }.map(\.name).sorted() == ["Three-quarter · Ear","Three-quarter · Muzzle"])
clone.removeBone(duplicate)
try clone.validateRigSets()
expect(clone.rigSetList.count == 3)
var edges = animated
try IK.parentCut(boneID:earB.id,parentID:east.id,at:0.3,in:&edges)
try ProjectFile.validate(edges)
expect(Pose(project:edges,time:0.7).boneWorld[earB.id] == nil)
var blocked = edges
blocked.bones[blocked.boneIndex(earB.id)!].parentCuts?[0].parentID = west.id
reject { try ProjectFile.validate(blocked) }
blocked = animated
blocked.bones[blocked.boneIndex(earB.id)!].parentID = west.id
reject { try ProjectFile.validate(blocked) }
blocked = original
try blocked.setRigFacing(group:body,root:west.id,facing:nil)
let missing = blocked
reject { try blocked.followRigMotion(group:body,driver:walk.id,from:0,to:3,threshold:0.1) }
expect(missing == blocked)
blocked = original
try blocked.switchRig(id:body,rootID:front.id,at:0.5)
let manual = blocked
reject { try blocked.followRigMotion(group:body,driver:walk.id,from:0,to:3,threshold:0.1) }
expect(manual == blocked)
reject { try blocked.followRigMotion(group:body,driver:east.id,from:0,to:3,threshold:0.1) }
reject { try blocked.followRigMotion(group:body,driver:walk.id,from:1,to:1.5,threshold:0.1) }
reject { try blocked.followRigMotion(group:body,driver:walk.id,from:0,to:3,threshold:.nan) }
reject { try blocked.followRigMotion(group:body,driver:walk.id,from:0,to:.infinity,threshold:0.1) }
for (delta, expected) in [(Vec2(4,0),RigFacing.right),(Vec2(4,4),.frontRight),(Vec2(0,4),.front),(Vec2(-4,4),.frontLeft),
                           (Vec2(-4,0),.left),(Vec2(-4,-4),.backLeft),(Vec2(0,-4),.back),(Vec2(4,-4),.backRight)] {
    expect(RigFacing.heading(delta,available:[expected:walk.id]) == expected)
}
var nested = after
let unmodified = nested
reject { try nested.bakePerspectiveTurn(fromRoot:a.id,toRoot:b.id,start:0,end:1) }
expect(nested == unmodified)
try nested.bakePerspectiveTurn(fromRoot:a.id,toRoot:b.id,start:0,end:1,allowOcclusion:true)
let folded = nested.layers.filter { $0.tags.contains("turn:surface") && $0.name.hasPrefix("Ear") }
expect(folded.count == 2)
for f in 0...36 {
    let v = Pose(project:nested,time:Double(f)/24)
    expect(folded.filter { v.isVisible($0) }.count == (f < 12 ? 1 : 0))
    let faceLayers = nested.layers.filter { $0.name.hasPrefix("Muzzle") && v.isVisible($0) }
    expect(faceLayers.count == (f < 36 ? 1 : 0))
    if f == 0 || f == 24 {
        let x = VectorPointPose(layer:faceLayers[0],pose:v)!.canvas.bounds.center.x
        expect(abs(x - (f == 0 ? 42 : 162)) < 1e-6)
    }
}
try save(nested, "Occlusion-Probe")
// True eight-way path, including a non-positional rotating ancestor. These
// edits go through the same review object and direction keys the UI uses.
var compass = Project(name:"Compass")
compass.fps = 24; compass.duration = 2
var mover = Bone(name:"Dolly")
let views = RigFacing.allCases.map { Bone(name:$0.rawValue,parentID:mover.id) }
let headingList: [RigFacing] = [.right,.frontRight,.front,.frontLeft,.left,.backLeft,.back,.backRight]
var position = Vec2.zero
for i in 0...8 {
    let t = Double(i)/4
    mover.anim.x.setKey(time:t,value:position.x,easing:.linear)
    mover.anim.y.setKey(time:t,value:position.y,easing:.linear)
    position += Vec2(30,0).rotated(by: Double(i)*Double.pi/4)
}
compass.bones = views + [mover]
let travel = try compass.addRigSet(name:"Eight",roots:views.map(\.id))
for (i,view) in RigFacing.allCases.enumerated() {
    try compass.setRigFacing(group:travel,root:views[i].id,facing:view)
}
let itinerary = try RigTravelReview(project:compass,group:travel,driver:mover.id,first:0,last:2,threshold:0.1)
expect(itinerary.added.count == 8)
for f in 0..<48 {
    let t = Double(f)/24
    let chose = itinerary.result.rigSetList[0].activeRoot(at:t)
    expect(itinerary.result.bone(chose)?.rigFacing == headingList[f/6])
    let frame = Pose(project:itinerary.result,time:t)
    expect(views.filter { frame.boneWorld[$0.id] != nil }.count == 1)
}
var corrupt = compass
corrupt.bones[0].tags.append("animuse:rig-facing:invalid")
reject { _ = try ProjectFile.decode(JSONEncoder().encode(corrupt)) }
var linked = compass
var source = LinkedScene(sourceID:"frozen",sourceName:"source")
source.rigs[UUID()] = travel
linked.linkedScenes = [source]
let beforeLink = linked
reject { try linked.setRigFacing(group:travel,root:views[0].id,facing:nil) }
reject { try linked.selectRigPath(group:travel,root:views[0].id,at:0) }
reject { try linked.followRigMotion(group:travel,driver:mover.id,from:0,to:2,threshold:0.1) }
expect(linked == beforeLink)
var arc = compass
var dolly = Bone(name:"Pivot")
dolly.anim.rotation.setKey(time:0,value:0,easing:.linear)
dolly.anim.rotation.setKey(time:2,value:90,easing:.linear)
let rider = arc.boneIndex(mover.id)!
arc.bones[rider].anim = BoneAnimation()
arc.bones[rider].head = Vec2(80,0)
arc.bones[rider].parentID = dolly.id
arc.bones.append(dolly)
let arcRun = try RigTravelReview(project:arc,group:travel,driver:mover.id,first:0,last:2,threshold:0.1)
expect(arcRun.added.map { arcRun.result.bone($0.rootID)?.rigFacing } == [.front,.frontLeft,.left])
var cycle = arc
cycle.bones[cycle.boneIndex(views[2].id)!].anim.rotation.setKey(time:0,value:45)
let driven = Bone(name:"Offset",parentID:dolly.id,head:Vec2(80,0))
let sensor = Bone(name:"Sensor",parentID:driven.id,head:Vec2(10,0))
cycle.bones.append(contentsOf:[driven,sensor])
cycle.smartBones = [SmartBone(name:"Feedback",boneID:views[2].id,
    targets:[SmartBoneTarget(kind:.boneRotation,targetID:driven.id,from:0,to:40)])]
let feedbackSource = cycle
do {
    try cycle.followRigMotion(group:travel,driver:sensor.id,from:0,to:2,threshold:0.1)
    fatalError("accepted motion feedback")
} catch RigDirectionError.feedback {
    expect(cycle == feedbackSource)
}
print("PASS nested branches, direction, copying, parent cuts, one-sided turn, editor history and export:", count)
try courierProof(out)
