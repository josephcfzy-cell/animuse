import Foundation
import SwiftUI
import UniformTypeIdentifiers

private struct MohoExchangeDocument: FileDocument {
    static var type: UTType { UTType(filenameExtension: "moho", conformingTo: .data) ?? .data }
    static var switchData: UTType { UTType(filenameExtension: "dat", conformingTo: .data) ?? .data }
    static var readableContentTypes: [UTType] { [type, switchData] }
    var bytes: Data
    init(_ data: Data) { bytes = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, data.count <= MohoExchange.maxBytes else {
            throw MohoExchange.Problem.limit
        }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: bytes) }
}

/// Shared by the document library and AI handoff. Merely presenting this
/// sheet never opens a picker, reads a file or initiates an export.
struct MohoExchangeSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var saving = false
    @State private var file: MohoExchangeDocument?
    @State private var preview: MohoExchange.Draft?
    @State private var snapshot: UUID?
    @State private var revision = 0
    @State private var message = ""
    @State private var task: Task<Void, Never>?
    @State private var request = UUID()
    @State private var frame = 0.0
    @State private var audition: UUID?
    @State private var includeProduction = false
    @State private var pickOverlay = false
    @State private var consentOverlay = false
    @State private var reviewedRebuild: UUID?
    @State private var overlay: MohoOverlay.Receipt?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { pickOverlay = false; picking = true } label: {
                        Label("选择 .moho 或 .mohoproj", systemImage: "doc.badge.plus")
                    }
                    .accessibilityIdentifier("moho.exchange.pick")
                    Toggle("在重建副本中包含制作标签与注释", isOn: $includeProduction)
                        .accessibilityIdentifier("moho.exchange.production")
                        .onChange(of: includeProduction) { _, _ in
                            if file != nil { cancel(); preview = nil; file = nil; message = "分享范围已改变，请重新预览。" }
                        }
                    Button { prepare(nil) } label: {
                        Label("预览当前工程的导出结果", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("moho.exchange.prepare")
                    if vm.project.mohoOrigin != nil {
                        Button { consentOverlay = true } label: {
                            Label("重选导入原件，预览保留式回写", systemImage:"doc.on.doc")
                        }
                        .accessibilityIdentifier("moho.exchange.original")
                        Text("与重建不同：只替换核对过的主轨和属性，其余原文保留。新副本可能携带原有注释、外部引用路径及隐藏内容，不受上方开关控制。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    NavigationLink {
                        MohoSwitchPanel()
                    } label: {
                        Label("口型与画格切换表 · .dat", systemImage: "rectangle.stack")
                    }
                    .accessibilityIdentifier("moho.switch.open")
                } footer: {
                    Text("支持 Moho 12+ 的部分矢量、切换轨、逐帧画稿、平面关键帧、骨架、命名动作与智能骨骼分档。普通动作可与主时间线各自长至 \(MohoPreflight.exchangeSeconds) 秒（按完整画格计），仍受逐轨采样预算限制。不会加载外链素材、运行脚本或修改原文件。文件上限 32 MiB，工程 JSON 上限 16 MiB。")
                }
                .disabled(task != nil)
                if task != nil { ProgressView("正在转换…") }
                if !message.isEmpty {
                    Text(message).font(.footnote).accessibilityIdentifier("moho.exchange.status")
                }
                if let preview { summary(preview) }
            }
            .navigationTitle("Moho 工程交换")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { cancel(); dismiss() } }
            }
            .confirmationDialog("保留原工程未修改的内容？", isPresented: $consentOverlay, titleVisibility: .visible) {
                Button("选择同一原件并检查差异") { pickOverlay = true; picking = true }
                Button("取消", role: .cancel) {}
            } message: {
                Text("逐点绑定和柔性骨组只能使用原件内的同一套骨架；共用锚点须一致。仅请选择可信原件。原有隐藏层、未使用的动作、标签、备注及路径仍在副本里。不会打开引用、执行脚本或覆盖原件。")
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
                switch result {
                case .success(let url): prepare(url, preserving: pickOverlay)
                case .failure(let error): message = error.localizedDescription
                }
            }
            .fileExporter(isPresented: $saving, document: file, contentType: MohoExchangeDocument.type,
                          defaultFilename: overlay == nil ? "Animuse-Exchange.moho" : "Animuse-Patched-Copy.moho") { result in
                switch result {
                case .success: message = "已保存 .moho 文件，请用桌面 Moho 复核。"
                case .failure(let error): message = error.localizedDescription
                }
            }
            .onChange(of: vm.docID) { _, _ in cancel(); preview = nil; file = nil; overlay = nil; includeProduction = false }
            .onDisappear { cancel() }
        }
    }

    @ViewBuilder
    private func summary(_ item: MohoExchange.Draft) -> some View {
        let p = item.audition(audition)
        let end = max(0,(p.frameClock.count(seconds:p.duration) ?? 1)-1)
        let previewTime = p.frameClock.seconds(Int(frame))
        Section(file == nil ? "导入预览 · \(p.name)" : "导出回读预览 · \(p.name)") {
            if !p.actionList.isEmpty {
                Picker("试演", selection: $audition) {
                    Text("主时间线").tag(nil as UUID?)
                    ForEach(p.actionList) { clip in Text(clip.name).tag(Optional(clip.id)) }
                }
                .accessibilityIdentifier("moho.exchange.actions")
                .onChange(of: audition) { _, _ in frame = 0 }
                if audition != nil {
                    Text("试演只临时覆盖动作涉及的轨道，不写入主线。").font(.caption).foregroundStyle(.secondary)
                }
            }
            if item.shapeCount > 0 {
                MohoVectorMonitor(project: p, time: previewTime)
                    .aspectRatio(CGFloat(p.canvasWidth / p.canvasHeight), contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 220)
                    .accessibilityLabel("平面矢量、切换轨与本地蒙皮预览")
                if end > 0 {
                    Slider(value: $frame, in: 0...Double(end), step: 1)
                        .accessibilityLabel("预览帧")
                        .accessibilityValue("第 \(Int(frame) + 1) 帧")
                }
                Text("第 \(Int(frame) + 1) / \(end + 1) 帧 · 蒙皮按本地骨架近似预览。").font(.caption).foregroundStyle(.secondary)
            }
            Text("\(Int(p.canvasWidth)) × \(Int(p.canvasHeight)) · \(p.frameClock.label) fps · v\(item.version)")
            Text("\(p.layers.count) 层 · \(item.shapeCount) 形状 · \(p.bones.count) 骨骼 · \(item.pointKeys) 个点动画帧 · \(p.layerCompList.count) 个组合")
                .font(.footnote)
        }
        let shapes = p.layers.flatMap { $0.smartShapes ?? [] }
        let properties = p.layers.flatMap { $0.smartChannels ?? [] }.count + p.bones.flatMap { $0.smartChannels ?? [] }.count
        let limits = p.bones.filter { $0.constraints != nil }.count
        if !shapes.isEmpty || properties > 0 || limits > 0 || !p.actionList.isEmpty {
            Section("动作与智能骨骼") {
                LabeledContent("普通动作", value: String(p.actionList.count))
                if let length = p.actionList.map(\.duration).max(),
                   let last = MohoPreflight.actionLastFrame(seconds: length, clock: p.frameClock) {
                    LabeledContent("最长普通动作", value: "\(last-1) 帧 · \(length.formatted(.number.precision(.fractionLength(0...3)))) 秒")
                }
                LabeledContent("点形变轨", value: String(shapes.count))
                LabeledContent("属性驱动轨", value: String(properties))
                LabeledContent("骨骼角度限制", value: String(limits))
            }
        }
        let switches = p.layers.filter { $0.kind == .switchLayer }
        if !switches.isEmpty {
            Section("切换组与曝光") {
                let pose = Pose(project: p, time: previewTime)
                ForEach(switches) { layer in
                    let active = pose.activeSwitchChild(layer)
                    LabeledContent(layer.name, value: "\(active?.name ?? "空") · \(layer.anim.switchIndex.keys.count) 键")
                }
            }
        }
        if let overlay {
            Section("原件回写 · 差异清单") {
                Text(overlay.summary).font(.footnote)
                    .accessibilityIdentifier("moho.exchange.patchReceipt")
                ForEach(overlay.changes, id: \.self) { row in Text(row).font(.caption) }
                Text("原件中未识别的内容也会保留，可能包括路径、制作注释和隐藏数据。选择新文件名，切勿覆盖唯一原件。")
                    .font(.footnote).foregroundStyle(.orange)
            }
        }
        if file == nil, let history = MohoPreflight.sourceReview(item.project) {
            Section("原件与本地可编辑范围") {
                Text(history.summary).font(.footnote).foregroundStyle(.orange)
                    .accessibilityIdentifier("moho.exchange.sourceCounts")
            }
        }
        if let receipt = item.receipt {
            Section("交换前检查 · 当前工程") {
                Text(receipt.summary).font(.footnote)
                    .accessibilityIdentifier("moho.exchange.lossPreview")
                if includeProduction {
                    Text("会携带可导出图层的制作注释和标签，包括已隐藏图层；请先检查再分享。").foregroundStyle(.orange)
                }
            }
        }
        Section("转换提示") {
            ForEach(item.notes, id: \.self) { note in Text(note).font(.footnote) }
            if file != nil {
                Text("实验性 .moho 导出。这里只验证了 Animuse 的回读，不代表已通过桌面 Moho 互开验证。")
                    .font(.footnote).foregroundStyle(.orange)
                Text("包含隐藏矢量层、动作内容、名称与时间标记。分享前请检查。").font(.footnote)
                let ticket = request
                if item.receipt?.sourceReview != nil {
                    Toggle("已核对上述限制，仍要另存普通重建副本", isOn: Binding(
                        get: { reviewedRebuild == ticket },
                        set: { if request == ticket { reviewedRebuild = $0 ? ticket : nil } }
                    ))
                    .accessibilityIdentifier("moho.exchange.reviewRebuild")
                }
                Button(overlay == nil ? "另存为 .moho…" : "确认差异，另存为回写副本…") {
                    guard request == ticket, current(),
                          item.receipt?.allowsSave(preview: ticket, reviewed: reviewedRebuild) != false else { return }
                    saving = true
                }
                .disabled(item.receipt?.allowsSave(preview: ticket, reviewed: reviewedRebuild) == false)
                .accessibilityIdentifier("moho.exchange.save")
            } else {
                Text("仅记录文件指纹和结构计数，不存原件、路径或访问权限。日后回写需重新选择同一原件。").font(.caption)
                Text(vm.autoSyncCloud ? "将另建工程；当前已启用 iCloud 自动同步。" : "将另建工程，不覆盖当前工程。")
                    .font(.footnote)
                Button("新建并打开工程") {
                    guard current() else { return }
                    if vm.createDocument(item.project) { dismiss() }
                    else { message = vm.toast ?? "无法新建工程。" }
                }
                .accessibilityIdentifier("moho.exchange.install")
            }
        }
    }

    private func current() -> Bool {
        guard vm.documentEpoch == snapshot, vm.revision == revision else {
            message = MohoExchange.Problem.changed.localizedDescription
            preview = nil; file = nil
            return false
        }
        return true
    }

    private func cancel() {
        reviewedRebuild = nil
        request = UUID()
        task?.cancel()
        task = nil
    }

    private func prepare(_ url: URL?, preserving: Bool = false) {
        cancel()
        let token = request, source = vm.project, includeMetadata = includeProduction
        snapshot = vm.documentEpoch; revision = vm.revision
        message = ""; preview = nil; file = nil; frame = 0; audition = nil; overlay = nil
        task = Task { @MainActor in
            defer { if request == token { task = nil } }
            let worker = Task.detached(priority: .userInitiated) { () throws -> (MohoExchange.Draft, Data?, MohoOverlay.Receipt?) in
                if let url, preserving {
                    let patch = try MohoOverlay.preview(source, original:url)
                    return (patch.output.preview, patch.output.bytes, patch.receipt)
                }
                if let url { return (try MohoExchange.load(url), nil, nil) }
                let output = try MohoExchange.encode(source, includeProduction: includeMetadata)
                return (output.preview, output.bytes, nil)
            }
            do {
                let (item, data, receipt) = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled, token == request, current() else { return }
                file = data.map { MohoExchangeDocument($0) }
                overlay = receipt
                preview = item
            } catch {
                if !Task.isCancelled && token == request { message = error.localizedDescription }
            }
        }
    }
}

