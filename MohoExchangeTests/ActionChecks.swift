import Foundation

// An original layered koi. A weighted second placement, a repeated swim,
// a signed three-stop curved tail and a named blink exercise distinct paths.
func actionChecks() throws {
    var p = Project(name: "锦鲤 · Koi")
    p.fps = 24; p.duration = 51.0 / 24; p.canvasWidth = 480; p.canvasHeight = 270
    p.transparentBackground = false; p.backgroundHex = "#092F42"
    func poly(_ color: String, _ points: [(Double, Double)]) -> VectorShape {
        VectorShape(fillHex: color, commands: Shapes.polygon(points.map { Vec2($0.0,$0.1) }))
    }
    func disc(_ color: String, _ x: Double, _ y: Double, _ r: Double) -> VectorShape {
        VectorShape(fillHex: color, commands: Shapes.circle(center: Vec2(x,y), r:r))
    }
    func vector(_ name: String, _ art: VectorArt, _ index: Int, _ parent: UUID? = nil) -> Layer {
        Layer(name:name, kind:.vector, parentID:parent, order:index, art:art, pivot:Vec2(120,135), bounds:art.bounds)
    }
    let water = vector("碧潭", VectorArt(shapes: [
        disc("#104257",380,20,169),disc("#165569",370,0,145),disc("#206474",380,-8,120),
        disc("#194952",30,290,108),disc("#28605C",18,286,88),disc("#3C7E6C",16,281,71),
        disc("#B9E8DB",380,71,5),disc("#92CFCA",398,47,3),disc("#8FC5BA",431,160,3),
        disc("#E4D399",60,74,2),disc("#9ECDC7",245,191,3),disc("#C0DEBB",249,218,2),
        poly("#407E7A",[(52,47),(135,46),(172,50),(80,50)]),
        poly("#2F6C72",[(293,205),(426,203),(390,207),(282,206)])
    ]),0)
    var fish = Layer(name:"锦鲤",kind:.group,order:1,pivot:Vec2(120,135))
    func tailArt(_ y: Double) -> VectorArt {
        VectorArt(shapes:[VectorShape(fillHex:"#FF8870", commands:[
            .move(Vec2(95,133)),.cubic(c1:Vec2(76,116+y*0.5),c2:Vec2(62,108+y),to:Vec2(34,102+y)),
            .cubic(c1:Vec2(36,114+y),c2:Vec2(42,130+y),to:Vec2(57,135+y)),
            .cubic(c1:Vec2(43,142+y),c2:Vec2(38,154+y),to:Vec2(34,169+y)),
            .cubic(c1:Vec2(63,163+y),c2:Vec2(84,150+y*0.5),to:Vec2(95,133)),.close
        ])])
    }
    let tail = vector("尾鳍",tailArt(0),2,fish.id)
    let body = vector("鱼身",VectorArt(shapes:[
        poly("#C34B37",[(81,120),(103,97),(143,102),(149,116)]),
        VectorShape(fillHex:"#FFEDD1",commands:[
            .move(Vec2(74,134)),.cubic(c1:Vec2(113,93),c2:Vec2(167,101),to:Vec2(187,133)),
            .cubic(c1:Vec2(167,165),c2:Vec2(123,173),to:Vec2(74,134)),.close]),
        poly("#E75439",[(83,126),(111,109),(128,109),(116,130),(93,144),(79,134)]),
        disc("#E75439",149,124,15),disc("#EA8F57",133,146,7),
        poly("#E75439",[(142,140),(130,156),(110,170),(112,150)])
    ]),3,fish.id)
    var eye = Layer(name:"眨眼",kind:.switchLayer,parentID:fish.id,order:4)
    let a = vector("睁",VectorArt(shapes:[disc("#153B47",169,129,5),disc("#FFF5DA",170,127,1.5)]),5,eye.id)
    let b = vector("闭",VectorArt(shapes:[poly("#153B47",[(163,130),(169,127),(175,130),(169,129)])]),6,eye.id)
    eye.childIDs = [a.id,b.id]
    fish.childIDs = [tail.id,body.id,eye.id]
    p.layers = [water,fish,tail,body,eye,a,b]
    let dial = Bone(name:"Sweep",head:Vec2(105,85),length:30,restAngle:-62,
                    constraints:AngleConstraint(minDeg:-50,maxDeg:40))
    let fin = Bone(name:"Aux",head:Vec2(128,145),length:27,restAngle:123)
    p.bones = [dial,fin]
    for (angle,y) in [(-50.0,-27.0),(-25.0,-18.0),(40.0,25.0)] {
        try p.setSmartShape(layerID:tail.id, driver:dial.id, angle:angle, shape:tailArt(y))
        try p.setSmartChannel(target:fin.id, driver:dial.id, property:.boneRotation, angle:angle, delta:y/2)
        try p.setSmartChannel(target:fish.id, driver:dial.id, property:.layerY, angle:angle, delta:-y/4)
    }
    var sweep = BoneAnimation(); sweep.rotation = track([(0,0),(6,-50),(12,0),(18,40),(24,0)])
    var blink = LayerAnimation()
    blink.switchIndex = track([(0,0),(9,1),(12,0),(24,0)]); blink.switchIndex.isDiscrete = true
    var swim = LayerAnimation(); swim.x = track([(0,0),(24,125),(48,250)])
    var turn = LayerAnimation(); turn.rotation = track([(0,0),(24,12),(48,0)])
    let stroke = ActionClip(name:"摆尾",duration:1,bones:[dial.id:sweep],layers:[eye.id:blink])
    let glide = ActionClip(name:"顺流",duration:2,bones:[:],layers:[fish.id:swim])
    let lean = ActionClip(name:"转身",duration:2,bones:[:],layers:[fish.id:turn])
    p.actions = [stroke,glide,lean]
    try p.linkAction(clipID:stroke.id,name:"两次",start:0,duration:2,repeats:2)
    try p.linkAction(clipID:glide.id,name:"穿过",start:0,duration:2)
    try p.linkAction(clipID:lean.id,name:"轻转",start:0,duration:2,weight:0.5)
    let output = try MohoExchange.encode(p)
    try output.bytes.write(to:work.appendingPathComponent("Koi.moho"))
    let pack = work.appendingPathComponent("Koi.animuse-pack")
    try ProjectPack.save(output.preview.project, audioURL:nil,to:pack)
    var q = try ProjectPack.load(Data(contentsOf:pack)).0
    check(q == output.preview.project && q.actionInstanceList.isEmpty && q.actionList.count == 3)
    check(q.layer(tail.id)?.smartShapes?.first?.stops.count == 3)
    check(q.layer(fish.id)?.smartChannels?.count == 1 && q.bones[1].smartChannels?.count == 1)
    near(q.bones[0].constraints!.minDeg,-50); near(q.bones[0].constraints!.maxDeg,40)
    check(output.preview.notes.contains { $0.contains("实例") && $0.contains("按帧") })
    for f in 0...48 {
        let time = Double(f)/24
        let before = Pose(project:p,time:time), after = Pose(project:q,time:time)
        let u = VectorPointPose(layer:p.layer(tail.id)!,pose:before)!, v = VectorPointPose(layer:q.layer(tail.id)!,pose:after)!
        let first = PointEditing.points(in:u.posed), last = PointEditing.points(in:v.posed)
        check(first.count == 13 && first.count == last.count)
        for (x,y) in zip(first,last) { near(u.world.apply(x.position).distance(to:v.world.apply(y.position)),0) }
        near(before.boneTail(fin).distance(to:after.boneTail(q.bones[1])),0)
        check(before.activeSwitchChild(eye)?.id == after.activeSwitchChild(q.layer(eye.id)!)?.id)
    }
    try saveHTML(p,"KoiSource"); try saveHTML(q,"Koi")
    let copied = q.actionList.first(where: { $0.name == "摆尾" })!
    check(copied.layers[eye.id]?.switchIndex.isDiscrete == true)
    let audition = output.preview.audition(copied.id)
    check(audition.actionInstanceList.count == 1 && output.preview.project.actionInstanceList.isEmpty)
    near(Pose(project:audition,time:0.25).dialRotations[q.bones[0].id]!, -50)
    try q.linkAction(clipID:copied.id,name:"复用",start:0,duration:2)
    near(Pose(project:q,time:0.5).dialRotations[q.bones[0].id]!, -50)
    try q.setSmartShape(layerID:tail.id,driver:q.bones[0].id,angle:-50,shape:tailArt(-20))
    let r = try MohoExchange.encode(q).preview.project
    let result = VectorPointPose(layer:r.layer(tail.id)!,pose:Pose(project:r,time:0.5))!
    near(PointEditing.points(in:result.posed)[1].position.y,82)
    print("PASS Koi: named actions, signed cubic + layer + secondary bone dials, angular limits, instance retiming/weight/repeats, 49 × 13 world points, blink and FK, pack, edit, reuse and re-export")
}
