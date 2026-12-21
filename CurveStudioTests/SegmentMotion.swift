// The same real native draft/controller as the touch preview. No replacement
// sampler, compiler flags, model, Metal or renderer stands in for Track.value.
do {
    let folder = out.appendingPathComponent("T09-Motion")
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    let source = try MotionFixture.project()
    let vm = AppModel(); vm.project = source
    let first = n
    for i in MotionFixture.indices.indices {
        let layer = source.layers[i], index = MotionFixture.indices[i]
        let row = TimelineChannel.layer(layer.id,.x)
        let selected = TimelineKey(row:row,keyID:layer.anim.x.keys[index].id)
        vm.selectedKeys = [selected]
        var draft = vm.startCurves(rows:[row],group:nil)
        check(draft.state.selected == [selected])
        let before = vm.project
        try draft.edit(MotionFixture.edits[i])
        check(vm.project == before && draft.state.project != before && draft.canUndo)
        draft.undo(); check(draft.state.project == before)
        draft.redo()
        try vm.commitCurves(draft,visible:[row])
        check(vm.project.layers[i].anim.x.keys.map(\.id) == layer.anim.x.keys.map(\.id))
        check(vm.project.layers[i].anim.x.keys.map(\.value) == layer.anim.x.keys.map(\.value))
    }
    let after = vm.project
    check(vm.history.undoStack.count == 3)
    var history = vm.history, rewind = after
    for _ in 0..<3 { rewind = history.undo(current:rewind,time:0)!.0 }
    check(rewind == source)
    for _ in 0..<3 { rewind = history.redo(current:rewind,time:0)!.0 }
    check(rewind == after)
    let smooth = after.layers[0].anim.x
    let cycle = after.layers[1].anim.x
    let noise = after.layers[2].anim.x
    func close(_ a:Double,_ b:Double,_ eps:Double = 1e-8) -> Bool { abs(a-b) <= eps }
    var neighbor = smooth
    neighbor.keys[0].value = 20
    check(!close(neighbor.value(at:1.3),smooth.value(at:1.3)))
    neighbor = smooth; neighbor.keys[3].value = 112
    check(!close(neighbor.value(at:1.7),smooth.value(at:1.7)))
    neighbor.keys[2].motion = .smooth
    let delta = 0.000001
    let incoming = (neighbor.value(at:2)-neighbor.value(at:2-delta))/delta
    let outgoing = (neighbor.value(at:2+delta)-neighbor.value(at:2))/delta
    check(close(incoming,outgoing,0.001))
    var irregular = smooth
    irregular.keys[0].time = 0.5; irregular.keys[3].time = 4
    let leftSlope = (irregular.value(at:1+delta)-irregular.value(at:1))/delta
    let rightSlope = (irregular.value(at:2)-irregular.value(at:2-delta))/delta
    check(close(leftSlope,4.5/(2.5/48+2/88),0.001))
    check(close(rightSlope,9/(5/88+4/8),0.001))
    for i in 0...4000 {
        let t = Double(i)/1000
        if t < 1 || t >= 2 {
            check(smooth.value(at:t) == source.layers[0].anim.x.value(at:t))
            check(noise.value(at:t) == source.layers[2].anim.x.value(at:t))
        } else {
            check((24...112).contains(smooth.value(at:t)))
            check((30...82).contains(noise.value(at:t)))
        }
        let original = source.layers[1].anim.x
        let lookup = t >= 2 && t < 3.75 ? 0.25+(t-2).truncatingRemainder(dividingBy:1) : t
        check(close(cycle.value(at:t),original.value(at:lookup)))
    }
    let owner = TimelineChannel.layer(after.layers[1].id,.x)
    let detail = TimelineGraphDraft(ref:.init(row:owner,keyID:cycle.keys[2].id),original:cycle.keys[2],track:cycle,title:"回指",fps:24)
    for pt in detail.points(value:cycle.keys[2].value) { check(close(pt.y,cycle.value(at:pt.x))) }
    check(detail.track.keys.count == 3)
    let digest = CurveStudio.inspect(after,at:2.125)
    for word in ["邻键平滑","回指循环","自定义噪声","种子73"] { check(digest.contains(word)) }
    var frozen = after
    let snapshot = TimelineEditing.freeze(.layer(frozen.layers[1].id),at:2.75,in:&frozen)
    check(snapshot.skipped > 0 && frozen.layers[1].anim.x == cycle)
    reject(after) { _ = try CurveStudio.holdFrames([owner],from:0,to:24,step:2,phase:0,in:&$0) }
    var changed = cycle
    changed.keys[1].value += 36
    check(changed.value(at:2.75) == 132 && changed.value(at:3.75) == 144)
    var end = cycle; end.keys.removeLast()
    check(end.value(at:37) == 24 && end.value(at:38.75) == 96)
    var nested = cycle
    nested.keys[3].motion = .cycle(back:1.75,gap:1.25)
    check(nested.value(at:4) == 48 && nested.value(at:4.5) == 48)
    var other = noise
    other.keys[1].motion = .noise(amplitude:13,frequency:4,seed:73)
    check(close(other.value(at:1.375)*2-56,noise.value(at:1.375)))
    other.keys[1].motion = .noise(amplitude:26,frequency:4,seed:74)
    check(abs(other.value(at:1.25)-noise.value(at:1.25)) > 1)
    other.keys[1].motion = .noise(amplitude:26,frequency:8,seed:73)
    check(close(other.value(at:1.125),noise.value(at:1.25)))
    other.keys[1].easing = .linear
    check(other.keys[1].motion == nil && other.value(at:1.25) == 56)
    other = noise; other.keys.removeLast(2)
    check(other.value(at:1.25) != 56 && other.value(at:.infinity) == 56)
    check(Track(keys:[]).value(at:.nan).isFinite && cycle.value(at:Double.greatestFiniteMagnitude).isFinite)
    check(!SegmentMotion.noise(amplitude:0,frequency:4,seed:0).valid)
    check(!SegmentMotion.noise(amplitude:9,frequency:241,seed:0).valid)
    check(!SegmentMotion.noise(amplitude:9,frequency:1,seed:-1).valid)
    check(!SegmentMotion.cycle(back:1,gap:1).valid)
    let invalid = try JSONEncoder().encode(SegmentMotion.cycle(back:1,gap:2))
    check((try? JSONDecoder().decode(SegmentMotion.self,from:invalid)) == nil)
    reject(source) { try _ = CurveStudio.apply(.rangeCycle(from:0,to:1.1),"水青",from:1,to:1,in:&$0) }
    reject(source) { try _ = CurveStudio.apply(.rangeCycle(from:1,to:1),"琥珀",from:2,to:2,in:&$0) }
    reject(source) { try _ = CurveStudio.apply(.customNoise(amplitude:1,frequency:0,seed:3),"绛红",from:1,to:1,in:&$0) }
    reject(source) { try _ = CurveStudio.apply(.neighborSmooth,"水青",from:3,to:3,in:&$0) }
    reject(source) { try _ = CurveStudio.apply(.rangeCycle(from:0,to:0.5),"琥珀",from:0,to:2,in:&$0) }
    reject(after) { try _ = CurveStudio.transform("琥珀",from:2,to:2,shift:-0.5,stretch:1,gain:1,offset:0,in:&$0) }
    check((try? ActionLibrary.capture(after,name:"残段",from:1,to:2)) == nil)
    let action = try ActionLibrary.capture(after,name:"全片",from:0,to:4)
    check(action.layers[after.layers[1].id]?.x.value(at:2.75) == 96)
    print("PASS T09 EDIT: \(n-first) native curve, motion, safety, history and timing assertions; live neighbor slopes, arbitrary earlier source, seeded noise and terminal holds.")
    let pack = folder.appendingPathComponent("Motion.animuse-pack")
    try ProjectPack.save(after,audioURL:nil,to:pack)
    let loaded = try ProjectPack.load(Data(contentsOf:pack)).0
    check(loaded == after)
    for i in 0..<3 {
        for f in 0...192 {
            let time = Double(f)/48
            check(loaded.layers[i].anim.x.value(at:time) == after.layers[i].anim.x.value(at:time))
        }
    }
    for (name,project) in [("Before",source),("Edited",after),("Reopened",loaded)] {
        try MotionFixture.page(project).write(to:folder.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
    }
    try MotionFixture.prompt.write(to:folder.appendingPathComponent("commands.txt"),atomically:true,encoding:.utf8)
    print("PASS T09 REOPEN: editable project and 579 exact channel samples preserved; 3 evaluated HTML players.")
}

// Stagger is an outgoing time quantizer. It must not replace the base ease,
// move neighboring keys, bake new keys, or erase other procedural motion.
do {
    let first = n
    var source = try MotionFixture.project()
    let row = TimelineChannel.layer(source.layers[0].id,.x)
    var key = source.layers[0].anim.x.keys[1]
    key.easing = .bezier; key.cp1 = Vec2(0.18,0.42); key.cp2 = Vec2(0.72,0.84)
    key.curveWindow = Vec2(0.1,0.85); key.editorialLabel = .coral
    source.layers[0].anim.x.keys[1] = key
    let ref = TimelineKey(row:row,keyID:key.id)
    let original = source.layers[0].anim.x
    let vm = AppModel(); vm.project = source; vm.selectedKeys = [ref]
    var draft = vm.startCurves(rows:[row],group:nil)
    try draft.edit(.stagger(steps:4))
    let edited = draft.state.project
    var expected = source
    expected.layers[0].anim.x.keys[1].motion = .stagger(steps:4)
    check(edited == expected && vm.project == source)
    draft.undo(); check(draft.state.project == source)
    draft.redo(); try vm.commitCurves(draft,visible:[row])
    check(vm.project == edited && vm.history.undoStack.count == 1)
    var history = vm.history
    check(history.undo(current:edited,time:0)?.0 == source)
    check(history.redo(current:source,time:0)?.0 == edited)

    let archive = out.appendingPathComponent("Stagger.animuse-pack")
    try ProjectPack.save(edited,audioURL:nil,to:archive)
    let reopened = try ProjectPack.load(Data(contentsOf:archive)).0
    check(reopened == edited)
    let overlay = reopened.layers[0].anim.x
    let action = try ActionLibrary.capture(reopened,name:"阶梯动作",from:0,to:4)
    check((try? ActionLibrary.capture(reopened,name:"残段",from:1,to:2)) == nil)
    check(CurveStudio.inspect(reopened,at:1.375).contains("阶梯错动 4 级 · bezier"))
    for f in 0...384 {
        let t = Double(f)/96
        let plateau = f >= 96 && f < 192 ? Double(f/24)/4 : t
        let target = original.value(at:plateau)
        check(overlay.value(at:t) == target)
        check(action.layers[source.layers[0].id]?.x.value(at:t) == target)
    }
    check(overlay.value(at:1.249999) == key.value)
    check(overlay.value(at:1.25) == original.value(at:1.25))
    check(overlay.value(at:Double(2).nextDown) == original.value(at:1.75))
    check(overlay.value(at:2) == original.keys[2].value)
    check(MotionFixture.page(reopened) != MotionFixture.page(source))
    var resized = reopened
    try CurveStudio.edit(.stagger(steps:8),selection:[ref],in:&resized)
    check(resized.layers[0].anim.x.value(at:1.375) == original.value(at:1.375))
    try CurveStudio.edit(.stagger(steps:1),selection:[ref],in:&resized)
    check(resized == source)
    var legacy = reopened
    try CurveStudio.edit(.easing(.linear),selection:[ref],in:&legacy)
    check(legacy.layers[0].anim.x.keys[1].motion == nil)

    // An independent integer-frame oracle on three rational NTSC clocks:
    // per-step delay follows the segment length, never a fixed FPS or phase.
    for rate in [24_000,30_000,60_000] {
        for steps in [2,3,4,7,11,128] {
            for offset in [0,31,999_999] {
                func stamp(_ f:Int) -> Double { Double(offset+f) * 1001 / Double(rate) }
                var left = Keyframe(time:stamp(0),value:0,easing:.easeIn)
                left.motion = .stagger(steps:steps)
                let span = steps*3
                let track = Track(keys:[left,.init(time:stamp(span),value:1,easing:.linear)])
                for f in 0...span {
                    let q = Double(f/3)/Double(steps)
                    check(abs(track.value(at:stamp(f))-q*q*q) < 1e-12)
                }
            }
        }
    }
    for bad in [0,-1,129] {
        reject(source) { _ = try CurveStudio.edit(.stagger(steps:bad),selection:[ref],in:&$0) }
    }
    for raw in [
        #"{"mode":"stagger","a":1,"b":0,"seed":0}"#,
        #"{"mode":"stagger","a":2.5,"b":0,"seed":0}"#,
        #"{"mode":"stagger","a":129,"b":0,"seed":0}"#,
        #"{"mode":"stagger","a":4,"b":0.1,"seed":0}"#,
        #"{"mode":"stagger","a":4,"b":0,"seed":1}"#
    ] { check((try? JSONDecoder().decode(SegmentMotion.self,from:Data(raw.utf8))) == nil) }
    let terminal = TimelineKey(row:row,keyID:original.keys[3].id)
    reject(source) { _ = try CurveStudio.edit(.stagger(steps:4),selection:[ref,terminal],in:&$0) }
    reject(source) { _ = try CurveStudio.edit(.stagger(steps:1),selection:[ref],in:&$0) }
    reject(reopened) { _ = try CurveStudio.edit(.stagger(steps:4),selection:[ref],in:&$0) }
    for conflict in 0...6 {
        var p = source
        switch conflict {
        case 0: p.layers[0].anim.x.keys[1].motion = .smooth
        case 1: p.layers[0].anim.x.keys[1].motion = .cycle(back:1,gap:0)
        case 2: p.layers[0].anim.x.keys[1].motion = .noise(amplitude:2,frequency:1,seed:0)
        case 3: p.layers[0].anim.x.keys[1].easing = .segmentStep
        case 4: p.layers[0].anim.x.isDiscrete = true
        case 5: p.layers[0].anim.x.muted = true
        default: p.layers[0].anim.x.modifier = .oscillate
        }
        reject(p) { _ = try CurveStudio.edit(.stagger(steps:8),selection:[ref],in:&$0) }
    }
    print("PASS T09 STAGGER: \(n-first) native, clock, archive, action, history and refusal checks.")
}

// Per-key rebound: preserve every byte of authored control data under the
// effect, including a split curve window. No extra frame keys, no FPS dependency.
do {
    let initial = n
    var base = try MotionFixture.project()
    var key = base.layers[0].anim.x.keys[1]
    key.easing = .bezier; key.cp1 = Vec2(0.22,0.05); key.cp2 = Vec2(0.7,0.85)
    key.curveWindow = Vec2(0.2,0.87); key.editorialLabel = .turquoise
    base.layers[0].anim.x.keys[1] = key
    let row = TimelineChannel.layer(base.layers[0].id,.x)
    let ref = TimelineKey(row:row,keyID:key.id)
    let bounce = SegmentMotion.bounce(count:4,height:0.75)
    let forward = SegmentMotion.elastic(amplitude:0.25,reverse:false)
    let reverse = SegmentMotion.elastic(amplitude:0.25,reverse:true)
    let original = base.layers[0].anim.x
    let controller = AppModel(); controller.project = base; controller.selectedKeys = [ref]
    var draft = controller.startCurves(rows:[row],group:nil)
    try draft.edit(.rebound(bounce))
    var expected = base; expected.layers[0].anim.x.keys[1].motion = bounce
    check(draft.state.project == expected && controller.project == base)
    try draft.edit(.rebound(reverse))
    draft.undo(); check(draft.state.project == expected)
    try controller.commitCurves(draft,visible:[row])
    var history = controller.history
    check(controller.project == expected && history.undo(current:expected,time:0)?.0 == base)
    check(history.redo(current:base,time:0)?.0 == expected)

    for (index,effect) in [bounce,forward,reverse].enumerated() {
        var current = base
        try CurveStudio.edit(.rebound(effect),selection:[ref],in:&current)
        var unchanged = current; unchanged.layers[0].anim.x.keys[1].motion = nil
        check(unchanged == base)
        let archive = out.appendingPathComponent("Rebound-\(index).animuse-pack")
        try ProjectPack.save(current,audioURL:nil,to:archive)
        let opened = try ProjectPack.load(Data(contentsOf:archive)).0
        check(opened == current && MotionFixture.page(opened) != MotionFixture.page(base))
        let capture = try ActionLibrary.capture(opened,name:"曲段回弹",from:0,to:4)
        check((try? ActionLibrary.capture(opened,name:"跨段截取",from:1,to:2)) == nil)
        let track = opened.layers[0].anim.x
        for f in 0...384 {
            let t = Double(f)/96, v = track.value(at:t)
            check(capture.layers[opened.layers[0].id]?.x.value(at:t) == v)
            if t <= 1 || t >= 2 { check(v == original.value(at:t)) }
        }
        try CurveStudio.edit(.rebound(nil),selection:[ref],in:&current)
        check(current == base)
    }

    // Closed-form apex and contact times, including unit ratio. For three
    // quarter-height bounces the result also matches the old fixed ease.
    for count in SegmentMotion.bounceCounts {
        for factor in [0.1,0.25,0.75,1.0] {
            let effect = SegmentMotion.bounce(count:count,height:factor)
            let r = sqrt(factor)
            func end(_ k:Int) -> Double {
                if factor == 1 { return 1+2*Double(k) }
                return 1+2*r*(1-pow(r,Double(k)))/(1-r)
            }
            let span = end(count)
            check(effect.reboundValue(0) == 0 && effect.reboundValue(1) == 1)
            for k in 1...count {
                let midpoint = (end(k-1)+end(k))/(2*span)
                check(abs(effect.reboundValue(end(k-1)/span)-1) < 1e-11)
                check(abs(effect.reboundValue(midpoint)-(1-pow(factor,Double(k)))) < 1e-11)
            }
            for f in 0...480 {
                let u = Double(f)/480, v = effect.reboundValue(u)
                check((0...1).contains(v))
                if count == 3 && factor == 0.25 { check(abs(v-Easing.easeOutBounce.apply(u)) < 1e-12) }
            }
        }
    }
    for (i,v) in [0.0,1.25,0.875,1.0625,0.96875,1.0].enumerated() {
        let u = Double(i)/5
        check(abs(forward.reboundValue(u)-v) < 1e-12 && abs(reverse.reboundValue(1-u)-(1-v)) < 1e-12)
    }
    for numerator in [24_000,30_000,60_000] {
        func clock(_ index:Int) -> Double { Double(1500+index)*1001/Double(numerator) }
        var a = Keyframe(time:clock(0),value:80,easing:.easeIn)
        a.motion = reverse
        let track = Track(keys:[a,.init(time:clock(100),value:20)])
        check(abs(track.value(at:clock(80))-95) < 1e-10)
        for i in 0...100 {
            let u = Double(i)/100
            check(abs(track.value(at:clock(i))-(20+60*forward.reboundValue(1-u))) < 1e-9)
        }
    }
    for raw in [
        #"{"mode":"customBounce","a":0,"b":0.75,"seed":0}"#,
        #"{"mode":"customBounce","a":2.5,"b":0.75,"seed":0}"#,
        #"{"mode":"customBounce","a":13,"b":0.75,"seed":0}"#,
        #"{"mode":"customBounce","a":3,"b":1.01,"seed":0}"#,
        #"{"mode":"customElastic","a":0,"b":0,"seed":0}"#,
        #"{"mode":"customElastic","a":0.3,"b":0.5,"seed":0}"#,
        #"{"mode":"customElastic","a":0.3,"b":1,"seed":8}"#
    ] { check((try? JSONDecoder().decode(SegmentMotion.self,from:Data(raw.utf8))) == nil) }
    let invalid:[SegmentMotion] = [.smooth,.stagger(steps:5),.bounce(count:-1,height:0.75),
        .bounce(count:1,height:0.09),.bounce(count:3,height:.nan),
        .elastic(amplitude:1.001,reverse:true),.elastic(amplitude:.infinity,reverse:false)]
    for bad in invalid { reject(base) { _ = try CurveStudio.edit(.rebound(bad),selection:[ref],in:&$0) } }
    let terminal = TimelineKey(row:row,keyID:original.keys[3].id)
    reject(base) { _ = try CurveStudio.edit(.rebound(forward),selection:[ref,terminal],in:&$0) }
    reject(base) { _ = try CurveStudio.edit(.rebound(nil),selection:[ref],in:&$0) }
    for conflict in 0...6 {
        var p = base
        switch conflict {
        case 0: p.layers[0].anim.x.keys[1].motion = .stagger(steps:4)
        case 1: p.layers[0].anim.x.keys[1].motion = .smooth
        case 2: p.layers[0].anim.x.keys[2].motion = .cycle(back:1,gap:0)
        case 3: p.layers[0].anim.x.keys[1].easing = .segmentStep
        case 4: p.layers[0].anim.x.isDiscrete = true
        case 5: p.layers[0].anim.x.muted = true
        default: p.layers[0].anim.x.modifier = .oscillate
        }
        reject(p) { _ = try CurveStudio.edit(.rebound(forward),selection:[ref],in:&$0) }
    }
    var alpha = base
    alpha.layers[0].anim.opacity.keys = [.init(time:1,value:0),.init(time:2,value:1)]
    let alphaRow = TimelineChannel.layer(alpha.layers[0].id,.opacity)
    let opacity = TimelineKey(row:alphaRow,keyID:alpha.layers[0].anim.opacity.keys[0].id)
    for effect in [forward,reverse] {
        reject(alpha) { _ = try CurveStudio.edit(.rebound(effect),selection:[ref,opacity],in:&$0) }
    }
    print("PASS T09 REBOUND: \(n-initial) native, analytic, archive, action and rejection checks.")
}
