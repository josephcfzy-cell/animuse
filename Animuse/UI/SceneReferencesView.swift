import SwiftUI

/// References are never attached by merely previewing a source. The full
/// snapshot is committed in one undo step only after explicit confirmation.
struct SceneReferencesView: View {
    @EnvironmentObject private var vm: AppModel
    @State private var docs: [DocumentLibrary.DocSummary] = []
    @State private var automatic = Set<UUID>()
    @State private var preview: ReferenceShelf.Preview?
    @State private var root: UUID?
    @State private var request: ReferenceShelf.Request?
    @State private var worker: Task<Void, Never>?
    @State private var problem: String?
    @State private var pendingAuto: LinkedScene?
    @State private var placing: LinkedScene?
    @State private var rigTrackEditor: LinkedScene?
    @State private var rigLayerEditor: LinkedScene?
    @State private var rigStepEditor: LinkedScene?
    @State private var rigPointEditor: LinkedScene?
    @State private var shots: LinkedScene?
    @State private var editingLight = false
    @State private var pendingLocal: LocalChange?

    @State private var pendingRigTake: RigTakeChange?

    private struct RigTakeChange {
        let from:UUID
        let to:UUID
        let donor:String
        let recipient:String
        let before:Int
        let after:Int
        let epoch:UUID
        let revision:Int
    }

    private var candidates: [DocumentLibrary.DocSummary] { docs.filter { $0.id != vm.docID } }

