import Foundation

public enum SampleProject {
    @available(*, deprecated, message: "Stock demonstrations removed")
    public static func make(preset: CharacterSpec.Preset = .blob) -> Project {
        blank()
    }

    public static func blank(width: Double = 1080, height: Double = 1920) -> Project {
        var p = Project(name: "Untitled")
        p.canvasWidth = width
        p.canvasHeight = height
        p.transparentBackground = true
        p.duration = 4
        return p
    }

    @available(*, deprecated, message: "Stock characters removed")
    public static func character(_ preset: CharacterSpec.Preset, name: String? = nil) -> Project {
        blank()
    }
}
