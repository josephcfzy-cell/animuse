import Foundation

/// Real document shelf -> active project -> two separately acted copies.
/// The host shim substitutes only for UI; undo, merge, playback, pack and
/// saved-version notifications all use the app implementations.
@MainActor func savedRigPerformanceChecks() async throws {
    let library = ProjectStore.library, vm = AppModel()
    var checks = 0
    func check(_ predicate:Bool, _ detail:String, line:Int = #line) {
        checks += 1
        if !predicate { fatalError("saved-rig regression at \(line): " + detail + " " + vm.toast) }
    }
    func refuses(_ detail:String, _ body:() throws -> Void) {
        do { try body(); check(false, detail) } catch { checks += 1 }
    }
    var actor = Project(name:"排练室")
    actor.duration = 2; actor.fps = 24; actor.canvasWidth = 320; actor.canvasHeight = 160
    let spine = Bone(name:"脊柱",head:Vec2(30,28),length:26)
    let arm = Bone(name:"前肢",parentID:spine.id,head:Vec2(56,28),length:17)
    var dial = Bone(name:"表情",head:Vec2(12,10),length:9)
    dial.anim.rotation.setKey(time:0,value:16)
    actor.bones = [spine,arm,dial]
    var root = Layer(name:"阿橘",kind:.group)
    let art = VectorArt(shapes:[VectorShape(fillHex:"#DD5544",
        commands:Shapes.rect(Rect(minX:30,minY:20,maxX:62,maxY:35)))])
    var sleeve = Layer(name:"衣袖",kind:.vector,parentID:root.id,order:2,art:art,bounds:art.bounds,
                       boundBoneIDs:[spine.id,arm.id],bindingMode:.smooth)
    sleeve.weightOverrides = [0:[spine.id:0.2,arm.id:0.8]]
    var mouth = Layer(name:"嘴形",kind:.switchLayer,parentID:root.id,order:3)
    // A separate, non-overlapping colour region makes the shot's mouth
    // selection, the hidden storage duplicate and source recolor observable.
    func drawing(_ name:String, _ hex:String, _ order:Int) -> Layer {
        let glyph = VectorArt(shapes:[VectorShape(fillHex:hex,
            commands:Shapes.rect(Rect(minX:100,minY:94,maxX:116,maxY:110)))])
        return Layer(name:name,kind:.vector,parentID:mouth.id,order:order,art:glyph,bounds:glyph.bounds)
    }
    let shut = drawing("闭嘴","#284DEF",4)
    let open = drawing("开口","#EB43CF",5)
    mouth.childIDs = [shut.id,open.id]
    mouth.anim.switchIndex.setKey(time:0,value:0)
    root.childIDs = [sleeve.id,mouth.id]
    actor.layers = [root,sleeve,mouth,shut,open]
    actor.smartBones = [SmartBone(name:"笑",boneID:dial.id,
        targets:[SmartBoneTarget(kind:.layerY,targetID:open.id,from:0,to:4)])]
    var clip = ActionClip(name:"挥手",duration:1,bones:[:],layers:[:])
    var wave = BoneAnimation()
    wave.x.setKey(time:0,value:0,easing:.linear)
    wave.x.setKey(time:1,value:10,easing:.linear)
    clip.bones[arm.id] = wave
    actor.actions = [clip]
    actor.actionInstances = [ActionInstance(clipID:clip.id,name:"挥手一",start:0,duration:1,weight:1,repeats:1)]
    let handle = DocumentLibrary.draft(name:actor.name)
    try library.save(actor,to:handle)
    var shot = Project(name:"本镜")
    shot.duration = 2; shot.fps = 24; shot.canvasWidth = 240; shot.canvasHeight = 120
    let target = DocumentLibrary.draft(name:shot.name)
    vm.docID = target.id; vm.project = shot
    try await vm.editReference(.attach(handle.id,root.id))
    let loaded = vm.project.fileLinkedSceneList[0], wrapper = loaded.groupID
    let actorID = loaded.layers[root.id]!, hand = loaded.bones[arm.id]!, body = loaded.bones[spine.id]!
    let cloth = loaded.layers[sleeve.id]!, lips = loaded.layers[mouth.id]!, vowel = loaded.layers[open.id]!
    check(vm.project.mayReferenceRig(vm.project.layer(wrapper)!) &&
          !vm.project.mayReferenceRig(vm.project.layer(actorID)!), "only the authorized wrapper is a new input")
    vm.mutate(label:"隐藏素材库",coalesce:0) { $0.layers[$0.layerIndex(wrapper)!].visible = false }
    @discardableResult func edit(_ command:AppModel.LocalReferenceEdit) throws -> UUID {
        try vm.editLocalReference(command,epoch:vm.documentEpoch,revision:vm.revision)
    }
    let leftID = try edit(.createRig(wrapper))
    let rightID = try edit(.createRig(wrapper))
    let left = vm.project.liveRigReferences[0], right = vm.project.liveRigReferences[1]
    check(left.sourceLayerID == actorID && right.sourceLayerID == actorID &&
          left.layers[wrapper] == nil && left.layers.count == loaded.layers.count &&
          left.bones.count == loaded.bones.count && left.assets.count == loaded.assets.count,
          "only the selected cached actor, not the storage wrapper or another file")
    check(vm.project.layer(leftID)?.anim.scaleX.value(at:0) == 0.75 &&
          vm.project.layer(rightID)?.anim.x.value(at:0) == -40, "initial placement accounts for the shot canvas")
    let leftArm = left.bones[hand]!, rightArm = right.bones[hand]!
    let leftCloth = left.layers[cloth]!, rightCloth = right.layers[cloth]!
    let leftMouth = left.layers[lips]!, rightMouth = right.layers[lips]!
    check(!vm.referenceFollowsSaves(left) && !vm.referenceAutoEnabled(left) &&
          !vm.setReferenceFollowsSaves(left,enabled:true) && !vm.referenceFollowsSaves(loaded),
          "creating either copy grants no read or automatic follow")
    check(vm.project.layer(leftCloth)?.weightOverrides?[0]?[leftArm] == 0.8 &&
          vm.project.layer(rightCloth)?.weightOverrides?[0]?[rightArm] == 0.8 &&
          left.smartBones.count == 1 && right.smartBones.count == 1,
          "both remapping hops carry skinning and Smart Bones")
    let hidden = Pose(project:vm.project,time:0.5)
    check(!hidden.isVisible(vm.project.layer(cloth)!) && hidden.isVisible(vm.project.layer(leftCloth)!) &&
          hidden.isVisible(vm.project.layer(rightCloth)!), "shelf eye never hides the performances")
    try vm.placeReference(left.id,at:0,x:4,y:0,scale:1,rotation:0,opacity:1)
    try vm.placeReference(right.id,at:0,x:94,y:0,scale:1,rotation:0,opacity:1)
    try edit(.rigChannel(leftID,sourceBone:hand,channel:.x,edit:.key(frame:12,value:45)))
    try edit(.rigLayerChannel(leftID,sourceLayer:cloth,channel:.opacity,edit:.key(frame:12,value:0.45)))
    try edit(.rigDrawing(leftID,sourceLayer:lips,edit:.key(frame:12,sourceChild:vowel)))
    let authored = vm.project
    let before = authored.evaluatingActions(at:0.5)
    check(before.bone(leftArm)?.anim.x.value(at:0.5) == 45 &&
          before.bone(rightArm)?.anim.x.value(at:0.5) == 5, "one private axis wins over the saved action")
    let beforePose = Pose(project:authored,time:0.5)
    check(beforePose.activeChild[leftMouth] == left.layers[vowel] &&
          beforePose.activeChild[rightMouth] == right.layers[loaded.layers[shut.id]!], "independent mouth drawing")
    var altered = actor
    altered.layers[altered.layerIndex(sleeve.id)!].art!.shapes[0].fillHex = "#33AB75"
    altered.layers[altered.layerIndex(shut.id)!].art!.shapes[0].fillHex = "#00896E"
    altered.layers[altered.layerIndex(sleeve.id)!].weightOverrides = [0:[spine.id:0.6,arm.id:0.4]]
    altered.layers[altered.layerIndex(mouth.id)!].childIDs = [open.id,shut.id]
    altered.layers[altered.layerIndex(mouth.id)!].anim.switchIndex.setKey(time:0,value:1)
    altered.actions![0].bones[arm.id]!.x.setKey(time:1,value:40,easing:.linear)
    altered.bones[altered.boneIndex(spine.id)!].anim.rotation.setKey(time:0,value:24)
    let detail = Layer(name:"新衣扣",kind:.vector,parentID:root.id,order:7,art:art,bounds:art.bounds,boundBoneIDs:[spine.id])
    altered.layers.append(detail)
    altered.layers[altered.layerIndex(root.id)!].childIDs.append(detail.id)
    try library.save(altered,to:handle)
    let receipt = library.savedRevisions([handle.id]).first!
    let savedBytes = try library.openSnapshot(id:handle.id).2
    let staged = try SavedReferenceRefresh.apply(receipt,links:[loaded],host:authored,hostID:target.id,library:library)!
    check(staged.layer(leftCloth)?.art?.shapes.first?.fillHex == "#33AB75" &&
          staged.evaluatingActions(at:0.5).bone(rightArm)?.anim.x.value(at:0.5) == 20,
          "saved receipt resolves both stages *before* assigning the editor")
    check(vm.project == authored, "loading and staging cannot publish")
    check(vm.setReferenceFollowsSaves(loaded,enabled:true),"explicitly authorize only the source shelf")
    defer {
        vm.setReferenceFollowsSaves(loaded,enabled:false)
        vm.suspendSavedReferenceRefresh()
    }
    let undos = vm.history.undoStack.count
    vm.resumeSavedReferenceRefresh()
    vm.receivedSavedReference(receipt)
    let end = Date().addingTimeInterval(8)
    while vm.revision > 0 && vm.project == authored && Date() < end {
        try await Task.sleep(nanoseconds:20_000_000)
    }
    let updated = vm.project
    check(updated == staged && vm.history.undoStack.count == undos+1, "automatic receipt commits whole update once")
    check(try library.openSnapshot(id:handle.id).2 == savedBytes,"no source write-back")
    let shelf = updated.fileLinkedSceneList[0], a = updated.liveRigReferences[0], b = updated.liveRigReferences[1]
    let newDetail = shelf.layers[detail.id]!
    check(shelf.sourceModified == receipt.modified && a.layers[newDetail] != nil && b.layers[newDetail] != nil &&
          a.layers[cloth] == leftCloth && b.layers[cloth] == rightCloth && a.bones[hand] == leftArm &&
          a.rigDrawingChannelList == authored.liveRigReferences[0].rigDrawingChannelList, "same identity and new wardrobe")
    check(updated.layer(leftCloth)?.weightOverrides?[0]?[leftArm] == 0.4 &&
          updated.layer(rightCloth)?.weightOverrides?[0]?[rightArm] == 0.4, "remapped upstream skin edit")
    check(updated.layer(leftID)?.anim.x.value(at:0) == 4 && updated.layer(rightID)?.anim.x.value(at:0) == 94,
          "shot positions stay independent")
    for frame in 0..<24 {
        let t = updated.frameClock.seconds(frame)
        let p = updated.evaluatingActions(at:t)
        check(abs(p.bone(rightArm)!.anim.x.value(at:t) - t*40) < 1e-7 &&
              abs(p.bone(leftArm)!.anim.x.value(at:t) - min(1,2*t)*45) < 1e-7 &&
              p.bone(a.bones[body])!.anim.rotation.value(at:t) == 24 &&
              p.bone(b.bones[body])!.anim.rotation.value(at:t) == 24, "saved and private clocks at frame \(frame)")
        let pose = Pose(project:updated,time:t)
        check(pose.activeChild[leftMouth] == a.layers[loaded.layers[frame < 12 ? shut.id : open.id]!] &&
              pose.activeChild[rightMouth] == b.layers[loaded.layers[shut.id]!] &&
              updated.layer(rightCloth)!.anim.opacity.value(at:t) == 1 &&
              abs(updated.layer(leftCloth)!.anim.opacity.value(at:t) - (1 - min(1,2*t)*0.55)) < 1e-7,
              "reordered drawings follow original UUID, not ordinal, at frame \(frame)")
    }
    let pack = FileManager.default.temporaryDirectory.appendingPathComponent("saved-actor.animuse-pack")
    try ProjectPack.save(updated,audioURL:nil,to:pack)
    let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
    check(reopened == updated, "pack retains both bridge and performance without file access")
    var malformed = reopened
    let rigIndex = malformed.linkedSceneList.firstIndex(where:{ $0.id == a.id })!
    let misplaced = malformed.linkedScenes?[rigIndex].bones.removeValue(forKey:hand)
    malformed.linkedScenes?[rigIndex].bones[UUID()] = misplaced
    refuses("foreign source ID on a performance") { try ProjectFile.validate(malformed) }
    var incompatible = altered
    incompatible.layers[incompatible.layerIndex(root.id)!].kind = .switchLayer
    var copy = updated
    refuses("source may not turn into non-group") {
        try LinkedScenes.refresh(loaded.id,source:incompatible,hostID:target.id,in:&copy)
    }
    check(copy == updated && !LinkedScenes.unlink(loaded.id,in:&copy) && copy == updated,
          "incompatible source or unlink cannot leave a partial or orphan performance")
    var mixed = updated
    try LinkedScenes.attach(source:actor,sourceID:handle.id,hostID:target.id,to:&mixed)
    let full = mixed.fileLinkedSceneList.last!.groupID
    refuses("whole document is not a single actor selection") { _ = try mixed.makeRigReference(to:full) }
    refuses("nested child is not a shelf wrapper") { _ = try mixed.makeRigReference(to:actorID) }
    refuses("performance cannot feed another") { _ = try mixed.makeRigReference(to:leftID) }
    // Feed the real active watcher a valid document which no longer
    // contains a supported rig root. A failed save may not advance revision,
    // record an undo, change artwork or wipe the three private tracks.
    func protectedBytes(_ p:Project) throws -> Data {
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        var out = try enc.encode([p.layer(leftCloth)?.art,p.layer(rightCloth)?.art])
        let take = p.liveRigReferences[0]
        out += try enc.encode(take.rigBoneChannelList)
        out += try enc.encode(take.rigLayerChannelList)
        out += try enc.encode(take.rigDrawingChannelList)
        return out
    }
    let previousBytes = try protectedBytes(updated)
    let priorRevision = vm.revision
    vm.toast = ""
    try library.save(incompatible,to:handle)
    let incompatibleReceipt = library.savedRevisions([handle.id]).first!
    vm.receivedSavedReference(incompatibleReceipt)
    let refusalDeadline = Date().addingTimeInterval(8)
    while !vm.toast.contains("保留原画面") && Date() < refusalDeadline {
        try await Task.sleep(nanoseconds:20_000_000)
    }
    let afterFailure = try protectedBytes(vm.project)
    check(vm.toast.contains("保留原画面") && vm.project == updated && vm.revision == priorRevision &&
          vm.history.undoStack.count == undos+1 && previousBytes == afterFailure,
          "incompatible saved revision leaves previous artwork and three private tracks byte-identical")
    let wrong = DocumentLibrary.draft(name:"无关角色")
    var wrongActor = actor; wrongActor.layers[0].id = UUID()
    wrongActor.layers[1].parentID = wrongActor.layers[0].id
    wrongActor.layers[2].parentID = wrongActor.layers[0].id
    try library.save(wrongActor,to:wrong)
    do {
        try await vm.editReference(.relink(shelf.id,wrong.id))
        check(false,"relinking a different root must not succeed")
    } catch {
        check(vm.project == updated && vm.revision == priorRevision && vm.history.undoStack.count == undos+1,
              "incompatible relink rejects before publication")
    }
    vm.suspendSavedReferenceRefresh()
    let previous = vm.history.undo(current:vm.project,time:0)!.0
    vm.project = previous
    check(vm.project == authored,"undo restores saved revision, copies and performances together")
    try library.save(altered,to:handle)
    let recovered = library.savedRevisions([handle.id]).first!
    check(try library.openSavedRevision(incompatibleReceipt) == nil,"obsolete receipt cannot fetch the recovery version")
    try await vm.editReference(.refresh(loaded.id,reset:false))
    var sameContent = staged
    sameContent.linkedScenes?[0].sourceModified = recovered.modified
    let recoveredBytes = try protectedBytes(vm.project)
    check(vm.project == sameContent && recoveredBytes == previousBytes,
          "explicit manual refresh recovers the updated source, retaining exact local performance bytes")
    try edit(.releaseRig(leftID))
    try edit(.releaseRig(rightID))
    try await vm.editReference(.unlink(loaded.id))
    check(vm.project.linkedSceneList.isEmpty &&
          vm.project.evaluatingActions(at:0.5).bone(rightArm)?.anim.x.value(at:0.5) == 20 &&
          vm.project.evaluatingActions(at:0.5).bone(leftArm)?.anim.x.value(at:0.5) == 45,
          "detach then release shelf preserves the performed action as editable native content")
    if let path = ProcessInfo.processInfo.environment["LINKED_SCENE_OUTPUT"] {
        let dir = URL(fileURLWithPath:path).appendingPathComponent("Performances")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        for (name,p) in [("before",authored),("saved",reopened),("detached",vm.project)] {
            try Orrery.save(p,as:name,to:dir)
            for frame in 0..<24 {
                let svg = try StandaloneSVG.encode(p,time:p.frameClock.seconds(frame))
                try svg.write(to:dir.appendingPathComponent("\(name)-\(frame).svg"))
            }
        }
    }
    try await relinkSavedBitmapPerformance()
    print("PASS saved-project rig performances: \(checks) checks; two private takes, 24 poses, source save, remapped skin/Smart/Action and Switch, shelf opt-in, pack, rollback and undo.")
}

