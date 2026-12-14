import Foundation
import SwiftUI
import UniformTypeIdentifiers

private struct StyleLibraryFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var bytes: Data
    init(_ pack: StylePack) throws { bytes = try pack.bytes() }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw StyleProblem.archive }
        _ = try StylePack.read(data)
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents:bytes)
    }
}

private struct StyleLabel: View {
    let style: SharedStyle
    var body: some View {
        let value = style.values
        VStack(alignment:.leading,spacing:4) {
            Text(style.name).font(.headline)
            if let hex = value.fill { color("填色",hex:hex) }
            if let hex = value.stroke { color("线色",hex:hex) }
            if let w = value.width { Text("线宽 \(w.formatted()) px") }
            if let b = value.brush {
                Text("抖动 \(b.jitter.formatted()) px · 粗细 \(b.widthNoise.formatted()) · 色漂 \(b.colorNoise.formatted()) · 种子 \(b.seed) · \(b.fps.formatted()) fps")
            }
        }
        .font(.footnote)
    }
    private func color(_ key:String,hex:String) -> some View {
        HStack {
            Circle().fill(Color(hexString:hex)).frame(width:16,height:16).overlay(Circle().stroke(.secondary))
            Text(key + " " + hex).monospaced()
        }
    }
}

private struct StyleApproval: View {
    @Environment(\.dismiss) private var dismiss
    let proposal: StyleBook.Proposal
    let commit: () -> Void
    var body: some View {
        let before = proposal.base.sharedStyles
        let after = proposal.result.sharedStyles
        NavigationStack {
            List {
                Section {
                    Text(proposal.report.summary).font(.headline)
                    Text("共享属性同步到本工程全部关联画稿，包括隐藏画稿。其他属性、逐点压力、显露动画和引用工程不变。")
                        .font(.footnote)
                }
                ForEach(after.filter { !before.contains($0) }) { value in
                    Section {
                        if let old = before.first(where:{ $0.id == value.id }) {
                            Text("原样式").foregroundStyle(.secondary)
                            StyleLabel(style:old)
                        }
                        Text("应用后").foregroundStyle(.secondary)
                        StyleLabel(style:value)
                    }
                }
                ForEach(before.filter { value in !after.contains(where:{ $0.id == value.id }) }) { style in
                    Section("移除关联，保留当前外观") { StyleLabel(style:style) }
                }
                if proposal.report.changed > 0 {
                    Section("受影响画稿") {
                        ForEach(proposal.result.layers.filter { proposal.base.layer($0.id)?.art != $0.art },id:\.id) { layer in
                            Text(layer.name + (layer.visible ? "" : "（隐藏）"))
                        }
                    }
                }
            }
            .navigationTitle(proposal.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("确认应用") { commit() }.accessibilityIdentifier("style.commit")
                }
            }
        }
    }
}

