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
    do {
        var stage = p
        let control = Bone(name:"Turn",head:Vec2(10,10))
        stage.bones = [control]; stage.layers = [water]
        for degree in [-180.0,180] {
            try stage.setSmartChannel(target:water.id,driver:control.id,property:.layerY,angle:degree,delta:10)
        }
        try stage.setSmartFullTurn(target:water.id,driver:control.id,property:.layerY,enabled:true)
        check(MohoPreflight.inspect(stage).findings.contains { $0.code == "smartFullTurn" && $0.level == .limit })
        check(MohoPreflight.overlaySummary(stage).contains("整圈"))
        do { _ = try MohoExchange.encode(stage); check(false,"full turn exported as signed") }
        catch is MohoPreflight.FullTurnError {}
        do {
            _ = try MohoOverlay.preview(stage,original:URL(fileURLWithPath:"/not-read.moho"))
            check(false,"full turn overlay should refuse before reading a source")
        } catch is MohoPreflight.FullTurnError {}
    }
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
    try actionShelfChecks(output.bytes)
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
    try signedVisibilityChecks()
    try closeVisibilityChecks()
    try subframeRoundTripChecks()
    print("PASS Koi: named actions, signed cubic + layer + secondary bone dials, angular limits, instance retiming/weight/repeats, 49 × 13 world points, blink and FK, pack, edit, reuse and re-export")
}

