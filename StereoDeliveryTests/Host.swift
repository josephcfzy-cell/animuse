import Foundation
struct CLIProblem: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}
enum ProjectStore {
    static let exportsDirectory = URL(fileURLWithPath: CommandLine.arguments[1])
    static func audioURL(fileName:String) -> URL? {
        guard ["printed.wav","broken.wav"].contains(fileName) else { return nil }
        return exportsDirectory.appendingPathComponent(fileName)
    }
}
enum ExportError: Error { case noRenderer, renderFailed, setupFailed(String) }
#if os(Linux)
func autoreleasepool<T>(_ block: () throws -> T) rethrows -> T { try block() }
#endif
@MainActor final class AppModel {
    struct RenderQueue { var isRunning = false }
    var renderQueue = RenderQueue()
    var exportTask: Task<Void,Never>?
    var exportEpoch = UUID()
    var exportProgress: Double?
    var exportResult: URL?
    var exportMessage: String?
    var isRecording = false, filmInstallationInProgress = false, isPlaying = false
    var project = Project()
    var history = [Project]()
    func pause() { isPlaying = false }
    func mutate(label: String, coalesce: Double, _ edit: (inout Project) -> Void) {
        precondition(coalesce == 0)
        history.append(project)
        edit(&project)
    }
    func showToast(_ message: String, error: Bool) {}
}
final class Renderer {
    static func make() -> Renderer? { Renderer() }
    private var prepared: Project?
    func prepare(project: Project, streamingShotAssets: Bool) {
        precondition(streamingShotAssets)
        prepared = project
    }
    func renderBGRA(project: Project, time: Double, width: Int, height: Int) -> [UInt8]? {
        precondition((try? project.stereoView(.center)) == prepared)
        return try? FilmExposureRenderer.render(project: project, time: time, width: width, height: height,
                                                sample: SVGHost.pixels)
    }
}
