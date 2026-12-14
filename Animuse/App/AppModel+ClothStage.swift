import Foundation

extension PhysicsProposal {
    static func cloth(_ settings: ClothStage.Settings, layerID: UUID, circleID: UUID? = nil,
                      in source: Project, epoch: UUID, revision: Int) throws -> Self {
        var next = source
        let report = try ClothStage.bake(settings,layerID:layerID,circleID:circleID,in:&next)
        let target = source.layer(layerID)?.name ?? ""
        let summary = "\(target) · \(report.summary)\n细分原图为三角面，写入可编辑节点键。烘焙后不再实时计算。"
        let frame = report.firstRelease.map { ($0+settings.last+1)/2 } ?? (settings.first+settings.last)/2
        return Self(original:source,proposed:next,epoch:epoch,revision:revision,label:"布面与撕裂",
                    summary:summary,first:settings.first,last:settings.last,preview:frame)
    }
}
