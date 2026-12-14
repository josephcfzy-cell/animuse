import Foundation

/// Writes a mouth track: one discrete key per change, 0 (closed) … 3 (wide).
public enum MouthTrack {
    public static func apply(levels: [Int], fps: Int, to project: inout Project, offset: Double = 0) -> Bool {
        apply(levels: levels, clock: FrameClock(nominal: fps), to: &project, offset: offset)
    }

    /// Full imports replace the take; layered speech replaces only its interval,
    /// even at frame 0. An overlapping earlier line must not punch back through.
    public static func apply(levels: [Int], clock: FrameClock, to project: inout Project,
                             offset: Double = 0, overlay: Bool = false, targetID: UUID? = nil) -> Bool {
        guard offset.isFinite, offset >= 0, !levels.isEmpty, clock.rate > 0,
              let i = project.layers.firstIndex(where: {
                  (targetID == nil || $0.id == targetID) && $0.kind == .switchLayer && $0.tags.contains("mouth")
              }),
              !project.layers[i].childIDs.isEmpty, project.layers[i].anim.switchIndex.isDiscrete else { return false }
        let count = project.layers[i].childIDs.count
        let source = project.layers[i].anim.switchIndex
        let patch = overlay || offset > 0
        let origin = Int(exactly: (offset * clock.rate).rounded())
        func time(_ f: Int) -> Double {
            if let n = origin, n <= Int.max - f, abs(clock.seconds(n) - offset) < 1e-9 {
                return clock.seconds(n + f)
            }
            return offset + clock.seconds(f)
        }
        let start = time(0), end = time(levels.count)
        guard start.isFinite && end.isFinite && end > start else { return false }
        var keys = patch ? Array(source.keys.prefix(while: { $0.time < start })) : []
        var prev = -1
        for (f, level) in levels.enumerated() {
            let shape = max(0, min(count - 1, level))
            if shape != prev {
                keys.append(Keyframe(time: time(f), value: Double(shape), easing: .linear))
                prev = shape
            }
        }
        let after = patch ? source.keys.drop(while: { $0.time < end }) : []
        if after.first?.time != end {
            keys.append(Keyframe(time: end, value: patch ? source.value(at: end) : 0, easing: .linear))
        }
        project.layers[i].anim.switchIndex.keys = keys + after
        return true
    }
}