    @ViewBuilder private var referenceList: some View {
        List {
            liveRigReferences
            liveReferences
            addSource
            LiveDraftOfferView()
            if let preview { sourceSelection(preview) }
            Button { editingLight = true } label: {
                Label("为本镜画稿打照明键", systemImage:"light.max")
            }
            .disabled(worker != nil)
            .accessibilityIdentifier("references.light")
            if worker != nil {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("正在检查本机工程…")
                    Spacer()
                    Button("取消") { stop() }.buttonStyle(.borderless)
                }
            }
            if vm.project.fileLinkedSceneList.count > 1 {
                Button { request = .refreshAll } label: {
                    Label("刷新全部引用", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(worker != nil)
                .accessibilityIdentifier("references.refreshAll")
            }
            if vm.project.fileLinkedSceneList.count > 1, vm.project.fileLinkedSceneList.contains(where: { !$0.dependencyList.isEmpty }) {
                Button("逐级刷新所有引用") { request = .refreshDependencies(vm.project.fileLinkedSceneList) }
                    .disabled(worker != nil).accessibilityIdentifier("references.deep.all")
            }
            ForEach(vm.project.fileLinkedSceneList) { link in
                instance(link).disabled(worker != nil)
            }
            Section("保留哪些本地编辑？") {
                Text("引用组的位置、缩放和动画始终保留。普通刷新还保留子层和骨骼上改过的独立动画轨、名称、显隐、效果、景深距离及关节参数。原画、贴图、蒙皮、层级和骨架组以来源为准；若要完全独立编辑，请先解除关联。")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("缺少源文件仍能播放最近的本地快照。从工程包导入后，自动刷新默认关闭。源工程更名后，可从「更多」关联同一个工程的副本。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var referenceEditors: some View {
        referenceList
        .navigationTitle("工程引用")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .onAppear { reload() }
        .sheet(item:$placing) { link in ReferencePlacementSheet(link:link).environmentObject(vm) }
        .sheet(item:$rigTrackEditor) { link in LiveRigTracksSheet(wrapper:link.groupID).environmentObject(vm) }
        .sheet(item:$rigLayerEditor) { link in LiveRigTracksSheet(wrapper:link.groupID,layerTracks:true).environmentObject(vm) }
        .sheet(item:$rigStepEditor) { link in LiveRigDiscreteSheet(wrapper:link.groupID).environmentObject(vm) }
        .sheet(item:$rigPointEditor) { link in LiveRigPointSheet(wrapper:link.groupID).environmentObject(vm) }
        .sheet(item:$shots) { link in PlateEditingSheet(link:link).environmentObject(vm) }
        .sheet(isPresented:$editingLight) { PlateEditingSheet(link:nil).environmentObject(vm) }
        .onDisappear { stop() }
        .refreshable { await MainActor.run { reload() } }
        .onChange(of: vm.docID) { _, _ in stop(); preview = nil; request = nil; pendingAuto = nil; pendingLocal = nil; pendingRigTake = nil; reload() }
    }

    var body: some View {
        referenceEditors
        .confirmationDialog("确认操作", isPresented: Binding(get: { request != nil }, set: { if !$0 { request = nil } }),
                            titleVisibility: .visible, presenting: request) { item in
            Button(item.label) { run(item) }
            Button("取消", role: .cancel) {}
        } message: { item in
            Text(explanation(item))
            if vm.project.fileLinkedSceneList.contains(where: { !$0.plateList.isEmpty }) {
                Text("刷新会一并更新关联的本镜画稿；本地改过的画稿逐层保留。解除工程引用时，这些画面仍保留，但以后不再跟随更新。")
            }
        }
        .alert("打开工程时自动刷新？", isPresented: Binding(get: { pendingAuto != nil }, set: { if !$0 { pendingAuto = nil } }),
               presenting: pendingAuto) { link in
            Button("启用") {
                vm.setReferenceAuto(link, enabled: true)
                reload()
            }
            Button("取消", role: .cancel) {}
        } message: { link in
            Text("仅在此设备打开本工程时读取「" + sourceName(link) + "」的已保存画面，保留本地轨道覆盖。将按工程现有的自动保存与 iCloud 设置处理。")
        }
        .alert("引用未更改", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("好") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    /// A whole-character live reference has one independent placement wrapper.
    /// Only deliberately chosen instance tracks are editable on a copy.
    @ViewBuilder private var liveRigReferences: some View {
        let sources = vm.project.layers.filter { vm.project.mayReferenceRig($0) }
        let links = vm.project.liveRigReferences
        Section {
            Menu {
                ForEach(sources) { layer in
                    Button(layer.name) { localEdit(.createRig(layer.id)) }
                }
            } label: {
                Label("从骨架组新建实时角色引用",systemImage:"figure.stand")
            }
            .disabled(sources.isEmpty || links.count >= LinkedScene.liveRigLimit ||
                      vm.project.linkedSceneList.count >= LinkedScene.linkedSceneLimit)
            .accessibilityIdentifier("references.liveRig.add")
            ForEach(links) { link in
                liveRigRow(link, links:links)
            }
        } header: { Text("本工程 · 实时角色引用") } footer: {
            Text("角色实例 \(links.count)/\(LinkedScene.liveRigLimit)，全部工程及角色引用 \(vm.project.linkedSceneList.count)/\(LinkedScene.linkedSceneLimit)。本工程骨架组或已载入的单角色工程引用均可单独表演。未覆盖的轨道跟随来源；跨工程以已载入的保存版本为准，不会自动授权读取文件。")
        }
        .disabled(worker != nil)
        .confirmationDialog("替换接收实例的私有表演？",
                            isPresented:Binding(get:{ pendingRigTake != nil },set:{ if !$0 { pendingRigTake = nil } }),
                            titleVisibility:.visible,presenting:pendingRigTake) { change in
            Button("复制并替换私有轨",role:.destructive) {
                do {
                    try vm.transferRigTake(from:change.from,to:change.to,epoch:change.epoch,revision:change.revision)
                    vm.showToast("已复制实例表演")
                } catch { problem = error.localizedDescription }
            }
            Button("取消",role:.cancel) {}
        } message: { change in
            Text("「\(change.recipient)」的 \(change.before) 条私有轨将替换为「\(change.donor)」的 \(change.after) 条。摆放、原稿和供体不变；未复制的轴恢复跟随。可撤销。")
        }
    }

    @ViewBuilder private func liveRigRow(_ link:LinkedScene, links:[LinkedScene]) -> some View {
        let groupName = vm.project.layer(link.groupID)?.name ?? "角色引用"
        let scalarCount = link.rigBoneChannelList.count + link.rigLayerChannelList.count
        let stepCount = link.rigVisibilityChannelList.count + link.rigDrawingChannelList.count
        let localTrackCount = scalarCount + stepCount + link.rigPointOverrideList.count
        DisclosureGroup(groupName + " ← " + (link.sourceLayerName ?? "角色来源")) {
            Text("\(link.layers.count) 层 · \(link.bones.count) 骨 · \(localTrackCount) 条本地轨")
                .font(.caption).foregroundStyle(.secondary)
            Button("选中角色来源") { vm.selectLayer(link.sourceLayerID) }
            Button("选中角色引用位置") { vm.selectLayer(link.groupID) }
            Button("为角色位置、旋转、缩放打键") { placing = link }
            Button("编辑实例骨骼轨") { rigTrackEditor = link }
                .accessibilityIdentifier("references.liveRig.tracks")
            Button("编辑实例图层轨") { rigLayerEditor = link }
                .accessibilityIdentifier("references.liveRig.layerTracks")
            Button("编辑实例显隐与换画") { rigStepEditor = link }
                .accessibilityIdentifier("references.liveRig.stepTracks")
            Button("编辑实例锚点与控制柄") { rigPointEditor = link }
                .accessibilityIdentifier("references.liveRig.pointOffsets")
            let recipients = links.filter { LinkedScenes.mayTransferRigTake(link,to:$0) }
            if !recipients.isEmpty {
                Menu("复制私有表演到另一实例") {
                    ForEach(recipients) { target in
                        let name = vm.project.layer(target.groupID)?.name ?? "同源实例"
                        let index = links.firstIndex(where:{ $0.id == target.id }) ?? 0
                        let label = name + " · 实例 \(index+1)"
                        Button(label) {
                            pendingRigTake = .init(from:link.groupID,to:target.groupID,donor:groupName,recipient:label,
                                                   before:LinkedScenes.privateTakeCount(target),
                                                   after:LinkedScenes.privateTakeCount(link),
                                                   epoch:vm.documentEpoch,revision:vm.revision)
                        }
                    }
                }
                .accessibilityIdentifier("references.liveRig.copyTake")
            }
            Button("解除角色引用，保留画面和动画") { askLocal(.releaseRig(link.groupID)) }
        }
        .accessibilityIdentifier("references.liveRig." + link.groupID.uuidString)
    }

    /// Current-project instances are distinct from file-backed snapshots.
    /// Keep all controls in this drawer; the canvas needs no new mode.
    @ViewBuilder private var liveReferences: some View {
        let layers = vm.project.layers
        let candidates = layers.filter { vm.project.mayReferenceLayer($0) }
        let links = vm.project.localLayerReferences
        Section {
            Menu {
                ForEach(candidates) { layer in
                    Button(layer.name) { localEdit(.create(layer.id)) }
                }
            } label: {
                Label("从图层新建实时引用",systemImage:"square.on.square")
            }
            .disabled(candidates.isEmpty || links.count >= LocalLayerReference.limit)
            .accessibilityIdentifier("references.live.add")
            ForEach(layers.filter { links[$0.id] != nil }) { row in
                if let link = links[row.id], let source = vm.project.layer(link.source) {
                    DisclosureGroup(row.name + " ← " + source.name) {
                        Text(link.local.isEmpty ? "全部通道跟随来源" :
                             "本地覆盖：" + link.local.map(\.title).joined(separator:"、"))
                            .font(.caption).foregroundStyle(.secondary)
                        Button("选中来源") { vm.selectLayer(source.id) }
                        Button("选中引用") { vm.selectLayer(row.id) }
                        if !link.local.isEmpty {
                            Menu("从来源恢复…") {
                                ForEach(link.local,id:\.self) { channel in
                                    Button(channel.title) { askLocal(.restore(row.id,channel)) }
                                }
                                Button("全部通道",role:.destructive) { askLocal(.restore(row.id,nil)) }
                            }
                        }
                        Button("解除引用，保留画面") { askLocal(.release(row.id)) }
                    }
                    .accessibilityIdentifier("references.live." + row.id.uuidString)
                }
            }
        } header: { Text("本工程 · 实时图层引用") } footer: {
            Text("普通矢量、图片和文字层可引用。画稿与逐点变形一起跟随；编辑引用的某个通道后，只有该通道独立。名称、显隐、遮罩和层序各自独立。删除来源或转成不支持的类型时保留图层数据，解除失效引用。")
        }
        .disabled(worker != nil)
        .confirmationDialog("确认修改图层引用？",
                            isPresented:Binding(get:{ pendingLocal != nil },set:{ if !$0 { pendingLocal = nil } }),
                            titleVisibility:.visible,presenting:pendingLocal) { change in
            Button(change.request.label,role:.destructive) {
                localEdit(change.request,change:change)
            }
            Button("取消",role:.cancel) {}
        } message: { change in
            Text(change.explanation)
        }
    }

    private struct LocalChange {
        let request: AppModel.LocalReferenceEdit
        let epoch: UUID
        let revision: Int
        var explanation: String {
            if case .releaseRig = request {
                return "保留当前放置、骨架和动画。已引用的动作成为普通本地动作，之后不再跟随来源。此操作可撤销。"
            }
            if case .release = request { return "保留图层数据和关键帧，不再跟随来源。不会烘焙动作实例或智能骨骼驱动。此操作可撤销。" }
            return "用来源的当前数据替换所选本地覆盖，重新跟随来源。此操作可撤销。"
        }
    }

    private func askLocal(_ request: AppModel.LocalReferenceEdit) {
        pendingLocal = LocalChange(request:request,epoch:vm.documentEpoch,revision:vm.revision)
    }

    private func localEdit(_ request: AppModel.LocalReferenceEdit, change: LocalChange? = nil) {
        do {
            try vm.editLocalReference(request,epoch:change?.epoch ?? vm.documentEpoch,
                                      revision:change?.revision ?? vm.revision)
            vm.showToast(request.label)
        } catch { problem = error.localizedDescription }
    }

    private var addSource: some View {
        Section {
            Menu {
                ForEach(candidates) { entry in
                    Button(entry.name) { inspect(entry) }
                }
            } label: {
                Label("选择本机来源工程", systemImage: "plus.rectangle.on.folder")
            }
            .accessibilityIdentifier("references.source")
            .disabled(candidates.isEmpty || worker != nil)
            if candidates.isEmpty {
                Text("跨工程引用需要另一个本机工程。").foregroundStyle(.secondary).font(.footnote)
            }
        } header: { Text(vm.documentName) } footer: {
            Text("导入画面、关联骨骼和贴图。当前工程的相机、片长、帧率、声音和标记不变。支持嵌套引用，加入时只读取直接来源里保存的快照。逐级读取其他来源需要单独确认。")
        }
    }

    private func sourceSelection(_ value: ReferenceShelf.Preview) -> some View {
        Section {
            Picker("引用范围", selection: $root) {
                Text("完整画面（\(value.count) 层）").tag(UUID?.none)
                ForEach(value.roots) { option in
                    Text(option.title).tag(Optional(option.id))
                }
            }
            .accessibilityIdentifier("references.scope")
            if value.nestedCount > 0 {
                Text("来源含 \(value.nestedCount) 个引用组；选定的范围会保留其内部层级与动画。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("加入当前工程") { request = .attach(value.id, root) }
                .accessibilityIdentifier("references.add")
            Button("取消选择", role: .cancel) { preview = nil; root = nil }
        } header: { Text("来源：" + value.name) }
        .disabled(worker != nil)
    }

    private func sourceName(_ link: LinkedScene) -> String {
        docs.first { $0.id == link.sourceID }?.name ?? link.sourceName
    }

    private func instance(_ link: LinkedScene) -> some View {
        let source = docs.first { $0.id == link.sourceID && $0.id != vm.docID }
        let group = vm.project.layer(link.groupID)
        return Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(sourceName(link) + " / " + (link.sourceLayerName ?? "完整画面"))
                    .font(.headline).lineLimit(2)
                Text("\(link.layers.count) 个图层 · \(link.bones.count) 根骨骼").font(.caption).foregroundStyle(.secondary)
                if let item = source, group != nil {
                    if item.modified != link.sourceModified {
                        Label("来源有更新，当前显示已存快照", systemImage: "arrow.clockwise").font(.caption).foregroundStyle(Theme.accent)
                    } else {
                        Label("直接来源未变", systemImage: "checkmark.circle").font(.caption).foregroundStyle(Theme.green)
                    }
                } else {
                    Text(group == nil ? "本地引用组已移除，可解除关联。" : "找不到来源，已保留本地画面。")
                        .font(.caption).foregroundStyle(Theme.accent)
                }
            }
            if link.savedRigRoot(in:vm.project) != nil {
                Button("从已载入的骨架创建本镜表演") { localEdit(.createRig(link.groupID)) }
                    .disabled(vm.project.liveRigReferences.count >= LinkedScene.liveRigLimit ||
                              vm.project.linkedSceneList.count >= 32)
                    .accessibilityIdentifier("references.savedRig." + link.id.uuidString)
                Text("可在图层中隐藏这个素材组，不影响新建的表演。刷新后，未单独编辑的骨骼、换画与图层跟随已保存版本。")
                    .font(.caption).foregroundStyle(.secondary)
                if link.hasShotPerformances(in:vm.project) {
                    Text("要解除来源，请先在上方解除依赖它的实时角色引用，保留各自表演。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button("跨镜布景灯光 · \(link.plateList.count) 组") { shots = link }
                .accessibilityIdentifier("references.plates." + link.id.uuidString)
            Button("为引用组打位置键") { placing = link }
                .disabled(group == nil).accessibilityIdentifier("references.place." + link.id.uuidString)
            Button("刷新来源") { request = .refresh(link.id, reset: false) }
                .disabled(source == nil || group == nil).accessibilityIdentifier("references.refresh." + link.id.uuidString)
            if !link.dependencyList.isEmpty {
                DisclosureGroup("嵌套来源 · \(link.dependencyList.count) 个引用，最多 \(link.dependencyDepth) 层") {
                    ForEach(link.dependencyList) { child in
                        let file = docs.first { $0.id == child.sourceID && $0.id != vm.docID }
                        VStack(alignment:.leading,spacing:2) {
                            Text((file?.name ?? child.sourceName) + " / " + (child.scopeName ?? "完整画面"))
                            Text(file == nil ? "来源缺失，仍能播放快照" :
                                 (file?.modified == child.modified ? "已保存版本一致" : "有新版本"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.leading, CGFloat(min(7,max(0,child.depth - 1))) * 10)
                    }
                }
                Button("逐级刷新已列来源") { request = .refreshDependencies([link]) }
                    .disabled(source == nil || group == nil)
                    .accessibilityIdentifier("references.deep." + link.id.uuidString)
                Text("逐级刷新会从最内层合并本地覆盖，不改写任何来源。直接刷新和自动刷新只读取第一层已保存的工程。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("打开此工程时自动刷新", isOn: Binding(get: { automatic.contains(link.id) }, set: { on in
                if on { pendingAuto = link }
                else { vm.setReferenceAuto(link, enabled: false); reload() }
            }))
            .disabled((source == nil || group == nil) && !automatic.contains(link.id))
            SavedReferenceToggle(link:link,available:source != nil && group != nil)
            LiveDraftReferenceButton(link:link).disabled(group == nil)
            Menu("更多") {
                if group != nil {
                    Button("选中本地引用组") {
                        vm.selectLayer(link.groupID)
                        vm.showToast("已选中引用组，可在「属性」中调整")
                    }
                    Menu("重新关联同一工程的副本") {
                        ForEach(candidates.filter { $0.id != link.sourceID }) { item in
                            Button(item.name) { request = .relink(link.id, item.id) }
                        }
                    }.disabled(!candidates.contains { $0.id != link.sourceID })
                }
                Button("重置子层和骨骼的本地覆盖", role: .destructive) { request = .refresh(link.id, reset: true) }
                    .disabled(source == nil || group == nil)
                Button("解除关联，保留当前画面") { request = .unlink(link.id) }
                    .disabled(link.hasShotPerformances(in:vm.project))
            }
        } header: {
            Text(group?.name ?? "引用组已移除")
        }
    }

    private func explanation(_ item: ReferenceShelf.Request) -> String {
        let detail: String
        switch item {
        case .unlink: return "解除后画面与已复制的骨架留在本工程，不再读取来源。此操作可以撤销。"
        case .attach(let id, _):
            let name = docs.first { $0.id == id }?.name ?? "本机来源"
            detail = "引用「" + name + "」的已保存画面。不会导入来源的相机或声音。"
        case .refresh(_, true):
            detail = "引用组本身的变换保留。子层与骨骼的本地修改将改回来源版本。"
        case .refresh(_, false):
            detail = "使用直接来源保存的画稿、贴图、蒙皮和层级，保留本地动画轨覆盖。不会读取嵌套工程，可能改回上级保存的旧快照。"
        case .refreshAll:
            detail = "只读取直接来源保存的版本，可能覆盖本地较新的嵌套快照。任意来源无法合并时，本工程不做改动。"
        case .refreshDependencies(let links):
            let ids = Set(links.flatMap { [$0.sourceID] + $0.dependencyList.map(\.sourceID) })
            let names = ids.sorted().map { id in
                (docs.first(where:{ $0.id == id })?.name ?? "已缺失") + "（" + id + "）"
            }
            detail = "只读以下本机来源，从最内层更新到本工程。合并失败时整批撤销，不回写来源。\n" + names.joined(separator:"\n")
        case .relink(_, let id):
            let name = docs.first { $0.id == id }?.name ?? "本机工程"
            detail = "重新关联「" + name + "」并刷新，仅接受含原图层标识的工程。"
        }
        return vm.autoSyncCloud ? detail + " 当前已开启 iCloud 自动同步，引用画面也会随工程同步。" : detail
    }

    private func stop() { worker?.cancel(); worker = nil }

    private func reload() {
        docs = ProjectStore.listDocuments()
        automatic = Set(vm.project.fileLinkedSceneList.filter { vm.referenceAutoEnabled($0) }.map(\.id))
    }

    private func inspect(_ entry: DocumentLibrary.DocSummary) {
        guard worker == nil else { return }
        preview = nil; root = nil
        worker = Task { @MainActor in
            defer { if !Task.isCancelled { worker = nil } }
            do { preview = try await vm.previewReferenceSource(entry.id) }
            catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
    }

    private func run(_ item: ReferenceShelf.Request) {
        guard worker == nil else { return }
        worker = Task { @MainActor in
            defer { if !Task.isCancelled { worker = nil } }
            do {
                try await vm.editReference(item)
                preview = nil; root = nil; reload()
            } catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
    }
}

private struct ReferencePlacementSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let link:LinkedScene
    @State private var seconds = ""
    @State private var x = ""
    @State private var y = ""
    @State private var scale = ""
    @State private var angle = ""
    @State private var alpha = ""
    @State private var failure = ""
    @State private var epoch:UUID?
    @State private var start = 0
    private func field(_ title:String,_ binding:Binding<String>) -> some View {
        LabeledContent(title) {
            TextField(title,text:binding).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
        }
    }
    var body:some View {
        NavigationStack {
            Form {
                Section(vm.project.layer(link.groupID)?.name ?? link.sourceName) {
                    field("时间（秒）",$seconds)
                    field("水平偏移（像素）",$x)
                    field("垂直偏移（像素）",$y)
                    field("等比缩放（倍）",$scale)
                    field("旋转（度）",$angle)
                    field("不透明度（0–1）",$alpha)
                }
                Text("只给本工程引用组打键，横纵缩放设为同一值，不改来源或子层。")
                    .font(.footnote).foregroundStyle(.secondary)
                if !failure.isEmpty { Text(failure).foregroundStyle(.orange) }
            }
            .navigationTitle("引用组定位")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("打键") { commit() }.accessibilityIdentifier("references.placement.apply")
                }
            }
            .onAppear {
                guard let layer = vm.project.layer(link.groupID) else { dismiss(); return }
                epoch = vm.documentEpoch; start = vm.revision
                let t = vm.currentTime, a = layer.anim
                seconds = String(t); x = String(a.x.value(at:t)); y = String(a.y.value(at:t))
                scale = String(a.scaleX.value(at:t)); angle = String(a.rotation.value(at:t)); alpha = String(a.opacity.value(at:t))
            }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
        }
    }
    private func commit() {
        guard epoch == vm.documentEpoch, start == vm.revision else { failure = LinkedScenes.Problem.stale.localizedDescription; return }
        func number(_ s:String) -> Double? { Double(s.replacingOccurrences(of:",",with:".")) }
        guard let t = number(seconds), let dx = number(x), let dy = number(y),
              let zoom = number(scale), let a = number(angle), let o = number(alpha) else {
            failure = "请输入有效数值。"; return
        }
        do {
            try vm.placeReference(link.id, at:t, x:dx, y:dy, scale:zoom, rotation:a, opacity:o)
            dismiss()
        } catch { failure = error.localizedDescription }
    }
}

/// Focused editor: no direct writes to owned child IDs or source tracks.
private struct LiveRigTracksSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let wrapper:UUID
    let layerTracks:Bool
    enum Axis: Hashable {
        case bone(BoneProperty), layer(LayerProperty)
        var title:String {
            switch self {
            case .bone(let p): return p.title
            case .layer(let p): return p.title
            }
        }
    }
    struct Source: Identifiable { let id:UUID; let name:String }
    @State private var source:UUID?
    @State private var channel:Axis
    @State private var spanRecipient:UUID?
    @State private var spanFirst = ""
    @State private var spanLast = ""
    @State private var spanAt = ""
    @State private var keepOutside = false
    @State private var relativePaste = false
    @State private var pairedPaste = false
    @State private var spanReview:SpanReview?

    private struct SpanReview {
        let target:UUID
        let name:String
        let original:UUID
        let axis:LinkedScenes.RigScalarAxis
        let span:LinkedScenes.RigScalarSpan
        let keepOutside:Bool
        let relative:Bool
        let paired:Bool
        let relativeNote:String?
        let originalName:String
        let oldCount:Int
        let newCount:Int
        let epoch:UUID
        let revision:Int
    }
    @State private var outgoing:Easing?
    @State private var frame = ""
    @State private var value = ""
    @State private var problem = ""
    @State private var epoch:UUID?
    @State private var start = 0
    @State private var confirmFollow = false

    private var link:LinkedScene? { vm.project.liveRigReferences.first { $0.groupID == wrapper } }
    init(wrapper:UUID,layerTracks:Bool = false) {
        self.wrapper = wrapper
        self.layerTracks = layerTracks
        _channel = State(initialValue:layerTracks ? .layer(.x) : .bone(.rotation))
    }
    private var axes:[Axis] {
        layerTracks ? LayerProperty.allCases.map(Axis.layer) : BoneProperty.allCases.map(Axis.bone)
    }
    private var choices:[Source] {
        guard let link else { return [] }
        let options = layerTracks ?
            vm.project.sortedLayers.filter { link.layers[$0.id] != nil }.map { Source(id:$0.id,name:$0.name) } :
            vm.project.bones.filter { link.bones[$0.id] != nil }.map { Source(id:$0.id,name:$0.name) }
        let duplicates = Dictionary(grouping:options,by:\.name)
        return options.map {
            (duplicates[$0.name]?.count ?? 0) > 1 ?
                Source(id:$0.id,name:$0.name + " · " + $0.id.uuidString.prefix(8)) : $0
        }
    }
    private var local:Track? {
        switch channel {
        case .bone(let p): return link?.rigBoneChannelList.first { $0.source == source && $0.channel == p }?.track
        case .layer(let p): return link?.rigLayerChannelList.first { $0.source == source && $0.channel == p }?.track
        }
    }
    private var title:String { layerTracks ? "实例图层轨" : "实例骨骼轨" }
    private func nearestFrame(_ seconds:Double) -> Int {
        Int(exactly:(seconds * vm.project.frameClock.rate).rounded()) ?? 0
    }
    private var maxFrame:Int {
        max(0,(vm.project.frameClock.count(seconds:vm.project.duration) ?? 1)-1)
    }

    private var spanAxis:LinkedScenes.RigScalarAxis {
        switch channel {
        case .bone(let b): return .bone(b)
        case .layer(let l): return .layer(l)
        }
    }

    private func reviewSpan(_ donor:LinkedScene, original:UUID, candidates:[LinkedScene]) {
        guard let epoch, vm.documentEpoch == epoch, vm.revision == start else {
            problem = LinkedScenes.Problem.stale.localizedDescription
            return
        }
        guard let recipient = candidates.first(where:{ $0.groupID == spanRecipient }),
              let a = Int(spanFirst), let b = Int(spanLast), let c = Int(spanAt),
              let span = LinkedScenes.RigScalarSpan(first:a,last:b,destination:c),
              b <= maxFrame, span.placedLast <= maxFrame
        else { problem = "请选择兼容实例并填写有效的整帧区间；起帧须早于末帧，接收片段不能超过片长。"; return }
        do {
            let relative = keepOutside && relativePaste
            let paired = relative && pairedPaste
            let destination:UUID
            var note:String?
            if relative {
                guard let match = LinkedScenes.relativeRigDestination(from:donor,to:recipient,source:original,axis:spanAxis,in:vm.project),
                      let from = spanAxis.privateTrack(original,in:donor),
                      let to = spanAxis.privateTrack(match,in:recipient) else { throw LinkedScene.LiveRigFailure.relativeSeams }
                destination = match
                let clock = vm.project.frameClock
                let before = from.value(at:clock.seconds(span.first)), after = to.value(at:clock.seconds(span.destination))
                var origins = String(before) + " → " + String(after)
                if paired {
                    guard let y = spanAxis.relativePartner, let lead = y.privateTrack(original,in:donor),
                          let tail = y.privateTrack(match,in:recipient) else { throw LinkedScene.LiveRigFailure.relativeSeams }
                    let y0 = lead.value(at:clock.seconds(span.first)), y1 = tail.value(at:clock.seconds(span.destination))
                    origins = "X " + origins + "、Y " + String(y0) + " → " + String(y1)
                }
                let mapping = spanAxis.usesRelativeRatio ? "按倍率" : "按变化量"
                note = (match == original ? "同源" : "跨原稿") + mapping + "粘贴，起值 " + origins + "，保留段外。"
            } else { destination = original }
            let next = try LinkedScenes.rigScalarSpanTransferred(from:donor,to:recipient,source:original,
                                                                  axis:spanAxis,span:span,preserveOutside:keepOutside,
                                                                  relative:relative,paired:paired,in:vm.project)
            guard next != recipient, let track = spanAxis.privateTrack(destination,in:next) else {
                problem = "接收轴已是同一段表演，没有改动。"; return
            }
            var before = spanAxis.privateTrack(destination,in:recipient)?.keys.count ?? 0
            var after = track.keys.count
            if paired, let y = spanAxis.relativePartner {
                before += y.privateTrack(destination,in:recipient)?.keys.count ?? 0
                after += y.privateTrack(destination,in:next)?.keys.count ?? 0
            }
            let originalName = choices.first(where:{ $0.id == original })?.name ?? "原稿"
            let name = vm.project.layer(recipient.groupID)?.name ?? "同源实例"
            problem = ""
            spanReview = .init(target:recipient.groupID,name:name,original:original,axis:spanAxis,span:span,
                               keepOutside:keepOutside,relative:relative,paired:paired,relativeNote:note,originalName:originalName,
                               oldCount:before,newCount:after,
                               epoch:epoch,revision:start)
        } catch { problem = error.localizedDescription }
    }

    @ViewBuilder private var spanTransferSection:some View {
        if let donor = link, let original = source, local != nil {
            let all = vm.project.liveRigReferences
            let same = all.filter { LinkedScenes.mayTransferRigTake(donor,to:$0) }
            let compatible = all.filter { target in
                guard let match = LinkedScenes.relativeRigDestination(from:donor,to:target,source:original,axis:spanAxis,in:vm.project)
                else { return false }
                return spanAxis.privateTrack(match,in:target) != nil
            }
            let candidates = keepOutside && relativePaste ? compatible.filter { target in
                guard pairedPaste else { return true }
                guard let y = spanAxis.relativePartner,
                      let match = LinkedScenes.relativeRigDestination(from:donor,to:target,source:original,axis:y,in:vm.project)
                else { return false }
                return y.privateTrack(original,in:donor) != nil && y.privateTrack(match,in:target) != nil
            } : same
            if !same.isEmpty || !compatible.isEmpty {
                Section {
                    DisclosureGroup("移植所选私有轴") {
                        if same.isEmpty && !(keepOutside && relativePaste) {
                            Text("目前只有跨原稿可选。请打开保留段外，再选择相对粘贴。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Toggle("只粘贴段内，保留段外",isOn:$keepOutside)
                            .accessibilityIdentifier("references.liveRig.keepOutside")
                        if keepOutside {
                            Toggle("相对粘贴 · 从接收起值开始",isOn:$relativePaste)
                                .accessibilityIdentifier("references.liveRig.relativePaste")
                            if relativePaste, spanAxis.relativePartner != nil {
                                Toggle(spanAxis.usesRelativeRatio ? "双轴缩放 · X 和 Y 分别按倍率" : "双轴位移 · 同时粘贴 X 和 Y",isOn:$pairedPaste)
                                    .accessibilityIdentifier("references.liveRig.pairedPaste")
                                if pairedPaste && candidates.isEmpty {
                                    Text(layerTracks ? "同源图层在两个实例都需要 X 和 Y 私有轨。" : "需要双方同一根骨骼都已记录 X 和 Y 私有轨。").font(.footnote)
                                }
                            }
                        }
                        Picker(!layerTracks && keepOutside && relativePaste ? "兼容骨架接收实例" : "同源接收实例",selection:$spanRecipient) {
                            Text("选一个接收实例").tag(Optional<UUID>.none)
                            ForEach(candidates) { target in
                                let name = vm.project.layer(target.groupID)?.name ?? "接收实例"
                                let order = (all.firstIndex(where:{ $0.id == target.id }) ?? 0) + 1
                                Text(name + " · 实例 \(order)").tag(Optional(target.groupID))
                            }
                        }
                        TextField("原段起始帧（0–\(maxFrame)）",text:$spanFirst).keyboardType(.numberPad)
                        TextField("原段末帧（含）",text:$spanLast).keyboardType(.numberPad)
                        TextField("接收起始帧",text:$spanAt).keyboardType(.numberPad)
                        Button("审阅轴片段移植") {
                            reviewSpan(donor,original:original,candidates:candidates)
                        }
                        .accessibilityIdentifier("references.liveRig.copySpan")
                        .disabled(!candidates.contains { $0.groupID == spanRecipient })
                        Text(keepOutside && relativePaste ?
                             (layerTracks ? "同源原层的位移、旋转与不透明度取变化量，缩放取倍率。每轴起止实键须匹配，越界时整次取消。" :
                              "位移与旋转取变化量，缩放取倍率。每轴起止都要有实键并匹配。跨原稿限同名同层级简单 FK 骨架。") :
                             (keepOutside ? "双方同一轴在起点和末点都要有实键，且两端值分别相同。保留接收段外的键和曲线。" :
                             "将替换接收实例的整条轴，段外保持端点值，原有的段外动作也会被覆盖。"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var body:some View {
        NavigationStack {
            Form {
                Section {
                    Picker(layerTracks ? "来源图层" : "来源骨骼",selection:$source) {
                        ForEach(choices) { item in Text(item.name).tag(Optional(item.id)) }
                    }
                    Picker("覆盖轴",selection:$channel) {
                        ForEach(axes,id:\.self) { p in Text(p.title).tag(p) }
                    }
                    LabeledContent("帧号（0–\(maxFrame)）") {
                        TextField("帧号",text:$frame).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("数值") {
                        TextField("数值",text:$value).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                    }
                    Picker("出段插值",selection:$outgoing) {
                        Text("保留原曲线 · 新键线性").tag(Optional<Easing>.none)
                        ForEach(LinkedScene.rigInterpolations,id:\.self) { e in
                            Text(LinkedScene.rigInterpolationTitle(e)).tag(Optional(e))
                        }
                    }
                    .accessibilityIdentifier("references.liveRig.outgoing")
                    Text("只影响本键到下一键，末键的设置留给下次接续。").font(.footnote)
                    Button("使用播放头帧") {
                        frame = String(min(maxFrame,max(0,nearestFrame(vm.currentTime))))
                        readValue()
                    }
                    Button("打实例关键帧") {
                        guard let index = Int(frame.trimmingCharacters(in:.whitespacesAndNewlines)),
                              let amount = Double(value.replacingOccurrences(of:",",with:"."))
                        else { problem = "请输入整数帧号和有效数值。"; return }
                        if apply(.key(frame:index,value:amount,outgoing:outgoing)) { vm.scrub(to:vm.project.frameClock.seconds(index)) }
                    }
                    .accessibilityIdentifier(layerTracks ? "references.liveRig.layerTrackKey" : "references.liveRig.trackKey")
                    .disabled(source == nil)
                } header: {
                    Text(vm.project.layer(wrapper)?.name ?? title)
                } footer: {
                    Text(layerTracks ?
                        "这条局部曲线只替代实例所选图层属性与同属性的来源动作。其余属性、换画、显隐和素材继续跟随。首次在非零帧打键会以来源第零帧的值为起点。" :
                        "局部曲线只替代本实例所选骨骼轴的动画与来源动作；其他轴和画稿继续跟随。首次在非零帧打键会以来源第零帧的姿势为起点。IK、智能骨骼和约束仍参与解算。")
                }
                spanTransferSection
                Section(local == nil ? "跟随来源" : "本地覆盖 · 关键帧与出段") {
                    if let local {
                        ForEach(local.keys) { key in
                            HStack {
                                Button {
                                    frame = String(nearestFrame(key.time)); value = String(key.value); outgoing = nil
                                } label: {
                                    Text("第 \(nearestFrame(key.time)) 帧 · \(key.value.formatted()) · \(LinkedScene.rigInterpolationTitle(key.easing))")
                                }
                                .buttonStyle(.borderless)
                                Spacer()
                                Button(role:.destructive) { _ = apply(.deleteKey(key.id)) } label: {
                                    Image(systemName:"trash").accessibilityLabel("删除第 \(nearestFrame(key.time)) 帧的键")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        Button("恢复此轴跟随来源",role:.destructive) { confirmFollow = true }
                            .accessibilityIdentifier(layerTracks ? "references.liveRig.layerTrackFollow" : "references.liveRig.trackFollow")
                    } else {
                        Text("未覆盖此轴。")
                    }
                }
                if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
            }
            .confirmationDialog(spanReview?.keepOutside == true ? "仅粘贴这一段，保留段外？" : "替换接收实例的整条轴？",
                                isPresented:Binding(get:{ spanReview != nil },set:{ if !$0 { spanReview = nil } }),
                                titleVisibility:.visible,presenting:spanReview) { review in
                Button(review.keepOutside ? "粘贴段内表演" : "替换整条轴",role:.destructive) {
                    do {
                        try vm.copyRigScalarSpan(from:wrapper,to:review.target,source:review.original,
                                                 axis:review.axis,span:review.span,preserveOutside:review.keepOutside,
                                                 relative:review.relative,paired:review.paired,
                                                 epoch:review.epoch,revision:review.revision)
                        start = vm.revision; problem = ""
                        vm.showToast(review.keepOutside ? "已粘贴段内，段外保留，可撤销" : "已移植轴片段，可撤销")
                    } catch { problem = error.localizedDescription }
                }
                Button("取消",role:.cancel) {}
            } message: { review in
                let scope = review.relativeNote ?? (review.keepOutside ? "仅替换段内，保留接收端点值和段外曲线。" : "替换整条轴，段外保持端点值。")
                let label = review.paired ? (review.axis.usesRelativeRatio ? "双轴缩放" : "双轴位移") : review.axis.code
                Text("「\(review.name)」\(review.originalName) / \(label)：F\(review.span.first)–F\(review.span.last) → F\(review.span.destination)–F\(review.span.placedLast)。合计 \(review.oldCount) → \(review.newCount) 键。\(scope)")
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } }
            }
            .onAppear {
                epoch = vm.documentEpoch; start = vm.revision
                source = choices.first?.id
                frame = String(min(maxFrame,max(0,nearestFrame(vm.currentTime))))
                readValue()
            }
            .onChange(of:source) { _,_ in spanRecipient = nil; pairedPaste = false; readValue() }
            .onChange(of:channel) { _,_ in spanRecipient = nil; relativePaste = false; readValue() }
            .onChange(of:keepOutside) { _,enabled in
                if !enabled && relativePaste { relativePaste = false; spanRecipient = nil }
            }
            .onChange(of:relativePaste) { _,_ in spanRecipient = nil; pairedPaste = false }
            .onChange(of:pairedPaste) { _,_ in spanRecipient = nil }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
            .confirmationDialog("移除该轴全部本地关键帧？",isPresented:$confirmFollow) {
                Button("恢复跟随",role:.destructive) { if apply(.followSource) { readValue() } }
                Button("取消",role:.cancel) {}
            }
        }
    }

    private func readValue() {
        guard let source else { return }
        outgoing = nil
        let t = vm.project.frameClock.seconds(Int(frame) ?? 0)
        let evaluated = vm.project.evaluatingActions(at:t)
        switch channel {
        case .bone(let p):
            guard let id = link?.bones[source], let bone = evaluated.bone(id) else { return }
            value = String(bone.anim[p].value(at:t))
        case .layer(let p):
            guard let id = link?.layers[source], let layer = evaluated.layer(id) else { return }
            value = String(layer.anim[p].value(at:t))
        }
    }

    @discardableResult private func apply(_ edit:LinkedScenes.LiveRigChannelEdit) -> Bool {
        guard let epoch, let source else { return false }
        do {
            let request:AppModel.LocalReferenceEdit
            switch channel {
            case .bone(let p): request = .rigChannel(wrapper,sourceBone:source,channel:p,edit:edit)
            case .layer(let p): request = .rigLayerChannel(wrapper,sourceLayer:source,channel:p,edit:edit)
            }
            try vm.editLocalReference(request,epoch:epoch,revision:start)
            start = vm.revision; problem = ""
            return true
        } catch { problem = error.localizedDescription; return false }
    }
}

/// A rest-shape lease edits only the selected live instance. Source artwork
/// remains read-only even when the referenced poses have editable point keys.
private struct LiveRigPointSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let wrapper:UUID
    @State private var spanRecipient:UUID?
    @State private var spanFirst = ""
    @State private var spanLast = ""
    @State private var spanStart = ""
    @State private var reviewingSpan:SpanReview?

    private struct SpanReview {
        let target:UUID
        let name:String
        let source:UUID
        let point:PointRef
        let span:LinkedScenes.RigScalarSpan
        let epoch:UUID
        let revision:Int
    }
    @State private var source:UUID?
    @State private var shape:Int?
    @State private var point:PointRef?
    @State private var choices = [ArtPoint]()
    @State private var frame = "0"
    @State private var x = "0"
    @State private var y = "0"
    @State private var problem = ""
    @State private var epoch:UUID?
    @State private var revision = 0
    @State private var confirmFollow = false

    private var layers:[Layer] {
        guard let link = vm.project.liveRigReferences.first(where: { $0.groupID == wrapper }) else { return [] }
        return vm.project.sortedLayers.filter { link.layers[$0.id] != nil && LinkedScenes.canEditLiveRigPoints($0) }
    }
    private var shapes:[Int] { Set(choices.map { $0.ref.shape }).sorted() }
    private var nodes:[ArtPoint] { choices.filter { $0.ref.shape == shape } }
    private var current:LinkedScene.RigPointOverride? {
        guard let source, let point else { return nil }
        return LinkedScenes.liveRigPointOffsets(wrapper,sourceLayer:source,in:vm.project)
            .first { $0.point == point }?.control
    }
    private var lastFrame:Int { max(0,(vm.project.frameClock.count(seconds:vm.project.duration) ?? 1)-1) }
    private var selectedFrame:Int? {
        guard let f = Int(frame.trimmingCharacters(in:.whitespacesAndNewlines)), (0...lastFrame).contains(f)
        else { return nil }
        return f
    }
    private func nearest(_ time:Double) -> Int {
        Int(exactly:(vm.project.frameClock.rate*time).rounded()) ?? 0
    }

    private func nodeLabel(_ ref:PointRef) -> String {
        let name:String
        switch ref.role {
        case .anchor: name = "锚点"
        case .controlIn: name = "入柄"
        case .controlOut: name = "出柄"
        }
        return name + String(ref.command)
    }

    private var draftDelta:Vec2? {
        func number(_ s:String) -> Double? { Double(s.replacingOccurrences(of:",",with:".")) }
        guard let dx = number(x), let dy = number(y),
              LinkedScenes.liveRigPointRange.contains(dx), LinkedScenes.liveRigPointRange.contains(dy)
        else { return nil }
        return Vec2(dx,dy)
    }

    @ViewBuilder private var offsetFields:some View {
        LabeledContent("帧号（0–\(lastFrame)）") {
            TextField("帧号",text:$frame).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                .accessibilityIdentifier("references.liveRig.pointFrame")
        }
        HStack {
            Button("使用播放头帧") { selectFrame(vm.currentTime) }
            Spacer()
            Button("读取此帧偏移") { readOffset() }.disabled(selectedFrame == nil)
        }.buttonStyle(.borderless)
        if let source, let point, let frame = selectedFrame, let delta = draftDelta,
           let preview = LiveRigPointPreview(project:vm.project,wrapper:wrapper,sourceLayer:source,
                                             point:point,frame:frame,delta:delta) {
            LiveRigPointCanvas(preview:preview) { value in
                x = String(value.x); y = String(value.y)
            }
            .id(point)
            Text("第 \(frame) 帧 · \(nodeLabel(point)) · 虚线为原稿，实线为实例草稿（绑定前）。拖动橙点后，点打键或应用才会保存。")
                .font(.caption).foregroundStyle(.secondary)
        }
        TextField("水平偏移（像素）",text:$x).keyboardType(.numbersAndPunctuation)
            .accessibilityIdentifier("references.liveRig.pointX")
        TextField("垂直偏移（像素）",text:$y).keyboardType(.numbersAndPunctuation)
            .accessibilityIdentifier("references.liveRig.pointY")
        Button("打实例节点关键帧") { applyOffset(keyed:true) }
            .disabled(point == nil || selectedFrame == nil)
            .accessibilityIdentifier("references.liveRig.pointKey")
        if current?.keys == nil {
            Button("应用固定偏移（全片）") { applyOffset(keyed:false) }.disabled(point == nil)
                .accessibilityIdentifier("references.liveRig.pointApply")
        }
        if current != nil {
            Button("此节点恢复跟随",role:.destructive) { confirmFollow = true }
                .accessibilityIdentifier("references.liveRig.pointFollow")
        }
    }

    @ViewBuilder private var keyedRows:some View {
        if let point, let keys = current?.keys {
            Section("本实例的节点关键帧") {
                ForEach(keys) { key in
                    let f = nearest(key.time)
                    let onGrid = abs(key.time-vm.project.frameClock.seconds(f)) <= 1e-9 && (0...lastFrame).contains(f)
                    HStack {
                        Button {
                            selectFrame(key.time)
                            vm.scrub(to:key.time)
                        } label: {
                            VStack(alignment:.leading) {
                                Text(onGrid ? "第 \(f) 帧" : "\(key.time.formatted()) 秒（非当前帧格）")
                                Text("偏移 \(key.value.x.formatted()), \(key.value.y.formatted())").font(.caption)
                            }
                        }.disabled(!onGrid)
                        Spacer()
                        Button(role:.destructive) {
                            apply(.deleteKey(point:point,id:key.id))
                        } label: {
                            Image(systemName:"trash").accessibilityLabel("删除 \(key.time.formatted()) 秒的节点键")
                        }.accessibilityIdentifier("references.liveRig.pointDelete.\(key.id.uuidString)")
                    }.buttonStyle(.borderless)
                }
            }
        }
    }

    @ViewBuilder private var spanPaste:some View {
        if let source, let point, (current?.keys?.count ?? 0) >= 2 {
            let links = vm.project.liveRigReferences
            if let donor = links.first(where:{ $0.groupID == wrapper }) {
                let candidates = links.filter { candidate in
                    LinkedScenes.mayTransferRigTake(donor,to:candidate) &&
                        LinkedScenes.liveRigPointOffsets(candidate.groupID,sourceLayer:source,in:vm.project)
                            .contains { $0.point == point && ($0.control.keys?.count ?? 0) >= 2 }
                }
                Section {
                    DisclosureGroup("仅粘贴本节点段内的键") {
                        if candidates.isEmpty {
                            Text("接收实例必须同源，且在同一节点有已打好的端点键。")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Picker("同源接收实例",selection:$spanRecipient) {
                                Text("选择接收实例").tag(Optional<UUID>.none)
                                ForEach(candidates) { target in
                                    let title = vm.project.layer(target.groupID)?.name ?? "实例"
                                    let index = (links.firstIndex(where:{ $0.id == target.id }) ?? 0) + 1
                                    Text(title+" · 实例 \(index)").tag(Optional(target.groupID))
                                }
                            }
                            TextField("供体起始帧",text:$spanFirst).keyboardType(.numberPad)
                            TextField("供体结束帧",text:$spanLast).keyboardType(.numberPad)
                            TextField("接收起始帧",text:$spanStart).keyboardType(.numberPad)
                            Button("审阅节点片段") {
                                guard let to = candidates.first(where:{ $0.groupID == spanRecipient }),
                                      let a = Int(spanFirst), let b = Int(spanLast), let c = Int(spanStart),
                                      let span = LinkedScenes.RigScalarSpan(first:a,last:b,destination:c)
                                else { problem = "请选择接收者，填写不同的起止帧以及接收起始帧。"; return }
                                do {
                                    _ = try LinkedScenes.rigPointSpanPasted(from:donor,to:to,source:source,point:point,
                                                                            span:span,in:vm.project)
                                    reviewingSpan = .init(target:to.groupID,name:vm.project.layer(to.groupID)?.name ?? "实例",
                                                          source:source,point:point,span:span,epoch:vm.documentEpoch,revision:vm.revision)
                                } catch { problem = "两端须已有相同偏移；移动到不同帧时只支持原稿的线性段。" }
                            }
                            .accessibilityIdentifier("references.liveRig.pastePointSpan")
                            .disabled(spanRecipient == nil)
                        }
                    }
                }
                .confirmationDialog("保留端点，只替换此节点段内？",
                                    isPresented:Binding(get:{ reviewingSpan != nil },set:{ if !$0 { reviewingSpan = nil } }),
                                    titleVisibility:.visible,presenting:reviewingSpan) { review in
                    Button("粘贴节点片段",role:.destructive) {
                        do {
                            try vm.pasteRigPointSpan(from:wrapper,to:review.target,source:review.source,
                                                    point:review.point,span:review.span,epoch:review.epoch,revision:review.revision)
                            revision = vm.revision; problem = ""
                            vm.showToast("已粘贴节点段，可撤销")
                        } catch { problem = error.localizedDescription }
                    }
                    Button("取消",role:.cancel) {}
                } message: { review in
                    Text("「\(review.name)」的\(nodeLabel(review.point))，F\(review.span.destination)–F\(review.span.placedLast) 段内关键帧替换为供体 F\(review.span.first)–F\(review.span.last)。端点与段外不变。")
                }
            }
        }
    }

    var body:some View {
        NavigationStack {
            Form {
                Section {
                    if layers.isEmpty { Text("这个角色没有可单独修改的普通矢量层。") }
                    else {
                        Picker("来源矢量层",selection:$source) {
                            ForEach(layers) { row in
                                let name = layers.filter { $0.name == row.name }.count > 1 ?
                                    row.name + " · " + row.id.uuidString.prefix(8) : row.name
                                Text(name).tag(Optional(row.id))
                            }
                        }
                        if shapes.isEmpty { Text("这个图层没有可唯一定位的节点。") }
                        else {
                            Picker("形状",selection:$shape) {
                                ForEach(shapes,id:\.self) { n in Text("形状 \(n)").tag(Optional(n)) }
                            }
                            Picker("来源节点",selection:$point) {
                                ForEach(nodes,id:\.ref) { node in
                                    Text(nodeLabel(node.ref)).tag(Optional(node.ref))
                                }
                            }
                            .accessibilityIdentifier("references.liveRig.pointPicker")
                            offsetFields
                        }
                    }
                } header: {
                    Text(vm.project.layer(wrapper)?.name ?? "实时角色实例")
                } footer: {
                    Text("只改当前实例。出柄是三次曲线的第一个控制柄，入柄是第二个或二次曲线的唯一控制柄；编号均为原曲线段命令号。每个键是相对原层的像素偏移，不累加。首次在中途打键会保留第 0 帧的偏移。默认线性，来源有点动画时沿用该段缓动或停格。")
                }
                spanPaste
                keyedRows
                if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
            }
            .navigationTitle("锚点与控制柄")
            .toolbar {
                ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } }
            }
            .onAppear {
                epoch = vm.documentEpoch; revision = vm.revision
                source = layers.first?.id; selectLayer(); selectFrame(vm.currentTime)
            }
            .onChange(of:source) { _,_ in selectLayer() }
            .onChange(of:shape) { _,_ in point = nodes.first?.ref; readOffset() }
            .onChange(of:point) { _,_ in readOffset() }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
            .confirmationDialog("移除此实例选中节点的偏移及所有关键帧？",isPresented:$confirmFollow) {
                Button("恢复跟随",role:.destructive) { if let point { apply(.followSource(point:point)) } }
                Button("取消",role:.cancel) {}
            }
        }
    }

    private func selectLayer() {
        choices = source.flatMap { vm.project.layer($0) }.map(LinkedScenes.editableLiveRigPoints) ?? []
        // An existing witness can still match a subdivided contour longer
        // than the limit for acquiring *new* nodes. Keep its reset visible.
        if let source, let art = vm.project.layer(source)?.art {
            let owned = LinkedScenes.liveRigPointOffsets(wrapper,sourceLayer:source,in:vm.project)
            let missing = Set(owned.map(\.point)).subtracting(choices.map(\.ref))
            if !missing.isEmpty { choices += PointEditing.points(in:art).filter { missing.contains($0.ref) } }
        }
        shape = shapes.first; point = nodes.first?.ref; readOffset()
    }

    private func selectFrame(_ time:Double) {
        frame = String(min(lastFrame,max(0,nearest(time))))
        readOffset()
    }

    private func readOffset() {
        guard let source, let point else { x = "0"; y = "0"; return }
        let t = vm.project.frameClock.seconds(selectedFrame ?? 0)
        let sample = LinkedScenes.liveRigPointOffset(wrapper,sourceLayer:source,point:point,at:t,in:vm.project) ?? .zero
        x = String(sample.x); y = String(sample.y)
    }

    private func applyOffset(keyed:Bool) {
        guard let point, let delta = draftDelta else {
            problem = "请选择节点，并输入每轴 ±4096 内的像素偏移。"; return
        }
        if keyed {
            guard let f = selectedFrame else { problem = "请输入片长内的整数帧号。"; return }
            if apply(.key(point:point,frame:f,delta:delta)) { vm.scrub(to:vm.project.frameClock.seconds(f)) }
        } else { apply(.offset(point:point,delta:delta)) }
    }

    @discardableResult private func apply(_ edit:LinkedScenes.LiveRigPointEdit) -> Bool {
        guard let source, let epoch else { return false }
        do {
            try vm.editLocalReference(.rigPoint(wrapper,sourceLayer:source,edit:edit),epoch:epoch,revision:revision)
            revision = vm.revision; problem = ""; readOffset()
            return true
        } catch { problem = error.localizedDescription; return false }
    }
}

/// The drag is a reversible draft. Keep the fit transform fixed until
/// lift so dragging a handle beyond the old bounds never changes its speed.
private struct LiveRigPointCanvas: View {
    let preview:LiveRigPointPreview
    let update:(Vec2) -> Void
    @GestureState private var translation = CGSize.zero

    var body:some View {
        GeometryReader { proxy in
            let box = preview.extent
            let k = min(max(1,Double(proxy.size.width)-44)/max(1,box.width),
                        max(1,Double(proxy.size.height)-44)/max(1,box.height))
            let map:(Vec2) -> CGPoint = { v in
                CGPoint(x:proxy.size.width/2 + CGFloat((v.x-box.center.x)*k),
                        y:proxy.size.height/2 + CGFloat((v.y-box.center.y)*k))
            }
            let proposed:(CGSize) -> Vec2 = { size in
                preview.drag(Vec2(Double(size.width),Double(size.height)),scale:k)
            }
            let marker = map(preview.origin+preview.delta)
            let onTarget:(CGPoint) -> Bool = { hypot($0.x-marker.x,$0.y-marker.y) <= 22 }
            let offset = proposed(translation)
            Canvas { context,_ in
                func paths(_ shape:VectorShape) -> (Path,Path) {
                    var line = Path(), arms = Path()
                    for cmd in shape.commands {
                        switch cmd {
                        case .move(let p): line.move(to:map(p))
                        case .line(let p): line.addLine(to:map(p))
                        case .quad(let c,let p):
                            if let start = line.currentPoint { arms.move(to:start); arms.addLine(to:map(c)) }
                            arms.move(to:map(p)); arms.addLine(to:map(c))
                            line.addQuadCurve(to:map(p),control:map(c))
                        case .cubic(let a,let b,let p):
                            if let start = line.currentPoint { arms.move(to:start); arms.addLine(to:map(a)) }
                            arms.move(to:map(p)); arms.addLine(to:map(b))
                            line.addCurve(to:map(p),control1:map(a),control2:map(b))
                        case .close: line.closeSubpath()
                        }
                    }
                    return (line,arms)
                }
                let sketch = paths(preview.proposed(offset))
                context.stroke(paths(preview.source).0,with:.color(.secondary),style:StrokeStyle(lineWidth:1.5,dash:[4,3]))
                context.stroke(sketch.1,with:.color(Theme.blue.opacity(0.5)),lineWidth:1)
                context.stroke(sketch.0,with:.color(Theme.green),lineWidth:2)
                let p = map(preview.origin+offset)
                let mark = CGRect(x:p.x-6,y:p.y-6,width:12,height:12)
                context.fill(preview.selected.role == .anchor ? Path(ellipseIn:mark) : Path(mark),with:.color(.orange))
            }
            .background(Theme.card,in:RoundedRectangle(cornerRadius:12))
            .clipShape(RoundedRectangle(cornerRadius:12))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:1).updating($translation) { value, shift, _ in
                if onTarget(value.startLocation) { shift = value.translation }
            }.onEnded { value in
                if onTarget(value.startLocation) { update(proposed(value.translation)) }
            })
        }
        .frame(height:178)
        .accessibilityLabel("原稿与实例节点预览，可用下方像素偏移输入框调节。")
        .accessibilityIdentifier("references.liveRig.pointPreview")
    }
}

/// An exposure edit changes a discrete gate, never the layer alpha curve.
private struct LiveRigDiscreteSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let wrapper:UUID

    private enum Mode: String, CaseIterable, Identifiable {
        case visibility, drawing
        var id:String { rawValue }
        var title:String { self == .visibility ? "显隐" : "换画" }
    }
    private struct Row: Identifiable {
        let id:UUID; let time:Double; let title:String
    }
    @State private var spanRecipient:UUID?
    @State private var spanFirst = ""
    @State private var spanLast = ""
    @State private var spanStart = ""
    @State private var reviewingSpan:SpanReview?

    private struct SpanReview {
        let target:UUID
        let name:String
        let source:UUID
        let axis:LinkedScenes.RigDiscreteAxis
        let span:LinkedScenes.RigStepSpan
        let epoch:UUID
        let revision:Int
    }
    @State private var mode:Mode = .visibility
    @State private var source:UUID?
    @State private var child:UUID?
    @State private var visible = true
    @State private var frame = ""
    @State private var problem = ""
    @State private var epoch:UUID?
    @State private var revision = 0
    @State private var reset = false

    private var link:LinkedScene? { vm.project.liveRigReferences.first { $0.groupID == wrapper } }
    private var layers:[Layer] {
        guard let link else { return [] }
        return vm.project.sortedLayers.filter { layer in
            link.layers[layer.id] != nil && (mode == .visibility ||
                VectorSwitchInterpolation.ordinary(layer) && !layer.childIDs.isEmpty)
        }
    }
    private var drawings:[Layer] {
        guard let source, let owner = vm.project.layer(source) else { return [] }
        return owner.childIDs.compactMap { vm.project.layer($0) }
    }
    private var rows:[Row] {
        if mode == .visibility {
            return (link?.rigVisibilityChannelList.first { $0.source == source }?.keys ?? []).map {
                Row(id:$0.id,time:$0.time,title:$0.value ? "显示" : "隐藏")
            }
        }
        return (link?.rigDrawingChannelList.first { $0.source == source }?.keys ?? []).map {
            Row(id:$0.id,time:$0.time,title:vm.project.layer($0.value)?.name ?? "原稿已变更")
        }
    }
    private var maxFrame:Int { max(0,(vm.project.frameClock.count(seconds:vm.project.duration) ?? 1)-1) }
    private func frameNumber(_ t:Double) -> Int { Int(exactly:(t*vm.project.frameClock.rate).rounded()) ?? 0 }
    private func name(_ layer:Layer, in choices:[Layer]) -> String {
        choices.filter { $0.name == layer.name }.count > 1 ?
            layer.name + " · " + layer.id.uuidString.prefix(8) : layer.name
    }

    @ViewBuilder private var spanPaste:some View {
        if let donor = link, let source, !rows.isEmpty {
            let axis:LinkedScenes.RigDiscreteAxis = mode == .visibility ? .visibility : .drawing
            let links = vm.project.liveRigReferences
            let candidates = links.filter {
                LinkedScenes.mayTransferRigTake(donor,to:$0) && axis.keyCount(source,in:$0) > 0
            }
            Section {
                DisclosureGroup("只粘贴选中的阶跃帧段") {
                    if candidates.isEmpty {
                        Text("接收角色必须和这里同源，且已有同层的私有\(axis.title)键。")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Picker("同源接收实例",selection:$spanRecipient) {
                            Text("选择接收实例").tag(Optional<UUID>.none)
                            ForEach(candidates) { target in
                                let label = vm.project.layer(target.groupID)?.name ?? "实例"
                                let n = (links.firstIndex(where:{ $0.id == target.id }) ?? 0) + 1
                                Text(label+" · 实例 \(n)").tag(Optional(target.groupID))
                            }
                        }
                        TextField("源起始帧（0–\(maxFrame)）",text:$spanFirst).keyboardType(.numberPad)
                        TextField("源结束帧（含，可同帧）",text:$spanLast).keyboardType(.numberPad)
                        TextField("接收起始帧",text:$spanStart).keyboardType(.numberPad)
                        Button("审阅阶跃帧段") {
                            guard let id = spanRecipient, candidates.contains(where:{ $0.groupID == id }),
                                  let first = Int(spanFirst), let last = Int(spanLast), let placed = Int(spanStart),
                                  let span = LinkedScenes.RigStepSpan(first:first,last:last,destination:placed),
                                  span.last <= maxFrame, span.placedLast <= maxFrame
                            else { problem = "请选择已有私有轨的同源实例和片长内的接收帧段。"; return }
                            reviewingSpan = .init(target:id,name:vm.project.layer(id)?.name ?? "实例",source:source,
                                                  axis:axis,span:span,epoch:vm.documentEpoch,revision:vm.revision)
                        }
                        .accessibilityIdentifier("references.liveRig.pasteStepSpan")
                        .disabled(spanRecipient == nil)
                    }
                }
            }
            .confirmationDialog("覆盖接收实例的这段阶跃关键帧？",
                                isPresented:Binding(get:{ reviewingSpan != nil },set:{ if !$0 { reviewingSpan = nil } }),
                                titleVisibility:.visible,presenting:reviewingSpan) { review in
                Button("粘贴帧段，保留段外",role:.destructive) {
                    do {
                        try vm.pasteRigStepSpan(from:wrapper,to:review.target,source:review.source,
                                              axis:review.axis,span:review.span,epoch:review.epoch,revision:review.revision)
                        revision = vm.revision; problem = ""
                        vm.showToast("已粘贴阶跃帧段，可撤销")
                    } catch { problem = error.localizedDescription }
                }
                Button("取消",role:.cancel) {}
            } message: { review in
                Text("「\(review.name)」的\(review.axis.title) F\(review.span.destination)–F\(review.span.placedLast) 将替换为供体 F\(review.span.first)–F\(review.span.last)。段外、摆放和其他轨不变。")
            }
        }
    }

    var body:some View {
        NavigationStack {
            Form {
                Section {
                    Picker("编辑",selection:$mode) {
                        ForEach(Mode.allCases) { item in Text(item.title).tag(item) }
                    }
                    Picker(mode == .visibility ? "来源图层" : "来源普通切换组",selection:$source) {
                        ForEach(layers) { layer in Text(name(layer,in:layers)).tag(Optional(layer.id)) }
                    }
                    if mode == .visibility { Toggle("显示实例图层",isOn:$visible) }
                    else {
                        Picker("显示原稿",selection:$child) {
                            ForEach(drawings) { layer in Text(name(layer,in:drawings)).tag(Optional(layer.id)) }
                        }
                    }
                    LabeledContent("帧号（0–\(maxFrame)）") {
                        TextField("帧号",text:$frame).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    Button("使用播放头帧") { usePlayhead() }
                    Button("打阶跃关键帧") { key() }
                        .disabled(source == nil || mode == .drawing && child == nil)
                        .accessibilityIdentifier("references.liveRig.stepKey")
                } footer: {
                    Text(mode == .visibility ?
                         "显隐是原生阶跃控制，不改不透明度。父层、出场时间和蒙版仍有各自的规则。" :
                         "按原稿身份换画，不因排序变化选错。此实例所选层的来源换画动作暂停，其他通道继续更新。")
                }
                spanPaste
                Section(rows.isEmpty ? "跟随来源" : "本地阶跃关键帧") {
                    ForEach(rows) { row in
                        HStack {
                            Text("第 \(frameNumber(row.time)) 帧 · \(row.title)")
                            Spacer()
                            Button(role:.destructive) { remove(row.id) } label: {
                                Image(systemName:"trash").accessibilityLabel("删除第 \(frameNumber(row.time)) 帧的键")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    if !rows.isEmpty {
                        Button("恢复跟随来源",role:.destructive) { reset = true }
                            .accessibilityIdentifier("references.liveRig.stepFollow")
                    }
                }
                if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
            }
            .navigationTitle("实例显隐与换画")
            .toolbar {
                ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } }
            }
            .onAppear {
                epoch = vm.documentEpoch; revision = vm.revision
                source = layers.first?.id
                usePlayhead()
            }
            .onChange(of:mode) { _,_ in source = layers.first?.id; read() }
            .onChange(of:source) { _,_ in read() }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
            .confirmationDialog("移除此通道所有本地关键帧？",isPresented:$reset) {
                Button("恢复跟随",role:.destructive) { follow() }
                Button("取消",role:.cancel) {}
            }
        }
    }

    private func usePlayhead() {
        frame = String(min(maxFrame,max(0,frameNumber(vm.currentTime))))
        read()
    }

    private func read() {
        guard let source, let link, let id = link.layers[source], let layer = vm.project.layer(id) else { return }
        let t = vm.project.frameClock.seconds(Int(frame) ?? 0)
        if mode == .visibility {
            var gate = layer.timelineBlock ?? TimelineBlock(); gate.start = 0
            visible = layer.visible && gate.shown(at:t)
        } else {
            let active = Pose(project:vm.project,time:t).activeChild[id]
            child = drawings.first { link.layers[$0.id] == active }?.id ?? drawings.first?.id
        }
    }

    private func key() {
        guard let source, let f = Int(frame.trimmingCharacters(in:.whitespacesAndNewlines)) else {
            problem = "请输入整数帧号。"; return
        }
        let request:AppModel.LocalReferenceEdit
        if mode == .visibility { request = .rigVisibility(wrapper,sourceLayer:source,edit:.key(frame:f,visible:visible)) }
        else if let child { request = .rigDrawing(wrapper,sourceLayer:source,edit:.key(frame:f,sourceChild:child)) }
        else { return }
        if apply(request) { vm.scrub(to:vm.project.frameClock.seconds(f)) }
    }

    private func remove(_ id:UUID) {
        guard let source else { return }
        let request:AppModel.LocalReferenceEdit = mode == .visibility ?
            .rigVisibility(wrapper,sourceLayer:source,edit:.deleteKey(id)) :
            .rigDrawing(wrapper,sourceLayer:source,edit:.deleteKey(id))
        if apply(request) { read() }
    }

    private func follow() {
        guard let source else { return }
        let request:AppModel.LocalReferenceEdit = mode == .visibility ?
            .rigVisibility(wrapper,sourceLayer:source,edit:.followSource) :
            .rigDrawing(wrapper,sourceLayer:source,edit:.followSource)
        if apply(request) { read() }
    }

    private func apply(_ request:AppModel.LocalReferenceEdit) -> Bool {
        guard let epoch else { return false }
        do {
            try vm.editLocalReference(request,epoch:epoch,revision:revision)
            revision = vm.revision; problem = ""
            return true
        } catch { problem = error.localizedDescription; return false }
    }
}

/// Keep native controls available even with no AI provider or source file.
private struct PlateEditingSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let link: LinkedScene?
    @State private var epoch: UUID?
    @State private var revision = 0
    @State private var sourceSet: UUID?
    @State private var sourceLight: UUID?
    @State private var targetSet: UUID?
    @State private var targetLight: UUID?
    @State private var offset = "0"
    @State private var seconds = "0"
    @State private var x = "0.5"
    @State private var y = "0.5"
    @State private var radius = "0.6"
    @State private var hex = "#FFAB53"
    @State private var gain = "1"
    @State private var failure = ""
    @State private var pending: ReferenceShelf.PlateEdit?

    private var local: [Layer] {
        let imported = vm.project.paintReadOnlyLayers
        return vm.project.layers.filter { !imported.contains($0.id) && LinkedScenes.Continuity.eligible($0) }
    }
    private var sources: [Layer] {
        guard let link else { return [] }
        let ids = Set(link.layers.values)
        return vm.project.layers.filter { ids.contains($0.id) && LinkedScenes.Continuity.eligible($0) }
    }
    private func label(_ id: UUID?) -> String {
        guard let layer = vm.project.layer(id) else { return "已移除" }
        return layer.name + " · " + String(layer.id.uuidString.prefix(4))
    }
    private func choice(_ title: String, _ items: [Layer], _ id: Binding<UUID?>) -> some View {
        Picker(title,selection:id) {
            Text("请选择").tag(UUID?.none)
            ForEach(items) { item in Text(label(item.id)).tag(Optional(item.id)) }
        }
    }
    private func field(_ name: String, _ v: Binding<String>) -> some View {
        LabeledContent(name) {
            TextField(name,text:v).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
        }
    }
    private func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of:",",with:".")) }

    @ViewBuilder private func mappings(_ item: LinkedScene) -> some View {
        Section("从已选引用提取画稿") {
            choice("源布景",sources,$sourceSet)
            choice("源灯光",sources,$sourceLight)
            choice("本镜布景",local,$targetSet)
            choice("本镜灯光",local,$targetLight)
            field("渐变偏移（秒）",$offset)
            Text("以原比例放入本镜画框，偏移正数为延迟、负数为提前。不会隐藏引用组；仅作素材时，请在图层中自行关闭该组。")
                .font(.footnote).foregroundStyle(.secondary)
            Button("关联并替换两层画稿") {
                guard let a = sourceSet, let b = sourceLight, let c = targetSet, let d = targetLight,
                      let t = number(offset) else { failure = "请指定四个图层和有效的偏移量。"; return }
                pending = .bind(a,b,c,d,t)
            }.accessibilityIdentifier("references.plates.bind")
        }
        ForEach(item.plateList) { pair in
            Section("已关联 · 偏移 \(pair.offset) 秒") {
                Text(label(item.layers[pair.sourceSet]) + " → " + label(pair.targetSet))
                Text(label(item.layers[pair.sourceLight]) + " → " + label(pair.targetLight))
                Text("引用刷新时，本地改过的画稿会保留。还原将覆盖这两层本地画稿。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("从引用还原两层画稿",role:.destructive) { pending = .restore(pair) }
                    .accessibilityIdentifier("references.plates.restore." + pair.id.uuidString)
                Button("解除这对关联，保留画面") { pending = .detach(pair) }
                    .accessibilityIdentifier("references.plates.detach." + pair.id.uuidString)
            }
        }
    }

    private var lights: some View {
        Section("本镜径向照明") {
            choice("灯光层",local.filter { $0.art?.shapes.count == 1 },$targetLight)
            field("时刻（秒）",$seconds)
            field("灯心 X（0–1）",$x)
            field("灯心 Y（0–1）",$y)
            field("半径（0.001–4）",$radius)
            LabeledContent("颜色") {
                TextField("#RRGGBB",text:$hex).autocorrectionDisabled().textInputAutocapitalization(.characters)
                    .multilineTextAlignment(.trailing)
            }
            field("强度（0–1）",$gain)
            Text("仅适用于单个闭合填色形状，或已有的独立双色径向渐变。添加后可在渐变面板调整或删除键。修改关联灯光会成为本镜覆盖。")
                .font(.footnote).foregroundStyle(.secondary)
            Button("在指定时刻打键") {
                guard let id = targetLight, let t = number(seconds), let cx = number(x), let cy = number(y),
                      let r = number(radius), let g = number(gain) else { failure = "请选择灯光层并检查数值。"; return }
                pending = .light(id,t,Vec2(cx,cy),r,hex,g)
            }.accessibilityIdentifier("references.light.add")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let link { mappings(link) } else { lights }
            }
            .navigationTitle(link == nil ? "照明键" : "跨镜布景灯光")
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } } }
            .onAppear {
                guard epoch == nil else { return }
                epoch = vm.documentEpoch
                revision = vm.revision
                seconds = String(vm.currentTime)
                if let id = vm.selection.layerID, local.contains(where:{ $0.id == id }) { targetLight = id }
            }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
            .confirmationDialog("确认修改本镜画稿？",isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } }),
                                titleVisibility:.visible,presenting:pending) { action in
                Button(action.label) {
                    guard let epoch else { return }
                    do {
                        try vm.editPlate(action,epoch:epoch,revision:revision)
                        dismiss()
                    } catch { failure = error.localizedDescription }
                }.accessibilityIdentifier("references.plates.confirm")
                Button("取消",role:.cancel) {}
            } message: { _ in Text("不会改写来源文件、相机、曝光或变换轨。可以一步撤销。") }
            .alert("未修改画稿",isPresented:Binding(get:{ !failure.isEmpty },set:{ if !$0 { failure = "" } })) {
                Button("好") { failure = "" }
            } message: { Text(failure) }
        }
    }
}
