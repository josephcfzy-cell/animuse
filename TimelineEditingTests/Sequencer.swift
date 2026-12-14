
// §16.14: block starts, independent sublayers, gaps and fixed media lengths.
do {
    let before = checks
    var p = Project(name:"移动时间块")
    p.canvasWidth = 192; p.canvasHeight = 96; p.fps = 24; p.duration = 2
    p.transparentBackground = true
    let art = VectorArt(shapes:[VectorShape(fillHex:"#03B3FF",commands:Shapes.circle(center:Vec2(30,48),r:10))])
    let group = Layer(name:"群组",kind:.group)
    var star = Layer(name:"星",kind:.vector,parentID:group.id,art:art,bounds:art.bounds)
    star.anim.x.keys = [.init(time:0,value:0,easing:.linear),.init(time:1,value:96)]
    let sibling = Layer(name:"参照",kind:.group)
    p.layers = [group,star,sibling]
    let original = p
    try LayerSequencer.apply(.tree,layer:group.id,frame:6,in:&p)
    expect(p.layers[2] == sibling && p.layers[1].anim.x.keys.map(\.id) == star.anim.x.keys.map(\.id),"stable identities")
    try LayerSequencer.apply(.hide,layer:group.id,frame:11,in:&p)
    try LayerSequencer.apply(.show,layer:group.id,frame:17,in:&p)
    expect(LayerSequencer.spans(p.layers[0],in:p) == [0.25..<(11.0/24.0),(17.0/24.0)..<2],"two blocks")
    let moved = try ProjectFile.decode(JSONEncoder().encode(p))
    expect(moved == p,"reopen")
    for f in 0..<48 {
        let pose = Pose(project:p,time:p.frameClock.seconds(f))
        let visible = f >= 6 && !(11..<17).contains(f)
        expect(PSDLayerVisibility.isVisible(star,in:pose) == visible && pose.isVisible(star) == visible,"gap and return")
        expect(near(pose.layerTransform[star.id]!.tx,Double(min(24,max(0,f-6))) * 4),"translated curve")
    }
    let html = HTMExport.encode(project:moved,audio:nil,options:.init(fps:24,everySourceFrame:true))
    let out = URL(fileURLWithPath:ProcessInfo.processInfo.environment["ANIMUSE_CHANNEL_OUTPUT"]!,isDirectory:true)
    try html.write(to:out.appendingPathComponent("blocks.html"),atomically:true,encoding:.utf8)
    try LayerSequencer.apply(.layer,layer:star.id,frame:9,in:&p)
    expect(p.layers[0] == moved.layers[0] && p.layers[1].anim.x.keys.first?.time == 0.375,"move child only")
    try LayerSequencer.apply(.layer,layer:star.id,frame:6,in:&p)
    try LayerSequencer.apply(.remove,layer:group.id,frame:11,in:&p)
    try LayerSequencer.apply(.remove,layer:group.id,frame:17,in:&p)
    try LayerSequencer.apply(.tree,layer:group.id,frame:0,in:&p)
    expect(p == original,"restore without residual metadata")
    var rp = moved
    try TimelineRipple.apply(atFrame:7,frames:3,in:&rp)
    expect(rp.layers[0].timelineBlock?.gates.map(\.time) == [14.0/24.0,20.0/24.0],"project ripple follows visibility cuts")
    var frac = original
    try frac.setFrameRate(numerator:24000,denominator:1001)
    let draw = try CelExposure.create(name:"画格",in:&frac)
    let newDrawing = try CelExposure.stamp(rootID:draw,at:frac.frameClock.seconds(9),mode:.blank,in:&frac)
    try LayerSequencer.apply(.tree,layer:draw,frame:5,in:&frac)
    expect(frac.layer(draw)?.anim.switchIndex.keys.first?.time == 0 &&
           frac.layer(draw)?.anim.switchIndex.keys.last?.time == frac.frameClock.seconds(14),"cel anchor with shifted cuts")
    expect(Pose(project:frac,time:frac.frameClock.seconds(14)).activeChild[draw] == newDrawing,"fractional exact cut")
    let safe = frac
    do { try LayerSequencer.apply(.tree,layer:draw,frame:47,in:&frac); fatalError("lost exposure") }
    catch { expect(safe == frac,"no partial writes") }
    let audio = AudioTrack(fileName:"pop.wav",displayName:"响",duration:1)
    let clip = AudioArrangement.Clip(source:audio,start:0.1,length:0.5)
    p.audioArrangement = AudioArrangement(clips:[clip])
    p.audioArrangement?.needsRender = false
    var sound = Layer(name:"音效",kind:.group)
    sound.stageLane = .audio(clip:clip.id)
    p.layers.append(sound)
    try LayerSequencer.apply(.layer,layer:sound.id,frame:24,in:&p)
    expect(p.audioArrangement?.needsRender == true && LayerSequencer.span(sound,in:p) == 1.0..<1.5,"fixed audio length")
    var movie = Layer(name:"底片",kind:.switchLayer)
    let l = Layer(name:"一",kind:.image,parentID:movie.id), r = Layer(name:"二",kind:.image,parentID:movie.id)
    movie.childIDs = [l.id,r.id]
    movie.mediaSamples = MediaSamples(fps:2,hold:1,count:2)
    movie.anim.switchIndex.keys = [.init(time:0,value:0),.init(time:0.5,value:1)]
    movie.stageLane = .video(span:.init(start:0,end:1),playback:.init())
    p.layers.append(contentsOf:[movie,l,r])
    try LayerSequencer.apply(.tree,layer:movie.id,frame:12,in:&p)
    expect(p.layer(movie.id)?.anim.switchIndex == movie.anim.switchIndex,"keep local sample clock")
    expect(LayerSequencer.span(p.layer(movie.id)!,in:p) == 0.5..<1.5,"fixed video length")
    expect(!Pose(project:p,time:0.25).isVisible(l) && Pose(project:p,time:0.75).isVisible(l) &&
           Pose(project:p,time:1.0).isVisible(r) && !Pose(project:p,time:1.5).isVisible(r),"moved video visibility")
    let base = p
    do { try LayerSequencer.apply(.tree,layer:sound.id,frame:47,in:&p); fatalError("audio shouldn't be truncated") }
    catch { expect(base == p,"audio overflow rollback") }
    print("PASS T11 sequence: \(checks-before) checks; tree / child moves, gaps, ripple, 24000/1001 cel, audio and video length.")
}

