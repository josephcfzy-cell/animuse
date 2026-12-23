let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
var checks = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    guard ok else { fatalError("\(what), line \(line)") }
    checks += 1
}
func eq(_ a: Double, _ b: Double) -> Bool { abs(a-b) < 1e-7 }
func reject(_ source: Project, _ at: Int, _ frames: Int, _ why: String) {
    var copy = source
    do { try TimelineRipple.apply(atFrame: at, frames: frames, in: &copy); fatalError("accepted " + why) }
    catch { check(copy == source, "partial edit " + why) }
}

var p = Project(name: "Splice")
p.canvasWidth = 360; p.canvasHeight = 144; p.duration = 2; p.fps = 12
p.transparentBackground = true
let art = VectorArt(shapes: [VectorShape(fillHex: "#F07852", commands: Shapes.circle(center: Vec2(25,72), r: 11))])
var l = Layer(name: "Ball", kind: .vector, art: art, bounds: art.bounds)
l.anim.x.keys = [.init(time: 0, value: 0, easing: .easeInOut), .init(time: 2, value: 210)]
l.anim.x.keys[1].editorialLabel = .red
l.anim.scaleY.keys = [.init(time: 0, value: 0.5, easing: .bezier, cp1: .init(0.27,0.82), cp2: .init(0.6,0.9)),
                      .init(time: 2, value: 1.2)]
l.anim.scaleY.muted = true
let wrist = Bone(name: "Wrist", head: Vec2(12,12))
p.bones = [wrist]
p.bones[0].anim.rotation.keys = [.init(time: 0, value: 0, easing: .easeOutBack), .init(time: 2, value: 75)]
p.layers = [l]
p.markers = [Marker(time: 0.1, name: "Before"), Marker(time: 1, name: "Cut"),
             Marker(time: 1.25, name: "Inside"), Marker(time: 1.5, name: "Right")]
var action = LayerAnimation()
action.y.keys = [.init(time: 0, value: 0), .init(time: 1, value: 32)]
let clip = ActionClip(name: "Bob", duration: 1, bones: [:], layers: [l.id: action])
try p.storeAction(clip)
try p.linkAction(clipID: clip.id, name: "Bounce", start: 0.25, duration: 1.5, repeats: 2)
let cols: [[UInt8]] = [[38,83,168,255], [223,78,104,255], [107,217,166,255], [255,211,97,255]]
let frames = cols.enumerated().map { i, rgba -> ImageSequence.Frame in
    let px = [UInt8](Array(repeating: rgba, count: 256).joined())
    let png = APNGEncoder.encode(frames:[.init(rgba:px, width:16,height:16,delayNum:1,delayDen:4)])
    return .init(name: "Sample \(i)", pngBase64: png.base64EncodedString(), width: 52, height: 52)
}
let reel = ImageSequence.build(project: &p, frames: frames, fps: 4, hold: 1, name: "Reel")!
p.layers[p.layerIndex(reel.id)!].anim.x.setKey(time: 0, value: 120)
try PortableMedia.identifyVideo(reel.id, in: &p, fps: 4, hold: 1, stamp: nil)
try StageLanes.apply(.video(layer: reel.id), in: &p)
try StageLanes.apply(.playback(layer: reel.id, offset: 0.25, rate: 2, loop: true), in: &p)
let note = try StageLanes.apply(.note(name: "Cut note", text: "REVIEW", start: 0.75, end: 1.75), in: &p)
let audio = AudioTrack(fileName: "source.wav", displayName: "Tone", duration: 2)
let main = AudioArrangement.Clip(source: audio, gain: 0.8, pan: 0.5, fadeIn: 1.5, fadeOut: 1.25)
let late = AudioArrangement.Clip(source: audio, start: 1.5, gain: 0.3, pan: -1, length: 0.5)
p.audioArrangement = AudioArrangement(clips: [main, late])
// Both cuts land inside the original smooth gain segment; packet boundaries
// and the continuation clip must not restart it or interpolate a replacement.
for (sample, value) in [(777,0.15),(90001,1.3)] {
    try p.audioArrangement?.automate(clipID:main.id,lane:.gain,
        edit:.set(.init(sample:sample,value:value,curve:.smooth)))
}
for (sample, value) in [(0,-1.0),(48001,0.3),(88117,-0.5)] {
    try p.audioArrangement?.automate(clipID:main.id,lane:.pan,
        edit:.set(.init(sample:sample,value:value,curve:sample == 0 ? .hold : .linear)))
}
let lane = try StageLanes.apply(.audio(name: "Dialogue", clip: 0), in: &p)
let src = out.appendingPathComponent(audio.fileName)
let signal: [Float] = (0..<96000).map { n in Float(0.75 * sin(2 * Double.pi * 329.63 * Double(n) / 48000)) }
try VoiceSamples.writeWAV(src, samples: signal, sampleRate: 48000)
let samples = VoiceSamples.readWAV(src, sampleRate: 48000)!
let reader: AudioMixEngine.Reader = { _, range, consume in try consume(samples[range].flatMap { [$0, $0] }) }

