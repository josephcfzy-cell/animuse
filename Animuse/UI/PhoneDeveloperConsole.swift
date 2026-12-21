import SwiftUI
import UniformTypeIdentifiers

struct PhoneDeveloperConsole: View {
    @EnvironmentObject private var vm: AppModel
    @AppStorage(PhoneLiveConfig.storageKey) private var saved = Data()
    @State private var entries: [DiagLog.Entry] = []
    @State private var reports: [URL] = []
    @State private var search = ""
    @State private var errorsOnly = false
    @State private var tab = 0
    @State private var draft = PhoneLiveConfig.sample
    @State private var remote = ""
    @State private var status = ""
    @State private var failed = false
    @State private var downloading = false
    @State private var importing = false
    @State private var downloadTask: Task<Void, Never>?
    @State private var confirmClear = false
    @State private var reportError = false

    private var filtered: [DiagLog.Entry] {
        entries.reversed().filter {
            (!errorsOnly || $0.category.hasPrefix("错误")) &&
            (search.isEmpty || $0.line.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        List {
            Picker("开发工具", selection: $tab) {
                Text("控制台").tag(0)
                Text("热配置").tag(1)
                Text("崩溃报告").tag(2)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("developer.tabs")
            if tab == 0 { console }
            else if tab == 1 { configuration }
            else { crashReports }
        }
        .safeAreaInset(edge:.bottom,spacing:0) {
            if tab == 1 && !status.isEmpty {
                Text(status)
                    .font(.callout)
                    .foregroundStyle(failed ? Color.orange : Color.primary)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding()
                    .background(.regularMaterial)
                    .accessibilityIdentifier("developer.config.status")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.workspaceBackdrop.ignoresSafeArea())
        .navigationTitle("开发调试")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let text = String(data: saved, encoding: .utf8), !text.isEmpty { draft = text }
            reload()
        }
        .task {
            while !Task.isCancelled {
                reload()
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { break }
            }
        }
        .onDisappear { downloadTask?.cancel() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let data = try handle.read(upToCount: PhoneLiveConfig.maximumBytes + 1) ?? Data()
                try stage(data)
            } catch { setStatus(error.localizedDescription, error: true) }
        }
        .confirmationDialog("删除本机崩溃报告？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("删除报告", role: .destructive) {
                do { try PhoneCrashReporter.shared.journal.clearReports(); reload() }
                catch { reportError = true }
            }
        }
    }

    @ViewBuilder private var console: some View {
        Section("运行状态") {
            LabeledContent("版本", value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?") + ")")
            LabeledContent("系统", value: UIDevice.current.systemVersion)
            LabeledContent("设备", value: AppModel.deviceModel)
            LabeledContent("AI 模式", value: vm.effectivePlannerKind.title)
            LabeledContent("Metal", value: vm.renderer == nil ? "未就绪" : (vm.renderer?.setupError == nil ? "就绪" : "初始化错误"))
            LabeledContent("图层数", value: String(vm.project.layers.count))
            LabeledContent("播放", value: vm.isPlaying ? "运行中" : "暂停")
            LabeledContent("纹理缓存", value: String(vm.renderer?.cache.cachedCount ?? 0))
            LabeledContent("当前时间", value: String(format: "%.2f s", vm.currentTime))
            Button("生成渲染诊断文件") {
                vm.debugDump()
                DiagLog.note("诊断", "已请求生成渲染诊断文件")
                reload()
            }
            if FileManager.default.fileExists(atPath: ProjectStore.documents.appendingPathComponent("animuse-debug.txt").path) {
                ShareLink(item: ProjectStore.documents.appendingPathComponent("animuse-debug.txt")) { Text("分享渲染诊断（可能包含图层名称）") }
            }
        }
        Section("实时日志（最近 400 条）") {
            TextField("搜索日志", text: $search).accessibilityIdentifier("developer.search")
            Toggle("仅显示错误", isOn: $errorsOnly)
            Button("复制筛选日志") { UIPasteboard.general.string = filtered.map(\.line).joined(separator: "\n") }
            ShareLink(item: filtered.map(\.line).joined(separator: "\n")) { Text("分享筛选日志") }
            if DiagLog.shared.writeFailed { Text("日志写盘失败").foregroundStyle(.orange) }
            Text("日志可能含模型摘要或用户内容，分享前请检查；不会自动上传。").font(.caption).foregroundStyle(.secondary)
            if filtered.isEmpty { Text("没有匹配日志").foregroundStyle(.secondary) }
            ForEach(filtered) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.stamp + " · " + entry.category).font(.caption2).foregroundStyle(.secondary)
                    Text(entry.message).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
        }
    }

