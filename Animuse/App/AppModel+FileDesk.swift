import Foundation

extension StudioFileDesk {
    struct Proposal {
        let id = UUID()
        let request: Request
        let snapshot: Project
        let storage: FileDeskStorage
        let audio: [String:FileDeskStorage.Stamp]
        let result: URL?
        let stamp: FileDeskStorage.Stamp?
        let exporting: UUID?
        let cloud: URL?
        let accountMatches: () -> Bool

        var copyTitle:String {
            request.name.isEmpty ? DocumentLibrary.safeStem(snapshot.name) + " 副本" : request.name
        }
        var explanation:String {
            let tracks = "包含工程和 \(audio.count) 个独立音源，不含外链原件或其他工程。"
            switch request.mode {
            case .celShelf: return "请手动选择工程包，核对画稿和曝光，再写入当前工程。不会恢复整个工程，也不导入音轨。" + (request.shelf.map { " 预设：" + $0.description } ?? "")
            case .clone: return "将此窗口的当前内容另存为「\(copyTitle)」。\(tracks)不切换、不覆盖原工程。"
            case .window: return "新建「\(copyTitle)」，再请求 iPad 打开独立窗口。\(tracks)即使新窗口未打开，副本仍在工程列表。"
            case .pack: return "在本机生成新的工程包。\(tracks)不自动上传或发送。"
            case .cloud: return "在当前 Apple 账户的 iCloud 云盘写入新的工程包。\(tracks)这不会开启自动同步。"
            case .restore: return "从你选择的本机或 iCloud 工程包恢复为独立工程。只接受 Animuse 原生完整包，不覆盖当前工程。"
            case .save: return "将最近的 \(result?.pathExtension.uppercased() ?? "") 导出结果另存到本机，不覆盖原文件。"
            case .share: return "先准备最近导出结果的本机副本。分享对象和存储位置由你在系统面板中选择，不会自动发送。"
            case .cancel: return "只取消当前窗口正在进行的单次导出。不影响批渲染队列或已生成的文件。"
            }
        }

        func perform(_ selected:URL?) throws -> Receipt {
            switch request.mode {
            case .clone,.window:
                let id = try storage.clone(snapshot,audioSources:audio,title:copyTitle)
                return .document(id)
            case .restore:
                guard let selected else { throw FileDeskStorage.Problem.pack }
                return .document(try storage.restore(selected))
            case .pack: return .local(try storage.makePack(snapshot,audioSources:audio))
            case .cloud:
                guard let cloud else { throw FileDeskStorage.Problem.cloud }
                return .drive(try storage.backup(snapshot,audioSources:audio,to:cloud,accountMatches:accountMatches))
            case .save,.share:
                guard let result, let stamp else { throw FileDeskStorage.Problem.missing }
                return .local(try storage.duplicateResult(result,matching:stamp))
            case .cancel,.celShelf: throw FileDeskStorage.Problem.changed
            }
        }
    }

    enum Receipt { case document(String), local(URL), drive(URL) }
    struct Delivery: Identifiable {
        let id = UUID()
        let epoch: UUID
        let mode: Mode
        let url: URL
    }
    struct Session {
        var active: UUID?
        var delivery: Delivery?
        var window: (proposal:UUID, open:@MainActor (String) -> Void)?
    }
}

extension AppModel {
    #if ANIMUSE_CONTROLLER_HOST
    var fileDeskSession: StudioFileDesk.Session {
        get { fileDeskHost.session }
        set { fileDeskHost.session = newValue }
    }
    private var fileDeskExport:UUID? { exportTask }
    private var fileDeskResult:URL? {
        get { fileDeskHost.result }
        set { fileDeskHost.result = newValue }
    }
    #else
    private var fileDeskExport:UUID? { exportTask == nil ? nil : exportEpoch }
    private var fileDeskResult:URL? {
        get { exportResult }
        set { exportResult = newValue }
    }
    #endif

