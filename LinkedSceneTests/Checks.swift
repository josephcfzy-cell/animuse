import Foundation

private var count = 0
private func check(_ success: @autoclosure () -> Bool, _ detail: String, line: Int = #line) {
    count += 1
    if !success() { fatalError("Reference regression at \(line): \(detail)") }
}
private func fails(_ message: String, _ block: () throws -> Void) {
    do { try block(); fatalError("Expected rejection: \(message)") }
    catch { count += 1 }
}
private func fixture() throws -> Project {
    var source = Project(name: "花园 · 源")
    source.duration = 9
    source.fps = 24
    source.camera.zoom.setKey(time: 1, value: 6)
    source.audio = AudioTrack(fileName: "private.wav", displayName: "独立声音", duration: 9)
    source.markers = [Marker(time: 3, name: "镜头")]
    let body = Bone(name: "身体"), side = Bone(name: "侧身")
    let handle = Bone(name: "手柄", head: Vec2(15, 25), isIKTarget: true)
    let hand = Bone(name: "手", parentID: body.id, head: Vec2(30, 0), ikTargetID: handle.id)
    let driver = Bone(name: "控制")
    source.bones = [body, side, hand, handle, driver]
    let set = try source.addRigSet(name: "角色角度", roots: [body.id, side.id])
    try source.switchRig(id: set, rootID: side.id, at: 1)
    let asset = Asset(name: "人物", pngBase64: "YWJj")
    source.assets = [asset, Asset(name: "未用", pngBase64: "ZA==")]
    var top = Layer(name: "演员组", kind: .group, order: -30)
    top.anim.x.setKey(time: 0, value: 12)
    top.anim.y.setKey(time: 0, value: 15)
    var sw = Layer(name: "表情", kind: .switchLayer, parentID: top.id, order: -20)
    sw.anim.x.setKey(time: 0, value: 8)
    let mask = Layer(name: "遮罩", kind: .vector, parentID: top.id, order: -15)
    var l = Layer(name: "近景", kind: .image, parentID: sw.id, order: -10, assetID: asset.id,
                  boundBoneIDs: [hand.id], bindingMode: .smooth)
    l.weightOverrides = [0: [hand.id: 1]]; l.maskLayerID = mask.id
    l.planeDistance = 10
    let other = Layer(name: "背影", kind: .vector, parentID: sw.id, order: -5, boundBoneIDs: [side.id])
    sw.childIDs = [l.id, other.id]
    sw.anim.switchIndex.setKey(time: 0.01, value: 0)
    sw.anim.switchIndex.setKey(time: 1, value: 1)
    top.childIDs = [sw.id, mask.id]
    let unrelated = Layer(name: "其他", kind: .vector, order: 100)
    source.layers = [top, sw, mask, l, other, unrelated]
    source.smartBones = [SmartBone(name: "控制", boneID: driver.id,
        targets: [SmartBoneTarget(kind: .layerY, targetID: l.id, from: 0, to: 3)])]
    return source
}