/// The Bool channel must occupy the literal driver key, not a compacted
/// index or alpha sample. A second property deliberately adds a gap.
private func signedVisibilityChecks() throws {
    typealias Obj = MohoExchange.Object
    for (num,den) in [(24,1),(24_000,1001),(30_000,1001)] {
        var p = Project(name:"Independent Smart Bone visibility")
        try p.setFrameRate(numerator:num,denominator:den)
        let clock = p.frameClock
        p.canvasWidth = 480; p.canvasHeight = 270; p.duration = clock.seconds(49)
        let dial = Bone(name:"Hood",head:Vec2(50,50),length:30,restAngle:17)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF8044",
            commands:Shapes.rect(Rect(minX:100,minY:80,maxX:150,maxY:120)))])
        var light = Layer(name:"Lamp",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        light.anim.opacity.setKey(time:0,value:0.68,easing:.linear)
        light.anim.opacity.setKey(time:clock.seconds(48),value:0.42,easing:.linear)
        p.layers = [light]; p.bones = [dial]
        try p.keySmartDriver(driver:dial.id,angle:-60,time:0)
        try p.keySmartDriver(driver:dial.id,angle:60,time:clock.seconds(48))
        for sign in [-1.0,1.0] {
            try p.setSmartChannel(target:light.id,driver:dial.id,property:.layerVisibility,angle:15*sign,delta:0)
            try p.setSmartChannel(target:light.id,driver:dial.id,property:.layerX,angle:30*sign,delta:3*sign)
            try p.setSmartChannel(target:light.id,driver:dial.id,property:.layerVisibility,angle:45*sign,delta:1)
            try p.setSmartChannel(target:light.id,driver:dial.id,property:.layerOpacity,angle:60*sign,delta:-0.1*sign)
        }
        let original = p
        let output = try MohoExchange.encode(p)
        check(output.preview.receipt?.counts["smartVisibilityLayers"] == 1)
        var raw = try MohoExchange.prepared(output.bytes).1
        guard var top = raw["layers"] as? [Obj], top.count == 1,
              var layers = top[0]["layers"] as? [Obj], layers.count == 1,
              var fx = layers[0]["layer_effects"] as? Obj, var gate = fx["visibility"] as? Obj,
              var actions = gate["actions"] as? [Obj], actions.count == 2 else { fatalError("missing Bool actions") }
        check(layers[0]["animated_layer_effects"] as? Bool == true)
        check(Set(actions.compactMap { $0["name"] as? String }) == Set(["Hood","Hood 2"]))
        for row in actions {
            let tape = MohoReader.VisibilityTape(row["pose"])
            check(tape?.frames == [0,1,3] && tape?.values == [true,false,true],"Bool action shares driver clock")
        }
        let imported = try MohoExchange.decode(output.bytes,name:"Smart gate").project
        let q = try ProjectFile.decode(JSONEncoder().encode(imported))
        guard let target = q.layer(light.id),
              let track = target.smartChannels?.first(where:{ $0.property == .layerVisibility }) else {
            fatalError("lost Smart Bone visibility")
        }
        check(track.stops.map(\.delta) == [1,0,0,1] && track.stops.allSatisfy { $0.incoming?.hold == true })
        check(target.smartChannels?.filter { $0.property == .layerOpacity }.count == 1)
        for (stop,angle) in zip(track.stops,[-45.0,-15,15,45]) { near(stop.angle,angle) }
        for quarter in 0...192 {
            let t = Double(quarter)/(4*clock.rate)
            let x = Pose(project:p,time:t), y = Pose(project:q,time:t)
            let magnitude = abs(Double(quarter) * 0.625 - 60)
            let hidden = magnitude >= 15 && magnitude < 45
            check(y.isVisible(target) == !hidden,"held Bool cut on both signs and fractional frames")
            near(x.effectiveOpacity(light),y.effectiveOpacity(target))
            near(x.compositeMatteOpacity(light),y.compositeMatteOpacity(target))
        }
        var mixed = p
        mixed.layers[0].timelineBlock = TimelineBlock(gates:[.init(time:clock.seconds(12),shown:false)])
        let mixedCopy = try MohoExchange.encode(mixed)
        check(mixedCopy.preview.receipt?.findings.contains(where:{ $0.code == "smartVisibility" && $0.count == 1 }) == true)
        check(mixedCopy.preview.project.layer(light.id)?.smartChannels?.contains(where:{ $0.property == .layerVisibility }) == false)
        check(mixedCopy.preview.project.layer(light.id)?.timelineBlock?.shown(at:clock.seconds(12)) == false)
        check(p == original,"copy leaves live native visibility untouched")

        // When a file supplies both clocks, preserve the validated main
        // Bool gate without multiplying it into the authored alpha track.
        var overlapping = gate
        guard let interpolation = (gate["interp"] as? [Obj])?.first else { fatalError("missing Bool interpolation") }
        overlapping["when"] = [0,13]; overlapping["val"] = [true,false]
        overlapping["interp"] = [interpolation,interpolation]
        fx["visibility"] = overlapping; layers[0]["layer_effects"] = fx
        top[0]["layers"] = layers; raw["layers"] = top
        let both = try MohoExchange.decode(JSONSerialization.data(withJSONObject:raw),name:"Two clocks")
        guard let kept = both.project.layer(light.id) else { fatalError("missing separate main track") }
        check(kept.timelineBlock?.shown(at:clock.seconds(12)) == false)
        check(kept.smartChannels?.contains(where:{ $0.property == .layerVisibility }) == false)
        near(kept.anim.opacity.value(at:clock.seconds(12)),light.anim.opacity.value(at:clock.seconds(12)))

        // One branch has non-open setup; fail the whole gate, not just that
        // branch. The same driver's genuine alpha data must still survive.
        guard var pose = actions[0]["pose"] as? Obj else { fatalError("missing gate pose") }
        pose["val"] = [false,false,true]; actions[0]["pose"] = pose
        gate["actions"] = actions; fx["visibility"] = gate; layers[0]["layer_effects"] = fx
        top[0]["layers"] = layers; raw["layers"] = top
        let invalid = try MohoExchange.decode(JSONSerialization.data(withJSONObject:raw),name:"Invalid gate")
        let tracks = invalid.project.layer(light.id)?.smartChannels ?? []
        check(!tracks.contains { $0.property == .layerVisibility } &&
              tracks.first(where:{ $0.property == .layerOpacity })?.stops.count == 2)
        check(invalid.notes.contains { $0.contains("未挂接显隐") })
    }
}

