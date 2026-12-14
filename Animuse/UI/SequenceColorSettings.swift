import SwiftUI
import UniformTypeIdentifiers

struct SequenceColorSettings: View {
    @Binding var options: ExportOptions
    @State private var pickingPlate = false
    @State private var plateError = false
    let frameCount: Int
    let passCount: Int
    let width: Int
    let height: Int

    private var exr: Bool { options.format == .exrSequence }
    private var choices: [SequenceColor] {
        guard exr else { return SequenceColor.pngChoices }
        return SequenceColor.exrChoices.filter { !options.requiresEXRBackplate || $0 != .gammaSRGB }
    }
    private var frames: Range<Int> {
        guard let selected = options.sequenceFrames, selected.lowerBound >= 0,
              !selected.isEmpty, selected.upperBound <= frameCount else { return 0..<frameCount }
        return selected
    }
    private var rawBytes: Double {
        Double(frames.count) * Double(max(1, passCount)) * Double(width * height) * (options.exrFloat32 ? 16 : 8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("色彩配置", selection: $options.sequenceColor) {
                ForEach(choices, id: \.self) { choice in
                    Text(exr ? choice.title : choice.pngTitle).tag(choice)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("export.sequenceColor")
            if exr {
                Picker("EXR 位深", selection: $options.exrFloat32) {
                    Text("16 位 HALF").tag(false)
                    Text("32 位 FLOAT").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("export.exrDepth")
                Picker("EXR 内部压缩", selection: $options.exrCompression) {
                    ForEach(EXRCompression.allCases, id: \.self) { codec in
                        Text(codec.label(float32: options.exrFloat32)).tag(codec)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("export.exrCompression")
                if options.exrCompression == .b44 && !options.exrFloat32 {
                    Text("B44 会量化半浮点，包括透明度。合成母版建议使用 ZIP 或 PIZ。").foregroundStyle(.orange)
                } else if options.exrCompression == .pxr24 && options.exrFloat32 {
                    Text("PXR24 会舍入 FLOAT 的低 8 位，保留指数范围。").foregroundStyle(.orange)
                }
                if options.sequenceColor == .gammaSRGB {
                    Text("非线性 sRGB 不是常规 EXR 工作流；接收软件须按 sRGB 解读。")
                        .foregroundStyle(.orange)
                }
                if options.sequenceColor != .gammaSRGB {
                    backplate
                }
                Label2(text: "工程前景为 8 位 SDR，浮点文件不会补回前景高光。未压缩像素约 " +
                       ByteCountFormatter.string(fromByteCount: Int64(min(rawBytes, 9e18)), countStyle: .file) + "。")
            } else {
                Picker("PNG 位深", selection: $options.png16) {
                    Text("8 位").tag(false)
                    Text("16 位").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("export.pngDepth")
                Label2(text: "按 sRGB 解释源画面。Display P3 会转换像素并嵌入 ICC；无配置仅移除颜色标记。16 位保留转换精度，不会补回 8 位源画面细节。")
            }
            if !options.splitLayerComps {
                Toggle("去掉画布底色与渐变", isOn: $options.sequenceTransparent)
                    .accessibilityIdentifier("export.sequenceAlpha")
                    .disabled(options.requiresEXRBackplate)
                Label2(text: "图层中的背景仍保留；关闭时按工程的画布设置输出。")
            }
            Toggle("指定帧范围", isOn: Binding(get: { options.sequenceFrames != nil },
                set: { options.sequenceFrames = $0 ? (0..<frameCount) : nil }))
                .accessibilityIdentifier("export.sequenceRange")
            if options.sequenceFrames != nil {
                Stepper("首帧  \(frames.lowerBound)", value: Binding(
                    get: { frames.lowerBound },
                    set: { options.sequenceFrames = $0..<frames.upperBound }),
                    in: 0...(frames.upperBound - 1))
                Stepper("末帧  \(frames.upperBound - 1)", value: Binding(
                    get: { frames.upperBound - 1 },
                    set: { options.sequenceFrames = frames.lowerBound..<($0 + 1) }),
                    in: frames.lowerBound...(frameCount - 1))
                Label2(text: "第 0 帧起算，包含末帧。文件沿用导出帧号，共 \(frames.count) 帧 / 组。")
            }
            Label2(text: "无音轨。外层 ZIP 须小于 4 GiB，超过时可分段导出。")
            if width * height > 9_437_184 || frames.count > Int(UInt16.max) / max(1, passCount)
                || (exr && options.uncompressedEXR && rawBytes >= Double(UInt32.max)) {
                Text("所选尺寸或帧范围超过容量，请降低尺寸或分段。").foregroundStyle(.orange)
            }
        }
        .font(.caption)
        .onChange(of: frameCount) { _, _ in options.sequenceFrames = nil }
    }

    private var backplate: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(options.requiresEXRBackplate ? "更换浮点底片" : "叠加浮点底片…") { pickingPlate = true }
                    .accessibilityIdentifier("export.pickBackplate")
                if options.requiresEXRBackplate {
                    Button("移除底片") { options.clearBackplate(); plateError = false }
                        .foregroundStyle(.orange)
                }
            }
            if let url = options.exrBackplateURL {
                Text(verbatim: url.lastPathComponent).lineLimit(1).truncationMode(.middle)
            }
            if plateError { Text("请通过文件选择器选择 EXR 底片。").foregroundStyle(.red) }
            Label2(text: "可选：将当前动画覆盖在一张 \(width) × \(height) 的线性 EXR 上，保留底片高光、负值及透明发光。不缩放，不写入工程。")
        }
        .buttonStyle(.borderless)
        .fileImporter(isPresented: $pickingPlate, allowedContentTypes: [UTType(filenameExtension: "exr") ?? .data]) { result in
            guard case .success(let url) = result, url.isFileURL, url.pathExtension.lowercased() == "exr",
                  options.format == .exrSequence, options.sequenceColor != .gammaSRGB else {
                plateError = true; return
            }
            plateError = false
            options.sequenceTransparent = true
            options.requiresEXRBackplate = true
            options.exrBackplateURL = url
        }
    }
}
