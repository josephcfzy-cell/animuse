import SwiftUI
import UniformTypeIdentifiers

private struct LuaSourceDocument: FileDocument {
    static var sourceType: UTType { UTType(filenameExtension: "lua", conformingTo: .plainText) ?? .plainText }
    static var readableContentTypes: [UTType] { [sourceType, .plainText] }
    let source: String
    init(_ source: String) { self.source = source }
    init(configuration: ReadConfiguration) throws {
        guard let data=configuration.file.regularFileContents else { throw LuaProgram.Problem.size }
        source = try LuaProgram.decodeScript(data)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        guard source.utf8.count <= LuaProgram.maximumBytes else { throw LuaProgram.Problem.size }
        return FileWrapper(regularFileWithContents: Data(source.utf8))
    }
}

/// No execution on appearance, template selection, file open or handoff.
/// Only this foreground workbench can issue a review and approve its result.
struct LuaWorkbench: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var source: String
    @State private var original: String
    @State private var preview: LuaProgram.Preview?
    @State private var status = ""
    @State private var problem = false
    @State private var importing = false
    @State private var exporting = false
    @State private var confirming = false
    @State private var chooseRecipe = false
    @State private var replacement: LuaTemplate?
    @State private var work: Task<Void,Never>?
    @State private var token = UUID()
    @FocusState private var typing: Bool

    init(template: LuaTemplate = .bounce) {
        _source = State(initialValue: template.source)
        _original = State(initialValue: template.source)
    }

    var body: some View {
        Form {
            scriptControls
            runControls
            if let preview { results(preview) }
            documentation
        }
        .navigationTitle("Lua 脚本工作台")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { cancel(); dismiss() }.accessibilityIdentifier("lua.done")
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("收起键盘") { typing=false }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [LuaSourceDocument.sourceType,.plainText,.data]) { result in
            switch result {
            case .success(let url): open(url)
            case .failure(let error): report(error)
            }
        }
        .fileExporter(isPresented: $exporting, document: LuaSourceDocument(source),
                      contentType: LuaSourceDocument.sourceType, defaultFilename: "Animuse.lua") { result in
            switch result {
            case .success: status="脚本已保存。"; problem=false; original=source
            case .failure(let error): report(error)
            }
        }
        .confirmationDialog("用新脚本替换尚未保存的文本？", isPresented: $chooseRecipe, titleVisibility: .visible) {
            Button("替换", role: .destructive) { replaceSource(replacement) }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("确认写入当前工程？", isPresented: $confirming, titleVisibility: .visible) {
            Button("应用已预演的操作") { commit() }.accessibilityIdentifier("lua.confirm")
            Button("取消", role: .cancel) {}
        } message: { Text("只应用下方已列出的改动，不会再次运行脚本。可一次撤销。") }
        .onChange(of: vm.documentEpoch) { _, _ in
            cancel(); preview=nil; status="工程已切换，请重新预演。"; problem=true
        }
        .onChange(of: vm.revision) { _, _ in
            if preview != nil || work != nil {
                cancel(); preview=nil; status="工程已更改，请重新预演。"; problem=true
            }
        }
        .onDisappear { cancel() }
    }

    private var scriptControls: some View {
        Section {
            Menu {
                ForEach(LuaTemplate.allCases) { recipe in
                    Button(recipe.title) { choose(recipe) }
                }
                Divider()
                Button("从“文件”打开本机脚本…") { choose(nil) }.accessibilityIdentifier("lua.open")
                Button("存储脚本到“文件”…") { typing=false; exporting=true }
                    .disabled(source.isEmpty || source.utf8.count > LuaProgram.maximumBytes)
            } label: {
                Label("模板与脚本文件",systemImage:"doc.text")
            }
            .disabled(work != nil)
            .accessibilityIdentifier("lua.recipes")
            TextEditor(text: Binding(get: { source }, set: { value in
                guard value.utf8.count <= LuaProgram.maximumBytes else {
                    preview=nil; status=LuaProgram.Problem.size.summary; problem=true; return
                }
                source=value; preview=nil; status=""; problem=false
            }))
            .focused($typing).font(.system(.footnote, design: .monospaced))
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .accessibilityLabel("Lua 脚本文本")
            .accessibilityIdentifier("lua.source")
            .frame(minHeight:230)
            .disabled(work != nil)
        } header: {
            Text("\(LuaProgram.engine) · \(vm.project.name)")
        } footer: {
            Text("只运行你信任且已阅读的脚本。仅处理当前工程，不读取其他文件、联网或自动运行。脚本文本不会随工程保存。")
        }
    }
    private var runControls: some View {
        Section {
            if work != nil {
                ProgressView("正在处理…")
                Button("取消",role:.cancel) { cancel() }
            } else {
                Button { run() } label: { Label("预演本地脚本",systemImage:"play.circle") }
                    .accessibilityIdentifier("lua.preview")
                    .disabled(source.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            if !status.isEmpty {
                Text(status).font(.footnote).foregroundStyle(problem ? Color.orange : Color.secondary)
                    .accessibilityIdentifier("lua.status")
            }
        } footer: {
            Text("从当前帧预演。所有参数、目标、帧号和预算均会校验；失败不写入工程。")
        }
    }
    private func results(_ draft: LuaProgram.Preview) -> some View {
        Section {
            Text("共 \(draft.edits.count) 条，涉及 \(draft.replacements) 次已有内容更改")
                .accessibilityIdentifier("lua.summary")
            DisclosureGroup("逐条查看操作") {
                ForEach(draft.edits) { item in
                    VStack(alignment:.leading,spacing:3) {
                        Text(item.target).font(.caption).foregroundStyle(.secondary)
                        Text(item.detail).font(.caption.monospacedDigit())
                            .foregroundStyle(item.overwrites ? Color.orange : Color.primary)
                    }
                }
            }
            Button("应用到当前工程…") { confirming = true }
                .accessibilityIdentifier("lua.apply")
                .disabled(!draft.changed || work != nil)
            Button("放弃预演",role:.cancel) { preview=nil; status="" }
                .accessibilityIdentifier("lua.cancel")
        } header: { Text("预演 · 尚未写入") }
    }
    private var documentation: some View {
        Section {
            DisclosureGroup("当前工程对象") {
                Text("骨骼 \(vm.project.bones.count) · 图层 \(vm.project.layers.count) · \(vm.project.frameClock.label) fps")
                ForEach(Array(vm.project.bones.prefix(1024).enumerated()),id:\.offset) { item in
                    Text("animuse.bones[\(item.offset+1)]  ·  \(item.element.name)")
                }
                ForEach(Array(vm.project.layers.prefix(1024).enumerated()),id:\.offset) { item in
                    Text("animuse.layers[\(item.offset+1)]  ·  \(item.element.name)")
                }
            }
            DisclosureGroup("脚本接口速查") {
                Text("""
                local a = animuse
                local id = a.layers[1].id
                a.key(id,"x",a.frame,50)
                a.label(id,"x",a.frame,"blue")
                a.marker(a.frame,"起拍")
                """).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                Text("a.frame 当前帧；a.last 末帧；a.fps 帧率。帧从 0 开始，数组从 1 开始。目标取 a.layers[i]、a.bones[i] 或 a.camera，传入 .id。")
                Text("a.get、a.hasKey 读取原轨，a.canKey(id, 通道名) 检测可写性。a.key、a.bezier、a.remove、a.label、a.mute、a.visible、a.marker 只产生预演。不可覆盖自动控制通道。")
                Text("骨骼与图层：x / y / rotation / scaleX / scaleY。图层另有 opacity；切换与画格轨可用 switchIndex，从 0 到 choices − 1。")
                Text("相机：x / y / zoom。首次移动需同时写 X/Y。多平面开启时可写 focus；三维镜头开启时可写 yaw / pitch / roll / orbitYaw / orbitPitch / dolly / fov。")
                Text("脚本上限 64 KiB，Lua 堆 4 MiB，最多 4,096 条编辑。只开放基础运算、受限 math、ipairs、type 和 assert。不兼容 Moho Lua 插件。")
            }
            DisclosureGroup("Lua 开源许可") {
                Text(LuaProgram.license).font(.caption).textSelection(.enabled)
            }
        }
        .font(.footnote)
    }

    private func report(_ error: Error) {
        status=error.localizedDescription; problem=true
    }
    private func cancel() {
        token=UUID(); work?.cancel(); work=nil
    }
    private func choose(_ recipe: LuaTemplate?) {
        typing=false
        if source.utf8.elementsEqual(original.utf8) { replaceSource(recipe) }
        else { replacement=recipe; chooseRecipe=true }
    }
    private func replaceSource(_ recipe: LuaTemplate?) {
        guard let recipe else { importing=true; return }
        source=recipe.source; original=source; preview=nil; problem=false; status=""
    }
    private func open(_ url: URL) {
        cancel()
        let id=token
        preview=nil; status=""; problem=false
        work=Task { @MainActor in
            defer { if id==token { work=nil } }
            let worker=Task.detached(priority:.userInitiated) {
                try LuaSourceReader.read(url)
            }
            do {
                let value=try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled, id==token else { return }
                source=value; original=value
                status="脚本已打开，尚未执行。"
            } catch {
                if !Task.isCancelled, id==token { report(error) }
            }
        }
    }
    private func run() {
        typing=false; cancel(); vm.pause(); preview=nil; status=""; problem=false
        let id=token, project=vm.project, playhead=vm.currentTime, text=source
        let epoch=vm.documentEpoch, revision=vm.revision
        work=Task { @MainActor in
            defer { if id==token { work=nil } }
            let worker=Task.detached(priority:.userInitiated) {
                try LuaProgram.prepare(source:text, project:project, playhead:playhead, epoch:epoch, revision:revision)
            }
            do {
                let draft=try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled, id==token else { return }
                guard vm.documentEpoch==epoch, vm.revision==revision,
                      text.utf8.elementsEqual(source.utf8) else { throw LuaProgram.Problem.stale }
                preview=draft
                if !draft.changed { status="预演没有改变工程。" }
            } catch {
                if !Task.isCancelled, id==token { report(error) }
            }
        }
    }
    private func commit() {
        guard let draft=preview, work==nil else { return }
        do {
            try vm.commitLuaPreview(draft,source:source)
            preview=nil; status="已应用 \(draft.edits.count) 条操作，可一次撤销。"; problem=false
        } catch { preview=nil; report(error) }
    }
}
