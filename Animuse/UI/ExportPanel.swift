import SwiftUI
import UniformTypeIdentifiers

struct ExportPanel: View {
    @EnvironmentObject var vm: AppModel
    @State private var options = ExportOptions()
    @State private var psdMode = ""
    @State private var psdFirst = 0
    @State private var psdLast = 0
    @State private var layerCompID: UUID?
    private var selectedComp: UUID? {
        guard !options.splitLayerComps, options.format != .psd, options.format != .html,
              vm.project.layerCompList.contains(where: { $0.id == layerCompID }) else { return nil }
        return layerCompID
    }
    @State private var canvasDraft: CanvasDraft?
    private struct CanvasDraft: Identifiable {
        let id = UUID()
        let epoch: UUID
        let revision: Int
        let width, height: Double
    }
    @State private var showAudioImporter = false
    @State private var showMixer = false
    @State private var showMouthCorrection = false
    @State private var lipsyncOnImport = true
    @State private var showBatch = false
    @State private var showProfessionalExports = false
    @State private var showFrames = false
    @State private var showStereo = false
    @State private var initialized = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                exportSection
                audioSection
                packSection
                canvasSection
            }
            .padding(12)
        }
        .sheet(item: $canvasDraft) { draft in
            CanvasFormatSheet(epoch:draft.epoch, revision:draft.revision, width:draft.width, height:draft.height)
                .environmentObject(vm)
        }
        .sheet(isPresented: $showStereo) {
            StereoDeliverySheet().environmentObject(vm)
        }
        .sheet(isPresented: $showFrames) {
            FrameDeliverySheet().environmentObject(vm)
        }
        .sheet(isPresented: $showBatch) {
            BatchRenderSheet(queue: vm.renderQueue).environmentObject(vm)
        }
        .sheet(isPresented: $showMouthCorrection) {
            MouthCorrectionSheet().environmentObject(vm)
        }
        .sheet(isPresented: $showMixer) {
            AudioMixerSheet().environmentObject(vm)
        }
        .fileImporter(isPresented: $showAudioImporter, allowedContentTypes: [.audio], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await vm.importAudio(from: url, lipsync: lipsyncOnImport) }
            }
        }
        .onAppear {
            if !initialized {
                initialized = true
                options.fps = projectFPS
            }
        }
        .onChange(of: vm.documentEpoch) { _, _ in
            layerCompID = nil; options.splitLayerComps = false; options.sequenceFrames = nil
            psdMode = ""; psdFirst = 0; psdLast = 0
            options.includeProResAudio = false
        }
        .onChange(of: vm.project.layerCompList.map(\.id)) { _, ids in
            if let layerCompID, !ids.contains(layerCompID) { self.layerCompID = nil }
            if ids.isEmpty { options.splitLayerComps = false }
        }
        .onChange(of: projectFPS) { old, new in
            // Keep a manual override; follow the source rate when still at the prior default.
            if options.fps == old, !options.format.isAnimated { options.fps = new }
        }
    }

    // MARK: Export

    private var projectFPS: Int { max(1, min(FrameClock.editingRates.upperBound, vm.project.fps)) }

    private var frameRates: [Int] {
        let limit = options.format == .gif ? 50 : FrameClock.editingRates.upperBound
        return Set([15, 24, 30, min(60,limit), limit, min(projectFPS, limit), options.fps]).sorted()
    }

    private var psdEnd: Int {
        max(0,min(Int(Int32.max),vm.project.frameClock.count(seconds:vm.project.duration) ?? 1)-1)
    }

    @ViewBuilder private var psdSettings: some View {
        Picker("PSD 范围",selection:$psdMode) {
            Text("当前姿势").tag("")
            Text("指定帧").tag("frame")
            Text("选区序列").tag("range")
            Text("全片序列").tag("sequence")
        }.pickerStyle(.segmented).accessibilityIdentifier("export.psd.scope")
            .onChange(of:psdMode) { old,mode in
                if old.isEmpty || old == "sequence" {
                    let f = Int(exactly:floor(vm.currentTime * vm.project.frameRate + 1e-7)) ?? 0
                    psdFirst = min(psdEnd,max(0,f))
                }
                if mode == "range" { psdLast = min(psdEnd,psdFirst + 23) }
            }
            .onChange(of:psdEnd) { _,end in
                psdFirst = min(psdFirst,end); psdLast = min(psdLast,end)
            }
        if psdMode.isEmpty {
            Label2(text: "原始单帧：按当前姿势栅格化矢量、文字和图像，可含隐藏层内容。不含多平面景深。")
        } else {
            if psdMode == "frame" || psdMode == "range" {
                psdField(psdMode == "frame" ? "帧号" : "起始帧",value:$psdFirst,key:"first")
                if psdMode == "range" { psdField("结束帧",value:$psdLast,key:"last") }
            }
            Label2(text: "源帧 0–\(psdEnd)（含首尾） · \(vm.project.frameClock.label) fps。每帧分层保留名称和透明度，未显示的图层仅保留空记录。按画布裁切；无声。序列打包为 ZIP。")
            Label2(text: "蒙版及变形会烘焙；跨层混合或景深重组后可能不同。单张最多 96 MiB，ZIP 至多约 4 GiB。16 位由 8 位扩展。")
        }
        Toggle("16 位/通道",isOn:$options.psd16).font(.caption)
            .accessibilityIdentifier("export.psd.deep")
    }

    private func psdField(_ label:String,value:Binding<Int>,key:String) -> some View {
        HStack {
            Text(label); Spacer()
            TextField(label,value:value,format:.number.grouping(.never))
                .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                .frame(maxWidth:116).accessibilityIdentifier("export.psd." + key)
            Stepper(label,value:value,in:0...psdEnd).labelsHidden()
        }.font(.caption.monospacedDigit())
    }

    private func psdRecipe() throws -> ExportOptions {
        try ExportOptions.layeredPSD(project:vm.project,scope:psdMode,
            first:psdFirst,last:psdMode == "frame" ? psdFirst : psdLast,
            playhead:vm.currentTime,deep:options.psd16)
    }

    private func beginExport() {
        do {
            let recipe = options.format == .psd ? try psdRecipe() : options
            vm.startExport(options:recipe,layerCompID:selectedComp)
        } catch { vm.showToast(error.localizedDescription,error:true) }
    }

    private var projectedWebRefusal: String? {
        do { try HTMExport.checkMatteOutput(for:vm.project); return nil }
        catch { return error.localizedDescription }
    }

    @ViewBuilder private var outputSettings: some View {
        if options.format != .psd {
            if options.format != .html {
                HStack {
                    Label2(text: "尺寸")
                    Picker("导出尺寸", selection: $options.scale) {
                        Text("50%").tag(0.5)
                        Text("75%").tag(0.75)
                        Text("100%").tag(1.0)
                    }
                    .labelsHidden().pickerStyle(.segmented)
                }
            }
            if options.format == .html {
                Toggle("保留工程每一帧", isOn:$options.htmlEverySourceFrame)
                    .font(.caption).accessibilityIdentifier("export.htmlEveryFrame")
            }
            HStack {
                Label2(text: "帧率")
                Picker("每秒帧数", selection: $options.fps) {
                    ForEach(frameRates, id: \.self) { rate in
                        Text(rate == projectFPS && vm.project.fps == projectFPS
                             ? vm.project.frameClock.display : String(rate)).tag(rate)
                    }
                }
                .labelsHidden().pickerStyle(.menu)
                .disabled(options.format == .html && options.htmlEverySourceFrame)
            }
        }
        Group {
            if options.format == .psd {
                if psdMode.isEmpty {
                    Text("当前帧 · \(vm.currentTime, specifier: "%.2f") s · \(options.psd16 ? 16 : 8) 位/通道")
                } else if let recipe = try? psdRecipe() {
                    Text("\(recipe.psdScope) · \(recipe.psd16 ? 16 : 8) 位/通道")
                } else {
                    Text("请检查帧范围或交付文件大小").foregroundStyle(.orange)
                }
            } else if options.format == .html {
                if let why = projectedWebRefusal {
                    Text(why).foregroundStyle(.orange)
                } else if options.htmlEverySourceFrame {
                    if let count = try? HTMExport.exactFrameCount(for:vm.project) {
                        Text("逐帧网页 · \(vm.project.frameClock.display) fps · \(count) 帧 · 不抽帧")
                    } else {
                        Text("超出逐帧网页限制。请拆分镜头，或手动改用轻量采样。").foregroundStyle(.orange)
                    }
                } else {
                    let count = min(HTMExport.Options().maxFrames, options.frameCount(in:vm.project) + 1)
                    Text("轻量网页 · \(vm.project.duration, specifier: "%.1f") s · \(count) 个采样点")
                }
            } else if let (width, height) = try? Exporter.dimensions(project: vm.project, options: options) {
                Text("\(width) × \(height) · \(vm.project.duration, specifier: "%.1f") s · \(options.frameCount(in:vm.project)) 帧")
            } else {
                Text("请选择较小的画布尺寸或较低帧率")
            }
        }
        .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
        if options.format == .mp4 || options.format == .html {
            Toggle("带音频", isOn: $options.includeAudio).disabled(vm.project.audio == nil).font(.caption)
            if let mix = vm.project.audioArrangement, !mix.isPublished(in: vm.project) {
                Text("混音编辑尚未应用。导出仍用当前工程音轨；请在多轨混音台应用后再导出。")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        if options.format == .proRes {
            let canUseSound = (try? ProResSoundtrack.source(in:vm.project)) != nil
            Toggle("带声音 · 48 kHz 双声道 PCM",isOn:$options.includeProResAudio)
                .disabled(!canUseSound && !options.includeProResAudio).font(.caption)
                .accessibilityIdentifier("export.proResAudio")
            if !canUseSound {
                Text(vm.project.audioArrangement != nil
                     ? "有声导出前，请在混音台添加片段并应用最新混音。"
                     : "导入工程音轨后可导出有声 ProRes。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        if options.format == .mp4 {
            Toggle("高画质编码", isOn: $options.highQualityMP4).font(.caption)
            if options.highQualityMP4 {
                Label2(text: "提高视频码率，尽量保留渐变、光影和运动细节；文件会更大，不改变分辨率。")
            }
        }
    }

    private var exportSection: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("导出").font(.subheadline.weight(.semibold))
                DisclosureGroup("专业导出与合片",isExpanded:$showProfessionalExports) {
                    Button { showBatch = true } label: {
                        Label("渲染队列与合片", systemImage: "film.stack").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("export.batch")
                    .disabled(vm.exportTask != nil || vm.isRecording || vm.filmInstallationInProgress)
                    Button { showStereo = true } label: {
                        Label("立体摄影机 · 四视图与输出", systemImage: "viewfinder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("export.stereo")
                    .disabled(vm.exportTask != nil || vm.isRecording || vm.filmInstallationInProgress || vm.renderQueue.isRunning)
                    Button { showFrames = true } label: {
                        Label("单帧与序列 · SVG / JPEG / BMP / TGA / TIFF", systemImage: "photo.stack")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("export.frames")
                    .disabled(vm.exportTask != nil || vm.isRecording || vm.filmInstallationInProgress || vm.renderQueue.isRunning)
                    Button {
                        let note = vm.requestRenderedFrameCopy(inChat:false)
                        if vm.pendingStudioHandoff == nil { vm.showToast(note,error:true) }
                    } label: {
                        Label(StudioFrameCopyRequest.command, systemImage:"doc.on.clipboard")
                            .frame(maxWidth:.infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("export.copyRenderedFrame")
                    .disabled(!vm.canRequestFrameCopy || vm.chatBusy || vm.isPlanning)
                }
                Picker("格式", selection: $options.format) {
                    ForEach(showProfessionalExports ? ExportFormat.allCases : (options.format == .mp4 ? [.mp4] : [.mp4,options.format])) {
                        Text($0.title).tag($0)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("export.format")
                .onChange(of: options.format) { _, f in
                    if !f.isSequence { options.splitLayerComps = false; options.sequenceFrames = nil }
                    if f != .exrSequence { options.clearBackplate() }
                    let profiles = f == .exrSequence ? SequenceColor.exrChoices : SequenceColor.pngChoices
                    if !profiles.contains(options.sequenceColor) { options.sequenceColor = .linearSRGB }
                    if f.isAnimated { options.fps = 15; options.scale = f == .gif ? 0.5 : 0.75 } else { options.fps = projectFPS; options.scale = 1 }
                }
                Text(options.format.detail).font(.caption2).foregroundStyle(Theme.secondary)
                if let r = vm.project.camera.exposure, r.active {
                    if options.format == .html || options.format == .psd {
                        Label2(text: "网页、分层 PSD 不烘焙快门与胶片颗粒。需要成片效果请用视频或位图序列。")
                    } else {
                        Label2(text: String(format: "快门 %.1f° · %d 次采样 · 胶片颗粒 %.0f%%", r.angle, r.angle > 0 ? r.samples : 1, r.grain * 100))
                    }
                }
                if options.format == .proRes {
                    Label2(text: "ProRes 4444 保留透明通道；文件较大，适合导入 Final Cut / Premiere / Resolve。")
                }
                if options.format == .psd {
                    psdSettings
                }
                if !vm.project.layerCompList.isEmpty {
                    if options.format == .psd || options.format == .html {
                        if options.format == .html || psdMode.isEmpty {
                            Label2(text: "PSD 和网页按当前显隐导出，文件中可能包含隐藏图层。")
                        }
                    } else {
                        LayerCompExportPicker(selected: $layerCompID, split: $options.splitLayerComps,
                                             sequence: options.format.isSequence)
                    }
                }
                outputSettings
                if options.format.isSequence,
                   let (w, h) = try? Exporter.dimensions(project: vm.project, options: options) {
                    SequenceColorSettings(options: $options,
                        frameCount: options.frameCount(in:vm.project),
                        passCount: options.splitLayerComps ? vm.project.layerCompList.count : 1,
                        width: w, height: h)
                }
                if vm.project.transparentBackground, options.format == .mp4 {
                    Label2(text: "透明背景在 MP4 中会变成黑色；需要 Alpha 请选 ProRes 4444、PNG 或 EXR 序列。")
                }
                if let p = vm.exportProgress {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: p).tint(Theme.accent)
                        HStack {
                            Text(String(format: "导出中 %d%%", Int(p * 100))).font(.caption).foregroundStyle(Theme.secondary)
                            Spacer()
                            Button("取消") { vm.cancelExport() }.font(.caption)
                        }
                    }
                } else {
                    Button {
                        beginExport()
                    } label: {
                        Label("开始导出", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("export.start")
                    .disabled(vm.exportTask != nil ||
                        (options.format == .html && (projectedWebRefusal != nil ||
                            (options.htmlEverySourceFrame && (try? HTMExport.exactFrameCount(for:vm.project)) == nil))))
                }
                if let url = vm.exportResult {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                        Text(url.lastPathComponent).font(.caption).lineLimit(1)
                        Spacer()
                        if url.pathExtension == "mp4" || url.pathExtension == "mov" {
                            Button { Task { await vm.saveExportToPhotos() } } label: { Image(systemName: "square.and.arrow.down") }
                                .buttonStyle(.bordered)
                        }
                        ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                            .buttonStyle(.bordered)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.cardHighlight))
                }
                if let msg = vm.exportMessage {
                    Text(msg).font(.caption2).foregroundStyle(Theme.secondary)
                }
            }
        }
    }

    // MARK: Audio

    private var audioSection: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("音频与口型").font(.subheadline.weight(.semibold))
                    Spacer()
                    if vm.project.audio != nil {
                        Button(role: .destructive) {
                            guard !vm.isRecording else {
                                vm.showToast("请先结束录音，再删除音轨。", error: true)
                                return
                            }
                            vm.audioRequestID = UUID()
                            vm.mutate(label: "移除音频") { project in
                                project.audio = nil
                                if let mouth = project.layers.firstIndex(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }) {
                                    project.layers[mouth].anim.switchIndex.clear()
                                }
                            }
                            vm.attachAudioPlayer()
                        } label: { Image(systemName: "trash") }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("移除音频")
                    }
                }
                Button { showMixer = true } label: {
                    Label("多轨混音台", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(vm.exportTask != nil || vm.isRecording || vm.filmInstallationInProgress)
                .accessibilityIdentifier("export.mixer")
                Button { showMouthCorrection = true } label: {
                    Label("口型校正台", systemImage: "waveform.and.magnifyingglass").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(vm.isRecording || vm.speechTask != nil || vm.filmInstallationInProgress || vm.chatBusy)
                .accessibilityIdentifier("export.mouthCorrection")
                if let a = vm.project.audio {
                    HStack(spacing: 8) {
                        Image(systemName: "waveform").foregroundStyle(Theme.green)
                        Text(a.displayName).font(.caption).lineLimit(1)
                        Text(String(format: "%.1fs", a.duration)).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                    }
                } else {
                    Label2(text: "没有音频。导入或录制一段语音，自动生成嘴型开合。")
                }
                Button { vm.chatImportKind = "audio" } label: {
                    Label("从对话添加音轨", systemImage: "paperclip")
                }
                .buttonStyle(.bordered).font(.caption)
                .accessibilityIdentifier("export.attachAudio")
                // Replacing the master and binding automatic mouth keys is a
                // separate operation from adding clips to a conversation mix.
                HStack(spacing: 10) {
                    Button { showAudioImporter = true } label: { Label("替换主音轨", systemImage: "waveform") }
                        .buttonStyle(.bordered).font(.caption)
                    Toggle("同步生成口型", isOn: $lipsyncOnImport).font(.caption)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Label2(text: "口型")
                        Picker("口型模式", selection: Binding(get: { vm.lipSyncMode }, set: { vm.lipSyncMode = $0 })) {
                            Text("能量").tag("energy"); Text("音素").tag("phoneme")
                        }
                        .pickerStyle(.segmented).frame(maxWidth: 180)
                    }
                    if vm.lipSyncMode == "phoneme" {
                        Picker("音素语言", selection: Binding(get: { vm.lipSyncLanguage }, set: { vm.lipSyncLanguage = $0 })) {
                            Text("中文").tag("zh"); Text("EN").tag("en"); Text("日").tag("ja"); Text("한").tag("ko"); Text("ES").tag("es")
                        }
                        .pickerStyle(.segmented).frame(maxWidth: 250)
                    }
                }
                Button {
                    Task { await vm.toggleRecording() }
                } label: {
                    Label(vm.isRecording ? "停止录音并生成口型" : "录音并生成口型", systemImage: vm.isRecording ? "stop.circle.fill" : "mic.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(vm.isRecording ? Theme.red : Theme.accent)
                .font(.caption)
            }
        }
    }

    // MARK: Pack

    private var packSection: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("工程包").font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("添加到对话…") { vm.chatImportKind = "document" }
                        .font(.caption).buttonStyle(.bordered).accessibilityIdentifier("export.attachPack")
                }
                Text(".animuse-pack = 工程 + 主音轨 + 多轨源文件，可分享 / 备份 / 跨设备；.animuse 单文件仍可用「保存副本」导出。").font(.caption2).foregroundStyle(Theme.secondary)
                Button { vm.exportPack() } label: { Label("打包当前工程（含音频）", systemImage: "shippingbox") }
                    .buttonStyle(.borderedProminent).font(.caption)
                if let url = vm.exportResult, url.pathExtension == "animuse-pack" {
                    HStack { Text(url.lastPathComponent).font(.caption).lineLimit(1); Spacer(); ShareLink(item: url) { Image(systemName: "square.and.arrow.up") } }
                }
            }
        }
    }

    // MARK: Canvas

    private var canvasSection: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("画布").font(.subheadline.weight(.semibold))
                HStack {
                    Label2(text: "尺寸")
                    Button {
                        canvasDraft = .init(epoch:vm.documentEpoch, revision:vm.revision,
                                            width:vm.project.canvasWidth, height:vm.project.canvasHeight)
                    } label: {
                        Label(String(format:"%.0f × %.0f",vm.project.canvasWidth,vm.project.canvasHeight),
                              systemImage:"aspectratio")
                            .font(.caption.monospacedDigit())
                    }.buttonStyle(.bordered)
                        .accessibilityIdentifier("canvas.format.open")
                    Spacer()
                    Toggle("透明背景", isOn: Binding(get: { vm.project.transparentBackground }, set: { v in vm.mutate { $0.transparentBackground = v; if v { $0.backgroundGradient = nil } } }))
                        .font(.caption)
                }
                if !vm.project.transparentBackground {
                    HStack {
                        Label2(text: "背景色")
                        ColorPicker("", selection: Binding(get: { Color(hexString: vm.project.backgroundHex) },
                                                         set: { c in vm.mutate { $0.backgroundHex = c.hexString } }), supportsOpacity: false)
                        Spacer()
                        Label2(text: "渐变背景")
                        Toggle("", isOn: Binding(get: { vm.project.backgroundGradient != nil },
                                                 set: { on in vm.setBackgroundGradient(on ? (vm.project.backgroundGradient ?? Gradient.night) : nil) }))
                            .labelsHidden()
                    }
                    if let g = vm.project.backgroundGradient {
                        HStack {
                            ColorPicker("起色", selection: Binding(get: { Color(hexString: g.fromHex) }, set: { c in vm.setBackgroundGradient(Gradient(fromHex: c.hexString, toHex: g.toHex, angleDeg: g.angleDeg)) }), supportsOpacity: false)
                            ColorPicker("止色", selection: Binding(get: { Color(hexString: g.toHex) }, set: { c in vm.setBackgroundGradient(Gradient(fromHex: g.fromHex, toHex: c.hexString, angleDeg: g.angleDeg)) }), supportsOpacity: false)
                            Label2(text: "角度")
                            Slider(value: Binding(get: { g.angleDeg }, set: { v in vm.setBackgroundGradient(Gradient(fromHex: g.fromHex, toHex: g.toHex, angleDeg: v)) }), in: 0...360)
                            Text(String(format: "%.0f°", g.angleDeg)).font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 36)
                        }
                        HStack(spacing: 6) {
                            Chip(text: "夜空") { vm.setBackgroundGradient(.night) }
                            Chip(text: "日落") { vm.setBackgroundGradient(.sunset) }
                            Chip(text: "晴空") { vm.setBackgroundGradient(.sky) }
                            Chip(text: "薄荷") { vm.setBackgroundGradient(.mint) }
                        }
                    }
                }
                Label2(text: "改尺寸不会缩放已有角色，可用根骨骼的 X/Y 或整体缩放调整位置。")
            }
        }
    }

}

