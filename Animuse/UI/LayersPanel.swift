import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct LayersPanel: View {
    @EnvironmentObject var vm: AppModel
    @State private var photoItem: PhotosPickerItem?
    @State private var animatedOnly = false
    @State private var showComps = false
    @State private var renameTarget: Layer?
    @State private var renameText = ""
    @State private var showText = false
    @State private var showSVG = false
    @State private var geometryDraft: GeometryDraft?
    @State private var outlineDraft: VectorOutlineSheet.Draft?
    @State private var inputText = ""
    @State private var showEXR = false
    @State private var exrEpoch: UUID?
    @State private var exrRevision: Int?
    @State private var showSequence = false
    @State private var showMeshStage = false
    @State private var showStageLanes = false
    @State private var showTracking = false
    @State private var showReplace = false
    @State private var showVideo = false
    private struct MovieDraft: Identifiable {
        let id = UUID()
        let epoch: UUID
        let revision: Int
    }
    @State private var movieDraft: MovieDraft?
    @State private var movieRequest: (MovieDraft,StudioMedia.Request)?

    @State private var replacing: Asset?
    @State private var groupPick = false
    @State private var picked = [UUID]()
    @State private var primaryPick: UUID?
    @State private var showBatch = false
    @State private var marquee: LayerMarquee.Session?
    @State private var patchLayer: Layer?
    @State private var pinLayer: Layer?
    @State private var rigidBindLayer: Layer?
    @State private var pathFollower: Layer?
    @State private var showProductionFinder = false
    @State private var productionDraft: ProductionDraft?

    private struct GeometryDraft: Identifiable {
        let id = UUID()
        let project: Project
        let document: UUID
        let revision: Int
    }

    private struct ProductionDraft: Identifiable {
        let id = UUID()
        var layers: [UUID]
        var title: String
        var value: LayerProduction?
        var epoch: UUID
        var revision: Int
    }

    private func openProduction(_ layers: [UUID]) {
        guard !layers.isEmpty else { return }
        let first = vm.project.layer(layers[0])
        productionDraft = ProductionDraft(layers: layers,
            title: layers.count == 1 ? first?.name ?? "图层" : "替换所选 \(layers.count) 个图层",
            value: layers.count == 1 ? first?.production : nil,
            epoch: vm.documentEpoch, revision: vm.revision)
    }

    private func startPSD(_ request:StudioMedia.Request) {
        let note = vm.presentStudioHandoff(request.action,inChat:false)
        if vm.pendingStudioHandoff == nil { vm.showToast(note,error:true) }
    }

    @ViewBuilder private var branchPasteButtons: some View {
        if let snapshot = vm.branchClipboard {
            Text(snapshot.summary)
            Button("原位粘贴分支") { vm.pasteBranch() }
                .accessibilityIdentifier("layers.branch.paste")
            Button("偏移粘贴（右下 40 点）") { vm.pasteBranch(offset:Vec2(40,40)) }
            Button("镜像粘贴分支") { vm.pasteBranch(mirrored:true) }
                .accessibilityIdentifier("layers.branch.mirrorPaste")
            Button("清空分支剪贴板",role:.destructive) { vm.branchClipboard = nil }
        } else { Text("请先复制顶层图层或组") }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if vm.project.canRestoreLayerComp {
                    Button("组合预览 · 还原") {
                        do { try vm.editLayerComp(.restore) }
                        catch { vm.showToast(error.localizedDescription, error: true) }
                    }
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("layers.restoreComp")
                } else {
                    Label2(text: "图层 · 点眼睛切换显隐")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Menu {
                    Button("查找制作图层…") { showProductionFinder = true }
                        .accessibilityIdentifier("production.find.open")
                    if groupPick && !picked.isEmpty {
                        Button("批量标注所选图层…") { openProduction(picked) }
                        if let primaryPick, vm.canvasSnap != .off {
                            Button("按主选对齐画布网格或角度…") {
                                do { try vm.alignLayersToCanvas(picked,primary:primaryPick) }
                                catch { vm.showToast(error.localizedDescription,error:true) }
                            }.accessibilityIdentifier("canvas.snap.group")
                        }
                    } else if let current = vm.selection.layerID {
                        Button("编辑当前图层标注…") { openProduction([current]) }
                    }
                } label: {
                    Image(systemName: "magnifyingglass").frame(width: 32, height: 32)
                }.accessibilityLabel("制作图层管理").accessibilityIdentifier("production.menu")
                Button { toggleGroup() } label: {
                    Image(systemName: groupPick ? "checkmark.square.fill" : "checkmark.square")
                        .frame(width: 34, height: 32)
                        .foregroundStyle(groupPick ? Theme.accent : Theme.secondary)
                }.buttonStyle(.plain)
                    .accessibilityLabel(groupPick ? "退出多选" : "多选图层")
                    .accessibilityIdentifier("layers.batch.toggle")
                Button { showComps = true } label: {
                    Image(systemName: vm.project.canRestoreLayerComp ? "square.3.layers.3d.top.filled" : "square.3.layers.3d")
                        .frame(width: 34, height: 32)
                        .foregroundStyle(vm.project.canRestoreLayerComp ? Theme.accent : Theme.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("图层组合")
                .accessibilityIdentifier("layers.comps")
                Button { animatedOnly.toggle() } label: {
                    Image(systemName: animatedOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .frame(width: 34, height: 32)
                        .foregroundStyle(animatedOnly ? Theme.accent : Theme.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(animatedOnly ? "显示所有图层" : "仅显示动画图层")
                .accessibilityIdentifier("layers.filterAnimated")
                Menu {
                    if vm.branchClipboard != nil {
                        Menu("粘贴分支（当前窗口）") { branchPasteButtons }
                    }
                    Menu("添加角色") {
                        Button("Blob") { vm.addCharacter(CharacterSpec(preset: .blob, position: Vec2(vm.project.canvasWidth / 2, vm.project.canvasHeight * 0.78))) }
                        Button("Robot") { vm.addCharacter(CharacterSpec(preset: .robot, position: Vec2(vm.project.canvasWidth / 2, vm.project.canvasHeight * 0.78))) }
                        Button("Cat") { vm.addCharacter(CharacterSpec(preset: .cat, position: Vec2(vm.project.canvasWidth / 2, vm.project.canvasHeight * 0.78))) }
                    }
                    Menu("添加道具") {
                        ForEach(PropFactory.names, id: \.self) { n in
                            Button(PropFactory.labels[n] ?? n) { vm.addProp(n) }
                        }
                    }
                    Menu("添加粒子") {
                        Button("雨") { vm.addParticles("rain") }
                        Button("雪") { vm.addParticles("snow") }
                        Button("星星") { vm.addParticles("stars") }
                        Button("彩纸") { vm.addParticles("confetti") }
                        Button("气泡") { vm.addParticles("bubbles") }
                        Button("爱心") { vm.addParticles("hearts") }
                        Button("萤火") { vm.addParticles("fireflies") }
                    }
                    Button("绘制几何形状…") {
                        geometryDraft = GeometryDraft(project: vm.project, document: vm.documentEpoch, revision: vm.revision)
                    }
                        .accessibilityIdentifier("geometry.open")
                    Button("添加文字…") { inputText = ""; showText = true }
                    Button("导入 SVG / 路径数据…") { inputText = ""; showSVG = true }
                    Divider()
                    Button("专用图层 · 骨骼 / 音频 / 视频 / 注记 / 三维…") {
                        vm.selectLayer(nil); showStageLanes = true
                    }.accessibilityIdentifier("stage.open")
                    Button("三维网格 · OBJ / 矢量挤出…") { showMeshStage = true }
                        .accessibilityIdentifier("mesh.open")
                    Button("导入 PSD（分层）…") { startPSD(.init(.psd)) }
                        .accessibilityIdentifier("layers.importPSD")
                    if !StudioMedia.psdBatches(in:vm.project).isEmpty {
                        Menu("刷新 PSD 图稿") {
                            ForEach(StudioMedia.psdBatches(in:vm.project).indices,id:\.self) { i in
                                Button("第 \(i+1) 批…") { startPSD(.init(.psdUpdate,i+1)) }
                            }
                        }.accessibilityIdentifier("layers.refreshPSD")
                        Menu("合并 PSD 图层") {
                            ForEach(StudioMedia.psdBatches(in:vm.project).indices,id:\.self) { i in
                                Button("第 \(i+1) 批 · 新增与排序…") { startPSD(.init(.psdMerge,i+1)) }
                            }
                        }.accessibilityIdentifier("layers.mergePSD")
                        Menu("合并 PSD 并归档移除层") {
                            ForEach(StudioMedia.psdBatches(in:vm.project).indices,id:\.self) { i in
                                Button("第 \(i+1) 批 · 保留在隐藏组…") { startPSD(.init(.psdArchive,i+1)) }
                            }
                        }.accessibilityIdentifier("layers.archivePSD")
                    }
                    Button("导入 EXR（转为 8 位 sRGB 图层）…") {
                        exrEpoch = vm.documentEpoch
                        exrRevision = vm.revision
                        showEXR = true
                    }
                    .accessibilityIdentifier("layers.importEXR")
                    Button("导入图片序列（逐帧）…") { showSequence = true }
                    Button("电影片段 · 导入原声 / 重剪 / 倒放…") {
                        vm.pause()
                        movieRequest = nil
                        movieDraft = MovieDraft(epoch:vm.documentEpoch,revision:vm.revision)
                    }.accessibilityIdentifier("layers.movie")
                    Button("导入视频抽帧作参考…") { showVideo = true }
                    Button("运动跟踪与稳像…") { showTracking = true }
                        .accessibilityIdentifier("tracking.open")
                    Button("为未绑定图层自动搭骨架") { vm.autoRigLooseParts() }
                    Button("单图自动绑骨（识别四肢）") { vm.autoRigImage() }
                    Button("布料网格绑骨 3×3（风+碰撞+自碰撞）") { vm.clothRigSelected() }
                    Button("可撕裂布料（拉伸过度会撕开）") { vm.clothRigSelected(tear: 8) }
                } label: {
                    Image(systemName: "plus").frame(width: 34, height: 32)
                }
                .accessibilityLabel("添加")
                .accessibilityIdentifier("layers.add")
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "photo.badge.plus").frame(width: 34, height: 32)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            if groupPick { batchControls }
            let index = animatedOnly ? AnimatedLayerIndex(vm.project) : nil
            let visible = vm.project.sortedLayers.filter { index?.listed.contains($0.id) ?? true }
            List {
                if visible.isEmpty, animatedOnly {
                    Text("尚无动画图层").font(.footnote).foregroundStyle(Theme.secondary)
                }
                ForEach(visible) { layer in
                    row(layer, contextOnly: index.map { !$0.authored.contains(layer.id) } ?? false)
                }
            }
            .listStyle(.plain)
            assetsSection.padding(.horizontal, 12).padding(.vertical, 6)
            .scrollContentBackground(.hidden)
        }
        .sheet(item: $outlineDraft) { source in
            VectorOutlineSheet(source: source)
        }
        .sheet(item: $geometryDraft) { source in
            GeometryPresetSheet(project: source.project, document: source.document, revision: source.revision)
        }
        .sheet(isPresented: $showProductionFinder) {
            LayerProductionFinder { id in
                animatedOnly = false
                if groupPick { toggleGroup() }
                vm.selectLayer(id)
            }
        }
        .sheet(item: $productionDraft) { source in
            LayerProductionEditSheet(ids: source.layers, title: source.title, initial: source.value,
                                     epoch: source.epoch, revision: source.revision)
        }
        .sheet(item: $pathFollower) { target in
            PathFollowSheet(layerID: target.id).environmentObject(vm)
        }
        .sheet(item:$rigidBindLayer) { target in
            RigidBindSheet(layerID:target.id).environmentObject(vm)
        }
        .sheet(item: $pinLayer) { target in
            LocalRigSheet(layerID:target.id).environmentObject(vm)
        }
        .sheet(item: $patchLayer) { target in
            JointPatchSheet(layerID: target.id).environmentObject(vm)
        }
        .fullScreenCover(item:$marquee) { draft in
            LayerMarqueeSheet(draft) { selection in
                picked = selection.ids; primaryPick = selection.main
            }.environmentObject(vm)
        }
        .sheet(isPresented: $showBatch) {
            if let primaryPick {
                LayerBatchSheet(ids:picked,primary:primaryPick).environmentObject(vm)
            }
        }
        .onChange(of:vm.documentEpoch) { _,_ in groupPick = false; picked = []; primaryPick = nil }
        .onChange(of:vm.project.layers.map(\.id)) { _,all in
            let available = Set(all)
            picked.removeAll { !available.contains($0) }
            if let primaryPick, !available.contains(primaryPick) { self.primaryPick = picked.last }
        }
        .sheet(isPresented: $showStageLanes) {
            StageLanesSheet(initialID: vm.selection.layerID).environmentObject(vm)
        }
        .sheet(isPresented: $showMeshStage) {
            MeshStageSheet().environmentObject(vm)
        }
        .sheet(item:$movieDraft,onDismiss:{
            guard let (token,request) = movieRequest else { return }
            movieRequest = nil
            guard vm.documentEpoch == token.epoch, vm.revision == token.revision else {
                vm.showToast("工程已变化，请重新设置片段。",error:true); return
            }
            let note = vm.presentStudioHandoff(request.action,inChat:false)
            if vm.pendingStudioHandoff == nil { vm.showToast(note,error:true) }
        }) { draft in
            MovieCutSheet(epoch:draft.epoch,revision:draft.revision) { request in
                movieRequest = (draft,request)
            }.environmentObject(vm)
        }
        .sheet(isPresented: $showTracking) {
            MotionTrackingSheet().environmentObject(vm)
        }
        .sheet(isPresented: $showComps) {
            LayerCompsSheet().environmentObject(vm)
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            let epoch = vm.documentEpoch
            Task { @MainActor in
                let data = try? await item.loadTransferable(type: Data.self)
                guard photoItem == item else { return }
                photoItem = nil
                guard vm.documentEpoch == epoch, !Task.isCancelled else { return }
                if let data, let img = UIImage(data: data) {
                    let stamp = await Task.detached(priority: .utility) { PortableMediaFiles.imported(data) }.value
                    guard vm.documentEpoch == epoch, !Task.isCancelled else { return }
                    vm.addImageLayer(image: img, name: "image", stamp: stamp)
                } else {
                    vm.showToast("无法读取选择的照片", error: true)
                }
            }
        }
        .fileImporter(isPresented: $showEXR, allowedContentTypes: [UTType(filenameExtension: "exr") ?? .data],
                      allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            Task { @MainActor in
                guard vm.documentEpoch == exrEpoch, vm.revision == exrRevision else {
                    vm.showToast("工程已改变，请重新选择 EXR。", error: true)
                    return
                }
                await vm.importEXR(from: url)
            }
        }
        .fileImporter(isPresented: $showSequence, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { vm.importSequence(urls: urls, hold: 2) }
        }
        .alert("添加文字", isPresented: $showText) {
            TextField("内容", text: $inputText)
            Button("添加") { if !inputText.isEmpty { vm.addText(inputText) } }
            Button("取消", role: .cancel) {}
        }
        .alert("导入 SVG", isPresented: $showSVG) {
            TextField("<svg …> 或 M0 0 L40 0 L40 40 Z", text: $inputText)
            Button("导入") { if !inputText.isEmpty { vm.addSVGLayer(svg: inputText) } }
            Button("取消", role: .cancel) {}
        } message: { Text("支持 path d 数据、circle、rect、polygon 与 transform") }
        .alert("重命名图层", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("名称", text: $renameText)
            Button("确定") {
                if let t = renameTarget, let i = vm.project.layerIndex(t.id) {
                    let name = renameText.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { vm.mutate { $0.layers[i].name = name } }
                }
                renameTarget = nil
            }
            Button("取消", role: .cancel) { renameTarget = nil }
        }
    }

    private var batchControls: some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                Button("画布框选") {
                    vm.pause()
                    do {
                        let pick = try LayerMarquee.Pick(picked,main:primaryPick)
                        marquee = try LayerMarquee.Session(project:vm.project,epoch:vm.documentEpoch,
                                                            revision:vm.revision,time:vm.currentTime,pick:pick)
                    } catch { vm.showToast(error.localizedDescription,error:true) }
                }.accessibilityIdentifier("layers.batch.marquee")
                Text("已选 \(picked.count) · 星标为主选").font(.caption)
                Spacer()
                ComposePickedButton(members:picked) { toggleGroup() }
                Menu("显隐") {
                    Button("显示选中图层") { setPicked(visible: true) }
                    Button("隐藏选中图层") { setPicked(visible: false) }
                }.disabled(picked.count < 2)
                Button("变换…") { vm.pause(); showBatch = true }
                    .disabled(picked.count < 2 || primaryPick == nil)
                    .accessibilityIdentifier("layers.batch.transform")
            }.padding(.horizontal,12).padding(.vertical,4)
        }
    }
    private func toggleGroup() {
        groupPick.toggle()
        guard groupPick, let existing = vm.selection.layerID else {
            picked = []; primaryPick = nil; return
        }
        picked = [existing]; primaryPick = existing
    }

    private func choose(_ id: UUID) {
        if let i = picked.firstIndex(of:id) {
            picked.remove(at:i)
            if primaryPick == id { primaryPick = picked.last }
        } else if picked.count < 64 {
            picked.append(id)
            if primaryPick == nil { primaryPick = id }
        }
        if let primaryPick { vm.selectLayer(primaryPick) }
    }

    private func setPicked(visible: Bool) {
        do { try vm.setSelectedLayersVisible(ids:picked,visible:visible) }
        catch { vm.showToast(error.localizedDescription,error:true) }
    }

    private func icon(_ layer: Layer) -> String {
        if let lane = layer.stageLane { return lane.kind.icon }
        switch layer.kind {
        case .image: return "photo"
        case .vector: return "scribble.variable"
        case .group: return "folder"
        case .switchLayer: return "arrow.triangle.2.circlepath"
        case .text: return "textformat"
        case .particle: return "sparkles"
        }
    }

    private func row(_ layer: Layer, contextOnly: Bool = false) -> some View {
        let depth = vm.project.depth(of: layer)
        let selected = groupPick ? picked.contains(layer.id) : vm.selection.layerID == layer.id
        let isActiveChild: Bool = {
            guard let pid = layer.parentID, let parent = vm.project.layer(pid), parent.kind == .switchLayer else { return true }
            return vm.pose.activeSwitchChild(parent)?.id == layer.id
        }()
        return HStack(spacing: 8) {
            if groupPick {
                Image(systemName:selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.accent : Theme.secondary)
                    .frame(width:18)
            }
            Text("").frame(width: CGFloat(depth) * 14, height: 1)
            Image(systemName: icon(layer)).foregroundStyle(layer.kind == .switchLayer ? Theme.purple : Theme.blue).frame(width: 20)
            Text(layer.name).font(.subheadline).foregroundStyle(layer.visible && isActiveChild && !contextOnly ? Theme.text : Theme.secondary)
                .lineLimit(1)
            if let badge = layer.production?.color {
                Circle().fill(badge.swatch).frame(width: 8, height: 8)
                    .accessibilityLabel("制作色标：\(badge.title)")
            }
            if layer.production?.note.isEmpty == false {
                Image(systemName: "note.text").font(.caption2).foregroundStyle(Theme.secondary)
                    .accessibilityLabel("有制作注释")
            }
            if contextOnly {
                Text("上级").font(.caption2).foregroundStyle(.secondary)
            }
            if layer.kind == .switchLayer, let idx = vm.pose.activeChild[layer.id], let child = vm.project.layer(idx) {
                Text(child.name).font(.caption2).foregroundStyle(Theme.accent).lineLimit(1)
            }
            if layer.pathFollow != nil {
                Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                    .font(.caption2).foregroundStyle(Theme.accent).accessibilityLabel("沿路径运动")
            }
            if !layer.boundBoneIDs.isEmpty {
                Image(systemName: "bone").font(.caption2).foregroundStyle(Theme.green)
            }
            Spacer()
            if groupPick && selected {
                Button {
                    primaryPick = layer.id
                    vm.selectLayer(layer.id)
                } label: {
                    Image(systemName:primaryPick == layer.id ? "star.fill" : "star").foregroundStyle(Theme.accent)
                }.buttonStyle(.borderless).accessibilityLabel(primaryPick == layer.id ? "主选图层" : "设为主选")
                    .accessibilityIdentifier("layers.batch.primary." + layer.name)
            }
            if !groupPick && (vm.selection.layerID == layer.id || depth == 0) {
                Button { vm.moveLayer(layer.id, up: true) } label: { Image(systemName: "chevron.up").font(.caption) }.buttonStyle(.plain).foregroundStyle(Theme.secondary)
                Button { vm.moveLayer(layer.id, up: false) } label: { Image(systemName: "chevron.down").font(.caption) }.buttonStyle(.plain).foregroundStyle(Theme.secondary)
            }
            if layer.stageLane?.clip != nil {
                let muted = StageLanes.isMuted(layer, in: vm.project)
                Button {
                    do { try vm.editStageLane(.muted(layer: layer.id, muted: !muted)) }
                    catch { vm.showToast(error.localizedDescription, error: true) }
                } label: {
                    Image(systemName: muted ? "speaker.slash" : "speaker.wave.2").frame(width: 28)
                }.buttonStyle(.plain).accessibilityLabel(muted ? "取消静音" : "片段静音")
            } else {
                Button { vm.toggleLayerVisibility(layer.id) } label: {
                    Image(systemName: layer.visible ? "eye" : "eye.slash").frame(width: 28)
                }
                .buttonStyle(.plain)
                .foregroundStyle(layer.visible ? Theme.text : Theme.secondary)
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
        .background(selected ? Theme.accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(layer.name)
        .accessibilityIdentifier("layer." + layer.name)
        .onTapGesture {
            if groupPick { choose(layer.id) } else { vm.selectLayer(layer.id) }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !groupPick {
                Button(role: .destructive) { vm.selectLayer(layer.id); vm.deleteSelected() } label: { Label("删除", systemImage: "trash") }
                Button { renameText = layer.name; renameTarget = layer } label: { Label("重命名", systemImage: "pencil") }.tint(Theme.blue)
            }
        }
        .contextMenu {
            if layer.kind == .vector, layer.art?.shapes.isEmpty == false {
                Button("编辑形状描边…", systemImage: "pencil.line") {
                    outlineDraft = .init(layer: layer, epoch: vm.documentEpoch, revision: vm.revision)
                }.accessibilityIdentifier("outline.open")
            }
            Button { openProduction([layer.id]) } label: {
                Label("制作标签、注释和颜色…", systemImage: "tag")
            }.accessibilityIdentifier("production.edit.open")
            if let lane = layer.stageLane {
                Button("编辑\(lane.kind.title)图层…") {
                    vm.selectLayer(layer.id); showStageLanes = true
                }.accessibilityIdentifier("stage.edit")
            }
            if layer.stageLane == nil && layer.jointPatch == nil {
                Button { vm.pause(); pathFollower = layer } label: {
                    Label(layer.pathFollow == nil ? "沿路径运动…" : "编辑路径跟随…", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                }.accessibilityIdentifier("pathFollow.open")
            }
            if (layer.kind == .vector || layer.kind == .image) && layer.jointPatch == nil && !layer.hasPointRig &&
                !vm.project.bones.isEmpty && (layer.skinBaseIDs.isEmpty || layer.hasPoseOffsets) {
                Button { vm.pause(); rigidBindLayer = layer } label: {
                    Label("姿态偏移绑定…",systemImage:"link.circle")
                }.accessibilityIdentifier("rigidBind.open")
            }
            if (layer.kind == .vector || layer.kind == .image) && !layer.hasPointRig && layer.jointPatch == nil && !layer.hasCurvers {
                Button { vm.pause(); pinLayer = layer } label: {
                    Label("创建局部针骨…", systemImage: "pin.circle")
                }
                .accessibilityIdentifier("localRig.pin.open")
            }
            if layer.kind == .vector, !vm.project.bones.isEmpty {
                Button { vm.pause(); patchLayer = layer } label: {
                    Label(layer.jointPatch == nil ? "新增关节缝补图层…" : "编辑关节缝补…", systemImage: "circle.lefthalf.filled")
                }
                .accessibilityIdentifier("layers.patch.open")
            }
            Button { vm.selectLayer(layer.id); vm.copySelected(includeBones: true) } label: { Label("复制（含骨骼）", systemImage: "doc.on.doc") }
            Button { vm.selectLayer(layer.id); vm.paste() } label: { Label("粘贴到上方", systemImage: "doc.on.clipboard") }
            Button { vm.selectLayer(layer.id); vm.duplicateSelected() } label: { Label("创建副本", systemImage: "plus.square.on.square") }
            Menu("分支剪贴板（当前窗口）") {
                if layer.parentID == nil {
                    Button("复制分支（绑定和动作快照）") { vm.copyBranch(layer.id) }
                        .accessibilityIdentifier("layers.branch.copy")
                    Button("水平镜像分支（保留原画）") { vm.mirrorBranch(layer.id) }
                        .accessibilityIdentifier("layers.branch.flip")
                }
                branchPasteButtons
            }
            Divider()
            Button { vm.selectLayer(layer.id); vm.flipSelected() } label: { Label("水平翻转", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") }
            if MotionTracking.isSequence(layer) {
                Button { vm.selectLayer(layer.id); showTracking = true } label: {
                    Label("运动跟踪与稳像…", systemImage: "scope")
                }
            }
            if layer.kind == .image {
                Button { vm.selectLayer(layer.id); vm.cutoutSelected() } label: { Label("去背景", systemImage: "wand.and.rays") }
                Button { vm.selectLayer(layer.id); vm.autoRigImage() } label: { Label("单图自动绑骨", systemImage: "figure.dress.line.vertical.figure") }
            }
            Divider()
            if layer.kind == .group && layer.stageLane == nil {
                Button(layer.isolatedGroup == true ? "恢复穿透" : "隔离合成") {
                    let active = layer.isolatedGroup != true
                    vm.selectLayer(layer.id)
                    vm.setGroupComposite(id:layer.id,isolated:active,blend:active ? layer.blendMode ?? .normal : .normal)
                }
            }
            Menu("混合模式") {
                ForEach(BlendMode.allCases, id: \.self) { m in
                    Button { vm.selectLayer(layer.id); vm.setBlend(m == .normal ? nil : m) } label: {
                        if (layer.blendMode ?? .normal) == m { Label(m.displayName, systemImage: "checkmark") } else { Text(m.displayName) }
                    }
                }
            }
            Menu("用这个图层做蒙版…") {
                ForEach(vm.project.sortedLayers.filter { ($0.isRenderable || $0.isolatedGroup == true) && $0.id != layer.id && $0.jointPatch == nil }) { target in
                    Button(target.name) {
                        vm.selectLayer(target.id)
                        vm.setMask(layer.id)
                    }
                }
                if vm.project.layers.contains(where: { $0.maskStencils.contains(where: { $0.source == layer.id }) && $0.jointPatch == nil }) {
                    Button("取消所有引用", role: .destructive) {
                        vm.mutate(label:"取消蒙版",coalesce:0) { p in
                            let linked = Set(p.linkedSceneList.flatMap { $0.layers.values })
                            for i in p.layers.indices where p.layers[i].jointPatch == nil && !linked.contains(p.layers[i].id) {
                                p.layers[i].remapStencils { $0 == layer.id ? nil : $0 }
                            }
                        }
                    }
                }
            }
            if layer.maskLayerID != nil && layer.jointPatch == nil {
                Button("移除蒙版", role: .destructive) { vm.selectLayer(layer.id); vm.setMask(nil) }
            }
        }
    }

    // MARK: Assets

    private var assetsSection: some View {
        DisclosureGroup("素材（\(vm.project.assets.count) 个，\(ByteCountFormatter.string(fromByteCount: Int64(vm.project.assets.reduce(0) { $0 + ($1.pngBase64.count * 3 / 4) }), countStyle: .file)))") {
            if vm.project.assets.isEmpty {
                Label2(text: "还没有素材。导入图片、PSD 或视频后在这里管理。")
            }
            ForEach(vm.project.assets, id: \.id) { asset in
                HStack(spacing: 8) {
                    if let cg = VectorRasterizer.image(fromBase64: asset.pngBase64) {
                        Image(uiImage: UIImage(cgImage: cg)).resizable().scaledToFit().frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 6))
                    } else {
                        Image(systemName: "photo").frame(width: 34, height: 34)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(asset.name).font(.caption).lineLimit(1)
                        Text("\(ByteCountFormatter.string(fromByteCount: Int64(asset.pngBase64.count * 3 / 4), countStyle: .file)) · 用于 \(vm.assetUsage(asset)) 个图层")
                            .font(.caption2).foregroundStyle(vm.assetUsage(asset) == 0 ? Theme.accent : Theme.secondary)
                    }
                    Spacer()
                    Button { replacing = asset; showReplace = true } label: { Image(systemName: "arrow.2.squarepath") }.buttonStyle(.bordered)
                    Button { vm.compressAsset(asset) } label: { Image(systemName: "arrow.down.right.and.arrow.up.left") }.buttonStyle(.bordered)
                }
            }
            HStack {
                Button("清理未使用") { vm.deleteUnusedAssets() }.font(.caption).buttonStyle(.bordered)
                Spacer()
                Button { showVideo = true } label: { Label("导入视频抽帧作参考…", systemImage: "video") }.font(.caption).buttonStyle(.bordered)
            }
        }
        .tint(Theme.accent)
        .fileImporter(isPresented: $showReplace, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first, let asset = replacing {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) { vm.replaceAsset(asset, withImage: data) }
            }
        }
        .fileImporter(isPresented: $showVideo, allowedContentTypes: [.movie, .video], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { vm.importVideoFrames(from: url, everyNth: 2, maxFrames: 90) }
        }
    }
}
