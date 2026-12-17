import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct StudioHandoffPresenter: ViewModifier {
    @EnvironmentObject var vm: AppModel

    func body(content: Content) -> some View {
        let presentedID = vm.pendingStudioHandoff?.id
        content.sheet(item: Binding<StudioHandoff?>(
            get: { vm.pendingStudioHandoff },
            set: { next in
                if next == nil, let current = vm.pendingStudioHandoff, current.id == presentedID {
                    vm.finishStudioHandoff(current, confirm: false)
                }
            }
        )) { handoff in
            StudioHandoffSheet(handoff: handoff).environmentObject(vm).interactiveDismissDisabled()
        }.onChange(of: vm.documentEpoch) { _, epoch in
            if let handoff = vm.pendingStudioHandoff, handoff.epoch != epoch { vm.pendingStudioHandoff = nil }
        }.modifier(FileDeskDeliveryPresenter())
    }
}

private struct StudioHandoffSheet: View {
    @EnvironmentObject var vm: AppModel
    let handoff: StudioHandoff
    @State private var importing = false
    @State private var opened = false
    @State private var readError = false
    @State private var plateURL: URL?
    private var valid: Bool { handoff.matches(epoch: vm.documentEpoch, revision: vm.revision) }

    private var readOnly: Bool {
        switch handoff.kind {
        case .picture, .inspection, .renderPlan: return true
        default: return false
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch handoff.kind {
                case .files(let item): FileDeskApproval(handoff:handoff,proposal:item)
                case .media(let item): StudioMediaApproval(handoff:handoff,request:item)
                case let .command(command,selected,time,copy):
                    VStack(alignment:.leading,spacing:16) {
                        Text(command.title).font(.title2.bold())
                        Text(vm.project.name + " · " + String(format:"%.3f 秒",time))
                        if let id = selected.layerID, let layer = vm.project.layer(id) { Text("选中图层 " + layer.name) }
                        if let id = selected.boneID, let i = vm.project.boneIndex(id) { Text("选中骨骼 " + vm.project.bones[i].name) }
                        if let copy { Text("内部剪贴板包含 \(copy.layers.count) 层、\(copy.bones.count) 根骨骼。") }
                        if command == .export { Text("此命令只切换到导出面板。") }
                        if command == .save { Text("将当前工程写入本机工程库。") }
                        Button("确认执行「" + command.title + "」") { vm.finishStudioHandoff(handoff,confirm:true) }
                            .buttonStyle(.borderedProminent).accessibilityIdentifier("studioCommand.confirm")
                            .disabled(!valid || selected != vm.selection || time != vm.currentTime || (copy != nil && copy != vm.clipboard))
                    }.padding().navigationTitle("本机编辑命令")
                case .viewport(let proposal):
                    VStack(alignment:.leading,spacing:16) {
                        Text(verbatim:proposal.explanation).monospacedDigit()
                        if !valid || !vm.viewportReady(proposal) {
                            Text("播放头或视图已改变，请取消后重试。").foregroundStyle(.red)
                        }
                        Button("应用本机预览设置") { vm.finishStudioHandoff(handoff,confirm:true) }
                            .accessibilityIdentifier("studioViewport.confirm")
                            .buttonStyle(.borderedProminent)
                            .disabled(!valid || !vm.viewportReady(proposal))
                    }.padding().navigationTitle("播放头与观察设置")
                case .trace(let proposal):
                    ScrollView {
                        VStack(alignment:.leading,spacing:16) {
                            Text(verbatim:proposal.explanation).monospacedDigit()
                            if !valid || !vm.traceReady(proposal) {
                                Text("参考设置、选择或播放头已改变，请取消后重试。").foregroundStyle(.red)
                            }
                            Button("确认更改描摹参考") { vm.finishStudioHandoff(handoff,confirm:true) }
                                .accessibilityIdentifier("studioTrace.confirm")
                                .buttonStyle(.borderedProminent)
                                .disabled(!valid || !vm.traceReady(proposal))
                        }.frame(maxWidth:.infinity,alignment:.leading).padding()
                    }.navigationTitle("本机描摹预演")
                case .desk(let proposal):
                    ScrollView {
                        VStack(alignment:.leading,spacing:16) {
                            Text(verbatim:proposal.explanation)
                            if !valid || vm.deskBook != proposal.base || vm.currentDeskLayout != proposal.live {
                                Text("设置或工程已经改变，请取消后重试。").foregroundStyle(.red)
                            }
                            Button("确认更改工作区") { vm.finishStudioHandoff(handoff,confirm:true) }
                                .accessibilityIdentifier("studioDesk.confirm")
                                .buttonStyle(.borderedProminent)
                                .disabled(!valid || vm.deskBook != proposal.base || vm.currentDeskLayout != proposal.live)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding()
                    }.navigationTitle("本机工作区预演")
                case .studioRun(let approval): StudioRunApproval(approval:approval,handoff:handoff)
                case .renderPlan(let plan): RenderManifestExport(plan:plan, valid:valid)
                case .picture(let request): PictureQCSheet(handoff:handoff,request:request)
                case .pictureNotes(let draft):
                    List {
                        PictureNoteRows(draft:draft,clock:vm.project.frameClock)
                        Button("确认写入复核标记") { vm.finishStudioHandoff(handoff,confirm:true) }
                            .buttonStyle(.borderedProminent).disabled(!valid)
                            .accessibilityIdentifier("pictureNotes.confirm")
                    }.navigationTitle("预览复核标记")
                case .inspection(let text):
                    ScrollView {
                        Text(verbatim: text)
                            .accessibilityIdentifier("studioInspect.text")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding()
                    }
                    .navigationTitle("本机检查")
                case .proResMovie(let o, let count):
                    VStack(alignment:.leading,spacing:16) {
                        Text("ProRes 4444 MOV · Alpha · \(vm.project.frameClock.display) fps · \(count) 帧")
                        Text(o.includeProResAudio ? "带工程当前已发布的音轨 · 48 kHz 双声道 PCM。" : "静音。不读取音轨。")
                        Text("确认后只写入本机，不上传或自动分享。").font(.caption)
                        Button("确认导出 ProRes") { vm.finishStudioHandoff(handoff,confirm:true) }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("studioProRes.confirm")
                            .disabled(!valid || vm.renderQueue.isRunning || vm.exportTask != nil)
                    }.padding().navigationTitle("确认透明电影")
                case .web(let o, let count):
                    VStack(alignment:.leading,spacing:16) {
                        Text("按工程帧率 \(vm.project.frameClock.display) fps 导出 \(count) 个有效画格，不抽帧。")
                        Text(o.includeAudio ? "带当前已发布的工程声轨。" : "无声网页。")
                        Text("只写入本机。网页可能含可编辑图层数据；不会上传或分享。").font(.caption)
                        Button("确认逐帧导出") { vm.finishStudioHandoff(handoff,confirm:true) }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("studioWeb.confirm")
                            .disabled(!valid || vm.renderQueue.isRunning || vm.exportTask != nil)
                    }.padding().navigationTitle("确认逐帧网页")
                case .sequence(let o, let passes):
                    sequence(o, passes: passes).navigationTitle(o.format == .mp4 ? "确认 MP4 导出" : o.format.isAnimated ? "确认动图导出" :
                        (o.format == .psd ? "确认分层 PSD" : (o.singlePNG ? "确认单帧 PNG" : "确认序列导出")))
                case .copyFrame(let job):
                    RenderedFrameCopySheet(handoff:handoff, job:job).id(handoff.id)
                case .frames(let request):
                    if let recipe = StudioStereoRecipe.decode(request) {
                        stereoReview(recipe)
                    } else {
                      VStack(alignment: .leading, spacing: 18) {
                        Text(request.explanation)
                        if !valid { Text("工程已更改，请取消后重新发送。").foregroundStyle(.red) }
                        Button("打开输出设置") { if valid { opened = true } }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("studioTool.open.frames")
                            .disabled(!valid || vm.renderQueue.isRunning || vm.exportTask != nil)
                      }
                      .padding()
                      .navigationTitle("确认图像范围")
                      .sheet(isPresented: $opened, onDismiss: {
                          vm.finishStudioHandoff(handoff, confirm: false)
                      }) {
                          FrameDeliverySheet(request: request, source: handoff)
                              .environmentObject(vm)
                      }
                    }
                case .tool(let tool):
                    VStack(alignment: .leading, spacing: 18) {
                        Text(tool.explanation)
                        if let reason = unmet(tool) { Text(reason).foregroundStyle(.orange) }
                        else if tool.focus == .bone, let name = vm.selectedBone?.name { Text("骨骼 · " + name) }
                        else if tool.focus != .none, let name = vm.selectedLayer?.name { Text("图层 · " + name) }
                        if !valid { Text("工程已更改，请取消后重新发送。").foregroundStyle(.red) }
                        Button((tool == .fbx || tool == .fbxArt || tool == .glbActions || tool == .glbRigActions || tool == .glbMorphs || tool == .glbMorphActions ? "确认生成" : "打开") + tool.title) { if valid { opened = true } }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("studioTool.open." + tool.rawValue)
                            .disabled(!valid || unmet(tool) != nil)
                    }
                    .padding()
                    .navigationTitle(tool.title)
                    .sheet(isPresented: $opened, onDismiss: {
                        vm.finishStudioHandoff(handoff, confirm: false)
                    }) { destination(tool).environmentObject(vm) }
                case .importEXR:
                    VStack(spacing: 18) {
                        Text("选择一张 EXR 图片，导入为 8 位 sRGB 图层。超范围颜色会裁切，源文件不变。不会将图片发送给模型。")
                        if readError { Text("文件不可用，请重新选择。").foregroundStyle(.red) }
                        Button("选择 EXR 文件") { importing = true }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("studioImport.choose")
                            .disabled(!valid)
                    }
                    .padding()
                    .navigationTitle("导入 EXR")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if case .studioRun = handoff.kind {
                        // Its own observed toolbar distinguishes cancel, stop and done.
                        EmptyView()
                    } else if readOnly {
                        Button("完成") { vm.finishStudioHandoff(handoff, confirm: false) }
                            .accessibilityIdentifier("studioInspect.done")
                    } else {
                        Button("取消") { vm.finishStudioHandoff(handoff, confirm: false) }
                            .accessibilityIdentifier("studioExport.cancel")
                    }
                }
            }
        }.fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "exr") ?? .data]) { result in
            if case .success(let url) = result {
                if case .sequence(let recipe, _) = handoff.kind, recipe.requiresEXRBackplate {
                    guard url.isFileURL, url.pathExtension.lowercased() == "exr" else {
                        readError = true; plateURL = nil; return
                    }
                    readError = false; plateURL = url
                } else {
                    vm.finishStudioHandoff(handoff, confirm: true, selectedFile: url)
                }
            } else { readError = true }
        }
    }

    @ViewBuilder private func stereoReview(_ recipe:StudioStereoRecipe) -> some View {
        if valid, let (job,plan) = try? recipe.production(in:vm.project) {
            VStack(alignment:.leading,spacing:16) {
                Text("立体 TIFF · ZIP · \(job.settings.layout.title)").font(.title2)
                Text("\(job.standard.title) · \(plan.numerator)/\(plan.denominator) fps · \(plan.width) × \(plan.height)")
                Text("第 \(recipe.first) 到 \(recipe.last) 帧（含末帧） · \(plan.images) 张")
                    .accessibilityIdentifier("studioStereo.range")
                Text(job.transparent ? "透明底 · 直通 Alpha" : "保留工程背景 · 直通 Alpha")
                Text(job.channels ? "合成图及 R/G/B/A 分通道" : "合成图，不另拆通道")
                Text("眼距 \(job.settings.baselineMM) mm · 会聚 \(job.settings.convergenceM) m · " +
                     (job.settings.swapEyes ? "左右眼已交换" : "左右眼顺序不变"))
                Text("无声。确认后才在本机生成 ZIP；不修改工程或自动分享。").font(.caption)
                Button("确认导出立体 TIFF") { vm.finishStudioHandoff(handoff,confirm:true) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("studioStereo.confirm")
                    .disabled(vm.renderQueue.isRunning || vm.exportTask != nil || vm.isRecording || vm.filmInstallationInProgress)
            }.padding().navigationTitle("确认立体通道包")
        } else {
            Text("工程或立体摄影机已变化，请取消后重新发送。").padding()
        }
    }

    private var cursor:Int {
        let end = max(0,(vm.project.frameClock.count(seconds:vm.project.duration) ?? 1)-1)
        return min(end,max(0,Int(exactly:floor(vm.currentTime*vm.project.frameRate+1e-7)) ?? 0))
    }
    private func unmet(_ tool:StudioTool) -> String? {
        if (tool == .glbMorphs || tool == .glbMorphActions) && !vm.project.layers.contains(where: GLBExport.hasMorphSource) { return "请先设置矢量逐点动画、智能修形或三角笼变形。" }
        if (tool == .glbActions || tool == .glbRigActions || tool == .glbMorphActions) && vm.project.actionList.isEmpty { return "请先保存本地动作，或单独发送「打开 GLB 交付」。" }
        if (tool == .fbx || tool == .glbRigActions) && vm.project.bones.isEmpty { return "请先添加骨骼，或改用贴图动画。" }
        if (tool == .fbx || tool == .fbxArt || tool == .glbActions || tool == .glbRigActions || tool == .glbMorphs || tool == .glbMorphActions) && (vm.renderQueue.isRunning || vm.exportTask != nil) { return "请先等待当前导出完成。" }
        switch tool.focus {
        case .vector:
            guard let l = vm.selectedLayer, l.kind == .vector, l.art?.isEmpty == false else { return "请先选择有画稿的矢量层。" }
        case .layer: if vm.selectedLayer == nil { return "请先选中目标图层。" }
        case .bone: if vm.selectedBone == nil { return "请先选中目标骨骼。" }
        case .none: break
        }
        return nil
    }
    @ViewBuilder private func destination(_ tool: StudioTool) -> some View {
        switch tool {
        case .master: FilmMasterSheet(project:vm.project, epoch:vm.documentEpoch, revision:vm.revision)
        case .batch: BatchRenderSheet(queue:vm.renderQueue).environmentObject(vm)
        case .review: ReviewDeskSheet().environmentObject(vm)
        case .desk: EditorDeskSheet(book:vm.deskBook,live:vm.currentDeskLayout)
        case .media: PortableMediaSheet()
        case .stereo: StereoDeliverySheet()
        case .frames: FrameDeliverySheet()
        case .pointGroup: if let layer = vm.selectedLayer { PointGroupSheet(layerID:layer.id) }
        case .palette: if let layer = vm.selectedLayer { PaintStyleSheet(layerID:layer.id,paletteOnly:true) }
        case .order: if let layer = vm.selectedLayer { ShapeStackSheet(layerID:layer.id) }
        case .bucket: if let layer = vm.selectedLayer { VectorBucketSheet(layerID:layer.id) }
        case .editPoints: if let layer = vm.selectedLayer { VectorAuthoringSheet(layerID:layer.id) }
        case .pointRig: if let layer = vm.selectedLayer { PointRigSheet(source:.init(layer:layer,epoch:vm.documentEpoch,revision:vm.revision,point:vm.selectedPoint)) }
        case .outline: if let layer = vm.selectedLayer { VectorOutlineSheet(source:.init(layer:layer,epoch:vm.documentEpoch,revision:vm.revision)) }
        case .localRig: LocalRigSheet(layerID:vm.selection.layerID)
        case .rigidBind: if let layer = vm.selectedLayer { RigidBindSheet(layerID:layer.id) }
        case .pathFollow: if let layer = vm.selectedLayer { PathFollowSheet(layerID:layer.id) }
        case .patch: if let layer = vm.selectedLayer { JointPatchSheet(layerID:layer.id) }
        case .fkFollow: if let bone = vm.selectedBone { FKFollowSheet(boneID:bone.id) }
        case .pinRadius: if let bone = vm.selectedBone { PinRadiusSheet(boneID:bone.id) }
        case .gait: GroundedGaitSheet(project:vm.project,selected:vm.selectedBone,time:vm.currentTime)
        case .celTable: CelXSheet(project:vm.project,selected:vm.selectedCelTrack,time:vm.currentTime)
        case .tracks: ProductionTimelineSheet(project:vm.project,time:vm.currentTime)
        case .sequenceLayers: SequenceLayerSheet(project:vm.project,epoch:vm.documentEpoch,revision:vm.revision,selected:vm.selection.layerID,frame:cursor)
        case .columns: TimelineColumnSheet(project:vm.project,epoch:vm.documentEpoch,revision:vm.revision,frame:cursor,bone:vm.selection.boneID,layer:vm.selection.layerID)
        case .ripple: TimelineRippleSheet(frame:cursor)
        case .lanes: StageLanesSheet(initialID:vm.selection.layerID)
        case .geometry: GeometryPresetSheet(project:vm.project,document:vm.documentEpoch,revision:vm.revision)
        case .tracker: MotionTrackingSheet()
        case .mixer: AudioMixerSheet()
        case .rigs: RigSetsSheet()
        case .chain: ChainIKSheet()
        case .actions: ActionReferencesSheet()
        case .comps: LayerCompsSheet()
        case .cloth: ClothStageSheet()
        case .rigid: RigidStageSheet()
        case .spring: SpringFollowSheet()
        case .subjects: SubjectCameraSheet()
        case .mouth: MouthCorrectionSheet()
        case .dials: SmartDialSheet()
        case .poses: PoseReflectSheet()
        case .cels: CelExposureSheet()
        case .trace: TraceGuideSheet()
        case .glb: NavigationStack { GLBExportSheet() }
        case .glbActions,.glbRigActions:
            NavigationStack { GLBExportSheet(artwork:tool == .glbActions, includeActions:true, prepareOnOpen:true) }
        case .glbMorphs,.glbMorphActions:
            NavigationStack { GLBExportSheet(includeActions:tool == .glbMorphActions, includeMorphs:true, prepareOnOpen:true) }
        case .fbx,.fbxArt:
            NavigationStack { GLBExportSheet(fbx:true, artwork:tool == .fbxArt, prepareOnOpen:true) }
        case .film: ShortFilmSheet()
        case .mesh: MeshStageSheet()
        case .meshPack: MeshPackageSheet()
        case .cast: LiveCastSheet()
        case .face: FacePerformanceSheet()
        case .styles: StyleBookSheet()
        case .moho: MohoExchangeSheet()
        case .mohoAction: NavigationStack { ImportPortableAction(moho: true) }
        case .luaBounce: NavigationStack { LuaWorkbench(template: .bounce) }
        case .luaShake: NavigationStack { LuaWorkbench(template: .shake) }
        case .luaOrbit: NavigationStack { LuaWorkbench(template: .orbit) }
        }
    }

    private func sequence(_ o: ExportOptions, passes: Int) -> some View {
        Form {
            if o.format == .mp4 {
                Section("全片 · 高质量 H.264") {
                    LabeledContent("画幅",value:"工程原尺寸")
                    LabeledContent("帧率",value:o.clock(for:vm.project).label + " fps")
                    LabeledContent("帧数",value:String(o.frameCount(in:vm.project)))
                    LabeledContent("音频",value:o.includeAudio ? "工程音轨" : "无声")
                }
            } else if o.format.isAnimated {
                Section("动图") {
                    LabeledContent("格式", value:o.format.title)
                    LabeledContent("画幅", value:"原尺寸 · 全片 · 循环播放")
                    LabeledContent("帧率", value:o.clock(for:vm.project).label + " fps")
                    LabeledContent("画格", value:String(o.frameCount(in:vm.project)))
                    LabeledContent("背景", value:vm.project.transparentBackground && vm.project.backgroundGradient == nil ? "透明" : "保留工程背景")
                    if o.format == .gif {
                        Text("GIF 使用固定调色板，透明只有开关两档；时长按百分之一秒分配。超过 50 fps 的工程会重采样到 50 fps。")
                    } else {
                        Text(o.format == .webp ? "内置无损 WebP，保留半透明，帧时长按毫秒分配；画面复杂时可能超过文件大小上限。" : "无损 APNG，保留半透明和工程帧率。文件扩展名是 .png。")
                    }
                }
            } else if o.format == .psd {
                Section("分层 PSD") {
                    LabeledContent("范围", value:o.psdScope)
                    LabeledContent("精度", value:o.psd16 ? "16 位（由 8 位扩展）" : "8 位")
                    LabeledContent("源帧率", value:vm.project.frameClock.label + " fps")
                    LabeledContent("绘制层", value:String(vm.project.layers.filter(\.isRenderable).count))
                    if o.psdFrames != nil {
                        Text("帧号从 0 开始，含首尾。透明画布，保留分层和名称。隐藏内容仅保留空层。变形及蒙版烘焙；景深和混合重组后可能不同。")
                    } else {
                        Text("当前姿势会栅格化矢量、文字和图像，也可能包含隐藏图层的内容。")
                    }
                }
            } else {
                Section("输出") {
                    LabeledContent("格式", value: o.singlePNG ? "单帧 PNG · 透明背景" : o.format.title)
                    LabeledContent("色彩", value: o.format == .exrSequence ? o.sequenceColor.title : o.sequenceColor.pngTitle)
                    LabeledContent("精度", value: o.format == .exrSequence ? (o.exrFloat32 ? "32 位浮点" : "16 位半浮点") : (o.png16 ? "16 位" : "8 位"))
                    if o.format == .exrSequence {
                        LabeledContent("内部压缩", value: o.exrCompression.label(float32: o.exrFloat32))
                    }
                    LabeledContent("帧率", value: "\(o.clock(for: vm.project).label) fps")
                    if o.singlePNG, let frame = o.sequenceFrames?.lowerBound {
                        LabeledContent("已选帧", value: "第 \(frame) 帧（从 0 开始）")
                        LabeledContent("预计图片数", value: "1")
                    } else {
                        LabeledContent("画面", value: o.splitLayerComps ? "全部 \(passes) 个已存组合" : "当前画面")
                        if let r = o.sequenceFrames {
                            LabeledContent("帧范围",value:"第 \(r.lowerBound)–\(r.upperBound-1) 帧（从 0 开始）")
                        } else { LabeledContent("帧范围",value:"全片") }
                        LabeledContent("预计图片数", value: "\((o.sequenceFrames?.count ?? o.frameCount(in:vm.project)) * passes)")
                    }
                }
            }
            if o.requiresEXRBackplate {
                Section("本机浮点底片") {
                    Text("当前动画会覆盖在同尺寸线性 EXR 静帧上。保留底片负值及高光，前景仍是 8 位 SDR。文件不会上传给模型或嵌入工程。")
                    if let plateURL { Text(verbatim: plateURL.lastPathComponent).font(.caption) }
                    if readError { Text("请重新选择 EXR 文件。").foregroundStyle(.red) }
                    Button(plateURL == nil ? "选择 EXR 底片" : "更换底片") { importing = true }
                        .disabled(!valid)
                        .accessibilityIdentifier("studioExport.backplate")
                }
            }
            Section {
                Text(o.format == .psd || o.format.isAnimated ? "仅在本机生成文件，不含音轨，不会自动上传或发送。" :
                     (o.singlePNG ? "本机只生成所选一帧 PNG，不会自动上传或发送。" : "本机生成 ZIP，不含音轨，不会自动上传或发送。高精度格式不代表源画面具有 HDR 信息。"))
                    .font(.footnote).foregroundStyle(.secondary)
                if !valid { Text("工程已更改，请取消后重新发起。").foregroundStyle(.red) }
                Button("确认并导出") { vm.finishStudioHandoff(handoff, confirm: true, selectedFile: plateURL) }
                    .accessibilityIdentifier("studioExport.confirm")
                    .disabled(!valid || (o.requiresEXRBackplate && plateURL == nil) || vm.renderQueue.isRunning || vm.exportTask != nil)
            }
        }
    }
}

