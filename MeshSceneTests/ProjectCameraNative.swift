import Foundation

@MainActor func projectCameraNative(folder: URL) async throws {
    var (p,id) = try ProjectCameraFixture.stage()
    try ProjectCameraFixture.completeOrbit(&p)
    let original = p, host = AppModel()
    host.project = p
    var source = p.layer(id)!.meshStage!
    source.projectRadius = 0.24
    let updated = try await host.publishMesh(source,name:"双星",replacing:id,epoch:host.documentEpoch,version:0)
    let baked = host.project
    precondition(id == updated && host.revision == 1 && host.selected == id && host.history.undoStack.count == 1)
    precondition(baked.layer(id)?.childIDs == original.layer(id)?.childIDs && baked.assets.count == 13)
    precondition(host.history.undo(current:baked,time:0)?.0 == original)
    precondition(host.history.redo(current:original,time:0)?.0 == baked)
    let copy = try ProjectCameraFixture.write(baked,to:folder,name:"Native")
    precondition(copy == baked && Set(copy.layer(id)!.meshStage!.checksums).count == 13)
    let result = try ProjectCameraFixture.samples(copy,id:id)
    precondition(result.0 == 104 && result.1 < 1e-8)
    for (channel,start,end) in ProjectCameraFixture.moves {
        let track = copy.camera.multiplane!.camera3D!.track(channel)
        precondition(track.keys.count == 2 && track.keys.map(\.value) == [start,end])
        precondition(abs(track.value(at:0.25)-(start+end)*0.5) < 1e-8)
    }
    // Drag an actual sheet-space handle under orbit and nonuniform object scale.
    var draft = copy.layer(id)!.meshStage!
    let stage = try draft.stageEye(frame:9,root:copy.layer(id),in:copy)
    let point = try draft.handles(object:1,vertex:2,frame:9,stage:stage)[2]!
    let destination = point + Vec2(-0.04,0.025)
    try draft.dragVertex(object:1,vertex:2,frame:9,target:destination,stage:stage)
    let adjusted = try draft.handles(object:1,vertex:2,frame:9,stage:stage)[2]!
    precondition(adjusted.distance(to:destination) < 1e-9 && draft.scene?.objects.first?.pose.keys.first?.frame == 9)
    let oldFrames = copy.layer(id)!.meshStage!.checksums
    var shifted = copy
    let idx = shifted.layerIndex(id)!
    shifted.layers[idx].planeDistance = 11
    shifted.layers[idx].anim.x.keys = [Keyframe(time:0,value:0,easing:.linear),Keyframe(time:0.5,value:41)]
    shifted.layers[idx].anim.rotation.keys = [Keyframe(time:0,value:17)]
    shifted.layers[idx].anim.scaleX.keys = [Keyframe(time:0,value:0.76)]
    try MeshStage.change(id:id,channel:"projectcamera",value:0.24,in:&shifted)
    let moved = try ProjectCameraFixture.samples(shifted,id:id)
    precondition(moved.0 == result.0 && moved.1 < 1e-8 && oldFrames != shifted.layer(id)!.meshStage!.checksums)
    try MeshStage.change(id:id,channel:"projectcamera",value:0,in:&p)
    precondition(p.layer(id)!.meshStage!.checksums == original.layer(id)!.meshStage!.checksums)
    var edited = copy
    try Camera3DEdit.key(.orbitYaw,8).apply(to:&edited,at:0.5)
    try MeshStage.change(id:id,channel:"projectcamera",value:0.24,in:&edited)
    let changed = edited.layer(id)!.meshStage!.checksums
    precondition(oldFrames.first == changed.first && oldFrames.last != changed.last)
    try MeshStage.change(id:id,channel:"projectcamera",value:0,in:&edited)
    precondition(edited.layer(id)!.meshStage == original.layer(id)!.meshStage)
    var badCases = 0
    func mustReject(_ bad: Project, ratio: Double = 0.24, channel: String = "projectcamera") {
        var trial = bad
        do {
            try MeshStage.change(id:id,channel:channel,value:ratio,in:&trial)
            preconditionFailure("unframed snapshot")
        } catch { precondition(trial == bad); badCases += 1 }
    }
    for bad in [-0.1,0.009,Double.nan,0.481,Double.infinity] { mustReject(original,ratio:bad) }
    mustReject(copy,ratio:3.0,channel:"distance")
    var off = original
    try Camera3DEdit.enable(false).apply(to:&off,at:0); mustReject(off)
    var stereo = original
    try StereoEdit.set(baselineMM:62,convergenceM:10,layout:.pair,swapEyes:false).apply(to:&stereo)
    try MeshStage.change(id:id,channel:"projectcamera",value:0.24,in:&stereo)
    precondition(stereo.layer(id)?.meshStage?.checksums == oldFrames)
    precondition(stereo.layer(id)?.childIDs == original.layer(id)?.childIDs)
    var culled = original
    culled.layers[culled.layerIndex(id)!].planeDistance = 2
    mustReject(culled)
    var dislocated = original
    let child = dislocated.layer(id)!.childIDs[11]
    dislocated.layers[dislocated.layerIndex(child)!].anim.x.keys = [Keyframe(time:0,value:4)]
    mustReject(dislocated)
    print("PASS C02 native controller: two-depth scene, 7 animated tracks, 13 distinct frames, \(result.0+moved.0) vertex projections including transformed layer; max error \(max(result.1,moved.1))px; \(badCases) atomic refusals, stage vertex drag, undo+redo, archive and refresh/restore.")
}
