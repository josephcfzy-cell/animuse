import Foundation

extension AppModel {
    @discardableResult
    func editPointGroup(layerID: UUID, shape: Int, anchors: [Int], op: PointGroupEdit.Operation,
                        time: Double, keyed: Bool) throws -> Int {
        var next = project
        let count = try PointGroupEdit.apply(layerID: layerID, shape: shape, anchors: anchors,
                                             operation: op, time: time, keyed: keyed, in: &next)
        if next != project {
            if project.layer(layerID)?.art?.pointTopology != next.layer(layerID)?.art?.pointTopology {
                selectedPoint = nil
            }
            pause()
            mutate(label: keyed ? "点群形状帧" : "点群变形", coalesce: 0) { $0 = next }
        }
        return count
    }
}
