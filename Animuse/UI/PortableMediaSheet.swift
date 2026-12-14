import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct PortableMediaSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    private struct Request {
        let entry: PortableMedia.Entry?
        let intent: PortableMedia.Intent
        let revision: MediaRevision
        var routes: Bool = false
        var content: [UTType] {
            guard let target = entry?.id else { return [.image, .audio, .movie, .video] }
            switch target {
            case .image: return [.image]
            case .master, .clip: return [.audio]
            case .video: return [.movie, .video]
            }
        }
    }
    private struct Review {
        let preview: PortableMediaFiles.Preview
        let revision: MediaRevision
        let selected: URL?
    }

    @State private var request: Request?
    @State private var importing = false
    @State private var batch: Request?
    @State private var selection = PortableMediaFiles.Selection()
    @State private var review: Review?
    @State private var removal: Request?
    @State private var follow = false
    @State private var token = UUID()
    @State private var worker: Task<Void, Never>?
    @State private var problem: String?
    @State private var notice: String?
    private var busy: Bool { worker != nil || vm.portableMediaBusy }

    var body: some View {
        NavigationStack {
            List {
                if let notice {
                    Section { Text(notice).font(.callout).foregroundStyle(.secondary) }
                }
                if worker != nil {
                    HStack {
                        ProgressView()
                        Text("正在校验媒体…")
                        Spacer()
                        Button("取消") { stop() }.buttonStyle(.borderless)
                    }
                }
                if let review { confirm(review) }
                else if let batch {
                    Section("选择跨机媒体") {
                        PortableSelectionControls(selection:$selection,registering:batch.intent == .exact,
                            entries:PortableMedia.entries(in:vm.project),prefix:"media.routes",
                            add:{ request = batch; importing = true },
                            preview:{ inspect(batch,urls:selection.urls,assignments:selection.assignments) })
                            .disabled(busy || batch.revision != vm.mediaRevision)
                        if batch.revision != vm.mediaRevision {
                            Text("工程已改变，请取消后重新选择。").foregroundStyle(.red)
                        }
                    }
                } else { inventory }
            }
            .navigationTitle(review != nil ? "确认媒体更新" : batch != nil ? "选择跨机媒体" : "媒体管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(review == nil && batch == nil ? "完成" : "取消") {
                        if review == nil && batch == nil { stop(); dismiss() }
                        else { stop() }
                    }
                    .accessibilityIdentifier("media.close")
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: request?.content ?? [.data],
                          allowsMultipleSelection: request?.entry == nil) { result in
                if case .success(let urls) = result, let request {
                    if request.routes {
                        do { try selection.append(urls) } catch { report(error) }
                    } else { inspect(request, urls:urls) }
                }
                else if case .failure = result { problem = "未能打开文件，请重新选择。" }
                self.request = nil
            }
            .alert("本次未写入", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("好", role: .cancel) { problem = nil }
            } message: { Text(problem ?? "") }
            .confirmationDialog("解除指纹关联？本地素材和动画仍会保留。", isPresented: Binding(
                get: { removal != nil }, set: { if !$0 { removal = nil } }), titleVisibility: .visible,
                presenting: removal) { item in
                    Button("解除关联", role: .destructive) {
                        guard let entry = item.entry else { return }
                        do { try vm.detachMedia(entry, at: item.revision); notice = "已解除关联，可撤销。" }
                        catch { report(error) }
                    }
                    Button("取消", role: .cancel) {}
                }
        }
        .onAppear { vm.pause() }
        .onDisappear { stop() }
        .onChange(of: vm.documentEpoch) { _, _ in stop(); dismiss() }
        .onChange(of: phase) { _, state in if state == .background { stop() } }
    }

    @ViewBuilder private var inventory: some View {
        let items = PortableMedia.entries(in: vm.project)
        Section {
            if vm.watchedMedium != nil {
                Button("停止自动刷新", role: .destructive) {
                    vm.endMediaWatch()
                    notice = "已停止监看，保留最后可用版本。"
                }.accessibilityIdentifier("media.stop")
            }
            Button { choose(nil, .exact, routes:true) } label: {
                Label("登记跨机媒体",systemImage:"link.badge.plus")
            }.accessibilityIdentifier("media.register").disabled(busy || !items.contains { $0.stamp != nil })
            Button { choose(nil, .replace, routes:true) } label: {
                Label("刷新跨机媒体",systemImage:"arrow.triangle.2.circlepath")
            }.accessibilityIdentifier("media.updateRoutes").disabled(busy || !items.contains { $0.leaf != nil })
            Button { choose(nil, .exact) } label: {
                Label("批量匹配原件", systemImage: "doc.on.doc")
            }.accessibilityIdentifier("media.batch").disabled(busy || !items.contains { $0.stamp != nil })
        } header: {
            Text("跨设备重连")
        } footer: {
            Text("登记时选择内容完全相同的原件。换机后可选择同名新版，核对后批量更新；若只是改名，选「批量匹配原件」。一次最多 64 个文件，合计 128 MiB。不扫描目录，工程仅记录内容指纹及可选的相对位置摘要，不保存外部路径或读取权限。")
        }
        if items.isEmpty {
            Section {
                Text("先导入图像、视频参考或音频，再管理其来源。只读工程引用和网格缓存不在这里修改。")
                    .foregroundStyle(.secondary)
            }
        }
        ForEach(items) { item in
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: item.name).lineLimit(2)
                        if let stamp = item.stamp {
                            Text("SHA-256 · \(String(stamp.sha256.prefix(12)))")
                                .font(.caption.monospaced()).foregroundStyle(.secondary)
                        } else { Text("尚未关联来源").font(.caption).foregroundStyle(.secondary) }
                        if item.leaf != nil {
                            Text("已登记 · 可按同名更新").font(.caption).foregroundStyle(.secondary)
                        }
                        if let timing = item.samples {
                            Text("\(timing.count) 帧 · 源取样 \(timing.hold)/\(timing.fps) 秒 · 不含原声")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if vm.watchedMediaTargets.contains(item.id) { Image(systemName: "eye.fill").accessibilityLabel("自动刷新中") }
                    Menu {
                        if item.stamp != nil {
                            Button("重连原件…") { choose(item, .exact) }
                                .accessibilityIdentifier("media.exact.\(item.slot)")
                        }
                        Button(item.stamp == nil ? "关联并使用文件…" : "更新版本…") { choose(item, .replace) }
                            .accessibilityIdentifier("media.update.\(item.slot)")
                        if item.stamp != nil {
                            Button("解除关联", role: .destructive) {
                                removal = Request(entry: item, intent: .exact, revision: vm.mediaRevision)
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                    }.disabled(busy).accessibilityLabel("管理媒体 \(item.slot)")
                        .accessibilityIdentifier("media.item.\(item.slot)")
                }
            } header: { Text("#\(item.slot) · \(item.id.title)") }
        }
    }

    @ViewBuilder private func confirm(_ pending: Review) -> some View {
        let picks = pending.preview.choices
        let stale = pending.revision != vm.mediaRevision
        Section {
            LabeledContent("目标", value: "\(picks.count) 项")
            LabeledContent("原件大小", value: ByteCountFormatter.string(fromByteCount: Int64(pending.preview.byteCount), countStyle: .file))
            if pending.preview.isChange {
                Text("文件内容不同。确认后将使用新版本并更新指纹。").foregroundStyle(.orange)
            }
            if stale { Text("工程已改变，请取消后重新选择。").foregroundStyle(.red) }
            if pending.preview.registration {
                Text("仅登记已选相对位置摘要，可随工程移交。不会重解码或替换现有画面和声音。")
            }
            if pending.selected != nil || !pending.preview.sources.isEmpty {
                Toggle("此窗口前台自动刷新", isOn: $follow).disabled(busy)
                    .accessibilityIdentifier("media.follow")
                if follow {
                    Text("授权持续检查本次所选文件，内容变化时自动替换并按当前工程设置保存。已有监看将停止。退到后台、换工程或撤销即停止，不随工程包转移。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Button(pending.preview.registration ? "确认登记" : pending.preview.isChange ? "确认使用新版本" : "确认重连") { install(pending) }
                .disabled(stale || busy).accessibilityIdentifier("media.confirm")
        } footer: {
            Text("不改原文件。图像填入原图层范围，视频沿用原取样时间和曝光键；主音轨替换后不重新生成口型，混音片段更新后需重新应用混音。")
        }
        Section("本次影响的媒体") {
            ForEach(picks, id: \.target.id) { choice in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "#\(choice.target.slot) \(choice.target.id.title) · \(choice.target.name)")
                    if let job = pending.preview.sources.first(where: { $0.targets.contains(choice.target) }) {
                        Text(verbatim:job.relativeLabel)
                        if choice.source.stamp != choice.target.stamp { Text("同名新版").foregroundStyle(.orange) }
                    }
                    Text(String(choice.source.stamp.sha256.prefix(16))).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func choose(_ entry: PortableMedia.Entry?, _ intent: PortableMedia.Intent, routes:Bool = false) {
        notice = nil
        request = Request(entry: entry, intent: intent, revision: vm.mediaRevision, routes:routes)
        if routes { batch = request; selection = .init() }
        importing = true
    }

    private func inspect(_ input: Request, urls: [URL], assignments:[PortableMedia.Target:Int] = [:]) {
        guard input.revision == vm.mediaRevision else { report(PortableMedia.Problem.changed); return }
        let p = vm.project
        let key = UUID()
        token = key
        worker = Task { @MainActor in
            defer { if key == token { worker = nil } }
            do {
                let preview = try await Task.detached(priority: .userInitiated) {
                    if let entry = input.entry {
                        guard urls.count == 1, let url = urls.first else { throw PortableMedia.Problem.file }
                        return try PortableMediaFiles.preview(PortableMediaFiles.snapshot(url), for: entry, intent: input.intent)
                    }
                    if input.routes {
                        return try PortableMediaFiles.portable(urls,in:p,register:input.intent == .exact,assignments:assignments)
                    }
                    return try PortableMediaFiles.match(urls, in: p)
                }.value
                guard key == token, !Task.isCancelled else { return }
                guard input.revision == vm.mediaRevision else { throw PortableMedia.Problem.changed }
                follow = false
                review = Review(preview: preview, revision: input.revision, selected: input.entry == nil ? nil : urls.first)
            } catch {
                if key == token, !Task.isCancelled { report(error) }
            }
        }
    }

    private func install(_ pending: Review) {
        let key = UUID()
        token = key
        let directory = ProjectStore.audioDirectory
        worker = Task { @MainActor in
            defer { if key == token { worker = nil } }
            do {
                guard pending.revision == vm.mediaRevision else { throw PortableMedia.Problem.changed }
                let stage = try await PortableMediaFiles.stage(pending.preview, in: vm.project, directory: directory, decoder: .apple)
                guard key == token, !Task.isCancelled else { stage.discard(); return }
                let changed = try vm.commitMedia(stage, at: pending.revision)
                if !pending.preview.sources.isEmpty {
                    vm.endMediaWatch()
                    if follow {
                        vm.startMediaWatch(sources:pending.preview.sources,directory:directory,decoder:.apple)
                        notice = "正在前台监看 \(pending.preview.sources.count) 个文件。"
                    } else if pending.preview.registration {
                        notice = "已登记 \(pending.preview.choices.count) 项媒体，画面与声音未改。"
                    } else {
                        notice = changed ? "已更新同名媒体，可一次撤销。" : "本地内容与所选文件一致。"
                    }
                } else if follow, let url = pending.selected, let first = pending.preview.choices.first,
                   let item = PortableMedia.entries(in: vm.project).first(where: { $0.id == first.target.id }) {
                    vm.startMediaWatch(item: item, url: url, observed: first.source.version, directory: directory, decoder: .apple)
                    notice = "已确认来源，正在前台自动刷新。"
                } else {
                    notice = changed ? "已更新 \(pending.preview.choices.count) 项，可撤销。" : "本地内容与所选原件一致。"
                }
                review = nil; batch = nil; selection = .init()
                follow = false
            } catch { if key == token, !Task.isCancelled { report(error) } }
        }
    }

    private func report(_ error: Error) {
        if error is PortableMedia.Problem || error is PortableMediaFiles.RouteProblem || error is AudioArrangement.Problem { problem = error.localizedDescription }
        else { problem = "来源不可用或解码失败，已保留当前媒体。" }
    }
    private func stop() {
        worker?.cancel()
        token = UUID()
        worker = nil
        review = nil
        follow = false
        request = nil; batch = nil; selection = .init()
        removal = nil
    }
}

/// Both native media management and Studio handoffs use the same local-only
/// basket. Directory names never enter a model request or the chat history.
struct PortableSelectionControls: View {
    @Binding var selection: PortableMediaFiles.Selection
    let registering: Bool
    let entries: [PortableMedia.Entry]
    let prefix: String
    let add: () -> Void
    let preview: () -> Void

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("可分次从不同文件夹添加同名素材。核对相对位置后再预演；不会扫描目录。")
                .font(.footnote).foregroundStyle(.secondary)
            ForEach(Array(selection.labels.enumerated()),id:\.offset) { i,label in
                HStack {
                    Text(verbatim:"\(i+1) · "+label).font(.callout)
                    Spacer()
                    Button { selection.remove(i) } label: {
                        Image(systemName:"minus.circle").frame(width:36,height:36)
                    }.buttonStyle(.borderless)
                     .accessibilityLabel("移除第 \(i+1) 份文件")
                     .accessibilityIdentifier(prefix+".remove.\(i+1)")
                }
            }
            Button(selection.urls.isEmpty ? "选择素材" : "从其他文件夹继续添加") { add() }
                .buttonStyle(.borderless)
                .accessibilityIdentifier(prefix+".choose")
                .disabled(selection.urls.count >= 64)
            if registering && selection.urls.count > 1 {
                DisclosureGroup("指定同内容原件的目标（可选）") {
                    Text("若多份原件内容完全相同，请为每个对应目标选定来源。指定后仍需校验原件指纹。")
                        .font(.footnote).foregroundStyle(.secondary)
                    LazyVStack(alignment:.leading) {
                        ForEach(entries) { item in
                            if item.stamp != nil {
                                HStack {
                                    Text(verbatim:"#\(item.slot) · \(item.name)").lineLimit(2)
                                    Spacer()
                                    Picker("目标 \(item.slot) 的来源",selection:Binding(
                                        get:{ selection.assignments[item.id] ?? -1 },
                                        set:{ selection.assignments[item.id] = $0 < 0 ? nil : $0 }
                                    )) {
                                        Text("自动匹配").tag(-1)
                                        ForEach(Array(selection.labels.enumerated()),id:\.offset) { i,name in
                                            Text(verbatim:"\(i+1) · "+name).tag(i)
                                        }
                                    }.labelsHidden().pickerStyle(.menu)
                                     .accessibilityIdentifier(prefix+".target.\(item.slot)")
                                }
                            }
                        }
                    }
                }
                .accessibilityIdentifier(prefix+".assign")
            }
            if !selection.urls.isEmpty {
                Button("预演已选的 \(selection.urls.count) 份素材") { preview() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier(prefix+".preview")
            }
        }
    }
}
