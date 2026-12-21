
func driverScene() -> Project {
    var a = Bone(name:"主动",head:Vec2(90,65),length:48)
    let b = Bone(name:"跟随",head:Vec2(90,196),length:48)
    for channel in BoneProperty.allCases {
        let origin = a.anim[channel].defaultValue
        let change: [BoneProperty: Double] = [.rotation:20,.x:140,.y:-23,.scaleX:0.5,.scaleY:-0.3]
        var track = a.anim[channel]
        for (f,u) in [(0,0.0),(6,0.0),(18,1.0),(41,1.0),(55,0.2),(72,0.7),(95,0.0)] {
            track.setKey(time:Double(f)/24,value:origin+u*change[channel]!,easing:.linear)
        }
        a.anim[channel] = track
    }
    let background = art("深空",Vec2(240,135),Vec2(240,135),"#132238",circle:false)
    var p = stage([background])
    p.name = "余波 · 骨骼弹性"
    p.bones = [a,b]
    for (id,bone) in p.bones.enumerated() {
        let center = bone.head + Vec2(24,0)
        let main = art(bone.name,center,Vec2(29,9),id == 0 ? "#FD604F" : "#48D9EC",circle:false)
        var body = main
        body.boundBoneIDs = [bone.id]; body.bindingMode = .rigid; body.order = id+1
        p.layers.append(body)
    }
    return p
}
let springBase = driverScene()
let src = springBase.bones[0].id, dst = springBase.bones[1].id
let dynamic = SpringFollow.Settings(source:src,follower:dst,mode:.all,first:0,last:95,
    delay:2,gain:1,mass:1,stiffness:144,damping:0.52,wind:0,gravity:180)
let startCount = assertions
func rejectSpring(_ p: Project,_ settings: SpringFollow.Settings,_ label: String) {
    var q = p
    do { try SpringFollow.bake(settings,in:&q); check(false,"accepted spring: " + label) }
    catch { check(q == p,"unchanged on spring rejection: " + label) }
}

