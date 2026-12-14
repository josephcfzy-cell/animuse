import Foundation

var checks = 0
func expect(_ ok:Bool,_ message:String) throws {
    checks += 1
    if !ok { print("FAIL L03: " + message); throw LayerTransfer.Problem.invalid }
}
func reject(_ name:String, _ body:() throws -> Void) throws {
    do { try body() } catch { checks += 1; return }
    try expect(false,"accepted " + name)
}
let output = URL(fileURLWithPath:CommandLine.arguments[1])
let base = try BranchFixture.source(), key = base.layers[0].id
let snapshot = try LayerTransfer(key,from:base)
var copy = base
let clone = try snapshot.paste(into:&copy,as:"倒影",mirrored:true)
try expect(copy.layers.count == 9 && copy.assets.count == 2 && copy.bones.count == 6,"counts")
try expect(copy.layers.prefix(4).elementsEqual(base.layers) && copy.bones.prefix(3).elementsEqual(base.bones),"preserve original")
try expect(copy.layer(clone)?.childIDs == [copy.layers[4].id] && copy.layers[4].parentID == clone,"root")
try expect(copy.layers[7].maskLayerID == copy.layers[6].id && copy.layers[7].assetID == copy.assets[1].id,"local mask and asset")
try expect(copy.layers[5].boundBoneIDs == [copy.bones[4].id] && copy.bones[4].parentID == copy.bones[3].id,"local chain")
try expect(copy.smartBoneList.last?.boneID == copy.bones[4].id && copy.smartBoneList.last?.targets.first?.targetID == copy.layers[7].id,"local smart")
try expect(copy.rigSetList.last?.initialRootID == copy.bones[3].id && copy.rigSetList.last?.switches.first?.rootID == copy.bones[5].id,"local rig")
try expect(copy.actionList.last?.layers[copy.layers[4].id] == base.actionList[0].layers[key] && copy.actionInstanceList.last?.clipID == copy.actionList.last?.id,"local actions")
var offset = base
try snapshot.paste(into:&offset,as:"同行",offset:Vec2(-12.25,33))
for f in 0..<48 {
    let t = Double(f)/24, a = Pose(project:copy,time:t), b = Pose(project:offset,time:t)
    for j in 0..<4 {
        let p = base.layers[j].pivot
        guard let s = a.layerTransform[base.layers[j].id]?.apply(p),
              let r = a.layerTransform[copy.layers[4+j].id]?.apply(p),
              let m = b.layerTransform[offset.layers[4+j].id]?.apply(p) else { throw LayerTransfer.Problem.invalid }
        try expect(abs(s.x+r.x-640)<1e-7 && abs(s.y-r.y)<1e-7,"reflection \(f)/\(j)")
        try expect(abs(m.x-s.x+12.25)<1e-7 && abs(m.y-s.y-33)<1e-7,"offset \(f)/\(j)")
        try expect(a.isVisible(copy.layers[j]) == a.isVisible(copy.layers[4+j]),"switch visibility")
    }
}
let unchanged = copy
try reject("nonfinite") { try snapshot.paste(into:&copy,offset:Vec2(.nan,0)) }
try reject("duplicate name") { try snapshot.paste(into:&copy,as:"倒影") }
try reject("orphan child") { _ = try LayerTransfer(base.layers[3].id,from:base) }
try expect(copy == unchanged,"failed transactions")
var broken = base
broken.layers[3].parentID = nil; broken.layers[0].childIDs.removeLast()
let originalBroken = broken
try reject("outside mask") { _ = try LayerTransfer(broken.layers[3].id,from:broken) }
try reject("outside consumer") { try LayerTransfer.mirror(key,in:&broken) }
try expect(originalBroken == broken,"no partial flip")
var mirrored = base
let mirror = try LayerTransfer.mirror(key,in:&mirrored)
var doubleMirror = mirrored
try LayerTransfer.mirror(mirror,in:&doubleMirror)
var dest = Project(name:"空白目标"); dest.canvasWidth = 640; dest.canvasHeight = 360; dest.duration = 2; dest.fps = 24
var host = dest
let link = try LinkedScenes.attach(source:base,sourceID:"source.animuse",sourceLayerID:key,hostID:"host.animuse",to:&host)
let linked = host.linkedSceneList.first { $0.id == link }!
let linkedSnapshot = try LayerTransfer(linked.groupID,from:host)
try linkedSnapshot.paste(into:&dest,as:"独立副本",mirrored:true)
try expect(dest.linkedSceneList.isEmpty && dest.actionList.count == 1 && dest.actionInstanceList.count == 1,"detach linked playback")
try expect(dest.layers.allSatisfy { !$0.tags.contains(linked.ownerTag) } && dest.bones.allSatisfy { !$0.tags.contains(linked.ownerTag) },"no owner")
var paired = host
try linkedSnapshot.paste(into:&paired,as:"离线版")
try LinkedScenes.refresh(link,source:base,hostID:"host.animuse",in:&paired)
try expect(paired.linkedSceneList.count == 1 && paired.rigSetList.count == 2,"original link refreshable after copy")
print("PASS L03 EDIT: \(checks) native graph checks, 48 poses, masks, rig switches, actions, live-source isolation, invalid edit rollback")
for (label,p) in [("Source",base),("Pair",copy),("Mirror",mirrored),("Restored",doubleMirror),("Linked",dest)] {
    _ = try BranchFixture.output(p,label:label,to:output)
}
print("PASS L03 REOPEN: 5 independent packs reloaded equal before HTML and standalone SVG generation")

