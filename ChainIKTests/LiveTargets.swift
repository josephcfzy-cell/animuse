// Independent numeric reference, covering target coordinates and resulting
// skin geometry on one authored artefact across clocks and seek directions.
func liveTargets26(output:URL) throws {
    let oldChecks = checks
    let base = try LiveTargetFixture.make()
    let tip = base.bones[3], handles = Array(base.bones.dropFirst(4))
    var large = base
    let controls = (0..<32).map { i in
        Bone(name:"牵引\(i)",head:Vec2(185+Double(i),110+Double(i)),length:16,isIKTarget:true)
    }
    large.bones.append(contentsOf:controls)
    let weights = controls.map { IKChain.Target(id:$0.id) }
    try IK.retargetChain(tipID:tip.id,at:0,targets:Array(weights.prefix(16)),fade:nil,in:&large)
    try IK.retargetChain(tipID:tip.id,at:1,targets:Array(weights.suffix(16)),fade:.init(duration:0.5,curve:.smooth),in:&large)
    let reloaded = try ProjectFile.decode(JSONEncoder().encode(large))
    for (time,expected) in [(1.5,16),(1.25,32),(1.0,16)] {
        let active = reloaded.bones[3].ikTargets(at:time)
        check(active.count == expected && abs(active.reduce(0.0) { $0+$1.weight }-1) < 1e-10,"no truncated targets")
        let offset = time == 1 ? 7.5 : time == 1.5 ? 23.5 : 15.5
        let pose = Pose(project:reloaded,time:time)
        check(pose.boneTail(reloaded.bones[3]).distance(to:Vec2(185+offset,110+offset)) < 0.25,"weighted endpoint")
    }
    reject { try IK.retargetChain(tipID:tip.id,at:0,targets:Array(weights.prefix(17)),fade:nil,in:&large) }
    check(large == reloaded,"oversized assignment leaves original intact")
    print("PASS R04: 16+16 moving target transition, weight sum, end effector, reload and rejected 17th")
    let assignments = LiveTargetFixture.moves(base)
    let vm = AppModel(); vm.project = base
    vm.scrub(to:0.25)
    try vm.applyChainEdit(.liveTargets(tip:tip.id,targets:assignments[0],fade:.init(duration:0.5,curve:.smooth)))
    let one = vm.project
    vm.scrub(to:0.5)
    reject { try vm.applyChainEdit(.retarget(tip:tip.id,handle:handles[2].id)) }
    reject { try vm.applyChainEdit(.liveTargets(tip:tip.id,targets:assignments[0]+[.init(id:tip.id)],fade:nil)) }
    reject { try vm.applyChainEdit(.liveTargets(tip:tip.id,targets:[.init(id:handles[1].id,weight:.nan)],fade:nil)) }
    check(vm.project == one && vm.history.undoStack.count == 1)
    vm.scrub(to:1)
    try vm.applyChainEdit(.liveTargets(tip:tip.id,targets:assignments[1],fade:.init(duration:0.5,curve:.linear)))
    vm.scrub(to:1.75)
    try vm.applyChainEdit(.retarget(tip:tip.id,handle:handles[2].id))
    let noKey = vm.project
    vm.scrub(to:LiveTargetFixture.editTime)
    check(vm.project.bone(tip.id)?.ikHandle(at:vm.currentTime) == nil)
    reject { try vm.applyChainEdit(.key(tip:tip.id,position:LiveTargetFixture.edited,influence:nil)) }
    reject { try vm.applyChainEdit(.remove(tip:tip.id,time:vm.currentTime,kind:.position)) }
    reject { try vm.applyChainEdit(.key(tip:tip.id,position:LiveTargetFixture.edited,influence:0.4,handle:tip.id)) }
    check(vm.project == noKey)
    try vm.applyChainEdit(.key(tip:tip.id,position:LiveTargetFixture.edited,influence:nil,handle:handles[1].id))
    let done = vm.project
    check(done.bone(tip.id)?.ikChain?.influence == base.bone(tip.id)?.ikChain?.influence)
    check(done.bones.enumerated().allSatisfy { $0.offset == 3 || $0.offset == 5 || $0.element == base.bones[$0.offset] })
    check(vm.history.undoStack.count == 4 && vm.selected == tip.id)
    let final = try ProjectFile.decode(JSONEncoder().encode(done))
    check(final == done)
    try LiveTargetFixture.publish(final,to:output)
    check(try ProjectPack.load(Data(contentsOf:output.appendingPathComponent("Live-Targets.animuse-pack"))).0 == final)
    let reopened = final.bones[3]
    let subset = [0.0,0.2,0.25,0.25+1e-7,0.5,0.75,0.999,1.0,1.25,1.5,1.749,1.75,2.0]
    for t in (0...480).reversed().map({ Double($0)/240 }) + subset {
        let pose = Pose(project:final,time:t), expected = LiveTargetFixture.expected(t)
        same(pose.ikGoal(reopened)!,expected)
        same(pose.boneTail(reopened),expected,0.00003)
        let now = reopened.ikTargets(at:t)
        check(Set(now.map(\.id)).count == now.count)
        check(abs(now.reduce(0.0) { $0+$1.weight }-1) < 1e-12)
        check(reopened.ikHandles.isSuperset(of:Set(now.map(\.id))))
        same(Pose(project:noKey,time:t).ikGoal(noKey.bones[3])!,LiveTargetFixture.expected(t,keyed:false))
    }
    let trace = TraceSettings(mode:.selectedKeys).samples(in:final,at:0.66,count:3,boneID:tip.id)
    check(trace.contains { $0.time == 0.75 && !$0.past })
    let live = Pose(project:final,time:1.25)
    same(live.boneHead(final.bone(handles[1].id)!),LiveTargetFixture.edited)
    check(live.hitBone(at:LiveTargetFixture.edited,tolerance:15)?.id == handles[1].id)
    same(live.boneTail(reopened),LiveTargetFixture.expected(1.25))
    var onlyInfluence = final
    try IK.keyChain(tipID:tip.id,at:1.25,position:nil,influence:0,in:&onlyInfluence)
    let solve = Pose(project:onlyInfluence,time:1.25)
    same(solve.boneTail(reopened),Vec2(342,140))
    same(solve.ikGoal(onlyInfluence.bones[3])!,LiveTargetFixture.expected(1.25))
    check(onlyInfluence.bones[3].ikChain!.cuts == final.bones[3].ikChain!.cuts)

    try vm.applyChainEdit(.remove(tip:tip.id,time:1.25,kind:.position,handle:handles[1].id))
    check(vm.project == noKey)
    var remove = final
    remove.removeBone(handles[7].id)
    try ProjectFile.validate(remove)
    check(remove.bones[3].ikChain?.cuts.count == 2 && !remove.bones[3].ikHandles.contains(handles[7].id))
    check(remove.bone(handles[1].id) == final.bone(handles[1].id))
    var untouched = final
    reject { try IK.retargetChain(tipID:tip.id,at:1.25,targets:assignments[0],fade:.init(duration:0.25,curve:.linear),in:&untouched) }
    reject { try IK.retargetChain(tipID:tip.id,at:1.75,targets:assignments[0],fade:.init(duration:0.5,curve:.smooth),in:&untouched) }
    reject { try IK.retargetChain(tipID:tip.id,at:0.25,targets:[assignments[0][0],assignments[0][0]],fade:nil,in:&untouched) }
    reject { try IK.retargetChain(tipID:tip.id,at:0.25,targets:assignments[1] + [.init(id:UUID())],fade:nil,in:&untouched) }
    check(untouched == final)
    struct LegacyCut: Codable { let time:Double; let targetID:UUID }
    guard let config = final.bones[3].ikChain else { fatalError() }
    let json = JSONEncoder(), decoder = JSONDecoder()
    reject { _ = try decoder.decode(LegacyCut.self,from:json.encode(config.cuts[0])) }
    let hard = try decoder.decode(LegacyCut.self,from:json.encode(config.cuts[2]))
    check(hard.targetID == handles[2].id && hard.time == 1.75)
    check(try decoder.decode(IKChain.Cut.self,from:json.encode(hard)) == config.cuts[2])

    // Independent layer copy, cross-project refresh and angle duplicate all
    // carry every contributing handle, not only the first.
    let marker = final.layers.last!.id
    let clip = Clipboard.copyLayer(marker,from:final,includeBones:true)
    var copy = Project(); copy.duration = final.duration
    _ = Clipboard.paste(clip,into:&copy,layerOffset:.zero,boneOffset:.zero)
    let clone = copy.bones.first(where:{ $0.ikChain != nil })!
    check(clone.ikHandles.count == 8 && clone.ikHandles.isDisjoint(with:reopened.ikHandles))
    try ProjectFile.validate(copy)
    for t in subset { same(Pose(project:copy,time:t).boneTail(clone),LiveTargetFixture.expected(t)) }
    var host = Project()
    let link = try LinkedScenes.attach(source:final,sourceID:"live-ik",sourceLayerID:marker,hostID:"test",to:&host)
    let other = host.bones.first(where:{ $0.ikChain != nil })!
    check(other.ikHandles.count == 8 && other.ikHandles.isDisjoint(with:reopened.ikHandles))
    for t in subset { same(Pose(project:host,time:t).boneTail(other),LiveTargetFixture.expected(t)) }
    try LinkedScenes.refresh(link,source:noKey,hostID:"test",in:&host)
    same(Pose(project:host,time:1.25).boneTail(other),LiveTargetFixture.expected(1.25,keyed:false))
    var swapped = final
    let angle = try swapped.duplicateRigAngle(rootID:final.bones[0].id,name:"副机",groupName:"航标相机",at:0)
    let active = swapped.bones.first(where:{ $0.id != tip.id && $0.ikChain != nil })!
    check(swapped.ikJoints(for:active,length:4).last?.id == angle)
    check(active.ikHandles.count == 8 && active.ikHandles.isDisjoint(with:reopened.ikHandles))
    for t in subset {
        let pose = Pose(project:swapped,time:t)
        check(pose.inactiveBoneIDs.isSuperset(of:reopened.ikHandles))
        same(pose.boneTail(active),LiveTargetFixture.expected(t))
    }
    var baked = final
    check(try IK.bakeChain(tipID:tip.id,in:&baked) == 49)
    for f in 0...48 {
        same(Pose(project:baked,time:Double(f)/24).boneTail(reopened),LiveTargetFixture.expected(Double(f)/24))
    }
    print("PASS R04 LIVE CORE: \(checks-oldChecks) checks; signed time seeks, 8 moving handles, independent IK/FK, targeting/edit undo, copies/references/angles, compatible pack and FK bake.")
}

try liveTargets26(output:output)