/// A recovered master with the same IDs may update the wardrobe, but not
/// acquire permissions from the missing file or reuse detached image bytes.
@MainActor private func relinkSavedBitmapPerformance() async throws {
    let library = ProjectStore.library, vm = AppModel()
    let master = DocumentLibrary.draft(name:"服饰")
    let backup = DocumentLibrary.draft(name:"服饰 · 新版")
    let host = DocumentLibrary.draft(name:"舞台")
    let original = "iVBORw0KGgoAAAANSUhEUgAAAAwAAAAMCAYAAABWdVznAAAAGElEQVR4nGNc5fb6PwMJgIkUxaMaRpIGAKL7AvIuKA+5AAAAAElFTkSuQmCC"
    let newColor = "iVBORw0KGgoAAAANSUhEUgAAAAwAAAAMCAYAAABWdVznAAAAGElEQVR4nGOUPnHnPwMJgIkUxaMaRpIGAGJjAtb1XCWNAAAAAElFTkSuQmCC"
    let badge = Asset(name:"徽章",pngBase64:original)
    let arm = Bone(name:"手臂",head:Vec2(12,20),length:18)
    var actor = Project(name:"服饰")
    var root = Layer(name:"角色",kind:.group)
    let patch = Layer(name:"袖标",kind:.image,parentID:root.id,order:1,assetID:badge.id,
                      bounds:Rect(minX:12,minY:14,maxX:24,maxY:26),boundBoneIDs:[arm.id],bindingMode:.rigid)
    root.childIDs = [patch.id]
    actor.layers = [root,patch]; actor.bones = [arm]; actor.assets = [badge]
    try library.save(actor,to:master)
    vm.project = Project(name:"舞台"); vm.docID = host.id
    try await vm.editReference(.attach(master.id,root.id))
    let shelf = vm.project.fileLinkedSceneList[0], cachedBadge = shelf.assets[badge.id]!
    let cachedArm = shelf.bones[arm.id]!
    @discardableResult func edit(_ request:AppModel.LocalReferenceEdit) throws -> UUID {
        try vm.editLocalReference(request,epoch:vm.documentEpoch,revision:vm.revision)
    }
    let take = try edit(.createRig(shelf.groupID))
    try edit(.rigChannel(take,sourceBone:cachedArm,channel:.rotation,edit:.key(frame:0,value:40)))
    let previous = vm.project, performance = previous.liveRigReferences[0]
    let privateBadge = performance.assets[cachedBadge]!, privateArm = performance.bones[cachedArm]!
    let privatePatch = performance.layers[shelf.layers[patch.id]!]!
    func color(_ id:UUID) -> String? { vm.project.assets.first(where:{ $0.id == id })?.pngBase64 }
    precondition(Set([badge.id,cachedBadge,privateBadge]).count == 3 && previous.assets.count == 2)
    precondition(previous.layer(privatePatch)?.assetID == privateBadge && color(privateBadge) == original)
    vm.setReferenceAuto(shelf,enabled:true)
    precondition(vm.setReferenceFollowsSaves(shelf,enabled:true) && vm.referenceAutoEnabled(shelf))
    defer {
        UserDefaults.standard.removeObject(forKey:ReferenceShelf.preferenceKey(shelf,hostID:host.id))
        UserDefaults.standard.removeObject(forKey:SavedReferenceRefresh.permission(shelf,hostID:host.id))
    }
    try library.delete(id:master.id)
    do {
        try await vm.editReference(.refresh(shelf.id,reset:false))
        fatalError("missing file should be retained offline, not reported as updated")
    } catch { precondition(vm.project == previous && color(privateBadge) == original) }
    actor.assets[0].pngBase64 = newColor
    actor.bones[0].anim.rotation.setKey(time:0,value:12)
    let backupBytes = try library.save(actor,to:backup)
    let undos = vm.history.undoStack.count
    try await vm.editReference(.relink(shelf.id,backup.id))
    let rebound = vm.project.fileLinkedSceneList[0], linked = vm.project.liveRigReferences[0]
    precondition(rebound.sourceID == backup.id && rebound.id == shelf.id && vm.history.undoStack.count == undos+1)
    precondition(!vm.referenceAutoEnabled(rebound) && !vm.referenceFollowsSaves(rebound))
    precondition(linked.assets == performance.assets && linked.rigBoneChannelList == performance.rigBoneChannelList)
    precondition(vm.project.bone(cachedArm)?.anim.rotation.value(at:0) == 12 &&
                 vm.project.bone(privateArm)?.anim.rotation.value(at:0) == 40)
    precondition(color(cachedBadge) == newColor && color(privateBadge) == newColor)
    let unchanged = try library.openSnapshot(id:backup.id).2
    precondition(unchanged == backupBytes)
    try edit(.releaseRig(take))
    actor.assets[0].pngBase64 = original
    try library.save(actor,to:backup)
    try await vm.editReference(.refresh(rebound.id,reset:false))
    precondition(color(cachedBadge) == original && color(privateBadge) == newColor &&
                 vm.project.layer(privatePatch)?.assetID == privateBadge)
    let stored = try library.save(vm.project,to:host)
    try library.delete(id:backup.id)
    let (offline,_,readBytes) = try library.openSnapshot(id:host.id)
    precondition(readBytes == stored && offline == vm.project && offline.liveRigReferences.isEmpty)
    print("PASS saved-rig bitmap relink · missing file, matching identity, private keys, separate PNGs, grant isolation, release and offline reopen.")
}
