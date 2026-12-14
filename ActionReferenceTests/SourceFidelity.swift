
// Stage12 independent copies, isolated live references and source-clock noise.
do {
    let before = checks
    let editor = AppModel()
    var p = Project(name:"动作细节")
    try p.setFrameRate(numerator:24000, denominator:1001)
    p.duration = 8
    let c = p.frameClock, t0 = c.seconds(7), t1 = c.seconds(31), start = c.seconds(68)
    var b = Bone(name:"袖骨", head:Vec2(130,200), length:50)
    var l = Layer(name:"袖子", kind:.vector, art:art, bounds:art.bounds)
    var first = Keyframe(time:t0,value:2,easing:.bezier,cp1:Vec2(0.16,0.8),cp2:Vec2(0.64,1.3))
    first.editorialLabel = .orange
    first.curveWindow = Vec2(0.12,0.89)
    var last = Keyframe(time:t1,value:26,easing:.linear)
    last.editorialLabel = .blue
    func channel(_ modifier:TrackModifier?) -> Track {
        var track = Track(defaultValue:3, keys:[first,last])
        for i in track.keys.indices { track.keys[i].id = UUID() }
        track.modifier = modifier
        return track
    }
    b.anim.rotation = channel(.noise(amplitude:1.5,seed:17))
    b.anim.x = channel(.bounce(decay:0.25))
    b.anim.y = channel(.oscillate)
    l.anim.x = channel(.smooth)
    l.anim.y = channel(nil); l.anim.y.muted = true
    p.bones = [b]; p.layers = [l]
    editor.project = p
    reject { try editor.applyActionPlacement(.capture(name:"半程",from:t0,to:c.seconds(20))) }
    check(editor.project == p && !editor.history.canUndo,"partial modifier refused")
    try editor.applyActionPlacement(.capture(name:"飘袖",from:t0,to:t1))
    let captured = editor.project, clip = captured.actionList[0]
    let track = clip.bones[b.id]!.rotation
    check(track.modifier == b.anim.rotation.modifier && track.noiseClockOffset == t0)
    check(track.keys[0].id != b.anim.rotation.keys[0].id && track.keys[0].curveWindow == first.curveWindow)
    check(track.keys[0].cp1 == first.cp1 && track.keys[0].cp2 == first.cp2 && track.keys[0].editorialLabel == .orange)
    check(clip.layers[l.id]!.y.isMuted)
    reject { try editor.applyActionPlacement(.copy(clip:clip.id,at:start)) }
    check(editor.project == captured && editor.history.undoStack.count == 1,"no neighboring modifier rewrite")
    var empty = captured
    empty.bones[0].anim = BoneAnimation()
    empty.layers[0].anim = LayerAnimation()
    editor.project = empty
    try editor.applyActionPlacement(.copy(clip:clip.id,at:start))
    let copied = editor.project
    check(copied.bones[0].anim.rotation.keys.last!.time == c.seconds(92))
    check(copied.bones[0].anim.rotation.keys[0].id != track.keys[0].id)
    check(copied.bones[0].anim.rotation.keys[1].editorialLabel == .blue)
    check(copied.layers[0].anim.y.isMuted && copied.layers[0].anim.y.defaultValue == 3)
    try editor.applyActionPlacement(.copy(clip:clip.id,at:start))
    check(copied == editor.project && editor.history.undoStack.count == 2,"same IDs when replacing")
    let saved = URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("source-fidelity.animuse-pack")
    try ProjectPack.save(copied,audioURL:nil,to:saved)
    let reopened = try ProjectPack.load(Data(contentsOf:saved)).0
    check(reopened == copied)
    var linked = empty
    try linked.linkAction(clipID:clip.id,name:"独立引用",start:start,duration:clip.duration)
    for frame in 0...240 {
        let u = Double(frame) / 240 * clip.duration
        let original = Pose(project:p,time:t0+u)
        for project in [reopened,linked] {
            let actual = Pose(project:project,time:start+u)
            near(original.boneWorldAngle(b),actual.boneWorldAngle(b))
            near(original.layerTransform[l.id]!.tx,actual.layerTransform[l.id]!.tx)
            for (v1,v2) in zip(original.skinMatrix(forBone:b.id).array,actual.skinMatrix(forBone:b.id).array) {
                near(v1,v2)
            }
        }
    }
    for cell in 4...15 {
        let t = Double(cell) / 12
        near(b.anim.rotation.value(at:t),reopened.bones[0].anim.rotation.value(at:start + t - t0))
    }
    check(editor.history.undo(current:copied,time:start)?.0 == empty)
    check(editor.history.redo(current:empty,time:start)?.0 == copied)
    print("PASS ActionSource: \(checks-before) checks · capture, Bézier windows, labels, mute, four modifiers, noise clock, mixed Pose, pack, rollback and undo")
}

do {
    let count = checks
    let ed = AppModel(); ed.project = first
    try ed.applyActionPlacement(.isolate(id:ref.id,name:"独立拍"))
    let duplicate = ed.project.actionList[1]
    let key = source.bones[actor.id]!.rotation.keys[0]
    check(duplicate.id != source.id && duplicate.bones[actor.id]?.rotation.keys[0].id != key.id)
    for frame in 0...144 {
        let time = Double(frame)/24
        near(Pose(project:first,time:time).boneWorldAngle(actor),Pose(project:ed.project,time:time).boneWorldAngle(actor))
    }
    var k = duplicate.bones[actor.id]!.rotation.keys[0]
    k.easing = .bezier; k.cp1 = Vec2(0.3,0.95); k.cp2 = Vec2(0.7,1); k.editorialLabel = .green
    func edit(_ op:SourceActionEdit) throws {
        try ed.applyActionPlacement(.editTrack(clip:duplicate.id,row:row,edit:op))
    }
    try edit(.change(k))
    check(ed.project.actionList[0] == source && ed.project.actionList[1].bones[actor.id]?.rotation.keys[0] == k)
    check(Pose(project:ed.project,time:2.5).boneWorldAngle(actor) > Pose(project:first,time:2.5).boneWorldAngle(actor))
    try edit(.insert(Keyframe(time:0.5,value:66)))
    near(Pose(project:ed.project,time:2.5).boneWorldAngle(actor)*Angle.rad2deg,66)
    let inserted = ed.project.actionList[1].bones[actor.id]!.rotation.keys[1]
    try edit(.remove(inserted.id))
    try edit(.modifier(.smooth)); try edit(.mute(true))
    let before = ed.project, n = ed.history.undoStack.count
    reject { try edit(.modifier(.noise(amplitude:-1,seed:2))) }
    reject { try edit(.remove(inserted.id)) }
    reject { try edit(.insert(Keyframe(time:0,value:0))) }
    reject { try ed.applyActionPlacement(.isolate(id:ref.id,name:"独立拍")) }
    check(ed.project == before && ed.history.undoStack.count == n && ed.project.bones == first.bones)
    check(try ProjectFile.decode(JSONEncoder().encode(before)) == before)
    print("PASS ActionFork: \(checks-count) checks · native insert/remove/handles/modifier, independent source, pose and rollback")
}
