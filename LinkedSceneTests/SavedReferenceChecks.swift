import Foundation

@MainActor private final class SaveProbe {
    var values = [DocumentLibrary.SavedRevision]()
    var invalid = 0
}

@MainActor func savedReferenceChecks() async throws {
    let library = ProjectStore.library, model = AppModel()
    let events = SaveProbe()
    let observation = NotificationCenter.default.addObserver(forName:DocumentLibrary.didSaveRevision,object:nil,queue:nil) { notice in
        let receipt = library.savedRevision(from:notice)
        Task { @MainActor in
            guard let receipt else { events.invalid += 1; return }
            events.values.append(receipt)
            model.receivedSavedReference(receipt)
        }
    }
    defer {
        model.suspendSavedReferenceRefresh()
        NotificationCenter.default.removeObserver(observation)
    }
    var count = 0
    func check(_ value:Bool,_ label:String,line:Int = #line) {
        guard value else { fatalError("Saved-reference regression \(line): \(label); \(model.toast)") }
        count += 1
    }
    func settle() async throws { try await Task.sleep(nanoseconds:450_000_000) }
    func until(_ label:String,_ probe:() -> Bool) async throws {
        let end = Date().addingTimeInterval(6)
        while !probe(), Date() < end { try await Task.sleep(nanoseconds:20_000_000) }
        check(probe(),label)
    }
    func edit(_ src:Project,_ bone:UUID,_ x:Double) -> Project {
        var p = src
        p.bones[p.boneIndex(bone)!].anim.rotation.setKey(time:0,value:x,easing:.linear)
        return p
    }
    var source = Project(name:"演员源")
    let hips = Bone(name:"hips",head:Vec2(80,100),length:45)
    let forearm = Bone(name:"forearm",parentID:hips.id,head:Vec2(42,4),length:36)
    source.bones = [hips,forearm]
    let art = VectorArt(shapes:[VectorShape(fillHex:"#2060A0",commands:Shapes.rect(Rect(minX:80,minY:75,maxX:150,maxY:125)))])
    var root = Layer(name:"武术排练",kind:.group,order:0)
    let arm = Layer(name:"手臂",kind:.vector,parentID:root.id,order:1,art:art,bounds:art.bounds,boundBoneIDs:[forearm.id])
    root.childIDs = [arm.id]; source.layers = [root,arm]
    let sourceHandle = DocumentLibrary.draft(name:source.name)
    try library.save(source,to:sourceHandle)
    let hostHandle = DocumentLibrary.draft(name:"镜头")
    model.docID = hostHandle.id
    try await model.editReference(.attach(sourceHandle.id,root.id))
    try await model.editReference(.attach(sourceHandle.id,root.id))
    let initial = model.project
    let primary = initial.linkedSceneList[0], dormant = initial.linkedSceneList[1]
    let bone = primary.bones[forearm.id]!, other = dormant.bones[forearm.id]!
    let localID = primary.layers[arm.id]!
    model.setReferenceAuto(primary,enabled:true)
    defer {
        model.docID = hostHandle.id
        model.setReferenceAuto(primary,enabled:false)
        model.setReferenceFollowsSaves(primary,enabled:false)
    }
    model.resumeSavedReferenceRefresh()
    source = edit(source,forearm.id,12)
    try library.save(source,to:sourceHandle)
    try await until("explicit save emits an internal receipt") { events.values.filter { $0.id == sourceHandle.id }.count >= 2 }
    try await settle()
    check(model.project == initial && !model.referenceFollowsSaves(primary),"old on-open opt-in grants no ongoing access")
    check(model.setReferenceFollowsSaves(primary,enabled:true),"separate local opt-in")
    check(!model.referenceFollowsSaves(dormant),"permission is tied to one reference instance")
    var authored = model.project
    authored.layers[authored.layerIndex(localID)!].anim.x.setKey(time:0,value:37,easing:.linear)
    authored.bones[authored.boneIndex(bone)!].anim.scaleY.setKey(time:0,value:1.24,easing:.linear)
    model.project = authored; model.changed()
    let revision = model.revision, undoCount = model.history.undoStack.count
    let unsaved = edit(source,forearm.id,19)
    try await settle()
    check(model.project == authored && model.revision == revision,"unsaved source value is never seen")
    model.inputActive = true
    let oldReceiptCount = events.values.count
    try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<Void,Error>) in
        library.enqueueSave(unsaved,to:sourceHandle) { result in
            continuation.resume(with:result.map { _ in () })
        }
    }
    try await until("autosave emits the same typed receipt") { events.values.count == oldReceiptCount+1 }
    let superseded = events.values.last!
    source = edit(unsaved,forearm.id,-31)
    try library.save(source,to:sourceHandle)
    try await settle()
    check(model.project == authored && !library.stillSaved(superseded),"save during active editing waits and supersedes")
    check(try library.openSavedRevision(superseded) == nil,"superseded receipt cannot read newer bytes")
    let current = library.savedRevisions([sourceHandle.id]).first!
    let sourceBytes = try library.openSnapshot(id:sourceHandle.id).2
    check(try library.openSavedRevision(current) == source,"receipt opens only its actual persisted version")
    model.inputActive = false
    try await until("idle editor merges the latest whole rig") { model.project.bone(bone)?.anim.rotation.value(at:0) == -31 }
    check(model.revision == revision+1 && model.history.undoStack.count == undoCount+1,"exactly one native undoable edit")
    check(model.project.bone(other)?.anim.rotation.value(at:0) == 0,"did not refresh sibling without consent")
    check(model.project.bone(bone)?.anim.scaleY.value(at:0) == 1.24 &&
          model.project.layer(localID)?.anim.x.value(at:0) == 37,"keeps authored bone/layer overrides")
    let merged = model.project, newest = merged.linkedSceneList.first { $0.id == primary.id }!
    check(newest.layers == primary.layers && newest.bones == primary.bones && newest.groupID == primary.groupID &&
          newest.sourceModified == current.modified,"stable project, group and rig identity")
    check(try library.openSnapshot(id:sourceHandle.id).2 == sourceBytes,"never writes the source")
    let pack = FileManager.default.temporaryDirectory.appendingPathComponent("follow-saved.animuse-pack")
    try ProjectPack.save(merged,audioURL:nil,to:pack)
    let packed = try ProjectPack.load(Data(contentsOf:pack)).0
    check(packed == merged,"normal native pack path with no consent in payload")
    let distinctHost = DocumentLibrary.draft(name:"工程包副本")
    model.docID = distinctHost.id
    check(!model.referenceFollowsSaves(newest),"copied project cannot inherit consent")
    let writing = DocumentLibrary(directory:FileManager.default.temporaryDirectory.appendingPathComponent("Unrelated"))
    check(try writing.openSavedRevision(current) == nil,"receipt cannot authorize a different library")
    try writing.save(Project(name:"无关"),to:distinctHost)
    try await until("foreign notification cannot become a receipt") { events.invalid == 1 }
    model.docID = hostHandle.id

    // An identical save updates filesystem metadata but not editor history.
    let beforeIdentical = events.values.count
    try library.save(source,to:sourceHandle)
    try await until("identical save signalled") { events.values.count == beforeIdentical+1 }
    let identical = events.values.last!
    try await settle()
    check(model.project == merged && model.history.undoStack.count == undoCount+1,"same content is not another automatic edit")
    model.project = model.history.undo(current:merged,time:0)!.0
    model.changed()
    check(model.project == authored,"one undo restores pre-save snapshot and overrides")
    model.suspendSavedReferenceRefresh()
    model.resumeSavedReferenceRefresh()
    model.receivedSavedReference(identical)
    try await settle()
    check(model.project == authored,"same saved version cannot overwrite an undo on foreground return")

    // Remove an authored source object and ensure no partial write.
    var removed = source
    removed.layers.removeAll { $0.id == arm.id }
    removed.layers[removed.layerIndex(root.id)!].childIDs = []
    removed.layers.append(Layer(name:"替换内容",kind:.vector,parentID:root.id,order:1,art:art,bounds:art.bounds))
    removed.layers[removed.layerIndex(root.id)!].childIDs = [removed.layers.last!.id]
    model.toast = ""
    try library.save(removed,to:sourceHandle)
    try await until("ambiguous replacement is surfaced") { model.toast.contains("保留原画面") }
    check(model.project == authored,"does not drop a referenced limb or silently reset the whole rig")
    model.toast = ""
    model.portableMediaBusy = true
    let fresh = edit(source,forearm.id,42)
    try library.save(fresh,to:sourceHandle)
    try await settle()
    model.setReferenceFollowsSaves(primary,enabled:false)
    model.portableMediaBusy = false
    try await settle()
    check(model.project == authored,"revoking ongoing consent cancels queued work")
    check(model.setReferenceFollowsSaves(primary,enabled:true),"explicit new opt-in before window epoch test")
    model.portableMediaBusy = true
    try library.save(edit(fresh,forearm.id,45),to:sourceHandle)
    try await settle()
    model.documentEpoch = UUID(); model.docID = distinctHost.id
    model.resumeSavedReferenceRefresh()
    model.portableMediaBusy = false
    try await settle()
    check(model.project == authored,"old window cannot commit a pending save to the new document")
    print("PASS save-follow reference: \(count) checks; real explicit/queued local saves, scoped opt-in, exact revisions, rig and override preservation, one undo, pack isolation, destructive/race refusal")
}