/// Verify the physical driver and target clocks, not only the visual
/// result at integer timeline frames. The 15° cluster used to collapse
/// to one frame, and both near-180° addresses to the same import key.
private func closeVisibilityChecks() throws {
    typealias Obj = MohoExchange.Object
    let art = VectorArt(shapes:[VectorShape(fillHex:"#6499DB",
        commands:Shapes.rect(Rect(minX:30,minY:50,maxX:80,maxY:110)))])
    func panel(_ order: Int) -> Layer {
        Layer(name:"Panel \(order)", kind:.vector, order:order, art:art, pivot:art.bounds.center, bounds:art.bounds)
    }
    let first = panel(0), second = panel(1)
    let dial = Bone(name:"Shutter", head:Vec2(60,20), length:20, restAngle:17)
    var base = Project(name:"Distinct cuts")
    base.canvasWidth = 480; base.canvasHeight = 270; base.duration = 1
    base.layers = [first, second]; base.bones = [dial]
    let a = 15.00000005, b = 15.000000075, end = 179.99999995
    var p = base
    for sign in [-1.0, 1.0] {
        try p.setSmartChannel(target:first.id,driver:dial.id,property:.layerX,angle:15*sign,delta:12*sign)
        // An existing numeric alias still shares a single Vec3 sample.
        try p.setSmartChannel(target:first.id,driver:dial.id,property:.layerY,angle:15.00000001*sign,delta:3*sign)
        try p.setSmartShape(layerID:second.id,driver:dial.id,angle:15*sign,indices:[0],deltas:[Vec2(4*sign,0)])
        try p.setSmartChannel(target:first.id,driver:dial.id,property:.layerOpacity,angle:45.00000005*sign,delta:-0.25)
        for (id, cut, close) in [(first.id,a,end), (second.id,b,180.0)] {
            try p.setSmartChannel(target:id,driver:dial.id,property:.layerVisibility,angle:0.01*sign,delta:1)
            try p.setSmartChannel(target:id,driver:dial.id,property:.layerVisibility,angle:cut*sign,delta:0)
            try p.setSmartChannel(target:id,driver:dial.id,property:.layerVisibility,angle:45*sign,delta:1)
            try p.setSmartChannel(target:id,driver:dial.id,property:.layerVisibility,angle:close*sign,delta:0)
        }
    }
    let untouched = p
    let output = try MohoExchange.encode(p)
    check(output.preview.receipt?.counts["smartVisibilityLayers"] == 2)
    let doc = try MohoExchange.prepared(output.bytes).1
    guard let wrapper = (doc["layers"] as? [Obj])?.first, let skeleton = wrapper["skeleton"] as? Obj,
          let bone = (skeleton["bones"] as? [Obj])?.first,
          let layers = wrapper["layers"] as? [Obj], layers.count == 2,
          let xf = layers[0]["transforms"] as? Obj, let fx = layers[0]["layer_effects"] as? Obj,
          let other = layers[1]["layer_effects"] as? Obj else { fatalError("incomplete gate fixture") }
    func action(_ value: Any?, _ name: String) -> Obj {
        guard let rows = (value as? Obj)?["actions"] as? [Obj], rows.count == 2,
              let pose = rows.first(where: { $0["name"] as? String == name })?["pose"] as? Obj
        else { fatalError("missing signed action: \(name)") }
        return pose
    }
    let magnitudes = [0.0, 0.01, 15, a, b, 45, 45.00000005, end, 180]
    for (title, sign) in [("Shutter",-1.0), ("Shutter 2",1.0)] {
        let series = try MohoReader.Series(action(bone["anim_angle"],title))
        check(series.frames == Array(magnitudes.indices), "strict driver frame order without aliases")
        for (radians, magnitude) in zip(series.values, magnitudes) {
            check(abs(radians + (17 + sign*magnitude)*Angle.deg2rad) < 1e-14, "literal signed driver key")
        }
        let left = MohoReader.VisibilityTape(action(fx["visibility"],title))
        let right = MohoReader.VisibilityTape(action(other["visibility"],title))
        check(left?.frames == [0,1,3,5,7] && right?.frames == [0,1,4,5,8], "only identical cuts may share a frame")
        check(left?.values == [true,true,false,true,false] && left?.values == right?.values)
        check(action(xf["translation"],title)["when"] as? [Int] == [0,2], "no spurious numeric key at nearby gate")
        check(action(fx["alpha"],title)["when"] as? [Int] == [0,6], "earlier gate does not capture alpha")
    }
    func verify(_ q: Project) {
        guard let driver = q.bones.first?.id, let x = q.layer(first.id), let y = q.layer(second.id),
              let shape = y.smartShapes?.first, let xs = x.smartChannels, let ys = y.smartChannels
        else { fatalError("coincident numeric or held channel lost") }
        check(shape.stops.count == 2 && shape.stops.allSatisfy { abs(abs($0.angle) - 15) < 1e-12 })
        for property in [SmartProperty.layerX, .layerY, .layerOpacity] {
            check(xs.first(where: { $0.property == property })?.stops.count == 2)
        }
        for sign in [-1.0, 1.0] {
            let moved = SmartChannelTrack.sample(xs, rotations:[driver:15*sign])
            near(moved[.layerX] ?? 0,12*sign); near(moved[.layerY] ?? 0,3*sign)
            let alpha = SmartChannelTrack.sample(xs, rotations:[driver:45.00000005*sign])
            near(alpha[.layerOpacity] ?? 0,-0.25)
            for magnitude in [15.0, a, (a+b)/2, b, 44.99999999, 45, end, (end+180)/2, 180] {
                let rot = [driver:sign*magnitude]
                let left = SmartChannelTrack.sample(xs,rotations:rot)[.layerVisibility]
                let right = SmartChannelTrack.sample(ys,rotations:rot)[.layerVisibility]
                check(left == ((magnitude >= a && magnitude < 45) || magnitude >= end ? 0 : 1))
                check(right == ((magnitude >= b && magnitude < 45) || magnitude >= 180 ? 0 : 1))
            }
        }
    }
    let reopened = try MohoExchange.decode(output.bytes,name:"Close gates").project
    verify(reopened)
    let again = try MohoExchange.encode(reopened)
    verify(again.preview.project)
    check(p == untouched)
    // A gate cannot silently disappear or slide to the nearest numeric
    // stop even if a platform's serialized representation changes.
    var shifted = reopened
    guard let layer = shifted.layerIndex(first.id), let track = shifted.layers[layer].smartChannels?.firstIndex(
        where: { $0.property == .layerVisibility }) else { fatalError("no held track") }
    shifted.layers[layer].smartChannels?[track].stops[0].angle += 5e-8
    do { try MohoExchange.verifyVisibility(p, readback:shifted); check(false, "moved gate survived readback") }
    catch let error as MohoPreflight.GateProblem { check(error == .readback) }

    func refused(_ candidate: Project, _ error: MohoPreflight.GateProblem) throws {
        let receipt = MohoPreflight.inspect(candidate)
        check(receipt.findings.contains { $0.level == .limit && $0.code == error.rawValue && $0.count == 1 })
        check(receipt.summary.contains(error.scope), "inspection matches export refusal")
        do { _ = try MohoExchange.encode(candidate); check(false, "unrepresentable clock was exported") }
        catch let problem as MohoPreflight.GateProblem { check(problem == error) }
    }
    var collision = base
    // Adding the rest angle rounds both 15° and its successor to 32°.
    try collision.setSmartChannel(target:first.id,driver:dial.id,property:.layerVisibility,angle:15,delta:0)
    try collision.setSmartChannel(target:second.id,driver:dial.id,property:.layerVisibility,angle:15.0.nextUp,delta:0)
    try refused(collision,.precision)
    var full = base
    full.layers = []
    for i in 0..<9 {
        var row = panel(i)
        // Spelled out: the ternary bound and mixed Int/Bool/Double inference defeat the Swift 6.3 type checker.
        let stopCount = i == 8 ? 1 : 32
        let stops = (0..<stopCount).map { (j: Int) -> SmartChannelStop in
            let angle = Double(i * 32 + j + 1) / 2
            return SmartChannelStop.displayGate(angle: angle, shown: j % 2 == 1)
        }
        row.smartChannels = [.init(driver:dial.id,property:.layerVisibility,stops:stops)]
        full.layers.append(row)
        if i == 7 {
            let atLimit = try MohoExchange.encode(full)
            // Spelled out: the optional chain compared with a literal defeats the Swift 6.3 type checker.
            let visibilityLayers: Int? = atLimit.preview.receipt?.counts["smartVisibilityLayers"]
            check(visibilityLayers == 8)
        }
    }
    try refused(full,.frames)
}

