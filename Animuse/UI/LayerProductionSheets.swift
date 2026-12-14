import SwiftUI

extension LayerProduction.Color {
    var swatch: SwiftUI.Color {
        switch self {
        case .red: return .red; case .orange: return .orange; case .yellow: return .yellow
        case .green: return .green; case .cyan: return .cyan; case .blue: return .blue
        case .purple: return .purple; case .pink: return .pink; case .gray: return .gray
        }
    }
}

private func productionTags(_ text: String) -> [String] {
    text.split { [",", "，", ";", "；", "\n"].contains(String($0)) }
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
}

struct LayerProductionFinder: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let select: (UUID) -> Void
    @State private var text = ""
    @State private var tags = ""
    @State private var all = true
    @State private var color: LayerProduction.Color?
    @State private var kind: LayerKind?
    @State private var visibility = LayerMetadataEdit.Visibility.any
    @State private var limit = 80

    static let kinds: [LayerKind] = [.vector, .image, .group, .switchLayer, .text, .particle]

    private var results: Result<[Layer], Error> {
        Result { try LayerMetadataEdit.search(.init(text: text, tags: productionTags(tags), matchAll: all,
            color: color, kind: kind, visibility: visibility), in: vm.project) }
    }

    private func breadcrumb(for layer: Layer) -> String? {
        var names = [String]()
        var cursor = layer.parentID
        var seen = Set([layer.id])
        while let id = cursor, seen.insert(id).inserted, names.count < 24, let parent = vm.project.layer(id) {
            names.append(parent.name); cursor = parent.parentID
        }
        return names.isEmpty ? nil : names.reversed().joined(separator: " / ")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("组合条件") {
                    TextField("名称、标签或注释", text: $text).accessibilityIdentifier("production.find.text")
                    TextField("标签（逗号分隔）", text: $tags).accessibilityIdentifier("production.find.tags")
                    Picker("标签匹配", selection: $all) {
                        Text("全部标签").tag(true); Text("任一标签").tag(false)
                    }.pickerStyle(.segmented)
                    Picker("色标", selection: $color) {
                        Text("所有颜色").tag(nil as LayerProduction.Color?)
                        ForEach(LayerProduction.Color.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                    }
                    Picker("类型", selection: $kind) {
                        Text("所有类型").tag(nil as LayerKind?)
                        ForEach(Self.kinds, id: \.self) { Text($0.displayName).tag(Optional($0)) }
                    }
                    Picker("显隐", selection: $visibility) {
                        ForEach(LayerMetadataEdit.Visibility.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Section("搜索结果") {
                    switch results {
                    case .failure(let error):
                        Text(error.localizedDescription).foregroundStyle(.secondary)
                    case .success(let layers):
                        if layers.isEmpty { Text("没有符合条件的图层").foregroundStyle(.secondary) }
                        else { Text("找到 \(layers.count) 个图层").font(.caption).foregroundStyle(.secondary) }
                        ForEach(Array(layers.prefix(limit))) { layer in
                            Button {
                                select(layer.id)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Label(layer.name, systemImage: "circle.fill")
                                        .symbolRenderingMode(.monochrome)
                                        .foregroundStyle(layer.production?.color?.swatch ?? .primary)
                                    if let parent = breadcrumb(for: layer) {
                                        Text(parent).font(.caption2).lineLimit(1).foregroundStyle(.secondary)
                                    }
                                    if let metadata = layer.production, !metadata.tags.isEmpty {
                                        Text(metadata.tags.joined(separator: " · ")).lineLimit(2).foregroundStyle(.secondary)
                                    }
                                    if let note = layer.production?.note, !note.isEmpty {
                                        Text(note).lineLimit(2).foregroundStyle(.secondary)
                                    }
                                }
                            }.accessibilityIdentifier("production.result." + layer.name)
                        }
                        if layers.count > limit {
                            Button("显示更多") { limit += 80 }
                        }
                    }
                }
            }
            .navigationTitle("查找制作图层")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}

struct LayerProductionEditSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let ids: [UUID]
    let title: String
    let epoch: UUID
    let revision: Int
    @State private var tags: String
    @State private var note: String
    @State private var color: LayerProduction.Color?
    @State private var confirmedBatch = false
    @State private var clear = false
    @State private var error: String?

    init(ids: [UUID], title: String, initial: LayerProduction?, epoch: UUID, revision: Int) {
        self.ids = ids; self.title = title; self.epoch = epoch; self.revision = revision
        _tags = State(initialValue: initial?.tags.joined(separator: ", ") ?? "")
        _note = State(initialValue: initial?.note ?? "")
        _color = State(initialValue: initial?.color)
    }

    private var editable: Bool { Set(ids).isSubset(of: LayerMetadataEdit.localIDs(in: vm.project)) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("逗号分隔标签", text: $tags).accessibilityIdentifier("production.edit.tags")
                    Picker("色标", selection: $color) {
                        Text("无").tag(nil as LayerProduction.Color?)
                        ForEach(LayerProduction.Color.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                    }
                } header: { Text(title) } footer: { Text("色标仅在制作界面中显示，不改成片颜色。") }
                Section("制作注释（不会输出为字幕）") {
                    TextEditor(text: $note).frame(minHeight: 96).accessibilityIdentifier("production.edit.note")
                }
                if !editable { Text("这是引用图层。可检查本地快照，原注释需要在来源编辑。").foregroundStyle(.secondary) }
                if ids.count > 1 {
                    Toggle("替换所选图层的全部制作信息", isOn: $confirmedBatch)
                }
                if editable {
                    Button("清除制作信息", role: .destructive) { clear = true }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("制作标注")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        apply(.replace(ids: ids, tags: productionTags(tags), note: note, color: color))
                    }.disabled(!editable || (ids.count > 1 && !confirmedBatch))
                        .accessibilityIdentifier("production.edit.save")
                }
            }
            .confirmationDialog("清除所选图层的制作信息？", isPresented: $clear, titleVisibility: .visible) {
                Button("清除", role: .destructive) { apply(.clear(ids: ids)) }
            }
        }
    }

    private func apply(_ command: LayerMetadataEdit.Command) {
        do {
            try vm.editLayerProduction(command, epoch: epoch, revision: revision)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
