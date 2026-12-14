import SwiftUI
import UniformTypeIdentifiers

private struct MeshArchive:FileDocument {
    static var readableContentTypes:[UTType] { [.zip] }
    let data:Data
    init(_ bytes:Data) { data = bytes }
    init(configuration:ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}

struct MeshPackageSheet:View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected:UUID?
    @State private var job:Task<Void,Never>?
    @State private var issue = ""
    @State private var archive:MeshArchive?
    @State private var exporting = false
    private var candidates:[Layer] { vm.project.sortedLayers.filter { $0.meshStage != nil } }
    var body:some View {
        NavigationStack {
            Form {
                Section("三维轨道") {
                    Picker("模型",selection:$selected) {
                        Text("请选择").tag(nil as UUID?)
                        ForEach(candidates) { l in Text(l.name).tag(l.id as UUID?) }
                    }.disabled(job != nil)
                    if candidates.isEmpty { Text("请先创建三维投影或导入 OBJ。") }
                }
                if let mesh = candidates.first(where:{ $0.id == selected })?.meshStage {
                    Section("ZIP 内容") {
                        Text("\(mesh.objectCount) 个对象 · \(mesh.frames) 个 OBJ · \(mesh.frameClock.label) fps")
                        Text("逐帧世界坐标、MTL 基色、纹理坐标、带 UV 的内嵌贴图和时序清单。无 UV 的投影贴图只记录省略编号。相机和骨架不写入。总内容上限 64 MiB。")
                        if job != nil {
                            ProgressView()
                            Button("取消准备") { job?.cancel() }
                        } else {
                            Button("准备并选择保存位置") { prepare(mesh) }
                        }
                    }
                }
                if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
            }.navigationTitle("OBJ 动画包")
                .toolbar { Button("完成") { dismiss() } }
                .fileExporter(isPresented:$exporting,document:archive,contentType:.zip,defaultFilename:"Animuse-OBJ.zip") { result in
                    if case .failure(let e) = result { issue = e.localizedDescription }
                    archive = nil
                }
                .onDisappear { job?.cancel() }
        }
    }
    private func prepare(_ mesh:MeshStage) {
        guard job == nil else { return }
        issue = ""
        let epoch = vm.documentEpoch, revision = vm.revision
        job = Task { @MainActor in
            defer { job = nil }
            let worker = Task.detached(priority:.userInitiated) { try MeshPackage.build(mesh) }
            do {
                let bytes = try await withTaskCancellationHandler(operation:{ try await worker.value },onCancel:{ worker.cancel() })
                try Task.checkCancellation()
                guard epoch == vm.documentEpoch, revision == vm.revision else {
                    issue = "工程已变化，请重新选择模型。"; return
                }
                archive = MeshArchive(bytes); exporting = true
            } catch is CancellationError {} catch { issue = error.localizedDescription }
        }
    }
}
