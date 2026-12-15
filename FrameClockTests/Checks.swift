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

// Integer authoring must match delivery, not merely accept a previously
// authored document with a higher clock. Exercise the same editor command,
// key store, project codec, Moho subset, EDL and batch clock as production.
for fps in 1...120 {
    let clock = try FrameClock(numerator:fps,denominator:1)
    check(clock.nominal == fps && clock.rate == Double(fps) && clock.label == "\(fps)")
    check(clock.count(seconds:3600) == 3600 * fps)
    check(clock.timecode(fps * 3600 - 1) == String(format:fps > 100 ? "00:59:59:%03d" : "00:59:59:%02d",fps-1))
    let spec = BatchMovieSpec(width:320,height:180,fps:fps,frames:3600*fps,hasAudio:true)
    try spec.validate()
    check(spec.maxFrames == 3600 * fps && spec.samples(spec.frames) == 172_800_000)
    reject { try BatchMovieSpec(width:320,height:180,fps:fps,frames:3600*fps+1,hasAudio:false).validate() }
}
for invalid in [0,121,Int.max] {
    reject { _ = try FrameClock(numerator:invalid,denominator:1) }
    reject { try BatchMovieSpec(width:320,height:180,fps:invalid,frames:1,hasAudio:false).validate() }
}
reject { _ = try FrameClock(numerator:120_000,denominator:1001) }
reject { try BatchMovieSpec(width:320,height:180,fps:120,frames:1,hasAudio:false,frameRateDenominator:1001).validate() }
check(FrameClock.presets.contains(try FrameClock(numerator:120,denominator:1)))
for fps in [60,61,72,90,96,99,100,101,119,120] {
    let clock = try FrameClock(numerator:fps,denominator:1)
    let vm = AppModel()
    var original = Project(name:"High rate")
    original.fps = 24
    original.duration = 2
    original.markers = [Marker(time:0.75,name:"sync")]
    try original.setPreviewRange(.init(first:6,last:11))
    vm.project = original
    vm.setTimelineClock(clock)
    check(vm.paused && vm.revisions == 1 && vm.project.frameClock == clock)
    check(vm.project.duration == original.duration && vm.project.markers == original.markers)
    check(vm.project.previewRange == .init(first:fps/4,last:(fps+1)/2-1))
    vm.stepFrames(fps)
    check(vm.currentTime == 1)
    vm.stepFrames(-1)
    check(vm.currentTime == clock.seconds(fps-1))
    var history = vm.history
    check(history.undo(current:vm.project,time:0)?.0 == original)
    check(history.redo(current:original,time:0)?.0 == vm.project)
    var high = vm.project
    high.markers = []
    for i in 0..<fps { high.addMarker(time:clock.seconds(i),name:"frame-\(i)") }
    high.addMarker(time:clock.seconds(1),name:"replacement")
    check(high.markersList.count == fps && high.sortedMarkers[1].name == "replacement")
    check(high.sortedMarkers[0].time == 0 && high.sortedMarkers[2].time == clock.seconds(2))
    let art = VectorArt(shapes:[VectorShape(fillHex:"#009999",commands:Shapes.circle(center:Vec2(40,40),r:10))])
    var layer = Layer(name:"Marker",kind:.vector,art:art,pivot:Vec2(40,40),bounds:art.bounds)
    for i in 0..<fps {
        layer.anim.x.setKey(time:clock.seconds(i),value:Double(i),easing:.linear)
    }
    check(layer.anim.x.keys.count == fps)
    check(layer.anim.x.key(at:clock.seconds(fps)) == nil)
    let moved = layer.anim.x.keys[0].id
    layer.anim.x.retime(id:moved,to:clock.seconds(fps))
    check(layer.anim.x.keys.count == fps && layer.anim.x.keys.last?.id == moved)
    layer.anim.x.setKey(time:clock.seconds(fps)+1e-10,value:Double(fps),easing:.linear)
    check(layer.anim.x.keys.count == fps && layer.anim.x.keys.last?.id == moved)
    for i in 1...fps {
        check(layer.anim.x.value(at:clock.seconds(i)) == Double(i))
    }
    high.layers = [layer]
    let fresh = try ProjectFile.decode(JSONEncoder().encode(high))
    check(fresh == high)
    check(try HTMExport.exactFrameCount(for:fresh) == fps*2)
    let html = HTMExport.encode(project:fresh,audio:nil,options:.init(fps:fps,everySourceFrame:true))
    check(!html.isEmpty)
    let moho = try MohoExchange.encode(fresh)
    check(moho.preview.project.frameClock == clock && moho.preview.project.duration == 2)
    try high.extendProduction(frames:3600*fps)
    try high.setRenderCheckpoint(seconds:1)
    check(high.renderCheckpointSummary.contains("\(3600*fps) 帧"))
    reject { try high.extendProduction(frames:3600*fps+1) }
    try high.masterInsert(source:0,start:0,count:3600*fps,at:0,scene:"long")
    check(high.filmMaster?.frames == 3600*fps)
    check(high.filmMaster?.index(at:3600*fps-1)?.frame == 3600*fps-1)
    check(high.filmMaster?.index(at:3600*fps) == nil)
    let full = high
    reject { try high.masterInsert(source:0,start:0,count:1,at:1,scene:"overflow") }
    check(high == full)
    try high.masterSplit(at:0,offset:3600*fps-2)
    let reopened = try ProjectFile.decode(JSONEncoder().encode(high))
    check(reopened == high && reopened.filmMaster?.index(at:3600*fps-1)?.cut == 1)
    let before = high
    reject { try high.setFrameRate(numerator:24,denominator:1) }
    check(high == before)
    print("PASS",fps,"fps editor/timecode/adjacent key insertion+retime/preview/reopen/HTML/Moho/one-hour cut and split")
}
print("PASS 1...120 fps exact integer clocks, 48k sample boundaries, one-hour limits and unsupported inputs")