    func fileDeskProposal(_ request:StudioFileDesk.Request) throws -> StudioHandoff.Kind {
        typealias Problem = FileDeskStorage.Problem
        let mode = request.mode
        guard StudioFileDesk.valid(request.action), fileDeskSession.active == nil, fileDeskSession.delivery == nil else {
            throw Problem.busy
        }
        #if ANIMUSE_CONTROLLER_HOST
        guard let storage = fileDeskHost.storage else { throw Problem.failed }
        #else
        let storage = FileDeskStorage(documents:ProjectStore.documents,library:ProjectStore.library)
        #endif
        var result:URL?, stamp:FileDeskStorage.Stamp?, cloud:URL?
        var sources = [String:FileDeskStorage.Stamp]()
        var accountMatches:() -> Bool = { false }
        if mode == .cancel {
            guard fileDeskExport != nil else { throw Problem.changed }
        } else {
            guard !isRecording, !inputActive, !baking, !renderQueue.isRunning, fileDeskExport == nil else {
                throw Problem.busy
            }
            if mode == .save || mode == .share {
                guard let url = fileDeskResult else { throw Problem.missing }
                result = url; stamp = try storage.exportStamp(url)
            } else if mode != .restore && mode != .celShelf {
                sources = try storage.audioSnapshot(project)
            }
            if mode == .cloud {
                #if ANIMUSE_CONTROLLER_HOST
                guard let directory = fileDeskHost.cloud else { throw Problem.cloud }
                cloud = directory
                accountMatches = fileDeskHost.accountMatches
                #else
                guard let directory = ProjectStore.cloudDirectory,
                      let account = FileManager.default.ubiquityIdentityToken else { throw Problem.cloud }
                cloud = directory
                accountMatches = {
                    guard let current = FileManager.default.ubiquityIdentityToken else { return false }
                    return account.isEqual(current)
                }
                #endif
            }
        }
        return .files(.init(request:request,snapshot:project,storage:storage,audio:sources,result:result,
                            stamp:stamp,exporting:fileDeskExport,cloud:cloud,accountMatches:accountMatches))
    }

    func fileDeskReady(_ item:StudioFileDesk.Proposal) -> Bool {
        guard fileDeskSession.active == nil, fileDeskSession.delivery == nil,
              fileDeskExport == item.exporting, project == item.snapshot else { return false }
        if item.request.mode == .cancel { return item.exporting != nil }
        guard !isRecording, !inputActive, !baking, !renderQueue.isRunning else { return false }
        if let result = item.result {
            return fileDeskResult == result && (try? item.storage.exportStamp(result)) == item.stamp
        }
        if item.request.mode == .cloud {
            #if ANIMUSE_CONTROLLER_HOST
            guard item.cloud == fileDeskHost.cloud else { return false }
            #else
            guard item.cloud == ProjectStore.cloudDirectory else { return false }
            #endif
            return item.accountMatches()
        }
        return true
    }

    /// The shared handoff owns exactly-once, document-epoch and revision checks.
    /// The job below owns an immutable snapshot and never switches the current
    /// editor or swaps out its History, even when saving an unsaved rescue copy.
    func finishFileDesk(_ item:StudioFileDesk.Proposal, confirm:Bool, inChat:Bool, selectedFile:URL?) {
        typealias Problem = FileDeskStorage.Problem
        let epoch = documentEpoch, mode = item.request.mode
        let window = fileDeskSession.window
        fileDeskSession.window = nil
        func note(_ text:String, error:Bool = false) {
            if inChat { assistantNote(text) } else { showToast(text,error:error) }
        }
        guard confirm else { note("已取消，没有执行文件操作。"); return }
        // No URL, even a local one, can bypass the paired drawing preview.
        guard mode != .celShelf, fileDeskReady(item), (mode == .restore) == (selectedFile != nil) else {
            note(Problem.changed.localizedDescription,error:true); return
        }
        if mode == .cancel {
            #if ANIMUSE_CONTROLLER_HOST
            exportTask = nil; fileDeskHost.cancelled += 1
            #else
            cancelExport()
            #endif
            note("已请求取消当前导出。"); return
        }
        if mode == .window, window?.proposal != item.id {
            note(Problem.window.localizedDescription,error:true); return
        }
        let previousResult = fileDeskResult
        fileDeskSession.active = item.id
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority:.userInitiated) {
                Result { try item.perform(selectedFile) }
            }.value
            guard let self, self.fileDeskSession.active == item.id else { return }
            self.fileDeskSession.active = nil
            guard self.documentEpoch == epoch else { return }
            switch result {
            case .success(.document(let id)):
                if mode == .window {
                    window?.open(id)
                    note("副本已保存到工程列表，已向系统请求打开新窗口。")
                } else {
                    note(mode == .restore ? "已恢复到工程列表，原工程未改动。" : "副本已保存到工程列表，原工程未改动。")
                }
            case .success(.drive):
                note("工程包已写入本机 iCloud 云盘。云端同步进度以系统为准。")
            case .success(.local(let url)):
                if mode == .pack, self.fileDeskExport == nil, self.fileDeskResult == previousResult {
                    self.fileDeskResult = url
                }
                self.fileDeskSession.delivery = .init(epoch:epoch,mode:mode,url:url)
                note(mode == .pack ? "工程包已生成，可以存储到文件或分享。" : "已另存副本。未向任何人发送。")
            case .failure(let error):
                let failure = (error as? Problem) ?? (mode == .restore ? .pack : .failed)
                note(failure.localizedDescription,error:true)
            }
        }
    }
}

