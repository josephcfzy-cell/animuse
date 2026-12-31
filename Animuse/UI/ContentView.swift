import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let animuse = UTType(exportedAs: "com.minis.animuse")
}

/// One persistent renderer per window. Opening a panel changes available
/// space and gesture ownership; it never presents another editor or Metal view.
struct ContentView: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.layoutDirection) private var readingDirection
    @State private var showRename = false
    @State private var renameText = ""
    @State private var preview: UIImage?
    @State private var artPreview: UIImage?
    @State private var pinchBase = 1.0
    @State private var pinching = false
    @State private var rotationBase = 0.0
    @State private var rotating = false
    @State private var panBase: AppModel.ViewState?

    let typing: Bool
    let locked: Bool
    let dismissKeyboard: () -> Void
    let openMore: () -> Void

    init(typing: Bool, locked: Bool, dismissKeyboard: @escaping () -> Void, openMore: @escaping () -> Void) {
        self.typing = typing
        self.locked = locked
        self.dismissKeyboard = dismissKeyboard
        self.openMore = openMore
    }

    private var inspecting: Bool { vm.showsToolDrawer && !typing && !vm.filmAgent.isRunning }

    var body: some View {
        GeometryReader { window in
            VStack(spacing: 0) {
                if window.size.height >= 132 || (!typing && !vm.filmAgent.isRunning) {
                    TopBar(showRename: $showRename, renameText: $renameText,
                           dismissKeyboard: dismissKeyboard, openMore: openMore)
                        .disabled(locked)
                }
                if inspecting && vm.deskLayout.showTools && window.size.height >= 275 {
                    ToolStrip().frame(maxWidth: 620).padding(.horizontal, 8).padding(.bottom, 4)
                        .disabled(locked)
                }
                canvasAndDrawer
            }
        }
        .background {
            DeskKeyShelf(active: inspecting && !locked && !showRename)
        }
        .sheet(isPresented:$vm.deskOpen) {
            EditorDeskSheet(book:vm.deskBook,live:vm.currentDeskLayout).environmentObject(vm)
        }
        .alert("重命名", isPresented: $showRename) {
            TextField("名称", text: $renameText)
            Button("确定") { vm.renameSelected(renameText) }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("取消", role: .cancel) {}
        } message: {
            Text("选中的骨骼 / 图层名称，未选中时为工程名")
        }
        .onChange(of: vm.filmAgent.canvasPreview, initial: true) { _, data in
            // Decode once per new milestone, not on each playhead tick.
            preview = data.flatMap { UIImage(data: $0) }
        }
        .onChange(of: vm.artStudioPreview, initial: true) { _, data in
            artPreview = data.flatMap { UIImage(data:$0) }
        }
        .onChange(of: inspecting) { _, _ in
            pinching = false; rotating = false; panBase = nil
        }
    }

    private var canvasAndDrawer: some View {
        GeometryReader { workspace in
            let size = workspace.size
            let edge = vm.currentDeskLayout.resolved(width: Double(size.width), height: Double(size.height))
            let side = edge != .bottom
            let dock = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            dock {
                framedStage.environment(\.layoutDirection, readingDirection)
                if inspecting && vm.deskLayout.showPanel {
                    PanelContainer(side: side, left: edge == .left, available: size,
                                   readingDirection: readingDirection)
                        .disabled(locked)
                }
            }
            .environment(\.layoutDirection, edge == .left ? .rightToLeft : .leftToRight)
            .frame(width: size.width, height: size.height)
        }
    }

    // Frame the viewport, not the project or exported pixels.
    // Geometry and gestures still use the actual content rectangle.
    private var framedStage: some View {
        stage
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.glassRim, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
    }

    private var stage: some View {
        GeometryReader { geo in
            ZStack {
                Checkerboard()
                MetalCanvas(renderer: vm.renderer)
                if let artStatus=vm.artStudioStatus {
                    Color.black
                    if let artPreview { Image(uiImage:artPreview).resizable().scaledToFit().accessibilityLabel("独立原画草稿预览") }
                    VStack { Spacer(); Text(artStatus).font(.caption).foregroundStyle(.white)
                        .padding(6).background(.black.opacity(0.75),in:Capsule()) }
                    .allowsHitTesting(false)
                } else if vm.filmAgent.isRunning, let preview {
                    Color.black
                    Image(uiImage: preview)
                        .resizable().scaledToFit()
                        .accessibilityLabel(Text(vm.filmAgent.inkStudy?.name ?? "制作中的画面"))
                        .accessibilityIdentifier("chat.agent.preview")
                    if let study = vm.filmAgent.inkStudy {
                        VStack {
                            Spacer()
                            Text(study.name).font(.caption).foregroundStyle(.white).padding(6)
                                .background(.black.opacity(0.75),in:Capsule())
                                .padding(4)
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                } else if inspecting {
                    CanvasOverlay(size: geo.size)
                        .accessibilityIdentifier("chat.canvas.edit")
                } else {
                    previewGestures(size: geo.size)
                }
            }
            .overlay(alignment: .top) {
                VStack(spacing: 6) {
                    if inspecting {
                        if vm.tool.isPaintTool {
                            ToolOptionsBar().frame(maxWidth: 740)
                        } else if vm.tool != .pan {
                            CanvasSnapMenu().padding(8).animuseGlass(cornerRadius:14)
                        }
                    }
                    if let err = vm.renderer?.setupError {
                        Text(err).font(.caption).foregroundStyle(Theme.red)
                            .padding(8).background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                            .allowsHitTesting(false)
                    }
                }.padding(6)
            }
            .allowsHitTesting(!locked)
            .disabled(locked)
            .clipped()
        }
    }

    private func previewGestures(size: CGSize) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { vm.fitView() }
            .onTapGesture { dismissKeyboard() }
            .accessibilityElement()
            .accessibilityLabel("动画预览")
            .accessibilityIdentifier("chat.canvas")
            .accessibilityAction(named: "适合画布") { vm.fitView() }
            .simultaneousGesture(MagnifyGesture()
                .onChanged { v in
                    if !pinching { pinching = true; pinchBase = vm.viewZoom }
                    vm.viewZoom = max(0.2, min(8, pinchBase * v.magnification))
                }
                .onEnded { _ in pinching = false })
            .simultaneousGesture(RotationGesture()
                .onChanged { r in
                    if !rotating { rotating = true; rotationBase = vm.viewRotation }
                    vm.viewRotation = rotationBase + Double(r.radians)
                }
                .onEnded { _ in rotating = false })
            .gesture(DragGesture(minimumDistance: 14)
                .onChanged { v in
                    if panBase == nil { panBase = vm.viewState(pose: vm.pose, size: size) }
                    guard let base = panBase else { return }
                    // Convert the displacement through the original inverse
                    // transform, including rotation, instead of only its scale.
                    let start = base.world(fromScreen: Vec2(v.startLocation.x, v.startLocation.y))
                    let end = base.world(fromScreen: Vec2(v.location.x, v.location.y))
                    vm.viewCenter = base.center + (start - end)
                }
                .onEnded { _ in panBase = nil })
    }
}

