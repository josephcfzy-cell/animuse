import Foundation

extension AppModel {
    @discardableResult func transformSelectedLayers(ids: [UUID], primary: UUID, delta: Vec2, rotation: Double,
                                                   scale: Double, time: Double) throws -> Int {
        var copy = project
        let result = try LayerBatch.apply(ids:ids,primary:primary,delta:delta,rotation:rotation,scale:scale,time:time,in:&copy)
        if result > 0 {
            pause()
            mutate(label:"多选图层变换",coalesce:0) { $0 = copy }
        }
        return result
    }

    @discardableResult func setSelectedLayersVisible(ids: [UUID], visible: Bool) throws -> Int {
        var copy = project
        let result = try LayerBatch.setVisible(ids:ids,visible:visible,in:&copy)
        if result > 0 {
            pause()
            mutate(label:"批量设置图层显隐",coalesce:0) { $0 = copy }
        }
        return result
    }
}
