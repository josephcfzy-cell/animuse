import Foundation

extension AppModel {
    @discardableResult
    func fillVectorRegion(layerID: UUID, seed: Vec2, gap: Double, color: String,
                          mode: VectorBucket.Mode = .trace) throws -> Int {
        var candidate = project
        let n = try VectorBucket.apply(layerID:layerID,seed:seed,gap:gap,color:color,
                                       mode:mode,time:currentTime,in:&candidate)
        commitBucketPreview(candidate,label:mode.title)
        return n
    }

    @discardableResult
    func trimVector(layerID:UUID, seed:Vec2, tolerance:Double, mode:VectorTrim.Mode) throws -> Int {
        var candidate = project
        let n = try VectorTrim.apply(layerID:layerID,seed:seed,tolerance:tolerance,mode:mode,in:&candidate)
        commitBucketPreview(candidate,label:mode.title)
        return n
    }

    /// Commit the revision-checked value already shown to the artist. No
    /// second Metal readback and no new geometry calculation on Apply.
    func commitBucketPreview(_ candidate:Project,label:String) {
        guard candidate != project else { return }
        pause()
        selectedPoint = nil
        mutate(label:label,coalesce:0) { $0 = candidate }
    }
}
