import Foundation
import SwiftUI
import UniformTypeIdentifiers

private struct ActionExchangeFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, data.count <= PortableAction.maxBytes else {
            throw PortableAction.Problem.tooLarge
        }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

struct ExportPortableAction: View {
    @EnvironmentObject private var vm: AppModel
    let clip: ActionClip
    @State private var file: ActionExchangeFile?
    @State private var showing = false
    @State private var message = ""

    var body: some View {
        Button {
            do {
                file = try ActionExchangeFile(PortableAction.export(clip, from: vm.project))
                message = ""
                showing = true
            } catch { message = error.localizedDescription }
        } label: {
            Label("导出动作包…", systemImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier("actionpack.export")
        .fileExporter(isPresented: $showing, document: file, contentType: .json,
                      defaultFilename: "Animuse.action.json") { result in
            if case .failure(let error) = result { message = error.localizedDescription }
            file = nil
        }
        if !message.isEmpty { Text(message).foregroundStyle(Theme.red) }
    }
}

struct ImportPortableAction: View {
    // The in-document route never requests file access. All three routes
    // preview and install the same bounded, typed, motion-only packet.
    let localSourceID: UUID?
    let moho: Bool
    init(localSourceID: UUID? = nil) { self.localSourceID = localSourceID; moho = false }
    init(moho: Bool) { localSourceID = nil; self.moho = moho }
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var shelf: MohoActionShelf?
    @State private var selectedClip: UUID?
    @State private var acceptsApproximation = false
    @State private var showing = false
    @State private var scaleTranslation = true
    @State private var bytes: Data?
    @State private var draft: PortableAction.Draft?
    @State private var mappings = PortableAction.Mapping()
    @State private var slots: [PortableAction.Slot] = []
    @State private var drawingGroups: [PortableAction.DrawingGroup] = []
    @State private var previewDocID: String?
    @State private var previewEpoch: UUID?
    @State private var previewRevision: Int?
    @State private var reading: Task<Void, Never>?
    @State private var request = UUID()
    @State private var name = ""
    @State private var message = ""

    var body: some View {
        Form {
            Section {
                if let localSourceID {
                    Text("源动作 · " + (vm.project.actionList.first { $0.id == localSourceID }?.name ?? "不可用"))
                    Button("重新读取源动作") { readLocal(localSourceID) }
                        .accessibilityIdentifier("actionpack.reload")
                } else if moho {
                    mohoSource
                } else {
                    Button("选择动作包…") { showing = true }
                        .accessibilityIdentifier("actionpack.select")
                        .disabled(reading != nil)
                    if reading != nil { ProgressView("正在读取动作包…") }
                }
                Toggle("按骨骼长度缩放位移", isOn: $scaleTranslation)
                    .onChange(of: scaleTranslation) { _, _ in
                        if let bytes { prepare(bytes, resetName: false) }
                    }
            } footer: {
                Text("匹配同名同层级的骨骼、同类型图层及换图子层。旋转仍是相对静止姿势的角度；默认只缩放骨骼位移，不做自动人体重定向。包内没有画稿或音频。")
            }
            if !slots.isEmpty {
                Section {
                    DisclosureGroup("指定接收骨骼或图层（可选）") {
                        ForEach(slots) { slot in
                            Picker((slot.isBone ? "骨骼 · " : "图层 · ") + slot.path.joined(separator:" / "),
                                   selection:receiver(slot)) {
                                Text("按原层级和名称").tag(nil as UUID?)
                                ForEach(slot.choices,id:\.self) { id in
                                    Text((slot.names[id] ?? "—") + " · " + String(id.uuidString.prefix(5))).tag(Optional(id))
                                }
                            }.pickerStyle(.navigationLink)
                            .accessibilityIdentifier("actionpack.target." + slot.path.joined(separator:"."))
                        }
                    }
                    Button("还原自动匹配") {
                        mappings = PortableAction.Mapping()
                        if let bytes { prepare(bytes, resetName:false) }
                    }.accessibilityIdentifier("actionpack.automap")
                } footer: {
                    Text("允许名称不同；仅对应同类骨骼或图层。不能让两个源指向同一目标。每次重选都会更新预览，确认前不会写入工程。")
                }
            }
            ForEach(drawingGroups) { group in
                drawingSection(group)
            }
            if let draft {
                Section("预览 · \(String(format: "%.2f", draft.action.duration)) 秒") {
                    TextField("新动作名", text: $name).accessibilityIdentifier("actionpack.name")
                    ForEach(Array(draft.targets.enumerated()), id: \.offset) { item in
                        Text(item.element).font(.footnote)
                    }
                    if moho {
                        Toggle("接受线性近似，仅添加独立动作副本", isOn: $acceptsApproximation)
                            .accessibilityIdentifier("actionpack.acceptLinear")
                    }
                    Button("加入当前动作库") { install(draft) }
                        .disabled(moho && !acceptsApproximation)
                        .accessibilityIdentifier("actionpack.install")
                }
            }
            if !message.isEmpty { Text(message).font(.footnote).accessibilityIdentifier("actionpack.status") }
        }
        .navigationTitle(moho ? "提取 Moho 动作" : (localSourceID == nil ? "导入动作包" : "重定向动作"))
        .toolbar {
            if moho { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .onAppear {
            if let localSourceID, bytes == nil, message.isEmpty { readLocal(localSourceID) }
        }
        .fileImporter(isPresented: $showing, allowedContentTypes: moho ? [.data] : [.json]) { result in
            switch result {
            case let .success(url): readSelection(url)
            case let .failure(error): message = error.localizedDescription
            }
        }
        .onChange(of: vm.docID) { _, _ in clearSource() }
        .onChange(of: vm.documentEpoch) { _, _ in clearSource() }
        .onDisappear { if reading != nil { cancelRead() } }
    }

    @ViewBuilder private var mohoSource: some View {
        Button("选择 Moho 工程…") {
            clearSource()
            showing = true
        }.disabled(reading != nil).accessibilityIdentifier("actionpack.selectMoho")
        Text("仅在本机读取 .moho 或 .mohoproj。不会替换工程、载入素材或关联外部文件；不支持独立 .mohoaction / .asaction。")
            .font(.footnote)
        if reading != nil { ProgressView("正在检查源动作…") }
        if let shelf {
            Picker("普通动作", selection: Binding<UUID?>(get: { selectedClip }, set: { id in
                selectedClip = id
                select(id, from: shelf)
            })) {
                Text("请选择一个动作").tag(nil as UUID?)
                ForEach(shelf.entries) { entry in
                    Text(verbatim: entry.name).tag(Optional(entry.id))
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("actionpack.sourceMoho")
            if let entry = shelf.entries.first(where: { $0.id == selectedClip }) {
                Text("\(entry.bones) 根骨骼 · \(entry.layers) 个图层 · \(String(format: "%.2f", entry.duration)) 秒")
            }
            Text("仅提取骨骼、平面变换、透明度与按名称换图。连续键之间按线性近似，不带智能拨杆、主线引用或外部联动。")
                .font(.footnote)
            if shelf.skipped > 0 {
                Text("已排除 \(shelf.skipped) 个含不兼容通道、智能拨杆或名称冲突的源动作名。")
                    .font(.footnote).foregroundStyle(.orange)
            }
            if !shelf.notes.isEmpty {
                DisclosureGroup("整个源工程的读取提示") {
                    ForEach(shelf.notes, id: \.self) { note in Text(verbatim: note).font(.footnote) }
                }
            }
        }
    }

    private func clearPreview() {
        bytes = nil; draft = nil; name = ""; message = ""
        mappings = PortableAction.Mapping(); slots = []; drawingGroups = []
        acceptsApproximation = false
        previewDocID = nil; previewEpoch = nil; previewRevision = nil
    }

    private func clearSource() {
        cancelRead()
        shelf = nil; selectedClip = nil
        clearPreview()
    }

    private func select(_ id: UUID?, from source: MohoActionShelf) {
        clearPreview()
        guard let id else { return }
        do {
            guard shelf?.entries.contains(where: { $0.id == id }) == true else { throw MohoActionShelf.Problem.stale }
            let chosen = try source.pick(id)
            let data = try PortableAction.export(chosen.clip, from: chosen.project)
            bytes = data
            prepare(data, resetName: true)
        } catch { message = error.localizedDescription }
    }

    private func drawingSection(_ group:PortableAction.DrawingGroup) -> some View {
        Section {
            DisclosureGroup("指定换图画稿 · " + (vm.project.layer(group.parent)?.name ?? "—")) {
                ForEach(group.sources,id:\.self) { key in
                    if let label = PortableAction.drawingLabel(key) {
                        Picker(label.name + " · " + label.kind.displayName,
                               selection:drawing(group.slot.path,key)) {
                            Text("同名同类型").tag(nil as UUID?)
                            ForEach(group.choices[label.kind] ?? [],id:\.self) { id in
                                Text(vm.project.layer(id)?.name ?? "—").tag(Optional(id))
                            }
                        }
                        .pickerStyle(.navigationLink)
                        .accessibilityIdentifier("actionpack.drawing." + label.name)
                    }
                }
            }
        } footer: {
            Text("画稿可以异名、异序。只选当前换图层的直接子层，不能重复使用。片头保持的画稿也会一同映射。")
        }
    }

    private func drawing(_ path:[String], _ key:String) -> Binding<UUID?> {
        Binding(get:{ mappings.drawings[path]?[key] }, set:{ selected in
            var row = mappings.drawings[path] ?? [:]
            row[key] = selected
            mappings.drawings[path] = row.isEmpty ? nil : row
            if let bytes { prepare(bytes,resetName:false) }
        })
    }

    private func readLocal(_ id:UUID) {
        clearPreview()
        do {
            guard let source = vm.project.actionList.first(where:{ $0.id == id }) else {
                throw ActionInstanceError.missing
            }
            let data = try PortableAction.export(source,from:vm.project)
            bytes = data
            prepare(data,resetName:true)
            name = String(source.name.prefix(60)) + "·改编"
        } catch { message = error.localizedDescription }
    }

    private func cancelRead() {
        request = UUID()
        reading?.cancel()
        reading = nil
    }

    private enum Selection {
        case moho(MohoActionShelf)
        case packet(Data)
    }

    private func readSelection(_ url: URL) {
        clearSource()
        let token = request, target = vm.docID, epoch = vm.documentEpoch, isMoho = moho
        reading = Task { @MainActor in
            let worker = Task.detached(priority: .userInitiated) { () throws -> Selection in
                if isMoho { return .moho(try MohoActionShelf.load(url)) }
                return .packet(try Self.fileBytes(url))
            }
            defer { if request == token { reading = nil } }
            do {
                let data = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                guard request == token, !Task.isCancelled, target == vm.docID, epoch == vm.documentEpoch else { return }
                switch data {
                case .moho(let library): shelf = library
                case .packet(let packet):
                    bytes = packet
                    prepare(packet, resetName: true)
                }
            } catch {
                guard request == token, !Task.isCancelled, target == vm.docID, epoch == vm.documentEpoch else { return }
                message = error.localizedDescription
            }
        }
    }

    nonisolated private static func fileBytes(_ url: URL) throws -> Data {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw PortableAction.Problem.badFile }
        guard (info.fileSize ?? 0) <= PortableAction.maxBytes else { throw PortableAction.Problem.tooLarge }
        let stream = try FileHandle(forReadingFrom: url)
        defer { try? stream.close() }
        // Bounded even if a local file changes after the metadata read.
        var data = Data()
        while data.count <= PortableAction.maxBytes {
            try Task.checkCancellation()
            guard let more = try stream.read(upToCount: min(64 * 1024, PortableAction.maxBytes + 1 - data.count)),
                  !more.isEmpty else { break }
            data.append(more)
        }
        guard data.count <= PortableAction.maxBytes else { throw PortableAction.Problem.tooLarge }
        return data
    }

    private func receiver(_ slot:PortableAction.Slot) -> Binding<UUID?> {
        Binding(get: {
            slot.isBone ? mappings.bones[slot.path] : mappings.layers[slot.path]
        }, set: { selected in
            if slot.isBone { mappings.bones[slot.path] = selected }
            else {
                if mappings.layers[slot.path] != selected { mappings.drawings[slot.path] = nil }
                mappings.layers[slot.path] = selected
            }
            if let bytes { prepare(bytes,resetName:false) }
        })
    }

    private func prepare(_ data: Data, resetName: Bool) {
        draft = nil
        acceptsApproximation = false
        do {
            if resetName { slots = try PortableAction.slots(data,in:vm.project) }
            drawingGroups = PortableAction.drawingGroups(slots,mapping:mappings,in:vm.project)
            let staged = try PortableAction.prepare(data, in:vm.project, scaleTranslations:scaleTranslation, mapping:mappings)
            previewDocID = vm.docID
            previewEpoch = vm.documentEpoch
            previewRevision = vm.revision
            draft = staged
            if resetName || name.isEmpty { name = staged.action.name }
            message = ""
        } catch { message = error.localizedDescription }
    }

    private func install(_ stage: PortableAction.Draft) {
        do {
            guard vm.docID == previewDocID, vm.documentEpoch == previewEpoch, vm.revision == previewRevision,
                  draft?.action.id == stage.action.id,
                  !moho || (acceptsApproximation && selectedClip != nil) else { throw PortableAction.Problem.stale }
            try vm.installPortableAction(stage, name: name)
            clearSource()
            message = "已加入动作库。可应用动作引用、复制关键帧或让 AI 按名称添加引用。"
        } catch { message = error.localizedDescription }
    }
}

