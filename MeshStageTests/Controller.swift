import Foundation

/// Host for the production AppModel extension, without Apple's observation or UI.
@MainActor final class AppModel {
    var project = Project()
    var revision = 0
    var documentEpoch = UUID()
    var history = History()
    var selected: UUID?
    var time = 0.5
    func pause() {}
    func mutate(label:String,coalesce:Double,_ block:(inout Project)->Void) {
        history.record(current:project,time:time,label:label,coalesce:coalesce)
        block(&project)
        revision += 1
    }
    func selectLayer(_ id:UUID?) { selected = id }
    func scrub(to t:Double) { time = t }

    static func testPublication() async throws {
        let vm = AppModel()
        let first = vm.project
        let source = try MeshStage.make(shape:"cube",in:first)
        let id = try await vm.publishMesh(source,name:"Box",replacing:nil,epoch:vm.documentEpoch,version:0)
        precondition(vm.selected == id && vm.revision == 1 && vm.time == 0)
        let before = vm.project
        do {
            try await vm.publishMesh(source,name:"Stale",replacing:nil,epoch:vm.documentEpoch,version:0)
            fatalError("stale edit")
        } catch MeshPublicationError.edited {}
        do {
            try await vm.publishMesh(source,name:"Wrong file",replacing:nil,epoch:UUID(),version:1)
            fatalError("wrong document")
        } catch MeshPublicationError.edited {}
        precondition(vm.project == before && vm.history.undoStack.count == 1)
        let restored = vm.history.undo(current:vm.project,time:0)
        precondition(restored?.0 == first)
        print("PASS AppModel.publishMesh: selected + scrubbed, one undo, stale revision/document rejected")
    }
}