@main enum Tests {
    @MainActor static func main() async throws {
        try await savedReferenceChecks()
        try await liveDraftReferenceChecks()
        try runLiveRigChecks()
        try await savedRigPerformanceChecks()
        let library = ProjectStore.library
        var source = try fixture()
        let sourceHandle = DocumentLibrary.draft(name: source.name)
        let oldSourceBytes = try library.save(source, to: sourceHandle)
        var host = Project(name: "本地镜头")
        let local = Layer(name: "本地前景", kind: .vector, order: 25)
        host.layers.append(local)
        host.audio = AudioTrack(fileName: "voice.wav", displayName: "本镜配音", duration: 3)
        host.markers = [Marker(time: 0.5, name: "剧情")]
        host.camera.zoom.setKey(time: 0, value: 1.2)
        let hostHandle = DocumentLibrary.draft(name: host.name)
        try library.save(host, to: hostHandle)
        let vm = AppModel()
        vm.docID = hostHandle.id; vm.project = host
        let preview = try await vm.previewReferenceSource(sourceHandle.id)
        check(preview.roots.count == 2 && preview.count == 6 && vm.project == host, "preview does not attach")
        try await vm.editReference(.attach(sourceHandle.id, source.layers[0].id))
        let first = vm.project.linkedSceneList[0]
        check(vm.revision == 1 && vm.history.undoStack.count == 1, "one reversible edit")
        check(vm.selection.layerID == first.groupID && vm.project.layers.count == 7, "selected branch + local + wrapper")
        check(vm.project.duration == host.duration && vm.project.fps == host.fps && vm.project.camera == host.camera &&
              vm.project.markers == host.markers && vm.project.audio == host.audio, "host timing and sound untouched")
        check(first.assets.count == 1 && vm.project.assets.count == 1, "copy only referenced visuals")
        check(first.layers.count == 5 && !first.layers.keys.contains(source.layers[5].id), "subtree scope")
        check(first.bones.count == 5 && first.smartBones.count == 1 && first.rigs.count == 1, "driver, IK target and variant closure")
        let imageID = first.layers[source.layers[3].id]!
        let image = vm.project.layer(imageID)!
        let handID = first.bones[source.bones[2].id]!
        check(image.maskLayerID == first.layers[source.layers[2].id] && image.assetID == first.assets[source.assets[0].id], "remap stencil and image")
        check(image.weightOverrides?[0]?[handID] == 1 && image.boundBoneIDs == [handID], "remap painted weights")
        check(vm.project.bone(handID)?.ikTargetID == first.bones[source.bones[3].id], "remap IK target")
        check(vm.project.smartBoneList[0].targets.first?.targetID == imageID, "remap Smart Bone target")
        check(vm.project.rigSetList[0].switches[0].rootID == first.bones[source.bones[1].id], "remap rig cuts")
        check(vm.project.renderOrder.first?.id == local.id, "source draw order isolated from host order")
        check(vm.project.renderOrder.dropFirst().map(\.name) == source.renderOrder.filter { $0.name != "其他" }.map(\.name), "source switches stack as before")
        let groupIndex = vm.project.layerIndex(first.groupID)!
        vm.project.layers[groupIndex].anim.x.setKey(time: 0, value: 7)
        let posed = Pose(project: vm.project, time: 0.5)
        check(posed.layerTransform[imageID]?.apply(.zero).x == 27, "nested group translation 7 + 12 + 8 exactly once")
        check(posed.isVisible(image), "initial angle visible")
        check(!Pose(project: vm.project, time: 1.5).isVisible(image), "new angle hidden on cue")
        let assetURL = library.list().first { $0.id == sourceHandle.id }!.url
        let bytes = try Data(contentsOf: assetURL)
        check(bytes == oldSourceBytes, "source file stays byte-identical")
        let topID = first.layers[source.layers[0].id]!
        vm.project.layers[vm.project.layerIndex(topID)!].anim.x.setKey(time: 0, value: 81)
        vm.project.layers[vm.project.layerIndex(imageID)!].planeDistance = 6
        vm.project.bones[vm.project.boneIndex(handID)!].anim.y.setKey(time: 0, value: 4)
        try library.save(vm.project, to: hostHandle)
        vm.project = try library.open(id: hostHandle.id).0
        check(vm.project.linkedSceneList.first == first, "persistent local maps and source fingerprints")
        source.layers[0].anim.x.setKey(time: 0, value: 45)
        source.layers[0].anim.y.setKey(time: 0, value: 49)
        source.layers[3].name = "上游改名"; source.layers[3].planeDistance = 16
        source.assets[0].pngBase64 = "bmV3"
        source.bones[2].anim.y.setKey(time: 0, value: 60)
        source.bones[2].anim.scaleX.setKey(time: 0, value: 1.2)
        try library.save(source, to: sourceHandle)
        let fixed = vm.project
        try await vm.editReference(.refresh(first.id, reset: false))
        check(vm.project.layer(first.groupID)?.anim.x.value(at: 0) == 7, "host placement persists")
        check(vm.project.layer(topID)?.anim.x.value(at: 0) == 81 && vm.project.layer(topID)?.anim.y.value(at: 0) == 49, "local X and fresh source Y")
        check(vm.project.layer(imageID)?.planeDistance == 6 && vm.project.layer(imageID)?.name == "上游改名", "local depth and source rename")
        check(vm.project.bone(handID)?.anim.y.value(at: 0) == 4 && vm.project.bone(handID)?.anim.scaleX.value(at: 0) == 1.2, "bone overrides per channel")
        check(vm.project.assets.first?.pngBase64 == "bmV3", "asset refreshed")
        check(vm.project.linkedSceneList[0].cuts == first.cuts && vm.project.linkedSceneList[0].rigs == first.rigs, "stable group and cut IDs")
        let refreshed = vm.project
        let undo = vm.history.undo(current: refreshed, time: 0)!
        check(undo.0 == fixed, "undo entire update")
        let redo = vm.history.redo(current: undo.0, time: 0)!
        check(redo.0 == refreshed, "redo entire update")
        try await vm.editReference(.refresh(first.id, reset: true))
        check(vm.project.layer(topID)?.anim.x.value(at: 0) == 45 && vm.project.layer(imageID)?.planeDistance == 16,
              "explicit reset restores source tracks")
        check(vm.project.layer(first.groupID)?.anim.x.value(at: 0) == 7, "reset never resets wrapper")
        let package = FileManager.default.temporaryDirectory.appendingPathComponent("linked.animuse-pack")
        try ProjectPack.save(vm.project, audioURL: nil, to: package)
        let (loaded, _, _) = try ProjectPack.load(Data(contentsOf: package))
        check(loaded == vm.project && loaded.linkedSceneList.count == 1, "archive persistence")
        let beforeAuto = vm.project
        let current = beforeAuto.linkedSceneList[0]
        check(!vm.referenceAutoEnabled(current), "auto refresh off by default")
        vm.setReferenceAuto(current, enabled: true)
        defer { UserDefaults.standard.removeObject(forKey: ReferenceShelf.preferenceKey(current, hostID: hostHandle.id)) }
        check(vm.referenceAutoEnabled(current), "explicit preference persisted")
        let originalID = vm.docID
        vm.docID = DocumentLibrary.draft(name: "imported").id
        check(!vm.referenceAutoEnabled(current), "a copied package cannot inherit permission")
        vm.docID = originalID
        source.layers[3].name = "自动刷新"
        try library.save(source, to: sourceHandle)
        // Force a revision signal even on coarse-grained filesystems.
        vm.project.linkedScenes?[0].sourceModified = nil
        let beforeRevision = vm.revision
        vm.refreshReferencesOnOpen()
        let limit = Date().addingTimeInterval(4)
        while vm.revision == beforeRevision && Date() < limit { await Task.yield() }
        check(vm.project.layer(imageID)?.name == "自动刷新" && vm.revision == beforeRevision + 1, "opt-in on-open merge")
        vm.setReferenceAuto(current, enabled: false)
        let saved = vm.project
        let renamed = try library.rename(sourceHandle, project: source, to: "新的来源名")
        do {
            try await vm.editReference(.refresh(first.id, reset: false))
            fatalError("missing source")
        } catch { check(vm.project == saved, "rename leaves last visual snapshot intact") }
        try await vm.editReference(.relink(first.id, renamed.1.id))
        check(vm.project.linkedSceneList[0].sourceID == renamed.1.id && vm.project.layer(imageID) != nil, "relink with persistent IDs")
        try await vm.editReference(.attach(renamed.1.id, nil))
        let second = vm.project.linkedSceneList[1]
        check(Set(first.layers.values).isDisjoint(with: second.layers.values) &&
              Set(first.bones.values).isDisjoint(with: second.bones.values), "independent duplicate instances")
        check(second.layers.count == 6 && vm.project.assets.count == 2, "whole source and separate image caches")
        let dual = vm.project
        try await vm.editReference(.refreshAll)
        check(vm.project == dual, "refresh-all idempotence")
        try library.delete(id: renamed.1.id)
        do {
            try await vm.editReference(.refreshAll)
            fatalError("batch update on broken source")
        } catch { check(vm.project == dual, "all-or-nothing batch refresh") }
        let stack = vm.project.renderOrder.map(\.id)
        try await vm.editReference(.unlink(first.id))
        check(vm.project.renderOrder.map(\.id) == stack && vm.project.layer(imageID) != nil && vm.project.linkedSceneList.count == 1,
              "unlink keeps drawing order and visuals")
        let still = vm.project
        try await vm.editReference(.unlink(second.id))
        check(vm.project.linkedScenes == nil && vm.project.layers.count == still.layers.count, "last unlink keeps native data")
        var denied = host
        fails("self") { try LinkedScenes.attach(source: source, sourceID: "host", hostID: "host", to: &denied) }
        fails("invalid path") { try LinkedScenes.attach(source: source, sourceID: "../other", hostID: "host", to: &denied) }
        // Nested visual references are supported. A *real* cross-document
        // cycle (one of the nested dependencies points back to this host)
        // must still fail without touching the target.
        fails("recursive") { try LinkedScenes.attach(source: dual, sourceID: "other", hostID: renamed.1.id, to: &denied) }
        var invalid = source
        invalid.layers[0].parentID = invalid.layers[1].id
        fails("cycle") { try LinkedScenes.attach(source: invalid, sourceID: "other", hostID: "host", to: &denied) }
        invalid = source; invalid.layers[3].maskLayerID = source.layers[5].id
        fails("external mask") {
            try LinkedScenes.attach(source: invalid, sourceID: "other", sourceLayerID: source.layers[0].id, hostID: "host", to: &denied)
        }
        check(denied == host, "all invalid sources leave candidate untouched")
        var orphan = refreshed
        let foreign = Layer(name: "本地依赖", kind: .vector, boundBoneIDs: [handID])
        orphan.layers.append(foreign)
        var reduced = source
        reduced.layers[3].boundBoneIDs = []
        reduced.layers[3].weightOverrides = nil
        reduced.bones.removeAll { $0.id == source.bones[2].id }
        let beforeFailure = orphan
        fails("external binding prevents source removal") {
            try LinkedScenes.refresh(first.id, source: reduced, hostID: hostHandle.id, in: &orphan, reset: true)
        }
        check(orphan == beforeFailure, "external binding rollback")
        var modified = refreshed
        fails("a deleted source member has local motion") {
            try LinkedScenes.refresh(first.id, source: reduced, hostID: hostHandle.id, in: &modified)
        }
        check(modified == refreshed, "override is not silently removed")
        modified.removeLayer(imageID)
        let corrupt = modified
        fails("edited local topology") { try LinkedScenes.refresh(first.id, source: source, hostID: hostHandle.id, in: &modified) }
        check(modified == corrupt, "invalid topology rollback")
        try localLayerReferenceChecks()
        try await nestedChecks()
        try await continuityChecks()
        print("PASS LinkedScene: \(count) assertions, production commands, on-open opt-in, shelf/pack, per-channel overrides, conflict and missing-source rollback.")
        if let path = CommandLine.arguments.dropFirst().first {
            let film = try ProjectPack.load(Data(contentsOf: URL(fileURLWithPath: path))).0
            var shot = Project(name: "引用母版")
            shot.canvasWidth = film.canvasWidth; shot.canvasHeight = film.canvasHeight
            let id = try LinkedScenes.attach(source: film, sourceID: "film", hostID: "shot", to: &shot)
            let link = shot.linkedSceneList[0]
            let originalOrder = film.renderOrder.compactMap { link.layers[$0.id] }
            check(originalOrder == shot.renderOrder.map(\.id), "film draw order")
            for i in 0..<Int(film.duration * Double(film.fps)) {
                let t = Double(i) / Double(film.fps)
                let old = Pose(project: film, time: t), new = Pose(project: shot, time: t)
                for layer in film.layers {
                    let localID = link.layers[layer.id]!
                    let local = new.layerAt(localID)!
                    check(old.effectiveOpacity(layer) == new.effectiveOpacity(local), "film visibility")
                    check(old.layerTransform[layer.id] == new.layerTransform[localID], "film transforms")
                }
            }
            let before = shot
            try LinkedScenes.refresh(id, source: film, hostID: "shot", in: &shot)
            check(before == shot, "idempotent film refresh")
            print("PASS film: \(film.layers.count) layers, \(film.bones.count) bones, \(Int(film.duration * Double(film.fps))) frames; matching order, transforms and opacity.")
        }
    }
}

