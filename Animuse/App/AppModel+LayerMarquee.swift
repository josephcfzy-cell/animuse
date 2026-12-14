import Foundation

extension AppModel {
    /// A selection-only operation does not dirty the project. Drag, rotate,
    /// scale and changing the pivot in a single session are one undo unit.
    func commitMarquee(_ edit: LayerMarquee.Session) throws {
        guard edit.epoch == documentEpoch, edit.revision == revision, edit.playhead == currentTime,
              edit.original == project else { throw LayerMarquee.Problem.stale }
        if edit.project != project {
            pause()
            mutate(label:"画布多选变换",coalesce:0) { $0 = edit.project }
        }
        selectLayer(edit.pick.main)
    }
}
