import Foundation

// The real editor controller is compiled whole, not reproduced here. The
// Linux host replaces only the UI state container and Metal readback seam.
enum ProjectStore { static let exportsDirectory = URL(fileURLWithPath: CommandLine.arguments[1]) }
enum ExportError: Error { case noRenderer, renderFailed, setupFailed(String) }
#if os(Linux)
func autoreleasepool<T>(_ block: () throws -> T) rethrows -> T { try block() }
#endif
@MainActor final class AppModel {
    struct RenderQueue { var isRunning = false }
    var renderQueue = RenderQueue()
    var exportTask: Task<Void, Never>?
    var exportEpoch = UUID()
    var exportProgress: Double?
    var exportResult: URL?
    var exportMessage: String?
    var isRecording = false, filmInstallationInProgress = false
    var project = Project(), currentTime = 0.0
    func showToast(_ message: String, error: Bool) {}
}

final class Renderer {
    static func make() -> Renderer? { Renderer() }
    private var snapshot: Project?
    func prepare(project: Project, streamingShotAssets: Bool) {
        precondition(streamingShotAssets)
        snapshot = project
    }
    func renderBGRA(project: Project, time: Double, width: Int, height: Int) -> [UInt8]? {
        precondition(project == snapshot)
        let frame = Int((time * Double(project.fps)).rounded())
        precondition(time == Double(frame) / Double(project.fps))
        var bytes = [UInt8]()
        for y in 0..<height {
            for x in 0..<width {
                let a = x < 48 ? 255 : x < 100 ? 128 : 0
                let r = (x + frame) % 256, g = (2*y) % 256, b = (x + y) % 256
                bytes.append(UInt8(b * a / 255))
                bytes.append(UInt8(g * a / 255))
                bytes.append(UInt8(r * a / 255))
                bytes.append(UInt8(a))
            }
        }
        return bytes
    }
}
