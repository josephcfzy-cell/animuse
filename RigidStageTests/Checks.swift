
var assertions = 0
func check(_ ok: Bool, _ message: String) {
    guard ok else { fatalError("Physics: " + message) }
    assertions += 1
}
func close(_ x: Double,_ y: Double,_ eps: Double = 1e-6) -> Bool { abs(x-y) <= eps }
let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
func art(_ name: String,_ center: Vec2,_ half: Vec2, _ color: String, circle: Bool = true) -> Layer {
    let bounds = Rect(center:center,size:2*half)
    let path = circle ? Shapes.circle(center:center,r:half.x) : Shapes.rect(bounds)
    let picture = VectorArt(shapes:[VectorShape(fillHex:color,commands:path)])
    return Layer(name:name,kind:.vector,art:picture,pivot:center,bounds:bounds)
}
func stage(_ layers: [Layer]) -> Project {
    var p = Project(name:"折光 · 刚体舞台")
    p.canvasWidth = 480; p.canvasHeight = 270; p.duration = 4; p.fps = 24
    p.layers = layers
    for i in p.layers.indices { p.layers[i].order = i }
    return p
}
func center(_ p:Project,_ i:Int,_ f:Int) -> Vec2 {
    let l = p.layers[i]
    let pose = Pose(project:p,time:p.frameClock.seconds(f))
    return pose.layerTransform[l.id]!.apply(l.bounds.center)
}
func rejected(_ source: Project, _ settings: RigidStage.Settings, _ name:String) {
    var p = source
    do { _ = try RigidStage.bake(settings,in:&p); check(false,"accepted " + name) }
    catch { check(p == source,"atomic rejection " + name) }
}
do {
    // Fixed anchor, initially taut moving mass. A central link doesn't
    // torque the body; RATTLE should not artificially damp an unforced orbit.
    let a = art("锚",Vec2(240,130),Vec2(6,6),"#FF7777")
    let b = art("球",Vec2(320,130),Vec2(6,6),"#00FFFF")
    let obstacle = art("未选中",Vec2(30,20),Vec2(6,6),"#FFFFFF")
    let source = stage([obstacle,b,a])
    var s = RigidStage.Settings(first:0,last:72,gravity:0,restitution:0,friction:0,
        bodies:[.init(id:a.id,mass:0),.init(id:b.id,velocity:Vec2(0,80)),
                .init(id:obstacle.id,mass:0)],link:.rod)
    for mode in [RigidStage.Link.rod,.rope] {
        s.link = mode
        var p = source
        let report = try RigidStage.bake(s,in:&p)
        check(report.summary.contains(mode.title) && report.summary.contains("锚 ↔ 球"),"review uses request order")
        check(p.layers[0] == source.layers[0] && p.layers[2] == source.layers[2],"fixed layers unchanged")
        for f in 0...72 {
            let t = p.frameClock.seconds(f)
            let actual = center(p,1,f)-center(p,2,f)
            check(close(actual.length,80),"radius along every sampled frame")
            check(actual.distance(to:Vec2(80*cos(t),80*sin(t))) < 0.004,"orbital phase vs continuum")
        }
        check(try ProjectFile.decode(JSONEncoder().encode(p)) == p,"linked keys reopen")
    }
    for index in [1,2] {
        var driven = source
        driven.layers[index].anim.x.setKey(time:0,value:0)
        driven.layers[index].anim.x.keys[0].motion = .noise(amplitude:8,frequency:2,seed:3)
        try ProjectFile.validate(driven)
        for mode in [RigidStage.Link.rod,.rope,.free] {
            s.link = mode
            rejected(driven,s,index == 2 ? "moving fixed anchor via terminal noise" : "preserve driven seam")
        }
    }
    s.link = .rope
    s.bodies[1].velocity = Vec2(-40,0); s.last = 24
    var slack = source
    _ = try RigidStage.bake(s,in:&slack)
    check(close(center(slack,1,24).x,280),"rope cannot push a receding body")
    s.link = .rod
    rejected(source,s,"radial-only frozen rod has no movement to write")
    s.bodies.swapAt(1,2)
    rejected(source,s,"both selected endpoints fixed even with a third moving body")
    s.bodies = [.init(id:b.id,velocity:Vec2(0,80))]
    rejected(source,s,"missing second endpoint")
}
do {
    // Unequal masses share momentum, not speed.
    let a = art("轻",Vec2(100,90),Vec2(8,8),"#FF7777")
    let b = art("重",Vec2(180,90),Vec2(8,8),"#00FFFF")
    let base = stage([b,a])
    var s = RigidStage.Settings(first:0,last:24,gravity:0,restitution:0,friction:0,
        bodies:[.init(id:a.id,velocity:Vec2(80,0)),.init(id:b.id,mass:3)],link:.rod)
    var p = base
    _ = try RigidStage.bake(s,in:&p)
    for f in 0...24 {
        let delta = 20*p.frameClock.seconds(f)
        check(close(center(p,0,f).x,180+delta) && close(center(p,1,f).x,100+delta),"momentum and distance")
    }
    // A linked equal-mass pair should rebound as a unit instead of losing
    // all energy when only the leading disk touches a static obstacle.
    let stop = art("挡板",Vec2(258,90),Vec2(10,20),"#00FFFF",circle:false)
    var impact = stage([stop,b,a])
    s.bodies = [.init(id:a.id,velocity:Vec2(120,0)),.init(id:b.id,velocity:Vec2(120,0)),
                .init(id:stop.id,proxy:.box,mass:0)]
    s.restitution = 1
    let hit = try RigidStage.bake(s,in:&impact)
    check(hit.impacts == 1,"one axial impact with the stop")
    check(close(center(impact,2,24).x,100,0.001) && close(center(impact,1,24).x,180,0.001),
          "elastic stop reverses both linked velocities")
    // A shortening rope stays slack until the moving end returns to the
    // original span under gravity, then it arrests outward velocity.
    let hook = art("固定",Vec2(100,40),Vec2(8,8),"#FF7777")
    let bob = art("重锤",Vec2(100,140),Vec2(8,8),"#00FFFF")
    p = stage([hook,bob])
    s.link = .rope; s.gravity = 160; s.last = 48
    s.bodies = [.init(id:hook.id,mass:0),.init(id:bob.id,velocity:Vec2(0,-80))]
    _ = try RigidStage.bake(s,in:&p)
    for f in 0...48 {
        let t = min(1.0,p.frameClock.seconds(f))
        check(close(center(p,1,f).y,140+80*t*(t-1)),"slack, gravitational return and capture")
    }
}
let r = Vec2(30,30)
let red = art("朱砂",Vec2(90,100),r,"#FD604F")
let gold = art("琥珀",Vec2(210,100),r,"#FFC752")
let base = stage([red,gold])
let headOn = RigidStage.Settings(first:0,last:24,wind:0,gravity:0,restitution:1,friction:0,
    bodies:[.init(id:red.id,velocity:Vec2(120,0)),.init(id:gold.id)])
