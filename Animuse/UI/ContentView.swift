import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

extension UTType {
    static let animuse = UTType(exportedAs: "com.minis.animuse")
}

struct ContentView: View {
    @EnvironmentObject var vm: AppModel
    @State private var showOpen = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var showDocs = false

    var body: some View {
        VStack(spacing: 0) {
            TopBar(showOpen: $showOpen, showRename: $showRename, renameText: $renameText, showDocs: $showDocs)
            ToolStrip()
            GeometryReader { geo in
                ZStack {
                    Checkerboard()
                    MetalCanvas(renderer: vm.renderer)
                    CanvasOverlay(size: geo.size)
                    VStack {
                        if vm.tool.isPaintTool { ToolOptionsBar().padding(.top, 6) }
                        if let err = vm.renderer?.setupError {
                            Text(err).font(.caption).foregroundStyle(Theme.red)
                                .padding(8).background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                        }
                        Spacer()
                        if let toast = vm.toast {
                            ToastView(text: toast, error: vm.toastIsError)
                                .padding(.horizontal, 24).padding(.bottom, 10)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: vm.toast)
                }
                .clipped()
            }
            PanelContainer()
        }
        .background(Theme.background.ignoresSafeArea())
        .tint(Theme.accent)
        .fileImporter(isPresented: $showOpen, allowedContentTypes: [UTType.animuse, .json], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { vm.openProject(from: url) }
        }
        .sheet(isPresented: $showDocs) { DocumentSheet() }
        .task { await vm.runPreviewIfRequested() }
        .alert("重命名", isPresented: $showRename) {
            TextField("名称", text: $renameText)
            Button("确定") { vm.renameSelected(renameText) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("选中的骨骼 / 图层名称，未选中时为工程名")
        }
    }
}

struct ToastView: View {
    var text: String
    var error: Bool
    var body: some View {
        Text(text)
            .font(.footnote)
            .multilineTextAlignment(.center)
            .foregroundStyle(.black)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background((error ? Theme.red : Theme.accent).opacity(0.95), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct TopBar: View {
    @EnvironmentObject var vm: AppModel
    @Binding var showOpen: Bool
    @Binding var showRename: Bool
    @Binding var renameText: String
    @Binding var showDocs: Bool

    var body: some View {
        HStack(spacing: 6) {
            Button { vm.showAdvanced = false; vm.play() } label: {
                Image(systemName: "bubble.left.and.bubble.right").font(.body).frame(width: 28, height: 32)
            }
            .accessibilityLabel("返回对话")
            Menu {
                Button { vm.showAdvanced = false; vm.play() } label: { Label("返回对话", systemImage: "bubble.left.and.bubble.right") }
                Divider()
                Menu("从模板新建") {
                    ForEach(SceneTemplates.all(), id: \.id) { t in
                        Button(t.name) { vm.newDocumentFromTemplate(t.id) }
                    }
                }
                Menu("新建工程") {
                    Button("Blob 角色 (演示动画)") { vm.newDocument("blob") }
                    Button("Robot 角色") { vm.newDocument("robot") }
                    Button("Cat 角色") { vm.newDocument("cat") }
                    Divider()
                    Button("空白画布") { vm.newDocument("blank") }
                }
                Button("工程列表…") { showDocs = true }
                Divider()
                Button("导入 .animuse …") { showOpen = true }
                Button("保存") { vm.saveCurrentDocument() }
                Button("保存副本到「文件」") { vm.saveProjectCopy() }
            } label: {
                Image(systemName: "folder").font(.body).frame(width: 30, height: 32)
            }
            Button {
                renameText = vm.documentName
                showRename = true
            } label: {
                Text(vm.documentName).font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.7).layoutPriority(-1)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 4)
            Button { vm.undo() } label: { Image(systemName: "arrow.uturn.backward").font(.body).frame(width: 28, height: 32) }
                .disabled(!vm.history.canUndo).keyboardShortcut("z", modifiers: .command)
                .contextMenu { if let l = vm.history.undoLabel { Text("撤销：\(l)") } }
            Button { vm.redo() } label: { Image(systemName: "arrow.uturn.forward").font(.body).frame(width: 28, height: 32) }
                .disabled(!vm.history.canRedo).keyboardShortcut("z", modifiers: [.command, .shift])
            Menu {
                Button { vm.copySelected(includeBones: true) } label: { Label("复制（含骨骼）", systemImage: "doc.on.doc") }
                    .keyboardShortcut("c", modifiers: .command)
                Button { vm.copySelected(includeBones: false) } label: { Label("只复制图层", systemImage: "doc.on.doc") }
                Button { vm.paste() } label: { Label("粘贴", systemImage: "doc.on.clipboard") }
                    .keyboardShortcut("v", modifiers: .command).disabled(vm.clipboard.layers.isEmpty && vm.clipboard.bones.isEmpty)
                Button { vm.duplicateSelected() } label: { Label("创建副本", systemImage: "plus.square.on.square") }
                    .keyboardShortcut("d", modifiers: .command)
                Divider()
                Button { vm.flipSelected() } label: { Label("水平翻转图层", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") }
                Button { vm.swapPoseSides() } label: { Label("左右交换姿势", systemImage: "figure.arms.open") }
                Divider()
                Menu("洋葱皮…") {
                    Toggle("显示", isOn: $vm.onionSkin)
                    Stepper("前后各 \(vm.onionFrames) 帧", value: $vm.onionFrames, in: 1...6)
                    Picker("不透明度", selection: Binding(get: { vm.onionOpacity }, set: { vm.onionOpacity = $0 })) {
                        Text("淡").tag(0.15); Text("中").tag(0.3); Text("浓").tag(0.5)
                    }.pickerStyle(.segmented)
                }
                Menu("权重工具") {
                    Button("平滑权重") { vm.smoothWeights() }
                    Button("左右镜像权重") { vm.mirrorWeights() }
                    Button("重置为自动权重") { vm.resetWeightsAll() }
                }
                Button { vm.cutoutSelected() } label: { Label("去背景（选中图像图层）", systemImage: "wand.and.rays") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.body).frame(width: 28, height: 32)
            }
            Button { vm.onionSkin.toggle() } label: {
                Image(systemName: "circle.circle").font(.body).frame(width: 28, height: 32)
                    .foregroundStyle(vm.onionSkin ? Theme.accent : Theme.secondary)
            }
            Button { vm.fitView() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.body).frame(width: 30, height: 32) }
            Button { vm.togglePlay() } label: {
                Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill").font(.body).frame(width: 30, height: 32)
            }
            Text(String(format: "%.1fs", vm.currentTime)).monospacedDigit().font(.caption).foregroundStyle(Theme.secondary).frame(width: 46, alignment: .trailing).minimumScaleFactor(0.8)
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Theme.panel)
        .contentShape(Rectangle())
        // Swipe down on the top bar to leave Advanced mode as well.
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if v.translation.height > 90 && abs(v.translation.width) < 80 { vm.showAdvanced = false; vm.play() }
        })
    }

}

struct PanelContainer: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Theme.secondary.opacity(0.45))
                .frame(width: 36, height: 4)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
                .gesture(DragGesture().onChanged { v in
                    vm.panelHeight = min(600, max(160, vm.panelHeight - v.translation.height))
                })
            Group {
                switch vm.panel {
                case .ai: AIPanel()
                case .layers: LayersPanel()
                case .bones: BonesPanel()
                case .props: PropertiesPanel()
                case .timeline: TimelinePanel()
                case .export: ExportPanel()
                }
            }
            .frame(height: max(90, vm.panelHeight - 54))
            tabBar
        }
        .background(Theme.panel)
        .overlay(Rectangle().fill(Theme.stroke).frame(height: 1), alignment: .top)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(Panel.allCases) { p in
                Button { vm.panel = p } label: {
                    VStack(spacing: 3) {
                        Image(systemName: p.icon).font(.footnote)
                        Text(p.title).font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(vm.panel == p ? Theme.accent : Theme.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Theme.panel)
    }
}