private struct MohoVectorMonitor: View {
    let project: Project
    let time: Double
    var body: some View {
        Canvas { context, size in
            let pose = Pose(project: project, time: time)
            let scale = min(size.width / CGFloat(project.canvasWidth), size.height / CGFloat(project.canvasHeight))
            context.withCGContext { cg in
                cg.translateBy(x: size.width / 2, y: size.height / 2)
                let k = scale * CGFloat(pose.camera.zoom)
                cg.scaleBy(x: k, y: k)
                cg.translateBy(x: -CGFloat(pose.camera.center.x), y: -CGFloat(pose.camera.center.y))
                for layer in project.sortedLayers where pose.isVisible(layer) {
                    guard let vectors = VectorPointPose(layer: layer, pose: pose),
                          let art = try? vectors.renderedArt(layer: layer, pose: pose) else { continue }
                    let m = vectors.world
                    cg.saveGState()
                    cg.concatenate(CGAffineTransform(a: m.a, b: m.b, c: m.c, d: m.d, tx: m.tx, ty: m.ty))
                    let opacity = pose.effectiveOpacity(layer)
                    for var shape in art.shapes {
                        shape.opacity *= opacity
                        VectorRasterizer.draw(shape, in: cg)
                    }
                    cg.restoreGState()
                }
            }
        }
        .background(project.transparentBackground ? Color.gray.opacity(0.16) : Color(hexString: project.backgroundHex))
        .clipped()
    }
}

