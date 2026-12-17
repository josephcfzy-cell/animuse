import SwiftUI

/// The queue belongs to this editor window, not to the sheet or a project.
@MainActor
struct BatchRenderSheet: View {
    @ObservedObject var queue: BatchRenderQueue
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var settings = BatchRenderSettings()
    @State private var documents: [ProjectStore.DocSummary] = []
    @State private var title = "合片"
    @State private var hasLoaded = false
    @State private var recovered: [BatchRecoveryShelf.Item] = []
    @State private var recoveryError: String?
    @State private var restoring: Task<Void, Never>?

    private var busy: Bool {
        vm.exportTask != nil || vm.isRecording || vm.filmInstallationInProgress ||
        vm.isPlanning || vm.chatBusy || vm.speechTask != nil || phase != .active
    }

    var body: some View {
        NavigationStack {
            List {
                if queue.isRestoring {
                    ProgressView("正在逐段校验已完成文件…")
                        .accessibilityIdentifier("batch.restoring")
                } else if queue.jobs.isEmpty && !recovered.isEmpty { recovery }
                controls
                if !queue.jobs.isEmpty { playlist }
                if !queue.isRunning && !queue.hasReel { sources }
            }
            .disabled(queue.isRestoring)
            .navigationTitle("渲染队列与合片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(queue.isRunning ? "停止并关闭" : "完成") {
                        queue.cancelAll()
                        dismiss()
                    }
                    .accessibilityIdentifier("batch.close")
                }
            }
            .refreshable { await refresh() }
            .task {
                settings = queue.settings
                await refresh()
            }
        }
        .interactiveDismissDisabled(queue.isRunning)
        .onChange(of: phase) { _, state in
            if state == .background { restoring?.cancel(); queue.cancelAll() }
        }
        .onDisappear { restoring?.cancel(); queue.cancelAll() }
    }

    private func refresh() async {
        let list = await Task.detached(priority: .utility) { ProjectStore.listDocuments() }.value
        guard !Task.isCancelled else { return }
        recovered = await BatchRenderQueue.recoveries.available()
        guard !Task.isCancelled else { return }
        documents = list
        hasLoaded = true
    }

    private var recovery: some View {
        Section {
            ForEach(recovered) { item in
                Button {
                    guard !busy, !queue.isRestoring else { return }
                    recoveryError = nil
                    restoring = Task { @MainActor in
                        do {
                            try await BatchRenderQueue.recoveries.restore(item, to: queue)
                            settings = queue.settings
                            recovered.removeAll { $0.id == item.id }
                        } catch {
                            if !Task.isCancelled { recoveryError = BatchRenderProblem.checkpoint.localizedDescription }
                        }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(item.title, systemImage: "arrow.counterclockwise.circle").lineLimit(1)
                        Text("\(item.date.formatted()) · 已记录完成 \(item.completed)/\(item.count) 项")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(busy).accessibilityIdentifier("batch.restore")
            }
            if let recoveryError { Text(recoveryError).foregroundStyle(.red) }
        } header: {
            Text("恢复中断的队列")
        } footer: {
            Text("只恢复列表，不自动渲染。已完成且校验通过的片段会复用；未完成项将复核已缓存的画面段，只重算缺失或损坏的部分。待渲染项使用本机最新保存版本，修改过已完成的工程，可点「重排此段」并重新合片。")
        }
    }

    private var summary: String {
        let completed = queue.jobs.filter { if case .completed = $0.state { return true }; return false }.count
        let failed = queue.jobs.filter { if case .failed = $0.state { return true }; return false }.count
        let cancelled = queue.jobs.filter { $0.state == .cancelled }.count
        return "已完成 \(completed)/\(queue.jobs.count) · 失败 \(failed) · 已取消 \(cancelled)"
    }

    private var controls: some View {
        Section {
            if let warning = queue.checkpointWarning {
                Text(warning).foregroundStyle(.red).accessibilityIdentifier("batch.checkpointWarning")
            }
            if !queue.jobs.isEmpty {
                Text(summary).monospacedDigit().font(.footnote)
                    .accessibilityIdentifier("batch.summary")
            }
            if queue.isRunning {
                if queue.checkingGrid {
                    ProgressView("合片预检：正在核对各段尺寸、帧率与声音…")
                        .accessibilityIdentifier("batch.grid")
                }
                Button(role: .destructive) { queue.cancelAll() } label: {
                    Label("停止全部", systemImage: "stop.circle")
                }
                .accessibilityIdentifier("batch.stop")
            } else {
                Button {
                    guard !busy else { return }
                    vm.pause()
                    queue.start(settings: settings)
                } label: {
                    Label("开始队列", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).disabled(!queue.canStart || busy)
                .accessibilityIdentifier("batch.start")
                if busy {
                    Text("请等待当前导出、录音或 AI 任务结束。").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("保留工程音频", isOn: $settings.includeAudio)
                    .accessibilityIdentifier("batch.audio")
                Toggle("半尺寸预览（50%）", isOn: $settings.halfSize)
                    .accessibilityIdentifier("batch.half")
                Picker("中断恢复", selection: $settings.segmentSeconds) {
                    Text("按工程设定").tag(Int?.none)
                    Text("不分段").tag(Optional(0))
                    ForEach([1,5,10,30,60,120,300,600],id: \.self) { t in
                        Text("每 \(t) 秒").tag(Optional(t))
                    }
                }.accessibilityIdentifier("batch.segments")
                Text("短段可减少重算，但需更多空间。缓存只存画面；整段完成后再加入原主音轨。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("高画质 MP4 · 各工程原帧率")
        } footer: {
            Text("设置用于待渲染项。展开「本段设置」可改尺寸或单独静音；队列关闭音频时所有新片段均静音。每项开始时读取本机已保存版本，不切换或保存当前工程。退到后台会停止未完成任务。")
        }
    }

    private var playlist: some View {
        Section {
            ForEach(Array(queue.jobs.enumerated()), id: \.element.id) { index, job in
                row(job, index: index)
            }
            if !queue.isRunning {
                if queue.canAssemble {
                    TextField("合片名称", text: $title).accessibilityIdentifier("batch.title")
                    Button { _ = queue.appendReel(title: title) } label: {
                        Label("追加合片", systemImage: "film.stack")
                    }
                    .accessibilityIdentifier("batch.reel")
                }
                if queue.jobs.contains(where: { $0.canRetry }) {
                    Button("仅重排未完成项") { queue.retryUnfinished() }
                        .accessibilityIdentifier("batch.retryUnfinished")
                }
                if queue.jobs.contains(where: { $0.state != .pending }) {
                    Button("整批重新排队") { queue.prepareAgain() }
                        .accessibilityIdentifier("batch.repeat")
                }
                Button("清空列表", role: .destructive) { queue.clear() }
                    .accessibilityIdentifier("batch.clear")
            }
        } header: {
            Text("顺序 · \(queue.jobs.count)/\(BatchRenderQueue.maximumJobs)")
        } footer: {
            Text("两段起可追加合片，占一个任务。需相同导出尺寸和帧率，按顺序硬切，单片及合片最长 60 分钟。先移除合片才能改顺序。清空或重排不删除已导出文件。")
        }
    }

    private func itemControls(_ job: BatchJob, index: Int) -> some View {
        // Resolve against identity on every read: one project may occur
        // more than once, and the list can be reordered between updates.
        let options = Binding<BatchItemOptions>(
            get: { queue.jobs.first(where: { $0.id == job.id })?.itemOptions ?? job.itemOptions },
            set: { _ = queue.setItemOptions($0, for: job.id) }
        )
        return DisclosureGroup {
            Picker("尺寸", selection: options.halfSize) {
                Text("跟随队列").tag(Bool?.none)
                Text("原尺寸").tag(Optional(false))
                Text("半尺寸（50%）").tag(Optional(true))
            }
            .accessibilityIdentifier("batch.itemSize.\(index)")
            Toggle("本段始终静音", isOn: options.muted)
                .accessibilityIdentifier("batch.itemMute.\(index)")
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("本段设置")
                Text(job.itemOptions.summary(settings)).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("batch.item.\(index)")
    }

    @ViewBuilder
    private func row(_ job: BatchJob, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("\(index + 1). \(job.title)", systemImage: job.isReel ? "film.stack" : "film")
                .font(.subheadline.weight(.semibold)).lineLimit(2)
            if let spans = job.slices {
                Text("段 \(spans.completed)/\(spans.total) · 已复用 \(spans.reused) 段 · 最近帧 \(spans.lastSpan.lowerBound)–\(spans.lastSpan.upperBound-1)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityIdentifier("batch.slices.\(index)")
            }
            switch job.state {
            case .pending:
                if !job.isReel && !queue.isRunning { itemControls(job, index: index) }
                HStack {
                    Text("等待中").foregroundStyle(.secondary)
                    if queue.isRunning && !queue.checkingGrid {
                        Spacer()
                        Button("跳过") { queue.cancel(job.id) }
                            .accessibilityIdentifier("batch.skip.\(index)")
                    }
                }
            case .rendering, .cancelling:
                ProgressView(value: job.progress)
                HStack {
                    Text(job.state == .cancelling ? "正在停止…" : "渲染中 \(Int(job.progress * 100))%")
                        .monospacedDigit()
                    Spacer()
                    if job.state == .rendering {
                        Button("取消此项") { queue.cancel(job.id) }
                            .accessibilityIdentifier("batch.cancel.\(index)")
                    }
                }
            case .cancelled: Text("已取消").foregroundStyle(.secondary)
            case .failed(let reason): Text(reason).foregroundStyle(.red).accessibilityIdentifier("batch.error.\(index)")
            case .completed(let movie):
                let spec = movie.spec
                Text("\(spec.width) × \(spec.height) · \(spec.clockLabel) fps · \(spec.frames) 帧 · \(spec.hasAudio ? "有声" : "无声")")
                    .monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityIdentifier("batch.done.\(index)")
                ShareLink(item: movie.url) {
                    Label("分享 MP4", systemImage: "square.and.arrow.up")
                }
                .disabled(queue.isRunning)
                .accessibilityIdentifier("batch.share.\(index)")
            }
            if !queue.isRunning {
                HStack(spacing: 20) {
                    if !job.isReel, case .completed = job.state {
                        Button("重排此段") { queue.redoDocument(job.id) }
                            .accessibilityIdentifier("batch.redo.\(index)")
                    }
                    if job.canRetry {
                        Button("重新排队") { queue.retry(job.id) }.accessibilityIdentifier("batch.retry.\(index)")
                    }
                    if !queue.hasReel {
                        Button { queue.move(job.id, by: -1) } label: { Image(systemName: "arrow.up") }
                            .accessibilityLabel("上移").disabled(index == 0)
                            .accessibilityIdentifier("batch.up.\(index)")
                        Button { queue.move(job.id, by: 1) } label: { Image(systemName: "arrow.down") }
                            .accessibilityLabel("下移").disabled(index + 1 == queue.jobs.count)
                            .accessibilityIdentifier("batch.down.\(index)")
                    }
                    Spacer()
                    if !queue.hasReel || job.isReel {
                        Button("移除", role: .destructive) { queue.remove(job.id) }
                            .accessibilityIdentifier("batch.remove.\(index)")
                    }
                }
                .padding(.vertical, 5)
            }
        }
        .font(.footnote)
        .buttonStyle(.borderless)
    }

    private var sources: some View {
        Section("添加本机工程 · 可重复") {
            if !hasLoaded { ProgressView() }
            else if documents.isEmpty { Text("请先在工程库保存工程，再下拉刷新。").foregroundStyle(.secondary) }
            else if !queue.hasRoom { Text("队列已满，请先移除部分任务。") }
            else {
                ForEach(Array(documents.enumerated()), id: \.element.id) { index, document in
                    Button {
                        _ = queue.addDocument(id: document.id, title: document.name)
                    } label: {
                        HStack {
                            Image(systemName: "plus.circle.fill")
                            VStack(alignment: .leading) {
                                Text(document.name).lineLimit(1)
                                Text(document.modified.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("batch.add.\(index)")
                }
            }
        }
    }
}
