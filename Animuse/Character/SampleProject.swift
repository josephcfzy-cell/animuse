import Foundation

/// Starting documents contain no stock actors or scenery. The optional
/// animated SVG import example is bundled separately from new documents.
public enum SampleProject {
    public static func blank(width: Double = 1080, height: Double = 1920) -> Project {
        var p = Project(name: "Untitled")
        p.canvasWidth = width
        p.canvasHeight = height
        p.transparentBackground = true
        p.duration = 4
        return p
    }
}
