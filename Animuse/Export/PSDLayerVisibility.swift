import Foundation

/// PSD flattens certain render paths to leaves. Respect switches and hidden parents
/// even when a visible graphic is nested inside an ordinary cel group.
enum PSDLayerVisibility {
    static func isVisible(_ layer: Layer, in pose: Pose) -> Bool {
        guard layer.visible, layer.timelineBlock?.shown(at:pose.time) != false, layer.stageLane?.span?.contains(pose.time) != false, !pose.inactiveRigLayers.contains(layer.id) else { return false }
        var child = layer
        var visited: Set<UUID> = [layer.id]
        while let parentID = child.parentID {
            guard visited.insert(parentID).inserted,
                  let parent = pose.layerAt(parentID), parent.visible,
                  parent.timelineBlock?.shown(at:pose.time) != false, parent.stageLane?.span?.contains(pose.time) != false,
                  !pose.inactiveRigLayers.contains(parentID) else { return false }
            if parent.kind == .switchLayer && pose.activeSwitchChild(parent)?.id != child.id {
                return false
            }
            child = parent
        }
        return true
    }
}
