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
    func renderPupilRay(_ project:Project,_ time:Double,_ width:Int,_ height:Int,_ tap:Vec2) throws -> [UInt8] {
        try SVGHost.pupilRay(project,time,width,height,tap)
    }
    func renderStereoBGRA(project: Project, time: Double, width: Int, height: Int) throws -> [UInt8] {
        precondition((try? project.stereoView(.center)) == prepared)
        return try StereoHost.pixels(project,time,width,height)
    }
}
