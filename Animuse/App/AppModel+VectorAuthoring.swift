import Foundation

/// The modal editor previews in a value copy. A concurrent document switch,
/// undo/redo or scrub invalidates the preview rather than overwriting work.
extension AppModel {
    @discardableResult
    func commitVectorEdit(layerID:UUID, shape:Int, operation:VectorAuthoring.Operation,
                          time:Double, keyed:Bool, epoch:UUID, revision:Int) throws -> Int {
        guard self.revision == revision, documentEpoch == epoch, currentTime == time else {
            throw VectorAuthoring.Problem.stale
        }
        var draft = project
        let count = try VectorAuthoring.apply(layerID:layerID,shape:shape,operation:operation,
                                              time:time,keyed:keyed,in:&draft)
        guard count > 0, draft != project else { return 0 }
        try ProjectFile.validate(draft)
        pause()
        mutate(label:shape == -1 ? "网格磁笔" : (keyed ? "编辑形状帧" : "精调矢量路径"),
               coalesce:0) { $0 = draft }
        return count
    }
}
