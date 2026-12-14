
let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
var assertions = 0
func check(_ ok:Bool,_ reason:String) {
    guard ok else { fatalError("ClothStage: " + reason) }
    assertions += 1
}
let silk = layer("绸",[plate("#D45064",80,40,160,100)])
let base = stage([silk])
let preset = ClothStage.Settings(first:0,last:47,columns:6,rows:4,seam:3,pins:[0,6],wind:0,gravity:240,pull:380,stiffness:0.5,damping:3,floorY:0,trigger:.frame,threshold:12,depth:5)
func rejected(_ p:Project,_ s:ClothStage.Settings,_ message:String,disk:UUID?=nil) {
    var copy = p
    do {
        try ClothStage.bake(s,layerID:p.layers[0].id,circleID:disk,in:&copy)
        check(false,"accepted " + message)
    } catch { check(copy == p,"write after failure: " + message) }
}
func signedArea(_ q:[Vec2],_ start:Int) -> Double {
    let a = q[start], b = q[start+1], c = q[start+2]
    return ((b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x))/2
}
do {
    var a = base, b = base
    let report = try ClothStage.bake(preset,layerID:silk.id,in:&a)
    var reversed = preset; reversed.pins.reverse()
    try ClothStage.bake(reversed,layerID:silk.id,in:&b)
    let x = a.layers[0], y = b.layers[0]
    check(x.art == y.art && x.art?.pointTopology == [String(repeating:"MLLZ",count:48)],"triangulated material")
    check(x.pointAnimation?.keys.map(\.positions) == y.pointAnimation?.keys.map(\.positions),"reproducible independent of pin order and generated IDs")
    check(report.firstRelease == 12 && report.released == 5 && report.maxGap > 250,"real full-width separation")
    check(x.anim == silk.anim && a.bones.isEmpty && x.id == silk.id,"ordinary point frames, not an artificial bone or transform")
    let track = x.pointAnimation!
    for f in (0...47).reversed() {
        let t = a.frameClock.seconds(f), q = track.positions(at:t)!
        check(q == track.keys[f].positions,"random access at \(f)")
        check(q.first == Vec2(80,40) && q[31] == Vec2(240,40),"both pin positions at \(f)")
        for k in stride(from:0,to:144,by:3) { check(signedArea(q,k) > 0,"non-inverted triangle at \(f)") }
        let reading = ClothStage.read(x,at:t)!
        check(f <= 12 ? reading.maxGap == 0 : reading.open == 5,"release boundary and no phantom mesh seam at \(f)")
    }
    check(track.positions(at:4) == track.keys.last?.positions,"held tail")
    var edit = x
    let originalGap = ClothStage.read(edit,at:1)!.gaps[0]
    let point = PointRef(shape:0,command:24,role:.anchor)
    let target = track.keys[24].positions[18] + Vec2(8,0)
    try edit.keyPoint(point,to:target,at:1,easing:.linear)
    check(edit.pointAnimation?.keys[24].positions[18] == target,"native point edit on right seam")
    check(edit.pointAnimation?.keys[23] == track.keys[23] && edit.pointAnimation?.keys[25] == track.keys[25],"other keys unchanged")
    check(ClothStage.read(edit,at:1)!.gaps[0] != originalGap,"readback measures edits instead of a cached report")
    rejected(a,preset,"overwriting an existing take")
    var damaged = x
    damaged.pointAnimation?.clothLayout = .init(columns:Int.max,rows:4,seam:3,pins:[0])
    check(ClothStage.read(damaged,at:1) == nil,"invalid imported metadata cannot trap inspection")
    var wrong = a; wrong.layers[0] = damaged
    check((try? ProjectFile.validate(wrong)) == nil,"reject malformed layout")
    var old = x; old.pointAnimation?.clothLayout = nil
    let legacy = try JSONDecoder().decode(Layer.self,from:JSONEncoder().encode(old))
    check(legacy == old && legacy.vectorArt(at:1) == x.vectorArt(at:1),"old point keys need no metadata or playback dependency")
}
do {
    var s = preset, partial = base
    s.depth = 3
    let report = try ClothStage.bake(s,layerID:silk.id,in:&partial)
    let read = ClothStage.read(partial.layers[0],at:2)!
    check(report.released == 3 && read.open == 3 && read.gaps.prefix(2).allSatisfy { $0 == 0 } && read.maxGap > 8,"partial seam still stitched above rupture")
    var low = base, high = base
    s = preset; s.trigger = .strain; s.threshold = 0.001
    let early = try ClothStage.bake(s,layerID:silk.id,in:&low)
    check(early.maxStrain >= s.threshold && early.firstRelease != nil && early.maxGap > 40,"load-sensitive rupture")
    s.threshold = 2
    let late = try ClothStage.bake(s,layerID:silk.id,in:&high)
    check(late.maxStrain < 2 && late.firstRelease == nil && late.maxGap == 0,"same load held by stronger seam")
    var sewn = base
    s.trigger = .none; s.threshold = 0; s.depth = 0
    try ClothStage.bake(s,layerID:silk.id,in:&sewn)
    check(sewn.layers[0].pointAnimation?.keys.map(\.positions) == high.layers[0].pointAnimation?.keys.map(\.positions),"untriggered and disabled release are identical")
    s = preset; s.columns = 10; s.rows = 10; s.pins = [0,10]; s.seam = 5; s.depth = 11
    var net = base
    let dense = try ClothStage.bake(s,layerID:silk.id,in:&net)
    check(dense.faces == 200 && dense.points == 600 && dense.released == 11,"maximum supported lattice")
}
do {
    var s = preset
    s.trigger = .none; s.threshold = 0; s.depth = 0; s.pull = 0; s.pins = [0]
    var floor = base
    s.floorY = 153
    let grounded = try ClothStage.bake(s,layerID:silk.id,in:&floor)
    check(grounded.floorSteps > 0,"floor exercised")
    let floorFrames = floor.layers[0].pointAnimation!.keys
    for key in floorFrames { check(key.positions.allSatisfy { $0.y <= 153.00001 },"no below-floor coordinates") }
    check(floorFrames.contains { frame in frame.positions.contains { $0.y == 153 } },"visible frame touched ground")
    let d = layer("圆",[disc("#23DDCE",228,165,14)])
    var obstacle = stage([silk,d])
    s.floorY = 0
    let contact = try ClothStage.bake(s,layerID:silk.id,circleID:d.id,in:&obstacle)
    check(contact.circleSteps > 0 && obstacle.layers[1] == stage([silk,d]).layers[1],"contact without changing obstacle")
    var minDist = Double.infinity
    for key in obstacle.layers[0].pointAnimation!.keys {
        let q = key.positions
        for i in stride(from:0,to:q.count,by:3) {
            for k in 0..<3 {
                let closest = d.bounds.center.distanceToSegment(q[i+k],q[i+(k+1)%3])
                minDist = min(minDist,closest)
            }
        }
    }
    let radius = d.bounds.width/2
    check(abs(minDist-radius) <= 0.021,"edge-circle separation including shared diagonals")
    print("CONTACT floor steps=\(grounded.floorSteps), disk steps=\(contact.circleSteps), closest=\(minDist), radius=\(radius)")
}
do {
    var s = preset, p = base
    try p.setFrameRate(numerator:30_000,denominator:1001)
    s.first = 7; s.last = 46; s.trigger = .none; s.threshold = 0; s.depth = 0
    s.wind = 0; s.pull = 0; s.gravity = 0
    p.layers[0].anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:1,value:36,easing:.linear)]
    let before = p
    try ClothStage.bake(s,layerID:silk.id,in:&p)
    let target = p.layers[0]
    check(target.anim == before.layers[0].anim,"original rail not mutated")
    check(target.pointAnimation?.positions(at:0) == target.pointAnimation?.keys.first?.positions,"pre-roll rest")
    for k in target.pointAnimation!.keys.indices {
        let frame = k+s.first, t = Double(frame)*1001/30_000
        check(target.pointAnimation?.keys[k].time == t,"29.97 time grid \(k)")
        let pose = Pose(project:p,time:t)
        let material = VectorPointPose(layer:target,pose:pose)!.canvas
        let anchors = PointEditing.points(in:material)
        let expected = 80 + min(1,t)*36
        check(anchors[0].position.distance(to:Vec2(expected,40)) < 1e-6,"world-space kinematic attachment")
    }
    check(target.pointAnimation!.keys[2].positions[2].distance(to:target.pointAnimation!.keys[0].positions[2]) > 0.01,"cloth reacts to keyed rail, not rigid translation")
}
do {
    var s = preset
    s.columns = Int.max; rejected(base,s,"grid overflow")
    s = preset; s.first = Int.min; rejected(base,s,"frame overflow")
    s = preset; s.last = 96; rejected(base,s,"past end")
    s = preset; s.last = 241; rejected(base,s,"frame budget")
    s = preset; s.wind = .infinity; rejected(base,s,"infinite")
    s = preset; s.damping = .nan; rejected(base,s,"NaN")
    s = preset; s.pins = [0,6,0]; rejected(base,s,"duplicate pin")
    s = preset; s.pins = [35]; rejected(base,s,"pin range")
    s = preset; s.pins = [3]; rejected(base,s,"pinned stitch")
    s = preset; s.seam = 6; rejected(base,s,"outer-edge seam")
    s = preset; s.threshold = 12.5; rejected(base,s,"fractional frame")
    s = preset; s.trigger = .strain; s.threshold = 0; rejected(base,s,"zero strain")
    s = preset; s.floorY = 100; rejected(base,s,"starting underground")
    rejected(base,preset,"missing obstacle",disk:UUID())
    rejected(base,preset,"self obstacle",disk:silk.id)
    let post = layer("桩",[disc("#FFEE11",160,75,12)])
    rejected(stage([silk,post]),preset,"initial interpenetration",disk:post.id)
    var p = base
    p.layers[0].art?.shapes[0].pointRig = [-1,-1,-1,-1,-1]; rejected(p,preset,"point rig")
    p = base; p.layers[0].boundBoneIDs = [UUID()]; rejected(p,preset,"weighted")
    p = base; p.layers[0].parentID = UUID(); rejected(p,preset,"nested")
    p = base; p.layers[0].tags.append("animuse:linked:sample"); rejected(p,preset,"linked")
    p = base; p.layers[0].anim.rotation.setKey(time:1,value:28); rejected(p,preset,"rotation")
    p = base; p.layers[0].anim.x.muted = true; rejected(p,preset,"muted")
    p = base; p.layers[0].anim.y.keys = [.init(time:0,value:0),.init(time:1,value:1200)]
    s = preset; s.floorY = 170; rejected(p,s,"moving pin below floor")
    p = base; p.layers[0].art?.shapes[0].gradient = .sunset; rejected(p,preset,"gradient")
    p = base; p.layers[0].art?.shapes[0].strokeHex = "#123456"; p.layers[0].art?.shapes[0].strokeWidth = 3
    rejected(p,preset,"outline")
    p = base; p.layers[0].art?.shapes.append(disc("#165144",145,65,10)); rejected(p,preset,"curved inset")
    p = base; p.layers[0].art?.shapes.append(plate("#165144",70,35,55,22)); rejected(p,preset,"out of bounds inset")
    p = base; p.layers[0].art?.shapes.append(solid("#441166",[Vec2(90,50),Vec2(100,50),Vec2(92,51),Vec2(90,60)])); rejected(p,preset,"concave inset")
    p = base; p.layers[0].art?.shapes = Array(repeating:silk.art!.shapes[0],count:32); rejected(p,preset,"vertex budget")
    s = preset; s.trigger = .none; s.threshold = 0; s.depth = 0; s.wind = 0; s.pull = 0; s.gravity = 0
    rejected(base,s,"no motion")
}
do {
    var (before,controls) = twilight()
    let audio = try score(&before,in:out)
    let bytes = try Data(contentsOf:audio)
    let vm = AppModel()
    vm.project = before
    let target = before.layers.last!.id
    let proposal = try PhysicsProposal.cloth(controls,layerID:target,in:before,epoch:vm.documentEpoch,revision:vm.revision)
    check(vm.project == before && !vm.history.canUndo,"source unchanged in preview")
    let epoch = vm.documentEpoch
    vm.documentEpoch = UUID()
    do { try vm.applyPhysics(proposal); check(false,"accepted old document") } catch { check(vm.project == before,"epoch guard") }
    vm.documentEpoch = epoch; vm.revision = 1
    do { try vm.applyPhysics(proposal); check(false,"accepted stale version") } catch { check(vm.project == before,"revision guard") }
    vm.revision = 0; vm.project.name = "another"
    do { try vm.applyPhysics(proposal); check(false,"accepted changed document") } catch { check(!vm.history.canUndo,"content guard") }
    vm.project = before
    try vm.applyPhysics(proposal)
    let accepted = vm.project
    check(vm.revision == 1 && vm.pauses == 1 && accepted == proposal.proposed && vm.history.undoStack.count == 1,"one native commit")
    check(vm.history.undo(current:accepted,time:0)?.0 == before,"undo all")
    check(vm.history.redo(current:before,time:0)?.0 == accepted,"redo identical keys")
    let file = out.appendingPathComponent("Moonrise.animuse-pack")
    try ProjectPack.save(before,audioURL:audio,to:out.appendingPathComponent("Moonrise-Before.animuse-pack"))
    try ProjectPack.save(accepted,audioURL:audio,to:file)
    let pack = try ProjectPack.load(Data(contentsOf:file))
    let p = pack.0, ribbon = p.layers.last!
    check(p == accepted && pack.1 == bytes && pack.2 == audio.lastPathComponent,"reopened native package with exact audio")
    check(p.audioArrangement?.clips.count == 5 && p.audioArrangement?.isPublished(in:p) == true,"editable score tracks")
    check(ribbon.id == target && ribbon.art?.shapes.map(\.fillHex) == before.layers.last?.art?.shapes.map(\.fillHex),"all colors retained")
    check(p.layers.dropLast() == before.layers.dropLast(),"set unchanged")
    var largest = 0.0
    for f in 0..<96 {
        let time = p.frameClock.seconds(f), pose = Pose(project:p,time:time)
        let q = ClothStage.read(ribbon,at:time)!
        check(f <= 17 ? q.maxGap == 0 : q.open > 0,"timed material separation \(f)")
        largest = max(largest,q.maxGap)
        let frame = RenderInputs.pointFrame(layer:ribbon,pose:pose)
        check(frame?.art == ribbon.vectorArt(at:time) && frame?.bounds == frame?.art?.bounds,"production texture inputs \(f)")
    }
    check(largest > 250,"real material opening")
    var empty = before
    empty.layers.removeLast()
    for (name,project,data) in [("Moonrise",p,bytes as Data?),("Moonrise-Before",before,nil),("Plate",empty,nil)] {
        let html = HTMExport.encode(project:project,audio:data,audioMime:"audio/wav",options:.init(fps:p.fps))
        try html.write(to:out.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
    }
    print("MOONRISE \(proposal.summary), five editable local stems, 192000 stereo samples")
}
print("PASS ClothStage: \(assertions) checks")