struct ToastView: View {
    var text: String
    var error: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: error ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(error ? Theme.red : Theme.accent)
                .accessibilityHidden(true)
            Text(text)
                .font(.footnote.weight(.medium))
                .multilineTextAlignment(.leading)
                .foregroundStyle(Theme.text)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .animuseGlass(cornerRadius: 16)
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }
}

private struct TopBar: View {
    @EnvironmentObject var vm: AppModel
    @Binding var showRename: Bool
    @Binding var renameText: String
    let dismissKeyboard: () -> Void
    let openMore: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            projectMenu.background(Theme.card, in: Capsule())
            Spacer(minLength: 0)
            editingControls.background(Theme.card, in: Capsule())
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .foregroundStyle(Theme.text)
    }

    private var projectMenu: some View {
        Menu {
            Button { dismissKeyboard(); vm.showChatProjects = true } label: {
                Label("我的工程", systemImage:"folder")
            }
            Button("新建空白工程") { vm.newDocument("blank") }
            Button {
                dismissKeyboard()
                switch vm.selection {
                case .bone(let id): renameText = vm.project.bone(id)?.name ?? vm.documentName
                case .layer(let id): renameText = vm.project.layer(id)?.name ?? vm.documentName
                case .none: renameText = vm.documentName
                }
                showRename = true
            } label: {
                Label(vm.selection == .none ? "重命名工程" : "重命名所选对象", systemImage: "pencil")
            }
            Divider()
            Button {
                dismissKeyboard()
                vm.chatImportKind = "document"
            } label: { Label("添加工程附件",systemImage:"paperclip") }
            .accessibilityIdentifier("chat.document.attach")
            Button("保存") { vm.saveCurrentDocument() }
            Button("保存副本到「文件」") { vm.saveProjectCopy() }
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(vm.documentName.isEmpty ? "Animuse" : vm.documentName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1).truncationMode(.middle)
                    if vm.showsToolDrawer {
                        Text(String(format: "%.2fs", vm.currentTime))
                            .font(.caption2.monospacedDigit()).lineLimit(1)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                Image(systemName: "chevron.down")
                    .font(.caption2.bold()).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("chat.document")
        .accessibilityHint("新建、重命名、打开或保存工程")
    }

    private var editingControls: some View {
        HStack(spacing: 0) {
            if vm.showsToolDrawer {
                Button { closeDrawer() } label: { icon("xmark") }
                    .accessibilityLabel("收起工具")
                    .accessibilityIdentifier("bubble.left.and.bubble.right")
                    .disabled(vm.inputActive || vm.isRecording)
            }
            Button { vm.dispatchDesk(.undo) } label: { icon("arrow.uturn.backward") }
                .disabled(!vm.history.canUndo || vm.chatBusy)
                .accessibilityIdentifier("chat.arrow.uturn.backward")
                .accessibilityLabel("撤销")
                .contextMenu { if let label = vm.history.undoLabel { Text("撤销：\(label)") } }
            if vm.history.canRedo {
                Button { vm.dispatchDesk(.redo) } label: { icon("arrow.uturn.forward") }
                    .disabled(vm.chatBusy)
                    .accessibilityIdentifier("chat.arrow.uturn.forward")
                    .accessibilityLabel("重做")
            }
            Button { vm.togglePlay() } label: {
                icon(vm.isPlaying ? "pause.fill" : "play.fill")
                    .foregroundStyle(Theme.accent)
            }
            .accessibilityLabel(vm.isPlaying ? "暂停" : "播放")
            .accessibilityIdentifier(vm.isPlaying ? "pause.fill" : "play.fill")
            Button(action: openMore) { icon("ellipsis") }
            .accessibilityLabel("更多")
        }
        .buttonStyle(.plain)
    }

    private func closeDrawer() {
        dismissKeyboard()
        vm.showsToolDrawer = false
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.body.weight(.semibold))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}


/// Mounted above the whole conversation, not inside the clipped Metal preview.
/// The background workspace is disabled while this menu is visible.
struct WorkspaceMoreMenu<ChatActions: View>: View {
    @EnvironmentObject var vm: AppModel
    @Binding var showTraceGuide: Bool
    @Binding var showCelSheet: Bool
    let close: () -> Void
    let dismissKeyboard: () -> Void
    let chatActions: ChatActions

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("更多").font(.headline).foregroundStyle(Theme.text)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.body.weight(.semibold))
                        .foregroundStyle(Theme.text).frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭菜单")
                .accessibilityIdentifier("chat.more.close")
            }
            .padding(.leading, 16).padding(.trailing, 6)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if vm.showsToolDrawer {
                        Button {
                            close()
                            dismissKeyboard()
                            vm.showsToolDrawer = false
                        } label: { Label("收起工具", systemImage: "xmark") }
                        .disabled(vm.inputActive || vm.isRecording)
                        editorCommands
                        Divider()
                        Menu("对话与制作") { chatActions }
                        Menu("画布与面板") { panelCommands }
                    } else {
                        chatActions
                        Divider()
                        panelCommands
                    }
                    Button { close(); vm.fitView() } label: {
                        Label("适合画布", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                }
                .buttonStyle(WorkspaceMenuRowStyle())
                .padding(8)
            }
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.stroke).allowsHitTesting(false) }
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .accessibilityIdentifier("chat.more.panel")
    }

    private var panelCommands: some View {
        Group {
            Menu {
                ForEach(Tool.allCases) { item in
                    Button {
                        close()
                        dismissKeyboard()
                        vm.pause()
                        vm.showsToolDrawer = true
                        vm.deskLayout.showTools = true
                        if let command = EditorDesk.Command(rawValue: item.rawValue) { close(); vm.dispatchDesk(command) }
                    } label: {
                        Label(item.title, systemImage:item.icon)
                    }.accessibilityIdentifier("chat.tool." + item.rawValue)
                }
            } label: {
                Label("画布工具", systemImage:"paintbrush")
            }
            ForEach(Panel.allCases) { item in
                Button {
                    close()
                    dismissKeyboard()
                    vm.pause()
                    vm.showsToolDrawer = true
                    if let command = EditorDesk.Command(rawValue: item.rawValue) { close(); vm.dispatchDesk(command) }
                } label: {
                    Label(item == .ai ? "动作与表演" : item.title, systemImage:item.icon)
                }.accessibilityIdentifier("chat.drawer." + item.rawValue)
            }
        }
    }

    @ViewBuilder private var editorCommands: some View {
        Button { close(); vm.dispatchDesk(.settings) } label: {
            Label("工作区与快捷键…",systemImage:"keyboard")
        }.accessibilityIdentifier("desk.open")
        Menu("显示与导航") {
            Button(vm.deskLayout.showPanel ? "收起面板" : "显示面板") { close(); vm.dispatchDesk(.hidePanel) }
            Button(vm.deskLayout.showTools ? "收起工具栏" : "显示工具栏") { close(); vm.dispatchDesk(.hideTools) }
            Button(vm.showBones ? "隐藏骨骼" : "显示骨骼") { close(); vm.dispatchDesk(.skeleton) }
            Divider()
            Button("上一色标键 · 全片") { close(); vm.dispatchDesk(.prevColor) }
            Button("下一色标键 · 全片") { close(); vm.dispatchDesk(.nextColor) }
        }
        Divider()
        Menu("编辑选区") {
            Button { close(); vm.copySelected(includeBones: true) } label: { Label("复制（含骨骼）", systemImage: "doc.on.doc") }
            Button { close(); vm.copySelected(includeBones: false) } label: { Label("只复制图层", systemImage: "doc.on.doc") }
            Button { close(); vm.paste() } label: { Label("粘贴", systemImage: "doc.on.clipboard") }
                .disabled(vm.clipboard.layers.isEmpty && vm.clipboard.bones.isEmpty)
            Button { close(); vm.duplicateSelected() } label: { Label("创建副本", systemImage: "plus.square.on.square") }
            Divider()
            Button { close(); vm.flipSelected() } label: { Label("水平翻转图层", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") }
            Button { close(); vm.swapPoseSides() } label: { Label("左右交换姿势", systemImage: "figure.arms.open") }
        }
        Button("逐帧画格…") { close(); vm.pause(); showCelSheet = true }
            .accessibilityIdentifier("cels.open")
        Menu("洋葱皮…") {
            Toggle("显示", isOn: $vm.onionSkin)
            Button("移位描摹…") { close(); vm.onionSkin = true; showTraceGuide = true }
                .accessibilityIdentifier("trace.open")
            Stepper("前后各 \(vm.onionFrames) 帧", value: $vm.onionFrames, in: 1...6)
            Picker("不透明度", selection: Binding(get: { vm.onionOpacity }, set: { vm.onionOpacity = $0 })) {
                Text("淡").tag(0.15); Text("中").tag(0.3); Text("浓").tag(0.5)
            }.pickerStyle(.segmented)
        }
        Menu("权重工具") {
            Button("平滑权重") { close(); vm.smoothWeights() }
            Button("左右镜像权重") { close(); vm.mirrorWeights() }
            Button("重置为自动权重") { close(); vm.resetWeightsAll() }
        }
        Button { close(); vm.cutoutSelected() } label: { Label("去背景（选中图像图层）", systemImage: "wand.and.rays") }
    }

}
private struct WorkspaceMenuRowStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? Theme.text : Theme.secondary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 10)
            .background(configuration.isPressed ? Theme.cardHighlight : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
    }
}