/// The local command and the editor present this same sheet. Picking a file,
/// previewing a merge and accepting it are intentionally three separate steps.
struct StyleBookSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var layerID: UUID?
    @State private var shapeIndex: Int
    @State private var selected: UUID?
    @State private var name = ""
    @State private var channels: Set<StyleChannel> = [.fill]
    @State private var fill = "#FFC790"
    @State private var stroke = "#243D57"
    @State private var width = 3.0
    @State private var brush = StyleBrush()
    @State private var matching = false
    @State private var incoming: StylePack?
    @State private var saving = false
    @State private var selecting = false
    @State private var output: StyleLibraryFile?
    @State private var approval: StyleBook.Proposal?
    @State private var message = ""
    @State private var request = UUID()
    @State private var reading: Task<Void,Never>?

    init(layerID: UUID? = nil, shape: Int = 0) {
        _layerID = State(initialValue:layerID)
        _shapeIndex = State(initialValue:shape)
    }
    private var layers: [Layer] {
        let blocked = vm.project.paintReadOnlyLayers
        return vm.project.layers.filter { $0.kind == .vector && $0.art?.isEmpty == false && !blocked.contains($0.id) }
    }
    private var source: VectorShape? {
        guard let art = vm.project.layer(layerID)?.art, art.shapes.indices.contains(shapeIndex) else { return nil }
        return art.shapes[shapeIndex]
    }
    private var style: SharedStyle? { vm.project.sharedStyles.first { $0.id == selected } }
    private var patch: StyleValues {
        StyleValues(fill:channels.contains(.fill) ? fill : nil,
                    stroke:channels.contains(.stroke) ? stroke : nil,
                    width:channels.contains(.width) ? width : nil,
                    brush:channels.contains(.brush) ? brush : nil)
    }
    private var label: String { name.trimmingCharacters(in:.whitespacesAndNewlines) }
    var body: some View {
        NavigationStack {
            Form {
                palette
                controls
                target
                exchange
            }
            .navigationTitle("共享样式库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } }
            }
            .onAppear {
                vm.pause()
                if !layers.contains(where:{ $0.id == layerID }) {
                    layerID = layers.first?.id; shapeIndex = 0
                }
            }
            .onChange(of:vm.documentEpoch) { _,_ in cancelRead(); dismiss() }
            .onDisappear { cancelRead() }
            .sheet(item:$approval) { proposal in
                StyleApproval(proposal:proposal) { accept(proposal) }
            }
            .alert("共享样式库",isPresented:Binding(get:{ !message.isEmpty },set:{ if !$0 { message = "" } })) {
                Button("好",role:.cancel) { message = "" }
            } message: { Text(message) }
            .fileImporter(isPresented:$selecting,allowedContentTypes:[.json]) { result in
                if case .success(let url) = result { read(url) }
                else if case .failure(let error) = result { message = error.localizedDescription }
            }
            .fileExporter(isPresented:$saving,document:output,contentType:.json,defaultFilename:"Animuse.styles.json") { result in
                if case .failure(let error) = result { message = error.localizedDescription }
                output = nil
            }
        }
    }
    private var palette: some View {
        let counts = StyleBook.counts(in:vm.project)
        return Section("本工程 · \(vm.project.sharedStyles.count) / 256") {
            Picker("样式",selection:Binding(get:{ selected },set:{ id in
                selected = id
                if let value = vm.project.sharedStyles.first(where:{ $0.id == id }) { load(value) }
                else { name = "" }
            })) {
                Text("创建新样式").tag(nil as UUID?)
                ForEach(vm.project.sharedStyles) { value in
                    Text("\(value.name) · \(counts[value.id] ?? 0) 处").tag(Optional(value.id))
                }
            }.accessibilityIdentifier("style.select")
            if let style { StyleLabel(style:style) }
            TextField("样式名称",text:$name).autocorrectionDisabled().accessibilityIdentifier("style.name")
            if let style {
                Button("改名，保留关联") { preview(.rename(style.id,label),"样式改名") }
                    .disabled(label == style.name || label.isEmpty)
                Button("删除样式，保留画稿外观…",role:.destructive) { preview(.delete(style.id),"删除「\(style.name)」") }
            }
        }
    }
    private var controls: some View {
        Section {
            ForEach(StyleChannel.allCases) { channel in
                Toggle(channel.title,isOn:Binding(get:{ channels.contains(channel) },set:{ on in
                    if on { channels.insert(channel) } else { channels.remove(channel) }
                })).accessibilityIdentifier("style.channel." + channel.rawValue)
            }
            if channels.contains(.fill) { picker("填色",hex:$fill) }
            if channels.contains(.stroke) { picker("线色",hex:$stroke) }
            if channels.contains(.width) {
                LabeledContent("线宽 · px") {
                    TextField("0.01–512",value:$width,format:.number).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).accessibilityIdentifier("style.width")
                }
            }
            if channels.contains(.brush) { brushControls }
            if let style {
                Button("更新「\(style.name)」的所选属性…") { preview(.update(style.id,patch),"发布样式变更") }
                    .disabled(channels.isEmpty || label != style.name)
                    .accessibilityIdentifier("style.update")
            } else {
                Button("存入样式库，不改画稿…") { preview(.new(label,patch),"新建共享样式") }
                    .disabled(channels.isEmpty || label.isEmpty)
                    .accessibilityIdentifier("style.new")
            }
        } header: { Text("选择操作属性") } footer: {
            Text("更新只改勾选属性。修改名称请先改名。线条笔刷只共享抖动、噪声、种子和刷新频率，压力与显露关键帧留在画稿上。")
        }
    }
    private func picker(_ title: String,hex:Binding<String>) -> some View {
        HStack {
            ColorPicker(title,selection:Binding(get:{ Color(hexString:hex.wrappedValue) },
                                               set:{ hex.wrappedValue = $0.hexString }),supportsOpacity:true)
            TextField("#RRGGBB",text:hex).font(.body.monospaced()).autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
        }
    }
    private var brushControls: some View {
        Group {
            Text("抖动 \(brush.jitter.formatted()) px")
            Slider(value:$brush.jitter,in:0...64,step:0.1)
            Text("粗细噪声 \(brush.widthNoise.formatted())")
            Slider(value:$brush.widthNoise,in:0...1,step:0.01)
            Text("色漂 \(brush.colorNoise.formatted())")
            Slider(value:$brush.colorNoise,in:0...1,step:0.01)
            Text("刷新 \(brush.fps.formatted()) fps（0 为静止）")
            Slider(value:$brush.fps,in:0...60,step:1)
            LabeledContent("随机种子") {
                TextField("0–1000000",value:$brush.seed,format:.number.grouping(.never)).keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
    @ViewBuilder private var target: some View {
        if !layers.isEmpty {
            Section {
                Picker("本机矢量层",selection:Binding(get:{ layerID },set:{ layerID = $0; shapeIndex = 0 })) {
                    ForEach(layers,id:\.id) { layer in
                        Text(layer.name + " · " + String(layer.id.uuidString.prefix(5))).tag(Optional(layer.id))
                    }
                }
                if let id = layerID, let shape = source, let count = vm.project.layer(id)?.art?.shapes.count, count > 0 {
                    Stepper("形状 \(shapeIndex) / \(count-1)",value:$shapeIndex,in:0...(count-1))
                    ForEach(StyleChannel.allCases) { key in
                        if let ref = shape.styleLinks?[key], let name = vm.project.sharedStyles.first(where:{ $0.id == ref })?.name {
                            LabeledContent(key.title,value:name)
                        }
                    }
                    if let style {
                        Button("关联已保存的「\(style.name)」…") {
                            preview(.link(id,shapeIndex,style.id,channels),"关联" + StyleChannel.label(channels))
                        }
                        .disabled(channels.isEmpty || !channels.isSubset(of:style.values.channels))
                        .accessibilityIdentifier("style.link")
                    } else {
                        Toggle("全部匹配（含隐藏画稿）",isOn:$matching).accessibilityIdentifier("style.match")
                        Button("从画稿提取并关联…") {
                            preview(.capture(id,shapeIndex,label,channels,matching:matching),"提取" + StyleChannel.label(channels))
                        }
                        .disabled(channels.isEmpty || label.isEmpty)
                        .accessibilityIdentifier("style.capture")
                    }
                    if shape.styleLinks != nil {
                        Button("解除所选属性关联…") {
                            preview(.detach(id,shapeIndex,channels),"保留" + StyleChannel.label(channels) + "并解除关联")
                        }
                        .disabled(channels.isEmpty || !channels.allSatisfy({ shape.styleLinks?[$0] != nil }))
                        .accessibilityIdentifier("style.detach")
                    }
                }
            } header: { Text("画稿 · " + StyleChannel.label(channels)) } footer: {
                Text("提取使用原稿值，不使用上方输入值。全部匹配跳过已关联的属性和外部引用。实色不会覆盖渐变。关联使用已保存的样式值。")
            }
        }
    }
    private var exchange: some View {
        Section {
            Button("选择样式库 JSON…") { selecting = true }.disabled(reading != nil)
                .accessibilityIdentifier("style.import")
            if reading != nil { ProgressView("正在读取样式库…") }
            if let incoming {
                Text("待导入 \(incoming.styles.count) 个样式")
                Button("预览合并与同步…") { preview(.install(incoming,independent:false),"合并样式库") }
                    .accessibilityIdentifier("style.sync")
                Button("预览独立副本…") { preview(.install(incoming,independent:true),"导入独立样式") }
                Button("取消本次导入",role:.cancel) { self.incoming = nil }
            }
            Button("导出全部样式…") { export(vm.project.sharedStyles) }
                .disabled(vm.project.sharedStyles.isEmpty).accessibilityIdentifier("style.export")
            if let style { Button("只导出「\(style.name)」…") { export([style]) } }
        } header: { Text("跨工程交换") } footer: {
            Text("只交换样式名、属性、标识与版本，不含画稿。合并仅更新同源的后续版本，冲突不会覆盖；独立副本不再同步。手动导入，不会后台刷新。")
        }
    }
    private func load(_ value: SharedStyle) {
        selected = value.id; name = value.name
        channels = value.values.channels
        if let v = value.values.fill { fill = v }
        if let v = value.values.stroke { stroke = v }
        if let v = value.values.width { width = v }
        brush = value.values.brush ?? StyleBrush()
    }
    private func preview(_ op: StyleBook.Edit,_ title: String) {
        do {
            approval = try StyleBook.Proposal(op,title:title,project:vm.project,epoch:vm.documentEpoch,revision:vm.revision)
        } catch { message = error.localizedDescription }
    }
    private func accept(_ proposal: StyleBook.Proposal) {
        approval = nil
        do {
            let result = try proposal.accepted(current:vm.project,epoch:vm.documentEpoch,revision:vm.revision)
            vm.mutate(label:proposal.title,coalesce:0) { $0 = result }
            if proposal.report.added == 1, let added = result.sharedStyles.last { load(added) }
            else if let refreshed = result.sharedStyles.first(where:{ $0.id == selected }) { load(refreshed) }
            else { selected = nil; name = "" }
            incoming = nil
            vm.showToast(proposal.report.summary)
        } catch { message = error.localizedDescription }
    }
    private func export(_ styles: [SharedStyle]) {
        do { output = try StyleLibraryFile(StylePack(styles:styles)); saving = true }
        catch { message = error.localizedDescription }
    }
    private func cancelRead() {
        request = UUID(); reading?.cancel(); reading = nil
    }
    private func read(_ url: URL) {
        cancelRead()
        incoming = nil
        let token = request, epoch = vm.documentEpoch
        reading = Task { @MainActor in
            let worker = Task.detached(priority:.userInitiated) { try Self.fileBytes(url) }
            defer { if token == request { reading = nil } }
            do {
                let data = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, token == request, epoch == vm.documentEpoch else { return }
                incoming = try StylePack.read(data)
            } catch {
                guard !Task.isCancelled, token == request, epoch == vm.documentEpoch else { return }
                message = error.localizedDescription
            }
        }
    }
    nonisolated private static func fileBytes(_ url: URL) throws -> Data {
        guard url.isFileURL else { throw StyleProblem.archive }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              (values.fileSize ?? 0) <= StylePack.limit else { throw StyleProblem.archive }
        let stream = try FileHandle(forReadingFrom:url)
        defer { try? stream.close() }
        var data = Data()
        while data.count <= StylePack.limit {
            try Task.checkCancellation()
            guard let chunk = try stream.read(upToCount:min(65536,StylePack.limit+1-data.count)),!chunk.isEmpty else { break }
            data.append(chunk)
        }
        guard data.count <= StylePack.limit else { throw StyleProblem.archive }
        return data
    }
}
