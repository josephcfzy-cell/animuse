import Foundation

@MainActor func meshDepthNative(folder:URL) async throws {
    var (p,id) = try MeshDepthFixture.stage()
    MeshDepthFixture.focus(&p)
    let original = p, host = AppModel()
    host.project = p
    var source = p.layer(id)!.meshStage!
    source.projectPupil = true
    let updated = try await host.publishMesh(source,name:"双灯",replacing:id,epoch:host.documentEpoch,version:0)
    let baked = host.project
    precondition(updated == id && host.revision == 1 && host.history.undoStack.count == 1)
    precondition(host.history.undo(current:baked,time:0)?.0 == original)
    precondition(host.history.redo(current:original,time:0)?.0 == baked)
    let copy = try ProjectCameraFixture.write(baked,to:folder,name:"Native")
    let sheet = copy.layer(id)!, checks = sheet.meshStage!.checksums
    precondition(copy == baked && sheet.meshStage?.projectPupil == true && Set(checks).count == 3)
    precondition(sheet.childIDs == original.layer(id)?.childIDs && copy.assets.count == 3)
    let lens = copy.camera.multiplane!
    precondition(lens.focus.keys.map(\.value) == [7,13] && abs(lens.focusDistance(at:0.25)-10)<1e-6)
    var siblings = copy
    let sibling = Layer(name:"底片",kind:.vector)
    siblings.layers.append(sibling)
    let planes = Pose(project:siblings,time:0).depthPlanes!
    let child = siblings.layer(sheet.childIDs[0])!
    precondition(planes[id]!.sigma == 0 && planes[child.id]!.sigma == 0)
    precondition(planes[sibling.id]!.distance == planes[id]!.distance && planes[sibling.id]!.sigma > 0)
    precondition(planes.ranges(in:[sibling,child]).count == 2)
    var restored = copy
    try MeshStage.change(id:id,channel:"projectdof",value:0,in:&restored)
    precondition(restored.layer(id)?.meshStage?.checksums == original.layer(id)?.meshStage?.checksums)
    precondition(Pose(project:restored,time:0).depthPlanes![id]!.sigma > 0)
    var altered = copy
    try PhotographicDepthEdit.apply(.apertureKey(time:0,fNumber:1.6,ease:.linear),in:&altered)
    try PhotographicDepthEdit.apply(.apertureKey(time:0.5,fNumber:16,ease:.linear),in:&altered)
    try MeshStage.change(id:id,channel:"projectdof",value:1,in:&altered)
    let changed = altered.layer(id)!.meshStage!.checksums
    precondition(changed[0] == checks[0] && changed[1] != checks[1] && changed[2] != checks[2])
    for value in [0.0,0.5,Double.nan,1.0] {
        var invalid = restored
        if value == 1 { invalid.camera.multiplane?.photoDefocus = nil }
        let baseline = invalid
        do { try MeshStage.change(id:id,channel:"projectdof",value:value,in:&invalid); fatalError("invalid iris accepted") }
        catch { precondition(invalid == baseline) }
    }
    print("PASS C06 native publish / undo / redo / pack reopen / refresh / restore, three distinct frames, 7→10→13 m, keyed f/1.6→16, same-depth sibling isolated, 4 atomic refusals.")
}
