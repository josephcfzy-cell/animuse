import Foundation

// run.sh appends the unmodified production startExport/cancelExport methods.
// A suspended exporter deliberately finishes after cancellation. No Apple
// codec or GPU is emulated; this checks ownership of the final file only.
private struct Project {
    struct Comp { let name:String; let id:UUID }
    var layerCompList:[Comp] = []
    func layerCompSnapshot(id:UUID?) throws -> Project { self }
}
private struct ExportOptions {
    enum Format {
        case mp4, proRes, html, psd
        var isSequence:Bool { false }
        var title:String { "MP4" }
    }
    var format = Format.mp4, fps = 24, includeAudio = false, splitLayerComps = false
    // Mirrors Animuse/Export/Exporter.swift (commit 57b4779):
    // ProRes audio opt-in, HTML per-source-frame choice and PSD frame range.
    var includeProResAudio = false, htmlEverySourceFrame = false
    var layerCompLabel:String?, psdTime = 0.0, scale = 1.0, psdFrames:Range<Int>?
    func validateSequence(readyToRender:Bool) throws {}
}
private enum ProResSoundtrack {
    static func source(in project: Project) throws -> Int { 0 }
}
private enum ProjectStore {
    static let exportsDirectory = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        .appendingPathComponent("Exports",isDirectory:true)
}
private enum ExportError:Error { case cancelled }
private enum DiagLog {
    static func note(_ tag:String,_ log:String) {}
    static func error(_ tag:String,_ log:String) {}
}
private actor FileGate {
    var pending:[CheckedContinuation<URL,Never>] = []
    func wait() async -> URL { await withCheckedContinuation { pending.append($0) } }
    func ready(_ count:Int) async {
        for _ in 0..<3000 {
            if pending.count == count { return }
            try? await Task.sleep(nanoseconds:1_000_000)
        }
        fatalError("export completion did not suspend")
    }
    func release(_ url:URL) { pending.removeFirst().resume(returning:url) }
}
private struct Exporter {
    static let gate = FileGate()
    struct Output { let url:URL; let frameCount:Int }
    func export(project:Project, options:ExportOptions, progress:@escaping @Sendable(Double)->Void) async throws -> Output {
        let url = await Self.gate.wait()
        return Output(url:url,frameCount:1)
    }
}
@MainActor private final class AppModel {
    struct Queue { var isRunning = false }
    var renderQueue = Queue(), exportEpoch = UUID(), project = Project(), currentTime = 0.0
    var exportTask:Task<Void,Never>?, exportResult:URL?, exportProgress:Double?, exportMessage:String?
    func exportHTML(includeAudio:Bool,fps:Int,everySourceFrame:Bool = false) { fatalError("unexpected HTML") }
    func showToast(_ text:String,error:Bool) { fatalError("unexpected error") }
}

@main private enum VerifyExport {
    @MainActor static func main() async throws {
        let vm = AppModel(), fm = FileManager.default, gate = Exporter.gate
        let dir = ProjectStore.exportsDirectory
        let old = dir.appendingPathComponent("Animuse-stale.mp4")
        let kept = dir.appendingPathComponent("Animuse-final.mp4")
        let other = dir.deletingLastPathComponent().appendingPathComponent("Animuse-retain.mp4")
        for url in [old,kept,other] { try Data([1,2,3]).write(to:url,options:.withoutOverwriting) }
        vm.startExport(options:ExportOptions())
        let task1 = vm.exportTask!
        await gate.ready(1)
        vm.cancelExport()
        vm.startExport(options:ExportOptions())
        let task2 = vm.exportTask!
        await gate.ready(2)
        await gate.release(old)
        await task1.value
        precondition(!fm.fileExists(atPath:old.path))
        precondition(vm.exportTask != nil && vm.exportResult == nil)
        precondition(fm.fileExists(atPath:kept.path))
        await gate.release(kept)
        await task2.value
        precondition(vm.exportResult == kept && vm.exportTask == nil)
        vm.startExport(options:ExportOptions())
        let task3 = vm.exportTask!
        await gate.ready(1)
        vm.cancelExport()
        await gate.release(other)
        await task3.value
        precondition(fm.fileExists(atPath:other.path) && fm.fileExists(atPath:kept.path))
        precondition(vm.exportResult == nil)
        print("Late export: 6/6 passed (production controller; suspended test exporter, no Apple codecs).")
    }
}
