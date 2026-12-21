import Foundation

extension RigReferenceChecks {
    /// Run the real AppModel mutation/reference commands and property observer
    /// with only the OS presentation and playback surfaces replaced.
    @MainActor static func controllerChecks() throws {
        let (source,f) = try make()
        let vm = AppModel()
        vm.project = source
        let a = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        let b = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        check(a != b && vm.selection.layerID == b && vm.history.undoStack.count == 2 && vm.revision == 2,
              "actual local-reference controller focuses the two committed instances")
        vm.mutate(label:"Place A",coalesce:0) { move(a,placeA,in:&$0) }
        vm.mutate(label:"Place B",coalesce:0) { move(b,placeB,in:&$0) }
        let before = vm.project, oldRevision = vm.revision, oldHistory = vm.history.undoStack.count
        let m = before.liveRigReferences.first(where:{$0.groupID == a})!
        let copy = m.layers[f.arm]!
        rejects("old revision") {
            _ = try vm.editLocalReference(.releaseRig(b),epoch:vm.documentEpoch,revision:oldRevision-1)
        }
        check(vm.project == before && vm.revision == oldRevision && vm.history.undoStack.count == oldHistory,
              "stale local reference confirmation cannot touch history")
        vm.mutate(label:"Attempt direct copy edit",coalesce:0) { p in
            p.layers[p.layerIndex(copy)!].art!.shapes[0].fillHex = "#FFFFFF"
        }
        check(vm.project == before && vm.revision == oldRevision && vm.history.undoStack.count == oldHistory,
              "source-owned copied child edits cannot consume a revision or undo")
        vm.mutate(label:"Attempt remove live source",coalesce:0) { $0.removeLayer(f.group) }
        check(vm.project == before && vm.revision == oldRevision && vm.history.undoStack.count == oldHistory,
              "deleting an active source is refused atomically in the real editor")
        vm.mutate(label:"Edit the source",coalesce:0) { reviseSource(&$0,f,revision:1) }
        let revised = vm.project
        check(vm.revision == oldRevision+1 && vm.history.undoStack.count == oldHistory+1 &&
              revised.layer(copy)?.art?.shapes[0].fillHex == "#F68339",
              "one actual mutation propagates the source without a separate refresh command")
        inspect(revised,f,m,revision:1)
        vm.undo()
        check(vm.project == before,"editor undo restores source and both instance snapshots together")
        vm.redo()
        check(vm.project == revised,"editor redo restores source and both instance snapshots together")
        let detached = try vm.editLocalReference(.releaseRig(b),epoch:vm.documentEpoch,revision:vm.revision)
        check(detached == b && vm.project.liveRigReferences.map(\.groupID) == [a] &&
              vm.project.actionInstanceList.count == 2,"controller unlink freezes the focused instance")
        vm.undo()
        check(vm.project == revised,"one undo restores the detachable live relationship and removes promoted action")
    }
}
