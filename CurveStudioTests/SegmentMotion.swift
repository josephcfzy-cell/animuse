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
