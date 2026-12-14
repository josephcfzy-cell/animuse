
// Named source -> negative/positive Smart Bone branches, no timeline bake.
func verifySmartTakes() throws {
    let initialCount = checks
    var p = stage("鱼灯 · 动作拨杆")
    let indicator = Bone(name:"鱼竿",head:Vec2(90,130),length:50)
    var lamp = drawing("灯", [VectorShape(fillHex:"#FFCD40",commands:Shapes.circle(center:Vec2(88,68),r:18))])
    lamp.anim.x.setKey(time:0,value:12,easing:.linear)
    lamp.anim.x.setKey(time:2,value:16,easing:.linear)
    var rod = drawing("线", [VectorShape(fillHex:"#4CDFD6",commands:Shapes.capsule(from:indicator.head,to:Vec2(140,130),width:6))], order:1)
    rod.boundBoneIDs = [indicator.id]; rod.bindingMode = .rigid
    var red = drawing("朱",[VectorShape(fillHex:"#F44336",commands:Shapes.circle(center:Vec2(264,68),r:18))],order:3)
    var blue = drawing("蓝",[VectorShape(fillHex:"#3D8BEF",commands:Shapes.circle(center:Vec2(264,68),r:18))],order:4)
    let choice = Layer(name:"灯色",kind:.switchLayer,order:2,childIDs:[red.id,blue.id])
    red.parentID = choice.id; blue.parentID = choice.id
    p.layers = [lamp,rod,choice,red,blue]
    p.bones = [indicator]
    var layer = LayerAnimation(), head = BoneAnimation(), color = LayerAnimation()
    layer.x.keys = [Keyframe(time:0,value:24,easing:.bezier,cp1:Vec2(0.18,0.23),cp2:Vec2(0.70,0.91)),
                    Keyframe(time:0.5,value:84,easing:.linear),Keyframe(time:1,value:124)]
    layer.y.keys = [Keyframe(time:0.25,value:10,easing:.easeIn), Keyframe(time:1,value:37)]
    layer.y.keys[0].curveWindow = Vec2(0.1,0.9)
    layer.opacity.keys = [Keyframe(time:0,value:0.8,easing:.linear),Keyframe(time:1,value:0.4)]
    layer.scaleY.keys = [Keyframe(time:0,value:1)]
    layer.rotation.keys = [Keyframe(time:0,value:0), Keyframe(time:1,value:19)]
    layer.rotation.muted = true
    head.rotation.keys = [Keyframe(time:0,value:0,easing:.easeOut),Keyframe(time:1,value:48)]
    head.x.keys = [Keyframe(time:0,value:0,easing:.linear),Keyframe(time:1,value:8)]
    color.switchIndex.keys = [Keyframe(time:0.5,value:1),Keyframe(time:0.875,value:0)]
    let clip = ActionClip(name:"提灯",duration:1,bones:[indicator.id:head],layers:[lamp.id:layer,choice.id:color])
    try p.storeAction(clip)
    let original = p
    let vm = AppModel(); vm.project = p
    var take:SmartActionTake?
    try vm.commitSmartDial("录制智能拨杆",epoch:vm.documentEpoch,revision:vm.revision) { scene in
        take = try scene.recordSmartAction(clip.id,on:.create("提线"),angle:-60)
    }
    let first = take!, driver = first.driver
    check(first.rows.count == 6 && first.muted == 1 && first.constant == 1)
    check(vm.history.undoStack.count == 1 && vm.project.bones.count == 2)
    let created = vm.project
    check(vm.history.undo(current:created,time:0)?.0 == original)
    check(vm.history.redo(current:original,time:0)?.0 == created)
    check(created.layer(lamp.id)!.anim == lamp.anim && created.actionList == original.actionList)
    check(created.bone(driver)?.controlLabel == "提线" && created.bone(driver)?.anim.isEmpty == true)
    p = created
    try p.recordSmartAction(clip.id,on:.existing(driver),angle:90)
    check(p.bones.count == 2 && p.layer(lamp.id)?.smartChannels?.first?.stops.map(\.angle) == [-60,-30,45,90])
    try p.keySmartDriver(driver:driver,angle:-60,time:0)
    try p.keySmartDriver(driver:driver,angle:0,time:1)
    try p.keySmartDriver(driver:driver,angle:90,time:2)
    print("R15 EDIT: committed two named-action directions, 6 channels each, one muted and one constant skipped; undo/redo restored exact source and control")
    try publish(p,"Dial",frames:[0,3,6,12,13,24,30,35,36,44,45,48])
    let saved = try ProjectPack.load(Data(contentsOf:out.appendingPathComponent("Dial.animuse-pack"))).0
    check(saved == p)
    for f in 0...480 {
        let t = Double(f) / 240, local = abs(t-1)
        let pose = Pose(project:saved,time:t)
        let sourceAngle = pose.dialRotations[driver]!
        let displacement = Vec2(12+2*t+layer.x.value(at:local)-24,layer.y.value(at:local)-10)
        near(pose.layerTransform[lamp.id]!.apply(lamp.pivot),lamp.pivot+displacement)
        near(pose.layerOpacity[lamp.id]!,1-0.4*local)
        near(pose.dialRotations[indicator.id]!,head.rotation.value(at:local))
        near(pose.boneHead(indicator),indicator.head+Vec2(8*local,0))
        check(pose.activeChild[choice.id] == ((0.5..<0.875).contains(local) ? blue.id : red.id),"switch \(f)")
        if f <= 240 {
            near(first.rows.first(where:{ $0.property == .layerX })!.delta(at:sourceAngle), layer.x.value(at:local)-24)
        }
    }
    var changed = saved
    changed.actions![0].layers[lamp.id]!.x.keys[2].value = 95
    near(Pose(project:changed,time:2).layerTransform[lamp.id]!.apply(lamp.pivot),lamp.pivot+Vec2(116,27))
    let before = saved.layer(lamp.id)!.smartChannels!.first!.stops[1].incoming
    try changed.setSmartChannel(target:lamp.id, driver:driver, property:.layerX, angle:-30, delta:48, easing:.bezier)
    check(before != nil && changed.layer(lamp.id)!.smartChannels!.first!.stops[1].incoming == before)
    near(Pose(project:changed,time:0.5).layerTransform[lamp.id]!.apply(lamp.pivot).x,lamp.pivot.x+61)
    near(Pose(project:changed,time:1.5).layerTransform[lamp.id]!.apply(lamp.pivot).x,lamp.pivot.x+75)
    try publish(changed,"Dial-Edit",frames:[12,36])
    print("R15 REOPEN: packed project restored 481 signed poses including eased/Bezier window and switch holds; edit after reopen changed only one branch, external action edits did not leak")
    func denied(_ source:Project,_ choice:SmartActionTake.Driver,_ angle:Double = 60,line:Int = #line) {
        var copy = source
        reject({ try copy.recordSmartAction(clip.id,on:choice,angle:angle) },line:line)
        check(copy == source,"partial record",line:line)
    }
    denied(saved,.existing(driver)); denied(original,.existing(indicator.id)); denied(original,.existing(UUID()))
    denied(original,.create("鱼竿")); denied(original,.create("bad/path")); denied(original,.create(" "))
    for n in [Double.nan,.infinity,0,0.001,181,0.015] { denied(original,.create("另"),n) }
    var broken = original; broken.actions![0].layers[lamp.id]!.x.modifier = .oscillate
    denied(broken,.create("另"))
    broken = original; broken.actions![0].layers[lamp.id]!.x.keys[0].cp1 = Vec2(4,1)
    denied(broken,.create("另"))
    broken = original; broken.actions![0].layers[lamp.id]!.x.keys[1].time = 0
    denied(broken,.create("另"))
    broken = original; broken.actions![0].layers[lamp.id]!.x.keys = (0...40).map { Keyframe(time:Double($0)/40,value:Double($0)) }
    denied(broken,.create("另"))
    broken = original; broken.actions![0].layers[choice.id]!.switchIndex.keys[0].value = 2
    denied(broken,.create("另"))
    broken = original; broken.actions![0].layers[lamp.id]!.scaleY.keys.append(.init(time:1,value:-1))
    denied(broken,.create("另"))
    broken = original; broken.actions![0].bones[UUID()] = head
    denied(broken,.create("另"))
    broken = original; broken.actions![0].bones = [:]; broken.actions![0].layers = [:]
    denied(broken,.create("另"))
    broken = created; broken.bones[1].constraints = .init(minDeg:-60,maxDeg:19)
    denied(broken,.existing(driver))
    broken = saved
    broken.layers[0].smartChannels![0].stops[1].incoming = .init(hold:true,cp1:nil,cp2:nil,window:nil)
    reject { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
    print("PASS R15: \(checks-initialCount) smart recording checks, 21 atomic refusals + invalid archive rejected")
}
try verifySmartTakes()

func smartTakeClock() throws {
    let startCount = checks
    var p = stage("切点")
    let choice = UUID(), a = UUID(), b = UUID()
    p.layers = [Layer(id:choice,name:"选择",kind:.switchLayer,childIDs:[a,b]),
                Layer(id:a,name:"暗",kind:.group,parentID:choice),
                Layer(id:b,name:"亮",kind:.group,parentID:choice)]
    var clip = ActionClip(name:"灯",duration:1,bones:[:],layers:[:])
    for rate in [24.0,24000.0/1001,30000.0/1001,60000.0/1001] {
        let count = 29
        clip.duration = Double(count)/rate
        var source = LayerAnimation()
        source.switchIndex.keys = (0...count).map { Keyframe(time:Double($0)/rate,value:Double($0%2)) }
        clip.layers[choice] = source
        p.actions = [clip]
        for spin in [-40.0,110.0] {
            for reverse in [true,false] {
                var draft = p
                let dial = try draft.recordSmartAction(clip.id,on:.create("光"),angle:spin)
                try draft.keySmartDriver(driver:dial.driver,angle:reverse ? spin : 0,time:0)
                try draft.keySmartDriver(driver:dial.driver,angle:reverse ? 0 : spin,time:clip.duration)
                for f in 0...count {
                    let tick = Double(f)/rate
                    let expected = (reverse ? count-f : f) % 2 == 0 ? a : b
                    let pose = Pose(project:draft,time:tick)
                    check(pose.activeChild[choice] == expected,"held cut at frame \(f) / \(rate)")
                    if f > 0 && !reverse {
                        check(Pose(project:draft,time:tick - 1e-8).activeChild[choice] != expected,"do not anticipate real cuts")
                    }
                }
            }
        }
    }
    p.bones = [Bone(name:"A-B")]
    reject { try p.recordSmartAction(clip.id,on:.create("a_b"),angle:60) }
    reject { try p.recordSmartAction(clip.id,on:.create(UUID().uuidString),angle:60) }
    p.bones=(0..<512).map { Bone(name:"b\($0)") }
    reject { try p.recordSmartAction(clip.id,on:.create("新拨杆"),angle:60) }
    check(p.bones.count == 512)
    print("R15 CUTS: \(checks - startCount) checks held cuts at 24 and three fractional rates, both rotation signs, forward and reverse; no preceding sample promoted")
}
try smartTakeClock()
