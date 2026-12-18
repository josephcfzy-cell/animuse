import Foundation

/// Blank starting documents. The app bundles no stock character, scene or demo:
/// every actor and set is original art drawn by a configured model or imported.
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
