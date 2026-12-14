func check(_ result: Bool, _ line: Int = #line) {
    precondition(result, "Frame clock check failed: \(line)")
}
func reject(_ operation: () throws -> Void, _ line: Int = #line) {
    do { try operation(); preconditionFailure("Expected rejection at \(line)") } catch {}
}
let scratch = URL(fileURLWithPath:CommandLine.arguments[1])
let old = Project(name:"Original")
let wire = try JSONEncoder().encode(old)
check(!String(decoding:wire,as:UTF8.self).contains("frameRateDenominator"))
check(try ProjectFile.decode(wire) == old)
for bad in [(0,1),(24000,0),(24,1001),(25_000,1001),(23976,1000),(Int.max,1)] {
    var p = old
    reject { try p.setFrameRate(numerator:bad.0,denominator:bad.1) }
    check(p == old)
}
for nominal in [24,30,60] {
    let clock = try FrameClock(numerator:nominal*1000,denominator:1001)
    let vm = AppModel()
    var p = Project(name:"Timing")
    p.fps = nominal
    p.duration = 4.004
    p.markers = [Marker(time:1.001,name:"cue")]
    let art = VectorArt(shapes:[VectorShape(fillHex:"#009999",commands:Shapes.circle(center:Vec2(40,40),r:10))])
    var l = Layer(name:"Orb",kind:.vector,art:art,pivot:Vec2(41,43),bounds:art.bounds)
    l.anim.x.keys = [Keyframe(time:0,value:0,easing:.bezier,cp1:Vec2(0.2,0),cp2:Vec2(0.75,1)),
                     Keyframe(time:1.001,value:100)]
    l.anim.rotation.keys = [Keyframe(time:0,value:-10),Keyframe(time:1.001,value:80)]
    p.layers = [l]
    vm.project = p
    vm.setTimelineClock(clock)
    check(vm.paused && vm.revisions == 1 && vm.project.layers == p.layers && vm.project.markers == p.markers)
    check(vm.project.version == 2 && vm.project.frameClock == clock)
    vm.stepFrames(nominal)
    check(vm.currentTime == 1.001)
    vm.stepFrames(-1)
    check(vm.currentTime == clock.seconds(nominal-1))
    var history = vm.history
    check(history.undo(current:vm.project,time:0)?.0 == p)
    check(history.redo(current:p,time:0)?.0 == vm.project)
    let bytes = try JSONEncoder().encode(vm.project)
    var fresh = try ProjectFile.decode(bytes)
    check(fresh == vm.project)
    check(clock.count(seconds:4.004) == 4*nominal)
    check(clock.count(seconds:3600) == (3600*nominal*1000+1000)/1001)
    var corrupt = try JSONSerialization.jsonObject(with:bytes) as! [String:Any]
    corrupt["frameRateDenominator"] = 0
    reject { _ = try ProjectFile.decode(JSONSerialization.data(withJSONObject:corrupt)) }
    let output = try MohoExchange.encode(fresh)
    check(output.preview.project.frameClock == clock && abs(output.preview.project.duration-4.004) < 1e-12)
    let sw = [MohoSwitch.Entry(frame:1,name:"A"),MohoSwitch.Entry(frame:nominal+1,name:"B")]
    let track = try MohoSwitch.track(sw,names:["A","B"],first:1,last:nominal*4,fps:nominal,denominator:1001)
    check(track.value(at:clock.seconds(nominal)) == 1)
    let rows = try MohoSwitch.entries(track,names:["A","B"],fps:nominal,end:nominal*4,exact:true,denominator:1001)
    check(rows.rows == sw && !rows.sampled)
    var edit = fresh
    try TimelineRipple.apply(atFrame:nominal,frames:3,in:&edit)
    check(edit.markersList.first?.time == clock.seconds(nominal+3))
    let id = try CelExposure.create(name:"C",in:&fresh)
    _ = try CelExposure.stamp(rootID:id,at:1.001,mode:.duplicate,in:&fresh)
    check(fresh.layer(id)?.anim.switchIndex.value(at:clock.seconds(nominal)) == 1)
    reject { try fresh.setFrameRate(numerator:nominal,denominator:1) }
    var m = vm.project
    try m.masterInsert(source:0,start:0,count:nominal*3+1,at:0,scene:"A")
    reject { try m.setFrameRate(numerator:nominal,denominator:1) }
    let plan = try FilmMasterMedia.Plan(project:m,currentAudio:nil,scratch:scratch,settings:.init())
    check(plan.spec.denominator == 1001 && plan.spec.samples(nominal*3) == 144144)
    let first = FilmMasterMedia.Cue(.init(source:0,start:1,count:nominal,scene:"A"),at:3,clock:clock)
    let split = FilmMasterMedia.Cue(.init(source:0,start:7,count:nominal-6,scene:"A"),at:9,clock:clock)
    check(first.offset == split.offset && first.end == split.end)
    var integer = plan.spec
    integer.frameRateDenominator = nil
    reject { _ = try BatchReelPlan([BatchMovie(url:scratch,spec:integer),BatchMovie(url:scratch,spec:plan.spec)]) }
    var dup = vm.project
    dup.layers[0].anim.x.modifier = .oscillate
    let clip = Clipboard.copyLayer(l.id,from:dup,includeBones:false)
    let copyID = Clipboard.paste(clip,into:&dup,layerOffset:Vec2(40,-10))[0]
    check(dup.layer(copyID)?.anim.x.keys.last?.value == 140 && dup.layer(copyID)?.anim.x.keys.first?.cp1 == Vec2(0.2,0))
    for n in 0..<4*nominal {
        let pose = Pose(project:dup,time:clock.seconds(n))
        let before = pose.layerTransform[l.id]!.apply(Vec2(20,30))
        let after = pose.layerTransform[copyID]!.apply(Vec2(20,30))
        check((before + Vec2(40,-10)).distance(to:after) < 1e-8)
    }
    var reset = vm.project
    try reset.setFrameRate(numerator:nominal,denominator:1)
    check(reset == p)
    print("PASS",clock.label,"editor, stepping, undo/redo, v1/v2, EDL, Moho subset bytes, switch, exposure, ripple, offset")
}
let df = try FrameClock(numerator:30_000,denominator:1001)
check(df.timecode(1800) == "00:01:00;02" && df.timecode(17982) == "00:10:00;00")
check(df.timecode(107892) == "01:00:00;00")
check(try FrameClock(numerator:60_000,denominator:1001).timecode(3600) == "00:01:00;04")
print("PASS drop-frame labels and malformed clocks")