do {
    // Independent contact time and velocities for two bodies on one axis.
    for mass in [1.0,2.0,4.0] {
        var p = base, s = headOn
        s.bodies[1].mass = mass
        let report = try RigidStage.bake(s,in:&p)
        check(report.moving == 2 && report.frames == 25 && report.impacts == 1,"one pair, one impact")
        // Momentum exchange averaged over one 24fps output interval.
        let expectedLoad = 240*mass/(1+mass)*24
        check(close(report.peakNormalLoad?.value ?? -1,expectedLoad,1e-6) &&
              report.peakNormalLoad?.layerID == red.id && report.peakFrictionLoad == nil,
              "normal load reports one body's impulse, not twice the pair impulse")
        let a = 120*(1-mass)/(1+mass), b = 240/(1+mass)
        for f in 0...24 {
            let t = Double(f)/24, after = max(0,t-0.5)
            check(close(center(p,0,f).x,90+120*min(0.5,t)+a*after),"mass exchange A")
            check(close(center(p,1,f).x,210+b*after),"mass exchange B")
        }
        var reverse = base
        s.bodies.reverse()
        try RigidStage.bake(s,in:&reverse)
        for f in (0...24).reversed() {
            check(center(p,0,f) == center(reverse,0,f) && center(p,1,f) == center(reverse,1,f),"seek and order independent")
        }
    }
}
do {
    // Axis-aligned box, circle and fixed post contacts in both pair orders.
    for a in RigidStage.Proxy.allCases {
        for b in RigidStage.Proxy.allCases {
            for flip in [false,true] {
                var p = base, s = headOn
                s.bodies[0].proxy = a; s.bodies[1].proxy = b; s.bodies[1].mass = 0
                if flip { p.layers.reverse() }
                try RigidStage.bake(s,in:&p)
                check(close(center(p,flip ? 1:0,24).x,90),"elastic reflection \(a)/\(b)")
                check(p.layer(gold.id) == base.layer(gold.id),"fixed artwork untouched")
            }
        }
    }
    var p = base, s = headOn
    s.bodies[1].proxy = .box; s.bodies[1].mass = 0
    p.layers[0].bounds = red.bounds.offsetBy(Vec2(0,-55))
    try RigidStage.bake(s,in:&p)
    check(center(p,0,24).y < 45,"glancing round corner, not a square approximation")
}
do {
    // A 45-degree thin obstacle must reflect on its true face,
    // not on the top of its large axis-aligned bounding rectangle.
    let disk = art("圆",Vec2(240,70),Vec2(8,8),"#FFFFFF")
    var slope = art("斜台",Vec2(240,135),Vec2(70,5),"#44BBCC",circle:false)
    slope.anim.rotation.setKey(time:0,value:45)
    let source = stage([disk,slope])
    var oriented = source
    var s = RigidStage.Settings(first:0,last:24,wind:0,gravity:0,restitution:1,friction:0,
        bodies:[.init(id:disk.id,velocity:Vec2(0,100)),.init(id:slope.id,proxy:.orientedBox,mass:0)])
    let report = try RigidStage.bake(s,in:&oriented)
    check(report.impacts == 1 && center(oriented,0,24).x > 275,"tilted face redirects incoming vertical velocity horizontally")
    check(abs(center(oriented,0,24).y-(135-13*sqrt(2))) < 1.1,"correct disk-to-rotated-face contact")
    check(oriented.layers[1] == source.layers[1],"fixed slope stays unchanged")
    var legacy = source
    s.bodies[1].proxy = .box
    _ = try RigidStage.bake(s,in:&legacy)
    check(abs(center(legacy,0,24).x-240) < 1e-6,"legacy AABB mode preserved")
    // Parallel narrow boxes with overlapping AABBs but separated normal
    // intervals: SAT must accept the initial non-overlapping geometry.
    var a = art("窄板A",Vec2(180,100),Vec2(50,4),"#FFFFFF",circle:false)
    var b = art("窄板B",Vec2(165,115),Vec2(50,4),"#FFFFFF",circle:false)
    a.anim.rotation.setKey(time:0,value:45); b.anim.rotation.setKey(time:0,value:45)
    var parallel = stage([a,b])
    let parallelBefore = parallel
    let travel = Vec2(24,24)
    s = .init(first:0,last:24,wind:0,gravity:0,restitution:1,friction:0,
              bodies:[.init(id:a.id,proxy:.orientedBox,velocity:travel),.init(id:b.id,proxy:.orientedBox,mass:0)])
    let pass = try RigidStage.bake(s,in:&parallel)
    check(pass.impacts == 0 && center(parallel,0,24).distance(to:Vec2(204,124)) < 1e-6,"parallel tilted plates pass without false collision")
    check(parallel.layers[0].anim.rotation == parallelBefore.layers[0].anim.rotation,"translation-only oriented proxy keeps authored angle")
    var overlap = parallelBefore
    overlap.layers[1].anim.x.setKey(time:0,value:15)
    overlap.layers[1].anim.y.setKey(time:0,value:-15)
    rejected(overlap,s,"true oriented-box overlap")
    check(try ProjectFile.decode(JSONEncoder().encode(oriented)) == oriented,"oriented collision keys reopen")
}
do {
    let block = art("旋转块",Vec2(240,135),Vec2(30,12),"#FF8844",circle:false)
    var p = stage([block])
    let s = RigidStage.Settings(first:0,last:24,wind:0,gravity:0,restitution:1,friction:0,
        bodies:[.init(id:block.id,proxy:.rotatingBox,spin:180)],rolling:true)
    let report = try RigidStage.bake(s,in:&p)
    check(report.rotationKeys == 25 && report.impacts == 0,"free rectangular spin produces editable rotation")
    for f in 0...24 {
        check(close(p.layers[0].anim.rotation.value(at:p.frameClock.seconds(f)),Double(f)*7.5),"rectangular free spin")
        check(center(p,0,f).distance(to:Vec2(240,135)) < 1e-6,"center remains fixed during spin")
    }
    // A disk hits an off-centre face: transfer angular momentum to the box.
    let disk = art("撞球",Vec2(150,127),Vec2(8,8),"#FFFFFF")
    let base = stage([disk,block])
    var impact = base
    let hit = RigidStage.Settings(first:0,last:24,wind:0,gravity:0,restitution:0.6,friction:0,
        bodies:[.init(id:disk.id,velocity:Vec2(120,0)),.init(id:block.id,proxy:.rotatingBox,mass:2)],rolling:true)
    let contact = try RigidStage.bake(hit,in:&impact)
    check(contact.impacts >= 1 && abs(impact.layers[1].anim.rotation.value(at:1)) > 0.1,"off-centre normal impulse rotates block")
    var old = base, legacy = hit
    legacy.bodies[1].proxy = .orientedBox
    _ = try RigidStage.bake(legacy,in:&old)
    check(old.layers[1].anim.rotation == base.layers[1].anim.rotation,"fixed-angle proxy remains compatible")
    var reversed = base, reversedSettings = hit
    reversedSettings.bodies.reverse()
    _ = try RigidStage.bake(reversedSettings,in:&reversed)
    check(reversed.layers[1].anim.rotation.keys.map(\.value) == impact.layers[1].anim.rotation.keys.map(\.value),"selection-independent angular bake")
    check(try ProjectFile.decode(JSONEncoder().encode(impact)) == impact,"angular collision keys reopen")
}
do {
    // A parallel but offset shelf has a contact interval containing the
    // block's centre. The old midpoint-only impulse spun this block.
    let block = art("宽块",Vec2(240,90),Vec2(30,12),"#FF8844",circle:false)
    let shelf = art("偏置悬台",Vec2(210,150),Vec2(40,5),"#44BBCC",circle:false)
    let source = stage([block,shelf])
    let settings = RigidStage.Settings(first:0,last:24,wind:0,gravity:0,restitution:1,friction:0,
        bodies:[.init(id:block.id,proxy:.rotatingBox,velocity:Vec2(0,100)),
                .init(id:shelf.id,proxy:.orientedBox,mass:0)],rolling:true)
    for reversed in [false,true] {
        var p = source, s = settings
        if reversed { p.layers.reverse(); s.bodies.reverse() }
        let report = try RigidStage.bake(s,in:&p)
        let i = p.layerIndex(block.id)!
        check(report.impacts == 1,"parallel face manifold reports one impact")
        for f in 0...24 {
            let t = Double(f)/24
            let expected = 90+100*min(t,0.43)-100*max(0,t-0.43)
            check(abs(center(p,i,f).y-expected) < 1.0,"face impact follows elastic vertical trajectory")
            check(close(center(p,i,f).x,240),"face impulse leaves horizontal motion unchanged")
            check(abs(p.layers[i].anim.rotation.value(at:p.frameClock.seconds(f))) < 1e-6,
                  "two support endpoints cancel torque even on an offset shelf")
        }
        check(p.layer(shelf.id) == source.layer(shelf.id),"fixed shelf unchanged")
    }
    // Analytic complementarity oracles: both active, one lifts, all lift,
    // and a singular effective-mass matrix that requires fallback.
    if let (a,b) = RigidStage.pairedNormalImpulses(k00:2,k01:0.5,k11:2,rhs0:5,rhs1:5) {
        check(close(a,2) && close(b,2),"two active endpoint impulses")
    } else { check(false,"valid pair rejected") }
    if let (a,b) = RigidStage.pairedNormalImpulses(k00:2,k01:0.5,k11:2,rhs0:4,rhs1:-1) {
        check(close(a,2) && b == 0,"separating endpoint receives no tensile impulse")
    } else { check(false,"valid one-contact solution rejected") }
    if let (a,b) = RigidStage.pairedNormalImpulses(k00:2,k01:0.5,k11:2,rhs0:-1,rhs1:-2) {
        check(a == 0 && b == 0,"two separating contacts receive no impulse")
    } else { check(false,"valid separating pair rejected") }
    check(RigidStage.pairedNormalImpulses(k00:1,k01:1,k11:1,rhs0:2,rhs1:2) == nil,
          "singular pair uses legacy single-contact fallback")
}
do {
    let tiny = art("快球",Vec2(40,120),Vec2(2,2),"#FFC752")
    let block = art("薄墙",Vec2(164,120),Vec2(2,40),"#45CACB",circle:false)
    var p = stage([tiny,block])
    p.fps = 10
    let s = RigidStage.Settings(first:0,last:1,gravity:0,restitution:1,friction:0,
        bodies:[.init(id:tiny.id,velocity:Vec2(2048,0)),.init(id:block.id,proxy:.box,mass:0)])
    let report = try RigidStage.bake(s,in:&p)
    check(report.steps > 240 && report.impacts == 1 && (74...77).contains(center(p,0,1).x),"thin-wall high-speed reflection")
}
do {
    // Open staging permits exits and entrances without invisible side walls.
    let body = art("飞球",Vec2(440,220),Vec2(10,10),"#FFFFFF")
    let original = stage([body])
    var settings = RigidStage.Settings(first:0,last:24,wind:0,gravity:0,restitution:1,friction:0,
        bodies:[.init(id:body.id,velocity:Vec2(120,80))])
    var closed = original
    _ = try RigidStage.bake(settings,in:&closed)
    check(center(closed,0,24).x <= 470 && center(closed,0,24).y <= 260,"closed walls remain default")
    settings.boundary = .floor
    var floor = original
    _ = try RigidStage.bake(settings,in:&floor)
    check(close(center(floor,0,24).x,560) && center(floor,0,24).y < 260,"floor only reflects bottom")
    settings.boundary = .open
    var open = original
    let report = try RigidStage.bake(settings,in:&open)
    check(report.impacts == 0 && center(open,0,24).distance(to:Vec2(560,300)) < 1e-6,"open stage follows free flight")
    check(try ProjectFile.decode(JSONEncoder().encode(open)) == open,"offscreen keys reopen")
    let entry = art("入画",Vec2(-40,80),Vec2(10,10),"#FFFFFF")
    let offscreen = stage([entry])
    settings.bodies = [.init(id:entry.id,velocity:Vec2(120,0))]
    var entered = offscreen
    _ = try RigidStage.bake(settings,in:&entered)
    check(close(center(entered,0,24).x,80),"open stage permits offscreen start")
    settings.boundary = .closed
    rejected(offscreen,settings,"closed wall rejects offscreen start")
    settings = headOn
    settings.boundary = .open
    var pair = base
    let hit = try RigidStage.bake(settings,in:&pair)
    check(hit.impacts == 1 && close(center(pair,1,24).x,270),"open stage retains body collisions")
}
do {
    // Sustained support produces a nonzero frame-average load even though
    // gravity micro-contacts are intentionally not counted as hard impacts.
    let body = art("支撑块",Vec2(120,260),Vec2(10,10),"#FFFFFF",circle:false)
    let source = stage([body])
    var p = source
    let s = RigidStage.Settings(first:0,last:24,wind:0,gravity:120,restitution:0,friction:0,
        bodies:[.init(id:body.id,proxy:.rotatingBox,mass:2,velocity:Vec2(40,0))],rolling:true)
    let report = try RigidStage.bake(s,in:&p)
    check(report.impacts == 0 && report.firstImpact == nil,"resting contact is not an impact")
    check(close(report.peakNormalLoad?.value ?? -1,240,1e-6) &&
          report.peakNormalLoad?.layerID == body.id && (1...24).contains(report.peakNormalLoad?.frame ?? 0),
          "support load equals mass times gravity in stage units")
    check(report.peakFrictionLoad == nil,"frictionless support has no tangential load")
    check(report.summary.contains("帧均接触载荷峰值"),"shared UI and Agent summary exposes load")
    for f in 0...24 {
        check(close(center(p,0,f).y,260) && close(center(p,0,f).x,120+40*Double(f)/24),
              "support diagnostics do not change the baked trajectory")
    }
    var free = source, open = s
    open.boundary = .open
    let noContact = try RigidStage.bake(open,in:&free)
    check(noContact.peakNormalLoad == nil && noContact.peakFrictionLoad == nil,
          "free flight has no contact load")
}
do {
    // With gravity the wall gives a tangential friction impulse as well.
    var a = base, b = base, s = headOn
    s.bodies = [.init(id:red.id,velocity:Vec2(100,280))]
    s.friction = 0; s.restitution = 0.5
    try RigidStage.bake(s,in:&a)
    s.friction = 0.5
    let frictionReport = try RigidStage.bake(s,in:&b)
    check((frictionReport.peakFrictionLoad?.value ?? 0) > 0,"sliding reports tangential load")
    check(close(center(a,0,24).x,190) && center(b,0,24).x < 142,"sliding friction")
    check(abs(center(b,0,24).y-170) < 1.2,"wall restitution")
}
do {
    // Rotation without translation is also a real change. Check signed
    // angular units, exact fractional clock and preserved pre-roll.
    for spin in [-180.0,180.0] {
        var p = base
        try p.setFrameRate(numerator:30_000,denominator:1001)
        p.layers[0].anim.rotation.setKey(time:0,value:17)
        let before = p
        let s = RigidStage.Settings(first:3,last:33,wind:0,gravity:0,restitution:1,friction:0,
            bodies:[.init(id:red.id,spin:spin)],rolling:true)
        let report = try RigidStage.bake(s,in:&p)
        check(report.rotationKeys == 31 && report.impacts == 0,"pure spin records rotation")
        for f in 0...33 {
            let t = p.frameClock.seconds(f)
            let expected = 17 + spin*p.frameClock.seconds(max(0,f-3))
            check(close(p.layers[0].anim.rotation.value(at:t),expected),"exact signed angular speed")
            check(center(p,0,f).distance(to:center(before,0,f)) < 1e-6,"center stays fixed")
        }
        check(try ProjectFile.decode(JSONEncoder().encode(p)) == p,"spin keys reopen")
        var invalid = s
        invalid.rolling = false; rejected(before,invalid,"spin without rolling")
        invalid = s; invalid.bodies[0].proxy = .box; rejected(before,invalid,"box spin")
        invalid = s; invalid.bodies[0].spin = 3601; rejected(before,invalid,"spin bound")
        invalid = s; invalid.bodies[0].mass = 0; rejected(before,invalid,"fixed spin")
    }
}
do {
    var p = base
    try p.setFrameRate(numerator:30_000,denominator:1001)
    var firstKey = Keyframe(time:p.frameClock.seconds(9),value:3,easing:.easeOut)
    firstKey.editorialLabel = .blue
    p.layers[0].anim.x.keys = [Keyframe(time:0,value:-6,easing:.easeInOut),firstKey]
    let prior = p
    let s = RigidStage.Settings(first:9,last:38,wind:24,gravity:92,bodies:[.init(id:red.id,velocity:Vec2(15,-10))])
    try RigidStage.bake(s,in:&p)
    let seam = p.layers[0].anim.x.keys[1]
    check(seam.editorialLabel == .blue && seam.id == firstKey.id && seam.easing == .linear,"retained key identity with new outgoing slope")
    for f in 0...9 { check(center(p,0,f) == center(prior,0,f),"pre-roll untouched") }
    for f in 9...38 {
        let t = p.frameClock.seconds(f-9)
        check(p.layers[0].anim.y.keys[f-9].time == Double(f)*1001/30_000,"exact NTSC sampling")
        let x = 93+15*t+12*t*t, y = 100-10*t+46*t*t
        check(center(p,0,f).distance(to:Vec2(x,y)) < 1e-6,"fractional free-flight oracle")
    }
    check(center(p,0,38) == center(p,0,90),"hold final pose")
}
do {
    var s = headOn
    s.bodies[0].id = gold.id; rejected(base,s,"duplicate")
    s = headOn; s.last = 96; rejected(base,s,"past end")
    s = headOn; s.last = Int.max; rejected(base,s,"overflow")
    s = headOn; s.first = Int.min; rejected(base,s,"negative")
    s = headOn; s.bodies[0].mass = .infinity; rejected(base,s,"invalid mass")
    s = headOn; s.bodies[0].mass = 0; rejected(base,s,"fixed body with velocity")
    s = headOn; s.bodies[0].velocity = .zero; rejected(base,s,"no motion")
    s = headOn; s.wind = .nan; rejected(base,s,"invalid wind")
    s = headOn; s.friction = -1; rejected(base,s,"negative friction")
    s = headOn; s.restitution = 2; rejected(base,s,"superelastic")
    var p = base
    p.layers[1].anim.x.setKey(time:1,value:0); rejected(p,headOn,"future channel")
    p = base; p.layers[0].anim.x.muted = true; rejected(p,headOn,"muted")
    p = base; p.layers[0].parentID = gold.id; rejected(p,headOn,"child")
    p = base; p.layers[0].boundBoneIDs = [UUID()]; rejected(p,headOn,"skin")
    p = base; p.layers[0].bounds = gold.bounds; rejected(p,headOn,"penetration")
    p = base; p.layers[0].bounds = red.bounds.offsetBy(Vec2(-80,0)); rejected(p,headOn,"out-of-bounds")
    p = base; p.layers[1].anim.scaleX.setKey(time:1,value:3); rejected(p,headOn,"changing extent")
    p = base; p.layers[1].anim.x.keys = [.init(time:0,value:.nan)]
    do { _ = try RigidStage.bake(headOn,in:&p); check(false,"nonfinite track") }
    catch { check(p.layers[0] == base.layers[0] && p.layers[1].anim.x.keys.first?.value.isNaN == true,"invalid remains untouched") }
}
do {
    let a = art("赤球",Vec2(74,64),Vec2(18,18),"#FD604F")
    let b = art("金球",Vec2(244,64),Vec2(18,18),"#FFC752")
    let c = art("青块",Vec2(396,68),Vec2(14,14),"#48D9EC",circle:false)
    let shelf = art("悬台",Vec2(370,170),Vec2(79,7),"#56CFA4",circle:false)
    let backdrop = art("夜幕",Vec2(240,135),Vec2(240,135),"#132238",circle:false)
    let p = stage([backdrop,shelf,a,b,c])
    let s = RigidStage.Settings(first:0,last:95,wind:0,gravity:160,restitution:0.78,friction:0.05,
        bodies:[.init(id:a.id,velocity:Vec2(120,0)),.init(id:b.id,velocity:Vec2(-46,0)),
                .init(id:c.id,proxy:.box,mass:2,velocity:Vec2(-20,50)),.init(id:shelf.id,proxy:.box,mass:0)])
    let vm = AppModel()
    vm.project = p
    let review = try PhysicsProposal.rigid(s,in:p,epoch:vm.documentEpoch,revision:vm.revision)
    check(vm.revision == 0 && vm.project == p && !vm.history.canUndo,"preview untouched")
    let good = vm.documentEpoch
    vm.documentEpoch = UUID()
    do { try vm.applyPhysics(review); check(false,"stale epoch") } catch { check(vm.project == p,"epoch guard") }
    vm.documentEpoch = good; vm.revision = 1
    do { try vm.applyPhysics(review); check(false,"stale revision") } catch { check(vm.project == p,"revision guard") }
    vm.revision = 0; vm.project.name = "changed"
    do { try vm.applyPhysics(review); check(false,"changed scene") } catch { check(!vm.history.canUndo,"project guard") }
    vm.project = p
    try vm.applyPhysics(review)
    check(vm.revision == 1 && vm.pauses == 1 && vm.project == review.proposed && vm.history.undoStack.count == 1,"commit displayed proposal once")
    let changed = vm.project
    let undo = vm.history.undo(current:vm.project,time:0)
    check(undo?.0 == p,"undo all channels")
    check(vm.history.redo(current:p,time:0)?.0 == changed,"redo without re-simulation")
    let file = out.appendingPathComponent("Refract.animuse-pack")
    try ProjectPack.save(p,audioURL:nil,to:out.appendingPathComponent("Refract-Before.animuse-pack"))
    try ProjectPack.save(changed,audioURL:nil,to:file)
    let restored = try ProjectPack.load(Data(contentsOf:file)).0
    check(restored == changed && restored.layers[1] == p.layers[1],"pack and fixed layer")
    var table = ""
    for f in 0..<96 {
        let positions = (2...4).map { center(restored,$0,f) }
        check(positions[0].distance(to:positions[1]) >= 36-0.03,"no circle overlap")
        for (index,q) in positions.enumerated() {
            let extent = index < 2 ? 18.0 : 14
            check(q.x >= extent-0.03 && q.y >= extent-0.03 && q.x <= 480-extent+0.03 && q.y <= 270-extent+0.03,"closed stage")
            table += "\(f)\t\(index)\t\(q.x)\t\(q.y)\n"
        }
    }
    print(review.summary)
    try table.write(to:out.appendingPathComponent("Pose.tsv"),atomically:true,encoding:.utf8)
    try HTMExport.encode(project:restored,audio:nil,options:.init(fps:restored.fps)).write(to:out.appendingPathComponent("Refract.html"),atomically:true,encoding:.utf8)
    var editable = restored
    editable.layers[2].anim.x.setKey(time:1,value:50,easing:.linear)
    check(close(center(editable,2,24).x,124),"manual single-frame edit")
}
print("PASS RigidStage: \(assertions) checks, original controller, Pose, preview, 96-frame native pack")
