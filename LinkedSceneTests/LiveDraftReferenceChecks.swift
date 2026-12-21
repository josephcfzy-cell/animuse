import Foundation

@MainActor func liveDraftReferenceChecks() async throws {
    var assertions = 0
    func check(_ value:Bool,_ label:String,line:Int = #line) {
        guard value else { fatalError("Draft-reference regression \(line): \(label)") }
        assertions += 1
    }
    func rejects(_ label:String,_ f:() throws -> Void) {
        do { try f(); fatalError("Expected rejection: \(label)") }
        catch { assertions += 1 }
    }

    let hub = LiveReferenceDrafts.shared, library = ProjectStore.library
    let source = AppModel(), host = AppModel(), duplicate = AppModel()
    defer {
        source.unregisterDraftReferenceWindow()
        host.unregisterDraftReferenceWindow()
        duplicate.unregisterDraftReferenceWindow()
    }
    var original = Project(name:"双窗口 · 原画")
    original.canvasWidth = 480; original.canvasHeight = 300
    original.camera.x.defaultValue = 240; original.camera.y.defaultValue = 150
    original.duration = 2; original.fps = 24
    let pelvis = Bone(name:"骨盆",head:Vec2(166,160),length:46,restAngle:-90)
    let thigh = Bone(name:"大腿",parentID:pelvis.id,head:Vec2.zero,length:84,restAngle:180)
    original.bones = [pelvis,thigh]
    var group = Layer(name:"人物",kind:.group)
    let ink = VectorArt(shapes:[VectorShape(fillHex:"#ED514E",commands:Shapes.rect(Rect(minX:149,minY:160,maxX:182,maxY:240)))])
    let leg = Layer(name:"腿部",kind:.vector,parentID:group.id,order:0,art:ink,bounds:ink.bounds,boundBoneIDs:[thigh.id],bindingMode:.rigid)
    group.childIDs = [leg.id]
    original.layers = [group,leg]
    let origin = DocumentLibrary.draft(name:original.name)
    let saved = try library.save(original,to:origin)
    source.docID = origin.id; source.project = original
    source.registerDraftReferenceWindow(visible:true,active:true)

    var scene = Project(name:"双窗口 · 镜头")
    scene.canvasWidth = 480; scene.canvasHeight = 300; scene.duration = 2
    scene.camera.x.defaultValue = 240; scene.camera.y.defaultValue = 150
    let target = DocumentLibrary.draft(name:scene.name)
    host.docID = target.id; host.project = scene
    try await host.editReference(.attach(origin.id,group.id))
    let link = host.project.fileLinkedSceneList[0]
    let bone = link.bones[thigh.id]!, layer = link.layers[leg.id]!
    host.mutate(label:"本镜局部覆盖",coalesce:0) { p in
        p.layers[p.layerIndex(layer)!].anim.x.setKey(time:0,value:17,easing:.linear)
        p.bones[p.boneIndex(bone)!].anim.scaleY.setKey(time:0,value:1.22,easing:.linear)
    }
    let stableHost = host.project, hostRevision = host.revision, hostHistory = host.history.undoStack.count
    let hostBytes = try library.save(stableHost,to:target)
    host.registerDraftReferenceWindow(visible:true,active:false)
    let latestLink = host.project.fileLinkedSceneList[0]

    rejects("no publisher opt-in") { _ = try host.beginLiveReferencePreview(latestLink) }
    check(source.offerLiveReferenceDraft(true) && source.offersLiveReferenceDraft,"independent source explicit opt-in")
    check(!host.offersLiveReferenceDraft && !host.referenceFollowsSaves(latestLink),"no source or file consent granted to viewer")
    let permit = try host.beginLiveReferencePreview(latestLink)
    defer { hub.end(permit) }
    let v0 = try hub.stamp(permit)
    let p0 = try hub.fetch(permit,expecting:v0)
    check(p0.project == original,"exact published source and revision")
    rejects("source window cannot grant itself a receiver route") { _ = try source.beginLiveReferencePreview(latestLink) }
    rejects("made-up source needs a real linked scope") {
        var fake = latestLink; fake.sourceID = "no-authorization"
        _ = try host.beginLiveReferencePreview(fake)
    }

    // There is deliberately no saved-source signalling, and no file write
    // follows this normal authored edit in the host.
    source.mutate(label:"来源未保存膝部动画",coalesce:0) { p in
        p.bones[p.boneIndex(thigh.id)!].anim.rotation.setKey(time:0,value:46,easing:.linear)
    }
    let v1 = try hub.stamp(permit)
    check(v1.sequence > v0.sequence && v1.revision == source.revision,"revision advances before any save")
    rejects("no stale render can use a newer source") { _ = try hub.fetch(permit,expecting:v0) }
    let snapshot = try hub.fetch(permit,expecting:v1)
    let draft = try LiveDraftReferenceFrame.make(host:host.project,hostID:target.id,link:latestLink,source:snapshot.project)
    let drawn = Pose(project:draft,time:0), old = Pose(project:host.project,time:0)
    check(draft.bone(bone)?.anim.rotation.value(at:0) == 46 && drawn.boneTail(draft.bone(bone)!).distance(to:old.boneTail(host.project.bone(bone)!)) > 40,
          "native unsaved source changes the posed rig")
    check(draft.bone(bone)?.anim.scaleY.value(at:0) == 1.22 && draft.layer(layer)?.anim.x.value(at:0) == 17,
          "retains independent local bone/layer overrides")
    let merged = draft.fileLinkedSceneList[0]
    check(merged.id == link.id && merged.groupID == link.groupID && merged.bones == link.bones &&
          merged.sourceModified == latestLink.sourceModified,"all original IDs and real saved provenance retained")
    let paint = try StandaloneSVG.encode(draft,time:0), savedPaint = try StandaloneSVG.encode(stableHost,time:0)
    check(paint != savedPaint,"native SVG pixels receive unsaved stage changes")
    let unchangedHostBytes = try library.openSnapshot(id:target.id).2
    check(host.project == stableHost && host.revision == hostRevision &&
          host.history.undoStack.count == hostHistory && unchangedHostBytes == hostBytes,
          "viewer does not save, change the host, or add history")
    check(try library.openSnapshot(id:origin.id).2 == saved,"render truly happened before any filesystem save")
    if let path = ProcessInfo.processInfo.environment["LIVE_DRAFT_EVIDENCE"] {
        let dir = URL(fileURLWithPath:path,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        try savedPaint.write(to:dir.appendingPathComponent("saved.svg"))
        try paint.write(to:dir.appendingPathComponent("unsaved.svg"))
    }

    source.mutate(label:"来源继续编辑",coalesce:0) { p in
        p.bones[p.boneIndex(thigh.id)!].anim.rotation.setKey(time:0,value:-28,easing:.linear)
    }
    let v2 = try hub.stamp(permit)
    check(v2.sequence > v1.sequence && v2.revision == v1.revision+1,"monotonic rapid source edits")
    rejects("superseded painter stamp cannot read") { _ = try hub.fetch(permit,expecting:v1) }
    let editedAgain = try hub.fetch(permit,expecting:v2).project
    source.project.bones[source.project.boneIndex(thigh.id)!].name = "尚未发出版本的临时更改"
    check(try hub.fetch(permit,expecting:v2).project == editedAgain,
          "a published revision is an immutable snapshot, not a getter into mutable drag state")
    source.project = editedAgain
    var structurallyInvalid = editedAgain
    structurallyInvalid.layers = [Layer(name:"替代",kind:.vector,art:ink,bounds:ink.bounds)]
    rejects("missing original rig stays off screen") {
        _ = try LiveDraftReferenceFrame.make(host:stableHost,hostID:target.id,link:latestLink,source:structurallyInvalid)
    }
    check(host.project == stableHost,"refused native preview leaves saved stage unchanged")

    // Consent is bound to an exact live source window. Never pick a duplicate.
    duplicate.docID = origin.id
    duplicate.project = original
    duplicate.registerDraftReferenceWindow(visible:true,active:false)
    rejects("ambiguous source window invalidates existing painter") { _ = try hub.stamp(permit) }
    rejects("ambiguous source cannot be newly selected") { _ = try host.beginLiveReferencePreview(latestLink) }
    check(!duplicate.offerLiveReferenceDraft(true),"duplicate cannot take over an offer")
    duplicate.unregisterDraftReferenceWindow()
    rejects("old permit does not revive after duplicate closes") { _ = try hub.stamp(permit) }
    let renewed = try host.beginLiveReferencePreview(latestLink)
    let fresh = try hub.stamp(renewed)
    check(fresh.revision == v2.revision,"new preview chooses the original publisher, not duplicate contents")

    source.revision += 1
    check(source.offerLiveReferenceDraft(false),"revocation does not wait for a pending version notification")
    rejects("turning off publication invalidates cached revisions") { _ = try hub.fetch(renewed,expecting:fresh) }
    source.advanceDraftReferenceVersion()
    check(source.offerLiveReferenceDraft(true),"explicit republish")
    rejects("republishing does not revive old permits") { _ = try hub.stamp(renewed) }
    let background = try host.beginLiveReferencePreview(latestLink)
    source.registerDraftReferenceWindow(visible:false,active:false)
    rejects("backgrounding unpublishes and revokes") { _ = try hub.stamp(background) }
    source.registerDraftReferenceWindow(visible:true,active:true)
    check(!source.offersLiveReferenceDraft,"foreground return requires separate opt-in")
    rejects("no automatic re-share on returning") { _ = try host.beginLiveReferencePreview(latestLink) }

    check(source.offerLiveReferenceDraft(true),"republish after lifecycle stop")
    let paused = try host.beginLiveReferencePreview(latestLink)
    source.registerDraftReferenceWindow(visible:true,active:false)
    rejects("inactive windows do not render") { _ = try hub.stamp(paused) }
    source.registerDraftReferenceWindow(visible:true,active:true)
    check((try hub.stamp(paused)).revision == source.revision,"foreground resume uses fresh sequence")
    host.documentEpoch = UUID()
    check(host.livePreviewLink(paused) == nil,"old preview cannot bind to a new host epoch")
    rejects("host change revokes immediately before the view lifecycle callback") { _ = try hub.stamp(paused) }
    host.registerDraftReferenceWindow(visible:true,active:true)
    let oldSourcePermit = try host.beginLiveReferencePreview(latestLink)
    source.documentEpoch = UUID()
    rejects("source switch revokes the snapshot before the view lifecycle callback") { _ = try hub.stamp(oldSourcePermit) }
    source.registerDraftReferenceWindow(visible:true,active:true)
    check(!source.offersLiveReferenceDraft,"source epoch erases publication")

    check(source.offerLiveReferenceDraft(true),"source can explicitly republish new epoch")
    let closed = try host.beginLiveReferencePreview(latestLink)
    hub.end(closed)
    rejects("closing preview revokes receipt directly") { _ = try hub.stamp(closed) }
    source.unregisterDraftReferenceWindow()
    rejects("closing publisher leaves no read path") { _ = try host.beginLiveReferencePreview(latestLink) }
    check(try library.openSnapshot(id:origin.id).2 == saved && library.openSnapshot(id:target.id).2 == hostBytes,
          "neither local file was modified by repeated live drafts")
    print("PASS live draft references: \(assertions) checks; true pre-save native rig frames, overrides, exact revisions, duplicate/close/revoke and disk isolation")
}
