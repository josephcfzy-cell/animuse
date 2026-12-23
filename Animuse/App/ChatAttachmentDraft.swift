import Foundation
#if canImport(Combine)
import Combine
#endif

/// Each window has its own unsent basket. Picking or removing a chip never
/// mutates a document. Task identity applies even to two picks on one canvas.
@MainActor
final class ChatAttachmentDraft: ObservableObject {
    // A changed chip, role, order or re-picked file invalidates a retry even
    // when the request text is identical. No attachment data enters the ticket.
    private var basketVersion = UUID()
    var filmBasketID: UUID? { items.isEmpty ? nil : basketVersion }
    @Published private(set) var items = [ChatAttachment]() {
        didSet { basketVersion = UUID() }
    }
    @Published private(set) var activity: String?
    @Published var isPresenting = false
    @Published var pendingSoundConsent: UUID?
    var isEmpty: Bool { items.isEmpty }
    var isBusy: Bool { activity != nil }
    var available: Int { ChatAttachment.maximum - items.count }
    var remaining: Int { MediaIdentity.byteLimit - items.reduce(0) { $0 + $1.byteCount } }
    private var token = UUID()
    private var loader: Task<Void,Never>?
    private var preparation: Task<ChatAttachmentStage,Error>?
    private var boundEpoch: UUID?
    private var boundSession: UUID?
    private let importer: ChatAttachmentImporter
    init(importer: ChatAttachmentImporter = .apple) { self.importer = importer }

    func reset() {
        stop()
        pendingSoundConsent = nil
        items = []
        boundEpoch = nil
        boundSession = nil
        isPresenting = false
    }
    func stop() {
        token = UUID()
        loader?.cancel(); loader = nil
        preparation?.cancel(); preparation = nil
        activity = nil
    }
    func remove(_ id: UUID) {
        guard !isBusy else { return }
        pendingSoundConsent = nil
        items.removeAll { $0.id == id }
        if isEmpty { boundEpoch = nil; boundSession = nil }
    }
    func setRole(_ role: ChatAttachment.Role, for id: UUID) {
        guard !isBusy, let index = items.firstIndex(where:{ $0.id == id }) else { return }
        switch (items[index].kind,role) {
        case (.photo,.background),(.photo,.actor),(.audio,.sound),(.moho,.actor): break
        case (.moho,.open) where items.count == 1: break
        case (.audio,.voice):
            for i in items.indices where items[i].role == .voice { items[i].role = .sound }
        default: return
        }
        items[index].role = role
        items[index].roleWasChosen = true
    }

    func load(epoch: UUID, vm: AppModel, _ fetch: @escaping () async throws -> [ChatAttachment]) {
        guard !isBusy, !vm.chatBusy, vm.documentEpoch == epoch else { return }
        let session = vm.activeChatSessionID
        if !isEmpty && (boundEpoch != epoch || boundSession != session) { reset() }
        let nonce = UUID()
        token = nonce
        activity = "正在读取本机素材"
        loader = Task { @MainActor [weak self,weak vm] in
            defer {
                if let self, self.token == nonce { self.activity = nil; self.loader = nil }
            }
            do {
                let additions = try await fetch()
                try Task.checkCancellation()
                guard let self, self.token == nonce, let vm, vm.documentEpoch == epoch,
                      vm.activeChatSessionID == session else { return }
                let basket = self.items + additions
                try ChatAttachment.validate(basket)
                self.boundEpoch = epoch
                self.boundSession = session
                self.items = basket
            } catch is CancellationError {} catch {
                guard self?.token == nonce, let vm, vm.documentEpoch == epoch,
                      vm.activeChatSessionID == session else { return }
                vm.showToast(Self.message(error),error:true)
            }
        }
    }
    func files(_ urls: [URL], sequence: Bool, epoch: UUID, vm: AppModel) {
        let budget = remaining, slots = available
        load(epoch:epoch,vm:vm) {
            let read = Task.detached(priority:.userInitiated) {
                try ChatAttachment.read(urls,sequence:sequence,remaining:budget,available:slots)
            }
            return try await withTaskCancellationHandler(operation:{ try await read.value },onCancel:{ read.cancel() })
        }
    }

