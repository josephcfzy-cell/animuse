import Foundation

/// Compatibility for old source-level clients. No stock projects or artwork
/// are bundled or instantiated. New projects start with a blank canvas.
public enum SceneTemplates {
    public struct Template: Identifiable {
        public var id: String
        public var name: String
        public var summary: String
        public var build: () -> Project
    }
    public static func all() -> [Template] { [] }
    @discardableResult
    public static func instantiate(_ id: String, into project: inout Project) -> Bool { false }
}
