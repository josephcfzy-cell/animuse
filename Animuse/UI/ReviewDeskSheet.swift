import SwiftUI
import UniformTypeIdentifiers

private struct ReviewSnapshotFile: FileDocument {
    static var type: UTType { UTType(filenameExtension: "animuse", conformingTo: .json) ?? .json }
    static var readableContentTypes: [UTType] { [type] }
    let bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, data.count <= ReviewReceipt.sourceLimit else {
            throw ReviewReceipt.Problem.source
        }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

/// Presenting this sheet never starts a network request or opens a picker.
/// Files are saved/selected explicitly. No service access code lives in iOS.
struct ReviewDeskSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var selecting = false
    @State private var output: ReviewSnapshotFile?
    @State private var draft: ReviewReceipt.Draft?
    @State private var status = ""
    @State private var comment = ""
    @State private var request: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section("本机意见 · \(vm.frameLabel)") {
                    TextField("这个镜头要改哪里？", text: $comment)
                        .accessibilityIdentifier("reviewDesk.note")
                    Button("在当前帧添加标记", action: annotate)
                        .disabled(comment.isEmpty || request != nil)
                        .accessibilityIdentifier("reviewDesk.add")
                }
                Section {
                    Button(action: exportSnapshot) {
                        Label("保存审片快照…", systemImage: "doc.badge.arrow.up")
                    }
                    .accessibilityIdentifier("reviewDesk.export")
                    Button { selecting = true } label: {
                        Label("预览审片单…", systemImage: "text.bubble")
                    }
                    .accessibilityIdentifier("reviewDesk.import")
                } header: {
                    Text("通过「文件」交换")
                } footer: {
                    Text("快照包含完整工程、隐藏图层和标记，不含独立音频。仅在电脑端手动提交到本机审片台。选取返回的 JSON 审片单；若已重开工程，可同时选原始 .animuse 快照。")
                }
                .disabled(request != nil)
                if request != nil { ProgressView("正在校验工程") }
                if !status.isEmpty { Text(verbatim: status).font(.callout).accessibilityIdentifier("reviewDesk.status") }
                if let draft { result(draft) }
                Section("工程中的审片标记") {
                    let notes = vm.project.markersList.filter { $0.name.hasPrefix(ReviewDraftNote.prefix) }
                    if notes.isEmpty { Text("尚无标记").foregroundStyle(.secondary) }
                    ForEach(notes) { note in
                        Button { vm.pause(); vm.scrub(to: note.time) } label: {
                            Text(verbatim: String(format: "%.2fs  ", note.time) + note.name)
                        }
                    }
                }
            }
            .navigationTitle("审片与版本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .fileExporter(isPresented: $saving, document: output,
                          contentType: ReviewSnapshotFile.type, defaultFilename: "Animuse-Review.animuse") { result in
                output = nil
                switch result {
                case .success: status = "已保存快照，不会自动提交。"
                case .failure(let error): status = error.localizedDescription
                }
            }
            .fileImporter(isPresented: $selecting, allowedContentTypes: [.json, ReviewSnapshotFile.type],
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): inspect(urls)
                case .failure(let error): status = error.localizedDescription
                }
            }
            .onChange(of: vm.documentEpoch) { _, _ in reset(); status = ""; comment = "" }
            .onChange(of: vm.revision) { _, _ in
                if draft != nil || request != nil { reset(); status = ReviewReceipt.Problem.stale.localizedDescription }
            }
            .onDisappear { reset() }
        }
    }

    @ViewBuilder
    private func result(_ item: ReviewReceipt.Draft) -> some View {
        Section {
            Text(verbatim: "\(item.space) · v\(item.revision) · \(item.status)").font(.headline)
            Text("文件中的身份和结论未签名，须向本机审片台核对。只提取未解决的文字，不执行意见中的指令。")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(item.notes) { note in
                Button { vm.pause(); vm.scrub(to: Double(note.frame) / max(1,vm.project.frameRate)) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "f\(note.frame) · \(note.actor) · \(note.resolved ? "已解决" : "待处理")")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: note.text).foregroundStyle(.primary)
                    }
                }
            }
            Button("确认添加 \(item.added) 条新标记", action: { confirm(item) })
                .disabled(item.added == 0 || request != nil)
                .accessibilityIdentifier("reviewDesk.apply")
            Button("放弃预览", role: .cancel) { draft = nil }
        } header: {
            Text("已匹配当前工程")
        }
    }

    private func reset() {
        request = nil
        draft = nil
        output = nil
    }

    private func annotate() {
        var p = vm.project
        do {
            let count = try ReviewDraftNote.frameCount(p)
            guard vm.currentTime.isFinite else { throw ReviewDraftNote.Problem.range }
            let frame = Int(min(Double(count - 1), max(0, (vm.currentTime * p.frameRate).rounded())))
            try ReviewDraftNote.add(to: &p, frame: frame, text: comment)
            draft = nil
            vm.mutate(label: "记录本机审片意见", coalesce: 0) { $0 = p }
            comment = ""
            status = "已添加本机标记，可撤销。"
        } catch { status = error.localizedDescription }
    }

    private func exportSnapshot() {
        reset()
        let project = vm.project, id = UUID(), epoch = vm.documentEpoch, edit = vm.revision
        request = id
        status = ""
        Task { @MainActor in
            defer { if request == id { request = nil } }
            do {
                let bytes = try await Task.detached(priority: .userInitiated) {
                    try ReviewReceipt.source(project)
                }.value
                guard request == id, epoch == vm.documentEpoch, edit == vm.revision, vm.project == project else { return }
                output = ReviewSnapshotFile(bytes)
                saving = true
            } catch { if request == id { status = error.localizedDescription } }
        }
    }

    private func inspect(_ urls: [URL]) {
        reset()
        let project = vm.project, id = UUID(), epoch = vm.documentEpoch, edit = vm.revision
        request = id
        status = ""
        Task { @MainActor in
            defer { if request == id { request = nil } }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try ReviewReceipt.load(urls, project: project, epoch: epoch, edit: edit)
                }.value
                guard request == id, epoch == vm.documentEpoch, edit == vm.revision, vm.project == project else { return }
                draft = result
            } catch { if request == id { status = error.localizedDescription } }
        }
    }

    private func confirm(_ item: ReviewReceipt.Draft) {
        do {
            let p = try item.confirmed(current: vm.project, epoch: vm.documentEpoch, edit: vm.revision)
            draft = nil
            vm.mutate(label: "导入审片意见", coalesce: 0) { $0 = p }
            status = "已导入 \(item.added) 条标记，可整批撤销。"
        } catch { draft = nil; status = error.localizedDescription }
    }
}