struct PanelContainer: View {
    @EnvironmentObject var vm: AppModel
    let side: Bool
    let left: Bool
    let available: CGSize
    let readingDirection: LayoutDirection
    @GestureState private var translation: CGSize = .zero

    // Keep the user's preferred bottom height independent of the sidebar
    // width. A keyboard or a temporary split-view size must not overwrite it.
    private var limits: ClosedRange<CGFloat> {
        if side {
            let upper = min(570, max(316, available.width * 0.56))
            return 316...upper
        }
        let height = max(0, available.height)
        // Even when a keyboard, narrow split view, or a transient reply
        // reduces the available working height, never cover the canvas.
        let reserved = min(160, max(height * 0.25, height - 168))
        let upper = min(600, height - reserved)
        return min(168, upper)...upper
    }

    private func bounded(_ value: CGFloat) -> CGFloat {
        min(limits.upperBound, max(limits.lowerBound, value))
    }

    private var baseline: CGFloat { bounded(side ? CGFloat(vm.deskLayout.width) : CGFloat(vm.panelHeight)) }

    private func extent(_ drag: CGSize) -> CGFloat {
        bounded(baseline - (side ? (left ? -drag.width : drag.width) : drag.height))
    }

    private func saveExtent(_ value: CGFloat) {
        if side { vm.deskLayout.width = Int(bounded(value).rounded()) }
        else { vm.panelHeight = Double(bounded(value)) }
    }

