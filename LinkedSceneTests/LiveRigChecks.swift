import Foundation

/// Exercise the production References drawer command, project observer,
/// ownership remapping, virtual playback, package and undo on the host shim.
@MainActor func runLiveRigChecks() throws {
    var checks = 0
    func expect(_ condition: @autoclosure () -> Bool, _ detail: String, line: Int = #line) {
        checks += 1
        if !condition() { fatalError("live rig regression at \(line): " + detail) }
    }
    var host = Project(name:"独立角色实例")
    host.canvasWidth = 360; host.canvasHeight = 160; host.duration = 3
    let axle = Bone(name:"髋",head:Vec2(25,30),length:43)
    let pin = Bone(name:"腕",parentID:axle.id,head:Vec2(52,30),length:18)
    var dial = Bone(name:"表情",head:Vec2(15,10),length:10)
    dial.anim.rotation.setKey(time:0.6,value:32)
    host.bones = [axle,pin,dial]
    var group = Layer(name:"狐",kind:.group,order:1)
    var mouth = Layer(name:"嘴",kind:.switchLayer,parentID:group.id,order:8)
    let color = "#FAC545"
    let box = VectorShape(fillHex:color,commands:Shapes.rect(Rect(minX:20,minY:20,maxX:46,maxY:38)))
    var arm = Layer(name:"手臂",kind:.vector,parentID:group.id,order:2,
                    art:VectorArt(shapes:[box]),pivot:Vec2(20,20),bounds:Rect(minX:20,minY:20,maxX:46,maxY:38),
                    boundBoneIDs:[axle.id,pin.id])
    arm.weightOverrides = [0:[axle.id:0.35,pin.id:0.65]]
    let open = Layer(name:"开口",kind:.vector,parentID:mouth.id,order:9,
                     art:VectorArt(shapes:[box]))
    let shut = Layer(name:"闭口",kind:.vector,parentID:mouth.id,order:10,
                     art:VectorArt(shapes:[box]))
    mouth.childIDs = [open.id,shut.id]
    mouth.anim.switchIndex.setKey(time:0.45,value:1)
    group.childIDs = [arm.id,mouth.id]
    host.layers = [group,arm,mouth,open,shut]
    host.smartBones = [SmartBone(name:"表演",boneID:dial.id,
        targets:[SmartBoneTarget(kind:.layerY,targetID:open.id,from:0,to:8)])]
    var clip = ActionClip(name:"跳舞",duration:1,bones:[:],layers:[:])
    var move = BoneAnimation()
    move.x.setKey(time:0,value:3)
    move.x.setKey(time:1,value:9)
    clip.bones[pin.id] = move
    var rest = ActionClip(name:"备用动作",duration:1,bones:[:],layers:[:])
    rest.bones[pin.id] = move
    host.actions = [clip,rest]
    host.actionInstances = [ActionInstance(clipID:clip.id,name:"第一场",start:0.2,duration:1,weight:1,repeats:1)]

    let vm = AppModel()
    vm.project = host
    let firstID = try vm.editLocalReference(.createRig(group.id),epoch:vm.documentEpoch,revision:vm.revision)
    let secondID = try vm.editLocalReference(.createRig(group.id),epoch:vm.documentEpoch,revision:vm.revision)
    expect(vm.project.liveRigReferences.count == 2 && vm.project.fileLinkedSceneList.isEmpty,"live rigs are not file inputs")
    expect(vm.revision == 2 && vm.history.undoStack.count == 2,"each native creation is one undo")
    let first = vm.project.liveRigReferences[0],second = vm.project.liveRigReferences[1]
    expect(Set(first.layers.values).isDisjoint(with:second.layers.values) &&
           Set(first.bones.values).isDisjoint(with:second.bones.values),"stable, independent local IDs")
    let a = first.layers[arm.id]!, b = second.layers[arm.id]!, r1 = first.bones[pin.id]!, r2 = second.bones[pin.id]!
    expect(vm.project.layer(a)?.weightOverrides?[0]?[r1] == 0.65 &&
           vm.project.layer(b)?.weightOverrides?[0]?[r2] == 0.65,"paint weights remap, never cross instances")
    expect(first.actionPlayback?.clips.count == 2 && first.actionPlayback?.instances.count == 1 &&
           vm.project.actionList.count == 2,"placed and spare named actions follow without polluting the source library")
    try vm.placeReference(first.id,at:0,x:90,y:0,scale:1,rotation:0,opacity:1)
    try vm.placeReference(second.id,at:0,x:190,y:0,scale:1,rotation:0,opacity:1)
    let before = Pose(project:vm.project,time:0.7)
    expect(before.layerTransform[a]?.apply(.zero).x == 90 && before.layerTransform[b]?.apply(.zero).x == 190,
           "wrapper positions independent at one clock")
    expect(!before.isVisible(vm.project.layer(first.layers[open.id]!)!) &&
           before.isVisible(vm.project.layer(second.layers[shut.id]!)!),"Switch selection carried")
    vm.mutate(label:"源角色动画",coalesce:0) {
        $0.bones[$0.boneIndex(axle.id)!].anim.rotation.setKey(time:0,value:30)
        $0.layers[$0.layerIndex(mouth.id)!].anim.switchIndex.setKey(time:0.65,value:0)
        $0.actions![0].bones[pin.id]!.x.setKey(time:0.5,value:25)
    }
    let after = Pose(project:vm.project,time:0.7)
    expect(vm.project.layer(firstID)?.anim.x.value(at:0) == 90 &&
           vm.project.layer(secondID)?.anim.x.value(at:0) == 190,"source changes do not overwrite placement")
    expect(after.isVisible(vm.project.layer(first.layers[open.id]!)!) &&
           after.isVisible(vm.project.layer(second.layers[open.id]!)!),"source Switch cut propagates without a manual refresh")
    expect(vm.project.bone(first.bones[axle.id])?.anim.rotation.value(at:0) == 30 &&
           vm.project.bone(second.bones[axle.id])?.anim.rotation.value(at:0) == 30,
           "source skeleton edit automatically follows in both")
    expect(abs((vm.project.evaluatingActions(at:0.7).bone(r1)?.anim.x.value(at:0.7) ?? 0) - 25) < 1e-8 &&
           abs((vm.project.evaluatingActions(at:0.7).bone(r2)?.anim.x.value(at:0.7) ?? 0) - 25) < 1e-8,
           "running source action edits drive both virtual playbacks")
    let original = vm.project
    let reopened = try ProjectFile.decode(JSONEncoder().encode(original))
    expect(reopened == original,"identical native material and edges on cold JSON reopen")
    let beforeDetach = Pose(project:vm.project,time:0.7)
    _ = try vm.editLocalReference(.releaseRig(firstID),epoch:vm.documentEpoch,revision:vm.revision)
    let detached = Pose(project:vm.project,time:0.7)
    expect(vm.project.liveRigReferences.map(\.groupID) == [secondID] &&
           vm.project.actionList.count == 4,"detach preserves both editable source clips locally")
    expect(detached.layerTransform[a] == beforeDetach.layerTransform[a] &&
           detached.isVisible(vm.project.layer(a)!) == beforeDetach.isVisible(original.layer(a)!),
           "detach does not shift sampled pose or visibility")
    let (undo,_) = vm.history.undo(current:vm.project,time:0.7)!
    vm.project = undo
    expect(vm.project == original,"actual history reattaches and preserves content")
    let frozen = vm.project
    do { _ = try vm.editLocalReference(.createRig(secondID),epoch:vm.documentEpoch,revision:vm.revision)
        fatalError("a live instance must not become another rig source")
    } catch { checks += 1 }
    try Task.checkCancellation()
    expect(vm.project == frozen,"conflict is atomic")
    let revision = vm.revision, undos = vm.history.undoStack.count
    vm.mutate(label:"尝试删除来源",coalesce:0) { $0.removeLayer(group.id) }
    expect(vm.project == frozen && vm.revision == revision && vm.history.undoStack.count == undos,
           "reject source deletion without a fake undo step")
    vm.mutate(label:"尝试修改只读骨骼",coalesce:0) { $0.bones[$0.boneIndex(r1)!].anim.x.setKey(time:0.1,value:999) }
    expect(vm.project == frozen && vm.revision == revision && vm.history.undoStack.count == undos,
           "direct child mutation cannot create a silent local override")
    let action = try ActionLibrary.capture(vm.project,name:"捕获来源",from:0,to:1)
    expect(action.bones[axle.id] != nil && action.layers[firstID] != nil &&
           action.bones[r1] == nil && action.bones[r2] == nil,
           "capture includes source bones and independent wrapper, not materialized copy keys")
    vm.mutate(label:"尝试将另一动作强行绑到引用骨骼",coalesce:0) {
        $0.actions!.append(ActionClip(name:"替换实例",duration:1,bones:[r1:move],layers:[:]))
    }
    expect(vm.project == frozen && vm.revision == revision && vm.history.undoStack.count == undos,
           "a host-authored action cannot shadow the referenced bone")
    var sourceDraft = frozen
    sourceDraft.layers[sourceDraft.layerIndex(group.id)!].visible = false
    let canonical = try sourceDraft.reconcilingLiveRigEdit(from:frozen)
    expect(canonical.layer(first.layers[group.id]!)?.visible == false &&
           canonical.layer(second.layers[group.id]!)?.visible == false &&
           canonical != sourceDraft,"prepared source edit includes both instances before publication")
    let exactAgain = try canonical.reconcilingLiveRigEdit(from:frozen)
    expect(exactAgain == canonical,"reviewed candidate revalidation is exact and idempotent")
    sourceDraft.bones[sourceDraft.boneIndex(r1)!].anim.x.setKey(time:0,value:999)
    do { _ = try sourceDraft.reconcilingLiveRigEdit(from:frozen)
        fatalError("cannot silently drop the unauthorized half of a source-plus-copy edit")
    } catch { checks += 1 }
    var deliberate = frozen
    try deliberate.unlinkRigReference(firstID)
    do { _ = try deliberate.reconcilingLiveRigEdit(from:frozen)
        fatalError("transaction must identify which wrapper was explicitly detached")
    } catch { checks += 1 }
    let authorized = try deliberate.reconcilingLiveRigEdit(from:frozen,detaching:[firstID])
    expect(authorized == deliberate,"only explicitly selected detaches reconcile")
    print("PASS live rig controller: \(checks) checks · two placements, weights, Switch, Smart/Actions, save/reopen, detach, undo")
}
