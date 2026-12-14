import Foundation

extension AppModel {
    @discardableResult
    func alignLayersToCanvas(_ ids: [UUID], primary: UUID) throws -> Int {
        var candidate = project
        let n = try CanvasSnap.alignLayers(ids:ids,primary:primary,preset:canvasSnap,time:currentTime,in:&candidate)
        if n > 0 { pause(); mutate(label:"对齐画布吸附",coalesce:0) { $0 = candidate } }
        return n
    }
}
