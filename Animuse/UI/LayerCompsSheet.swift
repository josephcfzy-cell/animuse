import SwiftUI

/// A half-height sheet keeps the canvas visible while auditioning passes.
struct LayerCompsSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var issue = ""
    @State private var renameTarget: LayerComp?
    @State private var renameText = ""
    @State private var confirmation: LayerCompEdit?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if vm.project.canRestoreLayerComp { returnControls }
                List {
                    Section {
                        NavigationLink {
                            NewLayerCompView(selection: vm.selection.layerID)
                        } label: {
                            Label("新建图层组合", systemImage: "plus.circle")
                        }
                        .disabled(vm.project.layers.isEmpty || vm.project.layerCompList.count >= LayerComp.maxCount)
                        .accessibilityIdentifier("comps.new")
                    } footer: {
                        Text(vm.project.layers.isEmpty ? "先创建一个图层。" : "保存眼睛开关，或只保留指定图层。不会改写动画、切换帧或相机。导出面板可单独渲染已保存的组合。")
                    }
                    if !vm.project.layerCompList.isEmpty {
                        Section {
                            ForEach(vm.project.layerCompList) { comp in row(comp) }
                        } header: {
                            Text("轻点组合预览 · \(vm.project.layerCompList.count)/\(LayerComp.maxCount)")
                        } footer: {
                            Text("组合按图层标识匹配。新增层保持当前显隐，已删除层不再参与。要让组合包含新增层，请用当前显隐更新。")
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("图层组合")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("comps.done")
                }
            }
            .alert("重命名组合", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } }),
                   presenting: renameTarget) { item in
                TextField("名称", text: $renameText)
                Button("确定") { perform(.rename(item.id, renameText)) }
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog("确认操作", isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
                                titleVisibility: .visible, presenting: confirmation) { edit in
                Button(edit.label, role: .destructive) { perform(edit) }
                Button("取消", role: .cancel) {}
            } message: { edit in Text(detail(edit)) }
            .alert("未更改图层组合", isPresented: Binding(get: { !issue.isEmpty }, set: { if !$0 { issue = "" } })) {
                Button("好", role: .cancel) {}
            } message: { Text(issue) }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .onChange(of: vm.documentEpoch) { _, _ in dismiss() }
    }

    private var returnControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button { perform(.restore) } label: {
                    Label("还原显隐", systemImage: "arrow.uturn.backward")
                }
                .accessibilityIdentifier("comps.restore")
                Spacer()
                Button("保留当前显隐") { confirmation = .commit }.accessibilityIdentifier("comps.commit")
            }
            .font(.subheadline.weight(.semibold))
            Text("还原会回到首次预览前。预览中的眼睛改动也会一并还原；要作为正式修改，请选保留。")
                .font(.caption).foregroundStyle(Theme.secondary)
        }
        .padding(12).animuseGlass(cornerRadius: 18)
        .padding(.horizontal).padding(.vertical, 5)
    }

    private func row(_ item: LayerComp) -> some View {
        // Only count the flags; do not retain each full vector/image layer
        // in each row while the half-height sheet is open during playback.
        var matched = 0, count = 0, differences = 0
        for layer in vm.project.layers {
            guard let flag = item.visibility[layer.id] else { continue }
            matched += 1
            if flag { count += 1 }
            if flag != layer.visible { differences += 1 }
        }
        let same = matched > 0 && differences == 0
        let missing = item.visibility.count - matched
        let added = vm.project.layers.count - matched
        return HStack(spacing: 12) {
            Button { perform(.apply(item.id)) } label: {
                HStack(spacing: 10) {
                    Image(systemName: same ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(same ? Theme.green : Theme.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).lineLimit(2).foregroundStyle(Theme.text)
                        Text("开启 \(count)/\(matched) 层" + (same ? " · 与当前相符" : ""))
                            .font(.caption).foregroundStyle(Theme.secondary)
                        if missing > 0 || added > 0 {
                            Text("缺少 \(missing) 层 · 新增 \(added) 层").font(.caption).foregroundStyle(Theme.accent)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(matched == 0)
            .accessibilityIdentifier("comps.apply." + item.name)
            Menu {
                Button("用当前显隐更新") { confirmation = .update(item.id) }
                Button("重命名") { renameText = item.name; renameTarget = item }
                Button("删除组合", role: .destructive) { confirmation = .remove(item.id) }
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 40, height: 40)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.name + " 的更多操作")
            .accessibilityIdentifier("comps.more." + item.name)
        }
    }

    private func detail(_ edit: LayerCompEdit) -> String {
        switch edit {
        case .remove(let id):
            return "删除「" + title(id) + "」的预设，不删除图层，不改变当前画面。"
        case .update(let id):
            return "将「" + title(id) + "」的记录替换为所有现有图层的眼睛状态。"
        case .commit:
            return "将当前眼睛状态作为正式编辑，包括对引用层的本地显隐覆盖。之后可在编辑器撤销。"
        default: return edit.label
        }
    }

    private func title(_ id: UUID) -> String {
        vm.project.layerCompList.first { $0.id == id }?.name ?? "组合"
    }

    private func perform(_ edit: LayerCompEdit) {
        do { try vm.editLayerComp(edit) } catch { issue = error.localizedDescription }
    }
}

private struct NewLayerCompView: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var isolate = false
    @State private var chosen = Set<UUID>()
    @State private var issue = ""
    let selection: UUID?

    var body: some View {
        Form {
            Section {
                TextField("组合名称", text: $title).accessibilityIdentifier("comps.name")
                Picker("记录方式", selection: $isolate) {
                    Text("当前显隐").tag(false)
                    Text("仅指定图层").tag(true)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(isolate ? "所选项及上级会打开，组内原来隐藏的子层仍隐藏。蒙版仍工作，切换层和动画透明度仍生效。" : "记录每层的眼睛开关，不是这一帧的实际透明度。保存不会立即切换画面。")
            }
            if isolate {
                Section("已选 \(chosen.count) 项") {
                    ForEach(vm.project.sortedLayers) { layer in
                        Button {
                            if !chosen.insert(layer.id).inserted { chosen.remove(layer.id) }
                        } label: {
                            HStack {
                                Image(systemName: chosen.contains(layer.id) ? "checkmark.circle.fill" : "circle")
                                Text(layer.name).foregroundStyle(Theme.text)
                                if layer.isContainer { Image(systemName: "folder").foregroundStyle(Theme.secondary) }
                                Spacer()
                            }
                            .padding(.leading, CGFloat(min(8, vm.project.depth(of: layer))) * 10)
                        }
                        .accessibilityIdentifier("comps.choose." + layer.id.uuidString)
                    }
                }
            }
        }
        .navigationTitle("新建组合")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    do {
                        try vm.editLayerComp(.capture(title, isolate ? Array(chosen) : []))
                        dismiss()
                    } catch { issue = error.localizedDescription }
                }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (isolate && chosen.isEmpty))
                .accessibilityIdentifier("comps.save")
            }
        }
        .onAppear { if let selection, vm.project.layer(selection) != nil { chosen.insert(selection) } }
        .alert("无法创建组合", isPresented: Binding(get: { !issue.isEmpty }, set: { if !$0 { issue = "" } })) {
            Button("好", role: .cancel) {}
        } message: { Text(issue) }
    }
}

struct LayerCompExportPicker: View {
    @EnvironmentObject private var vm: AppModel
    @Binding var selected: UUID?
    @Binding var split: Bool
    let sequence: Bool

    var body: some View {
        if sequence {
            Toggle("全部组合分目录输出", isOn: $split)
                .font(.subheadline).accessibilityIdentifier("export.splitComps")
        }
        if split && sequence {
            Label2(text: "每个组合独立渲染透明图像序列，按名称分目录打包。无音轨，ZIP 总大小须小于 4 GiB。未纳入组合的新增层沿用当前显隐。")
        } else {
            passSelection
        }
    }

    @ViewBuilder private var passSelection: some View {
        Picker("图层组合", selection: $selected) {
            Text("当前显隐").tag(UUID?.none)
            ForEach(vm.project.layerCompList) { item in
                Text(item.name).tag(Optional(item.id))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("export.comp")
        if let selected, let item = vm.project.layerCompList.first(where: { $0.id == selected }) {
            let added = vm.project.layers.filter { item.visibility[$0.id] == nil }.count
            Label2(text: "只在输出副本应用组合，不改变工作台。音轨按原设置。" + (added > 0 ? " 新增 \(added) 层沿用当前显隐。" : ""))
        }
    }
}
