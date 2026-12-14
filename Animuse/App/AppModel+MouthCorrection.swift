import Foundation

extension AppModel {
    @discardableResult
    func correctMouth(_ command: MouthCorrection.Command, epoch: UUID, revision expected: Int) throws -> Int {
        guard documentEpoch == epoch, revision == expected else { throw MouthCorrection.Problem.stale }
        var candidate = project
        let count = try MouthCorrection.apply(command, in: &candidate)
        if count > 0 { mutate(label: "校正口型", coalesce: 0) { $0 = candidate } }
        return count
    }
}