extension StudioFileDesk {
    /// Tickets, decoded shelves and reviews stay inside this editor. Never
    /// serialized to the planner, written to disk or resolved by path again.
    struct CelTicket {
        fileprivate let id = UUID()
        fileprivate let handoff: UUID?
        fileprivate let epoch: UUID
        fileprivate let revision: Int
        let before: Project
        let preset: CelExposure.Transfer?

        func read(_ file: URL) async throws -> CelSource {
            try await Task.detached(priority:.userInitiated) {
                let source = try FileDeskStorage.celSource(file)
                return CelSource(ticket:self,project:source)
            }.value
        }
    }

    struct CelSource {
        fileprivate let ticket: CelTicket
        let project: Project

        func preview(_ choice: CelExposure.Transfer) async throws -> CelReview {
            guard ticket.preset == nil || choice == ticket.preset else { throw FileDeskStorage.Problem.changed }
            return try await Task.detached(priority:.userInitiated) {
                let prepared = try CelExposure.transfer(choice,from:project,into:ticket.before)
                return CelReview(ticket:ticket,choice:choice,result:prepared)
            }.value
        }
    }

    struct CelReview {
        fileprivate let ticket: CelTicket
        let choice: CelExposure.Transfer
        let result: CelExposure.TransferResult
        var summary: String {
            let drawings = "新增 \(result.added) 张，复用 \(result.reused) 张。"
            if choice.content == .library { return drawings + " 仅入库，不改变已有曝光。" }
            let span = "第 \(choice.start)–\(choice.start+choice.count-1) 帧，写入 \(result.cuts) 个切点。"
            let scope = choice.insert ? "本轨原切点后移 \(choice.count) 帧，片长不变。" : "覆盖 \(result.replaced) 个原切点，区间外保留原曝光。"
            return drawings + " " + span + scope
        }
    }
}

extension AppModel {
    func celTransferTicket(_ handoff: StudioHandoff?) throws -> StudioFileDesk.CelTicket {
        var preset: CelExposure.Transfer?
        if let handoff {
            guard pendingStudioHandoff?.id == handoff.id,
                  handoff.matches(epoch:documentEpoch,revision:revision),
                  case .files(let file) = handoff.kind, file.request.mode == .celShelf,
                  fileDeskReady(file) else { throw FileDeskStorage.Problem.changed }
            preset = file.request.shelf
        }
        let ticket = StudioFileDesk.CelTicket(handoff:handoff?.id,epoch:documentEpoch,
            revision:revision,before:project,preset:preset)
        guard celTransferReady(ticket) else { throw FileDeskStorage.Problem.busy }
        return ticket
    }

    func celTransferReady(_ ticket: StudioFileDesk.CelTicket) -> Bool {
        guard pendingStudioHandoff?.id == ticket.handoff, ticket.epoch == documentEpoch,
              ticket.revision == revision, !isRecording, !inputActive, !baking, !isPlaying,
              !renderQueue.isRunning, fileDeskExport == nil, pendingStudioReview == nil,
              fileDeskSession.active == nil, fileDeskSession.delivery == nil,
              project == ticket.before else { return false }
        if let h = pendingStudioHandoff {
            guard case .files(let item) = h.kind, item.request.mode == .celShelf,
                  item.request.shelf == ticket.preset, fileDeskReady(item) else { return false }
        }
        return true
    }

    func commitCelTransfer(_ review: StudioFileDesk.CelReview, ticket: StudioFileDesk.CelTicket) throws {
        guard review.ticket.id == ticket.id, celTransferReady(ticket) else { throw FileDeskStorage.Problem.changed }
        let inChat = pendingStudioHandoff?.inChat == true
        pendingStudioHandoff = nil
        mutate(label:"跨工程画稿",coalesce:0) { $0 = review.result.project }
        selectedKeys.removeAll()
        selection = .layer(review.result.root)
        if review.choice.content != .library { scrub(to:project.frameClock.seconds(review.choice.start)) }
        let note = "已导入可编辑画稿，可一步撤销。" + review.summary
        if inChat { assistantNote(note) } else { showToast(note,error:false) }
    }
}