/// Reference chains interoperate with the actual document shelf, not just
/// nested value-type objects constructed by a test double.
@MainActor private func nestedChecks() async throws {
    let library = ProjectStore.library
    let vm = AppModel()
    var original = try Orrery.orbiter()
    let a = DocumentLibrary.draft(name:original.name)
    let initialBytes = try library.save(original,to:a)
    var stage = Orrery.project("02 · 二重奏")
    let b = DocumentLibrary.draft(name:stage.name)
    for j in 0..<2 {
        stage = try ReferenceShelf.perform(.attach(a.id,nil),host:stage,hostID:b.id,library:library).project
        let local = stage.linkedSceneList[j]
        for i in 0...48 {
            let angle = Double(i)*Double.pi/24 + Double(j)*Double.pi
            let time = Double(i)/24
            try LinkedScenes.place(local.id,at:time,x:129*cos(angle),y:70*sin(angle),
                                   scale:j == 0 ? 1.0:0.72,rotation:0,opacity:1,in:&stage)
        }
        // These source-owned channels have deliberately independent edits.
        let inner = stage.layerIndex(local.layers[original.layers[1].id]!)!
        stage.layers[inner].anim.x.setKey(time:0,value:3)
    }
    let stageBytes = try library.save(stage,to:b)
    var host = Orrery.starfield()
    let c = DocumentLibrary.draft(name:host.name)
    try library.save(host,to:c)
    vm.docID = c.id; vm.project = host
    let preview = try await vm.previewReferenceSource(b.id)
    check(preview.nestedCount == 2 && preview.roots.count == 2,"nested snapshot is selectable")
    try await vm.editReference(.attach(b.id,nil))
    let link = vm.project.linkedSceneList[0]
    check(link.dependencyList.map(\.sourceID) == [a.id,a.id] && link.dependencyDepth == 1,"duplicate branches kept separate")
    check(link.actionPlayback?.clips.count == 2 && link.actionPlayback?.instances.count == 2,"linked motions remapped")
    check(Set(link.actionPlayback!.instances.map(\.id)).count == 2 && Set(link.actionPlayback!.instances.map(\.name)).count == 2,"motion identities and names disambiguated")
    let wing = link.layers[stage.linkedSceneList[0].layers[original.layers[0].id]!]!
    let gem = link.layers[stage.linkedSceneList[0].layers[original.layers[1].id]!]!
    let other = link.layers[stage.linkedSceneList[1].layers[original.layers[1].id]!]!
    check(vm.project.evaluatingActions(at:0.25).layer(wing)!.anim.scaleX.value(at:0.25) == 0.48,"nested flutter preserved")
    let group = vm.project.layerIndex(link.groupID)!
    try vm.placeReference(link.id,at:0,x:0,y:-3,scale:1,rotation:0,opacity:1)
    try vm.placeReference(link.id,at:1/120,x:0,y:-3,scale:1,rotation:0,opacity:1)
    check(vm.project.layers[group].anim.y.keys.map(\.time) == [0.0, 1.0 / 120.0],
          "placement supports adjacent 120 fps keys")
    vm.project.layers[vm.project.layerIndex(gem)!].anim.y.setKey(time:0,value:4)
    let before = vm.project
    let cBytes = try library.save(before,to:c)
    check(!vm.referenceAutoEnabled(link),"deep refresh opt-in is not inherited")
    original.layers[1].art!.shapes[3].fillHex = "#20EAC9"
    original.layers[1].anim.x.setKey(time:0,value:10)
    original.layers[1].anim.y.setKey(time:0,value:-1)
    let addition = Orrery.drawing("新尾饰",[Orrery.dot(Orrery.center+Vec2(0,21),1.85,"#FFD87F")],3)
    original.layers.append(addition)
    let changedBytes = try library.save(original,to:a)
    check(initialBytes != changedBytes,"source really changed")
    try await vm.editReference(.refresh(link.id,reset:false))
    check(vm.project == before,"a shallow refresh stays on the archived drawing")
    let stop = Task { @MainActor in try await vm.editReference(.refreshDependencies([link])) }
    stop.cancel()
    do { try await stop.value; fatalError("cancelled refresh") }
    catch is CancellationError { check(vm.project == before,"cancel before first source read, no write") }
    let undoDepth = vm.history.undoStack.count
    try await vm.editReference(.refreshDependencies([link]))
    let result = vm.project
    check(vm.history.undoStack.count == undoDepth + 1,"whole dependency merge is one undo step")
    check(result.layer(gem)?.art?.shapes[3].fillHex == "#20EAC9" &&
          result.layer(other)?.art?.shapes[3].fillHex == "#20EAC9","one changed leaf updates both uses")
    check(result.layer(gem)?.anim.x.value(at:0) == 3 && result.layer(gem)?.anim.y.value(at:0) == 4,"overrides survive at both document levels")
    check(result.layer(other)?.anim.x.value(at:0) == 3 && result.layer(other)?.anim.y.value(at:0) == -1,"sibling overrides remain independent")
    check(result.layers[group].anim.y.value(at:0) == -3 && result.layers.count == before.layers.count + 2,"wrapper move and new leaf layers")
    for (id,bytes) in [(a.id,changedBytes),(b.id,stageBytes),(c.id,cBytes)] {
        let doc = library.list().first { $0.id == id }!
        let actual = try Data(contentsOf:doc.url)
        check(actual == bytes,"no background source or host writes")
    }
    check(vm.history.undo(current:result,time:0)?.0 == before,"complete undo")
    check(vm.history.redo(current:before,time:0)?.0 == result,"complete redo")
    try await vm.editReference(.refreshDependencies(result.linkedSceneList))
    check(vm.project == result,"idempotent even when intermediary source has not saved a newly inserted layer")
    let newID = result.layers.first { $0.name == "新尾饰" }!.id
    vm.project.layers[vm.project.layerIndex(newID)!].anim.y.setKey(time:0,value:7)
    let postEdit = vm.project
    try await vm.editReference(.refreshDependencies(result.linkedSceneList))
    check(vm.project == postEdit,"local changes survive repeated in-memory regeneration of new descendants")
    var localCopy = result
    check(LinkedScenes.unlink(link.id,in:&localCopy),"unlink nested scene")
    check(localCopy.linkedSceneList.isEmpty && localCopy.actionInstanceList.count == 2 &&
          !localCopy.layers.contains { $0.tags.contains(where: { $0.hasPrefix("animuse:linked:") }) },"unlink promotes exactly once, removes foreign ownership")
    for i in 0..<48 {
        let t = Double(i)/24
        let old = Pose(project:result,time:t), unlinked = Pose(project:localCopy,time:t)
        check(old.layerTransform == unlinked.layerTransform,"unlink preserves every animated transform")
        let pt = old.layerTransform[gem]!.apply(Orrery.center)
        let angle = Double(i)*Double.pi/24
        let expected = Orrery.center + Vec2(129*cos(angle)+3,70*sin(angle)+1)
        check(pt.distance(to:expected) < 1e-5,"nested visual translation applied exactly once")
    }
    if let path = ProcessInfo.processInfo.environment["LINKED_SCENE_OUTPUT"] {
        let root = URL(fileURLWithPath:path,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        try Orrery.save(original,as:"01-Source",to:root)
        try Orrery.save(stage,as:"02-Duet",to:root)
        try Orrery.save(before,as:"03-Host-Before",to:root)
        try Orrery.save(result,as:"04-Host-Refreshed",to:root)
        try Orrery.save(localCopy,as:"05-Host-Local",to:root)
    }
    // Scope excludes the other instance and retains independent actions.
    let selected = stage.linkedSceneList[1].groupID
    try LinkedScenes.attach(source:stage,sourceID:b.id,sourceLayerID:selected,hostID:c.id,to:&host)
    check(host.linkedSceneList.first?.dependencyList.count == 1 && host.linkedSceneList.first?.actionPlayback?.instances.count == 1,"top-level branch does not import the sibling")
    var bad = host
    fails("cycle through another source") { try LinkedScenes.attach(source:result,sourceID:c.id,hostID:a.id,to:&bad) }
    fails("invalid placement") { try LinkedScenes.place(host.linkedSceneList[0].id,at:0,x:.nan,y:0,scale:1,rotation:0,opacity:1,in:&bad) }
    check(bad == host,"failed cycle / placement are atomic")
    var malformed = result
    malformed.linkedScenes?[0].dependencies?[0].path = [UUID(),UUID()]
    fails("malformed path") { try ProjectFile.validate(malformed) }
    malformed = result
    malformed.linkedScenes?[0].dependencies?[0].sourceID = b.id
    fails("dependency loop") { try ProjectFile.validate(malformed) }
    malformed = result
    malformed.linkedScenes?[0].dependencies?[0].sourceID = "../outside"
    fails("dependency path traversal") { try ProjectFile.validate(malformed) }
    var nested = result
    for i in 3...8 {
        var next = Orrery.project("Level \(i)")
        try LinkedScenes.attach(source:nested,sourceID:"L\(i-1)",hostID:"L\(i)",to:&next)
        check(next.linkedSceneList[0].dependencyDepth == i-1,"bounded ancestry")
        nested = next
    }
    fails("max 8 direct + transitive levels") {
        try LinkedScenes.attach(source:nested,sourceID:"L8",hostID:"L9",to:&bad)
    }
    // Independent projects can each have a palette named “Aurora”.
    // Unlink must keep both, without a global same-name conflict on save.
    var palette = result
    let ids = [wing,link.layers[stage.linkedSceneList[1].layers[original.layers[0].id]!]!]
    for id in ids + [palette.layers[0].id] {
        let slot = palette.layerIndex(id)!
        var art = palette.layers[slot].art!
        let gradient = art.shapes.first!.gradient!
        art.shapes[0].paintStyle = PaintStyle(name:"Aurora",base:gradient)
        palette.layers[slot].art = art
    }
    try ProjectFile.validate(palette)
    check(LinkedScenes.unlink(link.id,in:&palette),"unlink duplicate palettes")
    try ProjectFile.validate(palette)
    let titles = ids.compactMap { palette.layer($0)?.art?.shapes.first?.paintStyle?.name }
    check(titles.count == 2 && Set(titles).count == 1 && titles[0] != "Aurora" &&
          palette.layers[0].art?.shapes.first?.paintStyle?.name == "Aurora","source and local palettes stay independently editable")
    // Preserve source identity across every refresh, absolutely no trust via
    // imported metadata or an allowlist from an earlier revision.
    var altered = result.linkedSceneList[0]
    altered.dependencies?[0].scopeID = UUID()
    fails("stale scope token") { _ = try ReferenceShelf.refreshDependencies(host:result,hostID:c.id,approved:[altered],library:library) }
    fails("repeat approved branch") { _ = try ReferenceShelf.refreshDependencies(host:result,hostID:c.id,approved:[link,link],library:library) }
    let now = try library.open(id:a.id).0
    check(now == original,"rejected scope did not write upstream")
    var conflicting = original
    conflicting.layers.removeLast()
    try library.save(conflicting,to:a)
    do {
        try await vm.editReference(.refreshDependencies(vm.project.linkedSceneList))
        fatalError("removed overridden nested layer")
    } catch LinkedScenes.Problem.overrides { check(vm.project == postEdit,"inner deletion conflict preserves whole host") }
    try library.save(original,to:a)
    // The committed approval list includes the current child selectors and
    // direct target. A new document with the same payload gets no auto grant.
    vm.setReferenceAuto(link,enabled:true)
    let hostID = vm.docID
    vm.docID = DocumentLibrary.draft(name:"另一个镜头").id
    check(!vm.referenceAutoEnabled(link),"imported nested project cannot inherit the original host permission")
    vm.docID = hostID; vm.setReferenceAuto(link,enabled:false)
    // Re-saving an older intermediate must not undo a deep update on open.
    try library.save(stage,to:b)
    var autoHost = vm.project
    autoHost.linkedScenes?[0].sourceModified = nil
    fails("automatic downgrade refused") {
        _ = try ReferenceShelf.refresh(host:autoHost,hostID:c.id,enabled:[link.id],library:library)
    }
    let saved = try library.open(id:a.id)
    original.name += " · 修订"
    try library.save(original,to:a)
    fails("read conflict") { try library.checkReadSet([saved.1]) }
    let stale = vm.project
    // Change the actual shelf graph without granting a different descendant.
    let unknown = DocumentLibrary.draft(name:"not authorized")
    var expanded = stage
    try LinkedScenes.attach(source:original,sourceID:unknown.id,hostID:b.id,to:&expanded)
    try library.save(expanded,to:b)
    do {
        try await vm.editReference(.refreshDependencies(stale.linkedSceneList))
        fatalError("unexpectedly followed changed dependency")
    } catch LinkedScenes.Problem.dependencyChanged { check(vm.project == stale,"no unshown source read or commit") }
    fails("auto refresh cannot silently broaden dependency set") {
        _ = try ReferenceShelf.refresh(host:stale,hostID:c.id,enabled:[link.id],library:library)
    }
    try library.save(stage,to:b)
    try library.delete(id:a.id)
    do {
        try await vm.editReference(.refreshDependencies(stale.linkedSceneList))
        fatalError("missing leaf")
    } catch LinkedScenes.Problem.noSource { check(vm.project == stale,"missing leaf preserves all local work") }
    try vm.placeReference(link.id,at:1,x:20,y:-3,scale:1,rotation:0,opacity:1)
    check(vm.project.layers[group].anim.x.value(at:1) == 20,"offline editing works after the source was removed")
    try library.save(vm.project,to:c)
    let reopened = try library.open(id:c.id).0
    check(reopened == vm.project,"offline nested document survives cold open")
    print("PASS nested references: A → B × 2 → C, explicit deep / one-hop, overrides, ID stability, source read set, cycles and offline placement.")
}

/// "灯塔湾": the two camera cuts are real, independently editable documents.
/// Neither the scenery nor the output frames need bundled images or fonts.
private enum BeaconBay {
    static func path(_ points:[Vec2], _ fill:String, _ alpha:Double = 1) -> VectorShape {
        VectorShape(fillHex:fill,commands:PathBuilder.polygonPath(points,closed:true),opacity:alpha)
    }
    static func box(_ x:Double, _ y:Double, _ w:Double, _ h:Double, _ color:String) -> VectorShape {
        VectorShape(fillHex:color,commands:Shapes.rect(Rect(center:Vec2(x,y),size:Vec2(w,h))))
    }
    static func gradient(_ a:String, _ b:String, _ c:String) -> Gradient {
        Gradient(stops:[.init(offset:0,hex:a),.init(offset:0.64,hex:b),.init(offset:1,hex:c)],
                 start:Vec2(0.5,0),end:Vec2(0.5,1))
    }
    static func landscape(_ rising:Bool) -> [VectorShape] {
        var sky = box(240,80,600,190,"#142A53")
        sky.gradient = rising ? gradient("#161D50","#805886","#F8AF77") : gradient("#070F28","#223B71","#507D96")
        sky.paintStyle = PaintStyle(name:"湾区天色",base:sky.gradient!)
        var art = [sky]
        var dice = SeededRandom(seed:88165)
        for _ in 0..<100 {
            art.append(Orrery.dot(Vec2(dice.range(-10,490),dice.range(4,132)),dice.range(0.2,0.95),"#FFF3B8",dice.range(0.15,0.85)))
        }
        let moon = Vec2(319,100)
        art.append(Orrery.dot(moon,26,rising ? "#FFD08A" : "#DEFFFD"))
        art.append(Orrery.stroke(Shapes.circle(center:moon,r:31),"#FFEFAC",0.35,0.62))
        for row in 0..<3 {
            var peaks = [Vec2(-50,176)]
            for k in 0...34 {
                let x = -50 + 17 * Double(k)
                let y = 118 + 13 * Double(row) + 26 * sin(x / 52 - 4.44)
                peaks.append(Vec2(x,y+dice.range(-11,9)))
            }
            peaks.append(Vec2(530,176))
            art.append(path(peaks,["#433964","#252D56","#122043"][row]))
        }
        var sea = box(240,227,600,138,"#0A142A")
        sea.gradient = gradient(rising ? "#D67C83" : "#3F6780","#252C54","#071733")
        art.append(sea)
        for i in 0..<210 {
            let y = dice.range(158,275)
            let position = i < 125 ? dice.range(-15,495) : 319 + dice.range(-0.4,0.4)*(y-130)
            let width = dice.range(2,17)
            let points:[PathCommand] = [.move(Vec2(position,y)),.line(Vec2(position+width,y))]
            art.append(Orrery.stroke(points,i < 125 ? "#121F40" : "#FFE6A2",dice.range(0.25,1.12),dice.range(0.11,0.7)))
        }
        art.append(path([Vec2(-10,126),Vec2(40,132),Vec2(80,164),Vec2(146,159),Vec2(230,179),Vec2(-10,183)],"#111A37"))
        art.append(path([Vec2(136,163),Vec2(144,76),Vec2(157,76),Vec2(164,163)],"#FFD7AD"))
        art.append(path([Vec2(136,163),Vec2(144,76),Vec2(150,76),Vec2(148,163)],"#693758"))
        for i in 0...2 { art.append(box(150,102+23*Double(i),5,9,"#272446")) }
        art.append(box(150,73,26,5,"#341A3A"))
        art.append(box(150,63,18,15,"#FFF3B9"))
        art.append(path([Vec2(136,56),Vec2(150,43),Vec2(164,56)],"#231D3B"))
        art.append(box(150,44,1,13,"#231D3B"))
        return art
    }
    static func master() throws -> Project {
        var p = Orrery.project("灯塔湾 · 原画")
        let light = Orrery.drawing("塔光",[box(240,135,540,300,"#FF9F4200")],2)
        p.layers = [Orrery.drawing("港湾",landscape(false),1),light]
        try LinkedScenes.Continuity.lightKey(light.id,at:0,center:Vec2(0.3333,0.26),radius:0.24,rgb:"#FFDB87",gain:0.75,in:&p)
        try LinkedScenes.Continuity.lightKey(light.id,at:1.5,center:Vec2(0.65,0.38),radius:0.32,rgb:"#C5EBFF",gain:0.55,in:&p)
        return p
    }
    static func shot(_ second: Bool) -> Project {
        var p = Orrery.project(second ? "镜二 · 帆影" : "镜一 · 过港")
        p.camera.x.setKey(time:0,value:second ? 222:254)
        p.camera.y.setKey(time:0,value:135)
        p.camera.x.setKey(time:1.9,value:second ? 232:264)
        if second { p.camera.zoom.setKey(time:0,value:1.14) }
        p.markers = [Marker(time:1.25,name:second ? "帆起":"潮落")]
        let boat = [
            path([Vec2(36,205),Vec2(108,205),Vec2(94,213),Vec2(47,213)],"#101833"),
            box(68,176,1.5,59,"#1A1530"),
            path([Vec2(66,149),Vec2(66,202),Vec2(41,202)],"#E26C65"),
            path([Vec2(71,159),Vec2(98,202),Vec2(71,202)],"#FFE0AF"),
            Orrery.dot(Vec2(69,144),1.8,"#FFF6BF")
        ]
        var foreground = Orrery.drawing("远帆",boat,3)
        foreground.anim.x.setKey(time:0,value:second ? 276:25)
        foreground.anim.x.setKey(time:1.96,value:second ? 291:43)
        let set = Orrery.drawing("岸",[box(240,140.5,600,311,"#0B1729")],1)
        var light = Orrery.drawing("照明",[box(240,135,540,300,"#00000000")],2)
        light.anim.opacity.setKey(time:0,value:second ? 0.5:1)
        light.anim.opacity.setKey(time:1.75,value:second ? 0.9:0.76)
        p.layers = [set,light,foreground]
        return p
    }
}

@MainActor private func continuityChecks() async throws {
    let lib = ProjectStore.library, sourceDoc = DocumentLibrary.draft(name:"灯塔湾")
    let start = count
    var master = try BeaconBay.master()
    try lib.save(master,to:sourceDoc)
    let output = ProcessInfo.processInfo.environment["LINKED_SCENE_OUTPUT"].map { URL(fileURLWithPath:$0).appendingPathComponent("Beacon") }
    if let output { try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true) }
    func save(_ p: Project, _ title:String) throws {
        guard let output else { return }
        try Orrery.save(p,as:title,to:output)
        let frame = try StandaloneSVG.encode(p,time:1.5)
        try frame.write(to:output.appendingPathComponent(title + "-late.svg"))
    }
    try save(master,"00-Master")
    let a = AppModel(), b = AppModel()
    for (i,vm) in [a,b].enumerated() {
        let shot = BeaconBay.shot(i==1)
        let doc = DocumentLibrary.draft(name:shot.name)
        vm.project = shot; vm.docID = doc.id
        try lib.save(shot,to:doc)
        try await vm.editReference(.attach(sourceDoc.id,nil))
        let ref = vm.project.linkedSceneList[0]
        let bg = ref.layers[master.layers[0].id]!, light = ref.layers[master.layers[1].id]!
        // User chooses a library-only group, not an extra visible master.
        vm.project.layers[vm.project.layerIndex(ref.groupID)!].visible = false
        let old = vm.project, revision = vm.revision
        let req = ReferenceShelf.PlateEdit.bind(bg,light,shot.layers[0].id,shot.layers[1].id,i == 0 ? 0.25 : -0.25)
        fails("stale editor") { try vm.editPlate(req,epoch:UUID(),revision:revision) }
        fails("stale revision") { try vm.editPlate(req,epoch:vm.documentEpoch,revision:revision+1) }
        check(old == vm.project && revision == vm.revision,"stale pair is atomic")
        try vm.editPlate(req,epoch:vm.documentEpoch,revision:revision)
        check(vm.project.layers[0].art?.shapes[0].paintStyle?.name == "" && vm.project.layer(bg)?.art?.shapes[0].paintStyle?.name == "湾区天色","detach source palette only on target")
        check(vm.project.layers[2] == shot.layers[2] && vm.project.camera == shot.camera && vm.project.markers == shot.markers,"foreground and camera preserved")
        check(!vm.referenceAutoEnabled(ref),"binding never authorizes shelf reads")
        check(vm.revision == revision+1 && vm.history.undoStack.count == 2,"one native commit")
        let previous = vm.project
        fails("overlapping destinations") { try vm.editPlate(req,epoch:vm.documentEpoch,revision:vm.revision) }
        check(vm.project == previous,"duplicate binding refused")
        try lib.save(vm.project,to:doc)
        vm.project = try lib.open(id:doc.id).0
        check(vm.project == previous,"mapping saved and reopened")
        try save(vm.project,i == 0 ? "01-Before" : "02-Before")
    }
    let left = a.project.linkedSceneList[0]
    let baseline = a.project
    try a.editPlate(.light(a.project.layers[1].id,1.5,Vec2(0.33,0.25),0.28,"#FF8940",0.8),epoch:a.documentEpoch,revision:a.revision)
    let override = a.project.layers[1].art
    check(override != baseline.layers[1].art,"native per-shot illumination")
    master.layers[0].name = "破晓港湾"
    master.layers[0].art = VectorArt(shapes:BeaconBay.landscape(true))
    try LinkedScenes.Continuity.lightKey(master.layers[1].id,at:1,center:Vec2(0.62,0.37),radius:0.41,rgb:"#FFD464",gain:0.76,in:&master)
    try lib.save(master,to:sourceDoc)
    try save(master,"00-Master-revised")
    let oldB = b.project
    // One shot uses the existing explicit shelf command, one the opt-in on-open path.
    try await a.editReference(.refresh(left.id,reset:true))
    check(a.project.layers[1].art == override && a.project.layers[0].art != baseline.layers[0].art,"reset children keeps local lamp while updating set")
    b.project.linkedScenes?[0].sourceModified = nil
    b.refreshReferencesOnOpen()
    check(b.project.layers == oldB.layers,"no approval, no implicit update")
    let right = b.project.linkedSceneList[0], revision = b.revision
    b.setReferenceAuto(right,enabled:true)
    defer { b.setReferenceAuto(right,enabled:false) }
    b.refreshReferencesOnOpen()
    let deadline = Date().addingTimeInterval(8)
    while b.revision == revision && Date() < deadline { await Task.yield() }
    check(b.revision == revision+1 && b.project.layers[0].art != oldB.layers[0].art && b.project.layers[1].art != oldB.layers[1].art,"on-open changed both plates")
    check(a.project.layers[0].art == b.project.layers[0].art && a.project.layers[0].name == "岸","same new landscape, independent labels")
    for (current,original) in [(a.project,baseline),(b.project,oldB)] {
        check(current.camera == original.camera && current.markers == original.markers && current.duration == original.duration,"independent shot data")
        check(current.layers.map(\.anim) == original.layers.map(\.anim) && current.layers.map(\.id) == original.layers.map(\.id),"stable edit handles and timing")
        check(current.layers[2] == original.layers[2],"sail still editable")
    }
    try save(a.project,"01-After")
    try save(b.project,"02-After")
    let pref = a.project.linkedSceneList[0].plateList[0]
    try a.editPlate(.restore(pref),epoch:a.documentEpoch,revision:a.revision)
    check(a.project.layers[1].art != override,"explicit restoration")
    let changed = a.project
    try a.editPlate(.detach(pref),epoch:a.documentEpoch,revision:a.revision)
    check(a.project.layers == changed.layers && a.project.linkedSceneList[0].plateList.isEmpty,"detach keeps artwork")
    let address = b.project
    let (_,relink) = try lib.rename(sourceDoc,project:master,to:"灯塔湾 · 修订")
    try await b.editReference(.relink(right.id,relink.id))
    check(b.project.layers == address.layers && b.project.linkedSceneList[0].plateList == right.plateList,"relink stable independent of filename")
    let saved = b.project
    var missing = master; missing.layers.removeLast()
    try lib.save(missing,to:relink)
    do { try await b.editReference(.refresh(right.id,reset:false)); fatalError("orphan plate must fail") }
    catch { check(b.project == saved,"missing source member rolls back whole pair") }
    var orphan = saved
    orphan.removeLayer(saved.layers[1].id)
    check(orphan.linkedSceneList[0].platePairs == nil && orphan.layers[0] == saved.layers[0],"delete releases the partner")
    orphan = saved
    orphan.layers.remove(at:1)
    let pair = right.plateList[0]
    try LinkedScenes.Continuity.change(set:pair.targetSet,light:pair.targetLight,detach:true,in:&orphan)
    check(orphan.linkedSceneList[0].platePairs == nil,"orphan repair never requires target name")
    for i in 0...3 {
        var poisoned = saved, bad = pair
        switch i {
        case 0: bad.targetLight = bad.targetSet
        case 1: bad.sourceSet = UUID()
        case 2: bad.targetLight = right.layers[pair.sourceSet]!
        default: bad.offset = 86401
        }
        poisoned.linkedScenes?[0].platePairs = [bad]
        fails("invalid pair cold decode") { _ = try ProjectFile.decode(JSONEncoder().encode(poisoned)) }
    }
    var cap = PaintStyle(name:"",base:master.layers[1].art!.shapes[0].paintStyle!.base)
    cap.keys = (1...512).map { PaintKey(time:Double($0),gradient:cap.base) }
    fails("paint capacity cannot shift before key one") { _ = try LinkedScenes.Continuity.shifted(cap,by:0.5) }
    print("PASS C09 shelf: \(count-start) checks, two files: explicit and opt-in refresh, signed offsets, editable local light, cold open, palette isolation, source rename, detach and rollback.")
}