/// Linear bends and held cuts between pictures keep their position after a
/// round trip: a bend writes both neighbouring pictures, a held cut takes
/// the first picture it applies to plus the one before, and neighbours past
/// the last picture are clipped. Keys already on a picture stay single.
private func subframeRoundTripChecks() throws {
    typealias Obj = MohoExchange.Object
    for (num, den) in [(24,1),(24_000,1001)] {
        var p = Project(name:"亚帧键往返")
        try p.setFrameRate(numerator:num,denominator:den)
        let clock = p.frameClock, pictures = 48
        func at(_ n: Double) -> Double { n * Double(den) / Double(num) }
        var sampleFrames = Set<Int>()
        MohoPreflight.keyPictures(clock.seconds(8).nextUp, clock:clock, last:pictures, held:true, into:&sampleFrames)
        check(sampleFrames == [9,10], "do not round a late hold onto an earlier picture")
        sampleFrames.removeAll()
        MohoPreflight.keyPictures(clock.seconds(47), clock:clock, last:pictures, held:true, into:&sampleFrames)
        check(sampleFrames == [47,48], "hold on the final picture")

        p.duration = clock.seconds(pictures); p.canvasWidth = 480; p.canvasHeight = 270
        let art = VectorArt(shapes:[VectorShape(fillHex:"#3D7BD6",
            commands:Shapes.rect(Rect(minX:100,minY:80,maxX:200,maxY:160)))])
        let card = Layer(name:"卡片",kind:.vector,order:0,art:art,pivot:art.bounds.center,bounds:art.bounds)
        p.layers = [card]; p.bones = [Bone(name:"摇杆",head:Vec2(60,40),length:24,restAngle:20)]
        for (n, v) in [(0.0,0.0),(10.4,100.0),(20.7,130.0)] {
            p.layers[0].anim.x.setKey(time:at(n),value:v,easing:.linear)
        }
        // The picture after this bend lies beyond the clip and is clipped.
        p.layers[0].anim.y.setKey(time:at(47.5),value:40,easing:.linear)
        p.layers[0].anim.opacity = Track(defaultValue:1,isDiscrete:true,keys:[
            Keyframe(time:at(5.4),value:0,easing:.linear)])
        for (n, v) in [(0.0,0.0),(6.4,40.0),(9.0,34.0),(30.25,-12.0)] {
            p.bones[0].anim.rotation.setKey(time:at(n),value:v,easing:.linear)
        }
        p.camera.useTrackCenter = true
        p.camera.zoom.setKey(time:at(4.4),value:1,easing:.linear)
        p.camera.zoom.setKey(time:at(12.6),value:1.5,easing:.linear)
        var move = LayerAnimation()
        for (n, v) in [(0.0,0.0),(3.4,60.0),(12.0,20.0)] {
            move.x.setKey(time:at(n),value:v,easing:.linear)
        }
        p.actions = [ActionClip(name:"滑行",duration:clock.seconds(16),bones:[:],layers:[card.id:move])]
        let out = try MohoExchange.encode(p), q = out.preview.project
        let copied = q.layer(card.id)!.anim, source = p.layers[0].anim
        for f in 0..<pictures {
            let t = clock.seconds(f)
            near(copied.x.value(at:t), source.x.value(at:t))
            near(copied.y.value(at:t), 40)
            near(copied.opacity.value(at:t), source.opacity.value(at:t))
            near(q.bones[0].anim.rotation.value(at:t), p.bones[0].anim.rotation.value(at:t))
            near(q.camera.zoom.value(at:t), p.camera.zoom.value(at:t))
        }
        let glide = q.actionList[0].layers[card.id]!.x
        for f in 0...16 { near(glide.value(at:clock.seconds(f)), move.x.value(at:clock.seconds(f))) }
        let doc = try MohoExchange.prepared(out.bytes).1
        let wrapper = (doc["layers"] as! [Obj])[0], row = (wrapper["layers"] as! [Obj])[0]
        let xf = row["transforms"] as! Obj, fx = row["layer_effects"] as! Obj
        check((xf["translation"] as! Obj)["when"] as? [Int] == [0,1,11,12,21,22,48], "both neighbours, clipped at the end")
        check((fx["alpha"] as! Obj)["when"] as? [Int] == [0,1,6,7,48], "held cut keeps the picture before it")
        let bones = (wrapper["skeleton"] as! Obj)["bones"] as! [Obj]
        check((bones[0]["anim_angle"] as! Obj)["when"] as? [Int] == [0,1,7,8,10,31,32,48], "whole-picture key stays single")
        check(((doc["animated_values"] as! Obj)["camera_zoom"] as! Obj)["when"] as? [Int] == [0,1,5,6,13,14,48])
        let poses = (xf["translation"] as! Obj)["actions"] as! [Obj]
        check((poses[0]["pose"] as! Obj)["when"] as? [Int] == [0,1,4,5,13,17], "named action shares the same plan")
    }
    print("PASS subframe keys: bends, held cuts, camera, bones and named actions at 24 and 23.976 fps")
}