/// One explicitly chosen local switch track. Import is always previewed;
/// committing replaces just that track, in one undo record, never the file.
private struct MohoSwitchPanel: View {
    @EnvironmentObject private var vm: AppModel
    @State private var target: UUID?
    @State private var importing = false
    @State private var exporting = false
    @State private var document: MohoExchangeDocument?
    @State private var stage: MohoSwitch.Preview?
    @State private var epoch: UUID?
    @State private var revision = -1
    @State private var message = ""
    @State private var token = UUID()
    @State private var busy = false
    @State private var frame = 1.0

    private var groups: [Layer] { vm.project.layers.filter { $0.kind == .switchLayer && !$0.childIDs.isEmpty } }

    var body: some View {
        Form {
            if groups.isEmpty {
                Text("先新建一个切换组或逐帧轨；子层名称要和表里的口型或画格名对应。")
            } else {
                Section {
                    Picker("目标轨", selection: $target) {
                        ForEach(groups) { l in
                            Text("\(l.name) · \(l.childIDs.count) 个子层").tag(Optional(l.id))
                        }
                    }
                    Button("选择 .dat 并预览") {
                        guard target != nil else { return }
                        clear()
                        epoch = vm.documentEpoch; revision = vm.revision
                        importing = true
                    }
                    .accessibilityIdentifier("moho.switch.pick")
                    Button("导出这条轨的 .dat…") {
                        guard let target else { return }
                        clear()
                        do {
                            document = MohoExchangeDocument(try MohoSwitch.export(vm.project, target: target))
                            exporting = true
                        } catch { message = error.localizedDescription }
                    }
                    .accessibilityIdentifier("moho.switch.save")
                } footer: {
                    Text("MohoSwitch1 · 第 1 帧对应本工程第 0 帧，按当前 \(vm.project.frameClock.label) fps。仅含切换帧号与子层名，不带声音、图稿或脚本。")
                }
                .disabled(busy || target == nil)
            }
            if busy { ProgressView("核对切换表…") }
            if !message.isEmpty { Text(message).font(.footnote) }
            if let stage { preview(stage) }
        }
        .navigationTitle("切换表")
        .onAppear { selectInitial() }
        .onChange(of: target) { _, _ in clear() }
        .onChange(of: vm.documentEpoch) { _, _ in clear(); selectInitial() }
        .onDisappear { clear() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            do { try load(result.get()) }
            catch { message = error.localizedDescription }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: MohoExchangeDocument.switchData,
                      defaultFilename: "Animuse-Switch.dat") { result in
            do { _ = try result.get(); message = "已保存切换表。" }
            catch { message = error.localizedDescription }
        }
    }

