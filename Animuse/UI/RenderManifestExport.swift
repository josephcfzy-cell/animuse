import SwiftUI
import UniformTypeIdentifiers

/// No filesystem URL comes from chat. The system picker receives only the
/// closed manifest; no project, audio or thumbnail is bundled with it.
struct RenderManifestExport: View {
    @EnvironmentObject private var vm: AppModel
    let plan: MovieBatchPlan
    let valid: Bool
    @State private var exporting = false
    @State private var status = ""

    private struct JobDocument: FileDocument {
        static var readableContentTypes: [UTType] { [.json] }
        let bytes: Data
        init(_ text:String) { bytes = Data(text.utf8) }
        init(configuration:ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }
        func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper {
            FileWrapper(regularFileWithContents:bytes)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("MP4 · H.264 · \(plan.audio ? "工程声音" : "静音")").font(.headline)
                Text("第 \(plan.range.lowerBound)–\(plan.range.upperBound - 1) 帧 · \(plan.range.count) 帧 · \(plan.clock.label) fps").monospacedDigit()
                Text("电脑输出 \(plan.paddedWidth) × \(plan.paddedHeight) · 另附首帧半尺寸 JPEG 与末帧透明 TIFF。")
                if plan.chunk > 0 || !plan.companion.isEmpty {
                    Text("本机与电脑均按清单输出 \(plan.segments) 段 MP4。片段按原帧号切分，不改工程。")
                    if !plan.companion.isEmpty {
                        Text("另附 \(plan.range.count) 张透明 \(plan.companion.uppercased())，按片段分目录，使用工程原帧号。")
                        if plan.companion == "tiff16" {
                            Text("TIFF 为 16 位整数 PackBits，由 8 位渲染还原，不是 HDR。").font(.footnote)
                        }
                    }
                }
                if plan.audio {
                    Text("声音从第 \(plan.sampleStart) 个采样起，共 \(plan.sampleCount) 个采样（48 kHz）。")
                }
                Text("本机导出：视频为 \(max(16,plan.width & ~1)) × \(max(16,plan.height & ~1))，按本机编码尺寸取偶数；输出当前镜头，不是工程里另外保存的母剪辑。ZIP 包含 MP4、两张样帧与清单，最大 4 GiB。")
                    .font(.footnote)
                Button("确认在本机渲染并打包") {
                    do { _ = try vm.startMixedDelivery(plan) }
                    catch { status = error.localizedDescription }
                }
                .accessibilityIdentifier("studioRenderPlan.native")
                .buttonStyle(.borderedProminent)
                .disabled(!valid || vm.exportTask != nil || vm.renderQueue.isRunning || vm.isRecording)
                Divider()
                Text("电脑批渲染").font(.headline)
                Text("也可仅保存清单。在电脑上把当前便携工程包命名为 Scene.animuse-pack，和 Jobs.json 放在同一目录。先用 animuse-render --output Output --manifest Jobs.json --dry-run 预检，核对后去掉 --dry-run。")
                    .font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                if !valid { Text("工程已改变，请重新生成清单。").foregroundStyle(.red) }
                if let text = try? plan.manifest() {
                    Button("保存 Jobs.json") { exporting = true }
                        .accessibilityIdentifier("studioRenderPlan.save")
                        .buttonStyle(.bordered).disabled(!valid)
                        .fileExporter(isPresented:$exporting,document:JobDocument(text),contentType:.json,defaultFilename:"Jobs") { result in
                            switch result {
                            case .success: status = "已保存清单，没有渲染或发送工程。"
                            case .failure(let error): status = error.localizedDescription
                            }
                        }
                    if !status.isEmpty { Text(status).font(.footnote) }
                    DisclosureGroup("检查清单内容") {
                        Text(verbatim:text).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                    }
                } else { Text("无法生成任务清单。").foregroundStyle(.red) }
            }.frame(maxWidth:.infinity,alignment:.leading).padding()
        }.navigationTitle("批渲染预检")
    }
}
