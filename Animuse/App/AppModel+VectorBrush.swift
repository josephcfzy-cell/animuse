import Foundation

extension AppModel {
    func startVectorStroke() {
        pause()
        let cel = selectedCelTrack
        let required = vectorBrush.tip == .eraser || brushOnSelection
        vectorTouch = VectorBrush.Touch(document:documentEpoch,revision:revision,time:currentTime,
                           recipe:vectorBrush,layer:cel ?? (required ? selection.layerID : nil),requireSelection:required)
    }

    func cancelVectorStroke() {
        vectorTouch = nil
        strokePoints.removeAll()
        strokeForces.removeAll()
        inputActive = false
    }

    func commitVectorStroke() {
        guard let touch = vectorTouch else { return }
        defer { cancelVectorStroke() }
        guard touch.document == documentEpoch, touch.revision == revision,
              touch.time == currentTime, !strokePoints.isEmpty else { return }
        do {
            guard touch.layer != nil || !touch.requireSelection else { throw VectorBrush.Problem.layer }
            var candidate = project
            let id = try touch.recipe.apply(layerID:touch.layer, points:strokePoints,
                                            pressure:strokeForces, time:touch.time,in:&candidate)
            guard candidate != project else { return }
            let root = CelExposure.parent(for:id,in:candidate)
            mutate(label:"画笔 · " + touch.recipe.tip.title,coalesce:0) { $0 = candidate }
            selection = .layer(root ?? id)
            selectedPoint = nil
            if root != nil, let snapped = try? CelExposure.frameTime(touch.time,in:project) { scrub(to:snapped) }
        } catch { showToast(error.localizedDescription,error:true) }
    }

    /// Keep endpoints and pressure in step for a sustained coalesced Pencil drag.
    /// The same bounded sample stream feeds the preview and the committed art.
    func reduceVectorStrokeIfNeeded() {
        guard strokePoints.count >= 512, strokePoints.count == strokeForces.count else { return }
        var keep = [0]
        for i in stride(from:1,to:strokePoints.count-2,by:2) {
            let pivot = (strokeForces[i-1] + strokeForces[min(i+2,strokeForces.count-1)]) * 0.5
            keep.append(abs(strokeForces[i] - pivot) > abs(strokeForces[i+1] - pivot) ? i : i+1)
        }
        keep.append(strokePoints.count-1)
        strokePoints = keep.map { strokePoints[$0] }
        strokeForces = keep.map { strokeForces[$0] }
    }
}