private struct CanvasFormatSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let epoch: UUID
    let revision: Int
    @State private var width: String
    @State private var height: String
    @State private var error: String?

    init(epoch: UUID, revision: Int, width: Double, height: Double) {
        self.epoch = epoch; self.revision = revision
        _width = State(initialValue:String(format:"%.0f",width))
        _height = State(initialValue:String(format:"%.0f",height))
    }

    private var current: Bool { vm.documentEpoch == epoch && vm.revision == revision }
    private var values: (Double,Double)? {
        guard let x = Int(width), let y = Int(height),
              CanvasFormat.valid(Double(x),Double(y)) else { return nil }
        return (Double(x),Double(y))
    }
    private var ready: Bool {
        guard current, let (x,y) = values else { return false }
        return vm.project.canvasWidth != x || vm.project.canvasHeight != y
    }
    private func save() {
        do {
            guard current else { throw CanvasFormat.Problem.stale }
            guard let (x,y) = values else { throw CanvasFormat.Problem.dimensions }
            var next = vm.project
            try CanvasFormat.resize(width:x,height:y,in:&next)
            try ProjectFile.validate(next)
            guard next != vm.project else { return }
            vm.mutate(label:"修改画布尺寸",coalesce:0) { $0 = next }
            vm.fitView()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("自定义像素") {
                    LabeledContent("宽") {
                        TextField("宽度",text:$width).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("canvas.format.width")
                    }
                    LabeledContent("高") {
                        TextField("高度",text:$height).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("canvas.format.height")
                    }
                    Button("交换宽高") { let previous = width; width = height; height = previous }
                    Text("改画幅不拉伸已有内容。视频编码可能取偶数尺寸。高分辨率仅代表工程画幅，不保证设备可顺畅渲染。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !current { Text(CanvasFormat.Problem.stale.localizedDescription).foregroundStyle(.red) }
                    else if values == nil { Text(CanvasFormat.Problem.dimensions.localizedDescription).foregroundStyle(.red) }
                    else if let error { Text(error).foregroundStyle(.red) }
                }
                Section("常用画幅") {
                    ForEach(CanvasFormat.presets) { preset in
                        Button {
                            width = String(preset.width); height = String(preset.height); error = nil
                        } label: {
                            LabeledContent(preset.title, value:preset.id)
                        }.accessibilityIdentifier("canvas.preset." + preset.id)
                    }
                }
            }.navigationTitle("画布尺寸").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("应用") { save() }.disabled(!ready).accessibilityIdentifier("canvas.format.apply")
                    }
                }
        }
    }
}