func printMaster(_ p: Project, _ label: String) throws -> (AudioTrack, [Float]) {
    let output = try AudioMixEngine.render(p.audioArrangement!, duration: p.duration, read: reader)
    let url = out.appendingPathComponent(label + ".wav")
    try output.write(to: url)
    let master = AudioTrack(fileName: url.lastPathComponent, displayName: label, duration: p.duration)
    return (master, output.samples)
}
func proof(_ p: Project, _ label: String) throws {
    let pack = out.appendingPathComponent(label + ".animuse-pack")
    try ProjectPack.save(p, audioURL: out.appendingPathComponent(label + ".wav"), to: pack)
    let saved = try ProjectPack.loadSources(Data(contentsOf: pack))
    check(saved.project == p && saved.sources[audio.fileName] != nil, "pack preserves master, stems & clocks")
    let html = HTMExport.encode(project: saved.project, audio: saved.audio, audioMime: "audio/wav", options: .init(fps: 12))
    try html.write(to: out.appendingPathComponent(label + ".html"), atomically: true, encoding: .utf8)
}
let (master, before) = try printMaster(p, "Before")
try AudioMixEngine.publish(master, mix: p.audioArrangement!, to: &p)
try proof(p, "Before")
for change in [6,-6] {
    let label = change > 0 ? "Insert" : "Delete"
    let vm = AppModel()
    vm.project = p; vm.currentTime = 0.4
    let plan = try vm.previewRipple(atFrame: 12, frames: change)
    var repeated = p
    let report = try TimelineRipple.apply(atFrame: 12, frames: change, in: &repeated)
    check(repeated == plan.output && report == plan.report, "stable candidate and IDs")
    check(report.clips == 2 && report.splits == 1 && report.remix, "sound report")
    check(vm.project == p && vm.revision == 0 && vm.pauses == 0, "review only")
    check(plan.output.audio == master && plan.output.audioArrangement?.needsRender == true, "old master retained")
    let (newMaster, output) = try printMaster(plan.output, label)
    try vm.commitRipple(plan, publishedMaster: newMaster)
    let edited = vm.project
    try proof(edited, label)
    check(vm.revision == 1 && vm.players == 1 && vm.pauses == 1 && vm.history.undoStack.count == 1, "one commit")
    check(vm.currentTime == 1 && edited.duration == 2 + Double(change)/12, "duration and seek")
    check(edited.markersList.map(\.time) == (change > 0 ? [0.1,1.5,1.75,2] : [0.1,1]), "half-open markers")
    check(edited.layer(lane)?.stageLane?.clip == main.id && edited.audioArrangement?.clips[1].id == late.id, "source IDs")
    check(edited.layers.compactMap { $0.stageLane?.clip }.count == 2, "second proxy")
    check(edited.layer(note)?.stageLane?.span?.end == 1.75 + Double(change)/12, "spanning note")
    check(edited.layer(reel.id)?.anim.switchIndex == p.layer(reel.id)?.anim.switchIndex, "source keys untouched")
    check(edited.actions == p.actions, "action source untouched")
    check(edited.layers[0].anim.x.keys.last?.editorialLabel == .red, "retained metadata")
    let expected = change > 0 ? Array(before[..<96000]) + Array(repeating: Float(0), count: 48000) + Array(before[96000...])
                              : Array(before[..<96000]) + Array(before[144000...])
    check(output == expected, "all stereo floats + pan + fades + source trim")
    check(edited.audioArrangement?.clips.last?.automation == p.audioArrangement?.clips.first?.automation &&
          edited.audioArrangement?.clips.first?.automation == p.audioArrangement?.clips.first?.automation,
          "gain/pan automation retained per copy")
    for i in 0...Int(edited.duration * 12) {
        let t = Double(i) / 12
        let original = i < 12 ? t : change > 0 ? max(1, t - 0.5) : t + 0.5
        let a = Pose(project: p, time: original), b = Pose(project: edited, time: t)
        check(eq(a.layerTransform[l.id]!.tx, b.layerTransform[l.id]!.tx), "position \(i)")
        check(eq(a.layerTransform[l.id]!.ty, b.layerTransform[l.id]!.ty), "placement \(i)")
        check(eq(p.bones[0].anim.rotation.value(at: original),edited.bones[0].anim.rotation.value(at: t)), "bone \(i)")
        var src = p.layers[0].anim.scaleY, dst = edited.layers[0].anim.scaleY
        check(dst.isMuted, "mute preserved")
        src.muted = nil; dst.muted = nil
        check(eq(src.value(at: original), dst.value(at: t)), "Bezier \(i)")
        for id in reel.childIDs { check(a.isVisible(p.layer(id)!) == b.isVisible(edited.layer(id)!), "local clock \(i)") }
    }
    do { try vm.commitRipple(plan, publishedMaster: nil); fatalError("replayed stale proposal") }
    catch { check(vm.project == edited && vm.revision == 1, "stale rollback") }
    let prior = vm.history.undo(current: edited, time: vm.currentTime)!
    check(prior.0 == p && prior.1 == 0.4 && !vm.history.canUndo, "undo with old master")
    check(vm.history.redo(current: prior.0, time: prior.1)?.0 == edited, "redo with new master")
}
print("PASS project ripple: independent timeline keys, stage clocks, markers, action playback, WAV, source packs, review + undo")

