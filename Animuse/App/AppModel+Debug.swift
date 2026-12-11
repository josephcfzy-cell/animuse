import Foundation

extension AppModel {
    /// `-debug-dump`: writes what the renderer sees for every layer, so CI can report why something is missing.
    func debugDump() {
        var lines: [String] = []
        lines.append("renderer=\(renderer != nil) setupError=\(renderer?.setupError ?? "nil") cached=\(renderer?.cache.cachedCount ?? -1) built=\(renderer?.cache.buildCount ?? -1)")
        lines.append("canvas=\(canvasSize) zoom=\(viewZoom) center=\(String(describing: viewCenter)) rot=\(viewRotation) duration=\(project.duration) t=\(currentTime) revision=\(revision) playing=\(isPlaying)")
        lines.append("audio=\(project.audio?.fileName ?? "-") duration=\(project.audio?.duration ?? 0) mouthKeys=\(project.layers.first { $0.kind == .switchLayer && $0.tags.contains("mouth") }?.anim.switchIndex.keys.count ?? -1) speakQueue=\(speechQueue.count)")
        lines.append("sorted=\(project.sortedLayers.map { $0.name }.joined(separator: ","))")
        for l in project.sortedLayers {
            let has = renderer?.cache.asset(for: l.id) != nil
            lines.append("layer \(l.name) kind=\(l.kind.rawValue) visible=\(l.visible) shown=\(pose.isVisible(l)) opacity=\(pose.effectiveOpacity(l)) bones=\(l.boundBoneIDs.count) asset=\(has) pending=\(renderer?.cache.isPending(l.id) ?? false) blend=\(l.blendMode?.rawValue ?? "-") mask=\(l.maskLayerID != nil) bounds=\(l.bounds)")
        }
        let url = ProjectStore.documents.appendingPathComponent("animuse-debug.txt")
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}