// Moving a shared layer explicitly brings all other dependent layers, with
// their own sublayers and shared actions. Reserved for explicit linked mode.
do {
    let before = checks
    var p = Project(name:"联动剪辑")
    try p.setFrameRate(numerator:24000,denominator:1001)
    let clock = p.frameClock
    p.duration = clock.seconds(72)
    let a = Layer(name:"甲",kind:.group), b = Layer(name:"乙",kind:.group)
    let c = Layer(name:"丙",kind:.group), d = Layer(name:"伴随",kind:.group,parentID:c.id)
    let other = Layer(name:"独立",kind:.group)
    p.layers = [a,b,c,d,other]
    func track(_ x:Double) -> LayerAnimation {
        var t = LayerAnimation()
        t.x.keys = [.init(time:0,value:x,easing:.linear),.init(time:clock.seconds(8),value:x+80)]
        return t
    }
    let ab = ActionClip(name:"联动一",duration:clock.seconds(8),bones:[:],layers:[a.id:track(10),b.id:track(50)])
    let bc = ActionClip(name:"联动二",duration:clock.seconds(8),bones:[:],layers:[b.id:track(80),c.id:track(120)])
    try p.storeAction(ab); try p.storeAction(bc)
    try p.linkAction(clipID:ab.id,name:"联动一甲",start:clock.seconds(6),duration:clock.seconds(8))
    try p.linkAction(clipID:ab.id,name:"联动一乙",start:clock.seconds(18),duration:clock.seconds(8))
    try p.linkAction(clipID:bc.id,name:"联动二丙",start:clock.seconds(32),duration:clock.seconds(8))
    let original = p
    for mode in [LayerSequencer.Command.layer,.tree] {
        do { try LayerSequencer.apply(mode,layer:a.id,frame:5,in:&p); fatalError("ordinary move must not expand") }
        catch { expect(p == original,"no implicit broadening") }
    }
    let report = try LayerSequencer.apply(.linked,layer:a.id,frame:5,in:&p)
    expect(report.contains("乙、丙、伴随") && report.contains("联动 2"),"visible expanded targets")
    expect(p.actionList == original.actionList && p.layer(other.id) == other,"no shared source rewrite, no unrelated movement")
    expect(p.actionInstanceList.map(\.start) == [11,23,37].map { clock.seconds($0) },"move all referencing placements exactly once")
    expect(p.layers.prefix(4).allSatisfy { $0.timelineBlock?.start == clock.seconds(5) },"descendants reachable")
    p = try ProjectFile.decode(JSONEncoder().encode(p))
    for f in 0..<62 {
        let old = Pose(project:original,time:clock.seconds(f)), new = Pose(project:p,time:clock.seconds(f+5))
        for id in [a.id,b.id,c.id] {
            expect(near(old.layerTransform[id]!.tx,new.layerTransform[id]!.tx),"same evaluated action composition after move")
        }
    }
    var modified = ab
    modified.layers[b.id] = track(200)
    var updated = p
    try updated.replaceActionSource(modified)
    expect(near(Pose(project:updated,time:clock.seconds(12)).layerTransform[b.id]!.tx,210),"moved clips retain a live source")
    try LayerSequencer.apply(.linked,layer:a.id,frame:0,in:&p)
    expect(p == original,"no residual timing")
    var unsafe = p
    unsafe.layers[2].tags.append("animuse:linked:locked")
    let beforeLocked = unsafe
    do { try LayerSequencer.apply(.linked,layer:a.id,frame:5,in:&unsafe); fatalError("indirect target locked") }
    catch { expect(unsafe == beforeLocked,"disallow locked transitive target") }
    for _ in 0..<14 { p.layers.append(Layer(name:"延伸",kind:.group,parentID:c.id)) }
    let beforeFan = p
    do { try LayerSequencer.apply(.linked,layer:a.id,frame:5,in:&p); fatalError("expanded scope should be bounded") }
    catch { expect(p == beforeFan,"bounded review") }
    print("PASS T11 connected edit: \(checks-before) checks; two live source actions, three references, transitive timing, locked rejection, 186 pose comparisons and source refresh.")
}
