import Foundation

/// The displayed proposal is the only project that can be accepted. Never
/// re-simulate at commit, never modify the live canvas during scrubbing.
struct PhysicsProposal {
    let original: Project
    let proposed: Project
    let epoch: UUID
    let revision: Int
    let label: String
    let summary: String
    let first: Int
    let last: Int
    let preview: Int

    static func rigid(_ settings: RigidStage.Settings, in source: Project, epoch: UUID, revision: Int) throws -> Self {
        var next = source
        let report = try RigidStage.bake(settings,in:&next)
        return Self(original:source,proposed:next,epoch:epoch,revision:revision,label:"刚体碰撞烘焙",
                    summary:report.summary,first:settings.first,last:settings.last,
                    preview:report.firstImpact ?? (settings.first+settings.last)/2)
    }
}

extension AppModel {
    func applyPhysics(_ proposal: PhysicsProposal) throws {
        guard documentEpoch == proposal.epoch, revision == proposal.revision, project == proposal.original else {
            throw PhysicsKeys.Problem.stale
        }
        pause()
        mutate(label:proposal.label,coalesce:0) { $0 = proposal.proposed }
    }
}

extension PhysicsProposal {
    static func spring(_ input: SpringFollow.Settings, in source: Project, epoch: UUID, revision: Int) throws -> Self {
        var next = source
        let summary = try SpringFollow.bake(input,in:&next)
        return Self(original:source,proposed:next,epoch:epoch,revision:revision,label:"骨骼错帧与弹性烘焙",
                    summary:summary,first:input.first,last:input.last,preview:input.gusts.first?.stop ?? ((input.first + input.last)/2))
    }
}
