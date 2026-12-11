import Foundation

/// Writes a mouth track: one discrete key per change, 0 (closed) … 3 (wide).
public enum MouthTrack {
    /// `offset` > 0 lays an utterance into an existing track and gives the mouth back afterwards.
    public static func apply(levels: [Int], fps: Int, to project: inout Project, offset: Double = 0) -> Bool {
        guard let i = project.layers.firstIndex(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }) else { return false }
        let count = max(1, project.layers[i].childIDs.count)
        let later = offset > 0.001
        let before = later ? project.layers[i].anim.switchIndex.value(at: offset) : 0
        if !later { project.layers[i].anim.switchIndex.clear() }
        var prev = Int((later ? before : 0).rounded()) - (later ? 0 : 1)
        for (f, lvl) in levels.enumerated() {
            let v = max(0, min(count - 1, lvl))
            if v != prev {
                project.layers[i].anim.switchIndex.setKey(time: offset + Double(f) / Double(max(1, fps)), value: Double(v), easing: .linear)
                prev = v
            }
        }
        project.layers[i].anim.switchIndex.setKey(time: offset + Double(levels.count) / Double(max(1, fps)), value: before, easing: .linear)
        return true
    }
}