func multiChannelChecks() throws {
    var base = Project(name: "Editorial clocks")
    base.fps = 24; base.duration = 2
    var layer = l
    try layer.keyVectorArt(art, at: 0, easing: .easeInOut)
    try layer.keyVectorArt(art.transformed(by: .translation(Vec2(25,5))), at: 2)
    try layer.setInkStop(shape: 0, command: 1, width: 12, hex: "#E4DA77", time: 2)
    try layer.setInkKey(shape: 0, time: 0, start: 0.1, end: 0.5, widthScale: 1)
    try layer.setInkKey(shape: 0, time: 2, start: 0.25, end: 1, widthScale: 3)
    func gradient(_ x: Double) -> Gradient {
        .init(stops: [.init(offset: 0,hex:"#5588AA"),.init(offset: 1,hex:"#CCBB77")],
              start: Vec2(x, 0), end: Vec2(1,1))
    }
    let palette = PaintStyle(name: "Gradient", base: gradient(0.1), keys: [.init(time: 2, gradient: gradient(0.7))])
    layer.art?.shapes[0].gradient = palette.base
    layer.art?.shapes[0].paintStyle = palette
    layer.curvers = [.init(start: Vec2(0,0), end: Vec2(10,0), compress: false, radius: 0, bones: [],
                           keys: [.init(time: 0, controls: [Vec2(0,0), Vec2(10,0)], widths: [1,1], easing: .easeOut, hold: false),
                                  .init(time: 2, controls: [Vec2(2,0), Vec2(10,8)], widths: [1,2], easing: .linear, hold: false)])]
    base.layers = [layer]
    let cels = try CelExposure.create(name: "Draw", in: &base)
    try CelExposure.stamp(rootID: cels, at: 0.5, mode: .blank, in: &base)
    try CelExposure.stamp(rootID: cels, at: 1, mode: .blank, in: &base)
    try CelExposure.stamp(rootID: cels, at: 1.5, mode: .blank, in: &base)
    base.camera.subjectCues = [.init(id: UUID(), targets: [layer.id], start: 0, end: 1.75,
                                     mode: .pan, margin: 0.25, lookAhead: 0, smooth: 0, blend: 0.2)]
    var lens = MultiplaneCamera()
    lens.focus.keys = [.init(time: 0,value: 4),.init(time: 2,value: 12)]
    lens.camera3D = Camera3D()
    lens.camera3D?.yaw.keys = [.init(time: 0,value: -25),.init(time: 2,value: 25)]
    base.camera.multiplane = lens
    var geometry = try MeshStage.make(shape: "cube", in: base)
    geometry.frames = 4; geometry.spin = 75; geometry.side = 192; geometry.fps = 4
    let mesh = try geometry.bake(name: "Crystal", in: &base)
    try StageLanes.apply(.mesh(layer: mesh), in: &base)
    try StageLanes.apply(.playback(layer: mesh, offset: 0, rate: 2, loop: true), in: &base)
    for change in [12,-12] {
        var result = base
        try TimelineRipple.apply(atFrame: 24, frames: change, in: &result)
        result = try ProjectFile.decode(JSONEncoder().encode(result))
        check(result.camera.subjectCues?.first?.end == 1.75 + Double(change)/24, "subject cue")
        check(result.layer(mesh)?.meshStage == base.layer(mesh)?.meshStage, "mesh geometry untouched")
        for i in 0...Int(result.duration * 24) {
            let t = Double(i) / 24
            let old = i < 24 ? t : change > 0 ? max(1,t-0.5) : t+0.5
            let a = base.layers[0], b = result.layers[0]
            check(eq(a.pointAnimation!.positions(at: old)![0].x,b.pointAnimation!.positions(at: t)![0].x), "point motion")
            check(eq(a.curvers![0].sample(at: old)!.widths[1], b.curvers![0].sample(at: t)!.widths[1]), "curver width")
            let ai = a.art!.shapes[0], bi = b.art!.shapes[0]
            check(eq(ai.ink!.sample(at: old).widthScale,bi.ink!.sample(at: t).widthScale), "ink width")
            check(eq(ai.ink!.stop(1,on: ai,at: old).width,bi.ink!.stop(1,on: bi,at: t).width), "pressure")
            check(eq(ai.paintStyle!.sample(at: old).start!.x,bi.paintStyle!.sample(at: t).start!.x), "gradient")
            check(CelExposure.active(rootID: cels, at: old, in: base)?.id == CelExposure.active(rootID: cels, at: t, in: result)?.id, "cel")
            let ca = base.camera.multiplane!, cb = result.camera.multiplane!
            check(eq(ca.focus.value(at: old),cb.focus.value(at: t)), "focus")
            check(eq(ca.camera3D!.yaw.value(at: old),cb.camera3D!.yaw.value(at: t)), "3D yaw")
            check(eq(base.layer(mesh)!.stageSwitchTime(at: old),result.layer(mesh)!.stageSwitchTime(at: t)), "mesh clock")
        }
    }
    var head = base
    try TimelineRipple.apply(atFrame: 0, frames: -12, in: &head)
    check(head.layer(cels)?.anim.switchIndex.keys.first?.time == 0, "cel starts at zero after cut")
    try TimelineRipple.apply(atFrame: 0, frames: 8, in: &head)
    check(head.layer(cels)?.anim.switchIndex.keys.first?.time == 0, "cel starts at zero after hold")
    print("PASS keyed points, curver, pressure, width, animated paint, cels, optical axes, subject cue and mesh windows")
}
try multiChannelChecks()
func faultChecks() throws {
    for (a,b) in [(-1,1),(25,1),(23,-2),(0,-24),(0,0),(.max,1),(1,.min),(1,.max)] { reject(p,a,b,"invalid frame bounds") }
    var bad = p; bad.layers[0].anim.x.modifier = .smooth
    reject(bad,12,6,"procedural channel")
    bad = p; bad.layers[0].anim.x.keys[1].time = 0
    reject(bad,12,6,"duplicate time")
    bad = p; bad.audioArrangement?.clips[1].start = 1.2; bad.audioArrangement?.clips[1].length = 0.1
    reject(bad,12,-6,"entire clip")
    bad = p; bad.audioArrangement?.clips[0].fadeOut = 5
    reject(bad,12,6,"corrupt clip")
    bad = p; bad.audioArrangement?.clips[0].envelope = .init(origin: 18000, count: 90000, attack: 0, release: 0)
    reject(bad,12,6,"corrupt envelope")
    bad = p
    // Fill to the current per-project clip ceiling; the ripple must add at least one.
    while bad.audioArrangement!.clips.count < AudioArrangement.maximumClips {
        bad.audioArrangement!.clips.append(.init(source: audio, start: 0, length: 0.2))
    }
    reject(bad,12,6,"excessive clips")
    bad = p; bad.layers[bad.layerIndex(reel.id)!].stageLane = nil
    reject(bad,4,2,"unpromoted source")
    var linked = Project()
    _ = try LinkedScenes.attach(source: p, sourceID: "source", hostID: "host", to: &linked)
    reject(linked,12,6,"linked")
    let vm = AppModel()
    vm.project = p
    let plan = try vm.previewRipple(atFrame: 12, frames: 6)
    do { try vm.commitRipple(plan, publishedMaster: master); fatalError("accepted wrong duration") }
    catch { check(vm.revision == 0 && vm.history.undoStack.isEmpty && vm.pauses == 0, "invalid publish rollback") }
    vm.documentEpoch = UUID()
    do { try vm.commitRipple(plan, publishedMaster: nil); fatalError("accepted stale document") }
    catch { check(vm.revision == 0 && vm.history.undoStack.isEmpty && vm.pauses == 0, "epoch rollback") }
    var legacy = Project()
    legacy.duration = 2
    legacy.audio = audio
    try TimelineRipple.apply(atFrame: 15, frames: 6, in: &legacy)
    check(legacy.audio == audio && legacy.audioArrangement?.clips.count == 2, "legacy soundtrack retained")
    let edited = try ProjectFile.decode(JSONEncoder().encode(legacy))
    check(edited == legacy, "legacy project reopens")
    print("PASS rollback, stale preview, capacity and legacy master guards")
}
try faultChecks()
do {
    let tests:[(Int,Int,Int?,Int?)] = [
        (10,4,14,23), (12,4,10,23), (20,4,10,19),
        (8,-4,8,15), (16,-8,10,15), (0,-4,6,15),
        (10,-10,nil,nil), (8,-16,nil,nil), (20,-5,10,19)
    ]
    for (at,delta,lo,hi) in tests {
        var shot = Project()
        try shot.setFrameRate(numerator:30000,denominator:1001)
        try shot.setPreviewRange(.init(first:10,last:19))
        let report = try TimelineRipple.apply(atFrame:at,frames:delta,in:&shot)
        let saved = try ProjectFile.decode(JSONEncoder().encode(shot))
        check(saved.previewRange?.first == lo && saved.previewRange?.last == hi,
              "preview ripple \(at),\(delta)")
        check(report.windows == (at >= 20 ? 0 : 1) && report.removed == (lo == nil ? 1 : 0),
              "work area summary \(at),\(delta)")
    }
    print("PASS TimelineRipple: 9 exact preview work-area insertions, deletions, retained and removed windows.")
}
do {
    var shot = Project()
    shot.duration = 4
    shot.fps = 24
    let source = AudioArrangement.Clip(source:audio,start:0.5,length:1)
    shot.audioArrangement = .init(clips:[source])
    let lane = try StageLanes.apply(.audio(name:"Dialogue",clip:0),in:&shot)
    try AudioArrangement.stretch(&shot,clipID:source.id,untilFrame:48)
    let area = StageLanes.range(of:shot.layer(lane)!,in:shot)
    check(area == (0.5..<2.0), "proxy observes stretched interval")
    reject(shot,42,2,"stretch overlap outside original duration")
    reject(shot,20,-2,"context-dependent stretch cannot split")
    let original = shot
    do { try StageLanes.apply(.range(layer:lane,start:0.5,end:1.5),in:&shot); fatalError("retimed proxy trim") }
    catch { check(shot == original,"proxy trim rollback") }
    try TimelineRipple.apply(atFrame:6,frames:12,in:&shot)
    check(StageLanes.range(of:shot.layer(lane)!,in:shot) == (1.0..<2.5),"whole retimed clip moves intact")
    try TimelineRipple.apply(atFrame:6,frames:-12,in:&shot)
    check(shot == original,"stretch ripple exact inverse")
    print("PASS T06: stretched span, earlier insertion and reversal, overlap split/trim refusal")
}