    private static func message(_ error: Error) -> String {
        if case PortableMedia.Problem.size = error { return ChatAttachment.Issue.limit.localizedDescription }
        // Do not leak provider paths or raw file contents into the transcript.
        switch error {
        case is StudioMotionAsset.Fault, is ChatAttachment.Issue, is PortableMedia.Problem, is AudioArrangement.Problem, is ProjectFile.ReadError:
            return error.localizedDescription
        default: return ChatAttachment.Issue.decode.localizedDescription
        }
    }

    private func enter(_ vm: AppModel, _ text: String, presenting: [ChatAttachment]? = nil) {
        vm.keyboardDismissRequest += 1
        vm.chatDraft = ""
        let caption = (presenting ?? items).map(\.summary).joined(separator:"、")
        vm.chatMessages.append(ChatMessage(role:.user,text:text.isEmpty ? caption : caption + "\n" + text))
        if vm.chatMessages.count > 60 { vm.chatMessages.removeFirst(vm.chatMessages.count-60) }
        vm.showReplyCard = false
    }

    /// A film command can follow a local role instruction. Do not treat an
    /// arbitrary edit, a question, or a negative instruction as a render.
    private static func filmRequest(_ text: String, preview: Bool) -> Bool {
        let s = FilmAgentStory.routingBrief(text).trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard !s.hasPrefix("视频面捕") else { return false }
        if DirectorRequest.explicitAgentGoal(text) != nil { return DirectorRequest.agentFilmBrief(text) != nil }
        if DirectorRequest.routes(s) { return true }
        guard !["当前","取消","怎么","如何","撤销","删除","导入","不想","别做","别生成","不要做","不要生成","不要制作"].contains(where:s.contains)
        else { return false }
        let prefix = #"^(?:请|请你|帮我)?(?:使用|用|让|把|拿|第|这张|图片|照片|参考图|附件|视频|素材|将|with |using )"#
        if s.range(of:prefix,options:.regularExpression) != nil || preview,
           let first = s.range(of:#"(?:制作|做(?:一个|一段|个|条|成|一部)|创作|生成|拍一|make |create |generate )"#,options:.regularExpression) {
            return DirectorRequest.routes(String(s[first.lowerBound...]))
        }
        return false
    }

