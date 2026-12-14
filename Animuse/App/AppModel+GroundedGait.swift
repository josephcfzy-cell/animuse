import Foundation

/// Sampling and verification may run outside the UI thread. An interrupted
/// analysis has no side effects and a stale review cannot replace a document.
struct GroundedGaitReview {
    let source: Project
    let result: Project
    let spec: GroundedGaitSpec
    let report: GroundedGaitReport

    init(project: Project, spec: GroundedGaitSpec) throws {
        source = project
        self.spec = spec
        var next = project
        report = try next.bakeGroundedGait(spec)
        result = next
    }
}

extension AppModel {
    func commitGroundedGait(_ review: GroundedGaitReview, matching spec: GroundedGaitSpec) throws {
        guard project == review.source, spec == review.spec else { throw GroundedGaitError.stale }
        pause()
        mutate(label: spec.overlap < 0 ? "生成接地跑步" : "生成接地步行", coalesce: 0) { $0 = review.result }
        scrub(to: review.result.frameClock.seconds(spec.first))
        selectBone(spec.root)
    }
}

/// Starting values, not a claim that arbitrary proportions can reach a goal.
/// Use the evaluated hip pivots and spans, not default project dimensions.
struct GroundedGaitEstimate {
    let y: Double
    let step: Double
    let lift: Double
    let bounce: Double

    init(project: Project, near: UUID, far: UUID, frame: Int) throws {
        guard project.frameRate > 0 else { throw GroundedGaitError.timing }
        var source = project
        source.layers = []; source.camera = CameraAnimation()
        let pose = Pose(project: source, time: project.frameClock.seconds(frame))
        var floor = Double.infinity
        var span = Double.infinity
        for id in [near, far] {
            guard let tip = source.bone(id), let hip = source.bone(tip.parentID),
                  pose.boneWorld[id] != nil, pose.boneWorld[hip.id] != nil else {
                throw GroundedGaitError.inactive(frame)
            }
            let length = pose.boneHead(hip).distance(to: pose.boneHead(tip)) +
                pose.boneHead(tip).distance(to: pose.boneTail(tip))
            guard (0.1...1e6).contains(length) else { throw GroundedGaitError.geometry(tip.name) }
            span = min(span, length)
            floor = min(floor, pose.boneHead(hip).y + 0.90 * length)
        }
        guard abs(floor) <= 1e6 else { throw GroundedGaitError.settings }
        y = floor
        step = span * 0.47
        lift = span * 0.16
        bounce = span * 0.038
    }
}