do {
    var source = try LiveTargetFixture.make()
    let tip = source.bones[3], assignments = LiveTargetFixture.moves(source)
    try IK.retargetChain(tipID:tip.id,at:0.25,targets:assignments[0],fade:.init(duration:0.5,curve:.smooth),in:&source)
    try IK.retargetChain(tipID:tip.id,at:1,targets:assignments[1],fade:.init(duration:0.5,curve:.linear),in:&source)
    try IK.retargetChain(tipID:tip.id,at:1.75,targetID:assignments[2][0].id,in:&source)
    try IK.keyChain(tipID:tip.id,at:1.25,position:LiveTargetFixture.edited,influence:nil,handleID:assignments[0][1].id,in:&source)
    try IK.keyChain(tipID:tip.id,at:0.75,position:nil,influence:0.4,in:&source)
    try IK.keyChain(tipID:tip.id,at:1.5,position:nil,influence:1,in:&source)
    reject(source,12,4,"insert inside the IK handoff")
    reject(source,3,-6,"remove the IK handoff start")
    reject(source,22,-4,"delete across the next IK fade")
    var draft = source
    let shift = 8
    try TimelineRipple.apply(atFrame:2,frames:shift,in:&draft)
    let reopened = try ProjectFile.decode(JSONEncoder().encode(draft))
    check(reopened == draft,"shifted IK transitions and source keys restore")
    let newTip = draft.bones[3]
    check(newTip.ikChain?.cuts.map(\.time) == [14.0/24,32.0/24,50.0/24],"three IK keys follow the same project clock")
    for frame in 0...48 {
        let oldTime = source.frameClock.seconds(frame)
        let newTime = draft.frameClock.seconds(frame < 2 ? frame : frame+shift)
        let a = Pose(project:source,time:oldTime), b = Pose(project:draft,time:newTime)
        check(a.boneTail(tip).distance(to:b.boneTail(newTip)) < 1e-7,"whole live pose follows ripple at f\(frame)")
        check(a.ikGoal(source.bones[3])!.distance(to:b.ikGoal(newTip)!) < 1e-7,"mixed target follows ripple at f\(frame)")
    }
    try TimelineRipple.apply(atFrame:2,frames:-shift,in:&draft)
    for frame in 0...48 {
        let time = source.frameClock.seconds(frame)
        let a = Pose(project:source,time:time), b = Pose(project:draft,time:time)
        check(a.boneTail(tip).distance(to:b.boneTail(draft.bones[3])) < 1e-7,"inverse ripple keeps tip f\(frame)")
    }
    print("PASS R04 live ripple: preserve 49 weighted poses, 49 inverse poses, 3 atomic refusals, reopen.")
}
// A held skeleton selection and a compensated animated parent are real
// project-time events, not source action keys. Check each surviving pose,
// the join's event identity, repeatability and the saved project.
do {
    var source = Project(name:"Parent and alternate rig splice")
    source.duration = 3; source.fps = 24
    var carrier = Bone(name:"Carrier",head:Vec2(100,80))
    carrier.anim.x.keys = [.init(time:0,value:0),.init(time:3,value:72)]
    let prop = Bone(name:"Prop",head:Vec2(30,20))
    let front = Bone(name:"Front",head:Vec2(160,90))
    let side = Bone(name:"Side",head:Vec2(180,90))
    source.bones = [carrier,prop,front,side]
    let rig = try source.addRigSet(name:"Views",roots:[front.id,side.id])
    let clock = source.frameClock
    try IK.parentCut(boneID:prop.id,parentID:carrier.id,at:clock.seconds(24),in:&source)
    try IK.parentCut(boneID:prop.id,parentID:nil,at:clock.seconds(42),in:&source)
    try source.switchRig(id:rig,rootID:side.id,at:clock.seconds(24))
    try source.switchRig(id:rig,rootID:front.id,at:clock.seconds(42))
    let initial = source.rigSetList[0].switches
    for (at,amount) in [(12,8),(24,6),(30,-16),(20,-22),(20,-8)] {
        var edited = source, repeated = source
        try TimelineRipple.apply(atFrame:at,frames:amount,in:&edited)
        try TimelineRipple.apply(atFrame:at,frames:amount,in:&repeated)
        check(edited == repeated,"held event remapping is deterministic")
        check(try ProjectFile.decode(JSONEncoder().encode(edited)) == edited,"held event roundtrip")
        let clock = edited.frameClock
        for frame in 0..<Int((edited.duration*24).rounded()) {
            let original = frame < at ? frame : amount > 0 ? max(at,frame-amount) : frame-amount
            let a = Pose(project:source,time:clock.seconds(original))
            let b = Pose(project:edited,time:clock.seconds(frame))
            let before = a.boneWorld[prop.id]!, after = b.boneWorld[prop.id]!
            for probe in [Vec2.zero,Vec2(10,0),Vec2(0,10)] {
                check(before.apply(probe).distance(to:after.apply(probe)) < 1e-6,"parent basis follows splice \(at)/\(amount)/\(frame)")
            }
            check(source.rigSetList[0].activeRoot(at:clock.seconds(original)) ==
                  edited.rigSetList[0].activeRoot(at:clock.seconds(frame)),"alternate rig follows splice")
        }
        check(Set(edited.rigSetList[0].switches.map(\.id)).isSubset(of:Set(initial.map(\.id))),"retain cut IDs")
        if at == 20 && amount == -22 {
            check(edited.rigSetList[0].switches.first?.id == initial[1].id,"surviving boundary event wins")
            check(edited.bone(prop.id)?.parentCuts?.first?.parentID == nil,"release survives deletion join")
        }
    }
    print("PASS local parent and alternate-rig event ripple")
}
print("PASS TimelineRipple: \(checks) assertions.")