    var body: some View {
        let layout = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let size = extent(translation)
        layout {
            resizeHandle
            VStack(spacing: 0) {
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                tabBar
            }
            .environment(\.layoutDirection,readingDirection)
        }
        .frame(width: side ? size : nil, height: side ? nil : size)
        .background(Theme.panelBackdrop)
        .overlay {
            Rectangle().strokeBorder(Theme.stroke, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .clipped()
    }

    private var resizeHandle: some View {
        Capsule()
            .fill(Theme.secondary.opacity(0.64))
            .frame(width: side ? 4 : 36, height: side ? 36 : 4)
            .frame(maxWidth: side ? nil : .infinity, maxHeight: side ? .infinity : nil)
            .frame(width: side ? 22 : nil, height: side ? nil : 24)
            .contentShape(Rectangle())
            // DragGesture.translation is cumulative. Apply it to the start
            // size once, not to the already changed panel on every event.
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .updating($translation) { value, offset, _ in offset = value.translation }
                .onEnded { value in saveExtent(extent(value.translation)) })
            .accessibilityElement()
            .accessibilityLabel(side ? "面板宽度" : "面板高度")
            .accessibilityValue("\(Int(baseline)) 点")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: saveExtent(baseline + 44)
                case .decrement: saveExtent(baseline - 44)
                @unknown default: break
                }
            }
    }

    private var tabBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(vm.deskLayout.tabs.compactMap { Panel(rawValue:$0.rawValue) }) { p in
                        Button { vm.panel = p } label: {
                            EditorChoiceLabel(title: p.title, icon: p.icon, selected: vm.panel == p,
                                              count: Panel.allCases.count)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(p.title)
                        .accessibilityAddTraits(vm.panel == p ? .isSelected : [])
                        .accessibilityIdentifier("panel.\(p.rawValue)")
                        .id(p.id)
                    }
                }
            }
            .onAppear { proxy.scrollTo(vm.panel.id, anchor: .center) }
            .onChange(of: vm.panel) { _, panel in proxy.scrollTo(panel.id) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(3)
        .animuseGlass(cornerRadius: 24)
        .frame(maxWidth: 620)
        .padding(6)
    }
}
