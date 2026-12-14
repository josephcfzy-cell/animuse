import Foundation

extension AppModel {
    /// A review or manual sheet commits all settings together. Reapplying the
    /// same preset should not stop playback or consume an undo slot.
    @discardableResult
    func setFilmExposure(angle: Double, samples: Int, grain: Double, seed: Int, phase: Double, profile: FilmExposure.Profile? = nil) throws -> Bool {
        var copy = project
        let recipe = FilmExposure(angle: angle, samples: samples, grain: grain, seed: seed, phase: phase, profile:profile)
        guard try recipe.apply(to: &copy) else { return false }
        pause()
        mutate(label: "快门与胶片颗粒", coalesce: 0) { $0.camera.exposure = copy.camera.exposure }
        return true
    }
}
