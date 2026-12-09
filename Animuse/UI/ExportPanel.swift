import SwiftUI
import UniformTypeIdentifiers

struct ExportPanel: View {
    @EnvironmentObject var vm: AppModel
    @State private var options = ExportOptions()
    @State private var showAudioImporter = false
    @State private var lipsyncOnImport = true
    @State private var showPack = false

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
        .fileImporter(isPresented: $showPack, allowedContentTypes: [ProjectStore.packType, .zip], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { vm.importPack(from: url) }
        }
        .fileImporter(isPresented: $showAudioImporter, allowedContentTypes: [.audio], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await vm.importAudio(from: url, lipsync: lipsyncOnImport) }
            }
        }
        .onAppear {
            options.fps = vm.project.fps
        }
    }

    // MARK: Export

    private var exportSection: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("导出").font(.subheadline.weight(.semibold))
                Picker("格式", selection: $options.format) {
                    ForEach(ExportFormat.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .onChange(of: options.format) { _, f in
                    if f.isAnimated { options.fps = 15; options.scale = f == .gif ? 0.5 : 0.75 } else { options.fps = vm.project.fps; options.scale = 1 }
                }
                Text(options.format.detail).font(.caption2).foregroundStyle(Theme.secondary)
                if options.format == .proRes {
                    Label2(text: "ProRes 4444 保留透明通道；文件较大，适合导入 Final Cut / Premiere / Resolve。")
                }
                if options.format == .psd {
                    Label2(text: "PSD 导出当前帧的图层（矢量/文字/图像各自栅格化，含阴影发光描边，组/Switch → 图层组），可直接在 Photoshop 里继续画。")
                    Toggle("16 位/通道", isOn: $options.psd16).font(.caption)
                }
                HStack {
                    Label2(text: "尺寸")
                    Picker("", selection: $options.scale) {
                        Text("50%").tag(0.5); Text("75%").tag(0.75); Text("100%").tag(1.0)
                    }
                    .pickerStyle(.segmented).frame(width: 170)
                    Spacer()
                    Label2(text: "帧率")
                    Picker("", selection: $options.fps) {
                        Text("24").tag(24); Text("30").tag(30); Text("60").tag(60)
                    }
                    .pickerStyle(.segmented).frame(width: 150)
                }
                HStack {
                    Text(options.format == .psd ? "画布 \(Int(vm.project.canvasWidth)) × \(Int(vm.project.canvasHeight)) · \(vm.project.sortedLayers.filter { $0.isRenderable && $0.visible }.count) 个图层" : "\(Int(vm.project.canvasWidth * options.scale)) × \(Int(vm.project.canvasHeight * options.scale)) · \(vm.project.duration, specifier: "%.1f")s · \(Exporter.frameCount(duration: vm.project.duration, fps: options.fps)) 帧")
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                    Spacer()
                    Toggle("带音频", isOn: $options.includeAudio).disabled(vm.project.audio == nil).font(.caption)
                }
                if vm.project.transparentBackground, options.format == .mp4 {
                    Label2(text: "透明背景在 MP4 中会变成黑色；需要 Alpha 请选 PNG 序列。")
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
                        vm.startExport(options: options)
                    } label: {
                        Label("开始导出", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.exportTask != nil)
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
                            vm.mutate { $0.audio = nil }
                            if let l = vm.project.layers.firstIndex(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }) {
                                vm.mutate { $0.layers[l].anim.switchIndex.clear() }
                            }
                        } label: { Image(systemName: "trash") }.buttonStyle(.bordered)
                    }
                }
                if let a = vm.project.audio {
                    HStack(spacing: 8) {
                        Image(systemName: "waveform").foregroundStyle(Theme.green)
                        Text(a.displayName).font(.caption).lineLimit(1)
                        Text(String(format: "%.1fs", a.duration)).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                    }
                } else {
                    Label2(text: "没有音频。导入或录制一段语音，自动生成嘴型开合。")
                }
                HStack(spacing: 10) {
                    Button { showAudioImporter = true } label: { Label("导入音频", systemImage: "square.and.arrow.down") }
                        .buttonStyle(.bordered).font(.caption)
                    Toggle("导入时生成口型", isOn: $lipsyncOnImport).font(.caption)
                }
                HStack {
                    Label2(text: "口型")
                    Picker("", selection: Binding(get: { vm.lipSyncMode }, set: { vm.lipSyncMode = $0 })) {
                        Text("能量").tag("energy"); Text("音素").tag("phoneme")
                    }
                    .pickerStyle(.segmented).frame(width: 130)
                    if vm.lipSyncMode == "phoneme" {
                        Picker("", selection: Binding(get: { vm.lipSyncLanguage }, set: { vm.lipSyncLanguage = $0 })) {
                            Text("中文").tag("zh"); Text("EN").tag("en"); Text("日").tag("ja"); Text("한").tag("ko"); Text("ES").tag("es")
                        }
                        .pickerStyle(.segmented).frame(width: 200)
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
                    Button("导入…") { showPack = true }.font(.caption).buttonStyle(.bordered)
                }
                Text(".animuse-pack = 工程 + 音频打成一个文件，可分享 / 备份 / 跨设备；.animuse 单文件仍可用「保存副本」导出。").font(.caption2).foregroundStyle(Theme.secondary)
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
                    Picker("", selection: Binding(get: { sizeKey }, set: { applySize($0) })) {
                        Text("9:16").tag("9:16"); Text("16:9").tag("16:9"); Text("1:1").tag("1:1")
                    }
                    .pickerStyle(.segmented).frame(width: 170)
                    Spacer()
                    Toggle("透明背景", isOn: Binding(get: { vm.project.transparentBackground }, set: { v in vm.mutate { $0.transparentBackground = v } }))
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

    private var sizeKey: String {
        let r = vm.project.canvasWidth / max(1, vm.project.canvasHeight)
        if abs(r - 9.0 / 16) < 0.01 { return "9:16" }
        if abs(r - 16.0 / 9) < 0.01 { return "16:9" }
        return "1:1"
    }

    private func applySize(_ key: String) {
        vm.mutate { p in
            switch key {
            case "9:16": p.canvasWidth = 1080; p.canvasHeight = 1920
            case "16:9": p.canvasWidth = 1920; p.canvasHeight = 1080
            default: p.canvasWidth = 1080; p.canvasHeight = 1080
            }
        }
        vm.fitView()
    }
}