    /// False is the **only** fallthrough to sendChat. Invalid attachments,
    /// cancellations or failed decodes must never send a brief without media.
    func submit(_ raw: String, to vm: AppModel, allowExternalAudio: UUID? = nil, continuing: UUID? = nil) async -> Bool {
        if let id = allowExternalAudio, items.first?.id != id { return true }
        guard !isBusy, !isPresenting else { return true }
        guard !items.isEmpty else { return continuing != nil }
        let session = vm.activeChatSessionID
        guard boundEpoch == vm.documentEpoch, boundSession == session else { reset(); return true }
        func ready() -> Bool {
            !vm.portableMediaBusy && vm.pendingStudioHandoff == nil && !vm.inputActive &&
            !vm.baking && vm.drag == nil && vm.strokePoints.isEmpty && vm.chatDirector == nil
        }
        guard ready() else { vm.showToast(ChatAttachment.Issue.busy.localizedDescription,error:true); return true }
        let text = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let info = StudioReview.request(text)
        #if os(iOS) && !ANIMUSE_CONTROLLER_HOST && !ANIMUSE_FILM_HOST
        let artText = DirectorRequest.explicitAgentGoal(info.prompt) ?? DirectorRequest.withoutLocalPrefix(info.prompt)
        if ArtStudio.Command.parse(DirectorVisualConsent.split(artText).story) != nil {
            vm.showToast("独立原画只接受文字。请移除附件，未读取或发送素材。",error:true)
            return true
        }
        #endif
        let kind = items[0].kind
        if kind == .switchTable {
            // Own the exact picker bytes; never route the table as scenery,
            // send its contents to a model, or add it to the task transcript.
            guard continuing == nil, allowExternalAudio == nil, items.count == 1,
                  let bytes = items[0].inputs.first?.bytes else { return true }
            do {
                try vm.stageConversationSwitchTable(info.prompt,bytes:bytes)
                enter(vm,"")
                reset()
            } catch { vm.showToast(error.localizedDescription,error:true) }
            return true
        }
        if info.prompt.contains("导入口型切换表") {
            vm.showToast(ChatAttachment.Issue.switchTable.localizedDescription,error:true)
            return true
        }
        let agentFilm = DirectorRequest.agentFilmBrief(info.prompt)
        if agentFilm == nil, let goal = DirectorRequest.explicitAgentGoal(info.prompt),
           FilmAgentStory.storyBody(goal) != nil {
            // A declined or ambiguous story goal is not permission to import
            // these files into the current canvas and then resend the text.
            vm.showToast("未能确认成片要求。请核对剧情、引号和预演选项，未添加或发送素材。",error:true)
            return true
        }
        // Match the text-only route: parse dialogue on the actual film brief,
        // not the outer Agent wrapper. The user's original local-only prefix
        // still controls network permission below.
        let filmPrompt = agentFilm ?? info.prompt
        let preview = info.preview || DirectorRequest.requestsPreviewOnly(filmPrompt)
        let film = Self.filmRequest(info.prompt,preview:preview)
        let basketID = filmBasketID
        if continuing != nil && (!film || raw != vm.chatDraft) { return true }
        if film && FilmAgentStory.muted(FilmAgentStory.routingBrief(filmPrompt)) && items.contains(where:{ $0.kind == .audio }) {
            vm.showToast("已选音频和静音要求冲突。请移除音频或取消静音。",error:true); return true
        }
        let openOnly = ["打开","打开工程","导入","导入工程","打开副本","open","import"].contains(text.lowercased())
        let opensDocument = items[0].opensDocument
        guard !opensDocument || text.isEmpty || openOnly else {
            vm.showToast(ChatAttachment.Issue.document.localizedDescription,error:true); return true
        }
        guard !preview || film else { vm.showToast(ChatAttachment.Issue.preview.localizedDescription,error:true); return true }
        let request: DirectorRequest?
        if film {
            // Resolve the *same* clock as the film agent before decoding a
            // movie, staging a mix or touching the conversation. Only this
            // local clock parser may surface a DirectionFailure verbatim.
            guard !filmPrompt.isEmpty, filmPrompt.utf8.count <= 4800 else {
                vm.showToast("请写一句不超过 4800 字节的故事，尚未处理附件。",error:true)
                return true
            }
            let local = DirectorRequest.requestsLocalOnly(info.prompt)
            let requiresModel = agentFilm != nil && !local
            if requiresModel && vm.effectivePlannerKind != .cloud {
                vm.showToast(DirectorRequest.missingModelAPI,error:true)
                return true
            }
            var job = DirectorRequest(brief:filmPrompt,localOnly:local,requiresModelAPI:requiresModel)
            do { job.seconds = try FilmAgentStory.checkedLength(job) }
            catch let problem as DirectionFailure {
                vm.showToast(problem.message,error:true); return true
            } catch {
                vm.showToast(ChatAttachment.Issue.filmClock.localizedDescription,error:true); return true
            }
            request = job
        } else { request = nil }
        let seconds = request?.seconds
        let epoch = vm.documentEpoch, revision = vm.revision, source = vm.project, position = vm.currentTime
        let planner = vm.effectivePlannerKind
        let scope = vm.chatCloudScope, configuration = vm.filmConfigurationID, voiceConfiguration = vm.miMoConfigurationVersion
        let modelBound = planner == .cloud && !DirectorRequest.requestsLocalOnly(info.prompt) && !text.isEmpty && !openOnly
        let voiceBound = film && !preview
        let draft = vm.chatDraft, importer = self.importer, audioDirectory = ProjectStore.audioDirectory
        let nonce = UUID()
        token = nonce
        activity = "正在解析素材"
        defer { if token == nonce { preparation = nil; activity = nil } }
        do {
            let basket = film ? try ChatAttachment.filmInputs(items,prompt:filmPrompt) : items
            let job = Task.detached(priority:.userInitiated) {
                try await importer.stage(basket,project:source,time:position,filmSeconds:seconds,audioDirectory:audioDirectory)
            }
            preparation = job
            let result = try await withTaskCancellationHandler(operation:{ try await job.value },onCancel:{ job.cancel() })
            try Task.checkCancellation()
            guard token == nonce, vm.documentEpoch == epoch, vm.activeChatSessionID == session else { return true }
            guard basketID == filmBasketID, vm.revision == revision, vm.project == source, vm.chatDraft == draft,
                  vm.effectivePlannerKind == planner,
                  (!modelBound || (scope == vm.chatCloudScope && configuration == vm.filmConfigurationID)),
                  (!voiceBound || voiceConfiguration == vm.miMoConfigurationVersion), ready() else {
                throw ChatAttachment.Issue.changed
            }
            preparation = nil
            if let request {
                vm.chatBusy = true
                enter(vm,text,presenting:basket)
                defer { vm.chatBusy = false }
                var assets = FilmAgentAssets()
                assets.draft = text
                assets.basketID = basketID
                assets.continuing = continuing
                assets.source = result.project
                assets.actorIDs = result.actorIDs
                assets.backdropCount = result.backdropCount
                assets.previewOnly = preview
                assets.decorate = { film,placements in
                    do { return try result.decorate(&film,assignments:placements) }
                    catch is CancellationError { throw CancellationError() }
                    catch { throw DirectionFailure(Self.message(error)) }
                }
                assets.finish = { [weak self,weak vm] committed in
                    result.finish(committed,adopted:committed ? vm?.project : nil)
                    if committed, let self, self.token == nonce { self.reset() }
                }
                if !result.notes.isEmpty { vm.assistantNote(result.notes.joined(separator:" ")) }
                // Keep the basket on failure/preview. The agent owns cancel and
                // progress while the local import spinner is hidden.
                activity = nil
                request.trace.begin(filmPrompt,route:"对话附件")
                await vm.runConversationFilm(request,assets:assets)
                if vm.documentEpoch == epoch && vm.activeChatSessionID == session && vm.chatDraft.isEmpty { vm.chatDraft = text }
                return true
            }
            if opensDocument {
                if kind == .project, allowExternalAudio != basket[0].id,
                   result.project.audio != nil || result.project.audioArrangement?.fileClips.isEmpty == false {
                    pendingSoundConsent = basket[0].id
                    return true
                }
                pendingSoundConsent = nil
                guard vm.createDocument(result.project) else { return true }
                result.finish(true)
                enter(vm,text)
                reset()
                vm.assistantNote((["已打开独立工程副本。"] + result.notes).joined(separator:" "))
                return true
            }

            let focus = try result.focusForSubmission(info.prompt)
            vm.pause()
            vm.endMediaWatch()
            vm.mutate(label:"添加对话素材",coalesce:0) { $0 = result.project }
            result.finish(true)
            if let id = focus { vm.selection = .layer(id); vm.selectedPoint = nil; vm.selectedKeys = [] }
            if source.audio != result.project.audio {
                vm.audioRequestID = UUID()
                vm.waveform = nil
                vm.attachAudioPlayer()
            }
            vm.fitView()
            enter(vm,"")
            let count = items.count
            reset()
            vm.assistantNote((["已将 \(count) 项素材加入画布，可撤销。"] + result.notes).joined(separator:" "))
            if !text.isEmpty && !openOnly {
                // Structured source layers can include arbitrary author text.
                // Never forward those names to a cloud planner implicitly.
                if vm.effectivePlannerKind == .cloud && basket.contains(where:{ $0.studio != nil || $0.kind == .psd || $0.kind == .svg }) {
                    vm.chatDraft = text
                    vm.assistantNote("素材留在本机。再次发送会向已配置的模型提供文字和图层名称。")
                } else {
                    await vm.sendChat(text)
                }
            }
        } catch is CancellationError {} catch {
            if token == nonce && vm.documentEpoch == epoch && vm.activeChatSessionID == session {
                vm.showToast(Self.message(error),error:true)
            }
        }
        return true
    }
}