/// Exercise the real archive, then alter the JSON independently from the
/// exporter. This is not a fixture for either standalone action format.
private func actionShelfChecks(_ archive: Data) throws {
    typealias Obj = MohoExchange.Object
    let file = work.appendingPathComponent("Koi.moho")
    let shelf = try MohoActionShelf.load(file)
    check(Set(shelf.entries.map(\.name)) == ["摆尾","顺流","转身"], "exclude both Smart Bone branches")
    check(shelf.skipped >= 2, "count distinct skipped titles, not pose rows")
    guard let entry = shelf.entries.first(where: { $0.name == "摆尾" }) else {
        throw MohoActionShelf.Problem.noAction
    }
    let chosen = try shelf.pick(entry.id)
    check(chosen.clip.name == "摆尾" && chosen.clip.bones.count == 1 && chosen.clip.layers.count == 1)
    check(chosen.clip.layers.values.first?.switchIndex.isDiscrete == true)
    near(chosen.clip.duration, 1)
    check(chosen.project.mohoOrigin == nil && chosen.project.actionInstanceList.isEmpty &&
          chosen.project.actionList.isEmpty && chosen.project.layers.allSatisfy { $0.art == nil && $0.anim.isEmpty },
          "only a target name tree is retained, never the original project")
    let (raw, source, _) = try MohoExchange.prepared(archive)
    let openedAgain = try MohoActionShelf(raw)
    check(Set(openedAgain.entries.map(\.name)) == Set(shelf.entries.map(\.name)))
    check((try? openedAgain.pick(entry.id)) == nil, "selection belongs to one file read")
    for ext in ["asaction", "mohoaction", "json"] {
        let fake = work.appendingPathComponent("Koi." + ext)
        try archive.write(to:fake)
        check((try? MohoActionShelf.load(fake)) == nil, "extension is not a format conversion")
    }
    var unknown = source
    unknown["version"] = 1046
    check((try? MohoActionShelf(JSONSerialization.data(withJSONObject:unknown))) == nil)
    let deep = Data(("{\"ignored\":" + String(repeating:"[",count:MohoExchange.maxJSONDepth) + "0" +
                     String(repeating:"]",count:MohoExchange.maxJSONDepth) + "}").utf8)
    do { _ = try MohoActionShelf(deep); check(false, "excess depth reached action scanner") }
    catch MohoExchange.Problem.limit { }
    // The document reader ignores unhandled channels; action extraction
    // must not silently drop half of a mixed move. Unaffected titles remain.
    var mixed = source
    let opaque: Obj = ["type":"Val", "when":[0,1], "val":[1,2]]
    mixed["unsupported"] = ["actions":[["name":"顺流","pose":opaque]]]
    let restricted = try MohoActionShelf(JSONSerialization.data(withJSONObject:mixed))
    check(Set(restricted.entries.map(\.name)) == ["转身","摆尾"])
    let partial = try MohoExchange.decode(JSONSerialization.data(withJSONObject:mixed), name:"partial")
    check(partial.project.actionList.contains(where: { $0.name == "顺流" }), "ordinary import can retain the partial title")
    check((try? restricted.pick(UUID())) == nil, "unknown clip ID cannot bypass the shelf")
    for field in ["ref","mute","actions"] {
        var doc = source
        var roots = doc["layers"] as! [Obj]
        var skeleton = roots[0]["skeleton"] as! Obj
        var bones = skeleton["bones"] as! [Obj]
        var rotation = bones[0]["anim_angle"] as! Obj
        var rows = rotation["actions"] as! [Obj]
        let i = rows.firstIndex { $0["name"] as? String == "摆尾" }!
        var pose = rows[i]["pose"] as! Obj
        if field == "actions" { pose[field] = [Obj]() } else { pose[field] = true }
        rows[i]["pose"] = pose; rotation["actions"] = rows; bones[0]["anim_angle"] = rotation
        skeleton["bones"] = bones; roots[0]["skeleton"] = skeleton; doc["layers"] = roots
        let safe = try MohoActionShelf(JSONSerialization.data(withJSONObject:doc))
        check(Set(safe.entries.map(\.name)) == ["顺流","转身"], "reject mixed \(field) even if the switch survived")
    }
    let unchanged = try Data(contentsOf:file)
    check(unchanged == archive, "no changes to the original archive")
}

