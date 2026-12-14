import Foundation

extension AppModel {
    func reflectPose(root: UUID, pairs: [PoseReflectEdit.Pair], mode: PoseReflectEdit.Mode,
                     isolated: Bool = false, axis: PoseReflectEdit.Axis = .bindVertical) throws {
        var next = project
        if isolated {
            let frame = try PoseReflectEdit.frame(at:currentTime,in:next)
            try PoseReflectEdit.applyFrame(root:root,pairs:pairs,mode:mode,frame:frame,axis:axis,in:&next)
            if next != project {
                pause()
                mutate(label:"单帧姿态镜像",coalesce:0) { $0 = next }
                scrub(to:next.frameClock.seconds(frame))
            }
        } else {
            try PoseReflectEdit.apply(root:root,pairs:pairs,mode:mode,at:currentTime,in:&next)
            if next != project { pause(); mutate(label:"按照配对镜像姿势",coalesce:0) { $0 = next } }
        }
    }

    /// Quick command: scope to the selected skeleton, never edit all matching
    /// names in an unrelated cast. Use the pairing sheet for custom names.
    func swapNamedPoseFrame() throws -> Int {
        let frame = try PoseReflectEdit.frame(at:currentTime,in:project)
        let time = project.frameClock.seconds(frame)
        let rig = project.parented(at:time)
        var found: (UUID,[PoseReflectEdit.Pair])?
        for root in rig.rootBones {
            if let selected = selection.boneID, selected != root.id,
               !rig.descendants(ofBone:root.id).contains(selected) { continue }
            let pairs = try PoseReflectEdit.suggestedPairs(root:root.id,in:project,at:time)
            if pairs.isEmpty { continue }
            guard found == nil else { throw PoseReflectEdit.FrameProblem.ambiguous }
            found = (root.id,pairs)
        }
        guard let (root,pairs) = found else { throw PoseReflectEdit.FrameProblem.ambiguous }
        try reflectPose(root:root,pairs:pairs,mode:.swap,isolated:true)
        return pairs.count
    }
}