    @ViewBuilder private var configuration: some View {
        Section("Live Config · 数据热更新") {
            Text("本地粘贴、文件导入或 HTTPS 下载 JSON。先检查，再应用；不下载或运行 Swift、Metal 或 Lua 代码。").font(.caption).foregroundStyle(.secondary)
            LabeledContent("保存状态", value: saved.isEmpty ? "未启用" : "已保存").accessibilityIdentifier("developer.config.state")
            TextEditor(text: $draft)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 180)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityIdentifier("developer.config.editor")
            Button("载入示例") { draft = PhoneLiveConfig.sample; setStatus("示例已载入，尚未应用。") }
            Button("导入 JSON 文件") { importing = true }
            TextField("HTTPS JSON 地址", text: $remote)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(downloading ? "下载中…" : "下载并检查（不自动应用）") { download() }
                .disabled(downloading || remote.isEmpty)
            Button("校验并应用") { apply() }
                .disabled(downloading || vm.chatBusy || vm.isPlanning || vm.filmAgent.isRunning)
                .accessibilityIdentifier("developer.config.apply")
            Button("清除保存配置", role: .destructive) {
                saved = Data()
                setStatus("已清除配置；当前编辑参数保留，下次打开工作区不再覆盖正常设置。")
            }.disabled(saved.isEmpty)
        }
        Section("支持的参数") {
            Text("颜色、画笔宽度、洋葱皮、骨骼显示、AI 快捷建议和云端模型名称。不会更改云端地址、API Key 或项目内容。")
            Text("配色只影响系统控件；建议可被后续对话更新。应用到当前窗口，已保存配置在打开工作区时加载。")
        }.font(.caption)
    }

    @ViewBuilder private var crashReports: some View {
        Section("Apple 崩溃 / 卡顿诊断") {
            Text("MetricKit 由系统异步交付诊断，可能延迟或没有报告。上次前台会话未结束只是线索，不等于崩溃。").font(.caption)
            if reportError { Text("报告读取或清理失败").foregroundStyle(.orange) }
            if reports.isEmpty { Text("暂无本机报告").accessibilityIdentifier("developer.crash.empty") }
            ForEach(reports, id: \.self) { file in
                VStack(alignment: .leading, spacing: 6) {
                    Text(file.lastPathComponent == "previous-session.txt" ? "上次前台会话异常结束线索" : "Apple MetricKit 诊断")
                    if file.pathExtension == "txt", let detail = try? String(contentsOf: file, encoding: .utf8) {
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                    if let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                        Text(date.formatted()).font(.caption2).foregroundStyle(.secondary)
                    }
                    ShareLink(item: file) { Label("手动分享报告", systemImage: "square.and.arrow.up") }
                }
            }
            Button("清空崩溃报告", role: .destructive) { confirmClear = true }.disabled(reports.isEmpty)
            Text("原始报告可能含调用栈和设备信息；只保留本机最近 5 份 MetricKit 报告，不自动上传。").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func reload() {
        let latest = DiagLog.shared.lines
        if entries != latest { entries = latest }
        do { let files = try PhoneCrashReporter.shared.journal.reports(); if reports != files { reports = files }; reportError = false }
        catch { reportError = true }
    }

    private func setStatus(_ text: String, error: Bool = false) { status = text; failed = error }

    private func stage(_ data: Data) throws {
        _ = try PhoneLiveConfig.decode(data)
        guard let text = String(data: data, encoding: .utf8) else { throw PhoneLiveConfig.Problem.shape }
        draft = text
        setStatus("配置校验通过，尚未应用。")
    }

    private func apply() {
        guard !vm.chatBusy, !vm.isPlanning, !vm.filmAgent.isRunning else { setStatus("请先完成当前 AI 任务。", error: true); return }
        do {
            let config = try PhoneLiveConfig.decode(Data(draft.utf8))
            let data = try JSONEncoder().encode(config)
            config.apply(to: vm)
            saved = data
            DiagLog.note("开发配置", "已应用白名单配置")
            setStatus("配置已应用，无需重新安装。")
        } catch { setStatus(error.localizedDescription, error: true) }
    }

    private func download() {
        guard !downloading else { return }
        let address = remote
        downloading = true
        downloadTask = Task { @MainActor in
            defer { downloading = false }
            do { let data = try await PhoneLiveConfig.fetch(address); try Task.checkCancellation(); try stage(data) }
            catch is CancellationError { }
            catch { if !Task.isCancelled { setStatus(error.localizedDescription, error: true) } }
        }
    }
}
