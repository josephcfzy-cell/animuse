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

struct PointColorReview {
    let layer:UUID
    let shape:Int
    let time:Double
    let epoch:UUID
    let revision:Int
    let before:VectorShape
    let after:VectorShape
    let output:Project
    let changed:Int
}

extension AppModel {
    func previewPointColors(layer:UUID, shape:Int, vertices:[Int], pigment:PointColors.Swatch?,
                            epoch:UUID, revision:Int) throws -> PointColorReview {
        guard documentEpoch == epoch, self.revision == revision,
              let before = project.layer(layer)?.vectorArt(at:currentTime,samplingPaint:false),
              before.shapes.indices.contains(shape) else { throw VectorAuthoring.Problem.stale }
        var draft = project
        let edited = try PointColors.apply(layer:layer,shape:shape,vertices:vertices,paint:pigment,in:&draft)
        guard edited > 0 else { throw PointColors.Problem.vertex }
        try draft.refreshRigReferences(previous:project)
        try ProjectFile.validate(draft)
        guard let after = draft.layer(layer)?.vectorArt(at:currentTime,samplingPaint:false),
              after.shapes.indices.contains(shape) else { throw PointColors.Problem.shape }
        return PointColorReview(layer:layer,shape:shape,time:currentTime,epoch:epoch,revision:revision,
                                before:before.shapes[shape],after:after.shapes[shape],output:draft,changed:edited)
    }

    func commitPointColors(_ proposal:PointColorReview) throws {
        guard documentEpoch == proposal.epoch, revision == proposal.revision, currentTime == proposal.time
        else { throw VectorAuthoring.Problem.stale }
        pause()
        mutate(label:"点色填充 · \(proposal.changed) 节点",coalesce:0) { $0 = proposal.output }
    }
}