/// The editor, on-disk package and exported frames see the same materialized
/// layers. No command sent to the file shelf, model or remote renderer.
@MainActor private func localLayerReferenceChecks() throws {
    let start = count
    let vm = AppModel()
    var scene = Orrery.project("本工程 · 双星")
    let original = Orrery.drawing("星", [Orrery.dot(Orrery.center,12,"#F8467A")], 0)
    scene.layers = [original]
    let plainJSON = try JSONEncoder().encode(scene)
    check(!String(decoding:plainJSON,as:UTF8.self).contains("encodedLayerReference"),"old wire shape")
    vm.project = try ProjectFile.decode(plainJSON)
    let a = original.id
    let b = try vm.editLocalReference(.create(a),epoch:vm.documentEpoch,revision:0)
    check(vm.selection.layerID == b && vm.history.undoStack.count == 1 && vm.revision == 1,"new instance selected in one transaction")
    check(vm.project.localLayerReferences[b]?.source == a && vm.project.layers[0] == original,"stable source")
    let created = vm.project
    fails("stale local command") { try vm.editLocalReference(.release(b),epoch:vm.documentEpoch,revision:0) }
    fails("changed document") { try vm.editLocalReference(.release(b),epoch:UUID(),revision:1) }
    check(vm.project == created && vm.history.undoStack.count == 1,"stale edit leaves history unchanged")
    let undone = vm.history.undo(current:vm.project,time:0)!.0
    check(undone == scene,"undo creation restores original")
    let redone = vm.history.redo(current:undone,time:0)!.0
    check(redone == created,"redo restores link identity")

    vm.mutate(label:"移动副本") { $0.layers[1].anim.x.setKey(time:0,value:120) }
    vm.mutate(label:"更新来源") { p in
        p.layers[0].name = "另一个名字"
        p.layers[0].anim.x.setKey(time:0,value:-120)
        p.layers[0].anim.y.setKey(time:0,value:-48,easing:.linear)
        p.layers[0].anim.y.setKey(time:2,value:48,easing:.linear)
        p.layers[0].art!.shapes[0].fillHex = "#20EAC9"
    }
    let paired = vm.project
    check(paired.localLayerReferences[b]?.local == [.x],"only the edited axis diverges")
    check(paired.layers[1].anim.y == paired.layers[0].anim.y && paired.layers[1].art == paired.layers[0].art,"upstream keys and art propagate")
    check(paired.layers[1].name != paired.layers[0].name && paired.layers[1].anim.x.value(at:0) == 120,"local name and axis stay local")
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("local.animuse-pack")
    try ProjectPack.save(paired,audioURL:nil,to:url)
    let opened = try ProjectPack.load(Data(contentsOf:url)).0
    check(opened == paired,"pack reopens exactly, including channel overrides")
    let handle = DocumentLibrary.draft(name:paired.name)
    try ProjectStore.library.save(paired,to:handle)
    let disk = try ProjectStore.library.open(id:handle.id).0
    check(disk == paired,"shelf readback")
    let out = ProcessInfo.processInfo.environment["LINKED_SCENE_OUTPUT"].map { URL(fileURLWithPath:$0) }
    if let out {
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        try HTMExport.encode(project:opened,audio:nil,options:.init(fps:opened.fps)).write(to:out.appendingPathComponent("local-paired.html"),atomically:true,encoding:.utf8)
    }
    vm.project = opened
    try vm.editLocalReference(.release(b),epoch:vm.documentEpoch,revision:vm.revision)
    let released = vm.project
    check(released.layers == paired.layers && released.localLayerReferences.isEmpty,"release preserves visible data")
    if let out {
        try HTMExport.encode(project:released,audio:nil,options:.init(fps:released.fps)).write(to:out.appendingPathComponent("local-released.html"),atomically:true,encoding:.utf8)
    }
    var samples = Set<Data>()
    for f in 0..<48 {
        let t = Double(f)/24
        let pose = Pose(project:opened,time:t)
        let left = pose.layerTransform[a]!.apply(Orrery.center)
        let right = pose.layerTransform[b]!.apply(Orrery.center)
        let expected = 87 + Double(f)*2
        check(abs(left.x-120) < 1e-7 && abs(right.x-360) < 1e-7,"independent X at frame \(f)")
        check(abs(left.y-expected) < 1e-7 && abs(right.y-expected) < 1e-7,"shared Y at frame \(f)")
        let linked = try StandaloneSVG.encode(opened,time:t)
        let free = try StandaloneSVG.encode(released,time:t)
        check(linked == free,"unlink preserves SVG bytes at frame \(f)")
        samples.insert(linked)
    }
    check(samples.count == 48,"no frozen playback")
    vm.project.layers[0].anim.y.setKey(time:0,value:81)
    check(vm.project.layers[1] == released.layers[1],"released instance is independent")

    // Chain plus fan out, then shuffle rows so a single painter-order pass fails.
    vm.project = opened
    let c = try vm.editLocalReference(.create(b),epoch:vm.documentEpoch,revision:vm.revision)
    let d = try vm.editLocalReference(.create(a),epoch:vm.documentEpoch,revision:vm.revision)
    var p = vm.project
    p.layers.reverse()
    let i = p.layerIndex(a)!, j = p.layerIndex(b)!, k = p.layerIndex(c)!
    p.layers[i].anim.opacity.setKey(time:1,value:0.6)
    p.layers[i].anim.rotation.setKey(time:0,value:14)
    p.layers[i].anim.scaleX.setKey(time:1,value:1.2)
    p.layers[i].anim.scaleY.setKey(time:1,value:0.7)
    p.layers[i].blendMode = .multiply
    p.layers[i].planeDistance = 7
    var fx = LayerEffects(); fx.blur = 4
    p.layers[i].effects = fx
    try p.layers[i].capturePointKey(at:0)
    let node = PointEditing.points(in:original.art!)[0]
    try p.layers[i].keyPoint(node.ref,to:node.position + Vec2(9,3),at:1)
    for id in [b,c,d] {
        let row = p.layer(id)!
        check(row.pointAnimation == p.layers[i].pointAnimation && row.pointAnimation?.keys.count == 2,"point keys follow the source")
        check(row.anim.rotation == p.layers[i].anim.rotation && row.anim.opacity == p.layers[i].anim.opacity,"rotation and opacity")
        check(row.anim.scaleX == p.layers[i].anim.scaleX && row.anim.scaleY == p.layers[i].anim.scaleY,"both scale tracks")
        check(row.effects == fx && row.planeDistance == 7 && row.blendMode == .multiply,"effects, depth, blend")
    }
    p.layers[j].art!.shapes[0].fillHex = "#ABABAB"
    p.layers[j].anim.rotation.setKey(time:0,value:32)
    p.layers[i].art!.shapes[0].fillHex = "#CDCDCD"
    p.layers[i].anim.rotation.setKey(time:0,value:48)
    check(p.layers[k].art == p.layers[j].art && p.layers[k].art != p.layers[i].art,"downstream copies inherit the intermediate override")
    check(p.layer(d)?.art == p.layers[i].art,"sibling still follows original")
    check(Set(p.localLayerReferences[b]!.local) == [.x,.drawing,.rotation],"precise conflict set")
    vm.project = try ProjectFile.decode(JSONEncoder().encode(p))
    try vm.editLocalReference(.restore(b,.rotation),epoch:vm.documentEpoch,revision:vm.revision)
    check(vm.project.layers[k].anim.rotation == vm.project.layers[i].anim.rotation,"specific reset propagates")
    check(vm.project.layers[j].art == p.layers[j].art && vm.project.layers[j].anim.x == p.layers[j].anim.x,"other channels stay overridden")
    try vm.editLocalReference(.restore(b,nil),epoch:vm.documentEpoch,revision:vm.revision)
    check(vm.project.layers[k].anim == vm.project.layers[i].anim && vm.project.layers[k].art == vm.project.layers[i].art,"global reset cascades")
    check(vm.project.localLayerReferences.values.allSatisfy { $0.local.isEmpty },"fully re-linked")
    let refreshed = vm.project
    fails("reset with no local overrides") { try vm.editLocalReference(.restore(b,nil),epoch:vm.documentEpoch,revision:vm.revision) }
    check(vm.project == refreshed,"rejected reset is atomic")
    vm.project.removeLayer(a)
    check(vm.project.localLayerReferences.count == 1 && vm.project.localLayerReferences[c]?.source == b,"source removal retains valid descendants")
    check(vm.project.layer(b) == refreshed.layer(b) && vm.project.layer(d) == refreshed.layer(d),"lossless source removal")
    vm.project.layers[vm.project.layerIndex(b)!].anim.rotation.setKey(time:1,value:88)
    check(vm.project.layer(c)?.anim.rotation == vm.project.layer(b)?.anim.rotation,"surviving chain remains editable")
    try ProjectFile.validate(vm.project)

    // No implicit linking by name, clipboard copy, or cross-document layer assignment.
    var snapshot = scene
    snapshot.layers = opened.layers
    check(snapshot.localLayerReferences.isEmpty,"raw layers are snapshots")
    let copied = Clipboard.copyLayer(b,from:opened,includeBones:false)
    let ids = Clipboard.paste(copied,into:&snapshot)
    check(!ids.isEmpty && snapshot.localLayerReferences.isEmpty,"ordinary paste is still independent")
    let foreign = Layer(name:"编组",kind:.group)
    snapshot.layers.append(foreign)
    let unchanged = snapshot
    fails("container disallowed") { try snapshot.makeLayerReference(to:foreign.id) }
    check(snapshot == unchanged,"unsupported creation is atomic")
    var grouped = scene
    grouped.layers[0].parentID = foreign.id
    grouped.layers.append(foreign)
    grouped.layers[1].childIDs = [a]
    let groupMember = try grouped.makeLayerReference(to:a)
    check(grouped.layer(foreign.id)?.childIDs == [a,groupMember],"parent child index is maintained")
    grouped.removeLayer(foreign.id)
    check(grouped.layers.isEmpty && grouped.localLayerReferences.isEmpty,"subtree cleanup")
    var media = scene
    let image = Asset(name:"甲",pngBase64:"YQ=="), next = Asset(name:"乙",pngBase64:"Yg==")
    media.assets = [image,next]
    var photo = Layer(name:"图",kind:.image,assetID:image.id)
    photo.externalMedia = MediaIdentity(sha256:String(repeating:"a",count:64),bytes:1)
    photo.portableLeaf = String(repeating:"b",count:64)
    let title = Layer(name:"标题",kind:.text,text:TextSpec(text:"一"))
    media.layers = [photo,title]
    let portrait = try media.makeLayerReference(to:photo.id)
    let subtitle = try media.makeLayerReference(to:title.id)
    media.layers[0].assetID = next.id
    media.layers[1].text?.text = "二"
    check(media.layer(portrait)?.assetID == next.id && media.layer(subtitle)?.text?.text == "二","bitmap replacement and text edit")

    check(media.layer(portrait)?.externalMedia == nil && media.layer(portrait)?.portableLeaf == nil,"no external association copied")
    var cut = media
    check(cut.forkSharedImage(portrait,replacing:"Yw=="),"local cutout forks asset")
    check(cut.layer(photo.id)?.assetID == next.id && cut.layer(portrait)?.assetID != next.id,"source bitmap intact")
    check(cut.localLayerReferences[portrait]?.local == [.drawing],"cutout breaks drawing channel only")
    cut.layers[0].anim.rotation.setKey(time:1,value:72)
    check(cut.layer(portrait)?.anim.rotation == cut.layers[0].anim.rotation,"movement still follows")
    try cut.resetLayerReference(portrait,channel:.drawing)
    check(cut.layer(portrait)?.assetID == next.id,"rejoin original bitmap")
    check(cut.forkSharedImage(photo.id,replacing:"ZA=="),"source cutout forks the shared asset")
    check(cut.layer(portrait)?.assetID == cut.layer(photo.id)?.assetID,"still-linked copy follows new source bitmap")
    try media.unlinkLayerReference(portrait)
    check(media.layer(portrait)?.assetID != next.id,"release separates shared bitmap assets")
    let releasedID = media.layer(portrait)?.assetID
    media.assets[1].pngBase64 = "Yw=="
    check(media.assets.first(where:{ $0.id == releasedID })?.pngBase64 == next.pngBase64,"released bitmap survives global replacement")
    try ProjectFile.validate(media)

    // Untrusted archives cannot inject missing, cyclic, duplicate or stale edges.
    func tamper(_ change: (inout [[String:Any]]) -> Void) throws -> Data {
        var payload = try JSONSerialization.jsonObject(with:JSONEncoder().encode(opened)) as! [String:Any]
        var list = payload["layers"] as! [[String:Any]]
        change(&list)
        payload["layers"] = list
        return try JSONSerialization.data(withJSONObject:payload)
    }
    let edgeKey = "encodedLayerReference"
    let cycle = try tamper { $0[0][edgeKey] = ["source":b.uuidString,"local":[]] }
    let dangling = try tamper { $0[1][edgeKey] = ["source":UUID().uuidString,"local":[]] }
    let dup = try tamper { $0[1][edgeKey] = ["source":a.uuidString,"local":["x","x"]] }
    let stale = try tamper { $0[1][edgeKey] = ["source":a.uuidString,"local":[]] }
    for invalid in [cycle,dangling,dup,stale] { fails("malformed reference") { _ = try ProjectFile.decode(invalid) } }
    print("PASS live references: \(count-start) checks; 48 distinct SVG frames, per-axis overrides, DAG, deletion, release, archive and stale-edit rejection.")
}
