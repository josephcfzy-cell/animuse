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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var readingDirection

    var body: some View {
        GeometryReader { window in
            let wide = window.size.width >= 836
            let header = wide ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 6))
            VStack(spacing: 0) {
                header {
                    TopBar(showOpen: $showOpen, showRename: $showRename, renameText: $renameText,
                           showDocs: $showDocs, narrow: window.size.width < 372)
                    if vm.deskLayout.showTools {
                        ToolStrip()
                            .frame(width: wide ? min(536, window.size.width * 0.46) : nil)
                            .frame(maxWidth: wide ? nil : 620)
                    }
                }
                .padding(6)
                .background(Theme.panel)

                GeometryReader { workspace in
                    let size = workspace.size
                    // AnyLayout moves the existing Metal view and panel. Do not
                    // instantiate a new renderer on rotation or iPad window resize.
                    // Even on iPad, give the time ruler and tracks the full width.
                    let edge = vm.currentDeskLayout.resolved(width:Double(size.width),height:Double(size.height))
                    let side = edge != .bottom
                    let dock = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                    dock {
                        stage.environment(\.layoutDirection,readingDirection)
                        if vm.deskLayout.showPanel {
                            PanelContainer(side:side, left:edge == .left, available:size, readingDirection:readingDirection)
                        }
                    }
                    .environment(\.layoutDirection,edge == .left ? .rightToLeft : .leftToRight)
                    .frame(width: size.width, height: size.height)
                }
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .background { DeskKeyShelf(active:!showOpen && !showDocs && !showRename) }
        .sheet(isPresented:$vm.deskOpen) {
            EditorDeskSheet(book:vm.deskBook,live:vm.currentDeskLayout).environmentObject(vm)
        }
        .tint(Theme.accent)
        .fileImporter(isPresented: $showOpen, allowedContentTypes: [UTType.animuse, .json], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { vm.openProject(from: url) }
        }
        .modifier(StudioReviewPresenter(advanced: true))
        .sheet(isPresented: $showDocs) { DocumentSheet() }
        .task { await vm.runPreviewIfRequested() }
        .alert("重命名", isPresented: $showRename) {
            TextField("名称", text: $renameText)
            Button("确定") { vm.renameSelected(renameText) }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("取消", role: .cancel) {}
        } message: {
            Text("选中的骨骼 / 图层名称，未选中时为工程名")
        }
    }

    private var stage: some View {
        GeometryReader { geo in
            ZStack {
                Checkerboard()
                MetalCanvas(renderer: vm.renderer)
                CanvasOverlay(size: geo.size)
            }
            .overlay(alignment: .top) {
                VStack(spacing: 6) {
                    if vm.tool.isPaintTool {
                        ToolOptionsBar().frame(maxWidth: 740)
                    } else if vm.tool != .pan {
                        CanvasSnapMenu().padding(8).animuseGlass(cornerRadius:14)
                    }
                    if let err = vm.renderer?.setupError {
                        Text(err).font(.caption).foregroundStyle(Theme.red)
                            .padding(8).background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                            .allowsHitTesting(false)
                    }
                }
                .padding(6)
            }
            .overlay(alignment: .bottom) {
                if let toast = vm.toast {
                    ToastView(text: toast, error: vm.toastIsError)
                        .padding(.horizontal, 16).padding(.bottom, 10)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: vm.toast)
            .clipped()
        }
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
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }
}

struct TopBar: View {
    @EnvironmentObject var vm: AppModel
    @State private var showTraceGuide = false
    @State private var showCelSheet = false
    @Binding var showOpen: Bool
    @Binding var showRename: Bool
    @Binding var renameText: String
    @Binding var showDocs: Bool

    let narrow: Bool

