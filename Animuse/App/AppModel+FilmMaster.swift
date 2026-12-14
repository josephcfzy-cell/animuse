import Foundation

extension AppModel {
    /// A sheet owns its draft: no live changes, selections or playhead moves
    /// until Apply. A stale view cannot redirect imported shots to a new file.
    func commitFilmMaster(_ next: FilmMaster?, epoch: UUID, revision expected: Int) throws {
        guard documentEpoch == epoch, revision == expected else { throw FilmMaster.Problem.stale }
        guard project.filmMaster != next else { throw FilmMaster.Problem.noChange }
        try next?.validate(in:project)
        mutate(label:"编辑母时间轴",coalesce:0) { $0.filmMaster = next }
    }
}
