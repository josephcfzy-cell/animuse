import Foundation

extension AppModel {
    @discardableResult
    func reorderVectorShapes(layerID: UUID, selection: [Int], move: ShapeStackEdit.Move, time: Double? = nil) throws -> [Int] {
        var next = project
        let result = try ShapeStackEdit.apply(layerID:layerID,selection:selection,move:move,time:time,in:&next)
        if next != project {
            pause()
            mutate(label:time == nil ? "重排矢量形状" : "形状排序键",coalesce:0) { $0 = next }
        }
        return result
    }

    func removeShapeOrderKey(layerID: UUID, at time: Double) throws {
        var next = project
        try ShapeStackEdit.removeKey(layerID: layerID, at: time, in: &next)
        pause()
        mutate(label: "删除形状排序键", coalesce: 0) { $0 = next }
    }

    @discardableResult
    func arrangeLiquidShape(layerID: UUID, index: Int, operation: LiquidOperation,
                            rounding: Double, hollow: Bool) throws -> Int {
        var next = project
        let result = try ShapeStackEdit.configure(layerID: layerID, at: index,
                                                  operation: operation, rounding: rounding,
                                                  hollow: hollow, in: &next)
        if next != project {
            pause()
            mutate(label: "液态形状与顺序", coalesce: 0) { $0 = next }
        }
        return result
    }
}
