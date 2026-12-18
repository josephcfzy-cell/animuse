import Foundation

/// Alternate cels on ONE editable skeleton. Called only by the film director
/// when building a fresh film; opening a user's saved project changes nothing.
enum FilmProfileRig {
    struct Shot {
        let start: Double
        let last: Double
        /// In screen space: -1 = left, 0 = front, 1 = right.
        let direction: Int
    }

    // No preset alternate views: preserve the source-level contract only.
    @available(*, deprecated, message: "Author alternate views for original artwork")
    static func install(in p: inout Project, preset: CharacterSpec.Preset, shots: [Shot]) { }
}