/// This is the only production renderer for the clipboard review. Read the
/// final camera composition, not the view hierarchy, selection or overlays.
extension AppModel {
    func renderFrameCopyPreview(_ handoff: StudioHandoff) async throws -> RenderedFrameCopy.Preview {
        try await prepareFrameCopy(handoff) { project, time, width, height in
            try autoreleasepool {
                guard let renderer = Renderer.make(), renderer.setupError == nil else { throw ExportError.noRenderer }
                renderer.prepare(project:project,streamingShotAssets:true)
                try Task.checkCancellation()
                guard let pixels = renderer.renderBGRA(project:project,time:time,width:width,height:height)
                else { throw ExportError.renderFailed }
                return pixels
            }
        }
    }
}

/// Kept separate for hosted iOS tests: intercept the exact item and options
/// without reading from or changing a developer's system pasteboard.
@MainActor
enum FrameCopyPasteboard {
    static func write(_ png: Data, until expiry: Date,
                      submit: ([[String:Any]], [UIPasteboard.OptionsKey:Any]) -> Void) {
        submit([[UTType.png.identifier:png]],[.localOnly:true,.expirationDate:expiry])
    }
}

private struct RenderedFrameCopySheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.scenePhase) private var phase
    let handoff: StudioHandoff
    let job: RenderedFrameCopy
    @State private var run: UUID? = UUID()
    @State private var ready: RenderedFrameCopy.Preview?
    @State private var image: UIImage?
    @State private var notice: String?

    private var current: Bool { vm.frameCopyCurrent(handoff) }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("第 \(job.frame) 帧 · \(job.width) × \(job.height)")
                    .font(.headline).monospacedDigit()
                Text("从第 0 帧算起，按工程原尺寸渲染当前画面，保留工程背景或透明度。不含编辑标记和声音。")
                    .font(.footnote).foregroundStyle(.secondary)
                if !current {
                    Text("工程、会话、播放头或任务状态已改变，请取消后重试。").foregroundStyle(.red)
                } else if let image, let ready, phase == .active {
                    Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:360)
                        .accessibilityLabel("将复制的画面")
                        .accessibilityIdentifier("copyFrame.preview")
                    Text("确认后会替换系统剪贴板。本机其他 App 可以粘贴这张图，5 分钟后过期。不会同步到其他设备、保存到相册或发给模型。")
                        .font(.footnote)
                    Button("确认复制 PNG") { copy(ready) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("copyFrame.confirm")
                        .disabled(vm.chatBusy || vm.isPlanning || vm.pictureRunID != nil)
                } else if run != nil {
                    ProgressView("正在本机渲染…")
                } else {
                    Button("重新渲染预览") { notice = nil; run = UUID() }
                        .accessibilityIdentifier("copyFrame.retry")
                        .disabled(phase != .active)
                }
                if let notice { Text(verbatim:notice).font(.footnote).foregroundStyle(.red) }
            }.padding().frame(maxWidth:.infinity,alignment:.leading)
        }
        .navigationTitle("复制当前渲染帧")
        .onChange(of:phase) { _, next in
            if next != .active {
                vm.discardFrameCopyPreview(handoff)
                run = nil; ready = nil; image = nil
            }
        }
        .task(id:run) {
            guard let token = run else { return }
            defer { if run == token { run = nil } }
            guard phase == .active, current else { return }
            do {
                let result = try await vm.renderFrameCopyPreview(handoff)
                guard !Task.isCancelled, token == run, current, phase == .active else { return }
                guard let decoded = UIImage(data:result.png), decoded.cgImage?.width == job.width,
                      decoded.cgImage?.height == job.height else { throw FrameDeliveryProblem.pixels }
                image = decoded
                ready = result
            } catch {
                guard !Task.isCancelled, token == run else { return }
                notice = error.localizedDescription
            }
        }
    }

    private func copy(_ preview: RenderedFrameCopy.Preview) {
        guard phase == .active, current, ready?.id == preview.id else { return }
        let copied = vm.commitFrameCopy(handoff,preview:preview,
                                         foreground:UIApplication.shared.applicationState == .active) { png, expiry in
            FrameCopyPasteboard.write(png,until:expiry) { items, options in
                UIPasteboard.general.setItems(items,options:options)
            }
        }
        if !copied { notice = "当前预览已失效，没有修改剪贴板。请取消后重试。" }
    }
}