do {
    var driven = springBase
    driven.bones[1].anim.x.setKey(time:0,value:0)
    driven.bones[1].anim.x.keys[0].motion = .noise(amplitude:5,frequency:2,seed:4)
    try ProjectFile.validate(driven)
    rejectSpring(driven,dynamic,"preserve the follower's authored terminal motion")
}
do {
    for delay in [-4,0,5] {
        for mode in SpringFollow.Mode.allCases {
            var s = dynamic, p = springBase
            try p.setFrameRate(numerator:24_000,denominator:1001)
            s.delay = delay; s.mode = mode; s.stiffness = 0; s.damping = 1; s.gravity = 0
            let old = p
            try SpringFollow.bake(s,in:&p)
            check(old.bones[0] == p.bones[0],"source not modified")
            for channel in BoneProperty.allCases {
                let track = p.bones[1].anim[channel]
                if !mode.channels.contains(channel) {
                    check(track == old.bones[1].anim[channel],"unselected channel retained")
                    continue
                }
                check(track.keys.count == 96,"frame-dense selected channels")
                for f in 0...95 {
                    let t = p.frameClock.seconds(max(0,f-delay))
                    let input = p.bones[0].anim[channel].value(at:min(t,p.duration))
                    check(track.keys[f].time == Double(f)*1001/24_000 && close(track.keys[f].value,input),"signed delay, exact NTSC key")
                }
            }
        }
    }
}
do {
    // Independent analytic free response under uniform gravity. The driver is
    // stationary, k=100, m=4, critical damping, ω=5. No integration drift.
    var s = dynamic
    s.mode = .position; s.mass = 4; s.stiffness = 100; s.damping = 1; s.wind = -40; s.gravity = 140
    var p = springBase
    p.bones[0].anim = BoneAnimation()
    try SpringFollow.bake(s,in:&p)
    for f in 0...95 {
        let t = p.frameClock.seconds(f)
        let response = (1-(1+5*t)*exp(-5*t))/25
        let m = Pose(project:p,time:t).boneWorld[dst]!
        let target = p.bones[1].head + Vec2(-40,140)*response
        check(m.translation.distance(to:target) < 1e-7,"critical damping analytic position")
    }
    for ratio in [0.0,0.5,1.0,2.0] {
        var q = springBase
        s.damping = ratio
        try SpringFollow.bake(s,in:&q)
        check(q.bones[1].anim.x.keys.allSatisfy { $0.value.isFinite },"damping branches")
    }
}
do {
    // A rectangular wind pulse has the difference of two step responses.
    // Use the closed form at each timestamp, independently of the substeps.
    for (num,den) in [(24,1),(24_000,1001),(30_000,1001)] {
        var p = springBase
        try p.setFrameRate(numerator:num,denominator:den)
        p.bones[0].anim = BoneAnimation()
        var s = dynamic
        s.mode = .position; s.first = 4; s.last = 46; s.delay = -7
        s.mass = 4; s.stiffness = 100; s.damping = 1; s.wind = -40; s.gravity = 140
        s.gusts = [.init(start:8,stop:14,extra:360),.init(start:14,stop:15,extra:-180),
                   .init(start:32,stop:46,extra:40)]
        let proposal = try PhysicsProposal.spring(s,in:p,epoch:UUID(),revision:0)
        check(proposal.preview == 14 && proposal.summary.contains("32 帧起，46 帧停"),"review stop + last gust")
        check(proposal.original == p && proposal.proposed.bones[0] == p.bones[0],"gust preview is non-mutating")
        let edited = proposal.proposed.bones[1].anim
        check(edited.x.keys.count == 43 && edited.y.keys.count == 43,"gust writes requested window")
        func step(_ frame:Int) -> Double {
            if frame <= 0 { return 0 }
            let t = Double(frame)*Double(den)/Double(num)
            return (1-(1+5*t)*exp(-5*t))/25
        }
        for f in 4...46 {
            let t = Double(f)*Double(den)/Double(num)
            let x = -40*step(f-4) + 360*(step(f-8)-step(f-14)) -
                    180*(step(f-14)-step(f-15)) + 40*(step(f-32)-step(f-46))
            check(close(edited.x.value(at:t),x,1e-7),"wind pulse analytic superposition")
            check(close(edited.y.value(at:t),140*step(f-4),1e-7),"wind never drives vertical channel")
        }
    }

    var s = dynamic
    s.first = 4; s.last = 24; s.wind = 100
    let gust = SpringFollow.Gust(start:6,stop:15,extra:350)
    for invalid in [
        [SpringFollow.Gust(start:3,stop:6,extra:1)],
        [.init(start:5,stop:5,extra:1)], [.init(start:10,stop:9,extra:1)],
        [.init(start:10,stop:25,extra:1)], [gust,.init(start:14,stop:18,extra:1)],
        [gust,.init(start:4,stop:5,extra:1)], [.init(start:4,stop:6,extra:4000)],
        [.init(start:6,stop:9,extra:0)], [.init(start:6,stop:9,extra:.nan)],
        [.init(start:4,stop:6,extra:-4100)]
    ] {
        s.gusts = invalid
        rejectSpring(springBase,s,"invalid pulse schedule")
    }
    s.gusts = (4..<12).map { .init(start:$0,stop:$0+1,extra:12) }
    check(s.valid,"eight adjacent single-frame gusts allowed")
    s.gusts.append(.init(start:12,stop:13,extra:12))
    rejectSpring(springBase,s,"too many gusts")
    s.gusts = [gust]; s.wind = 0; s.gravity = 0; s.mode = .rotation
    rejectSpring(springBase,s,"wind requires translation")
    s.mode = .position; s.stiffness = 0; s.damping = 1
    rejectSpring(springBase,s,"no gust in exact delay mode")
}
do {
    var s = dynamic, p = springBase
    s.source = dst; rejectSpring(p,s,"self")
    s = dynamic; s.delay = 97; rejectSpring(p,s,"delay")
    s = dynamic; s.stiffness = 0; rejectSpring(p,s,"inconsistent exact mode")
    s = dynamic; s.mode = .rotation; rejectSpring(p,s,"unused gravity")
    s = dynamic; s.mass = 0; rejectSpring(p,s,"zero mass")
    s = dynamic; s.gain = .infinity; rejectSpring(p,s,"invalid gain")
    s = dynamic; s.gravity = 0; p.bones[0].anim = .init(); rejectSpring(p,s,"stationary")
    p = springBase; p.bones[1].anim.y.setKey(time:3,value:6); rejectSpring(p,dynamic,"authored future")
    p = springBase; p.bones[1].anim.scaleX.muted = true; rejectSpring(p,dynamic,"muted")
    p = springBase; p.bones[1].isIKTarget = true; rejectSpring(p,dynamic,"IK target")
    p = springBase; p.bones[0].fkFollow = FKFollowSpec(source:dst,frames:1,mix:1); rejectSpring(p,dynamic,"feedback")
    p = springBase; p.bones[0].anim.scaleY.setKey(time:1,value:-0.5); rejectSpring(p,dynamic,"driver flips")
    p = springBase; p.bones[1].constraints = .init(minDeg:-10,maxDeg:5)
    try SpringFollow.bake(dynamic,in:&p)
    check(p.bones[1].anim.rotation.keys.allSatisfy { (-10...5).contains($0.value) },"rotation limits honored")
}
do {
    let vm = AppModel()
    vm.project = springBase
    let result = try PhysicsProposal.spring(dynamic,in:springBase,epoch:vm.documentEpoch,revision:0)
    check(vm.project == springBase && !vm.history.canUndo,"tentative spring only")
    try vm.applyPhysics(result)
    check(vm.project == result.proposed && vm.history.undoStack.count == 1,"editor one-step spring")
    let file = out.appendingPathComponent("Afterglow.animuse-pack")
    try ProjectPack.save(springBase,audioURL:nil,to:out.appendingPathComponent("Afterglow-Before.animuse-pack"))
    try ProjectPack.save(vm.project,audioURL:nil,to:file)
    let restored = try ProjectPack.load(Data(contentsOf:file)).0
    check(restored == vm.project && restored.bones[0] == springBase.bones[0],"spring pack roundtrip")
    check(vm.history.undo(current:restored,time:0)?.0 == springBase,"spring undo")
    check(vm.history.redo(current:springBase,time:0)?.0 == restored,"spring redo")
    var table = ""
    for f in 0...95 {
        let instant = restored.frameClock.seconds(f)
        let pose = Pose(project:restored,time:instant)
        for i in 0..<2 {
            let bone = restored.bones[i]
            let m = pose.boneWorld[bone.id]!
            let xy = m.apply(Vec2(24,0))
            let scaleX = hypot(m.a,m.b), scaleY = hypot(m.c,m.d)
            check(close(scaleX,bone.anim.scaleX.value(at:instant)) && close(scaleY,bone.anim.scaleY.value(at:instant)),"Pose scale")
            check(close(m.rotation*Angle.rad2deg,bone.anim.rotation.value(at:instant)),"Pose rotation")
            table += "\(f)\t\(i)\t\(xy.x)\t\(xy.y)\n"
        }
    }
    check(restored.bones[1].anim.x.keys[18].value < restored.bones[0].anim.x.value(at:restored.frameClock.seconds(18)) &&
          restored.bones[1].anim.x.keys.contains(where:{ $0.value > 140 }),"lag and overshoot")
    try table.write(to:out.appendingPathComponent("SpringPose.tsv"),atomically:true,encoding:.utf8)
    try HTMExport.encode(project:restored,audio:nil,options:.init(fps:restored.fps))
        .write(to:out.appendingPathComponent("Afterglow.html"),atomically:true,encoding:.utf8)
    print(result.summary)
}
print("PASS SpringFollow: \(assertions-startCount) checks, five channels, signed exact delay, gravity oracle and limits")
