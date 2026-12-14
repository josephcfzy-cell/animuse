import Foundation

extension AppModel {
    /// A review or manual sheet commits all settings together. Reapplying the
    /// same preset should not stop playback or consume an undo slot.
    @discardableResult
    func setFilmExposure(angle: Double, samples: Int, grain: Double, seed: Int, phase: Double,
                         profile: FilmExposure.Profile? = nil, readout: Double? = nil,
                         heldLayers: Set<UUID>? = nil) throws -> Bool {
        var copy = project
        let recipe = FilmExposure(angle: angle, samples: samples, grain: grain, seed: seed, phase: phase,
                                  profile: profile, readout: readout == 0 ? nil : readout)
        let cameraChanged = try recipe.apply(to: &copy)
        let layersChanged = try heldLayers.map { try FilmExposure.setHeld($0, in: &copy) } ?? false
        guard cameraChanged || layersChanged else { return false }
        pause()
        mutate(label: "快门与胶片颗粒", coalesce: 0) { $0 = copy }
        return true
    }
}
