
func marqueeChecks() throws {
    let source = MarqueeFixture.source()
    let vm = AppModel()
    vm.project = source; vm.currentTime = 1
    let amber = source.layers[0].id, blue = source.layers[1].id, moon = source.layers[2].id
    var session = try LayerMarquee.Session(project:source,epoch:vm.documentEpoch,revision:vm.revision,time:vm.currentTime,pick:.init())
    let a = Vec2(75,50), b = Vec2(285,185)
    let stage = session.stage
    let both = try stage.hits(from:b,to:a,rule:.inside)
    check(both == [blue,amber])
    check(try stage.hits(from:Vec2(89,89),to:Vec2(91,91),rule:.crossing).isEmpty,"circle box corner is empty")
    check(try stage.hits(from:Vec2(217,119),to:Vec2(218,120),rule:.crossing) == [blue],"inside interior")
    check(try stage.hits(from:Vec2(110,115),to:Vec2(270,140),rule:.inside).isEmpty)
    check(Set(try stage.hits(from:Vec2(110,115),to:Vec2(270,140),rule:.crossing)) == Set(both))
    check(try stage.hits(from:Vec2(120,120),to:Vec2(120,120),rule:.crossing,firstOnly:true) == [amber])
    try session.pick.choose([amber],.replace)
    try session.pick.choose([blue],.add)
    try session.pick.choose(both,.replace)
    check(session.pick.main == amber && session.pick.ids == both)
    try session.pick.choose([blue,moon],.toggle)
    check(session.pick.main == amber && session.pick.ids == [amber,moon])
    try session.pick.choose([amber],.subtract)
    check(session.pick.main == moon)
    try session.pick.choose(both,.replace)
    try session.pick.makePrimary(amber)
    let preserved = session.pick
    reject { try session.pick.makePrimary(moon) }
    reject { try session.pick.choose([amber,amber],.replace) }
    reject { try session.pick.choose((0..<65).map { _ in UUID() },.add) }
    check(session.pick == preserved)
    try vm.commitMarquee(session)
    check(vm.selected == amber && vm.writes == 0 && !vm.history.canUndo)
    let snap = try session.adjustment(.move,from:.zero,to:Vec2(43,37),snap:.grid16)
    near(snap.delta,Vec2(40,40))
    let final = try session.adjustment(.move,from:.zero,to:Vec2(48,32),snap:.off)
    for x in 1...8 {
        let next = try session.preview(.init(delta:Vec2(Double(x)*6,Double(x)*4)))
        check(next.layer(amber)?.anim.x.value(at:1) == Double(x)*6 && session.project == source)
    }
    try session.finish(final)
    let pivot = Vec2(168,152)
    let turned = try session.adjustment(.rotate,from:pivot+Vec2(40,0),to:pivot+Vec2(1,40),snap:.angle15)
    check(turned.angle == 90)
    try session.finish(turned)
    let scaled = try session.adjustment(.scale,from:pivot+Vec2(40,0),to:pivot+Vec2(50,0),snap:.off)
    check(scaled.scale == 1.25)
    try session.finish(scaled)
    check(vm.project == source && vm.writes == 0 && MarqueeFixture.matches(session.project))
    check(try session.stage.hits(from:Vec2(155,280),to:Vec2(180,319),rule:.crossing) == [blue])
    check(try session.stage.hits(from:Vec2(231,108),to:Vec2(245,125),rule:.crossing).isEmpty)
    vm.revision += 1
    reject { try vm.commitMarquee(session) }
    vm.revision -= 1; vm.currentTime = 0
    reject { try vm.commitMarquee(session) }
    vm.currentTime = 1
    let old = vm.documentEpoch; vm.documentEpoch = UUID()
    reject { try vm.commitMarquee(session) }
    vm.documentEpoch = old
    check(!vm.history.canUndo)
    try vm.commitMarquee(session)
    check(vm.project == session.project && vm.history.undoStack.count == 1 && vm.writes == 1 && vm.selected == amber)
    check(vm.project.layers.dropFirst(2) == source.layers.dropFirst(2))
    check(vm.history.undo(current:vm.project,time:1)?.0 == source && vm.history.redo(current:source,time:1)?.0 == session.project)
    let restored = try MarqueeFixture.save(vm.project,to:out,as:"L06-Marquee")
    check(restored == vm.project && MarqueeFixture.matches(restored))
    try session.reset()
    check(session.project == source && session.pick == preserved)
    print("PASS L06 REOPEN: editable native .animuse-pack → restored pivot/keys at frame 24; original three witness layers unchanged.")
    var protected = source
    protected.layers[1].anim.x.muted = true
    let preview = try LayerMarquee.Session(project:protected,epoch:UUID(),revision:0,time:1,pick:preserved)
    reject { _ = try preview.preview(final) }
    protected = source
    protected.layers[1].smartChannels = [.init(driver:UUID(),property:.layerX,stops:[])]
    let driven = try LayerMarquee.Session(project:protected,epoch:UUID(),revision:0,time:1,pick:preserved)
    reject { _ = try driven.preview(final) }
    var host = Project(name:"舞台")
    host.canvasWidth = 640; host.canvasHeight = 360
    let local = square("本机图层",Vec2(88,77),"#449988"); host.layers = [local]
    try LinkedScenes.attach(source:source,sourceID:"lights",hostID:"host",to:&host)
    let linked = try LayerMarquee.Stage(host,time:0).hits(from:a,to:b,rule:.inside)
    let protectedSession = try LayerMarquee.Session(project:host,epoch:UUID(),revision:0,time:0,pick:.init(linked))
    reject { _ = try protectedSession.preview(final) }
    check(protectedSession.project == host)
    var ring = Project(name:"镂空")
    let outer = Shapes.polygon([Vec2(10,10),Vec2(110,10),Vec2(110,110),Vec2(10,110)])
    let inner = Shapes.polygon([Vec2(40,40),Vec2(40,80),Vec2(80,80),Vec2(80,40)])
    let donut = VectorArt(shapes:[VectorShape(fillHex:"#082B43",commands:outer+inner)])
    var annulus = Layer(name:"圆环",kind:.vector,order:1,art:donut,bounds:donut.bounds)
    annulus.anim.x.keys = [Keyframe(time:0,value:0),Keyframe(time:1,value:200)]
    let bottom = square("透过环孔",Vec2(60,60),"#FFCC77")
    ring.layers = [annulus,bottom]
    let test = try LayerMarquee.Stage(ring,time:0)
    check(try test.hits(from:Vec2(50,50),to:Vec2(70,70),rule:.crossing) == [bottom.id])
    check(try test.hits(from:Vec2(38,60),to:Vec2(38,60),rule:.crossing,firstOnly:true) == [annulus.id])
    let moved = try LayerMarquee.Stage(ring,time:1)
    check(try moved.hits(from:Vec2(20,20),to:Vec2(30,30),rule:.crossing).isEmpty)
    check(try moved.hits(from:Vec2(220,20),to:Vec2(230,30),rule:.crossing) == [annulus.id])
    reject { _ = try stage.hits(from:a,to:a,rule:.inside) }
    reject { _ = try stage.hits(from:a,to:Vec2(.nan,0),rule:.inside) }
    reject { _ = try LayerMarquee.Stage(source,time:.infinity) }
    print("PASS L06 EDIT: contained/crossing/tap, hidden layers, holes, stable pivot, live previews, snapped rotate + drag + scale, one undo, protected and stale rejection.")
}
try marqueeChecks()
