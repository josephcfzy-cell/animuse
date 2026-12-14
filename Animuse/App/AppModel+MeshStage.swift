import Foundation

extension AppModel {
    enum MeshPublicationError: LocalizedError {
        case edited
        var errorDescription: String? { "工程已经更改，未写入旧的三维预览。请重新打开三维网格。" }
    }

    /// Keep heavy computation off the main actor and reject stale previews both
    /// before scheduling and after the worker returns. One Undo restores assets too.
    @discardableResult
    func publishMesh(_ mesh: MeshStage, name: String, replacing id: UUID?,
                     epoch: UUID, version: Int) async throws -> UUID {
        guard documentEpoch == epoch && revision == version else { throw MeshPublicationError.edited }
        pause()
        let initial = project
        let result = try await Self.prepareMesh(mesh,name: name,replacing: id,project: initial)
        try Task.checkCancellation()
        guard documentEpoch == epoch && revision == version && project == initial else {
            throw MeshPublicationError.edited
        }
        mutate(label: id == nil ? "添加三维网格" : "更新三维网格",coalesce: 0) { $0 = result.0 }
        selectLayer(result.1)
        scrub(to:0)
        return result.1
    }

    nonisolated static func prepareMesh(_ mesh: MeshStage, name: String, replacing id: UUID?,
                                        project: Project) async throws -> (Project,UUID) {
        try Task.checkCancellation()
        var draft = project
        let root = try mesh.bake(name: name,replacing: id,in: &draft)
        return (draft,root)
    }
}
