
// T05. Use the production AppModel setters, History, Pose and project codec.
do {
    let prior = checks
    let editor = AppModel()
    let hub = Bone(name:"root",head:Vec2(90,110))
    let leg = Bone(name:"leg",parentID:hub.id,head:Vec2(-20,0))
    let hand = Bone(name:"arm",parentID:hub.id,head:Vec2(35,-38))
    let guest = Bone(name:"background")
    editor.project.bones = [hub,leg,hand,guest]
    editor.project.duration = 2
    try editor.project.setFrameRate(numerator:24000,denominator:1001)
    let old = editor.project, clock = old.frameClock
    let oldJSON = try JSONEncoder().encode(old)
    let loaded = try ProjectFile.decode(oldJSON)
    expect(!String(decoding:oldJSON,as:UTF8.self).contains("autoFreezePoses") && loaded.autoFreezePoses == nil,
           "legacy projects remain off without a format bump")
    editor.setAutoFreezePoses(true); editor.setAutoFreezePoses(true)
    expect(editor.history.undoStack.count == 1 && editor.project.autoFreezePoses == true && editor.paused,"toggle is persistent, idempotent and undoable")
    editor.scrub(to:clock.seconds(20))
    editor.setBoneValue(leg.id,.rotation,30)
    let f20 = editor.project
    expect(editor.history.undoStack.count == 2 && f20.bones.last == guest,"single pose transaction; no second actor")
    let t20 = clock.seconds(20), t40 = clock.seconds(40)
    for b in f20.bones.prefix(3) {
        for prop in BoneProperty.allCases {
            expect(b.anim[prop].keys.map(\.time) == [0,t20],"setup and leg pose, exact frames")
        }
    }
    editor.scrub(to:t40)
    editor.setBoneValue(hand.id,.y,60)
    let f40 = editor.project
    expect(f40.bones.last == guest,"guest unchanged")
    for n in 0...47 {
        let t = clock.seconds(n)
        let pose = Pose(project:f40,time:t)
        let desired = max(0,min(60,3*Double(n-20)))
        expect(near(pose.boneHead(hand).y,72+desired),"arm moves only after pose at frame 20")
        expect(near(f40.bones[1].anim.rotation.value(at:t),min(30,Double(n)*1.5)),"leg reaches pose at frame 20")
    }
    let restored = editor.history.undo(current:f40,time:t40)
    expect(restored?.0 == f20,"one undo removes target plus complete sibling pose")
    let again = editor.history.redo(current:f20,time:t40)
    expect(again?.0 == f40,"one redo restores exact key identities")
    let reload = try ProjectFile.decode(JSONEncoder().encode(f40))
    expect(reload == f40 && reload.autoFreezePoses == true,"flag and visible pose survive reopen")
    editor.project = reload
    let unchanged = editor.history.undoStack.count
    editor.setBoneValue(hand.id,.y,60)
    expect(editor.history.undoStack.count == unchanged,"identical pose adds no transaction")
    editor.scrub(to:clock.seconds(6))
    let refKey = f40.bones[1].anim.rotation.keys[1]
    let ref = TimelineKey(row:.bone(leg.id,.rotation),keyID:refKey.id)
    expect(editor.commitTimelineValue(24,ref:ref,original:refKey),"graph editing uses original time")
    expect(editor.project.bones[1].anim.rotation.keys[1].value == 24 &&
           editor.project.bones[2].anim.y.keys.count == 3,"graph edits never create keys at unrelated playhead")
    expect(!editor.commitTimelineValue(25,ref:ref,original:refKey),"stale graph binding fails closed")
    editor.setAutoFreezePoses(false)
    let armTrack = editor.project.bones[2].anim.y
    editor.setBoneValue(leg.id,.rotation,12)
    expect(editor.project.autoFreezePoses == nil && editor.project.bones[2].anim.y == armTrack,"toggle off preserves other bones")
    editor.project = f40
    let n = editor.history.undoStack.count
    editor.holdPose(hand.id,frames:.init(first:24,last:33))
    let held = editor.project
    expect(editor.history.undoStack.count == n+1 && editor.currentTime == clock.seconds(24),"hold commits once and seeks to its first frame")
    for frame in 0...47 {
        let t = clock.seconds(frame)
        let expected = (24...33).contains(frame) ? 12.0 : f40.bones[2].anim.y.value(at:t)
        expect(near(held.bones[2].anim.y.value(at:t),expected),"inclusive hold and exact next frame recovery")
    }
    let heldOpen = try ProjectFile.decode(JSONEncoder().encode(held))
    expect(heldOpen == held && held.bones[3] == guest,"hold reopens with unrelated rigs intact")
    expect(editor.history.undo(current:held,time:editor.currentTime)?.0 == f40,"undo entire range")
    var curve = old
    curve.autoFreezePoses = true
    curve.bones[2].anim.x = baseTrack(.bezier)
    let curved = curve
    let t = 0.4137
    try PoseKeys.write([.init(leg.id,.rotation,-25)],at:t,in:&curve)
    for tick in 0...200 {
        let u = Double(tick)/200
        expect(near(curved.bones[2].anim.x.value(at:u),curve.bones[2].anim.x.value(at:u)),"unchanged sibling curve")
    }
    let original = curve.bones[2].anim.x.keys[1]
    curve.bones[2].anim.x.keys[1].editorialLabel = .violet
    let beforeHold = curve
    try PoseKeys.hold(hand.id,frames:.init(first:6,last:15),in:&curve)
    expect(curve.bones[2].anim.x.keys.contains(where:{ $0.id == original.id && $0.editorialLabel == .violet }),
           "subframe hold keeps original ID and metadata")
    for tick in 0...200 {
        let u = Double(tick)/200
        if u > clock.seconds(15) && u < clock.seconds(16) { continue }
        let v = (clock.seconds(6)...clock.seconds(15)).contains(u) ? clock.seconds(6) : u
        expect(near(beforeHold.bones[2].anim.x.value(at:v),curve.bones[2].anim.x.value(at:u)),"preserve nonlinear motion outside range; hold even subframes inside")
    }
    var fast = old; fast.fps = 240; fast.autoFreezePoses = true
    for f in 1...4 { try PoseKeys.write([.init(leg.id,.rotation,Double(f))],at:fast.frameClock.seconds(f),in:&fast) }
    expect(fast.bones[1].anim.rotation.keys.map(\.value) == [0,1,2,3,4],"adjacent high-rate samples keep identities")
    var protected = old; protected.autoFreezePoses = true
    protected.bones[0].anim.scaleX.modifier = .noise(amplitude:0.4,seed:1)
    protected.bones[1].anim.y.muted = true
    protected.smartBones = [SmartBone(name:"smart",boneID:leg.id,targets:[
        SmartBoneTarget(kind:.boneRotation,targetID:hand.id,from:0,to:72)
    ])]
    let protection = try PoseKeys.write([.init(leg.id,.rotation,70)],at:t20,in:&protected)
    expect(protection.skipped == 3 && protected.bones[2].anim.rotation.isEmpty &&
           protected.bones[1].anim.y.isEmpty && protected.bones[0].anim.scaleX.isEmpty,"smart, muted, and procedural channels stay live")
    let safe = protected
    func denied(_ candidate:Project,_ change:PoseKeys.Change,_ why:String) {
        var draft = candidate
        do { try PoseKeys.write([change],at:t40,in:&draft); expect(false,"allowed "+why) }
        catch { expect(draft == candidate,"transaction rollback "+why) }
    }
    denied(safe,.init(hand.id,.rotation,15),"smart target")
    denied(safe,.init(leg.id,.y,5),"muted channel")
    denied(safe,.init(hub.id,.x,Double.nan),"nonfinite")
    denied(safe,.init(UUID(),.x,4),"unknown target")
    do { try PoseKeys.hold(hub.id,frames:.init(first:2,last:10),in:&protected); expect(false,"partial hold of protected actor") }
    catch { expect(protected == safe,"rollback driven hold") }
    var linked = safe
    linked.bones[1].tags.append("animuse:linked:test")
    denied(linked,.init(leg.id,.x,8),"linked source")
    var rigs = old; rigs.autoFreezePoses = true
    rigs.rigSets = [RigSet(name:"costumes",rootIDs:[leg.id,hand.id],initialRootID:leg.id)]
    try PoseKeys.write([.init(leg.id,.x,4)],at:t20,in:&rigs)
    expect(rigs.bones[2] == hand && !rigs.bones[0].anim.x.isEmpty,"hidden rig remains untimed")
    denied(rigs,.init(hand.id,.x,9),"inactive costume")
    var live = old; live.autoFreezePoses = true
    let aim = Bone(name:"handle",head:Vec2(15,75),isIKTarget:true)
    live.bones.append(aim); live.bones[1].ikTargetID = aim.id
    try PoseKeys.write([.init(aim.id,.x,7),.init(aim.id,.y,-5)],at:t20,in:&live)
    expect(live.bones[0].anim.rotation.isEmpty && live.bones[1].anim.rotation.isEmpty &&
           !live.bones[2].anim.rotation.isEmpty && live.bones[3] == guest,"standalone IK handle reaches actor but does not bake live joints")
    denied(live,.init(leg.id,.rotation,8),"live IK rotation")
    let chain = AppModel()
    let elbow = Bone(name:"elbow",parentID:hub.id,head:Vec2(60,0))
    let wrist = Bone(name:"wrist",parentID:elbow.id,head:Vec2(60,0))
    chain.project = old
    chain.project.bones = [hub,elbow,wrist,hand,guest]
    try chain.applyChainEdit(.configure(tip:wrist.id,length:3,target:nil))
    chain.setAutoFreezePoses(true)
    let startChain = chain.project
    chain.scrub(to:t20)
    chain.dragChain(tip:wrist.id,position:Vec2(184,120))
    let bent = chain.project
    expect(bent.bones[3].anim.rotation.keys.map(\.time) == [0,t20] && bent.bones[4] == guest,
           "drag chain keys sibling not spectator")
    expect(bent.bones[2].ikChain?.influence.keys.map(\.time) == [0,t20],"chain influence clock")
    expect(bent.bones.prefix(3).allSatisfy({ $0.anim.rotation.isEmpty }),"never bake solved chain")
    let position = Pose(project:bent,time:t20).boneTail(wrist)
    expect(position.distance(to:Vec2(184,120)) < 0.01,"chain reaches target")
    chain.scrub(to:t40)
    try chain.applyChainEdit(.key(tip:wrist.id,position:nil,influence:0.5))
    expect(chain.project.bones[2].ikChain?.influence.value(at:t20) == 1,"later FK blend cannot bleed before F20")
    expect(chain.history.undo(current:chain.project,time:t40)?.0 == bent &&
           chain.history.undo(current:bent,time:t20)?.0 == startChain,"chain gesture and blend undo independently")
    var layered = old
    var actionBone = BoneAnimation()
    actionBone.x.keys = [.init(time:0,value:4),.init(time:1,value:80)]
    let clip = ActionClip(name:"live input",duration:1,bones:[hand.id:actionBone],layers:[:])
    layered.actions = [clip]
    layered.actionInstances = [ActionInstance(clipID:clip.id,name:"motion",start:0.8,duration:1,weight:1,repeats:1)]
    layered.autoFreezePoses = true
    try PoseKeys.write([.init(leg.id,.rotation,12)],at:t20,in:&layered)
    expect(layered.bones[2].anim.x.isEmpty,"do not override a running action")
    denied(layered,.init(hand.id,.x,60),"action-owned channel")
    print("PASS T05 native: \(checks-prior) checks; actor controls, exact F20→F40, curves, interval hold/return, protected channels, graph, undo and reopen.")
}
