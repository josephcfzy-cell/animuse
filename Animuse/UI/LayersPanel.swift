import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct LayersPanel: View {
    @EnvironmentObject var vm: AppModel
    @State private var photoItem: PhotosPickerItem?
    @State private var renameTarget: Layer?
    @State private var renameText = ""
    @State private var showText = false
    @State private var showSVG = false
    @State private var inputText = ""
    @State private var showPSD = false
    @State private var showSequence = false
    @State private var showReplace = false
    @State private var showVideo = false
    @State private var replacing: Asset?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Label2(text: "图层 · 点击选中，眼睛开关显示")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Menu {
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
                    Button("添加文字…") { inputText = ""; showText = true }
                    Button("导入 SVG / 路径数据…") { inputText = ""; showSVG = true }
                    Divider()
                    Button("导入 PSD（分层）…") { showPSD = true }
                    Button("导入图片序列（逐帧）…") { showSequence = true }
                    Button("为未绑定图层自动搭骨架") { vm.autoRigLooseParts() }
                    Button("单图自动绑骨（识别四肢）") { vm.autoRigImage() }
                    Button("布料网格绑骨 3×3（风+碰撞+自碰撞）") { vm.clothRigSelected() }
                    Button("可撕裂布料（拉伸过度会撕开）") { vm.clothRigSelected(tear: 8) }
                } label: {
                    Image(systemName: "plus").frame(width: 34, height: 32)
                }
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "photo.badge.plus").frame(width: 34, height: 32)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            List {
                ForEach(vm.project.sortedLayers) { layer in
                    row(layer)
                }
            }
            .listStyle(.plain)
            assetsSection.padding(.horizontal, 12).padding(.vertical, 6)
            .scrollContentBackground(.hidden)
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    await MainActor.run { vm.addImageLayer(image: img, name: "image") }
                }
                photoItem = nil
            }
        }
        .fileImporter(isPresented: $showPSD, allowedContentTypes: [UTType(filenameExtension: "psd") ?? .data], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { vm.importPSD(from: url) }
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

    private func icon(_ layer: Layer) -> String {
        switch layer.kind {
        case .image: return "photo"
        case .vector: return "scribble.variable"
        case .group: return "folder"
        case .switchLayer: return "arrow.triangle.2.circlepath"
        case .text: return "textformat"
        case .particle: return "sparkles"
        }
    }

    private func row(_ layer: Layer) -> some View {
        let depth = vm.project.depth(of: layer)
        let selected = vm.selection.layerID == layer.id
        let isActiveChild: Bool = {
            guard let pid = layer.parentID, let parent = vm.project.layer(pid), parent.kind == .switchLayer else { return true }
            return vm.pose.activeSwitchChild(parent)?.id == layer.id
        }()
        return HStack(spacing: 8) {
            Text("").frame(width: CGFloat(depth) * 14, height: 1)
            Image(systemName: icon(layer)).foregroundStyle(layer.kind == .switchLayer ? Theme.purple : Theme.blue).frame(width: 20)
            Text(layer.name).font(.subheadline).foregroundStyle(layer.visible && isActiveChild ? Theme.text : Theme.secondary)
                .lineLimit(1)
            if layer.kind == .switchLayer, let idx = vm.pose.activeChild[layer.id], let child = vm.project.layer(idx) {
                Text(child.name).font(.caption2).foregroundStyle(Theme.accent).lineLimit(1)
            }
            if !layer.boundBoneIDs.isEmpty {
                Image(systemName: "bone").font(.caption2).foregroundStyle(Theme.green)
            }
            Spacer()
            if vm.selection.layerID == layer.id || depth == 0 {
                Button { vm.moveLayer(layer.id, up: true) } label: { Image(systemName: "chevron.up").font(.caption) }.buttonStyle(.plain).foregroundStyle(Theme.secondary)
                Button { vm.moveLayer(layer.id, up: false) } label: { Image(systemName: "chevron.down").font(.caption) }.buttonStyle(.plain).foregroundStyle(Theme.secondary)
            }
            Button { vm.toggleLayerVisibility(layer.id) } label: {
                Image(systemName: layer.visible ? "eye" : "eye.slash").frame(width: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(layer.visible ? Theme.text : Theme.secondary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
        .background(selected ? Theme.accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(layer.name)
        .accessibilityIdentifier("layer." + layer.name)
        .onTapGesture { vm.selectLayer(layer.id) }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { vm.selectLayer(layer.id); vm.deleteSelected() } label: { Label("删除", systemImage: "trash") }
            Button { renameText = layer.name; renameTarget = layer } label: { Label("重命名", systemImage: "pencil") }.tint(Theme.blue)
        }
        .contextMenu {
            Button { vm.selectLayer(layer.id); vm.copySelected(includeBones: true) } label: { Label("复制（含骨骼）", systemImage: "doc.on.doc") }
            Button { vm.selectLayer(layer.id); vm.paste() } label: { Label("粘贴到上方", systemImage: "doc.on.clipboard") }
            Button { vm.selectLayer(layer.id); vm.duplicateSelected() } label: { Label("创建副本", systemImage: "plus.square.on.square") }
            Divider()
            Button { vm.selectLayer(layer.id); vm.flipSelected() } label: { Label("水平翻转", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") }
            if layer.kind == .image {
                Button { vm.selectLayer(layer.id); vm.cutoutSelected() } label: { Label("去背景", systemImage: "wand.and.rays") }
                Button { vm.selectLayer(layer.id); vm.autoRigImage() } label: { Label("单图自动绑骨", systemImage: "figure.dress.line.vertical.figure") }
            }
            Divider()
            Menu("混合模式") {
                ForEach(BlendMode.allCases, id: \.self) { m in
                    Button { vm.selectLayer(layer.id); vm.setBlend(m == .normal ? nil : m) } label: {
                        if (layer.blendMode ?? .normal) == m { Label(m.displayName, systemImage: "checkmark") } else { Text(m.displayName) }
                    }
                }
            }
            Menu("用这个图层做蒙版…") {
                ForEach(vm.project.sortedLayers.filter { $0.isRenderable && $0.id != layer.id }) { target in
                    Button(target.name) {
                        vm.selectLayer(target.id)
                        vm.setMask(layer.id)
                    }
                }
                if vm.project.layers.contains(where: { $0.maskLayerID == layer.id }) {
                    Button("取消所有引用", role: .destructive) {
                        vm.mutate(label: "取消蒙版") { p in for i in p.layers.indices where p.layers[i].maskLayerID == layer.id { p.layers[i].maskLayerID = nil } }
                    }
                }
            }
            if layer.maskLayerID != nil {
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