    private func selectInitial() {
        let selected = vm.selectedLayer
        target = groups.first { $0.id == selected?.id || $0.id == selected?.parentID }?.id ?? groups.first?.id
    }

    private func clear() {
        token = UUID(); busy = false; stage = nil; document = nil; message = ""; frame = 1
    }

    private func checkCurrent() throws {
        guard epoch == vm.documentEpoch, revision == vm.revision else { throw MohoExchange.Problem.changed }
    }

    private func load(_ url: URL) throws {
        try checkCurrent()
        guard let target else { return }
        let current = token, p = vm.project
        busy = true
        Task { @MainActor in
            defer { if token == current { busy = false } }
            do {
                let draft = try await Task.detached(priority: .userInitiated) {
                    try MohoSwitch.load(url, in: p, target: target)
                }.value
                guard token == current else { return }
                try checkCurrent()
                frame = Double(draft.rows.first?.frame ?? 1)
                stage = draft
            } catch {
                if token == current { message = error.localizedDescription }
            }
        }
    }

    @ViewBuilder
    private func preview(_ draft: MohoSwitch.Preview) -> some View {
        let p = draft.project
        let end = max(1, Int(ceil(p.duration * p.frameRate - 1e-8)))
        let time = (frame - 1) / p.frameRate
        let layer = p.layer(draft.target)
        let active = layer.flatMap { Pose(project: p, time: time).activeSwitchChild($0) }
        Section("预览 · \(layer?.name ?? "切换轨")") {
            Text("将替换原来的 \(draft.oldCount) 个切换键，读入 \(draft.rows.count) 行。若首行晚于第 1 帧，之前显示首个子层。")
                .font(.footnote)
            Text("第 \(Int(frame)) 帧 · \(active?.name ?? "空")")
            if end > 1 { Slider(value: $frame, in: 1...Double(end), step: 1).accessibilityLabel("预览切换帧") }
            if active?.kind == .vector {
                MohoVectorMonitor(project: p, time: time)
                    .aspectRatio(CGFloat(p.canvasWidth / p.canvasHeight), contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 190)
                Text("仅预览矢量内容，不显示图片、文字及合成特效。").font(.caption)
            }
            Button("确认替换这条轨（可撤销）") {
                do {
                    try checkCurrent()
                    guard draft.target == target else { throw MohoExchange.Problem.changed }
                    let result = try draft.checked(against: vm.project)
                    vm.pause()
                    vm.mutate(label: "导入切换表", coalesce: 0) { $0 = result }
                    vm.scrub(to: time)
                    clear(); message = "已应用，可在编辑器撤销。"
                } catch { clear(); message = error.localizedDescription }
            }
            .accessibilityIdentifier("moho.switch.apply")
        }
    }
}
