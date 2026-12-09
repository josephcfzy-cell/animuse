import SwiftUI

/// Multi-document switcher: every project under Documents/Projects, newest first.
struct DocumentSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var docs: [ProjectStore.DocSummary] = []
    @State private var cloud: [ProjectStore.DocSummary] = []
    @State private var showPack = false
    @State private var renameTarget: ProjectStore.DocSummary?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(docs) { d in
                        Button {
                            vm.openDocument(id: d.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: d.id == vm.docID ? "doc.text.fill" : "doc.text")
                                    .foregroundStyle(d.id == vm.docID ? Theme.accent : Theme.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.name).font(.subheadline).foregroundStyle(Theme.text).lineLimit(1)
                                    Text(d.modified, style: .date).font(.caption2).foregroundStyle(Theme.secondary)
                                        + Text("  ") + Text(d.modified, style: .time).font(.caption2).foregroundStyle(Theme.secondary)
                                }
                                Spacer()
                                if d.id == vm.docID { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { vm.deleteDocument(id: d.id); reload() } label: { Label("删除", systemImage: "trash") }
                            Button { vm.duplicateDocument(id: d.id); reload() } label: { Label("复制", systemImage: "plus.square.on.square") }.tint(Theme.blue)
                            Button { renameTarget = d } label: { Label("重命名", systemImage: "pencil") }.tint(Theme.accent)
                        }
                    }
                } header: {
                    Text("工程（Documents/Projects，自动保存）")
                }
                if vm.cloudAvailable {
                    Section {
                        ForEach(cloud) { d in
                            Button {
                                vm.downloadFromCloud(d.url)
                                dismiss()
                            } label: {
                                HStack {
                                    Image(systemName: "icloud").foregroundStyle(Theme.blue)
                                    Text(d.name).foregroundStyle(Theme.text)
                                    Spacer()
                                    Text(d.modified, style: .date).font(.caption2).foregroundStyle(Theme.secondary)
                                    Image(systemName: "arrow.down.circle").foregroundStyle(Theme.secondary)
                                }
                            }
                        }
                        Button { vm.uploadToCloud(); reload() } label: { Label("上传当前工程到 iCloud", systemImage: "icloud.and.arrow.up") }
                        Toggle("保存时自动同步到 iCloud", isOn: Binding(get: { vm.autoSyncCloud }, set: { vm.autoSyncCloud = $0 }))
                            .font(.caption)
                    } header: {
                        Text("iCloud Drive（需描述文件含 iCloud 权限）")
                    }
                }
                Section {
                    Button { showPack = true } label: { Label("导入工程包 (.animuse-pack)…", systemImage: "shippingbox") }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .navigationTitle("工程列表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        ForEach(SceneTemplates.all(), id: \.id) { t in
                            Button("模板：\(t.name)") { vm.newDocumentFromTemplate(t.id); dismiss() }
                        }
                        Divider()
                        Button("Blob 演示") { vm.newDocument("blob"); dismiss() }
                        Button("Robot") { vm.newDocument("robot"); dismiss() }
                        Button("Cat") { vm.newDocument("cat"); dismiss() }
                        Button("空白") { vm.newDocument("blank"); dismiss() }
                    } label: { Image(systemName: "plus") }
                }
            }
            .onAppear(perform: reload)
            .fileImporter(isPresented: $showPack, allowedContentTypes: [ProjectStore.packType, .zip], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first { vm.importPack(from: url); dismiss() }
            }
            .alert("重命名工程", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
                TextField("名称", text: $renameText)
                Button("确定") {
                    if let d = renameTarget {
                        if d.id == vm.docID { vm.renameCurrentDocument(renameText) } else { _ = try? ProjectStore.renameDoc(id: d.id, to: renameText) }
                    }
                    renameTarget = nil
                    reload()
                }
                Button("取消", role: .cancel) { renameTarget = nil }
            }
        }
        .preferredColorScheme(.dark)
    }

    @State private var renameText = ""

    private func reload() { docs = ProjectStore.listDocuments(); cloud = ProjectStore.listCloud() }
}