    var body: some View {
        AnimuseGlassGroup(spacing: 4) {
            let layout = narrow ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                projectControls.animuseGlass()
                editingControls.animuseGlass()
            }
        }
        .sheet(isPresented: $showTraceGuide) { TraceGuideSheet().environmentObject(vm) }
        .sheet(isPresented: $showCelSheet) { CelExposureSheet().environmentObject(vm) }
        .foregroundStyle(Theme.text)
        .contentShape(Rectangle())
        // Preserve the shortcut for leaving advanced mode.
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if v.translation.height > 90 && abs(v.translation.width) < 80 { vm.showAdvanced = false; vm.play() }
        })
    }

    private var projectControls: some View {
        HStack(spacing: 0) {
            Button { vm.showAdvanced = false; vm.play() } label: {
                icon("bubble.left.and.bubble.right")
            }
            .accessibilityLabel("返回对话")
            .accessibilityIdentifier("bubble.left.and.bubble.right")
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
                icon("folder")
            }
            .accessibilityHint("新建、打开、导入或保存工程")
            Button {
                switch vm.selection {
                case .bone(let id): renameText = vm.project.bone(id)?.name ?? vm.documentName
                case .layer(let id): renameText = vm.project.layer(id)?.name ?? vm.documentName
                case .none: renameText = vm.documentName
                }
                showRename = true
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(vm.documentName)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1).truncationMode(.middle)
                    Text(String(format: "%.1fs", vm.currentTime))
                        .font(.caption2.monospacedDigit())
                        .lineLimit(1).foregroundStyle(Theme.secondary)
                }
                .minimumScaleFactor(0.75)
                .frame(minWidth: 40, maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("重命名所选骨骼、图层或当前工程")
            .padding(.trailing, 4)
        }
    }

    private var editingControls: some View {
        HStack(spacing: 0) {
            Button { vm.dispatchDesk(.undo) } label: { icon("arrow.uturn.backward") }
                .disabled(!vm.history.canUndo)
                .accessibilityLabel("撤销")
                .contextMenu { if let l = vm.history.undoLabel { Text("撤销：\(l)") } }
            Button { vm.dispatchDesk(.redo) } label: { icon("arrow.uturn.forward") }
                .disabled(!vm.history.canRedo)
                .accessibilityLabel("重做")
            Menu {
                Button { vm.dispatchDesk(.settings) } label: {
                    Label("工作区与快捷键…",systemImage:"keyboard")
                }.accessibilityIdentifier("desk.open")
                Menu("显示与导航") {
                    Button(vm.deskLayout.showPanel ? "收起面板" : "显示面板") { vm.dispatchDesk(.hidePanel) }
                    Button(vm.deskLayout.showTools ? "收起工具栏" : "显示工具栏") { vm.dispatchDesk(.hideTools) }
                    Button(vm.showBones ? "隐藏骨骼" : "显示骨骼") { vm.dispatchDesk(.skeleton) }
                    Divider()
                    Button("上一色标键 · 全片") { vm.dispatchDesk(.prevColor) }
                    Button("下一色标键 · 全片") { vm.dispatchDesk(.nextColor) }
                }
                Divider()
                Button { vm.copySelected(includeBones: true) } label: { Label("复制（含骨骼）", systemImage: "doc.on.doc") }
                Button { vm.copySelected(includeBones: false) } label: { Label("只复制图层", systemImage: "doc.on.doc") }
                Button { vm.paste() } label: { Label("粘贴", systemImage: "doc.on.clipboard") }
                    .disabled(vm.clipboard.layers.isEmpty && vm.clipboard.bones.isEmpty)
                Button { vm.duplicateSelected() } label: { Label("创建副本", systemImage: "plus.square.on.square") }
                Divider()
                Button { vm.flipSelected() } label: { Label("水平翻转图层", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") }
                Button { vm.swapPoseSides() } label: { Label("左右交换姿势", systemImage: "figure.arms.open") }
                Divider()
                Button("逐帧画格…") { vm.pause(); showCelSheet = true }
                    .accessibilityIdentifier("cels.open")
                Menu("洋葱皮…") {
                    Toggle("显示", isOn: $vm.onionSkin)
                    Button("移位描摹…") { vm.onionSkin = true; showTraceGuide = true }
                        .accessibilityIdentifier("trace.open")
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
                icon("ellipsis.circle")
            }
            .accessibilityLabel("更多")
            Divider().frame(height: 20)
            Button { vm.fitView() } label: { icon("arrow.up.left.and.arrow.down.right") }
                .accessibilityLabel("适合画布")
            Button { vm.togglePlay() } label: {
                icon(vm.isPlaying ? "pause.fill" : "play.fill")
                    .foregroundStyle(Color.black)
                    .background(Circle().fill(Theme.accent).frame(width: 36, height: 36))
            }
            .accessibilityLabel(vm.isPlaying ? "暂停" : "播放")
            .accessibilityIdentifier(vm.isPlaying ? "pause.fill" : "play.fill")
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.body)
            .frame(width: 44, height: 44)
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
        let reserved = min(160, max(0, height - 168))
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
        .background(Theme.panel)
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