// Tangent-normal offsets are signed. A root flip must not silently send
// the follower to the wrong side of its guide.
do {
    var p = Project(name:"曲线镜像")
    p.duration = 2; p.fps = 24; p.canvasWidth = 640; p.canvasHeight = 360
    let group = Layer(name:"镜像箱",kind:.group,order:10)
    let guideArt = VectorArt(shapes:[VectorShape(fillHex:"#885566",commands:[.move(Vec2(30,40)),.line(Vec2(228,128))])])
    let guide = Layer(name:"轨道",kind:.vector,parentID:group.id,order:1,art:guideArt,bounds:guideArt.bounds)
    let ball = VectorArt(shapes:[VectorShape(fillHex:"#AA8844",commands:Shapes.circle(center:Vec2(5,1),r:7))])
    var pointer = Layer(name:"箭头",kind:.vector,parentID:group.id,order:2,art:ball,bounds:ball.bounds)
    let progress = Track(defaultValue:0,keys:[Keyframe(time:0,value:0,easing:.linear),Keyframe(time:1.8,value:1,easing:.linear)])
    pointer.pathFollow = PathFollow(guide:guide.id,shape:0,progress:progress,orientation:true,offset:29,normal:14,bend:false)
    let one = Bone(name:"根",head:Vec2(74,190),length:38)
    let two = Bone(name:"前臂",parentID:one.id,head:Vec2(38,0),length:32)
    let tip = Bone(name:"爪",parentID:two.id,head:Vec2(32,0),length:25)
    p.bones = [one,two,tip]
    try IK.configureChain(tipID:tip.id,count:3,in:&p)
    try IK.keyChain(tipID:tip.id,at:0,position:Vec2(152,197),influence:1,in:&p)
    try IK.keyChain(tipID:tip.id,at:1,position:Vec2(125,229),influence:1,in:&p)
    let hand = Layer(name:"前臂图",kind:.vector,parentID:group.id,order:3,art:ball,bounds:ball.bounds,boundBoneIDs:[one.id],bindingMode:.rigid)
    p.layers = [group,guide,pointer,hand]
    try ProjectFile.validate(p)
    let clip = try LayerTransfer(group.id,from:p)
    try clip.paste(into:&p,as:"光影",mirrored:true)
    guard p.bones.count == 8, p.layers[6].pathFollow?.guide == p.layers[5].id,
          p.bones[6].ikTargetID == p.bones[7].id, p.bones[7].id != p.bones[3].id else { fatalError("chain") }
    func span(_ p:Project) -> (Double,Double,Double) {
        var error = 0.0, pivot = 0.0, ik = 0.0
        for f in 0..<48 {
            let pose = Pose(project:p,time:Double(f)/24)
            let a = pose.layerTransform[p.layers[2].id]!, b = pose.layerTransform[p.layers[6].id]!
            for point in [Vec2.zero,Vec2(17,4),Vec2(7,-13)] {
                let origin = a.apply(point), actual = b.apply(point)
                let d = origin.distance(to:Vec2(640 - actual.x,actual.y))
                if point == .zero { pivot = max(pivot,d) }
                error = max(d,error)
            }
            ik = max(ik,pose.boneTail(p.bones[2]).distance(to:pose.boneTail(p.bones[6])))
        }
        return (error,pivot,ik)
    }
    var original = p; original.layers[8].tags.removeAll { $0 == "animuse:branch-transform" }
    print("original max error/pivot/IK",span(original))
    print("candidate max error/pivot/IK",span(p))
    let error = span(p)
    precondition(error.0 < 1e-6 && error.1 < 1e-6 && error.2 < 1e-6)
    print("PASS L03 PATH: 48 x 3 independent transform points, 48 distal IK evaluations")
}
