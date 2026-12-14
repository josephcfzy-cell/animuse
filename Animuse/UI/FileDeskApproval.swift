import SwiftUI
import UniformTypeIdentifiers

/// SwiftUI owns the platform permissions. A model cannot select a file, open
/// a window, set a share target, or cause an implicit iCloud account change.
struct FileDeskApproval: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsWindows
    let handoff: StudioHandoff
    let proposal: StudioFileDesk.Proposal
    @State private var choosing = false
    @State private var source: URL?
    @State private var badFile = false
    @State private var choosingBackup = false

    private var mode:StudioFileDesk.Mode { proposal.request.mode }
    private var valid:Bool {
        handoff.matches(epoch:vm.documentEpoch,revision:vm.revision) &&
        vm.pendingStudioHandoff?.id == handoff.id && vm.fileDeskReady(proposal)
    }
    private var allowed:Bool {
        valid && (mode != .restore || source != nil) && (mode != .window || supportsWindows)
    }
    private var actionTitle:String {
        switch mode {
        case .cloud: return "确认写入 iCloud 云盘"
        case .cancel: return "确认取消当前导出"
        case .restore: return "恢复为新工程"
        case .share: return "准备副本，稍后选择分享对象"
        default: return mode.title
        }
    }
    var body:some View {
        if mode == .celShelf { CelTransferView(handoff:handoff) }
        else { standard }
    }
    private var standard:some View {
        Form {
            Section("核对范围") {
                Text(verbatim:proposal.explanation)
                if mode != .restore {
                    LabeledContent("当前工程",value:proposal.snapshot.name)
                }
                if let result = proposal.result, let stamp = proposal.stamp {
                    LabeledContent("导出结果",value:result.lastPathComponent)
                    LabeledContent("大小",value:ByteCountFormatter.string(fromByteCount:Int64(stamp.size),countStyle:.file))
                } else if mode != .restore && mode != .cancel {
                    LabeledContent("图层",value:String(proposal.snapshot.layers.count))
                    LabeledContent("外部工程引用",value:String(proposal.snapshot.linkedSceneList.count))
                    if !proposal.audio.isEmpty {
                        DisclosureGroup("包含的本机音源（\(proposal.audio.count)）") {
                            ForEach(proposal.audio.keys.sorted(),id:\.self) { key in
                                Text(verbatim:key).font(.caption).textSelection(.enabled)
                            }
                        }
                    }
                    Text("保存当前窗口的快照，包括隐藏图层、嵌入素材、标注及音源。不会刷新外部引用。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if mode == .restore {
                Section("来源") {
                    Button(source == nil ? "选择原生工程包" : "重新选择工程包") { choosing = true }
                        .accessibilityIdentifier("fileDesk.choose")
                    if vm.cloudAvailable, ProjectStore.cloudDirectory != nil {
                        Button("选择 Animuse 的 iCloud 备份") { choosingBackup = true }
                            .accessibilityIdentifier("fileDesk.cloudPicker")
                    }
                    if let source { Text(verbatim:source.lastPathComponent).font(.caption) }
                    if badFile { Text("请选择 .animuse-pack 文件。").foregroundStyle(.red) }
                }
            }
            Section {
                if mode == .window && !supportsWindows {
                    Text("此设备不支持多窗口。可改用「复制当前工程」。").foregroundStyle(.secondary)
                }
                if !valid { Text("工程或文件已变化，请取消并重新请求。").foregroundStyle(.red) }
                Button(actionTitle) {
                    guard allowed else { return }
                    if mode == .window {
                        let open = openWindow
                        vm.fileDeskSession.window = (proposal.id,{ id in open(value:DocWindow(id:id)) })
                    }
                    vm.finishStudioHandoff(handoff,confirm:true,selectedFile:source)
                }
                .buttonStyle(.borderedProminent).disabled(!allowed)
                .accessibilityIdentifier("fileDesk.confirm." + mode.rawValue)
            }
        }
        .navigationTitle(mode.title)
        .sheet(isPresented:$choosingBackup) {
            FileDeskBackupPicker { url in
                source = url; badFile = false; choosingBackup = false
            }
        }
        .fileImporter(isPresented:$choosing,allowedContentTypes:[ProjectStore.packType],allowsMultipleSelection:false) { result in
            guard case .success(let files) = result, files.count == 1, let url = files.first,
                  url.isFileURL, url.pathExtension.lowercased() == "animuse-pack" else {
                badFile = true; source = nil; return
            }
            source = url; badFile = false
        }
    }
}

/// The app's iCloud container can be private to Animuse, so recovering an
/// archive cannot depend on it also being visible in the Files application.
/// Enumerate metadata only after an explicit tap. Selection is not consent.
private struct FileDeskBackupPicker:View {
    struct Backup:Identifiable {
        let url:URL
        let date:Date
        var id:URL { url }
    }
    let pick:(URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var archives:[Backup]?
    @State private var failed = false
    var body:some View {
        NavigationStack {
            Group {
                if failed {
                    ContentUnavailableView("暂时无法访问 iCloud",systemImage:"icloud.slash")
                } else if let archives {
                    if archives.isEmpty {
                        ContentUnavailableView("本机尚未同步可恢复的工程包",systemImage:"icloud")
                    } else {
                        List(archives) { archive in
                            Button {
                                pick(archive.url)
                            } label: {
                                VStack(alignment:.leading,spacing:5) {
                                    Text(verbatim:archive.url.deletingPathExtension().lastPathComponent)
                                        .font(.body).lineLimit(2)
                                    Text(archive.date,format:.dateTime.year().month().day().hour().minute().second())
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else { ProgressView("读取备份列表") }
            }
            .navigationTitle("iCloud 工程包")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
            }
            .task {
                guard let folder = ProjectStore.cloudDirectory else { failed = true; return }
                let candidates = await Task.detached(priority:.userInitiated) { () -> [Backup]? in
                    let keys:Set<URLResourceKey> = [.isRegularFileKey,.isSymbolicLinkKey,.contentModificationDateKey]
                    guard let files = try? FileManager.default.contentsOfDirectory(at:folder,
                        includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles]) else { return nil }
                    return files.compactMap { file -> Backup? in
                        guard file.pathExtension.lowercased() == "animuse-pack",
                              let info = try? file.resourceValues(forKeys:keys),info.isRegularFile == true,
                              info.isSymbolicLink != true, let date = info.contentModificationDate else { return nil }
                        return Backup(url:file,date:date)
                    }.sorted { $0.date > $1.date }
                }.value
                guard !Task.isCancelled else { return }
                guard let candidates, ProjectStore.cloudDirectory == folder else { failed = true; return }
                archives = candidates
            }
        }
    }
}

/// Never invoke sharing automatically, even after approving a file copy.
struct FileDeskDeliveryPresenter:ViewModifier {
    @EnvironmentObject private var vm:AppModel
    func body(content:Content) -> some View {
        let presentedID = vm.fileDeskSession.delivery?.id
        content.sheet(item:Binding<StudioFileDesk.Delivery?>(
            get: {
                guard vm.pendingStudioHandoff == nil,
                      vm.pendingStudioReview == nil, let d = vm.fileDeskSession.delivery,
                      d.epoch == vm.documentEpoch else { return nil }
                return d
            },
            set:{ value in
                if value == nil, let presentedID, presentedID == vm.fileDeskSession.delivery?.id,
                   vm.pendingStudioHandoff == nil, vm.pendingStudioReview == nil {
                    vm.fileDeskSession.delivery = nil
                }
            }
        )) { result in
            NavigationStack {
                Form {
                    Section("已保存到本机") {
                        Label(result.url.lastPathComponent,systemImage:"doc.badge.checkmark")
                            .textSelection(.enabled)
                        if ["animuse-pack","animuse"].contains(result.url.pathExtension.lowercased()) {
                            Text("工程包可能包含隐藏内容及原始音源。请确认分享对象可以查看全部内容。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        ShareLink(item:result.url) {
                            Label("存储到文件或分享",systemImage:"square.and.arrow.up")
                        }.accessibilityIdentifier("fileDesk.share")
                    }
                }
                .navigationTitle("已生成副本")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.confirmationAction) {
                        Button("完成") { vm.fileDeskSession.delivery = nil }
                            .accessibilityIdentifier("fileDesk.done")
                    }
                }
            }.presentationDetents([.medium,.large])
        }
        .onChange(of:vm.documentEpoch) { _,epoch in
            if vm.fileDeskSession.delivery?.epoch != epoch { vm.fileDeskSession.delivery = nil }
            vm.fileDeskSession.window = nil
        }
    }
}

/// Shared by the native drawing tools and both AI surfaces. A numbered AI
/// command pins every parameter. A generic request allows manual choices.
struct CelTransferView: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let handoff: StudioHandoff?
    var root: UUID? = nil
    var start = 0
    var count = 1
    @State private var ticket: StudioFileDesk.CelTicket?
    @State private var source: StudioFileDesk.CelSource?
    @State private var review: StudioFileDesk.CelReview?
    @State private var choice = CelExposure.Transfer()
    @State private var choosing = false
    @State private var message = ""
    @State private var work: Task<Void,Never>?
    private var valid: Bool { ticket.map { vm.celTransferReady($0) } ?? false }
    private var pinned: Bool { ticket?.preset != nil }

    var body: some View {
        Form {
            Section("本机画稿") {
                if pinned { Text(verbatim:choice.description).font(.headline) }
                Button(source == nil ? "选择 .animuse-pack 工程包" : "重新选择工程包") {
                    choosing = true
                }.accessibilityIdentifier("celTransfer.choose").disabled(!valid || work != nil)
                if let source {
                    LabeledContent("来源",value:source.project.name)
                    Text("来源 \(source.project.frameClock.label) fps → 当前 \(vm.project.frameClock.label) fps。按帧数放置，保留本地矢量、笔触和画稿内部动画的绝对秒数。不会复制源轨变换、声音或其他工程内容。")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("源文件只读，不会送给模型。先在来源工程中使用“打包当前工程”，再在这里选择工程包。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let source, let ticket {
                options(source.project,ticket.before)
                    .disabled(pinned || work != nil || !valid)
                Section {
                    Button("预演写入") { preview(source) }
                        .accessibilityIdentifier("celTransfer.preview").disabled(!valid || work != nil)
                }
            }
            if work != nil { ProgressView("正在准备…") }
            if !message.isEmpty { Text(verbatim:message).foregroundStyle(.red) }
            if ticket != nil && !valid { Text("工程或编辑状态已变化，请退出后重试。").foregroundStyle(.red) }
            if let review, let ticket, review.choice == choice {
                Section("确认前核对") {
                    Text(verbatim:review.summary).accessibilityIdentifier("celTransfer.summary")
                    if choice.content != .library {
                        CelFrameComparison(before:ticket.before,review:review).id(review.result.root)
                    }
                    ForEach(review.result.mapped.keys.sorted(),id:\.self) { index in
                        if let id = review.result.mapped[index], let layer = review.result.project.layer(id) {
                            HStack {
                                thumbnail(layer)
                                Text("#\(index) · \(layer.name)")
                                Spacer()
                                Text(ticket.before.layer(id) == nil ? "新增" : "复用")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button("确认导入，可一次撤销") {
                        do {
                            try vm.commitCelTransfer(review,ticket:ticket)
                            if handoff == nil { dismiss() }
                        } catch { message = error.localizedDescription }
                    }.buttonStyle(.borderedProminent)
                        .disabled(!valid || work != nil)
                        .accessibilityIdentifier("celTransfer.commit")
                }
            }
        }
        .navigationTitle("跨工程画稿库")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard ticket == nil else { return }
            do {
                vm.pause()
                let token = try vm.celTransferTicket(handoff)
                ticket = token
                let selected = root ?? vm.selectedCelTrack
                let index = CelExposure.orderedTracks(in:token.before).firstIndex { $0.id == selected } ?? -1
                let last = max(0,CelExposure.sheetFrameCount(in:token.before) - 1)
                let cursor = Int(exactly:(vm.currentTime * token.before.frameRate).rounded()) ?? 0
                choice = token.preset ?? .init(destination:index,start:min(last,max(0,handoff == nil ? start : cursor)),count:count)
            } catch { message = error.localizedDescription }
        }
        .onDisappear { work?.cancel() }
        .onChange(of:choice) { _,_ in review = nil; message = "" }
        .fileImporter(isPresented:$choosing,allowedContentTypes:[ProjectStore.packType],allowsMultipleSelection:false) { response in
            guard case .success(let urls) = response, urls.count == 1, let file = urls.first,
                  let ticket, valid, work == nil else { return }
            review = nil; source = nil; message = ""
            work = Task { @MainActor in
                defer { work = nil }
                do {
                    let shelf = try await ticket.read(file)
                    guard !Task.isCancelled, valid else { return }
                    if !pinned { choice.source = 0; choice.slot = 0 }
                    source = shelf
                } catch { message = error.localizedDescription }
            }
        }
    }

    @ViewBuilder
    private func options(_ project: Project, _ before: Project) -> some View {
        let tracks = CelExposure.orderedTracks(in:project)
        let destinations = CelExposure.orderedTracks(in:before)
        Section("选择范围 · 编号从 0 开始") {
            Picker("源轨",selection:$choice.source) {
                ForEach(tracks.indices,id:\.self) { i in Text("#\(i) \(tracks[i].name)").tag(i) }
            }.onChange(of:choice.source) { _,_ in if !pinned { choice.slot = 0 } }
            Picker("内容",selection:$choice.content) {
                ForEach(CelExposure.Transfer.Content.allCases,id:\.self) { item in Text(item.title).tag(item) }
            }.onChange(of:choice.content) { _,mode in
                if !pinned {
                    choice.slot = 0
                    if mode == .library { choice.start = 0; choice.count = 1; choice.insert = false }
                }
            }
            if choice.content == .drawing, tracks.indices.contains(choice.source),
               let list = try? CelExposure.drawingLibrary(rootID:tracks[choice.source].id,in:project) {
                Picker("画稿",selection:$choice.slot) {
                    ForEach(list) { item in
                        Text("#\(item.index) \(item.layer.name) · \(item.uses) 个切点").tag(item.index)
                    }
                }.accessibilityIdentifier("celTransfer.drawing")
            } else if choice.content == .strip {
                number("源起帧",value:$choice.slot)
            }
            Picker("目标轨",selection:$choice.destination) {
                Text("新轨").tag(-1)
                ForEach(destinations.indices,id:\.self) { i in Text("#\(i) \(destinations[i].name)").tag(i) }
            }
            if choice.content != .library {
                number("目标起帧",value:$choice.start)
                number("帧数（1–4000）",value:$choice.count)
                Picker("放置方式",selection:$choice.insert) {
                    Text("覆盖选区").tag(false)
                    Text("插入并后移").tag(true)
                }.pickerStyle(.segmented)
            }
            Toggle("复用已有且未改动的画稿",isOn:$choice.reuse)
            Text("源或本机画稿改动过就另建一张。关闭复用则创建独立副本，同次导入内的重复曝光仍共用画稿。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func number(_ title:String, value:Binding<Int>) -> some View {
        LabeledContent(title) {
            TextField(title,value:value,format:.number.grouping(.never))
                .keyboardType(.numberPad).multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder private func thumbnail(_ layer:Layer) -> some View {
        if let art = layer.art, !art.isEmpty,
           let raster = VectorRasterizer.rasterize(art,scale:CGFloat(96/max(1,max(art.bounds.width,art.bounds.height)))) {
            Image(decorative:raster.image,scale:1).resizable().scaledToFit().frame(width:44,height:44)
        } else { Image(systemName:"square.dashed").frame(width:44,height:44) }
    }
    private func preview(_ shelf:StudioFileDesk.CelSource) {
        guard work == nil, valid else { return }
        review = nil; message = ""
        let input = choice
        work = Task { @MainActor in
            defer { work = nil }
            do {
                let result = try await shelf.preview(input)
                guard !Task.isCancelled, choice == input, valid else { return }
                review = result
            } catch { message = error.localizedDescription }
        }
    }
}

private struct CelFrameComparison: View {
    let before: Project
    let review: StudioFileDesk.CelReview
    @State private var original = false
    @State private var offset = 0
    @State private var image: UIImage?
    @State private var failed = false
    @State private var painter = ReviewPainter()
    private var frame: Int { review.choice.start + offset }
    var body: some View {
        Picker("画面对照",selection:$original) {
            Text("修改前").tag(true)
            Text("修改后").tag(false)
        }.pickerStyle(.segmented)
        ZStack {
            Checkerboard()
            if let image { Image(uiImage:image).resizable().scaledToFit() }
            else if failed { Text("当前帧无法渲染").padding().background(.regularMaterial) }
            else { ProgressView() }
        }
        .frame(height:200).clipShape(RoundedRectangle(cornerRadius:12))
        .task(id:original ? -frame-1 : frame) {
            image = nil; failed = false
            let p = original ? before : review.result.project
            let bytes = await painter.image(p,at:p.frameClock.seconds(frame))
            guard !Task.isCancelled else { return }
            image = bytes.flatMap { UIImage(data:$0) }
            failed = image == nil
        }
        Stepper("第 \(frame) 帧",value:$offset,in:0...(review.choice.count-1))
    }
}
