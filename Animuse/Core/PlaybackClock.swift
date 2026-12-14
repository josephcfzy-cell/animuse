import Foundation

/// The editor clock does not know about the display link or AVAudioPlayer.
enum PlaybackClock {
    typealias Area = (start:Double, stop:Double, end:Double)
    struct Step: Equatable {
        let time: Double
        let stopped: Bool
        let wrapped: Bool
    }

    /// Preview is the only operation constrained to the work area. A paused
    /// scrub, an AI seek and a render may still inspect any source frame.
    static func start(from time:Double, duration:Double, area:Area?) -> Double {
        if let area {
            guard time.isFinite, time >= area.start, time < area.stop else { return area.start }
            return time
        }
        guard time.isFinite, time >= 0, time < duration - 0.001 else { return 0 }
        return time
    }

    static func advance(from time:Double, by delta:Double, duration:Double, loop:Bool, area:Area?) -> Step {
        guard let area else { return advance(from:time, by:delta, duration:duration, loop:loop) }
        let length = area.end - area.start
        guard area.start >= 0, area.start <= area.stop, area.stop < area.end, area.end <= duration,
              length.isFinite else { return Step(time:0,stopped:true,wrapped:false) }
        let reset = !time.isFinite || time < area.start || time >= area.end
        let base = reset ? area.start : time
        let elapsed = delta.isFinite ? max(0,min(0.1,delta)) : 0
        let next = base + elapsed
        // Snap the subtraction noise on long fractional timelines, but not
        // the final displayed frame. The end time itself is never presented.
        let epsilon = max(area.end.ulp * 4, 1e-12)
        if next < area.end - epsilon {
            return Step(time:next, stopped:false, wrapped:reset)
        }
        guard loop else { return Step(time:area.stop, stopped:true, wrapped:false) }
        let remainder = max(0,next - area.end).truncatingRemainder(dividingBy:length)
        let offset = remainder <= epsilon || length-remainder <= epsilon ? 0 : remainder
        return Step(time:area.start + offset, stopped:false, wrapped:true)
    }

    static func advance(from time: Double, by delta: Double, duration: Double, loop: Bool) -> Step {
        guard duration.isFinite, duration > 0 else {
            return Step(time: 0, stopped: true, wrapped: false)
        }
        let position = time.isFinite ? min(duration, max(0, time)) : 0
        let elapsed = delta.isFinite ? min(0.1, max(0, delta)) : 0
        let next = position + elapsed
        guard next >= duration else {
            return Step(time: next, stopped: false, wrapped: false)
        }
        if loop {
            return Step(time: next.truncatingRemainder(dividingBy: duration), stopped: false, wrapped: true)
        }
        return Step(time: duration, stopped: true, wrapped: false)
    }
}
