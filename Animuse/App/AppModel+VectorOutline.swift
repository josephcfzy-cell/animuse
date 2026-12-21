import Foundation

extension AppModel {
    func editVectorOutline(layer: UUID, shape: Int, colorHex: String?, strokeWidth: Double?,
                           epoch: UUID, revision expected: Int) throws {
        try editVectorOutline(layer:layer,shape:shape,colorHex:colorHex,strokeWidth:strokeWidth,
                              preservingPressureRatio:false,epoch:epoch,revision:expected)
    }

    func editVectorOutline(layer: UUID, shape: Int, colorHex: String?, strokeWidth: Double?,
                           preservingPressureRatio: Bool, epoch: UUID, revision expected: Int) throws {
        guard documentEpoch == epoch, revision == expected else { throw VectorOutlineEdit.Failure.stale }
        var next = project
        try VectorOutlineEdit.apply(layer: layer, shape: shape, colorHex: colorHex, strokeWidth: strokeWidth,
                                    preservingPressureRatio:preservingPressureRatio, in: &next)
        mutate(label: "修改形状描边", coalesce: 0) { $0 = next }
    }

    func editVectorSolidFill(layer: UUID, shape: Int, colorHex: String,
                             epoch: UUID, revision expected: Int) throws {
        guard documentEpoch == epoch, revision == expected else { throw VectorSolidFillEdit.Failure.stale }
        var next = project
        try VectorSolidFillEdit.apply(layer:layer,shape:shape,colorHex:colorHex,in:&next)
        try ProjectFile.validate(next)
        mutate(label:"修改形状填色",coalesce:0) { $0 = next }
    }
    func editVectorSolidFillKey(layer:UUID,shape:Int,frame:Int,colorHex:String,epoch:UUID,revision expected:Int) throws {
        guard documentEpoch == epoch, revision == expected else { throw VectorSolidFillEdit.Failure.stale }
        var next = project
        try VectorSolidFillEdit.applyKey(layer:layer,shape:shape,frame:frame,colorHex:colorHex,in:&next)
        try ProjectFile.validate(next)
        mutate(label:"修改纯色填充关键帧",coalesce:0) { $0 = next }
    }

}
