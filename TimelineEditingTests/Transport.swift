
// Production clock, history, document and native editor commands. No display
// link or audio device is substituted into these deterministic engine checks.
do {
    let prior = checks
    for rate in FrameClock.presets {
        let editor = AppModel()
        try editor.project.setFrameRate(numerator:rate.numerator,denominator:rate.denominator)
        let c = editor.project.frameClock
        editor.project.duration = c.seconds(1080)
        let original = editor.project
        let area = Project.PreviewRange(first:1000,last:1003)
        editor.setTimelinePreview(area,loop:false)
        let p = editor.project
        let preview = p.previewTimes!
        expect(editor.currentTime == c.seconds(1000) && preview.end == c.seconds(1004),"inclusive preview \((c.label))")
        expect(PlaybackClock.start(from:0,duration:p.duration,area:preview) == c.seconds(1000),"out of range enters at first")
        expect(PlaybackClock.start(from:c.seconds(1003),duration:p.duration,area:preview) == c.seconds(1000),"replay from end")
        expect(PlaybackClock.start(from:c.seconds(1001),duration:p.duration,area:preview) == c.seconds(1001),"resume in place")
        let last = PlaybackClock.advance(from:c.seconds(1003),by:c.seconds(1),duration:p.duration,loop:false,area:preview)
        expect(last.stopped && !last.wrapped && last.time == c.seconds(1003),"one pass rests at inclusive last")
        let loop = PlaybackClock.advance(from:c.seconds(1003),by:c.seconds(1),duration:p.duration,loop:true,area:preview)
        expect(!loop.stopped && loop.wrapped && loop.time == c.seconds(1000),"loop takes exact rational boundary")
        let carry = PlaybackClock.advance(from:c.seconds(1003),by:c.seconds(1)+0.002,duration:p.duration,loop:true,area:preview)
        expect(carry.wrapped && near(carry.time,c.seconds(1000)+0.002),"preserve subframe phase")
        let stay = PlaybackClock.advance(from:c.seconds(1001),by:Double.nan,duration:p.duration,loop:true,area:preview)
        expect(stay.time == c.seconds(1001) && !stay.wrapped,"reject malformed deltas")
        editor.stepFrames(-1)
        expect(editor.currentTime == c.seconds(999),"manual step outside preview allowed")
        editor.currentTime = p.duration
        editor.stepFrames(-1)
        expect(editor.currentTime == c.seconds(1078),"endpoint step starts at displayed frame")
        editor.currentTime = c.seconds(2)+c.seconds(1)*0.8
        editor.stepFrames(1)
        expect(editor.currentTime == c.seconds(3),"step from displayed frame not nearest")
        editor.setTimelinePreview(.init(first:10,last:1080),loop:true)
        expect(editor.project == p && editor.history.undoStack.count == 1,"bad area atomic")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".animuse-pack")
        defer { try? FileManager.default.removeItem(at:tmp) }
        try ProjectPack.save(p,audioURL:nil,to:tmp)
        let reopened = try ProjectPack.load(Data(contentsOf:tmp)).0
        expect(reopened == p && reopened.previewRange == area,"saved preview settings")
        let undo = editor.history.undo(current:p,time:editor.currentTime)
        expect(undo?.0 == original,"undo range and loop as one")
        var changed = p
        try changed.setFrameRate(numerator:24,denominator:1)
        let converted = changed.previewTimes!
        expect(converted.start <= preview.start+1e-8 && converted.end >= preview.end-1e-8 &&
               converted.start > preview.start-1.0/24 && converted.end < preview.end+1.0/24,"outward rate remap")
        var shrinking = p; shrinking.duration = c.seconds(1002)
        expect(shrinking.previewRange == .init(first:1000,last:1001),"clamp shorter cut")
        shrinking.duration = c.seconds(1000)
        expect(shrinking.previewRange == nil,"remove out of shot preview")
        var tiny = p
        tiny.duration = c.seconds(1000)+0.001
        let short = PlaybackClock.advance(from:c.seconds(1000),by:0.001,duration:tiny.duration,loop:true,area:tiny.previewTimes)
        expect(short.wrapped && short.time == c.seconds(1000),"one shortened last frame loops")
        var malformed = try JSONSerialization.jsonObject(with:JSONEncoder().encode(p)) as! [String:Any]
        malformed["previewRange"] = ["first":-1,"last":4]
        let wire = try JSONSerialization.data(withJSONObject:malformed)
        expect((try? ProjectFile.decode(wire)) == nil,"malformed saved range rejected")
    }
    print("PASS Transport: \(checks-prior) checks, \(FrameClock.presets.count) rates: partial frames, exact wraps, frame stepping, pack, undo and retime.")
}
do {
    let prior = checks
    var p = Project()
    try p.setFrameRate(numerator:30000,denominator:1001)
    let clock = p.frameClock
    var part = Bone(name:"Elbow")
    part.anim.x.keys = [Keyframe(time:clock.seconds(7),value:1,easing:.bezier,cp1:Vec2(0.3,0.4),cp2:Vec2(0.7,0.9)),
                       Keyframe(time:clock.seconds(8),value:20)]
    part.anim.x.keys[0].editorialLabel = .violet
    p.bones = [part]
    var ink = Layer(name:"Cel",kind:.vector)
    let sub = Keyframe(time:clock.seconds(7)+0.001,value:4)
    ink.anim.y.keys = [Keyframe(time:clock.seconds(7),value:5),sub,Keyframe(time:clock.seconds(8),value:12)]
    p.layers = [ink]
    let root = try CelExposure.create(name:"Shots",in:&p)
    let drawing = try CelExposure.stamp(rootID:root,at:clock.seconds(7),mode:.blank,in:&p)
    p.camera.zoom.keys = [Keyframe(time:clock.seconds(7),value:1.5),Keyframe(time:clock.seconds(14),value:1.8)]
    let initial = p
    func deny(_ edit:TimelineEditing.ColumnEdit, _ f:Int, _ count:Int, _ why:String) {
        let before = p
        do { try TimelineEditing.editColumns(edit,scope:.all,first:f,count:count,in:&p); fatalError("accepted " + why) }
        catch { expect(p == before,"no partial write: "+why) }
    }
    deny(.move(14),7,2,"late camera collision")
    deny(.copy(8),7,2,"overlapping copy")
    deny(.move(119),7,2,"end overflow")
    deny(.delete,0,8,"first exposure")
    deny(.move(0),7,2,"protected frame zero")
    deny(.move(13),7,Int.max,"hostile count")
    let report = try TimelineEditing.editColumns(.move(8),scope:.all,first:7,count:2,in:&p)
    expect(report.changed == 6 && report.rows == 4 && report.selection.count == 6,"atomic move to vacated cells")
    expect(p.layers[0].anim.y.keys[0] == sub,"off-grid cut intact")
    expect(p.bones[0].anim.x.keys.map(\.id) == part.anim.x.keys.map(\.id),"move keeps key identity")
    expect(p.bones[0].anim.x.keys.map(\.time) == [clock.seconds(8),clock.seconds(9)],"exact overlap move")
    expect(CelExposure.active(rootID:root,at:clock.seconds(8),in:p)?.id == drawing,"switch evaluated on exact frame")
    let editor = AppModel()
    editor.project = initial
    editor.commitTimelineColumns(original:initial,result:p,report:report,at:8,label:"移动键列")
    expect(editor.project == p && editor.currentTime == clock.seconds(8) && editor.selectedKeys == report.selection,"native column apply")
    editor.commitTimelineColumns(original:initial,result:p,report:report,at:8,label:"移动键列")
    expect(editor.history.undoStack.count == 1,"stale preview cannot replay")
    let copy = try TimelineEditing.editColumns(.copy(20),scope:.all,first:8,count:2,in:&p)
    expect(copy.changed == 6 && report.selection.isDisjoint(with:copy.selection),"copy has independent identities")
    var first = p.bones[0].anim.x.keys[0]
    let clone = p.bones[0].anim.x.keys[2]
    first.id = clone.id; first.time = clone.time
    expect(first == clone,"copy keeps tangents and color")
    let removed = try TimelineEditing.editColumns(.delete,scope:.all,first:20,count:2,in:&p)
    expect(removed.changed == 6 && p == editor.project,"deleting copies restores exact project")
    p.layers[0].tags.append("animuse:linked:read-only")
    deny(.delete,8,2,"read-only layer")
    editor.project = p
    editor.selectedKeys = report.selection
    editor.deleteTimelineKeys()
    expect(editor.project == p && editor.history.undoStack.count == 1,"manual delete refuses a mixed selection")
    let frame = clock.seconds(17)
    var arc = Project(); arc.fps = 24
    var line = Layer(name:"Curve",kind:.vector)
    line.anim.x = baseTrack(.bezier); arc.layers = [line]
    let priorCurve = arc
    _ = try TimelineEditing.editColumns(.add,scope:.layer([line.id]),first:8,in:&arc)
    for tick in 0...120 {
        let t = Double(tick)/120
        expect(near(arc.layers[0].anim.x.value(at:t),line.anim.x.value(at:t)),"new column preserves custom ease at \(t)")
    }
    _ = try TimelineEditing.editColumns(.delete,scope:.layers,first:8,in:&arc)
    expect(arc == priorCurve,"remove rejoins split handle windows")
    let r = try ProjectFile.decode(JSONEncoder().encode(editor.project))
    expect(r == editor.project && r.camera.zoom.value(at:frame) == 1.8,"reopen motion and camera")
    print("PASS Columns: \(checks-prior) checks, mixed camera/layer/bone/switch, collisions, subframes, pose splitting, guarded commit and reopen.")
}
