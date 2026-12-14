import SwiftUI

/// Multi-document switcher: every project under Documents/Projects, newest first.
struct DocumentSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsWindows
    @State private var docs: [ProjectStore.DocSummary] = []
    @State private var cloud: [ProjectStore.DocSummary] = []
    @State private var showPack = false
    @State private var showMoho = false
    @State private var showPortableMedia = false
    @State private var showReviewDesk = false
    @State private var renameTarget: ProjectStore.DocSummary?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        SceneReferencesView().environmentObject(vm)
                    } label: {
                        HStack {
                            Label("工程引用", systemImage: "link")
                            Spacer()
                            Text("\(vm.project.linkedSceneList.count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .accessibilityIdentifier("references.manage")
                    Button { showPortableMedia = true } label: {
                        Label("媒体管理 · 重连外部媒体", systemImage: "externaldrive.badge.checkmark")
                    }
                    .accessibilityIdentifier("media.manage")
                    Button { showReviewDesk = true } label: {
                        Label("审片与版本", systemImage: "person.2.badge.gearshape")
                    }
                    .accessibilityIdentifier("reviewDesk.open")
                } footer: {
                    Text("从另一个本机工程复用角色或布景，源工程不会被改写。")
                }
                Section {
                    NavigationLink {
                        LuaWorkbench().environmentObject(vm)
                    } label: {
                        Label("Lua 脚本工作台", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .accessibilityIdentifier("lua.workbench")
                } footer: {
                    Text("编写或打开本地脚本，先预演，再决定是否写入当前工程。")
                }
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
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            if supportsWindows {
                                Button {
                                    if d.id == vm.docID && !vm.flushDocumentIfNeeded() { return }
                                    openWindow(value: DocWindow(id:d.id))
                                } label: { Label("在窗口中打开",systemImage:"macwindow.badge.plus") }
                                .accessibilityIdentifier("documents.newWindow")
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { vm.deleteDocument(id: d.id); reload() } label: { Label("删除", systemImage: "trash") }
                            Button { vm.duplicateDocument(id: d.id); reload() } label: { Label("复制", systemImage: "plus.square.on.square") }.tint(Theme.blue)
                            Button {
                                renameText = d.name
                                renameTarget = d
                            } label: { Label("重命名", systemImage: "pencil") }.tint(Theme.accent)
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
                        Button { vm.uploadToCloud(); docs = ProjectStore.listDocuments() } label: { Label("上传当前工程到 iCloud", systemImage: "icloud.and.arrow.up") }
                        Toggle("保存时自动同步到 iCloud", isOn: Binding(get: { vm.autoSyncCloud }, set: { vm.autoSyncCloud = $0 }))
                            .font(.caption)
                    } header: {
                        Text("iCloud Drive（需描述文件含 iCloud 权限）")
                    }
                }
                Section {
                    NavigationLink {
                        GLBExportSheet().environmentObject(vm)
                    } label: {
                        Label("导出 GLB 骨架与贴图动画", systemImage: "cube.transparent")
                    }
                    .accessibilityIdentifier("glb.open")
                    Button { showMoho = true } label: {
                        Label("Moho 工程交换", systemImage: "arrow.left.arrow.right.square")
                    }
                    .accessibilityIdentifier("moho.exchange.open")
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
            .sheet(isPresented: $showPortableMedia) { PortableMediaSheet().environmentObject(vm) }
            .sheet(isPresented: $showReviewDesk) { ReviewDeskSheet().environmentObject(vm) }
            .onChange(of: vm.cloudAvailable) { _, available in
                cloud = available ? ProjectStore.listCloud() : []
            }
            .refreshable { await MainActor.run { reload() } }
            .safeAreaInset(edge: .bottom) {
                if let toast = vm.toast {
                    ToastView(text: toast, error: vm.toastIsError).padding()
                }
            }
            .sheet(isPresented: $showMoho, onDismiss: reload) {
                MohoExchangeSheet().environmentObject(vm)
            }
            .fileImporter(isPresented: $showPack, allowedContentTypes: [ProjectStore.packType, .zip], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first { vm.importPack(from: url); dismiss() }
            }
            .alert("重命名工程", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
                TextField("名称", text: $renameText)
                Button("确定") {
                    if let d = renameTarget, renameText != d.name {
                        if d.id == vm.docID {
                            vm.renameCurrentDocument(renameText)
                        } else {
                            do {
                                _ = try ProjectStore.renameDoc(id: d.id, to: renameText)
                            } catch {
                                vm.showToast("重命名失败：\(error.localizedDescription)", error: true)
                            }
                        }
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