// Exercise the public encode/decode path with an actual long editable scalar
// animation and a late, discontinuous switch exposure. No sidecar timing data.
func longOrdinaryActionChecks() throws {
    func fixture(_ clock: FrameClock, projectSeconds: Double, actionSeconds: Double,
                 nonlinear: Bool = false, includeScalar: Bool = true) throws -> (Project, UUID, UUID) {
        var p = Project(name: "长动作交换范围")
        try p.setFrameRate(numerator: clock.numerator, denominator: clock.denominator)
        p.duration = projectSeconds; p.canvasWidth = 400; p.canvasHeight = 200
        let art = VectorArt(shapes: [VectorShape(fillHex: "#00B272",
            commands: Shapes.polygon([Vec2(83,43),Vec2(111,69),Vec2(91,112)]))])
        let badge = Layer(name: "光点", kind: .vector, art: art, pivot: art.bounds.center, bounds: art.bounds)
        var group = Layer(name: "换色", kind: .switchLayer, order: 1)
        let dark = Layer(name: "暗", kind: .vector, parentID: group.id, order: 2, art: art, bounds: art.bounds)
        let bright = Layer(name: "亮", kind: .vector, parentID: group.id, order: 3, art: art, bounds: art.bounds)
        group.childIDs = [dark.id,bright.id]
        p.layers = [badge,group,dark,bright]
        var move = LayerAnimation(), change = LayerAnimation()
        move.x.setKey(time: 0, value: 0, easing: nonlinear ? .easeInOut : .linear)
        move.x.setKey(time: actionSeconds, value: 36, easing: .linear)
        change.switchIndex.setKey(time: 0,value: 0,easing: .linear)
        change.switchIndex.setKey(time: actionSeconds,value: 1,easing: .linear)
        var layers = [group.id: change]
        if includeScalar { layers[badge.id] = move }
        p.actions = [ActionClip(name: "恒星动作", duration: actionSeconds, bones: [:], layers: layers)]
        try ProjectFile.validate(p)
        return (p,badge.id,group.id)
    }
    func expect(_ reason: MohoPreflight.ActionProblem, project: Project) throws {
        let pre = MohoPreflight.inspect(project)
        check(pre.findings.contains { $0.code == reason.code && $0.level == .limit && $0.count == 1 },
              "preflight misclassified \(reason)")
        check(pre.summary.contains(reason.scope), "same explanation goes to local Moho inspection")
        do { _ = try MohoExchange.encode(project); check(false, "unexpected export") }
        catch let result as MohoPreflight.ActionProblem { check(result == reason, "wrong writer refusal \(result)") }
    }
    func verify(_ p: Project, badge: UUID, group: UUID, intervals: Int, scalar: Bool = true) throws -> Data {
        let clock = p.frameClock
        let copy = try MohoExchange.encode(p)
        let readback = try MohoExchange.decode(copy.bytes, name: "长动作回读")
        check(readback.project.frameClock == clock)
        near(readback.project.duration,clock.seconds(clock.count(seconds:p.duration)!))
        let clips = readback.project.actionList
        check(clips.map(\.name) == ["恒星动作"])
        let c = clips[0]
        near(c.duration,clock.seconds(intervals))
        if scalar {
            let move = c.layers[badge]!.x
            near(move.value(at:clock.seconds(intervals)),36)
            near(move.value(at:0),0)
            check(move.keys.count >= 2)
        }
        let change = c.layers[group]!.switchIndex
        check(change.isDiscrete && change.defaultValue == 0)
        near(change.value(at:clock.seconds(intervals-1)),0)
        near(change.value(at:clock.seconds(intervals)),1)
        let audition = readback.audition(c.id)
        let pose = Pose(project: audition,time: clock.seconds(intervals))
        let sw = audition.layer(group)!
        check(pose.activeSwitchChild(sw)?.name == "亮")
        check(readback.project.actionInstanceList.isEmpty, "readback audition must not edit the file")
        check(!copy.preview.receipt!.findings.contains { $0.code.hasPrefix("action") && $0.level == .limit })
        return copy.bytes
    }
    let ordinary = FrameClock(nominal: 24)
    for frames in [2880,2881] {
        let (p,badge,group) = try fixture(ordinary,projectSeconds:600,actionSeconds:ordinary.seconds(frames))
        let bytes = try verify(p,badge:badge,group:group,intervals:frames)
        if frames == 2881 { try bytes.write(to:work.appendingPathComponent("LongOrdinary.moho")) }
    }
    for clock in [FrameClock(nominal: 1), ordinary, FrameClock(nominal: 120)] +
        [24,30,60].map({ FrameClock(nominal: $0,denominator: 1001) }) {
        let maxIntervals = Int(ceil(600*clock.rate))
        let (p,badge,group) = try fixture(clock,projectSeconds:2,actionSeconds:clock.seconds(maxIntervals))
        let bytes = try verify(p,badge:badge,group:group,intervals:maxIntervals)
        let (tooLong,_,_) = try fixture(clock,projectSeconds:2,actionSeconds:clock.seconds(maxIntervals+1))
        check(!MohoPreflight.inspect(tooLong).findings.contains { $0.code == "documentLimits" },
              "long ordinary action must not masquerade as a long main timeline")
        try expect(.duration,project:tooLong)
        if clock == ordinary {
            // Raw-Moho input regression independent of the action writer:
            // increase the real switch action's terminal frame in source JSON.
            var source = try MohoExchange.prepared(bytes).1
            var children = source["layers"] as! [MohoExchange.Object]
            let i = children.firstIndex { $0["type"] as? String == "SwitchLayer" }!
            var switchChannel = children[i]["switch_keys"] as! MohoExchange.Object
            var nested = switchChannel["actions"] as! [MohoExchange.Object]
            var pose = nested[0]["pose"] as! MohoExchange.Object
            var times = pose["when"] as! [Int]
            check(times.last == maxIntervals+1)
            times[times.count-1] += 1
            pose["when"] = times; nested[0]["pose"] = pose
            switchChannel["actions"] = nested; children[i]["switch_keys"] = switchChannel; source["layers"] = children
            do {
                _ = try MohoExchange.decode(JSONSerialization.data(withJSONObject:source),name:"原件超限")
                check(false,"must refuse unsupported external action timing")
            } catch let reason as MohoPreflight.ActionProblem { check(reason == .duration) }
        }
    }
    // Switch-only actions and between-picture cuts retain the terminal hold.
    let subframe = ordinary.seconds(2881) - 0.25 / ordinary.rate
    let (switchOnly,badge,group) = try fixture(ordinary,projectSeconds:2,actionSeconds:subframe,includeScalar:false)
    _ = try verify(switchOnly,badge:badge,group:group,intervals:2881,scalar:false)
    // Dense channels still count the setup sample, even on a short main line.
    let medium = FrameClock(nominal:30)
    let channelLimit = 16_384
    let (dense,denseBadge,denseSwitch) = try fixture(medium,projectSeconds:2,actionSeconds:medium.seconds(channelLimit-2),nonlinear:true)
    _ = try verify(dense,badge:denseBadge,group:denseSwitch,intervals:channelLimit-2)
    let (tooDense,_,_) = try fixture(medium,projectSeconds:2,actionSeconds:medium.seconds(channelLimit-1),nonlinear:true)
    try expect(.channelSamples,project:tooDense)
    var invalid = dense
    var invalidAction = invalid.actionList[0]
    invalidAction.layers[denseBadge]?.x.setKey(time:invalidAction.duration+1,value:0)
    invalid.actions = [invalidAction]
    try expect(.keys,project:invalid)
    // Count sample×source-key work even when all output still fits one channel.
    var tooMuchWork = dense
    var workAction = tooMuchWork.actionList[0]
    for n in 1...520 {
        workAction.layers[denseBadge]?.x.setKey(time:medium.seconds(n),value:Double(n % 12),easing:.linear)
    }
    tooMuchWork.actions = [workAction]
    try expect(.documentWork,project:tooMuchWork)
    // Shared document sample budget remains enforced even when each channel
    // separately fits. Count ordinary actions before any file is prepared.
    let (samples,_,_) = try fixture(medium,projectSeconds:2,actionSeconds:medium.seconds(13_100),nonlinear:true)
    var tooManySamples = samples
    tooManySamples.actions = (1...5).map { k in
        let original = samples.actionList[0]
        return ActionClip(name:"动作 \(k)",duration:original.duration,bones:original.bones,layers:original.layers)
    }
    try expect(.documentSamples,project:tooManySamples)
    var tooManyReadKeys = tooManySamples
    tooManyReadKeys.actions?.removeLast()
    let readFindings = MohoPreflight.inspect(tooManyReadKeys).findings
    check(!readFindings.contains { $0.code == MohoPreflight.ActionProblem.documentSamples.code },
          "paired tracks can be within the archive sample budget yet exceed editable readback")
    try expect(.documentReadKeys,project:tooManyReadKeys)
    // A known document-length limit remains separate from action length.
    var longTimeline = switchOnly
    longTimeline.duration = 601
    let findings = MohoPreflight.inspect(longTimeline).findings
    check(findings.contains { $0.code == "documentLimits" } && !findings.contains { $0.code == "actionDuration" })
    do { _ = try MohoExchange.encode(longTimeline); check(false,"project length cap") }
    catch MohoExchange.Problem.limit {}
    print("PASS long ordinary .moho scalar + switch: 120 s + 1 frame, 600 s via 6 clocks, export/import limits, subframe switch, and channel/sample/work limits")
}
